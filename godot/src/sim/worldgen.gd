class_name WorldGen
extends RefCounted
## Deterministic world generation (plan §4.8, §7.2): rolling hills and valleys
## framed by mountains, rivers that always flow downhill, ponds, forests with
## species clusters, meadows, rock outcrops, a fertility map, town sites in
## sheltered valleys and old dirt trails linking them.
##
## Everything derives from (size, seed) through the "worldgen" stream and
## FastNoiseLite, so the same inputs always give the same world.

const MAX_HEIGHT := 40.0
const MIN_HEIGHT := 0.5
const RIVER_DEPTH := 1.1        ## bed below the surrounding ground (m)
const RIVER_WATER := 0.8        ## water depth above the bed (m)
const BLOCK := 4                ## site search works on 4x4-tile blocks

## Town site count range per world size (plan §4.8).
static func site_range(size: int) -> Vector2i:
	if size <= 192:
		return Vector2i(3, 4)
	if size <= 384:
		return Vector2i(6, 8)
	return Vector2i(10, 12)


static func generate(size: int, seed_value: int) -> World:
	var w := World.new()
	w.size = size
	w.seed = seed_value
	w.rng = SimRng.new(seed_value)
	var r := w.rng.stream("worldgen")
	var n := size * size
	w.height.resize(n)
	w.ground.resize(n)
	w.fertility.resize(n)
	w.water_surface.resize(n)

	_heights(w, r)
	var nav := AStarGrid2D.new()
	nav.region = Rect2i(0, 0, size, size)
	nav.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	nav.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	nav.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	nav.update()
	_rivers(w, r, nav)
	_ponds(w, r)
	var slope := _slopes(w)
	var moist := _moisture(w)
	var trees := PackedByteArray()   # per tile: 0 none, else kind + 1
	trees.resize(n)
	var rocks := PackedByteArray()
	rocks.resize(n)
	_surface(w, r, slope, moist, trees, rocks)
	_sites(w, r, slope, trees, rocks)
	_clear_sites(w, trees, rocks)
	var bridges := _trails(w, r, nav, slope, trees, rocks)
	# Nature arrays in row-major order.
	for i in n:
		if trees[i] != 0:
			w.tree_tiles.append(Vector2(i % size, i / size))
			w.tree_kinds.append(trees[i] - 1)
		if rocks[i] != 0:
			w.rock_tiles.append(Vector2(i % size, i / size))
	w.terrain_revision = 1
	w.nature_revision = 1
	for b: Array in bridges:
		_bridge(w, b[0], b[1])
	w.rebuild_occupancy()
	# Resource sites last, on their own random stream (economy.md §6b.1).
	SimDeposits.generate(w)
	return w


## Town sites sit in open land: no trees in the heart of a site, a thinned
## fringe around it, forest floor turned to grass; loose rocks cleared from
## the centre. The woods the site was chosen for stay in reach.
static func _clear_sites(w: World, trees: PackedByteArray, rocks: PackedByteArray) -> void:
	var size := w.size
	for site in w.town_sites:
		var c: Vector2i = site["tile"]
		var inner := float(int(site["radius"])) * 0.55
		var outer := inner + 5.0
		var reach := int(ceil(outer))
		for dy in range(-reach, reach + 1):
			for dx in range(-reach, reach + 1):
				var x := c.x + dx
				var y := c.y + dy
				if x < 0 or y < 0 or x >= size or y >= size:
					continue
				var d := sqrt(float(dx * dx + dy * dy))
				if d > outer:
					continue
				var i := y * size + x
				if d <= inner:
					trees[i] = 0
					if w.ground[i] == World.Ground.FOREST_FLOOR:
						w.ground[i] = World.Ground.MEADOW if SimRng.hash01(x, y, w.seed + 7) < 0.25 else World.Ground.GRASS
					if d <= inner * 0.6:
						rocks[i] = 0
				elif trees[i] != 0 and SimRng.hash01(x, y, w.seed) < 0.5:
					trees[i] = 0
		_ensure_resources(w, c, int(site["radius"]), trees, rocks)


## Every site gets stone and timber within its land: a rock outcrop and a
## grove at the edge of the clearing when nature didn't provide them.
static func _ensure_resources(w: World, c: Vector2i, radius: int, trees: PackedByteArray, rocks: PackedByteArray) -> void:
	var size := w.size
	var n_rock := 0
	var n_tree := 0
	for dy in range(-radius, radius + 1):
		for dx in range(-radius, radius + 1):
			var x := c.x + dx
			var y := c.y + dy
			if x < 0 or y < 0 or x >= size or y >= size or dx * dx + dy * dy > radius * radius:
				continue
			var i := y * size + x
			if rocks[i] != 0 or w.ground[i] == World.Ground.ROCK:
				n_rock += 1
			if trees[i] != 0:
				n_tree += 1
	if n_rock < 8:
		var spot := _ring_spot(w, c, int(radius * 0.7), 2, trees, rocks, 0)
		if spot.x >= 0:
			for dy in range(-2, 3):
				for dx in range(-2, 3):
					if absi(dx) + absi(dy) <= 2 + int(SimRng.hash01(spot.x + dx, spot.y + dy, w.seed) * 1.5):
						var i := (spot.y + dy) * size + spot.x + dx
						if w.ground[i] != World.Ground.WATER and w.ground[i] != World.Ground.ROAD_DIRT:
							rocks[i] = 1
							trees[i] = 0
	if n_tree < 40:
		var spot := _ring_spot(w, c, int(radius * 0.8), 4, trees, rocks, 3)
		if spot.x >= 0:
			for dy in range(-4, 5):
				for dx in range(-4, 5):
					var i := (spot.y + dy) * size + spot.x + dx
					if dx * dx + dy * dy <= 16 and w.ground[i] != World.Ground.WATER and w.ground[i] != World.Ground.ROAD_DIRT 							and rocks[i] == 0 and SimRng.hash01(spot.x + dx, spot.y + dy, w.seed + 3) < 0.6:
						trees[i] = 1 + (SimRng.hash_ints(spot.x + dx, spot.y + dy, w.seed) % 3)
						if w.ground[i] == World.Ground.GRASS or w.ground[i] == World.Ground.MEADOW:
							w.ground[i] = World.Ground.FOREST_FLOOR


