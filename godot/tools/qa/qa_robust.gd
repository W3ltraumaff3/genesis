class_name QaRobust
extends RefCounted
## QA scenario: robustness (ui.md §2.8, §9). `robust` plays a valley and
## tries to break it: alt-tab mute, window sizes, rapid speed changes,
## cancelling and demolishing during construction, saving during events,
## loading saves of older builds. `robust_quit quit_from=<screen>` closes the
## window from one screen; run_qa.py checks the exit for leaks and errors.

const QUIT_FROM := ["menu", "new_world", "settings", "join", "load", "loading", "game", "pause", "register", "dialog"]

var d: QaDriver


func _init(driver: QaDriver) -> void:
	d = driver


func run(which: String = "") -> void:
	if which == "robust_quit":
		await quit_from(d.opt("quit_from", "menu"))
		return
	if not await d.to_menu():
		return
	await _old_saves()
	if not await d.new_world("solo", 192, "wagon", "normal", false):
		return
	var u := d.ui()
	if u.tutorial.active:
		await d.click_text("Skip tutorial", u.tutorial)
	await _focus_mute()
	await _window_sizes()
	await _rapid_speed()
	await _cancel_and_demolish()
	await _save_during_events()
	d.set_stage("quit through the pause menu")
	d.opts["quit"] = "self"
	d.finish_report()
	await d.key(KEY_ESCAPE)
	if await d.until(func() -> bool: return d.top_screen() is PauseMenu, 3.0, "pause menu"):
		await d.click_text("Quit game")
		await d.frames(5)
		# The last action presses Quit without awaiting anything afterwards: a
		# coroutine still waiting at exit would show up in the leak report.
		var q := d.find_button("Quit")
		if q != null:
			q.pressed.emit()
			return
	d.issue("no Quit confirmation in the pause menu")


## Alt-tab: the master bus mutes while unfocused (setting on) and comes back.
func _focus_mute() -> void:
	d.set_stage("alt-tab mute")
	var root := d.get_tree().root
	root.propagate_notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	await d.frames(3)
	if not AudioServer.is_bus_mute(0):
		d.issue("master bus not muted while the game is in the background")
	root.propagate_notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	await d.frames(3)
	if AudioServer.is_bus_mute(0):
		d.issue("master bus still muted after coming back")


## Window sizes: 720p, 1440p, back to 1080p; the HUD and a panel each time.
func _window_sizes() -> void:
	for sz: Vector2i in [Vector2i(1280, 720), Vector2i(2560, 1440), Vector2i(1600, 900)]:
		d.set_stage("window %dx%d" % [sz.x, sz.y])
		# The game starts maximized (project setting): a size needs windowed mode.
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		await d.frames(2)
		DisplayServer.window_set_size(sz)
		await d.seconds(1.5)
		var real := DisplayServer.window_get_size()
		if real != sz:
			d.note("window is %s (asked %s; the screen may be smaller)" % [real, sz])
		await d.key(KEY_P)
		await d.frames(10)
		await d.shot("register_%dx%d" % [sz.x, sz.y])
		await d.key(KEY_ESCAPE)
		var t := d.my_town()
		d.ui().select_structure(int(SimTowns.index(d.world(), t.id)["all"][0]), true)
		await d.frames(15)
		await d.shot("hud_%dx%d" % [sz.x, sz.y])
		d.ui().select("", 0)
		_check_on_screen()
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	await d.seconds(1.0)


