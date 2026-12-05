class_name GameUi
extends Control
## Root of the in-game interface (res://src/ui/game_ui.tscn, instanced by
## SHELL into the `HudRoot` CanvasLayer of main).
##
## Owns the panels, the selection, the active tool, command submission
## (through Net, which also works solo; Game directly when Net is not
## running, e.g. headless tests) and camera focus/follow through VIEW's
## camera rig. Panels read the world through GameUiData and refresh at a few
## Hz from `_process`, so they work the same on hosts and network clients.
##
## Hotkeys: Space pause, 1-4 speed, P register, M world map, K trade, I goods, G goals, T research,
## F faith powers, O overlays, B build bar, X demolish, U upgrade (both: drag
## over an area, release, click to apply), R rotate,
## [ and ] switch town, Home jump to town, Esc cancel/close, F1 help.

signal selection_changed(kind: String, id: int)
signal town_changed(town_id: int)
signal tool_changed(tool: String)
## Asks SHELL to open the pause menu (Esc with nothing to close, or the menu button).
signal menu_requested

const REFRESH_FAST := 0.25
const REFRESH_SLOW := 1.0
## Below this logical width (1280x720 windows, or a large interface size) the
## bottom bars show icons only so the build bar fits between them.
const NARROW_WIDTH := 1600.0

var game: Node = null
var net: Node = null
var session: Node = null
var ai: Node = null

var town_id: int = 0
## False while a SHELL menu is open (main.gd sets it): no hotkeys or picking.
var input_enabled := true
var selection := {"kind": "", "id": 0}
var follow_id: int = 0
var tool: String = ""

# Panels (built in _ready).
var hud_top: HudTop
var alerts: AlertsTray
var goals_panel: GoalsPanel
var powers: PowersPanel
var toasts: UiToasts
var build_bar: BuildBar
var build_tool: BuildTool
var ghost: UiGhost3D
var inspector: Inspector
var register: RegisterWindow
var goods: GoodsWindow
var cards: EventCards
var feed: EventFeed
var overlay_bar: OverlayBar
var world_map: WorldMapWindow
var trade: TradeWindow
var research: ResearchWindow
var landmark_choice: LandmarkChoice
## Landmarks whose bonus popup was shown this session: "town:landmark" -> true.
var _choice_shown: Dictionary = {}
var tutorial: TutorialCards
var help: HelpOverlay
var session_banner: SessionBanner
## The finale and the Book of the Valley (victory screen, reader, export).
var book: BookUi
var left_column: VBoxContainer
var right_column: VBoxContainer
## Folds the top bar on narrow screens (runs after every hud_top refresh).
var top_fit := HudTopFit.new()

var _fast := 0.0
var _slow := 0.0
var _pending: Dictionary = {}   ## Net request id -> Callable
var _world_ref: World = null
var _summary: Dictionary = {}
var _cam_rig: Node = null
var _pending_town := 0       ## a town to switch to once the replica has it (-1: our first town)
## Frames until we look for the player's home town (it may arrive later in
## multiplayer: a late joiner's wagon); -1 = done.
var _home_wait := 0


func _ready() -> void:
	name = "GameUi"
	add_to_group("ui_cancel_handler")
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	_apply_scale()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = GameUiStyle.theme()
	if game == null:
		game = get_node_or_null("/root/Game")
	net = get_node_or_null("/root/Net")
	session = get_node_or_null("/root/Session")
	ai = get_node_or_null("/root/Ai")
	_build()
	if net != null and net.has_signal("command_result"):
		net.connect("command_result", _on_command_result)
	if game != null:
		if game.has_signal("world_started"):
			game.connect("world_started", _on_world_started)
		if game.has_signal("world_closed"):
			game.connect("world_closed", _on_world_closed)
	_on_world_started()


## UI scale: the logical viewport height over 1080 (so 1440p and 4K stay
## readable even without SHELL's canvas_items stretch, which makes this 1),
## times the player's `Settings.ui_scale` when SHELL provides it.
func ui_scale() -> float:
	var vp := get_viewport_rect().size
	var s := clampf(vp.y / 1080.0, 1.0, 2.5)
	var settings := get_node_or_null("/root/Settings") if is_inside_tree() else null
	if settings != null and "ui_scale" in settings:
		s *= clampf(float(settings.get("ui_scale")), 0.75, 1.5)
	return s


