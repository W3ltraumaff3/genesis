extends TestCase
## Game speed (simulation.md §2a): the speed list and the old 20x, auto
## slow-down per event kind, the speed lock, skip to morning, clients.

const AREAS := ["sim"]

var game: Node
var toasts: Array[String] = []


func before_each() -> void:
	toasts.clear()
	game = load("res://src/autoload/game.gd").new()
	game._ready()
	game.slowed_down.connect(func(t: String) -> void: toasts.append(t))


func after_each() -> void:
	if game != null and is_instance_valid(game):
		game.free()
	game = null


func _world() -> World:
	return game.start_new_world(192, 151, "solo", [1])


## A fresh event of `kind` seen by Game's per-tick check.
func _event(kind: String) -> void:
	var w: World = game.world
	SimEvents.add(w, kind, 0, "Something happened")
	game.call("_check_events")


## Runs the world (paused clock) until hour `h` of a day.
func _run_to_hour(h: int) -> void:
	var w: World = game.world
	var target := posmod(h * World.TICKS_PER_HOUR - w.tick, World.TICKS_PER_DAY)
	Sim.run(w, target)
	game.set("_event_seen", w.next_event_id - 1)


func test_speed_list_and_old_twenty() -> void:
	var gs: GDScript = load("res://src/autoload/game.gd")
	assert_eq(gs.SPEEDS, [0, 1, 2, 5, 10] as Array[int], "pause, 1x, 2x, 5x, 10x")
	assert_eq(gs.normalize_speed(20), 10, "an old 20x becomes 10x")
	assert_eq(gs.normalize_speed(5), 5, "listed speeds stay")
	assert_eq(gs.normalize_speed(7), -1, "unknown speeds are rejected")
	_world()
	game.set_speed(4)
	assert_eq(int(game.speed), 10, "index 4 is 10x")
	game.set_speed(20)
	assert_eq(int(game.speed), 10, "20 asked: 10x")
	game.set_speed(7)
	assert_eq(int(game.speed), 10, "7 ignored")
	var r: Dictionary = game.control_command(1, {"type": "set_speed", "speed": 20})
	assert_true(bool(r["ok"]) and int(game.speed) == 10, "a client's old 20x request maps to 10x: %s" % r)
	assert_eq(str(game.control_command(1, {"type": "set_speed", "speed": 3})["code"]), "bad_command", "3x is not a speed")


func test_auto_slow_down_per_event_kind() -> void:
	_world()
	var slowing: Dictionary = SimCatalog.bal("speed.slow_down", {})
	assert_true(slowing.size() >= 15, "the list is data")
	for kind in slowing:
		game.set_speed(5)
		toasts.clear()
		_event(str(kind))
		if bool(slowing[kind]):
			assert_eq(int(game.speed), 1, "%s slows down" % kind)
			assert_eq(toasts.size(), 1, "%s: one toast" % kind)
			assert_true(toasts[0].begins_with("Slowed down: "), toasts[0])
		else:
			assert_eq(int(game.speed), 5, "%s keeps the speed" % kind)
			assert_true(toasts.is_empty(), "%s: no toast" % kind)
	for kind in ["settlers_waiting", "petition", "birth", "death", "wedding", "feud_started", "first_built", "tier_up",
			"goal", "trader", "player_arrived", "fire", "outbreak"]:
		assert_true(game.slows_down(kind), "%s is interesting" % kind)
	assert_false(game.slows_down("insult"), "small talk is not")
	assert_false(game.slows_down("no_such_kind"), "unknown kinds keep the speed")
	game.set_speed(10)
	toasts.clear()
	_event("settlers_waiting")
	assert_eq(toasts, ["Slowed down: settlers at the gate"] as Array[String], "the reason in the toast")
	assert_eq(str(game.clock_state()["why"]), "Slowed down: settlers at the gate", "and in the clock")
	# 1x and pause stay as they are.
	game.set_speed(0)
	_event("birth")
	assert_eq(int(game.speed), 0, "a paused world stays paused")
	game.set_speed(1)
	toasts.clear()
	_event("birth")
	assert_true(toasts.is_empty(), "nothing to slow at 1x")


func test_slow_down_from_a_real_tick() -> void:
	var w := _world()
	game.set_speed(5)
	# A first building of its type finishing during a tick.
	var town: Town = w.towns[World.sorted_ids(w.towns)[0]]
	Sim.step(w)   # after the founding tick (start buildings are no news)
	game.set("_event_seen", w.next_event_id - 1)   # e.g. the 07:00 prayer
	var spot := SimSetup.find_spot(w, town, "well", town.center, 20)
	SimConstruction.create_done(w, town, "well", spot["tile"], spot["rotation"], 1)
	assert_eq(SimEvents.count(w, "first_built"), 1, "the first well is news")
	game.step_tick()
	assert_eq(int(game.speed), 1, "slowed down at the tick")
	assert_true(toasts.size() >= 1 and toasts[0] == "Slowed down: a new building", "why: %s" % [toasts])
	# The second well is not.
	var spot2 := SimSetup.find_spot(w, town, "well", town.center + Vector2i(6, 0), 20)
	var s2 := SimConstruction.create_done(w, town, "well", spot2["tile"], spot2["rotation"], 1)
	assert_true(s2 != null, "second well")
	assert_eq(SimEvents.count(w, "first_built"), 1, "only the first of a type")


