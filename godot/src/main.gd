extends Node
## GENESIS app shell (docs/specs/ui.md): splash -> main menu -> loading ->
## game (valley view + HUD) with the pause menu, dialogs, toasts and
## connection banners on top. Owns the app flow; the world itself belongs to
## Game (SIM), the session to Net/Session (NET), the 3D view to VIEW.
##
## Hooks for other streams (exact paths):
##   /root/Main/WorldRoot              the valley view is instanced here
##   /root/Main/HudRoot/Hud            HUD controls go here (themed, full rect);
##                                     the first of HUD_SCENES that exists is instanced
##                                     here on entering a game; its `menu_requested`
##                                     signal opens the pause menu and its
##                                     `input_enabled` is false while a menu is open
##   /root/Main/ShellLayer/ShellRoot   menus and dialogs (stack, Esc = back)
##   /root/Main/OverlayLayer/OverlayRoot  loading screen, toasts, banners
##   signals game_entered / game_exited; group "app_shell" holds this node
##   Main.toast(text, kind), open_settings(tab), open_pause(), open_lobby(), open_support(),
##   push_screen(screen), save_game(), leave_to_menu(), is_menu_open(),
##   go_to_town(town_id) (Players panel: close the menus, look at a town)
##   Nodes in group "ui_cancel_handler" with consume_cancel() -> bool get Esc
##   first while in game (e.g. cancel a build tool before the pause menu opens).

signal game_entered
signal game_exited
signal screen_opened(screen: ShellScreen)

enum State { BOOT, SPLASH, MENU, LOADING, GAME }

const VALLEY_SCENE := "res://src/view/valley.tscn"
const HUD_SCENES: Array[String] = ["res://src/ui/game_ui.tscn", "res://src/ui/hud/hud.tscn"]
const SETUP_SCRIPT := "res://src/sim/setup.gd"
## Expected world generation time per size (ms), for the loading bar.
const GEN_MS := {192: 1500.0, 384: 5000.0, 512: 9000.0}
const GEN_STEPS := [
	[0.0, "Shaping hills and rivers ..."],
	[0.3, "Planting forests and meadows ..."],
	[0.55, "Laying old trails between the valleys ..."],
	[0.75, "Choosing sites for towns ..."],
	[0.9, "The wagon sets out ..."],
]

## Scenes (tests clear these to keep runs light).
@export var valley_scene := VALLEY_SCENE
@export var hud_scenes: Array[String] = HUD_SCENES.duplicate()
@export var splash_enabled := true
@export var threaded_worldgen := true
## Empty static caches when Main leaves the tree (app exit), so Godot's exit
## leak report stays clean. Tests that mount Main switch it off.
@export var release_caches_on_exit := true

var state: State = State.BOOT
var world_root: Node
var hud_root: CanvasLayer
var hud: Control
var shell_root: Control
var overlay_root: Control
var toasts: ToastStack
var valley: Node = null
var hud_instance: Node = null
var menu: MainMenu = null
var loading: LoadingScreen = null
var stack: Array[ShellScreen] = []
var busy := false
## Seconds until the next autosave (in game, host/solo only).
var autosave_left := 0.0
var _speed_before_pause := -1
var _leaving := false
var _hooked: Array = []
var _server_mode := false


func _ready() -> void:
	add_to_group("app_shell")
	_server_mode = _args().has("--server")
	_ensure_layers()
	if _server_mode:
		state = State.GAME   # dedicated server: no UI, Net drives everything
		return
	get_tree().set_auto_accept_quit(false)
	ShellPrefs.ensure_loaded()
	ShellPrefs.apply_all(get_tree().root)
	register_actions()
	toasts = ToastStack.new()
	toasts.name = "Toasts"
	overlay_root.add_child(toasts)
	_connect_services()
	if _args().has("--quickstart"):
		quickstart()
	elif splash_enabled and DisplayServer.get_name() != "headless" and not _args().has("--skip-splash"):
		show_splash()
	else:
		show_menu()


