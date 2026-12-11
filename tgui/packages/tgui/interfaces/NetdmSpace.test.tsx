import { act, fireEvent, render, screen, within } from '@testing-library/react';
import { combineReducers, createStore, setGlobalStore } from 'common/redux';

import { backendReducer, backendUpdate } from '../backend';
import { debugReducer } from '../debug';
import { NetdmSpace } from './NetdmSpace';

// Keep the real screen logic, but avoid constructing a GPU renderer in jsdom.
jest.mock('./NetdmTopology', () => ({
  TopologyCanvas: ({ onSelect, focusRequest, focusTarget, signal, filters, netrun, view }: {
    onSelect: (id: string) => void;
    focusRequest: number;
    focusTarget: string | null;
    signal?: { node: string; outcome: string };
    filters?: { radio: boolean; devices: boolean };
    netrun?: { hosts?: { host: number; name: string; hostClass: string }[] };
    view: { nodes: Map<string, unknown> };
  }) => (
    <>
      <button type="button" onClick={() => onSelect('2')}>Выбрать удалённый узел</button>
      <span data-testid="camera-target">{focusRequest ? focusTarget : 'none'}</span>
      <span data-testid="delivery-signal">{signal ? `${signal.node}:${signal.outcome}` : 'none'}</span>
      <span data-testid="map-filters">{filters ? `${filters.radio}:${filters.devices}` : 'none'}</span>
      <span data-testid="map-nodes">{[...view.nodes.keys()].join(',')}</span>
      {(netrun?.hosts ?? []).map(host => (
        <span key={host.host}>{host.name || host.hostClass}</span>
      ))}
    </>
  ),
}));

const terminalAccess = {
  mode: 'terminal',
  terminal: true,
  presence: true,
  netrun: false,
  immerse: false,
  surface: false,
  leaveRole: false,
} as const;

const netrunAccess = { ...terminalAccess, netrun: true };

const base = {
  title: 'Сетевое присутствие',
  access: terminalAccess,
  z: 1,
  levels: [1],
  nodes: [['1', 10, 10, 16], ['2', 11, 10, 8]],
  edges: [['1', '2']],
  down: [],
  services: [
    { node: '1', type: 'network.shell', instance: 'shell.home', stale: false },
    { node: '2', type: 'network.shell', instance: 'shell.remote', stale: false },
  ],
  hostNode: '1',
  presence: {
    presence: 10, host: 'shell.home', generation: 1, state: 'active', status: 'active',
  },
  otherPresences: {},
  log: [],
  actionEntries: [],
  revision: 1,
  alarmPending: false,
  alarmWatch: null,
  machineCommand: null,
  routePreview: null,
  immersionReason: '',
  persona: null,
  life: { bots: [], activity: [], operators: [] },
  hack: null,
  chat: null,
};

const setup = (initial: Record<string, unknown> = {}) => {
  const topic = jest.fn();
  (global as any).Byond = { winset: () => {}, winget: () => Promise.resolve(null), topic };
  const store = createStore(combineReducers({ backend: backendReducer, debug: debugReducer }));
  setGlobalStore(store);
  const push = (changes: Record<string, unknown>) => store.dispatch(backendUpdate({
    config: { interface: 'NetdmSpace' },
    data: { ...base, ...initial, ...changes },
  }));
  push(initial);
  const ui = render(<NetdmSpace />);
  return {
    push: (changes: Record<string, unknown>) => {
      push(changes);
      ui.rerender(<NetdmSpace />);
    },
    // HackPanel refreshes keys on mount; it is not caused by map or service selection.
    actions: () => topic.mock.calls.map(([message]) => ({
      type: message.type, payload: message.payload ? JSON.parse(message.payload) : {},
    })).filter(item => item.type !== 'act/hack_keys'),
    ...ui,
  };
};

const deviceTerminal = {
  title: 'АПЦ',
  entries: [],
  connectionReady: true,
  events: [],
  watches: ['oxygen'],
  limit: 1024,
  scriptLimit: 4096,
  disk: null,
  diskNotice: null,
  loadedScript: null,
  programsEnabled: true,
  kept: [],
};

const openPanel = (name: string) => fireEvent.click(
  within(screen.getByRole('tablist', { name: 'Панели сети' })).getByRole('tab', { name }),
);

test('an observer without a presence renders: the life payload is an empty list, not an object', () => {
  // DM sends `"life" = list()` when nobody is dived in, and BYOND serialises that as `[]`. A `??` default does
  // not fire for an array, so this payload used to crash the window with "not iterable" on the first render.
  const { actions } = setup({
    presence: null,
    life: [] as unknown as typeof base.life,
  });
  expect(screen.getByRole('tablist', { name: 'Панели сети' })).toBeTruthy();
  expect(actions()).toEqual([]);
});

