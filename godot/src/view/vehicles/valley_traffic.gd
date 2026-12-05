class_name ValleyTraffic
extends Node3D
## Vehicles in the valley (graphics.md §9): ambient street traffic per town and
## era (TrafficSim), caravans between towns drawn as the era's vehicle of their
## source town, and trains, trams and monorail cars on tracks. View only: it
## reads contract fields and never writes the world.
##
## Drawing: one MultiMesh per vehicle kind, variant and LOD (VehicleKit
## meshes), filled from a bulk buffer each frame; full detail with shadows
## near the camera, a simplified mesh further out, nothing beyond `far_m`.
## At night lamps glow (shader) and lit vehicles throw an additive light pool
## on the road ahead.
##
## Tracks: `set_track_tiles(mode, tiles, stop_tiles)` / `set_track_lines()`
## feed rail ("rail"), tram ("tram") and monorail ("monorail") lines; without
## a feed, every finished `rail_station` gets its station line (trains out
## of the tunnel mouth and back; station_line) and tram lines between
## `tram_stop`s are found in the world (`auto_tracks`).

signal sound_cue(name: String, pos: Vector3)

## Quality: vehicles per town (x) and the global cap by preset.
const QUALITY := {"low": [0.45, 60], "medium": [0.7, 110], "high": [1.0, 180], "ultra": [1.25, 260]}
const LOD_NEAR := 70.0
const POPULATE_EVERY := 2.0
const WALKERS_EVERY := 0.25
const GRAPH_EVERY := 1.0
const STRIDE := 20                       ## floats per instance: 12 transform + 4 colour + 4 custom
const TRACK_HEIGHT := {"rail": 0.15, "tram": 0.03, "monorail": 5.5}
## Track curves are smoothed over this many metres either side (long cars).
const SMOOTH := {"rail": 2.5, "tram": 1.0, "monorail": 3.0}

var world: World
var terrain: ValleyTerrain
var buildings: ValleyBuildings
var sim: TrafficSim
var quality_name := "high"
var far_m := 280.0
var shadows := true
## Screenshots and previews: draw every town as this stage (-1 = the town's own).
var stage_override := -1
## Look for tracks in the world's structures (off when a feed is set).
var auto_tracks := true
## Draw track (rails, sleepers, monorail beam) for fed lines. Default: only
## while BuildingKit has no builder for the track structure.
var draw_tracks := {}
var clock_scale := 1.0                   ## traffic time per real second (follows the game speed)
var enabled := true

var _pools: Dictionary = {}              ## "kind/variant/lod" -> Pool
var _glow: Pool
var _glow_n := 0
var _frustum: Array[Plane] = []


## One MultiMesh and its instance buffer (written in place each frame).
class Pool:
	var mmi: MultiMeshInstance3D
	var buf := PackedFloat32Array()
	var n := 0
	var cap := 0

	func put(xf: Transform3D, custom: Color) -> void:
		if n >= cap:
			cap = maxi(8, cap * 2)
			buf.resize(cap * STRIDE)
		var at := n * STRIDE
		var bs := xf.basis
		var o := xf.origin
		buf[at] = bs.x.x
		buf[at + 1] = bs.y.x
		buf[at + 2] = bs.z.x
		buf[at + 3] = o.x
		buf[at + 4] = bs.x.y
		buf[at + 5] = bs.y.y
		buf[at + 6] = bs.z.y
		buf[at + 7] = o.y
		buf[at + 8] = bs.x.z
		buf[at + 9] = bs.y.z
		buf[at + 10] = bs.z.z
		buf[at + 11] = o.z
		buf[at + 12] = 1.0
		buf[at + 13] = 1.0
		buf[at + 14] = 1.0
		buf[at + 15] = 1.0
		buf[at + 16] = custom.r
		buf[at + 17] = custom.g
		buf[at + 18] = custom.b
		buf[at + 19] = custom.a
		n += 1

	func flush() -> void:
		var mm := mmi.multimesh
		if n == 0:
			mmi.visible = false
			return
		mmi.visible = true
		if mm.instance_count != cap:
			mm.instance_count = cap
		mm.buffer = buf
		mm.visible_instance_count = n