func _apply_scale() -> void:
	if not is_inside_tree():
		return
	var s := ui_scale()
	var want := get_viewport_rect().size / s
	if absf(scale.x - s) > 0.001 or not size.is_equal_approx(want):
		scale = Vector2(s, s)
		position = Vector2.ZERO
		size = want


## Size of the UI in its own (scaled) units.
func view_size() -> Vector2:
	return size if size.x > 0.0 else get_viewport_rect().size


## True on narrow screens (NARROW_WIDTH): bars drop their button texts.
func narrow() -> bool:
	return view_size().x < NARROW_WIDTH


## Viewport position (mouse events) to UI units.
func to_local_ui(p: Vector2) -> Vector2:
	return p / maxf(scale.x, 0.001)


## Use a specific Game node (tests); call before adding to the tree.
func bind_game(g: Node) -> void:
	game = g


func _build() -> void:
	ghost = UiGhost3D.new()
	ghost.ui = self
	add_child(ghost)
	feed = EventFeed.new()
	feed.ui = self
	build_tool = BuildTool.new()
	build_tool.ui = self
	add_child(build_tool)
	overlay_bar = OverlayBar.new()
	build_bar = BuildBar.new()
	inspector = Inspector.new()
	alerts = AlertsTray.new()
	goals_panel = GoalsPanel.new()
	cards = EventCards.new()
	tutorial = TutorialCards.new()
	powers = PowersPanel.new()
	hud_top = HudTop.new()
	register = RegisterWindow.new()
	world_map = WorldMapWindow.new()
	trade = TradeWindow.new()
	goods = GoodsWindow.new()
	research = ResearchWindow.new()
	landmark_choice = LandmarkChoice.new()
	help = GuideWindow.new()   # F1: the searchable guide (tutorial.md §4)
	toasts = UiToasts.new()
	session_banner = SessionBanner.new()
	for panel: Control in [overlay_bar, build_bar, inspector, alerts, goals_panel, cards, tutorial, powers, hud_top,
			register, world_map, trade, goods, research, landmark_choice, help, toasts, session_banner]:
		panel.set("ui", self)
	# Left column: alerts over the inspector.
	left_column = VBoxContainer.new()
	left_column.name = "LeftColumn"
	left_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left_column.add_theme_constant_override("separation", 10)
	left_column.anchor_bottom = 1.0
	left_column.offset_left = 16
	left_column.offset_top = GameUiStyle.HUD_HEIGHT + 12
	left_column.offset_right = 16 + Inspector.WIDTH
	left_column.offset_bottom = -84
	# Right column: tutorial, goals, event cards.
	right_column = VBoxContainer.new()
	right_column.name = "RightColumn"
	right_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	right_column.add_theme_constant_override("separation", 10)
	right_column.anchor_left = 1.0
	right_column.anchor_right = 1.0
	right_column.anchor_bottom = 1.0
	right_column.offset_left = -16 - 352
	right_column.offset_top = GameUiStyle.HUD_HEIGHT + 12
	right_column.offset_right = -16
	right_column.offset_bottom = -84
	add_child(overlay_bar)
	add_child(build_bar)
	add_child(left_column)
	left_column.add_child(alerts)
	left_column.add_child(inspector)
	add_child(right_column)
	right_column.add_child(tutorial)
	right_column.add_child(goals_panel)
	right_column.add_child(cards)
	for c: Control in [alerts, tutorial, goals_panel, cards]:
		c.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	for panel: Control in [powers, hud_top, session_banner, register, world_map, trade, goods, research, landmark_choice, help, toasts]:
		add_child(panel)
	add_child(powers.quick_panel)
	move_child(powers.quick_panel, powers.get_index())
	add_child(build_tool.tip_panel())
	book = BookUi.new()
	book.ui = self
	add_child(book)


func world() -> World:
	return game.get("world") if game != null else null


func town() -> Town:
	var w := world()
	return w.towns.get(town_id) if w != null else null


func player_id() -> int:
	if net != null and net.has_method("local_player_id"):
		var id := int(net.call("local_player_id"))
		if id != 0:
			return id
	return 1


func is_client() -> bool:
	return net != null and net.has_method("is_client") and bool(net.call("is_client"))


func player_color(pid: int) -> Color:
	if session != null and session.has_method("player_color"):
		return session.call("player_color", pid)
	return GameUiStyle.GOLD


func player_name(pid: int) -> String:
	if session != null and session.has_method("player_name"):
		return str(session.call("player_name", pid))
	return tr("God %d") % pid


