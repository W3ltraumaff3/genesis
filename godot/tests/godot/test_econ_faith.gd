extends TestCase
## Faith (faith_and_goals.md §1-§4): income from prayer, every power's cost,
## effect and validation, witnesses, petitions.

const AREAS := ["sim", "econ"]

var w: World
var town: Town


func before_each() -> void:
	w = SimSetup.start_new_world(192, 21, "solo", [1], "wagon")
	town = w.towns[World.sorted_ids(w.towns)[0]]
	Sim.step(w)


func _adult(skip: Array = []) -> Person:
	for pid in SimTowns.residents(w, town.id):
		var p: Person = w.people[pid]
		if p.stage == Person.Stage.ADULT and not skip.has(p.id):
			return p
	return null


func _cmd(cmd: Dictionary) -> Dictionary:
	return SimCommands.execute(w, 1, cmd)


func test_devotion_initialised_and_income_follows_devotion() -> void:
	var p := _adult()
	assert_true(SimFaith.devotion(p, 1) > 30.0, "starting devotion (%.1f)" % SimFaith.devotion(p, 1))
	assert_eq(SimFaith.congregation(w, p), 1, "follows the only god")
	var gains := {}
	for dev in [80.0, 20.0]:
		for pid in SimTowns.residents(w, town.id):
			(w.people[pid] as Person).devotion[1] = dev
		w.faith_pools[1] = 0.0
		town.faith = 10.0
		SimFaith.fine(w)
		gains[dev] = SimFaith.pool(w, 1)
	assert_near(float(gains[80.0]), 10.0 * 0.8 * SimEconData.f("powers.faith.prayer_yield"), 0.001, "yield = raw x devotion x prayer_yield")
	assert_near(float(gains[80.0]) / float(gains[20.0]), 4.0, 0.001, "income proportional to devotion")
	assert_eq(town.faith, 0.0, "the prayer buffer was drained")
	# Fear counts, but less.
	for pid in SimTowns.residents(w, town.id):
		var q: Person = w.people[pid]
		q.devotion[1] = 0.0
		q.fear[1] = 100.0
	w.faith_pools[1] = 0.0
	town.faith = 10.0
	SimFaith.fine(w)
	assert_near(SimFaith.pool(w, 1), 10.0 * SimEconData.f("powers.faith.fear_yield") * SimEconData.f("powers.faith.prayer_yield"), 0.001, "fear-based faith yields less")


func test_difficulty_scales_faith_and_chapel_doubles() -> void:
	for pid in SimTowns.residents(w, town.id):
		(w.people[pid] as Person).devotion[1] = 50.0
	w.difficulty = "gentle"
	w.faith_pools[1] = 0.0
	town.faith = 10.0
	SimFaith.fine(w)
	assert_near(SimFaith.pool(w, 1), 10.0 * 0.5 * SimEconData.f("powers.faith.prayer_yield") * 1.5, 0.001, "gentle x1.5")
	w.difficulty = "hard"
	w.faith_pools[1] = 0.0
	town.faith = 10.0
	SimFaith.fine(w)
	assert_near(SimFaith.pool(w, 1), 10.0 * 0.5 * SimEconData.f("powers.faith.prayer_yield") * 0.75, 0.001, "hard x0.75")
	w.difficulty = "normal"
	# One person praying at a chapel (faith_bonus 2).
	var p := _adult()
	var chapel := SimConstruction.create_done(w, town, "chapel", Vector2i(3, 3), 0, 1)
	p.steps.assign([{"k": "act", "fx": "pray", "t": 30, "go": true}])
	p.target_id = chapel.id
	w.faith_pools[1] = 0.0
	town.faith = 10.0
	SimFaith.fine(w)
	assert_near(SimFaith.pool(w, 1), 10.0 * 0.5 * 2.0 * SimEconData.f("powers.faith.prayer_yield"), 0.001, "prayers at a chapel count double")


func test_a_day_of_prayer_fills_the_pool() -> void:
	Sim.run(w, World.TICKS_PER_DAY)
	assert_true(SimFaith.income_per_day(w, 1) > 1.0, "faith income per day (%.1f)" % SimFaith.income_per_day(w, 1))
	assert_true(town.faith_per_day > 1.0, "town income for the HUD")
	assert_true(town.faith < 1.0, "buffer stays drained")


