extends TestCase
## Prayers to answer (faith_and_goals.md §4): the kinds from people's lives
## (partner, feud, work, grief, child), urgency and the open cap, answering
## by a matching miracle, reactions, fulfilment by life and expiry.

const AREAS := ["sim", "econ"]

var w: World
var town: Town


func before_each() -> void:
	w = SimSetup.start_new_world(192, 31, "solo", [1], "wagon")
	town = w.towns[World.sorted_ids(w.towns)[0]]
	Sim.step(w)
	w.faith_pools[1] = 5000.0
	for pid in SimTowns.residents(w, town.id):
		(w.people[pid] as Person).devotion[1] = 80.0


func _hh(name: String) -> Household:
	return SimPeople.create_household(w, town, name)


func _person(hh: Household, sex: int, age: float) -> Person:
	var p := SimPeople.create(w, town, hh, sex, age, town.center)
	p.devotion[1] = 80.0
	return p


func _cands(kind: String) -> Array:
	var out: Array = []
	for c: Array in SimFaith.candidates(w, town):
		if str(c[0]) == kind:
			out.append(c)
	return out


func _cand_for(kind: String, pid: int) -> Array:
	for c: Array in _cands(kind):
		if int(c[1]) == pid:
			return c
	return []


func _add(c: Array) -> Dictionary:
	return SimFaith.add_petition(w, town, str(c[0]), int(c[1]), int(c[2]), str(c[3]), c[4])


## Work prayers come only after a whole day without a job (§4a).
func _idle_for_a_day(p: Person) -> void:
	var since: Dictionary = town.econ.get("jobless_since", {})
	since[str(p.id)] = w.tick - World.TICKS_PER_DAY
	town.econ["jobless_since"] = since


func _cast(cmd: Dictionary) -> Dictionary:
	return SimCommands.execute(w, 1, cmd)


func _last_event(kind: String) -> Dictionary:
	for i in range(w.events.size() - 1, -1, -1):
		if str(w.events[i]["kind"]) == kind:
			return w.events[i]
	return {}


func _has_mood(p: Person, label: String) -> bool:
	for e in p.mood_effects:
		if str(e["label"]) == label:
			return true
	return false


func _singles() -> Array[Person]:
	var a := _person(_hh("Lonely"), Person.Sex.FEMALE, 27.0)
	var b := _person(_hh("Hopeful"), Person.Sex.MALE, 28.0)
	a.needs["social"] = 30.0
	SimSocial.rel(a, b.id)["affection"] = 40.0
	SimSocial.rel(b, a.id)["affection"] = 40.0
	return [a, b]


func test_partner_prayer_names_a_match_and_nudge_answers_it() -> void:
	var pair := _singles()
	var a: Person = pair[0]
	var b: Person = pair[1]
	var c := _cand_for("partner", a.id)
	assert_false(c.is_empty(), "a lonely single prays for a partner")
	assert_eq(int(c[4]["other"]), b.id, "the best mutual match is suggested")
	var pe := _add(c)
	assert_eq(str(pe["power"]), "power_nudge_hearts", "answered by nudge hearts")
	assert_eq(int(pe["urgency"]), SimPetitions.urgency("partner"), "urgency stored")
	var dev := SimFaith.devotion(a, 1)
	var r := _cast({"type": "power_nudge_hearts", "person": a.id, "other": b.id, "petition": pe["id"]})
	assert_true(bool(r["ok"]), "nudge works: %s" % r)
	assert_eq(r["answered"], [int(pe["id"])], "the prayer is answered")
	assert_eq(str(pe["state"]), "answered", "closed as answered")
	assert_true(SimFaith.devotion(a, 1) > dev, "devotion grows")
	assert_true(a.memories[-1].contains("a partner"), "memory names the prayer: %s" % a.memories[-1])
	assert_true(_has_mood(a, "Prayer answered"), "mood lifted")
	var e := _last_event("petition_answered")
	assert_eq(int(e["data"]["petition"]), int(pe["id"]), "event names the prayer")
	assert_true(str(e["text"]).contains("thanks the god"), "thanks: %s" % e["text"])
	assert_true(str(e["data"]["thanks"]).length() > 5, "a thanks line")


func test_courting_singles_do_not_pray_for_a_partner() -> void:
	var pair := _singles()
	var a: Person = pair[0]
	SimSocial.rel(a, (pair[1] as Person).id)["courtship"] = 3
	assert_true(_cand_for("partner", a.id).is_empty(), "already courting")


