// Ядро модульного синтетического тела: разъёмы, установленные модули и связи.
// Физические разъёмы и модули принадлежат компонентам шасси на частях тела;
// модель хранит только их индекс, возможности и связи.

/datum/synthetic_mount
	var/id
	var/name = "разъём"
	var/zone = BODY_ZONE_CHEST
	var/connectors = SYNTH_CONN_NONE
	var/mount_flags = SYNTH_MOUNT_DEFAULT
	var/max_mass = INFINITY
	var/max_volume = INFINITY
	var/datum/weakref/bodypart_ref
	var/datum/weakref/module_ref

/datum/synthetic_mount/New(new_id, new_name, new_zone = BODY_ZONE_CHEST, new_connectors = SYNTH_CONN_NONE, new_flags = SYNTH_MOUNT_DEFAULT, new_max_mass = INFINITY, new_max_volume = INFINITY, obj/item/bodypart/new_bodypart = null)
	. = ..()
	id = new_id
	if(new_name)
		name = new_name
	zone = new_zone
	connectors = new_connectors
	mount_flags = new_flags
	max_mass = new_max_mass
	max_volume = new_max_volume
	if(new_bodypart)
		bodypart_ref = WEAKREF(new_bodypart)

/datum/synthetic_mount/Destroy()
	bodypart_ref = null
	module_ref = null
	return ..()

/datum/synthetic_mount/proc/get_bodypart()
	var/obj/item/bodypart/bodypart = bodypart_ref?.resolve()
	return bodypart

/datum/synthetic_mount/proc/get_module()
	var/datum/synthetic_module/module = module_ref?.resolve()
	return module

/datum/synthetic_module
	var/id
	var/name = "модуль"
	var/datum/weakref/item_ref
	var/datum/weakref/mount_ref
	var/needed_connectors = SYNTH_CONN_NONE
	var/provided_connectors = SYNTH_CONN_NONE
	var/mass = 0
	var/volume = 0
	var/enabled = TRUE
	var/process_priority = 0
	var/list/capabilities = list()
	var/list/registered_signals = list()
	var/datum/weakref/body_ref

/datum/synthetic_module/New(obj/item/source_item = null, list/source_capabilities = null, new_needed_connectors = SYNTH_CONN_NONE, new_provided_connectors = SYNTH_CONN_NONE, new_mass = 0, new_volume = 0, new_id)
	. = ..()
	needed_connectors = new_needed_connectors
	provided_connectors = new_provided_connectors
	mass = new_mass
	volume = new_volume
	id = new_id
	if(source_item)
		item_ref = WEAKREF(source_item)
	if(source_capabilities)
		capabilities = source_capabilities.Copy()

/datum/synthetic_module/Destroy()
	var/datum/synthetic_body/bound_body = body_ref?.resolve()
	if(bound_body && !QDELETED(bound_body))
		unregister_body_signals(bound_body)
	body_ref = null
	item_ref = null
	mount_ref = null
	registered_signals.Cut()
	capabilities.Cut()
	return ..()

/datum/synthetic_module/proc/get_item()
	var/obj/item/item = item_ref?.resolve()
	return item

/datum/synthetic_module/proc/get_mount()
	var/datum/synthetic_mount/mount = mount_ref?.resolve()
	return mount

/datum/synthetic_module/proc/can_fit_mount(datum/synthetic_mount/mount)
	if(!mount)
		return FALSE
	if(mass > mount.max_mass || volume > mount.max_volume)
		return FALSE
	return (needed_connectors & mount.connectors) == needed_connectors

/datum/synthetic_module/proc/has_capability(capability)
	return capability in capabilities

// Точка жизненного цикла модуля: подтипы регистрируют обработчики сигналов тела,
// а базовый модуль снимает их при демонтаже и удалении.
/datum/synthetic_module/proc/on_installed(datum/synthetic_body/body)
	if(!body || QDELETED(body))
		return
	body_ref = WEAKREF(body)
	register_body_signals(body)

/datum/synthetic_module/proc/on_removed(datum/synthetic_body/body)
	if(body)
		unregister_body_signals(body)
	body_ref = null

// Подтип регистрирует обработчики сигналов тела. При переопределении нужно
// вызвать ..(), чтобы сохранить общие обработчики базового модуля.
/datum/synthetic_module/proc/register_body_signals(datum/synthetic_body/body)
	register_body_signal(body, COMSIG_SYNTHETIC_QUERY_CONTROL, PROC_REF(handle_control_query))
	register_body_signal(body, COMSIG_SYNTHETIC_QUERY_CONNECTION_BLOCK, PROC_REF(handle_connection_block_query))
	register_body_signal(body, COMSIG_SYNTHETIC_QUERY_PART_ACTUATION, PROC_REF(handle_part_actuation_query))
	register_body_signal(body, COMSIG_SYNTHETIC_QUERY_ACTUATORS, PROC_REF(handle_actuator_query))
	register_body_signal(body, COMSIG_SYNTHETIC_QUERY_MODULES, PROC_REF(handle_module_query))
	register_body_signal(body, COMSIG_SYNTHETIC_QUERY_MODULE_STATUSES, PROC_REF(handle_module_status_query))

/datum/synthetic_module/proc/register_body_signal(datum/synthetic_body/body, signal_type, proctype)
	if(!body || !signal_type || !proctype || (signal_type in registered_signals))
		return FALSE
	RegisterSignal(body, signal_type, proctype)
	registered_signals += signal_type
	return TRUE

/datum/synthetic_module/proc/unregister_body_signals(datum/synthetic_body/body)
	if(body && !QDELETED(body))
		for(var/signal_type in registered_signals)
			UnregisterSignal(body, signal_type)
	registered_signals.Cut()

/datum/synthetic_module/proc/handle_control_query(datum/synthetic_body/body, datum/synthetic_mount/mount)
	SIGNAL_HANDLER
	if(!enabled || !mount || !(provided_connectors & SYNTH_CONN_CONTROL))
		return NONE
	if(can_reach_mount(body, mount, SYNTH_CONN_CONTROL))
		return TRUE
	return NONE

/datum/synthetic_module/proc/handle_connection_block_query(datum/synthetic_body/body, datum/synthetic_interaction/connection_block/query)
	SIGNAL_HANDLER
	if(!blocks_connection(query.connection_type))
		return
	var/datum/synthetic_mount/source_mount = get_mount()
	if(source_mount)
		query.blocked += source_mount

/datum/synthetic_module/proc/handle_part_actuation_query(datum/synthetic_body/body, obj/item/bodypart/part)
	SIGNAL_HANDLER
	if(!part || !has_capability(SYNTH_CAP_ACTUATION) || !is_actuator_ready())
		return NONE
	var/datum/synthetic_mount/source_mount = get_mount()
	if(source_mount?.get_bodypart() != part)
		return NONE
	return TRUE

