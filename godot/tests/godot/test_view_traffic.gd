extends TestCase
## Street traffic (graphics.md §7): the era helper, the vehicle kit, road
## following, determinism, caps, tracks fed by a later rail sim (tested with
## a synthetic track) and caravans.

const AREAS := ["view"]

static var _demo: DemoWorld


func _world() -> World:
	if _demo == null:
		_demo = DemoWorld.create(5)
	return _demo.world


func _town(w: World) -> Town:
	return w.towns[World.sorted_ids(w.towns)[0]]


## A flat world with two towns joined by a winding road, and a street grid
## (every `grid` tiles) around the first town.
static func flat_world(size := 96, grid := 0, pop := 40, tier := 2) -> World:
	var w := World.new()
	w.seed = 77
	w.size = size
	w.water_level = 2.0
	var n := size * size
	w.height.resize(n)
	w.height.fill(10.0)
	w.ground.resize(n)
	w.ground.fill(World.Ground.GRASS)
	w.fertility.resize(n)
	w.fertility.fill(120)
	var road := func(a: Vector2i, b: Vector2i) -> void:
		var t := a
		while true:
			w.ground[w.index(t.x, t.y)] = World.Ground.ROAD_PAVED
			if t == b:
				break
			if t.x != b.x:
				t.x += signi(b.x - t.x)
			else:
				t.y += signi(b.y - t.y)
	road.call(Vector2i(16, 16), Vector2i(40, 16))
	road.call(Vector2i(40, 16), Vector2i(40, 60))
	road.call(Vector2i(40, 60), Vector2i(76, 60))
	if grid > 0:
		for k in range(4, size - 4, grid):
			road.call(Vector2i(k, 4), Vector2i(k, size - 5))
			road.call(Vector2i(4, k), Vector2i(size - 5, k))
	for id in [1, 2]:
		var t := Town.new()
		t.id = id
		t.name = "T%d" % id
		t.center = Vector2i(16, 16) if id == 1 else Vector2i(76, 60)
		t.radius = 40 if grid > 0 else 14
		t.tier = tier
		t.population = pop
		w.towns[id] = t
	w.terrain_revision += 1
	return w


## A sim on the demo valley with `n` vehicles of a stage.
func _sim(seed_v: int, stage: int, n: int) -> TrafficSim:
	var w := _world()
	var s := TrafficSim.new(seed_v)
	s.set_graph(RoadGraph.from_world(w))
	s.populate({_town(w).id: {"count": n, "stage": stage}})
	return s


## Within a road tile, or at most `slack` metres outside one (lane, kerb).
static func _on_road(g: RoadGraph, p: Vector2, slack: float) -> bool:
	var t := Vector2i(floori(p.x / World.TILE_SIZE), floori(p.y / World.TILE_SIZE))
	if g.is_road(t):
		return true
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var n := t + Vector2i(dx, dy)
			if not g.is_road(n):
				continue
			var r := Rect2(Vector2(n) * World.TILE_SIZE, Vector2.ONE * World.TILE_SIZE)
			var q := Vector2(clampf(p.x, r.position.x, r.end.x), clampf(p.y, r.position.y, r.end.y))
			if q.distance_to(p) <= slack:
				return true
	return false


# --- era ----------------------------------------------------------------------------

func test_stage_to_era() -> void:
	var want := [0, 0, 0, 0, 0, 1, 2, 3, 4, 4]
	for s in want.size():
		assert_eq(VehicleEra.of_stage(s), want[s], "stage %d" % s)
	var t := Town.new()
	t.tier = Town.Tier.VILLAGE
	assert_eq(VehicleEra.town_stage(t), 2, "reads tier until stages land")
	assert_eq(VehicleEra.of_town(t), VehicleEra.MEDIEVAL)
	t.tier = 8
	assert_eq(VehicleEra.of_town(t), VehicleEra.MODERN, "a stage index in tier works too")
	assert_eq(VehicleEra.caravan_kind(0), "ox_cart")
	assert_eq(VehicleEra.caravan_kind(4), "covered_wagon")
	assert_eq(VehicleEra.caravan_kind(6), "dray")
	assert_eq(VehicleEra.caravan_kind(7), "early_lorry")
	assert_eq(VehicleEra.caravan_kind(9), "lorry")
	assert_false(VehicleEra.road_mix(0).has("covered_wagon"), "no covered wagons in a camp")
	for era_stage in [0, 5, 6, 7, 8]:
		for k in VehicleEra.road_mix(era_stage):
			assert_true(VehicleKit.SPEC.has(k), "kind %s has a mesh" % k)


