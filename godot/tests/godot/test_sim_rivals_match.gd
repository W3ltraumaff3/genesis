extends TestCase
## Rival gods bot matches to the end: win detection, standings, post-game.

const AREAS := ["sim"]


func test_devotees_match_has_a_winner() -> void:
	var tool: GDScript = load("res://tools/balance_rivals.gd")
	var r: Dictionary = tool.play(192, 5, 2, "devotees", 1, 12, false)
	assert_true(int(r["winner"]) in [1, 2], "a god won: %s" % [r])
	assert_true(int(r["day"]) >= World.DAYS_PER_YEAR and int(r["day"]) <= World.DAYS_PER_YEAR + 1, "after one year (day %d)" % int(r["day"]))
	assert_false(str(r["reason"]).is_empty(), "with a reason")
	assert_true(bool(r["winner_kept"]), "the result stays after the match")
	assert_true(bool(r["load_same_hash"]) and bool(r["load_keeps_winner"]), "saved with the result")
	var table: Array = r["standings"]
	assert_eq(table.size(), 2, "both gods ranked")
	assert_eq(int(r["rejected"]), 0, "bots only issue valid commands")


func test_tier_match_detects_town_tier() -> void:
	var tool: GDScript = load("res://tools/balance_rivals.gd")
	var players: Array = [{"id": 1, "name": "A"}, {"id": 2, "name": "B"}]
	var w := SimSetup.start_new_world(192, 6, "rivals", players, "wagon")
	SimCommands.execute(w, 1, {"type": "configure_world", "rivals_win": "tier"})
	var t: Town = w.towns[World.sorted_ids(w.towns)[1]]
	t.tier = Town.Tier.TOWN
	# Win checks run with the day's late rules (Sim.LATE_MINUTE, 12:49); a new
	# world's first day (from 07:00) has no daily rules yet.
	Sim.run(w, World.TICKS_PER_DAY + posmod(Sim.LATE_MINUTE + 1 - w.tick, World.TICKS_PER_DAY))
	assert_eq(int(w.rivals["winner"]), t.founder_player, "first to Town tier wins")
	var won := false
	for e in w.events:
		if str(e["kind"]) == "rivals_won":
			won = true
	assert_true(won, "win event")
	var before := int(w.rivals["winner"])
	(w.towns[World.sorted_ids(w.towns)[0]] as Town).tier = Town.Tier.TOWN
	Sim.run(w, World.TICKS_PER_DAY)
	assert_eq(int(w.rivals["winner"]), before, "the first winner stands")
	assert_true(tool != null, "match tool loads")
