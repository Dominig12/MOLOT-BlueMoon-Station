// Базовый контракт сетевого домена. Конкретные системы расширяют этот тип
// и описывают только свои операции, права и преобразование данных.
/datum/netfabric_provider
	var/id = ""
	var/domain = ""
	var/version = "1.0"
	var/service_name = ""
	var/description = ""
	var/active = FALSE
	var/registered = FALSE
	var/configured = FALSE
	var/datum/netdm_node_record/owner_node
	var/datum/netdm_service_record/service
	var/list/operations = list()
	var/list/bindings = list()
	var/client_link_cost = 1
	var/client_link_latency = 1
	var/client_link_bytes = 64
	var/client_link_queue = 4096
	var/idempotency_limit = NETFABRIC_MAX_IDEMPOTENCY_KEYS
	var/idempotency_ttl = NETFABRIC_IDEMPOTENCY_TTL
	var/list/idempotency_cache = list()
	var/list/idempotency_order = list()
	var/handled_requests = 0
	var/rejected_requests = 0
	var/idempotent_replays = 0

// Переопределяется адаптером для регистрации операций через add_operation().
/datum/netfabric_provider/proc/configure()
	return TRUE

/datum/netfabric_provider/proc/add_operation(endpoint, callback,
	access = NETFABRIC_ACCESS_TRUSTED, mutating = FALSE, description = "")
	if(active)
		return FALSE
	if(!netfabric_valid_identifier(endpoint, NETFABRIC_MAX_ID_LENGTH))
		return FALSE
	if(operations[endpoint])
		return FALSE
	if(length(operations) >= NETFABRIC_MAX_OPERATIONS)
		return FALSE
	if(access != NETFABRIC_ACCESS_PUBLIC && access != NETFABRIC_ACCESS_TRUSTED && access != NETFABRIC_ACCESS_PRIVATE)
		return FALSE
	if(isnull(SSnetdm) || !SSnetdm.is_callback_valid(callback))
		return FALSE
	var/datum/netfabric_operation/operation = new
	operation.name = endpoint
	operation.handler = callback
	operation.access = access
	operation.mutating = !!mutating
	operation.description = istext(description) ? copytext(description, 1, NETFABRIC_MAX_DESCRIPTION_LENGTH + 1) : ""
	operations[endpoint] = operation
	return TRUE

/datum/netfabric_provider/proc/get_effective_service_name()
	if(istext(service_name) && length(service_name))
		return service_name
	return "netfabric." + id

/datum/netfabric_provider/proc/get_hub_metadata()
	return copytext("netfabric:[domain]:[id]", 1, 4097)

/datum/netfabric_provider/proc/activate()
	if(active)
		return FALSE
	if(!length(operations) || isnull(SSnetdm))
		return FALSE
	owner_node = SSnetdm.create_node(TRUE, get_hub_metadata(), null, null)
	if(!owner_node)
		return FALSE
	var/list/endpoints = list()
	for(var/endpoint in operations)
		endpoints += endpoint
	var/list/handlers = list()
	var/callback = list(src, PROC_REF(dispatch_request))
	for(var/endpoint as anything in endpoints)
		handlers[endpoint] = callback
	service = SSnetdm.register_service(owner_node, get_effective_service_name(),
		version, endpoints, handlers)
	if(!service)
		SSnetdm.remove_node(owner_node)
		owner_node = null
		return FALSE
	active = TRUE
	return TRUE

/datum/netfabric_provider/proc/deactivate()
	for(var/key in bindings.Copy())
		var/datum/netfabric_binding/binding = bindings[key]
		if(binding)
			unbind_binding(binding)
	bindings.Cut()
	if(!isnull(SSnetdm))
		if(service)
			SSnetdm.remove_service(service)
		if(owner_node)
			SSnetdm.remove_node(owner_node)
	service = null
	owner_node = null
	active = FALSE
	for(var/endpoint in operations)
		var/datum/netfabric_operation/operation = operations[endpoint]
		if(operation)
			qdel(operation)
	operations.Cut()
	idempotency_cache.Cut()
	idempotency_order.Cut()
	return TRUE

/datum/netfabric_provider/proc/bind_owner(datum/owner, metadata = null, interfaces = null,
	auto_link = TRUE, track_position = TRUE, medium = "wired", interface_enabled = TRUE)
	if(!active || isnull(owner) || QDELETED(owner) || isnull(SSnetdm))
		return null
	if(!netfabric_valid_identifier(medium, NETFABRIC_MAX_DOMAIN_LENGTH))
		return null
	if(!isnull(metadata) && !istext(metadata))
		return null
	var/owner_key = REF(owner)
	var/datum/netfabric_binding/existing = bindings[owner_key]
	if(existing)
		if(existing.is_connected())
			return existing
		unbind_binding(existing)
	var/list/node_interfaces = interfaces
	if(isnull(node_interfaces) && istype(owner, /atom))
		node_interfaces = build_owner_interfaces(owner, medium, interface_enabled)
	var/node_metadata = (istext(metadata) && length(metadata)) ? metadata : "netfabric-client:[domain]"
	node_metadata = copytext(node_metadata, 1, 4097)
	var/datum/netdm_node_record/node = SSnetdm.create_node(TRUE, node_metadata, node_interfaces, WEAKREF(owner))
	if(!node)
		return null
	var/datum/netfabric_binding/binding = new
	binding.bind(src, owner, node, node_metadata, interfaces, track_position, medium, interface_enabled)
	bindings[owner_key] = binding
	if(auto_link && owner_node && !SSnetdm.connect_pair(node, owner_node,
		client_link_cost, client_link_latency, client_link_bytes, client_link_queue))
		bindings.Remove(owner_key)
		binding.release()
		SSnetdm.remove_node(node)
		qdel(binding)
		return null
	return binding

