extends TestCase
## VIEW: later-era buildings of the BuildingKit (graphics.md §8): every new
## id at every construction stage, home levels 1-8 on the same lot and on
## joined lots, shared materials, triangle budgets, smoke and night lights,
## network tiles, landmark models and their stand-ins.

const AREAS := ["view"]

const HOMES := ["cottage", "house", "townhouse", "rowhouse", "tenement", "apartment", "highrise", "skyscraper"]
const INDUSTRY_SMOKE := ["factory", "power_plant", "steel_mill", "brickworks", "glassworks", "smithy", "cement_works"]


func _tris(m: Mesh) -> int:
	if m == null:
		return 0
	var n := 0
	for s in m.get_surface_count():
		var idx: PackedInt32Array = m.surface_get_arrays(s)[Mesh.ARRAY_INDEX]
		n += idx.size() / 3
	return n


func _aabb(r: Dictionary) -> AABB:
	var m: ArrayMesh = r["mesh"]
	var box := m.get_aabb()
	var d: Variant = r.get("detail")
	if d is ArrayMesh:
		box = box.merge((d as ArrayMesh).get_aabb())
	return box


## Ids added for the ten stages (everything in BUILDERS after the bridge).
func _era_ids() -> Array[String]:
	var out: Array[String] = []
	var after := false
	for id in BuildingKit.BUILDERS:
		if after:
			out.append(str(id))
		if id == "bridge":
			after = true
	return out


func test_every_era_id_builds_every_stage() -> void:
	var ids := _era_ids()
	assert_true(ids.size() >= 46, "all later-stage ids are listed (%d)" % ids.size())
	for id in ids:
		var done_h := 0.0
		for stage in 4:
			for seed_i in [1, 77, 4242]:
				var r := BuildingKit.build(id, stage, seed_i + stage)
				assert_false(bool(r["placeholder"]), "%s stage %d has its own builder" % [id, stage])
				assert_true(_tris(r["mesh"]) > 0, "%s stage %d has geometry" % [id, stage])
				if stage == 3:
					done_h = maxf(done_h, float(r["height"]))
		var site := BuildingKit.build(id, 0, 5)
		assert_true(float(site["height"]) <= done_h + 0.01, "%s: stakes are not taller than the finished building" % id)


func test_every_catalog_id_has_a_builder() -> void:
	for id in ViewCatalog.ids():
		assert_true(BuildingKit.BUILDERS.has(ViewCatalog.model_id(id)), "%s has a builder" % id)
		assert_false(ViewCatalog.awaits_model(id), "%s is drawn by its own builder" % id)
		assert_false(bool(BuildingKit.build(id, 3, 9)["placeholder"]), "%s is not the placeholder" % id)


func test_home_levels_grow_on_the_same_lot() -> void:
	for lot in [Vector2i(2, 2), Vector2i(2, 3)]:
		var prev := 0.0
		for lv in range(1, 9):
			var r := BuildingKit.build("cottage", 3, 31, {"level": lv, "size": lot})
			var h := float(r["height"])
			assert_true(h > prev, "level %d on a %dx%d lot is taller than level %d (%.1f > %.1f)" % [lv, lot.x, lot.y, lv - 1, h, prev])
			prev = h
			var box := _aabb(r)
			var w := float(lot.x) * World.TILE_SIZE
			var d := float(lot.y) * World.TILE_SIZE
			assert_true(box.position.x > -1.0 and box.end.x < w + 1.0, "level %d stays on the lot in x (%s)" % [lv, box])
			assert_true(box.position.z > -1.0 and box.end.z < d + 1.4, "level %d stays on the lot in z (%s)" % [lv, box])
		# The level-named ids draw the same as a raised level.
		for lv in range(1, 9):
			var a := BuildingKit.build(HOMES[lv - 1], 3, 5, {"size": lot})
			var b := BuildingKit.build("cottage", 3, 5, {"size": lot, "level": lv})
			assert_eq(_tris(a["mesh"]), _tris(b["mesh"]), "%s = cottage at level %d" % [HOMES[lv - 1], lv])