## The first tile on a ring around `c` (by angle, starting at `turn` eighths)
## whose square of `half` tiles is dry open land off the trails.
static func _ring_spot(w: World, c: Vector2i, ring: int, half: int, _trees: PackedByteArray, _rocks: PackedByteArray, turn: int) -> Vector2i:
	for k in 32:
		var ang := TAU * float((k + turn * 4) % 32) / 32.0
		var p := c + Vector2i(roundi(cos(ang) * ring), roundi(sin(ang) * ring))
		var ok := true
		for dy in range(-half, half + 1):
			for dx in range(-half, half + 1):
				var x := p.x + dx
				var y := p.y + dy
				if not w.in_bounds(x, y):
					ok = false
					continue
				var g := w.ground[w.index(x, y)]
				if g == World.Ground.WATER or g == World.Ground.ROAD_DIRT or g == World.Ground.ROCK:
					ok = false
		if ok:
			return p
	return Vector2i(-1, -1)


static func _open_land(w: World, i: int, rocks: PackedByteArray, slope: PackedFloat32Array) -> bool:
	var g := w.ground[i]
	if g == World.Ground.WATER or g == World.Ground.ROCK or rocks[i] != 0:
		return false
	return g == World.Ground.ROAD_DIRT or slope[i] <= SimCatalog.balf("nav.slope_solid_m", 1.6)


## A finished bridge of the world (no town, no owner) where a trail crosses
## water. Rotation 0 = deck runs east-west, 1 = north-south.
static func _bridge(w: World, tile: Vector2i, rotation: int) -> void:
	var s := Structure.new()
	s.id = w.new_id()
	s.type = "bridge"
	s.town_id = 0
	s.owner_player = 0
	s.tile = tile
	s.rotation = rotation
	s.footprint = Vector2i.ONE
	s.entrance = tile
	s.state = Structure.State.DONE
	s.stage = 3
	s.progress = 1.0
	s.finished_tick = 0
	s.delivered = (SimCatalog.building("bridge").get("cost_int", {}) as Dictionary).duplicate()
	s.variant_seed = SimRng.hash_ints(w.seed, s.id, tile.x * 4096 + tile.y)
	w.structures[s.id] = s
	w.structures_revision += 1


## Every site reachable from site 0 on foot (water only over bridges, no
## rock, steep ground only on trails): the pathfinding rules of SimNav.
static func sites_connected(w: World) -> bool:
	if w.town_sites.size() < 2:
		return true
	var size := w.size
	var walk := PackedByteArray()
	walk.resize(size * size)
	var rocks := w.rock_mask()
	var slope_solid := SimCatalog.balf("nav.slope_solid_m", 1.6)
	for y in size:
		for x in size:
			var i := y * size + x
			var g := w.ground[i]
			var road := g == World.Ground.ROAD_DIRT or g == World.Ground.ROAD_PAVED
			var ok := g != World.Ground.WATER and g != World.Ground.ROCK and rocks[i] == 0 and (road or w.slope_at(x, y) <= slope_solid)
			if g == World.Ground.WATER:
				var s := w.structure_at(x, y)
				ok = s != null and s.type == "bridge"
			walk[i] = 1 if ok else 0
	var start: Vector2i = w.town_sites[0]["tile"]
	var seen := PackedByteArray()
	seen.resize(size * size)
	var q := PackedInt32Array([start.y * size + start.x])
	seen[q[0]] = 1
	var head := 0
	while head < q.size():
		var i := q[head]
		head += 1
		var x := i % size
		var y := i / size
		for o: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var nx := x + o.x
			var ny := y + o.y
			if nx < 0 or ny < 0 or nx >= size or ny >= size:
				continue
			var j := ny * size + nx
			if seen[j] == 0 and walk[j] != 0:
				seen[j] = 1
				q.append(j)
	for s in w.town_sites:
		var t: Vector2i = s["tile"]
		if seen[t.y * size + t.x] == 0:
			return false
	return true


static func _noise(seed_value: int, freq: float, octaves: int, kind: int = FastNoiseLite.TYPE_SIMPLEX_SMOOTH) -> FastNoiseLite:
	var f := FastNoiseLite.new()
	f.seed = seed_value & 0x7FFFFFFF
	f.noise_type = kind
	f.frequency = freq
	f.fractal_type = FastNoiseLite.FRACTAL_FBM if octaves > 1 else FastNoiseLite.FRACTAL_NONE
	f.fractal_octaves = octaves
	return f


static func edge_band(size: int) -> float:
	return 24.0 + float(size) * 0.045


