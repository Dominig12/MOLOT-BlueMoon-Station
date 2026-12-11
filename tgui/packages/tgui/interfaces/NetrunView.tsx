import { useEffect, useMemo, useState } from 'react';

import { useBackend } from '../backend';
import { Box, Button, Icon, NoticeBox, ProgressBar, Section, Stack, Table, TextArea } from '../components';
import { Window } from '../layouts';
import {
  ActionView,
  AgentView,
  availableTabs,
  BackupView,
  Data,
  DEFAULT_LAYERS,
  findHost,
  formatAge,
  formatCooldown,
  HostView,
  LifeView,
  MapLayers,
  NETRUN_DEFAULT_SOURCE,
  NetworkView,
  OperationView,
  PresenceView,
  PresetView,
  ProgramView,
  summarise,
  TabKey,
  TABS,
  trafficRows,
  trafficState,
  TrafficView,
} from './NetrunView/model';
import { MapCamera, NetrunNetworkMap } from './NetrunView/NetworkMap';
import { stationServiceLabels } from './station-device-labels.g';

type Act = (action: string, params?: Record<string, unknown>) => void;

const levelText: Record<string, string> = {
  unknown: 'неизвестно',
  anomaly: 'аномалия',
  observed: 'наблюдается',
  identified: 'опознан',
};

const statusText: Record<string, string> = {
  committed: 'выполнено',
  accepted: 'отправлено',
  cancelled: 'отменено',
  rejected: 'отклонено',
  duplicate: 'повтор',
  forbidden: 'нет прав',
  cooldown: 'перезарядка',
  unknown_outcome: 'исход неизвестен',
};

const Sidebar = ({ tab, tabs, onTab }: { tab: TabKey; tabs: readonly TabKey[]; onTab: (key: TabKey) => void }) => (
  <Stack vertical width="132px" fill>
    {TABS.filter(entry => tabs.includes(entry.key)).map(entry => (
      <Stack.Item key={entry.key}>
        <Button
          fluid
          selected={tab === entry.key}
          onClick={() => onTab(entry.key)}
          icon={entry.icon}
          content={entry.label}
        />
      </Stack.Item>
    ))}
  </Stack>
);

/**
 * The digital core of the operator: what it is, how damaged it is, which generation controls it, and the three
 * operations that matter — make a copy, move the core, restore it. Everything here is a request to the Host.
 */
