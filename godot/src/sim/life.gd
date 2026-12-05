class_name SimLife
extends RefCounted
## Life cycle (plan §4.2): temperament and skills, aging and stages, natural
## death with graves, grief and inheritance, births with inherited
## temperament, and grown children leaving home. Runs once a day per person,
## spread over the waking day (Sim.life_minute), with the "life" random stream.

const SKILLS: Array[String] = ["farming", "forestry", "mining", "building", "crafting", "trade", "healing", "teaching"]
const TEMPERAMENT: Array[String] = ["diligent", "sociable", "pious", "curious", "kind", "temper"]
const PROFESSION_SKILL := {
	"farmer": "farming", "baker": "farming", "woodcutter": "forestry", "miner": "mining", "builder": "building",
	"hauler": "building", "craftsman": "crafting", "merchant": "trade", "healer": "healing", "priest": "teaching",
	"teacher": "teaching",
}


static func skill_for(profession: String) -> String:
	return str(PROFESSION_SKILL.get(profession, ""))


# --- Temperament, traits, skills ----------------------------------------------

## Bell-shaped 15..85 values.
static func random_temperament(r: RandomNumberGenerator) -> Dictionary:
	var t := {}
	for k in TEMPERAMENT:
		t[k] = int(round((r.randi_range(15, 85) + r.randi_range(15, 85)) / 2.0))
	return t


## A child's temperament: the parents' average plus noise.
static func blend_temperament(a: Dictionary, b: Dictionary, r: RandomNumberGenerator) -> Dictionary:
	var t := {}
	for k in TEMPERAMENT:
		var mid := (float(a.get(k, 50)) + float(b.get(k, 50))) / 2.0
		t[k] = clampi(int(round(mid + r.randf_range(-14.0, 14.0))), 5, 95)
	return t


## How many trait words a person shows at a life stage (balance.json
## life.traits_shown, by Person.Stage): babies none, a child its strongest
## leaning, more as they grow (simulation.md §10).
static func traits_shown(stage: int) -> int:
	var shown: Array = SimCatalog.bal("life.traits_shown", [0, 1, 2, 3, 3])
	return int(shown[clampi(stage, 0, shown.size() - 1)]) if not shown.is_empty() else 3


## The trait words a person of `stage` shows: the first traits_shown(stage)
## of trait_words, so growing up only ever adds words.
static func traits_for(t: Dictionary, stage: int) -> Array[String]:
	return trait_words(t, traits_shown(stage))


## Up to `limit` words for the strongest leanings (AI dialogue vocabulary).
static func trait_words(t: Dictionary, limit: int = 3) -> Array[String]:
	var cands: Array = []
	var pairs := {
		"sociable": ["talkative", "shy"], "kind": ["warm", "gruff"], "pious": ["devout", "skeptical"],
		"diligent": ["hard-working", "dreamy"], "curious": ["curious", "humble"], "temper": ["stubborn", "gentle"],
	}
	for k in TEMPERAMENT:
		var v := float(t.get(k, 50))
		if absf(v - 50.0) >= 15.0:
			var words: Array = pairs[k]
			cands.append([absf(v - 50.0), k, str(words[0] if v > 50.0 else words[1])])
	cands.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0] if a[0] != b[0] else str(a[1]) < str(b[1]))
	var out: Array[String] = []
	for c: Array in cands:
		if out.size() < limit:
			out.append(str(c[2]))
	if out.is_empty() and limit > 0:
		out.append("cheerful")
	return out


static func random_skills(r: RandomNumberGenerator, age: float) -> Dictionary:
	var sk := {}
	var grown := clampf((age - 6.0) / 16.0, 0.0, 1.0)
	var main := SKILLS[r.randi_range(0, SKILLS.size() - 1)]
	for k in SKILLS:
		var v := r.randf_range(0.0, 18.0) * grown
		if k == main:
			v = r.randf_range(30.0, 70.0) * grown
		sk[k] = snappedf(v, 0.1)
	return sk


# --- Daily ------------------------------------------------------------------

## All daily life rules at once (tests, tools). The tick loop runs them in
## slices over the day instead (Sim.LIFE_SLOTS), see daily_slice.
static func daily(w: World) -> void:
	for k in Sim.LIFE_SLOTS:
		daily_slice(w, k, Sim.LIFE_SLOTS)


