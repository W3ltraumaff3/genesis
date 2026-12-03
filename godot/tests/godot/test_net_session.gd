extends TestCase
## Session: modes, roles, permissions, persistent identities (networking.md §6).

const AREAS := ["net"]
const SessionScript := preload("res://src/autoload/session.gd")
const KEY_A := "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
const KEY_B := "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
const KEY_C := "cccccccccccccccccccccccccccccccc"

var s: Node


func before_each() -> void:
	s = SessionScript.new()


func after_each() -> void:
	s.free()


func test_register_and_return_by_key() -> void:
	s.reset("coop")
	var a: int = s.register(KEY_A, "Alice", "host")
	var b: int = s.register(KEY_B, "  Bob|x  ")
	assert_eq(a, 1, "first id")
	assert_eq(b, 2, "second id")
	assert_eq(s.player_name(b), "Bob/x", "name cleaned")
	assert_eq(s.role_of(a), "host")
	assert_eq(s.role_of(b), "builder")
	assert_true(s.player_color(a) != s.player_color(b), "distinct colours")
	s.set_connected(b, false)
	assert_eq(s.connected_ids(), [1], "Bob away")
	var again: int = s.register(KEY_B, "Bobby")
	assert_eq(again, b, "same god for the same key")
	assert_eq(s.player_name(b), "Bobby", "name updated")
	assert_eq(s.connected_ids(), [1, 2], "connected again")


func test_default_permissions_per_mode() -> void:
	# build, demolish, spend, powers, found
	var cases := {
		["solo", "host"]: [true, true, true, true, true],
		["coop", "host"]: [true, true, true, true, true],
		["coop", "builder"]: [true, false, true, true, false],
		["rivals", "builder"]: [true, true, true, true, true],
		["coop", "visitor"]: [false, false, false, false, false],
		["rivals", "visitor"]: [false, false, false, false, false],
	}
	for k in cases:
		var p: Dictionary = SessionScript.default_perms(k[0], k[1])
		var want: Array = cases[k]
		for i in SessionScript.PERMS.size():
			assert_eq(p[SessionScript.PERMS[i]], want[i], "%s %s %s" % [k[0], k[1], SessionScript.PERMS[i]])


func test_command_permissions() -> void:
	s.reset("coop")
	var host: int = s.register(KEY_A, "Host", "host")
	var b: int = s.register(KEY_B, "Builder")
	var v: int = s.register(KEY_C, "Visitor", "visitor")
	var place := {"type": "place_structure", "structure": "cottage"}
	var demolish := {"type": "demolish", "id": 3}
	var power := {"type": "power", "power": "heal", "person": 5}
	var speed := {"type": "set_speed", "speed": 2}
	var chat := {"type": "chat", "text": "hi"}
	assert_eq(s.check_command(host, demolish), "", "host may demolish")
	assert_eq(s.check_command(host, speed), "", "host may set speed")
	assert_eq(s.check_command(b, place), "", "builder builds")
	assert_eq(s.check_command(b, demolish), "PERM_DEMOLISH", "coop builder may not demolish")
	assert_eq(s.check_command(b, power), "", "builder powers")
	assert_eq(s.check_command(b, speed), "PERM_ADMIN", "speed is host only")
	assert_eq(s.check_command(v, place), "PERM_BUILD", "visitor can't build")
	assert_eq(s.check_command(v, power), "PERM_POWERS", "visitor no powers")
	assert_eq(s.check_command(v, chat), "", "unknown types need no permission")
	assert_eq(s.check_command(99, chat), "NET_ERR_NO_PLAYER", "unknown player")
	assert_true(s.set_permission(b, "demolish", true), "host grants demolish")
	assert_eq(s.check_command(b, demolish), "", "now allowed")
	assert_false(s.set_permission(host, "build", false), "host perms fixed")
	assert_false(s.set_permission(b, "fly", true), "unknown perm")
	assert_true(s.set_role(b, "visitor"), "demote")
	assert_eq(s.check_command(b, place), "PERM_BUILD", "visitor now")


