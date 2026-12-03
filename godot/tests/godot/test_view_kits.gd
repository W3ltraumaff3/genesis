extends TestCase
## VIEW: procedural kits produce geometry for every catalog building and
## construction stage, every tree kind, and every villager part (headless).

const AREAS := ["view"]


func _verts(m: Mesh) -> int:
	var n := 0
	for s in m.get_surface_count():
		n += m.surface_get_array_len(s)
	return n


func test_building_kit_every_catalog_id_and_stage() -> void:
	for id in ViewCatalog.ids():
		for stage in 4:
			var r := BuildingKit.build(id, stage, 12345 + stage)
			var m: ArrayMesh = r["mesh"]
			assert_true(m != null and m.get_surface_count() > 0, "%s stage %d has surfaces" % [id, stage])
			assert_true(_verts(m) > 0, "%s stage %d has vertices" % [id, stage])
			assert_true(float(r["height"]) > 0.0, "%s has a height" % id)


func test_building_kit_details() -> void:
	var cottage := BuildingKit.build("cottage", 3, 7)
	assert_true((cottage["lights"] as PackedVector3Array).size() > 0, "cottage has window lights")
	assert_true((cottage["smoke"] as PackedVector3Array).size() > 0, "cottage has a smoking chimney")
	var stakes := BuildingKit.build("cottage", 0, 7)
	assert_true(_verts(stakes["mesh"]) < _verts(cottage["mesh"]), "stakes are lighter than the finished house")
	var mill := BuildingKit.build("mill_bakery", 3, 3, {"near_water": true})
	assert_eq((mill["spinners"] as Array).size(), 1, "mill has a waterwheel")
	var windmill := BuildingKit.build("mill_bakery", 3, 3, {"near_water": false})
	assert_eq((windmill["spinners"] as Array).size(), 1, "dry mill has sails")
	var lantern := BuildingKit.build("lantern", 3, 1)
	assert_true((lantern["glows"] as PackedVector3Array).size() > 0, "lantern glows")
	# Same seed, same look; different seed, different look.
	var a := BuildingKit.build("house", 3, 99)
	var b := BuildingKit.build("house", 3, 99)
	assert_eq(_verts(a["mesh"]), _verts(b["mesh"]), "deterministic per seed")


func test_tree_kit_meshes() -> void:
	for kind in 4:
		for lod in 2:
			var m := TreeKit.tree(kind, 0, lod)
			assert_true(_verts(m) > 0, "tree kind %d lod %d" % [kind, lod])
		var near := TreeKit.tree(kind, 1, 0)
		var far := TreeKit.tree(kind, 1, 1)
		assert_true(_verts(far) < _verts(near), "far LOD of kind %d is lighter" % kind)
	for v in 3:
		assert_true(_verts(TreeKit.bush(v)) > 0, "bush %d" % v)
		assert_true(_verts(TreeKit.rock(v)) > 0, "rock %d" % v)
	for f in 5:
		assert_true(_verts(TreeKit.flower(f)) > 0, "flower %d" % f)
	assert_true(_verts(TreeKit.grass_clump(7, 0.5, 0.2)) == 35, "grass clump has 7 blades of 5 vertices")


func test_person_parts_and_appearance() -> void:
	for part in ["torso", "skirt", "hem", "robe", "apron", "leg", "arm", "hand", "head", "hair_short", "hair_long", "hair_bun", "hair_braid", "beard", "hat_straw", "hat_cap", "hat_hood", "tool_hoe", "tool_axe", "tool_pick", "tool_hammer", "tool_crate", "tool_basket"]:
		assert_true(_verts(PersonKit.mesh(part)) > 0, "person part %s" % part)
	var professions := PersonKit.STYLE.keys()
	for prof in professions:
		for stage in 5:
			var p := Person.new()
			p.profession = prof
			p.stage = stage
			p.sex = stage % 2
			p.appearance_seed = 1000 + stage
			var a := PersonKit.appearance(p)
			assert_true(float(a["scale"]) > 0.3, "scale for %s/%d" % [prof, stage])
			if stage == Person.Stage.CHILD:
				assert_true(float(a["scale"]) < 0.7, "children are smaller")


func test_people_rigs_follow_world() -> void:
	var d := DemoWorld.create(3)
	var t := ValleyTerrain.new()
	t.build(d.world)
	var pv := ValleyPeople.new()
	pv.setup(d.world, t)
	pv.update(0.5, 0.016, Vector3(190, 60, 260))
	assert_eq(pv.get_child_count(), d.world.people.size(), "one rig per person")
	pv.free()
	t.free()


func test_graphics_presets() -> void:
	for name in GraphicsPresets.NAMES:
		var p := GraphicsPresets.params(name)
		for key in ["sdfgi", "ssil", "volumetric_fog", "shadow_size", "foliage_density", "msaa"]:
			assert_true(p.has(key), "%s has %s" % [name, key])
	assert_false(bool(GraphicsPresets.params("low")["sdfgi"]), "low has no SDFGI")
	assert_false(bool(GraphicsPresets.params("low")["volumetric_fog"]), "low has no volumetrics")
	assert_true(bool(GraphicsPresets.params("high")["sdfgi"]), "high uses SDFGI")
	assert_eq(str(GraphicsPresets.params("nonsense")["name"]), "high", "unknown preset falls back")


func test_settings_graphics_and_ai_defaults() -> void:
	var s: Node = load("res://src/autoload/settings.gd").new()
	var ai: Dictionary = s.get("ai")
	for key in ["provider", "endpoint", "model", "profile"]:
		assert_true(ai.has(key), "Settings.ai has %s" % key)
	assert_eq(str(s.get("player_name")), "", "player name defaults empty")
	var g: Dictionary = s.call("graphics_params")
	assert_eq(str(g["name"]), "high", "default preset high")
	s.free()


func test_atmosphere_has_one_sun_and_environment() -> void:
	var atm := ValleyAtmosphere.new()
	atm.setup()
	atm.setup()
	var suns := 0
	var envs := 0
	for c in atm.get_children():
		if c is DirectionalLight3D:
			suns += 1
		if c is WorldEnvironment:
			envs += 1
	assert_eq(suns, 1, "exactly one sun")
	assert_eq(envs, 1, "exactly one WorldEnvironment")
	atm.set_hour(23.0)
	assert_true(atm.night > 0.9, "night at 23:00")
	assert_true(atm.sun.light_energy < 0.8, "moonlight is dim")
	atm.set_hour(12.0)
	assert_true(atm.night < 0.05, "day at noon")
	atm.free()
