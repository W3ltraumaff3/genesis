class_name SimConstruction
extends RefCounted

## Progress closer than this to its cap counts as reaching it.
const EPS := 0.0001

## Blueprints and construction sites (plan §4.1): materials are hauled from
## the town stock to the site, then builders work. Progress can never run
## ahead of the delivered share of materials. Visual stages: 0 stakes,
## 1 foundation, 2 frame, 3 done.
##
## Accounting invariant per good: town stock + carried + delivered to open
## sites only changes through production, eating and finished/refunded sites.


static func entrance_for(tile: Vector2i, fp: Vector2i, rotation: int) -> Vector2i:
	match rotation % 4:
		1:
			return Vector2i(tile.x - 1, tile.y + fp.y / 2)
		2:
			return Vector2i(tile.x + (fp.x - 1) / 2, tile.y - 1)
		3:
			return Vector2i(tile.x + fp.x, tile.y + (fp.y - 1) / 2)
	return Vector2i(tile.x + fp.x / 2, tile.y + fp.y)


static func create(w: World, town: Town, building_id: String, tile: Vector2i, rotation: int, player: int) -> Structure:
	var b := SimCatalog.building(building_id)
	var s := Structure.new()
	s.id = w.new_id()
	s.type = building_id
	s.town_id = town.id
	s.owner_player = player
	s.tile = tile
	s.rotation = rotation % 4
	s.footprint = SimCatalog.footprint(b, s.rotation)
	s.entrance = entrance_for(tile, s.footprint, s.rotation)
	if SimCatalog.is_road(b) or SimCatalog.is_field(b):
		s.entrance = tile + s.footprint / 2
	s.state = Structure.State.PLANNED
	s.stage = 0
	s.placed_tick = w.tick
	s.variant_seed = SimRng.hash_ints(w.seed, s.id, tile.x * 4096 + tile.y)
	if not is_equal_approx(SimDifficulty.mult(w, "construction"), 1.0):
		s.cost = SimDifficulty.scaled_cost(w, building_id)
	if SimCatalog.is_home(b):
		s.level = SimHomes.start_level(b)
	if not phases(s).is_empty():
		s.cost = phase_cost(w, s, 0)
	w.structures[s.id] = s
	w.set_occupancy(s, s.id)
	w.structures_revision += 1
	return s


## Builds a finished structure immediately (world setup and presets).
static func create_done(w: World, town: Town, building_id: String, tile: Vector2i, rotation: int, player: int) -> Structure:
	var s := create(w, town, building_id, tile, rotation, player)
	if not phases(s).is_empty():
		s.phase = phases(s).size() - 1
		s.cost = phase_cost(w, s, s.phase)
	s.delivered = cost_of(s).duplicate()
	_complete(w, s)
	return s


## Construction phases of a landmark (buildings.json `phases`), [] otherwise.
static func phases(s: Structure) -> Array:
	return SimCatalog.building(s.type).get("phases", [])


## Materials of phase `i` (difficulty-scaled like other costs).
static func phase_cost(w: World, s: Structure, i: int) -> Dictionary:
	var ph: Array = phases(s)
	if i < 0 or i >= ph.size():
		return {}
	var out := {}
	var raw: Dictionary = (ph[i] as Dictionary).get("cost", {})
	var m := SimDifficulty.mult(w, "construction")
	for g in SimCatalog.GOODS:
		var n := int(raw.get(g, 0))
		if n > 0:
			out[g] = maxi(1, roundi(float(n) * m))
	return out


## Work hours of what is being built now: a landmark's phase, a home's
## level upgrade, else the catalog value.
static func work_hours_of(s: Structure) -> float:
	var ph := phases(s)
	if not ph.is_empty():
		return maxf(0.05, float((ph[clampi(s.phase, 0, ph.size() - 1)] as Dictionary).get("work_hours", 1.0)))
	if not s.upgrade_from.is_empty() and s.upgrade_from == s.type:
		return SimHomes.upgrade_work_hours(s)
	return maxf(0.05, float(SimCatalog.building(s.type).get("work_hours", 1.0)))


