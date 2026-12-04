extends SceneTree
## Stage pacing (plans/PROGRESSION_PLAN.md §2): plays a wagon (or big_valley)
## start with the greedy bot and reports the game day each stage is reached
## (targets: hamlet ~3, village ~12, market town ~30, town ~60, city ~100,
## industrial city ~150, electric city ~210, metropolis ~280, megacity ~360),
## the first settlers, techs known, landmarks and the treasury over time.
## 1x = 5 ticks/s: 1 hour of play = 12.5 game days.
##   godot --headless --path godot -s res://tools/balance_pacing.gd -- [days=140] [seed=1] [preset=wagon] [difficulty=normal] [size=192] [every=10]
##     [save=<day>:<file>] [load=<file>]   snapshot a run (SimCodec) and continue from it, to iterate on late stages


func _initialize() -> void:
	var days := 140
	var seed_value := 1
	var preset := "wagon"
	var difficulty := "normal"
	var size := 192
	var every := 10
	var save_day := -1
	var save_path := ""
	var load_path := ""
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=")
		if kv.size() != 2:
			continue
		match kv[0]:
			"days":
				days = int(kv[1])
			"seed":
				seed_value = int(kv[1])
			"preset":
				preset = kv[1]
			"difficulty":
				difficulty = kv[1]
			"size":
				size = int(kv[1])
			"every":
				every = maxi(1, int(kv[1]))
			"save":
				var parts := kv[1].split(":", true, 1)
				save_day = int(parts[0])
				save_path = parts[1] if parts.size() > 1 else "user://pacing_day%d.bin" % save_day
			"load":
				load_path = kv[1]
	var w := SimSetup.start_new_world(size, seed_value, "solo", [1], preset, difficulty)
	var first_day := 0
	if not load_path.is_empty():
		w = SimCodec.decode(FileAccess.get_file_as_bytes(load_path))
		first_day = w.tick / World.TICKS_PER_DAY
		print("loaded %s at day %d" % [load_path, first_day])
	var town: Town = w.towns[World.sorted_ids(w.towns)[0]]
	var marks := {}
	print("day | stage | pop+tenants | happy | food_d | treasury | upkeep/d | techs | research | wood stone tools bricks goods steel concrete | ms/tick | landmarks")
	var t_day := Time.get_ticks_usec()
	for d in range(first_day, days):
		if d == save_day:
			var f := FileAccess.open(save_path, FileAccess.WRITE)
			f.store_buffer(SimCodec.encode(w))
			f.close()
			print("saved day %d to %s" % [d, save_path])
		for h in 24:
			for cmd in SimAutoPlayer.think(w, town, "greedy"):
				SimCommands.execute(w, 1, cmd)
			Sim.run(w, World.TICKS_PER_HOUR)
		for st in range(1, SimProgress.stage_count()):
			var id := SimProgress.stage_id(st)
			if town.tier >= st and not marks.has(id):
				marks[id] = d + 1
				print("  day %d: %s reached (pop %d, treasury %d)" % [d + 1, SimProgress.stage_name(st), town.population, town.treasury])
		var fam := SimGoals.families_with_generations(w, town)
		if fam >= 1 and not marks.has("gen1"):
			marks["gen1"] = d + 1
		if town.stats.has("first_settlers") and not marks.has("first_settlers"):
			marks["first_settlers"] = d + 1
		var ms := float(Time.get_ticks_usec() - t_day) / 1000.0 / float(World.TICKS_PER_DAY)
		t_day = Time.get_ticks_usec()
		if d % every == every - 1 or d == days - 1:
			var lms: Array[String] = []
			for sid in SimTowns.index(w, town.id)["all"]:
				var s: Structure = w.structures[sid]
				if SimCatalog.is_landmark(SimCatalog.building(s.type)):
					lms.append("%s%s" % [s.type, "" if s.state == Structure.State.DONE else "(p%d)" % (s.phase + 1)])
			var r := SimProgress.research(town)
			print("%3d | %s | %d+%d | %d | %.1f | %d | %d | %d | %s | %d %d %d %d %d %d %d | %.2f | %s" % [d + 1, SimProgress.stage_id(town.tier),
				town.population, SimTenants.total(w, town), roundi(SimTenants.mean_happiness(w, town)), town.food_days, town.treasury,
				SimCoins.upkeep_per_day(w, town), SimProgress.techs_known(town), str(r.get("current", "")),
				SimTowns.stock(town, "wood"), SimTowns.stock(town, "stone"), SimTowns.stock(town, "tools"),
				SimTowns.stock(town, "bricks"), SimTowns.stock(town, "goods"), SimTowns.stock(town, "steel"), SimTowns.stock(town, "concrete"),
				ms, ",".join(lms)])
			if town.tier < SimProgress.open_top():
				var miss: Array[String] = []
				for req in SimProgress.requirements(w, town, town.tier + 1):
					if not bool(req["ok"]):
						miss.append("%s %s/%s" % [req["id"], str(req["have"]), str(req["need"])])
				print("      missing: %s" % ", ".join(miss))
				var sites: Array[String] = []
				for sid in SimTowns.index(w, town.id)["sites"]:
					var st: Structure = w.structures[sid]
					sites.append("%s(%s)" % [st.type, SimConstruction.status_text(w, st)])
				print("      sites: %s" % ", ".join(sites))
		if town.tier >= SimProgress.open_top() and SimGreatWork.site(w, town.id) != null 				and SimGreatWork.site(w, town.id).state == Structure.State.DONE:
			marks["great_work"] = d + 1
			break
	var next := town.tier + 1
	if next <= SimProgress.open_top():
		var miss: Array[String] = []
		for req in SimProgress.requirements(w, town, next):
			if not bool(req["ok"]):
				miss.append("%s %s/%s" % [req["id"], str(req["have"]), str(req["need"])])
		print("still missing for %s: %s" % [SimProgress.stage_name(next), ", ".join(miss)])
	var hours := {}
	for k in marks:
		hours[k] = "%.1fh" % (float(marks[k]) / 12.5)
	print("size %d seed %d %s %s: days %s | at 1x %s" % [size, seed_value, preset, difficulty, marks, hours])
	print("ledger: %s" % town.ledger)
	quit()
