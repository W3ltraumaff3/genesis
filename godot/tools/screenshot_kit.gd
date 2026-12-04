extends SceneTree
## Building gallery for visual review of BuildingKit (graphics.md §8): a flat
## meadow with the given buildings in a row along a paved street (fronts face
## the street, +Z), rendered by the real valley (lighting, sky, shadows,
## night lights). Needs a GPU (run without --headless); take the GPU lock
## first (docs/specs/README.md §5).
##
##   godot --path godot -s res://tools/screenshot_kit.gd -- ids=cottage,house,... [stages=3|0,1,2,3]
##         [shots=day,night] [view=row|each] [out=<dir>] [prefix=] [size=1600x900]
##         [preset=high] [frames=90] [yaw=] [dist=] [tilt=] [hour=] [gap=1]
##         [seq=1] [seq_frames=24] [levels=] [focus=<index>,..] [joined=4x2,...] [lines=rail,...]
##         [district=N bench=SECS] [landmark_dir=<dir with <id>/<id>.glb>] [raw=1] [ground=<m>]
##
## `stages=0,1,2,3` adds a row per construction stage (front row finished).
## `view=each` takes the shots per building, `row` frames the whole gallery.
## `seq=N` takes N shots per view, `seq_frames` apart (spinning parts).
## `levels=1,2,..` draws the first id at each home level (upgrade in place).
## An id written `home@6` is drawn at level 6, `home@8:8x6` as a joined
## level-8 block of 8x6 tiles (mixed rows: a landmark beside its homes).
## `district=N` builds a dense modern district of N homes (levels 6-8, some
## joined blocks) on a street grid; with `bench=SECS` the camera orbits it and
## the frame time, GPU time and draw calls are printed (graphics.md §8).

const SHOTS := {
	"day": {"hour": 14.5, "yaw": 18.0, "tilt": -4.0},
	"morning": {"hour": 9.5, "yaw": -25.0, "tilt": -4.0},
	"golden": {"hour": 18.6, "yaw": 25.0, "tilt": -4.0},
	"night": {"hour": 22.6, "yaw": 18.0, "tilt": -4.0},
	"top": {"hour": 13.0, "yaw": 30.0, "tilt": 18.0},
	"back": {"hour": 14.5, "yaw": 200.0, "tilt": -4.0},
	"side": {"hour": 11.0, "yaw": 80.0, "tilt": -4.0},
}

var _args := {}
var _valley: Node3D
var _world: World
var _placed: Array[Dictionary] = []   ## {id, tile, size, height}
var _jobs: Array[Dictionary] = []
var _frame := -1
var _wait := 90
var _out := "res://docs/screenshots/eras"
var _prefix := ""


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
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 60
	_wait = int(_args.get("frames", "90"))
	_out = str(_args.get("out", _out))
	_prefix = str(_args.get("prefix", ""))
	var settings := root.get_node_or_null("Settings")
	if settings == null:
		settings = load("res://src/autoload/settings.gd").new()
		settings.name = "Settings"
		root.add_child(settings)
	settings.set("graphics_preset", str(_args.get("preset", "high")))
	settings.set("graphics_overrides", {})
	if _args.get("raw", "0") == "1":
		# Landmark models as fitted, without their target heights.
		LandmarkModels.use_heights = false
	if _args.has("landmark_dir"):
		# Review landmark GLBs before they are committed (<dir>/<id>/<id>.glb).
		LandmarkModels.root_dir = str(_args["landmark_dir"])
	_world = _gallery_world()
	var scene := load("res://src/view/valley.tscn") as PackedScene
	_valley = scene.instantiate() as Node3D
	_valley.set("force_demo", true)
	_valley.set("preset_world", _world)
	root.add_child(_valley)
	_valley.set("clock_running", false)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out))
	_plan_jobs()


func _ids() -> Array[String]:
	var out: Array[String] = []
	for s in str(_args.get("ids", "cottage,house,townhouse")).split(",", false):
		out.append(s.strip_edges())
	return out


