import { Box, Button } from '../components';
import { DeviceEntry } from './NetdmDeviceState';

type Delivery = NonNullable<DeviceEntry['delivery']>;

// The wire enum may grow on the Host before the client knows the new value, so the lookup is open.
const DELIVERY_LABELS: Record<string, [string, string] | undefined> = {
  queued: ['В очереди', 'label'],
  applied: ['Устройство приняло команду', 'teal'],
  delivered: ['Ответ получен', 'good'],
  rejected: ['Устройство отказало', 'bad'],
  not_delivered: ['Команда не доставлена', 'bad'],
  unknown: ['Исход неизвестен', 'average'],
};
const DELIVERY_FALLBACK: [string, string] = ['Исход неизвестен', 'average'];

export const DeliveryStatus = ({ delivery }: { delivery: Delivery }) => {
  // An unrecognised state must render as "unknown" instead of crashing on an undefined entry.
  const [label, color] = DELIVERY_LABELS[delivery.state] ?? DELIVERY_FALLBACK;
  return (
    <Box color={color}>
      {label}
      {!!delivery.reason && <Box inline color="label" ml={0.5}>({delivery.reason})</Box>}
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
