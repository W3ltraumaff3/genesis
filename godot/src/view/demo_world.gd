class_name DemoWorld
extends RefCounted
## A hand-composed demo valley for the view when no simulation is running:
## noise hills around a sheltered basin, a meandering river and a pond,
## forests, a village of varied buildings in different construction stages and
## villagers walking and working along the paths. Fills only contract fields
## (World/Town/Household/Person/Structure), so the view renders it exactly like
## a real or networked world. `step()` advances a tiny scripted "simulation"
## (time of day and walking routes) for a living picture.

const G := World.Ground

var world: World
var rng := RandomNumberGenerator.new()
## Per person id: {"route": PackedVector2Array, "seg": int, "t": float, "speed": float, "mode": String}
var _routes: Dictionary = {}
var _occupied: Dictionary = {}   ## Vector2i -> structure id
var _road_tiles: Dictionary = {} ## Vector2i -> true
var _step_count := 0
var center := Vector2i(92, 100)
var river_offset := 0.0


static func create(world_seed := 7, size := World.SIZE_VALLEY) -> DemoWorld:
	var d := DemoWorld.new()
	d._build(world_seed, size)
	return d


func river_x(y: float) -> float:
	var s := float(world.size)
	return s * 0.665 + 13.0 * sin(y * 0.045 + 0.4) + 5.0 * sin(y * 0.11 + 1.0) + river_offset


func _build(world_seed: int, size: int) -> void:
	rng.seed = world_seed
	world = World.new()
	world.seed = world_seed
	world.size = size
	world.water_level = 10.0
	world.tick = 10 * World.TICKS_PER_HOUR
	var scale := float(size) / 192.0
	center = Vector2i(roundi(92 * scale), roundi(100 * scale))
	_terrain(world_seed)
	_village()
	_flatten_sites()
	_classify_ground()
	_nature()
	_people()
	world.terrain_revision += 1
	world.structures_revision += 1


# --- terrain -------------------------------------------------------------

func _terrain(world_seed: int) -> void:
	var n := world.size * world.size
	world.height.resize(n)
	world.ground.resize(n)
	world.fertility.resize(n)
	var hills := FastNoiseLite.new()
	hills.seed = world_seed
	hills.frequency = 0.018
	hills.fractal_octaves = 4
	var detail := FastNoiseLite.new()
	detail.seed = world_seed + 1
	detail.frequency = 0.07
	detail.fractal_octaves = 2
	var fert := FastNoiseLite.new()
	fert.seed = world_seed + 2
	fert.frequency = 0.04
	var c := Vector2(center)
	var pond := pond_center()
	for y in world.size:
		var rx := river_x(float(y))
		for x in world.size:
			var p := Vector2(x, y)
			# Basin: floor near the village, hills rising outwards.
			var d := p.distance_to(c + Vector2(4, -6))
			var rise := smoothstep(30.0, 92.0, d)
			var hn := hills.get_noise_2d(x, y) * 0.5 + 0.5
			var h := 12.2 + detail.get_noise_2d(x, y) * 0.6 + hills.get_noise_2d(x * 0.6, y * 0.6) * 1.4
			h += rise * (14.0 + hn * 34.0)
			# A ridge behind the chapel (north-west) as a backdrop.
			h += 22.0 * exp(-pow(p.distance_to(c + Vector2(-38, -58)) / 30.0, 2.0))
			# Gentle rise for the chapel hill.
			h += 2.4 * exp(-pow(p.distance_to(c + Vector2(-2, -27)) / 9.0, 2.0))
			# River valley: hills give way along the river.
			var dr := absf(float(x) - rx)
			var valley := smoothstep(4.0, 26.0, dr)
			h = lerpf(minf(h, 11.6 + rise * 6.0), h, valley)
			# River bed.
			var w := 3.2 + 0.8 * sin(y * 0.07)
			if dr < w + 2.5:
				var t := clampf(dr / (w + 2.5), 0.0, 1.0)
				var bed := world.water_level - 1.6 * (1.0 - t * t) + 0.55 * t * t
				h = minf(h, lerpf(bed, h, smoothstep(0.55, 1.0, t)))
			# Pond.
			var dp := p.distance_to(pond) / (7.0 + 1.5 * sin(atan2(y - pond.y, x - pond.x) * 3.0))
			if dp < 1.6:
				var bed2 := world.water_level - 1.3 * (1.0 - dp * dp) + 0.5 * dp
				h = minf(h, lerpf(bed2, h, smoothstep(0.85, 1.6, dp)))
			var i := world.index(x, y)
			world.height[i] = h
			var f := 150.0 + fert.get_noise_2d(x, y) * 90.0 - rise * 40.0
			f += 60.0 * (1.0 - smoothstep(2.0, 12.0, minf(dr, p.distance_to(pond))))
			world.fertility[i] = clampi(int(f), 0, 255)


