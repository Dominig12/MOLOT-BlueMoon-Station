/// A multitool waits this long for the APC's answer before it says there is none.
#define NETDM_DIAGNOSTICS_TIMEOUT (10 SECONDS)
/// Requests waiting for an answer at once; a further one is told to wait.
#define NETDM_DIAGNOSTICS_PENDING 32
/// APCs watched at once; the Host publishes for at most 64 watched devices.
#define NETDM_DIAGNOSTICS_WATCHED 64
/// Directories watched at once; the Host serves 16.
#define NETDM_DIAGNOSTICS_DIRECTORIES 16

/**
 * network.diagnostics (design 7.6, 14.1): an engineer's multitool asks an APC's network module about itself.
 *
 * An APC offers the service the first time it is asked; a station has hundreds of APCs, and nearly all of
 * them are never inspected. The request is a network command to the APC's own node, and the Host answers
 * on the APC's behalf from the published world: the module's state, its radio access point, the devices
 * plugged into it, and each APC its cables lead to with the reason a cable carries nothing. The module
 * reports its own ports only; what lies beyond a dead neighbour is found by walking there.
 * A module without power answers nothing, like any device without power.
 */
/datum/netdm_diagnostics
	parent_type = /datum/netdm_integration
	/// Idempotency key -> list("apc", "user", "instance", "deadline", "sent").
	var/list/pending = list()
	/// Operation ID -> idempotency key, for the answers.
	var/list/operations = list()
	var/serial = 0
	var/list/counters = list("asked" = 0, "answered" = 0, "no_answer" = 0, "refused" = 0, "events" = 0, "queries" = 0, "pages" = 0, "directory_events" = 0)
	/// Watched instance -> its last published link state: list("state", "wired", "wired_up", "radio", "devices", "neighbors", "at").
	/// It is what reached a watcher over the network, so it may be old; "at" is the world time it arrived.
	var/list/link_states = list()
	/// Queries waiting for their reply, indexed by request key.
	var/list/queries = list()
	/// Operation ID -> query key.
	var/list/query_operations = list()
	/// Logical sessions, indexed by the physical device and its operator.
	var/list/terminal_operators = list()
	var/next_terminal_operator_check = 0
	var/next_entity_spawner_check = 0
	/// A single-use player authorization awaiting a station device. The UI never receives these keys.
	var/list/machine_actions = list()
	/// Watched query instance -> list("services", "digest", "partial", "at"): the last published state of the
	/// directory that APC reaches. A changed digest means a query would answer differently now.
	var/list/directory_states = list()
	/// The last report: list("apc" = weakref, "state", "wired", "wired_up", "radio", "devices", "neighbors" = list(node ID -> state), "lines").
	var/list/last_report

/datum/netdm_diagnostics/setup(datum/netdm_service_lane/lane)
	RegisterSignal(lane, COMSIG_NETDM_ENDPOINT_ATTACHED, PROC_REF(on_endpoint_attached))
	lane.dispatcher.allow("network.link_state", new /datum/netdm_effect_handler/network_link_event)
	lane.dispatcher.allow_result("services", new /datum/netdm_effect_handler/network_query_page, "network.query")
	lane.dispatcher.allow_result("schema", new /datum/netdm_effect_handler/network_query_page, "network.query")
	lane.dispatcher.allow_result("state", new /datum/netdm_effect_handler/network_query_page, "network.query")
	lane.dispatcher.allow_result("run", new /datum/netdm_effect_handler/network_query_page, "network.shell")
	lane.dispatcher.allow_result("run_script", new /datum/netdm_effect_handler/network_query_page, "network.shell")
	lane.dispatcher.allow_result("start", new /datum/netdm_effect_handler/network_query_page, "network.shell")
	lane.dispatcher.allow_result("stop", new /datum/netdm_effect_handler/network_query_page, "network.shell")
	lane.dispatcher.allow_result("migrate", new /datum/netdm_effect_handler/network_query_page, "network.shell")
	// Network-space replies are routed to the original window through their queued query.
	for(var/space_command in list("scan", "knowledge", "enter", "detach", "leave", "presence", "act", "move", "preview_move", "abort_move", "poll_alarm", "alarm_action", "chat_read", "chat_send", "persona", "life", "hack_start", "hack_answer", "hack_keys", "hack_use", "mask"))
		lane.dispatcher.allow_result(space_command, new /datum/netdm_effect_handler/network_query_page, "network.shell")
	lane.dispatcher.allow("query.directory", new /datum/netdm_effect_handler/network_directory_event)

