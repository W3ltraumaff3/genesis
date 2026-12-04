extends SceneTree
## Traffic showcase and cost benchmark on the demo valley (needs a GPU: run
## without --headless and take the GPU lock, docs/specs/README.md §5).
##
##   godot --path godot -s res://src/view/vehicles/traffic_shots.gd -- [eras=0,5,6,7,9]
##         [shots=street,wide,night,lineup,train] [size=1600x900] [preset=high]
##         [frames=150] [out=<abs dir>] [prefix=traffic_] [bench=10] [pop=1200]
##
## Every era (a stage index) gets each shot: the valley's town is drawn as that
## stage, a synthetic rail line (industrial+), a tram line along the roads
## (electric+) and a monorail loop (modern) are fed in, as the rail sim will
## do later. "street"/"night" follow a characteristic vehicle, "train" the
## first train, "lineup" shows every vehicle of the era side by side.
## bench=N renders N seconds with traffic and N without (busy modern town,
## pop=residents) and prints the traffic CPU update time and GPU frame times.

const SHOTS := {
	"street": {"follow": true, "dist": 15.0, "yaw": 35.0, "tilt": 16.0, "hour": 11.0},
	"plaza": {"off": Vector2(2.0, 3.0), "dist": 26.0, "yaw": 15.0, "tilt": 3.0, "hour": 16.3},
	"wide": {"off": Vector2(-3.0, -4.0), "dist": 100.0, "yaw": 62.0, "tilt": -31.0, "hour": 15.0},
	"night": {"follow": true, "dist": 17.0, "yaw": 40.0, "tilt": 16.0, "hour": 22.3},
	"night_wide": {"off": Vector2(0.0, -3.0), "dist": 78.0, "yaw": 30.0, "tilt": -18.0, "hour": 22.5},
	"lineup": {"lineup": true, "dist": 16.0, "yaw": 0.0, "tilt": -2.0, "hour": 10.5},
	"train": {"train": true, "dist": 26.0, "yaw": 40.0, "tilt": 20.0, "hour": 16.0},
}

## Vehicles worth following per era (first found wins).
const FOLLOW := [
	["covered_wagon", "horse_cart", "ox_cart", "hand_cart"],
	["coach", "carriage", "horse_cart"],
	["dray", "coach", "carriage"],
	["early_car", "early_lorry", "bicycle"],
	["bus", "car", "van"],
]

var _args := {}
var _valley: Node3D
var _queue: Array = []        ## [stage, shot]
var _frame := -1
var _wait := 150
var _out := ""
var _prefix := "traffic_"
var _bench := 0.0
var _bench_t := 0.0
var _state := "shots"
var _stage := 0
var _shot: Dictionary = {}
var _follow_id := -1
var _lineup: Node3D
var _gpu: Array[PackedFloat32Array] = [PackedFloat32Array(), PackedFloat32Array()]
var _cpu := PackedFloat32Array()
var _drawn := PackedInt32Array()


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		if kv.size() == 2:
			_args[kv[0]] = kv[1]
	var dims := str(_args.get("size", "1600x900")).split("x")
	var res := Vector2i(int(dims[0]), int(dims[1]))
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(res)
	root.size = res
	# Never render above 60 fps (owner rule; the GPU is shared with local AI).
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 60
	_wait = int(_args.get("frames", "150"))
	_out = str(_args.get("out", OS.get_user_data_dir() + "/traffic_shots"))
	_prefix = str(_args.get("prefix", _prefix))
	_bench = float(_args.get("bench", "0"))
	var settings := root.get_node_or_null("Settings")
	if settings == null:
		settings = load("res://src/autoload/settings.gd").new()
		settings.name = "Settings"
		root.add_child(settings)
	settings.set("graphics_preset", str(_args.get("preset", "high")))
	settings.set("graphics_overrides", {})
	if _bench > 0.0:
		_state = "bench"
		_stage = 9
	else:
		for e in str(_args.get("eras", "0,5,6,7,9")).split(",", false):
			for s in str(_args.get("shots", "street,wide,night,lineup")).split(",", false):
				if SHOTS.has(s):
					_queue.append([int(e), s])
	_valley = (load("res://src/view/valley.tscn") as PackedScene).instantiate() as Node3D
	_valley.set("force_demo", true)
	root.add_child(_valley)
	DirAccess.make_dir_recursive_absolute(_out)
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)


func _traffic() -> ValleyTraffic:
	return _valley.get("traffic") as ValleyTraffic


func _world() -> World:
	return _valley.get("world") as World


