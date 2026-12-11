/// Real-time window for a press to attach its button and doors.
#define NETDM_DOORS_ATTACH (5 SECONDS)
/// Allow time to attach, deliver the command and return the receipt.
#define NETDM_DOORS_SETTLE (NETDM_DOORS_ATTACH + 5 SECONDS)
/// Press records kept at once; the oldest is summarized early beyond this.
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
/datum/netrun_door_service
	parent_type = /datum/netdm_integration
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
	var/list/counters = list("buttons" = 0, "presses" = 0, "submitted" = 0, "commands" = 0, "compared" = 0, "reached" = 0,
		"missed" = 0, "kept" = 0, "differs" = 0, "duplicates" = 0, "receipts" = 0, "lane_full" = 0, "exceptions" = 0, "cold" = 0)
	var/list/reasons = list()
	var/list/exceptions = list()
	/// Press to arrival at the door, and press to the receipt back at the button, microseconds.
	/// A command that had to wait for its endpoints to attach counts in cold_arrivals instead.
	var/list/arrivals = list()
	var/list/cold_arrivals = list()
	var/list/round_trips = list()
	var/list/notes = list()

/datum/netrun_door_service/setup(datum/netdm_service_lane/lane)
	lane.dispatcher.allow_result("control", new /datum/netdm_effect_handler/airlock_panel, "machine.door")

/datum/netrun_door_service/reset_session()
	session_epoch++
	for(var/id in warming)
		var/list/record = presses[id]
		if(record)
			finish_waiting(record, "session_reset")
	warming.Cut()
	operations.Cut()

/// A button joins the network as a fixed node with an endpoint. Returns the node.
/datum/netrun_door_service/proc/add_button(obj/machinery/button/button)
	var/datum/component/netdm_node/node = button.GetComponent(/datum/component/netdm_node) || button.InitNetNode(TRUE)
	return node?.endpoint() ? node : null

/// A door is a fixed node offering door.<endpoint>. Returns the instance.
/datum/netrun_door_service/proc/add_door(obj/machinery/door/door)
	if(QDELETED(door))
		return null
	var/datum/weakref/door_ref = WEAKREF(door)
	var/datum/component/netdm_node/node = door.GetComponent(/datum/component/netdm_node) || door.InitNetNode(TRUE)
	var/datum/netdm_service_endpoint/endpoint = node?.endpoint()
	var/previous = instances[door_ref]
	if(previous && endpoint?.services[previous])
		return previous
	var/instance = door.netdm_offer_door(node)
	if(!instance)
		return null
	if(previous)
		by_instance -= previous
	else
		RegisterSignal(door, COMSIG_PARENT_QDELETING, PROC_REF(on_door_deleted))
	instances[door_ref] = instance
	by_instance[instance] = door_ref
	return instance

/obj/machinery/door/proc/netdm_offer_door(datum/component/netdm_node/node)
	return node?.offer("machine.door", "machine.door_set", netdm_door_commands(), prefix = "door")

/obj/machinery/door/proc/netdm_door_commands()
	return list(
		"set_state" = netdm_command(PROC_REF(netdm_set_door_state), allows_yield = TRUE),
		"diagnose" = PROC_REF(netdm_diagnose),
	)

/obj/machinery/door/airlock/netdm_door_commands()
	var/list/commands = ..()
	commands["control"] = PROC_REF(netdm_control_panel)
	commands["netrun_control"] = netdm_command(PROC_REF(netdm_control_airlock), allows_yield = TRUE)
	return commands

/// The component drops the endpoint. Remove the matching door entries before Destroy clears the weak reference.
/datum/netrun_door_service/proc/on_door_deleted(obj/machinery/door/door)
	SIGNAL_HANDLER
	var/datum/weakref/door_ref = door.weak_reference
	var/instance = instances[door_ref]
	if(instance)
		instances -= door_ref
		by_instance -= instance