/datum/netdm_diagnostics/proc/on_endpoint_attached(datum/netdm_service_lane/source, datum/node)
	SIGNAL_HANDLER
	endpoint_attached(node)

/// A new Host session: retry reads, but don't replay shell requests that may already have sent commands.
/datum/netdm_diagnostics/reset_session()
	operations.Cut()
	query_operations.Cut()
	for(var/key in pending)
		var/list/request = pending[key]
		request["sent"] = FALSE
	for(var/key in queries.Copy())
		var/list/query = queries[key]
		if(query["sent"] && query["may_act"])
			finish_query(key, list("status" = "no_answer"))
			continue
		query["sent"] = FALSE
		query["operation"] = null

/**
 * The player-facing entry point of the module report. The audit found the only caller was a unit test, so the
 * diagnostic existed but no player could reach it; this verb is that path.
 */
/obj/machinery/power/apc/verb/netdm_diagnostic()
	set name = "Network diagnostic"
	set category = "Object"
	set src in oview(1)
	if(!usr || !SSnetdm_observe?.observing())
		return
	SSnetdm_observe.integration(/datum/netdm_diagnostics)?.inspect(src, usr)

/// Asks the APC's network module. Returns TRUE when the click was taken, also when it only tells why not.
/datum/netdm_diagnostics/proc/inspect(obj/machinery/power/apc/apc, mob/user)
	var/datum/netdm_service_lane/lane = SSnetdm_observe.services
	if(!lane || !SSnetdm_observe.published)
		return FALSE
	var/datum/component/netdm_node/node = apc?.GetComponent(/datum/component/netdm_node)
	if(!lane.node_id(node))
		tell(user, span_warning("Сетевой модуль этого АПЦ не входит в карту сети."))
		return TRUE
	counters["asked"]++
	if(apc.netdm_state() != NETDM_STATE_UP)
		// The module itself is dead: it cannot take the request, whatever the network could carry.
		counters["no_answer"]++
		tell(user, span_warning("Сетевой модуль АПЦ не отвечает: нет питания или неисправен."))
		return TRUE
	if(length(pending) >= NETDM_DIAGNOSTICS_PENDING)
		tell(user, span_warning("Диагностика занята, повторите позже."))
		return TRUE
	var/instance = node.offer("network.diagnostics", "network.link_state", prefix = "netdiag")
	if(!instance)
		return FALSE
	pending["nd-[++serial]"] = list("node" = WEAKREF(node), "user" = user ? WEAKREF(user) : null, "instance" = instance,
		"deadline" = world.time + NETDM_DIAGNOSTICS_TIMEOUT, "sent" = FALSE)
	tell(user, span_notice("Запрос к сетевому модулю АПЦ..."))
	return TRUE

/**
 * State watch: a network node (a netDM device node or an APC) subscribes to an APC's link state. The Host
 * publishes the state from the APC's node when it changes, and the publication travels the network to the
 * watcher: a watcher the network does not reach learns nothing, and a dead APC publishes nothing.
 * Returns the watched instance, or null. The first publication follows within a second.
 */
/datum/netdm_diagnostics/proc/watch(datum/watcher, obj/machinery/power/apc/apc)
	var/datum/netdm_service_lane/lane = SSnetdm_observe.services
	var/datum/component/netdm_node/node = apc?.GetComponent(/datum/component/netdm_node)
	if(!lane?.node_id(node))
		return null
	var/datum/netdm_service_endpoint/endpoint = node.endpoint()
	if(!endpoint)
		return null
	var/instance = "netdiag.[endpoint.id]"
	if(isnull(link_states[instance]) && length(link_states) >= NETDM_DIAGNOSTICS_WATCHED)
		return null
	node.offer("network.diagnostics", "network.link_state", instance = instance)
	if(!lane.want(watcher, "links.[endpoint.id]", instance, "network.link_state", 1, "full"))
		return null
	if(isnull(link_states[instance]))
		link_states[instance] = list()
	return instance

/// A publication of a watched APC reached a watcher.
/datum/netdm_diagnostics/proc/link_event(list/item)
	var/instance = item["instance"]
	var/list/payload = item["payload"]
	if(isnull(link_states[instance]) || !islist(payload))
		return "not_watched"
	var/list/neighbors = list()
	for(var/pair in splittext("[payload["neighbors"]]", ","))
		var/list/parts = splittext(pair, ":")
		if(length(parts) == 2)
			neighbors[parts[1]] = parts[2]
	link_states[instance] = list("state" = payload["state"], "wired" = netdm_number(payload["wired"]),
		"wired_up" = netdm_number(payload["wiredUp"]), "radio" = !!payload["radio"], "devices" = netdm_number(payload["devices"]),
		"neighbors" = neighbors, "at" = world.time)
	counters["events"]++
	return TRUE

