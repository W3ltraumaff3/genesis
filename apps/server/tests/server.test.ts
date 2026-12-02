import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { mkdtemp, rm } from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import type { FastifyInstance } from 'fastify';
import { defaultRuntimeConfig, type RuntimeConfig } from '@genesis/contracts';
import { buildApp } from '../src/app.js';

function testConfig(): RuntimeConfig {
  const config = structuredClone(defaultRuntimeConfig);
  config.server.pauseWhenNoClients = false;
  config.world.width = 32;
  config.world.height = 32;
  config.world.initialPopulation = 12;
  config.world.seed = 99;
  config.ai.enabled = false;
  config.ai.provider = 'disabled';
  config.ai.model = '';
  return config;
}

describe('HTTP API', () => {
  let app: FastifyInstance;
  let tempDir: string;

  beforeAll(async () => {
    tempDir = await mkdtemp(path.join(os.tmpdir(), 'genesis-server-'));
    const built = await buildApp({
      config: testConfig(),
      cwd: tempDir,
      saveDir: path.join(tempDir, 'saves'),
      startLoop: false,
      logger: false
    });
    app = built.app;
  });

  afterAll(async () => {
    await app.close();
    await rm(tempDir, { recursive: true, force: true });
  });

  it('reports health and security headers', async () => {
    const response = await app.inject({ method: 'GET', url: '/api/health' });
    expect(response.statusCode).toBe(200);
    const body = response.json();
    expect(body.ok).toBe(true);
    expect(body.name).toBe('GENESIS');
    expect(response.headers['x-content-type-options']).toBe('nosniff');
    expect(response.headers['x-frame-options']).toBe('DENY');
    expect(response.headers['content-security-policy']).toContain("default-src 'self'");
  });

  it('serves a snapshot without secrets', async () => {
    const response = await app.inject({ method: 'GET', url: '/api/state' });
    expect(response.statusCode).toBe(200);
    const body = response.json();
    expect(body.state.characters.length).toBe(12);
    expect(body.state.schemaVersion).toBe(1);
    expect(JSON.stringify(body)).not.toMatch(/apiKey|authToken|GENESIS_OLLAMA_API_KEY/);
  });

  it('applies valid commands and rejects invalid ones without mutation', async () => {
    const before = await app.inject({ method: 'GET', url: '/api/state' });
    const beforeRevision = before.json().revision;
    const rain = await app.inject({
      method: 'POST',
      url: '/api/commands',
      payload: {
        commands: [
          {
            commandId: 'test-rain',
            source: 'player',
            type: 'setWeather',
            weatherKind: 'rain',
            durationMinutes: 120
          }
        ]
      }
    });
    expect(rain.statusCode).toBe(200);
    expect(rain.json().ok).toBe(true);
    expect(rain.json().revision).toBe(beforeRevision + 1);

    const state = (await app.inject({ method: 'GET', url: '/api/state' })).json();
    expect(state.state.weather.kind).toBe('rain');

    const waterIndex = state.state.terrain.findIndex(
      (tile: { kind: string }) => tile.kind === 'water'
    );
    const width = state.state.width;
    const water = { x: waterIndex % width, y: Math.floor(waterIndex / width) };
    const characterId = state.state.characters[0].id;
    const invalid = await app.inject({
      method: 'POST',
      url: '/api/commands',
      payload: {
        commands: [
          {
            commandId: 'test-move',
            source: 'player',
            type: 'moveEntity',
            entityKind: 'character',
            entityId: characterId,
            to: water
          }
        ]
      }
    });
    expect(invalid.statusCode).toBe(200);
    expect(invalid.json().ok).toBe(false);
    expect(invalid.json().issues[0].code).toBe('invalid-drop');
  });

  it('round-trips a save and rejects path traversal names', async () => {
    const saved = await app.inject({
      method: 'POST',
      url: '/api/saves',
      payload: { name: 'Slot 1', label: 'test save' }
    });
    expect(saved.statusCode).toBe(200);
    expect(saved.json().save.name).toBe('Slot 1');

    const list = await app.inject({ method: 'GET', url: '/api/saves' });
    expect(list.json().saves.some((entry: { name: string }) => entry.name === 'Slot 1')).toBe(true);

    await app.inject({
      method: 'POST',
      url: '/api/commands',
      payload: {
        commands: [
          {
            commandId: 'drought',
            source: 'player',
            type: 'setWeather',
            weatherKind: 'drought',
            durationMinutes: 300
          }
        ]
      }
    });
    const loaded = await app.inject({ method: 'POST', url: '/api/saves/Slot 1/load' });
    expect(loaded.statusCode).toBe(200);
    expect(loaded.json().snapshot.state.weather.kind).toBe('rain');

    const traversal = await app.inject({
      method: 'POST',
      url: '/api/saves',
      payload: { name: '../evil' }
    });
    expect(traversal.statusCode).toBe(400);
  });

  it('turns an offline natural-language request into a confirmable preview', async () => {
    const response = await app.inject({
      method: 'POST',
      url: '/api/ai/nl',
      payload: { text: 'make it rain over the village' }
    });
    expect(response.statusCode).toBe(200);
    const body = response.json();
    expect(body.source).toBe('offline');
    expect(body.proposals.length).toBeGreaterThan(0);
    expect(body.token).toBeTruthy();
    expect(body.preview).not.toBeNull();

    const confirm = await app.inject({
      method: 'POST',
      url: '/api/ai/confirm',
      payload: { token: body.token }
    });
    expect(confirm.statusCode).toBe(200);
    expect(confirm.json().ok).toBe(true);
    const state = (await app.inject({ method: 'GET', url: '/api/state' })).json();
    expect(state.state.weather.kind).toBe('rain');
  });

  it('offers deterministic oracle, chronicle and inner-voice fallbacks when AI is off', async () => {
    const oracle = await app.inject({ method: 'POST', url: '/api/ai/oracle', payload: { focus: 'general' } });
    expect(oracle.statusCode).toBe(200);
    expect(oracle.json().source).toBe('offline');
    expect(oracle.json().suggestions).toHaveLength(3);
    expect(oracle.json().suggestions[0].suggestedPrompt.length).toBeGreaterThan(3);

    const chronicle = await app.inject({ method: 'POST', url: '/api/ai/chronicle', payload: {} });
    expect(chronicle.statusCode).toBe(200);
    expect(chronicle.json().text).toMatch(/Day 1/);
    expect(chronicle.json().evidenceIds.length).toBeGreaterThan(0);

    const state = (await app.inject({ method: 'GET', url: '/api/state' })).json();
    const characterId = state.state.characters[0].id;
    const voice = await app.inject({
      method: 'POST',
      url: '/api/ai/inner-voice',
      payload: { characterId }
    });
    expect(voice.statusCode).toBe(200);
    expect(voice.json().text.length).toBeGreaterThan(3);
    expect(voice.json().source).toBe('offline');
  });

  it('does not expose a disabled AI as working', async () => {
    const status = await app.inject({ method: 'GET', url: '/api/ai/status' });
    expect(status.statusCode).toBe(200);
    expect(status.json().status.enabled).toBe(false);
    expect(status.json().status.provider).toBe('disabled');
  });
});

