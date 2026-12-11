/////////////////////////////////////////////////////////////
// AIR SENSOR (found in gas tanks)
/////////////////////////////////////////////////////////////

/obj/machinery/air_sensor
	name = "gas sensor"
	icon = 'icons/obj/stationobjs.dmi'
	icon_state = "gsensor1"
	armor_type = /datum/armor/base_and_tarkon

	var/on = TRUE

	var/id_tag
	var/frequency = FREQ_ATMOS_STORAGE
	var/datum/radio_frequency/radio_connection
	///Показания последнего бродкаста: без изменений эфир не засоряем,
	///фан-аут receive_signal по всем консолям не бесплатный
	var/last_report_pressure
	var/last_report_temperature
	var/last_report_moles
	///Крайний срок следующего обязательного бродкаста (heartbeat)
	var/next_forced_report = 0

/obj/machinery/air_sensor/atmos/toxin_tank
	name = "plasma tank gas sensor"
	id_tag = ATMOS_GAS_MONITOR_SENSOR_TOX
/obj/machinery/air_sensor/atmos/toxins_mixing_tank
	name = "toxins mixing gas sensor"
	id_tag = ATMOS_GAS_MONITOR_SENSOR_TOXINS_LAB
/obj/machinery/air_sensor/atmos/oxygen_tank
	name = "oxygen tank gas sensor"
	id_tag = ATMOS_GAS_MONITOR_SENSOR_O2
/obj/machinery/air_sensor/atmos/nitrogen_tank
	name = "nitrogen tank gas sensor"
	id_tag = ATMOS_GAS_MONITOR_SENSOR_N2
/obj/machinery/air_sensor/atmos/mix_tank
	name = "mix tank gas sensor"
	id_tag = ATMOS_GAS_MONITOR_SENSOR_MIX
/obj/machinery/air_sensor/atmos/nitrous_tank
	name = "nitrous oxide tank gas sensor"
	id_tag = ATMOS_GAS_MONITOR_SENSOR_N2O
/obj/machinery/air_sensor/atmos/air_tank
	name = "air mix tank gas sensor"
	id_tag = ATMOS_GAS_MONITOR_SENSOR_AIR
/obj/machinery/air_sensor/atmos/carbon_tank
	name = "carbon dioxide tank gas sensor"
	id_tag = ATMOS_GAS_MONITOR_SENSOR_CO2
/obj/machinery/air_sensor/atmos/incinerator_tank
	name = "incinerator chamber gas sensor"
	id_tag = ATMOS_GAS_MONITOR_SENSOR_INCINERATOR

/obj/machinery/air_sensor/update_icon_state()
		icon_state = "gsensor[on]"

/obj/machinery/air_sensor/process_atmos()
	// Pure telemetry for the atmos monitoring computers: a 2s report cadence is
	// plenty and skips the per-fire signal allocation and radio dispatch.
	if(SSair.times_fired % ATMOS_TELEMETRY_INTERVAL)
		return
	if(on)
		try_report()

///Бродкаст показаний, если они изменились с прошлого отчёта или настал
///heartbeat: у осевшего танка показания стоят на месте, и сигнал зря
///разбегался по receive_signal всех консолей частоты.
/obj/machinery/air_sensor/proc/try_report()
	var/datum/gas_mixture/air_sample = return_air()

	var/pressure = air_sample.return_pressure()
	var/temperature = air_sample.return_temperature()
	var/total_moles = air_sample.total_moles()
	if(world.time < next_forced_report \
		&& !isnull(last_report_pressure) \
		&& abs(pressure - last_report_pressure) < 0.1 \
		&& abs(temperature - last_report_temperature) < 0.1 \
		&& abs(total_moles - last_report_moles) < 0.05)
		return FALSE
	last_report_pressure = pressure
	last_report_temperature = temperature
	last_report_moles = total_moles
	next_forced_report = world.time + ATMOS_TELEMETRY_HEARTBEAT

	var/list/gases = list()
	var/list/report = list(
		"timestamp" = world.time,
		"pressure" = pressure,
		"temperature" = temperature,
		"gases" = gases
	)
	if(total_moles)
		for(var/gas_id in air_sample.get_gases())
			var/gas_name = GLOB.gas_data.names[gas_id]
			gases[gas_name] = air_sample.get_moles(gas_id) / total_moles * 100

	SSnetdm_observe.integration(/datum/netrun_atmos_telemetry)?.sensor_reported(src, report)
	return TRUE


