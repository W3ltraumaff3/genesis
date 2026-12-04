extends TestCase
## Ai autoload: host-only gate, configure, feature helpers with fallbacks,
## background gating, status (docs/specs/ai.md §2 and §6).

const AREAS := ["ai"]


class FakeClock extends RefCounted:
	var ms: int = 5_000_000

	func now() -> int:
		return ms


## An HTTP-like provider whose probe answers only when the test says so.
class SlowProbe extends AiMockProvider:
	var probes: Array[Callable] = []

	func discovery_url() -> String:
		return "http://test/api/tags"

	func probe(done: Callable, _timeout_s := PROBE_TIMEOUT_S) -> void:
		probes.append(done)

	func answer(ok: bool, error := "") -> void:
		var done: Callable = probes.pop_front()
		var none: Array[String] = []
		done.call({"ok": ok, "models": none, "error": error, "latency_ms": 5})


var ai: Node
var clock: FakeClock
var world: World
var mara: Person


func before_each() -> void:
	clock = FakeClock.new()
	ai = load("res://src/autoload/ai.gd").new()
	ai.clock = clock.now
	ai.host_override = 1
	(Engine.get_main_loop() as SceneTree).root.add_child(ai)
	ai.configure({"provider": "mock", "mock": {"response": "{\"reply\":\"The wheat is tall this year.\"}"}})
	world = World.new()
	var hh := Household.new()
	hh.id = world.new_id()
	hh.name = "Miller"
	world.households[hh.id] = hh
	mara = Person.new()
	mara.id = world.new_id()
	mara.first_name = "Mara"
	mara.family_name = "Miller"
	mara.household_id = hh.id
	mara.profession = "farmer"
	world.people[mara.id] = mara


func after_each() -> void:
	ai.free()


func test_defaults_are_player_first_ollama() -> void:
	var fresh: Node = load("res://src/autoload/ai.gd").new()
	fresh.configure({})
	assert_eq(fresh.settings["provider"], "ollama")
	assert_eq(fresh.settings["model"], "qwen3.5:9b-q4_K_M")
	assert_eq(fresh.status()["profile"], "sameMachinePlayerFirst")
	assert_eq(fresh.status()["provider"], "ollama")
	assert_eq(fresh.status()["queue_depth"], 0, "configuring starts nothing")
	fresh.free()


func test_dialogue_uses_the_model_answer() -> void:
	var t: AiTicket = ai.dialogue(world, mara.id, "How is the harvest?", 1)
	assert_true(t.done)
	assert_true(t.ok)
	assert_eq(t.source, "ai")
	assert_eq(t.text, "The wheat is tall this year.")
	var mock: AiMockProvider = ai.scheduler.provider
	assert_eq(mock.last_request["purpose"], "dialogue")
	assert_eq(mock.last_request["priority"], 0)
	assert_eq(mock.last_request["player_id"], 1)
	assert_eq(mock.last_request["json_schema"], AiPrompts.text_schema("reply"))


func test_dialogue_falls_back_on_bad_output() -> void:
	ai.configure({"mock": {"malformed": true}})
	var t: AiTicket = ai.dialogue(world, mara.id, "What is your job?", 1)
	assert_true(t.done and t.ok)
	assert_eq(t.source, "fallback")
	assert_eq(t.text, AiPrompts.dialogue_fallback(world, mara.id, "What is your job?"))
	assert_eq(t.error, "The answer was not usable.")


func test_dialogue_falls_back_on_provider_failure_and_open_circuit() -> void:
	ai.configure({"mock": {"fail": true}})
	var first: AiTicket = ai.dialogue(world, mara.id, "Hello", 1)
	assert_eq(first.source, "fallback")
	assert_eq(first.error, "mock failure")
	var second: AiTicket = ai.dialogue(world, mara.id, "Hello again", 1)
	assert_eq(second.source, "fallback")
	assert_eq(second.error, "circuit-open", "fails fast instead of waiting")
	assert_true(second.text.length() > 0)


func test_async_dialogue_completes_from_process() -> void:
	ai.configure({"mock": {"latency_ms": 1500, "response": "{\"reply\":\"Give me a moment.\"}"}})
	var t: AiTicket = ai.dialogue(world, mara.id, "Hello", 1)
	var got := {}
	t.completed.connect(func(ok: bool, text: String, _e: String) -> void:
		got["ok"] = ok
		got["text"] = text)
	assert_false(t.done)
	assert_eq(ai.status()["in_flight_purpose"], "dialogue")
	clock.ms += 1500
	ai._process(0.016)
	assert_true(t.done)
	assert_eq(got.get("text"), "Give me a moment.")
	assert_eq(t.source, "ai")


