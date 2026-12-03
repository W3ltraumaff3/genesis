class_name ValleyTerrain
extends Node3D
## Terrain renderer: smooth, chunked heightfield (two LODs per chunk via
## visibility ranges, skirts hide LOD cracks), an outer "horizon ring" of
## procedural hills around the playable area, and data textures for the
## splat shader (ground kinds), foliage density and a GPU heightmap that grass
## and flowers sample in their vertex shaders.
##
## Height grid: vertices at tile centres, upsampled `sub` times linearly, so
## the rendered surface is exactly the bilinear interpolation of World.height
## between tile centres. `height_at(x, z)` is the single height source for
## everything placed on the ground (VIEW and UI). Grid vertex (i, j) sits at world (1 + i*step, 1 + j*step)
## with step = TILE_SIZE / sub.

const G := World.Ground
const CHUNK_TILES := 32
const RING_ROWS := [0.0, 3.0, 8.0, 15.0, 25.0, 40.0, 60.0, 90.0, 130.0, 180.0, 250.0, 340.0, 460.0, 620.0, 820.0, 1100.0, 1500.0]

var world: World
var sub := 2
var step := 1.0
var n := 0                         ## grid vertices per side
var grid := PackedFloat32Array()   ## upsampled heights
## Full-detail terrain chunks up to this distance (preset terrain_lod_distance).
var lod0_end := 190.0
var material: ShaderMaterial
var splat0 := Image.new()
var splat1 := Image.new()
var foliage := Image.new()
var splat0_tex: ImageTexture
var splat1_tex: ImageTexture
var foliage_tex: ImageTexture
var height_tex: ImageTexture
var ring_points := PackedVector3Array()   ## outer ring vertices (for far trees)
var ring_offsets := PackedFloat32Array()   ## distance outside the world per ring vertex
var surface := PackedFloat32Array()        ## water surface per tile (0 = dry), see ValleyWater
var surface_tex: ImageTexture              ## shore surfaces for wet banks
var _chunks: Array[MeshInstance3D] = []
## Rows of the per-tile ground layer rebuilt per frame by process_ground().
const BASE_ROWS_PER_FRAME := 12
## Ground/fertility layer (before the structure overlay) and the key of the
## ground + fertility it was built from; a sliced rebuild fills _job*.
var _base0 := PackedByteArray()
var _base1 := PackedByteArray()
var _basef := PackedByteArray()
var _base_key := 0
var _base_job := -1
var _job_key := 0
var _job0 := PackedByteArray()
var _job1 := PackedByteArray()
var _jobf := PackedByteArray()


func build(w: World) -> void:
	world = w
	sub = 2 if w.size <= 256 else 1
	step = World.TILE_SIZE / float(sub)
	_build_grid()
	surface = ValleyWater.surfaces(w)
	_build_material()
	update_ground()
	_build_chunks()
	_build_ring()


func extent_m() -> float:
	return float(world.size) * World.TILE_SIZE


# --- height grid -----------------------------------------------------------

func _build_grid() -> void:
	var s := world.size
	n = (s - 1) * sub + 1
	# Pass 1: upsample along x for every tile row.
	var rows := PackedFloat32Array()
	rows.resize(n * s)
	for y in s:
		var base := y * s
		for i in n:
			var fx := float(i) / float(sub)
			var x1 := int(fx)
			var t := fx - float(x1)
			if t < 1e-5:
				rows[y * n + i] = world.height[base + x1]
				continue
			var x0 := maxi(x1 - 1, 0)
			var x2 := mini(x1 + 1, s - 1)
			var x3 := mini(x1 + 2, s - 1)
			rows[y * n + i] = lerpf(world.height[base + x1], world.height[base + x2], t)
	# Pass 2: along y.
	grid.resize(n * n)
	for j in n:
		var fy := float(j) / float(sub)
		var y1 := int(fy)
		var t := fy - float(y1)
		var y0 := maxi(y1 - 1, 0)
		var y2 := mini(y1 + 1, s - 1)
		var y3 := mini(y1 + 2, s - 1)
		for i in n:
			if t < 1e-5:
				grid[j * n + i] = rows[y1 * n + i]
			else:
				grid[j * n + i] = lerpf(rows[y1 * n + i], rows[y2 * n + i], t)
	var img := Image.create_from_data(n, n, false, Image.FORMAT_RF, grid.to_byte_array())
	height_tex = ImageTexture.create_from_image(img)


