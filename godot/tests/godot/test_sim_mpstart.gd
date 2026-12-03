extends TestCase
## Multiplayer starts (simulation.md §11a): every player their own start of
## the world's preset at a distinct fair site, late joiners, a full world,
## returning players, the shared-town option, determinism; and the Game
## clock: waiting for players, Start, host pause.

const AREAS := ["sim"]

var game: Node


func after_each() -> void:
	if game != null and is_instance_valid(game):
		game.free()
	game = null


func _players(n: int) -> Array:
	var out: Array = []
	for k in n:
		out.append({"id": k + 1, "name": "God %d" % (k + 1)})
	return out


func _check_starts(w: World, n: int, preset: String) -> void:
	var sites := {}
	for pl in w.players:
		var pid := int(pl["id"])
		var tid := SimSetup.home_town_id(w, pid)
		assert_true(tid != 0, "%s: player %d has a home" % [preset, pid])
		var t: Town = w.towns[tid]
		assert_eq(t.founder_player, pid, "%s: own town of player %d" % [preset, pid])
		assert_false(sites.has(t.site_id), "%s: distinct sites" % preset)
		sites[t.site_id] = true
		assert_true(SimTowns.residents(w, t.id).size() >= 5, "%s: people in %s" % [preset, t.name])
	assert_eq(w.towns.size(), n, "%s: one town per player" % preset)
	# Fair: the best sites by value, none overlapping another's land.
	var best: Array = []
	for s in w.town_sites:
		best.append(float(s["score"]))
	best.sort()
	best.reverse()
	var cutoff := float(best[n - 1])
	for tid in w.towns:
		var a: Town = w.towns[tid]
		assert_true(float(w.town_sites[a.site_id]["score"]) >= cutoff - 0.0001, "%s: a top-%d site" % [preset, n])
		for tid2 in w.towns:
			if tid2 != tid:
				var b: Town = w.towns[tid2]
				assert_true(Vector2(a.center - b.center).length() >= float(a.radius + b.radius) - 0.01, "%s: apart" % preset)


func test_own_towns_per_player_both_presets_and_sizes() -> void:
	for preset in ["wagon", "big_valley"]:
		var w := SimSetup.start_new_world(192, 101, "coop", _players(3), preset, "normal", true)
		assert_true(w.town_sites.size() >= 3, "valley has 3-4 sites (%d)" % w.town_sites.size())
		assert_true(w.own_towns, "own towns on")
		assert_eq(w.start_preset, preset)
		_check_starts(w, 3, preset)
		if preset == "big_valley":
			for tid in w.towns:
				assert_true(SimTowns.residents(w, int(tid)).size() >= 25, "every player gets the established village")
	var region := SimSetup.start_new_world(384, 102, "rivals", _players(6), "wagon")
	assert_true(region.town_sites.size() >= 6, "region has 6-8 sites (%d)" % region.town_sites.size())
	_check_starts(region, 6, "wagon")


func test_shared_coop_keeps_one_town() -> void:
	var w := SimSetup.start_new_world(192, 103, "coop", _players(2), "wagon")
	assert_false(w.own_towns, "shared by default in SimSetup")
	assert_eq(w.towns.size(), 1, "one shared town")
	var res := SimCommands.execute(w, 0, {"type": "join_player", "player": 5, "name": "Late"})
	assert_true(bool(res["ok"]), "join ok")
	assert_eq(w.towns.size(), 1, "no own start in a shared world")
	assert_eq(int(res["town"]), int(World.sorted_ids(w.towns)[0]), "builds in the shared town")


