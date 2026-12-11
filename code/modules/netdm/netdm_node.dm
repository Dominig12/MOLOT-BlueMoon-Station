/**
 * Makes a movable a netDM network node.
 *
 * The component owns the endpoint declaration and tracks world facts: location, mounting, range,
 * power and operational state.
 * netDM derives the attachment: an anchored fixed node in an APC-served zone gets a wired port
 * to that APC; every other node uses radio within range. A node never forwards foreign traffic.
 *
 * The endpoint declaration belongs to this component. Link IDs and request delivery are managed by
 * the current session.
 */
/datum/component/netdm_node
	dupe_mode = COMPONENT_DUPE_UNIQUE_PASSARGS
	dupe_type = /datum/component/netdm_node
	/// NETDM_MOUNT_FIXED or NETDM_MOUNT_MOBILE.
	var/mount
	/// Radio range in tiles. Zero: no radio, so the node is isolated unless wired.
	var/radio_range
	var/endpoint_type = "device"
	var/domain = "station"
	var/mapped_apc = FALSE
	var/host_class = "Terminal"
	var/display_name
	var/capacity_cu = 4
	var/rate_cu = 2
	var/memory_slots = 1
	var/storage_bytes
	var/security = "standard"
	var/ids = FALSE
	var/max_presences = 1
	/// Service instance -> command bindings on the parent object.
	var/list/api
	/// Returned service and command -> receipt callback on the parent object.
	var/list/result_handlers
	/// Published schema -> event callback on the parent object.
	var/list/event_handlers
	/// Movable containers between the parent and its turf, each watched for movement.
	var/list/containers

/datum/component/netdm_node/Initialize(mount = NETDM_MOUNT_FIXED, radio_range = NETDM_NODE_RADIO_RANGE, endpoint_type = "device", domain = "station", mapped_apc = FALSE)
	var/atom/movable/device = parent
	if(!istype(device) || (mapped_apc && !istype(device, /obj/machinery/power/apc)))
		return COMPONENT_INCOMPATIBLE
	if(!istext(endpoint_type) || !length(endpoint_type) || !istext(domain) || !length(domain))
		return COMPONENT_INCOMPATIBLE
	if(!(mount in list(NETDM_MOUNT_FIXED, NETDM_MOUNT_MOBILE)))
		return COMPONENT_INCOMPATIBLE
	if(!isnum(radio_range) || radio_range < 0 || radio_range > NETDM_MAX_RADIO_RANGE)
		return COMPONENT_INCOMPATIBLE
	src.mount = mount
	src.radio_range = round(radio_range)
	src.endpoint_type = endpoint_type
	src.domain = domain
	src.mapped_apc = mapped_apc

/datum/component/netdm_node/RegisterWithParent()
	RegisterSignal(parent, list(COMSIG_MOVABLE_MOVED, COMSIG_MOVABLE_ENTERED_NULLSPACE), PROC_REF(on_moved))
	RegisterSignal(parent, COMSIG_OBJ_SETANCHORED, PROC_REF(on_anchored))
	if(ismachinery(parent))
		RegisterSignal(parent, COMSIG_MACHINERY_SET_MACHINE_STAT, PROC_REF(on_machine_stat))
	var/obj/item/modular_computer/computer = execution_device()
	if(computer)
		RegisterSignal(computer, list(COMSIG_MODULAR_COMPUTER_TURNED_ON, COMSIG_MODULAR_COMPUTER_SHUT_DOWN), PROC_REF(on_power_changed))
	watch_containers()
	if(!mapped_apc)
		SSnetdm_observe.add_node(src)
	// A device that keeps programs on its media needs its endpoint at once: its attach starts them again,
	// even if nobody uses the device afterwards (a reinstalled implant, a reconnected adapter).
	if(length(netdm_kept_programs(parent)))
		endpoint()

/datum/component/netdm_node/UnregisterFromParent()
	UnregisterSignal(parent, list(COMSIG_MOVABLE_MOVED, COMSIG_MOVABLE_ENTERED_NULLSPACE, COMSIG_OBJ_SETANCHORED, COMSIG_MACHINERY_SET_MACHINE_STAT))
	var/obj/item/modular_computer/computer = execution_device()
	if(computer)
		UnregisterSignal(computer, list(COMSIG_MODULAR_COMPUTER_TURNED_ON, COMSIG_MODULAR_COMPUTER_SHUT_DOWN))
	unwatch_containers()
	if(mapped_apc)
		SSnetdm_observe.services?.drop(src)
	else
		SSnetdm_observe.remove_node(src)
	api = null
	result_handlers = null
	event_handlers = null

