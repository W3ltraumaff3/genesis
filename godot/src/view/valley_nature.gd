class_name ValleyNature
extends Node3D
## Vegetation and rocks. Grass and flowers are GPU-placed MultiMeshes (one
## shared jittered pattern per chunk, lifted onto the height map in the
## shader); trees, bushes, rocks and reeds are MultiMeshes in spatial cells
## with a near (leaf cards) and far (blob) LOD by visibility range. Forests
## also cover the horizon ring.

const GRASS_CHUNK := 32.0       ## metres
const CELL := 64.0              ## tree cell size, metres
const TREE_NEAR := 150.0
const GRASS_NEAR := 48.0

var density := 1.0
var grass_distance := 120.0
var world: World
var terrain: ValleyTerrain
var _grass_mat: ShaderMaterial
var _flower_mats: Array[ShaderMaterial] = []
var _tree_root: Node3D
var _tree_count := -1
var _footprint_key := -1
## Tile -> clearance: 0 on a building footprint, 1 next to it, 2 two tiles away
## (roads count as 1). Trees on buildings are hidden, nearby ones shrink.
var _clearance: Dictionary = {}
var _tree_set: Dictionary = {}
var _nature_rev := -1
var _near_meshes: Dictionary = {}
var _far_meshes: Dictionary = {}


func build(w: World, t: ValleyTerrain) -> void:
	world = w
	terrain = t
	_build_grass()
	_build_trees()
	_build_bushes_rocks()
	_build_reeds()
	_build_horizon_forest()


## Wind multiplier for grass and flowers (weather).
func set_wind(factor: float) -> void:
	if _grass_mat != null:
		_grass_mat.set_shader_parameter("wind", factor)
	for m in _flower_mats:
		m.set_shader_parameter("wind", factor)


func refresh_masks() -> void:
	# Foliage density lives in the terrain's foliage texture (updated in place).
	var nrev: int = int(world.get("nature_revision")) if world.get("nature_revision") != null else 0
	if world.tree_tiles.size() != _tree_count or _structures_key() != _footprint_key or nrev != _nature_rev:
		_nature_rev = nrev
		_build_trees()


func _grass_material(channel: int) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = ViewMaterials.shader("grass")
	m.set_shader_parameter("height_tex", terrain.height_tex)
	m.set_shader_parameter("foliage_tex", terrain.foliage_tex)
	m.set_shader_parameter("noise_tex", ViewMaterials.noise_texture())
	m.set_shader_parameter("grid_step", terrain.step)
	m.set_shader_parameter("grid_n", float(terrain.n))
	m.set_shader_parameter("world_size_m", terrain.extent_m())
	m.set_shader_parameter("channel", channel)
	m.set_shader_parameter("fade_start", grass_distance * 0.55)
	m.set_shader_parameter("fade_end", grass_distance)
	return m


## Jittered grid of instances over one chunk (local coords), random yaw/scale.
static func _pattern(mesh: Mesh, spacing: float, size: float, seed_i: int, scale_min := 0.8, scale_max := 1.25) -> MultiMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_i
	var cells := int(size / spacing)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = cells * cells
	var i := 0
	for y in cells:
		for x in cells:
			var p := Vector3((float(x) + rng.randf()) * spacing, 0, (float(y) + rng.randf()) * spacing)
			var s := rng.randf_range(scale_min, scale_max)
			var basis := Basis(Vector3.UP, rng.randf_range(0, TAU)).scaled(Vector3(s, s * rng.randf_range(0.85, 1.2), s))
			mm.set_instance_transform(i, Transform3D(basis, p))
			i += 1
	return mm


