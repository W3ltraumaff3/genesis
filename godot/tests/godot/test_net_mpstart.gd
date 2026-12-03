extends TestCase
## Waiting for players, Start, host pause and own starts over real ENet on
## localhost with the real Game (networking.md §9a): a co-op own-town world
## waits (no ticks), a client joins and its town exists on both sides, the
## host starts, pauses (the client sees who paused and may not change the
## speed), and a mid-game joiner's wagon rolls in.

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
	root.name = "Mp%s%d" % [label, sides.size()]
	tree.root.add_child(root)
	var mp := SceneMultiplayer.new()
	tree.set_multiplayer(mp, root.get_path())
	var session: Node = SessionScript.new()
	var game: Node = GameScript.new()   # not in the tree: its frame loop runs when we pump
	var net: Node = NetScript.new()
	net.name = "Net"
	net.quiet = true
	net.persist = false
	net.player_key = key
	net.session_override = session
	net.game_override = game
	net.clock_override = clock
	root.add_child(net)
	net.command_result.connect(func(rid: int, res: Dictionary) -> void: events.append([label, "result", rid, res]))
	var s := {"root": root, "mp": mp, "net": net, "session": session, "game": game, "label": label}
	sides.append(s)
	return s


## Pumps the network; the host's Game runs its real frame loop (`dt` seconds
## per round), so waiting and pause are honoured.
func _pump(cond: Callable, max_iter: int, host_game: Node = null, dt: float = 0.2) -> bool:
	for i in max_iter:
		clock += 0.05
		if host_game != null:
			host_game._process(dt)
		for s in sides:
			var net: Node = s["net"]
			net.clock_override = clock
			(s["mp"] as SceneMultiplayer).poll()
			net.poll(0.05)
		if cond.call():
			return true
		OS.delay_msec(1)
	return false


func _synced(host: Dictionary, c: Dictionary) -> bool:
	var n: Node = c["net"]
	return n.mode == NetScript.Mode.CLIENT and n.replica.world != null \
			and n.replica.seq == (host["net"] as Node)._tracker.seq


func _result(label: String, rid: int) -> Dictionary:
	for e in events:
		if e[0] == label and e[1] == "result" and e[2] == rid:
			return e[3]
	return {}


