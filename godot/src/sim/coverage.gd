class_name SimCoverage
extends RefCounted
## Coverage and beauty grids per town (economy.md §2). Grids cover the
## town's territory window and are rebuilt only when the set of finished
## structures of the town (or its radius) changes. They live in World.cache:
## transient, never saved or synced; clients compute their own.

const KINDS: Array[String] = ["water", "faith", "market", "health", "school", "bakery", "fun", "running_water", "transport",
	"power", "safety"]
const MARGIN := 4
const BEAUTIFUL := 70
## Industry that makes its surroundings less pleasant (beauty penalty).
const NOISE := {"woodcutter": 10, "quarry": 12, "workshop": 8, "mill_bakery": 6, "stockpile": 4, "clay_pit": 10,
	"brickworks": 10, "iron_mine": 14, "smithy": 10, "sand_pit": 8, "glassworks": 8, "sheep_farm": 3, "weaver": 4,
	"factory": 12, "coal_mine": 14, "steel_mill": 16, "cement_works": 14, "power_plant": 14, "rail_station": 4}


## The cached grids of a town (rebuilt on demand):
## { sig, origin: Vector2i, size: Vector2i, grids: { kind: PackedByteArray }, homes: {}, beautiful: int }.
static func data(w: World, town_id: int) -> Dictionary:
	var town: Town = w.towns.get(town_id)
	if town == null:
		return {}
	var key := "cov_%d" % town_id
	var cached: Dictionary = w.cache.get(key, {})
	if not cached.is_empty() and int(cached["rev"]) == w.structures_revision and int(cached["radius"]) == town.radius:
		return cached
	# Revision moved: rebuild only if the finished set changed.
	var done := PackedInt32Array()
	# Where each finished structure stands, too: a lifted building keeps
	# its id but must take its coverage along.
	var at := PackedInt32Array()
	for sid in SimTowns.index(w, town_id)["all"]:
		var st: Structure = w.structures[sid]
		if st.state == Structure.State.DONE:
			done.append(sid if not st.consecrated else -sid)
			at.append(st.tile.x)
			at.append(st.tile.y)
			at.append(st.rotation)
	var sig := "%d|%d|%d|%d|%s|%s" % [town.radius, w.nature_revision, hash(done), hash(at), SimCoins.paused(w, town),
		_reach_sig(w, town)]
	if not cached.is_empty() and str(cached["sig"]) == sig:
		cached["rev"] = w.structures_revision
		return cached
	var out := _build(w, town, done)
	out["sig"] = sig
	out["rev"] = w.structures_revision
	out["radius"] = town.radius
	w.cache[key] = out
	return out


## Coverage radius multipliers from techs and landmark bonuses, per kind.
static func _reach(w: World, town: Town) -> Dictionary:
	var fx := SimProgress.effects(w, town)
	var all := float(fx.get("coverage.all", 0.0))
	var out := {}
	for k in KINDS:
		out[k] = maxf(0.2, 1.0 + all + float(fx.get("coverage." + k, 0.0)))
	return out


static func _reach_sig(w: World, town: Town) -> String:
	var r := _reach(w, town)
	var parts: Array[String] = []
	for k in KINDS:
		parts.append(str(snappedf(float(r[k]), 0.01)))
	return ",".join(parts)


