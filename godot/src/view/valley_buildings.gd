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
## Night window light per structure id (0 dark .. 1 lit), see update_occupancy.
var lit_state: Dictionary = {}
var show_banners := true
var _meshes: Dictionary = {}    ## id -> MeshInstance3D (main mesh)
var _banners: Dictionary = {}   ## id -> {node, fill: MeshInstance3D}
var _banner_mat: StandardMaterial3D
var _pending := false
## Script time per frame for structure rebuilds after the first build (ms).
const SYNC_BUDGET_MS := 6.0
## Services that keep their lights on in the evening when finished.
const EVENING_LIT := ["tavern", "chapel", "town_hall", "healer", "shrine"]


func setup(w: World, t: ValleyTerrain) -> void:
	world = w
	terrain = t
	sync()


static func signature(st: Structure) -> String:
	return "%s|%d|%d|%d|%d,%d|%d" % [st.type, st.stage, st.state, st.variant_seed, st.tile.x, st.tile.y, st.rotation]


## Brings the nodes in line with world.structures. `budget_ms` >= 0 spreads
## rebuilds over frames: at least one structure, then only while the budget
## lasts; the rest waits for sync_pending() on the next frames (a stage
## change appearing a frame later is invisible, a 60 ms frame is not).
func sync(budget_ms := -1.0) -> void:
	var t0 := Time.get_ticks_usec()
	var built := 0
	_pending = false
	var seen: Dictionary = {}
	for id in world.structures:
		var st: Structure = world.structures[id]
		seen[id] = true
		var sig := signature(st)
		if _sigs.get(id, "") == sig:
			continue
		if budget_ms >= 0.0 and built > 0 and float(Time.get_ticks_usec() - t0) / 1000.0 >= budget_ms:
			_pending = true
			continue
		built += 1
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
			_meshes.erase(id)
			if _banners.has(id):
				(_banners[id]["node"] as Node).queue_free()
				_banners.erase(id)
	_spinners = _spinners.filter(func(s: Dictionary) -> bool: return is_instance_valid(s["node"]))
	_rebuild_light_lists()


## Continues a budgeted sync(); true while structures were still waiting.
func sync_pending(budget_ms: float) -> bool:
	if not _pending:
		return false
	sync(budget_ms)
	return true


## Drops every structure node and rebuilds them (e.g. smoke toggled).
func rebuild_all() -> void:
	for id in _nodes:
		(_nodes[id] as Node3D).queue_free()
	_nodes.clear()
	_sigs.clear()
	_anchors.clear()
	_spinners.clear()
	bridge_decks.clear()
	_meshes.clear()
	_banners.clear()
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
	return world.in_bounds(t.x, t.y) and terrain.surface[world.index(t.x, t.y)] > 0.0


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
			if world.in_bounds(x, y) and terrain.surface[world.index(x, y)] > 0.0:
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
		var deck := maxf(terrain.surface[world.index(st.tile.x, st.tile.y)], world.water_level) + 1.5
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
		var fenced := (st.type == "farm_field" or st.type == "garden") and ViewModels.has("fence")
		var opts := {"near_water": _near_water(st) if st.type == "mill_bakery" else false, "ruin": st.state == Structure.State.RUIN,
			"no_fence": fenced and st.stage >= 1}
		var model := _model_for(st)
		if model != "":
			kit = _model_kit(st, model)
		else:
			kit = BuildingKit.build(st.type, st.stage, st.variant_seed, opts)
		if fenced and st.stage >= 1:
			_add_model_fence(st, node, xf)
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
	_meshes[st.id] = mi
	mi.set_instance_shader_parameter("lit", float(lit_state.get(st.id, 1.0)))
	if show_banners and st.state == Structure.State.BUILDING and not road:
		_add_banner(st, node, kit)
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



func _rebuild_light_lists() -> void:
	lights = PackedVector3Array()
	glows = PackedVector3Array()
	for id in _anchors:
		if float(lit_state.get(id, 1.0)) > 0.5:
			lights.append_array(_anchors[id][0])
		glows.append_array(_anchors[id][1])


