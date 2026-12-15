// Типы физических соединений разъёмов и модулей.
#define SYNTH_CONN_NONE 0
#define SYNTH_CONN_POWER (1 << 0)
#define SYNTH_CONN_FLUID (1 << 1)
#define SYNTH_CONN_DATA (1 << 2)
#define SYNTH_CONN_HEAT (1 << 3)
#define SYNTH_CONN_CONTROL (1 << 4)
#define SYNTH_CONN_OPTICAL (1 << 5)
#define SYNTH_CONN_MECHANICAL (1 << 6)
#define SYNTH_CONN_ALL (SYNTH_CONN_POWER | SYNTH_CONN_FLUID | SYNTH_CONN_DATA | SYNTH_CONN_HEAT | SYNTH_CONN_CONTROL | SYNTH_CONN_OPTICAL | SYNTH_CONN_MECHANICAL)

// Флаги физического разъёма.
#define SYNTH_MOUNT_DEFAULT 0
#define SYNTH_MOUNT_INTERNAL (1 << 0)
#define SYNTH_MOUNT_EXTERNAL (1 << 1)
#define SYNTH_MOUNT_SEALED (1 << 2)
#define SYNTH_MOUNT_SERVICE (1 << 3)

// Идентификаторы возможностей, которые модуль заявляет только данными.
#define SYNTH_CAP_CORE "core"
#define SYNTH_CAP_PUMP "pump"
#define SYNTH_CAP_COOLING "cooling"
#define SYNTH_CAP_REAGENT_PROCESSOR "reagent_processor"
#define SYNTH_CAP_REAGENT_FILTER "reagent_filter"
#define SYNTH_CAP_VISION "vision"
#define SYNTH_CAP_HEARING "hearing"
#define SYNTH_CAP_SPEECH "speech"
#define SYNTH_CAP_RADIO "radio"
#define SYNTH_CAP_POWER_INTAKE "power_intake"
#define SYNTH_CAP_POWER_STORAGE "power_storage"
#define SYNTH_CAP_BIOPOWER "biopower"
#define SYNTH_CAP_ACTUATION "actuation"
#define SYNTH_CAP_HYDRAULIC_DRIVE "hydraulic_drive"
#define SYNTH_CAP_ELECTRIC_DRIVE "electric_drive"
#define SYNTH_CAP_VALVE "valve"
#define SYNTH_CAP_FLUID_STORAGE "fluid_storage"

// Множитель нагрузки шага при беге относительно спокойного шага.
#define SYNTH_RUN_STEP_MULTIPLIER 2

// Результаты предполётной проверки шага: энергии или тепла не хватает.
#define SYNTH_STEP_OK 0
#define SYNTH_STEP_NO_ENERGY (1 << 0)
#define SYNTH_STEP_OVERHEAT (1 << 1)
#define SYNTH_STEP_APPLIED (1 << 2)

// Доля заполнения подключённых резервуаров, при которой помпа даёт полный поток.
#define SYNTH_PUMP_FULL_FLOW_FILL_FRACTION 0.25

// Минимальный поток помпы, при котором гидравлические приводы дают опору.
#define SYNTH_HYDRAULIC_MIN_ACTUATION_FLOW 0.25

// Максимальное замедление хода гидравлических приводов при неполном потоке, децисекунды.
#define SYNTH_HYDRAULIC_GAIT_MAX_SLOWDOWN 0.75

// Прогноз температуры: сглаживание темпа между выборками и порог устойчивого нагрева, K/с.
#define SYNTH_THERMAL_RATE_SMOOTHING 0.5
#define SYNTH_THERMAL_RATE_STABLE 0.001

// Гидравлическая утечка: пороги повреждения части для начала течи и допуска
// магистрали к ремонту, базовый расход HF в секунду и добавка за шаг.
#define SYNTH_HYDRAULIC_LEAK_DAMAGE_THRESHOLD 25
#define SYNTH_HYDRAULIC_REPAIR_DAMAGE_THRESHOLD 15
#define SYNTH_HYDRAULIC_LEAK_RATE 0.5
#define SYNTH_HYDRAULIC_LEAK_LOAD_FACTOR 0.5
#define SYNTH_HYDRAULIC_TRACE_VOLUME 5

// Повреждение изоляции электропривода при brute-повреждении части и допуск к ремонту кабелем.
#define SYNTH_ELECTRIC_INSULATION_DAMAGE_THRESHOLD 25
#define SYNTH_ELECTRIC_INSULATION_REPAIR_DAMAGE_THRESHOLD 15

// Результат обработчика операции модели. Численные данные передаются через список параметров.
#define SYNTH_OPERATION_HANDLED (1 << 0)
#define SYNTH_OPERATION_DENIED (1 << 1)

