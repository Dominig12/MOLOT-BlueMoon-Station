// Телефонные аппараты BlueMoon. Каждый аппарат является узлом: он умеет
// принимать вызов через собственный endpoint и отправлять запрос другому телефону.

/obj/structure/transmitter/var/list/netfabric_phone_status
/obj/structure/transmitter/var/list/netfabric_phone_directory
/obj/structure/transmitter/var/netfabric_phone_status_serial = 0
/obj/structure/transmitter/var/netfabric_phone_status_pending_serial = 0
/obj/structure/transmitter/var/netfabric_phone_list_serial = 0
/obj/structure/transmitter/var/netfabric_phone_list_pending_serial = 0
/obj/structure/transmitter/var/netfabric_next_phone_refresh = 0
/obj/structure/transmitter/var/netfabric_phone_error = null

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
		"last_caller" = last_caller,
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
			"color" = target.phone_color,
			"phone_icon" = target.phone_icon))
	return list(
		"phones" = items,
		"count" = length(items),
		"truncated" = truncated)

/obj/structure/transmitter/proc/netfabric_request_phone_state(force = FALSE)
	if(QDELETED(src))
		return
	if(!force && world.time < netfabric_next_phone_refresh)
		return
	if(!force && (netfabric_phone_status_pending_serial || netfabric_phone_list_pending_serial))
		return
	netfabric_next_phone_refresh = world.time + NETFABRIC_PHONE_STATE_REFRESH
	if(force || !netfabric_phone_status_pending_serial)
		netfabric_phone_status_serial++
		var/status_serial = netfabric_phone_status_serial
		netfabric_phone_status_pending_serial = status_serial
		var/status_id = netfabric_send(
			src,
			"get_status",
			list(),
			CALLBACK(src, PROC_REF(netfabric_on_phone_status), status_serial),
			NETFABRIC_PHONE_STATE_TIMEOUT_TICKS,
			NETFABRIC_DEFAULT_TTL)
		if(!status_id)
			netfabric_phone_status_pending_serial = 0
			netfabric_phone_error = "request_send_failed"
	if(force || !netfabric_phone_list_pending_serial)
		netfabric_phone_list_serial++
		var/list_serial = netfabric_phone_list_serial
		netfabric_phone_list_pending_serial = list_serial
		var/list_id = netfabric_send(
			src,
			"list_phones",
			list(),
			CALLBACK(src, PROC_REF(netfabric_on_phone_list), list_serial),
			NETFABRIC_PHONE_STATE_TIMEOUT_TICKS,
			NETFABRIC_DEFAULT_TTL)
		if(!list_id)
			netfabric_phone_list_pending_serial = 0
			netfabric_phone_error = "request_send_failed"

/obj/structure/transmitter/proc/netfabric_on_phone_status(list/result, status_serial)
	if(QDELETED(src))
		return
	if(status_serial != netfabric_phone_status_pending_serial)
		return
	netfabric_phone_status_pending_serial = 0
	if(!islist(result) || !result["ok"])
		var/reason = islist(result) ? (result["reason"] || result["failure"]) : null
		netfabric_phone_error = istext(reason) ? reason : "request_failed"
		return
	var/list/data = result["data"]
	if(!islist(data) || data["phone_id"] != phone_id)
		netfabric_phone_error = "invalid_response"
		return
	netfabric_phone_status = data.Copy()
	netfabric_phone_error = null
	ui_update()

/obj/structure/transmitter/proc/netfabric_on_phone_list(list/result, list_serial)
	if(QDELETED(src))
		return
	if(list_serial != netfabric_phone_list_pending_serial)
		return
	netfabric_phone_list_pending_serial = 0
	if(!islist(result) || !result["ok"])
		var/reason = islist(result) ? (result["reason"] || result["failure"]) : null
		netfabric_phone_error = istext(reason) ? reason : "request_failed"
		return
	var/list/data = result["data"]
	var/list/phones = islist(data) ? data["phones"] : null
	if(!islist(phones))
		netfabric_phone_error = "invalid_response"
		return
	netfabric_phone_directory = phones.Copy()
	netfabric_phone_error = null
	ui_update()

