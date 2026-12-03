class_name ValleyAmbient
extends Node3D
## Ambient life: bird flocks gliding over the valley (MultiMesh, wings
## flapping in the vertex shader), drifting pollen motes in daylight and
## fireflies at dusk around the camera's focus.

const BIRD_SHADER := """
shader_type spatial;
render_mode cull_disabled, diffuse_burley;
void vertex() {
	float side = sign(VERTEX.x);
	float flap = sin(TIME * 9.0 + INSTANCE_CUSTOM.x * 30.0) * 0.55 * INSTANCE_CUSTOM.y;
	VERTEX.y += abs(VERTEX.x) * flap;
}
void fragment() {
	ALBEDO = vec3(0.12, 0.11, 0.1);
	ROUGHNESS = 0.9;
}
"""

var world_extent := 384.0
var _birds: MultiMesh
var _flocks: Array[Dictionary] = []
var _pollen: GPUParticles3D
var _fireflies: GPUParticles3D
var _time := 0.0


func setup(extent: float, center: Vector3, seed_i: int) -> void:
	world_extent = extent
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_i
	var count := 0
	for f in 4:
		var n := rng.randi_range(5, 9)
		_flocks.append({
			"center": center + Vector3(rng.randf_range(-90, 90), 0, rng.randf_range(-90, 90)),
			"radius": rng.randf_range(35.0, 80.0), "height": center.y + rng.randf_range(24.0, 42.0),
			"speed": rng.randf_range(0.08, 0.14) * (1.0 if rng.randf() < 0.5 else -1.0),
			"phase": rng.randf() * TAU, "first": count, "n": n,
			"offsets": _offsets(rng, n),
		})
		count += n
	_birds = MultiMesh.new()
	_birds.transform_format = MultiMesh.TRANSFORM_3D
	_birds.use_custom_data = true
	_birds.mesh = _bird_mesh()
	_birds.instance_count = count
	for i in count:
		_birds.set_instance_custom_data(i, Color(rng.randf(), 1.0, 0, 0))
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = _birds
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.custom_aabb = AABB(Vector3(-2000, -200, -2000), Vector3(4000, 600, 4000))
	add_child(mi)
	_pollen = _motes(Color(1.0, 0.95, 0.75), 0.05, 260, 1.2)
	_fireflies = _motes(Color(1.0, 0.85, 0.35), 0.07, 140, 5.0)
	add_child(_pollen)
	add_child(_fireflies)


func _offsets(rng: RandomNumberGenerator, n: int) -> PackedVector3Array:
	var out := PackedVector3Array()
	for i in n:
		# Loose V formation.
		var row := float((i + 1) / 2)
		var side := -1.0 if i % 2 == 1 else 1.0
		out.append(Vector3(side * row * 1.6 + rng.randf_range(-0.4, 0.4), rng.randf_range(-0.6, 0.6), -row * 1.5 + rng.randf_range(-0.4, 0.4)))
	return out


func _bird_mesh() -> ArrayMesh:
	var b := MeshBuilder.new()
	var c := Color.WHITE
	b.tri("b", Vector3(0, 0, 0.25), Vector3(-0.55, 0.02, -0.1), Vector3(0, 0, -0.2), c)
	b.tri("b", Vector3(0, 0, 0.25), Vector3(0, 0, -0.2), Vector3(0.55, 0.02, -0.1), c)
	b.tri("b", Vector3(0, 0.02, 0.32), Vector3(-0.05, 0, -0.25), Vector3(0.05, 0, -0.25), c)
	var mat := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = BIRD_SHADER
	mat.shader = sh
	return b.commit({"b": mat})


func _motes(col: Color, size: float, amount: int, energy: float) -> GPUParticles3D:
	var ps := GPUParticles3D.new()
	ps.amount = amount
	ps.lifetime = 9.0
	ps.preprocess = 9.0
	ps.local_coords = false
	ps.visibility_aabb = AABB(Vector3(-60, -10, -60), Vector3(120, 40, 120))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(35, 3, 35)
	pm.gravity = Vector3(0.05, 0.02, 0.0)
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 180.0
	pm.initial_velocity_min = 0.05
	pm.initial_velocity_max = 0.25
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.6
	pm.turbulence_noise_scale = 3.0
	var ramp := Gradient.new()
	ramp.set_color(0, Color(col, 0.0))
	ramp.add_point(0.2, Color(col, 1.0))
	ramp.add_point(0.8, Color(col, 1.0))
	ramp.set_color(ramp.get_point_count() - 1, Color(col, 0.0))
	var rt := GradientTexture1D.new()
	rt.gradient = ramp
	pm.color_ramp = rt
	ps.process_material = pm
	var mesh := SphereMesh.new()
	mesh.radius = size
	mesh.height = size * 2.0
	mesh.radial_segments = 6
	mesh.rings = 3
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.emission_enabled = true
	mat.emission = col
	mat.emission_energy_multiplier = energy
	mesh.material = mat
	ps.draw_pass_1 = mesh
	ps.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return ps


## focus: camera look-at point; night 0..1; cam_dist: camera distance.
func update(delta: float, focus: Vector3, night: float, cam_dist: float) -> void:
	_time += delta
	for f in _flocks:
		var a: float = float(f["phase"]) + _time * float(f["speed"])
		var c: Vector3 = f["center"]
		var r: float = f["radius"]
		var pos := c + Vector3(cos(a) * r, 0, sin(a) * r)
		pos.y = float(f["height"]) + sin(_time * 0.3 + a) * 3.0
		var dir := Vector3(-sin(a), 0, cos(a)) * signf(float(f["speed"]))
		var basis := Basis.looking_at(-dir, Vector3.UP)
		var offs: PackedVector3Array = f["offsets"]
		var first: int = f["first"]
		for i in int(f["n"]):
			var bank := Basis(Vector3.FORWARD, 0.25 * signf(float(f["speed"])))
			var p := pos + basis * offs[i]
			var s := 1.6
			_birds.set_instance_transform(first + i, Transform3D((basis * bank).scaled(Vector3(s, s, s)), p))
	var close := 1.0 - smoothstep(40.0, 120.0, cam_dist)
	var p_on := night < 0.4 and close > 0.05
	var f_on := night > 0.45 and close > 0.05
	_pollen.emitting = p_on
	_pollen.visible = p_on or _pollen.emitting
	_fireflies.emitting = f_on
	_pollen.global_position = focus + Vector3(0, 2.0, 0)
	_fireflies.global_position = focus + Vector3(0, 1.5, 0)
	# Birds roost at night.
	visible = true
	get_child(0).visible = night < 0.6
