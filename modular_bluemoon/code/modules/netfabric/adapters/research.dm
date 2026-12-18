// Адаптация носителей techweb: любой объект с компонентом techweb_holder
// получает сетевой узел, а серверы дополнительно принимают запросы на
// изменение исследований. Консоль отправляет такое изменение именно серверу.

/obj/machinery/computer/rdconsole/var/datum/weakref/netfabric_last_operator
/obj/machinery/computer/rdconsole/var/list/netfabric_research_state
/obj/machinery/computer/rdconsole/var/netfabric_research_request_serial = 0
/obj/machinery/computer/rdconsole/var/netfabric_research_pending_serial = 0
/obj/machinery/computer/rdconsole/var/netfabric_next_research_refresh = 0
/obj/machinery/computer/rdconsole/var/netfabric_research_error = null

/datum/component/techweb_holder/RegisterWithParent()
	. = ..()
	if(!istype(parent, /atom))
		return
	var/datum/component/netfabric_node/node = parent.netfabric_connect()
	if(!node)
		return
	if(node.endpoints["get_techweb"])
		return
	node.add_endpoint(
		"get_techweb",
		CALLBACK(src, PROC_REF(netfabric_op_get_techweb)),
		NETFABRIC_ACCESS_TRUSTED,
		FALSE,
		"Текущая исследовательская сеть носителя techweb")

/datum/component/techweb_holder/proc/netfabric_op_get_techweb(list/context)
	if(QDELETED(src) || QDELETED(parent))
		return netfabric_reject("holder_unavailable")
	var/datum/techweb/web = linked_techweb
	if(!istype(web) || QDELETED(web))
		return netfabric_reject("network_unavailable")
	return list(
		"holder" = REF(parent),
		"holder_type" = "[parent.type]",
		"techweb_id" = web.id,
		"organization" = web.organization,
		"counts" = list(
			"researched_nodes" = length(web.researched_nodes),
			"available_nodes" = length(web.available_nodes),
			"visible_nodes" = length(web.visible_nodes),
			"researched_designs" = length(web.researched_designs)),
		"research_points" = web.research_points.Copy())

/obj/machinery/rnd/server/netfabric_setup(datum/component/netfabric_node/node)
	node.add_endpoint(
		"get_status",
		CALLBACK(src, PROC_REF(netfabric_get_status)),
		NETFABRIC_ACCESS_TRUSTED,
		FALSE,
		"Состояние исследовательского сервера и его сети")
	node.add_endpoint(
		"get_snapshot",
		CALLBACK(src, PROC_REF(netfabric_get_snapshot)),
		NETFABRIC_ACCESS_TRUSTED,
		FALSE,
		"Ограниченный снимок исследовательской сети сервера")
	node.add_endpoint(
		"research_node",
		CALLBACK(src, PROC_REF(netfabric_op_research_node)),
		NETFABRIC_ACCESS_PRIVATE,
		TRUE,
		"Исследование технологии в сети сервера по запросу консоли",
		CALLBACK(src, PROC_REF(netfabric_authorize_research_console)))
	node.add_endpoint(
		"get_console_state",
		CALLBACK(src, PROC_REF(netfabric_get_console_state)),
		NETFABRIC_ACCESS_PRIVATE,
		FALSE,
		"Состояние исследовательской сети для консоли РнД",
		CALLBACK(src, PROC_REF(netfabric_authorize_research_console_read)))
	return TRUE

/obj/machinery/rnd/server/proc/netfabric_get_console_state(list/context)
	if(QDELETED(src))
		return netfabric_reject("server_unavailable")
	var/datum/techweb/techweb = stored_research
	if(!istype(techweb) || QDELETED(techweb))
		return netfabric_reject("network_unavailable")
	var/list/nodes = list()
	for(var/node_id in techweb.tiers)
		if(techweb.hidden_nodes[node_id])
			continue
		var/datum/techweb_node/node = SSresearch.techweb_node_by_id(node_id)
		if(!istype(node))
			continue
		var/list/costs = node.get_price(techweb)
		nodes += list(list(
			"id" = node.id,
			"can_unlock" = techweb.can_afford(costs),
			"costs" = costs,
			"tier" = techweb.tiers[node.id]))
	return list(
		"techweb_id" = techweb.id,
		"organization" = techweb.organization,
		"points" = techweb.research_points.Copy(),
		"points_last_tick" = techweb.last_bitcoins.Copy(),
		"researched_designs" = techweb.researched_designs.Copy(),
		"nodes" = nodes)

