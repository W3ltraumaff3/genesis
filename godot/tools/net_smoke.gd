extends SceneTree
## Two-or-more-process network smoke test (docs/specs/networking.md §11), run
## by tools/net_smoke.py. Every role is a separate headless Godot process:
##   godot --headless --path godot -s res://tools/net_smoke.gd -- <role> [--port=N] [--stop-file=PATH] [--player-key=HEX]
## Roles:
##   host            hosts a demo world (stub Game, 5 ticks/s), no UPnP/LAN; runs
##                   until --stop-file exists, then exits 0 only if it saw every
##                   expected client (players 2..4) and the reconnect kept its id.
##   join            joins, gets the world, places a structure, sees it replicated,
##                   and exits 0 after two checksums matched the host.
##   join-late       joins while the world runs and another client is in; two
##                   matching checksums.
##   join-reconnect  joins, drops its connection without telling the host,
##                   reconnects with its token (same player id) and exits 0 after
##                   a matching checksum afterwards.
##   join-badversion claims another protocol; exits 0 only if rejected with NET_ERR_VERSION.
##   server          like host, but as a dedicated server started from the same
##                   flags a real one uses (--server --port=N --name=... --mode=...),
##                   no local player.
##   host-wait       (--real) hosts a co-op own-town world that waits for players:
##                   checks the joiner's town is placed while the world stays at
##                   its start tick (07:00), presses Start 3 s later, pauses 20 ticks on; exits 0 at
##                   --stop-file if all of that held and the paused world kept still.
##   join-wait       (--real) joins the waiting world: sees the waiting state and
##                   its own town at the start tick, then the start, then "paused by" the
##                   host, and exits 0 when its own speed request is refused.
## --real (all roles): use the real Game autoload and simulation (SimSetup
## world, people walking, place_blueprint planned with SimSetup.find_spot on the
## client's replica) instead of the stub Game and demo world.
## host/server take --expect=2,3,4 (player ids that must join) and
## --returning=4 (player that must come back with the same id).

const DEFAULT_PORT := 24913
const TIMEOUT_S := 45.0
const TICK_S := 0.2

var role := ""
var port := DEFAULT_PORT
var stop_file := ""
var net: Node
var game: Node
var real := false
var planned := {}                     # real mode: the blueprint we asked for
var elapsed := 0.0
var tick_left := 0.0
var done := false
var errors: Array[String] = []

# client state
var welcomed := false
var player_id := 0
var checks_ok := 0
var checks_bad := 0
var command_rid := -1
var placed_id := 0
var placed_seen := false
var dropped := false
var reconnected_ok := false
var checks_after_reconnect := 0
var first_hash := ""
var wait_phase := 0

# host-wait state
var wait_join_at := -1.0
var wait_town_ok := false
var wait_started := false
var wait_paused_tick := -1

# host state
var joined_players: Dictionary = {}   # player id -> times joined
var lost_players: Dictionary = {}
var expect: Array[int] = [2, 3, 4]
var returning := 4


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	role = args[0] if args.size() > 0 else ""
	for a in args:
		if a.begins_with("--port=") and a.get_slice("=", 1).is_valid_int():
			port = int(a.get_slice("=", 1))
		elif a.begins_with("--stop-file="):
			stop_file = a.get_slice("=", 1)
		elif a.begins_with("--expect="):
			expect.clear()
			for v in a.get_slice("=", 1).split(",", false):
				expect.append(int(v))
		elif a.begins_with("--returning="):
			returning = int(a.get_slice("=", 1))
		elif a == "--real":
			real = true
	call_deferred("_start")


