extends SceneTree
## Tier pacing: plays a wagon (or big_valley) start with the greedy bot and
## reports the game day of each tier-up, the first settler, the first
## harvest, and how many 3-generation families exist over time.
## 1x = 5 ticks/s: 1 hour of play = 12.5 game days.
##   godot --headless --path godot -s res://tools/balance_pacing.gd -- [days=140] [seed=1] [preset=wagon] [difficulty=normal] [size=192]


func _initialize() -> void:
	var days := 140
	var seed_value := 1
	var preset := "wagon"
	var difficulty := "normal"
	var size := 192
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
	var w := SimSetup.start_new_world(size, seed_value, "solo", [1], preset, difficulty)
	var town: Town = w.towns[World.sorted_ids(w.towns)[0]]
	var marks := {}
	var line := ""
	for d in days:
		for h in 24:
			for cmd in SimAutoPlayer.think(w, town, "greedy"):
				SimCommands.execute(w, 1, cmd)
			Sim.run(w, World.TICKS_PER_HOUR)
		var fam := SimGoals.families_with_generations(w, town)
		for k in [1, 2, 3]:
			if fam >= k and not marks.has("gen%d" % k):
				marks["gen%d" % k] = d + 1
		if town.tier >= 1 and not marks.has("hamlet"):
			marks["hamlet"] = d + 1
		if town.tier >= 2 and not marks.has("village"):
			marks["village"] = d + 1
		if town.tier >= 3 and not marks.has("town"):
			marks["town"] = d + 1
		if town.stats.has("first_settlers") and not marks.has("first_settlers"):
			marks["first_settlers"] = d + 1
		if d % 10 == 9 or d == 14:
			line += " d%d:pop%d/t%d/f%d" % [d + 1, town.population, town.tier, fam]
		if marks.has("town"):
			break
	var hours := {}
	for k in marks:
		hours[k] = "%.1fh" % (float(marks[k]) / 12.5)
	print("size %d seed %d %s %s: days %s | at 1x %s |%s" % [size, seed_value, preset, difficulty, marks, hours, line])
	quit()
