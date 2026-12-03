class_name SimMigration
extends RefCounted
## Immigration and emigration (plan §4.2): daily attractiveness per town,
## settler groups waiting for the player's answer, tents for homeless
## newcomers, and unhappy households announcing, then making, their departure.
## Randomness from the "migration" stream.

const KINDS: Array[String] = ["single", "couple", "family", "elders", "clan"]


# --- Attractiveness -----------------------------------------------------------

## Computes Town.attractiveness (0..100) and its terms.
static func attractiveness(w: World, town: Town) -> float:
	var terms: Array[Dictionary] = []
	var beds := SimTowns.free_beds(w, town)
	terms.append({"label": "Free beds (%d)" % beds, "value": SimCatalog.balf("migration.w_free_beds", 30.0) * minf(float(beds) / 4.0, 1.0)})
	var jobs := SimTowns.open_jobs(w, town)
	terms.append({"label": "Open jobs (%d)" % jobs, "value": SimCatalog.balf("migration.w_open_jobs", 15.0) * minf(float(jobs) / 3.0, 1.0)})
	terms.append({"label": "Food for %.1f days" % town.food_days, "value": SimCatalog.balf("migration.w_food", 20.0) * clampf(town.food_days / 5.0, 0.0, 1.0)})
	var happy := float(town.stats.get("happiness", 50.0))
	terms.append({"label": "Happy people", "value": SimCatalog.balf("migration.w_happiness", 20.0) * clampf((happy - 30.0) / 50.0, 0.0, 1.0)})
	if town.homeless > 0:
		var camping := 0
		for hid in World.sorted_ids(w.households):
			var hh: Household = w.households[hid]
			if hh.town_id == town.id and hh.home_id == 0 and not SimTowns.members(w, hh).is_empty():
				camping += 1
		var pen := minf(SimCatalog.balf("migration.homeless_penalty", 5.0) * float(camping), SimCatalog.balf("migration.homeless_penalty_cap", 25.0))
		terms.append({"label": "Families without a home (%d)" % camping, "value": -pen})
	for t in SimHooks.attractiveness_terms(w, town):
		terms.append({"label": str(t.get("label", "")), "value": float(t.get("value", 0.0))})
	var total := 0.0
	var shown: Array[Dictionary] = []
	for t in terms:
		total += float(t["value"])
		shown.append({"label": t["label"], "value": snappedf(float(t["value"]), 0.1)})
	town.attractiveness = snappedf(clampf(total, 0.0, 100.0), 0.1)
	town.attractiveness_terms = shown
	return town.attractiveness


## Expected settler groups per day at the current attractiveness and tier.
static func daily_rate(w: World, town: Town) -> float:
	if SimTowns.residents(w, town.id).size() >= max_population(town):
		return 0.0
	var caps: Array = SimCatalog.bal("migration.tier_caps", [1.0, 1.0, 2.0, 3.0])
	var cap := float(caps[clampi(town.tier, 0, caps.size() - 1)])
	return cap * pow(town.attractiveness / 100.0, SimCatalog.balf("migration.rate_exponent", 1.25)) * SimHooks.immigration_factor(w, town)


## Named residents a town of this stage takes in (performance guard; dense
## homes add tenants from stage 7 instead).
static func max_population(town: Town) -> int:
	var per: Array = SimCatalog.bal("migration.max_population_per_stage", [])
	if per.is_empty():
		return SimCatalog.bali("migration.max_population", 150)
	return int(per[clampi(town.tier, 0, per.size() - 1)])


# --- Daily / hourly -------------------------------------------------------------

static func daily(w: World) -> void:
	for tid in World.sorted_ids(w.towns):
		daily_town(w, w.towns[tid])


