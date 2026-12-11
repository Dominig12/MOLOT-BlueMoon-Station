/// Delivery records kept at once; the oldest are dropped when this fills up.
#define NETDM_TELEMETRY_REPORTS 256
/// Latency samples kept for percentiles.
#define NETDM_TELEMETRY_SAMPLES 512
/// A result can arrive before the window learns the operation ID from the shell.
#define NETDM_ATMOS_ALARM_RESULTS 64
#define NETDM_ATMOS_ALARM_RESULT_AGE (15 SECONDS)

/**
 * atmos.telemetry (P4).
 *
 * The sensor publishes atmos.sample. The console subscribes to the sensors in its configuration and
 * requests their current readings. Measurements arrive through the registered service.
 *
 * The instance name joins the frequency and the id_tag, the pair that used to link them on the radio.
 */
/datum/netrun_atmos_telemetry
	parent_type = /datum/netdm_integration
	/// "instance/tick" -> report record, in creation order.
	var/list/reports = list()
	var/list/latencies = list()
	/// Snapshot requests queued this session by endpoint and instance.
	var/list/snapshots_requested = list()
	var/snapshot_serial = 0
	var/next_snapshot_check = 0
	/// Consoles with a node: console weakref -> TRUE.
	var/list/consoles = list()
	/// Operation ID -> recent, unclaimed result, in delivery order.
	var/list/air_alarm_results = list()
	/// Sensor weakref -> last packet accepted from that physical sensor for snapshot replies.
	var/list/last_samples = list()
	/// Delivery counters of this session: reports, snapshots, and reports that could not be published.
	var/list/counters = list("reports" = 0, "publish_failed" = 0, "unknown_tick" = 0, "snapshots" = 0, "snapshot_requests" = 0)

/datum/netrun_atmos_telemetry/setup(datum/netdm_service_lane/lane)
	lane.dispatcher.allow_result("read", new /datum/netdm_effect_handler/atmos_alarm_state, "atmos.alarm")
	lane.dispatcher.allow_result("set_alert", new /datum/netdm_effect_handler/atmos_alert_set, "atmos.alarm")

/datum/netrun_atmos_telemetry/reset_session()
	reports.Cut()
	snapshots_requested.Cut()
	air_alarm_results.Cut()

/datum/netrun_atmos_telemetry/proc/take_alarm_result(operation, instance, recipient, generation)
	var/list/reply = air_alarm_results[operation]
	if(!reply || reply["instance"] != instance || reply["recipient"] != recipient || reply["recipientGeneration"] != generation)
		return null
	air_alarm_results -= operation
	return world.time - reply["received"] < NETDM_ATMOS_ALARM_RESULT_AGE ? reply["payload"] : null

/datum/netrun_atmos_telemetry/proc/add_console(obj/machinery/computer/atmos_control/console, datum/component/netdm_node/node)
	if(!node)
		return
	// A tank console without both device tags takes every sensor report as its input device:
	// the signal has no "tag", and null equals null. It never shows sensors, so it does not subscribe.
	if(istype(console, /obj/machinery/computer/atmos_control/tank))
		var/obj/machinery/computer/atmos_control/tank/tank_console = console
		if(!tank_console.input_tag && !tank_console.output_tag)
			return
	consoles[WEAKREF(console)] = TRUE
	for(var/id_tag in console.sensors)
		var/instance = netdm_atmos_instance(console.frequency, id_tag)
		if(instance)
			node.subscribe(instance, instance, "atmos.sample", 1, "full")

/// Remove a sensor and its last published sample.
/datum/netrun_atmos_telemetry/proc/remove_sensor(obj/machinery/air_sensor/sensor)
	last_samples -= WEAKREF(sensor)

/// Last report as published on the wire.
/datum/netrun_atmos_telemetry/proc/sample_of(obj/machinery/air_sensor/sensor)
	return last_samples[WEAKREF(sensor)]

