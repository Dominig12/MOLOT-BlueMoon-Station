// Телефонные аппараты BlueMoon. Каждый аппарат является узлом: он умеет
// принимать вызов через собственный endpoint и отправлять запрос другому телефону.

/obj/structure/transmitter/netfabric_setup(datum/component/netfabric_node/node)
	node.add_endpoint(
		"get_status",
		CALLBACK(src, PROC_REF(netfabric_get_status)),
		NETFABRIC_ACCESS_TRUSTED,
		FALSE,
		"Состояние телефонной линии")
	node.add_endpoint(
		"list_phones",
		CALLBACK(src, PROC_REF(netfabric_op_list_phones)),
		NETFABRIC_ACCESS_PRIVATE,
		FALSE,
		"Достижимые телефонные аппараты",
		CALLBACK(src, PROC_REF(netfabric_authorize_self)))
	node.add_endpoint(
		"receive_call",
		CALLBACK(src, PROC_REF(netfabric_receive_call)),
		NETFABRIC_ACCESS_PRIVATE,
		TRUE,
		"Установка входящего вызова от телефона-источника",
		CALLBACK(src, PROC_REF(netfabric_authorize_peer_phone)))
	node.add_endpoint(
		"hang_up",
		CALLBACK(src, PROC_REF(netfabric_receive_hang_up)),
		NETFABRIC_ACCESS_PRIVATE,
		TRUE,
		"Завершение текущего вызова",
		CALLBACK(src, PROC_REF(netfabric_authorize_self_or_peer)))
	node.add_endpoint(
		"set_dnd",
		CALLBACK(src, PROC_REF(netfabric_apply_dnd)),
		NETFABRIC_ACCESS_PRIVATE,
		TRUE,
		"Переключение режима не беспокоить",
		CALLBACK(src, PROC_REF(netfabric_authorize_self)))
	return TRUE

/obj/structure/transmitter/proc/netfabric_authorize_self(list/auth)
	return auth["sourceOwner"] == src ? null : "forbidden_source"

/obj/structure/transmitter/proc/netfabric_authorize_peer_phone(list/auth)
	var/datum/source_owner = auth["sourceOwner"]
	if(!istype(source_owner, /obj/structure/transmitter) || QDELETED(source_owner))
		return "source_is_not_phone"
	return null

/obj/structure/transmitter/proc/netfabric_authorize_self_or_peer(list/auth)
	var/datum/source_owner = auth["sourceOwner"]
	if(!istype(source_owner, /obj/structure/transmitter) || QDELETED(source_owner))
		return "source_is_not_phone"
	if(source_owner == src || get_calling_phone() == source_owner)
		return null
	return "not_in_call"

/obj/structure/transmitter/proc/netfabric_status()
	var/call_state = "idle"
	var/peer_id = null
	var/obj/structure/transmitter/peer = get_calling_phone()
	if(istype(peer) && !QDELETED(peer))
		peer_id = peer.phone_id
		if(!isnull(outbound_call))
			call_state = "outbound"
		else if(!isnull(inbound_call))
			call_state = "inbound"
		else
			call_state = "connected"
	var/turf/location = get_turf(src)
	var/handset_raised = FALSE
	if(istype(attached_to) && !QDELETED(attached_to))
		handset_raised = !!attached_to.raised
	return list(
		"phone_id" = phone_id,
		"category" = phone_category,
		"enabled" = !!enabled,
		"dnd" = do_not_disturb,
		"dnd_enabled" = do_not_disturb == PHONE_DND_ON || do_not_disturb == PHONE_DND_FORCED,
		"dnd_locked" = do_not_disturb == PHONE_DND_FORCED || do_not_disturb == PHONE_DND_FORBIDDEN,
		"call_state" = call_state,
		"peer_id" = peer_id,
		"handset_present" = istype(attached_to, /obj/item/telephone),
		"handset_raised" = handset_raised,
		"sector" = location ? netfabric_sector_key(location.z) : null)

/obj/structure/transmitter/proc/netfabric_get_status(list/context)
	if(QDELETED(src))
		return netfabric_reject("phone_unavailable")
	return netfabric_status()