static func _cr(p0: float, p1: float, p2: float, p3: float, t: float) -> float:
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)


func _g(i: int, j: int) -> float:
	return grid[clampi(j, 0, n - 1) * n + clampi(i, 0, n - 1)]


## Terrain height at a world position (bilinear on the grid, clamped).
func height_at(x: float, z: float) -> float:
	var gx := clampf((x - 1.0) / step, 0.0, float(n - 1))
	var gz := clampf((z - 1.0) / step, 0.0, float(n - 1))
	var i := mini(int(gx), n - 2)
	var j := mini(int(gz), n - 2)
	var tx := gx - float(i)
	var tz := gz - float(j)
	var h00 := grid[j * n + i]
	var h10 := grid[j * n + i + 1]
	var h01 := grid[(j + 1) * n + i]
	var h11 := grid[(j + 1) * n + i + 1]
	return lerpf(lerpf(h00, h10, tx), lerpf(h01, h11, tx), tz)


func normal_at(x: float, z: float) -> Vector3:
	var e := step
	var hx := height_at(x + e, z) - height_at(x - e, z)
	var hz := height_at(x, z + e) - height_at(x, z - e)
	return Vector3(-hx, 2.0 * e, -hz).normalized()


func _grid_normal(i: int, j: int) -> Vector3:
	var hx := _g(i + 1, j) - _g(i - 1, j)
	var hz := _g(i, j + 1) - _g(i, j - 1)
	return Vector3(-hx, 2.0 * step, -hz).normalized()


# --- ground data textures ---------------------------------------------------

func _build_material() -> void:
	material = ShaderMaterial.new()
	material.shader = ViewMaterials.shader("terrain")
	material.set_shader_parameter("noise_tex", ViewMaterials.noise_texture())
	material.set_shader_parameter("world_size_m", extent_m())
	material.set_shader_parameter("water_level", world.water_level)
	var shore := ValleyWater.shore_surfaces(world, surface)
	surface_tex = ImageTexture.create_from_image(Image.create_from_data(world.size, world.size, false, Image.FORMAT_RF, shore.to_byte_array()))
	material.set_shader_parameter("surface_tex", surface_tex)
	var layers := TerrainLayers.build()
	material.set_shader_parameter("albedo_arr", layers["albedo"])
	material.set_shader_parameter("normal_arr", layers["normal"])
	material.set_shader_parameter("textured_mask", layers["mask"])


## Rebuilds splat and foliage textures from `ground`, `fertility` and the
## structures (roads, fields, trampled earth around buildings), all at once.
func update_ground() -> void:
	_base_job = -1
	_build_base_rows(_ground_key(), 0, world.size)
	_compose_ground()


## Same result as update_ground(), spread over frames so a structure change
## never stalls one: the structure overlay is redrawn at once (cheap), the
## per-tile ground/fertility layer only when `ground` or `fertility` changed,
## then in slices of BASE_ROWS_PER_FRAME rows by process_ground().
func request_ground_update() -> void:
	var key := _ground_key()
	if key != _base_key and key != _job_key:
		_job_key = key
		_base_job = 0
		_job0 = PackedByteArray()
		_job1 = PackedByteArray()
		_jobf = PackedByteArray()
		_job0.resize(world.size * world.size * 4)
		_job1.resize(world.size * world.size * 4)
		_jobf.resize(world.size * world.size * 3)
	_compose_ground()


## Advances a sliced ground rebuild (call once per frame). True while busy.
func process_ground() -> bool:
	if _base_job < 0:
		return false
	var s := world.size
	var end := mini(_base_job + BASE_ROWS_PER_FRAME, s)
	_fill_base(_job0, _job1, _jobf, _base_job, end)
	_base_job = end
	if _base_job >= s:
		_base_job = -1
		_base0 = _job0
		_base1 = _job1
		_basef = _jobf
		_base_key = _job_key
		_job_key = 0
		_compose_ground()
	return true


func ground_busy() -> bool:
	return _base_job >= 0


func _ground_key() -> int:
	return hash(world.ground) ^ (hash(world.fertility) * 31)


