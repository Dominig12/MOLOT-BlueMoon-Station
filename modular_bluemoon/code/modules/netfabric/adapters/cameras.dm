// Камеры и устройства наблюдения. Сама камера принимает запросы на статус и
// ограниченный кадр, а консоли/SecurEye/ИИ являются отправителями-узлами.

/datum/proc/netfabric_camera_access(obj/machinery/camera/camera)
	return FALSE

/obj/machinery/computer/security/netfabric_camera_access(obj/machinery/camera/camera)
	if(QDELETED(camera) || !camera.netfabric_network_overlap(network))
		return FALSE
	if(camera.z != z && (is_away_level(z) || is_away_level(camera.z)))
		return FALSE
	return antag_training_camera_visible(camera, src)

/obj/machinery/computer/camera_advanced/netfabric_camera_access(obj/machinery/camera/camera)
	if(QDELETED(camera) || !camera.netfabric_network_overlap(networks))
		return FALSE
	if(length(z_lock) && !(camera.z in z_lock))
		return FALSE
	return antag_training_camera_visible(camera, src)

/obj/item/camera_bug/netfabric_camera_access(obj/machinery/camera/camera)
	var/turf/bug_turf = get_turf(src)
	if(QDELETED(camera) || !bug_turf || !camera.netfabric_network_overlap(network))
		return FALSE
	if(camera.z != bug_turf.z && (is_away_level(bug_turf.z) || is_away_level(camera.z)))
		return FALSE
	return antag_training_camera_visible(camera, src)

/datum/computer_file/program/secureye/netfabric_camera_access(obj/machinery/camera/camera)
	if(QDELETED(camera) || !istype(computer, /obj/item/modular_computer) || QDELETED(computer) || !computer.enabled)
		return FALSE
	if(!is_station_level(camera.z) || !camera.netfabric_network_overlap(network))
		return FALSE
	return antag_training_camera_visible(camera, computer)

/mob/living/silicon/ai/netfabric_camera_access(obj/machinery/camera/camera)
	if(QDELETED(camera) || !camera.netfabric_network_overlap(network))
		return FALSE
	return antag_training_camera_visible(camera, src)

/obj/machinery/camera/netfabric_setup(datum/component/netfabric_node/node)
	node.add_endpoint(
		"get_status",
		CALLBACK(src, PROC_REF(netfabric_get_status)),
		NETFABRIC_ACCESS_PRIVATE,
		FALSE,
		"Состояние и сети камеры",
		CALLBACK(src, PROC_REF(netfabric_authorize_view)))
	node.add_endpoint(
		"capture_frame",
		CALLBACK(src, PROC_REF(netfabric_capture_frame)),
		NETFABRIC_ACCESS_PRIVATE,
		FALSE,
		"Ограниченный кадр с камеры",
		CALLBACK(src, PROC_REF(netfabric_authorize_view)),
		NETFABRIC_CAMERA_FRAME_COOLDOWN)
	return TRUE

/obj/machinery/camera/proc/netfabric_authorize_view(list/auth)
	var/datum/source_owner = auth["sourceOwner"]
	if(!istype(source_owner) || !netfabric_source_allowed(source_owner))
		return "forbidden_source"
	return null

/obj/machinery/camera/proc/netfabric_network_overlap(list/networks)
	if(!islist(networks) || !islist(network))
		return FALSE
	for(var/network_name in networks)
		if(lowertext("[network_name]") in network)
			return TRUE
	return FALSE

/obj/machinery/camera/proc/netfabric_source_allowed(datum/source)
	if(QDELETED(src) || isnull(source) || QDELETED(source))
		return FALSE
	return source.netfabric_camera_access(src)

/obj/machinery/camera/proc/netfabric_get_status(list/context)
	if(QDELETED(src))
		return netfabric_reject("camera_unavailable")
	var/turf/location = get_turf(src)
	return list(
		"camera" = REF(src),
		"tag" = c_tag,
		"active" = can_use(),
		"status" = !!status,
		"xray" = isXRay(),
		"view_range" = view_range,
		"networks" = islist(network) ? network.Copy() : list(),
		"sector" = location ? netfabric_sector_key(location.z) : null)