## One town's daily migration rules (the tick loop runs one town per minute).
static func daily_town(w: World, town: Town) -> void:
	var r := w.rng.stream("migration")
	SimTowns.update_stats(w, town)
	attractiveness(w, town)
	town.immigration_progress += daily_rate(w, town)
	var waiting: Array = w.pending_settlers.get(town.id, [])
	while town.immigration_progress >= 1.0 and waiting.size() < 3:
		town.immigration_progress -= 1.0
		make_group(w, town, r)
		waiting = w.pending_settlers.get(town.id, [])
	town.immigration_progress = minf(town.immigration_progress, 1.0)
	_emigration(w, town)


static func hourly(w: World, town: Town) -> void:
	_first_settlers(w, town)
	# Unanswered groups move on.
	var waiting: Array = w.pending_settlers.get(town.id, [])
	if not waiting.is_empty():
		var keep: Array = []
		for g: Dictionary in waiting:
			if int(g["expires_tick"]) <= w.tick:
				SimEvents.add(w, "settlers_moved_on", town.id, "The %s family moved on" % str(g["family_name"]), [], [], {"group": g["id"]})
			else:
				keep.append(g)
		if keep.size() != waiting.size():
			w.pending_settlers[town.id] = keep
	# Announced departures fall due.
	for hid in World.sorted_ids(w.households):
		var hh: Household = w.households.get(hid)
		if hh != null and hh.town_id == town.id and hh.leaving_tick >= 0 and w.tick >= hh.leaving_tick and not departed(w, hh):
			depart(w, hh, hh.leave_reasons)


## Plan §3 step 4: once the founders all have a roof and the first harvest
## is in, the first settler family asks to join (once per town).
static func _first_settlers(w: World, town: Town) -> void:
	if town.stats.has("first_settlers") or int(town.stats.get("made_food", 0)) <= 0 or town.homeless > 0:
		return
	town.stats["first_settlers"] = w.tick
	if SimTowns.residents(w, town.id).size() >= max_population(town):
		return
	make_group(w, town, w.rng.stream("migration"))


# --- Settler groups -------------------------------------------------------------

## A new waiting group with names, ages, temperament, skills and a backstory
## seed. Auto-accepted when the town's god allows it and a home fits.
static func make_group(w: World, town: Town, r: RandomNumberGenerator) -> Dictionary:
	var weights: Dictionary = SimCatalog.bal("migration.group_kinds", {})
	var total := 0
	for k in KINDS:
		total += int(weights.get(k, 1))
	var roll := r.randi_range(1, maxi(1, total))
	var kind := KINDS[0]
	for k in KINDS:
		roll -= int(weights.get(k, 1))
		if roll <= 0:
			kind = k
			break
	var family := SimPeople.new_family_name(w)
	var members: Array = []
	var used: Dictionary = {}
	match kind:
		"single":
			members.append(_member(w, r, -1, r.randf_range(18.0, 34.0), used))
		"couple":
			var age := r.randf_range(20.0, 38.0)
			members.append(_member(w, r, Person.Sex.FEMALE, age + r.randf_range(-3.0, 3.0), used))
			members.append(_member(w, r, Person.Sex.MALE, age + r.randf_range(-3.0, 3.0), used))
		"family":
			var age := r.randf_range(25.0, 40.0)
			members.append(_member(w, r, Person.Sex.FEMALE, age + r.randf_range(-3.0, 3.0), used))
			members.append(_member(w, r, Person.Sex.MALE, age + r.randf_range(-3.0, 3.0), used))
			for k in r.randi_range(1, 3):
				members.append(_member(w, r, -1, clampf(age - r.randf_range(19.0, 30.0), 0.5, 15.0), used))
		"elders":
			var age := r.randf_range(60.0, 70.0)
			members.append(_member(w, r, Person.Sex.FEMALE, age, used))
			members.append(_member(w, r, Person.Sex.MALE, age + r.randf_range(-3.0, 3.0), used))
		"clan":
			# Three generations: grandparents in one household, their grown
			# child's family in another (roles link them on arrival).
			var age := r.randf_range(60.0, 68.0)
			var g1 := _member(w, r, Person.Sex.FEMALE, age, used)
			var g2 := _member(w, r, Person.Sex.MALE, age + r.randf_range(-3.0, 3.0), used)
			for m in [g1, g2]:
				m["role"] = "elder"
				m["hh"] = 0
				members.append(m)
			var mid := age - r.randf_range(24.0, 30.0)
			var p1 := _member(w, r, -1, mid, used)
			var p2 := _member(w, r, Person.Sex.MALE if int(p1["sex"]) == Person.Sex.FEMALE else Person.Sex.FEMALE,
				mid + r.randf_range(-3.0, 3.0), used)
			p1["role"] = "child_of_elders"
			for m in [p1, p2]:
				if not m.has("role"):
					m["role"] = "parent"
				m["hh"] = 1
				members.append(m)
			for k in r.randi_range(1, 2):
				var kid := _member(w, r, -1, clampf(mid - r.randf_range(20.0, 30.0), 1.0, 14.0), used)
				kid["role"] = "child"
				kid["hh"] = 1
				members.append(kid)
	var g := {"id": w.new_id(), "town": town.id, "kind": kind, "family_name": family, "arrived_tick": w.tick,
		"expires_tick": w.tick + SimCatalog.bali("migration.settler_wait_hours", 24) * World.TICKS_PER_HOUR,
		"backstory_seed": r.randi() & 0x7FFFFFFF, "members": members}
	var list: Array = w.pending_settlers.get(town.id, [])
	list.append(g)
	w.pending_settlers[town.id] = list
	SimEvents.add(w, "settlers_waiting", town.id, "The %s %s ask to join %s" % [family, _kind_text(kind), town.name], [], [],
		{"group": g["id"], "kind": kind, "size": members.size()})
	if auto_accepts(w, town) and group_fits(w, town, g):
		accept(w, town, int(g["id"]))
	return g