func _start() -> void:
	var save := root.get_node_or_null("Save")
	if save != null:
		save.set("persist", false)
	net = root.get_node_or_null("Net")
	if net == null:
		net = load("res://src/autoload/net.gd").new()
		net.name = "Net"
		root.add_child(net)
	net.persist = false
	var key := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--player-key="):
			key = a.get_slice("=", 1)
	if key == "":
		key = ("smoke-%s-%d" % [role, OS.get_process_id()]).md5_text()
	net.player_key = key
	if real:
		game = root.get_node_or_null("Game")
		if game == null:
			game = (load("res://src/autoload/game.gd") as GDScript).new()
			game.name = "Game"
			root.add_child(game)
	else:
		game = NetStubGame.new()
		game.name = "SmokeGame"
		root.add_child(game)
	net.game_override = game
	match role:
		"host", "server", "host-wait":
			if role == "host-wait":
				if not real:
					_finish(1, "host-wait needs --real")
					return
				# Own town per player; nothing ticks until Start.
				game.call("start_new_world", 192, 4343, "coop", [{"id": 1, "name": "SmokeHost"}], "wagon", "", "normal", true)
				game.call("begin_waiting")
			elif not real:
				game.call("start_world", NetDemoWorld.make(96, 2, 40, 40, 7))
			elif role == "host":
				game.call("start_new_world", 192, 4242, "coop", [{"id": 1, "name": "SmokeHost"}], "wagon")
			var err: Error
			if role == "host" or role == "host-wait":
				err = net.host("SmokeHost", {"port": port, "upnp": false, "lan": false, "mode": "coop"})
			else:
				var opts: Dictionary = net.parse_server_args(OS.get_cmdline_user_args())
				err = net.start_dedicated(opts)   # real mode: Game.host_world(opts) creates the world
				if err == OK and (not net.dedicated or net.local_player_id() != 0 or net.server_name != "Smoke Server"
						or net.active_port != port):
					_finish(1, "dedicated flags not applied (%s)" % opts)
					return
			if err != OK:
				_finish(1, "hosting failed: %d" % err)
				return
			net.player_joined.connect(func(pid: int) -> void:
				joined_players[pid] = int(joined_players.get(pid, 0)) + 1
				print("[smoke host] player %d in (%s)" % [pid, net._session().player_name(pid)]))
			net.player_left.connect(func(pid: int, reason: String) -> void:
				lost_players[pid] = reason
				print("[smoke host] player %d out (%s)" % [pid, reason]))
			var gw0: Variant = game.get("world")
			print("[smoke host] listening on %d (%s game, %d people)" % [port, "real" if real else "stub",
					(gw0 as World).people.size() if gw0 is World else 0])
		"join", "join-late", "join-reconnect", "join-badversion", "join-wait":
			if role == "join-badversion":
				net.test_protocol = 999
			net.connected.connect(_on_connected)
			net.reconnected.connect(_on_reconnected)
			net.connection_failed.connect(_on_failed)
			net.disconnected.connect(func(reason: String) -> void: _finish(1, "disconnected: %s" % reason))
			net.checksum_checked.connect(_on_checksum)
			net.command_result.connect(_on_result)
			net.join("127.0.0.1", port, "Smoke-" + role)
		_:
			_finish(1, "usage: -- host|server|join|join-late|join-reconnect|join-badversion [--port=N] [--stop-file=PATH]")


func _process(delta: float) -> bool:
	if done:
		return false
	elapsed += delta
	if role == "host" or role == "server" or role == "host-wait":
		if role == "host-wait":
			_host_wait_tick()
		_host_tick(delta)
		return false
	if elapsed > TIMEOUT_S:
		_finish(1, "timeout (welcomed %s, checks ok %d bad %d, placed %s, dropped %s, reconnected %s, errors %s)"
				% [welcomed, checks_ok, checks_bad, placed_seen, dropped, reconnected_ok, errors])
		return false
	if not welcomed or net.replica.world == null:
		return false
	match role:
		"join":
			if command_rid < 0:
				var cmd := _make_command()
				if not cmd.is_empty():
					command_rid = net.submit_command(cmd)
			if not placed_seen and _placed_visible():
				placed_seen = true
				print("[smoke join] structure %d replicated" % placed_id)
			if placed_seen and checks_ok >= 2:
				_finish(0 if errors.is_empty() and checks_bad == 0 else 1,
						"world received, command applied, %d checksums matched, errors %s" % [checks_ok, errors])
		"join-late":
			if checks_ok >= 2:
				_finish(0 if errors.is_empty() and checks_bad == 0 else 1,
						"joined mid-game at tick %d, %d checksums matched" % [net.replica.world.tick, checks_ok])
		"join-reconnect":
			if not dropped and checks_ok >= 1:
				dropped = true
				print("[smoke join-reconnect] dropping the connection as player %d" % player_id)
				net.debug_drop_connection()
				if not net.is_reconnecting():
					_finish(1, "not reconnecting after the drop")
			if reconnected_ok and checks_after_reconnect >= 1:
				_finish(0 if errors.is_empty() and checks_bad == 0 else 1,
						"reconnected as player %d, checksum matched afterwards, errors %s" % [player_id, errors])
		"join-wait":
			_join_wait_tick()
	return false


