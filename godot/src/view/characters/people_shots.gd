extends SceneTree
## Villager showcase and benchmark on the demo valley (needs a GPU: run
## without --headless and take the GPU lock, docs/specs/README.md §5).
##
##   godot --path godot -s res://src/view/characters/people_shots.gd -- [shots=lineup,market,farmers,family,wide]
##         [size=1920x1080] [preset=high] [frames=150] [out=res://docs/screenshots/view] [prefix=people_]
##         [bench=20 crowd=150 preset=medium size=2560x1440]
##         [era=medieval|early_modern|industrial|electric|modern] [hour=21.5] [lib=kit]
##
## Adds villagers to the demo valley for each scene: a lineup of every body
## variant and job, a market crowd, farmers at work, a family with a baby and
## a crowded village for the wide shot and the benchmark.

const SHOTS := {
	"lineup": {"off": Vector2(-2.9, 4.0), "yaw": 180.0, "dist": 9.5, "tilt": 8.0, "hour": 10.5},
	"market": {"off": Vector2(3.0, 2.5), "yaw": 200.0, "dist": 11.0, "tilt": 4.0, "hour": 11.0},
	"farmers": {"off": Vector2(0.0, 0.0), "yaw": 30.0, "dist": 13.0, "tilt": 2.0, "hour": 9.5, "at": "field"},
	"family": {"off": Vector2(-2.8, 2.9), "yaw": 180.0, "dist": 6.5, "tilt": 10.0, "hour": 16.5},
	"wide": {"off": Vector2(0.0, 0.0), "yaw": 25.0, "dist": 62.0, "tilt": -12.0, "hour": 15.0},
	"street": {"off": Vector2(1.0, 1.0), "yaw": 15.0, "dist": 26.0, "tilt": 3.0, "hour": 16.3},
}
const PROFS := ["farmer", "woodcutter", "builder", "miner", "craftsman", "merchant", "baker", "healer", "priest", "teacher", ""]

var _args := {}
var _valley: Node3D
var _world: World
var _queue: Array[String] = []
var _frame := -1
var _wait := 150
var _out := "res://docs/screenshots/view"
var _prefix := "people_"
var _bench := 0.0
var _bench_times := PackedFloat32Array()
var _bench_t := 0.0
var _last_us := 0
var _state := "warmup"
var _center := Vector2.ZERO
var _rng := RandomNumberGenerator.new()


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
	# Never render above 60 fps, also in tools and benchmarks (owner rule; the GPU
	# is shared with local AI and image generation). Benchmarks report <= 60.
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 60
	_wait = int(_args.get("frames", "150"))
	_out = _args.get("out", _out)
	_prefix = _args.get("prefix", _prefix)
	_bench = float(_args.get("bench", "0"))
	VillagerEra.force_era = str(_args.get("era", ""))
	if str(_args.get("lib", "")) == "kit":
		# The committed fallback bodies even when licensed ones are installed.
		CharacterLibrary.set_active(KitCharacterLibrary.new())
	_rng.seed = 4242
	var settings := root.get_node_or_null("Settings")
	if settings == null:
		settings = load("res://src/autoload/settings.gd").new()
		settings.name = "Settings"
		root.add_child(settings)
	settings.set("graphics_preset", str(_args.get("preset", "high")))
	settings.set("graphics_overrides", {})
	for s in str(_args.get("shots", "" if _bench > 0.0 else "lineup,market,farmers,family,wide")).split(",", false):
		if SHOTS.has(s):
			_queue.append(s)
	_valley = (load("res://src/view/valley.tscn") as PackedScene).instantiate() as Node3D
	_valley.set("force_demo", true)
	root.add_child(_valley)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_out))


func _setup() -> void:
	_world = _valley.get("world")
	# The added villagers have no homes: keep the homeless icons out of the pictures.
	_valley.set("show_alerts", false)
	var t: Town = _world.towns[_world.towns.keys()[0]]
	_center = Vector2(t.center)
	_add_lineup()
	_add_market()
	_add_family()
	_add_crowd(int(_args.get("crowd", "150")) if _bench > 0.0 or _queue.has("wide") else 0)


func _person(stage: int, sex: int, prof: String, pos: Vector2, anim: String, seed_value: int, facing := PI * 0.5) -> Person:
	var p := Person.new()
	p.id = _world.new_id()
	p.stage = stage
	p.sex = sex
	p.profession = prof
	p.appearance_seed = seed_value
	p.pos = pos
	p.prev_pos = pos
	p.facing = facing
	p.anim = anim
	p.first_name = "Show"
	_world.people[p.id] = p
	return p


