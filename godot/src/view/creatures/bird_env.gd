class_name BirdEnv
extends RefCounted
## What the birds know about the valley: ground and water heights, a coarse
## obstacle grid (trees, buildings) for flight clearance, and places to go:
## fields and meadows, open water, yards near houses, tree tops to roost in.
## Built once per world (cheap, a few ms) from contract data; the trees part
## of the grid refreshes in slices when the world's nature changes.

const CELL := 4.0          ## obstacle grid cell (m)
const TREE_TOP := 12.0     ## broadleaf crown top above ground (m, generous)
const PINE_TOP := 15.0
const FLAT_TYPES := ["farm_field", "garden", "road_dirt", "road_paved", "market", "stockpile", "cemetery",
	"flower_bed", "bench", "lantern", "fountain", "bridge", "well"]

var extent := 384.0
var height_fn: Callable                 ## (x, z) -> ground height (m)
var water_fn: Callable                  ## (x, z) -> water surface (m) or -INF on land
var town := Vector3.ZERO                ## town centre (or world centre)
var fields: PackedVector3Array = PackedVector3Array()   ## open ground for feeding
var water: PackedVector3Array = PackedVector3Array()    ## open water (surface height)
var yards: PackedVector3Array = PackedVector3Array()    ## ground next to houses
var houses: PackedVector3Array = PackedVector3Array()   ## house centres at eave height
var trees: PackedVector3Array = PackedVector3Array()    ## tree positions (ground), for roosts
var nature: Node                         ## ValleyNature, for exact tree crowns (optional)
var _cells := 0
var _trees_grid := PackedFloat32Array()  ## extra height per cell from trees
var _built_grid := PackedFloat32Array()  ## extra height per cell from buildings
var _world: World
var _tree_cursor := -1
var _tree_next := PackedFloat32Array()
var _gmax := PackedFloat32Array()        ## highest ground/water per cell (lazy, NAN = unknown)
var _grid := PackedFloat32Array()        ## ValleyTerrain height grid (exact bilinear max)
var _grid_n := 0
var _grid_step := 1.0
var _surf := PackedFloat32Array()


## A flat test environment (no world): ground at `h`, optional water disc.
static func flat(size: float, h := 0.0) -> BirdEnv:
	var e := BirdEnv.new()
	e.extent = size
	e.height_fn = func(_x: float, _z: float) -> float: return h
	e.water_fn = func(_x: float, _z: float) -> float: return -INF
	e.town = Vector3(size * 0.5, h, size * 0.5)
	e._alloc()
	return e


## Environment of a contract world rendered with `terrain` (ValleyTerrain).
static func from_world(w: World, terrain: Object, seed_i: int) -> BirdEnv:
	var e := BirdEnv.new()
	e._world = w
	e.extent = float(w.size) * World.TILE_SIZE
	e.height_fn = Callable(terrain, "height_at")
	if terrain.get("grid") is PackedFloat32Array:
		e._grid = terrain.get("grid")
		e._grid_n = int(terrain.get("n"))
		e._grid_step = float(terrain.get("step"))
	var surf: PackedFloat32Array = terrain.get("surface") if terrain.get("surface") is PackedFloat32Array else PackedFloat32Array()
	e._surf = surf
	var size := w.size
	e.water_fn = func(x: float, z: float) -> float:
		var tx := int(x / World.TILE_SIZE)
		var tz := int(z / World.TILE_SIZE)
		if tx < 0 or tz < 0 or tx >= size or tz >= size:
			return -INF
		var i := tz * size + tx
		if i < surf.size() and surf[i] > 0.0:
			return surf[i]
		if w.ground[i] == World.Ground.WATER:
			return maxf(w.water_level, w.height[i])
		return -INF
	e.town = Vector3(e.extent * 0.5, 0.0, e.extent * 0.5)
	if not w.towns.is_empty():
		var t: Town = w.towns[World.sorted_ids(w.towns)[0]]
		e.town = Vector3(t.center.x * 2.0 + 1.0, 0.0, t.center.y * 2.0 + 1.0)
	elif not w.town_sites.is_empty():
		var tile: Vector2i = w.town_sites[0]["tile"]
		e.town = Vector3(tile.x * 2.0 + 1.0, 0.0, tile.y * 2.0 + 1.0)
	e.town.y = e.ground(e.town.x, e.town.z)
	e._alloc()
	e.rebuild_buildings()
	e._tree_cursor = 0
	e._tree_next = PackedFloat32Array()
	e._tree_next.resize(e._cells * e._cells)
	while e._tree_cursor >= 0:
		e.step_trees(1 << 30)
	e._sample_places(seed_i)
	return e