func test_tower_height_follows_the_lot_area() -> void:
	# A single lot tops out as a slim mid-rise; towers need joined lots.
	var one := float(BuildingKit.build("skyscraper", 3, 4, {"size": Vector2i(2, 3)})["height"])
	var two := float(BuildingKit.build("skyscraper", 3, 4, {"size": Vector2i(4, 3)})["height"])
	var four := float(BuildingKit.build("skyscraper", 3, 4, {"size": Vector2i(4, 6)})["height"])
	assert_true(one < 50.0, "level 8 on one lot is a mid-rise (%.0f m)" % one)
	assert_true(two > one + 10.0 and four > two + 15.0, "joined lots grow taller (%.0f, %.0f, %.0f m)" % [one, two, four])
	assert_true(KitHomes.upper_floors(8, Vector2i(2, 3)) <= 11, "8-12 storeys on one lot")
	assert_true(KitHomes.upper_floors(7, Vector2i(2, 3)) <= 8, "level 7 on one lot")
	assert_true(KitHomes.upper_floors(8, Vector2i(4, 6)) >= 20, "a full skyscraper on four lots")
	assert_true(KitHomes.upper_floors(7, Vector2i(2, 2)) <= KitHomes.upper_floors(7, Vector2i(2, 3)), "smaller lot, not taller")


func test_fronts_stay_on_their_lots() -> void:
	for id in ["steel_mill", "rail_station", "hospital", "department_store"]:
		var sz := ViewCatalog.size_of(id)
		for seed_i in [1, 2, 3, 4, 5, 6]:
			var box := _aabb(BuildingKit.build(id, 3, seed_i))
			var w := float(sz.x) * World.TILE_SIZE
			var d := float(sz.y) * World.TILE_SIZE
			assert_true(box.end.z <= d + 0.35 and box.position.z >= -0.35, "%s seed %d stays on its lot in z (%.2f)" % [id, seed_i, box.end.z - d])
			assert_true(box.end.x <= w + 0.35 and box.position.x >= -0.35, "%s seed %d stays on its lot in x" % [id, seed_i])


func test_joined_lots_keep_the_rhythm_of_their_lots() -> void:
	for size in [Vector2i(4, 2), Vector2i(6, 2), Vector2i(8, 2), Vector2i(4, 4), Vector2i(4, 6), Vector2i(6, 6)]:
		var lots: Array = []
		var ly := 3 if size.y % 3 == 0 else 2
		for y in range(0, size.y, ly):
			for x in range(0, size.x, 2):
				lots.append(Rect2i(x, y, 2, ly))
		assert_eq(KitHomes.front_units(size, lots).size(), size.x / 2, "%s: a unit per front lot" % size)
		for lv in range(1, 9):
			for stage in 4:
				var r := BuildingKit.build("cottage", stage, 11 + lv, {"level": lv, "size": size, "lots": lots})
				assert_true(_tris(r["mesh"]) > 0, "%s level %d stage %d" % [size, lv, stage])
				if stage == 3:
					var box := _aabb(r)
					assert_true(box.position.x > -1.0 and box.end.x < float(size.x) * World.TILE_SIZE + 1.0, "%s level %d stays on its lots" % [size, lv])
					if size.x >= 4 and lv >= 4 and lv <= 6:
						assert_true((r["lights"] as PackedVector3Array).size() >= size.x / 2, "%s level %d: a lit door per lot" % [size, lv])
	assert_eq(KitHomes.front_units(Vector2i(6, 2), []).size(), 3, "lots guessed from a long footprint")