// Причины результата переноса энергии.
#define SYNTH_TRANSFER_OK "ok"
#define SYNTH_TRANSFER_INVALID "invalid"
#define SYNTH_TRANSFER_NO_SOURCE "no_source"
#define SYNTH_TRANSFER_NO_TARGET "no_target"
#define SYNTH_TRANSFER_SAME_CELL "same_cell"
#define SYNTH_TRANSFER_NO_CAPACITY "no_capacity"
#define SYNTH_TRANSFER_NO_CHARGE "no_charge"
#define SYNTH_TRANSFER_REFUSED "refused"

// Сигналы модели синтетического тела. Первый аргумент обработчика — само тело.
#define COMSIG_SYNTHETIC_REVISION_CHANGED "synthetic_revision_changed"
#define COMSIG_SYNTHETIC_MOUNT_ADDED "synthetic_mount_added"
#define COMSIG_SYNTHETIC_MOUNT_REMOVED "synthetic_mount_removed"
#define COMSIG_SYNTHETIC_MODULE_ADDED "synthetic_module_added"
#define COMSIG_SYNTHETIC_MODULE_REMOVED "synthetic_module_removed"
#define COMSIG_SYNTHETIC_LINK_ADDED "synthetic_link_added"
#define COMSIG_SYNTHETIC_LINK_REMOVED "synthetic_link_removed"
#define COMSIG_SYNTHETIC_CAPABILITY_CHANGED "synthetic_capability_changed"
#define COMSIG_SYNTHETIC_OPERATION_ADDED "synthetic_operation_added"
#define COMSIG_SYNTHETIC_OPERATION_REMOVED "synthetic_operation_removed"
#define COMSIG_SYNTHETIC_CHASSIS_CHANGED "synthetic_chassis_changed"
#define COMSIG_SYNTHETIC_BODY_CHASSIS_CHANGED "synthetic_body_chassis_changed" // (datum/component/synthetic_chassis/chassis) Изменены разъёмы или модули части владельца.
#define COMSIG_SYNTHETIC_BODY_REFRESH "synthetic_body_refresh" // () Пересобрать индекс частей и шасси после изменения конечностей.
#define COMSIG_SYNTHETIC_STEP_AFFORD_CHECK "synthetic_step_afford_check" // () Возвращает SYNTH_STEP_NO_ENERGY или SYNTH_STEP_OVERHEAT, если тело запрещает шаг.
#define COMSIG_SYNTHETIC_STEP_APPLY "synthetic_step_apply" // () Возвращает SYNTH_STEP_APPLIED, если тело обработало шаг.
#define COMSIG_SYNTHETIC_QUERY_ARM_COUNT "synthetic_query_arm_count" // (datum/synthetic_interaction/limb_count_query/query) Корректирует query.count по готовности рук.
#define COMSIG_SYNTHETIC_QUERY_SUPPORTING_LIMBS "synthetic_query_supporting_limbs" // (datum/synthetic_interaction/limb_count_query/query) Корректирует query.count по готовности опорных конечностей.
#define COMSIG_SYNTHETIC_QUERY_HAND_SIDE "synthetic_query_hand_side" // (datum/synthetic_interaction/hand_side_query/query) Устанавливает query.available по готовности руки выбранной стороны.
#define COMSIG_SYNTHETIC_QUERY_HELD_HAND "synthetic_query_held_hand" // (datum/synthetic_interaction/held_hand_query/query) Устанавливает query.usable по готовности руки.
#define COMSIG_SYNTHETIC_QUERY_ACTIVE_ITEM "synthetic_query_active_item" // (datum/synthetic_interaction/active_item_query/query) Очищает query.item, если активная рука не готова.
#define COMSIG_SYNTHETIC_UNARMED_BLOCK "synthetic_unarmed_block" // () Возвращает TRUE, если активная рука не может выполнить действие; сообщение отправляет обработчик.
#define COMSIG_SYNTHETIC_LEG_ATTACK_CHECK "synthetic_leg_attack_check" // (atom/target, intent) Возвращает TRUE, если тело разрешает удар ногой или хвостом.
#define COMSIG_SYNTHETIC_CAN_PULL_CHECK "synthetic_can_pull_check" // (datum/synthetic_interaction/pull_query/query) Устанавливает query.allowed по готовности рук.

