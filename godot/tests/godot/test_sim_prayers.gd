extends TestCase
## Individual prayers (faith_and_goals.md §4a): prayers.json themes, tones,
## twists and banks, theme picking with era and history, the voiced prayer's
## data keys, the person's state, town notes, dark humour kept rare and
## fewer work prayers.

const AREAS := ["sim"]

var w: World
var town: Town
var _saved_rules: Dictionary = {}


func before_each() -> void:
	w = SimSetup.start_new_world(192, 41, "solo", [1], "wagon")
	town = w.towns[World.sorted_ids(w.towns)[0]]
	Sim.step(w)
	_saved_rules = (SimPrayers.data()["rules"] as Dictionary).duplicate()


func after_each() -> void:
	SimPrayers.data()["rules"] = _saved_rules


func _person(sex: int, age: float, family: String = "Rowan") -> Person:
	var hh := SimPeople.create_household(w, town, family)
	var p := SimPeople.create(w, town, hh, sex, age, town.center)
	p.devotion[1] = 80.0
	w.mark_people_changed()
	return p


func _rng(seed_value: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = seed_value
	return r


func _theme(kind: String, id: String) -> Dictionary:
	for t in SimPrayers.themes(kind):
		if str(t["id"]) == id:
			return t
	return {}


func _tones(t: Dictionary) -> Array:
	return t.get("tones", [])


func _idle_for_a_day(p: Person) -> void:
	var since: Dictionary = town.econ.get("jobless_since", {})
	since[str(p.id)] = w.tick - World.TICKS_PER_DAY
	town.econ["jobless_since"] = since


func _cand(kind: String, pid: int) -> Array:
	for c: Array in SimFaith.candidates(w, town):
		if str(c[0]) == kind and int(c[1]) == pid:
			return c
	return []


# --- Data ---------------------------------------------------------------------------

func test_prayers_json_has_enough_themes() -> void:
	assert_false(SimPrayers.data().is_empty(), "prayers.json loads")
	for kind in SimPetitions.POWER:
		var list := SimPrayers.themes(kind)
		assert_true(list.size() >= 8, "%s has %d themes" % [kind, list.size()])
		var any_era := 0
		for t in list:
			if str(t.get("eras", "")) == "all":
				any_era += 1
		assert_true(any_era * 3 >= list.size(), "%s: a third of the themes fit any era" % kind)
		assert_true(SimPrayers.bank(kind, "thanks").size() >= 6, "%s thanks bank" % kind)
		assert_true(SimPrayers.bank(kind, "sighs").size() >= 6, "%s sighs bank" % kind)
	assert_true((SimPrayers.data()["twists"] as Array).size() >= 40, "40+ twists")
	assert_true((SimPrayers.data()["town_notes"] as Array).size() >= 15, "15+ town notes")
	assert_has(SimPrayers.TONES, "dramatic", "the dramatic tone exists")
	assert_has(SimPrayers.TONES, "dark", "the dark tone exists")


func test_solemn_kinds_are_never_silly_or_dark() -> void:
	for kind in SimPrayers.SOLEMN:
		for t in SimPrayers.themes(kind):
			assert_false(_tones(t).has("silly"), "%s/%s is never silly" % [kind, t["id"]])
			assert_false(_tones(t).has("dark"), "%s/%s is never dark" % [kind, t["id"]])
			for i in 30:
				var tone := SimPrayers.pick_tone(kind, t, _rng(i))
				assert_false(tone == "silly" or tone == "dark", "%s picked %s" % [kind, tone])
	for t in SimPrayers.themes("grief"):
		for i in 30:
			assert_true(SimPrayers.pick_tone("grief", t, _rng(i), {"relation": "child"}) != "dramatic",
				"no dramatic grief over a child")


func test_every_slot_is_known() -> void:
	var re := RegEx.new()
	re.compile("\\{([a-z_]+)\\}")
	var lines: Array = []
	for kind in SimPetitions.POWER:
		lines.append_array(SimPrayers.bank(kind, "thanks"))
		lines.append_array(SimPrayers.bank(kind, "sighs"))
		for t in SimPrayers.themes(kind):
			lines.append_array(t["lines"])
			var by_tone: Dictionary = t.get("tone_lines", {})
			for tone in by_tone:
				assert_has(SimPrayers.TONES, str(tone), "tone_lines use real tones")
				lines.append_array(by_tone[tone])
			for tone in _tones(t):
				assert_has(SimPrayers.TONES, str(tone), "%s/%s: tone %s" % [kind, t["id"], tone])
			for need in t.get("needs", []):
				assert_has(SimPrayers.STATES, str(need), "%s/%s: need %s" % [kind, t["id"], need])
	for n in SimPrayers.data()["town_notes"]:
		lines.append(n["text"])
		lines.append_array(n["lines"])
	assert_true(lines.size() > 600, "hundreds of lines (%d)" % lines.size())
	for l in lines:
		for m in re.search_all(str(l)):
			assert_has(SimPrayers.SLOTS, m.get_string(1), "known slot in: %s" % l)


# --- Picking ------------------------------------------------------------------------

func test_pick_theme_respects_the_era() -> void:
	var p := _person(Person.Sex.FEMALE, 30.0)
	for tier in [0, 6, 8]:
		town.tier = tier
		var era := SimProgress.era(tier)
		for i in 60:
			var t := SimPetitions.pick_theme(w, town, "hunger", p, _rng(i))
			assert_false(t.is_empty(), "a theme")
			assert_true(SimPrayers.fits_era(t, era), "%s fits %s" % [t["id"], era])


func test_pick_avoids_the_persons_last_and_the_towns_recent_themes() -> void:
	town.tier = 0
	var p := _person(Person.Sex.MALE, 35.0)
	town.econ["prayer_last"] = {str(p.id): "empty_pot"}
	town.econ["prayer_themes"] = {"hunger": ["parents_skip", "why_starve", "tithe"]}
	var banned := ["empty_pot", "parents_skip", "why_starve", "tithe"]
	for i in 80:
		var t := SimPetitions.pick_theme(w, town, "hunger", p, _rng(i))
		assert_false(banned.has(str(t["id"])), "picked a banned theme %s" % t["id"])


func test_same_seed_same_pick() -> void:
	var p := _person(Person.Sex.FEMALE, 28.0)
	for i in 20:
		var a := SimPetitions.pick_theme(w, town, "inspire", p, _rng(i))
		var b := SimPetitions.pick_theme(w, town, "inspire", p, _rng(i))
		assert_eq(str(a["id"]), str(b["id"]), "deterministic")


func test_voice_records_history() -> void:
	var p := _person(Person.Sex.FEMALE, 30.0)
	var pe := SimFaith.add_petition(w, town, "inspire", p.id, p.household_id, "Give me strength", {"target": p.id}, true)
	var theme := str(pe["data"]["theme"])
	assert_eq(SimPrayers.last_theme(town, p.id), theme, "the person's last theme")
	assert_has(SimPrayers.recent_themes(town, "inspire"), theme, "the town's recent themes")
	for i in 6:
		SimFaith.add_petition(w, town, "inspire", p.id, p.household_id, "x", {"target": p.id})
	assert_true(SimPrayers.recent_themes(town, "inspire").size() <= 3, "bounded")


# --- The voiced prayer ----------------------------------------------------------------

func test_grief_prayer_names_the_lost_and_carries_the_data_keys() -> void:
	var hh := SimPeople.create_household(w, town, "Ash")
	var a := SimPeople.create(w, town, hh, Person.Sex.FEMALE, 50.0, town.center)
	var b := SimPeople.create(w, town, hh, Person.Sex.MALE, 52.0, town.center)
	a.partner_id = b.id
	b.partner_id = a.id
	w.mark_people_changed()
	SimLife.die(w, b, "illness")
	var c := _cand("grief", a.id)
	assert_false(c.is_empty(), "a grief prayer")
	var pe := SimFaith.add_petition(w, town, "grief", a.id, a.household_id, str(c[3]), c[4], true)
	assert_true(str(pe["text"]).contains(b.first_name), "names the lost: %s" % pe["text"])
	var d: Dictionary = pe["data"]
	for key in SimPrayers.DATA_KEYS:
		assert_true(d.has(key) and d[key] is String, "data.%s set" % key)
	assert_false(str(d["topic"]).is_empty(), "a topic for the AI")
	assert_false(str(d["twist"]).is_empty(), "a twist")
	assert_has(SimPrayers.TONES, str(d["tone"]), "a real tone")
	assert_false(["silly", "dark"].has(str(d["tone"])), "grief is never silly or dark")


func test_voiced_text_fills_every_slot() -> void:
	for i in 12:
		var p := _person(Person.Sex.MALE, 20.0 + i * 3.0, "Birch%d" % i)
		var pe := SimFaith.add_petition(w, town, "home", p.id, p.household_id, "We need a roof over our heads", {}, true)
		assert_false(str(pe["text"]).contains("{"), "no empty slot: %s" % pe["text"])
		assert_true(str(pe["text"]).length() > 10, "a line")


func test_town_note_goes_into_data_as_text() -> void:
	SimPrayers.data()["rules"]["town_note_chance"] = 1.0
	SimPrayers.data()["rules"]["town_note_chance_severe"] = 1.0
	town.stock["wood"] = 1500
	town.stock["food"] = 0
	town.food_days = 0.5
	var p := _person(Person.Sex.FEMALE, 33.0)
	var pe := SimFaith.add_petition(w, town, "inspire", p.id, p.household_id, "Give me strength", {"target": p.id}, true)
	var d: Dictionary = pe["data"]
	assert_true(d.has("town") and d["town"] is String and not str(d["town"]).is_empty(), "data.town: %s" % d)


func test_thanks_and_sighs_come_from_the_banks() -> void:
	for kind in ["partner", "grief", "work", "harvest"]:
		for id in [3, 17, 101]:
			var pe := {"id": id, "kind": kind}
			assert_has(SimPrayers.bank(kind, "thanks"), SimPetitions.thanks(pe), "%s thanks" % kind)
			assert_has(SimPrayers.bank(kind, "sighs"), SimPetitions.sigh(pe), "%s sigh" % kind)
			assert_eq(SimPetitions.thanks(pe), SimPetitions.thanks(pe), "seeded by id")


# --- The person's troubles --------------------------------------------------------------

func test_heartbreak_brings_heartbreak_themes() -> void:
	var p := _person(Person.Sex.MALE, 26.0)
	var calm := _person(Person.Sex.FEMALE, 26.0, "Elm")
	SimEvents.remember(w, p, "My courtship with %s ended" % calm.first_name)
	assert_true(bool(SimPetitions.person_state(w, p)["heartbreak"]), "heartbreak from the memory")
	assert_false(bool(SimPetitions.person_state(w, calm)["heartbreak"]), "no heartbreak without one")
	var broken := 0
	for i in 100:
		var t := SimPetitions.pick_theme(w, town, "inspire", p, _rng(i))
		if (t.get("needs", []) as Array).has("heartbreak"):
			broken += 1
		var u := SimPetitions.pick_theme(w, town, "inspire", calm, _rng(i))
		assert_false((u.get("needs", []) as Array).has("heartbreak"), "no heartbreak theme for the calm one")
	assert_true(broken > 0, "the heartbroken pray about it (%d of 100)" % broken)


func test_themes_with_unmet_needs_are_never_picked() -> void:
	var people: Array[Person] = [_person(Person.Sex.FEMALE, 70.0), _person(Person.Sex.MALE, 22.0, "Oak")]
	for p in people:
		var state := SimPetitions.person_state(w, p)
		for s in SimPrayers.STATES:
			assert_true(state.has(s), "state %s" % s)
		for kind in ["inspire", "home", "bigger_home", "partner", "child", "marriage", "heal"]:
			for i in 40:
				var t := SimPetitions.pick_theme(w, town, kind, p, _rng(i))
				for need in t.get("needs", []):
					assert_true(bool(state[str(need)]), "%s/%s needs %s" % [kind, t.get("id", ""), need])


# --- Dark humour, rarely ------------------------------------------------------------------

func test_dark_stays_rare() -> void:
	var p := _person(Person.Sex.MALE, 40.0)
	var dark := 0
	for i in 400:
		var r := _rng(1000 + i)
		var t := SimPetitions.pick_theme(w, town, "feud", p, r)
		if SimPrayers.pick_tone("feud", t, r) == "dark":
			dark += 1
	assert_true(dark < 60, "dark under 15%% of feud prayers (%d of 400)" % dark)
	var fence := _theme("feud", "exhausted_fence")
	assert_has(_tones(fence), "dark", "a dark-capable theme")
	var n := 0
	for i in 400:
		if SimPrayers.pick_tone("feud", fence, _rng(i)) == "dark":
			n += 1
	assert_true(n > 0 and n < 60, "a dark-capable theme turns dark rarely (%d of 400)" % n)


# --- The town in the prayer ----------------------------------------------------------------

func _note_ids() -> Array:
	var out: Array = []
	for n in SimPetitions.town_notes(w, town):
		out.append(str(n["id"]))
	return out


func test_wood_piles_up_while_people_starve() -> void:
	town.population = maxi(town.population, 6)
	town.stock["wood"] = 1500
	town.stock["food"] = 0
	town.food_days = 0.5
	var notes := SimPetitions.town_notes(w, town)
	var found: Dictionary = {}
	for n in notes:
		if str(n["id"]) == "glut_famine":
			found = n
	assert_false(found.is_empty(), "the glut and famine note: %s" % [str(_note_ids())])
	assert_eq(str(found["slots"]["plenty"]), "wood", "wood piles up")
	assert_true(str(found["text"]).contains("wood"), "plain text: %s" % found["text"])
	assert_true(bool(found["severe"]), "severe")


func test_a_god_behind_the_age() -> void:
	town.population = maxi(town.population, 6)
	town.tier = 6
	town.stock["steel"] = 0
	town.stock["stone"] = 1000
	town.food_days = 20.0
	var found: Dictionary = {}
	for n in SimPetitions.town_notes(w, town):
		if str(n["id"]) == "god_dozed_off":
			found = n
	assert_false(found.is_empty(), "the falling-behind note: %s" % [str(_note_ids())])
	assert_eq(str(found["slots"]["scarce"]), "steel", "the age's material is missing")
	assert_eq(str(found["slots"]["plenty"]), "stone", "an old one piles up")
	town.stock["steel"] = 10
	for n in SimPetitions.town_notes(w, town):
		assert_true(str((n["slots"] as Dictionary).get("scarce", "")) != "steel", "steel in stock: %s" % n["id"])


# --- Fewer work prayers ------------------------------------------------------------------------

func test_work_prayer_needs_a_whole_idle_day() -> void:
	SimSetup.place_done(w, town, "woodcutter", town.center, 20)
	var p := _person(Person.Sex.MALE, 30.0, "Idle")
	assert_true(_cand("work", p.id).is_empty(), "not on the first day without work")
	SimPetitions.track_jobless(w, town)
	assert_true((town.econ["jobless_since"] as Dictionary).has(str(p.id)), "tracked")
	assert_true(_cand("work", p.id).is_empty(), "still not: idle for minutes only")
	_idle_for_a_day(p)
	assert_false(_cand("work", p.id).is_empty(), "after a whole day")


func test_one_open_work_prayer_per_town() -> void:
	SimSetup.place_done(w, town, "woodcutter", town.center, 20)
	var a := _person(Person.Sex.MALE, 30.0, "Idle")
	var b := _person(Person.Sex.FEMALE, 31.0, "Lazy")
	_idle_for_a_day(a)
	_idle_for_a_day(b)
	var c := _cand("work", a.id)
	assert_false(c.is_empty(), "a can pray for work")
	assert_false(_cand("work", b.id).is_empty(), "b can too")
	SimFaith.add_petition(w, town, "work", a.id, a.household_id, str(c[3]), c[4], true)
	assert_true(_cand("work", b.id).is_empty(), "only one open work prayer per town")
