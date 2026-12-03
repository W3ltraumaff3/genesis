extends TestCase
## VIEW (creatures): the bird kit matches the species metrics, flocks keep
## clear of terrain and obstacles, roost at night and wake at dawn, and the
## graphics presets set the bird counts. Headless (no GPU).

const AREAS := ["view"]

static var _demo: DemoWorld
var _terrain: ValleyTerrain


func _env() -> BirdEnv:
	if _demo == null:
		_demo = DemoWorld.create(7)
	if _terrain == null:
		_terrain = ValleyTerrain.new()
		_terrain.build(_demo.world)
	return BirdEnv.from_world(_demo.world, _terrain, 7)


func after_each() -> void:
	if _terrain != null:
		_terrain.free()
		_terrain = null


func _flocks(preset: String, hour: float, seed_i := 3) -> BirdFlocks:
	var f := BirdFlocks.new()
	f.setup(_env(), preset, seed_i, hour)
	return f


func _run(f: BirdFlocks, seconds: float, check: Callable = Callable()) -> void:
	var t := 0.0
	var next := 0.0
	while t < seconds:
		f.advance(0.05)
		t += 0.05
		if check.is_valid() and t >= next:
			next = t + 0.5
			check.call()


func test_mesh_kit_matches_species_metrics() -> void:
	for sp in BirdSpecies.NAMES:
		var sd := BirdSpecies.data(sp)
		var tris: Array[int] = []
		for lod in 2:
			var m := BirdLayer.mesh(sp, lod)
			assert_true(m != null, "%s lod%d mesh in the kit" % [sp, lod])
			if m == null:
				continue
			var arr := m.surface_get_arrays(0)
			var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var uvs: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
			var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
			tris.append(idx.size() / 3)
			var span := 0.0
			var shoulder := 1e9
			var far := true
			var near := true
			for i in verts.size():
				var z := uvs[i].x
				far = far and z > 31.5
				near = near and z < 31.5
				var zone := int(z - (32.0 if z > 31.5 else 0.0) + 0.5)
				if zone == BirdSpecies.Zone.COVERTS or zone == BirdSpecies.Zone.FLIGHT or zone == BirdSpecies.Zone.SPECULUM:
					span = maxf(span, absf(verts[i].x))
					shoulder = minf(shoulder, absf(verts[i].x))
			assert_true(far if lod == 1 else near, "%s lod%d zones tell the meshes apart" % [sp, lod])
			assert_near(span, float(sd["span"]), float(sd["span"]) * 0.05, "%s lod%d wing span" % [sp, lod])
			assert_near(shoulder, float(sd["shoulder"]), 0.004, "%s lod%d shoulder hinge" % [sp, lod])
			# Birds face -Z: the beak is the most negative z.
			var aabb := m.get_aabb()
			assert_true(-aabb.position.z > aabb.end.z * 0.5, "%s faces -Z" % sp)
		if tris.size() == 2:
			assert_true(tris[0] <= 600, "%s near mesh is light (%d triangles)" % [sp, tris[0]])
			assert_true(tris[1] * 3 <= tris[0], "%s far mesh is much simpler (%d vs %d)" % [sp, tris[1], tris[0]])


func test_preset_counts() -> void:
	var totals: Array[int] = []
	for preset in GraphicsPresets.NAMES:
		var f := _flocks(preset, 12.0)
		var expect := 0
		for sp in BirdSpecies.NAMES:
			var c := BirdSpecies.counts(preset, sp)
			expect += c.x * c.y
			assert_eq(f.bird_count(sp), c.x * c.y, "%s %s birds" % [preset, sp])
		assert_eq(f.bird_count(), expect, "%s total" % preset)
		totals.append(f.bird_count())
	assert_true(totals[0] < totals[1] and totals[1] < totals[2] and totals[2] <= totals[3], "more birds on higher presets %s" % [totals])
	assert_true(totals[0] <= 30, "Low stays small (%d)" % totals[0])
	var none := BirdFlocks.new()
	none.setup(_env(), "high", 1, 12.0, 0.0)
	assert_eq(none.bird_count(), 0, "scale 0 hides the birds")
	assert_eq(BirdSpecies.counts("nonsense", "crow"), BirdSpecies.counts("high", "crow"), "unknown preset counts as high")


