class_name ValleyWater
extends Node3D
## Water surfaces. Rivers descend, so the surface height comes per tile from
## `world.water_surface` (SIM; 0 on dry land) or `ground == WATER`. The global
## `water_level` floods tiles below it only in worlds without a ground layer:
## it is the lowest surface (the river mouth), and land lower than that is
## still land (it had drawn as a white sheet of shore foam). The mesh is a tile
## grid over water tiles (plus a one-tile skirt under the banks); corner
## heights average the neighbouring surfaces. COLOR.rg carries the flow
## direction (downhill along the surface), COLOR.b the steepness (rapids
## foam), for the stylised water shader. Rivers that leave the map extend
## beyond the edge.

const EXTEND := 260.0

var material: ShaderMaterial
var mesh_instance: MeshInstance3D
var surface := PackedFloat32Array()   ## per tile, 0 = dry


## Surface height per tile (0 = no water).
static func surfaces(w: World) -> PackedFloat32Array:
	var s := w.size
	var out := PackedFloat32Array()
	out.resize(s * s)
	var has_ws := w.water_surface.size() == s * s
	var has_ground := w.ground.size() == s * s
	for i in s * s:
		var v := 0.0
		if has_ws and w.water_surface[i] > 0.0:
			v = w.water_surface[i]
		elif has_ground and w.ground[i] == World.Ground.WATER:
			v = maxf(w.water_level, w.height[i] + 0.4)
		elif not has_ground and w.height[i] < w.water_level:
			v = w.water_level
		out[i] = v
	return out


## Surfaces spread two tiles onto the land (max of the neighbours) so shore
## shading knows the height of the nearby water. 0 = no water near.
static func shore_surfaces(w: World, surf: PackedFloat32Array) -> PackedFloat32Array:
	var s := w.size
	var out := surf.duplicate()
	for pass_i in 2:
		var src := out.duplicate()
		for y in s:
			for x in s:
				var i := y * s + x
				if src[i] > 0.0:
					continue
				var m := 0.0
				for o in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var xx: int = x + o.x
					var yy: int = y + o.y
					if xx >= 0 and yy >= 0 and xx < s and yy < s:
						m = maxf(m, src[yy * s + xx])
				out[i] = m
	return out


func build(w: World, terrain: ValleyTerrain) -> void:
	material = ShaderMaterial.new()
	material.shader = ViewMaterials.shader("water")
	material.set_shader_parameter("normal_tex", ViewMaterials.noise_normal_texture())
	material.set_shader_parameter("noise_tex", ViewMaterials.noise_texture())
	surface = surfaces(w)
	var s := w.size
	var ts := World.TILE_SIZE
	# Wet tiles: water plus a one-tile skirt (so the surface tucks under banks).
	var wet := PackedByteArray()
	wet.resize(s * s)
	for y in s:
		for x in s:
			if surface[y * s + x] <= 0.0:
				continue
			for yy in range(maxi(y - 1, 0), mini(y + 2, s)):
				for xx in range(maxi(x - 1, 0), mini(x + 2, s)):
					wet[yy * s + xx] = 1
	# Corner heights: mean surface of the water tiles touching the corner.
	var n := s + 1
	var corner := PackedFloat32Array()
	corner.resize(n * n)
	for cy in n:
		for cx in n:
			var sum := 0.0
			var cnt := 0
			for o in [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(0, 0)]:
				var tx: int = cx + o.x
				var ty: int = cy + o.y
				if tx >= 0 and ty >= 0 and tx < s and ty < s and surface[ty * s + tx] > 0.0:
					sum += surface[ty * s + tx]
					cnt += 1
			corner[cy * n + cx] = sum / float(cnt) if cnt > 0 else -1.0
	# Corners next to water only (skirt): borrow the nearest valid neighbour.
	for pass_i in 2:
		var src := corner.duplicate()
		for cy in n:
			for cx in n:
				if src[cy * n + cx] >= 0.0:
					continue
				var best := -1.0
				for o in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1)]:
					var xx: int = cx + o.x
					var yy: int = cy + o.y
					if xx >= 0 and yy >= 0 and xx < n and yy < n:
						best = maxf(best, src[yy * n + xx])
				corner[cy * n + cx] = best
	# Skirt corners over land lower than the water (a hollow beside the river)
	# sink below the ground there, so the surface meets the land along the
	# shore instead of covering it with a sheet of shallow foam.
	for cy in n:
		for cx in n:
			var i := cy * n + cx
			if corner[i] < 0.0 or _touches_water(cx, cy, s):
				continue
			var g := terrain.height_at(float(cx) * ts, float(cy) * ts) if terrain != null else corner[i]
			corner[i] = minf(corner[i], g - 0.15)
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	for y in s:
		for x in s:
			if wet[y * s + x] == 0:
				continue
			var h00 := corner[y * n + x]
			var h10 := corner[y * n + x + 1]
			var h01 := corner[(y + 1) * n + x]
			var h11 := corner[(y + 1) * n + x + 1]
			if h00 < 0.0 or h10 < 0.0 or h01 < 0.0 or h11 < 0.0:
				continue
			# Flow: downhill along the surface gradient (m per tile).
			var gx := ((h10 + h11) - (h00 + h01)) * 0.5
			var gz := ((h01 + h11) - (h00 + h10)) * 0.5
			var flow := -Vector2(gx, gz)
			var steep := clampf(flow.length() * 2.5, 0.0, 1.0)
			var fd := flow.normalized() if flow.length() > 0.002 else Vector2.ZERO
			var col := Color(fd.x * 0.5 + 0.5, fd.y * 0.5 + 0.5, steep, 1.0)
			var ax := float(x) * ts
			var az := float(y) * ts
			var bx := ax + ts
			var bz := az + ts
			# Extend rivers past the map edge.
			if x == 0:
				ax -= EXTEND
			if x == s - 1:
				bx += EXTEND
			if y == 0:
				az -= EXTEND
			if y == s - 1:
				bz += EXTEND
			var b := verts.size()
			verts.append(Vector3(ax, h00, az))
			verts.append(Vector3(bx, h10, az))
			verts.append(Vector3(bx, h11, bz))
			verts.append(Vector3(ax, h01, bz))
			for k in 4:
				cols.append(col)
			idx.append_array([b, b + 1, b + 2, b, b + 2, b + 3])
	if idx.is_empty():
		return
	var norms := PackedVector3Array()
	norms.resize(verts.size())
	norms.fill(Vector3.UP)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh_instance = MeshInstance3D.new()
	mesh_instance.mesh = m
	mesh_instance.material_override = material
	mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh_instance.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(mesh_instance)


## True when grid corner (cx, cy) touches a water tile.
func _touches_water(cx: int, cy: int, s: int) -> bool:
	for o in [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(0, 0)]:
		var tx: int = cx + o.x
		var ty: int = cy + o.y
		if tx >= 0 and ty >= 0 and tx < s and ty < s and surface[ty * s + tx] > 0.0:
			return true
	return false


## Water surface height at a tile (0 = dry).
func surface_at(t: Vector2i) -> float:
	if surface.is_empty():
		return 0.0
	var s := int(sqrt(float(surface.size())))
	if t.x < 0 or t.y < 0 or t.x >= s or t.y >= s:
		return 0.0
	return surface[t.y * s + t.x]


## Rain on the water (ripples) 0..1.
func set_rain(v: float) -> void:
	if material != null:
		material.set_shader_parameter("rain", v)
