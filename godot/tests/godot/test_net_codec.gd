extends TestCase
## World codec: snapshots, deltas, hashes, quantisation, budget (networking.md §5).

const AREAS := ["net"]


func _rng(seed: int = 7) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = seed
	return r


func test_schema_covers_contract_fields() -> void:
	var p := NetCodec.schema("people")
	assert_eq(p[0], "id", "id first")
	for f in ["first_name", "household_id", "needs", "happiness", "activity", "parent_ids", "stage"]:
		assert_has(p, f, "person field")
	for f in NetCodec.PERSON_VOLATILE:
		assert_false(p.has(f), "volatile %s not in the reliable encoding" % f)
	var w := NetCodec.schema("world")
	for f in ["seed", "size", "water_level", "terrain_revision", "town_sites", "structures_revision", "next_id"]:
		assert_has(w, f, "world meta field")
	for f in NetCodec.WORLD_SPECIAL:
		assert_false(w.has(f), "special %s not in meta" % f)
	assert_has(NetCodec.schema("structures"), "delivered")
	assert_has(NetCodec.schema("towns"), "stock")
	assert_has(NetCodec.schema("households"), "member_ids")


func test_snapshot_round_trip() -> void:
	var w := NetDemoWorld.make(48, 2, 12, 10, 3)
	var bytes := NetCodec.snapshot_of(w, 5)
	var d := NetCodec.decode_snapshot(bytes)
	assert_false(d.has("error"), "decodes: %s" % d.get("error", ""))
	if d.has("error"):
		return
	var r: World = d["world"]
	assert_eq(d["seq"], 5, "seq")
	assert_eq(r.size, 48, "size")
	assert_eq(r.tick, w.tick, "tick")
	assert_eq(r.seed, w.seed, "seed")
	assert_true(r.height == w.height, "height exact")
	assert_true(r.ground == w.ground, "ground exact")
	assert_true(r.fertility == w.fertility, "fertility exact")
	assert_true(r.tree_tiles == w.tree_tiles and r.tree_kinds == w.tree_kinds, "trees")
	assert_true(r.rock_tiles == w.rock_tiles, "rocks")
	assert_eq(r.town_sites.size(), 2, "town sites")
	assert_eq(r.town_sites[0]["tile"], w.town_sites[0]["tile"], "town site tile")
	assert_eq(r.next_id, w.next_id, "next_id")
	for kind in NetCodec.KINDS:
		assert_eq((r.get(kind) as Dictionary).size(), (w.get(kind) as Dictionary).size(), "%s count" % kind)
	var id: int = w.people.keys()[3]
	var a: Person = w.people[id]
	var b: Person = r.people[id]
	assert_eq(b.first_name, a.first_name, "name")
	assert_eq(b.household_id, a.household_id, "household")
	assert_eq(b.anim, a.anim, "anim from positions block")
	assert_true(b.pos.distance_to(a.pos) <= 1.0 / 128.0 + 1e-6, "pos quantised")
	assert_near(float(b.needs["hunger"]), round(float(a.needs["hunger"])), 0.001, "needs to 1.0")
	var sid: int = w.structures.keys()[0]
	var sa: Structure = w.structures[sid]
	var sb: Structure = r.structures[sid]
	assert_eq(sb.tile, sa.tile, "structure tile")
	assert_eq(sb.type, sa.type, "structure type")
	assert_eq(sb.delivered, sa.delivered, "delivered")
	var hid: int = w.households.keys()[0]
	assert_true((r.households[hid] as Household).member_ids == (w.households[hid] as Household).member_ids, "members")
	assert_eq(NetCodec.world_hash(r), NetCodec.world_hash(w), "replica hash equals host hash")


func test_snapshot_is_compressed_and_rejects_garbage() -> void:
	var w := NetDemoWorld.make(64, 1, 30, 20)
	var bytes := NetCodec.snapshot_of(w)
	# Compare against the payload's own raw size (header), not a fixed number:
	# SIM keeps adding fields, and that is fine as long as zstd does its job.
	var raw_size := bytes.decode_u32(4)
	assert_true(bytes.size() * 2 < raw_size, "compressed (%d of %d bytes)" % [bytes.size(), raw_size])
	assert_true(NetCodec.decode_snapshot(PackedByteArray([1, 2, 3])).has("error"), "short")
	assert_true(NetCodec.decode_snapshot("XXX".to_ascii_buffer() + bytes.slice(3)).has("error"), "magic")
	var wrong_version := bytes.duplicate()
	wrong_version[3] = 99
	assert_true(NetCodec.decode_snapshot(wrong_version).has("error"), "version")
	var truncated := bytes.slice(0, bytes.size() / 2)
	assert_true(NetCodec.decode_snapshot(truncated).has("error"), "truncated")