/datum/synthetic_module/proc/handle_actuator_query(datum/synthetic_body/body, datum/synthetic_interaction/actuator_query/query)
	SIGNAL_HANDLER
	if(!has_capability(SYNTH_CAP_ACTUATION))
		return
	if(query.capability && !has_capability(query.capability))
		return
	if(!is_actuator_ready())
		return
	var/datum/synthetic_mount/source_mount = get_mount()
	var/obj/item/bodypart/part = source_mount?.get_bodypart()
	if(!part)
		return
	if(query.part && part != query.part)
		return
	if(query.owner && part.owner != query.owner)
		return
	if(query.leg_only && part.body_zone != BODY_ZONE_L_LEG && part.body_zone != BODY_ZONE_R_LEG)
		return
	if(query.skip_disabled_parts && part.disabled)
		return
	query.actuators += src
	query.mounts += source_mount
	if(query.step_weight > 0)
		query.power_costs += get_step_power_cost() * query.step_weight
		query.heat_costs += get_step_heat() * query.step_weight

/datum/synthetic_module/proc/handle_module_query(datum/synthetic_body/body, datum/synthetic_interaction/module_query/query)
	SIGNAL_HANDLER
	if(!query.capability || !has_capability(query.capability))
		return
	query.modules += src
	query.mounts += get_mount()
	query.items += get_item()

/datum/synthetic_module/proc/handle_module_status_query(datum/synthetic_body/body, datum/synthetic_interaction/module_status_query/query)
	SIGNAL_HANDLER
	if(query.target && query.target != src)
		return
	if(query.capability && !has_capability(query.capability))
		return
	query.statuses += create_status_snapshot()

// Снимок создаёт сам модуль: общие данные заполняет база, особые — подтип.
/datum/synthetic_module/proc/create_status_snapshot()
	var/datum/synthetic_module_status/status = new()
	status.module = src
	status.name = name
	status.mount = get_mount()
	status.item = get_item()
	status.capabilities = capabilities.Copy()
	status.enabled = enabled
	status.ready = is_actuator_ready()
	status.leak_rate = get_leak_rate()
	var/obj/item/synthetic_module/module_item = astype(get_item(), /obj/item/synthetic_module)
	if(module_item)
		status.thermal_damage = module_item.thermal_damage
	fill_status_snapshot(status)
	return status

/datum/synthetic_module/proc/fill_status_snapshot(datum/synthetic_module_status/status)
	return

// Источник питания модуля. Подтипы хранилищ возвращают свою ячейку.
/datum/synthetic_module/proc/get_power_cell()
	return null

/datum/synthetic_module/proc/get_current_flow()
	return 0

/datum/synthetic_module/proc/is_actuator_ready()
	return FALSE

/datum/synthetic_module/proc/blocks_connection(connection_type)
	return FALSE

// Проверяет, что модуль установлен в целевом разъёме или имеет связь нужного типа.
/datum/synthetic_module/proc/can_reach_mount(datum/synthetic_body/body, datum/synthetic_mount/target_mount, connection_type)
	if(!target_mount)
		return TRUE
	if(!body)
		return FALSE
	var/datum/synthetic_mount/source_mount = get_mount()
	if(!source_mount)
		return FALSE
	if(source_mount == target_mount)
		return TRUE
	return SEND_SIGNAL(body, COMSIG_SYNTHETIC_REQUEST_PATH, source_mount, target_mount, connection_type) ? TRUE : FALSE

/datum/synthetic_module/proc/get_step_power_cost()
	var/obj/item/synthetic_module/item = astype(get_item(), /obj/item/synthetic_module)
	return item ? item.step_power_cost : 0

/datum/synthetic_module/proc/get_step_heat()
	var/obj/item/synthetic_module/item = astype(get_item(), /obj/item/synthetic_module)
	return item ? item.step_heat : 0

/datum/synthetic_module/proc/get_leak_rate()
	return 0

// Локальный запас жидкости модуля. Подтипы резервуаров переопределяют доступ.
/datum/synthetic_module/proc/get_fluid_volume()
	return 0

/datum/synthetic_module/proc/get_fluid_capacity()
	return 0

/datum/synthetic_module/proc/use_fluid(amount)
	return 0

/datum/synthetic_module/proc/give_fluid(amount)
	return 0

/datum/synthetic_link
	var/datum/weakref/from_ref
	var/datum/weakref/to_ref
	var/connection_type = SYNTH_CONN_NONE
	var/throughput = 0
	var/enabled = TRUE

/datum/synthetic_link/New(datum/synthetic_mount/from_mount, datum/synthetic_mount/to_mount, new_connection_type = SYNTH_CONN_NONE, new_throughput = 0)
	. = ..()
	if(from_mount)
		from_ref = WEAKREF(from_mount)
	if(to_mount)
		to_ref = WEAKREF(to_mount)
	connection_type = new_connection_type
	throughput = new_throughput

/datum/synthetic_link/Destroy()
	from_ref = null
	to_ref = null
	return ..()

/datum/synthetic_link/proc/get_from()
	var/datum/synthetic_mount/from_mount = from_ref?.resolve()
	return from_mount

/datum/synthetic_link/proc/get_to()
	var/datum/synthetic_mount/to_mount = to_ref?.resolve()
	return to_mount

/datum/synthetic_link/proc/is_valid()
	return !QDELETED(get_from()) && !QDELETED(get_to())

/datum/synthetic_body
	var/datum/weakref/owner_ref
	var/datum/synthetic_layout/layout
	var/revision = 0
	var/list/mounts = list()
	var/list/modules = list()
	var/list/links = list()
	var/list/capability_index = list()
	var/list/operation_owners = list()
	var/limb_actuation_initialized = FALSE
	var/last_supporting_limbs = -1
	// Последнее известное состояние готовности рук по индексу удержания.
	var/list/arm_ready_state = list()
	// Предупреждение о нехватке энергии на шаг уже показано.
	var/step_power_warned = FALSE
	// Предупреждение о перегреве следующим шагом уже показано.
	var/step_heat_warned = FALSE
	// Приводы сняты с готовности из-за перегрева корпуса.
	var/actuator_thermal_lockout = FALSE
	// Владелец уже предупреждён о приближении к перегреву приводов.
	var/actuator_thermal_warning = FALSE
	// Последняя выборка температуры и сглаженный темп её изменения, K/с.
	var/last_thermal_temperature = 0
	var/last_thermal_sample_time = 0
	var/has_thermal_sample = FALSE
	var/thermal_rate = null
	// Накопленный объём HF, ещё не превращённый в след на полу.
	var/hydraulic_trace_volume = 0

