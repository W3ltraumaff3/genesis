extends TestCase
## NET against the real simulation (src/autoload/game.gd + src/sim): a host
## runs Game with a generated world, a client joins over real ENet on
## localhost, places a blueprint through Net, and both agree on the world
## while people walk around (networking.md §5, simulation.md §8).

const AREAS := ["net", "sim"]
const NetScript := preload("res://src/autoload/net.gd")
const SessionScript := preload("res://src/autoload/session.gd")
const GameScript := preload("res://src/autoload/game.gd")

var tree: SceneTree
var clock := 5000.0
var sides: Array[Dictionary] = []
var port := 0
var events: Array = []


func before_each() -> void:
	tree = Engine.get_main_loop() as SceneTree
	port = 31000 + randi() % 20000
	sides = []
	events = []


func after_each() -> void:
	for s in sides:
		(s["net"] as Node).shutdown()
		var root: Node = s["root"]
		tree.set_multiplayer(null, root.get_path())
		tree.root.remove_child(root)
		root.free()
		(s["session"] as Node).free()
		(s["game"] as Node).free()
	sides = []


func _side(label: String, key: String) -> Dictionary:
	var root := Node.new()
	root.name = "Real%s%d" % [label, sides.size()]
	tree.root.add_child(root)
	var mp := SceneMultiplayer.new()
	tree.set_multiplayer(mp, root.get_path())
	var session: Node = SessionScript.new()
	var game: Node = GameScript.new()   # not in the tree: it only ticks when we say so
	var net: Node = NetScript.new()
	net.name = "Net"
	net.quiet = true
	net.persist = false
	net.player_key = key
	net.session_override = session
	net.game_override = game
	net.clock_override = clock
	root.add_child(net)
	net.connected.connect(func() -> void: events.append([label, "connected"]))
	net.connection_failed.connect(func(r: String) -> void: events.append([label, "failed", r]))
	net.checksum_checked.connect(func(ok: bool, seq: int) -> void: events.append([label, "checksum", ok, seq]))
	net.command_result.connect(func(rid: int, res: Dictionary) -> void: events.append([label, "result", rid, res]))
	var s := {"root": root, "mp": mp, "net": net, "session": session, "game": game, "label": label}
	sides.append(s)
	return s


## Pumps the network; every `ticks_every` rounds the host runs `ticks` real ticks.
func _pump(cond: Callable, max_iter: int, host_game: Node = null, ticks: int = 0, ticks_every: int = 1) -> bool:
	for i in max_iter:
		clock += 0.05
		if host_game != null and ticks > 0 and i % ticks_every == 0:
			host_game.advance(ticks)
		for s in sides:
			var net: Node = s["net"]
			net.clock_override = clock
			(s["mp"] as SceneMultiplayer).poll()
			net.poll(0.05)
		if cond.call():
			return true
		OS.delay_msec(1)
	return false


func _count(label: String, what: String, ok: Variant = null) -> int:
	var n := 0
	for e in events:
		if e[0] == label and e[1] == what and (ok == null or e[2] == ok):
			n += 1
	return n


func _synced(host: Dictionary, c: Dictionary) -> bool:
	var n: Node = c["net"]
	return n.mode == NetScript.Mode.CLIENT and n.replica.world != null \
			and n.replica.seq == (host["net"] as Node)._tracker.seq


func _host_and_client(world: World) -> Array:
	var host := _side("Host", "11111111111111111111111111111111")
	(host["game"] as Node).set_world(world, true)
	assert_eq((host["net"] as Node).host("Host", {"port": port, "upnp": false, "lan": false, "mode": "coop"}), OK, "host")
	var c := _side("Client", "22222222222222222222222222222222")
	(c["net"] as Node).join("127.0.0.1", port, "Client")
	assert_true(_pump(func() -> bool: return _synced(host, c), 400), "client has the world")
	return [host, c]


