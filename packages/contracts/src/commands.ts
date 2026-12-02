import { z } from 'zod';
import {
  COMMAND_SOURCES,
  GOALS,
  GOODS,
  MAX_COMMANDS_PER_BATCH,
  MAX_CITIZENS,
  MAX_SPAWN_AMOUNT,
  PAINTABLE_TERRAIN_KINDS,
  PROFESSIONS,
  RELATIONSHIP_DIMENSIONS,
  STRUCTURE_TYPES,
  TRAITS,
  WEATHER_KINDS
} from './constants.js';
import { gameEventSchema, positionSchema } from './schemas.js';

const commandBase = {
  commandId: z.string().min(1).max(64),
  source: z.enum(COMMAND_SOURCES),
  requestedTick: z.number().int().min(0).optional(),
  label: z.string().max(120).optional()
};

const amount = z.number().int().min(1).max(MAX_SPAWN_AMOUNT);
const radius = z.number().int().min(0).max(6);

export const moveEntityCommandSchema = z.object({
  ...commandBase,
  type: z.literal('moveEntity'),
  entityKind: z.enum(['character', 'structure']),
  entityId: z.string().min(1).max(40),
  to: positionSchema
});

export const spawnResourceCommandSchema = z.object({
  ...commandBase,
  type: z.literal('spawnResource'),
  good: z.enum(GOODS),
  amount,
  at: positionSchema
});

export const spawnCitizenCommandSchema = z.object({
  ...commandBase,
  type: z.literal('spawnCitizen'),
  at: positionSchema,
  name: z.string().min(1).max(40).optional(),
  profession: z.enum(PROFESSIONS).optional()
});

export const placeStructureCommandSchema = z.object({
  ...commandBase,
  type: z.literal('placeStructure'),
  structureType: z.enum(STRUCTURE_TYPES),
  at: positionSchema
});

export const paintTerrainCommandSchema = z.object({
  ...commandBase,
  type: z.literal('paintTerrain'),
  terrainKind: z.enum(PAINTABLE_TERRAIN_KINDS),
  at: positionSchema,
  radius
});

export const paintFertilityCommandSchema = z.object({
  ...commandBase,
  type: z.literal('paintFertility'),
  at: positionSchema,
  radius,
  fertility: z.number().int().min(0).max(100)
});

export const setWeatherCommandSchema = z.object({
  ...commandBase,
  type: z.literal('setWeather'),
  weatherKind: z.enum(WEATHER_KINDS),
  durationMinutes: z.number().int().min(1).max(10_080)
});

export const blessCommandSchema = z.object({
  ...commandBase,
  type: z.literal('bless'),
  targetId: z.string().min(1).max(40),
  blessing: z.enum(['heal', 'mood', 'yield'])
});

export const curseCommandSchema = z.object({
  ...commandBase,
  type: z.literal('curse'),
  targetId: z.string().min(1).max(40),
  curse: z.enum(['mood', 'luck', 'productivity']),
  durationMinutes: z.number().int().min(30).max(10_080)
});

export const setTraitCommandSchema = z.object({
  ...commandBase,
  type: z.literal('setTrait'),
  targetId: z.string().min(1).max(40),
  trait: z.enum(TRAITS),
  value: z.number().int().min(0).max(100)
});

export const setRelationshipCommandSchema = z.object({
  ...commandBase,
  type: z.literal('setRelationship'),
  fromId: z.string().min(1).max(40),
  toId: z.string().min(1).max(40),
  dimension: z.enum(RELATIONSHIP_DIMENSIONS),
  value: z.number().int().min(0).max(100)
});

export const setProfessionCommandSchema = z.object({
  ...commandBase,
  type: z.literal('setProfession'),
  targetId: z.string().min(1).max(40),
  profession: z.enum(PROFESSIONS)
});

export const giveItemCommandSchema = z.object({
  ...commandBase,
  type: z.literal('giveItem'),
  targetId: z.string().min(1).max(40),
  good: z.enum(GOODS),
  amount
});

export const startFireCommandSchema = z.object({
  ...commandBase,
  type: z.literal('startFire'),
  at: positionSchema,
  radius: z.number().int().min(0).max(3)
});

export const suggestGoalCommandSchema = z.object({
  ...commandBase,
  type: z.literal('suggestGoal'),
  targetId: z.string().min(1).max(40),
  goal: z.enum(GOALS)
});

export const divineCommandCommandSchema = z.object({
  ...commandBase,
  type: z.literal('divineCommand'),
  targetId: z.string().min(1).max(40),
  goal: z.enum(GOALS)
});

