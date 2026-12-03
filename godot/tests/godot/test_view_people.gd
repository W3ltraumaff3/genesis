extends TestCase
## Villager characters (headless): appearance is deterministic and matches the
## register portrait, every stage/sex/profession assembles, every SIM hint
## maps to a clip the library has, props and LODs exist, and ValleyPeople
## keeps one rig per person.

const AREAS := ["view", "people"]

const PROFESSIONS := ["", "farmer", "woodcutter", "builder", "miner", "craftsman", "merchant", "baker", "healer", "priest", "teacher"]


func _kit() -> KitCharacterLibrary:
	var k := KitCharacterLibrary.new()
	assert_true(k.is_ready(), "villager kit loads")
	return k


func test_kit_resources_exist() -> void:
	for f in ["villager_anims.glb", "villager_parts.glb", "villager_faces.png", "villager_rig.json"]:
		assert_true(ResourceLoader.exists(KitCharacterLibrary.DIR + f) or FileAccess.file_exists(KitCharacterLibrary.DIR + f), "kit file %s" % f)
	var k := _kit()
	for v in ["adult_m", "adult_f", "elder_m", "elder_f", "child_m", "child_f", "baby"]:
		assert_true(k.variants().has(v), "variant %s" % v)
		assert_true(ResourceLoader.exists(KitCharacterLibrary.DIR + "villager_%s.glb" % v), "glb for %s" % v)
	for prop in VillagerAnimMap.HAND_PROPS + VillagerAnimMap.CARRY_PROPS:
		assert_true(k.part_names().has("prop_" + prop), "prop %s" % prop)
	for g in VillagerLook.PORTRAITS:
		for e in VillagerLook.PORTRAITS[g]:
			var d: Dictionary = e
			if str(d.get("hair", "")) != "":
				assert_true(k.part_names().has("hair_" + str(d["hair"])), "hair %s" % d["hair"])
			if d.has("hat"):
				assert_true(k.part_names().has("hat_" + str(d["hat"])), "hat %s" % d["hat"])
			if d.has("beard"):
				assert_true(k.part_names().has("beard_" + str(d["beard"])), "beard %s" % d["beard"])
	for prof in VillagerLook.PROFESSION:
		var h := str((VillagerLook.PROFESSION[prof] as Dictionary).get("hat", ""))
		if h != "":
			assert_true(k.part_names().has("hat_" + h), "profession hat %s" % h)


func test_every_hint_maps_to_a_clip() -> void:
	var k := _kit()
	for clip in VillagerAnimMap.CLIPS:
		assert_true(k.clip_length(clip) > 0.1, "kit has clip %s" % clip)
	for hint in VillagerAnimMap.HINTS:
		for stage in 5:
			for moving in [false, true]:
				for good in ["", "wood", "stone", "grain", "tools"]:
					for baby in [false, true]:
						var m := VillagerAnimMap.resolve(hint, stage, "farmer", moving, 1.4, good, baby, stage == Person.Stage.ELDER)
						var clip: String = m["clip"]
						assert_true(VillagerAnimMap.CLIPS.has(clip), "%s -> %s is canonical" % [hint, clip])
						assert_true(k.clip_length(clip) > 0.0, "clip %s exists" % clip)
						var hand: String = m["hand"]
						var carry: String = m["carry"]
						assert_true(hand == "" or VillagerAnimMap.HAND_PROPS.has(hand), "hand prop %s" % hand)
						assert_true(carry == "" or VillagerAnimMap.CARRY_PROPS.has(carry), "carry prop %s" % carry)
	assert_eq(VillagerAnimMap.resolve("work_axe", 3, "woodcutter", false, 0.0, "", false, false)["hand"], "axe", "woodcutters swing an axe")
	assert_eq(VillagerAnimMap.resolve("walk", 3, "", true, 1.3, "wood", false, false)["clip"], "shoulder_walk", "logs on the shoulder")
	assert_eq(VillagerAnimMap.resolve("walk", 3, "", true, 1.3, "", true, false)["carry"], "baby", "baby in the arms")
	assert_eq(VillagerAnimMap.resolve("walk", 4, "", true, 1.0, "", false, true)["clip"], "cane_walk", "elder with a cane")
	assert_eq(VillagerAnimMap.resolve("walk", 3, "", true, 5.0, "", false, false)["clip"], "run", "fast walkers run")
	assert_true(bool(VillagerAnimMap.resolve("sleep", 3, "", false, 0.0, "", false, false)["eyes_closed"]), "sleepers close their eyes")
	assert_eq(VillagerAnimMap.resolve("play", 1, "", true, 1.0, "", false, false)["clip"], "play_skip", "children skip")


