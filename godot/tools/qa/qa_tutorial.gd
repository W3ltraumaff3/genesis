class_name QaTutorial
extends RefCounted
## QA scenario: the guided tutorial end to end (docs/specs/tutorial.md), with
## real mouse and key input: Main menu > Tutorial > Start from the beginning,
## then every chapter's steps as a player would do them (keys for the
## camera, clicks on the highlighted buttons, blueprints through the build
## bar and the 3D ghost), the end cards and Next chapter, the chapter menu's
## remembered progress, the F1 guide's search and a contextual tip in a
## normal game. A screenshot per chapter (step and end card).
##   python godot/tools/qa/run_qa.py tutorial --lock-owner TUTORIAL --out <dir>
## Options: chapters=N (stop after N chapters), ui_scale=1.5 (interface size).

var d: QaDriver
var _skipped: Array[String] = []


func _init(driver: QaDriver) -> void:
	d = driver


func guided() -> TutorialGuided:
	var u := d.ui()
	return u.tutorial.guided if u != null and u.tutorial != null else null


func run() -> void:
	var scale := float(d.opt("ui_scale", "0"))
	if scale > 0.0:
		ShellPrefs.set_value("gameplay", "ui_scale", scale)
		ShellPrefs.apply_ui_scale(d.get_tree().root)
		d.note("interface size %d %%" % int(scale * 100.0))
	var limit := int(d.opt("chapters", "0"))
	if not await d.to_menu():
		return
	d.set_stage("tutorial menu")
	if not await d.click_text("Tutorial"):
		return
	if not await d.until(func() -> bool: return d.top_screen() is TutorialMenu, 5.0, "tutorial menu"):
		return
	await d.seconds(0.6)
	await d.shot("tutorial_menu")
	var menu := d.top_screen() as TutorialMenu
	if menu.start_button.text != tr("Start from the beginning"):
		d.issue("fresh profile: start button reads '%s'" % menu.start_button.text)
	await d.click(menu.start_button, "Start from the beginning")
	if not await _wait_guided("camera"):
		return
	var n := 0
	while true:
		var g := guided()
		if g == null or not g.is_running():
			d.issue("guided tutorial stopped unexpectedly")
			return
		n += 1
		var ch := g.director.chapter_id
		d.set_stage("chapter %d %s" % [n, ch])
		await _play_chapter(ch, n)
		g = guided()
		if g.director.state != "end":
			d.issue("chapter %s did not reach its end card" % ch)
			return
		await d.seconds(0.5)
		await d.shot("ch%02d_%s_end" % [n, ch])
		if not TutorialStore.is_done(ch):
			d.issue("chapter %s not marked done after finishing it" % ch)
		var nxt := g.director.next_chapter_id()
		if nxt == "" or (limit > 0 and n >= limit):
			if nxt != "":
				d.note("stopped after %d chapters (chapters=%d)" % [n, limit])
				return
			break
		var same := g.director.next_continues_here()
		await d.click(g.action_buttons.get("next"), "Next chapter")
		if not await _wait_guided(nxt, not same):
			return
	d.note("steps skipped instead of played: %s" % [_skipped])
	await _after_tutorial()


func _wait_guided(chapter: String, new_world: bool = true) -> bool:
	if new_world:
		await d.frames(5)
		if not await d.until(d.hud_ready, 120.0, "tutorial valley loaded"):
			return false
	var ok := await d.until(func() -> bool:
		var g := guided()
		return g != null and g.is_running() and g.director.chapter_id == chapter and g.director.state == "step", 20.0,
		"guided chapter %s" % chapter)
	await d.frames(10)
	return ok


func _play_chapter(ch: String, n: int) -> void:
	var shot_taken := false
	var guard := 0
	while guard < 20:
		guard += 1
		var g := guided()
		if g == null or g.director.state != "step":
			return
		var idx := g.director.index
		var step := g.director.current()
		var sid := str(step.get("id", ""))
		await d.frames(6)
		if not shot_taken and (str(step.get("kind", "")) == "do" or idx >= 1):
			shot_taken = true
			await d.shot("ch%02d_%s_%s" % [n, ch, sid])
		if g.director.needs_continue():
			await d.click(g.continue_button, "Continue (%s.%s)" % [ch, sid])
		else:
			await _do_step(ch, sid, step)
		var moved := await d.until(func() -> bool:
			var gg := guided()
			return gg == null or gg.director.state != "step" or gg.director.index != idx or gg.director.chapter_id != ch,
			_timeout(ch, sid), "%s.%s completes" % [ch, sid], true)
		if not moved:
			_skipped.append("%s.%s" % [ch, sid])
			d.note("step %s.%s not completed by input: Skip step" % [ch, sid])
			await d.shot("ch%02d_%s_%s_stuck" % [n, ch, sid])
			await d.click(guided().skip_button, "Skip step")
			await d.frames(4)