## Rolling hills, valley floors and an edge frame of mountains.
static func _heights(w: World, r: RandomNumberGenerator) -> void:
	var size := w.size
	var base := _noise(r.randi(), 1.0 / 105.0, 5)
	var ridge := _noise(r.randi(), 1.0 / 150.0, 4)
	ridge.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	var detail := _noise(r.randi(), 1.0 / 20.0, 3)
	var warp := _noise(r.randi(), 1.0 / 70.0, 2)
	var band := edge_band(size)
	var ridge_amp := lerpf(0.18, 0.55, clampf(float(size - 192) / 320.0, 0.0, 1.0))
	var raw := PackedFloat32Array()
	raw.resize(size * size)
	var lo := INF
	var hi := -INF
	for y in size:
		for x in size:
			var d := float(mini(mini(x, y), mini(size - 1 - x, size - 1 - y)))
			# Wobbly edge band so the mountain frame is not a straight wall.
			var wb := band * (1.0 + 0.35 * warp.get_noise_2d(x, y))
			var e := clampf(1.0 - d / wb, 0.0, 1.0)
			e = e * e * (3.0 - 2.0 * e)
			var b := base.get_noise_2d(x, y) * 0.5 + 0.5
			var rg := ridge.get_noise_2d(x, y) * 0.5 + 0.5
			var v := 0.16 + b * 0.46
			v += maxf(0.0, rg - 0.55) * ridge_amp * 1.8
			v += e * (0.5 + 0.3 * rg)
			v += detail.get_noise_2d(x, y) * 0.018
			raw[y * size + x] = v
			lo = minf(lo, v)
			hi = maxf(hi, v)
	var span := maxf(0.0001, hi - lo)
	for i in raw.size():
		var t := clampf((raw[i] - lo) / span, 0.0, 1.0)
		# Flatter valley floors, steeper mountains.
		t = pow(t, 1.45)
		w.height[i] = MIN_HEIGHT + t * (MAX_HEIGHT - MIN_HEIGHT)


## One main river from the mountains to the lowest edge, plus tributaries on
## bigger maps. Beds are carved monotonically downhill.
static func _rivers(w: World, r: RandomNumberGenerator, nav: AStarGrid2D) -> void:
	var size := w.size
	var band := edge_band(size)
	# Height keeps the river in the valleys; meander noise bends it.
	var meander := _noise(r.randi(), 1.0 / 34.0, 2)
	for y in size:
		for x in size:
			var t := (w.height[y * size + x] - MIN_HEIGHT) / (MAX_HEIGHT - MIN_HEIGHT)
			var m := meander.get_noise_2d(x, y) * 0.5 + 0.5
			nav.set_point_weight_scale(Vector2i(x, y), 1.0 + 90.0 * t * t + 7.0 * m * m)
	# Mouth: lowest border tile away from the corners.
	var mouth := Vector2i.ZERO
	var best := INF
	var margin := int(size * 0.2)
	for i in range(margin, size - margin):
		for c: Vector2i in [Vector2i(i, 0), Vector2i(i, size - 1), Vector2i(0, i), Vector2i(size - 1, i)]:
			var h := w.height_at(c.x, c.y)
			if h < best:
				best = h
				mouth = c
	# Source: in the mountain foot on the opposite side.
	var along := r.randi_range(int(size * 0.3), int(size * 0.7))
	var inset := int(band * r.randf_range(0.45, 0.75))
	var source: Vector2i
	if mouth.y == 0:
		source = Vector2i(along, size - 1 - inset)
	elif mouth.y == size - 1:
		source = Vector2i(along, inset)
	elif mouth.x == 0:
		source = Vector2i(size - 1 - inset, along)
	else:
		source = Vector2i(inset, along)
	var main := nav.get_id_path(source, mouth)
	_carve_river(w, main, 1.2, 2.6 + size / 256.0, -INF)
	# Tributaries join the main river on larger maps.
	var tributaries := 0 if size <= 192 else (1 if size <= 384 else 2)
	for k in tributaries:
		var side := r.randi_range(0, 3)
		var a := r.randi_range(int(size * 0.2), int(size * 0.8))
		var b := int(band * r.randf_range(0.4, 0.7))
		var src: Vector2i = [Vector2i(a, b), Vector2i(a, size - 1 - b), Vector2i(b, a), Vector2i(size - 1 - b, a)][side]
		# Join at the main-river tile nearest to the source.
		var join := main[main.size() / 2]
		var jd := INF
		for p in main:
			var dd := Vector2(p - src).length_squared()
			if dd < jd:
				jd = dd
				join = p
		if sqrt(jd) < size * 0.18:
			continue
		var trib := nav.get_id_path(src, join)
		_carve_river(w, trib, 0.8, 1.6, w.water_surface[w.index(join.x, join.y)] - RIVER_WATER)


static func _carve_river(w: World, path: Array[Vector2i], width_from: float, width_to: float, min_bed: float) -> void:
	var size := w.size
	var count := path.size()
	if count < 2:
		return
	var bed := PackedFloat32Array()
	bed.resize(count)
	var cur := INF
	for i in count:
		var p := path[i]
		cur = minf(cur - 0.015, w.height_at(p.x, p.y) - RIVER_DEPTH)
		bed[i] = maxf(cur, maxf(0.0, min_bed))
	var bank := 4.0
	for i in count:
		var p := path[i]
		var rw := lerpf(width_from, width_to, float(i) / float(count - 1))
		var surface := bed[i] + RIVER_WATER
		var reach := int(ceil(rw + bank))
		for dy in range(-reach, reach + 1):
			for dx in range(-reach, reach + 1):
				var x := p.x + dx
				var y := p.y + dy
				if x < 0 or y < 0 or x >= size or y >= size:
					continue
				var d := sqrt(float(dx * dx + dy * dy))
				var idx := y * size + x
				if d <= rw:
					w.height[idx] = minf(w.height[idx], bed[i] + 0.25 * d / rw)
					w.water_surface[idx] = maxf(w.water_surface[idx], surface)
				elif d <= rw + bank:
					var k := (d - rw) / bank
					w.height[idx] = minf(w.height[idx], surface + 0.15 + k * k * bank * 0.9)