test('partially filled life payload does not break the dock', () => {
  const { actions } = setup({
    life: { activity: [{ seq: 1, node: '1', kind: 'presence', name: 'Бот', text: 'Прибыл' }] } as unknown as typeof base.life,
  });
  expect(screen.getByText(/Бот: Прибыл/)).toBeTruthy();
  expect(actions()).toEqual([]);
});

test('terminal and editor keep their drafts while visiting the selected node and other panels', () => {
  const { actions } = setup({ terminal: deviceTerminal });
  fireEvent.click(screen.getByText('Выбрать удалённый узел'));
  openPanel('Терминал');
  const terminal = screen.getByRole('textbox', { name: 'Командная строка' });
  fireEvent.change(terminal, { target: { value: 'services' } });
  fireEvent.click(screen.getByText('Редактор'));
  const script = screen.getByPlaceholderText(/^observe atmos.sensor/) as HTMLTextAreaElement;
  fireEvent.change(script, { target: { value: '$state = self' } });
  openPanel('Карта');
  expect(screen.getByRole('heading', { name: 'Узел 2' })).toBeTruthy();
  openPanel('События');
  expect(screen.getByText('Доставленные события')).toBeTruthy();
  expect(screen.getByText('oxygen')).toBeTruthy();
  openPanel('Терминал');
  expect(screen.getByPlaceholderText(/^observe atmos.sensor/)).toBe(script);
  expect(script.value).toBe('$state = self');
  fireEvent.click(within(screen.getByRole('tabpanel')).getByRole('button', { name: 'Терминал' }));
  const restored = screen.getByRole('textbox', { name: 'Командная строка' }) as HTMLInputElement;
  expect(restored.value).toBe('services');
  expect(actions()).toEqual([]);
  fireEvent.keyDown(restored, { key: 'Enter' });
  expect(actions()).toEqual([{
    type: 'act/terminal', payload: { command: 'run', params: { line: 'services' } },
  }]);
});

test('node diagnostics prepares the selected service request without replacing the device draft', () => {
  const { actions } = setup({
    terminal: deviceTerminal,
    services: [...base.services, { node: '2', type: 'research.server', instance: 'research.remote', stale: false }],
  });
  openPanel('Терминал');
  fireEvent.change(screen.getByRole('textbox', { name: 'Командная строка' }), {
    target: { value: 'self' },
  });
  openPanel('Карта');
  fireEvent.click(screen.getByText('Выбрать удалённый узел'));
  fireEvent.change(screen.getByLabelText('Сервис'), { target: { value: 'shell.remote' } });
  fireEvent.click(screen.getByText('Диагностика'));
  fireEvent.click(screen.getByText('Подготовить запрос API'));
  const presence = screen.getByRole('textbox', { name: 'Командная строка сети' }) as HTMLInputElement;
  expect(presence.value).toBe('api network.shell');
  expect(actions()).toEqual([]);
  fireEvent.keyDown(presence, { key: 'Enter' });
  expect(actions()).toEqual([{ type: 'act/act', payload: { line: 'api network.shell' } }]);
  fireEvent.change(screen.getByLabelText('Откуда выполнять'), { target: { value: 'device' } });
  const terminal = screen.getByRole('textbox', { name: 'Командная строка' }) as HTMLInputElement;
  expect(terminal.value).toBe('self');
  openPanel('Карта');
  expect((screen.getByLabelText('Сервис') as HTMLSelectElement).value).toBe('shell.remote');
});

test('selected map node offers an explicit Host route preview; Enter never skips preview', () => {
  const { push, actions } = setup();
  fireEvent.click(screen.getByText('Выбрать удалённый узел'));
  expect(screen.getByText(/Проверить переход/)).toBeTruthy();
  fireEvent.keyDown(document.body, { key: 'Enter' });
  expect(actions().filter(item => item.type === 'act/move')).toEqual([]);
  fireEvent.keyDown(document.body, { key: 'g' });
  expect(screen.getByRole('tab', { name: 'Маршруты' }).getAttribute('aria-selected')).toBe('true');
  expect(actions().filter(item => item.type === 'act/preview_move')).toEqual([{
    type: 'act/preview_move', payload: { to: 'shell.remote' },
  }]);
  expect(actions().filter(item => item.type === 'act/move')).toEqual([]);
  push({
    routePreview: {
      target: 'shell.remote', status: 'ready', seconds: 2, hops: 1,
      radioHops: 0, nodes: ['1', '2'], radioLegs: [], limited: false,
    },
  });
  fireEvent.keyDown(screen.getByLabelText('Настройки карты'), { key: 'Enter' });
  expect(actions().filter(item => item.type === 'act/move')).toEqual([]);
  fireEvent.keyDown(document.body, { key: 'Enter' });
  expect(actions().filter(item => item.type === 'act/move')).toEqual([{
    type: 'act/move', payload: { to: 'shell.remote' },
  }]);
});