/datum/synthetic_body/New(mob/living/carbon/human/owner)
	. = ..()
	if(!owner || QDELETED(owner))
		qdel(src)
		return
	owner_ref = WEAKREF(owner)
	RegisterSignal(owner, COMSIG_LIVING_LIFE, PROC_REF(on_owner_life))
	RegisterSignal(owner, COMSIG_SYNTHETIC_BODY_CHASSIS_CHANGED, PROC_REF(on_chassis_changed))
	RegisterSignal(owner, COMSIG_SYNTHETIC_BODY_REFRESH, PROC_REF(on_body_refresh))
	RegisterSignal(owner, COMSIG_SYNTHETIC_STEP_AFFORD_CHECK, PROC_REF(on_step_afford_check))
	RegisterSignal(owner, COMSIG_SYNTHETIC_STEP_APPLY, PROC_REF(on_step_apply))
	RegisterSignal(owner, COMSIG_SYNTHETIC_QUERY_ARM_COUNT, PROC_REF(on_query_arm_count))
	RegisterSignal(owner, COMSIG_SYNTHETIC_QUERY_SUPPORTING_LIMBS, PROC_REF(on_query_supporting_limbs))
	RegisterSignal(owner, COMSIG_SYNTHETIC_QUERY_HAND_SIDE, PROC_REF(on_query_hand_side))
	RegisterSignal(owner, COMSIG_SYNTHETIC_QUERY_HELD_HAND, PROC_REF(on_query_held_hand))
	RegisterSignal(owner, COMSIG_SYNTHETIC_QUERY_ACTIVE_ITEM, PROC_REF(on_query_active_item))
	RegisterSignal(owner, COMSIG_SYNTHETIC_UNARMED_BLOCK, PROC_REF(on_unarmed_block))
	RegisterSignal(owner, COMSIG_SYNTHETIC_LEG_ATTACK_CHECK, PROC_REF(on_leg_attack_check))
	RegisterSignal(owner, COMSIG_SYNTHETIC_CAN_PULL_CHECK, PROC_REF(on_can_pull_check))
	RegisterSignal(src, COMSIG_SYNTHETIC_REQUEST_DIAGNOSTICS, PROC_REF(on_request_diagnostics))
	RegisterSignal(src, COMSIG_SYNTHETIC_REQUEST_MODULE_STATUSES, PROC_REF(on_request_module_statuses))
	RegisterSignal(src, COMSIG_SYNTHETIC_REQUEST_MODULES, PROC_REF(on_request_modules))
	RegisterSignal(src, COMSIG_SYNTHETIC_REQUEST_HYDRAULIC_DRIVE, PROC_REF(on_request_hydraulic_drive))
	RegisterSignal(src, COMSIG_SYNTHETIC_REQUEST_ELECTRIC_DRIVE, PROC_REF(on_request_electric_drive))
	RegisterSignal(src, COMSIG_SYNTHETIC_REQUEST_REPAIR_HYDRAULIC_LINE, PROC_REF(on_request_repair_hydraulic_line))
	RegisterSignal(src, COMSIG_SYNTHETIC_REQUEST_TEST_HYDRAULIC_LINE, PROC_REF(on_request_test_hydraulic_line))
	RegisterSignal(src, COMSIG_SYNTHETIC_REQUEST_REPAIR_ELECTRIC_INSULATION, PROC_REF(on_request_repair_electric_insulation))
	RegisterSignal(src, COMSIG_SYNTHETIC_REQUEST_TEST_ELECTRIC_INSULATION, PROC_REF(on_request_test_electric_insulation))
	RegisterSignal(src, COMSIG_SYNTHETIC_REQUEST_TOGGLE_VALVE, PROC_REF(on_request_toggle_valve))
	RegisterSignal(src, COMSIG_SYNTHETIC_REQUEST_UPDATE_ACTUATION, PROC_REF(on_request_update_actuation))
	RegisterSignal(src, COMSIG_SYNTHETIC_REQUEST_PUMP_FLOW, PROC_REF(on_request_pump_flow))
	RegisterSignal(src, COMSIG_SYNTHETIC_REQUEST_CONTROL, PROC_REF(on_request_control))
	RegisterSignal(src, COMSIG_SYNTHETIC_REQUEST_POWER_AVAILABLE, PROC_REF(on_request_power_available))
	RegisterSignal(src, COMSIG_SYNTHETIC_REQUEST_SPEND_ENERGY, PROC_REF(on_request_spend_energy))
	RegisterSignal(src, COMSIG_SYNTHETIC_REQUEST_FLUID, PROC_REF(on_request_fluid))
	RegisterSignal(src, COMSIG_SYNTHETIC_REQUEST_USE_FLUID, PROC_REF(on_request_use_fluid))
	RegisterSignal(src, COMSIG_SYNTHETIC_REQUEST_HYDRAULIC_LEAK_TRACE, PROC_REF(on_request_hydraulic_leak_trace))
	RegisterSignal(src, COMSIG_SYNTHETIC_REQUEST_PATH, PROC_REF(on_request_path))
	RegisterSignal(src, COMSIG_SYNTHETIC_REQUEST_ADD_LINK, PROC_REF(on_request_add_link))

/datum/synthetic_body/Destroy()
	var/mob/living/carbon/human/owner = get_owner()
	if(owner)
		UnregisterSignal(owner, list(
			COMSIG_LIVING_LIFE,
			COMSIG_SYNTHETIC_BODY_CHASSIS_CHANGED,
			COMSIG_SYNTHETIC_BODY_REFRESH,
			COMSIG_SYNTHETIC_STEP_AFFORD_CHECK,
			COMSIG_SYNTHETIC_STEP_APPLY,
			COMSIG_SYNTHETIC_QUERY_ARM_COUNT,
			COMSIG_SYNTHETIC_QUERY_SUPPORTING_LIMBS,
			COMSIG_SYNTHETIC_QUERY_HAND_SIDE,
			COMSIG_SYNTHETIC_QUERY_HELD_HAND,
			COMSIG_SYNTHETIC_QUERY_ACTIVE_ITEM,
			COMSIG_SYNTHETIC_UNARMED_BLOCK,
			COMSIG_SYNTHETIC_LEG_ATTACK_CHECK,
			COMSIG_SYNTHETIC_CAN_PULL_CHECK
		))
	UnregisterSignal(src, list(
		COMSIG_SYNTHETIC_REQUEST_DIAGNOSTICS,
		COMSIG_SYNTHETIC_REQUEST_MODULE_STATUSES,
		COMSIG_SYNTHETIC_REQUEST_MODULES,
		COMSIG_SYNTHETIC_REQUEST_HYDRAULIC_DRIVE,
		COMSIG_SYNTHETIC_REQUEST_ELECTRIC_DRIVE,
		COMSIG_SYNTHETIC_REQUEST_REPAIR_HYDRAULIC_LINE,
		COMSIG_SYNTHETIC_REQUEST_TEST_HYDRAULIC_LINE,
		COMSIG_SYNTHETIC_REQUEST_REPAIR_ELECTRIC_INSULATION,
		COMSIG_SYNTHETIC_REQUEST_TEST_ELECTRIC_INSULATION,
		COMSIG_SYNTHETIC_REQUEST_TOGGLE_VALVE,
		COMSIG_SYNTHETIC_REQUEST_UPDATE_ACTUATION,
		COMSIG_SYNTHETIC_REQUEST_PUMP_FLOW,
		COMSIG_SYNTHETIC_REQUEST_CONTROL,
		COMSIG_SYNTHETIC_REQUEST_POWER_AVAILABLE,
		COMSIG_SYNTHETIC_REQUEST_SPEND_ENERGY,
		COMSIG_SYNTHETIC_REQUEST_FLUID,
		COMSIG_SYNTHETIC_REQUEST_USE_FLUID,
		COMSIG_SYNTHETIC_REQUEST_HYDRAULIC_LEAK_TRACE,
		COMSIG_SYNTHETIC_REQUEST_PATH,
		COMSIG_SYNTHETIC_REQUEST_ADD_LINK
	))
	if(owner && !QDELETED(owner))
		owner.remove_movespeed_modifier(/datum/movespeed_modifier/synthetic_hydraulic_gait)
	QDEL_LIST(links)
	for(var/datum/synthetic_module/module as anything in modules)
		if(!QDELETED(module))
			module.on_removed(src)
	for(var/operation_id in operation_owners.Copy())
		var/datum/synthetic_module/operation_owner = operation_owners[operation_id]
		if(!QDELETED(operation_owner))
			operation_owner.UnregisterSignal(src, get_operation_signal(operation_id))
	operation_owners.Cut()
	modules.Cut()
	mounts.Cut()
	capability_index.Cut()
	arm_ready_state.Cut()
	layout = null
	owner_ref = null
	return ..()

