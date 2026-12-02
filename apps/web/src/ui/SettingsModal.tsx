import { useEffect, useState } from 'react';
import type { GraphicsConfig, ProviderTestResult, RuntimeConfig } from '@genesis/contracts';
import {
  APP_VERSION,
  DIFFICULTY_PRESETS,
  PRESET_LABELS,
  type PresetId
} from '@genesis/contracts';
import { authHeaders } from '../game/auth.js';
import type { GameStore } from '../game/store.js';
import type { SaveMetaView, UiState } from '../game/types.js';
import { shortDate } from './format.js';
import { Icon } from './icons.js';

type Tab = 'graphics' | 'ai' | 'world' | 'about';
const DEFAULT_MODEL = 'qwen3.8:27b-mtp-q4_K_M';

function parseEndpoint(endpoint: string): { protocol: 'http' | 'https'; host: string; port: string } {
  try {
    const url = new URL(endpoint);
    return {
      protocol: url.protocol === 'https:' ? 'https' : 'http',
      host: url.hostname || '127.0.0.1',
      port: url.port || (url.protocol === 'https:' ? '443' : '11434')
    };
  } catch {
    return { protocol: 'http', host: '127.0.0.1', port: '11434' };
  }
}

export function SettingsModal({ store, ui }: { store: GameStore; ui: UiState }) {
  const [tab, setTab] = useState<Tab>('graphics');
  const [config, setConfig] = useState<RuntimeConfig | null>(null);
  const [endpointProtocol, setEndpointProtocol] = useState<'http' | 'https'>('http');
  const [endpointHost, setEndpointHost] = useState('127.0.0.1');
  const [endpointPort, setEndpointPort] = useState('11434');
  const [modelsLoading, setModelsLoading] = useState(false);
  const [pulling, setPulling] = useState(false);
  const [pullArmed, setPullArmed] = useState(false);
  const [configError, setConfigError] = useState<string | null>(null);
  const [testResult, setTestResult] = useState<ProviderTestResult | null>(null);
  const [testing, setTesting] = useState(false);
  const [models, setModels] = useState<string[]>([]);
  const [saves, setSaves] = useState<SaveMetaView[]>([]);
  const [saveName, setSaveName] = useState('My valley');
  const [seed, setSeed] = useState(ui.state.seed);
  const [preset, setPreset] = useState<PresetId>('new-beginnings');
  const [confirmNew, setConfirmNew] = useState(false);
  const [loadingSaves, setLoadingSaves] = useState(false);

  useEffect(() => {
    if (!ui.showSettings) return;
    if (tab === 'ai' && ui.mode === 'server' && !config) {
      void store
        .getServerConfig()
        .then((value) => {
          if (value) setConfig(structuredClone(value as RuntimeConfig));
          else setConfigError('Could not load server configuration.');
        })
        .catch(() => setConfigError('Could not load server configuration.'));
    }
    if (tab === 'world') {
      setLoadingSaves(true);
      void store.listSaves().then((result) => {
        setSaves(result);
        setLoadingSaves(false);
      });
    }
  }, [ui.showSettings, tab, ui.mode, config, store]);

  useEffect(() => {
    if (!config?.ai.endpoint) return;
    const parts = parseEndpoint(config.ai.endpoint);
    setEndpointProtocol(parts.protocol);
    setEndpointHost(parts.host);
    setEndpointPort(parts.port);
  }, [config?.ai.endpoint]);

  useEffect(() => {
    if (tab !== 'ai' || ui.mode !== 'server' || !config) return;
    if (models.length > 0 || modelsLoading) return;
    void fetchModels();
  }, [tab, ui.mode, config?.ai.provider, config?.ai.endpoint]);

  if (!ui.showSettings) return null;

  const updateGraphics = (partial: Partial<GraphicsConfig>): void => {
    store.updateGraphics({ ...ui.graphics, ...partial });
  };

  const updateAi = (partial: Partial<RuntimeConfig['ai']>): void => {
    setConfig((current) => (current ? { ...current, ai: { ...current.ai, ...partial } } : current));
  };

  const updateEndpoint = (
    protocol: 'http' | 'https',
    host: string,
    port: string
  ): void => {
    setEndpointProtocol(protocol);
    setEndpointHost(host);
    setEndpointPort(port);
    updateAi({ endpoint: `${protocol}://${host}:${port}` });
  };


  const testConnection = async (): Promise<void> => {
    setTesting(true);
    setTestResult(null);
    try {
      const response = await fetch('/api/ai/test', {
        method: 'POST',
        headers: { 'content-type': 'application/json', ...authHeaders() },
        body: JSON.stringify({
          provider: config?.ai.provider,
          endpoint: config?.ai.endpoint,
          model: config?.ai.model
        })
      });
      if (!response.ok) throw new Error(`HTTP ${response.status}`);
      setTestResult((await response.json()) as ProviderTestResult);
    } catch (error) {
      setTestResult({
        ok: false,
        endpoint: config?.ai.endpoint ?? '',
        latencyMs: null,
        models: [],
        message: error instanceof Error ? error.message : 'Connection test failed'
      });
    } finally {
      setTesting(false);
    }
  };

  const fetchModels = async (): Promise<void> => {
    if (!config) return;
    setModelsLoading(true);
    try {
      const response = await fetch('/api/ai/models', {
        method: 'POST',
        headers: { 'content-type': 'application/json', ...authHeaders() },
        body: JSON.stringify({
          provider: config.ai.provider,
          endpoint: config.ai.endpoint,
          model: config.ai.model
        })
      });
      if (!response.ok) throw new Error(`HTTP ${response.status}`);
      const data = (await response.json()) as { models: string[] };
      setModels(data.models);
      if (data.models.length > 0 && !config.ai.model) {
        const preferred =
          data.models.find((model) => model.includes('qwen3.8')) ?? data.models[0];
        updateAi({ model: preferred });
      }
    } catch {
      setModels([]);
      store.toast('The model server did not answer. Check host and port.', 'warn');
    } finally {
      setModelsLoading(false);
    }
  };

  const pullModel = async (): Promise<void> => {
    if (!config?.ai.model) {
      store.toast('Choose a model first.', 'warn');
      return;
    }
    setPulling(true);
    try {
      const response = await fetch('/api/ai/pull', {
        method: 'POST',
        headers: { 'content-type': 'application/json', ...authHeaders() },
        body: JSON.stringify({
          model: config.ai.model,
          provider: config.ai.provider,
          endpoint: config.ai.endpoint
        })
      });
      const data = (await response.json()) as { ok?: boolean; message?: string };
      if (!response.ok) throw new Error(data.message ?? `HTTP ${response.status}`);
      store.toast(data.message ?? 'Model ready.', data.ok === false ? 'warn' : 'success');
      await fetchModels();
    } catch (error) {
      store.toast(error instanceof Error ? error.message : 'Model pull failed.', 'error');
    } finally {
      setPulling(false);
      setPullArmed(false);
    }
  };

  return (
    <div className="modal-backdrop" role="presentation" onClick={() => store.openPanel(null)}>
      <div
        className="modal settings-modal"
        role="dialog"
        aria-modal="true"
        aria-label="Settings"
        onClick={(event) => event.stopPropagation()}
      >
        <div className="modal-head">
          <div className="modal-title">
            <Icon name="settings" size={20} />
            <h2>Settings</h2>
          </div>
          <button className="icon-btn" onClick={() => store.openPanel(null)} title="Close">
            <Icon name="close" size={16} />
          </button>
        </div>
        <div className="tabs">
          <button className={tab === 'graphics' ? 'active' : ''} onClick={() => setTab('graphics')}>
            Graphics
          </button>
          <button className={tab === 'ai' ? 'active' : ''} onClick={() => setTab('ai')}>
            Local AI
          </button>
          <button className={tab === 'world' ? 'active' : ''} onClick={() => setTab('world')}>
            World & saves
          </button>
          <button className={tab === 'about' ? 'active' : ''} onClick={() => setTab('about')}>
            About
          </button>
        </div>

        <div className="settings-body">
          {tab === 'graphics' && (
            <section className="settings-section">
              <h3>Presentation</h3>
              <p className="muted small">
                Same-machine defaults favour a calm 30 fps so local inference and rendering can share
                the machine. Changes apply immediately and are stored in this browser.
              </p>
              <div className="form-grid">
                <label>
                  Quality preset
                  <select
                    value={ui.graphics.quality}
                    onChange={(event) =>
                      updateGraphics({ quality: event.target.value as GraphicsConfig['quality'] })
                    }
                  >
                    <option value="low">Low</option>
                    <option value="medium">Medium</option>
                    <option value="high">High</option>
                  </select>
                </label>
                <label>
                  FPS cap
                  <select
                    value={ui.graphics.fpsCap}
                    onChange={(event) => updateGraphics({ fpsCap: Number(event.target.value) })}
                  >
                    {[15, 30, 45, 60].map((value) => (
                      <option key={value} value={value}>{value} fps</option>
                    ))}
                  </select>
                </label>
                <label>
                  Shadows
                  <select
                    value={ui.graphics.shadowQuality}
                    onChange={(event) =>
                      updateGraphics({
                        shadowQuality: event.target.value as GraphicsConfig['shadowQuality']
                      })
                    }
                  >
                    <option value="off">Off</option>
                    <option value="low">Low</option>
                    <option value="medium">Medium</option>
                    <option value="high">High</option>
                  </select>
                </label>
                <label>
                  Resolution scale
                  <input
                    type="range"
                    min={0.5}
                    max={1.25}
                    step={0.05}
                    value={ui.graphics.resolutionScale}
                    onChange={(event) =>
                      updateGraphics({ resolutionScale: Number(event.target.value) })
                    }
                  />
                  <span className="muted small">{Math.round(ui.graphics.resolutionScale * 100)}%</span>
                </label>
                <label>
                  Vegetation density
                  <input
                    type="range"
                    min={0.3}
                    max={1.4}
                    step={0.1}
                    value={ui.graphics.vegetationDensity}
                    onChange={(event) =>
                      updateGraphics({ vegetationDensity: Number(event.target.value) })
                    }
                  />
                  <span className="muted small">{Math.round(ui.graphics.vegetationDensity * 100)}%</span>
                </label>
              </div>
              <div className="note">
                <Icon name="warning" size={14} /> The reported FPS is browser renderer FPS, not GPU
                temperature or a hardware power cap. The simulation is never throttled by graphics
                settings.
              </div>
            </section>
          )}

          {tab === 'ai' && (
            <section className="settings-section">
              <h3>Local reasoning (Ollama)</h3>
              {ui.mode === 'solo' && (
                <div className="note warn">
                  <Icon name="warning" size={14} /> This browser-only world has no inference access.
                  Start the local server (<code>npm run dev</code>) and open the game from it to use
                  Ollama. The game remains fully playable offline.
                </div>
              )}
              {ui.mode === 'server' && (
                <>
                  {configError && <div className="note warn">{configError}</div>}
                  {config && (
                    <>
                      <div className="form-grid">
                        <label className="checkbox-row">
                          <input
                            type="checkbox"
                            checked={config.ai.enabled}
                            onChange={(event) => updateAi({ enabled: event.target.checked })}
                          />
                          Enable local AI
                        </label>
                        <label>
                          Provider
                          <select
                            value={config.ai.provider}
                            onChange={(event) => {
                              const provider = event.target.value as RuntimeConfig['ai']['provider'];
                              updateAi({ provider });
                              if (provider === 'llamacpp' && endpointPort === '11434') {
                                updateEndpoint(endpointProtocol, endpointHost, '1234');
                              } else if (provider === 'ollama' && endpointPort === '1234') {
                                updateEndpoint(endpointProtocol, endpointHost, '11434');
                              }
                            }}
                          >
                            <option value="ollama">Ollama</option>
                            <option value="llamacpp">llama.cpp / OpenAI-compatible</option>
                            <option value="mock">Mock (testing)</option>
                            <option value="disabled">Disabled</option>
                          </select>
                        </label>
                        <label>
                          Protocol
                          <select
                            value={endpointProtocol}
                            onChange={(event) =>
                              updateEndpoint(
                                event.target.value as 'http' | 'https',
                                endpointHost,
                                endpointPort
                              )
                            }
                          >
                            <option value="http">http</option>
                            <option value="https">https</option>
                          </select>
                        </label>
                        <label>
                          Server host
                          <input
                            value={endpointHost}
                            placeholder="127.0.0.1 or 192.168.1.50"
                            onChange={(event) =>
                              updateEndpoint(endpointProtocol, event.target.value, endpointPort)
                            }
                          />
                        </label>
                        <label>
                          Port
                          <input
                            type="number"
                            min={1}
                            max={65535}
                            value={endpointPort}
                            onChange={(event) =>
                              updateEndpoint(endpointProtocol, endpointHost, event.target.value)
                            }
                          />
                        </label>
                        <label className="endpoint-preview">
                          Endpoint
                          <code>{config.ai.endpoint || '—'}</code>
                        </label>
                        <label>
                          Model
                          <input
                            value={config.ai.model}
                            list="available-models"
                            placeholder={DEFAULT_MODEL}
                            onChange={(event) => updateAi({ model: event.target.value })}
                          />
                          <datalist id="available-models">
                            {models.map((model) => (
                              <option key={model} value={model} />
                            ))}
                          </datalist>
                          <span className="model-actions">
                            <button
                              className="btn tiny ghost"
                              onClick={() => void fetchModels()}
                              disabled={modelsLoading}
                            >
                              {modelsLoading ? 'Reading server…' : 'Fetch models'}
                            </button>
                            <button
                              className="btn tiny ghost"
                              onClick={() => updateAi({ model: DEFAULT_MODEL })}
                            >
                              Use qwen3.8 default
                            </button>
                          </span>
                          {models.length > 0 && (
                            <span className="muted small">
                              Found {models.length} model{models.length === 1 ? '' : 's'} on this
                              server. The list is also in the model field’s suggestions.
                            </span>
                          )}
                        </label>
                        <label>
                          Profile
                          <select
                            value={config.ai.profile}
                            onChange={(event) => updateAi({ profile: event.target.value })}
                          >
                            {Object.keys(config.ai.profiles).map((profile) => (
                              <option key={profile} value={profile}>{profile}</option>
                            ))}
                          </select>
                        </label>
                      </div>
                      <div className="feature-row">
                        {(
                          [
                            ['strategicIntent', 'Strategic intentions'],
                            ['playerDialogue', 'Villager dialogue'],
                            ['naturalLanguageGodCommands', 'God console'],
                            ['narrativeReports', 'Reports']
                          ] as const
                        ).map(([key, label]) => (
                          <label className="checkbox-row" key={key}>
                            <input
                              type="checkbox"
                              checked={config.ai.features[key]}
                              onChange={(event) =>
                                updateAi({
                                  features: { ...config.ai.features, [key]: event.target.checked }
                                })
                              }
                            />
                            {label}
                          </label>
                        ))}
                      </div>
                      <div className="button-row">
                        <button className="btn" onClick={() => void testConnection()} disabled={testing}>
                          {testing ? 'Testing…' : 'Test connection'}
                        </button>
                        <button className="btn ghost" onClick={() => void fetchModels()} disabled={modelsLoading}>
                          {modelsLoading ? 'Reading server…' : 'Fetch models'}
                        </button>
                        <button
                          className="btn ghost"
                          onClick={() => setPullArmed((armed) => !armed)}
                          disabled={config.ai.provider !== 'ollama' || pulling}
                          title={
                            config.ai.provider === 'ollama'
                              ? 'Download the selected model into the Ollama server after confirmation.'
                              : 'Automatic pull is only available for Ollama.'
                          }
                        >
                          {pulling ? 'Downloading…' : pullArmed ? 'Cancel install' : 'Install model'}
                        </button>
                        <button className="btn gold" onClick={() => void store.saveServerConfig(config)}>
                          Apply AI settings
                        </button>
                        <button className="btn ghost" onClick={() => void store.setAiPaused(!ui.ai.paused)}>
                          {ui.ai.paused ? 'Resume AI' : 'Pause AI'}
                        </button>
                      </div>
                      {pullArmed && (
                        <div className="confirm-inline">
                          <span>
                            Download <code>{config.ai.model}</code> to{' '}
                            <code>{config.ai.endpoint}</code>? This can be many gigabytes and may take
                            a while. Nothing is downloaded until you confirm.
                          </span>
                          <button className="btn danger" onClick={() => void pullModel()} disabled={pulling}>
                            {pulling ? 'Downloading…' : 'Download now'}
                          </button>
                          <button className="btn ghost" onClick={() => setPullArmed(false)} disabled={pulling}>
                            Cancel
                          </button>
                        </div>
                      )}
                      {pulling && (
                        <div className="note warn">
                          <Icon name="spark" size={14} /> Downloading the model. Keep this tab open;
                          Ollama reports progress when it finishes.
                        </div>
                      )}
                      {testResult && (
                        <div className={`note ${testResult.ok ? 'good' : 'warn'}`}>
                          {testResult.ok ? <Icon name="check" size={14} /> : <Icon name="warning" size={14} />}{' '}
                          {testResult.message}
                          {testResult.latencyMs !== null && ` (${testResult.latencyMs} ms)`}
                          {testResult.models.length > 0 && (
                            <div className="muted small">Installed: {testResult.models.join(', ')}</div>
                          )}
                        </div>
                      )}
                    </>
                  )}
                  <div className="status-grid">
                    <div><span>Status</span><strong>{ui.ai.healthy ? 'healthy' : ui.ai.enabled ? 'unreachable' : 'off'}</strong></div>
                    <div><span>Queue</span><strong>{ui.ai.queueDepth}</strong></div>
                    <div><span>Starts / hour</span><strong>{ui.ai.startsLastHour}/{ui.ai.maxStartsPerHour}</strong></div>
                    <div><span>Tokens / hour</span><strong>{ui.ai.tokensLastHour}/{ui.ai.maxTokensPerHour}</strong></div>
                    <div><span>Duty</span><strong>{Math.round(ui.ai.dutyFraction * 100)}% / {Math.round(ui.ai.targetDutyFraction * 100)}%</strong></div>
                    <div><span>Last latency</span><strong>{ui.ai.lastLatencyMs ?? '—'} ms</strong></div>
                    <div><span>Next start</span><strong>{Math.round(ui.ai.nextEligibleInMs / 1000)}s</strong></div>
                    <div><span>Model</span><strong>{ui.ai.model || '—'}</strong></div>
                  </div>
                  <div className="note">
                    One scheduler serves every request. Caps cover player dialogue, god console,
                    private thoughts, the valley oracle, chronicles and strategy. There is no cloud
                    fallback. A timeout quarantines the endpoint instead of retrying in a loop.
                    <br />
                    <strong>Disclosure:</strong> when enabled, the local model may shape private
                    thoughts, oracle suggestions, chronicles and villager dialogue. It never changes
                    world state; every proposal is validated, previewed and confirmed by you. When it
                    is disabled, deterministic fallbacks are used.
                  </div>
                </>
              )}
            </section>
          )}

          {tab === 'world' && (
            <section className="settings-section">
              <h3>New world</h3>
              <div className="form-grid">
                <label>
                  Seed
                  <input
                    type="number"
                    min={0}
                    max={4294967295}
                    value={seed}
                    onChange={(event) => setSeed(Number(event.target.value))}
                  />
                </label>
                <label>
                  Preset
                  <select value={preset} onChange={(event) => setPreset(event.target.value as PresetId)}>
                    {DIFFICULTY_PRESETS.map((id) => (
                      <option key={id} value={id}>{PRESET_LABELS[id]}</option>
                    ))}
                  </select>
                </label>
              </div>
              {confirmNew ? (
                <div className="confirm-inline">
                  <span>This replaces the current world. Unsaved progress is lost.</span>
                  <button
                    className="btn danger"
                    onClick={() => {
                      void store.newWorld(seed, preset);
                      setConfirmNew(false);
                    }}
                  >
                    Start new world
                  </button>
                  <button className="btn ghost" onClick={() => setConfirmNew(false)}>Cancel</button>
                </div>
              ) : (
                <button className="btn" onClick={() => setConfirmNew(true)}>Create new world</button>
              )}

              <h3>Saves</h3>
              <div className="save-row">
                <input
                  value={saveName}
                  maxLength={49}
                  onChange={(event) => setSaveName(event.target.value)}
                  placeholder="Save name"
                />
                <button
                  className="btn gold"
                  disabled={!saveName.trim() || ui.saving}
                  onClick={() => {
                    void store.save(saveName.trim()).then(() => {
                      void store.listSaves().then(setSaves);
                    });
                  }}
                >
                  {ui.saving ? 'Saving…' : 'Save now'}
                </button>
              </div>
              <div className="save-list">
                {loadingSaves && <p className="muted">Reading saves…</p>}
                {!loadingSaves && saves.length === 0 && <p className="muted">No saves yet.</p>}
                {saves.map((save) => (
                  <div className="save-item" key={save.name}>
                    <div>
                      <strong>{save.name}</strong>
                      <span className="muted small">
                        Day {save.day} · {save.population} people · {shortDate(save.savedAt)}
                      </span>
                    </div>
                    <div className="save-actions">
                      <button
                        className="btn tiny"
                        onClick={() => {
                          void store.loadSave(save.name);
                        }}
                      >
                        Load
                      </button>
                      <button
                        className="icon-btn"
                        title="Delete"
                        onClick={() => {
                          void store.deleteSave(save.name).then(() => {
                            void store.listSaves().then(setSaves);
                          });
                        }}
                      >
                        <Icon name="trash" size={14} />
                      </button>
                    </div>
                  </div>
                ))}
              </div>
              {ui.mode === 'server' && (
                <>
                  <h3>Replay</h3>
                  <p className="muted small">
                    The server records accepted commands. Reproduce this world with the headless CLI
                    (<code>npm run sim -- --replay file.json</code>) and compare the state hash.
                  </p>
                  <a className="btn ghost" href="/api/replay" download="genesis-replay.json">
                    Download replay
                  </a>
                </>
              )}
              <p className="muted small">
                Saves are validated against the schema before loading. Path-like names are rejected.
              </p>
            </section>
          )}

          {tab === 'about' && (
            <section className="settings-section about">
              <h2>GENESIS {APP_VERSION}</h2>
              <p className="muted">
                A living 3D civilization sandbox. The simulation is deterministic and authoritative;
                rendering has no authority over game state.
              </p>
              <dl>
                <dt>Mode</dt>
                <dd>{ui.mode === 'server' ? 'Local server (authoritative)' : 'In-browser engine (offline)'}</dd>
                <dt>License</dt>
                <dd>MIT. All art is procedural; see assets/LICENSES.md.</dd>
                <dt>Repository</dt>
                <dd>
                  <a href="https://github.com/W3ltraumaff3/genesis" target="_blank" rel="noreferrer">
                    github.com/W3ltraumaff3/genesis
                  </a>
                </dd>
                <dt>AI disclosure</dt>
                <dd>
                  Optional local reasoning can shape in-world thoughts, whispers and chronicles.
                  It never mutates state without a validated, player-confirmed command. When off,
                  deterministic text is used. See SECURITY.md and docs/05_LOCAL_AI.md.
                </dd>
                <dt>Security</dt>
                <dd>
                  Loopback by default, token-protected remote access, no secrets in saves, LLM output
                  validated as untrusted data. See SECURITY.md.
                </dd>
                <dt>Controls</dt>
                <dd>Left click select/act · right drag pan · wheel zoom · WASD pan · Space pause · 1–4 speed · Q observe · E hand</dd>
              </dl>
              <div className="note">
                This is a vertical slice, not every feature in the design brief. Advanced politics,
                rumors, births and seasons remain on the backlog; the core loop is playable offline.
              </div>
            </section>
          )}
        </div>
      </div>
    </div>
  );
}
