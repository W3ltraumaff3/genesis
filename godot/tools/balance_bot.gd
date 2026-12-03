extends SceneTree
## Balance bot: plays a town with SimAutoPlayer and prints daily curves.
##   godot --headless --path godot -s res://tools/balance_bot.gd -- [style=greedy|passive|neglect] [days=20] [seed=1] [preset=wagon|big_valley]


func _initialize() -> void:
	var style := "greedy"
	var days := 20
	var seed_value := 1
	var preset := "wagon"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("style="):
			style = a.trim_prefix("style=")
		elif a.begins_with("days="):
			days = int(a.trim_prefix("days="))
		elif a.begins_with("seed="):
			seed_value = int(a.trim_prefix("seed="))
		elif a.begins_with("preset="):
			preset = a.trim_prefix("preset=")
	var t0 := Time.get_ticks_msec()
	var w := SimSetup.start_new_world(192, seed_value, "solo", [1], preset)
	var town: Town = w.towns[World.sorted_ids(w.towns)[0]]
	print("%s, style %s, seed %d: town %s at %s" % [preset, style, seed_value, town.name, town.center])
	print("day | pop homeless | food wood stone tools | food_days | happy | built sites | tier | attr | born died wed settl left | feuds crime | first harvest")
	var harvest_day := -1
	for d in days:
		for h in 24:
			for cmd in SimAutoPlayer.think(w, town, style):
				SimCommands.execute(w, 1, cmd)
			Sim.run(w, World.TICKS_PER_HOUR)
			if harvest_day < 0 and int(town.stats.get("made_food", 0)) > 0:
				harvest_day = d
		SimTowns.update_stats(w, town)
		var sites := (SimTowns.index(w, town.id)["sites"] as Array).size()
		var deaths := 0
		for pid in w.people:
			if not (w.people[pid] as Person).alive:
				deaths += 1
		print("%3d | %3d %3d | %4d %4d %4d %3d | %5.1f | %3.0f | %3d %2d | %-7s | %3.0f | %3d %3d %3d %3d %3d | %2d %3d | %s" % [d + 1, town.population, town.homeless,
			SimTowns.stock(town, "food"), SimTowns.stock(town, "wood"), SimTowns.stock(town, "stone"), SimTowns.stock(town, "tools"),
			town.food_days, float(town.stats.get("happiness", 0.0)), int(town.stats.get("built", 0)), sites,
			SimCatalog.TIER_IDS[town.tier], town.attractiveness, int(town.stats.get("births", 0)), deaths,
			int(town.stats.get("weddings", 0)), int(town.stats.get("settlers", 0)), int(town.stats.get("emigrated", 0)),
			w.feuds.size(), int(town.stats.get("crimes", 0)), ("day %d" % (harvest_day + 1)) if harvest_day >= 0 else "-"])
	print("done in %d ms" % (Time.get_ticks_msec() - t0))
	var kinds: Dictionary = {}
	for e in w.events:
		kinds[e["kind"]] = int(kinds.get(e["kind"], 0)) + 1
	print("events (last %d): %s" % [w.events.size(), kinds])
	var out := "user://maps"
	DirAccess.make_dir_recursive_absolute(out)
	var path := out.path_join("bot_%s_%s_%d.png" % [preset, style, seed_value])
	var map: Image = load("res://tools/balance_worldmap.gd").render(w)
	var c := town.center
	var r := town.radius + 6
	map.get_region(Rect2i(c - Vector2i(r, r), Vector2i(2 * r, 2 * r)).intersection(Rect2i(0, 0, w.size, w.size))).save_png(path)
	print("map: ", ProjectSettings.globalize_path(path))
	quit()
