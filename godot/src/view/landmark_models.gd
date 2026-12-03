class_name LandmarkModels
extends RefCounted
## Pixal3D landmark models (plan §5, graphics.md §7):
## `res://assets/models/landmarks/<id>/<id>.glb` and an optional
## `<id>_lod.glb`. Every mesh of the scene is merged into one mesh in the
## kit's local frame: base at y = 0, centred on the footprint (x 0..w,
## z 0..d metres), front +Z (turned a quarter when the model's long side
## does not match the footprint's), scaled uniformly to fill the footprint.
## The merged mesh gets automatic LODs. A missing model returns {} and the
## view draws the KitLandmarks stand-in.
##
## While a landmark is built the model rises bottom-up: `reveal_mesh()` has
## the same geometry with `landmark_reveal` materials that discard
## everything above the per-instance `reveal_y` (metres above the base).

static var root_dir := "res://assets/models/landmarks"
static var _cache: Dictionary = {}
static var _reveal: Dictionary = {}       ## key -> ArrayMesh with reveal materials
static var _reveal_mats: Dictionary = {}  ## source material -> ShaderMaterial

## Share of the footprint the model may fill (a margin for the plinth edge).
const FILL := 0.96


static func path_for(id: String, lod := false) -> String:
	return "%s/%s/%s%s.glb" % [root_dir, id, id, "_lod" if lod else ""]


static func has_model(id: String) -> bool:
	var p := path_for(id)
	return ResourceLoader.exists(p) or FileAccess.file_exists(p)


static func clear_cache() -> void:
	_cache.clear()
	_reveal.clear()


## {mesh: ArrayMesh, lod: ArrayMesh or null, height: float} for a footprint
## of `size` tiles, or {} when the model is missing or empty.
static func get_model(id: String, size: Vector2i) -> Dictionary:
	var key := "%s|%d|%d" % [id, size.x, size.y]
	if _cache.has(key):
		return _cache[key]
	var out := {}
	var w := float(size.x) * World.TILE_SIZE
	var d := float(size.y) * World.TILE_SIZE
	var main := _load_merged(path_for(id))
	if not main.is_empty():
		var xf := _fit(main["aabb"], w, d)
		var mesh := _bake(main["parts"], xf, true)
		var aabb: AABB = xf * (main["aabb"] as AABB)
		var lod: ArrayMesh = null
		var low := _load_merged(path_for(id, true))
		if not low.is_empty():
			lod = _bake(low["parts"], _fit(low["aabb"], w, d), false)
		if mesh != null:
			out = {"mesh": mesh, "lod": lod, "height": aabb.size.y}
	_cache[key] = out
	return out


## The model's geometry with reveal materials (shared per source material).
static func reveal_mesh(id: String, size: Vector2i) -> ArrayMesh:
	var key := "%s|%d|%d" % [id, size.x, size.y]
	if _reveal.has(key):
		return _reveal[key]
	var m := get_model(id, size)
	if m.is_empty():
		return null
	var src: ArrayMesh = m["mesh"]
	var out := ArrayMesh.new()
	for si in src.get_surface_count():
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, src.surface_get_arrays(si))
		out.surface_set_material(si, reveal_material(src.surface_get_material(si)))
	_reveal[key] = out
	return out


## A `landmark_reveal` shader material with the look of `src` (albedo,
## normal, roughness and metallic maps of a StandardMaterial3D).
static func reveal_material(src: Material) -> ShaderMaterial:
	if _reveal_mats.has(src):
		return _reveal_mats[src]
	var m := ShaderMaterial.new()
	m.shader = ViewMaterials.shader("landmark_reveal")
	if src is BaseMaterial3D:
		var s := src as BaseMaterial3D
		m.set_shader_parameter("albedo", s.albedo_color)
		if s.albedo_texture != null:
			m.set_shader_parameter("albedo_tex", s.albedo_texture)
			m.set_shader_parameter("use_albedo_tex", true)
		if s.normal_enabled and s.normal_texture != null:
			m.set_shader_parameter("normal_tex", s.normal_texture)
			m.set_shader_parameter("use_normal_tex", true)
		m.set_shader_parameter("roughness", s.roughness)
		m.set_shader_parameter("metallic", s.metallic)
		if s.roughness_texture != null:
			m.set_shader_parameter("orm_tex", s.roughness_texture)
			m.set_shader_parameter("use_orm_tex", true)
	_reveal_mats[src] = m
	return m