func test_disabled_ai_still_answers_with_fallbacks() -> void:
	ai.configure({"provider": "disabled"})
	var d: AiTicket = ai.dialogue(world, mara.id, "Hello", 1)
	assert_true(d.done and d.ok)
	assert_eq(d.source, "fallback")
	var b: AiTicket = ai.backstory(world, mara.id)
	assert_true(b.done and b.ok and b.text.begins_with("Mara"))
	var p: AiTicket = ai.petition(world, mara.id, "hunger")
	assert_true(p.ok and p.text.length() > 0)
	var c: AiTicket = ai.chronicle(world, 0, ["A quiet harvest"])
	assert_true(c.ok and c.text.contains("A quiet harvest"))
	assert_false(ai.status()["enabled"])


func test_clients_do_not_run_inference() -> void:
	ai.host_override = 0
	var t: AiTicket = ai.request("dialogue", 0, 2, "person:1", "s", "p")
	assert_false(t.accepted)
	assert_eq(t.error, "AI runs on the host.")
	assert_eq(ai.status(), {"role": "client", "enabled": false, "message": "AI runs on the host."})
	var d: AiTicket = ai.dialogue(world, mara.id, "Hello", 2)
	assert_eq(d.source, "fallback", "a client-side call still yields text")
	assert_eq(ai.scheduler.provider.calls, 0)


func test_background_is_gated_by_speed_and_headless() -> void:
	var headless := DisplayServer.get_name() == "headless"
	var b: AiTicket = ai.request("backstory", 1, 0, "person:1", "s", "p")
	if headless:
		assert_false(b.accepted)
		assert_true(b.error.contains("headless"))
	ai.configure({"allow_background_headless": true})
	ai.set_game_speed(10.0)
	var fast: AiTicket = ai.request("backstory", 1, 0, "person:2", "s", "p")
	assert_false(fast.accepted)
	assert_true(fast.error.contains("speed"))
	var player: AiTicket = ai.request("dialogue", 0, 1, "person:2", "s", "p")
	assert_true(player.accepted, "player requests ignore the speed gate")
	ai.set_game_speed(1.0)
	var ok: AiTicket = ai.request("petition", 1, 0, "person:3", "s", "p")
	assert_true(ok.accepted)
	var off: AiTicket = ai.request("backstory", 1, 0, "person:4", "s", "p")
	assert_false(off.accepted, "background AI is for prayers only (ai.md §12.1)")
	assert_true(off.error.contains("prayers only"), off.error)
	assert_eq(ai.status()["background_blocked"], null)


func test_pause_resume_and_cancel() -> void:
	ai.pause()
	var t: AiTicket = ai.dialogue(world, mara.id, "Hello", 1)
	assert_false(t.done)
	assert_true(ai.status()["paused"])
	assert_eq(ai.cancel_queued(1), 1)
	assert_true(t.done and t.source == "fallback")
	var u: AiTicket = ai.dialogue(world, mara.id, "Hello", 1)
	ai.resume()
	assert_true(u.done and u.source == "ai")


func test_status_reports_role_and_profile() -> void:
	ai.configure({"profile": "sameMachineEco"})
	var s: Dictionary = ai.status()
	assert_eq(s["role"], "host")
	assert_eq(s["profile"], "sameMachineEco")
	assert_eq(s["max_starts_per_hour"], 12)
	assert_eq(s["provider"], "mock")


func test_list_models_from_the_provider() -> void:
	var models: Array[String] = []
	var box := {}
	ai.scheduler.provider.list_models(func(m: Array[String]) -> void: box["m"] = m)
	models.assign(box["m"])
	assert_eq(models, ["mock-model"] as Array[String])


func test_unknown_settings_keys_are_ignored() -> void:
	ai.configure({"evil": "x", "endpoint": "http://10.0.0.2:11434"})
	assert_false(ai.settings.has("evil"))
	assert_eq(ai.settings["endpoint"], "http://10.0.0.2:11434")


func test_two_players_can_ask_the_same_villager() -> void:
	ai.pause()
	var a: AiTicket = ai.dialogue(world, mara.id, "Hello", 1)
	var b: AiTicket = ai.dialogue(world, mara.id, "Hello", 2)
	var c: AiTicket = ai.dialogue(world, mara.id, "Another question", 1)
	var again: AiTicket = ai.dialogue(world, mara.id, "hello ", 1)
	assert_true(a.accepted and b.accepted and c.accepted)
	assert_eq(again.reason, "coalesced", "the same question repeated is coalesced")
	assert_eq(ai.status()["queue_depth"], 3)
	ai.resume()
	assert_true(a.done and b.done and c.done and again.done)
	assert_eq(again.text, a.text)
	assert_eq(a.source, "ai")