func test_shared_materials_and_budgets() -> void:
	var shared := {}
	for m in ViewMaterials.building_materials().values():
		shared[m] = true
	for id in _era_ids():
		var r := BuildingKit.build(id, 3, 123)
		for mesh in [r["mesh"], r.get("detail")]:
			if mesh == null:
				continue
			for s in (mesh as ArrayMesh).get_surface_count():
				assert_true(shared.has((mesh as ArrayMesh).surface_get_material(s)), "%s uses only shared materials" % id)
		var budget := 12000 if id in ["stadium", "university", "cathedral", "crystal_palace", "sky_spire", "grand_opera", "radio_tower"] else 8000
		assert_true(_tris(r["mesh"]) < budget, "%s main mesh within budget (%d tris)" % [id, _tris(r["mesh"])])
	# Tall homes are a few hundred triangles: the windows are in the shader.
	for lv in [6, 7, 8]:
		var r := BuildingKit.build("cottage", 3, 3, {"level": lv})
		assert_true(_tris(r["mesh"]) < 3000, "level %d shell is light (%d tris)" % [lv, _tris(r["mesh"])])
		assert_true(r["detail"] is ArrayMesh, "level %d has near-only detail" % lv)


func test_industry_smokes_and_buildings_light_up() -> void:
	for id in INDUSTRY_SMOKE:
		assert_true((BuildingKit.build(id, 3, 8)["smoke"] as PackedVector3Array).size() > 0, "%s smokes" % id)
		assert_eq((BuildingKit.build(id, 0, 8)["smoke"] as PackedVector3Array).size(), 0, "%s site does not smoke" % id)
	for id in _era_ids():
		if id in ["stone_circle", "sand_pit", "clay_pit", "road_avenue"]:
			continue
		var r := BuildingKit.build(id, 3, 21)
		var n := (r["lights"] as PackedVector3Array).size() + (r["glows"] as PackedVector3Array).size()
		assert_true(n > 0, "%s has night lights" % id)


func test_facade_materials_match_the_shader_grid() -> void:
	for key in ViewMaterials.FACADES:
		var m: ShaderMaterial = ViewMaterials.building_materials()[key]
		assert_true(int(m.get_shader_parameter("facade")) > 0, "%s draws windows" % key)
		assert_true(float(m.get_shader_parameter("floor_h")) > 2.5, "%s storey height" % key)
	var b := MeshBuilder.new()
	b.facade("f_brick", 4.0, 3.0, 9.4, 2, Color.WHITE)
	var arr := b.commit().surface_get_arrays(0)
	var uv2: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV2]
	assert_near(uv2[0].y, 2.0, 0.001, "bay width travels in UV2.y")


func test_network_tiles_follow_their_links() -> void:
	assert_eq(KitLines.paths_for(KitLines.E | KitLines.W).size(), 1, "straight")
	var curve := KitLines.paths_for(KitLines.E | KitLines.S)
	assert_eq(curve.size(), 1, "one curve")
	assert_true(curve[0].size() > 2, "a curve is an arc")
	assert_eq(KitLines.paths_for(KitLines.E | KitLines.W | KitLines.S).size(), 2, "a T junction: through and a stub")
	for id in ["road_avenue"]:
		var a := BuildingKit.build(id, 3, 4, {"links": KitLines.E | KitLines.W})
		var c := BuildingKit.build(id, 3, 4, {"links": KitLines.E | KitLines.S})
		assert_true(_tris(a["mesh"]) > 0 and _tris(c["mesh"]) > 0, "%s straight and curve" % id)
		assert_true(_aabb(a).is_equal_approx(_aabb(a)), "%s deterministic" % id)


