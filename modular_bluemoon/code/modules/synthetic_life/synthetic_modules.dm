// Сменные модули синтетического тела. Большинство пока только заявляет
// возможности и совместимость; обработчики и ресурсы добавляются подтипами.

/datum/synthetic_module/power_storage/register_body_signals(datum/synthetic_body/body)
	..()
	register_body_signal(body, COMSIG_SYNTHETIC_QUERY_POWER_CELLS, PROC_REF(handle_power_cells_query))
	register_body_signal(body, COMSIG_SYNTHETIC_SPEND_POWER, PROC_REF(handle_power_spend))

/datum/synthetic_module/power_storage/proc/handle_power_cells_query(datum/synthetic_body/body, datum/synthetic_interaction/power_cells/query)
	SIGNAL_HANDLER
	if(!can_reach_mount(body, query.mount, SYNTH_CONN_POWER))
		return
	var/obj/item/stock_parts/cell/cell = get_power_cell()
	if(cell && !QDELETED(cell))
		query.cells += cell

/datum/synthetic_module/power_storage/proc/handle_power_spend(datum/synthetic_body/body, datum/synthetic_interaction/power_spend/query)
	SIGNAL_HANDLER
	if(!can_reach_mount(body, query.mount, SYNTH_CONN_POWER))
		return
	var/remaining = query.amount - query.spent
	if(remaining <= 0)
		return
	var/obj/item/stock_parts/cell/cell = get_power_cell()
	if(!cell || QDELETED(cell) || cell.charge <= 0)
		return
	var/charge_before = cell.charge
	if(!cell.use(min(charge_before, remaining)))
		return
	if(QDELETED(cell))
		return
	var/actually_spent = charge_before - cell.charge
	if(actually_spent > 0)
		query.spent += actually_spent

/datum/synthetic_module/power_storage/get_power_cell()
	var/obj/item/synthetic_module/power_storage/storage = astype(get_item(), /obj/item/synthetic_module/power_storage)
	return storage?.cell

/datum/synthetic_module/power_storage/fill_status_snapshot(datum/synthetic_module_status/status)
	..()
	var/obj/item/stock_parts/cell/cell = get_power_cell()
	if(cell && !QDELETED(cell))
		status.has_power_cell = TRUE
		status.charge = cell.charge
		status.capacity = cell.maxcharge

/datum/synthetic_module/fluid_tank/register_body_signals(datum/synthetic_body/body)
	..()
	register_body_signal(body, COMSIG_SYNTHETIC_QUERY_FLUID, PROC_REF(handle_fluid_query))
	register_body_signal(body, COMSIG_SYNTHETIC_USE_FLUID, PROC_REF(handle_fluid_use))
	register_body_signal(body, COMSIG_SYNTHETIC_GIVE_FLUID, PROC_REF(handle_fluid_give))

/datum/synthetic_module/fluid_tank/proc/handle_fluid_query(datum/synthetic_body/body, datum/synthetic_interaction/fluid/query)
	SIGNAL_HANDLER
	if(!can_reach_mount(body, query.mount, SYNTH_CONN_FLUID))
		return
	query.volume += get_fluid_volume()
	query.capacity += get_fluid_capacity()

/datum/synthetic_module/fluid_tank/proc/handle_fluid_use(datum/synthetic_body/body, datum/synthetic_interaction/fluid_transfer/query)
	SIGNAL_HANDLER
	if(!can_reach_mount(body, query.mount, SYNTH_CONN_FLUID))
		return
	var/remaining = query.amount - query.moved
	if(remaining <= 0)
		return
	var/used = use_fluid(remaining)
	if(used > 0)
		query.moved += used

/datum/synthetic_module/fluid_tank/proc/handle_fluid_give(datum/synthetic_body/body, datum/synthetic_interaction/fluid_transfer/query)
	SIGNAL_HANDLER
	if(!can_reach_mount(body, query.mount, SYNTH_CONN_FLUID))
		return
	var/remaining = query.amount - query.moved
	if(remaining <= 0)
		return
	var/accepted = give_fluid(remaining)
	if(accepted > 0)
		query.moved += accepted

/datum/synthetic_module/fluid_tank/get_fluid_volume()
	var/obj/item/synthetic_module/fluid_tank/tank = astype(get_item(), /obj/item/synthetic_module/fluid_tank)
	if(!tank)
		return 0
	return tank.fluid_volume

/datum/synthetic_module/fluid_tank/get_fluid_capacity()
	var/obj/item/synthetic_module/fluid_tank/tank = astype(get_item(), /obj/item/synthetic_module/fluid_tank)
	if(!tank)
		return 0
	return tank.fluid_capacity

