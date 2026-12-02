import type {
  ProviderCompletion,
  ProviderHealth,
  ProviderRequest,
  ReasoningProvider
} from './types.js';

function trimEndpoint(endpoint: string): string {
  return endpoint.replace(/\/+$/, '');
}

export class DisabledProvider implements ReasoningProvider {
  readonly kind = 'disabled' as const;
  readonly model = '';
  readonly endpoint = '';

  async health(): Promise<ProviderHealth> {
    return { ok: false, latencyMs: null, message: 'AI is disabled.' };
  }

  async listModels(): Promise<string[]> {
    return [];
  }

  async complete(): Promise<ProviderCompletion> {
    return {
      ok: false,
      text: '',
      inputTokens: 0,
      outputTokens: 0,
      latencyMs: 0,
      error: 'AI is disabled.'
    };
  }
}

export interface MockProviderOptions {
  latencyMs?: number;
  fail?: boolean;
  malformed?: boolean;
  hang?: boolean;
  responseFactory?: (request: ProviderRequest) => string;
}

/** Deterministic mock used by tests and for offline UI development. */
export class MockProvider implements ReasoningProvider {
  readonly kind = 'mock' as const;
  readonly model: string;
  readonly endpoint = 'mock://local';
  private readonly options: MockProviderOptions;

  constructor(options: MockProviderOptions = {}) {
    this.options = options;
    this.model = 'mock-model';
  }

  async health(): Promise<ProviderHealth> {
    return { ok: true, latencyMs: 1, message: 'Mock provider.' };
  }

  async listModels(): Promise<string[]> {
    return [this.model];
  }

  async complete(request: ProviderRequest, signal: AbortSignal): Promise<ProviderCompletion> {
    const latency = this.options.latencyMs ?? 5;
    const started = Date.now();
    if (this.options.hang) {
      await new Promise<void>((resolve) => {
        const timer = setTimeout(resolve, 120_000);
        signal.addEventListener('abort', () => {
          clearTimeout(timer);
          resolve();
        });
      });
      if (signal.aborted) {
        return {
          ok: false,
          text: '',
          inputTokens: 0,
          outputTokens: 0,
          latencyMs: Date.now() - started,
          error: 'timeout'
        };
      }
    } else {
      await new Promise<void>((resolve) => setTimeout(resolve, latency));
    }
    if (this.options.fail) {
      return {
        ok: false,
        text: '',
        inputTokens: 0,
        outputTokens: 0,
        latencyMs: Date.now() - started,
        error: 'mock failure'
      };
    }
    const text =
      this.options.responseFactory?.(request) ??
      (this.options.malformed
        ? 'not json at all'
        : JSON.stringify({
            goalId: 'work',
            durationDays: 2,
            rationale: 'Mock strategy chosen for testing.',
            evidenceIds: []
          }));
    return {
      ok: true,
      text,
      inputTokens: Math.ceil((request.system.length + request.prompt.length) / 4),
      outputTokens: Math.ceil(text.length / 4),
      latencyMs: Date.now() - started
    };
  }
}

export interface LlamaCppProviderOptions {
  endpoint: string;
  model?: string;
  apiKey?: string;
  fetcher?: typeof fetch;
}

/**
 * llama.cpp's built-in server (and most OpenAI-compatible local servers) speak
 * the OpenAI chat-completions protocol rather than Ollama's API. This adapter
 * keeps the same provider contract, so the same scheduler and caps apply.
 */
export class LlamaCppProvider implements ReasoningProvider {
  readonly kind = 'llamacpp' as const;
  readonly model: string;
  readonly endpoint: string;
  private readonly apiKey?: string;
  private readonly fetcher: typeof fetch;

  constructor(options: LlamaCppProviderOptions) {
    const trimmed = options.endpoint.replace(/\/+$/, '');
    this.endpoint = trimmed.endsWith('/v1') ? trimmed : `${trimmed}/v1`;
    this.model = options.model ?? '';
    this.apiKey = options.apiKey;
    this.fetcher = options.fetcher ?? fetch;
  }

  private headers(): Record<string, string> {
    const headers: Record<string, string> = { 'content-type': 'application/json' };
    if (this.apiKey) headers.authorization = `Bearer ${this.apiKey}`;
    return headers;
  }

