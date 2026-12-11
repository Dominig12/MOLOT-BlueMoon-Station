/// Lines kept on a terminal's screen; older ones scroll away.
#define NETDM_TERMINAL_LINES 40
/// Longest line the shell takes.
#define NETDM_TERMINAL_LINE_LENGTH 1024
/// Longest source accepted by run_script.
#define NETDM_TERMINAL_SCRIPT_LENGTH 2048
/// Records shown for one line; the shell itself answers at most 64.
#define NETDM_TERMINAL_ROWS 64
/// Lines and queries waiting for the network at once.
#define NETDM_TERMINAL_PENDING 32
/// A line without an answer for this long shows as unanswered.
#define NETDM_TERMINAL_TIMEOUT (10 SECONDS)
/// Keep the logical endpoint long enough to resume the Host's five-minute presence grace.
#define NETDM_APC_OPERATOR_IDLE (5 MINUTES + 10 SECONDS)
#define NETDM_APC_OPERATOR_PENDING 8

/// Source code for the v1 shell, kept in the standard removable drive filesystem.
/datum/computer_file/data/netdm_script
	filename = "netdm"
	filetype = "NDS1"

/**
 * network.shell (design 14.6): one line of the network shell, run by an APC for a network node.
 *
 * The line is a pipeline over typed records (services, links, self, trace, route, jobs, programs, then where, select, sort, first,
 * last, count) and may end in invoke. It travels to the APC as a network command and the records come back
 * over the network; invoke sends ordinary commands as the asker. on_output receives the shell.output DTO
 * with "records" parsed into a list of field lists, or the status "no_answer" or "refused".
 * Returns FALSE when the line cannot even be queued.
 */
/datum/netdm_diagnostics/proc/run_line(datum/asker, datum/provider, line, datum/callback/on_output, datum/callback/can_send)
	return queue_shell(asker, provider, "run", "line", line, NETDM_TERMINAL_LINE_LENGTH, on_output, can_send)

/datum/netdm_diagnostics/proc/run_script(datum/asker, datum/provider, source, datum/callback/on_output, datum/callback/can_send)
	return queue_shell(asker, provider, "run_script", "source", source, NETDM_TERMINAL_SCRIPT_LENGTH, on_output, can_send)

/datum/netdm_diagnostics/proc/queue_shell(datum/asker, datum/provider, command, argument, source, max_length, datum/callback/on_output, datum/callback/can_send)
	if(!istext(source) || !length(source) || length_char(source) > max_length)
		return FALSE
	var/list/arguments = list()
	arguments[argument] = source
	return queue_shell_request(asker, provider, command, arguments, on_output, can_send)

/// Registers only the shell. Transport still waits for the world node to be acknowledged.
/datum/netdm_diagnostics/proc/offer_shell(datum/provider)
	var/datum/netdm_service_lane/lane = SSnetdm_observe.services
	if(!lane)
		return null
	var/datum/component/netdm_node/component = provider
	var/datum/netdm_service_endpoint/endpoint = istype(component) ? component.endpoint() : lane.endpoint_for(provider)
	if(!endpoint)
		return null
	var/instance = "netshell.[endpoint.id]"
	if(endpoint.services[instance])
		return instance
	var/scope = private_shell(provider) ? "none" : "domain"
	if(istype(component))
		return component.offer("network.shell", "shell.output", instance = instance, scope = scope)
	lane.offer(provider, instance, "network.shell", "shell.output", 1, scope = scope)
	return instance

/datum/netdm_diagnostics/proc/private_shell(datum/provider)
	var/datum/component/netdm_node/component = provider
	return (istype(component) && !component.mapped_apc) || istype(provider, /datum/netdm_terminal_operator/console)

/proc/netdm_shell_carries_access(command)
	return command in list("run", "run_script", "act")

/datum/netdm_diagnostics/proc/queue_shell_request(datum/asker, datum/provider, command, list/arguments, datum/callback/on_output, datum/callback/can_send)
	var/datum/netdm_service_lane/lane = SSnetdm_observe.services
	if(!lane || QDELETED(asker) || QDELETED(provider) || !on_output)
		return FALSE
	var/local_shell = private_shell(provider)
	if(length(queries) >= NETDM_TERMINAL_PENDING || (local_shell ? (asker != provider || !can_send) : !lane.node_id(provider)))
		return FALSE
	var/datum/netdm_terminal_operator/operator = asker
	if(istype(operator))
		var/datum/netdm_service_endpoint/endpoint = lane.by_node[operator]
		if(operator.shell_provider() != provider || !can_send || !endpoint)
			return FALSE
		if(endpoint.attached_node != lane.node_id(operator))
			lane.node_moved(operator)
		var/operator_pending = 0
		var/datum/weakref/operator_ref = WEAKREF(operator)
		for(var/key in queries)
			var/list/query = queries[key]
			if(query["asker"] == operator_ref)
				operator_pending++
				if(operator_pending >= NETDM_APC_OPERATOR_PENDING)
					return FALSE
	var/instance = offer_shell(provider)
	if(!instance)
		return FALSE
	// A queued action carries the credentials held when the player submitted it.
	var/command_access
	if(netdm_shell_carries_access(command))
		command_access = netdm_capture_command_access(netdm_station_operator_user(asker))
	counters["lines"] = (counters["lines"] || 0) + 1
	queries["sh-[++serial]"] = list("asker" = WEAKREF(asker), "provider" = WEAKREF(provider), "instance" = instance, "command" = command,
		"arguments" = arguments, "callback" = CALLBACK(src, PROC_REF(line_answered), on_output),
		"deadline" = world.time + NETDM_TERMINAL_TIMEOUT, "sent" = FALSE, "may_act" = TRUE, "can_send" = can_send,
		"command_access" = command_access)
	return TRUE

/// The shell's answer: "rows" as name=value,name=value;… becomes a list of records in field order.
/datum/netdm_diagnostics/proc/line_answered(datum/callback/on_output, list/output)
	var/list/records = list()
	for(var/row in splittext("[output?["rows"]]", ";"))
		if(!length(row))
			continue
		var/list/fields = list()
		for(var/pair in splittext(row, ","))
			var/split = findtext(pair, "=")
			if(split > 1)
				fields += list(list("name" = copytext(pair, 1, split), "value" = copytext(pair, split + 1)))
		records += list(fields)
		if(length(records) >= NETDM_TERMINAL_ROWS)
			break
	var/list/answer = islist(output) ? output.Copy() : list("status" = "no_answer")
	if(answer["program"])
		records += list(list(list("name" = "program", "value" = "[answer["program"]]"), list("name" = "status", "value" = answer["status"])))
	answer["records"] = records
	on_output.Invoke(answer)

