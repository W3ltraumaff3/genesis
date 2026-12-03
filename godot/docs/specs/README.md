# GENESIS (Godot) - specs and working agreement

Product plan: [`plans/CITY_BUILDER_PLAN.md`](../../../plans/CITY_BUILDER_PLAN.md) (sections 4-10). Decision: [ADR 0007](../../../docs/decisions/0007-godot-city-builder.md).
Specs in this folder are the source of truth for the Godot build: **change the spec first, then the code.**

## Spec index

| Spec | Covers |
|---|---|
| [simulation.md](simulation.md) | World generation, commands, construction, people, life cycle, social life, migration, saves |
| [economy.md](economy.md) | Coverage, coins, wages, traders, tools, alerts, trade between towns |
| [faith_and_goals.md](faith_and_goals.md) | Faith pools, god powers, petitions, tiers, goals, difficulty, scenarios, rival gods |
| [networking.md](networking.md) | Hosting, UPnP, LAN, handshake, sync, permissions, AI requests from clients |
| [ai.md](ai.md) | Host-only local AI, scheduler (player-first, fair share), prompts, fallbacks |
| [audio.md](audio.md) | Buses, music, ambience, SFX, footsteps, licensed packs |
| [ui.md](ui.md) | App shell, screens, theme, input conventions, HUD hooks |
| [tutorial.md](tutorial.md) | Guided tutorial chapters, goal cards, contextual tips, the F1 guide |
| [graphics.md](graphics.md) | Quality presets, frame cap and background frame rate, GPU budget for a local AI on the same GPU, frame-time budgets |
| [release.md](release.md) | Export presets, local public releases with licensed assets, CI artifacts |

## 1. Conventions

- **Godot 4.7.2, GDScript, static typing everywhere** (`var x: int`, typed arrays, return types). No `:=` on Variant results (a parse error takes the whole script down).
- **Simulation (`src/sim/`) is pure:** `RefCounted` classes, no nodes, no rendering, no `Time`/`OS` clock, no network, no file IO. Randomness only from a seeded `RandomNumberGenerator` owned by the world (one stream per system). Iterate dictionaries by sorted id when order affects results.
- **Every state change goes through a command** (`src/sim/commands.gd`), validated on the host and applied at a tick boundary. The same command path serves solo, host and clients.
- **Data-driven content:** buildings in `src/data/buildings.json`; balance values in `src/data/*.json`, not magic numbers in code.
- **Player-facing text in English**, wrapped in `tr()` so translations can follow.
- **Tests with every change:** headless tests in `tests/godot/test_*.gd` (extend `TestCase`, declare `const AREAS := [...]`). Run:

```text
"%USERPROFILE%\Downloads\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe" --headless --path godot --import
"%USERPROFILE%\Downloads\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe" --headless --path godot -s res://tests/godot/run_tests.gd
```

  The runner first checks that every script in `src/`, `tools/` and `tests/` compiles, then runs all tests. Engine or script errors during a test count as failures. A filter argument after `--` runs only matching test files.
- **Never render above 60 fps** — menu, game, tools, screenshots and benchmarks (`run/max_fps=60`, settings offer 30/60 only, `test_frame_cap.gd` guards it). The GPU is shared with local AI and image generation.
- **End-to-end playtest of the real game** (windowed, GPU lock taken by the tool, every instance in its own temporary user data dir): `python godot/tools/qa/run_qa.py journey|quick|settings|robust|mp|mp_rivals|mp_dedicated [key=value ...]` (see the docstrings in `tools/qa/`). It drives menus, HUD and the 3D ghost with real mouse and key events and fails on any engine error, warning, leak at exit or QA check.
- **No bash heredocs in committed scripts**; keep tooling in GDScript or Python.
- **Commits:** small and coherent, message in English, ending with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## 2. Streams and file ownership

Each stream works on its own branch/worktree and only edits the files it owns. Shared files change only through the coordinator.

