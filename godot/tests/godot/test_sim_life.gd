extends TestCase
## Life cycle: stages, death with grave/grief/inheritance, births and the
## housing constraint, marriage, three generations, determinism.

const AREAS := ["sim"]

const YEAR := World.TICKS_PER_DAY * World.DAYS_PER_YEAR

var w: World
var town: Town


func before_each() -> void:
	w = SimSetup.start_new_world(192, 81, "solo", [1], "big_valley")
	town = w.towns[World.sorted_ids(w.towns)[0]]


func _adults() -> Array[Person]:
	var out: Array[Person] = []
	for pid in w.person_ids():
		var p: Person = w.people[pid]
		if p.alive and p.stage == Person.Stage.ADULT:
			out.append(p)
	return out


func _set_age(p: Person, years: float) -> void:
	p.birth_tick = w.tick - int(years * YEAR)
	p.stage = SimPeople.stage_for_age(years)


## A fresh single adult in a household of their own (no home yet).
func _single(sex: int, age: float, family: String) -> Person:
	var hh := SimPeople.create_household(w, town, family)
	var p := SimPeople.create(w, town, hh, sex, age, town.center)
	_set_age(p, age)
	return p


func _next_day() -> void:
	w.tick += World.TICKS_PER_DAY


func test_coming_of_age() -> void:
	var teen := _single(Person.Sex.MALE, 17.99, "Teenbrook")
	assert_eq(teen.stage, Person.Stage.TEEN, "a teen")
	_next_day()
	SimLife.daily(w)
	assert_eq(teen.stage, Person.Stage.ADULT, "came of age")
	assert_eq(SimEvents.count(w, "coming_of_age"), 1, "event")
	assert_true(teen.memories.size() > 0 and teen.memories[teen.memories.size() - 1].contains("came of age"), "memory")


func test_traits_show_as_people_grow() -> void:
	assert_eq(SimLife.traits_shown(Person.Stage.BABY), 0, "babies: none")
	assert_eq(SimLife.traits_shown(Person.Stage.CHILD), 1, "children: one")
	assert_eq(SimLife.traits_shown(Person.Stage.TEEN), 2, "teens: two")
	assert_eq(SimLife.traits_shown(Person.Stage.ADULT), 3, "adults: three")
	var temp := {"sociable": 90, "kind": 20, "pious": 75, "diligent": 50, "curious": 50, "temper": 50}
	var full := SimLife.trait_words(temp)
	assert_eq(full, ["talkative", "gruff", "devout"] as Array[String], "strongest leanings first")
	assert_eq(SimLife.traits_for(temp, Person.Stage.CHILD), ["talkative"] as Array[String], "a child: the strongest")
	assert_true(SimLife.traits_for({}, Person.Stage.BABY).is_empty(), "no 'cheerful' filler for babies")
	# Nobody in a new valley under three shows traits; everyone older does.
	for pid in w.person_ids():
		var p: Person = w.people[pid]
		assert_eq(p.traits.is_empty(), p.stage == Person.Stage.BABY, "%s (stage %d): %s" % [p.first_name, p.stage, p.traits])
	# A baby grows into a child and shows its strongest leaning; an old save's
	# baby with adult traits is corrected the next morning.
	var hh := SimPeople.create_household(w, town, "Cradle")
	var baby := SimPeople.create(w, town, hh, Person.Sex.FEMALE, 0.5, town.center)
	baby.temperament = temp.duplicate()
	baby.traits.assign(full)
	_set_age(baby, 1.0)
	_next_day()
	SimLife.daily(w)
	assert_true(baby.traits.is_empty(), "old-save baby loses adult traits")
	_set_age(baby, 2.99)
	baby.stage = Person.Stage.BABY
	w.tick += World.TICKS_PER_DAY * World.DAYS_PER_YEAR / 50
	SimLife.daily(w)
	assert_eq(baby.stage, Person.Stage.CHILD, "a child now")
	assert_eq(baby.traits, ["talkative"] as Array[String], "first trait revealed")
	_set_age(baby, 12.99)
	baby.stage = Person.Stage.CHILD
	w.tick += World.TICKS_PER_DAY * World.DAYS_PER_YEAR / 50
	SimLife.daily(w)
	assert_eq(baby.traits, ["talkative", "gruff"] as Array[String], "a teen shows more")
	# Settler cards follow the same rule.
	var r := RandomNumberGenerator.new()
	for k in 40:
		r.seed = k
		var g := SimMigration.make_group(w, town, r)
		for m: Dictionary in g["members"]:
			var stage := SimPeople.stage_for_age(float(m["age"]))
			assert_eq((m["traits"] as Array).size() == 0, stage == Person.Stage.BABY, "card member aged %.1f: %s" % [float(m["age"]), m["traits"]])


