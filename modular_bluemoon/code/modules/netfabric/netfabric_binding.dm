// Связь игрового объекта с сетевым узлом провайдера.
// Привязка не хранит жёстких ссылок на владельца и провайдера.
/datum/netfabric_binding
	var/datum/weakref/owner_ref
	var/datum/weakref/provider_ref
	var/owner_key
	var/datum/netdm_node_record/node
	var/metadata
	var/medium = "wired"
	var/interface_enabled = TRUE
	var/auto_interfaces = FALSE
	var/track_position = FALSE
	var/static_interfaces = null
	var/signals_registered = FALSE
	var/move_signal_registered = FALSE

/datum/netfabric_binding/proc/bind(datum/netfabric_provider/provider, datum/owner,
	datum/netdm_node_record/node, metadata, interfaces, track_position = TRUE,
	medium = "wired", interface_enabled = TRUE)
	provider_ref = WEAKREF(provider)
	owner_ref = WEAKREF(owner)
	owner_key = REF(owner)
	src.node = node
	src.metadata = metadata
	src.track_position = !!track_position
	src.medium = medium
	src.interface_enabled = !!interface_enabled
	if(isnull(interfaces) && istype(owner, /atom))
		auto_interfaces = TRUE
		static_interfaces = build_automatic_interfaces()
	else
		auto_interfaces = FALSE
		static_interfaces = islist(interfaces) ? interfaces : list()
	RegisterSignal(owner, COMSIG_PARENT_QDELETING, PROC_REF(on_owner_qdeleting))
	signals_registered = TRUE
	if(track_position && auto_interfaces && istype(owner, /atom/movable))
		RegisterSignal(owner, COMSIG_MOVABLE_MOVED, PROC_REF(on_owner_moved))
		move_signal_registered = TRUE
	return TRUE

/datum/netfabric_binding/proc/get_owner()
	return owner_ref?.resolve()

/datum/netfabric_binding/proc/get_provider()
	var/datum/provider = provider_ref?.resolve()
	if(!istype(provider, /datum/netfabric_provider))
		return null
	return provider

/datum/netfabric_binding/proc/is_connected()
	if(isnull(node) || QDELETED(node) || isnull(SSnetdm))
		return FALSE
	return SSnetdm.is_active_node(node)

/datum/netfabric_binding/proc/build_automatic_interfaces()
	var/atom/owner_atom = get_owner()
	if(!istype(owner_atom))
		return list()
	var/list/iface = list(
		"id" = "1",
		"medium" = medium,
		"enabled" = interface_enabled ? 1 : 0)
	var/turf/location = get_turf(owner_atom)
	if(location)
		iface["position"] = list("x" = location.x, "y" = location.y, "z" = location.z)
	return list(iface)

/datum/netfabric_binding/proc/current_interfaces()
	if(auto_interfaces)
		return build_automatic_interfaces()
	return static_interfaces ? static_interfaces : list()

/datum/netfabric_binding/proc/refresh()
	if(!is_connected())
		return FALSE
	return SSnetdm.update_node(
		node,
		interfaces = auto_interfaces ? build_automatic_interfaces() : null,
		metadata = metadata)

/datum/netfabric_binding/proc/set_interface_enabled(enabled)
	interface_enabled = !!enabled
	if(!auto_interfaces)
		return FALSE
	return refresh()

/datum/netfabric_binding/proc/set_medium(new_medium)
	if(!netfabric_valid_identifier(new_medium, NETFABRIC_MAX_DOMAIN_LENGTH))
		return FALSE
	medium = new_medium
	if(!auto_interfaces)
		return TRUE
	return refresh()

/datum/netfabric_binding/proc/on_owner_moved(datum/source, atom/old_loc, direction, forced)
	SIGNAL_HANDLER
	if(!auto_interfaces || !is_connected())
		return
	SSnetdm.update_node(node, interfaces = build_automatic_interfaces())

/datum/netfabric_binding/proc/on_owner_qdeleting(datum/source)
	SIGNAL_HANDLER
	disconnect()

/datum/netfabric_binding/proc/request(endpoint, data = list(), callback = null,
	timeout_ticks = NETFABRIC_DEFAULT_TIMEOUT_TICKS, ttl = NETFABRIC_DEFAULT_TTL,
	idempotency_key = null)
	var/datum/netfabric_provider/provider = get_provider()
	if(!provider)
		return null
	return SSnetfabric.send_request(provider, src, endpoint, data, callback,
		timeout_ticks, ttl, idempotency_key)

/datum/netfabric_binding/proc/disconnect()
	var/datum/netfabric_provider/provider = get_provider()
	if(provider)
		provider.unbind_binding(src)
		return TRUE
	release()
	if(!QDELETED(src))
		qdel(src)
	return TRUE

/datum/netfabric_binding/proc/release()
	var/datum/owner = owner_ref?.resolve()
	if(owner)
		if(signals_registered)
			UnregisterSignal(owner, COMSIG_PARENT_QDELETING)
		if(move_signal_registered)
			UnregisterSignal(owner, COMSIG_MOVABLE_MOVED)
	signals_registered = FALSE
	move_signal_registered = FALSE
	owner_ref = null
	provider_ref = null
	owner_key = null
	node = null
	static_interfaces = null
	metadata = null

/datum/netfabric_binding/Destroy(force)
	var/datum/netfabric_provider/provider = get_provider()
	if(provider && provider.bindings[owner_key] == src)
		provider.bindings.Remove(owner_key)
	if(node && !isnull(SSnetdm) && SSnetdm.is_active_node(node))
		SSnetdm.remove_node(node)
	release()
	return ..()