func test_prayer_income_excludes_rewards_and_injections() -> void:
	Sim.run(w, World.TICKS_PER_DAY)
	var inc := SimFaith.prayer_income_per_day(w, 1)
	assert_true(inc > 1.0, "people prayed (%.1f/day)" % inc)
	assert_eq(SimFaith.income_per_day(w, 1), inc, "old name, same value")
	# A goal reward fills the pool in full but is not income.
	var pool0 := SimFaith.pool(w, 1)
	var rewards0 := float((w.econ.get("faith_rewards", {}) as Dictionary).get(1, 0.0))   # goals reached today
	SimGoals.reward_gods(w, town, 500.0)
	assert_near(SimFaith.pool(w, 1), pool0 + 500.0, 0.001, "paid in full")
	assert_near(float(w.econ["faith_rewards"][1]), rewards0 + 500.0, 0.001, "booked as a reward")
	# Faith put straight into the prayer buffer (QA tools) reaches the pool, not the income.
	town.econ["prayed"] = 0.0
	town.faith = 2000.0
	SimFaith.fine(w)
	assert_true(SimFaith.pool(w, 1) > pool0 + 600.0, "the injection reached the pool")
	SimFaith.world_hourly(w)
	SimFaith.hourly(w, town, 12)
	assert_true(SimFaith.prayer_income_per_day(w, 1) < inc + 50.0,
		"income stays prayer-only (%.1f -> %.1f)" % [inc, SimFaith.prayer_income_per_day(w, 1)])
	assert_true(town.faith_per_day < inc + 50.0, "the town's income too")


func test_hasten() -> void:
	var spot := SimSetup.find_spot(w, town, "cottage", town.center, 20)
	var res := _cmd({"type": "place_blueprint", "building": "cottage", "tile": spot["tile"], "rotation": spot["rotation"], "town": town.id})
	var s: Structure = w.structures[int(res["id"])]
	w.faith_pools[1] = 5.0
	assert_eq(str(SimCommands.validate(w, 1, {"type": "power_hasten", "structure": s.id})["code"]), "not_enough_faith", "12 needed")
	w.faith_pools[1] = 100.0
	var wood := SimTowns.stock(town, "wood")
	var r := _cmd({"type": "power_hasten", "structure": s.id})
	assert_true(bool(r["ok"]), "hastened: %s" % r)
	assert_eq(int(r["cost"]), 12, "1 faith per work-hour")
	assert_near(SimFaith.pool(w, 1), 88.0, 0.001, "paid")
	assert_eq(s.state, Structure.State.DONE, "finished at once")
	assert_eq(SimTowns.stock(town, "wood"), wood - int(SimDifficulty.scaled_cost(w, "cottage").get("wood", 0)), "materials came from the stock")
	assert_eq(str(SimCommands.validate(w, 1, {"type": "power_hasten", "structure": s.id})["code"]), "not_site", "already done")
	var s2 := SimConstruction.create(w, town, "storehouse", Vector2i(4, 4), 0, 1)
	town.stock["stone"] = 0
	assert_eq(str(SimCommands.validate(w, 1, {"type": "power_hasten", "structure": s2.id})["code"]), "no_materials", "needs materials")