func test_waiting_start_pause_and_late_joiner() -> void:
	var host := _side("Host", "11111111111111111111111111111111")
	var hg: Node = host["game"]
	var hn: Node = host["net"]
	hg.set_world(SimSetup.start_new_world(192, 4243, "coop", [{"id": 1, "name": "Host"}], "wagon", "normal", true), true)
	hg.begin_waiting()
	assert_eq(hn.host("Host", {"port": port, "upnp": false, "lan": false, "mode": "coop"}), OK, "host")
	assert_eq(hn.local_player_id(), 1, "host is player 1")
	var hw: World = hg.world
	assert_true(bool((host["session"] as Node).clock["waiting"]), "Session carries the waiting clock")
	# A client joins while the world waits.
	var c := _side("Client", "22222222222222222222222222222222")
	var cn: Node = c["net"]
	var cg: Node = c["game"]
	cn.join("127.0.0.1", port, "Ben")
	assert_true(_pump(func() -> bool: return _synced(host, c) and cg.world != null, 400, hg), "client has the world")
	assert_eq(hw.tick, SimSetup.start_tick(hw), "waiting: the host did not tick")
	assert_true(cg.waiting, "the client sees the waiting state")
	var rw: World = cn.replica.world
	var mine := SimSetup.home_town_id(hw, 2)
	assert_true(mine != 0, "the client's start exists on the host")
	assert_eq((hw.towns[mine] as Town).founder_player, 2, "founded by the client")
	assert_true(_pump(func() -> bool: return SimSetup.home_town_id(rw, 2) == mine, 100, hg), "and on the client")
	assert_eq(rw.towns.size(), 2, "host town + client town")
	assert_eq(cn.replica.state_hash(), NetCodec.world_hash(hw), "replica identical")
	# The host starts (1 of 8 slots would do too); both sides advance.
	hg.start_play(1)
	assert_true(_pump(func() -> bool: return rw.tick > 3 and not cg.waiting and int(cg.speed) == 1, 300, hg),
			"ticks advance on both sides after Start")
	assert_true(hw.tick > 3, "host ticks")
	# The host pauses: the client sees who paused.
	hg.set_speed(0, 1)
	assert_true(_pump(func() -> bool: return int(cg.speed) == 0 and int(cg.paused_by) == 1, 200, hg), "client sees the pause")
	assert_eq((c["session"] as Node).player_name(int(cg.paused_by)), "Host", "paused by the host's name")
	var frozen := hw.tick
	# The client's speed request is refused.
	var rid: int = cn.submit_command({"type": "set_speed", "speed": 5})
	assert_true(_pump(func() -> bool: return not _result("Client", rid).is_empty(), 200, hg), "answer")
	assert_eq(str(_result("Client", rid).get("reason", "")), "PERM_ADMIN", "clients can't change the speed")
	var rid2: int = cn.submit_command({"type": "start_game"})
	assert_true(_pump(func() -> bool: return not _result("Client", rid2).is_empty(), 200, hg), "answer 2")
	assert_eq(str(_result("Client", rid2).get("reason", "")), "PERM_ADMIN", "nor start it")
	assert_eq(hw.tick, frozen, "still paused")
	assert_eq(int(hg.speed), 0, "host speed unchanged")
	# The host's own clock command through Net works.
	var hres: Dictionary = hn._execute_command(1, {"type": "set_speed", "speed": 2})
	assert_true(bool(hres.get("ok", false)), "host may: %s" % hres)
	assert_true(_pump(func() -> bool: return int(cg.speed) == 2, 200, hg), "client sees 2x")
	# A mid-game joiner: their wagon arrives.
	var d := _side("Late", "33333333333333333333333333333333")
	(d["net"] as Node).join("127.0.0.1", port, "Cara")
	assert_true(_pump(func() -> bool: return _synced(host, d), 400, hg), "late joiner synced")
	assert_true(_pump(func() -> bool: return SimSetup.home_town_id(hw, 3) != 0, 100, hg), "late joiner's town")
	var late := SimSetup.home_town_id(hw, 3)
	assert_eq((hw.towns[late] as Town).founder_player, 3)
	var arrived := false
	assert_true(_pump(func() -> bool:
		for e in rw.events:
			if str(e["kind"]) == "player_arrived" and int((e["data"] as Dictionary).get("player", 0)) == 3:
				arrived = true
		return arrived and rw.towns.has(late), 300, hg), "the first client sees the wagon arrive")
	# Leaving keeps the town: Ben goes, his town stays.
	cn.leave()
	assert_true(_pump(func() -> bool: return not bool((host["session"] as Node).players[2]["connected"]), 200, hg), "Ben away")
	assert_true(hw.towns.has(mine), "Ben's town stays")
	# Ben comes back: same town, no second start.
	var towns_before := hw.towns.size()
	cn.join("127.0.0.1", port, "Ben")
	assert_true(_pump(func() -> bool: return _synced(host, c), 400, hg), "Ben back")
	assert_eq(cn.local_player_id(), 2, "same player")
	assert_eq(hw.towns.size(), towns_before, "no second start")
	assert_eq(SimSetup.home_town_id(hw, 2), mine, "his old town")