  async health(signal?: AbortSignal): Promise<ProviderHealth> {
    const started = Date.now();
    try {
      const response = await this.fetcher(`${this.endpoint}/models`, {
        method: 'GET',
        headers: this.headers(),
        signal: signal ?? AbortSignal.timeout(5000)
      });
      if (!response.ok) {
        return { ok: false, latencyMs: Date.now() - started, message: `HTTP ${response.status}` };
      }
      return { ok: true, latencyMs: Date.now() - started };
    } catch (error) {
      return {
        ok: false,
        latencyMs: Date.now() - started,
        message: error instanceof Error ? error.message : 'unreachable'
      };
    }
  }

  async listModels(signal?: AbortSignal): Promise<string[]> {
    try {
      const response = await this.fetcher(`${this.endpoint}/models`, {
        method: 'GET',
        headers: this.headers(),
        signal: signal ?? AbortSignal.timeout(8000)
      });
      if (!response.ok) return [];
      const data = (await response.json()) as { data?: Array<{ id?: string }> };
      return (data.data ?? [])
        .map((model) => model.id)
        .filter((id): id is string => typeof id === 'string')
        .slice(0, 200);
    } catch {
      return [];
    }
  }

  async complete(request: ProviderRequest, signal: AbortSignal): Promise<ProviderCompletion> {
    const started = Date.now();
    try {
      const response = await this.fetcher(`${this.endpoint}/chat/completions`, {
        method: 'POST',
        headers: this.headers(),
        signal,
        body: JSON.stringify({
          ...(this.model ? { model: this.model } : {}),
          stream: false,
          temperature: 0.4,
          max_tokens: request.maxOutputTokens,
          ...(request.jsonFormat ? { response_format: { type: 'json_object' } } : {}),
          messages: [
            { role: 'system', content: request.system },
            { role: 'user', content: request.prompt }
          ]
        })
      });
      if (!response.ok) {
        const body = await response.text().catch(() => '');
        return {
          ok: false,
          text: '',
          inputTokens: 0,
          outputTokens: 0,
          latencyMs: Date.now() - started,
          error: `llama.cpp HTTP ${response.status}${body ? `: ${body.slice(0, 120)}` : ''}`
        };
      }
      const data = (await response.json()) as {
        choices?: Array<{ message?: { content?: string } }>;
        usage?: { prompt_tokens?: number; completion_tokens?: number };
      };
      const text = data.choices?.[0]?.message?.content ?? '';
      if (!text.trim()) {
        return {
          ok: false,
          text: '',
          inputTokens: data.usage?.prompt_tokens ?? 0,
          outputTokens: data.usage?.completion_tokens ?? 0,
          latencyMs: Date.now() - started,
          error: 'Empty response from model.'
        };
      }
      return {
        ok: true,
        text,
        inputTokens: data.usage?.prompt_tokens ?? Math.ceil(request.prompt.length / 4),
        outputTokens: data.usage?.completion_tokens ?? Math.ceil(text.length / 4),
        latencyMs: Date.now() - started
      };
    } catch (error) {
      return {
        ok: false,
        text: '',
        inputTokens: 0,
        outputTokens: 0,
        latencyMs: Date.now() - started,
        error: signal.aborted ? 'timeout' : error instanceof Error ? error.message : 'request failed'
      };
    }
  }
}

export interface OllamaProviderOptions {
  endpoint: string;
  model: string;
  apiKey?: string;
  keepAlive?: string;
  numCtx?: number;
  fetcher?: typeof fetch;
}

/**
 * Ollama chat provider. Works identically for localhost and a remote LAN /
 * authenticated endpoint. Credentials stay in the backend; the browser never
 * calls Ollama directly.
 */
export class OllamaProvider implements ReasoningProvider {
  readonly kind = 'ollama' as const;
  readonly model: string;
  readonly endpoint: string;
  private readonly apiKey?: string;
  private readonly keepAlive: string;
  private readonly numCtx: number;
  private readonly fetcher: typeof fetch;

  constructor(options: OllamaProviderOptions) {
    this.endpoint = trimEndpoint(options.endpoint);
    this.model = options.model;
    this.apiKey = options.apiKey;
    this.keepAlive = options.keepAlive ?? '2m';
    this.numCtx = options.numCtx ?? 4096;
    this.fetcher = options.fetcher ?? fetch;
  }

  private headers(): Record<string, string> {
    const headers: Record<string, string> = { 'content-type': 'application/json' };
    if (this.apiKey) headers.authorization = `Bearer ${this.apiKey}`;
    return headers;
  }