func test_lock_prevents_slow_down() -> void:
	_world()
	game.set_speed_lock(true)
	assert_true(bool(game.clock_state()["locked"]), "lock in the clock")
	game.set_speed(10)
	_event("death")
	assert_eq(int(game.speed), 10, "locked: the speed stays")
	assert_true(toasts.is_empty(), "no toast")
	assert_true(bool(game.control_command(1, {"type": "set_speed_lock", "locked": false})["ok"]), "unlock by command")
	assert_false(game.speed_locked, "unlocked")
	_event("death")
	assert_eq(int(game.speed), 1, "unlocked: slows down again")


func test_skip_to_morning_ends_at_morning_and_restores_speed() -> void:
	_world()
	var c: Dictionary = game.can_skip()
	assert_eq(str(c["code"]), "not_night", "07:00 is not night")
	assert_true(str(c["reason"]).contains("20:00-05:00"), c["reason"])
	assert_false(bool(game.skip_to_morning()["ok"]), "refused by day")
	_run_to_hour(22)
	game.set_speed(2)
	game.set_speed_lock(true)   # no births or prayers in between may stop it here
	var r: Dictionary = game.skip_to_morning()
	assert_true(bool(r["ok"]), "at 22:00: %s" % r)
	assert_true(game.skipping and bool(game.clock_state()["skipping"]), "skipping")
	assert_eq(str(game.can_skip()["code"]), "already_skipping", "once")
	var frames := 0
	while game.skipping and frames < 5000:
		game._process(0.016)
		frames += 1
	var w: World = game.world
	assert_false(game.skipping, "the skip ended (%d frames)" % frames)
	assert_eq(w.tick % World.TICKS_PER_DAY, 7 * World.TICKS_PER_HOUR, "at 07:00")
	assert_eq(int(game.speed), 2, "back to 2x")
	assert_true(frames > 1, "time-sliced over frames (%d)" % frames)


func test_skip_from_pause_and_by_hand() -> void:
	_world()
	_run_to_hour(3)
	game.set_speed(0)
	assert_true(bool(game.control_command(1, {"type": "skip_to_morning"})["ok"]), "at 03:00, by command")
	assert_eq(int(game.speed), 1, "a paused world skips")
	assert_true(bool(game.control_command(1, {"type": "cancel_skip"})["ok"]), "stop by hand")
	assert_false(game.skipping, "stopped")
	assert_eq(int(game.speed), 1, "back to 1x (it was paused)")
	assert_true(bool(game.skip_to_morning()["ok"]), "again")
	game.set_speed(5)
	assert_false(game.skipping, "choosing a speed ends the skip")


func test_skip_cancelled_by_an_event() -> void:
	_world()
	_run_to_hour(23)
	game.set_speed(5)
	assert_true(bool(game.skip_to_morning()["ok"]), "skipping")
	_event("birth")
	assert_false(game.skipping, "a birth stops the skip")
	assert_eq(int(game.speed), 1, "at 1x")
	assert_eq(toasts, ["Skip stopped: a child is born"] as Array[String], "with a reason")
	# Locked: the skip goes on.
	game.set_speed_lock(true)
	assert_true(bool(game.skip_to_morning()["ok"]), "skipping again")
	_event("birth")
	assert_true(game.skipping, "locked: keeps skipping")


func test_lock_saved_with_the_world() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	tree.root.add_child(game)
	var save := tree.root.get_node_or_null("Save")
	assert_true(save != null and not bool(save.get("persist")), "tests save in memory only")
	_world()
	game.set_speed_lock(true)
	assert_eq(game.save_current("speed_lock_test"), OK, "saved")
	game.start_new_world(192, 152, "solo", [1])
	assert_false(game.speed_locked, "a new world starts unlocked")
	assert_true(game.load_saved("speed_lock_test"), "loaded")
	assert_true(game.speed_locked, "the lock came back with the world")
	save.call("delete_world", "speed_lock_test")
	tree.root.remove_child(game)


func test_clients_mirror_and_cannot_control() -> void:
	game.adopt_remote_world(SimSetup.start_new_world(192, 153, "coop", [1], "wagon"))
	game.apply_remote_clock({"speed": 20, "waiting": false, "by": 0, "locked": true, "skipping": true, "why": "Slowed down: old",
			"slow_n": 3})
	assert_eq(int(game.speed), 10, "an old host's 20x shows as 10x")
	assert_true(game.speed_locked and game.skipping, "lock and skip mirrored")
	assert_true(toasts.is_empty(), "no stale toast on join")
	game.apply_remote_clock({"speed": 1, "waiting": false, "by": 0, "locked": false, "skipping": false,
			"why": "Slowed down: a wedding", "slow_n": 4})
	assert_eq(toasts, ["Slowed down: a wedding"] as Array[String], "the host's slow-down toasts on the client")
	assert_eq(str(game.control_command(2, {"type": "skip_to_morning"})["code"]), "no_world", "clients never run the clock")
	var s: Node = load("res://src/autoload/session.gd").new()
	s.reset("coop")
	s.register("aaaaaaaaaaaaaaaa", "Alice", "host")
	s.register("bbbbbbbbbbbbbbbb", "Bob")
	for kind in ["set_speed", "set_speed_lock", "skip_to_morning", "cancel_skip"]:
		assert_eq(s.check_command(2, {"type": kind}), "PERM_ADMIN", "%s is host-only" % kind)
		assert_eq(s.check_command(1, {"type": kind}), "", "the host may %s" % kind)
	s.set_clock({"speed": 5, "locked": true, "skipping": true, "why": "x", "slow_n": 2})
	assert_true(bool(s.clock["locked"]) and bool(s.clock["skipping"]) and int(s.clock["slow_n"]) == 2, "Session keeps the new fields")
	s.free()
