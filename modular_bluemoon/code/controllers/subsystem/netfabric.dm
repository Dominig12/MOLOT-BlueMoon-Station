// Реестр универсальных сетевых узлов и транспортная топология NetFabric.
// Узлы-приёмники принадлежат самим игровым объектам; подсистема только ведёт
// адресацию, секторные шлюзы, межсекторный канал через NTNet Relay и статистику.
SUBSYSTEM_DEF(netfabric)
	name = "Network Fabric"
	init_order = INIT_ORDER_NETWORKS - 1
	flags = SS_NO_FIRE

	var/datum/netdm_node_record/hub_node
	var/list/node_components = list()
	var/list/gateways_by_sector = list()
	var/list/pending_requests = list()
	var/topology_dirty = TRUE
	var/node_link_cost = 1
	var/node_link_latency = 1
	var/node_link_bytes = 64
	var/node_link_queue = 4096
	var/gateway_link_cost = 1
	var/gateway_link_latency = 1
	var/gateway_link_bytes = 64
	var/gateway_link_queue = 4096
	var/total_requests = 0
	var/completed_requests = 0
	var/rejected_requests = 0
	var/failed_requests = 0

/datum/controller/subsystem/netfabric/Initialize(start_timeofday)
	. = ..()
	if(!isnull(SSnetdm))
		hub_node = SSnetdm.create_node(TRUE, "netfabric:backbone", null, null)
	topology_dirty = TRUE
	return .

/datum/controller/subsystem/netfabric/Shutdown()
	pending_requests.Cut()
	node_components.Cut()
	gateways_by_sector.Cut()
	hub_node = null
	return ..()

/datum/controller/subsystem/netfabric/Destroy()
	pending_requests.Cut()
	node_components.Cut()
	gateways_by_sector.Cut()
	hub_node = null
	return ..()

/datum/controller/subsystem/netfabric/stat_entry(msg)
	msg = "nodes:[length(node_components)] sectors:[length(gateways_by_sector)] pending:[length(pending_requests)] req:[total_requests]"
	return ..()

/datum/controller/subsystem/netfabric/proc/register_component(datum/component/netfabric_node/component)
	if(!istype(component) || !component.active || !component.node || isnull(SSnetdm))
		return FALSE
	if(!SSnetdm.is_active_node(component.node))
		return FALSE
	var/node_key = "[component.node.id]"
	var/datum/component/netfabric_node/existing = node_components[node_key]
	if(existing && existing != component)
		return FALSE
	node_components[node_key] = component
	topology_dirty = TRUE
	return TRUE

/datum/controller/subsystem/netfabric/proc/unregister_component(datum/component/netfabric_node/component)
	if(!istype(component))
		return FALSE
	if(component.node)
		var/node_key = "[component.node.id]"
		if(node_components[node_key] == component)
			node_components.Remove(node_key)
		if(!isnull(SSnetdm) && SSnetdm.is_active_node(component.node))
			SSnetdm.remove_node(component.node)
	topology_dirty = TRUE
	return TRUE

/datum/controller/subsystem/netfabric/proc/get_component_for_node(datum/netdm_node_record/node)
	if(!istype(node))
		return null
	var/datum/component/netfabric_node/component = node_components["[node.id]"]
	if(!component || component.node != node || !component.is_connected())
		return null
	return component

/datum/controller/subsystem/netfabric/proc/resolve_target_component(datum/target)
	if(isnull(target) || QDELETED(target))
		return null
	if(istype(target, /datum/component/netfabric_node))
		var/datum/component/netfabric_node/component = target
		return component.is_connected() ? component : null
	if(istype(target, /datum/netdm_node_record))
		var/datum/netdm_node_record/node = target
		return get_component_for_node(node)
	if(istype(target, /datum))
		var/datum/owner = target
		var/datum/component/netfabric_node/component = owner.netfabric_component()
		return component && component.is_connected() ? component : null
	return null

/datum/controller/subsystem/netfabric/proc/mark_topology_dirty()
	topology_dirty = TRUE

/datum/controller/subsystem/netfabric/proc/ensure_sector_gateway(sector_key)
	if(!istext(sector_key) || !length(sector_key) || isnull(SSnetdm))
		return null
	var/datum/netdm_node_record/gateway = gateways_by_sector[sector_key]
	if(gateway && SSnetdm.is_active_node(gateway))
		return gateway
	gateway = SSnetdm.create_node(TRUE, copytext("netfabric:sector:[sector_key]", 1, 4097), null, null)
	if(!gateway)
		return null
	gateways_by_sector[sector_key] = gateway
	return gateway