func pond_center() -> Vector2:
	return Vector2(center) + Vector2(-30, 16) * float(world.size) / 192.0


func _classify_ground() -> void:
	var meadow := FastNoiseLite.new()
	meadow.seed = world.seed + 5
	meadow.frequency = 0.035
	var s := world.size
	for y in s:
		for x in s:
			var i := world.index(x, y)
			var h := world.height[i]
			var g := G.GRASS
			var slope := 0.0
			for o in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				slope = maxf(slope, absf(world.height_at(x + o.x, y + o.y) - h))
			if h < world.water_level:
				g = G.WATER
			elif h < world.water_level + 0.45 and _near_water(x, y, 2):
				g = G.SAND
			elif slope > 1.7 or (h > 44.0 and meadow.get_noise_2d(x * 2, y * 2) > 0.1):
				g = G.ROCK
			elif meadow.get_noise_2d(x, y) > 0.25:
				g = G.MEADOW
			elif meadow.get_noise_2d(x + 300, y) > 0.55 and h > 13.0:
				g = G.DIRT
			world.ground[i] = g
	# Structures paint their ground.
	for id in world.structures:
		var st: Structure = world.structures[id]
		var g2 := -1
		if ViewCatalog.is_road(st.type) and world.height[world.index(st.tile.x, st.tile.y)] < world.water_level:
			continue
		match st.type:
			"road_dirt": g2 = G.ROAD_DIRT
			"road_paved": g2 = G.ROAD_PAVED
			"farm_field": g2 = G.FIELD
		for yy in range(st.tile.y, st.tile.y + st.footprint.y):
			for xx in range(st.tile.x, st.tile.x + st.footprint.x):
				if not world.in_bounds(xx, yy):
					continue
				var j := world.index(xx, yy)
				if g2 >= 0:
					world.ground[j] = g2
				elif world.ground[j] == G.MEADOW or world.ground[j] == G.ROCK:
					world.ground[j] = G.GRASS


func _near_water(x: int, y: int, r: int) -> bool:
	for yy in range(y - r, y + r + 1):
		for xx in range(x - r, x + r + 1):
			if world.in_bounds(xx, yy) and world.height[world.index(xx, yy)] < world.water_level:
				return true
	return false


func _flatten_sites() -> void:
	# Flatten each footprint (plus a soft margin) to its mean height.
	for id in world.structures:
		var st: Structure = world.structures[id]
		if ViewCatalog.is_road(st.type):
			continue
		var sum := 0.0
		var cnt := 0
		for yy in range(st.tile.y, st.tile.y + st.footprint.y):
			for xx in range(st.tile.x, st.tile.x + st.footprint.x):
				sum += world.height_at(xx, yy)
				cnt += 1
		var target := maxf(sum / float(maxi(cnt, 1)), world.water_level + 0.6)
		var m := 2
		for yy in range(st.tile.y - m, st.tile.y + st.footprint.y + m):
			for xx in range(st.tile.x - m, st.tile.x + st.footprint.x + m):
				if not world.in_bounds(xx, yy):
					continue
				var dx := maxi(maxi(st.tile.x - xx, xx - (st.tile.x + st.footprint.x - 1)), 0)
				var dy := maxi(maxi(st.tile.y - yy, yy - (st.tile.y + st.footprint.y - 1)), 0)
				var d := maxi(dx, dy)
				var k := 1.0 if d == 0 else (0.6 if d == 1 else 0.25)
				var i := world.index(xx, yy)
				world.height[i] = lerpf(world.height[i], target, k)
	# Smooth road tiles a little so paths don't zig-zag in height (bridges
	# keep the river below them).
	for t in _road_tiles:
		var v: Vector2i = t
		if world.height[world.index(v.x, v.y)] < world.water_level + 0.2:
			continue
		var acc := 0.0
		for o in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			acc += world.height_at(v.x + o.x, v.y + o.y)
		var i2 := world.index(v.x, v.y)
		world.height[i2] = maxf(acc / 5.0, world.water_level + 0.35)


