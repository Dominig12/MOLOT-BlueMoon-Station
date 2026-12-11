# NETRUN — документация

Эта папка — точка входа. Канонические документы NETRUN лежат в репозитории `netDM-core` (C#-слой); этот файл объясняет, что из них относится к DM-стороне, и фиксирует локальные факты.

## Где что лежит

| Документ | Где | О чём |
|---|---|---|
| Аудит обоих репозиториев | `netDM-core/docs/netrun/t0-audit.md` | карта решения, модель потоков, очереди, IPC, инвентарь DM-устройств, baseline |
| Матрица миграции | `netDM-core/docs/netrun/migration-matrix.md` | reuse / adapt / replace / remove / defer по каждому механизму |
| Целевая архитектура | `netDM-core/docs/netrun/architecture.md` | слои, владение состоянием, конвейер действия, ресурсы, права |
| Решения | `netDM-core/docs/netrun/adr/` | ADR-0011 фиксирует целевые границы N3, владение эффектами DM и переход на IPC 1.2 |
| План и gates | `netDM-core/docs/netrun/roadmap.md` | этапы N0…N9 |
| Состояние реализации | `netDM-core/docs/agent/CURRENT_STATE.md` | точная пара checkout, проверки и статус N3 |
| Аудит и рефакторинг 26.11.2026 | `netDM-core/docs/netrun/review-2026-11-26.md` | найденные дефекты, что исправлено/вырезано/оставлено, фактическая проверка |
| Общие правила v3 | `netDM-core/docs/netrun/policy/` | канонический экземпляр; здесь — `docs/netrun/policy/` (синхронизированная копия: роли, риск, мультиагентность, тесты, документация, аудит наследия) |

## Что в этом репозитории важно знать

1. Здесь живёт **DM-адаптер** и физический мир. Игровое состояние, питание, повреждения, mind и персонаж принадлежат DM; сетевые факты — NETDM; цифровое состояние — NETRUN.
2. MOLOT и core используют общий контракт `netDM-core/contracts/ipc-1.2.json`. Проверка обеих сгенерированных копий запускается с `-GameRepository`.
3. `code/modules/netdm/netdm_services.dm` содержит локальные расширения относительно ядра: `weak`-реестр эндпойнтов и приём событий без зарегистрированного обработчика. Это не единственное расхождение: bridge тоже расходится (см. п. 2).
4. Живой стенд использует Win32 `netdm_byond.dll` и DreamDaemon. Последняя перепроверка ABI и большой топологии относится к core-world. Фокусные тесты игры и полный набор ведутся отдельно, условия NET-004/009 указаны в канонической очереди.
5. В текущем dirty N3 общий игроковый `NetdmSpace` встраивает `PlayerPanel`, а полный `NetrunView` доступен в диагностике. Цель NET-004 — вернуть игроковые возможности в общий workspace с одной картой, подтверждёнными правами и восстановлением после смены stream. IDE Shell сохраняется в `NetdmTerminal`.
6. Адаптер объявляет не только имя и класс устройства, но и его posture: `security`, `ids`, `maxPresences` (`netrun_adapter.dm`). Исследовательское оборудование объявляется закрытым хостом с IDS; всё остальное — обычный стандартный хост.
7. Адаптер привязан к сессии Host: `reset_session()` сбрасывает хосты/поколения и незавершённые объявления, у объявления есть дедлайн. После переподключения устройства объявляются заново.
8. Объект объявляет узел в `InitNetNode()`. Подтип вызывает `..()` и дополняет API родителя. Сервис, схема и таблица команд с `PROC_REF` объявляются одним вызовом `node.offer()`. Для отправки между компонентами используется `node.request_service()`. Методы приёма объявляются через `receive_results()` и `receive_events()`. Пример объявления АПЦ находится в `code/modules/power/apc.dm`.

## Оборудование и вход в сеть

Каноническая инструкция в соседнем checkout [netDM-core](../../../netDM-core/docs/netrun/equipment-access.md).
Там перечислены доступные устройства, установка приложения NtOS, каркас кибердека и команды диагностики фабрикатора и реле.

## Команды

Все `scripts/*` и `tests/*` ниже лежат в **netDM-core**, не в этом репозитории.

```powershell
# C#: сборка и домен NETRUN
dotnet build src/NetDM.Host -c Release            # в netDM-core, 0 предупреждений
dotnet run --project tests/NetRun.Tests -c Release   # результат и точный набор — в CURRENT_STATE

# Живой Host через IPC (без BYOND)
pwsh -NoProfile -File tests/host-ipc.ps1         # ожидается NETDM_IPC_PASS

# DM: компиляция герметичного мира
pwsh -File deploy/bluemoon/Export-Source.ps1 -Destination <dir>
pwsh -File scripts/build-bluemoon-unit-dmb.ps1 -GameRepository <этот репозиторий> -BuildDirectory <dir>

# DM: живой мир
pwsh -File scripts/test-bluemoon-unit.ps1 -BuildDirectory <dir> -BridgeDll <dll> -TestList scripts/bluemoon-netdm-tests.txt

# Окно: типы и тесты модели
cd tgui; node .yarn/releases/yarn-4.18.1.cjs tgui:tsc
cd tgui; node .yarn/releases/yarn-4.18.1.cjs jest packages/tgui/interfaces/NetrunView
```
