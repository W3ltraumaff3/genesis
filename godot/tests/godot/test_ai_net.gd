extends TestCase
## Client chat through the host: Ai on a client routes dialogue and settler
## stories via Net (RPC pair _rpc_ai_request / _rpc_ai_result) to the host's
## Ai and scheduler. Host and client in one process over real ENet, like
## test_net_loopback.gd (docs/specs/ai.md §2, networking.md §7a).

const AREAS := ["ai", "net"]
const NetScript := preload("res://src/autoload/net.gd")
const SessionScript := preload("res://src/autoload/session.gd")
const AiScript := preload("res://src/autoload/ai.gd")


class FakeClock extends RefCounted:
	var ms: int = 1_000_000

	func now() -> int:
		return ms


var tree: SceneTree
var clock := 1000.0
var ai_clock: FakeClock
var sides: Array[Dictionary] = []
var port := 0
var host: Dictionary


func before_each() -> void:
	tree = Engine.get_main_loop() as SceneTree
	port = 31000 + randi() % 20000
	sides = []
	ai_clock = FakeClock.new()
	host = _side("Host", "11111111111111111111111111111111")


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
	root.name = "AiLoop%s%d" % [label, sides.size()]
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
	var ai: Node = AiScript.new()
	ai.name = "Ai"
	ai.clock = ai_clock.now
	ai.net_override = net
	root.add_child(ai)
	net.ai_override = ai
	var s := {"root": root, "mp": mp, "net": net, "session": session, "game": game, "ai": ai, "label": label}
	sides.append(s)
	return s


func _pump(cond: Callable, max_iter: int = 400) -> bool:
	for i in max_iter:
		clock += 0.05
		for s in sides:
			var net: Node = s["net"]
			net.clock_override = clock
			(s["mp"] as SceneMultiplayer).poll()
			net.poll(0.05)
		if cond.call():
			return true
		OS.delay_msec(2)
	return false


func _start(reply := "{\"reply\":\"The host's model says hello.\"}") -> Dictionary:
	var w := NetDemoWorld.make(48, 1, 30, 20, 3)
	(host["game"] as NetStubGame).start_world(w)
	assert_eq((host["net"] as Node).host("Host", {"port": port, "upnp": false, "lan": false, "mode": "coop"}), OK)
	(host["ai"] as Node).configure({"provider": "mock", "allow_background_headless": true, "mock": {"response": reply}})
	var c := _side("Client", "22222222222222222222222222222222")
	(c["ai"] as Node).configure({"provider": "mock", "mock": {"response": "{\"reply\":\"CLIENT MODEL MUST NOT BE USED\"}"}})
	(c["net"] as Node).join("127.0.0.1", port, "Client", "")
	var cn: Node = c["net"]
	assert_true(_pump(func() -> bool: return cn.mode == NetScript.Mode.CLIENT and cn.replica.world != null), "client joined")
	return c


func _person(w: World) -> int:
	var ids := w.people.keys()
	ids.sort()
	return int(ids[0])


func test_client_chat_is_answered_by_the_host_model() -> void:
	var c := _start()
	var cai: Node = c["ai"]
	var hai: Node = host["ai"]
	assert_false(cai.is_host(), "a connected client is not the host")
	var w: World = (c["net"] as Node).replica.world
	var pid := _person(w)
	var t: AiTicket = cai.dialogue(w, pid, "How is the harvest?", 999)
	assert_false(t.done, "waits for the host")
	assert_true(_pump(func() -> bool: return t.done), "answer arrived")
	assert_eq(t.source, "ai")
	assert_eq(t.text, "The host's model says hello.")
	var req: Dictionary = (hai.scheduler.provider as AiMockProvider).last_request
	var client_player: int = (c["net"] as Node).local_player_id()
	assert_eq(req["player_id"], client_player, "fair share uses the Session id, not the client's claim (999)")
	assert_true(str(req["prompt"]).contains("How is the harvest?"))
	assert_eq((cai.scheduler.provider as AiMockProvider).calls, 0, "client never touches a model")


func test_host_fallback_text_reaches_the_client() -> void:
	var c := _start("not json")
	var cai: Node = c["ai"]
	var w: World = (c["net"] as Node).replica.world
	var t: AiTicket = cai.dialogue(w, _person(w), "Hello", 1)
	assert_true(_pump(func() -> bool: return t.done))
	assert_eq(t.source, "fallback")
	assert_true(t.text.length() > 5, "the host's fallback line")


