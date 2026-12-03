extends SceneTree
## Long soak: several towns played by SimAutoPlayer for many game days with
## every system on; invariants daily, memory and log sizes, and a mid-run
## save/load that must continue with an identical state hash.
##   godot --headless --path godot -s res://tools/balance_soak.gd -- [days=200] [towns=4] [seed=1] [mode=rivals|coop]


func _initialize() -> void:
	var days := 200
	var towns := 4
	var seed_value := 1
	var mode := "rivals"
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=")
		if kv.size() != 2:
			continue
		match kv[0]:
			"days":
				days = int(kv[1])
			"towns":
				towns = int(kv[1])
			"seed":
				seed_value = int(kv[1])
			"mode":
				mode = kv[1]
	var players: Array = []
	for g in towns:
		players.append({"id": g + 1, "name": "God %d" % (g + 1)})
	var t0 := Time.get_ticks_msec()
	var w := SimSetup.start_new_world(384, seed_value, mode, players, "wagon")
	if mode == "rivals":
		# The long match also plays the "first to Town tier" rule to its end.
		SimCommands.execute(w, 1, {"type": "configure_world", "rivals_win": "tier"})
	if mode != "rivals":
		# One founder town per player in co-op too (each player founds one).
		for g in range(1, towns):
			SimCommands.execute(w, g + 1, {"type": "found_town", "site": g})
	var mem0 := OS.get_static_memory_usage()
	var violations := 0
	var ticks := 0
	var worst_ms := 0.0
	var mid := days / 2
	var copy: World = null
	var reported := false
	for d in days:
		for h in 24:
			for tid in World.sorted_ids(w.towns):
				var t: Town = w.towns[tid]
				var god := t.founder_player if t.founder_player != 0 else 1
				for cmd in SimAutoPlayer.think(w, t, "greedy"):
					SimCommands.execute(w, god, cmd)
			for k in World.TICKS_PER_HOUR:
				var ts := Time.get_ticks_usec()
				Sim.step(w)
				worst_ms = maxf(worst_ms, (Time.get_ticks_usec() - ts) / 1000.0)
				ticks += 1
		var bad := SimInvariants.check(w)
		if not bad.is_empty():
			violations += bad.size()
			print("day %d: %d invariant violations, first: %s" % [d + 1, bad.size(), bad[0]])
		if d == mid:
			var save: GDScript = load("res://src/autoload/save.gd")
			copy = save.from_bytes(save.to_bytes(w))
			print("day %d: saved/loaded, hash equal %s" % [d + 1, SimCodec.state_hash(copy) == SimCodec.state_hash(w)])
		if int(w.rivals.get("winner", 0)) != 0 and not reported:
			print("day %d: %s" % [d + 1, w.rivals.get("reason", "")])
			reported = true
		if d % 20 == 19:
			var pop := 0
			var tiers: Array = []
			for tid in World.sorted_ids(w.towns):
				var t: Town = w.towns[tid]
				pop += t.population
				tiers.append(SimCatalog.TIER_IDS[t.tier])
			print("day %3d: pop %d tiers %s | static mem %.1f MB | sizes %s | %.0f ticks/s, worst tick %.1f ms" % [d + 1, pop, tiers,
				OS.get_static_memory_usage() / 1048576.0, SimInvariants.sizes(w), ticks / ((Time.get_ticks_msec() - t0) / 1000.0), worst_ms])
			var faith: Array[String] = []
			for g in SimFaith.gods(w):
				faith.append("%d: %.0f/%.0f (+%.0f/day)" % [g, SimFaith.pool(w, g), SimFaith.cap(w, g), SimFaith.income_per_day(w, g)])
			print("         faith pool/cap %s | faded %.0f | powers used %d" % [", ".join(faith), float(w.econ.get("faith_faded", 0.0)),
				_powers_used(w)])
	# The loaded copy, replaying the same commands from the log, must match.
	if copy != null:
		var k := 0
		var logs := w.command_log
		while k < logs.size() and int(logs[k]["tick"]) < copy.tick:
			k += 1
		while copy.tick < w.tick:
			while k < logs.size() and int(logs[k]["tick"]) == copy.tick:
				SimCommands.execute(copy, int(logs[k]["player"]), logs[k]["cmd"])
				k += 1
			Sim.step(copy)
		print("continued copy hash equal: %s" % (SimCodec.state_hash(copy) == SimCodec.state_hash(w)))
	print("done: %d days, %d violations, memory %.1f -> %.1f MB, %d s, rivals %s" % [days, violations, mem0 / 1048576.0,
		OS.get_static_memory_usage() / 1048576.0, (Time.get_ticks_msec() - t0) / 1000, w.rivals])
	quit()


static func _powers_used(w: World) -> int:
	var n := 0
	for tid in w.towns:
		n += int((w.towns[tid] as Town).stats.get("powers_used", 0))
	return n