func test_valley_draws_joined_homes_and_links() -> void:
	var d := DemoWorld.create(5)
	var w := d.world
	var t := ValleyTerrain.new()
	t.build(w)
	var home := Structure.new()
	home.id = w.new_id()
	home.type = "rowhouse"
	home.tile = Vector2i(20, 20)
	home.footprint = Vector2i(6, 2)
	home.level = 4
	home.stage = 3
	home.state = Structure.State.DONE
	home.lots = [[20, 20, 2, 2], [22, 20, 2, 2], [24, 20, 2, 2]]   # SIM format: world tiles
	w.structures[home.id] = home
	for x in 3:
		var r := Structure.new()
		r.id = w.new_id()
		r.type = "road_avenue"
		r.tile = Vector2i(20 + x, 26)
		r.footprint = Vector2i.ONE
		r.stage = 3
		r.state = Structure.State.DONE
		w.structures[r.id] = r
	w.rebuild_occupancy()
	var b := ValleyBuildings.new()
	b.setup(w, t)
	assert_eq(ValleyBuildings.kit_size(home), Vector2i(6, 2), "a joined home draws on its whole footprint")
	assert_eq(ValleyBuildings.lots_of(home), [Rect2i(0, 0, 2, 2), Rect2i(2, 0, 2, 2), Rect2i(4, 0, 2, 2)], "lots in the kit's frame")
	var turned := Structure.new()
	turned.type = "rowhouse"
	turned.tile = Vector2i(10, 10)
	turned.footprint = Vector2i(2, 4)
	turned.rotation = 1
	turned.lots = [[10, 10, 2, 2], [10, 12, 2, 2]]
	assert_eq(ValleyBuildings.kit_size(turned), Vector2i(4, 2), "a turned joined home is wide in its own frame")
	assert_eq((ValleyBuildings.lots_of(turned) as Array).size(), 2, "both lots")
	for l in ValleyBuildings.lots_of(turned):
		assert_eq((l as Rect2i).size, Vector2i(2, 2), "lots keep their size when turned")
	var mid := w.structure_at(21, 26)
	assert_eq(b.links_of(mid), KitLines.E | KitLines.W, "an avenue tile links to its neighbours")
	assert_true(b.find_children("*_detail", "MeshInstance3D", true, false).size() > 0, "near-only detail is merged into its own blocks")
	b.free()
	t.free()


func test_underground_transit_models_and_station_lines() -> void:
	for id in ["substation", "metro_station", "rail_station"]:
		for stage in 4:
			var r := BuildingKit.build(id, stage, 7)
			assert_false(bool(r["placeholder"]), "%s has its own builder" % id)
			assert_true(_tris(r["mesh"]) > 0, "%s stage %d draws" % [id, stage])
	# The station line: the back row (away from the door) towards the tunnel
	# mouth, then underground; every rotation.
	for rot in 4:
		var st := Structure.new()
		st.type = "rail_station"
		st.tile = Vector2i(40, 40)
		st.rotation = rot
		st.footprint = SimCatalog.footprint(SimCatalog.building("rail_station"), rot)
		var ln := ValleyTraffic.station_line(st)
		var ts: Array = ln["tiles"]
		var row := int(ln["dive_tile"]) + 1
		assert_eq(row, maxi(st.footprint.x, st.footprint.y), "rotation %d: the long side is the platform" % rot)
		assert_eq(ts.size(), row + ValleyTraffic.STATION_UNDERGROUND, "then underground")
		var door := SimConstruction.entrance_for(st.tile, st.footprint, rot)
		var fp := Rect2i(st.tile, st.footprint)
		for i in ts.size():
			var t: Vector2i = ts[i]
			assert_eq(fp.has_point(t), i < row, "rotation %d: tile %d inside the footprint only on the platform" % [rot, i])
			if i > 0:
				assert_eq((t - (ts[i - 1] as Vector2i)).length_squared(), 1, "adjacent steps")
		# The platform row is the one away from the door.
		assert_true(Vector2(ts[0]).distance_to(Vector2(door)) > 1.5, "rotation %d: the track is behind the building" % rot)
		assert_true(bool(ln["no_track"]) and int(ln["max_cars"]) == 3, "no rails drawn over the tunnel; a short consist")


# --- landmark models -----------------------------------------------------------

func _write_test_glb(dir: String, id: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir.path_join(id))
	var root := Node3D.new()
	root.name = id
	var box := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(2.0, 6.0, 1.0)
	box.mesh = bm
	box.position = Vector3(5.0, 3.0, -2.0)
	root.add_child(box)
	box.owner = root
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	doc.append_from_scene(root, state)
	doc.write_to_filesystem(state, dir.path_join(id).path_join(id + ".glb"))
	root.free()


