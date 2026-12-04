extends Node3D
## The main 3D view. Renders a World purely from contract fields: Game.world
## when the SIM stream provides one (Game.world + signal world_started), else
## a scripted demo world. Owns terrain, water, nature, buildings, people,
## lighting/atmosphere, weather, divine effects and the hand cursor, night
## lights and the RTS camera.
##
## API for UI/tools: play_power_effect(kind, tile_or_pos), set_weather(kind),
## set_selection(kind, id), set_hover(kind, id), pick(screen_pos),
## set_overlay_texture(tex, alpha), hand_enabled, show_alerts, apply_settings().

signal view_ready

@export var force_demo := false
@export var demo_seed := 7
## A world to show instead of Game.world / the demo (tools, previews).
var preset_world: World

var world: World
var demo: DemoWorld
var terrain: ValleyTerrain
var atmosphere: ValleyAtmosphere
var water: ValleyWater
var nature: ValleyNature
var buildings: ValleyBuildings
var people: ValleyPeople
## Speech bubbles above villagers (ui.md §11b).
var bubbles: ValleyBubbles
var lights: NightLights
var ambient: ValleyAmbient
var props: ValleyProps
var traffic: ValleyTraffic
var camera_rig: CameraRig
var weather: ValleyWeather
var effects: ValleyEffects
var hand: ValleyHand
var quality: Dictionary = {}
## The luminous hand cursor (the HUD enables it for god powers).
var hand_enabled := false:
	set(v):
		hand_enabled = v
		if hand != null:
			hand.enabled = v
## Floating alert icons over villagers and construction banners.
var show_alerts := true:
	set(v):
		show_alerts = v
		if people != null:
			people.show_alerts = v
		if buildings != null:
			buildings.show_banners = v
var _height_hash := 0
var _fert_copy := PackedByteArray()
var _nature_rev := -1
var _occ_timer := 0.0
var _selection := ["", 0]
var _hover := ["", 0]
## Hour override for screenshots and menus (< 0 follows world.time_of_day()).
var time_override := -1.0
var clock_running := true
var _content: Node3D
var _structures_rev := -1
var _terrain_rev := -1
var _demo_accum := 0.0
var _last_tick := -1
var _tick_started_ms := 0
var _tick_interval_ms := 100.0

const DEMO_STEP := 0.1
var _settings_pending := false
var _ambience_timer := 0.0
var _site_loops: Dictionary = {}   ## structure id -> loop key
## Benchmarks (tools/screenshot_bench.gd): when true, _process adds the
## microseconds spent per layer to `profile` (key -> usec, summed).
var profiling := false
var profile: Dictionary = {}
var _prof_t := 0
## "Leave GPU room for local AI" (docs/specs/graphics.md §3).
var gpu_budget := GpuBudget.new()
## Beta: frames over 250 ms are logged to user://logs/hitches.log.
var hitches := HitchLog.new()
var _hitch_tick := -1
var _hitch_people_us := 0
## Preset + overrides + resolution adjustment, before the GPU budget.
var base_quality: Dictionary = {}
var _measuring := false
var _room_check := 0.0
var _res_class := -1
## First-minute safety net for the preset (graphics.md §2a).
var perf_advisor := PerfAdvisor.new()
## Emitted once when the first minute ran well under the cap: the lighter preset to suggest.
signal performance_hint(preset: String)


func _ready() -> void:
	# Never from tests or tools without a window (they must not touch the
	# player's user folder).
	hitches.enabled = DisplayServer.get_name() != "headless"
	_refresh_quality()
	if get_viewport() != null:
		get_viewport().size_changed.connect(_on_viewport_resized)
	var settings := get_node_or_null("/root/Settings")
	if settings != null and settings.has_signal("graphics_changed"):
		settings.connect("graphics_changed", _on_graphics_changed)
	atmosphere = ValleyAtmosphere.new()
	atmosphere.name = "Atmosphere"
	add_child(atmosphere)
	atmosphere.setup()
	atmosphere.apply_quality(quality)
	_apply_viewport_quality()
	camera_rig = CameraRig.new()
	camera_rig.name = "CameraRig"
	add_child(camera_rig)
	weather = ValleyWeather.new()
	weather.name = "Weather"
	add_child(weather)
	hand = ValleyHand.new()
	hand.name = "Hand"
	add_child(hand)
	var game0 := get_node_or_null("/root/Game")
	if game0 != null and game0.has_signal("command_applied"):
		game0.connect("command_applied", _on_command_applied)
	var w: World = preset_world
	var game := get_node_or_null("/root/Game")
	if w == null and game != null and not force_demo:
		var gw: Variant = game.get("world")
		if gw is World:
			w = gw
		if game.has_signal("world_started"):
			game.connect("world_started", _on_world_started)
	if w == null:
		demo = DemoWorld.create(demo_seed)
		w = demo.world
	show_world(w)