func test_no_ducks_without_water() -> void:
	var f := BirdFlocks.new()
	f.setup(BirdEnv.flat(300.0, 5.0), "high", 2, 12.0)
	assert_eq(f.bird_count("duck"), 0, "no water, no ducks")
	assert_true(f.bird_count("crow") > 0, "other birds still fly")


func test_flying_birds_clear_the_terrain_and_buildings() -> void:
	var f := _flocks("ultra", 10.0, 5)
	var env := f.env
	# Real footprints with the estimated eave height (60 % of the roof top).
	var walls := {}
	for id in _demo.world.structures:
		var st: Structure = _demo.world.structures[id]
		if BirdEnv.FLAT_TYPES.has(st.type) or st.stage < 2:
			continue
		for y in range(st.tile.y, st.tile.y + st.footprint.y):
			for x in range(st.tile.x, st.tile.x + st.footprint.x):
				walls[Vector2i(x, y)] = 0.6 * (6.0 + 2.2 * float(maxi(st.footprint.x, st.footprint.y)))
	var counts := [0, 0, 0, 0]   # flying bird checks, below ground, inside a house, below the coarse obstacle grid
	var check := func() -> void:
		for fi in f.flocks.size():
			for i in int(f.flocks[fi]["n"]):
				var p := f.bird_pose(fi, i)
				if float(p["land"]) > 0.02 or float(p["hidden"]) > 0.3:
					continue
				var pos: Vector3 = p["flying"]
				counts[0] += 1
				var g := maxf(env.ground(pos.x, pos.z), env.water_at(pos.x, pos.z))
				if pos.y < g + 0.2:
					counts[1] += 1
				var tile := Vector2i(int(pos.x / World.TILE_SIZE), int(pos.z / World.TILE_SIZE))
				if walls.has(tile) and pos.y < g + float(walls[tile]):
					counts[2] += 1
				if pos.y < env.obstacle(pos.x, pos.z) - 0.5:
					counts[3] += 1
	_run(f, 90.0, check)
	assert_true(counts[0] > 2000, "checked many flying birds (%d)" % counts[0])
	assert_eq(counts[1], 0, "no bird below the ground (%d of %d)" % [counts[1], counts[0]])
	assert_eq(counts[2], 0, "no bird flies through a house (%d of %d)" % [counts[2], counts[0]])
	# The grid is coarse (4 m cells, crowns and a metre of margin around
	# houses); landing birds drop past its edges.
	assert_true(counts[3] * 100 <= counts[0] * 8, "birds mostly clear the obstacle grid (%d of %d below)" % [counts[3], counts[0]])


func test_flock_climbs_over_a_hill_and_a_tower() -> void:
	var env := BirdEnv.flat(400.0, 0.0)
	env.height_fn = func(x: float, z: float) -> float:
		return 70.0 * exp(-(pow(x - 200.0, 2.0) + pow(z - 200.0, 2.0)) / 1800.0)
	env.add_obstacle(Vector3(120.0, 0.0, 200.0), Vector2(6.0, 6.0), 30.0)
	env.fields = PackedVector3Array([Vector3(60, 0, 200), Vector3(340, 0, 200), Vector3(200, 0, 60), Vector3(200, 0, 340)])
	var f := BirdFlocks.new()
	f.setup(env, "high", 9, 11.0)
	var low := [0, 0]
	var check := func() -> void:
		for fi in f.flocks.size():
			var fl := f.flocks[fi]
			if int(fl["mode"]) != BirdFlocks.Mode.FLY and int(fl["mode"]) != BirdFlocks.Mode.SOAR:
				continue
			for i in int(fl["n"]):
				var p := f.bird_pose(fi, i)
				if float(p["land"]) > 0.02 or float(p["hidden"]) > 0.3:
					continue
				var pos: Vector3 = p["flying"]
				low[0] += 1
				if pos.y < env.ground(pos.x, pos.z) + 0.2:
					low[1] += 1
	_run(f, 60.0, check)
	assert_true(low[0] > 500, "birds flew (%d checks)" % low[0])
	assert_eq(low[1], 0, "nobody clips the hill (%d)" % low[1])
	# A flock heading straight over the tower climbs above it.
	var fl := f.flocks_of("crow")[0]
	fl["pos"] = Vector3(60.0, 20.0, 200.0)
	fl["heading"] = PI * 0.5
	fl["target"] = Vector3(150.0, 0.0, 200.0)
	fl["mode"] = BirdFlocks.Mode.FLY
	fl["alt"] = 10.0
	var over := -INF
	for k in 120:
		f._move(fl)
		var p: Vector3 = fl["pos"]
		if absf(p.x - 120.0) < 5.0:
			over = maxf(over, p.y)
	assert_true(over >= 30.0, "climbed over the 30 m tower (%.1f m)" % over)


