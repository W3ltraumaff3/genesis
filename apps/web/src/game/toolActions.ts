import type { Command, Position, WorldState } from '@genesis/contracts';
import { toolById } from './tools.js';

export interface ToolContext {
  pos: Position;
  characterId: string | null;
  structureId: string | null;
}

export interface ToolPlan {
  commands: Command[];
  error?: string;
  confirmTitle?: string;
  confirmBody?: string;
}

function id(): string {
  const cryptoApi = globalThis.crypto;
  if (cryptoApi && typeof cryptoApi.randomUUID === 'function') {
    return `ui_${cryptoApi.randomUUID()}`;
  }
  return `ui_${Date.now().toString(36)}_${Math.floor(Math.random() * 1e9).toString(36)}`;
}

/**
 * Build a typed command for a palette tool. Returns null for tools that are
 * handled directly by the scene (observe, hand) or by inspector forms.
 */
export function commandsForTool(
  toolId: string,
  state: WorldState,
  context: ToolContext
): ToolPlan | null {
  const tool = toolById(toolId);
  if (tool.id === 'inspect' || tool.id === 'hand' || tool.id === 'trait' || tool.id === 'relation' || tool.id === 'message') {
    return null;
  }

  if (tool.requiresCharacter && !context.characterId) {
    return { commands: [], error: `Select a person first to use ${tool.label}.` };
  }

  const base = { commandId: id(), source: 'player' as const };
  switch (tool.id) {
    case 'spawnFood':
      return {
        commands: [{ ...base, type: 'spawnResource', good: 'food', amount: 40, at: context.pos }]
      };
    case 'spawnWood':
      return {
        commands: [{ ...base, type: 'spawnResource', good: 'wood', amount: 40, at: context.pos }]
      };
    case 'spawnStone':
      return {
        commands: [{ ...base, type: 'spawnResource', good: 'stone', amount: 40, at: context.pos }]
      };
    case 'spawnCitizen':
      return { commands: [{ ...base, type: 'spawnCitizen', at: context.pos }] };
    case 'placeHouse':
      return { commands: [{ ...base, type: 'placeStructure', structureType: 'house', at: context.pos }] };
    case 'placeFarm':
      return { commands: [{ ...base, type: 'placeStructure', structureType: 'farm', at: context.pos }] };
    case 'placeMarket':
      return { commands: [{ ...base, type: 'placeStructure', structureType: 'market', at: context.pos }] };
    case 'placeShrine':
      return { commands: [{ ...base, type: 'placeStructure', structureType: 'shrine', at: context.pos }] };
    case 'forest':
      return {
        commands: [
          { ...base, type: 'paintTerrain', terrainKind: 'forest', at: context.pos, radius: tool.radius ?? 2 }
        ]
      };
    case 'field':
      return {
        commands: [
          { ...base, type: 'paintTerrain', terrainKind: 'farm', at: context.pos, radius: tool.radius ?? 2 }
        ]
      };
    case 'road':
      return {
        commands: [
          { ...base, type: 'paintTerrain', terrainKind: 'road', at: context.pos, radius: tool.radius ?? 1 }
        ]
      };
    case 'fertility':
      return {
        commands: [
          {
            ...base,
            type: 'paintFertility',
            at: context.pos,
            radius: tool.radius ?? 2,
            fertility: 95
          }
        ]
      };
    case 'bless':
      return {
        commands: [
          { ...base, type: 'bless', targetId: context.characterId as string, blessing: 'heal' }
        ]
      };
    case 'curse': {
      const target = state.characters.find((character) => character.id === context.characterId);
      return {
        commands: [
          {
            ...base,
            type: 'curse',
            targetId: context.characterId as string,
            curse: 'mood',
            durationMinutes: 360
          }
        ],
        confirmTitle: 'Curse this villager?',
        confirmBody: `${target?.name ?? 'This person'} will suffer despair for six hours. Witnesses will grow afraid of you.`
      };
    }
    case 'rain':
      return {
        commands: [{ ...base, type: 'setWeather', weatherKind: 'rain', durationMinutes: 360 }]
      };
    case 'drought':
      return {
        commands: [{ ...base, type: 'setWeather', weatherKind: 'drought', durationMinutes: 1440 }],
        confirmTitle: 'Call a drought?',
        confirmBody: 'Fields will wither for a full day. Food will grow scarce and people will suffer.'
      };
    case 'clear':
      return {
        commands: [{ ...base, type: 'setWeather', weatherKind: 'clear', durationMinutes: 720 }]
      };
    case 'fire':
      return {
        commands: [{ ...base, type: 'startFire', at: context.pos, radius: tool.radius ?? 1 }],
        confirmTitle: 'Set the village alight?',
        confirmBody: 'Fire will spread through crops and buildings. People may be hurt and homes destroyed.'
      };
    default:
      return null;
  }
}
