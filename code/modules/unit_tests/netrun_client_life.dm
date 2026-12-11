/**
 * NETRUN client: the digital life path.
 *
 * The window is not a viewer: it creates a core, asks for a copy and enters the world, and every answer it shows
 * is what the Host decided. This test runs the client's own procs against a live Host, so a broken request
 * builder or a swallowed reply fails here instead of in someone's round.
 */
/datum/unit_test/netdm_observe/netrun_client_life

/datum/unit_test/netdm_observe/netrun_client_life/Run()
	if(world.GetConfig("env", "NETDM_IPC_MODE") != "v1")
		return
	TEST_ASSERT(wait_until_live(), "Observe must publish the initial map ([SSnetdm_observe.observe_state()]).")
	var/datum/netdm_service_lane/lane = SSnetdm_observe.services
	TEST_ASSERT(lane, "The service lane must exist.")
	var/datum/netrun_adapter/adapter = SSnetdm_observe.netrun
	TEST_ASSERT(adapter, "The NETRUN adapter must exist.")

	// The window belongs to an operator with rights on its own device.
	var/deadline = world.time + 60 SECONDS
	var/datum/device_node = null
	var/instance = null
	var/host_id = 0
	while(world.time < deadline && !host_id)
		for(var/datum/node as anything in adapter.devices)
			var/candidate = adapter.devices[node]
			var/host = adapter.host_of(candidate)
			if(!host)
				continue
			device_node = node
			instance = candidate
			host_id = text2num(host["id"])
			break
		if(!host_id)
			sleep(5)
	TEST_ASSERT(host_id, "At least one device must be declared as a digital host.")

	var/mob/operator = allocate(/mob)
	var/datum/netrun_client/window = new(operator)
	window.bind_device(lane, null, device_node, instance)
	TEST_ASSERT(adapter.grant_operator(lane, window.principal, instance),
		"The operator is granted the rights of its device.")

	// Every step waits for the Host's answer and checks that the answer is one the window can show.
	var/list/expected = list("Ядро", "Отказ", "Не хватает", "Сеть отказала", "не найдено")

	window.notice = null
	TEST_ASSERT(window.life(list("action" = "create", "target" = host_id)), "The window asks for a core.")
	deadline = world.time + 30 SECONDS
	while(world.time < deadline && window.notice == null)
		sleep(5)
	log_world("netDM netrun life create: [window.notice]")
	TEST_ASSERT(window.notice, "The Host answers the core request.")
	var/answered = FALSE
	for(var/word as anything in expected)
		if(findtext(window.notice, word))
			answered = TRUE
			break
	TEST_ASSERT(answered, "The answer is a decision, not silence: [window.notice]")

	// The projection carries the observer's cores after the request; a window that cannot read them is blind.
	window.next_poll = 0
	window.request_panel()
	deadline = world.time + 30 SECONDS
	while(world.time < deadline && !islist(window.panel))
		sleep(5)
	TEST_ASSERT(islist(window.panel), "The Host answers with a projection: [window.error]")
	TEST_ASSERT(islist(window.panel["lives"]), "The projection carries the observer's cores.")

	// A copy needs storage. The window must report the refusal instead of pretending the copy exists.
	window.notice = null
	window.life(list("action" = "backup", "target" = host_id))
	deadline = world.time + 30 SECONDS
	while(world.time < deadline && window.notice == null)
		sleep(5)
	TEST_ASSERT(window.notice, "A core copy answers, even when it cannot be made: [window.notice]")

	// Entering where the core lives is the first travel step; a refusal must name the reason.
	window.notice = null
	window.travel(list("mode" = "enter", "target" = host_id))
	deadline = world.time + 30 SECONDS
	while(world.time < deadline && window.notice == null)
		sleep(5)
	log_world("netDM netrun enter: [window.notice]")
	TEST_ASSERT(window.notice, "Entering answers with a state or a reason: [window.notice]")

	// The move needs a fresh projection: the presence appeared after the last read.
	window.next_poll = 0
	window.request_panel()
	deadline = world.time + 30 SECONDS
	while(world.time < deadline && !islist(window.panel?["presence"]))
		sleep(5)
	var/other_host = 0
	for(var/datum/node as anything in adapter.devices)
		var/host = adapter.host_of(adapter.devices[node])
		if(!host)
			continue
		var/id = text2num(host["id"])
		if(id && id != host_id)
			other_host = id
			break
	if(other_host)
		window.notice = null
		window.travel(list("mode" = "move", "target" = other_host))
		deadline = world.time + 30 SECONDS
		while(world.time < deadline && window.notice == null)
			sleep(5)
		log_world("netDM netrun move: [window.notice]")
		TEST_ASSERT(window.notice, "A move answers with a route or a reason: [window.notice]")

	qdel(window)
	qdel(operator)