/datum/synthetic_module/fluid_tank/use_fluid(amount)
	var/obj/item/synthetic_module/fluid_tank/tank = astype(get_item(), /obj/item/synthetic_module/fluid_tank)
	if(!tank || !isnum(amount) || amount <= 0 || tank.fluid_volume <= 0)
		return 0
	var/used = min(tank.fluid_volume, amount)
	tank.fluid_volume -= used
	return used

/datum/synthetic_module/fluid_tank/give_fluid(amount)
	var/obj/item/synthetic_module/fluid_tank/tank = astype(get_item(), /obj/item/synthetic_module/fluid_tank)
	if(!tank || !isnum(amount) || amount <= 0)
		return 0
	var/accepted = min(max(tank.fluid_capacity - tank.fluid_volume, 0), amount)
	tank.fluid_volume += accepted
	return accepted

/datum/synthetic_module/fluid_tank/fill_status_snapshot(datum/synthetic_module_status/status)
	..()
	status.fluid_volume = get_fluid_volume()
	status.fluid_capacity = get_fluid_capacity()

/datum/synthetic_module/pump
	process_priority = 100
	var/current_flow = 0
	var/low_fluid_warned = FALSE

/datum/synthetic_module/pump/register_body_signals(datum/synthetic_body/body)
	..()
	register_body_signal(body, COMSIG_SYNTHETIC_QUERY_PUMP_FLOW, PROC_REF(handle_pump_flow_query))
	register_body_signal(body, COMSIG_SYNTHETIC_PROCESS_RESOURCES, PROC_REF(handle_process))

/datum/synthetic_module/pump/proc/handle_pump_flow_query(datum/synthetic_body/body, datum/synthetic_interaction/pump_flow/query)
	SIGNAL_HANDLER
	if(!can_reach_mount(body, query.mount, SYNTH_CONN_FLUID))
		return
	query.flow += current_flow

/datum/synthetic_module/pump/get_current_flow()
	return current_flow

/datum/synthetic_module/pump/proc/handle_process(datum/synthetic_body/body, seconds)
	SIGNAL_HANDLER
	current_flow = 0
	if(!enabled || !body)
		return
	var/obj/item/synthetic_module/pump/item = astype(get_item(), /obj/item/synthetic_module/pump)
	var/datum/synthetic_mount/mount = get_mount()
	if(!item || !mount)
		return
	if(!SEND_SIGNAL(body, COMSIG_SYNTHETIC_REQUEST_CONTROL, mount))
		return
	var/datum/synthetic_interaction/fluid/fluid_query = new(mount)
	SEND_SIGNAL(body, COMSIG_SYNTHETIC_REQUEST_FLUID, fluid_query)
	var/fluid_volume = fluid_query.volume
	if(fluid_volume <= 0)
		return
	var/fluid_capacity = fluid_query.capacity
	var/fill_coefficient = 1
	if(fluid_capacity > 0)
		fill_coefficient = clamp((fluid_volume / fluid_capacity) / SYNTH_PUMP_FULL_FLOW_FILL_FRACTION, 0, 1)
	var/required = item.power_draw * seconds
	var/power_factor = 1
	if(required > 0)
		var/datum/synthetic_interaction/power_spend/spend_query = new(mount, required)
		SEND_SIGNAL(body, COMSIG_SYNTHETIC_REQUEST_SPEND_ENERGY, spend_query)
		var/spent = spend_query.spent
		if(spent <= 0)
			return
		power_factor = min(spent / required, 1)
	current_flow = item.flow_rate * power_factor * fill_coefficient
	if(current_flow <= 0)
		return
	if(fill_coefficient < 1)
		if(!low_fluid_warned)
			low_fluid_warned = TRUE
			var/mob/living/carbon/human/owner = body.get_owner()
			if(owner && !QDELETED(owner))
				to_chat(owner, span_warning("Запас HF ниже [round(SYNTH_PUMP_FULL_FLOW_FILL_FRACTION * 100, 1)]%: подача помпы снижена."))
	else if(low_fluid_warned)
		low_fluid_warned = FALSE
		var/mob/living/carbon/human/owner = body.get_owner()
		if(owner && !QDELETED(owner))
			to_chat(owner, span_notice("Запас HF восстановлен: подача помпы полная."))

/datum/synthetic_module/cooling
	process_priority = 50

/datum/synthetic_module/cooling/register_body_signals(datum/synthetic_body/body)
	..()
	register_body_signal(body, COMSIG_SYNTHETIC_PROCESS_THERMAL, PROC_REF(handle_process))

