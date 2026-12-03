class_name ValleyAmbient
extends Node3D
## Ambient life: bird flocks of five species (BirdLayer, src/view/creatures/),
## a few pollen motes on sunny days and fireflies on clear nights, both only
## near the camera's focus when it is close.

const FIREFLY_SHADER := preload("res://src/view/creatures/firefly.gdshader")
## Per preset: fireflies, pollen motes.
const MOTES := {"low": [12, 24], "medium": [24, 45], "high": [32, 60], "ultra": [40, 70]}
const FIREFLY_REACH := 22.0      ## fireflies sit within this radius of the focus
const POLLEN_FADE := [30.0, 45.0]
const FIREFLY_FADE := [35.0, 55.0]

var world_extent := 384.0
var birds: BirdLayer
var env: BirdEnv
var _valley: Node
var _pollen: GPUParticles3D
var _fireflies: MultiMeshInstance3D
var _firefly_mat: ShaderMaterial
var _firefly_center := Vector3.INF
var _firefly_rng := RandomNumberGenerator.new()
var _time := 0.0
var _seed := 1
var _preset := "high"
var _hour := 12.0
var _last_night := 0.0


func setup(extent: float, center: Vector3, seed_i: int) -> void:
	world_extent = extent
	_seed = seed_i
	_firefly_rng.seed = seed_i + 5
	_valley = _find_valley()
	var w: World = _valley.get("world") if _valley != null else null
	var terrain: Object = _valley.get("terrain") if _valley != null else null
	if w != null and terrain != null:
		env = BirdEnv.from_world(w, terrain, seed_i)
		env.nature = _valley.get("nature")
	else:
		env = BirdEnv.flat(extent, center.y)
		env.town = center
	_preset = _settings_preset()
	_build_birds()
	_build_motes()
	var settings := get_node_or_null("/root/Settings")
	if settings != null and settings.has_signal("graphics_changed"):
		settings.connect("graphics_changed", _on_graphics_changed)


func _find_valley() -> Node:
	var n := get_parent()
	while n != null:
		if n.get("atmosphere") != null and n.get("terrain") != null:
			return n
		n = n.get_parent()
	return null


func _settings_preset() -> String:
	var s := get_node_or_null("/root/Settings")
	if s != null and s.has_method("graphics_params"):
		var p: Dictionary = s.call("graphics_params")
		return str(p.get("name", "high"))
	return "high"


func _bird_scale() -> float:
	var s := get_node_or_null("/root/Settings")
	if s != null and s.has_method("graphics_params"):
		var p: Dictionary = s.call("graphics_params")
		return float(p.get("birds", 1.0))
	return 1.0


func _build_birds() -> void:
	if birds != null:
		birds.queue_free()
	birds = BirdLayer.new()
	birds.name = "Birds"
	birds.world = _valley.get("world") if _valley != null else null
	add_child(birds)
	birds.setup(env, _preset, _seed, _current_hour(), _bird_scale())


func _on_graphics_changed() -> void:
	var p := _settings_preset()
	if p == _preset:
		return
	_preset = p
	_build_birds()
	_build_motes()


func _build_motes() -> void:
	var counts: Array = MOTES.get(_preset, MOTES["high"])
	if _pollen != null:
		_pollen.queue_free()
	if _fireflies != null:
		_fireflies.queue_free()
	_pollen = _make_pollen(int(counts[1]))
	add_child(_pollen)
	_fireflies = _make_fireflies(int(counts[0]))
	add_child(_fireflies)
	_firefly_center = Vector3.INF


## Daylight pollen: a few small, unlit, faint motes drifting near the ground.
func _make_pollen(amount: int) -> GPUParticles3D:
	var ps := GPUParticles3D.new()
	ps.name = "Pollen"
	ps.amount = amount
	ps.lifetime = 8.0
	ps.preprocess = 8.0
	ps.local_coords = false
	ps.emitting = false
	ps.visibility_aabb = AABB(Vector3(-16, -3, -16), Vector3(32, 9, 32))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(11, 1.2, 11)
	pm.gravity = Vector3(0.06, -0.01, 0.02)
	pm.direction = Vector3(1, 0.2, 0)
	pm.spread = 180.0
	pm.initial_velocity_min = 0.03
	pm.initial_velocity_max = 0.15
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.4
	pm.turbulence_noise_scale = 3.0
	var col := Color(1.0, 0.97, 0.85)
	var ramp := Gradient.new()
	ramp.set_color(0, Color(col, 0.0))
	ramp.add_point(0.25, Color(col, 0.5))
	ramp.add_point(0.75, Color(col, 0.5))
	ramp.set_color(ramp.get_point_count() - 1, Color(col, 0.0))
	var rt := GradientTexture1D.new()
	rt.gradient = ramp
	pm.color_ramp = rt
	ps.process_material = pm
	var mesh := QuadMesh.new()
	mesh.size = Vector2(0.03, 0.03)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mesh.material = mat
	ps.draw_pass_1 = mesh
	ps.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return ps


