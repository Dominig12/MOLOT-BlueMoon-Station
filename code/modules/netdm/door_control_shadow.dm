/// Real-time window for a press to attach its button and doors.
#define NETDM_DOORS_ATTACH (5 SECONDS)
/// Allow the attachment window, the command's lifetime and the return receipt before comparison.
#define NETDM_DOORS_SETTLE (NETDM_DOORS_ATTACH + 5 SECONDS)
/// Legacy doors finish moving within this time after a press; their state then is what the press left.
#define NETDM_DOORS_MOTION (3 SECONDS)
/// Mirrored presses kept at once; the oldest is compared early beyond this.
#define NETDM_DOORS_PRESSES 128
/// Doors one press may command over the network; a larger press is a compatibility exception.
#define NETDM_DOORS_FANOUT 32
/// How long the network may carry a door command, in Host ticks of 100 ms.
#define NETDM_DOORS_TTL_TICKS 30
/// Spread map registration over Observe fires. The shared world node budget still applies.
#define NETDM_DOORS_PREWARM_BATCH 8

/**
 * Mapped buttons and their tagged doors join in batches after the first network snapshot.
 * A controller plans an absolute state for each door. This datum owns admission, transport,
 * deduplication and receipts. The receiving door applies the plan after delivery.
 */
/datum/netdm_door_shadow
	parent_type = /datum/netdm_integration
	/// Doors move only by network command. The flag also labels the recorded outcome.
	var/authoritative = TRUE
	/// Door weakref -> its instance door.<endpoint>, and back.
	var/list/instances = list()
	var/list/by_instance = list()
	/// Weak refs collected while the map initializes. Buttons establish channels before doors are matched.
	var/list/prewarm_buttons = list()
	var/list/prewarm_doors = list()
	var/list/prewarm_channels = list()
	/// Press ID -> record, oldest first.
	var/list/presses = list()
	/// Press ID -> TRUE while some of its doors wait for their endpoints to attach.
	var/list/warming = list()
	/// Operation ID -> list(press ID, door instance), for the receipts.
	var/list/operations = list()
	/// Presses and operation IDs belong to the service lane session that received them.
	var/session_epoch = 0
	var/serial = 0
	var/list/counters = list("buttons" = 0, "presses" = 0, "mirrored" = 0, "commands" = 0, "compared" = 0, "reached" = 0,
		"missed" = 0, "kept" = 0, "differs" = 0, "duplicates" = 0, "receipts" = 0, "lane_full" = 0, "exceptions" = 0, "cold" = 0)
	var/list/reasons = list()
	var/list/exceptions = list()
	/// Press to arrival at the door, and press to the receipt back at the button, microseconds.
	/// A command that had to wait for its endpoints to attach counts in cold_arrivals instead.
	var/list/arrivals = list()
	var/list/cold_arrivals = list()
	var/list/round_trips = list()
	var/list/notes = list()

/datum/netdm_door_shadow/setup(datum/netdm_service_lane/lane)
	lane.dispatcher.allow_command("machine.door", "set_state", new /datum/netdm_command_handler/door_set_state)
	lane.dispatcher.allow_result("set_state", new /datum/netdm_effect_handler/door_state, "machine.door")
	lane.dispatcher.allow_command("machine.door", "control", new /datum/netdm_command_handler/airlock_panel)
	lane.dispatcher.allow_result("control", new /datum/netdm_effect_handler/airlock_panel, "machine.door")
	lane.dispatcher.allow_command("machine.door", "netrun_control", new /datum/netdm_command_handler/netrun_airlock)
	lane.dispatcher.allow_result("netrun_control", new /datum/netdm_effect_handler/netrun_airlock_result, "machine.door")
	// Machine control is always a network command, not a second legacy path.

/datum/netdm_door_shadow/reset_session()
	session_epoch++
	for(var/id in warming)
		var/list/record = presses[id]
		if(record)
			finish_waiting(record, "session_reset")
	warming.Cut()
	operations.Cut()

/// A button joins the network as a fixed node with an endpoint. Returns the node.
/datum/netdm_door_shadow/proc/add_button(obj/machinery/button/button)
	var/datum/component/netdm_node/node = device_node(button)
	if(!node)
		return null
	var/datum/netdm_service_lane/lane = SSnetdm_observe.services
	if(!lane.by_node[node])
		if(!lane.endpoint_for(node))
			return null
		counters["buttons"]++
	return node

