import { useMemo, useState } from 'react';
import type {
  Character,
  Goal,
  Need,
  RelationshipDimension,
  Trait
} from '@genesis/contracts';
import {
  NEED_LABELS,
  RELATIONSHIP_DIMENSIONS,
  TRAITS,
  TRAIT_LABELS
} from '@genesis/contracts';
import { STRUCTURE_DEFINITIONS } from '@genesis/content';
import { computeMetrics } from '@genesis/simulation';
import type { GameStore } from '../game/store.js';
import type { UiState } from '../game/types.js';
import { Icon } from './icons.js';
import {
  money,
  professionLabel,
  structureLabel,
  timeLabel,
  weatherLabel
} from './format.js';

function uid(): string {
  const cryptoApi = globalThis.crypto;
  if (cryptoApi && typeof cryptoApi.randomUUID === 'function') return `ui_${cryptoApi.randomUUID()}`;
  return `ui_${Date.now()}_${Math.floor(Math.random() * 1e9)}`;
}

function Bar({
  label,
  value,
  tone = 'moss',
  max = 100
}: {
  label: string;
  value: number;
  tone?: 'moss' | 'gold' | 'rose' | 'blue';
  max?: number;
}) {
  const percentage = Math.max(0, Math.min(100, (value / max) * 100));
  return (
    <div className="bar-row">
      <span className="bar-label">{label}</span>
      <div className="bar">
        <div className={`bar-fill ${tone}`} style={{ width: `${percentage}%` }} />
      </div>
      <span className="bar-value">{Math.round(value)}</span>
    </div>
  );
}

function Sparkline({ points, color = '#d8a84e' }: { points: number[]; color?: string }) {
  if (points.length < 2) return <div className="spark-empty" />;
  const max = Math.max(...points, 1);
  const min = Math.min(...points, 0);
  const range = Math.max(1, max - min);
  const coords = points
    .map((value, index) => {
      const x = (index / (points.length - 1)) * 100;
      const y = 28 - ((value - min) / range) * 26;
      return `${x.toFixed(1)},${y.toFixed(1)}`;
    })
    .join(' ');
  return (
    <svg className="spark" viewBox="0 0 100 30" preserveAspectRatio="none" aria-hidden="true">
      <polyline points={coords} fill="none" stroke={color} strokeWidth="1.6" strokeLinejoin="round" />
    </svg>
  );
}

export function Inspector({ store, ui }: { store: GameStore; ui: UiState }) {
  const character = ui.selectedCharacterId
    ? ui.state.characters.find((candidate) => candidate.id === ui.selectedCharacterId)
    : null;
  const structure = ui.selectedStructureId
    ? ui.state.structures.find((candidate) => candidate.id === ui.selectedStructureId)
    : null;
  return (
    <aside className="panel inspector">
      {character ? (
        <CharacterPanel store={store} ui={ui} character={character} />
      ) : structure ? (
        <StructurePanel store={store} ui={ui} structureId={structure.id} />
      ) : (
        <WorldPanel store={store} ui={ui} />
      )}
    </aside>
  );
}