static func _kind_text(kind: String) -> String:
	return {"single": "(a newcomer)", "couple": "(a couple)", "family": "family", "elders": "(an elderly couple)",
		"clan": "family, three generations strong"}.get(kind, "")


static func _member(w: World, r: RandomNumberGenerator, sex: int, age: float, used: Dictionary) -> Dictionary:
	if sex < 0:
		sex = Person.Sex.FEMALE if r.randf() < 0.5 else Person.Sex.MALE
	var names := SimCatalog.names("female" if sex == Person.Sex.FEMALE else "male")
	var first := str(names[r.randi_range(0, names.size() - 1)])
	for k in 8:
		if not used.has(first):
			break
		first = str(names[r.randi_range(0, names.size() - 1)])
	used[first] = true
	var temp := SimLife.random_temperament(r)
	return {"first_name": first, "sex": sex, "age": snappedf(age, 0.01), "temperament": temp,
		"traits": SimLife.traits_for(temp, SimPeople.stage_for_age(age)), "skills": SimLife.random_skills(r, age),
		"appearance_seed": r.randi() & 0x7FFFFFFF}


static func find_group(w: World, town_id: int, group_id: int) -> Dictionary:
	for g: Dictionary in w.pending_settlers.get(town_id, []):
		if int(g["id"]) == group_id:
			return g
	return {}


static func _remove_group(w: World, town_id: int, group_id: int) -> void:
	var keep: Array = []
	for g: Dictionary in w.pending_settlers.get(town_id, []):
		if int(g["id"]) != group_id:
			keep.append(g)
	w.pending_settlers[town_id] = keep


