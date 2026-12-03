extends SceneTree
## Bird showcase and cost benchmark on the demo valley (needs a GPU: run
## without --headless, take the GPU lock, docs/specs/README.md §5).
##
##   godot --path godot -s res://src/view/creatures/bird_shots.gd -- [shots=close,mid,wide,golden]
##         [size=1920x1080] [preset=high] [frames=150] [out=<abs dir>] [prefix=birds_]
##         [bench=10]
##
## Tracking shots follow one bird of a species (the camera rig is snapped to
## it every frame), the other shots frame the village like tools/screenshot.gd.
## bench=N renders N seconds with the birds shown and N hidden and prints the
## CPU time of the bird update and the GPU frame time of both halves.

const SHOTS := {
	"close": {"track": "crow", "dist": 9.0, "yaw": 70.0, "tilt": -12.0, "hour": 10.5},
	"close_swallow": {"track": "swallow", "dist": 7.0, "yaw": 80.0, "tilt": -10.0, "hour": 11.0},
	"close_buzzard": {"track": "buzzard", "dist": 14.0, "yaw": 60.0, "tilt": -30.0, "hour": 13.0},
	"close_duck": {"track": "duck", "dist": 8.0, "yaw": 40.0, "tilt": -4.0, "hour": 10.0},
	"close_sparrow": {"track": "sparrow", "dist": 6.0, "yaw": 50.0, "tilt": -2.0, "hour": 9.5},
	"crow_ground": {"track": "crow", "landed": true, "dist": 5.0, "yaw": 70.0, "tilt": -4.0, "hour": 10.5},
	"sparrow_ground": {"track": "sparrow", "landed": true, "dist": 3.5, "yaw": 60.0, "tilt": -4.0, "hour": 10.0},
	"crow_roost": {"track": "crow", "landed": true, "dist": 13.0, "yaw": 200.0, "tilt": 18.0, "hour": 20.4, "warm": 240.0},
	"mid": {"track": "crow", "dist": 38.0, "yaw": 40.0, "tilt": -18.0, "hour": 11.0},
	"golden_close": {"track": "crow", "dist": 16.0, "yaw": 200.0, "tilt": -16.0, "hour": 19.0},
	"wide": {"off": Vector2(-3.0, -7.0), "yaw": 40.0, "dist": 135.0, "tilt": -23.0, "hour": 15.2},
	"golden": {"off": Vector2(0.0, -3.0), "yaw": 15.0, "dist": 118.0, "tilt": -25.0, "hour": 19.0},
	"field": {"off": Vector2(0.0, 0.0), "yaw": 30.0, "dist": 60.0, "tilt": -14.0, "hour": 9.0},
	"dusk": {"off": Vector2(-3.0, -7.0), "yaw": 40.0, "dist": 135.0, "tilt": -23.0, "hour": 20.6},
	"night": {"off": Vector2(0.0, -3.0), "yaw": 30.0, "dist": 78.0, "tilt": -18.0, "hour": 22.5},
	"fireflies": {"track": "duck", "landed": true, "dist": 14.0, "yaw": 200.0, "tilt": 4.0, "hour": 22.5, "warm": 20.0},
	"night_close": {"off": Vector2(-8.0, 6.0), "yaw": 40.0, "dist": 24.0, "tilt": -6.0, "hour": 22.5},
	"night_mid": {"off": Vector2(-4.0, 0.0), "yaw": 20.0, "dist": 45.0, "tilt": -12.0, "hour": 22.0},
	"day_close": {"off": Vector2(-8.0, 6.0), "yaw": 40.0, "dist": 24.0, "tilt": -6.0, "hour": 11.0},
}

var _args := {}
var _valley: Node3D
var _queue: Array[String] = []
var _frame := -1
var _wait := 150
var _out := ""
var _prefix := "birds_"
var _bench := 0.0
var _state := "warmup"
var _shot: Dictionary = {}
var _bench_t := 0.0
var _gpu: Array[PackedFloat32Array] = [PackedFloat32Array(), PackedFloat32Array()]
var _cpu_ms := PackedFloat32Array()
var _track := -1


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		if kv.size() == 2:
			_args[kv[0]] = kv[1]
	var dims := str(_args.get("size", "1920x1080")).split("x")
	var res := Vector2i(int(dims[0]), int(dims[1]))
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(res)
	root.size = res
	# Never render above 60 fps (owner rule; the GPU is shared with local AI).
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 60
	_wait = int(_args.get("frames", "150"))
	_out = str(_args.get("out", OS.get_user_data_dir() + "/bird_shots"))
	_prefix = str(_args.get("prefix", _prefix))
	_bench = float(_args.get("bench", "0"))
	var settings := root.get_node_or_null("Settings")
	if settings == null:
		settings = load("res://src/autoload/settings.gd").new()
		settings.name = "Settings"
		root.add_child(settings)
	settings.set("graphics_preset", str(_args.get("preset", "high")))
	settings.set("graphics_overrides", {})
	for s in str(_args.get("shots", "" if _bench > 0.0 else "close,mid,wide,golden")).split(",", false):
		if SHOTS.has(s):
			_queue.append(s)
	_valley = (load("res://src/view/valley.tscn") as PackedScene).instantiate() as Node3D
	_valley.set("force_demo", true)
	root.add_child(_valley)
	_valley.set("clock_running", false)
	DirAccess.make_dir_recursive_absolute(_out)
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)


func _ambient() -> Node:
	return _valley.get("ambient") as Node


