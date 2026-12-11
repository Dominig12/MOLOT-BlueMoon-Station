import { useId, useState } from 'react';

import { Box, Button, NoticeBox } from '../components';
import { DeliveryStatus, deliveryReason } from './NetdmDelivery';
import { DeviceEntry, DeviceRecord } from './NetdmDeviceState';
import {
  actionFields,
  actionLabel,
  argumentError,
  invocationLine,
  isReadAction,
  latestApiReply,
  safeServiceIdentifier,
  serviceActions,
  ServiceField,
  serviceFieldGuide,
  serviceWorkflow,
} from './NetdmServiceSchema';
import {
  stationControlCommands, stationDeviceCommand, stationDeviceLabels, stationDeviceReasons, stationDeviceServices,
} from './station-device-labels.g';

type Props = {
  instance: string;
  type: string;
  entries: DeviceEntry[];
  onCommand: (line: string) => void;
  disabled?: boolean;
  stationControls?: boolean;
  canQueryJobs?: boolean;
  worldTime?: number;
  stale?: boolean;
};

// Hand-written entries are the older fabricator/relay fields. Catalog entries are scoped by
// service type, so the same field can mean different things on different machines.
const equipmentLabels: Partial<Record<string, string>> = {
  sampledAt: 'Время замера',
  busy: 'Занят',
  enabled: 'Реле включено',
  operational: 'Реле работает',
  overloaded: 'Перегрузка реле',
  networkAvailable: 'Сеть NTNet доступна',
  reason: 'Состояние оборудования',
};
const equipmentLabel = (type: string, field: string): string =>
  stationDeviceLabels[type]?.[field] ?? equipmentLabels[field] ?? field.replace(/_/g, ' ');

const equipmentReasons: Partial<Record<string, string>> = {
  ready: 'Готово к работе',
  busy: 'Занят',
  console_missing: 'Нет подключённой консоли',
  storage_unavailable: 'Хранилище материалов недоступно',
  materials_on_hold: 'Выдача материалов приостановлена',
  relay_disabled: 'Реле отключено',
  relay_overloaded: 'Реле перегружено',
  ...stationDeviceReasons,
};

const equipmentValue = (type: string, field: DeviceRecord, worldTime?: number) => {
  if (field.name === 'sampledAt') {
    const sampledAt = Number(field.value);
    if (worldTime !== undefined && field.value && Number.isFinite(sampledAt)) {
      return `${Math.max(0, Math.floor((worldTime - sampledAt) / 10))} с назад`;
    }
    return `${field.value} дс от начала раунда`;
  }
  if (field.name === 'reason') return equipmentReasons[field.value] ?? field.value;
  if (field.value === 'true') return 'Да';
  if (field.value === 'false') return 'Нет';
  return field.value;
};

const initialValue = (field: ServiceField) =>
  field.required && field.type === 'enum' && field.choices.length === 1 ? field.choices[0] : '';

const ActionField = ({
  request, field, value, disabled, onChange,
}: { request: string; field: ServiceField; value: string; disabled: boolean; onChange: (value: string) => void }) => {
  const id = useId();
  const error = argumentError(field, value);
  const guide = serviceFieldGuide(request, field.name);
  const label = guide?.label ?? field.name.replace(/_/g, ' ');
  const options = field.type === 'boolean' ? ['true', 'false'] : field.type === 'enum' ? field.choices : null;
  const hint = guide?.hint ?? (
    field.maxLength !== null ? `До ${Math.min(field.maxLength, 256)} символов.`
      : field.min !== null && field.max !== null ? `От ${field.min} до ${field.max}.` : ''
  );
  const description = options && !options.length ? 'В схеме нет доступных вариантов. Обновите список команд.' : hint;
  const optionLabel = (option: string) => guide?.labels?.[option]
    ?? (field.type === 'boolean' ? option === 'true' ? 'Да' : 'Нет' : option);
  return (
    <div className="NetdmServiceExplorer__formField">
      <label className="NetdmServiceExplorer__formLabel" htmlFor={id}>
        {label}{field.required && <span aria-hidden="true"> *</span>}
      </label>
      {options ? (
        <select id={id} value={value} disabled={disabled || !options.length} required={field.required}
          aria-describedby={description ? `${id}-hint` : undefined}
          onChange={event => onChange(event.currentTarget.value)}>
          <option value="" disabled={field.required}>{field.required ? 'Выберите значение' : 'Не указывать'}</option>
          {options.map(option => <option key={option} value={option}>{optionLabel(option)}</option>)}
        </select>
      ) : (
        <input
          id={id}
          disabled={disabled}
          required={field.required}
          aria-describedby={description ? `${id}-hint` : undefined}
          aria-invalid={!!value && !!error}
          inputMode={field.type === 'integer' || field.type === 'number' ? 'decimal' : undefined}
          maxLength={Math.min(field.maxLength ?? 128, 256)}
          value={value}
          onChange={event => onChange(event.currentTarget.value)}
        />
      )}
      {!!description && <small id={`${id}-hint`} className="NetdmServiceExplorer__fieldHint">{description}</small>}
      {!!value && !!error && <Box color="bad">{error}</Box>}
    </div>
  );
};