/// A multitool on a closed APC opens the terminal of its network module. TRUE when the click was taken.
/datum/netdm_diagnostics/proc/open_terminal(obj/machinery/power/apc/apc, mob/user)
	if(!SSnetdm_observe.services || !SSnetdm_observe.published || !isliving(user) || !user.client)
		return FALSE
	var/datum/component/netdm_node/node = apc.GetComponent(/datum/component/netdm_node)
	if(!SSnetdm_observe.services.node_id(node))
		tell(user, span_warning("Сетевой модуль этого АПЦ не входит в карту сети."))
		return TRUE
	if(apc.netdm_state() != NETDM_STATE_UP)
		tell(user, span_warning("Сетевой модуль АПЦ не отвечает: нет питания или неисправен."))
		return TRUE
	if(!terminal_access(apc, user))
		tell(user, span_warning("Доступ запрещён: нужен инженерный доступ или разблокированный интерфейс АПЦ."))
		return TRUE
	var/datum/netdm_apc_operator/operator = apc_operator(apc, user)
	if(!operator)
		tell(user, span_warning("Не удалось открыть личный сеанс АПЦ."))
		return TRUE
	var/datum/netdm_terminal/apc/terminal = operator.terminal_ref?.resolve()
	if(!terminal)
		terminal = new(apc, operator)
	if(!terminal.ui_interact(user))
		qdel(terminal)
	return TRUE

/// The APC terminal opens like the APC's own interface: an ID with its access (silicons included), or an
/// interface that is unlocked or emagged. PDA, implant and adapter terminals have no such gate; what any
/// terminal may see and call is decided by the service policies in the network.
/datum/netdm_diagnostics/proc/terminal_access(obj/machinery/power/apc/apc, mob/user)
	if(!istype(apc) || !user)
		return FALSE
	return !apc.locked || (apc.obj_flags & EMAGGED) || apc.allowed(user)

/// An operator owns a Host endpoint on the physical node, with an independent session and journal.
/datum/netdm_terminal_operator
	var/datum/netdm_diagnostics/diagnostics
	var/key
	var/datum/weakref/device_ref
	var/datum/weakref/user_ref
	var/client/operator_client
	var/datum/weakref/terminal_ref
	var/idle_until
	var/detach_needed = FALSE

/datum/netdm_terminal_operator/New(datum/netdm_diagnostics/owner, operator_key, atom/device, mob/user)
	diagnostics = owner
	key = operator_key
	device_ref = WEAKREF(device)
	user_ref = WEAKREF(user)
	operator_client = user.client
	idle_until = world.time + NETDM_APC_OPERATOR_IDLE
	RegisterSignal(user, list(COMSIG_PARENT_QDELETING, COMSIG_MOB_CLIENT_LOGOUT), PROC_REF(on_gone))
	RegisterSignal(device, COMSIG_PARENT_QDELETING, PROC_REF(on_gone))
	return ..()

/datum/netdm_terminal_operator/proc/on_gone(datum/source)
	SIGNAL_HANDLER
	qdel(src)

/datum/netdm_terminal_operator/proc/has_binding()
	var/mob/living/user = user_ref?.resolve()
	return !QDELETED(src) && device_ref?.resolve() && user && operator_client && user.client == operator_client

/datum/netdm_terminal_operator/proc/authorized()
	return has_binding()

/datum/netdm_terminal_operator/proc/shell_provider()
	return src

/datum/netdm_terminal_operator/proc/wire_node()
	return null

/datum/netdm_terminal_operator/proc/bind_terminal(datum/netdm_terminal/terminal)
	terminal_ref = WEAKREF(terminal)
	idle_until = 0

/datum/netdm_terminal_operator/proc/release_terminal(datum/netdm_terminal/terminal)
	var/datum/netdm_terminal/current = terminal_ref?.resolve()
	if(!current || current == terminal)
		terminal_ref = null
		idle_until = world.time + NETDM_APC_OPERATOR_IDLE

/datum/netdm_terminal_operator/proc/can_detach_presence()
	var/datum/netdm_terminal/terminal = terminal_ref?.resolve()
	return !QDELETED(src) && device_ref?.resolve() && !terminal?.space

/datum/netdm_terminal_operator/proc/detach_answered(list/output)
	if(can_detach_presence() && !(output?["status"] in list("suspended", "ended", "none")))
		detach_needed = TRUE

/datum/netdm_terminal_operator/Destroy()
	var/mob/user = user_ref?.resolve()
	var/atom/device = device_ref?.resolve()
	if(user)
		UnregisterSignal(user, list(COMSIG_PARENT_QDELETING, COMSIG_MOB_CLIENT_LOGOUT))
	if(device)
		UnregisterSignal(device, COMSIG_PARENT_QDELETING)
	if(key && diagnostics?.terminal_operators[key] == src)
		diagnostics.terminal_operators -= key
	SSnetdm_observe?.services?.drop(src)
	qdel(terminal_ref?.resolve())
	operator_client = null
	diagnostics = null
	return ..()

/datum/netdm_apc_operator
	parent_type = /datum/netdm_terminal_operator
	var/datum/weakref/apc_ref
	var/datum/weakref/component_ref

/datum/netdm_apc_operator/New(datum/netdm_diagnostics/owner, operator_key, obj/machinery/power/apc/apc, mob/user)
	apc_ref = WEAKREF(apc)
	var/datum/component/netdm_node/component = apc.GetComponent(/datum/component/netdm_node)
	if(component)
		component_ref = WEAKREF(component)
		RegisterSignal(component, COMSIG_PARENT_QDELETING, TYPE_PROC_REF(/datum/netdm_terminal_operator, on_gone))
		RegisterSignal(apc, COMSIG_COMPONENT_REMOVING, PROC_REF(on_component_removed))
	return ..()

/datum/netdm_apc_operator/Destroy()
	var/datum/component/netdm_node/component = component_ref?.resolve()
	if(component)
		UnregisterSignal(component, COMSIG_PARENT_QDELETING)
	var/obj/machinery/power/apc/apc = apc_ref?.resolve()
	if(apc)
		UnregisterSignal(apc, COMSIG_COMPONENT_REMOVING)
	return ..()

/datum/netdm_apc_operator/proc/on_component_removed(datum/source, datum/component/component)
	SIGNAL_HANDLER
	if(component_ref == component.weak_reference)
		qdel(src)

/datum/netdm_apc_operator/has_binding()
	return ..() && !!shell_provider()

/datum/netdm_apc_operator/authorized()
	return ..() && diagnostics?.terminal_access(apc_ref?.resolve(), user_ref?.resolve())

/datum/netdm_apc_operator/shell_provider()
	var/datum/component/netdm_node/component = component_ref?.resolve()
	var/obj/machinery/power/apc/apc = apc_ref?.resolve()
	return apc && component?.parent == apc ? component : null

/datum/netdm_apc_operator/wire_node()
	return SSnetdm_observe.services?.node_id(shell_provider())

/datum/netdm_terminal_operator/console
	var/datum/weakref/node_ref

/datum/netdm_terminal_operator/console/New(datum/netdm_diagnostics/owner, operator_key, obj/machinery/console, mob/user)
	node_ref = WEAKREF(console.GetComponent(/datum/component/netdm_node))
	return ..()

/datum/netdm_terminal_operator/console/wire_node()
	var/datum/component/netdm_node/node = node_ref?.resolve()
	return SSnetdm_observe.node_facts[node] ? SSnetdm_observe.node_ids[node] : null

/datum/netdm_diagnostics/proc/apc_operator(obj/machinery/power/apc/apc, mob/living/user)
	return terminal_operator(/datum/netdm_apc_operator, apc, user)

