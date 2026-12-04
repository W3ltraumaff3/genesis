extends TestCase
## VIEW performance logic (docs/specs/graphics.md): GPU budget controller and
## when it applies, background frame rate, preset recommendation, resolution
## adjustment, first-minute advisor, and the frame-spread world updates
## (terrain, trees, buildings, villagers) giving the same result as the
## all-at-once path.

const AREAS := ["view"]

const FRAME := 1000.0 / 60.0
const Settings_ := preload("res://src/autoload/settings.gd")

static var _demo: DemoWorld


func _world() -> World:
	if _demo == null:
		_demo = DemoWorld.create(5)
	return _demo.world


# --- GPU budget ---------------------------------------------------------------

## Runs the controller against a GPU whose cost is `full_ms` at scale 1 and all
## effects on (cost ~ scale^2, effects take their EFFECT_COST share).
func _simulate(b: GpuBudget, full_ms: float, secs: float) -> void:
	var t := 0.0
	while t < secs:
		var ms := full_ms * b.scale * b.scale
		for i in b.effect_level:
			ms *= 1.0 - float(GpuBudget.EFFECT_COST[GpuBudget.EFFECTS[i]])
		b.update(ms, 1.0 / 60.0, FRAME)
		t += 1.0 / 60.0


func test_budget_off_leaves_the_preset_alone() -> void:
	var b := GpuBudget.new()
	b.configure("off", 1.0)
	assert_false(b.update(30.0, 0.016, FRAME), "off never changes anything")
	var p := GraphicsPresets.params("high")
	assert_eq(b.apply(p), p, "off applies the preset unchanged")


func test_budget_targets() -> void:
	assert_near(GpuBudget.target_for("balanced", FRAME), 10.0, 0.01)
	assert_near(GpuBudget.target_for("strong", FRAME), 6.667, 0.01)
	assert_near(GpuBudget.target_for("balanced", 1000.0 / 30.0), 20.0, 0.01, "follows the cap")


func test_budget_scales_down_before_effects() -> void:
	var b := GpuBudget.new()
	b.configure("balanced", 1.0)
	_simulate(b, 14.0, 6.0)
	assert_true(b.scale < 1.0 and b.scale >= GpuBudget.SOFT_FLOOR - 0.001, "resolution first (scale %.2f)" % b.scale)
	assert_eq(b.effect_level, 0, "no effect touched while the resolution suffices")
	var ms := 14.0 * b.scale * b.scale
	assert_true(ms <= b.target_ms * GpuBudget.OVER, "settles within the budget (%.1f ms)" % ms)
	var q := b.apply(GraphicsPresets.params("high"))
	assert_eq(int(q["scaling_mode"]), Viewport.SCALING_3D_MODE_FSR, "upscales with FSR below 1.0")
	assert_true(bool(q["sdfgi"]) and bool(q["ssil"]), "effects kept")


func test_budget_steps_effects_then_floor_then_restores() -> void:
	var b := GpuBudget.new()
	b.configure("strong", 1.0)
	_simulate(b, 40.0, 30.0)
	assert_eq(b.effect_level, GpuBudget.EFFECTS.size(), "every effect stepped down under heavy load")
	assert_near(b.scale, GpuBudget.MIN_SCALE, 0.001, "then the minimum scale")
	var q := b.apply(GraphicsPresets.params("high"))
	assert_false(bool(q["ssil"]), "ssil off")
	assert_false(bool(q["ssao"]), "ssao off")
	assert_true(float(q["shadow_distance"]) < float(GraphicsPresets.params("high")["shadow_distance"]), "shorter shadows")
	# Never a switch that recompiles shaders (a frame stall of most of a second).
	assert_true(bool(q["sdfgi"]) and bool(q["volumetric_fog"]), "GI and fog untouched")
	assert_eq(int(q["soft_shadows"]), int(GraphicsPresets.params("high")["soft_shadows"]), "shadow filter untouched")
	assert_eq(int(q["msaa"]), int(GraphicsPresets.params("high")["msaa"]), "the core look stays")
	assert_eq(float(q["foliage_density"]), float(GraphicsPresets.params("high")["foliage_density"]), "foliage stays")
	# The load goes away (the model finished): everything comes back.
	_simulate(b, 3.0, 40.0)
	assert_eq(b.effect_level, 0, "effects restored")
	assert_near(b.scale, 1.0, 0.001, "full resolution again")


