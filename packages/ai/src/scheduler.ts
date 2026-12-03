import type { AiProfile, AiStatus } from '@genesis/contracts';
import type {
  AiPriority,
  AiSchedulerOptions,
  ProviderCompletion,
  ProviderRequest,
  ReasoningProvider,
  SchedulerSubmitOptions,
  SubmitResult
} from './types.js';

interface QueuedResolver {
  resolve: (completion: ProviderCompletion) => void;
  reject: (error: Error) => void;
}

interface QueuedJob {
  request: ProviderRequest;
  resolvers: QueuedResolver[];
  dedupeKey: string;
  enqueuedAtMs: number;
}

interface AttemptRecord {
  startedAtMs: number;
  endedAtMs: number | null;
  durationMs: number;
  tokens: number;
  purpose: string;
  outcome: 'completed' | 'failed' | 'timeout' | 'canceled';
}

const HOUR_MS = 3_600_000;

function estimateTokens(text: string): number {
  return Math.ceil(text.length / 4);
}

/**
 * Central, real-time admission scheduler. It is the only path to a reasoning
 * provider: player dialogue, strategy, reports and setup benchmarks all share
 * the same queue, one in-flight call, rolling-hour caps, duty rest and token
 * budget. All timing is injectable so tests use a fake monotonic clock.
 */
export class AiScheduler {
  private provider: ReasoningProvider;
  private profile: AiProfile;
  private profileName: string;
  private readonly worldId: string;
  private readonly now: () => number;
  private readonly maxConcurrent: number;
  private queue: QueuedJob[] = [];
  private inFlight: QueuedJob | null = null;
  private records: AttemptRecord[] = [];
  private paused = false;
  private lastStartAtMs = 0;
  private restUntilMs = 0;
  private circuitOpenUntilMs = 0;
  private lastError: string | null = null;
  private lastLatencyMs: number | null = null;
  private rejected: number[] = [];
  private expired: number[] = [];
  private idCounter = 0;
  private pumping = false;

  constructor(options: AiSchedulerOptions) {
    this.provider = options.provider;
    this.profile = options.profile;
    this.profileName = options.profileName;
    this.worldId = options.worldId;
    this.now = options.now ?? (() => Date.now());
    this.maxConcurrent = options.maxConcurrent ?? Math.max(1, options.profile.maxConcurrent);
  }

  setProfile(profile: AiProfile, profileName: string): void {
    this.profile = profile;
    this.profileName = profileName;
  }

  setProvider(provider: ReasoningProvider): void {
    this.provider = provider;
    this.circuitOpenUntilMs = 0;
    this.lastError = null;
  }

  pause(): void {
    this.paused = true;
  }

  resume(): void {
    this.paused = false;
    void this.pump();
  }

  get isPaused(): boolean {
    return this.paused;
  }

  get queueDepth(): number {
    return this.queue.length;
  }

  get activePurpose(): string | null {
    return this.inFlight?.request.purpose ?? null;
  }

