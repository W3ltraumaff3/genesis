extends TestCase
## Net logic without sockets: handshake checks, LAN parsing, server args,
## reasons, solo command path (networking.md §2-§4, §7).

const AREAS := ["net"]
const NetScript := preload("res://src/autoload/net.gd")
const SessionScript := preload("res://src/autoload/session.gd")
const KEY := "0123456789abcdef0123456789abcdef"

var net: Node
var session: Node
var game: NetStubGame


func before_each() -> void:
	var root := (Engine.get_main_loop() as SceneTree).root
	session = SessionScript.new()
	game = NetStubGame.new()
	net = NetScript.new()
	net.name = "NetUnderTest"
	net.quiet = true
	net.persist = false
	net.player_key = "fedcba9876543210fedcba9876543210"
	net.session_override = session
	net.game_override = game
	root.add_child(net)


func after_each() -> void:
	net.leave()
	net.get_parent().remove_child(net)
	net.free()
	session.free()
	game.free()


func test_solo_is_host_with_one_player() -> void:
	net.start_solo("  Alice  ")
	assert_true(net.is_host(), "solo is host")
	assert_false(net.is_online(), "no socket")
	assert_true(net.multiplayer.is_server(), "offline peer acts as server")
	assert_eq(net.local_player_id(), 1, "player 1")
	assert_eq(session.mode, "solo")
	assert_eq(session.player_name(1), "Alice")
	assert_eq(session.role_of(1), "host")
	assert_eq(net.peer_for_player(1), 1, "host peer")


func test_solo_command_goes_through_game() -> void:
	net.start_solo("A")
	game.start_world(NetDemoWorld.make(16, 1, 2, 1))
	var got: Array = []
	net.command_result.connect(func(rid: int, res: Dictionary) -> void: got.append([rid, res]))
	var rid: int = net.submit_command({"type": "place", "tile": Vector2i(3, 4)})
	assert_eq(got.size(), 0, "result is deferred")
	net._emit_result(rid, net._execute_command(1, {"type": "place", "tile": Vector2i(5, 5)}))
	assert_eq(got.size(), 1, "result emitted")
	assert_true(got[0][1]["ok"], "applied")
	assert_eq(game.commands[0][0], 1, "with the local player id")
	assert_eq(net._execute_command(1, {"type": 5})["reason"], "NET_ERR_BAD_COMMAND", "type must be a string")
	assert_eq(net._execute_command(1, "nope")["reason"], "NET_ERR_BAD_COMMAND", "must be a dictionary")
	var big := {"type": "place", "pad": "x".repeat(NetScript.CMD_MAX_BYTES)}
	assert_eq(net._execute_command(1, big)["reason"], "NET_ERR_BAD_COMMAND", "size limit")
	net.game_override = Node.new()
	assert_eq(net._execute_command(1, {"type": "place"})["reason"], "NET_ERR_NO_GAME", "no Game")
	net.game_override.free()
	net.game_override = game


func test_offline_command_fails_cleanly() -> void:
	var got: Array = []
	net.command_result.connect(func(rid: int, res: Dictionary) -> void: got.append(res))
	net.submit_command({"type": "place"})
	assert_eq(got.size(), 0, "deferred")


func test_check_hello() -> void:
	net.start_solo("Host", "coop")
	var v: String = NetScript.game_version()
	var p: int = NetScript.PROTOCOL_VERSION
	assert_eq(net.check_hello(p, v, "Bob", KEY, "", "n"), "", "accepted")
	assert_eq(net.check_hello(p + 1, v, "Bob", KEY, "", "n"), "NET_ERR_VERSION", "protocol")
	assert_eq(net.check_hello(p, v + "x", "Bob", KEY, "", "n"), "NET_ERR_VERSION", "game version")
	assert_eq(net.check_hello("1", v, "Bob", KEY, "", "n"), "NET_ERR_VERSION", "protocol type")
	assert_eq(net.check_hello(p, v, "   ", KEY, "", "n"), "NET_ERR_NAME", "empty name")
	assert_eq(net.check_hello(p, v, 42, KEY, "", "n"), "NET_ERR_NAME", "name type")
	assert_eq(net.check_hello(p, v, "Bob", "xyz", "", "n"), "NET_ERR_KEY", "bad key")
	session.ban(KEY)
	assert_eq(net.check_hello(p, v, "Bob", KEY, "", "n"), "NET_ERR_BANNED", "banned")
	session.unban(KEY)