/datum/netdm_diagnostics/proc/terminal_operator(operator_type, atom/device, mob/living/user)
	var/key = "[REF(device)]/[REF(user)]"
	var/datum/netdm_terminal_operator/operator = terminal_operators[key]
	if(istype(operator, operator_type) && operator.authorized() && operator.device_ref.resolve() == device && operator.user_ref.resolve() == user)
		return operator
	qdel(operator)
	operator = new operator_type(src, key, device, user)
	if(!SSnetdm_observe.services?.endpoint_for(operator))
		qdel(operator)
		return null
	terminal_operators[key] = operator
	return operator

/datum/netdm_diagnostics/proc/check_terminal_operators()
	if(!length(terminal_operators) || world.time < next_terminal_operator_check)
		return
	next_terminal_operator_check = world.time + 1 SECONDS
	for(var/key in terminal_operators.Copy())
		var/datum/netdm_terminal_operator/operator = terminal_operators[key]
		if(!operator.has_binding() || (operator.idle_until && world.time >= operator.idle_until))
			qdel(operator)
			continue
		if(operator.detach_needed && operator.can_detach_presence() && queue_shell_request(operator, operator.shell_provider(),
			"detach", list("note" = "window"), CALLBACK(operator, TYPE_PROC_REF(/datum/netdm_terminal_operator, detach_answered)),
			CALLBACK(operator, TYPE_PROC_REF(/datum/netdm_terminal_operator, can_detach_presence))))
			operator.detach_needed = FALSE

/// A terminal runs lines and scripts at its own endpoint. The UI host is the device the user operates.
/datum/netdm_terminal
	var/datum/weakref/device_ref
	var/datum/weakref/node_ref
	/// Screen, oldest first: list("id", "line", "status", "error", "position", "fuel", "records", "pending").
	var/list/entries = list()
	var/serial = 0
	var/disk_notice
	var/list/loaded_script
	/// The network workspace displaying this operator's terminal and presence.
	var/datum/netdm_space/space
	var/retire_timer

/datum/netdm_terminal/New(atom/device, datum/node = device)
	device_ref = WEAKREF(device)
	node_ref = WEAKREF(node)
	var/datum/netdm_service_endpoint/endpoint = SSnetdm_observe.services?.endpoint_for(node)
	endpoint?.observe_terminal(src)
	submit("self")
	if(istype(node, /datum/netdm_apc_operator) || device == shell_provider())
		submit("links")

/datum/netdm_terminal/proc/shell_provider()
	return node_ref?.resolve()

/datum/netdm_terminal/Destroy()
	deltimer(retire_timer)
	QDEL_NULL(space)
	var/datum/netdm_terminal_operator/operator = node_ref?.resolve()
	if(istype(operator))
		operator.release_terminal(src)
	return ..()

/datum/netdm_terminal/proc/open_space(mob/user)
	if(!can_submit() || ui_status(user, ui_state(user)) != UI_INTERACTIVE)
		return FALSE
	var/datum/netdm_space/window = space
	if(!window)
		window = new(src)
	if(window.ui_interact(user))
		deltimer(retire_timer)
		retire_timer = null
		return TRUE
	qdel(window)
	return FALSE

/// Let a queued detach finish while its terminal still owns the send guard.
/datum/netdm_terminal/proc/retire_closed_workspace()
	deltimer(retire_timer)
	retire_timer = addtimer(CALLBACK(src, PROC_REF(dispose_if_closed)), NETDM_TERMINAL_TIMEOUT + 1 SECONDS, TIMER_STOPPABLE)

/datum/netdm_terminal/proc/dispose_if_closed()
	retire_timer = null
	if(!space)
		qdel(src)

/datum/netdm_terminal/proc/update_workspace()
	if(!QDELETED(space))
		SStgui.update_uis(space)

/datum/netdm_terminal/apc
	var/opening = FALSE

/datum/netdm_terminal/apc/New(obj/machinery/power/apc/apc, datum/netdm_apc_operator/operator)
	operator.bind_terminal(src)
	return ..(apc, operator)

/datum/netdm_terminal/apc/shell_provider()
	var/datum/netdm_apc_operator/operator = node_ref?.resolve()
	return operator?.shell_provider()

/datum/netdm_terminal/apc/ui_interact(mob/user, datum/tgui/ui)
	if(opening)
		return TRUE
	opening = TRUE
	. = ..()
	if(!QDELETED(src))
		opening = FALSE

/datum/netdm_terminal/apc/ui_status(mob/user, datum/ui_state/state)
	var/datum/netdm_apc_operator/operator = node_ref?.resolve()
	return user == operator?.user_ref?.resolve() && operator?.authorized() ? ..() : UI_CLOSE

/datum/netdm_terminal/apc/can_submit(check_access = TRUE)
	if(QDELETED(src))
		return FALSE
	var/datum/netdm_apc_operator/operator = node_ref?.resolve()
	var/mob/living/user = operator?.user_ref?.resolve()
	if(!operator?.has_binding() || user.stat || user.incapacitated())
		return FALSE
	if(check_access)
		return ui_status(user, ui_state(user)) == UI_INTERACTIVE
	var/datum/ui_state/state = ui_state(user)
	return state.can_use_topic(ui_host(user), user) == UI_INTERACTIVE

/datum/netdm_terminal/apc/send_guard(command)
	return CALLBACK(src, PROC_REF(can_submit), !netdm_shell_carries_access(command))

/datum/netdm_terminal/apc/kept_names()
	return null

/datum/netdm_terminal/apc/keep_program(name, source)
	return "Личный терминал АПЦ сохраняет скрипты на съёмный диск."

/datum/netdm_terminal/apc/forget_program(name)
	return FALSE

/datum/netdm_terminal/ui_host(mob/user)
	return device_ref?.resolve() || src

/datum/netdm_terminal/ui_state(mob/user)
	return GLOB.physical_state

/datum/netdm_terminal/ui_interact(mob/user, datum/tgui/ui)
	return open_space(user)

/datum/netdm_terminal/ui_data(mob/user)
	var/atom/device = device_ref?.resolve()
	var/obj/item/computer_hardware/hard_drive/portable/disk = held_script_disk(user)
	var/datum/computer_file/data/netdm_script/file = script_file(disk)
	var/list/media = disk ? list("id" = REF(disk), "name" = disk.name, "file" = file ? REF(file) : "") : null
	var/datum/netdm_service_endpoint/endpoint = SSnetdm_observe.services?.by_node[node_ref?.resolve()]
	var/list/watches = list()
	if(endpoint)
		for(var/key in endpoint.event_watches)
			watches += key
	return list("title" = device ? device_title(device) : "нет связи", "entries" = entries,
		// A genuine Host + endpoint acknowledgement; the UI must not guess connectivity
		// from the existence of cached logs or a registered node.
		"connectionReady" = !!(SSnetdm_observe.bridge?.ready && endpoint?.attached_node),
		"events" = endpoint ? endpoint.event_journal : list(), "watches" = watches,
		"limit" = NETDM_TERMINAL_LINE_LENGTH, "scriptLimit" = NETDM_TERMINAL_SCRIPT_LENGTH,
		"disk" = media, "diskNotice" = disk_notice, "loadedScript" = loaded_script, "programsEnabled" = supports_programs(),
		"kept" = supports_programs() ? kept_names() : null)

