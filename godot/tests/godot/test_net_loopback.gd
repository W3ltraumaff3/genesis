extends TestCase
## Host and clients in one process over real ENet on localhost (networking.md
## §4-§9). Each side has its own SceneMultiplayer branch, Session and stub Game;
## the test pumps the network by hand with a fake clock.

const AREAS := ["net"]
const NetScript := preload("res://src/autoload/net.gd")
const SessionScript := preload("res://src/autoload/session.gd")

var tree: SceneTree
var clock := 1000.0
var sides: Array[Dictionary] = []
var port := 0
var host: Dictionary
var events: Array = []


func before_each() -> void:
	tree = Engine.get_main_loop() as SceneTree
	port = 31000 + randi() % 20000
	sides = []
	events = []
	host = _side("Host", "11111111111111111111111111111111")


func after_each() -> void:
	for s in sides:
		var net: Node = s["net"]
		net.shutdown()
		var root: Node = s["root"]
		tree.set_multiplayer(null, root.get_path())
		tree.root.remove_child(root)
		root.free()
		(s["session"] as Node).free()
		(s["game"] as Node).free()
	sides = []


func _side(label: String, key: String) -> Dictionary:
	var root := Node.new()
	root.name = "Loop%s%d" % [label, sides.size()]
	tree.root.add_child(root)
	var mp := SceneMultiplayer.new()
	tree.set_multiplayer(mp, root.get_path())
	var session: Node = SessionScript.new()
	var game := NetStubGame.new()
	var net: Node = NetScript.new()
	net.name = "Net"
	net.quiet = true
	net.persist = false
	net.player_key = key
	net.session_override = session
	net.game_override = game
	net.clock_override = clock
	root.add_child(net)
	var s := {"root": root, "mp": mp, "net": net, "session": session, "game": game, "label": label}
	for sig in ["connected", "reconnected", "connection_lost"]:
		net.connect(sig, func() -> void: events.append([label, sig]))
	net.connection_failed.connect(func(r: String) -> void: events.append([label, "failed", r]))
	net.disconnected.connect(func(r: String) -> void: events.append([label, "disconnected", r]))
	net.checksum_checked.connect(func(ok: bool, seq: int) -> void: events.append([label, "checksum", ok, seq]))
	net.command_result.connect(func(rid: int, res: Dictionary) -> void: events.append([label, "result", rid, res]))
	net.player_left.connect(func(pid: int, r: String) -> void: events.append([label, "left", pid, r]))
	sides.append(s)
	return s


func _client(label: String, key: String) -> Dictionary:
	return _side(label, key)


## Pumps every side until cond() is true (or max_iter rounds). `sim`: tick the host world each round.
func _pump(cond: Callable, max_iter: int = 400, sim: bool = false) -> bool:
	for i in max_iter:
		clock += 0.05
		if sim:
			(host["game"] as NetStubGame).step()
		for s in sides:
			var net: Node = s["net"]
			net.clock_override = clock
			(s["mp"] as SceneMultiplayer).poll()
			net.poll(0.05)
		if cond.call():
			return true
		OS.delay_msec(2)
	return false


func _has_event(e: Array) -> bool:
	for x in events:
		if x.size() >= e.size() and x.slice(0, e.size()) == e:
			return true
	return false


func _start_host(opts: Dictionary = {}) -> void:
	(host["game"] as NetStubGame).start_world(NetDemoWorld.make(48, 1, 30, 20, 3))
	var o := {"port": port, "upnp": false, "lan": false, "mode": "coop"}
	o.merge(opts, true)
	assert_eq((host["net"] as Node).host("Host", o), OK, "host() on port %d" % port)


func _join(c: Dictionary, password: String = "") -> void:
	(c["net"] as Node).join("127.0.0.1", port, c["label"], password)


func _synced(c: Dictionary) -> bool:
	var n: Node = c["net"]
	return n.mode == NetScript.Mode.CLIENT and n.replica.world != null \
			and n.replica.seq == (host["net"] as Node)._tracker.seq


