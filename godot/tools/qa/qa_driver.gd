class_name QaDriver
extends Node
## QA playthrough driver: boots the REAL main scene (autoloads, splash, menus,
## valley view, HUD, audio) and plays it through the same controls a player
## uses: mouse clicks on buttons (real input events through the window),
## hotkeys, the build bar ghost on the 3D terrain. Advances time, captures
## screenshots, measures frame times and records every engine/script error
## and warning with the stage it happened in.
##
## Run it through tools/qa/run_qa.py (temporary user data dir, GPU lock, log
## scan), or by hand (needs the GPU lock, docs/specs/README.md §5):
##   godot --path godot --resolution 1920x1080 res://tools/qa/qa_boot.tscn -- scenario=journey out=<dir>
## Scenarios: journey, quick (preset=, size=, difficulty=, days=), settings,
## robust, mp_host, mp_client, mp_join_late, tutorial. Exit code 0 = no issues.

const MAIN := "res://src/main.tscn"
const SHOT_WIDTH := 1920


## Collects engine/script errors and warnings (any thread).
class QaLog extends Logger:
	var mutex := Mutex.new()
	var entries: Array[String] = []

	func _log_error(function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		var kind := "ERROR"
		if error_type == ERROR_TYPE_WARNING:
			kind = "WARNING"
		elif error_type == ERROR_TYPE_SCRIPT:
			kind = "SCRIPT ERROR"
		elif error_type == ERROR_TYPE_SHADER:
			kind = "SHADER ERROR"
		mutex.lock()
		entries.append("%s: %s (%s:%d %s)" % [kind, rationale if rationale != "" else code, file, line, function])
		mutex.unlock()

	func take() -> Array[String]:
		mutex.lock()
		var out := entries.duplicate()
		entries.clear()
		mutex.unlock()
		return out


var opts: Dictionary = {}
var out_dir := ""
var app: Node = null
var qlog := QaLog.new()
var stage := "boot"
var issues: Array[String] = []
var notes: Array[String] = []
var _shot_n := 0
var _perf: Dictionary = {}          ## stage -> {frames, time, worst, slow}
var _perf_on := false
var _perf_skip := 0                ## frames not counted (screenshot readback)
var _turbo_ms := 0.0               ## > 0: advance the sim beyond 20x for up to this many ms per frame
var _bot_hour := -1
var _bot_style := ""
var _bot_on := false
var _toasts_seen: Dictionary = {}   ## HUD toast panel id -> true
var audio_peak := {"work": 0, "loops": 0, "voices": 0}   ## most sounds at once


func _init() -> void:
	OS.add_logger(qlog)


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var i := a.find("=")
		if i > 0:
			opts[a.substr(0, i).trim_prefix("--")] = a.substr(i + 1)
		else:
			opts[a.trim_prefix("--")] = "1"
	out_dir = str(opts.get("out", ProjectSettings.globalize_path("user://qa_shots")))
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run.call_deferred()


func _exit_tree() -> void:
	OS.remove_logger(qlog)


func opt(key: String, fallback: String) -> String:
	return str(opts.get(key, fallback))


# --- reporting ------------------------------------------------------------------------------

func set_stage(s: String) -> void:
	_drain()
	stage = s
	# Owner rule: never render above 60 fps (menus, game, tools).
	if Engine.max_fps <= 0 or Engine.max_fps > 60:
		issue("frame cap is %d (must stay at or below 60 fps)" % Engine.max_fps)
	print("[QA] === %s ===" % s)


func note(text: String) -> void:
	notes.append("[%s] %s" % [stage, text])
	print("[QA] %s" % text)


func issue(text: String) -> void:
	issues.append("[%s] %s" % [stage, text])
	print("[QA] ISSUE [%s] %s" % [stage, text])


func _drain() -> void:
	for e in qlog.take():
		issues.append("[%s] %s" % [stage, e])
		print("[QA] LOG [%s] %s" % [stage, e])


func _process(delta: float) -> void:
	_drain()
	if _perf_skip > 0:
		_perf_skip -= 1
	elif _perf_on and DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_MINIMIZED:
		var p: Dictionary = _perf.get(stage, {"frames": 0, "time": 0.0, "worst": 0.0, "slow": 0})
		p["frames"] = int(p["frames"]) + 1
		p["time"] = float(p["time"]) + delta
		p["worst"] = maxf(float(p["worst"]), delta)
		if delta > 1.0 / 30.0:
			p["slow"] = int(p["slow"]) + 1
		_perf[stage] = p
	_log_toasts()
	_sample_audio()
	var g := game()
	if g == null or g.get("world") == null:
		return
	if _turbo_ms > 0.0 and int(g.get("speed")) > 0:
		var t0 := Time.get_ticks_usec()
		while float(Time.get_ticks_usec() - t0) / 1000.0 < _turbo_ms:
			g.call("advance", 10)
			_bot_think()
	elif _bot_on:
		_bot_think()


## Peak number of work hits, construction loops and voices playing at once
## (the Audio autoload's limits: WORK_CAP, MAX_LOOPS).
func _sample_audio() -> void:
	var a := get_node_or_null("/root/Audio")
	if a == null or not ("_pool3d" in a):
		return
	var work := 0
	var voices := 0
	var sfx: Dictionary = (a.get_script() as Script).get_script_constant_map().get("SFX", {})
	var voice: Dictionary = a.get("_voice")
	for pool: Array in [a.get("_pool3d"), a.get("_pool2d")]:
		for p: Node in pool:
			if p.get("playing"):
				voices += 1
				var nm := str((voice.get(p.get_instance_id(), {}) as Dictionary).get("name", ""))
				if bool((sfx.get(nm, {}) as Dictionary).get("work", false)):
					work += 1
	audio_peak["work"] = maxi(int(audio_peak["work"]), work)
	audio_peak["voices"] = maxi(int(audio_peak["voices"]), voices)
	audio_peak["loops"] = maxi(int(audio_peak["loops"]), (a.get("_loops") as Dictionary).size())


## Every HUD toast goes into the log (errors such as "not your town" explain
## what a player saw when a step failed).
func _log_toasts() -> void:
	var u := ui()
	if u == null or u.toasts == null:
		return
	for c in u.toasts.get_children():
		var id := c.get_instance_id()
		if c.has_meta("text") and not _toasts_seen.has(id):
			_toasts_seen[id] = true
			print("[QA] toast [%s] %s" % [stage, str(c.get_meta("text"))])


## SimAutoPlayer as a stand-in player once per game hour, through Net like the UI.
func _bot_think() -> void:
	if not _bot_on:
		return
	var w := world()
	if w == null:
		return
	var hour := w.tick / World.TICKS_PER_HOUR
	if hour == _bot_hour:
		return
	_bot_hour = hour
	var pid := local_player()
	for tid in World.sorted_ids(w.towns):
		var t: Town = w.towns[tid]
		if w.mode == "rivals" and t.founder_player != pid:
			continue
		var cmds: Array[Dictionary] = SimAutoPlayer.think(w, t, _bot_style)
		cmds.append_array(SimAutoPlayer.answer_settlers(w, t, _bot_style))
		if _bot_style == "greedy":
			cmds.append_array(SimAutoPlayer.use_powers(w, t))
			cmds.append_array(SimAutoPlayer.maybe_festival(w, t))
			cmds.append_array(SimAutoPlayer.maybe_upgrade(w, t))
		for c in cmds:
			net().call("submit_command", c)


func set_bot(style: String) -> void:
	_bot_style = style
	_bot_on = style != ""


func perf_report() -> String:
	var lines := PackedStringArray()
	for s in _perf:
		var p: Dictionary = _perf[s]
		var frames := int(p["frames"])
		if frames < 10:
			continue
		lines.append("  %-28s avg %5.1f fps  worst %6.1f ms  frames>33ms %d/%d" % [s, frames / maxf(float(p["time"]), 0.001),
				float(p["worst"]) * 1000.0, int(p["slow"]), frames])
	return "\n".join(lines)


func finish() -> void:
	var code := finish_report()
	if opt("quit", "menu") == "self":
		return
	if opt("quit", "menu") == "menu" and app != null and is_instance_valid(app) and app.has_method("quit_game"):
		app.call("quit_game")    # the real quit path: saves, leaves the session, AppCleanup
	else:
		get_tree().quit(code)


## Prints the report; returns the exit code (0 = no issues).
func finish_report() -> int:
	_drain()
	set_bot("")
	_turbo_ms = 0.0
	print("[QA] ---------------- report ----------------")
	print("[QA] scenario %s, %d issues, %d screenshots in %s" % [opt("scenario", "journey"), issues.size(), _shot_n, out_dir])
	for n in notes:
		print("[QA] NOTE ", n)
	for i in issues:
		print("[QA] ISSUE ", i)
	var a := get_node_or_null("/root/Audio")
	if a != null and "_pool3d" in a:
		var consts: Dictionary = (a.get_script() as Script).get_script_constant_map()
		note("audio peaks: %s (limits: work %s, loops %s)" % [audio_peak, consts.get("WORK_CAP"), consts.get("MAX_LOOPS")])
		if consts.has("WORK_CAP") and int(audio_peak["work"]) > int(consts["WORK_CAP"]):
			issue("more work hits at once than WORK_CAP: %s" % audio_peak)
		if consts.has("MAX_LOOPS") and int(audio_peak["loops"]) > int(consts["MAX_LOOPS"]):
			issue("more construction loops than MAX_LOOPS: %s" % audio_peak)
	print("[QA] perf\n" + perf_report())
	print("[QA] RESULT %s" % ("PASS" if issues.is_empty() else "ISSUES"))
	return 0 if issues.is_empty() else 3


# --- services -------------------------------------------------------------------------------

func game() -> Node:
	return get_node_or_null("/root/Game")


func net() -> Node:
	return get_node_or_null("/root/Net")


func world() -> World:
	var g := game()
	return g.get("world") as World if g != null else null


func ui() -> GameUi:
	if app == null or not is_instance_valid(app):
		return null
	var h: Variant = app.get("hud_instance")
	return h as GameUi if h is GameUi and is_instance_valid(h) else null


func local_player() -> int:
	var n := net()
	var id := int(n.call("local_player_id")) if n != null else 0
	return id if id != 0 else 1


func my_town() -> Town:
	var u := ui()
	if u != null and u.town() != null:
		return u.town()
	var w := world()
	if w == null or w.towns.is_empty():
		return null
	return w.towns[World.sorted_ids(w.towns)[0]]


func top_screen() -> ShellScreen:
	return app.call("top_screen") as ShellScreen if app != null else null


# --- waiting --------------------------------------------------------------------------------

func frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func seconds(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


## Waits until `cond` is true (checked every frame); records an issue on timeout.
func until(cond: Callable, timeout_s: float, what: String, quiet: bool = false) -> bool:
	var t0 := Time.get_ticks_msec()
	while not bool(cond.call()):
		if float(Time.get_ticks_msec() - t0) / 1000.0 > timeout_s:
			if not quiet:
				issue("timed out after %d s waiting for: %s" % [int(timeout_s), what])
			return false
		await get_tree().process_frame
	return true


## Runs the game until the world tick passed `ticks` more (the UI keeps running).
func play_ticks(ticks: int, timeout_s: float = 600.0) -> bool:
	var w := world()
	if w == null:
		return false
	var goal := w.tick + ticks
	return await until(func() -> bool: return world() == null or world().tick >= goal, timeout_s, "tick %d" % goal)


# --- input ----------------------------------------------------------------------------------

## Viewport (canvas) position -> window pixels, which is what the OS delivers.
func to_window(p: Vector2) -> Vector2:
	return get_viewport().get_final_transform() * p


func control_center(c: Control) -> Vector2:
	return c.get_global_transform_with_canvas() * (c.size * 0.5)


func mouse_move(window_pos: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.position = window_pos
	e.global_position = window_pos
	Input.parse_input_event(e)
	Input.flush_buffered_events()


func mouse_click(window_pos: Vector2, button: MouseButton = MOUSE_BUTTON_LEFT, double: bool = false, shift: bool = false) -> void:
	mouse_move(window_pos)
	await get_tree().process_frame
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.position = window_pos
		e.global_position = window_pos
		e.button_index = button
		e.pressed = pressed
		e.double_click = double and pressed
		e.shift_pressed = shift
		e.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed and button == MOUSE_BUTTON_LEFT else 0
		Input.parse_input_event(e)
		Input.flush_buffered_events()
		await get_tree().process_frame


func key(code: Key, shift: bool = false) -> void:
	for pressed in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.physical_keycode = code
		e.pressed = pressed
		e.shift_pressed = shift
		Input.parse_input_event(e)
		Input.flush_buffered_events()
		await get_tree().process_frame


## Clicks a control with the mouse like a player. Buttons must report the press;
## otherwise something covers them (an issue), and the press is forced so the
## run can go on.
func click(c: Control, what: String = "") -> bool:
	if c == null or not is_instance_valid(c):
		issue("click target missing: %s" % what)
		return false
	if not c.is_visible_in_tree():
		issue("click target not visible: %s (%s)" % [what, c.get_path()])
		return false
	await frames(1)
	var hit := [false]
	var cb := func() -> void: hit[0] = true
	var btn := c as BaseButton
	if btn != null:
		btn.pressed.connect(cb)
		if btn.disabled:
			issue("button disabled: %s" % (what if what != "" else _label_of(c)))
	var p := to_window(control_center(c))
	await mouse_click(p)
	await frames(1)
	if btn != null:
		if btn.pressed.is_connected(cb):
			btn.pressed.disconnect(cb)
		if not hit[0] and not btn.disabled:
			var hov := get_viewport().gui_get_hovered_control()
			issue("mouse click did not reach '%s' (under the cursor: %s)" % [what if what != "" else _label_of(c),
					hov.get_path() if hov != null else "nothing"])
			if btn.toggle_mode:
				btn.button_pressed = true
			btn.pressed.emit()
			await frames(1)
		return true
	return true


func _label_of(c: Node) -> String:
	if c is Button and (c as Button).text != "":
		return (c as Button).text
	for ch in c.get_children():
		var t := _label_of(ch)
		if t != "":
			return t
	if c is Label:
		return (c as Label).text
	return str(c.name)


## A visible button whose text (or a label inside it) is `text` (translated).
func find_button(text: String, under: Node = null) -> BaseButton:
	var want := tr(text)
	var stack: Array[Node] = [under if under != null else get_tree().root]
	var found: BaseButton = null
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is CanvasItem and not (n as CanvasItem).visible:
			continue
		if n is BaseButton and (n as Control).is_visible_in_tree():
			if (n is Button and (n as Button).text == want) or _has_label(n, want):
				found = n as BaseButton
		for ch in n.get_children():
			stack.append(ch)
	return found


func _has_label(n: Node, text: String) -> bool:
	for ch in n.get_children():
		if ch is Label and (ch as Label).text == text:
			return true
		if not (ch is BaseButton) and _has_label(ch, text):
			return true
	return false


func click_text(text: String, under: Node = null) -> bool:
	var b := find_button(text, under)
	if b == null:
		issue("no visible button '%s'" % text)
		return false
	return await click(b, text)


# --- screenshots ----------------------------------------------------------------------------

func shot(name: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_MINIMIZED:
		note("window minimized, shot %s skipped" % name)
		return
	# A minimized or hidden window draws nothing: never wait for it forever.
	var drawn := [false]
	var cb := func() -> void: drawn[0] = true
	RenderingServer.frame_post_draw.connect(cb, CONNECT_ONE_SHOT)
	var t0 := Time.get_ticks_msec()
	while not drawn[0] and Time.get_ticks_msec() - t0 < 3000:
		await get_tree().process_frame
	if not drawn[0]:
		RenderingServer.frame_post_draw.disconnect(cb)
		note("nothing drawn, shot %s skipped" % name)
		return
	_perf_skip = 3
	var img := get_viewport().get_texture().get_image()
	if img == null:
		return
	if img.get_width() > SHOT_WIDTH and opt("full_res", "") == "":
		img.resize(SHOT_WIDTH, int(round(img.get_height() * float(SHOT_WIDTH) / img.get_width())), Image.INTERPOLATE_LANCZOS)
	_shot_n += 1
	var path := out_dir.path_join("%02d_%s.jpg" % [_shot_n, name])
	img.save_jpg(path, 0.86)
	print("[QA] shot ", path)


## Valley clock override for day/dusk/night shots (hour 0-24, < 0 = live).
func set_hour(h: float) -> void:
	var v: Variant = app.get("valley") if app != null else null
	if v is Node and "time_override" in v:
		(v as Node).set("time_override", h)


## Clean frame times for `secs` real seconds: no screenshots, no turbo.
func measure(label: String, secs: float) -> void:
	var back := stage
	var turbo := _turbo_ms
	_turbo_ms = 0.0
	var was := _perf_on
	_perf_on = true
	set_stage("perf " + label)
	await seconds(secs)
	_perf_on = was
	_turbo_ms = turbo
	set_stage(back)


# --- in-game helpers ------------------------------------------------------------------------

func hud_ready() -> bool:
	return app != null and int(app.get("state")) == 4 and ui() != null and app.get("loading") == null and world() != null


## The camera looks at a tile, close enough to place a building.
func look_at_tile(tile: Vector2, dist: float = 60.0) -> void:
	var u := ui()
	var rig := u.camera_rig()
	u.focus_tile(tile, false)
	if rig != null and "distance" in rig:
		rig.set("distance", dist)
		if rig.has_method("snap"):
			rig.call("snap")
	await frames(8)


## Places a building through the build bar and the 3D ghost (category tab,
## item button, R to rotate, mouse over the spot, left click). Returns the
## structure id or 0.
func place(id: String, near: Vector2i, radius: int = 18, expect_refusal: bool = false) -> int:
	var u := ui()
	var w := world()
	var t := my_town()
	var spot := SimSetup.find_spot(w, t, id, near, radius)
	if not bool(spot.get("ok", false)):
		issue("no free spot for %s near %s" % [id, near])
		return 0
	var cat := str(SimCatalog.building(id).get("category", ""))
	if u.build_bar.collapsed:
		await key(KEY_B)
	var tab: Button = u.build_bar._tabs.get(cat)
	if tab != null and u.build_bar.category != cat:
		await click(tab, "build tab " + cat)
	await frames(2)
	var item: Dictionary = u.build_bar._item_btns.get(id, {})
	if item.is_empty():
		issue("build bar has no item %s in %s" % [id, cat])
		return 0
	await click(item["button"], "build item " + id)
	if u.tool != "place" and u.tool != "road":
		issue("picking %s did not start the placement tool (tool=%s)" % [id, u.tool])
		return 0
	var rot := int(spot["rotation"])
	var guard := 0
	while u.build_tool.rotation != rot and guard < 4:
		await key(KEY_R)
		guard += 1
	var anchor: Vector2i = spot["tile"]
	var fp := SimCatalog.footprint(SimCatalog.building(id), rot)
	var center := anchor + Vector2i((fp.x - 1) / 2, (fp.y - 1) / 2)
	await look_at_tile(Vector2(center), 56.0)
	var before := w.structures_revision
	var ids_before := w.structures.keys()
	var sp := to_window(u.ghost.tile_to_screen(Vector2(center)))
	mouse_move(sp)
	await frames(3)
	if u.build_tool.hover != center:
		issue("ghost hover %s != target tile %s for %s (screen %s)" % [u.build_tool.hover, center, id, sp])
	await shot("ghost_" + id)
	await mouse_click(sp)
	await frames(4)
	var ok := await until(func() -> bool: return world().structures_revision != before, 5.0, "%s blueprint" % id, expect_refusal)
	if not ok:
		return 0
	for sid in world().structures:
		if not ids_before.has(sid) and (world().structures[sid] as Structure).type == id:
			return int(sid)
	return 0


# --- boot -----------------------------------------------------------------------------------

func _run() -> void:
	var packed := load(MAIN) as PackedScene
	app = packed.instantiate()
	get_tree().root.add_child(app)
	get_tree().current_scene = app
	await frames(2)
	match opt("scenario", "journey"):
		"journey":
			await QaJourney.new(self).run()
		"quick":
			await QaJourney.new(self).quick()
		"settings", "settings_verify":
			await QaSettings.new(self).run(opt("scenario", ""))
		"robust", "robust_quit":
			await QaRobust.new(self).run(opt("scenario", ""))
		"mp_host", "mp_client", "mp_join_late", "mp_dedicated_client":
			await QaMulti.new(self).run(opt("scenario", ""))
		"tutorial":
			await QaTutorial.new(self).run()
		_:
			issue("unknown scenario")
	finish()


## Splash (any key) -> main menu.
func to_menu() -> bool:
	set_stage("splash")
	await seconds(1.2)
	if top_screen() is SplashScreen:
		await shot("splash")
		await key(KEY_SPACE)
	return await until(func() -> bool: return top_screen() is MainMenu, 10.0, "main menu")


## Main menu -> New world -> options -> Found the valley -> in game.
func new_world(mode: String, size: int, preset: String, difficulty: String, shots: bool = true) -> bool:
	set_stage("new world dialog")
	if not await click_text("New world"):
		return false
	if not await until(func() -> bool: return top_screen() is NewWorldDialog, 5.0, "new world dialog"):
		return false
	var d := top_screen() as NewWorldDialog
	await seconds(0.5)
	await click(d.mode_cards.card(mode), "mode " + mode)
	await click(d.size_cards.card(str(size)), "size %d" % size)
	await click(d.preset_seg.button(preset), "preset " + preset)
	await click(d.difficulty_seg.button(difficulty), "difficulty " + difficulty)
	d.seed_edit.text = opt("seed", "4711")
	if mode != "solo":
		d.upnp_check.button_pressed = false
		d.player_edit.text = str(get_node("/root/Settings").get("player_name"))
		if mode == "coop" and opt("towns", "") != "" and d.towns_seg != null:
			await click(d.towns_seg.button(opt("towns", "own")), "towns " + opt("towns", "own"))
		if opt("port", "") != "":
			d.port_edit.text = opt("port", "")
		# Own towns need a world big enough for every player slot (simulation.md
		# §11a): keep the slots within what the chosen size holds, so the dialog
		# accepts the size the scenario asked for (the saved default is 8).
		if d.max_players != null and d.max_players.value > SimSetup.player_capacity(size):
			d.max_players.set_value(SimSetup.player_capacity(size))
			d.max_players.changed.emit(d.max_players.value)
	var o := d.options()
	if o["mode"] != mode or int(o["size"]) != size or o["preset"] != preset or o["difficulty"] != difficulty:
		issue("dialog options differ from the clicks: %s" % o)
	if shots:
		await shot("new_world_" + mode)
	set_stage("loading")
	await click(d.start_button, "Found the valley")
	await frames(10)
	if shots and app.get("loading") != null:
		await shot("loading")
	if not await until(hud_ready, 120.0, "game after loading"):
		return false
	await frames(10)
	return true
