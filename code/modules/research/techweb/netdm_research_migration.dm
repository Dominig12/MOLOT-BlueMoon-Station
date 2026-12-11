/// One-time import of a stopped netDM Host journal into its native DM techwebs.
/datum/controller/subsystem/research
	var/list/netdm_research_import
	var/netdm_research_import_path
	var/netdm_research_import_receipt
	var/netdm_research_import_failed = FALSE
	var/list/netdm_research_disk_manifests

/datum/controller/subsystem/research/proc/netdm_research_ready()
	return !netdm_research_import_failed && isnull(netdm_research_import)

/datum/controller/subsystem/research/proc/netdm_research_disk_manifest(id)
	return netdm_research_disk_manifests?[id]

/datum/controller/subsystem/research/proc/netdm_research_import_error(reason)
	netdm_research_import_failed = TRUE
	netdm_research_import = null
	log_world("netDM R&D import refused: [reason]. Check the manifest and restart before enabling R&D.")
	return FALSE

/// Validate the interchange against the same catalogue used by the running game.
/datum/controller/subsystem/research/proc/prepare_netdm_research_import()
	var/path = world.GetConfig("env", "NETDM_RESEARCH_IMPORT")
	if(!path)
		return
	if(!fexists(path))
		netdm_research_import_error("configured manifest file is missing")
		return
	var/source_text = file2text(path)
	var/list/manifest = safe_json_decode(source_text, null)
	if(!islist(manifest))
		netdm_research_import_error("invalid manifest JSON")
		return
	var/list/webs = manifest["webs"]
	var/list/disks = manifest["disks"]
	var/round_id = manifest["round"]
	var/regex/round_format = regex("^\[0-9a-f\]{8}-\[0-9a-f\]{4}-\[0-9a-f\]{4}-\[0-9a-f\]{4}-\[0-9a-f\]{12}$")
	if(manifest["version"] != 1 || !istext(round_id) || !round_format.Find(round_id) || !islist(webs) || !islist(disks))
		netdm_research_import_error("invalid manifest header")
		return
	var/receipt_path = "[path].consumed"
	var/receipt = json_encode(list("round" = round_id, "digest" = md5(source_text)))
	if(fexists(receipt_path))
		var/prior_receipt = file2text(receipt_path)
		if(prior_receipt == receipt)
			log_world("netDM R&D import already consumed for legacy round [round_id].")
		else if(prior_receipt == "applying [receipt]")
			netdm_research_import_error("previous import did not complete")
		else
			netdm_research_import_error("manifest file and consumption receipt differ")
		return

	var/regex/point_format = regex("^\[0-9\]{1,19}$")
	for(var/network_id in webs)
		var/list/web_data = webs[network_id]
		if(!istext(network_id) || !netdm_valid_research_knowledge(web_data) || !islist(web_data["pointsMilli"]))
			netdm_research_import_error("invalid research network record")
			return
		var/list/balance = list()
		var/list/points = web_data["pointsMilli"]
		for(var/point_type in points)
			var/milli = points[point_type]
			if(!point_types[point_type] || !istext(milli) || !point_format.Find(milli))
				netdm_research_import_error("invalid point balance for network [network_id]")
				return
			// Parse whole and fractional points together to round only once to BYOND's number format.
			var/fraction_start = length(milli) - 2
			if(fraction_start > 1)
				balance[point_type] = text2num("[copytext(milli, 1, fraction_start)].[copytext(milli, fraction_start)]")
			else
				balance[point_type] = text2num(milli) / 1000
		web_data["balance"] = balance

	var/regex/catalog_format = regex("^\[0-9a-f\]{64}$")
	for(var/disk_id in disks)
		var/list/disk_data = disks[disk_id]
		if(!istext(disk_id) || !netdm_valid_research_knowledge(disk_data) || !webs[disk_data["sourceDomain"]])
			netdm_research_import_error("invalid technology disk record")
			return
		var/version = disk_data["version"]
		var/catalog_hash = disk_data["catalogHash"]
		if(!isnum(version) || version < 1 || version != floor(version) || !istext(catalog_hash) || !catalog_format.Find(catalog_hash))
			netdm_research_import_error("invalid technology disk version or catalogue")
			return

	netdm_research_import = manifest
	netdm_research_import_path = receipt_path
	netdm_research_import_receipt = receipt

