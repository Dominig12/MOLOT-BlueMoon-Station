import { fireEvent, render, screen } from '@testing-library/react';

import { MapChrome } from './MapChrome';
import { parseView } from './model';

test('HUD and legend are independent of PixiJS and game commands', () => {
  const view = parseView({
    nodes: [['1', 10, 12, 16], ['2', 11, 12, 8]],
    edges: [['1', '2']],
    radio: [],
    down: [],
  });
  const toggle = jest.fn();
  const ui = render(<MapChrome level={2} nodeCount={2} linkCount={1}
    selected={view.nodes.get('2')} view={view} showLegend={false} onToggleLegend={toggle} />);
  expect(screen.getByText(/2 узлов/)).toBeTruthy();
  expect(screen.getByText(/X 11/)).toBeTruthy();
  fireEvent.click(screen.getByText('Легенда'));
  expect(toggle).toHaveBeenCalledTimes(1);
  ui.rerender(<MapChrome level={2} nodeCount={2} linkCount={1}
    selected={view.nodes.get('2')} view={view} showLegend onToggleLegend={toggle} />);
  expect(screen.getByText(/Проводные: 1/)).toBeTruthy();
});

test('игровая легенда включает только известные типы устройств текущего уровня', () => {
  const view = parseView({ nodes: [['1', 10, 12, 16], ['2', 11, 12, 8]] });
  render(<MapChrome level={2} nodeCount={2} linkCount={0} view={view} showLegend playerMap
    deviceServices={[{ node: '2', type: 'camera.access' }, { node: '3', type: 'machine.door' }]}
    onToggleLegend={jest.fn()} />);
  expect(screen.getByText('АПЦ')).toBeTruthy();
  expect(screen.getByText('Камера')).toBeTruthy();
  expect(screen.getByRole('button', { name: 'Легенда' }).getAttribute('aria-expanded')).toBe('true');
  expect(screen.queryByText('Дверь или шлюз')).toBeNull();
});

test('игровая легенда различает устаревшее знание, питание и радиоинтерфейс не только цветом', () => {
  const view = parseView({
    nodes: [
      ['1', 10, 12, 16],
      ['2', 11, 12, 8 | 128],
      ['3', 12, 12, 8 | 32],
    ],
    stale: ['2'],
  });
  render(<MapChrome level={2} nodeCount={3} linkCount={0} view={view} showLegend playerMap
    onToggleLegend={jest.fn()} />);
  expect(screen.getByText(/Устарело: 1/)).toBeTruthy();
  expect(screen.getByText(/Нет питания \/ неисправен: 1/)).toBeTruthy();
  expect(screen.getByText(/Радиоинтерфейс: 1/)).toBeTruthy();
  expect(screen.getAllByText(/Радиоустройства: 1/).length).toBeGreaterThan(0);
  // The hint names the non-colour marks, so the legend does not rely on the swatch colour alone.
  expect(screen.getByText(/Пунктирное кольцо/)).toBeTruthy();
  expect(screen.getByText(/Штриховка/)).toBeTruthy();
});

test('игровой HUD печатает только переданные полосы статуса', () => {
  const view = parseView({ nodes: [['1', 10, 12, 16]], stale: [] });
  render(<MapChrome level={2} nodeCount={1} linkCount={0} view={view} showLegend={false} playerMap
    statusLine={['в сети · узел 1', 'целостность 40%']} onToggleLegend={jest.fn()} />);
  expect(screen.getByText('в сети · узел 1 · целостность 40%')).toBeTruthy();
});