const LifeTab = ({
  core,
  backups,
  presence,
  selected,
  onLife,
  onRestore,
}: {
  core?: LifeView;
  backups: BackupView[];
  onRestore: (backup: number) => void;
  presence?: PresenceView;
  selected: number | null;
  onLife: (action: string, target?: number) => void;
}) => {
  if (!core) {
    return (
      <Section>
        <NoticeBox info>
          У вас нет цифрового ядра. Выберите хост и создайте его: ядро живёт только там, где хватает вычислений
          и памяти.
        </NoticeBox>
        <Button
          mt={1}
          icon="plus"
          content="Создать ядро на выбранном хосте"
          disabled={!selected}
          onClick={() => onLife('create', selected ?? undefined)}
        />
      </Section>
    );
  }
  const integrity = Math.max(0, Math.min(100, core.integrity));
  return (
    <Section title="Цифровое ядро">
      <Table>
        <Table.Row>
          <Table.Cell color="label">Состояние</Table.Cell>
          <Table.Cell>{core.state}</Table.Cell>
        </Table.Row>
        <Table.Row>
          <Table.Cell color="label">Целостность</Table.Cell>
          <Table.Cell>
            <ProgressBar value={integrity} minValue={0} maxValue={100} ranges={{ bad: [0, 33], average: [33, 66], good: [66, 100] }} />
          </Table.Cell>
        </Table.Row>
        <Table.Row>
          <Table.Cell color="label">Поколение управления</Table.Cell>
          <Table.Cell>{core.control}</Table.Cell>
        </Table.Row>
        <Table.Row>
          <Table.Cell color="label">Хост</Table.Cell>
          <Table.Cell>{core.host}</Table.Cell>
        </Table.Row>
        <Table.Row>
          <Table.Cell color="label">Присутствие</Table.Cell>
          <Table.Cell>
            {!presence
              ? 'не активно'
              : presence.state === 'traveling'
                ? `в пути (${presence.hops})`
                : `на хосте ${presence.host}`}
          </Table.Cell>
        </Table.Row>
      </Table>
      {backups.length > 0 && (
        <Section title="Копии" mt={1}>
          <Table>
            <Table.Row header>
              <Table.Cell>#</Table.Cell>
              <Table.Cell>Целостность</Table.Cell>
              <Table.Cell>Поколение</Table.Cell>
              <Table.Cell />
            </Table.Row>
            {backups.map(backup => (
              <Table.Row key={backup.id}>
                <Table.Cell>{backup.id}</Table.Cell>
                <Table.Cell>{backup.integrity}</Table.Cell>
                <Table.Cell>{backup.control}</Table.Cell>
                <Table.Cell>
                  <Button
                    compact
                    icon="undo"
                    content="Восстановить"
                    onClick={() => onRestore(backup.id)}
                  />
                </Table.Cell>
              </Table.Row>
            ))}
          </Table>
        </Section>
      )}
      <Stack mt={1}>
        <Stack.Item>
          <Button
            icon="copy"
            content="Копия на выбранном хосте"
            disabled={!selected}
            onClick={() => onLife('backup', selected ?? undefined)}
          />
        </Stack.Item>
        <Stack.Item>
          <Button
            icon="share"
            content="Перенести ядро"
            disabled={!selected || core.migrating}
            onClick={() => onLife('migrate', selected ?? undefined)}
          />
        </Stack.Item>
      </Stack>
    </Section>
  );
};

/**
 * The observer's strains: a virus that copies itself over existing links, or ICE that just defends. Every row is
 * what the Host reports, and every button is a request it may refuse.
 */
const AgentsTab = ({
  agents,
  selected,
  onAgent,
}: {
  agents: AgentView[];
  selected: number | null;
  onAgent: (action: string, extra?: Record<string, unknown>) => void;
}) => (
  <Section
    title="Штаммы"
    buttons={
      <>
        <Button
          icon="bug"
          content="Вирус"
          disabled={!selected}
          onClick={() => onAgent('deploy', { target: selected, kind: 'virus' })}
        />
        <Button
          ml={1}
          icon="shield"
          content="ICE"
          disabled={!selected}
          onClick={() => onAgent('deploy', { target: selected, kind: 'ice' })}
        />
        <Button
          ml={1}
          icon="broom"
          content="Очистить хост"
          disabled={!selected}
          onClick={() => onAgent('purge', { target: selected })}
        />
      </>
    }
  >
    {agents.length === 0 ? (
      <NoticeBox info>
        Ваших штаммов в сети нет. Вирус копируется по существующим связям, пока хватает бюджета и хост платит;
        ICE только защищает хост и никуда не идёт.
      </NoticeBox>
    ) : (
      <Table>
        <Table.Row header>
          <Table.Cell>Штамм</Table.Cell>
          <Table.Cell>Вид</Table.Cell>
          <Table.Cell>Хост</Table.Cell>
          <Table.Cell>Поколение</Table.Cell>
          <Table.Cell>Целостность</Table.Cell>
          <Table.Cell>Копий</Table.Cell>
          <Table.Cell />
        </Table.Row>
        {agents.map(agent => (
          <Table.Row key={agent.id}>
            <Table.Cell>{agent.strain}</Table.Cell>
            <Table.Cell>{agent.kind === 'ice' ? 'ICE' : 'вирус'}</Table.Cell>
            <Table.Cell>{agent.host}</Table.Cell>
            <Table.Cell>{agent.generation}</Table.Cell>
            <Table.Cell>{agent.integrity}</Table.Cell>
            <Table.Cell>{agent.spreads}</Table.Cell>
            <Table.Cell>
              <Button compact icon="trash" content="Снять" onClick={() => onAgent('clean', { agent: agent.id })} />
            </Table.Cell>
          </Table.Row>
        ))}
      </Table>
    )}
  </Section>
);

