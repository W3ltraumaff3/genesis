extends TestCase
## Life goals (faith_and_goals.md §8): the whitelist per situation, the
## utility pick when nobody chooses, choose_life_goal validation (player 0
## only, offered ids only), fulfilment and giving up, the light nudges,
## determinism and save/load.

const AREAS := ["sim", "econ"]

var w: World
var town: Town


func before_each() -> void:
	w = SimSetup.start_new_world(192, 41, "solo", [1], "wagon")
	town = w.towns[World.sorted_ids(w.towns)[0]]
	Sim.step(w)


func _hh(name: String) -> Household:
	return SimPeople.create_household(w, town, name)


func _person(hh: Household, sex: int, age: float) -> Person:
	return SimPeople.create(w, town, hh, sex, age, town.center)


func _ids(opts: Array) -> Array[String]:
	var out: Array[String] = []
	for o in opts:
		out.append(str(o["id"]))
	return out


func _last_event(kind: String) -> Dictionary:
	for i in range(w.events.size() - 1, -1, -1):
		if str(w.events[i]["kind"]) == kind:
			return w.events[i]
	return {}


func test_whitelist_follows_the_situation() -> void:
	var single := _person(_hh("Free"), Person.Sex.FEMALE, 25.0)
	var ids := _ids(SimLifeGoals.options(w, single))
	assert_has(ids, "marry", "a single may dream of marrying")
	assert_false(ids.has("child"), "no child without a partner")
	assert_has(ids, "own_home", "camping households want a home")
	assert_has(ids, "town_stage", "everyone may hope the town grows")
	var kid := _person(_hh("Young"), Person.Sex.MALE, 8.0)
	assert_true(SimLifeGoals.options(w, kid).is_empty(), "children hold no ambitions")
	var hh := _hh("Pair")
	var a := _person(hh, Person.Sex.FEMALE, 26.0)
	var b := _person(hh, Person.Sex.MALE, 28.0)
	a.partner_id = b.id
	b.partner_id = a.id
	ids = _ids(SimLifeGoals.options(w, a))
	assert_has(ids, "child", "a young couple may wish for a child")
	assert_false(ids.has("marry"), "married people don't court")
	var other := _hh("Rival")
	_person(other, Person.Sex.MALE, 40.0)
	SimSocial.start_feud(w, hh.id, other.id, "insult")
	ids = _ids(SimLifeGoals.options(w, a))
	assert_has(ids, "make_peace", "feuding families may want peace")
	for o in SimLifeGoals.options(w, a):
		assert_true(SimLifeGoals.IDS.has(str(o["id"])), "only known ids")


func test_offer_runs_out_into_the_utility_pick() -> void:
	var p := _person(_hh("Free"), Person.Sex.FEMALE, 25.0)
	var off := SimLifeGoals.offer(w, p)
	assert_false(off.is_empty(), "an offer")
	var expect := SimLifeGoals.utility_pick(p)
	w.tick = int(off["until"])
	SimLifeGoals.hourly(w, town, 10)
	assert_eq(SimLifeGoals.goal_id(p), expect, "the best utility")
	assert_eq(str(p.life_goal["by"]), "sim", "picked by the SIM")
	assert_true(p.goal_offer.is_empty(), "offer closed")
	assert_true(p.memories[-1].begins_with("Day") and p.memories[-1].contains("I dream of"), "a memory: %s" % p.memories[-1])


func test_choose_life_goal_command_is_validated() -> void:
	var p := _person(_hh("Free"), Person.Sex.FEMALE, 25.0)
	var cmd := {"type": "choose_life_goal", "person": p.id, "goal": "marry"}
	assert_eq(str(SimCommands.validate(w, 0, cmd)["code"]), "no_offer", "needs an offer")
	SimLifeGoals.offer(w, p)
	assert_eq(str(SimCommands.validate(w, 1, cmd)["code"]), "system_only", "players can't choose for villagers")
	assert_eq(str(SimCommands.validate(w, 0, {"type": "choose_life_goal", "person": p.id, "goal": "child"})["code"]), "not_offered",
		"only offered ids")
	assert_eq(str(SimCommands.validate(w, 0, {"type": "choose_life_goal", "person": p.id, "goal": "rule_the_world"})["code"]),
		"not_offered", "no invented ids")
	var r := SimCommands.execute(w, 0, cmd)
	assert_true(bool(r["ok"]), "the host's AI may choose: %s" % r)
	assert_eq(SimLifeGoals.goal_id(p), "marry", "taken")
	assert_eq(str(p.life_goal["by"]), "ai", "by the AI")
	assert_eq(str(w.command_log[-1]["cmd"]["type"]), "choose_life_goal", "in the replay log")