## Cached HUD summary of the selected town (refreshed at 4 Hz).
func summary() -> Dictionary:
	if _summary.is_empty():
		_summary = GameUiData.summary(world(), town(), player_id())
	return _summary


# --- world lifecycle ---------------------------------------------------------------

func _on_world_started(_a: Variant = null, _b: Variant = null) -> void:
	var w := world()
	_world_ref = w
	visible = w != null
	if w == null:
		return
	town_id = GameUiData.default_town(w, player_id())
	_home_wait = 3
	select("", 0)
	feed.reset(w)
	cards.clear_all()
	build_tool.cancel()
	ghost.reset()
	tutorial.on_world_started()
	_summary = {}
	_refresh(true)
	town_changed.emit(town_id)


func _on_world_closed() -> void:
	_world_ref = null
	visible = false
	build_tool.cancel()
	ghost.reset()


func set_town(id: int) -> void:
	var w := world()
	if w == null or not w.towns.has(id):
		return
	town_id = id
	_summary = {}
	_refresh(true)
	town_changed.emit(id)


## Switches to a town as soon as it exists here (clients get it a moment
## later; -1 = the local god's first town, whatever its id).
func show_town_when_ready(id: int) -> void:
	_pending_town = id


func cycle_town(step: int) -> void:
	var ids := GameUiData.town_ids(world())
	if ids.size() < 2:
		return
	var i := ids.find(town_id)
	set_town(int(ids[(i + step + ids.size()) % ids.size()]))
	var tw := town()
	if tw != null:
		focus_tile(Vector2(tw.center))


# --- refresh loop --------------------------------------------------------------------

func _process(delta: float) -> void:
	_apply_scale()
	# Autowrap labels can grow a panel while they are measured at zero width;
	# re-sorting the columns shrinks it back to its real minimum.
	if left_column != null:
		_fit_columns()
		left_column.queue_sort()
		right_column.queue_sort()
	var w := world()
	if w != _world_ref:
		_on_world_started()
		w = world()
	if w == null:
		return
	if not w.towns.has(town_id):
		town_id = GameUiData.default_town(w, player_id())
	if _pending_town == -1 and world_map.own_town(w) != 0:
		_pending_town = world_map.own_town(w)
	if _pending_town > 0 and w.towns.has(_pending_town):
		var tid := _pending_town
		_pending_town = 0
		set_town(tid)
		focus_tile(Vector2((w.towns[tid] as Town).center))
	_watch_home(w)
	_fast += delta
	_slow += delta
	if _fast >= REFRESH_FAST:
		_fast = 0.0
		_refresh(false)
	if follow_id != 0:
		_update_follow()


## The side columns end above the bottom-corner bars (overlays left, quick
## bar right), so cards and the inspector never slide under them (QA: a
## settler card's buttons hid behind Register / World map / Miracles).
func _fit_columns() -> void:
	var vs := view_size()
	var h := vs.y
	var qp := powers.quick_panel if powers != null else null
	if qp != null and qp.is_inside_tree() and qp.visible and qp.size.y > 0.0:
		right_column.offset_bottom = minf(-84.0, qp.position.y - h - 10.0)
	if overlay_bar != null and overlay_bar.visible and overlay_bar.size.y > 0.0:
		left_column.offset_bottom = minf(-84.0, overlay_bar.position.y - h - 10.0)
	# On narrow screens the centred build bar reaches under a column: that
	# column ends above the bar (QA, 1280x720 at 150 %: event cards covered
	# the Roads tab and the workshop card).
	if build_bar != null and build_bar.visible and build_bar.size.y > 0.0:
		var bar_left := vs.x * 0.5 + build_bar.offset_left
		var bar_right := vs.x * 0.5 + build_bar.offset_right
		var above := build_bar.offset_top - 10.0
		if bar_right > vs.x + right_column.offset_left:
			right_column.offset_bottom = minf(right_column.offset_bottom, above)
		if bar_left < left_column.offset_right:
			left_column.offset_bottom = minf(left_column.offset_bottom, above)


## Multiplayer: once the player's own town exists (in the first snapshot, or
## when a late joiner's wagon arrives), select it and look at it, unless the
## view already starts there (the first town).
func _watch_home(w: World) -> void:
	if _home_wait < 0:
		return
	if _home_wait > 0:
		_home_wait -= 1
		return
	var home := GameUiData.home_town(w, player_id())
	if home == 0:
		return
	_home_wait = -1
	var first := int(GameUiData.town_ids(w)[0])
	if home == town_id and home == first:
		return
	set_town(home)
	focus_tile(Vector2((w.towns[home] as Town).center))


