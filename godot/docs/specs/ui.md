# GENESIS (Godot) - UI spec: shell, theme and conventions

Owner: stream **UI/SHELL** (`src/main.*`, `src/ui/shell/**`, `src/ui/theme/**`). Later UI streams (HUD, register, inspector, cards) build on this spec and reuse the theme. Change the spec first, then the code.

Product plan: [`plans/CITY_BUILDER_PLAN.md`](../../../plans/CITY_BUILDER_PLAN.md) §3 (first 20 minutes), §5 (UI), §6.4-6.6 (multiplayer, modes, AI), §4.8 (world sizes), §7.5 (parchment-and-wood UI).

## 1. Look and feel

Warm storybook: cream **parchment** panels with a dark **wood** frame and a thin gold rule, **wood plank** buttons, **gold** for the main call to action, painted Flux art behind the menus, slow camera-like drift (Ken Burns) and drifting golden motes. Text is ink-brown on parchment and cream on wood. Motion is gentle (fades and short rises, no bounces except the dialog's soft settle).

Fonts (bundled, SIL Open Font License, `src/ui/theme/fonts/OFL-*.txt`):

| Role | Font | Use |
|---|---|---|
| `title` | Cinzel 700 | the GENESIS wordmark only |
| `display` | Alegreya 700 | headings, main-menu items |
| `serif` | Alegreya 500 | taglines, tips, quotes |
| `sans`, `sans_medium`, `sans_bold` | Alegreya Sans | body, buttons, fields |

A system font is the fallback for glyphs the bundled fonts lack (any language works in names).

## 2. Screens and flows

```
splash --(any key / 3 s)--> main menu
main menu: Continue | New world | Tutorial | Load world | Join game | Settings | Support GENESIS** | Quit
  Tutorial --(chapter menu, Play)--> loading (tutorial valley) --> game with the guided panel (tutorial.md)
  New world --(Found the valley)--> loading (world generation) --> game
  Load world --(Play)--> loading --> game
  Join game --(connected, snapshot)--> loading --> game
  Support GENESIS --> support dialog (Not now | Open Ko-fi --> web browser)
game: Esc --> pause menu (Resume, Save, Load, Players*, Settings, Support the game**, Main menu, Quit)
  *online (host and clients)   **only while links.json has a valid Ko-fi shop item or developer page (§2.10)
```

All screens are `ShellScreen` subclasses (full-rect Control, themed, animated in/out, `back()` for Esc). Dialogs are `ShellDialog` (scrim + centred parchment panel: header with title, subtitle and close button; scrolling body; footer). The app keeps them on a **stack**; Esc / controller B / Start calls `back()` on the top one.

### 2.1 Splash (`SplashScreen`)
Menu art fades up behind a golden GENESIS and "Build, they live."; any key, click or button skips. Skipped in headless runs and with `--skip-splash`.

### 2.2 Main menu (`MainMenu`)
Flux menu art (`res://assets/art/menu.png`, painted fallback when missing) with Ken Burns drift and mouse parallax, a dark gradient on the left third, the title, tagline and the menu items (large serif, gold glow on hover/focus). **Tutorial** opens the chapter menu of the guided tutorial ([tutorial.md](tutorial.md) §1). **Continue** shows only when a save exists and names the newest save and when it was played. **Support GENESIS** sits between Settings and Quit as a small secondary item (smaller type and height than the other items, a cup-with-heart glyph `UiIcons.glyph("kofi")`), opens the support dialog (§2.10) and is hidden when there is no valid Ko-fi URL. Footer: "Playing as <name>", version, key hints. Esc does nothing here (Quit is explicit).

### 2.3 New world (`NewWorldDialog`)
World name (suggested, "Another"), **mode cards** (Solo / Co-op valley / Rival gods), **size cards** (Valley 192 / Region 384 / Highlands 512 with town sites and suggested players; the mode suggests a size until the player picks one), start preset (**Wagon start** default / Big valley), for Co-op **Towns** (**Own town per player** default / One shared town; Rival gods always own towns; own towns reserve a site per player slot, simulation.md §11a), difficulty (Gentle / Normal / Hard with a one-line explanation), seed (numbers or words, "Random"), and for multiplayer modes a **Hosting** block: your name, UDP port (default 24713), password, max players (2-8, Rival gods 2-4), UPnP and LAN announce switches (remembered). `options()` returns:

```text
{name, size, seed, seed_text, preset, mode, difficulty, player_name,
 towns: "own" | "shared",                                # coop and rivals (rivals always "own")
 host: {port, password, max_players, upnp, lan}}        # host only when mode != "solo"
```

**Size and players:** with own towns the size must fit max players (`SimSetup.PLAYER_CAPACITY`: Valley 3, Region 6, Highlands 8). While the player has not picked a size, the dialog picks the smallest that fits (max players changes it too); when the picked size is too small, the size hint names the fix ("A Valley has room for 3 own towns. Choose Region or Highlands for 6 players, or allow fewer players.") and validation refuses with the same reason. Shared towns and solo have no limit.

`NewWorldDialog.validate(options)` returns "" or a player-facing reason. The app makes the name unique (`ShellSaves.unique_name`), starts `Net.start_solo(name, mode)` or `Net.host(name, {port, upnp, lan, password, mode, max_players, reset_session: true})`, then creates the world (§7), sets `difficulty` on the world (and on `Game`) when those fields exist, saves once and enters the game.

### 2.4 Join (`JoinDialog`)
Your name; **On your network**: live list from `Net.lan_games` (`start_lan_discovery` while open; "World name — host name", mode, players/max, address, lock icon, Join/Full); **Direct connect**: address field parsed by `JoinDialog.parse_address` (`host`, `host:port`, `[v6]:port`, default port 24713; identical to `Net.parse_address`) and remembered; **Rejoin** `Net.last_server()`. A locked game asks for the password first; `NET_ERR_PASSWORD` reopens the prompt. While connecting: status, `snapshot_progress` bar, Cancel (`Net.leave`). Errors show `Net.reason_text(reason)`. The app enters the game on `Net.world_received`.

### 2.5 Load (`LoadDialog`)
Saves newest first (`ShellSaves.list()`): title, last played, mode, size, towns, people, in-game date. Play, or Delete with an inline confirmation. "Open multiplayer worlds for others to join" (on by default) hosts co-op/rival saves with the remembered host settings (`Net.host(..., reset_session: false)` keeps the players stored with the save); otherwise `Net.start_solo(name, mode, false)`.

Save details come from `Save.world_info(name)` when SIM provides it (`{title, modified, mode, size, towns, people, tick}`), else the shell decodes the file itself (`Save.from_bytes`, `Save.session_from_bytes`) and caches by modification time.

### 2.6 Settings (`SettingsDialog`)
Tabs as pills: **Graphics** (quality preset Low/Medium/High/Ultra with a caption, toggles for GI, indirect light, AO, volumetric fog, glow, TAA, chimney smoke, resolution scale and foliage density sliders, Reset to preset; window mode, frame rate limit, vsync, **Monitor** when more than one screen exists: "Screen 2 · 2560×1440 (main)", moves the window there at once (`ShellPrefs.move_to_screen`, fullscreen modes re-enter on the new screen) and the game opens there next time), **Audio** (master, music, ambience, effects, interface sounds with a short preview on release, mute in background, music style from `Audio.music_styles()` / `Audio.set_music_style(id)`: Medieval pack or Original score; the pack is disabled with "Import the licensed pack to enable" when not installed), **Gameplay** (interface size 75-150 %, with a muted note "Interface size limited to N % at this window size" under the slider when the window cannot hold the chosen size (§2.9), goal cards, tips (tutorial.md §3), edge pan, auto-accept settlers when a home is free, autosave interval), **AI** (provider Ollama / OpenAI-compatible / Off, endpoint, API key for OpenAI-compatible, model list from `Ai.list_models` with Refresh, load profile, Test connection via `Ai.check_connection` showing latency or a readable error, pause AI, status line from `Ai.status`; on clients a note that AI runs on the host), **Player** (name, colour from the 8 Session colours, preview). Everything applies at once and persists.

Where values live: graphics -> `Settings.graphics_preset`/`graphics_overrides` (+ `graphics_changed`, `save_settings()`); AI -> `Settings.ai` + `Ai.configure({key: value})`; name -> `Settings.player_name`; everything else -> `ShellPrefs` (§6).

### 2.7 Loading (`LoadingScreen`)
Flux loading art (`res://assets/art/loading.png`, falls back to the menu art), world name and mode/size caption, a gold progress bar that eases towards `set_progress(value, status)`, rotating gameplay tips (7 s). Esc is swallowed.

### 2.8 In game
`PauseMenu` on Esc: Resume, Save world, Load world (host/solo), **Players** (online, host and clients), Settings, **Support the game** (a quiet text button with the cup glyph, only with a valid Ko-fi URL, opens the support dialog above the pause menu, §2.10), Leave to main menu (confirm), Quit (confirm). Solo pauses the world while open (`Game.set_speed(0)`, previous speed restored); online worlds keep running. **Waiting for players:** a hosted new or loaded multiplayer world enters the game with `Game.begin_waiting()` instead of speed 1 (`--start-when=N` on the host's command line sets `Game.autostart_players`). The HUD's `SessionBanner` (`src/ui/hud/session_banner.gd`, under the top bar, `HudFloat`) shows "Waiting for players (n/max)" with everyone connected (colour dot, name, their town or "builds in X"), and for the host **Start** (any time, even alone; n/max is information only) and Players and invites; clients read "<host> starts the world". While running and paused online it shows "Paused by <name>" (host: Continue). The host's speed buttons and Space work as before (a speed above 0 also starts a waiting world); on clients the speed buttons are disabled with the tooltip "Only the host can change the speed" and mirror the host's clock. Toasts tell the local player when their wagon arrived or that the valley was full; `player_arrived` / `player_joined_town` cards show for everyone. The town menu marks towns whose founder is away. **Players panel** (`LobbyPanel`, title "Players and invites" for the host, "Players" for clients): one card per Session player with colour dot, name ((you) for the local player), their town (`town_text`: the town name, or "builds in X"), role, ping ("42 ms", from `Net.status_of`) and state (Online / Reconnecting ... / Away, coloured LEAF / GOLD_DEEP / INK_FAINT), and **Go to their town** (`Main.go_to_town(town id)`: closes the menus, selects the town in the HUD and moves the camera there; hidden when the player has no town yet). Read-only for clients apart from the camera jump. The host additionally gets role, permissions, Remove/Ban, Start while waiting and Pause/Continue while running, plus the invites column. `LobbyPanel`: a waiting header ("Waiting for players (n/max)", host: Start) while `Game.waiting`; the player list shows each player's town; role, permission and kick controls only on the host. `LobbyPanel` (host): players with colour, online/away, role (Builder/Visitor via `Net.set_player_role`), permissions (build, demolish, spend, powers via `Net.set_permission`), Remove/Ban with confirmation (`Net.kick(id, ban)`); invites: LAN addresses (`LobbyPanel.lan_candidates(IP.get_local_interfaces())`: private IPv4 only, real adapters first and 192.168.x before 10.x before 172.16-31.x; adapters named like vEthernet, WSL, Hyper-V, Docker, VirtualBox, VMware, bridges, tunnels or Bluetooth count as virtual and get no Copy row, only a quiet "Virtual adapters, not for friends" line, unless nothing else exists; link-local 169.254.x, loopback, public and IPv6 are left out; Godot gives no default gateway, so the adapter name is the signal) and the external address with Copy, UPnP status in words, mode, max players, port. Toasts: saves, autosaves, players joining/leaving, UPnP result. Banner: "Connection to the host lost. Reconnecting ... (N s)" with Leave, until `reconnected`; `disconnected(reason)` returns to the menu with the reason.

Autosave every N minutes (Gameplay setting, default 5) on host/solo; F5 quick-saves. Closing the window saves first.

### 2.9 In-game HUD layout rules (from the QA playthrough)

- The side columns (alerts + inspector left; tutorial, goals and event cards right) end above the bottom-corner bars (overlays, Register / World map / Miracles); nothing may slide under them.
- **Event cards are paced** (owner: "turns where a lot of stuff plopped up"; the simulation also spreads the day's rules, simulation.md §2): every card goes through a queue sorted by priority (`EventCards.priority`: decisions (settlers, feuds) 0, danger (deaths, emigration warnings and departures, theft, new feuds, unanswered prayers, scenario lost) 1, prayers and players arriving 2, big news (births, weddings, goals, tier-ups, wins) 3, the rest 4; first come first served within a priority). Cards come out one at a time, at least `MIN_GAP` 2.5 s apart; at most one news card is on screen (`MAX_NEWS_VISIBLE`), decisions show beside it (3 cards in all). A news card retires after 24 s, or after 9 s while others wait. News of the same kind and town that wait together **merge into one card** ("3 children were born", `BATCH_TITLES`) listing the single titles (five, then "… and n more") and everyone involved (up to 8 portraits); kinds without a batch title never merge. At most 6 cards wait ("n more" shows the next one at once); beyond that the oldest of the least important news go to the chronicle, decisions always wait, nothing is lost. A card that does not fit drops its picture first; while a decision card is shown and still does not fit, the goals panel folds and unfolds when no decision is left.
- `GameUi.has_command()` knows SIM's and ECON's command types (`SimCommands.TYPES`, `SimEconCommands.handles()`); UI features gate on it.
- World map, click on a free site: a god without a home town (`GameUiData.home_town`) gets "Found your town" (`found_town`), else "Found a new town" (`send_founders`). Native dialogs give wrapping text a fixed width so they fit on screen.
- **Send founders** shows the cart before anything is sent (`WorldMapWindow.founders_check`): a Good / Cart / In stock table (the required `economy.found.min_cart` plus "if spare" extras, 10 stone and 2 tools, taken only when the stores have them), short goods in berry, and "Send them" disabled with a readable reason ("Not enough supplies: wood (30 needed, Oakford has 12)"; other failures use the simulation's text from `SimEconCommands.validate`). It re-checks every second and when the household changes.
- **Readable on small screens:** the interface never draws below `UiTokens.MIN_EFFECTIVE_SCALE` (0.93) of 1080p at 100 % interface size: `ShellPrefs.content_scale_for(window, ui_scale)` raises the content scale factor on windows smaller than the reference (1280x720 lays out as 1376x774, 1600x900 as 1720x968) and is re-applied when the window is resized. **Workable layout:** the factor is also capped so the HUD keeps at least `UiTokens.MIN_LOGICAL_SIZE` (1366x768) canvas units, but never below the 100 % readability floor: 1280x720 at 125 % or 150 % lays out like 100 % (1366x768), 1080p at 150 % like 140 %; Settings shows the limit (`ShellPrefs.effective_ui_scale`, `ShellPrefs.ui_scale_note`). Where the centred build bar reaches under a side column, that column ends above the bar (`GameUi._fit_columns`), and the Miracles panel uses a 4-column grid when 3 columns would push its header off screen. `dev_ui_shots.gd -- size=1280x720 scale=1.5` checks this (top row, columns vs build bar, controls on screen). The smallest HUD text is `GameUiStyle.FONT_MIN` (14 px, 13 px drawn at 720p); captions draw at 14 px or more.
- **Narrow screens** (`GameUi.narrow()`, below 1600 logical px): the top bar folds step by step until it fits (`HudTopFit`: tighter spacing and short tier text, a compact speed group (narrower speed, lock and skip-to-morning buttons, all kept), chip captions and the date, the Appeal chip, the Beds chip (their values move into neighbouring tooltips), the clock icon, the AI chip; speed, lock, skip, help and menu always stay); the quick bar (Register, World map, Miracles) and the build bar's category tabs show icons only (tooltips name them). A window whose content is wider than its planned rect grows to the left, never past the right edge. While a decision card still does not fit with the goals folded, the tutorial card steps aside until the decision is made.
- **Toasts never cover a title bar, tabs or toolbar, nor each other:** open HUD windows (`UiWindow`) and shell dialogs (`ShellDialog`) join the group `ToastAvoid.GROUP` and report their title bar (`toast_avoid_rect()`); a `UiWindow` includes the controls under it (`UiWindow.chrome_bottom`: a tab bar, the open tab's toolbar and filter row and a table's column titles, up to the first list or expanding content, at most the upper half of the window; screenshot QA: toasts sat on the register's People/Households tabs and filter pills). Both toast stacks (HUD `UiToasts`, shell `ToastStack`) start below any such rect they would overlap and move back when it closes. The HUD stack is in the group too (its rect: the toasts it shows), so the shell's toasts ("Saved Meadowbrook") stack below the HUD's ("Not enough wood") instead of on top; a stack never avoids itself. **Toasts batch:** the same message again while it shows counts up ("Not enough wood: the cart needs 30 (×3)") instead of stacking, and `GameUi.toast(text, kind, group)` with a group keeps one toast per group (auto slow-downs use `slowed_down`: the latest reason replaces the previous one).
- `src/ui/hud/dev_ui_shots.gd -- size=WxH [only=01,20]` applies the game's stretch and prints every visible button outside the screen ("OFFSCREEN"); it must report 0 at 1280x720, 1600x900, 1920x1080, 2560x1440 and 3840x2160.
- The tutorial runs only on the local god's own camp (never a rival's). F1 help lists every key of the player guide (Esc, F5, F11, Delete included).
- F1 opens the searchable **Guide** (`GuideWindow`, tutorial.md §4; its Controls topic is the key list). Contextual tips slide in under the top bar, centred, one at a time and never over a decision card (tutorial.md §3). In the tutorial valley the guided panel sits at the top of the right column and the goals panel folds (tutorial.md §1.4). Clicking the Coins chip opens the town overview (treasury, ledger, trader).

### 2.10 Support GENESIS (`SupportDialog`, `ShellLinks`)

A voluntary donation link, opened only by the player. **Never interrupt play:** no nags, popups, reminders, timers or counters; the game never asks on its own.

- **Links in data, not code:** `src/data/links.json` has two keys. `kofi_page` is the **developer page** for all of the developer's own games (`https://ko-fi.com/<handle>`; currently the placeholder `https://ko-fi.com/w3ltraumaff3`, marked in the file's `_note`). `kofi_item` is the GENESIS **pay-what-you-want shop item** "Support GENESIS" on that page (`https://ko-fi.com/s/<id>`; empty until the developer creates it). `ShellLinks.kofi_url()` returns the shop item when it is set and valid, else the developer page when valid, else "". Validation (`is_valid_kofi_page`, `is_valid_kofi_item`, `is_valid_kofi_url` = either): `https://` + host `ko-fi.com` (or `www.ko-fi.com`) + either one path segment of letters, digits and `_` (1-64, page) or `s/` + letters and digits (1-40, item), optional trailing `/`; no other scheme, host, user info, port, query, fragment or extra path. An invalid shop item falls back to the page. When neither is usable the main-menu item and the pause entry are **hidden** and `Main.open_support()` does nothing, so the owner switches the feature off by data alone.
- **Dialog** (`ShellDialog`, small width, not scrollable): title "Support GENESIS", subtitle "Entirely voluntary". Body (English, `tr()`, first person of the developer): GENESIS is made by one independent developer; the game is and stays free to play, the beta too; if you'd like to support its development you can leave a voluntary tip on my Ko-fi page; it goes to me personally and pays for development time, music, sounds and models; there are no in-game rewards, nothing is unlocked and everyone plays the same game. A muted line names the page ("ko-fi.com/<handle>" or "ko-fi.com/s/<id>") and says it opens in the web browser and that GENESIS itself never handles money or personal data. Footer: **Not now** (`GhostButton`, closes) and **Open Ko-fi** (`PrimaryButton`, focused). Esc = Not now.
- **Open Ko-fi** validates the URL again, calls `open_url(url)` (default: `OS.shell_open`, skipped when the display server is headless), toasts "Ko-fi opens in your web browser. Thank you!" through the app and closes. An invalid URL is refused: nothing opens, the dialog stays and shows "This link is not available.". Tests swap `open_url` for a recorder, so no browser ever starts in a test.
- **Dedicated server / headless:** the server has no shell (main.gd returns before any menu); headless clients never call `OS.shell_open`. Nothing is stored: no prefs, no counters, no network call.

## 3. Theme tokens (`UiTokens`)

| Group | Tokens |
|---|---|
| Paper/wood | `PARCHMENT` #f3e5c4, `PARCHMENT_LIGHT`, `PARCHMENT_DARK`, `PARCHMENT_EDGE`, `WOOD` #7a4b26, `WOOD_LIGHT`, `WOOD_DARK` #4a2c14, `WOOD_DEEP` |
| Text | `INK` #3a2614 (11:1 on parchment), `INK_SOFT` (AA), `INK_FAINT` (disabled), `CREAM` / `CREAM_SOFT` (on wood) |
| Accents | `GOLD`, `GOLD_BRIGHT`, `GOLD_DEEP`; `LEAF` success, `BERRY` danger, `SKY` info, `DUSK` night |
| Overlays | `SCRIM`, `SCRIM_LIGHT`, `SHADOW` |
| Spacing (4 px grid) | `SPACE_XXS` 2, `XS` 4, `S` 8, `M` 12, `L` 16, `XL` 24, `XXL` 32, `HUGE` 48 |
| Radii | `RADIUS_S` 6, `M` 10, `L` 16 |
| Type (px @1080p) | `FONT_CAPTION` 15, `BODY` 19, `BODY_LARGE` 22, `BUTTON` 21, `H3` 24, `H2` 30, `H1` 40, `TITLE` 112 |
| Motion (s) | `FAST` 0.12, `MEDIUM` 0.22, `SLOW` 0.45, `FADE` 0.6 |
| Layout | `REFERENCE_SIZE` 1920x1080, `UI_SCALE_MIN/MAX` 0.75/1.5, `MIN_EFFECTIVE_SCALE` 0.93, `MIN_LOGICAL_SIZE` 1366x768, dialog widths 520/760/980, button heights 48/36 |

Contrast is tested (`UiTokens.contrast`): body text >= 7:1, secondary >= 4.5:1.

**Type variations** (`theme_type_variation`): Button -> `PrimaryButton` (gold CTA), `DangerButton`, `SecondaryButton` (paper), `GhostButton` (text), `IconButton`, `MenuItem` (main menu), `CardButton` (selectable card), `TabPill` (segmented/tab); Label -> `TitleLabel`, `HeaderLarge`, `HeaderMedium`, `HeaderSmall`, `Caption`, `Muted`, `LabelOnWood`, `CaptionOnWood`, `ErrorLabel`, `SuccessLabel`, `KeyHint`; PanelContainer -> `WoodPanel` (HUD bars, side panels), `CardPanel`, `InsetPanel`, `BannerPanel`, `ToastPanel`; ProgressBar -> `LoadingBar`; HSeparator -> `OrnamentSeparator`.

Files: `genesis_theme.tres` (baked, use this), `genesis_theme.gd` (`GenesisTheme.build()`, `get_theme()`, `font(role)`, `tex(name)`, `flat(...)`), `ui_painter.gd` (draws the nine-patch textures and icons), `bake_theme.gd` (re-bake: `-- textures`, `--import`, `-- theme`; a test fails when the .tres and the builder drift), `ui_kit.gd` (factories: `label`, `button`, `row`, `section`, `line_edit`, `option`, `check`, `scrim`, `chain_focus`, `relative_date`, `game_date`, `appear`), `widgets/` (`UiSegmented`, `UiChoiceCards`, `UiSliderRow`, `UiStepper`).

**Theme inheritance:** Controls under a CanvasLayer do not inherit a parent's theme. The shell sets the theme on `HudRoot/Hud`, `ShellRoot` and `OverlayRoot`; anything added below them is themed. A Control placed elsewhere sets `theme = GenesisTheme.get_theme()` itself. (Request to COORD: set `gui/theme/custom="res://src/ui/theme/genesis_theme.tres"` in project.godot so every Control gets it.)

UI scale: the root window uses `canvas_items` stretch with a 1920x1080 reference and `content_scale_factor` = Gameplay > Interface size, raised on windows smaller than 1080p so stretch x factor >= `MIN_EFFECTIVE_SCALE` x Interface size, and capped so the logical size stays >= `MIN_LOGICAL_SIZE` (§2.9, `ShellPrefs.content_scale_for`). 3D renders at native resolution.

## 4. Building UI (for every stream)

- Build with `UiKit` and the widgets; use type variations, never hard-coded colours or fonts. Spacing from tokens.
- Screens that block the game derive from `ShellScreen`/`ShellDialog` and open with `Main.push_screen(screen)`; they get Esc handling, animation and focus restore for free.
- Player-facing text in English, wrapped in `tr()` (static code: `TranslationServer.translate`).
- Every interactive control has `focus_mode = FOCUS_ALL`; lists call `UiKit.chain_focus` so arrows/D-pad move through them; `focus_default()` gives a sensible first focus.
- Never name a static method like an `Object`/`Script` method (`reload`, `get`, `set`, `call` ...): `ClassName.reload()` calls `Script.reload()` and resets the class.
- No static factory that constructs its own class (`static func make() -> Foo: return Foo.new()`): the script then references itself, and that cycle kept a whole web of scripts (and their static caches) alive at exit. Use `Foo.new().setup(...)` instance setters (e.g. `MessageDialog.new().as_confirm(...)`).
- Static caches of Objects (Theme, Font, Texture, Material, Mesh ...) must be listed in `AppCleanup.STATICS` (§9).

## 5. Input conventions

| Action | Default | Meaning |
|---|---|---|
| `ui_cancel` | Esc, pad B | back / close top screen; in game with nothing open: pause menu |
| `shell_menu` (runtime) | pad Start | same as Esc |
| `shell_quicksave` (runtime) | F5 | save (host/solo, in game, no menu open) |
| `shell_fullscreen` (runtime) | F11 | toggle fullscreen (saved in `display/window_mode`) |
| `ui_accept`, `ui_up/down/left/right`, `ui_focus_next/prev` | Enter/Space, arrows, Tab, pad A/D-pad | Godot defaults for menu navigation |
| `cam_*` | WASD/arrows, Q/E, +/-, middle mouse | camera (VIEW); disabled while a shell screen is open |

Esc order in game: (1) top shell screen `back()`, (2) nodes in group `ui_cancel_handler` with `consume_cancel() -> bool` (HUD: cancel a build tool, close the inspector ...), (3) open the pause menu. A HUD that handles Esc itself should do it in `_unhandled_input`, mark the event handled when it closed something, ignore input while `input_enabled` is false, and emit `menu_requested` when nothing was open (the shell's own handler then finds the pause menu already open or opens it).

The Gameplay setting `auto_accept_settlers` is sent to the simulation as the command `{type: "set_auto_accept", enabled}` through `Net.submit_command` on entering a game and whenever it changes. Shell actions are added at runtime by `Main.register_actions()`; reserved keys for later UI streams: `P` register, `M` world map, `Space` pause, `1-4` speed, `N` skip to morning, `B` build menu.

## 6. Preferences (`ShellPrefs`)

Stored in `user://settings.cfg` beside the sections `Settings` writes (`graphics`, `ai`, `player/name`); both sides load-modify-save so neither drops the other's keys.

| Section | Keys (defaults) | Read by |
|---|---|---|
| `audio` | `master` 0.5 (first start at half volume), `music` 0.5, `ambience` 0.8, `sfx` 0.8, `ui` 0.8 (linear 0..1, gain dB = 20 log10 v, 0 mutes), `mute_unfocused` true, `music_style` medieval | AUDIO (buses `Master`, `Music`, `Ambience`, `SFX`, `UI`; `ShellPrefs.apply_audio()` asks `Audio.apply_settings()` to re-apply, else sets the buses itself) |
| `gameplay` | `ui_scale` 1.0, `edge_pan` true, `auto_accept_settlers` false, `autosave_minutes` 5, `tutorial` true, `tips` true | HUD (settler cards, goal cards), VIEW (edge pan, applied by the shell to `camera_rig.edge_pan`) |
| `display` | `window_mode` windowed/borderless/fullscreen, `vsync` true, `fps_cap` 60 (choices 30 or 60; older saved values above 60 or 0 are clamped to 60 by `ShellPrefs.fps_cap()`), `screen` -1 (the monitor last used), `window_position`/`window_size` (Vector2i, last normal window), `window_maximized` true | shell |
| `player` | `color` index into `Session.COLORS` | NET (preferred colour) |
| `host` | `port` 24713, `max_players` 8, `upnp` true, `lan` true | shell |
| `join` | `last_address` | shell |

API: `ShellPrefs.get_value(section, key)`, `set_value(section, key, value)` (saves, notifies), `notifier.changed(section, key, value)`, `apply_audio()`, `apply_display()`, `apply_ui_scale(root)`, `restore_window()`, `remember_window()`, `move_to_screen(i)`.

**Window placement:** the game reopens on the monitor the player last used. `remember_window()` (on exit, through `shutdown()`) stores the current screen and, for a normal window, its position and size (maximized is remembered as such). `restore_window()` (first in `apply_all`, before `apply_display()` switches to borderless/fullscreen) moves the window to `pick_screen(saved, count, primary)` (the saved screen when it still exists, else the primary) and restores the saved size and position fitted to that screen's usable area (`fit_window_rect`: never larger than the screen, at least 960x540, fully on it). Headless runs skip both. Tests call `ShellPrefs.configure(false)` (memory only).

## 7. Hooks and contracts with other streams

**Node paths** (main.tscn): `/root/Main` (group `app_shell`), `/root/Main/WorldRoot` (valley view), `/root/Main/HudRoot` (CanvasLayer 10) `/Hud` (themed full-rect Control; on entering a game the first existing scene of `Main.HUD_SCENES` = `res://src/ui/game_ui.tscn`, `res://src/ui/hud/hud.tscn` is instanced here; its `menu_requested` signal opens the pause menu, and its `input_enabled` property is set false while a shell screen is open), `/root/Main/ShellLayer/ShellRoot` (layer 50: menus, dialogs), `/root/Main/OverlayLayer/OverlayRoot` (layer 90: loading, splash, toasts, banner).

**Main API:** signals `game_entered`, `game_exited`, `screen_opened(screen)`; `toast(text, kind)` (info/success/warning/error), `push_screen(screen)`, `top_screen()`, `is_menu_open()`, `open_settings(tab)`, `open_pause()`, `open_lobby()`, `open_load()`, `open_support()`, `show_message(title, text)`, `save_game()`, `leave_to_menu(save=true)`, `quit_game()`, `apply_graphics()`, `apply_prefs()`.

**SIM (Game, Save):** `Game.world`, `world_name`, `start_new_world(size, seed, mode, players, preset, name)`, `set_world(world, simulate)`, `load_saved(name)`, `save_current()`, `close_world()`, `set_speed(v)`, `speed`, `is_authority()`; `SimSetup.start_new_world(size, seed, mode, players, preset)` (pure; the shell runs it on a worker thread so the loading screen animates, then `Game.set_world`). Requested: `World.difficulty` (or `Game.difficulty`) honoured by the rules; `Save.world_info(name) -> {title, modified, mode, size, towns, people, tick}` (cheap, from a small header) so the load list need not decode whole worlds.

**VIEW (valley, Settings):** `valley.tscn` reads `Game.world` and follows `world_started`; the shell toggles `valley.camera_rig.input_enabled` while menus are open and sets `camera_rig.edge_pan`. Requested: `valley.apply_settings()` (re-read `Settings.graphics_params()` live) or listening to `Settings.graphics_changed`.

**NET (Net, Session):** as networking.md §12. The shell uses `start_solo`, `host`, `join`, `leave`, `start/stop_lan_discovery`, `lan_games`, `lan_listening`, `last_server`, `reason_text`, `is_online/is_host/is_client/is_reconnecting/reconnect_time_left`, `local_player_id`, `set_player_role`, `set_permission`, `kick`, `upnp_status`, `external_ip`, `active_port`, `max_players`, `server_name` and the signals listed in §2. Requested: use `ShellPrefs.get_value("player", "color")` as the preferred colour when registering the local player.

**AI:** `Ai.configure`, `list_models(probe)`, `check_connection()`, `status()`, `pause()`, `resume()`.

**AUDIO:** buses named `Master`, `Music`, `Ambience`, `SFX`; volumes from `ShellPrefs` section `audio`. UI sounds (hover, click, open, close) are welcome: hook `Main.screen_opened` and button signals.

## 9. Clean exit

Godot checks for leaks before scripts are unloaded, so static vars, running audio playbacks and script cycles show up as "ObjectDB instances leaked / resources still in use" on quit. When Main leaves the tree (quit button, window close, `--quit-after`, editor stop) it calls `AppCleanup.shutdown(root)`:
1. stops the Audio autoload's processing, stops every AudioStreamPlayer(2D/3D) and drops its stream, then waits a few audio mix periods (≥ 60 ms) so the audio thread releases the playbacks;
2. empties the static caches listed in `AppCleanup.STATICS` (SHELL theme/fonts/save info, HUD style/icons/data, VIEW kits/materials/models/catalog, NET codec plans, SIM catalogs); dictionaries and arrays are cleared in place, objects set to null; scripts never loaded are skipped;
3. `ShellPrefs.shutdown()` disconnects and drops the prefs notifier.

Streams adding a static cache of objects add its script path and var names to `AppCleanup.STATICS`. `test_ui_shell_exit.gd` boots the game headless in a child process (main menu, and `-- --quickstart` into a solo Valley with view, HUD and audio), quits with `--quit-after` and fails on any leak report or script error. `--quickstart` (user arg) skips the menu and starts a small solo world, also handy during development.

## 9b. HUD speed controls (stream SIM owns them)

`src/ui/hud/hud_top.gd` builds the speed row from `Game.SPEEDS`: Pause, 1×, 2×, 5×, 10× (keys Space, 1, 2, 3, 4), then **Lock speed** (padlock toggle; tooltip "Lock speed: keep this speed even when something happens") and **Skip to morning** (moon; key N; tooltip "Skip to morning (N): fast-forward to 07:00", disabled outside 20:00-05:00 with "Skip to morning works at night (20:00-05:00)"; pressed again while skipping it stops). While skipping the clock caption reads "Skipping to morning…" and the skip button stays pressed. An auto slow-down shows a toast with the reason ("Slowed down: settlers at the gate"; "Skip stopped: ..."), on clients too (from the mirrored clock). Clients see the host's speed, lock and skip state; every control is disabled with "Only the host can change the speed". The F1 help lists "1 2 3 4 Speed 1× 2× 5× 10×", "N Skip to morning" (simulation.md §2a).

## 10. In-game HUD: faith and miracles (stream UI-GAME)

Rules from [`faith_and_goals.md`](faith_and_goals.md) §1b and §3; files `src/ui/hud/powers_panel.gd`, `hud_top.gd`, `ui_data.gd`, `src/ui/inspector/inspector.gd`, `src/ui/build/build_tool.gd`.

**Faith versus the soft cap.** `GameUiData.summary()` carries `faith` (the local god's pool), `faith_cap` (`SimFaith.cap(w, god)`, synced as `World.faith_caps`) and `faith_income`. The income comes from one helper, `GameUiData.faith_income_per_day(w, god, town)`: prayer income only (goal rewards and other grants are not income); it uses SIM's `SimFaith.prayer_income_per_day(w, god)` when that exists, else the rolling `SimFaith.income_per_day`. The top bar's faith chip reads "420 / 950" with a thin bar under it and "Faith +35/day" as its caption; the Miracles panel header shows "Faith 420 / 950" with a wider bar. The bar is gold below 60 % of the cap, amber from 60 % (income slows) and berry from 80 % (faith fades); the chip turns to its warning style above 80 %. Tooltip (both places): pool, cap, income per day, then "Income slows above 60 % of the cap (%d) and faith above 80 % (%d) slowly fades. Spend it: it is worth more as a miracle than in the pool." and what raises the cap (believers, shrines, chapels, consecrated places).

**Powers palette.** The Powers tab lists the small miracles (3 columns) and, under a "Big works" heading, `power_bless_town` (Bless the town, target: a town), `power_consecrate` (Consecrate, target: a shrine, chapel, garden or fountain) and `power_convert` (Sermon in a rival town, target: a rival's town). The sermon button is hidden unless `World.mode == "rivals"`. Every button shows the **real price** from `SimPowers.cost()` for the selected town (bless field, gentle rain and mediate include the tier multiplier `powers.json tier_cost`): bless the town "6 per resident (min 80)" priced for the selected town, consecrate the cheapest candidate in the selected town (the rule "Shrine 120 · chapel 250 · holy site 400 faith" when none is usable), the sermon the cheapest rival town ("from 100 faith"). Tooltips: name, effect (with the live powers.json values), price rule, target, "Price now: ..." when it differs from the rule, and the reason when it can't be used.

**Disabled states.** A button is disabled with a readable reason (tooltip, and the cost line turns berry) when the power can't be used right now. The HUD validates a probe command against the replica (`SimEconCommands.validate`, pure) and maps the code:

| code | text |
|---|---|
| `tier_too_low_power` | "Needs a Village (Oakford is a Hamlet)" |
| `already_blessed` | "Oakford is already blessed (2 days left)" |
| `already_consecrated` | "Already consecrated" (every candidate) |
| `not_holy` | "Only a shrine, a chapel, a garden or a fountain can be consecrated" (a picked target) |
| (no candidate) | "Build a shrine, a chapel, a garden or a fountain to consecrate" |
| (no rival town) | "No rival town to preach in yet" |
| `not_rivals` | "Sermons only exist between rival gods" |
| `own_town` | "These people already follow you; preach in a rival's town" |
| `too_soon` | "You preached there recently (again in 20 hours)" |
| `not_enough_faith` | "Not enough faith (250 needed, you have 120)" |
| other | the simulation's reason text |

Bless the town checks the selected town; consecrate passes when any finished candidate in the selected town passes (otherwise the most useful failure: faith, then tier, then already consecrated); the sermon passes when any rival town passes. On a client without the NET permission "powers" every power is disabled with "The host has not allowed you to use miracles".

**Targeting.** Clicking a power starts BuildTool's power targeting (`target`: `site`, `field`, `tile`, `person`, `household`, `structure`, `holy` (shrine, chapel, garden, fountain) or `town` (the town whose radius holds the cursor; a 2x radius square is outlined, the sermon's 14-tile radius for `power_convert`)). Single-step powers carry a `check` callable: the hover tip shows the price for that target ("Click to use · 360 faith") or the mapped reason in berry, and a click on an invalid target shows the reason instead of sending. The command goes through `GameUi.submit` (Net on host and clients, NET permission "powers"): `{type: "power_bless_town", town}`, `{type: "power_consecrate", structure}`, `{type: "power_convert", town}` (plus the panel's `power`, `target_kind`, `target` fields, which the simulation ignores).

**Targeting a person from the register (miracle target).** Selecting a person (a register row, an inspector chip or a click in the world) makes them the Miracles panel's **target** (`PowersPanel.target_pid`; selecting a building, a household, a town or nothing clears it; a dead or departed person drops out). The register's People rows carry a sparkle button (in the Name cell) and the person inspector a **Miracles** button: both select the person and open the panel with them as the target (`PowersPanel.open_for(pid)`). Opening the panel closes the register and the world map so it is never hidden behind them. With a target the panel shows a chip under the faith bar (portrait, name, "Miracles act on them") with **✕**, which drops the target so the powers pick on the map again (the explicit "pick on the map" path; the selection itself stays). Person and household powers (heal, inspire, smite, nudge hearts, mediate, command, lift a person; provide uses the person's household) get the target's portrait in the button's corner and are checked against that person (`MiracleTargets.check`, a pure helper on the replica that builds the real commands and validates them with `PowersPanel.check_command`): a click casts on them at once, no map click. A power that does not apply is disabled with a short reason in its tooltip ("Already married", "Too young to court", "Nobody in Oakford is free to court", "No feud", "No workplace in Oakford yet", "Children and babies can't work", plus the mapped faith and simulation reasons). The other powers (fields, sites, places, buildings, big works) keep their map or panel targeting and say so in the tooltip ("Picks a target on the map"). Without a target everything works as before (map picking), and a person picked on the map continues into the same second-target choice below.

**Second targets come from a list.** `MiracleTargets.second_options(w, power, person)` lists the choices, each validated as the full command (disabled entries carry the simulation's reason); **one valid choice is used at once, several open a chooser, none disables the power with the reason**. The chooser is a `PopupMenu` next to the power button (`PowersPanel.choice_title`, `choice_options`, `choose(index)`; keyboard: arrows, Enter, Esc): a header ("Nudge hearts: a match for Anna", in wood brown), one row per choice with a portrait or building icon, the reason as a disabled row's tooltip, and a last row "Pick on the map…" that falls back to the old map pick.
- **Nudge hearts** (`{person, other}`): partners who could actually marry the target under the simulation's courtship rules (`SimSocial.can_court` for both, not `SimSocial.are_kin`, same town; the target must be free to court too, else "Already married", "Too young to court", "Too old to court", "Leaving the valley"). Sorted by mutual affection (both directions averaged), then name. Row: "Ben Miller, 26 · Miller family · Also looking · Fond of each other (32)"; the hint is "Sweet on Anna" (their crush, `SimSocial.crush_of`, is the target), "Courting Anna", "Also looking" (no crush yet) or "Fond of someone else".
- **Mediate feud** (`{feud, person, other}`): the feuds of the target's household (`SimSocial.feuds_of`). One feud is mediated at once (the other household's representative, its eldest adult, fills `other`); several open the chooser ("The Smiths · over an insult · heat 62"); none disables Mediate with "No feud". Low trust shows as the disabled reason ("They don't trust you enough to listen").
- **Command** (`{person, workplace}`): the finished workplaces of the target's town (`SimTowns.index(...)["workplaces"]`) other than their current one, open slots first: "Bakery · 1 of 2 jobs free" or "Smithy · full (2/2), someone is let go". A target who can't work is disabled with the simulation's reason.
- **Lift a person** and **Lift and move** still pick the place (a tile) on the map.

**Register filters.** The People tab adds the quick filters **Single** (`SimSocial.can_court`: who could be matched with Nudge hearts) and **Feuding** (the household is in a feud: who Mediate can help).

Tests: `tests/godot/test_ui_miracle_targets.gd` (target follows the selection and the chip clears it, open_for from the register and the inspector, applicable powers marked and cast without the map, Provide on the household, the nudge partner list against the courtship rules and its order, mediate with 0 / 1 / 2 feuds, command workplaces, the one / several / none rule, disabled reasons, the chooser's rows and the map fallback, register filters).

**Prayers tab: Answer opens the miracle.** The Prayers tab lists the open prayers of the selected town, most urgent first, then the soonest to expire (`PowersPanel.petitions`). Each row: portrait, name, the prayer in quotes (the AI's wording from `Ai.petition_cached` when there is one, else the SIM's text), "Waits N more hours", and the buttons **Show**, **Answer** and **Decline**. **Answer** builds the matching miracle with its targets filled in (`MiracleTargets.petition_plan(w, player, town, petition)`, pure): the petitioner becomes the miracle target (the chip), the Powers tab opens and a confirmation popup (the same `PopupMenu` as the second-target chooser) shows "Answer Ada's prayer: Nudge hearts" with the suggested option first ("Ada and Ben · 20 faith"), the other valid options under it (other partners, feuds, workplaces) and "Pick on the map…". Nothing is cast until the player picks an entry (Enter on the first one); the price and rules are the power's own and the command carries `petition` so this prayer is the one answered. Kinds answered by building (home, bigger home, water) show "Answered by building: a home with free beds" instead of Answer. When the plan is not possible right now (not enough faith, low trust, nobody to match) Answer is disabled with the reason as tooltip. The tab also shows the last answered or ignored prayers of the day greyed, with the villager's reaction line ("Thank you, I will not forget this.").

**Prayer cards.** A `petition` card waits in the card queue with the prayers priority (2, after danger, before big news; `petition_answered` too, `goal_fulfilled` with big news). Its **Answer** does what the Prayers row does (`PowersPanel.answer_prayer`, the petitioner's newest open prayer, `EventCards.prayer_of`), disabled with the reason when it can't be answered by a miracle; a merged card ("3 new prayers") has **See prayers**, which opens the Prayers tab.

**Event cards.** `petition_answered` uses the card art `prayer_answered`, `goal_fulfilled` and `goal_given_up` the art `life_goal` (`assets/art/cards/<id>.png`); while those files are missing the card falls back to `petition` and `festival` art (`EventFeed.ART_FALLBACK`).

**Character.** The inspector's trait words are `SimLife.traits_for(temperament, stage)` (`Inspector.shown_traits`): none while `SimLife.traits_shown(stage)` is 0 (babies), never the raw temperament; the temperament line ("Hard-working, Calm") lists at most as many leanings as the stage shows.

**Inspector.** A consecrated structure says so in its subtitle ("Finished · Consecrated", or "Holy site" for a garden or fountain) and in its Status section ("Prayers here count double", holy sites "Faith reaches 12 tiles, +10 beauty"). Finished shrines, chapels, gardens and fountains that are not consecrated get a "Consecrate (N faith)" button, disabled with the mapped reason. The town inspector's Overview shows "Blessed season: 2 days left" while `Town.stats.blessed_until` is ahead (hours below one day), the top bar's town tooltip adds the same line and its tier caption ends with " · Blessed".

Tests: `tests/godot/test_ui_faith.gd` (palette entries and visibility per mode, prices from `SimPowers.cost` with the tier multiplier, every mapped reason, cap display text and bar levels, inspector marks, a bless-the-town and consecrate command sent through the panel).

## 11. Co-op: trade, deposits, valley (economy.md §6b)

**Trade window** (`src/ui/hud/trade_window.gd`, `TradeWindow`, a `UiWindow` like the register; key `K` (`T` is Research), a "Trade" button in the bottom-right quick bar (hidden on narrow screens, where the build bar needs the room), also from the world map). Sections (tabs as `TabPill`s):
- **Offers:** a composer ("Offer from <my town> to <town>: give [amount] [good] for [amount] [good|coins]", gift when the price is 0) validated live against the replica (`SimDeals.check_offer`, the simulation's reason under it); lists of offers to my towns (Accept / Decline, disabled with the reason when unfunded) and from my towns (Cancel). Every row: icon `trade_offer`, the towns and their gods' colours, "40 bricks for 10 steel", expiry ("2 days left").
- **Contracts:** a composer ("Send 20 food every 5 days for 30 coins", supplier and buyer) and the list (proposed: Accept / Cancel; active: next delivery, done/missed, Cancel), icon `contract`.
- **Caravans:** every caravan on the road with what it carries, from, to and the arrival time; clicking one focuses the camera on it.
- **Towns:** every town with its god (colour, "you"), stage, population, deposits (rich/poor icons), linked or not ("12 tiles by road", "no road yet"), and for touching linked towns "Merge…" (a dialog for the name; incoming proposals Accept / Decline).
- **Valley:** the valley stage, each active town's stage, and the Great Work's parts (who has contributed, who is still missing).
Goods use `GameUiData.GOOD_NAMES` and `UiIcons` (fallback glyphs when `assets/icons/<id>.png` is missing); amounts are steppers (1..999). The window works the same on hosts and clients (commands through `GameUi.submit`; NET permission `spend`, else every button is disabled with "The host has not allowed you to spend").

**Deposits on the map.** Overlay "Deposits" in the overlay bar (`overlay_grids.gd`): every deposit patch as a tinted disc (clay ochre, ore rust, coal charcoal, sand pale yellow, fertile green, river power blue; rich solid, poor hatched) with its icon. The world map draws small deposit markers per site and lists a site's deposits ("Rich: clay, ore · Poor: sand, coal · None: fertile, river power") in the founding dialogs and in a site's tooltip. The build ghost of a chain building shows `needs_clay` etc. as its reason.

**Cross-town people.** The register's People and Households tabs show all towns' people when "All towns" is picked and add the town in a column; the family tree shows relatives in other towns with their town under the name; the inspector lists the partner's or parents' town when it differs. Nudge hearts lists singles of linked towns, the town shown in the row ("Ben Miller, 26 · of Oakford · ...").

**Buildings.** The inspector of a service building that can be shared shows "Shared with neighbours" (a toggle, `set_sharing`) and the towns it serves; a site of another town shows "Send materials…" (`contribute`), and contributions ("Oakford sent 30 stone") in its Status.

Tests: `tests/godot/test_ui_coop_people.gd` (nudge partners from a linked town, register, family tree and inspector naming other towns, the sharing toggle, Send materials, the deposits overlay and key, world map deposit texts, valley stage, Trade button) and `tests/godot/test_ui_coop.gd` (trade window builds for host and client, composer validation texts, accept/decline/cancel commands, contract rows, caravans list, towns tab with deposits and merge, valley tab; overlay legend; nudge partners from a linked town).

## 12. Living villagers: life goals and bubbles (stream AILIFE)

**Life goals in the register and the inspector.** The register's People tab has a **Dream** column (`PeopleTab.Col.GOAL`, sortable): the goal's short text ("To marry", "A home of their own", "Make peace with the Smiths"), "Deciding…" while an offer is pending, empty otherwise; its tooltip gives the long text, how long they have held it and the last fulfilled or abandoned dream. The person inspector shows a **Dream** section under Happiness: the goal text with a small progress hint (`GameUiData.goal_hint`: "Courting Ben", "Wants the free slot at the bakery", "The Smiths' feud: heat 40") and the last outcome ("Day 12: dream came true: married Ben"). Text comes from `SimLifeGoals.text(w, p)` and `SimLifeGoals.hint(w, p)` so the register, inspector, AI prompts and fallbacks agree.

**Bubbles on the map** (`src/view/valley_bubbles.gd`, `ValleyBubbles`; selection in `src/view/bubble_picker.gd`, `BubblePicker`, pure). Short speech bubbles above villagers for things that actually happen, read from the (replica) world so clients see them too:

| kind | source | template examples |
|---|---|---|
| `chat` / `gossip` / `flirt` / `grumble` | two awake people outdoors within 2.5 tiles, both socializing, resting, praying, playing or at a festival; flirt when both may court and like each other (>= `social.crush_affection`), grumble when one resents the other (rival), gossip when they are friends | "Lovely evening, isn't it?" / "Did you hear about the Smiths?" / "You have a nice smile, Ben." / "Mind your own business." |
| `insult`, `feud` | events `insult`, `feud_started` | "Fool!" / "The Smiths will pay for this." |
| `miracle` | events `miracle`, `nudge`, `smite`, `feud_ended` (the people named, else the nearest awake person within 12 tiles of the event's tile) | "Did you see that light?" |
| `prayer`, `thanks`, `sigh` | events `petition`, `petition_answered`, `petition_expired` | the prayer / thanks / sigh line |
| `dream` | events `goal_fulfilled` | "I can hardly believe it!" |
| `newborn` | event `birth` (mother and father) | "Look at those tiny hands!" |

Rules (`BubblePicker`): events younger than 2 game hours, on screen (in the camera frustum), within 70 m of the camera; at most `max_visible` (3) bubbles at once, one per person, a person speaks again after 25 s (real time), a new bubble at most every 1.5 s; events beat chats, newer and nearer first, the selected villager always wins a slot. A bubble lives 5 s (longer lines up to 7 s), fades in and out over 0.35 s and fades with distance from 40 m. Lines are cut to 90 characters. The text is the AI's cached line when the host has one (`Ai.bubble_line`, ai.md §12.3), else the template; clients use templates. Drawing: a `CanvasLayer` (layer 1, under the HUD on layer 10) with rounded parchment panels and a small tail; text is wrapped by hand at about 30 characters a line (no autowrap: pooled autowrap labels measured a stale width and grew into tall empty boxes) and each bubble is kept inside the screen; it is positioned each frame from the villager's head (`Camera3D.unproject_position`), so the per-frame cost is a handful of label moves; selection runs every 0.25 s. Setting: **Show speech bubbles above villagers** (Settings → Gameplay, `ShellPrefs gameplay.bubbles`, on by default) hides them all.

Tests: `tests/godot/test_ui_prayers.gd` (Answer builds the matching prefilled command per kind, confirm sends it, the prayer closes with a reaction, deed kinds, disabled reasons), `tests/godot/test_ui_life_goals.gd` (register column, inspector section), `tests/godot/test_view_bubbles.gd` (picker: sources, cap, one per person, cooldown, distance and frustum limits, events before chats, the setting; the node draws at most the cap, keeps bubbles small and on screen, and costs < 0.5 ms per frame with 60 villagers; line wrapping).

## 8. Tests and screenshots

Headless (`AREAS ["ui"]`): `test_ui_shell_theme.gd` (theme loads, variations, baked == built, fonts/textures, contrast, nine-patch tiling, widgets), `test_ui_shell_screens.gd` (every screen builds with fakes and with no services, main boots to the menu with all hook nodes), `test_ui_shell_flows.gd` (new-world options and validation, address parsing (= Net), join/password flow, LAN list, settings and prefs round trip on disk, saves list and delete, Continue, lobby, sessions started by the app, Esc/pause, save and leave). Fakes: `test_ui_shell_fakes.gd`. `test_ui_small_screens.gd`: readable text at 1280x720 to 3840x2160, the top bar folding to fit and unfolding, the bottom bars and build bar on narrow screens, windows growing left, toasts below window and dialog title bars, the register's tabs and filter pills, the shell's toasts below the HUD's, repeated toasts counted. `test_ui_game_logic.gd` (cards): one news card at a time and decisions beside it, the gap between cards, merged batches ("3 children were born"), priority order, the capped queue losing nothing. `test_ui_mpstart.gd`: waiting banner and lobby Start, the Players panel for host and client (status, Go to their town, host-only controls, pause and continue) and the Players pause entry, New World size versus max players. `test_ui_support.gd`: the Support items exist with a valid URL from links.json and are hidden when both entries are empty or invalid, the shop item is preferred over the developer page and the page used when the item is empty, the dialog's texts, Open Ko-fi calls the recorder with the URL from data (never `OS.shell_open`), invalid URLs are refused, Esc/Not now open nothing, `Main.open_support()`, and nothing is written to the user data folder.

Screenshots (GPU lock, README §5): `godot --path godot --resolution 1920x1080 res://src/ui/shell/dev/capture_screens.tscn -- out=docs/screenshots/ui [only=menu,new,join,load,settings,loading,pause,lobby,splash]` -> `docs/screenshots/ui/*.jpg` (1920 wide). Menu/loading art comes from `res://assets/art/` (ASSETS); without it the backdrop paints a stylised sunset valley.

## 13. Stages, research, landmarks and homes (stream progression)

Rules in simulation.md §14, faith_and_goals.md §5, economy.md §3a-3b.

- **Stage progress (HUD top, town box).** "Market town · 62% to Town" with the gold bar (`GameUiData.tier_checklist` -> `SimGoals.tier_progress`, ten stage names in `GameUiData.TIER_NAMES`); at the highest stage of this version the bar hides. The tooltip and the goals panel (G, "TO BECOME A TOWN") list every requirement with have / need: people, housed, food, happiness, buildings and the landmark ("Built" / "Missing"), research ("Known" / "Not yet"), coverage ("62% / 80%"), home levels. The crown tint warms with the stage.
- **Research (T, `ResearchWindow`, `src/ui/hud/research_window.gd`).** A small button next to the stage bar shows the current research and its percentage ("!" when nothing is chosen); T or the button opens the window: knowledge per day (tooltip: the sources), the tech being researched with progress and days left, then the techs of every stage reached plus the next stage's (locked, "Opens when ... becomes a ..."). Each row: name, "needed for the next stage" (berry) for required techs, text, what it unlocks, cost in knowledge (and coins once the market runs), state (Known / Researching n% / Research button with the reason as tooltip when it can't start). The button sends `research {town, tech}`.
- **Landmark bonus (`LandmarkChoice`, `src/ui/hud/landmark_choice.gd`).** A modal with three cards (economy, people, faith: icon `landmark_bonus_<kind>`, name, text, Choose / Chosen / Change (300 faith)). It opens once per session for every finished landmark of the town in view whose bonus is still open, from the `landmark_done` event card ("Choose a bonus"), and from the landmark's inspector panel (Landmark section: chosen bonus, Choose / Change). Sends `choose_landmark_bonus`.
- **Build bar.** New tab Landmarks. Items are grouped by stage with a small gold stage label before each group (Camp, Hamlet, ...); buildings of later updates (`coming_later`) are hidden. Locked items stay visible (greyed, chain icon) and the tooltip says what unlocks them: the stage ("unlocks when X becomes a town") or the research ("needs research: Brick kilns (open Research, T)"), plus the next stage's missing requirements. Homes describe their level and capacity; landmarks their phases.
- **Inspector.** Homes: "Cottage, level 1", beds / households, and a "Grow this home" section: the next level's checklist (stage, research, services nearby, materials, goods), an Upgrade button (also the U tool; tooltip of the U tool names the reason when it can't), the town's "Auto-upgrade homes" checkbox (`set_policy auto_upgrade_homes`), and one "Join into a double cottage: 10 beds, 2 households" button per neighbour that forms a rectangle (`join_homes`, preview from `SimHomes.join_preview`). Landmarks: phase in the construction status ("phase 2 of 3: Raise the stones"), the bonus section. Chain buildings: the intermediates of their chain ("Clay: 12 in the chain", "Each unit takes 2 clay, 1 wood") and "Closed" while upkeep is unpaid.
- **Materials.** HUD chips Goods (from the market town or when in stock) and Bricks (from the town stage or when in stock) next to wood, stone and tools; intermediates never show there.
- **Events and cards.** `tier_up` cards use `art/cards/stage_up_<era>.png` when present (else the tier-up card); `landmark_done` (art `landmark_done`, else tier-up), `research_done`, `upkeep_unpaid`, `homes_joined` cards with short flavour lines; phases, upgrades and paid upkeep go to the chronicle only. Alerts: "Treasury can't pay the upkeep" (danger), "Choose the lasting bonus of the ..." (info).
- **Icons.** Painted icons from the GPU queue (`icons/<id>.png`: new buildings, landmarks, goods, `knowledge_book`, `research`, `upgrade_home`, `join_homes`, `landmark_bonus_*`) are picked up automatically; until then `UiIcons.BUILDING_GLYPH` maps every new id to a glyph.
- **Tutorial.** The village chapters run at the market town stage (markets, festivals, policies); texts speak of stages.