# --- loading -----------------------------------------------------------------

## {parts: Array of [Mesh, Transform3D], aabb: AABB} of every mesh in the
## scene file (imported resource or a raw .glb), {} when missing.
static func _load_merged(path: String) -> Dictionary:
	var root: Node = null
	if ResourceLoader.exists(path):
		var ps := load(path) as PackedScene
		if ps != null:
			root = ps.instantiate()
	elif FileAccess.file_exists(path):
		var doc := GLTFDocument.new()
		var state := GLTFState.new()
		if doc.append_from_file(ProjectSettings.globalize_path(path), state) == OK:
			root = doc.generate_scene(state)
	if root == null:
		return {}
	var parts: Array = []
	_collect(root, Transform3D.IDENTITY, parts)
	root.free()
	if parts.is_empty():
		return {}
	var aabb := AABB()
	var first := true
	for p in parts:
		var box: AABB = (p[1] as Transform3D) * (p[0] as Mesh).get_aabb()
		aabb = box if first else aabb.merge(box)
		first = false
	return {"parts": parts, "aabb": aabb}


static func _collect(n: Node, parent: Transform3D, out: Array) -> void:
	var xf := parent
	if n is Node3D:
		xf = parent * (n as Node3D).transform
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null and (n as MeshInstance3D).visible:
		out.append([(n as MeshInstance3D).mesh, xf])
	for c in n.get_children():
		_collect(c, xf, out)


## Uniform scale, quarter turn and offset that put the model's AABB on the
## footprint: base at y = 0, centred, front +Z.
static func _fit(aabb: AABB, w: float, d: float) -> Transform3D:
	var rot := Basis.IDENTITY
	var sx := aabb.size.x
	var sz := aabb.size.z
	if (sx > sz * 1.2 and d > w * 1.2) or (sz > sx * 1.2 and w > d * 1.2):
		rot = Basis(Vector3.UP, PI * 0.5)
		var t := sx
		sx = sz
		sz = t
	var s := minf(w * FILL / maxf(sx, 0.001), d * FILL / maxf(sz, 0.001))
	var c := aabb.get_center()
	var base := Vector3(c.x, aabb.position.y, c.z)
	return Transform3D(Basis.IDENTITY, Vector3(w * 0.5, 0.0, d * 0.5)) * Transform3D(rot.scaled(Vector3(s, s, s)), Vector3.ZERO) \
		* Transform3D(Basis.IDENTITY, -base)


## One mesh from all parts (surfaces keep their materials), with LODs.
static func _bake(parts: Array, fit: Transform3D, lods: bool) -> ArrayMesh:
	var im := ImporterMesh.new()
	for p in parts:
		var mesh: Mesh = p[0]
		var xf: Transform3D = fit * (p[1] as Transform3D)
		var nb := xf.basis.inverse().transposed()
		for si in mesh.get_surface_count():
			if mesh.surface_get_primitive_type(si) != Mesh.PRIMITIVE_TRIANGLES:
				continue
			var arr := mesh.surface_get_arrays(si)
			var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			if verts.is_empty():
				continue
			arr[Mesh.ARRAY_VERTEX] = xf * verts
			var nrm: Variant = arr[Mesh.ARRAY_NORMAL]
			if nrm is PackedVector3Array:
				var nn: PackedVector3Array = nrm
				for i in nn.size():
					nn[i] = (nb * nn[i]).normalized()
				arr[Mesh.ARRAY_NORMAL] = nn
			var tan: Variant = arr[Mesh.ARRAY_TANGENT]
			if tan is PackedFloat32Array:
				var tt: PackedFloat32Array = tan
				for i in range(0, tt.size(), 4):
					var t := (xf.basis * Vector3(tt[i], tt[i + 1], tt[i + 2])).normalized()
					tt[i] = t.x
					tt[i + 1] = t.y
					tt[i + 2] = t.z
				arr[Mesh.ARRAY_TANGENT] = tt
			# Skinning data does not survive the bake.
			arr[Mesh.ARRAY_BONES] = null
			arr[Mesh.ARRAY_WEIGHTS] = null
			im.add_surface(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, mesh.surface_get_material(si))
	if im.get_surface_count() == 0:
		return null
	if lods:
		im.generate_lods(25.0, 60.0, [])
	return im.get_mesh()