func _exit_tree() -> void:
	for h in _hooked:
		if is_instance_valid(h[0]) and (h[0] as Object).is_connected(h[1], h[2]):
			(h[0] as Object).disconnect(h[1], h[2])
	_hooked.clear()
	if ShellPrefs.notifier != null and ShellPrefs.notifier.changed.is_connected(_on_pref_changed):
		ShellPrefs.notifier.changed.disconnect(_on_pref_changed)
	if release_caches_on_exit:
		AppCleanup.shutdown(get_tree().root if is_inside_tree() else null)


static func _args() -> PackedStringArray:
	var a := OS.get_cmdline_args()
	a.append_array(OS.get_cmdline_user_args())
	return a


## Runtime input actions of the shell (docs/specs/ui.md §5).
static func register_actions() -> void:
	var defs := {
		"shell_menu": [JOY_BUTTON_START],
		"shell_quicksave": [KEY_F5],
		"shell_fullscreen": [KEY_F11],
	}
	for a in defs:
		if InputMap.has_action(a):
			continue
		InputMap.add_action(a)
		for code in defs[a]:
			if a == "shell_menu":
				var jb := InputEventJoypadButton.new()
				jb.button_index = code
				InputMap.action_add_event(a, jb)
			else:
				var k := InputEventKey.new()
				k.physical_keycode = code
				InputMap.action_add_event(a, k)