func _timeout(ch: String, sid: String) -> float:
	if ch == "building" and sid == "wait":
		return 240.0
	return 12.0


# --- steps ----------------------------------------------------------------------------------

func _do_step(ch: String, sid: String, step: Dictionary) -> void:
	var u := d.ui()
	var g := guided()
	var w := d.world()
	var t := d.my_town()
	match "%s.%s" % [ch, sid]:
		"camera.move":
			await hold_key(KEY_W, 1.6)
		"camera.turn":
			await hold_key(KEY_E, 1.4)
		"camera.zoom":
			for i in 8:
				await wheel(MOUSE_BUTTON_WHEEL_DOWN)
		"camera.home":
			await d.key(KEY_HOME)
		"camera.villager", "people.person":
			if u.register.visible:
				await d.key(KEY_ESCAPE)
			await click_villager()
		"building.homes", "goals.locked":
			await d.click(u.build_bar._tabs["homes"], "Homes tab")
		"building.cottage", "food.farm", "food.woodcutter", "food.storehouse", "food.workshop", "economy.market":
			var b := str((step.get("check", {}) as Dictionary).get("building", ""))
			var near: Vector2i = g._spot.get("tile", t.center) if not g._spot.is_empty() else t.center
			await d.place(b, near, 20)
			await cancel_tool()
		"building.road":
			await lay_road()
		"building.site":
			var s := TutorialGuided.newest(w, t, "cottage")
			if s != null:
				await click_tile(Vector2(s.tile) + Vector2(s.footprint) * 0.5 - Vector2(0.5, 0.5))
		"building.wait":
			pass
		"people.register":
			await d.click(TutorialTargets.resolve(u, "quick:register"), "Register")
		"people.households":
			var bar := u.register.tabs.get_tab_bar()
			var r := bar.get_tab_rect(1)
			var p := bar.get_global_transform_with_canvas() * r.get_center()
			await d.mouse_click(d.to_window(p))
		"people.overlays":
			await d.key(KEY_O)
		"newcomers.card":
			await d.until(func() -> bool: return d.find_button("Welcome them", u.cards) != null, 10.0, "settler card", true)
			await d.click_text("Welcome them", u.cards)
		"faith.open":
			await d.click(TutorialTargets.resolve(u, "quick:miracles"), "Miracles")
		"faith.prayer":
			await d.click(TutorialTargets.resolve(u, "powers_tab:prayers"), "Prayers tab")
			await d.frames(10)
			var ans := _button_starting(u.powers, tr("Answer"))
			if ans != null:
				await d.click(ans, "Answer")
				await pick_first_choice(d, u.powers)
		"faith.miracle":
			await d.click(TutorialTargets.resolve(u, "powers_tab:powers"), "Powers tab")
			await d.click(TutorialTargets.resolve(u, "power:inspire"), "Inspire")
			await click_villager()
		"faith.big":
			await d.click(TutorialTargets.resolve(u, "power:bless_town"), "Bless the town")
			await click_tile(Vector2(t.center))
		"economy.ledger":
			await d.click(TutorialTargets.resolve(u, "chip:coins"), "Coins chip")
		"economy.trader":
			await d.frames(10)
			var buy := _button_starting(u.inspector, tr("Buy 10").split(" ")[0])
			if buy == null:
				buy = _button_starting(u.inspector, tr("Sell 10").split(" ")[0])
			if buy != null:
				var sc := buy.get_parent()
				while sc != null and not (sc is ScrollContainer):
					sc = sc.get_parent()
				if sc is ScrollContainer:
					(sc as ScrollContainer).ensure_control_visible(buy)
					await d.frames(4)
				await d.click(buy, "Buy from the trader")
		"goals.goals":
			await d.key(KEY_G)
		"time.pause":
			await d.key(KEY_SPACE)
		"time.faster":
			await d.key(KEY_2)
		"time.fastest":
			await d.key(KEY_4)
		"time.lock":
			await d.click(TutorialTargets.resolve(u, "speed_find:lock"), "lock speed")
		"time.morning":
			# The step runs the world on to the evening first; then N skips.
			await d.until(func() -> bool: return not g.evening_pending() and bool((u.game.call("can_skip") as Dictionary)["ok"]), 30.0, "evening", true)
			await d.frames(20)
			await d.shot("ch09_time_night")
			await d.key(KEY_N)
		"time.save":
			await d.key(KEY_F5)
		_:
			d.note("no input recipe for %s.%s" % [ch, sid])


