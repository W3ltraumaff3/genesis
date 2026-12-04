extends TestCase
## Living villagers' AI (ai.md §12): facts carry the dream and the open
## prayer, prayer wording and reactions with fallbacks, the goal choice
## parser (whitelist only), the director turning a model's pick into
## choose_life_goal and ignoring invalid ids, bubble batching, caching and
## the per-minute cap, and the remote petition_text request on the host.

const AREAS := ["ai"]


class FakeClock extends RefCounted:
	var ms: int = 5_000_000

	func now() -> int:
		return ms


## Stands in for the Game autoload: a world and a command recorder.
class FakeGame extends Node:
	var world: World
	var sent: Array[Dictionary] = []

	func is_authority() -> bool:
		return true

	func submit_command(player: int, cmd: Dictionary) -> Dictionary:
		var r := SimCommands.validate(world, player, cmd)
		sent.append({"player": player, "cmd": cmd, "ok": r["ok"]})
		if bool(r["ok"]):
			SimCommands.execute(world, player, cmd)
		return r


var ai: Node
var clock: FakeClock
var game: FakeGame
var w: World
var town: Town
var answers: Dictionary = {}
var seen: Array[Dictionary] = []


func before_each() -> void:
	clock = FakeClock.new()
	ai = load("res://src/autoload/ai.gd").new()
	ai.clock = clock.now
	ai.host_override = 1
	(Engine.get_main_loop() as SceneTree).root.add_child(ai)
	answers = {}
	seen.clear()
	ai.configure({"provider": "mock", "allow_background_headless": true, "mock": {"responder": _respond}})
	w = SimSetup.start_new_world(192, 61, "solo", [1], "wagon")
	town = w.towns[World.sorted_ids(w.towns)[0]]
	Sim.step(w)
	game = FakeGame.new()
	game.world = w
	(Engine.get_main_loop() as SceneTree).root.add_child(game)
	ai.game_override = game


func after_each() -> void:
	ai.free()
	game.free()


func _respond(request: Dictionary) -> String:
	seen.append(request)
	var purpose := str(request.get("purpose", ""))
	if answers.has(purpose):
		var a: Variant = answers[purpose]
		return str(a.call(request)) if a is Callable else str(a)
	return "{\"text\": \"Hear me, holy one.\"}"


## Lets the director and the scheduler run for `seconds` of fake time.
func _run(seconds: int) -> void:
	for i in seconds:
		clock.ms += 1000
		ai._process(0.0)


func _single() -> Person:
	var hh := SimPeople.create_household(w, town, "Lark")
	var p := SimPeople.create(w, town, hh, Person.Sex.FEMALE, 26.0, town.center)
	var q := SimPeople.create(w, town, SimPeople.create_household(w, town, "Wren"), Person.Sex.MALE, 27.0, town.center)
	p.needs["social"] = 20.0
	SimSocial.rel(p, q.id)["affection"] = 30.0
	return p


func _partner_petition(p: Person) -> Dictionary:
	for c: Array in SimPetitions.candidates(w, town):
		if str(c[0]) == "partner" and int(c[1]) == p.id:
			return SimFaith.add_petition(w, town, "partner", p.id, p.household_id, str(c[3]), c[4])
	return {}


func test_facts_carry_dream_and_prayer() -> void:
	var p := _single()
	SimLifeGoals.offer(w, p)
	SimLifeGoals.choose(w, p, "marry", "sim")
	_partner_petition(p)
	var text := AiPrompts.facts_text(AiPrompts.person_facts(w, p.id))
	assert_true(text.contains("Your dream: marrying"), text)
	assert_true(text.contains("You prayed to the god: \"Send me someone"), text)
	var reply := AiPrompts.dialogue_fallback(w, p.id, "What do you dream of?")
	assert_true(reply.contains("marrying"), "the fallback talks about the dream: %s" % reply)
	var spec := AiPrompts.dialogue(w, p.id, "Hello")
	assert_true(str(spec["prompt"]).contains("Your dream"), "chat prompt knows the goal")
	assert_true(str(spec["prompt"]).contains("Recent memories"), "and recent memories")


