// Физическое обслуживание модульного тела: сервисные панели, установка и
// извлечение предметов-модулей, герметизация и проверка гидравлической
// магистрали, осмотр открытых панелей.

/proc/request_synthetic_module_status(datum/synthetic_body/body, datum/synthetic_module/module)
	if(!body || !module)
		return null
	var/datum/synthetic_interaction/module_status_query/query = new()
	query.target = module
	SEND_SIGNAL(body, COMSIG_SYNTHETIC_REQUEST_MODULE_STATUSES, query)
	return length(query.statuses) ? query.statuses[1] : null

/proc/request_synthetic_hydraulic_drive(datum/synthetic_body/body, obj/item/bodypart/part, require_damage_leak = FALSE, require_line_test = FALSE)
	if(!body || !part)
		return null
	var/datum/synthetic_interaction/drive_query/query = new()
	query.part = part
	query.require_damage_leak = require_damage_leak
	query.require_line_test = require_line_test
	SEND_SIGNAL(body, COMSIG_SYNTHETIC_REQUEST_HYDRAULIC_DRIVE, query)
	return length(query.drives) ? query.drives[1] : null

/proc/request_synthetic_electric_drive(datum/synthetic_body/body, obj/item/bodypart/part, require_insulation_damage = FALSE, require_insulation_test = FALSE)
	if(!body || !part)
		return null
	var/datum/synthetic_interaction/drive_query/query = new()
	query.part = part
	query.require_insulation_damage = require_insulation_damage
	query.require_insulation_test = require_insulation_test
	SEND_SIGNAL(body, COMSIG_SYNTHETIC_REQUEST_ELECTRIC_DRIVE, query)
	return length(query.drives) ? query.drives[1] : null

/proc/request_synthetic_repair_hydraulic_line(datum/synthetic_body/body, datum/synthetic_module/hydraulic_drive/drive)
	if(!body || !drive)
		return FALSE
	var/datum/synthetic_interaction/drive_action/repair/query = new()
	query.target = drive
	SEND_SIGNAL(body, COMSIG_SYNTHETIC_REQUEST_REPAIR_HYDRAULIC_LINE, query)
	return query.handled && query.repaired

/proc/request_synthetic_test_hydraulic_line(datum/synthetic_body/body, datum/synthetic_module/hydraulic_drive/drive)
	if(!body || !drive)
		return "Привод недоступен."
	var/datum/synthetic_interaction/drive_action/test/query = new()
	query.target = drive
	SEND_SIGNAL(body, COMSIG_SYNTHETIC_REQUEST_TEST_HYDRAULIC_LINE, query)
	if(!query.handled)
		return "Привод недоступен."
	return query.failure

/proc/request_synthetic_repair_electric_insulation(datum/synthetic_body/body, datum/synthetic_module/electric_drive/drive)
	if(!body || !drive)
		return FALSE
	var/datum/synthetic_interaction/drive_action/repair/query = new()
	query.target = drive
	SEND_SIGNAL(body, COMSIG_SYNTHETIC_REQUEST_REPAIR_ELECTRIC_INSULATION, query)
	return query.handled && query.repaired

/proc/request_synthetic_test_electric_insulation(datum/synthetic_body/body, datum/synthetic_module/electric_drive/drive)
	if(!body || !drive)
		return "Привод недоступен."
	var/datum/synthetic_interaction/drive_action/test/query = new()
	query.target = drive
	SEND_SIGNAL(body, COMSIG_SYNTHETIC_REQUEST_TEST_ELECTRIC_INSULATION, query)
	if(!query.handled)
		return "Привод недоступен."
	return query.failure

