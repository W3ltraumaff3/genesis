import type {
  AiStatus,
  Command,
  CommandPreview,
  CommandResult,
  GraphicsConfig,
  Position,
  WorldState
} from '@genesis/contracts';

export type GameMode = 'solo' | 'server';

export interface SaveMetaView {
  name: string;
  savedAt: string | null;
  label: string | null;
  day: number;
  population: number;
}

export interface NlProposal {
  command: Command;
  explanation: string;
  confidence: number;
}

export interface NlResult {
  ok: boolean;
  source: 'ai' | 'offline';
  message: string;
  proposals: NlProposal[];
  issues: Array<{ commandId: string; index: number; code: string; message: string }>;
  preview: CommandPreview | null;
  token: string | null;
}

export interface DialogueResult {
  reply: string;
  source: 'ai' | 'offline';
}

export interface OracleSuggestion {
  title: string;
  rationale: string;
  suggestedPrompt: string;
  risk: 'low' | 'medium' | 'high';
}

export interface OracleResult {
  ok: boolean;
  source: 'ai' | 'offline';
  suggestions: OracleSuggestion[];
  message: string;
  focus: string;
}

export interface InnerVoiceResult {
  text: string;
  tone: string;
  source: 'ai' | 'offline';
}

export interface ChronicleResult {
  ok: boolean;
  source: 'ai' | 'offline';
  text: string;
  evidenceIds: number[];
  message: string;
}

export interface GameAdapter {
  readonly mode: GameMode;
  getState(): WorldState;
  getAi(): AiStatus;
  getSpeed(): number;
  isPaused(): boolean;
  isConnected?(): boolean;
  setSpeed(speed: number): void | Promise<void>;
  apply(commands: Command[]): Promise<CommandResult>;
  refresh(): Promise<void>;
  save(name: string, label?: string): Promise<void>;
  listSaves(): Promise<SaveMetaView[]>;
  load(name: string): Promise<void>;
  deleteSave(name: string): Promise<void>;
  newWorld(seed?: number, preset?: string): Promise<void>;
  nl(text: string): Promise<NlResult>;
  confirmNl(token: string): Promise<CommandResult>;
  dialogue(characterId: string, question: string): Promise<DialogueResult>;
  oracle(focus: string): Promise<OracleResult>;
  chronicle(): Promise<ChronicleResult>;
  innerVoice(characterId: string): Promise<InnerVoiceResult>;
  setAiPaused?(paused: boolean): Promise<void>;
  getConfig?(): Promise<unknown>;
  saveConfig?(config: unknown): Promise<void>;
  onUpdate(listener: () => void): () => void;
  dispose(): void;
}

export interface HoverInfo {
  pos: Position;
  characterId: string | null;
  structureId: string | null;
  tileKind: string;
  passable: boolean;
  screenX: number;
  screenY: number;
}

export interface WorldHistoryPoint {
  day: number;
  population: number;
  food: number;
  money: number;
  happiness: number;
}

export interface Toast {
  id: number;
  message: string;
  kind: 'info' | 'success' | 'warn' | 'error';
}

export interface PendingConfirm {
  title: string;
  body: string;
  commands: Command[];
}

export interface UiState {
  mode: 'connecting' | GameMode;
  connected: boolean;
  statusText: string;
  state: WorldState;
  ai: AiStatus;
  paused: boolean;
  speed: number;
  revision: number;
  selectedCharacterId: string | null;
  selectedStructureId: string | null;
  followSelected: boolean;
  tool: string;
  hover: HoverInfo | null;
  toasts: Toast[];
  pendingConfirm: PendingConfirm | null;
  confirmBusy: boolean;
  showHelp: boolean;
  showSettings: boolean;
  showConsole: boolean;
  showHistory: boolean;
  showOracle: boolean;
  showWorld: boolean;
  graphics: GraphicsConfig;
  history: WorldHistoryPoint[];
  fps: number;
  saving: boolean;
  nlLoading: boolean;
  nlResult: NlResult | null;
  dialogue: { characterId: string; reply: string; source: string; pending: boolean } | null;
  oracle: OracleResult | null;
  oraclePending: boolean;
  chronicle: ChronicleResult | null;
  chroniclePending: boolean;
  consoleDraft: string;
  innerThought: { characterId: string; text: string; tone: string; source: string; pending: boolean } | null;
  lastError: string | null;
}