## Every visible HUD panel lies inside the window.
func _check_on_screen() -> void:
	var u := d.ui()
	var vp := u.view_size()
	for c: Control in [u.hud_top, u.build_bar, u.overlay_bar, u.powers.quick_panel, u.left_column, u.right_column]:
		if c == null or not c.is_visible_in_tree():
			continue
		var r := Rect2(c.position, c.size)
		if r.position.x < -1.0 or r.position.y < -1.0 or r.end.x > vp.x + 1.0 or r.end.y > vp.y + 1.0:
			d.issue("%s outside the %s view: %s" % [c.name, vp, r])
	var bb := Rect2(u.build_bar.position, u.build_bar.size)
	var qp := Rect2(u.powers.quick_panel.position, u.powers.quick_panel.size)
	var ob := Rect2(u.overlay_bar.position, u.overlay_bar.size)
	if bb.intersects(qp) or bb.intersects(ob):
		d.issue("build bar overlaps a corner bar at %s: build %s quick %s overlays %s" % [vp, bb, qp, ob])


func _rapid_speed() -> void:
	d.set_stage("rapid speed changes")
	var keys: Array[Key] = [KEY_1, KEY_4, KEY_SPACE, KEY_2, KEY_3, KEY_SPACE, KEY_4, KEY_1]
	for i in 60:
		var e := InputEventKey.new()
		e.keycode = keys[i % keys.size()]
		e.physical_keycode = e.keycode
		e.pressed = true
		Input.parse_input_event(e)
		var r := e.duplicate() as InputEventKey
		r.pressed = false
		Input.parse_input_event(r)
		if i % 3 == 0:
			await d.frames(1)
	await d.frames(5)
	var hud_speed: int = d.ui().hud_top._last_speed
	d.note("speed after the storm: game %d, HUD %d" % [int(d.game().get("speed")), hud_speed])
	await d.key(KEY_2)
	if int(d.game().get("speed")) != 2:
		d.issue("speed 2 not set after rapid changes (%d)" % int(d.game().get("speed")))


func _cancel_and_demolish() -> void:
	d.set_stage("cancel during construction")
	var u := d.ui()
	var w := d.world()
	var t := d.my_town()
	var wood0 := SimTowns.stock(t, "wood")
	var sid := await d.place("cottage", t.center + Vector2i(4, 6))
	if sid == 0:
		return
	await d.key(KEY_4)
	await d.until(func() -> bool:
		var s: Structure = d.world().structures.get(sid)
		return s == null or s.progress > 0.1 or int(s.delivered.get("wood", 0)) > 0, 120.0, "construction started")
	await d.key(KEY_SPACE)
	u.select_structure(sid, true)
	await d.frames(15)
	await d.shot("cancel_site_inspector")
	var cancel := d.find_button("Cancel", u.inspector)
	if cancel == null:
		d.issue("no Cancel button on a site in the inspector")
	else:
		await d.click(cancel, "Cancel site")
		await d.frames(10)
		if w.structures.has(sid):
			d.issue("site still there after Cancel")
		d.note("wood %d -> %d after cancelling" % [wood0, SimTowns.stock(t, "wood")])
	# Demolish tool (X) on a fresh blueprint: two clicks.
	d.set_stage("demolish tool")
	var sid2 := await d.place("cottage", t.center + Vector2i(-4, 7))
	if sid2 != 0:
		await d.key(KEY_X)
		var s2: Structure = w.structures[sid2]
		var tile := s2.tile
		var sp := d.to_window(u.ghost.tile_to_screen(Vector2(tile)))
		d.mouse_move(sp)
		await d.frames(3)
		await d.mouse_click(sp)
		await d.shot("demolish_armed")
		await d.mouse_click(sp)
		await d.frames(10)
		if w.structures.has(sid2):
			d.issue("blueprint still there after the demolish tool's second click")
	# Delete on a finished building (the woodcutter's lodge or any workplace).
	d.set_stage("demolish finished")
	var victim := 0
	for k in SimTowns.index(w, t.id)["all"]:
		var s: Structure = w.structures[k]
		if s.state == Structure.State.DONE and s.type == "stockpile":
			continue
		if s.state == Structure.State.DONE and not SimCatalog.is_road(SimCatalog.building(s.type)) and s.type != "shrine":
			victim = int(k)
	if victim != 0:
		u.select_structure(victim, true)
		await d.frames(10)
		await d.key(KEY_DELETE)
		await d.frames(5)
		await d.shot("demolish_finished")
		await d.key(KEY_SPACE)
		await d.play_ticks(120, 60.0)
		await d.key(KEY_SPACE)
	await d.key(KEY_SPACE)