## Which windows glow at night: homes with someone awake inside or at home,
## workplaces with people working, evening services (tavern, chapel ...).
## Lanterns and forges always glow. Call every second or so.
func update_occupancy(hour: float) -> void:
	var home_awake: Dictionary = {}   ## structure id -> awake residents
	var home_any: Dictionary = {}     ## structure id -> living residents
	var busy: Dictionary = {}         ## structure id -> people inside / working
	for hid in world.households:
		var hh: Household = world.households[hid]
		if hh.home_id == 0:
			continue
		for pid in hh.member_ids:
			var p: Person = world.people.get(pid)
			if p == null or not p.alive:
				continue
			home_any[hh.home_id] = int(home_any.get(hh.home_id, 0)) + 1
			if p.anim != "sleep":
				home_awake[hh.home_id] = int(home_awake.get(hh.home_id, 0)) + 1
	for pid in world.people:
		var p: Person = world.people[pid]
		if not p.alive:
			continue
		var inside: Variant = p.get("inside")
		if inside is int and int(inside) != 0:
			busy[int(inside)] = int(busy.get(int(inside), 0)) + 1
	var late := hour >= 23.0 or hour < 5.0
	var changed := false
	for id in world.structures:
		var st: Structure = world.structures[id]
		var v := 0.0
		if st.stage >= 3:
			var cat := ViewCatalog.category_of(st.type)
			if cat == "homes":
				v = 1.0 if (home_awake.has(id) or (home_any.has(id) and not late)) else 0.0
			elif EVENING_LIT.has(st.type):
				v = 1.0 if (not late or busy.has(id)) else 0.0
			else:
				v = 1.0 if busy.has(id) else 0.0
		if absf(float(lit_state.get(id, -1.0)) - v) > 0.01:
			lit_state[id] = v
			changed = true
			var mi: MeshInstance3D = _meshes.get(id)
			if mi != null and is_instance_valid(mi):
				mi.set_instance_shader_parameter("lit", v)
	if changed:
		_rebuild_light_lists()
	_update_banners()


## Hover / selection glow on a structure (0 off .. 1 full).
func set_highlight(id: int, v: float) -> void:
	var mi: MeshInstance3D = _meshes.get(id)
	if mi != null and is_instance_valid(mi):
		mi.set_instance_shader_parameter("highlight", v)


# --- construction banners -----------------------------------------------------

func _add_banner(st: Structure, node: Node3D, kit: Dictionary) -> void:
	if _banner_mat == null:
		_banner_mat = StandardMaterial3D.new()
		_banner_mat.vertex_color_use_as_albedo = true
		_banner_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_banner_mat.roughness = 0.9
	var size := ViewCatalog.size_of(st.type)
	var root := Node3D.new()
	root.name = "Banner"
	# Front-left corner of the plot, a little taller than the site.
	root.position = Vector3(0.25, 0.0, float(size.y) * World.TILE_SIZE - 0.25)
	node.add_child(root)
	var b := MeshBuilder.new()
	var pole_h := 3.2
	b.cylinder("p", Vector3(0, -0.3, 0), 0.05, 0.04, pole_h + 0.3, 6, Color(0.45, 0.32, 0.2))
	b.blob("p", Vector3(0, pole_h + 0.02, 0), Vector3(0.08, 0.08, 0.08), Color(0.95, 0.78, 0.3))
	# Flag background (pale) - the fill grows over it with progress.
	b.quad_uv("p", Vector3(0.05, pole_h - 0.05, 0), Vector3(1.05, pole_h - 0.15, 0), Vector3(1.05, pole_h - 0.65, 0), Vector3(0.05, pole_h - 0.55, 0),
			Vector2.ZERO, Vector2(1, 0), Vector2(1, 1), Vector2(0, 1), Color(0.92, 0.88, 0.78))
	var pole := MeshInstance3D.new()
	pole.mesh = b.commit({"p": _banner_mat})
	root.add_child(pole)
	var fb := MeshBuilder.new()
	fb.quad_uv("p", Vector3(0.0, pole_h - 0.05, 0.01), Vector3(1.0, pole_h - 0.15, 0.01), Vector3(1.0, pole_h - 0.65, 0.01), Vector3(0.0, pole_h - 0.55, 0.01),
			Vector2.ZERO, Vector2(1, 0), Vector2(1, 1), Vector2(0, 1), Color(0.85, 0.6, 0.15))
	var fill := MeshInstance3D.new()
	fill.mesh = fb.commit({"p": _banner_mat})
	fill.position = Vector3(0.05, 0, 0)
	root.add_child(fill)
	_banners[st.id] = {"node": root, "fill": fill}
	_set_fill(fill, st.progress)


