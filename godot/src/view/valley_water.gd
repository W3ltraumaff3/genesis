class_name ValleyWater
extends Node3D
## Water surface at world.water_level over every tile that is (or borders)
## water, extended beyond the world edge where rivers leave it. Rendered with
## the stylised water shader (depth tint, refraction, fresnel, scrolling
## normals, shoreline foam).

var material: ShaderMaterial
var mesh_instance: MeshInstance3D


func build(w: World, terrain: ValleyTerrain) -> void:
	material = ShaderMaterial.new()
	material.shader = ViewMaterials.shader("water")
	material.set_shader_parameter("normal_tex", ViewMaterials.noise_normal_texture())
	material.set_shader_parameter("noise_tex", ViewMaterials.noise_texture())
	var s := w.size
	var wl := w.water_level
	var wet := PackedByteArray()
	wet.resize(s * s)
	# Tiles whose terrain dips below the surface, dilated by two tiles.
	for y in s:
		for x in s:
			if w.height[w.index(x, y)] < wl + 0.15:
				for yy in range(maxi(y - 2, 0), mini(y + 3, s)):
					for xx in range(maxi(x - 2, 0), mini(x + 3, s)):
						wet[yy * s + xx] = 1
	var verts := PackedVector3Array()
	var idx := PackedInt32Array()
	var ts := World.TILE_SIZE
	var ext := float(s) * ts
	for y in s:
		var x := 0
		while x < s:
			if wet[y * s + x] == 0:
				x += 1
				continue
			var x0 := x
			while x < s and wet[y * s + x] == 1:
				x += 1
			# Merge runs into one strip; extend edge strips outwards.
			var ax := float(x0) * ts
			var bx := float(x) * ts
			if x0 == 0:
				ax -= 260.0
			if x == s:
				bx += 260.0
			var az := float(y) * ts
			var bz := az + ts
			_quad(verts, idx, ax, az, bx, bz, wl)
			if y == 0:
				_quad(verts, idx, ax, -260.0, bx, 0.0, wl)
			if y == s - 1:
				_quad(verts, idx, ax, ext, bx, ext + 260.0, wl)
	if idx.is_empty():
		return
	var norms := PackedVector3Array()
	norms.resize(verts.size())
	norms.fill(Vector3.UP)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh_instance = MeshInstance3D.new()
	mesh_instance.mesh = m
	mesh_instance.material_override = material
	mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh_instance.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	add_child(mesh_instance)


static func _quad(verts: PackedVector3Array, idx: PackedInt32Array, ax: float, az: float, bx: float, bz: float, y: float) -> void:
	var b := verts.size()
	verts.append(Vector3(ax, y, az))
	verts.append(Vector3(bx, y, az))
	verts.append(Vector3(bx, y, bz))
	verts.append(Vector3(ax, y, bz))
	idx.append_array([b, b + 1, b + 2, b, b + 2, b + 3])
