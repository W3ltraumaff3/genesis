class_name SimHomes
extends RefCounted
## Home levels and joined homes (plans/PROGRESSION_PLAN.md §4,
## docs/specs/simulation.md §14c).
##
## A home's level is a property of the structure (`Structure.level`); the
## type keeps naming the lot it was placed as (cottage, house, ...), and the
## footprint never changes when it upgrades. Beds and households follow the
## level and the lot area (balance.json homes.levels). Neighbouring homes of
## the same level whose lots form a rectangle can be joined into one
## building on the combined footprint (`Structure.lots` lists the original
## lots); every household keeps living there.


static func levels() -> Array:
	return SimCatalog.bal("homes.levels", [])


static func level_def(level: int) -> Dictionary:
	for l in levels():
		if int(l.get("level", 0)) == level:
			return l
	return {}


static func max_level() -> int:
	return levels().size()


## Display name of a home of `level` made of `lots` lots ("Cottage",
## "Double house", "Apartment block").
static func level_name(level: int, lots: int = 1, block: bool = false) -> String:
	var d := level_def(level)
	if d.is_empty():
		return "Home"
	if lots >= 4 and block:
		return str(d.get("block_name", d.get("joined_name", d.get("name", "Home"))))
	if lots >= 2:
		return str(d.get("joined_name", d.get("name", "Home")))
	return str(d.get("name", "Home"))


## The home level a catalog home starts at.
static func start_level(b: Dictionary) -> int:
	return maxi(1, int(b.get("home_level", 1)))


## The lots of a home: [[x, y, w, h], ...] (one for an unjoined home).
static func lots_of(s: Structure) -> Array:
	if not s.lots.is_empty():
		return s.lots
	return [[s.tile.x, s.tile.y, s.footprint.x, s.footprint.y]]


## True when the lots of `s` form a 2x2 block (an apartment block look).
static func is_block(s: Structure) -> bool:
	var ls := lots_of(s)
	if ls.size() < 4:
		return false
	var xs := {}
	var ys := {}
	for l: Array in ls:
		xs[int(l[0])] = true
		ys[int(l[1])] = true
	return xs.size() >= 2 and ys.size() >= 2


static func name_of(s: Structure) -> String:
	return level_name(s.level, lots_of(s).size(), is_block(s))


## Beds and households of one lot of `area` tiles at `level`.
static func lot_capacity(area: int, level: int) -> Vector2i:
	var d := level_def(level)
	if d.is_empty():
		d = level_def(1)
	var beds := maxi(1, int(floor(float(area) * float(d.get("beds_per_tile", 1.0)) + 0.0001)))
	var hhs := maxi(1, roundi(float(area) * float(d.get("households_per_tile", 0.25))))
	return Vector2i(beds, hhs)


## Vector2i(beds, households) of a home structure (catalog values for
## anything that is not a home).
static func capacity(s: Structure) -> Vector2i:
	var b := SimCatalog.building(s.type)
	if not SimCatalog.is_home(b):
		return Vector2i(int(b.get("beds", 0)), int(b.get("households", 0)))
	var out := Vector2i.ZERO
	var ls := lots_of(s)
	for l: Array in ls:
		out += lot_capacity(int(l[2]) * int(l[3]), s.level)
	if ls.size() > 1:
		out.x += SimCatalog.bali("homes.join_bonus_beds_per_lot", 1) * ls.size()
	return out


static func beds(s: Structure) -> int:
	return capacity(s).x


static func households(s: Structure) -> int:
	return capacity(s).y


## Capacity of a fresh, unjoined catalog home (build bar text).
static func catalog_capacity(type: String) -> Vector2i:
	var b := SimCatalog.building(type)
	return lot_capacity(int(b.get("w", 1)) * int(b.get("h", 1)), start_level(b))


## Lots of the town's finished homes at `level` or higher.
static func lots_at_level(w: World, town: Town, level: int) -> int:
	var n := 0
	for sid in SimTowns.index(w, town.id)["homes"]:
		var s: Structure = w.structures[sid]
		if s.level >= level:
			n += lots_of(s).size()
	return n


# --- Upgrades -------------------------------------------------------------------