/datum/synthetic_body/proc/get_owner()
	var/mob/living/carbon/human/owner = owner_ref?.resolve()
	return owner

/datum/synthetic_body/proc/on_owner_life(datum/source, seconds, times_fired)
	SIGNAL_HANDLER
	process_tick(seconds)

/datum/synthetic_body/proc/on_chassis_changed(datum/source, datum/component/synthetic_chassis/chassis)
	SIGNAL_HANDLER
	refresh_chassis()

/datum/synthetic_body/proc/on_body_refresh(datum/source)
	SIGNAL_HANDLER
	var/mob/living/carbon/human/owner = get_owner()
	if(!owner || QDELETED(owner))
		return
	if(layout)
		for(var/part in owner.bodyparts)
			if(istype(part, /obj/item/bodypart))
				layout.apply_to_bodypart(part)
	refresh_chassis()

/datum/synthetic_body/proc/on_step_afford_check(datum/source)
	SIGNAL_HANDLER
	var/mob/living/carbon/human/owner = get_owner()
	if(!owner || QDELETED(owner))
		return NONE
	if(owner.stat != CONSCIOUS || owner.lying || !isturf(owner.loc) || !owner.has_gravity(owner.loc))
		return NONE
	if(owner.movement_type & (FLYING | FLOATING | VENTCRAWLING))
		return NONE
	if(!limb_actuation_initialized)
		return NONE
	var/step_weight = (owner.m_intent == MOVE_INTENT_RUN) ? SYNTH_RUN_STEP_MULTIPLIER : 1
	var/step_result = check_locomotion_step(owner, step_weight)
	if(step_result & SYNTH_STEP_NO_ENERGY)
		if(!step_power_warned)
			step_power_warned = TRUE
			to_chat(owner, span_warning("Недостаточно энергии для следующего шага."))
		return SYNTH_STEP_NO_ENERGY
	step_power_warned = FALSE
	if(step_result & SYNTH_STEP_OVERHEAT)
		if(!step_heat_warned)
			step_heat_warned = TRUE
			to_chat(owner, span_warning("Следующий шаг перегреет приводы и отключит их. Дождитесь охлаждения."))
		return SYNTH_STEP_OVERHEAT
	step_heat_warned = FALSE
	return NONE

/datum/synthetic_body/proc/on_step_apply(datum/source)
	SIGNAL_HANDLER
	var/mob/living/carbon/human/owner = get_owner()
	if(!owner || QDELETED(owner) || owner.stat == DEAD || (owner.movement_type & FLYING))
		return NONE
	if(!limb_actuation_initialized)
		return NONE
	var/step_weight = (owner.m_intent == MOVE_INTENT_RUN) ? SYNTH_RUN_STEP_MULTIPLIER : 1
	var/old_hud_level = owner.get_nutrition_hud_level(owner.nutrition)
	if(!apply_locomotion_step(owner, step_weight))
		return NONE
	var/new_hud_level = owner.get_nutrition_hud_level(owner.nutrition)
	if(new_hud_level != old_hud_level)
		owner.update_hunger_and_thirst_hud(update_hunger = TRUE, nutrition_level = new_hud_level)
	return SYNTH_STEP_APPLIED

/datum/synthetic_body/proc/on_query_arm_count(datum/source, datum/synthetic_interaction/limb_count_query/query)
	SIGNAL_HANDLER
	var/mob/living/carbon/human/owner = get_owner()
	if(!owner || QDELETED(owner) || !query.check_disabled || query.count <= 0)
		return
	if(!layout || !limb_actuation_initialized)
		return
	for(var/obj/item/bodypart/arm as anything in owner.bodyparts)
		if(!arm || QDELETED(arm))
			continue
		if(arm.body_part != ARM_LEFT && arm.body_part != ARM_RIGHT)
			continue
		if(!arm.disabled && !is_bodypart_actuated(arm))
			query.count = max(query.count - 1, 0)

/datum/synthetic_body/proc/on_query_supporting_limbs(datum/source, datum/synthetic_interaction/limb_count_query/query)
	SIGNAL_HANDLER
	var/mob/living/carbon/human/owner = get_owner()
	if(!owner || QDELETED(owner) || !query.check_disabled || query.count <= 0)
		return
	if(!layout || !limb_actuation_initialized)
		return
	if(HAS_TRAIT(owner, TRAIT_NAGA_ANATOMY))
		var/obj/item/bodypart/tail = owner.get_bodypart(BODY_ZONE_L_LEG)
		if(tail && !tail.disabled && !is_bodypart_actuated(tail))
			query.count = 0
		return
	for(var/part in owner.bodyparts)
		var/obj/item/bodypart/leg = part
		if(!istype(leg) || leg.disabled)
			continue
		if(leg.body_part != LEG_LEFT && leg.body_part != LEG_RIGHT)
			continue
		if(!is_bodypart_actuated(leg))
			query.count = max(query.count - 1, 0)

/datum/synthetic_body/proc/on_query_hand_side(datum/source, datum/synthetic_interaction/hand_side_query/query)
	SIGNAL_HANDLER
	var/mob/living/carbon/human/owner = get_owner()
	if(!owner || QDELETED(owner) || !layout || !limb_actuation_initialized)
		return
	for(var/obj/item/bodypart/arm as anything in owner.hand_bodyparts)
		if(!arm || QDELETED(arm))
			continue
		if(query.left_hand)
			if(!(arm.held_index % 2))
				continue
		else
			if(arm.held_index % 2)
				continue
		if(!arm.disabled && is_bodypart_actuated(arm))
			return
	query.available = FALSE

/datum/synthetic_body/proc/on_query_held_hand(datum/source, datum/synthetic_interaction/held_hand_query/query)
	SIGNAL_HANDLER
	if(!layout || !limb_actuation_initialized)
		return
	query.usable = is_bodypart_actuated(query.hand) ? TRUE : FALSE

/datum/synthetic_body/proc/on_query_active_item(datum/source, datum/synthetic_interaction/active_item_query/query)
	SIGNAL_HANDLER
	if(!layout || !limb_actuation_initialized)
		return
	var/obj/item/bodypart/arm = query.arm
	if(!arm || QDELETED(arm) || arm.disabled)
		return
	if(!is_bodypart_actuated(arm))
		query.item = null