func test_death_hazard_rises_with_age() -> void:
	assert_eq(SimLife.yearly_hazard(40.0), 0.0, "no natural death at 40")
	assert_true(SimLife.yearly_hazard(70.0) > SimLife.yearly_hazard(63.0), "70 > 63")
	assert_true(SimLife.yearly_hazard(84.0) > SimLife.yearly_hazard(75.0), "84 > 75")
	assert_true(SimLife.yearly_hazard(95.0) < 1.0, "bounded")


func test_death_grave_grief_and_partner() -> void:
	var p: Person = null
	for a in _adults():
		if a.partner_id != 0:
			p = a
			break
	assert_true(p != null, "a married adult")
	var partner: Person = w.people[p.partner_id]
	var kids: Array[Person] = []
	for pid in w.person_ids():
		var q: Person = w.people[pid]
		if q.parent_ids.has(p.id):
			kids.append(q)
	var hh: Household = w.households[p.household_id]
	SimLife.die(w, p, "old age")
	assert_false(p.alive, "dead")
	assert_eq(p.death_tick, w.tick, "death tick")
	assert_eq(p.death_cause, "old age", "cause")
	assert_false(hh.member_ids.has(p.id), "left the household")
	assert_eq(partner.partner_id, 0, "partner widowed")
	assert_true(partner.memories.size() > 0, "partner remembers")
	var grief := false
	for e in partner.mood_effects:
		if str(e["label"]).begins_with("Grieving"):
			grief = true
	assert_true(grief, "partner grieves")
	for k in kids:
		assert_true(str(k.mood_effects).contains("Grieving"), "child grieves")
	var cem: Array = SimTowns.index(w, town.id)["cemeteries"]
	assert_eq(cem.size(), 1, "cemetery laid out")
	assert_true((w.structures[cem[0]] as Structure).graves.has(p.id), "buried")
	assert_eq(SimEvents.count(w, "death"), 1, "death event")
	assert_eq(SimEvents.count(w, "cemetery"), 1, "cemetery event")
	assert_true(SimTowns.residents(w, town.id).find(p.id) < 0, "not a resident any more")


func test_inheritance_to_eldest_child() -> void:
	var old := _single(Person.Sex.FEMALE, 70.0, "Oldham")
	var hh_old: Household = w.households[old.household_id]
	hh_old.purse = 40
	hh_old.pantry["food"] = 7
	var kid := _single(Person.Sex.MALE, 40.0, "Oldham")
	kid.parent_ids = PackedInt32Array([old.id])
	var hh_kid: Household = w.households[kid.household_id]
	SimLife.die(w, old, "old age")
	assert_false(w.households.has(hh_old.id), "empty household dissolved")
	assert_eq(hh_kid.purse, 40, "purse inherited")
	assert_eq(int(hh_kid.pantry.get("food", 0)), 7, "pantry inherited")
	var lone := _single(Person.Sex.MALE, 70.0, "Lonely")
	(w.households[lone.household_id] as Household).purse = 25
	var treasury := town.treasury
	SimLife.die(w, lone, "old age")
	assert_eq(town.treasury, treasury + 25, "no heir: the town inherits")