func test_real_world_blueprint_and_checksums() -> void:
	var hg_world := SimSetup.start_new_world(192, 4242, "coop", [{"id": 1, "name": "Host"}], "wagon")
	var pair := _host_and_client(hg_world)
	var host: Dictionary = pair[0]
	var c: Dictionary = pair[1]
	var hn: Node = host["net"]
	var cn: Node = c["net"]
	var hg: Node = host["game"]
	var cg: Node = c["game"]
	var rw: World = cn.replica.world
	assert_eq(cg.world, rw, "client Game adopted the replica")
	assert_false(cg.is_authority(), "client Game never simulates")
	assert_eq(rw.size, 192, "size")
	assert_true(rw.water_surface == hg_world.water_surface, "rivers")
	assert_eq(rw.towns.size(), hg_world.towns.size(), "towns")
	assert_eq(rw.people.size(), hg_world.people.size(), "people")
	assert_eq(cn.replica.state_hash(), NetCodec.world_hash(hg_world), "identical net state")
	# Client-side helpers work on the replica (occupancy rebuilt by NET).
	var some: Structure = rw.structures.values()[0]
	assert_eq(rw.structure_at(some.tile.x, some.tile.y), some, "structure_at on the client")
	# The client plans a blueprint with SIM's own spot finder, on its replica.
	var town: Town = rw.towns.values()[0]
	var cmd := {}
	for b in ["cottage", "well", "shrine", "stockpile", "farm_field"]:
		var spot := SimSetup.find_spot(rw, town, b, town.center, town.radius)
		if bool(spot.get("ok", false)):
			cmd = {"type": "place_blueprint", "building": b, "tile": spot["tile"], "rotation": spot["rotation"], "town": town.id}
			break
	assert_false(cmd.is_empty(), "found a spot on the replica")
	var before := hg_world.structures.size()
	var rid: int = cn.submit_command(cmd)
	assert_true(_pump(func() -> bool: return _count("Client", "result") > 0, 200), "result")
	var res: Dictionary = events.filter(func(e: Array) -> bool: return e[1] == "result")[0][3]
	assert_true(res.get("ok", false), "validated on the host: %s" % res)
	assert_eq(events.filter(func(e: Array) -> bool: return e[1] == "result")[0][2], rid, "request id")
	# Applied at the next tick boundary on the host, then replicated.
	var placed := [0]
	var find_new := func() -> bool:
		for sid in rw.structures:
			var s: Structure = rw.structures[sid]
			if s.owner_player == 2 and s.type == str(cmd["building"]) and s.tile == cmd["tile"]:
				placed[0] = int(sid)
				return true
		return false
	assert_true(_pump(find_new, 200, hg, 1, 1), "the blueprint reaches the client")
	assert_eq(hg_world.structures.size(), before + 1, "and exists on the host")
	assert_true(hg_world.structures.has(placed[0]), "same id on both")
	assert_eq((hg_world.structures[placed[0]] as Structure).owner_player, 2, "owned by the client's god")
	# Real simulation: people walk, sites progress; checksums keep agreeing.
	var start_pos := {}
	for pid in rw.people:
		start_pos[pid] = (rw.people[pid] as Person).pos
	var pos_packets := [0]
	cn.positions_applied.connect(func(_t: int) -> void: pos_packets[0] += 1)
	cn.set_camera_tile(Vector2(town.center))
	assert_true(_pump(func() -> bool: return _count("Client", "checksum", true) >= 3, 600, hg, 1, 1),
			"three checksums while the world runs (%s)" % [events.slice(-3)])
	assert_eq(_count("Client", "checksum", false), 0, "never diverged")
	var moved := [0]
	var someone_moved := func() -> bool:
		moved[0] = 0
		for pid in rw.people:
			if start_pos.has(pid) and (rw.people[pid] as Person).pos.distance_to(start_pos[pid]) > 0.5:
				moved[0] += 1
		return moved[0] >= 2
	# The wagon may arrive at night: give the villagers a game day to get going.
	assert_true(_pump(someone_moved, 800, hg, 2, 1), "people walk on the client (%d moved)" % moved[0])
	assert_true(pos_packets[0] > 20, "positions arrive (%d)" % pos_packets[0])
	# After a quiet second every person's position matches the host within the quantisation bound.
	_pump(func() -> bool: return false, 25)
	var worst := 0.0
	for pid in rw.people:
		var hp: Person = hg_world.people.get(pid)
		if hp != null:
			worst = maxf(worst, (rw.people[pid] as Person).pos.distance_to(hp.pos))
	assert_true(worst <= 1.0 / 64.0, "positions match the host (worst %.4f tiles)" % worst)
	# Stop the sim, flush, compare the whole net state.
	assert_true(_pump(func() -> bool: return _synced(host, c) and not hn._tracker.round_active(), 100), "caught up")
	hn._broadcast_delta(hn._tracker.step(hg_world))
	assert_true(_pump(func() -> bool: return _synced(host, c), 50), "flushed")
	assert_eq(cn.replica.state_hash(), NetCodec.world_hash(hg_world), "replica equals the host world")
	var progressed: Structure = rw.structures.get(placed[0])
	assert_true(progressed != null, "blueprint still there")
	print("    real sim: %d people, %d structures, tick %d, seq %d"
			% [rw.people.size(), rw.structures.size(), rw.tick, cn.replica.seq])