func test_look_is_deterministic_and_matches_portrait() -> void:
	for seed_value in [0, 7, 12345, -999, 2147483647]:
		for stage in 5:
			for sex in 2:
				var a := VillagerLook.make(stage, sex, "farmer", seed_value)
				var b := VillagerLook.make(stage, sex, "farmer", seed_value)
				assert_eq(str(a), str(b), "deterministic look")
				var group := UiIcons.portrait_group(stage, sex)
				var n := 1 + (absi(seed_value) % UiIcons.PORTRAIT_VARIANTS)
				assert_eq(a["portrait"], "%s_%d" % [group, n], "same portrait as the UI")
				var pt: Dictionary = (VillagerLook.PORTRAITS[group] as Array)[n - 1]
				assert_eq(a["skin"], VillagerLook.SKIN[int(pt["skin"])], "skin from the portrait")
	var baker := VillagerLook.make(Person.Stage.ADULT, Person.Sex.MALE, "baker", 5)
	assert_eq(baker["hat"], "toque", "bakers wear a toque")
	assert_eq(int(baker["apron"]), 3, "bakers wear a full apron")
	assert_eq(VillagerLook.make(Person.Stage.ADULT, Person.Sex.FEMALE, "priest", 3)["outfit"], "robe", "priests wear robes")
	var kid := VillagerLook.make(Person.Stage.CHILD, Person.Sex.MALE, "", 4)
	assert_eq(kid["variant"], "child_m", "children use the child body")
	assert_eq(kid["beard"], "", "no beards on children")


func test_assembly_for_every_stage_sex_profession() -> void:
	var k := _kit()
	for prof in PROFESSIONS:
		for stage in 5:
			for sex in 2:
				var look := VillagerLook.make(stage, sex, prof, 1000 + stage * 7 + sex)
				var rig := k.create(look)
				assert_true(rig != null, "rig %s/%d/%d" % [prof, stage, sex])
				if rig == null:
					continue
				assert_true(rig.skeleton != null and rig.skeleton.find_bone("Head") >= 0, "skeleton with a head")
				var body: MeshInstance3D = rig.slots.get("body")
				assert_true(body != null and body.mesh != null and body.skin != null, "skinned body")
				rig.play("walk")
				rig.tick(0.1)
				for lod in 3:
					rig.set_lod(lod)
					assert_true(body.mesh != null, "lod %d mesh" % lod)
				if stage == Person.Stage.CHILD:
					assert_true(rig.skeleton.get_bone_rest(rig.skeleton.find_bone("Hips")).origin.y < 0.7, "children are smaller")
				rig.free()


func test_lods_get_lighter() -> void:
	var k := _kit()
	var rig := k.create(VillagerLook.make(Person.Stage.ADULT, Person.Sex.FEMALE, "", 1))
	var body: MeshInstance3D = rig.slots["body"]
	var counts: Array[int] = []
	for lod in 3:
		rig.set_lod(lod)
		counts.append(body.mesh.surface_get_array_index_len(0))
	assert_true(counts[0] > counts[1] and counts[1] > counts[2], "lod triangle counts fall %s" % [counts])
	assert_true(counts[0] / 3 <= 4500, "lod0 within budget (%d tris)" % (counts[0] / 3))
	for key in ["build_slim", "build_heavy", "build_strong", "build_curvy"]:
		assert_true(body.find_blend_shape_by_name(key) >= 0, "body-type shape key %s" % key)
	rig.free()


func test_props_and_animation_pose() -> void:
	var k := _kit()
	var rig := k.create(VillagerLook.make(Person.Stage.ADULT, Person.Sex.MALE, "woodcutter", 3))
	rig.set_hand("axe")
	rig.set_carry("logs")
	assert_true(rig.slots.has("hand") and rig.slots.has("carry"), "props attached")
	rig.set_hand("")
	assert_false(rig.slots.has("hand"), "prop removed")
	var hips := rig.skeleton.find_bone("Hips")
	rig.play("sit")
	rig.tick(0.5)
	var sit_y := rig.skeleton.get_bone_pose_position(hips).y
	rig.play("idle", 1.0, 0.0)
	rig.tick(0.5)
	var stand_y := rig.skeleton.get_bone_pose_position(hips).y
	assert_true(sit_y < stand_y - 0.2, "sitting lowers the hips (%.2f < %.2f)" % [sit_y, stand_y])
	var head := rig.skeleton.find_bone("Head")
	assert_near(rig.skeleton.get_bone_pose_scale(head).x, 1.0, 0.001, "adult head scale survives animation")
	rig.free()
	var child := k.create(VillagerLook.make(Person.Stage.CHILD, Person.Sex.FEMALE, "", 3))
	child.play("walk")
	child.tick(0.3)
	var ch := child.skeleton.find_bone("Head")
	assert_true(child.skeleton.get_bone_pose_scale(ch).x < 0.95, "child head bone scale kept")
	child.free()


