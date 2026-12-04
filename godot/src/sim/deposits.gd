class_name SimDeposits
extends RefCounted
## Resource sites (economy.md §6b.1): deposits of clay, ore, coal, sand,
## fertile soil and river power, placed by worldgen so every town site is
## strong in some and lacks others while all sites have the same total
## value. Chain buildings ask `site_ok` (the one placement rule for buildings
## with `needs_nearby: <kind>`); everything here is pure and deterministic.
##
## World.deposits: [{ id, kind, tile: Vector2i, radius, grade (1 poor, 2 rich), site (-1 wild) }]

const KINDS: Array[String] = ["clay", "ore", "coal", "sand", "fertile", "river"]
const NONE := Vector2i(-1, -1)


static func cfg(key: String, fallback: Variant) -> Variant:
	return SimEconData.get_value("economy.coop.deposits." + key, fallback)


## Deposit kinds from the data (fallback: KINDS).
static func kinds() -> Array[String]:
	var out: Array[String] = []
	for k in cfg("kinds", KINDS):
		out.append(str(k))
	return out


# --- Generation ---------------------------------------------------------------------

## Places the deposits of a freshly generated (or loaded, older) world. Uses
## its own random stream, so terrain, sites and every other stream stay as
## they were. Deterministic for the terrain and the sites.
static func generate(w: World) -> void:
	w.deposits.clear()
	if w.town_sites.is_empty() or w.ground.size() != w.size * w.size:
		return
	var r := RandomNumberGenerator.new()
	r.seed = SimRng.derive_seed(w.seed, "deposits")
	var ks := kinds()
	var n := ks.size()
	var order: Array[String] = ks.duplicate()
	for k in range(n - 1, 0, -1):
		var j := r.randi_range(0, k)
		var tmp := order[k]
		order[k] = order[j]
		order[j] = tmp
	var grades: Array[int] = []
	for g in cfg("grades", [2, 2, 1, 1, 0, 0]):
		grades.append(int(g))
	while grades.size() < n:
		grades.append(0)
	var sites: Array = w.town_sites.duplicate()
	sites.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["id"]) < int(b["id"]))
	for site: Dictionary in sites:
		var sid := int(site["id"])
		var grade := {}
		for k in n:
			grade[order[(2 * sid + k) % n]] = grades[k]
		# Every kind gets a spot candidate (fixed random use per site).
		var spots := {}
		for kind in ks:
			spots[kind] = _best_spot(w, kind, site["tile"], int(site["radius"]), r)
		# A kind the land can't hold swaps grades with a placeable missing one.
		for kind in ks:
			if int(grade[kind]) > 0 and spots[kind] == NONE:
				for other in ks:
					if int(grade[other]) == 0 and spots[other] != NONE:
						grade[other] = grade[kind]
						grade[kind] = 0
						break
		for kind in ks:
			var g := int(grade[kind])
			if g > 0 and spots[kind] != NONE:
				_add(w, kind, spots[kind], g, sid)
	# Wild deposits on open land between the sites, for daughter towns.
	var wild := roundi(float(sites.size()) * float(cfg("wild_per_site", 0.5)))
	for k in wild:
		var kind := ks[r.randi_range(0, n - 1)]
		for attempt in 80:
			var t := Vector2i(r.randi_range(4, w.size - 5), r.randi_range(4, w.size - 5))
			if not _dry(w, t) or _near_site(w, t):
				continue
			if _score(w, kind, t) <= 0.0:
				continue
			_add(w, kind, t, 1, -1)
			break


## Solo and rival-gods valleys: every town site holds every kind (the
## missing ones are added poor, grade 1, on the best land for them, else any
## dry tile of the site's ring); co-op valleys keep their unequal sites (the
## reason to trade). Idempotent and deterministic (own random stream); also
## run on load, so older solo/rival saves get the missing kinds.
static func complete_kinds(w: World) -> void:
	if w.mode == "coop" or w.town_sites.is_empty() or w.ground.size() != w.size * w.size:
		return
	var r := RandomNumberGenerator.new()
	r.seed = SimRng.derive_seed(w.seed, "deposits_all")
	var sites: Array = w.town_sites.duplicate()
	sites.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["id"]) < int(b["id"]))
	for site: Dictionary in sites:
		var sid := int(site["id"])
		var have := {}
		for d in w.deposits:
			if int(d["site"]) == sid and int(d["grade"]) > 0:
				have[str(d["kind"])] = true
		for kind in kinds():
			if have.has(kind):
				continue
			var t := _best_spot(w, kind, site["tile"], int(site["radius"]), r)
			if t == NONE:
				t = _any_dry(w, site["tile"], int(site["radius"]), r)
			if t != NONE:
				_add(w, kind, t, 1, sid)