## Small ponds in flat lowland hollows, away from the rivers.
static func _ponds(w: World, r: RandomNumberGenerator) -> void:
	var size := w.size
	var band := edge_band(size)
	var want := 2 if size <= 192 else (4 if size <= 384 else 6)
	var made := 0
	var tries := 0
	while made < want and tries < 400:
		tries += 1
		var rad := r.randf_range(2.5, 5.5)
		var cx := r.randi_range(int(band), size - 1 - int(band))
		var cy := r.randi_range(int(band), size - 1 - int(band))
		if w.height_at(cx, cy) > MAX_HEIGHT * 0.45:
			continue
		var reach := int(rad + 9.0)
		var ok := true
		var hmax := -INF
		var rim := INF
		for dy in range(-reach, reach + 1):
			for dx in range(-reach, reach + 1):
				var x := cx + dx
				var y := cy + dy
				if not w.in_bounds(x, y):
					ok = false
					continue
				var idx := y * size + x
				if w.water_surface[idx] > 0.0:
					ok = false
				var d := sqrt(float(dx * dx + dy * dy))
				if d <= rad:
					hmax = maxf(hmax, w.height[idx])
				elif d <= rad + 1.5:
					rim = minf(rim, w.height[idx])
		if not ok or rim == INF or hmax - rim > 1.5:
			continue
		var surface := rim - 0.2
		for dy in range(-int(rad) - 1, int(rad) + 2):
			for dx in range(-int(rad) - 1, int(rad) + 2):
				var d := sqrt(float(dx * dx + dy * dy))
				if d > rad:
					continue
				var idx := (cy + dy) * size + cx + dx
				var target := maxf(0.0, surface - 0.2 - 1.3 * (1.0 - (d / rad) * (d / rad)))
				w.height[idx] = minf(w.height[idx], target)
				w.water_surface[idx] = surface
		made += 1
	# Water tiles and the lowest surface.
	var lowest := INF
	for i in size * size:
		if w.water_surface[i] > 0.0 and w.height[i] < w.water_surface[i]:
			w.ground[i] = World.Ground.WATER
			lowest = minf(lowest, w.water_surface[i])
		else:
			w.water_surface[i] = 0.0
	w.water_level = lowest if lowest != INF else 0.0


static func _slopes(w: World) -> PackedFloat32Array:
	var size := w.size
	var s := PackedFloat32Array()
	s.resize(size * size)
	for y in size:
		for x in size:
			s[y * size + x] = w.slope_at(x, y)
	return s


## Distance to the nearest water tile in tiles (capped at 40).
static func _moisture(w: World) -> PackedByteArray:
	var size := w.size
	var dist := PackedByteArray()
	dist.resize(size * size)
	dist.fill(40)
	var queue := PackedInt32Array()
	for i in size * size:
		if w.ground[i] == World.Ground.WATER:
			dist[i] = 0
			queue.append(i)
	var head := 0
	while head < queue.size():
		var i := queue[head]
		head += 1
		var nd := dist[i] + 1
		if nd >= 40:
			continue
		var x := i % size
		var y := i / size
		if x > 0 and dist[i - 1] > nd:
			dist[i - 1] = nd
			queue.append(i - 1)
		if x < size - 1 and dist[i + 1] > nd:
			dist[i + 1] = nd
			queue.append(i + 1)
		if y > 0 and dist[i - size] > nd:
			dist[i - size] = nd
			queue.append(i - size)
		if y < size - 1 and dist[i + size] > nd:
			dist[i + size] = nd
			queue.append(i + size)
	return dist


## Ground kinds, fertility, trees and rocks.
static func _surface(w: World, r: RandomNumberGenerator, slope: PackedFloat32Array, moist: PackedByteArray,
		trees: PackedByteArray, rocks: PackedByteArray) -> void:
	var size := w.size
	var forest := _noise(r.randi(), 1.0 / 55.0, 3)
	var species := _noise(r.randi(), 1.0 / 26.0, 2)
	var meadow := _noise(r.randi(), 1.0 / 38.0, 2)
	var rockn := _noise(r.randi(), 1.0 / 16.0, 2)
	var detail := _noise(r.randi(), 1.0 / 9.0, 1)
	var fert := _noise(r.randi(), 1.0 / 30.0, 2)
	# Glades: small clearings inside the woods (meadows with a lone tree).
	var glade := _noise(r.randi(), 1.0 / 13.0, 2)
	for y in size:
		for x in size:
			var i := y * size + x
			if w.ground[i] == World.Ground.WATER:
				w.fertility[i] = 0
				continue
			var h := w.height[i]
			var s := slope[i]
			var alt := h / MAX_HEIGHT
			var md := int(moist[i])
			var rk := rockn.get_noise_2d(x, y)
			var dt := detail.get_noise_2d(x, y)
			var roll := r.randf()
			var g := World.Ground.GRASS
			var f := 0.0
			if s > 1.35 or h > 31.0 + rk * 3.0 or (rk > 0.6 and s > 0.5 and alt > 0.25):
				g = World.Ground.ROCK
				if roll < 0.08 + maxf(0.0, rk - 0.5) * 0.6:
					rocks[i] = 1
			elif md <= 1 and s < 0.45 and dt > -0.35:
				g = World.Ground.SAND
				f = 0.15
			else:
				var fv := forest.get_noise_2d(x, y) + (0.08 if md < 8 else 0.0) - maxf(0.0, alt - 0.55) * 0.7
				var tree_p := 0.0
				var gl := glade.get_noise_2d(x, y)
				if fv > 0.2 and alt < 0.85 and gl < 0.36:
					g = World.Ground.FOREST_FLOOR
					# Denser at the heart of a wood, thinning toward its edge.
					tree_p = minf(0.62, 0.28 + (fv - 0.2) * 1.5)
					f = 0.55
				elif fv > 0.2 and alt < 0.85:
					g = World.Ground.MEADOW
					tree_p = 0.02
					f = 0.9
				elif meadow.get_noise_2d(x, y) > 0.18 and s < 0.6:
					g = World.Ground.MEADOW
					tree_p = 0.006
					f = 0.95
				elif dt > 0.62:
					g = World.Ground.DIRT
					f = 0.45
				else:
					tree_p = 0.014 if fv > 0.05 else 0.003
					f = 0.8
				# Isolated rocks on rough hillsides.
				if rk > 0.72 and s > 0.4 and r.randf() < 0.25:
					rocks[i] = 1
				elif roll < tree_p and alt < 0.86:
					var sp := species.get_noise_2d(x, y)
					var kind := 0
					if alt > 0.58 or sp > 0.32:
						kind = 2   # pine
					elif sp < -0.22:
						kind = 1   # birch
					if g != World.Ground.FOREST_FLOOR and md < 14 and r.randf() < 0.35:
						kind = 3   # fruit trees in open land near water
					trees[i] = kind + 1
			w.ground[i] = g
			var moist_f := clampf(1.0 - float(md) / 30.0, 0.0, 1.0)
			var flat_f := clampf(1.0 - s / 1.2, 0.0, 1.0)
			var v := f * (0.45 + 0.3 * moist_f + 0.25 * flat_f) + fert.get_noise_2d(x, y) * 0.12 - maxf(0.0, alt - 0.5) * 0.5
			w.fertility[i] = int(clampf(v, 0.0, 1.0) * 255.0)


