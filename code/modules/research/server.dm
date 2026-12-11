/// Общий множитель выработки сервера.
///
/// Убывающую отдачу от количества серверов в сети считает SSresearch.calculate_server_coefficient()
/// - sqrt(100/N) отдельно для каждой сети. Здесь раньше висела ВТОРАЯ такая кривая, персональная: сервера
/// с четвёртого получали ещё и личный штраф по позиции в списке. Две кривые перемножались, и
/// суммарный доход фермы переставал расти - пятый сервер давал станции МЕНЬШЕ очков, чем четыре
/// (≈40*ig против 46*ig). Отсюда и жалобы "чинится доп. серверами... а нет, не чинится".
/// Оставлен только прежний бонус, чтобы выработка одиночного сервера не изменилась.
#define RESEARCH_SERVER_OUTPUT_MULTIPLIER 1.2
/// Запас до верхней границы температуры, при которой сервер отключается.
#define RESEARCH_SERVER_TEMP_SHUTDOWN_MARGIN 50

/obj/machinery/rnd/server
	name = "\improper R&D Server"
	desc = "A computer system running a deep neural network that processes arbitrary information to produce data useable in the development of new technologies. In layman's terms, it makes research points."
	icon = 'icons/obj/machines/research.dmi'
	icon_state = "server"
	req_access = list(ACCESS_RD) //ONLY THE R&D CAN CHANGE SERVER SETTINGS.
	circuit = /obj/item/circuitboard/machine/rdserver

	idle_power_usage = 500
	var/datum/techweb/stored_research
	var/netdm_research_instance
	var/network_id = RND_NETWORK_AUTO			//AUTO: станция — science_tech, иначе — сеть сервера рядом, без него автономная изолированная (дефолт)
	var/techweb_type = /datum/techweb/isolated	//Тип техвеба нестанционной сети (фракционные подтипы)
	//Code for point mining here.
	var/working = TRUE			//temperature should break it.
	var/server_id = 0
	var/list/base_mining_income = list(TECHWEB_POINT_TYPE_GENERIC = 2)
	var/heat_gen = 1
	var/income_gen = 1
	var/heating_power = 40000
	var/delay = 5
	var/temp_tolerance_low = 50
	var/temp_tolerance_high = T20C
	var/temp_penalty_coefficient = 0.5	//1 = -1 points per degree above high tolerance. 0.5 = -0.5 points per degree above high tolerance.
	var/datum/looping_sound/server_alarm_small/alarmloop
	/// Сеть AUTO-сервера, выбранная по запросу соседа до LateInitialize; сам сервер потом встаёт в неё же.
	var/datum/techweb/early_network
	var/resolving_network = FALSE

/obj/machinery/rnd/server/Initialize(mapload)
	. = ..()
	GLOB.rndservers_list += src
	SSresearch.servers |= src
	alarmloop = new(src, !working)

	server_id = "[copytext(md5("[world.timeofday][rand()][src]"), 1, 5)]" // Генерируем серверу уникальный айди
	name += " ([uppertext(server_id)])"
	if(mapload)
		return INITIALIZE_HINT_LATELOAD

/obj/machinery/rnd/server/InitNetNode()
	var/datum/component/netdm_node/node = ..("machine.rd.server")
	if(!node)
		return FALSE
	node.host_class = "Server"
	node.security = "secure"
	node.ids = TRUE
	node.max_presences = 2
	var/datum/netdm_service_endpoint/endpoint = node.endpoint()
	if(!endpoint)
		return node
	netdm_research_instance = node.offer("research.server", "research.status", list(
		"status" = PROC_REF(netdm_read_status),
		"view" = PROC_REF(netdm_read_view),
		"research" = PROC_REF(netdm_purchase_research),
		"backup" = netdm_command(PROC_REF(netdm_transfer_disk), allows_yield = TRUE),
		"restore" = netdm_command(PROC_REF(netdm_transfer_disk), allows_yield = TRUE),
		"diagnose" = PROC_REF(netdm_diagnose),
	), instance = "research.srv-[endpoint.id]")
	SSnetdm_observe.integration(/datum/netdm_research_service)?.add_server(src)
	return node