var _graph_sig := -1
var _seen_rev := Vector2i(-1, -1)
var _graph_timer := 0.0
var _pop_timer := 0.0
var _walk_timer := 0.0
var _cue_timer := 3.0
var _caravan_lines: Dictionary = {}      ## "from-to-roadsig" -> TrackLine
var _track_feed: Dictionary = {}         ## mode -> [{tiles, loop, stops}]
var _track_sig := ""
var _track_nodes: Array[Node] = []
var _drawn := 0
var _cue_rng := RandomNumberGenerator.new()
var _night := 0.0
## CPU time of the last update() in microseconds (benchmarks).
var last_update_us := 0


func setup(w: World, t: ValleyTerrain, b: ValleyBuildings = null, quality: Dictionary = {}) -> void:
	world = w
	terrain = t
	buildings = b
	sim = TrafficSim.new(w.seed)
	_cue_rng.seed = w.seed ^ 0x7a11
	set_quality(quality)
	_glow = Pool.new()
	_glow.mmi = MultiMeshInstance3D.new()
	_glow.mmi.name = "HeadlightGlow"
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = VehicleKit.glow_mesh()
	_glow.mmi.multimesh = mm
	_glow.mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_glow.mmi)
	refresh(true)


func set_quality(q: Dictionary) -> void:
	quality_name = str(q.get("name", quality_name))
	shadows = quality_name != "low"
	far_m = 200.0 if quality_name == "low" else 280.0


func _quality() -> Array:
	return QUALITY.get(quality_name, QUALITY["high"])


## Rebuilds the road graph when roads changed and re-plans the vehicles.
func refresh(force := false) -> void:
	if world == null:
		return
	var rev := Vector2i(world.terrain_revision, world.structures_revision)
	if force or rev != _seen_rev:
		_seen_rev = rev
		var g := RoadGraph.from_world(world)
		if force or g.signature != _graph_sig:
			_graph_sig = g.signature
			sim.set_graph(g)
			_caravan_lines.clear()
			_populate()
		_sync_tracks()


func _town_population(tw: Town) -> int:
	if tw.population > 0:
		return tw.population
	var n := 0
	for id in world.people:
		var p: Person = world.people[id]
		if p.alive and p.town_id == tw.id:
			n += 1
	return n


func _stage_of(tw: Town) -> int:
	return stage_override if stage_override >= 0 else VehicleEra.town_stage(tw)


func _populate() -> void:
	if sim.graph == null:
		return
	var q := _quality()
	var wanted := {}
	var total := 0
	for id in World.sorted_ids(world.towns):
		var tw: Town = world.towns[id]
		var tiles: PackedInt32Array = sim.graph.town_tiles.get(int(id), PackedInt32Array())
		var stage := _stage_of(tw)
		var n := VehicleEra.target_count(stage, _town_population(tw), tiles.size(), float(q[0]))
		if n > 0:
			wanted[int(id)] = {"count": n, "stage": stage}
			total += n
	# The global cap scales every town down alike.
	var cap := int(q[1])
	if total > cap:
		for id in wanted:
			var spec: Dictionary = wanted[id]
			spec["count"] = int(floor(float(spec["count"]) * float(cap) / float(total)))
	sim.populate(wanted)


func _collect_walkers() -> void:
	var pts := PackedVector2Array()
	for id in world.people:
		var p: Person = world.people[id]
		if not p.alive or p.inside != 0:
			continue
		pts.append(p.pos)
	sim.set_walkers(pts)


# --- tracks ----------------------------------------------------------------------------------

