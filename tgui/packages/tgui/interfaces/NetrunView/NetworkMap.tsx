import { useMemo, useState } from 'react';

import { Box, Button, Stack } from '../../components';
import { TopologyCanvas } from '../NetdmTopology';
import { parseView } from '../NetdmTopology/model';
import { MapLayers, NetworkView, Panel, PACKET_ANIMATION_MS, sceneNetrun } from './model';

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
}: {
  panel: Panel | null;
  network?: NetworkView;
  selected: number | null;
  layers: MapLayers;
  onLayers: (layers: MapLayers) => void;
  onSelect: (host: number) => void;
}) => {
  const levels = network?.levels?.length ? network.levels : [0];
  const [picked, setPicked] = useState<number | null>(null);
  const level = picked !== null && levels.includes(picked) ? picked : levels[0];
  const view = useMemo(() => {
    if (!network?.nodes?.length) {
      return null;
    }
    const rows = network.nodes
      .filter(node => Number(node.z) === level)
      .map(node => [String(node.id), Number(node.x), Number(node.y), 0] as const);
    const shown = new Set(rows.map(row => row[0]));
    const edges = network.edges
      .filter(([a, b]) => shown.has(String(a)) && shown.has(String(b)))
      .map(([a, b]) => [String(a), String(b)] as const);
    return parseView({ nodes: rows, edges });
  }, [network, level]);
  const hostByNode = useMemo(() => {
    const index = new Map<string, number>();
    for (const host of panel?.hosts ?? []) {
      if (Number(host.node) > 0) {
        index.set(String(host.node), host.host);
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
  if (!view || view.nodes.size === 0) {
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
            tooltip={`Реальные квитанции транспорта за последние ${PACKET_ANIMATION_MS} мс`}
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
                onClick={() => setPicked(value)}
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
          filters={{ radio: true, devices: true }}
          fitRequest={level}
          playerMap={false}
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
        Карта — физическая сеть netDM в реальных координатах; кольца — цифровые хосты (цвет по тревоге),
        зелёная/красная точка — реальный пакет, доставленный/не доставленный, точка на линии — присутствие.
      </Box>
    </Box>
  );
};
