extends TestCase
## VIEW: bridges render as bridges (graphics.md §6): crossing axis from the
## neighbours, one continuous deck per bridge at the walking height villagers
## use, end pieces only at the banks, construction stages, merging; and every
## catalog id has a builder of its own (no house fallback).

const AREAS := ["view"]
const T := World.TILE_SIZE


func _verts(m: Mesh) -> int:
	var n := 0
	for s in m.get_surface_count():
		n += m.surface_get_array_len(s)
	return n


## 16x16 valley, land at 3 m; a river four tiles wide (x or z 6..9, bed 1 m,
## surface 2 m) running north-south (`vertical`) or east-west.
func _river_world(vertical: bool) -> World:
	var w := World.new()
	w.size = 16
	w.seed = 3
	w.water_level = 2.0
	w.height.resize(256)
	w.height.fill(3.0)
	w.ground.resize(256)
	w.fertility.resize(256)
	w.water_surface.resize(256)
	for a in range(6, 10):
		for b in 16:
			var i := w.index(a, b) if vertical else w.index(b, a)
			w.ground[i] = World.Ground.WATER
			w.height[i] = 1.0
			w.water_surface[i] = 2.0
	return w


func _bridge(w: World, tile: Vector2i, rotation: int, stage := 3, type := "bridge") -> Structure:
	var s := Structure.new()
	s.id = w.new_id()
	s.type = type
	s.tile = tile
	s.footprint = Vector2i.ONE
	s.rotation = rotation
	s.stage = stage
	s.state = Structure.State.DONE if stage >= 3 else Structure.State.BUILDING
	s.progress = 1.0 if stage >= 3 else 0.3
	s.variant_seed = 100 + tile.x * 16 + tile.y
	w.structures[s.id] = s
	w.structures_revision += 1
	return s


func _layer(w: World) -> Array:
	var t := ValleyTerrain.new()
	t.build(w)
	var b := ValleyBuildings.new()
	b.setup(w, t)
	return [b, t]


func _free(pair: Array) -> void:
	(pair[0] as Node).free()
	(pair[1] as Node).free()


func _mesh_aabb(b: ValleyBuildings, id: int) -> AABB:
	var parts: Dictionary = b._parts.get(id, {})
	if not parts.is_empty():
		return ((parts["mesh"] as Array)[0][0] as Mesh).get_aabb()
	return (b._meshes[id] as MeshInstance3D).mesh.get_aabb()


# --- catalog coverage ------------------------------------------------------------

func test_every_catalog_id_has_its_own_builder() -> void:
	for id in ViewCatalog.ids():
		if ViewCatalog.awaits_model(id):
			continue   # landmarks, later updates: the placeholder at their footprint
		var model := ViewCatalog.model_id(id)
		assert_true(BuildingKit.BUILDERS.has(model), "%s has a builder in BuildingKit.BUILDERS" % id)
		assert_eq(ViewCatalog.size_of(model), ViewCatalog.size_of(id), "%s stand-in has its footprint" % id)
		for stage in 4:
			var r := BuildingKit.build(model, stage, 77 + stage)
			assert_false(bool(r.get("placeholder", true)), "%s stage %d is not the placeholder" % [id, stage])


func test_unknown_type_is_a_neutral_placeholder() -> void:
	var r := BuildingKit.build("no_such_building_for_tests", 3, 1)
	assert_true(bool(r["placeholder"]), "flagged as placeholder")
	assert_true(_verts(r["mesh"]) > 0, "something visible")
	assert_eq((r["smoke"] as PackedVector3Array).size(), 0, "no chimney smoke")
	assert_eq((r["lights"] as PackedVector3Array).size(), 0, "no windows")
	assert_true(_verts(r["mesh"]) < _verts(BuildingKit.build("cottage", 3, 1)["mesh"]) / 4, "far simpler than a house")