  submit(options: SchedulerSubmitOptions): SubmitResult {
    const now = this.now();
    this.prune(now);
    if (this.provider.kind === 'disabled') {
      this.rejected.push(now);
      return this.rejectedResult('AI is disabled.');
    }
    const timeoutMs = options.timeoutMs ?? this.profile.requestTimeoutSeconds * 1000;
    const expiresAtMs =
      now + (options.priority === 0 ? timeoutMs : this.profile.backgroundExpirySeconds * 1000);
    const id = `job_${++this.idCounter}`;
    const request: ProviderRequest = {
      id,
      worldId: this.worldId,
      purpose: options.purpose.slice(0, 80),
      priority: options.priority,
      subjectKey: options.subjectKey.slice(0, 120),
      system: options.system,
      prompt: options.prompt,
      maxOutputTokens: Math.min(
        options.maxOutputTokens ?? this.profile.maxGeneratedTokens,
        this.profile.maxGeneratedTokens
      ),
      contextTokens: Math.min(options.contextTokens ?? this.profile.contextTokens, this.profile.contextTokens),
      createdAtMs: now,
      expiresAtMs,
      jsonFormat: options.jsonFormat ?? true,
      jsonSchema: options.jsonSchema ?? null
    };
    const dedupeKey = `${this.worldId}:${request.purpose}:${request.subjectKey}`;

    const inFlightMatch = this.inFlight && this.inFlight.dedupeKey === dedupeKey;
    if (inFlightMatch) {
      this.rejected.push(now);
      return this.rejectedResult('An equivalent request is already in flight.');
    }

    const queuedMatch = this.queue.find((job) => job.dedupeKey === dedupeKey);
    if (queuedMatch) {
      // Coalesce: keep the original slot, refresh the prompt and waiters.
      const promise = new Promise<ProviderCompletion>((resolve, reject) => {
        queuedMatch.resolvers.push({ resolve, reject });
        queuedMatch.request = { ...request, id: queuedMatch.request.id };
        queuedMatch.request.expiresAtMs = Math.max(queuedMatch.request.expiresAtMs, expiresAtMs);
      });
      void this.pump();
      return { id: queuedMatch.request.id, accepted: true, reason: 'coalesced', promise };
    }

    const reserved = Math.max(0, this.profile.reservedPlayerQueueSlots);
    const backgroundCapacity = Math.max(0, this.profile.maxQueue - reserved);
    const atCapacity =
      options.priority === 0
        ? this.queue.length >= this.profile.maxQueue
        : this.queue.length >= backgroundCapacity;
    if (atCapacity) {
      if (options.priority === 0) {
        const dropped = this.dropLowestBackground();
        if (!dropped) {
          this.rejected.push(now);
          return this.rejectedResult('The queue is full.');
        }
      } else {
        this.rejected.push(now);
        return this.rejectedResult('Background queue is full.');
      }
    }

    const promise = new Promise<ProviderCompletion>((resolve, reject) => {
      this.queue.push({
        request,
        resolvers: [{ resolve, reject }],
        dedupeKey,
        enqueuedAtMs: now
      });
    });
    this.queue.sort(
      (a, b) =>
        a.request.priority - b.request.priority ||
        a.enqueuedAtMs - b.enqueuedAtMs ||
        (a.request.id < b.request.id ? -1 : 1)
    );
    void this.pump();
    return { id, accepted: true, reason: 'queued', promise };
  }

  private rejectedResult(reason: string): SubmitResult {
    return {
      id: '',
      accepted: false,
      reason,
      promise: Promise.resolve({
        ok: false,
        text: '',
        inputTokens: 0,
        outputTokens: 0,
        latencyMs: 0,
        error: reason
      })
    };
  }

  private dropLowestBackground(): boolean {
    for (let index = this.queue.length - 1; index >= 0; index -= 1) {
      if (this.queue[index].request.priority > 0) {
        const [dropped] = this.queue.splice(index, 1);
        this.rejected.push(this.now());
        for (const resolver of dropped.resolvers) {
          resolver.reject(new Error('Dropped from the queue to make room for a player request.'));
        }
        return true;
      }
    }
    return false;
  }

  private prune(now: number): void {
    if (this.queue.length === 0) return;
    const kept: QueuedJob[] = [];
    for (const job of this.queue) {
      if (job.request.expiresAtMs <= now) {
        this.expired.push(now);
        for (const resolver of job.resolvers) {
          resolver.reject(new Error('Request expired before it could start.'));
        }
        continue;
      }
      kept.push(job);
    }
    this.queue = kept;
    this.records = this.records.filter(
      (record) => (record.endedAtMs ?? record.startedAtMs) > now - HOUR_MS * 2
    );
    this.rejected = this.rejected.filter((at) => at > now - HOUR_MS);
    this.expired = this.expired.filter((at) => at > now - HOUR_MS);
  }

