/**
 * NETRUN client window.
 *
 * One bounded projection per refresh and one action per interaction: the window never receives a host the
 * observer may not see, because the filtering happens in the Host before the payload is sent (UI-003). The
 * refresh is driven by the client itself, so a closed window costs nothing on the server.
 *
 * Until the device adapter maps a physical terminal to a NETRUN execution host, the window is a read-only
 * observer console opened from the debug tab. Attempting an action answers with a clear reason instead of
 * pretending that something happened.
 */
#define NETRUN_CLIENT_REFRESH (2 SECONDS)
#define NETRUN_CLIENT_HOSTS 64
#define NETRUN_CLIENT_ACTIONS 64
#define NETRUN_CLIENT_OPERATIONS 12

/datum/netrun_client
	/// Who is looking. The principal is derived from this, never chosen by the client.
	var/mob/owner
	/// The observer identity the Host knows this window by.
	var/principal
	/// Last projection accepted from the Host; null until the first answer.
	var/list/panel
	/// Last failure, shown instead of the map.
	var/error
	/// Last action answer, shown above the map.
	var/notice
	/// When the next request may be sent; keeps one refresh per window per interval.
	var/next_poll = 0
	/// Service instance of the device this window was opened from, when there is one.
	var/device_instance
	/// The physical device the window was opened from; null for the admin debug console.
	var/datum/weakref/device_ref
	/// The client that opened the window: a reconnect or a logout closes it instead of leaving it behind.
	var/client/owner_client
	/// Network identity the actions travel as; null until the device is on the network.
	var/endpoint_id
	var/endpoint_generation = 0
	var/operator_session = 0
	/// D-033: monotonic intent number shared by manual actions and presets of this operator session.
	var/intent_counter = 0
	var/operator_stream
	var/operator_entered = FALSE
	/// Enter and leave keep the workspace claimed until the Host confirms the transition.
	var/operator_transition
	var/operator_mode = FALSE
	var/static/list/operator_actions = list("net.scan", "net.inspect", "net.purge", "net.disrupt", "net.drain", "net.shield",
		"net.cloak", "net.reveal", "security.breach.stealth", "security.breach.normal", "security.breach.forced",
		"device.door.open", "device.door.close", "device.pump.enable", "device.pump.disable")
	var/datum/weakref/terminal_ref
	var/datum/weakref/node_ref

/datum/netrun_client/New(mob/user)
	owner = user
	owner_client = user?.client
	principal = netrun_principal_of(user)

/datum/netrun_client/Destroy()
	if(operator_mode && operator_session && SSnetdm_observe?.netrun?.unbind_operator(src))
		SSnetdm_observe.services?.control("netrun_presence", list("action" = "leave", "principal" = principal,
			"endpoint" = endpoint_id, "generation" = endpoint_generation, "session" = operator_session), null)
	owner = null
	owner_client = null
	device_ref = null
	panel = null
	return ..()

/// Stable observer name for one player: the ckey, or "observer" for anything without one.
/proc/netrun_principal_of(mob/user)
	var/name = user?.ckey
	if(!name)
		return "observer"
	return copytext(name, 1, 64)

/// The device atom is the UI host: the stock hands/device checks then work on the object the player uses.
/datum/netrun_client/ui_host(mob/user)
	return device_ref?.resolve() || src

/datum/netrun_client/ui_state(mob/user)
	// A window opened from a device belongs to the operator holding that device; the debug console is an
	// admin tool and keeps the admin state.
	return device_ref ? GLOB.hands_state : GLOB.admin_state

/datum/netrun_client/ui_status(mob/user, datum/ui_state/state)
	if(device_ref)
		return can_use_device(user) ? UI_INTERACTIVE : UI_CLOSE
	return ..()