func test_pack_adapter_with_kit_files() -> void:
	# A pack config that points at our own kit files exercises the generic path.
	var cfg := {
		"id": "test",
		"variants": {"adult_m": {"scene": KitCharacterLibrary.DIR + "villager_adult_m.glb"},
			"adult_f": {"scene": KitCharacterLibrary.DIR + "villager_adult_f.glb"},
			"child_f": {"use": "adult_f", "scale": 0.6, "head_scale": 1.2}},
		"animations": {"source": "kit"},
		"hide": ["adult_m_robe_lod0", "adult_m_robe_lod1", "adult_m_robe_lod2", "adult_m_tunic_lod1", "adult_m_tunic_lod2"],
		"tint": {"top": ["adult_m_tunic_lod0"]},
		"props": "kit",
	}
	var pack := PackCharacterLibrary.new(cfg)
	assert_true(pack.is_ready(), "pack adapter loads")
	var rig := pack.create(VillagerLook.make(Person.Stage.ADULT, Person.Sex.MALE, "farmer", 9))
	assert_true(rig != null and rig.skeleton != null, "pack rig")
	assert_true(pack.anim_name(rig, "walk") != "", "pack maps walk")
	assert_true(pack.anim_name(rig, "carry_walk") != "", "pack maps carry_walk")
	rig.play("walk")
	rig.tick(0.2)
	rig.set_hand("hoe")
	assert_true(rig.slots.has("hand"), "pack attaches kit props")
	rig.free()
	assert_true(PackCharacterLibrary.new({}).is_ready() == false, "empty config is not ready")


func test_people_rigs_follow_world() -> void:
	var d := DemoWorld.create(3)
	var t := ValleyTerrain.new()
	t.build(d.world)
	var pv := ValleyPeople.new()
	pv.setup(d.world, t)
	pv.update(0.5, 0.016, Vector3(190, 60, 260))
	assert_eq(pv.get_child_count(), d.world.people.size(), "one rig per person")
	var any_id: int = d.world.people.keys()[0]
	assert_true(pv.rig_of(any_id) != null, "rigs are CharacterRigs")
	# A baby next to a parent is carried, not drawn on its own.
	var parent: Person = d.world.people[any_id]
	parent.anim = "idle"
	parent.inside = 0
	var baby := Person.new()
	baby.id = d.world.new_id()
	baby.stage = Person.Stage.BABY
	baby.parent_ids = PackedInt32Array([parent.id])
	baby.pos = parent.pos
	baby.prev_pos = parent.pos
	baby.appearance_seed = 77
	d.world.people[baby.id] = baby
	pv.update(0.5, 0.016, Vector3(190, 60, 260))
	assert_true(pv.holders().has(parent.id), "parent holds the baby")
	assert_eq(pv.rig_of(parent.id).carry, "baby", "baby bundle in the arms")
	pv.set_highlight(parent.id, 1.0)
	d.world.people.erase(baby.id)
	pv.update(0.5, 0.016, Vector3(190, 60, 260))
	assert_eq(pv.get_child_count(), d.world.people.size(), "rig removed with the person")
	pv.free()
	t.free()


class FakeAudio:
	extends Node
	var steps: Array = []
	var sfx: Array = []

	func footstep(pos: Vector3, ground: int, gait: String = "walk") -> Node:
		steps.append([pos, ground, gait])
		return null

	func play_sfx(name: String, _pos: Vector3) -> void:
		sfx.append(name)


