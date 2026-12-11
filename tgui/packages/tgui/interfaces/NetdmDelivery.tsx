import { Box, Button } from '../components';
import { DeviceEntry } from './NetdmDeviceState';

type Delivery = NonNullable<DeviceEntry['delivery']>;

// The wire enum may grow on the Host before the client knows the new value, so the lookup is open.
const DELIVERY_LABELS: Record<string, [string, string] | undefined> = {
  queued: ['В очереди', 'label'],
  applied: ['Устройство выполнило команду', 'teal'],
  delivered: ['Ответ получен', 'good'],
  rejected: ['Устройство отказало', 'bad'],
  not_delivered: ['Команда не доставлена', 'bad'],
  unknown: ['Исход неизвестен', 'average'],
};
const DELIVERY_FALLBACK: [string, string] = ['Исход неизвестен', 'average'];

const DELIVERY_REASONS: Readonly<Partial<Record<string, string>>> = {
  access_denied: 'Недостаточно прав доступа',
  device_unavailable: 'Устройство сейчас недоступно',
  no_route: 'Маршрут до устройства недоступен',
  out_of_range: 'Устройство вне зоны действия',
  receiver_gone: 'Устройство отключилось от сети',
  receiver_busy: 'Устройство занято',
  busy: 'Сеть занята',
  expired: 'Истекло время ожидания',
  no_answer: 'Ответ не пришёл',
  timeout: 'Истекло время ожидания',
  refused: 'Сеть отклонила запрос',
  offline: 'Устройство не отвечает',
  detached: 'Терминал потерял подключение',
  unsupported_command: 'Устройство не поддерживает эту команду',
  unknown_service: 'Сервис больше недоступен',
};

export const deliveryReason = (reason: string): string =>
  Object.prototype.hasOwnProperty.call(DELIVERY_REASONS, reason) ? DELIVERY_REASONS[reason]! : reason;

export const DeliveryStatus = ({ delivery }: { delivery: Delivery }) => {
  // An unrecognised state must render as "unknown" instead of crashing on an undefined entry.
  const [label, color] = DELIVERY_LABELS[delivery.state] ?? DELIVERY_FALLBACK;
  return (
    <Box color={color}>
      {label}
      {!!delivery.reason && <Box color="label">{deliveryReason(delivery.reason)}</Box>}
    </Box>
  );
};

export const NetdmDeliveryActivity = ({ entries, onSelect }: {
  entries: DeviceEntry[];
  onSelect: (instance: string) => void;
}) => {
  const recent = entries.filter(entry => entry.delivery).slice(-6).reverse();
  if (!recent.length) {
    return null;
  }
  return (
    <div className="NetdmDeliveryActivity">
      {recent.map(entry => entry.delivery && (
        <div className="NetdmDeliveryActivity__entry" key={entry.id}>
          <Button icon="crosshairs" onClick={() => entry.delivery && onSelect(entry.delivery.instance)}>
            {entry.delivery.instance}
          </Button>
          <DeliveryStatus delivery={entry.delivery} />
        </div>
      ))}
    </div>
  );
};
