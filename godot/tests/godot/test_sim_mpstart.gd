extends TestCase
## Multiplayer starts (simulation.md §11a): every player their own start of
## the world's preset at a distinct fair site, late joiners, a full world,
## returning players, the shared-town option, determinism; and the Game
## clock: waiting for players, Start, host pause.

const AREAS := ["sim"]

var game: Node


func after_each() -> void:
	SimEconData._cache.erase("economy.found.daughter_towns")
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
	var t0 := SimSetup.start_tick(w)
	g._process(2.0)
	assert_eq(w.tick, t0, "waiting: no ticks")
	# A player joins while waiting: their start is there at once.
	var res: Dictionary = g.player_joined(2, {"name": "Ben", "role": "builder", "connected": 2})
	assert_true(bool(res.get("ok", false)), "joined: %s" % res)
	assert_true(SimSetup.home_town_id(w, 2) != 0, "start placed while waiting")
	g._process(2.0)
	assert_eq(w.tick, t0, "still waiting")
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
	assert_eq(w.tick, t0 + 5, "ticks after Start")
	# Host pause: by whom.
	assert_true(bool(g.control_command(1, {"type": "pause"})["ok"]))
	assert_eq(int(g.speed), 0)
	assert_eq(int(g.paused_by), 1, "paused by the host")
	g._process(1.0)
	assert_eq(w.tick, t0 + 5, "paused")
	assert_eq(g.clock_state(), {"speed": 0, "waiting": false, "by": 1, "locked": false, "skipping": false, "why": "", "slow_n": 0})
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
	assert_eq((g.world as World).tick, 7 * World.TICKS_PER_HOUR, "clients never tick (a new world begins at 07:00)")
	g.apply_remote_clock({"speed": 0, "waiting": false, "by": 1})
	assert_eq(int(g.paused_by), 1, "paused by the host")


# --- Reserved sites (one per player slot) --------------------------------------------------

func test_reserved_sites_count_equals_max_players() -> void:
	# A listen host (1 player) with 6 slots on a Region: 1 town + 5 reserved.
	var w := SimSetup.start_new_world(384, 120, "coop", [{"id": 1, "name": "Host"}], "wagon", "normal", true, 6)
	assert_eq(w.max_players, 6, "slots recorded")
	assert_eq(w.reserved_sites.size(), 5, "a site kept for every other slot")
	assert_eq(w.towns.size() + w.reserved_sites.size(), 6, "own towns + reserved = max players")
	var seen := {}
	for tid in w.towns:
		seen[(w.towns[tid] as Town).site_id] = true
	for sid in w.reserved_sites:
		assert_false(seen.has(sid), "distinct from the host's site and each other")
		seen[sid] = true
	# A dedicated server (nobody yet) reserves every slot; rivals too.
	var ded := SimSetup.start_new_world(192, 121, "coop", [], "wagon", "normal", true, 3)
	assert_eq(ded.reserved_sites.size(), 3, "dedicated: all slots reserved")
	assert_eq(ded.towns.size(), 0, "no town before the first player")
	var riv := SimSetup.start_new_world(384, 122, "rivals", _players(2), "big_valley", "normal", false, 4)
	assert_eq(riv.reserved_sites.size(), 2, "rival gods: 4 slots, 2 here")
	# Solo, shared towns and internal calls reserve nothing.
	assert_eq(SimSetup.start_new_world(192, 123, "solo", [1], "wagon", "normal", false, 4).reserved_sites.size(), 0, "solo")
	assert_eq(SimSetup.start_new_world(192, 124, "coop", [1], "wagon", "normal", false, 4).reserved_sites.size(), 0, "shared")
	assert_eq(SimSetup.start_new_world(192, 125, "coop", [1], "wagon", "normal", true).reserved_sites.size(), 0, "max 0")
	# Saved and loaded.
	var back := SimCodec.from_dict(SimCodec.to_dict(w))
	assert_eq(Array(back.reserved_sites), Array(w.reserved_sites), "reserved sites saved")
	assert_eq(back.max_players, 6, "slots saved")
	assert_eq(SimCodec.state_hash(back), SimCodec.state_hash(w), "and hashed alike")