/obj/machinery/air_sensor/proc/set_frequency(new_frequency)
	SSradio.remove_object(src, frequency)
	frequency = new_frequency
	radio_connection = SSradio.add_object(src, frequency, RADIO_ATMOSIA)

/obj/machinery/air_sensor/Initialize(mapload)
	. = ..()
	SSair.start_processing_machine(src)
	set_frequency(frequency)

/obj/machinery/air_sensor/InitNetNode()
	var/instance = netdm_atmos_instance(frequency, id_tag)
	if(!instance)
		return FALSE
	var/datum/component/netdm_node/node = ..("machine.atmos.sensor")
	if(!node)
		return FALSE
	node.offer("atmos.telemetry", "atmos.sample", list(
		"sample" = PROC_REF(netdm_sample),
		"diagnose" = PROC_REF(netdm_diagnose),
	), instance = instance, minor = 1)
	return node

/// Respond with the last sample produced by this sensor.
/obj/machinery/air_sensor/proc/netdm_sample(list/item)
	var/datum/netrun_atmos_telemetry/telemetry = SSnetdm_observe.integration(/datum/netrun_atmos_telemetry)
	if(!telemetry)
		return "not_a_sensor"
	var/list/sample = telemetry.sample_of(src)
	return sample ? list("result" = sample) : "no_sample"

/obj/machinery/air_sensor/Destroy()
	SSnetdm_observe.integration(/datum/netrun_atmos_telemetry)?.remove_sensor(src)
	SSair.stop_processing_machine(src)
	SSradio.remove_object(src, frequency)
	return ..()

/////////////////////////////////////////////////////////////
// GENERAL AIR CONTROL (a.k.a atmos computer)
/////////////////////////////////////////////////////////////
GLOBAL_LIST_EMPTY(atmos_air_controllers)

/obj/machinery/computer/atmos_control
	name = "atmospherics monitoring"
	desc = "Used to monitor the station's atmospherics sensors."
	icon_screen = "tank"
	icon_keyboard = "atmos_key"
	circuit = /obj/item/circuitboard/computer/atmos_control
	light_color = LIGHT_COLOR_CYAN

	var/frequency = FREQ_ATMOS_STORAGE
	var/list/sensors = list(
		ATMOS_GAS_MONITOR_SENSOR_N2 = "Бак азота",
		ATMOS_GAS_MONITOR_SENSOR_O2 = "Бак кислорода",
		ATMOS_GAS_MONITOR_SENSOR_CO2 = "Бак углекислоты",
		ATMOS_GAS_MONITOR_SENSOR_TOX = "Бак плазмы",
		ATMOS_GAS_MONITOR_SENSOR_N2O = "Бак веселящего газа",
		ATMOS_GAS_MONITOR_SENSOR_AIR = "Бак воздушной смеси",
		ATMOS_GAS_MONITOR_SENSOR_MIX = "Бак смеси",
		// ATMOS_GAS_MONITOR_SENSOR_BZ = "BZ Tank",
		// ATMOS_GAS_MONITOR_SENSOR_FREON = "Freon Tank",
		// ATMOS_GAS_MONITOR_SENSOR_HALON = "Halon Tank",
		// ATMOS_GAS_MONITOR_SENSOR_HEALIUM = "Healium Tank",
		// ATMOS_GAS_MONITOR_SENSOR_H2 = "Hydrogen Tank",
		// ATMOS_GAS_MONITOR_SENSOR_HYPERNOBLIUM = "Hypernoblium Tank",
		// ATMOS_GAS_MONITOR_SENSOR_MIASMA = "Miasma Tank",
		// ATMOS_GAS_MONITOR_SENSOR_NO2 = "Nitryl Tank",
		// ATMOS_GAS_MONITOR_SENSOR_PLUOXIUM = "Pluoxium Tank",
		// ATMOS_GAS_MONITOR_SENSOR_PROTO_NITRATE = "Proto-Nitrate Tank",
		// ATMOS_GAS_MONITOR_SENSOR_STIMULUM = "Stimulum Tank",
		// ATMOS_GAS_MONITOR_SENSOR_TRITIUM = "Tritium Tank",
		// ATMOS_GAS_MONITOR_SENSOR_H2O = "Water Vapor Tank",
		// ATMOS_GAS_MONITOR_SENSOR_ZAUKER = "Zauker Tank",
		ATMOS_GAS_MONITOR_LOOP_DISTRIBUTION = "Раздающий контур",
		ATMOS_GAS_MONITOR_LOOP_ATMOS_WASTE = "Контур отходов",
		ATMOS_GAS_MONITOR_SENSOR_INCINERATOR = "Камера сжигания",
		ATMOS_GAS_MONITOR_SENSOR_TOXINS_LAB = "Камера смешивания токсинов"
	)
	var/list/sensor_information = list()
	var/datum/radio_frequency/radio_connection