/// A door is a fixed node offering door.<endpoint>. Returns the instance.
/datum/netdm_door_shadow/proc/add_door(obj/machinery/door/door)
	if(QDELETED(door))
		return null
	var/datum/weakref/door_ref = WEAKREF(door)
	if(instances[door_ref])
		return instances[door_ref]
	var/datum/component/netdm_node/node = device_node(door)
	var/datum/netdm_service_endpoint/endpoint = node ? SSnetdm_observe.services?.endpoint_for(node) : null
	if(!endpoint)
		return null
	var/instance = "door.[endpoint.id]"
	SSnetdm_observe.services.offer(node, instance, "machine.door", "machine.door_set", 1)
	instances[door_ref] = instance
	by_instance[instance] = door_ref
	RegisterSignal(door, COMSIG_PARENT_QDELETING, PROC_REF(on_door_deleted))
	return instance

/// The component drops the endpoint. Remove the matching door entries before Destroy clears the weak reference.
/datum/netdm_door_shadow/proc/on_door_deleted(obj/machinery/door/door)
	SIGNAL_HANDLER
	var/datum/weakref/door_ref = door.weak_reference
	var/instance = instances[door_ref]
	if(instance)
		instances -= door_ref
		by_instance -= instance

/datum/netdm_door_shadow/proc/node_id(atom/movable/thing)
	var/datum/component/netdm_node/node = thing?.GetComponent(/datum/component/netdm_node)
	return node ? SSnetdm_observe.services.node_id(node) : null

/datum/netdm_door_shadow/proc/device_node(atom/movable/device)
	var/datum/component/netdm_node/node = device.GetComponent(/datum/component/netdm_node)
	if(node)
		return SSnetdm_observe.nodes[node] ? node : null
	node = netdm_make_node(device)
	if(node && SSnetdm_observe.nodes[node])
		return node
	qdel(node)
	return null

/datum/netdm_door_shadow/proc/mapped_button_channel(obj/machinery/button/button)
	var/obj/item/assembly/control/control = button.device
	return istype(control) ? control.netdm_mapped_channel() : null

/datum/netdm_door_shadow/proc/queue_mapped_button(obj/machinery/button/button)
	if(mapped_button_channel(button))
		prewarm_buttons += WEAKREF(button)

/datum/netdm_door_shadow/proc/queue_mapped_door(obj/machinery/door/door)
	if(door.netdm_control_channel())
		prewarm_doors += WEAKREF(door)

/datum/netdm_door_shadow/proc/tick_prewarm()
	if(!SSnetdm_observe.published)
		return
	var/remaining = NETDM_DOORS_PREWARM_BATCH
	while(remaining && length(prewarm_buttons))
		remaining--
		var/datum/weakref/button_ref = prewarm_buttons[prewarm_buttons.len]
		prewarm_buttons.len--
		var/obj/machinery/button/button = button_ref.resolve()
		if(!button || !button.anchored || !isturf(button.loc) || !is_station_level(button.z) || is_antag_training_atom(button))
			continue
		var/channel = mapped_button_channel(button)
		if(channel && add_button(button))
			prewarm_channels[channel] = TRUE
	while(remaining && length(prewarm_doors))
		remaining--
		var/datum/weakref/door_ref = prewarm_doors[prewarm_doors.len]
		prewarm_doors.len--
		var/obj/machinery/door/door = door_ref.resolve()
		if(!door || !door.anchored || !isturf(door.loc) || !is_station_level(door.z) || is_antag_training_atom(door))
			continue
		var/channel = door.netdm_control_channel()
		if(channel && prewarm_channels[channel])
			add_door(door)

// ---- Legacy side -----------------------------------------------------------------------------

/// Admit a button press and let its controller produce the commands.
/datum/netdm_door_shadow/proc/plan(obj/item/assembly/control/control)
	counters["presses"]++
	var/obj/machinery/button/button = control.loc
	if(!istype(button) || !add_button(button))
		return exception("not_button")
	var/list/doors = control.netdm_plan_doors(authoritative)
	if(isnull(doors))
		return exception("no_function")
	if(!length(doors))
		return exception("no_doors")
	if(length(doors) > NETDM_DOORS_FANOUT)
		return exception("fanout")
	return list("button" = button, "doors" = doors)