func test_target_counts_scale_with_population_and_era() -> void:
	assert_eq(VehicleEra.target_count(0, 6, 40, 1.0), 0, "a camp has no traffic")
	var medieval := VehicleEra.target_count(3, 60, 200, 1.0)
	var modern := VehicleEra.target_count(9, 60, 200, 1.0)
	assert_true(medieval >= 2 and medieval < modern, "more traffic in later eras (%d < %d)" % [medieval, modern])
	assert_eq(VehicleEra.target_count(9, 5000, 5000, 1.0), VehicleEra.TOWN_CAP[4], "capped per town")
	assert_true(VehicleEra.target_count(9, 5000, 20, 1.0) <= 6, "few roads, few vehicles")
	assert_true(VehicleEra.target_count(9, 1200, 2000, 0.45) < VehicleEra.target_count(9, 1200, 2000, 1.0), "Low draws fewer")


# --- kit ------------------------------------------------------------------------------

func test_every_kind_builds_one_surface_meshes() -> void:
	for kind in VehicleKit.kinds():
		for v in VehicleKit.variants(kind):
			for lod in VehicleKit.LODS:
				var m := VehicleKit.mesh(kind, v, lod)
				assert_eq(m.get_surface_count(), 1, "%s/%d/%d one surface (one draw per pool)" % [kind, v, lod])
				var arr := m.surface_get_arrays(0)
				var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
				assert_true(verts.size() > 24, "%s/%d/%d has geometry" % [kind, v, lod])
				var uv2: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV2]
				for u in uv2:
					if u.x < 0.0 or u.x > 17.0:
						fail("%s: surface kind %f out of range" % [kind, u.x])
						break
		var info := VehicleKit.info(kind)
		assert_true(float(info["length"]) > 1.0 and float(info["length"]) < 10.5, "%s length %.1f" % [kind, info["length"]])
		assert_true(float(info["width"]) < 2.3, "%s width %.2f fits a street" % [kind, info["width"]])
		var far := VehicleKit.mesh(kind, 0, 1).surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array
		var near := VehicleKit.mesh(kind, 0, 0).surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array
		assert_true(far.size() <= near.size(), "%s LOD1 not heavier than LOD0" % kind)
	assert_eq(VehicleKit.TINTS.size(), 16, "the shader's tint table has 16 entries")


func test_meshes_are_centred_and_face_forward() -> void:
	for kind in ["car", "horse_cart", "bus", "tram"]:
		var bb := VehicleKit.mesh(kind).get_aabb()
		assert_near(bb.get_center().x, 0.0, 0.01, kind)
		assert_near(bb.get_center().z, 0.0, 0.01, kind)
		assert_true(bb.size.z > bb.size.x, "%s is longer than wide (forward is -Z)" % kind)


# --- road graph and lines ------------------------------------------------------------------

func test_road_graph_links_are_symmetric() -> void:
	var g := RoadGraph.from_world(_world())
	assert_true(g.tiles.size() > 50, "the demo valley has roads (%d)" % g.tiles.size())
	for i in g.tiles:
		var t := g.tile(i)
		for n in g.neighbours(t):
			assert_true(g.neighbours(n).has(t), "link %s-%s both ways" % [t, n])
	var parking := 0
	for i in g.tiles:
		parking += g.parking[i]
	assert_true(parking > 0, "kerbs next to buildings")
	assert_true(g.town_tiles.has(_town(_world()).id), "roads belong to the town")