/obj/machinery/computer/atmos_control/Initialize(mapload)
	. = ..()
	GLOB.atmos_air_controllers += src
	set_frequency(frequency)

/obj/machinery/computer/atmos_control/InitNetNode(endpoint_type = "machine.console.atmos")
	var/datum/component/netdm_node/node = ..(endpoint_type)
	if(!node)
		return FALSE
	node.receive_events(list("atmos.sample" = PROC_REF(netdm_atmos_sample_received)))
	node.receive_results("atmos.telemetry", list("sample" = PROC_REF(netdm_atmos_snapshot_received)))
	SSnetdm_observe.integration(/datum/netrun_atmos_telemetry)?.add_console(src, node)
	return node

/obj/machinery/computer/atmos_control/Destroy()
	GLOB.atmos_air_controllers -= src
	SSradio.remove_object(src, frequency)
	return ..()

/obj/machinery/computer/atmos_control/ui_interact(mob/user, datum/tgui/ui)
	ui = SStgui.try_update_ui(user, src, ui)
	if(!ui)
		ui = new(user, src, "AtmosControlConsole", name)
		ui.open()

/obj/machinery/computer/atmos_control/ui_data(mob/user)
	var/data = list()

	data["sensors"] = list()
	for(var/id_tag in sensors)
		var/long_name = sensors[id_tag]
		var/list/info = sensor_information[id_tag]
		// Молчащий сенсор раньше просто исчезал из списка, и понять, что бак
		// потерян, а не пуст, по консоли было нельзя.
		if(!info)
			data["sensors"] += list(list(
				"id_tag" = id_tag,
				"long_name" = sanitize(long_name),
				"online" = FALSE,
			))
			continue
		var/reported_at = info["timestamp"]
		data["sensors"] += list(list(
			"id_tag"		= id_tag,
			"long_name" 	= sanitize(long_name),
			"online"		= TRUE,
			"pressure"		= info["pressure"],
			"temperature"	= info["temperature"],
			"gases"			= info["gases"],
			// Сенсор шлёт отчёты редко и только при изменениях: возраст показаний
			// отличает "давление стабильно" от "сенсор отвалился".
			"stale"			= isnull(reported_at) || (world.time - reported_at > ATMOS_TELEMETRY_STALE_AFTER),
			"age"			= isnull(reported_at) ? null : DisplayTimeText(world.time - reported_at),
		))
	return data

/obj/machinery/computer/atmos_control/ui_act(action, params)
	. = ..()
	if(.)
		return
	// Точка входа в справочник. Консоль мониторинга - первое, куда идёт инженер
	// в начале смены, и до этой кнопки справочник открывался только из
	// приложения на КПК, то есть попадался на глаза лишь тому, кто и так знал,
	// что он есть.
	if(action == "handbook")
		open_atmos_handbook(usr)
		return TRUE

/obj/machinery/computer/atmos_control/receive_signal(datum/signal/signal)
	// Sensor readings are network deliveries. A radio frame cannot update the
	// authoritative display and must not bypass a disconnected netDM endpoint.
	return

/obj/machinery/computer/atmos_control/proc/set_frequency(new_frequency)
	SSradio.remove_object(src, frequency)
	frequency = new_frequency
	radio_connection = SSradio.add_object(src, frequency, RADIO_ATMOSIA)

//Incinerator sensor only
/obj/machinery/computer/atmos_control/incinerator
	name = "Incinerator Air Control"
	sensors = list(ATMOS_GAS_MONITOR_SENSOR_INCINERATOR = "Камера сжигания")
//Toxins mix sensor only
/obj/machinery/computer/atmos_control/toxinsmix
	name = "Toxins Mixing Air Control"
	sensors = list(ATMOS_GAS_MONITOR_SENSOR_TOXINS_LAB = "Камера смешивания токсинов")

/////////////////////////////////////////////////////////////
// LARGE TANK CONTROL
/////////////////////////////////////////////////////////////