func _settings_quality() -> Dictionary:
	var s := get_node_or_null("/root/Settings")
	var p: Dictionary = GraphicsPresets.params("high")
	if s != null and s.has_method("graphics_params"):
		p = s.call("graphics_params")
	var px := _window_size()
	return GraphicsPresets.for_resolution(p, px.x * px.y, px.y)


## Size of the window/viewport the valley renders into.
func _window_size() -> Vector2i:
	var vp := get_viewport()
	if vp is Window:
		return (vp as Window).size
	if vp is SubViewport:
		return (vp as SubViewport).size
	return Vector2i(1920, 1080)


func _render_pixels() -> int:
	var px := _window_size()
	var sc := float(base_quality.get("render_scale", 1.0))
	return int(float(px.x * px.y) * sc * sc)


## Settings -> base_quality -> GPU budget -> quality.
func _refresh_quality() -> void:
	base_quality = _settings_quality()
	var s := get_node_or_null("/root/Settings")
	var room := "off"
	if s != null and s.has_method("gpu_room_mode"):
		room = str(s.call("gpu_room_mode"))
	gpu_budget.configure(room, float(base_quality.get("render_scale", 1.0)))
	quality = gpu_budget.apply(base_quality)
	_set_measuring(gpu_budget.enabled() or not perf_advisor.done)


func _set_measuring(on: bool) -> void:
	var vp := get_viewport()
	if vp != null and on != _measuring:
		_measuring = on
		RenderingServer.viewport_set_measure_render_time(vp.get_viewport_rid(), on)


func _on_viewport_resized() -> void:
	# The render scale (render_height) and the resolution adjustments follow the window.
	var sz := _window_size()
	var key := sz.x * 100000 + sz.y
	if key != _res_class:
		_res_class = key
		apply_settings()


## Feeds the GPU budget with this frame's GPU time; applies its changes.
func _update_gpu_budget(delta: float) -> void:
	# The mode follows AI settings and the network role (a client never runs AI).
	_room_check -= delta
	if _room_check <= 0.0:
		_room_check = 2.0
		var s := get_node_or_null("/root/Settings")
		if s != null and s.has_method("gpu_room_mode") and str(s.call("gpu_room_mode")) != gpu_budget.mode:
			apply_settings()
	if not _measuring:
		return
	var gpu_ms := RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid())
	var cap := Engine.max_fps if Engine.max_fps > 0 else 60
	if not perf_advisor.done:
		_advise(delta, gpu_ms, cap)
	if gpu_budget.enabled() and gpu_budget.update(gpu_ms, delta, 1000.0 / float(cap)):
		var old := quality
		quality = gpu_budget.apply(base_quality)
		if _effects_differ(old, quality):
			atmosphere.apply_quality(quality)
		_apply_viewport_quality()


## Sun shadows reach as far as the camera needs (graphics.md §2): close up
## the cascades stay tight and crisp, zoomed out they reach the preset's
## shadow_distance. Saves shadow casters at the default strategy view.
const SHADOW_PER_CAM := 2.2
const SHADOW_MIN := 80.0


func _update_shadow_range() -> void:
	var cap := float(quality.get("shadow_distance", 320.0))
	var want := shadow_range(camera_rig.distance, cap)
	var cur := atmosphere.sun.directional_shadow_max_distance
	if absf(cur - want) > want * 0.04:
		atmosphere.sun.directional_shadow_max_distance = want


static func shadow_range(cam_distance: float, cap: float) -> float:
	return clampf(cam_distance * SHADOW_PER_CAM + 20.0, minf(SHADOW_MIN, cap), cap)