test('wrong target, inactive presence and chat do not enable movement hotkeys', () => {
  const { push, actions } = setup();
  fireEvent.click(screen.getByText('Выбрать удалённый узел'));
  push({
    routePreview: {
      target: 'shell.another', status: 'ready', seconds: 2, hops: 1,
      radioHops: 0, nodes: ['1', '2'], radioLegs: [],
    },
  });
  fireEvent.keyDown(document.body, { key: 'Enter' });
  expect(actions().filter(item => item.type === 'act/move')).toEqual([]);
  push({
    presence: { presence: 10, host: 'shell.home', generation: 1, state: 'suspended' },
    routePreview: null,
  });
  fireEvent.keyDown(document.body, { key: 'g' });
  expect(actions().filter(item => item.type === 'act/preview_move')).toEqual([]);
});

test('keyboard inspects known neighbors without sending travel or route requests', () => {
  const { actions } = setup({
    nodes: [['1', 10, 10, 16], ['2', 11, 10, 8], ['3', 10, 11, 40]],
    edges: [['1', '2']],
    down: [['1', '3']],
  });
  fireEvent.keyDown(document.body, { key: 'ArrowRight' });
  expect(screen.getByTestId('camera-target').textContent).toBe('2');
  fireEvent.keyDown(document.body, { key: 'ArrowRight' });
  expect(screen.getByTestId('camera-target').textContent).toBe('3');
  expect(actions()).toEqual([]);
  fireEvent.keyDown(document.body, { key: 'f' });
  expect(screen.getByTestId('camera-target').textContent).toBe('1');
  expect(actions()).toEqual([]);
});

test('an inactive operator may inspect an offline neighbor without a shell command', () => {
  const { actions } = setup({
    nodes: [['1', 10, 10, 16], ['2', 11, 10, 40]],
    edges: [],
    down: [['1', '2']],
    presence: { presence: 10, host: 'shell.home', generation: 1, state: 'suspended' },
  });
  fireEvent.click(screen.getByRole('tab', { name: 'Маршруты' }));
  fireEvent.click(screen.getByText(/Осмотреть узел 2/));
  expect(screen.getByTestId('camera-target').textContent).toBe('2');
  expect(actions()).toEqual([]);
});

test('switching service is local and opening its schema is an explicit Host request', () => {
  const { actions } = setup({
    services: [
      { node: '1', type: 'network.shell', instance: 'shell.home', stale: false },
      { node: '1', type: 'machine.control', instance: 'machine.switch', stale: false },
    ],
  });
  const service = screen.getByRole('combobox', { name: 'Сервис' });
  fireEvent.change(service, { target: { value: 'shell.home' } });
  fireEvent.change(service, { target: { value: 'machine.switch' } });
  expect(actions()).toEqual([]);
  fireEvent.click(screen.getByText('Доступные действия'));
  expect(actions()).toEqual([{ type: 'act/act', payload: { line: 'api machine.control' } }]);
});

test('equipment actions do not require a Shell presence at a physical terminal', () => {
  const { actions } = setup({
    presence: null,
    hostNode: null,
    terminal: deviceTerminal,
    services: [{ node: '2', type: 'machine.control', instance: 'machine.switch', stale: false }],
  });
  fireEvent.click(screen.getByText('Выбрать удалённый узел'));
  fireEvent.click(screen.getByText('Доступные действия'));
  expect(actions()).toEqual([{ type: 'act/service_command', payload: { line: 'api machine.control' } }]);
});

test('the vertical tab rail switches and focuses panels without sending commands', () => {
  const { actions } = setup();
  const node = screen.getByRole('tab', { name: 'Карта' });
  // NETRUN is hidden without a panel, so the next available panel after the map is the route one.
  const next = screen.getByRole('tab', { name: 'Маршруты' });
  node.focus();
  fireEvent.keyDown(node, { key: 'ArrowDown' });
  expect(document.activeElement).toBe(next);
  expect(screen.getByRole('tabpanel', { name: 'Маршруты' }).id).toBe(next.getAttribute('aria-controls'));
  expect(screen.queryByRole('tabpanel', { name: 'Карта' })).toBeNull();
  expect(actions()).toEqual([]);
});

test('panels the payload cannot use are hidden instead of showing empty sections', () => {
  setup({ presence: null });
  const rail = within(screen.getByRole('tablist', { name: 'Панели сети' }));
  expect(rail.getAllByRole('tab').map(tab => tab.getAttribute('aria-label'))).toEqual(['Карта']);
  for (const name of ['NETRUN', 'Маршруты', 'События', 'Оператор', 'Чат', 'Терминал']) {
    expect(rail.queryByRole('tab', { name })).toBeNull();
  }
  expect(screen.queryByText(/Войдите в сеть, чтобы прокладывать маршруты/)).toBeNull();
});