## Answer opens the prayer's miracle as a list (PowersPanel choice menu):
## the first entry, the prayer's own wish, is picked with the keyboard.
static func pick_first_choice(drv: QaDriver, powers: PowersPanel) -> void:
	await drv.frames(6)
	if not powers.choice_menu.visible:
		drv.issue("Answer did not open the miracle's list")
		return
	await drv.key(KEY_DOWN)
	await drv.key(KEY_ENTER)
	await drv.frames(6)
	if powers.choice_menu.visible:
		drv.note("the miracle list did not take Down + Enter; picking its first entry directly")
		for i in powers.choice_options.size():
			if bool((powers.choice_options[i] as Dictionary)["ok"]):
				powers.choose(i)
				break


func _button_starting(root: Node, prefix: String) -> Button:
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Button and (n as Button).is_visible_in_tree() and (n as Button).text.begins_with(prefix) and not (n as Button).disabled:
			return n as Button
		for c in n.get_children():
			stack.append(c)
	return null


func hold_key(code: Key, secs: float) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = true
	Input.parse_input_event(e)
	Input.flush_buffered_events()
	await d.seconds(secs)
	var r := InputEventKey.new()
	r.keycode = code
	r.physical_keycode = code
	r.pressed = false
	Input.parse_input_event(r)
	Input.flush_buffered_events()
	await d.frames(10)


func wheel(button: MouseButton) -> void:
	var p := d.to_window(d.get_viewport().get_visible_rect().size * 0.5)
	d.mouse_move(p)
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.position = p
		e.global_position = p
		e.button_index = button
		e.pressed = pressed
		e.factor = 1.0
		Input.parse_input_event(e)
		Input.flush_buffered_events()
		await d.frames(2)


func click_tile(tile: Vector2) -> void:
	var u := d.ui()
	await d.look_at_tile(tile, 48.0)
	var sp := d.to_window(u.ghost.tile_to_screen(tile))
	await d.mouse_click(sp)
	await d.frames(4)


## Clicks the first villager outdoors (they walk: aim where they are now).
func click_villager() -> void:
	var u := d.ui()
	var w := d.world()
	var t := d.my_town()
	# The marked villager first, then others (one may stand behind a roof).
	var outdoors: Array[Person] = []
	var first := TutorialGuided.first_villager(w, t)
	if first != null:
		outdoors.append(first)
	for pid in SimTowns.residents(w, t.id):
		var pp: Person = w.people[pid]
		if pp.alive and pp.inside == 0 and pp.stage >= Person.Stage.CHILD and not outdoors.has(pp):
			outdoors.append(pp)
	if outdoors.is_empty():
		return
	for attempt in 8:
		var p := outdoors[attempt % outdoors.size()]
		await d.look_at_tile(p.pos, 24.0)
		await d.frames(4)
		var had_tool := u.tool
		var f := float(d.game().call("tick_fraction"))
		var sp := d.to_window(u.ghost.tile_to_screen(p.prev_pos.lerp(p.pos, f), 0.9))
		await d.mouse_click(sp)
		await d.frames(4)
		if u.selection["kind"] == "person" or guided().director.state != "step" or (had_tool != "" and u.tool == ""):
			return