/obj/machinery/camera/proc/netfabric_capture_frame(list/context)
	if(QDELETED(src))
		return netfabric_reject("camera_unavailable")
	if(!can_use())
		return netfabric_reject("camera_unavailable")
	var/turf/center = get_turf(src)
	if(!center)
		return netfabric_reject("camera_unavailable")
	var/list/data = context["data"]
	var/radius = NETFABRIC_CAMERA_DEFAULT_FRAME_RADIUS
	if(islist(data) && isnum(data["radius"]))
		radius = round(data["radius"])
	radius = clamp(radius, 1, NETFABRIC_CAMERA_MAX_FRAME_RADIUS)
	var/list/frame_turfs = list(center)
	for(var/turf/tile as anything in get_visible_turfs())
		if(tile == center)
			continue
		if(abs(tile.x - center.x) <= radius && abs(tile.y - center.y) <= radius)
			frame_turfs += tile
	var/psize = (radius * 2 + 1) * world.icon_size
	var/icon/frame = render_camera_frame(frame_turfs, center, psize, psize, TRUE, FALSE, FALSE)
	if(!frame)
		return netfabric_reject("frame_render_failed")
	var/encoded = icon2base64(frame)
	if(!istext(encoded) || !length(encoded))
		return netfabric_reject("frame_encode_failed")
	if(length(encoded) > NETFABRIC_MAX_IMAGE_BASE64)
		return netfabric_reject("frame_too_large")
	return list(
		"camera" = REF(src),
		"tag" = c_tag,
		"width" = psize,
		"height" = psize,
		"radius" = radius,
		"format" = "png",
		"image" = encoded,
		"captured_at" = world.time)

/obj/machinery/computer/security/proc/netfabric_request_camera_status(obj/machinery/camera/camera,
	callback = null)
	if(QDELETED(camera))
		return null
	return netfabric_send(camera, "get_status", list(), callback)

/obj/machinery/computer/security/proc/netfabric_request_camera_frame(obj/machinery/camera/camera,
	callback = null, radius = NETFABRIC_CAMERA_DEFAULT_FRAME_RADIUS)
	if(QDELETED(camera))
		return null
	radius = isnum(radius) ? clamp(round(radius), 1, NETFABRIC_CAMERA_MAX_FRAME_RADIUS) : NETFABRIC_CAMERA_DEFAULT_FRAME_RADIUS
	return netfabric_send(camera, "capture_frame", list("radius" = radius), callback)

/obj/machinery/computer/camera_advanced/proc/netfabric_request_camera_frame(obj/machinery/camera/camera,
	callback = null, radius = NETFABRIC_CAMERA_DEFAULT_FRAME_RADIUS)
	if(QDELETED(camera))
		return null
	radius = isnum(radius) ? clamp(round(radius), 1, NETFABRIC_CAMERA_MAX_FRAME_RADIUS) : NETFABRIC_CAMERA_DEFAULT_FRAME_RADIUS
	return netfabric_send(camera, "capture_frame", list("radius" = radius), callback)

/obj/item/camera_bug/proc/netfabric_request_camera_frame(obj/machinery/camera/camera,
	callback = null, radius = NETFABRIC_CAMERA_DEFAULT_FRAME_RADIUS)
	if(QDELETED(camera))
		return null
	radius = isnum(radius) ? clamp(round(radius), 1, NETFABRIC_CAMERA_MAX_FRAME_RADIUS) : NETFABRIC_CAMERA_DEFAULT_FRAME_RADIUS
	return netfabric_send(camera, "capture_frame", list("radius" = radius), callback)

/obj/item/camera_bug/proc/netfabric_request_camera_status(obj/machinery/camera/camera,
	callback = null)
	if(QDELETED(camera))
		return null
	return netfabric_send(camera, "get_status", list(), callback)

/datum/computer_file/program/secureye/proc/netfabric_request_camera_frame(obj/machinery/camera/camera,
	callback = null, radius = NETFABRIC_CAMERA_DEFAULT_FRAME_RADIUS)
	if(QDELETED(camera) || !istype(computer, /obj/item/modular_computer) || QDELETED(computer))
		return null
	radius = isnum(radius) ? clamp(round(radius), 1, NETFABRIC_CAMERA_MAX_FRAME_RADIUS) : NETFABRIC_CAMERA_DEFAULT_FRAME_RADIUS
	return netfabric_send(camera, "capture_frame", list("radius" = radius), callback)

