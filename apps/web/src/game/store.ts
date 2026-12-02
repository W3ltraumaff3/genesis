import type {
  AiStatus,
  Command,
  CommandResult,
  GraphicsConfig,
  Position
} from '@genesis/contracts';
import { computeMetrics } from '@genesis/simulation';
import type {
  DialogueResult,
  GameAdapter,
  HoverInfo,
  SaveMetaView,
  Toast,
  UiState,
  WorldHistoryPoint
} from './types.js';
import { TOOLS } from './tools.js';
import { SoloAdapter } from './solo.js';
import { ServerAdapter } from './server.js';
import { previewCommands } from '@genesis/simulation';

const GRAPHICS_KEY = 'genesis.graphics';
const HELP_KEY = 'genesis.helpSeen';

export interface SceneHandle {
  setQuality(graphics: GraphicsConfig): void;
  focus(pos: Position): void;
  cancelHand(): void;
}

function loadGraphics(): GraphicsConfig {
  const fallback: GraphicsConfig = {
    quality: 'medium',
    fpsCap: 30,
    shadowQuality: 'medium',
    resolutionScale: 1,
    vegetationDensity: 1
  };
  try {
    const raw = window.localStorage.getItem(GRAPHICS_KEY);
    if (!raw) return fallback;
    const parsed = JSON.parse(raw) as Partial<GraphicsConfig>;
    return {
      quality: parsed.quality === 'low' || parsed.quality === 'high' ? parsed.quality : 'medium',
      fpsCap: typeof parsed.fpsCap === 'number' ? parsed.fpsCap : fallback.fpsCap,
      shadowQuality:
        parsed.shadowQuality === 'off' || parsed.shadowQuality === 'low' || parsed.shadowQuality === 'high'
          ? parsed.shadowQuality
          : 'medium',
      resolutionScale: typeof parsed.resolutionScale === 'number' ? parsed.resolutionScale : 1,
      vegetationDensity:
        typeof parsed.vegetationDensity === 'number' ? parsed.vegetationDensity : 1
    };
  } catch {
    return fallback;
  }
}

export async function createGameStore(): Promise<GameStore> {
  const params = new URLSearchParams(window.location.search);
  const forced = params.get('mode');
  let adapter: GameAdapter;
  if (forced === 'solo') {
    adapter = new SoloAdapter();
  } else {
    let serverAvailable = false;
    try {
      const response = await fetch('/api/health', { signal: AbortSignal.timeout(2500) });
      serverAvailable = response.ok;
    } catch {
      serverAvailable = false;
    }
    if (serverAvailable) {
      try {
        adapter = await ServerAdapter.create();
      } catch (error) {
        throw new Error(
          `A server is running but the game could not authenticate. Open the server URL with ?token=… (${error instanceof Error ? error.message : 'unauthorized'}).`
        );
      }
    } else {
      adapter = new SoloAdapter();
    }
  }
  return new GameStore(adapter);
}

function historyPoint(state: import('@genesis/contracts').WorldState): WorldHistoryPoint {
  const metrics = computeMetrics(state);
  return {
    day: metrics.day + 1,
    population: metrics.population,
    food: metrics.goods.food,
    money: metrics.totalMoney,
    happiness: metrics.averageHappiness
  };
}

export class GameStore {
  private ui: UiState;
  private readonly adapter: GameAdapter;
  private readonly listeners = new Set<() => void>();
  private scene: SceneHandle | null = null;
  private toastSeq = 0;
  private lastHoverAt = 0;
  private lastSpeed = 1;
  private unsubscribe: () => void;

