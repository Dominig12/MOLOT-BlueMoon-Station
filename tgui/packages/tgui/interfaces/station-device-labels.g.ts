// GENERATED from contracts/station-devices.json by scripts/gen-station-devices.ps1. Do not edit.
export const stationDeviceLabels: Readonly<Partial<Record<string, Partial<Record<string, string>>>>> = {
  'camera.access': {
    'sampledAt': 'Время замера',
    'online': 'Камера активна',
    'networkAvailable': 'Сеть камер доступна',
    'emp': 'Авария после ЭМИ',
    'reason': 'Состояние',
  },
  'pda.messenger': {
    'sampledAt': 'Время замера',
    'running': 'Устройство включено',
    'receiving': 'Приём сообщений',
    'hasProgram': 'Программа установлена',
    'reason': 'Состояние',
  },
  'radio.receiver': {
    'sampledAt': 'Время замера',
    'enabled': 'Приёмник включён',
    'allFrequencies': 'Все частоты',
    'frequency': 'Единственная частота',
    'reason': 'Состояние',
  },
  'atmos.telemetry': {
    'sampledAt': 'Время замера',
    'hasSample': 'Есть замер',
    'pressureKPa': 'Давление, кПа',
    'temperatureK': 'Температура, K',
    'reason': 'Состояние',
  },
  'machine.door': {
    'sampledAt': 'Время замера',
    'open': 'Открыта',
    'bolted': 'На засове',
    'powered': 'Есть питание',
    'reason': 'Состояние',
  },
  'research.server': {
    'sampledAt': 'Время замера',
    'working': 'Сервер работает',
    'points': 'Очки',
    'nodes': 'Известные узлы',
    'reason': 'Состояние',
  },
  'station.smes': {
    'sampledAt': 'Время замера',
    'chargePercent': 'Заряд, %',
    'charging': 'Принимает питание',
    'supplying': 'Подаёт питание',
    'reason': 'Состояние',
  },
  'atmos.pump': {
    'sampledAt': 'Время замера',
    'enabled': 'Насос включён',
    'targetPressure': 'Уставка, кПа',
    'operational': 'Работоспособен',
    'reason': 'Состояние',
  },
  'station.power': {
    'sampledAt': 'Время замера',
    'operating': 'АПЦ работает',
    'charge': 'Заряд',
    'maxCharge': 'Ёмкость',
    'reason': 'Состояние',
  },
  'ntnet.relay': {
    'enabled': 'Реле включено',
    'operational': 'Реле работает',
    'overloaded': 'Перегрузка',
  },
};

export const stationDeviceReasons: Partial<Record<string, string>> = {
  'ready': 'Готово к работе',
  'offline': 'Не отвечает',
  'denied': 'Доступ запрещён',
  'device_unavailable': 'Устройство сейчас не может выполнить команду',
  'no_power': 'Нет питания',
  'damaged': 'Повреждено',
  'maintenance': 'На обслуживании',
  'emp': 'Авария после ЭМИ',
  'disabled': 'Отключено',
  'deaf': 'Не слушает частоты',
  'no_sample': 'Замеров ещё нет',
  'no_program': 'Программа не установлена',
  'no_web': 'Нет исследовательской сети',
  'no_cell': 'Нет аккумулятора',
  'no_terminal': 'Силовой терминал не подключён',
};

export const stationDeviceCommand: string = 'diagnose';
export const stationDeviceServices: ReadonlySet<string> = new Set(['camera.access', 'pda.messenger', 'radio.receiver', 'atmos.telemetry', 'machine.door', 'research.server', 'station.smes', 'atmos.pump', 'station.power']);
export const stationServiceLabels: Partial<Record<string, string>> = {
  'camera.access': 'Камера',
  'pda.messenger': 'Мессенджер',
  'radio.receiver': 'Радиоприёмник',
  'atmos.telemetry': 'Датчик атмосферы',
  'machine.door': 'Дверь',
  'research.server': 'R&D-сервер',
  'station.smes': 'СМЕС',
  'atmos.pump': 'Газовый насос',
  'station.power': 'АПЦ',
};
export const stationControlCommands: ReadonlySet<string> = new Set(['atmos.pump/set_pump_power', 'ntnet.relay/set_enabled', 'ntnet.relay/restart', 'station.power/triage']);
export const stationActionLabels: Partial<Record<string, string>> = {
  'set_pump_power': 'Задать питание насоса',
  'set_enabled': 'Включить или выключить реле',
  'restart': 'Перезапустить реле после перегрузки',
  'triage': 'Восстановить рубильник АПЦ',
};
