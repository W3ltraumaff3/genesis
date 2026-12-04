# GENESIS (Godot) - Tutorial, tips and guide

Owner: stream **TUTORIAL** (`src/ui/tutorial/**`, `src/data/tutorial.json`, `tests/godot/test_ui_tutorial*.gd`, `tools/qa/qa_tutorial.gd`). Builds on [ui.md](ui.md) (shell, HUD, theme) and teaches the rules of [simulation.md](simulation.md), [economy.md](economy.md) and [faith_and_goals.md](faith_and_goals.md). Change this spec first, then the code.

Product owner (2026-12-03): "I think we need a tutorial, as we know it from other games, as this got a bit complex." Three layers, from most to least guided:

| Layer | Where | For whom |
|---|---|---|
| **Guided tutorial** | Main menu > Tutorial: a dedicated tutorial valley in chapters | New players, solo only |
| **Goal cards + contextual tips** | Every normal game | Everyone; tips also on multiplayer clients |
| **Guide (F1)** | In game, searchable | Anyone looking something up |

All three read their texts from `src/data/tutorial.json` (English, shown through `tr()`), so a step, a tip and a guide topic never contradict each other.

## 1. Guided tutorial

### 1.1 Entry and chapter menu

The main menu gets **Tutorial** (after New world). It opens `TutorialMenu` (a `ShellDialog`): one row per chapter with number, title, one-line summary, length ("about 3 minutes"), and a check mark when done; **Play** on every row (chapters can be picked individually), and in the footer **Start from the beginning** or **Continue with chapter N** (the first chapter not done) and **Reset progress** (with confirmation). A line explains: "Solo only. Your progress is remembered."

Progress lives in `user://tutorial.cfg` (`TutorialStore`): section `chapters` key `done` (array of chapter ids), `last` (last chapter started); section `tips` key `seen` (array of tip ids). Tests and `-s` tool scripts never touch the file (memory only, `TutorialStore.configure(false)`; scripts run with `-s` default to memory). The QA tool runs the real game with a temporary APPDATA.

### 1.2 The tutorial valley

Playing a chapter starts a **solo** world through the normal shell flow (loading screen, `Net.start_solo`, `Main.generate_world`, `Main.enter_game`): Valley size (192), **fixed seed** (`tutorial.json world.seed`), difficulty **gentle**, save name `tutorial`. Worlds start at midnight, so the tutorial valley runs on to `world.start_hour` (07:00) before the first lesson: daylight, villagers up and about. Each chapter names a **setup**:

| Setup | Built from | Then (tutorial code, before the first tick) |
|---|---|---|
| `wagon` | `SimSetup.start_new_world(..., "wagon")` | stock topped up to `world.wagon_stock` so every lesson's buildings are affordable |
| `village` | `SimSetup.start_new_world(..., "big_valley")` | town set to the **market town** stage (stage 4, `SimProgress.set_stage`, with the required research of the stages passed) so markets, festivals and policies can be taught; stock topped up to `world.village_stock` |

Chapters may also **prepare** the running world when they start (a scenario step, like `SimScenarios`, applied between ticks on the solo host): `settlers` (`SimMigration.make_group`: a family asks to join), `petition` (`SimFaith.add_petition` from `SimFaith.candidates`, preferring a grantable kind), `faith` (pool raised to `faith_fill` x the cap so the lesson can be paid for and the cap shows), `trader` (a travelling trader arrives, `SimEconomy._trader_arrives`). No SIM file changes; these calls are the same ones the simulation makes itself. The tutorial world is not replay-exact (preparations are not in the command log), which is acceptable for a solo teaching world.

Chapters with the same setup **continue in the same world** when played in order (chapter 1 to 2 to 3 in one wagon valley, 4 to 9 in one village, 10 anywhere); picking a chapter from the menu always starts a fresh world with its setup. The `tutorial` save is deleted when the player leaves the tutorial (`Main.game_exited`) and when the tutorial menu opens, so it never clutters Continue/Load. "Keep playing here" (§1.5) renames the world to a normal save ("Tutorial valley", made unique) instead.

