// Результат одного переноса энергии между двумя ячейками.
/datum/synthetic_energy_transfer_result
	var/requested = 0
	var/spent = 0
	var/accepted = 0
	var/lost = 0
	var/reason = SYNTH_TRANSFER_OK

/datum/synthetic_energy_transfer_result/New(new_requested, new_spent, new_accepted, new_lost, new_reason)
	. = ..()
	requested = new_requested
	spent = new_spent
	accepted = new_accepted
	lost = new_lost
	reason = new_reason

// Переносит до amount единиц заряда источника. КПД задаёт, какая доля
// списанного дойдёт до приёмника; остаток считается потерями. Часть заряда
// сверх reserve не расходуется. Фактически списанное определяется по изменению
// заряда, поэтому ячейка с особым use() не создаёт энергию в приёмнике.
/proc/synthetic_transfer_energy(obj/item/stock_parts/cell/source, obj/item/stock_parts/cell/target, amount, efficiency = 1, reserve = 0)
	if(!istype(source) || QDELETED(source))
		return new /datum/synthetic_energy_transfer_result(isnum(amount) ? amount : 0, 0, 0, 0, SYNTH_TRANSFER_NO_SOURCE)
	if(!istype(target) || QDELETED(target))
		return new /datum/synthetic_energy_transfer_result(isnum(amount) ? amount : 0, 0, 0, 0, SYNTH_TRANSFER_NO_TARGET)
	if(source == target)
		return new /datum/synthetic_energy_transfer_result(isnum(amount) ? amount : 0, 0, 0, 0, SYNTH_TRANSFER_SAME_CELL)
	if(!isnum(amount) || amount <= 0 || !isnum(efficiency) || efficiency <= 0 || efficiency > 1 || !isnum(reserve) || reserve < 0)
		return new /datum/synthetic_energy_transfer_result(isnum(amount) ? amount : 0, 0, 0, 0, SYNTH_TRANSFER_INVALID)
	var/target_free = max(target.maxcharge - target.charge, 0)
	if(target_free <= 0)
		return new /datum/synthetic_energy_transfer_result(amount, 0, 0, 0, SYNTH_TRANSFER_NO_CAPACITY)
	var/source_available = max(source.charge - reserve, 0)
	if(source_available <= 0)
		return new /datum/synthetic_energy_transfer_result(amount, 0, 0, 0, SYNTH_TRANSFER_NO_CHARGE)
	var/to_spend = min(amount, source_available, target_free / efficiency)
	if(to_spend <= 0)
		return new /datum/synthetic_energy_transfer_result(amount, 0, 0, 0, SYNTH_TRANSFER_NO_CHARGE)
	var/charge_before = source.charge
	if(!source.use(to_spend))
		return new /datum/synthetic_energy_transfer_result(amount, 0, 0, 0, SYNTH_TRANSFER_REFUSED)
	if(QDELETED(source))
		return new /datum/synthetic_energy_transfer_result(amount, 0, 0, 0, SYNTH_TRANSFER_REFUSED)
	var/spent = charge_before - source.charge
	if(spent <= 0)
		return new /datum/synthetic_energy_transfer_result(amount, 0, 0, 0, SYNTH_TRANSFER_REFUSED)
	var/accepted = target.give(spent * efficiency)
	return new /datum/synthetic_energy_transfer_result(amount, spent, accepted, spent - accepted, SYNTH_TRANSFER_OK)
