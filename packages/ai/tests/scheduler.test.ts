import { describe, expect, it } from 'vitest';
import {
  DEFAULT_AI_PROFILES,
  GOALS
} from '@genesis/contracts';
import type { AiProfile, Character, WorldState } from '@genesis/contracts';
import {
  AiScheduler,
  DisabledProvider,
  LlamaCppProvider,
  MockProvider,
  OllamaProvider,
  parseStrategyResponse,
  translateLocally,
  type ProviderCompletion,
  type ProviderRequest,
  type ReasoningProvider
} from '../src/index.js';

class FakeClock {
  ms = 1_000_000;
  now = (): number => this.ms;
  advance(ms: number): void {
    this.ms += ms;
  }
}

class InstantProvider implements ReasoningProvider {
  readonly kind = 'mock' as const;
  readonly model = 'instant';
  readonly endpoint = 'mock://instant';
  calls = 0;
  concurrent = 0;
  maxConcurrent = 0;

  constructor(
    private readonly clock: FakeClock,
    private readonly durationMs = 1000,
    private readonly fail = false
  ) {}

  async health() {
    return { ok: true, latencyMs: 1 };
  }

  async listModels(): Promise<string[]> {
    return [this.model];
  }

  async complete(_request: ProviderRequest): Promise<ProviderCompletion> {
    this.calls += 1;
    this.concurrent += 1;
    this.maxConcurrent = Math.max(this.maxConcurrent, this.concurrent);
    this.clock.advance(this.durationMs);
    this.concurrent -= 1;
    if (this.fail) {
      return {
        ok: false,
        text: '',
        inputTokens: 0,
        outputTokens: 0,
        latencyMs: this.durationMs,
        error: 'backend exploded'
      };
    }
    return {
      ok: true,
      text: '{"goalId":"work","durationDays":2,"rationale":"test"}',
      inputTokens: 20,
      outputTokens: 10,
      latencyMs: this.durationMs
    };
  }
}

class ManualProvider implements ReasoningProvider {
  readonly kind = 'mock' as const;
  readonly model = 'manual';
  readonly endpoint = 'mock://manual';
  active = 0;
  maxActive = 0;
  pending: Array<(completion: ProviderCompletion) => void> = [];

  async health() {
    return { ok: true, latencyMs: 1 };
  }

  async listModels(): Promise<string[]> {
    return [this.model];
  }

  started = 0;

  complete(): Promise<ProviderCompletion> {
    this.started += 1;
    this.active += 1;
    this.maxActive = Math.max(this.maxActive, this.active);
    return new Promise((resolve) => {
      this.pending.push((completion) => {
        this.active -= 1;
        resolve(completion);
      });
    });
  }

  resolveNext(): void {
    const resolve = this.pending.shift();
    resolve?.({
      ok: true,
      text: '{"goalId":"work","durationDays":1,"rationale":"ok"}',
      inputTokens: 10,
      outputTokens: 5,
      latencyMs: 10
    });
  }
}

function profile(overrides: Partial<AiProfile> = {}): AiProfile {
  return {
    ...DEFAULT_AI_PROFILES.sameMachineEco,
    minStartIntervalSeconds: 0,
    maxStartsRollingHour: 100,
    targetDutyFraction: 0.9,
    maxTotalTokensRollingHour: 1_000_000,
    ...overrides
  };
}

function makeScheduler(
  provider: ReasoningProvider,
  clock: FakeClock,
  overrides: Partial<AiProfile> = {}
): AiScheduler {
  return new AiScheduler({
    provider,
    profile: profile(overrides),
    profileName: 'test',
    worldId: 'world-test',
    now: clock.now
  });
}

function job(overrides: Partial<Parameters<AiScheduler['submit']>[0]> = {}) {
  return {
    purpose: 'strategy',
    priority: 2 as const,
    subjectKey: 'char_0001',
    system: 'system',
    prompt: 'prompt',
    ...overrides
  };
}