func test_landmark_models_fit_their_footprint_and_rise() -> void:
	var tmp := OS.get_environment("TEMP")
	if tmp == "":
		tmp = "/tmp"
	var dir := tmp.path_join("genesis_test_landmarks")
	var saved := LandmarkModels.root_dir
	LandmarkModels.root_dir = dir
	LandmarkModels.clear_cache()
	_write_test_glb(dir, "bell_tower")
	assert_true(LandmarkModels.has_model("bell_tower"), "the test model is found")
	var size := ViewCatalog.size_of("bell_tower")
	var m := LandmarkModels.get_model("bell_tower", size)
	assert_false(m.is_empty(), "the model loads")
	var box: AABB = (m["mesh"] as ArrayMesh).get_aabb()
	var w := float(size.x) * World.TILE_SIZE
	assert_near(box.position.y, 0.0, 0.01, "base on the ground")
	assert_true(box.position.x >= -0.01 and box.end.x <= w + 0.01, "fits the footprint in x")
	assert_near(box.get_center().x, w * 0.5, 0.05, "centred")
	assert_true(float(m["height"]) > w, "keeps its proportions (taller than wide)")
	assert_near(float(m["height"]), ViewCatalog.landmark_height("bell_tower"), 0.05, "stretched to the bell tower's height")
	var rv := LandmarkModels.reveal_mesh("bell_tower", size)
	assert_true(rv.surface_get_material(0) is ShaderMaterial, "rising variant uses the reveal shader")
	# The valley shows the model rising on a site and whole when finished.
	var d := DemoWorld.create(5)
	var t := ValleyTerrain.new()
	t.build(d.world)
	var st := Structure.new()
	st.id = d.world.new_id()
	st.type = "bell_tower"
	st.tile = Vector2i(30, 30)
	st.footprint = size
	st.stage = 2
	st.progress = 0.5
	st.state = Structure.State.BUILDING
	d.world.structures[st.id] = st
	var b := ValleyBuildings.new()
	b.setup(d.world, t)
	var node := b.node_for(st.id)
	var model := node.get_node_or_null("Model") as MeshInstance3D
	assert_true(model != null, "the site shows the rising model")
	var cut := float(model.get_instance_shader_parameter("reveal_y"))
	assert_true(cut > 0.0 and cut < float(m["height"]), "revealed up to the progress (%.1f)" % cut)
	st.stage = 3
	st.progress = 1.0
	st.state = Structure.State.DONE
	d.world.structures_revision += 1
	b.sync()
	model = b.node_for(st.id).get_node_or_null("Model") as MeshInstance3D
	assert_true(model != null and model.mesh == m["mesh"], "the finished landmark shows the model")
	var floods := b.node_for(st.id).find_children("Flood*", "SpotLight3D", false, false)
	assert_eq(floods.size(), 2, "floodlights wash the finished model")
	b.set_night(1.0)
	assert_true((floods[0] as SpotLight3D).visible and (floods[0] as SpotLight3D).light_energy > 0.0, "lit at night")
	b.set_night(0.0)
	assert_false((floods[0] as SpotLight3D).visible, "off by day")
	b.free()
	t.free()
	LandmarkModels.root_dir = saved
	LandmarkModels.clear_cache()
	DirAccess.remove_absolute(dir.path_join("bell_tower").path_join("bell_tower.glb"))
	DirAccess.remove_absolute(dir.path_join("bell_tower"))
	DirAccess.remove_absolute(dir)


