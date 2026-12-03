class_name ValleyBuildings
extends Node3D
## Renders world.structures with BuildingKit. Updated incrementally when
## world.structures_revision changes: only structures whose look-relevant
## fields changed are rebuilt. Flat structures (fields, roads, gardens,
## markets) are draped over the terrain. Collects night-light anchors and
## spawns chimney smoke and spinning parts (waterwheel, sails).

const HUG := ["farm_field", "garden", "road_dirt", "road_paved", "market", "stockpile", "cemetery"]

var world: World
var terrain: ValleyTerrain
var smoke_enabled := true
var lights := PackedVector3Array()   ## world positions of window/door lights
var glows := PackedVector3Array()    ## world positions of lanterns/forges (priority)
var _nodes: Dictionary = {}   ## id -> Node3D
var _sigs: Dictionary = {}    ## id -> String
var _anchors: Dictionary = {} ## id -> [PackedVector3Array lights, PackedVector3Array glows]
var _spinners: Array[Dictionary] = []
var _road_cache: Dictionary = {}
var _smoke_mat: StandardMaterial3D
var _smoke_process: ParticleProcessMaterial
var _smoke_mesh: QuadMesh
var smoke_tint := Color(0.85, 0.85, 0.85)
## Tile -> deck height (world metres) for road tiles drawn as bridges.
var bridge_decks: Dictionary = {}


func setup(w: World, t: ValleyTerrain) -> void:
	world = w
	terrain = t
	sync()


static func signature(st: Structure) -> String:
	return "%s|%d|%d|%d|%d,%d|%d" % [st.type, st.stage, st.state, st.variant_seed, st.tile.x, st.tile.y, st.rotation]


func sync() -> void:
	var seen: Dictionary = {}
	for id in world.structures:
		var st: Structure = world.structures[id]
		seen[id] = true
		var sig := signature(st)
		if _sigs.get(id, "") == sig:
			continue
		if _nodes.has(id):
			(_nodes[id] as Node3D).queue_free()
			_nodes.erase(id)
		_sigs[id] = sig
		_nodes[id] = _build(st)
	for id in _nodes.keys():
		if not seen.has(id):
			(_nodes[id] as Node3D).queue_free()
			_nodes.erase(id)
			_sigs.erase(id)
			_anchors.erase(id)
	_spinners = _spinners.filter(func(s: Dictionary) -> bool: return is_instance_valid(s["node"]))
	lights = PackedVector3Array()
	glows = PackedVector3Array()
	for id in _anchors:
		lights.append_array(_anchors[id][0])
		glows.append_array(_anchors[id][1])


## Drops every structure node and rebuilds them (e.g. smoke toggled).
func rebuild_all() -> void:
	for id in _nodes:
		(_nodes[id] as Node3D).queue_free()
	_nodes.clear()
	_sigs.clear()
	_anchors.clear()
	_spinners.clear()
	bridge_decks.clear()
	sync()


func node_for(id: int) -> Node3D:
	return _nodes.get(id, null)


func _structure_transform(st: Structure) -> Transform3D:
	var size := ViewCatalog.size_of(st.type)
	var fp := st.footprint
	var cx := (float(st.tile.x) + float(fp.x) * 0.5) * World.TILE_SIZE
	var cz := (float(st.tile.y) + float(fp.y) * 0.5) * World.TILE_SIZE
	var base := _base_height(st, cx, cz, fp)
	var basis := Basis(Vector3.UP, -float(st.rotation) * PI * 0.5)
	var root := Transform3D(basis, Vector3(cx, base, cz))
	var offset := Transform3D(Basis.IDENTITY, Vector3(-float(size.x), 0, -float(size.y)))
	return root * offset


