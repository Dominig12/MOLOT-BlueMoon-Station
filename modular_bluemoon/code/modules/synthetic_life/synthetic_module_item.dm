// Базовый предмет-модуль механизированного тела. Это не орган и не часть
// старой органической физиологии: он только объявляет разъёмы и возможности,
// а его подключение выполняет модель тела.

/obj/item/synthetic_module
	name = "синтетический модуль"
	desc = "Сменный функциональный модуль для механизированного тела. Устанавливается в открытую сервисную панель; панель открывается гаечным ключом, модуль извлекается ломом."
	icon = 'icons/obj/surgery.dmi'
	w_class = WEIGHT_CLASS_SMALL
	var/list/synthetic_capabilities = list()
	var/synthetic_needed_connectors = SYNTH_CONN_NONE
	var/synthetic_provided_connectors = SYNTH_CONN_NONE
	var/synthetic_mass = 0
	var/synthetic_volume = 0
	var/synthetic_module_type = /datum/synthetic_module
	var/datum/weakref/synthetic_module_ref
	// Работа шага: стоимость в GQ и нагрев в градусах Кельвина. Остальные модули оставляют нули.
	var/step_power_cost = 0
	var/step_heat = 0
	// Стойкое тепловое повреждение модуля; устраняется заменой.
	var/thermal_damage = FALSE

/obj/item/synthetic_module/proc/create_synthetic_module()
	var/datum/synthetic_module/module = new synthetic_module_type(src, synthetic_capabilities, synthetic_needed_connectors, synthetic_provided_connectors, synthetic_mass, synthetic_volume)
	module.name = name
	return module

/obj/item/synthetic_module/proc/can_fit_synthetic_mount(datum/synthetic_mount/mount)
	if(!mount)
		return FALSE
	if(synthetic_mass > mount.max_mass || synthetic_volume > mount.max_volume)
		return FALSE
	return (synthetic_needed_connectors & mount.connectors) == synthetic_needed_connectors
