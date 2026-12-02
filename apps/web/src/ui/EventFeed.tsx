import { useState } from 'react';
import type { Command, GameEvent, Prayer } from '@genesis/contracts';
import type { GameStore } from '../game/store.js';
import type { UiState } from '../game/types.js';
import { Icon } from './icons.js';
import type { IconName } from '../game/tools.js';
import { timeLabel } from './format.js';

function eventIcon(type: string): IconName {
  if (type.startsWith('prayer')) return 'prayer';
  if (type.startsWith('divine')) return 'spark';
  if (type.startsWith('fire')) return 'fire';
  if (type.startsWith('weather')) return 'rain';
  if (type.startsWith('economy') || type.startsWith('policy')) return 'market';
  if (type.startsWith('social')) return 'heart';
  if (type.startsWith('work')) return 'wood';
  if (type.startsWith('ai')) return 'mind';
  if (type.startsWith('world')) return 'sun';
  if (type.startsWith('environment')) return 'sun';
  return 'message';
}

function eventTone(event: GameEvent): string {
  if (event.type.startsWith('prayer')) return 'prayer';
  if (event.type.startsWith('fire') || event.type.startsWith('divine:curse')) return 'danger';
  if (event.type.startsWith('divine')) return 'gold';
  if (event.importance >= 4) return 'gold';
  if (event.type.startsWith('social')) return 'good';
  return '';
}

function prayerCommand(prayerId: string, response: 'grant' | 'deny' | 'ignore'): Command {
  const cryptoApi = globalThis.crypto;
  const id =
    cryptoApi && typeof cryptoApi.randomUUID === 'function'
      ? `ui_${cryptoApi.randomUUID()}`
      : `ui_${Date.now()}`;
  return { commandId: id, source: 'player', type: 'respondPrayer', prayerId, response };
}

function focusEvent(store: GameStore, ui: UiState, event: GameEvent): void {
  if (event.location) store.focus(event.location);
  const character = event.participants.find((id) => id.startsWith('char_'));
  if (character) store.selectCharacter(character);
}

export function PrayerDock({ store, ui }: { store: GameStore; ui: UiState }) {
  const prayers = ui.state.prayers.filter((prayer) => prayer.status === 'open').slice(0, 3);
  if (prayers.length === 0) return null;
  return (
    <div className="prayer-dock">
      {prayers.map((prayer) => {
        const character = ui.state.characters.find((candidate) => candidate.id === prayer.characterId);
        return (
          <div className="prayer-card panel" key={prayer.id}>
            <div className="prayer-top">
              <Icon name="prayer" size={16} />
              <strong>{character?.name ?? 'A villager'}</strong>
              <span className="tag">{prayer.kind}</span>
            </div>
            <p>{prayer.reason}</p>
            <div className="prayer-actions">
              <button
                className="btn tiny gold"
                onClick={() => {
                  void store.execute([prayerCommand(prayer.id, 'grant')]);
                  if (character) store.selectCharacter(character.id);
                }}
              >
                Answer
              </button>
              <button
                className="btn tiny ghost"
                onClick={() => void store.execute([prayerCommand(prayer.id, 'deny')])}
              >
                Deny
              </button>
              <button
                className="btn tiny ghost"
                onClick={() => void store.execute([prayerCommand(prayer.id, 'ignore')])}
              >
                Ignore
              </button>
            </div>
          </div>
        );
      })}
    </div>
  );
}

export function EventFeed({ store, ui }: { store: GameStore; ui: UiState }) {
  const latest = ui.state.events.slice(-4).reverse();
  const openPrayers = ui.state.prayers.filter((prayer) => prayer.status === 'open').length;
  return (
    <section className="panel feed">
      <div className="feed-head">
        <span className="feed-title">
          <Icon name="spark" size={14} /> Chronicle
        </span>
        <span className="muted">{ui.state.events.length} remembered</span>
        <button className="btn tiny ghost" onClick={() => store.openPanel('history')}>
          Open chronicle
        </button>
      </div>
      <div className="feed-lines">
        {latest.length === 0 && <span className="muted">The village is still waking.</span>}
        {latest.map((event) => (
          <button
            key={event.id}
            className={`event-line ${eventTone(event)}`}
            onClick={() => focusEvent(store, ui, event)}
            title={event.message}
          >
            <Icon name={eventIcon(event.type)} size={14} />
            <span className="event-time">{timeLabel(event.tick)}</span>
            <span className="event-text">{event.message}</span>
          </button>
        ))}
      </div>
      <div className="feed-foot">
        <span className="muted">
          {openPrayers > 0 ? `${openPrayers} prayers wait at the shrine` : 'No unanswered prayers'}
        </span>
        <button className="btn tiny" onClick={() => store.openPanel('console')}>
          <Icon name="message" size={13} /> Divine voice
        </button>
      </div>
    </section>
  );
}

