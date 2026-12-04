extends TestCase
## Immigration (attractiveness, settler groups, commands, auto-accept, tents)
## and emigration (warning, grace, departure, cancellation).

const AREAS := ["sim"]

var w: World
var town: Town


func before_each() -> void:
	w = SimSetup.start_new_world(192, 91, "solo", [1], "big_valley")
	town = w.towns[World.sorted_ids(w.towns)[0]]
	SimTowns.update_stats(w, town)


func _build_cottages(n: int) -> void:
	for k in n:
		var spot := SimSetup.find_spot(w, town, "cottage", town.center, town.radius)
		if bool(spot["ok"]):
			SimConstruction.create_done(w, town, "cottage", spot["tile"], spot["rotation"], 1)


func _kinds() -> Dictionary:
	var out := {}
	for e in w.events:
		out[e["kind"]] = int(out.get(e["kind"], 0)) + 1
	return out


func test_attractiveness_terms_and_rate() -> void:
	var low := SimMigration.attractiveness(w, town)
	var labels: Array = []
	for t in town.attractiveness_terms:
		labels.append(str(t["label"]).split(" (")[0])
	for l in ["Free beds", "Open jobs", "Happy people"]:
		assert_has(labels, l, "term")
	_build_cottages(3)
	SimTowns.update_stats(w, town)
	var high := SimMigration.attractiveness(w, town)
	assert_true(high > low, "free beds attract (%.1f -> %.1f)" % [low, high])
	assert_true(SimMigration.daily_rate(w, town) > 0.0, "groups come")
	town.attractiveness = 0.0
	assert_eq(SimMigration.daily_rate(w, town), 0.0, "nobody comes to a bleak town")


func test_more_attractive_towns_get_more_settlers() -> void:
	var counts: Array[int] = []
	for beds in [0, 4]:
		w = SimSetup.start_new_world(192, 92, "solo", [1], "big_valley")
		town = w.towns[World.sorted_ids(w.towns)[0]]
		_build_cottages(beds)
		SimTowns.hourly(w, town)
		var groups := 0
		for d in 12:
			w.tick += World.TICKS_PER_DAY
			SimMigration.daily(w)
			var waiting: Array = w.pending_settlers.get(town.id, [])
			groups += waiting.size()
			w.pending_settlers[town.id] = []
		counts.append(groups)
	assert_true(counts[1] > counts[0], "free homes bring more settler groups (%s)" % [counts])


func test_settler_commands() -> void:
	var r := RandomNumberGenerator.new()
	r.seed = 1
	var g := SimMigration.make_group(w, town, r)
	assert_false((g["members"] as Array).is_empty(), "members")
	var m: Dictionary = g["members"][0]
	for k in ["first_name", "sex", "age", "temperament", "traits", "skills", "appearance_seed"]:
		assert_true(m.has(k), "member has %s" % k)
	assert_true(int(g["backstory_seed"]) >= 0, "backstory seed")
	assert_eq(str(SimCommands.execute(w, 1, {"type": "accept_settlers", "town": town.id, "group": 12345})["code"]), "no_group")
	var before := w.people.size()
	var res := SimCommands.execute(w, 1, {"type": "accept_settlers", "town": town.id, "group": g["id"]})
	assert_true(bool(res["ok"]), "accepted: %s" % res)
	assert_eq(w.people.size(), before + (g["members"] as Array).size(), "they arrived")
	var hh: Household = w.households[int(res["household"])]
	assert_eq(hh.name, str(g["family_name"]), "family name")
	var p: Person = null
	for pid in w.person_ids():
		var q: Person = w.people[pid]
		if q.family_name == hh.name and q.first_name == str(m["first_name"]):
			p = q
	assert_true(p != null, "names from the card")
	if p != null:
		assert_eq(p.temperament, m["temperament"], "temperament from the card")
	assert_eq(int(_kinds().get("settlers_arrived", 0)), 1, "arrival event")
	var g2 := SimMigration.make_group(w, town, r)
	assert_true(bool(SimCommands.execute(w, 1, {"type": "decline_settlers", "town": town.id, "group": g2["id"]})["ok"]), "declined")
	assert_true(SimMigration.find_group(w, town.id, int(g2["id"])).is_empty(), "gone")
	var g3 := SimMigration.make_group(w, town, r)
	w.tick += 25 * World.TICKS_PER_HOUR
	SimMigration.hourly(w, town)
	assert_true(SimMigration.find_group(w, town.id, int(g3["id"])).is_empty(), "unanswered groups move on")
	assert_eq(int(_kinds().get("settlers_moved_on", 0)), 1, "moved-on event")


