// Машины телекоммуникаций как сетевые узлы. Адаптер покрывает управляющий
// уровень: статус, связи, включение и частотные фильтры. Ретрансляция и
// доставка сигналов остаются в relay_information()/receive_information().

/datum/proc/netfabric_can_control_telecomms()
	return FALSE

/obj/machinery/telecomms/netfabric_can_control_telecomms()
	return TRUE

/obj/machinery/computer/telecomms/netfabric_can_control_telecomms()
	return TRUE

/obj/machinery/computer/message_monitor/netfabric_can_control_telecomms()
	return TRUE

/mob/living/silicon/ai/netfabric_can_control_telecomms()
	return TRUE

/obj/machinery/telecomms/netfabric_setup(datum/component/netfabric_node/node)
	node.add_endpoint(
		"get_status",
		CALLBACK(src, PROC_REF(netfabric_op_get_status)),
		NETFABRIC_ACCESS_PRIVATE,
		FALSE,
		"Состояние машины телекоммуникаций, её связей и частот",
		CALLBACK(src, PROC_REF(netfabric_authorize_control)))
	node.add_endpoint(
		"set_enabled",
		CALLBACK(src, PROC_REF(netfabric_op_set_enabled)),
		NETFABRIC_ACCESS_PRIVATE,
		TRUE,
		"Включение или выключение машины телекоммуникаций",
		CALLBACK(src, PROC_REF(netfabric_authorize_control)))
	node.add_endpoint(
		"set_frequency_filter",
		CALLBACK(src, PROC_REF(netfabric_op_set_frequency_filter)),
		NETFABRIC_ACCESS_PRIVATE,
		TRUE,
		"Изменение частотного фильтра машины",
		CALLBACK(src, PROC_REF(netfabric_authorize_control)))
	return TRUE

/obj/machinery/telecomms/proc/netfabric_authorize_control(list/auth)
	var/datum/source_owner = auth["sourceOwner"]
	if(!istype(source_owner) || QDELETED(source_owner))
		return "source_is_not_telecomms_controller"
	if(!source_owner.netfabric_can_control_telecomms())
		return "source_is_not_telecomms_controller"
	if(hide && source_owner != src)
		return "unknown_machine"
	return null

/obj/machinery/telecomms/proc/netfabric_machine_summary()
	if(QDELETED(src))
		return null
	var/turf/location = get_turf(src)
	return list(
		"machine" = REF(src),
		"id" = id,
		"name" = name,
		"type" = "[type]",
		"network" = network,
		"sector" = location ? netfabric_sector_key(location.z) : null,
		"on" = !!on,
		"toggled" = !!toggled,
		"long_range_link" = !!long_range_link,
		"traffic" = traffic,
		"link_count" = islist(links) ? length(links) : 0,
		"frequency_count" = islist(freq_listening) ? length(freq_listening) : 0)

/obj/machinery/telecomms/proc/netfabric_frequency_snapshot()
	var/list/result = list()
	var/truncated = FALSE
	if(islist(freq_listening))
		for(var/frequency as anything in freq_listening)
			if(length(result) >= NETFABRIC_MAX_FREQUENCIES)
				truncated = TRUE
				break
			result += frequency
	return list("items" = result, "truncated" = truncated)

/obj/machinery/telecomms/proc/netfabric_link_rows()
	var/list/items = list()
	var/truncated = FALSE
	if(islist(links))
		for(var/obj/machinery/telecomms/linked as anything in links)
			if(QDELETED(linked))
				continue
			if(linked.hide && !hide)
				continue
			if(length(items) >= NETFABRIC_MAX_LINKS)
				truncated = TRUE
				break
			items += list(list(
				"machine" = REF(linked),
				"id" = linked.id,
				"name" = linked.name,
				"type" = "[linked.type]"))
	return list("items" = items, "truncated" = truncated)

/obj/machinery/telecomms/proc/netfabric_detailed_status()
	var/list/status = netfabric_machine_summary()
	if(!status)
		return null
	status["links"] = netfabric_link_rows()
	status["freq_listening"] = netfabric_frequency_snapshot()
	status["truncated"] = status["links"]["truncated"] || status["freq_listening"]["truncated"]
	if(istype(src, /obj/machinery/telecomms/relay))
		var/obj/machinery/telecomms/relay/relay_machine = src
		status["broadcasting"] = !!relay_machine.broadcasting
		status["receiving"] = !!relay_machine.receiving
	else if(istype(src, /obj/machinery/telecomms/bus))
		var/obj/machinery/telecomms/bus/bus_machine = src
		status["change_frequency"] = !!bus_machine.change_frequency
		status["change_freq_value"] = bus_machine.change_freq_value
	else if(istype(src, /obj/machinery/telecomms/processor))
		var/obj/machinery/telecomms/processor/processor_machine = src
		status["process_mode"] = processor_machine.process_mode
	return status

