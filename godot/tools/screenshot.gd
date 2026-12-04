extends SceneTree
## Renders fixed shots of the demo valley to docs/screenshots/ and/or runs a
## frame-time benchmark. Needs a GPU (run without --headless), take the GPU
## lock first (docs/specs/README.md §5).
##
##   godot --path godot -s res://tools/screenshot.gd -- [shots=wide,golden,night,street]
##         [preset=high] [size=1920x1080] [frames=120] [out=res://docs/screenshots]
##         [bench=20] [prefix=] [format=png|jpg] [world=demo|sim|file:<SimCodec file>] [seed=1] [days=6] [town=wagon|big_valley]
##         [at=x,y|bridge|bridge:N] [yaw=] [dist=] [tilt=] [hour=] [bridge_stage=0..3]
##
## `at` frames every shot on a tile instead of the town centre (`bridge`: the
## first `bridge` structure, `bridge:N` the N-th by id); yaw/dist/tilt/hour
## override the shot's camera and time of day; `bridge_stage` turns every
## `bridge` of a sim/file world into a construction site of that stage.
##
## Shots are framed relative to the first town's centre (tile offsets, yaw in
## degrees, camera distance in metres, tilt in degrees, hour of day).

const SHOTS := {
	"wide": {"off": Vector2(-3.0, -7.0), "yaw": 40.0, "dist": 135.0, "tilt": -23.0, "hour": 15.2},
	"golden": {"off": Vector2(0.0, -3.0), "yaw": 15.0, "dist": 118.0, "tilt": -25.0, "hour": 19.0},
	"night": {"off": Vector2(0.0, -3.0), "yaw": 30.0, "dist": 78.0, "tilt": -18.0, "hour": 22.5},
	"street": {"off": Vector2(2.0, 3.0), "yaw": 15.0, "dist": 26.0, "tilt": 3.0, "hour": 16.3},
	"market": {"off": Vector2(3.0, 2.0), "yaw": -25.0, "dist": 14.0, "tilt": 2.0, "hour": 11.0},
	"overview": {"off": Vector2(0.0, 0.0), "yaw": 15.0, "dist": 240.0, "tilt": 0.0, "hour": 13.0},
	"dawn": {"off": Vector2(-6.0, 4.0), "yaw": -70.0, "dist": 85.0, "tilt": -8.0, "hour": 6.6},
	"hero": {"off": Vector2(-3.0, -4.0), "yaw": 62.0, "dist": 100.0, "tilt": -31.0, "hour": 18.45},
	"rain": {"off": Vector2(0.0, -3.0), "yaw": 30.0, "dist": 70.0, "tilt": -12.0, "hour": 14.0, "weather": "rain"},
	"rain_street": {"off": Vector2(2.0, 3.0), "yaw": 15.0, "dist": 24.0, "tilt": 2.0, "hour": 15.0, "weather": "rain"},
	"overcast": {"off": Vector2(-3.0, -7.0), "yaw": 40.0, "dist": 135.0, "tilt": -23.0, "hour": 12.0, "weather": "overcast"},
	"miracles": {"off": Vector2(0.0, 2.0), "yaw": 20.0, "dist": 38.0, "tilt": 0.0, "hour": 17.5, "hand": true,
		"fx": [["heal", Vector2(-3, -1)], ["bless", Vector2(-6, 13)], ["hasten", Vector2(2, -8)], ["inspire", Vector2(3, 2)], ["provide", Vector2(-3, 8)]]},
	"smite": {"off": Vector2(0.0, 0.0), "yaw": 200.0, "dist": 30.0, "tilt": 0.0, "hour": 21.0, "fx": [["smite", Vector2(1, 1)], ["rain", Vector2(-6, 14)]], "fx_lead": 25},
	"fx_row": {"off": Vector2(-14.0, 9.0), "yaw": 0.0, "dist": 34.0, "tilt": -4.0, "hour": 16.0, "hand": true, "fx_lead": 45,
		"fx": [["heal", Vector2(-22, 7)], ["bless", Vector2(-18, 7)], ["hasten", Vector2(-14, 7)], ["inspire", Vector2(-10, 7)], ["provide", Vector2(-7, 7)], ["move", Vector2(-20, 12)], ["smite", Vector2(-12, 12)], ["rain", Vector2(-16, 4)]]},
	"faces": {"off": Vector2(0.0, -1.0), "yaw": 165.0, "dist": 9.0, "tilt": 3.0, "hour": 11.0},
	"night_top": {"off": Vector2(0.0, -2.0), "yaw": 10.0, "dist": 95.0, "tilt": 0.0, "hour": 23.5},
	"dusk": {"off": Vector2(-3.0, -7.0), "yaw": 40.0, "dist": 135.0, "tilt": -23.0, "hour": 20.8},
	"predawn": {"off": Vector2(0.0, -2.0), "yaw": 200.0, "dist": 95.0, "tilt": -6.0, "hour": 5.0},
	"top": {"off": Vector2(0.0, -2.0), "yaw": 10.0, "dist": 95.0, "tilt": 0.0, "hour": 10.5},
}