func test_bless_rain_heal_provide_inspire() -> void:
	w.faith_pools[1] = 500.0
	var field := SimSetup.place_done(w, town, "farm_field", town.center + Vector2i(6, 6), 14)
	assert_eq(str(SimCommands.validate(w, 1, {"type": "power_bless_field", "structure": w.structures.keys()[0]})["code"]), "not_field", "only fields")
	var r := _cmd({"type": "power_bless_field", "structure": field.id})
	assert_true(bool(r["ok"]) and int(r["cost"]) == 15, "blessed for 15")
	assert_eq(field.blessed_until, w.tick + 2 * World.TICKS_PER_DAY, "for two days")
	assert_near(SimEconomy.site_bonus(w, town, field, "food"), 0.5, 0.001, "+50 % yield")
	var tile := field.tile + Vector2i(1, 1)
	var f0 := int(w.fertility[w.index(tile.x, tile.y)])
	var rev := w.terrain_revision
	var f_before := SimPeople.field_fertility(w, field)
	r = _cmd({"type": "power_rain", "tile": tile})
	assert_true(bool(r["ok"]) and int(r["cost"]) == 20, "rain for 20")
	assert_eq(int(w.fertility[w.index(tile.x, tile.y)]), mini(255, f0 + 40), "fertility up")
	assert_true(w.terrain_revision > rev, "terrain revision bumped")
	assert_true(SimPeople.field_fertility(w, field) >= f_before, "field fertility refreshed")
	var p := _adult()
	p.needs["health"] = 30.0
	var d0 := SimFaith.devotion(p, 1)
	r = _cmd({"type": "power_heal", "person": p.id})
	assert_true(bool(r["ok"]) and int(r["cost"]) == 10, "heal for 10")
	assert_eq(float(p.needs["health"]), 100.0, "healed")
	assert_true(SimFaith.devotion(p, 1) >= d0 + 15.0, "grateful")
	assert_eq(str(SimCommands.validate(w, 1, {"type": "power_heal", "person": 999999})["code"]), "no_person", "unknown person")
	var hh: Household = w.households[p.household_id]
	town.stock["food"] = 0
	r = _cmd({"type": "power_provide", "household": hh.id, "amount": 5})
	assert_true(bool(r["ok"]) and int(r["cost"]) == 10, "provide 5 food for 10")
	var got := int(hh.pantry.get("food", 0)) if hh.home_id != 0 else SimTowns.stock(town, "food")
	assert_eq(got, 5, "food appeared")
	for bad in [0, 51]:
		assert_eq(str(SimCommands.validate(w, 1, {"type": "power_provide", "household": hh.id, "amount": bad})["code"]), "bad_amount", "amount %d" % bad)
	p.happiness = 40.0
	r = _cmd({"type": "power_inspire", "person": p.id})
	assert_true(bool(r["ok"]) and int(r["cost"]) == 15, "inspire for 15")
	var inspired := false
	for e in p.mood_effects:
		if str(e["label"]) == "Inspired by the god" and float(e["value"]) == 25.0 and int(e["until"]) == w.tick + 24 * 60:
			inspired = true
	assert_true(inspired, "mood +25 for a day (%s)" % [p.mood_effects])
	assert_near(SimFaith.pool(w, 1), 500.0 - 15 - 20 - 10 - 10 - 15, 0.001, "every cost paid")