func test_late_joiner_full_world_and_returning_player() -> void:
	var w := SimSetup.start_new_world(192, 104, "coop", [{"id": 1, "name": "Host"}], "wagon", "normal", true)
	assert_eq(w.towns.size(), 1, "host's start")
	# Only the world may place starts.
	assert_eq(str(SimCommands.validate(w, 1, {"type": "join_player", "player": 2})["code"]), "system_only")
	var res := SimCommands.execute(w, 0, {"type": "join_player", "player": 2, "name": "Ben"})
	assert_true(bool(res["ok"]) and not bool(res["existing"]) and not bool(res["full"]), "late joiner placed: %s" % res)
	var t: Town = w.towns[int(res["town"])]
	assert_eq(t.founder_player, 2, "their own town")
	var arrived := SimEvents.since(w, 0, "player_arrived")
	assert_eq(arrived.size(), 1, "arrival event")
	assert_true(str(arrived[0]["text"]).contains("Ben's wagon arrives at " + t.name), str(arrived[0]["text"]))
	var entry := SimMigration.entry_point(w, t)
	for pid in SimSetup.town_people(w, t):
		assert_true((w.people[pid] as Person).pos.distance_to(Vector2(entry)) < 8.0, "the wagon rolls in from the trail")
	assert_true(Vector2(t.center).distance_to(Vector2(entry)) > 8.0, "the trail is outside the camp")
	# Returning player: same town, nothing new.
	var towns_before := w.towns.size()
	var again := SimCommands.execute(w, 0, {"type": "join_player", "player": 2, "name": "Ben"})
	assert_true(bool(again["existing"]), "returning player keeps their town")
	assert_eq(int(again["town"]), t.id)
	assert_eq(w.towns.size(), towns_before, "no second start")
	# Fill the valley; the next player builds in the host's town.
	var next := 3
	while not SimSetup.start_sites(w, 1).is_empty():
		assert_true(bool(SimCommands.execute(w, 0, {"type": "join_player", "player": next})["ok"]), "joins")
		next += 1
	assert_eq(w.towns.size(), w.town_sites.size(), "every site taken (%d)" % w.town_sites.size())
	var full := SimCommands.execute(w, 0, {"type": "join_player", "player": next, "name": "Late"})
	assert_true(bool(full["full"]), "world full")
	var host_town := SimSetup.home_town_id(w, 1)
	assert_eq(int(full["town"]), host_town, "joins the host's town")
	assert_eq(int(w.player_homes[next]), host_town, "home recorded")
	assert_eq(SimEvents.since(w, 0, "player_joined_town").size(), 1, "explained by an event")
	assert_eq(w.towns.size(), w.town_sites.size(), "no extra town")


func test_rival_builder_in_full_world_may_act_in_host_town() -> void:
	var w := SimSetup.start_new_world(192, 105, "rivals", _players(1), "wagon")
	var pid := 2
	while not SimSetup.start_sites(w, 1).is_empty():
		SimCommands.execute(w, 0, {"type": "join_player", "player": pid})
		pid += 1
	SimCommands.execute(w, 0, {"type": "join_player", "player": pid})
	var host: Town = w.towns[SimSetup.home_town_id(w, 1)]
	var spot := SimSetup.find_spot(w, host, "garden", host.center, 20)
	assert_true(bool(SimCommands.validate(w, pid, {"type": "place_blueprint", "building": "garden", "tile": spot["tile"],
			"town": host.id})["ok"]), "the late god builds in the town they joined")
	var other: Town = w.towns[SimSetup.home_town_id(w, 2)]
	var spot2 := SimSetup.find_spot(w, other, "garden", other.center, 20)
	assert_eq(str(SimCommands.validate(w, pid, {"type": "place_blueprint", "building": "garden", "tile": spot2["tile"],
			"town": other.id})["code"]), "not_your_town", "but not in other gods' towns")


func test_joins_are_deterministic_and_replayable() -> void:
	var a := SimSetup.start_new_world(192, 106, "coop", [{"id": 1, "name": "Host"}], "wagon", "normal", true)
	var b := SimSetup.start_new_world(192, 106, "coop", [{"id": 1, "name": "Host"}], "wagon", "normal", true)
	for w: World in [a, b]:
		Sim.run(w, 30)
		SimCommands.execute(w, 0, {"type": "join_player", "player": 2, "name": "Ben"})
		Sim.run(w, 60)
		SimCommands.execute(w, 0, {"type": "join_player", "player": 3, "name": "Cara"})
		Sim.run(w, 60)
	assert_eq(SimCodec.state_hash(a), SimCodec.state_hash(b), "same joins, same world")
	var r: World = load("res://src/autoload/game.gd").replay(192, 106, "coop", [{"id": 1, "name": "Host"}], "wagon",
			a.command_log, a.tick, true)
	assert_eq(SimCodec.state_hash(r), SimCodec.state_hash(a), "replay from the command log")
	# Saved and loaded: the start settings come back.
	var back := SimCodec.from_dict(SimCodec.to_dict(a))
	assert_eq(back.start_preset, "wagon")
	assert_true(back.own_towns, "own towns saved")
	assert_eq(int(back.player_homes[3]), int(a.player_homes[3]), "homes saved")