test('an eligible terminal offers NETRUN alongside its console and preserves the draft', () => {
  const { actions, push } = setup({ presence: null, terminal: deviceTerminal });
  expect(screen.queryByRole('tab', { name: 'NETRUN' })).toBeNull();
  openPanel('Терминал');
  const consoleInput = screen.getByRole('textbox', { name: 'Командная строка' }) as HTMLInputElement;
  fireEvent.change(consoleInput, { target: { value: 'services' } });
  push({
    access: netrunAccess,
    netrun: { panel: null, error: null, notice: null },
  });
  expect(screen.getByRole('tab', { name: 'Терминал' }).getAttribute('aria-selected')).toBe('true');
  expect(screen.getByRole('tab', { name: 'Карта' })).toBeTruthy();
  expect(screen.queryByRole('button', { name: 'Войти в NETRUN' })).toBeNull();
  openPanel('NETRUN');
  expect(screen.getByRole('tab', { name: 'NETRUN' }).getAttribute('aria-selected')).toBe('true');
  expect(screen.getByRole('button', { name: 'Войти в NETRUN' }).getAttribute('aria-disabled')).toBe('true');
  openPanel('Терминал');
  expect(screen.getByRole('textbox', { name: 'Командная строка' })).toBe(consoleInput);
  expect(consoleInput.value).toBe('services');
  expect(actions()).toEqual([]);
});

test('starting ordinary presence closes NETRUN and exposes chat without replacing the canvas', () => {
  const { actions, push } = setup({
    access: netrunAccess, presence: null, terminal: deviceTerminal,
    netrun: { panel: null, error: null, notice: null },
  });
  const canvas = screen.getByTestId('camera-target');
  openPanel('NETRUN');
  push({
    access: terminalAccess,
    presence: base.presence,
    chat: {
      node: '1', visit: 'v1', received: 1,
      messages: [{ id: 'm1', text: 'Привет', sender: 'Оператор', own: 0 }],
    },
  });
  expect(screen.queryByRole('tab', { name: 'NETRUN' })).toBeNull();
  expect(screen.getByRole('tab', { name: 'Карта' }).getAttribute('aria-selected')).toBe('true');
  expect(screen.getByRole('tab', { name: /^Чат/ })).toBeTruthy();
  expect(screen.getByTestId('camera-target')).toBe(canvas);
  expect(actions()).toEqual([]);
});

test('stale knowledge is labelled stale, not unpowered, and never offers a route', () => {
  const { push } = setup();
  fireEvent.click(screen.getByText('Выбрать удалённый узел'));
  push({ stale: ['2'] });
  expect(screen.getByText('Устарело: сведения не подтверждены')).toBeTruthy();
  expect(screen.queryByText('Нет питания или неисправен')).toBeNull();
  expect(screen.queryByText(/Проверить переход/)).toBeNull();
});

test('the radio switch reaches the existing map without restarting it', () => {
  const { actions } = setup();
  expect(screen.getByTestId('map-filters').textContent).toBe('true:true');
  fireEvent.click(screen.getByLabelText('Настройки карты'));
  fireEvent.click(screen.getByRole('button', { name: /Радиоустройства/ }));
  expect(screen.getByTestId('map-filters').textContent).toBe('false:true');
  fireEvent.click(screen.getByRole('button', { name: /Устройства/ }));
  expect(screen.getByTestId('map-filters').textContent).toBe('false:false');
  expect(actions()).toEqual([]);
});