func test_nudge_mediate_command_smite_and_moves() -> void:
	w.faith_pools[1] = 500.0
	var a := _adult()
	var b := _adult([a.id])
	assert_eq(str(SimCommands.validate(w, 1, {"type": "power_nudge_hearts", "person": a.id, "other": a.id})["code"]), "same_person", "two people")
	var accepted := 0
	for k in 6:
		var r := _cmd({"type": "power_nudge_hearts", "person": a.id, "other": b.id})
		assert_true(bool(r["ok"]) and int(r["cost"]) == 20, "nudge costs 20 either way")
		if bool(r["accepted"]):
			accepted += 1
	assert_true(accepted > 0 and accepted < 6, "a suggestion, sometimes refused (%d of 6)" % accepted)
	assert_near(SimEcon.affection(w, a, b), 15.0 * accepted, 0.001, "affection grew per accepted nudge")
	# Mediation needs a feud and trust.
	var hhs := SimEconomy.households_of(w, town.id)
	assert_eq(str(SimCommands.validate(w, 1, {"type": "power_mediate", "person": a.id, "other": b.id})["code"]), "no_feud", "no feud")
	var fid := SimEcon.start_feud(w, hhs[0].id, hhs[1].id, "test", 50.0)
	var x: Person = SimTowns.members(w, hhs[0])[0]
	var y: Person = SimTowns.members(w, hhs[1])[0]
	for pid in SimTowns.residents(w, town.id):
		(w.people[pid] as Person).devotion[1] = 10.0
	var pool := SimFaith.pool(w, 1)
	assert_eq(str(_cmd({"type": "power_mediate", "feud": fid})["code"]), "low_trust", "they don't listen")
	assert_eq(SimFaith.pool(w, 1), pool, "no cost when refused")
	for pid in SimTowns.residents(w, town.id):
		(w.people[pid] as Person).devotion[1] = 80.0
	var r2 := _cmd({"type": "power_mediate", "person": x.id, "other": y.id})
	assert_true(bool(r2["ok"]) and int(r2["cost"]) == 25, "mediated for 25: %s" % r2)
	assert_true(SimEcon.find_feud(w, hhs[0].id, hhs[1].id).is_empty(), "feud over")
	assert_eq(int(town.stats.get("feuds_resolved", 0)), 1, "counted for goals")
	# Command a worker into a full workplace.
	var field := SimSetup.place_done(w, town, "farm_field", town.center + Vector2i(6, 6), 14)
	var workers: Array[Person] = []
	for pid in SimTowns.residents(w, town.id):
		var q: Person = w.people[pid]
		if SimTowns.can_work(q) and q.stage == Person.Stage.ADULT and workers.size() < 2:
			SimTowns.take_job(w, q, field.id)
			workers.append(q)
	var c := _adult(workers.map(func(q: Person) -> int: return q.id))
	assert_true(c != null, "a third adult")
	assert_eq(str(SimCommands.validate(w, 1, {"type": "assign_job", "person": c.id, "workplace": field.id})["code"]), "no_free_slot", "slot taken")
	var rc := _cmd({"type": "power_command", "person": c.id, "workplace": field.id})
	assert_true(bool(rc["ok"]) and int(rc["cost"]) == 10, "commanded: %s" % rc)
	assert_eq(c.workplace_id, field.id, "took the job")
	assert_eq(SimTowns.workers_of(w, field.id), 2, "someone was released")
	assert_true(float(c.fear.get(1, 0.0)) >= 10.0, "commands breed fear")
	# Smite.
	var v := _adult([c.id])
	var h0 := float(v.needs["health"])
	var rs := _cmd({"type": "power_smite", "person": v.id})
	assert_true(bool(rs["ok"]) and int(rs["cost"]) == 0, "smiting is free")
	assert_near(float(v.needs["health"]), maxf(1.0, h0 - 40.0), 0.001, "health -40")
	assert_true(float(v.god_resentment.get(1, 0.0)) >= 30.0, "resentment")
	var labels: Array = []
	for m in SimHooks.happiness_modifiers(w, v):
		labels.append(m["label"])
	assert_has(labels, "Resents the god", "resentment hurts happiness")
	# Lift a person (free, fearful) and a building (5).
	var walk := SimNav.for_town(w, town.id).nearest_walkable(w, town.center + Vector2i(3, 3), 4)
	v.carry_amount = 0
	var rm := _cmd({"type": "power_move_person", "person": v.id, "tile": walk})
	assert_true(bool(rm["ok"]) and int(rm["cost"]) == 0, "lifted: %s" % rm)
	assert_eq(v.pos, Vector2(walk), "set down")
	v.carry_amount = 3
	assert_eq(str(SimCommands.validate(w, 1, {"type": "power_move_person", "person": v.id, "tile": walk})["code"]), "busy", "not while carrying")
	v.carry_amount = 0
	var well := SimSetup.place_done(w, town, "well", town.center, 12)
	var dest := SimSetup.find_spot(w, town, "well", town.center + Vector2i(-6, -4), 10)
	var old_tile := well.tile
	var peak := SimCoverage.at(w, town.id, "water", old_tile)   # (grids cached before the move)
	var rw := _cmd({"type": "power_move_structure", "structure": well.id, "tile": dest["tile"]})
	assert_true(bool(rw["ok"]) and int(rw["cost"]) == 5, "moved: %s" % rw)
	assert_eq(well.tile, dest["tile"], "new place")
	assert_eq(w.structure_at(well.tile.x, well.tile.y), well, "occupancy follows")
	assert_true(SimCoverage.at(w, town.id, "water", well.tile) >= peak - 1, "coverage follows the lifted building")
	assert_true(SimCoverage.at(w, town.id, "water", old_tile) < peak, "and leaves the old place")
	assert_eq(str(SimCommands.validate(w, 1, {"type": "power_move_structure", "structure": field.id, "tile": dest["tile"]})["code"]),
		"cannot_move", "fields stay")
	assert_eq(str(SimCommands.validate(w, 1, {"type": "power_move_structure", "structure": well.id, "tile": Vector2i(-5, 0)})["code"]),
		"out_of_bounds", "placement rules apply")


