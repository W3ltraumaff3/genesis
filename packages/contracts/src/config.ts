import { z } from 'zod';
import {
  DEFAULT_POPULATION,
  DEFAULT_SEED,
  DEFAULT_WORLD_SIZE,
  DIFFICULTY_PRESETS
} from './constants.js';

export const aiProfileSchema = z.object({
  maxConcurrent: z.number().int().min(1).max(4),
  maxQueue: z.number().int().min(1).max(100),
  reservedPlayerQueueSlots: z.number().int().min(0).max(10),
  requestTimeoutSeconds: z.number().int().min(5).max(600),
  backgroundExpirySeconds: z.number().int().min(5).max(600),
  retries: z.number().int().min(0).max(3),
  maxStrategicRequestsPerCitizenPerGameDay: z.number().int().min(0).max(10),
  disableBackgroundAboveSpeed: z.number().min(0).max(100),
  disableBackgroundInHeadless: z.boolean(),
  cloudFallback: z.literal(false),
  maxStartsRollingHour: z.number().int().min(0).max(1000),
  targetDutyFraction: z.number().min(0).max(0.9),
  minStartIntervalSeconds: z.number().min(0).max(600),
  contextTokens: z.number().int().min(512).max(131_072),
  maxGeneratedTokens: z.number().int().min(32).max(8192),
  maxTotalTokensRollingHour: z.number().int().min(0).max(10_000_000),
  keepAlive: z.string().min(1).max(16),
  suggestedFpsCap: z.number().int().min(15).max(144),
  /** Share of the hourly start and token caps that background work may not use. */
  playerReserveFraction: z.number().min(0).max(0.9).default(0.2)
});

export type AiProfile = z.infer<typeof aiProfileSchema>;

export const DEFAULT_AI_PROFILES: Record<string, AiProfile> = {
  sameMachineEco: {
    maxConcurrent: 1,
    maxQueue: 10,
    reservedPlayerQueueSlots: 2,
    requestTimeoutSeconds: 120,
    backgroundExpirySeconds: 90,
    retries: 0,
    maxStrategicRequestsPerCitizenPerGameDay: 1,
    disableBackgroundAboveSpeed: 5,
    disableBackgroundInHeadless: true,
    cloudFallback: false,
    maxStartsRollingHour: 12,
    targetDutyFraction: 0.1,
    minStartIntervalSeconds: 60,
    contextTokens: 4096,
    maxGeneratedTokens: 256,
    maxTotalTokensRollingHour: 24_000,
    keepAlive: '2m',
    suggestedFpsCap: 30,
    playerReserveFraction: 0.2
  },
  sameMachineBalanced: {
    maxConcurrent: 1,
    maxQueue: 10,
    reservedPlayerQueueSlots: 2,
    requestTimeoutSeconds: 120,
    backgroundExpirySeconds: 90,
    retries: 0,
    maxStrategicRequestsPerCitizenPerGameDay: 1,
    disableBackgroundAboveSpeed: 5,
    disableBackgroundInHeadless: true,
    cloudFallback: false,
    maxStartsRollingHour: 30,
    targetDutyFraction: 0.2,
    minStartIntervalSeconds: 60,
    contextTokens: 4096,
    maxGeneratedTokens: 512,
    maxTotalTokensRollingHour: 100_000,
    keepAlive: '5m',
    suggestedFpsCap: 30,
    playerReserveFraction: 0.2
  },
  sameMachinePlayerFirst: {
    maxConcurrent: 1,
    maxQueue: 40,
    reservedPlayerQueueSlots: 5,
    requestTimeoutSeconds: 90,
    backgroundExpirySeconds: 300,
    retries: 0,
    maxStrategicRequestsPerCitizenPerGameDay: 2,
    disableBackgroundAboveSpeed: 5,
    disableBackgroundInHeadless: true,
    cloudFallback: false,
    maxStartsRollingHour: 240,
    targetDutyFraction: 0.35,
    minStartIntervalSeconds: 5,
    contextTokens: 8192,
    maxGeneratedTokens: 512,
    maxTotalTokensRollingHour: 600_000,
    keepAlive: '30m',
    suggestedFpsCap: 60,
    playerReserveFraction: 0.2
  },
  remoteBalanced: {
    maxConcurrent: 1,
    maxQueue: 10,
    reservedPlayerQueueSlots: 2,
    requestTimeoutSeconds: 120,
    backgroundExpirySeconds: 90,
    retries: 0,
    maxStrategicRequestsPerCitizenPerGameDay: 1,
    disableBackgroundAboveSpeed: 5,
    disableBackgroundInHeadless: true,
    cloudFallback: false,
    maxStartsRollingHour: 30,
    targetDutyFraction: 0.2,
    minStartIntervalSeconds: 60,
    contextTokens: 4096,
    maxGeneratedTokens: 512,
    maxTotalTokensRollingHour: 100_000,
    keepAlive: '15m',
    suggestedFpsCap: 60,
    playerReserveFraction: 0.2
  },
  dedicatedIntensive: {
    maxConcurrent: 1,
    maxQueue: 10,
    reservedPlayerQueueSlots: 2,
    requestTimeoutSeconds: 120,
    backgroundExpirySeconds: 90,
    retries: 0,
    maxStrategicRequestsPerCitizenPerGameDay: 1,
    disableBackgroundAboveSpeed: 5,
    disableBackgroundInHeadless: true,
    cloudFallback: false,
    maxStartsRollingHour: 60,
    targetDutyFraction: 0.4,
    minStartIntervalSeconds: 30,
    contextTokens: 8192,
    maxGeneratedTokens: 512,
    maxTotalTokensRollingHour: 250_000,
    keepAlive: '15m',
    suggestedFpsCap: 60,
    playerReserveFraction: 0.2
  }
};