func test_permission_prefix_rules() -> void:
	assert_eq(SessionScript.permission_for({"type": "place_road"}), "build")
	assert_eq(SessionScript.permission_for({"type": "build_house"}), "build")
	assert_eq(SessionScript.permission_for({"type": "demolish_all"}), "demolish")
	assert_eq(SessionScript.permission_for({"type": "power_bless_field"}), "powers")
	assert_eq(SessionScript.permission_for({"type": "miracle_rain"}), "powers")
	assert_eq(SessionScript.permission_for({"type": "trade_goods"}), "spend")
	assert_eq(SessionScript.permission_for({"type": "inspect"}), "")
	assert_eq(SessionScript.permission_for({}), "")


func test_rivals_caps_gods() -> void:
	s.reset("rivals")
	var keys := ["1111111111111111", "2222222222222222", "3333333333333333", "4444444444444444", "5555555555555555"]
	var ids: Array = []
	for k in keys:
		ids.append(s.register(k, "God"))
	for i in 4:
		assert_eq(s.role_of(ids[i]), "builder", "god %d" % i)
	assert_eq(s.role_of(ids[4]), "visitor", "fifth is a visitor")
	assert_eq(s.check_command(ids[0], {"type": "demolish"}), "", "rival gods demolish (own, SIM checks)")


func test_mode_change_resets_defaults() -> void:
	s.reset("coop")
	var b: int = s.register(KEY_B, "B")
	assert_false(s.can(b, "demolish"), "coop")
	s.set_mode("rivals")
	assert_true(s.can(b, "demolish"), "rivals")
	s.set_mode("nonsense")
	assert_eq(s.mode, "rivals", "invalid mode ignored")


func test_export_import_keeps_gods() -> void:
	s.reset("coop")
	var a: int = s.register(KEY_A, "Alice", "host")
	var b: int = s.register(KEY_B, "Bob")
	s.set_permission(b, "demolish", true)
	s.data(b)["faith_color"] = "gold"
	s.ban(KEY_C)
	var saved: Dictionary = s.export_state()
	assert_eq(JSON.parse_string(JSON.stringify(saved)) is Dictionary, true, "JSON-safe")
	var t: Node = SessionScript.new()
	assert_true(t.import_state(JSON.parse_string(JSON.stringify(saved))), "imports from JSON")
	assert_eq(t.mode, "coop")
	assert_eq(t.connected_ids(), [], "everyone starts disconnected")
	assert_eq(t.register(KEY_B, "Bob"), b, "Bob keeps his id")
	assert_true(t.can(b, "demolish"), "and his permissions")
	assert_eq(t.data(b)["faith_color"], "gold", "and his data")
	assert_eq(t.player_color(a), s.player_color(a), "colour kept")
	assert_true(t.is_banned(KEY_C), "bans kept")
	assert_eq(t.register("dddddddddddddddd", "New"), 3, "new ids continue")
	assert_false(t.import_state({"version": 99}), "unknown version refused")
	t.free()


func test_public_state_has_no_keys() -> void:
	s.reset("coop")
	s.register(KEY_A, "Alice", "host")
	var pub: Dictionary = s.public_state()
	assert_false(JSON.stringify(pub).contains(KEY_A), "key not exposed")
	var c: Node = SessionScript.new()
	c.apply_public_state(pub)
	assert_false(c.authoritative, "client copy")
	assert_eq(c.player_name(1), "Alice")
	assert_eq(c.player_color(1), s.player_color(1))
	assert_eq(c.role_of(1), "host")
	c.free()


func test_valid_key() -> void:
	assert_true(SessionScript.valid_key(KEY_A))
	assert_false(SessionScript.valid_key("short"))
	assert_false(SessionScript.valid_key("zzzzzzzzzzzzzzzzzzzz"))
	assert_false(SessionScript.valid_key(12345))