var _args := {}
var _valley: Node3D
var _queue: Array[String] = []
var _frame := 0
var _wait := 120
var _out := "res://docs/screenshots"
var _bench := 0.0
var _bench_times: PackedFloat32Array = PackedFloat32Array()
var _bench_t := 0.0
var _state := "warmup"
var _last_us := 0
var _prefix := ""
var _fx: Array = []
var _fx_lead := 60
var _center := Vector2.ZERO


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		if kv.size() == 2:
			_args[kv[0]] = kv[1]
	var size_s: String = _args.get("size", "1920x1080")
	var dims := size_s.split("x")
	var res := Vector2i(int(dims[0]), int(dims[1]))
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(res)
	root.size = res
	# Never render above 60 fps, also in tools and benchmarks (owner rule; the GPU
	# is shared with local AI and image generation). Benchmarks report <= 60.
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 60
	_wait = int(_args.get("frames", "120"))
	_out = _args.get("out", _out)
	_bench = float(_args.get("bench", "0"))
	_prefix = _args.get("prefix", "")
	var settings := root.get_node_or_null("Settings")
	if settings == null:
		settings = load("res://src/autoload/settings.gd").new()
		settings.name = "Settings"
		root.add_child(settings)
	settings.set("graphics_preset", str(_args.get("preset", "high")))
	settings.set("graphics_overrides", {})
	var shots: String = _args.get("shots", "" if _bench > 0.0 else "wide,golden,night,street")
	for s in shots.split(",", false):
		if SHOTS.has(s):
			_queue.append(s)
	var scene := load("res://src/view/valley.tscn") as PackedScene
	_valley = scene.instantiate() as Node3D
	_valley.set("force_demo", true)
	var world_arg := str(_args.get("world", "demo"))
	if world_arg.begins_with("file:"):
		# A cached SimCodec world (tools/screenshot_bench.py grows one).
		_valley.set("preset_world", SimCodec.decode(FileAccess.get_file_as_bytes(world_arg.trim_prefix("file:"))))
	elif world_arg == "sim":
		_valley.set("preset_world", _sim_world(int(_args.get("seed", "1")), int(_args.get("days", "6")), str(_args.get("town", "wagon"))))
	if _args.has("bridge_stage") and _valley.get("preset_world") != null:
		# Visual review of the construction stages: every bridge as a site.
		var pw: World = _valley.get("preset_world")
		for id in pw.structures:
			var st: Structure = pw.structures[id]
			if st.type == "bridge":
				st.stage = clampi(int(_args["bridge_stage"]), 0, 3)
				st.state = Structure.State.BUILDING if st.stage < 3 else Structure.State.DONE
				st.progress = float(st.stage) / 3.0
	root.add_child(_valley)
	_valley.set("clock_running", false)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out))
	_frame = -1   # shots are set up on the first frame, once the valley is ready


