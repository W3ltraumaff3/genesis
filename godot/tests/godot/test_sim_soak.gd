extends TestCase
## 10-day soak with an active player: invariants hold every few hours.

const AREAS := ["sim"]


func _check_invariants(w: World, label: String) -> void:
	var in_household := {}
	for hid in World.sorted_ids(w.households):
		var hh: Household = w.households[hid]
		for pid in hh.member_ids:
			if in_household.has(pid):
				fail("%s: person %d in two households" % [label, pid])
			in_household[pid] = hid
		for g in hh.pantry:
			if int(hh.pantry[g]) < 0:
				fail("%s: negative pantry %s" % [label, g])
		if hh.home_id != 0:
			if not w.structures.has(hh.home_id):
				fail("%s: household %d lives in a missing home" % [label, hid])
	for pid in w.person_ids():
		var p: Person = w.people[pid]
		if not p.alive:
			if in_household.has(pid):
				fail("%s: dead person %d still in a household" % [label, pid])
			continue
		if int(in_household.get(pid, -1)) != p.household_id:
			fail("%s: person %d household mismatch" % [label, pid])
		if p.partner_id != 0:
			var q: Person = w.people.get(p.partner_id)
			if q != null and q.alive and q.partner_id != p.id:
				fail("%s: partner links not symmetric (%d, %d)" % [label, pid, q.id])
		for n in p.needs:
			var v := float(p.needs[n])
			if is_nan(v) or v < 0.0 or v > 100.0:
				fail("%s: need %s out of range (%s)" % [label, n, v])
		if p.carry_amount < 0:
			fail("%s: negative carry" % label)
		if is_nan(p.pos.x) or p.pos.x < 0.0 or p.pos.y < 0.0 or p.pos.x >= w.size or p.pos.y >= w.size:
			fail("%s: %s outside the world at %s" % [label, p.first_name, p.pos])
	if w.events.size() > SimEvents.MAX_EVENTS:
		fail("%s: event log unbounded" % label)
	var last_id := 0
	for e in w.events:
		if int(e["id"]) <= last_id:
			fail("%s: event ids not increasing" % label)
		last_id = int(e["id"])
	for f in w.feuds:
		if not w.households.has(int(f["a"])) or not w.households.has(int(f["b"])):
			fail("%s: feud with a missing household" % label)
	for hid in w.households:
		if (w.households[hid] as Household).member_ids.is_empty():
			fail("%s: empty household %d kept" % [label, hid])
	for tid in w.towns:
		var town: Town = w.towns[tid]
		for g in town.stock:
			if int(town.stock[g]) < 0:
				fail("%s: negative stock %s" % [label, g])
	for sid in World.sorted_ids(w.structures):
		var s: Structure = w.structures[sid]
		var b := SimCatalog.building(s.type)
		var cost := SimConstruction.cost_of(s)
		for g in s.delivered:
			if int(s.delivered[g]) > int(cost.get(g, 0)) or int(s.delivered[g]) < 0:
				fail("%s: site %d over/under-delivered %s" % [label, sid, g])
		if s.progress < 0.0 or s.progress > 1.0:
			fail("%s: progress out of range" % label)
		for g in s.graves:
			var dead: Person = w.people.get(g)
			if dead == null or dead.alive:
				fail("%s: grave %d holds no dead person" % [label, g])
		if SimCatalog.is_home(b):
			var load := SimTowns.home_load(w, sid)
			if load.y > int(b.get("households", 0)) or load.x > int(b.get("beds", 0)):
				fail("%s: home %d over capacity %s" % [label, sid, load])
		var workers := SimTowns.workers_of(w, sid)
		if workers > SimCatalog.job_slots(b):
			fail("%s: workplace %d has %d workers" % [label, sid, workers])
		for dy in s.footprint.y:
			for dx in s.footprint.x:
				if w.occupancy[w.index(s.tile.x + dx, s.tile.y + dy)] != sid:
					fail("%s: occupancy mismatch at structure %d" % [label, sid])


func test_ten_day_soak_invariants() -> void:
	var w := SimSetup.start_new_world(192, 51, "big_valley", [1])
	var town: Town = w.towns[World.sorted_ids(w.towns)[0]]
	w.auto_accept[1] = true
	var builds := ["cottage", "cottage", "farm_field", "cottage", "well", "garden", "cottage", "farm_field", "storehouse", "cottage"]
	var r := RandomNumberGenerator.new()
	r.seed = 5
	for day in 10:
		# The player places something every day and sometimes cancels.
		var b: String = builds[day % builds.size()]
		var spot := SimSetup.find_spot(w, town, b, town.center, town.radius)
		if bool(spot["ok"]):
			var res := SimCommands.execute(w, 1, {"type": "place_blueprint", "building": b, "tile": spot["tile"], "rotation": spot["rotation"], "town": town.id})
			assert_true(bool(res["ok"]), "day %d placed %s" % [day, b])
			if day == 4:
				Sim.run(w, 200)
				SimCommands.execute(w, 1, {"type": "cancel_blueprint", "structure": int(res["id"])})
		for part in 6:
			Sim.run(w, World.TICKS_PER_DAY / 6)
			_check_invariants(w, "day %d.%d" % [day, part])
		if not failures.is_empty():
			return
	SimTowns.update_stats(w, town)
	assert_true(town.population >= 25, "the village lives on (%d people)" % town.population)
	assert_true(int(town.stats.get("built", 0)) > 15, "the village grew (%d built)" % int(town.stats.get("built", 0)))
