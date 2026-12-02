import type { GameStore } from '../game/store.js';
import type { UiState } from '../game/types.js';
import { Icon } from './icons.js';

const FOCI: Array<[string, string]> = [
  ['general', 'Balance'],
  ['food', 'Harvest'],
  ['faith', 'Faith'],
  ['conflict', 'Tension'],
  ['fun', 'Mischief']
];

const RISK_LABEL: Record<string, string> = {
  low: 'gentle',
  medium: 'bold',
  high: 'reckless'
};

export function OracleModal({ store, ui }: { store: GameStore; ui: UiState }) {
  if (!ui.showOracle) return null;
  const result = ui.oracle;
  return (
    <div className="modal-backdrop" role="presentation" onClick={() => store.closeOracle()}>
      <div
        className="modal oracle-modal"
        role="dialog"
        aria-modal="true"
        aria-label="The valley's whisper"
        onClick={(event) => event.stopPropagation()}
      >
        <div className="modal-head">
          <div className="modal-title">
            <Icon name="spark" size={20} />
            <div>
              <h2>The valley’s whisper</h2>
              <p className="muted small">
                Three threads the valley is pulling at. Nothing changes until you act.
              </p>
            </div>
          </div>
          <button className="icon-btn" onClick={() => store.closeOracle()} title="Close">
            <Icon name="close" size={16} />
          </button>
        </div>

        <div className="oracle-focus">
          {FOCI.map(([id, label]) => (
            <button
              key={id}
              className={`chip ${result?.focus === id ? 'active' : ''}`}
              onClick={() => void store.askOracle(id)}
              disabled={ui.oraclePending}
            >
              {label}
            </button>
          ))}
        </div>

        {ui.oraclePending && (
          <div className="oracle-loading">
            <span className="prayer-pulse" />
            <span>The valley is listening…</span>
          </div>
        )}

        {result && !ui.oraclePending && (
          <>
            <div className="oracle-grid">
              {result.suggestions.map((suggestion) => (
                <article className="oracle-card" key={suggestion.suggestedPrompt}>
                  <div className="oracle-card-top">
                    <span className={`risk ${suggestion.risk}`}>
                      {RISK_LABEL[suggestion.risk] ?? suggestion.risk}
                    </span>
                  </div>
                  <h3>{suggestion.title}</h3>
                  <p>{suggestion.rationale}</p>
                  <code className="oracle-prompt">{suggestion.suggestedPrompt}</code>
                  <button
                    className="btn tiny gold"
                    onClick={() => store.openConsoleWith(suggestion.suggestedPrompt)}
                  >
                    Speak this <Icon name="chevron" size={13} />
                  </button>
                </article>
              ))}
            </div>
            <p className="muted small">{result.message}</p>
          </>
        )}

        {!result && !ui.oraclePending && (
          <div className="oracle-loading">
            <span>The valley has nothing to say yet.</span>
          </div>
        )}

        <div className="modal-actions">
          <button className="btn ghost" onClick={() => void store.askOracle(result?.focus ?? 'general')}>
            Listen again
          </button>
          <button className="btn" onClick={() => store.closeOracle()}>Close</button>
        </div>
        <p className="muted small">
          A whisper can surprise you, but it cannot touch the world. You choose the words; the
          village decides how to answer.
        </p>
      </div>
    </div>
  );
}