func _alloc() -> void:
	_cells = int(ceil(extent / CELL)) + 1
	_trees_grid.resize(_cells * _cells)
	_trees_grid.fill(0.0)
	_built_grid.resize(_cells * _cells)
	_built_grid.fill(0.0)
	_gmax.resize(_cells * _cells)
	_gmax.fill(NAN)


func ground(x: float, z: float) -> float:
	return float(height_fn.call(x, z))


## Water surface at (x, z), or -INF on land.
func water_at(x: float, z: float) -> float:
	return float(water_fn.call(x, z))


func _cell(x: float, z: float) -> int:
	var cx := clampi(int(x / CELL), 0, _cells - 1)
	var cz := clampi(int(z / CELL), 0, _cells - 1)
	return cz * _cells + cx


## Top of whatever stands at (x, z): ground, water, trees or buildings.
func obstacle(x: float, z: float) -> float:
	var c := _cell(x, z)
	return maxf(ground(x, z), water_at(x, z)) + maxf(_trees_grid[c], _built_grid[c])


## Highest obstacle (ground, water, trees, roofs) over the cells a disc of
## `radius` around p touches. Conservative and cheap: packed array reads.
func floor_at(p: Vector3, radius: float) -> float:
	return _disc_max(p, radius, true)


## Highest ground or water surface under a disc (no trees or buildings).
func ground_floor(p: Vector3, radius: float) -> float:
	return _disc_max(p, radius, false)


func _disc_max(p: Vector3, radius: float, objects: bool) -> float:
	var x0 := clampi(int((p.x - radius) / CELL), 0, _cells - 1)
	var x1 := clampi(int((p.x + radius) / CELL), 0, _cells - 1)
	var z0 := clampi(int((p.z - radius) / CELL), 0, _cells - 1)
	var z1 := clampi(int((p.z + radius) / CELL), 0, _cells - 1)
	var h := -INF
	for cz in range(z0, z1 + 1):
		for cx in range(x0, x1 + 1):
			var c := cz * _cells + cx
			var g := _gmax[c]
			if is_nan(g):
				g = _cell_ground_max(cx, cz)
				_gmax[c] = g
			if objects:
				g += maxf(_trees_grid[c], _built_grid[c])
			h = maxf(h, g)
	return h


## Highest ground or water in a cell: exact from the terrain grid (heights
## are bilinear between grid points), else sampled.
func _cell_ground_max(cx: int, cz: int) -> float:
	var x0 := float(cx) * CELL
	var z0 := float(cz) * CELL
	var h := -INF
	if _grid_n > 1:
		var i0 := clampi(int(floor((x0 - 1.0) / _grid_step)), 0, _grid_n - 1)
		var i1 := clampi(int(ceil((x0 + CELL - 1.0) / _grid_step)), 0, _grid_n - 1)
		var j0 := clampi(int(floor((z0 - 1.0) / _grid_step)), 0, _grid_n - 1)
		var j1 := clampi(int(ceil((z0 + CELL - 1.0) / _grid_step)), 0, _grid_n - 1)
		for j in range(j0, j1 + 1):
			for i in range(i0, i1 + 1):
				h = maxf(h, _grid[j * _grid_n + i])
	else:
		for k in 9:
			h = maxf(h, ground(x0 + CELL * 0.5 * float(k % 3), z0 + CELL * 0.5 * float(k / 3)))
	for k in 4:
		h = maxf(h, water_at(x0 + CELL * (0.25 + 0.5 * float(k % 2)), z0 + CELL * (0.25 + 0.5 * float(k / 2))))
	return h


## Grass, meadow, forest floor or sand away from buildings, roads and fields
## (fireflies, resting places).
func quiet_ground(x: float, z: float) -> bool:
	if water_at(x, z) > -INF or _built_grid[_cell(x, z)] > 0.0:
		return false
	if _world == null:
		return true
	var tx := int(x / World.TILE_SIZE)
	var tz := int(z / World.TILE_SIZE)
	if not _world.in_bounds(tx, tz):
		return false
	var g := _world.ground[_world.index(tx, tz)]
	return g == World.Ground.GRASS or g == World.Ground.MEADOW or g == World.Ground.FOREST_FLOOR or g == World.Ground.SAND


## Water or trees within `r` metres (an edge fireflies like).
func near_edge(x: float, z: float, r: float) -> bool:
	for k in 4:
		var a := float(k) * TAU / 4.0 + 0.4
		var px := x + cos(a) * r
		var pz := z + sin(a) * r
		if water_at(px, pz) > -INF or _trees_grid[_cell(px, pz)] > 0.0:
			return true
	return false