func _build_base_rows(key: int, y0: int, y1: int) -> void:
	var s := world.size
	_base0 = PackedByteArray()
	_base1 = PackedByteArray()
	_basef = PackedByteArray()
	_base0.resize(s * s * 4)
	_base1.resize(s * s * 4)
	_basef.resize(s * s * 3)
	_fill_base(_base0, _base1, _basef, y0, y1)
	_base_key = key


## Ground kinds and foliage density from `ground` and `fertility` for rows [y0, y1).
func _fill_base(d0: PackedByteArray, d1: PackedByteArray, df: PackedByteArray, y0: int, y1: int) -> void:
	var s := world.size
	for i in range(y0 * s, y1 * s):
		var g := world.ground[i]
		var o := i * 4
		match g:
			G.MEADOW: d0[o] = 255
			G.DIRT: d0[o + 1] = 255
			G.SAND: d0[o + 2] = 255
			G.FOREST_FLOOR: d0[o + 3] = 255
			G.WATER:
				d0[o + 1] = 110
				d0[o + 2] = 145
			G.FIELD: d1[o] = 255
			G.ROAD_DIRT: d1[o + 1] = 255
			G.ROAD_PAVED: d1[o + 2] = 255
			G.ROCK: d1[o + 3] = 255
		var f := world.fertility[i]
		var grass := 0.0
		var flowers := 0.0
		match g:
			G.GRASS:
				grass = 0.55 + 0.45 * float(f) / 255.0
				flowers = 0.12 * float(f) / 255.0
			G.MEADOW:
				grass = 0.8 + 0.2 * float(f) / 255.0
				flowers = 0.25 + 0.5 * float(f) / 255.0
			G.FOREST_FLOOR:
				grass = 0.35
				flowers = 0.05
			G.DIRT:
				grass = 0.15
		df[i * 3] = int(clampf(grass, 0.0, 1.0) * 255.0)
		df[i * 3 + 1] = int(clampf(flowers, 0.0, 1.0) * 255.0)
		# B: meadow edges (water, forest, bare ground, fields); the grass shader
		# blurs it (mip level) so flowers gather along edges and paths.
		df[i * 3 + 2] = 0 if (g == G.MEADOW or g == G.GRASS) else 255


## Base layer + structures (roads, fields, plazas; worn earth around
## buildings) -> splat and foliage textures.
func _compose_ground() -> void:
	var s := world.size
	var d0 := _base0.duplicate()
	var d1 := _base1.duplicate()
	var df := _basef.duplicate()
	for id in world.structures:
		var st: Structure = world.structures[id]
		var road := ViewCatalog.is_road(st.type)
		var field := st.type == "farm_field"
		var deco := ViewCatalog.category_of(st.type) == "decoration"
		var m := 0 if road or field or deco else 1
		for yy in range(st.tile.y - m, st.tile.y + st.footprint.y + m):
			for xx in range(st.tile.x - m, st.tile.x + st.footprint.x + m):
				if not world.in_bounds(xx, yy):
					continue
				var i := world.index(xx, yy)
				var o := i * 4
				var inside := xx >= st.tile.x and yy >= st.tile.y and xx < st.tile.x + st.footprint.x and yy < st.tile.y + st.footprint.y
				if road and surface[i] > 0.0:
					continue
				if road:
					d1[o + 1] = 255 if st.type == "road_dirt" else d1[o + 1]
					d1[o + 2] = 255 if st.type == "road_paved" or st.type == "road_avenue" else d1[o + 2]
					d0[o] = 0
					d0[o + 3] = 0
					df[i * 3] = 0
					df[i * 3 + 1] = 0
					df[i * 3 + 2] = 255
				elif field:
					d1[o] = 255 if st.stage >= 1 else 120
					df[i * 3] = 0
					df[i * 3 + 1] = 0
					df[i * 3 + 2] = 255
				elif inside:
					if not deco:
						d0[o + 1] = maxi(d0[o + 1], 200)
					df[i * 3] = 0
					df[i * 3 + 1] = 0 if not deco else df[i * 3 + 1]
				else:
					d0[o + 1] = maxi(d0[o + 1], 90)
					df[i * 3] = mini(df[i * 3], 120)
					df[i * 3 + 2] = 255
	splat0 = Image.create_from_data(s, s, false, Image.FORMAT_RGBA8, d0)
	splat1 = Image.create_from_data(s, s, false, Image.FORMAT_RGBA8, d1)
	foliage = Image.create_from_data(s, s, false, Image.FORMAT_RGB8, df)
	foliage.generate_mipmaps()
	if splat0_tex == null:
		splat0_tex = ImageTexture.create_from_image(splat0)
		splat1_tex = ImageTexture.create_from_image(splat1)
		foliage_tex = ImageTexture.create_from_image(foliage)
	else:
		splat0_tex.update(splat0)
		splat1_tex.update(splat1)
		foliage_tex.update(foliage)
	material.set_shader_parameter("splat0", splat0_tex)
	material.set_shader_parameter("splat1", splat1_tex)