# --- village -------------------------------------------------------------

func _add(type: String, tile: Vector2i, rot := 0, stage := 3) -> Structure:
	var size := ViewCatalog.size_of(type)
	var fp := Vector2i(size.y, size.x) if rot % 2 == 1 else size
	for yy in range(tile.y, tile.y + fp.y):
		for xx in range(tile.x, tile.x + fp.x):
			if not world.in_bounds(xx, yy) or _occupied.has(Vector2i(xx, yy)):
				return null
	var st := Structure.new()
	st.id = world.new_id()
	st.type = type
	st.town_id = 1
	st.tile = tile
	st.rotation = rot
	st.footprint = fp
	st.stage = stage
	st.state = Structure.State.DONE if stage >= 3 else Structure.State.BUILDING
	st.progress = 1.0 if stage >= 3 else float(stage) / 3.0 + 0.1
	st.variant_seed = rng.randi()
	st.condition = rng.randf_range(70.0, 100.0)
	if stage < 3:
		st.delivered = {"wood": 8 + stage * 4, "stone": 4 + stage * 2}
	world.structures[st.id] = st
	for yy in range(tile.y, tile.y + fp.y):
		for xx in range(tile.x, tile.x + fp.x):
			_occupied[Vector2i(xx, yy)] = st.id
	if ViewCatalog.is_road(type):
		_road_tiles[tile] = true
	return st


func _road(a: Vector2i, b: Vector2i, type := "road_dirt", wobble := 0.0) -> void:
	var steps := maxi(absi(b.x - a.x), absi(b.y - a.y))
	var last := Vector2i(-999, -999)
	for i in steps + 1:
		var t := float(i) / float(maxi(steps, 1))
		var p := Vector2(a).lerp(Vector2(b), t)
		if wobble > 0.0:
			var side := Vector2(-(b.y - a.y), b.x - a.x).normalized()
			p += side * sin(t * PI * 2.0 + float(a.x)) * wobble
		var tile := Vector2i(roundi(p.x), roundi(p.y))
		if last.x > -999 and tile.x != last.x and tile.y != last.y:
			_add(type, Vector2i(tile.x, last.y))   # keep paths 4-connected
		_add(type, tile)
		last = tile


