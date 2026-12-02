import Fastify, { type FastifyInstance, type FastifyRequest } from 'fastify';
import websocket from '@fastify/websocket';
import fastifyStatic from '@fastify/static';
import cors from '@fastify/cors';
import { existsSync } from 'node:fs';
import path from 'node:path';
import { randomUUID } from 'node:crypto';
import { z } from 'zod';
import {
  APP_NAME,
  APP_VERSION,
  PROTOCOL_VERSION,
  clientMessageSchema,
  commandBatchSchema,
  defaultRuntimeConfig,
  runtimeConfigSchema,
  type Command,
  type CommandIssue,
  type RuntimeConfig
} from '@genesis/contracts';
import { computeMetrics, previewCommands } from '@genesis/simulation';
import { mapIntents } from '@genesis/ai';
import { GameController, type SocketLike } from './controller.js';
import { AiService } from './aiService.js';
import { SaveStore } from './persistence.js';

export interface BuildAppOptions {
  config?: RuntimeConfig;
  cwd?: string;
  logger?: boolean;
  saveDir?: string;
  webRoot?: string;
  startLoop?: boolean;
  authToken?: string | null;
  ollamaApiKey?: string | null;
}

export interface BuiltApp {
  app: FastifyInstance;
  controller: GameController;
  ai: AiService;
  saves: SaveStore;
  config: RuntimeConfig;
}

interface ProposalEntry {
  commands: Command[];
  revision: number;
  expiresAt: number;
}

const OPEN = 1;

function securityHeaders(reply: import('fastify').FastifyReply, secure: boolean): void {
  reply.header('x-content-type-options', 'nosniff');
  reply.header('x-frame-options', 'DENY');
  reply.header('referrer-policy', 'no-referrer');
  reply.header('permissions-policy', 'geolocation=(), microphone=(), camera=()');
  reply.header('cross-origin-opener-policy', 'same-origin');
  reply.header('cross-origin-resource-policy', 'same-origin');
  reply.header(
    'content-security-policy',
    [
      "default-src 'self'",
      "script-src 'self'",
      "style-src 'self' 'unsafe-inline'",
      "img-src 'self' data: blob:",
      "font-src 'self' data:",
      "connect-src 'self' ws: wss:",
      "worker-src 'self' blob:",
      "object-src 'none'",
      "base-uri 'self'",
      "frame-ancestors 'none'"
    ].join('; ')
  );
  if (secure) reply.header('strict-transport-security', 'max-age=31536000; includeSubDomains');
}