/datum/computer_file/program/secureye/proc/netfabric_request_camera_status(obj/machinery/camera/camera,
	callback = null)
	if(QDELETED(camera))
		return null
	return netfabric_send(camera, "get_status", list(), callback)

/obj/machinery/computer/security/var/list/netfabric_camera_status
/obj/machinery/computer/security/var/list/netfabric_camera_frame
/obj/machinery/computer/security/var/netfabric_camera_status_serial = 0
/obj/machinery/computer/security/var/netfabric_camera_status_pending_serial = 0
/obj/machinery/computer/security/var/netfabric_camera_frame_serial = 0
/obj/machinery/computer/security/var/netfabric_camera_frame_pending_serial = 0
/obj/machinery/computer/security/var/netfabric_next_camera_refresh = 0
/obj/machinery/computer/security/var/netfabric_camera_selected_ref = null
/obj/machinery/computer/security/var/netfabric_camera_error = null

/obj/machinery/computer/security/proc/netfabric_camera_view_clear()
	netfabric_camera_status = null
	netfabric_camera_frame = null
	netfabric_camera_status_pending_serial = 0
	netfabric_camera_frame_pending_serial = 0
	netfabric_camera_selected_ref = null
	netfabric_next_camera_refresh = 0
	netfabric_camera_error = null

/obj/machinery/computer/security/proc/netfabric_camera_view_refresh(force = FALSE)
	if(QDELETED(src))
		return
	if(QDELETED(active_camera))
		netfabric_camera_view_clear()
		return
	var/target_ref = REF(active_camera)
	if(netfabric_camera_selected_ref != target_ref)
		netfabric_camera_status = null
		netfabric_camera_frame = null
		netfabric_camera_status_pending_serial = 0
		netfabric_camera_frame_pending_serial = 0
		netfabric_camera_selected_ref = target_ref
		netfabric_next_camera_refresh = 0
		netfabric_camera_error = null
		force = TRUE
	if(!force && world.time < netfabric_next_camera_refresh)
		return
	if(!force && (netfabric_camera_status_pending_serial || netfabric_camera_frame_pending_serial))
		return
	netfabric_next_camera_refresh = world.time + NETFABRIC_CAMERA_VIEW_REFRESH
	if(force || !netfabric_camera_status_pending_serial)
		netfabric_camera_status_serial++
		var/status_serial = netfabric_camera_status_serial
		netfabric_camera_status_pending_serial = status_serial
		if(!netfabric_request_camera_status(active_camera, CALLBACK(src, PROC_REF(netfabric_on_camera_status), status_serial, target_ref)))
			netfabric_camera_status_pending_serial = 0
	if(force || !netfabric_camera_frame_pending_serial)
		netfabric_camera_frame_serial++
		var/frame_serial = netfabric_camera_frame_serial
		netfabric_camera_frame_pending_serial = frame_serial
		if(!netfabric_request_camera_frame(active_camera, CALLBACK(src, PROC_REF(netfabric_on_camera_frame), frame_serial, target_ref)))
			netfabric_camera_frame_pending_serial = 0

/obj/machinery/computer/security/proc/netfabric_on_camera_status(list/result, status_serial, target_ref)
	if(QDELETED(src) || status_serial != netfabric_camera_status_pending_serial)
		return
	netfabric_camera_status_pending_serial = 0
	if(QDELETED(active_camera) || REF(active_camera) != target_ref || netfabric_camera_selected_ref != target_ref)
		return
	if(!islist(result) || !result["ok"])
		netfabric_camera_status = list("active" = FALSE)
		netfabric_camera_error = islist(result) ? (result["reason"] || result["failure"]) : "request_failed"
		ui_update()
		return
	var/list/data = result["data"]
	if(!islist(data) || data["camera"] != target_ref)
		netfabric_camera_status = list("active" = FALSE)
		netfabric_camera_error = "invalid_response"
		ui_update()
		return
	netfabric_camera_status = data.Copy()
	netfabric_camera_error = null
	ui_update()