func _town() -> Town:
	var w := _world()
	return w.towns[World.sorted_ids(w.towns)[0]]


## Draws the town as `stage` and feeds the tracks an era of it would have.
func _set_stage(stage: int) -> void:
	_stage = stage
	var tr := _traffic()
	var town := _town()
	if _args.has("pop"):
		town.population = int(_args["pop"])
	elif stage >= 8:
		town.population = 900
	elif stage >= 5:
		town.population = 260
	else:
		town.population = 70
	tr.stage_override = stage
	var c := town.center
	var lines := {}
	if stage >= 6:
		var rail: Array = []
		for x in range(-34, 26):
			rail.append(c + Vector2i(x, 24))
		for y in range(25, 40):
			rail.append(c + Vector2i(25, y))
		lines["rail"] = [{"tiles": rail, "loop": false, "stops": [c + Vector2i(-4, 24)], "stage": stage}]
	if stage >= 7:
		var g := tr.sim.graph
		var path := g.path_between(c + Vector2i(-27, 0), c + Vector2i(9, -12), 1)
		if path.size() >= 4:
			lines["tram"] = [{"tiles": path, "loop": false, "stops": [path[path.size() / 2]], "stage": stage}]
	if stage >= 9:
		var ring: Array = []
		for x in range(-16, 17):
			ring.append(c + Vector2i(x, -17))
			ring.append(c + Vector2i(x, 17))
		for y in range(-16, 17):
			ring.append(c + Vector2i(-16, y))
			ring.append(c + Vector2i(16, y))
		lines["monorail"] = [{"tiles": TrackLine.chain(ring)[0]["tiles"], "loop": true, "stops": [], "stage": stage}]
	tr.clear_tracks()
	for mode in ["rail", "tram", "monorail"]:
		tr.set_track_lines(mode, lines.get(mode, []))
	tr.refresh(true)
	# Let the streets settle so vehicles are spread out and moving.
	for k in 30 * 40:
		tr.sim.step()


func _start(item: Array) -> void:
	if int(item[0]) != _stage or _frame < 0:
		_set_stage(int(item[0]))
	_shot = SHOTS[str(item[1])]
	_follow_id = -1
	_valley.set("time_override", float(_shot["hour"]))
	_valley.call("set_weather", "clear", 1.0, true)
	_valley.set("show_alerts", false)
	if _lineup != null:
		_lineup.queue_free()
		_lineup = null
	_traffic().visible = true
	if bool(_shot.get("lineup", false)):
		_build_lineup()
	_frame = 0


func _era() -> int:
	return VehicleEra.of_stage(_stage)


func _pick_follow() -> TrafficSim.Agent:
	var tr := _traffic()
	for k in FOLLOW[_era()]:
		for a in tr.sim.agents:
			if a.kind == k and a.state == TrafficSim.DRIVE:
				return a
	return tr.sim.agents[0] if not tr.sim.agents.is_empty() else null


## Every vehicle of the era in a row on the plaza (one MultiMesh instance each).
func _build_lineup() -> void:
	_lineup = Node3D.new()
	root.add_child(_lineup)
	var terrain: ValleyTerrain = _valley.get("terrain")
	var town := _town()
	var kinds: Array = VehicleKit.LINEUP[_era()]
	var total := 0.0
	for k in kinds:
		total += VehicleKit.length_of(str(k)) + 0.8
	var x := float(town.center.x) * 2.0 - total * 0.5
	var z := float(town.center.y) * 2.0 + 5.0
	for i in kinds.size():
		var kind: String = kinds[i]
		var ln := VehicleKit.length_of(kind)
		var px := x + ln * 0.5
		x += ln + 0.8
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.use_custom_data = true
		mm.mesh = VehicleKit.mesh(kind, 0, 0)
		mm.instance_count = 1
		# Side on, facing west (-X), so the row reads left to right.
		var xf := Transform3D(Basis(Vector3.UP, deg_to_rad(90.0)), Vector3(px, terrain.height_at(px, z), z))
		mm.set_instance_transform(0, xf)
		mm.set_instance_color(0, Color.WHITE)
		var pal := VehicleKit.palette(kind)
		var paint: Color = pal[i % pal.size()]
		mm.set_instance_custom_data(0, Color(paint.r, paint.g, paint.b, float(i * 3 % 16) * 8.0 + 2.0))
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		_lineup.add_child(mi)
	# Hide the street traffic around the showroom.
	_traffic().visible = false
	_traffic().enabled = false


