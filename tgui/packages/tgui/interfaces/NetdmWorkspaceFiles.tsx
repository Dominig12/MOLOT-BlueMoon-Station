import { createUuid } from 'common/uuid';
import { useEffect, useState } from 'react';

import { Button, Icon } from '../components';
import type { NetdmTerminalData } from './NetdmTerminal';

type Props = {
  active: boolean;
  disk: NetdmTerminalData['disk'];
  reply: NetdmTerminalData['loadedScript'];
  source: string;
  canSave: boolean;
  onOpenDraft: () => void;
  onLoadDisk: (request: string) => void;
  onLoaded: (source: string) => void;
  onSaveDisk: () => void;
  onRunDisk: () => void;
};

const SCRIPT_FILE = 'netdm.NDS1';

export const NetdmWorkspaceFiles = ({
  active, disk, reply, source, canSave, onOpenDraft, onLoadDisk, onLoaded, onSaveDisk, onRunDisk,
}: Props) => {
  const [diskLocation, setDiskLocation] = useState<string | null>(null);
  const [filter, setFilter] = useState('');
  const [load, setLoad] = useState<{ request: string; disk: string; file: string } | null>(null);
  const selectedDisk = disk && disk.id === diskLocation ? disk : null;
  const diskIdentity = disk ? `${disk.id}/${disk.file}` : 'no-disk';
  const file = selectedDisk ? (selectedDisk.file ? SCRIPT_FILE : null) : 'Черновик';
  const icon = selectedDisk ? 'file-code' : 'pen';
  const matches = file?.toLocaleLowerCase().includes(filter.trim().toLocaleLowerCase());

  useEffect(() => {
    if (!load) return;
    if (!active || selectedDisk?.id !== load.disk || selectedDisk?.file !== load.file) {
      setLoad(null);
    } else if (reply?.request === load.request) {
      setLoad(null);
      if (typeof reply.source === 'string') onLoaded(reply.source);
    }
  }, [active, selectedDisk?.id, selectedDisk?.file, reply, load, onLoaded]);

  const openDisk = () => {
    if (!selectedDisk?.file) return;
    const request = createUuid();
    setLoad({ request, disk: selectedDisk.id, file: selectedDisk.file });
    onLoadDisk(request);
  };

  const selectLocation = (id: string | null) => {
    setDiskLocation(id);
    setFilter('');
  };

  return (
    <div className="NetdmTools__layout NetdmToolsFiles">
      <nav className="NetdmTools__panel NetdmToolsFiles__locations" aria-label="Расположения файлов">
        <h3 className="NetdmTools__eyebrow">Расположения</h3>
        <button type="button" className="NetdmToolsFiles__location" aria-pressed={!selectedDisk}
          onClick={() => selectLocation(null)}>
          <Icon name="pen" aria-hidden="true" /> Черновик
        </button>
        {disk ? (
          <button type="button" className="NetdmToolsFiles__location" aria-pressed={!!selectedDisk}
            onClick={() => selectLocation(disk.id)}>
            <Icon name="hdd" aria-hidden="true" /> {disk.name}
          </button>
        ) : <p className="NetdmToolsFiles__empty">Возьмите Data Disk в руку.</p>}
      </nav>
      <section className="NetdmTools__panel NetdmToolsFiles__listing" aria-label="Список файлов">
        <h3 className="NetdmTools__eyebrow">Файлы</h3>
        <label className="NetdmToolsFiles__filter">
          <Icon name="search" aria-hidden="true" />
          <input type="search" value={filter} aria-label="Фильтр файлов" placeholder="Поиск по имени"
            onChange={event => setFilter(event.currentTarget.value)} />
        </label>
        {file && matches ? (
          <div className="NetdmToolsFiles__entry" aria-current="true">
            <Icon name={icon} aria-hidden="true" />
            <strong>{file}</strong>
          </div>
        ) : (
          <p className="NetdmToolsFiles__empty">{file ? 'Совпадений нет.' : 'На диске пока нет скрипта.'}</p>
        )}
      </section>
      <section className="NetdmTools__panel NetdmTools__inspector NetdmToolsFiles__inspector"
        aria-label="Сведения о файле" key={`${selectedDisk ? 'disk' : 'draft'}/${diskIdentity}`}>
        <h3 className="NetdmTools__eyebrow">Сведения</h3>
        <div className="NetdmToolsFiles__title" data-draft={!selectedDisk}>
          <Icon name={file ? icon : 'hdd'} aria-hidden="true" />
          <strong>{file || selectedDisk?.name}</strong>
        </div>
        {!selectedDisk && (
          <dl className="NetdmToolsFiles__details">
            <dt>Символы</dt>
            <dd>{source.length}</dd>
          </dl>
        )}
        {!selectedDisk && source.trim() && (
          <pre className="NetdmToolsFiles__preview">{source.split('\n').slice(0, 7).join('\n')}</pre>
        )}
        <div className="NetdmTools__actions">
          {!selectedDisk && (
            <Button className="NetdmToolsFiles__primary" icon="pen" content="Открыть редактор" onClick={onOpenDraft} />
          )}
          {selectedDisk?.file && (
            <>
              {source.trim() ? (
                <Button.Confirm className="NetdmToolsFiles__primary" icon="folder-open"
                  content="В редактор" confirmContent="Заменить текст редактора?" onClick={openDisk} />
              ) : (
                <Button className="NetdmToolsFiles__primary" icon="folder-open" content="В редактор" onClick={openDisk} />
              )}
              <Button icon="play" content="Запустить с диска" onClick={onRunDisk} />
            </>
          )}
          {disk && (disk.file ? (
            <Button.Confirm icon="save" content="Перезаписать" confirmContent={`Перезаписать ${SCRIPT_FILE}?`}
              disabled={!canSave} onClick={onSaveDisk} />
          ) : (
            <Button className={selectedDisk ? 'NetdmToolsFiles__primary' : undefined} icon="save"
              content="Сохранить на диск" disabled={!canSave} onClick={onSaveDisk} />
          ))}
        </div>
        {load && <p className="NetdmToolsFiles__empty" role="status">Ожидание файла с диска…</p>}
      </section>
    </div>
  );
};