/// The live test runner has no DreamSeeker; only its actor session is supplied by the fixture.
/datum/netrun_client/door_slice_test/operator_user()
	return owner

/datum/unit_test/netdm_observe/netrun_door_slice/proc/refresh_panel(datum/netrun_client/window)
	if(world.time >= window.next_poll)
		window.request_panel()
	sleep(2)

/datum/unit_test/netdm_observe/netrun_door_slice/proc/wait_for_presence(datum/netrun_client/window, host)
	var/deadline = world.time + 25 SECONDS
	while(world.time < deadline)
		var/list/presence = window.panel?["presence"]
		if(presence?["state"] == "idle" && "[presence["host"]]" == "[host]")
			return TRUE
		refresh_panel(window)
	return FALSE

/datum/unit_test/netdm_observe/netrun_door_slice/proc/wait_for_door_result(datum/netrun_client/window, state)
	var/deadline = world.time + 25 SECONDS
	while(world.time < deadline)
		for(var/list/operation as anything in window.panel?["operations"])
			if(operation["status"] != "committed" || !istext(operation["result"]))
				continue
			var/list/result = json_decode(operation["result"])
			if(result?["state"] == state)
				return result
		refresh_panel(window)
	return null

/datum/unit_test/netdm_observe/netrun_door_slice/Run()
	if(world.GetConfig("env", "NETDM_IPC_MODE") != "v1")
		return
	TEST_ASSERT(wait_until_live(), "Host published the initial map.")
	var/turf/entry = run_loc_floor_bottom_left
	var/turf/target = get_step(entry, EAST)
	var/area/served = test_zone(/area/netdm_test/first)
	assign_area(entry, served)
	assign_area(target, served)
	var/obj/machinery/power/apc/apc = allocate(/obj/machinery/power/apc, entry)
	TEST_ASSERT(wait_for_fact(WEAKREF(apc), entry), "The two devices have a published wired segment.")

	var/obj/item/modular_computer/pda/deck = allocate(/obj/item/modular_computer/pda, entry)
	deck.enabled = TRUE
	deck.set_anchored(TRUE)
	var/datum/component/netdm_node/source = deck.GetComponent(/datum/component/netdm_node)
	TEST_ASSERT(source, "The PDA participates in the physical network.")
	// Use a deterministic wired attachment for the actuator test; the device and endpoint are the real PDA.
	source.mount = NETDM_MOUNT_FIXED
	source.radio_range = 0
	SSnetdm_observe.node_changed(source)
	var/datum/netdm_service_lane/lane = SSnetdm_observe.services
	var/datum/netrun_adapter/adapter = SSnetdm_observe.netrun
	var/source_instance = SSnetdm_observe.integration(/datum/netdm_diagnostics).offer_shell(source)
	var/obj/machinery/door/airlock/door = allocate(/obj/machinery/door/airlock, target)
	door.req_access = list(ACCESS_ENGINE_EQUIP)
	door.req_one_access = null
	door.autoclose = FALSE
	var/door_instance = SSnetdm_observe.integration(/datum/netrun_door_service).add_door(door)
	TEST_ASSERT(source_instance && door_instance && door.density, "The wired deck and the closed airlock offer services.")
	var/deadline = world.time + 40 SECONDS
	while(world.time < deadline && !(adapter.host_of(source_instance) && adapter.host_of(door_instance)))
		sleep(2)
	var/source_host = adapter.host_of(source_instance)?["id"]
	var/door_host = adapter.host_of(door_instance)?["id"]
	TEST_ASSERT(source_host && door_host, "NETRUN registered both physical devices.")

	var/mob/living/carbon/human/operator = allocate(/mob/living/carbon/human, entry)
	var/obj/item/card/id/card = allocate(/obj/item/card/id, entry)
	card.access = list(ACCESS_ENGINE_EQUIP)
	TEST_ASSERT(operator.put_in_active_hand(card) && door.netrun_can_operate(operator), "The fixture has the door's ordinary engineering access.")
	var/datum/netrun_client/door_slice_test/window = new(operator)
	var/datum/netdm_terminal/terminal = allocate(/datum/netdm_terminal, deck)
	window.principal = "netrun-door-test"
	window.bind_device(lane, deck, source, source_instance, terminal)
	allocated += window
	TEST_ASSERT(window.travel(list("mode" = "enter")), "The operator enters NETRUN without a digital-life core.")
	TEST_ASSERT(wait_for_presence(window, source_host), "The presence materializes on the deck: [window.notice].")
	TEST_ASSERT(window.execute(list("action" = "net.scan")), "The operator can scan for a destination.")
	deadline = world.time + 25 SECONDS
	var/discovered = FALSE
	while(world.time < deadline && !discovered)
		for(var/list/host as anything in window.panel?["hosts"])
			if("[host["host"]]" == "[door_host]")
				discovered = TRUE
				break
		if(!discovered)
			refresh_panel(window)
	TEST_ASSERT(discovered, "Scanning locates the actual airlock host.")
	TEST_ASSERT(window.travel(list("mode" = "move", "target" = "[door_host]")), "Movement uses the discovered airlock as the destination.")
	TEST_ASSERT(wait_for_presence(window, door_host), "The operator reaches the actual airlock host: [window.notice].")

	TEST_ASSERT(window.execute(list("action" = "device.door.open", "target" = "[door_host]")), "The direct action queues an open request.")
	var/list/opened = wait_for_door_result(window, "open")
	TEST_ASSERT(opened?["changed"] && !door.density, "NETRUN confirms an actual physical opening: [window.notice].")
	TEST_ASSERT(window.start_preset(list("action" = "close", "target" = "[door_host]")), "The built-in program queues the same kind of command.")
	var/list/closed = wait_for_door_result(window, "closed")
	TEST_ASSERT(closed?["changed"] && door.density, "The preset confirms an actual physical closing: [window.notice].")

	sleep(1 SECONDS)
	door.welded = TRUE
	TEST_ASSERT(window.execute(list("action" = "device.door.open", "target" = "[door_host]")), "The operator can request opening a welded door.")
	deadline = world.time + 25 SECONDS
	var/refused = FALSE
	while(world.time < deadline && !refused)
		for(var/list/operation as anything in window.panel?["operations"])
			if(operation["status"] == "rejected" && operation["reason"] == "door_blocked")
				refused = TRUE
				break
		if(!refused)
			refresh_panel(window)
	TEST_ASSERT(refused && door.density, "The receiver's physical refusal reaches the operator and the door stays closed: [window.notice].")

	var/old_session = window.operator_session
	var/old_endpoint = window.endpoint_id
	var/old_generation = window.endpoint_generation
	// Simulate a close whose final leave couldn't reach the lane.
	adapter.unbind_operator(window)
	qdel(window)
	window = new(operator)
	window.principal = "netrun-door-test"
	window.bind_device(lane, deck, source, source_instance, terminal)
	allocated += window
	window.travel(list("mode" = "enter"))
	TEST_ASSERT(wait_for_presence(window, source_host), "The same PDA reopens at its own host, not at the previous door.")
	TEST_ASSERT(window.operator_session > old_session && window.endpoint_id == old_endpoint, "The same PDA endpoint gets a fresh operator session.")
	TEST_ASSERT(!adapter.operator_for(old_endpoint, old_generation, window.principal, old_session), "An old delivery cannot claim the new operator.")
	TEST_ASSERT(adapter.operator_for(old_endpoint, old_generation, window.principal, window.operator_session) == operator, "The live generation resolves the operator.")

	var/datum/netdm_service_endpoint/attachment = lane.by_node[source]
	attachment.refused[source_instance] = "unknown_endpoint"
	TEST_ASSERT(deck.moveToNullspace(), "The test PDA leaves the world topology.")
	deadline = world.time + 35 SECONDS
	while(world.time < deadline && adapter.host_of(source_instance))
		refresh_panel(window)
	TEST_ASSERT(!adapter.host_of(source_instance), "Disconnection withdraws the PDA's digital host.")
	deck.forceMove(entry)
	deadline = world.time + 35 SECONDS
	while(world.time < deadline && !adapter.host_of(source_instance))
		refresh_panel(window)
	var/rebound_host = adapter.host_of(source_instance)?["id"]
	TEST_ASSERT(rebound_host && rebound_host != source_host, "Reconnection publishes a fresh physical attachment and host.")
	TEST_ASSERT(!attachment.refused[source_instance], "Refusals are local to the retired attachment.")
	window.travel(list("mode" = "enter"))
	TEST_ASSERT(wait_for_presence(window, rebound_host), "The same PDA can enter from the replacement attachment.")
	TEST_ASSERT(window.endpoint_generation > old_generation, "An obsolete endpoint generation cannot address the rebound PDA.")