static func cost_of(s: Structure) -> Dictionary:
	if not s.cost.is_empty():
		return s.cost
	return SimCatalog.building(s.type).get("cost_int", {})


static func total_cost(s: Structure) -> int:
	var n := 0
	var c := cost_of(s)
	for g in c:
		n += int(c[g])
	return n


static func delivered_total(s: Structure) -> int:
	var n := 0
	for g in s.delivered:
		n += int(s.delivered[g])
	return n


## Share of materials on site (1.0 when the building costs nothing).
static func material_fraction(s: Structure) -> float:
	var t := total_cost(s)
	return 1.0 if t == 0 else float(delivered_total(s)) / float(t)


## How far work may go now: the materials on site, and for the Great Work
## also the phase's faith and the finale's parts from every town (§16f).
static func work_cap(w: World, s: Structure) -> float:
	var m := material_fraction(s)
	if SimGreatWork.is_site(s):
		return minf(m, SimGreatWork.work_cap(w, s))
	return m


## Units of `good` still to be brought (cost - delivered - on the way).
static func missing(s: Structure, good: String) -> int:
	return int(cost_of(s).get(good, 0)) - int(s.delivered.get(good, 0)) - int(s.incoming.get(good, 0))


## Readable status for UI: "Waiting for 8 stone", "Building (45%)".
static func status_text(w: World, s: Structure) -> String:
	if s.state == Structure.State.DONE:
		return "Finished"
	var town: Town = w.towns.get(s.town_id)
	var short: Array[String] = []
	for g in SimCatalog.GOODS:
		var need := int(cost_of(s).get(g, 0)) - int(s.delivered.get(g, 0)) - int(s.incoming.get(g, 0))
		if need > 0 and town != null and SimTowns.stock(town, g) < need:
			short.append("%d %s" % [need - SimTowns.stock(town, g), g])
	var ph := phases(s)
	var tag := ""
	if not ph.is_empty():
		tag = " · phase %d of %d: %s" % [s.phase + 1, ph.size(), str((ph[clampi(s.phase, 0, ph.size() - 1)] as Dictionary).get("name", ""))]
	if not short.is_empty() and s.progress >= material_fraction(s) - EPS:
		return "Waiting for " + ", ".join(short) + tag
	if SimGreatWork.is_site(s) and s.progress >= work_cap(w, s) - EPS:
		if SimGreatWork.faith_missing(s) > 0.0:
			return "Waiting for %d faith" % ceili(SimGreatWork.faith_missing(s)) + tag
		if not SimGreatWork.towns_missing(w, s).is_empty():
			return "Waiting for a part from every town" + tag
	if s.progress >= 1.0 - EPS and not SimContrib.may_finish(w, s):
		return SimContrib.waiting_text(w, s)   # the Great Work's parts (economy.md §6b.4)
	return "Building (%d%%)" % int(s.progress * 100.0) + tag


## Something a worker can do here right now: haul a good or build.
static func has_work(w: World, town: Town, s: Structure) -> bool:
	for g in SimCatalog.GOODS:
		if missing(s, g) > 0 and SimTowns.stock(town, g) > 0:
			return true
	return s.progress < work_cap(w, s) - EPS


static func _workers_on(w: World, sid: int) -> int:
	var n := 0
	for pid in SimTowns.residents(w, (w.structures[sid] as Structure).town_id):
		var p: Person = w.people[pid]
		if p.target_id == sid and p.action == "build":
			n += 1
	return n


