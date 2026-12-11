/obj/item/modular_computer/laptop/buildable/cyberdeck
	name = "кибердек"
	desc = "Полевой сетевой компьютер. Для работы нужны процессор, накопитель, сетевая карта и питание."

/obj/item/modular_computer/laptop/buildable/cyberdeck/netdm_terminal_access(mob/user)
	var/obj/item/computer_hardware/processor_unit/processor = all_components[MC_CPU]
	var/obj/item/computer_hardware/network_card/card = all_components[MC_NET]
	return processor?.enabled && card?.enabled && all_components[MC_HDD] && ..()

/obj/item/modular_computer/laptop/preset/Initialize(mapload)
	. = ..()
	install_component(new /obj/item/computer_hardware/processor_unit/small)
	install_component(new /obj/item/computer_hardware/battery(src, /obj/item/stock_parts/cell/computer))
	install_component(new /obj/item/computer_hardware/hard_drive)
	install_component(new /obj/item/computer_hardware/network_card)
	install_programs()


/obj/item/modular_computer/laptop/preset/proc/install_programs()
	return




/obj/item/modular_computer/laptop/preset/civilian
	desc = "A low-end laptop often used for personal recreation."


/obj/item/modular_computer/laptop/preset/civilian/install_programs()
	var/obj/item/computer_hardware/hard_drive/hard_drive = all_components[MC_HDD]
	hard_drive.store_file(new/datum/computer_file/program/chatclient())