/datum/netdm_terminal/proc/device_title(atom/device)
	return get_area_name(device, TRUE)

/// Browser actions are bound to these local views. Arguments never select a proc.
/datum/netdm_terminal/proc/dispatch_terminal_action(command, params, mob/user)
	var/static/list/actions = list(
		"run" = PROC_REF(run_from_ui),
		"run_script" = PROC_REF(run_script_from_ui),
		"check_script" = PROC_REF(check_script_from_ui),
		"start_program" = PROC_REF(start_program_from_ui),
		"forget_program" = PROC_REF(forget_program_from_ui),
		"list_programs" = PROC_REF(list_programs_from_ui),
		"stop_program" = PROC_REF(stop_program_from_ui),
		"save_disk" = PROC_REF(disk_from_ui),
		"load_disk" = PROC_REF(disk_from_ui),
		"run_disk" = PROC_REF(disk_from_ui),
		"clear" = PROC_REF(clear_from_ui),
	)
	if(!istext(command) || (!isnull(params) && !islist(params)))
		return FALSE
	var/handler = actions[command]
	return handler ? call(src, handler)(params || list(), user, command) : FALSE

/datum/netdm_terminal/proc/run_from_ui(list/params)
	var/line = trim("[params["line"]]")
	// "migrate <program> <shell instance>" moves the asker's program to another device.
	var/list/words = splittext(line, " ")
	if(length(words) == 3 && words[1] == "migrate")
		return migrate_program(words[2], words[3])
	return submit(line)

/datum/netdm_terminal/proc/run_script_from_ui(list/params)
	return submit(params["source"], TRUE)

/datum/netdm_terminal/proc/check_script_from_ui(list/params)
	return check_script(params["source"], params["name"], params["tag"])

/datum/netdm_terminal/proc/start_program_from_ui(list/params)
	return start_program(params["name"], params["source"], !!params["keep"])

/datum/netdm_terminal/proc/forget_program_from_ui(list/params)
	return forget_program(params["name"])

/datum/netdm_terminal/proc/list_programs_from_ui()
	return submit("programs")

/datum/netdm_terminal/proc/stop_program_from_ui(list/params)
	return stop_program(params["program"])

/datum/netdm_terminal/proc/disk_from_ui(list/params, mob/user, command)
	return script_disk_action(user, command, params["disk"], params["file"], params["source"], params["request"])

/datum/netdm_terminal/proc/clear_from_ui()
	entries.Cut()
	return TRUE

/// Resolve media from the user's hands on each action. The browser only identifies the disk it displayed.
/datum/netdm_terminal/proc/held_script_disk(mob/user)
	var/obj/item/held = user?.get_active_held_item()
	if(istype(held, /obj/item/computer_hardware/hard_drive/portable) && !QDELETED(held))
		return held
	held = user?.get_inactive_held_item()
	if(istype(held, /obj/item/computer_hardware/hard_drive/portable) && !QDELETED(held))
		return held
	return null

/datum/netdm_terminal/proc/script_file(obj/item/computer_hardware/hard_drive/portable/disk)
	for(var/datum/computer_file/data/netdm_script/file in disk?.stored_files)
		if(file.filename == "netdm" && file.filetype == "NDS1")
			return file
	return null

/datum/netdm_terminal/proc/script_disk_action(mob/user, action, disk_id, file_id, source, request)
	var/obj/item/computer_hardware/hard_drive/portable/disk = held_script_disk(user)
	var/datum/computer_file/data/netdm_script/file = script_file(disk)
	// A terminal snapshot is reused across UI refreshes. Echo this open request on errors too,
	// so an older or cancelled read cannot replace the operator's current draft.
	if(action == "load_disk")
		loaded_script = list("id" = ++serial, "request" = istext(request) && length(request) <= 36 ? request : null)
	if(!disk || disk_id != REF(disk) || file_id != (file ? REF(file) : ""))
		disk_notice = "Диск или файл сменился. Выбери действие ещё раз."
		return TRUE
	if(action == "save_disk")
		disk_notice = save_script(disk, file, source)
		return TRUE
	if(!file || !disk.check_functionality() || !valid_source(file.stored_data, NETDM_TERMINAL_SCRIPT_LENGTH))
		disk_notice = "Не удалось прочитать netdm.NDS1."
		return TRUE
	if(action == "load_disk")
		loaded_script["source"] = file.stored_data
		disk_notice = "netdm.NDS1 загружен в редактор."
	else if(action == "run_disk")
		disk_notice = submit(file.stored_data, TRUE) ? null : "Не удалось запустить netdm.NDS1."
	return TRUE

/datum/netdm_terminal/proc/save_script(obj/item/computer_hardware/hard_drive/portable/disk, datum/computer_file/data/netdm_script/file, source)
	if(!valid_source(source, NETDM_TERMINAL_SCRIPT_LENGTH))
		return "Скрипт пуст или превышает лимит."
	if(file)
		var/new_size = max(1, round(length(source) / file.block_size))
		if(file.undeletable || !disk.check_functionality() || disk.used_capacity - file.size + new_size > disk.max_capacity)
			return "Не удалось перезаписать netdm.NDS1."
		file.stored_data = source
		file.calculate_size()
		disk.recalculate_size()
	else
		file = new
		file.stored_data = source
		file.calculate_size()
		if(!disk.store_file(file))
			qdel(file)
			return "Не удалось записать netdm.NDS1. Проверь свободное место и состояние диска."
	return "netdm.NDS1 сохранён на диске."

/datum/netdm_terminal/proc/valid_source(source, max_length)
	return istext(source) && length_char(source) <= max_length && length(trim(source))

/// Puts a line or script on the screen and sends it; the answer fills the entry in.
/datum/netdm_terminal/proc/submit(line, script = FALSE)
	var/max_length = script ? NETDM_TERMINAL_SCRIPT_LENGTH : NETDM_TERMINAL_LINE_LENGTH
	if(!valid_source(line, max_length))
		return FALSE
	var/list/arguments = script ? list("source" = line) : list("line" = line)
	return submit_request(line, script ? "run_script" : "run", arguments)

/// keep: the program is also written to the device's media and comes back on every attach.
/datum/netdm_terminal/proc/start_program(name, source, keep = FALSE)
	if(!supports_programs() || !istext(name) || !length(name) || length_char(name) > 32 || !valid_source(source, NETDM_TERMINAL_SCRIPT_LENGTH))
		return FALSE
	var/list/arguments = list("name" = name, "source" = source)
	if(keep)
		var/error = keep_program(name, source)
		if(error)
			disk_notice = error
			return TRUE
		arguments["ensure"] = TRUE
		disk_notice = "[name] хранится на устройстве и запускается при каждом подключении."
	return submit_request("start [name]", "start", arguments)

/// Validate the same source as start_program, without assigning an entity or executing a phase.
/// The monotonically increasing UI tag keeps async diagnostics paired with their editor revision.
/datum/netdm_terminal/proc/check_script(source, program_name, tag)
	if(!valid_source(source, NETDM_TERMINAL_SCRIPT_LENGTH))
		return FALSE
	var/name = istext(program_name) && length(program_name) && length_char(program_name) <= 32 ? program_name : "draft"
	if(!istext(name) || !length(name) || length_char(name) > 32)
		return FALSE
	var/id = isnum(tag) ? clamp(round(tag), 0, 1000000000) : 0
	return submit_request("check [id]", "check", list("name" = name, "source" = source))