func _village() -> void:
	var town := Town.new()
	town.id = 1
	town.name = "Stonehollow"
	town.center = center
	town.tier = Town.Tier.VILLAGE
	town.treasury = 1200
	town.stock = {"food": 120, "wood": 80, "stone": 60, "tools": 12}
	world.towns[1] = town
	world.town_sites = [{"id": 1, "tile": center, "radius": 24, "score": 1.0}]
	var c := center
	var o := func(dx: int, dy: int) -> Vector2i: return c + Vector2i(dx, dy)
	# Landmarks and plaza.
	_add("chapel", o.call(-3, -30), 0)
	_add("fountain", o.call(-1, -1), 0)
	_add("market", o.call(2, 1), 0)
	_add("well", o.call(-4, -3), 0)
	# North of the plaza.
	_add("tavern", o.call(-5, -8), 0)
	_add("townhouse", o.call(1, -9), 0, 2)
	_add("house", o.call(4, -8), 0)
	# West of the plaza.
	_add("cottage", o.call(-9, -4), 3)
	_add("house", o.call(-10, 2), 3)
	# East of the plaza.
	_add("healer", o.call(7, -4), 1)
	_add("workshop", o.call(7, 2), 1)
	# South of the plaza.
	_add("cottage", o.call(-4, 7), 2)
	_add("cottage", o.call(3, 7), 2)
	_add("shrine", o.call(-1, 8), 2)
	# Along the west road.
	_add("cottage", o.call(-17, -3), 0)
	_add("cottage", o.call(-22, -3), 0, 0)
	_add("house", o.call(-18, 3), 2, 1)
	_add("cottage", o.call(-23, 3), 2)
	_add("garden", o.call(-26, -3), 0)
	# Along the chapel road and east road: more homes.
	_add("cottage", o.call(-6, -14), 3)
	_add("house", o.call(2, -16), 1)
	_add("house", o.call(-7, -20), 3)
	_add("cottage", o.call(2, -22), 1)
	_add("cottage", o.call(11, 2), 2)
	_add("house", o.call(15, 2), 2)
	_add("cottage", o.call(-13, 4), 2)
	# Along the east road.
	_add("storehouse", o.call(12, -4), 0)
	_add("woodcutter", o.call(9, -18), 0)
	var mx := int(river_x(float(c.y))) - 7
	_add("mill_bakery", Vector2i(mx, c.y - 3), 0)
	# Across the river: a bridge and a small farmstead.
	var ex := int(river_x(float(c.y))) + 9
	_add("cottage", Vector2i(ex + 2, c.y - 4), 0)
	_add("farm_field", Vector2i(ex + 1, c.y + 2), 0)
	_add("farm_field", Vector2i(ex + 6, c.y + 2), 0)
	_add("well", Vector2i(ex + 6, c.y - 2), 0)
	# Fields south, an orchard garden and the quarry in the western hills.
	_add("farm_field", o.call(-10, 13), 0)
	_add("farm_field", o.call(-5, 13), 0)
	_add("farm_field", o.call(3, 13), 0)
	_add("farm_field", o.call(-10, 18), 0)
	_add("farm_field", o.call(8, 13), 0)
	_add("quarry", o.call(-40, -22), 0)
	# Decoration around the plaza.
	for p in [Vector2i(-6, -2), Vector2i(5, -2), Vector2i(-6, 4), Vector2i(6, 5), Vector2i(-2, -8), Vector2i(-1, 6)]:
		_add("lantern", o.call(p.x, p.y))
	for p in [Vector2i(-3, -4), Vector2i(1, -4)]:
		_add("bench", o.call(p.x, p.y))
	for p in [Vector2i(-6, -5), Vector2i(-6, 6), Vector2i(6, -6), Vector2i(-3, 5), Vector2i(2, 5), Vector2i(-13, -1), Vector2i(-12, 2)]:
		_add("flower_bed", o.call(p.x, p.y))
	# Paved plaza.
	for yy in range(-5, 6):
		for xx in range(-5, 6):
			if absi(xx) + absi(yy) <= 8:
				_add("road_paved", o.call(xx, yy))
	# Roads.
	_road(o.call(-6, 0), o.call(-30, 0), "road_dirt", 0.8)
	_road(o.call(6, 0), Vector2i(mx + 1, c.y), "road_dirt", 0.6)
	_road(Vector2i(mx + 1, c.y), Vector2i(ex + 9, c.y), "road_dirt", 0.0)
	_road(o.call(-1, -6), o.call(-2, -26), "road_dirt", 1.2)
	_road(o.call(0, 6), o.call(0, 24), "road_dirt", 0.0)
	_road(o.call(9, -1), o.call(10, -15), "road_dirt", 0.7)
	_road(o.call(-30, 0), o.call(-38, -19), "road_dirt", 1.5)


# --- nature --------------------------------------------------------------