/datum/netrun_atmos_telemetry/proc/report_for(instance, tick)
	var/key = "[instance]/[tick]"
	var/list/report = reports[key]
	if(report)
		return report
	report = list("instance" = instance, "tick" = tick, "created" = world.time)
	reports[key] = report
	counters["reports"]++
	if(length(reports) > NETDM_TELEMETRY_REPORTS)
		reports.Cut(1, 2)
	return report

/// Publish the physical sensor reading through NETRUN.
/datum/netrun_atmos_telemetry/proc/sensor_reported(obj/machinery/air_sensor/sensor, list/report_data)
	var/datum/component/netdm_node/node = sensor.GetComponent(/datum/component/netdm_node)
	var/instance = netdm_atmos_instance(sensor.frequency, sensor.id_tag)
	if(!node || !instance || !islist(report_data))
		return
	var/gases_json = json_encode(report_data["gases"] || list())
	if(length(gases_json) > 2000)
		gases_json = "{}"
	var/list/payload = list(
		"pressureKPa" = clamp(round(report_data["pressure"], 0.01), 0, 1000000),
		"temperatureK" = clamp(round(report_data["temperature"], 0.01), 0, 1000000),
		"sampleTick" = netdm_tick_of(report_data["timestamp"]),
		"quality" = "current",
		"gasesJson" = gases_json)
	last_samples[WEAKREF(sensor)] = payload
	var/list/report = report_for(instance, payload["sampleTick"])
	var/list/entry = node.publish(instance, payload, CALLBACK(src, PROC_REF(published), report))
	if(entry)
		report["queued_us"] = entry["queued_us"]
	else
		report["publish_failed"] = "not_ready"
		counters["publish_failed"]++

/datum/netrun_atmos_telemetry/proc/published(list/report, list/entry, list/reply)
	if(!reply["ok"])
		report["publish_failed"] = reply["error"] || "rejected"
		counters["publish_failed"]++
		return
	var/list/result = reply["result"]
	var/list/value = islist(result) ? result["value"] : null
	report["message"] = islist(value) ? value["messageId"] : null
	report["sent_at"] = entry["sent_at"]
	report["sent_us"] = entry["sent_us"]
	report["accepted_us"] = entry["accepted_us"]

/// Apply a NETRUN sample to the receiving console.
/datum/netrun_atmos_telemetry/proc/netdm_received(obj/machinery/computer/atmos_control/console, list/item, kind)
	var/list/payload = item["payload"]
	if(!islist(payload) || !isnum(payload["pressureKPa"]) || !isnum(payload["temperatureK"]))
		return "invalid_sample"
	var/id_tag
	for(var/tag in console.sensors)
		if(netdm_atmos_instance(console.frequency, tag) == item["instance"])
			id_tag = tag
			break
	if(!id_tag)
		return "unknown_sensor"
	var/list/gases = list()
	if(istext(payload["gasesJson"]))
		try
			var/list/decoded = json_decode(payload["gasesJson"])
			if(islist(decoded))
				gases = decoded
		catch(var/exception/error)
			log_world("netDM atmos: invalid gas composition payload: [error]")
			return "invalid_gases"
	// The UI uses the original sample time for stale-state display, not delivery time.
	console.sensor_information[id_tag] = list(
		"timestamp" = round(payload["sampleTick"] * world.tick_lag),
		"pressure" = payload["pressureKPa"],
		"temperature" = payload["temperatureK"],
		"gases" = gases)
	if(kind == "snapshot")
		counters["snapshots"]++
		return TRUE
	var/tick = islist(payload) ? payload["sampleTick"] : null
	var/list/report = reports["[item["instance"]]/[tick]"]
	if(!report)
		// A sample from before the current session: nothing to attribute it to.
		counters["unknown_tick"]++
		return TRUE
	// A delivery of a report this session queued: its end-to-end latency is one sample.
	if(!isnull(report["queued_us"]))
		push(latencies, netdm_now_us() - report["queued_us"])
	return TRUE