func _make_fireflies(amount: int) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	# Compatibility (OpenGL) needs instance colours next to custom data
	# (see ValleyNature.compat_renderer).
	mm.use_colors = ValleyNature.compat_renderer
	mm.mesh = QuadMesh.new()
	mm.instance_count = amount
	mm.custom_aabb = AABB(Vector3(-200, -200, -200), Vector3(world_extent + 400, 800, world_extent + 400))
	for i in amount:
		mm.set_instance_custom_data(i, Color(_firefly_rng.randf(), 0, 0, 0))
		if ValleyNature.compat_renderer:
			mm.set_instance_color(i, Color.WHITE)
	_firefly_mat = ShaderMaterial.new()
	_firefly_mat.shader = FIREFLY_SHADER
	var mi := MultiMeshInstance3D.new()
	mi.name = "Fireflies"
	mi.multimesh = mm
	mi.material_override = _firefly_mat
	mi.top_level = true
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mi.visible = false
	return mi


## Puts the fireflies on quiet ground (meadow, forest floor, banks; not roofs,
## roads or fields) around `focus`, preferring water and forest edges. Only
## the ones that ended up too far away move.
func _place_fireflies(focus: Vector3) -> void:
	var mm := _fireflies.multimesh
	for i in mm.instance_count:
		var cur := mm.get_instance_transform(i).origin
		if _firefly_center != Vector3.INF and Vector2(cur.x - focus.x, cur.z - focus.z).length() < FIREFLY_REACH:
			continue
		var p := Vector3(focus.x, -1000.0, focus.z)
		for k in 14:
			var a := _firefly_rng.randf() * TAU
			var r := sqrt(_firefly_rng.randf()) * FIREFLY_REACH
			var x := focus.x + cos(a) * r
			var z := focus.z + sin(a) * r
			if not env.quiet_ground(x, z):
				continue
			if k < 10 and not env.near_edge(x, z, 6.0) and _firefly_rng.randf() < 0.6:
				continue
			p = Vector3(x, env.ground(x, z) + _firefly_rng.randf_range(0.3, 1.8), z)
			break
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, p))
	_firefly_center = focus


func _current_hour() -> float:
	var atm: Object = _valley.get("atmosphere") if _valley != null else null
	if atm != null:
		return float(atm.get("hour"))
	return _hour


## focus: camera look-at point; night 0..1; cam_dist: camera distance.
func update(delta: float, focus: Vector3, night: float, cam_dist: float) -> void:
	_time += delta
	var atm: Object = _valley.get("atmosphere") if _valley != null else null
	var rain := 0.0
	var cloud := 0.0
	if atm != null:
		_hour = float(atm.get("hour"))
		rain = float(atm.get("weather_rain"))
		cloud = float(atm.get("weather_cloud"))
	else:
		# No clock: follow the light (evening when it gets darker).
		var dusk := night > _last_night
		_hour = lerpf(12.0, 21.0 if dusk else 5.5, clampf(night * 1.4, 0.0, 1.0)) if night > 0.02 else 12.0
		if night > 0.7:
			_hour = 23.0
	_last_night = night
	birds.update(delta, _hour, rain, cam_dist)
	# Pollen: sunny days, camera close.
	var p_on := night < 0.3 and rain < 0.2 and cam_dist < POLLEN_FADE[1]
	_pollen.emitting = p_on
	_pollen.visible = p_on or _pollen.emitting
	if p_on:
		_pollen.global_position = focus + Vector3(0, 1.3, 0)
	# Fireflies: clear nights, camera close.
	var f_fade := smoothstep(0.55, 0.8, night) * (1.0 - smoothstep(FIREFLY_FADE[0], FIREFLY_FADE[1], cam_dist)) \
		* (1.0 - smoothstep(0.05, 0.3, rain)) * (1.0 - 0.7 * smoothstep(0.5, 0.9, cloud))
	_fireflies.visible = f_fade > 0.01
	if _fireflies.visible:
		if _firefly_center == Vector3.INF or Vector2(focus.x - _firefly_center.x, focus.z - _firefly_center.z).length() > 10.0:
			_place_fireflies(focus)
		_firefly_mat.set_shader_parameter("fade", f_fade)
		_firefly_mat.set_shader_parameter("clock", fmod(_time, 4096.0))


## Position and direction of bird `index` of a species (tools, cameras).
func bird_focus(species: String, index: int) -> Dictionary:
	return birds.bird_focus(species, index) if birds != null else {}
