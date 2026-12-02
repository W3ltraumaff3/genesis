import { z } from 'zod';
import { PROTOCOL_VERSION, SPEED_PRESETS } from './constants.js';
import { commandBatchSchema, commandIssueSchema, commandResultSchema, commandSchema } from './commands.js';
import { aiStatusSchema } from './config.js';
import {
  characterSchema,
  divineEffectSchema,
  fireSchema,
  gameEventSchema,
  marketSchema,
  policySchema,
  prayerSchema,
  structureSchema,
  terrainTileSchema,
  treasurySchema,
  weatherSchema,
  worldStateSchema
} from './schemas.js';

/**
 * WebSocket protocol. The server owns the simulation; the browser is a view
 * plus an input source. Every command is re-validated server-side.
 */

export const clientHelloSchema = z.object({
  type: z.literal('hello'),
  protocolVersion: z.number().int().min(1),
  clientVersion: z.string().max(40).optional()
});

export const clientCommandSchema = z.object({
  type: z.literal('command'),
  command: commandSchema
});

export const clientCommandBatchSchema = z.object({
  type: z.literal('commandBatch'),
  commands: commandBatchSchema.shape.commands
});

export const clientSetSpeedSchema = z.object({
  type: z.literal('setSpeed'),
  speed: z.union([z.literal(0), z.literal(1), z.literal(2), z.literal(5), z.literal(20), z.literal(100)])
});

export const clientPingSchema = z.object({ type: z.literal('ping') });
export const clientResyncSchema = z.object({ type: z.literal('resync') });

export const clientMessageSchema = z.discriminatedUnion('type', [
  clientHelloSchema,
  clientCommandSchema,
  clientCommandBatchSchema,
  clientSetSpeedSchema,
  clientPingSchema,
  clientResyncSchema
]);

export type ClientMessage = z.infer<typeof clientMessageSchema>;

export const serverHelloSchema = z.object({
  type: z.literal('hello'),
  protocolVersion: z.literal(PROTOCOL_VERSION),
  serverTime: z.number().int(),
  worldId: z.string().max(80),
  speed: z.number().min(0).max(100),
  paused: z.boolean()
});

export const serverSnapshotSchema = z.object({
  type: z.literal('snapshot'),
  revision: z.number().int().min(0),
  state: worldStateSchema,
  ai: aiStatusSchema,
  speed: z.number().min(0).max(100),
  paused: z.boolean()
});

export const serverDeltaSchema = z.object({
  type: z.literal('delta'),
  revision: z.number().int().min(0),
  tick: z.number().int().min(0),
  population: z.number().int().min(0),
  speed: z.number().min(0).max(100),
  paused: z.boolean(),
  /** Characters changed since the previous delta. */
  characters: z.array(characterSchema).max(200),
  removedCharacterIds: z.array(z.string().max(40)).max(200),
  /** null means unchanged since the previous message. */
  structures: z.array(structureSchema).max(400).nullable(),
  market: marketSchema,
  treasury: treasurySchema,
  weather: weatherSchema,
  policy: policySchema,
  fires: z.array(fireSchema).max(300),
  effects: z.array(divineEffectSchema).max(200),
  prayers: z.array(prayerSchema).max(24),
  events: z.array(gameEventSchema).max(200),
  /** Only present when terrain changed. */
  terrain: z
    .object({
      version: z.number().int().min(0),
      width: z.number().int().min(16).max(128),
      height: z.number().int().min(16).max(128),
      tiles: z.array(terrainTileSchema).max(16384)
    })
    .nullable(),
  ai: aiStatusSchema
});

export const serverCommandAckSchema = z.object({
  type: z.literal('commandAck'),
  commandId: z.string().max(64).nullable(),
  result: commandResultSchema
});

export const serverCommandRejectedSchema = z.object({
  type: z.literal('commandRejected'),
  issues: z.array(commandIssueSchema).min(1)
});

export const serverErrorSchema = z.object({
  type: z.literal('error'),
  code: z.string().max(48),
  message: z.string().max(300)
});

export const serverResyncRequiredSchema = z.object({
  type: z.literal('resyncRequired'),
  reason: z.string().max(120)
});

export const serverPongSchema = z.object({ type: z.literal('pong'), serverTime: z.number().int() });

export const serverAiStatusSchema = z.object({
  type: z.literal('aiStatus'),
  ai: aiStatusSchema
});

export const serverMessageSchema = z.discriminatedUnion('type', [
  serverHelloSchema,
  serverSnapshotSchema,
  serverDeltaSchema,
  serverCommandAckSchema,
  serverCommandRejectedSchema,
  serverErrorSchema,
  serverResyncRequiredSchema,
  serverPongSchema,
  serverAiStatusSchema
]);

export type ServerMessage = z.infer<typeof serverMessageSchema>;
export type ServerDelta = z.infer<typeof serverDeltaSchema>;
export type ServerSnapshot = z.infer<typeof serverSnapshotSchema>;

export type ClientHello = z.infer<typeof clientHelloSchema>;
export type ClientCommand = z.infer<typeof clientCommandSchema>;
export type ClientCommandBatch = z.infer<typeof clientCommandBatchSchema>;
export type ClientSetSpeed = z.infer<typeof clientSetSpeedSchema>;

export const VALID_SPEEDS = SPEED_PRESETS;
export type ValidSpeed = (typeof SPEED_PRESETS)[number];