// Внешние запросы сервиса, интерфейса и профиля к модели тела.
#define COMSIG_SYNTHETIC_REQUEST_DIAGNOSTICS "synthetic_request_diagnostics" // (datum/synthetic_interaction/diagnostics_query/query) Заполняет query.lines.
#define COMSIG_SYNTHETIC_REQUEST_MODULE_STATUSES "synthetic_request_module_statuses" // (datum/synthetic_interaction/module_status_query/query) Передаёт запрос статусов модулям.
#define COMSIG_SYNTHETIC_REQUEST_MODULES "synthetic_request_modules" // (datum/synthetic_interaction/module_query/query) Передаёт запрос списка модулей модулям.
#define COMSIG_SYNTHETIC_REQUEST_HYDRAULIC_DRIVE "synthetic_request_hydraulic_drive" // (datum/synthetic_interaction/drive_query/query) Передаёт запрос гидравлических приводов части модулям.
#define COMSIG_SYNTHETIC_REQUEST_ELECTRIC_DRIVE "synthetic_request_electric_drive" // (datum/synthetic_interaction/drive_query/query) Передаёт запрос электрических приводов части модулям.
#define COMSIG_SYNTHETIC_REQUEST_REPAIR_HYDRAULIC_LINE "synthetic_request_repair_hydraulic_line" // (datum/synthetic_interaction/drive_action/repair/query) Передаёт действие ремонта гидравлической магистрали модулям.
#define COMSIG_SYNTHETIC_REQUEST_TEST_HYDRAULIC_LINE "synthetic_request_test_hydraulic_line" // (datum/synthetic_interaction/drive_action/test/query) Передаёт действие проверки гидравлической магистрали модулям.
#define COMSIG_SYNTHETIC_REQUEST_REPAIR_ELECTRIC_INSULATION "synthetic_request_repair_electric_insulation" // (datum/synthetic_interaction/drive_action/repair/query) Передаёт действие ремонта изоляции электропривода модулям.
#define COMSIG_SYNTHETIC_REQUEST_TEST_ELECTRIC_INSULATION "synthetic_request_test_electric_insulation" // (datum/synthetic_interaction/drive_action/test/query) Передаёт действие проверки изоляции электропривода модулям.
#define COMSIG_SYNTHETIC_REQUEST_TOGGLE_VALVE "synthetic_request_toggle_valve" // (datum/synthetic_interaction/valve_toggle/query) Передаёт действие переключения клапана модулям.
#define COMSIG_SYNTHETIC_REQUEST_UPDATE_ACTUATION "synthetic_request_update_actuation" // () Пересчитать готовность приводов тела.
#define COMSIG_SYNTHETIC_REQUEST_PUMP_FLOW "synthetic_request_pump_flow" // (datum/synthetic_interaction/pump_flow/query) Передаёт запрос потока помпы модулям.
#define COMSIG_SYNTHETIC_REQUEST_CONTROL "synthetic_request_control" // (datum/synthetic_mount/mount) Возвращает TRUE, если разъём управляем.
#define COMSIG_SYNTHETIC_REQUEST_POWER_AVAILABLE "synthetic_request_power_available" // (datum/synthetic_mount/mount) Возвращает TRUE, если для разъёма есть заряд.
#define COMSIG_SYNTHETIC_REQUEST_SPEND_ENERGY "synthetic_request_spend_energy" // (datum/synthetic_interaction/power_spend/query) Списывает заряд в query.spent.
#define COMSIG_SYNTHETIC_REQUEST_FLUID "synthetic_request_fluid" // (datum/synthetic_interaction/fluid/query) Заполняет query.volume и query.capacity.
#define COMSIG_SYNTHETIC_REQUEST_USE_FLUID "synthetic_request_use_fluid" // (datum/synthetic_interaction/fluid_transfer/query) Списывает HF в query.moved.
#define COMSIG_SYNTHETIC_REQUEST_HYDRAULIC_LEAK_TRACE "synthetic_request_hydraulic_leak_trace" // (amount) Добавляет объём HF к визуальному следу утечки.
#define COMSIG_SYNTHETIC_REQUEST_PATH "synthetic_request_path" // (datum/synthetic_mount/from, datum/synthetic_mount/to, connection_type) Возвращает TRUE, если между разъёмами есть путь нужного типа.
#define COMSIG_SYNTHETIC_REQUEST_ADD_LINK "synthetic_request_add_link" // (datum/synthetic_mount/from, datum/synthetic_mount/to, connection_type, throughput) Создаёт связь между разъёмами.