func test_bridge_kit_is_a_bridge_in_every_stage() -> void:
	var n: Array[int] = []
	for stage in 4:
		var r := BuildingKit.build("bridge", stage, 5)
		assert_eq((r["smoke"] as PackedVector3Array).size(), 0, "no chimney smoke (stage %d)" % stage)
		assert_eq((r["lights"] as PackedVector3Array).size(), 0, "no window lights (stage %d)" % stage)
		assert_true(_verts(r["mesh"]) > 0, "stage %d has geometry" % stage)
		n.append(_verts(r["mesh"]))
	assert_true(n[0] < n[3] and n[1] < n[2] and n[1] < n[3], "the bridge grows with the stages: %s" % [n])
	var done := BuildingKit.build("bridge", 3, 5)
	assert_true(float(done["height"]) >= BuildingKit.BRIDGE_CLEARANCE + 0.6, "parapets above the deck")
	var keys: Array[String] = []
	var m: ArrayMesh = done["mesh"]
	for si in m.get_surface_count():
		keys.append(str(m.surface_get_name(si)))
	assert_false(keys.has("roof") or keys.has("glass") or keys.has("plaster"), "no roofs, windows or plaster: %s" % [keys])


# --- valley bridges ----------------------------------------------------------------

func test_bridge_crossing_axis_follows_the_banks() -> void:
	for vertical in [true, false]:
		var w := _river_world(vertical)
		var ids: Array[int] = []
		for k in range(6, 10):
			# Deliberately the "wrong" rotation: the banks decide the axis.
			var tile := Vector2i(k, 8) if vertical else Vector2i(8, k)
			ids.append(_bridge(w, tile, 1 if vertical else 0).id)
		var pair := _layer(w)
		var b: ValleyBuildings = pair[0]
		for id in ids:
			assert_eq(bool(b._bridge_ctx[id]["along_x"]), vertical, "crossing runs across the river (vertical river %s)" % vertical)
		_free(pair)
	# A tile with no bank or bridge around keeps its rotation.
	var w2 := _river_world(true)
	var lone := _bridge(w2, Vector2i(7, 3), 1)
	var p2 := _layer(w2)
	assert_false(bool((p2[0] as ValleyBuildings)._bridge_ctx[lone.id]["along_x"]), "rotation 1 = north-south")
	_free(p2)


func test_bridge_deck_is_continuous_with_end_pieces_only_at_the_banks() -> void:
	var w := _river_world(true)
	# The surface falls a little across the crossing: one deck for all.
	w.water_surface[w.index(9, 8)] = 2.4
	var tiles := [Vector2i(6, 8), Vector2i(7, 8), Vector2i(8, 8), Vector2i(9, 8)]
	var ids: Array[int] = []
	for t in tiles:
		ids.append(_bridge(w, t, 0).id)
	var pair := _layer(w)
	var b: ValleyBuildings = pair[0]
	var deck := 2.4 + BuildingKit.BRIDGE_CLEARANCE
	for i in ids.size():
		var t: Vector2i = tiles[i]
		assert_near(float(b.bridge_decks[t]), deck, 0.01, "one deck height across the bridge (%s)" % t)
		assert_near(float(b._bridge_ctx[ids[i]]["deck"]), deck, 0.01, "kit deck matches bridge_decks")
		var sides: Array = b._bridge_ctx[ids[i]]["sides"]
		assert_eq(int(sides[2]), BuildingKit.SIDE_WATER, "river downstream")
		assert_eq(int(sides[3]), BuildingKit.SIDE_WATER, "river upstream")
	assert_eq(int((b._bridge_ctx[ids[0]]["sides"] as Array)[1]), BuildingKit.SIDE_LAND, "west end on the bank")
	assert_eq(int((b._bridge_ctx[ids[3]]["sides"] as Array)[0]), BuildingKit.SIDE_LAND, "east end on the bank")
	assert_eq(int((b._bridge_ctx[ids[1]]["sides"] as Array)[0]), BuildingKit.SIDE_BRIDGE, "middle joins its neighbours")
	assert_eq(int((b._bridge_ctx[ids[1]]["sides"] as Array)[1]), BuildingKit.SIDE_BRIDGE, "middle joins its neighbours")
	# Geometry: middle bays stay inside their tile along the crossing (no ramps
	# or end pieces), the end tiles reach onto the banks.
	for i in [1, 2]:
		var bb := _mesh_aabb(b, ids[i])
		var local := bb   # merged parts keep the tile's own mesh
		assert_true(local.position.x > -0.3 and local.end.x < T + 0.3, "no end piece in the middle (%s)" % local)
	assert_true(_mesh_aabb(b, ids[0]).position.x < -1.0, "west end piece reaches onto the bank")
	assert_true(_mesh_aabb(b, ids[3]).end.x > T + 1.0, "east end piece reaches onto the bank")
	# Only one pier per shared edge.
	assert_false(bool(b._bridge_ctx[ids[0]]["pier_hi"]), "the next bay draws the shared pier")
	_free(pair)