## Town sites: sheltered, flat, dry valley spots with water, forest and rock
## in reach, spaced apart. Scores are 0..1 (fairness: compare across sites).
static func _sites(w: World, r: RandomNumberGenerator, slope: PackedFloat32Array, trees: PackedByteArray,
		rocks: PackedByteArray) -> void:
	var size := w.size
	var nb := size / BLOCK
	var cells := nb * nb
	var water := PackedInt32Array()
	var tree := PackedInt32Array()
	var rock := PackedInt32Array()
	var bad := PackedInt32Array()
	var hsum := PackedFloat32Array()
	var fsum := PackedInt32Array()
	water.resize(cells)
	tree.resize(cells)
	rock.resize(cells)
	bad.resize(cells)
	fsum.resize(cells)
	hsum.resize(cells)
	var hmin := PackedFloat32Array()
	var hmax := PackedFloat32Array()
	hmin.resize(cells)
	hmax.resize(cells)
	hmin.fill(INF)
	hmax.fill(-INF)
	for y in size:
		var by := mini(y / BLOCK, nb - 1)
		for x in size:
			var b := by * nb + mini(x / BLOCK, nb - 1)
			var i := y * size + x
			var g := w.ground[i]
			if g == World.Ground.WATER:
				water[b] += 1
				bad[b] += 1
			elif g == World.Ground.ROCK or rocks[i] != 0:
				rock[b] += 1
				bad[b] += 1
			elif slope[i] > 0.9:
				bad[b] += 1
			if trees[i] != 0:
				tree[b] += 1
			hsum[b] += w.height[i]
			fsum[b] += w.fertility[i]
			hmin[b] = minf(hmin[b], w.height[i])
			hmax[b] = maxf(hmax[b], w.height[i])
	var per := float(BLOCK * BLOCK)
	var hmean := PackedFloat32Array()
	hmean.resize(cells)
	for b in cells:
		hmean[b] = hsum[b] / per
	var sat_tree := _sat_i(tree, nb)
	var sat_rock := _sat_i(rock, nb)
	var sat_bad := _sat_i(bad, nb)
	var sat_fert := _sat_i(fsum, nb)
	var sat_h := _sat_f(hmean, nb)
	# Block distance to water (BFS on blocks).
	var wd := PackedInt32Array()
	wd.resize(cells)
	wd.fill(999)
	var q := PackedInt32Array()
	for b in cells:
		if water[b] > 0:
			wd[b] = 0
			q.append(b)
	var head := 0
	while head < q.size():
		var b := q[head]
		head += 1
		var bx := b % nb
		var by := b / nb
		for o: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var nx := bx + o.x
			var ny := by + o.y
			if nx < 0 or ny < 0 or nx >= nb or ny >= nb:
				continue
			var nbi := ny * nb + nx
			if wd[nbi] > wd[b] + 1:
				wd[nbi] = wd[b] + 1
				q.append(nbi)
	var band_b := int(ceil(edge_band(size) * 0.8 / BLOCK)) + 3
	var rng_count := site_range(size)
	var passes := [
		{"core": 2, "max_range": 2.5, "water": 8, "trees": 40, "rock": 1, "spacing": 0.62},
		{"core": 2, "max_range": 3.5, "water": 10, "trees": 20, "rock": 0, "spacing": 0.52},
		{"core": 1, "max_range": 4.5, "water": 14, "trees": 8, "rock": 0, "spacing": 0.44},
		{"core": 1, "max_range": 6.0, "water": 30, "trees": 0, "rock": 0, "spacing": 0.36},
	]
	var chosen: Array[Dictionary] = []
	for p: Dictionary in passes:
		var cands: Array = []
		var core: int = p["core"]
		for by in range(band_b, nb - band_b):
			for bx in range(band_b, nb - band_b):
				var b := by * nb + bx
				if _box(sat_bad, nb, bx - core, by - core, bx + core, by + core) > 0:
					continue
				var lo := INF
				var hi := -INF
				for yy in range(by - core, by + core + 1):
					for xx in range(bx - core, bx + core + 1):
						lo = minf(lo, hmin[yy * nb + xx])
						hi = maxf(hi, hmax[yy * nb + xx])
				var rng_h := hi - lo
				if rng_h > float(p["max_range"]):
					continue
				var wdist := wd[b]
				if wdist > int(p["water"]):
					continue
				var tcount := _box(sat_tree, nb, bx - 8, by - 8, bx + 8, by + 8)
				if tcount < int(p["trees"]):
					continue
				var rcount := _box(sat_rock, nb, bx - 11, by - 11, bx + 11, by + 11)
				if rcount < int(p["rock"]):
					continue
				var flat := clampf(1.0 - rng_h / 4.0, 0.0, 1.0)
				var ws := 1.0
				if wdist < 3:
					ws = 0.75
				elif wdist > 5:
					ws = clampf(1.0 - float(wdist - 5) / 6.0, 0.0, 1.0)
				var fs := clampf(float(tcount) / 260.0, 0.0, 1.0)
				var rs := clampf(float(rcount) / 40.0, 0.0, 1.0)
				var fert_area := _boxf_count(nb, bx - 4, by - 4, bx + 4, by + 4) * per
				var fe := float(_box(sat_fert, nb, bx - 4, by - 4, bx + 4, by + 4)) / maxf(1.0, fert_area) / 255.0
				var inner := _boxf(sat_h, nb, bx - 4, by - 4, bx + 4, by + 4)
				var outer := _boxf(sat_h, nb, bx - 10, by - 10, bx + 10, by + 10)
				var inner_n := _boxf_count(nb, bx - 4, by - 4, bx + 4, by + 4)
				var outer_n := _boxf_count(nb, bx - 10, by - 10, bx + 10, by + 10)
				var ring := (outer - inner) / maxf(1.0, outer_n - inner_n)
				var shelter := clampf((ring - hmean[b]) / 8.0, 0.0, 1.0)
				var score := 0.22 * flat + 0.2 * ws + 0.18 * fs + 0.14 * rs + 0.14 * clampf(fe * 1.4, 0.0, 1.0) + 0.12 * shelter
				cands.append([score, bx, by, {"flat": flat, "water": ws, "forest": fs, "rock": rs, "fertility": fe, "shelter": shelter}])
		cands.sort_custom(func(a: Array, b: Array) -> bool:
			return a[0] > b[0] if a[0] != b[0] else (a[2] * nb + a[1] < b[2] * nb + b[1]))
		var spacing := float(p["spacing"]) * float(size) / sqrt(float(rng_count.y))
		var picked: Array[Dictionary] = []
		for c: Array in cands:
			if picked.size() >= rng_count.y:
				break
			var t := Vector2i(int(c[1]) * BLOCK + BLOCK / 2, int(c[2]) * BLOCK + BLOCK / 2)
			var far := true
			for s: Dictionary in picked:
				if Vector2(t - (s["tile"] as Vector2i)).length() < spacing:
					far = false
					break
			if far:
				picked.append({"tile": t, "score": float(c[0]), "parts": c[3], "spacing": spacing})
		if picked.size() > chosen.size():
			chosen = picked
		if chosen.size() >= rng_count.y:
			break
	# Ids in score order; radius from spacing.
	w.town_sites.clear()
	for k in chosen.size():
		var s: Dictionary = chosen[k]
		var radius := clampi(int(float(s["spacing"]) * 0.45), 16, 28)
		w.town_sites.append({"id": k, "tile": s["tile"], "radius": radius, "score": snappedf(float(s["score"]), 0.0001), "parts": s["parts"]})


