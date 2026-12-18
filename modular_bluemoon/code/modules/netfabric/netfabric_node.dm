// Универсальный сетевой узел-компонент. Он одинаково умеет принимать запросы
// через собственный сервис и отправлять их другому узлу через Host NetDM.
// Конкретные объекты регистрируют свои обработчики в netfabric_setup().

/datum/netfabric_endpoint
	var/name
	var/handler
	var/authorizer
	var/access = NETFABRIC_ACCESS_TRUSTED
	var/mutating = FALSE
	var/description = ""
	var/min_interval = 0
	var/last_invoked_at = 0

/datum/netfabric_endpoint/Destroy(force)
	handler = null
	authorizer = null
	return ..()

/datum/component/netfabric_node
	dupe_mode = COMPONENT_DUPE_UNIQUE

	var/datum/netdm_node_record/node
	var/datum/netdm_service_record/service
	var/list/datum/netfabric_endpoint/endpoints = list()
	var/datum/weakref/owner_ref
	var/datum/weakref/anchor_ref
	var/metadata
	var/medium = "wired"
	var/interface_enabled = TRUE
	var/auto_position = TRUE
	var/attachment
	var/sector_key = null
	var/anchor_move_registered = FALSE
	var/active = FALSE
	var/registered = FALSE
	var/setup_complete = FALSE
	var/idempotency_limit = NETFABRIC_MAX_IDEMPOTENCY_KEYS
	var/idempotency_ttl = NETFABRIC_IDEMPOTENCY_TTL
	var/list/idempotency_cache = list()
	var/list/idempotency_order = list()
	var/handled_requests = 0
	var/rejected_requests = 0
	var/idempotent_replays = 0

/datum/component/netfabric_node/Initialize(can_forward = TRUE, metadata = null, medium = "wired",
	interface_enabled = TRUE)
	if(isnull(parent) || isnull(SSnetdm))
		return COMPONENT_INCOMPATIBLE
	if(isnull(owner_ref))
		owner_ref = WEAKREF(parent)
	if(!netfabric_valid_identifier(medium, NETFABRIC_MAX_DOMAIN_LENGTH))
		return COMPONENT_INCOMPATIBLE
	if(!isnull(metadata) && !istext(metadata))
		return COMPONENT_INCOMPATIBLE
	src.medium = medium
	src.interface_enabled = !!interface_enabled
	if(isnull(metadata))
		var/datum/owner = get_owner()
		var/custom_metadata = owner?.netfabric_metadata()
		metadata = istext(custom_metadata) && length(custom_metadata) ? custom_metadata : "[parent.type]"
	src.metadata = copytext(metadata, 1, 4097)
	node = SSnetdm.create_node(can_forward, src.metadata, build_interfaces(), WEAKREF(parent))
	if(!node)
		return COMPONENT_INCOMPATIBLE
	active = TRUE
	var/setup_result = parent.netfabric_setup(src)
	if(!setup_result)
		shutdown_node()
		return COMPONENT_INCOMPATIBLE
	setup_complete = TRUE
	if(length(endpoints) && !sync_service())
		shutdown_node()
		return COMPONENT_INCOMPATIBLE
	registered = SSnetfabric.register_component(src)
	if(!registered)
		shutdown_node()
		return COMPONENT_INCOMPATIBLE
	SSnetfabric.mark_topology_dirty()
	return ..()

/datum/component/netfabric_node/RegisterWithParent()
	. = ..()
	sync_anchor()

/datum/component/netfabric_node/UnregisterFromParent()
	shutdown_node()
	return ..()

/datum/component/netfabric_node/Destroy(force)
	shutdown_node()
	metadata = null
	attachment = null
	idempotency_cache = null
	idempotency_order = null
	return ..()