/datum/netdm_terminal/proc/supports_programs()
	return TRUE

/// Moves the asker's program to another device's shell; the program keeps its identity and state.
/datum/netdm_terminal/proc/migrate_program(program, target)
	var/id = istext(program) ? text2num(program) : program
	if(!supports_programs() || !isnum(id) || id < 1 || id > 1000000000 || round(id) != id || !istext(target) || !length(target) || length(target) > 64)
		return FALSE
	return submit_request("migrate [id] [target]", "migrate", list("program" = id, "to" = target))

/datum/netdm_terminal/proc/stop_program(program)
	var/id = istext(program) ? text2num(program) : program
	if(!isnum(id) || id < 1 || id > 1000000000 || round(id) != id)
		return FALSE
	return submit_request("stop [id]", "stop", list("program" = id))

/datum/netdm_terminal/proc/submit_request(line, command, list/arguments)
	var/datum/node = node_ref?.resolve()
	var/datum/netdm_diagnostics/diagnostics = SSnetdm_observe.integration(/datum/netdm_diagnostics)
	if(!node || !diagnostics || !can_submit())
		return FALSE
	var/list/entry = list("id" = ++serial, "line" = line, "pending" = TRUE, "status" = null, "error" = null, "position" = null,
		"fuel" = null, "records" = list())
	entries += list(entry)
	if(length(entries) > NETDM_TERMINAL_LINES)
		entries.Cut(1, length(entries) - NETDM_TERMINAL_LINES + 1)
	var/datum/callback/on_output = CALLBACK(src, PROC_REF(answered), entry)
	var/datum/callback/can_send = send_guard(command)
	var/queued = diagnostics.queue_shell_request(node, shell_provider(), command, arguments, on_output, can_send)
	if(!queued)
		entry["pending"] = FALSE
		entry["status"] = "refused"
		entry["error"] = "очередь занята"
	return TRUE

/datum/netdm_terminal/proc/can_submit(check_access = TRUE)
	return TRUE

/datum/netdm_terminal/proc/send_guard(command)
	return null

/datum/netdm_terminal/proc/answered(list/entry, list/output)
	entry["pending"] = FALSE
	entry["status"] = output["status"]
	entry["error"] = output["error"] || output["reason"]
	entry["position"] = output["position"]
	entry["fuel"] = output["fuel"]
	entry["records"] = output["records"]
	// Only the Host's accepted shell output can enable a generic inbox key.
	// These keys are UI observers, never authorization or service registrations.
	var/datum/netdm_service_endpoint/endpoint = SSnetdm_observe.services?.by_node[node_ref?.resolve()]
	if(endpoint && output["status"] == "ok")
		for(var/list/record in output["records"])
			var/list/fields = list()
			for(var/list/field in record)
				if(istext(field["name"]))
					fields[field["name"]] = field["value"]
			var/key = fields["key"]
			if(!istext(key) || length(key) > 64)
				continue
			if(fields["status"] == "watching")
				// Restore only a subscription explicitly accepted by Host, with its authorized
				// schema and delivery configuration. This is not a local event subscription.
				SSnetdm_observe.services.remember_shell_watch(endpoint, key, fields["instance"],
					fields["schema"], text2num(fields["major"]), fields["projection"], fields["mode"], text2num(fields["pending"]))
			else if(fields["status"] == "unwatched")
				SSnetdm_observe.services.forget_shell_watch(endpoint, key)
	update_workspace()

/proc/netdm_open_local_terminal(terminal_type, atom/device, datum/node, mob/user)
	if(!isliving(user) || !user.client)
		return FALSE
	for(var/datum/weakref/workspace_ref as anything in list(user.netdm_pending_workspace, user.netdm_workspace))
		var/datum/netdm_space/workspace = workspace_ref?.resolve()
		var/datum/netdm_terminal/local/current = workspace?.actor?.matching_terminal(terminal_type, device, node, user)
		if(current)
			return current.ui_interact(user)
	var/datum/netdm_terminal/local/terminal = new terminal_type(device, node, user)
	if(terminal.ui_interact(user))
		return TRUE
	qdel(terminal)
	return FALSE

/datum/netdm_terminal/local
	var/datum/weakref/user_ref
	var/client/operator_client
	var/client_revoked = FALSE

/datum/netdm_terminal/local/New(atom/device, datum/node, mob/user)
	user_ref = WEAKREF(user)
	operator_client = user?.client
	if(operator_client)
		RegisterSignal(user, COMSIG_MOB_CLIENT_LOGOUT, PROC_REF(revoke_client))
	return ..(device, node)

/datum/netdm_terminal/local/Destroy()
	var/mob/user = user_ref?.resolve()
	if(user && (operator_client || client_revoked))
		UnregisterSignal(user, COMSIG_MOB_CLIENT_LOGOUT)
	operator_client = null
	return ..()

/datum/netdm_terminal/local/proc/revoke_client(mob/user)
	SIGNAL_HANDLER
	client_revoked = TRUE
	operator_client = null

/datum/netdm_terminal/local/ui_status(mob/user, datum/ui_state/state)
	return user == user_ref?.resolve() && can_submit() ? ..() : UI_CLOSE

/datum/netdm_terminal/local/device_title(atom/device)
	return device.name

/datum/netdm_terminal/local/can_submit(check_access = TRUE)
	var/mob/living/user = user_ref?.resolve()
	if(QDELETED(src) || !istype(user) || client_revoked || user.client != operator_client)
		return FALSE
	return !user.stat && !user.incapacitated() && (user.mobility_flags & MOBILITY_UI)

/datum/netdm_terminal/local/send_guard(command)
	return CALLBACK(src, PROC_REF(can_submit), !netdm_shell_carries_access(command))

/datum/netdm_terminal/local/pda/ui_state(mob/user)
	return GLOB.hands_state

/datum/netdm_terminal/local/pda/can_submit(check_access = TRUE)
	var/obj/item/modular_computer/pda/pda = device_ref?.resolve()
	var/mob/user = user_ref?.resolve()
	return ..() && pda && user.is_holding(pda) && pda.netdm_terminal_powered()

/datum/netdm_terminal/local/modular/ui_state(mob/user)
	return GLOB.hands_state

/datum/netdm_terminal/local/modular/can_submit(check_access = TRUE)
	var/obj/item/modular_computer/computer = device_ref?.resolve()
	return ..() && computer?.netdm_terminal_access(user_ref?.resolve(), check_access)

/obj/item/modular_computer/proc/netdm_terminal_powered()
	return screen_on && netdm_execution_powered()

/obj/item/modular_computer/proc/netdm_execution_powered()
	return enabled && use_power(0)

/obj/item/modular_computer/pda/netdm_execution_powered()
	return enabled && get_battery_percent() > 0