func _build_grass() -> void:
	var ext := terrain.extent_m()
	var spacing := 0.32 / sqrt(maxf(density, 0.1))
	var grass_mesh := TreeKit.grass_clump(14, 0.32, 0.26, 11)
	var pattern := _pattern(grass_mesh, spacing, GRASS_CHUNK, 1)
	var sparse := _subset(pattern, 3, 1.55)
	_grass_mat = _grass_material(0)
	_grass_mat.set_shader_parameter("blade_height", 0.32)
	# Flowers: (kind, spacing, patchiness, freq, seed)
	var flower_defs := [[0, 1.35, 0.8, 0.05, 1.3], [1, 2.0, 0.9, 0.035, 7.1], [2, 1.7, 0.95, 0.03, 3.7], [3, 1.5, 0.75, 0.06, 9.2], [4, 2.5, 0.85, 0.05, 5.5]]
	var flower_patterns: Array[MultiMesh] = []
	_flower_mats.clear()
	for fd in flower_defs:
		var fm := _grass_material(1)
		fm.set_shader_parameter("use_vertex_color", true)
		fm.set_shader_parameter("patchiness", fd[2])
		fm.set_shader_parameter("patch_freq", fd[3])
		fm.set_shader_parameter("patch_seed", fd[4])
		fm.set_shader_parameter("fade_start", grass_distance * 0.5)
		fm.set_shader_parameter("fade_end", grass_distance * 0.9)
		fm.set_shader_parameter("blade_height", 0.5)
		fm.set_shader_parameter("density_scale", 1.0)
		_flower_mats.append(fm)
		flower_patterns.append(_pattern(TreeKit.flower(int(fd[0])), float(fd[1]) / sqrt(maxf(density, 0.1)), GRASS_CHUNK, 100 + int(fd[0]), 0.8, 1.3))
	var root := Node3D.new()
	root.name = "Grass"
	add_child(root)
	var count := ceili(ext / GRASS_CHUNK)
	var aabb := AABB(Vector3(-2, -10, -2), Vector3(GRASS_CHUNK + 4, 160, GRASS_CHUNK + 4))
	for cy in count:
		for cx in count:
			var g := _chunk_density(cx, cy)
			if g.x <= 0.01 and g.y <= 0.01:
				continue
			var origin := Vector3(cx * GRASS_CHUNK, 0, cy * GRASS_CHUNK)
			if g.x > 0.01:
				for lod in 2:
					var mi := MultiMeshInstance3D.new()
					mi.multimesh = pattern if lod == 0 else sparse
					mi.material_override = _grass_mat
					mi.position = origin
					mi.custom_aabb = aabb
					mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
					if lod == 0:
						mi.visibility_range_end = GRASS_NEAR
					else:
						mi.visibility_range_begin = GRASS_NEAR
						mi.visibility_range_end = grass_distance + 30.0
					root.add_child(mi)
			if g.y > 0.01:
				for k in flower_patterns.size():
					var fi := MultiMeshInstance3D.new()
					fi.multimesh = flower_patterns[k]
					fi.material_override = _flower_mats[k]
					fi.position = origin
					fi.custom_aabb = aabb
					fi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					fi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
					fi.visibility_range_end = grass_distance + 20.0
					root.add_child(fi)


## Every `step`-th instance of a pattern, scaled up (sparser far LOD).
static func _subset(src: MultiMesh, step: int, scale: float) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = src.mesh
	var n := src.instance_count / step
	mm.instance_count = n
	for i in n:
		var xf := src.get_instance_transform(i * step)
		mm.set_instance_transform(i, Transform3D(xf.basis.scaled(Vector3(scale, 1.1, scale)), xf.origin))
	return mm


## Max grass / flower density in a grass chunk.
func _chunk_density(cx: int, cy: int) -> Vector2:
	var tiles := int(GRASS_CHUNK / World.TILE_SIZE)
	var out := Vector2.ZERO
	for ty in range(cy * tiles, mini((cy + 1) * tiles, world.size)):
		for tx in range(cx * tiles, mini((cx + 1) * tiles, world.size)):
			var c := terrain.foliage.get_pixel(tx, ty)
			out.x = maxf(out.x, c.r)
			out.y = maxf(out.y, c.g)
	return out