func test_petition_wording_and_reactions() -> void:
	var p := _single()
	var pe := _partner_petition(p)
	var spec := AiLifePrompts.petition(w, pe, "open")
	assert_eq(str(spec["purpose"]), "petition")
	assert_eq(int(spec["priority"]), 1, "background")
	assert_true(str(spec["prompt"]).contains("Someone they like: "), "names the suggested partner")
	assert_false(str(spec["prompt"]).contains("OUTCOME"), "an open prayer has no outcome yet")
	assert_true(str(AiLifePrompts.petition(w, pe, "answered")["prompt"]).contains("OUTCOME: they received a partner."), "thanks know what was given")
	assert_true(str(AiLifePrompts.petition(w, pe, "expired")["prompt"]).contains("OUTCOME: they did not receive a partner."), "the sigh knows what was missed")
	assert_eq(AiLifePrompts.petition_fallback(pe, "open"), str(pe["text"]), "open fallback is the SIM's text")
	assert_eq(AiLifePrompts.petition_fallback(pe, "answered"), SimPetitions.thanks(pe), "thanks fallback")
	assert_eq(AiLifePrompts.petition_fallback(pe, "expired"), SimPetitions.sigh(pe), "sigh fallback")
	assert_eq(AiLifePrompts.parse_petition("{\"text\": \"*kneels* Please [b]hear[/b] me.\"}"), "Please (b)hear(/b) me.",
		"sanitised: no stage directions, no BBCode")
	assert_eq(AiLifePrompts.parse_petition("no json"), "", "plain text rejected")
	var t: AiTicket = ai.petition_text(w, int(pe["id"]), "open")
	_run(10)
	assert_true(t.done, "answered")
	assert_eq(t.source, "ai")
	assert_eq(ai.petition_cached(int(pe["id"]), "open"), "Hear me, holy one.", "cached for the UI")
	answers["petition"] = "garbage"
	var u: AiTicket = ai.petition_text(w, int(pe["id"]), "expired")
	_run(10)
	assert_eq(u.source, "fallback", "unusable answer falls back")
	assert_eq(u.text, SimPetitions.sigh(pe), "to the SIM's sigh")
	assert_eq(ai.petition_cached(int(pe["id"]), "expired"), "", "fallbacks are not cached")


func test_goal_parser_accepts_only_offered_ids() -> void:
	var ids := ["marry", "own_home"]
	assert_eq(AiLifePrompts.parse_goal("{\"goal\": \"marry\"}", ids), "marry")
	assert_eq(AiLifePrompts.parse_goal("{\"goal\": \" Own_Home \"}", ids), "own_home", "trimmed, case-insensitive")
	assert_eq(AiLifePrompts.parse_goal("{\"goal\": \"child\"}", ids), "", "not offered")
	assert_eq(AiLifePrompts.parse_goal("{\"goal\": \"marry; drop table\"}", ids), "", "no injection")
	assert_eq(AiLifePrompts.parse_goal("marry", ids), "", "plain text")
	assert_eq(AiLifePrompts.parse_goal("{\"goal\": 3}", ids), "", "wrong type")


func test_director_turns_a_choice_into_the_command() -> void:
	var p := _single()
	SimLifeGoals.offer(w, p)
	var ids: Array[String] = []
	for o in p.goal_offer["options"]:
		ids.append(str(o["id"]))
	var want := ids[-1]
	answers["strategy"] = "{\"goal\": \"%s\"}" % want
	_run(30)
	var cmds: Array = []
	for s in game.sent:
		if str(s["cmd"]["type"]) == "choose_life_goal" and int(s["cmd"]["person"]) == p.id:
			cmds.append(s)
	assert_eq(cmds.size(), 1, "one command for the offer")
	assert_eq(int(cmds[0]["player"]), 0, "sent as the world (player 0)")
	assert_eq(SimLifeGoals.goal_id(p), want, "the model's pick was taken")
	assert_eq(str(p.life_goal["by"]), "ai", "by the AI")
	var strat: Dictionary = {}
	for r in seen:
		if str(r["purpose"]) == "strategy":
			strat = r
	assert_eq(int(strat["priority"]), 2, "strategy is background P2")
	assert_eq((strat["json_schema"]["properties"]["goal"]["enum"] as Array).size(), ids.size(), "the schema lists only offered ids")


func test_director_ignores_invalid_choice() -> void:
	var p := _single()
	SimLifeGoals.offer(w, p)
	answers["strategy"] = "{\"goal\": \"become_king\"}"
	_run(30)
	for s in game.sent:
		assert_false(str(s["cmd"]["type"]) == "choose_life_goal" and int(s["cmd"]["person"]) == p.id, "nothing sent")
	assert_false(p.goal_offer.is_empty(), "the offer waits for the SIM's pick")
	assert_true(int(ai.director.stats["goal_asks"]) >= 1, "it asked")
	# One ask per person and game day.
	var asks := int(ai.director.stats["goal_asks"])
	_run(30)
	assert_eq(int(ai.director.stats["goal_asks"]), asks, "not asked again the same day")


func test_director_words_new_prayers() -> void:
	var pe := _partner_petition(_single())
	_run(30)
	assert_eq(ai.petition_cached(int(pe["id"]), "open"), "Hear me, holy one.", "the director worded it")


func test_director_waits_when_background_is_blocked() -> void:
	_partner_petition(_single())
	ai.set_game_speed(50.0)
	_run(20)
	assert_eq(int(ai.director.stats["petition_asks"]), 0, "no background work at high speed")
	ai.set_game_speed(1.0)


