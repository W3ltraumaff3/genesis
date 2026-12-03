extends SceneTree
## Rival gods bot match: 2-4 gods, each town planned by SimAutoPlayer for its
## own god, played until someone wins (or the day limit), then a few days of
## post-game, a save/load round trip and the final standings.
##   godot --headless --path godot -s res://tools/balance_rivals.gd -- [gods=3] [win=devotees|tier] [years=3] [days=200] [seed=1] [size=384]


func _initialize() -> void:
	var gods := 3
	var win := "devotees"
	var years := 3
	var days := 200
	var seed_value := 1
	var size := 384
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=")
		if kv.size() != 2:
			continue
		match kv[0]:
			"gods":
				gods = int(kv[1])
			"win":
				win = kv[1]
			"years":
				years = int(kv[1])
			"days":
				days = int(kv[1])
			"seed":
				seed_value = int(kv[1])
			"size":
				size = int(kv[1])
	var result := play(size, seed_value, gods, win, years, days, true)
	print("result: %s" % [result])
	quit()


## Plays a match; returns { winner, reason, day, standings, ok_after_win, hash_after_load }.
static func play(size: int, seed_value: int, gods: int, win: String, years: int, days: int, verbose: bool) -> Dictionary:
	var players: Array = []
	for g in gods:
		players.append({"id": g + 1, "name": "God %d" % (g + 1)})
	var w := SimSetup.start_new_world(size, seed_value, "rivals", players, "wagon")
	var cfg := SimCommands.execute(w, 1, {"type": "configure_world", "rivals_win": win, "rivals_years": years})
	if verbose:
		print("rivals %d gods, win %s (%d years), towns %d, configure %s" % [gods, win, years, w.towns.size(), cfg["ok"]])
	var won_day := -1
	var rejected := 0
	for d in days:
		for h in 24:
			for tid in World.sorted_ids(w.towns):
				var t: Town = w.towns[tid]
				for cmd in SimAutoPlayer.think(w, t, "greedy"):
					if not bool(SimCommands.execute(w, t.founder_player, cmd)["ok"]):
						rejected += 1
			Sim.run(w, World.TICKS_PER_HOUR)
		if verbose and d % 10 == 9:
			var row: Array = []
			for s in SimRivals.standings(w):
				row.append("%s: %d devotees, tier %d, faith %.0f" % [s["name"], s["devotees"], s["best_tier"], s["faith"]])
			print("day %3d | %s" % [d + 1, " | ".join(row)])
		if int(w.rivals.get("winner", 0)) != 0:
			won_day = d + 1
			break
	var out := {"winner": int(w.rivals.get("winner", 0)), "reason": str(w.rivals.get("reason", "")), "day": won_day,
		"rejected": rejected}
	# Post-game: the world keeps running; the result stays; saves keep it.
	Sim.run(w, 2 * World.TICKS_PER_DAY)
	out["winner_kept"] = int(w.rivals.get("winner", 0)) == out["winner"]
	out["standings"] = SimRivals.standings(w)
	var save: GDScript = load("res://src/autoload/save.gd")
	var back: World = save.from_bytes(save.to_bytes(w))
	out["load_same_hash"] = SimCodec.state_hash(back) == SimCodec.state_hash(w)
	out["load_keeps_winner"] = int(back.rivals.get("winner", 0)) == out["winner"]
	return out