/datum/controller/subsystem/netfabric/proc/sector_uplink_available(sector_key)
	if(!istext(sector_key) || !length(sector_key))
		return FALSE
	if(isnull(SSnetworks) || isnull(SSnetworks.station_network))
		return FALSE
	var/list/relays = SSnetworks.station_network.relays
	if(!islist(relays))
		return FALSE
	for(var/obj/machinery/ntnet_relay/relay as anything in relays)
		if(QDELETED(relay) || !relay.is_operational())
			continue
		var/turf/location = get_turf(relay)
		if(location && netfabric_sector_key(location.z) == sector_key)
			return TRUE
	return FALSE

/datum/controller/subsystem/netfabric/proc/connect_link_if_missing(datum/netdm_node_record/from_node,
	datum/netdm_node_record/to_node, cost, latency, bytes_per_tick, queue_bytes)
	if(!from_node || !to_node || isnull(SSnetdm))
		return FALSE
	if(!SSnetdm.is_active_node(from_node) || !SSnetdm.is_active_node(to_node))
		return FALSE
	var/link_key = "[from_node.id]>[to_node.id]"
	if(!isnull(SSnetdm.links[link_key]))
		return FALSE
	return !isnull(SSnetdm.connect_nodes(from_node, to_node, cost, latency, bytes_per_tick, queue_bytes))

/datum/controller/subsystem/netfabric/proc/disconnect_link_if_present(datum/netdm_node_record/from_node,
	datum/netdm_node_record/to_node)
	if(!from_node || !to_node || isnull(SSnetdm))
		return FALSE
	if(!SSnetdm.is_active_node(from_node) || !SSnetdm.is_active_node(to_node))
		return FALSE
	var/link_key = "[from_node.id]>[to_node.id]"
	if(isnull(SSnetdm.links[link_key]))
		return FALSE
	return SSnetdm.disconnect_nodes(from_node, to_node)

/datum/controller/subsystem/netfabric/proc/refresh_sector_uplinks()
	if(isnull(SSnetdm) || isnull(hub_node) || !SSnetdm.is_active_node(hub_node))
		return 0
	var/changed = 0
	for(var/sector_key in gateways_by_sector.Copy())
		var/datum/netdm_node_record/gateway = gateways_by_sector[sector_key]
		if(!gateway || !SSnetdm.is_active_node(gateway))
			continue
		if(sector_uplink_available(sector_key))
			if(connect_link_if_missing(gateway, hub_node, gateway_link_cost,
				gateway_link_latency, gateway_link_bytes, gateway_link_queue))
				changed++
			if(connect_link_if_missing(hub_node, gateway, gateway_link_cost,
				gateway_link_latency, gateway_link_bytes, gateway_link_queue))
				changed++
		else
			if(disconnect_link_if_present(gateway, hub_node))
				changed++
			if(disconnect_link_if_present(hub_node, gateway))
				changed++
	return changed

/datum/controller/subsystem/netfabric/proc/refresh_topology(force = FALSE)
	if(isnull(SSnetdm) || isnull(hub_node) || !SSnetdm.is_active_node(hub_node))
		return 0
	var/changed = 0
	if(force || topology_dirty)
		var/list/active_sectors = list()
		for(var/node_key in node_components.Copy())
			var/datum/component/netfabric_node/component = node_components[node_key]
			if(!component || !component.active || !component.node || !SSnetdm.is_active_node(component.node))
				node_components.Remove(node_key)
				continue
			component.sync_anchor()
			var/sector_key = component.get_sector_key()
			if(!istext(sector_key) || !length(sector_key))
				if(istext(component.sector_key))
					var/datum/netdm_node_record/old_gateway = gateways_by_sector[component.sector_key]
					if(old_gateway && SSnetdm.is_active_node(old_gateway))
						if(disconnect_link_if_present(component.node, old_gateway))
							changed++
						if(disconnect_link_if_present(old_gateway, component.node))
							changed++
					component.sector_key = null
					changed++
				continue
			active_sectors[sector_key] = TRUE
			var/datum/netdm_node_record/gateway = ensure_sector_gateway(sector_key)
			if(component.sector_key != sector_key && istext(component.sector_key))
				var/datum/netdm_node_record/old_gateway = gateways_by_sector[component.sector_key]
				if(old_gateway && SSnetdm.is_active_node(old_gateway))
					if(disconnect_link_if_present(component.node, old_gateway))
						changed++
					if(disconnect_link_if_present(old_gateway, component.node))
						changed++
				changed++
			component.sector_key = sector_key
			if(!gateway)
				continue
			if(connect_link_if_missing(component.node, gateway, node_link_cost,
				node_link_latency, node_link_bytes, node_link_queue))
				changed++
			if(connect_link_if_missing(gateway, component.node, node_link_cost,
				node_link_latency, node_link_bytes, node_link_queue))
				changed++
		for(var/sector_key in gateways_by_sector.Copy())
			if(active_sectors[sector_key])
				continue
			var/datum/netdm_node_record/gateway = gateways_by_sector[sector_key]
			if(gateway && SSnetdm.is_active_node(gateway))
				SSnetdm.remove_node(gateway)
				changed++
			gateways_by_sector.Remove(sector_key)
		topology_dirty = FALSE
	changed += refresh_sector_uplinks()
	return changed