func test_join_snapshot_command_deltas_checksum() -> void:
	_start_host()
	var c := _client("Client", "22222222222222222222222222222222")
	_join(c)
	assert_true(_pump(func() -> bool: return _synced(c)), "client joined and has the world")
	var hn: Node = host["net"]
	var cn: Node = c["net"]
	assert_true(_has_event(["Client", "connected"]), "connected signal")
	assert_eq(cn.local_player_id(), 2, "client is player 2")
	assert_eq((c["game"] as NetStubGame).adopted, 1, "Game adopted the replica")
	assert_eq(cn.replica.state_hash(), hn._tracker.state_hash(), "same world after the snapshot")
	assert_eq((c["session"] as Node).player_name(1), "Host", "session state arrived")
	assert_eq((host["session"] as Node).connected_ids(), [1, 2], "host sees both")
	# A command from the client runs on the host with the client's player id.
	var rid: int = cn.submit_command({"type": "place", "tile": Vector2i(7, 9), "structure": "chapel"})
	assert_true(_pump(func() -> bool: return _has_event(["Client", "result", rid])), "result arrives")
	var res: Dictionary = {}
	for e in events:
		if e[0] == "Client" and e[1] == "result" and e[2] == rid:
			res = e[3]
	assert_true(res.get("ok", false), "placed: %s" % res)
	var hg: NetStubGame = host["game"]
	assert_eq(hg.commands[-1][0], 2, "authenticated player id")
	var sid := int(res.get("id", 0))
	# The structure reaches the client with the next delta (urgent after a command).
	assert_true(_pump(func() -> bool: return cn.replica.world.structures.has(sid)), "structure replicated")
	assert_eq((cn.replica.world.structures[sid] as Structure).owner_player, 2, "owner")
	# Run the simulation; deltas and positions flow; a checksum confirms agreement.
	var got_pos := [0]
	cn.positions_applied.connect(func(_t: int) -> void: got_pos[0] += 1)
	cn.set_camera_tile(Vector2((hg.world.towns.values()[0] as Town).center))
	assert_true(_pump(func() -> bool: return _has_event(["Client", "checksum", true]), 400, true),
			"checksum agreed while the world runs")
	assert_false(_has_event(["Client", "checksum", false]), "never disagreed")
	events.clear()
	assert_true(_pump(func() -> bool: return _has_event(["Client", "checksum", true]), 400, true),
			"the next periodic checksum agrees too")
	assert_true(got_pos[0] > 30, "positions at ~10 Hz (%d)" % got_pos[0])
	assert_true(hn._clients.values()[0]["has_camera"], "host knows the camera")
	# Converged: stop the sim and flush.
	assert_true(_pump(func() -> bool: return _synced(c) and not hn._tracker.round_active(), 100), "caught up")
	hn._broadcast_delta(hn._tracker.step(hg.world))
	assert_true(_pump(func() -> bool: return _synced(c), 50), "last delta")
	assert_eq(cn.replica.state_hash(), NetCodec.world_hash(hg.world), "replica equals the host world")
	var st: Dictionary = hn.stats()
	assert_true(st.has(2) and float(st[2]["live_bps"]) < 50 * 1024, "bandwidth stats (%s)" % st)


func test_mid_game_join_and_permissions() -> void:
	_start_host()
	var a := _client("A", "22222222222222222222222222222222")
	_join(a)
	assert_true(_pump(func() -> bool: return _synced(a)), "A joined")
	# The world runs a while, then B joins in the middle of it.
	_pump(func() -> bool: return false, 60, true)
	var b := _client("B", "33333333333333333333333333333333")
	_join(b)
	assert_true(_pump(func() -> bool: return _synced(b), 400, true), "B joined mid-game")
	assert_eq((b["net"] as Node).local_player_id(), 3, "B is player 3")
	assert_true(_pump(func() -> bool: return _synced(a) and _synced(b), 200), "both in step")
	assert_eq((a["net"] as Node).replica.state_hash(), (b["net"] as Node).replica.state_hash(), "A and B agree")
	# Coop builders may not demolish; the host can allow it.
	var bn: Node = b["net"]
	var rid: int = bn.submit_command({"type": "demolish", "id": (host["game"] as NetStubGame).world.structures.keys()[0]})
	assert_true(_pump(func() -> bool: return _has_event(["B", "result", rid])), "result")
	assert_true(_has_event(["B", "result", rid, {"ok": false, "reason": "PERM_DEMOLISH"}]), "denied")
	assert_true((host["net"] as Node).set_permission(3, "demolish", true), "grant")
	assert_true(_pump(func() -> bool: return bool((b["session"] as Node).players[3]["perms"]["demolish"])),
			"B sees the new permission")
	var rid2: int = bn.submit_command({"type": "demolish", "id": (host["game"] as NetStubGame).world.structures.keys()[0]})
	assert_true(_pump(func() -> bool: return _has_event(["B", "result", rid2, {"ok": true, "reason": ""}])), "allowed now")
	# Admin commands stay host-only.
	var rid3: int = bn.submit_command({"type": "set_speed", "speed": 5})
	assert_true(_pump(func() -> bool: return _has_event(["B", "result", rid3, {"ok": false, "reason": "PERM_ADMIN"}])), "admin")


