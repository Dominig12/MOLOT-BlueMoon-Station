// Следы гидравлической жидкости на полу.

/obj/effect/decal/cleanable/blood/drip/hydraulic
	name = "капли гидравлической жидкости"
	desc = "Тёмные маслянистые капли на полу."
	color = BLOOD_COLOR_OIL
	fixed_color = TRUE
	blood_state = BLOOD_STATE_OIL

/obj/effect/decal/cleanable/blood/drip/hydraulic/can_bloodcrawl_in()
	return FALSE

/datum/synthetic_body/proc/record_hydraulic_leak_trace(amount)
	if(!isnum(amount) || amount <= 0)
		return
	hydraulic_trace_volume += amount
	if(hydraulic_trace_volume < SYNTH_HYDRAULIC_TRACE_VOLUME)
		return
	var/mob/living/carbon/human/owner = get_owner()
	if(!owner || QDELETED(owner))
		return
	var/turf/floor = get_turf(owner)
	if(!floor)
		return
	hydraulic_trace_volume -= SYNTH_HYDRAULIC_TRACE_VOLUME
	new /obj/effect/decal/cleanable/blood/drip/hydraulic(floor)