/datum/netfabric_provider/proc/build_owner_interfaces(atom/owner, medium, interface_enabled)
	var/list/iface = list(
		"id" = "1",
		"medium" = medium,
		"enabled" = interface_enabled ? 1 : 0)
	var/turf/location = get_turf(owner)
	if(location)
		iface["position"] = list("x" = location.x, "y" = location.y, "z" = location.z)
	return list(iface)

/datum/netfabric_provider/proc/unbind_binding(datum/netfabric_binding/binding)
	if(!istype(binding))
		return FALSE
	if(bindings[binding.owner_key] == binding)
		bindings.Remove(binding.owner_key)
	if(binding.node && !isnull(SSnetdm) && SSnetdm.is_active_node(binding.node))
		SSnetdm.remove_node(binding.node)
	binding.release()
	if(!QDELETED(binding))
		qdel(binding)
	return TRUE

/datum/netfabric_provider/proc/unbind_owner(datum/owner)
	if(isnull(owner))
		return FALSE
	var/datum/netfabric_binding/binding = bindings[REF(owner)]
	if(!binding)
		return FALSE
	return unbind_binding(binding)

/datum/netfabric_provider/proc/find_binding_for_context(list/context)
	var/datum/netdm_node_record/source_node = context["sourceNode"]
	var/source_id = context["sourceNodeId"]
	for(var/key in bindings)
		var/datum/netfabric_binding/binding = bindings[key]
		if(!binding || !binding.is_connected())
			continue
		if(istype(source_node, /datum/netdm_node_record) && binding.node == source_node)
			return binding
		if(istext(source_id) && "[binding.node.id]" == source_id)
			return binding
	return null

// Переопределяется адаптером, если его правила доступа сложнее уровня операции.
// null разрешает запрос, строка возвращает машинную причину отказа.
/datum/netfabric_provider/proc/authorize_request(list/context, list/request,
	datum/netfabric_operation/operation)
	if(operation.access == NETFABRIC_ACCESS_PUBLIC)
		return null
	if(operation.access == NETFABRIC_ACCESS_TRUSTED)
		return find_binding_for_context(context) ? null : "forbidden_source"
	return "forbidden"

/datum/netfabric_provider/proc/dispatch_request(list/context)
	if(!active || !islist(context))
		return netfabric_reject("provider_unavailable")
	var/endpoint = context["endpoint"]
	if(!istext(endpoint))
		return netfabric_reject("invalid_endpoint")
	var/datum/netfabric_operation/operation = operations[endpoint]
	if(!operation)
		return netfabric_reject("unknown_endpoint")
	var/list/parsed = netfabric_parse_request(context["body"])
	if(!parsed["ok"])
		return netfabric_reject(parsed["reason"])
	var/denial = authorize_request(context, parsed, operation)
	if(!isnull(denial))
		rejected_requests++
		return netfabric_reject(istext(denial) ? denial : "forbidden")
	var/idempotency_key = parsed["idempotencyKey"]
	var/cache_key = null
	var/fingerprint = null
	if(operation.mutating && istext(idempotency_key))
		cache_key = "[endpoint]|[idempotency_key]"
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
	handled_requests++
	var/result = SSnetdm.invoke_callback(operation.handler, call_context)
	var/list/normalized = normalize_result(result)
	if(!normalized["applied"])
		rejected_requests++
	if(cache_key)
		store_idempotency_result(cache_key, fingerprint, normalized)
	return normalized

/datum/netfabric_provider/proc/normalize_result(result)
	if(isnull(result))
		return list("applied" = TRUE, "reason" = null, "payload" = null)
	if(islist(result))
		if(("applied" in result) || ("reason" in result) || ("payload" in result))
			var/applied = ("applied" in result) ? !!result["applied"] : TRUE
			var/reason = null
			if("reason" in result && istext(result["reason"]))
				reason = netfabric_trim_reason(result["reason"])
			var/payload = null
			if("payload" in result && !isnull(result["payload"]))
				payload = islist(result["payload"]) ? result["payload"] : list("value" = result["payload"])
			return list("applied" = applied, "reason" = reason, "payload" = payload)
		return list("applied" = TRUE, "reason" = null, "payload" = netfabric_wrap_payload(result))
	if(result == FALSE)
		return netfabric_reject("rejected")
	if(result == TRUE)
		return list("applied" = TRUE, "reason" = null, "payload" = null)
	if(istext(result))
		return netfabric_reject(result)
	return list("applied" = TRUE, "reason" = null,
		"payload" = netfabric_wrap_payload(list("value" = result)))

/datum/netfabric_provider/proc/prune_idempotency_cache()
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

/datum/netfabric_provider/proc/store_idempotency_result(cache_key, fingerprint, list/result)
	if(!idempotency_limit)
		return
	prune_idempotency_cache()
	idempotency_cache[cache_key] = list(
		"fingerprint" = fingerprint,
		"result" = result.Copy(),
		"created" = world.time)
	idempotency_order += cache_key
	prune_idempotency_cache()

/datum/netfabric_provider/Destroy(force)
	deactivate()
	if(registered && !isnull(SSnetfabric))
		SSnetfabric.forget_provider(src)
	bindings = null
	operations = null
	idempotency_cache = null
	idempotency_order = null
	return ..()
