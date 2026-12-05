class_name LandmarkModels
extends RefCounted
## Pixal3D landmark models (plan §5, graphics.md §8):
## `res://assets/models/landmarks/<id>/<id>.glb` and an optional
## `<id>_lod.glb`. Every mesh of the scene is merged into one mesh in the
## kit's local frame: base at y = 0, centred on the footprint (x 0..w,
## z 0..d metres), front +Z (turned a quarter when the model's long side
## does not match the footprint's), scaled uniformly to fill the footprint,
## then raised to the landmark's height (ViewCatalog.LANDMARK_SHAPE: a mild
## stretch, a stacked band or a podium; see _plan and _stack).
## The merged mesh gets automatic LODs. A missing model returns {} and the
## view draws the KitLandmarks stand-in.
##
## While a landmark is built the model rises bottom-up: `reveal_mesh()` has
## the same geometry with `landmark_reveal` materials that discard
## everything above the per-instance `reveal_y` (metres above the base).

static var root_dir := "res://assets/models/landmarks"
## False draws the models as fitted, without the target heights (review of
## new models: tools/screenshot_kit.gd raw=1).
static var use_heights := true
static var _cache: Dictionary = {}
static var _jobs: Dictionary = {}        ## key -> warm() job, its task still to be collected
static var _reveal: Dictionary = {}       ## key -> ArrayMesh with reveal materials
static var _reveal_mats: Dictionary = {}  ## source material -> ShaderMaterial
static var _crystal_mats: Dictionary = {} ## source material -> crystal ShaderMaterial
static var _levels: Dictionary = {}       ## model id -> {basis, aabb, deg}: tilt correction (_level)

## Share of the footprint the model may fill (a margin for the plinth edge).
const FILL := 0.96
## Generated models often stand a few degrees off plumb (the cathedral
## leaned back 5°, its nave hanging in the air). A base tilt between these
## is levelled; a base too ragged for a clean plane (rms above
## LEVEL_RMS of the height) is left as it is.
const LEVEL_MIN_DEG := 1.0
const LEVEL_MAX_DEG := 12.0
const LEVEL_RMS := 0.02
## Largest plain vertical stretch of a model; beyond it the shape's band is
## stacked (ViewCatalog.LANDMARK_SHAPE).
const MAX_STRETCH := 1.6
## Vertical stretch aimed for while the band is stacked.
const BAND_STRETCH := 1.3


static func path_for(id: String, lod := false) -> String:
	return "%s/%s/%s%s.glb" % [root_dir, id, id, "_lod" if lod else ""]


static func has_model(id: String) -> bool:
	var p := path_for(id)
	return ResourceLoader.exists(p) or FileAccess.file_exists(p)


static func clear_cache() -> void:
	for job: Dictionary in _jobs.values():
		WorkerThreadPool.wait_for_task_completion(int(job["task"]))
	_jobs.clear()
	_cache.clear()
	_reveal.clear()
	_levels.clear()


static func _key(id: String, size: Vector2i) -> String:
	return "%s|%d|%d" % [id, size.x, size.y]


## Starts building the model of `id` for a footprint of `size` tiles:
## stacking a tall model and its LODs takes a second or two, so that part
## runs on a worker thread while the site shows its stakes, and get_model()
## finds it ready when the model starts to rise. (Loading and the final
## ArrayMesh stay on the main thread: they talk to the RenderingServer.)
static func warm(id: String, size: Vector2i) -> void:
	var key := _key(id, size)
	if _cache.has(key) or _jobs.has(key) or not has_model(id):
		return
	var job := _prepare(id, size)
	_jobs[key] = job
	job["task"] = WorkerThreadPool.add_task(_shape_job.bind(job), false, "landmark %s" % id)


