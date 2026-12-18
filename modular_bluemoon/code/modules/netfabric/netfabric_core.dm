// Общие проверки и протокольный конверт прикладного сетевого слоя.

/proc/netfabric_valid_identifier(value, max_length = NETFABRIC_MAX_ID_LENGTH)
	if(!istext(value) || !isnum(max_length) || max_length < 1)
		return FALSE
	var/value_length = length(value)
	if(!value_length || value_length > max_length)
		return FALSE
	for(var/index = 1, index <= value_length, index++)
		var/code = text2ascii(value, index)
		if((code >= 48 && code <= 57) || (code >= 65 && code <= 90) || (code >= 97 && code <= 122))
			continue
		if(code == 45 || code == 46 || code == 58 || code == 95)
			continue
		return FALSE
	return TRUE

/proc/netfabric_safe_key(prefix, raw_value)
	var/raw_text = istext(raw_value) ? raw_value : "[raw_value]"
	var/combined = "[prefix]:[raw_text]"
	if(netfabric_valid_identifier(combined, NETFABRIC_MAX_ID_LENGTH))
		return combined
	return "[prefix]:[copytext(md5(raw_text), 1, 17)]"

/proc/netfabric_trim_reason(reason, fallback = "rejected")
	if(!istext(reason) || !length(reason))
		reason = fallback
	return copytext(reason, 1, NETFABRIC_MAX_REASON_LENGTH + 1)

/proc/netfabric_payload_fingerprint(list/data)
	return md5(json_encode(islist(data) ? data : list()))

/proc/netfabric_wrap_payload(data)
	return list(
		"v" = NETFABRIC_ENVELOPE_VERSION,
		"data" = data)

/proc/netfabric_build_request(data = list(), idempotency_key = null)
	if(isnull(data))
		data = list()
	if(!islist(data))
		return null
	var/list/data_list = data
	var/list/envelope = list(
		"v" = NETFABRIC_ENVELOPE_VERSION,
		"data" = data_list.Copy())
	if(!isnull(idempotency_key))
		if(!netfabric_valid_identifier(idempotency_key, NETFABRIC_MAX_ID_LENGTH))
			return null
		envelope["idempotencyKey"] = idempotency_key
	return envelope

/proc/netfabric_parse_request(raw_body)
	if(!islist(raw_body))
		return list("ok" = FALSE, "reason" = "invalid_envelope")
	var/list/body = raw_body
	if(body["v"] != NETFABRIC_ENVELOPE_VERSION)
		return list("ok" = FALSE, "reason" = "unsupported_envelope_version")
	var/data = body["data"]
	if(!islist(data))
		return list("ok" = FALSE, "reason" = "invalid_envelope")
	var/idempotency_key = body["idempotencyKey"]
	if(!isnull(idempotency_key) && !netfabric_valid_identifier(idempotency_key, NETFABRIC_MAX_ID_LENGTH))
		return list("ok" = FALSE, "reason" = "invalid_idempotency_key")
	return list(
		"ok" = TRUE,
		"data" = data,
		"idempotencyKey" = idempotency_key)

/proc/netfabric_reject(reason, data = null)
	var/list/payload = null
	if(!isnull(data))
		payload = netfabric_wrap_payload(islist(data) ? data : list("value" = data))
	return list(
		"applied" = FALSE,
		"reason" = netfabric_trim_reason(reason),
		"payload" = payload)

/datum/netfabric_operation
	var/name
	var/handler
	var/access = NETFABRIC_ACCESS_TRUSTED
	var/mutating = FALSE
	var/description = ""

/datum/netfabric_operation/Destroy(force)
	handler = null
	return ..()