## Flat meadow (192 tiles) with hills far out, a paved street along the
## gallery and a few trees behind it.
func _gallery_world() -> World:
	var w := World.new()
	w.seed = 3
	w.size = World.SIZE_VALLEY
	w.water_level = 0.0
	w.tick = 12 * World.TICKS_PER_HOUR
	var n := w.size * w.size
	w.height.resize(n)
	w.ground.resize(n)
	w.fertility.resize(n)
	var hills := FastNoiseLite.new()
	hills.seed = 9
	hills.frequency = 0.02
	hills.fractal_octaves = 3
	var c := Vector2(w.size * 0.5, w.size * 0.5)
	for y in w.size:
		for x in w.size:
			var p := Vector2(x, y)
			var d := maxf(absf(p.x - c.x) * 0.6, absf(p.y - c.y))
			var rise := smoothstep(34.0, 90.0, d)
			var i := w.index(x, y)
			w.height[i] = 12.0 + rise * (10.0 + (hills.get_noise_2d(x, y) * 0.5 + 0.5) * 30.0)
			w.ground[i] = World.Ground.GRASS if hills.get_noise_2d(x * 3.0, y * 3.0) < 0.25 else World.Ground.MEADOW
			w.fertility[i] = 160
	var stages: Array[int] = []
	for s in str(_args.get("stages", "3")).split(",", false):
		stages.append(clampi(int(s), 0, 3))
	stages.reverse()   # the finished row nearest to the camera
	var levels: Array[int] = []
	for s in str(_args.get("levels", "")).split(",", false):
		levels.append(int(s))
	var gap := int(_args.get("gap", "1"))
	var entries: Array = []
	var joined: Array[Vector2i] = []
	for s in str(_args.get("joined", "")).split(",", false):
		var wh := s.split("x")
		joined.append(Vector2i(int(wh[0]), int(wh[1])))
	if not joined.is_empty():
		# One joined home per size, at the level given by levels= (first) or 4.
		var lv := levels[0] if not levels.is_empty() else 4
		for j in joined:
			entries.append([_ids()[0], lv, j])
	elif levels.is_empty():
		for id in _ids():
			# "id@level" sets a home's level, "id@level:WxH" joins its lots.
			var parts := id.split("@")
			if parts.size() < 2:
				entries.append([id, 0])
				continue
			var lv_sz := parts[1].split(":")
			if lv_sz.size() > 1:
				var wh := lv_sz[1].split("x")
				entries.append([parts[0], int(lv_sz[0]), Vector2i(int(wh[0]), int(wh[1]))])
			else:
				entries.append([parts[0], int(lv_sz[0])])
	else:
		for lv in levels:
			entries.append([_ids()[0], lv])
	# Row width to centre the gallery.
	var row_w := 0
	for e in entries:
		row_w += _entry_size(e).x + gap
	var street_y := int(c.y) + 4
	var x0 := int(c.x) - row_w / 2
	var town := Town.new()
	town.id = w.new_id()
	town.name = "Gallery"
	town.center = Vector2i(int(c.x), street_y)
	w.towns[town.id] = town
	for r in stages.size():
		var stage := stages[r]
		var x := x0
		var row_depth := 0
		for e in entries:
			row_depth = maxi(row_depth, _entry_size(e).y)
		var front := street_y - r * (row_depth + 3)
		for k in entries.size():
			var id: String = entries[k][0]
			var sz := _entry_size(entries[k])
			var st := Structure.new()
			st.id = w.new_id()
			st.type = id
			st.town_id = town.id
			st.tile = Vector2i(x, front - sz.y)
			st.footprint = sz
			st.stage = stage
			st.state = Structure.State.DONE if stage >= 3 else Structure.State.BUILDING
			st.progress = float(stage) / 3.0
			st.variant_seed = int(_args.get("seed", "1000")) + k * 7919
			if int(entries[k][1]) > 0:
				st.level = int(entries[k][1])
			if (entries[k] as Array).size() > 2:
				# Joined lots: 2x2 lots (2x3 when the depth is 3 or 6 tiles).
				var ly := 3 if sz.y % 3 == 0 else 2
				var lots: Array = []
				for yy in range(0, sz.y, ly):
					for xx in range(0, sz.x, 2):
						lots.append(Rect2i(xx, yy, 2, ly))
				st.set_meta("lots", lots)
				_lots[st.id] = lots
			w.structures[st.id] = st
			if r == 0:
				_placed.append({"id": id, "tile": st.tile, "size": sz, "level": st.level, "seed": st.variant_seed})
			x += sz.x + gap
		# Street in front of the row.
		for xx in range(x0 - 2, x + 2):
			for yy in [front, front + 1]:
				w.ground[w.index(xx, yy)] = World.Ground.ROAD_PAVED
	# Network pieces (lines=rail,power_line,...): an L of tiles in front of
	# the street per id, so straights, a curve and ends show.
	var lk := 0
	for id in str(_args.get("lines", "")).split(",", false):
		var ox := x0 + lk * 9
		var tiles: Array[Vector2i] = []
		for i in 6:
			tiles.append(Vector2i(ox + i, street_y + 3))
		for i in range(1, 5):
			tiles.append(Vector2i(ox + 5, street_y + 3 + i))
		tiles.append(Vector2i(ox + 2, street_y + 4))
		for t in tiles:
			var st := Structure.new()
			st.id = w.new_id()
			st.type = id
			st.town_id = town.id
			st.tile = t
			st.footprint = Vector2i.ONE
			st.stage = 3
			st.state = Structure.State.DONE
			st.variant_seed = 77 + t.x * 31 + t.y
			w.structures[st.id] = st
		if lk == 0:
			_placed.append({"id": id, "tile": Vector2i(ox, street_y + 3), "size": Vector2i(6, 5), "level": 0, "seed": 1})
		lk += 1
	if int(_args.get("district", "0")) > 0:
		# Behind the gallery row when there is one.
		var top := street_y
		for st: Structure in w.structures.values():
			top = mini(top, st.tile.y)
		_district(w, town, int(_args["district"]), Vector2i(int(c.x), int(c.y)), top if not _placed.is_empty() else 1 << 20)
	# Trees behind the gallery and along the sides.
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var back := street_y - stages.size() * 12 - 10
	for i in 90:
		var tx := rng.randf_range(x0 - 20, x0 + row_w + 20)
		var ty := rng.randf_range(back - 30, back)
		w.tree_tiles.append(Vector2(tx, ty))
		w.tree_kinds.append(rng.randi_range(0, 2))
	w.terrain_revision += 1
	w.structures_revision += 1
	return w


