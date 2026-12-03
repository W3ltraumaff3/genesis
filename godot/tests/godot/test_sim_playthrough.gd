extends TestCase
## The wagon start plays to the first harvest with an ordinary player
## (SimAutoPlayer issuing commands); neglect is survivable for the code.

const AREAS := ["sim"]


func _play(style: String, days: int, preset: String = "wagon") -> World:
	var w := SimSetup.start_new_world(192, 71, "solo", [1], preset)
	var town: Town = w.towns[World.sorted_ids(w.towns)[0]]
	for h in days * 24:
		for cmd in SimAutoPlayer.think(w, town, style):
			var res := SimCommands.execute(w, 1, cmd)
			assert_true(bool(res["ok"]), "bot command accepted: %s %s" % [cmd, res])
		Sim.run(w, World.TICKS_PER_HOUR)
	SimTowns.update_stats(w, town)
	return w


func test_wagon_start_reaches_first_harvest() -> void:
	var w := _play("greedy", 4)
	var town: Town = w.towns[World.sorted_ids(w.towns)[0]]
	assert_eq(town.homeless, 0, "everyone has a roof")
	assert_true(int(town.stats.get("made_food", 0)) > 0, "first harvest landed")
	assert_true(int(town.stats.get("made_wood", 0)) > 0, "woodcutter delivers")
	assert_true(town.food_days > 3.0, "food is secure (%.1f days)" % town.food_days)
	assert_true(float(town.stats.get("happiness", 0.0)) > 55.0, "people are content")


func test_neglected_town_starves_without_breaking() -> void:
	var w := _play("neglect", 9)
	var town: Town = w.towns[World.sorted_ids(w.towns)[0]]
	assert_eq(SimTowns.stock(town, "food"), 0, "the wagon food ran out")
	assert_true(float(town.stats.get("happiness", 100.0)) < 45.0, "unhappiness is visible")
	for pid in w.people:
		var p: Person = w.people[pid]
		assert_true(float(p.needs["health"]) >= 1.0, "health floors at 1 until life cycle rules exist")


func test_big_valley_grows_to_village() -> void:
	var w := _play("greedy", 14, "big_valley")
	var town: Town = w.towns[World.sorted_ids(w.towns)[0]]
	assert_true(town.tier >= Town.Tier.HAMLET, "reached hamlet (tier %d)" % town.tier)
	assert_true(town.homeless <= 4, "nearly everyone housed (%d homeless)" % town.homeless)
	assert_true(town.radius > SimTowns.base_radius(w, town), "territory grew with the tier")
