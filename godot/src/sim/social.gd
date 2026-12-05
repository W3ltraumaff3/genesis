class_name SimSocial
extends RefCounted
## Social life (plan §4.2, §4.4): relationships from contact, courtship and
## marriage, feuds between households, insults, gossip, desperate theft and
## festivals. Contacts are evaluated hourly per town in groups of people
## sharing a workplace, site, social spot or home; the "social" stream
## supplies randomness.


# --- Relations ----------------------------------------------------------------

## The (created on demand) relation of `p` toward `other_id`.
static func rel(p: Person, other_id: int) -> Dictionary:
	var r: Dictionary = p.relations.get(other_id, {})
	if r.is_empty():
		r = {"affection": 0.0, "trust": 0.0, "respect": 0.0, "resentment": 0.0, "courtship": 0}
		p.relations[other_id] = r
	return r


static func affection(p: Person, other_id: int) -> float:
	return float((p.relations.get(other_id, {}) as Dictionary).get("affection", 0.0))


static func is_friend(p: Person, other_id: int) -> bool:
	return affection(p, other_id) >= SimCatalog.balf("social.friend_affection", 60.0)


static func is_rival(p: Person, other_id: int) -> bool:
	var r: Dictionary = p.relations.get(other_id, {})
	return float(r.get("resentment", 0.0)) >= SimCatalog.balf("social.rival_resentment", 50.0) \
		and float(r.get("affection", 0.0)) < SimCatalog.balf("social.rival_affection", 20.0)


static func are_kin(a: Person, b: Person) -> bool:
	if a.parent_ids.has(b.id) or b.parent_ids.has(a.id):
		return true
	for par in a.parent_ids:
		if b.parent_ids.has(par):
			return true
	return false


## Free to court: an unmarried adult of marrying age staying in the valley.
static func can_court(w: World, p: Person) -> bool:
	if not p.alive or p.leaving or p.partner_id != 0 or p.stage != Person.Stage.ADULT:
		return false
	var age := SimPeople.age_years(w, p)
	return age >= SimCatalog.balf("social.marry_min_age", 18) and age <= SimCatalog.balf("social.marry_max_age", 60)


## The eligible single `p` likes most (affection >= social.crush_affection), or null.
static func crush_of(w: World, p: Person) -> Person:
	if not can_court(w, p):
		return null
	var best: Person = null
	var best_a := SimCatalog.balf("social.crush_affection", 25.0)
	var keys: Array = p.relations.keys()
	keys.sort()
	for oid in keys:
		var a := float((p.relations[oid] as Dictionary).get("affection", 0.0))
		if a < best_a:
			continue
		var q: Person = w.people.get(oid)
		if q != null and q.town_id == p.town_id and can_court(w, q) and not are_kin(p, q):
			best = q
			best_a = a
	return best


# --- Hourly -----------------------------------------------------------------

## Where a person is "together with others" right now, or "" (walking, asleep).
static func _context(p: Person) -> String:
	if not p.alive or p.timer <= 0 or p.leaving:
		return ""
	match p.action:
		"work":
			return "w%d" % p.target_id
		"build", "haul":
			return "b%d" % p.target_id
		"socialize", "play", "pray", "rest":
			return "s%d_%d" % [int(p.pos.x) / 4, int(p.pos.y) / 4]
		"festival":
			return "f%d_%d" % [int(p.pos.x) / 6, int(p.pos.y) / 6]
		"eat", "stock_pantry", "idle":
			if p.inside != 0:
				return "h%d" % p.inside
	return ""


static func hourly(w: World, town: Town) -> void:
	var r := w.rng.stream("social")
	var groups: Dictionary = {}
	for pid in SimTowns.residents(w, town.id):
		var p: Person = w.people[pid]
		if p.stage == Person.Stage.BABY:
			continue
		var key := _context(p)
		if key.is_empty():
			continue
		if not groups.has(key):
			groups[key] = []
		(groups[key] as Array).append(pid)
	var keys: Array = groups.keys()
	keys.sort()
	var cap := SimCatalog.bali("social.group_cap", 6)
	var hubs: Array = SimTowns.index(w, town.id)["social"]
	for key in keys:
		var ids: Array = groups[key]
		if ids.size() < 2:
			continue
		var kind := str(key).substr(0, 1)
		var weight := SimCatalog.balf("social.social_weight", 2.0)
		match kind:
			"w":
				weight = SimCatalog.balf("social.work_weight", 1.0)
			"b":
				weight = SimCatalog.balf("social.site_weight", 0.8)
			"h":
				weight = SimCatalog.balf("social.home_weight", 0.6)
			"f":
				weight = SimCatalog.balf("social.festival_weight", 2.5)
		var pick := ids
		if ids.size() > cap:
			var start := SimRng.hash_ints(w.tick, str(key).hash()) % ids.size()
			pick = []
			for k in cap:
				pick.append(ids[(start + k) % ids.size()])
		var gossip_here := (kind == "s" or kind == "f") and _near_hub(w, hubs, w.people[pick[0]] as Person)
		for i in pick.size():
			for j in range(i + 1, pick.size()):
				_contact(w, town, w.people[pick[i]], w.people[pick[j]], weight, kind, gossip_here, r)
	_crime(w, town, r)
	_decay_slice(w, town)