static func _build(w: World, town: Town, done: PackedInt32Array) -> Dictionary:
	var r := town.radius + MARGIN
	var o := Vector2i(maxi(0, town.center.x - r), maxi(0, town.center.y - r))
	var e := Vector2i(mini(w.size, town.center.x + r + 1), mini(w.size, town.center.y + r + 1))
	var sz := e - o
	var n := sz.x * sz.y
	var grids := {}
	for k in KINDS:
		var g := PackedByteArray()
		g.resize(n)
		grids[k] = g
	var beauty := PackedFloat32Array()
	beauty.resize(n)
	var reach := _reach(w, town)
	var closed := SimCoins.paused(w, town)
	# Power first (simulation.md §16d): plants, and the lines connected to one.
	var net: Dictionary = SimServices.power_network(w, town.id)
	var power: PackedByteArray = grids["power"]
	for sid in net["plants"]:
		var s: Structure = w.structures[sid]
		var c := Vector2(s.tile) + Vector2(s.footprint) * 0.5 - Vector2(0.5, 0.5)
		_stamp_max(power, o, sz, c, float((SimCatalog.building(s.type).get("coverage", {}) as Dictionary).get("power", 0)) 			* float(reach.get("power", 1.0)))
	for sid in net["lines"]:
		var s: Structure = w.structures[sid]
		_stamp_max(power, o, sz, Vector2(s.tile), float(SimCatalog.building(s.type).get("power_reach", 5)) * float(reach.get("power", 1.0)))
	for sid in done:
		# Consecrated structures carry a negative id in the signature list.
		var s: Structure = w.structures[absi(sid)]
		var b := SimCatalog.building(s.type)
		var c := Vector2(s.tile) + Vector2(s.footprint) * 0.5 - Vector2(0.5, 0.5)
		var cov: Dictionary = b.get("coverage", {})
		if closed and int(b.get("upkeep", 0)) > 0:
			cov = {}   # unpaid upkeep: the service is closed
		elif SimServices.needs_power(b) and _local(power, o, sz, SimServices.centre(s)) == 0:
			cov = {}   # no power: closed
		elif b.has("transport_reach"):
			_stamp_max(grids["transport"], o, sz, c, float(b["transport_reach"]) * float(reach.get("transport", 1.0)))
		for k in cov:
			if grids.has(k) and k != "power":
				_stamp_max(grids[k], o, sz, c, float(cov[k]) * float(reach.get(k, 1.0)))
		var bv := float(b.get("beauty", 0))
		if s.consecrated and not cov.has("faith"):
			# A holy site (consecrated garden or fountain).
			_stamp_max(grids["faith"], o, sz, c, SimPowers.pv("power_consecrate", "holy_site_radius", 12.0))
			bv += SimPowers.pv("power_consecrate", "holy_site_beauty", 10.0)
		if bv > 0.0:
			_stamp_add(beauty, o, sz, c, bv * 0.6 + 2.0, bv * 2.5)
		if NOISE.has(s.type):
			_stamp_add(beauty, o, sz, c, 4.0 + float(maxi(s.footprint.x, s.footprint.y)) * 0.5, -float(NOISE[s.type]))
	# Nature: trees within 3 tiles (+2 each, max +12), water within 4 (+8);
	# cached per window and terrain/nature revision (SIM wave 3 perf).
	var nature := _nature(w, town.id, o, sz)
	var base: PackedFloat32Array = nature["base"]
	var kind: PackedByteArray = nature["kind"]   # 0 land, 1 water, 2 road
	var g_beauty := PackedByteArray()
	g_beauty.resize(n)
	var beautiful := 0
	for i in n:
		var k := kind[i]
		var bv := 0 if k == 1 else clampi(roundi(base[i] + beauty[i]), 0, 100)
		g_beauty[i] = bv
		if bv >= BEAUTIFUL and k == 2:
			beautiful += 1
	grids["beauty"] = g_beauty
	return {"origin": o, "size": sz, "grids": grids, "homes": {}, "beautiful": beautiful}