func test_world_size_fits_max_players() -> void:
	assert_eq(SimSetup.size_for_players(3, 192), 192)
	assert_eq(SimSetup.size_for_players(4, 192), 384)
	assert_eq(SimSetup.size_for_players(6, 192), 384)
	assert_eq(SimSetup.size_for_players(8, 384), 512)
	assert_eq(SimSetup.size_for_players(2, 512), 512, "never smaller than asked")
	# Every size really holds its capacity with sites apart, across seeds.
	for size in SimSetup.SIZES:
		for seed_value in [1, 7]:
			var cap := SimSetup.player_capacity(size)
			var w := SimSetup.start_new_world(size, seed_value, "coop", [], "wagon", "normal", true, cap)
			assert_eq(w.reserved_sites.size(), cap, "%d tiles, seed %d: %d slots" % [size, seed_value, cap])
			assert_true(w.town_sites.size() > cap, "%d tiles: a site stays free for daughter towns" % size)
			for a in w.reserved_sites:
				for b in w.reserved_sites:
					if a != b:
						var sa: Dictionary = w.town_sites[a]
						var sb: Dictionary = w.town_sites[b]
						assert_true(Vector2((sa["tile"] as Vector2i) - (sb["tile"] as Vector2i)).length()
								>= float(int(sa["radius"]) + int(sb["radius"])) - 0.01, "%d tiles: reserved sites apart" % size)


func _structures_clear_of_reserves(w: World) -> bool:
	for sid in World.sorted_ids(w.structures):
		var s: Structure = w.structures[sid]
		var town: Town = w.towns.get(s.town_id)
		if town == null:
			continue
		for corner: Vector2i in [s.tile, s.tile + Vector2i(s.footprint.x - 1, 0), s.tile + Vector2i(0, s.footprint.y - 1),
				s.tile + s.footprint - Vector2i.ONE]:
			if SimSetup.reserved_at(w, corner, town) >= 0:
				return false
	return true


func test_reserved_sites_not_consumed_by_other_towns() -> void:
	var w := SimSetup.start_new_world(384, 126, "coop", [{"id": 1, "name": "Host"}], "big_valley", "normal", true, 4)
	var kept := Array(w.reserved_sites).duplicate()
	assert_eq(kept.size(), 3)
	assert_true(_structures_clear_of_reserves(w), "the host's village stays off reserved land")
	var host: Town = w.towns[SimSetup.home_town_id(w, 1)]
	# Founding: neither found_town nor daughter towns (send_founders) take one.
	SimEconData._cache["economy.found.daughter_towns"] = true   # the switched-off mechanics stay tested
	host.tier = Town.Tier.HAMLET
	var hhs: Array = []
	for hid in World.sorted_ids(w.households):
		if (w.households[hid] as Household).town_id == host.id:
			hhs.append(hid)
			break
	for sid in kept:
		assert_eq(str(SimCommands.validate(w, 0, {"type": "found_town", "site": sid})["code"]), "site_reserved", "found_town")
		assert_eq(str(SimCommands.validate(w, 1, {"type": "found_town", "site": sid})["code"]), "site_reserved", "player")
		assert_eq(str(SimCommands.validate(w, 1, {"type": "send_founders", "town": host.id, "site": sid, "households": hhs,
				"cart": {"wood": 40, "food": 40}})["code"]), "site_reserved", "daughter town")
	assert_false(kept.has(SimSetup.start_sites(w, 1)[0]), "fallback picks skip reserved sites")
	# Expansion: even a town whose land reached over the whole map can't build there.
	host.radius = w.size * 2
	w.navs.erase(host.id)
	for sid in kept:
		var centre: Vector2i = w.town_sites[sid]["tile"]
		assert_eq(str(SimCommands.check_placement(w, host, "garden", centre, 0)["code"]), "reserved_site", "placement")
		var spot := SimSetup.find_spot(w, host, "garden", centre, 6)
		assert_false(bool(spot["ok"]), "nothing to find on reserved land")
		assert_eq(str(SimCommands.validate(w, 1, {"type": "place_blueprint", "building": "road_dirt", "tile": centre,
				"town": host.id})["code"]), "reserved_site", "no roads either")
	# The greedy bot plays the host's town for days with all that land.
	for h in 48:
		for cmd in SimAutoPlayer.think(w, host, "greedy"):
			SimCommands.execute(w, 1, cmd)
		Sim.run(w, World.TICKS_PER_HOUR)
	assert_true(_structures_clear_of_reserves(w), "the bot built nothing on reserved land")
	assert_eq(Array(w.reserved_sites), kept, "still reserved")
	for tid in w.towns:
		assert_false(kept.has((w.towns[tid] as Town).site_id), "no town on a reserved site")


