class_name NightLights
extends Node3D
## A pool of warm OmniLight3Ds assigned to the window, door and lantern
## anchors nearest to the camera when it gets dark (lanterns and forges
## first). Re-assigned a few times per second; lights fade with `night`.

var max_lights := 24
var _pool: Array[OmniLight3D] = []
var _timer := 0.0


func set_max_lights(n: int) -> void:
	max_lights = maxi(n, 0)
	while _pool.size() > max_lights:
		_pool.pop_back().queue_free()


func _ensure_pool() -> void:
	while _pool.size() < max_lights:
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.62, 0.3)
		l.omni_range = 7.0
		l.omni_attenuation = 1.4
		l.shadow_enabled = false
		l.light_specular = 0.3
		l.light_volumetric_fog_energy = 0.6
		l.visible = false
		add_child(l)
		_pool.append(l)


func update(night: float, cam: Vector3, buildings: ValleyBuildings, delta: float) -> void:
	_ensure_pool()
	if night < 0.05 or buildings == null:
		for l in _pool:
			l.visible = false
		return
	_timer -= delta
	if _timer <= 0.0:
		_timer = 0.3
		_assign(cam, buildings)
	var flick := 0.92 + 0.08 * sin(Time.get_ticks_msec() * 0.007)
	for i in _pool.size():
		var l := _pool[i]
		if l.visible:
			var base: float = l.get_meta("base", 1.0)
			l.light_energy = base * night * flick


func _assign(cam: Vector3, buildings: ValleyBuildings) -> void:
	var cands: Array[Vector4] = []   # xyz + priority distance
	for p in buildings.glows:
		cands.append(Vector4(p.x, p.y, p.z, p.distance_to(cam) * 0.6))
	var stride := 1
	if buildings.lights.size() > 400:
		stride = 2
	for i in range(0, buildings.lights.size(), stride):
		var p := buildings.lights[i]
		cands.append(Vector4(p.x, p.y, p.z, p.distance_to(cam)))
	cands.sort_custom(func(a: Vector4, b: Vector4) -> bool: return a.w < b.w)
	var used: Array[Vector3] = []
	var k := 0
	for c in cands:
		if k >= _pool.size():
			break
		var pos := Vector3(c.x, c.y, c.z)
		if c.w > 160.0:
			break
		var close := false
		for u in used:
			if u.distance_squared_to(pos) < 4.0:
				close = true
				break
		if close:
			continue
		used.append(pos)
		var l := _pool[k]
		l.position = pos
		l.visible = true
		l.set_meta("base", 2.6 if c.w < pos.distance_to(cam) else 1.8)
		l.omni_range = 9.0 if c.w < pos.distance_to(cam) else 6.5
		k += 1
	for i in range(k, _pool.size()):
		_pool[i].visible = false