func test_track_line_joins_tiles_smoothly() -> void:
	var tiles: Array[Vector2i] = []
	for x in 6:
		tiles.append(Vector2i(10 + x, 10))
	for y in range(1, 6):
		tiles.append(Vector2i(15, 10 + y))
	var line := TrackLine.new().build(tiles, 0.4)
	for i in range(1, tiles.size()):
		assert_true(line.p2[i - 1].distance_to(line.p0[i]) < 0.001, "tile %d joins the next" % i)
	assert_true(line.length > 18.0 and line.length < 22.0, "about 2 m per tile (%.1f)" % line.length)
	# Lane: east-bound on the right is south (+Z).
	var p := line.pos_at(3.0)
	assert_near(p.y, 21.4, 0.01, "lane offset to the right")
	var last := line.pos_at(0.0)
	var s := 0.25
	while s <= line.length:
		var q := line.pos_at(s)
		assert_true(q.distance_to(last) < 0.6, "no jumps along the line")
		last = q
		s += 0.25


func test_chain_splits_tracks_at_junctions_and_finds_loops() -> void:
	var t: Array = []
	for x in 9:
		t.append(Vector2i(x, 5))
	for y in range(6, 10):
		t.append(Vector2i(4, y))
	var lines := TrackLine.chain(t)
	assert_eq(lines.size(), 3, "a T is three lines")
	var ring: Array = []
	for x in 5:
		ring.append(Vector2i(20 + x, 20))
		ring.append(Vector2i(20 + x, 24))
	for y in range(21, 24):
		ring.append(Vector2i(20, y))
		ring.append(Vector2i(24, y))
	var lr := TrackLine.chain(ring)
	assert_eq(lr.size(), 1, "a ring is one line")
	assert_true(bool(lr[0]["loop"]), "and a loop")
	assert_eq((lr[0]["tiles"] as Array).size(), ring.size(), "through every tile")


# --- ambient traffic ------------------------------------------------------------------------

func test_traffic_is_deterministic() -> void:
	var a := _sim(42, 8, 14)
	var b := _sim(42, 8, 14)
	assert_eq(a.snapshot(), b.snapshot(), "same seed, same start")
	# Different frame times, same total time.
	for i in 600:
		a.update(1.0 / 60.0)
	for i in 300:
		b.update(1.0 / 30.0)
	assert_eq(a.steps, b.steps, "same number of fixed steps")
	assert_eq(a.snapshot(), b.snapshot(), "same streets after 10 s at 60 and 30 fps")
	var c := _sim(43, 8, 14)
	for i in 300:
		c.update(1.0 / 30.0)
	assert_true(c.snapshot() != a.snapshot(), "another world seed, other traffic")


func test_vehicles_stay_on_the_road() -> void:
	for stage in [3, 5, 8]:
		var s := _sim(7, stage, 16)
		assert_true(s.agents.size() >= 10, "stage %d spawned (%d)" % [stage, s.agents.size()])
		var bad := 0
		var checks := 0
		for i in 1800:   # 60 s
			s.step()
			if i % 30 != 0:
				continue
			for a in s.agents:
				if a.kerb > 0.0:
					# Parked on the verge beside the street, by design.
					if not s.graph.verge_right(a.prev(), a.cur()):
						bad += 1
					continue
				for back in [0.0, a.length * 0.5, a.length]:
					checks += 1
					if not _on_road(s.graph, s.sample(a, back), 0.75):
						bad += 1
		assert_eq(bad, 0, "stage %d: %d of %d samples off the road" % [stage, bad, checks])