## Refreshes every visible panel (slow panels once per second or when forced).
func _refresh(force: bool) -> void:
	var w := world()
	if w == null:
		return
	_summary = GameUiData.summary(w, town(), player_id())
	feed.poll(w)
	hud_top.refresh()
	top_fit.fit(hud_top, view_size().x - 28.0)
	session_banner.refresh()
	inspector.refresh()
	cards.refresh()
	build_tool.refresh()
	var slow := force or _slow >= REFRESH_SLOW
	if slow:
		_slow = 0.0
		alerts.refresh()
		goals_panel.refresh()
		build_bar.refresh()
		tutorial.refresh()
		powers.refresh()
		overlay_bar.refresh()
		ghost.refresh_markers()
		if register.visible:
			register.refresh()
		if world_map.visible:
			world_map.refresh()
		if trade.visible:
			trade.refresh()
		if goods.visible:
			goods.refresh()
		if research.visible:
			research.refresh()
		_offer_landmark_choice(w)


## A finished landmark of the town in view whose bonus is still open: the
## choice pops up once per session (it stays reachable from its panel).
func _offer_landmark_choice(w: World) -> void:
	var t := town()
	if t == null or landmark_choice.visible or register.visible or world_map.visible or research.visible or trade.visible or goods.visible:
		return
	for lm in SimProgress.pending_choices(w, t):
		var key := "%d:%s" % [t.id, lm]
		if not _choice_shown.has(key):
			_choice_shown[key] = true
			landmark_choice.show_for(t.id, lm)
			return


## Every panel at once (tests and screenshots).
func refresh_all() -> void:
	_refresh(true)
	register.refresh()
	world_map.refresh()
	trade.refresh()
	goods.refresh()


# --- selection, camera ---------------------------------------------------------------

func select(kind: String, id: int) -> void:
	if kind != "person" or id != follow_id:
		if follow_id != 0 and kind != "":
			follow_id = 0
	selection = {"kind": kind, "id": id}
	ghost.set_selection(kind, id)
	var view := _valley()
	if view != null and view.has_method("set_selection"):
		view.call("set_selection", kind, id)
	selection_changed.emit(kind, id)


func select_person(pid: int, focus: bool = true) -> void:
	var w := world()
	if w == null or not w.people.has(pid):
		return
	select("person", pid)
	if focus:
		focus_tile((w.people[pid] as Person).pos)


func select_structure(sid: int, focus: bool = true) -> void:
	var w := world()
	if w == null or not w.structures.has(sid):
		return
	select("structure", sid)
	if focus:
		var s: Structure = w.structures[sid]
		focus_tile(Vector2(s.tile) + Vector2(s.footprint) * 0.5 - Vector2(0.5, 0.5))


func follow_person(pid: int) -> void:
	select_person(pid, true)
	follow_id = pid
	toast(tr("Following %s. Press Esc to stop.") % GameUiData.display_name(world().people[pid]), "info")


func stop_follow() -> void:
	follow_id = 0


func _update_follow() -> void:
	var w := world()
	var p: Person = w.people.get(follow_id) if w != null else null
	if p == null or not p.alive:
		follow_id = 0
		return
	var f := float(game.call("tick_fraction")) if game != null and game.has_method("tick_fraction") else 1.0
	focus_tile(p.prev_pos.lerp(p.pos, f), false)


## VIEW's camera rig: a node in group "camera_rig", else the current camera's
## parent when it has a `target` (CameraRig from stream VIEW).
func camera_rig() -> Node:
	if _cam_rig != null and is_instance_valid(_cam_rig):
		return _cam_rig
	_cam_rig = null
	if is_inside_tree():
		var g := get_tree().get_first_node_in_group("camera_rig")
		if g != null:
			_cam_rig = g
			return g
		var cam := get_viewport().get_camera_3d()
		if cam != null and cam.get_parent() != null and "target" in cam.get_parent():
			_cam_rig = cam.get_parent()
	return _cam_rig