// Сигнальные взаимодействия модулей с телом. Первый аргумент обработчика —
// тело, второй — объект взаимодействия или аргумент запроса. SEND_SIGNAL
// объединяет битовые результаты; числовые и списочные данные обработчики
// записывают в поля объекта взаимодействия.
#define COMSIG_SYNTHETIC_QUERY_POWER_CELLS "synthetic_query_power_cells" // (datum/synthetic_interaction/power_cells/query) Добавляет ячейки в query.cells.
#define COMSIG_SYNTHETIC_SPEND_POWER "synthetic_spend_power" // (datum/synthetic_interaction/power_spend/query) Списывает заряд в query.spent.
#define COMSIG_SYNTHETIC_QUERY_PUMP_FLOW "synthetic_query_pump_flow" // (datum/synthetic_interaction/pump_flow/query) Добавляет поток в query.flow.
#define COMSIG_SYNTHETIC_QUERY_FLUID "synthetic_query_fluid" // (datum/synthetic_interaction/fluid/query) Добавляет объём и ёмкость в query.volume и query.capacity.
#define COMSIG_SYNTHETIC_USE_FLUID "synthetic_use_fluid" // (datum/synthetic_interaction/fluid_transfer/query) Списывает HF и увеличивает query.moved.
#define COMSIG_SYNTHETIC_GIVE_FLUID "synthetic_give_fluid" // (datum/synthetic_interaction/fluid_transfer/query) Пополняет запас HF и увеличивает query.moved.
#define COMSIG_SYNTHETIC_QUERY_CONTROL "synthetic_query_control" // (datum/synthetic_mount/mount) Возвращает TRUE при наличии управляющей связи с разъёмом.
#define COMSIG_SYNTHETIC_QUERY_CONNECTION_BLOCK "synthetic_query_connection_block" // (datum/synthetic_interaction/connection_block/query) Заполняет query.blocked разъёмами, блокирующими связь.
#define COMSIG_SYNTHETIC_QUERY_HYDRAULIC_DRIVE "synthetic_query_hydraulic_drive" // (datum/synthetic_interaction/drive_query/query) Добавляет подходящие гидравлические приводы в query.drives.
#define COMSIG_SYNTHETIC_QUERY_ELECTRIC_DRIVE "synthetic_query_electric_drive" // (datum/synthetic_interaction/drive_query/query) Добавляет подходящие электроприводы в query.drives.
#define COMSIG_SYNTHETIC_QUERY_PART_ACTUATION "synthetic_query_part_actuation" // (obj/item/bodypart/part) Возвращает TRUE, если у части есть готовый привод.
#define COMSIG_SYNTHETIC_QUERY_ACTUATORS "synthetic_query_actuators" // (datum/synthetic_interaction/actuator_query/query) Добавляет готовые приводы и их разъёмы в query.actuators и query.mounts.
#define COMSIG_SYNTHETIC_QUERY_MODULES "synthetic_query_modules" // (datum/synthetic_interaction/module_query/query) Добавляет модули с query.capability в query.modules, query.mounts и query.items.
#define COMSIG_SYNTHETIC_QUERY_MODULE_STATUSES "synthetic_query_module_statuses" // (datum/synthetic_interaction/module_status_query/query) Добавляет снимки состояния модулей в query.statuses.
#define COMSIG_SYNTHETIC_REPAIR_HYDRAULIC_LINE "synthetic_repair_hydraulic_line" // (datum/synthetic_interaction/drive_action/repair/query) Выбранный гидравлический привод герметизирует магистраль; query.repaired.
#define COMSIG_SYNTHETIC_TEST_HYDRAULIC_LINE "synthetic_test_hydraulic_line" // (datum/synthetic_interaction/drive_action/test/query) Выбранный гидравлический привод завершает проверку магистрали; query.failure.
#define COMSIG_SYNTHETIC_REPAIR_ELECTRIC_INSULATION "synthetic_repair_electric_insulation" // (datum/synthetic_interaction/drive_action/repair/query) Выбранный электропривод восстанавливает изоляцию; query.repaired.
#define COMSIG_SYNTHETIC_TEST_ELECTRIC_INSULATION "synthetic_test_electric_insulation" // (datum/synthetic_interaction/drive_action/test/query) Выбранный электропривод завершает проверку изоляции; query.failure.
#define COMSIG_SYNTHETIC_TOGGLE_VALVE "synthetic_toggle_valve" // (datum/synthetic_interaction/valve_toggle/query) Выбранный клапан переключает состояние при наличии управления; query.handled, query.toggled, query.open.

// Фазы обработки Life. Тело отправляет сигналы в порядке: выработка ресурсов,
// тепловой расчёт, состояние приводов. Обработчик получает секунды тика.
#define COMSIG_SYNTHETIC_PROCESS_RESOURCES "synthetic_process_resources"
#define COMSIG_SYNTHETIC_PROCESS_THERMAL "synthetic_process_thermal"
#define COMSIG_SYNTHETIC_PROCESS_ACTUATION "synthetic_process_actuation"
// (datum/synthetic_interaction/movement_step/query) Сообщает успешным приводам
// шага, какие модули участвовали и с какой нагрузкой.
#define COMSIG_SYNTHETIC_MOVEMENT_STEP "synthetic_movement_step"