## A dry tile in the site's deposit ring (NONE after 64 tries).
static func _any_dry(w: World, center: Vector2i, radius: int, r: RandomNumberGenerator) -> Vector2i:
	var ring: Array = cfg("ring", [0.35, 0.85])
	for k in 64:
		var a := r.randf() * TAU
		var d := lerpf(float(ring[0]), float(ring[1]), sqrt(r.randf())) * float(radius)
		var t := center + Vector2i(roundi(cos(a) * d), roundi(sin(a) * d))
		if _dry(w, t):
			return t
	return NONE


static func _add(w: World, kind: String, tile: Vector2i, grade: int, site: int) -> void:
	var radius := int(cfg("rich_radius", 5)) if grade >= 2 else int(cfg("poor_radius", 3))
	w.deposits.append({"id": w.deposits.size() + 1, "kind": kind, "tile": tile, "radius": radius, "grade": grade, "site": site})


static func _near_site(w: World, t: Vector2i) -> bool:
	for s in w.town_sites:
		if Vector2(t - (s["tile"] as Vector2i)).length() < float(int(s["radius"]) + 4):
			return true
	return false


static func _dry(w: World, t: Vector2i) -> bool:
	if not w.in_bounds(t.x, t.y):
		return false
	var g := w.ground[w.index(t.x, t.y)]
	return g != World.Ground.WATER and g != World.Ground.ROCK


## The best of `samples` seeded candidates in the site's ring, NONE if the
## land there can't hold this kind.
static func _best_spot(w: World, kind: String, center: Vector2i, radius: int, r: RandomNumberGenerator) -> Vector2i:
	var ring: Array = cfg("ring", [0.35, 0.85])
	var lo := float(ring[0])
	var hi := float(ring[1])
	var best := NONE
	var best_s := 0.0
	for k in int(cfg("samples", 48)):
		var a := r.randf() * TAU
		var d := lerpf(lo, hi, sqrt(r.randf())) * float(radius)
		var t := center + Vector2i(roundi(cos(a) * d), roundi(sin(a) * d))
		if not _dry(w, t):
			continue
		var s := _score(w, kind, t)
		if s > best_s:
			best_s = s
			best = t
	return best


## How well a tile suits a kind (0 = not at all).
static func _score(w: World, kind: String, t: Vector2i) -> float:
	match kind:
		"clay":
			# Banks of rivers and lakes are best; dry clay soil on flat land will do.
			var water := _count(w, t, 4, "water")
			return maxf(0.1, minf(12.0, float(water)) + 4.0 - w.slope_at(t.x, t.y) - (3.5 if water == 0 else 0.0))
		"sand":
			var water := _count(w, t, 3, "water")
			var sand := _count(w, t, 3, "sand")
			return maxf(0.1, float(mini(12, water) + 2 * sand) + 2.0 - w.slope_at(t.x, t.y))
		"ore":
			var rock := _count(w, t, 5, "rock")
			return 0.0 if rock == 0 else float(mini(30, rock)) + 1.0
		"coal":
			var rock := _count(w, t, 6, "rock")
			return 0.0 if rock == 0 else float(mini(30, rock)) + w.height_at(t.x, t.y) * 0.3 + 1.0
		"fertile":
			var f := float(w.fertility[w.index(t.x, t.y)])
			return maxf(0.1, f / 25.0 + 1.0 - 2.0 * w.slope_at(t.x, t.y))
		"river":
			var water := _count(w, t, 2, "water")
			return 0.0 if water == 0 else float(water) + 1.0
	return 0.0


static func _count(w: World, t: Vector2i, r: int, what: String) -> int:
	var rocks := w.rock_mask() if what == "rock" else PackedByteArray()
	var n := 0
	for y in range(t.y - r, t.y + r + 1):
		for x in range(t.x - r, t.x + r + 1):
			if not w.in_bounds(x, y):
				continue
			var i := w.index(x, y)
			var g := w.ground[i]
			match what:
				"water":
					if g == World.Ground.WATER:
						n += 1
				"sand":
					if g == World.Ground.SAND:
						n += 1
				"rock":
					if g == World.Ground.ROCK or rocks[i] != 0:
						n += 1
	return n


# --- Queries -------------------------------------------------------------------------

