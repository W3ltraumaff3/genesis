class_name ValleyEffects
extends Node3D
## Divine effects. `play(kind, pos)` spawns a short-lived effect (golden
## motes, light pillars, local rain clouds, construction sweeps, dark
## flashes, sparkles, glowing baskets, lift glows). A watcher derives the
## effects from synced world state and events, so every client of a
## multiplayer game sees the same miracles, not only the god who cast them:
##   bless   -> Structure.blessed_until grows (and blessed fields shimmer)
##   hasten  -> a site completes together with a "golden flash" miracle event
##   heal / provide -> "miracle" events naming a person / household
##   smite   -> "smite" events
##   rain    -> fertility rises around a spot (terrain change)
##   inspire -> a new "Inspired by the god" mood effect on a person
##   move    -> a structure changes tile / a person jumps far

const KINDS := ["bless", "heal", "rain", "hasten", "smite", "inspire", "provide", "move", "miracle"]
const GOLD := Color(1.0, 0.8, 0.38)
const BLUE := Color(0.5, 0.72, 1.0)

var world: World
var terrain: ValleyTerrain
var buildings: ValleyBuildings
var weather: ValleyWeather
var _last_event := 0
var _blessed: Dictionary = {}     ## structure id -> blessed_until seen
var _tiles: Dictionary = {}       ## structure id -> tile
var _stages: Dictionary = {}      ## structure id -> stage
var _inspired: Dictionary = {}    ## person id -> true while the mood effect lasts
var _ppos: Dictionary = {}        ## person id -> last pos
var _shimmer: Dictionary = {}     ## structure id -> looping motes node
var _scan_timer := 0.0
var _mote_mesh: SphereMesh
var _mote_mats: Dictionary = {}
var played: Array[String] = []    ## kinds played (tests, debugging)


func attach(w: World, t: ValleyTerrain, b: ValleyBuildings) -> void:
	world = w
	terrain = t
	buildings = b
	_last_event = 0
	for e in w.events:
		_last_event = maxi(_last_event, int(e.get("id", 0)))
	for id in w.structures:
		var st: Structure = w.structures[id]
		_tiles[id] = st.tile
		_stages[id] = st.stage
		_blessed[id] = _blessed_until(st)
	for id in w.people:
		var p: Person = w.people[id]
		_ppos[id] = p.pos
		if _has_inspired(p):
			_inspired[id] = true


static func _blessed_until(st: Structure) -> int:
	var v: Variant = st.get("blessed_until")
	return int(v) if v != null else 0


static func _has_inspired(p: Person) -> bool:
	var me: Variant = p.get("mood_effects")
	if not (me is Array):
		return false
	for m in me:
		if m is Dictionary and str((m as Dictionary).get("label", "")).contains("Inspired"):
			return true
	return false


# --- positions --------------------------------------------------------------

func tile_pos(t: Vector2) -> Vector3:
	var x := t.x * World.TILE_SIZE + 1.0
	var z := t.y * World.TILE_SIZE + 1.0
	return Vector3(x, terrain.height_at(x, z) if terrain != null else 0.0, z)


func structure_pos(st: Structure) -> Vector3:
	var c := Vector2(st.tile) + Vector2(st.footprint) * 0.5 - Vector2(0.5, 0.5)
	return tile_pos(c)


func _person_pos(id: int) -> Vector3:
	var p: Person = world.people.get(id)
	return tile_pos(p.pos) if p != null else Vector3.INF


func _home_pos(hh_id: int) -> Vector3:
	var hh: Household = world.households.get(hh_id)
	if hh == null:
		return Vector3.INF
	var home: Structure = world.structures.get(hh.home_id)
	if home != null:
		return structure_pos(home)
	for pid in hh.member_ids:
		var p := _person_pos(pid)
		if p != Vector3.INF:
			return p
	return Vector3.INF


# --- watcher -------------------------------------------------------------------

func _process(delta: float) -> void:
	if world == null:
		return
	_scan_timer -= delta
	if _scan_timer <= 0.0:
		_scan_timer = 0.2
		scan()