/datum/component/netfabric_node/proc/shutdown_node()
	if(!active && !registered && isnull(node) && isnull(service) && !length(endpoints))
		return
	active = FALSE
	if(anchor_move_registered)
		var/atom/old_anchor = anchor_ref?.resolve()
		if(old_anchor && !QDELETED(old_anchor))
			UnregisterSignal(old_anchor, COMSIG_MOVABLE_MOVED)
		anchor_move_registered = FALSE
	anchor_ref = null
	if(registered && !isnull(SSnetfabric))
		SSnetfabric.unregister_component(src)
		registered = FALSE
	else if(node && !isnull(SSnetdm) && SSnetdm.is_active_node(node))
		SSnetdm.remove_node(node)
	node = null
	service = null
	for(var/endpoint_name in endpoints)
		var/datum/netfabric_endpoint/endpoint = endpoints[endpoint_name]
		if(endpoint)
			qdel(endpoint)
	endpoints.Cut()
	idempotency_cache?.Cut()
	idempotency_order?.Cut()

/datum/component/netfabric_node/proc/get_owner()
	var/datum/owner = owner_ref?.resolve()
	if(isnull(owner) || QDELETED(owner))
		return null
	return owner

/datum/component/netfabric_node/proc/get_anchor_atom()
	var/datum/owner = get_owner()
	if(!owner)
		return null
	var/datum/anchor = owner.netfabric_anchor()
	if(!istype(anchor, /atom) || QDELETED(anchor))
		return null
	return anchor

/datum/component/netfabric_node/proc/sync_anchor()
	var/atom/new_anchor = get_anchor_atom()
	var/atom/old_anchor = anchor_ref?.resolve()
	if(old_anchor == new_anchor)
		if(new_anchor && istype(new_anchor, /atom/movable) && !anchor_move_registered)
			RegisterSignal(new_anchor, COMSIG_MOVABLE_MOVED, PROC_REF(on_anchor_moved))
			anchor_move_registered = TRUE
		return FALSE
	if(anchor_move_registered)
		if(old_anchor && !QDELETED(old_anchor))
			UnregisterSignal(old_anchor, COMSIG_MOVABLE_MOVED)
		anchor_move_registered = FALSE
	anchor_ref = new_anchor ? WEAKREF(new_anchor) : null
	if(new_anchor && istype(new_anchor, /atom/movable))
		RegisterSignal(new_anchor, COMSIG_MOVABLE_MOVED, PROC_REF(on_anchor_moved))
		anchor_move_registered = TRUE
	if(active)
		refresh_interfaces()
	SSnetfabric?.mark_topology_dirty()
	return TRUE

/datum/component/netfabric_node/proc/on_anchor_moved(datum/source, atom/old_loc, direction, forced)
	SIGNAL_HANDLER
	if(!active || QDELETED(src))
		return
	refresh_interfaces()
	SSnetfabric.mark_topology_dirty()

/datum/component/netfabric_node/proc/get_sector_key()
	var/atom/anchor = get_anchor_atom()
	if(!anchor)
		return null
	var/turf/location = get_turf(anchor)
	if(!location)
		return null
	return netfabric_sector_key(location.z)

/datum/component/netfabric_node/proc/build_interfaces()
	var/list/iface = list(
		"id" = "1",
		"medium" = medium,
		"enabled" = interface_enabled ? 1 : 0)
	if(istext(attachment) && length(attachment))
		iface["attachment"] = copytext(attachment, 1, 257)
	if(auto_position)
		var/atom/anchor = get_anchor_atom()
		var/turf/location = anchor ? get_turf(anchor) : null
		if(location)
			iface["position"] = list("x" = location.x, "y" = location.y, "z" = location.z)
	return list(iface)

/datum/component/netfabric_node/proc/refresh_interfaces()
	if(!node || isnull(SSnetdm) || !SSnetdm.is_active_node(node))
		return FALSE
	return SSnetdm.update_node(node, interfaces = build_interfaces())

/datum/component/netfabric_node/proc/set_interface_enabled(enabled)
	interface_enabled = !!enabled
	refresh_interfaces()
	return TRUE

