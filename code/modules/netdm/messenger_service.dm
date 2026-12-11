/**
 * PDA messaging on the network (P7).
 *
 * Every computer with the messenger program becomes a mobile netDM node with the service `pda.<endpoint>`.
 * A message is taken by the relay on a message server and delivered to the recipient over the network; the
 * arrival is shown once per message ID.
 */

/datum/netrun_messenger
	parent_type = /datum/netdm_integration
	/// Computer weakref -> messenger weakref; instance -> messenger weakref; messenger weakref -> instance.
	var/list/by_computer = list()
	var/list/by_instance = list()
	var/list/instances = list()
	var/serial = 0
	/// "message/instance" -> TRUE: what a recipient already took over netDM; a repeat is never shown again.
	var/list/shown = list()
	/// Arrival latency at the recipient, microseconds.
	var/list/arrivals = list()
	/// Why a message did not arrive, for the diagnostics line.
	var/list/reasons = list()

/datum/netrun_messenger/reset_session()
	// Nothing of the old session is left waiting for answers.
	reset_relay_session()

/// A messenger program on a computer: the computer becomes a mobile node offering pda.<endpoint>.
/datum/netrun_messenger/proc/add_messenger(datum/computer_file/program/messenger/messenger)
	var/obj/item/modular_computer/computer = messenger.computer || messenger.holder?.holder
	if(!istype(computer) || QDELETED(computer))
		return
	var/datum/component/netdm_node/node = computer.GetComponent(/datum/component/netdm_node)
	var/datum/netdm_service_endpoint/endpoint = node?.endpoint()
	var/datum/weakref/messenger_ref = WEAKREF(messenger)
	var/previous = instances[messenger_ref]
	if(!endpoint || (previous && endpoint.services[previous]))
		return
	var/instance = computer.netdm_offer_messenger(node)
	if(!instance)
		return
	if(previous && by_instance[previous] == messenger_ref)
		by_instance -= previous
	instances[messenger_ref] = instance
	by_instance[instance] = messenger_ref
	by_computer[WEAKREF(computer)] = messenger_ref

/obj/item/modular_computer/proc/netdm_offer_messenger(datum/component/netdm_node/node)
	netdm_enable_message_sender(node)
	return node?.offer("pda.messenger", "pda.message", list(
		"deliver" = PROC_REF(netdm_receive_message),
		"status" = PROC_REF(netdm_receive_message_status),
		"diagnose" = PROC_REF(netdm_diagnose),
	), prefix = "pda")

/// The messenger is gone; its node leaves with the computer, the lane drops the endpoint then.
/datum/netrun_messenger/proc/remove_messenger(datum/computer_file/program/messenger/messenger)
	var/datum/weakref/messenger_ref = WEAKREF(messenger)
	var/instance = instances[messenger_ref]
	if(!instance)
		return
	instances -= messenger_ref
	if(by_instance[instance] == messenger_ref)
		by_instance -= instance
	for(var/computer_ref in by_computer)
		if(by_computer[computer_ref] == messenger_ref)
			by_computer -= computer_ref
			break

/datum/netrun_messenger/proc/messenger_of(atom/computer)
	var/datum/weakref/messenger_ref = by_computer[WEAKREF(computer)]
	return messenger_ref?.resolve()

/// The message reached the recipient: the relay shows it once per message ID.
/datum/netrun_messenger/proc/delivered(atom/computer, list/item)
	return show(computer, item)

/datum/netrun_messenger/tick()
	relay_tick()
	// Presentation dedup lives as long as a retry could still arrive.
	if(length(shown) > 2048)
		shown.Cut(1, length(shown) - 1024)

/// Keeps a bounded latency sample for diagnostics.
/datum/netrun_messenger/proc/push(list/samples, value)
	samples += value
	if(length(samples) > 256)
		samples.Cut(1, 2)

/datum/netrun_messenger/proc/percentile_ms(list/samples, fraction)
	if(!length(samples))
		return null
	var/list/sorted = sortTim(samples.Copy(), GLOBAL_PROC_REF(cmp_numeric_asc))
	return round(sorted[clamp(CEILING(length(sorted) * fraction, 1), 1, length(sorted))] / 1000, 0.1)

/datum/netrun_messenger/state()
	var/list/reason_text = list()
	for(var/reason in reasons)
		reason_text += "[reason]:[reasons[reason]]"
	return "messenger pdas=[length(instances)] arrival_p50=[percentile_ms(arrivals, 0.5)]ms \
		arrival_p95=[percentile_ms(arrivals, 0.95)]ms reasons=[jointext(reason_text, ",")] [relay_state()]"

/obj/item/modular_computer/proc/netdm_receive_message(list/item)
	var/datum/netrun_messenger/messenger = SSnetdm_observe.integration(/datum/netrun_messenger)
	if(!messenger?.messenger_of(src))
		return "no_messenger"
	var/obj/machinery/telecomms/message_server/server = SSnetdm_observe.services.registry.resolve(item["producer"], item["producerGeneration"])
	if(!istype(server) || messenger.server_instances[WEAKREF(server)] != "msgsrv.[item["producer"]]")
		return "not_server"
	return messenger.delivered(src, item)

/obj/machinery/telecomms/message_server/proc/netdm_receive_delivery_receipt(list/item)
	var/datum/netrun_messenger/messenger = SSnetdm_observe.integration(/datum/netrun_messenger)
	return messenger.relay_receipt(src, item)

// ---- Hooks; without Observe they add nothing but a null check --------------------------------

// PDAs and tablets store their programs on the hard drive, which never calls on_install; a computer
// without a drive stores them directly and does. Running the program covers a drive installed later.
/obj/item/computer_hardware/hard_drive/store_file(datum/computer_file/F)
	. = ..()
	if(. && istype(F, /datum/computer_file/program/messenger))
		SSnetdm_observe.integration(/datum/netrun_messenger)?.add_messenger(F)