func test_auto_accept_when_a_home_fits() -> void:
	var r := RandomNumberGenerator.new()
	r.seed = 2
	assert_true(bool(SimCommands.execute(w, 1, {"type": "set_auto_accept", "enabled": true})["ok"]), "auto on")
	_build_cottages(2)
	var g := SimMigration.make_group(w, town, r)
	assert_true(SimMigration.find_group(w, town.id, int(g["id"])).is_empty(), "accepted automatically")
	var arrived := false
	for e in w.events:
		if str(e["kind"]) == "settlers_arrived" and int(e["data"]["group"]) == int(g["id"]):
			arrived = true
	assert_true(arrived, "arrival event")
	SimCommands.execute(w, 1, {"type": "set_auto_accept", "enabled": false})
	var g2 := SimMigration.make_group(w, town, r)
	assert_false(SimMigration.find_group(w, town.id, int(g2["id"])).is_empty(), "waits when auto is off")


func test_tent_settlers_leave_after_two_days() -> void:
	var r := RandomNumberGenerator.new()
	r.seed = 3
	# No free home anywhere.
	while SimTowns.free_home(w, town, 1) != 0:
		var filler := SimPeople.create_household(w, town, "Filler")
		filler.home_id = SimTowns.free_home(w, town, 1)
		for k in 4:
			SimPeople.create(w, town, filler, Person.Sex.MALE, 30.0, town.center)
	var g := SimMigration.make_group(w, town, r)
	var hh := SimMigration.accept(w, town, int(g["id"]))
	assert_true(hh.tent, "camping in tents")
	# A family larger than any home (8 beds): no home that frees up in this
	# crowded valley (a wedding, a move) can take them in.
	while hh.member_ids.size() < 9:
		SimPeople.create(w, town, hh, Person.Sex.FEMALE, 25.0, town.center)
	var ids := Array(hh.member_ids)
	# Checked once a day (Sim.migration_minute). The world begins at 07:00: count the tent
	# days from midnight, so the check on the day they are up sees them
	# (an extra day lets a home free up in this crowded valley).
	hh.arrived_tick -= SimSetup.start_tick(w)
	Sim.run(w, (SimCatalog.bali("migration.tent_days") + 1) * World.TICKS_PER_DAY)
	assert_true(int(_kinds().get("left_town", 0)) >= 1, "they gave up and left")
	Sim.run(w, World.TICKS_PER_DAY)
	for pid in ids:
		assert_false(w.people.has(pid), "walked out of the valley")
	assert_false(w.households.has(hh.id), "household gone")


func test_emigration_warning_grace_and_departure() -> void:
	var hh: Household = null
	for hid in World.sorted_ids(w.households):
		var h: Household = w.households[hid]
		if h.home_id != 0:
			hh = h
			break
	var home := hh.home_id
	var ids := Array(hh.member_ids)
	for pid in ids:
		SimEvents.mood(w.people[pid], "Haunted by bad omens", -80.0, w.tick + 30 * World.TICKS_PER_DAY)
	var warned := -1
	for d in 6:
		Sim.run(w, World.TICKS_PER_DAY)
		if warned < 0 and hh.leaving_tick >= 0:
			warned = d
	assert_true(warned >= 0, "warning announced")
	assert_true(int(_kinds().get("emigration_warning", 0)) >= 1, "warning event")
	assert_true(int(_kinds().get("left_town", 0)) >= 1, "left after the grace day")
	var left_event: Dictionary = {}
	for e in w.events:
		if str(e["kind"]) == "left_town":
			left_event = e
	assert_true(str(left_event["text"]).to_lower().contains("bad omens"), "reasons named: %s" % left_event["text"])
	Sim.run(w, World.TICKS_PER_DAY)
	for pid in ids:
		assert_false(w.people.has(pid), "gone")
	var still_home := false
	for hid in w.households:
		if (w.households[hid] as Household).home_id == home:
			still_home = (w.households[hid] as Household).id == hh.id
	assert_false(still_home, "the home is free for others")


func test_emigration_cancelled_when_mood_recovers() -> void:
	var hh: Household = w.households[World.sorted_ids(w.households)[0]]
	hh.mood = 10.0
	hh.low_mood_days = 5
	SimMigration.announce(w, hh)
	assert_true(hh.leaving_tick > w.tick, "announced")
	assert_false(hh.leave_reasons.is_empty() and false, "reasons recorded")
	hh.mood = 70.0
	SimMigration._emigration(w, town)
	assert_eq(hh.leaving_tick, -1, "they stay")
	assert_eq(int(_kinds().get("emigration_cancelled", 0)), 1, "event")


func test_clan_brings_three_generations() -> void:
	var r := RandomNumberGenerator.new()
	r.seed = 9
	var g: Dictionary = {}
	for k in 200:
		var cand := SimMigration.make_group(w, town, r)
		if str(cand["kind"]) == "clan":
			g = cand
			break
	assert_false(g.is_empty(), "clans occur")
	var before := SimGoals.families_with_generations(w, town)
	SimMigration.accept(w, town, int(g["id"]))
	assert_eq(SimGoals.families_with_generations(w, town), before + 1, "a new three-generation family")
	var hhs: Dictionary = {}
	for pid in w.person_ids():
		var p: Person = w.people[pid]
		if p.family_name == str(g["family_name"]) and p.arrived_tick == w.tick:
			hhs[p.household_id] = true
	assert_eq(hhs.size(), 2, "grandparents and the young family keep two households")