## Picks a construction task for `p` and returns its steps (empty = none).
## Haulers prefer hauling; everyone hauls before building when materials
## are missing and in stock.
static func plan_task(w: World, town: Town, p: Person) -> Array[Dictionary]:
	var steps: Array[Dictionary] = []
	var capacity := SimCatalog.bali("carry.capacity", 8)
	for sid in SimTowns.sites_by_priority(w, town.id):
		var s: Structure = w.structures[sid]
		if not SimHooks.may_work_on(w, p, s):
			continue
		# Haul the first missing good that is in stock.
		for g in SimCatalog.GOODS:
			var need := missing(s, g)
			var have := SimTowns.stock(town, g)
			if need <= 0 or have <= 0:
				continue
			var amount := mini(mini(need, have), capacity)
			s.incoming[g] = int(s.incoming.get(g, 0)) + amount
			var store := SimTowns.storage_point(w, town, s.entrance)
			p.action = "haul"
			p.target_id = sid
			var name := str(SimCatalog.building(s.type).get("name", s.type)).to_lower()
			steps.append({"k": "walk", "to": store, "txt": "Fetching %s for the %s" % [g, name]})
			steps.append({"k": "act", "t": 15, "fx": "pickup", "anim": "carry", "good": g, "n": amount, "id": sid,
				"txt": "Loading %d %s" % [amount, g]})
			steps.append({"k": "walk", "to": s.entrance, "txt": "Hauling %d %s to the %s" % [amount, g, name]})
			steps.append({"k": "act", "t": 10, "fx": "deliver", "anim": "carry", "good": g, "n": amount, "id": sid,
				"txt": "Unloading %s" % g})
			return steps
		if p.profession == "hauler":
			continue
		# Build when materials allow.
		if s.progress < work_cap(w, s) - EPS:
			var max_workers := maxi(1, (s.footprint.x * s.footprint.y + 1) / 2)
			if _workers_on(w, sid) >= mini(max_workers, 4):
				continue
			p.action = "build"
			p.target_id = sid
			var spot := work_spot(w, s, p)
			var name := str(SimCatalog.building(s.type).get("name", s.type)).to_lower()
			steps.append({"k": "walk", "to": spot, "txt": "Going to build the %s" % name})
			steps.append({"k": "act", "t": SimCatalog.bali("schedule.build_chunk_ticks", 60), "fx": "build", "anim": "build",
				"id": sid, "txt": "Building the %s" % name})
			return steps
	return steps


## A tile next to (or on, for roads and fields) the site for this worker.
static func work_spot(w: World, s: Structure, p: Person) -> Vector2i:
	var b := SimCatalog.building(s.type)
	if SimCatalog.is_walkable(b):
		var k := SimRng.hash_ints(p.id, s.id, w.tick / 60)
		return s.tile + Vector2i(k % s.footprint.x, (k / 7) % s.footprint.y)
	# Around the perimeter, spread by person id.
	var per := 2 * (s.footprint.x + s.footprint.y) + 4
	var k := SimRng.hash_ints(p.id, s.id) % per
	var x := s.tile.x - 1
	var y := s.tile.y - 1
	var wdt := s.footprint.x + 2
	var hgt := s.footprint.y + 2
	if k < wdt:
		return Vector2i(x + k, y)
	k -= wdt
	if k < hgt:
		return Vector2i(x + wdt - 1, y + k)
	k -= hgt
	if k < wdt:
		return Vector2i(x + wdt - 1 - k, y + hgt - 1)
	k -= wdt
	return Vector2i(x, y + hgt - 1 - clampi(k, 0, hgt - 1))


## Delivers carried goods; returns how many units the site accepted (the
## rest goes back to the town stock).
static func deliver(w: World, s: Structure, good: String, amount: int, reserved: int) -> int:
	if s == null:
		return 0
	s.incoming[good] = maxi(0, int(s.incoming.get(good, 0)) - reserved)
	if int(s.incoming[good]) == 0:
		s.incoming.erase(good)
	if s.state == Structure.State.DONE or s.state == Structure.State.RUIN:
		return 0
	var room := int(cost_of(s).get(good, 0)) - int(s.delivered.get(good, 0))
	var took := clampi(amount, 0, maxi(0, room))
	if took > 0:
		s.delivered[good] = int(s.delivered.get(good, 0)) + took
		if s.state == Structure.State.PLANNED:
			_start(w, s)
	return took