## Whether a waiting group finds homes now (a clan needs two).
static func group_fits(w: World, town: Town, g: Dictionary) -> bool:
	var sizes := {}
	for m: Dictionary in g["members"]:
		var k := int(m.get("hh", 0))
		sizes[k] = int(sizes.get(k, 0)) + 1
	if sizes.size() == 1:
		return SimTowns.free_home(w, town, int(sizes.values()[0])) != 0
	var loads := SimTowns.home_loads(w, town.id)
	var free: Array[int] = []
	for sid in SimTowns.index(w, town.id)["homes"]:
		var cap := SimHomes.capacity(w.structures[sid])
		var load: Vector2i = loads.get(sid, Vector2i.ZERO)
		if load.y < cap.y:
			free.append(cap.x - load.x)
	free.sort()
	var need: Array = sizes.values()
	need.sort()
	need.reverse()
	for n in need:
		var found := -1
		for i in free.size():
			if free[i] >= int(n):
				found = i
				break
		if found < 0:
			return false
		free.remove_at(found)
	return true


## Whether settlers for this town are accepted automatically.
static func auto_accepts(w: World, town: Town) -> bool:
	if town.founder_player != 0:
		return bool(w.auto_accept.get(town.founder_player, false))
	for pid in w.auto_accept:
		if bool(w.auto_accept[pid]):
			return true
	return false


## Accepts a waiting group: a household walks in from the entry point.
static func accept(w: World, town: Town, group_id: int) -> Household:
	var g := find_group(w, town.id, group_id)
	if g.is_empty():
		return null
	_remove_group(w, town.id, group_id)
	if str(g["kind"]) == "clan":
		return _accept_clan(w, town, g)
	var hh := SimPeople.create_household(w, town, str(g["family_name"]))
	hh.arrived_tick = w.tick
	hh.tent = true
	var entry := entry_point(w, town)
	var adults: Array[Person] = []
	var made: Array[int] = []
	for m: Dictionary in g["members"]:
		var age := float(m["age"])
		var p := _person_from_card(w, town, hh, m, g, entry)
		if p.stage >= Person.Stage.ADULT and adults.size() < 2 and str(g["kind"]) != "single":
			adults.append(p)
		made.append(p.id)
	if adults.size() == 2:
		adults[0].partner_id = adults[1].id
		adults[1].partner_id = adults[0].id
	for pid in made:
		var p: Person = w.people[pid]
		if p.stage < Person.Stage.ADULT and not adults.is_empty():
			var par := PackedInt32Array()
			for a in adults:
				par.append(a.id)
			p.parent_ids = par
	SimTowns.assign_homes(w, town)
	town.stats["settlers"] = int(town.stats.get("settlers", 0)) + made.size()
	SimEvents.add(w, "settlers_arrived", town.id, "The %s family settled in %s" % [hh.name, town.name], made, [hh.id],
		{"group": group_id, "kind": g["kind"]})
	return hh


## A person from a settler card (names, temperament, skills, looks).
static func _person_from_card(w: World, town: Town, hh: Household, m: Dictionary, g: Dictionary, entry: Vector2i) -> Person:
	var p := SimPeople.create(w, town, hh, int(m["sex"]), float(m["age"]), entry)
	p.first_name = str(m["first_name"])
	p.temperament = (m["temperament"] as Dictionary).duplicate()
	p.traits.assign(SimLife.traits_for(p.temperament, p.stage))
	p.skills = (m["skills"] as Dictionary).duplicate()
	p.appearance_seed = int(m["appearance_seed"])
	p.backstory_seed = int(g["backstory_seed"])
	p.camp_tile = SimSetup.camp_tile(w, town)
	p.activity = "Arriving in %s" % town.name
	SimEvents.remember(w, p, "We arrived in %s" % town.name)
	return p


