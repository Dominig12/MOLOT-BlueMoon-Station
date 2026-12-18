# NetFabric — прикладной сетевой слой BlueMoon

Модуль связывает игровые объекты с транспортом `netDM-core`. Транспорт, топология,
маршрутизация, состояния запросов и Game Clock остаются в `SSnetdm`; NetFabric
добавляет универсальные узлы, прикладной конверт запросов, права и секторные шлюзы.

## Узлы, отправители и приёмники

Единица сети — `/datum/component/netfabric_node`. Один и тот же компонент умеет:

- принимать запросы через сервис `netfabric`, принадлежащий своему узлу;
- отправлять запросы другому узлу через Host NetDM.

Узел не знает игровой домен. Конкретный объект сам реализует свои операции:

```dm
/obj/machinery/camera/netfabric_setup(datum/component/netfabric_node/node)
	node.add_endpoint(
		"get_status",
		CALLBACK(src, PROC_REF(netfabric_get_status)),
		NETFABRIC_ACCESS_PRIVATE,
		FALSE,
		"Состояние камеры",
		CALLBACK(src, PROC_REF(netfabric_authorize_view)))
	return TRUE
```

Отправка выполняется от узла исходного объекта к узлу целевого:

```dm
var/correlation = console.netfabric_request_camera_frame(camera, CALLBACK(src, PROC_REF(on_frame)), 3)
```

Внутри это `SSnetdm.send_request(source_node, "netfabric", endpoint, envelope, callback,
timeout, ttl, target_node)`. Host сам проверяет наличие маршрута между узлами в текущей
топологии. Локальная проверка существования endpoint не заменяет сетевой маршрут.

Компонент создаётся через `datum.netfabric_connect()`, удаляется через
`datum.netfabric_disconnect()`. Узел получает позицию от `datum.netfabric_anchor()`:
для атома это сам объект, для программы ПДА — её компьютер. `techweb_holder`
автоматически подключает узел к своему родителю.

### Права на endpoint

- `NETFABRIC_ACCESS_PUBLIC` — может обратиться любой узел.
- `NETFABRIC_ACCESS_TRUSTED` — только активный узел NetFabric.
- `NETFABRIC_ACCESS_PRIVATE` — обязателен собственный `authorizer` объекта.

Авторизатор получает список с `context`, `data`, `sourceNode`, `sourceOwner`,
`receiver` и `endpoint`. Возврат `null`/`TRUE` разрешает запрос, строка задаёт
машинную причину отказа. Авторизатор и обработчик выполняются синхронно, без сна и
тяжёлой работы; после `do_after`/ожиданий объект обязан проверить себя и цель заново.
Объектные роли задаются полиморфными методами самих типов, а не централизованными
списками `istype`: например, `netfabric_can_control_telecomms()` для контроллеров
телекомов и `netfabric_camera_access(camera)` для устройств наблюдения.

## Секторы и NTNet Relay

Каждый узел подключается двунаправленными звеньями к шлюзу своего сектора.
Шлюз сектора соединяется с общим хабом `SSnetfabric` только при наличии исправного
и включённого `/obj/machinery/ntnet_relay` в этом же секторе:

- внутри одного сектора узлы общаются через шлюз сектора без ретранслятора;
- между секторами маршрут идёт через шлюз → общий хаб → шлюз и открывается только
  при рабочем ретрансляторе на обеих сторонах;
- при выключении, поломке или удалении ретранслятора межсекторные звенья снимаются
  при следующем обновлении топологии.

Сектор определяется через `SSmapping.space_grid` и `netfabric_sector_key(z)`.
Положение узла и сектор обновляются при перемещении якоря; перед запросом и
обработкой вызывается `SSnetfabric.refresh_topology()`.

## Встроенные адаптеры

### Камеры

- `/obj/machinery/camera` — приёмник `get_status` и `capture_frame`.
- `/obj/machinery/computer/security`, `camera_advanced`, `/obj/item/camera_bug`,
  SecurEye и ИИ — узлы-отправители.
- `capture_frame` проверяет сети, z-уровни, права консоли/SecurEye/ИИ и
  `antag_training_camera_visible`; рендер ограничен радиусом до 4 тайлов и
  вызывается без `CHECK_TICK`, чтобы не усыплять обработчик.
- Кадр кодируется в PNG/base64 с ограничением размера; интервал между кадрами
  ограничен `NETFABRIC_CAMERA_FRAME_COOLDOWN`.
- Консоль запрашивает кадр через `netfabric_request_camera_frame(camera, callback, radius)`.
- Стандартная консоль охраны, SecurEye и `camera_bug` запрашивают `get_status` и
  `capture_frame` у выбранной камеры, а интерфейс `CameraConsole` показывает
  полученный по сети PNG-кадр вместо локального `vis_contents`.

### ПДА и мессенджер

