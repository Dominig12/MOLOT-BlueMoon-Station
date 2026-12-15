// Владельческий интерфейс модульного тела: краткая диагностика, проверка
// магистрали и изоляции, управление отсечными клапанами. Это временный серверный экран до
// появления вкладки в «Системе».

/datum/action/innate/synthetic_body_control
	name = "Тело"
	desc = "Диагностика модульного тела, проверка магистрали и изоляции, управление клапанами."
	check_flags = AB_CHECK_CONSCIOUS
	icon_icon = 'icons/mob/actions/actions_AI.dmi'
	button_icon_state = "ai_core"
	background_icon_state = "bg_tech_blue"

/datum/action/innate/synthetic_body_control/Activate()
	if(!ishuman(owner))
		return
	var/mob/living/carbon/human/human = owner
	if(QDELETED(human) || !human.client || human.stat != CONSCIOUS || human.incapacitated(ignore_restraints = TRUE, ignore_grab = TRUE))
		return
	var/datum/synthetic_body/initial_body = human.get_synthetic_body()
	if(!initial_body)
		return
	var/initial_revision = initial_body.revision

	var/diagnostic_label = "Показать диагностику"
	var/list/options = list()
	options += diagnostic_label
	var/list/test_labels = list()
	for(var/datum/synthetic_module_status/hydraulic_status as anything in get_hydraulic_test_statuses(initial_body))
		var/test_label = get_hydraulic_test_label(hydraulic_status)
		test_labels += test_label
		options += test_label
	var/list/electric_test_labels = list()
	for(var/datum/synthetic_module_status/electric_status as anything in get_electric_test_statuses(initial_body))
		var/insulation_label = get_electric_test_label(electric_status)
		electric_test_labels += insulation_label
		options += insulation_label
	for(var/datum/synthetic_module_status/valve_status as anything in get_valve_statuses(initial_body))
		options += get_valve_label(valve_status)

	var/client/acting_client = human.client
	var/choice = tgui_input_list(human, "Выберите действие", "Тело", options)
	if(!choice)
		return
	if(QDELETED(human) || human.client != acting_client)
		return
	if(human.stat != CONSCIOUS || human.incapacitated(ignore_restraints = TRUE, ignore_grab = TRUE))
		return

	var/datum/synthetic_body/current_body = human.get_synthetic_body()
	if(!current_body || current_body != initial_body || current_body.revision != initial_revision)
		to_chat(human, span_warning("Состояние тела изменилось, действие отменено."))
		return

	if(choice == diagnostic_label)
		var/datum/synthetic_interaction/diagnostics_query/query = new()
		SEND_SIGNAL(current_body, COMSIG_SYNTHETIC_REQUEST_DIAGNOSTICS, query)
		var/list/lines = query.lines
		to_chat(human, span_notice("<b>Диагностика тела</b><br>[lines.Join("<br>")]"))
		return

	if(choice in test_labels)
		for(var/datum/synthetic_module_status/hydraulic_status as anything in get_hydraulic_test_statuses(current_body))
			if(get_hydraulic_test_label(hydraulic_status) != choice)
				continue
			var/datum/synthetic_module/hydraulic_drive/drive = astype(hydraulic_status.module, /datum/synthetic_module/hydraulic_drive)
			if(!drive)
				continue
			perform_hydraulic_line_test(human, acting_client, current_body, initial_revision, drive)
			return
		to_chat(human, span_warning("Проверка магистрали больше не требуется."))
		return
	if(choice in electric_test_labels)
		for(var/datum/synthetic_module_status/electric_status as anything in get_electric_test_statuses(current_body))
			if(get_electric_test_label(electric_status) != choice)
				continue
			var/datum/synthetic_module/electric_drive/drive = astype(electric_status.module, /datum/synthetic_module/electric_drive)
			if(!drive)
				continue
			perform_electric_insulation_test(human, acting_client, current_body, initial_revision, drive)
			return
		to_chat(human, span_warning("Проверка изоляции больше не требуется."))
		return

	for(var/datum/synthetic_module_status/valve_status as anything in get_valve_statuses(current_body))
		if(get_valve_label(valve_status) != choice)
			continue
		var/datum/synthetic_module/valve = astype(valve_status.module, /datum/synthetic_module/valve)
		if(!valve)
			continue
		var/datum/synthetic_interaction/valve_toggle/toggle = new()
		toggle.valve = valve
		SEND_SIGNAL(current_body, COMSIG_SYNTHETIC_REQUEST_TOGGLE_VALVE, toggle)
		if(!toggle.handled)
			to_chat(human, span_warning("Клапан больше не установлен."))
			return
		if(!toggle.toggled)
			to_chat(human, span_warning("Нет управляющей связи с клапаном."))
			return
		var/obj/item/bodypart/part = toggle.mount?.get_bodypart()
		var/location = part ? part.ru_name_v : "неизвестной конечности"
		if(toggle.open)
			to_chat(human, span_notice("Клапан в [location] открыт."))
		else
			to_chat(human, span_notice("Клапан в [location] закрыт. Ветвь изолирована; привод и утечка этой конечности остановятся."))
		return
	to_chat(human, span_warning("Клапан больше не установлен."))