export const aiConfigSchema = z.object({
  enabled: z.boolean().default(false),
  provider: z.enum(['ollama', 'llamacpp', 'mock', 'disabled']).default('ollama'),
  endpoint: z.string().url().max(300).default('http://127.0.0.1:11434'),
  model: z.string().max(120).default('qwen3.8:27b-mtp-q4_K_M'),
  profile: z.string().min(1).max(40).default('sameMachineEco'),
  profiles: z.record(z.string(), aiProfileSchema).default(DEFAULT_AI_PROFILES),
  features: z
    .object({
      strategicIntent: z.boolean().default(true),
      playerDialogue: z.boolean().default(true),
      naturalLanguageGodCommands: z.boolean().default(true),
      politics: z.boolean().default(false),
      narrativeReports: z.boolean().default(false)
    })
    .prefault({}),
  cloud: z
    .object({
      enabled: z.boolean().default(false),
      maxDailyUsd: z.number().min(0).max(1000).default(1),
      maxTotalUsd: z.number().min(0).max(1000).default(5)
    })
    .prefault({})
});

export type AiConfig = z.infer<typeof aiConfigSchema>;

export const graphicsConfigSchema = z.object({
  quality: z.enum(['low', 'medium', 'high']).default('medium'),
  fpsCap: z.number().int().min(15).max(144).default(30),
  shadowQuality: z.enum(['off', 'low', 'medium', 'high']).default('medium'),
  resolutionScale: z.number().min(0.5).max(1.5).default(1),
  vegetationDensity: z.number().min(0.2).max(1.5).default(1)
});

export type GraphicsConfig = z.infer<typeof graphicsConfigSchema>;

export const serverConfigSchema = z.object({
  host: z.string().min(1).max(120).default('127.0.0.1'),
  port: z.number().int().min(1).max(65535).default(3000),
  allowRemoteAccess: z.boolean().default(false),
  pauseWhenNoClients: z.boolean().default(true),
  maxSaveFiles: z.number().int().min(1).max(200).default(30),
  maxSaveBytes: z.number().int().min(1024).max(64 * 1024 * 1024).default(16 * 1024 * 1024)
});

