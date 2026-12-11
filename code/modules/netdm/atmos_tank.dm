/// Tank panels address their input and output by the configured frequency, role and exact tag.
/proc/netdm_tank_instance(frequency, role, tag)
	if(netdm_tank_frequency(frequency) && istext(tag) && length(tag))
		return "atmos.tank.[frequency].[role].[md5(tag)]"
	return null

/proc/netdm_tank_frequency(frequency)
	return frequency == FREQ_ATMOS_STORAGE || frequency == FREQ_ATMOS_STORAGE_SNOWDIN

/// Only an operational tank console configured for this endpoint may use it.
/proc/netdm_tank_requester(list/item, instance, role)
	if(!instance || instance != item["instance"])
		return null
	var/datum/netdm_service_lane/lane = SSnetdm_observe.services
	var/obj/machinery/computer/atmos_control/tank/console = lane.registry.resolve(item["producer"], item["producerGeneration"])
	if(!istype(console) || !console.netdm_tank_enabled() || !console.is_operational() || instance != console.netdm_tank_target(role))
		return null
	return console

/obj/machinery/computer/atmos_control/tank/proc/netdm_tank_enabled()
	return netdm_tank_frequency(frequency) && !is_antag_training_atom(src)

/obj/machinery/computer/atmos_control/tank/proc/netdm_tank_target(role)
	return netdm_tank_instance(frequency, role, role == "input" ? input_tag : output_tag)

/obj/machinery/computer/atmos_control/tank/proc/netdm_tank_request(role, command, list/arguments, mob/user)
	var/instance = netdm_tank_target(role)
	if(!instance)
		return FALSE
	var/list/pending = netdm_tank_pending[role]
	var/is_write = command == "configure"
	if(pending && world.time < pending["deadline"] && (!is_write || pending["command"] == "configure"))
		return FALSE
	var/datum/component/netdm_node/node = GetComponent(/datum/component/netdm_node)
	var/key = "tank-[++netdm_tank_serial]"
	pending = list("instance" = instance, "command" = command, "deadline" = world.time + 8 SECONDS, "stream" = SSnetdm_observe.bridge?.stream_id)
	var/datum/callback/on_accept = CALLBACK(src, PROC_REF(netdm_tank_accepted), role, pending)
	if(!node?.request_service(instance, command, key, arguments, on_accept, command_access = user ? netdm_capture_command_access(user) : null, effect = is_write))
		return FALSE
	netdm_tank_pending[role] = pending
	return TRUE

/obj/machinery/computer/atmos_control/tank/proc/netdm_tank_accepted(role, list/pending, list/entry, list/reply)
	if(netdm_tank_pending[role] != pending)
		return
	var/operation = reply?["result"]?["value"]?["operationId"]
	if(reply?["ok"] && operation)
		pending["operation"] = "[operation]"
		return
	netdm_tank_set_status(role, null)

/obj/machinery/computer/atmos_control/tank/proc/netdm_tank_answered(list/item)
	for(var/role in list("input", "output"))
		var/list/pending = netdm_tank_pending[role]
		if(!pending || pending["operation"] != "[item["operationId"]]" || pending["command"] != item["command"] || pending["instance"] != item["instance"] || pending["stream"] != SSnetdm_observe.bridge?.stream_id)
			continue
		var/list/payload = item["payload"]
		var/list/status
		if(netdm_tank_target(role) == pending["instance"] && payload?["online"])
			var/field = role == "input" ? "volume_rate" : "internal"
			status = list("power" = payload["enabled"], "received" = world.time)
			status[field] = payload["setting"]
		netdm_tank_set_status(role, status)
		break
	return TRUE

/obj/machinery/computer/atmos_control/tank/proc/netdm_tank_set_status(role, list/status)
	netdm_tank_pending -= role
	if(role == "input")
		input_info = status
	else
		output_info = status
	SStgui.update_uis(src)