/**
 * network.query (design 14.5): a network node asks an APC which services the network offers. The answer
 * is one bounded page of what the asker may discover and that APC reaches now, in instance order; a
 * service that is hidden or cut off is simply absent. on_page receives
 * list("status", "revision", "cursor", "items" = list(list("instance", "type", "hops"))); the status is
 * "complete", "partial" (pass the cursor to continue), "empty", "snapshot_expired" (the directory changed:
 * start over), "invalid_cursor", or "no_answer" when the network returned nothing in time.
 * Returns FALSE when the query cannot even be queued.
 */
/// prefix keeps instances that start with it, max_hops those at most that many hops from the APC, and
/// projection picks the item parts: "full" (instance|type|hops), "instance_type" or "instance". A cursor
/// continues only the query with the same filters.
/datum/netdm_diagnostics/proc/query_services(datum/asker, obj/machinery/power/apc/apc, service_type, datum/callback/on_page, limit = 8, cursor, prefix, max_hops, projection)
	var/list/arguments = list("limit" = clamp(round(limit), 1, 16))
	if(service_type)
		arguments["type"] = service_type
	if(cursor)
		arguments["cursor"] = cursor
	if(istext(prefix) && length(prefix))
		arguments["prefix"] = prefix
	if(isnum(max_hops))
		arguments["maxHops"] = clamp(round(max_hops), 0, 64)
	if(projection in list("full", "instance", "instance_type"))
		arguments["projection"] = projection
	return queue_query(asker, apc, "services", arguments, on_page)

/// Reads the registered message contract of one service the APC can reach.
/datum/netdm_diagnostics/proc/query_schema(datum/asker, obj/machinery/power/apc/apc, service_instance, datum/callback/on_answer)
	return queue_query(asker, apc, "schema", list("instance" = service_instance), on_answer)

/// Reads publication metadata under the service's subscription policy.
/datum/netdm_diagnostics/proc/query_state(datum/asker, obj/machinery/power/apc/apc, service_instance, datum/callback/on_answer)
	return queue_query(asker, apc, "state", list("instance" = service_instance), on_answer)

/datum/netdm_diagnostics/proc/queue_query(datum/asker, obj/machinery/power/apc/apc, command, list/arguments, datum/callback/on_answer)
	var/datum/netdm_service_lane/lane = SSnetdm_observe.services
	var/datum/component/netdm_node/node = apc?.GetComponent(/datum/component/netdm_node)
	if(!lane?.node_id(node) || QDELETED(asker) || !on_answer || length(queries) >= NETDM_DIAGNOSTICS_PENDING)
		return FALSE
	var/instance = node.offer("network.query", "query.directory", prefix = "netquery")
	if(!instance)
		return FALSE
	counters["queries"]++
	queries["nq-[++serial]"] = list("asker" = WEAKREF(asker), "provider" = WEAKREF(node), "instance" = instance, "command" = command,
		"arguments" = arguments, "callback" = on_answer, "deadline" = world.time + NETDM_DIAGNOSTICS_TIMEOUT, "sent" = FALSE)
	return TRUE

/**
 * WatchQuery: a network node subscribes to the directory an APC reaches. A publication says only that the
 * set of reachable services changed (their count and a digest); the watcher then asks query_services again.
 * Returns the watched instance, or null. The Host serves 16 watched directories at once.
 */
/datum/netdm_diagnostics/proc/watch_services(datum/watcher, obj/machinery/power/apc/apc)
	var/datum/netdm_service_lane/lane = SSnetdm_observe.services
	var/datum/component/netdm_node/node = apc?.GetComponent(/datum/component/netdm_node)
	if(!lane?.node_id(node))
		return null
	var/datum/netdm_service_endpoint/endpoint = node.endpoint()
	if(!endpoint)
		return null
	var/instance = "netquery.[endpoint.id]"
	if(isnull(directory_states[instance]) && length(directory_states) >= NETDM_DIAGNOSTICS_DIRECTORIES)
		return null
	node.offer("network.query", "query.directory", instance = instance)
	if(!lane.want(watcher, "directory.[endpoint.id]", instance, "query.directory", 1, "full"))
		return null
	if(isnull(directory_states[instance]))
		directory_states[instance] = list()
	return instance

