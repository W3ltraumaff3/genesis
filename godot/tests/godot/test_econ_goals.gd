extends TestCase
## Tiers, unlocks, milestone goals, difficulty presets and scenarios
## (faith_and_goals.md §5-§6, economy.md §8).

const AREAS := ["sim", "econ"]


func _town(w: World) -> Town:
	return w.towns[World.sorted_ids(w.towns)[0]]


func test_tier_progress_unlocks_and_gating() -> void:
	var w := SimSetup.start_new_world(192, 21, "solo", [1], "wagon")
	var town := _town(w)
	Sim.step(w)
	var prog := SimGoals.tier_progress(w, town)
	assert_eq(int(prog["next"]), Town.Tier.HAMLET, "next is hamlet")
	var ids: Array = []
	for r in prog["requirements"]:
		ids.append(r["id"])
		assert_true(r.has("have") and r.has("need") and r.has("text"), "requirement has data")
	for want in ["people", "housed", "food_days"]:
		assert_has(ids, want, "hamlet requirement")
	var spot := SimSetup.find_spot(w, town, "market", town.center, 20)
	var placed := SimCommands.check_placement(w, town, "market", spot.get("tile", town.center + Vector2i(5, 5)), 0)
	assert_eq(str(placed["code"]), "locked", "village buildings locked at camp")
	# Ten stages (plans/PROGRESSION_PLAN.md §2): markets and festivals come
	# with the market town, the chapel and town hall with the town.
	var un := SimGoals.unlocks(Town.Tier.MARKET_TOWN)
	assert_has(un["buildings"], "market", "the market town unlocks the market")
	assert_has(un["features"], "Festivals", "and festivals")
	assert_has(SimGoals.unlocks(Town.Tier.HAMLET)["buildings"], "quarry", "the hamlet unlocks the quarry (stone for the Stone Circle)")
	assert_has(SimGoals.unlocks(Town.Tier.HAMLET)["buildings"], "workshop", "and the workshop (tools)")
	assert_has(SimGoals.unlocks(Town.Tier.VILLAGE)["buildings"], "storehouse", "the village unlocks the storehouse")
	assert_has(SimGoals.unlocks(Town.Tier.TOWN)["buildings"], "chapel", "the town unlocks the chapel")
	assert_has(SimGoals.unlocks(Town.Tier.TOWN)["buildings"], "town_hall", "town unlocks the town hall")
	assert_has(SimGoals.unlocks(Town.Tier.INDUSTRIAL_CITY)["buildings"], "factory", "the industrial city unlocks the factory")
	assert_has(SimGoals.unlocks(Town.Tier.MEGACITY)["buildings"], "sky_spire", "the megacity unlocks the Great Work")
	# A tier-up pays faith and announces the unlocks.
	SimGoals.hourly(w, town)
	var pool := SimFaith.pool(w, 1)
	town.tier = Town.Tier.HAMLET
	town.goals["active"] = []
	SimGoals.hourly(w, town)
	assert_near(SimFaith.pool(w, 1) - pool, float(SimEconData.get_value("goals.tier_reward")[1]), 0.001, "tier reward")
	var ev := SimEcon.events_since(w, 0, "tier_up")
	assert_eq(ev.size(), 1, "tier-up event")
	assert_true(str(ev[0]["text"]).contains("hamlet"), "names the stage: %s" % ev[0]["text"])
	assert_eq(str(ev[0]["data"]["stage"]), "hamlet", "event carries the stage id")


func test_generations_are_a_milestone_not_a_gate() -> void:
	var w := SimSetup.start_new_world(192, 22, "solo", [1], "wagon")
	var town := _town(w)
	assert_eq(SimGoals.families_with_generations(w, town), 0, "no grandchildren yet")
	assert_true(SimHooks.tier_extra_ok(w, town, Town.Tier.TOWN), "no stage waits for generations")
	for st in range(1, SimProgress.stage_count()):
		for r in SimProgress.requirements(w, town, st):
			assert_false(str(r["id"]).contains("generation"), "stage %d has no generations rule" % st)
	var hh := SimPeople.create_household(w, town, "Line")
	var g := SimPeople.create(w, town, hh, 0, 70.0, town.center)
	var p := SimPeople.create(w, town, hh, 1, 45.0, town.center)
	p.parent_ids = PackedInt32Array([g.id])
	var c := SimPeople.create(w, town, hh, 0, 10.0, town.center)
	c.parent_ids = PackedInt32Array([p.id])
	assert_eq(SimGoals.families_with_generations(w, town), 1, "one family with three generations")
	assert_eq(SimGoals.metric(w, town, "generations"), 1.0, "the milestone metric counts it")
	assert_false(SimGoals.goal_def("generations").is_empty(), "the milestone goal exists")
	assert_true(int(SimGoals.goal_def("generations").get("reward", 0)) > 0, "and pays a reward")