func test_budget_does_not_oscillate() -> void:
	var b := GpuBudget.new()
	b.configure("balanced", 1.0)
	_simulate(b, 13.0, 8.0)
	var changes := 0
	var t := 0.0
	while t < 20.0:
		if b.update(13.0 * b.scale * b.scale, 1.0 / 60.0, FRAME):
			changes += 1
		t += 1.0 / 60.0
	assert_eq(changes, 0, "steady load, steady settings")


func test_budget_never_above_preset_scale() -> void:
	var b := GpuBudget.new()
	b.configure("balanced", 0.77)
	_simulate(b, 1.0, 10.0)
	assert_near(b.scale, 0.77, 0.001)


func test_budget_applies_only_with_a_local_ai_this_instance_runs() -> void:
	var local := {"provider": "ollama", "endpoint": "http://127.0.0.1:11434"}
	assert_eq(Settings_.resolve_gpu_room("auto", local, true), "balanced", "solo/host with a local model")
	assert_eq(Settings_.resolve_gpu_room("auto", local, false), "off", "a network client never runs the AI")
	assert_eq(Settings_.resolve_gpu_room("auto", {"provider": "disabled", "endpoint": "http://127.0.0.1:11434"}, true), "off", "AI off")
	assert_eq(Settings_.resolve_gpu_room("auto", {"provider": "openai", "endpoint": "https://api.example.org/v1"}, true), "off", "remote model")
	assert_eq(Settings_.resolve_gpu_room("auto", {"provider": "openai", "endpoint": "http://192.168.1.20:8080/v1"}, true, ["192.168.1.20"]), "balanced", "this PC's LAN address")
	assert_eq(Settings_.resolve_gpu_room("auto", {"provider": "ollama", "endpoint": "http://192.168.1.99:11434"}, true, ["192.168.1.20"]), "off", "another PC")
	assert_eq(Settings_.resolve_gpu_room("strong", {"provider": "disabled"}, false), "strong", "an explicit choice wins")
	assert_eq(Settings_.resolve_gpu_room("off", local, true), "off")
	assert_eq(Settings_.resolve_gpu_room("bogus", local, true), "off")


func test_local_endpoints() -> void:
	for e in ["http://localhost:11434", "http://127.0.0.1:11434/api", "http://[::1]:11434", "localhost", "https://127.0.0.2"]:
		assert_true(Settings_.is_local_endpoint(e), e)
	for e in ["http://10.0.0.5:11434", "https://api.example.org", ""]:
		assert_false(Settings_.is_local_endpoint(e), e)


func test_background_frame_rate() -> void:
	assert_eq(Settings_.background_cap(true, true, false), 0, "in front: the normal cap")
	assert_eq(Settings_.background_cap(true, false, false), Settings_.BACKGROUND_FPS)
	assert_eq(Settings_.background_cap(true, false, true), Settings_.MINIMIZED_FPS)
	assert_eq(Settings_.background_cap(false, false, true), 0, "setting off")
	assert_true(Settings_.BACKGROUND_FPS > 0 and Settings_.BACKGROUND_FPS <= 60)
	assert_true(Settings_.MINIMIZED_FPS > 0 and Settings_.MINIMIZED_FPS <= Settings_.BACKGROUND_FPS)


func test_settings_graphics_defaults_and_round_trip() -> void:
	var s: Node = load("res://src/autoload/settings.gd").new()
	assert_eq(str(s.get("gpu_room")), "auto")
	assert_true(bool(s.get("background_fps")))
	s.free()


# --- presets ------------------------------------------------------------------