/datum/component/netfabric_node/proc/set_medium(new_medium)
	if(!netfabric_valid_identifier(new_medium, NETFABRIC_MAX_DOMAIN_LENGTH))
		return FALSE
	medium = new_medium
	refresh_interfaces()
	return TRUE

/datum/component/netfabric_node/proc/set_attachment(new_attachment)
	if(!isnull(new_attachment) && (!istext(new_attachment) || length(new_attachment) > 256))
		return FALSE
	attachment = new_attachment
	refresh_interfaces()
	return TRUE

/datum/component/netfabric_node/proc/set_auto_position(enabled, refresh = TRUE)
	auto_position = !!enabled
	if(refresh)
		refresh_interfaces()
	return TRUE

/datum/component/netfabric_node/proc/is_connected()
	if(!active || !registered || !node || isnull(SSnetdm))
		return FALSE
	if(!SSnetdm.is_active_node(node))
		return FALSE
	return SSnetfabric.get_component_for_node(node) == src

/datum/component/netfabric_node/proc/add_endpoint(endpoint_name, callback,
	access = NETFABRIC_ACCESS_TRUSTED, mutating = FALSE, description = "",
	authorizer = null, min_interval = 0)
	if(!netfabric_valid_identifier(endpoint_name, NETFABRIC_MAX_ID_LENGTH))
		return FALSE
	if(endpoints[endpoint_name] || length(endpoints) >= NETFABRIC_MAX_OPERATIONS)
		return FALSE
	if(access != NETFABRIC_ACCESS_PUBLIC && access != NETFABRIC_ACCESS_TRUSTED && access != NETFABRIC_ACCESS_PRIVATE)
		return FALSE
	if(isnull(SSnetdm) || !SSnetdm.is_callback_valid(callback))
		return FALSE
	if(!isnull(authorizer) && !SSnetdm.is_callback_valid(authorizer))
		return FALSE
	if(!isnum(min_interval) || min_interval < 0)
		return FALSE
	var/datum/netfabric_endpoint/endpoint = new
	endpoint.name = endpoint_name
	endpoint.handler = callback
	endpoint.authorizer = authorizer
	endpoint.access = access
	endpoint.mutating = !!mutating
	endpoint.description = istext(description) ? copytext(description, 1, NETFABRIC_MAX_DESCRIPTION_LENGTH + 1) : ""
	endpoint.min_interval = round(min_interval)
	endpoints[endpoint_name] = endpoint
	if(setup_complete && !sync_service())
		endpoints.Remove(endpoint_name)
		qdel(endpoint)
		return FALSE
	return TRUE

/datum/component/netfabric_node/proc/remove_endpoint(endpoint_name)
	var/datum/netfabric_endpoint/endpoint = endpoints[endpoint_name]
	if(!endpoint)
		return FALSE
	endpoints.Remove(endpoint_name)
	qdel(endpoint)
	if(setup_complete)
		return sync_service()
	return TRUE

/datum/component/netfabric_node/proc/sync_service()
	if(!node || !active)
		return FALSE
	var/list/endpoint_names = list()
	for(var/endpoint_name in endpoints)
		endpoint_names += endpoint_name
	if(!length(endpoint_names))
		if(service && !isnull(SSnetdm) && SSnetdm.is_active_service(service))
			SSnetdm.remove_service(service)
		service = null
		return TRUE
	if(service && !isnull(SSnetdm) && SSnetdm.is_active_service(service))
		if(!SSnetdm.update_service(service, endpoint_names, NETFABRIC_SERVICE_VERSION))
			return FALSE
		var/handler_callback = list(src, PROC_REF(dispatch_endpoint))
		for(var/endpoint_name as anything in endpoint_names)
			if(!SSnetdm.set_service_handler(service, endpoint_name, handler_callback))
				return FALSE
		return TRUE
	var/handler_callback = list(src, PROC_REF(dispatch_endpoint))
	var/list/handlers = list()
	for(var/endpoint_name as anything in endpoint_names)
		handlers[endpoint_name] = handler_callback
	service = SSnetdm.register_service(node, NETFABRIC_SERVICE_NAME, NETFABRIC_SERVICE_VERSION,
		endpoint_names, handlers)
	return !isnull(service)