# --- trees ---------------------------------------------------------------------

func _tree_mesh(kind: int, variant: int, lod: int) -> ArrayMesh:
	var key := Vector3i(kind, variant, lod)
	var cache := _near_meshes if lod == 0 else _far_meshes
	if not cache.has(key):
		cache[key] = TreeKit.tree(kind, variant, lod)
	return cache[key]


static func _hash(x: float, y: float) -> float:
	var h := sin(x * 127.1 + y * 311.7) * 43758.5453
	return h - floor(h)


func _build_trees() -> void:
	if _tree_root != null:
		_tree_root.queue_free()
	_tree_root = Node3D.new()
	_tree_root.name = "Trees"
	add_child(_tree_root)
	_tree_count = world.tree_tiles.size()
	_footprint_key = _structures_key()
	_tree_set.clear()
	for tt in world.tree_tiles:
		_tree_set[Vector2i(int(tt.x + 0.5), int(tt.y + 0.5))] = true
	_build_clearance()
	# Bucket by cell and kind/variant.
	var buckets: Dictionary = {}   # Vector3i(cell x, cell y, kind*10+variant) -> Array[Transform3D]
	for i in world.tree_tiles.size():
		var t := world.tree_tiles[i]
		var kind := int(world.tree_kinds[i]) if i < world.tree_kinds.size() else 0
		var hx := _hash(t.x, t.y)
		var hz := _hash(t.y + 3.1, t.x)
		var x := t.x * World.TILE_SIZE + 1.0 + (hx - 0.5) * 0.8
		var z := t.y * World.TILE_SIZE + 1.0 + (hz - 0.5) * 0.8
		var y := terrain.height_at(x, z) - 0.15
		var variant := int(hx * 1000.0) % TreeKit.VARIANTS
		var s := 0.8 + 0.45 * _hash(t.x * 1.7, t.y * 2.3)
		var tile := Vector2i(int(t.x + 0.5), int(t.y + 0.5))
		var clear: int = _clearance.get(tile, 3)
		if clear == 0:
			continue
		# Very dense forest (a tree on nearly every tile): draw roughly every
		# second or third one, a little larger, so crowns don't form a wall.
		if _tree_set.size() > 0 and _neighbours(tile) >= 7:
			if _hash(t.x * 3.1, t.y * 1.7) > 0.42:
				continue
			s *= 1.12
		s *= [0.0, 0.5, 0.72, 1.0][clear]
		var basis := Basis(Vector3.UP, hz * TAU).scaled(Vector3(s, s * (0.9 + 0.2 * hx), s))
		var key := Vector3i(int(x / CELL), int(z / CELL), kind * 10 + variant)
		if not buckets.has(key):
			buckets[key] = []
		(buckets[key] as Array).append(Transform3D(basis, Vector3(x, y, z)))
	for key in buckets:
		var k: Vector3i = key
		_add_tree_cell(buckets[key], k.z / 10, k.z % 10, true)


func _tint(xf: Transform3D) -> Color:
	var h := _hash(xf.origin.x * 0.37, xf.origin.z * 0.53)
	var h2 := _hash(xf.origin.z * 0.71, xf.origin.x * 0.29)
	var c := Color(0.5, 0.5, 0.5).lerp(Color(0.56, 0.52, 0.4), h)
	c = c.lerp(Color(0.44, 0.5, 0.46), h2 * 0.6)
	c.a = 1.0
	return c


func _add_tree_cell(xforms: Array, kind: int, variant: int, near: bool, far_only := false) -> void:
	for lod in 2:
		if lod == 0 and (far_only or not near):
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = _tree_mesh(kind, variant, lod)
		mm.instance_count = xforms.size()
		for i in xforms.size():
			var xf: Transform3D = xforms[i]
			mm.set_instance_transform(i, xf)
			mm.set_instance_custom_data(i, _tint(xf))
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		if not far_only:
			if lod == 0:
				mi.visibility_range_end = TREE_NEAR
			else:
				mi.visibility_range_begin = TREE_NEAR
		_tree_root.add_child(mi)


