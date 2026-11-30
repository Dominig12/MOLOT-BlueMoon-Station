import { useMemo } from 'react';

import { Box, Button, Stack } from '../../components';
import { TopologyCanvas } from '../NetdmTopology';
import { Viewport } from '../NetdmTopology/model';
import { MapLayers, NetworkView, networkViewForLevel, Panel, sceneNetrun } from './model';

export type MapCamera = { level: number | null; viewport: Viewport | null };
const MAP_FILTERS = { radio: true, devices: true };

/**
 * The NETRUN map is the netDM map: the same physical graph, the same real world coordinates, the same
 * pan/zoom and the same node hit-testing. NETRUN adds an overlay on top of it — digital hosts on their
 * nodes, the observer's presence, real moves and real transport packets — and nothing else: a host or a
 * packet the server did not send cannot be drawn, counted or hinted at (UI-003, §15.2).
 */
export const NetrunNetworkMap = ({
  panel,
  network,
  selected,
  layers,
  onLayers,
  onSelect,
  camera,
  onCamera,
}: {
  panel: Panel | null;
  network?: NetworkView;
  selected: number | null;
  layers: MapLayers;
  onLayers: (layers: MapLayers) => void;
  onSelect: (host: number) => void;
  camera: MapCamera;
  onCamera: (camera: MapCamera) => void;
}) => {
  const levels = network?.levels?.length ? network.levels : [0];
  const level = camera.level !== null && levels.includes(camera.level) ? camera.level : levels[0];
  const view = useMemo(() => networkViewForLevel(network, level), [network, level]);
  const hostByNode = useMemo(() => {
    const index = new Map<string, number>();
    for (const host of panel?.hosts ?? []) {
      if (Number(host.node) > 0) {
        index.set(String(host.node), Number(host.host));
      }
    }
    return index;
  }, [panel]);
  const netrun = useMemo(() => {
    const data = sceneNetrun(panel, selected);
    if (!data) {
      return null;
    }
    return {
      ...data,
      moves: layers.movement ? data.moves : [],
      packets: layers.packets ? data.packets : [],
      hosts: layers.freshOnly ? data.hosts.filter(host => !host.stale) : data.hosts,
    };
  }, [panel, selected, layers]);
  if (view.nodes.size === 0) {
    return (
      <Box color="label" p={2}>
        Физическая карта появится, когда сеть покажет известные узлы: NETRUN рисует свой слой поверх карты
        netDM, а не отдельную схему.
      </Box>
    );
  }
  return (
    <Box className="NetrunNetworkMap">
      <Stack mb={1} wrap>
        <Stack.Item>
          <Button
            compact
            icon="route"
            content="Движение"
            selected={layers.movement}
            tooltip="Реальные переходы присутствий на этой карте"
            onClick={() => onLayers({ ...layers, movement: !layers.movement })}
          />
        </Stack.Item>
        <Stack.Item>
          <Button
            compact
            icon="envelope"
            content="Пакеты"
            selected={layers.packets}
            tooltip="Подтверждения доставки пакетов"
            onClick={() => onLayers({ ...layers, packets: !layers.packets })}
          />
        </Stack.Item>
        <Stack.Item>
          <Button
            compact
            icon="hourglass-half"
            content="Только свежие"
            selected={layers.freshOnly}
            tooltip="Скрыть хосты, знание о которых устарело"
            onClick={() => onLayers({ ...layers, freshOnly: !layers.freshOnly })}
          />
        </Stack.Item>
        {levels.length > 1 &&
          levels.map(value => (
            <Stack.Item key={value}>
              <Button
                compact
                content={`Z${value}`}
                selected={value === level}
                onClick={() => {
                  if (value !== level) onCamera({ level: value, viewport: null });
                }}
              />
            </Stack.Item>
          ))}
      </Stack>
      <Box style={{ height: '420px' }}>
        <TopologyCanvas
          view={view}
          levelKey={`netrun-${level}`}
          selected={null}
          netrun={netrun}
          filters={MAP_FILTERS}
          fitRequest={0}
          playerMap={false}
          viewport={camera.level === level ? camera.viewport : null}
          onViewport={viewport => onCamera({ level, viewport })}
          onSelect={id => {
            if (!id) {
              return;
            }
            const host = hostByNode.get(id);
            if (host !== undefined) {
              onSelect(host);
            }
          }}
          onFailure={() => undefined}
          onReport={() => undefined}
        />
      </Box>
      <Box color="label" fontSize={11} mt={1}>
        Кольца отмечают цифровые хосты. Пунктирное кольцо — устаревшие данные, × — хост недоступен,
        ! — тревога доступного хоста. Цвет отметки пакета показывает результат доставки.
      </Box>
      <Box color="label" fontSize={11} mt={0.5}>
        Узлов в поле: {view.nodes.size}
        {panel?.knowledge
          ? ` · известно: ${panel.knowledge.known} из ${panel.knowledge.total}` +
            ` · устарело: ${panel.knowledge.stale}` +
            ` · недоступно: ${(panel.hosts ?? []).filter(host => !host.available).length}` +
            ` · тревога: ${(panel.hosts ?? []).filter(host => host.available && host.alert && host.alert !== 'normal').length}`
          : ''}
      </Box>
    </Box>
  );
};