/obj/machinery/rnd/server/LateInitialize()
	. = ..()
	AddComponent(/datum/component/techweb_holder)
	RegisterSignal(src, COMSIG_ATOM_TECHWEB_CHANGED, PROC_REF(on_techweb_changed))
	SEND_SIGNAL(src, COMSIG_ATOM_SET_TECHWEB, get_rnd_network())
	early_network = null

/obj/machinery/rnd/server/process()
	if(!(machine_stat & NOPOWER) && working)
		produce_heat() //аргументов не принимает: раньше сюда уходил ключ ассоциативного списка
	if(get_env_temp() >= (temp_tolerance_high + RESEARCH_SERVER_TEMP_SHUTDOWN_MARGIN) || get_env_temp() <= temp_tolerance_low)
		if(working)
			working = FALSE
			play_alarm()
	else
		if(!working)
			working = TRUE
			alarmloop.stop()

/obj/machinery/rnd/server/examine() // BLUEMOON ADD
	. = ..()
	if (obj_flags & EMAGGED)
		. += "\nThe server's status light is blinking <font color='yellow'>yellow</font>."
	else if(!working)
		. += "\nThe server's status light is blinking [span_red("red")]."
	else if(machine_stat & NOPOWER)
		. += "\nThe server's status light is off."
	else
		. += "\nThe server's status light is blinking [span_green("green")]."
	if(stored_research)
		. += span_notice("Исследовательская сеть: <b>[stored_research.organization]</b>. Мультитул с пустым буфером копирует её с сервера, после чего клик по консоли или машине РнД подключает их к этой сети.")

/// Called by the DM research service after delivery and verification of the server's web.
/obj/machinery/rnd/server/proc/research_from_console(obj/machinery/computer/rdconsole/console, id, mob/user)
	var/datum/techweb/web = stored_research
	if(!web || web != console.stored_research || !web.available_nodes[id] || web.researched_nodes[id])
		return FALSE
	var/datum/techweb_node/TN = SSresearch.techweb_node_by_id(id)
	if(!istype(TN))
		return FALSE
	var/list/price = TN.get_price(web)
	if(!web.research_node_id(id))
		return FALSE
	investigate_log("[key_name(user)] researched [id]([json_encode(price)]) on techweb id [web.id].", INVESTIGATE_RESEARCH)
	if(web == SSresearch.science_tech)
		SSblackbox.record_feedback("associative", "science_techweb_unlock", 1, list("id" = "[id]", "name" = TN.display_name, "price" = "[json_encode(price)]", "time" = SQLtime()))
	SSresearch.on_node_researched(id, web)
	SEND_GLOBAL_SIGNAL(COMSIG_GLOB_RESEARCH_NODE_UNLOCKED, id)
	var/obj/item/card/id/card = user?.get_idcard()
	var/logname = isAI(user) ? "AI: [user.name]" : card ? "User: [card.registered_name]" : "Unknown"
	web.research_logs += list(list(TN.display_name, price[TECHWEB_POINT_TYPE_GENERIC], logname, "[get_area(console)] ([console.x],[console.y],[console.z])"))
	return TRUE

/// Establish the DM sender from the endpoint and check that both devices still use the same web.
/obj/machinery/rnd/server/proc/netdm_request_console(list/item)
	if(QDELETED(src) || !is_operational() || !stored_research || !SSresearch.netdm_research_ready())
		return null
	var/obj/machinery/computer/rdconsole/console = SSnetdm_observe.services.registry.resolve(item["producer"], item["producerGeneration"])
	if(!istype(console) || QDELETED(console) || !console.is_operational() || console.stored_research != stored_research)
		return null
	return console

