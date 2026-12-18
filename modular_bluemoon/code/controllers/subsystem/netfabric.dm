// Реестр прикладных сетевых провайдеров и фасад запросов поверх SSnetdm.
SUBSYSTEM_DEF(netfabric)
	name = "Network Fabric"
	init_order = INIT_ORDER_NETWORKS - 1
	flags = SS_NO_FIRE

	var/list/providers_by_id = list()
	var/list/providers_by_domain = list()
	var/list/providers_by_service = list()
	var/list/pending_requests = list()
	var/total_requests = 0
	var/completed_requests = 0
	var/rejected_requests = 0
	var/failed_requests = 0

/datum/controller/subsystem/netfabric/Initialize(start_timeofday)
	. = ..()
	var/datum/netfabric_provider/research_provider = new /datum/netfabric_provider/research
	if(!register_provider(research_provider))
		qdel(research_provider)
	var/datum/netfabric_provider/ntnet_provider = new /datum/netfabric_provider/ntnet
	if(!register_provider(ntnet_provider))
		qdel(ntnet_provider)
	return .

/datum/controller/subsystem/netfabric/Shutdown()
	for(var/id in providers_by_id.Copy())
		var/datum/netfabric_provider/provider = providers_by_id[id]
		if(provider)
			unregister_provider(provider)
	pending_requests.Cut()
	return ..()

/datum/controller/subsystem/netfabric/Destroy()
	for(var/id in providers_by_id.Copy())
		var/datum/netfabric_provider/provider = providers_by_id[id]
		if(provider)
			unregister_provider(provider)
	providers_by_id.Cut()
	providers_by_domain.Cut()
	providers_by_service.Cut()
	pending_requests.Cut()
	return ..()

/datum/controller/subsystem/netfabric/stat_entry(msg)
	msg = "providers:[length(providers_by_id)] pending:[length(pending_requests)] req:[total_requests]"
	return ..()

/datum/controller/subsystem/netfabric/proc/register_provider(datum/netfabric_provider/provider)
	if(!istype(provider) || provider.registered || QDELETED(provider))
		return FALSE
	if(!provider.configured)
		if(!provider.configure())
			return FALSE
		provider.configured = TRUE
	if(!netfabric_valid_identifier(provider.id))
		return FALSE
	if(!netfabric_valid_identifier(provider.domain, NETFABRIC_MAX_DOMAIN_LENGTH))
		return FALSE
	if(!netfabric_valid_identifier(provider.version, NETFABRIC_MAX_DOMAIN_LENGTH))
		return FALSE
	var/effective_name = provider.get_effective_service_name()
	if(!netfabric_valid_identifier(effective_name))
		return FALSE
	provider.service_name = effective_name
	if(providers_by_id[provider.id] || providers_by_service[provider.service_name])
		return FALSE
	if(!provider.activate())
		provider.deactivate()
		return FALSE
	provider.registered = TRUE
	providers_by_id[provider.id] = provider
	var/list/domain_providers = providers_by_domain[provider.domain]
	if(!islist(domain_providers))
		domain_providers = list()
		providers_by_domain[provider.domain] = domain_providers
	domain_providers[provider.id] = provider
	providers_by_service[provider.service_name] = provider
	return TRUE

/datum/controller/subsystem/netfabric/proc/forget_provider(datum/netfabric_provider/provider)
	if(!istype(provider))
		return FALSE
	if(providers_by_id[provider.id] == provider)
		providers_by_id.Remove(provider.id)
	if(providers_by_service[provider.service_name] == provider)
		providers_by_service.Remove(provider.service_name)
	var/list/domain_providers = providers_by_domain[provider.domain]
	if(islist(domain_providers))
		domain_providers.Remove(provider.id)
		if(!length(domain_providers))
			providers_by_domain.Remove(provider.domain)
	provider.registered = FALSE
	return TRUE

/datum/controller/subsystem/netfabric/proc/unregister_provider(provider_or_id)
	var/datum/netfabric_provider/provider = resolve_provider(provider_or_id)
	if(!provider)
		return FALSE
	provider.deactivate()
	forget_provider(provider)
	qdel(provider)
	return TRUE

/datum/controller/subsystem/netfabric/proc/resolve_provider(provider_or_id)
	if(istype(provider_or_id, /datum/netfabric_provider))
		var/datum/netfabric_provider/provider = provider_or_id
		return providers_by_id[provider.id] == provider ? provider : null
	if(istext(provider_or_id))
		return providers_by_id[provider_or_id]
	return null

/datum/controller/subsystem/netfabric/proc/get_provider(provider_id)
	return providers_by_id[provider_id]

/datum/controller/subsystem/netfabric/proc/get_provider_by_service(service_name)
	return providers_by_service[service_name]

