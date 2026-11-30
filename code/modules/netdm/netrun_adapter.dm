/**
 * NETRUN device adapter.
 *
 * The world already knows which devices speak on the network: every service a device offers goes through
 * `netdm_service_lane.offer()`. Accepted services are published under their physical endpoint, which
 * owns one digital host and one resource budget.
 *
 * Declarations are queued, not fired at registration time: a device registers its services while the world
 * is still being exported, and the control channel only exists once a session is published. One refused
 * request must never block the queue other features share, so a declaration is retried from `tick()` with a
 * bounded number of requests in flight.
 *
 * It is a translation layer and nothing else: it declares hosts, hands out the rights that come from owning
 * a device, and forwards an action. Every decision still happens in the Host, where the action pipeline
 * checks rights, cost and cooldown (ARCH-001).
 */
#define NETRUN_DECLARE_BATCH 8
#define NETRUN_DECLARE_BACKOFF (2 SECONDS)
/// A declaration whose answer never comes must not hold its slot forever: bind replies are lost with a
/// session reset, and the in-flight budget would otherwise stay full for the rest of the round.
#define NETRUN_DECLARE_TIMEOUT (20 SECONDS)

/datum/netrun_adapter
	/// Service instance to the host of its endpoint.
	var/list/hosts = list()
	/// "instance" -> TRUE when the declaration was acknowledged by the Host.
	var/list/confirmed = list()
	/// Service instances waiting on Host acknowledgement.
	var/list/wanted = list()
	/// Declarations sent but not yet answered, bounded: a busy round must not queue forever.
	var/pending = 0
	/// "instance" -> list("deadline", "epoch") of the declaration in flight. A late or lost answer is
	/// told apart from the current one by its epoch, and a deadline past its time is written off.
	var/list/outstanding = list()
	/// Serial of the declaration in flight: a reply only counts for the attempt that is current.
	var/declare_serial = 0
	/// When the next attempt may run; a failed attempt backs off instead of spinning.
	var/next_try = 0
	/// Upper bound of declarations per round, matching the Host's endpoint budget.
	var/max_hosts = 4096
	/// netDM node datum -> first service instance it publishes. Lets a device find its own host.
	var/list/devices = list()
	/// Active bindings, indexed by trusted principal. A window cannot claim another actor or endpoint.
	var/list/operators = list()
	var/next_operator_session = 0
	/// Reverse index for the DM access check before a NETRUN door action.
	var/list/instances_by_host = list()
	/// Rights handed to an operator on its own device; the rest is won or granted by the game. Holding the
	/// device is the credential (SEC-001, physical): it lets the operator run programs here, look around and
	/// command this host, which is what the §8.2 abilities on your own core need.
	var/own_rights = list("execution", "discovery", "read", "control")

/// A service became reachable on the network: it becomes a host of the digital world once a session exists.
/datum/netrun_adapter/proc/service_registered(datum/netdm_service_lane/lane, datum/netdm_service_endpoint/endpoint, instance)
	if(!lane || !endpoint?.attached_node || !istext(instance) || !length(instance))
		return
	if(hosts[instance] || wanted[instance] || length(hosts) + length(wanted) >= max_hosts)
		return
	var/list/service = endpoint?.services[instance]
	if(!islist(service) || !istext(service["type"]))
		return
	if(endpoint.node && !devices[endpoint.node])
		devices[endpoint.node] = instance
	// The network position travels with the declaration, so the Host can measure reach and plan travel.
	wanted[instance] = list("type" = service["type"], "endpoint" = endpoint)
	declare()

/// Withdraw the local aliases at the same edge that withdraws the endpoint. Host observes the
/// transport's removal directly, so losing a DM control message cannot orphan the digital host.
/datum/netrun_adapter/proc/endpoint_retired(datum/netdm_service_endpoint/endpoint)
	for(var/instance in endpoint.services)
		var/id = hosts[instance]
		if(id && instances_by_host["[id]"] == instance)
			instances_by_host -= "[id]"
		hosts -= instance
		confirmed -= instance
		wanted -= instance
		if(outstanding[instance])
			outstanding -= instance
			pending--
	devices -= endpoint.node

/**
 * Sends pending declarations. Does nothing before the world is published, which is the whole reason the
 * queue exists: a request sent too early is refused by the bridge and would block every later control
 * message behind it.
 */