describe('AiScheduler', () => {
  it('never runs more than one request at a time', async () => {
    const clock = new FakeClock();
    const provider = new ManualProvider();
    const scheduler = makeScheduler(provider, clock);
    const first = scheduler.submit(job({ subjectKey: 'a' }));
    const second = scheduler.submit(job({ subjectKey: 'b' }));
    const third = scheduler.submit(job({ subjectKey: 'c' }));
    await Promise.resolve();
    expect(provider.maxActive).toBe(1);
    provider.resolveNext();
    await new Promise((resolve) => setTimeout(resolve, 0));
    expect(provider.maxActive).toBe(1);
    provider.resolveNext();
    await new Promise((resolve) => setTimeout(resolve, 0));
    provider.resolveNext();
    await Promise.all([first.promise, second.promise, third.promise]);
    expect(provider.maxActive).toBe(1);
  });

  it('enforces the rolling-hour start cap', async () => {
    const clock = new FakeClock();
    const provider = new InstantProvider(clock, 1000);
    const scheduler = makeScheduler(provider, clock, {
      maxStartsRollingHour: 2,
      targetDutyFraction: 0.95,
      playerReserveFraction: 0
    });
    const promises = [1, 2, 3, 4, 5].map((index) =>
      scheduler.submit(job({ subjectKey: `char_${index}` })).promise
    );
    await new Promise((resolve) => setTimeout(resolve, 10));
    clock.advance(100);
    await scheduler.pump();
    expect(provider.calls).toBe(2);
    expect(scheduler.status().startsLastHour).toBe(2);
    expect(scheduler.status().queueDepth).toBe(3);
    expect(promises.length).toBe(5);
  });

  it('applies duty rest after a request', async () => {
    const clock = new FakeClock();
    const provider = new InstantProvider(clock, 15_000);
    const scheduler = makeScheduler(provider, clock, {
      targetDutyFraction: 0.2,
      maxStartsRollingHour: 100
    });
    const result = await scheduler.submit(job()).promise;
    expect(result.ok).toBe(true);
    const status = scheduler.status();
    expect(status.nextEligibleInMs).toBeGreaterThanOrEqual(59_000);
    expect(status.nextEligibleInMs).toBeLessThanOrEqual(61_000);
  });

  it('respects the minimum start interval', async () => {
    const clock = new FakeClock();
    const provider = new InstantProvider(clock, 1000);
    const scheduler = makeScheduler(provider, clock, {
      minStartIntervalSeconds: 60,
      targetDutyFraction: 0.95
    });
    await scheduler.submit(job({ subjectKey: 'a' })).promise;
    const second = scheduler.submit(job({ subjectKey: 'b' }));
    await new Promise((resolve) => setTimeout(resolve, 5));
    expect(provider.calls).toBe(1);
    clock.advance(60_000);
    await scheduler.pump();
    await second.promise;
    expect(provider.calls).toBe(2);
  });

  it('lets player requests skip the start interval and duty rest', async () => {
    const clock = new FakeClock();
    const provider = new InstantProvider(clock, 10_000);
    const scheduler = makeScheduler(provider, clock, {
      minStartIntervalSeconds: 60,
      targetDutyFraction: 0.2
    });
    await scheduler.submit(job({ subjectKey: 'bg' })).promise;
    // Background is now resting (40 s duty rest, 60 s interval).
    const background = scheduler.submit(job({ subjectKey: 'bg2' }));
    await new Promise((resolve) => setTimeout(resolve, 5));
    expect(provider.calls).toBe(1);
    const player = await scheduler.submit(job({ priority: 0, purpose: 'dialogue', subjectKey: 'p' })).promise;
    expect(player.ok).toBe(true);
    expect(provider.calls).toBe(2);
    // The waiting background job still honors its pacing.
    await new Promise((resolve) => setTimeout(resolve, 5));
    expect(provider.calls).toBe(2);
    background.promise.catch(() => undefined);
  });

  it('never interrupts an in-flight request for a player request', async () => {
    const clock = new FakeClock();
    const provider = new ManualProvider();
    const scheduler = makeScheduler(provider, clock);
    const background = scheduler.submit(job({ subjectKey: 'bg' }));
    await new Promise((resolve) => setTimeout(resolve, 0));
    const player = scheduler.submit(job({ priority: 0, purpose: 'dialogue', subjectKey: 'p' }));
    await new Promise((resolve) => setTimeout(resolve, 0));
    expect(provider.started).toBe(1);
    expect(scheduler.status().inFlightPurpose).toBe('strategy');
    provider.resolveNext();
    expect((await background.promise).ok).toBe(true);
    await new Promise((resolve) => setTimeout(resolve, 0));
    expect(provider.started).toBe(2);
    provider.resolveNext();
    expect((await player.promise).ok).toBe(true);
  });

  it('keeps a share of the hourly caps in reserve for the player', async () => {
    const clock = new FakeClock();
    const provider = new InstantProvider(clock, 100);
    const scheduler = makeScheduler(provider, clock, {
      maxStartsRollingHour: 10,
      playerReserveFraction: 0.2,
      maxQueue: 20,
      // No duty rest, so only the start cap decides what runs.
      targetDutyFraction: 1
    });
    const background = Array.from({ length: 10 }, (_, index) =>
      scheduler.submit(job({ subjectKey: `bg_${index}` })).promise.catch(() => undefined)
    );
    await new Promise((resolve) => setTimeout(resolve, 10));
    expect(provider.calls).toBe(8);
    const player = await scheduler.submit(job({ priority: 0, purpose: 'dialogue', subjectKey: 'p' })).promise;
    expect(player.ok).toBe(true);
    expect(provider.calls).toBe(9);
    void background;
  });

  it('bounds the queue and reserves slots for player requests', () => {
    const clock = new FakeClock();
    const scheduler = makeScheduler(new ManualProvider(), clock, {
      maxQueue: 3,
      reservedPlayerQueueSlots: 1,
      maxConcurrent: 1
    });
    scheduler.pause();
    const results = Array.from({ length: 8 }, (_, index) =>
      scheduler.submit(job({ subjectKey: `bg_${index}` }))
    );
    expect(results.filter((result) => result.accepted).length).toBe(2);
    const player = scheduler.submit(job({ priority: 0, subjectKey: 'player' }));
    expect(player.accepted).toBe(true);
    expect(scheduler.status().queueDepth).toBe(3);
    const secondPlayer = scheduler.submit(job({ priority: 0, subjectKey: 'player2' }));
    expect(secondPlayer.accepted).toBe(true);
    expect(scheduler.status().queueDepth).toBe(3);
    for (const result of results) result.promise.catch(() => undefined);
    player.promise.catch(() => undefined);
    secondPlayer.promise.catch(() => undefined);
  });

  it('coalesces duplicate queued requests', () => {
    const clock = new FakeClock();
    const scheduler = makeScheduler(new ManualProvider(), clock);
    scheduler.pause();
    const first = scheduler.submit(job({ subjectKey: 'same' }));
    const second = scheduler.submit(job({ subjectKey: 'same' }));
    expect(first.accepted).toBe(true);
    expect(second.accepted).toBe(true);
    expect(second.reason).toBe('coalesced');
    expect(scheduler.status().queueDepth).toBe(1);
    first.promise.catch(() => undefined);
    second.promise.catch(() => undefined);
  });

  it('expires background requests in real time', async () => {
    const clock = new FakeClock();
    const scheduler = makeScheduler(new ManualProvider(), clock, {
      backgroundExpirySeconds: 90
    });
    scheduler.pause();
    const pending = scheduler.submit(job());
    clock.advance(91_000);
    await scheduler.pump();
    await expect(pending.promise).rejects.toThrow(/expired/i);
    expect(scheduler.status().expiredLastHour).toBe(1);
  });

  it('does not start while paused', async () => {
    const clock = new FakeClock();
    const provider = new ManualProvider();
    const scheduler = makeScheduler(provider, clock);
    scheduler.pause();
    scheduler.submit(job());
    await scheduler.pump();
    expect(provider.active).toBe(0);
    expect(scheduler.status().queueDepth).toBe(1);
  });

  it('opens a circuit after a provider failure', async () => {
    const clock = new FakeClock();
    const provider = new InstantProvider(clock, 1000, true);
    const scheduler = makeScheduler(provider, clock);
    await expect(scheduler.submit(job()).promise).rejects.toThrow(/exploded/);
    const status = scheduler.status();
    expect(status.circuitOpenUntil).not.toBeNull();
    expect(status.lastError).toMatch(/exploded/);
  });

  it('rejects requests when the provider is disabled', async () => {
    const clock = new FakeClock();
    const scheduler = makeScheduler(new DisabledProvider(), clock);
    const result = scheduler.submit(job());
    expect(result.accepted).toBe(false);
    await expect(result.promise).resolves.toMatchObject({ ok: false });
  });

  it('enforces the rolling token budget', async () => {
    const clock = new FakeClock();
    const scheduler = makeScheduler(new InstantProvider(clock, 1000), clock, {
      maxTotalTokensRollingHour: 30
    });
    const result = scheduler.submit(job({ prompt: 'x'.repeat(400), maxOutputTokens: 256 }));
    await new Promise((resolve) => setTimeout(resolve, 5));
    expect(scheduler.status().queueDepth).toBe(1);
    result.promise.catch(() => undefined);
  });
});

