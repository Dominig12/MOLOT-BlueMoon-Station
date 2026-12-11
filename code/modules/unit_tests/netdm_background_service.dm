/**
 * NET-027: a directed, read-only service query on a live Host with synthetic background work.
 *
 * The profile Host supplies the workload. The game uses the ordinary staged lane and
 * waits for its own result callback. The scheduler snapshots bracket the live query.
 */
/datum/unit_test/netdm_background_service
	var/http_base
	var/list/query_reply
	var/query_completed_us

/datum/unit_test/netdm_background_service/Run()
	if(world.GetConfig("env", "NETDM_IPC_MODE") != "v1" || world.GetConfig("env", "NETDM_TEST_SCHEDULER_PROFILE") != "1")
		return
	http_base = world.GetConfig("env", "NETDM_TEST_HTTP")
	TEST_ASSERT(length(http_base), "NETDM_TEST_HTTP must point to the test Host.")
	var/deadline = world.time + 3 MINUTES
	while(!SSnetdm_observe.published && world.time < deadline)
		sleep(5)
	TEST_ASSERT(SSnetdm_observe.published, "Observe must publish the station map before the profile.")
	var/datum/netdm_service_lane/lane = SSnetdm_observe.services
	var/datum/netdm_diagnostics/diagnostics = SSnetdm_observe.integration(/datum/netdm_diagnostics)
	TEST_ASSERT(lane && diagnostics && SSnetdm_observe.bridge,
		"The service lane, diagnostics integration and staged bridge must exist.")
	var/list/pair = linked_apcs()
	TEST_ASSERT(length(pair) == 2, "The profile needs two powered APCs linked on the published map.")
	var/obj/machinery/power/apc/asker = pair[1]
	var/obj/machinery/power/apc/provider = pair[2]
	var/datum/component/netdm_node/asker_node = asker.GetComponent(/datum/component/netdm_node)
	var/datum/component/netdm_node/provider_node = provider.GetComponent(/datum/component/netdm_node)
	var/datum/netdm_service_endpoint/asker_endpoint = asker_node?.endpoint()
	var/datum/netdm_service_endpoint/provider_endpoint = provider_node?.endpoint()
	TEST_ASSERT(asker_endpoint && provider_endpoint, "The APCs must have service endpoints.")
	var/instance = provider_node.offer("network.diagnostics", "network.link_state", prefix = "netdiag")
	var/query_instance = provider_node.offer("network.query", "query.directory", prefix = "netquery")

	deadline = world.time + 30 SECONDS
	while(world.time < deadline && !(asker_endpoint.attached_node && lane.ready(provider_node, instance) && lane.ready(provider_node, query_instance)))
		sleep(1)
	TEST_ASSERT(asker_endpoint.attached_node && lane.ready(provider_node, instance) && lane.ready(provider_node, query_instance),
		"The requester and both provider services must be attached before the profile.")
	var/from_id = asker_endpoint.attached_node
	var/to_id = provider_endpoint.attached_node
	TEST_ASSERT(from_id != to_id, "The probe must traverse the network between distinct nodes.")
	var/stream = SSnetdm_observe.bridge.stream_id

	var/list/before = read_scheduler()
	TEST_ASSERT(islist(before), "The scheduler endpoint must answer before the profile.")
	var/before_waits = before["budgetWaitsBackground"] || 0
	var/before_delivery_waits = before["budgetWaitsDelivery"] || 0
	log_world("netDM background before [json_encode(before)]")

	var/datum/http_response/trigger = post_scheduler_load()
	TEST_ASSERT(trigger?.status_code == 200, "The test Host must accept its one background burst.")
	var/list/load = json_decode(trigger.body)
	TEST_ASSERT(islist(load) && load["accepted"] == load["jobs"] && load["accepted"] > 0,
		"The test Host must queue the whole background burst: [json_encode(load)].")
	var/list/parked_sample
	deadline = world.time + 5 SECONDS
	while(world.time < deadline)
		var/list/sample = read_scheduler()
		var/workers = sample?["workers"] || 0
		if(workers > 0 && sample["running"] == 0 && sample["backgroundQueued"] > 0 && sample["budgetWaitsBackground"] - before_waits >= workers)
			parked_sample = sample
			break
		sleep(1)
	TEST_ASSERT(islist(parked_sample), "The background queue must reach budget wait before the query.")
	log_world("netDM background saturated load_accepted=[load["accepted"]] sample=[json_encode(parked_sample)]")

	var/started = netdm_now_us()
	TEST_ASSERT(diagnostics.query_schema(asker_node, provider, instance, CALLBACK(src, PROC_REF(on_query_result))),
		"The directed interactive query must be queued through the service lane.")
	diagnostics.tick()
	lane.flush_invokes()
	deadline = world.time + 20 SECONDS
	while(isnull(query_reply) && world.time < deadline)
		sleep(1)
	TEST_ASSERT(query_reply?["status"] == "complete" && query_reply["instance"] == instance && query_reply["schema"] == "network.link_state",
		"The query must get the provider's schema through its own result callback: [json_encode(query_reply)].")
	TEST_ASSERT(SSnetdm_observe.bridge?.stream_id == stream && asker_endpoint.attached_node == from_id && provider_endpoint.attached_node == to_id,
		"The stream and query endpoints must remain stable.")
	var/elapsed_ms = (query_completed_us - started) / 1000
	var/list/after = read_scheduler()
	TEST_ASSERT(islist(after), "The scheduler endpoint must answer after the profile.")
	log_world("netDM background interactive from=[from_id] to=[to_id] stream=[stream] elapsed_ms=[elapsed_ms] reply=[json_encode(query_reply)] after=[json_encode(after)]")
	TEST_ASSERT((after["budgetWaitsDelivery"] || 0) == before_delivery_waits,
		"The delivery wait counter must stay unchanged across the profile.")