## Foliage density at a world position (R grass, G flowers), 0..1.
func foliage_at(x: float, z: float) -> Vector2:
	var tx := clampi(int(x / World.TILE_SIZE), 0, world.size - 1)
	var tz := clampi(int(z / World.TILE_SIZE), 0, world.size - 1)
	var c := foliage.get_pixel(tx, tz)
	return Vector2(c.r, c.g)


# --- chunk meshes -----------------------------------------------------------

## Moves the full-detail / coarse switch distance of the built chunks.
func set_lod_distance(d: float) -> void:
	lod0_end = d
	for c in _chunks:
		if str(c.name).ends_with("_L0"):
			c.visibility_range_end = d
		else:
			c.visibility_range_begin = d


func _build_chunks() -> void:
	for c in _chunks:
		c.queue_free()
	_chunks.clear()
	var cells := CHUNK_TILES * sub
	var count := ceili(float(n - 1) / float(cells))
	for cj in count:
		for ci in count:
			var i0 := ci * cells
			var j0 := cj * cells
			var i1 := mini(i0 + cells, n - 1)
			var j1 := mini(j0 + cells, n - 1)
			for lod in 2:
				var mi := MeshInstance3D.new()
				mi.name = "Chunk_%d_%d_L%d" % [ci, cj, lod]
				mi.mesh = _chunk_mesh(i0, j0, i1, j1, 1 if lod == 0 else 4)
				mi.material_override = material
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
				mi.gi_mode = GeometryInstance3D.GI_MODE_STATIC
				if lod == 0:
					mi.visibility_range_end = lod0_end
				else:
					mi.visibility_range_begin = lod0_end
				add_child(mi)
				_chunks.append(mi)


func _chunk_mesh(i0: int, j0: int, i1: int, j1: int, stride: int) -> ArrayMesh:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	var is_: Array[int] = []
	var js: Array[int] = []
	var i := i0
	while i < i1:
		is_.append(i)
		i += stride
	is_.append(i1)
	var j := j0
	while j < j1:
		js.append(j)
		j += stride
	js.append(j1)
	var w := is_.size()
	var h := js.size()
	for jj in h:
		for ii in w:
			var gi := is_[ii]
			var gj := js[jj]
			verts.append(Vector3(1.0 + gi * step, grid[gj * n + gi], 1.0 + gj * step))
			norms.append(_grid_normal(gi, gj))
			cols.append(_vertex_color(gi, gj))
	for jj in h - 1:
		for ii in w - 1:
			var a := jj * w + ii
			var b := a + 1
			var c := a + w
			var d := c + 1
			# Clockwise seen from above.
			idx.append_array([a, b, d, a, d, c])
	# Skirts: a strip one metre down along each border.
	var border: Array[PackedInt32Array] = [PackedInt32Array(), PackedInt32Array(), PackedInt32Array(), PackedInt32Array()]
	for ii in w:
		border[0].append(ii)                    # north edge, west->east
		border[1].append((h - 1) * w + (w - 1 - ii))   # south edge, east->west
	for jj in h:
		border[2].append((h - 1 - jj) * w)      # west edge, south->north
		border[3].append(jj * w + (w - 1))      # east edge, north->south
	for e in border:
		var first := verts.size()
		for k in e.size():
			var v := verts[e[k]]
			verts.append(v - Vector3(0, 1.5, 0))
			norms.append(norms[e[k]])
			cols.append(cols[e[k]])
		for k in e.size() - 1:
			var t0 := e[k]
			var t1 := e[k + 1]
			var b0 := first + k
			var b1 := first + k + 1
			idx.append_array([t0, b1, t1, t0, b0, b1])
			idx.append_array([t0, t1, b1, t0, b1, b0])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return m