function CharacterPanel({
  store,
  ui,
  character
}: {
  store: GameStore;
  ui: UiState;
  character: Character;
}) {
  const [editor, setEditor] = useState<'trait' | 'relation' | 'message' | null>(null);
  const [trait, setTrait] = useState<Trait>('empathy');
  const [traitValue, setTraitValue] = useState(character.traits.empathy);
  const [otherId, setOtherId] = useState('');
  const [dimension, setDimension] = useState<RelationshipDimension>('trust');
  const [relationshipValue, setRelationshipValue] = useState(50);
  const [goal, setGoal] = useState('work');
  const [mode, setMode] = useState<'influence' | 'command'>('influence');
  const [question, setQuestion] = useState('');
  const dialogue = ui.dialogue?.characterId === character.id ? ui.dialogue : null;
  const innerThought =
    ui.innerThought?.characterId === character.id ? ui.innerThought : null;
  const dreaming = character.action?.type === 'sleep';

  const actionLabel = character.action
    ? `${character.action.type}${character.action.phase === 'travel' ? ' · walking' : ''}`
    : 'idle';
  const relationships = Object.entries(character.relationships)
    .filter(([id]) => !id.startsWith('divine:'))
    .map(([id, relationship]) => ({
      id,
      name: ui.state.characters.find((candidate) => candidate.id === id)?.name ?? id,
      ...relationship
    }))
    .sort(
      (a, b) =>
        b.affection + b.trust + b.respect - (a.affection + a.trust + a.respect)
    )
    .slice(0, 6);
  const memories = [...character.memories]
    .sort((a, b) => b.importance - a.importance || b.tick - a.tick)
    .slice(0, 6);

  const bless = (): void => {
    void store.execute([
      {
        commandId: uid(),
        source: 'player',
        type: 'bless',
        targetId: character.id,
        blessing: 'heal'
      }
    ]);
  };
  const curse = (): void => {
    void store.execute(
      [
        {
          commandId: uid(),
          source: 'player',
          type: 'curse',
          targetId: character.id,
          curse: 'mood',
          durationMinutes: 360
        }
      ],
      {
        title: `Curse ${character.name}?`,
        body: 'Six hours of despair. Witnesses will grow afraid of you, and the curse leaves a mark in their memory.'
      }
    );
  };
  const applyTrait = (): void => {
    void store.execute([
      { commandId: uid(), source: 'player', type: 'setTrait', targetId: character.id, trait, value: Math.round(traitValue) }
    ]);
    setEditor(null);
  };
  const applyRelationship = (): void => {
    if (!otherId) {
      store.toast('Choose another person.', 'warn');
      return;
    }
    void store.execute([
      {
        commandId: uid(),
        source: 'player',
        type: 'setRelationship',
        fromId: character.id,
        toId: otherId,
        dimension,
        value: Math.round(relationshipValue)
      }
    ]);
    setEditor(null);
  };
  const applyMessage = (): void => {
    void store.execute([
      {
        commandId: uid(),
        source: 'player',
        type: mode === 'command' ? 'divineCommand' : 'suggestGoal',
        targetId: character.id,
        goal: goal as Goal
      }
    ]);
    setEditor(null);
  };

  return (
    <>
      <div className="inspector-head">
        <div
          className="portrait"
          style={{ ['--prof-color' as string]: professionColor(character.profession) }}
        >
          <span>
            {character.name
              .split(' ')
              .map((part) => part[0])
              .slice(0, 2)
              .join('')}
          </span>
        </div>
        <div>
          <h2>{character.name}</h2>
          <p className="muted">
            {professionLabel(character.profession)} · age {character.age} · {money(character.money)}
          </p>
          <span className={`status-chip ${character.action?.phase ?? 'idle'}`}>{actionLabel}</span>
        </div>
        <button className="icon-btn" onClick={() => store.selectCharacter(null)} title="Close">
          <Icon name="close" size={16} />
        </button>
      </div>

      {character.lastDecision && (
        <div className="reason-card">
          <span className="eyebrow">Current reasoning</span>
          <p>{character.lastDecision.reason}</p>
          <div className="trace">
            {character.lastDecision.alternatives.map((alternative) => (
              <span key={alternative.type} className="trace-chip">
                {alternative.type} {alternative.score}
              </span>
            ))}
          </div>
        </div>
      )}

      {character.plan && (
        <div className="plan-line">
          <span className="eyebrow">Intention</span>
          <p>
            {character.plan.goal}
            <span className="tag">
              {character.plan.source === 'player'
                ? 'divine nudge'
                : character.plan.source === 'procedural'
                  ? 'habit'
                  : 'their own resolve'}
            </span>
          </p>
          {character.plan.rationale && <p className="muted small">{character.plan.rationale}</p>}
        </div>
      )}

      <section>
        <h3>Needs</h3>
        <div className="bars">
          {(Object.keys(NEED_LABELS) as Need[]).map((need) => (
            <Bar
              key={need}
              label={NEED_LABELS[need]}
              value={character.needs[need]}
              tone={need === 'hunger' || need === 'health' ? 'rose' : need === 'energy' ? 'blue' : 'moss'}
            />
          ))}
        </div>
      </section>

      <section>
        <h3>Faith & fear</h3>
        <div className="bars">
          <Bar label="Belief" value={character.divine.belief} tone="gold" />
          <Bar label="Devotion" value={character.divine.devotion} tone="gold" />
          <Bar label="Gratitude" value={character.divine.gratitude} tone="gold" />
          <Bar label="Fear" value={character.divine.fear} tone="rose" />
          <Bar label="Perceived good" value={character.divine.benevolence} tone="moss" />
        </div>
      </section>

      <section>
        <h3>Powers</h3>
        <div className="action-grid">
          <button className="btn gold" onClick={bless}>
            <Icon name="bless" size={15} /> Bless
          </button>
          <button className="btn danger" onClick={curse}>
            <Icon name="curse" size={15} /> Curse
          </button>
          <button className="btn" onClick={() => setEditor(editor === 'trait' ? null : 'trait')}>
            <Icon name="mind" size={15} /> Shape mind
          </button>
          <button className="btn" onClick={() => setEditor(editor === 'relation' ? null : 'relation')}>
            <Icon name="heart" size={15} /> Bind hearts
          </button>
          <button className="btn" onClick={() => setEditor(editor === 'message' ? null : 'message')}>
            <Icon name="message" size={15} /> Divine voice
          </button>
          <button className="btn ghost" onClick={() => store.setFollow(!ui.followSelected)}>
            <Icon name="hand" size={15} /> {ui.followSelected ? 'Stop following' : 'Follow'}
          </button>
        </div>
      </section>

      {editor === 'trait' && (
        <section className="editor">
          <h3>Shape {character.name.split(' ')[0]}’s mind</h3>
          <label>
            Trait
            <select
              value={trait}
              onChange={(event) => {
                const next = event.target.value as Trait;
                setTrait(next);
                setTraitValue(character.traits[next]);
              }}
            >
              {TRAITS.map((entry) => (
                <option key={entry} value={entry}>
                  {TRAIT_LABELS[entry]}
                </option>
              ))}
            </select>
          </label>
          <label>
            Value {Math.round(traitValue)}
            <input
              type="range"
              min={0}
              max={100}
              value={traitValue}
              onChange={(event) => setTraitValue(Number(event.target.value))}
            />
          </label>
          <div className="editor-actions">
            <button className="btn tiny" onClick={() => setEditor(null)}>Cancel</button>
            <button className="btn tiny gold" onClick={applyTrait}>Apply hidden edit</button>
          </div>
        </section>
      )}

      {editor === 'relation' && (
        <section className="editor">
          <h3>How {character.name.split(' ')[0]} feels</h3>
          <label>
            Toward
            <select value={otherId} onChange={(event) => setOtherId(event.target.value)}>
              <option value="">Choose a person…</option>
              {ui.state.characters
                .filter((candidate) => candidate.id !== character.id)
                .map((candidate) => (
                  <option key={candidate.id} value={candidate.id}>
                    {candidate.name}
                  </option>
                ))}
            </select>
          </label>
          <label>
            Dimension
            <select
              value={dimension}
              onChange={(event) => setDimension(event.target.value as RelationshipDimension)}
            >
              {RELATIONSHIP_DIMENSIONS.map((entry) => (
                <option key={entry} value={entry}>{entry}</option>
              ))}
            </select>
          </label>
          <label>
            Value {Math.round(relationshipValue)}
            <input
              type="range"
              min={0}
              max={100}
              value={relationshipValue}
              onChange={(event) => setRelationshipValue(Number(event.target.value))}
            />
          </label>
          <div className="editor-actions">
            <button className="btn tiny" onClick={() => setEditor(null)}>Cancel</button>
            <button className="btn tiny gold" onClick={applyRelationship}>Apply hidden edit</button>
          </div>
        </section>
      )}

      {editor === 'message' && (
        <section className="editor">
          <h3>Speak to {character.name.split(' ')[0]}</h3>
          <label>
            Goal
            <select value={goal} onChange={(event) => setGoal(event.target.value)}>
              {['work', 'trade', 'socialize', 'pray', 'save', 'share', 'explore'].map((entry) => (
                <option key={entry} value={entry}>{entry}</option>
              ))}
            </select>
          </label>
          <label>
            Mode
            <select
              value={mode}
              onChange={(event) => setMode(event.target.value as 'influence' | 'command')}
            >
              <option value="influence">Influence — may be refused</option>
              <option value="command">Command — pressure, fear</option>
            </select>
          </label>
          <div className="editor-actions">
            <button className="btn tiny" onClick={() => setEditor(null)}>Cancel</button>
            <button className="btn tiny gold" onClick={applyMessage}>Speak</button>
          </div>
        </section>
      )}

      <section>
        <h3>Talk</h3>
        <div className="talk">
          <input
            value={question}
            placeholder={`Ask ${character.name.split(' ')[0]} something…`}
            onChange={(event) => setQuestion(event.target.value)}
            onKeyDown={(event) => {
              if (event.key === 'Enter' && question.trim()) {
                void store.talk(character.id, question.trim());
                setQuestion('');
              }
            }}
          />
          <button
            className="btn tiny gold"
            disabled={!question.trim()}
            onClick={() => {
              void store.talk(character.id, question.trim());
              setQuestion('');
            }}
          >
            Speak
          </button>
        </div>
        <button
          className="btn tiny ghost listen-btn"
          onClick={() => void store.innerVoice(character.id)}
          disabled={innerThought?.pending}
        >
          <Icon name="spark" size={13} />
          {innerThought?.pending
            ? 'Leaning closer…'
            : dreaming
              ? 'What are they dreaming?'
              : 'What is on their mind?'}
        </button>
        {dialogue && (
          <div className="dialogue">
            {dialogue.pending ? <span className="muted">Listening…</span> : <p>“{dialogue.reply}”</p>}
          </div>
        )}
        {innerThought && (
          <div className="inner-thought">
            {innerThought.pending ? (
              <span className="muted">The thought is still forming…</span>
            ) : (
              <>
                <p>“{innerThought.text}”</p>
                <span className="tag">{dreaming ? 'a dream' : innerThought.tone}</span>
              </>
            )}
          </div>
        )}
      </section>

      <section>
        <h3>Possessions</h3>
        <div className="inventory">
          {Object.entries(character.inventory).map(([good, amount]) => (
            <span key={good} className="tag">
              {good} <strong>{amount}</strong>
            </span>
          ))}
          <span className="tag">coin <strong>{character.money}</strong></span>
        </div>
      </section>

      <section>
        <h3>Bonds</h3>
        {relationships.length === 0 ? (
          <p className="muted">No deep bonds yet.</p>
        ) : (
          <div className="bonds">
            {relationships.map((relationship) => (
              <div className="bond" key={relationship.id}>
                <span>{relationship.name}</span>
                <span className="muted">
                  ♥{Math.round(relationship.affection)} · trust {Math.round(relationship.trust)} · fear{' '}
                  {Math.round(relationship.fear)}
                </span>
              </div>
            ))}
          </div>
        )}
      </section>

      <section>
        <h3>Memories</h3>
        {memories.length === 0 ? (
          <p className="muted">Nothing worth remembering yet.</p>
        ) : (
          <div className="memories">
            {memories.map((memory) => {
              const event = memory.eventId
                ? ui.state.events.find((candidate) => candidate.id === memory.eventId)
                : null;
              return (
                <div className="memory" key={memory.id}>
                  <span className={`tag ${memory.impact >= 0 ? 'good' : 'danger'}`}>
                    {memory.impact >= 0 ? '+' : ''}
                    {Math.round(memory.impact)}
                  </span>
                  <span>{event?.message ?? `${memory.type} (${timeLabel(memory.tick)})`}</span>
                </div>
              );
            })}
          </div>
        )}
      </section>

      <section>
        <h3>Traits</h3>
        <div className="trait-grid">
          {TRAITS.map((entry) => (
            <span key={entry} title={TRAIT_LABELS[entry]}>
              {TRAIT_LABELS[entry].slice(0, 4)} <strong>{character.traits[entry]}</strong>
            </span>
          ))}
        </div>
      </section>
    </>
  );
}