## A three-generation family: two households linked by parent ids.
static func _accept_clan(w: World, town: Town, g: Dictionary) -> Household:
	var entry := entry_point(w, town)
	var homes: Array[Household] = [SimPeople.create_household(w, town, str(g["family_name"])),
		SimPeople.create_household(w, town, str(g["family_name"]))]
	var roles := {}
	var made: Array[int] = []
	for m: Dictionary in g["members"]:
		var hh: Household = homes[int(m.get("hh", 0))]
		var p := _person_from_card(w, town, hh, m, g, entry)
		var role := str(m.get("role", "child"))
		if not roles.has(role):
			roles[role] = []
		(roles[role] as Array).append(p)
		made.append(p.id)
	var elders: Array = roles.get("elder", [])
	var parents: Array = roles.get("child_of_elders", []) + roles.get("parent", [])
	for pair in [elders, parents]:
		if (pair as Array).size() == 2:
			(pair[0] as Person).partner_id = (pair[1] as Person).id
			(pair[1] as Person).partner_id = (pair[0] as Person).id
	var elder_ids := PackedInt32Array()
	for e in elders:
		elder_ids.append((e as Person).id)
	for c in roles.get("child_of_elders", []):
		(c as Person).parent_ids = elder_ids
	var parent_ids := PackedInt32Array()
	for p in parents:
		parent_ids.append((p as Person).id)
	for k in roles.get("child", []):
		(k as Person).parent_ids = parent_ids
	for hh in homes:
		hh.arrived_tick = w.tick
		hh.tent = true
	SimTowns.assign_homes(w, town)
	town.stats["settlers"] = int(town.stats.get("settlers", 0)) + made.size()
	SimEvents.add(w, "settlers_arrived", town.id, "The %s family, three generations strong, settled in %s" % [homes[1].name, town.name],
		made, [homes[0].id, homes[1].id], {"group": g["id"], "kind": "clan"})
	return homes[1]


static func decline(w: World, town: Town, group_id: int) -> void:
	var g := find_group(w, town.id, group_id)
	if g.is_empty():
		return
	_remove_group(w, town.id, group_id)
	SimEvents.add(w, "settlers_declined", town.id, "The %s family was turned away" % str(g["family_name"]), [], [], {"group": group_id})


# --- Emigration -------------------------------------------------------------

static func departed(w: World, hh: Household) -> bool:
	for mid in hh.member_ids:
		var m: Person = w.people.get(mid)
		if m != null and m.leaving:
			return true
	return false


static func _emigration(w: World, town: Town) -> void:
	var threshold := SimHooks.emigration_mood(w)
	for hid in World.sorted_ids(w.households):
		var hh: Household = w.households.get(hid)
		if hh == null or hh.town_id != town.id or departed(w, hh) or SimTowns.members(w, hh).is_empty():
			continue
		if hh.tent and hh.home_id == 0 and w.tick - hh.arrived_tick >= SimCatalog.bali("migration.tent_days", 2) * World.TICKS_PER_DAY:
			depart(w, hh, ["No home after days in a tent"])
			continue
		if hh.leaving_tick >= 0:
			if hh.mood >= threshold + SimCatalog.balf("migration.recover_margin", 5.0):
				hh.leaving_tick = -1
				hh.low_mood_days = 0
				hh.leave_reasons.clear()
				for m in SimTowns.members(w, hh):
					m.status_note = ""
				SimEvents.add(w, "emigration_cancelled", town.id, "The %s family decided to stay" % hh.name, [], [hh.id])
			continue
		if hh.mood < threshold:
			hh.low_mood_days += 1
			if hh.low_mood_days >= SimCatalog.bali("migration.emigration_days", 3):
				announce(w, hh)
		else:
			hh.low_mood_days = 0


## The household's top complaints (most negative happiness reasons).
static func complaints(w: World, hh: Household) -> Array[String]:
	var sums: Dictionary = {}
	for m in SimTowns.members(w, hh):
		for e in m.happiness_reasons:
			if float(e["value"]) < 0.0:
				var label := str(e["label"])
				sums[label] = float(sums.get(label, 0.0)) + float(e["value"])
	var labels: Array = sums.keys()
	labels.sort_custom(func(a: String, b: String) -> bool:
		return float(sums[a]) < float(sums[b]) if float(sums[a]) != float(sums[b]) else a < b)
	var out: Array[String] = []
	for l in labels:
		if out.size() < 3:
			out.append(str(l))
	return out