| Stream | Owns | Depends on |
|---|---|---|
| **COORD** (coordinator) | `project.godot`, `src/main.*`, `src/sim/world.gd`/`town.gd`/`household.gd`/`person.gd`/`structure.gd` **contract fields**, `src/data/buildings.json` schema, this README, CI | - |
| **SIM** | `src/sim/**` (logic; may add fields to contract classes), `src/autoload/game.gd`, `src/autoload/save.gd`, `src/data/*.json` (except schema changes to buildings.json), `tests/godot/test_sim_*.gd`, `tools/balance_*` | contract |
| **VIEW** | `src/view/**`, `src/shaders/**`, `src/autoload/settings.gd` (graphics part), `tools/screenshot*.gd`, `tests/godot/test_view_*.gd`; may add `[input]` actions to `project.godot` | contract, assets |
| **NET** | `src/autoload/net.gd`, `src/autoload/session.gd`, `src/net/**`, `tools/net_smoke*`, `tests/godot/test_net_*.gd`, `docs/specs/networking.md` | contract |
| **AI** | `src/autoload/ai.gd`, `src/ai/**`, `tests/godot/test_ai_*.gd`, `docs/specs/ai.md` | - |
| **ASSETS** | `assets/**` (textures, portraits, icons, models, `assets/CREDITS.md`) | - |
| **UI** (later) | `src/ui/**`, `tests/godot/test_ui_*.gd` | SIM, VIEW |

## 3. The data contract

`src/sim/world.gd`, `town.gd`, `household.gd`, `person.gd`, `structure.gd` define the fields every stream relies on. Summary:

- **World:** `size` (192/384/512 tiles), `TILE_SIZE` 2 m, `tick` (1 tick = 1 game minute, 1440 per day, 6 days per year), terrain arrays `height` (m), `ground` (`World.Ground`), `fertility`, `water_level`, `terrain_revision`; nature `tree_tiles`/`tree_kinds`/`rock_tiles`; `town_sites`; entity dictionaries `towns`, `households`, `people`, `structures` (int id -> object) and `structures_revision`. Helpers `index()`, `height_at()`, `tile_to_world()` (tile -> metres, Y up), `time_of_day()`.
- **Person:** identity, family links, `stage`, `profession`, `appearance_seed`, `pos`/`prev_pos` (tile coords, for interpolation), `facing`, `anim` (animation hint), `activity` (text), `needs`, `happiness`.
- **Structure:** `type` (catalog id), `tile` (top-left), `rotation`, `footprint`, `state` (PLANNED/BUILDING/DONE/RUIN), `progress`, `stage` (0 stakes, 1 foundation, 2 frame, 3 done), `level`, `variant_seed`, `condition`, `delivered`.
- **World space:** tile (x, y) maps to Godot `Vector3(x * 2 + 1, height, y * 2 + 1)`; +X east, +Z south.
- **Catalog:** `src/data/buildings.json` - id, name, category, tier, size (w, h tiles), cost, work_hours and function fields (beds, households, jobs, coverage, produces, beauty, speed ...).

VIEW must render any valid world from these fields alone (so it also works on clients fed by NET). SIM may add fields; renaming or removing a contract field needs COORD.

## 4. Asset names (ASSETS produces, VIEW consumes)

Tileable PBR sets under `assets/textures/<name>/` with `albedo.png` (+ `normal.png`, `roughness.png` when available), 1024 px, seamless:
`grass`, `meadow`, `dirt`, `path`, `rock`, `sand`, `tilled_soil`, `forest_floor`, `cobblestone`, `plaster`, `timber`, `roof_tiles`, `thatch`, `stone_wall`, `wood_planks`, `bark`.

Other folders: `assets/portraits/<group>_<n>.png` (512 px), `assets/icons/<building_id>.png` and `assets/icons/<good>.png` (256 px), `assets/art/` (menu and loading art), `assets/models/<prop>/` (GLB from Pixal3D). VIEW must fall back to procedural materials when a texture is missing.

## 5. GPU lock (one GPU for Flux, Pixal3D, Godot rendering and Ollama)

Before any GPU-heavy job (a Flux batch, Pixal3D, a Godot screenshot or benchmark run), take the lock by **creating the directory** `%TEMP%\genesis-gpu.lock` (`mkdir` is atomic; if it already exists, someone else holds it: wait and retry every 60 s). Write a `owner.txt` inside with your stream name. Remove the directory when done, also on failure. Headless tests (`--headless`) don't need the lock. Never load Ollama models while holding the lock for Flux or Pixal3D.
