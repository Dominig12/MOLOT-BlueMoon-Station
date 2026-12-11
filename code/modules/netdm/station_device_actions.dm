/// Diagnostic commands sample the live object when they arrive.
/obj/proc/netdm_diagnose(list/item)
	if(!netdm_diagnostic_read_allowed(item))
		return "access_denied"
	var/list/status = netdm_diagnose_sample()
	return status ? list("result" = status) : "unsupported_target"

/obj/proc/netdm_diagnostic_read_allowed(list/item)
	return netdm_station_diagnostic_device(netdm_station_command_source(item)) && netdm_diagnostic_target_allowed()

/obj/proc/netdm_diagnostic_target_allowed()
	return netdm_station_diagnostic_device(src)

/obj/proc/netdm_diagnose_sample()
	return null

/// The caller is the operator endpoint of the terminal that opened the session, never a name in args.
/proc/netdm_station_operator_user(datum/producer, check_access = TRUE)
	var/datum/netdm_terminal_operator/operator = producer
	if(!istype(operator) || !operator.has_binding())
		return null
	var/datum/netdm_terminal/terminal = operator.terminal_ref?.resolve()
	if(!terminal?.can_submit(check_access) || (check_access && !terminal.space))
		return null
	var/mob/living/user = operator.user_ref?.resolve()
	return user

/// Only DM constructs this metadata. Command arguments from TGUI and Shell cannot supply it.
/proc/netdm_capture_command_access(mob/living/user)
	if(QDELETED(user) || !user.client || user.stat || user.incapacitated() || !(user.mobility_flags & MOBILITY_UI))
		return null
	if(!is_station_level(user.z) || is_antag_training_atom(user))
		return null
	var/list/access = user.get_idcard()?.GetAccess()
	return length(access) ? "id:[jointext(access, ",")]" : "id:"

/proc/netdm_read_command_access(snapshot)
	if(!istext(snapshot) || copytext(snapshot, 1, 4) != "id:")
		return null
	var/list/access = list()
	for(var/entry in splittext(copytext(snapshot, 4), ","))
		var/code = text2num(entry)
		if(code > 0)
			access += code
	return access

/// Keep the same bounded cooldown table for each command.
/proc/netdm_station_action_ready(list/next_at, datum/target)
	var/key = REF(target)
	if((next_at[key] || 0) > world.time)
		return FALSE
	if(next_at[key] || length(next_at) < 128)
		return TRUE
	for(var/entry in next_at.Copy())
		if(next_at[entry] <= world.time)
			next_at -= entry
	return length(next_at) < 128

/// The object checks its own access policy against the same snapshot used for the command.
/obj/proc/netdm_station_action_operator(list/item)
	var/mob/living/operator
	if(istext(item["actor"]))
		operator = SSnetdm_observe?.netrun?.operator_for(item["producer"], item["producerGeneration"], item["actor"], item["operatorSession"], active_only = TRUE, check_access = FALSE)
	else
		operator = netdm_station_operator_user(SSnetdm_observe.services.registry.resolve(item["producer"], item["producerGeneration"]), check_access = FALSE)
	var/list/access = netdm_read_command_access(item["commandAccess"])
	return (operator && islist(access) && check_access_list(access)) ? operator : null

/obj/machinery/camera/netdm_diagnose_sample()
	return list(
		"sampledAt" = round(world.time),
		"online" = !!(can_use() && !(machine_stat & (NOPOWER|BROKEN|EMPED))),
		"networkAvailable" = length(network) > 0,
		"emp" = !!(machine_stat & EMPED),
		"reason" = (machine_stat & NOPOWER) ? "no_power" : (machine_stat & BROKEN) ? "damaged" : (machine_stat & EMPED) ? "emp" : !can_use() ? "offline" : "ready",
	)

/obj/item/modular_computer/netdm_diagnose_sample()
	var/datum/computer_file/program/messenger/program = SSnetdm_observe.integration(/datum/netrun_messenger)?.messenger_of(src)
	return list(
		"sampledAt" = round(world.time),
		"running" = !!enabled,
		"receiving" = !!program?.sending_and_receiving,
		"hasProgram" = !QDELETED(program),
		"reason" = QDELETED(program) ? "no_program" : !enabled ? "offline" : "ready",
	)

/obj/machinery/telecomms/receiver/netdm_diagnose_sample()
	var/list/result = list(
		"sampledAt" = round(world.time),
		"enabled" = !!on,
		"allFrequencies" = !length(freq_listening),
		"reason" = (machine_stat & NOPOWER) ? "no_power" : (machine_stat & (BROKEN|MAINT|EMPED)) ? "damaged" : !on ? "disabled" : "ready",
	)
	var/frequency = length(freq_listening) == 1 ? freq_listening[1] : null
	if(!isnull(frequency))
		result["frequency"] = frequency
	return result

/obj/machinery/air_sensor/netdm_diagnose_sample()
	var/list/measurement = SSnetdm_observe.integration(/datum/netrun_atmos_telemetry)?.sample_of(src)
	if(!islist(measurement))
		measurement = list()
	var/list/result = list(
		"sampledAt" = round(world.time),
		"hasSample" = length(measurement) > 0,
		"reason" = (machine_stat & NOPOWER) ? "no_power" : (machine_stat & (BROKEN|MAINT|EMPED)) ? "damaged" : !length(measurement) ? "no_sample" : "ready",
	)
	var/pressure = measurement["pressureKPa"]
	if(!isnull(pressure))
		result["pressureKPa"] = pressure
	var/temperature = measurement["temperatureK"]
	if(!isnull(temperature))
		result["temperatureK"] = temperature
	return result

/obj/machinery/door/netdm_diagnose_sample()
	return list(
		"sampledAt" = round(world.time),
		"open" = !density,
		"bolted" = !!locked,
		"powered" = !(machine_stat & NOPOWER),
		"reason" = (machine_stat & NOPOWER) ? "no_power" : (machine_stat & BROKEN) ? "damaged" : (machine_stat & MAINT) ? "maintenance" : (machine_stat & EMPED) ? "emp" : "ready",
	)

/obj/machinery/rnd/server/netdm_diagnose_sample()
	var/points = 0
	for(var/point_type in stored_research?.research_points)
		points += stored_research.research_points[point_type]
	return list(
		"sampledAt" = round(world.time),
		"working" = !!working,
		"points" = max(0, round(points)),
		"nodes" = length(stored_research?.researched_nodes),
		"reason" = (machine_stat & NOPOWER) ? "no_power" : (machine_stat & (BROKEN|MAINT|EMPED)) ? "damaged" : !stored_research ? "no_web" : "ready",
	)
