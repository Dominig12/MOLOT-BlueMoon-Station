// Связь модульного тела с руками: готовность приводов определяет,
// какие кисти доступны для удержания, захвата и ударов.

/datum/synthetic_body/proc/update_arm_actuation_state()
	var/mob/living/carbon/human/owner = get_owner()
	if(!owner || QDELETED(owner) || !owner.hand_bodyparts)
		return
	var/list/new_state = list()
	var/state_changed = FALSE
	var/old_state_count = length(arm_ready_state)
	var/active_hand_index = owner.active_hand_index
	var/had_active_previous = active_hand_index ? (active_hand_index in arm_ready_state) : FALSE
	var/previous_active_ready = had_active_previous ? arm_ready_state[active_hand_index] : null
	var/active_item_dropped = FALSE
	for(var/obj/item/bodypart/arm as anything in owner.hand_bodyparts)
		if(!arm || QDELETED(arm))
			continue
		var/held_index = arm.held_index
		if(!held_index)
			continue
		var/ready = is_bodypart_actuated(arm)
		var/had_previous = (held_index in arm_ready_state)
		var/was_ready = had_previous ? arm_ready_state[held_index] : null
		new_state[held_index] = ready
		if(was_ready != ready)
			state_changed = TRUE
		if(ready || (had_previous && !was_ready))
			continue
		var/obj/item/held = owner.get_item_for_held_index(held_index)
		if(!held || QDELETED(held))
			continue
		var/held_name = held.name
		if(owner.dropItemToGround(held, FALSE, TRUE))
			if(held_index == active_hand_index)
				active_item_dropped = TRUE
			to_chat(owner, span_warning("Рука потеряла подвижность: [held_name] выпадает из руки."))
	if(length(new_state) != old_state_count)
		state_changed = TRUE
	arm_ready_state = new_state
	var/new_active_ready = null
	if(active_hand_index && (active_hand_index in new_state))
		new_active_ready = new_state[active_hand_index]
	if(active_hand_index && !new_active_ready && !active_item_dropped && (previous_active_ready || !had_active_previous))
		to_chat(owner, span_warning("Активная рука потеряла подвижность: привод не готов."))
	if(state_changed)
		owner.update_mobility()
	if(owner.pulling)
		var/datum/synthetic_interaction/pull_query/query = new()
		SEND_SIGNAL(owner, COMSIG_SYNTHETIC_CAN_PULL_CHECK, query)
		if(!query.allowed)
			owner.stop_pulling()
			to_chat(owner, span_warning("Удержание прервано: нет действующих рук."))

/mob/living/carbon/human/get_num_arms(check_disabled = TRUE)
	. = ..()
	if(!check_disabled || !.)
		return
	if(!get_synthetic_body())
		return
	var/datum/synthetic_interaction/limb_count_query/query = new()
	query.count = .
	query.check_disabled = check_disabled
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_QUERY_ARM_COUNT, query)
	return query.count

/mob/living/carbon/human/has_left_hand(check_disabled = TRUE)
	if(!..(check_disabled))
		return FALSE
	if(!check_disabled)
		return TRUE
	var/datum/synthetic_interaction/hand_side_query/query = new()
	query.left_hand = TRUE
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_QUERY_HAND_SIDE, query)
	return query.available

/mob/living/carbon/human/has_right_hand(check_disabled = TRUE)
	if(!..(check_disabled))
		return FALSE
	if(!check_disabled)
		return TRUE
	var/datum/synthetic_interaction/hand_side_query/query = new()
	query.left_hand = FALSE
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_QUERY_HAND_SIDE, query)
	return query.available

/mob/living/carbon/human/has_hand_for_held_index(i)
	var/obj/item/bodypart/arm = ..()
	if(!arm)
		return FALSE
	var/datum/synthetic_interaction/held_hand_query/query = new()
	query.hand = arm
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_QUERY_HELD_HAND, query)
	return query.usable ? arm : FALSE

// Неподвижная рука не отдаёт удерживаемый предмет активным действиям.
/mob/living/carbon/human/get_active_held_item()
	var/obj/item/item = ..()
	if(!item)
		return null
	var/datum/synthetic_interaction/active_item_query/query = new()
	query.arm = get_active_hand()
	query.item = item
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_QUERY_ACTIVE_ITEM, query)
	return query.item

/mob/living/carbon/human/start_pulling(atom/movable/AM, state, force = pull_force, supress_message = FALSE)
	var/datum/synthetic_interaction/pull_query/query = new()
	SEND_SIGNAL(src, COMSIG_SYNTHETIC_CAN_PULL_CHECK, query)
	if(!query.allowed)
		if(!supress_message)
			to_chat(src, span_warning("Нет действующих рук: удержание и перетаскивание недоступны."))
		return FALSE
	return ..()