func test_recommendation_by_adapter() -> void:
	var D := RenderingDevice
	# [adapter, type, screen height, preset, render height (0 = native)]
	var cases := [
		["AMD Radeon RX 9070 XT", D.DEVICE_TYPE_DISCRETE_GPU, 2160, "high", 0],
		["NVIDIA GeForce RTX 3060", D.DEVICE_TYPE_DISCRETE_GPU, 2160, "high", 1440],
		["NVIDIA GeForce RTX 3060", D.DEVICE_TYPE_DISCRETE_GPU, 1440, "high", 0],
		["AMD Radeon RX 7600", D.DEVICE_TYPE_DISCRETE_GPU, 1080, "high", 0],
		["NVIDIA GeForce GTX 1060 6GB", D.DEVICE_TYPE_DISCRETE_GPU, 1080, "medium", 0],
		["NVIDIA GeForce GTX 1060 6GB", D.DEVICE_TYPE_DISCRETE_GPU, 2160, "medium", 1080],
		["Radeon RX 580 Series", D.DEVICE_TYPE_DISCRETE_GPU, 1440, "medium", 1080],
		["AMD Radeon RX 6500 XT", D.DEVICE_TYPE_DISCRETE_GPU, 1080, "medium", 0],
		["Intel(R) Iris(R) Xe Graphics", D.DEVICE_TYPE_INTEGRATED_GPU, 1080, "low", 800],
		["Intel(R) UHD Graphics 770", D.DEVICE_TYPE_INTEGRATED_GPU, 1080, "low", 800],
		["AMD Radeon 780M Graphics", D.DEVICE_TYPE_INTEGRATED_GPU, 1080, "low", 800],
		["AMD Custom GPU 0405", D.DEVICE_TYPE_INTEGRATED_GPU, 800, "low", 0],
		["Some Future GPU 9000", D.DEVICE_TYPE_DISCRETE_GPU, 1080, "high", 0],
		["Some Future GPU 9000", D.DEVICE_TYPE_INTEGRATED_GPU, 1080, "low", 800],
		["Mystery adapter", D.DEVICE_TYPE_OTHER, 1080, "medium", 0],
		["llvmpipe (LLVM 15.0.7, 256 bits)", D.DEVICE_TYPE_CPU, 1080, "low", 800],
		["NVIDIA GeForce RTX 4090", D.DEVICE_TYPE_INTEGRATED_GPU, 1080, "low", 800],
	]
	for c in cases:
		var r := GraphicsPresets.recommend({"name": c[0], "type": c[1], "height": c[2], "method": "forward_plus"})
		assert_eq(str(r["preset"]), str(c[3]), "%s at %dp" % [c[0], c[2]])
		assert_eq(int(r["render_height"]), int(c[4]), "%s render height at %dp" % [c[0], c[2]])
	var compat := GraphicsPresets.recommend({"name": "NVIDIA GeForce RTX 4090", "type": D.DEVICE_TYPE_DISCRETE_GPU, "height": 1080, "method": "gl_compatibility"})
	assert_eq(str(compat["preset"]), "low", "the Compatibility fallback renderer runs Low")
	assert_eq(GraphicsPresets.describe("high", 1440, 2160), "High at 1440p (upscaled to 4K)")
	assert_eq(GraphicsPresets.describe("medium", 0, 1080), "Medium")


func test_render_height_scales_the_3d_view() -> void:
	var p := GraphicsPresets.params("high")
	p["render_height"] = 1440
	var q := GraphicsPresets.for_resolution(p, 3840 * 2160, 2160)
	assert_near(float(q["render_scale"]), 1440.0 / 2160.0, 0.001, "1440p on a 4K window")
	assert_eq(int(q["scaling_mode"]), Viewport.SCALING_3D_MODE_FSR, "upscaled with FSR")
	assert_true(bool(q["gi_half_res"]), "thresholds see the 1440p render")
	assert_eq(int(q["soft_shadows"]), int(p["soft_shadows"]), "a 1440p render is not 4K")
	var native := GraphicsPresets.for_resolution(p, 2560 * 1440, 1440)
	assert_near(float(native["render_scale"]), 1.0, 0.001, "no upscaling at native")


func test_lighter_preset() -> void:
	assert_eq(GraphicsPresets.lighter("ultra"), "high")
	assert_eq(GraphicsPresets.lighter("medium"), "low")
	assert_eq(GraphicsPresets.lighter("low"), "")


func test_resolution_adjustment() -> void:
	var high := GraphicsPresets.params("high")
	assert_eq(GraphicsPresets.for_resolution(high, 1920 * 1080), high, "up to 1080p the preset applies unchanged")
	var at_1440 := GraphicsPresets.for_resolution(high, 2560 * 1440)
	assert_true(bool(at_1440["gi_half_res"]), "GI at half resolution above 1080p")
	assert_eq(int(at_1440["soft_shadows"]), int(high["soft_shadows"]), "shadow filter unchanged up to 1440p")
	var at_4k := GraphicsPresets.for_resolution(high, 3840 * 2160)
	assert_true(bool(at_4k["gi_half_res"]), "GI at half resolution on 4K")
	assert_eq(int(at_4k["soft_shadows"]), int(high["soft_shadows"]) - 1, "soft shadows one step lower")
	var low4k := GraphicsPresets.for_resolution(GraphicsPresets.params("low"), 3840 * 2160)
	assert_eq(int(low4k["soft_shadows"]), int(GraphicsPresets.params("low")["soft_shadows"]), "never below Low")