func test_password_proof() -> void:
	net.start_solo("Host", "coop")
	net._password = "s3cret"
	var v: String = NetScript.game_version()
	var p: int = NetScript.PROTOCOL_VERSION
	var nonce := "abcdef0123"
	var good: String = NetScript.password_proof(nonce, "s3cret")
	assert_eq(net.check_hello(p, v, "Bob", KEY, good, nonce), "", "right password")
	assert_eq(net.check_hello(p, v, "Bob", KEY, NetScript.password_proof(nonce, "wrong"), nonce),
			"NET_ERR_PASSWORD", "wrong password")
	assert_eq(net.check_hello(p, v, "Bob", KEY, "", nonce), "NET_ERR_PASSWORD", "missing password")
	assert_eq(net.check_hello(p, v, "Bob", KEY, good, "othernonce"), "NET_ERR_PASSWORD", "replayed proof")
	assert_false(good.contains("s3cret"), "password never sent in clear")


func test_full_world() -> void:
	net.start_solo("Host", "coop")
	net.max_players = 3
	var v: String = NetScript.game_version()
	var p: int = NetScript.PROTOCOL_VERSION
	net._player_peer[2] = 100
	assert_eq(net.check_hello(p, v, "C", KEY, "", "n"), "", "third player fits")
	net._player_peer[3] = 101
	assert_eq(net.check_hello(p, v, "D", KEY, "", "n"), "NET_ERR_FULL", "fourth doesn't")
	assert_eq(net.check_hello(p, v, "D", KEY, "", "n", true), "", "a returning connected player takes over")
	net._player_peer.clear()


func test_same_install_gets_a_derived_identity() -> void:
	net.start_solo("Host", "coop")
	var own: String = net.player_key
	var derived: String = net._effective_key(own)
	assert_true(derived != own and SessionScript.valid_key(derived), "derived key")
	assert_eq(net._effective_key(own), derived, "deterministic")
	assert_eq(net._effective_key(KEY), KEY, "other keys unchanged")


func test_lan_announcement_and_parse() -> void:
	net.start_solo("Host", "coop")
	net.server_name = "Anna|s World"
	var text: String = net.lan_announcement()
	assert_true(text.begins_with("GENESIS|%d|Anna/s World|" % NetScript.PROTOCOL_VERSION), text)
	var e := NetLan.parse(text, "10.0.0.2", NetScript.PROTOCOL_VERSION)
	assert_eq(e["name"], "Anna/s World")
	assert_eq(e["port"], NetScript.PORT)
	assert_eq(e["players"], 1)
	assert_eq(e["max_players"], 8)
	assert_eq(e["mode"], "coop")
	assert_eq(e["password"], false)
	assert_eq(e["world"], "", "no world name yet")
	net.world_name = "Willow|brook"
	assert_eq(NetLan.parse(net.lan_announcement(), "10.0.0.2", NetScript.PROTOCOL_VERSION)["world"], "Willow/brook",
			"world name announced")
	net.world_name = ""
	game.set("world_name", "From Game")
	assert_eq(NetLan.parse(net.lan_announcement(), "10.0.0.2", NetScript.PROTOCOL_VERSION)["world"], "From Game",
			"falls back to Game.world_name")


func test_lan_packets() -> void:
	var p: int = NetScript.PROTOCOL_VERSION
	var signals := [0]
	net.lan_games_changed.connect(func() -> void: signals[0] += 1)
	net.handle_lan_packet("GENESIS|%d|Bob|24713|2|8|coop|0|Valley" % p, "192.168.1.5", 10.0)
	net.handle_lan_packet("GENESIS|%d|Bob|24713|3|8|coop|0|Valley" % p, "192.168.1.5", 10.5)
	net.handle_lan_packet("GENESIS|%d|Eve|24800|1|4|rivals|1|Two Rivers" % p, "192.168.1.5", 10.5)
	net.handle_lan_packet("GENESIS|999|Old|24713|1|8|coop|0|W", "192.168.1.6", 10.5)
	net.handle_lan_packet("BRANDMAUER|%d|Other|24713|1" % p, "192.168.1.6", 10.5)
	net.handle_lan_packet("garbage", "192.168.1.7", 10.5)
	net.handle_lan_packet("GENESIS|%d|X|notaport|1|8|coop|0|W" % p, "192.168.1.8", 10.5)
	net.handle_lan_packet("GENESIS|%d|X|24713|1|8|chaos|0|W" % p, "192.168.1.8", 10.5)
	net.handle_lan_packet("GENESIS|%d|X|70000|1|8|coop|0|W" % p, "192.168.1.8", 10.5)
	net.handle_lan_packet("GENESIS|%d|X|24713|1|8|coop|0|W" % p, "", 10.5)
	assert_eq(net.lan_games.size(), 2, "dedup by ip:port, other protocols and bad packets ignored")
	assert_eq(net.lan_games[0]["name"], "Bob", "sorted by name")
	assert_eq(net.lan_games[0]["players"], 3, "updated player count")
	assert_eq(net.lan_games[1]["password"], true, "lock flag")
	assert_eq(net.lan_games[1]["mode"], "rivals", "mode")
	assert_eq(net.lan_games[0]["world"], "Valley", "world name")
	assert_eq(net.lan_games[1]["world"], "Two Rivers", "world name 2")
	net.handle_lan_packet("GENESIS|%d|Old|24713|1|8|coop|0" % p, "192.168.1.9", 13.0)
	assert_eq(net.lan_games.size(), 2, "the old 8-field format is ignored")
	assert_eq(signals[0], 3, "changed on add/update only")
	net.handle_lan_packet("GENESIS|%d|Eve|24800|1|4|rivals|1|Two Rivers" % p, "192.168.1.5", 13.0)
	net.expire_lan_games(15.0)
	assert_eq(net.lan_games.size(), 1, "Bob expired, Eve refreshed")
	assert_eq(net.lan_games[0]["name"], "Eve")