export function HistoryModal({ store, ui }: { store: GameStore; ui: UiState }) {
  const [tab, setTab] = useState<'events' | 'prayers'>('events');
  const [importance, setImportance] = useState(2);
  const [selectedId, setSelectedId] = useState<number | null>(null);
  if (!ui.showHistory) return null;
  const events = ui.state.events
    .filter((event) => event.importance >= importance)
    .slice(-160)
    .reverse();
  const selected = selectedId === null ? null : ui.state.events.find((event) => event.id === selectedId);
  const causes = selected
    ? selected.causes
        .map((id) => ui.state.events.find((event) => event.id === id))
        .filter((event): event is GameEvent => !!event)
    : [];
  return (
    <div className="modal-backdrop" role="presentation" onClick={() => store.openPanel(null)}>
      <div className="modal history-modal" role="dialog" aria-modal="true" onClick={(event) => event.stopPropagation()}>
        <div className="modal-head">
          <div className="modal-title">
            <Icon name="prayer" size={18} />
            <h2>Chronicle of {ui.state.settlementName}</h2>
          </div>
          <button className="icon-btn" onClick={() => store.openPanel(null)} title="Close">
            <Icon name="close" size={16} />
          </button>
        </div>
        <div className="tabs">
          <button className={tab === 'events' ? 'active' : ''} onClick={() => setTab('events')}>
            Events
          </button>
          <button className={tab === 'prayers' ? 'active' : ''} onClick={() => setTab('prayers')}>
            Prayers ({ui.state.prayers.filter((prayer) => prayer.status === 'open').length})
          </button>
          {tab === 'events' && (
            <label className="importance-filter">
              Min importance {importance}
              <input
                type="range"
                min={1}
                max={5}
                value={importance}
                onChange={(event) => setImportance(Number(event.target.value))}
              />
            </label>
          )}
        </div>
        {tab === 'events' ? (
          <>
            <div className="voice-panel">
              <div className="voice-head">
                <span>
                  <Icon name="spark" size={15} /> The village’s telling
                </span>
                <button
                  className="btn tiny ghost"
                  onClick={() => void store.generateChronicle()}
                  disabled={ui.chroniclePending}
                >
                  {ui.chroniclePending ? 'Listening…' : ui.chronicle ? 'Tell it again' : 'Let it speak'}
                </button>
              </div>
              {ui.chronicle ? (
                <>
                  <p className="voice-text">{ui.chronicle.text}</p>
                  <div className="evidence">
                    {ui.chronicle.evidenceIds.map((id) => {
                      const event = ui.state.events.find((candidate) => candidate.id === id);
                      return event ? (
                        <button key={id} className="chip" onClick={() => setSelectedId(id)}>
                          {timeLabel(event.tick)} · {event.type}
                        </button>
                      ) : null;
                    })}
                  </div>
                </>
              ) : (
                <p className="muted small">
                  Ask the village how it remembers the day. It speaks only from public events.
                </p>
              )}
            </div>
            <div className="history-body">
            <div className="history-list">
              {events.map((event) => (
                <button
                  key={event.id}
                  className={`history-event ${eventTone(event)} ${selectedId === event.id ? 'selected' : ''}`}
                  onClick={() => {
                    setSelectedId(event.id);
                    if (event.location) store.focus(event.location);
                  }}
                >
                  <span className="event-time">{timeLabel(event.tick)}</span>
                  <Icon name={eventIcon(event.type)} size={14} />
                  <span>{event.message}</span>
                  <span className="importance">i{event.importance}</span>
                </button>
              ))}
            </div>
            <aside className="history-detail">
              {selected ? (
                <>
                  <h3>{selected.type}</h3>
                  <p>{selected.message}</p>
                  <dl>
                    <dt>Tick</dt>
                    <dd>{selected.tick}</dd>
                    <dt>Visibility</dt>
                    <dd>{selected.visibility}</dd>
                    <dt>Participants</dt>
                    <dd>
                      {selected.participants
                        .map((id) => ui.state.characters.find((character) => character.id === id)?.name ?? id)
                        .join(', ') || '—'}
                    </dd>
                  </dl>
                  <h4>Causes</h4>
                  {causes.length === 0 ? (
                    <p className="muted">No earlier event is recorded as a cause.</p>
                  ) : (
                    causes.map((cause) => (
                      <button
                        key={cause.id}
                        className="cause-link"
                        onClick={() => setSelectedId(cause.id)}
                      >
                        {timeLabel(cause.tick)} · {cause.message}
                      </button>
                    ))
                  )}
                  {selected.location && (
                    <button className="btn tiny" onClick={() => store.focus(selected.location!)}>
                      Fly there
                    </button>
                  )}
                </>
              ) : (
                <p className="muted">Select an event to inspect its cause chain.</p>
              )}
            </aside>
          </div>
          </>
        ) : (
          <PrayerList store={store} ui={ui} />
        )}
      </div>
    </div>
  );
}

function PrayerList({ store, ui }: { store: GameStore; ui: UiState }) {
  const prayers = [...ui.state.prayers].sort((a, b) => b.createdTick - a.createdTick);
  if (prayers.length === 0) return <p className="muted pad">No prayers have been raised.</p>;
  return (
    <div className="prayer-list">
      {prayers.map((prayer: Prayer) => {
        const character = ui.state.characters.find((candidate) => candidate.id === prayer.characterId);
        return (
          <div className={`prayer-row ${prayer.status}`} key={prayer.id}>
            <div>
              <strong>{character?.name ?? 'Unknown'}</strong>
              <span className="tag">{prayer.kind}</span>
              <span className={`tag status ${prayer.status}`}>{prayer.status}</span>
              <p>{prayer.reason}</p>
            </div>
            <div className="prayer-actions">
              {prayer.status === 'open' && (
                <>
                  <button className="btn tiny gold" onClick={() => void store.execute([prayerCommand(prayer.id, 'grant')])}>
                    Answer
                  </button>
                  <button className="btn tiny ghost" onClick={() => void store.execute([prayerCommand(prayer.id, 'deny')])}>
                    Deny
                  </button>
                  <button className="btn tiny ghost" onClick={() => void store.execute([prayerCommand(prayer.id, 'ignore')])}>
                    Ignore
                  </button>
                </>
              )}
              {character && (
                <button className="btn tiny ghost" onClick={() => store.selectCharacter(character.id)}>
                  Inspect
                </button>
              )}
            </div>
          </div>
        );
      })}
    </div>
  );
}
