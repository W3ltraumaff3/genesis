extends TestCase
## People positions: quantisation bounds, packets, interest management (§5.4).

const AREAS := ["net"]


func _person(id: int, pos: Vector2, anim: String = "walk", facing: float = 0.0) -> Person:
	var p := Person.new()
	p.id = id
	p.pos = pos
	p.anim = anim
	p.facing = facing
	return p


func test_quantisation_error_bound() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var worst := 0.0
	var worst_f := 0.0
	for i in 5000:
		var pos := Vector2(rng.randf_range(0.0, 1023.9), rng.randf_range(0.0, 1023.9))
		var back := NetPositions.dequantize(NetPositions.quantize(pos))
		worst = maxf(worst, maxf(absf(back.x - pos.x), absf(back.y - pos.y)))
		var f := rng.randf_range(-PI, PI)
		var fb := NetPositions.dequantize_facing(NetPositions.quantize_facing(f))
		worst_f = maxf(worst_f, absf(angle_difference(f, fb)))
	assert_true(worst <= 1.0 / 128.0 + 1e-6, "position error %f <= 1/128 tile" % worst)
	assert_true(worst_f <= TAU / 512.0 + 1e-6, "facing error %f <= TAU/512" % worst_f)
	assert_eq(NetPositions.quantize(Vector2(-5, 2000)), Vector2i(0, NetPositions.MAX_COORD), "clamped")
	assert_eq(NetPositions.quantize_facing(NAN), 0, "nan facing")


func test_packet_round_trip() -> void:
	var entries: Array = [
		[700, Vector2(10.3, 20.7), 1.0, "walk"],
		[3, Vector2(0, 0), -3.0, "sleep"],
		[70000, Vector2(511.99, 3.25), 0.5, "work_axe"],
		[4, Vector2(1, 1), 0.0, "walk"],
	]
	var bytes := NetPositions.encode(1234, entries)
	var d := NetPositions.decode(bytes)
	assert_eq(d["tick"], 1234, "tick")
	var got: Array = d["entries"]
	assert_eq(got.size(), 4, "count")
	assert_eq(got[0][0], 3, "sorted ids")
	assert_eq(got[3][0], 70000, "big id through varint")
	assert_eq(got[0][3], "sleep", "anim table")
	assert_eq(got[3][3], "work_axe", "anim table 2")
	assert_true((got[3][1] as Vector2).distance_to(Vector2(511.99, 3.25)) < 0.02, "pos")
	assert_true(bytes.size() < 4 * 8 + 40, "compact (%d bytes)" % bytes.size())


func test_decode_rejects_garbage() -> void:
	assert_true(NetPositions.decode(PackedByteArray()).is_empty(), "empty")
	assert_true(NetPositions.decode(PackedByteArray([9, 0, 0, 0, 0, 0, 0, 0])).is_empty(), "version")
	var good := NetPositions.encode(5, [[1, Vector2(1, 1), 0.0, "walk"], [2, Vector2(2, 2), 0.0, "idle"]])
	for cut in range(1, good.size()):
		var d := NetPositions.decode(good.slice(0, cut))
		assert_true(d.is_empty(), "truncated at %d rejected" % cut)


func test_interest_near_full_rate_far_one_hertz() -> void:
	var people := {}
	for i in 40:
		# ids 1..20 near the camera at (100, 100), 21..40 far away.
		var pos := Vector2(100 + i % 5, 100) if i < 20 else Vector2(400, 400)
		people[i + 1] = _person(i + 1, pos)
	var last := {}
	var seen_near := {}
	var seen_far := {}
	for slot in NetPositions.SLOTS:
		# Near people move every packet, far people too.
		for id in people:
			(people[id] as Person).pos += Vector2(0.1, 0)
		var ids := NetPositions.select(people, Vector2(100, 100), true, slot, last)
		for id in ids:
			if id <= 20:
				seen_near[id] = int(seen_near.get(id, 0)) + 1
			else:
				seen_far[id] = int(seen_far.get(id, 0)) + 1
	for id in range(1, 21):
		assert_eq(seen_near.get(id, 0), NetPositions.SLOTS, "near %d every packet" % id)
	for id in range(21, 41):
		assert_eq(seen_far.get(id, 0), 1, "far %d once per second" % id)


func test_interest_skips_unchanged_near_people() -> void:
	var people := {}
	for i in 10:
		people[i + 1] = _person(i + 1, Vector2(50, 50), "sleep")
	var last := {}
	var first := NetPositions.select(people, Vector2(50, 50), true, 0, last)
	assert_eq(first.size(), 10, "everyone the first time")
	var counts := 0
	for slot in range(1, NetPositions.SLOTS + 1):
		counts += NetPositions.select(people, Vector2(50, 50), true, slot % NetPositions.SLOTS, last).size()
	assert_eq(counts, 10, "sleeping people refreshed once per second only")
	(people[3] as Person).anim = "walk"
	var ids := NetPositions.select(people, Vector2(50, 50), true, 7, last)
	assert_has(ids, 3, "changed anim sent at once")


func test_no_camera_means_everyone_far() -> void:
	var people := {}
	for i in 30:
		people[i + 1] = _person(i + 1, Vector2(i, i))
	var total := 0
	var last := {}
	for slot in NetPositions.SLOTS:
		total += NetPositions.select(people, Vector2.ZERO, false, slot, last).size()
	assert_eq(total, 30, "each person once per cycle")


func test_apply_shifts_prev_pos() -> void:
	var w := World.new()
	var p := _person(5, Vector2(1, 1))
	w.people[5] = p
	var t := NetPositions.apply(w, NetPositions.encode(77, [[5, Vector2(2, 3), 0.25, "carry"], [99, Vector2.ONE, 0.0, "x"]]))
	assert_eq(t, 77, "tick")
	assert_eq(p.prev_pos, Vector2(1, 1), "prev")
	assert_eq(p.pos, Vector2(2, 3), "pos")
	assert_eq(p.anim, "carry", "anim")
	assert_near(p.facing, 0.25, TAU / 512.0, "facing")


func test_packets_stay_under_the_mtu() -> void:
	var w := World.new()
	w.tick = 9
	for i in 600:
		var p := _person(i + 1, Vector2(100 + i % 30, 100 + i / 30), ["walk", "carry", "work_axe", "sleep"][i % 4])
		w.people[p.id] = p
	var pkts := NetPositions.build_packets(w, Vector2(110, 110), true, 0, {})
	var total := 0
	for pkt in pkts:
		assert_true(pkt.size() < 1300, "packet of %d bytes" % pkt.size())
		total += (NetPositions.decode(pkt)["entries"] as Array).size()
	assert_eq(total, 600, "everyone near the camera, split over %d packets" % pkts.size())