## Adds worker-hours. Returns true when the building was finished.
static func add_work(w: World, s: Structure, hours: float) -> bool:
	if s.state == Structure.State.DONE or s.state == Structure.State.RUIN:
		return false
	var cap := work_cap(w, s)
	var wh := work_hours_of(s)
	if s.state == Structure.State.PLANNED:
		_start(w, s)
	s.progress = minf(cap, s.progress + hours * (1.0 + SimProgress.effect(w, w.towns.get(s.town_id), "build_speed")) / wh)
	if s.progress >= cap - EPS:
		s.progress = cap
	var stage := 1 if s.progress > 0.0 else 0
	if s.progress >= SimCatalog.balf("construction.stage_frame_at", 0.45):
		stage = 2
	if stage != s.stage:
		s.stage = stage
		w.structures_revision += 1
	if cap >= 1.0 and s.progress >= 1.0:
		if s.phase < phases(s).size() - 1:
			_next_phase(w, s)
			return false
		# The Great Work waits for every town's part (economy.md §6b.4).
		if not SimContrib.may_finish(w, s):
			return false
		_complete(w, s)
		return true
	return false


## A landmark phase is done: the next phase's materials are to be hauled.
static func _next_phase(w: World, s: Structure) -> void:
	if SimGreatWork.is_site(s):
		SimGreatWork.phase_done(w, s)
	s.phase += 1
	s.cost = phase_cost(w, s, s.phase)
	s.delivered = {}
	s.incoming.clear()
	s.progress = 0.0
	s.stage = 2
	w.structures_revision += 1
	var town: Town = w.towns.get(s.town_id)
	if town != null:
		var ph: Dictionary = phases(s)[s.phase]
		SimEvents.add(w, "landmark_phase", town.id, "%s: %s begins (phase %d of %d)" % [str(SimCatalog.building(s.type).get("name", s.type)),
			str(ph.get("name", "")).to_lower(), s.phase + 1, phases(s).size()], [], [], {"structure": s.id, "phase": s.phase})


static func _start(w: World, s: Structure) -> void:
	s.state = Structure.State.BUILDING
	w.clear_nature(Rect2i(s.tile, s.footprint))
	w.structures_revision += 1