test('NETRUN enters and scans without a target, then acts on a host selected on the same map', () => {
  const netrun = {
    entryHost: '6',
    ready: 1,
    panel: {
      now: '1000', ticks: '1', principal: '1',
      network: {
        levels: [1], nodes: [{ id: '1', x: 10, y: 10, z: 1 }, { id: '2', x: 11, y: 10, z: 1 }], edges: [{ a: '1', b: '2' }],
      },
      hosts: [
        { host: '6', node: '1', name: 'Терминал входа', available: true, services: ['network.shell'] },
        { host: '5', node: '2', name: 'Терминал сектора', available: true, services: ['network.shell'] },
        { host: '7', node: '2', name: 'Шлюз сектора', available: true, services: ['machine.door'] },
      ],
      operations: [], presence: null,
    },
    error: null,
    notice: null,
  };
  const { actions, push } = setup({
    access: netrunAccess, netrun, presence: null, nodes: [['3', 12, 10, 16]], terminal: deviceTerminal,
  });
  const camera = screen.getByTestId('camera-target');
  const mapNodes = () => screen.getByTestId('map-nodes').textContent?.split(',').sort();
  expect(screen.getByRole('tab', { name: 'Карта' }).getAttribute('aria-selected')).toBe('true');
  expect(mapNodes()).toEqual(['3']);
  openPanel('NETRUN');
  expect(mapNodes()).toEqual(['1', '2']);
  expect(screen.getByTestId('camera-target')).toBe(camera);
  push({ netrun: { ...netrun, ready: 0 } });
  expect(screen.getByRole('button', { name: 'Войти в NETRUN' }).getAttribute('aria-disabled')).toBe('true');
  push({ netrun });
  fireEvent.click(screen.getByRole('button', { name: 'Войти в NETRUN' }));
  expect(actions()).toEqual([{ type: 'act/netrun_travel', payload: { mode: 'enter' } }]);

  const presence = { identity: '9', host: '6', state: 'idle', destination: '0', hops: 0 };
  push({ netrun: { ...netrun, panel: { ...netrun.panel, presence } } });
  fireEvent.click(screen.getByRole('button', { name: 'Сканировать окрестность' }));
  fireEvent.click(screen.getByText('Выбрать удалённый узел'));
  expect(screen.queryByRole('button', { name: 'Открыть шлюз' })).toBeNull();
  fireEvent.change(screen.getByRole('combobox', { name: 'Хост на узле' }), { target: { value: '7' } });
  fireEvent.click(screen.getByRole('button', { name: 'Перейти к хосту' }));
  fireEvent.click(screen.getByRole('button', { name: 'Открыть шлюз' }));
  fireEvent.click(screen.getByText('Пресеты', { selector: 'summary' }));
  fireEvent.click(screen.getByRole('button', { name: 'Пресет «Закрыть шлюз»' }));
  expect(actions().slice(1)).toEqual([
    { type: 'act/netrun_scan', payload: {} },
    { type: 'act/netrun_travel', payload: { mode: 'move', target: 7 } },
    { type: 'act/netrun_execute', payload: { action: 'device.door.open', target: 7 } },
    { type: 'act/netrun_preset', payload: { action: 'close', target: 7 } },
  ]);

  push({ netrun: { ...netrun, panel: { ...netrun.panel, presence } } });
  expect(screen.getByTestId('camera-target')).toBe(camera);
  expect((screen.getByRole('combobox', { name: 'Хост на узле' }) as HTMLSelectElement).value).toBe('7');
  openPanel('Терминал');
  expect(screen.getByTestId('camera-target')).toBe(camera);
  openPanel('NETRUN');
  expect((screen.getByRole('combobox', { name: 'Хост на узле' }) as HTMLSelectElement).value).toBe('7');

  fireEvent.click(screen.getByLabelText('Настройки карты'));
  fireEvent.click(screen.getByRole('button', { name: 'Я здесь' }));
  expect(camera.textContent).toBe('1');
  expect(mapNodes()).toEqual(['1', '2']);

  push({ netrun: { ...netrun, panel: { ...netrun.panel, presence, operations: [{ status: 'accepted' }] } } });
  expect(screen.getByText('Команда принята, ждём ответа устройства')).toBeTruthy();
  expect(screen.queryByText('Действие подтверждено')).toBeNull();

  push({ netrun: { ...netrun, panel: {
    ...netrun.panel, presence: { ...presence, state: 'traveling' },
    operations: [{ status: 'committed', result: '{"state":"closed","changed":true}' }],
  } } });
  expect(screen.getByText('Действие подтверждено')).toBeTruthy();
  expect(screen.getByText('Шлюз закрыт')).toBeTruthy();
  fireEvent.click(screen.getByRole('button', { name: 'Прервать переход' }));
  expect(actions().at(-1)).toEqual({ type: 'act/netrun_travel', payload: { mode: 'abort' } });
});

test('a directly immersed operator can return to the body from the shared workspace', () => {
  const { actions } = setup({
    access: { ...terminalAccess, mode: 'immersed', terminal: false, surface: true },
  });
  expect(screen.getByRole('tab', { name: 'Карта' })).toBeTruthy();
  expect(screen.getByRole('tab', { name: 'Маршруты' })).toBeTruthy();
  expect(screen.queryByRole('tab', { name: 'NETRUN' })).toBeNull();
  expect(screen.queryByText('Покинуть роль')).toBeNull();
  fireEvent.click(screen.getByRole('button', { name: 'Выйти из погружения' }));
  expect(actions()).toEqual([{ type: 'act/surface', payload: {} }]);
});

test('a bodyless controller has a presence console and can explicitly leave the role', () => {
  const { actions } = setup({
    access: { ...terminalAccess, mode: 'entity', terminal: false, leaveRole: true },
  });
  expect(screen.queryByRole('tab', { name: 'NETRUN' })).toBeNull();
  expect(screen.queryByRole('button', { name: 'Выйти из погружения' })).toBeNull();
  openPanel('Терминал');
  expect(screen.getByRole('textbox', { name: 'Командная строка сети' })).toBeTruthy();
  expect(screen.queryByLabelText('Откуда выполнять')).toBeNull();
  fireEvent.click(screen.getByText('Покинуть роль'));
  expect(actions()).toEqual([]);
  fireEvent.click(screen.getByText('Вернуться к призраку?'));
  expect(actions()).toEqual([{ type: 'act/leave_role', payload: {} }]);
});