/datum/synthetic_module/cooling/proc/handle_process(datum/synthetic_body/body, seconds)
	SIGNAL_HANDLER
	if(!enabled || !body)
		return
	var/mob/living/carbon/human/owner = body.get_owner()
	if(!owner || QDELETED(owner) || owner.stat == DEAD)
		return
	var/obj/item/synthetic_module/cooling/item = astype(get_item(), /obj/item/synthetic_module/cooling)
	var/datum/synthetic_mount/mount = get_mount()
	if(!item || !mount)
		return
	if(!SEND_SIGNAL(body, COMSIG_SYNTHETIC_REQUEST_CONTROL, mount))
		return
	var/datum/synthetic_interaction/pump_flow/flow_query = new(mount)
	SEND_SIGNAL(body, COMSIG_SYNTHETIC_REQUEST_PUMP_FLOW, flow_query)
	var/flow = flow_query.flow
	if(flow <= 0 || owner.bodytemperature <= T20C + SYNTH_ACTIVE_COOLING_TEMP_BOUNDARY)
		return
	var/adjustment = -item.cooling_rate * seconds * clamp(flow, 0, 1)
	if(adjustment >= 0)
		return
	var/required = item.power_draw * seconds
	if(required > 0)
		var/datum/synthetic_interaction/power_spend/spend_query = new(mount, required)
		SEND_SIGNAL(body, COMSIG_SYNTHETIC_REQUEST_SPEND_ENERGY, spend_query)
		var/spent = spend_query.spent
		if(spent <= 0)
			return
		adjustment *= min(spent / required, 1)
	owner.adjust_bodytemperature(adjustment)

/datum/synthetic_module/hydraulic_drive
	process_priority = 10
	var/ready = FALSE
	var/recent_step_load = 0

/datum/synthetic_module/hydraulic_drive/register_body_signals(datum/synthetic_body/body)
	..()
	register_body_signal(body, COMSIG_SYNTHETIC_PROCESS_ACTUATION, PROC_REF(handle_process))
	register_body_signal(body, COMSIG_SYNTHETIC_MOVEMENT_STEP, PROC_REF(handle_movement_step))
	register_body_signal(body, COMSIG_SYNTHETIC_QUERY_HYDRAULIC_DRIVE, PROC_REF(handle_hydraulic_drive_query))
	register_body_signal(body, COMSIG_SYNTHETIC_REPAIR_HYDRAULIC_LINE, PROC_REF(handle_line_repair))
	register_body_signal(body, COMSIG_SYNTHETIC_TEST_HYDRAULIC_LINE, PROC_REF(handle_line_test))

/datum/synthetic_module/hydraulic_drive/proc/handle_hydraulic_drive_query(datum/synthetic_body/body, datum/synthetic_interaction/drive_query/query)
	SIGNAL_HANDLER
	var/datum/synthetic_mount/mount = get_mount()
	if(!mount)
		return
	if(query.part && mount.get_bodypart() != query.part)
		return
	var/obj/item/synthetic_module/hydraulic_drive/item = astype(get_item(), /obj/item/synthetic_module/hydraulic_drive)
	if(!item)
		return
	if(query.require_damage_leak && item.damage_leak_rate <= 0)
		return
	if(query.require_line_test && !item.line_needs_test)
		return
	if(query.require_not_thermal_damage && item.thermal_damage)
		return
	query.drives += src
	query.mounts += mount
	query.items += item

/datum/synthetic_module/hydraulic_drive/proc/handle_line_repair(datum/synthetic_body/body, datum/synthetic_interaction/drive_action/repair/query)
	SIGNAL_HANDLER
	if(query.target != src)
		return
	query.repaired = repair_line()
	query.handled = TRUE

/datum/synthetic_module/hydraulic_drive/proc/handle_line_test(datum/synthetic_body/body, datum/synthetic_interaction/drive_action/test/query)
	SIGNAL_HANDLER
	if(query.target != src)
		return
	query.failure = try_complete_line_test(body)
	query.handled = TRUE

/datum/synthetic_module/hydraulic_drive/proc/handle_movement_step(datum/synthetic_body/body, datum/synthetic_interaction/movement_step/query)
	SIGNAL_HANDLER
	if(!(src in query.modules))
		return
	if(isnum(query.step_weight) && query.step_weight > 0)
		recent_step_load += query.step_weight