/obj/machinery/rnd/server/proc/netfabric_get_status(list/context)
	if(QDELETED(src))
		return netfabric_reject("server_unavailable")
	var/turf/location = get_turf(src)
	var/datum/techweb/web = stored_research
	return list(
		"server" = REF(src),
		"server_id" = server_id,
		"working" = !!working,
		"network_id" = network_id,
		"sector" = location ? netfabric_sector_key(location.z) : null,
		"network" = istype(web) ? list(
			"id" = web.id,
			"organization" = web.organization) : null)

/obj/machinery/rnd/server/proc/netfabric_get_snapshot(list/context)
	if(QDELETED(src))
		return netfabric_reject("server_unavailable")
	var/datum/techweb/techweb = stored_research
	if(!istype(techweb) || QDELETED(techweb))
		return netfabric_reject("network_unavailable")
	var/list/data = context["data"]
	var/limit = netfabric_limit_from_data(data, 128, 1024)
	var/list/researched_nodes = list()
	var/list/available_nodes = list()
	var/list/visible_nodes = list()
	var/list/researched_designs = list()
	var/truncated = FALSE
	truncated = !netfabric_collect_ids(techweb.researched_nodes, researched_nodes, limit) || truncated
	truncated = !netfabric_collect_ids(techweb.available_nodes, available_nodes, limit) || truncated
	truncated = !netfabric_collect_ids(techweb.visible_nodes, visible_nodes, limit) || truncated
	truncated = !netfabric_collect_ids(techweb.researched_designs, researched_designs, limit) || truncated
	return list(
		"id" = techweb.id,
		"organization" = techweb.organization,
		"counts" = list(
			"researched_nodes" = length(techweb.researched_nodes),
			"available_nodes" = length(techweb.available_nodes),
			"visible_nodes" = length(techweb.visible_nodes),
			"researched_designs" = length(techweb.researched_designs)),
		"research_points" = techweb.research_points.Copy(),
		"researched_nodes" = researched_nodes,
		"available_nodes" = available_nodes,
		"visible_nodes" = visible_nodes,
		"researched_designs" = researched_designs,
		"limit" = limit,
		"truncated" = truncated)

/obj/machinery/rnd/server/proc/netfabric_collect_ids(list/source, list/destination, limit)
	if(!islist(source))
		return TRUE
	var/total = 0
	for(var/key in source)
		if(!istext(key))
			continue
		total++
		if(length(destination) < limit)
			destination += key
	sortTim(destination, GLOBAL_PROC_REF(cmp_text_asc))
	return total <= limit

/obj/machinery/rnd/server/proc/netfabric_authorize_research_console(list/auth)
	var/datum/source_owner = auth["sourceOwner"]
	if(!istype(source_owner, /obj/machinery/computer/rdconsole))
		return "source_is_not_rdconsole"
	var/obj/machinery/computer/rdconsole/console = source_owner
	if(QDELETED(console) || console.locked || !console.research_control)
		return "console_locked"
	var/datum/techweb/source_web = console.stored_research
	var/datum/techweb/server_web = stored_research
	if(!istype(source_web) || !istype(server_web) || source_web != server_web)
		return "network_mismatch"
	return null

/obj/machinery/rnd/server/proc/netfabric_authorize_research_console_read(list/auth)
	var/datum/source_owner = auth["sourceOwner"]
	if(!istype(source_owner, /obj/machinery/computer/rdconsole))
		return "source_is_not_rdconsole"
	var/obj/machinery/computer/rdconsole/console = source_owner
	if(QDELETED(console))
		return "console_unavailable"
	var/datum/techweb/source_web = console.stored_research
	var/datum/techweb/server_web = stored_research
	if(!istype(source_web) || !istype(server_web) || source_web != server_web)
		return "network_mismatch"
	return null

/obj/machinery/computer/rdconsole/proc/netfabric_reset_research_state()
	netfabric_research_state = null
	netfabric_research_request_serial++
	netfabric_research_pending_serial = 0
	netfabric_next_research_refresh = 0
	netfabric_research_error = null

/obj/machinery/computer/rdconsole/proc/netfabric_request_console_state(force = FALSE)
	if(QDELETED(src) || !istype(stored_research))
		return null
	if(netfabric_research_pending_serial)
		if(!force)
			return null
		netfabric_research_pending_serial = 0
	if(!force && world.time < netfabric_next_research_refresh)
		return null
	var/obj/machinery/rnd/server/server = netfabric_research_server()
	netfabric_next_research_refresh = world.time + NETFABRIC_RESEARCH_STATE_REFRESH
	if(QDELETED(server))
		netfabric_research_error = "server_unavailable"
		return null
	netfabric_research_request_serial++
	var/request_serial = netfabric_research_request_serial
	var/correlation = netfabric_send(
		server,
		"get_console_state",
		list(),
		CALLBACK(src, PROC_REF(netfabric_on_console_state), request_serial),
		NETFABRIC_RESEARCH_STATE_TIMEOUT_TICKS,
		NETFABRIC_DEFAULT_TTL)
	if(!correlation)
		netfabric_research_error = "request_send_failed"
		return null
	netfabric_research_pending_serial = request_serial
	netfabric_research_error = null
	return correlation

