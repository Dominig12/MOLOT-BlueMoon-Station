#define NETDM_POLL_BUDGET 32
#define NETDM_MAX_PENDING_MUTATIONS 256
#define NETDM_MAX_HANDLER_RESPONSES 64
#define NETDM_MAX_HANDLED_REQUESTS 256
#define NETDM_SNAPSHOT_SEND_LIMIT 64
#define NETDM_SNAPSHOT_RETRY_DELAY 50

/**
 * Игровой адаптер netDM-core.
 *
 * Подсистема владеет локальным жизненным циклом IPC v2, регистром нод/связей/сервисов,
 * фильтрацией поколений и повторной публикацией снимка после подключения. Игровые эффекты,
 * права и обработчики остаются в DM-коде, который регистрирует сервисы через этот адаптер.
 */
SUBSYSTEM_DEF(netdm)
	name = "NetDM Network"
	init_order = INIT_ORDER_NETWORKS
	wait = 1
	flags = SS_KEEP_TIMING
	runlevels = RUNLEVEL_LOBBY | RUNLEVELS_DEFAULT

	var/datum/netdm_bridge/bridge
	var/datum/ssnetdm/net
	var/enabled = FALSE
	var/auto_enable = TRUE
	var/server_id = "bluemoon"
	var/round_epoch = 1
	var/connected = FALSE
	var/synchronized = FALSE
	var/active_host_epoch = null
	var/active_session_id = null
	var/active_round_epoch = null
	var/next_connect_attempt = 0

	var/list/nodes = list()
	var/list/services = list()
	var/list/links = list()
	var/next_node_id = 1
	var/next_service_id = 1
	var/next_link_id = 1

	var/list/pending_mutations = list()
	var/max_pending_mutations = NETDM_MAX_PENDING_MUTATIONS
	var/snapshot_active = FALSE
	var/snapshot_stage = "idle"
	var/snapshot_id = null
	var/snapshot_serial = 0
	var/list/snapshot_items = list()
	var/snapshot_index = 1
	var/snapshot_commit_id = null
	var/snapshot_dirty = TRUE
	var/snapshot_retry_at = 0

	var/list/active_requests = list()
	var/list/pending_handler_responses = list()
	var/list/handled_requests = list()
	var/list/handled_request_order = list()
	var/handled_request_limit = NETDM_MAX_HANDLED_REQUESTS
	var/last_ack_id = null
	var/list/last_ack_error = null
	var/last_clock_tick = -1
	/// Поправка к тику проекта, если Host пережил перезапуск мира и его часы уже впереди.
	var/clock_offset = 0
	var/awaiting_clock_sync = FALSE
	var/last_poll_count = 0
	var/last_resync_reason = null
	var/last_error_text = null

	var/nodes_created = 0
	var/services_registered = 0
	var/requests_sent = 0
	var/handlers_invoked = 0
	var/handler_responses_sent = 0
	var/dropped_handler_responses = 0
	var/snapshots_committed = 0

/datum/controller/subsystem/netdm/Initialize(start_timeofday)
	. = ..()
	bridge = new /datum/netdm_bridge
	net = new /datum/ssnetdm(bridge)
	net.set_handler(list(src, PROC_REF(handle_handler_invoke)))
	load_runtime_config()
	if(auto_enable && netdm_native_available())
		if(!enable_bridge())
			log_world("NetDM: не удалось запустить нативный мост ([last_error_text]).")
	return .

/datum/controller/subsystem/netdm/Shutdown()
	disable_bridge()
	net = null
	bridge = null

/datum/controller/subsystem/netdm/Destroy()
	disable_bridge()
	net = null
	bridge = null
	return ..()

/datum/controller/subsystem/netdm/stat_entry(msg)
	var/state = !enabled ? "disabled" : (connected ? (synchronized ? "ready" : "sync") : "offline")
	msg = "N:[state] nodes:[length(nodes)] links:[length(links)] services:[length(services)] req:[length(active_requests)] ops:[length(pending_mutations)]"
	return ..()

/datum/controller/subsystem/netdm/proc/load_runtime_config()
	var/env_server_id = world.GetConfig("env", "NETDM_SERVER_ID")
	server_id = istext(env_server_id) && length(env_server_id) ? env_server_id : "bluemoon"
	server_id = copytext(server_id, 1, 65)
	var/env_disable = world.GetConfig("env", "NETDM_DISABLE")
	if(istext(env_disable) && (env_disable == "1" || lowertext(env_disable) == "true"))
		auto_enable = FALSE
	var/env_epoch = world.GetConfig("env", "NETDM_ROUND_EPOCH")
	var/epoch_value = isnum(env_epoch) ? env_epoch : (istext(env_epoch) ? text2num(env_epoch) : null)
	if(isnum(epoch_value) && epoch_value > 0)
		round_epoch = min(round(epoch_value), 2000000000)
	else
		round_epoch = rand(1, 1000000000)

/// Включает нативный мост и разрешает автозапуск после перезагрузки подсистемы.
/datum/controller/subsystem/netdm/proc/enable_bridge()
	if(enabled)
		return TRUE
	if(!netdm_native_available())
		last_error_text = "native_library_missing"
		return FALSE
	if(!bridge)
		bridge = new /datum/netdm_bridge
	if(!net)
		net = new /datum/ssnetdm(bridge)
		net.set_handler(list(src, PROC_REF(handle_handler_invoke)))
	if(!net.initialize())
		last_error_text = "native_initialize_failed"
		return FALSE
	net.ack_events.Cut()
	auto_enable = TRUE
	enabled = TRUE
	connected = FALSE
	synchronized = FALSE
	active_host_epoch = null
	active_session_id = null
	active_round_epoch = null
	next_connect_attempt = 0
	last_ack_id = null
	last_ack_error = null
	last_clock_tick = -1
	clock_offset = 0
	awaiting_clock_sync = FALSE
	last_poll_count = 0
	reset_snapshot_state()
	pending_mutations.Cut()
	pending_handler_responses.Cut()
	handled_requests.Cut()
	handled_request_order.Cut()
	return TRUE