/datum/netrun_door_service/proc/node_id(atom/movable/thing)
	var/datum/component/netdm_node/node = thing?.GetComponent(/datum/component/netdm_node)
	return node ? SSnetdm_observe.services.node_id(node) : null

/datum/netrun_door_service/proc/mapped_button_channel(obj/machinery/button/button)
	var/obj/item/assembly/control/control = button.device
	return istype(control) ? control.netdm_mapped_channel() : null

/// Fixed station buttons and explicitly registered buttons use netDM while the route is unavailable.
/obj/machinery/button/proc/netdm_door_button_eligible()
	return anchored && isturf(loc) && !is_antag_training_atom(src) && (is_station_level(z) || GetComponent(/datum/component/netdm_node))

/datum/netrun_door_service/proc/queue_mapped_button(obj/machinery/button/button)
	if(mapped_button_channel(button))
		prewarm_buttons += WEAKREF(button)

/datum/netrun_door_service/proc/queue_mapped_door(obj/machinery/door/door)
	if(door.netdm_control_channel())
		prewarm_doors += WEAKREF(door)

/datum/netrun_door_service/proc/tick_prewarm()
	if(!SSnetdm_observe.published)
		return
	var/remaining = NETDM_DOORS_PREWARM_BATCH
	while(remaining && length(prewarm_buttons))
		remaining--
		var/datum/weakref/button_ref = prewarm_buttons[prewarm_buttons.len]
		prewarm_buttons.len--
		var/obj/machinery/button/button = button_ref.resolve()
		if(!button?.netdm_door_button_eligible())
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

/// Admit a button press and let its controller produce the commands.
/datum/netrun_door_service/proc/plan(obj/item/assembly/control/control)
	counters["presses"]++
	var/obj/machinery/button/button = control.loc
	if(!istype(button) || !add_button(button))
		return exception("not_button")
	var/list/doors = control.netdm_plan_doors()
	if(isnull(doors))
		return exception("no_function")
	if(!length(doors))
		return exception("no_doors")
	if(length(doors) > NETDM_DOORS_FANOUT)
		return exception("fanout")
	return list("button" = button, "doors" = doors)

/datum/netrun_door_service/proc/exception(name)
	counters["exceptions"]++
	exceptions[name]++
	return null

/// Submit the controller's absolute state for each admitted door.
/datum/netrun_door_service/proc/submit_press(list/plan)
	var/obj/machinery/button/button = plan["button"]
	var/datum/component/netdm_node/node = button.GetComponent(/datum/component/netdm_node)
	if(QDELETED(button) || !node)
		return
	var/id = "d-[++serial]-[copytext(md5("[world.time][rand()]"), 1, 7)]"
	var/list/record = list("id" = id, "created" = world.time, "created_us" = netdm_now_us(), "button" = WEAKREF(button),
		"targets" = list(), "wanted" = list(), "arrived" = list(), "states" = list(), "ops" = list(),
		"user" = usr ? WEAKREF(usr) : null,
		"session_epoch" = session_epoch, "attach_deadline" = REALTIMEOFDAY + NETDM_DOORS_ATTACH)
	presses[id] = record
	if(length(presses) > NETDM_DOORS_PRESSES)
		compare(presses[presses[1]])
	counters["submitted"]++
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
/datum/netrun_door_service/proc/send_ready(list/record, cold, now = REALTIMEOFDAY)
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
		var/list/entry = node.request_service(instance, "set_state", "[record["id"]].[copytext(instance, 6)]", arguments,
			CALLBACK(src, PROC_REF(accepted), record["id"], instance), NETDM_DOORS_TTL_TICKS, effect = TRUE)
		if(!entry)
			record["states"][instance] = "lane_full"
			counters["lane_full"]++
			continue
		counters["commands"]++
		if(cold)
			record["cold"][instance] = TRUE

/datum/netrun_door_service/proc/finish_waiting(list/record, reason)
	var/list/queued = record["queued"]
	for(var/instance in queued)
		record["states"][instance] = reason
	queued.Cut()

// ---- netDM side ------------------------------------------------------------------------------