/// Follows the holder chain so a carried node reports the turf it is actually on.
/datum/component/netdm_node/proc/watch_containers()
	var/atom/movable/body = parent
	var/atom/movable/position_anchor = position_source()
	var/atom/holder = position_anchor == body ? body.loc : position_anchor
	while(istype(holder, /atom/movable) && length(containers) < 16)
		LAZYADD(containers, holder)
		RegisterSignal(holder, list(COMSIG_MOVABLE_MOVED, COMSIG_MOVABLE_ENTERED_NULLSPACE), PROC_REF(on_moved))
		holder = holder.loc

/datum/component/netdm_node/proc/unwatch_containers()
	for(var/atom/movable/holder as anything in containers)
		UnregisterSignal(holder, list(COMSIG_MOVABLE_MOVED, COMSIG_MOVABLE_ENTERED_NULLSPACE))
	containers = null

/datum/component/netdm_node/proc/on_moved()
	SIGNAL_HANDLER
	unwatch_containers()
	watch_containers()
	SSnetdm_observe.node_changed(src)

/datum/component/netdm_node/proc/on_anchored(atom/movable/source, anchorvalue)
	SIGNAL_HANDLER
	SSnetdm_observe.node_changed(src)

/// Power loss, breakage, maintenance and EMP all pass through set_machine_stat().
/// A direct write to machine_stat is seen with the next fact of the node.
/datum/component/netdm_node/proc/on_machine_stat(obj/machinery/source, old_value)
	SIGNAL_HANDLER
	SSnetdm_observe.node_changed(src)

/datum/component/netdm_node/proc/execution_device()
	if(istype(parent, /obj/item/modular_computer) && !istype(parent, /obj/item/modular_computer/pda/silicon))
		return parent
	var/obj/machinery/modular_computer/machine = parent
	return istype(machine) ? machine.cpu : null

/datum/component/netdm_node/proc/on_power_changed()
	SIGNAL_HANDLER
	SSnetdm_observe.node_changed(src)

/// NETDM_STATE_* flags: a machine needs power and must not be broken, under maintenance or
/// EMP-disabled. Other objects have no power state and are always up.
/datum/component/netdm_node/proc/state()
	if(!ismachinery(parent))
		return NETDM_STATE_UP
	var/obj/machinery/machine = parent
	. = 0
	if(!(machine.machine_stat & NOPOWER))
		. |= NETDM_STATE_POWERED
	if(!(machine.machine_stat & (BROKEN|MAINT|EMPED)))
		. |= NETDM_STATE_OPERATIONAL

/datum/component/netdm_node/proc/position_source()
	return parent

/datum/component/netdm_node/implant/position_source()
	var/obj/item/implant/netdm_terminal/implant = parent
	return implant.imp_in

/// The wire fact for this node under `node_id`, or null while the object is in nullspace.
/datum/component/netdm_node/proc/fact(node_id)
	var/atom/movable/body = parent
	var/turf/position = get_turf(position_source())
	if(!position)
		return null
	// Only an object standing on its turf is mounted; anything carried or stored is loose.
	var/anchored_here = body.anchored && body.loc == position
	var/node_state = state()
	var/list/result = list("op" = "device_state", "a" = node_id, "x" = position.x, "y" = position.y, "z" = position.z,
		"mount" = mount, "anchored" = anchored_here ? 1 : 0, "range" = radio_range,
		"powered" = node_state & NETDM_STATE_POWERED ? 1 : 0, "operational" = node_state & NETDM_STATE_OPERATIONAL ? 1 : 0)
	// A computer can keep its network attachment while its programs are paused.
	var/obj/item/modular_computer/computer = execution_device()
	if(computer)
		result["executionPowered"] = computer.netdm_execution_powered() ? 1 : 0
	return result

/datum/component/netdm_node/proc/endpoint()
	if(!mapped_apc && !SSnetdm_observe.nodes[src])
		return null
	return SSnetdm_observe.services.endpoint_for(src, domain)

/// Offer a typed service and its commands together. Each command names a proc on the parent.
/datum/component/netdm_node/proc/offer(service, schema, list/commands, prefix, instance, scope = "domain", minor = 0)
	var/datum/netdm_service_endpoint/target = endpoint()
	if(!target)
		return null
	instance = instance || "[prefix || service].[target.id]"
	var/list/bindings
	for(var/command in commands)
		var/datum/netdm_command_handler/bound_proc/binding = commands[command]
		if(istype(binding))
			if(binding.catalogue_access)
				var/list/access = netdm_station_action_access(service, command)
				if(!islist(access))
					CRASH("Missing station command access for [service]/[command]")
				binding = new /datum/netdm_command_handler/bound_proc(binding.proc_ref, access["required"], access["one_of"], binding.allows_yield)
		else
			binding = netdm_command(commands[command])
		LAZYSET(bindings, command, binding)
	SSnetdm_observe.services.offer(src, instance, service, schema, 1, minor, scope)
	if(bindings)
		LAZYSET(api, instance, bindings)
	else if(api)
		api -= instance
	return instance