/datum/netrun_atmos_telemetry/proc/push(list/samples, value)
	samples += value
	if(length(samples) > NETDM_TELEMETRY_SAMPLES)
		samples.Cut(1, 2)

/// Asks subscribed consoles for one snapshot of every instance they watch. Called every fire.
/datum/netrun_atmos_telemetry/tick()
	if(world.time < next_snapshot_check)
		return
	next_snapshot_check = world.time + 1 SECONDS
	for(var/datum/weakref/console_ref as anything in consoles)
		var/obj/machinery/computer/atmos_control/console = console_ref.resolve()
		if(QDELETED(console))
			consoles -= console_ref
			continue
		var/datum/component/netdm_node/node = console.GetComponent(/datum/component/netdm_node)
		var/datum/netdm_service_endpoint/endpoint = node ? SSnetdm_observe.services.by_node[node] : null
		if(!endpoint)
			continue
		for(var/instance in endpoint.subscribed)
			var/key = "[endpoint.id]/[instance]"
			if(snapshots_requested[key])
				continue
			if(node.request_service(instance, "sample", "snap[++snapshot_serial]", list("reason" = "subscribe")))
				snapshots_requested[key] = TRUE
				counters["snapshot_requests"]++


/datum/netrun_atmos_telemetry/proc/percentile_ms(list/samples, fraction)
	if(!length(samples))
		return null
	var/list/sorted = sortTim(samples.Copy(), GLOBAL_PROC_REF(cmp_numeric_asc))
	var/index = clamp(CEILING(length(sorted) * fraction, 1), 1, length(sorted))
	return round(sorted[index] / 1000, 0.1)

/datum/netrun_atmos_telemetry/state()
	return "telemetry reports=[counters["reports"]] snapshots=[counters["snapshots"]]/[counters["snapshot_requests"]] \
		publish_failed=[counters["publish_failed"]] delivery_p50=[percentile_ms(latencies, 0.5)]ms \
		delivery_p95=[percentile_ms(latencies, 0.95)]ms"

/// The service instance of one sensor: stable for the round and inside the Host's alphabet.
/proc/netdm_atmos_instance(frequency, id_tag)
	if(!istext(id_tag) || !length(id_tag) || !isnum(frequency))
		return null
	var/static/regex/unsafe = new(@"[^a-z0-9._-]", "g")
	var/name = "atmos.[frequency].[unsafe.Replace(lowertext(id_tag), "-")]"
	return length(name) <= 64 ? name : null

/// Simulation tick of a world.time; the radio timestamp and the netDM sample use the same one.
/proc/netdm_tick_of(time)
	return round(time / world.tick_lag)

/obj/machinery/computer/atmos_control/proc/netdm_atmos_sample_received(list/item)
	return SSnetdm_observe.integration(/datum/netrun_atmos_telemetry).netdm_received(src, item, "event")

/obj/machinery/computer/atmos_control/proc/netdm_atmos_snapshot_received(list/item)
	return SSnetdm_observe.integration(/datum/netrun_atmos_telemetry).netdm_received(src, item, "snapshot")

/proc/netdm_station_air_alarm(obj/machinery/airalarm/alarm)
	return istype(alarm) && !QDELETED(alarm) && alarm.anchored && isturf(alarm.loc) && is_station_level(alarm.z) && !is_antag_training_atom(alarm)

/obj/machinery/airalarm
	/// The component that advertises this station alarm. Unmounting retires its endpoint.
	var/datum/component/netdm_node/netdm_alarm_node


/obj/machinery/airalarm/Moved(atom/old_loc, dir, forced)
	. = ..()
	netdm_refresh_alarm()

/obj/machinery/airalarm/set_anchored(anchorvalue)
	. = ..()
	if(!isnull(.))
		netdm_refresh_alarm()

/obj/machinery/airalarm/proc/netdm_refresh_alarm()
	if(!(flags_1 & INITIALIZED_1) || QDELETED(src))
		return
	if(!netdm_station_air_alarm(src))
		QDEL_NULL(netdm_alarm_node)
		return
	if(!QDELETED(netdm_alarm_node))
		return
	InitNetNode()