  private busyMsLastHour(now: number): number {
    const windowStart = now - HOUR_MS;
    let busy = 0;
    for (const record of this.records) {
      const start = Math.max(record.startedAtMs, windowStart);
      const end = Math.min(record.endedAtMs ?? now, now);
      if (end > start) busy += end - start;
    }
    if (this.inFlight) {
      const start = Math.max(this.inFlight.enqueuedAtMs, windowStart);
      if (now > start) busy += now - start;
    }
    return busy;
  }

  private tokensLastHour(now: number): number {
    return this.records
      .filter((record) => record.startedAtMs > now - HOUR_MS)
      .reduce((sum, record) => sum + record.tokens, 0);
  }

  private startsLastHour(now: number): number {
    return this.records.filter((record) => record.startedAtMs > now - HOUR_MS).length;
  }

  private estimatedTokens(job: QueuedJob): number {
    return estimateTokens(job.request.system + job.request.prompt) + job.request.maxOutputTokens;
  }

  /**
   * Player-first admission. Player requests (priority 0) sit at the head of
   * the queue and skip the background pacing gates (minimum start interval,
   * duty rest and duty window), so a chat never waits on a cool-down. They
   * never interrupt a request already in flight, and every hard limit still
   * applies to them: pause, circuit breaker, single in-flight call, hourly
   * start cap, hourly token budget, timeouts and per-request token bounds.
   * Background work may only use the hourly caps up to
   * (1 - playerReserveFraction), so the player always has headroom left.
   */
  private nextEligibleReason(now: number): string | null {
    if (this.paused) return 'paused';
    if (this.provider.kind === 'disabled') return 'disabled';
    if (this.inFlight) return 'in-flight';
    if (this.queue.length === 0) return 'queue-empty';
    if (now < this.circuitOpenUntilMs) return 'circuit-open';
    const head = this.queue[0];
    const isPlayer = head.request.priority === 0;
    const capShare = isPlayer ? 1 : 1 - Math.min(0.9, Math.max(0, this.profile.playerReserveFraction));
    if (!isPlayer) {
      if (now < this.restUntilMs) return 'duty-rest';
      if (now - this.lastStartAtMs < this.profile.minStartIntervalSeconds * 1000) return 'min-interval';
    }
    if (this.startsLastHour(now) >= Math.floor(this.profile.maxStartsRollingHour * capShare)) {
      return 'hourly-start-cap';
    }
    const estimated = this.estimatedTokens(head);
    if (
      this.profile.maxTotalTokensRollingHour > 0 &&
      this.tokensLastHour(now) + estimated > this.profile.maxTotalTokensRollingHour * capShare
    ) {
      return 'token-budget';
    }
    if (this.profile.targetDutyFraction <= 0) return 'duty-disabled';
    const dutyBudget = this.profile.targetDutyFraction * HOUR_MS;
    const assumedDuration = 15_000;
    if (!isPlayer && this.busyMsLastHour(now) + assumedDuration > dutyBudget) return 'duty-window';
    const active = (this.inFlight ? 1 : 0) + this.records.filter((record) => record.endedAtMs === null).length;
    if (active >= this.maxConcurrent) return 'concurrency';
    return null;
  }

  async pump(): Promise<void> {
    if (this.pumping) return;
    this.pumping = true;
    try {
      for (;;) {
        const now = this.now();
        this.prune(now);
        if (this.nextEligibleReason(now) !== null) return;
        const job = this.queue.shift();
        if (!job) return;
        await this.execute(job);
      }
    } finally {
      this.pumping = false;
    }
  }