func test_late_joiners_up_to_max_always_get_own_site() -> void:
	var w := SimSetup.start_new_world(384, 127, "coop", [{"id": 1, "name": "Host"}], "wagon", "normal", true, 6)
	var kept := Array(w.reserved_sites).duplicate()
	# Spare worldgen sites cannot take a kept slot: the host's town and the kept
	# sites already fill the six town spots, so founding there is refused.
	for site in SimSetup.start_sites(w, 99):
		var r0 := SimCommands.execute(w, 0, {"type": "found_town", "site": site})
		assert_eq(str(r0.get("code", "")), "valley_full", "spare site %d refused" % site)
	assert_eq(w.towns.size(), 1, "only the host's town")
	Sim.run(w, 120)
	for k in kept.size():
		var pid := k + 2
		var res := SimCommands.execute(w, 0, {"type": "join_player", "player": pid, "name": "P%d" % pid})
		assert_true(bool(res["ok"]) and not bool(res["full"]), "player %d gets a start: %s" % [pid, res])
		assert_eq(int(res["site"]), int(kept[k]), "at the site kept for them")
		assert_eq((w.towns[int(res["town"])] as Town).founder_player, pid, "their own town")
		assert_eq(w.reserved_sites.size(), kept.size() - k - 1, "released on arrival")
	# Beyond max players: the host's town as a co-builder (last resort).
	var late := SimCommands.execute(w, 0, {"type": "join_player", "player": 99, "name": "Late"})
	assert_true(bool(late["full"]), "beyond the cap the valley is full")
	assert_eq(int(late["town"]), SimSetup.home_town_id(w, 1), "builds in the host's town")
	# Deterministic: the replay with the same slots reaches the same world.
	Sim.run(w, 30)
	var r: World = load("res://src/autoload/game.gd").replay(384, 127, "coop", [{"id": 1, "name": "Host"}], "wagon",
			w.command_log, w.tick, true, 6)
	assert_eq(SimCodec.state_hash(r), SimCodec.state_hash(w), "replay with reservations")


func _save_node() -> Node:
	return (Engine.get_main_loop() as SceneTree).root.get_node_or_null("Save")


func test_dedicated_world_grows_to_fit_max_players() -> void:
	var g := _game()
	(Engine.get_main_loop() as SceneTree).root.add_child(g)
	var save := _save_node()
	assert_true(save != null and not bool(save.get("persist")), "tests save in memory only")
	# The dedicated server's Session says co-op (a test tree may hold another one).
	var session := (Engine.get_main_loop() as SceneTree).root.get_node_or_null("Session")
	var old_mode := str(session.get("mode")) if session != null else ""
	if session != null:
		session.set("mode", "coop")
	g.host_world({"world": "mp_fit_test", "max_players": 8, "towns": "own", "size": 384})
	var w: World = g.world
	assert_eq(w.size, 512, "8 own towns need the Highlands")
	assert_eq(w.reserved_sites.size(), 8, "every slot reserved")
	g.close_world()
	g.host_world({"world": "mp_fit_shared", "max_players": 8, "towns": "shared", "size": 384})
	assert_eq((g.world as World).size, 384, "a shared town needs no room for others")
	assert_eq((g.world as World).reserved_sites.size(), 0, "and reserves nothing")
	save.call("delete_world", "mp_fit_test")
	save.call("delete_world", "mp_fit_shared")
	if session != null:
		session.set("mode", old_mode)


func test_loaded_world_resumes_at_1x() -> void:
	var g := _game()
	(Engine.get_main_loop() as SceneTree).root.add_child(g)
	var save := _save_node()
	assert_true(save != null and not bool(save.get("persist")), "tests save in memory only")
	var w := SimSetup.start_new_world(192, 128, "coop", [{"id": 1, "name": "Host"}], "wagon", "normal", true, 3)
	Sim.run(w, 30)
	# Saved while running at 20x.
	var bytes: PackedByteArray = load("res://src/autoload/save.gd").to_bytes(w,
			{"version": 1, "mode": "coop", "clock": {"speed": 20, "waiting": false, "by": 0}}, "fast")
	(save.get("_memory") as Dictionary)["mp_resume_test"] = bytes
	g.set_speed(5, 1)
	assert_true(g.load_saved("mp_resume_test"), "loaded")
	g.begin_waiting()
	g.start_play(1)
	assert_eq(int(g.speed), 1, "a loaded world starts at 1x, not its saved 20x (now 10x) or the last 5x")
	g.set_speed(5, 1)
	assert_eq(int(g.speed), 5, "players raise it afterwards")
	# Same for a new world after a fast one.
	g.start_new_world(192, 129, "coop", [{"id": 1, "name": "Host"}], "wagon", "", "normal", true, 3)
	g.begin_waiting()
	g.start_play(1)
	assert_eq(int(g.speed), 1, "a new world starts at 1x")
	save.call("delete_world", "mp_resume_test")