/// The same typed snapshot is used by both the explicit read command and change events.
/// This code is local sensor sampling, not an alternative transport to other machines.
/obj/machinery/airalarm/proc/netdm_alarm_payload()
	if(machine_stat & (NOPOWER|BROKEN|MAINT|EMPED) || shorted || buildstage != 2)
		return null
	var/turf/location = get_turf(src)
	var/datum/gas_mixture/air = location?.return_air()
	var/area/zone = get_base_area(src)
	if(!air || !zone)
		return null
	return list(
		"pressureKPa" = clamp(round(air.return_pressure(), 0.01), 0, 1000000),
		"temperatureK" = clamp(round(air.temperature, 0.01), 0, 1000000),
		"danger" = clamp(danger_level, 0, 2),
		"alarm" = !!zone.active_alarms[ALARM_ATMOS])

/// A state transition is an event on the alarm's existing registered service.
/// The publisher is the panel itself. Consumers subscribe with watch/observe and
/// receive this only after normal network delivery; there is no local fanout.
/obj/machinery/airalarm/proc/netdm_publish_alarm_state()
	if(!netdm_station_air_alarm(src) || QDELETED(netdm_alarm_node))
		return FALSE
	var/datum/netdm_service_lane/lane = SSnetdm_observe?.services
	var/datum/netdm_service_endpoint/endpoint = lane?.by_node[netdm_alarm_node]
	if(!endpoint || !lane.ready(netdm_alarm_node, "atmos.alarm.[endpoint.id]"))
		return FALSE
	var/list/payload = netdm_alarm_payload()
	return payload ? !!netdm_alarm_node.publish("atmos.alarm.[endpoint.id]", payload) : FALSE

/// Remote controls keep the panel's lock and access policies. The actor's own ID is checked at the panel.
/obj/machinery/airalarm/proc/netdm_can_set_alert(mob/living/user)
	if(!netdm_station_air_alarm(src) || QDELETED(user) || !istype(user) || !user.client || user.stat || user.incapacitated())
		return FALSE
	var/turf/position = get_turf(user)
	if(!position || !is_station_level(position.z) || is_antag_training_atom(user) || !wires || wires.is_cut(WIRE_IDSCAN))
		return FALSE
	var/silicon_access = hasSiliconAccessInArea(user)
	var/bot_privileges = silicon_access || (user.silicon_privileges & PRIVILEGES_DRONE)
	return !(locked && !bot_privileges) && !(silicon_access && aidisabled) && allowed(user)

/datum/netdm_effect_handler/atmos_alarm_state/apply(datum/target, list/item)
	if(item["outcome"] == "rejected_by_world")
		return TRUE
	var/datum/netrun_atmos_telemetry/telemetry = SSnetdm_observe.integration(/datum/netrun_atmos_telemetry)
	var/list/payload = item["payload"]
	if(!telemetry || !islist(payload))
		return "invalid_alarm_result"
	var/list/results = telemetry.air_alarm_results
	var/operation = "[item["operationId"]]"
	results[operation] = list("instance" = item["instance"], "recipient" = item["recipient"],
		"recipientGeneration" = "[item["recipientGeneration"]]", "received" = world.time, "payload" = payload)
	if(length(results) > NETDM_ATMOS_ALARM_RESULTS)
		results.Cut(1, 2)
	return TRUE

/datum/netdm_effect_handler/atmos_alert_set/apply(datum/target, list/item)
	SSnetdm_observe.integration(/datum/netdm_diagnostics)?.alarm_action_received(item)
	return TRUE

// The pilot devices. Without Observe nothing below adds a component or a call.
#undef NETDM_TELEMETRY_REPORTS
#undef NETDM_TELEMETRY_SAMPLES
#undef NETDM_ATMOS_ALARM_RESULTS
#undef NETDM_ATMOS_ALARM_RESULT_AGE