function StructurePanel({
  store,
  ui,
  structureId
}: {
  store: GameStore;
  ui: UiState;
  structureId: string;
}) {
  const structure = ui.state.structures.find((candidate) => candidate.id === structureId);
  if (!structure) return <p className="muted pad">That building is gone.</p>;
  const definition = STRUCTURE_DEFINITIONS[structure.type];
  const residents = ui.state.characters.filter((character) => character.homeId === structure.id);
  const workers = ui.state.characters.filter((character) => character.workplaceId === structure.id);
  return (
    <>
      <div className="inspector-head">
        <div className="portrait structure" style={{ ['--prof-color' as string]: '#b08b57' }}>
          <Icon name={structure.type === 'shrine' ? 'shrine' : structure.type === 'market' ? 'market' : 'house'} size={26} />
        </div>
        <div>
          <h2>{structure.name}</h2>
          <p className="muted">
            {structureLabel(structure.type)} · {structure.w}×{structure.h} ·{' '}
            {structure.condition < 40 ? 'failing' : structure.condition < 75 ? 'worn' : 'sound'}
          </p>
        </div>
        <button className="icon-btn" onClick={() => store.selectStructure(null)} title="Close">
          <Icon name="close" size={16} />
        </button>
      </div>
      <section>
        <h3>Condition</h3>
        <Bar label="Integrity" value={structure.condition} tone={structure.condition < 40 ? 'rose' : 'moss'} />
      </section>
      <section>
        <h3>Purpose</h3>
        <p className="muted">
          {definition.workplaces.length > 0
            ? `Workplace for ${definition.workplaces.join(', ')}.`
            : 'A home for the villagers.'}
        </p>
        {residents.length > 0 && (
          <p>
            <strong>Residents:</strong> {residents.map((character) => character.name).join(', ')}
          </p>
        )}
        {workers.length > 0 && (
          <p>
            <strong>Workers:</strong> {workers.map((character) => character.name).join(', ')}
          </p>
        )}
      </section>
      <section>
        <h3>Divine hand</h3>
        <button
          className="btn"
          onClick={() => {
            store.setTool('hand');
            store.toast('Click a valid empty place to set it down.', 'info');
          }}
        >
          <Icon name="hand" size={15} /> Move this building
        </button>
      </section>
    </>
  );
}

