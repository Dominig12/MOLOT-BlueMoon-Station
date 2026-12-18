#define DEFAULT_MAP_SIZE 15

/datum/computer_file/program/secureye
	filename = "secureye"
	filedesc = "SecurEye"
	category = PROGRAM_CATEGORY_MISC
	ui_header = "borg_mon.gif"
	program_icon_state = "generic"
	extended_desc = "Предоставляет доступ к стандартным сетям охранных камер станции."
	requires_ntnet = TRUE
	transfer_access = ACCESS_SECURITY
	size = 5
	tgui_id = "NtosSecurEye"
	program_icon = "eye"
	available_on_ntnet = FALSE

	var/list/network = list("ss13")
	var/obj/machinery/camera/active_camera
	/// The turf where the camera was last updated.
	var/turf/last_camera_turf
	var/list/concurrent_users = list()

	// Stuff needed to render the map
	var/map_name
	var/atom/movable/screen/map_view/cam_screen
	var/datum/plane_master_group/popup/cam_plane_group
	var/atom/movable/screen/background/cam_background
	var/list/camera_map_data
	var/camera_map_updated_at = -1
	var/show_departments = FALSE
	// Слабая ссылка сохраняет выбор, не удерживая удалённую камеру.
	var/datum/weakref/last_camera

/datum/computer_file/program/secureye/New()
	. = ..()
	// Map name has to start and end with an A-Z character,
	// and definitely NOT with a square bracket or even a number.
	map_name = "camera_console_[REF(src)]_map"
	// Convert networks to lowercase
	for(var/i in network)
		network -= i
		network += lowertext(i)
	// Initialize map objects
	cam_screen = new
	cam_screen.name = "screen"
	cam_screen.assigned_map = map_name
	cam_screen.del_on_map_removal = FALSE
	cam_screen.screen_loc = "[map_name]:1,1"
	cam_background = new
	cam_background.assigned_map = map_name
	cam_background.del_on_map_removal = FALSE
	netfabric_connect()

/datum/computer_file/program/secureye/Destroy()
	if(cam_screen)
		cam_screen.screen_loc = null
		qdel(cam_screen)
	QDEL_NULL(cam_plane_group)
	qdel(cam_background)
	active_camera = null
	last_camera = null
	last_camera_turf = null
	camera_map_data = null
	return ..()

/datum/computer_file/program/secureye/ui_interact(mob/user, datum/tgui/ui)
	// Update UI
	ui = SStgui.try_update_ui(user, src, ui)

	if(!ui && !length(concurrent_users))
		active_camera = camera_console_initial_camera(get_available_cameras(), last_camera)
		last_camera = active_camera ? WEAKREF(active_camera) : null
		last_camera_turf = null

	// Update the camera, showing static if necessary and updating data if the location has moved.
	update_active_camera_screen()

	if(!ui)
		var/turf/device_turf = get_turf(computer) || get_turf(user)
		send_camera_console_map_assets(user, device_turf?.z)
		var/user_ref = REF(user)
		var/is_living = isliving(user)
		// Ghosts shouldn't count towards concurrent users, which produces
		// an audible terminal_on click.
		if(is_living)
			concurrent_users += user_ref
		// Register map objects
		user.client.register_map_obj(cam_screen)
		if(!cam_plane_group)
			cam_plane_group = new /datum/plane_master_group/popup(PLANE_GROUP_POPUP_WINDOW(src), map_name)
		for(var/plane_key in cam_plane_group.plane_masters)
			var/atom/movable/screen/plane_master/plane = cam_plane_group.plane_masters[plane_key]
			plane.refresh_backdrop(user)
		cam_plane_group.register_to_client(user.client)
		user.client.register_map_obj(cam_background)
		return ..()

/datum/computer_file/program/secureye/ui_data()
	var/list/data = get_header_data()
	data["network"] = network
	data["show_departments"] = show_departments
	// Не пересобираем одинаковые данные для каждого зрителя в одном цикле TGUI.
	if(isnull(camera_map_data) || world.time >= camera_map_updated_at + 1 SECONDS)
		camera_map_updated_at = world.time
		camera_map_data = camera_console_camera_data(get_available_cameras())
	data["cameras"] = camera_map_data
	data["activeCamera"] = netfabric_camera_view_data()
	return data

/datum/computer_file/program/secureye/ui_static_data()
	var/list/data = list()
	data["mapRef"] = map_name
	var/turf/device_turf = get_turf(computer)
	data["z"] = device_turf?.z
	data["maps"] = camera_console_map_data(device_turf?.z)
	return data

/datum/computer_file/program/secureye/ui_act(action, params)
	. = ..()
	if(.)
		return

	if(action == "toggle_departments")
		show_departments = !show_departments
		return TRUE

	if(action == "switch_camera")
		var/c_tag = params["name"]
		//точечный поиск по кэшу сетей вместо пересборки всего списка на каждый клик
		var/obj/machinery/camera/selected_camera
		for(var/network_name in network)
			var/list/network_cameras = GLOB.cameranet.get_cameras_by_network(network_name)
			selected_camera = network_cameras?[c_tag]
			if(selected_camera)
				break
		if(selected_camera && !is_station_level(selected_camera.z))
			selected_camera = null //фильтр не-станционных камер, как в get_available_cameras
		active_camera = selected_camera
		last_camera = selected_camera ? WEAKREF(selected_camera) : null
		last_camera_turf = null
		playsound(src, get_sfx("terminal_type"), 25, FALSE)

		update_active_camera_screen()

		return TRUE

/datum/computer_file/program/secureye/ui_close(mob/user)
	. = ..()
	var/user_ref = REF(user)
	var/is_living = isliving(user)
	// Living creature or not, we remove you anyway.
	concurrent_users -= user_ref
	// Unregister map objects
	cam_plane_group?.unregister_from_client(user?.client)
	user?.client?.clear_map(map_name)
	// Turn off the console
	if(length(concurrent_users) == 0 && is_living)
		active_camera = null
		last_camera_turf = null
		netfabric_camera_view_clear()
		cam_screen.vis_contents.Cut()
		playsound(src, 'sound/machines/terminal_off.ogg', 25, FALSE)

/datum/computer_file/program/secureye/proc/update_active_camera_screen()
	netfabric_camera_view_refresh()

/datum/computer_file/program/secureye/proc/show_camera_static()
	cam_screen.vis_contents.Cut()
	cam_background.icon_state = "scanline2"
	cam_background.fill_rect(1, 1, DEFAULT_MAP_SIZE, DEFAULT_MAP_SIZE)

// Returns the list of cameras accessible from this computer
/datum/computer_file/program/secureye/proc/get_available_cameras()
	var/list/camlist = list()
	for(var/network_name in network)
		var/list/network_cameras = GLOB.cameranet.get_cameras_by_network(network_name)
		for(var/tag in network_cameras)
			var/obj/machinery/camera/cam = network_cameras[tag]
			if(!is_station_level(cam.z))//Only show station cameras. // BLUEMOON CHANGES
				continue
			camlist[tag] = cam
	return camlist