/mob/living/carbon/human/proc/handle_synthetic_module_interaction(obj/item/item, mob/user)
	if(!item || QDELETED(item) || !user || QDELETED(user))
		return FALSE
	var/datum/synthetic_body/body = get_synthetic_body()
	if(!body)
		return FALSE
	if(lying && length(surgeries))
		return FALSE
	var/zone = check_zone(user.zone_selected)
	var/obj/item/bodypart/part = get_bodypart(zone)
	if(!part)
		return FALSE
	var/datum/component/synthetic_chassis/chassis = part.GetComponent(/datum/component/synthetic_chassis)
	if(!chassis || !length(chassis.get_service_mounts()))
		return FALSE
	var/is_panel_tool = item.tool_behaviour == TOOL_WRENCH
	var/is_extraction_tool = item.tool_behaviour == TOOL_CROWBAR
	var/is_line_repair_tool = item.tool_behaviour == TOOL_WELDER
	var/is_line_test_tool = item.tool_behaviour == TOOL_MULTITOOL
	var/is_cable_repair_tool = istype(item, /obj/item/stack/cable_coil)
	var/is_module_item = istype(item, /obj/item/synthetic_module)
	if(!is_panel_tool && !is_extraction_tool && !is_line_repair_tool && !is_line_test_tool && !is_cable_repair_tool && !is_module_item)
		return FALSE
	if(is_panel_tool)
		return toggle_synthetic_service_panel(user, body, part, chassis, zone, item)
	if(!chassis.panel_open)
		return FALSE
	var/revision = body.revision
	if(is_line_repair_tool)
		if(user.a_intent == INTENT_HARM)
			return FALSE
		var/datum/synthetic_module/hydraulic_drive/drive = request_synthetic_hydraulic_drive(body, part, TRUE)
		if(!drive)
			return FALSE
		var/datum/synthetic_module_status/drive_status = request_synthetic_module_status(body, drive)
		if(!drive_status || part.brute_dam >= SYNTH_HYDRAULIC_REPAIR_DAMAGE_THRESHOLD)
			return FALSE
		if(drive_status.thermal_damage)
			to_chat(user, span_warning("Привод повреждён перегревом; требуется замена."))
			return TRUE
		return repair_synthetic_hydraulic_line(user, body, part, chassis, zone, item, drive, revision)
	if(is_line_test_tool)
		var/datum/synthetic_module/hydraulic_drive/line_drive = request_synthetic_hydraulic_drive(body, part, FALSE, TRUE)
		if(line_drive)
			return test_synthetic_hydraulic_line(user, body, part, chassis, zone, item, line_drive, revision)
		var/datum/synthetic_module/electric_drive/insulation_test_drive = request_synthetic_electric_drive(body, part, FALSE, TRUE)
		if(insulation_test_drive)
			return test_synthetic_electric_insulation(user, body, part, chassis, zone, item, insulation_test_drive, revision)
		return FALSE
	if(is_cable_repair_tool)
		if(user.a_intent == INTENT_HARM)
			return FALSE
		var/datum/synthetic_module/electric_drive/insulation_repair_drive = request_synthetic_electric_drive(body, part, TRUE)
		if(!insulation_repair_drive)
			return FALSE
		var/datum/synthetic_module_status/insulation_status = request_synthetic_module_status(body, insulation_repair_drive)
		if(!insulation_status || part.brute_dam >= SYNTH_ELECTRIC_INSULATION_REPAIR_DAMAGE_THRESHOLD)
			return FALSE
		if(insulation_status.thermal_damage)
			to_chat(user, span_warning("Привод повреждён перегревом; требуется замена."))
			return TRUE
		var/obj/item/stack/cable_coil/cable = astype(item, /obj/item/stack/cable_coil)
		if(!cable)
			return FALSE
		return repair_synthetic_electric_insulation(user, body, part, chassis, zone, cable, insulation_repair_drive, revision)
	if(is_module_item)
		var/obj/item/synthetic_module/module_item = item
		return install_synthetic_service_module(user, body, part, chassis, zone, module_item, revision)
	if(is_extraction_tool)
		return extract_synthetic_service_module(user, body, part, chassis, zone, item, revision)
	return FALSE

/mob/living/carbon/human/proc/can_access_synthetic_service_panel(mob/user, zone)
	if(lying && length(surgeries))
		return FALSE
	if(!get_location_accessible(src, zone))
		to_chat(user, span_warning("Экипировка закрывает доступ к сервисной панели."))
		return FALSE
	return TRUE

/mob/living/carbon/human/proc/close_synthetic_panels()
	if(bodyparts)
		for(var/obj/item/bodypart/part as anything in bodyparts)
			if(!part || QDELETED(part))
				continue
			var/datum/component/synthetic_chassis/chassis = part.GetComponent(/datum/component/synthetic_chassis)
			if(chassis)
				chassis.panel_open = FALSE
	battery_panel_open = FALSE
	synth_head_panel_open = FALSE

