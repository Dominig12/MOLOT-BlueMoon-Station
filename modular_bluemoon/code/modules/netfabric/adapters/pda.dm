// Мессенджер ПДА. Узел устройства (modular_computer) является отправителем,
// узел программы-мессенджера — приёмником с ограниченными endpoint-ами.

/datum/computer_file/program/messenger/netfabric_anchor()
	if(istype(computer, /atom) && !QDELETED(computer))
		return computer
	return null

/datum/computer_file/program/messenger/proc/netfabric_ensure_nodes()
	netfabric_connect()
	if(istype(computer, /obj/item/modular_computer) && !QDELETED(computer))
		computer.netfabric_connect()

/datum/computer_file/program/messenger/netfabric_setup(datum/component/netfabric_node/node)
	node.add_endpoint(
		"list_contacts",
		CALLBACK(src, PROC_REF(netfabric_op_list_contacts)),
		NETFABRIC_ACCESS_PRIVATE,
		FALSE,
		"Видимые контакты мессенджера",
		CALLBACK(src, PROC_REF(netfabric_authorize_device)))
	node.add_endpoint(
		"list_chats",
		CALLBACK(src, PROC_REF(netfabric_op_list_chats)),
		NETFABRIC_ACCESS_PRIVATE,
		FALSE,
		"Список чатов мессенджера",
		CALLBACK(src, PROC_REF(netfabric_authorize_device)))
	node.add_endpoint(
		"get_chat",
		CALLBACK(src, PROC_REF(netfabric_op_get_chat)),
		NETFABRIC_ACCESS_PRIVATE,
		FALSE,
		"Последние сообщения выбранного чата",
		CALLBACK(src, PROC_REF(netfabric_authorize_device)))
	node.add_endpoint(
		"send_message",
		CALLBACK(src, PROC_REF(netfabric_op_send_message)),
		NETFABRIC_ACCESS_PRIVATE,
		TRUE,
		"Отправка сообщения выбранному контакту",
		CALLBACK(src, PROC_REF(netfabric_authorize_device)))
	return TRUE

/datum/computer_file/program/messenger/proc/netfabric_authorize_device(list/auth)
	var/datum/source_owner = auth["sourceOwner"]
	if(!istype(source_owner, /obj/item/modular_computer) || QDELETED(source_owner) || source_owner != computer)
		return "source_is_not_device"
	if(QDELETED(src) || !istype(computer, /obj/item/modular_computer) || QDELETED(computer) || !computer.enabled)
		return "device_unavailable"
	return null

/datum/computer_file/program/messenger/proc/netfabric_device_request(endpoint_name, data = list(),
	callback = null, idempotency_key = null)
	if(QDELETED(src) || !istype(computer, /obj/item/modular_computer) || QDELETED(computer))
		return null
	netfabric_ensure_nodes()
	if(!computer.netfabric_component())
		return null
	return computer.netfabric_send(src, endpoint_name, data, callback,
		NETFABRIC_DEFAULT_TIMEOUT_TICKS, NETFABRIC_DEFAULT_TTL, idempotency_key)

/datum/computer_file/program/messenger/proc/netfabric_request_contacts(callback = null)
	return netfabric_device_request("list_contacts", list(), callback)

/datum/computer_file/program/messenger/proc/netfabric_request_chats(callback = null)
	return netfabric_device_request("list_chats", list(), callback)

/datum/computer_file/program/messenger/proc/netfabric_request_chat(chat_ref, callback = null,
	limit = 20)
	return netfabric_device_request("get_chat", list("chat" = chat_ref, "limit" = limit), callback)

/datum/computer_file/program/messenger/proc/netfabric_request_send_message(target_ref, message,
	callback = null, idempotency_key = null)
	return netfabric_device_request("send_message", list(
		"target" = target_ref,
		"message" = message), callback, idempotency_key)