## Only while the game runs in front at normal speed with a live world.
func _advise(delta: float, gpu_ms: float, cap: int) -> void:
	var game := get_node_or_null("/root/Game")
	var running := demo == null and game != null and int(game.get("speed")) > 0 and DisplayServer.window_is_focused()
	var tip := perf_advisor.feed(delta, gpu_ms, cap, str(base_quality.get("name", "high")), running and not gpu_budget.enabled())
	if perf_advisor.done:
		_set_measuring(gpu_budget.enabled())
	if tip == "":
		return
	performance_hint.emit(tip)
	var shell := get_tree().get_first_node_in_group("app_shell") if is_inside_tree() else null
	if shell != null and shell.has_method("toast"):
		shell.call("toast", tr("The game runs below its frame rate here. The %s graphics preset (Settings > Graphics) would run smoother.") % tr(tip.capitalize()), "info")


static func _effects_differ(a: Dictionary, b: Dictionary) -> bool:
	for k in ["ssil", "ssao", "sdfgi", "volumetric_fog", "shadow_distance"]:
		if a.get(k) != b.get(k):
			return true
	return false


func _apply_viewport_quality() -> void:
	if terrain != null and terrain.material != null:
		terrain.material.set_shader_parameter("detail_far", float(quality.get("terrain_detail_distance", 150.0)))
	var vp := get_viewport()
	if vp == null:
		return
	vp.msaa_3d = int(quality.get("msaa", Viewport.MSAA_2X)) as Viewport.MSAA
	vp.screen_space_aa = int(quality.get("ssaa", Viewport.SCREEN_SPACE_AA_FXAA)) as Viewport.ScreenSpaceAA
	vp.use_taa = bool(quality.get("taa", false))
	vp.scaling_3d_mode = int(quality.get("scaling_mode", Viewport.SCALING_3D_MODE_BILINEAR)) as Viewport.Scaling3DMode
	vp.scaling_3d_scale = float(quality.get("render_scale", 1.0))
	vp.mesh_lod_threshold = float(quality.get("lod_threshold", 1.0))
	RenderingServer.directional_shadow_atlas_set_size(int(quality.get("shadow_size", 4096)), true)
	RenderingServer.directional_soft_shadow_filter_set_quality(int(quality.get("soft_shadows", RenderingServer.SHADOW_QUALITY_SOFT_HIGH)) as RenderingServer.ShadowQuality)
	RenderingServer.positional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_LOW)
	RenderingServer.gi_set_use_half_resolution(bool(quality.get("gi_half_res", false)))
	RenderingServer.environment_set_sdfgi_ray_count(int(quality.get("sdfgi_rays", RenderingServer.ENV_SDFGI_RAY_COUNT_8)) as RenderingServer.EnvironmentSDFGIRayCount)
	RenderingServer.environment_set_sdfgi_frames_to_converge(int(quality.get("sdfgi_converge", RenderingServer.ENV_SDFGI_CONVERGE_IN_30_FRAMES)) as RenderingServer.EnvironmentSDFGIFramesToConverge)
	RenderingServer.environment_set_sdfgi_frames_to_update_light(int(quality.get("sdfgi_light_frames", RenderingServer.ENV_SDFGI_UPDATE_LIGHT_IN_4_FRAMES)) as RenderingServer.EnvironmentSDFGIFramesToUpdateLight)


func _on_graphics_changed() -> void:
	apply_settings()


## Re-reads Settings.graphics_params() and applies it live (called by the
## shell and on Settings.graphics_changed; coalesced to once per frame).
## Only the layers whose settings changed are rebuilt.
func apply_settings() -> void:
	HitchLog.mark(HitchLog.QUALITY_CHANGE)
	if _settings_pending:
		return
	_settings_pending = true
	call_deferred("_apply_settings_now")


func _apply_settings_now() -> void:
	_settings_pending = false
	var old := quality
	_refresh_quality()
	atmosphere.apply_quality(quality)
	_apply_viewport_quality()
	if world == null or _content == null:
		return
	lights.set_max_lights(int(quality.get("night_lights", 24)))
	traffic.set_quality(quality)
	if terrain != null and float(old.get("terrain_lod_distance", 190.0)) != float(quality.get("terrain_lod_distance", 190.0)):
		terrain.set_lod_distance(float(quality.get("terrain_lod_distance", 190.0)))
	var nature_changed := false
	for k in ["foliage_density", "grass_distance", "grass_near", "grass_far_blades", "tree_near", "tree_shadow_proxy", "horizon_density", "horizon_detail"]:
		if old.get(k) != quality.get(k):
			nature_changed = true
	if nature_changed:
		nature.queue_free()
		_build_nature(world)
	if bool(old.get("smoke", true)) != bool(quality.get("smoke", true)):
		buildings.smoke_enabled = bool(quality.get("smoke", true))
		buildings.rebuild_all()