func test_partner_prayer_fulfilled_by_marriage() -> void:
	var pair := _singles()
	var a: Person = pair[0]
	var pe := _add(_cand_for("partner", a.id))
	a.partner_id = (pair[1] as Person).id
	SimFaith.update_petitions(w, town)
	assert_eq(str(pe["state"]), "fulfilled", "life answered it")
	assert_eq(int(_last_event("petition_answered")["data"]["petition"]), int(pe["id"]), "with thanks")


func test_feud_prayer_and_mediate() -> void:
	var ha := _hh("Ash")
	var hb := _hh("Birch")
	var a := _person(ha, Person.Sex.MALE, 40.0)
	var b := _person(hb, Person.Sex.FEMALE, 38.0)
	SimSocial.start_feud(w, ha.id, hb.id, "insult")
	var c := _cand_for("feud", a.id)
	assert_false(c.is_empty(), "the eldest adult of a feuding family prays")
	assert_true(str(c[3]).contains("Birch"), "names the other family: %s" % c[3])
	assert_false(_cand_for("feud", b.id).is_empty(), "the other side may pray too")
	var pe := _add(c)
	var f := SimSocial.feud_between(w, ha.id, hb.id)
	var r := _cast({"type": "power_mediate", "feud": int(f["id"])})
	assert_true(bool(r["ok"]), "mediate works: %s" % r)
	assert_eq(str(pe["state"]), "answered", "peace answers the prayer")


func test_cool_feud_does_not_pray() -> void:
	var ha := _hh("Ash")
	var hb := _hh("Birch")
	var a := _person(ha, Person.Sex.MALE, 40.0)
	_person(hb, Person.Sex.FEMALE, 38.0)
	SimSocial.start_feud(w, ha.id, hb.id, "insult")
	SimSocial.feud_between(w, ha.id, hb.id)["heat"] = 10.0
	assert_true(_cand_for("feud", a.id).is_empty(), "below feud_heat")


func test_work_prayer_and_command() -> void:
	var wc := SimSetup.place_done(w, town, "woodcutter", town.center, 20)
	assert_true(wc != null, "a workplace")
	var p := _person(_hh("Idle"), Person.Sex.MALE, 30.0)
	_idle_for_a_day(p)
	var c := _cand_for("work", p.id)
	assert_false(c.is_empty(), "an unemployed adult prays for work")
	assert_true(int(c[4]["workplace"]) != 0, "a workplace is suggested")
	var pe := _add(c)
	var r := _cast({"type": "power_command", "person": p.id, "workplace": int(c[4]["workplace"])})
	assert_true(bool(r["ok"]), "command works: %s" % r)
	assert_eq(str(pe["state"]), "answered", "the job answers the prayer")


func test_work_prayer_fulfilled_by_a_job() -> void:
	var wc := SimSetup.place_done(w, town, "woodcutter", town.center, 20)
	var p := _person(_hh("Idle"), Person.Sex.MALE, 30.0)
	_idle_for_a_day(p)
	var pe := _add(_cand_for("work", p.id))
	SimTowns.take_job(w, p, wc.id)
	SimFaith.update_petitions(w, town)
	assert_eq(str(pe["state"]), "fulfilled", "a job from the town counts")


func test_grief_prayer_after_a_death() -> void:
	var hh := _hh("Rowan")
	var a := _person(hh, Person.Sex.FEMALE, 50.0)
	var b := _person(hh, Person.Sex.MALE, 52.0)
	a.partner_id = b.id
	b.partner_id = a.id
	SimLife.die(w, b, "illness")
	var c := _cand_for("grief", a.id)
	assert_false(c.is_empty(), "the widow prays for comfort")
	assert_true(str(c[3]).contains(b.first_name), "names the one lost: %s" % c[3])
	var pe := _add(c)
	var r := _cast({"type": "power_inspire", "person": a.id})
	assert_true(bool(r["ok"]), "inspire works")
	assert_eq(str(pe["state"]), "answered", "comfort answers grief")
	# Days later the grief prayer no longer comes up.
	w.tick += 4 * World.TICKS_PER_DAY
	assert_true(_cand_for("grief", a.id).is_empty(), "grief fades from the prayers")


