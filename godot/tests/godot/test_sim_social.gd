extends TestCase
## Relationships, feuds, crime, gossip, festivals and explained happiness.

const AREAS := ["sim"]

var w: World
var town: Town


func before_each() -> void:
	w = SimSetup.start_new_world(192, 101, "solo", [1], "big_valley")
	town = w.towns[World.sorted_ids(w.towns)[0]]


func _households() -> Array[Household]:
	var out: Array[Household] = []
	for hid in World.sorted_ids(w.households):
		out.append(w.households[hid])
	return out


func test_relationships_form_over_days() -> void:
	Sim.run(w, 4 * World.TICKS_PER_DAY)
	SimSocial.decay(w, w.person_ids())   # pruning runs once per person per day
	var positive := 0
	var non_family := 0
	for pid in w.person_ids():
		var p: Person = w.people[pid]
		for oid in p.relations:
			var r: Dictionary = p.relations[oid]
			for k in ["affection", "trust", "respect", "resentment", "courtship"]:
				assert_true(r.has(k), "relation has %s" % k)
			assert_true(float(r["affection"]) >= -100.0 and float(r["affection"]) <= 100.0, "affection bounded")
			if float(r["affection"]) > 5.0:
				positive += 1
				if (w.people[oid] as Person).household_id != p.household_id:
					non_family += 1
		assert_true(p.relations.size() <= SimCatalog.bali("social.max_relations"), "relations capped")
	assert_true(positive > 20, "people grew fond of each other (%d)" % positive)
	assert_true(non_family > 5, "beyond their own families (%d)" % non_family)


func test_feud_lifecycle() -> void:
	var hs := _households()
	var a := hs[0]
	var b := hs[1]
	SimSocial.start_feud(w, a.id, b.id, "insult")
	assert_eq(w.feuds.size(), 1, "feud started")
	assert_false(SimSocial.feud_between(w, a.id, b.id).is_empty(), "found both ways")
	assert_false(SimSocial.feud_between(w, b.id, a.id).is_empty(), "found both ways")
	SimSocial.start_feud(w, b.id, a.id, "theft")
	assert_eq(w.feuds.size(), 1, "same pair: heats up, no duplicate")
	SimSocial.daily(w)
	var m: Person = w.people[a.member_ids[0]]
	assert_true(str(m.mood_effects).contains("Feud with the %s family" % b.name), "members feel it")
	SimPeople.recompute_mood(w, m)
	assert_true(str(m.happiness_reasons).contains("Feud"), "explained in happiness")
	for d in 40:
		SimSocial.daily(w)
	assert_true(w.feuds.is_empty(), "feud cooled off")
	var kinds := {}
	for e in w.events:
		kinds[e["kind"]] = true
	assert_true(kinds.has("feud_started") and kinds.has("feud_ended"), "start and end events")


func test_starving_person_steals() -> void:
	town.stock["food"] = 0
	var hs := _households()
	var thief: Person = w.people[hs[0].member_ids[0]]
	hs[0].pantry["food"] = 0
	thief.needs["hunger"] = 3.0
	var victim := hs[1]
	victim.pantry["food"] = 10
	var r := RandomNumberGenerator.new()
	var stole := false
	for k in 30:
		SimSocial.hourly(w, town)
		if int(victim.pantry["food"]) < 10:
			stole = true
			break
	assert_true(stole, "theft happened")
	assert_true(float(thief.needs["hunger"]) > 3.0, "the thief ate")
	var crime: Dictionary = {}
	for e in w.events:
		if str(e["kind"]) == "crime":
			crime = e
	assert_false(crime.is_empty(), "crime event")
	assert_true((crime["people"] as Array).has(thief.id), "names the thief")
	var vm: Person = w.people[victim.member_ids[0]]
	assert_true(float(SimSocial.rel(vm, thief.id)["resentment"]) >= 25.0, "victims resent the thief")
	assert_true(int(town.stats.get("crimes", 0)) >= 1, "counted")


