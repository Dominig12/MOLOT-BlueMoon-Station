/// An object opts in by attaching a component and declaring its API.
/atom/movable/proc/InitNetNode()
	SHOULD_NOT_SLEEP(TRUE)
	return FALSE

/// Child machines pass their endpoint type and extend the same component.
/obj/machinery/InitNetNode(endpoint_type, domain = "station", mapped_apc = FALSE, mount = NETDM_MOUNT_FIXED, radio_range = NETDM_NODE_RADIO_RANGE)
	if(!endpoint_type || is_antag_training_atom(src))
		return FALSE
	var/datum/component/netdm_node/node = netdm_make_node(src, mount, radio_range, endpoint_type, domain, mapped_apc)
	if(!node?.endpoint())
		return FALSE
	node.offer("machine.node", "machine.node_state", list("status" = PROC_REF(netdm_read_node_status)), prefix = "node")
	return node

/obj/machinery/computer/InitNetNode(endpoint_type = "machine.console", domain = "station")
	return ..(endpoint_type, domain)

/obj/machinery/proc/netdm_read_node_status(list/item)
	var/datum/component/netdm_node/node = GetComponent(/datum/component/netdm_node)
	if(!node)
		return "device_unavailable"
	var/state = node.state()
	return list("result" = list("endpointType" = node.endpoint_type,
		"powered" = !!(state & NETDM_STATE_POWERED), "operational" = !!(state & NETDM_STATE_OPERATIONAL)))

