# Адаптер netDM-core для BlueMoon

Модуль связывает DM-мир с нейтральным сетевым ядром `netDM-core` по единственному
контракту `contracts/ipc-2.0.json`. Host владеет нодами, топологией, сервисами,
маршрутизацией, транспортом, жизненным циклом запросов и Game Clock. BlueMoon владеет
игровыми объектами, правами, эффектами и обработчиками.

## Состав

- `code/__DEFINES/netdm_ipc_v2_version.g.dm` — сгенерированные константы протокола.
- `modular_bluemoon/code/modules/netdm/netdm_bridge.dm` — IPC v2 поверх нативного моста:
  handshake, конверт, sequence/epoch fences и ограниченный poll.
- `modular_bluemoon/code/modules/netdm/ssnetdm.dm` — обобщённый фасад запросов и callback.
- `modular_bluemoon/code/controllers/subsystem/netdm.dm` — подсистема `SSnetdm`: реестры
  нод/связей/сервисов, публикация снимка, Game Clock и диспетчер обработчиков.
- `modular_bluemoon/code/modules/netdm/netdm_adapter.dm` — локальные записи адаптера.
- `modular_bluemoon/code/modules/netdm/netdm_component.dm` — компонент узла для атомов.

## Подключение

1. Положите `netdm_byond.dll` (Windows) или `netdm_byond.so` (Linux) рядом с `.dmb`.
2. Запустите локальный процесс `NetDM.Host`.
3. Запустите сервер. `SSnetdm` сам включит мост, если нативная библиотека найдена.

Переменные окружения:

- `NETDM_SERVER_ID` — имя сервера в handshake (по умолчанию `bluemoon`, до 64 символов).
- `NETDM_ROUND_EPOCH` — положительное числовое поколение раунда.
- `NETDM_DISABLE=1` — не запускать мост автоматически. Вручную:
  `SSnetdm.enable_bridge()` / `SSnetdm.disable_bridge()`.

## Узлы и топология

Узел создаётся компонентом на подвижном атоме или напрямую через API подсистемы:

```dm
var/datum/component/netdm_node/component = machine.netdm_connect(TRUE, "power")
var/datum/netdm_node_record/first = component?.node
var/datum/netdm_node_record/second = SSnetdm.create_node(TRUE, "relay", null, WEAKREF(relay))

SSnetdm.connect_pair(first, second, 1, 1, 64, 4096)
```

Компонент передаёт положение родителя через интерфейс `id=1` и обновляет узел при
`COMSIG_MOVABLE_MOVED`. Методы `set_interface_enabled()`, `set_medium()`,
`set_attachment()` и `set_auto_position()` меняют описание интерфейса.
`movable.netdm_disconnect()` удаляет компонент и снимает узел вместе с его связями и сервисами.

`connect_nodes()` создаёт одно направленное звено; `connect_pair()` — пару встречных
звеньев. Изменение существующего звена увеличивает его поколение.

## Сервисы и обработчики

Сервис принадлежит узлу-владельцу. Обработчик получает контекст события
`handler.invoke` (`requestId`, `correlationId`, `nodeId`, `nodeGeneration`, `serviceId`,
`service`, `serviceVersion`, `endpoint`, `body`) и, для запросов этого DM-процесса,
`sourceNode`, `sourceNodeId`, `sourceGeneration`.

```dm
/datum/mypanel/proc/register_network_service(datum/netdm_node_record/node)
	return SSnetdm.register_service(
		node,
		"mypanel",
		"1.0",
		list("get_status"),
		list("get_status" = CALLBACK(src, PROC_REF(on_get_status))))

/datum/mypanel/proc/on_get_status(list/context)
	return list("applied" = TRUE, "payload" = list("status" = "ok"))
```

Результат обработчика:

- список без ключей `applied`/`reason`/`payload` считается полезной нагрузкой и
  подтверждается как `applied = TRUE`;
- список с ключами `applied`, `reason`, `payload` задаёт явный конверт ответа;
- `TRUE`/`NULL` — применено без нагрузки, `FALSE` — отказ `rejected`;
- строка — отказ с указанной причиной (до 256 символов).

Обработчики и callback завершения выполняются только в обычном контексте DM из `fire()`
подсистемы. Обработчик не должен блокировать тик; тяжёлую работу выносите через
`INVOKE_ASYNC`/таймеры. Права и последствия проверяет игровой код.

## Запросы

```dm
var/correlation = SSnetdm.send_service_request(
	source_node,
	target_service,
	"get_status",
	list("panel" = REF(src)),
	CALLBACK(src, PROC_REF(on_network_result)),
	600,
	64)
```

Непустой correlation означает только локальную постановку в нативную очередь. Host ACK,
доставка обработчику и terminal completion — разные стадии. `timeout_ticks` и `ttl`
измеряются в тиках Game Clock (1 тик = децисекунда `world.time`).

Callback получает событие `request.completed`:
`state`, `outcome`, `failure`, `reason`, `body`, `requestId`, `correlationId`.
Дубликаты терминальных событий и поздние события обрабатываются ограниченным кэшем
`ssnetdm`. Неизвестный исход не повторяется автоматически; создавайте новый запрос только
после решения игровой логики.

Дополнительно:

- `SSnetdm.cancel_request(correlation, reason)` — запросить отмену; при уже доставленном
  обработчике Host может вернуть `effect_presented`;
- `SSnetdm.reconcile()` — поставить запрос сверки Host и вернуть ID локально
  поставленной команды;
- `SSnetdm.resynchronize(reason)` — вручную переиздать полный снимок;
- `SSnetdm.status()` — сводка состояния адаптера для диагностики.

## Восстановление и пределы

- При каждом новом handshake адаптер собирает снимок всех нод, связей и сервисов и
  отправляет его по частям (не более 64 элементов за тик), затем ждёт ACK `snapshot.commit`.
- Во время подготовки снимка изменяется только желаемое состояние DM; после commit оно
  публикуется повторно, если успело измениться.
- Локальные мутации передаются ограниченными batch-пакетами (до 64 команд). При переполнении
  очередей адаптер переходит к новому снимку вместо неограниченного growth.
- Новый `HostEpoch` или `sessionId` сбрасывает кэши обработчиков/запросов и классифицирует
  незавершённые запросы как `host_restarted`/`uncertain_outcome`.
- Лимиты соответствуют IPC v2: 65536 нод, 262144 связей, 65536 сервисов, 64 endpoint на
  сервис и 64 сервиса на владельца.