var _lots: Dictionary = {}
var _bench_ms: PackedFloat32Array = PackedFloat32Array()
var _bench_gpu: PackedFloat32Array = PackedFloat32Array()
var _bench_draws: PackedFloat32Array = PackedFloat32Array()
var _bench_t := 0.0
var _bench_last := 0


## A dense district: blocks of 4x3 lots (2x3 tiles each) between 2-tile
## streets, levels 6-8, every fifth block joined into one tall building.
func _district(w: World, town: Town, n: int, center: Vector2i, behind := 1 << 20) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var per_block := 4
	var blocks := ceili(float(n) / float(per_block * 2))
	var side := ceili(sqrt(float(blocks)))
	var bw := per_block * 2 + 2
	var bd := 2 * 3 + 2
	var ox := center.x - side * bw / 2
	var oy := center.y - side * bd / 2 - 10
	if behind < (1 << 20):
		oy = behind - 4 - side * bd
	var placed := 0
	for by in side:
		for bx in side:
			if placed >= n:
				break
			var x0 := ox + bx * bw
			var y0 := oy + by * bd
			for xx in range(x0 - 2, x0 + bw - 2):
				for yy in range(y0 - 2, y0 + bd - 2):
					if xx >= x0 and xx < x0 + per_block * 2 and yy >= y0 and yy < y0 + 6:
						continue
					w.ground[w.index(xx, yy)] = World.Ground.ROAD_PAVED
			var joined := (bx + by * side) % 5 == 4
			for row in 2:
				var rot := 0 if row == 1 else 2
				if joined:
					var st := _home(w, town, Vector2i(x0, y0 + row * 3), Vector2i(per_block * 2, 3), rot, rng.randi_range(7, 8), rng)
					var lots: Array = []
					for k in per_block:
						lots.append(Rect2i(k * 2, 0, 2, 3))
					st.set_meta("lots", lots)
					placed += per_block
					continue
				for k in per_block:
					_home(w, town, Vector2i(x0 + k * 2, y0 + row * 3), Vector2i(2, 3), rot, rng.randi_range(6, 8), rng)
					placed += 1
	print("district: %d homes in %d blocks" % [placed, blocks])


