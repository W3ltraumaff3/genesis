extends TestCase
## Determinism with every ECON system on (difficulty, scenario, powers,
## petitions, trade, caravans), command fuzzing, and the 600-person
## performance budget.

const AREAS := ["sim", "econ"]

const GAME := "res://src/autoload/game.gd"
const SAVE := "res://src/autoload/save.gd"


## A god that uses the ECON commands (all through SimCommands, so logged).
func _god(w: World, town: Town, hour: int) -> void:
	for cmd in SimAutoPlayer.think(w, town, "greedy"):
		SimCommands.execute(w, 1, cmd)
	for pe in SimFaith.open_petitions(town):
		if SimFaith.GRANT_KINDS.has(str(pe["kind"])) and SimFaith.pool(w, 1) >= float(pe["cost"]):
			SimCommands.execute(w, 1, {"type": "answer_petition", "petition": int(pe["id"])})
	if SimEconomy.trader_present(w, town) and town.treasury > 20:
		SimCommands.execute(w, 1, {"type": "trade", "town": town.id, "good": "stone", "amount": 2})
	if hour == 30:
		SimCommands.execute(w, 1, {"type": "set_policy", "town": town.id, "policy": "tax", "value": "high"})
	if hour % 17 == 5 and SimFaith.pool(w, 1) >= 15.0:
		var pid := w.person_ids()[hour % w.person_ids().size()]
		SimCommands.execute(w, 1, {"type": "power_inspire", "person": pid})
	if hour % 23 == 11:
		var pid := w.person_ids()[(hour * 7) % w.person_ids().size()]
		var other := w.person_ids()[(hour * 3 + 1) % w.person_ids().size()]
		SimCommands.execute(w, 1, {"type": "power_nudge_hearts", "person": pid, "other": other})


func _session(seed_value: int, hours: int) -> World:
	var w := SimSetup.start_new_world(192, seed_value, "solo", [1], "wagon")
	SimCommands.execute(w, 1, {"type": "configure_world", "difficulty": "hard", "scenario": "refugees"})
	w.faith_pools[1] = 0.0
	var town: Town = w.towns[World.sorted_ids(w.towns)[0]]
	for h in hours:
		_god(w, town, h)
		Sim.run(w, World.TICKS_PER_HOUR)
	return w


func test_all_systems_deterministic_replay_and_save() -> void:
	var a := _session(61, 60)
	var b := _session(61, 60)
	assert_eq(SimCodec.state_hash(a), SimCodec.state_hash(b), "identical runs hash equal")
	var kinds := {}
	for e in a.command_log:
		kinds[str(e["cmd"]["type"])] = true
	for k in ["configure_world", "place_blueprint", "set_policy"]:
		assert_true(kinds.has(k), "logged %s (%s)" % [k, kinds.keys()])
	var town: Town = a.towns[World.sorted_ids(a.towns)[0]]
	assert_true(int(town.stats.get("traders", 0)) > 0, "traders visited")
	var r: World = load(GAME).replay(192, 61, "solo", [1], "wagon", a.command_log, a.tick)
	assert_eq(SimCodec.state_hash(r), SimCodec.state_hash(a), "replay reproduces the state")
	var save: GDScript = load(SAVE)
	var c: World = save.from_bytes(save.to_bytes(a))
	assert_eq(SimCodec.state_hash(c), SimCodec.state_hash(a), "loaded world hashes equal")
	assert_eq(c.difficulty, "hard", "difficulty saved")
	assert_eq(str(c.scenario.get("id", "")), "refugees", "scenario saved")
	assert_eq(c.faith_pools, a.faith_pools, "faith pools saved")
	Sim.run(a, 300)
	Sim.run(c, 300)
	assert_eq(SimCodec.state_hash(c), SimCodec.state_hash(a), "same future after load")
	assert_eq(SimEconomy.money_total(a), SimEconomy.money_expected(a), "books balance after 2.5 days")