/datum/synthetic_module/hydraulic_drive/proc/handle_process(datum/synthetic_body/body, seconds)
	SIGNAL_HANDLER
	ready = FALSE
	if(!body)
		return
	var/step_load = recent_step_load
	recent_step_load = 0
	if(!enabled)
		return
	var/obj/item/synthetic_module/hydraulic_drive/item = astype(get_item(), /obj/item/synthetic_module/hydraulic_drive)
	var/datum/synthetic_mount/mount = get_mount()
	if(!item || !mount)
		return
	var/obj/item/bodypart/part = mount.get_bodypart()
	var/mob/living/carbon/human/owner = body.get_owner()
	if(owner && !QDELETED(owner) && part && !item.thermal_damage && owner.bodytemperature >= SYNTH_ACTUATOR_THERMAL_DAMAGE_TEMP)
		item.thermal_damage = TRUE
		to_chat(owner, span_warning("Тепловое повреждение: [item.name] в [part.ru_name_v]; требуется замена."))
	if(part && part.brute_dam >= SYNTH_HYDRAULIC_LEAK_DAMAGE_THRESHOLD && item.damage_leak_rate <= 0)
		item.damage_leak_rate = SYNTH_HYDRAULIC_LEAK_RATE
		item.line_needs_test = FALSE
		if(owner)
			to_chat(owner, span_warning("Повреждена гидравлическая магистраль в [part.ru_name_v]; требуется ремонт."))
	var/effective_leak = item.leak_rate + item.damage_leak_rate
	var/datum/synthetic_interaction/pump_flow/flow_query = new(mount)
	SEND_SIGNAL(body, COMSIG_SYNTHETIC_REQUEST_PUMP_FLOW, flow_query)
	var/flow = flow_query.flow
	if(flow <= 0)
		return
	if(effective_leak > 0)
		var/leak_amount = effective_leak * seconds
		if(step_load > 0)
			leak_amount += step_load * effective_leak * SYNTH_HYDRAULIC_LEAK_LOAD_FACTOR
		var/datum/synthetic_interaction/fluid_transfer/use_query = new(mount, leak_amount)
		SEND_SIGNAL(body, COMSIG_SYNTHETIC_REQUEST_USE_FLUID, use_query)
		var/leaked = use_query.moved
		if(leaked > 0)
			SEND_SIGNAL(body, COMSIG_SYNTHETIC_REQUEST_HYDRAULIC_LEAK_TRACE, leaked)
	if(item.line_needs_test)
		return
	if(item.thermal_damage)
		return
	if(body.actuator_thermal_lockout)
		return
	if(flow < SYNTH_HYDRAULIC_MIN_ACTUATION_FLOW)
		return
	if(!SEND_SIGNAL(body, COMSIG_SYNTHETIC_REQUEST_CONTROL, mount))
		return
	if(!SEND_SIGNAL(body, COMSIG_SYNTHETIC_REQUEST_POWER_AVAILABLE, mount))
		return
	ready = TRUE

/datum/synthetic_module/hydraulic_drive/is_actuator_ready()
	return ready

/datum/synthetic_module/hydraulic_drive/get_leak_rate()
	var/obj/item/synthetic_module/hydraulic_drive/item = astype(get_item(), /obj/item/synthetic_module/hydraulic_drive)
	if(!item)
		return 0
	return item.leak_rate + item.damage_leak_rate

/datum/synthetic_module/hydraulic_drive/fill_status_snapshot(datum/synthetic_module_status/status)
	..()
	var/obj/item/synthetic_module/hydraulic_drive/item = astype(get_item(), /obj/item/synthetic_module/hydraulic_drive)
	if(!item)
		return
	status.hydraulic_damage_leak_rate = item.damage_leak_rate
	status.hydraulic_leak_rate = item.leak_rate
	status.hydraulic_line_needs_test = item.line_needs_test
	status.thermal_damage = item.thermal_damage

/datum/synthetic_module/hydraulic_drive/proc/repair_line()
	var/obj/item/synthetic_module/hydraulic_drive/item = astype(get_item(), /obj/item/synthetic_module/hydraulic_drive)
	if(!item || item.damage_leak_rate <= 0 || item.line_needs_test)
		return FALSE
	var/datum/synthetic_mount/mount = get_mount()
	var/obj/item/bodypart/part = mount?.get_bodypart()
	if(!mount || !part || part.brute_dam >= SYNTH_HYDRAULIC_REPAIR_DAMAGE_THRESHOLD)
		return FALSE
	item.damage_leak_rate = 0
	item.line_needs_test = TRUE
	ready = FALSE
	return TRUE