/// TRUE while the operator who opened this window is still able to use the device in its hands.
/datum/netrun_client/proc/can_use_device(mob/user)
	if(QDELETED(src) || !istype(user, /mob/living) || user != owner)
		return FALSE
	var/mob/living/living = user
	if(!owner_client || living.client != owner_client)
		return FALSE
	if(living.stat || living.incapacitated() || !(living.mobility_flags & MOBILITY_UI))
		return FALSE
	var/atom/device = device_ref?.resolve()
	return device && !QDELETED(device) && living.is_holding(device)

/datum/netrun_client/ui_interact(mob/user, datum/tgui/ui)
	ui = SStgui.try_update_ui(user, src, ui)
	if(!ui)
		ui = new(user, src, "NetrunView")
		ui.set_autoupdate(TRUE)
		ui.open()
	request_panel()

/datum/netrun_client/ui_close(mob/user)
	qdel(src)

/datum/netrun_client/ui_data(mob/user)
	// The entry state comes from the local endpoint. A projection is useful only after joining NETRUN.
	if((!operator_mode || operator_entered) && world.time >= next_poll)
		request_panel()
	return list(
		"panel" = panel,
		"error" = error,
		"notice" = notice,
		"entryHost" = operator_mode ? netrun_execution_host()?["id"] : null,
		"operatorActions" = operator_mode ? operator_actions : null,
		"ready" = operator_mode ? !!operator_endpoint() && !operator_transition : null,
	)

/datum/netrun_client/ui_act(action, list/params, datum/tgui/ui, datum/ui_state/state)
	. = ..()
	if(.)
		return
	switch(action)
		if("refresh")
			next_poll = 0
			notice = null
			return TRUE
		if("execute")
			return execute(params)
		if("import")
			return import_program(params)
		if("travel")
			return travel(params)
		if("life")
			return life(params)
		if("agents")
			return agents(params)

/**
 * Runs one action from this window. It travels as the operator's own network identity, so the Host
 * authorizes the same subject that the window shows, and the outcome is reported as a notice.
 */
/datum/netrun_client/proc/execute(list/params)
	var/action_id = params["action"]
	var/target = text2num(params["target"])
	if(operator_mode)
		if(!(action_id in operator_actions))
			return TRUE
		if(action_id != "net.scan" && !target)
			return TRUE
		var/list/operator_payload = operator_request()
		if(!operator_payload)
			return TRUE
		operator_payload["operator"] = TRUE
		operator_payload["action"] = action_id
		operator_payload["target"] = target
		if(action_id == "device.door.open" || action_id == "device.door.close")
			operator_payload["doorAccess"] = SSnetdm_observe.netrun.can_control_door(target, operator_user())
		else if(findtext(action_id, "device.") == 1)
			operator_payload["commandAccess"] = netdm_capture_command_access(operator_user())
		operator_payload["intent"] = ++intent_counter
		return send_operator("netrun_execute", operator_payload, CALLBACK(src, PROC_REF(on_action), operator_session))
	if(!istext(action_id) || !target)
		return TRUE
	var/datum/controller/subsystem/netdm_observe/network = SSnetdm_observe
	if(!network?.services)
		notice = "Сеть недоступна."
		return TRUE
	var/list/execution = netrun_execution_host()
	if(!execution)
		notice = "Действия недоступны: терминал не привязан к цифровому хосту."
		return TRUE
	var/list/payload = list(
		"principal" = principal,
		"action" = action_id,
		"execution" = execution["id"],
		"target" = target,
		"key" = "ui-[world.time]-[rand(1, 1000000)]",
	)
	if(endpoint_id)
		payload["endpoint"] = endpoint_id
		payload["generation"] = endpoint_generation
	if(!network.services.control("netrun_execute", payload, CALLBACK(src, PROC_REF(on_action), 0)))
		notice = "Канал занят, повторю позже."
		return TRUE
	return TRUE

/**
 * Presence and travel: enter where this device's host stands, move to another host over a route the transport
 * plans, or abort a move that has not landed. The answer carries where the presence stands and when it arrives.
 */
