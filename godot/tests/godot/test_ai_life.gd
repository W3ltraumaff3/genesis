extends TestCase
## Living villagers' AI (ai.md §12): facts carry the dream and the open
## prayer, prayer wording and reactions with fallbacks, the prayer prompt
## (era, tone, topic, twist, the town, the dead they miss, recent prayers to
## avoid), the policy "background AI is prayers only" (bubbles, backstories,
## chronicle and goal choices use templates), the goal choice parser
## (whitelist only), the director turning a model's pick into
## choose_life_goal and ignoring invalid ids when goals are switched back on,
## bubble batching, caching and the per-minute cap (switched back on), and
## the remote petition_text request on the host.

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


## A widow whose husband died yesterday of illness, praying for comfort, with
## whatever the SIM puts into `data` (theme, tone, topic, twist, town note).
func _grief_petition(data: Dictionary = {}) -> Dictionary:
	var hh := SimPeople.create_household(w, town, "Moss")
	var widow := SimPeople.create(w, town, hh, Person.Sex.FEMALE, 40.0, town.center)
	var lost := SimPeople.create(w, town, hh, Person.Sex.MALE, 42.0, town.center)
	widow.partner_id = lost.id
	lost.partner_id = widow.id
	lost.alive = false
	lost.death_tick = w.tick
	w.tick += World.TICKS_PER_DAY # a new world starts at 07:00 of day 1: he died a day ago
	lost.death_cause = "illness"
	var d := {"target": widow.id, "lost": lost.id}
	d.merge(data, true)
	return SimFaith.add_petition(w, town, "grief", widow.id, hh.id, "Comfort me, I miss %s" % lost.first_name, d)


func test_prayer_prompt_carries_everything() -> void:
	var earlier := SimFaith.add_petition(w, town, "water", _single().id, 0, "Bring the well closer, my back is breaking")
	var pe := _grief_petition({"theme": "empty_chair", "tone": "moving", "topic": "his chair by the hearth stays empty",
		"twist": "they set out his cup out of habit", "town": "wood piles up everywhere while families go hungry"})
	var lost: Person = w.people[int(pe["data"]["lost"])]
	var spec := AiLifePrompts.petition(w, pe, "open")
	var system := str(spec["system"])
	var prompt := str(spec["prompt"])
	assert_true(system.contains("medieval age") and system.contains("No guns"), "the era and its everyday life: %s" % system)
	assert_false(system.contains("cozy"), "no more cozy medieval")
	assert_false(system.contains("humble plea"), "no more humble pleas")
	assert_true(system.contains("under 45 words"), "1-3 sentences under 45 words")
	assert_true(system.contains("petty or existential"), "the whole human range")
	assert_true(prompt.contains("Tone: moving (tender"), prompt)
	assert_true(prompt.contains("The worry: his chair by the hearth stays empty"), "the topic")
	assert_true(prompt.contains("How they pray: they set out his cup out of habit"), "the twist")
	assert_true(prompt.contains("THE TOWN") and prompt.contains("in the medieval age"), "the town block with stage and era")
	assert_true(prompt.contains("What people notice: wood piles up everywhere while families go hungry"), "the town note")
	assert_true(prompt.contains("%s (their partner), died yesterday (illness), aged" % AiPrompts.full_name(lost)),
		"the lost one, how and when: %s" % prompt)
	assert_true(prompt.contains("widowed"), "their state")
	assert_true(prompt.contains("RECENT PRAYERS IN TOWN") and prompt.contains(str(earlier["text"])), "recent prayers to avoid")
	assert_eq(float(spec["temperature"]), 0.95)
	assert_eq(int(spec["max_chars"]), 240)
	var thanks := str(AiLifePrompts.petition(w, pe, "answered")["prompt"])
	assert_true(thanks.contains("Tone: moving") and thanks.contains("The worry: his chair") and thanks.contains("OUTCOME: they received"),
		"reactions keep theme, tone and topic and know the outcome")


func test_prayer_prompt_without_sim_extras() -> void:
	var pe := _partner_petition(_single())
	for k in ["theme", "tone", "topic", "twist", "town"]:
		(pe["data"] as Dictionary).erase(k)   # as in a save from before the prayer themes
	var prompt := str(AiLifePrompts.petition(w, pe, "open")["prompt"])
	assert_true(prompt.contains("THE TOWN"), "the town block is always there")
	assert_false(prompt.contains("What people notice"), "no town note without data.town")
	assert_false(prompt.contains("How they pray"), "no twist line without data.twist")
	assert_false(prompt.contains("The worry:"), "no topic line without data.topic")
	assert_true(prompt.contains("Tone: "), "a default tone for old saves")
	assert_true(AiLifePrompts.TONES.has(AiLifePrompts.tone_of(pe)), "a known tone")
	assert_eq(AiLifePrompts.tone_of(_grief_petition({"tone": "silly"})), "moving", "grief is never silly")
	assert_eq(AiLifePrompts.tone_of(_grief_petition({"tone": "dark"})), "moving", "nor darkly funny")


