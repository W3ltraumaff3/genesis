extends SceneTree
## Rendered frame-time benchmark of the valley view in a grown town, with the
## Game autoload ticking the world at real speeds (1x, 20x) and the greedy
## autoplayer building through commands like a player. Measures what the 60 fps
## cap hides: GPU and CPU render time per frame, process time, the view's own
## per-layer script time (Valley.profile) and frame spikes with their cause.
##
## Needs a GPU (no --headless): run it through tools/screenshot_bench.py, which
## takes the GPU lock and gives Godot a temporary user data dir (the player's
## settings and saves are never read or written; AI disabled). By hand:
##   godot --path godot -s res://tools/screenshot_bench.gd -- cache=<file> [people=119]
##         [preset=high] [size=WxH] [phases=1x,10x,10x_wide,night_10x] [secs=10]
## Without size= it runs borderless fullscreen at the desktop resolution (as
## players do) and the 3D render resolution is Settings.render_height.
##         [shots=<dir>] [days=160]
## `grow_only=1` (works headless) only grows and caches the town.
## `load=N` renders N copies of the view per frame (still capped at 60 fps) so
## the GPU runs at full clocks; then it also prints the estimated fps on the
## reference cards (weak-GPU estimate, docs/specs/graphics.md §2a).
## The town is grown headless on the first run (SimAutoPlayer "greedy", big
## valley start) and cached in `cache` (SimCodec bytes).
## Phases: <speed>x[_wide|_close][_night|_golden][_hide-Layer-Layer], e.g.
## 10x_wide_night or 1x_hide-Grass-Trees (node names under the valley).

const SETTLE := 2.0

var _args := {}
var _valley: Node3D
var _game: Node
var _phases: PackedStringArray = []
var _phase := -1
var _phase_t := 0.0
var _measuring := false
var _secs := 10.0
var _bot_hour := -1
var _rid: RID
var _last_us := 0
var _rows: Array[String] = []
var _shots := ""
var _shot_pending := ""
## record=<fps>: saves frames while measuring (diagnosis) and logs the
## effects started in between.
var _record := 0.0
var _record_t := 0.0
var _record_n := 0
var _fx_seen := 0
var _shot_wait := 0
# Per-phase samples.
var _dt: PackedFloat32Array = []
var _gpu: PackedFloat32Array = []
var _cpu: PackedFloat32Array = []
var _proc: PackedFloat32Array = []
var _view: PackedFloat32Array = []
var _prof_last: Dictionary = {}
var _prof_sum: Dictionary = {}
var _spikes: Array[String] = []
## Longest sim tick (incl. its commands and signal handlers) and the
## autoplayer's time in the frame, for the spike causes.
var _tick_prev_us := 0
var _tick_max_ms := 0.0
var _tick_frame_ms := 0.0
var _bot_ms := 0.0
var _bot_frame_ms := 0.0
var _bot_end_us := 0
var _ticks_start := 0
var _draws := 0.0
var _objects := 0.0
var _prims := 0.0
var _structs_rev := 0
var _frame_start_us := 0
var _hidden: Array[Node] = []
var _copies: Array[SubViewport] = []
var _proc_ms := 0.0   ## main-thread time from this script's _process to frame_pre_draw (all node processing)


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		if kv.size() == 2:
			_args[kv[0]] = kv[1]
	if _args.has("grow_only"):
		_town()
		_phase = 1 << 20
		quit()
		return
	var res := DisplayServer.screen_get_size()
	if _args.has("size"):
		# A borderless window of exactly this size at the screen's corner.
		var dims := str(_args["size"]).split("x")
		res = Vector2i(int(dims[0]), int(dims[1]))
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, true)
		DisplayServer.window_set_position(DisplayServer.screen_get_position())
		DisplayServer.window_set_size(res)
		root.size = res
	else:
		# As players run it: borderless fullscreen at the desktop resolution;
		# the 3D render resolution comes from Settings.render_height (FSR
		# upscaling, the interface at native), see graphics.md §2a.
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	# Never render above 60 fps (owner rule): frame times are capped at 16.7 ms,
	# the headroom shows in the GPU/CPU render times.
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 60
	_secs = float(_args.get("secs", "10"))
	_phases = str(_args.get("phases", "1x,10x,10x_wide,night_10x")).split(",", false)
	_shots = str(_args.get("shots", ""))
	_record = float(_args.get("record", "0"))
	if _shots != "":
		DirAccess.make_dir_recursive_absolute(_shots)
	var settings := root.get_node_or_null("Settings")
	if settings != null:
		settings.set("graphics_preset", str(_args.get("preset", "high")))
		var ov: Variant = JSON.parse_string(str(_args.get("overrides", "{}")))
		settings.set("graphics_overrides", ov if ov is Dictionary else {})
	var w := _town()
	_game = root.get_node_or_null("Game")
	_game.call("set_world", w, true)
	_game.call("set_speed", 0)
	var scene := load("res://src/view/valley.tscn") as PackedScene
	_valley = scene.instantiate() as Node3D
	root.add_child(_valley)
	_valley.set("profiling", true)
	_rid = root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(_rid, true)
	# load=N: N-1 extra copies of the 3D view per frame keep the GPU at full
	# clocks (an idle GPU downclocks and every frame looks slower than it is);
	# the cost of one view is the root viewport's GPU time.
	for i in int(_args.get("load", "1")) - 1:
		var sv := SubViewport.new()
		sv.size = res
		sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		var cam := Camera3D.new()
		sv.add_child(cam)
		root.add_child(sv)
		cam.make_current()
		_copies.append(sv)
	RenderingServer.frame_pre_draw.connect(func() -> void:
		_proc_ms = float(Time.get_ticks_usec() - _frame_start_us) / 1000.0
		_tick_frame_ms = _tick_max_ms
		_tick_max_ms = 0.0
		_bot_frame_ms = _bot_ms)
	_game.connect("tick_advanced", func(_t: int) -> void:
		var t := Time.get_ticks_usec()
		_tick_max_ms = maxf(_tick_max_ms, float(t - maxi(_tick_prev_us, _bot_end_us)) / 1000.0)
		_tick_prev_us = t)
	print("BENCH world: %d people, %d structures, preset %s, window %s, adapter %s" % [w.people.size(), w.structures.size(),
		str(_args.get("preset", "high")), res, RenderingServer.get_video_adapter_name()])