/datum/netdm_door_shadow/proc/exception(name)
	counters["exceptions"]++
	exceptions[name]++
	return null

/// Submit the controller's absolute state for each admitted door.
/datum/netdm_door_shadow/proc/mirror(list/plan)
	var/obj/machinery/button/button = plan["button"]
	var/datum/component/netdm_node/node = button.GetComponent(/datum/component/netdm_node)
	if(QDELETED(button) || !node)
		return
	var/id = "d-[++serial]-[copytext(md5("[world.time][rand()]"), 1, 7)]"
	var/list/record = list("id" = id, "created" = world.time, "created_us" = netdm_now_us(), "button" = WEAKREF(button),
		"targets" = list(), "wanted" = list(), "arrived" = list(), "states" = list(), "ops" = list(),
		"authoritative" = authoritative, "user" = usr ? WEAKREF(usr) : null,
		"session_epoch" = session_epoch, "attach_deadline" = REALTIMEOFDAY + NETDM_DOORS_ATTACH)
	presses[id] = record
	if(length(presses) > NETDM_DOORS_PRESSES)
		compare(presses[presses[1]])
	counters["mirrored"]++
	record["queued"] = list()
	record["cold"] = list()
	var/list/doors = plan["doors"]
	for(var/obj/machinery/door/door as anything in doors)
		if(QDELETED(door))
			continue
		var/list/wanted = doors[door]
		var/instance = instances[WEAKREF(door)] || add_door(door)
		if(!instance)
			continue
		record["targets"][instance] = WEAKREF(door)
		record["wanted"][instance] = wanted
		record["queued"][instance] = TRUE
	send_ready(record, FALSE)
	if(length(record["queued"]))
		warming[id] = TRUE
	// A press is an interactive action: its commands leave now, outside the subsystem's pump.
	SSnetdm_observe.services.flush_invokes()

/// Sends the commands of a press whose button and doors are attached. `cold`: they had to wait for that.
/datum/netdm_door_shadow/proc/send_ready(list/record, cold, now = REALTIMEOFDAY)
	if(now >= record["attach_deadline"])
		finish_waiting(record, "not_attached")
		return
	var/datum/weakref/button_ref = record["button"]
	var/obj/machinery/button/button = button_ref.resolve()
	var/datum/component/netdm_node/node = button?.GetComponent(/datum/component/netdm_node)
	var/datum/netdm_service_endpoint/button_endpoint = node ? SSnetdm_observe.services.by_node[node] : null
	if(!button_endpoint?.attached_node)
		return
	var/list/queued = record["queued"]
	for(var/instance in queued.Copy())
		var/datum/weakref/door_ref = record["targets"][instance]
		var/obj/machinery/door/door = door_ref.resolve()
		var/datum/component/netdm_node/door_node = door?.GetComponent(/datum/component/netdm_node)
		if(door && (!door_node || !SSnetdm_observe.services.ready(door_node, instance)))
			continue
		queued -= instance
		if(!door)
			record["states"][instance] = "door_gone"
			continue
		var/list/wanted = record["wanted"][instance]
		var/list/arguments = wanted.Copy()
		arguments["press"] = record["id"]
		var/list/entry = SSnetdm_observe.services.invoke_effect(node, instance, "set_state", "[record["id"]].[copytext(instance, 6)]", arguments,
			CALLBACK(src, PROC_REF(accepted), record["id"], instance), NETDM_DOORS_TTL_TICKS)
		if(!entry)
			record["states"][instance] = "lane_full"
			counters["lane_full"]++
			continue
		counters["commands"]++
		if(cold)
			record["cold"][instance] = TRUE

/datum/netdm_door_shadow/proc/finish_waiting(list/record, reason)
	var/list/queued = record["queued"]
	for(var/instance in queued)
		record["states"][instance] = reason
	queued.Cut()

// ---- netDM side ------------------------------------------------------------------------------

/datum/netdm_door_shadow/proc/accepted(id, instance, list/entry, list/reply)
	var/list/record = presses[id]
	if(!record || record["session_epoch"] != session_epoch)
		return
	var/list/result = reply["result"]
	var/list/value = islist(result) ? result["value"] : null
	if(reply["ok"] && islist(value) && !isnull(value["operationId"]))
		operations["[value["operationId"]]"] = list(id, instance)
		record["ops"][instance] = "[value["operationId"]]"
	else
		record["states"][instance] = "host_[reply["error"] || "refused"]"

