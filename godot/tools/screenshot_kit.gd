extends SceneTree
## Building gallery for visual review of BuildingKit (graphics.md §7): a flat
## meadow with the given buildings in a row along a paved street (fronts face
## the street, +Z), rendered by the real valley (lighting, sky, shadows,
## night lights). Needs a GPU (run without --headless); take the GPU lock
## first (docs/specs/README.md §5).
##
##   godot --path godot -s res://tools/screenshot_kit.gd -- ids=cottage,house,... [stages=3|0,1,2,3]
##         [shots=day,night] [view=row|each] [out=<dir>] [prefix=] [size=1600x900]
##         [preset=high] [frames=90] [yaw=] [dist=] [tilt=] [hour=] [gap=1]
##         [seq=1] [seq_frames=24] [levels=] [focus=<index>]
##
## `stages=0,1,2,3` adds a row per construction stage (front row finished).
## `view=each` takes the shots per building, `row` frames the whole gallery.
## `seq=N` takes N shots per view, `seq_frames` apart (spinning parts).
## `levels=1,2,..` draws the first id at each home level (upgrade in place).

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
			entries.append([id, 0])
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
		targets.append(int(_args["focus"]))
	elif each:
		for i in _placed.size():
			targets.append(i)
	else:
		targets.append(-1)
	for t in targets:
		for s in shots:
			for k in seq:
				_jobs.append({"target": t, "shot": s, "k": k, "seq": seq})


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
		target.y = terrain.height_at(target.x, target.z) + minf(tall * 0.35, 30.0)
	else:
		var p: Dictionary = _placed[t]
		var tile: Vector2i = p["tile"]
		var sz: Vector2i = p["size"]
		var cxz := (Vector2(tile) + Vector2(sz) * 0.5) * World.TILE_SIZE
		var h := _height_of(t)
		target = Vector3(cxz.x, terrain.height_at(cxz.x, cxz.y) + h * 0.42, cxz.y)
		dist = maxf(maxf(float(sz.x), float(sz.y)) * World.TILE_SIZE * 1.9, h * 1.55) + 6.0
	dist = float(_args.get("dist", dist))
	rig.input_enabled = false
	rig.set_view(target, deg_to_rad(float(_args.get("yaw", s["yaw"]))), dist, deg_to_rad(float(_args.get("tilt", s["tilt"]))))
	rig.snap()
	_valley.set("time_override", float(_args.get("hour", s["hour"])))
	_valley.call("set_weather", "", 1.0, true)


func _process(_delta: float) -> bool:
	if _jobs.is_empty():
		return true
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