### 1.3 Chapters

Each chapter has 3-8 steps and takes 2-5 minutes. Final set:

| # | id | Title | Setup | Teaches |
|---|---|---|---|---|
| 1 | `camera` | The valley and your camera | wagon | move, turn, zoom, Home, select a villager |
| 2 | `building` | Building, roads and construction | wagon | build bar, blueprints, placing a cottage, roads, building sites, construction |
| 3 | `food` | Food and production chains | wagon | farm field, woodcutter, workshop (hamlet stage) and storehouse (village stage: shown locked, info only), tools, food days and alerts |
| 4 | `people` | Your people | village | register (people, households), inspector, needs and happiness, overlays |
| 5 | `newcomers` | Newcomers and settler cards | village | appeal, settler cards (welcome / turn away), tents, auto-accept |
| 6 | `faith` | Faith, prayers and miracles | village | Miracles panel, prayers, a small miracle, the faith limit, big works |
| 7 | `economy` | Coins, wages, market and traders | village | treasury and ledger, wages/rent/taxes, market, trader |
| 8 | `goals` | Goals, stages and growing a village | village | goals panel, stage checklist (ten stages), locked buildings, festivals |
| 9 | `time` | Time, speed and saving | village | pause, speeds, fastest speed, auto slow-down, lock speed, skip to morning, saving |
| 10 | `together` | Playing together (info) | wagon | hosting, joining, own towns, Players panel |

The exact steps and texts are in `tutorial.json`; tests check every chapter has 3-8 steps and every reference resolves.

### 1.4 Steps

A step (`tutorial.json chapters[].steps[]`):

```text
{id, title, text,                    # shown in the panel
 kind: "info" | "do",                # info: Continue button, game paused; do: completes when the check passes
 check: {type, ...},                 # see §1.4.1 (do steps)
 target: "<target id>",              # HUD control to highlight (§1.4.2), optional
 marker: {type, ...},                # world spot to mark (§1.4.3), optional
 allow: ["homes", ...],              # build categories left enabled while the step runs, optional
 speed: 0|1|2|5|...,                 # game speed while the step runs (default: info 0, do 1; -1 = leave alone)
 hint: "...", show: {do, arg},       # "Show me" (§1.4.4)
 requires: ["game.skip_to_morning"], # step only exists when the feature does (§1.6)
 guide: "<topic id>"}                # "More in the Guide" link
```

**Panel** (`TutorialGuided`, 352 px, top right under the bar with a spacer holding its room at the top of the right column; it moves left of the Miracles panel while that is open (to the left side when that spot would cover the middle of the view, as on 1366x768 logical), and to the left side (right of an open inspector) while the register, world map or guide covers the right side or while the right column's cards would not fit below it (`column_crowded`, QA at 1280x720, 150 %: a settler card's buttons ran off screen); the goals panel folds while it runs): chapter "Chapter 2 of 10 · Building", step "Step 3 of 6", title, text, a progress line for counting checks ("1 / 2"), and buttons **Back**, **Skip step**, **Continue** (info steps), **Show me** (do steps, appears after `hint_after` seconds, default 20), a menu button with **Skip chapter** and **Exit tutorial**. A short chime and a gold flash on completion; the step advances after a 1 s pause so the player sees it worked.

**Back** returns to the previous step in *review*: its text with a Continue button and no check (otherwise a satisfied check would bounce straight forward). **Skip step** advances without the check. **Skip chapter** goes to the chapter's end card. Nothing traps the player: Esc and the pause menu work as always, every gate is lifted on skip and exit.

#### 1.4.1 Checks

Checks read the world replica and the HUD state only (`TutorialChecks`, pure functions of a context dictionary; testable without a window). Counters are relative to the step's start (`baseline`), so chapters continuing in one world still need a fresh action.

