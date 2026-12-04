extends TestCase
## Era outfits (headless): the stage -> era mapping, elders lagging an era,
## deterministic and varied looks per seed and job, every era assembling on
## the committed kit (the fallback without licensed bodies) and on licensed
## bodies when present, shared derived meshes (no per-person meshes or
## materials), the cuts shortening the right pieces, era portraits falling
## back to the medieval set, and towns changing clothes when they advance.

const AREAS := ["view", "people"]

const PROFESSIONS := ["", "farmer", "woodcutter", "builder", "miner", "craftsman", "merchant", "baker", "healer", "priest", "teacher"]


func after_each() -> void:
	VillagerEra.force_era = ""


func test_stage_to_era() -> void:
	var want := ["medieval", "medieval", "medieval", "medieval", "medieval", "early_modern", "industrial", "electric", "modern", "modern"]
	for i in want.size():
		assert_eq(VillagerEra.era_for_stage(i), want[i], "stage %d" % i)
	assert_eq(VillagerEra.era_for_stage(-3), "medieval", "below the table")
	assert_eq(VillagerEra.era_for_stage(42), "modern", "beyond the table")
	var t := Town.new()
	t.tier = 6
	assert_eq(VillagerEra.stage_of(t), 6, "stage from the town")
	assert_eq(VillagerEra.stage_of(null), 0, "no town")


func test_town_era_and_override() -> void:
	var w := World.new()
	var a := Town.new()
	a.id = 1
	a.tier = 7
	var b := Town.new()
	b.id = 2
	b.tier = 2
	w.towns = {1: a, 2: b}
	assert_eq(VillagerEra.town_era(w, 1), "electric", "town 1")
	assert_eq(VillagerEra.town_era(w, 2), "medieval", "town 2")
	assert_eq(VillagerEra.town_era(w, 0), "electric", "homeless people follow the most advanced town")
	assert_eq(VillagerEra.town_era(null, 1), "medieval", "no world")
	VillagerEra.force_era = "industrial"
	assert_eq(VillagerEra.town_era(w, 2), "industrial", "tools can force an era")


func test_elders_may_lag_one_era() -> void:
	var lag := 0
	var n := 400
	for s in n:
		var e := VillagerEra.person_era("modern", Person.Stage.ELDER, s * 37 + 5)
		assert_true(e == "modern" or e == "electric", "one era at most (%s)" % e)
		if e == "electric":
			lag += 1
		assert_eq(VillagerEra.person_era("modern", Person.Stage.ELDER, s * 37 + 5), e, "deterministic")
		assert_eq(VillagerEra.person_era("modern", Person.Stage.ADULT, s * 37 + 5), "modern", "adults never lag")
	assert_near(float(lag) / n, VillagerEra.ELDER_LAG, 0.1, "about the lag share")
	assert_eq(VillagerEra.person_era("medieval", Person.Stage.ELDER, 1), "medieval", "no era before medieval")


func test_medieval_look_unchanged() -> void:
	for seed_value in [0, 7, 12345, -999]:
		for stage in 5:
			for sex in 2:
				var a := VillagerLook.make(stage, sex, "farmer", seed_value)
				assert_eq(a["era"], "medieval", "default era")
				assert_eq(a["cut"], "", "no cut")
				assert_eq(int(a["style"]), 0, "no style flags")
				assert_eq(a["bag"], "", "no bag")
				assert_eq(str(a), str(VillagerLook.make(stage, sex, "farmer", seed_value, "medieval")), "same as explicit medieval")


func test_era_looks_are_deterministic_and_varied() -> void:
	for era in VillagerEra.ERAS:
		var tops := {}
		var hats := {}
		for s in 60:
			for stage in 5:
				for sex in 2:
					var prof: String = PROFESSIONS[(s + stage) % PROFESSIONS.size()]
					var a := VillagerLook.make(stage, sex, prof, 1000 + s * 31, era)
					var b := VillagerLook.make(stage, sex, prof, 1000 + s * 31, era)
					assert_eq(str(a), str(b), "deterministic %s" % era)
					assert_eq(a["era"], era, "era recorded")
					assert_eq(a["skin"], VillagerLook.make(stage, sex, prof, 1000 + s * 31)["skin"], "same face and skin in every era")
					tops[(a["top"] as Color).to_html()] = true
					hats[a["hat"]] = true
		assert_true(tops.size() > 40, "%s: many shirt colours (%d)" % [era, tops.size()])
		assert_true(hats.size() >= 3, "%s: several hats (%s)" % [era, hats.keys()])