/obj/machinery/computer/atmos_control/tank
	var/input_tag
	var/output_tag
	frequency = FREQ_ATMOS_STORAGE
	circuit = /obj/item/circuitboard/computer/atmos_control/tank
	var/list/input_info
	var/list/output_info
	var/list/netdm_tank_pending = list()
	var/netdm_tank_serial = 0
	var/netdm_tank_next_poll = 0

/obj/machinery/computer/atmos_control/tank/InitNetNode()
	var/datum/component/netdm_node/node = ..("machine.console.atmos.tank")
	if(node)
		node.receive_results("atmos.tank", list(
			"read" = PROC_REF(netdm_tank_answered),
			"configure" = PROC_REF(netdm_tank_answered),
		))
	return node

/obj/machinery/computer/atmos_control/tank/set_frequency(new_frequency)
	frequency = new_frequency

/obj/machinery/computer/atmos_control/tank/oxygen_tank
	name = "Oxygen Supply Control"
	input_tag = ATMOS_GAS_MONITOR_INPUT_O2
	output_tag = ATMOS_GAS_MONITOR_OUTPUT_O2
	sensors = list(ATMOS_GAS_MONITOR_SENSOR_O2 = "Бак кислорода")

/obj/machinery/computer/atmos_control/tank/toxin_tank
	name = "Plasma Supply Control"
	input_tag = ATMOS_GAS_MONITOR_INPUT_TOX
	output_tag = ATMOS_GAS_MONITOR_OUTPUT_TOX
	sensors = list(ATMOS_GAS_MONITOR_SENSOR_TOX = "Бак плазмы")

/obj/machinery/computer/atmos_control/tank/air_tank
	name = "Mixed Air Supply Control"
	input_tag = ATMOS_GAS_MONITOR_INPUT_AIR
	output_tag = ATMOS_GAS_MONITOR_OUTPUT_AIR
	sensors = list(ATMOS_GAS_MONITOR_SENSOR_AIR = "Бак воздушной смеси")

/obj/machinery/computer/atmos_control/tank/mix_tank
	name = "Gas Mix Tank Control"
	input_tag = ATMOS_GAS_MONITOR_INPUT_MIX
	output_tag = ATMOS_GAS_MONITOR_OUTPUT_MIX
	sensors = list(ATMOS_GAS_MONITOR_SENSOR_MIX = "Бак газовой смеси")

/obj/machinery/computer/atmos_control/tank/nitrous_tank
	name = "Nitrous Oxide Supply Control"
	input_tag = ATMOS_GAS_MONITOR_INPUT_N2O
	output_tag = ATMOS_GAS_MONITOR_OUTPUT_N2O
	sensors = list(ATMOS_GAS_MONITOR_SENSOR_N2O = "Бак веселящего газа")

/obj/machinery/computer/atmos_control/tank/nitrogen_tank
	name = "Nitrogen Supply Control"
	input_tag = ATMOS_GAS_MONITOR_INPUT_N2
	output_tag = ATMOS_GAS_MONITOR_OUTPUT_N2
	sensors = list(ATMOS_GAS_MONITOR_SENSOR_N2 = "Бак азота")

/obj/machinery/computer/atmos_control/tank/carbon_tank
	name = "Carbon Dioxide Supply Control"
	input_tag = ATMOS_GAS_MONITOR_INPUT_CO2
	output_tag = ATMOS_GAS_MONITOR_OUTPUT_CO2
	sensors = list(ATMOS_GAS_MONITOR_SENSOR_CO2 = "Бак углекислоты")

/obj/machinery/computer/atmos_control/tank/ui_data(mob/user)
	var/list/data = ..()
	if(netdm_tank_enabled())
		netdm_tank_poll()
	data["tank"] = TRUE
	data["inputting"] = input_info ? input_info["power"] : FALSE
	data["inputRate"] = input_info ? input_info["volume_rate"] : 0
	data["maxInputRate"] = input_info ? MAX_TRANSFER_RATE : 0
	data["outputting"] = output_info ? output_info["power"] : FALSE
	data["outputPressure"] = output_info ? output_info["internal"] : 0
	data["maxOutputPressure"] = output_info ? MAX_OUTPUT_PRESSURE : 0
	return data

/obj/machinery/computer/atmos_control/tank/ui_act(action, params)
	. = ..()
	if(!. && netdm_tank_enabled())
		return netdm_tank_act(action, params, usr)