/datum/component/netdm_node/proc/command_for(list/item)
	var/list/commands = api?[item["instance"]]
	var/datum/netdm_command_handler/bound_proc/handler = commands?[item["command"]]
	if(handler && !handler.access_allowed(item["commandAccess"]))
		var/static/datum/netdm_command_handler/node_access_denied/denied = new
		return denied
	return handler

/// Command declaration with optional local ID requirements or a shared catalog policy.
/proc/netdm_command(proc_ref, list/required_access, list/one_of_access, allows_yield = FALSE, catalogue_access = FALSE)
	return new /datum/netdm_command_handler/bound_proc(proc_ref, required_access, one_of_access, allows_yield, catalogue_access)

/datum/netdm_command_handler/bound_proc
	var/proc_ref
	var/list/required_access
	var/list/one_of_access
	var/catalogue_access = FALSE

/datum/netdm_command_handler/bound_proc/New(proc_ref, list/required_access, list/one_of_access, allows_yield = FALSE, catalogue_access = FALSE)
	src.proc_ref = proc_ref
	src.required_access = required_access?.Copy()
	src.one_of_access = one_of_access?.Copy()
	src.allows_yield = allows_yield
	src.catalogue_access = catalogue_access
	return ..()

/datum/netdm_command_handler/bound_proc/proc/access_allowed(command_access)
	if(!length(required_access) && !length(one_of_access))
		return TRUE
	var/list/access = netdm_read_command_access(command_access)
	return islist(access) && access_list_matches(access, required_access, one_of_access)

/datum/netdm_command_handler/bound_proc/execute(datum/target, list/item)
	return call(target, proc_ref)(item)

/datum/netdm_command_handler/node_access_denied/execute(datum/target, list/item)
	return "access_denied"

/// Send from this component. Admission callbacks and the eventual command answer are separate.
/datum/component/netdm_node/proc/request_service(instance, command, key, list/arguments, datum/callback/on_accept, timeout_ticks = 50, command_access, effect = FALSE)
	return SSnetdm_observe.services.request(src, instance, command, key, arguments, on_accept, timeout_ticks, command_access, effect)

/datum/component/netdm_node/proc/subscribe(key, instance, schema, major, projection)
	return SSnetdm_observe.services.want(src, key, instance, schema, major, projection)

/datum/component/netdm_node/proc/publish(instance, list/payload, datum/callback/on_accept)
	return SSnetdm_observe.services.publish(src, instance, payload, on_accept)

/// Listen for typed replies addressed to the component's endpoint.
/datum/component/netdm_node/proc/receive_results(service, list/commands)
	for(var/command in commands)
		var/key = "[service]/[command]"
		LAZYSET(result_handlers, key, new /datum/netdm_effect_handler/bound_proc(commands[command]))

/// Listen for publications delivered to the component's subscriptions.
/datum/component/netdm_node/proc/receive_events(list/schemas)
	for(var/schema in schemas)
		LAZYSET(event_handlers, schema, new /datum/netdm_effect_handler/bound_proc(schemas[schema]))

/datum/component/netdm_node/proc/effect_for(list/item)
	if(item["kind"] == "result")
		return result_handlers?["[item["serviceType"]]/[item["command"]]"]
	if(item["kind"] == "event")
		return event_handlers?[item["schema"]]
	return null

/datum/netdm_effect_handler/bound_proc
	var/proc_ref

/datum/netdm_effect_handler/bound_proc/New(proc_ref)
	src.proc_ref = proc_ref
	return ..()

/datum/netdm_effect_handler/bound_proc/apply(datum/target, list/item)
	return call(target, proc_ref)(item)

/datum/component/netdm_node/proc/describe()
	var/atom/movable/device = parent
	var/list/profile = list("endpointType" = endpoint_type, "displayName" = copytext(display_name || device.name, 1, 81),
		"domain" = domain, "class" = host_class, "capacityCu" = capacity_cu, "rateCu" = rate_cu,
		"memorySlots" = memory_slots, "security" = security, "ids" = ids, "maxPresences" = max_presences,
		"radioRange" = radio_range, "wired" = mapped_apc || (mount == NETDM_MOUNT_FIXED && device.anchored && isturf(device.loc)))
	if(!isnull(storage_bytes))
		profile["storageBytes"] = storage_bytes
	return profile

/// Dynamic attachments can use the same component as objects declaring a permanent endpoint.
/proc/netdm_make_node(atom/movable/target, mount = NETDM_MOUNT_FIXED, radio_range = NETDM_NODE_RADIO_RANGE, endpoint_type = "device", domain = "station", mapped_apc = FALSE)
	return target.AddComponent(/datum/component/netdm_node, mount, radio_range, endpoint_type, domain, mapped_apc)