/**
 * Digital life from the window: make a backup on the selected host, move the core there, or restore it from a
 * backup. The Host decides everything; the window only names the intent and shows the answer.
 */
/**
 * Viruses and ICE from the window: plant a strain on the selected host, or take one of our own back. The window
 * only asks; whether the host can pay for the strain is the Host's answer, not a promise of ours.
 */
/datum/netrun_client/proc/agents(list/params)
	var/verb = params["action"]
	var/target = text2num(params["target"])
	if(!istext(verb))
		return TRUE
	if(!SSnetdm_observe?.services)
		notice = "Сеть недоступна."
		return TRUE
	var/list/payload = list("action" = verb, "principal" = principal)
	switch(verb)
		if("deploy")
			if(!target)
				notice = "Выберите хост."
				return TRUE
			payload["host"] = target
			payload["kind"] = params["kind"] || "virus"
			payload["strain"] = params["strain"] || (payload["kind"] == "ice" ? "window.ice" : "window.virus")
			payload["computeCu"] = 2
			payload["intervalMs"] = payload["kind"] == "ice" ? 60000 : 10000
			payload["generations"] = payload["kind"] == "ice" ? 0 : 3
			payload["copies"] = 1
			payload["budget"] = payload["kind"] == "ice" ? 0 : 3
		if("clean")
			var/agent = text2num(params["agent"])
			if(!agent)
				return TRUE
			payload["agent"] = agent
		if("purge")
			if(!target)
				notice = "Выберите хост."
				return TRUE
			payload["host"] = target
		else
			return TRUE
	if(!SSnetdm_observe.services.control("netrun_agent", payload, CALLBACK(src, PROC_REF(on_agents))))
		notice = "Канал занят, повторю позже."
		return TRUE
	return TRUE

/datum/netrun_client/proc/on_agents(list/reply)
	if(QDELETED(src) || !islist(reply))
		return
	var/list/result = reply["result"]
	if(!reply["ok"] || !islist(result))
		notice = "Сеть отказала: [reply["error"] || "нет ответа"]"
		next_poll = 0
		SStgui.update_uis(src)
		return
	switch(result["status"])
		if("ok")
			if(!isnull(result["removed"]))
				notice = "Снято агентов: [result["removed"]]."
			else if(!isnull(result["strain"]))
				notice = "Штамм [result["strain"]] размещён на хосте [result["host"]]."
			else
				notice = "Готово."
		if("insufficient_resources")
			notice = "Хост не может оплатить штамм."
		if("limit_exceeded")
			notice = "Предел штаммов исчерпан."
		if("host_unavailable")
			notice = "Этот хост недоступен."
		else
			notice = "Отказ: [result["status"]]"
	next_poll = 0
	SStgui.update_uis(src)

/datum/netrun_client/proc/life(list/params)
	var/verb = params["action"]
	var/target = text2num(params["target"])
	if(!istext(verb))
		return TRUE
	if(!SSnetdm_observe?.services)
		notice = "Сеть недоступна."
		return TRUE
	var/presence = panel?["presence"]
	var/identity = text2num(presence?["identity"])
	var/core = panel?["lives"]?[1]
	var/list/payload = list("action" = verb)
	if(verb == "create")
		payload["principal"] = principal
		payload["host"] = target
	else if(identity)
		payload["identity"] = identity
	else if(core)
		payload["identity"] = core["identity"]
	else
		notice = "Нет цифрового ядра: сначала создайте его на выбранном хосте."
		return TRUE
	if(verb != "create")
		if(!target)
			notice = "Выберите хост."
			return TRUE
		payload["host"] = target
		if(verb == "migrate")
			payload["destination"] = target
	if(!SSnetdm_observe.services.control("netrun_life", payload, CALLBACK(src, PROC_REF(on_life))))
		notice = "Канал занят, повторю позже."
		return TRUE
	return TRUE

