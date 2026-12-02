import { z } from 'zod';
import {
  ACTION_TYPES,
  EVENT_VISIBILITY,
  GOALS,
  GOODS,
  NEEDS,
  PRAYER_KINDS,
  PRAYER_STATUSES,
  PROFESSIONS,
  RELATIONSHIP_DIMENSIONS,
  SCHEMA_VERSION,
  STRUCTURE_TYPES,
  TERRAIN_KINDS,
  TRAITS,
  WEATHER_KINDS
} from './constants.js';

const percentage = z.number().min(0).max(100);
const score = z.number().int().min(0).max(100);
const money = z.number().int().min(0).max(1_000_000_000);
const quantity = z.number().int().min(0).max(1_000_000);

export const positionSchema = z.object({
  x: z.number().int().min(0).max(511),
  y: z.number().int().min(0).max(511)
});

export type Position = z.infer<typeof positionSchema>;

export const terrainTileSchema = z.object({
  height: z.number().min(0).max(2),
  kind: z.enum(TERRAIN_KINDS),
  fertility: percentage,
  passable: z.boolean(),
  structureId: z.string().max(40).nullable()
});

export type TerrainTile = z.infer<typeof terrainTileSchema>;

export const traitsSchema = z.object({
  greed: score,
  ambition: score,
  empathy: score,
  honesty: score,
  aggression: score,
  courage: score,
  loyalty: score,
  curiosity: score,
  sociability: score,
  diligence: score
});

export type Traits = z.infer<typeof traitsSchema>;

export const needsSchema = z.object({
  hunger: percentage,
  energy: percentage,
  health: percentage,
  safety: percentage,
  happiness: percentage,
  social: percentage,
  purpose: percentage
});

export type Needs = z.infer<typeof needsSchema>;

export const skillsSchema = z.object({
  farming: score,
  crafting: score,
  trading: score,
  leadership: score
});

export type Skills = z.infer<typeof skillsSchema>;

export const inventorySchema = z.object({
  food: quantity,
  wood: quantity,
  stone: quantity,
  tools: quantity
});

export type Inventory = z.infer<typeof inventorySchema>;
export type InventoryKey = keyof Inventory;

export const relationshipSchema = z.object({
  affection: percentage,
  trust: percentage,
  respect: percentage,
  fear: percentage,
  resentment: percentage
});

export type Relationship = z.infer<typeof relationshipSchema>;

export const divineStateSchema = z.object({
  belief: percentage,
  devotion: percentage,
  gratitude: percentage,
  fear: percentage,
  benevolence: percentage,
  reliability: percentage
});

export type DivineState = z.infer<typeof divineStateSchema>;

export const memorySchema = z.object({
  id: z.number().int().min(0),
  eventId: z.number().int().min(0).nullable(),
  tick: z.number().int().min(0),
  type: z.string().min(1).max(64),
  subjectId: z.string().max(40).nullable(),
  impact: z.number().min(-100).max(100),
  importance: z.number().int().min(1).max(5),
  source: z.enum(['direct', 'witness', 'testimony'])
});

export type Memory = z.infer<typeof memorySchema>;

export const planSchema = z.object({
  goal: z.enum(GOALS),
  weight: z.number().min(0).max(2),
  createdTick: z.number().int().min(0),
  expiresTick: z.number().int().min(0),
  source: z.enum(['procedural', 'ai', 'player']),
  rationale: z.string().max(160).optional()
});

export type Plan = z.infer<typeof planSchema>;

export const actionTypeSchema = z.enum(ACTION_TYPES);
export type ActionTypeName = z.infer<typeof actionTypeSchema>;

export const actionStateSchema = z.object({
  type: actionTypeSchema,
  phase: z.enum(['travel', 'acting']),
  startedTick: z.number().int().min(0),
  endsTick: z.number().int().min(0),
  targetPos: positionSchema.nullable(),
  targetId: z.string().max(40).nullable(),
  path: z.array(positionSchema).max(8192),
  pathIndex: z.number().int().min(0),
  /** Set when a character claims a structure or market work slot. */
  reservation: z.string().max(80).nullable()
});

export type ActionState = z.infer<typeof actionStateSchema>;

export const decisionTraceSchema = z.object({
  chosenType: z.string().max(32),
  reason: z.string().max(200),
  score: z.number(),
  alternatives: z
    .array(z.object({ type: z.string().max(32), score: z.number() }))
    .max(10)
});

export type DecisionTrace = z.infer<typeof decisionTraceSchema>;