func _base_height(st: Structure, cx: float, cz: float, fp: Vector2i) -> float:
	var hw := float(fp.x) * World.TILE_SIZE * 0.5 - 0.5
	var hd := float(fp.y) * World.TILE_SIZE * 0.5 - 0.5
	var samples := [Vector2(cx, cz), Vector2(cx - hw, cz - hd), Vector2(cx + hw, cz - hd), Vector2(cx - hw, cz + hd), Vector2(cx + hw, cz + hd)]
	var mx := -INF
	var sum := 0.0
	for s in samples:
		var h := terrain.height_at(s.x, s.y)
		mx = maxf(mx, h)
		sum += h
	if HUG.has(st.type) or ViewCatalog.category_of(st.type) == "decoration":
		return sum / float(samples.size())
	return mx - 0.05


func _is_water(t: Vector2i) -> bool:
	return world.in_bounds(t.x, t.y) and world.height[world.index(t.x, t.y)] < world.water_level + 0.2


func _is_road(t: Vector2i) -> bool:
	for id in world.structures:
		var st: Structure = world.structures[id]
		if st.tile == t and ViewCatalog.is_road(st.type):
			return true
	return false


## Walking height at a world position: terrain, or a bridge deck.
func walk_height(x: float, z: float, ground: float) -> float:
	if bridge_decks.is_empty():
		return ground
	var t := Vector2i(int(x / World.TILE_SIZE), int(z / World.TILE_SIZE))
	if bridge_decks.has(t):
		return maxf(ground, float(bridge_decks[t]))
	return ground


func _near_water(st: Structure) -> bool:
	for y in range(st.tile.y - 3, st.tile.y + st.footprint.y + 3):
		for x in range(st.tile.x - 3, st.tile.x + st.footprint.x + 4):
			if world.in_bounds(x, y) and world.height[world.index(x, y)] < world.water_level:
				return true
	return false


func _build(st: Structure) -> Node3D:
	var node := Node3D.new()
	node.name = "S%d_%s" % [st.id, st.type]
	add_child(node)
	var xf := _structure_transform(st)
	node.transform = xf
	var kit: Dictionary
	var road := ViewCatalog.is_road(st.type)
	if road and _is_water(st.tile):
		var deck := world.water_level + 1.5
		var along_x := _is_road(st.tile + Vector2i(1, 0)) or _is_road(st.tile + Vector2i(-1, 0))
		kit = BuildingKit.bridge(along_x, deck - xf.origin.y, world.height_at(st.tile.x, st.tile.y) - xf.origin.y, st.variant_seed)
		bridge_decks[st.tile] = deck
		var bmi := MeshInstance3D.new()
		bmi.mesh = kit["mesh"]
		node.add_child(bmi)
		_anchors[st.id] = [PackedVector3Array(), PackedVector3Array()]
		return node
	elif road:
		var key := "%s|%d" % [st.type, st.variant_seed & 7]
		if not _road_cache.has(key):
			_road_cache[key] = BuildingKit.build(st.type, 3, st.variant_seed & 7)
		kit = _road_cache[key]
	else:
		var opts := {"near_water": _near_water(st) if st.type == "mill_bakery" else false, "ruin": st.state == Structure.State.RUIN}
		kit = BuildingKit.build(st.type, st.stage, st.variant_seed, opts)
	var mesh: ArrayMesh = kit["mesh"]
	if HUG.has(st.type) and not road:
		mesh = _drape(mesh, xf)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	mi.gi_mode = GeometryInstance3D.GI_MODE_STATIC
	if road:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = 90.0
	node.add_child(mi)
	var wl := PackedVector3Array()
	for p in (kit["lights"] as PackedVector3Array):
		wl.append(xf * p)
	var wg := PackedVector3Array()
	for p in (kit["glows"] as PackedVector3Array):
		wg.append(xf * p)
	_anchors[st.id] = [wl, wg]
	if smoke_enabled and st.stage >= 3:
		for p in (kit["smoke"] as PackedVector3Array):
			node.add_child(_make_smoke(p, st.variant_seed))
	for s in (kit["spinners"] as Array):
		var sp := MeshInstance3D.new()
		sp.mesh = s["mesh"]
		sp.position = s["pos"]
		node.add_child(sp)
		_spinners.append({"node": sp, "axis": s["axis"], "speed": s["speed"]})
	return node