/datum/synthetic_module/hydraulic_drive/proc/try_complete_line_test(datum/synthetic_body/body)
	if(!body)
		return "Тело недоступно."
	var/obj/item/synthetic_module/hydraulic_drive/item = astype(get_item(), /obj/item/synthetic_module/hydraulic_drive)
	if(!item)
		return "Привод недоступен."
	if(!item.line_needs_test)
		return "Проверка магистрали не требуется."
	if(item.thermal_damage)
		return "Привод повреждён перегревом; требуется замена."
	if(item.leak_rate + item.damage_leak_rate > 0)
		return "В магистрали сохраняется утечка; сначала устраните повреждение."
	var/datum/synthetic_mount/mount = get_mount()
	var/obj/item/bodypart/part = mount?.get_bodypart()
	if(!mount || !part)
		return "Не удалось определить конечность."
	var/mob/living/carbon/human/owner = body.get_owner()
	if(!owner || QDELETED(owner) || part.owner != owner)
		return "Конечность больше не подключена к телу."
	if(body.actuator_thermal_lockout)
		return "Приводы отключены из-за перегрева корпуса."
	if(part.brute_dam >= SYNTH_HYDRAULIC_REPAIR_DAMAGE_THRESHOLD)
		return "Конечность ещё повреждена; сначала восстановите корпус."
	if(!enabled)
		return "Привод отключён."
	if(!SEND_SIGNAL(body, COMSIG_SYNTHETIC_REQUEST_CONTROL, mount))
		return "Нет управляющей связи с приводом."
	if(!SEND_SIGNAL(body, COMSIG_SYNTHETIC_REQUEST_POWER_AVAILABLE, mount))
		return "Нет питания привода."
	var/datum/synthetic_interaction/pump_flow/flow_query = new(mount)
	SEND_SIGNAL(body, COMSIG_SYNTHETIC_REQUEST_PUMP_FLOW, flow_query)
	if(flow_query.flow < SYNTH_HYDRAULIC_MIN_ACTUATION_FLOW)
		return "Недостаточный поток HF для проверки под нагрузкой: проверьте управление помпой, открытый клапан и запас жидкости."
	item.line_needs_test = FALSE
	ready = FALSE
	return null

/datum/synthetic_module/electric_drive
	process_priority = 10
	var/ready = FALSE

/datum/synthetic_module/electric_drive/register_body_signals(datum/synthetic_body/body)
	..()
	register_body_signal(body, COMSIG_SYNTHETIC_PROCESS_ACTUATION, PROC_REF(handle_process))
	register_body_signal(body, COMSIG_SYNTHETIC_QUERY_ELECTRIC_DRIVE, PROC_REF(handle_electric_drive_query))
	register_body_signal(body, COMSIG_SYNTHETIC_REPAIR_ELECTRIC_INSULATION, PROC_REF(handle_insulation_repair))
	register_body_signal(body, COMSIG_SYNTHETIC_TEST_ELECTRIC_INSULATION, PROC_REF(handle_insulation_test))

/datum/synthetic_module/electric_drive/proc/handle_electric_drive_query(datum/synthetic_body/body, datum/synthetic_interaction/drive_query/query)
	SIGNAL_HANDLER
	var/datum/synthetic_mount/mount = get_mount()
	if(!mount)
		return
	if(query.part && mount.get_bodypart() != query.part)
		return
	var/obj/item/synthetic_module/electric_drive/item = astype(get_item(), /obj/item/synthetic_module/electric_drive)
	if(!item)
		return
	if(query.require_insulation_damage && !item.insulation_damage)
		return
	if(query.require_insulation_test && !item.insulation_needs_test)
		return
	if(query.require_not_thermal_damage && item.thermal_damage)
		return
	query.drives += src
	query.mounts += mount
	query.items += item

/datum/synthetic_module/electric_drive/proc/handle_insulation_repair(datum/synthetic_body/body, datum/synthetic_interaction/drive_action/repair/query)
	SIGNAL_HANDLER
	if(query.target != src)
		return
	query.repaired = repair_insulation()
	query.handled = TRUE

/datum/synthetic_module/electric_drive/proc/handle_insulation_test(datum/synthetic_body/body, datum/synthetic_interaction/drive_action/test/query)
	SIGNAL_HANDLER
	if(query.target != src)
		return
	query.failure = try_complete_insulation_test(body)
	query.handled = TRUE

/datum/synthetic_module/electric_drive/proc/handle_process(datum/synthetic_body/body, seconds)
	SIGNAL_HANDLER
	ready = FALSE
	if(!enabled || !body)
		return
	var/obj/item/synthetic_module/electric_drive/item = astype(get_item(), /obj/item/synthetic_module/electric_drive)
	var/datum/synthetic_mount/mount = get_mount()
	if(!item || !mount)
		return
	var/mob/living/carbon/human/owner = body.get_owner()
	var/obj/item/bodypart/part = mount.get_bodypart()
	if(owner && !QDELETED(owner) && part && !item.thermal_damage && owner.bodytemperature >= SYNTH_ACTUATOR_THERMAL_DAMAGE_TEMP)
		item.thermal_damage = TRUE
		to_chat(owner, span_warning("Тепловое повреждение: [item.name] в [part.ru_name_v]; требуется замена."))
	if(part && part.brute_dam >= SYNTH_ELECTRIC_INSULATION_DAMAGE_THRESHOLD && !item.insulation_damage)
		item.insulation_damage = TRUE
		item.insulation_needs_test = FALSE
		if(owner && !QDELETED(owner))
			to_chat(owner, span_warning("Повреждена изоляция электропривода в [part.ru_name_v]; привод отключён, требуется восстановление кабелем."))
	if(item.thermal_damage)
		return
	if(item.insulation_damage || item.insulation_needs_test)
		return
	if(body.actuator_thermal_lockout)
		return
	if(SEND_SIGNAL(body, COMSIG_SYNTHETIC_REQUEST_CONTROL, mount) && SEND_SIGNAL(body, COMSIG_SYNTHETIC_REQUEST_POWER_AVAILABLE, mount))
		ready = TRUE