func test_witnesses_react_by_distance() -> void:
	var near := _adult()
	var far := _adult([near.id])
	near.action = "idle"
	far.action = "idle"
	far.pos = near.pos + Vector2(40, 0)
	var dn := SimFaith.devotion(near, 1)
	var df := SimFaith.devotion(far, 1)
	var n := SimFaith.witness(w, Vector2i(roundi(near.pos.x), roundi(near.pos.y)), 1, "benevolent", 1.0, "Saw a miracle")
	assert_true(n >= 1, "someone saw it")
	assert_near(SimFaith.devotion(near, 1), minf(100.0, dn + 6.0), 0.001, "awe")
	assert_eq(SimFaith.devotion(far, 1), df, "too far away")
	assert_true(town.stats.has("miracle_tick"), "attractiveness remembers miracles")
	SimFaith.witness(w, Vector2i(roundi(near.pos.x), roundi(near.pos.y)), 1, "fearful", 1.0)
	assert_true(float(near.fear.get(1, 0.0)) >= 12.0, "fear")
	assert_true(float(near.god_resentment.get(1, 0.0)) >= 8.0, "resentment")


func test_petition_lifecycle() -> void:
	w.faith_pools[1] = 100.0
	var p := _adult()
	p.needs["health"] = 40.0
	var kinds: Array = []
	for c in SimFaith.candidates(w, town):
		kinds.append(c[0])
	assert_has(kinds, "heal", "a sick person prays")
	assert_has(kinds, "home", "the homeless pray for a roof")
	var open0 := SimFaith.open_petitions(town).size()   # 07:00 of day 1 may bring one already
	var pe := SimFaith.add_petition(w, town, "heal", p.id, p.household_id, "Please heal me", {"target": p.id})
	assert_eq(int(pe["cost"]), 10, "priced like the power")
	assert_eq(SimFaith.open_petitions(town).size(), open0 + 1, "open")
	var d0 := SimFaith.devotion(p, 1)
	var r := _cmd({"type": "answer_petition", "petition": int(pe["id"])})
	assert_true(bool(r["ok"]) and int(r["cost"]) == 10, "answered: %s" % r)
	assert_eq(float(p.needs["health"]), 100.0, "healed")
	assert_eq(str(pe["state"]), "answered", "closed")
	assert_true(SimFaith.devotion(p, 1) >= d0 + 15.0, "devotion bonus")
	assert_eq(int(town.stats["petitions_answered"]), 1, "counted")
	assert_eq(str(SimCommands.validate(w, 1, {"type": "answer_petition", "petition": int(pe["id"])})["code"]), "petition_closed", "only once")
	# A deed petition is fulfilled by building, not by miracles.
	var hh: Household = w.households[p.household_id]
	var home_pe := SimFaith.add_petition(w, town, "home", p.id, hh.id, "We need a roof")
	assert_eq(str(SimCommands.validate(w, 1, {"type": "answer_petition", "petition": int(home_pe["id"])})["code"]), "needs_deed", "build it")
	var cottage := SimSetup.place_done(w, town, "cottage", town.center, 20)
	hh.home_id = cottage.id
	SimFaith.update_petitions(w, town)
	assert_eq(str(home_pe["state"]), "fulfilled", "fulfilled by the new home")
	# Ignored prayers expire and hurt.
	var q := _adult([p.id])
	var ig := SimFaith.add_petition(w, town, "inspire", q.id, q.household_id, "Give me strength", {"target": q.id})
	var dq := SimFaith.devotion(q, 1)
	w.tick = int(ig["expires"])
	SimFaith.update_petitions(w, town)
	assert_eq(str(ig["state"]), "expired", "expired")
	assert_true(SimFaith.devotion(q, 1) < dq, "devotion fell")
	var dec := SimFaith.add_petition(w, town, "inspire", q.id, q.household_id, "Give me strength", {"target": q.id})
	assert_true(bool(_cmd({"type": "answer_petition", "petition": int(dec["id"]), "decline": true})["ok"]), "declined")
	assert_eq(str(dec["state"]), "declined", "closed as declined")


func test_daily_petitions_appear_from_needs() -> void:
	var made := 0
	for day in 6:
		Sim.run(w, World.TICKS_PER_DAY)
		made = maxi(made, town.petitions.size())
	assert_true(made > 0, "petitions appear over a few days")
	for pe in town.petitions:
		assert_true(str(pe["text"]).length() > 5, "readable text")
		assert_true(SimPetitions.POWER.has(str(pe["kind"])), "known kind %s" % pe["kind"])