static func _complete(w: World, s: Structure) -> void:
	var upgraded := s.upgrade_from
	s.upgrade_from = ""
	s.state = Structure.State.DONE
	s.stage = 3
	s.progress = 1.0
	s.finished_tick = w.tick
	s.incoming.clear()
	w.clear_nature(Rect2i(s.tile, s.footprint))
	var b := SimCatalog.building(s.type)
	var g := -1
	if bool(b.get("on_water", false)):
		w.road_revision += 1   # bridges keep the water below; trade routes change
	elif SimCatalog.is_field(b):
		g = World.Ground.FIELD
	elif SimCatalog.is_track(b):
		if SimCatalog.track_kind(b) == "rail":
			w.road_revision += 1   # caravans use railways (economy.md §6)
	elif s.type == "road_paved" or s.type == "road_avenue":
		g = World.Ground.ROAD_PAVED
	elif SimCatalog.is_road(b):
		g = World.Ground.ROAD_DIRT
	if g >= 0:
		for dy in s.footprint.y:
			for dx in s.footprint.x:
				var t := s.tile + Vector2i(dx, dy)
				if w.in_bounds(t.x, t.y):
					w.ground[w.index(t.x, t.y)] = g
		w.terrain_revision += 1
		w.note_terrain_change(Rect2i(s.tile, s.footprint), "t")
	var town: Town = w.towns.get(s.town_id)
	if not upgraded.is_empty() and upgraded == s.type and SimCatalog.is_home(b):
		SimHomes.finish_upgrade(w, s)
	if town != null:
		town.stats["built"] = int(town.stats.get("built", 0)) + 1
		if SimCatalog.is_landmark(b) and w.tick != town.founded_tick:
			SimEvents.add(w, "landmark_done", town.id, "%s finished the %s! Choose its lasting bonus" % [town.name,
				str(b.get("name", s.type))], [], [], {"structure": s.id, "landmark": s.type})
			if SimGreatWork.is_site(s):
				SimGreatWork.finish(w, s)
		elif not upgraded.is_empty() and upgraded == s.type:
			SimEvents.add(w, "upgraded", town.id, "The home is now a %s" % SimHomes.name_of(s).to_lower(), [], [],
				{"structure": s.id, "from": upgraded, "to": s.type, "level": s.level})
		elif not upgraded.is_empty():
			SimEvents.add(w, "upgraded", town.id, "The new %s is finished" % str(b.get("name", s.type)).to_lower(), [], [],
				{"structure": s.id, "from": upgraded, "to": s.type})
		elif w.tick != town.founded_tick and not SimCatalog.is_road(b) and not SimCatalog.is_field(b) 				and not bool(b.get("on_water", false)) and _first_of_type(w, town, s):
			# A big moment (Game slows down for it, simulation.md §2a).
			SimEvents.add(w, "first_built", town.id, "The first %s in %s is finished" % [str(b.get("name", s.type)).to_lower(), town.name],
				[], [], {"structure": s.id, "type": s.type})
	w.structures_revision += 1


## True when no other finished building of `s`'s type stands in the town.
static func _first_of_type(w: World, town: Town, s: Structure) -> bool:
	for sid in w.structures:
		var o: Structure = w.structures[sid]
		if o != s and o.town_id == town.id and o.type == s.type and o.state == Structure.State.DONE:
			return false
	return true


## Rebuilds a finished building as its upgrade (cottage -> house, dirt ->
## paved road) in place: the old building's materials and work count, the
## difference has to be hauled and built. Residents and workers stay.
static func start_upgrade(w: World, s: Structure, to: String) -> void:
	var from := s.type
	var old_b := SimCatalog.building(from)
	var new_b := SimCatalog.building(to)
	w.set_occupancy(s, 0)
	s.upgrade_from = from
	s.type = to
	s.footprint = SimCatalog.footprint(new_b, s.rotation)
	if SimCatalog.is_road(new_b) or SimCatalog.is_field(new_b):
		s.entrance = s.tile + s.footprint / 2
	else:
		s.entrance = entrance_for(s.tile, s.footprint, s.rotation)
	var old_cost: Dictionary = old_b.get("cost_int", {})
	var new_cost: Dictionary = new_b.get("cost_int", {})
	var delivered := {}
	for g in new_cost:
		delivered[g] = mini(int(new_cost[g]), int(old_cost.get(g, 0)))
	s.delivered = delivered
	s.incoming.clear()
	s.state = Structure.State.BUILDING
	s.finished_tick = -1
	s.level += 1
	var share := float(old_b.get("work_hours", 0.0)) / maxf(0.05, float(new_b.get("work_hours", 1.0)))
	s.progress = minf(share, material_fraction(s))
	s.stage = 2 if s.progress >= SimCatalog.balf("construction.stage_frame_at", 0.45) else 1
	w.set_occupancy(s, s.id)
	w.clear_nature(Rect2i(s.tile, s.footprint))
	w.structures_revision += 1
	var town: Town = w.towns.get(s.town_id)
	if town != null:
		SimEvents.add(w, "upgrade_started", town.id, "The %s is being rebuilt as a %s" % [str(old_b.get("name", from)).to_lower(),
			str(new_b.get("name", to)).to_lower()], [], [], {"structure": s.id, "from": from, "to": to})