func _apply_debug() -> void:
	var dbg: String = _args.get("debug", "")
	var atm: ValleyAtmosphere = _valley.get("atmosphere")
	for flag in dbg.split(",", false):
		match flag:
			"nofog":
				atm.env.fog_enabled = false
			"noshadow":
				atm.sun.shadow_enabled = false
			"nodof":
				(_valley.get("camera_rig") as CameraRig).dof_enabled = false
			"novol":
				atm.env.volumetric_fog_enabled = false
				atm.volumetric = false
			"nowater":
				(_valley.get("water") as Node3D).visible = false
			"nosdfgi":
				atm.env.sdfgi_enabled = false
			"nosun":
				atm.sun.visible = false
			"noamb":
				atm.env.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
				atm.env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
			"nosky":
				atm.env.background_mode = Environment.BG_COLOR
				atm.env.background_color = Color.BLACK
			"noadjust":
				atm.env.adjustment_enabled = false
				atm.env.glow_enabled = false
			"nograss":
				var n: Node = _valley.get("nature")
				n.get_node("Grass").visible = false
			_:
				# hide_<NodeName>: hide any valley node by name, e.g. hide_HorizonForest.
				if flag.begins_with("hide_"):
					var h := _valley.find_child(flag.substr(5), true, false) as Node3D
					if h != null:
						h.visible = false


func _setup_shot(name: String) -> void:
	var s: Dictionary = SHOTS[name]
	var rig: CameraRig = _valley.get("camera_rig")
	var terrain: ValleyTerrain = _valley.get("terrain")
	var world: World = _valley.get("world")
	var c := Vector2(world.size * 0.5, world.size * 0.5)
	if not world.towns.is_empty():
		var t: Town = world.towns[world.towns.keys()[0]]
		c = Vector2(t.center)
	var off: Vector2 = s["off"]
	var at := _focus_tile(world)
	if at.x >= 0:
		c = Vector2(at)
		off = Vector2.ZERO
	var p := (c + off) * World.TILE_SIZE + Vector2.ONE
	var target := Vector3(p.x, terrain.height_at(p.x, p.y), p.y)
	rig.input_enabled = false
	rig.set_view(target, deg_to_rad(float(_args.get("yaw", s["yaw"]))), float(_args.get("dist", s["dist"])), deg_to_rad(float(_args.get("tilt", s["tilt"]))))
	rig.snap()
	_valley.set("time_override", float(_args.get("hour", s["hour"])))
	(_valley.get("effects") as ValleyEffects).clear()
	_valley.call("set_weather", str(s.get("weather", _args.get("weather", ""))), 1.0, true)
	_valley.set("hand_enabled", bool(s.get("hand", false)))
	var hand: ValleyHand = _valley.get("hand")
	hand.fixed_point = target + Vector3(9, 0, -3) if bool(s.get("hand", false)) else Vector3.INF
	_fx = s.get("fx", [])
	_fx_lead = int(s.get("fx_lead", 60))
	_center = c
	_frame = 0


## The tile named by `at=` (-1, -1 when unset or not found).
func _focus_tile(world: World) -> Vector2i:
	var at := str(_args.get("at", ""))
	if at == "":
		return Vector2i(-1, -1)
	if at.begins_with("bridge"):
		var want := int(at.get_slice(":", 1)) if at.contains(":") else 0
		var n := 0
		for id in World.sorted_ids(world.structures):
			var st: Structure = world.structures[id]
			if st.type == "bridge":
				if n == want:
					return st.tile
				n += 1
		return Vector2i(-1, -1)
	var xy := at.split(",")
	return Vector2i(int(xy[0]), int(xy[1])) if xy.size() == 2 else Vector2i(-1, -1)