func test_presets_get_lighter() -> void:
	var order := ["low", "medium", "high", "ultra"]
	for i in range(1, order.size()):
		var a := GraphicsPresets.params(order[i - 1])
		var b := GraphicsPresets.params(order[i])
		assert_true(float(a["foliage_density"]) <= float(b["foliage_density"]), "foliage %s <= %s" % [order[i - 1], order[i]])
		assert_true(float(a["grass_distance"]) <= float(b["grass_distance"]), "grass distance")
		assert_true(float(a["shadow_distance"]) <= float(b["shadow_distance"]), "shadow distance")
		assert_true(int(a["night_lights"]) <= int(b["night_lights"]), "night lights")
	var low := GraphicsPresets.params("low")
	for k in ["sdfgi", "ssil", "ssao", "volumetric_fog"]:
		assert_false(bool(low[k]), "Low has no %s" % k)


func test_perf_advisor() -> void:
	var a := PerfAdvisor.new()
	var tip := ""
	for i in 40 * 61:   # 40 fps, GPU-bound, for a minute
		tip = a.feed(0.025, 23.0, 60, "high", true)
		if tip != "":
			break
	assert_eq(tip, "medium", "suggests the next lighter preset")
	assert_true(a.done)
	assert_eq(a.feed(0.025, 23.0, 60, "high", true), "", "once per session")
	var cpu := PerfAdvisor.new()
	tip = ""
	for i in 40 * 61:   # 40 fps but the GPU idles: the CPU holds it back
		tip = cpu.feed(0.025, 6.0, 60, "high", true)
	assert_eq(tip, "", "no tip when the processor is the bottleneck")
	var fast := PerfAdvisor.new()
	tip = ""
	for i in 60 * 61:
		tip = fast.feed(1.0 / 60.0, 9.0, 60, "high", true)
	assert_eq(tip, "", "no tip at the cap")
	var idle := PerfAdvisor.new()
	for i in 40 * 120:
		tip = idle.feed(0.025, 23.0, 60, "high", false)
	assert_false(idle.done, "menus, pauses and the background do not count")


# --- frame-spread world updates --------------------------------------------------

func test_sliced_ground_matches_immediate() -> void:
	var w := _world()
	var t := ValleyTerrain.new()
	t.build(w)
	var i := w.index(40, 40)
	var before := w.ground[i]
	w.ground[i] = World.Ground.DIRT if before != World.Ground.DIRT else World.Ground.GRASS
	t.request_ground_update()
	assert_true(t.ground_busy(), "a ground change rebuilds the base layer in slices")
	var frames := 0
	while t.process_ground():
		frames += 1
	assert_true(frames >= 2, "spread over frames (%d)" % frames)
	var sliced0 := t.splat0.get_data()
	var sliced_f := t.foliage.get_data()
	t.update_ground()
	assert_eq(sliced0, t.splat0.get_data(), "same splat as the all-at-once path")
	assert_eq(sliced_f, t.foliage.get_data(), "same foliage as the all-at-once path")
	t.request_ground_update()
	assert_false(t.ground_busy(), "a structure-only change needs no base rebuild")
	w.ground[i] = before
	t.update_ground()
	t.free()


func test_tree_rebuild_is_incremental_and_keeps_the_horizon() -> void:
	var w := _world()
	var t := ValleyTerrain.new()
	t.build(w)
	var n := ValleyNature.new()
	n.build(w, t)
	var horizon := n.get_node("HorizonForest")
	var horizon_count := horizon.get_child_count()
	assert_true(horizon_count > 0, "horizon forest built")
	var full_cells := n.rebuilt_cells
	var tile := w.tree_tiles[10]
	var kind := w.tree_kinds[10]
	w.tree_tiles.remove_at(10)
	w.tree_kinds.remove_at(10)
	n.refresh_masks()
	assert_true(n.tree_job_running(), "felling starts a sliced rebuild")
	var frames := 0
	while n.process_trees():
		frames += 1
	assert_true(frames >= 1)
	assert_true(n.rebuilt_cells >= 1 and n.rebuilt_cells <= 2, "only the felled tree's cell is rebuilt (%d of %d)" % [n.rebuilt_cells, full_cells])
	assert_true(is_instance_valid(horizon) and horizon.get_child_count() == horizon_count, "horizon forest survives")
	w.tree_tiles.insert(10, tile)
	w.tree_kinds.insert(10, kind)
	n.refresh_masks()
	while n.process_trees():
		pass
	n.free()
	t.free()