const HostContext = ({
  host,
  presence,
  onExecute,
  onTravel,
  onAbort,
}: {
  host: HostView;
  presence?: PresenceView;
  onExecute: (action: string) => void;
  onTravel: () => void;
  onAbort: () => void;
}) => (
  <Section title="Выбранный хост" width="240px">
    <Box bold>{host.name || host.hostClass}</Box>
    <Box color="label" fontSize={11}>
      ID {host.host} · {host.endpointType || host.hostClass}
    </Box>
    <Table mt={1}>
      <Table.Row>
        <Table.Cell color="label">Знание</Table.Cell>
        <Table.Cell>{levelText[host.level] ?? host.level}</Table.Cell>
      </Table.Row>
      <Table.Row>
        <Table.Cell color="label">Данные</Table.Cell>
        <Table.Cell>{host.stale ? `устарели (${formatAge(host.ageMs)})` : `свежие (${formatAge(host.ageMs)})`}</Table.Cell>
      </Table.Row>
      <Table.Row>
        <Table.Cell color="label">Питание</Table.Cell>
        <Table.Cell>{host.available ? 'доступен' : 'недоступен'}</Table.Cell>
      </Table.Row>
      <Table.Row>
        <Table.Cell color="label">Буфер</Table.Cell>
        <Table.Cell>{host.bufferCu.toFixed(1)} CU</Table.Cell>
      </Table.Row>
      <Table.Row>
        <Table.Cell color="label">Эффекты</Table.Cell>
        <Table.Cell>{host.effects}</Table.Cell>
      </Table.Row>
    </Table>
    <Box mt={1} color="label" fontSize={11}>Сервисы на хосте</Box>
    <Stack mt={0.5} wrap>
      {(host.services ?? []).map(service => (
        <Stack.Item key={service}>
          <Box color="label" fontSize={11}>{stationServiceLabels[service] ?? service}</Box>
        </Stack.Item>
      ))}
      {!host.services?.length && <Box color="label" fontSize={11}>Не объявлены</Box>}
    </Stack>
    <Button
      mt={1}
      fluid
      icon="terminal"
      content="Осмотреть"
      onClick={() => onExecute('net.inspect')}
    />

    {presence?.state === 'traveling' ? (
      <Button mt={1} fluid icon="stop" color="bad" content="Прервать переход" onClick={onAbort} />
    ) : (
      <Button
        mt={1}
        fluid
        icon="walking"
        content={presence ? 'Идти сюда' : 'Войти'}
        disabled={Number(presence?.host) === Number(host.host) && presence?.state === 'idle'}
        onClick={onTravel}
      />
    )}
    <Box mt={1} color="label" fontSize={11}>
      {!presence
        ? 'Присутствие не активно'
        : presence.state === 'traveling'
          ? `В пути: ${presence.hops} переходов`
          : `Стою на хосте ${presence.host}`}
    </Box>
  </Section>
);

/** The host's own alert level (§9.3). Older projections do not send it, so it stays optional. */
const alertText: Record<string, string> = {
  Normal: 'обычно',
  Suspicious: 'насторожен',
  Alert: 'тревога',
  Hostile: 'враждебно',
  Lockdown: 'блокировка',
};

const alertColor = (alert?: string) => {
  if (!alert || alert === 'Normal') {
    return 'label';
  }
  if (alert === 'Lockdown' || alert === 'Hostile') {
    return 'bad';
  }
  return 'average';
};