## {mesh: ArrayMesh, lod: ArrayMesh or null, height: float} for a footprint
## of `size` tiles, or {} when the model is missing or empty. The model fills
## the footprint and reaches ViewCatalog.landmark_height(id) (see _plan).
## Waits for a warm() still at work.
static func get_model(id: String, size: Vector2i) -> Dictionary:
	var key := _key(id, size)
	if _cache.has(key):
		return _cache[key]
	var job: Dictionary
	if _jobs.has(key):
		job = _jobs[key]
		_jobs.erase(key)
		WorkerThreadPool.wait_for_task_completion(int(job["task"]))
	else:
		job = _prepare(id, size)
		_shape_job(job)
	var out := {}
	var main: ImporterMesh = job.get("main_im")
	if main != null:
		var mesh := main.get_mesh()
		var low: ImporterMesh = job.get("lod_im")
		var lod: ArrayMesh = low.get_mesh() if low != null else null
		out = {"mesh": mesh, "lod": lod, "height": mesh.get_aabb().end.y}
		if job.has("summit"):
			# Hybrid: the procedural needle carries it to its full height.
			# (The cut mesh keeps its unused vertices, so not its AABB.)
			out["base_height"] = (job["summit"] as Vector3).y
			out["height"] = maxf(float(job.get("hybrid_height", 0.0)), float(out["height"]))
			out["summit"] = job["summit"]
			out["summit_r"] = job["summit_r"]
		if bool(job.get("crystal", false)):
			for m: ArrayMesh in [mesh, lod]:
				if m == null:
					continue
				for si in m.get_surface_count():
					m.surface_set_material(si, crystal_material(m.surface_get_material(si)))
	_cache[key] = out
	return out


## Main-thread half of a model: the loaded, fitted surfaces and their plans.
static func _prepare(id: String, size: Vector2i) -> Dictionary:
	var job := {}
	var w := float(size.x) * World.TILE_SIZE
	var d := float(size.y) * World.TILE_SIZE
	var full := ViewCatalog.landmark_shape(id)
	var shape := full if use_heights else {}
	var hybrid := str(full.get("model", "glb")) == "hybrid"
	if bool(shape.get("natural", false)) or hybrid:
		shape = {}
	job["crystal"] = bool(full.get("crystal", false))
	# The model fills the footprint inside its garden ring.
	var area := ViewCatalog.landmark_area(id, w, d)
	var at := Transform3D(Basis.IDENTITY, Vector3(area.position.x, 0.0, area.position.y))
	var level := Basis.IDENTITY
	for which in ["main", "lod"]:
		var src := _load_merged(path_for(id, which == "lod"))
		if src.is_empty():
			continue
		# Plumb first (the main model decides; its LOD follows), then fit.
		var box: AABB = src["aabb"]
		if which == "main":
			var lv := _level(id, src)
			level = lv["basis"]
			box = lv["aabb"]
		elif level != Basis.IDENTITY:
			box = _levelled_aabb(src["parts"], level)
		var xf := at * _fit(box, area.size.x, area.size.y) * Transform3D(level, Vector3.ZERO)
		job[which] = _surfaces_of(src["parts"], xf)
		var plan := _plan(at * _fit(box, area.size.x, area.size.y) * box, shape)   # (the fitted box)
		if hybrid:
			# The GLB is the base: cut where its needle gets thin (KitMarvels
			# continues it to the landmark's height).
			plan["cut_frac"] = float(full.get("cut", 0.25))
			job["hybrid_height"] = float(full.get("height", 0.0))
		job[which + "_plan"] = plan
	return job


## Worker half: the stacked ImporterMeshes ("main_im", "lod_im").
static func _shape_job(job: Dictionary) -> void:
	if job.has("main"):
		var plan: Dictionary = job["main_plan"]
		if plan.has("cut_frac"):
			var cut := _needle_cut(job["main"], float(plan["cut_frac"]))
			if not cut.is_empty():
				plan["cut_y"] = cut["y"]
				var centre: Vector2 = cut["centre"]
				job["summit"] = Vector3(centre.x, float(cut["y"]), centre.y)
				job["summit_r"] = cut["r"]
		job["main_im"] = _shape(job["main"], plan, true)
	if job.has("lod"):
		if job.has("summit"):
			(job["lod_plan"] as Dictionary)["cut_y"] = (job["summit"] as Vector3).y
		job["lod_im"] = _shape(job["lod"], job["lod_plan"], false)