func test_jobs_and_eras_dress_differently() -> void:
	var smart := 0
	var hard := 0
	var n := 40
	for s in n:
		var m := VillagerLook.make(Person.Stage.ADULT, Person.Sex.MALE, "merchant", s, "modern")
		if int(m["style"]) & VillagerEra.F_JACKET:
			smart += 1
		var b := VillagerLook.make(Person.Stage.ADULT, Person.Sex.MALE, "builder", s, "modern")
		if b["hat"] == "hard_hat":
			hard += 1
		var e := VillagerLook.make(Person.Stage.ADULT, Person.Sex.MALE, "merchant", s, "industrial")
		assert_eq(e["outfit"], "robe", "industrial merchants in frock coats")
		assert_eq(e["cut"], "coat", "knee-length coat")
		var w := VillagerLook.make(Person.Stage.ADULT, Person.Sex.MALE, "farmer", s, "early_modern")
		assert_true(int(w["style"]) & VillagerEra.F_KNEE, "early modern breeches and stockings")
		assert_eq(VillagerLook.make(Person.Stage.ADULT, Person.Sex.FEMALE, "baker", s, "electric")["hat"], "toque", "bakers keep the toque")
		var g := VillagerLook.make(Person.Stage.ADULT, Person.Sex.FEMALE, "", s, "electric")
		assert_true(g["cut"] in ["midi", "knee", "coat"], "1920s hemlines (%s)" % g["cut"])
		assert_eq(VillagerLook.make(Person.Stage.ADULT, Person.Sex.FEMALE, "", s, "industrial")["cut"], "", "long Victorian skirts")
	assert_eq(smart, n, "modern merchants wear a jacket")
	assert_true(hard > n * 0.9, "builders wear hard hats (%d/%d)" % [hard, n])


func _check_library(lib: KitCharacterLibrary) -> void:
	var shared_meshes := {}
	for era in VillagerEra.ERAS:
		for prof in PROFESSIONS:
			for stage in 5:
				for sex in 2:
					var look := VillagerLook.make(stage, sex, prof, 500 + stage * 7 + sex * 3 + prof.length(), era)
					var rig := lib.create(look)
					assert_true(rig != null, "rig %s/%s/%d/%d" % [lib.id(), era, stage, sex])
					if rig == null:
						continue
					var body: MeshInstance3D = rig.slots["body"]
					assert_true(body.material_override == lib.material(), "shared material")
					if str(look["hat"]) != "":
						assert_true(rig.slots.has("hat"), "%s hat %s" % [era, look["hat"]])
					if str(look["bag"]) != "" and stage != Person.Stage.BABY:
						assert_true(rig.slots.has("bag"), "%s bag %s" % [era, look["bag"]])
					if int(look["style"]) != 0 or str(look["cut"]) != "":
						var arr := body.mesh.surface_get_arrays(0)
						assert_true(arr[Mesh.ARRAY_CUSTOM0] != null, "rest positions for the shader (%s)" % era)
						shared_meshes[body.mesh.get_instance_id()] = true
					rig.play("walk")
					rig.tick(0.1)
					for lod in 3:
						rig.set_lod(lod)
						assert_true(body.mesh != null, "lod %d" % lod)
					rig.free()
	# A few derived meshes serve everyone (per body and cut, not per person).
	assert_true(shared_meshes.size() < 120, "derived meshes are shared (%d)" % shared_meshes.size())


func test_every_era_assembles_on_the_kit() -> void:
	# The committed fallback bodies: what players without the licensed pack (and CI) see.
	var kit := KitCharacterLibrary.new()
	assert_true(kit.is_ready(), "kit loads")
	for h in VillagerEra.NEW_HATS:
		assert_true(kit.part_names().has("hat_" + h), "era hat %s built" % h)
	_check_library(kit)


func test_every_era_assembles_on_licensed_bodies_when_present() -> void:
	if not FileAccess.file_exists(CharacterLibrary.LICENSED_KIT + "villager_rig.json"):
		return
	var lic := KitCharacterLibrary.new(CharacterLibrary.LICENSED_KIT)
	assert_true(lic.is_ready(), "licensed bodies load")
	_check_library(lic)