## The cached grown town, or a new one grown headless (and cached).
func _town() -> World:
	var cache := str(_args.get("cache", ""))
	var want := int(_args.get("people", "119"))
	if cache != "" and FileAccess.file_exists(cache):
		var w0 := SimCodec.decode(FileAccess.get_file_as_bytes(cache))
		if w0 != null and w0.people.size() >= want * 0.9:
			return w0
	var w := SimSetup.start_new_world(192, int(_args.get("seed", "1")), "solo", [1], "big_valley")
	var town: Town = w.towns[World.sorted_ids(w.towns)[0]]
	var days := int(_args.get("days", "160"))
	for d in days:
		for h in 24:
			for cmd in SimAutoPlayer.think(w, town, "greedy"):
				SimCommands.execute(w, 1, cmd)
			Sim.run(w, World.TICKS_PER_HOUR)
		if _living(w) >= want:
			break
	# Into the late morning so villagers are up and about.
	for h in 11:
		Sim.run(w, World.TICKS_PER_HOUR)
	print("BENCH grew town: %d living people, %d structures, day %d" % [_living(w), w.structures.size(), w.tick / World.TICKS_PER_DAY])
	if cache != "":
		var f := FileAccess.open(cache, FileAccess.WRITE)
		if f != null:
			f.store_buffer(SimCodec.encode(w))
			f.close()
	return w


static func _living(w: World) -> int:
	var n := 0
	for id in w.people:
		if (w.people[id] as Person).alive:
			n += 1
	return n


func _start_phase(i: int) -> void:
	_phase = i
	_phase_t = 0.0
	_measuring = false
	var ph := _phases[i]
	var speed := int(ph.get_slice("x", 0))
	# Directly, so any speed can be measured (Game.SPEEDS may not list it).
	_game.set("speed", speed)
	var w: World = _game.get("world")
	var rig: CameraRig = _valley.get("camera_rig")
	var t: Town = w.towns[World.sorted_ids(w.towns)[0]]
	var c := Vector3(t.center.x * 2.0 + 1.0, 0, t.center.y * 2.0 + 1.0)
	var terrain: ValleyTerrain = _valley.get("terrain")
	c.y = terrain.height_at(c.x, c.z)
	var dist := 95.0
	if ph.contains("wide"):
		dist = 200.0
	elif ph.contains("close"):
		dist = 30.0
	rig.input_enabled = false
	rig.set_view(c, deg_to_rad(10.0), dist)
	rig.snap()
	var hour := 11.0
	if ph.contains("night"):
		hour = 22.5
	elif ph.contains("golden"):
		hour = 19.0
	_valley.set("time_override", hour)
	# "<phase>_hide-Grass-Trees": layers hidden for a cost breakdown.
	for n in _hidden:
		if is_instance_valid(n):
			(n as Node3D).visible = true
	_hidden.clear()
	var at := ph.find("hide-")
	if at >= 0:
		for layer in ph.substr(at + 5).split("-", false):
			var node := _valley.find_child(layer, true, false)
			if node is Node3D:
				(node as Node3D).visible = false
				_hidden.append(node)