describe('remote access authentication', () => {
  let app: FastifyInstance;
  let tempDir: string;

  beforeAll(async () => {
    tempDir = await mkdtemp(path.join(os.tmpdir(), 'genesis-auth-'));
    const config = testConfig();
    config.server.allowRemoteAccess = true;
    const built = await buildApp({
      config,
      cwd: tempDir,
      saveDir: path.join(tempDir, 'saves'),
      startLoop: false,
      logger: false,
      authToken: 'test-secret-token'
    });
    app = built.app;
  });

  afterAll(async () => {
    await app.close();
    await rm(tempDir, { recursive: true, force: true });
  });

  it('requires the bearer token for API access but leaves health open', async () => {
    const health = await app.inject({ method: 'GET', url: '/api/health' });
    expect(health.statusCode).toBe(200);
    const denied = await app.inject({ method: 'GET', url: '/api/state' });
    expect(denied.statusCode).toBe(401);
    const allowed = await app.inject({
      method: 'GET',
      url: '/api/state',
      headers: { authorization: 'Bearer test-secret-token' }
    });
    expect(allowed.statusCode).toBe(200);
    const wrong = await app.inject({
      method: 'GET',
      url: '/api/state',
      headers: { authorization: 'Bearer wrong' }
    });
    expect(wrong.statusCode).toBe(401);
  });
});
