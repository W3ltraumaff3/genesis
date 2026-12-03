extends TestCase
## Game autoload API used by VIEW and NET: start, submit_command queueing at
## the tick boundary, signals, speed and the frame accumulator.

const AREAS := ["sim"]

var game: Node
var applied: Array = []
var ticks: Array[int] = []
var started := 0


func before_each() -> void:
	game = load("res://src/autoload/game.gd").new()
	game._ready()
	game.command_applied.connect(func(cmd: Dictionary, res: Dictionary) -> void: applied.append([cmd, res]))
	game.tick_advanced.connect(func(t: int) -> void: ticks.append(t))
	game.world_started.connect(func() -> void: started += 1)


func after_each() -> void:
	game.free()


func test_start_and_submit() -> void:
	assert_false(bool(game.submit_command(1, {"type": "demolish", "structure": 1})["ok"]), "no world yet")
	var w: World = game.start_new_world(192, 61, "solo", [1])
	assert_eq(started, 1, "world_started emitted")
	assert_eq(game.world, w, "world installed")
	assert_true(w.gen_ms > 0, "generation time recorded")
	var town: Town = w.towns[World.sorted_ids(w.towns)[0]]
	var spot := SimSetup.find_spot(w, town, "cottage", town.center, 20)
	var cmd := {"type": "place_blueprint", "building": "cottage", "tile": spot["tile"], "rotation": spot["rotation"], "town": town.id}
	var res: Dictionary = game.submit_command(1, cmd)
	assert_true(bool(res["ok"]), "accepted: %s" % res)
	var count := w.structures.size()
	assert_eq(w.structures.size(), count, "not applied before the tick boundary")
	var bad: Dictionary = game.submit_command(1, {"type": "place_blueprint", "building": "cottage", "tile": Vector2i(-5, -5), "town": town.id})
	assert_eq(str(bad["code"]), "out_of_bounds", "rejected right away with a reason")
	game.step_tick()
	assert_eq(w.structures.size(), count + 1, "applied at the tick")
	assert_eq(applied.size(), 1, "command_applied emitted once")
	assert_true(bool(applied[0][1]["ok"]), "applied ok")
	assert_eq(ticks, [1] as Array[int], "tick_advanced emitted")
	assert_eq(int(w.command_log[0]["tick"]), 0, "logged at tick 0")
	# Two players submit for the same tile: the second fails at apply time.
	var spot2 := SimSetup.find_spot(w, town, "well", town.center, 20)
	var cmd2 := {"type": "place_blueprint", "building": "well", "tile": spot2["tile"], "rotation": spot2["rotation"], "town": town.id}
	assert_true(bool(game.submit_command(1, cmd2)["ok"]), "first")
	assert_true(bool(game.submit_command(1, cmd2)["ok"]), "second (still valid now)")
	game.step_tick()
	assert_eq(applied.size(), 3, "both applied in order")
	assert_true(bool(applied[1][1]["ok"]), "first wins")
	assert_eq(str(applied[2][1]["code"]), "occupied", "second rejected with reason")
	assert_true(game.state_hash() != 0, "state hash available")


func test_speed_and_frame_loop() -> void:
	game.start_new_world(192, 62, "solo", [1])
	var w: World = game.world
	game.set_speed(1)
	game._process(1.0)
	assert_eq(w.tick, 5, "5 ticks per second at 1x")
	game.set_speed(20)
	game._process(0.1)
	assert_eq(w.tick, 15, "20x: 10 more ticks in 0.1 s")
	game._process(10.0)
	assert_eq(w.tick, 15 + int(game.max_steps_per_frame), "steps per frame are capped")
	assert_true(game.tick_fraction() >= 0.0 and game.tick_fraction() <= 1.0, "fraction in 0..1")
	game.set_speed(0)
	game._process(1.0)
	assert_eq(w.tick, 15 + int(game.max_steps_per_frame), "paused")
	game.set_speed(3)   # index 3 -> 5x
	assert_eq(int(game.speed), 5, "speed by index")
	game.simulating = false
	game.set_speed(1)
	game._process(1.0)
	assert_eq(w.tick, 15 + int(game.max_steps_per_frame), "clients never simulate")


func test_big_valley_preset_and_modes() -> void:
	var w: World = game.start_new_world(192, 63, "big_valley", [{"id": 7, "name": "Ana"}])
	assert_eq(w.people.size(), 30, "30 people")
	assert_eq(w.mode, "solo", "big_valley is a solo preset")
	assert_eq(int(w.players[0]["id"]), 7, "player id kept")
	var homes := 0
	for sid in w.structures:
		if (w.structures[sid] as Structure).type == "cottage":
			homes += 1
	assert_true(homes >= 4, "a few houses (%d)" % homes)
	var town: Town = w.towns[World.sorted_ids(w.towns)[0]]
	assert_eq(town.founder_player, 7, "founded by the player")
	var co: World = game.start_new_world(192, 64, "coop", [1, 2])
	assert_eq(co.towns.size(), 1, "co-op shares one town")
	var t: Town = co.towns[World.sorted_ids(co.towns)[0]]
	var spot := SimSetup.find_spot(co, t, "garden", t.center, 20)
	assert_true(bool(game.submit_command(2, {"type": "place_blueprint", "building": "garden", "tile": spot["tile"], "town": t.id})["ok"]), "co-op partner may build")