## Compares the world with the last scan and plays what changed.
func scan() -> void:
	var hasten_flash := false
	for e in world.events:
		var id := int(e.get("id", 0))
		if id <= _last_event:
			continue
		_last_event = id
		var kind := str(e.get("kind", ""))
		var text := str(e.get("text", "")).to_lower()
		var people: Array = e.get("people", [])
		var hhs: Array = e.get("households", [])
		var data: Dictionary = e.get("data", {}) if e.get("data") is Dictionary else {}
		var dpos := _data_pos(data)
		if kind == "smite" and not people.is_empty():
			play("smite", _person_pos(int(people[0])))
		elif kind == "miracle":
			var power := str(data.get("power", ""))
			if power != "" and dpos != Vector3.INF:
				play(power.trim_prefix("power_").replace("bless_field", "bless").replace("move_structure", "move"), dpos)
			elif text.contains("healed") and not people.is_empty():
				play("heal", _person_pos(int(people[0])))
			elif text.contains("food") and not hhs.is_empty():
				play("provide", _home_pos(int(hhs[0])))
			elif text.contains("golden flash"):
				hasten_flash = true
	# Structures: blessings, moves, hastened sites.
	for id in world.structures:
		var st: Structure = world.structures[id]
		var bu := _blessed_until(st)
		if bu > int(_blessed.get(id, 0)) and bu > world.tick:
			play("bless", structure_pos(st), {"size": Vector2(st.footprint) * World.TILE_SIZE})
		_blessed[id] = bu
		if _tiles.has(id) and _tiles[id] != st.tile:
			play("move", structure_pos(st), {"size": Vector2(st.footprint) * World.TILE_SIZE})
		_tiles[id] = st.tile
		if hasten_flash and int(_stages.get(id, 3)) < 3 and st.stage >= 3:
			play("hasten", structure_pos(st), {"size": Vector2(st.footprint) * World.TILE_SIZE})
			hasten_flash = false
		_stages[id] = st.stage
	# People: inspiration, lifts.
	for id in world.people:
		var p: Person = world.people[id]
		var insp := _has_inspired(p)
		if insp and not _inspired.has(id):
			play("inspire", tile_pos(p.pos))
		if insp:
			_inspired[id] = true
		else:
			_inspired.erase(id)
		var last: Variant = _ppos.get(id)
		if last is Vector2 and (last as Vector2).distance_to(p.pos) > 4.0 and p.prev_pos.distance_to(p.pos) > 4.0 and p.alive:
			play("move", tile_pos(p.pos), {"size": Vector2(1.2, 1.2)})
		_ppos[id] = p.pos
	_update_shimmer()


func _data_pos(data: Dictionary) -> Vector3:
	if data.has("structure") and world.structures.has(int(data["structure"])):
		return structure_pos(world.structures[int(data["structure"])])
	if data.has("person") and world.people.has(int(data["person"])):
		return _person_pos(int(data["person"]))
	if data.has("tile"):
		var t: Variant = data["tile"]
		if t is Vector2i or t is Vector2:
			return tile_pos(Vector2(t))
		if t is Array and (t as Array).size() >= 2:
			return tile_pos(Vector2(float(t[0]), float(t[1])))
	return Vector3.INF


## Removes every running one-shot effect (tools, world switches).
func clear() -> void:
	for c in get_children():
		if str(c.name).begins_with("Fx_"):
			c.queue_free()


## Rain miracle: fertility rose around a spot (called on terrain changes).
func on_fertility_changed(old: PackedByteArray, now: PackedByteArray) -> void:
	if old.size() != now.size() or world == null:
		return
	var sum := Vector2.ZERO
	var n := 0
	for i in now.size():
		if now[i] > old[i] + 10:
			sum += Vector2(i % world.size, i / world.size)
			n += 1
	if n >= 8:
		play("rain", tile_pos(sum / float(n)))