/obj/machinery/rnd/server/proc/netdm_read_status(list/item)
	if(QDELETED(src) || !is_operational() || !stored_research || !SSresearch.netdm_research_ready())
		return "storage_unavailable"
	var/datum/techweb/web = stored_research
	return list("result" = list("state" = "online", "revision" = 0, "available" = max(0, round(web.research_points[TECHWEB_POINT_TYPE_GENERIC] || 0)),
		"unlocked" = length(web.researched_nodes), "catalog" = "dm"))

/obj/machinery/rnd/server/proc/netdm_read_view(list/item)
	var/obj/machinery/computer/rdconsole/console = netdm_request_console(item)
	if(!console)
		return "storage_unavailable"
	var/list/pending = console.netdm_research_pending(item, "view_pending")
	var/cursor = item["payload"]?["cursor"]
	if(!pending || cursor != pending["arguments"]["cursor"])
		return "unknown_request"
	var/datum/techweb/web = stored_research
	var/list/snapshot = pending["snapshot"]
	if(!cursor)
		var/list/nodes = list()
		for(var/id in web.tiers)
			if(web.hidden_nodes[id])
				continue
			var/datum/techweb_node/node = SSresearch.techweb_node_by_id(id)
			if(istype(node))
				var/list/costs = node.get_price(web)
				nodes += list(list("id" = id, "tier" = web.tiers[id], "costs" = costs, "can_unlock" = !!web.can_afford(costs)))
		snapshot = list("nodes" = nodes, "designs" = web.researched_designs.Copy(), "points" = json_encode(web.research_points),
			"income" = json_encode(web.last_bitcoins || list()), "organization" = web.organization || "R&D")
		pending["snapshot"] = snapshot
	if(!snapshot)
		return "unknown_request"
	var/list/nodes = snapshot["nodes"]
	var/list/designs = snapshot["designs"]
	var/node_end = min((cursor + 1) * 16, length(nodes))
	var/design_end = min((cursor + 1) * 48, length(designs))
	var/list/node_page = list()
	var/list/design_page = list()
	for(var/index = cursor * 16 + 1, index <= node_end, index++)
		node_page += list(nodes[index])
	for(var/index = cursor * 48 + 1, index <= design_end, index++)
		design_page += designs[index]
	var/next = (node_end < length(nodes) || design_end < length(designs)) ? cursor + 1 : 0
	return list("result" = list("cursor" = cursor, "next" = next, "nodes" = json_encode(node_page),
		"designs" = json_encode(design_page), "points" = snapshot["points"], "income" = snapshot["income"], "organization" = snapshot["organization"]))

/obj/machinery/rnd/server/proc/netdm_purchase_research(list/item)
	var/obj/machinery/computer/rdconsole/console = netdm_request_console(item)
	if(!console || console.locked || !console.research_control)
		return "access_denied"
	var/list/pending = console.netdm_research_pending(item)
	var/list/payload = item["payload"]
	var/id = payload["node"]
	if(!pending || pending["arguments"]["node"] != id || \
		pending["arguments"]["quote"] != payload["quote"])
		return "unknown_request"
	var/datum/techweb/web = stored_research
	var/datum/techweb_node/node = SSresearch.techweb_node_by_id(id)
	var/list/costs = istype(node) ? node.get_price(web) : null
	var/outcome = "unknown_node"
	if(costs)
		if(web.researched_nodes[id])
			outcome = "already_researched"
		else if(!web.available_nodes[id])
			outcome = "prerequisites_missing"
		else if(!netdm_research_same_price(costs, pending["costs"]))
			outcome = "quote_changed"
		else if(!web.can_afford(costs))
			outcome = "insufficient_points"
		else
			var/datum/weakref/user_ref = pending["user"]
			outcome = research_from_console(console, id, user_ref?.resolve()) ? "researched" : "storage_unavailable"
	return list("result" = list("outcome" = outcome, "node" = id, "revision" = 0,
		"price" = round(costs?[TECHWEB_POINT_TYPE_GENERIC] || 0), "available" = max(0, round(web.research_points[TECHWEB_POINT_TYPE_GENERIC] || 0))))