## Where a model's needle gets thin: the lowest height above which every
## cross-section is at most `frac` of the model's width. {y, centre (x/z of
## that cross-section), r (its half-size)}, {} when nothing qualifies.
static func _needle_cut(surfaces: Array, frac: float) -> Dictionary:
	var box := AABB()
	var first := true
	for sf in surfaces:
		for p in ((sf[0] as Array)[Mesh.ARRAY_VERTEX] as PackedVector3Array):
			if first:
				box = AABB(p, Vector3.ZERO)
				first = false
			else:
				box = box.expand(p)
	var bins := 96
	var dy := box.size.y / float(bins)
	if dy <= 0.0:
		return {}
	var mn: Array[Vector2] = []
	var mx: Array[Vector2] = []
	for i in bins + 1:
		mn.append(Vector2(INF, INF))
		mx.append(Vector2(-INF, -INF))
	for sf in surfaces:
		var arr: Array = sf[0]
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var idx := PackedInt32Array()
		if arr[Mesh.ARRAY_INDEX] is PackedInt32Array:
			idx = arr[Mesh.ARRAY_INDEX]
		var count := idx.size() if not idx.is_empty() else v.size() - v.size() % 3
		for t in range(0, count, 3):
			for k in 3:
				var ia := idx[t + k] if not idx.is_empty() else t + k
				var ib := idx[t + (k + 1) % 3] if not idx.is_empty() else t + (k + 1) % 3
				var a := v[ia]
				var b := v[ib]
				if a.y > b.y:
					var tmp := a
					a = b
					b = tmp
				var k0 := maxi(ceili((a.y - box.position.y) / dy), 0)
				var k1 := mini(floori((b.y - box.position.y) / dy), bins)
				for kk in range(k0, k1 + 1):
					var y := box.position.y + float(kk) * dy
					var q := a.lerp(b, (y - a.y) / maxf(b.y - a.y, 1e-6))
					mn[kk] = mn[kk].min(Vector2(q.x, q.z))
					mx[kk] = mx[kk].max(Vector2(q.x, q.z))
	var limit := maxf(box.size.x, box.size.z) * frac
	var cut := -1
	for kk in range(bins, -1, -1):
		if mx[kk].x < mn[kk].x:
			continue
		var size := mx[kk] - mn[kk]
		if maxf(size.x, size.y) > limit:
			break
		cut = kk
	if cut < 0 or cut >= bins - 1:
		return {}
	var sz := mx[cut] - mn[cut]
	return {"y": box.position.y + float(cut) * dy, "centre": (mn[cut] + mx[cut]) * 0.5, "r": maxf(sz.x, sz.y) * 0.5}


## The model's geometry with reveal materials (shared per source material).
static func reveal_mesh(id: String, size: Vector2i) -> ArrayMesh:
	var key := _key(id, size)
	if _reveal.has(key):
		return _reveal[key]
	var m := get_model(id, size)
	if m.is_empty():
		return null
	var src: ArrayMesh = m["mesh"]
	var out := ArrayMesh.new()
	for si in src.get_surface_count():
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, src.surface_get_arrays(si))
		var mat := src.surface_get_material(si)
		# Crystal materials rise bottom-up themselves.
		out.surface_set_material(si, mat if _crystal_mats.values().has(mat) else reveal_material(mat))
	_reveal[key] = out
	return out


## A `landmark_crystal` material with the look of `src` (albedo, normal,
## roughness maps): the model's own texture with a crystal finish where it
## is glassy (an aqua/rose fresnel rim, sun sparkles, a soft inner glow and
## brighter glass at night); it also rises bottom-up like the reveal shader.
static func crystal_material(src: Material) -> ShaderMaterial:
	if _crystal_mats.has(src):
		return _crystal_mats[src]
	var m := ShaderMaterial.new()
	m.shader = ViewMaterials.shader("landmark_crystal")
	_copy_look(src, m)
	ViewMaterials.register_night(m)
	_crystal_mats[src] = m
	return m