/// Останавливает мост, классифицирует незавершённые запросы и запрещает автоматический запуск.
/datum/controller/subsystem/netdm/proc/disable_bridge()
	if(net)
		net.stop()
		settle_remaining_requests("host_restarted", "bridge_disabled")
	enabled = FALSE
	auto_enable = FALSE
	connected = FALSE
	synchronized = FALSE
	active_host_epoch = null
	active_session_id = null
	active_round_epoch = null
	reset_snapshot_state()
	pending_mutations.Cut()
	pending_handler_responses.Cut()
	last_clock_tick = -1
	awaiting_clock_sync = FALSE
	next_connect_attempt = 0

/datum/controller/subsystem/netdm/proc/is_session_active()
	return bridge && bridge.connected && bridge.owner_fence && !isnull(active_session_id) && bridge.session_id == active_session_id && bridge.host_epoch == active_host_epoch

/datum/controller/subsystem/netdm/proc/is_ready()
	return enabled && connected && synchronized && !snapshot_active && !awaiting_clock_sync && is_session_active()

/datum/controller/subsystem/netdm/proc/status()
	return list(
		"enabled" = enabled,
		"connected" = connected,
		"synchronized" = synchronized,
		"server_id" = server_id,
		"round_epoch" = round_epoch,
		"host_epoch" = bridge?.host_epoch,
		"session_id" = bridge?.session_id,
		"nodes" = length(nodes),
		"links" = length(links),
		"services" = length(services),
		"active_requests" = length(active_requests),
		"pending_mutations" = length(pending_mutations),
		"handlers_invoked" = handlers_invoked,
		"handler_responses_sent" = handler_responses_sent,
		"snapshots_committed" = snapshots_committed,
		"last_resync_reason" = last_resync_reason,
		"last_error" = last_error_text)

/datum/controller/subsystem/netdm/proc/reset_snapshot_state()
	snapshot_active = FALSE
	snapshot_stage = "idle"
	snapshot_id = null
	snapshot_items = list()
	snapshot_index = 1
	snapshot_commit_id = null
	snapshot_retry_at = world.time

/// Локально отменяет текущую публикацию; незавершённые запросы будут классифицированы
/// при ближайшем старте нового снимка, вне контекста pump/callback.
/datum/controller/subsystem/netdm/proc/begin_resync(reason = "resync")
	synchronized = FALSE
	snapshot_dirty = TRUE
	last_resync_reason = reason
	reset_snapshot_state()
	pending_mutations.Cut()
	pending_handler_responses.Cut()
	last_clock_tick = -1
	awaiting_clock_sync = FALSE

/datum/controller/subsystem/netdm/proc/resynchronize(reason = "manual")
	if(!enabled || !bridge || !bridge.owner_fence)
		return FALSE
	begin_resync(reason)
	return TRUE

/datum/controller/subsystem/netdm/proc/is_active_node(datum/netdm_node_record/node)
	return !isnull(node) && istype(node, /datum/netdm_node_record) && !QDELETED(node) && nodes["[node.id]"] == node

/datum/controller/subsystem/netdm/proc/is_active_service(datum/netdm_service_record/service)
	return !isnull(service) && istype(service, /datum/netdm_service_record) && !QDELETED(service) && services["[service.id]"] == service

/datum/controller/subsystem/netdm/proc/is_active_link(datum/netdm_link_record/link)
	return !isnull(link) && istype(link, /datum/netdm_link_record) && !QDELETED(link) && links["[link.from_id]>[link.to_id]"] == link

/datum/controller/subsystem/netdm/proc/normalize_metadata(metadata)
	if(isnull(metadata))
		return null
	if(!istext(metadata))
		return null
	return length(metadata) > 4096 ? copytext(metadata, 1, 4097) : metadata

/datum/controller/subsystem/netdm/proc/normalize_interfaces(input)
	var/list/result = list()
	if(!islist(input))
		return result
	var/list/seen_ids = list()
	for(var/entry in input)
		if(length(result) >= 64)
			break
		if(!islist(entry))
			continue
		var/list/iface = normalize_interface(entry)
		if(!iface)
			continue
		var/id = iface["id"]
		if(seen_ids[id])
			continue
		seen_ids[id] = TRUE
		result += list(iface)
	return result

/datum/controller/subsystem/netdm/proc/normalize_interface(list/entry)
	var/interface_id = entry["id"]
	if(istext(interface_id))
		interface_id = text2num(interface_id)
	if(!isnum(interface_id) || interface_id <= 0)
		return null
	var/medium = entry["medium"]
	if(!istext(medium) || !length(medium) || length(medium) > 64)
		return null
	var/list/iface = list(
		"id" = num2text(round(interface_id)),
		"medium" = medium)
	var/attachment = entry["attachment"]
	if(istext(attachment) && length(attachment))
		iface["attachment"] = copytext(attachment, 1, 257)
	var/list/position = entry["position"]
	if(islist(position))
		var/x = position["x"]
		var/y = position["y"]
		var/z = position["z"]
		if(isnum(x) && isnum(y))
			iface["position"] = list("x" = round(x), "y" = round(y),
				"z" = isnum(z) ? round(z) : 0)
	else if(isnum(entry["x"]) && isnum(entry["y"]))
		iface["position"] = list("x" = round(entry["x"]), "y" = round(entry["y"]),
			"z" = isnum(entry["z"]) ? round(entry["z"]) : 0)
	iface["enabled"] = entry["enabled"] == FALSE || entry["enabled"] == 0 ? 0 : 1
	return iface