static func _sat_i(a: PackedInt32Array, nb: int) -> PackedInt32Array:
	var s := PackedInt32Array()
	s.resize((nb + 1) * (nb + 1))
	for y in nb:
		var row := 0
		for x in nb:
			row += a[y * nb + x]
			s[(y + 1) * (nb + 1) + x + 1] = s[y * (nb + 1) + x + 1] + row
	return s


static func _sat_f(a: PackedFloat32Array, nb: int) -> PackedFloat64Array:
	var s := PackedFloat64Array()
	s.resize((nb + 1) * (nb + 1))
	for y in nb:
		var row := 0.0
		for x in nb:
			row += a[y * nb + x]
			s[(y + 1) * (nb + 1) + x + 1] = s[y * (nb + 1) + x + 1] + row
	return s


static func _box(s: PackedInt32Array, nb: int, x0: int, y0: int, x1: int, y1: int) -> int:
	x0 = clampi(x0, 0, nb - 1); y0 = clampi(y0, 0, nb - 1)
	x1 = clampi(x1, 0, nb - 1); y1 = clampi(y1, 0, nb - 1)
	var m := nb + 1
	return s[(y1 + 1) * m + x1 + 1] - s[y0 * m + x1 + 1] - s[(y1 + 1) * m + x0] + s[y0 * m + x0]


static func _boxf(s: PackedFloat64Array, nb: int, x0: int, y0: int, x1: int, y1: int) -> float:
	x0 = clampi(x0, 0, nb - 1); y0 = clampi(y0, 0, nb - 1)
	x1 = clampi(x1, 0, nb - 1); y1 = clampi(y1, 0, nb - 1)
	var m := nb + 1
	return s[(y1 + 1) * m + x1 + 1] - s[y0 * m + x1 + 1] - s[(y1 + 1) * m + x0] + s[y0 * m + x0]


static func _boxf_count(nb: int, x0: int, y0: int, x1: int, y1: int) -> float:
	x0 = clampi(x0, 0, nb - 1); y0 = clampi(y0, 0, nb - 1)
	x1 = clampi(x1, 0, nb - 1); y1 = clampi(y1, 0, nb - 1)
	return float((x1 - x0 + 1) * (y1 - y0 + 1))


