extends TestCase
## The wagon start plays to the first harvest with an ordinary player
## (SimAutoPlayer issuing commands); neglect is survivable for the code.

const AREAS := ["sim"]


func _play(style: String, days: int, preset: String = "wagon", difficulty: String = "normal", wood: int = -1) -> World:
	var w := SimSetup.start_new_world(192, 71, "solo", [1], preset, difficulty)
	var town: Town = w.towns[World.sorted_ids(w.towns)[0]]
	if wood >= 0:
		town.stock["wood"] = wood
	_bot(w, town, style, days)
	return w


func _bot(w: World, town: Town, style: String, days: int) -> void:
	for h in days * 24:
		for cmd in SimAutoPlayer.think(w, town, style):
			var res := SimCommands.execute(w, 1, cmd)
			assert_true(bool(res["ok"]), "bot command accepted: %s %s" % [cmd, res])
		Sim.run(w, World.TICKS_PER_HOUR)
	SimTowns.update_stats(w, town)


func test_wagon_start_reaches_first_harvest() -> void:
	var w := _play("greedy", 4)
	var town: Town = w.towns[World.sorted_ids(w.towns)[0]]
	for hid in World.sorted_ids(w.households):
		var hh: Household = w.households[hid]
		if hh.founded_tick == SimSetup.start_tick(w) and not hh.tent:
			assert_true(hh.home_id != 0, "the founding %s family has a roof" % hh.name)
	assert_true(town.homeless <= 4, "newcomers at most camp briefly (%d)" % town.homeless)
	assert_true(int(town.stats.get("made_food", 0)) > 0, "first harvest landed")
	assert_true(int(town.stats.get("made_wood", 0)) > 0, "woodcutter delivers")
	assert_true(town.food_days > 3.0, "food is secure (%.1f days)" % town.food_days)
	assert_true(float(town.stats.get("happiness", 0.0)) > 55.0, "people are content")


func test_hard_start_builds_a_woodcutter() -> void:
	# Hard keeps the founders' cart whole: two cottages and a field leave
	# enough for the first woodcutter, so wood never stays at zero.
	var w := _play("greedy", 6, "wagon", "hard")
	var town: Town = w.towns[World.sorted_ids(w.towns)[0]]
	assert_true(_done(w, town, "woodcutter") >= 1, "a woodcutter stands by day 6")
	assert_true(int(town.stats.get("made_wood", 0)) > 0, "it delivers wood")
	assert_true(town.population > 6 or SimTowns.stock(town, "wood") > 0, "the town is not stuck")


func test_spent_cart_gathers_wood_for_the_first_woodcutter() -> void:
	# Two cottages and a field take the whole cart: the bot still stakes out a
	# woodcutter and the stalled site starts deadlock gathering (economy.md §4).
	var cost := 2 * int(SimCatalog.building("cottage")["cost_int"]["wood"]) + int(SimCatalog.building("farm_field")["cost_int"]["wood"])
	var w := _play("greedy", 7, "wagon", "normal", cost)
	var town: Town = w.towns[World.sorted_ids(w.towns)[0]]
	# Wood comes by hand (deadlock gathering) or from a passing trader.
	assert_true(int(town.stats.get("gathered_wood", 0)) + int(town.stats.get("bought_wood", 0)) > 0, "wood gathered by hand or bought")
	assert_true(_done(w, town, "woodcutter") >= 1, "the first woodcutter got built")
	assert_true(int(town.stats.get("made_wood", 0)) > 0, "and delivers wood")


func _done(w: World, town: Town, building_id: String) -> int:
	var n := 0
	for sid in SimTowns.index(w, town.id)["all"]:
		var s: Structure = w.structures[sid]
		if s.type == building_id and s.state == Structure.State.DONE:
			n += 1
	return n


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
	assert_true(town.homeless <= town.population / 6, "nearly everyone housed (%d of %d homeless)" % [town.homeless, town.population])
	assert_true(town.radius > SimTowns.base_radius(w, town), "territory grew with the tier")


func test_first_twenty_minutes() -> void:
	# 20 real minutes at 1x = 6000 ticks: roof, food, first settlers, first prayer.
	var w := SimSetup.start_new_world(192, 72, "solo", [1], "wagon")
	var town: Town = w.towns[World.sorted_ids(w.towns)[0]]
	var housed_tick := -1
	while w.tick < SimSetup.start_tick(w) + 6000:
		for cmd in SimAutoPlayer.think(w, town, "greedy"):
			SimCommands.execute(w, 1, cmd)
		Sim.run(w, World.TICKS_PER_HOUR)
		SimTowns.update_stats(w, town)
		if housed_tick < 0 and town.homeless == 0:
			housed_tick = w.tick
	var kinds := {}
	for e in w.events:
		kinds[e["kind"]] = true
	assert_true(housed_tick >= 0 and housed_tick < SimSetup.start_tick(w) + 2 * World.TICKS_PER_DAY, "a roof for everyone within two days (tick %d)" % housed_tick)
	assert_true(int(town.stats.get("made_food", 0)) > 0, "the first harvest")
	assert_true(kinds.has("settlers_waiting"), "the first settler family asks to join: %s" % [kinds.keys()])
	assert_true(kinds.has("petition"), "the first prayer arrives")


func test_big_valley_starts_housed_and_fed() -> void:
	var w := SimSetup.start_new_world(192, 73, "big_valley", [1])
	var town: Town = w.towns[World.sorted_ids(w.towns)[0]]
	SimTowns.update_stats(w, town)
	assert_eq(town.homeless, 0, "everyone has a home on day one")
	assert_true(SimGoals.families_with_generations(w, town) >= 1, "a three-generation family")
	Sim.run(w, 2 * World.TICKS_PER_DAY)
	SimTowns.update_stats(w, town)
	assert_eq(town.homeless, 0, "still housed on day two")
	assert_true(town.food_days > 3.0, "food is secure (%.1f days)" % town.food_days)
	var made := int(town.stats.get("made_food", 0))
	assert_true(made > 40, "the fields feed the village (%d food made)" % made)