func test_villagers_walk_over_the_deck_and_ramps() -> void:
	var w := _river_world(true)
	for k in range(6, 10):
		_bridge(w, Vector2i(k, 8), 0)
	var pair := _layer(w)
	var b: ValleyBuildings = pair[0]
	var t: ValleyTerrain = pair[1]
	var deck := float(b.bridge_decks[Vector2i(7, 8)])
	var z := 8.5 * T
	var x := 7.5 * T
	assert_near(b.walk_height(x, z, t.height_at(x, z)), deck, 0.001, "on the deck")
	# West bank tile (5, 8): the ramp falls from the deck to the ground.
	var edge := 6.0 * T
	var near_h := b.walk_height(edge - 0.1, z, t.height_at(edge - 0.1, z))
	var mid_h := b.walk_height(edge - 0.8, z, t.height_at(edge - 0.8, z))
	var far_x := edge - BuildingKit.BRIDGE_RAMP - 0.1
	assert_true(near_h > mid_h and mid_h > t.height_at(edge - 0.8, z), "ramp slopes down to the bank (%.2f %.2f)" % [near_h, mid_h])
	assert_near(near_h, deck, 0.2, "the ramp starts at the deck")
	assert_near(b.walk_height(far_x, z, t.height_at(far_x, z)), t.height_at(far_x, z), 0.001, "past the ramp: ground")
	assert_near(b.walk_height(3.5 * T, 3.5 * T, 1.23), 1.23, 0.0001, "elsewhere: ground")
	_free(pair)


func test_bridge_stages_and_growth() -> void:
	var w := _river_world(true)
	var a := _bridge(w, Vector2i(6, 8), 0, 0)
	var pair := _layer(w)
	var b: ValleyBuildings = pair[0]
	assert_near(float(b.bridge_decks[a.tile]), 2.0 + float(BuildingKit.BRIDGE_WALK[0]), 0.001, "stage 0: plank walkway")
	assert_false(b._parts.has(a.id), "a site draws itself")
	assert_eq(int((b._bridge_ctx[a.id]["sides"] as Array)[0]), BuildingKit.SIDE_WATER, "open end towards the river")
	assert_true(bool(b._bridge_ctx[a.id]["along_x"]), "grows away from the bank")
	var site_node := b.node_for(a.id)
	a.stage = 2
	b.sync()
	assert_true(float(b.bridge_decks[a.tile]) > 3.0, "stage 2: the deck is walkable")
	# The next tile joins: the first tile is rebuilt with an open joint.
	a.stage = 3
	a.state = Structure.State.DONE
	var c := _bridge(w, Vector2i(7, 8), 0)
	b.sync()
	while b.process_merge(-1.0):
		pass
	assert_true(b.node_for(a.id) != site_node, "rebuilt when finished and joined")
	assert_eq(int((b._bridge_ctx[a.id]["sides"] as Array)[0]), BuildingKit.SIDE_BRIDGE, "joined to the new tile")
	assert_true(b._parts.has(a.id) and b._parts.has(c.id), "finished bridges merge into the blocks")
	# One colour variation along the bridge, and the highlight reaches it.
	var pa := Vector2i((int(b._slots[a.id]) % ValleyBuildings.STATE_W) * 2, int(b._slots[a.id]) / ValleyBuildings.STATE_W)
	var pc := Vector2i((int(b._slots[c.id]) % ValleyBuildings.STATE_W) * 2, int(b._slots[c.id]) / ValleyBuildings.STATE_W)
	assert_near(b._state_img.get_pixelv(pa).b, b._state_img.get_pixelv(pc).b, 0.001, "shared colour origin")
	b.set_highlight(c.id, 0.5)
	assert_near(b._state_img.get_pixelv(pc).g, 0.5, 0.001, "hover glow on a merged bridge")
	# No windows or smoke at night.
	b.update_occupancy(22.0)
	assert_eq((b._anchors[a.id][0] as PackedVector3Array).size(), 0, "no window lights")
	assert_eq(b.node_for(a.id).find_children("*", "GPUParticles3D", true, false).size(), 0, "no chimney smoke")
	_free(pair)