/datum/action/innate/synthetic_body_control/proc/get_valve_statuses(datum/synthetic_body/body)
	if(!body)
		return list()
	var/datum/synthetic_interaction/module_status_query/query = new()
	query.capability = SYNTH_CAP_VALVE
	SEND_SIGNAL(body, COMSIG_SYNTHETIC_REQUEST_MODULE_STATUSES, query)
	return query.statuses

/datum/action/innate/synthetic_body_control/proc/get_valve_label(datum/synthetic_module_status/status)
	var/obj/item/bodypart/part = status.mount?.get_bodypart()
	var/location = part ? part.ru_name_v : "неизвестной конечности"
	return "Клапан в [location] — [status.enabled ? "открыт" : "закрыт"]"

/datum/action/innate/synthetic_body_control/proc/get_hydraulic_test_statuses(datum/synthetic_body/body)
	var/list/statuses = list()
	if(!body)
		return statuses
	var/datum/synthetic_interaction/module_status_query/query = new()
	query.capability = SYNTH_CAP_HYDRAULIC_DRIVE
	SEND_SIGNAL(body, COMSIG_SYNTHETIC_REQUEST_MODULE_STATUSES, query)
	for(var/datum/synthetic_module_status/status as anything in query.statuses)
		if(status.hydraulic_line_needs_test && !status.thermal_damage)
			statuses += status
	return statuses

/datum/action/innate/synthetic_body_control/proc/get_hydraulic_test_label(datum/synthetic_module_status/status)
	var/obj/item/bodypart/part = status.mount?.get_bodypart()
	var/location = part ? part.ru_name_v : "неизвестной конечности"
	return "Проверить магистраль под нагрузкой: [location]"

/datum/action/innate/synthetic_body_control/proc/perform_hydraulic_line_test(mob/living/carbon/human/human, acting_client, datum/synthetic_body/body, revision, datum/synthetic_module/hydraulic_drive/drive)
	if(QDELETED(src) || !human || QDELETED(human) || !drive || QDELETED(drive) || !body || QDELETED(body))
		return
	if(!human.client || human.client != acting_client)
		return
	if(human.stat != CONSCIOUS || human.incapacitated(ignore_restraints = TRUE, ignore_grab = TRUE))
		return
	if(human.get_synthetic_body() != body || !(drive in body.modules))
		return
	human.visible_message(
		span_notice("[human] запускает проверку гидравлической магистрали под нагрузкой."),
		span_notice("Вы запускаете проверку гидравлической магистрали под нагрузкой."),
	)
	if(!do_after(human, 2 SECONDS, target = human))
		return
	if(QDELETED(src) || QDELETED(human) || QDELETED(drive) || QDELETED(body))
		return
	if(!human.client || human.client != acting_client)
		return
	if(human.stat != CONSCIOUS || human.incapacitated(ignore_restraints = TRUE, ignore_grab = TRUE))
		return
	var/datum/synthetic_body/current_body = human.get_synthetic_body()
	if(!current_body || current_body != body || current_body.revision != revision)
		return
	if(!(drive in current_body.modules))
		return
	var/failure = request_synthetic_test_hydraulic_line(current_body, drive)
	if(failure)
		to_chat(human, span_warning("Проверка магистрали не пройдена: [failure]"))
		return
	to_chat(human, span_notice("Проверка магистрали под нагрузкой пройдена; привод восстановит готовность на следующем цикле."))