/datum/component/netfabric_node/proc/send_request(target, endpoint_name, data = list(),
	callback = null, timeout_ticks = NETFABRIC_DEFAULT_TIMEOUT_TICKS,
	ttl = NETFABRIC_DEFAULT_TTL, idempotency_key = null)
	if(!is_connected())
		return null
	sync_anchor()
	if(!netfabric_valid_identifier(endpoint_name, NETFABRIC_MAX_ID_LENGTH))
		return null
	var/datum/component/netfabric_node/target_component = SSnetfabric.resolve_target_component(target)
	if(!target_component || !target_component.is_connected())
		return null
	if(!target_component.service || !SSnetdm.is_active_service(target_component.service))
		return null
	if(!(endpoint_name in target_component.endpoints))
		return null
	var/list/envelope = netfabric_build_request(data, idempotency_key)
	if(!envelope)
		return null
	if(!isnull(callback) && !SSnetdm.is_callback_valid(callback))
		return null
	return SSnetfabric.send_node_request(src, target_component, endpoint_name, envelope,
		callback, timeout_ticks, ttl)

/datum/component/netfabric_node/proc/dispatch_endpoint(list/context)
	if(!is_connected() || !islist(context))
		return netfabric_reject("node_unavailable")
	SSnetfabric.refresh_topology()
	var/endpoint_name = context["endpoint"]
	if(!istext(endpoint_name))
		return netfabric_reject("invalid_endpoint")
	var/datum/netfabric_endpoint/endpoint = endpoints[endpoint_name]
	if(!endpoint)
		return netfabric_reject("unknown_endpoint")
	var/list/parsed = netfabric_parse_request(context["body"])
	if(!parsed["ok"])
		return netfabric_reject(parsed["reason"])
	var/datum/netdm_node_record/source_node = context["sourceNode"]
	var/datum/source_owner = null
	if(istype(source_node, /datum/netdm_node_record))
		source_owner = source_node.owner_ref?.resolve()
	var/denial = authorize_endpoint(endpoint, context, parsed["data"], source_node, source_owner)
	if(!isnull(denial))
		rejected_requests++
		return netfabric_reject(istext(denial) ? denial : "forbidden")
	if(endpoint.min_interval > 0 && world.time - endpoint.last_invoked_at < endpoint.min_interval)
		rejected_requests++
		return netfabric_reject("rate_limited")
	endpoint.last_invoked_at = world.time
	var/idempotency_key = parsed["idempotencyKey"]
	var/cache_key = null
	var/fingerprint = null
	if(endpoint.mutating && istext(idempotency_key))
		cache_key = "[endpoint_name]|[idempotency_key]"
		prune_idempotency_cache()
		var/list/cached = idempotency_cache[cache_key]
		if(islist(cached))
			if(cached["fingerprint"] != netfabric_payload_fingerprint(parsed["data"]))
				rejected_requests++
				return netfabric_reject("idempotency_conflict")
			idempotent_replays++
			var/list/cached_result = cached["result"]
			if(!islist(cached_result))
				return netfabric_reject("idempotency_cache_corrupt")
			return cached_result.Copy()
		fingerprint = netfabric_payload_fingerprint(parsed["data"])
	var/list/call_context = context.Copy()
	call_context["data"] = parsed["data"]
	call_context["idempotencyKey"] = idempotency_key
	call_context["receiver"] = get_owner()
	if(!isnull(source_owner))
		call_context["sourceOwner"] = source_owner
	handled_requests++
	var/result = SSnetdm.invoke_callback(endpoint.handler, call_context)
	var/list/normalized = netfabric_normalize_result(result)
	if(!normalized["applied"])
		rejected_requests++
	if(cache_key)
		store_idempotency_result(cache_key, fingerprint, normalized)
	return normalized

