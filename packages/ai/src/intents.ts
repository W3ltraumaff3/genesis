import type { Command, Goal, Position, Structure, WorldState } from '@genesis/contracts';
import type { NlIntent } from './nl.js';

export interface IntentMappingResult {
  commands: Command[];
  proposals: Array<{ command: Command; explanation: string; confidence: number }>;
  issues: string[];
}

function newId(): string {
  const cryptoApi = globalThis.crypto;
  if (cryptoApi && typeof cryptoApi.randomUUID === 'function') {
    return `ai_${cryptoApi.randomUUID()}`;
  }
  return `ai_${Date.now().toString(36)}_${Math.floor(Math.random() * 1e9).toString(36)}`;
}

function tileAt(state: WorldState, x: number, y: number) {
  if (x < 0 || y < 0 || x >= state.width || y >= state.height) return undefined;
  return state.terrain[y * state.width + x];
}

function findWalkableNear(state: WorldState, pos: Position, maxRadius = 10): Position | null {
  if (tileAt(state, pos.x, pos.y)?.passable) return pos;
  for (let radius = 1; radius <= maxRadius; radius += 1) {
    for (let dy = -radius; dy <= radius; dy += 1) {
      for (let dx = -radius; dx <= radius; dx += 1) {
        if (Math.abs(dx) !== radius && Math.abs(dy) !== radius) continue;
        const x = pos.x + dx;
        const y = pos.y + dy;
        if (tileAt(state, x, y)?.passable) return { x, y };
      }
    }
  }
  return null;
}

function structureAccessPoint(state: WorldState, structure: Structure): Position {
  const candidates: Position[] = [];
  for (let x = structure.x; x < structure.x + structure.w; x += 1) {
    candidates.push({ x, y: structure.y + structure.h });
    candidates.push({ x, y: structure.y - 1 });
  }
  for (let y = structure.y; y < structure.y + structure.h; y += 1) {
    candidates.push({ x: structure.x - 1, y });
    candidates.push({ x: structure.x + structure.w, y });
  }
  candidates.sort((a, b) => a.y - b.y || a.x - b.x);
  for (const candidate of candidates) {
    if (tileAt(state, candidate.x, candidate.y)?.passable) return candidate;
  }
  return (
    findWalkableNear(state, { x: structure.x, y: structure.y }, 12) ?? {
      x: structure.x,
      y: structure.y
    }
  );
}

function resolveCharacter(state: WorldState, intent: NlIntent) {
  if (intent.targetId) {
    const byId = state.characters.find((character) => character.id === intent.targetId);
    if (byId) return byId;
  }
  if (intent.targetName) {
    const name = intent.targetName.toLowerCase();
    return state.characters.find((character) => character.name.toLowerCase() === name) ?? null;
  }
  return null;
}

function resolveStructure(state: WorldState, intent: NlIntent) {
  if (intent.targetId) {
    const byId = state.structures.find((structure) => structure.id === intent.targetId);
    if (byId) return byId;
  }
  if (intent.targetName) {
    const name = intent.targetName.toLowerCase();
    return state.structures.find((structure) => structure.name.toLowerCase() === name) ?? null;
  }
  return null;
}

function marketAnchor(state: WorldState): Position {
  const market = state.structures.find((structure) => structure.type === 'market');
  if (market) return structureAccessPoint(state, market);
  return (
    findWalkableNear(
      state,
      { x: Math.floor(state.width / 2), y: Math.floor(state.height / 2) },
      12
    ) ?? { x: Math.floor(state.width / 2), y: Math.floor(state.height / 2) }
  );
}

/**
 * Convert untrusted natural-language intents into typed commands. Ambiguous or
 * missing targets are reported, never guessed. Shared by the server and the
 * offline browser build.
 */
