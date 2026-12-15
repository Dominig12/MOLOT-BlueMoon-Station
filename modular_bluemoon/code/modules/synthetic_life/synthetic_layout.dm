// Набор разъёмов и плановых связей для существующих частей тела. Раскладка
// зависит от зоны, а не от вида или материала части, поэтому подходит и
// гибридному телу.

/datum/synthetic_layout
	var/id
	var/list/mounts_by_zone = list()
	var/list/link_specs = list()
	var/list/starter_modules = list()

/datum/synthetic_layout/New(new_id)
	. = ..()
	id = new_id

/datum/synthetic_layout/proc/add_mount_spec(body_zone, mount_id, mount_name, connectors, mount_flags = SYNTH_MOUNT_INTERNAL)
	if(!body_zone || !istext(mount_id) || !length(mount_id))
		return null
	var/list/specs = mounts_by_zone[body_zone]
	if(!specs)
		specs = list()
		mounts_by_zone[body_zone] = specs
	var/list/spec = list(
		"id" = mount_id,
		"name" = mount_name,
		"connectors" = connectors,
		"flags" = mount_flags,
	)
	specs[specs.len + 1] = spec
	return spec

/datum/synthetic_layout/proc/add_starter_module(body_zone, mount_id, module_type)
	if(!body_zone || !istext(mount_id) || !length(mount_id) || !ispath(module_type, /obj/item/synthetic_module))
		return null
	var/list/spec = list(
		"zone" = body_zone,
		"mount" = mount_id,
		"type" = module_type,
	)
	starter_modules[starter_modules.len + 1] = spec
	return spec

/datum/synthetic_layout/proc/install_starter_modules(mob/living/carbon/human/owner, list/overrides = null)
	if(!owner || QDELETED(owner))
		return 0
	apply_to_human(owner)
	var/installed = 0
	for(var/list/spec as anything in starter_modules)
		var/zone = spec["zone"]
		var/mount_id = spec["mount"]
		var/module_type = spec["type"]
		if(overrides)
			var/key = "[zone]_[mount_id]"
			var/override_type = overrides[key]
			if(override_type)
				module_type = override_type
		if(!ispath(module_type, /obj/item/synthetic_module))
			continue
		var/obj/item/bodypart/part = owner.get_bodypart(zone)
		if(!part)
			continue
		var/datum/component/synthetic_chassis/chassis = part.GetComponent(/datum/component/synthetic_chassis)
		if(!chassis || chassis.get_module(mount_id))
			continue
		var/obj/item/synthetic_module/item = new module_type(null)
		if(chassis.install_module_item(mount_id, item))
			installed++
		else
			qdel(item)
	return installed

/datum/synthetic_layout/proc/add_link_spec(from_zone, from_mount_id, to_zone, to_mount_id, connection_type, throughput = 0)
	if(!from_zone || !istext(from_mount_id) || !length(from_mount_id) || !to_zone || !istext(to_mount_id) || !length(to_mount_id) || !connection_type)
		return null
	var/list/spec = list(
		"from_zone" = from_zone,
		"from_mount" = from_mount_id,
		"to_zone" = to_zone,
		"to_mount" = to_mount_id,
		"type" = connection_type,
		"throughput" = throughput,
	)
	link_specs[link_specs.len + 1] = spec
	return spec

/datum/synthetic_layout/proc/reconcile_links(datum/synthetic_body/body)
	if(!body)
		return
	for(var/list/spec as anything in link_specs)
		var/datum/synthetic_mount/from_mount = body.mounts["[spec["from_zone"]]_[spec["from_mount"]]"]
		var/datum/synthetic_mount/to_mount = body.mounts["[spec["to_zone"]]_[spec["to_mount"]]"]
		if(!from_mount || !to_mount)
			continue
		SEND_SIGNAL(body, COMSIG_SYNTHETIC_REQUEST_ADD_LINK, from_mount, to_mount, spec["type"], spec["throughput"])