test('toolbar selects scan radius and level independently of camera actions', () => {
  const { actions } = setup({ levels: [1, 2] });
  fireEvent.click(screen.getByLabelText('Настройки карты'));
  fireEvent.change(screen.getByRole('combobox', { name: 'Радиус сканирования' }), { target: { value: '5' } });
  fireEvent.click(screen.getByRole('button', { name: 'Сканировать' }));
  fireEvent.change(screen.getByRole('combobox', { name: 'Уровень карты' }), { target: { value: '2' } });
  fireEvent.click(screen.getByRole('button', { name: 'Я здесь' }));
  fireEvent.click(screen.getByRole('button', { name: 'Вся карта' }));
  expect(actions()).toEqual([
    { type: 'act/scan', payload: { radius: 5 } },
    { type: 'act/level', payload: { z: 2 } },
  ]);
});

test('NETRUN uses the shared service form and receipt on the selected host', () => {
  const instance = 'pump.nr';
  const netrun = {
    entryHost: '6', ready: true, error: null, notice: null, serviceEntries: [],
    panel: {
      network: {
        levels: [1], nodes: [{ id: '1', x: 10, y: 10, z: 1 }, { id: '2', x: 11, y: 10, z: 1 }],
        edges: [{ a: '1', b: '2' }],
      },
      hosts: [
        { host: '6', node: '1', available: true, services: ['network.shell'] },
        {
          host: '8', node: '2', available: true, services: ['machine.node', 'atmos.pump'],
          serviceInstances: { 'machine.node': 'node.pump', 'atmos.pump': instance },
        },
      ],
      actions: [],
      presence: { identity: '9', host: '6', state: 'idle' },
      operations: [],
    },
  };
  const { actions, push } = setup({ access: netrunAccess, presence: null, netrun });
  openPanel('NETRUN');
  expect(screen.queryByText('Доступные действия')).toBeNull();
  fireEvent.click(screen.getByText('Выбрать удалённый узел'));
  fireEvent.click(screen.getByText('Доступные действия'));
  expect(actions().at(-1)).toEqual({
    type: 'act/netrun_service_command', payload: { host: 8, line: 'api atmos.pump' },
  });

  const reply = (id: number, line: string, record: Record<string, string>) => ({
    id, line, pending: false, status: 'ok', error: null,
    records: [Object.entries(record).map(([name, value]) => ({ name, value }))],
  });
  const catalogue = reply(1, 'api atmos.pump', {
    type: 'atmos.pump', command: 'set_pump_power', request: 'atmos.pump.set_pump_power_request',
  });
  const schema = reply(2, 'api atmos.pump set_pump_power', {
    how: 'request', field: 'enabled', type: 'boolean', required: 'yes',
  });
  push({ netrun: { ...netrun, serviceEntries: [catalogue] } });
  fireEvent.click(screen.getByText('Задать питание насоса'));
  expect(actions().at(-1)).toEqual({
    type: 'act/netrun_service_command', payload: { host: 8, line: schema.line },
  });

  push({ netrun: { ...netrun, serviceEntries: [catalogue, schema] } });
  const enabled = screen.getByRole('combobox', { name: /Питание насоса/ });
  fireEvent.change(enabled, { target: { value: 'true' } });
  fireEvent.click(screen.getByText('Отправить команду'));
  fireEvent.click(screen.getByText('Подтвердить сетевую команду?'));
  const line = `invoke ${instance} set_pump_power enabled=true`;
  expect(actions().at(-1)).toEqual({ type: 'act/netrun_service_command', payload: { host: 8, line } });

  const request = reply(3, line, { status: 'sent', operation: '12' });
  const delivery = { instance, state: 'queued', operation: '12' };
  push({ netrun: { ...netrun, serviceEntries: [catalogue, schema, { ...request, delivery }] } });
  expect(screen.getByText('В очереди')).toBeTruthy();
  expect(screen.queryByText('Насос включён')).toBeNull();

  fireEvent.change(enabled, { target: { value: 'false' } });
  expect(screen.getByText('В очереди')).toBeTruthy();

  const delivered = { ...request, delivery: { ...delivery, state: 'delivered' } };
  push({ netrun: { ...netrun, serviceEntries: [catalogue, schema, delivered] } });
  fireEvent.click(screen.getByText('Показать ответ'));
  expect(actions().at(-1)).toEqual({
    type: 'act/netrun_service_command', payload: { host: 8, line: 'result 12' },
  });
  const result = reply(4, 'result 12', { enabled: 'true', targetPressure: '101.3' });
  push({ netrun: { ...netrun, serviceEntries: [catalogue, schema, delivered, result] } });
  expect(screen.getByText('Насос включён')).toBeTruthy();
  expect(screen.getByText('101.3')).toBeTruthy();
});