## Moves the camera to look at a tile (tile coordinates, float).
func focus_tile(tile: Vector2, zoom_in: bool = true) -> void:
	var w := world()
	if w == null:
		return
	var pos := Vector3((tile.x + 0.5) * World.TILE_SIZE, 0.0, (tile.y + 0.5) * World.TILE_SIZE)
	# The rendered surface (VIEW may scale heights), not World.height.
	pos.y = ghost.height_at(pos.x, pos.z) if ghost != null else w.tile_to_world(tile.floor()).y
	var rig := camera_rig()
	if rig == null:
		return
	if rig.has_method("focus_on"):
		rig.call("focus_on", pos, 48.0 if zoom_in and "distance" in rig and float(rig.get("distance")) > 60.0 else -1.0)
	elif "target" in rig:
		rig.set("target", pos)
		if zoom_in and "distance" in rig and float(rig.get("distance")) > 60.0:
			rig.set("distance", 48.0)


# --- commands -----------------------------------------------------------------------

## Sends a command (Net when running, which also covers solo; else Game).
## `done` receives the result dictionary {ok, code, reason, ...}.
func submit(cmd: Dictionary, done: Callable = Callable(), quiet: bool = false) -> void:
	var use_net := net != null and net.has_method("submit_command") and (bool(net.call("is_host")) or is_client())
	if use_net:
		var rid := int(net.call("submit_command", cmd))
		_pending[rid] = [done, quiet]
		return
	var res: Dictionary = {"ok": false, "code": "no_world", "reason": tr("No world is running")}
	if game != null and game.has_method("submit_command"):
		res = game.call("submit_command", player_id(), cmd)
	_finish_command(res, done, quiet)


func _on_command_result(rid: int, res: Dictionary) -> void:
	if not _pending.has(rid):
		return
	var item: Array = _pending[rid]
	_pending.erase(rid)
	_finish_command(res, item[0], bool(item[1]))


func _finish_command(res: Dictionary, done: Callable, quiet: bool) -> void:
	if not bool(res.get("ok", false)) and not quiet:
		toast(reason_text(res), "error")
	if done.is_valid():
		done.call(res)


func reason_text(res: Dictionary) -> String:
	var r := str(res.get("reason", res.get("code", "")))
	if net != null and net.has_method("reason_text") and (r.begins_with("NET_") or r.begins_with("PERM_")):
		return str(net.call("reason_text", r))
	return tr(r) if r != "" else tr("That did not work")


## A SHELL preference (ShellPrefs) or `fallback` without SHELL.
static func pref(section: String, key: String, fallback: Variant) -> Variant:
	var v: Variant = GameUiData.sim_call("ShellPrefs", "get_value", [section, key], null)
	return fallback if v == null else v


static func set_pref(section: String, key: String, value: Variant) -> bool:
	if not GameUiData.has_sim("ShellPrefs", "set_value"):
		return false
	GameUiData.sim_call("ShellPrefs", "set_value", [section, key, value])
	return true


## True when the simulation knows a command type (SIM's own list, or one
## SimCommands hands to ECON: powers, petitions, trade, policies, founding).
static func has_command(type: String) -> bool:
	return type in SimCommands.TYPES or SimEconCommands.handles(type) or SimCoop.handles(type)


## The first command type of `candidates` the simulation knows ("" = none).
static func command_type(candidates: Array) -> String:
	for c in candidates:
		if has_command(str(c)):
			return str(c)
	return ""


## A short message; the same text again counts up, one `group` keeps one toast.
func toast(text: String, kind: String = "info", group: String = "") -> void:
	if toasts != null:
		toasts.show_toast(text, kind, group)


# --- input -----------------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if world() == null or not input_enabled:
		return
	if build_tool.handle_input(event):
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			if _pick(mb.position, mb.double_click):
				get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if _hotkey(event as InputEventKey):
			get_viewport().set_input_as_handled()


## VIEW's valley (parent of the camera rig) when it offers its API.
func _valley() -> Node:
	var rig := camera_rig()
	return rig.get_parent() if rig != null else null


func _pick(screen: Vector2, double: bool) -> bool:
	var view := _valley()
	if view != null and view.has_method("pick"):
		var r: Dictionary = view.call("pick", screen)
		match str(r.get("kind", "")):
			"person":
				if double:
					follow_person(int(r["id"]))
				else:
					select_person(int(r["id"]), false)
				return true
			"structure":
				select_structure(int(r["id"]), false)
				return true
			"tile":
				select("", 0)
				return false
	var w := world()
	var tile := ghost.pick_tile(screen)
	if tile.x < 0:
		return false
	# People first (they stand on top of things), then buildings.
	var best := 0
	var best_d := 1.1
	var hit := Vector2(tile) + ghost.last_pick_frac
	for pid in w.person_ids():
		var p: Person = w.people[pid]
		if not p.alive or p.inside != 0:
			continue
		var d := p.pos.distance_to(hit)
		if d < best_d:
			best_d = d
			best = pid
	if best != 0:
		if double:
			follow_person(best)
		else:
			select_person(best, false)
		return true
	var s := w.structure_at(tile.x, tile.y)
	if s != null:
		select_structure(s.id, false)
		return true
	select("", 0)
	return false