/obj/machinery/computer/rdconsole/proc/netfabric_on_console_state(list/result, request_serial)
	if(QDELETED(src))
		return
	if(request_serial != netfabric_research_pending_serial)
		return
	netfabric_research_pending_serial = 0
	netfabric_next_research_refresh = world.time + NETFABRIC_RESEARCH_STATE_REFRESH
	if(!islist(result) || !result["ok"])
		var/reason = islist(result) ? (result["reason"] || result["failure"]) : null
		netfabric_research_error = istext(reason) ? reason : "request_failed"
		return
	var/list/data = result["data"]
	if(!islist(data))
		netfabric_research_error = "invalid_response"
		return
	if(!istype(stored_research) || data["techweb_id"] != stored_research.id)
		netfabric_research_error = "network_mismatch"
		return
	var/list/points = data["points"]
	var/list/points_last_tick = data["points_last_tick"]
	var/list/researched_designs = data["researched_designs"]
	var/list/nodes = data["nodes"]
	if(!islist(points) || !islist(points_last_tick) || !islist(researched_designs) || !islist(nodes))
		netfabric_research_error = "invalid_response"
		return
	netfabric_research_state = list(
		"techweb_id" = data["techweb_id"],
		"organization" = istext(data["organization"]) ? data["organization"] : "—",
		"points" = points.Copy(),
		"points_last_tick" = points_last_tick.Copy(),
		"researched_designs" = researched_designs.Copy(),
		"nodes" = nodes.Copy())
	netfabric_research_error = null
	ui_update()

/obj/machinery/rnd/server/proc/netfabric_op_research_node(list/context)
	if(QDELETED(src))
		return netfabric_reject("server_unavailable")
	var/datum/techweb/techweb = stored_research
	if(!istype(techweb) || QDELETED(techweb))
		return netfabric_reject("network_unavailable")
	var/list/data = context["data"]
	var/node_id = data["node_id"]
	if(!istext(node_id) || !length(node_id) || length(node_id) > NETFABRIC_MAX_ID_LENGTH)
		return netfabric_reject("invalid_node")
	if(!techweb.available_nodes[node_id] || techweb.researched_nodes[node_id])
		return netfabric_reject("node_unavailable")
	var/datum/techweb_node/tech_node = SSresearch.techweb_node_by_id(node_id)
	if(!istype(tech_node))
		return netfabric_reject("unknown_node")
	var/list/price = tech_node.get_price(techweb)
	if(!techweb.can_afford(price))
		return netfabric_reject("insufficient_points")
	var/datum/source_owner = context["sourceOwner"]
	if(!istype(source_owner, /obj/machinery/computer/rdconsole))
		return netfabric_reject("forbidden_source")
	var/obj/machinery/computer/rdconsole/console = source_owner
	if(QDELETED(console) || console.locked || !console.research_control)
		return netfabric_reject("console_locked")
	if(console.stored_research != techweb)
		return netfabric_reject("network_mismatch")
	if(!techweb.research_node_id(node_id))
		return netfabric_reject("research_failed")
	var/node_points = econ_node_points(tech_node, techweb)
	SSresearch.on_node_researched(node_id, techweb)
	SEND_GLOBAL_SIGNAL(COMSIG_GLOB_RESEARCH_NODE_UNLOCKED, node_id)
	var/mob/actor = console.netfabric_last_operator?.resolve()
	if(QDELETED(actor))
		actor = null
	if(!actor && istext(console.fingerprintslast))
		actor = get_mob_by_key(console.fingerprintslast)
	var/actor_name = actor ? key_name(actor) : (istext(console.fingerprintslast) ? console.fingerprintslast : "Unknown")
	investigate_log("[actor_name] researched [node_id]([json_encode(price)]) on techweb id [techweb.id].", INVESTIGATE_RESEARCH)
	if(techweb == SSresearch.science_tech)
		SSblackbox.record_feedback("associative", "science_techweb_unlock", 1, list(
			"id" = "[node_id]",
			"name" = tech_node.display_name,
			"price" = "[json_encode(price)]",
			"time" = SQLtime()))
	if(techweb.pays_research_bounty && actor)
		SSeconomy.record_work(ACCOUNT_SCI, WORK_SCI_NODE, node_points / ECON_NODE_POINTS_UNIT,
			actor, memo = "Исследование: [tech_node.display_name]")
	var/logname = netfabric_research_logname(console, actor)
	var/turf/console_turf = get_turf(console)
	var/console_x = console_turf ? console_turf.x : 0
	var/console_y = console_turf ? console_turf.y : 0
	var/console_z = console_turf ? console_turf.z : 0
	var/log_index = length(techweb.research_logs)
	techweb.research_logs += null
	techweb.research_logs[log_index + 1] = list(
		tech_node.display_name,
		price["General Research"],
		logname,
		"[get_area(console)] ([console_x],[console_y],[console_z])")
	return list(
		"node_id" = node_id,
		"display_name" = tech_node.display_name,
		"price" = price.Copy(),
		"node_points" = node_points,
		"techweb_id" = techweb.id,
		"organization" = techweb.organization)