## The structure-independent part of beauty for a window: 30 + trees +
## water per cell, and the cell kind (land / water / road).
static func _nature(w: World, town_id: int, o: Vector2i, sz: Vector2i) -> Dictionary:
	var key := "cov_nature_%d" % town_id
	var sig := "%s|%s|%d|%d" % [o, sz, w.terrain_revision, w.nature_revision]
	var cached: Dictionary = w.cache.get(key, {})
	if not cached.is_empty() and str(cached["sig"]) == sig:
		return cached
	var trees := w.tree_mask()
	var sw := sz.x + 1
	var tree_sat := PackedInt32Array()
	tree_sat.resize(sw * (sz.y + 1))
	var water_sat := PackedInt32Array()
	water_sat.resize(sw * (sz.y + 1))
	for y in sz.y:
		var row_t := 0
		var row_w := 0
		for x in sz.x:
			var gi := w.index(o.x + x, o.y + y)
			row_t += 1 if trees[gi] != 0 else 0
			row_w += 1 if w.ground[gi] == World.Ground.WATER else 0
			tree_sat[(y + 1) * sw + x + 1] = tree_sat[y * sw + x + 1] + row_t
			water_sat[(y + 1) * sw + x + 1] = water_sat[y * sw + x + 1] + row_w
	var n := sz.x * sz.y
	var base := PackedFloat32Array()
	base.resize(n)
	var kind := PackedByteArray()
	kind.resize(n)
	for y in sz.y:
		for x in sz.x:
			var i := y * sz.x + x
			var v := 30.0 + minf(12.0, 2.0 * float(_box(tree_sat, sz, x, y, 3)))
			if _box(water_sat, sz, x, y, 4) > 0:
				v += 8.0
			base[i] = v
			var gr := w.ground[w.index(o.x + x, o.y + y)]
			kind[i] = 1 if gr == World.Ground.WATER else (2 if gr == World.Ground.ROAD_DIRT or gr == World.Ground.ROAD_PAVED else 0)
	var out := {"sig": sig, "base": base, "kind": kind}
	w.cache[key] = out
	return out


## A grid value at a world tile (0 outside the window).
static func _local(g: PackedByteArray, o: Vector2i, sz: Vector2i, t: Vector2i) -> int:
	var l := t - o
	if l.x < 0 or l.y < 0 or l.x >= sz.x or l.y >= sz.y:
		return 0
	return g[l.y * sz.x + l.x]


## Strongest provider wins: 255 * (1 - d / r), at least 1 inside the radius.
static func _stamp_max(g: PackedByteArray, o: Vector2i, sz: Vector2i, c: Vector2, r: float) -> void:
	var x0 := maxi(0, int(floor(c.x - r)) - o.x)
	var x1 := mini(sz.x - 1, int(ceil(c.x + r)) - o.x)
	var y0 := maxi(0, int(floor(c.y - r)) - o.y)
	var y1 := mini(sz.y - 1, int(ceil(c.y + r)) - o.y)
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var d := Vector2(o.x + x, o.y + y).distance_to(c)
			if d <= r:
				var v := maxi(1, int(255.0 * (1.0 - d / maxf(r, 0.001))))
				var i := y * sz.x + x
				if v > g[i]:
					g[i] = v


## Adds `amount` with a linear falloff to 0 at distance `r`.
static func _stamp_add(g: PackedFloat32Array, o: Vector2i, sz: Vector2i, c: Vector2, r: float, amount: float) -> void:
	var x0 := maxi(0, int(floor(c.x - r)) - o.x)
	var x1 := mini(sz.x - 1, int(ceil(c.x + r)) - o.x)
	var y0 := maxi(0, int(floor(c.y - r)) - o.y)
	var y1 := mini(sz.y - 1, int(ceil(c.y + r)) - o.y)
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var d := Vector2(o.x + x, o.y + y).distance_to(c)
			if d < r:
				g[y * sz.x + x] += amount * (1.0 - d / r)


## Summed-area table ((w+1) x (h+1)) of a per-tile 0/1 value.
static func _sat(w: World, o: Vector2i, sz: Vector2i, value: Callable) -> PackedInt32Array:
	var sw := sz.x + 1
	var t := PackedInt32Array()
	t.resize(sw * (sz.y + 1))
	for y in sz.y:
		var row := 0
		for x in sz.x:
			row += int(value.call(w.index(o.x + x, o.y + y)))
			t[(y + 1) * sw + x + 1] = t[y * sw + x + 1] + row
	return t


## Sum of the box (x-r..x+r, y-r..y+r) clamped to the window.
static func _box(t: PackedInt32Array, sz: Vector2i, x: int, y: int, r: int) -> int:
	var sw := sz.x + 1
	var x0 := maxi(0, x - r)
	var y0 := maxi(0, y - r)
	var x1 := mini(sz.x, x + r + 1)
	var y1 := mini(sz.y, y + r + 1)
	return t[y1 * sw + x1] - t[y0 * sw + x1] - t[y1 * sw + x0] + t[y0 * sw + x0]