## F5 and autosaves while cards, miracles and construction are in flight.
func _save_during_events() -> void:
	d.set_stage("save during events")
	d.set_bot("greedy")
	await d.key(KEY_4)
	for i in 6:
		d._turbo_ms = 12.0
		await d.seconds(4.0)
		d._turbo_ms = 0.0
		await d.key(KEY_F5)
		await d.frames(3)
		d.app.set("autosave_left", 0.0)
		await d.frames(3)
	d.set_bot("")
	var saves := ShellSaves.list()
	d.note("saves now: %d" % saves.size())
	if saves.is_empty():
		d.issue("no save written by F5 or autosave")


## Saves of older builds (copied by run_qa.py into user://worlds as
## old_*.genesis) and a version-1 file made here appear in Load world and play.
func _old_saves() -> void:
	d.set_stage("old saves")
	var dir := "user://worlds"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var w := SimSetup.start_new_world(192, 99, "solo", [1], "wagon")
	var save_script := load("res://src/autoload/save.gd") as GDScript
	var v1 := str(save_script.get_script_constant_map()["MAGIC"]).to_ascii_buffer()
	var sb := var_to_bytes({})
	var head := PackedByteArray()
	head.resize(8)
	head.encode_u32(0, 1)
	head.encode_u32(4, sb.size())
	v1.append_array(head)
	v1.append_array(sb)
	v1.append_array(SimCodec.encode(w))
	var f := FileAccess.open(dir.path_join("old_v1_format.genesis"), FileAccess.WRITE)
	f.store_buffer(v1)
	f.close()
	var names: Array[String] = []
	for e in ShellSaves.list():
		names.append(str(e["name"]))
	d.note("saves listed: %s" % ", ".join(names))
	for n in names:
		if not n.begins_with("old_"):
			continue
		var ok := bool(d.game().call("load_saved", n))
		if not ok:
			d.issue("old save %s does not load" % n)
		else:
			d.note("old save %s loads: tick %d, %d people" % [n, d.world().tick, d.world().people.size()])
		d.game().call("close_world")
	# One of them through the real Load world flow.
	if names.has("old_v1_format"):
		await d.click_text("Load world")
		if await d.until(func() -> bool: return d.top_screen() is LoadDialog, 3.0, "load dialog"):
			await d.seconds(0.6)
			await d.shot("load_dialog_old_saves")
			await d.key(KEY_ESCAPE)


# --- quitting from every screen ---------------------------------------------------------------

func quit_from(where: String) -> void:
	d.set_stage("quit from " + where)
	if not await d.to_menu():
		return
	match where:
		"new_world":
			await d.click_text("New world")
		"settings":
			await d.click_text("Settings")
		"join":
			await d.click_text("Join game")
		"load":
			await d.click_text("Load world")
		"loading", "game", "pause", "register", "dialog":
			var opts := {"name": "Quit test", "size": 192, "seed": 5, "preset": "wagon", "mode": "solo", "difficulty": "normal"}
			d.app.call("start_new_world", opts)
			if where == "loading":
				await d.frames(8)
			else:
				await d.until(d.hud_ready, 60.0, "game")
				await d.seconds(1.0)
	match where:
		"pause":
			await d.key(KEY_ESCAPE)
		"register":
			await d.key(KEY_P)
		"dialog":
			await d.key(KEY_ESCAPE)
			await d.frames(5)
			await d.click_text("Quit game")
	await d.seconds(1.0)
	await d.shot("before_quit_" + where)
	d.opts["quit"] = "self"
	d.finish_report()
	# The window's close button (nothing awaited afterwards, see above).
	d.get_tree().root.propagate_notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
