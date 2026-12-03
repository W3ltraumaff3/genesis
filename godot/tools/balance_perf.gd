extends SceneTree
## Headless performance and balance report for the simulation.
##   godot --headless --path godot -s res://tools/balance_perf.gd -- [days=3] [seed=1] [quick]
## Prints worldgen times, ticks/second for the wagon start and big_valley,
## a 150-person town stress run, and a short economy summary per day.


func _initialize() -> void:
	var days := 3
	var seed_value := 1
	var quick := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("days="):
			days = int(a.trim_prefix("days="))
		elif a.begins_with("seed="):
			seed_value = int(a.trim_prefix("seed="))
		elif a == "quick":
			quick = true
	if not quick:
		for size in [192, 384, 512]:
			var t0 := Time.get_ticks_msec()
			var w := WorldGen.generate(size, seed_value)
			print("worldgen %d: %d ms, %d sites" % [size, Time.get_ticks_msec() - t0, w.town_sites.size()])
	run_case("wagon 192", SimSetup.start_new_world(192, seed_value, "solo", [1], "wagon"), days, true)
	run_case("big_valley 192", SimSetup.start_new_world(192, seed_value, "solo", [1], "big_valley"), days, true)
	if not quick:
		var w := SimSetup.start_new_world(192, seed_value, "solo", [1], "big_valley")
		var town: Town = w.towns[World.sorted_ids(w.towns)[0]]
		while w.people.size() < 150:
			var hh := SimPeople.create_household(w, town, SimPeople.new_family_name(w))
			for k in 3:
				SimPeople.create(w, town, hh, k % 2, 20.0 + k * 9.0, SimSetup.camp_tile(w, town))
		town.stock["food"] = 3000
		run_case("stress 150 people", w, 1, false)
		# 4 rival towns x 150 people on a 384 world: the plan's 600-person target.
		var rw := SimSetup.start_new_world(384, seed_value, "rivals", [1, 2, 3, 4], "wagon")
		for tid in World.sorted_ids(rw.towns):
			var t: Town = rw.towns[tid]
			t.stock["food"] = 3000
			var made := 0
			while made < 145:
				var hh := SimPeople.create_household(rw, t, SimPeople.new_family_name(rw))
				for k in 3:
					SimPeople.create(rw, t, hh, k % 2, 20.0 + k * 9.0, SimSetup.camp_tile(rw, t))
				made += 3
		run_case("4 towns, %d people (384)" % rw.people.size(), rw, 1, false)
		for tid in World.sorted_ids(rw.towns):
			var t: Town = rw.towns[tid]
			if tid != World.sorted_ids(rw.towns)[0]:
				t.lod = 4
		run_case("same, 3 unobserved towns at lod 4", rw, 1, false)
		for tid in World.sorted_ids(rw.towns):
			(rw.towns[tid] as Town).lod = 1
		spike_report(rw)
	quit()


static func run_case(label: String, w: World, days: int, report: bool) -> void:
	var town: Town = w.towns[World.sorted_ids(w.towns)[0]]
	print("\n== %s: %d people, stock %s" % [label, w.people.size(), town.stock])
	var total_us := 0
	var worst_us := 0
	for d in days:
		var t0 := Time.get_ticks_usec()
		for k in World.TICKS_PER_DAY:
			var ts := Time.get_ticks_usec()
			Sim.step(w)
			worst_us = maxi(worst_us, Time.get_ticks_usec() - ts)
		var us := Time.get_ticks_usec() - t0
		total_us += us
		if report:
			var built := 0
			var sites := 0
			for sid in w.structures:
				var s: Structure = w.structures[sid]
				if s.state == Structure.State.DONE:
					built += 1
				else:
					sites += 1
			var meals := 0
			for pid in w.people:
				meals += int((w.people[pid] as Person).stats.get("meals", 0))
			print("  day %d: %.0f ticks/s | stock %s | food_days %.1f | built %d sites %d | homeless %d | happy %.0f | meals %d" % [
				d + 1, World.TICKS_PER_DAY / (us / 1e6), town.stock, town.food_days, built, sites, town.homeless,
				float(town.stats.get("happiness", 0.0)), meals])
	var tps := float(days * World.TICKS_PER_DAY) / (float(total_us) / 1e6)
	print("  => %.0f ticks/s (%.1fx of the 100 ticks/s needed at 20x), %.3f ms/tick, worst tick %.1f ms" % [tps, tps / 100.0, 1000.0 / tps, worst_us / 1000.0])


## Worst ticks of one game day, noise-free: the same day replayed 3 times
## from a snapshot, taking each tick's fastest run (other processes on the
## machine only ever add time).
static func spike_report(w: World) -> void:
	var snap := SimCodec.encode(w)
	var best := PackedInt32Array()
	best.resize(World.TICKS_PER_DAY)
	best.fill(1 << 30)
	var start := w.tick
	for rep in 3:
		var x := SimCodec.decode(snap)
		warm_caches(x)
		for k in World.TICKS_PER_DAY:
			var ts := Time.get_ticks_usec()
			Sim.step(x)
			best[k] = mini(best[k], Time.get_ticks_usec() - ts)
	var order: Array = []
	var total := 0
	for k in World.TICKS_PER_DAY:
		order.append([best[k], k])
		total += best[k]
	order.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	var top: Array = []
	for i in 6:
		var m: int = (start + int(order[i][1])) % World.TICKS_PER_DAY
		top.append("%.1f ms at %02d:%02d" % [order[i][0] / 1000.0, m / 60, m % 60])
	print("
== spikes (%d people, min of 3 replays): mean %.2f ms/tick; worst %s" % [w.people.size(),
		float(total) / World.TICKS_PER_DAY / 1000.0, ", ".join(top)])


## Fills the transient caches a running game already has (pathfinding grids,
## coverage, trade routes) without changing the world, so a decoded snapshot
## measures like the live game.
static func warm_caches(w: World) -> void:
	var ids := World.sorted_ids(w.towns)
	for tid in ids:
		var t: Town = w.towns[tid]
		SimNav.for_town(w, tid).is_walkable(w, t.center)
		SimCoverage.data(w, tid)
		SimTowns.residents(w, tid)
	for a in ids:
		for b in ids:
			if a < b:
				SimTrade.route(w, w.towns[a], w.towns[b])