/datum/netrun_adapter/proc/declare()
	if(!length(wanted) || pending >= NETRUN_DECLARE_BATCH || world.time < next_try)
		return 0
	var/datum/controller/subsystem/netdm_observe/network = SSnetdm_observe
	if(!network?.published)
		return 0
	var/datum/netdm_service_lane/lane = network.services
	if(!lane)
		return 0
	var/sent = 0
	for(var/instance as anything in wanted.Copy())
		if(sent >= NETRUN_DECLARE_BATCH || pending >= NETRUN_DECLARE_BATCH)
			break
		if(hosts[instance])
			wanted -= instance
			continue
		if(outstanding[instance])
			continue
		var/list/entry = wanted[instance]
		if(!islist(entry))
			wanted -= instance
			continue
		var/datum/netdm_service_endpoint/endpoint = entry["endpoint"]
		if(!endpoint?.attached_node || lane.endpoints[endpoint.id] != endpoint)
			wanted -= instance
			continue
		pending++
		declare_serial++
		outstanding[instance] = list("deadline" = REALTIMEOFDAY + NETRUN_DECLARE_TIMEOUT, "epoch" = declare_serial)
		var/list/payload = list(
			"name" = netrun_host_name(instance),
			"class" = netrun_host_class(entry["type"]),
			"provider" = endpoint.id,
			"providerGeneration" = endpoint.generation,
			"node" = endpoint.attached_node,
			"capacityCu" = 4,
			"rateCu" = 2,
			"memorySlots" = 1,
			"services" = list(entry["type"] = instance),
		)
		// Posture travels with the declaration: a device that publishes research data is a closed host with an
		// IDS, everything else is an ordinary device. The Host still decides what any of that means (§9.3).
		var/list/posture = netrun_host_security(entry["type"])
		payload["security"] = posture["profile"]
		payload["ids"] = posture["ids"]
		payload["maxPresences"] = posture["maxPresences"]
		var/accepted = lane.control("netrun_host", payload, CALLBACK(src, PROC_REF(on_host_declared), instance, declare_serial))
		if(!accepted)
			// The channel did not take it at all: keep the queue moving and try again later.
			pending--
			hosts -= instance
			outstanding -= instance
			break
		sent++
	if(!sent)
		next_try = world.time + NETRUN_DECLARE_BACKOFF
	return sent

/// Called from the subsystem fire: retries whatever is still waiting for a session or a lost answer.
/datum/netrun_adapter/proc/tick()
	expire_declarations()
	declare()

/**
 * Writes off declarations whose answer did not come in NETRUN_DECLARE_TIMEOUT. The slot is freed and the
 * host is declared again within its attempt budget, instead of the queue staying full until the round ends.
 */
/datum/netrun_adapter/proc/expire_declarations()
	for(var/instance in outstanding.Copy())
		var/list/entry = outstanding[instance]
		if(REALTIMEOFDAY < entry["deadline"])
			continue
		outstanding -= instance
		pending = max(0, pending - 1)
		next_try = 0

/**
 * A new Host session invalidates every id and every answer in flight: the hosts and devices this world
 * knew are gone, and a callback of the old session must not mark the new one. The services register and
 * declare their hosts again once the lane restores them in the new session.
 */
/datum/netrun_adapter/proc/reset_session()
	hosts.Cut()
	confirmed.Cut()
	wanted.Cut()
	devices.Cut()
	operators.Cut()
	instances_by_host.Cut()
	outstanding.Cut()
	pending = 0
	next_try = 0

/datum/netrun_adapter/proc/on_host_declared(instance, declared_epoch, list/reply)
	var/list/in_flight = outstanding[instance]
	if(!islist(in_flight) || in_flight["epoch"] != declared_epoch)
		return // A written-off attempt: its slot was freed and another declaration may be in flight already.
	outstanding -= instance
	pending = max(0, pending - 1)
	if(!islist(reply) || !reply["ok"])
		next_try = world.time + NETRUN_DECLARE_BACKOFF
		return
	var/list/result = reply["result"]
	if(!islist(result))
		hosts -= instance
		return
	var/id = text2num(result["host"])
	var/generation = text2num(result["generation"])
	if(!id || !generation)
		hosts -= instance
		return
	hosts[instance] = id
	var/list/entry = wanted[instance]
	var/datum/netdm_service_endpoint/endpoint = entry?["endpoint"]
	if(endpoint && !hosts[devices[endpoint.node]])
		devices[endpoint.node] = instance
	if(entry?["type"] == "machine.door")
		instances_by_host["[id]"] = instance
	confirmed[instance] = generation
	wanted -= instance

