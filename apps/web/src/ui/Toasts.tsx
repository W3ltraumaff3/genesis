import type { GameStore } from '../game/store.js';
import type { UiState } from '../game/types.js';
import { Icon } from './icons.js';

export function Toasts({ store, ui }: { store: GameStore; ui: UiState }) {
  if (ui.toasts.length === 0) return null;
  return (
    <div className="toasts" aria-live="polite">
      {ui.toasts.map((toast) => (
        <button
          key={toast.id}
          className={`toast ${toast.kind}`}
          onClick={() => store.dismissToast(toast.id)}
          title="Dismiss"
        >
          <Icon
            name={
              toast.kind === 'error'
                ? 'warning'
                : toast.kind === 'success'
                  ? 'spark'
                  : toast.kind === 'warn'
                    ? 'warning'
                    : 'message'
            }
            size={16}
          />
          <span>{toast.message}</span>
        </button>
      ))}
    </div>
  );
}