/obj/item/modular_computer/proc/netdm_terminal_access(mob/user, check_access = TRUE)
	if(QDELETED(src) || !isliving(user) || !user.client || !SSnetdm_observe?.services || !netdm_terminal_powered())
		return FALSE
	var/obj/machinery/modular_computer/console = physical
	if(istype(console))
		return console.cpu == src && console.netdm_operator_access(user, check_access)
	return (hardware_flag & (PROGRAM_ON_TABLETS | PROGRAM_LAPTOP)) && user.is_holding(src) && GLOB.hands_state.can_use_topic(src, user) == UI_INTERACTIVE

/obj/item/modular_computer/proc/open_netdm_terminal(mob/user)
	if(!netdm_terminal_access(user))
		return FALSE
	var/obj/machinery/modular_computer/console = physical
	if(istype(console))
		return console.netdm_open_space(user)
	var/datum/component/netdm_node/node = GetComponent(/datum/component/netdm_node) || InitNetNode()
	if(!node)
		return FALSE
	var/terminal_type = istype(src, /obj/item/modular_computer/pda) ? /datum/netdm_terminal/local/pda : /datum/netdm_terminal/local/modular
	return netdm_open_local_terminal(terminal_type, src, node, user)

/datum/netdm_terminal/local/implant/ui_host(mob/user)
	return user_ref?.resolve() || src

/datum/netdm_terminal/local/implant/ui_status(mob/user, datum/ui_state/state)
	return user == user_ref?.resolve() && can_submit() ? user.shared_ui_interaction(user) : UI_CLOSE

/datum/netdm_terminal/local/implant/can_submit(check_access = TRUE)
	var/obj/item/implant/netdm_terminal/implant = device_ref?.resolve()
	return ..() && implant?.imp_in == user_ref?.resolve() && node_ref?.resolve()

/datum/action/item_action/hands_free/activate/netdm_terminal
	name = "Нейролинк"

/obj/item/implant/netdm_terminal
	name = "нейролинк"
	desc = "Встроенный в мозг нейролинк: сетевой терминал и, на стенде с включённым погружением, вход в сеть из исправного АПЦ зоны."
	actions_types = list(/datum/action/item_action/hands_free/activate/netdm_terminal)
	var/datum/component/netdm_node/node
	/// A neuro-link can dive into the network from an access point.
	var/neural = TRUE
	/// The owner's network identity, kept in the device: a re-implanted neuro-link restores it.
	var/list/netdm_persona

/obj/item/implant/netdm_terminal/implant(mob/living/target, mob/user, silent = FALSE, force = FALSE)
	. = ..()
	if(. && !QDELETED(src) && imp_in == target)
		InitNetNode()

/obj/item/implant/netdm_terminal/InitNetNode()
	if(!imp_in)
		return FALSE
	node = AddComponent(/datum/component/netdm_node/implant, NETDM_MOUNT_MOBILE, NETDM_NODE_RADIO_RANGE, "device.implant")
	if(node)
		node.host_class = "Implant"
	return node

/obj/item/implant/netdm_terminal/removed(mob/living/source, silent = FALSE, special = 0)
	QDEL_NULL(node)
	return ..()

/obj/item/implant/netdm_terminal/ui_action_click(mob/living/user)
	if(!user || user != imp_in || !node || user.shared_ui_interaction(user) != UI_INTERACTIVE)
		return
	netdm_open_local_terminal(/datum/netdm_terminal/local/implant, src, node, user)

/obj/item/implantcase/netdm_terminal
	name = "футляр сетевого импланта"
	imp_type = /obj/item/implant/netdm_terminal

/obj/item/implanter/netdm_terminal
	name = "имплантер сетевого терминала"
	imp_type = /obj/item/implant/netdm_terminal

/datum/design/netdm_terminal_implant
	name = "Network Terminal Implant Case"
	id = "netdm_terminal_implant"
	build_type = PROTOLATHE
	materials = list(/datum/material/glass = 1000, /datum/material/gold = 500)
	build_path = /obj/item/implantcase/netdm_terminal
	category = list("Implants")
	departmental_flags = DEPARTMENTAL_FLAG_MEDICAL | DEPARTMENTAL_FLAG_SCIENCE

/obj/item/netdm_adapter
	name = "проводной сетевой адаптер"
	desc = "Подключается к АПЦ или открытому сервисному порту закреплённого сетевого устройства. Нажми на подключённый адаптер, чтобы открыть терминал, или Alt+ЛКМ, чтобы отсоединить."
	icon = 'icons/obj/device.dmi'
	icon_state = "multitool"
	w_class = WEIGHT_CLASS_SMALL
	force = 0
	var/datum/weakref/dock_ref
	var/datum/component/netdm_node/node

/obj/item/netdm_adapter/pre_attack(atom/target, mob/living/user, params, attackchain_flags, damage_multiplier)
	. = ..()
	if(. & STOP_ATTACK_PROC_CHAIN)
		return
	if(connect_to(target, user))
		to_chat(user, span_notice("Ты подключаешь [src] к [target]."))
	else
		to_chat(user, span_warning("Здесь нет доступного сервисного порта для [src]."))
	return STOP_ATTACK_PROC_CHAIN

/obj/item/netdm_adapter/proc/connect_to(atom/movable/target, mob/living/user)
	if(!SSnetdm_observe?.published || dock_ref || !istype(user) || user.incapacitated() || !user.is_holding(src))
		return FALSE
	if(!istype(target) || QDELETED(target) || istype(target, /obj/item/netdm_adapter) || !user.Adjacent(target))
		return FALSE
	var/turf/position = get_turf(target)
	if(!position || target.loc != position || !target.anchored)
		return FALSE
	if(istype(target, /obj/machinery/power/apc))
		if(!SSnetdm_observe.apc_node_id(target))
			return FALSE
	else
		var/obj/machinery/machine = target
		var/datum/component/netdm_node/target_node = target.GetComponent(/datum/component/netdm_node)
		if(target_node?.mount != NETDM_MOUNT_FIXED || (istype(machine) && !machine.panel_open))
			return FALSE
	if(!user.temporarilyRemoveItemFromInventory(src))
		return FALSE
	if(QDELETED(src))
		return FALSE
	forceMove(position)
	set_anchored(TRUE)
	dock_ref = WEAKREF(target)
	RegisterSignal(target, list(COMSIG_PARENT_QDELETING, COMSIG_MOVABLE_MOVED, COMSIG_OBJ_SETANCHORED), PROC_REF(on_dock_changed))
	node = netdm_make_node(src, NETDM_MOUNT_FIXED, 0, "device.adapter")
	return TRUE

/obj/item/netdm_adapter/proc/connected()
	var/atom/movable/target = dock_ref?.resolve()
	return target && node && anchored && target.anchored && isturf(loc) && loc == target.loc

/obj/item/netdm_adapter/proc/disconnect()
	var/atom/movable/target = dock_ref?.resolve()
	if(target)
		UnregisterSignal(target, list(COMSIG_PARENT_QDELETING, COMSIG_MOVABLE_MOVED, COMSIG_OBJ_SETANCHORED))
	dock_ref = null
	QDEL_NULL(node)
	set_anchored(FALSE)

/obj/item/netdm_adapter/proc/on_dock_changed(datum/source)
	SIGNAL_HANDLER
	disconnect()