| type | fields | passes when |
|---|---|---|
| `camera_moved` | `metres` | the camera rig's target moved that far |
| `camera_turned` | `radians` | the rig's yaw changed that much |
| `camera_zoomed` | `metres` | the rig's distance changed that much |
| `camera_home` | `metres` | the target is within that distance of the town centre (after moving away at least once in the chapter) |
| `select` | `kind` (`person`/`structure`/`town`), `state` (`site`/`done`, structures), `building` | the HUD selection matches |
| `placed` | `building` (or `buildings`), `count` | that many more blueprints/buildings of the type exist in the town |
| `built` | `building`, `count` | that many more are finished |
| `roads` | `count` | that many more road tiles exist |
| `category` | `category` | the build bar shows that category |
| `panel` | `panel` (`register`, `world_map`, `powers`, `help`, `goals`, `inspector`), `tab` | the panel is open (register: on that tab; goals: unfolded) |
| `overlay` | - | any overlay is on |
| `command` | `types` (prefix `power_` allowed with `*`) | the local player sent such a command and it succeeded (`Game.command_applied`); a miracle cast with a `petition` (Answer on a prayer opens the miracle aimed at the person praying, ui.md §10) also counts as `answer_petition` |
| `settlers_answered` | - | no settler group waits in the town any more |
| `speed` | `speed` (`fastest`, a number, `paused`, `faster`: > 1) | `Game.speed` matches |
| `speed_locked` | - | `Game.speed_locked` is true |
| `morning` | - | the world clock reached the next 07:00 after the step started (where a skip to morning ends, `speed.wake_hour`) |
| `saved` | - | the world was saved after the step started (`Save.world_info(name).modified`) |
| `menu_open` | - | the pause menu is open |
| `tier` | `tier` | the town reached that tier |

#### 1.4.2 Highlights

