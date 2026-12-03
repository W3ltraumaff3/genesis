extends TestCase
## The faith reservoir (faith_and_goals.md §1b): soft caps from devotees and
## holy places, diminishing income, fading surplus, tier-scaled costs and the
## late-game sinks (bless the town, consecrate, holy sites, sermons).

const AREAS := ["sim", "econ"]


func _town(w: World) -> Town:
	return w.towns[World.sorted_ids(w.towns)[0]]


func _rv(key: String) -> float:
	return SimEconData.f("powers.reservoir." + key)


func test_cap_follows_devotees_and_holy_places() -> void:
	var w := SimSetup.start_new_world(192, 91, "solo", [1], "wagon")
	Sim.run(w, 61)
	var town := _town(w)
	for pid in SimTowns.residents(w, town.id):
		(w.people[pid] as Person).devotion[1] = 50.0
	var caps := SimFaith.compute_caps(w)
	var n := SimTowns.residents(w, town.id).size()
	var expect := _rv("base") + _rv("per_devotee") * n + _rv("per_holy") * 1.0
	assert_near(float(caps[1]), expect, 0.001, "base + devotees + one shrine")
	for pid in SimTowns.residents(w, town.id):
		(w.people[pid] as Person).devotion[1] = 25.0
	assert_near(float(SimFaith.compute_caps(w)[1]), _rv("base") + _rv("per_devotee") * n * 0.5 + _rv("per_holy"), 0.001,
		"half-hearted believers count half")
	SimConstruction.create_done(w, town, "chapel", Vector2i(4, 4), 0, 1)
	assert_near(float(SimFaith.compute_caps(w)[1]), _rv("base") + _rv("per_devotee") * n * 0.5 + _rv("per_holy") * 4.0, 0.001,
		"a chapel weighs three shrines")
	# Early game stays as before: a small pool earns in full.
	w.faith_caps = SimFaith.compute_caps(w)
	w.faith_pools[1] = 30.0
	assert_eq(SimFaith.income_factor(w, 1), 1.0, "full income far below the cap")


func test_diminishing_income_and_fading_surplus() -> void:
	var w := SimSetup.start_new_world(192, 92, "solo", [1], "wagon")
	Sim.step(w)
	w.faith_caps = {1: 200.0}
	w.faith_pools[1] = 100.0
	assert_eq(SimFaith.income_factor(w, 1), 1.0, "below 60 %")
	w.faith_pools[1] = 160.0
	assert_near(SimFaith.income_factor(w, 1), lerpf(1.0, _rv("income_at_cap"), 0.5), 0.001, "halfway to the cap")
	w.faith_pools[1] = 260.0
	assert_eq(SimFaith.income_factor(w, 1), _rv("income_over_cap"), "a trickle above the cap")
	# Prayer income uses the factor.
	for pid in w.person_ids():
		(w.people[pid] as Person).devotion[1] = 50.0
	var town := _town(w)
	town.faith = 10.0
	SimFaith.fine(w)
	assert_near(SimFaith.pool(w, 1), 260.0 + 10.0 * 0.5 * SimEconData.f("powers.faith.prayer_yield") * _rv("income_over_cap"), 0.001,
		"income shrinks when the pool is full")
	# Surplus fades by 1 % of the excess over 80 % per hour, never below.
	w.faith_pools[1] = 300.0
	var lost := SimFaith.fade(w, 1)
	assert_near(lost, (300.0 - 160.0) * _rv("decay_per_hour"), 0.001, "fades from the excess")
	w.faith_pools[1] = 150.0
	assert_eq(SimFaith.fade(w, 1), 0.0, "no fading below 80 %")
	# Long run: an untouched pool settles near its cap instead of growing forever.
	w.faith_pools[1] = 5000.0
	Sim.run(w, 6 * World.TICKS_PER_DAY)
	assert_true(SimFaith.pool(w, 1) < 1500.0, "a hoard melts away (%.0f, cap %.0f)" % [SimFaith.pool(w, 1), SimFaith.cap(w, 1)])
	assert_true(w.faith_caps.has(1), "caps are published for the HUD")


func test_tier_scales_costs_where_sensible() -> void:
	var w := SimSetup.start_new_world(192, 93, "solo", [1], "wagon")
	Sim.step(w)
	var town := _town(w)
	var field := SimSetup.place_done(w, town, "farm_field", town.center + Vector2i(6, 6), 14)
	var cmd := {"type": "power_bless_field", "structure": field.id}
	w.faith_pools[1] = 1000.0
	assert_eq(int(SimPowers.validate(w, 1, cmd)["cost"]), 15, "camp: plan cost")
	town.tier = Town.Tier.VILLAGE
	assert_eq(int(SimPowers.validate(w, 1, cmd)["cost"]), roundi(15 * 1.25), "village: x1.25")
	town.tier = Town.Tier.TOWN
	assert_eq(int(SimPowers.validate(w, 1, cmd)["cost"]), roundi(15 * 1.5), "town: x1.5")
	assert_eq(int(SimPowers.validate(w, 1, {"type": "power_rain", "tile": field.tile})["cost"]), 30, "rain scales too")
	var p: Person = w.people[w.person_ids()[0]]
	assert_eq(int(SimPowers.validate(w, 1, {"type": "power_heal", "person": p.id})["cost"]), 10, "healing a person does not")