## Feeds a track mode ("rail", "tram", "monorail") with an unordered set of
## tiles; it is split into lines at ends and junctions. `stops`: station tiles
## (trains halt with their head there). `stage`: era of the consists (-1 = of
## the nearest town). Replaces the automatic search for that mode.
func set_track_tiles(mode: String, tiles: Array, stops: Array = [], stage := -1) -> void:
	var lines: Array = []
	for ln: Dictionary in TrackLine.chain(tiles):
		if (ln["tiles"] as Array).size() >= 3:
			lines.append({"tiles": ln["tiles"], "loop": ln["loop"], "stops": stops, "stage": stage})
	set_track_lines(mode, lines)


## Feeds ordered lines: [{tiles: Array[Vector2i], loop: bool, stops: Array[Vector2i], stage: int}].
func set_track_lines(mode: String, lines: Array) -> void:
	_track_feed[mode] = lines
	auto_tracks = false
	_track_sig = ""
	_sync_tracks()


func clear_tracks() -> void:
	_track_feed.clear()
	_track_sig = ""
	_sync_tracks()


func _auto_lines() -> Dictionary:
	var out := {}
	var rail: Array = []
	var tram_stops: Dictionary = {}   # town -> Array[Vector2i]
	for id in World.sorted_ids(world.structures):
		var st: Structure = world.structures[id]
		if st.state != Structure.State.DONE and st.stage < 3:
			continue
		match st.type:
			"rail_station":
				if st.state == Structure.State.DONE:
					rail.append(station_line(st))
			"tram_stop":
				if not tram_stops.has(st.town_id):
					tram_stops[st.town_id] = []
				(tram_stops[st.town_id] as Array).append(st.tile)
	if not rail.is_empty():
		out["rail"] = rail
	# Trams: along the roads from stop to stop (in id order) within a town.
	var trams: Array = []
	for town_id in tram_stops:
		var stops2: Array = tram_stops[town_id]
		if stops2.size() < 2 or sim.graph == null:
			continue
		var path: Array[Vector2i] = []
		var stop_tiles: Array = []
		for k in range(stops2.size() - 1):
			var leg := sim.graph.path_between(stops2[k], stops2[k + 1], 1)
			if leg.is_empty():
				continue
			if not path.is_empty() and path[path.size() - 1] == leg[0]:
				leg.remove_at(0)
			path.append_array(leg)
		for s in stops2:
			var best := Vector2i(-1, -1)
			var bd := 9
			for t in path:
				var d: int = absi(t.x - s.x) + absi(t.y - s.y)
				if d < bd:
					bd = d
					best = t
			if bd <= 2:
				stop_tiles.append(best)
		if path.size() >= 4:
			trams.append({"tiles": path, "loop": false, "stops": stop_tiles, "stage": -1})
	if not trams.is_empty():
		out["tram"] = trams
	return out


## Tiles past the tunnel mouth (simulation.md §16e): long enough for a
## short consist to disappear completely.
const STATION_UNDERGROUND := 14


## The line of a rail station (graphics.md §9): the platform track along the
## footprint's back row (the side away from the door) towards the tunnel
## mouth at the model's local +X end, then STATION_UNDERGROUND tiles on
## underground. {tiles, loop: false, stops: [], stage: -1, dive_tile, max_cars: 3, no_track: true}.
static func station_line(st: Structure) -> Dictionary:
	var fronts := [Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1), Vector2i(1, 0)]
	var f: Vector2i = fronts[st.rotation % 4]
	var xa := Vector2i(f.y, -f.x)   # the model's local +X after the rotation
	var row: Array[Vector2i] = []
	var back := INF
	for dy in st.footprint.y:
		for dx in st.footprint.x:
			var t := st.tile + Vector2i(dx, dy)
			var dd := float(t.x * f.x + t.y * f.y)
			if dd < back - 0.5:
				back = dd
				row.clear()
			if absf(dd - back) < 0.5:
				row.append(t)
	row.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.x * xa.x + a.y * xa.y < b.x * xa.x + b.y * xa.y)
	var tiles: Array[Vector2i] = row.duplicate()
	var last: Vector2i = row[row.size() - 1]
	for i in STATION_UNDERGROUND:
		tiles.append(last + xa * (i + 1))
	return {"tiles": tiles, "loop": false, "stops": [], "stage": -1, "dive_tile": row.size() - 1, "max_cars": 3, "no_track": true}


