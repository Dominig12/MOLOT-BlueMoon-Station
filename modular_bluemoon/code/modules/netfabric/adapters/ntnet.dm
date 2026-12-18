// Адаптер существующей NTNet: предоставляет только чтение и диагностику.
// Отправка пакетов и права по-прежнему остаются в NTNet и её интерфейсах.
/datum/netfabric_provider/ntnet
	id = "ntnet"
	domain = "ntnet"
	version = "1.0"
	description = "Диагностика сетей и интерфейсов NTNet"
	var/max_status_items = 256

/datum/netfabric_provider/ntnet/configure()
	add_operation(
		"list_networks",
		list(src, PROC_REF(op_list_networks)),
		NETFABRIC_ACCESS_TRUSTED,
		FALSE,
		"Список сетей NTNet")
	add_operation(
		"get_status",
		list(src, PROC_REF(op_get_status)),
		NETFABRIC_ACCESS_TRUSTED,
		FALSE,
		"Интерфейсы, сервисы и ретрансляторы выбранной сети NTNet")
	return TRUE

/datum/netfabric_provider/ntnet/proc/collect_networks()
	var/list/result = list()
	var/list/seen = list()
	if(isnull(SSnetworks))
		return result
	var/datum/ntnet/station = SSnetworks.station_network
	if(istype(station) && !QDELETED(station))
		var/key = netfabric_safe_key("net", station.network_id)
		result[key] = station
		seen[REF(station)] = TRUE
	if(islist(SSnetworks.networks_by_id))
		for(var/network_id in SSnetworks.networks_by_id)
			var/datum/net = SSnetworks.networks_by_id[network_id]
			if(!istype(net, /datum/ntnet) || QDELETED(net) || seen[REF(net)])
				continue
			var/datum/ntnet/ntnet = net
			var/key = netfabric_safe_key("net", network_id)
			if(result[key] && result[key] != ntnet)
				key = netfabric_safe_key("netref", REF(ntnet))
			result[key] = ntnet
			seen[REF(ntnet)] = TRUE
	return result

/datum/netfabric_provider/ntnet/proc/count_operational_relays(datum/ntnet/ntnet)
	var/online = 0
	if(!islist(ntnet.relays))
		return online
	for(var/obj/machinery/ntnet_relay/relay as anything in ntnet.relays)
		if(QDELETED(relay))
			continue
		if(relay.is_operational())
			online++
	return online

/datum/netfabric_provider/ntnet/proc/describe_network(key, datum/ntnet/ntnet)
	return list(
		"network" = key,
		"network_id" = ntnet.network_id,
		"interfaces" = length(ntnet.connected_interfaces_by_id),
		"services" = length(ntnet.services_by_id),
		"relays" = islist(ntnet.relays) ? length(ntnet.relays) : 0,
		"operational_relays" = count_operational_relays(ntnet),
		"disabled" = !!ntnet.setting_disabled,
		"communication" = !!ntnet.setting_communication,
		"software_download" = !!ntnet.setting_softwaredownload,
		"peer_to_peer" = !!ntnet.setting_peertopeer,
		"system_control" = !!ntnet.setting_systemcontrol)

/datum/netfabric_provider/ntnet/proc/interface_rows(datum/ntnet/ntnet)
	var/list/items = list()
	var/total = 0
	if(islist(ntnet.connected_interfaces_by_id))
		for(var/hardware_id in ntnet.connected_interfaces_by_id)
			total++
			if(length(items) >= max_status_items)
				continue
			var/component_value = ntnet.connected_interfaces_by_id[hardware_id]
			if(!istype(component_value, /datum/component/ntnet_interface))
				continue
			var/datum/component/ntnet_interface/component = component_value
			if(QDELETED(component))
				continue
			items += list(list(
				"hardware_id" = component.hardware_id,
				"name" = component.network_name,
				"blocked" = !!component.blocked))
	return list(
		"items" = items,
		"total" = total,
		"truncated" = total > length(items))

/datum/netfabric_provider/ntnet/proc/service_rows(datum/ntnet/ntnet)
	var/list/items = list()
	var/total = 0
	if(islist(ntnet.services_by_id))
		for(var/service_id in ntnet.services_by_id)
			total++
			if(length(items) >= max_status_items)
				continue
			var/datum/service = ntnet.services_by_id[service_id]
			if(!istype(service, /datum/ntnet_service) || QDELETED(service))
				continue
			var/datum/ntnet_service/ntnet_service = service
			items += list(list(
				"id" = ntnet_service.id,
				"name" = ntnet_service.name))
	return list(
		"items" = items,
		"total" = total,
		"truncated" = total > length(items))

/datum/netfabric_provider/ntnet/proc/relay_rows(datum/ntnet/ntnet)
	var/list/items = list()
	var/total = 0
	if(islist(ntnet.relays))
		for(var/obj/machinery/ntnet_relay/relay as anything in ntnet.relays)
			total++
			if(length(items) >= max_status_items)
				continue
			if(QDELETED(relay))
				continue
			items += list(list(
				"uid" = relay.uid,
				"enabled" = !!relay.enabled,
				"operational" = relay.is_operational(),
				"dos_failure" = !!relay.dos_failure,
				"dos_overload" = relay.dos_overload))
	return list(
		"items" = items,
		"total" = total,
		"truncated" = total > length(items))

/datum/netfabric_provider/ntnet/proc/op_list_networks(list/context)
	var/list/networks = collect_networks()
	var/list/keys = list()
	for(var/key in networks)
		keys += key
	sortTim(keys, GLOBAL_PROC_REF(cmp_text_asc))
	var/list/result = list()
	for(var/key as anything in keys)
		var/datum/ntnet/ntnet = networks[key]
		result += list(describe_network(key, ntnet))
	return list(
		"networks" = result,
		"count" = length(result))

/datum/netfabric_provider/ntnet/proc/op_get_status(list/context)
	var/list/data = context["data"]
	var/network_key = data["network"]
	if(!netfabric_valid_identifier(network_key, NETFABRIC_MAX_ID_LENGTH))
		return netfabric_reject("invalid_network")
	var/list/networks = collect_networks()
	var/datum/net = networks[network_key]
	if(!istype(net, /datum/ntnet) || QDELETED(net))
		return netfabric_reject("unknown_network")
	var/datum/ntnet/ntnet = net
	var/list/status = describe_network(network_key, ntnet)
	status["interfaces"] = interface_rows(ntnet)
	status["services"] = service_rows(ntnet)
	status["relay_list"] = relay_rows(ntnet)
	status["truncated"] = status["interfaces"]["truncated"] || status["services"]["truncated"] || status["relay_list"]["truncated"]
	return status