func _process(delta: float) -> bool:
	if _phase > _phases.size():
		return true
	if _phase < 0:
		_start_phase(0)
		_last_us = Time.get_ticks_usec()
		return false
	var now := Time.get_ticks_usec()
	_frame_start_us = now
	_bot()
	_bot_end_us = Time.get_ticks_usec()
	_bot_ms = float(_bot_end_us - now) / 1000.0
	var dt := float(now - _last_us) / 1000.0
	_last_us = now
	_phase_t += delta
	var rig: CameraRig = _valley.get("camera_rig")
	rig.yaw += delta * 0.05
	_sync_copies(rig.camera)
	if _shot_pending != "":
		_shot_wait -= 1
		if _shot_wait <= 0:
			var img := root.get_texture().get_image()
			img.save_jpg(_shots.path_join("%s.jpg" % _shot_pending), 0.9)
			print("BENCH shot ", _shots.path_join("%s.jpg" % _shot_pending))
			_shot_pending = ""
			return _next_phase()
		return false
	if not _measuring:
		if _phase_t >= SETTLE:
			_measuring = true
			_phase_t = 0.0
			_reset_samples()
			print("BENCH measure ", _phases[_phase])
		return false
	_sample(dt)
	var fx: Array = (_valley.get("effects") as Node).get("played")
	while _fx_seen < fx.size():
		print("BENCH fx %.2f %s" % [_phase_t, fx[_fx_seen]])
		_fx_seen += 1
	if _record > 0.0 and _shots != "":
		_record_t += delta
		if _record_t >= 1.0 / _record:
			_record_t = 0.0
			var rimg := root.get_texture().get_image()
			var rpath := _shots.path_join("rec_%s_%04d.png" % [_phases[_phase], _record_n])
			rimg.save_png(rpath)
			print("BENCH rec %.2f %s" % [_phase_t, rpath.get_file()])
			_record_n += 1
	if _phase_t >= _secs:
		_report_phase()
		if _shots != "":
			_shot_pending = "%s_%s" % [str(_args.get("preset", "high")), _phases[_phase]]
			_shot_wait = 3
			return false
		return _next_phase()
	return false


func _sync_copies(src: Camera3D) -> void:
	for sv in _copies:
		sv.msaa_3d = root.msaa_3d
		sv.screen_space_aa = root.screen_space_aa
		sv.use_taa = root.use_taa
		sv.scaling_3d_mode = root.scaling_3d_mode
		sv.scaling_3d_scale = root.scaling_3d_scale
		sv.mesh_lod_threshold = root.mesh_lod_threshold
		var cam := sv.get_child(0) as Camera3D
		cam.global_transform = src.global_transform
		cam.fov = src.fov
		cam.near = src.near
		cam.far = src.far
		cam.attributes = src.attributes


## Starts the next phase; true (quit) after the last one.
func _next_phase() -> bool:
	_last_us = Time.get_ticks_usec()
	if _phase + 1 >= _phases.size():
		_finish()
		return true
	_start_phase(_phase + 1)
	return false


func _reset_samples() -> void:
	_dt.clear()
	_gpu.clear()
	_cpu.clear()
	_proc.clear()
	_view.clear()
	_spikes.clear()
	_prof_sum.clear()
	_prof_last = (_valley.get("profile") as Dictionary).duplicate()
	_draws = 0.0
	_objects = 0.0
	_prims = 0.0
	var w: World = _game.get("world")
	_ticks_start = w.tick
	_structs_rev = w.structures_revision