func _build_nature(w: World) -> void:
	nature = ValleyNature.new()
	nature.name = "Nature"
	nature.density = float(quality.get("foliage_density", 1.0))
	nature.grass_distance = float(quality.get("grass_distance", 120.0))
	nature.grass_near = float(quality.get("grass_near", ValleyNature.GRASS_NEAR))
	nature.far_blades = int(quality.get("grass_far_blades", 14))
	nature.tree_near = float(quality.get("tree_near", ValleyNature.TREE_NEAR))
	nature.tree_shadow_proxy = bool(quality.get("tree_shadow_proxy", false))
	nature.horizon_density = float(quality.get("horizon_density", 1.0))
	nature.horizon_detail = bool(quality.get("horizon_detail", true))
	_content.add_child(nature)
	nature.build(w, terrain)


func _on_world_started(_a = null, _b = null) -> void:
	var game := get_node_or_null("/root/Game")
	if game == null:
		return
	var gw: Variant = game.get("world")
	if gw is World and gw != world:
		demo = null
		show_world(gw)


## Builds every layer for a world (replaces a previous one).
func show_world(w: World, keep_camera := false) -> void:
	world = w
	hitches.skip_next()
	if _content != null:
		_content.queue_free()
	_content = Node3D.new()
	_content.name = "Content"
	add_child(_content)
	terrain = ValleyTerrain.new()
	terrain.name = "Terrain"
	terrain.lod0_end = float(quality.get("terrain_lod_distance", 190.0))
	_content.add_child(terrain)
	terrain.build(w)
	terrain.material.set_shader_parameter("detail_far", float(quality.get("terrain_detail_distance", 150.0)))
	water = ValleyWater.new()
	water.name = "Water"
	_content.add_child(water)
	water.build(w, terrain)
	_build_nature(w)
	buildings = ValleyBuildings.new()
	buildings.name = "Buildings"
	buildings.smoke_enabled = bool(quality.get("smoke", true))
	_content.add_child(buildings)
	buildings.setup(w, terrain)
	props = ValleyProps.new()
	props.name = "Props"
	_content.add_child(props)
	props.setup(w, terrain)
	people = ValleyPeople.new()
	people.name = "People"
	_content.add_child(people)
	people.setup(w, terrain)
	people.buildings = buildings
	bubbles = ValleyBubbles.new()
	_content.add_child(bubbles)
	bubbles.setup(w, people)
	lights = NightLights.new()
	lights.name = "NightLights"
	lights.max_lights = int(quality.get("night_lights", 24))
	_content.add_child(lights)
	ambient = ValleyAmbient.new()
	ambient.name = "Ambient"
	_content.add_child(ambient)
	effects = ValleyEffects.new()
	effects.name = "Effects"
	_content.add_child(effects)
	effects.attach(w, terrain, buildings)
	traffic = ValleyTraffic.new()
	traffic.name = "Traffic"
	_content.add_child(traffic)
	traffic.setup(w, terrain, buildings, quality)
	traffic.sound_cue.connect(_on_traffic_sound)
	effects.weather = weather
	weather.world = w
	hand.terrain = terrain
	people.show_alerts = show_alerts
	buildings.show_banners = show_alerts
	_structures_rev = w.structures_revision
	_terrain_rev = w.terrain_revision
	_height_hash = _terrain_hash(w)
	_fert_copy = w.fertility.duplicate()
	_nature_rev = _nature_revision(w)
	buildings.update_occupancy(w.time_of_day())
	var ext := terrain.extent_m()
	camera_rig.terrain = terrain
	camera_rig.bounds = Rect2(0, 0, ext, ext)
	camera_rig.person_position = person_world_position
	var c := Vector3(ext * 0.5, 0, ext * 0.5)
	if not w.towns.is_empty():
		var t: Town = w.towns[w.towns.keys()[0]]
		c = Vector3(t.center.x * 2.0 + 1.0, 0, t.center.y * 2.0 + 1.0)
	elif not w.town_sites.is_empty():
		var tile: Vector2i = w.town_sites[0]["tile"]
		c = Vector3(tile.x * 2.0 + 1.0, 0, tile.y * 2.0 + 1.0)
	c.y = terrain.height_at(c.x, c.z)
	ambient.setup(ext, c, w.seed)
	if not keep_camera:
		camera_rig.set_view(c, deg_to_rad(10.0), 95.0)
		camera_rig.snap()
	_sync_site_loops()
	view_ready.emit()