/obj/item/netdm_adapter/Moved(atom/old_loc, movement_dir, forced)
	. = ..()
	if(dock_ref && old_loc != loc)
		disconnect()

/obj/item/netdm_adapter/Destroy()
	disconnect()
	return ..()

/obj/item/netdm_adapter/on_attack_hand(mob/user, act_intent = user.a_intent, unarmed_attack_flags)
	if(!connected())
		return ..()
	if(GLOB.physical_state.can_use_topic(src, user) == UI_INTERACTIVE)
		netdm_open_local_terminal(/datum/netdm_terminal/local/adapter, src, node, user)
	return TRUE

/obj/item/netdm_adapter/AltClick(mob/user)
	if(!dock_ref || !user.canUseTopic(src, BE_CLOSE, FALSE, NO_TK))
		return ..()
	disconnect()
	user.put_in_hands(src)
	to_chat(user, span_notice("Ты отсоединяешь [src]."))

/datum/netdm_terminal/local/adapter/can_submit(check_access = TRUE)
	var/obj/item/netdm_adapter/adapter = device_ref?.resolve()
	var/mob/user = user_ref?.resolve()
	return ..() && adapter?.connected() && adapter.node == node_ref?.resolve() && user.Adjacent(adapter)

/datum/design/netdm_adapter
	name = "Wired Network Adapter"
	id = "netdm_adapter"
	build_type = AUTOLATHE
	materials = list(/datum/material/iron = 300, /datum/material/glass = 100)
	build_path = /obj/item/netdm_adapter
	category = list("initial", "Tools", "Tool Designs")
	departmental_flags = DEPARTMENTAL_FLAG_ENGINEERING | DEPARTMENTAL_FLAG_SCIENCE

/// Programs one device keeps on its own media; the Host runs at most as many per device.
#define NETDM_KEPT_PROGRAMS 4

/// The kept program file of a PDA drive: a JSON list of list("name", "source").
/datum/computer_file/data/netdm_programs
	filename = "netdm_programs"
	filetype = "NDP1"

/obj/machinery/power/apc
	/// Programs the APC's network module keeps and starts on every attach.
	var/list/netdm_programs

/obj/item/implant/netdm_terminal
	var/list/netdm_programs

/obj/item/netdm_adapter
	var/list/netdm_programs

/**
 * Programs kept on a device's media: list of list("name", "source"), empty when there are none, or null when
 * the device has no media for them (a PDA without a working drive). The device starts each of them with
 * "ensure" whenever its endpoint attaches, so they come back after a Host restart or a new endpoint
 * generation and leave with the media: a removed drive, a destroyed implant.
 */
/proc/netdm_kept_programs(atom/device)
	if(istype(device, /obj/item/modular_computer/pda))
		var/obj/item/modular_computer/pda/pda = device
		var/obj/item/computer_hardware/hard_drive/drive = pda.all_components[MC_HDD]
		if(!drive?.check_functionality())
			return null
		var/datum/computer_file/data/netdm_programs/file = drive.find_file_by_name("netdm_programs")
		if(!istype(file))
			return list()
		var/list/decoded = safe_json_decode(file.stored_data)
		return netdm_valid_kept(decoded)
	var/list/stored
	if(istype(device, /obj/machinery/power/apc))
		var/obj/machinery/power/apc/apc = device
		stored = apc.netdm_programs
	else if(istype(device, /obj/item/implant/netdm_terminal))
		var/obj/item/implant/netdm_terminal/implant = device
		stored = implant.netdm_programs
	else if(istype(device, /obj/item/netdm_adapter))
		var/obj/item/netdm_adapter/adapter = device
		stored = adapter.netdm_programs
	else
		return null
	return netdm_valid_kept(stored)

/// Only well-formed entries count; a damaged file reads as fewer programs, never as foreign data.
/proc/netdm_valid_kept(list/entries)
	var/list/valid = list()
	if(!islist(entries))
		return valid
	for(var/list/entry in entries)
		if(length(valid) >= NETDM_KEPT_PROGRAMS)
			break
		var/name = entry["name"]
		var/source = entry["source"]
		if(istext(name) && length(name) && length_char(name) <= 32 && istext(source) && length(source) && length_char(source) <= NETDM_TERMINAL_SCRIPT_LENGTH)
			var/list/kept = list("name" = name, "source" = source)
			// The entity the Host knows it as: a copy of an entity that moved elsewhere is not started again.
			if(isnum(entry["program"]) && entry["program"] >= 1 && entry["program"] <= 1000000000 && round(entry["program"]) == entry["program"])
				kept["program"] = entry["program"]
			valid += list(kept)
	return valid

/// Writes the kept programs back. FALSE when the device has no media or the media refuses the write.
/proc/netdm_store_kept(atom/device, list/programs)
	if(istype(device, /obj/item/modular_computer/pda))
		var/obj/item/modular_computer/pda/pda = device
		var/obj/item/computer_hardware/hard_drive/drive = pda.all_components[MC_HDD]
		if(!drive?.check_functionality())
			return FALSE
		var/datum/computer_file/data/netdm_programs/file = drive.find_file_by_name("netdm_programs")
		if(file && !istype(file))
			return FALSE
		if(!length(programs))
			if(file)
				drive.remove_file(file)
			return TRUE
		var/text = json_encode(programs)
		if(file)
			var/new_size = max(1, round(length(text) / file.block_size))
			if(file.undeletable || drive.used_capacity - file.size + new_size > drive.max_capacity)
				return FALSE
			file.stored_data = text
			file.calculate_size()
			drive.recalculate_size()
			return TRUE
		file = new
		file.stored_data = text
		file.calculate_size()
		if(!drive.store_file(file))
			qdel(file)
			return FALSE
		return TRUE
	var/list/copy = length(programs) ? programs.Copy() : null
	if(istype(device, /obj/machinery/power/apc))
		var/obj/machinery/power/apc/apc = device
		apc.netdm_programs = copy
	else if(istype(device, /obj/item/implant/netdm_terminal))
		var/obj/item/implant/netdm_terminal/implant = device
		implant.netdm_programs = copy
	else if(istype(device, /obj/item/netdm_adapter))
		var/obj/item/netdm_adapter/adapter = device
		adapter.netdm_programs = copy
	else
		return FALSE
	return TRUE

/// The endpoint of a node attached in this session: the device starts what it keeps. Answers are logged.
/datum/netdm_diagnostics/proc/endpoint_attached(datum/node)
	var/datum/netdm_service_lane/lane = SSnetdm_observe.services
	var/atom/device = lane?.owner_of(node)
	if(!istype(device) || QDELETED(device))
		return
	var/list/kept = netdm_kept_programs(device)
	if(!length(kept))
		return
	var/datum/weakref/device_ref = WEAKREF(device)
	for(var/list/entry in kept)
		var/list/arguments = list("name" = entry["name"], "source" = entry["source"], "ensure" = TRUE)
		if(entry["program"])
			arguments["entity"] = entry["program"]
		if(!queue_shell_request(node, node, "start", arguments, CALLBACK(src, PROC_REF(kept_answered), device_ref, entry["name"]),
			CALLBACK(src, PROC_REF(kept_device_present), device_ref)))
			SSnetdm_observe.log_issue("kept program [entry["name"]] of [device] not queued")
	counters["kept_starts"] = (counters["kept_starts"] || 0) + length(kept)