/datum/controller/subsystem/netdm/proc/copy_interfaces(input)
	var/list/copied = list()
	if(!islist(input))
		return copied
	for(var/entry in input)
		if(!islist(entry))
			continue
		var/list/interface_entry = entry
		copied += list(interface_entry.Copy())
	return copied

/datum/controller/subsystem/netdm/proc/node_descriptor(datum/netdm_node_record/node)
	var/list/descriptor = list(
		"nodeId" = "[node.id]",
		"generation" = "[node.generation]",
		"canForward" = node.can_forward ? 1 : 0,
		"interfaces" = copy_interfaces(node.interfaces))
	if(istext(node.metadata))
		descriptor["metadata"] = node.metadata
	return descriptor

/datum/controller/subsystem/netdm/proc/link_descriptor(datum/netdm_link_record/link)
	return list(
		"linkId" = "[link.id]",
		"source" = "[link.from_id]",
		"destination" = "[link.to_id]",
		"cost" = link.cost,
		"baseLatencyTicks" = link.base_latency_ticks,
		"bytesPerTick" = link.bytes_per_tick,
		"queueCapacityBytes" = link.queue_capacity_bytes,
		"generation" = "[link.generation]")

/datum/controller/subsystem/netdm/proc/queue_mutation(operation, list/payload)
	if(!synchronized || snapshot_active || !is_session_active())
		snapshot_dirty = TRUE
		return FALSE
	if(length(pending_mutations) >= max_pending_mutations)
		pending_mutations.Cut()
		snapshot_dirty = TRUE
		last_resync_reason = "mutation_queue_overflow"
		return FALSE
	pending_mutations += list(list("operation" = operation, "payload" = payload))
	return TRUE

/// Создаёт запись узла. Работает и без подключённого Host: состояние уйдёт первым снимком.
/datum/controller/subsystem/netdm/proc/create_node(can_forward = TRUE, metadata = null,
	interfaces = null, datum/weakref/owner_ref = null)
	// Предел соответствует maxSnapshotNodes контракта IPC v2.
	if(next_node_id > 16000000 || length(nodes) >= 65536)
		return null
	var/id = next_node_id++
	var/datum/netdm_node_record/node = new
	node.id = id
	node.can_forward = !!can_forward
	node.metadata = normalize_metadata(metadata)
	node.interfaces = normalize_interfaces(interfaces)
	node.owner_ref = owner_ref
	nodes["[id]"] = node
	nodes_created++
	queue_mutation("node.register", node_descriptor(node))
	return node

/// Обновляет описание существующего узла без смены поколения.
/datum/controller/subsystem/netdm/proc/update_node(datum/netdm_node_record/node,
	interfaces = null, can_forward = null, metadata = null)
	if(!is_active_node(node))
		return FALSE
	var/changed = FALSE
	if(!isnull(interfaces))
		node.interfaces = normalize_interfaces(interfaces)
		changed = TRUE
	if(!isnull(can_forward))
		node.can_forward = !!can_forward
		changed = TRUE
	if(!isnull(metadata))
		node.metadata = normalize_metadata(metadata)
		changed = TRUE
	if(!changed)
		return FALSE
	queue_mutation("node.update", node_descriptor(node))
	return TRUE

/datum/controller/subsystem/netdm/proc/drop_link_local(datum/netdm_link_record/link)
	if(!link)
		return
	var/key = "[link.from_id]>[link.to_id]"
	if(links[key] == link)
		links.Remove(key)
	qdel(link)

/datum/controller/subsystem/netdm/proc/drop_service_local(datum/netdm_service_record/service)
	if(!service)
		return
	if(services["[service.id]"] == service)
		services.Remove("[service.id]")
	qdel(service)

/// Снимает узел и принадлежащие ему связи/сервисы. Host удаляет их вместе с узлом.
/datum/controller/subsystem/netdm/proc/remove_node(datum/netdm_node_record/node)
	if(!is_active_node(node))
		return FALSE
	var/node_id = node.id
	for(var/key in services.Copy())
		var/datum/netdm_service_record/service = services[key]
		if(service && service.owner_id == node_id)
			drop_service_local(service)
	for(var/key in links.Copy())
		var/datum/netdm_link_record/link = links[key]
		if(link && (link.from_id == node_id || link.to_id == node_id))
			drop_link_local(link)
	nodes.Remove("[node_id]")
	queue_mutation("node.remove", list("id" = "[node_id]", "generation" = "[node.generation]"))
	qdel(node)
	return TRUE