/mob/living/carbon/human/proc/toggle_synthetic_service_panel(mob/user, datum/synthetic_body/body, obj/item/bodypart/part, datum/component/synthetic_chassis/chassis, zone, obj/item/tool)
	var/panel_was_open = chassis.panel_open
	if(!panel_was_open && !get_location_accessible(src, zone))
		to_chat(user, span_warning("Экипировка закрывает доступ к сервисной панели."))
		return TRUE
	if(!tool.use_tool(src, user, 2 SECONDS, volume = 50))
		return TRUE
	if(QDELETED(src) || QDELETED(user) || QDELETED(tool) || QDELETED(body) || QDELETED(part) || QDELETED(chassis))
		return TRUE
	if(lying && length(surgeries))
		return TRUE
	if(check_zone(user.zone_selected) != zone)
		return TRUE
	if(get_synthetic_body() != body || get_bodypart(zone) != part)
		return TRUE
	if(part.GetComponent(/datum/component/synthetic_chassis) != chassis)
		return TRUE
	if(!length(chassis.get_service_mounts()))
		return TRUE
	if(!user.is_holding(tool))
		return TRUE
	if(chassis.panel_open != panel_was_open)
		return TRUE
	if(!panel_was_open && !get_location_accessible(src, zone))
		return TRUE
	if(panel_was_open)
		chassis.panel_open = FALSE
	else
		close_synthetic_panels()
		chassis.panel_open = TRUE
	visible_message(
		span_notice("[user] [chassis.panel_open ? "открывает" : "закрывает"] сервисную панель [src] в [part.ru_name_v]."),
		span_notice("Вы [chassis.panel_open ? "открываете" : "закрываете"] сервисную панель в [part.ru_name_v]."),
	)
	return TRUE

/mob/living/carbon/human/proc/repair_synthetic_hydraulic_line(mob/user, datum/synthetic_body/body, obj/item/bodypart/part, datum/component/synthetic_chassis/chassis, zone, obj/item/tool, datum/synthetic_module/hydraulic_drive/drive, revision)
	if(!can_access_synthetic_service_panel(user, zone))
		return TRUE
	if(!tool.use_tool(src, user, 5 SECONDS, volume = 50, amount = 1))
		return TRUE
	if(QDELETED(src) || QDELETED(user) || QDELETED(tool) || QDELETED(body) || QDELETED(part) || QDELETED(chassis) || QDELETED(drive))
		return TRUE
	if(check_zone(user.zone_selected) != zone)
		return TRUE
	if(!can_access_synthetic_service_panel(user, zone))
		return TRUE
	if(get_synthetic_body() != body || get_bodypart(zone) != part)
		return TRUE
	if(part.GetComponent(/datum/component/synthetic_chassis) != chassis || !chassis.panel_open)
		return TRUE
	if(!user.is_holding(tool) || body.revision != revision)
		return TRUE
	var/datum/synthetic_module_status/drive_status = request_synthetic_module_status(body, drive)
	if(!drive_status)
		return TRUE
	if(drive_status.mount?.get_bodypart() != part)
		return TRUE
	if(!request_synthetic_repair_hydraulic_line(body, drive))
		return TRUE
	SEND_SIGNAL(body, COMSIG_SYNTHETIC_REQUEST_UPDATE_ACTUATION)
	var/mob/living/carbon/human/owner = src
	visible_message(
		span_notice("[user] заваривает гидравлическую магистраль [src] в [part.ru_name_v]."),
		span_notice("Вы завариваете гидравлическую магистраль в [part.ru_name_v]. Требуется проверка под нагрузкой."),
	)
	if(owner && !QDELETED(owner) && owner != user)
		to_chat(owner, span_warning("Магистраль в [part.ru_name_v] загерметизирована; требуется проверка под нагрузкой."))
	return TRUE

