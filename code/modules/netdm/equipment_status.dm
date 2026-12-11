/proc/netdm_station_diagnostic_device(atom/device)
	if(!istype(device) || QDELETED(device) || is_antag_training_atom(device))
		return FALSE
	var/datum/component/netdm_node/node = device.GetComponent(/datum/component/netdm_node)
	var/atom/position = node ? node.position_source() : device
	var/turf/tile = get_turf(position)
	return tile && is_station_level(tile.z) && !is_antag_training_atom(position)

/// Resolve the physical endpoint behind an ordinary terminal or a NETRUN operator command.
/proc/netdm_station_command_source(list/item)
	var/datum/netdm_endpoint_registry/registry = SSnetdm_observe.services.registry
	var/datum/producer = registry.resolve(item["producer"], item["producerGeneration"])
	var/is_netrun = istext(item["actor"])
	if(is_netrun && !SSnetdm_observe.netrun?.operator_for(item["producer"], item["producerGeneration"], item["actor"], item["operatorSession"], active_only = TRUE, check_access = FALSE))
		return null
	var/datum/netdm_terminal_operator/operator = producer
	if(istype(operator))
		return (is_netrun || operator.authorized()) ? operator.device_ref?.resolve() : null
	return isatom(producer) ? producer : null