  constructor(adapter: GameAdapter) {
    this.adapter = adapter;
    const state = adapter.getState();
    const helpSeen = (() => {
      try {
        return window.localStorage.getItem(HELP_KEY) === '1';
      } catch {
        return true;
      }
    })();
    this.ui = {
      mode: adapter.mode,
      connected: adapter.isConnected ? adapter.isConnected() : true,
      statusText: adapter.mode === 'server' ? 'Live server' : 'Offline world',
      state,
      ai: adapter.getAi(),
      paused: adapter.isPaused(),
      speed: adapter.getSpeed(),
      revision: state.revision,
      selectedCharacterId: null,
      selectedStructureId: null,
      followSelected: false,
      tool: 'inspect',
      hover: null,
      toasts: [],
      pendingConfirm: null,
      confirmBusy: false,
      showHelp: !helpSeen,
      showSettings: false,
      showConsole: false,
      showHistory: false,
      showOracle: false,
      showWorld: false,
      graphics: loadGraphics(),
      history: [historyPoint(state)],
      fps: 0,
      saving: false,
      nlLoading: false,
      nlResult: null,
      dialogue: null,
      oracle: null,
      oraclePending: false,
      chronicle: null,
      chroniclePending: false,
      consoleDraft: '',
      innerThought: null,
      lastError: null
    };
    if (adapter.getSpeed() > 0) this.lastSpeed = adapter.getSpeed();
    this.unsubscribe = adapter.onUpdate(() => this.syncFromAdapter());
  }

  subscribe = (listener: () => void): (() => void) => {
    this.listeners.add(listener);
    return () => this.listeners.delete(listener);
  };

  getSnapshot = (): UiState => this.ui;

  private notify(): void {
    for (const listener of this.listeners) listener();
  }

  private set(partial: Partial<UiState>): void {
    this.ui = { ...this.ui, ...partial };
    this.notify();
  }

  private syncFromAdapter(): void {
    const state = this.adapter.getState();
    const day = Math.floor(state.tick / 1440) + 1;
    let history = this.ui.history;
    if (history.length === 0 || history[history.length - 1].day < day) {
      history = [...history, historyPoint(state)].slice(-90);
    }
    const connected = this.adapter.isConnected ? this.adapter.isConnected() : true;
    this.set({
      state,
      ai: this.adapter.getAi(),
      speed: this.adapter.getSpeed(),
      paused: this.adapter.isPaused(),
      revision: state.revision,
      history,
      connected,
      statusText:
        this.adapter.mode === 'server'
          ? connected
            ? 'Live server'
            : 'Reconnecting…'
          : 'Offline world'
    });
  }

  registerScene(scene: SceneHandle): void {
    this.scene = scene;
    scene.setQuality(this.ui.graphics);
  }

  getAdapterMode(): 'solo' | 'server' {
    return this.adapter.mode;
  }

  toast(message: string, kind: Toast['kind'] = 'info'): void {
    const id = ++this.toastSeq;
    this.set({ toasts: [...this.ui.toasts.slice(-4), { id, message, kind }] });
    window.setTimeout(() => {
      this.set({ toasts: this.ui.toasts.filter((toast) => toast.id !== id) });
    }, 4200);
  }

  dismissToast(id: number): void {
    this.set({ toasts: this.ui.toasts.filter((toast) => toast.id !== id) });
  }

  setTool(tool: string): void {
    if (!TOOLS[tool as keyof typeof TOOLS]) return;
    this.set({ tool });
    if (tool !== 'hand') this.scene?.cancelHand();
  }

  selectCharacter(id: string | null, follow = false): void {
    this.set({
      selectedCharacterId: id,
      selectedStructureId: null,
      followSelected: follow,
      showWorld: false
    });
  }

  selectStructure(id: string | null): void {
    this.set({ selectedStructureId: id, selectedCharacterId: null, followSelected: false });
  }

  setFollow(follow: boolean): void {
    this.set({ followSelected: follow });
  }

  setHover(hover: HoverInfo | null): void {
    const now = performance.now();
    if (now - this.lastHoverAt < 60 && hover !== null) return;
    this.lastHoverAt = now;
    this.set({ hover });
  }

  setFps(fps: number): void {
    if (Math.abs(fps - this.ui.fps) < 2) return;
    this.set({ fps: Math.round(fps) });
  }

  focus(pos: Position): void {
    this.scene?.focus(pos);
  }

  setSpeed(speed: number): void {
    if (![0, 1, 2, 5, 20].includes(speed)) return;
    if (speed > 0) this.lastSpeed = speed;
    this.set({ speed, paused: speed === 0 });
    void this.adapter.setSpeed(speed);
  }

