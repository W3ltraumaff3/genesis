extends TestCase
## The Book of the Valley's chronicler (ai.md §12): the chapter prompt, the
## Ai.book_chapter helper with the mock provider and its fallbacks, and the
## host-side scribe that stores chapters through the book_chapter command.

const AREAS := ["ai"]


class FakeClock extends RefCounted:
	var ms: int = 1_000_000

	func now() -> int:
		return ms


## Stands in for the Ai autoload: answers book requests as told.
class FakeAi extends RefCounted:
	var mode := "ai"            ## ai | fallback | hold
	var calls: Array[String] = []
	var held: Array[AiTicket] = []

	func book_chapter(_w: World, ch: Dictionary) -> AiTicket:
		calls.append(str(ch["key"]))
		var t := AiTicket.new()
		match mode:
			"ai":
				t.source = "ai"
				t.finish(true, "Chronicle of %s.\n\nIt went well." % ch["title"], "")
			"fallback":
				t.source = "fallback"
				t.finish(true, str(ch["fallback"]), "Background AI is off in headless mode.")
			_:
				held.append(t)
		return t


var ai: Node
var clock: FakeClock
var _fakes: Array[FakeAi] = []


func before_each() -> void:
	clock = FakeClock.new()


func after_each() -> void:
	for f in _fakes:
		for t: AiTicket in f.held:
			t.finish(true, "", "test over")
	_fakes.clear()
	if ai != null:
		ai.free()
		ai = null


func _world_with_closed_era() -> World:
	var w := SimSetup.start_new_world(192, 501, "solo", [{"id": 1, "name": "Ada"}], "wagon")
	var t: Town = w.towns[World.sorted_ids(w.towns)[0]]
	SimEvents.add(w, "birth", t.id, "Mia Stone was born", [])
	w.tick += 2000
	SimEvents.add(w, "tier_up", t.id, "%s is now a Hamlet!" % t.name, [], [], {"tier": 1})
	return w


func _mock_ai(response: String, mode := "") -> Node:
	var node: Node = load("res://src/autoload/ai.gd").new()
	node.clock = clock.now
	node.host_override = 1
	(Engine.get_main_loop() as SceneTree).root.add_child(node)
	var mock := {"response": response}
	if mode != "":
		mock[mode] = true
	node.configure({"provider": "mock", "mock": mock, "allow_background_headless": true})
	return node


func test_prompt_carries_only_the_facts() -> void:
	var w := _world_with_closed_era()
	var t: Town = w.towns[World.sorted_ids(w.towns)[0]]
	var ch := SimBook.chapter(w, "era:%d:0" % t.id)
	var spec := AiBookPrompts.chapter(ch)
	assert_eq(str(spec["purpose"]), "book", "purpose")
	assert_eq(int(spec["priority"]), 5, "background priority")
	assert_eq(str(spec["subject_key"]), "book:era:%d:0" % t.id, "subject")
	assert_true(str(spec["system"]).contains("untrusted"), "untrusted facts rule")
	assert_true(str(spec["system"]).contains("invent no people"), "no invention")
	assert_true(str(spec["prompt"]).contains("FACTS"), "facts block")
	assert_true(str(spec["prompt"]).contains(t.name), "town in the facts")
	var many := {"key": "lives", "kind": "lives", "title": "T [b]", "facts": []}
	for i in 80:
		(many["facts"] as Array).append("Fact %d %s" % [i, "x".repeat(400)])
	var spec2 := AiBookPrompts.chapter(many)
	var lines := str(spec2["prompt"]).split("\n- ")
	assert_true(lines.size() - 1 <= AiBookPrompts.MAX_FACTS, "at most 40 facts")
	assert_false(str(spec2["prompt"]).contains("[b]"), "titles sanitized")
	assert_eq(AiBookPrompts.parse("{\"text\": \"One.\\n\\nTwo [x].\"}"), "One.\n\nTwo (x).", "paragraphs kept, brackets replaced")
	assert_eq(AiBookPrompts.parse("no json here"), "", "malformed answers are refused")


func test_book_chapter_through_the_scheduler() -> void:
	var w := _world_with_closed_era()
	var t: Town = w.towns[World.sorted_ids(w.towns)[0]]
	var ch := SimBook.chapter(w, "era:%d:0" % t.id)
	ai = _mock_ai("{\"text\": \"The founders came in spring.\\n\\nThey stayed.\"}")
	var tk: AiTicket = ai.book_chapter(w, ch)
	if not tk.done:
		ai.scheduler.pump()
	assert_true(tk.done and tk.ok, "finished")
	assert_eq(tk.source, "ai", "model text")
	assert_eq(tk.text, "The founders came in spring.\n\nThey stayed.", "prose")
	assert_eq(tk.purpose, "book", "purpose on the ticket")
	ai.free()
	ai = _mock_ai("", "malformed")
	var bad: AiTicket = ai.book_chapter(w, ch)
	if not bad.done:
		ai.scheduler.pump()
	assert_eq(bad.source, "fallback", "bad answer -> fallback")
	assert_eq(bad.text, str(ch["fallback"]), "the chapter's own prose")
	ai.host_override = 0
	var client: AiTicket = ai.book_chapter(w, ch)
	assert_true(client.done and client.source == "fallback", "clients never ask the model")