/datum/netrun_client/proc/on_life(list/reply)
	if(QDELETED(src) || !islist(reply))
		return
	var/list/result = reply["result"]
	if(!reply["ok"] || !islist(result))
		notice = "Сеть отказала: [reply["error"] || "нет ответа"]"
		SStgui.update_uis(src)
		return
	switch(result["status"])
		if("ok")
			notice = "Ядро: [result["state"]], целостность [result["integrity"]], поколение [result["control"]]."
		if("insufficient_resources")
			notice = "Не хватает ресурсов на этом хосте."
		if("unknown_identity")
			notice = "Ядро не найдено."
		else
			notice = "Отказ: [result["status"]]"
	next_poll = 0
	SStgui.update_uis(src)

/datum/netrun_client/proc/travel(list/params)
	var/verb = params["mode"]
	var/destination = text2num(params["target"])
	if(!(verb in list("enter", "move", "abort", "leave")) || (verb == "move" && !destination))
		return TRUE
	if(operator_mode)
		var/list/operator_payload = operator_request(verb == "enter")
		if(!operator_payload)
			return TRUE
		operator_payload["action"] = verb
		if(verb == "enter")
			var/list/entry = netrun_execution_host()
			if(!entry || !SSnetdm_observe.netrun.bind_operator(src))
				notice = "Вход недоступен с этого терминала."
				return TRUE
			operator_payload["host"] = entry["id"]
			operator_payload["session"] = operator_session
		else if(verb == "move")
			operator_payload["destination"] = destination
		if(verb == "enter" || verb == "leave")
			operator_transition = verb
		if(!SSnetdm_observe.services.control("netrun_presence", operator_payload, CALLBACK(src, PROC_REF(on_operator_presence), operator_session, verb)))
			operator_transition = null
			if(verb == "enter" && !operator_entered)
				clear_operator_session()
			notice = "Канал занят. Повторите позже."
		return TRUE
	if(!SSnetdm_observe?.services)
		notice = "Сеть недоступна."
		return TRUE
	var/list/presence = panel?["presence"]
	var/identity = text2num(presence?["identity"])
	if(verb != "enter" && !identity)
		notice = "Нет присутствия: сначала войдите на свой терминал."
		return TRUE
	var/list/payload = list("action" = verb)
	if(identity)
		payload["identity"] = identity
	if(verb == "enter")
		var/list/execution = netrun_execution_host()
		if(!execution)
			notice = "Вход невозможен: терминал не привязан к цифровому хосту."
			return TRUE
		var/presence_core = panel?["lives"]?[1]
		if(text2num(presence_core?["identity"]))
			payload["identity"] = text2num(presence_core?["identity"])
		payload["host"] = execution["id"]
	else
		payload["destination"] = destination
	if(!SSnetdm_observe.services.control("netrun_presence", payload, CALLBACK(src, PROC_REF(on_presence))))
		notice = "Канал занят, повторю позже."
		return TRUE
	return TRUE

/datum/netrun_client/proc/on_operator_presence(sequence, verb, list/reply)
	if(QDELETED(src) || sequence != operator_session)
		return
	if(verb == operator_transition)
		operator_transition = null
	var/accepted = reply?["ok"]
	if(reply?["result"]?["reason"] == "stale_operator_session" || (verb == "leave" && accepted) || (verb == "enter" && !accepted && !operator_entered))
		clear_operator_session()
	else if(verb == "enter" && accepted)
		operator_entered = TRUE
	on_presence(reply)