func test_schema_mismatch_rejected() -> void:
	var their := NetCodec.schemas()
	assert_eq(NetCodec.check_schemas(their), "", "same build")
	var people: Array = (their["people"] as Array).duplicate()
	people.append("extra_field")
	their["people"] = people
	assert_true(NetCodec.check_schemas(their) != "", "other build")


func test_quant_idempotent() -> void:
	var values: Array = [0.3, -2.71828, 1e-9, -0.0001, 100.123456, Vector2(1.234, -9.87),
			{"a": 0.111, "b": [0.5, 0.123]}, [1.7, {"x": 2.2}]]
	for step in [1.0 / 64.0, 1.0, 0.5, 1.0 / 256.0]:
		for v in values:
			var q1: Variant = NetCodec.quant(v, step)
			var q2: Variant = NetCodec.quant(q1, step)
			assert_eq(var_to_bytes(q2), var_to_bytes(q1), "idempotent %s @ %s" % [v, step])
	assert_eq(NetCodec.quant(NAN, 1.0), 0.0, "nan -> 0")
	assert_eq(var_to_bytes(NetCodec.quant(-0.001, 1.0 / 64.0)), var_to_bytes(0.0), "no negative zero")


func test_delta_round_trip() -> void:
	var host := NetDemoWorld.make(64, 2, 15, 12, 9)
	var tracker := NetDeltaTracker.new()
	tracker.reset(host)
	var rep := NetReplica.new()
	assert_true(rep.load_snapshot(tracker.snapshot(host)), "snapshot loads: %s" % rep.error)
	assert_eq(rep.state_hash(), tracker.state_hash(), "hash after snapshot")
	var rng := _rng()
	var adds := 0
	var removes := 0
	var terrain := 0
	var nature := 0
	for i in 400:
		NetDemoWorld.step(host, rng, true)
		if i % 7 == 3:
			var changes := {}
			var d := tracker.step(host, changes)
			if d.is_empty():
				continue
			var res := rep.apply_delta(d)
			assert_false(res.has("error"), "delta applies: %s" % res.get("error", ""))
			if res.has("people"):
				adds += (res["people"]["added"] as Array).size()
				removes += (res["people"]["removed"] as Array).size()
			terrain += 1 if res.get("terrain", false) else 0
			nature += 1 if res.get("nature", false) else 0
			assert_eq(rep.state_hash(), tracker.state_hash(), "hash after delta %d" % i)
	var last := rep.apply_delta(tracker.step(host))
	assert_false(last.has("error"), "last delta")
	assert_true(adds > 0 and removes > 0, "people added (%d) and removed (%d)" % [adds, removes])
	assert_true(terrain > 0, "terrain chunks sent")
	assert_true(nature > 0, "nature diffs sent")
	assert_eq(rep.state_hash(), NetCodec.world_hash(host), "replica equals host world")
	assert_true(rep.world.ground == host.ground, "ground patched")
	assert_eq(rep.world.tree_tiles.size(), host.tree_tiles.size(), "trees")
	assert_eq(rep.world.tick, host.tick, "tick")