func test_version_mismatch_rejected() -> void:
	_start_host()
	var c := _client("Old", "22222222222222222222222222222222")
	(c["net"] as Node).test_protocol = 999
	_join(c)
	assert_true(_pump(func() -> bool: return _has_event(["Old", "failed"])), "rejected")
	assert_true(_has_event(["Old", "failed", "NET_ERR_VERSION"]), "with the version reason")
	assert_eq((c["net"] as Node).mode, NetScript.Mode.NONE, "client back to idle")
	assert_eq((host["session"] as Node).players.size(), 1, "no player created")


func test_password() -> void:
	_start_host({"password": "open sesame"})
	var c := _client("Guest", "22222222222222222222222222222222")
	_join(c, "wrong")
	assert_true(_pump(func() -> bool: return _has_event(["Guest", "failed"])), "rejected")
	assert_true(_has_event(["Guest", "failed", "NET_ERR_PASSWORD"]), "password reason")
	events.clear()
	_join(c, "open sesame")
	assert_true(_pump(func() -> bool: return _synced(c)), "right password joins")


func test_full_world_rejected() -> void:
	_start_host({"max_players": 2})
	var a := _client("A", "22222222222222222222222222222222")
	_join(a)
	assert_true(_pump(func() -> bool: return _synced(a)), "A fits")
	var b := _client("B", "33333333333333333333333333333333")
	_join(b)
	assert_true(_pump(func() -> bool: return _has_event(["B", "failed"])), "B rejected")
	assert_true(_has_event(["B", "failed", "NET_ERR_FULL"]), "full")


func test_reconnect_with_token_uses_backlog() -> void:
	_start_host()
	var c := _client("Client", "22222222222222222222222222222222")
	_join(c)
	assert_true(_pump(func() -> bool: return _synced(c)), "joined")
	var cn: Node = c["net"]
	var hn: Node = host["net"]
	var token: String = cn._token
	var world_before: World = cn.replica.world
	cn.debug_drop_connection()
	assert_true(cn.is_reconnecting(), "reconnecting")
	assert_true(_has_event(["Client", "connection_lost"]), "connection_lost")
	assert_true(cn.replica.world == world_before, "keeps rendering the last world")
	assert_true(_pump(func() -> bool: return _has_event(["Client", "reconnected"]), 400, true), "reconnected")
	assert_eq(cn.local_player_id(), 2, "same player")
	assert_eq(cn._token, token, "same token")
	assert_true(cn.replica.world == world_before, "no new snapshot: the backlog covered the gap")
	assert_eq((host["session"] as Node).players.size(), 2, "no duplicate god")
	assert_true(_pump(func() -> bool: return _synced(c) and not hn._tracker.round_active(), 200), "in step")
	assert_eq(cn.replica.state_hash(), hn._tracker.state_hash(), "same state")
	assert_eq(hn._peer_player.size(), 1, "old connection replaced")


func test_rejoin_later_keeps_the_god() -> void:
	_start_host()
	var c := _client("Client", "22222222222222222222222222222222")
	_join(c)
	assert_true(_pump(func() -> bool: return _synced(c)), "joined")
	(c["net"] as Node).leave()
	assert_true(_pump(func() -> bool: return _has_event(["Host", "left", 2, "left"])), "host saw the leave")
	assert_eq((host["session"] as Node).connected_ids(), [1], "player kept but disconnected")
	events.clear()
	_join(c)
	assert_true(_pump(func() -> bool: return _synced(c)), "rejoined")
	assert_eq((c["net"] as Node).local_player_id(), 2, "same god by key")