/datum/synthetic_body/proc/on_unarmed_block(datum/source)
	SIGNAL_HANDLER
	var/mob/living/carbon/human/owner = get_owner()
	if(!owner || QDELETED(owner) || !layout || !limb_actuation_initialized)
		return NONE
	var/obj/item/bodypart/arm = owner.get_active_hand()
	if(!arm || QDELETED(arm) || arm.disabled)
		return NONE
	if(is_bodypart_actuated(arm))
		return NONE
	to_chat(owner, span_warning("Активная рука не двигается: привод не готов."))
	return TRUE

/datum/synthetic_body/proc/on_leg_attack_check(datum/source, atom/target, intent)
	SIGNAL_HANDLER
	var/mob/living/carbon/human/owner = get_owner()
	if(!owner || QDELETED(owner) || intent != INTENT_HARM || !ishuman(target) || owner.mind?.martial_art)
		return NONE
	if(!layout || !limb_actuation_initialized)
		return NONE
	var/obj/item/bodypart/arm = owner.get_active_hand()
	if(!arm || QDELETED(arm) || arm.disabled || is_bodypart_actuated(arm))
		return NONE
	var/mob/living/carbon/human/human_target = target
	var/attack_verb = owner.dna?.species?.attack_verb
	var/can_kick = owner.get_num_supporting_limbs() > 0
	if(attack_verb == ATTACK_EFFECT_KICK && !can_kick)
		attack_verb = ATTACK_EFFECT_PUNCH
	if(!(human_target.mobility_flags & MOBILITY_STAND) && can_kick)
		attack_verb = ATTACK_EFFECT_KICK
	return attack_verb == ATTACK_EFFECT_KICK ? TRUE : NONE

/datum/synthetic_body/proc/on_can_pull_check(datum/source, datum/synthetic_interaction/pull_query/query)
	SIGNAL_HANDLER
	var/mob/living/carbon/human/owner = get_owner()
	if(!owner || QDELETED(owner))
		return
	if(owner.has_tail() || HAS_TRAIT(owner, TRAIT_NAGA_ANATOMY))
		return
	if(!layout || !limb_actuation_initialized)
		return
	query.allowed = owner.get_num_arms(TRUE) > 0

/datum/synthetic_body/proc/on_request_diagnostics(datum/source, datum/synthetic_interaction/diagnostics_query/query)
	SIGNAL_HANDLER
	if(!query)
		return
	query.lines = get_diagnostic_lines()

/datum/synthetic_body/proc/on_request_module_statuses(datum/source, datum/synthetic_interaction/module_status_query/query)
	SIGNAL_HANDLER
	if(!query)
		return
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_QUERY_MODULE_STATUSES, query)

/datum/synthetic_body/proc/on_request_modules(datum/source, datum/synthetic_interaction/module_query/query)
	SIGNAL_HANDLER
	if(!query)
		return
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_QUERY_MODULES, query)

/datum/synthetic_body/proc/on_request_hydraulic_drive(datum/source, datum/synthetic_interaction/drive_query/query)
	SIGNAL_HANDLER
	if(!query || !query.part)
		return
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_QUERY_HYDRAULIC_DRIVE, query)

/datum/synthetic_body/proc/on_request_electric_drive(datum/source, datum/synthetic_interaction/drive_query/query)
	SIGNAL_HANDLER
	if(!query || !query.part)
		return
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_QUERY_ELECTRIC_DRIVE, query)

/datum/synthetic_body/proc/on_request_repair_hydraulic_line(datum/source, datum/synthetic_interaction/drive_action/repair/query)
	SIGNAL_HANDLER
	if(!query || !query.target)
		return
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_REPAIR_HYDRAULIC_LINE, query)

/datum/synthetic_body/proc/on_request_test_hydraulic_line(datum/source, datum/synthetic_interaction/drive_action/test/query)
	SIGNAL_HANDLER
	if(!query || !query.target)
		return
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_TEST_HYDRAULIC_LINE, query)

/datum/synthetic_body/proc/on_request_repair_electric_insulation(datum/source, datum/synthetic_interaction/drive_action/repair/query)
	SIGNAL_HANDLER
	if(!query || !query.target)
		return
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_REPAIR_ELECTRIC_INSULATION, query)

/datum/synthetic_body/proc/on_request_test_electric_insulation(datum/source, datum/synthetic_interaction/drive_action/test/query)
	SIGNAL_HANDLER
	if(!query || !query.target)
		return
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_TEST_ELECTRIC_INSULATION, query)

/datum/synthetic_body/proc/on_request_toggle_valve(datum/source, datum/synthetic_interaction/valve_toggle/query)
	SIGNAL_HANDLER
	if(!query || !query.valve)
		return
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_TOGGLE_VALVE, query)

/datum/synthetic_body/proc/on_request_update_actuation(datum/source)
	SIGNAL_HANDLER
	update_limb_actuation_state()

/datum/synthetic_body/proc/on_request_pump_flow(datum/source, datum/synthetic_interaction/pump_flow/query)
	SIGNAL_HANDLER
	if(!query)
		return
	if(query.mount && mounts[query.mount.id] != query.mount)
		return
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_QUERY_PUMP_FLOW, query)

/datum/synthetic_body/proc/on_request_control(datum/source, datum/synthetic_mount/mount)
	SIGNAL_HANDLER
	if(!mount || mounts[mount.id] != mount)
		return NONE
	return SEND_SIGNAL(src, COMSIG_SYNTHETIC_QUERY_CONTROL, mount) ? TRUE : NONE

/datum/synthetic_body/proc/on_request_power_available(datum/source, datum/synthetic_mount/mount)
	SIGNAL_HANDLER
	return has_power_for_mount(mount) ? TRUE : NONE

/datum/synthetic_body/proc/on_request_spend_energy(datum/source, datum/synthetic_interaction/power_spend/query)
	SIGNAL_HANDLER
	if(!query)
		return
	query.spent = spend_energy_for_mount(query.mount, query.amount)

/datum/synthetic_body/proc/on_request_fluid(datum/source, datum/synthetic_interaction/fluid/query)
	SIGNAL_HANDLER
	if(!query)
		return
	var/datum/synthetic_interaction/fluid/state = query_fluid_state(query.mount)
	if(!state)
		return
	query.volume = state.volume
	query.capacity = state.capacity

/datum/synthetic_body/proc/on_request_use_fluid(datum/source, datum/synthetic_interaction/fluid_transfer/query)
	SIGNAL_HANDLER
	if(!query)
		return
	query.moved = use_fluid_for_mount(query.mount, query.amount)

/datum/synthetic_body/proc/on_request_hydraulic_leak_trace(datum/source, amount)
	SIGNAL_HANDLER
	record_hydraulic_leak_trace(amount)

/datum/synthetic_body/proc/on_request_path(datum/source, datum/synthetic_mount/from_mount, datum/synthetic_mount/to_mount, connection_type)
	SIGNAL_HANDLER
	if(!from_mount || !to_mount || !connection_type)
		return NONE
	return path_exists(from_mount, to_mount, connection_type) ? TRUE : NONE

/datum/synthetic_body/proc/on_request_add_link(datum/source, datum/synthetic_mount/from_mount, datum/synthetic_mount/to_mount, connection_type, throughput = 0)
	SIGNAL_HANDLER
	return add_link(from_mount, to_mount, connection_type, throughput) ? TRUE : NONE

