extends TestCase
## Wire and save codecs carry every stream's additions side by side
## (networking.md protocol 10): co-op state (economy.md §6b), the living
## villagers' life goals (ai.md §12) and the valley's history (simulation.md
## §15) in one world, through a snapshot, a delta and a save.

const AREAS := ["net"]


func _world() -> World:
	var w := NetDemoWorld.make(48, 2, 12, 10, 3)
	_stamp(w, 0)
	return w


## Write every stream's fields with values that differ from the defaults.
func _stamp(w: World, n: int) -> void:
	var tids := w.towns.keys()
	tids.sort()
	var a: Town = w.towns[tids[0]]
	var b: Town = w.towns[tids[1]]
	# Co-op.
	w.deposits = [{"kind": "clay", "tile": Vector2i(5 + n, 6), "grade": 2, "site": 0, "radius": 5}]
	w.deals = [{"id": 900 + n, "from": a.id, "to": b.id, "give": {"good": "stone", "amount": 10 + n},
		"want": {"good": "coins", "amount": 4}, "until": w.tick + 999, "by": 0}]
	w.contracts = [{"id": 950 + n, "from": a.id, "to": b.id, "good": "food", "amount": 5, "coins": 3, "every": 2,
		"state": "active", "done": n, "missed": 0, "next": w.tick + 50}]
	w.merges = [{"id": 980 + n, "from": a.id, "to": b.id, "name": "Twinford", "until": w.tick + 99, "by": 0}]
	a.co_gods = [1] as Array[int]
	a.radius_bonus = 3 + n
	a.merged_from = [{"id": 77, "name": "Oldbrook", "tick": n}] as Array[Dictionary]
	b.shared_cut = [a.id] as Array[int]
	var sid: int = w.structures.keys()[0]
	var s: Structure = w.structures[sid]
	s.shared = false
	s.contributions = {b.id: {"stone": 7 + n}}
	# Living villagers.
	var pid: int = w.people.keys()[2]
	var p: Person = w.people[pid]
	p.life_goal = {"id": "marry", "target": 0, "since": w.tick, "until": w.tick + 500, "by": "fallback", "base": n}
	p.goal_offer = {"options": [{"id": "own_home"}, {"id": "marry"}], "until": w.tick + 40}
	p.goal_history = [{"id": "own_home", "state": "fulfilled", "tick": n}] as Array[Dictionary]
	# The valley's history: the host keeps the record, clients get the view.
	var h := SimHistory.of(w)
	h["rev"] = 5 + n
	h["peak"] = 40 + n
	(h["ms"] as Array).append({"kind": "towns_merged", "tick": n, "text": "Twinford"})
	SimHistory.publish(w, true)


func _same(r: World, w: World, what: String, save: bool = false) -> void:
	if save:
		assert_eq(str(r.history), str(w.history), "%s: history" % what)
	else:
		assert_eq(str(r.history_view), str(w.history_view), "%s: history view" % what)
	assert_eq(r.deposits, w.deposits, "%s: deposits" % what)
	assert_eq(r.deals, w.deals, "%s: deals" % what)
	assert_eq(r.contracts, w.contracts, "%s: contracts" % what)
	assert_eq(r.merges, w.merges, "%s: merges" % what)
	for tid in w.towns:
		var a: Town = w.towns[tid]
		var b: Town = r.towns[tid]
		assert_eq(b.co_gods, a.co_gods, "%s: co_gods" % what)
		assert_eq(b.radius_bonus, a.radius_bonus, "%s: radius_bonus" % what)
		assert_eq(b.merged_from, a.merged_from, "%s: merged_from" % what)
		assert_eq(b.shared_cut, a.shared_cut, "%s: shared_cut" % what)
	for sid in w.structures:
		assert_eq((r.structures[sid] as Structure).shared, (w.structures[sid] as Structure).shared, "%s: shared" % what)
		assert_eq(str((r.structures[sid] as Structure).contributions), str((w.structures[sid] as Structure).contributions),
			"%s: contributions" % what)
	for pid in w.people:
		var p: Person = w.people[pid]
		var q: Person = r.people[pid]
		assert_eq(str(q.life_goal), str(p.life_goal), "%s: life_goal" % what)
		assert_eq(str(q.goal_offer), str(p.goal_offer), "%s: goal_offer" % what)
		assert_eq(str(q.goal_history), str(p.goal_history), "%s: goal_history" % what)


func test_schema_has_every_stream() -> void:
	var world := NetCodec.schema("world")
	for f in ["deposits", "deals", "contracts", "merges"]:
		assert_has(world, f, "co-op world field")
	for f in ["co_gods", "radius_bonus", "merged_from", "shared_cut"]:
		assert_has(NetCodec.schema("towns"), f, "co-op town field")
	for f in ["shared", "contributions"]:
		assert_has(NetCodec.schema("structures"), f, "co-op structure field")
	for f in ["life_goal", "goal_offer", "goal_history"]:
		assert_has(NetCodec.schema("people"), f, "life goal field")
	assert_has(world, "history_view", "history view")
	assert_false(world.has("history"), "the full history stays on the host")


func test_snapshot_carries_every_stream() -> void:
	var w := _world()
	var d := NetCodec.decode_snapshot(NetCodec.snapshot_of(w, 1))
	assert_false(d.has("error"), "decodes: %s" % d.get("error", ""))
	if d.has("error"):
		return
	_same(d["world"], w, "snapshot")
	assert_eq(NetCodec.world_hash(d["world"]), NetCodec.world_hash(w), "hash")


func test_delta_carries_every_stream() -> void:
	var host := _world()
	var tracker := NetDeltaTracker.new()
	tracker.reset(host)
	var rep := NetReplica.new()
	assert_true(rep.load_snapshot(tracker.snapshot(host)), "snapshot loads: %s" % rep.error)
	# Life goals ride the slow cadence: give the tracker enough steps.
	_stamp(host, 1)
	for i in 40:
		host.tick += 1
		var res := rep.apply_delta(tracker.step(host))
		assert_false(res.has("error"), "delta applies: %s" % res.get("error", ""))
	_same(rep.world, host, "delta")
	assert_eq(rep.state_hash(), NetCodec.world_hash(host), "replica equals host")


func test_save_carries_every_stream() -> void:
	var w := _world()
	var back := SimCodec.decode(SimCodec.encode(w))
	_same(back, w, "save", true)
	assert_eq(SimCodec.state_hash(back), SimCodec.state_hash(w), "save hash")