/obj/machinery/rnd/server/proc/netdm_research_same_price(list/current, list/quoted)
	if(length(current) != length(quoted))
		return FALSE
	for(var/type in current)
		if(current[type] != quoted[type])
			return FALSE
	return TRUE

/obj/machinery/rnd/server/proc/netdm_transfer_disk(list/item)
	var/obj/machinery/computer/rdconsole/console = netdm_request_console(item)
	if(!console || console.locked)
		return "access_denied"
	var/list/pending = console.netdm_research_pending(item)
	var/datum/weakref/disk_ref = pending?["disk"]
	var/command = item["command"]
	var/list/payload = item["payload"]
	var/disk_key = payload?["disk"]
	var/design_slot = payload?["designSlot"]
	if(!pending || pending["arguments"]["disk"] != disk_key || pending["arguments"]["designSlot"] != design_slot)
		return "disk_unavailable"
	var/datum/techweb/web = stored_research
	if(!isnull(design_slot))
		var/obj/item/disk/design_disk/designs = disk_ref?.resolve()
		if(command != "restore" || QDELETED(designs) || designs != console.d_disk || design_slot > designs.max_blueprints)
			return "disk_unavailable"
		if(design_slot)
			var/datum/design/design = designs.blueprints[design_slot]
			if(!design)
				return "disk_unavailable"
			web.add_design(design, TRUE)
		else
			for(var/datum/design/design in designs.blueprints)
				web.add_design(design, TRUE)
		return list("result" = list("disk" = disk_key, "state" = "restored", "nodes" = length(web.researched_nodes)))
	var/obj/item/disk/tech_disk/disk = disk_ref?.resolve()
	if(QDELETED(disk) || disk != console.t_disk)
		return "disk_unavailable"
	if(command == "backup")
		web.copy_research_to(disk.stored_research)
		disk.netdm_disk = null
	else if(disk.netdm_disk)
		var/list/manifest = SSresearch.netdm_research_disk_manifest(disk.netdm_disk)
		if(!manifest)
			return "unknown_disk"
		web.netdm_import_knowledge(manifest["unlocked"], manifest["boosts"])
	else
		disk.stored_research.copy_research_to(web)
	return list("result" = list("disk" = disk_key, "state" = (command == "backup" ? "written" : "restored"),
		"nodes" = length(web.researched_nodes)))

/obj/machinery/rnd/server/Destroy()
	SSnetdm_observe?.integration(/datum/netdm_research_service)?.remove_server(src)
	early_network = null
	SSresearch.servers -= src
	GLOB.rndservers_list -= src
	QDEL_NULL(alarmloop)
	return ..()

/obj/machinery/rnd/server/RefreshParts()
	var/tot_rating = 0
	for(var/obj/item/stock_parts/SP in src.component_parts)
		tot_rating += SP.rating
	heat_gen = initial(src.heat_gen) / max(1, tot_rating)
	income_gen = 1 + ((tot_rating - 1) * 0.2)
	if(obj_flags & EMAGGED) // Если емагнуто, то будет отрицательное
		income_gen *= -1

/obj/machinery/rnd/server/proc/on_techweb_changed(datum/source, datum/techweb/new_web)
	SIGNAL_HANDLER

	stored_research = new_web

/// Сеть сервера. До LateInitialize фракционная берётся по ID, AUTO выбирается сразу и запоминается: соседи при загрузке карты не зависят от порядка.
/obj/machinery/rnd/server/proc/get_rnd_network()
	if(stored_research)
		return stored_research
	if(network_id)
		return SSresearch.get_rnd_network(network_id, techweb_type)
	if(!early_network && !resolving_network)
		resolving_network = TRUE // два AUTO-сервера рядом иначе спрашивали бы друг друга по кругу
		early_network = SSresearch.get_rnd_network_for(src, network_id, techweb_type)
		resolving_network = FALSE
	return early_network

