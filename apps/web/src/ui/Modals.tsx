import type { GameStore } from '../game/store.js';
import type { UiState } from '../game/types.js';
import { Icon } from './icons.js';

export function ConfirmModal({ store, ui }: { store: GameStore; ui: UiState }) {
  if (!ui.pendingConfirm) return null;
  return (
    <div className="modal-backdrop" role="presentation" onClick={() => store.cancelPending()}>
      <div
        className="modal confirm-modal"
        role="dialog"
        aria-modal="true"
        aria-label={ui.pendingConfirm.title}
        onClick={(event) => event.stopPropagation()}
      >
        <div className="modal-head">
          <div className="modal-title">
            <Icon name="warning" size={20} />
            <h2>{ui.pendingConfirm.title}</h2>
          </div>
          <button className="icon-btn" onClick={() => store.cancelPending()} title="Cancel">
            <Icon name="close" size={16} />
          </button>
        </div>
        <p className="confirm-body">{ui.pendingConfirm.body}</p>
        <div className="modal-actions">
          <button className="btn ghost" onClick={() => store.cancelPending()} disabled={ui.confirmBusy}>
            Cancel
          </button>
          <button className="btn danger" onClick={() => void store.confirmPending()} disabled={ui.confirmBusy}>
            {ui.confirmBusy ? 'Acting…' : 'Confirm'}
          </button>
        </div>
      </div>
    </div>
  );
}

export function HelpOverlay({ store, ui }: { store: GameStore; ui: UiState }) {
  if (!ui.showHelp) return null;
  return (
    <div className="modal-backdrop help-backdrop" role="presentation" onClick={() => store.closeHelp()}>
      <div
        className="help-card"
        role="dialog"
        aria-modal="true"
        aria-label="Welcome to GENESIS"
        onClick={(event) => event.stopPropagation()}
      >
        <div className="help-crest">✦</div>
        <p className="eyebrow">A living world awaits</p>
        <h1>GENESIS</h1>
        <p className="help-lede">
          Thirty souls wake in {ui.state.settlementName}. You are their god: watch, whisper, bless,
          burn — and live with what they choose to do about it.
        </p>
        <div className="help-grid">
          <section>
            <h3>Move the world</h3>
            <ul>
              <li><kbd>Left click</kbd> select · use the active power</li>
              <li><kbd>Right drag</kbd> pan · <kbd>Wheel</kbd> zoom</li>
              <li><kbd>W A S D</kbd> glide across the valley</li>
              <li><kbd>Space</kbd> pause · <kbd>1–4</kbd> speed</li>
            </ul>
          </section>
          <section>
            <h3>Be divine</h3>
            <ul>
              <li><strong>Divine Hand</strong> lifts people and buildings.</li>
              <li><strong>Influence</strong> may be refused. <strong>Commands</strong> breed fear.</li>
              <li>Witnessed miracles shape belief, gratitude and fear.</li>
              <li>Prayers gather at the shrine. Answer or ignore them.</li>
            </ul>
          </section>
          <section>
            <h3>Alive, not scripted</h3>
            <ul>
              <li>The valley has its own rhythms, memories and moods.</li>
              <li>People may refuse you, misunderstand you, or surprise you.</li>
              <li>Nothing acts without a preview and your confirmation.</li>
            </ul>
          </section>
        </div>
        <div className="help-foot">
          <span className="muted">
            {ui.mode === 'server' ? 'Connected to the local game server.' : 'Pure in-browser world — no network required.'}
          </span>
          <button className="btn gold" onClick={() => store.closeHelp()}>
            Enter the valley
          </button>
        </div>
      </div>
    </div>
  );
}
