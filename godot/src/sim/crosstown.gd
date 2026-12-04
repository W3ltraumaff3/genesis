class_name SimCrossTown
extends RefCounted
## Families across towns (simulation.md §10a, economy.md §6b.3): linked
## towns, daily visits along the road where singles meet and court, and
## weddings that bring one partner over to the other town and bless both.
## Randomness from the "crosstown" stream.


static func cv(key: String, fallback: Variant) -> Variant:
	return SimEconData.get_value("economy.coop." + key, fallback)


## Two populated towns joined by a road of at most coop.link_max_route
## tiles (rival gods: same god or both borders open).
static func linked(w: World, a: Town, b: Town) -> bool:
	if a == null or b == null or a.id == b.id or a.population <= 0 or b.population <= 0:
		return false
	if w.mode == "rivals" and SimDeals.route_code(w, a, b) == "border_closed":
		return false
	var r := SimTrade.route(w, a, b)
	return bool(r["ok"]) and int(r["length"]) <= int(cv("link_max_route", 160))


static func linked_ids(w: World, a_id: int, b_id: int) -> bool:
	return linked(w, w.towns.get(a_id), w.towns.get(b_id))


## Towns linked to `town` (ascending ids).
static func neighbours(w: World, town: Town) -> Array[int]:
	var out: Array[int] = []
	for tid in World.sorted_ids(w.towns):
		if linked(w, town, w.towns[tid]):
			out.append(tid)
	return out


# --- Visits --------------------------------------------------------------------------

## Visits of every pair of linked towns at once (tests, old saves' first day).
static func daily(w: World) -> void:
	if w.towns.size() < 2:
		return
	var ids := World.sorted_ids(w.towns)
	for i in ids.size():
		for j in range(i + 1, ids.size()):
			visit(w, w.towns[ids[i]], w.towns[ids[j]])


## One day's visits between two towns, if linked: singles meet (market days
## and festivals bring more), and a few other adults make friends.
static func visit(w: World, a: Town, b: Town) -> void:
	if not linked(w, a, b):
		return
	var r := w.rng.stream("crosstown")
	var hours := float(cv("visits.hours", 3.0))
	var n := int(cv("visits.per_day", 1))
	if _has_market(w, a) and _has_market(w, b):
		n += int(cv("visits.market", 1))
	if _festival_recent(w, a) or _festival_recent(w, b):
		n += int(cv("visits.festival", 3))
	for k in n:
		var p := _pick_single(w, a, r)
		if p == null:
			break
		var q := _partner_for(w, p, b, r)
		if q == null:
			continue
		SimSocial._contact(w, a, p, q, hours, "v", false, r)
	for k in int(cv("visits.friends", 1)):
		var x := _pick_adult(w, a, r)
		var y := _pick_adult(w, b, r)
		if x != null and y != null:
			SimSocial._contact(w, a, x, y, hours, "v", false, r)


static func _has_market(w: World, town: Town) -> bool:
	for sid in SimTowns.index(w, town.id)["all"]:
		var s: Structure = w.structures[sid]
		if s.type == "market" and s.state == Structure.State.DONE:
			return true
	return false


static func _festival_recent(w: World, town: Town) -> bool:
	return town.festival_until > w.tick - World.TICKS_PER_DAY


static func _singles(w: World, town: Town) -> Array[Person]:
	var out: Array[Person] = []
	for pid in SimTowns.residents(w, town.id):
		var p: Person = w.people[pid]
		if SimSocial.can_court(w, p):
			out.append(p)
	return out


static func _pick_single(w: World, town: Town, r: RandomNumberGenerator) -> Person:
	var list := _singles(w, town)
	return null if list.is_empty() else list[r.randi_range(0, list.size() - 1)]


static func _pick_adult(w: World, town: Town, r: RandomNumberGenerator) -> Person:
	var list: Array[Person] = []
	for pid in SimTowns.residents(w, town.id):
		var p: Person = w.people[pid]
		if p.alive and not p.leaving and p.stage >= Person.Stage.ADULT:
			list.append(p)
	return null if list.is_empty() else list[r.randi_range(0, list.size() - 1)]


## A single of `town` for `p`: their crush there again (chance visits.again), else anyone free.
static func _partner_for(w: World, p: Person, town: Town, r: RandomNumberGenerator) -> Person:
	var list: Array[Person] = []
	for q in _singles(w, town):
		if not SimSocial.are_kin(p, q):
			list.append(q)
	if list.is_empty():
		return null
	var best: Person = null
	var best_a := SimCatalog.balf("social.crush_affection", 25.0)
	for q in list:
		var aff := SimSocial.affection(p, q.id)
		if aff >= best_a:
			best_a = aff
			best = q
	if best != null and r.randf() < float(cv("visits.again", 0.6)):
		return best
	return list[r.randi_range(0, list.size() - 1)]


# --- Weddings across towns ---------------------------------------------------------------