- Узел устройства `/obj/item/modular_computer` является отправителем.
- Узел программы `/datum/computer_file/program/messenger` принимает `list_contacts`,
  `list_chats`, `get_chat`, `send_message`.
- Приватный авторизатор разрешает запрос только узлу собственного компьютера:
  другой узел не может читать чужие чаты или отправлять сообщения от чужого ПДА.
- Отправка сообщения проходит штатные проверки кулдауна, глушилки, тренировочных зон,
  санитизацию и обычную доставку через существующий мессенджер.
- Удобные вызовы: `messenger.netfabric_request_contacts()`,
  `netfabric_request_chats()`, `netfabric_request_chat()`,
  `netfabric_request_send_message()`.

### Телефоны

- Каждый `/obj/structure/transmitter` — узел с endpoints `get_status`, `list_phones`,
  `receive_call`, `hang_up`, `set_dnd`.
- Исходящий телефон отправляет `receive_call` узлу целевого аппарата; обработчик
  проверяет сети, DND, занятость линии и запускает штатный `start_call()`.
- Интерфейс телефона получает список аппаратов и собственный статус через
  `list_phones`/`get_status`, а набор и переключатель DND отправляют
  `receive_call`/`set_dnd` через сеть.
- Голосовая передача и DND остаются в телефонной подсистеме.
- Отправители: `netfabric_dial(target, callback)`, `netfabric_hang_up()`,
  `netfabric_set_dnd(enabled)`, `netfabric_list_phones()`,
  `netfabric_request_status(target)`.

### Машины телекоммуникаций

- Каждый `/obj/machinery/telecomms` — узел с endpoints `get_status`, `set_enabled`,
  `set_frequency_filter`.
- Контроллеры (монитор/сервер телекомов, message monitor, ИИ) и другие машины
  отправляют запросы целевому узлу через `netfabric_control_machine()` или
  `netfabric_request_status()`, `netfabric_set_enabled()`,
  `netfabric_set_frequency_filter()`.
- `relay_information()`, `receive_information()` и доставка сигналов не подменяются:
  адаптер управляет только состоянием и конфигурацией машин.

### techweb и РнД

- `techweb_holder` является единой точкой подключения носителей techweb: его
  `RegisterWithParent()` создаёт узел и регистрирует `get_techweb` у любого
  объекта-носителя (сервер, консоль, производственная машина и т. д.).
- `/obj/machinery/rnd/server` дополнительно принимает `get_status`, `get_snapshot` и
  `get_console_state` для интерфейса консоли, а также мутирующий `research_node`.
- Консоль РнД запрашивает очки, прирост, доступные узлы и дизайны через
  `get_console_state` и показывает только кэш последнего сетевого ответа.
- Консоль РнД при исследовании выбирает сервер с той же `stored_research` и отправляет
  ему `research_node` с `node_id`. Сервер проверяет принадлежность консоли к своей
  сети, бюджет, доступность узла, списывает очки через `techweb.research_node_id()`,
  запускает `SSresearch.on_node_researched()`, глобальный сигнал и журналирование.
- Гонки и повторные нажатия ограничены идемпотентностью запроса.
- Остальные носители techweb получают сетевой доступ к своей сети через
  `get_techweb` без права изменять исследования.

### NTNet

- `/obj/machinery/ntnet_relay` — узел диагностики `get_status` и признак
  межсекторного канала.
- Сама передача пакетов NTNet, её firewall, DoS и ретрансляторы не переписываются.

## Расширение

1. Для объекта-отправителя и/или приёмника вызовите `netfabric_connect()` при
   инициализации (либо лениво перед первым запросом).
2. Переопределите `netfabric_setup(node)` на конкретном типе и зарегистрируйте
   операции через `node.add_endpoint(...)`. Не создавайте для домена общий
   глобальный прок-приёмник.
3. Реализуйте обработчик на объекте. Тяжёлую/спящую работу выносите отдельно,
   ограничивайте объёмы ответов и проверяйте `QDELETED()`.
4. Отправляйте запросы через `netfabric_send(target, endpoint, data, callback,
   timeout, ttl, idempotency_key)` или тонкий объектный метод-обёртку.
5. Для мутирующих операций ставьте `mutating = TRUE`; для тяжёлых чтений —
   `min_interval`.
6. Используйте `WEAKREF()` для внешних ссылок и очищайте подписки/узлы в `Destroy()`.
7. Добавьте файл в `tgstation.dme` в порядке DreamMaker.

## Инварианты

- Входные данные недоверенные: проверяются версия конверта, типы, длины,
  идентификаторы, права, состояние объектов и сети.
- Нет автоматического replay после `uncertain_outcome`, `host_restarted` или таймаута.
- Очереди, кэши и размеры ответов ограничены.
- При удалении объекта компонент снимает узел, принадлежащие ему сервис и связи.
- Глобальные прок-обработчики не используются для конкретных игровых объектов.