export const characterSchema = z.object({
  id: z.string().min(1).max(40),
  name: z.string().min(1).max(48),
  age: z.number().int().min(1).max(120),
  profession: z.enum(PROFESSIONS),
  appearanceSeed: z.number().int().min(0).max(1_000_000),
  pos: positionSchema,
  prevPos: positionSchema,
  facing: z.enum(['n', 'e', 's', 'w']),
  homeId: z.string().max(40).nullable(),
  workplaceId: z.string().max(40).nullable(),
  traits: traitsSchema,
  needs: needsSchema,
  skills: skillsSchema,
  inventory: inventorySchema,
  money,
  action: actionStateSchema.nullable(),
  nextDecisionTick: z.number().int().min(0),
  relationships: z.record(z.string(), relationshipSchema),
  divine: divineStateSchema,
  memories: z.array(memorySchema).max(50),
  plan: planSchema.nullable(),
  lastDecision: decisionTraceSchema.nullable(),
  /** A divine suggestion waiting to be considered at the next decision. */
  pendingSuggestion: z
    .object({
      goal: z.enum(GOALS),
      mode: z.enum(['influence', 'command']),
      issuedBy: z.string().max(40),
      issuedTick: z.number().int().min(0)
    })
    .nullable()
});

export type Character = z.infer<typeof characterSchema>;

export const structureSchema = z.object({
  id: z.string().min(1).max(40),
  type: z.enum(STRUCTURE_TYPES),
  name: z.string().max(48),
  x: z.number().int().min(0).max(511),
  y: z.number().int().min(0).max(511),
  w: z.number().int().min(1).max(12),
  h: z.number().int().min(1).max(12),
  ownerId: z.string().max(40).nullable(),
  condition: percentage,
  lit: z.boolean(),
  builtTick: z.number().int().min(0)
});

export type Structure = z.infer<typeof structureSchema>;

export const marketSchema = z.object({
  inventory: inventorySchema,
  prices: z.object({
    food: z.number().min(1).max(500),
    wood: z.number().min(1).max(500),
    stone: z.number().min(1).max(500),
    tools: z.number().min(1).max(500)
  }),
  cash: money,
  lastUpdateTick: z.number().int().min(0),
  history: z
    .array(
      z.object({
        tick: z.number().int().min(0),
        foodPrice: z.number(),
        foodStock: z.number(),
        cash: z.number()
      })
    )
    .max(72)
});

export type Market = z.infer<typeof marketSchema>;

export const treasurySchema = z.object({
  money,
  foodReserve: quantity,
  taxesCollected: money
});

export type Treasury = z.infer<typeof treasurySchema>;

export const weatherSchema = z.object({
  kind: z.enum(WEATHER_KINDS),
  untilTick: z.number().int().min(0),
  intensity: z.number().min(0).max(1)
});

export type Weather = z.infer<typeof weatherSchema>;

export const prayerSchema = z.object({
  id: z.string().min(1).max(40),
  characterId: z.string().min(1).max(40),
  kind: z.enum(PRAYER_KINDS),
  status: z.enum(PRAYER_STATUSES),
  createdTick: z.number().int().min(0),
  expiresTick: z.number().int().min(0),
  resolvedTick: z.number().int().min(0).nullable(),
  reason: z.string().max(160)
});

export type Prayer = z.infer<typeof prayerSchema>;

export const divineEffectSchema = z.object({
  id: z.string().min(1).max(40),
  kind: z.enum(['blessing', 'curse', 'healing', 'fertility']),
  modifier: z.enum(['mood', 'luck', 'productivity', 'yield', 'health']),
  magnitude: z.number().min(0).max(100),
  targetId: z.string().max(40).nullable(),
  targetPos: positionSchema.nullable(),
  untilTick: z.number().int().min(0),
  grantedByPrayerId: z.string().max(40).nullable()
});

export type DivineEffect = z.infer<typeof divineEffectSchema>;

export const fireSchema = z.object({
  id: z.string().min(1).max(40),
  x: z.number().int().min(0).max(511),
  y: z.number().int().min(0).max(511),
  untilTick: z.number().int().min(0)
});

export type Fire = z.infer<typeof fireSchema>;

export const gameEventSchema = z.object({
  id: z.number().int().min(0),
  tick: z.number().int().min(0),
  type: z.string().min(1).max(48),
  participants: z.array(z.string().max(40)).max(24),
  location: positionSchema.nullable(),
  causes: z.array(z.number().int().min(0)).max(12),
  visibility: z.enum(EVENT_VISIBILITY),
  importance: z.number().int().min(1).max(5),
  message: z.string().max(240),
  payload: z.record(
    z.string(),
    z.union([z.string(), z.number(), z.boolean(), z.null()])
  )
});