/obj/machinery/rnd/server/proc/netfabric_research_logname(obj/machinery/computer/rdconsole/console,
	mob/actor)
	if(isAI(actor))
		return "AI: [actor.name]"
	if(iscarbon(actor))
		var/mob/living/carbon/carbon_actor = actor
		var/obj/item/card/id/idcard = null
		if(ishuman(actor))
			var/mob/living/carbon/human/human_actor = actor
			var/obj/item/worn_item = human_actor.wear_id
			if(istype(worn_item))
				var/obj/item/card/id/worn_id = worn_item.GetID()
				if(istype(worn_id))
					idcard = worn_id
		else
			var/obj/item/held_item = carbon_actor.get_active_held_item()
			if(istype(held_item, /obj/item/card/id))
				idcard = held_item
		if(istype(idcard))
			return "User: [idcard.registered_name]"
	if(istext(console.fingerprintslast) && length(console.fingerprintslast))
		return console.fingerprintslast
	return "Unknown"

/obj/machinery/computer/rdconsole/proc/netfabric_research_server()
	var/datum/techweb/web = stored_research
	if(!istype(web) || QDELETED(web))
		return null
	var/turf/origin = get_turf(src)
	var/obj/machinery/rnd/server/best_server = null
	var/best_distance = INFINITY
	for(var/obj/machinery/rnd/server/server as anything in SSresearch.servers)
		if(QDELETED(server) || server.stored_research != web)
			continue
		var/turf/server_turf = get_turf(server)
		if(!server_turf)
			continue
		var/distance = 1000000
		if(origin)
			distance = max(abs(server_turf.x - origin.x), abs(server_turf.y - origin.y)) + abs(server_turf.z - origin.z)
		if(isnull(best_server) || distance < best_distance)
			best_server = server
			best_distance = distance
	return best_server

/obj/machinery/computer/rdconsole/proc/netfabric_research_failure_message(reason)
	switch(reason)
		if("insufficient_points")
			return "Недостаточно очков исследований."
		if("invalid_node", "node_unavailable", "unknown_node")
			return "Выбранная технология недоступна для исследования."
		if("network_mismatch", "forbidden_source", "console_locked")
			return "Исследовательский сервер отклонил запрос консоли."
		if("no_route", "timeout", "unknown_service", "unknown_endpoint")
			return "Исследовательский сервер недоступен по сети."
		if("research_failed")
			return "Сервер не смог завершить исследование технологии."
	if(istext(reason) && length(reason))
		return "Не удалось исследовать технологию ([reason])."
	return "Не удалось исследовать технологию."

/obj/machinery/computer/rdconsole/proc/netfabric_on_research_result(list/result,
	datum/weakref/user_ref)
	if(QDELETED(src) || !islist(result))
		return
	var/mob/user = user_ref?.resolve()
	if(QDELETED(user))
		user = null
	if(!result["ok"])
		var/reason = result["reason"]
		if(!istext(reason) || !length(reason))
			reason = result["failure"]
		say(netfabric_research_failure_message(reason))
		return
	var/list/data = result["data"]
	var/display_name = islist(data) && istext(data["display_name"]) ? data["display_name"] : "технологии"
	say("Исследование завершено: [display_name].")
	netfabric_request_console_state(TRUE)
	ui_update()

/obj/machinery/rnd/server/proc/netfabric_request_snapshot(obj/machinery/rnd/server/target,
	callback = null, limit = 128)
	if(QDELETED(target))
		return null
	return netfabric_send(target, "get_snapshot", list("limit" = limit), callback)
