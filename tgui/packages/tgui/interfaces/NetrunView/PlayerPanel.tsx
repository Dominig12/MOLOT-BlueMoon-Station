import { useState } from 'react';

import { Box, Button, Icon, NoticeBox } from '../../components';
import { NetdmServiceActions } from '../NetdmServiceActions';
import { safeServiceIdentifier, selectDeviceService, serviceTitle } from '../NetdmServiceSchema';
import { HostView, OperationView, PlayerData } from './model';

const operationStatus: Record<string, string> = {
  accepted: 'Команда принята, ждём ответа устройства',
  committed: 'Действие подтверждено',
  ok: 'Действие подтверждено',
  cancelled: 'Действие отменено',
  rejected: 'Действие отклонено',
  forbidden: 'Нет доступа к устройству',
  outofrange: 'Цель вне зоны действия',
  out_of_range: 'Цель вне зоны действия',
  cooldown: 'Подождите до следующего действия',
  unknownoutcome: 'Устройство не подтвердило результат',
  unknown_outcome: 'Устройство не подтвердило результат',
};

const doorActions = [
  { action: 'open', icon: 'door-open', label: 'Открыть шлюз' },
  { action: 'close', icon: 'door-closed', label: 'Закрыть шлюз' },
] as const;

const hostName = (host: HostView) => host.name || (host.services?.includes('machine.door')
  ? 'Шлюз' : `Хост ${host.host}`);

const operationReason: Record<string, string> = {
  access_denied: 'Проверьте права доступа к цели',
  device_unavailable: 'Устройство сейчас не может выполнить команду',
  door_blocked: 'Шлюз не смог изменить состояние',
  door_busy: 'Шлюз уже выполняет действие',
  door_gone: 'Шлюз больше недоступен',
  door_offline: 'У шлюза нет питания',
  no_route: 'Маршрут недоступен',
  range: 'Подойдите ближе к цели в сети',
};

function operationResult(operation: OperationView) {
  if (!operation.result) return null;
  try {
    const result = JSON.parse(operation.result);
    if (typeof result?.success === 'boolean') {
      const outcome = result.success ? 'Временный доступ получен' : 'Взлом не удался';
      return result.detected ? `${outcome}. Попытка обнаружена.` : outcome;
    }
    if (operation.status === 'committed') {
      if (result?.state === 'open') return 'Шлюз открыт';
      if (result?.state === 'closed') return 'Шлюз закрыт';
    }
  } catch {
    return operation.result;
  }
  return null;
}