## Measures one client's traffic at 1x and 20x; returns {"1x": [world_bps, live_bps], "20x": [...]}.
func _measure(w: World, camera: Vector2, label: String) -> Dictionary:
	var pair := _host_and_client(w)
	var host: Dictionary = pair[0]
	var c: Dictionary = pair[1]
	var hn: Node = host["net"]
	var cn: Node = c["net"]
	var hg: Node = host["game"]
	cn.set_camera_tile(camera)
	var results := {}
	# 1x = 5 ticks per real second (one tick every 4 rounds of 50 ms); 20x = 5 ticks per round.
	for speed in [[1, 4, "1x"], [5, 1, "20x"]]:
		_pump(func() -> bool: return false, 40, hg, speed[0], speed[1])   # warm up
		var st0: Dictionary = hn.stats()[2]
		var t0 := clock
		_pump(func() -> bool: return false, 200, hg, speed[0], speed[1])   # 10 s
		var st1: Dictionary = hn.stats()[2]
		var secs := clock - t0
		var world_bps := (int(st1["total_world"]) - int(st0["total_world"])) / secs
		var live_bps := (int(st1["total_live"]) - int(st0["total_live"])) / secs
		results[speed[2]] = [world_bps, live_bps]
		print("    %s %s, %d people: deltas %.1f KB/s, positions %.1f KB/s, total %.1f KB/s"
				% [label, speed[2], cn.replica.world.people.size(), world_bps / 1024.0, live_bps / 1024.0,
				(world_bps + live_bps) / 1024.0])
	assert_eq(_count("Client", "checksum", false), 0, "never diverged")
	assert_true(_count("Client", "checksum", true) >= 2, "checksums agreed")
	return results


func _fill(w: World, town: Town, target: int) -> void:
	town.stock["food"] = 3000
	var made := 0
	while made < target:
		var hh := SimPeople.create_household(w, town, SimPeople.new_family_name(w))
		for k in 3:
			SimPeople.create(w, town, hh, k % 2, 20.0 + k * 9.0, SimSetup.camp_tile(w, town))
		made += 3


func test_real_bandwidth_150_people_matured() -> void:
	# 150 people who have lived together for two days: relations, memories,
	# skills and happiness reasons are filled, events are flowing.
	var w := SimSetup.start_new_world(192, 777, "coop", [{"id": 1, "name": "Host"}], "big_valley")
	var town: Town = w.towns[World.sorted_ids(w.towns)[0]]
	_fill(w, town, 150 - w.people.size())
	for i in World.TICKS_PER_DAY * 2:
		Sim.step(w)
	var rel := 0
	for pid in w.people:
		rel += (w.people[pid] as Person).relations.size()
	print("    matured: %d people, %.1f relations each, %d events" % [w.people.size(), float(rel) / w.people.size(), w.events.size()])
	var r := _measure(w, Vector2(town.center), "real sim 150")
	assert_true(r["1x"][0] + r["1x"][1] < 50 * 1024, "1x under 50 KB/s per client")
	assert_true(r["20x"][0] + r["20x"][1] < 50 * 1024, "20x under 50 KB/s per client")


func test_real_bandwidth_600_people() -> void:
	# The plan's world target: four towns of ~150, the client looks at one.
	var w := SimSetup.start_new_world(384, 99, "rivals", [1, 2, 3, 4], "wagon")
	for tid in World.sorted_ids(w.towns):
		_fill(w, w.towns[tid], 145)
	for i in 240:
		Sim.step(w)
	var town: Town = w.towns[World.sorted_ids(w.towns)[0]]
	var r := _measure(w, Vector2(town.center), "real sim 600")
	assert_true(r["1x"][0] + r["1x"][1] < 50 * 1024, "1x under 50 KB/s per client")
