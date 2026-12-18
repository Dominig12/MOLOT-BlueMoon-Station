/// Запись узла, зарегистрированного игровым адаптером NetDM.
/datum/netdm_node_record
	/// Внутренний числовой идентификатор; на проводе передаётся десятичной строкой.
	var/id
	var/generation = 1
	var/can_forward = TRUE
	var/metadata
	var/list/interfaces = list()
	var/datum/weakref/owner_ref

/datum/netdm_node_record/Destroy(force)
	interfaces = null
	owner_ref = null
	return ..()

/// Запись объявленного игрового сервиса NetDM.
/datum/netdm_service_record
	var/id
	var/owner_id
	var/name
	var/version
	var/generation = 1
	var/list/endpoints = list()
	/// Соответствие endpoint -> callback или list(target, PROC_REF(...)).
	var/list/handlers = list()

/datum/netdm_service_record/Destroy(force)
	endpoints = null
	handlers = null
	return ..()

/// Направленное звено топологии NetDM.
/datum/netdm_link_record
	var/id
	var/from_id
	var/to_id
	var/cost = 1
	var/base_latency_ticks = 1
	var/bytes_per_tick = 64
	var/queue_capacity_bytes = 4096
	var/generation = 1

/// Локальный учёт исходящего запроса для атрибуции источника и callback завершения.
/datum/netdm_request_record
	var/correlation
	var/source_id
	var/source_generation
	var/service_name
	var/owner_id
	var/endpoint
	var/callback

/datum/netdm_request_record/Destroy(force)
	callback = null
	return ..()