# --- Queries -----------------------------------------------------------------

## { origin: Vector2i, size: Vector2i, data: PackedByteArray } of one kind
## (coverage 0..255 or "beauty" 0..100); empty data when unknown.
static func grid(w: World, town_id: int, kind: String) -> Dictionary:
	var dd := data(w, town_id)
	if dd.is_empty() or not (dd["grids"] as Dictionary).has(kind):
		return {"origin": Vector2i.ZERO, "size": Vector2i.ZERO, "data": PackedByteArray()}
	return {"origin": dd["origin"], "size": dd["size"], "data": dd["grids"][kind]}


## Value at a tile (0 outside the town window).
static func at(w: World, town_id: int, kind: String, tile: Vector2i) -> int:
	var dd := data(w, town_id)
	if dd.is_empty():
		return 0
	var o: Vector2i = dd["origin"]
	var sz: Vector2i = dd["size"]
	var l := tile - o
	if l.x < 0 or l.y < 0 or l.x >= sz.x or l.y >= sz.y:
		return 0
	var g: PackedByteArray = (dd["grids"] as Dictionary).get(kind, PackedByteArray())
	return g[l.y * sz.x + l.x] if not g.is_empty() else 0


static func covered(w: World, town_id: int, kind: String, tile: Vector2i) -> bool:
	return at(w, town_id, kind, tile) > 0


## Coverage of a home: { water: bool, faith: bool, ..., beauty: int } (door
## or footprint centre counts), cached until the grids change.
static func home(w: World, home_id: int) -> Dictionary:
	var s: Structure = w.structures.get(home_id)
	if s == null:
		return {}
	var dd := data(w, s.town_id)
	if dd.is_empty():
		return {}
	var homes: Dictionary = dd["homes"]
	if homes.has(home_id):
		return SimShared.apply(w, home_id, homes[home_id])
	var mid := s.tile + s.footprint / 2
	var out := {}
	for k in KINDS:
		out[k] = at(w, s.town_id, k, s.entrance) > 0 or at(w, s.town_id, k, mid) > 0
	out["beauty"] = maxi(at(w, s.town_id, "beauty", s.entrance), at(w, s.town_id, "beauty", mid))
	homes[home_id] = out
	# Services shared by linked neighbour towns (economy.md §6b.5).
	return SimShared.apply(w, home_id, out)


## Homes of a town served by `kind`: Vector2i(covered, total).
static func homes_share(w: World, town_id: int, kind: String) -> Vector2i:
	var n := 0
	var homes: Array = SimTowns.index(w, town_id)["homes"]
	for sid in homes:
		if bool(home(w, sid).get(kind, false)):
			n += 1
	return Vector2i(n, homes.size())


## Road tiles of the town with beauty >= 70 ("a beautiful street").
static func beautiful_tiles(w: World, town_id: int) -> int:
	var dd := data(w, town_id)
	return int(dd.get("beautiful", 0))


## Mean beauty of the town's homes (50 when there are none).
static func mean_home_beauty(w: World, town_id: int) -> float:
	var homes: Array = SimTowns.index(w, town_id)["homes"]
	if homes.is_empty():
		return 50.0
	var sum := 0.0
	for sid in homes:
		sum += float(home(w, sid).get("beauty", 50))
	return sum / float(homes.size())


## L8 image of a grid for UI overlays (origin/size from grid()).
static func overlay(w: World, town_id: int, kind: String) -> Image:
	var g := grid(w, town_id, kind)
	var sz: Vector2i = g["size"]
	if sz.x <= 0 or sz.y <= 0:
		return null
	var bytes: PackedByteArray = (g["data"] as PackedByteArray).duplicate()
	if kind == "beauty":
		for i in bytes.size():
			bytes[i] = mini(255, int(bytes[i]) * 255 / 100)
	return Image.create_from_data(sz.x, sz.y, false, Image.FORMAT_L8, bytes)