/datum/action/innate/synthetic_body_control/proc/get_electric_test_statuses(datum/synthetic_body/body)
	var/list/statuses = list()
	if(!body)
		return statuses
	var/datum/synthetic_interaction/module_status_query/query = new()
	query.capability = SYNTH_CAP_ELECTRIC_DRIVE
	SEND_SIGNAL(body, COMSIG_SYNTHETIC_REQUEST_MODULE_STATUSES, query)
	for(var/datum/synthetic_module_status/status as anything in query.statuses)
		if(status.electric_insulation_needs_test && !status.thermal_damage)
			statuses += status
	return statuses

/datum/action/innate/synthetic_body_control/proc/get_electric_test_label(datum/synthetic_module_status/status)
	var/obj/item/bodypart/part = status.mount?.get_bodypart()
	var/location = part ? part.ru_name_v : "неизвестной конечности"
	return "Проверить изоляцию под нагрузкой: [location]"

/datum/action/innate/synthetic_body_control/proc/perform_electric_insulation_test(mob/living/carbon/human/human, acting_client, datum/synthetic_body/body, revision, datum/synthetic_module/electric_drive/drive)
	if(QDELETED(src) || !human || QDELETED(human) || !drive || QDELETED(drive) || !body || QDELETED(body))
		return
	if(!human.client || human.client != acting_client)
		return
	if(human.stat != CONSCIOUS || human.incapacitated(ignore_restraints = TRUE, ignore_grab = TRUE))
		return
	if(human.get_synthetic_body() != body || !(drive in body.modules))
		return
	human.visible_message(
		span_notice("[human] запускает проверку изоляции электропривода под нагрузкой."),
		span_notice("Вы запускаете проверку изоляции электропривода под нагрузкой."),
	)
	if(!do_after(human, 2 SECONDS, target = human))
		return
	if(QDELETED(src) || QDELETED(human) || QDELETED(drive) || QDELETED(body))
		return
	if(!human.client || human.client != acting_client)
		return
	if(human.stat != CONSCIOUS || human.incapacitated(ignore_restraints = TRUE, ignore_grab = TRUE))
		return
	var/datum/synthetic_body/current_body = human.get_synthetic_body()
	if(!current_body || current_body != body || current_body.revision != revision)
		return
	if(!(drive in current_body.modules))
		return
	var/failure = request_synthetic_test_electric_insulation(current_body, drive)
	if(failure)
		to_chat(human, span_warning("Проверка изоляции не пройдена: [failure]"))
		return
	to_chat(human, span_notice("Проверка изоляции под нагрузкой пройдена; привод восстановит готовность на следующем цикле."))