const deliveredReply = (entries: DeviceEntry[], request: DeviceEntry) => {
  const operation = request.delivery?.operation;
  if (request.delivery?.state !== 'delivered' || !operation || !/^[1-9][0-9]{0,18}$/.test(operation)) {
    return undefined;
  }
  return latestApiReply(entries.filter(entry => entry.id > request.id), `result ${operation}`);
};

const latestInvocation = (entries: DeviceEntry[], instance: string, command: string) => {
  const invocation = `invoke ${instance} ${command}`;
  return [...entries].reverse().find(entry => entry.line === invocation || entry.line.startsWith(`${invocation} `));
};

const isSending = (entry?: DeviceEntry) => !!entry?.pending || entry?.delivery?.state === 'queued';

const PreviousSample = ({ request, entries, type, worldTime }: {
  request?: DeviceEntry;
  entries: DeviceEntry[];
  type: string;
  worldTime?: number;
}) => {
  if (!request) return null;
  const currentReply = deliveredReply(entries, request);
  if (currentReply?.status === 'ok' && !currentReply.pending && currentReply.records.length) return null;

  for (const attempt of [...entries].reverse()) {
    if (attempt.id >= request.id || attempt.line !== request.line) continue;
    const reply = deliveredReply(entries, attempt);
    if (reply?.status !== 'ok' || reply.pending) continue;
    const sample = reply.records[0];
    if (!sample?.some(field => field.name === 'sampledAt')) continue;

    return (
      <div className="NetdmServiceExplorer__actionResult">
        <Box color="average">Предыдущий подтверждённый замер</Box>
        <dl className="NetdmDeliveryActivity__fields">
          {sample.map(field => (
            <div key={field.name}>
              <dt>{equipmentLabel(type, field.name)}</dt>
              <dd>{equipmentValue(type, field, worldTime)}</dd>
            </div>
          ))}
        </dl>
      </div>
    );
  }
  return null;
};

const ActionResult = ({ entry, entries, onCommand, type, equipment, worldTime, stale, canQueryJobs, disabled }: {
  entry?: DeviceEntry;
  entries: DeviceEntry[];
  onCommand: (line: string) => void;
  type: string;
  equipment: boolean;
  worldTime?: number;
  stale: boolean;
  canQueryJobs: boolean;
  disabled: boolean;
}) => {
  if (!entry) return null;
  const value = (field: string) => entry.records.flatMap(row => row)
    .find(item => item.name === field)?.value;
  const status = value('status') ?? entry.status;
  const operation = value('operation');
  const sent = entry.status === 'ok' && status === 'sent';
  const started = !!entry.pending;
  const failed = !started && !sent && status !== 'ok';
  if (entry.delivery) {
    const operation = entry.delivery.operation;
    const resultLine = /^[1-9][0-9]{0,18}$/.test(operation) ? `result ${operation}` : null;
    const reply = deliveredReply(entries, entry);
    const hasPayload = reply?.status === 'ok' && !!reply.records.length && !reply.pending;
    return (
      <div className="NetdmServiceExplorer__actionResult" data-state={entry.delivery.state} role="status">
        <DeliveryStatus delivery={entry.delivery} />
        {entry.delivery.state === 'delivered' && resultLine && !hasPayload && (
          <Button icon="list-alt" disabled={disabled || !!reply?.pending} onClick={() => onCommand(resultLine)}>
            {reply?.pending ? 'Загружаем ответ…' : reply ? 'Запросить ответ снова' : 'Показать ответ'}
          </Button>
        )}
        {reply && !reply.pending && (hasPayload ? (
          <>
            {equipment && stale && <Box color="average">Последний замер устарел.</Box>}
            <dl className="NetdmDeliveryActivity__fields">
              {reply.records[0].map(field => (
                <div key={field.name}>
                  <dt>{equipment ? equipmentLabel(type, field.name) : field.name}</dt>
                  <dd>{equipment ? equipmentValue(type, field, worldTime) : field.value}</dd>
                </div>
              ))}
            </dl>
          </>
        ) : <Box color="label">{reply.error ? deliveryReason(reply.error) : 'Содержимое ответа недоступно.'}</Box>)}
      </div>
    );
  }
  return (
    <div className="NetdmServiceExplorer__actionResult" data-state={failed ? 'rejected' : 'queued'} role="status">
      {started ? 'Отправляем запрос…'
        : sent ? 'Сеть приняла запрос. Ждём устройство.'
          : failed ? 'Запрос не выполнен'
            : 'Ответ получен. Подробности в журнале.'}
      {failed && <Box color="label">{deliveryReason(entry.error || status || 'no_answer')}</Box>}
      {canQueryJobs && sent && operation && /^[1-9][0-9]{0,17}$/.test(operation) && (
        <Button icon="tasks" content="Проверить выполнение" disabled={disabled}
          onClick={() => onCommand(`jobs | where operation -eq "${operation}"`)} />
      )}
    </div>
  );
};