## Old dirt trails: a minimum spanning tree over the sites plus one road
## leaving the valley from the best site (where settlers will arrive).
static func _trails(w: World, _r: RandomNumberGenerator, nav: AStarGrid2D, slope: PackedFloat32Array,
		trees: PackedByteArray, rocks: PackedByteArray) -> Array:
	var size := w.size
	var bridges: Array = []
	if w.town_sites.is_empty():
		return bridges
	nav.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	nav.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	nav.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	nav.update()
	for y in size:
		for x in size:
			var i := y * size + x
			var c := 1.0 + slope[i] * 7.0
			match w.ground[i]:
				World.Ground.WATER:
					c += 30.0
				World.Ground.ROCK:
					c += 14.0
				World.Ground.FOREST_FLOOR:
					c += 0.6
			if trees[i] != 0:
				c += 1.2
			if rocks[i] != 0:
				c += 20.0
			nav.set_point_weight_scale(Vector2i(x, y), c)
	var pts: Array[Vector2i] = []
	for s in w.town_sites:
		pts.append(s["tile"])
	# Prim's MST on straight-line distance, stable by index.
	var in_tree := {0: true}
	var edges: Array[Vector2i] = []
	while in_tree.size() < pts.size():
		var best := INF
		var be := Vector2i(-1, -1)
		for a in pts.size():
			if not in_tree.has(a):
				continue
			for b in pts.size():
				if in_tree.has(b):
					continue
				var d := Vector2(pts[a] - pts[b]).length()
				if d < best:
					best = d
					be = Vector2i(a, b)
		in_tree[be.y] = true
		edges.append(be)
	var routes: Array = []
	for e in edges:
		routes.append(nav.get_id_path(pts[e.x], pts[e.y]))
	# Valley road: from the best site to the nearest low border point.
	var exit_tile := Vector2i.ZERO
	var best_cost := INF
	var start := pts[0]
	for i in range(8, size - 8):
		for c: Vector2i in [Vector2i(i, 0), Vector2i(i, size - 1), Vector2i(0, i), Vector2i(size - 1, i)]:
			if w.ground[w.index(c.x, c.y)] == World.Ground.WATER:
				continue
			var cost := w.height_at(c.x, c.y) * 3.0 + Vector2(c - start).length() * 0.25
			if cost < best_cost:
				best_cost = cost
				exit_tile = c
	routes.append(nav.get_id_path(start, exit_tile))
	routes = _straight_crossings(w, nav, routes)
	var bridged := {}
	for route: Array[Vector2i] in routes:
		for k in route.size():
			var p := route[k]
			var i := w.index(p.x, p.y)
			var prev := route[maxi(0, k - 1)]
			var nxt := route[mini(route.size() - 1, k + 1)]
			var along := nxt - prev
			if w.ground[i] == World.Ground.WATER:
				if not bridged.has(i):
					bridged[i] = true
					bridges.append([p, 0 if absi(along.x) >= absi(along.y) else 1])
			else:
				w.ground[i] = World.Ground.ROAD_DIRT
				trees[i] = 0
				rocks[i] = 0
			# A diagonal step needs one walkable corner to be connected edge
			# to edge. Crossings are straight (_straight_crossings), so this
			# only bridges a corner when a crossing found no straight span.
			if k > 0 and absi(p.x - prev.x) == 1 and absi(p.y - prev.y) == 1:
				var corners: Array[Vector2i] = [Vector2i(prev.x, p.y), Vector2i(p.x, prev.y)]
				var open_corner := false
				for c in corners:
					var ci := w.index(c.x, c.y)
					if bridged.has(ci) or (w.ground[ci] != World.Ground.WATER and _open_land(w, ci, rocks, slope)):
						open_corner = true
				if not open_corner:
					var c0 := corners[0]
					for c in corners:
						if w.ground[w.index(c.x, c.y)] == World.Ground.WATER:
							c0 = c
							break
					var ci := w.index(c0.x, c0.y)
					if w.ground[ci] == World.Ground.WATER:
						bridged[ci] = true
						bridges.append([c0, 0 if absi(along.x) >= absi(along.y) else 1])
					else:
						# Rock or a cliff on both corners: cut the trail through one.
						w.ground[ci] = World.Ground.ROAD_DIRT
						trees[ci] = 0
						rocks[ci] = 0
	return bridges


## Longest straight bridge worldgen builds (tiles) and how far from the
## trail's own crossing it looks for a narrower straight span (tiles).
const BRIDGE_MAX_SPAN := 14
const BRIDGE_SEARCH := 8