func test_sim_command_types() -> void:
	# The exact SIM command set (src/sim/commands.gd TYPES).
	assert_eq(SessionScript.permissions_for({"type": "found_town"}), ["build", "found"] as Array[String])
	for t in ["place_blueprint", "cancel_blueprint", "prioritize_blueprint", "assign_job"]:
		assert_eq(SessionScript.permission_for({"type": t}), "build", t)
	assert_eq(SessionScript.permission_for({"type": "demolish"}), "demolish")
	for t in SimCommands.TYPES:
		assert_true(SessionScript.permission_for({"type": t}) != "", "%s is mapped" % t)
	# Founding: coop builders only with the host's permission, rival gods always.
	s.reset("coop")
	var host: int = s.register(KEY_A, "Host", "host")
	var b: int = s.register(KEY_B, "B")
	var found := {"type": "found_town", "site": 1}
	assert_eq(s.check_command(host, found), "", "host founds")
	assert_eq(s.check_command(b, found), "PERM_FOUND", "coop builder may not found")
	assert_eq(s.check_command(b, {"type": "place_blueprint", "building": "cottage"}), "", "but builds")
	assert_eq(s.check_command(b, {"type": "assign_job", "person": 1}), "", "and assigns jobs")
	s.set_permission(b, "found", true)
	assert_eq(s.check_command(b, found), "", "granted")
	s.set_mode("rivals")
	var c: int = s.register(KEY_C, "C")
	assert_eq(s.check_command(c, found), "", "rival gods found towns")
	s.set_role(c, "visitor")
	assert_eq(s.check_command(c, found), "PERM_BUILD", "visitors don't")


func test_settlers_festival_auto_accept() -> void:
	assert_eq(SessionScript.permission_for({"type": "accept_settlers"}), "build")
	assert_eq(SessionScript.permission_for({"type": "decline_settlers"}), "build")
	assert_eq(SessionScript.permission_for({"type": "set_auto_accept"}), "player")
	assert_eq(SessionScript.permission_for({"type": "hold_festival"}), "spend")
	s.reset("coop")
	s.register(KEY_A, "Host", "host")
	var b: int = s.register(KEY_B, "B")
	var v: int = s.register(KEY_C, "V", "visitor")
	var accept := {"type": "accept_settlers", "town": 5, "group": 1}
	assert_eq(s.check_command(b, accept), "", "coop builders decide about settlers")
	assert_eq(s.check_command(v, accept), "PERM_BUILD", "visitors don't")
	assert_eq(s.check_command(b, {"type": "set_auto_accept", "enabled": true}), "", "own setting")
	assert_eq(s.check_command(v, {"type": "set_auto_accept", "enabled": true}), "PERM_PLAYER", "not for visitors")
	assert_eq(s.check_command(b, {"type": "hold_festival", "town": 5}), "", "spend allowed")
	s.set_permission(b, "spend", false)
	assert_eq(s.check_command(b, {"type": "hold_festival", "town": 5}), "PERM_SPEND", "spend revoked")
	# Rivals: only the town's founding god decides about its settlers.
	var w := World.new()
	var t1 := Town.new()
	t1.id = 5
	t1.founder_player = b
	w.towns[5] = t1
	s.set_mode("rivals")
	var d: int = s.register("dddddddddddddddd", "D")
	assert_eq(s.check_command(b, accept, w), "", "founder")
	assert_eq(s.check_command(d, accept, w), "PERM_TOWN", "another god")
	assert_eq(s.check_command(d, {"type": "decline_settlers", "town": 5, "group": 1}, w), "PERM_TOWN", "decline too")
	assert_eq(s.check_command(d, {"type": "accept_settlers", "town": 99, "group": 1}, w), "", "unknown town: SIM answers")


func test_preferred_colours() -> void:
	s.reset("coop")
	var a: int = s.register(KEY_A, "A", "host", 3)
	assert_eq(s.player_color(a), SessionScript.COLORS[3], "wish granted")
	var b: int = s.register(KEY_B, "B", "", 3)
	assert_true(s.player_color(b) != SessionScript.COLORS[3], "taken colours are not shared")
	assert_true(s.set_color(b, 5), "free colour")
	assert_eq(s.player_color(b), SessionScript.COLORS[5])
	assert_false(s.set_color(b, 3), "A's colour")
	assert_false(s.set_color(b, 99), "out of range")
	assert_true(s.set_color(a, 3), "own colour again is fine")
	var c: int = s.register(KEY_C, "C", "", -1)
	assert_true(s.player_color(c) != s.player_color(a) and s.player_color(c) != s.player_color(b), "auto colour")