/obj/machinery/computer/security/proc/netfabric_on_camera_frame(list/result, frame_serial, target_ref)
	if(QDELETED(src) || frame_serial != netfabric_camera_frame_pending_serial)
		return
	netfabric_camera_frame_pending_serial = 0
	if(QDELETED(active_camera) || REF(active_camera) != target_ref || netfabric_camera_selected_ref != target_ref)
		return
	if(!islist(result) || !result["ok"])
		netfabric_camera_frame = null
		netfabric_camera_error = islist(result) ? (result["reason"] || result["failure"]) : "request_failed"
		ui_update()
		return
	var/list/data = result["data"]
	var/encoded = islist(data) ? data["image"] : null
	if(!islist(data) || data["camera"] != target_ref || !istext(encoded) || length(encoded) > NETFABRIC_MAX_IMAGE_BASE64)
		netfabric_camera_frame = null
		netfabric_camera_error = "invalid_response"
		ui_update()
		return
	netfabric_camera_frame = data.Copy()
	netfabric_camera_error = null
	ui_update()

/obj/machinery/computer/security/proc/netfabric_camera_view_data()
	if(QDELETED(active_camera))
		return null
	var/list/status = netfabric_camera_status
	var/list/frame = netfabric_camera_frame
	return list(
		"name" = active_camera.c_tag,
		"status" = islist(status) ? status["active"] : null,
		"image" = islist(frame) ? frame["image"] : null,
		"width" = islist(frame) ? frame["width"] : null,
		"height" = islist(frame) ? frame["height"] : null,
		"loading" = !islist(frame))

/datum/computer_file/program/secureye/var/list/netfabric_camera_status
/datum/computer_file/program/secureye/var/list/netfabric_camera_frame
/datum/computer_file/program/secureye/var/netfabric_camera_status_serial = 0
/datum/computer_file/program/secureye/var/netfabric_camera_status_pending_serial = 0
/datum/computer_file/program/secureye/var/netfabric_camera_frame_serial = 0
/datum/computer_file/program/secureye/var/netfabric_camera_frame_pending_serial = 0
/datum/computer_file/program/secureye/var/netfabric_next_camera_refresh = 0
/datum/computer_file/program/secureye/var/netfabric_camera_selected_ref = null
/datum/computer_file/program/secureye/var/netfabric_camera_error = null

/datum/computer_file/program/secureye/proc/netfabric_camera_view_clear()
	netfabric_camera_status = null
	netfabric_camera_frame = null
	netfabric_camera_status_pending_serial = 0
	netfabric_camera_frame_pending_serial = 0
	netfabric_camera_selected_ref = null
	netfabric_next_camera_refresh = 0
	netfabric_camera_error = null

/datum/computer_file/program/secureye/proc/netfabric_camera_view_refresh(force = FALSE)
	if(QDELETED(src))
		return
	if(QDELETED(active_camera))
		netfabric_camera_view_clear()
		return
	var/target_ref = REF(active_camera)
	if(netfabric_camera_selected_ref != target_ref)
		netfabric_camera_status = null
		netfabric_camera_frame = null
		netfabric_camera_status_pending_serial = 0
		netfabric_camera_frame_pending_serial = 0
		netfabric_camera_selected_ref = target_ref
		netfabric_next_camera_refresh = 0
		netfabric_camera_error = null
		force = TRUE
	if(!force && world.time < netfabric_next_camera_refresh)
		return
	if(!force && (netfabric_camera_status_pending_serial || netfabric_camera_frame_pending_serial))
		return
	netfabric_next_camera_refresh = world.time + NETFABRIC_CAMERA_VIEW_REFRESH
	if(force || !netfabric_camera_status_pending_serial)
		netfabric_camera_status_serial++
		var/status_serial = netfabric_camera_status_serial
		netfabric_camera_status_pending_serial = status_serial
		if(!netfabric_request_camera_status(active_camera, CALLBACK(src, PROC_REF(netfabric_on_camera_status), status_serial, target_ref)))
			netfabric_camera_status_pending_serial = 0
	if(force || !netfabric_camera_frame_pending_serial)
		netfabric_camera_frame_serial++
		var/frame_serial = netfabric_camera_frame_serial
		netfabric_camera_frame_pending_serial = frame_serial
		if(!netfabric_request_camera_frame(active_camera, CALLBACK(src, PROC_REF(netfabric_on_camera_frame), frame_serial, target_ref)))
			netfabric_camera_frame_pending_serial = 0