/datum/synthetic_body/proc/commit_change()
	revision++
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_REVISION_CHANGED, revision)

/datum/synthetic_body/proc/add_mount(datum/synthetic_mount/mount)
	if(!istype(mount) || !mount.id || mounts[mount.id])
		return FALSE
	mounts[mount.id] = mount
	commit_change()
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_MOUNT_ADDED, mount)
	return TRUE

/datum/synthetic_body/proc/remove_mount(datum/synthetic_mount/mount)
	if(!istype(mount) || mounts[mount.id] != mount)
		return FALSE
	var/datum/synthetic_module/module = mount.get_module()
	if(module && (module in modules))
		unregister_module(module)
	for(var/datum/synthetic_link/link as anything in links.Copy())
		if(link.get_from() == mount || link.get_to() == mount)
			remove_link(link)
	mounts.Remove(mount.id)
	commit_change()
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_MOUNT_REMOVED, mount)
	return TRUE

/datum/synthetic_body/proc/register_module(datum/synthetic_module/module)
	if(!istype(module) || (module in modules))
		return FALSE
	var/datum/synthetic_mount/mount = module.get_mount()
	if(!mount || mounts[mount.id] != mount)
		return FALSE
	modules += module
	sortTim(modules, GLOBAL_PROC_REF(cmp_synthetic_module_priority))
	for(var/capability as anything in module.capabilities)
		var/list/providers = capability_index[capability]
		if(!providers)
			providers = list()
			capability_index[capability] = providers
		if(!(module in providers))
			providers += module
	module.on_installed(src)
	commit_change()
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_MODULE_ADDED, module)
	for(var/capability as anything in module.capabilities)
		SEND_SIGNAL(src, COMSIG_SYNTHETIC_CAPABILITY_CHANGED, capability, TRUE)
	if(module.has_capability(SYNTH_CAP_POWER_STORAGE))
		var/mob/living/carbon/human/owner = get_owner()
		if(owner && !QDELETED(owner))
			owner.sync_modular_synth_battery()
	return TRUE

/datum/synthetic_body/proc/unregister_module(datum/synthetic_module/module)
	if(!(module in modules))
		return null
	var/power_storage_changed = module.has_capability(SYNTH_CAP_POWER_STORAGE)
	module.on_removed(src)
	for(var/operation_id in operation_owners.Copy())
		if(operation_owners[operation_id] == module)
			unregister_operation(operation_id)
	for(var/capability as anything in module.capabilities)
		var/list/providers = capability_index[capability]
		if(!providers)
			continue
		providers -= module
		if(!length(providers))
			capability_index.Remove(capability)
	modules -= module
	commit_change()
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_MODULE_REMOVED, module)
	for(var/capability as anything in module.capabilities)
		SEND_SIGNAL(src, COMSIG_SYNTHETIC_CAPABILITY_CHANGED, capability, FALSE)
	if(power_storage_changed)
		var/mob/living/carbon/human/owner = get_owner()
		if(owner && !QDELETED(owner))
			owner.sync_modular_synth_battery()
	return module

/datum/synthetic_body/proc/refresh_chassis()
	var/mob/living/carbon/human/owner = get_owner()
	if(!owner)
		return
	var/list/datum/synthetic_mount/live_mounts = list()
	var/list/datum/synthetic_module/live_modules = list()
	for(var/part in owner.bodyparts)
		if(!istype(part, /obj/item/bodypart))
			continue
		var/obj/item/bodypart/bodypart = part
		if(QDELETED(bodypart))
			continue
		var/datum/component/synthetic_chassis/chassis = bodypart.GetComponent(/datum/component/synthetic_chassis)
		if(!chassis)
			continue
		for(var/mount_id in chassis.mounts)
			var/datum/synthetic_mount/mount = chassis.mounts[mount_id]
			if(mount && !QDELETED(mount))
				live_mounts += mount
		for(var/datum/synthetic_module/module as anything in chassis.modules)
			if(module && !QDELETED(module))
				live_modules += module
	for(var/datum/synthetic_module/module as anything in modules.Copy())
		if(!(module in live_modules))
			unregister_module(module)
	for(var/mount_id in mounts.Copy())
		var/datum/synthetic_mount/mount = mounts[mount_id]
		if(!(mount in live_mounts))
			remove_mount(mount)
	for(var/datum/synthetic_mount/mount as anything in live_mounts)
		if(!mounts[mount.id])
			add_mount(mount)
	for(var/datum/synthetic_module/module as anything in live_modules)
		if(!(module in modules))
			register_module(module)
	if(layout)
		layout.reconcile_links(src)

/datum/synthetic_body/proc/add_link(datum/synthetic_mount/from_mount, datum/synthetic_mount/to_mount, connection_type = SYNTH_CONN_NONE, throughput = 0)
	if(!istype(from_mount) || !istype(to_mount) || from_mount == to_mount || !connection_type)
		return null
	if(mounts[from_mount.id] != from_mount || mounts[to_mount.id] != to_mount)
		return null
	if((from_mount.connectors & connection_type) != connection_type || (to_mount.connectors & connection_type) != connection_type)
		return null
	if(throughput < 0)
		return null
	for(var/datum/synthetic_link/link as anything in links)
		if(link.connection_type == connection_type && ((link.get_from() == from_mount && link.get_to() == to_mount) || (link.get_from() == to_mount && link.get_to() == from_mount)))
			return null
	var/datum/synthetic_link/link = new(from_mount, to_mount, connection_type, throughput)
	links += link
	commit_change()
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_LINK_ADDED, link)
	return link

/datum/synthetic_body/proc/remove_link(datum/synthetic_link/link)
	if(!(link in links))
		return FALSE
	links -= link
	commit_change()
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_LINK_REMOVED, link)
	return TRUE

/datum/synthetic_body/proc/path_exists(datum/synthetic_mount/from_mount, datum/synthetic_mount/to_mount, connection_type)
	if(!istype(from_mount) || !istype(to_mount) || !connection_type || from_mount == to_mount)
		return FALSE
	if(mounts[from_mount.id] != from_mount || mounts[to_mount.id] != to_mount)
		return FALSE
	var/datum/synthetic_interaction/connection_block/query = new()
	query.connection_type = connection_type
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_QUERY_CONNECTION_BLOCK, query)
	var/list/queue = list(from_mount)
	var/list/visited = list()
	while(length(queue))
		var/datum/synthetic_mount/current = queue[1]
		queue.Cut(1, 2)
		if(current in visited)
			continue
		visited += current
		if(current in query.blocked)
			continue
		for(var/datum/synthetic_link/link as anything in links)
			if(!link.enabled || (link.connection_type & connection_type) != connection_type)
				continue
			if(link.get_from() != current)
				continue
			var/datum/synthetic_mount/next_mount = link.get_to()
			if(next_mount == to_mount)
				return TRUE
			if(next_mount && !(next_mount in visited))
				queue += next_mount
	return FALSE

/datum/synthetic_body/proc/has_capability(capability)
	return LAZYLEN(capability_index[capability])