/datum/computer_file/program/messenger/proc/netfabric_resolve_recipient(target_ref)
	if(!istext(target_ref) || !length(target_ref) || length(target_ref) > NETFABRIC_MAX_ID_LENGTH)
		return null
	var/list/directory = get_messenger_directory(is_antag_training_atom(computer))
	var/found = FALSE
	for(var/list/entry as anything in directory)
		if(entry["ref"] == target_ref)
			found = TRUE
			break
	if(!found)
		return null
	var/datum/recipient_value = GLOB.pda_messengers[target_ref]
	if(!istype(recipient_value, /datum/computer_file/program/messenger))
		recipient_value = training_peer(target_ref)
	if(!istype(recipient_value, /datum/computer_file/program/messenger))
		return null
	var/datum/computer_file/program/messenger/target = recipient_value
	if(QDELETED(target) || !istype(target.computer, /obj/item/modular_computer) || QDELETED(target.computer))
		return null
	if(training_side_differs(target) || !target.sending_and_receiving)
		return null
	return target

/datum/computer_file/program/messenger/proc/netfabric_chat_summary(datum/pda_chat/chat)
	if(!istype(chat, /datum/pda_chat) || QDELETED(chat))
		return null
	var/datum/recipient = chat.recipient?.resolve()
	var/recipient_ref = null
	if(istype(recipient, /datum/computer_file/program/messenger))
		recipient_ref = REF(recipient)
	return list(
		"chat" = REF(chat),
		"recipient" = recipient_ref,
		"recipient_name" = chat.get_recipient_name(),
		"recipient_job" = chat.get_recipient_job(),
		"unread_messages" = chat.unread_messages,
		"blocked" = !!chat.blocked,
		"can_reply" = !!chat.can_reply,
		"message_count" = islist(chat.messages) ? length(chat.messages) : 0)

/datum/computer_file/program/messenger/proc/netfabric_op_list_contacts(list/context)
	if(QDELETED(src) || QDELETED(computer))
		return netfabric_reject("device_unavailable")
	var/list/directory = get_messenger_directory(is_antag_training_atom(computer))
	var/list/contacts = list()
	var/own_ref = REF(src)
	for(var/list/entry as anything in directory)
		if(!islist(entry) || entry["ref"] == own_ref)
			continue
		contacts += list(list(
			"ref" = entry["ref"],
			"name" = entry["name"],
			"job" = entry["job"]))
	sortTim(contacts, GLOBAL_PROC_REF(cmp_list_data_name))
	var/truncated = FALSE
	if(length(contacts) > NETFABRIC_MAX_PDA_CONTACTS)
		contacts.Cut(NETFABRIC_MAX_PDA_CONTACTS + 1)
		truncated = TRUE
	return list(
		"contacts" = contacts,
		"count" = length(contacts),
		"truncated" = truncated)

/datum/computer_file/program/messenger/proc/netfabric_op_list_chats(list/context)
	if(QDELETED(src) || QDELETED(computer))
		return netfabric_reject("device_unavailable")
	var/list/items = list()
	var/truncated = FALSE
	for(var/chat_ref in saved_chats)
		if(length(items) >= NETFABRIC_MAX_PDA_CHATS)
			truncated = TRUE
			break
		var/datum/chat_value = saved_chats[chat_ref]
		if(!istype(chat_value, /datum/pda_chat))
			continue
		var/datum/pda_chat/chat = chat_value
		var/list/summary = netfabric_chat_summary(chat)
		if(summary)
			items += list(summary)
	return list(
		"chats" = items,
		"count" = length(items),
		"truncated" = truncated)

