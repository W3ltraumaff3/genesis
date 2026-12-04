class_name SimServices
extends RefCounted
## Services of the later stages (docs/specs/simulation.md §16d): the power
## network (plants and connected power lines), buildings closed for want of
## power or upkeep, and the light safety pressures (fires and crime) where no
## fire or police station guards a district.


## Power plants of the town that may feed the network (finished, open) and
## the power line structures connected to one of them through the 8
## neighbouring tiles: { lines: { sid: true }, plants: [sids] }. Cached per
## structures revision and upkeep state.
static func power_network(w: World, town_id: int) -> Dictionary:
	var town: Town = w.towns.get(town_id)
	var key := "power_net_%d" % town_id
	var sig := "%d|%s" % [w.structures_revision, SimCoins.paused(w, town)]
	var cached: Array = w.cache.get(key, [])
	if not cached.is_empty() and str(cached[0]) == sig:
		return cached[1]
	var plants: Array[int] = []
	var lines: Dictionary = {}
	var closed := SimCoins.paused(w, town)
	var queue: Array[int] = []
	for sid in SimTowns.index(w, town_id)["all"]:
		var s: Structure = w.structures[sid]
		if s.state != Structure.State.DONE:
			continue
		var b := SimCatalog.building(s.type)
		if not (b.get("coverage", {}) as Dictionary).has("power"):
			continue
		if closed and int(b.get("upkeep", 0)) > 0:
			continue
		plants.append(sid)
		for y in range(s.tile.y - 1, s.tile.y + s.footprint.y + 1):
			for x in range(s.tile.x - 1, s.tile.x + s.footprint.x + 1):
				var o := _line_at(w, x, y, town_id)
				if o != null and not lines.has(o.id):
					lines[o.id] = true
					queue.append(o.id)
	var head := 0
	while head < queue.size():
		var s: Structure = w.structures[queue[head]]
		head += 1
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				var o := _line_at(w, s.tile.x + dx, s.tile.y + dy, town_id)
				if o != null and not lines.has(o.id):
					lines[o.id] = true
					queue.append(o.id)
	var out := {"lines": lines, "plants": plants}
	w.cache[key] = [sig, out]
	return out


static func _line_at(w: World, x: int, y: int, town_id: int) -> Structure:
	if not w.in_bounds(x, y):
		return null
	var s := w.structure_at(x, y)
	if s == null or s.town_id != town_id or s.state != Structure.State.DONE:
		return null
	return s if SimCatalog.track_kind(SimCatalog.building(s.type)) == "power" else null


## The centre tile of a structure's footprint.
static func centre(s: Structure) -> Vector2i:
	return s.tile + s.footprint / 2


## True when a finished structure has power at its centre.
static func powered(w: World, s: Structure) -> bool:
	return SimCoverage.covered(w, s.town_id, "power", centre(s))


## Whether a building needs power to run (buildings.json `needs_power`).
static func needs_power(b: Dictionary) -> bool:
	return bool(b.get("needs_power", false))


## Closed: unpaid upkeep (economy.md §3a) or no power for a building that
## needs it. Closed buildings give no coverage, output, knowledge or coins.
static func closed(w: World, s: Structure) -> bool:
	var b := SimCatalog.building(s.type)
	if int(b.get("upkeep", 0)) > 0 and SimCoins.paused(w, w.towns.get(s.town_id)):
		return true
	return needs_power(b) and s.state == Structure.State.DONE and not powered(w, s)


## Why a structure is closed ("" when open), for the inspector.
static func closed_reason(w: World, s: Structure) -> String:
	var b := SimCatalog.building(s.type)
	if int(b.get("upkeep", 0)) > 0 and SimCoins.paused(w, w.towns.get(s.town_id)):
		return "Closed: the town can't pay the upkeep"
	if needs_power(b) and s.state == Structure.State.DONE and not powered(w, s):
		return "Closed: no power"
	return ""


static func sv(key: String, fallback: float) -> float:
	return SimCatalog.balf("services." + key, fallback)


# --- Daily pressures (12:49, with ECON's late rules) ----------------------------

## Fires where no station guards (from the industrial city), crime in dense
## districts without safety (from the electric city), repairs.
static func daily(w: World, town: Town) -> void:
	var repair := sv("condition_repair_per_day", 5.0)
	var fire_on := town.tier >= int(sv("fire_from_stage", 6.0))
	var crime_on := town.tier >= int(sv("crime_from_stage", 7.0))
	var uncovered_tenants := 0
	for sid in SimTowns.index(w, town.id)["all"]:
		var s: Structure = w.structures[sid]
		if s.state != Structure.State.DONE:
			continue
		if s.condition < 100.0:
			s.condition = minf(100.0, s.condition + repair)
		if not fire_on:
			continue
		var b := SimCatalog.building(s.type)
		var dense := SimCatalog.is_home(b) and s.level >= 5
		if not dense and not bool(b.get("fire_risk", false)):
			continue
		if SimCoverage.covered(w, town.id, "safety", centre(s)) or SimCoverage.covered(w, town.id, "safety", s.entrance):
			continue
		if dense:
			uncovered_tenants += s.tenants
		var roll := float(absi(SimRng.hash_ints(w.seed ^ 0x5eed, s.id, w.day())) % 100000) / 100000.0
		if roll < sv("fire_chance", 0.012):
			_fire(w, town, s)
	if crime_on and uncovered_tenants > 0:
		var loss := int(floor(float(uncovered_tenants) / 100.0 * sv("crime_coins_per_100", 3.0)))
		if loss > 0:
			SimEconomy.spend(w, town, "crime", loss)


static func _fire(w: World, town: Town, s: Structure) -> void:
	s.condition = maxf(10.0, s.condition - sv("fire_damage", 35.0))
	var lost := int(floor(float(s.tenants) * sv("fire_tenant_loss", 0.25)))
	s.tenants -= lost
	var hurt: Array = []
	for hid in World.sorted_ids(w.households):
		var hh: Household = w.households[hid]
		if hh.home_id != s.id:
			continue
		for p in SimTowns.members(w, hh):
			SimEcon.add_mood(w, p, "Our home burned", sv("fire_mood", -10.0), int(sv("fire_mood_hours", 48.0)))
			SimEcon.remember(w, p, "A fire broke out in our home")
			hurt.append(p.id)
	town.stats["fires"] = int(town.stats.get("fires", 0)) + 1
	w.structures_revision += 1
	var name := SimHomes.name_of(s) if SimCatalog.is_home(SimCatalog.building(s.type)) else str(SimCatalog.building(s.type).get("name", s.type))
	SimEcon.event(w, "fire", town.id, "Fire in the %s of %s! No fire station is near (%d tenants moved out)" % [name.to_lower(), town.name, lost],
		hurt, [], {"structure": s.id, "tile": centre(s), "tenants_lost": lost})


## Happiness terms of the later services for one resident (SimHooks):
## transport, power at dense homes, crime.
static func happiness_terms(w: World, town: Town, home: Structure, cov: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if home == null:
		return out
	if town.tier >= int(sv("transport_from_stage", 6.0)) and bool(cov.get("transport", false)):
		out.append({"label": "Trains and trams nearby", "value": sv("transport_mood", 3.0)})
	if home.level >= 6 and not bool(cov.get("power", false)):
		out.append({"label": "No electricity", "value": sv("no_power_mood", -6.0)})
	if town.tier >= int(sv("crime_from_stage", 7.0)) and home.level >= 5 and not bool(cov.get("safety", false)):
		out.append({"label": "Crime in the streets", "value": sv("crime_mood", -4.0)})
	return out