## The daily rules for the people and households whose id % `slices` ==
## `slice`: aging, death, births, leaving home. Deterministic per slice.
static func daily_slice(w: World, slice: int, slices: int) -> void:
	var r := w.rng.stream("life")
	for pid in Sim.slot_ids(w, w.people, slice, slices):
		var p: Person = w.people.get(pid)
		if p == null or not p.alive:
			continue
		var before := p.stage
		p.stage = SimPeople.stage_for_age(SimPeople.age_years(w, p))
		if p.stage != before or p.stage < Person.Stage.ADULT:
			# Character shows as they grow (also fixes babies from old saves).
			var shown := traits_for(p.temperament, p.stage)
			if shown != p.traits:
				p.traits.assign(shown)
		if before == Person.Stage.TEEN and p.stage == Person.Stage.ADULT:
			SimEvents.add(w, "coming_of_age", p.town_id, "%s has come of age" % SimEvents.full_name(p), [p.id], [p.household_id])
			SimEvents.remember(w, p, "I came of age")
		var cause := _death_roll(w, p, r)
		if not cause.is_empty():
			die(w, p, cause)
	for hid in Sim.slot_ids(w, w.households, slice, slices):
		var hh: Household = w.households.get(hid)
		if hh != null:
			_births(w, hh, r)
	_leave_home(w, r, slice, slices)


## Yearly death hazard at an age, interpolated from life.death_hazard.
static func yearly_hazard(age: float) -> float:
	var table: Array = SimCatalog.bal("life.death_hazard", [])
	if table.is_empty() or age < float(table[0][0]):
		return 0.0
	for i in range(1, table.size()):
		var a: Array = table[i - 1]
		var b: Array = table[i]
		if age < float(b[0]):
			var t := (age - float(a[0])) / (float(b[0]) - float(a[0]))
			return lerpf(float(a[1]), float(b[1]), t)
	return float(table[table.size() - 1][1])


static func _death_roll(w: World, p: Person, r: RandomNumberGenerator) -> String:
	var health := float(p.needs.get("health", 100.0))
	var roll := r.randf()
	if health <= 2.0 and roll < SimCatalog.balf("life.starving_death_per_day", 0.35):
		return "hunger" if float(p.needs.get("hunger", 50.0)) <= 5.0 else "illness"
	var age := SimPeople.age_years(w, p)
	var yearly := yearly_hazard(age)
	if yearly <= 0.0:
		return ""
	if health < SimCatalog.balf("life.sick_health", 30.0):
		yearly *= SimCatalog.balf("life.sick_factor", 3.0)
	if SimHooks.has_coverage(w, p.town_id, Vector2i(roundi(p.pos.x), roundi(p.pos.y)), "health"):
		yearly *= SimCatalog.balf("life.healer_factor", 0.6)
	yearly *= clampf(1.0 - SimProgress.effect(w, w.towns.get(p.town_id), "health"), 0.2, 1.0)
	var daily_p := 1.0 - pow(1.0 - clampf(yearly, 0.0, 0.999), 1.0 / float(World.DAYS_PER_YEAR))
	if roll < daily_p:
		return "old age" if health >= SimCatalog.balf("life.sick_health", 30.0) else "illness"
	return ""


# --- Death --------------------------------------------------------------------

## A person dies: grave, grief, household and inheritance, event.
static func die(w: World, p: Person, cause: String) -> void:
	if not p.alive:
		return
	SimPeople.abort_action(w, p)
	p.alive = false
	p.death_tick = w.tick
	p.death_cause = cause
	p.anim = "dead"
	p.action = "dead"
	p.activity = "Rests in peace"
	p.leaving = false
	p.workplace_id = 0
	p.status_note = ""
	var town: Town = w.towns.get(p.town_id)
	var hh: Household = w.households.get(p.household_id)
	if hh != null:
		var ids := hh.member_ids
		var k := ids.find(p.id)
		if k >= 0:
			ids.remove_at(k)
		hh.member_ids = ids
	var partner: Person = w.people.get(p.partner_id)
	if partner != null and partner.alive:
		partner.partner_id = 0
	_grieve(w, p)
	if town != null:
		bury(w, town, p)
	SimEvents.add(w, "death", p.town_id, "%s died (%s), aged %d" % [SimEvents.full_name(p), cause, int(SimPeople.age_years(w, p))],
		[p.id], [p.household_id], {"cause": cause})
	if hh != null and SimTowns.members(w, hh).is_empty():
		dissolve_household(w, hh, p)
	w.mark_people_changed()


