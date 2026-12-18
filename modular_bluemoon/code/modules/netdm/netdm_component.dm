/// Компонент-узел NetDM для подвижного атома.
/// Он не содержит сетевых правил: только регистрирует узел, его положение и снимает
/// регистрацию при удалении родителя.
/datum/component/netdm_node
	dupe_mode = COMPONENT_DUPE_UNIQUE
	var/datum/netdm_node_record/node
	var/medium = "wired"
	var/attachment
	var/interface_enabled = TRUE
	var/auto_position = TRUE

/datum/component/netdm_node/Initialize(can_forward = TRUE, metadata = null, medium = "wired",
	attachment = null, interface_enabled = TRUE, auto_position = TRUE)
	if(!istype(parent, /atom/movable))
		return COMPONENT_INCOMPATIBLE
	if(!istext(medium) || !length(medium) || length(medium) > 64)
		return COMPONENT_INCOMPATIBLE
	if(!isnull(attachment) && (!istext(attachment) || length(attachment) > 256))
		return COMPONENT_INCOMPATIBLE
	src.medium = medium
	src.attachment = attachment
	src.interface_enabled = !!interface_enabled
	src.auto_position = !!auto_position
	var/list/interfaces = build_interfaces()
	node = SSnetdm.create_node(can_forward, metadata, interfaces, WEAKREF(parent))
	return ..()

/datum/component/netdm_node/RegisterWithParent()
	. = ..()
	RegisterSignal(parent, COMSIG_MOVABLE_MOVED, PROC_REF(on_moved))

/datum/component/netdm_node/UnregisterFromParent()
	UnregisterSignal(parent, COMSIG_MOVABLE_MOVED)
	if(node)
		SSnetdm.remove_node(node)
		node = null
	return ..()

/datum/component/netdm_node/Destroy(force)
	. = ..()
	node = null
	attachment = null
	return .

/datum/component/netdm_node/proc/on_moved(datum/source, atom/old_loc, direction, forced)
	SIGNAL_HANDLER
	if(!node || !auto_position)
		return
	SSnetdm.update_node(node, interfaces = build_interfaces())

/datum/component/netdm_node/proc/build_interfaces()
	var/list/iface = list(
		"id" = "1",
		"medium" = medium,
		"enabled" = interface_enabled ? 1 : 0)
	if(istext(attachment) && length(attachment))
		iface["attachment"] = attachment
	if(auto_position)
		var/turf/location = get_turf(parent)
		if(location)
			iface["position"] = list("x" = location.x, "y" = location.y, "z" = location.z)
	return list(iface)

/// Включает или выключает основной интерфейс узла и обновляет его в Host.
/datum/component/netdm_node/proc/set_interface_enabled(enabled)
	interface_enabled = !!enabled
	if(node)
		SSnetdm.update_node(node, interfaces = build_interfaces())
	return TRUE

/// Задаёт среду интерфейса. Допустимая длина — до 64 символов.
/datum/component/netdm_node/proc/set_medium(new_medium)
	if(!istext(new_medium) || !length(new_medium) || length(new_medium) > 64)
		return FALSE
	medium = new_medium
	if(node)
		SSnetdm.update_node(node, interfaces = build_interfaces())
	return TRUE

/// Задаёт подпись подключения интерфейса или очищает её через null.
/datum/component/netdm_node/proc/set_attachment(new_attachment)
	if(!isnull(new_attachment) && (!istext(new_attachment) || length(new_attachment) > 256))
		return FALSE
	attachment = new_attachment
	if(node)
		SSnetdm.update_node(node, interfaces = build_interfaces())
	return TRUE

/// Отключает автоматическое обновление позиции и, при необходимости, сразу фиксирует новое состояние.
/datum/component/netdm_node/proc/set_auto_position(enabled, refresh = TRUE)
	auto_position = !!enabled
	if(refresh && node)
		SSnetdm.update_node(node, interfaces = build_interfaces())
	return TRUE

/atom/movable/proc/netdm_connect(can_forward = TRUE, metadata = null, medium = "wired",
	attachment = null, interface_enabled = TRUE, auto_position = TRUE)
	return AddComponent(/datum/component/netdm_node, can_forward, metadata, medium, attachment, interface_enabled, auto_position)

/atom/movable/proc/netdm_interface()
	return GetComponent(/datum/component/netdm_node)

/atom/movable/proc/netdm_disconnect()
	var/datum/component/netdm_node/component = netdm_interface()
	if(!component)
		return FALSE
	qdel(component)
	return TRUE
