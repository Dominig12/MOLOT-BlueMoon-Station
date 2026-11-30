# Известные проблемы (MOLOT-BlueMoon-Station)

Локальные проблемы DM/TGUI/игровых интеграций. Полный реестр — `netDM-core/docs/agent/KNOWN_ISSUES.md`,
`AUDIT_REGISTRY.md`, отчёты `netDM-core/docs/agent/audit/`.

## Открытые

| ID | Приоритет | Проблема | Доказательство | Задача |
|---|---|---|---|---|
| M-01 | high | Срез N3 убрал полное окно NETRUN у игрока: встроенный NETRUN рендерит только `PlayerPanel`, полное окно `NetrunView` — только админ (`R_DEBUG`) | `tgui/packages/tgui/interfaces/NetdmSpace.tsx:1708-1716`; `code/modules/netdm/netrun_client.dm:638-647` | NET-004 (K-03) |
| M-02 | high | «Восстановить из резервной копии» не работает: `backup` не пробрасывается DM→Host | `tgui/.../NetrunView.tsx:730`; `code/modules/netdm/netrun_client.dm:265-297` | NET-004 (K-04) |
| M-03 | high | «Перенести ядро» не завершает миграцию (нет commit-шага) | `tgui/.../NetrunView.tsx:174-182`; домен требует commit | NET-004 (K-05) |
| M-04 | medium | NETRUN-проекция молча режется до 64 хостов; `knowledge.total` по обрезанной странице | `code/modules/netdm/netrun_client.dm:13,602-607` | NET-012 (K-06) |
| M-05 | medium | Карта NETRUN при входе подменяется разреженной без флагов устройств/радио; тревога/устаревание только цветом; pan/zoom и черновики панелей теряются при переключении вкладок | `NetdmSpace.tsx:1175-1184,1648-1668`; `NetdmTopology/scene.ts:806-816`; `NetrunView.tsx:696-706`; `NetdmSpaceDock.tsx:69-85` | NET-012 |
| M-06 | medium | Тесты TGUI закрепляют мёртвый код, restore/migrate-тесты зелёные при сломанном поведении | `model.test.ts:69-170`; `NetrunView.test.tsx:165-175` | NET-004/NET-012 |
| M-07 | medium | Нестабильность живого набора (флейки) | `status.md` ядра §30/§31; `test-byond-world` overflow/reconnect | NET-009 |
| M-08 | low | Скрытый авто-трафик `hack_keys` при активации присутствия; дубли словарей статусов; дублированный `ResizeObserver` | `NetdmSpace.tsx:1226-1230`; `PlayerPanel.tsx:4-33`; `NetdmSpace.tsx:28-35` | NET-012 |

## Закрыто

- K-01 (29.11.2026): окно писало «Действие выполнено» вместо исхода Host — исправлено, живой тест 5/5 PASS.