/datum/synthetic_layout/proc/apply_to_bodypart(obj/item/bodypart/part)
	if(!part || QDELETED(part))
		return null
	var/list/specs = mounts_by_zone[part.body_zone]
	if(!length(specs))
		return null
	var/datum/component/synthetic_chassis/chassis = part.GetComponent(/datum/component/synthetic_chassis)
	if(!chassis)
		chassis = part.AddComponent(/datum/component/synthetic_chassis)
	if(!chassis)
		return null
	for(var/list/spec as anything in specs)
		var/mount_id = spec["id"]
		if(chassis.get_mount(mount_id))
			continue
		chassis.add_mount(mount_id, spec["name"], spec["connectors"], spec["flags"])
	return chassis

/datum/synthetic_layout/proc/apply_to_human(mob/living/carbon/human/owner)
	if(!owner || QDELETED(owner))
		return
	if(!owner.get_synthetic_body())
		owner.AddComponent(/datum/component/synthetic_body)
	var/datum/synthetic_body/body = owner.get_synthetic_body()
	if(!body)
		return
	body.layout = src
	SEND_SIGNAL(owner, COMSIG_SYNTHETIC_BODY_REFRESH)

/datum/synthetic_layout/standard_humanoid/New()
	. = ..("standard_humanoid")

	add_mount_spec(BODY_ZONE_HEAD, "core", "отсек ядра", SYNTH_CONN_POWER | SYNTH_CONN_DATA | SYNTH_CONN_CONTROL | SYNTH_CONN_MECHANICAL, SYNTH_MOUNT_INTERNAL | SYNTH_MOUNT_SEALED)
	// Отсек ядра остаётся запечатанным; остальные головные модули доступны через сервисную панель головы.
	add_mount_spec(BODY_ZONE_HEAD, "optics", "отсек оптики", SYNTH_CONN_POWER | SYNTH_CONN_DATA | SYNTH_CONN_OPTICAL | SYNTH_CONN_MECHANICAL, SYNTH_MOUNT_INTERNAL | SYNTH_MOUNT_SERVICE)
	add_mount_spec(BODY_ZONE_HEAD, "hearing", "слуховой отсек", SYNTH_CONN_POWER | SYNTH_CONN_DATA | SYNTH_CONN_MECHANICAL, SYNTH_MOUNT_INTERNAL | SYNTH_MOUNT_SERVICE)
	add_mount_spec(BODY_ZONE_HEAD, "speech", "речевой отсек", SYNTH_CONN_POWER | SYNTH_CONN_CONTROL | SYNTH_CONN_MECHANICAL, SYNTH_MOUNT_INTERNAL | SYNTH_MOUNT_SERVICE)
	add_mount_spec(BODY_ZONE_HEAD, "radio", "отсек связи", SYNTH_CONN_POWER | SYNTH_CONN_DATA | SYNTH_CONN_MECHANICAL, SYNTH_MOUNT_INTERNAL | SYNTH_MOUNT_SERVICE)

	add_mount_spec(BODY_ZONE_CHEST, "pump", "отсек помпы", SYNTH_CONN_POWER | SYNTH_CONN_CONTROL | SYNTH_CONN_FLUID | SYNTH_CONN_MECHANICAL, SYNTH_MOUNT_INTERNAL | SYNTH_MOUNT_SERVICE)
	add_mount_spec(BODY_ZONE_CHEST, "cooling", "отсек охлаждения", SYNTH_CONN_POWER | SYNTH_CONN_CONTROL | SYNTH_CONN_HEAT | SYNTH_CONN_FLUID | SYNTH_CONN_MECHANICAL, SYNTH_MOUNT_INTERNAL | SYNTH_MOUNT_SERVICE)
	add_mount_spec(BODY_ZONE_CHEST, "power", "силовой отсек", SYNTH_CONN_POWER | SYNTH_CONN_CONTROL | SYNTH_CONN_MECHANICAL, SYNTH_MOUNT_INTERNAL | SYNTH_MOUNT_SERVICE)
	add_mount_spec(BODY_ZONE_CHEST, "intake", "ввод питания", SYNTH_CONN_POWER | SYNTH_CONN_CONTROL | SYNTH_CONN_MECHANICAL, SYNTH_MOUNT_INTERNAL | SYNTH_MOUNT_SERVICE)
	add_mount_spec(BODY_ZONE_CHEST, "fluid_tank", "бак гидравлической жидкости", SYNTH_CONN_FLUID | SYNTH_CONN_MECHANICAL, SYNTH_MOUNT_INTERNAL | SYNTH_MOUNT_SERVICE)
	add_mount_spec(BODY_ZONE_CHEST, "reagent_processor", "отсек обработки реагентов", SYNTH_CONN_POWER | SYNTH_CONN_DATA | SYNTH_CONN_FLUID | SYNTH_CONN_MECHANICAL, SYNTH_MOUNT_INTERNAL | SYNTH_MOUNT_SERVICE)
	add_mount_spec(BODY_ZONE_CHEST, "reagent_filter", "отсек фильтрации", SYNTH_CONN_POWER | SYNTH_CONN_DATA | SYNTH_CONN_FLUID | SYNTH_CONN_MECHANICAL, SYNTH_MOUNT_INTERNAL | SYNTH_MOUNT_SERVICE)

	var/list/limb_zones = list(BODY_ZONE_L_ARM, BODY_ZONE_R_ARM, BODY_ZONE_L_LEG, BODY_ZONE_R_LEG)
	for(var/zone in limb_zones)
		add_mount_spec(zone, "drive", "отсек привода", SYNTH_CONN_POWER | SYNTH_CONN_CONTROL | SYNTH_CONN_FLUID | SYNTH_CONN_MECHANICAL, SYNTH_MOUNT_INTERNAL | SYNTH_MOUNT_SERVICE)
		add_mount_spec(zone, "valve", "отсечной клапан", SYNTH_CONN_FLUID | SYNTH_CONN_CONTROL | SYNTH_CONN_MECHANICAL, SYNTH_MOUNT_INTERNAL | SYNTH_MOUNT_SERVICE)

	add_starter_module(BODY_ZONE_HEAD, "core", /obj/item/synthetic_module/core)
	add_starter_module(BODY_ZONE_HEAD, "optics", /obj/item/synthetic_module/optics)
	add_starter_module(BODY_ZONE_HEAD, "hearing", /obj/item/synthetic_module/hearing)
	add_starter_module(BODY_ZONE_HEAD, "speech", /obj/item/synthetic_module/speech)
	add_starter_module(BODY_ZONE_HEAD, "radio", /obj/item/synthetic_module/radio)
	add_starter_module(BODY_ZONE_CHEST, "pump", /obj/item/synthetic_module/pump)
	add_starter_module(BODY_ZONE_CHEST, "cooling", /obj/item/synthetic_module/cooling)
	add_starter_module(BODY_ZONE_CHEST, "power", /obj/item/synthetic_module/power_storage)
	add_starter_module(BODY_ZONE_CHEST, "intake", /obj/item/synthetic_module/power_intake)
	add_starter_module(BODY_ZONE_CHEST, "fluid_tank", /obj/item/synthetic_module/fluid_tank)
	add_starter_module(BODY_ZONE_CHEST, "reagent_processor", /obj/item/synthetic_module/reagent_processor)
	add_starter_module(BODY_ZONE_CHEST, "reagent_filter", /obj/item/synthetic_module/reagent_filter)
	for(var/zone in limb_zones)
		add_starter_module(zone, "drive", /obj/item/synthetic_module/hydraulic_drive)
		add_starter_module(zone, "valve", /obj/item/synthetic_module/valve)

	add_link_spec(BODY_ZONE_CHEST, "power", BODY_ZONE_HEAD, "core", SYNTH_CONN_POWER)
	add_link_spec(BODY_ZONE_CHEST, "power", BODY_ZONE_HEAD, "optics", SYNTH_CONN_POWER)
	add_link_spec(BODY_ZONE_CHEST, "power", BODY_ZONE_HEAD, "hearing", SYNTH_CONN_POWER)
	add_link_spec(BODY_ZONE_CHEST, "power", BODY_ZONE_HEAD, "speech", SYNTH_CONN_POWER)
	add_link_spec(BODY_ZONE_CHEST, "power", BODY_ZONE_HEAD, "radio", SYNTH_CONN_POWER)
	add_link_spec(BODY_ZONE_CHEST, "power", BODY_ZONE_CHEST, "pump", SYNTH_CONN_POWER)
	add_link_spec(BODY_ZONE_CHEST, "power", BODY_ZONE_CHEST, "cooling", SYNTH_CONN_POWER)
	add_link_spec(BODY_ZONE_CHEST, "intake", BODY_ZONE_CHEST, "power", SYNTH_CONN_POWER)
	add_link_spec(BODY_ZONE_CHEST, "power", BODY_ZONE_CHEST, "reagent_processor", SYNTH_CONN_POWER)
	add_link_spec(BODY_ZONE_CHEST, "power", BODY_ZONE_CHEST, "reagent_filter", SYNTH_CONN_POWER)

	add_link_spec(BODY_ZONE_HEAD, "core", BODY_ZONE_HEAD, "speech", SYNTH_CONN_CONTROL)
	add_link_spec(BODY_ZONE_HEAD, "core", BODY_ZONE_CHEST, "pump", SYNTH_CONN_CONTROL)
	add_link_spec(BODY_ZONE_HEAD, "core", BODY_ZONE_CHEST, "cooling", SYNTH_CONN_CONTROL)
	add_link_spec(BODY_ZONE_HEAD, "core", BODY_ZONE_CHEST, "power", SYNTH_CONN_CONTROL)
	add_link_spec(BODY_ZONE_HEAD, "core", BODY_ZONE_CHEST, "intake", SYNTH_CONN_CONTROL)

	add_link_spec(BODY_ZONE_HEAD, "core", BODY_ZONE_HEAD, "optics", SYNTH_CONN_DATA)
	add_link_spec(BODY_ZONE_HEAD, "core", BODY_ZONE_HEAD, "hearing", SYNTH_CONN_DATA)
	add_link_spec(BODY_ZONE_HEAD, "core", BODY_ZONE_HEAD, "radio", SYNTH_CONN_DATA)
	add_link_spec(BODY_ZONE_HEAD, "core", BODY_ZONE_CHEST, "reagent_processor", SYNTH_CONN_DATA)
	add_link_spec(BODY_ZONE_HEAD, "core", BODY_ZONE_CHEST, "reagent_filter", SYNTH_CONN_DATA)

	add_link_spec(BODY_ZONE_CHEST, "fluid_tank", BODY_ZONE_CHEST, "pump", SYNTH_CONN_FLUID)
	add_link_spec(BODY_ZONE_CHEST, "pump", BODY_ZONE_CHEST, "cooling", SYNTH_CONN_FLUID)
	add_link_spec(BODY_ZONE_CHEST, "cooling", BODY_ZONE_CHEST, "fluid_tank", SYNTH_CONN_FLUID)

	for(var/zone in limb_zones)
		add_link_spec(BODY_ZONE_CHEST, "power", zone, "drive", SYNTH_CONN_POWER)
		add_link_spec(BODY_ZONE_HEAD, "core", zone, "drive", SYNTH_CONN_CONTROL)
		add_link_spec(BODY_ZONE_HEAD, "core", zone, "valve", SYNTH_CONN_CONTROL)
		add_link_spec(BODY_ZONE_CHEST, "pump", zone, "valve", SYNTH_CONN_FLUID)
		add_link_spec(zone, "valve", zone, "drive", SYNTH_CONN_FLUID)

GLOBAL_DATUM_INIT(synthetic_standard_humanoid_layout, /datum/synthetic_layout/standard_humanoid, new)