static func _copy_look(src: Material, m: ShaderMaterial) -> void:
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


## The tilt correction of model `id` (cached): {basis: the rotation that
## stands its base level, aabb: the model's box after it, deg: the tilt}.
## The base is the lowest vertex per cell of a 16 x 16 grid, on the ring of
## occupied cells (the outer walls, not an open interior).
static func _level(id: String, src: Dictionary) -> Dictionary:
	if _levels.has(id):
		return _levels[id]
	var aabb: AABB = src["aabb"]
	var out := {"basis": Basis.IDENTITY, "aabb": aabb, "deg": 0.0}
	var n := 16
	var low := PackedFloat32Array()
	low.resize(n * n)
	low.fill(INF)
	for p in src["parts"]:
		var m: Mesh = p[0]
		var xf: Transform3D = p[1]
		for si in m.get_surface_count():
			if m.surface_get_primitive_type(si) != Mesh.PRIMITIVE_TRIANGLES:
				continue
			for q0 in (m.surface_get_arrays(si)[Mesh.ARRAY_VERTEX] as PackedVector3Array):
				var q := xf * q0
				var ix := clampi(int((q.x - aabb.position.x) / maxf(aabb.size.x, 1e-6) * n), 0, n - 1)
				var iz := clampi(int((q.z - aabb.position.z) / maxf(aabb.size.z, 1e-6) * n), 0, n - 1)
				low[iz * n + ix] = minf(low[iz * n + ix], q.y)
	var ring: Array = []
	for iz in n:
		for ix in n:
			if low[iz * n + ix] == INF:
				continue
			var edge := ix == 0 or iz == 0 or ix == n - 1 or iz == n - 1
			for dd: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var jx := ix + dd.x
				var jz := iz + dd.y
				if not edge and low[jz * n + jx] == INF:
					edge = true
			if edge:
				ring.append(Vector3(aabb.position.x + (ix + 0.5) / n * aabb.size.x, low[iz * n + ix],
					aabb.position.z + (iz + 0.5) / n * aabb.size.z))
	var pl := _fit_plane(ring)
	if not pl.is_empty() and float(pl["rms"]) <= LEVEL_RMS * aabb.size.y:
		var normal := Vector3(-float(pl["b"]), 1.0, -float(pl["c"])).normalized()
		var deg := rad_to_deg(normal.angle_to(Vector3.UP))
		if deg >= LEVEL_MIN_DEG and deg <= LEVEL_MAX_DEG:
			var basis := Basis(normal.cross(Vector3.UP).normalized(), normal.angle_to(Vector3.UP))
			out = {"basis": basis, "aabb": _levelled_aabb(src["parts"], basis), "deg": deg}
	_levels[id] = out
	return out


## The exact box of `parts` turned by `basis` (vertex by vertex).
static func _levelled_aabb(parts: Array, basis: Basis) -> AABB:
	var box := AABB()
	var first := true
	for p in parts:
		var m: Mesh = p[0]
		var xf := Transform3D(basis, Vector3.ZERO) * (p[1] as Transform3D)
		for si in m.get_surface_count():
			if m.surface_get_primitive_type(si) != Mesh.PRIMITIVE_TRIANGLES:
				continue
			for q0 in (m.surface_get_arrays(si)[Mesh.ARRAY_VERTEX] as PackedVector3Array):
				var q := xf * q0
				if first:
					box = AABB(q, Vector3.ZERO)
					first = false
				else:
					box = box.expand(q)
	return box