test('Host schema drives ordinary read-only action through the same shell transport', () => {
  const { push, actions } = setup({
    services: [
      { node: '1', type: 'machine.control', instance: 'machine.switch', stale: false },
    ],
  });
  const fields = (record: Record<string, string>) =>
    Object.entries(record).map(([name, value]) => ({ name, value }));
  fireEvent.click(screen.getByText('Доступные действия'));
  const catalogue = {
    id: 1, line: 'api machine.control', pending: false, status: 'ok', error: null,
    records: [fields({ type: 'machine.control', command: 'status', request: 'machine.status' })],
  };
  push({ actionEntries: [catalogue] });
  fireEvent.click(screen.getByText('Получить состояние'));
  expect(actions().filter(item => item.type === 'act/act').map(item => item.payload.line))
    .toEqual(['api machine.control', 'api machine.control status']);
  push({ actionEntries: [catalogue, {
    id: 2, line: 'api machine.control status', pending: false, status: 'ok', error: null, records: [],
  }] });
  fireEvent.click(screen.getByText('Отправить запрос'));
  expect(actions().filter(item => item.type === 'act/act').map(item => item.payload.line))
    .toEqual(['api machine.control', 'api machine.control status', 'invoke machine.switch status']);
});

test('generated equipment asks for a sample directly from the node card', () => {
  const { actions } = setup({
    services: [{ node: '1', type: 'station.smes', instance: 'smes.dev', stale: false }],
  });

  fireEvent.click(screen.getByText('Проверить состояние'));
  expect(actions().map(item => item.payload.line)).toEqual(['invoke smes.dev diagnose']);
});

test('equipment shows the last confirmed sample after a failed repeat and matches replies in order', () => {
  const schemaEntries = [{
    id: 1, line: 'api machine.fabricator', pending: false, status: 'ok', error: null,
    records: [[
      { name: 'type', value: 'machine.fabricator' },
      { name: 'command', value: 'status' },
      { name: 'request', value: 'machine.status_request' },
    ]],
  }, {
    id: 2, line: 'api machine.fabricator status', pending: false, status: 'ok', error: null,
    records: [],
  }];
  const instance = 'machine.fabricator.dev';
  const request = {
    id: 3, line: `invoke ${instance} status`, pending: false, status: 'ok', error: null,
    records: [], delivery: { state: 'delivered', operation: '12', instance },
  };
  const reply = {
    id: 4, line: 'result 12', pending: false, status: 'ok', error: null,
    records: [[{ name: 'sampledAt', value: '150' }, { name: 'reason', value: 'ready' }]],
  };
  const { push } = setup({
    worldTime: 200,
    services: [{ node: '1', type: 'machine.fabricator', instance, stale: false }],
    actionEntries: [...schemaEntries, request, reply],
  });

  fireEvent.click(screen.getByText('Доступные действия'));
  fireEvent.click(screen.getByText('Получить состояние'));
  expect(screen.getByText('5 с назад')).toBeTruthy();

  push({ actionEntries: [...schemaEntries, request, reply, {
    ...request, id: 5, delivery: { state: 'not_delivered', operation: '13', instance },
  }] });
  expect(screen.getByText('Предыдущий подтверждённый замер')).toBeTruthy();
  expect(screen.getByText('5 с назад')).toBeTruthy();

  push({ actionEntries: [...schemaEntries, reply, { ...request, id: 5 }] });
  expect(screen.queryByText('5 с назад')).toBeNull();
});

test('stale service remains inspectable but sends no typed commands', () => {
  const { actions } = setup({
    services: [{ node: '1', type: 'machine.control', instance: 'machine.switch', stale: true }],
  });
  fireEvent.click(screen.getByText('Доступные действия'));
  expect(actions()).toEqual([]);
});

test('optional enums show Host choices without the wire separator and can be left out', () => {
  const fields = (record: Record<string, string>) =>
    Object.entries(record).map(([name, value]) => ({ name, value }));
  const { actions } = setup({
    services: [{ node: '1', type: 'research.server', instance: 'research.lab', stale: false }],
    actionEntries: [
      {
        id: 1, line: 'api research.server', pending: false, status: 'ok',
        records: [fields({ type: 'research.server', command: 'status', request: 'research.status_request' })],
      },
      {
        id: 2, line: 'api research.server status', pending: false, status: 'ok',
        records: [fields({ how: 'request', field: 'reason', type: 'enum', required: 'no', spec: ' open|refresh' })],
      },
    ],
  });
  fireEvent.click(screen.getByText('Доступные действия'));
  fireEvent.click(screen.getByText('Получить состояние'));
  const reason = screen.getByRole('combobox', { name: 'Причина запроса' });
  expect(within(reason).getByRole('option', { name: 'Обновление' })).toBeTruthy();
  fireEvent.change(reason, { target: { value: 'refresh' } });
  fireEvent.click(screen.getByText('Отправить запрос'));
  fireEvent.change(reason, { target: { value: '' } });
  fireEvent.click(screen.getByText('Отправить запрос'));
  expect(actions().map(item => item.payload.line)).toEqual([
    'api research.server status', 'invoke research.lab status reason=refresh', 'invoke research.lab status',
  ]);
});