## join-wait: waiting with our own town at the start tick -> started -> paused by the
## host -> our speed request refused (_on_result finishes).
func _join_wait_tick() -> void:
	var rw: World = net.replica.world
	match wait_phase:
		0:
			if bool(game.get("waiting")) and rw.tick == SimSetup.new_world_tick() and SimSetup.home_town_id(rw, player_id) != 0:
				wait_phase = 1
				print("[smoke join-wait] waiting for players at the start tick, my town %s is there" %
						(rw.towns[SimSetup.home_town_id(rw, player_id)] as Town).name)
		1:
			if not bool(game.get("waiting")) and rw.tick > SimSetup.new_world_tick():
				wait_phase = 2
				print("[smoke join-wait] the host started the world (tick %d)" % rw.tick)
		2:
			if int(game.get("speed")) == 0 and int(game.get("paused_by")) == 1:
				wait_phase = 3
				print("[smoke join-wait] paused by %s at tick %d; asking for 5x" % [net._session().player_name(1), rw.tick])
				command_rid = net.submit_command({"type": "set_speed", "speed": 5})


## host-wait: the joiner's start while waiting, Start after 3 s, pause 20 ticks on.
func _host_wait_tick() -> void:
	var w: World = game.get("world")
	if w == null:
		return
	if joined_players.has(2) and wait_join_at < 0.0:
		wait_join_at = elapsed
		wait_town_ok = w.tick == SimSetup.start_tick(w) and bool(game.get("waiting")) and SimSetup.home_town_id(w, 2) != 0
		print("[smoke host-wait] player 2 in while waiting: tick %d, town %d" % [w.tick, SimSetup.home_town_id(w, 2)])
	if not wait_started and wait_join_at >= 0.0 and elapsed - wait_join_at > 3.0:
		if w.tick != SimSetup.start_tick(w):
			errors.append("ticked while waiting (%d)" % w.tick)
		wait_started = true
		game.call("start_play", 1)
		print("[smoke host-wait] Start pressed with %d players" % net._session().connected_ids().size())
	if wait_started and wait_paused_tick < 0 and w.tick >= SimSetup.start_tick(w) + 20:
		game.call("set_speed", 0, 1)
		wait_paused_tick = w.tick
		print("[smoke host-wait] paused at tick %d" % w.tick)


## The command the join role sends: a blueprint at a free spot (real) or the stub's "place".
func _make_command() -> Dictionary:
	if not real:
		return {"type": "place", "tile": Vector2i(20, 21), "structure": "chapel"}
	var w: World = net.replica.world
	if w.towns.is_empty():
		return {}
	var town: Town = w.towns[World.sorted_ids(w.towns)[0]]
	for b in ["cottage", "well", "shrine", "stockpile", "farm_field"]:
		var spot := SimSetup.find_spot(w, town, b, town.center, town.radius)
		if bool(spot.get("ok", false)):
			planned = {"type": "place_blueprint", "building": b, "tile": spot["tile"], "rotation": spot["rotation"],
					"town": town.id}
			return planned
	errors.append("no free spot for a blueprint")
	return {}


func _placed_visible() -> bool:
	var w: World = net.replica.world
	if not real:
		return placed_id != 0 and w.structures.has(placed_id)
	if planned.is_empty() or command_rid < 0:
		return false
	for sid in w.structures:
		var st: Structure = w.structures[sid]
		if st.owner_player == player_id and st.type == str(planned["building"]) and st.tile == planned["tile"]:
			placed_id = int(sid)
			return true
	return false


