// DM-адаптер локального IPC v2 моста NetDM.
// Нативная библиотека владеет ограниченными очередями и фреймингом, а этот датум —
// конвертом v2, handshake, бюджетом опроса и восстановлением сессии. Игровых правил здесь нет.
#ifndef NETDM_DLL
// Путь определяется один раз: call_ext берёт его на каждом кадре моста.
/var/__netdm_byond_dll
#define NETDM_DLL (__netdm_byond_dll || __detect_netdm_dll())
#endif

/proc/__detect_netdm_dll()
	if(world.system_type == UNIX)
		if(fexists("./netdm_byond.so"))
			return __netdm_byond_dll = "./netdm_byond.so"
		return __netdm_byond_dll = "netdm_byond.so"
	if(fexists("./netdm_byond.dll"))
		return __netdm_byond_dll = "./netdm_byond.dll"
	return __netdm_byond_dll = "netdm_byond.dll"

/proc/netdm_native_available()
	return fexists(NETDM_DLL)

/datum/netdm_bridge
	var/serial = 0
	var/ready = FALSE
	var/connected = FALSE
	var/protocol_major = NETDM_IPC2_PROTOCOL_MAJOR
	var/protocol_minor = NETDM_IPC2_PROTOCOL_MINOR
	var/host_epoch = null
	var/round_epoch = null
	var/session_id = null
	var/stream_id = null
	var/owner_fence = null
	var/command_sequence = 0
	var/handshake_request_id = null
	var/session_deadline = 0
	var/last_lost_responses = 0
	/// Ответы, отброшенные как принадлежащие другой эпохе или сессии.
	var/dropped = 0
	var/last_dropped = null
	var/last_error = null

/datum/netdm_bridge/proc/initialize()
	ready = (call_ext(NETDM_DLL, "netdm_init")() == "1")
	return ready

/datum/netdm_bridge/proc/stop()
	if(ready)
		call_ext(NETDM_DLL, "netdm_shutdown")()
	ready = FALSE
	connected = FALSE
	clear_session()

/datum/netdm_bridge/proc/clear_session()
	owner_fence = null
	host_epoch = null
	round_epoch = null
	session_id = null
	stream_id = null
	command_sequence = 0
	handshake_request_id = null
	session_deadline = 0

/// Вызывается после того, как pump увидел подключение. Для переподключения нужен
/// новый handshake и повторная публикация полного снимка со стороны игры.
/datum/netdm_bridge/proc/negotiate(server_id, round_epoch)
	if(!ready || !connected || owner_fence || handshake_request_id)
		return null
	return request(list(
		"op" = "hello",
		"protocolMajor" = protocol_major,
		"protocolMinor" = protocol_minor,
		"serverId" = server_id,
		"roundEpoch" = "[round_epoch]"))

/datum/netdm_bridge/proc/recover_session(reason)
	clear_session()
	connected = FALSE
	if(ready)
		call_ext(NETDM_DLL, "netdm_reconnect")()
	on_resync_required(reason)

/// Отправляет один ассоциативный JSON-объект. Возвращает локальный ID команды только
/// после постановки в нативную очередь; принятие Host и завершение — отдельные стадии.
/datum/netdm_bridge/proc/submit_fields(list/fields, op)
	serial = (serial % 16000000) + 1
	var/id = "dm-[serial]"
	fields["id"] = id
	if(call_ext(NETDM_DLL, "netdm_send")(json_encode(fields)) != "1")
		return null
	if(op == "hello")
		handshake_request_id = id
		session_deadline = world.time + 50
	else
		command_sequence++
	return id

/datum/netdm_bridge/proc/request(list/fields)
	if(!ready || !islist(fields))
		return null
	var/op = fields["op"]
	if(op == "hello")
		return submit_fields(fields, "hello")
	if(!owner_fence || !host_epoch || !session_id || handshake_request_id)
		return null
	if(command_sequence >= 16000000)
		recover_session("sequence_budget")
		return null
	var/list/payload = fields["payload"]
	if(!islist(payload))
		payload = list()
	var/list/envelope = list(
		"protocol" = "netdm-ipc",
		"version" = 2,
		"hostEpoch" = host_epoch,
		"roundEpoch" = round_epoch,
		"sessionId" = session_id,
		"streamId" = stream_id,
		"sequence" = num2text(command_sequence + 1),
		"operation" = op,
		"payload" = payload)
	if(istext(fields["correlationId"]))
		envelope["correlationId"] = fields["correlationId"]
	return submit_fields(envelope, op)