/datum/netdm_diagnostics/proc/kept_device_present(datum/weakref/device_ref)
	var/atom/device = device_ref?.resolve()
	return device && !QDELETED(device)

/datum/netdm_diagnostics/proc/kept_answered(datum/weakref/device_ref, name, list/output)
	var/status = output?["status"]
	var/atom/device = device_ref?.resolve()
	if(status == "started" || status == "running" || status == "moved")
		if(device)
			remember_entity(device, name, status == "moved" ? null : output["program"])
		if(status == "moved")
			SSnetdm_observe.log_issue("kept program [name] of [device] moved to [output["to"]]: taken off the media")
		return
	SSnetdm_observe.log_issue("kept program [name] of [device || "a gone device"]: [status || "no answer"] [output?["error"]]")

/// The media learns the entity a kept program runs as; an entity that moved away leaves the media.
/datum/netdm_diagnostics/proc/remember_entity(atom/device, name, program)
	var/list/kept = netdm_kept_programs(device)
	if(!islist(kept))
		return
	for(var/list/entry in kept.Copy())
		if(entry["name"] != name)
			continue
		if(isnull(program))
			kept -= list(entry)
		else if(entry["program"] == program)
			return
		else
			entry["program"] = program
		netdm_store_kept(device, kept)
		return

/// Keeps a program on the terminal's device, replacing one of the same name. Returns an error text or null.
/datum/netdm_terminal/proc/keep_program(name, source)
	var/atom/device = device_ref?.resolve()
	var/list/kept = device && netdm_kept_programs(device)
	if(!islist(kept))
		return "У устройства нет носителя для программ."
	for(var/list/entry in kept.Copy())
		if(entry["name"] == name)
			kept -= list(entry)
	if(length(kept) >= NETDM_KEPT_PROGRAMS)
		return "На устройстве уже [NETDM_KEPT_PROGRAMS] программы."
	kept += list(list("name" = name, "source" = source))
	return netdm_store_kept(device, kept) ? null : "Носитель не принял запись: проверь место и состояние диска."

/datum/netdm_terminal/proc/forget_program(name)
	var/atom/device = device_ref?.resolve()
	var/list/kept = device && netdm_kept_programs(device)
	if(!istext(name) || !islist(kept))
		return FALSE
	var/found = FALSE
	for(var/list/entry in kept.Copy())
		if(entry["name"] == name)
			kept -= list(entry)
			found = TRUE
	if(!found || !netdm_store_kept(device, kept))
		return FALSE
	disk_notice = "[name] больше не хранится на устройстве. Запущенная программа работает, пока её не остановят."
	return TRUE

/datum/netdm_terminal/proc/kept_names()
	var/atom/device = device_ref?.resolve()
	var/list/kept = device && netdm_kept_programs(device)
	if(!islist(kept))
		return null
	var/list/names = list()
	for(var/list/entry in kept)
		names += entry["name"]
	return names

#undef NETDM_KEPT_PROGRAMS
#undef NETDM_TERMINAL_LINES
#undef NETDM_TERMINAL_LINE_LENGTH
#undef NETDM_TERMINAL_SCRIPT_LENGTH
#undef NETDM_TERMINAL_ROWS
#undef NETDM_TERMINAL_PENDING
#undef NETDM_TERMINAL_TIMEOUT
#undef NETDM_APC_OPERATOR_IDLE
#undef NETDM_APC_OPERATOR_PENDING

/// A console's network workspace requires its ordinary physical interaction.
/obj/machinery/proc/netdm_operator_access(mob/living/user, check_access = TRUE)
	return FALSE

/obj/machinery/computer/netdm_operator_access(mob/living/user, check_access = TRUE)
	if(!istype(src, /obj/machinery/computer/security) && !istype(src, /obj/machinery/computer/rdconsole))
		return FALSE
	return !QDELETED(src) && isliving(user) && user.client && is_operational() && GLOB.default_state.can_use_topic(src, user) == UI_INTERACTIVE

/obj/machinery/computer/rdconsole/netdm_operator_access(mob/living/user, check_access = TRUE)
	return !locked && ..()

/obj/machinery/modular_computer/InitNetNode()
	var/datum/component/netdm_node/node = ..("machine.console.terminal")
	if(!node)
		return FALSE
	node.capacity_cu = 16
	node.rate_cu = 4
	node.memory_slots = 4
	return node

/obj/item/modular_computer/InitNetNode(endpoint_type = "device.portable")
	var/datum/component/netdm_node/node = netdm_make_node(src, NETDM_MOUNT_MOBILE, endpoint_type = endpoint_type)
	if(!node)
		return FALSE
	node.capacity_cu = 8
	node.rate_cu = 3
	node.memory_slots = 2
	var/datum/computer_file/program/messenger/messenger = locate() in get_all_files()
	if(messenger)
		SSnetdm_observe.integration(/datum/netrun_messenger)?.add_messenger(messenger)
	return node

/obj/item/modular_computer/laptop/buildable/cyberdeck/InitNetNode()
	var/datum/component/netdm_node/node = ..("device.portable.cyberdeck")
	if(!node)
		return FALSE
	node.host_class = "Cyberdeck"
	node.capacity_cu = 24
	node.rate_cu = 6
	node.memory_slots = 4
	return node

/obj/machinery/modular_computer/netdm_operator_access(mob/living/user, check_access = TRUE)
	return !QDELETED(src) && isliving(user) && user.client && is_operational() && cpu?.netdm_terminal_powered() && (!check_access || allowed(user)) && GLOB.default_state.can_use_topic(src, user) == UI_INTERACTIVE

/obj/machinery/proc/netdm_open_space(mob/living/user)
	var/datum/netdm_diagnostics/diagnostics = SSnetdm_observe?.integration(/datum/netdm_diagnostics)
	if(!SSnetdm_observe?.observing() || !SSnetdm_observe.services || !diagnostics || !netdm_operator_access(user))
		return FALSE
	if(!GetComponent(/datum/component/netdm_node))
		return FALSE
	var/datum/netdm_terminal_operator/console/operator = diagnostics.terminal_operator(/datum/netdm_terminal_operator/console, src, user)
	if(!operator)
		return FALSE
	var/datum/netdm_terminal/local/console/terminal = operator.terminal_ref?.resolve()
	if(!terminal)
		terminal = new(src, operator, user)
	if(terminal.ui_interact(user))
		return TRUE
	qdel(terminal)
	return FALSE

/datum/netdm_terminal/local/console/New(obj/machinery/console, datum/netdm_terminal_operator/console/operator, mob/user)
	operator.bind_terminal(src)
	return ..(console, operator, user)

/datum/netdm_terminal/local/console/ui_state(mob/user)
	return GLOB.default_state

/datum/netdm_terminal/local/console/can_submit(check_access = TRUE)
	var/datum/netdm_terminal_operator/console/operator = node_ref?.resolve()
	var/obj/machinery/console = device_ref?.resolve()
	var/mob/living/user = user_ref?.resolve()
	return ..() && operator?.has_binding() && console?.netdm_operator_access(user, check_access)