func _home(w: World, town: Town, tile: Vector2i, size: Vector2i, rot: int, level: int, rng: RandomNumberGenerator) -> Structure:
	var st := Structure.new()
	st.id = w.new_id()
	st.type = ["apartment", "highrise", "skyscraper"][clampi(level - 6, 0, 2)]
	st.town_id = town.id
	st.tile = tile
	st.footprint = size
	st.rotation = rot
	st.level = level
	st.stage = 3
	st.state = Structure.State.DONE
	st.variant_seed = rng.randi()
	w.structures[st.id] = st
	return st


func _entry_size(e: Array) -> Vector2i:
	return e[2] if e.size() > 2 else ViewCatalog.size_of(str(e[0]))


func _plan_jobs() -> void:
	var shots: Array[String] = []
	for s in str(_args.get("shots", "day,night")).split(",", false):
		if SHOTS.has(s):
			shots.append(s)
	var seq := maxi(1, int(_args.get("seq", "1")))
	var each := str(_args.get("view", "row")) == "each"
	var targets: Array[int] = []
	if _args.has("focus"):
		for f in str(_args["focus"]).split(",", false):
			targets.append(int(f))
	elif each:
		for i in _placed.size():
			targets.append(i)
	else:
		targets.append(-1)
	for t in targets:
		for s in shots:
			for k in seq:
				_jobs.append({"target": t, "shot": s, "k": k, "seq": seq})


## Orbits the camera for `bench` seconds and prints frame and GPU times.
func _bench_step(delta: float) -> bool:
	var secs := float(_args.get("bench", "0"))
	if secs <= 0.0:
		return true
	var vp := root.get_viewport_rid()
	if _bench_last == 0:
		RenderingServer.viewport_set_measure_render_time(vp, true)
		var rig: CameraRig = _valley.get("camera_rig")
		var terrain: ValleyTerrain = _valley.get("terrain")
		var c := Vector3(float(_world.size), 0, float(_world.size) - 20.0)
		rig.set_view(Vector3(c.x, terrain.height_at(c.x, c.z) + 15.0, c.z), 0.3, float(_args.get("dist", "110")), deg_to_rad(float(_args.get("tilt", "0"))))
		rig.snap()
		_valley.set("time_override", float(_args.get("hour", "15")))
		_bench_last = Time.get_ticks_usec()
		return false
	var now := Time.get_ticks_usec()
	_bench_t += delta
	if _bench_t > 1.0:
		_bench_ms.append(float(now - _bench_last) / 1000.0)
		_bench_gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
		_bench_draws.append(float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)))
	_bench_last = now
	var rig2: CameraRig = _valley.get("camera_rig")
	rig2.yaw += delta * 0.2
	if _bench_t < secs + 1.0:
		return false
	var ms := _bench_ms.duplicate()
	ms.sort()
	var gpu := _bench_gpu.duplicate()
	gpu.sort()
	var avg := 0.0
	for v in ms:
		avg += v
	avg /= float(maxi(ms.size(), 1))
	var gavg := 0.0
	for v in gpu:
		gavg += v
	gavg /= float(maxi(gpu.size(), 1))
	var dr := 0.0
	for v in _bench_draws:
		dr += v
	dr /= float(maxi(_bench_draws.size(), 1))
	var b: ValleyBuildings = _valley.get("buildings")
	print("BENCH district=%s preset=%s size=%s structures=%d frames=%d frame_avg=%.2fms p50=%.2fms p99=%.2fms gpu_avg=%.2fms gpu_p99=%.2fms draws=%.0f instances=%d adapter=%s" % [
		_args.get("district", "0"), _args.get("preset", "high"), _args.get("size", "1600x900"), _world.structures.size(), ms.size(), avg,
		ms[ms.size() / 2], ms[int(ms.size() * 0.99)], gavg, gpu[int(gpu.size() * 0.99)], dr, b.instance_count(), RenderingServer.get_video_adapter_name()])
	return true