func test_cuts_shorten_hems_and_keep_the_mesh() -> void:
	var kit := KitCharacterLibrary.new()
	for e in [["adult_m", "tunic", "short"], ["adult_m", "tunic", "jacket"], ["adult_m", "robe", "coat"],
			["adult_f", "dress", "knee"], ["adult_f", "dress", "midi"], ["adult_f", "dress", "pants"], ["child_f", "dress", "knee"]]:
		var base: Array = kit.body_meshes(e[0], e[1], "", 0)
		var cut: Array = kit.body_meshes(e[0], e[1], e[2], 1)
		assert_true(cut[0] != base[0], "a derived mesh for %s" % [e])
		assert_true(kit.body_meshes(e[0], e[1], e[2], 1)[0] == cut[0], "cached")
		var m := kit.measures(e[0])
		var target := VillagerCuts.cut_height(m, e[2])
		var a0 := (base[0] as Mesh).surface_get_arrays(0)
		var a1 := (cut[0] as Mesh).surface_get_arrays(0)
		var v0: PackedVector3Array = a0[Mesh.ARRAY_VERTEX]
		var v1: PackedVector3Array = a1[Mesh.ARRAY_VERTEX]
		var c: PackedFloat32Array = a1[Mesh.ARRAY_CUSTOM0]
		assert_eq(v1.size(), v0.size(), "same vertices")
		assert_eq((cut[0] as ArrayMesh).get_blend_shape_count(), (base[0] as ArrayMesh).get_blend_shape_count(), "blend shapes kept")
		var skirt_lo := INF
		var skirt_n := 0
		var moved_body := 0
		for i in v1.size():
			if c[i * 4 + 3] > 1.5:
				skirt_lo = minf(skirt_lo, v1[i].y)
				skirt_n += 1
			elif not v1[i].is_equal_approx(v0[i]) and int((a1[Mesh.ARRAY_TEX_UV2] as PackedVector2Array)[i].x + 0.5) != VillagerCuts.Z_APRON:
				moved_body += 1
		assert_true(skirt_n > 20, "skirt found %s" % [e])
		assert_true(skirt_lo >= target - 0.01, "%s hem at %.3f >= %.3f" % [e, skirt_lo, target])
		assert_eq(moved_body, 0, "only skirts and aprons move %s" % [e])


func test_portraits_fall_back_to_the_medieval_set() -> void:
	for era in VillagerEra.ERAS:
		var path := VillagerEra.portrait_path("adult_f", 3, era)
		assert_true(ResourceLoader.exists(path), "%s portrait exists (%s)" % [era, path])
		var own := "res://assets/portraits/%s/adult_f_3.png" % era
		if era != "medieval" and ResourceLoader.exists(own):
			assert_eq(path, own, "era portrait when painted")
	assert_eq(VillagerEra.portrait_path("adult_f", 3, "medieval"), "res://assets/portraits/adult_f_3.png", "medieval set")
	var p := Person.new()
	p.stage = Person.Stage.ADULT
	p.appearance_seed = 2
	VillagerEra.force_era = "modern"
	assert_eq(VillagerEra.portrait_era(p), "modern", "portrait era follows the town")
	assert_true(UiIcons.portrait(p, 48) != null, "a portrait in every era")


func test_towns_change_clothes_when_they_advance() -> void:
	var d := DemoWorld.create(3)
	var t := ValleyTerrain.new()
	t.build(d.world)
	var pv := ValleyPeople.new()
	pv.setup(d.world, t)
	var cam := Vector3(190, 60, 260)
	pv.update(0.5, 0.016, cam)
	var any: int = d.world.people.keys()[0]
	assert_eq(pv.rig_of(any).look["era"], VillagerEra.person_era("medieval", 0, 0), "medieval to start")
	for id in d.world.towns:
		(d.world.towns[id] as Town).tier = 8
	pv.update(0.5, 0.016, cam)
	var modern := 0
	for id in d.world.people:
		if pv.rig_of(id) != null and str(pv.rig_of(id).look["era"]) != "medieval":
			modern += 1
	assert_true(modern <= ValleyPeople.MAX_NEW_PER_FRAME, "a few change per frame (%d)" % modern)
	for i in d.world.people.size():
		pv.update(0.5, 0.016, cam)
	for id in d.world.people:
		var p: Person = d.world.people[id]
		assert_eq(pv.rig_of(id).look["era"], VillagerEra.person_era("modern", p.stage, p.appearance_seed), "everyone dressed for the new era")
	assert_eq(pv.get_child_count(), d.world.people.size(), "still one rig per person")
	pv.free()
	t.free()