/datum/computer_file/program/messenger/proc/netfabric_op_get_chat(list/context)
	if(QDELETED(src) || QDELETED(computer))
		return netfabric_reject("device_unavailable")
	var/list/data = context["data"]
	var/chat_ref = data["chat"]
	if(!istext(chat_ref) || !length(chat_ref) || length(chat_ref) > NETFABRIC_MAX_ID_LENGTH)
		return netfabric_reject("invalid_chat")
	var/datum/chat_value = saved_chats[chat_ref]
	if(!istype(chat_value, /datum/pda_chat) || QDELETED(chat_value))
		return netfabric_reject("unknown_chat")
	var/datum/pda_chat/chat = chat_value
	var/limit = netfabric_limit_from_data(data, 20, NETFABRIC_MAX_PDA_CHAT_MESSAGES)
	var/list/messages = list()
	if(islist(chat.messages))
		var/start_index = max(1, length(chat.messages) - limit + 1)
		for(var/index = start_index, index <= length(chat.messages), index++)
			var/datum/message_value = chat.messages[index]
			if(!istype(message_value, /datum/pda_message) || QDELETED(message_value))
				continue
			var/datum/pda_message/message = message_value
			messages += list(list(
				"message" = message.message,
				"outgoing" = !!message.outgoing,
				"timestamp" = message.timestamp,
				"everyone" = !!message.everyone,
				"has_photo" = !isnull(message.photo_name) && length(message.photo_name) > 0))
	var/list/result = netfabric_chat_summary(chat)
	result["messages"] = messages
	result["limit"] = limit
	return result

/datum/computer_file/program/messenger/proc/netfabric_op_send_message(list/context)
	if(QDELETED(src) || QDELETED(computer))
		return netfabric_reject("device_unavailable")
	if(!sending_and_receiving)
		return netfabric_reject("sending_disabled")
	var/list/data = context["data"]
	var/message = data["message"]
	if(!istext(message) || !length(message) || length(message) > NETFABRIC_MAX_PDA_MESSAGE_INPUT)
		return netfabric_reject("invalid_message")
	var/message_text = trim(message, NETFABRIC_MAX_PDA_MESSAGE_LENGTH)
	if(!istext(message_text) || !length(message_text))
		return netfabric_reject("invalid_message")
	var/target_ref = data["target"]
	var/datum/computer_file/program/messenger/target = netfabric_resolve_recipient(target_ref)
	if(!target)
		return netfabric_reject("target_unavailable")
	if(!istype(computer, /obj/item/modular_computer) || QDELETED(computer))
		return netfabric_reject("device_unavailable")
	if(!COOLDOWN_FINISHED(src, last_text))
		return netfabric_reject("cooldown")
	if(is_within_radio_jammer_range(computer))
		return netfabric_reject("network_unavailable")
	var/previous_viewing = viewing_messages_of
	var/previous_admin_photo = admin_photo_url
	var/previous_selected_image = selected_image
	admin_photo_url = null
	var/datum/picture/previous_picture = null
	var/obj/item/modular_computer/pda/pda_device = null
	if(istype(computer, /obj/item/modular_computer/pda))
		pda_device = computer
		previous_picture = pda_device.picture
		pda_device.picture = null
	var/sent = send_message(computer, message_text, list(target), FALSE)
	viewing_messages_of = previous_viewing
	admin_photo_url = previous_admin_photo
	selected_image = previous_selected_image
	if(pda_device)
		pda_device.picture = previous_picture
	if(!sent)
		return netfabric_reject("message_not_sent")
	var/datum/pda_chat/chat = find_chat_by_recipient(target_ref)
	return list(
		"sent" = TRUE,
		"target" = target_ref,
		"chat" = chat ? REF(chat) : null)

/obj/item/modular_computer/proc/netfabric_messenger()
	var/datum/computer_file/program/messenger/messenger = locate(/datum/computer_file/program/messenger) in get_all_files()
	return messenger

/obj/item/modular_computer/proc/netfabric_messenger_request(endpoint_name, data = list(),
	callback = null, idempotency_key = null)
	var/datum/computer_file/program/messenger/messenger = netfabric_messenger()
	if(!messenger)
		return null
	netfabric_connect()
	return messenger.netfabric_device_request(endpoint_name, data, callback, idempotency_key)