/datum/unit_test/netdm_background_service/proc/on_query_result(list/reply)
	query_completed_us = netdm_now_us()
	query_reply = reply

/// Choose a cable link between two published, powered APCs.
/datum/unit_test/netdm_background_service/proc/linked_apcs()
	var/list/by_id = list()
	var/list/levels = list()
	for(var/datum/weakref/key as anything in SSnetdm_observe.known)
		var/obj/machinery/power/apc/apc = key.resolve()
		if(!apc || QDELETED(apc) || apc.netdm_state() != NETDM_STATE_UP)
			continue
		var/node_id = SSnetdm_observe.apc_node_id(apc)
		if(node_id)
			by_id["[node_id]"] = apc
			levels["[apc.z]"] = TRUE
	for(var/level in levels)
		var/datum/http_response/response = world_safe_http_get("[http_base]/api/game/map?z=[level]&limit=8000&outer=true", 5 SECONDS)
		if(response?.status_code != 200)
			continue
		var/list/map = json_decode(response.body)
		for(var/list/edge as anything in map?["edges"])
			var/obj/machinery/power/apc/asker = by_id[edge["a"]]
			var/obj/machinery/power/apc/provider = by_id[edge["b"]]
			if(asker && provider)
				return list(asker, provider)
	return null

/datum/unit_test/netdm_background_service/proc/post_scheduler_load()
	var/datum/http_request/request = new()
	request.prepare(RUSTG_HTTP_METHOD_POST, "[http_base]/api/diagnostics/scheduler/background")
	request.begin_async()
	var/deadline = world.time + 5 SECONDS
	while(!request.is_complete())
		if(world.time > deadline)
			return null
		stoplag()
	return request.into_response()

/datum/unit_test/netdm_background_service/proc/read_scheduler()
	var/datum/http_response/response = world_safe_http_get("[http_base]/api/scheduler", 3 SECONDS)
	if(response?.status_code == 200)
		return json_decode(response.body)
	return null