## Best grade (0 none, 1 poor, 2 rich) of a `kind` deposit whose patch,
## widened by `reach` tiles, touches the footprint at `tile` (top-left).
static func grade_near(w: World, kind: String, tile: Vector2i, fp: Vector2i = Vector2i.ONE) -> int:
	var reach := float(cfg("reach", 2))
	var rect := Rect2(Vector2(tile), Vector2(fp))
	var best := 0
	for d in w.deposits:
		if str(d["kind"]) != kind:
			continue
		var c := Vector2(d["tile"] as Vector2i) + Vector2(0.5, 0.5)
		var near := Vector2(clampf(c.x, rect.position.x, rect.end.x), clampf(c.y, rect.position.y, rect.end.y))
		if near.distance_to(c) <= float(int(d["radius"])) + reach:
			best = maxi(best, int(d["grade"]))
	return best


## True when a building needing deposit `kind` may stand on the footprint.
## Unknown kinds (not a deposit) never block.
static func site_ok(w: World, kind: String, tile: Vector2i, fp: Vector2i) -> bool:
	if not kinds().has(kind):
		return true
	return grade_near(w, kind, tile, fp) > 0


## Placement code for a missing deposit ("needs_clay", ...).
static func fail_code(kind: String) -> String:
	return "needs_" + kind


## Output factor of a chain building on this footprint (0 without a deposit).
static func yield_factor(w: World, kind: String, tile: Vector2i, fp: Vector2i) -> float:
	var y: Array = cfg("yield", [0.0, 0.7, 1.0])
	return float(y[clampi(grade_near(w, kind, tile, fp), 0, y.size() - 1)])


## Extra output share of a finished building from the deposit under it
## (farm fields on fertile soil, mills and workshops at river power).
static func bonus(w: World, s: Structure) -> float:
	var map: Dictionary = cfg("bonus", {})
	if not map.has(s.type) or w.deposits.is_empty():
		return 0.0
	var key := "dep_bonus"
	var cache: Dictionary = w.cache.get(key, {})
	var ck := "%d_%d_%d" % [s.id, s.tile.x, s.tile.y]
	if not cache.has(ck):
		var values: Array = cfg("bonus_value", [0.0, 0.1, 0.2])
		var g := grade_near(w, str(map[s.type]), s.tile, s.footprint)
		cache[ck] = float(values[clampi(g, 0, values.size() - 1)])
		w.cache[key] = cache
	return float(cache[ck])


## Deposits whose patch covers `tile`.
static func at(w: World, tile: Vector2i) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for d in w.deposits:
		if Vector2(tile - (d["tile"] as Vector2i)).length() <= float(int(d["radius"])):
			out.append(d)
	return out


## {kind: grade} of the deposits that belong to a town site (missing kinds absent).
static func of_site(w: World, site_id: int) -> Dictionary:
	var out := {}
	for d in w.deposits:
		if int(d["site"]) == site_id:
			out[str(d["kind"])] = maxi(int(out.get(str(d["kind"]), 0)), int(d["grade"]))
	return out


## {kind: grade} of every deposit inside a town's territory.
static func of_town(w: World, town: Town) -> Dictionary:
	var out := {}
	if town == null:
		return out
	for d in w.deposits:
		if Vector2((d["tile"] as Vector2i) - town.center).length() <= float(town.radius):
			out[str(d["kind"])] = maxi(int(out.get(str(d["kind"]), 0)), int(d["grade"]))
	return out


## Total value of a site: the sum of its grades (equal for every site).
static func site_value(w: World, site_id: int) -> int:
	var n := 0
	var g := of_site(w, site_id)
	for k in g:
		n += int(g[k])
	return n


## Readable summary of {kind: grade}: "Rich: clay, ore · Poor: sand · None: river power".
static func describe(grades: Dictionary) -> String:
	var rich: Array[String] = []
	var poor: Array[String] = []
	var none: Array[String] = []
	for k in kinds():
		var g := int(grades.get(k, 0))
		if g >= 2:
			rich.append(name_of(k))
		elif g == 1:
			poor.append(name_of(k))
		else:
			none.append(name_of(k))
	var parts: Array[String] = []
	if not rich.is_empty():
		parts.append("Rich: " + ", ".join(rich))
	if not poor.is_empty():
		parts.append("Poor: " + ", ".join(poor))
	if not none.is_empty():
		parts.append("None: " + ", ".join(none))
	return " · ".join(parts)


static func name_of(kind: String) -> String:
	match kind:
		"fertile":
			return "fertile soil"
		"river":
			return "river power"
		"ore":
			return "iron ore"
	return kind