/datum/synthetic_module/electric_drive/proc/repair_insulation()
	var/obj/item/synthetic_module/electric_drive/item = astype(get_item(), /obj/item/synthetic_module/electric_drive)
	if(!item || !item.insulation_damage || item.insulation_needs_test || item.thermal_damage)
		return FALSE
	var/datum/synthetic_mount/mount = get_mount()
	var/obj/item/bodypart/part = mount?.get_bodypart()
	if(!mount || !part || part.brute_dam >= SYNTH_ELECTRIC_INSULATION_REPAIR_DAMAGE_THRESHOLD)
		return FALSE
	item.insulation_damage = FALSE
	item.insulation_needs_test = TRUE
	ready = FALSE
	return TRUE

/datum/synthetic_module/electric_drive/proc/try_complete_insulation_test(datum/synthetic_body/body)
	if(!body)
		return "Тело недоступно."
	var/obj/item/synthetic_module/electric_drive/item = astype(get_item(), /obj/item/synthetic_module/electric_drive)
	if(!item)
		return "Привод недоступен."
	if(!item.insulation_needs_test)
		return "Проверка изоляции не требуется."
	if(item.thermal_damage)
		return "Привод повреждён перегревом; требуется замена."
	if(item.insulation_damage)
		return "Изоляция ещё повреждена; требуется восстановление кабелем."
	var/datum/synthetic_mount/mount = get_mount()
	var/obj/item/bodypart/part = mount?.get_bodypart()
	if(!mount || !part)
		return "Не удалось определить конечность."
	var/mob/living/carbon/human/owner = body.get_owner()
	if(!owner || QDELETED(owner) || part.owner != owner)
		return "Конечность больше не подключена к телу."
	if(body.actuator_thermal_lockout)
		return "Приводы отключены из-за перегрева корпуса."
	if(part.brute_dam >= SYNTH_ELECTRIC_INSULATION_REPAIR_DAMAGE_THRESHOLD)
		return "Конечность ещё повреждена; сначала восстановите корпус."
	if(!enabled)
		return "Привод отключён."
	if(!SEND_SIGNAL(body, COMSIG_SYNTHETIC_REQUEST_CONTROL, mount))
		return "Нет управляющей связи с приводом."
	if(!SEND_SIGNAL(body, COMSIG_SYNTHETIC_REQUEST_POWER_AVAILABLE, mount))
		return "Нет питания привода."
	item.insulation_needs_test = FALSE
	ready = FALSE
	return null

/datum/synthetic_module/electric_drive/is_actuator_ready()
	return ready

/datum/synthetic_module/electric_drive/fill_status_snapshot(datum/synthetic_module_status/status)
	..()
	var/obj/item/synthetic_module/electric_drive/item = astype(get_item(), /obj/item/synthetic_module/electric_drive)
	if(!item)
		return
	status.electric_insulation_damage = item.insulation_damage
	status.electric_insulation_needs_test = item.insulation_needs_test
	status.thermal_damage = item.thermal_damage

/datum/synthetic_module/valve/register_body_signals(datum/synthetic_body/body)
	..()
	register_body_signal(body, COMSIG_SYNTHETIC_TOGGLE_VALVE, PROC_REF(handle_valve_toggle))

/datum/synthetic_module/valve/proc/handle_valve_toggle(datum/synthetic_body/body, datum/synthetic_interaction/valve_toggle/query)
	SIGNAL_HANDLER
	if(query.valve != src)
		return
	var/datum/synthetic_mount/source_mount = get_mount()
	query.mount = source_mount
	query.handled = TRUE
	if(!body || !source_mount || !SEND_SIGNAL(body, COMSIG_SYNTHETIC_REQUEST_CONTROL, source_mount))
		return
	enabled = !enabled
	query.toggled = TRUE
	query.open = enabled

/datum/synthetic_module/valve/blocks_connection(connection_type)
	return !enabled && (connection_type & SYNTH_CONN_FLUID)

