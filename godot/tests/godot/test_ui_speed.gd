extends TestCase
## HUD speed controls (ui.md §9b, simulation.md §2a): buttons from
## Game.SPEEDS, key 4 = 10x, lock toggle, skip to morning by night only with
## the "Skipping to morning…" caption, slow-down toasts.

const AREAS := ["ui"]

var game: Node
var ui: GameUi


func after_each() -> void:
	if ui != null and is_instance_valid(ui):
		ui.free()
	if game != null and is_instance_valid(game):
		game.free()
	ui = null
	game = null


func _game_ui() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	game = load("res://src/autoload/game.gd").new()
	game.name = "Game"
	tree.root.add_child(game)
	game.call("start_new_world", 192, 31, "solo", [1])
	ui = (load("res://src/ui/game_ui.tscn") as PackedScene).instantiate() as GameUi
	ui.bind_game(game)
	tree.root.add_child(ui)
	ui.tutorial.persist = false
	ui.refresh_all()


func _key(code: Key) -> void:
	var k := InputEventKey.new()
	k.keycode = code
	k.pressed = true
	ui.call("_hotkey", k)


func _toast_texts() -> Array[String]:
	var out: Array[String] = []
	for n in ui.toasts.find_children("*", "Label", true, false):
		out.append((n as Label).text)
	return out


func test_speed_buttons_keys_lock_and_skip() -> void:
	_game_ui()
	var hud := ui.hud_top
	assert_eq(hud._speed_btns.keys(), [0, 1, 2, 5, 10], "pause, 1x, 2x, 5x, 10x from Game.SPEEDS")
	assert_eq((hud._speed_btns[10] as Button).text, "10×")
	_key(KEY_4)
	assert_eq(int(game.get("speed")), 10, "key 4 is 10x")
	# Lock.
	assert_false(hud._lock_btn.button_pressed, "unlocked by default")
	assert_eq(hud._lock_btn.tooltip_text, "Lock speed: keep this speed even when something happens")
	hud._lock_btn.emit_signal("pressed")
	assert_true(bool(game.get("speed_locked")), "locked")
	hud._lock_btn.emit_signal("pressed")
	assert_false(bool(game.get("speed_locked")), "unlocked again")
	# A slow-down toasts its reason.
	SimEvents.add(game.get("world"), "settlers_waiting", 0, "x")
	game.call("_check_events")
	assert_eq(int(game.get("speed")), 1, "slowed to 1x")
	assert_has(_toast_texts(), "Slowed down: settlers at the gate", "toast")
	# Skip: disabled by day with the reason, works at night (also key N).
	ui.refresh_all()
	assert_true(hud._skip_btn.disabled, "no skip at 07:00")
	assert_true(hud._skip_btn.tooltip_text.contains("20:00-05:00"), hud._skip_btn.tooltip_text)
	var w: World = game.get("world")
	Sim.run(w, posmod(21 * World.TICKS_PER_HOUR - w.tick, World.TICKS_PER_DAY))
	game.set("_event_seen", w.next_event_id - 1)
	game.call("set_speed_lock", true)
	ui.refresh_all()
	assert_false(hud._skip_btn.disabled, "skip at 21:00")
	_key(KEY_N)
	assert_true(bool(game.get("skipping")), "N skips to morning")
	ui.refresh_all()
	assert_true(hud._skip_btn.button_pressed, "skip button pressed while skipping")
	assert_eq(hud._date.text, "Skipping to morning…", "caption")
	_key(KEY_N)
	assert_false(bool(game.get("skipping")), "N again stops it")