/datum/netrun_client/proc/on_presence(list/reply)
	if(QDELETED(src) || !islist(reply))
		return
	var/list/result = reply["result"]
	if(!islist(result))
		notice = "Сеть отказала: [reply["error"] || "нет ответа"]"
		SStgui.update_uis(src)
		return
	switch(result["status"])
		if("ok")
			switch(result["state"])
				if("traveling")
					notice = "В пути: [result["hops"]] переходов."
				if("absent")
					notice = "Сессия завершена."
				else
					notice = "Присутствие активно."
		if("already_there")
			notice = "Вы уже здесь."
		if("no_transport")
			notice = "Маршрутов нет: сеть не знает дороги."
		if("no_route")
			notice = "Маршрут недоступен."
		if("busy")
			notice = result["reason"] == "other_device" ? "Сессия уже открыта на другом устройстве." : "Вы уже в пути."
		if("host_unavailable")
			notice = "Этот хост не принимает присутствие."
		else
			notice = "Отказ: [result["status"]]"
	next_poll = 0
	SStgui.update_uis(src)

/datum/netrun_client/proc/on_action(sequence, list/reply)
	if(QDELETED(src) || sequence != operator_session || !islist(reply))
		return
	var/list/result = reply["result"]
	if(!reply["ok"] || !islist(result))
		notice = "Сеть отказала: [reply["error"] || "нет ответа"]"
		return
	switch(result["status"])
		if("accepted")
			notice = "Команда принята. Ждём результат устройства."
		if("committed", "ok")
			// The Host's outcome, not our own optimism: a committed action reports what the world answered
			// when it provides a result (status alone is the fallback). See status.md §24.
			notice = "Итог: [result["result"] || result["status"]]"
		if("forbidden")
			notice = "У этого оператора нет доступа к устройству."
		if("unknown_outcome")
			notice = "Исход действия не подтверждён."
		else
			notice = "Сеть отказала: [result["reason"] || result["status"]]"
	next_poll = 0
	SStgui.update_uis(src)

/**
 * Imports program text and starts it as this operator on this device. The text carries no rights: the Host
 * compiles it, starts it as the operator's principal and checks every action it invokes.
 */
/datum/netrun_client/proc/import_program(list/params)
	var/source = params["source"]
	if(!istext(source) || !length(source))
		notice = "Текст программы пуст."
		return TRUE
	if(length(source) > 8192)
		notice = "Программа слишком длинная."
		return TRUE
	var/datum/controller/subsystem/netdm_observe/network = SSnetdm_observe
	if(!network?.services)
		notice = "Сеть недоступна."
		return TRUE
	var/list/execution = netrun_execution_host()
	if(!execution)
		notice = "Действия недоступны: терминал не привязан к цифровому хосту."
		return TRUE
	var/list/payload = list(
		"principal" = principal,
		"source" = source,
		"execution" = execution["id"],
		// The player pressed the button: the import and the deployment are one deliberate act here.
		"confirm" = TRUE,
	)
	if(endpoint_id)
		payload["endpoint"] = endpoint_id
		payload["generation"] = endpoint_generation
	if(!network.services.control("netrun_program", payload, CALLBACK(src, PROC_REF(on_program), 0)))
		notice = "Канал занят, повторю позже."
		return TRUE
	return TRUE

/datum/netrun_client/proc/on_program(sequence, list/reply)
	if(QDELETED(src) || sequence != operator_session || !islist(reply))
		return
	var/list/result = reply["result"]
	if(!reply["ok"] || !islist(result))
		notice = "Программа отклонена: [reply["error"] || "нет ответа"]"
		return
	if(result["status"] == "duplicate")
		notice = "Запуск уже принят. Процесс [result["process"]]."
	else
		notice = "Программа запущена: [result["name"] || result["status"]]"
	next_poll = 0
	SStgui.update_uis(src)

/// The entry and compute host stays on the device while the operator's presence moves.
/datum/netrun_client/proc/netrun_execution_host()
	var/datum/netrun_adapter/adapter = SSnetdm_observe?.netrun
	if(!adapter)
		return null
	if(operator_mode)
		var/datum/netdm_terminal/terminal = terminal_ref?.resolve()
		var/datum/node = node_ref?.resolve()
		device_instance = adapter.instance_for_node(node) || adapter.instance_for_node(terminal?.shell_provider())
		if(!device_instance)
			return null
	return adapter.host_of(device_instance)