## Cancels a blueprint: delivered materials go back to the stock. An
## upgrade in progress returns to the building it was.
static func cancel(w: World, s: Structure) -> Dictionary:
	var town: Town = w.towns.get(s.town_id)
	var refund: Dictionary = {}
	if not s.upgrade_from.is_empty() and s.upgrade_from == s.type:
		return SimHomes.revert_upgrade(w, s, town)
	if not s.upgrade_from.is_empty():
		return _revert_upgrade(w, s, town)
	if s.fee_paid > 0 and town != null:
		SimEconomy.refund(w, town, "construction", s.fee_paid)
		refund["coins"] = s.fee_paid
		s.fee_paid = 0
	for g in s.delivered:
		var n := int(round(float(s.delivered[g]) * SimCatalog.balf("construction.refund_cancel", 1.0)))
		if n > 0 and town != null:
			SimTowns.add_stock(town, g, n, "returned")
			refund[g] = n
	_remove(w, s)
	return refund


static func _revert_upgrade(w: World, s: Structure, town: Town) -> Dictionary:
	var refund: Dictionary = {}
	var old_b := SimCatalog.building(s.upgrade_from)
	var old_cost: Dictionary = old_b.get("cost_int", {})
	for g in s.delivered:
		var extra := int(s.delivered[g]) - int(old_cost.get(g, 0))
		if extra > 0 and town != null:
			SimTowns.add_stock(town, str(g), extra, "returned")
			refund[g] = extra
	w.set_occupancy(s, 0)
	s.type = s.upgrade_from
	s.upgrade_from = ""
	s.footprint = SimCatalog.footprint(old_b, s.rotation)
	if SimCatalog.is_road(old_b) or SimCatalog.is_field(old_b):
		s.entrance = s.tile + s.footprint / 2
	else:
		s.entrance = entrance_for(s.tile, s.footprint, s.rotation)
	s.delivered = old_cost.duplicate()
	s.incoming.clear()
	s.state = Structure.State.DONE
	s.stage = 3
	s.progress = 1.0
	s.level = maxi(1, s.level - 1)
	s.finished_tick = w.tick
	w.set_occupancy(s, s.id)
	w.structures_revision += 1
	return refund


## Demolishes a finished building: half the cost comes back; residents and
## workers lose home or job.
static func demolish(w: World, s: Structure) -> Dictionary:
	var town: Town = w.towns.get(s.town_id)
	var refund: Dictionary = {}
	var cost := cost_of(s)
	for g in cost:
		var n := int(floor(float(cost[g]) * SimCatalog.balf("construction.refund_demolish", 0.5)))
		if n > 0 and town != null:
			SimTowns.add_stock(town, g, n, "returned")
			refund[g] = n
	for hid in World.sorted_ids(w.households):
		var hh: Household = w.households[hid]
		if hh.home_id == s.id:
			hh.home_id = 0
	for pid in w.person_ids():
		var p: Person = w.people[pid]
		if p.workplace_id == s.id:
			SimTowns.take_job(w, p, 0)
		if p.inside == s.id:
			p.inside = 0
	var b := SimCatalog.building(s.type)
	if bool(b.get("on_water", false)) or SimCatalog.track_kind(b) == "rail":
		w.road_revision += 1
	if (SimCatalog.is_street(b) or SimCatalog.is_field(b)) and not bool(b.get("on_water", false)):
		for dy in s.footprint.y:
			for dx in s.footprint.x:
				var t := s.tile + Vector2i(dx, dy)
				if w.in_bounds(t.x, t.y):
					w.ground[w.index(t.x, t.y)] = World.Ground.DIRT
		w.terrain_revision += 1
		w.note_terrain_change(Rect2i(s.tile, s.footprint), "t")
	_remove(w, s)
	return refund


static func _remove(w: World, s: Structure) -> void:
	w.set_occupancy(s, 0)
	w.structures.erase(s.id)
	w.structures_revision += 1