func _hotkey(k: InputEventKey) -> bool:
	if k.ctrl_pressed or k.alt_pressed or k.meta_pressed:
		return false
	match k.keycode:
		KEY_SPACE:
			hud_top.toggle_pause()
		KEY_1:
			hud_top.set_speed(1)
		KEY_2:
			hud_top.set_speed(2)
		KEY_3:
			hud_top.set_speed(5)
		KEY_4:
			hud_top.set_speed(10)
		KEY_N:
			hud_top.skip_to_morning()
		KEY_P:
			toggle_register()
		KEY_M:
			toggle_world_map()
		KEY_K:
			toggle_trade()
		KEY_I:
			toggle_goods()
		KEY_G:
			goals_panel.toggle_collapsed()
		KEY_T:
			toggle_research()
		KEY_F:
			powers.toggle()
		KEY_O:
			overlay_bar.cycle()
		KEY_B:
			build_bar.toggle_collapsed()
		KEY_X:
			build_tool.start_tool("demolish")
		KEY_U:
			build_tool.start_tool("upgrade")
		KEY_BRACKETLEFT:
			cycle_town(-1)
		KEY_BRACKETRIGHT:
			cycle_town(1)
		KEY_HOME:
			var tw := town()
			if tw != null:
				focus_tile(Vector2(tw.center))
		KEY_F1:
			help.visible = not help.visible
		KEY_ESCAPE:
			# With SHELL, Esc comes through consume_cancel() instead.
			if is_inside_tree() and get_tree().get_first_node_in_group("app_shell") != null:
				return false
			return close_top()
		KEY_DELETE:
			if selection["kind"] == "structure":
				inspector.demolish_selected()
		_:
			return false
	return true


## SHELL: Esc goes to HUD cancel handlers first; true = consumed here.
func consume_cancel() -> bool:
	if world() == null:
		return false
	return _close_top(false)


## Esc: closes the topmost thing; returns false when nothing was open (SHELL
## may then open its pause menu).
func close_top() -> bool:
	return _close_top(true)


func _close_top(ask_menu: bool) -> bool:
	if help.visible:
		help.visible = false
	elif landmark_choice.visible:
		landmark_choice.close()
	elif research.visible:
		research.close()
	elif world_map.visible:
		world_map.close()
	elif trade.visible:
		trade.close()
	elif goods.visible:
		goods.close()
	elif register.visible:
		register.close()
	elif tool != "":
		# An armed or dragged area selection goes first; the tool stays.
		if not build_tool.cancel_area():
			build_tool.cancel()
	elif follow_id != 0:
		stop_follow()
		toast(tr("Stopped following"), "info")
	elif powers.visible:
		powers.visible = false
	elif selection["kind"] != "":
		select("", 0)
	else:
		if ask_menu:
			menu_requested.emit()
		return false
	return true


func toggle_register(tab: int = -1) -> void:
	if register.visible and tab < 0:
		register.close()
	else:
		world_map.close()
		trade.close()
		goods.close()
		register.open(tab)


func toggle_research() -> void:
	if research.visible:
		research.close()
	else:
		register.close()
		world_map.close()
		trade.close()
		goods.close()
		research.open()


func toggle_world_map() -> void:
	if world_map.visible:
		world_map.close()
	else:
		register.close()
		trade.close()
		goods.close()
		world_map.open()


## Trade window (K): offers, contracts, caravans, towns, the valley (ui.md §11c).
func toggle_trade(tab: int = -1) -> void:
	if trade.visible and tab < 0:
		trade.close()
	else:
		register.close()
		world_map.close()
		research.close()
		goods.close()
		trade.open(tab)


## Goods window (I): where each good comes from and goes (ui.md §11d).
## `good` opens it on that good (the HUD's material chips); the key toggles.
func toggle_goods(good: String = "") -> void:
	if goods.visible and (good.is_empty() or good == goods.selected):
		goods.close()
	else:
		register.close()
		world_map.close()
		research.close()
		trade.close()
		goods.open_good(good)


func set_tool(t: String) -> void:
	tool = t
	tool_changed.emit(t)