/// Создаёт направленное звено от from_node к to_node.
/datum/controller/subsystem/netdm/proc/connect_nodes(datum/netdm_node_record/from_node,
	datum/netdm_node_record/to_node, cost = 1, base_latency_ticks = 1,
	bytes_per_tick = 64, queue_capacity_bytes = 4096)
	if(!is_active_node(from_node) || !is_active_node(to_node) || from_node == to_node)
		return null
	if(!isnum(cost) || cost < 1 || !isnum(base_latency_ticks) || base_latency_ticks < 0 || !isnum(bytes_per_tick) || bytes_per_tick < 1 || !isnum(queue_capacity_bytes) || queue_capacity_bytes < 1)
		return null
	cost = min(round(cost), 1000000000)
	base_latency_ticks = min(round(base_latency_ticks), 1000000000)
	bytes_per_tick = min(round(bytes_per_tick), 1000000000)
	queue_capacity_bytes = min(round(queue_capacity_bytes), 1000000000)
	var/key = "[from_node.id]>[to_node.id]"
	var/datum/netdm_link_record/link = links[key]
	if(link)
		if(link.cost == cost && link.base_latency_ticks == base_latency_ticks && link.bytes_per_tick == bytes_per_tick && link.queue_capacity_bytes == queue_capacity_bytes)
			return link
		link.cost = cost
		link.base_latency_ticks = base_latency_ticks
		link.bytes_per_tick = bytes_per_tick
		link.queue_capacity_bytes = queue_capacity_bytes
		link.generation++
		queue_mutation("topology.add_link", link_descriptor(link))
		return link
	// Предел соответствует maxSnapshotLinks контракта IPC v2.
	if(next_link_id > 16384000 || length(links) >= 262144)
		return null
	link = new
	link.id = next_link_id++
	link.from_id = from_node.id
	link.to_id = to_node.id
	link.cost = cost
	link.base_latency_ticks = base_latency_ticks
	link.bytes_per_tick = bytes_per_tick
	link.queue_capacity_bytes = queue_capacity_bytes
	links[key] = link
	queue_mutation("topology.add_link", link_descriptor(link))
	return link

/// Создаёт взаимные направленные звенья между двумя узлами.
/datum/controller/subsystem/netdm/proc/connect_pair(datum/netdm_node_record/first,
	datum/netdm_node_record/second, cost = 1, base_latency_ticks = 1,
	bytes_per_tick = 64, queue_capacity_bytes = 4096)
	if(!connect_nodes(first, second, cost, base_latency_ticks, bytes_per_tick, queue_capacity_bytes))
		return FALSE
	if(!connect_nodes(second, first, cost, base_latency_ticks, bytes_per_tick, queue_capacity_bytes))
		disconnect_nodes(first, second)
		return FALSE
	return TRUE

/datum/controller/subsystem/netdm/proc/disconnect_nodes(datum/netdm_node_record/from_node,
	datum/netdm_node_record/to_node)
	if(!is_active_node(from_node) || !is_active_node(to_node))
		return FALSE
	var/key = "[from_node.id]>[to_node.id]"
	var/datum/netdm_link_record/link = links[key]
	if(!link)
		return FALSE
	queue_mutation("topology.remove_link", list(
		"id" = "[link.id]",
		"generation" = "[link.generation]"))
	drop_link_local(link)
	return TRUE

/datum/controller/subsystem/netdm/proc/normalize_endpoints(endpoints)
	if(istext(endpoints))
		endpoints = splittext(endpoints, ",")
	if(!islist(endpoints))
		return null
	var/list/result = list()
	var/list/seen = list()
	for(var/entry in endpoints)
		if(!istext(entry))
			return null
		entry = trim(entry)
		if(!length(entry) || length(entry) > 128 || seen[entry])
			return null
		seen[entry] = TRUE
		result += entry
	if(!length(result) || length(result) > 64)
		return null
	return result

/datum/controller/subsystem/netdm/proc/callback_target_valid(target)
	if(isnull(target))
		return FALSE
	if(istype(target, /datum))
		var/datum/target_datum = target
		if(QDELETED(target_datum))
			return FALSE
	return TRUE

/datum/controller/subsystem/netdm/proc/is_callback_valid(callback)
	if(isnull(callback))
		return TRUE
	if(istype(callback, /datum/callback))
		var/datum/callback/callback_datum = callback
		return !QDELETED(callback_datum)
	if(islist(callback) && length(callback) >= 2)
		return callback_target_valid(callback[1])
	return FALSE

/datum/controller/subsystem/netdm/proc/invoke_callback(callback, list/event)
	if(isnull(callback))
		return null
	if(istype(callback, /datum/callback))
		var/datum/callback/callback_datum = callback
		if(QDELETED(callback_datum))
			return null
		return callback_datum.Invoke(event)
	if(islist(callback) && length(callback) >= 2 && callback_target_valid(callback[1]))
		return call(callback[1], callback[2])(event)
	return null

/datum/controller/subsystem/netdm/proc/normalize_handlers(list/endpoints, handlers)
	var/list/result = list()
	if(isnull(handlers))
		return result
	if(!islist(handlers))
		return null
	for(var/endpoint in handlers)
		if(!(endpoint in endpoints))
			return null
		var/callback = handlers[endpoint]
		if(isnull(callback))
			continue
		if(!is_callback_valid(callback))
			return null
		result[endpoint] = callback
	return result

/datum/controller/subsystem/netdm/proc/service_register_payload(datum/netdm_service_record/service)
	var/datum/netdm_node_record/owner = nodes["[service.owner_id]"]
	if(!owner)
		return null
	return list(
		"serviceId" = "[service.id]",
		"owner" = "[service.owner_id]",
		"nodeGeneration" = "[owner.generation]",
		"name" = service.name,
		"version" = service.version,
		"endpoints" = service.endpoints.Copy(),
		"generation" = "[service.generation]")

/datum/controller/subsystem/netdm/proc/service_descriptor(datum/netdm_service_record/service)
	var/datum/netdm_node_record/owner = nodes["[service.owner_id]"]
	if(!owner)
		return null
	return list(
		"serviceId" = "[service.id]",
		"owner" = "[service.owner_id]",
		"ownerNodeGeneration" = "[owner.generation]",
		"name" = service.name,
		"version" = service.version,
		"endpoints" = service.endpoints.Copy(),
		"generation" = "[service.generation]")

/**
 * Регистрирует сервис для узла-владельца.
 * handlers — ассоциативный список endpoint -> /datum/callback или list(target, PROC_REF(...)).
 */