/datum/controller/subsystem/netfabric/proc/get_providers(domain = null)
	if(isnull(domain))
		return providers_by_id.Copy()
	var/list/domain_providers = providers_by_domain[domain]
	return islist(domain_providers) ? domain_providers.Copy() : list()

/datum/controller/subsystem/netfabric/proc/attach_client(provider_or_id, datum/owner,
	metadata = null, interfaces = null, auto_link = TRUE, track_position = TRUE,
	medium = "wired", interface_enabled = TRUE)
	var/datum/netfabric_provider/provider = resolve_provider(provider_or_id)
	if(!provider)
		return null
	return provider.bind_owner(owner, metadata, interfaces, auto_link, track_position,
		medium, interface_enabled)

/datum/controller/subsystem/netfabric/proc/send_request(provider_or_id, source, endpoint,
	data = list(), callback = null, timeout_ticks = NETFABRIC_DEFAULT_TIMEOUT_TICKS,
	ttl = NETFABRIC_DEFAULT_TTL, idempotency_key = null)
	if(isnull(SSnetdm) || !SSnetdm.is_ready())
		return null
	var/datum/netfabric_provider/provider = resolve_provider(provider_or_id)
	if(!provider || !provider.service || !SSnetdm.is_active_service(provider.service))
		return null
	var/datum/netfabric_operation/operation = provider.operations[endpoint]
	if(!operation)
		return null
	var/datum/netdm_node_record/source_node = resolve_source_node(source)
	if(!source_node)
		return null
	var/list/envelope = netfabric_build_request(data, idempotency_key)
	if(!envelope)
		return null
	if(!isnull(callback) && !SSnetdm.is_callback_valid(callback))
		return null
	var/correlation = SSnetdm.send_service_request(
		source_node,
		provider.service,
		endpoint,
		envelope,
		list(src, PROC_REF(handle_request_completion)),
		timeout_ticks,
		ttl)
	if(!correlation)
		return null
	pending_requests[correlation] = list(
		"callback" = callback,
		"provider_id" = provider.id,
		"endpoint" = endpoint,
		"created" = world.time)
	total_requests++
	return correlation

/datum/controller/subsystem/netfabric/proc/detach_client(datum/netfabric_binding/binding)
	if(!istype(binding))
		return FALSE
	return binding.disconnect()

/datum/controller/subsystem/netfabric/proc/resolve_source_node(source)
	if(istype(source, /datum/netfabric_binding))
		var/datum/netfabric_binding/binding = source
		if(!binding.is_connected())
			return null
		return binding.node
	if(istype(source, /datum/netdm_node_record))
		var/datum/netdm_node_record/node = source
		return SSnetdm.is_active_node(node) ? node : null
	return null

/datum/controller/subsystem/netfabric/proc/cancel_request(correlation, reason = "cancelled")
	if(!istext(correlation) || !pending_requests[correlation] || isnull(SSnetdm))
		return null
	return SSnetdm.cancel_request(correlation, reason)

/datum/controller/subsystem/netfabric/proc/handle_request_completion(list/event)
	if(!islist(event))
		return
	var/correlation = event["correlationId"]
	if(!istext(correlation))
		return
	var/list/entry = pending_requests[correlation]
	if(!islist(entry))
		return
	pending_requests.Remove(correlation)
	var/state = event["state"]
	var/outcome = event["outcome"]
	var/failure = event["failure"]
	var/reason = event["reason"]
	var/ok = state == "completed" && outcome == "applied"
	if(ok)
		completed_requests++
	else if(state == "completed" && outcome == "rejected")
		rejected_requests++
	else
		failed_requests++
	var/body = event["body"]
	var/data = null
	if(islist(body) && body["v"] == NETFABRIC_ENVELOPE_VERSION && ("data" in body))
		data = body["data"]
	else if(!isnull(body))
		data = body
	var/list/result = list(
		"ok" = ok,
		"state" = state,
		"outcome" = outcome,
		"failure" = failure,
		"reason" = reason,
		"provider" = entry["provider_id"],
		"endpoint" = entry["endpoint"],
		"correlationId" = correlation,
		"requestId" = event["requestId"],
		"data" = data,
		"raw" = event)
	var/callback = entry["callback"]
	if(!isnull(callback) && !isnull(SSnetdm))
		SSnetdm.invoke_callback(callback, result)

/datum/controller/subsystem/netfabric/proc/status()
	return list(
		"providers" = length(providers_by_id),
		"pending_requests" = length(pending_requests),
		"total_requests" = total_requests,
		"completed_requests" = completed_requests,
		"rejected_requests" = rejected_requests,
		"failed_requests" = failed_requests)