/mob/living/carbon/human/proc/test_synthetic_hydraulic_line(mob/user, datum/synthetic_body/body, obj/item/bodypart/part, datum/component/synthetic_chassis/chassis, zone, obj/item/tool, datum/synthetic_module/hydraulic_drive/drive, revision)
	if(!can_access_synthetic_service_panel(user, zone))
		return TRUE
	if(!tool.use_tool(src, user, 2 SECONDS, volume = 50))
		return TRUE
	if(QDELETED(src) || QDELETED(user) || QDELETED(tool) || QDELETED(body) || QDELETED(part) || QDELETED(chassis) || QDELETED(drive))
		return TRUE
	if(check_zone(user.zone_selected) != zone)
		return TRUE
	if(!can_access_synthetic_service_panel(user, zone))
		return TRUE
	if(get_synthetic_body() != body || get_bodypart(zone) != part)
		return TRUE
	if(part.GetComponent(/datum/component/synthetic_chassis) != chassis || !chassis.panel_open)
		return TRUE
	if(!user.is_holding(tool) || body.revision != revision)
		return TRUE
	var/datum/synthetic_module_status/drive_status = request_synthetic_module_status(body, drive)
	if(!drive_status)
		return TRUE
	if(drive_status.mount?.get_bodypart() != part)
		return TRUE
	var/failure = request_synthetic_test_hydraulic_line(body, drive)
	var/mob/living/carbon/human/owner = src
	if(failure)
		to_chat(user, span_warning("Проверка магистрали в [part.ru_name_v] не пройдена: [failure]"))
		if(owner && !QDELETED(owner) && owner != user)
			to_chat(owner, span_warning("Проверка магистрали в [part.ru_name_v] не пройдена: [failure]"))
		return TRUE
	to_chat(user, span_notice("Проверка магистрали в [part.ru_name_v] под нагрузкой пройдена; привод восстановит готовность на следующем цикле."))
	if(owner && !QDELETED(owner) && owner != user)
		to_chat(owner, span_notice("Проверка магистрали в [part.ru_name_v] под нагрузкой пройдена; привод восстановит готовность на следующем цикле."))
	return TRUE

/mob/living/carbon/human/proc/repair_synthetic_electric_insulation(mob/user, datum/synthetic_body/body, obj/item/bodypart/part, datum/component/synthetic_chassis/chassis, zone, obj/item/stack/cable_coil/tool, datum/synthetic_module/electric_drive/drive, revision)
	if(!can_access_synthetic_service_panel(user, zone))
		return TRUE
	if(tool.get_amount() < 1)
		return TRUE
	if(!tool.use_tool(src, user, 3 SECONDS, volume = 50))
		return TRUE
	if(QDELETED(src) || QDELETED(user) || QDELETED(tool) || QDELETED(body) || QDELETED(part) || QDELETED(chassis) || QDELETED(drive))
		return TRUE
	if(check_zone(user.zone_selected) != zone)
		return TRUE
	if(!can_access_synthetic_service_panel(user, zone))
		return TRUE
	if(get_synthetic_body() != body || get_bodypart(zone) != part)
		return TRUE
	if(part.GetComponent(/datum/component/synthetic_chassis) != chassis || !chassis.panel_open)
		return TRUE
	if(!user.is_holding(tool) || body.revision != revision)
		return TRUE
	var/datum/synthetic_module_status/drive_status = request_synthetic_module_status(body, drive)
	if(!drive_status)
		return TRUE
	if(drive_status.mount?.get_bodypart() != part)
		return TRUE
	if(!drive_status.electric_insulation_damage || drive_status.electric_insulation_needs_test || drive_status.thermal_damage)
		return TRUE
	if(part.brute_dam >= SYNTH_ELECTRIC_INSULATION_REPAIR_DAMAGE_THRESHOLD)
		return TRUE
	if(!tool.use(1))
		return TRUE
	if(!request_synthetic_repair_electric_insulation(body, drive))
		return TRUE
	SEND_SIGNAL(body, COMSIG_SYNTHETIC_REQUEST_UPDATE_ACTUATION)
	var/mob/living/carbon/human/owner = src
	visible_message(
		span_notice("[user] восстанавливает изоляцию электропривода [src] в [part.ru_name_v]."),
		span_notice("Вы восстанавливаете изоляцию электропривода в [part.ru_name_v]. Требуется проверка под нагрузкой."),
	)
	if(owner && !QDELETED(owner) && owner != user)
		to_chat(owner, span_warning("Изоляция электропривода в [part.ru_name_v] восстановлена; требуется проверка под нагрузкой."))
	return TRUE