/datum/synthetic_body/proc/query_modules(capability)
	var/datum/synthetic_interaction/module_query/query = new()
	query.capability = capability
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_QUERY_MODULES, query)
	return query

/datum/synthetic_body/proc/query_module_statuses(capability = null)
	var/datum/synthetic_interaction/module_status_query/query = new()
	query.capability = capability
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_QUERY_MODULE_STATUSES, query)
	return query

/datum/synthetic_body/proc/get_module_status(datum/synthetic_module/module)
	if(!module)
		return null
	var/datum/synthetic_interaction/module_status_query/query = new()
	query.target = module
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_QUERY_MODULE_STATUSES, query)
	return length(query.statuses) ? query.statuses[1] : null

/datum/synthetic_body/proc/get_capability_providers(capability)
	var/datum/synthetic_interaction/module_query/query = query_modules(capability)
	return query.modules

/datum/synthetic_body/proc/query_hydraulic_drives(obj/item/bodypart/part = null, require_damage_leak = FALSE, require_line_test = FALSE, require_not_thermal_damage = FALSE)
	var/datum/synthetic_interaction/drive_query/query = new()
	query.part = part
	query.require_damage_leak = require_damage_leak
	query.require_line_test = require_line_test
	query.require_not_thermal_damage = require_not_thermal_damage
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_QUERY_HYDRAULIC_DRIVE, query)
	return query

/datum/synthetic_body/proc/get_hydraulic_drive_for_part(obj/item/bodypart/part, require_damage_leak = FALSE, require_line_test = FALSE)
	if(!part)
		return null
	var/datum/synthetic_interaction/drive_query/query = query_hydraulic_drives(part, require_damage_leak, require_line_test)
	return length(query.drives) ? query.drives[1] : null

/datum/synthetic_body/proc/query_electric_drives(obj/item/bodypart/part = null, require_insulation_damage = FALSE, require_insulation_test = FALSE, require_not_thermal_damage = FALSE)
	var/datum/synthetic_interaction/drive_query/query = new()
	query.part = part
	query.require_insulation_damage = require_insulation_damage
	query.require_insulation_test = require_insulation_test
	query.require_not_thermal_damage = require_not_thermal_damage
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_QUERY_ELECTRIC_DRIVE, query)
	return query

/datum/synthetic_body/proc/get_electric_drive_for_part(obj/item/bodypart/part, require_insulation_damage = FALSE, require_insulation_test = FALSE)
	if(!part)
		return null
	var/datum/synthetic_interaction/drive_query/query = query_electric_drives(part, require_insulation_damage, require_insulation_test)
	return length(query.drives) ? query.drives[1] : null

/datum/synthetic_body/proc/repair_hydraulic_line(datum/synthetic_module/hydraulic_drive/drive)
	if(!drive)
		return FALSE
	var/datum/synthetic_interaction/drive_action/repair/query = new()
	query.target = drive
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_REPAIR_HYDRAULIC_LINE, query)
	return query.handled && query.repaired

/datum/synthetic_body/proc/test_hydraulic_line(datum/synthetic_module/hydraulic_drive/drive)
	if(!drive)
		return "Привод недоступен."
	var/datum/synthetic_interaction/drive_action/test/query = new()
	query.target = drive
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_TEST_HYDRAULIC_LINE, query)
	if(!query.handled)
		return "Привод недоступен."
	return query.failure

/datum/synthetic_body/proc/repair_electric_insulation(datum/synthetic_module/electric_drive/drive)
	if(!drive)
		return FALSE
	var/datum/synthetic_interaction/drive_action/repair/query = new()
	query.target = drive
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_REPAIR_ELECTRIC_INSULATION, query)
	return query.handled && query.repaired

/datum/synthetic_body/proc/test_electric_insulation(datum/synthetic_module/electric_drive/drive)
	if(!drive)
		return "Привод недоступен."
	var/datum/synthetic_interaction/drive_action/test/query = new()
	query.target = drive
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_TEST_ELECTRIC_INSULATION, query)
	if(!query.handled)
		return "Привод недоступен."
	return query.failure

/datum/synthetic_body/proc/toggle_valve(datum/synthetic_module/valve)
	if(!valve)
		return null
	var/datum/synthetic_interaction/valve_toggle/query = new()
	query.valve = valve
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_TOGGLE_VALVE, query)
	return query

/datum/synthetic_body/proc/get_power_cells()
	var/datum/synthetic_interaction/power_cells/query = new()
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_QUERY_POWER_CELLS, query)
	return query.cells

/datum/synthetic_body/proc/get_power_cells_for_mount(datum/synthetic_mount/mount)
	if(!mount || mounts[mount.id] != mount)
		return list()
	var/datum/synthetic_interaction/power_cells/query = new(mount)
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_QUERY_POWER_CELLS, query)
	return query.cells

/datum/synthetic_body/proc/get_energy_available()
	var/total = 0
	for(var/obj/item/stock_parts/cell/cell as anything in get_power_cells())
		if(!QDELETED(cell))
			total += max(cell.charge, 0)
	return total

/datum/synthetic_body/proc/get_pump_flow()
	var/datum/synthetic_interaction/pump_flow/query = new()
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_QUERY_PUMP_FLOW, query)
	return query.flow

/datum/synthetic_body/proc/get_pump_flow_for_mount(datum/synthetic_mount/mount)
	if(!mount || mounts[mount.id] != mount)
		return 0
	var/datum/synthetic_interaction/pump_flow/query = new(mount)
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_QUERY_PUMP_FLOW, query)
	return query.flow

/datum/synthetic_body/proc/has_control_for_mount(datum/synthetic_mount/mount)
	if(!mount || mounts[mount.id] != mount)
		return FALSE
	return SEND_SIGNAL(src, COMSIG_SYNTHETIC_QUERY_CONTROL, mount) ? TRUE : FALSE

/datum/synthetic_body/proc/spend_energy(amount)
	if(!isnum(amount) || amount <= 0)
		return 0
	var/datum/synthetic_interaction/power_spend/query = new(null, amount)
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_SPEND_POWER, query)
	if(query.spent > 0)
		var/mob/living/carbon/human/owner = get_owner()
		if(owner && !QDELETED(owner))
			owner.sync_synth_nutrition()
	return query.spent

/datum/synthetic_body/proc/spend_energy_for_mount(datum/synthetic_mount/mount, amount)
	if(!mount || mounts[mount.id] != mount || !isnum(amount) || amount <= 0)
		return 0
	var/datum/synthetic_interaction/power_spend/query = new(mount, amount)
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_SPEND_POWER, query)
	if(query.spent > 0)
		var/mob/living/carbon/human/owner = get_owner()
		if(owner && !QDELETED(owner))
			owner.sync_synth_nutrition()
	return query.spent

/datum/synthetic_body/proc/has_power_for_mount(datum/synthetic_mount/mount)
	for(var/obj/item/stock_parts/cell/cell as anything in get_power_cells_for_mount(mount))
		if(!QDELETED(cell) && cell.charge > 0)
			return TRUE
	return FALSE

/datum/synthetic_body/proc/query_fluid_state(datum/synthetic_mount/mount = null)
	if(mount && mounts[mount.id] != mount)
		return null
	var/datum/synthetic_interaction/fluid/query = new(mount)
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_QUERY_FLUID, query)
	return query