# --- Game clock ------------------------------------------------------------------------

func _game() -> Node:
	game = load("res://src/autoload/game.gd").new()
	return game


func test_waiting_then_start_with_one_of_four_players() -> void:
	var g := _game()
	g.start_new_world(192, 107, "coop", [{"id": 1, "name": "Host"}], "wagon", "", "normal", true)
	g.autostart_players = -1
	g.begin_waiting()
	var w: World = g.world
	g._process(2.0)
	assert_eq(w.tick, 0, "waiting: no ticks")
	# A player joins while waiting: their start is there at once.
	var res: Dictionary = g.player_joined(2, {"name": "Ben", "role": "builder", "connected": 2})
	assert_true(bool(res.get("ok", false)), "joined: %s" % res)
	assert_true(SimSetup.home_town_id(w, 2) != 0, "start placed while waiting")
	g._process(2.0)
	assert_eq(w.tick, 0, "still waiting")
	# Commands still apply while waiting (blueprints in the lobby).
	var t: Town = w.towns[SimSetup.home_town_id(w, 1)]
	var spot := SimSetup.find_spot(w, t, "garden", t.center, 20)
	assert_true(bool(g.submit_command(1, {"type": "place_blueprint", "building": "garden", "tile": spot["tile"], "town": t.id})["ok"]))
	var n := w.structures.size()
	g._process(0.1)
	assert_eq(w.structures.size(), n + 1, "blueprint applied without a tick")
	# Start works with any number of players (here 1 of 4 connected).
	g.player_joined(3, {"name": "Visitor", "role": "visitor", "connected": 1})
	assert_eq(SimSetup.home_town_id(w, 3), 0, "visitors get no start")
	g.start_play(1)
	assert_false(g.waiting, "started")
	g._process(1.0)
	assert_eq(w.tick, 5, "ticks after Start")
	# Host pause: by whom.
	assert_true(bool(g.control_command(1, {"type": "pause"})["ok"]))
	assert_eq(int(g.speed), 0)
	assert_eq(int(g.paused_by), 1, "paused by the host")
	g._process(1.0)
	assert_eq(w.tick, 5, "paused")
	assert_eq(g.clock_state(), {"speed": 0, "waiting": false, "by": 1})
	g.control_command(1, {"type": "set_speed", "speed": 2})
	assert_eq(int(g.speed), 2)
	assert_eq(int(g.paused_by), 0)
	# Late joiner while running: queued for the next tick boundary.
	g.player_joined(4, {"name": "Dan", "role": "builder", "connected": 2})
	g._process(0.2)
	assert_true(SimSetup.home_town_id(w, 4) != 0, "late joiner's wagon at the next tick")


func test_autostart_and_speed_starts_waiting_world() -> void:
	var g := _game()
	g.start_new_world(192, 108, "rivals", [{"id": 1, "name": "Host"}], "wagon")
	g.autostart_players = 2
	g.begin_waiting()
	g.player_joined(2, {"name": "Ben", "role": "builder", "connected": 1})
	assert_true(g.waiting, "1 of 2: still waiting")
	g.player_joined(3, {"name": "Cara", "role": "builder", "connected": 2})
	assert_false(g.waiting, "starts by itself at 2 players")
	g.begin_waiting()
	g.set_speed(5, 1)
	assert_false(g.waiting, "a speed button starts the world")
	assert_eq(int(g.speed), 5)
	g.begin_waiting()
	g.start_play()
	assert_eq(int(g.speed), 5, "Start resumes at the last speed")


func test_clients_mirror_the_clock() -> void:
	var g := _game()
	g.adopt_remote_world(SimSetup.start_new_world(192, 109, "coop", [1], "wagon"))
	g.apply_remote_clock({"speed": 0, "waiting": true, "by": 0})
	assert_true(g.waiting, "client sees waiting")
	g._process(2.0)
	assert_eq((g.world as World).tick, 0, "clients never tick")
	g.apply_remote_clock({"speed": 0, "waiting": false, "by": 1})
	assert_eq(int(g.paused_by), 1, "paused by the host")