func test_footsteps_and_work_sounds() -> void:
	assert_true(ValleyPeople._crossed(0.9, 0.1, 0.0), "wrap crosses phase 0")
	assert_true(ValleyPeople._crossed(0.4, 0.6, 0.5), "crosses 0.5")
	assert_false(ValleyPeople._crossed(0.1, 0.3, 0.5), "no crossing")
	var d := DemoWorld.create(3)
	var t := ValleyTerrain.new()
	t.build(d.world)
	var pv := ValleyPeople.new()
	var fa := FakeAudio.new()
	pv.audio = fa
	pv.setup(d.world, t)
	var walker: Person = null
	var worker: Person = null
	for id in d.world.people:
		var p: Person = d.world.people[id]
		if p.anim == "work_axe" and worker == null:
			worker = p
		elif p.stage == Person.Stage.ADULT and walker == null and p.anim != "work_axe":
			walker = p
	walker.anim = "walk"
	walker.carry_good = ""
	var cam := Vector3(walker.pos.x * 2.0 + 1.0, 20.0, walker.pos.y * 2.0 + 8.0)
	for i in 90:
		walker.prev_pos = walker.pos
		walker.pos += Vector2(0.02, 0.0)
		pv.update(1.0, 1.0 / 30.0, cam)
	assert_true(fa.steps.size() >= 2, "walking plants feet (%d steps)" % fa.steps.size())
	if not fa.steps.is_empty():
		assert_eq(fa.steps[0][2], "walk", "walk gait")
		assert_true(int(fa.steps[0][1]) >= 0, "ground id")
	pv.free()
	fa.free()
	t.free()


func test_licensed_bodies_when_present() -> void:
	# Purchased bodies are optional (gitignored); when converted they must assemble like the kit.
	if not FileAccess.file_exists(CharacterLibrary.LICENSED_KIT + "villager_rig.json"):
		return
	var lic := KitCharacterLibrary.new(CharacterLibrary.LICENSED_KIT)
	assert_true(lic.is_ready(), "licensed bodies load")
	assert_eq(lic.id(), "licensed", "library id")
	for stage in 5:
		for sex in 2:
			for body in ["", "strong", "fat"]:
				var look := VillagerLook.make(stage, sex, "farmer", 300 + stage)
				look["body"] = body
				var rig := lic.create(look)
				assert_true(rig != null and rig.slots.has("body"), "licensed rig %d/%d/%s" % [stage, sex, body])
				rig.play("walk")
				rig.tick(0.2)
				rig.set_expression({"expr_smile": 1.0})
				rig.free()
	var adult := lic.create(VillagerLook.make(Person.Stage.ADULT, Person.Sex.MALE, "", 1))
	var b: MeshInstance3D = adult.slots["body"]
	assert_true(b.find_blend_shape_by_name("expr_smile") >= 0, "expression shape keys on the near LOD")
	var acc := adult.skeleton.get_bone_pose_scale(adult.skeleton.find_bone("HeadAcc"))
	assert_true(acc.x > 0.5 and acc.x < 1.5, "hair kit fitted to the head (%s)" % acc)
	adult.free()


func test_expression_from_mood() -> void:
	assert_true(float(ValleyPeople.expression(95.0, "idle", 0.0)["expr_smile"]) > 0.8, "happy villagers smile")
	assert_true(float(ValleyPeople.expression(10.0, "idle", 0.0)["expr_sad"]) > 0.9, "unhappy villagers frown")
	assert_true(ValleyPeople.expression(50.0, "sleep", 0.0).is_empty(), "sleepers are neutral")


func test_alerts_are_few_and_focused() -> void:
	var d := DemoWorld.create(3)
	var t := ValleyTerrain.new()
	t.build(d.world)
	var pv := ValleyPeople.new()
	pv.setup(d.world, t)
	for id in d.world.people:
		var p: Person = d.world.people[id]
		p.needs["hunger"] = 5.0
	var cam := Vector3(d.world.size, 40.0, d.world.size)
	pv.update(0.5, 0.016, cam)
	assert_true(pv.visible_alerts() <= ValleyPeople.MAX_ALERTS, "at most %d alerts (%d)" % [ValleyPeople.MAX_ALERTS, pv.visible_alerts()])
	pv.show_alerts = false
	pv.update(0.5, 1.1, cam)
	assert_eq(pv.visible_alerts(), 0, "toggle hides alerts")
	pv.free()
	t.free()


func test_alert_badges() -> void:
	for kind in AlertBadges.KINDS:
		var img := AlertBadges.paint(kind)
		assert_eq(img.get_width(), AlertBadges.SIZE, "badge %s size" % kind)
		assert_true(img.get_pixel(64, 64).a > 0.9, "badge %s is filled" % kind)
		assert_true(img.get_pixel(2, 2).a < 0.05, "badge %s is round" % kind)
	assert_true(AlertBadges.texture("food") == AlertBadges.texture("food"), "badges are cached")
	var p := Person.new()
	p.leaving = true
	var pv := ValleyPeople.new()
	pv.world = World.new()
	assert_eq(pv.alert_for(p), "leaving", "emigrants get the leaving badge")
	pv.free()