/datum/netrun_door_service/proc/accepted(id, instance, list/entry, list/reply)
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

/// Apply the delivered command once and return the door's state.
/datum/netrun_door_service/proc/received(obj/machinery/door/door, list/item)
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
	if(!first)
		return list("result" = door.netdm_control_state(press, FALSE, "duplicate"))
	var/datum/weakref/user_ref = record?["user"]
	var/list/state = door.netdm_apply_controls(payload, user_ref?.resolve(), press)
	return state ? list("result" = state) : "door_gone"

/obj/machinery/door/proc/netdm_control_channel()
	return null

/obj/machinery/door/airlock/netdm_control_channel()
	return id_tag ? "airlock:[id_tag]" : null

/obj/machinery/door/poddoor/netdm_control_channel()
	return id ? "blast:[id]" : null

/// Calculate the target value for each control toggled by the button.
/obj/machinery/door/airlock/proc/netdm_control_values(functions)
	. = list()
	if(functions & BOLTS)
		.["bolted"] = !locked
	if(functions & IDSCAN)
		.["id_scan"] = !!aiDisabledIdScanner
	if(functions & SHOCK)
		.["shocked"] = !secondsElectrified
	if(functions & SAFE)
		.["safety"] = !safe

/// Apply the absolute control settings and report any refusal.
/obj/machinery/door/proc/netdm_apply_controls(list/payload, mob/user, press, changed = FALSE, reason)
	var/wanted_state = payload["state"]
	if(wanted_state && density != (wanted_state == "closed"))
		var/applied = wanted_state == "closed" ? close() : open()
		if(QDELETED(src))
			return null
		if(applied && density == (wanted_state == "closed"))
			changed = TRUE
			if(user && !QDELETED(user))
				log_remote_use(user, wanted_state == "open" ? "opened" : "closed", "network button")
		else
			reason = reason || "door_blocked"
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
/datum/netrun_door_service/proc/receipt(atom/button, list/item)
	counters["receipts"]++
	var/list/link = operations["[item["operationId"]]"]
	if(!link)
		return TRUE
	operations -= "[item["operationId"]]"
	var/list/record = presses[link[1]]
	if(!record)
		return TRUE
	var/list/payload = item["payload"]
	var/instance = link[2]
	record["states"][instance] = islist(payload) ? (payload["reason"] || "answered") : (item["outcome"] || "no_result")
	if(!islist(payload))
		return TRUE
	push(round_trips, netdm_now_us() - record["created_us"])
	var/list/wanted = record["wanted"][instance]
	if((wanted["state"] && wanted["state"] != payload["state"]) || (!isnull(wanted["bolted"]) && wanted["bolted"] != payload["bolted"]))
		counters["differs"]++
		note("[record["id"]] -> [instance]: door returned a different state")
	else
		counters["kept"]++
	return TRUE

// ---- Delivery diagnostics --------------------------------------------------------------------

/datum/netrun_door_service/tick()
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
	while(length(presses))
		var/list/record = presses[presses[1]]
		if(world.time < record["created"] + NETDM_DOORS_SETTLE)
			break
		compare(record)

/// Summarize arrivals and timeouts after the receipt window.
/datum/netrun_door_service/proc/compare(list/record)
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

/// Why the command missed a door: the state recorded on the way, or the command's outcome from the Host.
/datum/netrun_door_service/proc/explain(list/record, instance)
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

/datum/netrun_door_service/proc/explained(id, instance, list/reply)
	var/list/result = reply["result"]
	var/list/value = islist(result) ? result["value"] : null
	var/reason = islist(value) ? (value["outcomeReason"] || value["outcome"]) : "status_[reply["error"]]"
	reasons[reason || "unknown"]++
	note("[id] -> [instance]: [reason]")

/datum/netrun_door_service/proc/push(list/samples, value)
	samples += value
	if(length(samples) > 256)
		samples.Cut(1, 2)

/datum/netrun_door_service/proc/note(text)
	notes += text
	if(length(notes) > 16)
		notes.Cut(1, 2)