`TutorialTargets.resolve(ui, id)` maps a target id to a live HUD control: `build_tab:<category>`, `build_item:<building>`, `quick:register|world_map|miracles`, `chip:<key>` (top bar chips), `speed:<n>|fastest|pause`, `speed_find:<word>` (a top-bar button whose tooltip contains the word: SIM's lock and skip buttons), `panel:goals|alerts|cards|inspector|powers|overlays|register|build_bar`, `powers_tab:prayers`, `power:<id>`, `register_tab:<n>`, `town_button`, `help_button`. The overlay (`TutorialOverlay`, top-most in the HUD, mouse transparent) draws a pulsing gold outline around it and a bobbing arrow pointing at it from the screen centre side. A target that is not visible (folded bar, closed panel) is skipped quietly.

#### 1.4.3 World markers

`marker.type`: `spot` (`building`: the nearest free valid spot near the town centre, `SimSetup.find_spot`, footprint outlined), `structure` (`building`, `state`: the newest such structure), `person` (the first resident; follows them), `town` (the town centre). Drawn by the overlay through the camera projection (`UiGhost3D.tile_to_screen`): a pulsing ring with a label ("Place it here", "Here"), clamped to the screen edge with an arrow when off screen.

#### 1.4.4 Pausing, gates and "Show me"

- Info steps pause the world (`HudTop.set_speed(0)`); do steps run at `speed` (default 1x; waits such as construction use 5x). The speed before the tutorial is restored on exit. Chapter 9 leaves the speed to the player.
- `allow` disables the other build categories (their tabs greyed with the tooltip "Not in this lesson"); placement tools of other categories are cancelled. Lifted when the step ends.
- "Show me" (`show.do`): `category` (open the build category), `pick` (open its category and pick the building, ready to place at the marker), `focus` (move the camera to the marker), `open` (open a panel), `select_town` (open the town overview), `select_person` (select and look at the first villager), `prayers` (open Miracles > Prayers), `speed` (set a speed), `lock` (lock the speed), `skip` (skip to morning). Step `pre` actions (run when a step starts, not in review): `camera_away`, `category`, `speed`, `evening` (§1.6). The hint text replaces the step text's last line while shown.

### 1.5 End of a chapter

Chapters close what they opened (Miracles, register, world map, guide, overlay, selection, tools). An end card in the panel: "Chapter complete", what was learned (the chapter's `summary`), and **Next: <chapter>** (same world when the setup matches, else a new tutorial valley), **Tutorial menu** (leave to the main menu and open the chapter menu), **Keep playing here** (end the guided mode; the world becomes a normal save). After the last chapter: "You are ready", Keep playing / Main menu. Finishing marks the chapter done (`TutorialStore`); skipping a chapter does not.

**Exit tutorial** (panel menu) asks: **Keep playing here** or **Main menu**.

### 1.6 Time chapter and SIM's speed API

Chapter 9 uses SIM's speed controls (simulation.md §2a). Feature-specific steps carry `requires` and are dropped when a build lacks the feature; on the current build all seven steps run (test `test_time_chapter_with_the_real_speed_api`):

| Feature | Detected by | Step | Keys |
|---|---|---|---|
| Speeds | `Game.SPEEDS` `[0, 1, 2, 5, 10]` | `pause` (`speed: paused`), `faster` (2x), `fastest` (`speed: fastest` = the largest entry, 10x) | Space, 1-4 (4 = 10x) |
| Auto slow-down | signal `Game.slowed_down(text)` (`game.auto_slow`; table `balance.json speed.slow_down`) | `autoslow`, info only | - |
| Lock speed | `Game.speed_locked` / `set_speed_lock(on)` (`game.speed_locked`) | `lock`, check `speed_locked`; Show me: `lock` | lock button |
| Skip to morning | `Game.skip_to_morning()` (`game.skip_to_morning`; `can_skip()` only 20:00-05:00, ends at 07:00, `cancel_skip()`) | `morning`, check `morning`; Show me: `skip` | N, moon button |

The lock only stops automatic slow-downs: the tutorial's own pauses (`HudTop.set_speed`) still apply while it is on. Skipping works only at night, so the `morning` step's `pre: {do: "evening"}` runs the world on to 20:30 when it starts by day (`TutorialWorld.evening_tick`), through `Game.step_tick` a 12 ms slice per frame while paused, then resumes at 1x; the player then presses N or clicks the moon button. HUD highlights for the lock and skip buttons search the top bar for a button whose tooltip contains "lock" / "morning".

### 1.7 Solo only

The Tutorial menu starts a solo world. A guided session never runs on a client or a hosted multiplayer world (`Net.is_online()`), and only on the `tutorial` save of this session.

## 2. Goal cards (normal games)

The light first-20-minutes cards stay (`TutorialCards`, Settings > Gameplay > "Show goal cards for new players"), for fresh wagon towns of the local god only (ui.md §2.9). Improvements:
- each card highlights its control (Homes tab, Food tab, Miracles button, goals panel) and marks a spot for the first cottage and farm;
- **Back** next to Skip step; "Show me" as in the guided tutorial;
- the "Grow into a hamlet" card points at the goals panel's tier checklist;
- the last card offers the guided tutorial ("Want the full tour? Main menu > Tutorial").

Cards never run in the guided tutorial valley.

## 3. Contextual tips

The first time something happens, a short **tip** (title, 1-2 lines, **Learn more** = the guide topic, **Got it**, **Don't show tips**) slides in under the top bar, centred (below any toasts). Each tip shows **once** per profile (`TutorialStore` `tips/seen`), only for the local god's town (`GameUiData.home_town`, else the selected town).

| id | When |
|---|---|
| `first_prayer` | an open petition in the town |
| `first_settlers` | a settler group waits for an answer |
| `first_unhappy` | a resident's happiness below 30 |
| `first_shortage` | a food or materials alert |
| `first_homeless` | someone sleeps outside |
| `first_trader` | a trader is in town |
| `first_tierup` | the town's tier rose during this session |
| `first_night` | the clock passes 20:00, once this session has seen the day (worlds start at midnight) |
| `first_feud` | a feud involves a household of the town |
| `faith_high` | the faith pool passes 80 % of the cap |
| `first_site_waiting` | a building site waits for materials |

Rules (`TutorialTips`, numbers in `tutorial.json tips_rules`):
- at most one tip on screen; detected tips queue (max 3, oldest dropped and *not* marked seen);
- at least `min_gap` (45 s real time) between tips, `first_delay` (20 s) after entering a world;
- a tip waits while a decision card is on screen, a HUD window (register, world map, guide) or shell menu is open, the session banner shows, or the guided tutorial runs (the guided tutorial shows no tips at all);
- a tip hides itself after `lifetime` (20 s) and counts as seen once shown;
- Settings > Gameplay > **Show tips** (`ShellPrefs gameplay/tips`, default true) and the tip's own "Don't show tips" turn them off;
- tips marked `host_only` (speed advice) are skipped on clients; no tip suggests a host-only action to a client.

## 4. Guide (F1)

F1 (and the top bar's help button) opens the **Guide** (`GuideWindow`, extends `HelpOverlay`, same size rules): a search field, a topic list grouped by section (Getting started, Building, People and needs, Faith, Economy, Time, Multiplayer, Controls, Buildings) and the topic text. Topics come from `tutorial.json guide`; **Buildings** has one generated topic per catalog building (category, tier, size, cost, jobs, what it does); **Controls** shows every key of `HelpOverlay.KEYS`. Each topic lists the tutorial chapters that teach it ("In the tutorial: Chapter 2 · Building"). Search matches title, keywords and text (case-insensitive; title matches first). Tips' **Learn more** and the tutorial's "More in the Guide" open a topic directly (`GuideWindow.open_topic(id)`).

## 5. Layout and scale

Everything is themed with the HUD theme (`GameUiStyle`, built on `genesis_theme.tres` tokens) and lives under `GameUi`, so it follows the interface size (75-150 %) and 1280x720 to 4K. Widths: panel 352 (floating, see §1.4), tip min(480, view width - 40), guide as the help window but using the full height minus 100. Texts wrap; no fixed heights.

## 6. Hooks outside `src/ui/tutorial/`

| File | Change |
|---|---|
| `src/ui/shell/main_menu.gd` | menu item `tutorial` |
| `src/main.gd` | `_on_menu_action("tutorial")` opens `TutorialMenu` |
| `src/ui/hud/game_ui.gd` | `help = GuideWindow.new()` |
| `src/ui/hud/hud_top.gd` | clicking the Coins chip opens the town overview (ledger, trader) |
| `src/ui/shell/shell_prefs.gd` | `gameplay/tips` default true |
| `src/ui/shell/settings_dialog.gd` | Gameplay: "Show tips" |
| `tools/qa/qa_driver.gd`, `tools/qa/run_qa.py` | scenario `tutorial`, `--lock-owner` |

## 7. Tests

`tests/godot/test_ui_tutorial_data.gd` (json shape, 3-8 steps, every check/target/marker/guide/tip reference valid), `test_ui_tutorial_flow.gd` (chapter/step state machine: advance, back/review, skip step/chapter, requires, end card, progress persistence in memory and in a temp file), `test_ui_tutorial_checks.gd` (checks against a real world and HUD: placed/built/roads/select/panel/command/settlers/speed), `test_ui_tutorial_tips.gd` (detectors, once only, rate limit, queue, blocked while decisions show, clients skip host-only), `test_ui_tutorial_guide.gd` (search, building topics, open_topic, menu item and chapter menu). End to end: `python godot/tools/qa/run_qa.py tutorial --lock-owner TUTORIAL` plays every chapter with real input in a temporary profile and keeps a screenshot per chapter.