func test_building_rebuilds_are_spread() -> void:
	var w := _world()
	var t := ValleyTerrain.new()
	t.build(w)
	var b := ValleyBuildings.new()
	b.setup(w, t)
	var changed: Array = []
	for id in World.sorted_ids(w.structures):
		var st: Structure = w.structures[id]
		if not ViewCatalog.is_road(st.type) and changed.size() < 3:
			st.variant_seed += 1
			changed.append(id)
	b.sync(0.0)
	var rounds := 1
	while b.sync_pending(0.0):
		rounds += 1
	assert_eq(rounds, changed.size(), "one rebuild per frame with no budget left")
	for id in changed:
		var st: Structure = w.structures[id]
		st.variant_seed -= 1
	b.sync()
	b.free()
	t.free()


func test_new_villagers_are_spread_over_frames() -> void:
	var d := DemoWorld.create(3)
	var t := ValleyTerrain.new()
	t.build(d.world)
	var pv := ValleyPeople.new()
	pv.setup(d.world, t)
	pv.update(0.5, 0.016, Vector3(190, 60, 260))
	var first := pv.get_child_count()
	assert_eq(first, d.world.people.size(), "the first frame builds everyone")
	var any: Person = d.world.people[d.world.people.keys()[0]]
	for k in 7:
		var p := Person.new()
		p.id = d.world.new_id()
		p.stage = Person.Stage.ADULT
		p.pos = any.pos
		p.prev_pos = any.pos
		p.appearance_seed = 100 + k
		d.world.people[p.id] = p
	pv.update(0.5, 0.016, Vector3(190, 60, 260))
	assert_eq(pv.get_child_count(), first + ValleyPeople.MAX_NEW_PER_FRAME, "a few newcomers per frame")
	pv.update(0.5, 0.016, Vector3(190, 60, 260))
	pv.update(0.5, 0.016, Vector3(190, 60, 260))
	assert_eq(pv.get_child_count(), d.world.people.size(), "everyone after a few frames")
	pv.free()
	t.free()


func test_shadow_range_follows_the_camera() -> void:
	var valley: Script = load("res://src/view/valley.gd")
	assert_near(valley.call("shadow_range", 200.0, 320.0), 320.0, 0.01, "zoomed out: the preset's distance")
	var mid: float = valley.call("shadow_range", 95.0, 320.0)
	assert_true(mid > 180.0 and mid < 320.0, "strategy view in between (%.0f)" % mid)
	assert_near(valley.call("shadow_range", 10.0, 320.0), 80.0, 0.01, "close up: tight, crisp cascades")
	assert_near(valley.call("shadow_range", 10.0, 60.0), 60.0, 0.01, "never above the preset")


func test_settings_load_without_a_graphics_section() -> void:
	# A fresh profile (other sections only) loads without engine errors and
	# leaves the preset to the first-run recommendation. A file in the system
	# temp folder: never the player's own profile.
	var tmp := OS.get_environment("TEMP")
	if tmp == "":
		tmp = "/tmp"
	var path := tmp.path_join("genesis_test_view_perf_settings.cfg")
	var cfg := ConfigFile.new()
	cfg.set_value("ai", "config", {"provider": "disabled"})
	cfg.set_value("graphics", "gpu_room", "strong")
	cfg.set_value("graphics", "render_height", 1080)
	assert_eq(cfg.save(path), OK)
	var s: Node = load("res://src/autoload/settings.gd").new()
	s.call("load_settings", path)
	assert_false(bool(s.get("preset_saved")), "no saved preset: the recommendation decides")
	assert_eq(str(s.get("gpu_room")), "strong")
	assert_eq(int(s.get("render_height")), 1080)
	assert_eq(int((s.call("graphics_params") as Dictionary)["render_height"]), 1080)
	s.free()
	DirAccess.remove_absolute(path)


## Worst (lowest) dot product between two vertex normals of one triangle.
static func _worst_normal_dot(m: Mesh) -> float:
	var worst := 1.0
	for si in m.get_surface_count():
		var arr := m.surface_get_arrays(si)
		var nrm: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		if nrm.is_empty():
			continue
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		var count := idx.size() if not idx.is_empty() else nrm.size()
		for t in range(0, count - 2, 3):
			var a := idx[t] if not idx.is_empty() else t
			var b := idx[t + 1] if not idx.is_empty() else t + 1
			var c := idx[t + 2] if not idx.is_empty() else t + 2
			worst = minf(worst, minf(nrm[a].dot(nrm[b]), minf(nrm[b].dot(nrm[c]), nrm[a].dot(nrm[c]))))
	return worst