/// Сеть ближайшего РНД-сервера на любом этаже связки источника (сам источник не в счёт), либо null.
/proc/find_nearest_rnd_techweb(atom/source, max_range = INFINITY)
	var/turf/source_turf = get_turf(source)
	if(!source_turf)
		return null
	var/list/levels = SSmapping.get_connected_levels(source_turf.z)
	var/datum/techweb/nearest
	var/best_dist = INFINITY
	for(var/obj/machinery/rnd/server/S as anything in SSmachines.get_machines_by_type_and_subtypes(/obj/machinery/rnd/server))
		if(S == source || QDELETED(S))
			continue
		var/turf/server_turf = get_turf(S)
		if(!server_turf || !(server_turf.z in levels))
			continue
		var/dist = max(abs(server_turf.x - source_turf.x), abs(server_turf.y - source_turf.y)) + abs(server_turf.z - source_turf.z)
		if(dist > max_range || dist > best_dist)
			continue
		var/datum/techweb/web = S.get_rnd_network()
		if(!web)
			continue
		best_dist = dist
		nearest = web
	return nearest

/// Авто-подключение устройства к сети: ближайший сервер на этажах связки,
/// иначе на станции — глобальная научная сеть (как раньше), вне станции — null (подключается вручную).
/proc/find_rnd_network_for_object(atom/source)
	var/datum/techweb/nearest = find_nearest_rnd_techweb(source)
	if(nearest)
		return nearest
	var/turf/source_turf = get_turf(source)
	if(source_turf && is_station_level(source_turf.z))
		return SSresearch.science_tech
	return null
//BLUEMOON ADD END

/obj/machinery/rnd/server/attackby(obj/item/W, mob/user, params)
	. = ..()
	if(. || !istype(W))
		return
	//BLUEMOON ADD: клик предметом с исследовательской сетью перепривязывает его к сети сервера
	if(istype(W, /obj/item/computermath) || istype(W, /obj/item/strangerock))
		var/datum/techweb/current_web = W.vars["linked_techweb"]
		if(current_web == stored_research)
			to_chat(user, span_notice("[W] уже подключён к [stored_research.organization]."))
		else
			W.vars["linked_techweb"] = stored_research
			to_chat(user, span_notice("Вы подключаете [W] к сети сервера [stored_research.organization]."))
		return TRUE
	return .

/obj/machinery/rnd/server/power_change()
	. = ..()
	if(machine_stat & NOPOWER)
		working = FALSE
	else
		working = TRUE

/obj/machinery/rnd/server/proc/refresh_working()
	if(machine_stat & EMPED)
		working = FALSE
	else
		working = TRUE

/obj/machinery/rnd/server/emp_act(severity)
	. = ..()
	if(. & EMP_PROTECT_SELF)
		return
	set_machine_stat(machine_stat | EMPED)
	addtimer(CALLBACK(src, PROC_REF(unemp)), severity*9)
	refresh_working()

/obj/machinery/rnd/server/emag_act(mob/user)
	. = ..()
	if(obj_flags & EMAGGED || !panel_open)
		return
	log_admin("[key_name(usr)] emagged [src] at [AREACOORD(src)]")
	to_chat(user, "<span class='warning'>You messed with [src] research templates.</span>")
	playsound(src, "sparks", 80, 1)
	income_gen *= -1
	obj_flags |= EMAGGED
	return TRUE

/obj/machinery/rnd/server/proc/unemp()
	set_machine_stat(machine_stat & ~EMPED)
	refresh_working()

/obj/machinery/rnd/server/syndicate
	network_id = RND_NETWORK_SYNDICATE
	techweb_type = /datum/techweb/syndicate_isolated
	heating_power = 0

/obj/machinery/rnd/server/tarkoff
	network_id = RND_NETWORK_TARKON
	techweb_type = /datum/techweb/tarkoff
	heating_power = 0