func _lines_of(tiles: Array, stops: Array) -> Array:
	var lines: Array = []
	for ln: Dictionary in TrackLine.chain(tiles):
		if (ln["tiles"] as Array).size() >= 3:
			lines.append({"tiles": ln["tiles"], "loop": ln["loop"], "stops": stops, "stage": -1})
	return lines


func _sync_tracks() -> void:
	var feed: Dictionary = _track_feed if not auto_tracks else _auto_lines()
	var sig := str(feed.hash()) + "/" + str(stage_override)
	if sig == _track_sig:
		return
	_track_sig = sig
	sim.clear_trains()
	for n in _track_nodes:
		n.queue_free()
	_track_nodes.clear()
	var base := 1 << 24
	for mode in ["rail", "tram", "monorail"]:
		var lines: Array = feed.get(mode, [])
		for li in lines.size():
			var spec: Dictionary = lines[li]
			var tiles: Array = spec["tiles"]
			var line := TrackLine.new().build(tiles, 0.0, bool(spec.get("loop", false))).smooth(float(SMOOTH.get(mode, 1.0)))
			var stops := PackedFloat32Array()
			var stop_tiles: Array = spec.get("stops", [])
			for i in line.tiles.size():
				if stop_tiles.has(line.tiles[i]):
					stops.append(line.s_of_tile(i))
			var stage := int(spec.get("stage", -1))
			if stage < 0:
				stage = _stage_near(line.tiles[line.tiles.size() / 2])
			if mode == "tram":
				stage = maxi(stage, 7)
			elif mode == "rail":
				stage = maxi(stage, 6)
			else:
				stage = maxi(stage, 9)
			var count := 1 if not line.loop else clampi(int(line.length / 160.0), 1, 4)
			var dive := -1.0
			if spec.has("dive_tile"):
				dive = line.s_of_tile(int(spec["dive_tile"])) - World.TILE_SIZE * 0.5
			sim.add_trains(line, mode, stage, count, stops, base, int(spec.get("max_cars", 0)), dive)
			base += 16
			if _wants_track(mode) and not bool(spec.get("no_track", false)):
				_build_track_mesh(line, mode)


func _stage_near(t: Vector2i) -> int:
	var best := 0
	var bd := INF
	for id in World.sorted_ids(world.towns):
		var tw: Town = world.towns[id]
		var d := Vector2(t).distance_to(Vector2(tw.center))
		if d < bd:
			bd = d
			best = _stage_of(tw)
	return best


func _wants_track(mode: String) -> bool:
	if draw_tracks.has(mode):
		return bool(draw_tracks[mode])
	if mode == "tram":
		return true   # rails set into the street: nobody else draws them
	return not BuildingKit.BUILDERS.has(mode)