## Raises the cells a box covers to `top` metres above the ground (tests, props).
func add_obstacle(center: Vector3, half: Vector2, top: float) -> void:
	for z in range(int((center.z - half.y) / CELL), int((center.z + half.y) / CELL) + 1):
		for x in range(int((center.x - half.x) / CELL), int((center.x + half.x) / CELL) + 1):
			if x >= 0 and z >= 0 and x < _cells and z < _cells:
				_built_grid[z * _cells + x] = maxf(_built_grid[z * _cells + x], top)


## Building heights from the world's structures (cheap: a few hundred).
func rebuild_buildings() -> void:
	_built_grid.fill(0.0)
	if _world == null:
		return
	houses = PackedVector3Array()
	for id in World.sorted_ids(_world.structures):
		var st: Structure = _world.structures[id]
		if st.state == Structure.State.RUIN:
			continue
		var fp := st.footprint
		var top := 1.5
		if not FLAT_TYPES.has(st.type) and st.stage >= 1:
			top = 6.0 + 2.2 * float(maxi(fp.x, fp.y)) if st.stage >= 2 else 2.5
			top = minf(top, 20.0)
		var c := Vector3((float(st.tile.x) + float(fp.x) * 0.5) * 2.0, 0.0, (float(st.tile.y) + float(fp.y) * 0.5) * 2.0)
		# One metre of margin around the footprint.
		add_obstacle(c, Vector2(float(fp.x) + 1.0, float(fp.y) + 1.0), top)
		if st.stage >= 3 and not FLAT_TYPES.has(st.type):
			c.y = ground(c.x, c.z) + top * 0.6
			houses.append(c)


## Rebuilds the tree part of the grid, `budget` trees per call (time-sliced).
## Returns true while work remains.
func step_trees(budget: int) -> bool:
	if _tree_cursor < 0 or _world == null:
		return false
	var tt := _world.tree_tiles
	var end := mini(_tree_cursor + budget, tt.size())
	for i in range(_tree_cursor, end):
		var t := tt[i]
		var kind := int(_world.tree_kinds[i]) if i < _world.tree_kinds.size() else 0
		var top := PINE_TOP if kind == 2 else TREE_TOP
		var x := t.x * World.TILE_SIZE + 1.0
		var z := t.y * World.TILE_SIZE + 1.0
		# A crown reaches about 3 m around the trunk.
		var cx0 := clampi(int((x - 3.0) / CELL), 0, _cells - 1)
		var cx1 := clampi(int((x + 3.0) / CELL), 0, _cells - 1)
		var cz0 := clampi(int((z - 3.0) / CELL), 0, _cells - 1)
		var cz1 := clampi(int((z + 3.0) / CELL), 0, _cells - 1)
		for cz in range(cz0, cz1 + 1):
			for cx in range(cx0, cx1 + 1):
				var c := cz * _cells + cx
				if _tree_next[c] < top:
					_tree_next[c] = top
	_tree_cursor = end
	if end >= tt.size():
		_trees_grid = _tree_next
		_tree_next = PackedFloat32Array()
		_tree_cursor = -1
		trees = PackedVector3Array()
		var stride := maxi(1, tt.size() / 1500)
		for i in range(0, tt.size(), stride):
			var x := tt[i].x * World.TILE_SIZE + 1.0
			var z := tt[i].y * World.TILE_SIZE + 1.0
			trees.append(Vector3(x, ground(x, z), z))
		return false
	return true


## Starts a time-sliced tree refresh (call step_trees each frame).
func refresh_trees() -> void:
	if _world == null or _tree_cursor >= 0:
		return
	_tree_cursor = 0
	_tree_next = PackedFloat32Array()
	_tree_next.resize(_cells * _cells)


func refreshing() -> bool:
	return _tree_cursor >= 0


