import { Box, Button, NoticeBox } from '../../components';
import { HostView, OperationView, PlayerData } from './model';

const operationStatus: Record<string, string> = {
  accepted: 'Команда принята, ждём ответа устройства',
  committed: 'Действие подтверждено',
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
  access_denied: 'Проверьте права доступа к шлюзу',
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
    if (operation.status === 'committed') {
      if (result?.state === 'open') return 'Шлюз открыт';
      if (result?.state === 'closed') return 'Шлюз закрыт';
    }
  } catch {
    return operation.result;
  }
  return null;
}

export const NetrunPlayerPanel = ({ data, hosts, selected, onSelect, act }: {
  data: PlayerData;
  hosts: HostView[];
  selected: HostView | null;
  onSelect: (host: number) => void;
  act: (action: string, params?: Record<string, unknown>) => void;
}) => {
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
          <Box bold>{hostName(selected)}</Box>
          <Box color="label">{selected.stale ? 'Сведения устарели' : selected.available ? 'В сети' : 'Недоступен'}</Box>
          {presence && (
            <Button as="button" type="button" icon="walking" disabled={!canTravel} aria-disabled={!canTravel}
              onClick={() => act('travel', { mode: 'move', target })}>
              Перейти к хосту
            </Button>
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
      {notice && !(latest && notice.startsWith('Команда принята.')) && <NoticeBox info>{notice}</NoticeBox>}
      {latest && (
        <div className="NetdmDock__card" role="status">
          <Box bold>{operationStatus[latest.status] ?? latest.status}</Box>
          {operationResult(latest)}
          {latest.reason && <Box color="label">{operationReason[latest.reason] ?? latest.reason}</Box>}
        </div>
      )}
    </div>
  );
};