const HostsTab = ({
  hosts,
  selected,
  onSelect,
}: {
  hosts: HostView[];
  selected: number | null;
  onSelect: (host: number) => void;
}) => (
  <Table>
    <Table.Row header>
      <Table.Cell>Хост</Table.Cell>
      <Table.Cell>Класс</Table.Cell>
      <Table.Cell>Знание</Table.Cell>
      <Table.Cell>Данные</Table.Cell>
      <Table.Cell>Буфер</Table.Cell>
      <Table.Cell>Тревога</Table.Cell>
    </Table.Row>
    {hosts.map(host => (
      <Table.Row key={host.host} className="candystripe">
        <Table.Cell>
          <Button fluid selected={selected === Number(host.host)} onClick={() => onSelect(Number(host.host))}>
            {host.name || `${host.hostClass} #${host.host}`}
          </Button>
        </Table.Cell>
        <Table.Cell>{host.endpointType || host.hostClass}</Table.Cell>
        <Table.Cell>{levelText[host.level] ?? host.level}</Table.Cell>
        <Table.Cell color={host.stale ? 'average' : 'good'}>{formatAge(host.ageMs)}</Table.Cell>
        <Table.Cell>{host.bufferCu.toFixed(1)} CU</Table.Cell>
        <Table.Cell color={alertColor(host.alert)}>
          {alertText[host.alert ?? 'Normal'] ?? host.alert}
        </Table.Cell>
      </Table.Row>
    ))}
    {hosts.length === 0 && (
      <Table.Row>
        <Table.Cell colSpan={6} color="label">
          Наблюдаемых хостов нет.
        </Table.Cell>
      </Table.Row>
    )}
  </Table>
);

const programStateText: Record<string, string> = {
  running: 'выполняется',
  waiting: 'ожидание',
  waitingforoperation: 'ждёт ответа',
  completed: 'завершена',
  faulted: 'остановлена',
  cancelled: 'отменена',
};

/**
 * The placeholder text of a fresh editor now lives in the window state (NETRUN_DEFAULT_SOURCE): the draft
 * must survive switching tabs, so it cannot belong to the editor's own mount (UI-002).
 */
const ProgramEditor = ({
  text,
  onChange,
  onRun,
}: {
  text: string;
  onChange: (text: string) => void;
  onRun: (text: string) => void;
}) => {
  return (
    <Section
      title="Редактор"
      buttons={
        <Button icon="play" content="Запустить" disabled={!text.trim()} onClick={() => onRun(text)} />
      }
    >
      <TextArea
        fluid
        height="120px"
        value={text}
        onInput={(_event, value) => onChange(value)}
        placeholder="program &quot;Probe&quot;"
      />
      <Box mt={1} color="label" fontSize={11}>
        Текст — это данные: права, стоимость и перезарядка проверяются на сервере при каждом действии.
      </Box>
    </Section>
  );
};

const PresetLibrary = ({ presets, onChoose }: { presets: PresetView[]; onChoose: (text: string) => void }) => {
  const [chosen, setChosen] = useState<string | null>(null);
  const current = presets.find(preset => preset.name === chosen) ?? null;
  return (
    <Section title="Библиотека программ">
      <Stack wrap>
        {presets.map(preset => (
          <Stack.Item key={preset.name}>
            <Button selected={chosen === preset.name} onClick={() => setChosen(preset.name)}>
              {preset.name}
            </Button>
          </Stack.Item>
        ))}
      </Stack>
      {current ? (
        <>
          <Box mt={1} style={{ whiteSpace: 'pre-wrap', fontFamily: 'monospace', fontSize: 11 }}>
            {current.text}
          </Box>
          <Button mt={1} icon="pen" content="Открыть в редакторе" onClick={() => onChoose(current.text)} />
        </>
      ) : (
        <Box mt={1} color="label" fontSize={11}>
          Выберите программу, чтобы увидеть её текст. Это данные: чужие права и старые адреса с ними не
          передаются.
        </Box>
      )}
    </Section>
  );
};