/// A publication of a watched directory reached a watcher.
/datum/netdm_diagnostics/proc/directory_event(list/item)
	var/instance = item["instance"]
	var/list/payload = item["payload"]
	if(isnull(directory_states[instance]) || !islist(payload))
		return "not_watched"
	directory_states[instance] = list("services" = netdm_number(payload["services"]), "digest" = payload["digest"],
		"partial" = !!payload["partial"], "at" = world.time)
	counters["directory_events"]++
	return TRUE

/datum/netdm_diagnostics/proc/pump_queries(datum/netdm_service_lane/lane)
	for(var/key in queries.Copy())
		var/list/query = queries[key]
		var/datum/weakref/asker_ref = query["asker"]
		var/datum/weakref/provider_ref = query["provider"]
		var/datum/asker = asker_ref.resolve()
		var/datum/provider = provider_ref.resolve()
		if(QDELETED(asker) || QDELETED(provider) || world.time > query["deadline"])
			finish_query(key, list("status" = "no_answer", "items" = list()))
			continue
		if(query["sent"])
			continue
		var/datum/callback/can_send = query["can_send"]
		if(can_send && !can_send.Invoke())
			finish_query(key, list("status" = "refused", "reason" = "Устройство недоступно."))
			continue
		if(!lane?.ready(provider, query["instance"]))
			continue
		if(lane.request(asker, query["instance"], query["command"], key, query["arguments"], CALLBACK(src, PROC_REF(query_accepted), key), command_access = query["command_access"]))
			query["sent"] = TRUE

/datum/netdm_diagnostics/proc/query_accepted(key, list/entry, list/reply)
	var/list/query = queries[key]
	if(!query)
		return
	var/list/result = reply["result"]
	var/list/value = islist(result) ? result["value"] : null
	if(reply["ok"] && islist(value) && !isnull(value["operationId"]))
		var/operation = "[value["operationId"]]"
		query["operation"] = operation
		query_operations[operation] = key
		return
	finish_query(key, list("status" = "refused", "reason" = reply["error"], "items" = list()))

/// The reply came back to the asker over the network.
/datum/netdm_diagnostics/proc/query_answered(list/item)
	var/key = query_operations["[item["operationId"]]"]
	var/list/query = queries[key]
	var/list/payload = item["payload"]
	if(!query || query["command"] != item["command"] || query["instance"] != item["instance"])
		return TRUE
	if(item["outcome"] == "rejected_by_world" || !islist(payload))
		finish_query(key, list("status" = "refused", "reason" = item["reason"] || "invalid_result", "items" = list()))
		return TRUE
	if(query["command"] != "services")
		finish_query(key, payload)
		return TRUE
	var/list/items = list()
	for(var/row in splittext("[payload["items"]]", ","))
		// A projection leaves out the trailing parts: an absent part stays null.
		var/list/parts = splittext(row, "|")
		if(length(parts) >= 1 && length(parts) <= 3 && length(parts[1]))
			items += list(list("instance" = parts[1], "type" = length(parts) >= 2 ? parts[2] : null, "hops" = length(parts) == 3 ? text2num(parts[3]) : null))
	counters["pages"]++
	finish_query(key, list("status" = payload["status"], "revision" = netdm_number(payload["revision"]), "cursor" = payload["cursor"], "items" = items))
	return TRUE

/datum/netdm_diagnostics/proc/finish_query(key, list/page)
	var/list/query = queries[key]
	if(query?["operation"])
		query_operations -= query["operation"]
	queries -= key
	var/datum/callback/on_page = query?["callback"]
	on_page?.Invoke(page)

/// Sends the requests whose APC is attached, and gives up on those that waited too long.
/datum/netdm_diagnostics/tick()
	var/datum/netdm_service_lane/lane = SSnetdm_observe.services
	check_terminal_operators()
	update_entity_spawner()
	if(length(queries))
		pump_queries(lane)
	if(!length(pending))
		return
	for(var/key in pending.Copy())
		var/list/request = pending[key]
		var/datum/weakref/node_ref = request["node"]
		var/datum/component/netdm_node/node = node_ref.resolve()
		if(QDELETED(node) || world.time > request["deadline"])
			finish(key, span_warning("Сетевой модуль АПЦ не отвечает: нет питания, неисправен или нет связи."))
			counters["no_answer"]++
			continue
		if(request["sent"] || !lane?.ready(node, request["instance"]))
			continue
		if(node.request_service(request["instance"], "link_state", key, list("reason" = "inspect"), CALLBACK(src, PROC_REF(accepted), key)))
			request["sent"] = TRUE