/obj/structure/transmitter/proc/netfabric_op_list_phones(list/context)
	if(QDELETED(src))
		return netfabric_reject("phone_unavailable")
	var/list/reachable = get_transmitters()
	var/list/ids = list()
	if(islist(reachable))
		for(var/reachable_id in reachable)
			if(reachable[reachable_id] == src)
				continue
			ids += reachable_id
	sortTim(ids, GLOBAL_PROC_REF(cmp_text_asc))
	var/list/items = list()
	var/truncated = FALSE
	for(var/reachable_id as anything in ids)
		if(length(items) >= NETFABRIC_MAX_PHONES)
			truncated = TRUE
			break
		var/datum/phone_value = reachable[reachable_id]
		if(!istype(phone_value, /obj/structure/transmitter) || QDELETED(phone_value))
			continue
		var/obj/structure/transmitter/target = phone_value
		items += list(list(
			"phone_id" = reachable_id,
			"category" = target.phone_category,
			"color" = target.phone_color))
	return list(
		"phones" = items,
		"count" = length(items),
		"truncated" = truncated)

/obj/structure/transmitter/proc/netfabric_receive_call(list/context)
	if(QDELETED(src))
		return netfabric_reject("phone_unavailable")
	var/datum/source_owner = context["sourceOwner"]
	if(!istype(source_owner, /obj/structure/transmitter))
		return netfabric_reject("source_is_not_phone")
	var/obj/structure/transmitter/calling_phone = source_owner
	if(QDELETED(calling_phone))
		return netfabric_reject("caller_unavailable")
	var/reason = calling_phone.call_block_reason(src)
	if(!isnull(reason))
		return netfabric_reject(reason)
	if(!calling_phone.start_call(src))
		return netfabric_reject("call_failed")
	var/list/result = netfabric_status()
	result["caller"] = calling_phone.phone_id
	return result

/obj/structure/transmitter/proc/netfabric_receive_hang_up(list/context)
	if(QDELETED(src))
		return netfabric_reject("phone_unavailable")
	var/in_call = !isnull(outbound_call) || !isnull(inbound_call)
	if(in_call)
		reset_call()
	return list(
		"hung_up" = in_call,
		"state" = netfabric_status())

/obj/structure/transmitter/proc/netfabric_apply_dnd(list/context)
	if(QDELETED(src))
		return netfabric_reject("phone_unavailable")
	var/list/data = context["data"]
	var/enabled = netfabric_bool_from_data(data, "enabled")
	if(isnull(enabled))
		return netfabric_reject("invalid_dnd")
	if(do_not_disturb == PHONE_DND_FORCED || do_not_disturb == PHONE_DND_FORBIDDEN)
		return netfabric_reject("dnd_locked")
	do_not_disturb = enabled ? PHONE_DND_ON : PHONE_DND_OFF
	return netfabric_status()

/obj/structure/transmitter/proc/netfabric_dial(obj/structure/transmitter/target,
	callback = null, idempotency_key = null)
	if(QDELETED(target) || target == src)
		return null
	return netfabric_send(target, "receive_call", list("phone_id" = phone_id), callback,
		NETFABRIC_DEFAULT_TIMEOUT_TICKS, NETFABRIC_DEFAULT_TTL, idempotency_key)

/obj/structure/transmitter/proc/netfabric_hang_up(callback = null, idempotency_key = null)
	var/obj/structure/transmitter/peer = get_calling_phone()
	var/obj/structure/transmitter/target = istype(peer) && !QDELETED(peer) ? peer : src
	return netfabric_send(target, "hang_up", list(), callback,
		NETFABRIC_DEFAULT_TIMEOUT_TICKS, NETFABRIC_DEFAULT_TTL, idempotency_key)

/obj/structure/transmitter/proc/netfabric_set_dnd(enabled, callback = null, idempotency_key = null)
	return netfabric_send(src, "set_dnd", list("enabled" = !!enabled), callback,
		NETFABRIC_DEFAULT_TIMEOUT_TICKS, NETFABRIC_DEFAULT_TTL, idempotency_key)

/obj/structure/transmitter/proc/netfabric_list_phones(callback = null)
	return netfabric_send(src, "list_phones", list(), callback)

/obj/structure/transmitter/proc/netfabric_request_status(obj/structure/transmitter/target,
	callback = null)
	if(QDELETED(target))
		return null
	return netfabric_send(target, "get_status", list(), callback)