/**
 * Progressive, schema-backed control surface.
 * 1) Player requests command catalogue (no network side-effect from mounting this UI).
 * 2) Player chooses a command and receives its authoritative argument schema.
 * 3) Player enters validated values; dangerous actions require confirmation.
 * The caller submits the service request from its current terminal or NETRUN session.
 */
export const NetdmServiceActions = ({
  instance, type, entries, onCommand, disabled = false, stationControls = false, canQueryJobs = true, worldTime, stale = false,
}: Props) => {
  const [open, setOpen] = useState(false);
  const [selected, setSelected] = useState<string | null>(null);
  const [values, setValues] = useState<Record<string, string>>({});
  const catalogueLine = `api ${type}`;
  const catalogue = latestApiReply(entries, catalogueLine);
  const discovered = serviceActions(catalogue, type).map(action => ({ ...action, workflow: serviceWorkflow(type, action) }));
  const workflows = new Set(discovered.flatMap(({ workflow }) => workflow ? [workflow] : []));
  const diagnosticLine = stationDeviceServices.has(type) && safeServiceIdentifier(instance)
    ? `invoke ${instance} ${stationDeviceCommand}` : null;
  const actions = discovered.filter(action => !action.workflow
    && !(diagnosticLine && action.command === stationDeviceCommand)).slice(0, 16);
  const chosen = actions.find(action => action.command === selected) ?? null;
  const requiresStationTerminal = !!chosen && stationControlCommands.has(`${type}/${chosen.command}`) && !stationControls;
  const schemaLine = chosen ? `api ${type} ${chosen.command}` : '';
  const schema = chosen ? latestApiReply(entries, schemaLine) : undefined;
  const fields = chosen && schema ? actionFields(schema, type, chosen.command) : [];
  const formValues = Object.fromEntries(fields.map(field => [field.name, values[field.name] ?? initialValue(field)]));
  const line = chosen && schema?.status === 'ok' && !schema.pending
    ? invocationLine(instance, chosen.command, fields, formValues) : null;
  const latestDiagnostic = diagnosticLine ? latestApiReply(entries, diagnosticLine) : undefined;
  const lastExecution = chosen ? latestInvocation(entries, instance, chosen.command) : undefined;
  const submitting = line ? isSending(latestApiReply(entries, line)) : false;
  const equipment = stationDeviceServices.has(type) || type === 'machine.fabricator' || type === 'ntnet.relay';

  const toggle = () => {
    if (!open && !catalogue && !disabled) onCommand(catalogueLine);
    setOpen(!open);
  };
  const choose = (command: string) => {
    setSelected(command);
    setValues({});
    // Re-read metadata at explicit selection; no controls are generated from guesses.
    if (!disabled) onCommand(`api ${type} ${command}`);
  };

  return (
    <div className="NetdmServiceExplorer__actionsSection">
      <div className="NetdmServiceExplorer__toolbar">
        {diagnosticLine && (
          <Button icon="search" content="Проверить состояние" disabled={disabled || isSending(latestDiagnostic)}
            onClick={() => onCommand(diagnosticLine)} />
        )}
        <Button icon={open ? 'chevron-up' : 'sliders-h'}
          content={open ? 'Скрыть действия' : 'Доступные действия'} selected={open} aria-expanded={open}
          onClick={toggle} />
      </div>
      {diagnosticLine && (
        <>
          <ActionResult entry={latestDiagnostic} entries={entries} onCommand={onCommand} type={type}
            equipment worldTime={worldTime} stale={stale} canQueryJobs={canQueryJobs} disabled={disabled} />
          <PreviousSample request={latestDiagnostic} entries={entries} type={type} worldTime={worldTime} />
        </>
      )}
      {open && (
        <div className="NetdmServiceExplorer__actionsExplorer">
          {disabled && !catalogue ? (
            <div className="NetdmServiceExplorer__minor">
              Сервис сейчас недоступен.
            </div>
          ) : !catalogue || catalogue.pending ? (
            <div className="NetdmServiceExplorer__minor">Запрашиваем список команд через сеть…</div>
          ) : catalogue.status !== 'ok' ? (
            <NoticeBox warning>
              Список действий пока недоступен.
              <Button icon="redo" content="Повторить" disabled={disabled} onClick={() => onCommand(catalogueLine)} />
            </NoticeBox>
          ) : actions.length === 0 && workflows.size === 0 ? (
            <div className="NetdmServiceExplorer__minor">
              {diagnosticLine ? 'Других команд у сервиса нет.' : 'Для этого сервиса нет доступных команд.'}
              <Button icon="sync" disabled={disabled} content="Обновить список" onClick={() => onCommand(catalogueLine)} />
            </div>
          ) : (
            <>
              <Box mt={0.5}>
                <Button icon="sync" disabled={disabled} content="Обновить список"
                  onClick={() => onCommand(catalogueLine)} />
              </Box>
              <div className="NetdmServiceExplorer__actionChoices">
                {actions.map(action => (
                  <Button key={action.command} content={actionLabel(action.command)}
                    selected={selected === action.command}
                    disabled={disabled}
                    onClick={() => choose(action.command)} />
                ))}
              </div>
              {[...workflows].map(workflow => (
                <div key={workflow} className="NetdmServiceExplorer__minor">{workflow}</div>
              ))}
              {!!chosen && (
                <div className="NetdmServiceExplorer__actionForm">
                  {!schema || schema.pending ? (
                    <div className="NetdmServiceExplorer__minor">Получаем параметры команды…</div>
                  ) : schema.status !== 'ok' ? (
                    <NoticeBox warning>
                      Не удалось получить параметры.
                      <Button icon="redo" disabled={disabled} content="Повторить" onClick={() => onCommand(schemaLine)} />
                    </NoticeBox>
                  ) : (
                    <>
                      {fields.map(field => (
                        <ActionField key={field.name} request={chosen.request} field={field} disabled={disabled}
                          value={formValues[field.name]}
                          onChange={next => setValues(previous => ({
                            ...previous, [field.name]: next,
                          }))} />
                      ))}
                      {requiresStationTerminal && (
                        <Box color="label">Для этой команды нужен стационарный терминал.</Box>
                      )}
                      {isReadAction(chosen.command) ? (
                        <Button icon="search" content="Отправить запрос"
                          disabled={disabled || !line || submitting}
                          onClick={() => line && onCommand(line)} />
                      ) : (
                        <Button.Confirm icon="exclamation-triangle" color="average"
                          content="Отправить команду"
                          confirmContent="Подтвердить сетевую команду?"
                          disabled={requiresStationTerminal || disabled || !line || submitting}
                          onClick={() => line && onCommand(line)} />
                      )}
                      {lastExecution && (
                        <div className="NetdmServiceExplorer__receipt">
                          <div className="NetdmServiceExplorer__sectionLabel">Последний запрос</div>
                          <ActionResult entry={lastExecution} entries={entries} onCommand={onCommand} type={type}
                            equipment={equipment} worldTime={worldTime} stale={stale} canQueryJobs={canQueryJobs}
                            disabled={disabled} />
                          {equipment && <PreviousSample request={lastExecution} entries={entries}
                            type={type} worldTime={worldTime} />}
                        </div>
                      )}
                    </>
                  )}
                </div>
              )}
            </>
          )}
        </div>
      )}
    </div>
  );
};