/datum/computer_file/program/secureye/proc/netfabric_on_camera_status(list/result, status_serial, target_ref)
	if(QDELETED(src) || status_serial != netfabric_camera_status_pending_serial)
		return
	netfabric_camera_status_pending_serial = 0
	if(QDELETED(active_camera) || REF(active_camera) != target_ref || netfabric_camera_selected_ref != target_ref)
		return
	if(!islist(result) || !result["ok"])
		netfabric_camera_status = list("active" = FALSE)
		netfabric_camera_error = islist(result) ? (result["reason"] || result["failure"]) : "request_failed"
		ui_update()
		return
	var/list/data = result["data"]
	if(!islist(data) || data["camera"] != target_ref)
		netfabric_camera_status = list("active" = FALSE)
		netfabric_camera_error = "invalid_response"
		ui_update()
		return
	netfabric_camera_status = data.Copy()
	netfabric_camera_error = null
	ui_update()

/datum/computer_file/program/secureye/proc/netfabric_on_camera_frame(list/result, frame_serial, target_ref)
	if(QDELETED(src) || frame_serial != netfabric_camera_frame_pending_serial)
		return
	netfabric_camera_frame_pending_serial = 0
	if(QDELETED(active_camera) || REF(active_camera) != target_ref || netfabric_camera_selected_ref != target_ref)
		return
	if(!islist(result) || !result["ok"])
		netfabric_camera_frame = null
		netfabric_camera_error = islist(result) ? (result["reason"] || result["failure"]) : "request_failed"
		ui_update()
		return
	var/list/data = result["data"]
	var/encoded = islist(data) ? data["image"] : null
	if(!islist(data) || data["camera"] != target_ref || !istext(encoded) || length(encoded) > NETFABRIC_MAX_IMAGE_BASE64)
		netfabric_camera_frame = null
		netfabric_camera_error = "invalid_response"
		ui_update()
		return
	netfabric_camera_frame = data.Copy()
	netfabric_camera_error = null
	ui_update()

/datum/computer_file/program/secureye/proc/netfabric_camera_view_data()
	if(QDELETED(active_camera))
		return null
	var/list/status = netfabric_camera_status
	var/list/frame = netfabric_camera_frame
	return list(
		"name" = active_camera.c_tag,
		"status" = islist(status) ? status["active"] : null,
		"image" = islist(frame) ? frame["image"] : null,
		"width" = islist(frame) ? frame["width"] : null,
		"height" = islist(frame) ? frame["height"] : null,
		"loading" = !islist(frame))

/obj/item/camera_bug/var/list/netfabric_camera_status
/obj/item/camera_bug/var/list/netfabric_camera_frame
/obj/item/camera_bug/var/netfabric_camera_status_serial = 0
/obj/item/camera_bug/var/netfabric_camera_status_pending_serial = 0
/obj/item/camera_bug/var/netfabric_camera_frame_serial = 0
/obj/item/camera_bug/var/netfabric_camera_frame_pending_serial = 0
/obj/item/camera_bug/var/netfabric_next_camera_refresh = 0
/obj/item/camera_bug/var/netfabric_camera_selected_ref = null
/obj/item/camera_bug/var/netfabric_camera_error = null

/obj/item/camera_bug/proc/netfabric_camera_view_clear()
	netfabric_camera_status = null
	netfabric_camera_frame = null
	netfabric_camera_status_pending_serial = 0
	netfabric_camera_frame_pending_serial = 0
	netfabric_camera_selected_ref = null
	netfabric_next_camera_refresh = 0
	netfabric_camera_error = null