  private async execute(job: QueuedJob): Promise<void> {
    const startedAt = this.now();
    this.inFlight = job;
    this.lastStartAtMs = startedAt;
    const record: AttemptRecord = {
      startedAtMs: startedAt,
      endedAtMs: null,
      durationMs: 0,
      tokens: this.estimatedTokens(job),
      purpose: job.request.purpose,
      outcome: 'completed'
    };
    this.records.push(record);

    const controller = new AbortController();
    const timeoutMs = Math.max(1000, job.request.expiresAtMs - startedAt);
    const timer = setTimeout(() => controller.abort(), timeoutMs);
    let completion: ProviderCompletion;
    try {
      completion = await this.provider.complete(job.request, controller.signal);
    } catch (error) {
      completion = {
        ok: false,
        text: '',
        inputTokens: 0,
        outputTokens: 0,
        latencyMs: this.now() - startedAt,
        error: error instanceof Error ? error.message : 'provider error'
      };
    } finally {
      clearTimeout(timer);
    }

    const endedAt = this.now();
    const duration = Math.max(0, endedAt - startedAt);
    record.endedAtMs = endedAt;
    record.durationMs = duration;
    record.tokens = Math.max(
      completion.inputTokens + completion.outputTokens,
      Math.ceil(completion.text.length / 4)
    );
    this.lastLatencyMs = completion.latencyMs || duration;

    if (!completion.ok) {
      const timedOut = controller.signal.aborted || /timeout|abort/i.test(completion.error ?? '');
      record.outcome = timedOut ? 'timeout' : 'failed';
      this.lastError = (completion.error ?? 'Unknown provider error').slice(0, 200);
      // A timeout does not prove the server stopped generating. Quarantine
      // conservatively before trying again.
      this.circuitOpenUntilMs = endedAt + (timedOut ? 120_000 : 60_000);
      const error = new Error(this.lastError);
      for (const resolver of job.resolvers) resolver.reject(error);
    } else {
      record.outcome = 'completed';
      this.lastError = null;
      this.circuitOpenUntilMs = 0;
      for (const resolver of job.resolvers) resolver.resolve(completion);
    }

    const duty = this.profile.targetDutyFraction;
    if (duty > 0 && duty < 1 && completion.ok) {
      const rest = duration * (1 / duty - 1);
      this.restUntilMs = Math.max(this.restUntilMs, endedAt + rest);
    } else if (duty <= 0) {
      this.restUntilMs = Math.max(this.restUntilMs, endedAt + HOUR_MS);
    }

    this.inFlight = null;
  }

  cancelQueued(): number {
    const count = this.queue.length;
    for (const job of this.queue) {
      for (const resolver of job.resolvers) {
        resolver.reject(new Error('Canceled by the player.'));
      }
    }
    this.queue = [];
    return count;
  }

  status(): AiStatus {
    const now = this.now();
    this.prune(now);
    const nextEligibleAt = Math.max(
      this.restUntilMs,
      this.lastStartAtMs + this.profile.minStartIntervalSeconds * 1000,
      this.circuitOpenUntilMs
    );
    return {
      enabled: this.provider.kind !== 'disabled',
      provider: this.provider.kind,
      model: this.provider.model,
      endpoint: this.provider.endpoint,
      healthy: this.provider.kind !== 'disabled' && now >= this.circuitOpenUntilMs,
      paused: this.paused,
      queueDepth: this.queue.length,
      inFlightPurpose: this.inFlight?.request.purpose ?? null,
      startsLastHour: this.startsLastHour(now),
      maxStartsPerHour: this.profile.maxStartsRollingHour,
      tokensLastHour: this.tokensLastHour(now),
      maxTokensPerHour: this.profile.maxTotalTokensRollingHour,
      dutyFraction: Math.min(1, this.busyMsLastHour(now) / HOUR_MS),
      targetDutyFraction: this.profile.targetDutyFraction,
      nextEligibleInMs: Math.max(0, Math.round(nextEligibleAt - now)),
      lastLatencyMs: this.lastLatencyMs === null ? null : Math.round(this.lastLatencyMs),
      lastError: this.lastError,
      circuitOpenUntil: this.circuitOpenUntilMs > now ? this.circuitOpenUntilMs : null,
      rejectedLastHour: this.rejected.length,
      expiredLastHour: this.expired.length
    };
  }

  profileNameForUi(): string {
    return this.profileName;
  }

  profileForUi(): AiProfile {
    return this.profile;
  }
}

export type { AiPriority };