/datum/synthetic_body/proc/get_diagnostic_lines()
	var/list/lines = list()
	var/list/cells = get_power_cells()
	var/charge = 0
	var/capacity = 0
	for(var/obj/item/stock_parts/cell/cell as anything in cells)
		if(QDELETED(cell))
			continue
		charge += max(cell.charge, 0)
		capacity += max(cell.maxcharge, 0)
	if(capacity > 0)
		lines += "Питание: [round(charge, 1)] / [round(capacity, 1)] GQ ([round(charge / capacity * 100, 1)]%)."
	else
		lines += "Питание: действующих ячеек нет."
	var/total_fluid_volume = get_fluid_volume()
	var/total_fluid_capacity = get_fluid_capacity()
	if(total_fluid_capacity > 0)
		lines += "HF: [round(total_fluid_volume, 1)] / [round(total_fluid_capacity, 1)] ([round(total_fluid_volume / total_fluid_capacity * 100, 1)]%)."
	else
		lines += "HF: действующих резервуаров нет."
	lines += "Поток помпы: [round(get_pump_flow(), 0.01)]."

	var/mob/living/carbon/human/owner = get_owner()
	if(owner && !QDELETED(owner))
		lines += "Температура корпуса: [round(owner.bodytemperature - T0C, 0.1)] °C."
		if(actuator_thermal_lockout)
			lines += "Перегрев корпуса: приводы отключены до охлаждения до [round(SYNTH_ACTUATOR_RECOVERY_TEMP - T0C, 1)] °C."
		else if(actuator_thermal_warning)
			lines += "Температура корпуса приближается к отключению приводов."
		lines += get_thermal_forecast_text()
		lines += "Опора ног: [owner.get_num_supporting_limbs(TRUE)]."
		lines += "Готовых рук: [owner.get_num_arms(TRUE)] из [owner.get_num_arms(FALSE)]."
		lines += "Активная рука: [owner.has_hand_for_held_index(owner.active_hand_index) ? "готова" : "не готова"]."
		var/step_weight = (owner.m_intent == MOVE_INTENT_RUN) ? SYNTH_RUN_STEP_MULTIPLIER : 1
		var/datum/synthetic_interaction/actuator_query/step_query = query_locomotion_step(owner, step_weight)
		if(step_query && length(step_query.actuators))
			var/step_power_cost = 0
			var/step_heat_cost = 0
			for(var/index in 1 to length(step_query.actuators))
				step_power_cost += max(step_query.power_costs[index], 0)
				step_heat_cost += step_query.heat_costs[index]
			var/step_mode = (owner.m_intent == MOVE_INTENT_RUN) ? "бег" : "ходьба"
			lines += "Стоимость шага ([step_mode]): [round(step_power_cost, 0.01)] GQ, нагрев [round(step_heat_cost, 0.01)] °C."

	var/datum/synthetic_interaction/module_status_query/pump_status_query = query_module_statuses(SYNTH_CAP_PUMP)
	for(var/datum/synthetic_module_status/pump_status as anything in pump_status_query.statuses)
		var/datum/synthetic_mount/pump_mount = pump_status.mount
		if(!pump_mount)
			continue
		var/obj/item/bodypart/pump_part = pump_mount.get_bodypart()
		var/pump_location = pump_part ? pump_part.ru_name_v : "неизвестном месте"
		if(!has_control_for_mount(pump_mount))
			lines += "Помпа в [pump_location]: нет управления."
		else if(!has_power_for_mount(pump_mount))
			lines += "Помпа в [pump_location]: нет питания."
		else if(get_fluid_volume_for_mount(pump_mount) <= 0)
			lines += "Помпа в [pump_location]: нет HF."

	var/datum/synthetic_interaction/module_status_query/cooling_status_query = query_module_statuses(SYNTH_CAP_COOLING)
	for(var/datum/synthetic_module_status/cooling_status as anything in cooling_status_query.statuses)
		var/datum/synthetic_mount/cooling_mount = cooling_status.mount
		if(!cooling_mount)
			continue
		var/obj/item/bodypart/cooling_part = cooling_mount.get_bodypart()
		var/cooling_location = cooling_part ? cooling_part.ru_name_v : "неизвестном месте"
		if(!cooling_status.enabled)
			lines += "Охлаждение в [cooling_location]: отключено."
			continue
		if(!has_control_for_mount(cooling_mount))
			lines += "Охлаждение в [cooling_location]: нет управления."
			continue
		if(!has_power_for_mount(cooling_mount))
			lines += "Охлаждение в [cooling_location]: нет питания."
			continue
		var/cooling_flow = get_pump_flow_for_mount(cooling_mount)
		if(cooling_flow <= 0)
			lines += "Охлаждение в [cooling_location]: нет потока HF."
			continue
		if(owner && owner.bodytemperature <= T20C + SYNTH_ACTIVE_COOLING_TEMP_BOUNDARY)
			lines += "Охлаждение в [cooling_location]: не требуется."
			continue
		if(cooling_flow < 1)
			lines += "Охлаждение в [cooling_location]: работает с пониженной подачей."
		else
			lines += "Охлаждение в [cooling_location]: активно."

	if(owner && !QDELETED(owner))
		for(var/external in list(owner.back, owner.wear_suit, owner.belt, owner.s_store))
			if(!istype(external, /obj/item/device/cooler))
				continue
			var/obj/item/device/cooler/external_cooler = external
			var/cooler_charge = clamp(round(external_cooler.charge / max(external_cooler.max_charge, 1) * 100, 1), 0, 100)
			lines += "Внешний охладитель: [external_cooler.on ? "включён" : "выключен"], заряд [cooler_charge]%."

	var/datum/synthetic_interaction/module_status_query/actuator_status_query = query_module_statuses(SYNTH_CAP_ACTUATION)
	for(var/datum/synthetic_module_status/actuator_status as anything in actuator_status_query.statuses)
		var/datum/synthetic_mount/module_mount = actuator_status.mount
		var/obj/item/bodypart/part = module_mount?.get_bodypart()
		var/location = part ? part.ru_name_capital : "Конечность"
		var/drive_type = "привод"
		var/is_hydraulic = (SYNTH_CAP_HYDRAULIC_DRIVE in actuator_status.capabilities)
		var/is_electric = !is_hydraulic && (SYNTH_CAP_ELECTRIC_DRIVE in actuator_status.capabilities)
		if(is_hydraulic)
			drive_type = "гидравлический привод"
		else if(is_electric)
			drive_type = "электрический привод"
		var/line = "[location]: [drive_type] — [actuator_status.ready ? "готов" : "не готов"]"
		if(is_hydraulic)
			if(actuator_status.hydraulic_damage_leak_rate > 0)
				line += ", утечка от повреждения [round(actuator_status.hydraulic_damage_leak_rate, 0.01)] HF/с"
				if(part && !actuator_status.thermal_damage)
					if(part.brute_dam >= SYNTH_HYDRAULIC_REPAIR_DAMAGE_THRESHOLD)
						line += "; сначала восстановите корпус"
					else
						line += "; требуется заварить магистраль при открытой панели"
			if(actuator_status.hydraulic_leak_rate > 0)
				line += ", постоянная утечка [round(actuator_status.hydraulic_leak_rate, 0.01)] HF/с"
			if(actuator_status.hydraulic_line_needs_test && !actuator_status.thermal_damage)
				line += "; требуется проверка под нагрузкой"
				if(part && part.brute_dam >= SYNTH_HYDRAULIC_REPAIR_DAMAGE_THRESHOLD)
					line += ", но сначала восстановите корпус"
		else
			if(actuator_status.leak_rate > 0)
				line += ", утечка [round(actuator_status.leak_rate, 0.01)] HF/с"
		if(is_electric)
			if(actuator_status.electric_insulation_damage)
				line += ", повреждена изоляция"
				if(part && !actuator_status.thermal_damage)
					if(part.brute_dam >= SYNTH_ELECTRIC_INSULATION_REPAIR_DAMAGE_THRESHOLD)
						line += "; сначала восстановите корпус"
					else
						line += "; требуется восстановить изоляцию кабелем"
			if(actuator_status.electric_insulation_needs_test && !actuator_status.thermal_damage)
				line += "; требуется проверка изоляции под нагрузкой"
				if(part && part.brute_dam >= SYNTH_ELECTRIC_INSULATION_REPAIR_DAMAGE_THRESHOLD)
					line += ", но сначала восстановите корпус"
		if(actuator_status.thermal_damage)
			line += ", тепловое повреждение привода (требуется замена)"
		if(module_mount && !actuator_status.ready)
			if(!has_power_for_mount(module_mount))
				line += ", нет питания"
			if(is_hydraulic)
				var/module_flow = get_pump_flow_for_mount(module_mount)
				if(module_flow <= 0)
					line += ", нет потока HF"
				else if(module_flow < SYNTH_HYDRAULIC_MIN_ACTUATION_FLOW)
					line += ", недостаточный поток HF"
		if(module_mount && is_hydraulic)
			var/total_leak = actuator_status.hydraulic_leak_rate + actuator_status.hydraulic_damage_leak_rate
			if(total_leak > 0 && get_pump_flow_for_mount(module_mount) > 0)
				var/fluid_volume = get_fluid_volume_for_mount(module_mount)
				line += ", при сохранении этой утечки без движения запас HF исчерпается через [round(fluid_volume / total_leak, 1)] с"
		if(!module_mount || !has_control_for_mount(module_mount))
			line += ", нет управления"
		lines += "[line]."

	var/datum/synthetic_interaction/module_status_query/valve_status_query = query_module_statuses(SYNTH_CAP_VALVE)
	for(var/datum/synthetic_module_status/valve_status as anything in valve_status_query.statuses)
		var/datum/synthetic_mount/valve_mount = valve_status.mount
		var/obj/item/bodypart/valve_part = valve_mount?.get_bodypart()
		var/valve_location = valve_part ? valve_part.ru_name_capital : "Конечность"
		var/valve_line = "[valve_location]: клапан [valve_status.enabled ? "открыт" : "закрыт"]"
		if(!valve_mount || !has_control_for_mount(valve_mount))
			valve_line += ", нет управления"
		lines += "[valve_line]."

	return lines