  async health(signal?: AbortSignal): Promise<ProviderHealth> {
    const started = Date.now();
    try {
      const response = await this.fetcher(`${this.endpoint}/api/tags`, {
        method: 'GET',
        headers: this.headers(),
        signal: signal ?? AbortSignal.timeout(5000)
      });
      if (!response.ok) {
        return { ok: false, latencyMs: Date.now() - started, message: `HTTP ${response.status}` };
      }
      return { ok: true, latencyMs: Date.now() - started };
    } catch (error) {
      return {
        ok: false,
        latencyMs: Date.now() - started,
        message: error instanceof Error ? error.message : 'unreachable'
      };
    }
  }

  async listModels(signal?: AbortSignal): Promise<string[]> {
    try {
      const response = await this.fetcher(`${this.endpoint}/api/tags`, {
        method: 'GET',
        headers: this.headers(),
        signal: signal ?? AbortSignal.timeout(8000)
      });
      if (!response.ok) return [];
      const data = (await response.json()) as { models?: Array<{ name?: string }> };
      return (data.models ?? [])
        .map((model) => model.name)
        .filter((name): name is string => typeof name === 'string')
        .slice(0, 200);
    } catch {
      return [];
    }
  }

  async complete(request: ProviderRequest, signal: AbortSignal): Promise<ProviderCompletion> {
    const started = Date.now();
    try {
      const response = await this.fetcher(`${this.endpoint}/api/chat`, {
        method: 'POST',
        headers: this.headers(),
        signal,
        body: JSON.stringify({
          model: this.model || undefined,
          stream: false,
          keep_alive: this.keepAlive,
          think: false,
          ...(request.jsonSchema
            ? { format: request.jsonSchema }
            : request.jsonFormat
              ? { format: 'json' }
              : {}),
          options: {
            num_ctx: request.contextTokens || this.numCtx,
            num_predict: request.maxOutputTokens,
            temperature: 0.4
          },
          messages: [
            { role: 'system', content: request.system },
            { role: 'user', content: request.prompt }
          ]
        })
      });
      if (!response.ok) {
        const body = await response.text().catch(() => '');
        return {
          ok: false,
          text: '',
          inputTokens: 0,
          outputTokens: 0,
          latencyMs: Date.now() - started,
          error: `Ollama HTTP ${response.status}${body ? `: ${body.slice(0, 120)}` : ''}`
        };
      }
      const data = (await response.json()) as {
        message?: { content?: string; thinking?: string };
        prompt_eval_count?: number;
        eval_count?: number;
      };
      const text = data.message?.content ?? '';
      if (!text.trim()) {
        return {
          ok: false,
          text: '',
          inputTokens: data.prompt_eval_count ?? 0,
          outputTokens: data.eval_count ?? 0,
          latencyMs: Date.now() - started,
          error: data.message?.thinking
            ? 'The model spent its output budget on reasoning. Use a non-thinking model or raise the output cap.'
            : 'Empty response from model.'
        };
      }
      return {
        ok: true,
        text,
        inputTokens: data.prompt_eval_count ?? Math.ceil(request.prompt.length / 4),
        outputTokens: data.eval_count ?? Math.ceil(text.length / 4),
        latencyMs: Date.now() - started
      };
    } catch (error) {
      const aborted = signal.aborted;
      return {
        ok: false,
        text: '',
        inputTokens: 0,
        outputTokens: 0,
        latencyMs: Date.now() - started,
        error: aborted ? 'timeout' : error instanceof Error ? error.message : 'request failed'
      };
    }
  }
}

export function createProvider(options: {
  provider: 'ollama' | 'llamacpp' | 'mock' | 'disabled';
  endpoint: string;
  model: string;
  apiKey?: string;
  keepAlive?: string;
  numCtx?: number;
}): ReasoningProvider {
  if (options.provider === 'disabled') return new DisabledProvider();
  if (options.provider === 'mock') return new MockProvider();
  if (options.provider === 'llamacpp') {
    return new LlamaCppProvider({
      endpoint: options.endpoint,
      model: options.model,
      apiKey: options.apiKey
    });
  }
  return new OllamaProvider({
    endpoint: options.endpoint,
    model: options.model,
    apiKey: options.apiKey,
    keepAlive: options.keepAlive,
    numCtx: options.numCtx
  });
}