## Rails (and sleepers or a beam) along a line, as one mesh.
func _build_track_mesh(line: TrackLine, mode: String) -> void:
	var b := MeshBuilder.new()
	var step := 0.5
	var s := 0.0
	var gauge := 0.55
	var rail_col := Color(0.32, 0.31, 0.3) if mode != "tram" else Color(0.45, 0.44, 0.42)
	while s < line.length:
		var s2 := minf(s + step, line.length)
		var a := line.pos_at(s)
		var c := line.pos_at(s2)
		var da := line.dir_at(s)
		var dc := line.dir_at(s2)
		var ya := _ground(a.x, a.y)
		var yc := _ground(c.x, c.y)
		if mode == "monorail":
			var h := float(TRACK_HEIGHT["monorail"])
			var ra := TrackLine.right_of(da) * 0.4
			var rc := TrackLine.right_of(dc) * 0.4
			for side: float in [-1.0, 1.0]:
				b.quad_uv("stone", Vector3(a.x + ra.x * side, ya + h, a.y + ra.y * side), Vector3(c.x + rc.x * side, yc + h, c.y + rc.y * side),
						Vector3(c.x + rc.x * side, yc + h - 0.9, c.y + rc.y * side), Vector3(a.x + ra.x * side, ya + h - 0.9, a.y + ra.y * side),
						Vector2(s, 0), Vector2(s2, 0), Vector2(s2, 0.9), Vector2(s, 0.9), Color(0.72, 0.71, 0.68), Vector3(TrackLine.right_of(da).x * side, 0, TrackLine.right_of(da).y * side))
			b.quad_uv("stone", Vector3(a.x - ra.x, ya + h, a.y - ra.y), Vector3(c.x - rc.x, yc + h, c.y - rc.y), Vector3(c.x + rc.x, yc + h, c.y + rc.y), Vector3(a.x + ra.x, ya + h, a.y + ra.y),
					Vector2(s, 0), Vector2(s2, 0), Vector2(s2, 0.8), Vector2(s, 0.8), Color(0.75, 0.74, 0.7), Vector3.UP)
			if fmod(s, 12.0) < step * 0.5:
				b.box("stone", Vector3(a.x - 0.3, ya - 0.5, a.y - 0.3), Vector3(a.x + 0.3, ya + h - 0.85, a.y + 0.3), Color(0.7, 0.69, 0.66))
		else:
			var lift := 0.03 if mode == "tram" else 0.16
			if mode == "rail" and fmod(s, 0.6) < step * 0.99:
				var r := TrackLine.right_of(da) * 0.75
				b.quad_uv("planks", Vector3(a.x - r.x, ya + lift - 0.04, a.y - r.y), Vector3(a.x + r.x, ya + lift - 0.04, a.y + r.y),
						Vector3(a.x + r.x + da.x * 0.22, ya + lift - 0.04, a.y + r.y + da.y * 0.22), Vector3(a.x - r.x + da.x * 0.22, ya + lift - 0.04, a.y - r.y + da.y * 0.22),
						Vector2.ZERO, Vector2(1.5, 0), Vector2(1.5, 0.22), Vector2(0, 0.22), Color(0.36, 0.27, 0.2), Vector3.UP)
			for side: float in [-1.0, 1.0]:
				var ra2 := TrackLine.right_of(da) * gauge * side
				var rc2 := TrackLine.right_of(dc) * gauge * side
				var wa := TrackLine.right_of(da) * 0.04
				var wc := TrackLine.right_of(dc) * 0.04
				b.quad_uv("metal", Vector3(a.x + ra2.x - wa.x, ya + lift, a.y + ra2.y - wa.y), Vector3(c.x + rc2.x - wc.x, yc + lift, c.y + rc2.y - wc.y),
						Vector3(c.x + rc2.x + wc.x, yc + lift, c.y + rc2.y + wc.y), Vector3(a.x + ra2.x + wa.x, ya + lift, a.y + ra2.y + wa.y),
						Vector2(s, 0), Vector2(s2, 0), Vector2(s2, 0.08), Vector2(s, 0.08), rail_col, Vector3.UP)
		s = s2
	var mi := MeshInstance3D.new()
	mi.name = "Track_%s" % mode
	mi.mesh = b.commit(ViewMaterials.building_materials())
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if mode == "monorail" else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	_track_nodes.append(mi)


# --- per frame ---------------------------------------------------------------------------

func _ground(x: float, z: float) -> float:
	var h := terrain.height_at(x, z) if terrain != null else 0.0
	return buildings.walk_height(x, z, h) if buildings != null else h