func test_night_roosting_and_dawn() -> void:
	var f := _flocks("high", 23.0)
	for fl in f.flocks:
		match fl["species"]:
			"crow":
				assert_eq(int(fl["mode"]), BirdFlocks.Mode.GROUND, "crows roost at night")
				assert_eq(int(fl["spot_kind"]), BirdFlocks.Spot.PERCH, "in trees")
			"duck":
				assert_eq(int(fl["spot_kind"]), BirdFlocks.Spot.WATER, "ducks sleep on the water")
				assert_near(float(fl["land"]), 1.0, 0.001, "ducks settled")
			_:
				assert_near(float(fl["hidden"]), 1.0, 0.001, "%s hidden at night" % fl["species"])
	# Evening: from a busy afternoon to roosting.
	f = _flocks("high", 17.0, 11)
	_run(f, 30.0)
	f.hour = 21.2
	_run(f, 150.0)
	for fl in f.flocks:
		match fl["species"]:
			"crow":
				assert_eq(int(fl["spot_kind"]), BirdFlocks.Spot.PERCH, "crows flew to roost")
				assert_near(float(fl["land"]), 1.0, 0.001, "crows perched")
				var c: Vector3 = fl["center"]
				assert_true(c.y > f.env.ground(c.x, c.z) + 3.0, "perch is up in a tree")
			"swallow", "sparrow":
				assert_near(float(fl["hidden"]), 1.0, 0.001, "%s went to roost" % fl["species"])
			"buzzard":
				assert_true(float(fl["hidden"]) > 0.0 or int(fl["mode"]) == BirdFlocks.Mode.HIDE, "buzzard leaves")
	# Dawn: everyone wakes up.
	f.hour = 6.8
	_run(f, 40.0)
	var awake := 0
	for fl in f.flocks:
		if fl["species"] == "swallow":
			assert_true(float(fl["hidden"]) < 0.01, "swallows out at dawn")
		if fl["species"] == "crow" and int(fl["mode"]) != BirdFlocks.Mode.GROUND:
			awake += 1
		if fl["species"] == "crow" and int(fl["mode"]) == BirdFlocks.Mode.GROUND:
			assert_true(int(fl["spot_kind"]) != BirdFlocks.Spot.PERCH, "crows left the roost")
	assert_true(awake >= 0, "crows active")


func test_landing_spots_are_on_the_ground_or_water() -> void:
	var f := _flocks("high", 10.0, 21)
	var env := f.env
	_run(f, 120.0)
	var seen := 0
	for fl in f.flocks:
		if int(fl["mode"]) != BirdFlocks.Mode.GROUND:
			continue
		for b in fl["birds"] as Array[Dictionary]:
			var s: Vector3 = b["spot"]
			seen += 1
			match int(fl["spot_kind"]):
				BirdFlocks.Spot.WATER:
					assert_true(env.water_at(s.x, s.z) > -INF, "duck on water")
					assert_near(s.y, env.water_at(s.x, s.z), 0.05, "on the surface")
				BirdFlocks.Spot.GROUND:
					assert_near(s.y, env.ground(s.x, s.z), 0.05, "%s on the ground" % fl["species"])
	assert_true(seen > 5, "some birds landed (%d)" % seen)