const ProgramsTab = ({
  actions,
  programs,
  presets,
  selected,
  text,
  onText,
  onExecute,
  onImport,
}: {
  actions: ActionView[];
  programs: ProgramView[];
  presets: PresetView[];
  selected: number | null;
  text: string;
  onText: (text: string) => void;
  onExecute: (action: string) => void;
  onImport: (text: string) => void;
}) => {
  return (
  <Stack vertical fill>
    <Stack.Item>
      <ProgramEditor text={text} onChange={onText} onRun={onImport} />
    </Stack.Item>
    <Stack.Item>
      <PresetLibrary presets={presets} onChoose={onText} />
    </Stack.Item>
    <Stack.Item>
      <Section title="Запущенные программы">
        <Table>
          <Table.Row header>
            <Table.Cell>ID</Table.Cell>
            <Table.Cell>Состояние</Table.Cell>
            <Table.Cell>Инструкций</Table.Cell>
            <Table.Cell>Причина</Table.Cell>
          </Table.Row>
          {programs.map(program => (
            <Table.Row key={program.process} className="candystripe">
              <Table.Cell>
                #{program.process} {program.definition}
              </Table.Cell>
              <Table.Cell>{programStateText[program.state] ?? program.state}</Table.Cell>
              <Table.Cell>{program.instructions}</Table.Cell>
              <Table.Cell color="label">{program.fault ?? '—'}</Table.Cell>
            </Table.Row>
          ))}
          {programs.length === 0 && (
            <Table.Row>
              <Table.Cell colSpan={4} color="label">
                Программ нет.
              </Table.Cell>
            </Table.Row>
          )}
        </Table>
      </Section>
    </Stack.Item>
    {actions.map(action => (
      <Stack.Item key={action.id}>
        <Section
          title={action.displayName}
          buttons={
            <Button
              icon="play"
              content="Выполнить"
              disabled={selected === null}
              tooltip={selected === null ? 'Сначала выберите хост' : undefined}
              onClick={() => onExecute(action.id)}
            />
          }
        >
          <Box color="label" fontSize={12}>
            {action.documentation}
          </Box>
          <Stack mt={1} wrap>
            <Stack.Item color="label" fontSize={11}>
              <Icon name="microchip" /> {action.computeCost} CU
            </Stack.Item>
            <Stack.Item color="label" fontSize={11}>
              <Icon name="memory" /> {action.memoryCost}
            </Stack.Item>
            <Stack.Item color="label" fontSize={11}>
              <Icon name="clock" /> {formatCooldown(action.cooldownMs)}
            </Stack.Item>
            <Stack.Item color="label" fontSize={11}>
              <Icon name="key" /> {action.capability}
            </Stack.Item>
            <Stack.Item color="label" fontSize={11}>
              {action.id}
            </Stack.Item>
          </Stack>
        </Section>
      </Stack.Item>
    ))}
  </Stack>
  );
};

/**
 * The traffic tab (UI-001): this observer's own requests, the hosts they went between and how long each one
 * took. It is the operation log, not a packet capture: the route belongs to the transport and this window
 * does not claim to know it (§15.2).
 */
const TrafficTab = ({ traffic }: { traffic: TrafficView[] }) => {
  const rows = trafficRows(traffic);
  return (
    <Table>
      <Table.Row header>
        <Table.Cell>Запрос</Table.Cell>
        <Table.Cell>Вид</Table.Cell>
        <Table.Cell>Откуда → куда</Table.Cell>
        <Table.Cell>Итог</Table.Cell>
        <Table.Cell>Время</Table.Cell>
        <Table.Cell>Причина</Table.Cell>
      </Table.Row>
      {rows.map(row => (
        <Table.Row key={row.operation} className="candystripe">
          <Table.Cell>#{row.operation}</Table.Cell>
          <Table.Cell>{row.kind}</Table.Cell>
          <Table.Cell>
            {row.from || '—'} → {row.to || '—'}
          </Table.Cell>
          <Table.Cell color={trafficState(row) === 'in_flight' ? 'average' : undefined}>
            {trafficState(row) === 'in_flight' ? 'в пути' : (statusText[row.status] ?? row.status)}
          </Table.Cell>
          <Table.Cell>{row.latency === null ? '—' : `${(row.latency / 1000).toFixed(1)} с`}</Table.Cell>
          <Table.Cell color="label">{row.reason ?? '—'}</Table.Cell>
        </Table.Row>
      ))}
      {rows.length === 0 && (
        <Table.Row>
          <Table.Cell colSpan={6} color="label">
            Запросов не было. Действия на карте или в других вкладках появятся здесь со своим маршрутом.
          </Table.Cell>
        </Table.Row>
      )}
    </Table>
  );
};