## Blessed fields shimmer with slow golden motes while the blessing lasts.
func _update_shimmer() -> void:
	for id in world.structures:
		var st: Structure = world.structures[id]
		var on := _blessed_until(st) > world.tick
		if on and not _shimmer.has(id):
			var m := _motes(GOLD, Vector3(float(st.footprint.x), 0.4, float(st.footprint.y)) * 0.95, 60, 3.5, Vector3(0, 0.5, 0), 0.05, 3.0, false)
			m.position = structure_pos(st) + Vector3(0, 0.4, 0)
			add_child(m)
			_shimmer[id] = m
		elif not on and _shimmer.has(id):
			(_shimmer[id] as Node).queue_free()
			_shimmer.erase(id)
	for id in _shimmer.keys():
		if not world.structures.has(id):
			(_shimmer[id] as Node).queue_free()
			_shimmer.erase(id)


# --- effects -------------------------------------------------------------------

## Plays a divine effect at a world position. kind: bless, heal, rain,
## hasten, smite, inspire, provide, move, miracle. extra: {"size": Vector2}.
func play(kind: String, pos: Vector3, extra: Dictionary = {}) -> Node3D:
	if pos == Vector3.INF or not KINDS.has(kind):
		return null
	played.append(kind)
	var root := Node3D.new()
	root.name = "Fx_" + kind
	root.position = pos
	add_child(root)
	var size: Vector2 = extra.get("size", Vector2(4, 4))
	var life := 3.0
	match kind:
		"bless":
			root.add_child(_motes(GOLD, Vector3(size.x * 0.5, 0.3, size.y * 0.5), 260, 3.5, Vector3(0, 1.4, 0), 0.11, 7.0))
			root.add_child(_ring(maxf(size.x, size.y) * 0.75, 0.6, GOLD, 2.5))
			root.add_child(_dome(maxf(size.x, size.y) * 0.75, GOLD, 3.0))
			root.add_child(_flash(GOLD, 3.0, 12.0, 2.0, Vector3(0, 3, 0)))
			life = 4.5
		"heal":
			root.add_child(_pillar(0.7, 13.0, Color(1.0, 0.82, 0.5), 2.6))
			root.add_child(_motes(Color(1.0, 0.95, 0.7), Vector3(0.8, 0.5, 0.8), 160, 2.5, Vector3(0, 4.0, 0), 0.05, 6.0))
			root.add_child(_flash(Color(1.0, 0.92, 0.7), 5.0, 14.0, 2.5, Vector3(0, 2.5, 0)))
			life = 3.5
		"rain":
			life = 9.0
			root.add_child(_rain_cloud(life))
			if weather != null:
				weather.local_shower(pos, 13.0, life)
		"hasten":
			root.add_child(_sweep(size, 2.2))
			root.add_child(_motes(GOLD, Vector3(size.x * 0.5, 2.0, size.y * 0.5), 220, 1.8, Vector3(0, 2.0, 0), 0.1, 7.0))
			root.add_child(_flash(GOLD, 4.0, 16.0, 2.0, Vector3(0, 4, 0)))
			life = 3.0
		"smite":
			root.add_child(_bolt())
			root.add_child(_motes(Color(0.35, 0.2, 0.55), Vector3(0.6, 0.2, 0.6), 140, 1.4, Vector3(0, 2.5, 0), 0.08, 3.0))
			root.add_child(_flash(Color(0.6, 0.55, 1.0), 9.0, 18.0, 0.7, Vector3(0, 3, 0)))
			life = 2.0
		"inspire":
			root.add_child(_motes(Color(1.0, 0.6, 0.85), Vector3(0.6, 1.0, 0.6), 90, 2.2, Vector3(0, 1.2, 0), 0.04, 6.0))
			root.add_child(_motes(GOLD, Vector3(0.5, 1.0, 0.5), 60, 2.2, Vector3(0, 1.5, 0), 0.07, 6.0))
			life = 3.0
		"provide":
			root.add_child(_basket())
			root.add_child(_motes(GOLD, Vector3(0.7, 0.3, 0.7), 120, 2.5, Vector3(0, 1.2, 0), 0.045, 6.0))
			root.add_child(_flash(GOLD, 2.0, 7.0, 2.5, Vector3(0, 1.5, 0)))
			life = 4.0
		"move":
			root.add_child(_pillar(maxf(size.x, size.y) * 0.45, 7.0, BLUE, 1.6))
			root.add_child(_ring(maxf(size.x, size.y) * 0.6, 0.35, BLUE, 1.6))
			root.add_child(_motes(BLUE, Vector3(size.x * 0.4, 0.5, size.y * 0.4), 120, 1.6, Vector3(0, 2.5, 0), 0.05, 6.0))
			life = 2.2
		_:
			root.add_child(_motes(GOLD, Vector3(1, 1, 1), 150, 2.0, Vector3(0, 2, 0), 0.05, 6.0))
			root.add_child(_flash(GOLD, 3.0, 12.0, 1.5, Vector3(0, 2, 0)))
	var t := _tween(root)
	t.tween_interval(life)
	t.tween_callback(root.queue_free)
	return root