  togglePause(): void {
    if (this.ui.speed === 0) this.setSpeed(this.lastSpeed || 1);
    else this.setSpeed(0);
  }

  private async applyNow(commands: Command[]): Promise<CommandResult> {
    const result = await this.adapter.apply(commands);
    if (!result.ok) {
      this.toast(result.issues[0]?.message ?? 'The world refused that action.', 'error');
      return result;
    }
    const interesting = result.events?.find((event) => event.importance >= 3);
    if (interesting) this.toast(interesting.message, 'success');
    return result;
  }

  async execute(
    commands: Command[],
    confirm?: { title: string; body: string }
  ): Promise<boolean> {
    if (commands.length === 0) return false;
    const preview = previewCommands(this.ui.state, commands);
    if (!preview.ok) {
      this.toast(preview.issues[0]?.message ?? 'That is not possible here.', 'error');
      return false;
    }
    if (confirm) {
      this.set({
        pendingConfirm: {
          title: confirm.title,
          body: `${confirm.body}\n\n${preview.summary}`,
          commands
        }
      });
      return false;
    }
    const result = await this.applyNow(commands);
    return result.ok;
  }

  async confirmPending(): Promise<void> {
    const pending = this.ui.pendingConfirm;
    if (!pending) return;
    this.set({ confirmBusy: true });
    const preview = previewCommands(this.ui.state, pending.commands);
    if (!preview.ok) {
      this.toast(preview.issues[0]?.message ?? 'The world changed.', 'warn');
      this.set({ pendingConfirm: null, confirmBusy: false });
      return;
    }
    await this.applyNow(pending.commands);
    this.set({ pendingConfirm: null, confirmBusy: false });
  }

  cancelPending(): void {
    this.set({ pendingConfirm: null, confirmBusy: false });
  }

  async save(name: string): Promise<void> {
    this.set({ saving: true });
    try {
      await this.adapter.save(name, name);
      this.toast(`Saved “${name}”.`, 'success');
    } catch (error) {
      this.toast(error instanceof Error ? error.message : 'Could not save.', 'error');
    } finally {
      this.set({ saving: false });
    }
  }

  async listSaves(): Promise<SaveMetaView[]> {
    try {
      return await this.adapter.listSaves();
    } catch {
      return [];
    }
  }

  async loadSave(name: string): Promise<void> {
    try {
      await this.adapter.load(name);
      this.set({ selectedCharacterId: null, selectedStructureId: null, history: [] });
      this.syncFromAdapter();
      this.toast(`Loaded “${name}”.`, 'success');
    } catch (error) {
      this.toast(error instanceof Error ? error.message : 'Could not load.', 'error');
    }
  }

  async deleteSave(name: string): Promise<void> {
    try {
      await this.adapter.deleteSave(name);
    } catch (error) {
      this.toast(error instanceof Error ? error.message : 'Could not delete.', 'error');
    }
  }

  async newWorld(seed: number, preset: string): Promise<void> {
    try {
      await this.adapter.newWorld(seed, preset);
      this.set({
        selectedCharacterId: null,
        selectedStructureId: null,
        history: [],
        showSettings: false
      });
      this.syncFromAdapter();
      this.toast('A new world awakens.', 'success');
    } catch (error) {
      this.toast(error instanceof Error ? error.message : 'Could not create a world.', 'error');
    }
  }

  async nl(text: string): Promise<void> {
    this.set({ nlLoading: true, nlResult: null });
    try {
      const result = await this.adapter.nl(text);
      this.set({ nlResult: result, nlLoading: false });
      if (!result.ok && result.issues.length === 0) this.toast(result.message, 'warn');
    } catch (error) {
      this.set({ nlLoading: false });
      this.toast(error instanceof Error ? error.message : 'The console is unavailable.', 'error');
    }
  }

  async confirmNl(token: string): Promise<void> {
    try {
      const result = await this.adapter.confirmNl(token);
      if (result.ok) {
        this.toast('The divine will is done.', 'success');
        this.set({ nlResult: null, showConsole: false });
      } else {
        this.toast(result.issues[0]?.message ?? 'Could not confirm.', 'error');
      }
    } catch (error) {
      this.toast(error instanceof Error ? error.message : 'Could not confirm.', 'error');
    }
  }