describe('providers and parsing', () => {
  it('mock provider returns malformed JSON when asked', async () => {
    const provider = new MockProvider({ malformed: true });
    const completion = await provider.complete(
      {
        id: '1',
        worldId: 'w',
        purpose: 'test',
        priority: 2,
        subjectKey: 's',
        system: 'sys',
        prompt: 'prompt',
        maxOutputTokens: 32,
        contextTokens: 512,
        createdAtMs: 0,
        expiresAtMs: 1000,
        jsonFormat: true
      },
      new AbortController().signal
    );
    expect(completion.ok).toBe(true);
    expect(parseStrategyResponse(completion.text).ok).toBe(false);
  });

  it('ollama provider uses the backend endpoint and parses usage', async () => {
    let capturedUrl = '';
    const fetcher = (async (url: string) => {
      capturedUrl = url;
      return new Response(
        JSON.stringify({
          message: { content: '{"goalId":"pray","durationDays":1,"rationale":"test"}' },
          prompt_eval_count: 42,
          eval_count: 7
        }),
        { status: 200, headers: { 'content-type': 'application/json' } }
      );
    }) as unknown as typeof fetch;
    const provider = new OllamaProvider({
      endpoint: 'http://127.0.0.1:11434',
      model: 'test-model',
      fetcher
    });
    const completion = await provider.complete(
      {
        id: '1',
        worldId: 'w',
        purpose: 'test',
        priority: 0,
        subjectKey: 's',
        system: 'sys',
        prompt: 'prompt',
        maxOutputTokens: 64,
        contextTokens: 1024,
        createdAtMs: 0,
        expiresAtMs: 1000,
        jsonFormat: true
      },
      new AbortController().signal
    );
    expect(capturedUrl).toBe('http://127.0.0.1:11434/api/chat');
    expect(completion.ok).toBe(true);
    expect(completion.inputTokens).toBe(42);
    const parsed = parseStrategyResponse(completion.text);
    expect(parsed.ok).toBe(true);
    expect(parsed.value?.goalId).toBe('pray');
  });

  it('llama.cpp provider speaks the OpenAI-compatible protocol', async () => {
    let capturedUrl = '';
    let capturedBody: Record<string, unknown> = {};
    const fetcher = (async (url: string, init?: RequestInit) => {
      capturedUrl = url;
      capturedBody = JSON.parse(String(init?.body ?? '{}')) as Record<string, unknown>;
      return new Response(
        JSON.stringify({
          choices: [{ message: { content: '{"intents":[],"message":"ok"}' } }],
          usage: { prompt_tokens: 12, completion_tokens: 4 }
        }),
        { status: 200, headers: { 'content-type': 'application/json' } }
      );
    }) as unknown as typeof fetch;
    const provider = new LlamaCppProvider({
      endpoint: 'http://192.168.1.50:1234',
      model: 'local-model',
      fetcher
    });
    const modelsFetcher = (async () =>
      new Response(JSON.stringify({ data: [{ id: 'local-model' }] }), {
        status: 200,
        headers: { 'content-type': 'application/json' }
      })) as unknown as typeof fetch;
    const modelProvider = new LlamaCppProvider({ endpoint: 'http://192.168.1.50:1234', fetcher: modelsFetcher });
    expect(await modelProvider.listModels()).toEqual(['local-model']);
    const completion = await provider.complete(
      {
        id: '1',
        worldId: 'w',
        purpose: 'test',
        priority: 0,
        subjectKey: 's',
        system: 'system',
        prompt: 'prompt',
        maxOutputTokens: 64,
        contextTokens: 1024,
        createdAtMs: 0,
        expiresAtMs: 1000,
        jsonFormat: true
      },
      new AbortController().signal
    );
    expect(capturedUrl).toBe('http://192.168.1.50:1234/v1/chat/completions');
    expect(capturedBody.model).toBe('local-model');
    expect(capturedBody.response_format).toEqual({ type: 'json_object' });
    expect(completion.ok).toBe(true);
    expect(completion.inputTokens).toBe(12);
  });

  it('parses fenced JSON and validates goals', () => {
    const parsed = parseStrategyResponse(
      '```json\n{"goalId":"trade","durationDays":3,"rationale":"sell surplus"}\n```'
    );
    expect(parsed.ok).toBe(true);
    expect(parsed.value?.goalId).toBe('trade');
    expect(parseStrategyResponse('{"goalId":"conquer","durationDays":3,"rationale":"x"}').ok).toBe(
      false
    );
    expect(GOALS).toContain('trade');
  });

  it('offline translator proposes typed intents', () => {
    const response = translateLocally('make it rain and heal Mara', [
      { id: 'char_0001', name: 'Mara', kind: 'character' }
    ]);
    expect(response.intents.some((intent) => intent.action === 'rain')).toBe(true);
    expect(response.intents.some((intent) => intent.action === 'bless')).toBe(true);
    expect(response.intents[0].targetId).toBe('char_0001');
  });
});

// A compile-time guard that WorldState and Character remain importable here.
const _unusedTypeGuard = null as unknown as { state: WorldState; character: Character };
void _unusedTypeGuard;