func test_vehicles_move_and_keep_their_distance() -> void:
	var s := _sim(11, 8, 18)
	var start := {}
	for a in s.agents:
		start[a.id] = s.sample(a, 0.0)
	var overlaps := 0
	var pairs := 0
	for i in 3600:   # 2 min
		s.step()
		if i % 30 != 0:
			continue
		for x in s.agents.size():
			for y in range(x + 1, s.agents.size()):
				var a := s.agents[x]
				var b := s.agents[y]
				if a.state != TrafficSim.DRIVE or b.state != TrafficSim.DRIVE:
					continue
				var pa := s.sample(a, a.length * 0.5)
				var pb := s.sample(b, b.length * 0.5)
				pairs += 1
				if pa.distance_to(pb) < 0.6:
					overlaps += 1
	var moved := 0
	for a in s.agents:
		if s.sample(a, 0.0).distance_to(start[a.id]) > 4.0:
			moved += 1
	assert_true(moved >= s.agents.size() / 2, "most vehicles got somewhere (%d of %d)" % [moved, s.agents.size()])
	assert_true(overlaps * 50 <= pairs, "vehicles rarely sit inside each other (%d of %d pairs)" % [overlaps, pairs])
	var holders := {}
	for a in s.agents:
		if a.reserved >= 0:
			assert_false(holders.has(a.reserved), "one vehicle per junction")
			holders[a.reserved] = true


func test_vehicles_park_at_kerbs() -> void:
	var s := _sim(5, 8, 20)
	var parked := 0
	for i in 5400:   # 3 min
		s.step()
		for a in s.agents:
			if a.state == TrafficSim.PARKED:
				parked += 1
				assert_eq(s.graph.parking[a.parked_at], 1, "parks only at a kerb")
	assert_true(parked > 0, "some vehicles parked")


func test_walkers_slow_vehicles_down() -> void:
	var free := _sim(3, 8, 10)
	var busy := _sim(3, 8, 10)
	var everyone := PackedVector2Array()
	for i in busy.graph.tiles:
		everyone.append(Vector2(busy.graph.tile(i)))
	busy.set_walkers(everyone)
	for i in 900:
		free.step()
		busy.step()
	var d_free := 0.0
	var d_busy := 0.0
	for a in free.agents:
		d_free += a.odo
	for a in busy.agents:
		d_busy += a.odo
	assert_true(d_busy < d_free * 0.6, "crowded streets are slower (%.0f vs %.0f m)" % [d_busy, d_free])


func test_population_follows_targets() -> void:
	var s := _sim(9, 8, 12)
	var id := _town(_world()).id
	assert_eq(s.agents.size(), 12)
	var kinds := s.agents.map(func(a: TrafficSim.Agent) -> String: return a.kind)
	s.populate({id: {"count": 6, "stage": 8}})
	assert_eq(s.agents.size(), 6, "shrinks")
	s.populate({id: {"count": 12, "stage": 8}})
	assert_eq(s.agents.map(func(a: TrafficSim.Agent) -> String: return a.kind), kinds, "the same vehicles come back")
	s.populate({id: {"count": 12, "stage": 2}})
	for a in s.agents:
		assert_eq(a.era, VehicleEra.MEDIEVAL, "an era change replaces the vehicles")
		assert_true(VehicleEra.road_mix(2).has(a.kind), "%s is medieval" % a.kind)


# --- the node: caps, drawing, tracks, caravans ------------------------------------------------------

func _traffic(w: World, stage: int, preset := "high") -> ValleyTraffic:
	var t := ValleyTerrain.new()
	t.build(w)
	var vt := ValleyTraffic.new()
	vt.stage_override = stage
	vt.setup(w, t, null, {"name": preset})
	vt.set_meta("terrain", t)
	return vt


func _free(vt: ValleyTraffic) -> void:
	(vt.get_meta("terrain") as Node).free()
	vt.free()