/datum/controller/subsystem/netdm/proc/register_service(datum/netdm_node_record/owner,
	name, version, endpoints, handlers = null)
	if(!is_active_node(owner))
		return null
	if(!istext(name) || !length(name) || length(name) > 128 || !istext(version) || !length(version) || length(version) > 128)
		return null
	var/list/clean_endpoints = normalize_endpoints(endpoints)
	if(!clean_endpoints)
		return null
	var/owner_service_count = 0
	for(var/key in services)
		var/datum/netdm_service_record/existing = services[key]
		if(!existing)
			continue
		if(existing.owner_id == owner.id)
			owner_service_count++
			if(existing.name == name)
				return null
	if(owner_service_count >= 64)
		return null
	var/list/clean_handlers = normalize_handlers(clean_endpoints, handlers)
	if(isnull(clean_handlers))
		return null
	// Предел соответствует maxSnapshotServices контракта IPC v2.
	if(next_service_id > 16000000 || length(services) >= 65536)
		return null
	var/id = next_service_id++
	var/datum/netdm_service_record/service = new
	service.id = id
	service.owner_id = owner.id
	service.name = name
	service.version = version
	service.endpoints = clean_endpoints
	service.handlers = clean_handlers
	services["[id]"] = service
	services_registered++
	var/list/payload = service_register_payload(service)
	if(payload)
		queue_mutation("service.register", payload)
	return service

/datum/controller/subsystem/netdm/proc/set_service_handler(datum/netdm_service_record/service,
	endpoint, callback)
	if(!is_active_service(service) || !istext(endpoint) || !(endpoint in service.endpoints))
		return FALSE
	if(isnull(callback))
		service.handlers.Remove(endpoint)
		return TRUE
	if(!is_callback_valid(callback))
		return FALSE
	service.handlers[endpoint] = callback
	return TRUE

/// Меняет набор endpoint/версию сервиса и увеличивает поколение дескриптора.
/datum/controller/subsystem/netdm/proc/update_service(datum/netdm_service_record/service,
	endpoints, new_version = null)
	if(!is_active_service(service))
		return FALSE
	var/list/clean_endpoints = normalize_endpoints(endpoints)
	if(!clean_endpoints)
		return FALSE
	if(!isnull(new_version))
		if(!istext(new_version) || !length(new_version) || length(new_version) > 128)
			return FALSE
	else
		new_version = service.version
	var/old_generation = service.generation
	service.endpoints = clean_endpoints
	service.version = new_version
	for(var/endpoint in service.handlers.Copy())
		if(!(endpoint in clean_endpoints))
			service.handlers.Remove(endpoint)
	service.generation = old_generation + 1
	var/datum/netdm_node_record/owner = nodes["[service.owner_id]"]
	if(!owner)
		return FALSE
	queue_mutation("service.update", list(
		"serviceId" = "[service.id]",
		"owner" = "[service.owner_id]",
		"expectedGeneration" = "[old_generation]",
		"newGeneration" = "[service.generation]",
		"name" = service.name,
		"version" = service.version,
		"endpoints" = service.endpoints.Copy(),
		"generation" = "[service.generation]"))
	return TRUE

/datum/controller/subsystem/netdm/proc/remove_service(datum/netdm_service_record/service)
	if(!is_active_service(service))
		return FALSE
	queue_mutation("service.remove", list(
		"serviceId" = "[service.id]",
		"owner" = "[service.owner_id]",
		"generation" = "[service.generation]"))
	drop_service_local(service)
	return TRUE

/// Отправляет запрос по имени сервиса. Возвращает correlation ID после локальной постановки в очередь.
/datum/controller/subsystem/netdm/proc/send_request(datum/netdm_node_record/source,
	service_name, endpoint, list/payload = list(), callback = null, timeout_ticks = 600,
	ttl = 64, datum/netdm_node_record/owner = null)
	if(!is_ready() || !is_active_node(source))
		return null
	if(!istext(service_name) || !length(service_name) || length(service_name) > 128)
		return null
	if(!istext(endpoint) || !length(endpoint) || length(endpoint) > 128)
		return null
	if(!isnull(payload) && !islist(payload))
		return null
	if(!is_callback_valid(callback))
		return null
	if(!isnull(owner) && !is_active_node(owner))
		return null
	if(!isnum(timeout_ticks) || timeout_ticks <= 0)
		timeout_ticks = 600
	else
		timeout_ticks = min(round(timeout_ticks), 10000000)
	if(!isnum(ttl) || ttl < 1)
		ttl = 64
	else
		ttl = min(round(ttl), 65535)
	var/datum/netdm_request_record/record = new
	record.source_id = source.id
	record.source_generation = source.generation
	record.service_name = service_name
	record.owner_id = owner ? owner.id : null
	record.endpoint = endpoint
	record.callback = callback
	var/correlation = net.send_request(
		"[source.id]",
		service_name,
		endpoint,
		payload ? payload.Copy() : list(),
		list(src, PROC_REF(handle_request_completion)),
		timeout_ticks,
		ttl,
		"[source.generation]",
		owner ? owner.id : null)
	if(!correlation)
		qdel(record)
		return null
	record.correlation = correlation
	active_requests[correlation] = record
	requests_sent++
	return correlation

/// Отправляет запрос к зарегистрированному сервису, автоматически подставляя владельца.
/datum/controller/subsystem/netdm/proc/send_service_request(datum/netdm_node_record/source,
	datum/netdm_service_record/service, endpoint, list/payload = list(), callback = null,
	timeout_ticks = 600, ttl = 64)
	if(!is_active_service(service) || !(endpoint in service.endpoints))
		return null
	return send_request(source, service.name, endpoint, payload, callback, timeout_ticks,
		ttl, nodes["[service.owner_id]"])