/obj/machinery/rnd/server/inteq
	network_id = RND_NETWORK_INTEQ
	techweb_type = /datum/techweb/inteq
	heating_power = 0

/obj/machinery/rnd/server/proc/mine()
	. = base_mining_income.Copy()
	//Раньше множитель штрафа зависел от "схемного пола" под сервером, но DM не проверяет тип при
	//присваивании турфа в типизированную переменную - ветка была истинной на любом полу и не
	//работала ни дня. Включать скрытую механику задним числом - отдельное балансное решение.
	var/penalty = max((get_env_temp() - temp_tolerance_high), 0) * temp_penalty_coefficient
	for(var/point_type as anything in .)
		.[point_type] = max(((.[point_type] * income_gen) - penalty) * RESEARCH_SERVER_OUTPUT_MULTIPLIER, 0)

/obj/machinery/rnd/server/proc/get_env_temp()
	var/datum/gas_mixture/environment = loc.return_air()
	return environment.return_temperature()

/obj/machinery/rnd/server/proc/produce_heat()
	if(!(machine_stat & (NOPOWER|BROKEN))) //Blatently stolen from space heater.
		var/turf/L = loc
		if(istype(L))
			var/datum/gas_mixture/env = L.return_air()
			env.adjust_heat((heating_power * heat_gen)*0.8)
			air_update_turf()

/proc/fix_noid_research_servers()
	var/list/no_id_servers = list()
	var/list/server_ids = list()
	for(var/obj/machinery/rnd/server/S in GLOB.machines)
		switch(S.server_id)
			if(-1)
				continue
			if(0)
				no_id_servers += S
			else
				server_ids += S.server_id

	for(var/obj/machinery/rnd/server/S in no_id_servers)
		var/num = 1
		while(!S.server_id)
			if(num in server_ids)
				num++
			else
				S.server_id = num
				server_ids += num
		no_id_servers -= S

/obj/machinery/rnd/server/proc/play_alarm()
	if(!working)
		alarmloop.start()
		addtimer(CALLBACK(src, PROC_REF(play_alarm)), 10 SECONDS)

/datum/looping_sound/server_alarm_small // BLUEMOON ADD Ввиду того что данное будет использоваться только для серверов, располагаю немодульно. Следует модулить, если будут ещё loop'ы от нас
	mid_sounds = 'modular_bluemoon/kovac_shitcode/sound/ambience/enc/alarm_small_09.ogg'
	mid_length = 60
	volume = 5

//////////////////////////

/obj/machinery/computer/rdservercontrol
	name = "R&D Server Controller"
	desc = "Used to manage access to research and manufacturing databases."
	icon_screen = "generic"
	icon_keyboard = "rd_key"
	circuit = /obj/item/circuitboard/computer/rdservercontrol

/obj/machinery/computer/rdservercontrol/ui_interact(mob/user, datum/tgui/ui)
	ui = SStgui.try_update_ui(user, src, ui)
	if(!ui)
		ui = new(user, src, "RDServerControl", name)
		ui.open()

/// Единый предикат доступности сервера: статус карточки и счётчик онлайн-серверов
/// должны использовать одно и то же условие, иначе обесточенный сервер с working = TRUE
/// попадёт в сводку как работающий.
/obj/machinery/computer/rdservercontrol/proc/is_server_online(obj/machinery/rnd/server/server)
	return server.working && !(server.machine_stat & (NOPOWER|BROKEN|EMPED))