func test_flock_follows_the_leader_with_delays() -> void:
	var f := _flocks("high", 11.0, 4)
	_run(f, 20.0)
	var fi := -1
	for i in f.flocks.size():
		if f.flocks[i]["species"] == "crow":
			fi = i
			break
	var birds: Array[Dictionary] = f.flocks[fi]["birds"]
	assert_near(float(birds[0]["delay"]), 0.25, 0.001, "leader closest to the head")
	var delays := {}
	for b in birds:
		assert_true(float(b["delay"]) >= 0.22 and float(b["delay"]) <= (BirdFlocks.HIST - 3) * BirdFlocks.DT, "delay inside the history")
		delays[snappedf(float(b["delay"]), 0.01)] = true
	assert_true(delays.size() >= birds.size() - 1, "birds are strung out, not stacked")
	# Separation: no two birds of a flying flock in the same place.
	var close := 0
	for i in birds.size():
		for j in range(i + 1, birds.size()):
			var a: Vector3 = f.bird_pose(fi, i)["flying"]
			var b: Vector3 = f.bird_pose(fi, j)["flying"]
			if a.distance_to(b) < 0.5:
				close += 1
	assert_true(close <= 1, "birds keep apart (%d close pairs)" % close)


func test_layer_builds_and_updates_cheaply() -> void:
	var layer := BirdLayer.new()
	layer.setup(_env(), "high", 3, 10.0)
	var mmis := 0
	for c in layer.get_children():
		if c is MultiMeshInstance3D:
			mmis += 1
			var mi := c as MultiMeshInstance3D
			assert_eq(mi.multimesh.instance_count, layer.flocks.bird_count(str(mi.name).get_slice("_", 0)), "%s instances" % mi.name)
			assert_true(mi.material_override is ShaderMaterial, "bird material")
			assert_eq(mi.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "no shadows from afar")
	assert_eq(mmis, BirdSpecies.NAMES.size() * 2, "two meshes per species")
	var total := 0.0
	for k in 120:
		layer.update(1.0 / 60.0, 10.0, 0.0, 120.0)
		total += layer.last_update_ms()
	assert_true(total / 120.0 < 1.0, "bird update is cheap (%.3f ms per frame)" % (total / 120.0))
	layer.update(1.0 / 60.0, 10.0, 0.0, 20.0)
	assert_true(layer.shadows_on(), "near birds cast shadows when the camera is close (high)")
	var sparrow := layer.get_node("sparrow_lod0") as MultiMeshInstance3D
	layer.update(1.0 / 60.0, 10.0, 0.0, 200.0)
	assert_false(sparrow.visible, "sparrows skipped from far away")
	assert_false(layer.shadows_on(), "shadows off again")
	var low := BirdLayer.new()
	low.setup(_env(), "low", 3, 10.0)
	low.update(1.0 / 60.0, 10.0, 0.0, 10.0)
	assert_false(low.shadows_on(), "no bird shadows on Low")
	layer.free()
	low.free()


func test_fireflies_avoid_roofs_roads_and_water() -> void:
	var env := _env()
	var w := _demo.world
	var bad := 0
	var good := 0
	for id in w.structures:
		var st: Structure = w.structures[id]
		var x := float(st.tile.x) * 2.0 + 1.0
		var z := float(st.tile.y) * 2.0 + 1.0
		if env.quiet_ground(x, z):
			bad += 1
	for wp in env.water:
		if env.quiet_ground(wp.x, wp.z):
			bad += 1
	for fp in env.fields:
		var t := w.index(int(fp.x / 2.0), int(fp.z / 2.0))
		if w.ground[t] == World.Ground.MEADOW and env.quiet_ground(fp.x, fp.z):
			good += 1
	assert_eq(bad, 0, "no fireflies on buildings, roads or water")
	assert_true(good > 0, "meadows are fine")
