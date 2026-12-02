import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { loadConfig } from './config.js';
import { buildApp } from './app.js';

async function main(): Promise<void> {
  // npm workspaces run scripts with the workspace as cwd. Resolve the repo root
  // from this module so config/, data/ and apps/web/dist always resolve.
  const moduleDir = path.dirname(fileURLToPath(import.meta.url));
  const cwd = path.resolve(moduleDir, '../../..');
  const loaded = loadConfig(cwd);
  const { config } = loaded;

  const host =
    !config.server.allowRemoteAccess && config.server.host !== '127.0.0.1' && config.server.host !== 'localhost'
      ? '127.0.0.1'
      : config.server.host;

  const built = await buildApp({
    config,
    cwd,
    logger: true,
    authToken: loaded.authToken,
    ollamaApiKey: loaded.ollamaApiKey
  });
  built.controller.start();

  const address = await built.app.listen({ host, port: config.server.port });
  built.app.log.info(
    { address, aiEnabled: config.ai.enabled, provider: config.ai.provider, model: config.ai.model },
    'GENESIS is awake'
  );
  if (!config.server.allowRemoteAccess) {
    built.app.log.info('Bound to loopback only. Remote access requires explicit opt-in and a token.');
  }

  const shutdown = async (signal: string): Promise<void> => {
    built.app.log.info({ signal }, 'shutting down');
    built.controller.stop();
    await built.app.close();
    process.exit(0);
  };
  process.on('SIGINT', () => void shutdown('SIGINT'));
  process.on('SIGTERM', () => void shutdown('SIGTERM'));
}

main().catch((error) => {
  console.error('Failed to start GENESIS:', error instanceof Error ? error.message : error);
  process.exit(1);
});