/obj/structure/transmitter/proc/netfabric_phone_failure_text(reason)
	switch(reason)
		if("unavailable", "phone_unavailable", "caller_unavailable")
			return "Телефон недоступен."
		if("line_busy")
			return "Линия занята."
		if("network_mismatch")
			return "Телефон недоступен в вашей сети."
		if("no_route", "timeout", "unknown_service", "unknown_endpoint", "request_send_failed")
			return "Телефонная сеть недоступна."
	if(istext(reason) && length(reason))
		return "Не удалось выполнить телефонный запрос ([reason])."
	return "Не удалось выполнить телефонный запрос."

/obj/structure/transmitter/proc/netfabric_call_phone(mob/living/carbon/human/user,
	obj/structure/transmitter/target, calling_phone_id)
	if(QDELETED(src) || QDELETED(target) || !ishuman(user) || QDELETED(attached_to))
		return null
	user.put_in_hands(attached_to)
	to_chat(user, span_purple("[icon2html(src, user)] Dialing [calling_phone_id].."))
	playsound(get_turf(user), pick('modular_bluemoon/sound/machines/telephone/rtb_handset_1.ogg',
									'modular_bluemoon/sound/machines/telephone/rtb_handset_2.ogg',
									'modular_bluemoon/sound/machines/telephone/rtb_handset_3.ogg',
									'modular_bluemoon/sound/machines/telephone/rtb_handset_4.ogg',
									'modular_bluemoon/sound/machines/telephone/rtb_handset_5.ogg'), 100)
	var/idempotency_key = netfabric_safe_key("phone", "[REF(src)]|[calling_phone_id]|[world.time]|[rand(1,1000000)]")
	return netfabric_dial(
		target,
		CALLBACK(src, PROC_REF(netfabric_on_dial_result), WEAKREF(user), calling_phone_id),
		idempotency_key)

/obj/structure/transmitter/proc/netfabric_on_dial_result(list/result, datum/weakref/user_ref,
	calling_phone_id)
	if(QDELETED(src))
		return
	var/mob/living/carbon/human/user = user_ref?.resolve()
	if(QDELETED(user) || !ishuman(user))
		return
	if(!islist(result) || !result["ok"])
		var/reason = islist(result) ? (result["reason"] || result["failure"]) : null
		to_chat(user, span_purple("[icon2html(src, user)] [netfabric_phone_failure_text(reason)]"))
		if(reason == "line_busy")
			busy_loop.start()
		return
	to_chat(user, span_purple("[icon2html(src, user)] Вызов [calling_phone_id] инициирован."))
	netfabric_request_phone_state(TRUE)

/obj/structure/transmitter/proc/netfabric_toggle_dnd(mob/living/carbon/human/user)
	if(QDELETED(src) || !ishuman(user))
		return FALSE
	var/enabled = FALSE
	if(islist(netfabric_phone_status))
		enabled = !netfabric_phone_status["dnd_enabled"]
	else
		enabled = do_not_disturb == PHONE_DND_OFF
	var/idempotency_key = netfabric_safe_key("phone-dnd", "[REF(src)]|[world.time]|[rand(1,1000000)]")
	var/correlation = netfabric_set_dnd(
		enabled,
		CALLBACK(src, PROC_REF(netfabric_on_dnd_result), WEAKREF(user), enabled),
		idempotency_key)
	if(!correlation)
		var/failure_text = netfabric_phone_failure_text("request_send_failed")
		to_chat(user, span_purple("[icon2html(src, user)] [failure_text]"))
		return TRUE
	return TRUE

/obj/structure/transmitter/proc/netfabric_on_dnd_result(list/result, datum/weakref/user_ref,
	enabled)
	if(QDELETED(src))
		return
	var/mob/living/carbon/human/user = user_ref?.resolve()
	if(QDELETED(user) || !ishuman(user))
		return
	if(!islist(result) || !result["ok"])
		var/reason = islist(result) ? (result["reason"] || result["failure"]) : null
		to_chat(user, span_purple("[icon2html(src, user)] [netfabric_phone_failure_text(reason)]"))
		return
	to_chat(user, enabled ? span_warning("Режим «Не беспокоить» включён. Вы не будете получать входящие вызовы.") : span_notice("Режим «Не беспокоить» отключён. Вы снова можете принимать вызовы."))
	netfabric_request_phone_state(TRUE)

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