/datum/synthetic_body/proc/get_fluid_volume()
	var/datum/synthetic_interaction/fluid/query = query_fluid_state()
	return query ? query.volume : 0

/datum/synthetic_body/proc/get_fluid_capacity()
	var/datum/synthetic_interaction/fluid/query = query_fluid_state()
	return query ? query.capacity : 0

/datum/synthetic_body/proc/get_fluid_volume_for_mount(datum/synthetic_mount/mount)
	var/datum/synthetic_interaction/fluid/query = query_fluid_state(mount)
	return query ? query.volume : 0

/datum/synthetic_body/proc/get_fluid_capacity_for_mount(datum/synthetic_mount/mount)
	var/datum/synthetic_interaction/fluid/query = query_fluid_state(mount)
	return query ? query.capacity : 0

/datum/synthetic_body/proc/use_fluid(amount)
	if(!isnum(amount) || amount <= 0)
		return 0
	var/datum/synthetic_interaction/fluid_transfer/query = new(null, amount)
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_USE_FLUID, query)
	return query.moved

/datum/synthetic_body/proc/use_fluid_for_mount(datum/synthetic_mount/mount, amount)
	if(!mount || mounts[mount.id] != mount || !isnum(amount) || amount <= 0)
		return 0
	var/datum/synthetic_interaction/fluid_transfer/query = new(mount, amount)
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_USE_FLUID, query)
	return query.moved

/datum/synthetic_body/proc/give_fluid(amount)
	if(!isnum(amount) || amount <= 0)
		return 0
	var/datum/synthetic_interaction/fluid_transfer/query = new(null, amount)
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_GIVE_FLUID, query)
	return query.moved

/datum/synthetic_body/proc/process_tick(seconds)
	if(!isnum(seconds) || seconds <= 0)
		return
	var/mob/living/carbon/human/owner = get_owner()
	if(!owner || QDELETED(owner) || owner.stat == DEAD)
		return
	if(has_thermal_sample)
		var/elapsed_ds = world.time - last_thermal_sample_time
		if(elapsed_ds > 30 SECONDS)
			thermal_rate = null
		else if(elapsed_ds > 0)
			var/instant_rate = (owner.bodytemperature - last_thermal_temperature) / (elapsed_ds / (1 SECONDS))
			if(isnum(thermal_rate))
				thermal_rate = thermal_rate * (1 - SYNTH_THERMAL_RATE_SMOOTHING) + instant_rate * SYNTH_THERMAL_RATE_SMOOTHING
			else
				thermal_rate = instant_rate
	last_thermal_temperature = owner.bodytemperature
	last_thermal_sample_time = world.time
	has_thermal_sample = TRUE
	if(!actuator_thermal_lockout && owner.bodytemperature >= SYNTH_ACTUATOR_OVERHEAT_TEMP)
		actuator_thermal_lockout = TRUE
		actuator_thermal_warning = TRUE
		to_chat(owner, span_warning("Перегрев корпуса: приводы отключены до охлаждения до [round(SYNTH_ACTUATOR_RECOVERY_TEMP - T0C, 1)] °C. Нагрев до [round(SYNTH_ACTUATOR_THERMAL_DAMAGE_TEMP - T0C, 1)] °C приведёт к их стойкому повреждению."))
	else if(actuator_thermal_lockout && owner.bodytemperature <= SYNTH_ACTUATOR_RECOVERY_TEMP)
		actuator_thermal_lockout = FALSE
		actuator_thermal_warning = FALSE
		to_chat(owner, span_notice("Температура корпуса снижена: тепловое отключение снято."))
	else if(!actuator_thermal_lockout)
		if(!actuator_thermal_warning && owner.bodytemperature >= SYNTH_ACTUATOR_HEAT_WARNING_TEMP)
			actuator_thermal_warning = TRUE
			to_chat(owner, span_warning("Температура корпуса приближается к перегреву: при [round(SYNTH_ACTUATOR_OVERHEAT_TEMP - T0C, 1)] °C приводы отключатся, при [round(SYNTH_ACTUATOR_THERMAL_DAMAGE_TEMP - T0C, 1)] °C получат стойкое повреждение."))
		else if(actuator_thermal_warning && owner.bodytemperature <= SYNTH_ACTUATOR_RECOVERY_TEMP)
			actuator_thermal_warning = FALSE
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_PROCESS_RESOURCES, seconds)
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_PROCESS_THERMAL, seconds)
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_PROCESS_ACTUATION, seconds)
	update_limb_actuation_state()

/datum/synthetic_body/proc/get_thermal_forecast_text()
	var/mob/living/carbon/human/owner = get_owner()
	if(!owner || QDELETED(owner))
		return ""
	if(owner.bodytemperature >= SYNTH_ACTUATOR_THERMAL_DAMAGE_TEMP)
		return "Прогноз температуры: порог стойкого повреждения приводов уже достигнут."
	if(!isnum(thermal_rate))
		return "Прогноз температуры: нет данных."
	if(thermal_rate <= SYNTH_THERMAL_RATE_STABLE)
		return "Температура корпуса стабильна или снижается."
	var/target_temperature
	var/target_label
	if(actuator_thermal_lockout)
		target_temperature = SYNTH_ACTUATOR_THERMAL_DAMAGE_TEMP
		target_label = "стойкого повреждения приводов"
	else
		target_temperature = SYNTH_ACTUATOR_OVERHEAT_TEMP
		target_label = "отключения приводов"
	var/seconds_to_target = max((target_temperature - owner.bodytemperature) / thermal_rate, 0)
	if(seconds_to_target < 1)
		return "Прогноз температуры: до [target_label] меньше секунды при текущем темпе нагрева."
	return "Прогноз температуры: до [target_label] примерно [DisplayTimeText(seconds_to_target * 10, 1)] при текущем темпе нагрева."

/datum/synthetic_body/proc/get_operation_signal(operation_id)
	return "synthetic_operation_[operation_id]"

/datum/synthetic_body/proc/register_operation(operation_id, datum/synthetic_module/module, proctype)
	if(!istext(operation_id) || !operation_id || !proctype || !istype(module) || !(module in modules) || operation_owners[operation_id])
		return FALSE
	module.RegisterSignal(src, get_operation_signal(operation_id), proctype)
	operation_owners[operation_id] = module
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_OPERATION_ADDED, operation_id, module)
	return TRUE

/datum/synthetic_body/proc/unregister_operation(operation_id)
	var/datum/synthetic_module/owner = operation_owners[operation_id]
	if(!owner)
		return FALSE
	owner.UnregisterSignal(src, get_operation_signal(operation_id))
	operation_owners.Remove(operation_id)
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_OPERATION_REMOVED, operation_id, owner)
	return TRUE

/datum/synthetic_body/proc/request_operation(operation_id, list/parameters = null)
	if(!operation_owners[operation_id])
		return NONE
	return SEND_SIGNAL(src, get_operation_signal(operation_id), parameters)

/proc/cmp_synthetic_module_priority(datum/synthetic_module/left, datum/synthetic_module/right)
	return right.process_priority - left.process_priority
