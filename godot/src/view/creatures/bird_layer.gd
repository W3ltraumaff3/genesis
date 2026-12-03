class_name BirdLayer
extends Node3D
## Renders the ambient birds: per species two MultiMeshes (near and far mesh,
## the shader shows each bird in exactly one), one shared ShaderMaterial and a
## small path-history texture written by BirdFlocks. Per frame the CPU only
## steps the flocks (10 Hz), uploads the history when it changed and sets three
## uniforms; per-bird data is written only when a flock picks landing spots.

const SHADER := preload("res://src/view/creatures/bird.gdshader")
## Camera distance (to the focus) below which near birds cast shadows, by preset.
const SHADOW_DIST := {"low": 0.0, "medium": 35.0, "high": 70.0, "ultra": 90.0}

var flocks := BirdFlocks.new()
var env: BirdEnv
var world: World                  ## optional: refreshes the obstacle grid on changes
var preset := "high"
var _mats: Array[ShaderMaterial] = []
var _hist_tex: ImageTexture
var _palette: ImageTexture
var _mm: Dictionary = {}          ## species -> Array[MultiMesh] (lod0, lod1)
var _mi: Dictionary = {}          ## species -> Array[MultiMeshInstance3D]
var _shadow_on := false
var _last_us := 0
var _check := 0.0
var _struct_rev := -1
var _nature_rev := -1
var _tree_wait := 0.0

static var _meshes: Dictionary = {}


## Mesh `<species>_lod<n>` from the bird kit (cached; null when missing).
static func mesh(species: String, lod: int) -> Mesh:
	var key := "%s_lod%d" % [species, lod]
	if _meshes.is_empty():
		var ps := load(BirdSpecies.MODEL) as PackedScene
		if ps != null:
			var root := ps.instantiate()
			for sp in BirdSpecies.NAMES:
				for l in 2:
					var k := "%s_lod%d" % [sp, l]
					var n := root.find_child(k, true, false)
					if n is MeshInstance3D:
						_meshes[k] = (n as MeshInstance3D).mesh
			root.free()
	return _meshes.get(key, null)


func setup(e: BirdEnv, preset_name: String, seed_i: int, hour := 12.0, scale := 1.0) -> void:
	env = e
	preset = preset_name
	flocks.setup(env, preset, seed_i, hour, scale)
	if world != null:
		_struct_rev = world.structures_revision
		_nature_rev = world.nature_revision
	_hist_tex = ImageTexture.create_from_image(flocks.image)
	_palette = ImageTexture.create_from_image(BirdSpecies.palette_image())
	_build_instances()
	_set_uniforms()


func _build_instances() -> void:
	for c in get_children():
		c.queue_free()
	_mm.clear()
	_mi.clear()
	_mats.clear()
	var ext := env.extent
	var aabb := AABB(Vector3(-200.0, -200.0, -200.0), Vector3(ext + 400.0, 800.0, ext + 400.0))
	for si in BirdSpecies.NAMES.size():
		var sp: String = BirdSpecies.NAMES[si]
		var n := flocks.bird_count(sp)
		if n == 0:
			continue
		var sd := BirdSpecies.data(sp)
		var mat := _species_material(si, sd)
		var mms: Array[MultiMesh] = []
		var mis: Array[MultiMeshInstance3D] = []
		for lod in 2:
			var m := mesh(sp, lod)
			if m == null:
				continue
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_custom_data = true
			# Compatibility (OpenGL) needs instance colours next to custom data
			# (see ValleyNature.compat_renderer).
			mm.use_colors = ValleyNature.compat_renderer
			mm.mesh = m
			mm.instance_count = n
			if ValleyNature.compat_renderer:
				for k in n:
					mm.set_instance_color(k, Color.WHITE)
			mm.custom_aabb = aabb
			var mi := MultiMeshInstance3D.new()
			mi.name = "%s_lod%d" % [sp, lod]
			mi.multimesh = mm
			mi.material_override = mat
			mi.top_level = true
			mi.custom_aabb = aabb
			mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.ignore_occlusion_culling = true
			add_child(mi)
			mms.append(mm)
			mis.append(mi)
		_mm[sp] = mms
		_mi[sp] = mis
		_mats.append(mat)
	for fi in flocks.flocks.size():
		_write_flock(fi)
	flocks.spots_dirty.clear()


## Writes the per-bird instance data of one flock into both LOD MultiMeshes.
func _write_flock(fi: int) -> void:
	var f := flocks.flocks[fi]
	var sp: String = f["species"]
	if not _mm.has(sp):
		return
	var sd: Dictionary = f["sd"]
	var kind: int = f["spot_kind"]
	var walk: float = 0.0 if kind == BirdFlocks.Spot.PERCH else float(sd["walk"])
	var birds: Array[Dictionary] = f["birds"]
	for i in birds.size():
		var b := birds[i]
		var slot: Vector3 = b["slot"]
		var grad: Vector2 = b["grad"]
		var xf := Transform3D(Basis(Vector3(slot.x, slot.y, float(b["alt"])), Vector3(float(b["yaw"]), grad.x, grad.y),
			Vector3(walk, float(kind), 0.0)), b["spot"])
		var cd := Color(float(f["row"]), float(b["seed"]), float(b["size"]), float(b["delay"]))
		var idx := int(f["first"]) + i
		for mm in _mm[sp] as Array[MultiMesh]:
			mm.set_instance_transform(idx, xf)
			mm.set_instance_custom_data(idx, cd)