func test_prayer_tones_dramatic_and_dark() -> void:
	var pe := _partner_petition(_single())
	pe["data"]["tone"] = "dramatic"
	var prompt := str(AiLifePrompts.petition(w, pe, "open")["prompt"])
	assert_true(prompt.contains("Tone: dramatic (an over-the-top lament"), prompt)
	pe["data"]["tone"] = "dark"
	var spec := AiLifePrompts.petition(w, pe, "open")
	assert_true(str(spec["prompt"]).contains("Tone: dark (rare dark humour"), str(spec["prompt"]))
	var system := str(spec["system"])
	for limit in ["never graphic", "never children as victims", "never self-harm", "never mocking real-world groups"]:
		assert_true(system.contains(limit), "safety limit in the system text: " + limit)


func test_prayer_text_cap_and_era() -> void:
	var long := "I pray " + "and pray ".repeat(60)
	var parsed := AiLifePrompts.parse_petition(JSON.stringify({"text": long}))
	assert_true(parsed.length() > 0 and parsed.length() <= AiLifePrompts.PETITION_MAX_CHARS, "capped at 240 (%d)" % parsed.length())
	var pe := _partner_petition(_single())
	town.tier = 6
	var system := str(AiLifePrompts.petition(w, pe, "open")["system"])
	assert_true(system.contains("industrial age") and system.contains("factories"), "the town's era: %s" % system)
	town.tier = 0


func test_director_lists_its_own_prayers_to_avoid() -> void:
	var first := _partner_petition(_single())
	var t: AiTicket = ai.petition_text(w, int(first["id"]), "open")
	_run(10)
	assert_eq(t.source, "ai")
	var second := _grief_petition()
	assert_true(ai.director.prayers_to_avoid(w, second).has("Hear me, holy one."), "the AI wording of the town's last prayer")
	assert_false(ai.director.prayers_to_avoid(w, first).has("Hear me, holy one."), "never its own words")
	ai.petition_text(w, int(second["id"]), "open")
	_run(10)
	var last: Dictionary = seen[-1]
	assert_eq(str(last["purpose"]), "petition")
	assert_true(str(last["prompt"]).contains("- \"Hear me, holy one.\""), "sent as words not to repeat")


func test_background_ai_is_prayers_only() -> void:
	assert_eq(ai.background_purposes, AiScheduler.background_purposes(), "the policy comes from ai_profiles.json")
	assert_true(ai.background_allowed("petition"), "prayers")
	assert_true(ai.background_allowed("book"), "and the Book of the Valley")
	for purpose in ["bubble", "backstory", "group_backstory", "chronicle", "strategy"]:
		assert_false(ai.background_allowed(purpose), purpose + " uses its template")
	var p := _single()
	SimLifeGoals.offer(w, p)
	var pe := _partner_petition(p)
	var ids: Array = []
	for pid in SimTowns.residents(w, town.id):
		ids.append(pid)
	assert_eq(ai.bubble_line("k1", "chat", int(ids[0]), int(ids[1]), "template"), "template", "bubble: the template")
	assert_eq(ai.director.bubble_queue.size(), 0, "no bubble queued")
	var b: AiTicket = ai.backstory(w, p.id)
	assert_true(b.done and b.source == "fallback" and b.text == AiPrompts.backstory_fallback(w, p.id), "backstory: the template")
	var c: AiTicket = ai.chronicle(w, town.id, ["A quiet harvest"])
	assert_true(c.done and c.source == "fallback", "chronicle: the template")
	var group := {"id": 1, "kind": "single", "family_name": "Vogel", "backstory_seed": 7,
		"members": [{"first_name": "Marta", "sex": 0, "age": 30.0}]}
	var g: AiTicket = ai.group_backstory(w, town.id, group)
	assert_true(g.done and g.source == "fallback", "settler group story: the template")
	var goal: AiTicket = ai.life_goal_choice(w, p.id)
	assert_true(goal.done and goal.text == "", "goal choice: the SIM's utility pick later")
	var raw: AiTicket = ai.request("bubble", 3, 0, "bubbles:x", "s", "p")
	assert_false(raw.accepted, "the raw path is gated too")
	_run(30)
	var purposes := {}
	for r in seen:
		purposes[str(r["purpose"])] = true
	assert_eq(purposes.keys(), ["petition"], "only prayers reached the model")
	assert_eq(ai.petition_cached(int(pe["id"]), "open"), "Hear me, holy one.", "the prayer was worded")
	assert_eq(int(ai.director.stats["goal_asks"]), 0, "no goal asks")
	assert_eq(int(ai.director.stats["bubble_calls"]), 0, "no bubble calls")
	assert_false(p.goal_offer.is_empty(), "the offer waits for the SIM's pick")


func test_goal_parser_accepts_only_offered_ids() -> void:
	var ids := ["marry", "own_home"]
	assert_eq(AiLifePrompts.parse_goal("{\"goal\": \"marry\"}", ids), "marry")
	assert_eq(AiLifePrompts.parse_goal("{\"goal\": \" Own_Home \"}", ids), "own_home", "trimmed, case-insensitive")
	assert_eq(AiLifePrompts.parse_goal("{\"goal\": \"child\"}", ids), "", "not offered")
	assert_eq(AiLifePrompts.parse_goal("{\"goal\": \"marry; drop table\"}", ids), "", "no injection")
	assert_eq(AiLifePrompts.parse_goal("marry", ids), "", "plain text")
	assert_eq(AiLifePrompts.parse_goal("{\"goal\": 3}", ids), "", "wrong type")


func test_director_turns_a_choice_into_the_command() -> void:
	ai.background_purposes.append("strategy")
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
	ai.background_purposes.append("strategy")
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
	ai.background_purposes.append("bubble")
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