func test_caravans_deterministic_across_save() -> void:
	var a := SimSetup.start_new_world(384, 36, "rivals", [1, 2], "wagon")
	var ids := World.sorted_ids(a.towns)
	(a.towns[ids[0]] as Town).stock["wood"] = 300
	(a.towns[ids[1]] as Town).treasury = 200
	(a.towns[ids[1]] as Town).stock["wood"] = 10   # scarce at the destination (wagons carry more wood now)
	# Caravans leave at 09:00 (the world begins at 07:00).
	Sim.run(a, posmod(9 * World.TICKS_PER_HOUR - a.tick, World.TICKS_PER_DAY) + 1)
	assert_eq(a.caravans.size(), 1, "a caravan is on the road")
	var save: GDScript = load(SAVE)
	var b: World = save.from_bytes(save.to_bytes(a))
	assert_eq(b.caravans.size(), 1, "the caravan was saved")
	# Routes count every road tile since rivers have bridges (SIM wave 3),
	# so the caravan needs a little longer than before.
	Sim.run(a, 420)
	Sim.run(b, 420)
	assert_eq(SimCodec.state_hash(a), SimCodec.state_hash(b), "same arrival after load")
	assert_true(a.caravans.is_empty(), "arrived")


func test_garbage_econ_commands_never_crash() -> void:
	var w := SimSetup.start_new_world(192, 62, "solo", [1], "wagon")
	Sim.step(w)
	w.faith_pools[1] = 1000.0
	var r := RandomNumberGenerator.new()
	r.seed = 77
	var values: Array = [null, "", "abc", "12", -1, 0, 1, 2, 3.7, NAN, 1e30, true, [], [1], ["a", "b"], {}, {"x": "q"},
		{"wood": "x"}, Vector2(1e20, -1e20), Vector2i(5, 5), Color.RED, PackedByteArray([1]), "hard", "refugees", "tax", "food"]
	var keys: Array = ["town", "site", "structure", "person", "other", "household", "amount", "workplace", "rotation", "feud",
		"petition", "tile", "difficulty", "scenario", "good", "policy", "value", "households", "cart", "decline", "name",
		"rivals_win", "rivals_years"]
	var types: Array = SimEconCommands.OWN_TYPES + SimPowers.TYPES
	var before := SimCodec.state_hash(w)
	for i in 600:
		var cmd := {"type": types[r.randi_range(0, types.size() - 1)]}
		for k in keys:
			if r.randf() < 0.4:
				cmd[k] = values[r.randi_range(0, values.size() - 1)]
		var res := SimCommands.validate(w, 1, cmd)
		assert_true(res.has("ok") and res.has("reason"), "always a result")
		if not bool(res["ok"]):
			assert_false(str(res["reason"]).is_empty(), "rejections explain why: %s" % [cmd])
	assert_eq(SimCodec.state_hash(w), before, "validation never changes the world")
	for i in 300:
		var cmd := {"type": types[r.randi_range(0, types.size() - 1)]}
		for k in keys:
			if r.randf() < 0.4:
				cmd[k] = values[r.randi_range(0, values.size() - 1)]
		var res := SimCommands.execute(w, 1, cmd)
		assert_true(res.has("ok"), "execute always answers")
	Sim.run(w, 120)
	assert_eq(SimEconomy.money_total(w), SimEconomy.money_expected(w), "books balance after fuzzing")


func test_six_hundred_people_within_budget() -> void:
	var w := SimSetup.start_new_world(384, 1, "rivals", [1, 2, 3, 4], "wagon")
	for tid in World.sorted_ids(w.towns):
		var t: Town = w.towns[tid]
		t.stock["food"] = 3000
		var made := 0
		while made < 145:
			var hh := SimPeople.create_household(w, t, SimPeople.new_family_name(w))
			for k in 3:
				SimPeople.create(w, t, hh, k % 2, 20.0 + k * 9.0, SimSetup.camp_tile(w, t))
			made += 3
	assert_true(w.people.size() >= 600, "600 people (%d)" % w.people.size())
	Sim.run(w, 60)
	var t0 := Time.get_ticks_usec()
	Sim.run(w, 720)
	var tps := 720.0 / (float(Time.get_ticks_usec() - t0) / 1e6)
	print("    600 people with ECON: %.0f ticks/s" % tps)
	assert_true(tps >= 100.0, "20x speed needs 100 ticks/s, got %.0f" % tps)
	assert_eq(SimEconomy.money_total(w), SimEconomy.money_expected(w), "books balance")