## One material per species (both LOD meshes share it; the far mesh's zones
## are offset by 32 so the shader knows which one it draws).
func _species_material(si: int, sd: Dictionary) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SHADER
	m.set_shader_parameter("hist", _hist_tex)
	m.set_shader_parameter("palette", _palette)
	m.set_shader_parameter("hinge", Vector4(sd["shoulder"], sd["wrist"], sd["span"], sd["stand"]))
	m.set_shader_parameter("flap", Vector4(sd["flap_hz"], deg_to_rad(sd["flap_amp"]), deg_to_rad(sd["flap_mean"]), sd["hand_lag"]))
	m.set_shader_parameter("glide", Vector4(deg_to_rad(sd["glide_dihedral"]), deg_to_rad(sd["glide_sweep"]), deg_to_rad(sd["upstroke_fold"]), sd["tail_spread"]))
	m.set_shader_parameter("motion", Vector4(sd["burst_period"], sd["burst_on"], sd["wander"], float(sd["pattern"])))
	m.set_shader_parameter("look", Vector4(float(si * 2), sd["rough"], sd["sheen"], sd["mottle"]))
	m.set_shader_parameter("look2", Vector4(float(sd.get("alt_mottle", 0.0)), 0.8 if si == BirdSpecies.NAMES.find("buzzard") else 0.25, sd["wander_hz"], 0.0))
	m.set_shader_parameter("lodv", Vector4(0.0, sd["lod_dist"], sd["size"], 0.0))
	return m


func _set_uniforms() -> void:
	var col := flocks.head % BirdFlocks.HIST
	var age := flocks.head_age()
	var clk := fmod(flocks.clock, 4096.0)
	for m in _mats:
		m.set_shader_parameter("head_col", col)
		m.set_shader_parameter("head_age", age)
		m.set_shader_parameter("clock", clk)


## Steps the flocks and feeds the shader. cam_dist: camera distance to its focus.
func update(delta: float, hour: float, rain: float, cam_dist: float) -> void:
	var t0 := Time.get_ticks_usec()
	flocks.hour = hour
	flocks.rain = rain
	if flocks.advance(delta) > 0:
		_hist_tex.update(flocks.image)
	if not flocks.spots_dirty.is_empty():
		for row in flocks.spots_dirty:
			_write_flock(row)
		flocks.spots_dirty.clear()
	_set_uniforms()
	# Songbirds are too small to see from far away: skip drawing them.
	for sp in _mi:
		var vd: float = BirdSpecies.data(sp)["view_dist"]
		for mi in _mi[sp] as Array[MultiMeshInstance3D]:
			mi.visible = vd <= 0.0 or cam_dist < vd
	var want_shadow := cam_dist < float(SHADOW_DIST.get(preset, 0.0))
	if want_shadow != _shadow_on:
		_shadow_on = want_shadow
		for sp in _mi:
			var mis: Array[MultiMeshInstance3D] = _mi[sp]
			if not mis.is_empty():
				mis[0].cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if want_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_watch_world(delta)
	_last_us = Time.get_ticks_usec() - t0


## Keeps the obstacle grid current: buildings at once (cheap), trees in slices.
func _watch_world(delta: float) -> void:
	if env.refreshing():
		env.step_trees(300)
	if world == null:
		return
	_check -= delta
	if _check > 0.0:
		return
	_check = 2.0
	if world.structures_revision != _struct_rev:
		_struct_rev = world.structures_revision
		env.rebuild_buildings()
	# Trees change often (woodcutters): refresh at most every 30 s, in slices.
	_tree_wait -= 2.0
	if world.nature_revision != _nature_rev and not env.refreshing() and _tree_wait <= 0.0:
		_nature_rev = world.nature_revision
		_tree_wait = 30.0
		env.refresh_trees()


## CPU time of the last update (ms).
func last_update_ms() -> float:
	return float(_last_us) / 1000.0


func shadows_on() -> bool:
	return _shadow_on


## Bird `index` of a species (counting over its flocks): {pos, dir, land, hidden}.
func bird_focus(species: String, index: int) -> Dictionary:
	var k := index
	for fi in flocks.flocks.size():
		var f := flocks.flocks[fi]
		if f["species"] != species:
			continue
		if k < int(f["n"]):
			return flocks.bird_pose(fi, k)
		k -= int(f["n"])
	return {}