export const NetrunPlayerPanel = ({ data, hosts, selected, worldTime, onSelect, onShowDevices, act }: {
  data: PlayerData;
  hosts: HostView[];
  selected: HostView | null;
  worldTime?: number;
  onSelect: (host: number) => void;
  onShowDevices: () => void;
  act: (action: string, params?: Record<string, unknown>) => void;
}) => {
  const [serviceSelection, setServiceSelection] = useState<{ host: number; instance: string }>();
  const { panel, error, notice } = data;
  const presence = panel?.presence;
  const active = presence?.state === 'idle';
  const traveling = presence?.state === 'traveling';
  const ready = !error && !!data.ready && Number(data.entryHost) > 0;
  const target = selected && Number(selected.host);
  const available = !!selected?.available && !selected.stale;
  const latest = panel?.operations?.[0];
  const canAct = ready && active;
  const canActOnTarget = canAct && available;
  const canTravel = canActOnTarget && Number(presence?.host) !== target;
  const digitalActions = (panel?.actions ?? []).filter(action => data.operatorActions?.includes(action.id)
    && action.id !== 'net.scan' && !action.id.startsWith('device.'));
  const services = Object.entries(selected?.serviceInstances ?? {})
    .filter(([type, instance]) => safeServiceIdentifier(type) && safeServiceIdentifier(instance))
    .map(([type, instance]) => ({ type, instance }));
  const current = selectDeviceService(services, serviceSelection?.host === target ? serviceSelection?.instance : undefined);
  const hostStatus = selected?.stale ? 'Сведения устарели' : selected?.available ? 'В сети' : 'Недоступен';
  const latestResult = latest ? operationResult(latest) : null;

  return (
    <div className="NetdmSpaceContext">
      {error && <NoticeBox danger>{error}</NoticeBox>}
      {!error && !ready && <NoticeBox info>Ожидаем подключения терминала к сети.</NoticeBox>}
      <div className="NetdmDock__actions">
        {!presence && (
          <Button as="button" type="button" icon="sign-in-alt" disabled={!ready} aria-disabled={!ready}
            onClick={() => act('travel', { mode: 'enter' })}>
            Войти в NETRUN
          </Button>
        )}
        {presence && (
          <Button as="button" type="button" icon="search" disabled={!canAct} aria-disabled={!canAct}
            onClick={() => act('scan')}>
            Сканировать окрестность
          </Button>
        )}
        {traveling ? (
          <Button as="button" type="button" icon="stop" disabled={!ready} aria-disabled={!ready}
            onClick={() => act('travel', { mode: 'abort' })}>
            Прервать переход
          </Button>
        ) : presence && (
          <Button as="button" type="button" icon="sign-out-alt" disabled={!ready} aria-disabled={!ready}
            onClick={() => act('travel', { mode: 'leave' })}>
            Выйти из NETRUN
          </Button>
        )}
      </div>
      {!presence && (
        <Button as="button" type="button" icon="sitemap" disabled={!ready} onClick={onShowDevices}>
          К устройствам
        </Button>
      )}
      {hosts.length > 1 && (
        <label className="NetdmDock__field">
          <span>Хост на узле</span>
          <select value={target ?? ''} onChange={event => onSelect(Number(event.currentTarget.value))}>
            {hosts.map(host => <option key={host.host} value={host.host}>{hostName(host)}</option>)}
          </select>
        </label>
      )}
      {selected ? (
        <div className="NetdmDock__card">
          <div className="NetdmSpaceContext__hostHeader">
            <h3>{hostName(selected)}</h3>
            <span className="NetdmSpaceContext__hostStatus" data-available={available}>
              <Icon name={available ? 'link' : 'unlink'} />
              {hostStatus}
            </span>
          </div>
          {presence && (
            <Button as="button" type="button" icon="walking" disabled={!canTravel} aria-disabled={!canTravel}
              onClick={() => act('travel', { mode: 'move', target })}>
              Перейти к хосту
            </Button>
          )}
          {presence && current ? (
            <div className="NetdmSpaceContext__services">
              {services.length > 1 ? (
                <label className="NetdmDock__field">
                  <span>Сервис</span>
                  <select value={current.instance} onChange={event => {
                    if (target) setServiceSelection({ host: target, instance: event.currentTarget.value });
                  }}>
                    {services.map(service => (
                      <option key={service.instance} value={service.instance}>{serviceTitle(service.type)}</option>
                    ))}
                  </select>
                </label>
              ) : <div className="NetdmSpaceContext__serviceName">{serviceTitle(current.type)}</div>}
              <NetdmServiceActions key={`${target}/${current.instance}`} instance={current.instance}
                type={current.type} entries={data.serviceEntries ?? []} disabled={!canActOnTarget}
                stale={!!selected.stale} worldTime={worldTime} stationControls canQueryJobs={false}
                onCommand={line => {
                  if (target && canActOnTarget) act('service_command', { host: target, line });
                }} />
            </div>
          ) : !!selected.services?.length && (
            <Box color="label">{selected.services.map(serviceTitle).join(' · ')}</Box>
          )}
          {presence && digitalActions.length > 0 && (
            <details className="NetdmDock__disclosure">
              <summary>Цифровые действия</summary>
              <div className="NetdmDock__actions">
                {digitalActions.map(action => (
                  <Button as="button" type="button" key={action.id} disabled={!canActOnTarget}
                    tooltip={`${action.documentation} · ${action.computeCost} CU · ${action.rangeHops} узл.`}
                    onClick={() => act('execute', { action: action.id, target })}>
                    {action.displayName || action.id}
                  </Button>
                ))}
              </div>
            </details>
          )}
          {presence && selected.services?.includes('machine.door') && (
            <>
              <div className="NetdmDock__actions">
                {doorActions.map(({ action, label, icon }) => (
                  <Button as="button" type="button" key={action} icon={icon}
                    disabled={!canActOnTarget} aria-disabled={!canActOnTarget}
                    onClick={() => act('execute', { action: `device.door.${action}`, target })}>
                    {label}
                  </Button>
                ))}
              </div>
              <details className="NetdmDock__disclosure">
                <summary>Пресеты</summary>
                <div className="NetdmDock__actions">
                  {doorActions.map(({ action, label }) => (
                    <Button as="button" type="button" key={action} icon="play"
                      disabled={!canActOnTarget} aria-disabled={!canActOnTarget}
                      onClick={() => act('preset', { action, target })}>
                      {`Пресет «${label}»`}
                    </Button>
                  ))}
                </div>
              </details>
            </>
          )}
        </div>
      ) : active && (
        <Box className="NetdmDock__empty">Выберите известный хост на карте.</Box>
      )}
      {notice && !(latest && notice.startsWith('Команда принята.'))
        && !(latestResult && notice === `Итог: ${latest?.result}`) && <NoticeBox info>{notice}</NoticeBox>}
      {latest && (
        <div className="NetdmDock__card" role="status">
          <Box bold>{operationStatus[latest.status] ?? latest.status}</Box>
          {latestResult}
          {latest.reason && <Box color="label">{operationReason[latest.reason] ?? latest.reason}</Box>}
        </div>
      )}
    </div>
  );
};