func test_host_closes_and_kick() -> void:
	_start_host()
	var a := _client("A", "22222222222222222222222222222222")
	var b := _client("B", "33333333333333333333333333333333")
	_join(a)
	_join(b)
	assert_true(_pump(func() -> bool: return _synced(a) and _synced(b)), "both joined")
	assert_true((host["net"] as Node).kick(3, true), "kick B with ban")
	assert_true(_pump(func() -> bool: return _has_event(["B", "disconnected"])), "B notified")
	assert_true(_has_event(["B", "disconnected", "NET_ERR_KICKED"]), "kicked reason")
	assert_false((b["net"] as Node).is_reconnecting(), "no reconnect after a kick")
	events.clear()
	_join(b)
	assert_true(_pump(func() -> bool: return _has_event(["B", "failed"])), "banned")
	assert_true(_has_event(["B", "failed", "NET_ERR_BANNED"]), "ban reason")
	(host["net"] as Node).leave()
	assert_true(_pump(func() -> bool: return _has_event(["A", "disconnected"])), "A notified")
	assert_true(_has_event(["A", "disconnected", "NET_ERR_HOST_CLOSED"]), "host closed")
	assert_false((a["net"] as Node).is_reconnecting(), "no reconnect after host closed")


func test_resync_on_divergence() -> void:
	_start_host()
	var c := _client("Client", "22222222222222222222222222222222")
	_join(c)
	assert_true(_pump(func() -> bool: return _synced(c)), "joined")
	var cn: Node = c["net"]
	var old_world: World = cn.replica.world
	(old_world.towns.values()[0] as Town).name = "Corrupted"
	assert_true(_pump(func() -> bool: return _has_event(["Client", "checksum", false]), 400, true), "mismatch found")
	assert_true(_pump(func() -> bool: return cn.replica.world != old_world, 200, true), "fresh snapshot")
	events.clear()
	assert_true(_pump(func() -> bool: return _has_event(["Client", "checksum", true]), 400, true), "healed")


func test_new_world_and_big_chunked_snapshot() -> void:
	_start_host()
	var c := _client("Client", "22222222222222222222222222222222")
	var progress: Array = []
	var received := [0]
	var cn: Node = c["net"]
	cn.snapshot_progress.connect(func(d: int, t: int) -> void: progress.append([d, t]))
	cn.world_received.connect(func(_w: World) -> void: received[0] += 1)
	_join(c)
	assert_true(_pump(func() -> bool: return _synced(c)), "joined")
	assert_eq(received[0], 1, "first world")
	# The host loads another, much bigger world (random heights compress badly).
	progress.clear()
	var big := NetDemoWorld.make(320, 3, 60, 80, 99)
	(host["game"] as NetStubGame).start_world(big)
	assert_true(_pump(func() -> bool: return received[0] == 2 and _synced(c), 600), "new world arrived")
	assert_true(progress.size() > 3, "chunked (%d chunks)" % progress.size())
	assert_eq(progress[-1][0], progress[-1][1], "all chunks")
	assert_eq(cn.replica.world.size, 320, "the big world")
	assert_eq(cn.replica.state_hash(), NetCodec.world_hash(big), "identical")
	assert_eq((c["game"] as NetStubGame).world, cn.replica.world, "Game adopted it")


func test_baseline_kept_for_quick_returns_then_dropped() -> void:
	_start_host()
	var c := _client("Client", "22222222222222222222222222222222")
	_join(c)
	assert_true(_pump(func() -> bool: return _synced(c)), "joined")
	var hn: Node = host["net"]
	(c["net"] as Node).leave()
	assert_true(_pump(func() -> bool: return hn._clients.is_empty()), "client gone")
	assert_true(hn._tracker.active, "baseline kept for a quick return")
	clock += NetScript.RECONNECT_S + 1.0
	_pump(func() -> bool: return not hn._tracker.active, 5)
	assert_false(hn._tracker.active, "dropped after the reconnect window")
	_join(c)
	assert_true(_pump(func() -> bool: return _synced(c)), "a fresh join still works")


func test_rehost_same_port_and_camera_only_when_known() -> void:
	_start_host()
	var hn: Node = host["net"]
	var c := _client("Client", "22222222222222222222222222222222")
	_join(c)
	assert_true(_pump(func() -> bool: return _synced(c)), "joined")
	_pump(func() -> bool: return false, 10)
	assert_false(hn._clients.values()[0]["has_camera"], "no camera reported before VIEW sets one")
	# Leaving and hosting again on the same port right away must work.
	hn.leave()
	assert_eq(hn.host("Host", {"port": port, "upnp": false, "lan": false}), OK, "rehost on the same port")
	# Rehosting at once cuts the goodbye short: the client either hears "host
	# closed" or, if it lost the connection first, reconnects into the new world.
	var handled := func() -> bool:
		return _has_event(["Client", "disconnected", "NET_ERR_HOST_CLOSED"]) 				or (_has_event(["Client", "reconnected"]) and _synced(c))
	assert_true(_pump(handled), "client handled it: %s" % [events])