func _ensure_layers() -> void:
	var th := GenesisTheme.get_theme()
	world_root = get_node_or_null("WorldRoot")
	if world_root == null:
		world_root = Node.new()
		world_root.name = "WorldRoot"
		add_child(world_root)
	hud_root = get_node_or_null("HudRoot")
	if hud_root == null:
		hud_root = CanvasLayer.new()
		hud_root.name = "HudRoot"
		hud_root.layer = 10
		add_child(hud_root)
	hud = hud_root.get_node_or_null("Hud")
	if hud == null:
		hud = _full_rect("Hud")
		hud_root.add_child(hud)
	shell_root = _layer_root("ShellLayer", "ShellRoot", 50)
	overlay_root = _layer_root("OverlayLayer", "OverlayRoot", 90)
	for c in [hud, shell_root, overlay_root]:
		(c as Control).theme = th
		(c as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.visible = false


func _layer_root(layer_name: String, root_name: String, layer: int) -> Control:
	var l := get_node_or_null(layer_name) as CanvasLayer
	if l == null:
		l = CanvasLayer.new()
		l.name = layer_name
		l.layer = layer
		add_child(l)
	var r := l.get_node_or_null(root_name) as Control
	if r == null:
		r = _full_rect(root_name)
		l.add_child(r)
	return r


static func _full_rect(n: String) -> Control:
	var c := Control.new()
	c.name = n
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


func _hook(node: Node, sig: String, cb: Callable) -> void:
	if node == null or not node.has_signal(sig) or node.is_connected(sig, cb):
		return
	node.connect(sig, cb)
	_hooked.append([node, sig, cb])


func _connect_services() -> void:
	var net := ShellApi.net()
	_hook(net, "world_received", _on_world_received)
	_hook(net, "connection_lost", _on_connection_lost)
	_hook(net, "reconnected", _on_reconnected)
	_hook(net, "disconnected", _on_disconnected)
	_hook(net, "player_joined", _on_player_joined)
	_hook(net, "player_left", _on_player_left)
	_hook(net, "upnp_status_changed", _on_upnp_status)
	if ShellPrefs.notifier != null:
		ShellPrefs.notifier.changed.connect(_on_pref_changed)


# --- screens --------------------------------------------------------------------------

func top_screen() -> ShellScreen:
	for i in range(stack.size() - 1, -1, -1):
		var s := stack[i]
		if is_instance_valid(s) and not s.is_closing():
			return s
	return null


func is_menu_open() -> bool:
	return top_screen() != null


## Shows a screen on top of the others. Returns it for chaining.
func push_screen(s: ShellScreen, parent: Control = null) -> ShellScreen:
	s.app = self
	stack.append(s)
	s.closed.connect(_on_screen_closed.bind(s))
	(parent if parent != null else shell_root).add_child(s)
	if s is ShellDialog:
		ShellApi.call_on("Audio", "play_ui", ["ui_open"])
	_update_game_input()
	screen_opened.emit(s)
	return s


func _on_screen_closed(s: ShellScreen) -> void:
	stack.erase(s)
	if s is ShellDialog:
		ShellApi.call_on("Audio", "play_ui", ["ui_close"])
	_update_game_input()
	var top := top_screen()
	if top != null:
		top.focus_default.call_deferred()


func close_all_screens() -> void:
	for s in stack.duplicate():
		if is_instance_valid(s) and s != menu:
			s.close()


## Camera, HUD and world input only while no menu is open.
func _update_game_input() -> void:
	var free_input := top_screen() == null
	if hud_instance != null and is_instance_valid(hud_instance) and "input_enabled" in hud_instance:
		hud_instance.set("input_enabled", free_input)
	if valley == null or not is_instance_valid(valley):
		return
	var rig: Variant = valley.get("camera_rig")
	if rig is Object and "input_enabled" in rig:
		(rig as Object).set("input_enabled", free_input)


func show_splash() -> void:
	state = State.SPLASH
	var s := SplashScreen.new()
	s.finished.connect(show_menu, CONNECT_ONE_SHOT)
	push_screen(s, overlay_root)


func show_menu() -> void:
	state = State.MENU
	hud.visible = false
	if menu != null and is_instance_valid(menu) and not menu.is_closing():
		menu.refresh()
		menu.focus_default()
		return
	menu = MainMenu.new()
	menu.action.connect(_on_menu_action)
	push_screen(menu)


func refresh_menu() -> void:
	if menu != null and is_instance_valid(menu):
		menu.refresh()


func _on_menu_action(id: String) -> void:
	match id:
		"continue":
			continue_last()
		"new":
			open_new_world()
		"tutorial":
			TutorialLauncher.open_menu(self)
		"load":
			open_load()
		"join":
			open_join()
		"settings":
			open_settings()
		"support":
			open_support()
		"quit":
			quit_game()


## The voluntary Ko-fi dialog (docs/specs/ui.md §2.10). Only on the player's
## request; null on a dedicated server or without a valid Ko-fi URL.
func open_support() -> SupportDialog:
	if _server_mode or not ShellLinks.has_kofi():
		return null
	if top_screen() is SupportDialog:
		return top_screen() as SupportDialog
	var d := SupportDialog.new()
	push_screen(d)
	return d


func open_new_world() -> NewWorldDialog:
	var d := NewWorldDialog.new()
	d.start_requested.connect(func(opts: Dictionary) -> void: start_new_world(opts))
	push_screen(d)
	return d


func open_join() -> JoinDialog:
	var d := JoinDialog.new()
	push_screen(d)
	return d


func open_load() -> LoadDialog:
	var d := LoadDialog.new()
	d.load_requested.connect(func(n: String, host: bool) -> void: load_world(n, host))
	push_screen(d)
	return d


func open_settings(tab: String = "graphics") -> SettingsDialog:
	var d := SettingsDialog.new()
	d.current_tab = tab
	push_screen(d)
	return d


func open_lobby() -> LobbyPanel:
	var d := LobbyPanel.new()
	push_screen(d)
	return d


## Players panel "Go to their town": closes the menus, selects the town in
## the HUD and moves the camera there. False when not in game or no such town.
func go_to_town(town_id: int) -> bool:
	var w := ShellApi.world()
	if state != State.GAME or w == null or not ("towns" in w) or not (w.get("towns") as Dictionary).has(town_id):
		return false
	close_all_screens()
	var hud_node := hud_instance
	if hud_node == null or not is_instance_valid(hud_node):
		return false
	if hud_node.has_method("set_town"):
		hud_node.call("set_town", town_id)
	if hud_node.has_method("focus_tile"):
		var t: Object = (w.get("towns") as Dictionary)[town_id]
		hud_node.call("focus_tile", Vector2(t.get("center") as Vector2i))
	return true


func open_pause() -> PauseMenu:
	if state != State.GAME:
		return null
	var top := top_screen()
	if top is PauseMenu:
		return top
	var p := PauseMenu.new()
	var online := bool(ShellApi.call_on("Net", "is_online", [], false))
	p.online = online
	p.hosting = ShellApi.is_host_online()
	p.can_save = ShellApi.is_authority()
	p.world_title = _world_title()
	var w := ShellApi.world()
	if w != null and "tick" in w:
		p.world_caption = UiKit.game_date(int(w.get("tick"))) + ("  ·  " + tr("online") if online else "  ·  " + tr("paused"))
	p.action.connect(_on_pause_action.bind(p))
	p.closed.connect(_resume_after_pause)
	if not online and ShellApi.is_authority():
		_pause_world()
	push_screen(p)
	return p


func _on_pause_action(id: String, p: PauseMenu) -> void:
	match id:
		"resume":
			p.close()
		"save":
			save_game()
		"load":
			open_load()
		"players":
			open_lobby()
		"settings":
			open_settings()
		"support":
			open_support()
		"menu":
			var d: MessageDialog = MessageDialog.new().as_confirm(tr("Leave this world?"),
					tr("Your valley is saved and will be waiting for you.") if ShellApi.is_authority()
					else tr("You can join again any time."), tr("Leave"))
			d.answered.connect(func(a: String) -> void:
				if a == "ok":
					leave_to_menu())
			push_screen(d)
		"quit":
			var q: MessageDialog = MessageDialog.new().as_confirm(tr("Quit GENESIS?"),
					tr("Your valley is saved before the game closes.") if ShellApi.is_authority() else "", tr("Quit"), true)
			q.answered.connect(func(a: String) -> void:
				if a == "ok":
					quit_game())
			push_screen(q)


func _pause_world() -> void:
	var g := ShellApi.game()
	if g == null or not ("speed" in g) or not g.has_method("set_speed"):
		return
	if _speed_before_pause < 0:
		_speed_before_pause = int(g.get("speed"))
	g.call("set_speed", 0)


func _resume_after_pause() -> void:
	var g := ShellApi.game()
	if _speed_before_pause >= 0 and g != null and g.has_method("set_speed"):
		g.call("set_speed", maxi(_speed_before_pause, 1) if _speed_before_pause > 0 else 1)
	_speed_before_pause = -1


func show_message(title: String, text: String) -> MessageDialog:
	var d: MessageDialog = MessageDialog.new().as_info(title, text)
	push_screen(d)
	return d


func toast(text: String, kind: String = "info") -> void:
	if toasts != null:
		toasts.toast(text, kind)


# --- input ---------------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if _server_mode:
		return
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("shell_menu"):
		if handle_back():
			get_viewport().set_input_as_handled()
	elif event.is_action_pressed("shell_quicksave") and state == State.GAME and top_screen() == null:
		save_game()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("shell_fullscreen"):
		toggle_fullscreen()
		get_viewport().set_input_as_handled()


func toggle_fullscreen() -> void:
	var full := str(ShellPrefs.get_value("display", "window_mode")) != "windowed"
	ShellPrefs.set_value("display", "window_mode", "windowed" if full else "fullscreen")
	ShellPrefs.apply_display()


## Esc / B / Start: the top screen goes back; in game with nothing open, HUD
## cancel handlers go first, then the pause menu opens.
func handle_back() -> bool:
	var top := top_screen()
	if top != null:
		return top.back()
	if state == State.GAME:
		for n in get_tree().get_nodes_in_group("ui_cancel_handler"):
			if n.has_method("consume_cancel") and bool(n.call("consume_cancel")):
				return true
		open_pause()
		return true
	return false


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_CLOSE_REQUEST:
			if not _server_mode:
				quit_game()
		NOTIFICATION_APPLICATION_FOCUS_OUT:
			if bool(ShellPrefs.get_value("audio", "mute_unfocused")) and DisplayServer.get_name() != "headless":
				AudioServer.set_bus_mute(0, true)
		NOTIFICATION_APPLICATION_FOCUS_IN:
			ShellPrefs.apply_audio()


func _process(delta: float) -> void:
	if state != State.GAME or _server_mode:
		return
	var minutes := int(ShellPrefs.get_value("gameplay", "autosave_minutes"))
	if minutes > 0 and ShellApi.is_authority() and ShellApi.has_world():
		autosave_left -= delta
		if autosave_left <= 0.0:
			autosave_left = minutes * 60.0
			if int(ShellApi.call_on("Game", "save_current", [], ERR_UNAVAILABLE)) == OK:
				toast(tr("Autosaved"), "success")
				refresh_menu()
	if toasts != null and toasts.banner_visible() and bool(ShellApi.call_on("Net", "is_reconnecting", [], false)):
		toasts.show_banner(_reconnect_text(), tr("Leave"), leave_to_menu.bind(false))


# --- world flow ----------------------------------------------------------------------

func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func show_loading(title: String, caption: String) -> LoadingScreen:
	if loading != null and is_instance_valid(loading) and not loading.is_closing():
		loading.set_heading(title, caption)
		return loading
	state = State.LOADING
	loading = LoadingScreen.new()
	loading.set_heading(title, caption)
	push_screen(loading, overlay_root)
	return loading


func _close_loading() -> void:
	if loading != null and is_instance_valid(loading):
		loading.finish()
	loading = null


static func mode_caption(mode: String, size: int = 0) -> String:
	var parts := PackedStringArray()
	parts.append(TranslationServer.translate(ShellSaves.MODE_NAMES.get(mode, mode)))
	if size > 0:
		parts.append(TranslationServer.translate(ShellSaves.SIZE_NAMES.get(size, "%d tiles" % size)))
	return "  ·  ".join(parts)


func _player_name(fallback: String = "") -> String:
	var n := fallback.strip_edges()
	if n == "":
		n = ShellApi.player_name()
	return n if n != "" else tr("Player")


## Starts Net for a local world: solo (no socket) or listen host. Returns ""
## or a player-facing error.
func begin_session(mode: String, player: String, host_opts: Dictionary, reset: bool) -> String:
	var net := ShellApi.net()
	if net == null:
		return ""
	if host_opts.is_empty():
		if net.has_method("start_solo"):
			net.call("start_solo", player, mode if mode != "" else "solo", reset)
		return ""
	var o := {
		"port": int(host_opts.get("port", JoinDialog.DEFAULT_PORT)),
		"upnp": bool(host_opts.get("upnp", true)),
		"lan": bool(host_opts.get("lan", true)),
		"password": str(host_opts.get("password", "")),
		"mode": mode,
		"max_players": int(host_opts.get("max_players", 8)),
		"reset_session": reset,
	}
	if not net.has_method("host"):
		return ""
	var err := int(net.call("host", player, o))
	if err != OK:
		return ShellApi.reason_text("NET_ERR_PORT")
	return ""


## Creates and enters a new world from NewWorldDialog.options().
func start_new_world(opts: Dictionary) -> void:
	if busy:
		return
	busy = true
	var name := ShellSaves.unique_name(str(opts.get("name", "")))
	var mode := str(opts.get("mode", "solo"))
	var size := int(opts.get("size", 192))
	if state == State.GAME:
		_end_world(true)
	close_all_screens()
	var ls := show_loading(name, mode_caption(mode, size))
	ls.set_progress(0.04, tr("Preparing the valley ..."))
	await _frames(2)
	var player := _player_name(str(opts.get("player_name", "")))
	var host_opts: Dictionary = opts.get("host", {}) if mode != "solo" else {}
	var err := begin_session(mode, player, host_opts, true)
	if err != "":
		_fail_to_menu(tr("Could not host the world"), err)
		return
	var players := [{"id": ShellApi.local_player_id(), "name": player}]
	# Co-op: every player their own start unless the host chose one shared town.
	var own := mode == "rivals" or (mode == "coop" and str(opts.get("towns", "own")) != "shared")
	# One town spot per player slot; own towns keep a site for each (simulation.md §11a).
	var slots := int(host_opts.get("max_players", 0))
	var w: Object = await generate_world(size, int(opts.get("seed", 1)), mode, players, str(opts.get("preset", "wagon")),
			name, own, slots)
	if w == null:
		ShellApi.call_on("Net", "leave", ["failed"])
		_fail_to_menu(tr("The valley could not be created"), tr("World generation is not available in this build."))
		return
	if "difficulty" in w:
		w.set("difficulty", str(opts.get("difficulty", "normal")))
	var g := ShellApi.game()
	if g != null and "difficulty" in g:
		g.set("difficulty", str(opts.get("difficulty", "normal")))
	if not host_opts.is_empty():
		begin_waiting()
	ls.set_progress(0.82, tr("Writing the valley into the chronicle ..."))
	await _frames(1)
	ShellApi.call_on("Game", "save_current")
	await enter_game()
	busy = false


## A hosted multiplayer world (new or loaded) waits for players until the
## host presses Start (`--start-when=N`: by itself once N players are here).
func begin_waiting() -> void:
	ShellApi.call_on("Game", "begin_waiting")
	var g := ShellApi.game()
	if g != null and "autostart_players" in g:
		g.set("autostart_players", start_when_arg(_args()))


## `--start-when=N` (also `--autostart=N`) from the command line; -1 = none.
static func start_when_arg(args: PackedStringArray) -> int:
	for a in args:
		if a.begins_with("--start-when=") or a.begins_with("--autostart="):
			var v := a.get_slice("=", 1)
			if v.is_valid_int() and int(v) > 0:
				return int(v)
	return -1


## Generates the world on a worker thread when SIM's SimSetup is available
## (the loading screen keeps animating), else through Game.start_new_world.
func generate_world(size: int, seed_value: int, mode: String, players: Array, preset: String, name: String,
		own_towns: bool = false, max_players: int = 0) -> Object:
	var game := ShellApi.game()
	if game == null:
		return null
	var setup: Script = null
	if threaded_worldgen and ResourceLoader.exists(SETUP_SCRIPT):
		setup = load(SETUP_SCRIPT) as Script
	if setup != null and game.has_method("set_world") and ShellSaves.script_has(setup, "start_new_world"):
		var thread := Thread.new()
		var t0 := Time.get_ticks_msec()
		thread.start(Callable(setup, "start_new_world").bind(size, seed_value, mode, players, preset, "normal", own_towns,
				max_players))
		var expect: float = GEN_MS.get(size, 5000.0)
		while thread.is_alive():
			var f := float(Time.get_ticks_msec() - t0) / expect
			if loading != null:
				loading.set_progress(0.1 + 0.62 * (1.0 - exp(-f * 1.6)), _gen_status(f))
			await get_tree().process_frame
		var w: Object = thread.wait_to_finish()
		if w == null:
			return null
		if "gen_ms" in w:
			w.set("gen_ms", Time.get_ticks_msec() - t0)
		if "world_name" in game:
			game.set("world_name", name)
		game.call("set_world", w, true)
		return w
	if game.has_method("start_new_world"):
		if loading != null:
			loading.set_progress(0.3, tr(GEN_STEPS[0][1]))
		await _frames(2)
		var argc := game.get_method_argument_count("start_new_world")
		var res: Variant
		if argc >= 9:
			res = game.call("start_new_world", size, seed_value, mode, players, preset, name, "normal", own_towns, max_players)
		elif argc >= 8:
			res = game.call("start_new_world", size, seed_value, mode, players, preset, name, "normal", own_towns)
		elif argc >= 6:
			res = game.call("start_new_world", size, seed_value, mode, players, preset, name)
		elif argc >= 5:
			res = game.call("start_new_world", size, seed_value, mode, players, preset)
		else:
			res = game.call("start_new_world", size, seed_value, mode, players)
		if "world_name" in game and str(game.get("world_name")) == "":
			game.set("world_name", name)
		if res is Object:
			return res
		return ShellApi.world()
	return null


func _gen_status(f: float) -> String:
	var text := ""
	for s in GEN_STEPS:
		if f >= float(s[0]):
			text = s[1]
	return tr(text)


## Loads a saved world and enters it; multiplayer saves host again when `host`.
func load_world(save_name: String, host: bool = true) -> void:
	if busy:
		return
	busy = true
	if state == State.GAME:
		_end_world(true)
	close_all_screens()
	var ls := show_loading(ShellSaves.pretty(save_name), tr("Returning to your valley"))
	ls.set_progress(0.1, tr("Unpacking the chronicle ..."))
	await _frames(2)
	var ok := bool(ShellApi.call_on("Game", "load_saved", [save_name], false))
	if not ok:
		_fail_to_menu(tr("Could not open this world"), tr("The save is missing, damaged or from a newer version of GENESIS."))
		return
	ls.set_progress(0.6, tr("Waking the villagers ..."))
	var mode := str(ShellApi.prop("Session", "mode", ""))
	var w := ShellApi.world()
	if mode == "" and w != null and "mode" in w:
		mode = str(w.get("mode"))
	if mode == "":
		mode = "solo"
	var host_opts := {}
	if mode != "solo" and host:
		host_opts = ShellPrefs.snapshot()["host"]
	var err := begin_session(mode, _player_name(), host_opts, false)
	if err != "":
		# Port busy: still play, just offline.
		begin_session(mode, _player_name(), {}, false)
		toast(err, "warning")
	elif not host_opts.is_empty():
		# Players rejoin first; the host starts when everyone is back.
		begin_waiting()
	await enter_game()
	busy = false


## `--quickstart`: straight into a small solo world (development, smoke and
## leak checks: `godot --path godot -- --quickstart`, plus `--quit-after N`).
func quickstart() -> void:
	show_menu()
	start_new_world({"name": "Quickstart", "size": 192, "seed": 1, "preset": "wagon", "mode": "solo",
			"difficulty": "normal", "player_name": _player_name()})


func continue_last() -> void:
	var last := ShellSaves.newest()
	if not last.is_empty():
		load_world(str(last["name"]))


## Spawns the valley and HUD and leaves the loading screen.
func enter_game() -> void:
	var ls := loading
	if ls != null:
		ls.set_progress(0.92, tr("Raising the valley ..."))
	await _frames(2)
	_spawn_world()
	state = State.GAME
	hud.visible = true
	if menu != null and is_instance_valid(menu):
		menu.close()
	menu = null
	close_all_screens()
	if ShellApi.is_authority() and not bool(ShellApi.prop("Game", "waiting", false)):
		ShellApi.call_on("Game", "set_speed", [1])
	autosave_left = float(ShellPrefs.get_value("gameplay", "autosave_minutes")) * 60.0
	apply_prefs()
	sync_auto_accept()
	_update_title()
	if ls != null:
		ls.set_progress(1.0, tr("Welcome home."))
	await _frames(1)
	_close_loading()
	game_entered.emit()


func _spawn_world() -> void:
	if (valley == null or not is_instance_valid(valley)) and valley_scene != "" and ResourceLoader.exists(valley_scene):
		valley = (load(valley_scene) as PackedScene).instantiate()
		world_root.add_child(valley)
	if hud_instance == null or not is_instance_valid(hud_instance):
		for path in hud_scenes:
			if path != "" and ResourceLoader.exists(path):
				hud_instance = (load(path) as PackedScene).instantiate()
				hud.add_child(hud_instance)
				if hud_instance.has_signal("menu_requested"):
					hud_instance.connect("menu_requested", _on_hud_menu_requested)
				break
	_update_game_input()


func _on_hud_menu_requested() -> void:
	if top_screen() == null:
		open_pause()


func _despawn_world() -> void:
	if valley != null and is_instance_valid(valley):
		valley.queue_free()
	valley = null
	if hud_instance != null and is_instance_valid(hud_instance):
		hud_instance.queue_free()
	hud_instance = null
	hud.visible = false


## Saves (host/solo), leaves the session and closes the world.
func _end_world(save: bool) -> void:
	_leaving = true
	if save and ShellApi.is_authority() and ShellApi.has_world():
		ShellApi.call_on("Game", "save_current")
	_speed_before_pause = -1
	ShellApi.call_on("Net", "leave", ["left"])
	ShellApi.call_on("Game", "close_world")
	_despawn_world()
	if toasts != null:
		toasts.hide_banner()
	_leaving = false
	if state == State.GAME:
		game_exited.emit()


func leave_to_menu(save: bool = true) -> void:
	_end_world(save)
	close_all_screens()
	show_menu()
	_update_title()


func _update_title() -> void:
	if DisplayServer.get_name() == "headless" or not is_inside_tree():
		return
	get_window().title = "GENESIS - %s" % _world_title() if state == State.GAME else "GENESIS"


func _fail_to_menu(title: String, text: String) -> void:
	busy = false
	_close_loading()
	if state != State.MENU:
		_despawn_world()
	show_menu()
	show_message(title, text)


func save_game() -> bool:
	if not ShellApi.is_authority() or not ShellApi.has_world():
		toast(tr("Only the host can save this world."), "warning")
		return false
	var err := int(ShellApi.call_on("Game", "save_current", [], ERR_UNAVAILABLE))
	if err == OK:
		toast(tr("Saved %s") % _world_title(), "success")
		autosave_left = float(ShellPrefs.get_value("gameplay", "autosave_minutes")) * 60.0
		refresh_menu()
		return true
	toast(tr("Saving failed (%s).") % error_string(err), "error")
	return false


func quit_game() -> void:
	if state == State.GAME and ShellApi.is_authority() and ShellApi.has_world():
		ShellApi.call_on("Game", "save_current")
	ShellApi.call_on("Net", "leave", ["quit"])
	get_tree().quit()


func _world_title() -> String:
	var n := str(ShellApi.prop("Game", "world_name", ""))
	if n == "":
		var srv := str(ShellApi.prop("Net", "server_name", ""))
		return srv if srv != "" else tr("Your valley")
	return ShellSaves.pretty(n)


# --- settings applied to the running game ----------------------------------------------

func apply_prefs() -> void:
	if valley == null or not is_instance_valid(valley):
		return
	var rig: Variant = valley.get("camera_rig")
	if rig is Object and "edge_pan" in rig:
		(rig as Object).set("edge_pan", bool(ShellPrefs.get_value("gameplay", "edge_pan")))


## Re-applies graphics settings to the running valley view (VIEW provides
## apply_settings(); older builds re-read the quality dictionary).
func apply_graphics() -> void:
	if valley == null or not is_instance_valid(valley):
		return
	if valley.has_method("apply_settings"):
		valley.call("apply_settings")


## Tells the simulation whether this player's towns welcome settlers on their
## own when a home is free (Gameplay setting; SIM command set_auto_accept).
func sync_auto_accept() -> void:
	if state != State.GAME:
		return
	ShellApi.call_on("Net", "submit_command", [{"type": "set_auto_accept",
			"enabled": bool(ShellPrefs.get_value("gameplay", "auto_accept_settlers"))}])


func _on_pref_changed(section: String, key: String, _value: Variant) -> void:
	if section == "gameplay" and key == "edge_pan":
		apply_prefs()
	elif section == "gameplay" and key == "auto_accept_settlers":
		sync_auto_accept()


# --- network events ---------------------------------------------------------------------

func _on_world_received(_w: Variant = null) -> void:
	if state == State.GAME or _leaving:
		return
	var title := str(ShellApi.prop("Net", "server_name", ""))
	show_loading(title if title != "" else tr("Joining"), tr("Arriving in the valley"))
	enter_game()


func _reconnect_text() -> String:
	var left := int(float(ShellApi.call_on("Net", "reconnect_time_left", [], 0.0)))
	return tr("Connection to the host lost. Reconnecting ... (%d s)") % left


func _on_connection_lost() -> void:
	if state == State.GAME and toasts != null:
		toasts.show_banner(_reconnect_text(), tr("Leave"), leave_to_menu.bind(false))


func _on_reconnected() -> void:
	if toasts != null:
		toasts.hide_banner()
	toast(tr("Back in the valley."), "success")


func _on_disconnected(reason: String = "") -> void:
	if _leaving or state != State.GAME:
		return
	leave_to_menu(false)
	show_message(tr("Disconnected"), ShellApi.reason_text(reason))


func _on_player_joined(id: int) -> void:
	if id == ShellApi.local_player_id():
		return
	var n := str(ShellApi.call_on("Session", "player_name", [id], tr("A player")))
	toast(tr("%s joined the valley") % n, "info")


func _on_player_left(id: int, reason: String = "") -> void:
	var n := str(ShellApi.call_on("Session", "player_name", [id], tr("A player")))
	match reason:
		"kicked":
			toast(tr("%s was removed") % n, "warning")
		"lost":
			toast(tr("%s lost the connection") % n, "warning")
		_:
			toast(tr("%s left the valley") % n, "info")


func _on_upnp_status(status: String) -> void:
	if state != State.GAME:
		return
	if status == "ok":
		toast(tr("Your world is reachable over the internet."), "success")
	elif status.begins_with("failed"):
		toast(tr("The router did not open the port; LAN players can still join."), "warning")
