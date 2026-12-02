import type { Profession, StructureType } from '@genesis/contracts';

export interface StructureDefinition {
  type: StructureType;
  label: string;
  w: number;
  h: number;
  /** Farms are walkable fields; buildings block their footprint. */
  passable: boolean;
  maxWorkers: number;
  workplaces: Profession[];
  /** Relative weight when the generator places decorative buildings. */
  generationWeight: number;
}

export const STRUCTURE_DEFINITIONS: Record<StructureType, StructureDefinition> = {
  house: {
    type: 'house',
    label: 'Cottage',
    w: 3,
    h: 3,
    passable: false,
    maxWorkers: 0,
    workplaces: [],
    generationWeight: 14
  },
  farm: {
    type: 'farm',
    label: 'Field',
    w: 5,
    h: 4,
    passable: true,
    maxWorkers: 3,
    workplaces: ['farmer'],
    generationWeight: 7
  },
  market: {
    type: 'market',
    label: 'Market',
    w: 4,
    h: 3,
    passable: false,
    maxWorkers: 6,
    workplaces: ['merchant'],
    generationWeight: 1
  },
  workshop: {
    type: 'workshop',
    label: 'Workshop',
    w: 4,
    h: 3,
    passable: false,
    maxWorkers: 3,
    workplaces: ['craftsman'],
    generationWeight: 2
  },
  shrine: {
    type: 'shrine',
    label: 'Shrine',
    w: 3,
    h: 3,
    passable: false,
    maxWorkers: 2,
    workplaces: ['healer', 'elder'],
    generationWeight: 1
  },
  storehouse: {
    type: 'storehouse',
    label: 'Storehouse',
    w: 4,
    h: 3,
    passable: false,
    maxWorkers: 2,
    workplaces: ['builder'],
    generationWeight: 1
  },
  well: {
    type: 'well',
    label: 'Well',
    w: 2,
    h: 2,
    passable: false,
    maxWorkers: 1,
    workplaces: [],
    generationWeight: 1
  },
  mill: {
    type: 'mill',
    label: 'Mill',
    w: 3,
    h: 3,
    passable: false,
    maxWorkers: 2,
    workplaces: ['craftsman'],
    generationWeight: 1
  },
  tavern: {
    type: 'tavern',
    label: 'Tavern',
    w: 4,
    h: 3,
    passable: false,
    maxWorkers: 2,
    workplaces: ['merchant'],
    generationWeight: 1
  },
  chapel: {
    type: 'chapel',
    label: 'Chapel',
    w: 4,
    h: 4,
    passable: false,
    maxWorkers: 2,
    workplaces: ['elder'],
    generationWeight: 1
  }
};

export const HOUSE_TYPES: StructureType[] = ['house'];
export const WORKPLACE_STRUCTURES: StructureType[] = [
  'farm',
  'market',
  'workshop',
  'shrine',
  'storehouse',
  'mill',
  'tavern',
  'chapel'
];

export function structuresForProfession(profession: Profession): StructureType[] {
  return (Object.values(STRUCTURE_DEFINITIONS) as StructureDefinition[])
    .filter((definition) => definition.workplaces.includes(profession))
    .map((definition) => definition.type);
}