func _nature() -> void:
	var forest := FastNoiseLite.new()
	forest.seed = world.seed + 9
	forest.frequency = 0.03
	forest.fractal_octaves = 3
	var kindn := FastNoiseLite.new()
	kindn.seed = world.seed + 11
	kindn.frequency = 0.05
	var trees := PackedVector2Array()
	var kinds := PackedByteArray()
	var rocks := PackedVector2Array()
	var c := Vector2(center)
	var orchard := c + Vector2(14, 10)
	for y in world.size:
		for x in world.size:
			var i := world.index(x, y)
			var g := world.ground[i]
			if g == G.WATER or g == G.ROAD_DIRT or g == G.ROAD_PAVED or g == G.FIELD:
				continue
			if _near_structure(x, y, 1):
				continue
			var h := world.height[i]
			var p := Vector2(x, y)
			var d := p.distance_to(c)
			var fm := forest.get_noise_2d(x, y) + smoothstep(25.0, 70.0, d) * 0.45 - 0.2
			var jitter := Vector2(rng.randf_range(-0.35, 0.35), rng.randf_range(-0.35, 0.35))
			if g == G.ROCK:
				if rng.randf() < 0.07:
					rocks.append(p + jitter)
				elif rng.randf() < 0.05 and h < 40.0:
					trees.append(p + jitter)
					kinds.append(2)
				continue
			if g == G.SAND:
				if rng.randf() < 0.05:
					rocks.append(p + jitter)
				continue
			var chance := 0.0
			if fm > 0.12 and d > 16.0:
				chance = 0.42 * smoothstep(0.12, 0.35, fm)
				world.ground[i] = G.FOREST_FLOOR if fm > 0.2 else g
			elif d > 9.0:
				chance = 0.012
			if p.distance_to(orchard) < 5.5 and not _near_structure(x, y, 1) and (x + y) % 3 == 0 and x % 2 == 0:
				trees.append(p + jitter * 0.3)
				kinds.append(3)
				continue
			if rng.randf() < chance:
				var k := 0
				var kv := kindn.get_noise_2d(x, y)
				if h > 30.0 + kv * 8.0:
					k = 2
				elif kv > 0.25:
					k = 1
				elif kv < -0.45:
					k = 2
				trees.append(p + jitter)
				kinds.append(k)
			elif rng.randf() < 0.004 and d > 12.0:
				rocks.append(p + jitter)
	world.tree_tiles = trees
	world.tree_kinds = kinds
	world.rock_tiles = rocks


func _near_structure(x: int, y: int, r: int) -> bool:
	for yy in range(y - r, y + r + 1):
		for xx in range(x - r, x + r + 1):
			if _occupied.has(Vector2i(xx, yy)):
				var st: Structure = world.structures[_occupied[Vector2i(xx, yy)]]
				if not ViewCatalog.is_road(st.type) or (xx == x and yy == y):
					return true
	return false


# --- people --------------------------------------------------------------

const FIRST_F := ["Alice", "Mabel", "Edith", "Grace", "Agnes", "Rose", "Hannah", "Clara", "Eleanor", "Matilda"]
const FIRST_M := ["Bertram", "Oswald", "Thomas", "Edwin", "Godfrey", "Peter", "Hugh", "Walter", "George", "Owen"]
const FAMILY := ["Miller", "Ashford", "Brook", "Thorne", "Fenwick", "Hale", "Linden", "Moss"]