## Tweens run from this node (always in the tree) and die with their target.
func _tween(n: Node) -> Tween:
	var t := create_tween()
	t.bind_node(n)
	return t


func _material(col: Color, h: float, strength: float, rim_col := BLUE) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = ViewMaterials.shader("divine")
	m.set_shader_parameter("noise_tex", ViewMaterials.noise_texture())
	m.set_shader_parameter("color", col)
	m.set_shader_parameter("rim_color", rim_col)
	m.set_shader_parameter("height", h)
	m.set_shader_parameter("strength", strength)
	return m


func _fade(node: Node, m: ShaderMaterial, peak: float, life: float) -> void:
	var t := _tween(node)
	t.tween_method(func(v: float) -> void: m.set_shader_parameter("strength", v), 0.0, peak, life * 0.2)
	t.tween_method(func(v: float) -> void: m.set_shader_parameter("strength", v), peak, 0.0, life * 0.8)


func _pillar(radius: float, h: float, col: Color, life: float) -> MeshInstance3D:
	var b := MeshBuilder.new()
	b.cylinder("p", Vector3(0, -0.5, 0), radius, radius * 0.75, h, 20, Color.WHITE, false, true)
	b.cylinder("p", Vector3(0, -0.5, 0), radius * 0.45, radius * 0.35, h, 14, Color.WHITE, false, true)
	var mi := MeshInstance3D.new()
	mi.mesh = b.commit()
	var m := _material(col, h, 0.0)
	m.set_shader_parameter("edge_soft", 1.0)
	m.set_shader_parameter("rim", 0.3)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fade(mi, m, 0.42, life)
	return mi


func _ring(r: float, w: float, col: Color, life: float) -> MeshInstance3D:
	var b := MeshBuilder.new()
	var segs := 40
	for i in segs:
		var a0 := TAU * float(i) / float(segs)
		var a1 := TAU * float(i + 1) / float(segs)
		var d0 := Vector3(cos(a0), 0, sin(a0))
		var d1 := Vector3(cos(a1), 0, sin(a1))
		b.quad_uv("r", d0 * r + Vector3(0, 0.15, 0), d1 * r + Vector3(0, 0.15, 0), d1 * (r + w) + Vector3(0, 0.15, 0), d0 * (r + w) + Vector3(0, 0.15, 0),
				Vector2(float(i), 0), Vector2(float(i + 1), 0), Vector2(float(i + 1), 1), Vector2(float(i), 1), Color.WHITE, Vector3.UP)
	var mi := MeshInstance3D.new()
	mi.mesh = b.commit()
	var m := _material(col, 10.0, 0.0)
	m.set_shader_parameter("fade_top", 0.0)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fade(mi, m, 1.6, life)
	var t := _tween(mi)
	t.tween_property(mi, "scale", Vector3(1.35, 1, 1.35), life).from(Vector3(0.6, 1, 0.6))
	return mi