/mob/living/carbon/human/proc/test_synthetic_electric_insulation(mob/user, datum/synthetic_body/body, obj/item/bodypart/part, datum/component/synthetic_chassis/chassis, zone, obj/item/tool, datum/synthetic_module/electric_drive/drive, revision)
	if(!can_access_synthetic_service_panel(user, zone))
		return TRUE
	if(!tool.use_tool(src, user, 2 SECONDS, volume = 50))
		return TRUE
	if(QDELETED(src) || QDELETED(user) || QDELETED(tool) || QDELETED(body) || QDELETED(part) || QDELETED(chassis) || QDELETED(drive))
		return TRUE
	if(check_zone(user.zone_selected) != zone)
		return TRUE
	if(!can_access_synthetic_service_panel(user, zone))
		return TRUE
	if(get_synthetic_body() != body || get_bodypart(zone) != part)
		return TRUE
	if(part.GetComponent(/datum/component/synthetic_chassis) != chassis || !chassis.panel_open)
		return TRUE
	if(!user.is_holding(tool) || body.revision != revision)
		return TRUE
	var/datum/synthetic_module_status/drive_status = request_synthetic_module_status(body, drive)
	if(!drive_status)
		return TRUE
	if(drive_status.mount?.get_bodypart() != part)
		return TRUE
	var/failure = request_synthetic_test_electric_insulation(body, drive)
	var/mob/living/carbon/human/owner = src
	if(failure)
		to_chat(user, span_warning("Проверка изоляции в [part.ru_name_v] не пройдена: [failure]"))
		if(owner && !QDELETED(owner) && owner != user)
			to_chat(owner, span_warning("Проверка изоляции в [part.ru_name_v] не пройдена: [failure]"))
		return TRUE
	to_chat(user, span_notice("Проверка изоляции в [part.ru_name_v] под нагрузкой пройдена; привод восстановит готовность на следующем цикле."))
	if(owner && !QDELETED(owner) && owner != user)
		to_chat(owner, span_notice("Проверка изоляции в [part.ru_name_v] под нагрузкой пройдена; привод восстановит готовность на следующем цикле."))
	return TRUE

/mob/living/carbon/human/proc/get_synthetic_service_panel_examine_text(mob/user)
	var/datum/synthetic_body/service_body = get_synthetic_body()
	if(!service_body)
		return ""
	var/can_inspect = user && (user == src || user.Adjacent(src))
	var/list/status_by_mount = list()
	if(can_inspect)
		var/datum/synthetic_interaction/module_status_query/status_query = new()
		SEND_SIGNAL(service_body, COMSIG_SYNTHETIC_REQUEST_MODULE_STATUSES, status_query)
		for(var/datum/synthetic_module_status/status as anything in status_query.statuses)
			if(status.mount)
				status_by_mount[status.mount] = status
	var/list/lines = list()
	for(var/part in bodyparts)
		if(!istype(part, /obj/item/bodypart))
			continue
		var/obj/item/bodypart/bodypart = part
		if(QDELETED(bodypart))
			continue
		var/datum/component/synthetic_chassis/chassis = bodypart.GetComponent(/datum/component/synthetic_chassis)
		if(!chassis || !chassis.panel_open)
			continue
		if(!can_inspect)
			lines += "Сервисная панель в [bodypart.ru_name_v] открыта."
			continue
		var/list/module_entries = list()
		for(var/mount_id in chassis.mounts)
			var/datum/synthetic_mount/mount = chassis.mounts[mount_id]
			if(!mount || !(mount.mount_flags & SYNTH_MOUNT_SERVICE))
				continue
			var/datum/synthetic_module_status/inventory_status = status_by_mount[mount]
			if(!inventory_status || !inventory_status.item || QDELETED(inventory_status.item))
				continue
			var/entry = "[capitalize(mount.name)]: [inventory_status.name]"
			if(SYNTH_CAP_HYDRAULIC_DRIVE in inventory_status.capabilities)
				if(inventory_status.hydraulic_damage_leak_rate > 0)
					entry += ", утечка от повреждения [round(inventory_status.hydraulic_damage_leak_rate, 0.01)] HF/с"
				if(inventory_status.hydraulic_leak_rate > 0)
					entry += ", постоянная утечка [round(inventory_status.hydraulic_leak_rate, 0.01)] HF/с"
				if(inventory_status.hydraulic_line_needs_test)
					entry += ", требуется проверка под нагрузкой (мультитул)"
			if(SYNTH_CAP_ELECTRIC_DRIVE in inventory_status.capabilities)
				if(inventory_status.electric_insulation_damage)
					entry += ", повреждена изоляция (требуется восстановление кабелем)"
				if(inventory_status.electric_insulation_needs_test)
					entry += ", требуется проверка изоляции под нагрузкой (мультитул)"
			if(inventory_status.thermal_damage)
				entry += ", тепловое повреждение привода (требуется замена)"
			module_entries += entry
		if(length(module_entries))
			lines += "Сервисная панель в [bodypart.ru_name_v] открыта. Состав: [module_entries.Join("; ")]."
		else
			lines += "Сервисная панель в [bodypart.ru_name_v] открыта, модулей нет."
	if(!length(lines))
		return ""
	return "[lines.Join("\n")]\n"

