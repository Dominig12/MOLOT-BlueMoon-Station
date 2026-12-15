// Объекты взаимодействия модулей: запросы данных и действий, которые тело
// передаёт обработчикам сигналов. Обработчики-модули заполняют поля объекта,
// а возвращаемые сигналом биты используются только для логических ответов.

/datum/synthetic_interaction
	var/datum/synthetic_mount/mount

/datum/synthetic_interaction/New(datum/synthetic_mount/new_mount = null)
	. = ..()
	mount = new_mount

// Запрос разъёмов, блокирующих указанный тип связи.
/datum/synthetic_interaction/connection_block
	var/connection_type = SYNTH_CONN_NONE
	var/list/blocked = list()

// Поиск приводов части. Подтип привода читает только свои поля требований.
/datum/synthetic_interaction/drive_query
	var/obj/item/bodypart/part
	var/list/drives = list()
	var/list/mounts = list()
	var/list/items = list()
	var/require_damage_leak = FALSE
	var/require_line_test = FALSE
	var/require_insulation_damage = FALSE
	var/require_insulation_test = FALSE
	var/require_not_thermal_damage = FALSE

// Запрос готовых приводов по владельцу, части и требуемой возможности.
// При положительном step_weight обработчики также заполняют power_costs и
// heat_costs — стоимость и нагрев каждого привода уже с учётом множителя шага.
/datum/synthetic_interaction/actuator_query
	var/mob/living/carbon/human/owner
	var/obj/item/bodypart/part
	var/leg_only = FALSE
	var/skip_disabled_parts = FALSE
	var/capability
	var/step_weight = 0
	var/list/actuators = list()
	var/list/mounts = list()
	var/list/power_costs = list()
	var/list/heat_costs = list()

// Запрос установленных модулей с указанной возможностью.
/datum/synthetic_interaction/module_query
	var/capability
	var/list/modules = list()
	var/list/mounts = list()
	var/list/items = list()

// Снимок состояния установленного модуля. Общие поля заполняет базовый
// модуль, особые данные подтипов — переопределённый fill_status_snapshot.
/datum/synthetic_module_status
	var/datum/synthetic_module/module
	var/name
	var/datum/synthetic_mount/mount
	var/obj/item/item
	var/list/capabilities = list()
	var/enabled = TRUE
	var/ready = FALSE
	var/leak_rate = 0
	var/has_power_cell = FALSE
	var/charge = 0
	var/capacity = 0
	var/fluid_volume = 0
	var/fluid_capacity = 0
	var/hydraulic_damage_leak_rate = 0
	var/hydraulic_leak_rate = 0
	var/hydraulic_line_needs_test = FALSE
	var/electric_insulation_damage = FALSE
	var/electric_insulation_needs_test = FALSE
	var/thermal_damage = FALSE

// Запрос снимков состояния установленных модулей.
/datum/synthetic_interaction/module_status_query
	var/capability
	var/datum/synthetic_module/target
	var/list/statuses = list()

// Корректировка результата подсчёта конечностей по готовности приводов.
/datum/synthetic_interaction/limb_count_query
	var/count = 0
	var/check_disabled = TRUE

// Запрос диагностических строк текущего состояния тела.
/datum/synthetic_interaction/diagnostics_query
	var/list/lines = list()

// Проверка готовности руки выбранной стороны.
/datum/synthetic_interaction/hand_side_query
	var/left_hand = TRUE
	var/available = TRUE

// Проверка готовности руки, полученной для индекса удержания.
/datum/synthetic_interaction/held_hand_query
	var/obj/item/bodypart/hand
	var/usable = TRUE

// Проверка доступности предмета в активной руке.
/datum/synthetic_interaction/active_item_query
	var/obj/item/bodypart/arm
	var/obj/item/item

// Проверка возможности удержания и перетаскивания при готовых руках.
/datum/synthetic_interaction/pull_query
	var/allowed = TRUE

// Действие выбранного привода. target указывает на модуль, чей обработчик
// должен выполнить операцию; handled отличает отказ от отсутствия обработчика.
/datum/synthetic_interaction/drive_action
	var/datum/synthetic_module/target
	var/handled = FALSE

/datum/synthetic_interaction/drive_action/repair
	var/repaired = FALSE

/datum/synthetic_interaction/drive_action/test
	var/failure = null

// Переключение выбранного клапана.
/datum/synthetic_interaction/valve_toggle
	var/datum/synthetic_module/valve
	var/handled = FALSE
	var/toggled = FALSE
	var/open = FALSE

// Запрос ячеек питания. Пустой mount означает все установленные источники.
/datum/synthetic_interaction/power_cells
	var/list/cells = list()

// Запрос списания энергии. Пустой mount означает все подключённые источники.
/datum/synthetic_interaction/power_spend
	var/amount = 0
	var/spent = 0

/datum/synthetic_interaction/power_spend/New(datum/synthetic_mount/new_mount = null, new_amount = 0)
	. = ..(new_mount)
	amount = new_amount

// Запрос потока помпы. Пустой mount означает все установленные помпы.
/datum/synthetic_interaction/pump_flow
	var/flow = 0

// Запрос объёма и ёмкости HF. Пустой mount означает все установленные баки.
/datum/synthetic_interaction/fluid
	var/volume = 0
	var/capacity = 0

// Запрос списания или пополнения HF. Пустой mount означает все подключённые баки.
/datum/synthetic_interaction/fluid_transfer
	var/amount = 0
	var/moved = 0

/datum/synthetic_interaction/fluid_transfer/New(datum/synthetic_mount/new_mount = null, new_amount = 0)
	. = ..(new_mount)
	amount = new_amount

// Контекст успешного шага: модули, получившие нагрузку, и её множитель.
/datum/synthetic_interaction/movement_step
	var/list/modules = list()
	var/step_weight = 0