func _process(delta: float) -> void:
	if world == null:
		return
	if world.tick != _hitch_tick:
		if _hitch_tick >= 0:
			HitchLog.mark(HitchLog.GAME_TICKS)
		_hitch_tick = world.tick
	hitches.frame(Time.get_ticks_usec(), _hitch_context)
	if profiling:
		_prof_t = Time.get_ticks_usec()
	var alpha := 1.0
	if demo != null:
		_demo_accum += delta
		var steps := 0
		while _demo_accum >= DEMO_STEP and steps < 5:
			_demo_accum -= DEMO_STEP
			demo.step(clock_running)
			steps += 1
		alpha = clampf(_demo_accum / DEMO_STEP, 0.0, 1.0)
	else:
		alpha = _tick_alpha()
	var h := time_override if time_override >= 0.0 else world.time_of_day()
	atmosphere.set_hour(h)
	ViewMaterials.set_night(atmosphere.night)
	buildings.set_night(atmosphere.night)
	_pmark("atmosphere")
	if world.terrain_revision != _terrain_rev:
		_terrain_rev = world.terrain_revision
		var hh := _terrain_hash(world)
		if hh != _height_hash:
			show_world(world, true)
			return
		# Only fertility/ground changed (e.g. the rain miracle): repaint.
		if world.fertility != _fert_copy:
			effects.on_fertility_changed(_fert_copy, world.fertility)
			_fert_copy = world.fertility.duplicate()
		terrain.request_ground_update()
	if _nature_revision(world) != _nature_rev:
		_nature_rev = _nature_revision(world)
		nature.refresh_masks()
	if world.structures_revision != _structures_rev:
		_structures_rev = world.structures_revision
		HitchLog.mark(HitchLog.WORLD_SYNC)
		_pmark("world_sync")
		terrain.request_ground_update()
		_pmark("sync_ground")
		buildings.sync(ValleyBuildings.SYNC_BUDGET_MS)
		_pmark("sync_buildings")
		props.sync()
		_pmark("sync_props")
		nature.refresh_masks()
		_pmark("sync_nature")
		_sync_site_loops()
		_pmark("world_sync")
	if terrain.process_ground():
		HitchLog.mark(HitchLog.TERRAIN_SLICE)
		_pmark("sync_ground")
	if nature.process_trees():
		HitchLog.mark(HitchLog.FOREST_SLICE)
		_pmark("sync_nature")
	if buildings.sync_pending(ValleyBuildings.SYNC_BUDGET_MS):
		HitchLog.mark(HitchLog.BUILDING_REBUILD)
		_pmark("sync_buildings")
	elif buildings.process_merge(ValleyBuildings.SYNC_BUDGET_MS):
		HitchLog.mark(HitchLog.BUILDING_MERGE)
		_pmark("merge_buildings")
	_occ_timer -= delta
	if _occ_timer <= 0.0:
		_occ_timer = 1.0
		buildings.update_occupancy(h)
		_pmark("occupancy")
	weather.update(delta, camera_rig.target, camera_rig.camera.global_position)
	_apply_weather()
	_pmark("weather")
	people.update(alpha, delta, camera_rig.camera.global_position)
	if people.make_usec != _hitch_people_us:
		_hitch_people_us = people.make_usec
		HitchLog.mark(HitchLog.VILLAGER_SPAWN)
	_pmark("people")
	if bubbles != null:
		bubbles.update(delta)
		_pmark("bubbles")
	traffic.update(delta, camera_rig.camera.global_position, atmosphere.night, _traffic_speed())
	_pmark("traffic")
	buildings.animate(delta)
	lights.update(atmosphere.night, camera_rig.camera.global_position, buildings, delta)
	ambient.update(delta, camera_rig.target, atmosphere.night, camera_rig.distance)
	ViewMaterials.set_focus(camera_rig.target + Vector3(0, 1.0, 0))
	_pmark("lights_ambient")
	_update_audio(delta, h)
	_pmark("audio")
	_update_gpu_budget(delta)
	_update_shadow_range()
	buildings.set_smoke_tint(Color(0.9, 0.9, 0.92).lerp(Color(0.25, 0.27, 0.35), atmosphere.night).lerp(atmosphere.sun_color, 0.25 * (1.0 - atmosphere.night)))


