import type { AiProfile, AiStatus } from '@genesis/contracts';

export type ProviderKind = 'ollama' | 'llamacpp' | 'mock' | 'disabled';

/** P0 player interaction, P1 major event, P2 strategy, P3 reflection, P4 narrative. */
export type AiPriority = 0 | 1 | 2 | 3 | 4;

export interface ProviderRequest {
  id: string;
  worldId: string;
  purpose: string;
  priority: AiPriority;
  subjectKey: string;
  system: string;
  prompt: string;
  maxOutputTokens: number;
  contextTokens: number;
  createdAtMs: number;
  expiresAtMs: number;
  jsonFormat: boolean;
  /** Optional JSON schema for structured outputs (Ollama format field). */
  jsonSchema?: Record<string, unknown> | null;
}

export interface ProviderCompletion {
  ok: boolean;
  text: string;
  inputTokens: number;
  outputTokens: number;
  latencyMs: number;
  error?: string;
  malformed?: boolean;
}

export interface ProviderHealth {
  ok: boolean;
  latencyMs: number | null;
  message?: string;
}

export interface ReasoningProvider {
  readonly kind: ProviderKind;
  readonly model: string;
  readonly endpoint: string;
  health(signal?: AbortSignal): Promise<ProviderHealth>;
  listModels(signal?: AbortSignal): Promise<string[]>;
  complete(request: ProviderRequest, signal: AbortSignal): Promise<ProviderCompletion>;
}

export interface AiSchedulerOptions {
  provider: ReasoningProvider;
  profile: AiProfile;
  profileName: string;
  worldId: string;
  now?: () => number;
  maxConcurrent?: number;
}

export interface SchedulerSubmitOptions {
  purpose: string;
  priority: AiPriority;
  subjectKey: string;
  system: string;
  prompt: string;
  maxOutputTokens?: number;
  contextTokens?: number;
  timeoutMs?: number;
  jsonFormat?: boolean;
  jsonSchema?: Record<string, unknown> | null;
}

export interface SubmitResult {
  id: string;
  accepted: boolean;
  reason: string;
  promise: Promise<ProviderCompletion>;
}

export type AiStatusView = AiStatus;