func _people() -> void:
	var homes: Array[Structure] = []
	var by_type: Dictionary = {}
	for id in _sorted_ids(world.structures):
		var st: Structure = world.structures[id]
		if not by_type.has(st.type):
			by_type[st.type] = []
		(by_type[st.type] as Array).append(st)
		if (st.type == "cottage" or st.type == "house") and st.stage >= 3:
			homes.append(st)
	var roads: Array[Vector2i] = []
	for t in _road_tiles:
		roads.append(t)
	roads.sort()
	var plaza := Vector2(center)
	var hid := 1
	for home in homes:
		var hh := Household.new()
		hh.id = 100 + hid
		hh.name = FAMILY[hid % FAMILY.size()]
		hh.town_id = 1
		hh.home_id = home.id
		hh.purse = 40
		world.households[hh.id] = hh
		hid += 1
	var plan := [
		# profession, stage, mode, anim
		["farmer", Person.Stage.ADULT, "field", "work_hoe"],
		["farmer", Person.Stage.ADULT, "field", "work_hoe"],
		["farmer", Person.Stage.ADULT, "walk", "carry"],
		["builder", Person.Stage.ADULT, "build", "build"],
		["builder", Person.Stage.ADULT, "build", "build"],
		["builder", Person.Stage.ADULT, "walk", "carry"],
		["merchant", Person.Stage.ADULT, "market", "talk"],
		["merchant", Person.Stage.ADULT, "market", "idle"],
		["woodcutter", Person.Stage.ADULT, "walk", "carry"],
		["woodcutter", Person.Stage.ADULT, "chop", "work_axe"],
		["baker", Person.Stage.ADULT, "walk", "walk"],
		["miner", Person.Stage.ADULT, "walk", "walk"],
		["craftsman", Person.Stage.ADULT, "walk", "walk"],
		["healer", Person.Stage.ELDER, "walk", "walk"],
		["priest", Person.Stage.ELDER, "pray", "pray"],
		["", Person.Stage.ELDER, "bench", "sit"],
		["", Person.Stage.ELDER, "bench", "sit"],
		["", Person.Stage.ADULT, "plaza", "talk"],
		["", Person.Stage.ADULT, "plaza", "talk"],
		["", Person.Stage.CHILD, "play", "play"],
		["", Person.Stage.CHILD, "play", "play"],
		["", Person.Stage.CHILD, "walk", "walk"],
		["teacher", Person.Stage.ADULT, "walk", "walk"],
		["", Person.Stage.TEEN, "walk", "walk"],
		["", Person.Stage.ADULT, "walk", "walk"],
		["", Person.Stage.ADULT, "walk", "carry"],
		["merchant", Person.Stage.ADULT, "walk", "walk"],
		["farmer", Person.Stage.ADULT, "field", "work_hoe"],
		["", Person.Stage.ADULT, "plaza", "eat"],
		["", Person.Stage.TEEN, "plaza", "idle"],
	]
	var hh_ids := _sorted_ids(world.households)
	var fields: Array = by_type.get("farm_field", [])
	var sites: Array[Structure] = []
	for id in _sorted_ids(world.structures):
		var st: Structure = world.structures[id]
		if st.stage < 3 and not ViewCatalog.is_road(st.type):
			sites.append(st)
	var benches: Array = by_type.get("bench", [])
	for i in plan.size():
		var e: Array = plan[i]
		var p := Person.new()
		p.id = world.new_id()
		p.sex = rng.randi_range(0, 1)
		p.first_name = (FIRST_F if p.sex == Person.Sex.FEMALE else FIRST_M)[rng.randi_range(0, 9)]
		p.household_id = hh_ids[i % hh_ids.size()] if not hh_ids.is_empty() else 0
		p.family_name = (world.households[p.household_id] as Household).name if p.household_id != 0 else "Wanderer"
		p.town_id = 1
		p.profession = e[0]
		p.stage = e[1]
		p.appearance_seed = rng.randi()
		p.anim = e[3]
		var mode: String = e[2]
		var pos := plaza
		var route := PackedVector2Array()
		match mode:
			"field":
				var f: Structure = fields[i % fields.size()]
				pos = Vector2(f.tile) + Vector2(rng.randf_range(0.5, 3.0), rng.randf_range(0.5, 3.0))
				route = PackedVector2Array([pos, pos + Vector2(rng.randf_range(-0.8, 0.8), 0.0)])
			"build":
				var s: Structure = sites[i % maxi(sites.size(), 1)] if not sites.is_empty() else null
				if s != null:
					pos = Vector2(s.tile) + Vector2(s.footprint) * 0.5 + Vector2(rng.randf_range(-1.2, 1.2), float(s.footprint.y) * 0.5 + 0.3)
			"market":
				pos = plaza + Vector2(3.0 + rng.randf_range(-1.0, 1.5), 2.0 + rng.randf_range(-0.5, 1.5))
			"chop":
				pos = Vector2(center) + Vector2(13, -19)
			"pray":
				pos = Vector2(center) + Vector2(-1.5, -25.5)
			"bench":
				var b: Structure = benches[i % maxi(benches.size(), 1)] if not benches.is_empty() else null
				pos = Vector2(b.tile) + Vector2(0.0, 0.1) if b != null else plaza
			"plaza", "play":
				pos = plaza + Vector2(rng.randf_range(-4.0, 4.0), rng.randf_range(-4.0, 4.0))
				if mode == "play":
					route = PackedVector2Array([pos, pos + Vector2(rng.randf_range(-3, 3), rng.randf_range(-3, 3))])
			"walk":
				route = _random_route(roads)
				pos = route[0]
		p.pos = pos
		p.prev_pos = pos
		p.facing = rng.randf_range(0.0, TAU)
		p.activity = mode
		world.people[p.id] = p
		if not route.is_empty():
			_routes[p.id] = {"route": route, "seg": 0, "t": rng.randf(), "speed": 0.065 if mode != "field" else 0.01, "mode": mode}
			if mode == "walk":
				var seg := rng.randi_range(0, route.size() - 2)
				_routes[p.id]["seg"] = seg
				p.pos = route[seg].lerp(route[seg + 1], float(_routes[p.id]["t"]))
				p.prev_pos = p.pos
		var hh2: Household = world.households.get(p.household_id, null)
		if hh2 != null:
			hh2.member_ids.append(p.id)


