/datum/computer_file/program/netdm_terminal
	filename = "netdm_terminal"
	filedesc = "Сеть станции"
	extended_desc = "Открывает карту, сервисы и терминал сети станции."
	program_icon = "network-wired"
	program_icon_state = "generic"
	category = PROGRAM_CATEGORY_DEVICE
	usage_flags = PROGRAM_ON_COMPUTERS | PROGRAM_ON_TABLETS
	available_on_ntnet = FALSE
	size = 1
	tgui_id = "NtosNetdm"

/datum/computer_file/program/netdm_terminal/ui_data(mob/user)
	var/list/data = get_header_data()
	data["available"] = !!computer?.netdm_terminal_access(user)
	return data

/datum/computer_file/program/netdm_terminal/ui_act(action, list/params, datum/tgui/ui, datum/ui_state/state)
	. = ..()
	if(.)
		return
	if(action == "open_space")
		return computer?.active_program == src && computer.open_netdm_terminal(usr)
