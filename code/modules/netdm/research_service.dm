/// The service carries console reads and commands to the server's native techweb.
/datum/netdm_research_service
	parent_type = /datum/netdm_integration
	var/list/servers = list()
	var/list/consoles = list()
	var/serial = 0

/datum/netdm_research_service/reset_session()
	for(var/datum/weakref/ref as anything in consoles)
		var/obj/machinery/computer/rdconsole/console = ref.resolve()
		if(console)
			console.netdm_research = null
		else
			consoles -= ref

/datum/netdm_research_service/proc/add_server(obj/machinery/rnd/server/server)
	servers[server.netdm_research_instance] = WEAKREF(server)

/datum/netdm_research_service/proc/remove_server(obj/machinery/rnd/server/server)
	if(server.netdm_research_instance)
		servers -= server.netdm_research_instance

/datum/netdm_research_service/proc/add_console(obj/machinery/computer/rdconsole/console, datum/component/netdm_node/node)
	if(node.endpoint())
		consoles[WEAKREF(console)] = TRUE

/datum/netdm_research_service/proc/remove_console(obj/machinery/computer/rdconsole/console)
	consoles -= WEAKREF(console)

/datum/netdm_research_service/state()
	return "research_owner=dm research_servers=[length(servers)]"

/datum/netdm_research_service/proc/binding(obj/machinery/computer/rdconsole/console)
	var/list/binding = console.netdm_research
	if(binding?["web"] != WEAKREF(console.stored_research))
		binding = null
	if(!binding)
		binding = list("web" = WEAKREF(console.stored_research))
		console.netdm_research = binding
	return binding

/datum/netdm_research_service/proc/resolve_server(instance)
	if(!istext(instance))
		return null
	var/datum/weakref/ref = servers[instance]
	return ref?.resolve()

/datum/netdm_research_service/proc/find_server(obj/machinery/computer/rdconsole/console, list/search)
	var/datum/component/netdm_node/node = console.GetComponent(/datum/component/netdm_node)
	var/area/zone = netdm_power_area(get_area(console))
	var/obj/machinery/power/apc/apc = zone?.power_apc
	if(!node || !apc)
		return FALSE
	return SSnetdm_observe.integration(/datum/netdm_diagnostics)?.query_services(node, apc, "research.server",
		CALLBACK(src, PROC_REF(servers_found), WEAKREF(console), search), 16, search["cursor"])

/datum/netdm_research_service/proc/servers_found(datum/weakref/ref, list/search, list/page)
	var/obj/machinery/computer/rdconsole/console = ref.resolve()
	var/list/binding = console?.netdm_research
	if(binding?["search"] != search || binding["web"] != WEAKREF(console.stored_research))
		return
	if(page?["status"] in list("partial", "complete", "empty"))
		for(var/list/row in page["items"])
			var/instance = row["instance"]
			var/obj/machinery/rnd/server/server = resolve_server(instance)
			if(!server || !server.is_operational() || server.stored_research != console.stored_research)
				continue
			if(isnull(search["best_hops"]) || row["hops"] < search["best_hops"])
				search["best_hops"] = row["hops"]
				search["best"] = instance
	if(page?["status"] == "partial" && page["cursor"] && page["cursor"] != search["cursor"] && world.time < search["deadline"])
		search["cursor"] = page["cursor"]
		if(find_server(console, search))
			return
	binding["search"] = null
	if(page?["status"] in list("complete", "empty"))
		binding["instance"] = search["best"]
	binding["next"] = binding["instance"] ? 0 : world.time + 3 SECONDS
	SStgui.update_uis(console)