func _sample(dt: float) -> void:
	_dt.append(dt)
	_gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(_rid))
	_cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(_rid) + RenderingServer.get_frame_setup_time_cpu())
	_proc.append(_proc_ms)
	_draws += Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
	_objects += Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)
	_prims += Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
	var prof: Dictionary = _valley.get("profile")
	prof["~people_new"] = int((_valley.get("people") as Node).get("make_usec"))
	var frame_view := 0.0
	var parts: Array[String] = []
	for k in prof:
		var d := float(int(prof[k]) - int(_prof_last.get(k, 0))) / 1000.0
		_prof_sum[k] = float(_prof_sum.get(k, 0.0)) + d
		if not str(k).begins_with("~"):
			frame_view += d
		if d > 4.0:
			parts.append("%s %.1f" % [k, d])
	_prof_last = prof.duplicate()
	_view.append(frame_view)
	var w: World = _game.get("world")
	if dt > 33.0:
		print("BENCH spike-at %.2f %.0fms" % [_phase_t, dt])
		_spikes.append("%.0fms (proc %.1f view %.1f gpu %.1f tick %.1f bot %.1f%s%s)" % [dt, _proc[_proc.size() - 1], frame_view, _gpu[_gpu.size() - 1], _tick_frame_ms, _bot_frame_ms,
			(" " + ", ".join(parts)) if not parts.is_empty() else "", " structures changed" if w.structures_revision != _structs_rev else ""])
	_structs_rev = w.structures_revision


static func _stats(a: PackedFloat32Array) -> Array:
	if a.is_empty():
		return [0.0, 0.0, 0.0, 0.0]
	var s := a.duplicate()
	s.sort()
	var total := 0.0
	for v in s:
		total += v
	return [total / s.size(), s[int(s.size() * 0.5)], s[mini(int(s.size() * 0.99), s.size() - 1)], s[s.size() - 1]]


func _report_phase() -> void:
	var n := maxi(_dt.size(), 1)
	var d := _stats(_dt)
	var g := _stats(_gpu)
	var c := _stats(_cpu)
	var p := _stats(_proc)
	var v := _stats(_view)
	var w: World = _game.get("world")
	var over50 := 0
	for x in _dt:
		if x > 50.0:
			over50 += 1
	var row := "BENCH %-6s %-5s %-14s fps %5.1f | frame avg %5.1f p99 %5.1f max %6.1f >50ms %d | gpu avg %5.1f p99 %5.1f | cpu-render avg %4.1f p99 %4.1f | process avg %4.1f p99 %5.1f max %6.1f | view avg %4.1f max %5.1f | draws %d objs %d prims %dk | ticks %d" % [
		str(_args.get("preset", "high")), "%dp" % int(round(float(root.size.y) * root.scaling_3d_scale)), _phases[_phase],
		1000.0 / maxf(float(d[0]), 0.001), d[0], d[2], d[3], over50,
		g[0], g[2], c[0], c[2], p[0], p[2], p[3], v[0], v[3],
		int(_draws / n), int(_objects / n), int(_prims / n / 1000.0), w.tick - _ticks_start]
	print(row)
	_rows.append(row)
	_estimate(float(g[0]))
	var parts: Array[String] = []
	var keys := _prof_sum.keys()
	keys.sort()
	for k in keys:
		parts.append("%s %.2f" % [k, float(_prof_sum[k]) / n])
	print("BENCH   view ms/frame: ", ", ".join(parts))
	var ps: Dictionary = (_valley.get("people") as Node).get("stats")
	print("BENCH   people: ", ps)
	for s in _spikes.slice(0, 12):
		print("BENCH   spike ", s)
	var budget: GpuBudget = _valley.get("gpu_budget")
	print("BENCH   gpu budget: ", budget.stats())
	print("BENCH end ", _phases[_phase])


## Reference cards relative to the card measured here (RX 9070 XT), see
## docs/specs/graphics.md §2a: estimated fps when this view runs there.
const REFERENCE := [["Steam Deck", 20.0], ["GTX 1060 / RX 580", 6.0], ["RTX 3060 / RX 7600", 2.75], ["RX 9070 XT", 1.0]]


func _estimate(gpu_ms: float) -> void:
	if _copies.is_empty():
		return
	var parts: Array[String] = []
	for r in REFERENCE:
		parts.append("%s %.0f fps" % [r[0], minf(1000.0 / maxf(gpu_ms * float(r[1]), 0.01), 60.0)])
	var render := "%dp" % int(round(float(root.size.y) * root.scaling_3d_scale))
	print("BENCH   estimate (%s %s render, %.2f ms here at full clocks): %s" % [str(_args.get("preset", "high")), render, gpu_ms, ", ".join(parts)])


func _finish() -> void:
	print("BENCH done")


## The greedy autoplayer once per game hour, through Game like the UI.
func _bot() -> void:
	var w: World = _game.get("world")
	if w == null or int(_game.get("speed")) == 0:
		return
	var hour := w.tick / World.TICKS_PER_HOUR
	if hour == _bot_hour:
		return
	_bot_hour = hour
	for tid in World.sorted_ids(w.towns):
		var t: Town = w.towns[tid]
		for c in SimAutoPlayer.think(w, t, "greedy"):
			_game.call("submit_command", 1, c)
