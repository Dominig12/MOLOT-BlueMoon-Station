// Компонент присутствия синтетического тела на человеке.
// Он владеет моделью и снимается вместе с носителем; отдельного поля на human нет.

/datum/component/synthetic_body
	dupe_mode = COMPONENT_DUPE_UNIQUE
	var/datum/synthetic_body/body
	var/datum/action/innate/synthetic_body_control/body_action

/datum/component/synthetic_body/Initialize()
	if(!istype(parent, /mob/living/carbon/human))
		return COMPONENT_INCOMPATIBLE
	body = new /datum/synthetic_body(parent)
	if(QDELETED(body))
		body = null
		return COMPONENT_INCOMPATIBLE
	SEND_SIGNAL(parent, COMSIG_SYNTHETIC_BODY_REFRESH)
	var/mob/living/carbon/human/owner = parent
	if(owner && !istype(owner, /mob/living/carbon/human/dummy))
		body_action = new /datum/action/innate/synthetic_body_control(owner)
		body_action.Grant(owner)
	return

/datum/component/synthetic_body/Destroy()
	if(body_action)
		if(!QDELETED(body_action))
			var/mob/living/carbon/human/owner = parent
			if(owner)
				body_action.Remove(owner)
			qdel(body_action)
		body_action = null
	QDEL_NULL(body)
	return ..()

/mob/living/carbon/human/proc/get_synthetic_body()
	var/datum/component/synthetic_body/component = GetComponent(/datum/component/synthetic_body)
	return component?.body