/// Physical source for mode tests. An endpoint is unnecessary for projecting the capabilities of a terminal.
/datum/netdm_terminal/workspace_access_test/New(atom/device)
	device_ref = WEAKREF(device)

/datum/netdm_space_actor/entity/workspace_access_test/New()
	return

/datum/netrun_client/workspace_access_test/blocks_shell_presence()
	return !!operator_session

/datum/unit_test/netdm_workspace_access/Run()
	var/obj/item/implant/netdm_terminal/implant = allocate(/obj/item/implant/netdm_terminal)
	var/datum/netdm_terminal/workspace_access_test/terminal = allocate(/datum/netdm_terminal/workspace_access_test, implant)
	var/datum/netdm_space/workspace = allocate(/datum/netdm_space, terminal)
	var/list/access = workspace.ui_data(null)["access"]
	TEST_ASSERT_EQUAL(access["mode"], "terminal", "A neural link opens the same workspace in terminal mode.")
	TEST_ASSERT(access["terminal"] && access["presence"] && access["netrun"] && !access["surface"] && !access["leaveRole"], "The ordinary terminal offers the device console and the available entry paths.")
	TEST_ASSERT(access["immerse"], "A neural link offers diving in the regular round.")
	TEST_ASSERT(!workspace.dispatch_ui_action("surface", null, null, GLOB.always_state), "A terminal session cannot use the surfacing action.")

	workspace.shell_entry_pending = TRUE
	access = workspace.workspace_access()
	TEST_ASSERT(!access["netrun"] && !access["immerse"] && !workspace.enter(), "A pending shell entry prevents concurrent entry and hides the competing NETRUN control.")
	workspace.shell_entry_pending = FALSE
	workspace.presence = list("state" = "active")
	access = workspace.workspace_access()
	TEST_ASSERT(access["terminal"] && access["presence"] && !access["netrun"], "An existing shell presence retains the device console and excludes an independent NETRUN presence.")

	workspace.immersed = TRUE
	access = workspace.workspace_access()
	TEST_ASSERT_EQUAL(access["mode"], "immersed", "Diving changes the available controls on the same workspace.")
	TEST_ASSERT(access["presence"] && access["surface"] && !access["terminal"] && !access["netrun"] && !access["immerse"], "A diver can use the network and surface.")
	TEST_ASSERT(!workspace.dispatch_ui_action("terminal", list("command" = "clear"), null, GLOB.always_state), "Forged terminal actions are refused while immersed.")
	TEST_ASSERT(workspace.dispatch_ui_action("surface", null, null, GLOB.always_state) && !workspace.immersed && workspace.presence?["state"] == "active", "Surfacing restores terminal mode and preserves the existing shell presence.")

	workspace.presence = null
	workspace.netrun = new /datum/netrun_client/workspace_access_test
	workspace.netrun.operator_session = 1
	access = workspace.workspace_access()
	TEST_ASSERT(access["netrun"] && access["terminal"] && !access["presence"] && !access["immerse"] && !workspace.enter(), "A claimed NETRUN generation keeps the physical terminal and excludes ordinary entry.")

	var/retired_stream = "retired-test-stream"
	var/retired_epoch = workspace.shell_presence_epoch
	workspace.shell_presence_stream = retired_stream
	workspace.shell_presence_ready = TRUE
	workspace.shell_entry_pending = TRUE
	workspace.presence_poll_pending = TRUE
	workspace.pending = 2
	workspace.workspace_access()
	TEST_ASSERT(!workspace.shell_entry_pending && !workspace.presence_poll_pending && !workspace.shell_presence_known(), "A new stream drops pending shell presence work and requires a fresh confirmation.")
	workspace.presence_answered(retired_epoch, retired_stream, list("status" = "present", "state" = "active"))
	workspace.shell_entry_answered(retired_stream, list("status" = "entered", "presence" = 1, "state" = "active"))
	TEST_ASSERT(workspace.pending == 1 && !workspace.presence, "Responses from a retired stream neither restore presence nor take a current request slot.")

	var/datum/netdm_space_actor/entity/workspace_access_test/entity = allocate(/datum/netdm_space_actor/entity/workspace_access_test)
	var/datum/netdm_space/entity_workspace = allocate(/datum/netdm_space, entity)
	access = entity_workspace.ui_data(null)["access"]
	TEST_ASSERT_EQUAL(access["mode"], "entity", "A bodyless actor projects the entity role in the common workspace.")
	TEST_ASSERT(access["presence"] && access["leaveRole"] && !access["terminal"] && !access["netrun"] && !access["surface"], "An entity retains the network and role controls.")
	TEST_ASSERT(!entity_workspace.dispatch_ui_action("terminal", list("command" = "clear"), null, GLOB.always_state), "The entity cannot use a physical terminal action.")
