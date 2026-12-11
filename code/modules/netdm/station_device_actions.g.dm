// GENERATED from contracts/station-devices.json by scripts/gen-station-devices.ps1. Do not edit.
// Station command access declarations.

/proc/netdm_station_action_access(service, command)
	var/static/list/access = list(
		"atmos.pump/set_pump_power" = list("required" = list(ACCESS_ATMOSPHERICS)),
		"ntnet.relay/set_enabled" = list("required" = list(ACCESS_NETWORK)),
		"ntnet.relay/restart" = list("required" = list(ACCESS_NETWORK)),
		"station.power/triage" = list("required" = list(ACCESS_ENGINE)),
	)
	return access["[service]/[command]"]
