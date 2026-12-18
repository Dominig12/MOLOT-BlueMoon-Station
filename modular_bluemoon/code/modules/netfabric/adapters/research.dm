// Адаптер исследовательских сетей BlueMoon. Отдаёт только чтение:
// список известных техвебов и ограниченный снимок выбранной сети.
/datum/netfabric_provider/research
	id = "research"
	domain = "research"
	version = "1.0"
	description = "Исследовательские сети и снимки техвеба"
	var/max_snapshot_items = 1024

/datum/netfabric_provider/research/configure()
	add_operation(
		"list_networks",
		list(src, PROC_REF(op_list_networks)),
		NETFABRIC_ACCESS_TRUSTED,
		FALSE,
		"Список известных исследовательских сетей")
	add_operation(
		"get_snapshot",
		list(src, PROC_REF(op_get_snapshot)),
		NETFABRIC_ACCESS_TRUSTED,
		FALSE,
		"Ограниченный снимок выбранной исследовательской сети")
	return TRUE

/datum/netfabric_provider/research/proc/collect_networks()
	var/list/result = list()
	var/list/seen = list()
	if(isnull(SSresearch))
		return result
	var/datum/techweb/science = SSresearch.science_tech
	if(istype(science) && !QDELETED(science))
		result["science"] = science
		seen[REF(science)] = TRUE
	if(islist(SSresearch.rnd_networks))
		for(var/network_id in SSresearch.rnd_networks)
			var/datum/web = SSresearch.rnd_networks[network_id]
			if(!istype(web, /datum/techweb) || QDELETED(web) || seen[REF(web)])
				continue
			var/datum/techweb/techweb = web
			var/key = netfabric_safe_key("named", network_id)
			result[key] = techweb
			seen[REF(techweb)] = TRUE
	if(islist(SSresearch.servers))
		for(var/obj/machinery/rnd/server/server as anything in SSresearch.servers)
			if(QDELETED(server) || !istype(server.stored_research, /datum/techweb))
				continue
			var/datum/techweb/techweb = server.stored_research
			if(QDELETED(techweb) || seen[REF(techweb)])
				continue
			var/server_key = istext(server.server_id) && length(server.server_id) ? server.server_id : server.type
			var/key = netfabric_safe_key("server", server_key)
			result[key] = techweb
			seen[REF(techweb)] = TRUE
	return result

/datum/netfabric_provider/research/proc/describe_network(key, datum/techweb/techweb)
	return list(
		"network" = key,
		"id" = techweb.id,
		"organization" = techweb.organization,
		"counts" = list(
			"researched_nodes" = length(techweb.researched_nodes),
			"available_nodes" = length(techweb.available_nodes),
			"visible_nodes" = length(techweb.visible_nodes),
			"researched_designs" = length(techweb.researched_designs)),
		"research_points" = techweb.research_points.Copy())

/datum/netfabric_provider/research/proc/limited_id_list(list/source)
	var/list/items = list()
	var/total = 0
	if(islist(source))
		for(var/key in source)
			total++
			if(istext(key))
				items += key
	sortTim(items, GLOBAL_PROC_REF(cmp_text_asc))
	var/truncated = FALSE
	if(length(items) > max_snapshot_items)
		var/keep_until = max_snapshot_items + 1
		if(keep_until < 1)
			keep_until = 1
		items.Cut(keep_until)
		truncated = TRUE
	return list(
		"items" = items,
		"total" = total,
		"truncated" = truncated)

/datum/netfabric_provider/research/proc/op_list_networks(list/context)
	var/list/networks = collect_networks()
	var/list/keys = list()
	for(var/key in networks)
		keys += key
	sortTim(keys, GLOBAL_PROC_REF(cmp_text_asc))
	var/list/result = list()
	for(var/key as anything in keys)
		var/datum/techweb/techweb = networks[key]
		result += list(describe_network(key, techweb))
	return list(
		"networks" = result,
		"count" = length(result))

/datum/netfabric_provider/research/proc/op_get_snapshot(list/context)
	var/list/data = context["data"]
	var/network_key = data["network"]
	if(!netfabric_valid_identifier(network_key, NETFABRIC_MAX_ID_LENGTH))
		return netfabric_reject("invalid_network")
	var/list/networks = collect_networks()
	var/datum/web = networks[network_key]
	if(!istype(web, /datum/techweb) || QDELETED(web))
		return netfabric_reject("unknown_network")
	var/datum/techweb/techweb = web
	var/list/snapshot = describe_network(network_key, techweb)
	snapshot["researched_nodes"] = limited_id_list(techweb.researched_nodes)
	snapshot["available_nodes"] = limited_id_list(techweb.available_nodes)
	snapshot["visible_nodes"] = limited_id_list(techweb.visible_nodes)
	snapshot["researched_designs"] = limited_id_list(techweb.researched_designs)
	snapshot["truncated"] = snapshot["researched_nodes"]["truncated"] || snapshot["available_nodes"]["truncated"] || snapshot["visible_nodes"]["truncated"] || snapshot["researched_designs"]["truncated"]
	return snapshot