/mob/living/carbon/human/proc/pick_synthetic_service_mount(mob/user, list/datum/synthetic_mount/mounts, show_contents = FALSE)
	var/list/labels = list()
	var/datum/synthetic_body/service_body = get_synthetic_body()
	var/list/status_by_mount = list()
	if(show_contents && service_body)
		var/datum/synthetic_interaction/module_status_query/status_query = new()
		SEND_SIGNAL(service_body, COMSIG_SYNTHETIC_REQUEST_MODULE_STATUSES, status_query)
		for(var/datum/synthetic_module_status/status as anything in status_query.statuses)
			if(status.mount)
				status_by_mount[status.mount] = status
	for(var/datum/synthetic_mount/mount as anything in mounts)
		var/label = capitalize(mount.name)
		if(show_contents)
			var/datum/synthetic_module_status/inventory_status = status_by_mount[mount]
			if(inventory_status)
				label = "[capitalize(inventory_status.name)] — [label]"
		labels += label
	var/choice = tgui_input_list(user, "Выберите сервисный разъём", "Обслуживание модулей", labels)
	if(!choice)
		return null
	for(var/index in 1 to length(labels))
		if(labels[index] != choice)
			continue
		return mounts[index]
	return null

/mob/living/carbon/human/proc/install_synthetic_service_module(mob/user, datum/synthetic_body/body, obj/item/bodypart/part, datum/component/synthetic_chassis/chassis, zone, obj/item/synthetic_module/module_item, revision)
	if(!user.is_holding(module_item))
		return TRUE
	if(user == src && (SYNTH_CAP_POWER_STORAGE in module_item.synthetic_capabilities))
		to_chat(user, span_warning("Вы не можете самостоятельно установить [module_item.name] в себя — нужна помощь другого персонажа."))
		return TRUE
	if(!can_access_synthetic_service_panel(user, zone))
		return TRUE
	var/list/datum/synthetic_mount/candidates = list()
	for(var/datum/synthetic_mount/mount as anything in chassis.get_service_mounts())
		if(mount.get_module())
			continue
		if(!module_item.can_fit_synthetic_mount(mount))
			continue
		candidates += mount
	if(!length(candidates))
		to_chat(user, span_warning("Нет подходящего свободного сервисного разъёма."))
		return TRUE
	var/datum/synthetic_mount/selected = candidates[1]
	if(length(candidates) > 1)
		selected = pick_synthetic_service_mount(user, candidates)
		if(!selected)
			return TRUE
	if(QDELETED(src) || QDELETED(user) || QDELETED(module_item) || !user.is_holding(module_item))
		return TRUE
	if(check_zone(user.zone_selected) != zone)
		return TRUE
	if(!can_access_synthetic_service_panel(user, zone))
		return TRUE
	if(QDELETED(body) || QDELETED(part) || QDELETED(chassis) || get_synthetic_body() != body)
		return TRUE
	if(get_bodypart(zone) != part || part.GetComponent(/datum/component/synthetic_chassis) != chassis)
		return TRUE
	if(body.revision != revision || !chassis.panel_open)
		return TRUE
	var/mount_id = chassis.get_local_mount_id(selected)
	if(!mount_id || QDELETED(selected) || chassis.mounts[mount_id] != selected || selected.get_module())
		return TRUE
	if(!module_item.can_fit_synthetic_mount(selected))
		return TRUE
	var/module_name = module_item.name
	if(!do_after(user, 2 SECONDS, target = src))
		return TRUE
	if(QDELETED(src) || QDELETED(user) || QDELETED(module_item) || !user.is_holding(module_item))
		return TRUE
	if(check_zone(user.zone_selected) != zone)
		return TRUE
	if(!can_access_synthetic_service_panel(user, zone))
		return TRUE
	if(QDELETED(body) || QDELETED(part) || QDELETED(chassis) || get_synthetic_body() != body)
		return TRUE
	if(get_bodypart(zone) != part || part.GetComponent(/datum/component/synthetic_chassis) != chassis)
		return TRUE
	if(body.revision != revision || !chassis.panel_open)
		return TRUE
	if(QDELETED(selected) || chassis.mounts[mount_id] != selected || selected.get_module())
		return TRUE
	if(!module_item.can_fit_synthetic_mount(selected))
		return TRUE
	if(!chassis.install_module_item(mount_id, module_item))
		to_chat(user, span_warning("Не удалось установить модуль в выбранный разъём."))
		return TRUE
	visible_message(
		span_notice("[user] устанавливает [module_name] в сервисную панель [src] в [part.ru_name_v]."),
		span_notice("Вы устанавливаете [module_name] в сервисную панель в [part.ru_name_v]."),
	)
	return TRUE