func test_goals_progress_and_rewards() -> void:
	var w := SimSetup.start_new_world(192, 21, "solo", [1], "wagon")
	var town := _town(w)
	Sim.run(w, 61)
	var act: Array = town.goals["active"]
	assert_eq(act.size(), 3, "three active goals")
	assert_has(act, "roof", "first goal: a roof for everyone")
	var panel := SimGoals.active(w, town)
	assert_eq(panel.size(), 3, "panel data")
	assert_true(panel[0].has("progress") and panel[0].has("target") and panel[0].has("reward"), "panel fields")
	var pool := SimFaith.pool(w, 1)
	for k in 2:
		SimSetup.place_done(w, town, "cottage", town.center, 20)
	SimTowns.hourly(w, town)
	assert_eq(town.homeless, 0, "everyone housed")
	SimGoals.hourly(w, town)
	assert_has(town.goals["done"], "roof", "roof goal done")
	assert_false((town.goals["active"] as Array).has("roof"), "replaced by the next goal")
	assert_eq((town.goals["active"] as Array).size(), 3, "still three active")
	assert_true(SimFaith.pool(w, 1) >= pool + 10.0, "faith reward paid")
	assert_true(SimEcon.events_since(w, 0, "goal").size() >= 1, "goal event")
	assert_eq(SimGoals.metric(w, town, "homes_for_all"), 1.0, "metric")
	assert_eq(SimGoals.metric(w, town, "household_size"), float(maxi(SimTowns.members(w, w.households[w.households.keys()[0]]).size(),
		SimTowns.members(w, w.households[w.households.keys()[1]]).size())), "household size metric")


func test_difficulty_presets() -> void:
	var w := SimSetup.start_new_world(192, 21, "solo", [1], "wagon")
	var expect := {"gentle": [0.75, 0.75, 1.5, 15.0, 1.5, 1.5], "normal": [1.0, 1.0, 1.0, 25.0, 1.0, 1.0], "hard": [1.25, 1.25, 0.75, 35.0, 0.75, 1.0]}
	for id in expect:
		w.difficulty = id
		var e: Array = expect[id]
		assert_eq(SimDifficulty.mult(w, "food"), e[0], "%s food" % id)
		assert_eq(SimDifficulty.mult(w, "construction"), e[1], "%s construction" % id)
		assert_eq(SimDifficulty.mult(w, "faith"), e[2], "%s faith" % id)
		assert_eq(SimDifficulty.mult(w, "emigration_mood"), e[3], "%s emigration" % id)
		assert_eq(SimDifficulty.mult(w, "start"), e[4], "%s start" % id)
		assert_eq(SimDifficulty.mult(w, "start_goods"), e[5], "%s start goods" % id)
	w.difficulty = "gentle"
	var labels: Array = []
	for t in SimHooks.attractiveness_terms(w, _town(w)):
		labels.append(t["label"])
	assert_has(labels, "Gentle valley", "gentle attracts settlers")
	w.difficulty = "hard"
	assert_eq(SimDifficulty.scaled_cost(w, "house"), {"wood": 38, "stone": 25, "tools": 3}, "hard house cost")


func test_configure_world_rules() -> void:
	var w := SimSetup.start_new_world(192, 21, "solo", [1, 2], "wagon")
	assert_eq(str(SimCommands.validate(w, 2, {"type": "configure_world", "difficulty": "hard"})["code"]), "not_host", "host only")
	assert_eq(str(SimCommands.validate(w, 1, {"type": "configure_world", "scenario": "dragons"})["code"]), "unknown_scenario", "unknown")
	assert_true(bool(SimCommands.execute(w, 1, {"type": "configure_world", "difficulty": "hard"})["ok"]), "host sets difficulty")
	assert_eq(w.difficulty, "hard", "set")
	assert_eq(int(w.command_log[w.command_log.size() - 1]["tick"]), SimSetup.start_tick(w), "logged for replays")
	Sim.step(w)
	assert_eq(str(SimCommands.validate(w, 1, {"type": "configure_world", "scenario": "refugees"})["code"]), "too_late", "scenarios only at the start")
	assert_true(bool(SimCommands.validate(w, 1, {"type": "configure_world", "difficulty": "gentle"})["ok"]), "difficulty any time")