/obj/item/synthetic_module/core
	name = "модуль ядра"
	desc = "Сменный вычислительный модуль ядра синтетического тела."
	icon_state = "posibrain-ipc"
	synthetic_capabilities = list(SYNTH_CAP_CORE)
	synthetic_needed_connectors = SYNTH_CONN_POWER | SYNTH_CONN_DATA | SYNTH_CONN_CONTROL | SYNTH_CONN_MECHANICAL
	synthetic_provided_connectors = SYNTH_CONN_DATA | SYNTH_CONN_CONTROL

/obj/item/synthetic_module/optics
	name = "оптический сенсор"
	desc = "Сменный модуль оптического восприятия."
	icon_state = "cybernetic_eyeballs"
	synthetic_capabilities = list(SYNTH_CAP_VISION)
	synthetic_needed_connectors = SYNTH_CONN_POWER | SYNTH_CONN_DATA | SYNTH_CONN_OPTICAL | SYNTH_CONN_MECHANICAL

/obj/item/synthetic_module/hearing
	name = "микрофонный модуль"
	desc = "Сменный модуль слуха."
	icon_state = "ears-c"
	synthetic_capabilities = list(SYNTH_CAP_HEARING)
	synthetic_needed_connectors = SYNTH_CONN_POWER | SYNTH_CONN_DATA | SYNTH_CONN_MECHANICAL

/obj/item/synthetic_module/speech
	name = "речевой синтезатор"
	desc = "Сменный речевой модуль."
	icon_state = "tonguerobot"
	synthetic_capabilities = list(SYNTH_CAP_SPEECH)
	synthetic_needed_connectors = SYNTH_CONN_POWER | SYNTH_CONN_CONTROL | SYNTH_CONN_MECHANICAL

/obj/item/synthetic_module/radio
	name = "радиомодуль"
	desc = "Сменный модуль встроенной радиосвязи."
	icon_state = "brain_implant"
	synthetic_capabilities = list(SYNTH_CAP_RADIO)
	synthetic_needed_connectors = SYNTH_CONN_POWER | SYNTH_CONN_DATA | SYNTH_CONN_MECHANICAL

/obj/item/synthetic_module/pump
	name = "гидравлическая помпа"
	desc = "Сменный модуль перекачки гидравлической жидкости."
	icon_state = "heart-c"
	synthetic_module_type = /datum/synthetic_module/pump
	synthetic_capabilities = list(SYNTH_CAP_PUMP)
	synthetic_needed_connectors = SYNTH_CONN_POWER | SYNTH_CONN_CONTROL | SYNTH_CONN_FLUID | SYNTH_CONN_MECHANICAL
	synthetic_provided_connectors = SYNTH_CONN_FLUID
	// Стартовые значения до сверки с прежним расходом синтетиков.
	var/flow_rate = 1
	var/power_draw = 2

/obj/item/synthetic_module/cooling
	name = "контур охлаждения"
	desc = "Сменный модуль отвода тепла от корпуса."
	icon_state = "lungs-c"
	synthetic_module_type = /datum/synthetic_module/cooling
	synthetic_capabilities = list(SYNTH_CAP_COOLING)
	synthetic_needed_connectors = SYNTH_CONN_POWER | SYNTH_CONN_CONTROL | SYNTH_CONN_HEAT | SYNTH_CONN_FLUID | SYNTH_CONN_MECHANICAL
	// Стартовые значения до сверки с прежним расходом синтетиков.
	var/cooling_rate = 2.5
	var/power_draw = 1

/obj/item/synthetic_module/power_storage
	name = "блок питания"
	desc = "Сменный модуль хранения энергии."
	icon = 'icons/obj/power.dmi'
	icon_state = "cell"
	synthetic_module_type = /datum/synthetic_module/power_storage
	synthetic_capabilities = list(SYNTH_CAP_POWER_STORAGE)
	synthetic_needed_connectors = SYNTH_CONN_POWER | SYNTH_CONN_CONTROL | SYNTH_CONN_MECHANICAL
	synthetic_provided_connectors = SYNTH_CONN_POWER
	var/cell_type = /obj/item/stock_parts/cell/super
	var/obj/item/stock_parts/cell/cell

/obj/item/synthetic_module/power_storage/Initialize(mapload)
	. = ..()
	if(cell_type && !cell)
		cell = new cell_type(src)
	return .

/obj/item/synthetic_module/power_intake
	name = "ввод питания"
	desc = "Сменный модуль подключения внешнего питания."
	icon = 'icons/obj/stock_parts.dmi'
	icon_state = "capacitor"
	synthetic_capabilities = list(SYNTH_CAP_POWER_INTAKE)
	synthetic_needed_connectors = SYNTH_CONN_POWER | SYNTH_CONN_CONTROL | SYNTH_CONN_MECHANICAL
	synthetic_provided_connectors = SYNTH_CONN_POWER