## Why the home can't go up a level now: {} when it can, else { code, detail }.
static func upgrade_fail(w: World, town: Town, s: Structure) -> Dictionary:
	if s == null or not SimCatalog.is_home(SimCatalog.building(s.type)):
		return {"code": "cannot_upgrade", "detail": ""}
	if s.state != Structure.State.DONE:
		return {"code": "busy_upgrading" if not s.upgrade_from.is_empty() else "not_finished", "detail": ""}
	var d := level_def(s.level + 1)
	if d.is_empty() or bool(d.get("coming_later", false)):
		return {"code": "top_level", "detail": ""}
	var st := SimProgress.stage_index(str(d.get("stage", "hamlet")))
	if st > town.tier:
		return {"code": "locked", "detail": SimProgress.stage_name(st)}
	var t := str(d.get("tech", ""))
	if not t.is_empty() and not SimProgress.has_tech(town, t):
		return {"code": "needs_tech", "detail": str(SimProgress.tech(t).get("name", t))}
	var cov := SimCoverage.home(w, s.id)
	var missing: Array[String] = []
	for k in d.get("coverage", []):
		if not bool(cov.get(str(k), false)):
			missing.append(str(SimProgress.COVERAGE_NAMES.get(str(k), k)).to_lower())
	if not missing.is_empty():
		return {"code": "needs_services", "detail": ", ".join(missing)}
	return {}


## Readable requirements of the next level for the inspector:
## [{ text, ok }] (stage, tech, services, materials).
static func upgrade_checklist(w: World, town: Town, s: Structure) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var d := level_def(s.level + 1)
	if d.is_empty() or bool(d.get("coming_later", false)):
		return out
	var st := SimProgress.stage_index(str(d.get("stage", "hamlet")))
	out.append({"text": "Stage: %s" % SimProgress.stage_name(st), "ok": town.tier >= st})
	var t := str(d.get("tech", ""))
	if not t.is_empty():
		out.append({"text": "Research: %s" % str(SimProgress.tech(t).get("name", t)), "ok": SimProgress.has_tech(town, t)})
	var cov := SimCoverage.home(w, s.id)
	for k in d.get("coverage", []):
		out.append({"text": "%s nearby" % str(SimProgress.COVERAGE_NAMES.get(str(k), k)), "ok": bool(cov.get(str(k), false))})
	var cost := upgrade_cost(s, s.level + 1)
	var parts: Array[String] = []
	var enough := true
	for g in SimCatalog.GOODS:
		if cost.has(g):
			parts.append("%d %s" % [int(cost[g]), g])
			enough = enough and SimTowns.stock(town, g) >= int(cost[g])
	if not parts.is_empty():
		out.append({"text": "Materials: " + ", ".join(parts), "ok": enough})
	if float(d.get("goods_per_day", 0.0)) > 0.0:
		out.append({"text": "Goods for living there (market)", "ok": SimTowns.stock(town, "goods") > 0})
	return out


## Materials of an upgrade of `s` to `level` (good -> int).
static func upgrade_cost(s: Structure, level: int) -> Dictionary:
	var d := level_def(level)
	var out := {}
	var area := 0
	var ls := lots_of(s)
	for l: Array in ls:
		area += int(l[2]) * int(l[3])
	var per_tile: Dictionary = d.get("upgrade_per_tile", {})
	for g in per_tile:
		out[str(g)] = int(ceil(float(per_tile[g]) * float(area)))
	var per_lot: Dictionary = d.get("upgrade_per_lot", {})
	for g in per_lot:
		out[str(g)] = int(out.get(str(g), 0)) + int(per_lot[g]) * ls.size()
	return out


## Work hours of the upgrade to the structure's current level (it is
## being built at `s.level`).
static func upgrade_work_hours(s: Structure) -> float:
	var area := 0
	for l: Array in lots_of(s):
		area += int(l[2]) * int(l[3])
	return maxf(1.0, float(level_def(s.level).get("work_hours_per_tile", 2.0)) * float(area))


## Starts building the next level in place: residents stay, the footprint
## stays, the upgrade's materials are hauled and built like a site.
static func start_upgrade(w: World, s: Structure) -> void:
	var from_name := name_of(s)
	s.upgrade_from = s.type
	s.level += 1
	var cost := upgrade_cost(s, s.level)
	if not is_equal_approx(SimDifficulty.mult(w, "construction"), 1.0):
		for g in cost:
			cost[g] = maxi(0, roundi(float(cost[g]) * SimDifficulty.mult(w, "construction")))
	s.cost = cost
	s.delivered = {}
	s.incoming.clear()
	s.state = Structure.State.BUILDING
	s.finished_tick = -1
	s.progress = 0.0
	s.stage = 2
	w.structures_revision += 1
	var town: Town = w.towns.get(s.town_id)
	if town != null:
		SimEvents.add(w, "upgrade_started", town.id, "The %s is being rebuilt as a %s" % [from_name.to_lower(), name_of(s).to_lower()],
			[], [], {"structure": s.id, "from": s.type, "to": s.type, "level": s.level})