func test_refugees_win_and_fail() -> void:
	var w := SimSetup.start_new_world(192, 24, "solo", [1], "wagon")
	var town := _town(w)
	var pop0 := w.people.size()
	var food0 := SimTowns.stock(town, "food")
	var cart: Dictionary = SimScenarios.def("refugees")["cart"]
	assert_true(bool(SimCommands.execute(w, 1, {"type": "configure_world", "scenario": "refugees"})["ok"]), "refugees")
	assert_eq(w.people.size(), pop0 + 20, "twenty refugees arrived")
	assert_eq(SimTowns.stock(town, "food"), food0 + int(cart["food"]), "they brought a cart")
	var hungry := 0
	for pid in w.people:
		if float((w.people[pid] as Person).needs["hunger"]) <= 25.0:
			hungry += 1
	assert_true(hungry >= 20, "they are hungry")
	assert_eq(str(w.scenario["state"]), "running", "running")
	Sim.step(w)
	SimScenarios.check(w, true)
	assert_eq(str(w.scenario["state"]), "running", "not won while camping")
	assert_true(SimScenarios.objectives(w).size() >= 2, "objectives for the UI")
	# Shelter and food: won.
	var copy := SimCodec.from_dict(SimCodec.to_dict(w))
	for k in 8:
		SimSetup.place_done(w, town, "cottage", town.center, town.radius)
	town.stock["food"] = 2000
	SimTowns.hourly(w, town)
	SimScenarios.check(w, false)
	assert_eq(str(w.scenario["state"]), "won", "won: %s homeless" % town.homeless)
	# The copy runs out of time.
	copy.tick = SimSetup.start_tick(w) + 14 * World.TICKS_PER_DAY + 5
	SimScenarios.check(copy, true)
	assert_eq(str(copy.scenario["state"]), "lost", "lost after 14 days")
	assert_true(str(copy.scenario["result"]).contains("Time ran out"), "readable result")


func test_old_grudge_and_faithless() -> void:
	var w := SimSetup.start_new_world(192, 25, "solo", [1], "wagon")
	var town := _town(w)
	SimCommands.execute(w, 1, {"type": "configure_world", "scenario": "old_grudge"})
	var hhs: Array = w.scenario["households"]
	assert_eq(hhs.size(), 2, "two founding families")
	assert_false(SimEcon.find_feud(w, int(hhs[0]), int(hhs[1])).is_empty(), "they feud")
	Sim.step(w)
	var f := SimEcon.find_feud(w, int(hhs[0]), int(hhs[1]))
	SimEcon.end_feud(w, int(f["id"]), "test")
	SimScenarios.check(w, false)
	assert_eq(str(w.scenario["state"]), "running", "peace alone is not enough")
	town.tier = Town.Tier.HAMLET
	SimScenarios.check(w, false)
	assert_eq(str(w.scenario["state"]), "won", "peace and a hamlet")
	# A family leaving loses.
	var w2 := SimSetup.start_new_world(192, 25, "solo", [1], "wagon")
	SimCommands.execute(w2, 1, {"type": "configure_world", "scenario": "old_grudge"})
	var gone: Household = w2.households[int(w2.scenario["households"][0])]
	for pid in gone.member_ids:
		(w2.people[pid] as Person).alive = false
	SimScenarios.check(w2, false)
	assert_eq(str(w2.scenario["state"]), "lost", "a founding family left")
	# Faithless: no shrine, little devotion, no faith.
	var w3 := SimSetup.start_new_world(192, 26, "solo", [1], "wagon")
	var t3 := _town(w3)
	SimCommands.execute(w3, 1, {"type": "configure_world", "scenario": "faithless"})
	Sim.step(w3)
	assert_true((SimTowns.index(w3, t3.id)["shrines"] as Array).is_empty(), "no shrine")
	assert_eq(SimFaith.devotion(w3.people[w3.person_ids()[0]], 1), 10.0, "devotion 10")
	assert_true(SimFaith.pool(w3, 1) < 1.0, "no faith")
	SimSetup.place_done(w3, t3, "shrine", t3.center, 12)
	SimScenarios.check(w3, false)
	assert_eq(str(w3.scenario["state"]), "running", "a shrine alone is not enough")
	for pid in SimTowns.residents(w3, t3.id):
		(w3.people[pid] as Person).devotion[1] = 40.0
	SimScenarios.check(w3, false)
	assert_eq(str(w3.scenario["state"]), "won", "faith returned")


func test_sandbox_never_ends() -> void:
	var w := SimSetup.start_new_world(192, 27, "solo", [1], "wagon")
	w.tick = 100 * World.TICKS_PER_DAY
	SimScenarios.check(w, true)
	assert_true(w.scenario.is_empty(), "no scenario, no game over")