## Family (partner, parents, children, siblings) of a person, living only.
static func relatives(w: World, p: Person) -> Array[int]:
	var out: Array[int] = []
	for pid in w.person_ids():
		var q: Person = w.people[pid]
		if q.id == p.id or not q.alive:
			continue
		var kin := q.id == p.partner_id or p.parent_ids.has(q.id) or q.parent_ids.has(p.id)
		if not kin:
			for par in p.parent_ids:
				if q.parent_ids.has(par):
					kin = true
		if kin:
			out.append(q.id)
	return out


static func _grieve(w: World, p: Person) -> void:
	var until := w.tick + SimCatalog.bali("life.grief_days", 3) * World.TICKS_PER_DAY
	var kin := relatives(w, p)
	for qid in kin:
		var q: Person = w.people[qid]
		SimEvents.mood(q, "Grieving for %s" % p.first_name, SimCatalog.balf("life.grief_value", -18.0), until)
		SimEvents.remember(w, q, "%s died" % SimEvents.full_name(p))
	var friend_until := w.tick + SimCatalog.bali("life.friend_grief_days", 2) * World.TICKS_PER_DAY
	for qid in SimTowns.residents(w, p.town_id):
		if kin.has(qid) or qid == p.id:
			continue
		var q: Person = w.people[qid]
		var rel: Dictionary = q.relations.get(p.id, {})
		if float(rel.get("affection", 0.0)) >= SimCatalog.balf("social.friend_affection", 60.0):
			SimEvents.mood(q, "Mourning a friend", SimCatalog.balf("life.friend_grief_value", -7.0), friend_until)
			SimEvents.remember(w, q, "My friend %s died" % p.first_name)


## A grave in the town's cemetery; the first death lays out the cemetery.
static func bury(w: World, town: Town, p: Person) -> void:
	var cem: Structure = null
	for sid in SimTowns.index(w, town.id)["cemeteries"]:
		var s: Structure = w.structures[sid]
		if s.graves.size() < int(SimCatalog.building(s.type).get("graves", 9)):
			cem = s
			break
	if cem == null:
		var away := Vector2(town.center - SimTowns.storage_point(w, town, town.center))
		var dir := Vector2i(0, 1) if away.length() < 0.5 else Vector2i(roundi(away.normalized().x), roundi(away.normalized().y))
		var near := town.center + dir * int(town.radius * 0.6)
		# A bounded search (one rotation, a few rings around a few candidate
		# points) keeps this inside one tick; without a spot the grave waits
		# for the next death to try again.
		for at: Vector2i in [near, town.center + dir * int(town.radius * 0.4), town.center - dir * int(town.radius * 0.6)]:
			var spot := SimSetup.find_spot(w, town, "cemetery", at, 6, 0)
			if bool(spot["ok"]):
				cem = SimConstruction.create_done(w, town, "cemetery", spot["tile"], 0, 0)
				break
		if cem == null:
			return
		cem.owner_player = 0
		SimEvents.add(w, "cemetery", town.id, "%s lays out its cemetery" % town.name, [], [], {"structure": cem.id})
	var k := cem.graves.size()
	var g := cem.graves
	g.append(p.id)
	cem.graves = g
	p.pos = Vector2(cem.tile + Vector2i(k % cem.footprint.x, (k / cem.footprint.x) % cem.footprint.y))
	p.prev_pos = p.pos
	w.structures_revision += 1