/// The command reached the door's node. Shadow records the arrival once and answers the door's state.
/datum/netdm_door_shadow/proc/received(obj/machinery/door/door, list/item)
	var/list/payload = item["payload"]
	var/press = islist(payload) ? payload["press"] : null
	var/instance = item["instance"]
	if(!istext(press))
		return "invalid_press"
	var/list/record = presses[press]
	if(record && record["session_epoch"] != session_epoch)
		return "session_reset"
	var/datum/weakref/button_ref = record?["button"]
	var/datum/netdm_service_lane/lane = SSnetdm_observe.services
	var/obj/machinery/button/button = button_ref?.resolve()
	var/datum/weakref/door_ref = record?["targets"]?[instance]
	if(!button || lane.registry.resolve(item["producer"], item["producerGeneration"]) != button || door_ref?.resolve() != door)
		return "invalid_press"
	var/first = TRUE
	if(isnull(record["arrived"][instance]))
		record["arrived"][instance] = netdm_now_us() - record["created_us"]
	else
		counters["duplicates"]++
		first = FALSE
	if(!record["authoritative"])
		return list("result" = door.netdm_control_state(press, FALSE, "shadow"))
	if(!first)
		return list("result" = door.netdm_control_state(press, FALSE, "duplicate"))
	var/datum/weakref/user_ref = record?["user"]
	return list("result" = door.netdm_apply_controls(record["wanted"][instance], user_ref?.resolve(), press))

/obj/machinery/door/proc/netdm_control_channel()
	return null

/obj/machinery/door/airlock/netdm_control_channel()
	return id_tag ? "airlock:[id_tag]" : null

/obj/machinery/door/poddoor/netdm_control_channel()
	return id ? "blast:[id]" : null

/// Sample the requested controls. An authoritative button toggles them when it builds its absolute command.
/obj/machinery/door/airlock/proc/netdm_control_values(functions, toggle)
	. = list()
	if(functions & BOLTS)
		.["bolted"] = (!!locked != !!toggle)
	if(functions & IDSCAN)
		.["id_scan"] = (!aiDisabledIdScanner != !!toggle)
	if(functions & SHOCK)
		.["shocked"] = (!!secondsElectrified != !!toggle)
	if(functions & SAFE)
		.["safety"] = (!!safe != !!toggle)

/// Authoritative: the door takes the absolute state the command carries. What it cannot do is named in the reason.
/obj/machinery/door/proc/netdm_apply_controls(list/payload, mob/user, press, changed = FALSE, reason)
	var/wanted_state = payload["state"]
	if(wanted_state == "open" && density)
		INVOKE_ASYNC(src, PROC_REF(open))
		changed = TRUE
	else if(wanted_state == "closed" && !density)
		INVOKE_ASYNC(src, PROC_REF(close))
		changed = TRUE
	if(user && wanted_state)
		log_remote_use(user, wanted_state == "open" ? "opened" : "closed", "network button")
	return netdm_control_state(press, changed, reason)

/obj/machinery/door/airlock/netdm_apply_controls(list/payload, mob/user, press, changed = FALSE, reason)
	if(!isnull(payload["bolted"]) && locked != !!payload["bolted"])
		if(wires.is_cut(WIRE_BOLTS) || !hasPower())
			reason = "refused_bolts"
		else
			locked = !!payload["bolted"]
			update_icon()
			changed = TRUE
			if(user)
				log_remote_use(user, locked ? "bolted" : "unbolted", "network button")
	if(!isnull(payload["id_scan"]) && aiDisabledIdScanner != !payload["id_scan"])
		aiDisabledIdScanner = !payload["id_scan"]
		changed = TRUE
	if(!isnull(payload["shocked"]) && !!secondsElectrified != !!payload["shocked"])
		secondsElectrified = payload["shocked"] ? -1 : 0
		changed = TRUE
		if(payload["shocked"] && user)
			log_combat(user, src, "electrified")
	if(!isnull(payload["safety"]) && safe != !!payload["safety"])
		safe = !!payload["safety"]
		changed = TRUE
	return ..(payload, user, press, changed, reason)

