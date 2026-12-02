import { useEffect, useState } from 'react';
import type { GameStore } from '../game/store.js';
import type { UiState } from '../game/types.js';
import { commandLabel } from './format.js';
import { Icon } from './icons.js';

const EXAMPLES = [
  'Make it rain over the fields',
  'Heal the sickest villager',
  'Create food for the market',
  'Set the market alight',
  'Suggest that Edgar trade more',
  'Command Mara to pray'
];

export function GodConsole({ store, ui }: { store: GameStore; ui: UiState }) {
  const [text, setText] = useState('');
  useEffect(() => {
    if (ui.showConsole && ui.consoleDraft) {
      setText(ui.consoleDraft);
    }
    // The draft is consumed by the modal when it opens.
  }, [ui.showConsole, ui.consoleDraft]);
  useEffect(() => {
    if (ui.consoleDraft) store.consumeConsoleDraft();
  }, [ui.consoleDraft, store]);
  if (!ui.showConsole) return null;
  const result = ui.nlResult;
  const submit = (): void => {
    if (!text.trim() || ui.nlLoading) return;
    void store.nl(text.trim());
  };
  return (
    <div className="modal-backdrop" role="presentation" onClick={() => store.openPanel(null)}>
      <div
        className="modal console-modal"
        role="dialog"
        aria-modal="true"
        aria-label="Divine voice console"
        onClick={(event) => event.stopPropagation()}
      >
        <div className="modal-head">
          <div className="modal-title">
            <Icon name="message" size={20} />
            <div>
              <h2>Divine voice</h2>
              <p className="muted small">
                Describe what you want. It becomes typed commands, previewed before anything happens.
              </p>
            </div>
          </div>
          <button className="icon-btn" onClick={() => store.openPanel(null)} title="Close">
            <Icon name="close" size={16} />
          </button>
        </div>

        <div className="console-input">
          <textarea
            value={text}
            autoFocus
            rows={3}
            maxLength={600}
            placeholder="“Let the rains come,” “Heal Mara,” “Set the market alight but spare the shrine…”"
            onChange={(event) => setText(event.target.value)}
            onKeyDown={(event) => {
              if ((event.metaKey || event.ctrlKey) && event.key === 'Enter') submit();
            }}
          />
          <button className="btn gold" disabled={ui.nlLoading || !text.trim()} onClick={submit}>
            {ui.nlLoading ? 'Interpreting…' : 'Interpret'}
          </button>
        </div>
        <div className="examples">
          {EXAMPLES.map((example) => (
            <button key={example} className="chip" onClick={() => setText(example)}>
              {example}
            </button>
          ))}
        </div>

        {result && (
          <div className={`nl-result ${result.ok ? 'ok' : 'bad'}`}>
            <div className="nl-head">
              <span className="tag gold">Read from the omens</span>
              <span className="muted small">{result.message}</span>
            </div>
            {result.proposals.length > 0 && (
              <ol className="proposal-list">
                {result.proposals.map((proposal) => (
                  <li key={proposal.command.commandId}>
                    <div>
                      <strong>{commandLabel(proposal.command)}</strong>
                      <span className="muted small"> — {proposal.explanation}</span>
                    </div>
                    <span className="confidence">{Math.round(proposal.confidence * 100)}%</span>
                  </li>
                ))}
              </ol>
            )}
            {result.preview && (
              <p className="preview-line">
                <Icon name="warning" size={14} /> {result.preview.summary}
              </p>
            )}
            {result.issues.length > 0 && (
              <ul className="issue-list">
                {result.issues.map((issue, index) => (
                  <li key={`${issue.code}-${index}`}>{issue.message}</li>
                ))}
              </ul>
            )}
            <div className="modal-actions">
              <button className="btn ghost" onClick={() => store.dismissNl()}>
                Discard
              </button>
              <button
                className="btn gold"
                disabled={!result.token}
                onClick={() => result.token && void store.confirmNl(result.token)}
              >
                Confirm and act
              </button>
            </div>
            {!result.token && (
              <p className="muted small">
                No executable proposal yet. Refine the request or use the palette.
              </p>
            )}
          </div>
        )}
        <p className="muted small">
          The model never executes anything. Commands are validated against the world and revalidated
          when you confirm. Ambiguous targets are never guessed.
        </p>
      </div>
    </div>
  );
}