## A household with no living members passes purse and pantry on (eldest
## adult child in the town, else the town) and disappears.
static func dissolve_household(w: World, hh: Household, last: Person) -> void:
	var town: Town = w.towns.get(hh.town_id)
	var heir: Household = null
	var heir_age := -1.0
	for pid in SimTowns.residents(w, hh.town_id):
		var q: Person = w.people[pid]
		if q.household_id != hh.id and q.parent_ids.has(last.id) and q.stage >= Person.Stage.ADULT:
			var age := SimPeople.age_years(w, q)
			if age > heir_age:
				heir_age = age
				heir = w.households.get(q.household_id)
	if heir != null:
		heir.purse += hh.purse
		for g in hh.pantry:
			heir.pantry[g] = int(heir.pantry.get(g, 0)) + int(hh.pantry[g])
	elif town != null:
		town.treasury += hh.purse
		for g in hh.pantry:
			SimTowns.add_stock(town, str(g), int(hh.pantry[g]), "households")
	hh.purse = 0
	hh.pantry.clear()
	SimSocial.end_feuds_of(w, hh.id)
	w.households.erase(hh.id)


# --- Births -----------------------------------------------------------------

## Daily birth chance for the couple of a household (plan §4.2).
static func birth_chance(w: World, mother: Person, father: Person, hh: Household) -> Dictionary:
	var age := SimPeople.age_years(w, mother)
	var lo := SimCatalog.balf("life.fertile_min", 18)
	var hi := SimCatalog.balf("life.fertile_max", 45)
	if age < lo or age > hi:
		return {"p": 0.0, "note": ""}
	if hh.home_id == 0 or not w.structures.has(hh.home_id):
		return {"p": 0.0, "note": "No home for a baby"}
	var home: Structure = w.structures[hh.home_id]
	var beds := SimHomes.beds(home)
	if SimTowns.home_load(w, home.id).x >= beds:
		return {"p": 0.0, "note": "No room in the home for a baby"}
	var p := SimCatalog.balf("life.birth_per_day", 0.045)
	var pk_lo := SimCatalog.balf("life.peak_min", 20)
	var pk_hi := SimCatalog.balf("life.peak_max", 34)
	if age < pk_lo:
		p *= 0.6
	elif age > pk_hi:
		p *= lerpf(1.0, 0.2, (age - pk_hi) / maxf(1.0, hi - pk_hi))
	p *= float(mother.needs.get("health", 100.0)) / 100.0
	var town: Town = w.towns.get(hh.town_id)
	if town != null and town.food_days < SimCatalog.balf("life.low_food_days", 2.0):
		p *= SimCatalog.balf("life.low_food_factor", 0.3)
	p *= clampf((mother.happiness + father.happiness) / 120.0, 0.3, 1.3)
	var kids := 0
	for pid in SimTowns.residents(w, hh.town_id):
		if (w.people[pid] as Person).parent_ids.has(mother.id):
			kids += 1
	p *= pow(SimCatalog.balf("life.kid_factor", 0.65), float(kids))
	if SimHooks.has_coverage(w, hh.town_id, home.entrance, "health"):
		p *= SimCatalog.balf("life.healer_birth_factor", 1.25)
	p *= maxf(0.0, 1.0 + SimProgress.effect(w, town, "birth"))
	p *= SimLifeGoals.birth_factor(mother, father)
	return {"p": p, "note": ""}


static func _births(w: World, hh: Household, r: RandomNumberGenerator) -> void:
	for mid in hh.member_ids:
		var mother: Person = w.people.get(mid)
		if mother == null or not mother.alive or mother.sex != Person.Sex.FEMALE or mother.partner_id == 0:
			continue
		var father: Person = w.people.get(mother.partner_id)
		if father == null or not father.alive or father.household_id != hh.id or father.sex != Person.Sex.MALE:
			continue
		var c := birth_chance(w, mother, father, hh)
		var note := str(c["note"])
		if not note.is_empty():
			mother.status_note = note
		elif mother.status_note.begins_with("No "):
			mother.status_note = ""
		if r.randf() < float(c["p"]):
			birth(w, mother, father, hh, r)