## Advances and draws. `game_speed`: 0 paused, else the game's speed setting.
func update(delta: float, cam: Vector3, night: float, game_speed := 1) -> void:
	if world == null or sim == null:
		return
	var t0 := Time.get_ticks_usec()
	_night = night
	_graph_timer -= delta
	if _graph_timer <= 0.0:
		_graph_timer = GRAPH_EVERY
		refresh()
	_pop_timer -= delta
	if _pop_timer <= 0.0:
		_pop_timer = POPULATE_EVERY
		_populate()
	_walk_timer -= delta
	if _walk_timer <= 0.0:
		_walk_timer = WALKERS_EVERY
		_collect_walkers()
	clock_scale = 0.0 if game_speed <= 0 else 1.0 + log(float(game_speed)) / log(2.0) * 0.35
	sim.update(delta * clock_scale)
	for cue in sim.cues:
		var p: Vector2 = cue["pos"]
		sound_cue.emit(str(cue["name"]), Vector3(p.x, _ground(p.x, p.y), p.y))
	if not enabled:
		visible = false
		return
	visible = true
	_draw(cam)
	_ambient_cues(delta, cam)
	last_update_us = Time.get_ticks_usec() - t0


func _begin() -> void:
	for k in _pools:
		(_pools[k] as Pool).n = 0
	_glow.n = 0
	_drawn = 0
	_frustum.clear()
	var cam3d := get_viewport().get_camera_3d() if is_inside_tree() and get_viewport() != null else null
	if cam3d != null:
		_frustum.assign(cam3d.get_frustum())


func _pool(kind: String, variant: int, lod: int, key0 := "") -> Pool:
	var key := ("%s/%d" % [kind, variant] if key0 == "" else key0) + ("/0" if lod == 0 else "/1")
	var found: Variant = _pools.get(key)
	if found != null:
		return found
	var mmi := MultiMeshInstance3D.new()
	mmi.name = key.replace("/", "_")
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = VehicleKit.mesh(kind, variant, lod)
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if lod == 0 and shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
	var p := Pool.new()
	p.mmi = mmi
	_pools[key] = p
	return p


## Outside the camera's view (a sphere of `r` metres around p)?
func _culled(p: Vector3, r: float) -> bool:
	for pl in _frustum:
		if pl.distance_to(p) > r:
			return true
	return false


## `rear_lift` (NAN = `lift`) lets a car run down a ramp; `pitch` caps its tilt.
func _add(kind: String, variant: int, front: Vector2, rear: Vector2, lift: float, cam: Vector3, custom: Color, glow := 0.0, key := "",
		rear_lift := NAN, pitch := 0.35) -> void:
	var mid := (front + rear) * 0.5
	var dx := mid.x - cam.x
	var dz := mid.y - cam.z
	if dx * dx + dz * dz > far_m * far_m:
		return
	var yf := _ground(front.x, front.y) + lift
	var yr := _ground(rear.x, rear.y) + (lift if is_nan(rear_lift) else rear_lift)
	var pos := Vector3(mid.x, (yf + yr) * 0.5, mid.y)
	var d2 := front - rear
	var flat := d2.length()
	if not _frustum.is_empty() and _culled(pos, flat + 4.0 + glow * 8.0):
		return
	var dist := pos.distance_to(cam)
	if dist > far_m:
		return
	var lod := 0 if dist < LOD_NEAR else 1
	if flat < 1e-4:
		d2 = Vector2(0, -1)
		flat = 1.0
	var fwd := Vector3(d2.x, clampf(yf - yr, -flat * pitch, flat * pitch), d2.y).normalized()
	var z := -fwd
	var x := Vector3.UP.cross(z).normalized()
	var y := z.cross(x)
	_pool(kind, variant, lod, key).put(Transform3D(Basis(x, y, z), pos), custom)
	_drawn += 1
	if glow > 0.0 and _night > 0.12 and dist < 160.0:
		var length_m := 7.0 * glow + 1.5
		var width_m := 3.0 * glow + 0.8
		var gxf := Transform3D(Basis(x * width_m, y, z * length_m), Vector3(front.x, yf + 0.06, front.y))
		_glow.put(gxf, Color(glow, 1.0, 0.93, 0.78))