## Offsets every vertex so the mesh follows the terrain under it.
func _drape(mesh: ArrayMesh, xf: Transform3D) -> ArrayMesh:
	var out := ArrayMesh.new()
	var base := xf.origin.y
	for si in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(si)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for i in verts.size():
			var wp := xf * verts[i]
			verts[i].y += terrain.height_at(wp.x, wp.z) - base
		arrays[Mesh.ARRAY_VERTEX] = verts
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		out.surface_set_material(si, mesh.surface_get_material(si))
		out.surface_set_name(si, mesh.surface_get_name(si))
	return out


func _smoke_resources() -> void:
	if _smoke_mat != null:
		return
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 1))
	grad.set_color(1, Color(1, 1, 1, 0))
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(0.5, 0.0)
	tex.width = 64
	tex.height = 64
	_smoke_mat = StandardMaterial3D.new()
	_smoke_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_smoke_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_smoke_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	_smoke_mat.vertex_color_use_as_albedo = true
	_smoke_mat.albedo_texture = tex
	_smoke_mat.albedo_color = smoke_tint
	_smoke_mat.proximity_fade_enabled = true
	_smoke_mat.proximity_fade_distance = 1.0
	_smoke_mesh = QuadMesh.new()
	_smoke_mesh.size = Vector2(1.0, 1.0)
	_smoke_mesh.material = _smoke_mat
	_smoke_process = ParticleProcessMaterial.new()
	_smoke_process.direction = Vector3(0, 1, 0)
	_smoke_process.spread = 12.0
	_smoke_process.initial_velocity_min = 0.5
	_smoke_process.initial_velocity_max = 0.9
	_smoke_process.gravity = Vector3(0.35, 0.12, 0.15)
	_smoke_process.damping_min = 0.05
	_smoke_process.damping_max = 0.15
	_smoke_process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	_smoke_process.emission_sphere_radius = 0.12
	_smoke_process.angle_min = 0.0
	_smoke_process.angle_max = 360.0
	_smoke_process.scale_min = 0.5
	_smoke_process.scale_max = 0.8
	var sc := Curve.new()
	sc.add_point(Vector2(0, 0.45))
	sc.add_point(Vector2(1, 3.2))
	var sct := CurveTexture.new()
	sct.curve = sc
	_smoke_process.scale_curve = sct
	var cg := Gradient.new()
	cg.set_color(0, Color(0.75, 0.75, 0.75, 0.0))
	cg.add_point(0.12, Color(0.82, 0.82, 0.82, 0.42))
	cg.add_point(0.6, Color(0.88, 0.88, 0.9, 0.22))
	cg.set_color(cg.get_point_count() - 1, Color(0.92, 0.92, 0.95, 0.0))
	var cgt := GradientTexture1D.new()
	cgt.gradient = cg
	_smoke_process.color_ramp = cgt


func _make_smoke(p: Vector3, seed_i: int) -> GPUParticles3D:
	_smoke_resources()
	var ps := GPUParticles3D.new()
	ps.position = p
	ps.amount = 22
	ps.lifetime = 7.0
	ps.preprocess = 7.0
	ps.randomness = 0.4
	ps.process_material = _smoke_process
	ps.draw_pass_1 = _smoke_mesh
	ps.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ps.visibility_aabb = AABB(Vector3(-6, -1, -6), Vector3(16, 16, 16))
	ps.seed = seed_i & 0x7fffffff
	ps.use_fixed_seed = false
	return ps


func set_smoke_tint(c: Color) -> void:
	smoke_tint = c
	if _smoke_mat != null:
		_smoke_mat.albedo_color = c


func animate(delta: float) -> void:
	for s in _spinners:
		var n: Node3D = s["node"]
		if is_instance_valid(n):
			n.rotate_object_local(s["axis"], float(s["speed"]) * delta)