/// Reconcile all watches of a provider, including a change while subscribe is in flight.
/datum/unit_test/netdm_subscription_lifecycle/Run()
	var/datum/netdm_service_lane/lane = allocate(/datum/netdm_service_lane)
	var/datum/netdm_service_endpoint/subscriber = lane.endpoint_for(allocate(/datum))
	var/instance = "sensor.shared"
	TEST_ASSERT(lane.remember_shell_watch(subscriber, "full", instance, "atmos.sample", 1, "full", "queue", 2), "First watch must be indexed.")
	TEST_ASSERT(lane.remember_shell_watch(subscriber, "latest", instance, "atmos.sample", 1, "full", "latest_value", 1), "Second watch must coexist.")
	subscriber.refused["latest"] = "instance_conflict"
	lane.provider_changed(instance)
	TEST_ASSERT(!length(subscriber.subscribed), "Replacing the provider invalidates both watch keys.")
	TEST_ASSERT_EQUAL(subscriber.refused["latest"], "instance_conflict", "A watch key cannot clear a service registration refusal with the same name.")
	TEST_ASSERT(lane.send("sub-1", list("op" = "subscribe", "endpoint" = subscriber, "key" = "full")), "Start reconciling the old watch.")
	TEST_ASSERT(lane.forget_shell_watch(subscriber, "full"), "Unwatch must remove the old declaration.")
	TEST_ASSERT(lane.accept(list("id" = "sub-1", "ok" = TRUE)), "Consume the in-flight response.")
	TEST_ASSERT(!subscriber.subscribed["full"] && !subscriber.event_watches["full"], "A late ACK cannot resurrect the watch.")
	var/list/watchers = lane.wanted_by[instance]
	var/list/keys = watchers[subscriber.id]
	TEST_ASSERT(length(keys) == 1 && keys[1] == "latest", "The sibling watch is still indexed for reconnection.")
	TEST_ASSERT(lane.send("sub-2", list("op" = "subscribe", "endpoint" = subscriber, "key" = "latest")), "Start a watch against the current provider.")
	lane.provider_changed(instance)
	lane.accept(list("id" = "sub-2", "ok" = TRUE))
	TEST_ASSERT(!subscriber.subscribed["latest"], "A reply for the previous provider cannot settle its replacement.")

	var/datum/netdm_service_endpoint/owner = lane.offer(allocate(/datum), instance, "atmos.telemetry", "atmos.sample", 1)
	var/datum/netdm_service_endpoint/conflict = lane.offer(allocate(/datum), instance, "atmos.telemetry", "atmos.sample", 1)
	owner.attached_node = "1"
	owner.registered[instance] = TRUE
	// Drive the adapter's control receipt independently of the round's live transport.
	var/datum/netrun_adapter/adapter = allocate(/datum/netrun_adapter)
	adapter.next_try = world.time + 10 SECONDS
	adapter.service_registered(lane, owner, instance)
	adapter.outstanding[instance] = list("epoch" = 1)
	adapter.pending = 1
	adapter.on_host_declared(instance, 1, list("ok" = TRUE, "result" = list("host" = "2", "generation" = "1")))
	var/list/publication = list("endpoint" = owner)
	lane.publishes[instance] = publication
	subscriber.subscribed["latest"] = TRUE
	lane.drop(conflict.node)
	adapter.endpoint_retired(conflict)
	TEST_ASSERT(lane.publishes[instance] == publication && subscriber.subscribed["latest"], "Removing a conflicting declaration preserves the owner's queued publication and watches.")
	var/list/host = adapter.host_of(instance)
	TEST_ASSERT_EQUAL(host?["id"], 2, "The confirmed owner's host survives retirement of the conflicting device.")
	adapter.endpoint_retired(owner)
	lane.drop(owner.node)
	TEST_ASSERT(!adapter.host_of(instance) && !lane.publishes[instance] && !subscriber.subscribed["latest"], "Removing the actual owner withdraws the host, publication and watch confirmation.")