## Least-squares plane y = a + b x + c z through `pts`, refitted twice
## without the points far above it (a model's base ring has gaps and
## overhangs): {a, b, c, rms, n}, {} with fewer than 6 points.
static func _fit_plane(pts: Array) -> Dictionary:
	var use: Array = pts.duplicate()
	var out := {}
	for _pass in 3:
		if use.size() < 6:
			return out
		var sn := 0.0; var sx := 0.0; var sz := 0.0; var sxx := 0.0; var sxz := 0.0; var szz := 0.0
		var sy := 0.0; var sxy := 0.0; var szy := 0.0
		for q: Vector3 in use:
			sn += 1.0; sx += q.x; sz += q.z; sxx += q.x * q.x; sxz += q.x * q.z; szz += q.z * q.z
			sy += q.y; sxy += q.x * q.y; szy += q.z * q.y
		# Normal equations (symmetric, so rows or columns alike).
		var m := Basis(Vector3(sn, sx, sz), Vector3(sx, sxx, sxz), Vector3(sz, sxz, szz))
		if absf(m.determinant()) < 1e-9:
			return out
		var r := m.inverse() * Vector3(sy, sxy, szy)
		var err := 0.0
		for q: Vector3 in use:
			err += pow(q.y - (r.x + r.y * q.x + r.z * q.z), 2.0)
		var rms := sqrt(err / float(use.size()))
		out = {"a": r.x, "b": r.y, "c": r.z, "rms": rms, "n": use.size()}
		var keep: Array = []
		for q: Vector3 in use:
			if q.y - (r.x + r.y * q.x + r.z * q.z) <= maxf(2.0 * rms, 0.02):
				keep.append(q)
		if keep.size() == use.size():
			break
		use = keep
	return out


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


## How the fitted model (box `fitted`) reaches the shape's height:
## (the shape's height less its podium, which lifts the model: "lift"):
## {k: vertical stretch} when that stays within MAX_STRETCH (or the shape
## has no band), else {b: vertical stretch, n: extra copies of the band,
## y0/y1: the band in fitted metres, taper, cx/cz: footprint centre,
## hx/hz: half the fitted size, which no copy may outgrow}.
## {} keeps the model as fitted.
static func _plan(fitted: AABB, shape: Dictionary) -> Dictionary:
	var h0 := fitted.size.y
	var lift := float(shape.get("podium", 0.0))
	var target := float(shape.get("height", 0.0)) - lift
	if target <= 0.0 or h0 <= 0.001:
		return {}
	var k := target / h0
	var band: Array = shape.get("band", [])
	if k <= float(shape.get("max_stretch", MAX_STRETCH)) or band.size() < 2:
		return {"k": k, "lift": lift}
	var share := float(band[1]) - float(band[0])
	var n := maxi(1, ceili((k / float(shape.get("stretch", BAND_STRETCH)) - 1.0) / share))
	var c := fitted.get_center()
	return {"b": k / (1.0 + float(n) * share), "n": n, "y0": h0 * float(band[0]), "y1": h0 * float(band[1]),
		"taper": bool(shape.get("taper", false)), "cx": c.x, "cz": c.z, "hx": fitted.size.x * 0.5, "hz": fitted.size.z * 0.5,
		"lift": lift}


## One mesh from all parts (surfaces keep their materials), with LODs,
## raised to its height by `plan` (_plan).
static func _bake(parts: Array, fit: Transform3D, lods: bool, plan := {}) -> ArrayMesh:
	var im := _shape(_surfaces_of(parts, fit), plan, lods)
	return im.get_mesh() if im != null else null


## The triangle surfaces of `parts` moved by `fit`: [[arrays, material], ..]
## (reads the meshes back from the RenderingServer: main thread).
static func _surfaces_of(parts: Array, fit: Transform3D) -> Array:
	var surfaces: Array = []   # [arrays, material]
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
			surfaces.append([arr, mesh.surface_get_material(si)])
	return surfaces