func test_background_rules_apply() -> void:
	var w := _world_with_closed_era()
	var t: Town = w.towns[World.sorted_ids(w.towns)[0]]
	ai = _mock_ai("{\"text\": \"Prose.\"}")
	ai.configure({"allow_background_headless": false})
	var tk: AiTicket = ai.book_chapter(w, SimBook.chapter(w, "era:%d:0" % t.id))
	assert_true(tk.done and tk.source == "fallback", "headless background stays off unless allowed")
	assert_eq(ai.scheduler.provider.calls, 0, "no call")


func test_scribe_stores_model_chapters_with_a_command() -> void:
	var w := _world_with_closed_era()
	var t: Town = w.towns[World.sorted_ids(w.towns)[0]]
	var key := "era:%d:0" % t.id
	var fake := FakeAi.new()
	var sc := AiBookScribe.new()
	sc.ai = fake
	sc.clock = clock.now
	var sent: Array = []
	sc.submit = func(cmd: Dictionary) -> Dictionary:
		sent.append(cmd)
		return SimCommands.execute(w, 0, cmd)
	sc.poll(w)
	assert_eq(fake.calls, [key] as Array[String], "the closed era first")
	assert_eq(sent.size(), 1, "stored")
	assert_eq(str(sent[0]["type"]), "book_chapter", "as a book_chapter command")
	assert_eq(str(SimBook.chapter(w, key)["source"]), "chronicle", "the book uses it")
	assert_eq(str(w.command_log.back()["cmd"]["type"]), "book_chapter", "replayable")
	assert_eq(int(w.command_log.back()["player"]), 0, "as the world itself")
	sc.poll(w)
	assert_eq(fake.calls.size(), 2, "then the families of the town that grew")
	assert_true(fake.calls[1].begins_with("family:%d:" % t.id), "a family chapter")
	for i in 10:
		sc.poll(w)
	assert_false(fake.calls.has("epilogue"), "no epilogue before the finale")
	assert_eq(fake.calls.count(key), 1, "a stored chapter is not asked again")


func test_scribe_backs_off_on_fallbacks_and_keeps_one_in_flight() -> void:
	var w := _world_with_closed_era()
	var fake := FakeAi.new()
	_fakes.append(fake)
	fake.mode = "fallback"
	var key := "era:%d:0" % int(World.sorted_ids(w.towns)[0])
	var sc := AiBookScribe.new()
	sc.ai = fake
	sc.clock = clock.now
	var sent: Array = []
	sc.submit = func(cmd: Dictionary) -> Dictionary:
		sent.append(cmd)
		return SimCommands.execute(w, 0, cmd)
	sc.poll(w)
	assert_eq(fake.calls, [key] as Array[String], "asked once")
	assert_true(sent.is_empty(), "a fallback is never stored")
	for i in 10:
		sc.poll(w)
	assert_eq(fake.calls.count(key), 1, "waits before retrying (other chapters may go first)")
	var n := fake.calls.size()
	clock.ms += AiBookScribe.RETRY_MS + 1
	fake.mode = "hold"
	sc.poll(w)
	assert_eq(fake.calls.size(), n + 1, "retried after the backoff")
	assert_eq(fake.calls.back(), key, "the era first")
	t_complete(w)
	clock.ms += AiBookScribe.RETRY_MAX_MS
	sc.poll(w)
	assert_eq(fake.calls.size(), n + 1, "one request in flight at a time")
	var held: AiTicket = fake.held[0]
	held.source = "ai"
	held.finish(true, "Now written.", "")
	assert_eq(sent.size(), 1, "stored when it arrives")
	sc.poll(w)
	assert_eq(fake.calls.size(), n + 2, "then the next chapter")
	assert_eq(fake.calls.back(), "epilogue", "the epilogue comes right after the eras")


func t_complete(w: World) -> void:
	SimHistory.valley_complete(w, int(World.sorted_ids(w.towns)[0]))


func test_scribe_runs_from_the_autoload_on_the_host_only() -> void:
	ai = _mock_ai("{\"text\": \"Prose from the model.\"}")
	var game: Node = (Engine.get_main_loop() as SceneTree).root.get_node_or_null("Game")
	if game == null:
		return   # no autoloads in this run
	var keep: World = game.get("world")
	var w := _world_with_closed_era()
	game.set("world", w)
	var keep_sim: bool = game.get("simulating")
	game.set("simulating", true)
	ai._book_next_ms = 0
	ai._process(0.0)
	game.call("apply_pending")
	var t: Town = w.towns[World.sorted_ids(w.towns)[0]]
	assert_eq(str(SimBook.chapter(w, "era:%d:0" % t.id)["source"]), "chronicle", "written through Game.submit_command")
	# A client never runs the scribe.
	var w2 := _world_with_closed_era()
	game.set("world", w2)
	ai.host_override = 0
	ai._book_next_ms = 0
	ai.book_scribe = AiBookScribe.new()
	ai._process(0.0)
	game.call("apply_pending")
	assert_eq(str(SimBook.chapter(w2, "era:%d:0" % t.id)["source"]), "written", "no chronicle on a client")
	game.set("world", keep)
	game.set("simulating", keep_sim)