func _host_tick(delta: float) -> void:
	tick_left -= delta
	while tick_left <= 0.0:
		tick_left += TICK_S
		if not real:
			game.call("step")   # the real Game ticks itself in _process
	if elapsed > 600.0:
		_finish(1, "host timeout")
		return
	if stop_file != "" and FileAccess.file_exists(stop_file):
		var ok := true
		var notes: Array[String] = []
		for pid in expect:
			if not joined_players.has(pid):
				ok = false
				notes.append("player %d never joined" % pid)
		if returning != 0 and int(joined_players.get(returning, 0)) < 2:
			ok = false
			notes.append("player %d did not come back with the same id" % returning)
		var want := expect.size() + (1 if role == "host" or role == "host-wait" else 0)
		var s: Node = net._session()
		if s.players.size() != want:
			ok = false
			notes.append("expected %d players in the session, got %d (a reconnect made a new god?)"
					% [want, s.players.size()])
		var gw: Variant = game.get("world")
		if not (gw is World):
			ok = false
			notes.append("no world")
		if role == "host-wait":
			if not wait_town_ok:
				ok = false
				notes.append("the joiner's town was not there while waiting")
			if not wait_started or wait_paused_tick < 0:
				ok = false
				notes.append("never started (%s) or paused (%d)" % [wait_started, wait_paused_tick])
			elif gw is World and (gw as World).tick != wait_paused_tick:
				ok = false
				notes.append("ticked while paused (%d -> %d)" % [wait_paused_tick, (gw as World).tick])
			if not errors.is_empty():
				ok = false
				notes.append(str(errors))
		_finish(0 if ok else 1, "stop requested at tick %d (%d people), joins %s, leaves %s %s"
				% [(gw as World).tick if gw is World else -1, (gw as World).people.size() if gw is World else 0,
				joined_players, lost_players, notes])


func _on_connected() -> void:
	welcomed = true
	player_id = net.local_player_id()
	print("[smoke %s] joined as player %d" % [role, player_id])
	if role == "join-badversion":
		_finish(1, "a wrong protocol was accepted")


func _on_reconnected() -> void:
	if net.local_player_id() != player_id:
		errors.append("player id changed on reconnect: %d -> %d" % [player_id, net.local_player_id()])
	reconnected_ok = true
	checks_after_reconnect = 0
	print("[smoke join-reconnect] reconnected as player %d" % net.local_player_id())


func _on_failed(reason: String) -> void:
	if role == "join-badversion":
		_finish(0 if reason == "NET_ERR_VERSION" else 1, "rejected with %s (%s)" % [reason, net.reason_text(reason)])
	else:
		_finish(1, "connection failed: %s (%s)" % [reason, net.reason_text(reason)])


func _on_checksum(ok: bool, seq: int) -> void:
	if ok:
		checks_ok += 1
		if reconnected_ok:
			checks_after_reconnect += 1
		print("[smoke %s] checksum ok at seq %d (tick %d, hash %s)" % [role, seq, net.replica.world.tick,
				net.replica.state_hash().left(12)])
	else:
		checks_bad += 1
		errors.append("checksum mismatch at seq %d" % seq)


func _on_result(rid: int, res: Dictionary) -> void:
	if rid != command_rid:
		return
	if role == "join-wait":
		var refused := str(res.get("reason", "")) == "PERM_ADMIN"
		_finish(0 if refused and errors.is_empty() and checks_bad == 0 else 1,
				"speed request answered %s (waiting, own town, start and pause all seen)" % res)
		return
	if not res.get("ok", false):
		errors.append("command refused: %s" % res)
		return
	placed_id = int(res.get("id", 0))
	print("[smoke join] command ok (%s)" % (str(planned.get("building", "")) if real else "structure %d" % placed_id))


func _finish(code: int, msg: String) -> void:
	if done:
		return
	done = true
	print("[smoke %s] %s -> exit %d" % [role, msg, code])
	net.leave()
	await create_timer(0.5).timeout
	quit(code)
