extends Node3D
## The main 3D view. Renders a World purely from contract fields: Game.world
## when the SIM stream provides one (Game.world + signal world_started), else
## a scripted demo world. Owns terrain, water, nature, buildings, people,
## lighting/atmosphere, night lights and the RTS camera.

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
var lights: NightLights
var ambient: ValleyAmbient
var camera_rig: CameraRig
var quality: Dictionary = {}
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


func _ready() -> void:
	quality = _settings_quality()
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
	if s != null and s.has_method("graphics_params"):
		return s.call("graphics_params")
	return GraphicsPresets.params("high")


func _apply_viewport_quality() -> void:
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


func _on_graphics_changed() -> void:
	apply_settings()


## Re-reads Settings.graphics_params() and applies it live (called by the
## shell and on Settings.graphics_changed; coalesced to once per frame).
## Only the layers whose settings changed are rebuilt.
func apply_settings() -> void:
	if _settings_pending:
		return
	_settings_pending = true
	call_deferred("_apply_settings_now")


func _apply_settings_now() -> void:
	_settings_pending = false
	var old := quality
	quality = _settings_quality()
	atmosphere.apply_quality(quality)
	_apply_viewport_quality()
	if world == null or _content == null:
		return
	lights.set_max_lights(int(quality.get("night_lights", 24)))
	var foliage_changed := float(old.get("foliage_density", 1.0)) != float(quality.get("foliage_density", 1.0))
	if foliage_changed or float(old.get("grass_distance", 120.0)) != float(quality.get("grass_distance", 120.0)):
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
	if _content != null:
		_content.queue_free()
	_content = Node3D.new()
	_content.name = "Content"
	add_child(_content)
	terrain = ValleyTerrain.new()
	terrain.name = "Terrain"
	_content.add_child(terrain)
	terrain.build(w)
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
	people = ValleyPeople.new()
	people.name = "People"
	_content.add_child(people)
	people.setup(w, terrain)
	people.buildings = buildings
	lights = NightLights.new()
	lights.name = "NightLights"
	lights.max_lights = int(quality.get("night_lights", 24))
	_content.add_child(lights)
	ambient = ValleyAmbient.new()
	ambient.name = "Ambient"
	_content.add_child(ambient)
	_structures_rev = w.structures_revision
	_terrain_rev = w.terrain_revision
	var ext := terrain.extent_m()
	camera_rig.terrain = terrain
	camera_rig.bounds = Rect2(0, 0, ext, ext)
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
	if world.terrain_revision != _terrain_rev:
		show_world(world, true)
		return
	if world.structures_revision != _structures_rev:
		_structures_rev = world.structures_revision
		terrain.update_ground()
		buildings.sync()
		nature.refresh_masks()
		_sync_site_loops()
	people.update(alpha, delta, camera_rig.camera.global_position)
	buildings.animate(delta)
	lights.update(atmosphere.night, camera_rig.camera.global_position, buildings, delta)
	ambient.update(delta, camera_rig.target, atmosphere.night, camera_rig.distance)
	ViewMaterials.set_focus(camera_rig.target + Vector3(0, 1.0, 0))
	_update_audio(delta, h)
	buildings.set_smoke_tint(Color(0.9, 0.9, 0.92).lerp(Color(0.25, 0.27, 0.35), atmosphere.night).lerp(atmosphere.sun_color, 0.25 * (1.0 - atmosphere.night)))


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
			if world.height[world.index(x, y)] < world.water_level:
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
	var weather: Variant = world.get("weather")
	if weather is String and str(weather).contains("rain"):
		rain = 1.0
	elif weather is Dictionary and str((weather as Dictionary).get("kind", "")).contains("rain"):
		rain = float((weather as Dictionary).get("intensity", 1.0))
	return {
		"river": clampf(float(water) / maxf(float(samples) * 0.12, 1.0), 0.0, 1.0),
		"village": clampf(float(houses) / 8.0, 0.0, 1.0),
		"wind": clampf(0.25 + alt * 0.5 + cam_distance / 400.0, 0.0, 1.0),
		"rain": clampf(rain, 0.0, 1.0),
	}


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