func _build_bushes_rocks() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = world.seed + 31
	var bushes: Array = [[], [], []]
	var rocks: Array = [[], [], []]
	var s := world.size
	var G := World.Ground
	for y in s:
		for x in s:
			var i := world.index(x, y)
			var g := world.ground[i]
			if g == G.WATER or g == G.ROAD_DIRT or g == G.ROAD_PAVED or g == G.FIELD:
				continue
			var f := float(world.fertility[i]) / 255.0
			var chance := 0.0
			match g:
				G.FOREST_FLOOR: chance = 0.10
				G.GRASS: chance = 0.012 * f
				G.MEADOW: chance = 0.02 * f
				G.SAND: chance = 0.02
				G.DIRT: chance = 0.01
			if terrain.foliage.get_pixel(x, y).r < 0.05 and g != G.FOREST_FLOOR:
				chance *= 0.1
			if rng.randf() < chance * density:
				var px := x * 2.0 + 1.0 + rng.randf_range(-0.8, 0.8)
				var pz := y * 2.0 + 1.0 + rng.randf_range(-0.8, 0.8)
				var sc := rng.randf_range(0.7, 1.4)
				var xf := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(sc, sc * rng.randf_range(0.8, 1.1), sc)), Vector3(px, terrain.height_at(px, pz) - 0.1, pz))
				(bushes[rng.randi_range(0, 2)] as Array).append(xf)
	for r in world.rock_tiles:
		var px := r.x * 2.0 + 1.0
		var pz := r.y * 2.0 + 1.0
		var sc := rng.randf_range(0.45, 1.5)
		var basis := Basis.from_euler(Vector3(rng.randf_range(-0.2, 0.2), rng.randf() * TAU, rng.randf_range(-0.2, 0.2))).scaled(Vector3(sc, sc * rng.randf_range(0.7, 1.1), sc))
		var xf := Transform3D(basis, Vector3(px, terrain.height_at(px, pz) - 0.2 * sc, pz))
		(rocks[rng.randi_range(0, 2)] as Array).append(xf)
	for v in 3:
		_add_simple(TreeKit.bush(v, 0), bushes[v], TREE_NEAR, true, TreeKit.bush(v, 1))
		_add_simple(TreeKit.rock(v), rocks[v], 0.0, true)


func _add_simple(mesh: Mesh, xforms: Array, near_end: float, shadows: bool, far_mesh: Mesh = null) -> void:
	if xforms.is_empty():
		return
	var cells: Dictionary = {}
	for xf in xforms:
		var o: Vector3 = (xf as Transform3D).origin
		var key := Vector2i(int(o.x / CELL), int(o.z / CELL))
		if not cells.has(key):
			cells[key] = []
		(cells[key] as Array).append(xf)
	for key in cells:
		var list: Array = cells[key]
		for lod in (2 if far_mesh != null else 1):
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_custom_data = true
			mm.mesh = mesh if lod == 0 else far_mesh
			mm.instance_count = list.size()
			for i in list.size():
				mm.set_instance_transform(i, list[i])
				mm.set_instance_custom_data(i, _tint(list[i]))
			var mi := MultiMeshInstance3D.new()
			mi.multimesh = mm
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if far_mesh != null:
				if lod == 0:
					mi.visibility_range_end = near_end
				else:
					mi.visibility_range_begin = near_end
			add_child(mi)


