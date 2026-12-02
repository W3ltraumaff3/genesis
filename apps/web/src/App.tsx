import { useEffect, useRef, useState, useSyncExternalStore } from 'react';
import type { GameStore } from './game/store.js';
import { createGameStore } from './game/store.js';
import { SceneManager } from './scene/SceneManager.js';
import { TopBar } from './ui/TopBar.js';
import { Palette } from './ui/Palette.js';
import { Inspector } from './ui/Inspector.js';
import { EventFeed, HistoryModal, PrayerDock } from './ui/EventFeed.js';
import { SettingsModal } from './ui/SettingsModal.js';
import { GodConsole } from './ui/GodConsole.js';
import { OracleModal } from './ui/OracleModal.js';
import { ConfirmModal, HelpOverlay } from './ui/Modals.js';
import { Toasts } from './ui/Toasts.js';
import { HoverTooltip } from './ui/Tooltip.js';

function Splash({ error }: { error: string | null }) {
  return (
    <div className="splash">
      <div className="splash-crest">✦</div>
      <h1>GENESIS</h1>
      <p>{error ?? 'Waking the valley…'}</p>
      {error && (
        <button className="btn" onClick={() => window.location.reload()}>
          Try again
        </button>
      )}
    </div>
  );
}

export function App() {
  const [store, setStore] = useState<GameStore | null>(null);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    let disposed = false;
    let created: GameStore | null = null;
    createGameStore()
      .then((value) => {
        if (disposed) {
          value.dispose();
          return;
        }
        created = value;
        setStore(value);
      })
      .catch((reason) => {
        setError(reason instanceof Error ? reason.message : 'Could not start the world.');
      });
    return () => {
      disposed = true;
      created?.dispose();
    };
  }, []);

  if (!store) return <Splash error={error} />;
  return <GameUI store={store} />;
}

function GameUI({ store }: { store: GameStore }) {
  const ui = useSyncExternalStore(store.subscribe, store.getSnapshot, store.getSnapshot);
  const canvasRef = useRef<HTMLCanvasElement | null>(null);

  useEffect(() => {
    const canvas = canvasRef.current;
    if (!canvas) return;
    const scene = new SceneManager(canvas, store);
    (window as unknown as { __genesis: unknown }).__genesis = { store, scene };
    return () => scene.dispose();
  }, [store]);

  useEffect(() => {
    const handler = (event: KeyboardEvent): void => {
      if (event.key !== 'Escape') return;
      const snapshot = store.getSnapshot();
      if (snapshot.showHelp) {
        store.closeHelp();
        return;
      }
      if (snapshot.pendingConfirm) {
        store.cancelPending();
        return;
      }
      store.openPanel(null);
    };
    window.addEventListener('keydown', handler);
    return () => window.removeEventListener('keydown', handler);
  }, [store]);

  return (
    <div className="app">
      <canvas id="world" ref={canvasRef} aria-label="The living village" />
      <div className="vignette" aria-hidden="true" />
      {ui.state.weather.kind === 'rain' && <div className="rain-overlay" aria-hidden="true" />}
      {ui.state.weather.kind === 'drought' && <div className="drought-overlay" aria-hidden="true" />}
      <TopBar store={store} ui={ui} />
      <Palette store={store} ui={ui} />
      <Inspector store={store} ui={ui} />
      <EventFeed store={store} ui={ui} />
      <PrayerDock store={store} ui={ui} />
      <HoverTooltip ui={ui} />
      <Toasts store={store} ui={ui} />
      <HistoryModal store={store} ui={ui} />
      <SettingsModal store={store} ui={ui} />
      <GodConsole store={store} ui={ui} />
      <OracleModal store={store} ui={ui} />
      <ConfirmModal store={store} ui={ui} />
      <HelpOverlay store={store} ui={ui} />
    </div>
  );
}