## Position and flight direction of bird `index` of a species (falls back to
## the first instance of the legacy single bird MultiMesh).
func _bird(species: String, index: int) -> Array:
	var amb := _ambient()
	if amb == null:
		return [Vector3.ZERO, Vector3.FORWARD]
	if amb.has_method("bird_focus"):
		var d: Dictionary = amb.call("bird_focus", species, index)
		if not d.is_empty():
			return [d["pos"], d["dir"]]
	for c in amb.get_children():
		if c is MultiMeshInstance3D:
			var xf := (c as MultiMeshInstance3D).multimesh.get_instance_transform(index)
			return [xf.origin, -xf.basis.z.normalized()]
	return [Vector3.ZERO, Vector3.FORWARD]


func _place_camera() -> void:
	# hide=a,b: debug, hide ambient children by name (Birds, Pollen, Fireflies) or "ambient".
	for h in str(_args.get("hide", "")).split(",", false):
		var amb0 := _ambient()
		var n: Node = amb0 if h == "ambient" else (amb0.get_node_or_null(h) if amb0 != null else null)
		if n is Node3D:
			(n as Node3D).visible = false
	if str(_args.get("pollen", "1")) == "0":
		var amb := _ambient()
		var pol: Node = amb.get_node_or_null("Pollen") if amb != null else null
		if pol != null:
			(pol as Node3D).visible = false
	var rig: CameraRig = _valley.get("camera_rig")
	var terrain: ValleyTerrain = _valley.get("terrain")
	rig.input_enabled = false
	rig.min_distance = 2.0
	rig.dof_enabled = str(_args.get("dof", "1")) != "0"
	if _shot.has("track"):
		if _track < 0:
			_track = int(_shot.get("index", 0))
			var amb := _ambient()
			if bool(_shot.get("landed", false)) and amb.has_method("bird_focus"):
				for i in 60:
					var d: Dictionary = amb.call("bird_focus", str(_shot["track"]), i)
					if not d.is_empty() and float(d["land"]) > 0.95:
						_track = i
						break
		var b := _bird(str(_shot["track"]), _track)
		var dir: Vector3 = b[1]
		var heading := atan2(dir.x, dir.z)
		rig.set_view(b[0], heading + deg_to_rad(float(_shot["yaw"])), float(_shot["dist"]), deg_to_rad(float(_shot["tilt"])))
	else:
		var world: World = _valley.get("world")
		var c := Vector2(world.size * 0.5, world.size * 0.5)
		if not world.towns.is_empty():
			c = Vector2((world.towns[world.towns.keys()[0]] as Town).center)
		var p := (c + (_shot["off"] as Vector2)) * World.TILE_SIZE + Vector2.ONE
		rig.set_view(Vector3(p.x, terrain.height_at(p.x, p.y), p.y), deg_to_rad(float(_shot["yaw"])), float(_shot["dist"]), deg_to_rad(float(_shot["tilt"])))
	rig.snap()


func _start(name: String) -> void:
	_shot = SHOTS[name]
	_track = -1
	# Let the flocks live through some time at this hour first (roosting...).
	var amb := _ambient()
	var birds: Node = amb.get_node_or_null("Birds") if amb != null else null
	if birds != null and _shot.has("warm"):
		var fl: BirdFlocks = birds.get("flocks")
		fl.hour = float(_shot["hour"])
		for k in int(float(_shot["warm"]) * 10.0):
			fl.advance(0.1)
	_valley.set("time_override", float(_shot["hour"]))
	_valley.call("set_weather", "", 1.0, true)
	_valley.set("show_alerts", false)
	_frame = 0


func _process(delta: float) -> bool:
	if _frame < 0:
		_start(_queue[0] if not _queue.is_empty() else "wide")
		return false
	_frame += 1
	_place_camera()
	if _state == "warmup":
		if _queue.is_empty():
			if _frame >= _wait:
				_state = "bench" if _bench > 0.0 else "done"
			return _state == "done"
		# seq=N: N extra frames, `gap` frames apart (long exposures, blinking).
		var seq := int(_args.get("seq", "0"))
		var gap := int(_args.get("gap", "20"))
		if seq > 0 and _frame > _wait - seq * gap and (_wait - _frame) % gap == 0 and _frame < _wait:
			var simg := root.get_texture().get_image()
			simg.save_png("%s/%s%s_seq%d.png" % [_out, _prefix, _queue[0], (_wait - _frame) / gap])
		if _frame >= _wait:
			var name: String = _queue.pop_front()
			var img := root.get_texture().get_image()
			var path := "%s/%s%s.png" % [_out, _prefix, name]
			img.save_png(path)
			print("saved %s cam_dist=%.1f fps=%.0f" % [path, float(_shot.get("dist", 0.0)), Engine.get_frames_per_second()])
			if not _queue.is_empty():
				_start(_queue[0])
			else:
				_frame = 0
		return false
	if _state == "bench":
		_bench_t += delta
		var half := 0 if _bench_t < _bench else 1
		var amb := _ambient()
		var birds: Node = amb.get_node_or_null("Birds") if amb != null else null
		if birds != null:
			(birds as Node3D).visible = half == 0
			if half == 0 and birds.has_method("last_update_ms"):
				_cpu_ms.append(float(birds.call("last_update_ms")))
		_gpu[half].append(RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid()))
		if _bench_t >= _bench * 2.0:
			print("BENCH birds shown: gpu avg %.3f ms; hidden: gpu avg %.3f ms; bird CPU update avg %.4f ms max %.4f ms (%d frames)" % [
				_avg(_gpu[0]), _avg(_gpu[1]), _avg(_cpu_ms), _max(_cpu_ms), _cpu_ms.size()])
			return true
		return false
	return true


static func _avg(a: PackedFloat32Array) -> float:
	var t := 0.0
	for v in a:
		t += v
	return t / float(maxi(a.size(), 1))


static func _max(a: PackedFloat32Array) -> float:
	var m := 0.0
	for v in a:
		m = maxf(m, v)
	return m
