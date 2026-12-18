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

/datum/computer_file/program/secureye/proc/netfabric_request_camera_frame(obj/machinery/camera/camera,
	callback = null, radius = NETFABRIC_CAMERA_DEFAULT_FRAME_RADIUS)
	if(QDELETED(camera) || !istype(computer, /obj/item/modular_computer) || QDELETED(computer))
		return null
	radius = isnum(radius) ? clamp(round(radius), 1, NETFABRIC_CAMERA_MAX_FRAME_RADIUS) : NETFABRIC_CAMERA_DEFAULT_FRAME_RADIUS
	return netfabric_send(camera, "capture_frame", list("radius" = radius), callback)

/datum/computer_file/program/secureye/netfabric_anchor()
	if(istype(computer, /atom) && !QDELETED(computer))
		return computer
	return null
