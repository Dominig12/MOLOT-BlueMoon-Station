// Связь модульного тела с движением: готовность приводов задаёт опору ног,
// энергия и тепловая стоимость проверяются до шага, а стоимость шага списывается с
// питания и превращается в нагрев.

// Замедление хода при неполном потоке HF.
/datum/movespeed_modifier/synthetic_hydraulic_gait
	id = "synthetic_hydraulic_gait"
	variable = TRUE
	blacklisted_movetypes = FLYING | FLOATING | VENTCRAWLING

/mob/living/carbon/human/get_num_supporting_limbs(check_disabled = TRUE)
	. = ..()
	if(!check_disabled || !.)
		return
	if(!get_synthetic_body())
		return
	var/datum/synthetic_interaction/limb_count_query/query = new()
	query.count = .
	query.check_disabled = check_disabled
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_QUERY_SUPPORTING_LIMBS, query)
	return query.count

/datum/synthetic_body/proc/is_bodypart_actuated(obj/item/bodypart/part)
	if(!part || QDELETED(part))
		return FALSE
	return SEND_SIGNAL(src, COMSIG_SYNTHETIC_QUERY_PART_ACTUATION, part) ? TRUE : FALSE

/datum/synthetic_body/proc/update_limb_actuation_state()
	var/mob/living/carbon/human/owner = get_owner()
	if(!owner || QDELETED(owner))
		return
	var/was_initialized = limb_actuation_initialized
	limb_actuation_initialized = TRUE
	var/supporting_limbs = owner.get_num_supporting_limbs(TRUE)
	if(!was_initialized || supporting_limbs != last_supporting_limbs)
		last_supporting_limbs = supporting_limbs
		owner.update_mobility()
	update_hydraulic_gait_slowdown()
	update_arm_actuation_state()

// Плавно замедляет гидравлическую опору при неполном потоке помпы.
/datum/synthetic_body/proc/update_hydraulic_gait_slowdown()
	var/mob/living/carbon/human/owner = get_owner()
	if(!owner || QDELETED(owner))
		return
	var/new_slowdown = 0
	if(limb_actuation_initialized && owner.stat == CONSCIOUS && !owner.lying && !owner.buckled && !owner.control_object && isturf(owner.loc) && owner.has_gravity(owner.loc) && !(owner.movement_type & (FLYING | FLOATING | VENTCRAWLING)))
		var/min_flow
		var/datum/synthetic_interaction/actuator_query/query = new()
		query.owner = owner
		query.leg_only = TRUE
		query.skip_disabled_parts = TRUE
		query.capability = SYNTH_CAP_HYDRAULIC_DRIVE
		SEND_SIGNAL(src, COMSIG_SYNTHETIC_QUERY_ACTUATORS, query)
		for(var/datum/synthetic_mount/mount as anything in query.mounts)
			var/flow = get_pump_flow_for_mount(mount)
			if(!isnum(min_flow) || flow < min_flow)
				min_flow = flow
		if(isnum(min_flow) && min_flow < 1)
			var/flow_span = 1 - SYNTH_HYDRAULIC_MIN_ACTUATION_FLOW
			if(flow_span > 0)
				new_slowdown = clamp((1 - min_flow) / flow_span, 0, 1) * SYNTH_HYDRAULIC_GAIT_MAX_SLOWDOWN
	if(new_slowdown > 0)
		owner.add_or_update_variable_movespeed_modifier(/datum/movespeed_modifier/synthetic_hydraulic_gait, TRUE, new_slowdown)
	else
		owner.remove_movespeed_modifier(/datum/movespeed_modifier/synthetic_hydraulic_gait)

/datum/synthetic_body/proc/query_locomotion_step(mob/living/carbon/human/owner, step_weight = 0)
	if(!owner || QDELETED(owner) || !limb_actuation_initialized)
		return null
	var/datum/synthetic_interaction/actuator_query/query = new()
	query.owner = owner
	query.leg_only = TRUE
	query.skip_disabled_parts = TRUE
	query.step_weight = step_weight
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_QUERY_ACTUATORS, query)
	return query

/datum/synthetic_body/proc/get_locomotion_step_modules(mob/living/carbon/human/owner)
	var/datum/synthetic_interaction/actuator_query/query = query_locomotion_step(owner)
	return query ? query.actuators : list()

/datum/synthetic_body/proc/get_energy_available_for_mount(datum/synthetic_mount/mount)
	var/total = 0
	for(var/obj/item/stock_parts/cell/cell as anything in get_power_cells_for_mount(mount))
		if(!QDELETED(cell))
			total += max(cell.charge, 0)
	return total

/datum/synthetic_body/proc/get_energy_available_for_mounts(list/datum/synthetic_mount/mounts)
	if(!length(mounts))
		return 0
	var/list/cells = list()
	for(var/datum/synthetic_mount/mount as anything in mounts)
		for(var/obj/item/stock_parts/cell/cell as anything in get_power_cells_for_mount(mount))
			if(cell in cells)
				continue
			cells += cell
	var/total = 0
	for(var/obj/item/stock_parts/cell/cell as anything in cells)
		if(!QDELETED(cell))
			total += max(cell.charge, 0)
	return total

// Проверяет достаточность энергии и теплового запаса шага, не расходуя ресурсы.
/datum/synthetic_body/proc/check_locomotion_step(mob/living/carbon/human/owner, step_weight = 1)
	if(!owner || QDELETED(owner) || !isnum(step_weight) || step_weight <= 0)
		return SYNTH_STEP_OK
	var/datum/synthetic_interaction/actuator_query/query = query_locomotion_step(owner, step_weight)
	if(!query || !length(query.actuators))
		return SYNTH_STEP_OK
	var/required_power = 0
	var/total_heat = 0
	var/list/datum/synthetic_mount/mounts = list()
	for(var/index in 1 to length(query.actuators))
		var/datum/synthetic_mount/mount = query.mounts[index]
		var/required = max(query.power_costs[index], 0)
		if(mount && required > 0 && get_energy_available_for_mount(mount) < required)
			return SYNTH_STEP_NO_ENERGY
		required_power += required
		total_heat += query.heat_costs[index]
		if(mount)
			mounts += mount
	if(required_power > 0 && get_energy_available_for_mounts(mounts) < required_power)
		return SYNTH_STEP_NO_ENERGY
	if(total_heat > 0 && owner.bodytemperature + total_heat >= SYNTH_ACTUATOR_OVERHEAT_TEMP)
		return SYNTH_STEP_OVERHEAT
	return SYNTH_STEP_OK

/datum/synthetic_body/proc/apply_locomotion_step(mob/living/carbon/human/owner, step_weight = 1)
	if(!limb_actuation_initialized || !owner || QDELETED(owner))
		return FALSE
	if(!isnum(step_weight) || step_weight <= 0)
		step_weight = 1
	var/datum/synthetic_interaction/actuator_query/query = query_locomotion_step(owner, step_weight)
	if(!query || !length(query.actuators))
		return FALSE
	var/total_heat = 0
	for(var/index in 1 to length(query.actuators))
		var/datum/synthetic_mount/mount = query.mounts[index]
		var/required_power = query.power_costs[index]
		if(required_power > 0)
			spend_energy_for_mount(mount, required_power)
		total_heat += query.heat_costs[index]
	if(total_heat > 0)
		owner.adjust_bodytemperature(total_heat)
	var/datum/synthetic_interaction/movement_step/step_query = new()
	step_query.modules = query.actuators
	step_query.step_weight = step_weight
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_MOVEMENT_STEP, step_query)
	return TRUE