/datum/netrun_door_service/proc/percentile_ms(list/samples, fraction)
	if(!length(samples))
		return null
	var/list/sorted = sortTim(samples.Copy(), GLOBAL_PROC_REF(cmp_numeric_asc))
	return round(sorted[clamp(CEILING(length(sorted) * fraction, 1), 1, length(sorted))] / 1000, 0.1)

/datum/netrun_door_service/state()
	var/list/reason_text = list()
	for(var/reason in reasons)
		reason_text += "[reason]:[reasons[reason]]"
	var/list/exception_text = list()
	for(var/exception in exceptions)
		exception_text += "[exception]:[exceptions[exception]]"
	return "doors buttons=[counters["buttons"]] doors=[length(instances)] presses=[counters["presses"]] submitted=[counters["submitted"]] \
		commands=[counters["commands"]] compared=[counters["compared"]] reached=[counters["reached"]] missed=[counters["missed"]] \
		kept=[counters["kept"]] differs=[counters["differs"]] duplicates=[counters["duplicates"]] receipts=[counters["receipts"]] \
		lane_full=[counters["lane_full"]] pending=[length(presses)] arrival_p50=[percentile_ms(arrivals, 0.5)]ms \
		arrival_p95=[percentile_ms(arrivals, 0.95)]ms cold=[counters["cold"]] cold_p50=[percentile_ms(cold_arrivals, 0.5)]ms \
		cold_p95=[percentile_ms(cold_arrivals, 0.95)]ms warming=[length(warming)] round_trip_p95=[percentile_ms(round_trips, 0.95)]ms \
		reasons=[jointext(reason_text, ",")] exceptions=[jointext(exception_text, ",")]"

/obj/machinery/door/proc/netdm_set_door_state(list/item)
	var/datum/netrun_door_service/doors = SSnetdm_observe.integration(/datum/netrun_door_service)
	return doors.received(src, item)

/obj/machinery/button/proc/netdm_receive_door_state(list/item)
	var/datum/netrun_door_service/doors = SSnetdm_observe.integration(/datum/netrun_door_service)
	return doors.receipt(src, item)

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

/obj/machinery/door/airlock/proc/netdm_control_airlock(list/item)
	var/mob/living/operator = SSnetdm_observe?.netrun?.operator_for(item["producer"], item["producerGeneration"], item["actor"], item["operatorSession"])
	if(!operator)
		return "access_denied"
	var/state = item["payload"]?["state"]
	if(state != "open" && state != "closed")
		return "invalid_state"
	if(!hasPower())
		return "door_offline"
	if(!netrun_can_operate(operator))
		return "access_denied"
	if(operating)
		return "door_busy"
	var/closed = state == "closed"
	var/changed = density != closed
	if(changed)
		var/applied = closed ? close() : open()
		if(QDELETED(src))
			return "door_gone"
		if(!applied || density != closed)
			return "door_blocked"
		log_remote_use(operator, closed ? "closed" : "opened", "NETRUN")
	return list("result" = list("state" = state, "changed" = changed))

/// The receipt confirms queueing. Opening and closing can yield during the actual animation.
/obj/machinery/door/airlock/proc/netdm_control_panel(list/item)
	var/datum/netdm_diagnostics/diagnostics = SSnetdm_observe?.integration(/datum/netdm_diagnostics)
	var/list/payload = item["payload"]
	var/list/request = diagnostics?.claim_machine_action(item, src, payload, "door", "action")
	var/datum/weakref/operator_ref = request?["operator"]
	if(!request || !netdm_panel_allowed(operator_ref?.resolve()))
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
	SSnetdm_observe?.integration(/datum/netdm_diagnostics)?.airlock_panel_received(item)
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
#undef NETDM_DOORS_PRESSES
#undef NETDM_DOORS_FANOUT
#undef NETDM_DOORS_TTL_TICKS
#undef NETDM_DOORS_PREWARM_BATCH