func test_foliage_meshes_have_no_degenerate_normals() -> void:
	# Opposite vertex normals on one triangle interpolate through zero inside it:
	# the shader normalises that to NaN, a black pixel that glow and depth of
	# field spread into a dark disc (seen on distant pines).
	for kind in 4:
		for variant in TreeKit.VARIANTS:
			for lod in 4:
				var d := _worst_normal_dot(TreeKit.tree(kind, variant, lod))
				assert_true(d > -0.5, "tree %d/%d lod %d: opposite normals on a triangle (dot %.2f)" % [kind, variant, lod, d])
	for v in 3:
		assert_true(_worst_normal_dot(TreeKit.bush(v, 0)) > -0.5, "bush %d" % v)
		assert_true(_worst_normal_dot(TreeKit.rock(v)) > -0.5, "rock %d" % v)
	for k in 5:
		for lod in 2:
			assert_true(_worst_normal_dot(TreeKit.flower(k, lod)) > -0.5, "flower %d lod %d" % [k, lod])
	assert_true(_worst_normal_dot(TreeKit.reeds(1)) > -0.5, "reeds")
	assert_true(_worst_normal_dot(TreeKit.grass_clump(14, 0.32, 0.26, 11)) > -0.5, "grass")


# --- merged building blocks ---------------------------------------------------------

func _finished_house(w: World) -> int:
	for id in World.sorted_ids(w.structures):
		var st: Structure = w.structures[id]
		if st.state != Structure.State.BUILDING and st.stage >= 3 and not ViewCatalog.is_road(st.type):
			return id
	return 0