## The upgrade of `s` was finished (called by SimConstruction._complete).
static func finish_upgrade(w: World, s: Structure) -> void:
	s.cost = {}
	s.delivered = SimCatalog.building(s.type).get("cost_int", {}).duplicate()
	var town: Town = w.towns.get(s.town_id)
	if town != null:
		town.stats["home_upgrades"] = int(town.stats.get("home_upgrades", 0)) + 1


## Cancels a level upgrade in progress: the level goes back, delivered
## materials return. Returns the refund.
static func revert_upgrade(w: World, s: Structure, town: Town) -> Dictionary:
	var refund: Dictionary = {}
	for g in s.delivered:
		var n := int(s.delivered[g])
		if n > 0 and town != null:
			SimTowns.add_stock(town, str(g), n, "returned")
			refund[g] = n
	s.upgrade_from = ""
	s.level = maxi(1, s.level - 1)
	s.cost = {}
	s.delivered = SimCatalog.building(s.type).get("cost_int", {}).duplicate()
	s.incoming.clear()
	s.state = Structure.State.DONE
	s.stage = 3
	s.progress = 1.0
	s.finished_tick = w.tick
	w.structures_revision += 1
	return refund


# --- Joining --------------------------------------------------------------------

## What joining the homes `ids` would make: { ok, code, detail, tile,
## footprint, level, lots, beds, households, name, cost } (code "" when ok).
static func join_preview(w: World, ids: Array) -> Dictionary:
	var out := {"ok": false, "code": "", "detail": ""}
	var uniq: Array[int] = []
	for v in ids:
		var id := SimCommands.as_int(v)
		if id > 0 and not uniq.has(id):
			uniq.append(id)
	uniq.sort()
	if uniq.size() < 2:
		out["code"] = "join_needs_two"
		return out
	var level := -1
	var town_id := -1
	var lots: Array = []
	var lo := Vector2i(1 << 30, 1 << 30)
	var hi := Vector2i(-(1 << 30), -(1 << 30))
	var area := 0
	for id in uniq:
		var s: Structure = w.structures.get(id)
		if s == null or not SimCatalog.is_home(SimCatalog.building(s.type)):
			out["code"] = "not_a_home"
			return out
		if s.state != Structure.State.DONE:
			out["code"] = "busy_upgrading" if not s.upgrade_from.is_empty() else "not_finished"
			return out
		if town_id >= 0 and s.town_id != town_id:
			out["code"] = "other_town"
			return out
		town_id = s.town_id
		if level >= 0 and s.level != level:
			out["code"] = "join_levels"
			return out
		level = s.level
		lots.append_array(lots_of(s).duplicate(true))
		lo = Vector2i(mini(lo.x, s.tile.x), mini(lo.y, s.tile.y))
		hi = Vector2i(maxi(hi.x, s.tile.x + s.footprint.x), maxi(hi.y, s.tile.y + s.footprint.y))
		area += s.footprint.x * s.footprint.y
	if lots.size() > SimCatalog.bali("homes.join_max_lots", 4):
		out["code"] = "join_too_big"
		return out
	var size := hi - lo
	if size.x * size.y != area:
		out["code"] = "join_shape"   # gaps, overlaps or an L shape
		return out
	var cost := {}
	var per: Dictionary = SimCatalog.bal("homes.join_cost_per_lot", {})
	for g in per:
		cost[str(g)] = int(per[g]) * lots.size()
	var probe := Structure.new()
	probe.type = (w.structures[uniq[0]] as Structure).type
	probe.level = level
	probe.lots = lots
	probe.tile = lo
	probe.footprint = size
	var cap := capacity(probe)
	out.merge({"ok": true, "town": town_id, "ids": uniq, "tile": lo, "footprint": size, "level": level, "lots": lots,
		"beds": cap.x, "households": cap.y, "name": name_of(probe), "cost": cost}, true)
	return out