  async innerVoice(characterId: string): Promise<void> {
    this.set({ innerThought: { characterId, text: '', tone: '', source: 'offline', pending: true } });
    try {
      const result = await this.adapter.innerVoice(characterId);
      this.set({
        innerThought: {
          characterId,
          text: result.text,
          tone: result.tone,
          source: result.source,
          pending: false
        }
      });
    } catch (error) {
      this.set({ innerThought: null });
      this.toast(error instanceof Error ? error.message : 'The thought slips away.', 'error');
    }
  }

  async askOracle(focus = 'general'): Promise<void> {
    this.set({ showOracle: true, oraclePending: true, oracle: null });
    try {
      const result = await this.adapter.oracle(focus);
      this.set({ oracle: result, oraclePending: false });
    } catch (error) {
      this.set({ oraclePending: false });
      this.toast(error instanceof Error ? error.message : 'The oracle is silent.', 'error');
    }
  }

  closeOracle(): void {
    this.set({ showOracle: false });
  }

  async generateChronicle(): Promise<void> {
    this.set({ chroniclePending: true });
    try {
      const result = await this.adapter.chronicle();
      this.set({ chronicle: result, chroniclePending: false });
    } catch (error) {
      this.set({ chroniclePending: false });
      this.toast(error instanceof Error ? error.message : 'The chronicle is silent.', 'error');
    }
  }

  openConsoleWith(text: string): void {
    this.set({ consoleDraft: text, showOracle: false, showConsole: true });
  }

  consumeConsoleDraft(): void {
    this.set({ consoleDraft: '' });
  }

  async talk(characterId: string, question: string): Promise<void> {
    this.set({
      dialogue: { characterId, reply: '', source: 'offline', pending: true }
    });
    try {
      const result: DialogueResult = await this.adapter.dialogue(characterId, question);
      this.set({
        dialogue: {
          characterId,
          reply: result.reply,
          source: result.source,
          pending: false
        }
      });
    } catch {
      this.set({
        dialogue: {
          characterId,
          reply: 'The voice of the divine fades before it can answer.',
          source: 'offline',
          pending: false
        }
      });
    }
  }

  clearDialogue(): void {
    this.set({ dialogue: null });
  }

  async setAiPaused(paused: boolean): Promise<void> {
    try {
      await this.adapter.setAiPaused?.(paused);
      this.toast(paused ? 'AI paused.' : 'AI resumed.', 'info');
    } catch (error) {
      this.toast(error instanceof Error ? error.message : 'Could not change AI state.', 'error');
    }
  }

  async getServerConfig(): Promise<unknown | null> {
    try {
      return (await this.adapter.getConfig?.()) ?? null;
    } catch {
      return null;
    }
  }

  async saveServerConfig(config: unknown): Promise<void> {
    try {
      await this.adapter.saveConfig?.(config);
      this.toast('AI settings applied.', 'success');
    } catch (error) {
      this.toast(error instanceof Error ? error.message : 'Could not apply settings.', 'error');
    }
  }

  updateGraphics(graphics: GraphicsConfig): void {
    this.set({ graphics });
    this.scene?.setQuality(graphics);
    try {
      window.localStorage.setItem(GRAPHICS_KEY, JSON.stringify(graphics));
    } catch {
      // Storage may be unavailable in private mode.
    }
  }

  openPanel(panel: 'settings' | 'console' | 'history' | 'world' | null): void {
    this.set({
      showSettings: panel === 'settings',
      showConsole: panel === 'console',
      showHistory: panel === 'history',
      showOracle: false,
      showWorld: panel === 'world'
    });
  }

  closeHelp(): void {
    this.set({ showHelp: false });
    try {
      window.localStorage.setItem(HELP_KEY, '1');
    } catch {
      // ignore
    }
  }

  showHelp(): void {
    this.set({ showHelp: true });
  }

  dismissNl(): void {
    this.set({ nlResult: null });
  }

  getAiStatus(): AiStatus {
    return this.ui.ai;
  }

  dispose(): void {
    this.unsubscribe();
    this.adapter.dispose();
  }
}