func _custom(paint: Color, tint: int, bits: int, phase: float) -> Color:
	return Color(paint.r, paint.g, paint.b, float(tint) * 8.0 + float(bits) * 2.0 + clampf(fposmod(phase, 1.0), 0.0, 0.999))


func _draw(cam: Vector3) -> void:
	_begin()
	var lead := sim.lead() * clock_scale
	for a in sim.agents:
		var extra := a.v * sim.lead_of(a) * clock_scale if a.state == TrafficSim.DRIVE else 0.0
		a.u += extra
		var front := sim.sample(a, a.length * 0.12)
		var rear := sim.sample(a, a.length * 0.88)
		a.u -= extra
		var phase := (a.odo + extra) / a.stride if a.stride > 0.0 else 0.0
		_add(a.kind, a.variant, front, rear, 0.0, cam, _custom(a.paint, a.tint, sim.light_bits(a), phase), a.glow, a.key)
	for tr in sim.trains:
		var lift := float(TRACK_HEIGHT.get(tr.mode, 0.0))
		var lead_s := tr.v * lead * tr.dir
		tr.s += lead_s
		for k in tr.kinds.size():
			var cd: Array = sim.train_car(tr, k)
			var c: Vector2 = cd[0]
			var d: Vector2 = cd[1]
			var half := tr.lengths[k] * 0.38
			# Station lines: cars sink into the tunnel and vanish once below ground.
			var df := sim.depth_at(tr, float(cd[2]))
			var dr := sim.depth_at(tr, float(cd[3]))
			if minf(df, dr) >= 4.5:
				continue
			# Windows lit at night on every car; the leading car's lamps throw light ahead.
			var last := tr.kinds.size() - 1
			var leads := (k == 0 and not tr.reversed) or (k == last and tr.reversed)
			var glow := 1.2 if leads and VehicleKit.lights(tr.kinds[k]) != "" and df <= 0.0 else 0.0
			_add(tr.kinds[k], 0, c + d * half, c - d * half, lift - df, cam, _custom(tr.paint, 0, 1, 0.0), glow, "",
				lift - dr, 1.5 if tr.dive_s >= 0.0 else 0.35)
		tr.s -= lead_s
	_draw_caravans(cam)
	_flush()


func _flush() -> void:
	for k in _pools:
		(_pools[k] as Pool).flush()
	_glow.flush()
	_glow_n = _glow.n


# --- caravans ------------------------------------------------------------------------------

## The road line a caravan follows from town a to town b (cached per network).
func caravan_line(a: Town, b: Town) -> TrackLine:
	var key := "%d-%d" % [a.id, b.id]
	if _caravan_lines.has(key):
		return _caravan_lines[key]
	var line: TrackLine = null
	if sim.graph != null:
		var path := sim.graph.path_between(a.center, b.center, SimTrade.NEAR)
		if path.size() >= 2:
			line = TrackLine.new().build(path, 0.4)
	_caravan_lines[key] = line
	return line