func test_reserved_sites_and_player_status() -> void:
	var host := _side("Host", "44444444444444444444444444444444")
	var hg: Node = host["game"]
	var hn: Node = host["net"]
	hg.set_world(SimSetup.start_new_world(384, 4244, "coop", [{"id": 1, "name": "Host"}], "wagon", "normal", true, 4), true)
	hg.begin_waiting()
	var hw: World = hg.world
	var kept: Array = Array(hw.reserved_sites).duplicate()
	assert_eq(kept.size(), 3, "3 slots kept besides the host's")
	assert_eq(hn.host("Host", {"port": port, "upnp": false, "lan": false, "mode": "coop", "max_players": 4}), OK, "host")
	assert_eq(hn.status_of(1), {"ping": 0, "state": "connected"}, "the host itself")
	var c := _side("Client", "55555555555555555555555555555555")
	var cn: Node = c["net"]
	cn.join("127.0.0.1", port, "Ben")
	assert_true(_pump(func() -> bool: return _synced(host, c), 400, hg), "client synced")
	var mine := SimSetup.home_town_id(hw, 2)
	assert_eq((hw.towns[mine] as Town).site_id, int(kept[0]), "the joiner starts at the first reserved site")
	var rw: World = cn.replica.world
	assert_true(_pump(func() -> bool: return Array(rw.reserved_sites) == Array(hw.reserved_sites), 100, hg),
			"reserved sites reach the client")
	assert_eq(rw.reserved_sites.size(), 2, "two still kept")
	assert_eq(rw.max_players, 4, "slots on the client")
	# Ping and state reach the client.
	assert_true(_pump(func() -> bool:
		var st: Dictionary = cn.player_status
		return st.has(1) and st.has(2) and str(st[2]["state"]) == "connected", 200, hg), "status on the client")
	assert_eq(int(cn.status_of(1)["ping"]), 0, "host ping 0")
	assert_true(int(hn.status_of(2)["ping"]) >= 0, "the host measures the client's ping")
	assert_eq(str(cn.status_of(2)["state"]), "connected")
	# The client loses the connection: reconnecting on both sides, then back.
	var old_peer: int = hn.peer_for_player(2)
	cn.debug_drop_connection()
	assert_eq(str(cn.status_of(2)["state"]), "reconnecting", "the client knows it is reconnecting")
	# ENet reports the dead peer to the host (after its timeout in real play).
	hn._on_peer_disconnected(old_peer)
	assert_false(bool((host["session"] as Node).players[2]["connected"]), "host noticed")
	assert_eq(str(hn.status_of(2)["state"]), "reconnecting", "host: may still come back")
	assert_true(_pump(func() -> bool: return cn.mode == NetScript.Mode.CLIENT and str(hn.status_of(2)["state"]) == "connected",
			400, hg), "reconnected")
	# Leaving deliberately: away.
	cn.leave()
	assert_true(_pump(func() -> bool: return str(hn.status_of(2)["state"]) == "away", 200, hg), "away after leaving")
	# Garbage from a host is cleaned.
	assert_eq(NetScript.clean_status({1: {"ping": 99999999, "state": "hacked"}, "x": {}}), {1: {"ping": 60000, "state": "away"}})
	assert_eq(NetScript.clean_status("nope"), {})


func test_session_clock_saved_and_public() -> void:
	var s: Node = SessionScript.new()
	s.reset("coop")
	s.register("aaaaaaaaaaaaaaaa", "Alice", "host")
	s.register("bbbbbbbbbbbbbbbb", "Bob")
	s.set_clock({"speed": 0, "waiting": false, "by": 1})
	assert_true(s.is_paused(), "paused")
	var t: Node = SessionScript.new()
	assert_true(t.import_state(JSON.parse_string(JSON.stringify(s.export_state()))), "imports")
	assert_eq(t.clock, {"speed": 0, "waiting": false, "by": 1, "locked": false, "skipping": false, "why": "", "slow_n": 0},
			"clock saved with the world")
	var c: Node = SessionScript.new()
	var seen := [0]
	c.clock_changed.connect(func() -> void: seen[0] += 1)
	s.set_clock({"speed": 1, "waiting": true, "by": 0})
	c.apply_public_state(s.public_state())
	assert_true(c.is_waiting(), "clients see waiting")
	assert_eq(seen[0], 1, "clock_changed on the client")
	for kind in ["set_speed", "pause", "resume", "start_game", "join_player", "set_speed_lock", "skip_to_morning", "cancel_skip"]:
		assert_eq(s.check_command(2, {"type": kind}), "PERM_ADMIN", "%s is host-only" % kind)
		assert_eq(s.check_command(1, {"type": kind}), "", "%s allowed for the host" % kind)
	for n in [s, t, c]:
		n.free()


func test_server_flags() -> void:
	var o: Dictionary = NetScript.parse_server_args(PackedStringArray(["--server", "--start-when=3", "--towns=shared",
			"--preset=big_valley"]))
	assert_eq(int(o["start_when"]), 3)
	assert_eq(o["towns"], "shared")
	assert_eq(o["preset"], "big_valley")
	assert_eq(int(NetScript.parse_server_args(PackedStringArray(["--autostart=2"]))["start_when"]), 2, "alias")
	assert_false(NetScript.parse_server_args(PackedStringArray(["--server"])).has("start_when"), "runs at once by default")