func _vertex_color(gi: int, gj: int) -> Color:
	var tx := clampi(roundi(float(gi) / float(sub)), 0, world.size - 1)
	var ty := clampi(roundi(float(gj) / float(sub)), 0, world.size - 1)
	var f := float(world.fertility[world.index(tx, ty)]) / 255.0
	return Color(f, 0.0, 0.0, 1.0)


# --- outer ring ---------------------------------------------------------------

## Procedural hills around the world so the horizon is landscape, not a void.
func _build_ring() -> void:
	var perim := PackedVector2Array()   # grid indices around the border, clockwise from above
	for i in n:
		perim.append(Vector2(i, 0))
	for j in range(1, n):
		perim.append(Vector2(n - 1, j))
	for i in range(n - 2, -1, -1):
		perim.append(Vector2(i, n - 1))
	for j in range(n - 2, 0, -1):
		perim.append(Vector2(0, j))
	var dec := 2 if sub == 2 else 1
	var loop := PackedVector2Array()
	for k in range(0, perim.size(), dec):
		loop.append(perim[k])
	var lo := 1.0
	var hi := 1.0 + float(n - 1) * step
	var cx := (lo + hi) * 0.5
	var half := (hi - lo) * 0.5
	var hills := FastNoiseLite.new()
	hills.seed = world.seed + 77
	hills.frequency = 0.0035
	hills.fractal_octaves = 5
	var ridges := FastNoiseLite.new()
	ridges.seed = world.seed + 78
	ridges.frequency = 0.0016
	ridges.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	ridges.fractal_octaves = 3
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	var rows := RING_ROWS.size()
	var m := loop.size()
	ring_points.clear()
	ring_offsets.clear()
	for r in rows:
		var off: float = RING_ROWS[r]
		var sc := (half + off) / half
		for k in m:
			var g := loop[k]
			var x0 := 1.0 + g.x * step
			var z0 := 1.0 + g.y * step
			var p := Vector2(cx + (x0 - cx) * sc, cx + (z0 - cx) * sc)
			var h0 := grid[int(g.y) * n + int(g.x)]
			var low := h0 < world.water_level + 0.5
			var t := smoothstep(0.0, 160.0 if low else 70.0, off)
			var target := world.water_level + 8.0 + (hills.get_noise_2d(p.x, p.y) * 0.5 + 0.5) * 55.0
			target += (ridges.get_noise_2d(p.x, p.y) * 0.5 + 0.5) * 110.0 * smoothstep(150.0, 900.0, off)
			var hgt := lerpf(h0, target, t)
			if low and off < 120.0:
				hgt = minf(hgt, h0 + off * 0.02)
			verts.append(Vector3(p.x, hgt, p.y))
			var fert := 0.6 + 0.3 * hills.get_noise_2d(p.y, p.x)
			cols.append(Color(fert, 0.0, 0.0, 1.0))
			if r > 0:
				ring_points.append(Vector3(p.x, hgt, p.y))
				ring_offsets.append(off)
	var idx := PackedInt32Array()
	for r in rows - 1:
		for k in m:
			var a := r * m + k
			var b := r * m + (k + 1) % m
			var c := (r + 1) * m + k
			var d := (r + 1) * m + (k + 1) % m
			idx.append_array([a, c, d, a, d, b])
	# Normals from triangles (smooth).
	var norms := PackedVector3Array()
	norms.resize(verts.size())
	for t in range(0, idx.size(), 3):
		var fn := (verts[idx[t + 2]] - verts[idx[t]]).cross(verts[idx[t + 1]] - verts[idx[t]])
		norms[idx[t]] += fn
		norms[idx[t + 1]] += fn
		norms[idx[t + 2]] += fn
	# The first row must match the chunk normals exactly to avoid a seam.
	for k in m:
		var g := loop[k]
		norms[k] = _grid_normal(int(g.x), int(g.y))
	for v in norms.size():
		norms[v] = norms[v].normalized()
		if norms[v].y < 0.0:
			norms[v] = -norms[v]
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mi := MeshInstance3D.new()
	mi.name = "HorizonRing"
	mi.mesh = mesh
	mi.material_override = material
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(mi)


## Height of the extended landscape (inside: terrain; outside: ring estimate).
func height_any(x: float, z: float) -> float:
	return height_at(x, z)