func test_gossip_moves_opinions() -> void:
	var ids := w.person_ids()
	var speaker: Person = w.people[ids[0]]
	var listener: Person = w.people[ids[1]]
	var subject: Person = w.people[ids[2]]
	SimSocial.rel(speaker, subject.id)["affection"] = -80.0
	SimSocial.rel(listener, subject.id)["affection"] = 20.0
	SimSocial._gossip(speaker, listener)
	assert_true(float(SimSocial.rel(listener, subject.id)["affection"]) < 20.0, "listener thinks less of them")


func test_festival_command() -> void:
	town.treasury = 0
	var cmd := {"type": "hold_festival", "town": town.id}
	assert_eq(str(SimCommands.execute(w, 1, cmd)["code"]), "not_enough_coins")
	town.treasury = 100
	town.stock["food"] = 1
	assert_eq(str(SimCommands.execute(w, 1, cmd)["code"]), "not_enough_food")
	town.stock["food"] = 500
	var hs := _households()
	SimSocial.start_feud(w, hs[0].id, hs[1].id, "insult")
	var heat := float(w.feuds[0]["heat"])
	var food := SimTowns.stock(town, "food")
	var cost := SimSocial.festival_cost(w, town)
	assert_true(bool(SimCommands.execute(w, 1, cmd)["ok"]), "festival")
	assert_eq(SimTowns.stock(town, "food"), food - int(cost["food"]), "food spent")
	assert_eq(town.treasury, 100 - int(cost["coins"]), "coins spent")
	assert_true(float(w.feuds[0]["heat"]) < heat, "feuds cool")
	assert_eq(str(SimCommands.execute(w, 1, cmd)["code"]), "festival_running")
	# People join in (daytime).
	w.tick = World.TICKS_PER_DAY + 10 * World.TICKS_PER_HOUR
	town.festival_until = w.tick + 6 * World.TICKS_PER_HOUR
	Sim.run(w, 120)
	var joined := 0
	for pid in w.person_ids():
		if (w.people[pid] as Person).action == "festival":
			joined += 1
	assert_true(joined > 10, "the town celebrates (%d)" % joined)
	town.festival_until = w.tick
	assert_eq(str(SimCommands.execute(w, 1, cmd)["code"]), "festival_too_soon")


func test_happiness_is_explained() -> void:
	Sim.run(w, 3 * World.TICKS_PER_HOUR)
	# big_valley houses everyone: put one family out to camp for the test.
	(w.households[World.sorted_ids(w.households)[0]] as Household).home_id = 0
	for pid in w.person_ids():
		SimPeople.recompute_mood(w, w.people[pid])
	var homeless_seen := false
	for pid in w.person_ids():
		var p: Person = w.people[pid]
		assert_false(p.happiness_reasons.is_empty(), "%s has reasons" % p.first_name)
		var prev := INF
		for e in p.happiness_reasons:
			assert_true(e.has("label") and e.has("value"), "label/value")
			assert_true(absf(float(e["value"])) <= prev, "largest first")
			prev = absf(float(e["value"]))
		var hh: Household = w.households[p.household_id]
		if hh.home_id == 0:
			homeless_seen = true
			assert_true(str(p.happiness_reasons).contains("No home") or str(p.happiness_reasons).contains("tent"), "homelessness explained")
	assert_true(homeless_seen, "big valley has campers")
	# ECON fills the hook (coverage, beauty, faith); entries are label/value pairs.
	for m in SimHooks.happiness_modifiers(w, w.people[w.person_ids()[0]]):
		assert_true(m.has("label") and m.has("value"), "hook entries are label/value")


func test_insults_can_start_feuds() -> void:
	var hs := _households()
	var a: Person = w.people[hs[0].member_ids[0]]
	var b: Person = w.people[hs[1].member_ids[0]]
	SimSocial.rel(a, b.id)["resentment"] = 95.0
	var r := RandomNumberGenerator.new()
	r.seed = 4
	for k in 60:
		SimSocial._maybe_insult(w, town, a, b, r)
	var kinds := {}
	for e in w.events:
		kinds[e["kind"]] = true
	assert_true(kinds.has("insult"), "insults happen")
	assert_true(kinds.has("feud_started"), "and start feuds")