## Owner (0.3.0 playtest): a world for N players has N town spots, no more
## (simulation.md §11a).
func _free_site(w: World) -> int:
	for s in w.town_sites:
		var sid := int(s["id"])
		var taken := w.reserved_sites.has(sid)
		for tid in w.towns:
			if (w.towns[tid] as Town).site_id == sid:
				taken = true
		if not taken:
			return sid
	return -1


func test_town_spots_equal_max_players() -> void:
	# Two players in a world for two: their two towns, nothing more to found.
	var w := SimSetup.start_new_world(192, 130, "coop", _players(2), "wagon", "normal", true, 2)
	assert_true(w.town_sites.size() > 2, "worldgen made spare sites (%d)" % w.town_sites.size())
	assert_eq(w.towns.size(), 2, "one town each")
	assert_eq(SimSetup.town_spots_used(w), 2, "two spots used")
	assert_true(SimSetup.town_spots_full(w), "no spot left")
	var free := _free_site(w)
	assert_true(free >= 0, "a spare worldgen site exists")
	var home: Town = w.towns[SimSetup.home_town_id(w, 1)]
	home.tier = 3
	var r := SimTrade.check_founders(w, 1, {"town": home.id, "site": free, "households": [], "cart": {}})
	assert_eq(str(r.get("code", "")), "one_settlement", "daughter towns are off: %s" % str(r))
	SimEconData._cache["economy.found.daughter_towns"] = true   # the switched-off mechanics stay tested
	r = SimTrade.check_founders(w, 1, {"town": home.id, "site": free, "households": [], "cart": {}})
	assert_eq(str(r.get("code", "")), "valley_full", "switched on: no daughter town beyond the spots: %s" % str(r))
	SimEconData._cache.erase("economy.found.daughter_towns")

	r = SimCommands.execute(w, 3, {"type": "found_town", "site": free})
	assert_false(bool(r["ok"]), "found_town refused")
	assert_eq(str(r.get("code", "")), "valley_full", "found_town: valley_full")
	var j := SimCommands.execute(w, 0, {"type": "join_player", "player": 3, "name": "Extra"})
	assert_true(bool(j["full"]), "a third player gets no spare site")
	assert_eq(w.towns.size(), 2, "still two towns")
	# Two players in a world for four: the two missing players' sites stay kept.
	var w4 := SimSetup.start_new_world(384, 131, "rivals", _players(2), "wagon", "normal", false, 4)
	assert_eq(w4.reserved_sites.size(), 2, "two kept")
	assert_true(SimSetup.town_spots_full(w4), "towns + kept = 4 spots")
	var j3 := SimCommands.execute(w4, 0, {"type": "join_player", "player": 3, "name": "Third"})
	assert_false(bool(j3["full"]), "the third player gets a kept site")
	assert_eq(w4.towns.size(), 3, "three towns")
	assert_eq(SimSetup.town_spots_used(w4), 4, "still four spots")
	# Shared town for three: one spot used, two daughter towns may follow.
	var sh := SimSetup.start_new_world(192, 132, "coop", _players(2), "wagon", "normal", false, 3)
	assert_eq(sh.max_players, 3, "cap kept for shared towns")
	assert_eq(sh.reserved_sites.size(), 0, "nothing reserved")
	assert_eq(SimSetup.town_spots_used(sh), 1, "the shared town")
	assert_false(SimSetup.town_spots_full(sh), "room for daughter towns")
	# Solo and old saves: no cap.
	assert_false(SimSetup.town_spots_full(SimSetup.start_new_world(192, 133, "solo", [1], "wagon", "normal", false, 4)), "solo")
	assert_eq(SimSetup.start_new_world(192, 133, "solo", [1], "wagon", "normal", false, 4).max_players, 0, "solo keeps no cap")
	var old := SimSetup.start_new_world(192, 134, "coop", _players(2), "wagon", "normal", true)
	assert_false(SimSetup.town_spots_full(old), "max 0: no cap")
