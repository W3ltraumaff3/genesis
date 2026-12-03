extends TestCase
## VIEW: the demo world is a valid contract world and the terrain builds
## consistent chunk meshes and data textures from it (headless, no GPU).

const AREAS := ["view"]

static var _demo: DemoWorld


func _world() -> World:
	if _demo == null:
		_demo = DemoWorld.create(7)
	return _demo.world


func test_demo_world_contract_arrays() -> void:
	var w := _world()
	var n := w.size * w.size
	assert_eq(w.height.size(), n, "height")
	assert_eq(w.ground.size(), n, "ground")
	assert_eq(w.fertility.size(), n, "fertility")
	assert_eq(w.tree_tiles.size(), w.tree_kinds.size(), "tree kinds match tiles")
	assert_true(w.tree_tiles.size() > 500, "has forests")
	assert_true(w.rock_tiles.size() > 20, "has rocks")
	var water := 0
	for g in w.ground:
		if g == World.Ground.WATER:
			water += 1
	assert_true(water > 200, "has a river and a pond (%d water tiles)" % water)
	for k in w.tree_kinds:
		assert_true(k <= 3, "tree kind in range")


func test_demo_village_structures_valid() -> void:
	var w := _world()
	assert_true(w.structures.size() >= 15, "village has structures")
	var occupied: Dictionary = {}
	var stages: Dictionary = {}
	var catalog := ViewCatalog.ids()
	for id in w.structures:
		var st: Structure = w.structures[id]
		assert_has(catalog, st.type, "type in catalog")
		stages[st.stage] = true
		for y in range(st.tile.y, st.tile.y + st.footprint.y):
			for x in range(st.tile.x, st.tile.x + st.footprint.x):
				assert_true(w.in_bounds(x, y), "%s in bounds" % st.type)
				var k := Vector2i(x, y)
				assert_false(occupied.has(k), "no overlapping footprints at %s" % k)
				occupied[k] = true
	for s in [0, 1, 2, 3]:
		assert_true(stages.has(s), "construction stage %d present" % s)


func test_demo_people_and_step() -> void:
	var w := _world()
	assert_eq(w.people.size(), 30, "30 villagers")
	var walkers := 0
	for id in w.people:
		var p: Person = w.people[id]
		assert_true(w.in_bounds(int(p.pos.x), int(p.pos.y)), "person in bounds")
		if p.anim == "walk" or p.anim == "carry":
			walkers += 1
	assert_true(walkers >= 5, "some villagers walk")
	var before := {}
	for id in w.people:
		before[id] = (w.people[id] as Person).pos
	for i in 20:
		_demo.step(true)
	var moved := 0
	for id in w.people:
		if (w.people[id] as Person).pos != before[id]:
			moved += 1
	assert_true(moved >= 5, "people move when stepped (%d)" % moved)
	assert_true(w.tick > 600, "clock advances")


func test_terrain_grid_and_chunks() -> void:
	var w := _world()
	var t := ValleyTerrain.new()
	t.build(w)
	assert_eq(t.n, (w.size - 1) * t.sub + 1, "grid size")
	# The smooth grid passes through the tile heights at tile centres.
	for p in [Vector2i(10, 10), Vector2i(90, 100), Vector2i(150, 40)]:
		var h := t.height_at(p.x * 2.0 + 1.0, p.y * 2.0 + 1.0)
		assert_near(h, w.height_at(p.x, p.y), 0.001, "height at tile %s" % p)
	var chunks := 0
	var lod0_verts := -1
	for c in t.get_children():
		if c is MeshInstance3D and str(c.name).begins_with("Chunk_0_0_L0"):
			lod0_verts = (c as MeshInstance3D).mesh.surface_get_array_len(0)
		if c is MeshInstance3D and str(c.name).begins_with("Chunk_"):
			chunks += 1
	var per_side := ceili(float(t.n - 1) / float(ValleyTerrain.CHUNK_TILES * t.sub))
	assert_eq(chunks, per_side * per_side * 2, "two LODs per chunk")
	var cells := ValleyTerrain.CHUNK_TILES * t.sub
	var grid_verts := (cells + 1) * (cells + 1)
	assert_eq(lod0_verts, grid_verts + 4 * (cells + 1), "LOD0 chunk = grid + skirts")
	assert_eq(t.splat0.get_width(), w.size, "splat size")
	assert_eq(t.foliage.get_width(), w.size, "foliage size")
	assert_true(t.ring_points.size() > 1000, "horizon ring")
	t.free()
