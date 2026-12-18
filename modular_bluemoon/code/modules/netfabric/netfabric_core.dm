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

/proc/netfabric_sector_key(z)
	if(!isnum(z) || z <= 0)
		return null
	if(!isnull(SSmapping))
		var/list/z_levels = SSmapping.z_list
		if(islist(z_levels) && z <= length(z_levels))
			var/datum/space_level/level = z_levels[z]
			var/datum/space_grid/grid = SSmapping.space_grid
			if(istype(level, /datum/space_level) && istype(grid, /datum/space_grid))
				var/sector_value = grid.level_sectors[level]
				if(istype(sector_value, /datum/space_sector))
					var/datum/space_sector/sector = sector_value
					if(istext(sector.id) && length(sector.id))
						return sector.id
		var/list/connected = SSmapping.get_connected_levels(z)
		if(islist(connected) && length(connected))
			var/lowest_z = null
			for(var/level_z as anything in connected)
				if(!isnum(level_z))
					continue
				if(isnull(lowest_z) || level_z < lowest_z)
					lowest_z = level_z
			if(!isnull(lowest_z))
				return "z:[round(lowest_z)]"
	return "z:[round(z)]"

/proc/netfabric_trim_reason(reason, fallback = "rejected")
	if(!istext(reason) || !length(reason))
		reason = fallback
	return copytext(reason, 1, NETFABRIC_MAX_REASON_LENGTH + 1)

/proc/netfabric_limit_from_data(list/data, default_limit, max_limit)
	if(!islist(data) || !isnum(default_limit) || !isnum(max_limit) || max_limit < 1)
		return 1
	var/value = data["limit"]
	if(!isnum(value))
		return max(1, min(round(default_limit), round(max_limit)))
	return max(1, min(round(value), round(max_limit)))

/proc/netfabric_bool_from_data(list/data, key)
	if(!islist(data) || !(key in data))
		return null
	var/value = data[key]
	if(value == TRUE || value == 1)
		return TRUE
	if(value == FALSE || value == 0)
		return FALSE
	return null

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

/proc/netfabric_normalize_result(result)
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
