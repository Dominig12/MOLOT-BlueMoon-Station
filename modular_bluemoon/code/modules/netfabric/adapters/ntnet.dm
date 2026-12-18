// NTNet Relay как узел диагностики и физический признак межсекторного канала.
// Сама передача пакетов NTNet остаётся в её штатной подсистеме.

/obj/machinery/ntnet_relay/netfabric_setup(datum/component/netfabric_node/node)
	node.add_endpoint(
		"get_status",
		CALLBACK(src, PROC_REF(netfabric_get_status)),
		NETFABRIC_ACCESS_TRUSTED,
		FALSE,
		"Состояние квантового ретранслятора и его сектора")
	return TRUE

/obj/machinery/ntnet_relay/proc/netfabric_get_status(list/context)
	if(QDELETED(src))
		return netfabric_reject("relay_unavailable")
	var/turf/location = get_turf(src)
	return list(
		"relay" = REF(src),
		"uid" = uid,
		"sector" = location ? netfabric_sector_key(location.z) : null,
		"enabled" = !!enabled,
		"operational" = is_operational(),
		"dos_failure" = !!dos_failure,
		"dos_overload" = dos_overload,
		"dos_capacity" = dos_capacity)