func _walker(p: Person, to: Vector2, speed := 0.065, carry := "") -> void:
	p.carry_good = carry
	var demo: Variant = _valley.get("demo")
	if demo == null:
		return
	var routes: Dictionary = (demo as Object).get("_routes")
	routes[p.id] = {"route": PackedVector2Array([p.pos, to]), "seg": 0, "t": _rng.randf(), "speed": speed, "mode": "walk"}


## Every body variant and job, facing the camera (lineup shot).
func _add_lineup() -> void:
	var base := _center + Vector2(-5.5, 3.5)
	var rows := [
		[[3, 1, "farmer", "idle"], [3, 0, "baker", "idle"], [3, 1, "craftsman", "talk"], [3, 0, "", "idle"], [3, 1, "woodcutter", "idle"],
			[3, 0, "healer", "idle"], [3, 1, "priest", "idle"], [3, 0, "merchant", "talk"]],
		[[4, 0, "", "idle"], [4, 1, "", "idle"], [2, 0, "", "idle"], [2, 1, "", "idle"], [1, 0, "", "idle"], [1, 1, "", "play"],
			[0, 0, "", "idle"], [3, 1, "miner", "idle"]],
	]
	for r in rows.size():
		var row: Array = rows[r]
		for i in row.size():
			var e: Array = row[i]
			_person(e[0], e[1], e[2], base + Vector2(float(i) * 0.75, float(r) * 1.1), e[3], 31 + i * 7 + r * 101, -PI * 0.5)


func _add_market() -> void:
	var m := _center + Vector2(3.0, 2.0)
	var anims := ["talk", "idle", "talk", "eat", "idle", "talk"]
	for i in 9:
		var a := TAU * float(i) / 9.0
		var pos := m + Vector2(cos(a), sin(a)) * _rng.randf_range(1.2, 2.6)
		var p := _person(Person.Stage.ADULT if i % 4 != 3 else Person.Stage.ELDER, i % 2, PROFS[(i * 3) % PROFS.size()], pos,
			anims[i % anims.size()], 900 + i * 13, -a + PI * 0.5 + PI)
		p.facing = atan2(m.y - pos.y, m.x - pos.x)
	for i in 3:
		var w := _person(Person.Stage.ADULT, i % 2, "", m + Vector2(-3.0, -1.5 + i), "walk", 950 + i, 0.0)
		_walker(w, m + Vector2(3.5, -1.0 + i), 0.06, ["", "grain", "wood"][i])
	_person(Person.Stage.CHILD, 0, "", m + Vector2(0.5, -2.5), "play", 977)
	var kid := _person(Person.Stage.CHILD, 1, "", m + Vector2(-1.5, -3.0), "play", 978)
	_walker(kid, m + Vector2(2.0, -3.2), 0.09)


func _add_family() -> void:
	var f := _center + Vector2(-3.2, 1.9)
	var mum := _person(Person.Stage.ADULT, Person.Sex.FEMALE, "", f, "idle", 4001, -PI * 0.5)
	var dad := _person(Person.Stage.ADULT, Person.Sex.MALE, "farmer", f + Vector2(0.9, 0.1), "talk", 4002, -PI * 0.5 - 0.5)
	var baby := _person(Person.Stage.BABY, Person.Sex.MALE, "", f, "idle", 4003)
	baby.parent_ids = PackedInt32Array([mum.id, dad.id])
	var k1 := _person(Person.Stage.CHILD, Person.Sex.FEMALE, "", f + Vector2(-0.9, -0.5), "play", 4004, -PI * 0.5)
	k1.parent_ids = PackedInt32Array([mum.id, dad.id])
	_person(Person.Stage.ELDER, Person.Sex.FEMALE, "", f + Vector2(-1.7, 0.3), "idle", 4005, -PI * 0.3)
	var grandpa := _person(Person.Stage.ELDER, Person.Sex.MALE, "", f + Vector2(2.4, 1.1), "walk", 4006, PI)
	_walker(grandpa, f + Vector2(-2.6, 1.0), 0.025)
	_person(Person.Stage.TEEN, Person.Sex.MALE, "", f + Vector2(1.9, 0.4), "idle", 4007, -PI * 0.7)