static func _near_hub(w: World, hubs: Array, p: Person) -> bool:
	for sid in hubs:
		var s: Structure = w.structures[sid]
		if Vector2(s.entrance).distance_squared_to(p.pos) <= 64.0:
			return true
	return false


## One hour together: affection, trust, respect, resentment; courtship;
## insults and gossip in company; rivals at work.
static func _contact(w: World, town: Town, a: Person, b: Person, weight: float, kind: String, gossip: bool,
		r: RandomNumberGenerator) -> void:
	var ta := a.temperament
	var tb := b.temperament
	var c := 1.0 - (absf(float(ta.get("sociable", 50)) - float(tb.get("sociable", 50)))
		+ absf(float(ta.get("temper", 50)) - float(tb.get("temper", 50)))
		+ 0.5 * absf(float(ta.get("pious", 50)) - float(tb.get("pious", 50)))) / 250.0
	var base := SimCatalog.balf("social.contact_base", 1.2)
	var courting := can_court(w, a) and can_court(w, b) and not are_kin(a, b)
	var court_aff := SimCatalog.balf("social.court_affection", 45.0)
	var spark := SimCatalog.balf("social.spark", 1.2)
	var spark_c := SimCatalog.balf("social.spark_compatibility", 0.6)
	for pair: Array in [[a, b], [b, a]]:
		var x: Person = pair[0]
		var y: Person = pair[1]
		var rx := rel(x, y.id)
		var kind_y := float(y.temperament.get("kind", 50)) / 100.0
		var d_aff := weight * base * (c * 1.6 + kind_y - 1.0) + r.randf_range(-0.4, 0.4)
		if courting and c >= spark_c:
			d_aff += weight * spark   # two compatible singles: a spark
		if courting:
			d_aff += weight * SimLifeGoals.court_bonus(x)   # they dream of marrying
		rx["affection"] = snappedf(clampf(float(rx["affection"]) + d_aff, -100.0, 100.0), 0.1)
		rx["trust"] = snappedf(clampf(float(rx["trust"]) + weight * 0.3 * c, 0.0, 100.0), 0.1)
		rx["respect"] = snappedf(clampf(float(rx["respect"]) + weight * 0.25 * float(y.temperament.get("diligent", 50)) / 100.0, 0.0, 100.0), 0.1)
		var temper_x := float(x.temperament.get("temper", 50)) / 100.0
		rx["resentment"] = snappedf(clampf(float(rx["resentment"]) + weight * maxf(0.0, temper_x - c) * 0.8 - 0.1, 0.0, 100.0), 0.1)
	if courting and affection(a, b.id) >= court_aff and affection(b, a.id) >= court_aff:
		# Courtship points: an hour together counts more in company than at work.
		var pts := maxi(1, int(ceil(weight)))
		rel(a, b.id)["courtship"] = int(rel(a, b.id)["courtship"]) + pts
		rel(b, a.id)["courtship"] = int(rel(b, a.id)["courtship"]) + pts
	if kind == "w":
		var until := w.tick + 90
		if is_rival(a, b.id):
			SimEvents.mood(a, "Works with a rival", SimCatalog.balf("social.rival_work_mood", -6.0), until)
		if is_rival(b, a.id):
			SimEvents.mood(b, "Works with a rival", SimCatalog.balf("social.rival_work_mood", -6.0), until)
	if kind == "s" or kind == "f":
		_maybe_insult(w, town, a, b, r)
		if gossip:
			_gossip(a, b)
			_gossip(b, a)