/obj/machinery/door/proc/netdm_control_state(press, changed, reason)
	var/list/state = list("press" = press, "state" = density ? "closed" : "open", "changed" = changed ? TRUE : FALSE)
	if(reason)
		state["reason"] = reason
	return state

/obj/machinery/door/airlock/netdm_control_state(press, changed, reason)
	. = ..()
	.["bolted"] = locked ? TRUE : FALSE

/// The door's answer came back to the button over the network.
/datum/netdm_door_shadow/proc/receipt(atom/button, list/item)
	counters["receipts"]++
	var/list/link = operations["[item["operationId"]]"]
	if(!link)
		return TRUE
	operations -= "[item["operationId"]]"
	var/list/record = presses[link[1]]
	if(!record)
		return TRUE
	var/list/payload = item["payload"]
	record["states"][link[2]] = islist(payload) ? (payload["reason"] || "answered") : (item["outcome"] || "no_result")
	if(islist(payload))
		push(round_trips, netdm_now_us() - record["created_us"])
	return TRUE

// ---- Comparison ------------------------------------------------------------------------------

/datum/netdm_door_shadow/tick()
	tick_prewarm()
	if(length(warming))
		var/now = REALTIMEOFDAY
		for(var/id in warming)
			var/list/record = presses[id]
			if(record)
				send_ready(record, TRUE, now)
				if(length(record["queued"]))
					continue
			warming -= id
		SSnetdm_observe.services.flush_invokes()
	for(var/id in presses)
		var/list/record = presses[id]
		if(world.time < record["created"] + NETDM_DOORS_MOTION)
			break
		if(!record["ended"])
			record_end(record)
	while(length(presses))
		var/list/record = presses[presses[1]]
		if(world.time < record["created"] + NETDM_DOORS_SETTLE)
			break
		compare(record)

/// Where each door of a press stands once the legacy doors have moved: "" when the press put it there, otherwise
/// what it kept ("state", "bolts"). Taken before the comparison, so a later press does not hide it.
/datum/netdm_door_shadow/proc/record_end(list/record)
	var/list/ended = list()
	record["ended"] = ended
	for(var/instance in record["targets"])
		var/list/wanted = record["wanted"][instance]
		var/datum/weakref/door_ref = record["targets"][instance]
		var/obj/machinery/door/door = door_ref.resolve()
		if(!door || !wanted)
			continue
		var/list/now = door.netdm_control_state(null, FALSE, null)
		var/list/differs = list()
		if(wanted["state"] && wanted["state"] != now["state"])
			differs += "state"
		if(!isnull(wanted["bolted"]) && wanted["bolted"] != now["bolted"])
			differs += "bolts"
		ended[instance] = jointext(differs, "+")

/// Each door of a mirrored press: reached over the network or missed with a reason, and whether it ended where
/// the press put it. A legacy door that did not (no power, welded, held open by something) refuses the same
/// command under netDM authority too.
/datum/netdm_door_shadow/proc/compare(list/record)
	if(!record["ended"])
		record_end(record)
	presses -= record["id"]
	warming -= record["id"]
	if(record["session_epoch"] == session_epoch)
		for(var/instance in record["ops"])
			operations -= record["ops"][instance]
	for(var/instance in record["targets"])
		counters["compared"]++
		if(isnull(record["arrived"][instance]))
			counters["missed"]++
			explain(record, instance)
			continue
		counters["reached"]++
		if(record["cold"][instance])
			counters["cold"]++
			push(cold_arrivals, record["arrived"][instance])
		else
			push(arrivals, record["arrived"][instance])
		var/differs = record["ended"][instance]
		if(isnull(differs))
			continue
		if(length(differs))
			counters["differs"]++
			var/datum/weakref/door_ref = record["targets"][instance]
			var/obj/machinery/door/door = door_ref.resolve()
			note("[record["id"]] -> [instance]: legacy door kept [differs] ([door?.type])")
		else
			counters["kept"]++