func test_node_draws_within_caps() -> void:
	var w := _world()
	var town := _town(w)
	var pop := town.population
	town.population = 5000
	for preset in ["low", "high"]:
		var vt := _traffic(w, 9, preset)
		var cap := int(ValleyTraffic.QUALITY[preset][1])
		assert_true(vt.sim.agents.size() > 0, "%s: traffic" % preset)
		assert_true(vt.sim.agents.size() <= mini(cap, VehicleEra.TOWN_CAP[4]), "%s: capped (%d)" % [preset, vt.sim.agents.size()])
		var cam := Vector3(town.center.x * 2.0, 40.0, town.center.y * 2.0 + 30.0)
		vt.update(0.05, cam, 0.0)
		assert_true(vt.drawn_count() > 0 and vt.drawn_count() <= vt.sim.agents.size(), "%s: drawn %d" % [preset, vt.drawn_count()])
		assert_true(vt.draw_calls() <= 30, "%s: few draw calls (%d)" % [preset, vt.draw_calls()])
		vt.update(0.05, cam + Vector3(0, 2000, 0), 0.0)
		assert_eq(vt.drawn_count(), 0, "nothing drawn from far away")
		_free(vt)
	town.population = 300
	var low := _traffic(w, 9, "low")
	var high := _traffic(w, 9, "high")
	assert_true(low.sim.agents.size() < high.sim.agents.size(), "Low draws fewer vehicles")
	_free(low)
	_free(high)
	town.population = pop


func test_headlights_at_night_only_from_the_electric_era() -> void:
	var w := _world()
	var town := _town(w)
	var cam := Vector3(town.center.x * 2.0, 30.0, town.center.y * 2.0 + 20.0)
	var modern := _traffic(w, 8)
	modern.update(0.05, cam, 1.0)
	assert_true(modern._glow_n > 0, "lit vehicles throw light at night")
	modern.update(0.05, cam, 0.0)
	assert_eq(modern._glow_n, 0, "no light pools by day")
	_free(modern)
	var medieval := _traffic(w, 3)
	medieval.update(0.05, cam, 1.0)
	assert_eq(medieval._glow_n, 0, "carts carry a lantern, no headlights")
	_free(medieval)


## The rail sim lands later: a synthetic L-shaped track with a station.
func test_trains_run_on_a_fed_track() -> void:
	var w := _world()
	var vt := _traffic(w, 6)
	var c := _town(w).center
	var tiles: Array = []
	for x in range(-20, 21):
		tiles.append(c + Vector2i(x, 30))
	for y in range(31, 50):
		tiles.append(c + Vector2i(20, y))
	var station: Vector2i = c + Vector2i(0, 30)
	vt.set_track_tiles("rail", tiles, [station])
	assert_eq(vt.sim.trains.size(), 1, "one consist on the line")
	var tr: TrafficSim.Train = vt.sim.trains[0]
	assert_eq(tr.kinds[0], "steam_loco", "industrial: steam")
	var line := tr.line
	var track_graph := RoadGraph.from_tiles(w.size, tiles)
	var halted := 0
	var reversed_seen := false
	var min_s := INF
	var max_s := -INF
	for i in 30 * 240:   # 4 min
		vt.sim.step()
		min_s = minf(min_s, tr.s)
		max_s = maxf(max_s, tr.s)
		halted += 1 if tr.dwell > 0.0 else 0
		reversed_seen = reversed_seen or tr.reversed
		if i % 20 == 0:
			for k in tr.kinds.size():
				var p: Vector2 = vt.sim.train_car(tr, k)[0]
				assert_true(_on_road(track_graph, p, 1.0), "car %d on the track at %s" % [k, p])
	assert_true(halted > 0, "it halts at the station and the ends")
	assert_true(reversed_seen, "it reverses at the end of the line")
	assert_true(max_s - min_s > line.length * 0.6, "it travels the line (%.0f of %.0f m)" % [max_s - min_s, line.length])
	# A modern stage gets a multiple unit; a loop keeps running round.
	var ring: Array = []
	for x in 12:
		ring.append(c + Vector2i(-6 + x, -40))
		ring.append(c + Vector2i(-6 + x, -29))
	for y in range(-39, -29):
		ring.append(c + Vector2i(-6, y))
		ring.append(c + Vector2i(5, y))
	vt.stage_override = 9
	vt.set_track_tiles("monorail", ring)
	var mono: TrafficSim.Train = null
	for t2 in vt.sim.trains:
		if t2.mode == "monorail":
			mono = t2
	assert_true(mono != null and mono.line.loop, "a monorail loop")
	assert_eq(mono.kinds[0], "monorail_cab")
	_free(vt)