const EventsTab = ({ operations }: { operations: OperationView[] }) => (<Table>
    <Table.Row header>
      <Table.Cell>Операция</Table.Cell>
      <Table.Cell>Итог</Table.Cell>
      <Table.Cell>Категория</Table.Cell>
      <Table.Cell>Причина</Table.Cell>
    </Table.Row>
    {operations.map(operation => (
      <Table.Row key={operation.operation} className="candystripe">
        <Table.Cell>#{operation.operation}</Table.Cell>
        <Table.Cell>{statusText[operation.status] ?? operation.status}</Table.Cell>
        <Table.Cell>{operation.category}</Table.Cell>
        <Table.Cell color="label">{operation.reason ?? '—'}</Table.Cell>
      </Table.Row>
    ))}
    {operations.length === 0 && (
      <Table.Row>
        <Table.Cell colSpan={4} color="label">
          Операций ещё не было.
        </Table.Cell>
      </Table.Row>
    )}
                                                                        </Table>
);

/**
 * The NETRUN client. One window, a sidebar of tabs and one task per screen (UI-001). The map is the working
 * area; the selected host is a compact context panel; the footer carries only a few real numbers. Every
 * value comes from one filtered server projection, so the client cannot show what the observer may not know.
 */
export const NetrunContent = ({
  data,
  act,
  tab,
  onTab,
  selected,
  onSelect,
  layers,
  onLayers,
  network,
  draft,
  onDraft,
  camera,
  onCamera,
}: {
  data: Data;
  act: Act;
  tab: TabKey;
  onTab: (key: TabKey) => void;
  selected: number | null;
  onSelect: (host: number | null) => void;
  layers: MapLayers;
  onLayers: (layers: MapLayers) => void;
  network?: NetworkView;
  draft: string;
  onDraft: (text: string) => void;
  camera: MapCamera;
  onCamera: (camera: MapCamera) => void;
}) => {
  const panel = data.panel;
  const host = findHost(panel, selected);
  const hud = summarise(panel);
  const core = panel?.lives?.[0];
  const programs = panel?.programs?.length ?? 0;
  const tabs = useMemo(() => availableTabs(panel), [panel]);
  // Hiding a panel must not leave the rail on a panel that no longer exists in this projection.
  useEffect(() => {
    if (tabs.length && !tabs.includes(tab)) {
      onTab(tabs[0]);
    }
  }, [tabs, tab, onTab]);

  const execute = (action: string) => {
    if (selected === null) {
      return;
    }
    act('execute', { action, target: selected });
  };

  return (
    <Stack fill>
      <Stack.Item>
        <Sidebar tab={tab} tabs={tabs} onTab={onTab} />
      </Stack.Item>
      <Stack.Item grow>
        <Stack vertical fill>
          <Stack.Item>
            {data.error ? (
              <NoticeBox danger>{data.error}</NoticeBox>
            ) : (
              !panel && <NoticeBox info>Нет данных: окно не привязано к терминалу или устройству.</NoticeBox>
            )}
            {data.notice && <NoticeBox info>{data.notice}</NoticeBox>}
            {panel && (
              <Box color="label" fontSize={11} px={1}>
                Ядро: {core ? `${core.state} · целостность ${core.integrity}%` : 'нет данных'} ·
                программ: {programs}
                {panel.knowledge ? ` · хостов известно: ${panel.knowledge.known} из ${panel.knowledge.total}` : ''}
              </Box>
            )}
          </Stack.Item>
          <Stack.Item grow>
            <Section fill scrollable title={TABS.find(entry => entry.key === tab)?.label}>
              {panel && tab === 'network' && (
                <NetrunNetworkMap
                  panel={panel}
                  network={network ?? panel.network}
                  selected={selected}
                  layers={layers}
                  onLayers={onLayers}
                  onSelect={onSelect}
                  camera={camera}
                  onCamera={onCamera}
                />
              )}
              {panel && tab === 'hosts' && (
                <HostsTab hosts={panel.hosts} selected={selected} onSelect={onSelect} />
              )}
              {panel && tab === 'traffic' && <TrafficTab traffic={panel.traffic ?? []} />}
              {panel && tab === 'programs' && (
                <ProgramsTab
                  actions={panel.actions}
                  programs={panel.programs}
                  presets={panel.presets}
                  selected={selected}
                  text={draft}
                  onText={onDraft}
                  onExecute={execute}
                  onImport={text => act('import', { source: text, target: selected })}
                />
              )}
              {panel && tab === 'life' && (
        <LifeTab
          core={panel.lives?.[0]}
          backups={panel.backups ?? []}
          presence={panel.presence ?? undefined}
          selected={selected}
          onLife={(action, target) => act('life', { action, target })}
          onRestore={backup => act('life', { action: 'restore_backup', backup, target: selected })}
        />
      )}
      {panel && tab === 'agents' && (
        <AgentsTab
          agents={panel.agents ?? []}
          selected={selected}
          onAgent={(action, extra) => act('agents', { action, ...extra })}
        />
      )}
      {panel && tab === 'events' && <EventsTab operations={panel.operations} />}
            </Section>
          </Stack.Item>
          <Stack.Item>
            <Box color="label" fontSize={11} px={1}>
              Хостов: {hud.hosts} · устаревших: {hud.stale} · действий: {hud.actions} · операций:{' '}
              {hud.operations}
            </Box>
          </Stack.Item>
        </Stack>
      </Stack.Item>
      {host && (
        <Stack.Item>
          <HostContext
            host={host}
            presence={panel?.presence ?? undefined}
            onExecute={execute}
            onTravel={() => {
              act('travel', {
                mode: panel?.presence ? 'move' : 'enter',
                target: selected,
              });
            }}
            onAbort={() => act('travel', { mode: 'abort' })}

          />
        </Stack.Item>
      )}
    </Stack>
  );
};