## A glowing band sweeping up the building (hasten).
func _sweep(size: Vector2, life: float) -> Node3D:
	var root := Node3D.new()
	var b := MeshBuilder.new()
	var hx := size.x * 0.55
	var hz := size.y * 0.55
	var corners := [Vector3(-hx, 0, -hz), Vector3(hx, 0, -hz), Vector3(hx, 0, hz), Vector3(-hx, 0, hz)]
	for i in 4:
		var a: Vector3 = corners[i]
		var e: Vector3 = corners[(i + 1) % 4]
		b.quad_uv("s", a + Vector3(0, 1.2, 0), e + Vector3(0, 1.2, 0), e, a, Vector2(0, 0), Vector2(4, 0), Vector2(4, 1), Vector2(0, 1), Color.WHITE)
	var band := MeshInstance3D.new()
	band.mesh = b.commit()
	var m := _material(GOLD, 1.2, 0.0)
	m.set_shader_parameter("fade_top", 1.0)
	band.material_override = m
	band.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(band)
	_fade(band, m, 2.5, life)
	var t := _tween(band)
	t.tween_property(band, "position:y", 9.0, life).from(0.0)
	return root


## A soft golden dome rising over a blessed field.
func _dome(r: float, col: Color, life: float) -> MeshInstance3D:
	var b := MeshBuilder.new()
	b.blob("d", Vector3.ZERO, Vector3(r, r * 0.45, r), Color.WHITE, null, 0.0, 2)
	var mi := MeshInstance3D.new()
	mi.mesh = b.commit()
	var m := _material(col, r, 0.0, Color(1.0, 0.95, 0.7))
	m.set_shader_parameter("fade_top", 0.0)
	m.set_shader_parameter("rim", 1.6)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fade(mi, m, 0.55, life)
	var t := _tween(mi)
	t.tween_property(mi, "scale", Vector3.ONE, life * 0.4).from(Vector3(0.3, 0.1, 0.3))
	return mi


func _bolt() -> Node3D:
	var root := Node3D.new()
	var b := MeshBuilder.new()
	var p := Vector3(0, 30, 0)
	var rng := RandomNumberGenerator.new()
	rng.seed = Time.get_ticks_usec()
	while p.y > 0.0:
		var q := p + Vector3(rng.randf_range(-1.5, 1.5), -rng.randf_range(2.0, 4.0), rng.randf_range(-1.5, 1.5))
		q.y = maxf(q.y, 0.0)
		b.beam("b", p, q, 0.18, Color.WHITE)
		p = q
	var mi := MeshInstance3D.new()
	mi.mesh = b.commit()
	var m := _material(Color(0.75, 0.7, 1.0), 40.0, 0.0, Color(0.4, 0.2, 0.7))
	m.set_shader_parameter("fade_top", 0.0)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	_fade(mi, m, 4.0, 0.6)
	# Dark shockwave sphere.
	var sb := MeshBuilder.new()
	sb.blob("d", Vector3.ZERO, Vector3(1, 0.6, 1), Color.WHITE, null, 0.0, 2)
	var dome := MeshInstance3D.new()
	dome.mesh = sb.commit()
	var dm := _material(Color(0.35, 0.15, 0.55), 2.0, 0.0, Color(0.2, 0.05, 0.3))
	dm.set_shader_parameter("fade_top", 0.0)
	dome.material_override = dm
	root.add_child(dome)
	_fade(dome, dm, 1.5, 1.4)
	var t := _tween(dome)
	t.tween_property(dome, "scale", Vector3(6, 6, 6), 1.4).from(Vector3(0.5, 0.5, 0.5))
	return root


func _basket() -> Node3D:
	var b := MeshBuilder.new()
	b.cylinder("plain", Vector3(0, 0.0, 0), 0.32, 0.42, 0.35, 12, Color(0.75, 0.58, 0.32), true, true)
	for i in 6:
		var a := TAU * float(i) / 6.0
		b.blob("plain", Vector3(cos(a) * 0.18, 0.38, sin(a) * 0.18), Vector3(0.12, 0.08, 0.1), [Color(0.82, 0.6, 0.32), Color(0.85, 0.15, 0.1), Color(0.95, 0.8, 0.3)][i % 3])
	var mi := MeshInstance3D.new()
	mi.mesh = b.commit(ViewMaterials.building_materials())
	mi.position = Vector3(0, 1.5, 0)
	var t := _tween(mi)
	t.tween_property(mi, "position:y", 0.05, 1.2).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	return mi