func _pmark(key: String) -> void:
	if not profiling:
		return
	var now := Time.get_ticks_usec()
	profile[key] = int(profile.get(key, 0)) + (now - _prof_t)
	_prof_t = now


## Fraction of the current tick elapsed, for interpolating prev_pos -> pos.
func _tick_alpha() -> float:
	var game := get_node_or_null("/root/Game")
	if game != null:
		if game.has_method("tick_fraction"):
			return clampf(float(game.call("tick_fraction")), 0.0, 1.0)
		var a: Variant = game.get("tick_alpha")
		if a is float:
			return clampf(a, 0.0, 1.0)
	var now := Time.get_ticks_msec()
	if world.tick != _last_tick:
		if _last_tick >= 0:
			_tick_interval_ms = lerpf(_tick_interval_ms, float(now - _tick_started_ms), 0.3)
		_last_tick = world.tick
		_tick_started_ms = now
	return clampf(float(now - _tick_started_ms) / maxf(_tick_interval_ms, 1.0), 0.0, 1.0)


# --- audio hooks (docs/specs/audio.md section 9) --------------------------------

func _audio() -> Node:
	return get_node_or_null("/root/Audio")


func _update_audio(delta: float, hour: float) -> void:
	var audio := _audio()
	if audio == null:
		return
	people.audio = audio
	if audio.has_method("set_camera"):
		audio.call("set_camera", camera_rig.camera.global_transform, camera_rig.target)
	if audio.has_method("set_time_of_day"):
		audio.call("set_time_of_day", hour)
	_ambience_timer -= delta
	if _ambience_timer <= 0.0 and audio.has_method("set_ambience"):
		_ambience_timer = 0.3
		audio.call("set_ambience", ambience_at(camera_rig.target, camera_rig.distance))


## Ambience mix around a focus point: river (water nearby), village (houses
## nearby), wind (height and camera distance), rain (world weather if any).
func ambience_at(focus: Vector3, cam_distance: float) -> Dictionary:
	var tx := int(focus.x / World.TILE_SIZE)
	var ty := int(focus.z / World.TILE_SIZE)
	var water := 0
	var samples := 0
	for y in range(ty - 12, ty + 13, 2):
		for x in range(tx - 12, tx + 13, 2):
			if not world.in_bounds(x, y):
				continue
			samples += 1
			if terrain.surface[world.index(x, y)] > 0.0:
				water += 1
	var houses := 0
	for id in world.structures:
		var st: Structure = world.structures[id]
		if st.stage < 3 or ViewCatalog.is_road(st.type) or ViewCatalog.category_of(st.type) == "decoration":
			continue
		if absi(st.tile.x - tx) < 22 and absi(st.tile.y - ty) < 22:
			houses += 1
	var alt := (focus.y - world.water_level) / 35.0
	var rain := 0.0
	# `sim_weather` is SIM's synced state; `weather` (member) is VIEW's controller.
	var sim_weather: Variant = world.get("weather")
	if sim_weather is String and str(sim_weather).contains("rain"):
		rain = 1.0
	elif sim_weather is Dictionary and str((sim_weather as Dictionary).get("kind", "")).contains("rain"):
		rain = float((sim_weather as Dictionary).get("intensity", 1.0))
	var shown_rain: float = weather.rain if weather != null else 0.0
	return {
		"river": clampf(float(water) / maxf(float(samples) * 0.12, 1.0), 0.0, 1.0),
		"village": clampf(float(houses) / 8.0, 0.0, 1.0),
		"wind": clampf(0.25 + alt * 0.5 + cam_distance / 400.0, 0.0, 1.0),
		"rain": clampf(maxf(rain, shown_rain), 0.0, 1.0),
	}


## Game speed for the street traffic (0 while paused or waiting).
func _traffic_speed() -> int:
	var game := get_node_or_null("/root/Game")
	if demo != null or game == null:
		return 1 if clock_running else 0
	if bool(game.get("waiting")):
		return 0
	return int(game.get("speed"))


## Traffic sound hooks play only when Audio has a sound of that name.
func _on_traffic_sound(sfx: String, pos: Vector3) -> void:
	var audio := _audio()
	if audio != null and audio.has_method("play_sfx") and (audio.get("SFX") as Dictionary).has(sfx):
		audio.call("play_sfx", sfx, pos)