func test_bubbles_batch_cache_and_cap() -> void:
	var ids: Array = []
	for pid in SimTowns.residents(w, town.id):
		ids.append(pid)
	answers["bubble"] = func(req: Dictionary) -> String:
		var lines: Array = []
		for line in str(req["prompt"]).split("\n"):
			if line.get_slice(":", 0).is_valid_int():
				lines.append({"k": line.get_slice(":", 0), "text": "Fine weather for it!"})
		return JSON.stringify({"lines": lines})
	for i in 10:
		var key := "b%d" % i
		var line: String = ai.bubble_line(key, "chat", int(ids[i % ids.size()]), int(ids[(i + 1) % ids.size()]), "template")
		assert_eq(line, "template", "first call shows the template at once")
	assert_eq(ai.director.bubble_queue.size(), AiLifeDirector.BUBBLE_QUEUE, "queue is bounded")
	_run(20)
	var calls := int(ai.director.stats["bubble_calls"])
	assert_true(calls >= 1 and calls <= AiLifeDirector.BUBBLE_CALLS_PER_MINUTE, "capped per minute (%d)" % calls)
	var cached := 0
	for i in 10:
		if ai.director.bubble_cache.has("b%d" % i):
			cached += 1
	assert_true(cached >= AiLifePrompts.BUBBLE_BATCH, "a batch fills several lines (%d)" % cached)
	var hit := ""
	for k in ai.director.bubble_cache:
		hit = str(k)
	assert_eq(ai.bubble_line(hit, "chat", int(ids[0]), int(ids[1]), "template"), "Fine weather for it!", "cached line used")
	var bub: Dictionary = {}
	for r in seen:
		if str(r["purpose"]) == "bubble":
			bub = r
	assert_eq(int(bub["priority"]), 3, "bubbles are background P3")


func test_bubble_parser_drops_bad_lines() -> void:
	var raw := JSON.stringify({"lines": [{"k": "a", "text": "Hello there!"}, {"k": "zz", "text": "unknown key"},
		{"k": "b", "text": "Tell Gregor I said so"}, {"k": "c", "text": "x".repeat(200)}, {"k": "d", "text": ""}]})
	var out := AiLifePrompts.parse_bubbles(raw, ["a", "b", "c", "d"], ["Gregor"])
	assert_eq(out, {"a": "Hello there!"}, "only clean, known, short lines without other names")
	assert_eq(AiLifePrompts.parse_bubbles("nope", ["a"]), {}, "no JSON")
	# The model answers with the line numbers it was shown ...
	var tagged := JSON.stringify({"lines": [{"k": "2", "text": "Second!"}, {"k": "1", "text": "First!"}]})
	assert_eq(AiLifePrompts.parse_bubbles(tagged, ["x:9", "y:4"], [], ["1", "2"]), {"x:9": "First!", "y:4": "Second!"}, "numbers map to keys")
	# ... or (seen live with qwen) with names: one entry per line, so position decides.
	var named := JSON.stringify({"lines": [{"k": "Winifred Larkin", "text": "Hello, Edwin."}, {"k": "Edwin Wrenley", "text": "Lovely day."}]})
	assert_eq(AiLifePrompts.parse_bubbles(named, ["x:9", "y:4"], [], ["1", "2"]), {"x:9": "Hello, Edwin.", "y:4": "Lovely day."}, "names fall back to order")
	var short := JSON.stringify({"lines": [{"k": "Winifred Larkin", "text": "Hello."}]})
	assert_eq(AiLifePrompts.parse_bubbles(short, ["x:9", "y:4"], [], ["1", "2"]), {}, "names with a missing line can't be placed")


func test_bubble_templates_are_deterministic() -> void:
	var a := AiLifePrompts.bubble_template("flirt", "k1", "Ben")
	assert_eq(a, AiLifePrompts.bubble_template("flirt", "k1", "Ben"), "same key, same line")
	assert_false(a.contains("{o}"), "placeholder filled")
	assert_false(AiLifePrompts.bubble_template("chat", "k9", "").contains("{o}"), "no name, no placeholder lines")


func test_remote_petition_text_on_the_host() -> void:
	var pe := _partner_petition(_single())
	var got: Array[Dictionary] = []
	ai.serve_remote(w, 2, "petition_text", {"petition": int(pe["id"]), "state": "open"}, func(r: Dictionary) -> void: got.append(r))
	_run(10)
	assert_eq(got.size(), 1, "answered once")
	assert_true(bool(got[0]["ok"]), "ok")
	assert_eq(str(got[0]["text"]), "Hear me, holy one.", "the host's wording")
	got.clear()
	ai.serve_remote(w, 2, "petition_text", {"petition": 999999, "state": "open"}, func(r: Dictionary) -> void: got.append(r))
	assert_false(bool(got[0]["ok"]), "unknown prayer refused")
	got.clear()
	ai.serve_remote(w, 2, "petition_text", {"petition": int(pe["id"]), "state": "hacked"}, func(r: Dictionary) -> void: got.append(r))
	assert_false(bool(got[0]["ok"]), "unknown state refused")


func test_client_gets_templates_and_no_goal_requests() -> void:
	ai.host_override = 0
	assert_eq(ai.bubble_line("k", "chat", 1, 2, "template"), "template", "clients use templates")
	var t: AiTicket = ai.life_goal_choice(w, 1)
	assert_eq(t.text, "", "clients never choose goals")
	ai.host_override = 1