export function mapIntents(state: WorldState, intents: NlIntent[]): IntentMappingResult {
  const commands: Command[] = [];
  const proposals: IntentMappingResult['proposals'] = [];
  const issues: string[] = [];
  const push = (command: Command, explanation: string, confidence: number): void => {
    commands.push(command);
    proposals.push({ command, explanation: explanation.slice(0, 200), confidence });
  };
  const anchor = marketAnchor(state);

  for (const intent of intents.slice(0, 6)) {
    switch (intent.action) {
      case 'rain':
      case 'drought':
      case 'clear': {
        push(
          {
            commandId: newId(),
            source: 'ai',
            type: 'setWeather',
            weatherKind: intent.action,
            durationMinutes:
              intent.durationMinutes ??
              (intent.action === 'rain' ? 360 : intent.action === 'drought' ? 1440 : 720)
          },
          intent.explanation,
          intent.confidence
        );
        break;
      }
      case 'bless':
      case 'curse': {
        const target = resolveCharacter(state, intent);
        if (!target) {
          issues.push(
            `No unambiguous person found for “${intent.explanation}”. Select them in the inspector.`
          );
          break;
        }
        if (intent.action === 'bless') {
          push(
            {
              commandId: newId(),
              source: 'ai',
              type: 'bless',
              targetId: target.id,
              blessing: 'heal'
            },
            `${intent.explanation} (${target.name})`,
            intent.confidence
          );
        } else {
          push(
            {
              commandId: newId(),
              source: 'ai',
              type: 'curse',
              targetId: target.id,
              curse: 'mood',
              durationMinutes: intent.durationMinutes ?? 360
            },
            `${intent.explanation} (${target.name})`,
            intent.confidence
          );
        }
        break;
      }
      case 'spawn-food':
      case 'spawn-wood':
      case 'spawn-stone':
      case 'spawn-tools': {
        const good = intent.action.replace('spawn-', '') as 'food' | 'wood' | 'stone' | 'tools';
        push(
          {
            commandId: newId(),
            source: 'ai',
            type: 'spawnResource',
            good,
            amount: intent.amount ?? 40,
            at: anchor
          },
          intent.explanation,
          intent.confidence
        );
        break;
      }
      case 'spawn-citizen': {
        push(
          {
            commandId: newId(),
            source: 'ai',
            type: 'spawnCitizen',
            at: anchor
          },
          intent.explanation,
          intent.confidence
        );
        break;
      }
      case 'fire': {
        const target = resolveCharacter(state, intent);
        push(
          {
            commandId: newId(),
            source: 'ai',
            type: 'startFire',
            at: target?.pos ?? anchor,
            radius: 1
          },
          intent.explanation,
          intent.confidence
        );
        break;
      }
      case 'place-house':
      case 'place-farm':
      case 'place-market':
      case 'place-shrine': {
        const structureType = intent.action.replace('place-', '') as
          | 'house'
          | 'farm'
          | 'market'
          | 'shrine';
        const target = resolveStructure(state, intent);
        const at = target
          ? { x: target.x + target.w + 1, y: target.y }
          : { x: anchor.x + 2, y: anchor.y + 2 };
        push(
          {
            commandId: newId(),
            source: 'ai',
            type: 'placeStructure',
            structureType,
            at
          },
          intent.explanation,
          intent.confidence
        );
        break;
      }
      case 'suggest':
      case 'command': {
        const target = resolveCharacter(state, intent);
        if (!target) {
          issues.push(
            `No unambiguous person found for “${intent.explanation}”. Select them in the inspector.`
          );
          break;
        }
        const goal: Goal = intent.goal ?? 'work';
        push(
          {
            commandId: newId(),
            source: 'ai',
            type: intent.action === 'command' ? 'divineCommand' : 'suggestGoal',
            targetId: target.id,
            goal
          },
          `${intent.explanation} (${target.name})`,
          intent.confidence
        );
        break;
      }
      default:
        issues.push(`Unsupported action: ${String(intent.action)}.`);
    }
  }
  return { commands, proposals, issues };
}