func test_server_args() -> void:
	var o: Dictionary = NetScript.parse_server_args(PackedStringArray(["--server", "--port=25000", "--name=My|Server",
			"--password=pw", "--mode=rivals", "--world=valley1", "--max-players=4", "--no-upnp", "--no-lan"]))
	assert_eq(o["port"], 25000)
	assert_eq(o["name"], "My/Server")
	assert_eq(o["password"], "pw")
	assert_eq(o["mode"], "rivals")
	assert_eq(o["world"], "valley1")
	assert_eq(o["max_players"], 4)
	assert_eq(o["upnp"], false)
	assert_eq(o["lan"], false)
	var bad: Dictionary = NetScript.parse_server_args(PackedStringArray(["--port=99999", "--mode=solo",
			"--max-players=50", "--world=../x/y", "--name=   "]))
	assert_eq(bad["port"], NetScript.PORT, "bad port")
	assert_eq(bad["mode"], "coop", "solo is not a server mode")
	assert_eq(bad["max_players"], 8, "clamped")
	assert_eq(bad["world"], "server", "unsafe world name")
	assert_eq(bad["name"], "GENESIS server", "empty name")


func test_parse_address() -> void:
	assert_eq(NetScript.parse_address("192.168.0.5"), {"ip": "192.168.0.5", "port": NetScript.PORT})
	assert_eq(NetScript.parse_address(" example.org:25000 "), {"ip": "example.org", "port": 25000})
	assert_eq(NetScript.parse_address("[::1]:24800"), {"ip": "::1", "port": 24800})
	assert_eq(NetScript.parse_address("[fe80::1]"), {"ip": "fe80::1", "port": NetScript.PORT})
	assert_true(NetScript.parse_address("").is_empty())
	assert_true(NetScript.parse_address("host:abc").is_empty())
	assert_true(NetScript.parse_address("host:0").is_empty())
	assert_true(NetScript.parse_address("a b:1").is_empty())


func test_reason_texts() -> void:
	for r in ["NET_ERR_VERSION", "NET_ERR_PASSWORD", "NET_ERR_FULL", "NET_ERR_TIMEOUT", "NET_ERR_CONNECT",
			"NET_ERR_LOST", "NET_ERR_HOST_CLOSED", "NET_ERR_KICKED", "PERM_BUILD"]:
		var t: String = NetScript.reason_text(r)
		assert_true(t != "" and not t.contains("NET_ERR"), "%s has a text" % r)
	assert_true(NetScript.reason_text("WHATEVER").contains("WHATEVER"), "unknown reasons stay visible")


func test_join_without_name_fails() -> void:
	var got: Array = []
	net.connection_failed.connect(func(r: String) -> void: got.append(r))
	net.join("127.0.0.1", 24999, "   ")
	net._emit_failed_later(net._session_serial, "NET_ERR_NAME")
	assert_eq(got, ["NET_ERR_NAME"], "readable reason")


func test_leave_resets() -> void:
	net.start_solo("A")
	var ended: Array = []
	net.session_ended.connect(func(r: String) -> void: ended.append(r))
	net.leave()
	assert_false(net.is_host(), "no mode after leave")
	assert_eq(net.local_player_id(), 0, "no player")
	assert_eq(ended, ["left"], "session_ended")
	assert_eq(session.connected_ids(), [], "players marked disconnected")


func test_plain_strips_objects() -> void:
	var n := Node.new()
	var res: Dictionary = NetScript.plain({"ok": true, "node": n, "list": [1, n, {"x": n}], "id": 4})
	assert_eq(res, {"ok": true, "node": null, "list": [1, null, {"x": null}], "id": 4})
	n.free()


func test_local_player_uses_the_shell_colour() -> void:
	var idx: int = NetScript.preferred_color()
	net.start_solo("A")
	if idx >= 0 and idx < SessionScript.COLORS.size():
		assert_eq(session.player_color(1), SessionScript.COLORS[idx], "ShellPrefs player colour")
	else:
		assert_eq(session.player_color(1), SessionScript.COLORS[0], "first free colour without a preference")