static func _maybe_insult(w: World, town: Town, a: Person, b: Person, r: RandomNumberGenerator) -> void:
	var limit := SimCatalog.balf("social.insult_resentment", 60.0)
	var x := a
	var y := b
	if float(rel(a, b.id)["resentment"]) < limit:
		x = b
		y = a
		if float(rel(b, a.id)["resentment"]) < limit:
			return
	if r.randf() >= SimCatalog.balf("social.insult_chance", 0.25):
		return
	for pair: Array in [[x, y], [y, x]]:
		var rp := rel(pair[0], (pair[1] as Person).id)
		rp["affection"] = clampf(float(rp["affection"]) - 8.0, -100.0, 100.0)
		rp["resentment"] = clampf(float(rp["resentment"]) + 8.0, 0.0, 100.0)
	SimEvents.add(w, "insult", town.id, "%s insulted %s" % [SimEvents.full_name(x), SimEvents.full_name(y)], [x.id, y.id],
		[x.household_id, y.household_id])
	SimEvents.remember(w, y, "%s insulted me" % x.first_name)
	if x.household_id != y.household_id and r.randf() < SimCatalog.balf("social.insult_feud_chance", 0.5):
		start_feud(w, x.household_id, y.household_id, "insult")


## The speaker pulls the listener's opinion of someone toward their own.
static func _gossip(speaker: Person, listener: Person) -> void:
	var best_id := 0
	var best := 0.0
	var keys: Array = speaker.relations.keys()
	keys.sort()
	for oid in keys:
		if oid == listener.id:
			continue
		var a := absf(float((speaker.relations[oid] as Dictionary).get("affection", 0.0)))
		if a > best:
			best = a
			best_id = oid
	if best_id == 0 or best < 20.0:
		return
	var lr := rel(listener, best_id)
	var said := float((speaker.relations[best_id] as Dictionary)["affection"])
	lr["affection"] = snappedf(float(lr["affection"]) + (said - float(lr["affection"])) * SimCatalog.balf("social.gossip", 0.1), 0.1)


## Desperate, starving people steal food from a neighbour's pantry.
static func _crime(w: World, town: Town, r: RandomNumberGenerator) -> void:
	if SimTowns.stock(town, "food") > 0:
		return
	var limit := SimCatalog.balf("social.crime_hunger", 15.0)
	for pid in SimTowns.residents(w, town.id):
		var p: Person = w.people[pid]
		if p.stage < Person.Stage.TEEN or float(p.needs["hunger"]) >= limit or p.leaving:
			continue
		var own: Household = w.households.get(p.household_id)
		if own != null and int(own.pantry.get("food", 0)) > 0:
			continue
		if r.randf() >= SimCatalog.balf("social.crime_chance_per_hour", 0.3):
			continue
		var victims: Array[int] = []
		for hid in World.sorted_ids(w.households):
			var hh: Household = w.households[hid]
			if hh.town_id == town.id and hid != p.household_id and int(hh.pantry.get("food", 0)) > 0:
				victims.append(hid)
		if victims.is_empty():
			return
		var victim: Household = w.households[victims[r.randi_range(0, victims.size() - 1)]]
		var took := mini(int(victim.pantry["food"]), SimCatalog.bali("social.theft_amount", 3))
		victim.pantry["food"] = int(victim.pantry["food"]) - took
		p.needs["hunger"] = minf(100.0, float(p.needs["hunger"]) + SimCatalog.balf("meal.hunger", 38.0) * float(mini(took, 2)))
		town.stats["crimes"] = int(town.stats.get("crimes", 0)) + 1
		SimEvents.add(w, "crime", town.id, "%s, starving, stole %d food from the %s family" % [SimEvents.full_name(p), took, victim.name],
			[p.id], [p.household_id, victim.id], {"good": "food", "amount": took})
		SimEvents.remember(w, p, "Hunger made me steal from the %s family" % victim.name)
		for mid in victim.member_ids:
			var m: Person = w.people.get(mid)
			if m == null or not m.alive:
				continue
			var rm := rel(m, p.id)
			rm["resentment"] = clampf(float(rm["resentment"]) + 25.0, 0.0, 100.0)
			rm["trust"] = clampf(float(rm["trust"]) - 20.0, 0.0, 100.0)
			SimEvents.mood(m, "Robbed", -6.0, w.tick + World.TICKS_PER_DAY)
			SimEvents.remember(w, m, "%s stole our food" % p.first_name)
		if r.randf() < SimCatalog.balf("social.theft_feud_chance", 0.5):
			start_feud(w, p.household_id, victim.id, "theft")


# --- Daily ------------------------------------------------------------------