/obj/machinery/telecomms/proc/netfabric_op_get_status(list/context)
	if(QDELETED(src))
		return netfabric_reject("machine_unavailable")
	var/list/status = netfabric_detailed_status()
	return status ? status : netfabric_reject("machine_unavailable")

/obj/machinery/telecomms/proc/netfabric_op_set_enabled(list/context)
	if(QDELETED(src))
		return netfabric_reject("machine_unavailable")
	var/list/data = context["data"]
	var/enabled = netfabric_bool_from_data(data, "enabled")
	if(isnull(enabled))
		return netfabric_reject("invalid_enabled")
	toggled = enabled
	update_power()
	update_icon()
	return netfabric_detailed_status()

/obj/machinery/telecomms/proc/netfabric_op_set_frequency_filter(list/context)
	if(QDELETED(src))
		return netfabric_reject("machine_unavailable")
	var/list/data = context["data"]
	var/frequency = data["frequency"]
	if(!isnum(frequency) || frequency <= 0)
		return netfabric_reject("invalid_frequency")
	var/add = netfabric_bool_from_data(data, "add")
	if(isnull(add))
		return netfabric_reject("invalid_operation")
	frequency = sanitize_frequency(frequency, TRUE)
	if(frequency == FREQ_SYNDICATE || frequency == FREQ_INTEQ || frequency == FREQ_PIRATE)
		return netfabric_reject("frequency_blocked")
	if(add)
		if(!islist(freq_listening))
			freq_listening = list()
		if(frequency in freq_listening)
			return netfabric_reject("frequency_present")
		freq_listening += frequency
	else
		if(!islist(freq_listening) || !(frequency in freq_listening))
			return netfabric_reject("frequency_absent")
		freq_listening.Remove(frequency)
	return netfabric_detailed_status()

/obj/machinery/telecomms/proc/netfabric_request_status(obj/machinery/telecomms/target,
	callback = null)
	if(QDELETED(target))
		return null
	return netfabric_send(target, "get_status", list(), callback)

/obj/machinery/telecomms/proc/netfabric_set_enabled(obj/machinery/telecomms/target,
	enabled, callback = null, idempotency_key = null)
	if(QDELETED(target))
		return null
	return netfabric_send(target, "set_enabled", list("enabled" = !!enabled), callback,
		NETFABRIC_DEFAULT_TIMEOUT_TICKS, NETFABRIC_DEFAULT_TTL, idempotency_key)

/obj/machinery/telecomms/proc/netfabric_set_frequency_filter(obj/machinery/telecomms/target,
	frequency, add, callback = null, idempotency_key = null)
	if(QDELETED(target))
		return null
	return netfabric_send(target, "set_frequency_filter", list(
		"frequency" = frequency,
		"add" = !!add), callback, NETFABRIC_DEFAULT_TIMEOUT_TICKS, NETFABRIC_DEFAULT_TTL,
		idempotency_key)

/obj/machinery/computer/telecomms/proc/netfabric_control_machine(obj/machinery/telecomms/target,
	endpoint_name, data = list(), callback = null, idempotency_key = null)
	if(QDELETED(target))
		return null
	return netfabric_send(target, endpoint_name, data, callback,
		NETFABRIC_DEFAULT_TIMEOUT_TICKS, NETFABRIC_DEFAULT_TTL, idempotency_key)

/obj/machinery/computer/message_monitor/proc/netfabric_control_machine(obj/machinery/telecomms/target,
	endpoint_name, data = list(), callback = null, idempotency_key = null)
	if(QDELETED(target))
		return null
	return netfabric_send(target, endpoint_name, data, callback,
		NETFABRIC_DEFAULT_TIMEOUT_TICKS, NETFABRIC_DEFAULT_TTL, idempotency_key)

/mob/living/silicon/ai/proc/netfabric_control_machine(obj/machinery/telecomms/target,
	endpoint_name, data = list(), callback = null, idempotency_key = null)
	if(QDELETED(target))
		return null
	return netfabric_send(target, endpoint_name, data, callback,
		NETFABRIC_DEFAULT_TIMEOUT_TICKS, NETFABRIC_DEFAULT_TTL, idempotency_key)