export const respondPrayerCommandSchema = z.object({
  ...commandBase,
  type: z.literal('respondPrayer'),
  prayerId: z.string().min(1).max(40),
  response: z.enum(['grant', 'deny', 'ignore'])
});

// Kept as a plain object so it can participate in the discriminated union.
// "At least one field" is enforced by simulation validation instead.
export const setPolicyCommandSchema = z.object({
  ...commandBase,
  type: z.literal('setPolicy'),
  taxRatePercent: z.number().int().min(0).max(40).optional(),
  publicFoodReserve: z.boolean().optional()
});

/**
 * Validated strategic intention. Used by the AI planner and by replay so a
 * model decision becomes an auditable, deterministic input.
 */
export const setPlanCommandSchema = z.object({
  ...commandBase,
  type: z.literal('setPlan'),
  targetId: z.string().min(1).max(40),
  goal: z.enum(GOALS),
  weight: z.number().min(0).max(2),
  durationDays: z.number().int().min(1).max(30),
  rationale: z.string().min(1).max(160)
});

export const commandSchema = z.discriminatedUnion('type', [
  moveEntityCommandSchema,
  spawnResourceCommandSchema,
  spawnCitizenCommandSchema,
  placeStructureCommandSchema,
  paintTerrainCommandSchema,
  paintFertilityCommandSchema,
  setWeatherCommandSchema,
  blessCommandSchema,
  curseCommandSchema,
  setTraitCommandSchema,
  setRelationshipCommandSchema,
  setProfessionCommandSchema,
  giveItemCommandSchema,
  startFireCommandSchema,
  suggestGoalCommandSchema,
  divineCommandCommandSchema,
  respondPrayerCommandSchema,
  setPolicyCommandSchema,
  setPlanCommandSchema
]);

export type Command = z.infer<typeof commandSchema>;
export type CommandType = Command['type'];

export const commandBatchSchema = z.object({
  commands: z.array(commandSchema).min(1).max(MAX_COMMANDS_PER_BATCH)
});

export type CommandBatch = z.infer<typeof commandBatchSchema>;

export const commandIssueSchema = z.object({
  commandId: z.string().max(64),
  index: z.number().int().min(0),
  code: z.string().max(48),
  message: z.string().max(200)
});

export type CommandIssue = z.infer<typeof commandIssueSchema>;

export const commandResultSchema = z.union([
  z.object({
    ok: z.literal(true),
    revision: z.number().int().min(0),
    applied: z.number().int().min(0),
    events: z.array(gameEventSchema),
    message: z.string().max(200)
  }),
  z.object({
    ok: z.literal(false),
    revision: z.number().int().min(0),
    issues: z.array(commandIssueSchema).min(1)
  })
]);

export type CommandResult = z.infer<typeof commandResultSchema>;

export const commandPreviewSchema = z.object({
  ok: z.boolean(),
  revision: z.number().int().min(0),
  issues: z.array(commandIssueSchema),
  affectedCharacters: z.number().int().min(0),
  affectedStructures: z.number().int().min(0),
  affectedTiles: z.number().int().min(0),
  summary: z.string().max(300)
});

export type CommandPreview = z.infer<typeof commandPreviewSchema>;

export const replayEntrySchema = z.object({
  tick: z.number().int().min(0),
  sequence: z.number().int().min(0),
  command: commandSchema
});

export type ReplayEntry = z.infer<typeof replayEntrySchema>;

export const replayFileSchema = z.object({
  format: z.literal('genesis-replay'),
  protocolVersion: z.number().int().min(1),
  seed: z.number().int().min(0),
  preset: z.string().max(48),
  population: z.number().int().min(1).max(200),
  width: z.number().int().min(16).max(128),
  height: z.number().int().min(16).max(128),
  startingStateHash: z.string().max(64),
  entries: z.array(replayEntrySchema).max(100_000),
  finalTick: z.number().int().min(0),
  finalHash: z.string().max(64).nullable()
});

export type ReplayFile = z.infer<typeof replayFileSchema>;

export const aiCommandProposalSchema = z.object({
  command: commandSchema,
  explanation: z.string().max(200),
  confidence: z.number().min(0).max(1)
});

export type AiCommandProposal = z.infer<typeof aiCommandProposalSchema>;

export const aiCommandProposalResponseSchema = z.object({
  ok: z.boolean(),
  proposals: z.array(aiCommandProposalSchema).max(8),
  issues: z.array(commandIssueSchema),
  preview: commandPreviewSchema.nullable(),
  message: z.string().max(300)
});

export type AiCommandProposalResponse = z.infer<typeof aiCommandProposalResponseSchema>;

export const MAX_CITIZENS_LIMIT = MAX_CITIZENS;
