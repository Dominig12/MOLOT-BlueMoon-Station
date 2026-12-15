// Точка включения модульного тела для существующих синтетических профилей.
// Проверка вида используется только при смене профиля; механики модулей её не
// проверяют.

/datum/species/proc/uses_modular_synthetic_body()
	return FALSE

/datum/species/ipc/uses_modular_synthetic_body()
	return TRUE

/datum/species/synthliz/uses_modular_synthetic_body()
	return TRUE

/datum/species/mammal/synthetic/uses_modular_synthetic_body()
	return TRUE

/datum/species/spectrebot/uses_modular_synthetic_body()
	return TRUE

/datum/species/android/uses_modular_synthetic_body()
	return TRUE

/datum/species/synth/uses_modular_synthetic_body()
	return TRUE

// Временная метка на время сборки оболочки конструктором, чтобы компоненты
// тела не появились на стандартных частях, которые затем будут заменены.
/datum/component/synthetic_body_deferral
	dupe_mode = COMPONENT_DUPE_UNIQUE

/datum/component/synthetic_body_deferral/Initialize()
	if(!istype(parent, /mob/living/carbon/human))
		return COMPONENT_INCOMPATIBLE
	return

/mob/living/carbon/human/proc/get_modular_power_storage_item()
	var/datum/synthetic_body/body = get_synthetic_body()
	if(!body)
		return null
	var/datum/synthetic_interaction/module_query/query = new()
	query.capability = SYNTH_CAP_POWER_STORAGE
	SEND_SIGNAL(body, COMSIG_SYNTHETIC_REQUEST_MODULES, query)
	for(var/item in query.items)
		var/obj/item/synthetic_module/power_storage/storage = astype(item, /obj/item/synthetic_module/power_storage)
		if(storage)
			return storage
	return null

/mob/living/carbon/human/proc/has_modular_power_storage_battery()
	var/obj/item/synthetic_module/power_storage/storage = get_modular_power_storage_item()
	return storage && storage.cell && !QDELETED(storage.cell) && storage.cell == synth_battery

/mob/living/carbon/human/proc/sync_modular_synth_battery()
	if(!get_synthetic_body())
		return
	var/obj/item/synthetic_module/power_storage/storage = get_modular_power_storage_item()
	if(storage && storage.cell && !QDELETED(storage.cell))
		synth_battery = storage.cell
	else
		synth_battery = null
	sync_synth_nutrition()

/mob/living/carbon/human/proc/activate_modular_synthetic_body()
	if(QDELETED(src) || istype(src, /mob/living/carbon/human/dummy))
		return
	var/datum/synthetic_layout/layout = GLOB.synthetic_standard_humanoid_layout
	if(!layout)
		return
	var/obj/item/stock_parts/cell/existing_cell = synth_battery
	if(QDELETED(existing_cell))
		existing_cell = null
	layout.install_starter_modules(src)
	var/obj/item/synthetic_module/power_storage/storage = get_modular_power_storage_item()
	if(!storage)
		return
	if(storage.cell && QDELETED(storage.cell))
		storage.cell = null
	if(existing_cell)
		if(storage.cell != existing_cell)
			var/obj/item/stock_parts/cell/replaced = storage.cell
			existing_cell.forceMove(storage)
			storage.cell = existing_cell
			if(replaced && !QDELETED(replaced))
				qdel(replaced)
		synth_battery = existing_cell
	else
		if(!storage.cell)
			storage.cell = new /obj/item/stock_parts/cell/super(storage)
		synth_battery = storage.cell
	sync_synth_nutrition()

/mob/living/carbon/human/proc/deactivate_modular_synthetic_body()
	if(QDELETED(src) || istype(src, /mob/living/carbon/human/dummy))
		return
	var/datum/synthetic_body/body = get_synthetic_body()
	if(!body)
		return
	var/obj/item/synthetic_module/power_storage/storage = get_modular_power_storage_item()
	if(storage && storage.cell == synth_battery)
		synth_battery = null
	body.layout = null
	for(var/part in bodyparts)
		if(!istype(part, /obj/item/bodypart))
			continue
		var/obj/item/bodypart/bodypart = part
		var/datum/component/synthetic_chassis/chassis = bodypart.GetComponent(/datum/component/synthetic_chassis)
		if(chassis)
			qdel(chassis)
	var/datum/component/synthetic_body/component = GetComponent(/datum/component/synthetic_body)
	if(component)
		qdel(component)

/mob/living/carbon/human/proc/prepare_synthetic_profile_change(datum/species/new_species)
	if(QDELETED(src) || istype(src, /mob/living/carbon/human/dummy))
		return
	var/datum/species/old_species = dna?.species
	if(!old_species || !new_species)
		return
	if(old_species.uses_modular_synthetic_body() && !new_species.uses_modular_synthetic_body())
		deactivate_modular_synthetic_body()

/mob/living/carbon/human/proc/finish_synthetic_profile_change()
	if(QDELETED(src) || istype(src, /mob/living/carbon/human/dummy))
		return
	if(GetComponent(/datum/component/synthetic_body_deferral))
		return
	var/datum/species/new_species = dna?.species
	if(!new_species || !new_species.uses_modular_synthetic_body())
		return
	if(!get_synthetic_body())
		activate_modular_synthetic_body()
	else
		SEND_SIGNAL(src, COMSIG_SYNTHETIC_BODY_REFRESH)
