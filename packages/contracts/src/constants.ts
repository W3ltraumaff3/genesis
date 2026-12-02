/**
 * Shared constants for GENESIS.
 *
 * These values are part of the frozen contract between simulation, server,
 * AI and UI. Nothing in the simulation may depend on wall-clock time.
 */

export const SCHEMA_VERSION = 1 as const;
export const PROTOCOL_VERSION = 1 as const;

/** One simulated minute per tick. */
export const TICKS_PER_HOUR = 60;
export const TICKS_PER_DAY = 1440;

/** Logical world size used by the default profile (the engine accepts any size). */
export const DEFAULT_WORLD_SIZE = 64;
export const DEFAULT_POPULATION = 30;
export const DEFAULT_SEED = 42;

/** Simulation speed multipliers exposed by the UI. 0 means paused. */
export const SPEED_PRESETS = [0, 1, 2, 5, 20] as const;
export type SpeedPreset = (typeof SPEED_PRESETS)[number];

/** Normal tick rate at 1x: five simulated minutes per real second. */
export const BASE_TICKS_PER_SECOND = 5;

/** Hard limits used by command validation. */
export const MAX_COMMANDS_PER_BATCH = 32;
export const MAX_SPAWN_AMOUNT = 500;
export const MAX_CITIZENS = 200;
export const MAX_PRAYERS = 24;
export const MAX_EVENTS = 600;
export const MAX_MEMORIES_PER_CHARACTER = 50;
export const MAX_REPLAY_COMMANDS = 100_000;

export const GOODS = ['food', 'wood', 'stone', 'tools'] as const;
export type Good = (typeof GOODS)[number];

export const GOOD_LABELS: Record<Good, string> = {
  food: 'Food',
  wood: 'Wood',
  stone: 'Stone',
  tools: 'Tools'
};

export const PROFESSIONS = [
  'farmer',
  'lumberjack',
  'miner',
  'craftsman',
  'merchant',
  'builder',
  'healer',
  'elder',
  'child'
] as const;
export type Profession = (typeof PROFESSIONS)[number];

export const PROFESSION_LABELS: Record<Profession, string> = {
  farmer: 'Farmer',
  lumberjack: 'Lumberjack',
  miner: 'Miner',
  craftsman: 'Craftsman',
  merchant: 'Merchant',
  builder: 'Builder',
  healer: 'Healer',
  elder: 'Elder',
  child: 'Child'
};

export const TRAITS = [
  'greed',
  'ambition',
  'empathy',
  'honesty',
  'aggression',
  'courage',
  'loyalty',
  'curiosity',
  'sociability',
  'diligence'
] as const;
export type Trait = (typeof TRAITS)[number];

export const NEEDS = [
  'hunger',
  'energy',
  'health',
  'safety',
  'happiness',
  'social',
  'purpose'
] as const;
export type Need = (typeof NEEDS)[number];

export const RELATIONSHIP_DIMENSIONS = [
  'affection',
  'trust',
  'respect',
  'fear',
  'resentment'
] as const;
export type RelationshipDimension = (typeof RELATIONSHIP_DIMENSIONS)[number];

export const ACTION_TYPES = [
  'idle',
  'eat',
  'sleep',
  'work',
  'travel',
  'gather',
  'sell',
  'buy',
  'socialize',
  'pray',
  'flee',
  'repair',
  'seekTreatment',
  'help',
  'obey',
  'resist',
  'wander'
] as const;
export type ActionType = (typeof ACTION_TYPES)[number];

/** Strategic goals are intentionally small and whitelisted. */
export const GOALS = ['work', 'trade', 'socialize', 'pray', 'save', 'share', 'explore'] as const;
export type Goal = (typeof GOALS)[number];

export const TERRAIN_KINDS = ['grass', 'forest', 'water', 'road', 'farm', 'rock', 'sand'] as const;
export type TerrainKind = (typeof TERRAIN_KINDS)[number];

export const PAINTABLE_TERRAIN_KINDS = ['grass', 'forest', 'farm', 'road', 'rock'] as const;

export const STRUCTURE_TYPES = [
  'house',
  'farm',
  'market',
  'workshop',
  'shrine',
  'storehouse',
  'well',
  'mill',
  'tavern',
  'chapel'
] as const;
export type StructureType = (typeof STRUCTURE_TYPES)[number];

export const STRUCTURE_LABELS: Record<StructureType, string> = {
  house: 'House',
  farm: 'Farm',
  market: 'Market',
  workshop: 'Workshop',
  shrine: 'Shrine',
  storehouse: 'Storehouse',
  well: 'Well',
  mill: 'Mill',
  tavern: 'Tavern',
  chapel: 'Chapel'
};

export const WEATHER_KINDS = ['clear', 'rain', 'drought'] as const;
export type WeatherKind = (typeof WEATHER_KINDS)[number];

export const PRAYER_KINDS = ['food', 'healing', 'rain', 'safety', 'fairness'] as const;
export type PrayerKind = (typeof PRAYER_KINDS)[number];

export const PRAYER_STATUSES = ['open', 'granted', 'denied', 'expired'] as const;
export type PrayerStatus = (typeof PRAYER_STATUSES)[number];

export const EVENT_VISIBILITY = ['public', 'witnessed', 'hidden'] as const;
export type EventVisibility = (typeof EVENT_VISIBILITY)[number];

export const COMMAND_SOURCES = ['player', 'ai', 'simulation', 'replay', 'system'] as const;
export type CommandSource = (typeof COMMAND_SOURCES)[number];

export const DIFFICULTY_PRESETS = [
  'new-beginnings',
  'last-harvest',
  'golden-village',
  'paradise',
  'everyone-for-themselves'
] as const;
export type PresetId = (typeof DIFFICULTY_PRESETS)[number];

export const PRESET_LABELS: Record<PresetId, string> = {
  'new-beginnings': 'New Beginnings',
  'last-harvest': 'Last Harvest',
  'golden-village': 'Golden Village',
  paradise: 'Paradise',
  'everyone-for-themselves': 'Everyone for Themselves'
};

export const DEFAULT_GOOD_PRICES: Record<Good, number> = {
  food: 4,
  wood: 3,
  stone: 5,
  tools: 14
};

export const RESOURCE_LABELS = { money: 'coins' } as const;
