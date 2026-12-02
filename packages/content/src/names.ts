import type { Profession, Trait, Good } from '@genesis/contracts';

export const FIRST_NAMES = [
  'Mara', 'Tomas', 'Edgar', 'Oliver', 'Martha', 'Ines', 'Bram', 'Liora', 'Cedric', 'Ada',
  'Wren', 'Hollis', 'Sable', 'Orin', 'Petra', 'Quill', 'Rhea', 'Silas', 'Tessa', 'Ulric',
  'Vera', 'Wendel', 'Yara', 'Zeno', 'Ansel', 'Briar', 'Corin', 'Dara', 'Elias', 'Fenna',
  'Galen', 'Hedra', 'Ivo', 'Juna', 'Kael', 'Lena', 'Milo', 'Nora', 'Oswin', 'Pia',
  'Rowan', 'Sora', 'Thea', 'Ulla', 'Viggo', 'Willa', 'Xanthe', 'Yorick', 'Zora', 'Alba',
  'Bertram', 'Calla', 'Dorian', 'Eira', 'Fabian', 'Greta', 'Hugo', 'Isolde', 'Jonas', 'Kira',
  'Linus', 'Mira', 'Nils', 'Odette', 'Piers', 'Quinn', 'Rosa', 'Stellan', 'Tilda', 'Umber',
  'Vale', 'Wystan', 'Yvette', 'Zeb', 'Anouk', 'Bastian', 'Cleo', 'Dagny', 'Emrys', 'Freya'
] as const;

export const FAMILY_NAMES = [
  'Ashford', 'Bellweather', 'Carrow', 'Dunmore', 'Elderwood', 'Fairbrook', 'Greystone', 'Holloway',
  'Ironvale', 'Juniper', 'Kestrel', 'Larkspur', 'Mossbank', 'Northwind', 'Oakhart', 'Pinecrest',
  'Quarry', 'Ravenhill', 'Stonebrook', 'Thornfield', 'Underhill', 'Vesper', 'Willowmere', 'Yarrow',
  'Alder', 'Bramble', 'Cinder', 'Dewfall', 'Emberly', 'Fernway', 'Gale', 'Hearthstone'
] as const;

export const VILLAGE_NAMES = [
  'Hearthvale', 'Mossmere', 'Amberfield', 'Willowbrook', 'Stonehollow', 'Sunmeadow', 'Ravenrest'
] as const;

export const PROFESSION_TITLES: Record<Profession, string> = {
  farmer: 'Farmer',
  lumberjack: 'Woodcutter',
  miner: 'Stonecutter',
  craftsman: 'Craftswoman',
  merchant: 'Merchant',
  builder: 'Builder',
  healer: 'Herbalist',
  elder: 'Elder',
  child: 'Child'
};

export interface ProductionRate {
  good: Good | null;
  perWorkHour: number;
  consumes?: Partial<Record<Good, number>>;
  wagePerWorkHour: number;
}

/** Conservative starting values, tuned by headless balance runs. */
export const PRODUCTION_RATES: Record<Profession, ProductionRate> = {
  farmer: { good: 'food', perWorkHour: 10, wagePerWorkHour: 0 },
  lumberjack: { good: 'wood', perWorkHour: 5, wagePerWorkHour: 0 },
  miner: { good: 'stone', perWorkHour: 3, wagePerWorkHour: 0 },
  craftsman: { good: 'tools', perWorkHour: 1, consumes: { wood: 2 }, wagePerWorkHour: 0 },
  merchant: { good: null, perWorkHour: 0, wagePerWorkHour: 1 },
  builder: { good: null, perWorkHour: 0, wagePerWorkHour: 1 },
  healer: { good: null, perWorkHour: 0, wagePerWorkHour: 1 },
  elder: { good: null, perWorkHour: 0, wagePerWorkHour: 1 },
  child: { good: null, perWorkHour: 0, wagePerWorkHour: 0 }
};

export const WORK_START_HOUR = 7;
export const WORK_END_HOUR = 18;
export const SLEEP_START_HOUR = 22;
export const SLEEP_END_HOUR = 6;

export const PERSONALITY_ARCHETYPES: Array<Partial<Record<Trait, number>>> = [
  { empathy: 25, honesty: 20, sociability: 15 },
  { diligence: 25, loyalty: 15, ambition: 10 },
  { ambition: 30, greed: 20, courage: 10 },
  { curiosity: 25, sociability: 10, honesty: 5 },
  { aggression: 25, courage: 20, loyalty: -5 },
  { empathy: 15, curiosity: 15, diligence: 10 },
  { greed: 30, honesty: -10, empathy: -10 },
  { loyalty: 25, honesty: 15, aggression: -10 }
];