func _random_route(roads: Array[Vector2i]) -> PackedVector2Array:
	# A walk along connected road tiles (greedy random walk without reversing).
	var route := PackedVector2Array()
	if roads.is_empty():
		return PackedVector2Array([Vector2(center), Vector2(center) + Vector2(3, 0)])
	var cur: Vector2i = roads[rng.randi_range(0, roads.size() - 1)]
	var prev := cur
	route.append(Vector2(cur))
	for _i in 60:
		var opts: Array[Vector2i] = []
		for o in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var nb: Vector2i = cur + o
			if _road_tiles.has(nb) and nb != prev:
				opts.append(nb)
		if opts.is_empty():
			break
		prev = cur
		cur = opts[rng.randi_range(0, opts.size() - 1)]
		route.append(Vector2(cur) + Vector2(rng.randf_range(-0.25, 0.25), rng.randf_range(-0.25, 0.25)))
	if route.size() < 2:
		route.append(Vector2(cur) + Vector2(1, 0))
	return route


static func _sorted_ids(d: Dictionary) -> Array[int]:
	var ids: Array[int] = []
	for k in d:
		ids.append(int(k))
	ids.sort()
	return ids


## Advances the scripted demo by one step (call ~10 times per second):
## people move along their routes; every 10 steps the clock advances a minute.
func step(advance_clock := true) -> void:
	_step_count += 1
	if advance_clock and _step_count % 10 == 0:
		world.tick += 1
	for id in _routes:
		var p: Person = world.people[id]
		var r: Dictionary = _routes[id]
		var route: PackedVector2Array = r["route"]
		p.prev_pos = p.pos
		var seg: int = r["seg"]
		var a := route[seg]
		var b := route[(seg + 1) % route.size()]
		var seg_len := maxf(a.distance_to(b), 0.01)
		var t: float = r["t"] + float(r["speed"]) / seg_len
		if t >= 1.0:
			t = 0.0
			seg = (seg + 1) % route.size()
			if seg == route.size() - 1:
				# Walk the route backwards next time round.
				route.reverse()
				r["route"] = route
				seg = 0
			r["seg"] = seg
			a = route[seg]
			b = route[(seg + 1) % route.size()]
		r["t"] = t
		p.pos = a.lerp(b, t)
		var d := b - a
		if d.length_squared() > 1e-6:
			p.facing = atan2(d.y, d.x)
		var mode: String = r["mode"]
		if mode == "walk" and p.anim != "carry":
			p.anim = "walk"
		elif mode == "play":
			p.anim = "play"