## Rewrites every place a route crosses water (water tiles on the route, or a
## diagonal step between two water corners) into a straight, one-tile-wide
## crossing along one axis: the trail walks along its bank to the start of the
## narrowest straight span near the original crossing, crosses it, and walks
## from the far end back to where it continued. Land detours avoid water.
## A crossing without a straight span keeps its original route (fallback).
static func _straight_crossings(w: World, nav: AStarGrid2D, routes: Array) -> Array:
	var size := w.size
	# Land components (4-connected; water splits them), to tell the banks apart.
	var comp := PackedInt32Array()
	comp.resize(size * size)
	comp.fill(-1)
	var label := 0
	for start in size * size:
		if comp[start] != -1 or w.ground[start] == World.Ground.WATER:
			continue
		var q := PackedInt32Array([start])
		comp[start] = label
		var head := 0
		while head < q.size():
			var i := q[head]
			head += 1
			var x := i % size
			var y := i / size
			for o: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var nx := x + o.x
				var ny := y + o.y
				if nx < 0 or ny < 0 or nx >= size or ny >= size:
					continue
				var j := ny * size + nx
				if comp[j] == -1 and w.ground[j] != World.Ground.WATER:
					comp[j] = label
					q.append(j)
		label += 1
	# Detours on land only.
	for i in size * size:
		if w.ground[i] == World.Ground.WATER:
			nav.set_point_solid(Vector2i(i % size, i / size), true)
	var used: Dictionary = {}   # tile index -> true: spans already chosen (shared by routes)
	var out: Array = []
	for route: Array[Vector2i] in routes:
		var res: Array[Vector2i] = []
		var k := 0
		while k < route.size():
			var p := route[k]
			if k == 0 or not _wet_step(w, route[k - 1], p):
				res.append(p)
				k += 1
				continue
			# A crossing from land tile a = route[k - 1] (already in res) to the
			# next land tile b = route[e].
			var a := route[k - 1]
			var e := k
			while e < route.size() and w.ground[w.index(route[e].x, route[e].y)] == World.Ground.WATER:
				e += 1
			if e >= route.size() or w.ground[w.index(a.x, a.y)] == World.Ground.WATER:
				res.append_array(route.slice(k))
				break
			var b := route[e]
			var span := _best_span(w, comp, used, a, b)
			var to_start: Array[Vector2i] = []
			var from_end: Array[Vector2i] = []
			if not span.is_empty():
				to_start = nav.get_id_path(a, span["bank_a"])
				from_end = nav.get_id_path(span["bank_b"], b)
			if span.is_empty() or to_start.is_empty() or from_end.is_empty():
				res.append_array(route.slice(k, e + 1))   # fallback: as walked
				k = e + 1
				continue
			var tiles: Array[Vector2i] = span["tiles"]
			for t in tiles:
				used[w.index(t.x, t.y)] = true
			res.append_array(to_start.slice(1))
			res.append_array(tiles)
			res.append_array(from_end)
			k = e + 1
		out.append(res)
	for i in size * size:
		if w.ground[i] == World.Ground.WATER:
			nav.set_point_solid(Vector2i(i % size, i / size), false)
	return out


## A step of a route that is wet: onto or off water, or diagonal between two
## water corners.
static func _wet_step(w: World, q: Vector2i, p: Vector2i) -> bool:
	if w.ground[w.index(p.x, p.y)] == World.Ground.WATER or w.ground[w.index(q.x, q.y)] == World.Ground.WATER:
		return true
	if absi(p.x - q.x) == 1 and absi(p.y - q.y) == 1:
		return w.ground[w.index(q.x, p.y)] == World.Ground.WATER and w.ground[w.index(p.x, q.y)] == World.Ground.WATER
	return false


## The best straight span near a crossing from land tile `a` to land tile `b`:
## a row or column of water tiles with land at both ends, one end on a's
## bank and the other on b's. Narrow spans close to the trail win; a span an
## earlier route already uses wins outright (no parallel twin bridges).
## {} when there is none. Deterministic scan order.
static func _best_span(w: World, comp: PackedInt32Array, used: Dictionary, a: Vector2i, b: Vector2i) -> Dictionary:
	var ca := comp[w.index(a.x, a.y)]
	var cb := comp[w.index(b.x, b.y)]
	var mid := (a + b) / 2
	var best: Dictionary = {}
	var best_score := INF
	for axis in 2:
		var dir := Vector2i(1, 0) if axis == 0 else Vector2i(0, 1)
		var side := Vector2i(0, 1) if axis == 0 else Vector2i(1, 0)
		for off in range(-BRIDGE_SEARCH, BRIDGE_SEARCH + 1):
			var line := mid + side * off
			var s := -BRIDGE_SEARCH - BRIDGE_MAX_SPAN
			while s <= BRIDGE_SEARCH + BRIDGE_MAX_SPAN:
				var t0 := line + dir * s
				var before := t0 - dir
				if not (w.in_bounds(t0.x, t0.y) and w.in_bounds(before.x, before.y)) or w.ground[w.index(t0.x, t0.y)] != World.Ground.WATER \
						or w.ground[w.index(before.x, before.y)] == World.Ground.WATER:
					s += 1
					continue
				var n := 0
				var t := t0
				while w.in_bounds(t.x, t.y) and w.ground[w.index(t.x, t.y)] == World.Ground.WATER and n <= BRIDGE_MAX_SPAN:
					t += dir
					n += 1
				s += maxi(n, 1)
				if n > BRIDGE_MAX_SPAN or not w.in_bounds(t.x, t.y):
					continue
				var e0 := before
				var e1 := t
				if w.ground[w.index(e0.x, e0.y)] == World.Ground.ROCK or w.ground[w.index(e1.x, e1.y)] == World.Ground.ROCK:
					continue
				var c0 := comp[w.index(e0.x, e0.y)]
				var c1 := comp[w.index(e1.x, e1.y)]
				var bank_a := Vector2i(-1, -1)
				var bank_b := Vector2i(-1, -1)
				if c0 == ca and c1 == cb:
					bank_a = e0
					bank_b = e1
				elif c1 == ca and c0 == cb:
					bank_a = e1
					bank_b = e0
				else:
					continue
				var tiles: Array[Vector2i] = []
				var reused := true
				for m in n:
					var tt := t0 + dir * m
					tiles.append(tt)
					reused = reused and used.has(w.index(tt.x, tt.y))
				if bank_a == e1:
					tiles.reverse()
				var score := float(n) * 3.0 + Vector2(a - bank_a).length() + Vector2(b - bank_b).length()
				if reused:
					score -= 1000.0
				if score < best_score:
					best_score = score
					best = {"tiles": tiles, "bank_a": bank_a, "bank_b": bank_b}
	return best