export const NetrunView = () => {
  const { data, act } = useBackend<Data>();
  return (
    <Window title="NETRUN" width={940} height={620}>
      <Window.Content>
        <NetrunWindow data={data} act={act} />
      </Window.Content>
    </Window>
  );
};

/** Keeps the view state in one place so the window and the tests share the same behaviour. */
export const NetrunWindow = ({ data, act }: { data: Data; act: Act }) => {
  const [tab, setTab] = useState<TabKey>('network');
  const [selected, setSelected] = useState<number | null>(null);
  // The camera and the layers belong to the window, not to one rendering of the map: switching tabs and
  // coming back must leave the picture the operator had (UI-002).
  const [layers, setLayers] = useState<MapLayers>(DEFAULT_LAYERS);
  const [camera, setCamera] = useState<MapCamera>({ level: null, viewport: null });
  // The program draft belongs to the window too: a tab switch must not throw away what was typed.
  const [draft, setDraft] = useState(NETRUN_DEFAULT_SOURCE);
  return (
    <NetrunContent
      data={data}
      act={act}
      tab={tab}
      onTab={setTab}
      selected={selected}
      onSelect={setSelected}
      layers={layers}
      onLayers={setLayers}
      draft={draft}
      onDraft={setDraft}
      camera={camera}
      onCamera={setCamera}
    />
  );
};

export default NetrunView;