func _place_camera() -> void:
	var rig: CameraRig = _valley.get("camera_rig")
	var terrain: ValleyTerrain = _valley.get("terrain")
	rig.input_enabled = false
	rig.min_distance = 2.0
	rig.dof_enabled = false
	var tr := _traffic()
	tr.enabled = not bool(_shot.get("lineup", false))
	if bool(_shot.get("follow", false)):
		var a: TrafficSim.Agent = null
		for x in tr.sim.agents:
			if x.id == _follow_id:
				a = x
		if a == null:
			a = _pick_follow()
			_follow_id = a.id if a != null else -1
		if a != null:
			var f := tr.sim.sample(a, 0.0)
			var r := tr.sim.sample(a, a.length)
			var m := (f + r) * 0.5
			var heading := atan2(f.x - r.x, f.y - r.y)
			rig.set_view(Vector3(m.x, terrain.height_at(m.x, m.y) + 0.8, m.y), heading + deg_to_rad(float(_shot["yaw"])), float(_shot["dist"]), deg_to_rad(float(_shot["tilt"])))
	elif bool(_shot.get("train", false)) and not tr.sim.trains.is_empty():
		var t: TrafficSim.Train = tr.sim.trains[0]
		var cd: Array = tr.sim.train_car(t, 0)
		var p: Vector2 = cd[0]
		var d: Vector2 = cd[1]
		rig.set_view(Vector3(p.x, terrain.height_at(p.x, p.y) + 1.0, p.y), atan2(d.x, d.y) + deg_to_rad(float(_shot["yaw"])), float(_shot["dist"]), deg_to_rad(float(_shot["tilt"])))
	elif bool(_shot.get("lineup", false)):
		var town := _town()
		var p := Vector3(float(town.center.x) * 2.0, 0, float(town.center.y) * 2.0 + 5.0)
		p.y = terrain.height_at(p.x, p.z) + 1.0
		rig.set_view(p, deg_to_rad(float(_shot["yaw"])), float(_shot["dist"]), deg_to_rad(float(_shot["tilt"])))
	else:
		var town2 := _town()
		var c := (Vector2(town2.center) + (_shot.get("off", Vector2.ZERO) as Vector2)) * World.TILE_SIZE + Vector2.ONE
		rig.set_view(Vector3(c.x, terrain.height_at(c.x, c.y), c.y), deg_to_rad(float(_shot["yaw"])), float(_shot["dist"]), deg_to_rad(float(_shot["tilt"])))
	rig.snap()


func _process(delta: float) -> bool:
	if _state == "bench":
		return _bench_frame(delta)
	if _frame < 0:
		if _queue.is_empty():
			return true
		_start(_queue[0])
		return false
	_frame += 1
	_place_camera()
	if _frame >= _wait:
		var item: Array = _queue.pop_front()
		var img := root.get_texture().get_image()
		var path := "%s/%s%s_%s.png" % [_out, _prefix, VehicleEra.name_of(_era()), str(item[1])]
		img.save_png(path)
		print("saved %s vehicles=%d drawn=%d draws=%d fps=%.0f" % [path, _traffic().sim.agents.size(), _traffic().drawn_count(), _traffic().draw_calls(), Engine.get_frames_per_second()])
		if _queue.is_empty():
			return true
		_start(_queue[0])
	return false


func _bench_frame(delta: float) -> bool:
	if _frame < 0:
		_set_stage(9)
		_shot = SHOTS["wide"]
		_valley.set("time_override", 15.0)
		_valley.call("set_weather", "clear", 1.0, true)
		_valley.set("show_alerts", false)
		_frame = 0
	_frame += 1
	_place_camera()
	if _frame < 60:
		return false
	_bench_t += delta
	var half := 0 if _bench_t < _bench else 1
	var tr := _traffic()
	tr.enabled = half == 0
	_gpu[half].append(RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid()))
	if half == 0:
		_cpu.append(float(tr.last_update_us) / 1000.0)
		_drawn.append(tr.drawn_count())
	if _bench_t >= _bench * 2.0:
		var dsum := 0
		for v in _drawn:
			dsum += v
		print("BENCH traffic: %d vehicles (%d trains), drawn avg %.0f, draw calls %d; CPU update avg %.3f ms max %.3f ms; GPU shown %.3f ms, hidden %.3f ms (%d frames)" % [
			tr.sim.agents.size(), tr.sim.trains.size(), float(dsum) / float(maxi(_drawn.size(), 1)), tr.draw_calls(),
			_avg(_cpu), _max(_cpu), _avg(_gpu[0]), _avg(_gpu[1]), _cpu.size()])
		return true
	return false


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