func test_unreachable_endpoint_falls_back_at_once_and_recovers() -> void:
	ai.configure({"mock": {"unreachable": true, "response": "{\"reply\":\"Back again.\"}"}})
	ai._process(0.016) # first probe
	var s: Dictionary = ai.status()
	assert_eq(s["reachable"], false)
	assert_eq(s["last_error"], AiProvider.UNREACHABLE)
	assert_false(s["healthy"])
	var t: AiTicket = ai.dialogue(world, mara.id, "Hello", 1)
	assert_true(t.done, "no waiting on a dead endpoint")
	assert_eq(t.source, "fallback")
	assert_eq(ai.scheduler.provider.calls, 0, "nothing was sent")
	(ai.scheduler.provider as AiMockProvider).unreachable = false
	clock.ms += 14_999
	ai._process(0.016)
	assert_eq(ai.status()["reachable"], false, "next probe only after 15 s")
	clock.ms += 1
	ai._process(0.016)
	assert_eq(ai.status()["reachable"], true)
	assert_true(ai.status()["healthy"], "circuit closed by the successful probe")
	var u: AiTicket = ai.dialogue(world, mara.id, "Hello again", 1)
	assert_eq(u.source, "ai")
	assert_eq(u.text, "Back again.")


func test_probe_backoff_doubles() -> void:
	ai.configure({"mock": {"unreachable": true}})
	ai._process(0.016)
	assert_eq(ai._next_probe_ms - clock.ms, 15_000)
	clock.ms += 15_000
	ai._process(0.016)
	assert_eq(ai._next_probe_ms - clock.ms, 30_000)
	clock.ms += 30_000
	ai._process(0.016)
	assert_eq(ai._next_probe_ms - clock.ms, 60_000)
	for i in 4:
		clock.ms = ai._next_probe_ms
		ai._process(0.016)
	assert_eq(ai._next_probe_ms - clock.ms, 120_000, "capped at 2 minutes")


func test_connection_loss_during_play_triggers_a_probe() -> void:
	ai._process(0.016)
	assert_eq(ai.status()["reachable"], true)
	ai.scheduler.mark_unavailable(AiProvider.UNREACHABLE, clock.ms + 60_000) # as if a request failed to connect
	(ai.scheduler.provider as AiMockProvider).unreachable = true
	ai._process(0.016)
	assert_eq(ai.status()["reachable"], false, "re-probed at once")


func test_check_connection_reports_models() -> void:
	var r: Dictionary = ai.check_connection()
	assert_true(r["ok"])
	assert_eq(r["models"], ["mock-model"] as Array[String])
	ai.configure({"provider": "disabled"})
	var d: Dictionary = ai.check_connection()
	assert_false(d["ok"])


func _slow() -> SlowProbe:
	var p := SlowProbe.new({"response": "{\"reply\":\"Here I am.\"}", "now": clock.now})
	ai.use_provider(p)
	return p


func test_new_endpoint_holds_starts_until_the_first_probe() -> void:
	var p := _slow()
	ai._process(0.016)
	var t: AiTicket = ai.dialogue(world, mara.id, "Hello", 1)
	assert_false(t.done)
	assert_eq(p.calls, 0, "nothing sent before the probe answers")
	assert_eq(ai.status()["blocked_reason"], "probing")
	p.answer(true)
	assert_true(t.done and t.source == "ai")


func test_dead_endpoint_during_first_probe_fails_waiting_chats_fast() -> void:
	var p := _slow()
	ai._process(0.016)
	var t: AiTicket = ai.dialogue(world, mara.id, "Hello", 1)
	p.answer(false, AiProvider.UNREACHABLE)
	assert_true(t.done)
	assert_eq(t.source, "fallback")
	assert_eq(p.calls, 0)


func test_http_error_from_discovery_still_counts_as_reachable() -> void:
	var p := _slow()
	ai._process(0.016)
	p.answer(false, "Model server HTTP 404.")
	assert_eq(ai.status()["reachable"], true)
	assert_true(ai.status()["healthy"])


func test_superseded_connection_check_still_answers() -> void:
	var p := _slow()
	var box := {}
	ai._start_probe(func(r: Dictionary) -> void: box["first"] = r)
	ai._reset_probe()
	ai._start_probe(func(r: Dictionary) -> void: box["second"] = r)
	p.answer(true)
	p.answer(true)
	assert_true(box.has("first"), "older caller is not left hanging")
	assert_true(box.has("second"))