static func birth(w: World, mother: Person, father: Person, hh: Household, r: RandomNumberGenerator) -> Person:
	var town: Town = w.towns[hh.town_id]
	var home: Structure = w.structures.get(hh.home_id)
	var at := home.entrance if home != null else Vector2i(roundi(mother.pos.x), roundi(mother.pos.y))
	var sex := Person.Sex.FEMALE if r.randf() < 0.5 else Person.Sex.MALE
	var baby := SimPeople.create(w, town, hh, sex, 0.0, at, true)
	baby.temperament = blend_temperament(mother.temperament, father.temperament, r)
	baby.traits.assign(traits_for(baby.temperament, Person.Stage.BABY))
	var sk := {}
	for k in SKILLS:
		sk[k] = 0.0
	baby.skills = sk
	baby.parent_ids = PackedInt32Array([mother.id, father.id])
	baby.appearance_seed = SimRng.hash_ints(mother.appearance_seed, father.appearance_seed, r.randi()) & 0x7FFFFFFF
	baby.camp_tile = mother.camp_tile
	baby.stage = Person.Stage.BABY
	mother.status_note = ""
	var joy_until := w.tick + SimCatalog.bali("life.birth_joy_days", 2) * World.TICKS_PER_DAY
	for par in [mother, father]:
		SimEvents.mood(par, "A new baby", SimCatalog.balf("life.birth_joy", 12.0), joy_until)
		SimEvents.remember(w, par, "Our child %s was born" % baby.first_name)
	for qid in hh.member_ids:
		var q: Person = w.people.get(qid)
		if q != null and q.id != baby.id and q.parent_ids.has(mother.id):
			SimEvents.remember(w, q, "My sibling %s was born" % baby.first_name)
	town.stats["births"] = int(town.stats.get("births", 0)) + 1
	SimEvents.add(w, "birth", town.id, "%s was born to %s and %s" % [SimEvents.full_name(baby), mother.first_name, father.first_name],
		[baby.id, mother.id, father.id], [hh.id])
	return baby


# --- Leaving home -----------------------------------------------------------

## Unmarried adult children move out, more readily when a home is free.
static func _leave_home(w: World, r: RandomNumberGenerator, slice: int, slices: int) -> void:
	var min_age := SimCatalog.balf("life.leave_home_age", 18)
	for pid in Sim.slot_ids(w, w.people, slice, slices):
		var p: Person = w.people.get(pid)
		if p == null or not p.alive or p.leaving or p.stage != Person.Stage.ADULT or p.partner_id != 0:
			continue
		if SimPeople.age_years(w, p) < min_age:
			continue
		var hh: Household = w.households.get(p.household_id)
		if hh == null or hh.leaving_tick >= 0:
			continue
		var with_parent := false
		for par in p.parent_ids:
			if hh.member_ids.has(par):
				with_parent = true
		if not with_parent:
			continue
		var town: Town = w.towns.get(p.town_id)
		var free := SimTowns.free_home(w, town, 1) != 0
		var chance := SimCatalog.balf("life.leave_home_free_home", 0.25) if free else SimCatalog.balf("life.leave_home_no_home", 0.04)
		if not free and p.status_note.is_empty():
			p.status_note = "Wants a home of their own"
		if r.randf() >= chance:
			continue
		var nh := SimPeople.create_household(w, town, p.family_name)
		move_person(w, p, nh)
		p.status_note = ""
		SimEvents.add(w, "left_home", town.id, "%s moved out of the family home" % SimEvents.full_name(p), [p.id], [hh.id, nh.id])
		SimEvents.remember(w, p, "I moved out of my parents' home")
		SimTowns.assign_homes(w, town)


## Moves a person into another household (the old one dissolves if empty).
static func move_person(w: World, p: Person, to: Household) -> void:
	var old: Household = w.households.get(p.household_id)
	if old != null:
		var ids := old.member_ids
		var k := ids.find(p.id)
		if k >= 0:
			ids.remove_at(k)
		old.member_ids = ids
	var nids := to.member_ids
	if not nids.has(p.id):
		nids.append(p.id)
	to.member_ids = nids
	p.household_id = to.id
	if old != null and SimTowns.members(w, old).is_empty():
		# Everything the old household owned goes along.
		to.purse += old.purse
		for g in old.pantry:
			to.pantry[g] = int(to.pantry.get(g, 0)) + int(old.pantry[g])
		SimSocial.end_feuds_of(w, old.id)
		w.households.erase(old.id)
	w.mark_people_changed()