/obj/item/camera_bug/proc/netfabric_camera_view_refresh(force = FALSE)
	if(QDELETED(src))
		return
	if(QDELETED(active_camera))
		netfabric_camera_view_clear()
		return
	var/target_ref = REF(active_camera)
	if(netfabric_camera_selected_ref != target_ref)
		netfabric_camera_status = null
		netfabric_camera_frame = null
		netfabric_camera_status_pending_serial = 0
		netfabric_camera_frame_pending_serial = 0
		netfabric_camera_selected_ref = target_ref
		netfabric_next_camera_refresh = 0
		netfabric_camera_error = null
		force = TRUE
	if(!force && world.time < netfabric_next_camera_refresh)
		return
	if(!force && (netfabric_camera_status_pending_serial || netfabric_camera_frame_pending_serial))
		return
	netfabric_next_camera_refresh = world.time + NETFABRIC_CAMERA_VIEW_REFRESH
	if(force || !netfabric_camera_status_pending_serial)
		netfabric_camera_status_serial++
		var/status_serial = netfabric_camera_status_serial
		netfabric_camera_status_pending_serial = status_serial
		if(!netfabric_request_camera_status(active_camera, CALLBACK(src, PROC_REF(netfabric_on_camera_status), status_serial, target_ref)))
			netfabric_camera_status_pending_serial = 0
	if(force || !netfabric_camera_frame_pending_serial)
		netfabric_camera_frame_serial++
		var/frame_serial = netfabric_camera_frame_serial
		netfabric_camera_frame_pending_serial = frame_serial
		if(!netfabric_request_camera_frame(active_camera, CALLBACK(src, PROC_REF(netfabric_on_camera_frame), frame_serial, target_ref)))
			netfabric_camera_frame_pending_serial = 0

/obj/item/camera_bug/proc/netfabric_on_camera_status(list/result, status_serial, target_ref)
	if(QDELETED(src) || status_serial != netfabric_camera_status_pending_serial)
		return
	netfabric_camera_status_pending_serial = 0
	if(QDELETED(active_camera) || REF(active_camera) != target_ref || netfabric_camera_selected_ref != target_ref)
		return
	if(!islist(result) || !result["ok"])
		netfabric_camera_status = list("active" = FALSE)
		netfabric_camera_error = islist(result) ? (result["reason"] || result["failure"]) : "request_failed"
		ui_update()
		return
	var/list/data = result["data"]
	if(!islist(data) || data["camera"] != target_ref)
		netfabric_camera_status = list("active" = FALSE)
		netfabric_camera_error = "invalid_response"
		ui_update()
		return
	netfabric_camera_status = data.Copy()
	netfabric_camera_error = null
	ui_update()

/obj/item/camera_bug/proc/netfabric_on_camera_frame(list/result, frame_serial, target_ref)
	if(QDELETED(src) || frame_serial != netfabric_camera_frame_pending_serial)
		return
	netfabric_camera_frame_pending_serial = 0
	if(QDELETED(active_camera) || REF(active_camera) != target_ref || netfabric_camera_selected_ref != target_ref)
		return
	if(!islist(result) || !result["ok"])
		netfabric_camera_frame = null
		netfabric_camera_error = islist(result) ? (result["reason"] || result["failure"]) : "request_failed"
		ui_update()
		return
	var/list/data = result["data"]
	var/encoded = islist(data) ? data["image"] : null
	if(!islist(data) || data["camera"] != target_ref || !istext(encoded) || length(encoded) > NETFABRIC_MAX_IMAGE_BASE64)
		netfabric_camera_frame = null
		netfabric_camera_error = "invalid_response"
		ui_update()
		return
	netfabric_camera_frame = data.Copy()
	netfabric_camera_error = null
	ui_update()

/obj/item/camera_bug/proc/netfabric_camera_view_data()
	if(QDELETED(active_camera))
		return null
	var/list/status = netfabric_camera_status
	var/list/frame = netfabric_camera_frame
	return list(
		"name" = active_camera.c_tag,
		"status" = islist(status) ? status["active"] : null,
		"image" = islist(frame) ? frame["image"] : null,
		"width" = islist(frame) ? frame["width"] : null,
		"height" = islist(frame) ? frame["height"] : null,
		"loading" = !islist(frame))

/datum/computer_file/program/secureye/netfabric_anchor()
	if(istype(computer, /atom) && !QDELETED(computer))
		return computer
	return null