/datum/controller/subsystem/netdm/proc/cancel_request(correlation, reason = "cancelled")
	if(!is_ready() || !istext(correlation) || !active_requests[correlation])
		return null
	return net.cancel_request(correlation, reason)

/datum/controller/subsystem/netdm/proc/reconcile()
	if(!enabled || !net)
		return null
	return net.reconcile()

/datum/controller/subsystem/netdm/proc/id_text(value)
	if(isnum(value))
		return num2text(round(value))
	if(istext(value))
		return value
	return null

/datum/controller/subsystem/netdm/proc/handle_request_completion(list/payload)
	if(!islist(payload))
		return
	var/correlation = payload["correlationId"]
	if(!istext(correlation))
		return
	var/datum/netdm_request_record/record = active_requests[correlation]
	if(!record)
		return
	active_requests.Remove(correlation)
	invoke_callback(record.callback, payload)
	qdel(record)

/datum/controller/subsystem/netdm/proc/settle_remaining_requests(failure, reason)
	for(var/correlation in active_requests.Copy())
		var/datum/netdm_request_record/record = active_requests[correlation]
		active_requests.Remove(correlation)
		if(!record)
			continue
		var/list/event = list(
			"correlationId" = correlation,
			"state" = "failed",
			"failure" = failure,
			"reason" = reason)
		invoke_callback(record.callback, event)
		qdel(record)

/datum/controller/subsystem/netdm/proc/remember_handled_request(request_key, applied, reason, payload)
	handled_requests[request_key] = list(
		"applied" = applied,
		"reason" = reason,
		"payload" = payload)
	handled_request_order += request_key
	while(length(handled_request_order) > handled_request_limit)
		var/oldest = handled_request_order[1]
		handled_request_order.Cut(1, 2)
		handled_requests.Remove(oldest)

/datum/controller/subsystem/netdm/proc/normalize_handler_result(result)
	if(isnull(result))
		return list("applied" = TRUE, "reason" = null, "payload" = null)
	if(islist(result))
		var/has_envelope = ("applied" in result) || ("reason" in result) || ("payload" in result)
		if(!has_envelope)
			return list("applied" = TRUE, "reason" = null, "payload" = result)
		var/applied = TRUE
		if("applied" in result)
			applied = !!result["applied"]
		var/reason = null
		if("reason" in result && istext(result["reason"]))
			reason = copytext(result["reason"], 1, 257)
		var/payload = null
		if("payload" in result)
			if(islist(result["payload"]))
				payload = result["payload"]
			else if(!isnull(result["payload"]))
				payload = list("value" = result["payload"])
		return list("applied" = applied, "reason" = reason, "payload" = payload)
	if(result == FALSE)
		return list("applied" = FALSE, "reason" = "rejected", "payload" = null)
	if(result == TRUE)
		return list("applied" = TRUE, "reason" = null, "payload" = null)
	if(istext(result))
		return list("applied" = FALSE, "reason" = copytext(result, 1, 257), "payload" = null)
	return list("applied" = !!result, "reason" = null, "payload" = null)

/datum/controller/subsystem/netdm/proc/submit_handler_response(request_id, node_id,
	node_generation, applied, reason, payload)
	if(is_ready() && net)
		var/id = net.handler_response(request_id, node_id, node_generation, applied, reason, payload)
		if(id)
			handler_responses_sent++
			return TRUE
	if(!enabled || !bridge || !bridge.owner_fence || !is_session_active())
		return FALSE
	if(length(pending_handler_responses) >= NETDM_MAX_HANDLER_RESPONSES)
		dropped_handler_responses++
		return FALSE
	pending_handler_responses += list(list(
		"request_id" = request_id,
		"node_id" = node_id,
		"node_generation" = node_generation,
		"applied" = applied,
		"reason" = reason,
		"payload" = payload))
	return FALSE

/datum/controller/subsystem/netdm/proc/flush_handler_responses()
	if(!length(pending_handler_responses) || !net)
		return
	var/list/remaining = list()
	var/blocked = FALSE
	for(var/list/entry as anything in pending_handler_responses)
		if(blocked)
			remaining += list(entry)
			continue
		var/id = net.handler_response(entry["request_id"], entry["node_id"],
			entry["node_generation"], entry["applied"], entry["reason"], entry["payload"])
		if(!id)
			remaining += list(entry)
			blocked = TRUE
		else
			handler_responses_sent++
	pending_handler_responses = remaining

/// Вызывается фасадом ssnetdm из pump в обычном DM-контексте.
/datum/controller/subsystem/netdm/proc/handle_handler_invoke(list/payload)
	if(!islist(payload))
		return
	var/request_id = payload["requestId"]
	var/request_key = id_text(request_id)
	var/node_id = id_text(payload["nodeId"])
	var/node_generation = id_text(payload["nodeGeneration"])
	var/endpoint = payload["endpoint"]
	if(isnull(request_key) || isnull(node_id) || isnull(node_generation) || !istext(endpoint))
		return
	var/list/cached = handled_requests[request_key]
	if(islist(cached))
		submit_handler_response(request_id, node_id, node_generation,
			cached["applied"], cached["reason"], cached["payload"])
		return

	var/service_id = id_text(payload["serviceId"])
	var/datum/netdm_service_record/service = service_id ? services[service_id] : null
	var/datum/netdm_node_record/owner = service ? nodes["[service.owner_id]"] : null
	var/list/normalized = null
	if(!service || !owner || "[service.owner_id]" != node_id || "[owner.generation]" != node_generation)
		normalized = list("applied" = FALSE, "reason" = "service_unavailable", "payload" = null)
	else if(payload["service"] != service.name)
		normalized = list("applied" = FALSE, "reason" = "service_mismatch", "payload" = null)
	else
		var/callback = service.handlers[endpoint]
		if(isnull(callback))
			normalized = list("applied" = FALSE, "reason" = "unknown_endpoint", "payload" = null)
		else
			var/list/context = payload.Copy()
			var/body = payload["body"]
			if(islist(body))
				var/list/body_list = body
				context["body"] = body_list.Copy()
			var/correlation = payload["correlationId"]
			var/datum/netdm_request_record/origin = istext(correlation) ? active_requests[correlation] : null
			if(origin)
				context["sourceNode"] = nodes["[origin.source_id]"]
				context["sourceNodeId"] = "[origin.source_id]"
				context["sourceGeneration"] = "[origin.source_generation]"
			else
				context["sourceNode"] = null
				context["sourceNodeId"] = null
				context["sourceGeneration"] = null
			handlers_invoked++
			var/result = invoke_callback(callback, context)
			normalized = normalize_handler_result(result)

	if(!islist(normalized))
		normalized = list("applied" = FALSE, "reason" = "handler_error", "payload" = null)
	var/applied = normalized["applied"]
	var/reason = normalized["reason"]
	var/response_payload = normalized["payload"]
	remember_handled_request(request_key, applied, reason, response_payload)
	submit_handler_response(request_id, node_id, node_generation, applied, reason, response_payload)