/datum/netdm_diagnostics/proc/accepted(key, list/entry, list/reply)
	if(!pending[key])
		return
	var/list/result = reply["result"]
	var/list/value = islist(result) ? result["value"] : null
	if(reply["ok"] && islist(value) && !isnull(value["operationId"]))
		operations["[value["operationId"]]"] = key
		return
	counters["refused"]++
	finish(key, span_warning("Сетевой модуль АПЦ отклонил запрос ([reply["error"] || "нет ответа"])."))

/// The APC's answer came back to it: the report goes to whoever asked.
/datum/netdm_diagnostics/proc/answered(obj/machinery/power/apc/apc, list/item)
	var/key = operations["[item["operationId"]]"]
	operations -= "[item["operationId"]]"
	var/list/payload = item["payload"]
	if(!key || !pending[key] || !islist(payload))
		return TRUE
	var/list/neighbors = list()
	var/list/lines = list("Сетевой модуль АПЦ «[get_area_name(apc, TRUE)]»: [state_name(payload["state"])]. \
		Кабелей к соседним АПЦ: [netdm_number(payload["wired"])], на связи: [netdm_number(payload["wiredUp"])]. \
		Радиоточка: [payload["radio"] ? "работает" : "нет"]. Подключено устройств: [netdm_number(payload["devices"])].")
	for(var/pair in splittext("[payload["neighbors"]]", ","))
		var/list/parts = splittext(pair, ":")
		if(length(parts) != 2)
			continue
		neighbors[parts[1]] = parts[2]
		var/obj/machinery/power/apc/neighbor = SSnetdm_observe.apc_by_node_id(parts[1])
		lines += "— [neighbor ? "«[get_area_name(neighbor, TRUE)]»" : "узел [parts[1]]"]: [state_name(parts[2])]"
	if(payload["more"])
		lines += "— ...и другие соседи, не вошедшие в отчёт."
	last_report = list("apc" = WEAKREF(apc), "state" = payload["state"], "wired" = netdm_number(payload["wired"]),
		"wired_up" = netdm_number(payload["wiredUp"]), "radio" = !!payload["radio"], "devices" = netdm_number(payload["devices"]),
		"neighbors" = neighbors, "lines" = lines)
	counters["answered"]++
	finish(key, span_notice(jointext(lines, "<br>")))
	return TRUE

/datum/netdm_diagnostics/proc/state_name(state)
	switch(state)
		if("active", "up")
			return "на связи"
		if("unpowered")
			return "нет питания"
		if("broken")
			return "неисправен"
	return "нет связи"

/datum/netdm_diagnostics/proc/finish(key, text)
	var/list/request = pending[key]
	pending -= key
	var/datum/weakref/user_ref = request?["user"]
	if(text)
		tell(user_ref?.resolve(), text)

/datum/netdm_diagnostics/proc/tell(mob/user, text)
	if(user)
		to_chat(user, text)

/datum/netdm_diagnostics/state()
	return "diagnostics asked=[counters["asked"]] answered=[counters["answered"]] no_answer=[counters["no_answer"]] \
		refused=[counters["refused"]] pending=[length(pending)] watched=[length(link_states)] events=[counters["events"]] \
		queries=[counters["queries"]] pages=[counters["pages"]] directories=[length(directory_states)]/[counters["directory_events"]]"

/obj/machinery/power/apc/proc/netdm_receive_link_state(list/item)
	var/datum/netdm_diagnostics/diagnostics = SSnetdm_observe.integration(/datum/netdm_diagnostics)
	return diagnostics.answered(src, item)

/datum/netdm_effect_handler/network_directory_event/apply(datum/target, list/item)
	return SSnetdm_observe.integration(/datum/netdm_diagnostics) ? SSnetdm_observe.integration(/datum/netdm_diagnostics).directory_event(item) : "no_diagnostics"

/datum/netdm_effect_handler/network_query_page/apply(datum/target, list/item)
	return SSnetdm_observe.integration(/datum/netdm_diagnostics) ? SSnetdm_observe.integration(/datum/netdm_diagnostics).query_answered(item) : "no_diagnostics"

/datum/netdm_effect_handler/network_link_event/apply(datum/target, list/item)
	return SSnetdm_observe.integration(/datum/netdm_diagnostics) ? SSnetdm_observe.integration(/datum/netdm_diagnostics).link_event(item) : "no_diagnostics"

#undef NETDM_DIAGNOSTICS_WATCHED
#undef NETDM_DIAGNOSTICS_DIRECTORIES
#undef NETDM_DIAGNOSTICS_TIMEOUT
#undef NETDM_DIAGNOSTICS_PENDING