func test_birth_needs_room_and_blends_parents() -> void:
	var mother: Person = null
	var father: Person = null
	for a in _adults():
		var q: Person = w.people.get(a.partner_id)
		if a.sex == Person.Sex.FEMALE and q != null and q.household_id == a.household_id \
				and (w.households[a.household_id] as Household).home_id != 0:
			mother = a
			father = q
			break
	assert_true(mother != null, "a housed couple")
	_set_age(mother, 26.0)
	var hh: Household = w.households[mother.household_id]
	var home: Structure = w.structures[hh.home_id]
	var beds := int(SimCatalog.building(home.type).get("beds", 0))
	# Older children move out so the test controls the beds.
	for m in SimTowns.members(w, hh):
		if m.id != mother.id and m.id != father.id:
			SimLife.move_person(w, m, SimPeople.create_household(w, town, m.family_name))
	var r := RandomNumberGenerator.new()
	r.seed = 3
	# Fill the home: no birth, readable reason.
	var fillers: Array[Person] = []
	while SimTowns.home_load(w, home.id).x < beds:
		fillers.append(SimPeople.create(w, town, hh, Person.Sex.FEMALE, 5.0, home.entrance))
	var c := SimLife.birth_chance(w, mother, father, hh)
	assert_eq(float(c["p"]), 0.0, "no room, no baby")
	assert_eq(str(c["note"]), "No room in the home for a baby", "readable reason")
	for f in fillers:
		SimLife.die(w, f, "illness")
	c = SimLife.birth_chance(w, mother, father, hh)
	assert_true(float(c["p"]) > 0.0, "room again: a chance (%s, load %s of %d)" % [c, SimTowns.home_load(w, home.id), beds])
	var baby := SimLife.birth(w, mother, father, hh, r)
	assert_eq(baby.stage, Person.Stage.BABY, "a baby")
	assert_eq(baby.birth_tick, w.tick, "born now")
	assert_eq(Array(baby.parent_ids), [mother.id, father.id], "parents")
	assert_eq(baby.household_id, hh.id, "in the family household")
	for k in SimLife.TEMPERAMENT:
		var mid := (float(mother.temperament[k]) + float(father.temperament[k])) / 2.0
		assert_true(absf(float(baby.temperament[k]) - mid) <= 15.0, "%s inherited" % k)
	assert_true(baby.traits.is_empty(), "a baby shows no character yet")
	assert_eq(SimEvents.count(w, "birth"), 1, "birth event")


func test_marriage_waits_for_room() -> void:
	# Two singles living with their parents in full homes, no free home.
	var a := _single(Person.Sex.FEMALE, 24.0, "Ames")
	var b := _single(Person.Sex.MALE, 25.0, "Brand")
	for x in [a, b]:
		var par := _single(Person.Sex.FEMALE, 50.0, (x as Person).family_name)
		SimLife.move_person(w, par, w.households[(x as Person).household_id])
		(x as Person).parent_ids = PackedInt32Array([par.id])
	while SimTowns.free_home(w, town, 2) != 0:
		var filler := SimPeople.create_household(w, town, "Filler")
		filler.home_id = SimTowns.free_home(w, town, 1)
		for k in 4:
			SimPeople.create(w, town, filler, Person.Sex.MALE, 30.0, town.center)
	assert_false(SimSocial.try_marry(w, a, b), "no room: no wedding yet")
	assert_true(a.status_note.begins_with("Waiting for a home with room to marry"), "readable reason: %s" % a.status_note)
	assert_eq(SimEvents.count(w, "wedding_delayed"), 1, "delay event")
	assert_false(SimSocial.try_marry(w, a, b), "still waiting")
	assert_eq(SimEvents.count(w, "wedding_delayed"), 1, "no event spam")
	# A new cottage: they marry and move in.
	var spot := SimSetup.find_spot(w, town, "cottage", town.center, town.radius)
	var home := SimConstruction.create_done(w, town, "cottage", spot["tile"], spot["rotation"], 1)
	assert_true(SimSocial.try_marry(w, a, b), "married")
	assert_eq(a.partner_id, b.id, "partners")
	assert_eq(b.partner_id, a.id, "partners")
	assert_eq(a.household_id, b.household_id, "one household")
	assert_eq((w.households[a.household_id] as Household).home_id, home.id, "in the new home")
	assert_eq(a.status_note, "", "note cleared")
	assert_eq(SimEvents.count(w, "wedding"), 1, "wedding event")


