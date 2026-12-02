import type { GameStore } from '../game/store.js';
import type { UiState } from '../game/types.js';
import { Icon } from './icons.js';
import { dayLabel, money, weatherLabel } from './format.js';

const SPEEDS = [
  { value: 0, label: 'II', title: 'Pause (Space)' },
  { value: 1, label: '1×', title: 'Normal speed (1)' },
  { value: 2, label: '2×', title: 'Fast (2)' },
  { value: 5, label: '5×', title: 'Very fast (3)' },
  { value: 20, label: '20×', title: 'Fast-forward (4)' }
];

export function TopBar({ store, ui }: { store: GameStore; ui: UiState }) {
  const food = ui.state.market.inventory.food;
  const coins = ui.state.market.cash;


  return (
    <header className="topbar panel">
      <div className="brand">
        <div className="brand-mark">GENESIS</div>
        <div className="brand-sub">
          <span className={`dot ${ui.mode === 'server' ? 'live' : 'solo'}`} />
          {ui.state.settlementName} · {ui.mode === 'server' ? 'live server' : 'offline world'}
        </div>
      </div>

      <div className="top-stats">
        <div className="stat">
          <span className="stat-label">Time</span>
          <span className="stat-value">
            {dayLabel(ui.state.tick)} · {String(Math.floor((ui.state.tick % 1440) / 60)).padStart(2, '0')}:
            {String(ui.state.tick % 60).padStart(2, '0')}
          </span>
        </div>
        <div className="stat">
          <span className="stat-label">People</span>
          <span className="stat-value">{ui.state.characters.length}</span>
        </div>
        <div className="stat">
          <span className="stat-label">Market food</span>
          <span className="stat-value">{food}</span>
        </div>
        <div className="stat">
          <span className="stat-label">Coins</span>
          <span className="stat-value">{money(coins)}</span>
        </div>
        <div className="stat weather-stat">
          <span className="stat-label">Weather</span>
          <span className="stat-value">{weatherLabel(ui.state.weather.kind)}</span>
        </div>
      </div>

      <div className="top-controls">
        <div className="speed-seg" role="group" aria-label="Time controls">
          {SPEEDS.map((speed) => (
            <button
              key={speed.value}
              className={`speed-btn ${ui.speed === speed.value ? 'active' : ''}`}
              title={speed.title}
              onClick={() => store.setSpeed(speed.value)}
            >
              {speed.value === 0 ? <Icon name="pause" size={14} /> : speed.label}
            </button>
          ))}
        </div>
        <button className="icon-btn" title="God console" onClick={() => store.openPanel('console')}>
          <Icon name="message" />
        </button>
        <button className="icon-btn" title="Listen to the valley" onClick={() => void store.askOracle('general')}>
          <Icon name="spark" />
        </button>
        <button className="icon-btn" title="Chronicle" onClick={() => store.openPanel('history')}>
          <Icon name="prayer" />
        </button>
        <button className="icon-btn" title="Settings" onClick={() => store.openPanel('settings')}>
          <Icon name="settings" />
        </button>
        <button className="icon-btn" title="Help" onClick={() => store.showHelp()}>
          <Icon name="help" />
        </button>
        <span className="fps" title="Renderer FPS">
          {ui.fps || '—'} fps
        </span>
      </div>
    </header>
  );
}