## All daily social rules at once (tests, tools); the tick loop spreads them
## (weddings in the afternoon, Sim.WEDDING_SLOTS; feuds cool at Sim.FEUD_MINUTE).
static func daily(w: World) -> void:
	for k in Sim.WEDDING_SLOTS:
		weddings_slice(w, k, Sim.WEDDING_SLOTS)
	feuds_daily(w)


static func weddings_slice(w: World, slice: int, slices: int) -> void:
	_weddings(w, w.rng.stream("social"), slice, slices)


## Relationship decay and pruning, spread over the day: each hour handles the
## residents whose id falls in that hour's slice (once per person per day).
static func _decay_slice(w: World, town: Town) -> void:
	var slice := (w.tick / World.TICKS_PER_HOUR) % 24
	var ids := PackedInt32Array()
	for pid in SimTowns.residents(w, town.id):
		if pid % 24 == slice:
			ids.append(pid)
	decay(w, ids)


static func decay(w: World, ids: PackedInt32Array) -> void:
	var decay_v := SimCatalog.balf("social.decay_per_day", 1.0)
	var cap := SimCatalog.bali("social.max_relations", 20)
	for pid in ids:
		var p: Person = w.people[pid]
		if not p.alive or p.relations.is_empty():
			continue
		var keys: Array = p.relations.keys()
		keys.sort()
		var scored: Array = []
		for oid in keys:
			var other: Person = w.people.get(oid)
			if other == null or not other.alive:
				p.relations.erase(oid)
				continue
			var rr: Dictionary = p.relations[oid]
			var a := float(rr["affection"])
			rr["affection"] = snappedf(a - signf(a) * minf(absf(a), decay_v), 0.1)
			rr["resentment"] = snappedf(maxf(0.0, float(rr["resentment"]) - decay_v * 0.5), 0.1)
			var strength := absf(float(rr["affection"])) + float(rr["resentment"]) + float(rr["trust"]) * 0.3
			if strength < 1.0 and int(rr["courtship"]) == 0:
				p.relations.erase(oid)
			else:
				scored.append([strength, oid])
		if scored.size() > cap:
			scored.sort_custom(func(x: Array, y: Array) -> bool: return x[0] < y[0] if x[0] != y[0] else int(x[1]) < int(y[1]))
			for k in scored.size() - cap:
				p.relations.erase(scored[k][1])
		# Broken courtship: affection fell while courting.
		for oid in p.relations.keys():
			var rr: Dictionary = p.relations[oid]
			if int(rr["courtship"]) > 4 and float(rr["affection"]) < 30.0:
				rr["courtship"] = 0
				var other: Person = w.people.get(oid)
				if other != null:
					# Read by SimPrayers.person_state (heartbreak prayers).
					SimEvents.remember(w, p, "My courtship with %s ended" % other.first_name)
				if other != null and other.household_id != p.household_id and r_chance(w, p.id, oid) < 0.5:
					start_feud(w, p.household_id, other.household_id, "broken_promise")


## Deterministic per pair and day, without consuming a stream.
static func r_chance(w: World, a: int, b: int) -> float:
	return SimRng.hash01(a, b, w.day())


static func _weddings(w: World, _r: RandomNumberGenerator, slice: int = 0, slices: int = 1) -> void:
	var hours := SimCatalog.bali("social.marry_courtship_hours", 16)
	var need := SimCatalog.balf("social.marry_affection", 70.0)
	for pid in Sim.slot_ids(w, w.people, slice, slices):
		var p: Person = w.people.get(pid)
		if p == null or not can_court(w, p):
			continue
		var best_id := 0
		var best_c := 0
		var keys: Array = p.relations.keys()
		keys.sort()
		for oid in keys:
			var rr: Dictionary = p.relations[oid]
			if int(rr["courtship"]) >= hours and float(rr["affection"]) >= need and int(rr["courtship"]) > best_c:
				best_c = int(rr["courtship"])
				best_id = oid
		if best_id == 0 or best_id < pid:
			continue   # each pair is handled once, from the lower id
		var q: Person = w.people.get(best_id)
		if q == null or not can_court(w, q) or are_kin(p, q) or affection(q, p.id) < need:
			continue
		if q.town_id == p.town_id:
			try_marry(w, p, q)
		elif SimCrossTown.linked_ids(w, p.town_id, q.town_id):
			SimCrossTown.try_marry(w, p, q)   # a partner from a linked town (simulation.md §10a)