/// Why the command missed a door: the state recorded on the way, or the command's outcome from the Host.
/datum/netdm_door_shadow/proc/explain(list/record, instance)
	var/state = record["states"][instance]
	var/operation = record["ops"][instance]
	if(record["session_epoch"] != session_epoch)
		operation = null
		state = state || "session_reset"
	var/datum/weakref/button_ref = record["button"]
	var/obj/machinery/button/button = button_ref.resolve()
	var/datum/component/netdm_node/node = button?.GetComponent(/datum/component/netdm_node)
	if(state || !operation || !node || !SSnetdm_observe.services.query_command(node, operation, CALLBACK(src, PROC_REF(explained), record["id"], instance)))
		reasons[state || "unanswered"]++
		note("[record["id"]] -> [instance]: [state || "unanswered"]")

/datum/netdm_door_shadow/proc/explained(id, instance, list/reply)
	var/list/result = reply["result"]
	var/list/value = islist(result) ? result["value"] : null
	var/reason = islist(value) ? (value["outcomeReason"] || value["outcome"]) : "status_[reply["error"]]"
	reasons[reason || "unknown"]++
	note("[id] -> [instance]: [reason]")

/datum/netdm_door_shadow/proc/push(list/samples, value)
	samples += value
	if(length(samples) > 256)
		samples.Cut(1, 2)

/datum/netdm_door_shadow/proc/note(text)
	notes += text
	if(length(notes) > 16)
		notes.Cut(1, 2)

/datum/netdm_door_shadow/proc/percentile_ms(list/samples, fraction)
	if(!length(samples))
		return null
	var/list/sorted = sortTim(samples.Copy(), GLOBAL_PROC_REF(cmp_numeric_asc))
	return round(sorted[clamp(CEILING(length(sorted) * fraction, 1), 1, length(sorted))] / 1000, 0.1)

/datum/netdm_door_shadow/proc/state()
	var/list/reason_text = list()
	for(var/reason in reasons)
		reason_text += "[reason]:[reasons[reason]]"
	var/list/exception_text = list()
	for(var/exception in exceptions)
		exception_text += "[exception]:[exceptions[exception]]"
	return "doors buttons=[counters["buttons"]] doors=[length(instances)] presses=[counters["presses"]] mirrored=[counters["mirrored"]] \
		commands=[counters["commands"]] compared=[counters["compared"]] reached=[counters["reached"]] missed=[counters["missed"]] \
		kept=[counters["kept"]] differs=[counters["differs"]] duplicates=[counters["duplicates"]] receipts=[counters["receipts"]] \
		lane_full=[counters["lane_full"]] pending=[length(presses)] arrival_p50=[percentile_ms(arrivals, 0.5)]ms \
		arrival_p95=[percentile_ms(arrivals, 0.95)]ms cold=[counters["cold"]] cold_p50=[percentile_ms(cold_arrivals, 0.5)]ms \
		cold_p95=[percentile_ms(cold_arrivals, 0.95)]ms warming=[length(warming)] round_trip_p95=[percentile_ms(round_trips, 0.95)]ms \
		reasons=[jointext(reason_text, ",")] exceptions=[jointext(exception_text, ",")]"

/datum/netdm_command_handler/door_set_state/execute(datum/target, list/item)
	if(!SSnetdm_observe.doors || !istype(target, /obj/machinery/door))
		return "not_door"
	return SSnetdm_observe.doors.received(target, item)

/datum/netdm_effect_handler/door_state/apply(datum/target, list/item)
	if(!SSnetdm_observe.doors)
		return "no_doors"
	return SSnetdm_observe.doors.receipt(target, item)

/datum/netdm_command_handler/netrun_airlock
	allows_yield = TRUE

/obj/machinery/door/airlock/proc/netrun_can_operate(mob/living/operator)
	if(QDELETED(src) || QDELETED(operator) || operator.stat || operator.incapacitated() || !(operator.mobility_flags & MOBILITY_UI))
		return FALSE
	if(QDELETED(wires) || (obj_flags & EMAGGED) || detonated || (machine_stat & (BROKEN|MAINT|EMPED)) || !hasPower() || !canAIControl(operator))
		return FALSE
	if(netdm_panel_allowed(operator))
		return TRUE
	if(!allowed(operator))
		return FALSE
	// The unrestricted exit side is a local interaction, not a remote access credential.
	return emergency || !unrestricted_side(operator) || Adjacent(operator) || check_access(operator.get_idcard())