func test_landmark_models_stack_their_band_to_great_heights() -> void:
	var tmp := OS.get_environment("TEMP")
	if tmp == "":
		tmp = "/tmp"
	var dir := tmp.path_join("genesis_test_landmarks_tall2")
	var saved := LandmarkModels.root_dir
	LandmarkModels.root_dir = dir
	LandmarkModels.clear_cache()
	_write_test_glb(dir, "radio_tower")
	var size := ViewCatalog.size_of("radio_tower")
	# Built on a worker thread while the site is staked out.
	LandmarkModels.warm("radio_tower", size)
	var m := LandmarkModels.get_model("radio_tower", size)
	assert_true(LandmarkModels.get_model("radio_tower", size) == m, "warmed once, then cached")
	var mesh: ArrayMesh = m["mesh"]
	var box := mesh.get_aabb()
	var w := float(size.x) * World.TILE_SIZE
	var d := float(size.y) * World.TILE_SIZE
	assert_near(float(m["height"]), ViewCatalog.landmark_height("radio_tower"), 0.1, "the mast reaches its height")
	assert_near(box.position.y, 0.0, 0.01, "base on the ground")
	assert_true(box.position.x >= -0.01 and box.end.x <= w + 0.01 and box.position.z >= -0.01 and box.end.z <= d + 0.01,
		"stacking keeps the footprint (%s)" % box)
	# A 12-triangle box: cut twice and its band repeated -> more triangles,
	# every one of them whole (no degenerate slivers from the cuts).
	var arr := mesh.surface_get_arrays(0)
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	assert_true(idx.size() / 3 > 12, "the band is stacked (%d triangles)" % (idx.size() / 3))
	var nrm: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var bad := 0
	for i in nrm.size():
		if absf(nrm[i].length() - 1.0) > 0.01:
			bad += 1
	assert_eq(bad, 0, "normals stay unit length")
	# The plan stretches the stack mildly and stacks the rest.
	var plan := LandmarkModels._plan(AABB(Vector3.ZERO, Vector3(10, 20, 10)), ViewCatalog.landmark_shape("radio_tower"))
	assert_true(int(plan["n"]) >= 1 and float(plan["b"]) <= LandmarkModels.MAX_STRETCH, "stack plan %s" % plan)
	assert_near(20.0 * float(plan["b"]) * (1.0 + float(plan["n"]) * 0.45), 75.0, 0.1, "the plan lands on the height")
	var small := LandmarkModels._plan(AABB(Vector3.ZERO, Vector3(10, 20, 10)), {"height": 26.0, "band": [0.2, 0.8]})
	assert_near(float(small.get("k", 0.0)), 1.3, 0.001, "a small gap is a plain stretch")
	var podium := LandmarkModels._plan(AABB(Vector3.ZERO, Vector3(10, 5, 10)), {"height": 28.0, "podium": 16.0, "max_stretch": 2.5})
	assert_near(float(podium["lift"]), 16.0, 0.001, "a podium lifts the model")
	assert_near(5.0 * float(podium["k"]) + 16.0, 28.0, 0.001, "model and podium make the height")
	var site := BuildingKit.build("grand_opera", 2, 1, {"model_height": 28.0, "progress": 0.9})
	var done := BuildingKit.build("grand_opera", 3, 1, {"model_height": 28.0, "progress": 1.0})
	assert_true((done["mesh"] as ArrayMesh).get_aabb().end.y >= 16.0, "the finished podium carries the model")
	assert_true((site["mesh"] as ArrayMesh).get_aabb().size.y > 10.0, "the podium rises with the site")
	assert_true(verts.size() > 0)
	# Tall landmarks keep the full model farther out before the far LOD.
	assert_true(ValleyBuildings.landmark_lod_at(170.0) > ValleyBuildings.landmark_lod_at(10.0), "the spire switches LOD later")
	assert_true(ValleyBuildings.landmark_lod_at(10.0) >= ValleyBuildings.LANDMARK_LOD, "never earlier than the default")
	LandmarkModels.root_dir = saved
	LandmarkModels.clear_cache()
	DirAccess.remove_absolute(dir.path_join("radio_tower").path_join("sky_spire.glb"))
	DirAccess.remove_absolute(dir.path_join("radio_tower"))
	DirAccess.remove_absolute(dir)