func _process(delta: float) -> bool:
	if _frame < 0:
		_apply_debug()
		_setup_shot(_queue[0] if not _queue.is_empty() else str(_args.get("view", "top")))
		return false
	_frame += 1
	if _state == "warmup":
		if _queue.is_empty():
			if _frame >= _wait:
				_state = "bench" if _bench > 0.0 else "done"
				_last_us = Time.get_ticks_usec()
			return false
		if not _fx.is_empty() and _frame == maxi(_wait - _fx_lead, 1):
			for f in _fx:
				_valley.call("play_power_effect", str(f[0]), (_center + Vector2(f[1])))
		if _frame >= _wait:
			var name: String = _queue.pop_front()
			var img := root.get_texture().get_image()
			var jpg := str(_args.get("format", "png")) == "jpg"
			var path := "%s/%s%s.%s" % [_out, _prefix, name, "jpg" if jpg else "png"]
			if jpg:
				img.save_jpg(ProjectSettings.globalize_path(path), 0.92)
			else:
				img.save_png(ProjectSettings.globalize_path(path))
			var atm: ValleyAtmosphere = _valley.get("atmosphere")
			print("saved %s %s hour=%.2f night=%.2f sun_e=%.3f sun_c=%s amb_e=%.2f exp=%.2f fps=%.0f lights=%d" % [path, img.get_size(), atm.hour, atm.night,
					atm.sun.light_energy, atm.sun.light_color, atm.env.ambient_light_energy, atm.env.tonemap_exposure, Engine.get_frames_per_second(),
					_count_lights(root)])
			if not _queue.is_empty():
				_setup_shot(_queue[0])
			else:
				_frame = 0
		return false
	if _state == "bench":
		var now := Time.get_ticks_usec()
		_bench_times.append(float(now - _last_us) / 1000.0)
		_last_us = now
		_bench_t += delta
		var rig: CameraRig = _valley.get("camera_rig")
		rig.yaw += delta * 0.25
		if _bench_t >= _bench:
			_report()
			return true
		return false
	return true


func _report() -> void:
	var times := _bench_times.duplicate()
	times.sort()
	var total := 0.0
	for t in times:
		total += t
	var avg := total / float(maxi(times.size(), 1))
	var p99 := times[int(times.size() * 0.99)] if times.size() > 0 else 0.0
	var p50 := times[int(times.size() * 0.5)] if times.size() > 0 else 0.0
	print("viewport %s, window %s, adapter %s" % [root.get_visible_rect().size, DisplayServer.window_get_size(), RenderingServer.get_video_adapter_name()])
	print("BENCH preset=%s size=%s frames=%d avg=%.2fms (%.1f fps) median=%.2fms p99=%.2fms (1%%-low %.1f fps) vram=%.0fMB" % [
		_args.get("preset", "high"), _args.get("size", "1920x1080"), times.size(), avg, 1000.0 / avg,
		p50, p99, 1000.0 / maxf(p99, 0.001),
		Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0])


func _count_lights(n: Node) -> int:
	var c := 1 if (n is Light3D and (n as Light3D).visible) else 0
	for ch in n.get_children():
		c += _count_lights(ch)
	return c


## A real SIM world: generated, then grown by the autoplayer for `days`.
func _sim_world(seed_value: int, days: int, preset: String) -> World:
	var w := SimSetup.start_new_world(192, seed_value, "solo", [1], preset if preset in ["wagon", "big_valley"] else "wagon")
	var town: Town = w.towns[World.sorted_ids(w.towns)[0]]
	# Whole days, then into the late morning so villagers are up and about.
	for d in days + 1:
		for h in (24 if d < days else 11):
			for cmd in SimAutoPlayer.think(w, town, "greedy"):
				SimCommands.execute(w, 1, cmd)
			Sim.run(w, World.TICKS_PER_HOUR)
	print("sim world: %d structures, %d people, tick %d" % [w.structures.size(), w.people.size(), w.tick])
	return w