/datum/netdm_research_service/proc/console_ui(obj/machinery/computer/rdconsole/console, list/data)
	if(!console.stored_research)
		return
	var/list/binding = binding(console)
	for(var/slot in list("pending", "view_pending"))
		var/list/pending = binding[slot]
		if(pending && world.time >= pending["deadline"])
			binding[slot] = null
			if(!binding["pending"] && !binding["view_pending"])
				binding["instance"] = null
			binding["error"] = "Сервер не подтвердил запрос."
	var/list/search = binding["search"]
	if(search && world.time >= search["deadline"])
		binding["search"] = null
	if(!binding["pending"] && !binding["view_pending"] && !binding["search"] && world.time >= (binding["next"] || 0))
		var/obj/machinery/rnd/server/server = resolve_server(binding["instance"])
		if(server && server.stored_research == console.stored_research && server.is_operational())
			request(console, binding, "view", list("cursor" = 0))
		else
			binding["instance"] = null
			search = list("deadline" = world.time + 30 SECONDS)
			binding["search"] = search
			if(!find_server(console, search))
				binding["search"] = null
				binding["next"] = world.time + 3 SECONDS
	if(binding["nodes"])
		data["nodes"] = binding["nodes"]
		data["researched_designs"] = binding["designs"]
		data["points"] = binding["points"]
		data["points_last_tick"] = binding["income"]
	data["web_org"] = binding["organization"] || "R&D"
	if(!binding["instance"])
		data["web_org"] += " · поиск сервера"
	else if(binding["error"])
		data["web_org"] += " · [binding["error"]]"

/datum/netdm_research_service/proc/request(obj/machinery/computer/rdconsole/console, list/binding, command, list/arguments, list/pending)
	var/datum/component/netdm_node/node = console.GetComponent(/datum/component/netdm_node)
	if(!pending)
		pending = list("command" = command, "instance" = binding["instance"], "arguments" = arguments)
	var/key = "rd-[++serial]"
	var/datum/callback/on_accept = CALLBACK(src, PROC_REF(accepted), WEAKREF(console), binding, pending)
	var/list/queued = node?.request_service(pending["instance"], command, key, arguments, on_accept,
		command_access = pending["access"], effect = (command != "view"))
	if(!queued)
		binding["next"] = world.time + 2 SECONDS
		return FALSE
	pending["arguments"] = arguments
	pending["operation"] = null
	pending["deadline"] = world.time + 12 SECONDS
	var/slot = command == "view" ? "view_pending" : "pending"
	binding[slot] = pending
	return TRUE

/datum/netdm_research_service/proc/accepted(datum/weakref/ref, list/binding, list/pending, list/entry, list/reply)
	var/obj/machinery/computer/rdconsole/console = ref.resolve()
	var/slot = pending["command"] == "view" ? "view_pending" : "pending"
	if(!console || console.netdm_research != binding || binding[slot] != pending || pending["arguments"] != entry["arguments"])
		return
	var/list/value = reply?["result"]?["value"]
	if(reply?["ok"] && value?["operationId"])
		pending["operation"] = "[value["operationId"]]"
		return
	failed(console, binding, slot, reply?["error"] || "нет ответа")

/datum/netdm_research_service/proc/failed(obj/machinery/computer/rdconsole/console, list/binding, slot, reason)
	binding[slot] = null
	if(!binding["pending"] && !binding["view_pending"])
		binding["instance"] = null
	binding["next"] = world.time + 2 SECONDS
	binding["error"] = reason
	SStgui.update_uis(console)

/datum/netdm_research_service/proc/console_research(obj/machinery/computer/rdconsole/console, node_id, mob/user)
	var/list/binding = binding(console)
	if(!binding["instance"] || binding["pending"] || !istext(node_id))
		console.say("R&D-сервер ещё недоступен или обрабатывает запрос.")
		return FALSE
	for(var/list/row in binding["nodes"])
		if(row["id"] != node_id)
			continue
		var/list/costs = row["costs"]
		var/list/arguments = list("node" = node_id, "quote" = round(costs[TECHWEB_POINT_TYPE_GENERIC] || 0))
		var/list/pending = list("command" = "research", "instance" = binding["instance"], "costs" = costs,
			"user" = WEAKREF(user), "access" = netdm_capture_command_access(user))
		return request(console, binding, "research", arguments, pending)
	return FALSE