/// The service instance a node publishes first, used as the device identity of the window.
/datum/netrun_adapter/proc/instance_for_node(datum/node)
	return devices[node]

/// The host declared for one service instance, or null when it is unknown or still pending.
/datum/netrun_adapter/proc/host_of(instance)
	var/id = hosts[instance]
	return id ? list("id" = id, "generation" = confirmed[instance]) : null

/datum/netrun_adapter/proc/bind_operator(datum/netrun_client/operator)
	if(!operator.operator_user() || !operator.operator_stream || !operator.endpoint_id || !operator.endpoint_generation)
		return FALSE
	var/datum/weakref/binding = operators[operator.principal]
	var/datum/netrun_client/current = binding?.resolve()
	if(current && current != operator && current.operator_user())
		return FALSE
	operators[operator.principal] = WEAKREF(operator)
	if(!operator.operator_session)
		operator.operator_session = ++next_operator_session
	return TRUE

/datum/netrun_adapter/proc/unbind_operator(datum/netrun_client/operator)
	var/datum/weakref/binding = operators[operator.principal]
	if(binding != operator.weak_reference)
		return FALSE
	operators -= operator.principal
	return TRUE

/datum/netrun_adapter/proc/operator_for(endpoint, generation, actor, session)
	if(!istext(actor))
		return null
	var/datum/weakref/binding = operators[actor]
	var/datum/netrun_client/operator = binding?.resolve()
	if(!operator || !operator.operator_session || "[operator.operator_session]" != "[session]")
		return null
	if(operator.operator_stream != SSnetdm_observe?.bridge?.stream_id)
		return null
	var/datum/netdm_service_endpoint/current = operator.operator_endpoint()
	if(!current || current.id != endpoint || "[current.generation]" != "[generation]")
		return null
	return operator.operator_user()

/datum/netrun_adapter/proc/can_control_door(host, mob/living/operator)
	var/instance = instances_by_host["[host]"]
	if(!instance)
		return FALSE
	var/datum/weakref/door_ref = SSnetdm_observe?.doors?.by_instance[instance]
	var/obj/machinery/door/airlock/door = door_ref?.resolve()
	return istype(door) && door.netrun_can_operate(operator)

/**
 * Hands an operator the rights that come from the device in its hands: use it, find what is around it and
 * read its own state. Nothing here grants control over somebody else's device.
 */
/datum/netrun_adapter/proc/grant_operator(datum/netdm_service_lane/lane, principal, instance)
	var/host = host_of(instance)
	if(!host)
		return FALSE
	var/granted = FALSE
	for(var/category as anything in own_rights)
		if(lane.control("netrun_grant", list(
			"subject" = principal,
			"host" = host["id"],
			"category" = category,
			"lifetimeMs" = 600000,
		), null))
			granted = TRUE
	return granted

/// Name of the digital host of one service instance: stable for the round and inside the Host's alphabet.
/proc/netrun_host_name(instance)
	var/name = copytext(instance, 1, 60)
	return "svc.[replacetext(name, " ", "_")]"

/// Host class of a service type. Content can override it; the defaults only pick a sensible shape.
/proc/netrun_host_class(service_type)
	var/type = "[service_type]"
	if(copytext(type, 1, 9) == "research")
		return "Server"
	return "Terminal"

/**
 * Access posture of a device, declared with its host. Research equipment is a closed host that watches its own
 * traffic; ordinary devices are standard and hold one presence. This is a starting point for content, not a
 * balance decision: the numbers live here so a device can change them without touching the Host (§9.3).
 */
/proc/netrun_host_security(service_type)
	var/type = "[service_type]"
	if(copytext(type, 1, 9) == "research")
		return list("profile" = "secure", "ids" = TRUE, "maxPresences" = 2)
	return list("profile" = "standard", "ids" = FALSE, "maxPresences" = 1)

#undef NETRUN_DECLARE_BATCH
#undef NETRUN_DECLARE_BACKOFF
#undef NETRUN_DECLARE_TIMEOUT
