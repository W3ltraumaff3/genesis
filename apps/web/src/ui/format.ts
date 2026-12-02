import type { Command, Good, Profession, StructureType, TerrainKind } from '@genesis/contracts';
import {
  GOOD_LABELS,
  PROFESSION_LABELS,
  STRUCTURE_LABELS,
  TICKS_PER_DAY
} from '@genesis/contracts';

export function timeLabel(tick: number): string {
  const minutes = tick % TICKS_PER_DAY;
  const hour = Math.floor(minutes / 60);
  const minute = minutes % 60;
  return `${String(hour).padStart(2, '0')}:${String(minute).padStart(2, '0')}`;
}

export function dayLabel(tick: number): string {
  return `Day ${Math.floor(tick / TICKS_PER_DAY) + 1}`;
}

export function professionLabel(profession: Profession): string {
  return PROFESSION_LABELS[profession] ?? profession;
}

export function structureLabel(type: StructureType): string {
  return STRUCTURE_LABELS[type] ?? type;
}

export function goodLabel(good: Good): string {
  return GOOD_LABELS[good] ?? good;
}

export function tileLabel(kind: TerrainKind | string): string {
  switch (kind) {
    case 'grass':
      return 'Grassland';
    case 'forest':
      return 'Forest';
    case 'water':
      return 'Water';
    case 'road':
      return 'Road';
    case 'farm':
      return 'Farmland';
    case 'rock':
      return 'Rock';
    case 'sand':
      return 'Sand';
    default:
      return 'Land';
  }
}

export function weatherLabel(kind: string): string {
  if (kind === 'rain') return 'Rain';
  if (kind === 'drought') return 'Drought';
  return 'Clear';
}

export function money(value: number): string {
  return `${Math.round(value)}c`;
}

export function shortDate(iso: string | null): string {
  if (!iso) return 'unknown';
  try {
    return new Date(iso).toLocaleString(undefined, {
      month: 'short',
      day: 'numeric',
      hour: '2-digit',
      minute: '2-digit'
    });
  } catch {
    return iso;
  }
}

export function commandLabel(command: Command): string {
  switch (command.type) {
    case 'setWeather':
      return command.weatherKind === 'rain'
        ? `Bring ${Math.round(command.durationMinutes / 60)}h of rain`
        : command.weatherKind === 'drought'
          ? `Call a ${Math.round(command.durationMinutes / 60)}h drought`
          : 'Clear the skies';
    case 'spawnResource':
      return `Create ${command.amount} ${goodLabel(command.good)}`;
    case 'spawnCitizen':
      return 'Call a new inhabitant';
    case 'bless':
      return command.blessing === 'heal'
        ? 'Heal and bless a person'
        : command.blessing === 'mood'
          ? 'Lift a person’s mood'
          : 'Bless the fields';
    case 'curse':
      return `Curse a person (${Math.round(command.durationMinutes / 60)}h)`;
    case 'startFire':
      return 'Set a fire';
    case 'moveEntity':
      return command.entityKind === 'character' ? 'Move a person' : 'Move a building';
    case 'placeStructure':
      return `Place a ${structureLabel(command.structureType).toLowerCase()}`;
    case 'paintTerrain':
      return `Paint ${tileLabel(command.terrainKind).toLowerCase()}`;
    case 'paintFertility':
      return `Paint fertility ${command.fertility}%`;
    case 'setTrait':
      return `Set ${command.trait} to ${command.value}`;
    case 'setRelationship':
      return `Set ${command.dimension} to ${command.value}`;
    case 'setProfession':
      return `Make someone a ${professionLabel(command.profession).toLowerCase()}`;
    case 'giveItem':
      return `Give ${command.amount} ${goodLabel(command.good)}`;
    case 'suggestGoal':
      return `Suggest: focus on ${command.goal}`;
    case 'divineCommand':
      return `Command: focus on ${command.goal}`;
    case 'respondPrayer':
      return `${command.response === 'grant' ? 'Grant' : command.response === 'deny' ? 'Deny' : 'Ignore'} a prayer`;
    case 'setPolicy':
      return 'Change village policy';
    case 'setPlan':
      return `New intention: ${command.goal}`;
    default:
      return 'Divine action';
  }
}