/obj/machinery/computer/rdservercontrol/ui_data(mob/user)
	var/list/data = list()
	var/list/server_data = list()
	var/list/networks = list()
	var/list/working_servers_by_network = list()
	var/list/income_by_network = list()
	var/online_servers = 0
	var/total_income = 0
	var/index = 0

	// Считаем работающие серверы по сетям и доход по тем же правилам, что SSresearch.fire().
	for(var/obj/machinery/rnd/server/server in GLOB.machines)
		if(QDELETED(server) || !server.working || !server.stored_research)
			continue
		var/datum/techweb/web = server.stored_research
		working_servers_by_network[web] = (working_servers_by_network[web] || 0) + 1
		if(!SSresearch.multiserver_calculation)
			continue
		var/list/mining_result = server.mine()
		income_by_network[web] = (income_by_network[web] || 0) + (mining_result[TECHWEB_POINT_TYPE_GENERIC] || 0)

	if(SSresearch.multiserver_calculation)
		for(var/datum/techweb/web as anything in income_by_network)
			income_by_network[web] *= SSresearch.calculate_server_coefficient(working_servers_by_network[web])
	else
		for(var/datum/techweb/web as anything in working_servers_by_network)
			income_by_network[web] = SSresearch.single_server_income[TECHWEB_POINT_TYPE_GENERIC] || 0

	for(var/obj/machinery/rnd/server/server in GLOB.machines)
		if(QDELETED(server))
			continue
		index++
		var/turf/server_turf = get_turf(server)
		var/datum/techweb/web = server.stored_research
		var/connected = !!web
		var/is_online = is_server_online(server)
		var/income = 0
		if(connected && is_online)
			// fire() начисляет доход на всю сеть, поэтому на карточку приходится доля сервера.
			income = round((income_by_network[web] || 0) / (working_servers_by_network[web] || 1), 0.1)
		if(is_online)
			online_servers++
		if(connected)
			networks[web] = TRUE
		total_income += income

		var/status = "online"
		if(server.machine_stat & BROKEN)
			status = "broken"
		else if(server.machine_stat & NOPOWER)
			status = "no_power"
		else if(server.machine_stat & EMPED)
			status = "emp"
		else if(!server.working)
			status = "bad_temp"
		else if(server.obj_flags & EMAGGED)
			status = "emagged"

		var/env_temp = server.get_env_temp()
		server_data += list(list(
			"id" = uppertext(server.server_id),
			"path" = "C:\\RND\\SERVER_[index]",
			"network" = connected ? (web.organization || "НЕИЗВЕСТНО") : "НЕ ПОДКЛЮЧЕН",
			"connected" = connected,
			"location" = server_turf ? "([server_turf.x], [server_turf.y], [server_turf.z])" : "НЕИЗВЕСТНО",
			"income" = income,
			"temperature" = round(env_temp - T0C),
			"temp_high" = round(server.temp_tolerance_high - T0C),
			"temp_critical" = round(server.temp_tolerance_high + RESEARCH_SERVER_TEMP_SHUTDOWN_MARGIN - T0C),
			"status" = status,
		))

	data["servers"] = server_data
	data["total_servers"] = length(server_data)
	data["online_servers"] = online_servers
	data["network_count"] = length(networks)
	data["total_income"] = round(total_income, 0.1)
	data["emagged"] = !!(obj_flags & EMAGGED)
	return data

/obj/machinery/computer/rdservercontrol/ui_act(action, list/params, datum/tgui/ui, datum/ui_state/state)
	. = ..()
	if(.)
		return

	switch(action)
		if("refresh")
			return TRUE

/obj/machinery/computer/rdservercontrol/attackby(obj/item/D, mob/user, params)
	. = ..()
	src.updateUsrDialog()

/obj/machinery/computer/rdservercontrol/emag_act(mob/user)
	. = ..()
	if(obj_flags & EMAGGED)
		return
	log_admin("[key_name(usr)] emagged [src] at [AREACOORD(src)]")
	playsound(src, "sparks", 75, 1)
	obj_flags |= EMAGGED
	to_chat(user, "<span class='notice'>You disable the security protocols.</span>")
	return TRUE

#undef RESEARCH_SERVER_OUTPUT_MULTIPLIER
#undef RESEARCH_SERVER_TEMP_SHUTDOWN_MARGIN