/datum/netdm_research_service/proc/console_disk(obj/machinery/computer/rdconsole/console, command, mob/user, design_slot)
	var/list/binding = binding(console)
	var/obj/item/disk = isnull(design_slot) ? console.t_disk : console.d_disk
	if(!binding["instance"] || binding["pending"] || QDELETED(disk))
		console.say("Вставьте диск и дождитесь связи с R&D-сервером.")
		return FALSE
	if(!isnull(design_slot) && (design_slot < 0 || design_slot > console.d_disk.max_blueprints || round(design_slot) != design_slot))
		return FALSE
	var/disk_key = "disk-[++serial]"
	var/list/pending = list("command" = command, "instance" = binding["instance"], "disk" = WEAKREF(disk),
		"access" = netdm_capture_command_access(user))
	var/list/arguments = list("disk" = disk_key)
	if(!isnull(design_slot))
		arguments["designSlot"] = design_slot
	return request(console, binding, command, arguments, pending)

/datum/netdm_research_service/proc/answer(obj/machinery/computer/rdconsole/console, list/item)
	var/list/binding = console.netdm_research
	var/slot = item["command"] == "view" ? "view_pending" : "pending"
	var/list/pending = console.netdm_research_pending(item, slot)
	if(!pending)
		return TRUE
	var/list/payload = item["payload"]
	if(item["outcome"] == "rejected_by_world" || !islist(payload))
		failed(console, binding, slot, item["reason"] || "ошибка сервера")
		return TRUE
	if(item["command"] == "view")
		var/list/nodes = json_decode(payload["nodes"])
		var/list/designs = json_decode(payload["designs"])
		if(!islist(nodes) || !islist(designs) || payload["cursor"] != pending["arguments"]["cursor"])
			failed(console, binding, slot, "Некорректная страница базы данных.")
			return TRUE
		var/list/all_nodes = pending["nodes"] || list()
		var/list/all_designs = pending["designs"] || list()
		all_nodes += nodes
		for(var/design in designs)
			all_designs[design] = TRUE
		pending["nodes"] = all_nodes
		pending["designs"] = all_designs
		var/next = payload["next"]
		if(next)
			if(next <= payload["cursor"] || !request(console, binding, "view", list("cursor" = next), pending))
				failed(console, binding, slot, "Страница базы данных недоступна.")
			return TRUE
		binding["nodes"] = all_nodes
		binding["designs"] = all_designs
		binding["points"] = json_decode(payload["points"])
		binding["income"] = json_decode(payload["income"])
		binding["organization"] = payload["organization"]
		binding["next"] = world.time + 10 SECONDS
	else
		if(item["command"] == "research")
			switch(payload["outcome"])
				if("researched")
					console.say("Исследование завершено.")
				if("insufficient_points")
					console.say("Недостаточно очков исследований.")
				if("quote_changed")
					console.say("Стоимость изменилась. Проверьте обновлённый список.")
				else
					console.say("Исследование отклонено ([payload["outcome"]]).")
		else if(!isnull(pending["arguments"]["designSlot"]))
			console.say("Чертежи загружены с диска.")
		else
			console.say(item["command"] == "backup" ? "Исследования записаны на диск." : "Исследования загружены с диска.")
		binding["next"] = 0
		binding["view_pending"] = null
	binding[slot] = null
	binding["error"] = null
	SStgui.update_uis(console)
	return TRUE

/obj/machinery/computer/rdconsole/proc/netdm_research_answered(list/item)
	return SSnetdm_observe.integration(/datum/netdm_research_service).answer(src, item)

/obj/item/disk/tech_disk
	/// Legacy journal-backed disks can still be resolved against the imported manifest.
	var/netdm_disk

/// Runtime Station has a console but no server. Supply the real endpoint used by its canary.
/proc/netdm_spawn_stand_rnd_server()
	if(SSmapping.config?.map_name != "Runtime Station" || length(SSresearch.servers))
		return null
	var/obj/machinery/computer/rdconsole/console = locate(/obj/machinery/computer/rdconsole) in GLOB.machines
	if(!console)
		return null
	for(var/range in 1 to 3)
		for(var/turf/open/floor/spot in orange(range, console))
			if(!spot.is_blocked_turf(TRUE))
				return new /obj/machinery/rnd/server(spot)
	return null