func test_unknown_person_and_bad_kind_fall_back_locally() -> void:
	var c := _start()
	var cai: Node = c["ai"]
	var w: World = (c["net"] as Node).replica.world
	var t: AiTicket = cai.dialogue(w, 987654, "Hello", 1)
	assert_true(_pump(func() -> bool: return t.done))
	assert_eq(t.source, "fallback")
	assert_eq(t.error, "Unknown person.")
	var got := {}
	(c["net"] as Node).ai_result.connect(func(rid: int, res: Dictionary) -> void: got[rid] = res)
	var rid: int = (c["net"] as Node).request_ai("run_shell", {"cmd": "rm -rf /"})
	assert_true(_pump(func() -> bool: return got.has(rid)))
	assert_false(got[rid]["ok"])
	assert_eq(got[rid]["error"], "AI_BAD_REQUEST")


func test_rate_limit_answers_with_fallback() -> void:
	var c := _start()
	var cai: Node = c["ai"]
	var w: World = (c["net"] as Node).replica.world
	var tickets: Array[AiTicket] = []
	for i in 7:
		tickets.append(cai.dialogue(w, _person(w), "Question %d" % i, 1))
	assert_true(_pump(func() -> bool: return tickets.all(func(t: AiTicket) -> bool: return t.done)))
	var limited := tickets.filter(func(t: AiTicket) -> bool: return t.error == "NET_ERR_RATE")
	assert_true(limited.size() >= 2, "burst of 4, then rate limited")
	for t in limited:
		assert_eq(t.source, "fallback")
		assert_true(t.text.length() > 5)


func test_group_backstory_over_the_network() -> void:
	var c := _start("{\"text\":\"They came over the pass.\"}")
	var hw: World = (host["game"] as NetStubGame).world
	var town_id := int(hw.towns.keys()[0])
	var g := {"id": 4242, "town": town_id, "kind": "couple", "family_name": "Vogel", "backstory_seed": 7,
		"members": [{"first_name": "Marta", "sex": 0, "age": 30.0}, {"first_name": "Hagen", "sex": 1, "age": 31.0}]}
	hw.pending_settlers[town_id] = [g]
	var cai: Node = c["ai"]
	# Settler stories are off by default (ai.md §12.1, prayers only); the
	# remote path still works when ai_profiles.json switches them back on.
	var off: AiTicket = cai.group_backstory((c["net"] as Node).replica.world, town_id, g)
	assert_true(off.done and off.source == "fallback", "off by default: the seeded story at once, no host round trip")
	for ai_node: Node in [cai, host["ai"] as Node]:
		ai_node.background_purposes.append("group_backstory")
	var t: AiTicket = cai.group_backstory((c["net"] as Node).replica.world, town_id, g)
	assert_true(_pump(func() -> bool: return t.done))
	assert_eq(t.source, "ai")
	assert_eq(t.text, "They came over the pass.")
	var gone: AiTicket = cai.group_backstory((c["net"] as Node).replica.world, town_id, {"id": 1, "members": g["members"], "backstory_seed": 7})
	assert_true(_pump(func() -> bool: return gone.done))
	assert_eq(gone.source, "fallback", "host knows no such group: seeded fallback")
	assert_eq(gone.error, "Unknown settler group.")


func test_client_times_out_and_falls_back() -> void:
	var c := _start()
	(host["ai"] as Node).configure({"mock": {"hang": true}})
	var cai: Node = c["ai"]
	var w: World = (c["net"] as Node).replica.world
	var t: AiTicket = cai.dialogue(w, _person(w), "Hello?", 1)
	_pump(func() -> bool: return false, 20)
	assert_false(t.done)
	ai_clock.ms += AiScript.REMOTE_TIMEOUT_MS
	cai._process(0.016)
	assert_true(t.done)
	assert_eq(t.source, "fallback")
	assert_eq(t.error, "timeout")


func test_not_connected_client_gets_fallback_at_once() -> void:
	var lone: Dictionary = _side("Lone", "33333333333333333333333333333333")
	var ai: Node = lone["ai"]
	ai.host_override = 0
	var w := NetDemoWorld.make(48, 1, 30, 20, 3)
	var t: AiTicket = ai.dialogue(w, _person(w), "Hello", 1)
	assert_true(t.done)
	assert_eq(t.source, "fallback")
	assert_eq(t.error, "AI runs on the host.")