/datum/netdm_bridge/proc/command(operation, list/payload = list(), correlation_id = null)
	if(!istext(operation))
		return null
	var/list/fields = list("op" = operation, "payload" = payload)
	if(istext(correlation_id))
		fields["correlationId"] = correlation_id
	return request(fields)

/datum/netdm_bridge/proc/batch(list/commands)
	if(!ready || !owner_fence || !host_epoch || !session_id || handshake_request_id || !islist(commands) || !length(commands) || length(commands) > 64 || command_sequence >= 16000000)
		return null
	var/list/envelope = list(
		"protocol" = "netdm-ipc",
		"version" = 2,
		"hostEpoch" = host_epoch,
		"roundEpoch" = round_epoch,
		"sessionId" = session_id,
		"streamId" = stream_id,
		"sequence" = num2text(command_sequence + 1),
		"batch" = commands)
	return submit_fields(envelope, "batch")

/// Забирает готовые кадры ограниченными порциями. Callback здесь не вызываются:
/// фасад обрабатывает события в обычном контексте исполнения DM.
/datum/netdm_bridge/proc/pump(max_messages = 32)
	var/list/results = list()
	if(!ready)
		return results
	var/list/status = json_decode(call_ext(NETDM_DLL, "netdm_status")())
	if(islist(status))
		var/lost = status["lostResponses"]
		if(isnum(lost) && lost > last_lost_responses)
			last_lost_responses = lost
			recover_session("native_mailbox_overflow")
			return results
	if(handshake_request_id && world.time >= session_deadline)
		recover_session("session_timeout")
		return results
	var/bytes = 0
	for(var/i = 1, i <= min(max(max_messages, 1), 256), i++)
		if(bytes >= 16 * 1024)
			break
		var/raw = call_ext(NETDM_DLL, "netdm_poll")()
		if(!length(raw))
			break
		bytes += length(raw)
		var/list/message = json_decode(raw)
		if(!islist(message))
			continue
		if(message["bridge"] == "disconnected")
			connected = FALSE
			clear_session()
			results.Cut()
			on_connection_lost()
			continue
		if(message["bridge"] == "connected")
			connected = TRUE
			clear_session()
			results += list(message)
			continue

		var/hello_reply = handshake_request_id && message["id"] == handshake_request_id
		if(hello_reply)
			handshake_request_id = null
			var/list/session = message["session"]
			if(message["ok"] && islist(session) && session["protocolMajor"] == protocol_major && session["protocolMinor"] == protocol_minor && istext(session["ownerFence"]) && istext(session["hostEpoch"]) && istext(session["sessionId"]))
				owner_fence = session["ownerFence"]
				host_epoch = session["hostEpoch"]
				round_epoch = session["roundEpoch"]
				session_id = session["sessionId"]
				stream_id = message["streamId"] ? message["streamId"] : session["streamId"]
				last_error = null
			else
				last_error = message
			results += list(message)
			continue

		var/message_epoch = message["hostEpoch"]
		if(istext(host_epoch) && istext(message_epoch) && message_epoch != host_epoch)
			dropped++
			last_dropped = copytext(raw, 1, 240)
			continue
		var/message_stream = message["streamId"]
		if(istext(stream_id) && istext(message_stream) && message_stream != stream_id)
			dropped++
			last_dropped = copytext(raw, 1, 240)
			continue
		var/error = message["error"]
		if(error in list("sequence_mismatch", "stale_session", "owner_required", "invalid_json"))
			last_error = message
			recover_session(error)
			return results
		if(error)
			last_error = message
		results += list(message)
	return results

/// Переопредели в игровом адаптере, если для reconnect нужна локальная ресинхронизация.
/datum/netdm_bridge/proc/on_connection_lost()
	return

/datum/netdm_bridge/proc/on_resync_required(reason)
	return