func test_marry_fulfilled_with_event_memory_mood() -> void:
	var p := _person(_hh("Free"), Person.Sex.FEMALE, 25.0)
	var q := _person(_hh("Other"), Person.Sex.MALE, 26.0)
	SimLifeGoals.offer(w, p)
	SimLifeGoals.choose(w, p, "marry", "sim")
	SimLifeGoals.hourly(w, town, 10)
	assert_eq(SimLifeGoals.goal_id(p), "marry", "still dreaming")
	p.partner_id = q.id
	q.partner_id = p.id
	var hour := 10
	while not SimLifeGoals.resolves_at(p, hour):
		SimLifeGoals.hourly(w, town, hour)
		assert_eq(SimLifeGoals.goal_id(p), "marry", "announced in its own hour slot")
		hour += 1
	SimLifeGoals.hourly(w, town, hour)
	assert_eq(SimLifeGoals.goal_id(p), "", "goal closed")
	assert_eq(str(p.goal_history[-1]["state"]), "fulfilled", "history")
	var e := _last_event("goal_fulfilled")
	assert_eq(e["people"], [p.id], "event")
	assert_true(str(e["text"]).contains("married %s" % q.first_name), "text: %s" % e["text"])
	assert_true(p.memories[-1].contains("My dream came true"), "memory")
	var moods: Array[String] = []
	for m in p.mood_effects:
		moods.append(str(m["label"]))
	assert_has(moods, "A dream come true", "mood")
	assert_true(SimLifeGoals.last_outcome(w, p).contains("came true"), "register outcome")


func test_a_couple_shares_one_dream_event() -> void:
	var p := _person(_hh("Free"), Person.Sex.FEMALE, 25.0)
	var q := _person(_hh("Other"), Person.Sex.MALE, 26.0)
	for x in [p, q]:
		SimLifeGoals.offer(w, x)
		SimLifeGoals.choose(w, x, "marry", "sim")
	p.partner_id = q.id
	q.partner_id = p.id
	var before := w.events.size()
	for hour in range(10, 10 + SimLifeGoals.RESOLVE_EVERY):
		SimLifeGoals.hourly(w, town, hour)
	assert_eq(SimLifeGoals.goal_id(p), "", "her dream closed")
	assert_eq(SimLifeGoals.goal_id(q), "", "his dream closed")
	var n := 0
	for e in w.events.slice(before):
		if str(e["kind"]) == "goal_fulfilled":
			n += 1
			assert_eq((e["people"] as Array).size(), 2, "both named")
	assert_eq(n, 1, "one event for the couple")
	assert_true(q.memories[-1].contains("My dream came true"), "he remembers too")


func test_goal_given_up_after_its_time() -> void:
	var p := _person(_hh("Free"), Person.Sex.FEMALE, 25.0)
	SimLifeGoals.offer(w, p)
	SimLifeGoals.choose(w, p, "town_stage", "sim")
	w.tick = int(p.life_goal["until"])
	SimLifeGoals.hourly(w, town, 10)
	assert_eq(SimLifeGoals.goal_id(p), "", "gave up")
	assert_eq(str(p.goal_history[-1]["state"]), "given_up", "history")
	assert_false(_last_event("goal_given_up").is_empty(), "event")
	assert_true(p.memories[-1].contains("I gave up on"), "memory")


func test_child_goal_given_up_when_partner_dies() -> void:
	var hh := _hh("Pair")
	var a := _person(hh, Person.Sex.FEMALE, 26.0)
	var b := _person(hh, Person.Sex.MALE, 28.0)
	a.partner_id = b.id
	b.partner_id = a.id
	SimLifeGoals.offer(w, a)
	assert_true(SimLifeGoals.choose(w, a, "child", "sim"), "took child")
	SimLife.die(w, b, "illness")
	SimLifeGoals.hourly(w, town, 10)
	assert_eq(str(a.goal_history[-1]["state"]), "given_up", "impossible now")


func test_open_shop_waits_for_a_running_market() -> void:
	var p := _person(_hh("Idle"), Person.Sex.MALE, 30.0)
	town.tier = SimProgress.stage_index("market_town")
	var m := SimSetup.place_done(w, town, "market", town.center, 30)
	assert_true(m != null, "market built")
	w.cache.clear()
	assert_false(_ids(SimLifeGoals.options(w, p)).has("open_shop"), "no stall dream before a merchant opens the market")
	var trader := _person(_hh("Trader"), Person.Sex.FEMALE, 35.0)
	SimTowns.take_job(w, trader, m.id)
	w.cache.clear()
	assert_true(SimEconomy.market_on(w, town), "the market runs")
	assert_has(_ids(SimLifeGoals.options(w, p)), "open_shop", "now a stall is something to dream of")


func test_town_stage_follows_the_stage_requirements() -> void:
	var p := _person(_hh("Old"), Person.Sex.FEMALE, 66.0)
	assert_true(int(SimGoals.tier_progress(w, town)["next"]) >= 0, "a next stage is open")
	SimLifeGoals.offer(w, p)
	assert_true(SimLifeGoals.choose(w, p, "town_stage", "sim"), "took town_stage")
	var next := SimProgress.stage_name(town.tier + 1).to_lower()
	assert_true(SimLifeGoals.dream(w, p).contains(next), "names the next stage: %s" % SimLifeGoals.dream(w, p))
	var missing := ""
	for r: Dictionary in SimGoals.tier_progress(w, town)["requirements"]:
		if not bool(r["ok"]) and missing == "":
			missing = str(r["text"]).to_lower()
	if missing != "":
		assert_true(SimLifeGoals.hint(w, p).contains(missing), "the hint names what is missing: %s" % SimLifeGoals.hint(w, p))