## Where a cross-town couple can settle in `town`: { ok, host: Household or
## null, movers: [Person], score }; `local` lives in `town`.
static func _plan(w: World, town: Town, local: Person, other: Person) -> Dictionary:
	var out := {"ok": false, "host": null, "movers": [], "score": 0.0}
	var m_other := SimSocial._movers(w, other)
	if SimSocial._independent(w, local):
		var hh: Household = w.households[local.household_id]
		if SimSocial._room(w, hh.home_id, m_other.size()):
			out = {"ok": true, "host": hh, "movers": m_other, "score": 20.0}
	if not bool(out["ok"]):
		var both := SimSocial._movers(w, local)
		both.append_array(m_other)
		if SimTowns.free_home(w, town, both.size()) != 0:
			out = {"ok": true, "host": null, "movers": both, "score": 0.0}
	if bool(out["ok"]):
		out["score"] = float(out["score"]) + SimTrade.desirability(w, town)
	return out


## Marries p and q who live in two linked towns; the couple settles where
## there is room and the better prospects. Returns true when they married.
static func try_marry(w: World, p: Person, q: Person) -> bool:
	var tp: Town = w.towns.get(p.town_id)
	var tq: Town = w.towns.get(q.town_id)
	if tp == null or tq == null:
		return false
	var plan_p := _plan(w, tp, p, q)
	var plan_q := _plan(w, tq, q, p)
	var town: Town = null
	var plan := {}
	if bool(plan_p["ok"]) and (not bool(plan_q["ok"]) or float(plan_p["score"]) > float(plan_q["score"])
			or (is_equal_approx(float(plan_p["score"]), float(plan_q["score"])) and tp.id < tq.id)):
		town = tp
		plan = plan_p
	elif bool(plan_q["ok"]):
		town = tq
		plan = plan_q
	if town == null:
		_delay(w, p, q, tp)
		return false
	var from: Town = tq if town == tp else tp
	var p_town := tp.name
	var q_town := tq.name
	var host: Household = plan["host"]
	var movers: Array = plan["movers"]
	if host == null:
		host = SimPeople.create_household(w, town, q.family_name if q.sex == Person.Sex.MALE else p.family_name)
		host.home_id = SimTowns.free_home(w, town, movers.size())
	for m: Person in movers:
		if m.town_id != town.id:
			move_person(w, m, town)
		if m.household_id != host.id:
			SimLife.move_person(w, m, host)
	_wed(w, p, q, town, host)
	_bless(w, p, q, from, town, "%s of %s married %s of %s; they make their home in %s" % [SimEvents.full_name(p), p_town,
		SimEvents.full_name(q), q_town, town.name])
	SimTowns.assign_homes(w, town)
	SimTowns.hourly(w, from)
	SimTowns.hourly(w, town)
	return true


static func _delay(w: World, p: Person, q: Person, town: Town) -> void:
	var note := "Waiting for a home with room to marry %s"
	p.status_note = note % q.first_name
	q.status_note = note % p.first_name
	var rp := SimSocial.rel(p, q.id)
	var gap := SimCatalog.bali("social.wedding_delay_notice_days", 3) * World.TICKS_PER_DAY
	if w.tick - int(rp.get("delay_tick", -1000000)) >= gap:
		rp["delay_tick"] = w.tick
		SimEvents.add(w, "wedding_delayed", town.id, "%s and %s want to marry, but neither town has a home with room" % [p.first_name,
			q.first_name], [p.id, q.id], [p.household_id, q.household_id], {"reason": "housing"})


## The wedding itself (the same rules as SimSocial.try_marry).
static func _wed(w: World, p: Person, q: Person, town: Town, host: Household) -> void:
	p.partner_id = q.id
	q.partner_id = p.id
	p.status_note = ""
	q.status_note = ""
	SimSocial.rel(p, q.id)["courtship"] = 0
	SimSocial.rel(q, p.id)["courtship"] = 0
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


## Both towns are blessed by a wedding between them.
static func _bless(w: World, p: Person, q: Person, from: Town, to: Town, text: String) -> void:
	var until := w.tick + int(cv("wedding.days", 2)) * World.TICKS_PER_DAY
	var mood := float(cv("wedding.mood", 6.0))
	var faith := float(cv("wedding.faith", 20.0))
	var gods: Array[int] = []
	for t: Town in [from, to]:
		for pid in SimTowns.residents(w, t.id):
			SimEvents.mood(w.people[pid], "A wedding between our towns", mood, until)
		for g in SimDeals.gods_of(t):
			if not gods.has(g):
				gods.append(g)
	gods.sort()
	for g in gods:
		SimFaith.add_reward(w, g, faith)
	from.stats["cross_town_weddings"] = int(from.stats.get("cross_town_weddings", 0)) + 1
	to.stats["cross_town_weddings"] = int(to.stats.get("cross_town_weddings", 0)) + 1
	SimEvents.add(w, "cross_town_wedding", to.id, text, [p.id, q.id], [p.household_id], {"from": from.id, "to": to.id})


## Moves one person to another town: job given up (builders stay builders),
## a camp tile at the new town, walking plans dropped.
static func move_person(w: World, p: Person, to: Town) -> void:
	SimPeople.abort_action(w, p)
	var builder := p.profession == "builder" or p.profession == "hauler"
	SimTowns.take_job(w, p, 0)
	p.profession = "builder" if builder else ""
	p.town_id = to.id
	var t := SimSetup.camp_tile(w, to)
	p.pos = Vector2(t)
	p.prev_pos = p.pos
	p.camp_tile = t
	p.target_id = 0
	p.leaving = false
	SimEvents.remember(w, p, "I moved to %s" % to.name)
	w.mark_people_changed()