/// Binds the window to the device it was opened from and to the operator's network identity.
/datum/netrun_client/proc/bind_device(datum/netdm_service_lane/lane, atom/device, datum/node, instance, datum/netdm_terminal/terminal)
	if(device)
		device_ref = WEAKREF(device)
	device_instance = instance
	if(terminal)
		operator_mode = TRUE
		terminal_ref = WEAKREF(terminal)
	if(node)
		node_ref = WEAKREF(node)
	var/datum/netdm_service_endpoint/endpoint = lane?.endpoint_for(node)
	if(endpoint)
		endpoint_id = endpoint.id
		endpoint_generation = endpoint.generation
	return endpoint

/// The terminal validates this operator as long as it is powered, reachable and usable by the same client.
/datum/netrun_client/proc/operator_user(check_access = TRUE)
	var/mob/living/user = owner
	var/datum/netdm_terminal/terminal = terminal_ref?.resolve()
	if(!istype(user) || !user.client || user.client != owner_client || !terminal?.can_submit(check_access))
		return null
	if(check_access && terminal.ui_status(user, terminal.ui_state(user)) != UI_INTERACTIVE)
		return null
	var/obj/machinery/power/apc/apc = device_ref?.resolve()
	if(istype(apc) && apc.netdm_state() != NETDM_STATE_UP)
		return null
	return user

/datum/netrun_client/proc/operator_endpoint()
	var/datum/node = node_ref?.resolve()
	var/datum/netdm_service_endpoint/endpoint = SSnetdm_observe?.services?.by_node[node]
	return endpoint?.attached_node ? endpoint : null

/datum/netrun_client/proc/clear_operator_session()
	SSnetdm_observe?.netrun?.unbind_operator(src)
	operator_session = 0
	intent_counter = 0
	operator_entered = FALSE
	operator_transition = null
	operator_stream = null
	panel = null
	error = null
	next_poll = 0

/datum/netrun_client/proc/sync_operator_endpoint()
	var/datum/netdm_service_endpoint/endpoint = operator_endpoint()
	var/stream = SSnetdm_observe?.bridge?.stream_id
	var/same_endpoint = endpoint && endpoint_id == endpoint.id && endpoint_generation == endpoint.generation
	if(operator_session && (operator_stream != stream || !same_endpoint))
		clear_operator_session()
		notice = "Подключение изменилось. Войдите в NETRUN снова."
	return endpoint

/datum/netrun_client/proc/blocks_shell_presence()
	if(operator_session)
		sync_operator_endpoint()
	return !!operator_session

/datum/netrun_client/proc/operator_request(entering = FALSE)
	if(!operator_user())
		notice = "Терминал больше недоступен."
		return null
	var/datum/netdm_service_endpoint/endpoint = sync_operator_endpoint()
	if(!endpoint)
		notice = "Терминал ещё подключается к сети."
		return null
	if(operator_transition)
		notice = "Дождитесь ответа сети."
		return null
	if(!entering && !operator_session)
		notice = "Сначала войдите в NETRUN."
		return null
	endpoint_id = endpoint.id
	endpoint_generation = endpoint.generation
	operator_stream = SSnetdm_observe?.bridge?.stream_id
	return list("principal" = principal, "endpoint" = endpoint_id, "generation" = endpoint_generation,
		"session" = operator_session)

/datum/netrun_client/proc/send_operator(operation, list/payload, datum/callback/callback)
	if(!SSnetdm_observe?.services?.control(operation, payload, callback))
		notice = "Канал занят. Повторите позже."
	return TRUE