## Joins the homes (validated by SimCommands): the lowest id becomes the
## joined building on the combined footprint; the others are removed and
## their households move in. Returns the joined structure.
static func join(w: World, ids: Array) -> Structure:
	var pv := join_preview(w, ids)
	var keep_ids: Array = pv["ids"]
	var keep: Structure = w.structures[int(keep_ids[0])]
	var town: Town = w.towns.get(keep.town_id)
	var cost: Dictionary = pv["cost"]
	if town != null:
		for g in cost:
			SimTowns.take_stock(town, str(g), int(cost[g]), "upgrades")
	var gone: Array[int] = []
	for i in range(1, keep_ids.size()):
		gone.append(int(keep_ids[i]))
	for sid in keep_ids:
		w.set_occupancy(w.structures[int(sid)], 0)
	for hid in World.sorted_ids(w.households):
		var hh: Household = w.households[hid]
		if gone.has(hh.home_id):
			hh.home_id = keep.id
			for m in SimTowns.members(w, hh):
				m.camp_tile = keep.entrance
	for pid in w.person_ids():
		var p: Person = w.people[pid]
		if gone.has(p.inside) or gone.has(p.target_id):
			SimPeople.abort_action(w, p)
	for sid in gone:
		w.structures.erase(sid)
	keep.lots = pv["lots"]
	keep.tile = pv["tile"]
	keep.footprint = pv["footprint"]
	w.set_occupancy(keep, keep.id)
	w.structures_revision += 1
	if town != null:
		town.stats["joined_homes"] = int(town.stats.get("joined_homes", 0)) + 1
		SimEvents.add(w, "homes_joined", town.id, "%d homes were joined into a %s" % [keep_ids.size(), name_of(keep).to_lower()],
			[], [], {"structure": keep.id, "lots": keep.lots.size(), "level": keep.level})
	return keep


## Homes next to `s` it could be joined with right now: [{ ids, preview }].
static func join_options(w: World, s: Structure) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if s == null or s.state != Structure.State.DONE:
		return out
	var seen := {}
	for y in range(s.tile.y - 1, s.tile.y + s.footprint.y + 1):
		for x in range(s.tile.x - 1, s.tile.x + s.footprint.x + 1):
			var o := w.structure_at(x, y)
			if o == null or o.id == s.id or seen.has(o.id):
				continue
			seen[o.id] = true
			var pv := join_preview(w, [s.id, o.id])
			if bool(pv["ok"]):
				out.append({"ids": pv["ids"], "preview": pv})
	return out


# --- Daily --------------------------------------------------------------------

## 06:50: goods for living in higher homes, then the auto-upgrade policy.
static func daily(w: World, town: Town) -> void:
	_living_goods(w, town)
	if bool(town.policies.get("auto_upgrade_homes", false)):
		auto_upgrade(w, town)


static func _living_goods(w: World, town: Town) -> void:
	var need := 0.0
	var homes: Array[Structure] = []
	for sid in SimTowns.index(w, town.id)["homes"]:
		var s: Structure = w.structures[sid]
		var per := float(level_def(s.level).get("goods_per_day", 0.0))
		if per > 0.0:
			need += per * float(lots_of(s).size())
			homes.append(s)
	if homes.is_empty():
		return
	var acc := float(town.econ.get("living_goods", 0.0)) + need
	var n := int(acc)
	var got := SimTowns.take_stock(town, "goods", n, "homes")
	town.econ["living_goods"] = acc - float(n)
	if got >= n:
		return
	SimFlows.missed(town, "goods", "homes", n - got)
	var mood := SimCatalog.balf("homes.no_goods_mood", -4.0)
	for s in homes:
		for hid in World.sorted_ids(w.households):
			var hh: Household = w.households[hid]
			if hh.home_id == s.id:
				for p in SimTowns.members(w, hh):
					SimEcon.add_mood(w, p, "No goods for our fine home", mood, 24)


## The auto-upgrade policy: up to `auto_upgrades_at_once` home upgrades at a
## time, only when their materials are in stock; and a join of two homes a
## day while families have no home.
static func auto_upgrade(w: World, town: Town) -> void:
	var busy := 0
	for sid in SimTowns.index(w, town.id)["sites"]:
		var s: Structure = w.structures[sid]
		if not s.upgrade_from.is_empty() and SimCatalog.is_home(SimCatalog.building(s.type)):
			busy += 1
	var room := SimCatalog.bali("homes.auto_upgrades_at_once", 2) - busy
	for sid in SimTowns.index(w, town.id)["homes"]:
		if room <= 0:
			break
		var s: Structure = w.structures[sid]
		if not upgrade_fail(w, town, s).is_empty():
			continue
		var cost := upgrade_cost(s, s.level + 1)
		var ok := true
		for g in cost:
			ok = ok and SimTowns.stock(town, str(g)) >= int(cost[g])
		if not ok:
			continue
		start_upgrade(w, s)
		room -= 1
	if town.homeless <= 0:
		return
	for sid in SimTowns.index(w, town.id)["homes"]:
		var s: Structure = w.structures.get(sid)
		if s == null or s.level < 2:
			continue
		for opt in join_options(w, s):
			var pv: Dictionary = opt["preview"]
			var ok := true
			for g in pv["cost"]:
				ok = ok and SimTowns.stock(town, str(g)) >= int(pv["cost"][g])
			if ok:
				join(w, opt["ids"])
				return