export async function buildApp(options: BuildAppOptions = {}): Promise<BuiltApp> {
  const cwd = options.cwd ?? process.cwd();
  const config = options.config ?? defaultRuntimeConfig;
  const app = Fastify({
    logger: options.logger ?? false,
    bodyLimit: 1024 * 1024,
    trustProxy: false,
    disableRequestLogging: true
  });

  await app.register(websocket, { options: { maxPayload: 1024 * 1024 } });
  await app.register(cors, {
    origin: ['http://127.0.0.1:5173', 'http://localhost:5173'],
    methods: ['GET', 'POST', 'PUT', 'DELETE', 'OPTIONS'],
    credentials: false
  });

  const saves = new SaveStore(
    options.saveDir ?? path.join(cwd, 'data', 'saves'),
    config.server.maxSaveFiles,
    config.server.maxSaveBytes
  );
  await saves.init();
  const ai = new AiService(config.ai, options.ollamaApiKey ?? null, 'genesis');
  const controller = new GameController({
    config,
    ai,
    saves,
    startLoop: options.startLoop ?? true
  });
  const authToken = options.authToken ?? null;
  const proposalStore = new Map<string, ProposalEntry>();
  const rateBuckets = new Map<string, { start: number; count: number }>();
  const startedAt = Date.now();

  const limit = (key: string, max: number, windowMs = 60_000): boolean => {
    const now = Date.now();
    const bucket = rateBuckets.get(key);
    if (!bucket || now - bucket.start > windowMs) {
      rateBuckets.set(key, { start: now, count: 1 });
      return true;
    }
    bucket.count += 1;
    return bucket.count <= max;
  };

  const authenticated = (request: FastifyRequest): boolean => {
    if (!config.server.allowRemoteAccess) return true;
    if (!authToken) return false;
    const header = request.headers.authorization;
    const headerToken = header?.startsWith('Bearer ') ? header.slice(7) : null;
    const query = request.query as Record<string, unknown> | undefined;
    const queryToken = typeof query?.token === 'string' ? query.token : null;
    return headerToken === authToken || queryToken === authToken;
  };

  app.addHook('onRequest', async (request, reply) => {
    if (request.url === '/api/health' || request.method === 'OPTIONS') return;
    if (!request.url.startsWith('/api/')) return;
    if (!authenticated(request)) {
      reply.code(401).send({ error: 'unauthorized' });
      return reply;
    }
  });

  app.addHook('onSend', async (request, reply, payload) => {
    securityHeaders(reply, request.protocol === 'https');
    return payload;
  });

  app.get('/api/health', async () => ({
    ok: true,
    name: APP_NAME,
    version: APP_VERSION,
    protocolVersion: PROTOCOL_VERSION,
    worldId: controller.worldIdentifier,
    population: controller.state.characters.length,
    tick: controller.state.tick,
    aiEnabled: config.ai.enabled,
    uptimeSeconds: Math.floor((Date.now() - startedAt) / 1000)
  }));

  app.get('/api/config', async () => ({
    config,
    ai: ai.statusOrDisabled(),
    profile: config.ai.profile
  }));

  app.put('/api/config', async (request, reply) => {
    if (!limit(`config:${request.ip}`, 10)) {
      return reply.code(429).send({ error: 'rate_limited' });
    }
    const parsed = runtimeConfigSchema.safeParse(request.body);
    if (!parsed.success) {
      return reply.code(400).send({
        error: 'invalid_config',
        issues: parsed.error.issues.slice(0, 5).map((issue) => ({
          path: issue.path.join('.'),
          message: issue.message
        }))
      });
    }
    if (parsed.data.server.allowRemoteAccess && !authToken) {
      return reply.code(400).send({
        error: 'auth_token_required',
        message: 'Remote access requires GENESIS_AUTH_TOKEN in the environment and a restart.'
      });
    }
    controller.updateConfig(parsed.data);
    return {
      ok: true,
      config: parsed.data,
      note: 'AI settings apply immediately. Server bind settings require a restart; world seed applies to new worlds.'
    };
  });

  app.get('/api/state', async () => controller.snapshot());
  app.get('/api/metrics', async () => computeMetrics(controller.state));

  app.post('/api/speed', async (request, reply) => {
    const parsed = z
      .object({ speed: z.union([z.literal(0), z.literal(1), z.literal(2), z.literal(5), z.literal(20)]) })
      .safeParse(request.body);
    if (!parsed.success) return reply.code(400).send({ error: 'invalid_speed' });
    controller.setSpeed(parsed.data.speed);
    return { ok: true, speed: parsed.data.speed, paused: controller.paused };
  });

  app.get('/api/characters/:id', async (request, reply) => {
    const { id } = request.params as { id: string };
    const character = controller.state.characters.find((candidate) => candidate.id === id);
    if (!character) return reply.code(404).send({ error: 'not_found' });
    const events = controller.state.events
      .filter((event) => event.participants.includes(id))
      .slice(-40);
    return {
      character,
      events,
      workplace: controller.state.structures.find(
        (structure) => structure.id === character.workplaceId
      ) ?? null,
      home: controller.state.structures.find((structure) => structure.id === character.homeId) ?? null
    };
  });

  app.get('/api/events', async (request) => {
    const query = request.query as Record<string, string | undefined>;
    const after = Number(query.after ?? 0);
    const limitCount = Math.min(200, Math.max(1, Number(query.limit ?? 80)));
    const events = controller.state.events
      .filter((event) => event.id > (Number.isFinite(after) ? after : 0))
      .slice(-limitCount);
    return { events };
  });

  app.get('/api/events/:id', async (request, reply) => {
    const { id } = request.params as { id: string };
    const numeric = Number(id);
    const event = controller.state.events.find((candidate) => candidate.id === numeric);
    if (!event) return reply.code(404).send({ error: 'not_found' });
    const chain: typeof controller.state.events = [];
    const seen = new Set<number>();
    const walk = (eventId: number, depth: number): void => {
      if (depth > 4 || seen.has(eventId)) return;
      seen.add(eventId);
      const candidate = controller.state.events.find((entry) => entry.id === eventId);
      if (!candidate) return;
      chain.push(candidate);
      for (const cause of candidate.causes) walk(cause, depth + 1);
    };
    walk(event.id, 0);
    return { event, chain };
  });

  app.post('/api/commands', async (request, reply) => {
    if (!limit(`commands:${request.ip}`, 60)) {
      return reply.code(429).send({ error: 'rate_limited' });
    }
    const parsed = commandBatchSchema.safeParse(request.body);
    if (!parsed.success) {
      return reply.code(400).send({
        error: 'invalid_commands',
        issues: parsed.error.issues.slice(0, 8).map((issue) => ({
          path: issue.path.join('.'),
          message: issue.message
        }))
      });
    }
    return controller.applyCommandBatch(parsed.data.commands, 'player');
  });

  app.get('/api/saves', async () => ({ saves: await saves.list() }));

  app.post('/api/saves', async (request, reply) => {
    const parsed = z
      .object({ name: z.string().min(1).max(49), label: z.string().max(80).optional() })
      .safeParse(request.body);
    if (!parsed.success) return reply.code(400).send({ error: 'invalid_name' });
    try {
      const meta = await controller.save(parsed.data.name, parsed.data.label);
      return { ok: true, save: meta };
    } catch (error) {
      return reply.code(400).send({
        error: 'save_failed',
        message: error instanceof Error ? error.message : 'Could not save.'
      });
    }
  });

  app.post('/api/saves/:name/load', async (request, reply) => {
    const { name } = request.params as { name: string };
    try {
      await controller.load(name);
      return { ok: true, snapshot: controller.snapshot() };
    } catch (error) {
      return reply.code(400).send({
        error: 'load_failed',
        message: error instanceof Error ? error.message : 'Could not load that save.'
      });
    }
  });

  app.delete('/api/saves/:name', async (request, reply) => {
    const { name } = request.params as { name: string };
    try {
      await saves.delete(name);
      return { ok: true };
    } catch {
      return reply.code(404).send({ error: 'not_found' });
    }
  });

  app.get('/api/replay', async (request, reply) => {
    reply.header('content-disposition', 'attachment; filename="genesis-replay.json"');
    return controller.replayFile();
  });

  app.post('/api/world/new', async (request, reply) => {
    const parsed = z
      .object({
        seed: z.number().int().min(0).max(2 ** 32 - 1).optional(),
        preset: z.string().max(48).optional()
      })
      .safeParse(request.body ?? {});
    if (!parsed.success) return reply.code(400).send({ error: 'invalid_world_request' });
    controller.newWorld(parsed.data.seed, parsed.data.preset);
    return { ok: true, snapshot: controller.snapshot() };
  });

  app.get('/api/ai/status', async () => ({
    status: ai.statusOrDisabled(),
    profile: config.ai.profile,
    features: config.ai.features
  }));

  app.post('/api/ai/pause', async (request, reply) => {
    const parsed = z.object({ paused: z.boolean() }).safeParse(request.body);
    if (!parsed.success) return reply.code(400).send({ error: 'invalid_request' });
    ai.pause(parsed.data.paused);
    return { ok: true, status: ai.statusOrDisabled() };
  });

  const providerOverride = z
    .object({
      provider: z.enum(['ollama', 'llamacpp', 'mock', 'disabled']).optional(),
      endpoint: z.string().url().max(300).optional(),
      model: z.string().max(120).optional()
    })
    .optional();

  app.post('/api/ai/test', async (request, reply) => {
    if (!limit(`ai-test:${request.ip}`, 6)) {
      return reply.code(429).send({ error: 'rate_limited' });
    }
    const parsed = providerOverride.safeParse(request.body ?? {});
    return ai.testConnection(parsed.success ? parsed.data : undefined);
  });

  app.get('/api/ai/models', async (request, reply) => {
    if (!limit(`ai-models:${request.ip}`, 10)) {
      return reply.code(429).send({ error: 'rate_limited' });
    }
    return { models: await ai.listModels() };
  });

  app.post('/api/ai/models', async (request, reply) => {
    if (!limit(`ai-models:${request.ip}`, 10)) {
      return reply.code(429).send({ error: 'rate_limited' });
    }
    const parsed = providerOverride.safeParse(request.body ?? {});
    if (!parsed.success) return reply.code(400).send({ error: 'invalid_request' });
    return { models: await ai.listModels(parsed.data) };
  });

  app.post('/api/ai/pull', async (request, reply) => {
    if (!limit(`ai-pull:${request.ip}`, 4, 10 * 60_000)) {
      return reply.code(429).send({ error: 'rate_limited' });
    }
    const parsed = z
      .object({
        model: z.string().min(1).max(120),
        provider: z.enum(['ollama', 'llamacpp', 'mock', 'disabled']).optional(),
        endpoint: z.string().url().max(300).optional()
      })
      .safeParse(request.body);
    if (!parsed.success) return reply.code(400).send({ error: 'invalid_request' });
    return ai.pullModel(parsed.data.model, {
      provider: parsed.data.provider,
      endpoint: parsed.data.endpoint
    });
  });

  app.post('/api/ai/nl', async (request, reply) => {
    if (!limit(`ai-nl:${request.ip}`, 20)) {
      return reply.code(429).send({ error: 'rate_limited' });
    }
    const parsed = z.object({ text: z.string().min(1).max(600) }).safeParse(request.body);
    if (!parsed.success) return reply.code(400).send({ error: 'invalid_request' });
    const translated = await ai.translate(controller.state, parsed.data.text);
    const mapping = mapIntents(controller.state, translated.intents);
    let commands = mapping.commands;
    let preview =
      commands.length > 0 ? previewCommands(controller.state, commands) : null;
    if (preview && !preview.ok) {
      commands = commands.filter(
        (command) => previewCommands(controller.state, [command]).ok
      );
      preview = commands.length > 0 ? previewCommands(controller.state, commands) : null;
    }
    const validIds = new Set(commands.map((command) => command.commandId));
    const proposals = mapping.proposals.filter((proposal) =>
      validIds.has(proposal.command.commandId)
    );
    const intentIssues: CommandIssue[] = mapping.issues.map((message, index) => ({
      commandId: '',
      index,
      code: 'intent',
      message: message.slice(0, 200)
    }));
    let token: string | null = null;
    const now = Date.now();
    for (const [key, entry] of proposalStore) {
      if (entry.expiresAt <= now) proposalStore.delete(key);
    }
    if (commands.length > 0 && preview?.ok) {
      token = randomUUID();
      proposalStore.set(token, {
        commands,
        revision: controller.state.revision,
        expiresAt: now + 120_000
      });
    }
    return {
      ok: commands.length > 0 && (preview?.ok ?? false),
      source: translated.source,
      message: [translated.message, ...mapping.issues].filter(Boolean).join(' '),
      proposals,
      issues: [...intentIssues, ...(preview?.issues ?? [])],
      preview,
      token
    };
  });

  app.post('/api/ai/confirm', async (request, reply) => {
    if (!limit(`ai-confirm:${request.ip}`, 20)) {
      return reply.code(429).send({ error: 'rate_limited' });
    }
    const parsed = z.object({ token: z.string().uuid() }).safeParse(request.body);
    if (!parsed.success) return reply.code(400).send({ error: 'invalid_request' });
    const entry = proposalStore.get(parsed.data.token);
    if (!entry || entry.expiresAt <= Date.now()) {
      proposalStore.delete(parsed.data.token);
      return reply.code(400).send({ error: 'proposal_expired', message: 'Preview again.' });
    }
    if (entry.revision !== controller.state.revision) {
      proposalStore.delete(parsed.data.token);
      return reply.code(409).send({
        error: 'stale_proposal',
        message: 'The world changed. Review the proposal again.'
      });
    }
    const result = controller.applyCommandBatch(entry.commands, 'ai');
    proposalStore.delete(parsed.data.token);
    return result;
  });

  app.post('/api/ai/inner-voice', async (request, reply) => {
    if (!limit(`ai-inner:${request.ip}`, 12)) {
      return reply.code(429).send({ error: 'rate_limited' });
    }
    const parsed = z
      .object({ characterId: z.string().min(1).max(40) })
      .safeParse(request.body);
    if (!parsed.success) return reply.code(400).send({ error: 'invalid_request' });
    return ai.innerVoice(controller.state, parsed.data.characterId);
  });

  app.post('/api/ai/oracle', async (request, reply) => {
    if (!limit(`ai-oracle:${request.ip}`, 6)) {
      return reply.code(429).send({ error: 'rate_limited' });
    }
    const parsed = z
      .object({ focus: z.string().max(40).optional() })
      .safeParse(request.body ?? {});
    if (!parsed.success) return reply.code(400).send({ error: 'invalid_request' });
    return ai.oracle(controller.state, parsed.data.focus ?? 'general');
  });

  app.post('/api/ai/chronicle', async (request, reply) => {
    if (!limit(`ai-chronicle:${request.ip}`, 6)) {
      return reply.code(429).send({ error: 'rate_limited' });
    }
    return ai.chronicle(controller.state);
  });

  app.post('/api/ai/dialogue', async (request, reply) => {
    if (!limit(`ai-dialogue:${request.ip}`, 20)) {
      return reply.code(429).send({ error: 'rate_limited' });
    }
    const parsed = z
      .object({ characterId: z.string().min(1).max(40), question: z.string().max(400) })
      .safeParse(request.body);
    if (!parsed.success) return reply.code(400).send({ error: 'invalid_request' });
    return ai.dialogue(controller.state, parsed.data.characterId, parsed.data.question);
  });

  // WebSocket: authoritative snapshots and deltas.
  app.get('/ws', { websocket: true }, (socket, request) => {
    if (!authenticated(request)) {
      socket.close(1008, 'unauthorized');
      return;
    }
    const ws = socket as unknown as SocketLike & {
      on(event: 'message', handler: (data: { toString(): string }) => void): void;
      on(event: 'close', handler: () => void): void;
      on(event: 'error', handler: (error: unknown) => void): void;
    };
    controller.addClient(ws);
    let windowStart = Date.now();
    let messageCount = 0;
    ws.on('message', (data) => {
      const now = Date.now();
      if (now - windowStart > 1000) {
        windowStart = now;
        messageCount = 0;
      }
      messageCount += 1;
      if (messageCount > 60) return;
      let parsedJson: unknown;
      try {
        parsedJson = JSON.parse(data.toString());
      } catch {
        ws.send(JSON.stringify({ type: 'error', code: 'invalid_json', message: 'Malformed message.' }));
        return;
      }
      const parsed = clientMessageSchema.safeParse(parsedJson);
      if (!parsed.success) {
        ws.send(
          JSON.stringify({
            type: 'error',
            code: 'invalid_message',
            message: parsed.error.issues[0]?.message ?? 'Invalid message.'
          })
        );
        return;
      }
      const message = parsed.data;
      if (message.type === 'command') {
        const result = controller.applyCommandBatch([message.command], 'player');
        ws.send(
          JSON.stringify({
            type: 'commandAck',
            commandId: message.command.commandId,
            result
          })
        );
      } else if (message.type === 'commandBatch') {
        const result = controller.applyCommandBatch(message.commands, 'player');
        ws.send(JSON.stringify({ type: 'commandAck', commandId: null, result }));
      } else if (message.type === 'setSpeed') {
        controller.setSpeed(message.speed);
      } else if (message.type === 'resync' || message.type === 'hello') {
        controller.resyncClient(ws);
      } else if (message.type === 'ping') {
        ws.send(JSON.stringify({ type: 'pong', serverTime: Date.now() }));
      }
    });
    ws.on('close', () => controller.removeClient(ws));
    ws.on('error', () => controller.removeClient(ws));
  });

  const webRoot = options.webRoot ?? path.join(cwd, 'apps', 'web', 'dist');
  const hasWeb = existsSync(path.join(webRoot, 'index.html'));
  if (existsSync(webRoot)) {
    await app.register(fastifyStatic, { root: webRoot, prefix: '/', wildcard: true });
  }

  app.get('/', async (_request, reply) => {
    if (hasWeb) return reply.sendFile('index.html');
    return {
      name: APP_NAME,
      version: APP_VERSION,
      status: 'ok',
      message: 'The web client is not built. Run npm run dev or npm run build.'
    };
  });

  app.setNotFoundHandler((request, reply) => {
    if (request.url.startsWith('/api/') || request.url === '/ws') {
      return reply.code(404).send({ error: 'not_found' });
    }
    if (hasWeb && request.method === 'GET' && !request.url.includes('.')) {
      return reply.type('text/html').sendFile('index.html');
    }
    return reply.code(404).send({ error: 'not_found' });
  });

  app.setErrorHandler((error, request, reply) => {
    request.log.error({ err: error }, 'request failed');
    if ((error as { validation?: unknown }).validation) {
      return reply.code(400).send({ error: 'invalid_request' });
    }
    return reply.code(500).send({ error: 'internal_error' });
  });

  return { app, controller, ai, saves, config };
}

export { OPEN };