/obj/item/synthetic_module/fluid_tank
	name = "бак гидравлической жидкости"
	desc = "Сменный резервуар для гидравлической жидкости."
	icon = 'icons/obj/tank.dmi'
	icon_state = "generic"
	synthetic_module_type = /datum/synthetic_module/fluid_tank
	synthetic_capabilities = list(SYNTH_CAP_FLUID_STORAGE)
	synthetic_needed_connectors = SYNTH_CONN_FLUID | SYNTH_CONN_MECHANICAL
	synthetic_provided_connectors = SYNTH_CONN_FLUID
	var/fluid_volume = BLOOD_VOLUME_NORMAL
	var/fluid_capacity = BLOOD_VOLUME_MAXIMUM

/obj/item/synthetic_module/hydraulic_drive
	name = "гидравлический привод"
	desc = "Сменный привод конечности, работающий от потока гидравлической жидкости. Повреждённую магистраль заваривают при открытой панели и проверяют под нагрузкой."
	icon = 'icons/mob/augmentation/augments.dmi'
	icon_state = "borg_l_arm"
	synthetic_module_type = /datum/synthetic_module/hydraulic_drive
	synthetic_capabilities = list(SYNTH_CAP_ACTUATION, SYNTH_CAP_HYDRAULIC_DRIVE)
	synthetic_needed_connectors = SYNTH_CONN_POWER | SYNTH_CONN_CONTROL | SYNTH_CONN_FLUID | SYNTH_CONN_MECHANICAL
	// Постоянная утечка HF из других источников, объём в секунду.
	var/leak_rate = 0
	// Активная утечка из повреждённой магистрали, объём в секунду.
	var/damage_leak_rate = 0
	// Стартовые значения шага; подлежат сверке.
	step_power_cost = 0.2
	step_heat = 0.1
	// Магистраль загерметизирована и ждёт проверки под нагрузкой.
	var/line_needs_test = FALSE

/obj/item/synthetic_module/electric_drive
	name = "электрический привод"
	desc = "Сменный привод конечности, работающий напрямую от питания. Повреждённую изоляцию восстанавливают кабелем при открытой панели и проверяют под нагрузкой."
	icon = 'icons/mob/augmentation/augments.dmi'
	icon_state = "borg_r_arm"
	synthetic_module_type = /datum/synthetic_module/electric_drive
	synthetic_capabilities = list(SYNTH_CAP_ACTUATION, SYNTH_CAP_ELECTRIC_DRIVE)
	synthetic_needed_connectors = SYNTH_CONN_POWER | SYNTH_CONN_CONTROL | SYNTH_CONN_MECHANICAL
	// Электропривод дороже по питанию и нагреву.
	step_power_cost = 0.5
	step_heat = 0.25
	// Изоляция нарушена ударом; привод отключён до восстановления кабелем.
	var/insulation_damage = FALSE
	// Изоляция восстановлена и ждёт проверки под нагрузкой.
	var/insulation_needs_test = FALSE

/obj/item/synthetic_module/valve
	name = "отсечной клапан"
	desc = "Сменный клапан перекрытия ветви гидравлической магистрали."
	icon = 'icons/obj/assemblies.dmi'
	icon_state = "valve"
	synthetic_module_type = /datum/synthetic_module/valve
	synthetic_capabilities = list(SYNTH_CAP_VALVE)
	synthetic_needed_connectors = SYNTH_CONN_FLUID | SYNTH_CONN_CONTROL | SYNTH_CONN_MECHANICAL
	synthetic_provided_connectors = SYNTH_CONN_FLUID

/obj/item/synthetic_module/reagent_processor
	name = "процессор реагентов"
	desc = "Сменный модуль обработки совместимых смесей."
	icon_state = "liver-c"
	synthetic_capabilities = list(SYNTH_CAP_REAGENT_PROCESSOR)
	synthetic_needed_connectors = SYNTH_CONN_POWER | SYNTH_CONN_DATA | SYNTH_CONN_FLUID | SYNTH_CONN_MECHANICAL

/obj/item/synthetic_module/reagent_filter
	name = "фильтр реагентов"
	desc = "Сменный модуль фильтрации совместимых смесей."
	icon_state = "stomach-ipc"
	synthetic_capabilities = list(SYNTH_CAP_REAGENT_FILTER)
	synthetic_needed_connectors = SYNTH_CONN_POWER | SYNTH_CONN_DATA | SYNTH_CONN_FLUID | SYNTH_CONN_MECHANICAL