func test_courtship_leads_to_wedding() -> void:
	var a := _single(Person.Sex.FEMALE, 24.0, "Ames")
	var b := _single(Person.Sex.MALE, 25.0, "Brand")
	var spot := SimSetup.find_spot(w, town, "cottage", town.center, town.radius)
	SimConstruction.create_done(w, town, "cottage", spot["tile"], spot["rotation"], 1)
	for x: Array in [[a, b], [b, a]]:
		var r := SimSocial.rel(x[0], (x[1] as Person).id)
		r["affection"] = 80.0
		r["courtship"] = SimCatalog.bali("social.marry_courtship_hours") + 1
	SimSocial.daily(w)
	assert_eq(a.partner_id, b.id, "courted couple married on the next day")


func test_three_generations_fast_forward() -> void:
	# Grandparents: a founding couple; their child grows up and marries.
	var gma: Person = null
	for p in _adults():
		if p.sex == Person.Sex.FEMALE and p.partner_id != 0:
			gma = p
			break
	var gpa: Person = w.people[gma.partner_id]
	_set_age(gma, 38.0)
	_set_age(gpa, 40.0)
	var hh: Household = w.households[gma.household_id]
	var r := RandomNumberGenerator.new()
	r.seed = 9
	if hh.home_id == 0:
		var spot := SimSetup.find_spot(w, town, "cottage", town.center, town.radius)
		hh.home_id = SimConstruction.create_done(w, town, "cottage", spot["tile"], spot["rotation"], 1).id
	var child := SimLife.birth(w, gma, gpa, hh, r)
	child.sex = Person.Sex.FEMALE
	# Fast-forward 20 years of her life (aging is by birth tick).
	w.tick += 20 * YEAR
	SimLife.daily(w)
	assert_eq(child.stage, Person.Stage.ADULT, "grown up")
	var groom := _single(Person.Sex.MALE, 24.0, "Groom")
	var spot2 := SimSetup.find_spot(w, town, "cottage", town.center, town.radius)
	SimConstruction.create_done(w, town, "cottage", spot2["tile"], spot2["rotation"], 1)
	for x: Array in [[child, groom], [groom, child]]:
		var rr := SimSocial.rel(x[0], (x[1] as Person).id)
		rr["affection"] = 90.0
		rr["courtship"] = 50
	SimSocial.daily(w)
	assert_eq(child.partner_id, groom.id, "married")
	var grandchild: Person = null
	for d in 200:
		_next_day()
		child.needs["health"] = 100.0
		child.happiness = 70.0
		groom.happiness = 70.0
		town.food_days = 10.0
		var c := SimLife.birth_chance(w, child, groom, w.households[child.household_id])
		if r.randf() < float(c["p"]) * 3.0:
			grandchild = SimLife.birth(w, child, groom, w.households[child.household_id], r)
			break
	assert_true(grandchild != null, "a grandchild was born")
	assert_true(grandchild.parent_ids.has(child.id), "child is a parent")
	assert_true(child.parent_ids.has(gma.id), "grandmother is the child's parent: three generations")


func test_life_is_deterministic() -> void:
	var a := SimSetup.start_new_world(192, 82, "solo", [1], "big_valley")
	var b := SimSetup.start_new_world(192, 82, "solo", [1], "big_valley")
	for x in [a, b]:
		var t: Town = (x as World).towns[World.sorted_ids((x as World).towns)[0]]
		(x as World).auto_accept[1] = true
		t.immigration_progress = 0.99
		t.attractiveness = 60.0
		for h in 6 * 24:
			for cmd in SimAutoPlayer.think(x, t, "greedy"):
				SimCommands.execute(x, 1, cmd)
			Sim.run(x, World.TICKS_PER_HOUR)
	assert_eq(SimCodec.state_hash(a), SimCodec.state_hash(b), "same life, same hash")
	assert_eq(str(a.events), str(b.events), "same events")
	var kinds := {}
	for e in a.events:
		kinds[e["kind"]] = true
	assert_true(kinds.has("settlers_waiting"), "immigration happened: %s" % [kinds.keys()])