/datum/controller/subsystem/netdm/proc/process_wire_ack()
	if(!net)
		return
	if(!length(net.ack_events))
		return
	var/list/pending_acks = net.ack_events.Copy()
	net.ack_events.Cut()
	for(var/list/ack as anything in pending_acks)
		process_single_ack(ack)

/datum/controller/subsystem/netdm/proc/process_single_ack(list/ack)
	if(!islist(ack) || ack["kind"] == "error")
		return
	var/ack_id = ack["id"]
	if(isnull(ack_id) || ack_id == last_ack_id)
		return
	last_ack_id = ack_id
	var/operation = ack["operation"]
	if(ack["ok"] == TRUE)
		if(operation == "ping" && awaiting_clock_sync)
			var/list/ping_result = ack["result"]
			var/host_tick_raw = ping_result ? ping_result["gameTick"] : null
			var/host_tick = isnum(host_tick_raw) ? host_tick_raw : (istext(host_tick_raw) ? text2num(host_tick_raw) : null)
			if(isnum(host_tick) && host_tick >= 0)
				clock_offset = max(0, round(host_tick) - world.time + 1)
				awaiting_clock_sync = FALSE
				last_clock_tick = -1
				last_error_text = null
		if(operation == "snapshot.commit" && snapshot_commit_id && ack_id == snapshot_commit_id)
			finish_snapshot_success()
		return
	last_ack_error = ack
	if(operation == "snapshot.commit" && snapshot_commit_id && ack_id == snapshot_commit_id)
		finish_snapshot_failure()
		return
	if(operation == "snapshot.begin" || operation == "snapshot.item")
		if(snapshot_active)
			begin_resync("snapshot_item_failed")
			snapshot_retry_at = world.time + NETDM_SNAPSHOT_RETRY_DELAY
		return
	if(operation == "service.request" || operation == "handler.response")
		return
	if(operation == "clock.advance")
		last_error_text = "clock_advance_failed"
		if(ack["error"] == "non_monotonic_clock" && !awaiting_clock_sync && bridge)
			if(bridge.command("ping", list()))
				awaiting_clock_sync = TRUE
		return
	if(operation == "ping")
		if(awaiting_clock_sync)
			awaiting_clock_sync = FALSE
		return
	if(operation == "batch")
		if(synchronized)
			begin_resync("batch_ack_failed")
		return
	if(operation == "node.register" || operation == "node.update" || operation == "node.remove" || operation == "topology.add_link" || operation == "topology.remove_link" || operation == "service.register" || operation == "service.update" || operation == "service.remove")
		if(synchronized)
			begin_resync("live_mutation_failed")

/datum/controller/subsystem/netdm/proc/finish_snapshot_success()
	snapshot_active = FALSE
	snapshot_stage = "idle"
	snapshot_items = list()
	snapshot_index = 1
	snapshot_commit_id = null
	last_error_text = null
	if(snapshot_dirty)
		snapshot_retry_at = world.time
		return
	synchronized = TRUE
	snapshot_dirty = FALSE
	snapshot_retry_at = 0
	pending_mutations.Cut()
	last_clock_tick = -1
	snapshots_committed++

/datum/controller/subsystem/netdm/proc/finish_snapshot_failure()
	snapshot_active = FALSE
	snapshot_stage = "idle"
	snapshot_items = list()
	snapshot_index = 1
	snapshot_commit_id = null
	snapshot_dirty = TRUE
	snapshot_retry_at = world.time + NETDM_SNAPSHOT_RETRY_DELAY
	last_error_text = "snapshot_commit_failed"

/datum/controller/subsystem/netdm/proc/update_session_state()
	if(!bridge)
		return
	if(!bridge.connected)
		if(connected || !isnull(active_session_id))
			connected = FALSE
			synchronized = FALSE
			active_host_epoch = null
			active_session_id = null
			active_round_epoch = null
			snapshot_dirty = TRUE
			reset_snapshot_state()
			pending_mutations.Cut()
			pending_handler_responses.Cut()
			last_clock_tick = -1
			awaiting_clock_sync = FALSE
		return
	connected = TRUE
	if(bridge.owner_fence && bridge.host_epoch && bridge.session_id)
		if(active_host_epoch != bridge.host_epoch || active_session_id != bridge.session_id)
			active_host_epoch = bridge.host_epoch
			active_session_id = bridge.session_id
			active_round_epoch = bridge.round_epoch
			on_new_session()