func test_delta_struct_changes_and_meta() -> void:
	var host := NetDemoWorld.make(32, 1, 4, 3)
	var tracker := NetDeltaTracker.new()
	tracker.reset(host)
	var rep := NetReplica.new()
	rep.load_snapshot(tracker.snapshot(host))
	assert_true(tracker.step(host).is_empty(), "no change, no delta")
	var s := Structure.new()
	s.id = host.new_id()
	s.type = "chapel"
	s.tile = Vector2i(5, 6)
	host.structures[s.id] = s
	var victim: int = host.structures.keys()[0]
	host.structures.erase(victim)
	var town: Town = host.towns.values()[0]
	town.name = "Renamed"
	host.water_level = 2.25
	host.town_sites.append({"id": 9, "tile": Vector2i(1, 1), "radius": 4, "score": 0.1})
	var changes := {}
	var d := tracker.step(host, changes)
	assert_false(d.is_empty(), "delta")
	assert_eq(changes["structures"]["added"], [s.id], "summary added")
	assert_eq(changes["structures"]["removed"], [victim], "summary removed")
	var res := rep.apply_delta(d)
	assert_eq(res["structures"]["added"], [s.id], "added")
	assert_eq(res["structures"]["removed"], [victim], "removed")
	assert_eq(res["towns"]["changed"], [town.id], "changed")
	assert_has(res["meta"], "water_level")
	assert_eq((rep.world.structures[s.id] as Structure).tile, Vector2i(5, 6), "new structure")
	assert_false(rep.world.structures.has(victim), "removed structure")
	assert_eq((rep.world.towns[town.id] as Town).name, "Renamed", "town name")
	assert_eq(rep.world.water_level, 2.25, "water level")
	assert_eq(rep.world.town_sites.size(), 2, "town sites typed array")
	assert_eq(rep.state_hash(), tracker.state_hash(), "hash")
	# Replays and gaps.
	assert_true(rep.apply_delta(d).has("skipped"), "old delta skipped")
	host.water_level = 3.0
	tracker.step(host)
	host.water_level = 4.0
	var d3 := tracker.step(host)
	assert_true(rep.apply_delta(d3).has("error"), "gap detected")
	assert_true(rep.apply_delta(PackedByteArray([9, 9, 9])).has("error"), "garbage")


func test_hash_detects_divergence() -> void:
	var host := NetDemoWorld.make(32, 1, 6, 4)
	var tracker := NetDeltaTracker.new()
	tracker.reset(host)
	var rep := NetReplica.new()
	rep.load_snapshot(tracker.snapshot(host))
	assert_eq(rep.state_hash(), tracker.state_hash(), "equal")
	(rep.world.people.values()[0] as Person).first_name = "Tampered"
	assert_true(rep.state_hash() != tracker.state_hash(), "entity change detected")
	rep.load_snapshot(tracker.snapshot(host))
	rep.world.height[3] += 1.0
	assert_true(rep.state_hash() != tracker.state_hash(), "terrain change detected")
	rep.load_snapshot(tracker.snapshot(host))
	(rep.world.people.values()[0] as Person).pos += Vector2(3, 3)
	assert_eq(rep.state_hash(), tracker.state_hash(), "positions are not hashed")


func test_backlog() -> void:
	var host := NetDemoWorld.make(16, 1, 3, 2)
	var tracker := NetDeltaTracker.new()
	tracker.reset(host)
	var base := tracker.seq
	for i in 5:
		host.tick += 1
		tracker.step(host)
	assert_eq((tracker.deltas_since(base) as Array).size(), 5, "all five")
	assert_eq((tracker.deltas_since(base + 3) as Array).size(), 2, "the last two")
	assert_eq((tracker.deltas_since(tracker.seq) as Array).size(), 0, "up to date")
	assert_eq(tracker.deltas_since(base - 1), null, "before the backlog")
	assert_eq(tracker.deltas_since(tracker.seq + 1), null, "from the future")
	for i in NetDeltaTracker.BACKLOG + 5:
		host.tick += 1
		tracker.step(host)
	assert_eq(tracker.deltas_since(base + 2), null, "fell out of the backlog")


