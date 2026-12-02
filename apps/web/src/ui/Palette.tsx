import { useEffect, useState } from 'react';
import type { GameStore } from '../game/store.js';
import type { UiState } from '../game/types.js';
import {
  TOOL_GROUP_LABELS,
  TOOL_LIST,
  toolById,
  type ToolGroup
} from '../game/tools.js';
import { Icon } from './icons.js';

const GROUPS: ToolGroup[] = ['hand', 'creation', 'nature', 'miracles', 'mind'];
const SHORT: Record<ToolGroup, string> = {
  hand: 'Hand',
  creation: 'Make',
  nature: 'Nature',
  miracles: 'Miracles',
  mind: 'Mind'
};

export function Palette({ store, ui }: { store: GameStore; ui: UiState }) {
  const openPrayers = ui.state.prayers.filter((prayer) => prayer.status === 'open').length;
  const tool = toolById(ui.tool);
  const [group, setGroup] = useState<ToolGroup>(tool.group);
  useEffect(() => {
    setGroup(tool.group);
  }, [tool.group]);
  return (
    <aside className="panel palette">
      <div className="palette-head">
        <span>Divine palette</span>
        <span className="palette-hint">{tool.label}</span>
      </div>
      <div className="palette-tabs" role="tablist" aria-label="Power groups">
        {GROUPS.map((entry) => (
          <button
            key={entry}
            role="tab"
            aria-selected={group === entry}
            className={group === entry ? 'active' : ''}
            onClick={() => setGroup(entry)}
            title={TOOL_GROUP_LABELS[entry]}
          >
            {SHORT[entry]}
          </button>
        ))}
      </div>
      <div className="palette-scroll">
        <section className="tool-group">
          <h3>{TOOL_GROUP_LABELS[group]}</h3>
          <div className="tool-grid">
            {TOOL_LIST.filter((entry) => entry.group === group).map((entry) => (
              <button
                key={entry.id}
                className={`tool ${ui.tool === entry.id ? 'active' : ''} ${
                  entry.destructive ? 'danger' : ''
                }`}
                title={entry.description}
                onClick={() => store.setTool(entry.id)}
              >
                <Icon name={entry.icon} size={20} />
                <span>{entry.label}</span>
              </button>
            ))}
          </div>
        </section>
      </div>
      <div className="palette-foot">
        <p className="palette-desc">{tool.description}</p>
        {openPrayers > 0 && (
          <button className="prayer-call" onClick={() => store.openPanel('history')}>
            <span className="prayer-pulse" />
            {openPrayers} open {openPrayers === 1 ? 'prayer' : 'prayers'}
            <Icon name="chevron" size={14} />
          </button>
        )}
        <div className="palette-keys">
          <span><kbd>Q</kbd> observe</span>
          <span><kbd>E</kbd> hand</span>
          <span><kbd>Space</kbd> pause</span>
        </div>
      </div>
    </aside>
  );
}