func test_child_prayer_and_hope() -> void:
	var hh := _hh("Willow")
	var a := _person(hh, Person.Sex.FEMALE, 25.0)
	var b := _person(hh, Person.Sex.MALE, 27.0)
	a.partner_id = b.id
	b.partner_id = a.id
	var home := SimSetup.place_done(w, town, "cottage", town.center, 20)
	assert_true(home != null, "a cottage")
	hh.home_id = home.id
	w.mark_people_changed()
	var c := _cand_for("child", a.id)
	assert_false(c.is_empty(), "a couple with room wishes for a child")
	var pe := _add(c)
	_cast({"type": "power_inspire", "person": b.id})
	assert_eq(str(pe["state"]), "answered", "inspiring either partner answers")
	assert_true(_has_mood(a, "Hoping for a child") and _has_mood(b, "Hoping for a child"), "both hope")


func test_heal_on_someone_else_does_not_answer() -> void:
	var pair := _singles()
	var pe := _add(_cand_for("partner", (pair[0] as Person).id))
	_cast({"type": "power_inspire", "person": (pair[0] as Person).id})
	assert_eq(str(pe["state"]), "open", "the wrong miracle leaves it open")


func test_most_urgent_candidate_wins() -> void:
	var r := RandomNumberGenerator.new()
	var list := [["partner", 1, 1, "x", {}], ["heal", 2, 2, "y", {}], ["child", 3, 3, "z", {}]]
	for i in 10:
		r.seed = i
		assert_eq(str(SimPetitions.pick(list, r)[0]), "heal", "heal is most urgent")


func test_open_prayers_stay_capped() -> void:
	_singles()
	var cap := SimEconData.i("powers.faith.max_petitions", 3)
	for i in 40:
		SimFaith.new_petition(w, town)
	assert_true(SimFaith.open_petitions(town).size() <= cap, "at most %d open" % cap)
	var seen := {}
	for pe in SimFaith.open_petitions(town):
		var key := "%s:%d:%d" % [pe["kind"], pe["person"] if SimPetitions.PERSONAL.has(str(pe["kind"])) else 0, pe["household"]]
		assert_false(seen.has(key), "no duplicate prayer %s" % key)
		seen[key] = true


func test_prayers_use_the_town_petition_hour() -> void:
	var h := SimFaith.petition_hour(w, town)
	assert_true(h >= 7 and h <= 17, "a daytime hour (%d)" % h)


func test_expired_prayer_disappoints() -> void:
	var pair := _singles()
	var a: Person = pair[0]
	var pe := _add(_cand_for("partner", a.id))
	var dev := SimFaith.devotion(a, 1)
	w.tick = int(pe["expires"])
	SimFaith.update_petitions(w, town)
	assert_eq(str(pe["state"]), "expired", "expired")
	assert_true(SimFaith.devotion(a, 1) < dev, "devotion drops")
	assert_true(_has_mood(a, "Prayer unanswered"), "mood drops")
	assert_true(a.memories[-1].contains("did not answer"), "memory: %s" % a.memories[-1])
	var e := _last_event("petition_expired")
	assert_eq(str(e["data"]["kind"]), "partner", "event kind")
	assert_true(str(e["data"]["sigh"]).length() > 5, "a sigh line")


func test_new_kinds_are_deterministic() -> void:
	var lists: Array = []
	for k in 2:
		var w2 := SimSetup.start_new_world(192, 77, "solo", [1], "wagon")
		Sim.run(w2, 3 * World.TICKS_PER_DAY)
		var t: Town = w2.towns[World.sorted_ids(w2.towns)[0]]
		var out: Array = []
		for pe in t.petitions:
			out.append([pe["id"], pe["kind"], pe["person"], pe["state"]])
		lists.append(out)
	assert_eq(lists[0], lists[1], "same seed, same prayers")


func test_petitions_survive_save_and_load() -> void:
	var pair := _singles()
	var pe := _add(_cand_for("partner", (pair[0] as Person).id))
	var w2 := SimCodec.from_dict(SimCodec.to_dict(w))
	var t2: Town = w2.towns[town.id]
	var pe2 := SimFaith.find_petition(w2, int(pe["id"]))
	assert_eq(str(pe2["kind"]), "partner", "kind kept")
	assert_eq(int(pe2["data"]["other"]), (pair[1] as Person).id, "suggested partner kept")
	assert_eq(t2.petitions.size(), town.petitions.size(), "list kept")