/obj/machinery/computer/atmos_control/tank/proc/netdm_tank_poll()
	for(var/role in list("input", "output"))
		var/list/pending = netdm_tank_pending[role]
		var/timed_out = pending && (world.time >= pending["deadline"] || pending["instance"] != netdm_tank_target(role) || pending["stream"] != SSnetdm_observe.bridge?.stream_id)
		if(timed_out)
			netdm_tank_pending -= role
		var/list/status = role == "input" ? input_info : output_info
		if(timed_out || (status && world.time > status["received"] + 8 SECONDS))
			if(role == "input")
				input_info = null
			else
				output_info = null
	if(world.time < netdm_tank_next_poll)
		return
	netdm_tank_next_poll = world.time + 3 SECONDS
	netdm_tank_request("input", "read", list("reason" = "panel"))
	netdm_tank_request("output", "read", list("reason" = "panel"))

/proc/netdm_tank_group(tag)
	var/divider = findlasttext(tag, "_")
	if(!divider)
		return tag
	var/suffix = copytext(tag, divider + 1)
	var/shorten
	if(findtext(suffix, "sensor") == 1)
		shorten = 6
	else if(findtext(suffix, "out") == 1)
		shorten = 3
	else if(findtext(suffix, "in") == 1)
		shorten = 2
	if(shorten)
		return copytext(tag, 1, divider) + copytext(suffix, shorten + 1)
	return tag

/obj/machinery/computer/atmos_control/tank/proc/netdm_tank_reconnect(mob/user)
	var/list/groups = list()
	var/list/inputs = list()
	var/list/outputs = list()
	for(var/obj/machinery/atmospherics/components/unary/outlet_injector/injector in GLOB.machines)
		if(injector.frequency != frequency || !injector.id || is_antag_training_atom(injector))
			continue
		var/group = netdm_tank_group(injector.id)
		groups |= group
		inputs[group] = injector.id
	for(var/obj/machinery/atmospherics/components/unary/vent_pump/vent in GLOB.machines)
		if(vent.frequency != frequency || !vent.id_tag || is_antag_training_atom(vent))
			continue
		var/group = netdm_tank_group(vent.id_tag)
		groups |= group
		outputs[group] = vent.id_tag
	var/current_group = input_tag ? netdm_tank_group(input_tag) : output_tag ? netdm_tank_group(output_tag) : null
	if(current_group)
		groups |= current_group
	if(!length(groups))
		to_chat(user, span_warning("Нет оборудования для управления резервуаром."))
		return
	var/previous_input = input_tag
	var/previous_output = output_tag
	var/group = tgui_input_list(user, "Выберите резервуар", "Оборудование", sort_list(groups), current_group || groups[1])
	if(!group || QDELETED(src) || QDELETED(user) || ui_status(user, ui_state(user)) != UI_INTERACTIVE || previous_input != input_tag || previous_output != output_tag)
		return
	if(group != current_group)
		input_tag = inputs[group]
		output_tag = outputs[group]
		name = "[uppertext(group)] Supply Control"
		sensors = list()
		for(var/obj/machinery/air_sensor/sensor in GLOB.machines)
			if(sensor.frequency == frequency && sensor.id_tag && !is_antag_training_atom(sensor) && netdm_tank_group(sensor.id_tag) == group)
				sensors[sensor.id_tag] = "[group] Tank"
		SSnetdm_observe.integration(/datum/netrun_atmos_telemetry)?.add_console(src, GetComponent(/datum/component/netdm_node))
	netdm_tank_pending.Cut()
	netdm_tank_next_poll = 0
	input_info = null
	output_info = null

/obj/machinery/computer/atmos_control/tank/proc/netdm_tank_act(action, list/params, mob/user)
	switch(action)
		if("reconnect")
			netdm_tank_reconnect(user)
			return TRUE
		if("input")
			return input_info && netdm_tank_request("input", "configure", list("enabled" = !input_info["power"]), user)
		if("output")
			return output_info && netdm_tank_request("output", "configure", list("enabled" = !output_info["power"]), user)
		if("rate")
			var/rate = isnum(params["rate"]) ? params["rate"] : text2num(params["rate"])
			return input_info && isnum(rate) && netdm_tank_request("input", "configure", list("setting" = clamp(rate, 0, MAX_TRANSFER_RATE)), user)
		if("pressure")
			var/pressure = isnum(params["pressure"]) ? params["pressure"] : text2num(params["pressure"])
			return output_info && isnum(pressure) && netdm_tank_request("output", "configure", list("setting" = clamp(pressure, 0, MAX_OUTPUT_PRESSURE)), user)
	return FALSE