func _height_of(i: int) -> float:
	var p: Dictionary = _placed[i]
	var kit := BuildingKit.build(str(p["id"]), 3, int(p["seed"]), {"level": int(p["level"]), "size": p["size"]})
	return float(kit["height"])


func _setup(job: Dictionary) -> void:
	var s: Dictionary = SHOTS[job["shot"]]
	var rig: CameraRig = _valley.get("camera_rig")
	var terrain: ValleyTerrain = _valley.get("terrain")
	(_valley.get("buildings") as ValleyBuildings).force_lit = true
	var t: int = job["target"]
	var target: Vector3
	var dist: float
	if t < 0:
		var mn := Vector2(INF, INF)
		var mx := Vector2(-INF, -INF)
		var tall := 0.0
		for i in _placed.size():
			var p: Dictionary = _placed[i]
			var tile: Vector2i = p["tile"]
			var sz: Vector2i = p["size"]
			mn = mn.min(Vector2(tile) * World.TILE_SIZE)
			mx = mx.max(Vector2(tile + sz) * World.TILE_SIZE)
			tall = maxf(tall, _height_of(i))
		var mid := (mn + mx) * 0.5
		target = Vector3(mid.x, 0.0, mid.y)
		dist = maxf((mx.x - mn.x) * 0.95, tall * 1.6) + 10.0
		target.y = terrain.height_at(target.x, target.z) + minf(tall * 0.4, 80.0)
	else:
		var p: Dictionary = _placed[t]
		var tile: Vector2i = p["tile"]
		var sz: Vector2i = p["size"]
		var cxz := (Vector2(tile) + Vector2(sz) * 0.5) * World.TILE_SIZE
		var h := _height_of(t)
		target = Vector3(cxz.x, terrain.height_at(cxz.x, cxz.y) + h * 0.42, cxz.y)
		dist = maxf(maxf(float(sz.x), float(sz.y)) * World.TILE_SIZE * 1.9, h * 1.55) + 6.0
	dist = float(_args.get("dist", dist))
	if _args.has("ground"):
		# Aim like the game camera: at the ground (plus `ground` metres).
		target.y = terrain.height_at(target.x, target.z) + float(_args["ground"])
	rig.input_enabled = false
	rig.set_view(target, deg_to_rad(float(_args.get("yaw", s["yaw"]))), dist, deg_to_rad(float(_args.get("tilt", s["tilt"]))))
	rig.snap()
	_valley.set("time_override", float(_args.get("hour", s["hour"])))
	_valley.call("set_weather", "", 1.0, true)


func _process(delta: float) -> bool:
	if _jobs.is_empty():
		return _bench_step(delta)
	var job: Dictionary = _jobs[0]
	if _frame < 0:
		_setup(job)
		_frame = 0
		return false
	_frame += 1
	var need := _wait if int(job["k"]) == 0 else int(_args.get("seq_frames", "24"))
	if _frame < need:
		return false
	var t: int = job["target"]
	var name := str(job["shot"])
	if t >= 0:
		name = "%02d_%s_%s" % [t, str(_placed[t]["id"]) + ("_lv%d" % int(_placed[t]["level"]) if int(_placed[t]["level"]) > 1 else ""), name]
	if int(job["seq"]) > 1:
		name += "_%d" % int(job["k"])
	var path := "%s/%s%s.jpg" % [_out, _prefix, name]
	var img := root.get_texture().get_image()
	img.save_jpg(ProjectSettings.globalize_path(path) if path.begins_with("res://") else path, 0.9)
	print("saved ", path)
	_jobs.pop_front()
	if not _jobs.is_empty() and int(_jobs[0]["k"]) == 0:
		_frame = -1
	else:
		_frame = 0
	return false
