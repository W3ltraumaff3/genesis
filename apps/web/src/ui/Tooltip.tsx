import type { UiState } from '../game/types.js';
import { professionLabel, structureLabel, tileLabel } from './format.js';

export function HoverTooltip({ ui }: { ui: UiState }) {
  if (
    !ui.hover ||
    ui.pendingConfirm ||
    ui.showSettings ||
    ui.showConsole ||
    ui.showHistory ||
    ui.showHelp
  ) {
    return null;
  }
  const character = ui.hover.characterId
    ? ui.state.characters.find((candidate) => candidate.id === ui.hover?.characterId)
    : null;
  const structure = ui.hover.structureId
    ? ui.state.structures.find((candidate) => candidate.id === ui.hover?.structureId)
    : null;
  const left = Math.min(Math.max(12, ui.hover.screenX + 18), window.innerWidth - 260);
  const top = Math.min(Math.max(80, ui.hover.screenY + 18), window.innerHeight - 130);
  return (
    <div className="hover-tooltip" style={{ left, top }}>
      {character ? (
        <>
          <strong>{character.name}</strong>
          <span>
            {professionLabel(character.profession)} · {Math.round(character.needs.health)} health
          </span>
          <span className="muted">
            {character.needs.hunger < 35
              ? 'Hungry'
              : character.action
                ? `${character.action.type} (${character.action.phase})`
                : 'Idle'}{' '}
            · {Math.round(character.needs.happiness)} happy
          </span>
        </>
      ) : structure ? (
        <>
          <strong>{structure.name}</strong>
          <span>
            {structureLabel(structure.type)} · {Math.round(structure.condition)}% condition
          </span>
          <span className="muted">Click to inspect</span>
        </>
      ) : (
        <>
          <strong>{tileLabel(ui.hover.tileKind)}</strong>
          <span className="muted">
            {ui.hover.pos.x}, {ui.hover.pos.y} · {ui.hover.passable ? 'walkable' : 'blocked'}
          </span>
        </>
      )}
    </div>
  );
}