static func announce(w: World, hh: Household) -> void:
	hh.leaving_tick = w.tick + SimCatalog.bali("migration.grace_hours", 24) * World.TICKS_PER_HOUR
	hh.leave_reasons = complaints(w, hh)
	var why := ", ".join(hh.leave_reasons).to_lower() if not hh.leave_reasons.is_empty() else "unhappiness"
	for m in SimTowns.members(w, hh):
		m.status_note = "Will leave tomorrow: %s" % why
	SimEvents.add(w, "emigration_warning", hh.town_id, "The %s family will leave tomorrow (%s)" % [hh.name, why], [], [hh.id],
		{"reasons": hh.leave_reasons.duplicate(), "leaving_tick": hh.leaving_tick})


## The household packs up: home and jobs are freed, members walk out.
static func depart(w: World, hh: Household, reasons: Array) -> void:
	# ECON: a clearly better town on the road takes them in instead.
	if not hh.tent and SimTrade.try_move_instead_of_leaving(w, hh):
		return
	var town: Town = w.towns.get(hh.town_id)
	hh.home_id = 0
	hh.tent = false
	hh.leaving_tick = w.tick if hh.leaving_tick < 0 else hh.leaving_tick
	var ids: Array[int] = []
	for m in SimTowns.members(w, hh):
		SimPeople.abort_action(w, m)
		SimTowns.take_job(w, m, 0)
		m.profession = ""
		m.leaving = true
		m.status_note = "Leaving the valley"
		ids.append(m.id)
	SimSocial.end_feuds_of(w, hh.id)
	if town != null:
		town.stats["emigrated"] = int(town.stats.get("emigrated", 0)) + ids.size()
	var why := ", ".join(reasons).to_lower() if not reasons.is_empty() else "unhappiness"
	SimEvents.add(w, "left_town", hh.town_id, "The %s family left %s (%s)" % [hh.name, town.name if town != null else "", why], ids, [hh.id],
		{"reasons": reasons.duplicate()})


## A departing person reached the valley's edge: gone from the world.
static func despawn(w: World, p: Person) -> void:
	var hh: Household = w.households.get(p.household_id)
	if hh != null:
		var ids := hh.member_ids
		var k := ids.find(p.id)
		if k >= 0:
			ids.remove_at(k)
		hh.member_ids = ids
		if ids.is_empty():
			w.households.erase(hh.id)
	p.steps.clear()
	w.people.erase(p.id)
	w.mark_people_changed()


## Where newcomers walk in and leavers walk out: the old trail at the edge of
## the town's paths, else the territory edge toward the nearest map border.
static func entry_point(w: World, town: Town) -> Vector2i:
	var key := "entry_%d_%d" % [town.id, town.radius]
	if w.cache.has(key):
		return w.cache[key]
	var nav := SimNav.for_town(w, town.id)
	var region := nav.region
	var best := Vector2i(-1, -1)
	var best_d := 1 << 30
	for y in range(region.position.y, region.end.y):
		for x in range(region.position.x, region.end.x):
			if x != region.position.x and x != region.end.x - 1 and y != region.position.y and y != region.end.y - 1:
				continue
			if w.ground[w.index(x, y)] != World.Ground.ROAD_DIRT:
				continue
			var d := mini(mini(x, y), mini(w.size - 1 - x, w.size - 1 - y))
			if d < best_d:
				best_d = d
				best = Vector2i(x, y)
	if best.x < 0:
		var c := town.center
		var dirs: Array[Vector2i] = [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1)]
		var dist: Array[int] = [c.x, w.size - 1 - c.x, c.y, w.size - 1 - c.y]
		var k := dist.find(dist.min())
		best = c + dirs[k] * (town.radius + 6)
	best = nav.nearest_walkable(w, best, 8)
	w.cache[key] = best
	return best