func _sample_places(seed_i: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_i * 7 + 11
	fields = PackedVector3Array()
	water = PackedVector3Array()
	yards = PackedVector3Array()
	var s := _world.size
	var G := World.Ground
	var reach := 140.0 / World.TILE_SIZE   # tiles around the town for fields and water
	var ct := Vector2(town.x, town.z) / World.TILE_SIZE
	for k in 5000:
		var tx: int
		var tz: int
		if k % 3 == 0:
			tx = rng.randi_range(0, s - 1)
			tz = rng.randi_range(0, s - 1)
		else:
			tx = clampi(int(ct.x + rng.randf_range(-reach, reach)), 1, s - 2)
			tz = clampi(int(ct.y + rng.randf_range(-reach, reach)), 1, s - 2)
		var i := _world.index(tx, tz)
		var g := _world.ground[i]
		var x := float(tx) * World.TILE_SIZE + 1.0
		var z := float(tz) * World.TILE_SIZE + 1.0
		if g == G.WATER:
			if _open_water(tx, tz):
				water.append(Vector3(x, water_at(x, z), z))
		elif (g == G.FIELD or g == G.MEADOW or g == G.GRASS) and _built_grid[_cell(x, z)] <= 1.5 and _trees_grid[_cell(x, z)] == 0.0:
			fields.append(Vector3(x, ground(x, z), z))
	# Yards: bare ground near houses (streets, paths, plazas: sparrows are
	# lost in long grass), now and then a lawn.
	for h in houses:
		var found := 0
		for k in 24:
			if found >= 5:
				break
			var a := rng.randf() * TAU
			var r := rng.randf_range(4.0, 14.0)
			var x := h.x + cos(a) * r
			var z := h.z + sin(a) * r
			var tx := clampi(int(x / World.TILE_SIZE), 0, s - 1)
			var tz := clampi(int(z / World.TILE_SIZE), 0, s - 1)
			var g := _world.ground[_world.index(tx, tz)]
			var bare := g == G.ROAD_DIRT or g == G.ROAD_PAVED or g == G.DIRT or g == G.SAND
			if (bare or k >= 18) and _built_grid[_cell(x, z)] <= 1.5 and water_at(x, z) == -INF and _open_ground(x, z):
				yards.append(Vector3(x, ground(x, z), z))
				found += 1


## No building within a few metres (sparrows land next to, not in, houses).
func _open_ground(x: float, z: float) -> bool:
	for k in 4:
		var a := float(k) * TAU / 4.0
		if _built_grid[_cell(x + cos(a) * 2.5, z + sin(a) * 2.5)] > 1.5:
			return false
	return true


func _open_water(tx: int, tz: int) -> bool:
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			if not _world.in_bounds(tx + dx, tz + dz) or _world.ground[_world.index(tx + dx, tz + dz)] != World.Ground.WATER:
				return false
	return true


## Up to `n` points of `pool` nearest to `p` (within `radius`; any if none).
static func nearest(pool: PackedVector3Array, p: Vector3, radius: float, n: int) -> PackedVector3Array:
	if n == 1:
		var best := Vector3.INF
		var bd := radius
		for q in pool:
			var d := Vector2(q.x - p.x, q.z - p.z).length()
			if d <= bd:
				bd = d
				best = q
		return PackedVector3Array([best]) if best != Vector3.INF else PackedVector3Array()
	var cand: Array = []
	for q in pool:
		var d := Vector2(q.x - p.x, q.z - p.z).length()
		if d <= radius:
			cand.append([d, q])
	cand.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	var out := PackedVector3Array()
	for c in cand:
		if out.size() >= n:
			break
		out.append(c[1])
	return out


## Crown tops of trees near p to perch on (exact from ValleyNature when
## available, else an estimate from the tree tiles).
func perches(p: Vector3, radius: float, n: int, rng: RandomNumberGenerator) -> PackedVector3Array:
	var out := PackedVector3Array()
	if nature != null and is_instance_valid(nature):
		var root := nature.get_node_or_null("Trees")
		if root != null:
			var cand: Array = []
			for mi in root.get_children():
				if not (mi is MultiMeshInstance3D):
					continue
				var mmi := mi as MultiMeshInstance3D
				if mmi.visibility_range_end > 0.0 or mmi.multimesh == null or mmi.multimesh.instance_count == 0:
					continue
				var mm := mmi.multimesh
				var o := mm.get_instance_transform(0).origin
				if Vector2(o.x - p.x, o.z - p.z).length() > radius + 40.0:
					continue
				var top := mm.mesh.get_aabb().end.y if mm.mesh != null else 8.0
				for i in mm.instance_count:
					var xf := mm.get_instance_transform(i)
					var d := Vector2(xf.origin.x - p.x, xf.origin.z - p.z).length()
					if d <= radius:
						cand.append([d, xf.origin + Vector3(0.0, top * xf.basis.y.length() - 0.05, 0.0)])
			cand.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
			for c in cand:
				if out.size() >= n:
					break
				out.append(c[1])
	if out.is_empty():
		for t in nearest(trees, p, radius, n):
			out.append(t + Vector3(0.0, 8.0 + rng.randf_range(-0.5, 0.5), 0.0))
	return out


## A random point of `pool` within `radius` of p (or a random one).
static func pick(pool: PackedVector3Array, p: Vector3, radius: float, rng: RandomNumberGenerator) -> Vector3:
	if pool.is_empty():
		return Vector3.INF
	for k in 12:
		var q := pool[rng.randi_range(0, pool.size() - 1)]
		if Vector2(q.x - p.x, q.z - p.z).length() <= radius:
			return q
	var near := nearest(pool, p, 1e9, 1)
	return near[0]