/datum/netdm_command_handler/netrun_airlock/execute(datum/target, list/item)
	var/obj/machinery/door/airlock/door = target
	if(!istype(door))
		return "unsupported_command"
	var/mob/living/operator = SSnetdm_observe?.netrun?.operator_for(item["producer"], item["producerGeneration"], item["actor"], item["operatorSession"])
	if(!operator)
		return "access_denied"
	var/state = item["payload"]?["state"]
	if(state != "open" && state != "closed")
		return "invalid_state"
	if(!door.hasPower())
		return "door_offline"
	if(!door.netrun_can_operate(operator))
		return "access_denied"
	if(door.operating)
		return "door_busy"
	var/closed = state == "closed"
	var/changed = door.density != closed
	if(changed)
		var/applied = closed ? door.close() : door.open()
		if(QDELETED(door))
			return "door_gone"
		if(!applied || door.density != closed)
			return "door_blocked"
		door.log_remote_use(operator, closed ? "closed" : "opened", "NETRUN")
	return list("result" = list("state" = state, "changed" = changed))

/// The routed reply is consumed after the source endpoint has been resolved by the dispatcher.
/datum/netdm_effect_handler/netrun_airlock_result/apply(datum/target, list/item)
	return TRUE

/// The receipt confirms queueing. Opening and closing can yield during the actual animation.
/datum/netdm_command_handler/airlock_panel/execute(datum/target, list/item)
	var/obj/machinery/door/airlock/door = target
	if(!istype(door))
		return "unsupported_command"
	var/datum/netdm_diagnostics/diagnostics = SSnetdm_observe?.diagnostics
	var/list/payload = item["payload"]
	var/list/request = diagnostics?.claim_machine_action(item, door, payload, "door", "action")
	var/datum/weakref/operator_ref = request?["operator"]
	if(!request || !door.netdm_panel_allowed(operator_ref?.resolve()))
		return "access_denied"
	INVOKE_ASYNC(diagnostics, TYPE_PROC_REF(/datum/netdm_diagnostics, run_airlock_panel_action), request)
	return list("result" = list("ticket" = payload["ticket"], "accepted" = TRUE))

/datum/netdm_diagnostics/proc/run_airlock_panel_action(list/request)
	if(!machine_action_window(request))
		return
	var/datum/weakref/target_ref = request["target"]
	var/datum/weakref/operator_ref = request["operator"]
	var/obj/machinery/door/airlock/door = target_ref?.resolve()
	var/mob/living/operator = operator_ref?.resolve()
	if(!door?.netdm_panel_allowed(operator))
		request["door_outcome"] = "rejected"
		request["door_reason"] = door ? "access_denied" : "door_gone"
	else
		var/was_open = !door.density
		var/was_bolted = !!door.locked
		var/applied = door.apply_panel_action(request["action"], operator, operator, "netDM control panel")
		if(QDELETED(door))
			request["door_outcome"] = "rejected"
			request["door_reason"] = "door_gone"
		else
			request["door_open"] = !door.density
			request["door_bolted"] = !!door.locked
			request["changed"] = was_open != request["door_open"] || was_bolted != request["door_bolted"]
			request["door_outcome"] = applied ? "applied" : "rejected"
			request["door_reason"] = applied ? null : "door_blocked"
	finish_airlock_panel_action(request)

/datum/netdm_effect_handler/airlock_panel/apply(datum/target, list/item)
	SSnetdm_observe?.diagnostics?.airlock_panel_received(item)
	return TRUE

/datum/netdm_diagnostics/proc/airlock_panel_received(list/item)
	var/list/request = machine_action_receipt(item, "door")
	var/list/payload = item["payload"]
	if(!request || !payload?["accepted"])
		return
	request["receipt_received"] = TRUE
	finish_airlock_panel_action(request)

/datum/netdm_diagnostics/proc/finish_airlock_panel_action(list/request)
	if(!request["receipt_received"] || !request["door_outcome"])
		return
	var/datum/netdm_space/window = machine_action_window(request)
	window?.finish_machine_command(request["door_outcome"], request["door_reason"])

#undef NETDM_DOORS_SETTLE
#undef NETDM_DOORS_ATTACH
#undef NETDM_DOORS_MOTION
#undef NETDM_DOORS_PRESSES
#undef NETDM_DOORS_FANOUT
#undef NETDM_DOORS_TTL_TICKS
#undef NETDM_DOORS_PREWARM_BATCH