export type GameEvent = z.infer<typeof gameEventSchema>;

export const ledgerSchema = z.object({
  sources: z.record(z.string(), z.number()),
  sinks: z.record(z.string(), z.number())
});

export type Ledger = z.infer<typeof ledgerSchema>;

export const policySchema = z.object({
  taxRatePercent: z.number().int().min(0).max(40),
  publicFoodReserve: z.boolean()
});

export type Policy = z.infer<typeof policySchema>;

export const worldStateSchema = z
  .object({
    schemaVersion: z.literal(SCHEMA_VERSION),
    settlementName: z.string().min(1).max(48),
    seed: z.number().int().min(0).max(2 ** 32 - 1),
    rngState: z.number().int().min(0).max(2 ** 32 - 1),
    revision: z.number().int().min(0),
    terrainVersion: z.number().int().min(0),
    tick: z.number().int().min(0),
    width: z.number().int().min(16).max(128),
    height: z.number().int().min(16).max(128),
    terrain: z.array(terrainTileSchema).max(16384),
    structures: z.array(structureSchema).max(400),
    characters: z.array(characterSchema).max(200),
    market: marketSchema,
    treasury: treasurySchema,
    weather: weatherSchema,
    effects: z.array(divineEffectSchema).max(200),
    fires: z.array(fireSchema).max(300),
    prayers: z.array(prayerSchema).max(24),
    events: z.array(gameEventSchema).max(600),
    ledger: ledgerSchema,
    policy: policySchema,
    nextEventId: z.number().int().min(1),
    nextCharacterSeq: z.number().int().min(1),
    nextStructureSeq: z.number().int().min(1),
    nextPrayerSeq: z.number().int().min(1),
    nextEffectSeq: z.number().int().min(1),
    nextFireSeq: z.number().int().min(1),
    nextMemorySeq: z.number().int().min(1)
  })
  .superRefine((state, ctx) => {
    if (state.terrain.length !== state.width * state.height) {
      ctx.addIssue({
        code: z.ZodIssueCode.custom,
        path: ['terrain'],
        message: `terrain must contain exactly ${state.width * state.height} tiles`
      });
    }
    for (const character of state.characters) {
      if (character.pos.x >= state.width || character.pos.y >= state.height) {
        ctx.addIssue({
          code: z.ZodIssueCode.custom,
          path: ['characters', character.id, 'pos'],
          message: 'character position outside world bounds'
        });
        break;
      }
    }
    const eventIds = new Set(state.events.map((event) => event.id));
    for (const event of state.events) {
      for (const cause of event.causes) {
        if (!eventIds.has(cause)) {
          ctx.addIssue({
            code: z.ZodIssueCode.custom,
            path: ['events', event.id, 'causes'],
            message: `cause ${cause} does not reference a retained event`
          });
          return;
        }
      }
    }
  });

export type WorldState = z.infer<typeof worldStateSchema>;

export const snapshotSchema = z.object({
  schemaVersion: z.literal(SCHEMA_VERSION),
  savedAt: z.string().max(40).optional(),
  label: z.string().max(80).optional(),
  state: worldStateSchema
});

export type Snapshot = z.infer<typeof snapshotSchema>;

/** Helper used by tests and inspector code. */
export function emptyInventory(): Inventory {
  return { food: 0, wood: 0, stone: 0, tools: 0 };
}

export function tileIndex(width: number, x: number, y: number): number {
  return y * width + x;
}

export function inBounds(width: number, height: number, pos: Position): boolean {
  return pos.x >= 0 && pos.y >= 0 && pos.x < width && pos.y < height;
}

export const NEED_LABELS: Record<(typeof NEEDS)[number], string> = {
  hunger: 'Hunger',
  energy: 'Energy',
  health: 'Health',
  safety: 'Safety',
  happiness: 'Happiness',
  social: 'Social',
  purpose: 'Purpose'
};

export const TRAIT_LABELS: Record<(typeof TRAITS)[number], string> = {
  greed: 'Greed',
  ambition: 'Ambition',
  empathy: 'Empathy',
  honesty: 'Honesty',
  aggression: 'Aggression',
  courage: 'Courage',
  loyalty: 'Loyalty',
  curiosity: 'Curiosity',
  sociability: 'Sociability',
  diligence: 'Diligence'
};

export { GOODS, NEEDS, TRAITS, RELATIONSHIP_DIMENSIONS };
