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
	var t0 := SimSetup.start_tick(w)
	assert_eq(t0, 7 * World.TICKS_PER_HOUR, "a new world begins at 07:00")
	assert_eq(w.tick, t0, "on its start tick")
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
	assert_eq(ticks, [t0 + 1] as Array[int], "tick_advanced emitted")
	assert_eq(int(w.command_log[0]["tick"]), t0, "logged at the start tick")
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
	var t0 := w.tick
	game.set_speed(1)
	game._process(1.0)
	assert_eq(w.tick, t0 + 5, "5 ticks per second at 1x")
	game.set_speed(20)
	assert_eq(int(game.speed), 10, "an old 20x becomes 10x")
	game._process(0.1)
	assert_eq(w.tick, t0 + 10, "10x: 5 more ticks in 0.1 s")
	game._process(10.0)
	assert_eq(w.tick, t0 + 10 + int(game.max_steps_per_frame), "steps per frame are capped")
	assert_true(game.tick_fraction() >= 0.0 and game.tick_fraction() <= 1.0, "fraction in 0..1")
	game.set_speed(0)
	game._process(1.0)
	assert_eq(w.tick, t0 + 10 + int(game.max_steps_per_frame), "paused")
	game.set_speed(3)   # index 3 -> 5x
	assert_eq(int(game.speed), 5, "speed by index")
	game.simulating = false
	game.set_speed(1)
	game._process(1.0)
	assert_eq(w.tick, t0 + 10 + int(game.max_steps_per_frame), "clients never simulate")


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


func test_net_integration_hooks() -> void:
	var root: Window = (Engine.get_main_loop() as SceneTree).root
	root.add_child(game)
	var save: Node = root.get_node("Save")
	# Dedicated server: a new Region world (192 here for speed), saved at once.
	game.host_world({"world": "srv test", "size": 192, "seed": 5, "mode": "coop", "towns": "shared"})
	var w: World = game.world
	assert_true(w != null, "server world created")
	assert_false(bool(game.waiting), "no --start-when: the server runs at once")
	assert_eq(w.towns.size(), 1, "shared co-op server has a shared town")
	var town: Town = w.towns[World.sorted_ids(w.towns)[0]]
	assert_eq(town.founder_player, 0, "founded by the world")
	assert_true(bool(save.call("has_world", "srv test")), "saved right away")
	var spot := SimSetup.find_spot(w, town, "garden", town.center, 20)
	assert_true(bool(game.submit_command(3, {"type": "place_blueprint", "building": "garden", "tile": spot["tile"], "town": town.id})["ok"]),
		"any Session id may build in co-op")
	game.advance(30)
	var h: int = game.state_hash()
	# Host leaves: paused and saved; a restart loads the same world.
	game.set_speed(1)
	game._on_session_ended("left")
	assert_eq(int(game.speed), 0, "paused")
	game.host_world({"world": "srv test"})
	assert_eq(game.state_hash(), h, "server reloads its saved world")
	# Client: adopts the replica, never ticks, clears it when the session ends.
	var replica := SimCodec.decode(SimCodec.encode(w))
	var before := started
	game.adopt_remote_world(replica)
	assert_eq(started, before + 1, "world_started on adopt")
	assert_false(game.is_authority(), "client is not the authority")
	game.set_speed(1)
	var t := replica.tick
	game._process(2.0)
	assert_eq(replica.tick, t, "client never ticks")
	var closed := [0]
	game.world_closed.connect(func() -> void: closed[0] += 1)
	game._on_session_ended("host_closed")
	assert_eq(game.world, null, "client world cleared")
	assert_eq(closed[0], 1, "world_closed emitted")
	root.remove_child(game)
	save.call("delete_world", "srv test")
	# Own starts (the server default): no town until players join; --start-when waits.
	game.host_world({"world": "srv own test", "size": 192, "seed": 6, "mode": "coop", "start_when": 2})
	var ow: World = game.world
	assert_eq(ow.towns.size(), 0, "towns come with the players")
	assert_true(bool(game.waiting), "waits for 2 players")
	game.player_joined(4, {"name": "Ana", "role": "builder", "connected": 1})
	assert_eq(SimSetup.home_town_id(ow, 4), int(World.sorted_ids(ow.towns)[0]), "first joiner's start")
	assert_true(bool(game.waiting), "1 of 2")
	game.player_joined(5, {"name": "Ben", "role": "builder", "connected": 2})
	assert_false(bool(game.waiting), "started at 2 players")
	assert_eq(ow.towns.size(), 2, "two starts")


func test_results_are_plain_data() -> void:
	var w: World = game.start_new_world(192, 65, "solo", [1])
	var town: Town = w.towns[World.sorted_ids(w.towns)[0]]
	var spot := SimSetup.find_spot(w, town, "cottage", town.center, 20)
	var res: Dictionary = game.submit_command(1, {"type": "place_blueprint", "building": "cottage", "tile": spot["tile"], "rotation": spot["rotation"], "town": town.id})
	game.step_tick()
	for r: Dictionary in [res, applied[0][1]]:
		for k in r:
			assert_false(r[k] is Object, "result field %s is plain data" % k)
	var bytes := var_to_bytes(applied[0])
	assert_true(bytes.size() > 0, "command and result serialize without objects")