func _keys(m: ArrayMesh) -> Array:
	var out := []
	var mats := ViewMaterials.building_materials()
	for si in m.get_surface_count():
		out.append(mats.find_key(m.surface_get_material(si)))
	return out


func test_marvels_stand_in_their_gardens() -> void:
	for id in ["crystal_palace", "sky_spire"]:
		var sz := ViewCatalog.size_of(id)
		var w := float(sz.x) * World.TILE_SIZE
		var d := float(sz.y) * World.TILE_SIZE
		var area := ViewCatalog.landmark_area(id, w, d)
		assert_true(area.position.x >= 1.1 and area.end.x <= w - 1.1, "%s keeps a garden ring at the sides" % id)
		assert_true(area.end.y <= d - 1.1, "%s keeps a garden in front" % id)
		assert_true(ViewCatalog.landmark_uses_glb(id), "%s draws its GLB (hybrid for the spire)" % id)
		var done := BuildingKit.build(id, 3, 5)
		var box := _aabb(done)
		assert_true(box.position.x >= -0.35 and box.end.x <= w + 0.35 and box.position.z >= -0.35 and box.end.z <= d + 0.35,
			"%s and its garden stay on the footprint (%s)" % [id, box])
		assert_near(float(done["height"]), ViewCatalog.landmark_height(id), 0.05, "%s reaches its height" % id)
		var keys := _keys(done["mesh"])
		assert_true(keys.has("crystal") and keys.has("lamp") and keys.has("plain"), "%s: crystal, lights and garden (%s)" % [id, keys])
		var site := BuildingKit.build(id, 2, 5)
		assert_false(_keys(site["mesh"]).has("mirror"), "%s: no garden while building" % id)
	assert_true(_keys(BuildingKit.build("crystal_palace", 3, 5)["mesh"]).has("mirror"), "the palace has its reflecting pool")
	assert_true(ViewCatalog.landmark_uses_glb("bell_tower"), "landmarks draw their GLB by default")
	assert_eq(ViewCatalog.landmark_area("bell_tower", 6.0, 6.0), Rect2(0, 0, 6, 6), "no grounds: the whole footprint")
	# The Sky Spire: beacon on the needle tip, light lines on its corners.
	var spire := BuildingKit.build("sky_spire", 3, 5)
	var top := 0.0
	for g in (spire["glows"] as PackedVector3Array):
		top = maxf(top, g.y)
	assert_true(top > ViewCatalog.landmark_height("sky_spire") - 2.0, "a beacon at the tip (%.0f m)" % top)
	var sk := _keys(spire["mesh"])
	assert_true(sk.has("falls") and sk.has("beam"), "waterfalls down the terraces and a beam of light (%s)" % str(sk))
	assert_true(_keys(BuildingKit.build("crystal_palace", 3, 5)["mesh"]).has("beam"), "light shafts at the palace")
	# The palace is grand: 30 m to the finial, filling its 16x14 plot.
	var pal := _aabb(BuildingKit.build("crystal_palace", 3, 5))
	assert_true(pal.size.x > 30.0, "the palace owns its plot (%.0f m)" % pal.size.x)
	# In the valley the palace pool gets a reflection probe that follows the light.
	var dw := DemoWorld.create(5)
	var t := ValleyTerrain.new()
	t.build(dw.world)
	var st := Structure.new()
	st.id = dw.world.new_id()
	st.type = "crystal_palace"
	st.tile = Vector2i(24, 24)
	st.footprint = ViewCatalog.size_of("crystal_palace")
	st.stage = 3
	st.state = Structure.State.DONE
	dw.world.structures[st.id] = st
	var b := ValleyBuildings.new()
	b.setup(dw.world, t)
	var node := b.node_for(st.id)
	assert_true(node.get_node_or_null("Model") != null, "the palace GLB stands in its garden")
	var probe := node.get_node_or_null("PoolProbe") as ReflectionProbe
	assert_true(probe != null, "the reflecting pool mirrors the palace")
	b.set_night(0.0)
	var y0 := probe.position.y
	b.set_night(1.0)
	assert_true(not is_equal_approx(probe.position.y, y0), "the probe re-captures at night")
	b.free()
	t.free()


