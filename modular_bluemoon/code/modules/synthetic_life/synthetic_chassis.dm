// Шасси физической части тела: разъёмы и установленные в них предметы-модули.
// Компонент вешается на существующий bodypart и не требует отдельного вида
// части тела, поэтому одинаково подходит органику с протезом и синтетику.

/datum/component/synthetic_chassis
	dupe_mode = COMPONENT_DUPE_UNIQUE
	var/list/mounts = list()
	var/list/modules = list()
	var/list/installed_items = list()
	// Открытая сервисная панель этой части тела.
	var/panel_open = FALSE

/datum/component/synthetic_chassis/Initialize()
	if(!istype(parent, /obj/item/bodypart))
		return COMPONENT_INCOMPATIBLE
	return

/datum/component/synthetic_chassis/Destroy()
	var/obj/item/bodypart/part = parent
	var/turf/drop_turf = get_drop_turf()
	for(var/mount_id in installed_items)
		var/obj/item/synthetic_module/item = installed_items[mount_id]
		if(QDELETED(item))
			continue
		item.synthetic_module_ref = null
		if(drop_turf && item.loc == part)
			item.forceMove(drop_turf)
	installed_items.Cut()
	var/list/old_modules = modules
	var/list/old_mounts = mounts
	modules = list()
	mounts = list()
	notify_owner_body()
	QDEL_LIST(old_modules)
	QDEL_LIST_ASSOC_VAL(old_mounts)
	return ..()

/datum/component/synthetic_chassis/proc/get_part()
	var/obj/item/bodypart/part = parent
	return part

/datum/component/synthetic_chassis/proc/get_drop_turf()
	var/obj/item/bodypart/part = get_part()
	if(!part)
		return null
	var/turf/drop_turf = get_turf(part)
	if(!drop_turf && part.owner && !QDELING(part.owner))
		drop_turf = get_turf(part.owner)
	return drop_turf

/datum/component/synthetic_chassis/proc/add_mount(mount_id, mount_name, connectors = SYNTH_CONN_NONE, mount_flags = SYNTH_MOUNT_INTERNAL, max_mass = INFINITY, max_volume = INFINITY)
	var/obj/item/bodypart/part = get_part()
	if(!part || !part.body_zone || !istext(mount_id) || !length(mount_id) || mounts[mount_id])
		return null
	var/datum/synthetic_mount/mount = new("[part.body_zone]_[mount_id]", mount_name, part.body_zone, connectors, mount_flags, max_mass, max_volume, part)
	mounts[mount_id] = mount
	SEND_SIGNAL(part, COMSIG_SYNTHETIC_CHASSIS_CHANGED, src)
	notify_owner_body()
	return mount

/datum/component/synthetic_chassis/proc/get_mount(mount_id)
	return mounts[mount_id]

/datum/component/synthetic_chassis/proc/get_service_mounts()
	var/list/result = list()
	for(var/mount_id in mounts)
		var/datum/synthetic_mount/mount = mounts[mount_id]
		if(mount && !QDELETED(mount) && (mount.mount_flags & SYNTH_MOUNT_SERVICE))
			result += mount
	return result

/datum/component/synthetic_chassis/proc/get_local_mount_id(datum/synthetic_mount/mount)
	for(var/mount_id in mounts)
		if(mounts[mount_id] == mount)
			return mount_id
	return null

/datum/component/synthetic_chassis/proc/get_module(mount_id)
	var/datum/synthetic_mount/mount = mounts[mount_id]
	return mount?.get_module()

/datum/component/synthetic_chassis/proc/get_module_item(mount_id)
	return installed_items[mount_id]

/datum/component/synthetic_chassis/proc/install_module_item(mount_id, obj/item/synthetic_module/item)
	var/obj/item/bodypart/part = get_part()
	var/datum/synthetic_mount/mount = mounts[mount_id]
	if(!part || !mount || !istype(item) || QDELETED(item))
		return null
	if(mount.get_module() || installed_items[mount_id] || item.synthetic_module_ref?.resolve())
		return null
	var/datum/synthetic_module/module = item.create_synthetic_module()
	if(!module)
		return null
	if(!module.can_fit_mount(mount))
		qdel(module)
		return null
	module.id = "module_[mount.id]"
	module.mount_ref = WEAKREF(mount)
	mount.module_ref = WEAKREF(module)
	modules += module
	installed_items[mount_id] = item
	item.synthetic_module_ref = WEAKREF(module)
	item.forceMove(part)
	SEND_SIGNAL(part, COMSIG_SYNTHETIC_CHASSIS_CHANGED, src)
	notify_owner_body()
	return module

/datum/component/synthetic_chassis/proc/remove_module_item(mount_id)
	var/datum/synthetic_mount/mount = mounts[mount_id]
	if(!mount)
		return null
	var/datum/synthetic_module/module = mount.get_module()
	var/obj/item/synthetic_module/item = installed_items[mount_id]
	if(module)
		mount.module_ref = null
		module.mount_ref = null
		modules -= module
		if(item && item.synthetic_module_ref?.resolve() == module)
			item.synthetic_module_ref = null
	installed_items.Remove(mount_id)
	var/obj/item/bodypart/part = get_part()
	if(item && !QDELETED(item))
		var/turf/drop_turf = get_drop_turf()
		if(drop_turf)
			item.forceMove(drop_turf)
	if(part)
		SEND_SIGNAL(part, COMSIG_SYNTHETIC_CHASSIS_CHANGED, src)
	notify_owner_body()
	if(module)
		qdel(module)
	return item

/datum/component/synthetic_chassis/proc/notify_owner_body()
	var/obj/item/bodypart/part = get_part()
	if(!part || !part.owner || !istype(part.owner, /mob/living/carbon/human))
		return
	var/mob/living/carbon/human/owner = part.owner
	SEND_SIGNAL(owner, COMSIG_SYNTHETIC_BODY_CHASSIS_CHANGED, src)