## A household member who lives without parents in a home of their own.
static func _independent(w: World, x: Person) -> bool:
	var hh: Household = w.households.get(x.household_id)
	if hh == null or hh.home_id == 0:
		return false
	for par in x.parent_ids:
		if hh.member_ids.has(par):
			return false
	return true


## Who moves with x: x and x's children if nobody else lives there, else x.
static func _movers(w: World, x: Person) -> Array[Person]:
	var hh: Household = w.households.get(x.household_id)
	var out: Array[Person] = [x]
	if hh == null:
		return out
	var others: Array[Person] = []
	for m in SimTowns.members(w, hh):
		if m.id == x.id:
			continue
		if m.parent_ids.has(x.id) and m.partner_id == 0 and m.stage < Person.Stage.ADULT:
			others.append(m)
		else:
			return out
	out.append_array(others)
	return out


static func _room(w: World, home_id: int, extra: int) -> bool:
	var s: Structure = w.structures.get(home_id)
	if s == null:
		return false
	return SimTowns.home_load(w, home_id).x + extra <= SimHomes.beds(s)


## Marries p and q if a home has room; otherwise a readable delay.
static func try_marry(w: World, p: Person, q: Person) -> bool:
	var town: Town = w.towns[p.town_id]
	var host: Household = null
	var movers: Array[Person] = []
	for pair: Array in [[p, q], [q, p]]:
		var a: Person = pair[0]
		var b: Person = pair[1]
		if host == null and _independent(w, a):
			var m := _movers(w, b)
			var hh_a: Household = w.households[a.household_id]
			if hh_a.id == b.household_id or _room(w, hh_a.home_id, m.size()):
				host = hh_a
				movers = m
	if host == null:
		var m := _movers(w, p)
		m.append_array(_movers(w, q))
		var home := SimTowns.free_home(w, town, m.size())
		if home != 0:
			host = SimPeople.create_household(w, town, q.family_name if q.sex == Person.Sex.MALE else p.family_name)
			host.home_id = home
			movers = m
	if host == null:
		var note := "Waiting for a home with room to marry %s"
		p.status_note = note % q.first_name
		q.status_note = note % p.first_name
		var rp := rel(p, q.id)
		var gap := SimCatalog.bali("social.wedding_delay_notice_days", 3) * World.TICKS_PER_DAY
		if w.tick - int(rp.get("delay_tick", -1000000)) >= gap:
			rp["delay_tick"] = w.tick
			SimEvents.add(w, "wedding_delayed", town.id, "%s and %s want to marry, but no home has room" % [p.first_name, q.first_name],
				[p.id, q.id], [p.household_id, q.household_id], {"reason": "housing"})
		return false
	for m in movers:
		if m.household_id != host.id:
			SimLife.move_person(w, m, host)
	p.partner_id = q.id
	q.partner_id = p.id
	p.status_note = ""
	q.status_note = ""
	rel(p, q.id)["courtship"] = 0
	rel(q, p.id)["courtship"] = 0
	var until := w.tick + SimCatalog.bali("life.wedding_joy_days", 3) * World.TICKS_PER_DAY
	for x in [p, q]:
		SimEvents.mood(x, "Just married", SimCatalog.balf("life.wedding_joy", 15.0), until)
	SimEvents.remember(w, p, "I married %s" % SimEvents.full_name(q))
	SimEvents.remember(w, q, "I married %s" % SimEvents.full_name(p))
	for kid in SimLife.relatives(w, p) + SimLife.relatives(w, q):
		var k: Person = w.people[kid]
		if k.id != p.id and k.id != q.id:
			SimEvents.mood(k, "A wedding in the family", 5.0, until)
	town.stats["weddings"] = int(town.stats.get("weddings", 0)) + 1
	SimEvents.add(w, "wedding", town.id, "%s and %s were married" % [SimEvents.full_name(p), SimEvents.full_name(q)],
		[p.id, q.id], [host.id])
	SimTowns.assign_homes(w, town)
	return true


# --- Feuds ------------------------------------------------------------------

static func feud_between(w: World, a: int, b: int) -> Dictionary:
	for f in w.feuds:
		if (int(f["a"]) == a and int(f["b"]) == b) or (int(f["a"]) == b and int(f["b"]) == a):
			return f
	return {}