/datum/component/netfabric_node/proc/authorize_endpoint(datum/netfabric_endpoint/endpoint,
	list/context, list/data, datum/netdm_node_record/source_node, datum/source_owner)
	var/datum/component/netfabric_node/source_component = null
	if(istype(source_node, /datum/netdm_node_record))
		source_component = SSnetfabric.get_component_for_node(source_node)
	if(endpoint.access != NETFABRIC_ACCESS_PUBLIC)
		if(!source_component || !source_component.is_connected())
			return "forbidden_source"
	if(endpoint.access == NETFABRIC_ACCESS_PRIVATE && isnull(endpoint.authorizer))
		return "forbidden_source"
	if(!isnull(endpoint.authorizer))
		var/list/auth_context = list(
			"context" = context,
			"data" = data,
			"sourceNode" = source_node,
			"sourceOwner" = source_owner,
			"receiver" = get_owner(),
			"endpoint" = endpoint.name)
		var/verdict = SSnetdm.invoke_callback(endpoint.authorizer, auth_context)
		if(isnull(verdict) || verdict == TRUE)
			return null
		if(istext(verdict))
			return netfabric_trim_reason(verdict)
		return "forbidden"
	return null

/datum/component/netfabric_node/proc/prune_idempotency_cache()
	while(length(idempotency_order))
		var/oldest_key = idempotency_order[1]
		var/list/entry = idempotency_cache[oldest_key]
		if(islist(entry) && world.time - entry["created"] <= idempotency_ttl)
			break
		idempotency_order.Cut(1, 2)
		idempotency_cache.Remove(oldest_key)
	while(length(idempotency_order) > idempotency_limit)
		var/oldest_key = idempotency_order[1]
		idempotency_order.Cut(1, 2)
		idempotency_cache.Remove(oldest_key)

/datum/component/netfabric_node/proc/store_idempotency_result(cache_key, fingerprint, list/result)
	if(!idempotency_limit)
		return
	prune_idempotency_cache()
	idempotency_cache[cache_key] = list(
		"fingerprint" = fingerprint,
		"result" = result.Copy(),
		"created" = world.time)
	idempotency_order += cache_key
	prune_idempotency_cache()

// Контракт владельца узла. Переопределяется на конкретных игровых типах.
/datum/proc/netfabric_setup(datum/component/netfabric_node/node)
	return TRUE

/datum/proc/netfabric_anchor()
	if(istype(src, /atom))
		return src
	return null

/datum/proc/netfabric_metadata()
	return "[src.type]"

/datum/proc/netfabric_component()
	return GetComponent(/datum/component/netfabric_node)

/datum/proc/netfabric_connect(can_forward = TRUE, metadata = null, medium = "wired",
	interface_enabled = TRUE)
	var/datum/component/netfabric_node/existing = netfabric_component()
	if(existing)
		return existing
	return AddComponent(/datum/component/netfabric_node, can_forward, metadata, medium, interface_enabled)

/datum/proc/netfabric_disconnect()
	var/datum/component/netfabric_node/component = netfabric_component()
	if(!component)
		return FALSE
	qdel(component)
	return TRUE

/datum/proc/netfabric_send(target, endpoint_name, data = list(), callback = null,
	timeout_ticks = NETFABRIC_DEFAULT_TIMEOUT_TICKS, ttl = NETFABRIC_DEFAULT_TTL,
	idempotency_key = null)
	var/datum/component/netfabric_node/component = netfabric_component()
	if(!component)
		component = netfabric_connect()
	if(!component)
		return null
	return component.send_request(target, endpoint_name, data, callback, timeout_ticks, ttl,
		idempotency_key)