## Extra villagers spread over the village (benchmark and wide shot).
func _add_crowd(n: int) -> void:
	var have := _world.people.size()
	var hints := ["walk", "walk", "walk", "idle", "talk", "work_hoe", "build", "sit", "eat", "walk"]
	for i in maxi(0, n - have):
		var pos := _center + Vector2(_rng.randf_range(-16, 16), _rng.randf_range(-16, 16))
		var stage: int = [Person.Stage.ADULT, Person.Stage.ADULT, Person.Stage.ADULT, Person.Stage.CHILD, Person.Stage.ELDER, Person.Stage.TEEN][i % 6]
		var hint: String = hints[i % hints.size()]
		if stage == Person.Stage.CHILD:
			hint = "play"
		var p := _person(stage, i % 2, PROFS[i % PROFS.size()], pos, hint, 7000 + i * 17, _rng.randf() * TAU)
		if hint == "walk" or hint == "play":
			_walker(p, pos + Vector2(_rng.randf_range(-8, 8), _rng.randf_range(-8, 8)), 0.06 if hint == "walk" else 0.08,
				["", "", "wood", "grain", "stone"][i % 5] if hint == "walk" else "")


func _shot(name: String) -> void:
	var s: Dictionary = SHOTS[name]
	var rig: CameraRig = _valley.get("camera_rig")
	var terrain: ValleyTerrain = _valley.get("terrain")
	var c := _center + Vector2(s["off"])
	if str(s.get("at", "")) == "field":
		for id in World.sorted_ids(_world.structures):
			var st: Structure = _world.structures[id]
			if st.type == "farm_field":
				c = Vector2(st.tile) + Vector2(st.footprint) * 0.5
				break
	var p := c * World.TILE_SIZE + Vector2.ONE
	rig.input_enabled = false
	rig.set_view(Vector3(p.x, terrain.height_at(p.x, p.y), p.y), deg_to_rad(float(s["yaw"])), float(s["dist"]), deg_to_rad(float(s["tilt"])))
	rig.snap()
	_valley.set("time_override", float(_args.get("hour", s["hour"])))
	_valley.call("set_weather", "", 1.0, true)
	_valley.set("hand_enabled", false)
	_frame = 0


func _process(delta: float) -> bool:
	if _frame < 0:
		_setup()
		if _queue.is_empty():
			_shot("wide" if _bench <= 0.0 else "street")
			var rig: CameraRig = _valley.get("camera_rig")
			rig.distance = float(_args.get("dist", "40"))
		else:
			_shot(_queue[0])
		return false
	_frame += 1
	if _state == "warmup":
		if _queue.is_empty():
			if _frame >= _wait:
				_state = "bench" if _bench > 0.0 else "done"
				_last_us = Time.get_ticks_usec()
			return _state == "done"
		if _frame >= _wait:
			var name: String = _queue.pop_front()
			var img := root.get_texture().get_image()
			var path := "%s/%s%s.jpg" % [_out, _prefix, name]
			img.save_jpg(ProjectSettings.globalize_path(path), 0.92)
			var pv: ValleyPeople = _valley.get("people")
			print("saved %s people=%d visible=%d lod=%s fps=%.0f" % [path, _world.people.size(), pv.stats["visible"], pv.stats["lod"], Engine.get_frames_per_second()])
			var lib: Variant = pv.library
			if lib is KitCharacterLibrary:
				print("era=%s library=%s make=%.1fms dress=%.1fms" % [VillagerEra.force_era, (lib as KitCharacterLibrary).id(),
					pv.make_usec / 1000.0, (lib as KitCharacterLibrary).dress_usec / 1000.0])
			if not _queue.is_empty():
				_shot(_queue[0])
			else:
				return true
		return false
	if _state == "bench":
		var now := Time.get_ticks_usec()
		_bench_times.append(float(now - _last_us) / 1000.0)
		_last_us = now
		_bench_t += delta
		var rig: CameraRig = _valley.get("camera_rig")
		rig.yaw += delta * 0.2
		if _bench_t >= _bench:
			_report()
			return true
	return false


func _report() -> void:
	var times := _bench_times.duplicate()
	times.sort()
	var total := 0.0
	for t in times:
		total += t
	var avg := total / float(maxi(times.size(), 1))
	var p99 := times[int(times.size() * 0.99)] if times.size() > 0 else 0.0
	var pv: ValleyPeople = _valley.get("people")
	print("BENCH people=%d visible=%d animated=%d lod=%s preset=%s size=%s frames=%d avg=%.2fms (%.1f fps) p99=%.2fms (1%%-low %.1f fps) vram=%.0fMB adapter=%s" % [
		_world.people.size(), pv.stats["visible"], pv.stats["animated"], pv.stats["lod"], _args.get("preset", "high"), _args.get("size", ""),
		times.size(), avg, 1000.0 / avg, p99, 1000.0 / maxf(p99, 0.001),
		Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, RenderingServer.get_video_adapter_name()])