func test_trams_follow_roads_between_stops() -> void:
	var w := flat_world()
	var vt := _traffic(w, 7)
	var g := vt.sim.graph
	for k in 2:
		var st := Structure.new()
		st.id = w.new_id()
		st.type = "tram_stop"
		st.town_id = 1
		st.tile = Vector2i(17, 15) if k == 0 else Vector2i(41, 40)
		st.footprint = Vector2i.ONE
		st.state = Structure.State.DONE
		st.stage = 3
		w.structures[st.id] = st
	vt.refresh(true)
	var tram: TrafficSim.Train = null
	for t2 in vt.sim.trains:
		if t2.mode == "tram":
			tram = t2
	assert_true(tram != null, "a tram line between the stops")
	if tram != null:
		assert_eq(tram.kinds[0], "tram")
		assert_eq(tram.stops.size(), 2, "it halts at both stops")
		for t in tram.line.tiles:
			assert_true(g.is_road(t), "tram track on the road at %s" % t)
		var halted := false
		for i in 30 * 90:
			vt.sim.step()
			halted = halted or tram.dwell > 0.0
			var p: Vector2 = vt.sim.train_car(tram, 0)[0]
			if i % 30 == 0:
				assert_true(_on_road(g, p, 0.8), "tram on the street at %s" % p)
		assert_true(halted, "it stops")
	vt.stage_override = 9
	vt.refresh(true)
	for t2 in vt.sim.trains:
		assert_eq(t2.kinds[0], "tram_modern", "a modern town runs low-floor trams")
	_free(vt)


func test_caravans_drive_the_road_as_the_era_vehicle() -> void:
	var w := flat_world()
	var a: Town = w.towns[1]
	var b: Town = w.towns[2]
	var vt := _traffic(w, -1)
	w.tick = 600
	var c := {"id": 5, "from": a.id, "to": b.id, "good": "wood", "amount": 10, "coins": 5, "depart": w.tick, "arrive": w.tick + 120}
	var line := vt.caravan_line(a, b)
	assert_true(line != null and line.length > 100.0, "a road between the towns")
	var tick := w.tick
	var last := Vector2.INF
	for k in 21:
		w.tick = tick + k * 6
		var pose := vt.caravan_pose(c)
		assert_eq(str(pose[2]), VehicleEra.caravan_kind(VehicleEra.town_stage(a)), "the source town's vehicle")
		assert_true(_on_road(vt.sim.graph, pose[0], 0.75), "front on the road (%s)" % pose[0])
		assert_true(_on_road(vt.sim.graph, pose[1], 0.75), "rear on the road (%s)" % pose[1])
		if last != Vector2.INF:
			assert_true((pose[0] as Vector2).distance_to(last) > 1.0, "it moves along")
		last = pose[0]
	var end: Vector2 = vt.caravan_pose(c)[0]
	assert_true(end.distance_to(Vector2(b.center) * 2.0) < 20.0, "arrives at the other town")
	w.tick = tick
	vt.stage_override = 9
	assert_eq(str(vt.caravan_pose(c)[2]), "lorry", "a modern town sends a lorry")
	vt.stage_override = 6
	assert_eq(str(vt.caravan_pose(c)[2]), "dray", "an industrial town a dray")
	w.caravans.append(c)
	vt.update(0.05, Vector3(a.center.x * 2.0, 40.0, a.center.y * 2.0), 0.0)
	assert_true(vt.drawn_count() >= 1, "the caravan is drawn")
	_free(vt)