func test_road_over_water_uses_the_same_bridge() -> void:
	var w := _river_world(true)
	var r := _bridge(w, Vector2i(6, 8), 0, 3, "road_dirt")
	var k := _bridge(w, Vector2i(7, 8), 0, 3, "bridge")
	var pair := _layer(w)
	var b: ValleyBuildings = pair[0]
	assert_true(b._bridge_ctx.has(r.id), "a road over water is drawn as a bridge")
	assert_near(float(b.bridge_decks[r.tile]), float(b.bridge_decks[k.tile]), 0.001, "road and bridge tiles share the deck")
	assert_eq(int((b._bridge_ctx[k.id]["sides"] as Array)[1]), BuildingKit.SIDE_BRIDGE, "and join")
	# Removing the bridge clears its deck.
	w.structures.erase(k.id)
	w.structures_revision += 1
	b.sync()
	assert_false(b.bridge_decks.has(k.tile), "deck gone with the bridge")
	_free(pair)


func test_player_shapes_stay_bridges() -> void:
	# Two rows side by side: one wider deck, no parapet between the rows, end
	# pieces only at the banks.
	var w := _river_world(true)
	var rows: Array[Structure] = []
	for y in [8, 9]:
		for x in range(6, 10):
			rows.append(_bridge(w, Vector2i(x, y), 1))
	var pair := _layer(w)
	var b: ValleyBuildings = pair[0]
	for s in rows:
		var ctx: Dictionary = b._bridge_ctx[s.id]
		assert_true(bool(ctx["along_x"]), "both rows cross the river (%s)" % s.tile)
		var sides: Array = ctx["sides"]
		var inner := 2 if s.tile.y == 8 else 3
		assert_eq(int(sides[inner]), BuildingKit.SIDE_BRIDGE, "rows join into one deck (%s)" % s.tile)
		assert_near(float(b.bridge_decks[s.tile]), float(b.bridge_decks[rows[0].tile]), 0.001, "one deck height")
		if s.tile.x == 7 or s.tile.x == 8:
			var bb := _mesh_aabb(b, s.id)
			assert_true(bb.position.x > -0.3 and bb.end.x < T + 0.3, "no end pieces mid-river (%s)" % s.tile)
	_free(pair)
	# An L: still bridge tiles, one deck, every tile drawn.
	var w2 := _river_world(true)
	var l: Array[Structure] = [_bridge(w2, Vector2i(6, 8), 0), _bridge(w2, Vector2i(7, 8), 0), _bridge(w2, Vector2i(7, 9), 0), _bridge(w2, Vector2i(7, 10), 0)]
	var p2 := _layer(w2)
	var b2: ValleyBuildings = p2[0]
	for s in l:
		assert_true(b2._parts.has(s.id), "L tile %s drawn and merged" % s.tile)
		assert_near(float(b2.bridge_decks[s.tile]), float(b2.bridge_decks[l[0].tile]), 0.001, "one deck along the L")
	assert_false(bool(b2._bridge_ctx[l[3].id]["along_x"]), "the leg runs along its own neighbours")
	_free(p2)