/datum/controller/subsystem/netdm/proc/on_new_session()
	synchronized = FALSE
	snapshot_dirty = TRUE
	if(net)
		net.ack_events.Cut()
	reset_snapshot_state()
	pending_mutations.Cut()
	pending_handler_responses.Cut()
	handled_requests.Cut()
	handled_request_order.Cut()
	last_clock_tick = -1
	awaiting_clock_sync = FALSE
	if(net)
		net.settle_pending("uncertain_outcome", "session_replaced")
	settle_remaining_requests("uncertain_outcome", "session_replaced")

/datum/controller/subsystem/netdm/proc/start_snapshot()
	if(!enabled || !bridge || !bridge.owner_fence || isnull(active_session_id))
		return FALSE
	if(net && length(net.pending))
		net.settle_pending("uncertain_outcome", "resynchronizing")
	settle_remaining_requests("uncertain_outcome", "resynchronizing")
	snapshot_serial++
	snapshot_id = "bluemoon-[snapshot_serial]"
	snapshot_items = list()
	for(var/key in nodes)
		var/datum/netdm_node_record/node = nodes[key]
		if(!node || QDELETED(node))
			continue
		snapshot_items += list(list("kind" = "node", "item" = node_descriptor(node)))
	for(var/key in links)
		var/datum/netdm_link_record/link = links[key]
		if(!link || QDELETED(link))
			continue
		snapshot_items += list(list("kind" = "link", "item" = link_descriptor(link)))
	for(var/key in services)
		var/datum/netdm_service_record/service = services[key]
		if(!service || QDELETED(service))
			continue
		var/list/descriptor = service_descriptor(service)
		if(descriptor)
			snapshot_items += list(list("kind" = "service", "item" = descriptor))
	snapshot_index = 1
	snapshot_stage = "begin"
	snapshot_active = TRUE
	snapshot_commit_id = null
	snapshot_dirty = FALSE
	snapshot_retry_at = 0
	return TRUE

/datum/controller/subsystem/netdm/proc/drive_snapshot()
	if(!snapshot_active || !enabled || !bridge || !bridge.owner_fence)
		return FALSE
	if(snapshot_stage == "begin")
		if(!bridge.command("snapshot.begin", list("snapshotId" = snapshot_id)))
			return FALSE
		snapshot_stage = "items"
	if(snapshot_stage == "items")
		var/sent = 0
		while(snapshot_index <= length(snapshot_items) && sent < NETDM_SNAPSHOT_SEND_LIMIT)
			var/list/entry = snapshot_items[snapshot_index]
			if(!bridge.command("snapshot.item", list(
				"snapshotId" = snapshot_id,
				"kind" = entry["kind"],
				"item" = entry["item"])))
				return FALSE
			snapshot_index++
			sent++
			if(MC_TICK_CHECK)
				return TRUE
		if(snapshot_index <= length(snapshot_items))
			return TRUE
		snapshot_stage = "commit"
	if(snapshot_stage == "commit")
		var/id = bridge.command("snapshot.commit", list("snapshotId" = snapshot_id))
		if(!id)
			return FALSE
		snapshot_commit_id = id
		snapshot_stage = "waiting"
	return TRUE

/datum/controller/subsystem/netdm/proc/flush_mutations()
	if(!synchronized || snapshot_active || !length(pending_mutations) || !net)
		return FALSE
	var/count = min(length(pending_mutations), 64)
	var/list/batch = list()
	for(var/i = 1, i <= count, i++)
		batch += list(pending_mutations[i])
	pending_mutations.Cut(1, count + 1)
	var/id = net.send_batch(batch)
	if(id)
		return TRUE
	if(length(pending_mutations) + length(batch) > max_pending_mutations)
		pending_mutations.Cut()
		snapshot_dirty = TRUE
		last_resync_reason = "mutation_send_overflow"
		return FALSE
	pending_mutations = batch + pending_mutations
	return FALSE

/datum/controller/subsystem/netdm/fire(resumed = FALSE)
	if(!enabled || !bridge || !net)
		return
	last_poll_count = net.pump(NETDM_POLL_BUDGET)
	update_session_state()
	if(!enabled || !bridge)
		return
	process_wire_ack()
	if(!enabled || !bridge)
		return
	if(synchronized && snapshot_dirty)
		begin_resync(last_resync_reason ? last_resync_reason : "desired_state_changed")
	if(!bridge.connected)
		return
	if(!bridge.owner_fence)
		if(!bridge.handshake_request_id && world.time >= next_connect_attempt)
			if(bridge.negotiate(server_id, round_epoch))
				next_connect_attempt = 0
			else
				next_connect_attempt = world.time + 10
		return
	if(isnull(active_session_id))
		update_session_state()
		if(isnull(active_session_id))
			return
	if(snapshot_active)
		drive_snapshot()
		return
	if(!synchronized)
		if(world.time < snapshot_retry_at)
			return
		if(start_snapshot())
			drive_snapshot()
		return
	if(awaiting_clock_sync)
		return
	flush_handler_responses()
	if(!awaiting_clock_sync && world.time > last_clock_tick)
		var/clock_tick = max(0, round(world.time + clock_offset))
		var/clock_id = net.advance_clock(clock_tick)
		if(clock_id)
			last_clock_tick = world.time
	flush_mutations()

#undef NETDM_POLL_BUDGET
#undef NETDM_MAX_PENDING_MUTATIONS
#undef NETDM_MAX_HANDLER_RESPONSES
#undef NETDM_MAX_HANDLED_REQUESTS
#undef NETDM_SNAPSHOT_SEND_LIMIT
#undef NETDM_SNAPSHOT_RETRY_DELAY
