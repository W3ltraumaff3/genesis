import { readFileSync, existsSync } from 'node:fs';
import path from 'node:path';
import { runtimeConfigSchema, type RuntimeConfig } from '@genesis/contracts';

export interface LoadedConfig {
  config: RuntimeConfig;
  configPath: string | null;
  authToken: string | null;
  ollamaApiKey: string | null;
}

function readJson(file: string): unknown {
  return JSON.parse(readFileSync(file, 'utf8'));
}

/**
 * Minimal .env loader for the local server. Values already present in the
 * environment win. The file is gitignored and never returned by the API.
 */
function loadDotEnv(cwd: string, env: NodeJS.ProcessEnv): void {
  const file = path.join(cwd, '.env');
  if (!existsSync(file)) return;
  let text: string;
  try {
    text = readFileSync(file, 'utf8');
  } catch {
    return;
  }
  for (const line of text.split(/\r?\n/)) {
    const trimmed = line.trim();
    if (!trimmed || trimmed.startsWith('#')) continue;
    const match = /^([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*)$/.exec(trimmed);
    if (!match) continue;
    const [, key, rawValue] = match;
    if (env[key] !== undefined) continue;
    let value = rawValue.trim();
    if (
      (value.startsWith('"') && value.endsWith('"')) ||
      (value.startsWith("'") && value.endsWith("'"))
    ) {
      value = value.slice(1, -1);
    }
    env[key] = value;
  }
}

/**
 * Load configuration from (in order): GENESIS_CONFIG, config/genesis.json,
 * built-in defaults. Environment variables override only deployment-critical
 * fields. Secrets come exclusively from the environment and are never part of
 * the config object returned to clients.
 */
export function loadConfig(cwd = process.cwd(), env = process.env): LoadedConfig {
  loadDotEnv(cwd, env);
  const candidates = [
    env.GENESIS_CONFIG,
    path.join(cwd, 'config', 'genesis.json')
  ].filter((candidate): candidate is string => typeof candidate === 'string' && candidate.length > 0);

  let raw: Record<string, unknown> = {};
  let configPath: string | null = null;
  for (const candidate of candidates) {
    if (!existsSync(candidate)) continue;
    const parsed = readJson(candidate);
    if (parsed && typeof parsed === 'object' && !Array.isArray(parsed)) {
      raw = parsed as Record<string, unknown>;
      configPath = candidate;
      break;
    }
  }

  const server = { ...(raw.server as Record<string, unknown> | undefined) };
  if (env.GENESIS_HOST) server.host = env.GENESIS_HOST;
  if (env.GENESIS_PORT) server.port = Number(env.GENESIS_PORT);
  if (env.GENESIS_ALLOW_REMOTE === '1' || env.GENESIS_ALLOW_REMOTE === 'true') {
    server.allowRemoteAccess = true;
  }
  const ai = { ...(raw.ai as Record<string, unknown> | undefined) };
  if (env.GENESIS_OLLAMA_ENDPOINT) ai.endpoint = env.GENESIS_OLLAMA_ENDPOINT;
  if (env.GENESIS_OLLAMA_MODEL) ai.model = env.GENESIS_OLLAMA_MODEL;
  if (env.GENESIS_AI_ENABLED === '1' || env.GENESIS_AI_ENABLED === 'true') ai.enabled = true;
  if (env.GENESIS_AI_PROVIDER) ai.provider = env.GENESIS_AI_PROVIDER;
  if (env.GENESIS_AI_PROFILE) ai.profile = env.GENESIS_AI_PROFILE;

  const config = runtimeConfigSchema.parse({ ...raw, server, ai });
  const authToken = env.GENESIS_AUTH_TOKEN?.trim() || null;
  if (config.server.allowRemoteAccess && !authToken) {
    throw new Error(
      'Remote access is enabled but GENESIS_AUTH_TOKEN is not set. Set a long random token or keep allowRemoteAccess=false.'
    );
  }
  const ollamaApiKey = env.GENESIS_OLLAMA_API_KEY?.trim() || null;
  return { config, configPath, authToken, ollamaApiKey };
}