func test_trade_goal_takes_a_free_job() -> void:
	var wc := SimSetup.place_done(w, town, "woodcutter", town.center, 20)
	assert_true(wc != null, "workplace")
	var p := _person(_hh("Idle"), Person.Sex.MALE, 30.0)
	SimLifeGoals.offer(w, p)
	assert_true(SimLifeGoals.choose(w, p, "trade", "sim"), "took trade")
	assert_eq(int(p.life_goal["target"]), wc.id, "target the woodcutter")
	var day := w.day()
	for d in 20:
		w.tick = (day + d) * World.TICKS_PER_DAY + 8 * World.TICKS_PER_HOUR
		SimLifeGoals.hourly(w, town, 8)
		if p.workplace_id == wc.id:
			break
	assert_eq(p.workplace_id, wc.id, "they took the job within days")
	for hour in range(9, 9 + SimLifeGoals.RESOLVE_EVERY):
		SimLifeGoals.hourly(w, town, hour)
	assert_eq(str(p.goal_history[-1]["id"]), "trade", "trade goal fulfilled")


func test_make_peace_cools_and_resolves() -> void:
	var ha := _hh("Ash")
	var hb := _hh("Birch")
	var a := _person(ha, Person.Sex.MALE, 40.0)
	_person(hb, Person.Sex.FEMALE, 40.0)
	SimSocial.start_feud(w, ha.id, hb.id, "insult")
	var f := SimSocial.feud_between(w, ha.id, hb.id)
	SimLifeGoals.offer(w, a)
	assert_true(SimLifeGoals.choose(w, a, "make_peace", "sim"), "took peace")
	assert_true(SimLifeGoals.short_text(w, a.life_goal).contains("Birch"), "text names them")
	var heat := float(f["heat"])
	SimLifeGoals.hourly(w, town, 8)
	assert_true(float(f["heat"]) < heat, "the feud cools faster")
	SimEcon.end_feud(w, int(f["id"]), "test")
	for hour in range(9, 9 + SimLifeGoals.RESOLVE_EVERY):
		SimLifeGoals.hourly(w, town, hour)
	assert_eq(str(a.goal_history[-1]["state"]), "fulfilled", "peace")


func test_nudges_for_courting_and_births() -> void:
	var p := _person(_hh("Free"), Person.Sex.FEMALE, 25.0)
	assert_eq(SimLifeGoals.court_bonus(p), 0.0, "no bonus without the goal")
	p.life_goal = {"id": "marry"}
	assert_true(SimLifeGoals.court_bonus(p) > 0.0, "courting bonus")
	var q := _person(_hh("Other"), Person.Sex.MALE, 26.0)
	assert_eq(SimLifeGoals.birth_factor(p, q), 1.0, "only for child")
	p.life_goal = {"id": "child"}
	assert_true(SimLifeGoals.birth_factor(p, q) > 1.0, "birth factor")


func test_daily_offers_are_capped_and_deterministic() -> void:
	var runs: Array = []
	for k in 2:
		var w2 := SimSetup.start_new_world(192, 55, "solo", [1], "wagon")
		Sim.run(w2, 3 * World.TICKS_PER_DAY)
		var out: Array = []
		for pid in w2.person_ids():
			var p: Person = w2.people[pid]
			out.append([pid, SimLifeGoals.goal_id(p), p.goal_offer.size(), p.goal_history.size()])
		runs.append(out)
		var n := 0
		for row in out:
			if str(row[1]) != "":
				n += 1
		assert_true(n > 0, "people hold goals after 3 days")
		assert_true(n <= 3 * SimLifeGoals.gv("offers_per_day", 3.0) * w2.towns.size(), "offers per day capped (%d)" % n)
	assert_eq(runs[0], runs[1], "same seed, same goals")


func test_goals_survive_save_and_load() -> void:
	var p := _person(_hh("Free"), Person.Sex.FEMALE, 25.0)
	SimLifeGoals.offer(w, p)
	SimLifeGoals.choose(w, p, "marry", "ai")
	var q := _person(_hh("Free2"), Person.Sex.FEMALE, 30.0)
	SimLifeGoals.offer(w, q)
	var w2 := SimCodec.from_dict(SimCodec.to_dict(w))
	var p2: Person = w2.people[p.id]
	assert_eq(SimLifeGoals.goal_id(p2), "marry", "goal kept")
	assert_eq(str(p2.life_goal["by"]), "ai", "by kept")
	assert_eq((w2.people[q.id] as Person).goal_offer.get("options", []).size(), q.goal_offer["options"].size(), "offer kept")
	assert_eq(SimCodec.state_hash(w2), SimCodec.state_hash(w), "same state hash")