## The surfaces raised by `plan` as one ImporterMesh with LODs (plain data:
## safe on a worker thread), null when there are none.
static func _shape(surfaces: Array, plan: Dictionary, lods: bool) -> ImporterMesh:
	if surfaces.is_empty():
		return null
	var pl := plan
	if pl.has("n"):
		pl = plan.duplicate()
		var wb := _width_at(surfaces, float(pl["y0"]), pl)
		var wt := _width_at(surfaces, float(pl["y1"]), pl)
		# Stacks only narrow (a band wider at its top keeps its copies as they are).
		pl["wr"] = clampf(wt / wb, 0.2, 1.0) if bool(pl["taper"]) and wb > 0.01 else 1.0
	var im := ImporterMesh.new()
	for sf in surfaces:
		var arr: Array = sf[0]
		if pl.has("cut_y"):
			# Hybrid: keep the model below the cut.
			var g := _Geo.new(arr)
			g.idx = g.split(g.idx, float(pl["cut_y"]))[0]
			arr = g.arrays()
		if pl.has("n"):
			arr = _stack(arr, pl)
		elif pl.has("k"):
			_stretch(arr, float(pl["k"]))
		if float(pl.get("lift", 0.0)) > 0.0:
			# Onto the procedural podium (KitLandmarks.podium).
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			for i in v.size():
				v[i].y += float(pl["lift"])
			arr[Mesh.ARRAY_VERTEX] = v
		im.add_surface(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, sf[1])
	if lods:
		im.generate_lods(25.0, 60.0, [])
	return im


## Plain vertical stretch by `k` (normals and tangents follow).
static func _stretch(arr: Array, k: float) -> void:
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	for i in v.size():
		v[i].y *= k
	arr[Mesh.ARRAY_VERTEX] = v
	var nrm: Variant = arr[Mesh.ARRAY_NORMAL]
	if nrm is PackedVector3Array:
		var nn: PackedVector3Array = nrm
		for i in nn.size():
			nn[i] = Vector3(nn[i].x, nn[i].y / k, nn[i].z).normalized()
		arr[Mesh.ARRAY_NORMAL] = nn
	var tan: Variant = arr[Mesh.ARRAY_TANGENT]
	if tan is PackedFloat32Array:
		var tt: PackedFloat32Array = tan
		for i in range(0, tt.size(), 4):
			var t := Vector3(tt[i], tt[i + 1] * k, tt[i + 2]).normalized()
			tt[i] = t.x
			tt[i + 1] = t.y
			tt[i + 2] = t.z
		arr[Mesh.ARRAY_TANGENT] = tt


## Horizontal extent (x + z half-widths about the footprint centre) of the
## model's cross-section at height `y` (where its edges cross that height).
static func _width_at(surfaces: Array, y: float, plan: Dictionary) -> float:
	var cx := float(plan["cx"])
	var cz := float(plan["cz"])
	var ex := 0.0
	var ez := 0.0
	for sf in surfaces:
		var arr: Array = sf[0]
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var idx: Variant = arr[Mesh.ARRAY_INDEX]
		var tris: PackedInt32Array = idx if idx is PackedInt32Array else PackedInt32Array()
		var count := tris.size() if not tris.is_empty() else v.size() - v.size() % 3
		for t in range(0, count, 3):
			for k in 3:
				var a := v[tris[t + k] if not tris.is_empty() else t + k]
				var b := v[tris[t + (k + 1) % 3] if not tris.is_empty() else t + (k + 1) % 3]
				if (a.y - y) * (b.y - y) > 0.0 or is_equal_approx(a.y, b.y):
					continue
				var p := a.lerp(b, (y - a.y) / (b.y - a.y))
				ex = maxf(ex, absf(p.x - cx))
				ez = maxf(ez, absf(p.z - cz))
	return ex + ez


## The surface with its band [y0, y1] stacked n + 1 times: triangles are cut
## at y0 and y1, the part below stays, the band repeats (each copy narrowed
## along the taper), the part above sits on the last copy, and everything is
## stretched by b.
static func _stack(src: Array, plan: Dictionary) -> Array:
	var g := _Geo.new(src)
	var y0 := float(plan["y0"])
	var y1 := float(plan["y1"])
	var cut0 := g.split(g.idx, y0)
	var cut1 := g.split(cut0[1], y1)
	var n := int(plan["n"])
	var lh := y1 - y0
	var out := _Geo.empty_like(g)
	out.emit(g, cut0[0], 0.0, plan, -1)
	for i in n + 1:
		out.emit(g, cut1[0], float(i) * lh, plan, i)
	out.emit(g, cut1[1], float(n) * lh, plan, -1)
	return out.arrays()