## Where a caravan is now: [front, rear, kind, odo] or [] when unknown.
func caravan_pose(c: Dictionary, frac := 0.0) -> Array:
	var a: Town = world.towns.get(int(c.get("from", 0)))
	var b: Town = world.towns.get(int(c.get("to", 0)))
	if a == null or b == null:
		return []
	var kind := VehicleEra.caravan_kind(_stage_of(a))
	var ln := VehicleKit.length_of(kind)
	var t := clampf((float(world.tick) + frac - float(c.get("depart", 0))) / float(maxi(1, int(c.get("arrive", 1)) - int(c.get("depart", 0)))), 0.0, 1.0)
	var line := caravan_line(a, b)
	if line == null or line.length < ln:
		var p := SimTrade.caravan_pos(world, c)
		var q := Vector2(b.center) - Vector2(a.center)
		var d := q.normalized() if q.length_squared() > 0.0 else Vector2(0, -1)
		var m := Vector2(p) * World.TILE_SIZE + Vector2.ONE * World.TILE_SIZE * 0.5
		return [m + d * ln * 0.38, m - d * ln * 0.38, kind, t * 100.0]
	var s := lerpf(ln, line.length, t)
	return [line.pos_at(s - ln * 0.12), line.pos_at(s - ln * 0.88), kind, s]


func _draw_caravans(cam: Vector3) -> void:
	if world.caravans.is_empty():
		return
	var frac := 0.0
	var game := get_node_or_null("/root/Game") if is_inside_tree() else null
	if game != null and game.has_method("tick_fraction"):
		frac = float(game.call("tick_fraction"))
	for c in world.caravans:
		var pose := caravan_pose(c, frac)
		if pose.is_empty():
			continue
		var kind: String = pose[2]
		var rng := RandomNumberGenerator.new()
		rng.seed = TrafficSim.hash3(world.seed, int(c.get("id", 0)), 11)
		var pal := VehicleKit.palette(kind)
		var paint: Color = pal[rng.randi_range(0, pal.size() - 1)]
		var stride := VehicleKit.stride(kind)
		var phase: float = float(pose[3]) / stride if stride > 0.0 else 0.0
		var bits := 1 if VehicleKit.lights(kind) != "" else 0
		_add(kind, rng.randi_range(0, VehicleKit.variants(kind) - 1), pose[0], pose[1], 0.0, cam,
				_custom(paint, rng.randi_range(0, 15), bits, phase), 1.0 if VehicleKit.lights(kind) == "lamps" else 0.0)


# --- sound hooks ---------------------------------------------------------------------------

const AMBIENT_CUES := {"hand_cart": "cart_rumble", "ox_cart": "cart_rumble", "horse_cart": "hooves", "covered_wagon": "hooves",
	"carriage": "hooves", "coach": "hooves", "dray": "hooves", "bicycle": "bicycle_bell", "early_car": "engine_old",
	"early_lorry": "engine_old", "car": "engine", "van": "engine", "bus": "engine_bus", "lorry": "engine_bus"}


## Every few seconds a vehicle near the camera raises a cue (a hook: the
## valley plays it only when Audio has a sound of that name).
func _ambient_cues(delta: float, cam: Vector3) -> void:
	_cue_timer -= delta * clock_scale
	if _cue_timer > 0.0 or sim.agents.is_empty():
		return
	_cue_timer = _cue_rng.randf_range(3.0, 7.0)
	var best: TrafficSim.Agent = null
	var bd := 45.0
	for a in sim.agents:
		if a.state != TrafficSim.DRIVE or a.v < 0.3:
			continue
		var p := sim.sample(a, a.length * 0.5)
		var d := Vector3(p.x, cam.y, p.y).distance_to(cam)
		if d < bd:
			bd = d
			best = a
	if best != null and AMBIENT_CUES.has(best.kind):
		var p2 := sim.sample(best, best.length * 0.5)
		sound_cue.emit(str(AMBIENT_CUES[best.kind]), Vector3(p2.x, _ground(p2.x, p2.y), p2.y))


# --- inspection -------------------------------------------------------------------------------

## Vehicles drawn in the last frame.
func drawn_count() -> int:
	return _drawn


func draw_calls() -> int:
	var n := 0
	for k in _pools:
		if (_pools[k] as Pool).mmi.visible:
			n += 1
	return n + (1 if _glow != null and _glow.mmi.visible else 0)