func test_sim_added_fields_and_net_skip() -> void:
	# A SIM-like entity class with an extra field, a host-only field and an
	# object field. Standalone (not a Person subclass), because Person itself
	# now declares NET_SKIP and a subclass may not redeclare a constant.
	var src := """extends RefCounted
const NET_SKIP: Array[String] = ["secret"]
var id: int = 0
var zeal_sample: Dictionary = {}
var secret: int = 0
var _private: int = 0
var rng := RandomNumberGenerator.new()
"""
	var s := GDScript.new()
	s.source_code = src
	assert_eq(s.reload(), OK, "test script compiles")
	var obj: Object = s.new()
	obj.set("zeal_sample", {1: 0.7})
	obj.set("secret", 5)
	obj.set("id", 42)
	# Encode with a schema computed from this subclass.
	var names: Array[String] = []
	for p in obj.get_property_list():
		if (int(p["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE) != 0:
			names.append(p["name"])
	assert_has(names, "zeal_sample")
	NetCodec._schemas.erase("people")
	NetCodec._plans.erase("people")
	var saved: Array[String] = NetCodec.schema("people")
	assert_false(saved.has("zeal_sample"), "base Person has no zeal_sample (ECON added a real devotion field)")
	# The generic rules: emulate a schema for the subclass.
	var sub := NetCodec.schema_of(obj, "people")
	assert_has(sub, "zeal_sample", "SIM field synced")
	assert_false(sub.has("secret"), "NET_SKIP honoured")
	assert_false(sub.has("_private"), "underscore skipped")
	assert_false(sub.has("rng"), "objects skipped")


func test_bandwidth_budget() -> void:
	# 150 people in view, all walking; reliable deltas at 4 Hz plus positions at 10 Hz.
	var host := NetDemoWorld.make(128, 1, 150, 60, 11)
	for id in host.people:
		(host.people[id] as Person).anim = "walk"
	var tracker := NetDeltaTracker.new()
	tracker.reset(host)
	var rng := _rng(3)
	var last_sent := {}
	var cam := Vector2((host.towns.values()[0] as Town).center)
	var delta_bytes := 0
	var pos_bytes := 0
	# 10 real seconds at 1x: 5 ticks/s; positions every 0.1 s, deltas every 0.25 s.
	for frame in 100:
		if frame % 2 == 0:
			NetDemoWorld.step(host, rng, true)
		var pkt := NetPositions.build_packet(host, cam, true, frame % NetPositions.SLOTS, last_sent)
		pos_bytes += pkt.size() + 40   # + ENet/UDP/IP overhead per packet
		if (frame * 4) % 10 >= 4:
			continue
		var d := tracker.step(host)
		if not d.is_empty():
			delta_bytes += d.size() + 40
	var per_s := (delta_bytes + pos_bytes) / 10.0
	print("    budget: positions %.1f KB/s, deltas %.1f KB/s, total %.1f KB/s (150 people)"
			% [pos_bytes / 10240.0, delta_bytes / 10240.0, per_s / 1024.0])
	assert_true(per_s < 50.0 * 1024.0, "under 50 KB/s per client (%.1f KB/s)" % (per_s / 1024.0))


func test_encode_cost() -> void:
	# A big world: 600 people and 2000 structures (roads). One delta step must
	# stay cheap enough for 4 Hz on the host.
	var host := NetDemoWorld.make(256, 4, 150, 500, 5)
	var tracker := NetDeltaTracker.new()
	var t0 := Time.get_ticks_usec()
	tracker.reset(host)
	var t1 := Time.get_ticks_usec()
	var t_reset := t1 - t0
	var rng := _rng(1)
	NetDemoWorld.step(host, rng, true)
	t1 = Time.get_ticks_usec()
	tracker.step(host)
	var t2 := Time.get_ticks_usec()
	var snap := tracker.snapshot(host)
	var t3 := Time.get_ticks_usec()
	print("    cost: reset %.1f ms, delta step %.1f ms, snapshot %.1f ms (%d KB) for 600 people, 2000 structures"
			% [t_reset / 1000.0, (t2 - t1) / 1000.0, (t3 - t2) / 1000.0, snap.size() / 1024])
	assert_true((t2 - t1) < 200000, "delta step under 200 ms even in debug builds")


func test_sliced_rounds_with_sim_running_in_between() -> void:
	# The host diffs a few entities per frame while the simulation keeps
	# ticking; the replica must still equal the baseline after every delta.
	var host := NetDemoWorld.make(64, 2, 40, 60, 4)
	var tracker := NetDeltaTracker.new()
	tracker.reset(host)
	var rep := NetReplica.new()
	rep.load_snapshot(tracker.snapshot(host))
	var rng := _rng(5)
	var deltas := 0
	var slices := 0
	for frame in 600:
		NetDemoWorld.step(host, rng, true)
		var r: Variant = tracker.advance(host, 0)
		slices += 1
		if r == null:
			assert_true(tracker.round_active(), "round running")
			continue
		var d: PackedByteArray = r
		if d.is_empty():
			continue
		deltas += 1
		var res := rep.apply_delta(d)
		assert_false(res.has("error"), "applies: %s" % res.get("error", ""))
		assert_eq(rep.state_hash(), tracker.state_hash(), "hash at frame %d" % frame)
	assert_true(deltas > 5 and slices > deltas * 3, "sliced into several frames (%d deltas, %d slices)" % [deltas, slices])
	# Finish the running round, then one full round: now nothing is stale.
	for i in 2:
		var fin := tracker.step(host)
		if not fin.is_empty():
			assert_false(rep.apply_delta(fin).has("error"), "final step %d" % i)
	assert_eq(rep.state_hash(), NetCodec.world_hash(host), "converges to the host world")


func test_typed_containers_round_trip() -> void:
	# SIM may use typed arrays/dictionaries; decoding must keep them assignable.
	var src := """extends RefCounted
var tags: Array[String] = []
var weights: Dictionary[int, float] = {}
var sites: Array[Dictionary] = []
"""
	var s := GDScript.new()
	s.source_code = src
	assert_eq(s.reload(), OK, "compiles")
	var a: Object = s.new()
	a.tags.assign(["x", "y"])
	a.weights[3] = 0.5
	a.sites.append({"id": 1})
	var b: Object = s.new()
	for n in ["tags", "weights", "sites"]:
		NetCodec.set_prop(b, n, bytes_to_var(var_to_bytes(NetCodec.quant(a.get(n), 1.0 / 64.0))))
	assert_eq(b.tags, a.tags, "typed array")
	assert_eq(b.weights[3], 0.5, "typed dictionary")
	assert_eq(b.sites[0]["id"], 1, "array of dictionaries")
	assert_true(b.tags.is_typed() and b.weights.is_typed(), "still typed")


func test_water_surface_is_terrain_not_meta() -> void:
	assert_false(NetCodec.schema("world").has("water_surface"), "not a meta field")
	assert_has(NetCodec.TERRAIN_ARRAYS, "water_surface")
	var host := NetDemoWorld.make(96, 1, 5, 3, 2)
	host.water_surface.resize(96 * 96)
	for i in host.water_surface.size():
		host.water_surface[i] = 1.5 if i % 7 == 0 else 0.0
	var tracker := NetDeltaTracker.new()
	tracker.reset(host)
	var rep := NetReplica.new()
	assert_true(rep.load_snapshot(tracker.snapshot(host)), rep.error)
	assert_true(rep.world.water_surface == host.water_surface, "in the snapshot")
	host.tick += 1
	var idle := tracker.step(host)
	assert_true(idle.size() < 200, "an unchanged river costs nothing per delta (%d bytes)" % idle.size())
	assert_false(rep.apply_delta(idle).has("error"))
	host.water_surface[5000] = 2.75
	var d := tracker.step(host)
	assert_true(d.size() < 4096, "one changed tile sends one chunk (%d bytes)" % d.size())
	var res := rep.apply_delta(d)
	assert_true(res.get("terrain", false), "terrain change reported")
	assert_eq(rep.world.water_surface[5000], 2.75, "patched")
	assert_eq(rep.state_hash(), tracker.state_hash(), "hash covers it")
	rep.world.water_surface[17] = 9.0
	assert_true(rep.state_hash() != tracker.state_hash(), "divergence detected")
	# Shrinking to empty is replicated too.
	rep.world.water_surface[17] = host.water_surface[17]
	host.water_surface = PackedFloat32Array()
	assert_false(rep.apply_delta(tracker.step(host)).has("error"))
	assert_eq(rep.world.water_surface.size(), 0, "resized")
	assert_eq(rep.state_hash(), tracker.state_hash(), "hash after resize")


func test_meta_fields_stay_small() -> void:
	# Every World field that still goes through meta must be small on a big map.
	var w := World.new()
	w.size = 512
	for n in NetCodec.TERRAIN_ARRAYS:
		var arr: Variant = w.get(n)
		arr.resize(512 * 512)
		w.set(n, arr)
	var total := 0
	for n in NetCodec.encode_meta(w):
		total += (NetCodec.encode_meta(w)[n] as PackedByteArray).size()
	assert_true(total < 4096, "meta of an empty 512 world is small (%d bytes)" % total)


func test_parts_resend_only_what_changed() -> void:
	var host := NetDemoWorld.make(32, 1, 6, 2)
	var p: Person = host.people.values()[0]
	for i in 20:
		p.relations[1000 + i] = {"affection": 10.0 + i, "trust": 5.0, "respect": 3.0, "resentment": 0.0, "courtship": 0}
	var tracker := NetDeltaTracker.new()
	tracker.reset(host)
	var rep := NetReplica.new()
	rep.load_snapshot(tracker.snapshot(host))
	assert_eq((rep.world.people[p.id] as Person).relations.size(), 20, "relations in the snapshot")
	p.needs["hunger"] = 4.0
	var small := tracker.step(host)
	p.relations[1000]["affection"] = 55.0
	p.memories.append("Day 2: something happened")
	var big := tracker.step(host)
	var full := 0
	for part in NetCodec.encode_parts("people", p):
		full += (part as PackedByteArray).size()
	assert_true(small.size() * 5 < full, "a needs change sends the needs part only (%d of %d bytes)" % [small.size(), full])
	assert_false(rep.apply_delta(small).has("error"))
	assert_false(rep.apply_delta(big).has("error"))
	var rp: Person = rep.world.people[p.id]
	assert_eq(rp.needs["hunger"], 4.0, "needs")
	assert_eq(rp.relations[1000]["affection"], 55.0, "relations")
	assert_eq(rp.memories.size(), 1, "memories")
	assert_eq(rep.state_hash(), tracker.state_hash(), "hash")


func test_slow_parts_wait_for_their_round() -> void:
	var host := NetDemoWorld.make(32, 1, 4, 2)
	var p: Person = host.people.values()[0]
	var tracker := NetDeltaTracker.new()
	tracker.reset(host)
	var rep := NetReplica.new()
	rep.load_snapshot(tracker.snapshot(host))
	p.skills["farming"] = 42.0
	var rounds := 0
	while rounds < NetDeltaTracker.SLOW_EVERY + 1:
		host.tick += 1
		var d: PackedByteArray = tracker.advance(host, -1)
		rounds += 1
		if not d.is_empty():
			assert_false(rep.apply_delta(d).has("error"))
		assert_eq(rep.state_hash(), tracker.state_hash(), "baseline and replica agree every round")
		if (rep.world.people[p.id] as Person).skills.get("farming", 0.0) == 42.0:
			break
	assert_true(rounds > 1 and rounds <= NetDeltaTracker.SLOW_EVERY, "skills arrive within %d rounds (%d)"
			% [NetDeltaTracker.SLOW_EVERY, rounds])
	# A full step (snapshot flush) always includes the slow parts.
	p.skills["farming"] = 7.0
	assert_false(rep.apply_delta(tracker.step(host)).has("error"))
	assert_eq((rep.world.people[p.id] as Person).skills["farming"], 7.0, "step() is complete")


func test_events_sync_incrementally() -> void:
	var host := NetDemoWorld.make(32, 1, 4, 2)
	var tracker := NetDeltaTracker.new()
	for i in 5:
		SimEvents.add(host, "birth", 0, "Event %d" % i)
	tracker.reset(host)
	var rep := NetReplica.new()
	rep.load_snapshot(tracker.snapshot(host))
	assert_eq(rep.world.events.size(), 5, "events in the snapshot")
	assert_eq(rep.state_hash(), tracker.state_hash(), "hash with events")
	SimEvents.add(host, "wedding", 0, "Six")
	var d := tracker.step(host)
	var res := rep.apply_delta(d)
	assert_eq(res["events"], 1, "only the new event travels")
	assert_eq(rep.world.events.back()["text"], "Six", "appended")
	assert_eq(rep.world.next_event_id, host.next_event_id, "next id")
	# Past the bound both sides trim the same way.
	for i in NetCodec.EVENTS_MAX + 30:
		SimEvents.add(host, "chat", 0, "Many %d" % i)
		if i % 50 == 0:
			assert_false(rep.apply_delta(tracker.step(host)).has("error"))
	assert_false(rep.apply_delta(tracker.step(host)).has("error"))
	assert_eq(rep.world.events.size(), NetCodec.EVENTS_MAX, "bounded")
	assert_eq(rep.world.events[0]["id"], host.events[0]["id"], "same window")
	assert_eq(rep.state_hash(), tracker.state_hash(), "hash after trimming")
	assert_eq(rep.state_hash(), NetCodec.world_hash(host), "equals the host world")
	var quiet := tracker.step(host)
	assert_true(quiet.is_empty(), "no new events, nothing sent")
	assert_false(NetCodec.schema("world").has("events"), "events are not a meta field")