## Growable vertex attributes of one surface (positions, normals, tangents,
## colours, UV, UV2 and indices) for cutting and stacking.
class _Geo:
	var v := PackedVector3Array()
	var nrm := PackedVector3Array()
	var tan := PackedFloat32Array()
	var col := PackedColorArray()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var idx := PackedInt32Array()
	var has_n := false
	var has_t := false
	var has_c := false
	var has_uv := false
	var has_uv2 := false

	func _init(arr: Array = []) -> void:
		if arr.is_empty():
			return
		v = arr[Mesh.ARRAY_VERTEX]
		var cnt := v.size()
		has_n = arr[Mesh.ARRAY_NORMAL] is PackedVector3Array and (arr[Mesh.ARRAY_NORMAL] as PackedVector3Array).size() == cnt
		has_t = arr[Mesh.ARRAY_TANGENT] is PackedFloat32Array and (arr[Mesh.ARRAY_TANGENT] as PackedFloat32Array).size() == cnt * 4
		has_c = arr[Mesh.ARRAY_COLOR] is PackedColorArray and (arr[Mesh.ARRAY_COLOR] as PackedColorArray).size() == cnt
		has_uv = arr[Mesh.ARRAY_TEX_UV] is PackedVector2Array and (arr[Mesh.ARRAY_TEX_UV] as PackedVector2Array).size() == cnt
		has_uv2 = arr[Mesh.ARRAY_TEX_UV2] is PackedVector2Array and (arr[Mesh.ARRAY_TEX_UV2] as PackedVector2Array).size() == cnt
		if has_n:
			nrm = arr[Mesh.ARRAY_NORMAL]
		if has_t:
			tan = arr[Mesh.ARRAY_TANGENT]
		if has_c:
			col = arr[Mesh.ARRAY_COLOR]
		if has_uv:
			uv = arr[Mesh.ARRAY_TEX_UV]
		if has_uv2:
			uv2 = arr[Mesh.ARRAY_TEX_UV2]
		if arr[Mesh.ARRAY_INDEX] is PackedInt32Array and not (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).is_empty():
			idx = arr[Mesh.ARRAY_INDEX]
		else:
			idx.resize(cnt - cnt % 3)
			for i in idx.size():
				idx[i] = i

	static func empty_like(o: _Geo) -> _Geo:
		var e := _Geo.new()
		e.has_n = o.has_n
		e.has_t = o.has_t
		e.has_c = o.has_c
		e.has_uv = o.has_uv
		e.has_uv2 = o.has_uv2
		return e

	## A new vertex between a and b at t (0 = a).
	func mid(a: int, b: int, t: float) -> int:
		v.append(v[a].lerp(v[b], t))
		if has_n:
			nrm.append(nrm[a].lerp(nrm[b], t).normalized())
		if has_t:
			for k in 4:
				tan.append(lerpf(tan[a * 4 + k], tan[b * 4 + k], t))
		if has_c:
			col.append(col[a].lerp(col[b], t))
		if has_uv:
			uv.append(uv[a].lerp(uv[b], t))
		if has_uv2:
			uv2.append(uv2[a].lerp(uv2[b], t))
		return v.size() - 1

	## [below, above]: the triangles `tris` cut at height `y` (winding kept).
	func split(tris: PackedInt32Array, y: float) -> Array[PackedInt32Array]:
		var lo := PackedInt32Array()
		var hi := PackedInt32Array()
		for t in range(0, tris.size(), 3):
			var a := tris[t]
			var b := tris[t + 1]
			var c := tris[t + 2]
			var sa := v[a].y - y
			var sb := v[b].y - y
			var sc := v[c].y - y
			if sa <= 0.0 and sb <= 0.0 and sc <= 0.0:
				lo.append(a)
				lo.append(b)
				lo.append(c)
				continue
			if sa >= 0.0 and sb >= 0.0 and sc >= 0.0:
				hi.append(a)
				hi.append(b)
				hi.append(c)
				continue
			var poly: Array[int] = [a, b, c]
			var dist: Array[float] = [sa, sb, sc]
			var pl: Array[int] = []
			var ph: Array[int] = []
			for k in 3:
				var p := poly[k]
				var sp := dist[k]
				var sq := dist[(k + 1) % 3]
				if sp <= 0.0:
					pl.append(p)
				if sp >= 0.0:
					ph.append(p)
				if (sp < 0.0 and sq > 0.0) or (sp > 0.0 and sq < 0.0):
					var m := mid(p, poly[(k + 1) % 3], sp / (sp - sq))
					pl.append(m)
					ph.append(m)
			for k in range(1, pl.size() - 1):
				lo.append(pl[0])
				lo.append(pl[k])
				lo.append(pl[k + 1])
			for k in range(1, ph.size() - 1):
				hi.append(ph[0])
				hi.append(ph[k])
				hi.append(ph[k + 1])
		return [lo, hi]

	## Appends the triangles `tris` of `g` lifted by `lift` and stretched by
	## plan.b. Band copy `copy` (of plan.n + 1; -1 for the parts above and
	## below) is narrowed so the stack follows one taper from the band's
	## bottom width to its top width (plan.wr = top / bottom).
	func emit(g: _Geo, tris: PackedInt32Array, lift: float, plan: Dictionary, copy: int) -> void:
		var remap := PackedInt32Array()
		remap.resize(g.v.size())
		remap.fill(-1)
		var used := PackedInt32Array()
		var base := v.size()
		for o in tris:
			if remap[o] < 0:
				remap[o] = base + used.size()
				used.append(o)
			idx.append(remap[o])
		var b := float(plan["b"])
		var y0 := float(plan["y0"])
		var lh := float(plan["y1"]) - y0
		var cx := float(plan["cx"])
		var cz := float(plan["cz"])
		var wr := float(plan.get("wr", 1.0))
		var total := float(int(plan["n"]) + 1)
		var tapered := copy >= 0 and wr < 0.999
		var hx := float(plan["hx"]) + 0.001
		var hz := float(plan["hz"]) + 0.001
		for o in used:
			var p := g.v[o]
			var s := 1.0
			if tapered:
				var u := clampf((p.y - y0) / lh, 0.0, 1.0)
				s = lerpf(1.0, wr, (float(copy) + u) / total) / lerpf(1.0, wr, u)
				s = minf(s, minf(hx / maxf(absf(p.x - cx), 0.001), hz / maxf(absf(p.z - cz), 0.001)))
			v.append(Vector3(cx + (p.x - cx) * s, (p.y + lift) * b, cz + (p.z - cz) * s))
			if has_n:
				nrm.append(Vector3(g.nrm[o].x / s, g.nrm[o].y / b, g.nrm[o].z / s).normalized())
			if has_t:
				var t := Vector3(g.tan[o * 4] * s, g.tan[o * 4 + 1] * b, g.tan[o * 4 + 2] * s).normalized()
				tan.append(t.x)
				tan.append(t.y)
				tan.append(t.z)
				tan.append(g.tan[o * 4 + 3])
			if has_c:
				col.append(g.col[o])
			if has_uv:
				uv.append(g.uv[o])
			if has_uv2:
				uv2.append(g.uv2[o])

	## Mesh arrays of the gathered geometry.
	func arrays() -> Array:
		var out := []
		out.resize(Mesh.ARRAY_MAX)
		out[Mesh.ARRAY_VERTEX] = v
		if has_n:
			out[Mesh.ARRAY_NORMAL] = nrm
		if has_t:
			out[Mesh.ARRAY_TANGENT] = tan
		if has_c:
			out[Mesh.ARRAY_COLOR] = col
		if has_uv:
			out[Mesh.ARRAY_TEX_UV] = uv
		if has_uv2:
			out[Mesh.ARRAY_TEX_UV2] = uv2
		out[Mesh.ARRAY_INDEX] = idx
		return out