test('the panel API sends only the selected door action while the wire catalogue explains press', () => {
  const door = { node: '1', type: 'machine.door', instance: 'door.e24', stale: false };
  const { actions, push } = setup({
    services: [door],
    actionEntries: [{
      id: 1, line: 'api machine.door', pending: false, status: 'ok',
      records: ['set_state', 'control'].map((command, index) => [
        { name: 'type', value: 'machine.door' }, { name: 'command', value: command },
        { name: 'request', value: index === 0 ? 'machine.door_set' : 'machine.door_control_request' },
      ]),
    }],
  });
  expect(screen.queryByText('Панель шлюза')).toBeNull();
  fireEvent.click(screen.getByText('Доступные действия'));
  expect(screen.getByText(/идентификатор нажатия press/i)).toBeTruthy();
  expect(screen.queryByText('Изменить состояние')).toBeNull();
  expect(actions()).toEqual([]);
  push({ services: [{ ...door, doorPanel: { opened: 0, bolted: 0 } }] });
  fireEvent.click(screen.getByText('Панель шлюза', { selector: 'summary' }));
  fireEvent.click(screen.getByText('Открыть шлюз'));
  expect(actions()).toEqual([]);
  fireEvent.click(screen.getByText('Открыть шлюз?'));
  expect(actions()).toEqual([{ type: 'act/device_action', payload: { instance: 'door.e24', command: 'open' } }]);
});

test('context shows recent activity for its node only without network requests', () => {
  const { actions } = setup({
    life: { bots: [], operators: [], activity: [
      { seq: 1, node: '1', kind: 'presence', name: 'Station bot', text: 'Прибыл' },
      { seq: 2, node: '2', kind: 'presence', name: 'Other bot', text: 'Ушел' },
    ] },
  });
  expect(screen.getByText(/Station bot: Прибыл/)).toBeTruthy();
  expect(screen.queryByText(/Other bot: Ушел/)).toBeNull();
  fireEvent.click(screen.getByText('Выбрать удалённый узел'));
  expect(screen.getByText(/Other bot: Ушел/)).toBeTruthy();
  expect(screen.queryByText(/Station bot: Прибыл/)).toBeNull();
  expect(actions()).toEqual([]);
});

test('receipt updates identify the actual service node without fabricating delivery', () => {
  const { push, actions } = setup();
  const entry = {
    id: 1, line: 'invoke shell.remote check', pending: false,
    status: 'ok', error: null, records: [],
  };
  push({ actionEntries: [entry] });
  expect(screen.getByTestId('delivery-signal').textContent).toBe('none');
  const delivery = { operation: '42', instance: 'shell.remote' };
  push({ actionEntries: [{ ...entry, delivery: { ...delivery, state: 'queued' } }] });
  expect(screen.getByTestId('delivery-signal').textContent).toBe('2:queued');
  fireEvent.click(screen.getByRole('tab', { name: 'События' }));
  expect(screen.getByText('В очереди')).toBeTruthy();
  push({ actionEntries: [{ ...entry, delivery: { ...delivery, state: 'delivered' } }] });
  expect(screen.getByTestId('delivery-signal').textContent).toBe('2:delivered');
  expect(screen.getByText('Ответ получен')).toBeTruthy();
  expect(actions()).toEqual([]);
});

test('camera discovery never selects a feed implicitly', () => {
  const { actions } = setup({
    services: [{ node: '2', instance: 'camera.7', type: 'camera.access', stale: false, cameraName: 'Бриг' }],
  });
  fireEvent.click(screen.getByText('Выбрать удалённый узел'));
  expect(actions()).toEqual([]);
  fireEvent.click(screen.getByText('Подключить на консоли'));
  expect(actions()).toEqual([{ type: 'act/select_camera', payload: { instance: 'camera.7' } }]);
});

test('APC breach displays a short pattern and submits the reconstructed answer once', () => {
  jest.useFakeTimers();
  try {
    const { push, actions } = setup();
    fireEvent.click(screen.getByText('Взломать АПЦ'));
    expect(actions()).toEqual([{ type: 'act/hack_start', payload: { node: '1' } }]);
    push({ hack: { target: '1', status: 'challenge', code: 'ABABCD', remaining: 14 } });
    const preview = within(screen.getByLabelText('Сигнал')).getAllByRole('img')
      .map(button => button.getAttribute('aria-label')!);
    expect(screen.queryByText('Ответить')).toBeNull();
    act(() => { jest.advanceTimersByTime(2400); });
    for (const label of preview) {
      fireEvent.click(within(screen.getByLabelText('Варианты сигнала')).getByRole('button', { name: label }));
    }
    fireEvent.click(screen.getByText('Ответить'));
    expect(actions().slice(1)).toEqual([{ type: 'act/hack_answer', payload: { code: 'ABABCD' } }]);
    expect(screen.queryByText('Ответить')).toBeNull();
  } finally {
    jest.useRealTimers();
  }
});