func _set_fill(fill: MeshInstance3D, progress: float) -> void:
	fill.scale = Vector3(clampf(progress, 0.02, 1.0), 1, 1)


func _update_banners() -> void:
	for id in _banners.keys():
		if not is_instance_valid(_banners[id]["node"]):
			_banners.erase(id)
	for id in _banners:
		var st: Structure = world.structures.get(id)
		if st == null:
			continue
		var fill: MeshInstance3D = _banners[id]["fill"]
		if is_instance_valid(fill):
			_set_fill(fill, st.progress)
		var node: Node3D = _banners[id]["node"]
		if is_instance_valid(node):
			node.visible = show_banners



# --- ASSETS models -----------------------------------------------------------------

## Finished decorations drawn with an ASSETS model instead of the kit.
const MODEL_TYPES := {"bench": "bench", "lantern": "lantern_post"}


func _model_for(st: Structure) -> String:
	if st.stage < 3 or not MODEL_TYPES.has(st.type):
		return ""
	var m: String = MODEL_TYPES[st.type]
	return m if ViewModels.has(m) else ""


## A kit-like result for a model structure (mesh + anchors).
func _model_kit(st: Structure, model: String) -> Dictionary:
	var info := ViewModels.get_model(model)
	var size := ViewCatalog.size_of(st.type)
	var c := Vector3(float(size.x), 0.0, float(size.y))
	var xf := Transform3D(Basis.IDENTITY, c) * (info["xform"] as Transform3D)
	var mesh := ArrayMesh.new()
	var src: Mesh = info["mesh"]
	for si in src.get_surface_count():
		var arrays := src.surface_get_arrays(si)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for i in verts.size():
			verts[i] = xf * verts[i]
		arrays[Mesh.ARRAY_VERTEX] = verts
		var norms: Variant = arrays[Mesh.ARRAY_NORMAL]
		if norms is PackedVector3Array:
			var nn: PackedVector3Array = norms
			for i in nn.size():
				nn[i] = (xf.basis * nn[i]).normalized()
			arrays[Mesh.ARRAY_NORMAL] = nn
		arrays[Mesh.ARRAY_TANGENT] = null
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(si, src.surface_get_material(si))
	var glows := PackedVector3Array()
	if model == "lantern_post":
		glows.append(c + Vector3(0, float((info["size"] as Vector3).y) * 0.85, 0))
	return {"mesh": mesh, "lights": PackedVector3Array(), "glows": glows, "smoke": PackedVector3Array(), "spinners": [], "height": float((info["size"] as Vector3).y)}


## Fence segments (ASSETS model) around a field or garden, gate at the front.
func _add_model_fence(st: Structure, node: Node3D, xf: Transform3D) -> void:
	var size := ViewCatalog.size_of(st.type)
	var w := float(size.x) * World.TILE_SIZE
	var d := float(size.y) * World.TILE_SIZE
	var inset := 0.15
	var info := ViewModels.get_model("fence")
	var seg_len: float = (info["size"] as Vector3).x
	var sides := [[Vector3(inset, 0, inset), Vector3(w - inset, 0, inset), false], [Vector3(w - inset, 0, d - inset), Vector3(inset, 0, d - inset), true],
		[Vector3(inset, 0, d - inset), Vector3(inset, 0, inset), false], [Vector3(w - inset, 0, inset), Vector3(w - inset, 0, d - inset), false]]
	var inv := xf.affine_inverse()
	for side in sides:
		var a: Vector3 = side[0]
		var e: Vector3 = side[1]
		var length := a.distance_to(e)
		var n := maxi(1, roundi(length / seg_len))
		var dir := (e - a) / length
		var yaw := atan2(-dir.z, dir.x)
		for i in n:
			if bool(side[2]) and i == n / 2:
				continue   # gate
			var mid := a + dir * (length * (float(i) + 0.5) / float(n))
			var wp := xf * mid
			mid.y = terrain.height_at(wp.x, wp.z) - xf.origin.y
			var stretch := (length / float(n)) / seg_len
			var place := Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3(stretch, 1, 1)), mid)
			var mi := ViewModels.instance("fence", place)
			if mi != null:
				node.add_child(mi)