## Construction sites hum while BUILDING (one loop per site).
func _sync_site_loops() -> void:
	var audio := _audio()
	if audio == null or not audio.has_method("start_loop"):
		return
	var active: Dictionary = {}
	for id in world.structures:
		var st: Structure = world.structures[id]
		if st.state == Structure.State.BUILDING and not ViewCatalog.is_road(st.type):
			active[id] = true
			if not _site_loops.has(id):
				var key := "site:%d" % id
				var p := Vector2(st.tile) + Vector2(st.footprint) * 0.5
				audio.call("start_loop", key, "construction_loop", Vector3(p.x * 2.0, terrain.height_at(p.x * 2.0, p.y * 2.0), p.y * 2.0))
				_site_loops[id] = key
	for id in _site_loops.keys():
		if not active.has(id):
			audio.call("stop_loop", _site_loops[id])
			_site_loops.erase(id)


func _exit_tree() -> void:
	var audio := _audio()
	if audio != null and audio.has_method("stop_loop"):
		for id in _site_loops:
			audio.call("stop_loop", _site_loops[id])
	_site_loops.clear()



# --- terrain / nature revisions --------------------------------------------------

static func _terrain_hash(w: World) -> int:
	return hash([w.height, w.water_surface])


static func _nature_revision(w: World) -> int:
	var v: Variant = w.get("nature_revision")
	return int(v) if v != null else 0


# --- weather ---------------------------------------------------------------------

## Forces a weather kind: clear, cloudy, overcast, drizzle, rain, storm
## ("" follows world.weather). `instant` skips the transition.
func set_weather(kind: String, intensity := 1.0, instant := false) -> void:
	weather.set_weather(kind, intensity)
	if instant:
		weather.settle()
		_apply_weather()


func _apply_weather() -> void:
	atmosphere.set_weather_mix(weather.cloud, weather.rain)
	terrain.material.set_shader_parameter("wetness", weather.wetness)
	ViewMaterials.set_wetness(weather.wetness)
	water.set_rain(weather.rain)
	var wf := weather.wind_factor()
	ViewMaterials.set_wind(wf)
	nature.set_wind(wf)


# --- divine effects ----------------------------------------------------------------

## Plays a divine effect at a tile (Vector2/Vector2i) or world position
## (Vector3). kind: bless, heal, rain, hasten, smite, inspire, provide, move,
## miracle (also accepts power command types such as "power_bless_field").
func play_power_effect(kind: String, tile_or_pos: Variant, extra: Dictionary = {}) -> void:
	var k := kind.trim_prefix("power_").replace("bless_field", "bless").replace("move_structure", "move").replace("move_person", "move")
	var pos := Vector3.INF
	if tile_or_pos is Vector3:
		pos = tile_or_pos
	elif tile_or_pos is Vector2 or tile_or_pos is Vector2i:
		pos = effects.tile_pos(Vector2(tile_or_pos))
	effects.play(k, pos, extra)


## Host/solo: power commands rescan state at once (clients see the same
## effects from the synced state and events a moment later).
func _on_command_applied(cmd: Variant = null, result: Variant = null) -> void:
	if effects == null or not (cmd is Dictionary):
		return
	if str((cmd as Dictionary).get("type", "")).begins_with("power_"):
		effects.scan()


# --- selection, hover, picking, overlay ----------------------------------------------

func set_selection(kind: String, id: int) -> void:
	_set_glow(_selection, 0.0)
	_selection = [kind, id]
	_set_glow(_selection, 1.0)


func set_hover(kind: String, id: int) -> void:
	if _hover[0] == _selection[0] and _hover[1] == _selection[1]:
		_hover = [kind, id]
	else:
		_set_glow(_hover, 0.0)
		_hover = [kind, id]
	if not (_hover[0] == _selection[0] and _hover[1] == _selection[1]):
		_set_glow(_hover, 0.45)


func _set_glow(sel: Array, v: float) -> void:
	var kind: String = sel[0]
	var id: int = sel[1]
	if kind == "structure" and buildings != null:
		buildings.set_highlight(id, v)
	elif kind == "person" and people != null:
		people.set_highlight(id, v)