func _block_triangles(b: ValleyBuildings) -> int:
	var n := 0
	for key in b._blocks:
		for inst in (b._blocks[key] as Array):
			if inst is MeshInstance3D:
				var m: Mesh = (inst as MeshInstance3D).mesh
				for si in m.get_surface_count():
					n += (m.surface_get_arrays(si)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
	return n


func test_finished_buildings_merge_into_blocks() -> void:
	var w := _world()
	var t := ValleyTerrain.new()
	t.build(w)
	var solo := ValleyBuildings.new()
	solo.merge_enabled = false
	solo.setup(w, t)
	var b := ValleyBuildings.new()
	b.setup(w, t)
	assert_false(b.merge_busy(), "setup merges everything at once")
	assert_true(b.instance_count() * 4 < solo.instance_count(), "far fewer instances (%d vs %d)" % [b.instance_count(), solo.instance_count()])
	assert_true(_block_triangles(b) > 0, "blocks hold geometry")
	# Every finished structure is in a block, bridges too (graphics.md §6);
	# construction sites draw themselves.
	var bridges := 0
	for id in w.structures:
		var st: Structure = w.structures[id]
		var own := st.state == Structure.State.BUILDING
		bridges += 1 if b.bridge_decks.has(st.tile) else 0
		assert_eq(b._parts.has(id), not own, "structure %d merged unless a site" % id)
		assert_false(b._solo.has(id), "nothing waits for its block after setup (%d)" % id)
	assert_true(bridges > 0, "the demo valley has a bridge to merge")
	solo.free()
	b.free()
	t.free()


func test_merged_buildings_keep_lights_and_highlight() -> void:
	var w := _world()
	var t := ValleyTerrain.new()
	t.build(w)
	var b := ValleyBuildings.new()
	b.setup(w, t)
	var id := _finished_house(w)
	var slot: int = b._slots[id]
	var px := Vector2i((slot % ValleyBuildings.STATE_W) * 2, slot / ValleyBuildings.STATE_W)
	b.set_highlight(id, 0.45)
	assert_near(b._state_img.get_pixelv(px).g, 0.45, 0.001, "hover glow reaches the merged block")
	b.set_highlight(id, 0.0)
	assert_near(b._state_img.get_pixelv(px).g, 0.0, 0.001, "glow off")
	b.update_occupancy(3.0)
	assert_near(b._state_img.get_pixelv(px).r, float(b.lit_state.get(id, 1.0)), 0.001, "night windows follow occupancy")
	var st: Structure = w.structures[id]
	var xf := b.node_for(id).transform
	assert_near(b._state_img.get_pixelv(px).b, xf.origin.x, 0.01, "origin for the colour variation")
	assert_near(b._state_img.get_pixelv(px + Vector2i(1, 0)).r, xf.basis.x.x, 0.001, "yaw for the tangents")
	assert_true(b.node_for(st.id) != null, "inspection still finds the structure node")
	b.free()
	t.free()


func test_changed_building_is_remerged_within_budget() -> void:
	var w := _world()
	var t := ValleyTerrain.new()
	t.build(w)
	var b := ValleyBuildings.new()
	b.setup(w, t)
	var id := _finished_house(w)
	var st: Structure = w.structures[id]
	var before := b.instance_count()
	st.variant_seed += 1
	b.sync(ValleyBuildings.SYNC_BUDGET_MS)
	assert_true(b._solo.has(id), "the new version shows at once on its own")
	assert_true(b.merge_busy(), "its block is rebuilt in the background")
	var frames := 0
	while b.process_merge(0.0):
		frames += 1
		assert_true(frames < 200, "merge finishes")
	assert_false(b._solo.has(id), "the block took over")
	assert_eq(b.instance_count(), before, "no instances left over")
	# Removed: the block is rebuilt without it.
	w.structures.erase(id)
	b.sync()
	while b.process_merge(-1.0):
		pass
	assert_false(b._parts.has(id), "gone from the blocks")
	assert_false(b._slots.has(id), "slot freed")
	w.structures[id] = st
	st.variant_seed -= 1
	b.sync()
	b.free()
	t.free()


# --- hitch log -----------------------------------------------------------------------

func _hitch_path() -> String:
	var p := OS.get_environment("TEMP").path_join("genesis-test-hitches/hitches.log")
	if FileAccess.file_exists(p):
		DirAccess.remove_absolute(p)
	return p


func test_hitch_log_writes_only_slow_frames() -> void:
	var log := HitchLog.new()
	log.path = _hitch_path()
	var ctx := func() -> Dictionary: return {"speed": 10, "preset": "high", "tick": 42, "process_ms": 300.5}
	var t := 1_000_000
	log.frame(t, ctx)
	for i in 30:
		t += 16_700
		assert_false(log.frame(t, ctx), "normal frames write nothing")
	assert_false(FileAccess.file_exists(log.path), "no file without a hitch")
	HitchLog.mark(HitchLog.BUILDING_MERGE)
	HitchLog.mark(HitchLog.TERRAIN_SLICE)
	t += 400_000
	assert_true(log.frame(t, ctx), "a 400 ms frame is logged")
	var lines := FileAccess.get_file_as_string(log.path).split("\n", false)
	assert_eq(lines.size(), 1, "one line")
	var line := lines[0]
	assert_true(line.contains("frame_ms=400.0"), line)
	assert_true(line.contains("speed=10") and line.contains("preset=high") and line.contains("tick=42"), line)
	assert_true(line.contains("process_ms=300.5"), line)
	assert_true(line.contains("work=terrain_slice,building_merge"), line)
	t += 16_700
	assert_false(log.frame(t, ctx), "marks were reset with the slow frame")
	log.skip_next()
	t += 900_000
	assert_false(log.frame(t, ctx), "an expected long frame (world load) is skipped")
	DirAccess.remove_absolute(log.path)


func test_hitch_log_is_capped() -> void:
	var log := HitchLog.new()
	log.path = _hitch_path()
	var t := 1_000_000
	log.frame(t, Callable())
	for i in HitchLog.MAX_LINES + 60:
		t += 300_000
		log.frame(t, Callable())
	var lines := FileAccess.get_file_as_string(log.path).split("\n", false)
	assert_true(lines.size() <= HitchLog.MAX_LINES, "capped at %d lines (%d)" % [HitchLog.MAX_LINES, lines.size()])
	assert_true(lines.size() >= HitchLog.MAX_LINES / 2, "keeps the recent ones")
	assert_true(lines[lines.size() - 1].contains("frame_ms=300.0"), "newest last")
	DirAccess.remove_absolute(log.path)


# --- dense modern district (graphics.md §8) -----------------------------------------

## 288 homes at levels 6-8 (apartments, high-rises, skyscrapers) on 2x3 lots
## plus joined blocks: the shader draws the windows, near-only detail sits in
## its own blocks, and the merged blocks keep draw calls and triangles low.
func test_dense_modern_district_stays_light() -> void:
	var w := World.new()
	w.size = World.SIZE_VALLEY
	var n := w.size * w.size
	w.height.resize(n)
	w.height.fill(12.0)
	w.ground.resize(n)
	w.fertility.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var homes := 0
	for by in 6:
		for bx in 6:
			var x0 := 50 + bx * 10
			var y0 := 50 + by * 8
			for row in 2:
				for k in 4:
					var st := Structure.new()
					st.id = w.new_id()
					st.level = rng.randi_range(6, 8)
					st.type = ["apartment", "highrise", "skyscraper"][st.level - 6]
					st.tile = Vector2i(x0 + k * 2, y0 + row * 3)
					st.footprint = Vector2i(2, 3)
					st.rotation = 0 if row == 1 else 2
					st.stage = 3
					st.state = Structure.State.DONE
					st.variant_seed = rng.randi()
					w.structures[st.id] = st
					homes += 1
	w.rebuild_occupancy()
	var t := ValleyTerrain.new()
	t.build(w)
	var b := ValleyBuildings.new()
	var t0 := Time.get_ticks_msec()
	b.setup(w, t)
	var build_ms := Time.get_ticks_msec() - t0
	var shell := 0
	var detail := 0
	var blocks := 0
	for c in b.get_children():
		if c is MeshInstance3D and str(c.name).begins_with("Block"):
			blocks += 1
			var m: Mesh = (c as MeshInstance3D).mesh
			var tris := 0
			for s in m.get_surface_count():
				tris += m.surface_get_array_index_len(s) / 3
			if str(c.name).ends_with("_detail"):
				detail += tris
				assert_near((c as MeshInstance3D).visibility_range_end, ValleyBuildings.DETAIL_RANGE, 0.01, "detail fades out")
			else:
				shell += tris
	print("    dense district: %d homes, %d ms to build, %d block meshes, %d instances, shell %d tris (%d per home), detail %d tris" % [
		homes, build_ms, blocks, b.instance_count(), shell, shell / homes, detail])
	assert_eq(homes, 288)
	assert_true(b.instance_count() <= 24, "a handful of draw instances for the district (%d)" % b.instance_count())
	assert_true(shell / homes < 2500, "light shells: windows are in the shader (%d tris per home)" % (shell / homes))
	assert_true(detail > 0, "near-only detail exists")
	assert_true(build_ms < 60000, "built in reasonable time (%d ms)" % build_ms)
	b.free()
	t.free()

# --- street traffic (graphics.md §9) ---------------------------------------------------

## A busy modern district: a street grid, a megacity's population, every
## vehicle near the camera. Caps hold and a frame of traffic stays cheap.
func test_busy_modern_district_traffic_stays_in_budget() -> void:
	var flat: Script = load("res://tests/godot/test_view_traffic.gd")
	var w: World = flat.call("flat_world", 128, 6, 1200, 9)
	var t := ValleyTerrain.new()
	t.build(w)
	var vt := ValleyTraffic.new()
	vt.setup(w, t, null, {"name": "high"})
	var n := vt.sim.agents.size()
	assert_true(n >= 150, "a busy district (%d vehicles)" % n)
	assert_true(n <= int(ValleyTraffic.QUALITY["high"][1]), "global cap (%d)" % n)
	# A rail loop and a tram line as the later eras feed them.
	var ring: Array = []
	for x in range(10, 100):
		ring.append(Vector2i(x, 7))
		ring.append(Vector2i(x, 100))
	for y in range(8, 100):
		ring.append(Vector2i(10, y))
		ring.append(Vector2i(99, y))
	vt.set_track_tiles("rail", ring)
	var cam := Vector3(100.0, 45.0, 140.0)
	var us := 0
	var frames := 120
	for i in frames + 10:
		vt.update(1.0 / 60.0, cam, 0.8)
		if i >= 10:
			us += vt.last_update_us
	var ms := float(us) / float(frames) / 1000.0
	print("    traffic: %d vehicles, %d trains, drawn %d, %d draw calls, %.2f ms per frame (headless CPU)" % [n, vt.sim.trains.size(), vt.drawn_count(), vt.draw_calls(), ms])
	assert_true(vt.drawn_count() > 50, "most of them in view")
	assert_true(vt.draw_calls() <= 40, "MultiMesh pools keep draw calls low (%d)" % vt.draw_calls())
	assert_true(ms < 8.0, "traffic update and fill under 8 ms per frame, everything in view (~3 ms on an idle reference PC; %.2f)" % ms)
	var low := ValleyTraffic.new()
	low.setup(w, t, null, {"name": "low"})
	assert_true(low.sim.agents.size() <= int(ValleyTraffic.QUALITY["low"][1]), "Low cap (%d)" % low.sim.agents.size())
	low.free()
	vt.free()
	t.free()