/datum/controller/subsystem/netfabric/proc/flush_topology_mutations()
	if(isnull(SSnetdm) || !SSnetdm.synchronized)
		return
	var/flush_attempts = 0
	while(length(SSnetdm.pending_mutations) && flush_attempts < 4)
		if(!SSnetdm.flush_mutations())
			break
		flush_attempts++

/datum/controller/subsystem/netfabric/proc/send_node_request(datum/component/netfabric_node/source_component,
	datum/component/netfabric_node/target_component, endpoint_name, list/envelope,
	callback = null, timeout_ticks = NETFABRIC_DEFAULT_TIMEOUT_TICKS,
	ttl = NETFABRIC_DEFAULT_TTL)
	if(isnull(SSnetdm) || !istype(source_component) || !istype(target_component))
		return null
	if(!source_component.is_connected() || !target_component.is_connected())
		return null
	if(!isnull(callback) && !SSnetdm.is_callback_valid(callback))
		return null
	refresh_topology()
	flush_topology_mutations()
	if(!SSnetdm.is_ready())
		return null
	var/datum/netdm_node_record/source_node = source_component.node
	var/datum/netdm_node_record/target_node = target_component.node
	var/correlation = SSnetdm.send_request(
		source_node,
		NETFABRIC_SERVICE_NAME,
		endpoint_name,
		envelope,
		list(src, PROC_REF(handle_request_completion)),
		timeout_ticks,
		ttl,
		target_node)
	if(!correlation)
		return null
	pending_requests[correlation] = list(
		"callback" = callback,
		"source_node" = "[source_node.id]",
		"target_node" = "[target_node.id]",
		"endpoint" = endpoint_name,
		"created" = world.time)
	total_requests++
	return correlation

/datum/controller/subsystem/netfabric/proc/cancel_request(correlation, reason = "cancelled")
	if(!istext(correlation) || !pending_requests[correlation] || isnull(SSnetdm))
		return null
	return SSnetdm.cancel_request(correlation, reason)

/datum/controller/subsystem/netfabric/proc/handle_request_completion(list/event)
	if(!islist(event))
		return
	var/correlation = event["correlationId"]
	if(!istext(correlation))
		return
	var/list/entry = pending_requests[correlation]
	if(!islist(entry))
		return
	pending_requests.Remove(correlation)
	var/state = event["state"]
	var/outcome = event["outcome"]
	var/failure = event["failure"]
	var/reason = event["reason"]
	var/ok = state == "completed" && outcome == "applied"
	if(ok)
		completed_requests++
	else if(state == "completed" && outcome == "rejected")
		rejected_requests++
	else
		failed_requests++
	var/body = event["body"]
	var/data = null
	if(islist(body) && body["v"] == NETFABRIC_ENVELOPE_VERSION && ("data" in body))
		data = body["data"]
	else if(!isnull(body))
		data = body
	var/list/result = list(
		"ok" = ok,
		"state" = state,
		"outcome" = outcome,
		"failure" = failure,
		"reason" = reason,
		"sourceNode" = entry["source_node"],
		"targetNode" = entry["target_node"],
		"endpoint" = entry["endpoint"],
		"correlationId" = correlation,
		"requestId" = event["requestId"],
		"data" = data,
		"raw" = event)
	var/callback = entry["callback"]
	if(!isnull(callback) && !isnull(SSnetdm))
		SSnetdm.invoke_callback(callback, result)

/datum/controller/subsystem/netfabric/proc/status()
	return list(
		"nodes" = length(node_components),
		"sectors" = length(gateways_by_sector),
		"pending_requests" = length(pending_requests),
		"total_requests" = total_requests,
		"completed_requests" = completed_requests,
		"rejected_requests" = rejected_requests,
		"failed_requests" = failed_requests,
		"topology_dirty" = topology_dirty)