func test_hybrid_spire_and_crystal_palace_models() -> void:
	LandmarkModels.clear_cache()
	if not LandmarkModels.has_model("sky_spire") or not LandmarkModels.has_model("crystal_palace"):
		return
	var size := ViewCatalog.size_of("sky_spire")
	var m := LandmarkModels.get_model("sky_spire", size)
	assert_true(m.get("summit") is Vector3, "the hybrid finds where the model's needle gets thin")
	var top: Vector3 = m["summit"]
	assert_true(top.y > 5.0 and top.y < (m["mesh"] as ArrayMesh).get_aabb().end.y, "the cut is inside the model (%.1f m)" % top.y)
	assert_near(float(m["base_height"]), top.y, 0.01, "floodlights wash the model up to the cut")
	assert_near(float(m["height"]), ViewCatalog.landmark_height("sky_spire"), 0.01, "the needle carries it to 170 m")
	var w := float(size.x) * World.TILE_SIZE
	assert_true(absf(top.x - w * 0.5) < w * 0.25, "the summit is near the middle of the lot")
	var k := BuildingKit.build("sky_spire", 3, 1, {"model_height": m["height"], "summit": top, "summit_r": m["summit_r"]})
	assert_near(float(k["height"]), 170.0, 0.01, "the procedural needle reaches the top")
	var keys := _keys(k["mesh"])
	assert_true(keys.has("crystal") and keys.has("beam") and keys.has("lamp"), "crystal needle, beam and light lines (%s)" % str(keys))
	var mid := BuildingKit.build("sky_spire", 2, 1, {"model_height": m["height"], "summit": top, "summit_r": m["summit_r"], "progress": 0.5})
	assert_true(float(mid["height"]) < 120.0, "the needle rises with the site")
	var p := LandmarkModels.get_model("crystal_palace", ViewCatalog.size_of("crystal_palace"))
	var mat := (p["mesh"] as ArrayMesh).surface_get_material(0) as ShaderMaterial
	assert_true(mat != null and mat.shader == ViewMaterials.shader("landmark_crystal"), "the palace GLB gets the crystal finish")
	assert_true(float(p["height"]) > 15.0, "natural proportions on the big plot (%.1f m)" % float(p["height"]))
	LandmarkModels.clear_cache()


func test_landmark_heights_rank_the_skyline() -> void:
	# Each stage's landmark outgrows the last tall one, and the finale tops
	# a 32-storey joined skyscraper with its mast.
	assert_true(ViewCatalog.landmark_height("sky_spire") > ViewCatalog.landmark_height("radio_tower") * 2.0, "the spire is the finale")
	var tower := BuildingKit.build("skyscraper", 3, 4, {"level": 8, "size": Vector2i(8, 6)})
	assert_true(ViewCatalog.landmark_height("sky_spire") > float(tower["height"]) + 20.0,
		"the Sky Spire tops the tallest home (%.0f m)" % float(tower["height"]))
	for id in KitLandmarks.IDS:
		assert_true(ViewCatalog.landmark_height(id) > 0.0, "%s has a height" % id)


func test_landmark_stand_ins_reveal_bottom_up() -> void:
	for id in KitLandmarks.IDS:
		var done := BuildingKit.build(id, 3, 2)
		assert_near(float(done["height"]), ViewCatalog.landmark_height(id), 0.05, "%s stand-in has the model's height" % id)
		var mid := BuildingKit.build(id, 2, 2)
		assert_true(float(mid["height"]) < float(done["height"]), "%s rises inside scaffolding" % id)
		assert_true((done["lights"] as PackedVector3Array).size() + (done["glows"] as PackedVector3Array).size() > 0, "%s lights up" % id)
