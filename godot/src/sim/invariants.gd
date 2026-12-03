class_name SimInvariants
extends RefCounted
## World invariants for soak tests and tools: returns readable violations
## (empty = healthy). Bookkeeping must never go negative, people belong to
## exactly one household, homes and workplaces stay within capacity, logs
## stay bounded, structures match the occupancy grid.


static func check(w: World) -> Array[String]:
	var out: Array[String] = []
	var in_household := {}
	for hid in World.sorted_ids(w.households):
		var hh: Household = w.households[hid]
		for pid in hh.member_ids:
			if in_household.has(pid):
				out.append("person %d in two households" % [pid])
			in_household[pid] = hid
		for g in hh.pantry:
			if int(hh.pantry[g]) < 0:
				out.append("negative pantry %s" % [g])
		if hh.home_id != 0:
			if not w.structures.has(hh.home_id):
				out.append("household %d lives in a missing home" % [hid])
	for pid in w.person_ids():
		var p: Person = w.people[pid]
		if not p.alive:
			if in_household.has(pid):
				out.append("dead person %d still in a household" % [pid])
			continue
		if int(in_household.get(pid, -1)) != p.household_id:
			out.append("person %d household mismatch" % [pid])
		if p.partner_id != 0:
			var q: Person = w.people.get(p.partner_id)
			if q != null and q.alive and q.partner_id != p.id:
				out.append("partner links not symmetric (%d, %d)" % [pid, q.id])
		for n in p.needs:
			var v := float(p.needs[n])
			if is_nan(v) or v < 0.0 or v > 100.0:
				out.append("need %s out of range (%s)" % [n, v])
		if p.carry_amount < 0:
			out.append("negative carry")
		if is_nan(p.pos.x) or p.pos.x < 0.0 or p.pos.y < 0.0 or p.pos.x >= w.size or p.pos.y >= w.size:
			out.append("%s outside the world at %s" % [p.first_name, p.pos])
	if w.events.size() > SimEvents.MAX_EVENTS:
		out.append("event log unbounded")
	var last_id := 0
	for e in w.events:
		if int(e["id"]) <= last_id:
			out.append("event ids not increasing")
		last_id = int(e["id"])
	for f in w.feuds:
		if not w.households.has(int(f["a"])) or not w.households.has(int(f["b"])):
			out.append("feud with a missing household")
	for hid in w.households:
		if (w.households[hid] as Household).member_ids.is_empty():
			out.append("empty household %d kept" % [hid])
	for tid in w.towns:
		var town: Town = w.towns[tid]
		for g in town.stock:
			if int(town.stock[g]) < 0:
				out.append("negative stock %s" % [g])
	var workers_at: Dictionary = {}
	for pid in w.person_ids():
		var p: Person = w.people[pid]
		if p.alive and p.workplace_id != 0:
			workers_at[p.workplace_id] = int(workers_at.get(p.workplace_id, 0)) + 1
	var loads: Dictionary = {}
	for tid in w.towns:
		loads.merge(SimTowns.home_loads(w, tid))
	for sid in World.sorted_ids(w.structures):
		var s: Structure = w.structures[sid]
		var b := SimCatalog.building(s.type)
		var cost := SimConstruction.cost_of(s)
		for g in s.delivered:
			if int(s.delivered[g]) > int(cost.get(g, 0)) or int(s.delivered[g]) < 0:
				out.append("site %d over/under-delivered %s" % [sid, g])
		if s.progress < 0.0 or s.progress > 1.0:
			out.append("progress out of range")
		for g in s.graves:
			var dead: Person = w.people.get(g)
			if dead == null or dead.alive:
				out.append("grave %d holds no dead person" % [g])
		if SimCatalog.is_home(b):
			var load: Vector2i = loads.get(sid, Vector2i.ZERO)
			if load.y > int(b.get("households", 0)) or load.x > int(b.get("beds", 0)):
				out.append("home %d over capacity %s" % [sid, load])
		var workers := int(workers_at.get(sid, 0))
		if workers > SimCatalog.job_slots(b):
			out.append("workplace %d has %d workers" % [sid, workers])
		for dy in s.footprint.y:
			for dx in s.footprint.x:
				if w.occupancy[w.index(s.tile.x + dx, s.tile.y + dy)] != sid:
					out.append("occupancy mismatch at structure %d" % [sid])
	return out


## Rough size of the growing parts of the state (memory soak).
static func sizes(w: World) -> Dictionary:
	var rel := 0
	var mem := 0
	var dead := 0
	for pid in w.people:
		var p: Person = w.people[pid]
		rel += p.relations.size()
		mem += p.memories.size() + p.mood_effects.size()
		if not p.alive:
			dead += 1
	return {"people": w.people.size(), "dead": dead, "households": w.households.size(), "structures": w.structures.size(),
		"events": w.events.size(), "feuds": w.feuds.size(), "relations": rel, "memories": mem,
		"command_log": w.command_log.size(), "cache": w.cache.size()}
