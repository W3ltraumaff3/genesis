extends TestCase
## Determinism: same seed + same commands -> identical state hash; replay
## from the command log; save/load round trip keeps the hash and the future.

const AREAS := ["sim"]


## A scripted session: commands at fixed ticks.
func _session(seed_value: int, days: float) -> World:
	var w := SimSetup.start_new_world(192, seed_value, "solo", [1], "wagon")
	var town: Town = w.towns[World.sorted_ids(w.towns)[0]]
	var plan := [[0, "cottage"], [10, "cottage"], [200, "farm_field"], [400, "woodcutter"], [900, "well"]]
	var k := 0
	var t0 := w.tick   # new worlds begin at 07:00
	var end := t0 + int(days * World.TICKS_PER_DAY)
	while w.tick < end:
		while k < plan.size() and t0 + int(plan[k][0]) == w.tick:
			var spot := SimSetup.find_spot(w, town, str(plan[k][1]), town.center, 20)
			if bool(spot["ok"]):
				SimCommands.execute(w, 1, {"type": "place_blueprint", "building": plan[k][1], "tile": spot["tile"], "rotation": spot["rotation"], "town": town.id})
			k += 1
		Sim.step(w)
	return w


func test_same_inputs_same_hash() -> void:
	var a := _session(41, 2.0)
	var b := _session(41, 2.0)
	assert_eq(SimCodec.state_hash(a), SimCodec.state_hash(b), "identical runs hash equal")
	var c := _session(42, 2.0)
	assert_true(SimCodec.state_hash(a) != SimCodec.state_hash(c), "another seed differs")


func test_hash_sensitive_to_state() -> void:
	var w := SimSetup.start_new_world(192, 43, "solo", [1], "wagon")
	var h := SimCodec.state_hash(w)
	var p: Person = w.people[w.person_ids()[0]]
	p.needs["hunger"] = float(p.needs["hunger"]) - 0.5
	assert_true(SimCodec.state_hash(w) != h, "a need change changes the hash")
	p.needs["hunger"] = float(p.needs["hunger"]) + 0.5
	assert_eq(SimCodec.state_hash(w), h, "restored state, same hash")
	w.tree_tiles.remove_at(0)
	w.tree_kinds.remove_at(0)
	w.nature_revision += 1
	assert_true(SimCodec.state_hash(w) != h, "terrain/nature is part of the hash")


func test_replay_from_log_matches() -> void:
	var a := _session(44, 1.5)
	assert_true(a.command_log.size() >= 4, "commands were logged")
	var b: World = load("res://src/autoload/game.gd").replay(192, 44, "solo", [1], "wagon", a.command_log, a.tick)
	assert_eq(b.tick, a.tick, "same tick")
	assert_eq(SimCodec.state_hash(b), SimCodec.state_hash(a), "replay reproduces the state")


func test_save_load_round_trip_and_future() -> void:
	var a := _session(45, 1.25)
	var bytes: PackedByteArray = load("res://src/autoload/save.gd").to_bytes(a)
	var b: World = load("res://src/autoload/save.gd").from_bytes(bytes)
	assert_true(b != null, "decoded")
	assert_eq(SimCodec.state_hash(b), SimCodec.state_hash(a), "loaded world hashes equal")
	assert_eq(b.people.size(), a.people.size(), "people restored")
	assert_eq(b.command_log.size(), a.command_log.size(), "log restored")
	# The loaded world continues exactly like the original.
	Sim.run(a, 600)
	Sim.run(b, 600)
	assert_eq(SimCodec.state_hash(b), SimCodec.state_hash(a), "same future after load")


func test_save_autoload_in_memory_and_versions() -> void:
	var save: Node = load("res://src/autoload/save.gd").new()
	save.persist = false
	var w := SimSetup.start_new_world(192, 46, "solo", [1], "wagon")
	Sim.run(w, 100)
	assert_eq(save.save_world("My Valley!", w), OK, "saved")
	assert_true(save.has_world("my valley"), "slugged name")
	assert_eq(Array(save.list_worlds()), ["my_valley"], "listed")
	var back: World = save.load_world("My Valley!")
	assert_eq(SimCodec.state_hash(back), SimCodec.state_hash(w), "same hash after load")
	assert_eq(save.load_world("nope"), null, "missing save -> null")
	var bad: PackedByteArray = "GNSW".to_ascii_buffer()
	var v := PackedByteArray()
	v.resize(8)
	v.encode_u32(0, 999)
	bad.append_array(v)
	assert_eq(load("res://src/autoload/save.gd").from_bytes(bad), null, "future version rejected")
	assert_eq(load("res://src/autoload/save.gd").from_bytes(PackedByteArray([1, 2, 3])), null, "garbage rejected")
	save.free()


func test_save_keeps_session_state() -> void:
	var w := SimSetup.start_new_world(192, 47, "coop", [1, 2], "wagon")
	var session := {"version": 1, "mode": "coop", "players": {"1": {"name": "Ana"}, "2": {"name": "Ben"}}}
	var script: GDScript = load("res://src/autoload/save.gd")
	var bytes: PackedByteArray = script.to_bytes(w, session)
	assert_eq(script.session_from_bytes(bytes), session, "session state stored with the world")
	var back: World = script.from_bytes(bytes)
	assert_eq(SimCodec.state_hash(back), SimCodec.state_hash(w), "world unaffected")


func _bot_hours(w: World, hours: int) -> void:
	var town: Town = w.towns[World.sorted_ids(w.towns)[0]]
	for h in hours:
		for cmd in SimAutoPlayer.think(w, town, "greedy"):
			SimCommands.execute(w, 1, cmd)
		Sim.run(w, World.TICKS_PER_HOUR)


func test_soak_with_mid_game_save_matches() -> void:
	var a := SimSetup.start_new_world(192, 48, "solo", [1], "wagon")
	var b := SimSetup.start_new_world(192, 48, "solo", [1], "wagon")
	_bot_hours(a, 70)
	_bot_hours(b, 70)
	# Mid-action save/load (people are walking, carrying, building).
	Sim.run(a, 17)
	Sim.run(b, 17)
	var save_script: GDScript = load("res://src/autoload/save.gd")
	b = save_script.from_bytes(save_script.to_bytes(b))
	_bot_hours(a, 74)
	_bot_hours(b, 74)
	assert_eq(a.tick, b.tick, "same tick")
	assert_eq(SimCodec.state_hash(b), SimCodec.state_hash(a), "6 days with a save in the middle stay identical")