func _rain_cloud(life: float) -> Node3D:
	var root := Node3D.new()
	var b := MeshBuilder.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	for i in 11:
		var p := Vector3(rng.randf_range(-6, 6), rng.randf_range(-0.8, 1.2), rng.randf_range(-6, 6))
		b.blob("plain", p, Vector3(1, 0.7, 1) * rng.randf_range(2.4, 4.0), Color(0.82, 0.84, 0.9), rng, 0.15, 1)
	var mi := MeshInstance3D.new()
	mi.mesh = b.commit(ViewMaterials.building_materials())
	mi.position = Vector3(0, 16, 0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	root.add_child(mi)
	var t := _tween(mi)
	t.tween_property(mi, "scale", Vector3.ONE, 1.2).from(Vector3(0.05, 0.05, 0.05))
	t.tween_interval(life - 2.4)
	t.tween_property(mi, "scale", Vector3(0.05, 0.05, 0.05), 1.2)
	return root


func _flash(col: Color, energy: float, rng_m: float, life: float, at: Vector3) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.light_color = col
	l.omni_range = rng_m
	l.position = at
	l.light_energy = 0.0
	l.shadow_enabled = false
	var t := _tween(l)
	t.tween_property(l, "light_energy", energy, life * 0.2)
	t.tween_property(l, "light_energy", 0.0, life * 0.8)
	return l


func _motes(col: Color, extents: Vector3, amount: int, lifetime: float, velocity: Vector3, size: float,
		energy: float, one_shot := true) -> GPUParticles3D:
	var ps := GPUParticles3D.new()
	ps.amount = amount
	ps.lifetime = lifetime
	ps.one_shot = one_shot
	ps.explosiveness = 0.35 if one_shot else 0.0
	ps.local_coords = true
	ps.visibility_aabb = AABB(-extents - Vector3(2, 2, 2), extents * 2.0 + Vector3(4, 14, 4))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = extents
	pm.direction = velocity.normalized() if velocity.length() > 0.0 else Vector3.UP
	pm.spread = 25.0
	pm.initial_velocity_min = velocity.length() * 0.5
	pm.initial_velocity_max = velocity.length() * 1.2
	pm.gravity = Vector3(0, 0.15, 0)
	pm.damping_min = 0.3
	pm.damping_max = 0.8
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.8
	pm.scale_min = 0.6
	pm.scale_max = 1.4
	var ramp := Gradient.new()
	ramp.set_color(0, Color(col, 0.0))
	ramp.add_point(0.15, Color(col, 1.0))
	ramp.add_point(0.7, Color(col, 0.8))
	ramp.set_color(ramp.get_point_count() - 1, Color(col, 0.0))
	var rt := GradientTexture1D.new()
	rt.gradient = ramp
	pm.color_ramp = rt
	ps.process_material = pm
	ps.draw_pass_1 = _mote_mesh_for(col, size, energy)
	ps.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ps.emitting = true
	return ps


func _mote_mesh_for(col: Color, size: float, energy: float) -> Mesh:
	var key := "%s|%.3f|%.1f" % [col.to_html(), size, energy]
	if _mote_mats.has(key):
		return _mote_mats[key]
	# Soft additive glow sprites: read as sparkles near and far.
	var mesh := QuadMesh.new()
	mesh.size = Vector2(size, size) * 4.0
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = _glow_texture()
	mat.albedo_color = Color(col.r * energy * 0.35, col.g * energy * 0.35, col.b * energy * 0.35, 1.0)
	mesh.material = mat
	_mote_mats[key] = mesh
	return mesh


static var _glow_tex: Texture2D


static func _glow_texture() -> Texture2D:
	if _glow_tex == null:
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.add_point(0.25, Color(1, 1, 1, 0.55))
		g.set_color(g.get_point_count() - 1, Color(1, 1, 1, 0))
		var t := GradientTexture2D.new()
		t.gradient = g
		t.fill = GradientTexture2D.FILL_RADIAL
		t.fill_from = Vector2(0.5, 0.5)
		t.fill_to = Vector2(0.5, 0.0)
		t.width = 64
		t.height = 64
		_glow_tex = t
	return _glow_tex