func test_bless_the_town() -> void:
	var w := SimSetup.start_new_world(192, 94, "solo", [1], "big_valley")
	Sim.step(w)
	var town := _town(w)
	w.faith_pools[1] = 1000.0
	var cmd := {"type": "power_bless_town", "town": town.id}
	assert_eq(str(SimCommands.validate(w, 1, cmd)["code"]), "tier_too_low_power", "village first")
	town.tier = Town.Tier.VILLAGE
	var r := SimCommands.execute(w, 1, cmd)
	assert_true(bool(r["ok"]), "blessed: %s" % r)
	assert_eq(int(r["cost"]), maxi(80, 6 * town.population), "6 faith per person")
	for sid in SimTowns.index(w, town.id)["workplaces"]:
		var s: Structure = w.structures[sid]
		if s.type == "farm_field":
			assert_eq(s.blessed_until, w.tick + 3 * World.TICKS_PER_DAY, "every field blessed for the season")
	var p: Person = w.people[w.person_ids()[0]]
	var found := false
	for e in p.mood_effects:
		found = found or str(e["label"]) == "A blessed season"
	assert_true(found, "everyone feels it")
	assert_eq(str(SimCommands.validate(w, 1, cmd)["code"]), "already_blessed", "one season at a time")


func test_consecrate_and_holy_site() -> void:
	var w := SimSetup.start_new_world(192, 95, "solo", [1], "wagon")
	Sim.run(w, 61)
	var town := _town(w)
	w.faith_pools[1] = 2000.0
	var shrine: Structure = w.structures[(SimTowns.index(w, town.id)["shrines"] as Array)[0]]
	var cmd := {"type": "power_consecrate", "structure": shrine.id}
	assert_eq(str(SimCommands.validate(w, 1, cmd)["code"]), "tier_too_low_power", "a village consecrates")
	town.tier = Town.Tier.VILLAGE
	var cap0 := float(SimFaith.compute_caps(w)[1])
	var r := SimCommands.execute(w, 1, cmd)
	assert_true(bool(r["ok"]) and int(r["cost"]) == 120, "consecrated for 120: %s" % r)
	assert_true(shrine.consecrated, "marked")
	assert_true(float(SimFaith.compute_caps(w)[1]) - cap0 >= _rv("per_holy") * 2.0, "the cap grew by the consecration")
	assert_eq(str(SimCommands.validate(w, 1, cmd)["code"]), "already_consecrated", "once")
	# Prayers there count double.
	var p: Person = w.people[w.person_ids()[0]]
	for pid in w.person_ids():
		(w.people[pid] as Person).devotion[1] = 50.0
		(w.people[pid] as Person).steps.clear()
	p.steps.assign([{"k": "act", "fx": "pray", "t": 30, "go": true}])
	p.target_id = shrine.id
	w.faith_pools[1] = 0.0
	town.faith = 10.0
	SimFaith.fine(w)
	assert_near(SimFaith.pool(w, 1), 10.0 * 0.5 * 2.0 * SimEconData.f("powers.faith.prayer_yield"), 0.05, "double at a consecrated shrine")
	# A garden becomes a holy site at Town tier: faith coverage around it.
	w.faith_pools[1] = 2000.0
	var garden := SimSetup.place_done(w, town, "garden", town.center + Vector2i(-8, 6), 14)
	var gcmd := {"type": "power_consecrate", "structure": garden.id}
	assert_eq(str(SimCommands.validate(w, 1, gcmd)["code"]), "tier_too_low_power", "holy sites need a town")
	town.tier = Town.Tier.TOWN
	var rg := SimCommands.execute(w, 1, gcmd)
	assert_true(bool(rg["ok"]) and int(rg["cost"]) == 400, "holy site for 400: %s" % rg)
	assert_true(SimCoverage.at(w, town.id, "faith", garden.tile) > 0, "a holy site gives faith coverage")
	var well := SimSetup.place_done(w, town, "well", town.center, 14)
	assert_eq(str(SimCommands.validate(w, 1, {"type": "power_consecrate", "structure": well.id})["code"]), "not_holy", "not a well")


func test_sermons_convert_rival_believers() -> void:
	var w := SimSetup.start_new_world(384, 36, "rivals", [1, 2], "wagon")
	Sim.step(w)
	var ids := World.sorted_ids(w.towns)
	var mine: Town = w.towns[ids[0]]
	var theirs: Town = w.towns[ids[1]]
	w.faith_pools[1] = 1000.0
	assert_eq(str(SimCommands.validate(w, 1, {"type": "power_convert", "town": mine.id})["code"]), "own_town", "not at home")
	for pid in SimTowns.residents(w, theirs.id):
		var p: Person = w.people[pid]
		p.pos = Vector2(theirs.center)
	var before := 0.0
	for pid in SimTowns.residents(w, theirs.id):
		before += SimFaith.devotion(w.people[pid], 1)
	var r := SimCommands.execute(w, 1, {"type": "power_convert", "town": theirs.id})
	assert_true(bool(r["ok"]), "preached: %s" % r)
	assert_eq(int(r["cost"]), maxi(100, 12 * theirs.population), "priced by the audience")
	assert_eq(int(r["moved"]), theirs.population, "everyone listened")
	var after := 0.0
	for pid in SimTowns.residents(w, theirs.id):
		after += SimFaith.devotion(w.people[pid], 1)
	assert_true(after > before, "devotion to the preacher grew")
	assert_eq(str(SimCommands.validate(w, 1, {"type": "power_convert", "town": theirs.id})["code"]), "too_soon", "cooldown")
	var solo := SimSetup.start_new_world(192, 36, "solo", [1], "wagon")
	assert_eq(str(SimCommands.validate(solo, 1, {"type": "power_convert", "town": _town(solo).id})["code"]), "not_rivals", "rivals only")


func test_crowds_yield_less_per_head() -> void:
	assert_eq(SimFaith.crowd_factor(6), 1.0, "a hamlet prays in full")
	assert_eq(SimFaith.crowd_factor(30), 1.0, "up to 30 people")
	assert_near(SimFaith.crowd_factor(120), 0.5, 0.001, "four times the people, twice the faith")
