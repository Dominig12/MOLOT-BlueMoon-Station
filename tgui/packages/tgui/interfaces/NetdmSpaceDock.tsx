import { KeyboardEvent, ReactNode, useId } from 'react';

import { Icon } from '../components';

const TABS = [
  { id: 'node', icon: 'project-diagram', label: 'Карта' },
  { id: 'netrun', icon: 'satellite-dish', label: 'NETRUN' },
  { id: 'route', icon: 'route', label: 'Маршруты' },
  { id: 'activity', icon: 'stream', label: 'События' },
  { id: 'operator', icon: 'user-astronaut', label: 'Оператор' },
  { id: 'chat', icon: 'comments', label: 'Чат' },
  { id: 'terminal', icon: 'terminal', label: 'Терминал' },
] as const;

export type SpaceTab = typeof TABS[number]['id'];

export const NetdmSpaceDock = ({ tab, onTab, title, unread, routeActive, activityActive, terminal, tabs, children }: {
  tab: SpaceTab;
  onTab: (tab: SpaceTab) => void;
  title?: string;
  unread: number;
  routeActive: boolean;
  activityActive: boolean;
  terminal: ReactNode;
  /** Panels the current payload can actually use. Omitted means every panel (a hand-made test screen). */
  tabs?: readonly SpaceTab[];
  children: ReactNode;
}) => {
  const id = useId();
  const shown = tabs ? TABS.filter(entry => tabs.includes(entry.id)) : TABS;
  // A hidden panel cannot stay selected: the rail and the roving focus must only see what is rendered.
  const current = shown.some(entry => entry.id === tab) ? tab : shown[0]?.id;
  const handleKey = (event: KeyboardEvent<HTMLButtonElement>, index: number) => {
    const next = {
      ArrowDown: (index + 1) % shown.length,
      ArrowUp: (index + shown.length - 1) % shown.length,
      Home: 0,
      End: shown.length - 1,
    }[event.key];
    if (next === undefined || !shown[next]) return;
    event.preventDefault();
    event.stopPropagation();
    event.currentTarget.parentElement?.querySelectorAll('button')[next]?.focus();
    onTab(shown[next].id);
  };
  return (
    <div className="NetdmDock" data-tab={current}>
      <div className="NetdmDock__rail" role="tablist" aria-label="Панели сети" aria-orientation="vertical">
        {shown.map((item, index) => {
          const unreadChat = item.id === 'chat' && unread > 0;
          const label = unreadChat ? `Чат, непрочитанных сообщений ${unread}` : item.label;
          return (
            <button key={item.id} id={`${id}-${item.id}-tab`} type="button" role="tab"
              className="NetdmDock__tab" data-tab={item.id} aria-label={label}
              aria-controls={`${id}-${item.id}-panel`} aria-selected={current === item.id}
              tabIndex={current === item.id ? 0 : -1} title={label}
              onClick={() => onTab(item.id)} onKeyDown={event => handleKey(event, index)}>
              <Icon name={item.icon} />
              <span className="NetdmDock__tabLabel" aria-hidden="true">{item.label}</span>
              {unreadChat && (
                <span aria-hidden="true" className="NetdmDock__unread">{unread > 99 ? '99+' : unread}</span>
              )}
              {((item.id === 'route' && routeActive) || (item.id === 'activity' && activityActive)) && (
                <span aria-hidden="true" className="NetdmDock__routeDot" />
              )}
            </button>
          );
        })}
      </div>
      {shown.map(item => (
        <section key={item.id} id={`${id}-${item.id}-panel`} role="tabpanel"
          aria-labelledby={`${id}-${item.id}-tab`} hidden={item.id !== current} tabIndex={0}
          className="NetdmDock__panel" data-panel={item.id}>
          {(item.id === current || (item.id === 'terminal' && !!terminal)) && (
            <>
              {item.id !== 'terminal' && (
                <header className="NetdmDock__header">
                  <h2>{title || item.label}</h2>
                </header>
              )}
              <div className={`NetdmDock__body NetdmDock__body--${item.id}`}>
                {item.id === 'terminal' ? terminal : children}
              </div>
            </>
          )}
        </section>
      ))}
    </div>
  );
};