func _build_reeds() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = world.seed + 41
	var xforms: Array = []
	var shore := ValleyWater.shore_surfaces(world, terrain.surface)
	for y in world.size:
		for x in world.size:
			var i := world.index(x, y)
			var wl := shore[i]
			if wl <= 0.0:
				continue
			var h := world.height[i]
			if h > wl - 0.25 and h < wl + 0.35 and rng.randf() < 0.35:
				for k in 2:
					var px := x * 2.0 + 1.0 + rng.randf_range(-1.0, 1.0)
					var pz := y * 2.0 + 1.0 + rng.randf_range(-1.0, 1.0)
					var hh := terrain.height_at(px, pz)
					if hh < wl - 0.3 or hh > wl + 0.4:
						continue
					var sc := rng.randf_range(0.7, 1.2)
					xforms.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(sc, sc, sc)), Vector3(px, hh - 0.05, pz)))
	if xforms.is_empty():
		return
	var mat := ShaderMaterial.new()
	mat.shader = ViewMaterials.shader("foliage")
	mat.set_shader_parameter("noise_tex", ViewMaterials.noise_texture())
	mat.set_shader_parameter("wind_strength", 1.2)
	mat.set_shader_parameter("keep_normals", false)
	mat.set_shader_parameter("translucency", 0.4)
	var mesh := TreeKit.reeds(5)
	mesh.surface_set_material(0, mat)
	_add_simple(mesh, xforms, 0.0, false)


## Sparse far forests on the horizon ring hills.
func _build_horizon_forest() -> void:
	var noise := FastNoiseLite.new()
	noise.seed = world.seed + 99
	noise.frequency = 0.006
	var rng := RandomNumberGenerator.new()
	rng.seed = world.seed + 98
	var buckets: Dictionary = {}
	for i in terrain.ring_points.size():
		var p := terrain.ring_points[i]
		var off := terrain.ring_offsets[i]
		if off > 900.0:
			continue
		var n := noise.get_noise_2d(p.x, p.z)
		var k := 3 if n > 0.05 else (1 if n > -0.25 else 0)
		for j in k:
			var spread := clampf(off * 0.08, 2.0, 30.0)
			var q := p + Vector3(rng.randf_range(-spread, spread), 0, rng.randf_range(-spread, spread))
			var kind := 2 if (p.y > 45.0 or rng.randf() < 0.35) else (0 if rng.randf() < 0.7 else 1)
			var variant := rng.randi_range(0, TreeKit.VARIANTS - 1)
			var s := rng.randf_range(0.9, 1.4) * (1.0 + off / 600.0)
			var xf := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s, s)), Vector3(q.x, p.y - 0.3, q.z))
			var key := Vector3i(int(q.x / 256.0), int(q.z / 256.0), kind * 10 + variant)
			if not buckets.has(key):
				buckets[key] = []
			(buckets[key] as Array).append(xf)
	for key in buckets:
		var kk: Vector3i = key
		_add_tree_cell(buckets[key], kk.z / 10, kk.z % 10, false, true)



## Changes whenever a structure is added, removed or moved.
func _structures_key() -> int:
	var h := world.structures.size()
	for id in world.structures:
		var st: Structure = world.structures[id]
		h = (h * 31 + st.id * 7 + st.tile.x * 131 + st.tile.y * 17) & 0x7fffffff
	return h


func _build_clearance() -> void:
	_clearance.clear()
	for id in world.structures:
		var st: Structure = world.structures[id]
		var road := ViewCatalog.is_road(st.type)
		var r := 0 if road else 2
		for y in range(st.tile.y - r, st.tile.y + st.footprint.y + r):
			for x in range(st.tile.x - r, st.tile.x + st.footprint.x + r):
				var dx := maxi(maxi(st.tile.x - x, x - (st.tile.x + st.footprint.x - 1)), 0)
				var dy := maxi(maxi(st.tile.y - y, y - (st.tile.y + st.footprint.y - 1)), 0)
				var c := maxi(dx, dy)
				if road:
					c = 1
				var k := Vector2i(x, y)
				_clearance[k] = mini(int(_clearance.get(k, 3)), c)



func _neighbours(t: Vector2i) -> int:
	var n := 0
	for y in range(-1, 2):
		for x in range(-1, 2):
			if (x != 0 or y != 0) and _tree_set.has(t + Vector2i(x, y)):
				n += 1
	return n