## What is under a screen position: {kind: "person"/"structure"/"tile"/"", id, tile}.
func pick(screen_pos: Vector2) -> Dictionary:
	var cam := camera_rig.camera
	var from := cam.project_ray_origin(screen_pos)
	var dir := cam.project_ray_normal(screen_pos)
	var hit := Vector3.INF
	var t := 0.0
	var prev := from
	for i in 200:
		t += 1.0 + t * 0.02
		var q := from + dir * t
		if q.y <= _surface_at(q.x, q.z):
			var a := prev
			var b := q
			for k in 8:
				var m := (a + b) * 0.5
				if m.y <= _surface_at(m.x, m.z):
					b = m
				else:
					a = m
			hit = b
			break
		prev = q
	if hit == Vector3.INF:
		return {"kind": "", "id": 0, "tile": Vector2i(-1, -1)}
	var tile := Vector2i(int(hit.x / World.TILE_SIZE), int(hit.z / World.TILE_SIZE))
	var tp := Vector2((hit.x - 1.0) / World.TILE_SIZE, (hit.z - 1.0) / World.TILE_SIZE)
	var best := 0
	var best_d := 1.1
	for pid in world.people:
		var p: Person = world.people[pid]
		var inside: Variant = p.get("inside")
		if not p.alive or (inside is int and int(inside) != 0):
			continue
		var d := p.pos.distance_to(tp)
		if d < best_d:
			best_d = d
			best = pid
	if best != 0:
		return {"kind": "person", "id": best, "tile": tile}
	var road_id := 0
	for sid in world.structures:
		var st: Structure = world.structures[sid]
		if Rect2i(st.tile, st.footprint).has_point(tile):
			if not ViewCatalog.is_road(st.type):
				return {"kind": "structure", "id": sid, "tile": tile}
			road_id = sid
	if road_id != 0:
		return {"kind": "structure", "id": road_id, "tile": tile}
	return {"kind": "tile", "id": 0, "tile": tile}


## Projects a world-sized texture (one texel per tile) on the terrain.
func set_overlay_texture(tex: Texture2D, alpha := 0.6) -> void:
	terrain.material.set_shader_parameter("overlay_tex", tex)
	terrain.material.set_shader_parameter("overlay_alpha", alpha if tex != null else 0.0)



# --- camera and ground helpers ----------------------------------------------------------

## The rendered ground height (bilinear World.height between tile centres).
func height_at(x: float, z: float) -> float:
	return terrain.height_at(x, z)


## What a ray or a villager meets: the ground, or a bridge deck and its ramps.
func _surface_at(x: float, z: float) -> float:
	var h := terrain.height_at(x, z)
	return buildings.walk_height(x, z, h) if buildings != null else h


func focus_on(pos: Vector3, zoom := -1.0) -> void:
	camera_rig.focus_on(pos, zoom)


func follow(person_id: int) -> void:
	camera_rig.follow(person_id)


## Interpolated world position of a villager as drawn (INF if gone).
func person_world_position(person_id: int) -> Vector3:
	var p: Person = world.people.get(person_id) if world != null else null
	if p == null or not p.alive:
		return Vector3.INF
	var a := _tick_alpha() if demo == null else 1.0
	var t := p.prev_pos.lerp(p.pos, a)
	var x := t.x * World.TILE_SIZE + 1.0
	var z := t.y * World.TILE_SIZE + 1.0
	return Vector3(x, _surface_at(x, z), z)


## What a hitch line records about the moment (no names or texts).
func _hitch_context() -> Dictionary:
	var ctx := {
		"process_ms": Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
		"physics_ms": Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
	}
	var vp := get_viewport()
	if _measuring and vp != null:
		ctx["render_cpu_ms"] = RenderingServer.viewport_get_measured_render_time_cpu(vp.get_viewport_rid())
		ctx["gpu_ms"] = RenderingServer.viewport_get_measured_render_time_gpu(vp.get_viewport_rid())
	var game := get_node_or_null("/root/Game")
	if game != null:
		ctx["speed"] = int(game.get("speed"))
	var s := get_node_or_null("/root/Settings")
	ctx["preset"] = str(s.get("graphics_preset")) if s != null and s.get("graphics_preset") != null else "?"
	var px := _window_size()
	ctx["window"] = "%dx%d" % [px.x, px.y]
	ctx["render_scale"] = float(quality.get("render_scale", 1.0))
	var b := gpu_budget.stats()
	ctx["gpu_budget"] = "%s/%.2f/%d" % [b["mode"], float(b["scale"]), int(b["effect_level"])]
	if world != null:
		ctx["world_size"] = world.size
		ctx["population"] = world.people.size()
		ctx["structures"] = world.structures.size()
		ctx["tick"] = world.tick
	return ctx