static func start_feud(w: World, a: int, b: int, cause: String) -> void:
	if a == b or a == 0 or b == 0 or not w.households.has(a) or not w.households.has(b):
		return
	var f := feud_between(w, a, b)
	var heat := SimCatalog.balf("social.feud_start_heat", 60.0)
	if not f.is_empty():
		f["heat"] = minf(100.0, float(f["heat"]) + heat * 0.5)
		return
	var ha: Household = w.households[a]
	var hb: Household = w.households[b]
	w.feuds.append({"id": w.new_id(), "a": mini(a, b), "b": maxi(a, b), "cause": cause, "started": w.tick, "heat": heat,
		"town": ha.town_id})
	var why := {"theft": "a theft", "insult": "an insult", "broken_promise": "a broken promise"}
	SimEvents.add(w, "feud_started", ha.town_id, "The %s and %s families are feuding over %s" % [ha.name, hb.name, str(why.get(cause, cause))],
		[], [a, b], {"cause": cause})


static func end_feuds_of(w: World, hh_id: int) -> void:
	var keep: Array[Dictionary] = []
	for f in w.feuds:
		if int(f["a"]) != hh_id and int(f["b"]) != hh_id:
			keep.append(f)
	w.feuds = keep


static func feuds_daily(w: World) -> void:
	var keep: Array[Dictionary] = []
	var decay := SimCatalog.balf("social.feud_decay_per_day", 4.0)
	for f in w.feuds:
		f["heat"] = float(f["heat"]) - decay
		var ha: Household = w.households.get(int(f["a"]))
		var hb: Household = w.households.get(int(f["b"]))
		if ha == null or hb == null:
			continue
		if float(f["heat"]) <= 0.0:
			SimEvents.add(w, "feud_ended", ha.town_id, "The %s and %s families made peace" % [ha.name, hb.name], [], [ha.id, hb.id])
			continue
		keep.append(f)
		var until := w.tick + World.TICKS_PER_DAY + 60
		for pair: Array in [[ha, hb], [hb, ha]]:
			var own: Household = pair[0]
			var other: Household = pair[1]
			for mid in own.member_ids:
				var m: Person = w.people.get(mid)
				if m != null and m.alive:
					SimEvents.mood(m, "Feud with the %s family" % other.name, SimCatalog.balf("social.feud_mood", -5.0), until)
	w.feuds = keep


## Feuds a household is part of.
static func feuds_of(w: World, hh_id: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for f in w.feuds:
		if int(f["a"]) == hh_id or int(f["b"]) == hh_id:
			out.append(f)
	return out


# --- Festivals ----------------------------------------------------------------

static func festival_spot(w: World, town: Town) -> Vector2i:
	var hubs: Array = SimTowns.index(w, town.id)["social"]
	for sid in hubs:
		var s: Structure = w.structures[sid]
		if s.type == "market":
			return s.entrance
	if not hubs.is_empty():
		return (w.structures[hubs[0]] as Structure).entrance
	return town.center


## Cost of a festival now: { food, coins }.
static func festival_cost(w: World, town: Town) -> Dictionary:
	var k := clampf(1.0 + SimProgress.effect(w, town, "festival_cost"), 0.0, 2.0)
	return {"food": roundi(float(SimCatalog.bali("festival.food_per_person", 2) * SimTowns.residents(w, town.id).size()) * k),
		"coins": roundi(float(SimCatalog.bali("festival.coins", 10)) * k)}


static func hold_festival(w: World, town: Town) -> void:
	var cost := festival_cost(w, town)
	SimTowns.take_stock(town, "food", int(cost["food"]), "festival")
	town.treasury -= int(cost["coins"])
	town.festival_until = w.tick + SimCatalog.bali("festival.hours", 6) * World.TICKS_PER_HOUR
	town.last_festival_tick = w.tick
	var cool := SimCatalog.balf("festival.feud_cooling", 30.0)
	for f in w.feuds:
		if int(f["town"]) == town.id:
			f["heat"] = float(f["heat"]) - cool
	var until := town.festival_until + 12 * World.TICKS_PER_HOUR
	for pid in SimTowns.residents(w, town.id):
		var p: Person = w.people[pid]
		SimEvents.mood(p, "Festival!", SimCatalog.balf("festival.joy", 10.0) * (1.0 + SimProgress.effect(w, town, "festival_joy")), until)
		if p.stage >= Person.Stage.CHILD:
			SimEvents.remember(w, p, "We held a festival in %s" % town.name)
		# Drop small errands so people can join.
		if p.action == "wander" or p.action == "rest" or p.action == "socialize":
			SimPeople.abort_action(w, p)
	town.stats["festivals"] = int(town.stats.get("festivals", 0)) + 1
	SimEvents.add(w, "festival", town.id, "%s holds a festival" % town.name, [], [], cost)