export type ServerConfig = z.infer<typeof serverConfigSchema>;

export const worldConfigSchema = z.object({
  width: z.number().int().min(32).max(128).default(DEFAULT_WORLD_SIZE),
  height: z.number().int().min(32).max(128).default(DEFAULT_WORLD_SIZE),
  initialPopulation: z.number().int().min(5).max(120).default(DEFAULT_POPULATION),
  seed: z.number().int().min(0).max(2 ** 32 - 1).default(DEFAULT_SEED),
  preset: z.enum(DIFFICULTY_PRESETS).default('new-beginnings'),
  speed: z.number().min(0).max(100).default(1)
});

export type WorldConfig = z.infer<typeof worldConfigSchema>;

export const godModeConfigSchema = z.object({
  faithCostsEnabled: z.boolean().default(false),
  confirmLargeDestructiveActions: z.boolean().default(true),
  allowDirectOverrides: z.boolean().default(true)
});

export type GodModeConfig = z.infer<typeof godModeConfigSchema>;

export const runtimeConfigSchema = z.object({
  server: serverConfigSchema.prefault({}),
  world: worldConfigSchema.prefault({}),
  graphics: graphicsConfigSchema.prefault({}),
  ai: aiConfigSchema.prefault({}),
  godMode: godModeConfigSchema.prefault({})
});

export type RuntimeConfig = z.infer<typeof runtimeConfigSchema>;

export const defaultRuntimeConfig: RuntimeConfig = runtimeConfigSchema.parse({});

/** AI provider status exposed to the UI. Never contains prompts or secrets. */
export const aiStatusSchema = z.object({
  enabled: z.boolean(),
  provider: z.enum(['ollama', 'llamacpp', 'mock', 'disabled']),
  model: z.string().max(120),
  endpoint: z.string().max(300),
  healthy: z.boolean(),
  paused: z.boolean(),
  queueDepth: z.number().int().min(0),
  inFlightPurpose: z.string().max(80).nullable(),
  startsLastHour: z.number().int().min(0),
  maxStartsPerHour: z.number().int().min(0),
  tokensLastHour: z.number().int().min(0),
  maxTokensPerHour: z.number().int().min(0),
  dutyFraction: z.number().min(0).max(1),
  targetDutyFraction: z.number().min(0).max(1),
  nextEligibleInMs: z.number().int().min(0),
  lastLatencyMs: z.number().int().min(0).nullable(),
  lastError: z.string().max(200).nullable(),
  circuitOpenUntil: z.number().int().min(0).nullable(),
  rejectedLastHour: z.number().int().min(0),
  expiredLastHour: z.number().int().min(0)
});

export type AiStatus = z.infer<typeof aiStatusSchema>;

export function defaultAiStatus(): AiStatus {
  return {
    enabled: false,
    provider: 'disabled',
    model: '',
    endpoint: '',
    healthy: false,
    paused: false,
    queueDepth: 0,
    inFlightPurpose: null,
    startsLastHour: 0,
    maxStartsPerHour: 0,
    tokensLastHour: 0,
    maxTokensPerHour: 0,
    dutyFraction: 0,
    targetDutyFraction: 0,
    nextEligibleInMs: 0,
    lastLatencyMs: null,
    lastError: null,
    circuitOpenUntil: null,
    rejectedLastHour: 0,
    expiredLastHour: 0
  };
}

export const providerTestResultSchema = z.object({
  ok: z.boolean(),
  endpoint: z.string().max(300),
  latencyMs: z.number().int().min(0).nullable(),
  models: z.array(z.string().max(160)).max(200),
  message: z.string().max(300)
});

export type ProviderTestResult = z.infer<typeof providerTestResultSchema>;