/mob/living/carbon/human/proc/extract_synthetic_service_module(mob/user, datum/synthetic_body/body, obj/item/bodypart/part, datum/component/synthetic_chassis/chassis, zone, obj/item/tool, revision)
	if(!can_access_synthetic_service_panel(user, zone))
		return TRUE
	var/list/datum/synthetic_mount/candidates = list()
	for(var/datum/synthetic_mount/mount as anything in chassis.get_service_mounts())
		if(mount.get_module())
			candidates += mount
	if(!length(candidates))
		to_chat(user, span_warning("В сервисной панели нет установленных модулей."))
		return TRUE
	var/datum/synthetic_mount/selected = candidates[1]
	if(length(candidates) > 1)
		selected = pick_synthetic_service_mount(user, candidates, TRUE)
		if(!selected)
			return TRUE
	if(QDELETED(src) || QDELETED(user) || QDELETED(tool) || !user.is_holding(tool))
		return TRUE
	if(check_zone(user.zone_selected) != zone)
		return TRUE
	if(!can_access_synthetic_service_panel(user, zone))
		return TRUE
	if(QDELETED(body) || QDELETED(part) || QDELETED(chassis) || get_synthetic_body() != body)
		return TRUE
	if(get_bodypart(zone) != part || part.GetComponent(/datum/component/synthetic_chassis) != chassis)
		return TRUE
	if(body.revision != revision || !chassis.panel_open)
		return TRUE
	if(user == src)
		if(QDELETED(selected))
			return TRUE
		var/datum/synthetic_module/selected_module = selected.get_module()
		if(selected_module)
			var/datum/synthetic_module_status/selected_status = request_synthetic_module_status(body, selected_module)
			if(selected_status && (SYNTH_CAP_POWER_STORAGE in selected_status.capabilities))
				to_chat(user, span_warning("Вы не можете самостоятельно извлечь [selected_status.name] из себя — нужна помощь другого персонажа."))
				return TRUE
	var/mount_id = chassis.get_local_mount_id(selected)
	if(!mount_id || QDELETED(selected) || chassis.mounts[mount_id] != selected || !selected.get_module())
		return TRUE
	if(!tool.use_tool(src, user, 2 SECONDS, volume = 50))
		return TRUE
	if(QDELETED(src) || QDELETED(user) || QDELETED(tool) || !user.is_holding(tool))
		return TRUE
	if(check_zone(user.zone_selected) != zone)
		return TRUE
	if(!can_access_synthetic_service_panel(user, zone))
		return TRUE
	if(QDELETED(body) || QDELETED(part) || QDELETED(chassis) || get_synthetic_body() != body)
		return TRUE
	if(get_bodypart(zone) != part || part.GetComponent(/datum/component/synthetic_chassis) != chassis)
		return TRUE
	if(body.revision != revision || !chassis.panel_open)
		return TRUE
	if(QDELETED(selected) || chassis.mounts[mount_id] != selected || !selected.get_module())
		return TRUE
	var/obj/item/synthetic_module/removed = chassis.remove_module_item(mount_id)
	if(!removed)
		to_chat(user, span_warning("Не удалось извлечь модуль."))
		return TRUE
	visible_message(
		span_notice("[user] извлекает [removed] из сервисной панели [src] в [part.ru_name_v]."),
		span_notice("Вы извлекаете [removed] из сервисной панели в [part.ru_name_v]."),
	)
	user.put_in_hands(removed)
	return TRUE
