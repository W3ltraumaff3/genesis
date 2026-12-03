class_name ValleyHand
extends Node3D
## The god's luminous hand cursor (plan §7.5, references/01-divine-hand.png):
## a translucent golden hand with a blue rim hovering over the point under the
## mouse, leaving a gold-blue sparkle trail; it lowers and glows brighter while
## `grabbing` (lift feedback). Visible only while `enabled` (the HUD turns it
## on for god powers); purely visual, picking stays with the HUD.

var enabled := false
var grabbing := false
var terrain: ValleyTerrain
## When set, the hand hovers here instead of following the mouse (tools).
var fixed_point := Vector3.INF
var _hand: MeshInstance3D
var _mat: ShaderMaterial
var _trail: GPUParticles3D
var _target := Vector3.ZERO
var _time := 0.0


func _ready() -> void:
	_mat = ShaderMaterial.new()
	_mat.shader = ViewMaterials.shader("divine")
	_mat.set_shader_parameter("noise_tex", ViewMaterials.noise_texture())
	_mat.set_shader_parameter("color", Color(1.0, 0.78, 0.42))
	_mat.set_shader_parameter("rim_color", Color(0.45, 0.7, 1.0))
	_mat.set_shader_parameter("fade_top", 0.0)
	_mat.set_shader_parameter("scroll", 0.25)
	_mat.set_shader_parameter("strength", 1.0)
	_hand = MeshInstance3D.new()
	_hand.mesh = hand_mesh()
	_hand.material_override = _mat
	_hand.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_hand)
	_trail = _make_trail()
	add_child(_trail)
	visible = false


## A relaxed open hand, palm down, fingers towards -Z, ~2.4 m long (a god's
## hand reads at strategy distance).
static func hand_mesh() -> ArrayMesh:
	var b := MeshBuilder.new()
	var w := Color.WHITE
	b.blob("h", Vector3(0, 0, 0.1), Vector3(0.55, 0.2, 0.62), w, null, 0.0, 2)
	b.blob("h", Vector3(0, 0.05, 0.75), Vector3(0.38, 0.22, 0.45), w, null, 0.0, 1)
	# Fingers: three segments each, curling slightly down.
	var xs := [-0.36, -0.12, 0.12, 0.36]
	var lens := [0.62, 0.8, 0.74, 0.55]
	for i in 4:
		var base := Vector3(xs[i], 0.0, -0.45)
		var dir := Vector3(xs[i] * 0.25, -0.12, -1.0).normalized()
		var l: float = lens[i]
		var p0 := base
		for k in 3:
			var seg := l / 3.0
			var p1 := p0 + dir * seg
			b.beam("h", p0, p1, 0.17 - 0.02 * float(k), w)
			b.blob("h", p1, Vector3(0.09, 0.09, 0.09), w)
			dir = (dir + Vector3(0, -0.22, 0)).normalized()
			p0 = p1
	# Thumb.
	var t0 := Vector3(0.5, -0.02, 0.05)
	var t1 := t0 + Vector3(0.32, -0.08, -0.28)
	var t2 := t1 + Vector3(0.12, -0.1, -0.3)
	b.beam("h", t0, t1, 0.2, w)
	b.beam("h", t1, t2, 0.17, w)
	b.blob("h", t2, Vector3(0.1, 0.1, 0.1), w)
	b.xform = Transform3D.IDENTITY
	return b.commit()


func _make_trail() -> GPUParticles3D:
	var ps := GPUParticles3D.new()
	ps.amount = 160
	ps.lifetime = 1.4
	ps.local_coords = false
	ps.visibility_aabb = AABB(Vector3(-30, -30, -30), Vector3(60, 60, 60))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.6
	pm.gravity = Vector3(0, 0.4, 0)
	pm.initial_velocity_min = 0.1
	pm.initial_velocity_max = 0.5
	pm.spread = 180.0
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.6
	var g := Gradient.new()
	g.set_color(0, Color(1.0, 0.85, 0.45, 1.0))
	g.add_point(0.5, Color(0.55, 0.75, 1.0, 0.8))
	g.set_color(g.get_point_count() - 1, Color(0.4, 0.6, 1.0, 0.0))
	var gt := GradientTexture1D.new()
	gt.gradient = g
	pm.color_ramp = gt
	pm.scale_min = 0.5
	pm.scale_max = 1.2
	ps.process_material = pm
	var mesh := SphereMesh.new()
	mesh.radius = 0.045
	mesh.height = 0.09
	mesh.radial_segments = 6
	mesh.rings = 3
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.85, 0.55)
	mat.emission_energy_multiplier = 5.0
	mesh.material = mat
	ps.draw_pass_1 = mesh
	ps.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return ps


func _process(delta: float) -> void:
	visible = enabled
	_trail.emitting = enabled
	if not enabled:
		return
	_time += delta
	var cam := get_viewport().get_camera_3d() if get_viewport() != null else null
	if cam == null:
		return
	var p := fixed_point
	if p == Vector3.INF:
		p = _mouse_ground(cam)
	if p != Vector3.INF:
		_target = p
	var hover := 0.6 if grabbing else 2.4
	var goal := _target + Vector3(0, hover + sin(_time * 1.6) * 0.15, 0)
	global_position = global_position.lerp(goal, 1.0 - exp(-delta * 14.0))
	# Face away from the camera, tilted so the palm hangs over the target.
	var fwd := (global_position - cam.global_position)
	fwd.y = 0.0
	if fwd.length() > 0.01:
		_hand.global_transform = Transform3D(Basis.looking_at(fwd.normalized(), Vector3.UP).rotated(Vector3.UP, 0.0), global_position)
		_hand.rotate_object_local(Vector3.RIGHT, -0.35)
	_mat.set_shader_parameter("strength", (1.4 if grabbing else 0.9) + 0.15 * sin(_time * 3.0))
	_trail.global_position = global_position


func _mouse_ground(cam: Camera3D) -> Vector3:
	var vp := get_viewport()
	var mp := vp.get_mouse_position()
	var from := cam.project_ray_origin(mp)
	var dir := cam.project_ray_normal(mp)
	if terrain == null or absf(dir.y) < 1e-4:
		return Vector3.INF
	# March the ray against the terrain height.
	var t := 0.0
	var prev := from
	for i in 160:
		t += 2.0 + t * 0.02
		var q := from + dir * t
		var h := terrain.height_at(q.x, q.z)
		if q.y <= h:
			# Refine between prev and q.
			var a := prev
			var b := q
			for k in 6:
				var m := (a + b) * 0.5
				if m.y <= terrain.height_at(m.x, m.z):
					b = m
				else:
					a = m
			return b
		prev = q
	return Vector3.INF
