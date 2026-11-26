# NETRUN — документация

Эта папка — точка входа. Канонические документы NETRUN лежат в репозитории `netDM-core` (C#-слой); этот файл объясняет, что из них относится к DM-стороне, и фиксирует локальные факты.

## Где что лежит

| Документ | Где | О чём |
|---|---|---|
| Аудит обоих репозиториев | `netDM-core/docs/netrun/t0-audit.md` | карта решения, модель потоков, очереди, IPC, инвентарь DM-устройств, baseline |
| Матрица миграции | `netDM-core/docs/netrun/migration-matrix.md` | reuse / adapt / replace / remove / defer по каждому механизму |
| Целевая архитектура | `netDM-core/docs/netrun/architecture.md` | слои, владение состоянием, конвейер действия, ресурсы, права |
| Решения | `netDM-core/docs/netrun/adr/` | ADR-0001…0009 |
| План и gates | `netDM-core/docs/netrun/roadmap.md` | этапы N0…N9 |
| Состояние реализации | `netDM-core/docs/netrun/status.md` | что сделано, что проверено, что осталось |
| Аудит и рефакторинг 26.11.2026 | `netDM-core/docs/netrun/review-2026-11-26.md` | найденные дефекты, что исправлено/вырезано/оставлено, фактическая проверка |

## Что в этом репозитории важно знать

1. Здесь живёт **DM-адаптер** и физический мир. Игровое состояние, питание, повреждения, mind и персонаж принадлежат DM; сетевые факты — NETDM; цифровое состояние — NETRUN.
2. `code/modules/netdm/netdm_bridge.dm` — **не буквальная копия** `netDM-core/dm/netdm_bridge.dm`, хотя исторически так называлась. MOLOT-версия содержит игровое подмножество плюс операции `netrun()` и `research()`/`network_life`; core-версия содержит тестовые `game_*`/`packet_*` для `tests/byond-world`. Совпадающий код обязан совпадать побайтово по смыслу; при правке общей части обновлять обе версии и проверять версию моста/хоста вместе (§18.1). Единого машинного контракта пока нет — это открытый пункт (см. review §4.6).
3. `code/modules/netdm/netdm_services.dm` содержит локальные расширения относительно ядра: `weak`-реестр эндпойнтов и приём событий без зарегистрированного обработчика. Это не единственное расхождение: bridge тоже расходится (см. п. 2).
4. Живой мир **проверяется**: мост `netdm_byond.dll` собирается MinGW-тулчейном (`netDM-core/native/byond`), герметичный профиль компилируется и запускает набор из 24 тестов в `dd.exe`. Прошлый измеренный результат — 23 из 24, единственное падение `door_station` (в герметичном мире нет кнопок blast-дверей). Docker на стенде не используется.
5. Окно NETRUN живёт в `tgui/packages/tgui/interfaces/NetrunView.tsx`: семь вкладок (Сеть, Трафик, Хосты, Программы, Ядро, Агенты, События). Карта NETRUN — это та же физическая карта netDM (`TopologyCanvas`) в реальных координатах, а не отдельная схема: `netrun_panel.network` приносит узлы/рёбра известных хостов, поверх рисуется слой NETRUN (кольца хостов, присутствие, реальные пакеты). Встроенная вкладка «Сеть» получает полный knowledge-вид окна сети. Слои («Движение», «Пакеты», «Только свежие») — часть состояния окна, поэтому возврат на вкладку не сбрасывает картинку (UI-002). Окно открывается с устройства его владельцу (`netrun_client.dm`, `ui_state` = руки); админ-консоль (`netrun_console`) остаётся отладочной.
6. Адаптер объявляет не только имя и класс устройства, но и его posture: `security`, `ids`, `maxPresences` (`netrun_adapter.dm`). Исследовательское оборудование объявляется закрытым хостом с IDS; всё остальное — обычный стандартный хост.
7. Адаптер привязан к сессии Host: `reset_session()` сбрасывает хосты/поколения и незавершённые объявления, у объявления есть дедлайн. После переподключения устройства объявляются заново.

## Команды

Все `scripts/*` и `tests/*` ниже лежат в **netDM-core**, не в этом репозитории.

```powershell
# C#: сборка и домен NETRUN
dotnet build src/NetDM.Host -c Release            # в netDM-core, 0 предупреждений
dotnet run --project tests/NetRun.Tests -c Release   # 574 утверждения, фактически прогоняется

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