function WorldPanel({ store, ui }: { store: GameStore; ui: UiState }) {
  const metrics = useMemo(() => computeMetrics(ui.state), [ui.state]);
  const history = ui.history;
  const openPrayers = ui.state.prayers.filter((prayer) => prayer.status === 'open');
  return (
    <>
      <div className="inspector-head world-head">
        <div>
          <span className="eyebrow">The valley</span>
          <h2>{ui.state.settlementName}</h2>
          <p className="muted">
            {weatherLabel(ui.state.weather.kind)} · {metrics.population} souls ·{' '}
            {ui.mode === 'server' ? 'live server' : 'offline engine'}
          </p>
        </div>
        <button className="icon-btn" onClick={() => store.openPanel('settings')} title="Settings">
          <Icon name="settings" size={16} />
        </button>
      </div>

      <section className="vitals">
        <div className="vital">
          <span>Happiness</span>
          <strong>{Math.round(metrics.averageHappiness)}</strong>
          <Sparkline points={history.map((point) => point.happiness)} color="#b9d18a" />
        </div>
        <div className="vital">
          <span>Population</span>
          <strong>{metrics.population}</strong>
          <Sparkline points={history.map((point) => point.population)} color="#d8a84e" />
        </div>
        <div className="vital">
          <span>Food held</span>
          <strong>{metrics.goods.food + metrics.marketInventory.food}</strong>
          <Sparkline points={history.map((point) => point.food)} color="#e0c56a" />
        </div>
        <div className="vital">
          <span>Money</span>
          <strong>{metrics.totalMoney}</strong>
          <Sparkline points={history.map((point) => point.money)} color="#9fc1c8" />
        </div>
      </section>

      <section>
        <h3>Market</h3>
        <table className="market-table">
          <thead>
            <tr>
              <th>Good</th>
              <th>Stock</th>
              <th>Price</th>
            </tr>
          </thead>
          <tbody>
            {(['food', 'wood', 'stone', 'tools'] as const).map((good) => (
              <tr key={good}>
                <td>{good}</td>
                <td>{ui.state.market.inventory[good]}</td>
                <td>{ui.state.market.prices[good]}c</td>
              </tr>
            ))}
          </tbody>
        </table>
        <p className="muted small">
          Market cash {ui.state.market.cash}c · Treasury {ui.state.treasury.money}c · Tax{' '}
          {ui.state.policy.taxRatePercent}%
        </p>
      </section>

      <section>
        <h3>AI reasoning</h3>
        <div className="ai-card">
          <div className="ai-line">
            <span className={`dot ${ui.ai.enabled ? 'live' : 'solo'}`} />
            <strong>
              {ui.ai.enabled
                ? `${ui.ai.provider} · ${ui.ai.model || 'no model'}`
                : 'Disabled — offline simulation'}
            </strong>
          </div>
          {ui.ai.enabled && (
            <>
              <Bar label="Duty" value={ui.ai.dutyFraction * 100} tone="gold" />
              <p className="muted small">
                Queue {ui.ai.queueDepth}/{ui.ai.maxStartsPerHour} ·{' '}
                {ui.ai.tokensLastHour}/{ui.ai.maxTokensPerHour} tokens/h ·{' '}
                {ui.ai.paused ? 'paused' : ui.ai.healthy ? 'healthy' : 'unreachable'}
              </p>
            </>
          )}
          <button className="btn tiny" onClick={() => store.openPanel('settings')}>
            Configure local AI
          </button>
        </div>
      </section>

      <section>
        <h3>Prayers</h3>
        {openPrayers.length === 0 ? (
          <p className="muted">No petitions at the shrine.</p>
        ) : (
          <div className="mini-prayers">
            {openPrayers.slice(0, 3).map((prayer) => (
              <button
                key={prayer.id}
                className="mini-prayer"
                onClick={() => {
                  const character = ui.state.characters.find(
                    (candidate) => candidate.id === prayer.characterId
                  );
                  if (character) store.selectCharacter(character.id);
                }}
              >
                <Icon name="prayer" size={14} />
                <span>{prayer.kind}</span>
                <span className="muted">
                  {ui.state.characters.find((candidate) => candidate.id === prayer.characterId)?.name}
                </span>
              </button>
            ))}
          </div>
        )}
        <button className="btn tiny" onClick={() => store.openPanel('history')}>
          Open chronicle
        </button>
      </section>

      <section>
        <h3>Divine works</h3>
        <div className="action-grid">
          <button className="btn" onClick={() => store.openPanel('console')}>
            <Icon name="message" size={15} /> God console
          </button>
          <button className="btn" onClick={() => store.openPanel('settings')}>
            <Icon name="settings" size={15} /> World settings
          </button>
        </div>
      </section>
      <p className="muted small pad-bottom">
        Hover a person to see their name. Click to inspect their needs, memories and reasons.
      </p>
    </>
  );
}

function professionColor(profession: Character['profession']): string {
  switch (profession) {
    case 'farmer':
      return '#c8a14b';
    case 'lumberjack':
      return '#6d8a55';
    case 'miner':
      return '#8b929a';
    case 'craftsman':
      return '#b06b4a';
    case 'merchant':
      return '#8a76a8';
    case 'builder':
      return '#5f87a4';
    case 'healer':
      return '#5f9c8c';
    case 'elder':
      return '#b9b0a0';
    default:
      return '#cf8f7a';
  }
}