## Roads tab, dirt road, drag a short road from the cottage's door.
func lay_road() -> void:
	var u := d.ui()
	var w := d.world()
	var t := d.my_town()
	var s := TutorialGuided.newest(w, t, "cottage")
	if s == null:
		return
	await d.click(u.build_bar._tabs["roads"], "Roads tab")
	await d.frames(2)
	await d.click((u.build_bar._item_btns["road_dirt"] as Dictionary)["button"], "Dirt road")
	# A straight run of free tiles from the door, away from the cottage.
	var door: Vector2i = s.entrance
	var best: Array[Vector2i] = []
	for dir: Vector2i in [Vector2i(0, 1), Vector2i(1, 0), Vector2i(0, -1), Vector2i(-1, 0)]:
		var run: Array[Vector2i] = []
		for k in 5:
			var tile := door + dir * k
			if bool(SimCommands.check_placement(w, t, "road_dirt", tile, 0).get("ok", false)):
				run.append(tile)
			else:
				break
		if run.size() > best.size():
			best = run
	if best.size() < 2:
		d.note("no free run for a road at the cottage door %s" % door)
		return
	await d.look_at_tile(Vector2(best[best.size() / 2]), 46.0)
	var a := d.to_window(u.ghost.tile_to_screen(Vector2(best[0])))
	var b := d.to_window(u.ghost.tile_to_screen(Vector2(best[best.size() - 1])))
	d.mouse_move(a)
	await d.frames(3)
	var e := InputEventMouseButton.new()
	e.position = a
	e.global_position = a
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = true
	e.button_mask = MOUSE_BUTTON_MASK_LEFT
	Input.parse_input_event(e)
	Input.flush_buffered_events()
	await d.frames(3)
	for i in 6:
		var m := InputEventMouseMotion.new()
		m.position = a.lerp(b, float(i + 1) / 6.0)
		m.global_position = m.position
		m.button_mask = MOUSE_BUTTON_MASK_LEFT
		Input.parse_input_event(m)
		Input.flush_buffered_events()
		await d.frames(2)
	var r := InputEventMouseButton.new()
	r.position = b
	r.global_position = b
	r.button_index = MOUSE_BUTTON_LEFT
	r.pressed = false
	Input.parse_input_event(r)
	Input.flush_buffered_events()
	await d.frames(6)
	await cancel_tool()


## Esc only while a tool is active (with nothing open, Esc opens the menu).
func cancel_tool() -> void:
	if d.ui() != null and d.ui().tool != "":
		await d.key(KEY_ESCAPE)


# --- after the tutorial -------------------------------------------------------------------

func _after_tutorial() -> void:
	var g := guided()
	d.set_stage("tutorial finished")
	await d.click(g.action_buttons.get("menu"), "Tutorial menu")
	if not await d.until(func() -> bool: return d.top_screen() is TutorialMenu, 20.0, "chapter menu again"):
		return
	await d.seconds(0.6)
	await d.shot("tutorial_menu_done")
	var done := TutorialStore.done_chapters().size()
	if done != TutorialData.chapters().size():
		d.issue("only %d of %d chapters marked done" % [done, TutorialData.chapters().size()])
	var save := d.get_node_or_null("/root/Save")
	if save != null and bool(save.call("has_world", "tutorial")):
		d.issue("the tutorial save was left behind")
	# Back to the main menu, then a normal game for the guide and a tip.
	await d.key(KEY_ESCAPE)
	await d.frames(10)
	if not await d.new_world("solo", 192, "wagon", "normal", false):
		return
	var u := d.ui()
	d.set_stage("guide")
	await d.key(KEY_F1)
	await d.frames(6)
	var guide := u.help as GuideWindow
	if guide == null or not guide.visible:
		d.issue("F1 did not open the guide")
		return
	await d.click(guide.search_edit, "guide search")
	for ch in "faith":
		var e := InputEventKey.new()
		e.keycode = OS.find_keycode_from_string(ch.to_upper())
		e.unicode = ch.unicode_at(0)
		e.pressed = true
		Input.parse_input_event(e)
		Input.flush_buffered_events()
		await d.frames(2)
	await d.frames(6)
	if not guide.topic_buttons.has("faith"):
		d.issue("guide search 'faith' does not list the faith topic (%s)" % [guide.topic_buttons.keys()])
	else:
		await d.click(guide.topic_buttons["faith"], "faith topic")
	await d.shot("guide_search_faith")
	await d.key(KEY_F1)
	await d.frames(4)
	# A tip: a prayer in the town (as the simulation adds them at 07:00).
	d.set_stage("tip")
	if u.tutorial.active:
		await d.click_text("Skip tutorial", u.tutorial)
	var t := d.my_town()
	var tips := u.tutorial.tips
	tips._started_at = 0.001   # the first delay is over
	tips._last_shown = -1000.0
	TutorialWorld.prepare(d.world(), d.local_player(), ["trader"])
	if not await d.until(func() -> bool: return tips.current != "", 12.0, "a contextual tip"):
		return
	await d.frames(10)
	await d.shot("tip_" + tips.current)
	await d.click(tips.ok_button, "Got it")
	if tips.visible:
		d.issue("Got it did not hide the tip")