/datum/netrun_client/proc/send_service_command(host, line, datum/callback/on_reply)
	if(!operator_mode || !operator_entered)
		return FALSE
	var/list/payload = operator_request()
	if(!payload)
		return FALSE
	var/command_access = netdm_capture_command_access(operator_user())
	if(isnull(command_access))
		return FALSE
	payload["host"] = host
	payload["line"] = line
	payload["commandAccess"] = command_access
	payload["intent"] = ++intent_counter
	return SSnetdm_observe?.services?.control("netrun_service", payload, on_reply)

/datum/netrun_client/proc/start_preset(list/params)
	var/preset = params["action"]
	var/target = text2num(params["target"])
	if(!operator_mode || !(preset in list("open", "close")) || !target)
		return TRUE
	var/list/payload = operator_request()
	if(!payload)
		return TRUE
	payload["preset"] = preset
	payload["target"] = target
	payload["doorAccess"] = SSnetdm_observe.netrun.can_control_door(target, operator_user())
	payload["intent"] = ++intent_counter
	return send_operator("netrun_program", payload, CALLBACK(src, PROC_REF(on_program), operator_session))

/// Asks the Host for one projection. FALSE when the network cannot take the request right now.
/datum/netrun_client/proc/request_panel()
	var/datum/controller/subsystem/netdm_observe/network = SSnetdm_observe
	var/datum/netdm_service_endpoint/endpoint = operator_mode ? sync_operator_endpoint() : null
	next_poll = world.time + NETRUN_CLIENT_REFRESH
	if(!network)
		error = "Сеть ещё не инициализирована."
		return FALSE
	if(!network.services)
		error = "Сетевой канал не готов."
		return FALSE
	var/list/payload = list(
		"principal" = principal,
		"hosts" = NETRUN_CLIENT_HOSTS,
		"actions" = NETRUN_CLIENT_ACTIONS,
		"operations" = NETRUN_CLIENT_OPERATIONS,
	)
	if(operator_mode)
		payload["operator"] = TRUE
		payload["session"] = operator_session
		if(endpoint && operator_user())
			payload["endpoint"] = endpoint.id
			payload["generation"] = endpoint.generation
	if(!network.services.control("netrun_panel", payload,
		CALLBACK(src, PROC_REF(on_panel), operator_session, network.bridge?.stream_id)))
		error = "Канал занят, повторю позже."
		return FALSE
	return TRUE

/datum/netrun_client/proc/on_panel(sequence, stream, list/reply)
	if(QDELETED(src) || stream != SSnetdm_observe?.bridge?.stream_id || sequence != operator_session)
		return
	if(!islist(reply) || !reply["ok"])
		var/reason = islist(reply) ? reply["error"] : null
		error = "Сеть не ответила: [reason || "нет ответа"]"
		return
	var/list/result = reply["result"]
	if(!islist(result))
		error = "Некорректный ответ сети."
		return
	if(operator_mode && operator_entered && text2num(result["operatorSession"]) != operator_session)
		clear_operator_session()
		notice = "Сессия завершилась. Войдите в NETRUN снова."
	panel = result
	error = null
	SStgui.update_uis(src)

/client/proc/netrun_console()
	set category = "Debug"
	set name = "NETRUN"
	if(!check_rights(R_DEBUG))
		return
	if(!SSnetdm_observe?.observing())
		to_chat(usr, span_warning("netDM Observe is disabled on this server."))
		return
	var/datum/netrun_client/client_window = new(usr)
	client_window.ui_interact(usr)

#undef NETRUN_CLIENT_REFRESH
#undef NETRUN_CLIENT_HOSTS
#undef NETRUN_CLIENT_ACTIONS
#undef NETRUN_CLIENT_OPERATIONS


/// Opens the same operator workspace as the network terminal action.
/obj/item/modular_computer/pda/verb/netrun_console()
	set name = "NETRUN"
	set category = "Object"
	set src in usr
	if(!usr || usr.incapacitated())
		return
	if(!open_netdm_terminal(usr))
		to_chat(usr, span_warning("Возьмите включённое сетевое устройство в руки."))