/datum/controller/subsystem/research/proc/netdm_valid_research_knowledge(list/record)
	if(!islist(record))
		return FALSE
	var/list/unlocked = record["unlocked"]
	var/list/boosts = record["boosts"]
	if(!islist(unlocked) || !islist(boosts))
		return FALSE
	for(var/node_id in unlocked)
		if(!istext(node_id) || !techweb_nodes[node_id])
			return FALSE
	for(var/node_id in boosts)
		var/list/discounts = boosts[node_id]
		if(!istext(node_id) || !techweb_nodes[node_id] || !islist(discounts))
			return FALSE
		for(var/point_type in discounts)
			var/amount = discounts[point_type]
			if(!point_types[point_type] || !isnum(amount) || amount < 0 || amount != floor(amount))
				return FALSE
	return TRUE

/// The first research tick runs after map initialization, when faction webs have their native subtype.
/datum/controller/subsystem/research/proc/apply_netdm_research_import()
	if(isnull(netdm_research_import))
		return !netdm_research_import_failed
	var/list/webs = netdm_research_import["webs"]
	var/list/targets = list()
	for(var/network_id in webs)
		var/datum/techweb/web = network_id == "station" ? science_tech : rnd_networks[network_id]
		if(QDELETED(web) || (network_id != "station" && web == science_tech) || targets[web])
			return netdm_research_import_error("network [network_id] did not resolve to a distinct techweb")
		targets[web] = webs[network_id]

	if(fexists(netdm_research_import_path))
		return netdm_research_import_error("another import already claimed the manifest")
	var/claim = "applying [netdm_research_import_receipt]"
	rustg_file_write(claim, netdm_research_import_path)
	if(file2text(netdm_research_import_path) != claim)
		return netdm_research_import_error("could not record the migration claim")

	for(var/datum/techweb/web as anything in targets)
		var/list/web_data = targets[web]
		var/list/balance = web_data["balance"]
		for(var/point_type in point_types)
			web.research_points[point_type] = balance[point_type] || 0
		web.netdm_import_knowledge(web_data["unlocked"], web_data["boosts"])
	rustg_file_write(netdm_research_import_receipt, netdm_research_import_path)
	if(file2text(netdm_research_import_path) != netdm_research_import_receipt)
		return netdm_research_import_error("could not finish the consumption receipt")
	netdm_research_disk_manifests = netdm_research_import["disks"]
	log_world("netDM R&D imported legacy round [netdm_research_import["round"]] into [length(targets)] techwebs with [length(netdm_research_disk_manifests)] disk manifests.")
	netdm_research_import = null
	return TRUE

/// Historical discoveries and restored technology disks grant designs without spending or paying bounty.
/datum/techweb/proc/netdm_import_knowledge(list/unlocked, list/boosts)
	for(var/node_id in boosts)
		var/list/saved = boosts[node_id]
		var/list/current = boosted_nodes[node_id]
		if(!islist(current))
			current = list()
			boosted_nodes[node_id] = current
		for(var/point_type in saved)
			current[point_type] = max(current[point_type] || 0, saved[point_type])

	var/list/imported = list()
	var/previous_bounty = pays_research_bounty
	pays_research_bounty = FALSE
	for(var/node_id in unlocked)
		if(researched_nodes[node_id])
			continue
		hidden_nodes -= node_id
		if(research_node_id(node_id, TRUE, FALSE))
			imported += node_id
	pays_research_bounty = previous_bounty
	for(var/node_id in imported)
		SEND_GLOBAL_SIGNAL(COMSIG_GLOB_RESEARCH_NODE_UNLOCKED, node_id)
	return length(imported)
