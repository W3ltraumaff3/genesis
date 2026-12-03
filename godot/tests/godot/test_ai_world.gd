extends TestCase
## AiPrompts against a REAL simulated world (SimSetup big valley, one and a
## half days of ticks), not hand-built fixtures (docs/specs/ai.md §7).

const AREAS := ["ai"]
const QUESTIONS := ["How is your family?", "What is your work?", "Do you pray?", "How are you?", "Hello there", "What do you think of the village?"]

static var _world: World = null


func _w() -> World:
	if _world == null:
		_world = SimSetup.start_new_world(192, 71, "solo", [1], "big_valley")
		Sim.run(_world, World.TICKS_PER_DAY + 10 * World.TICKS_PER_HOUR)
	return _world


func _living() -> Array[Person]:
	var out: Array[Person] = []
	var ids := _w().people.keys()
	ids.sort()
	for id in ids:
		var p := _w().people[id] as Person
		if p.alive:
			out.append(p)
	return out


func test_world_has_the_cases_we_need() -> void:
	var people := _living()
	assert_true(people.size() >= 20, "a populated valley")
	var with_activity := people.filter(func(p: Person) -> bool: return p.activity != "")
	assert_true(with_activity.size() >= people.size() / 2, "people are doing things after a day of ticks")
	assert_true(people.any(func(p: Person) -> bool: return not p.traits.is_empty()), "SIM traits present")


func test_facts_use_sim_fields_for_everyone() -> void:
	var w := _w()
	for p in _living():
		var f := AiPrompts.person_facts(w, p.id)
		assert_false(f.is_empty(), "facts for %d" % p.id)
		var text := AiPrompts.facts_text(f)
		assert_true(text.contains(AiPrompts.full_name(p)))
		if p.activity != "":
			assert_true(text.contains(AiPrompts.sanitize(p.activity, 120)), "activity of %s" % p.first_name)
		var town := w.towns[p.town_id] as Town
		assert_true(text.contains("a %s of %d souls" % [AiPrompts.TIER_NAMES[town.tier], town.population]), "town population from SIM")
		assert_false(text.contains("{"), "no raw dictionaries in the prompt")
		assert_true(text.contains("Personality: "))


func test_homeless_and_town_details() -> void:
	var w := _w()
	var homeless: Person = null
	var housed: Person = null
	for p in _living():
		var hh := w.households[p.household_id] as Household
		if hh.home_id == 0 and homeless == null and p.stage >= Person.Stage.ADULT:
			homeless = p
		elif hh.home_id != 0 and housed == null and p.stage >= Person.Stage.ADULT:
			housed = p
	assert_true(homeless != null and housed != null, "valley has both")
	var text := AiPrompts.facts_text(AiPrompts.person_facts(w, homeless.id))
	assert_true(text.contains("camping in the open"), text)
	var town := w.towns[homeless.town_id] as Town
	if town.homeless > 0:
		assert_true(text.contains("%d without a roof" % town.homeless))
	assert_true(text.contains("food stores for"))
	assert_true(text.contains("Buildings: "))
	assert_false(text.contains("dirt road"), "roads are not buildings")
	var home := AiPrompts.facts_text(AiPrompts.person_facts(w, housed.id))
	assert_true(home.contains("living in a cottage"), home)
	homeless.needs["comfort"] = 5.0
	assert_true(AiPrompts.facts_text(AiPrompts.person_facts(w, homeless.id)).contains("sleeping out in the open"))
	assert_true(AiPrompts.dialogue_fallback(w, homeless.id, "How are you?").length() > 10)


func test_personality_descriptors_from_trait_values() -> void:
	var p := Person.new()
	p.id = 1
	p.sex = Person.Sex.MALE
	p.traits = {"diligent": 80, "kind": 20, "pious": 55, "curious": 40, "sociable": 50}
	var d := AiPrompts.personality(p)
	assert_eq(d["traits"], ["very hard-working", "blunt and prickly", "practical-minded"] as Array[String])
	assert_has(d["tags"], "hard-working")
	assert_has(d["tags"], "gruff")
	p.traits = {"curious": 22}
	assert_eq(AiPrompts.personality(p)["traits"], ["set in his ways"] as Array[String])
	p.traits = {"diligent": 52, "kind": 47}
	assert_eq(AiPrompts.personality(p)["traits"], ["even-tempered"] as Array[String])
	p.traits = {"brave": 90, "patient": 30}
	assert_eq(AiPrompts.personality(p)["traits"], ["very brave", "not very patient"] as Array[String])


func test_real_villagers_get_their_trait_words() -> void:
	var w := _w()
	var checked := 0
	for p in _living():
		var v := int(p.traits.get("pious", 50))
		var prompt: String = AiPrompts.dialogue(w, p.id, "Hello")["system"]
		if v >= 75:
			assert_true(prompt.contains("deeply devout"), "%s pious %d" % [p.first_name, v])
			checked += 1
		elif v <= 25:
			assert_true(prompt.contains("openly doubtful of the gods"), "%s pious %d" % [p.first_name, v])
			checked += 1
	assert_true(checked > 0, "found extreme believers or doubters")


func test_fallbacks_for_every_villager_are_sound() -> void:
	var w := _w()
	for p in _living():
		for q in QUESTIONS:
			var a := AiPrompts.dialogue_fallback(w, p.id, q)
			assert_eq(a, AiPrompts.dialogue_fallback(w, p.id, q), "deterministic")
			assert_true(a.length() > 5 and a.length() <= AiPrompts.DIALOGUE_MAX_CHARS, "%s / %s: %s" % [p.first_name, q, a])
			assert_false(a.contains("%") or a.contains("{") or a.contains("  "), a)
		var story := AiPrompts.backstory_fallback(w, p.id)
		assert_true(story.begins_with(AiPrompts.sanitize(p.first_name, 40)), story)
		assert_true(story.length() <= AiPrompts.BACKSTORY_MAX_CHARS)
		var plea := AiPrompts.petition_fallback(w, p.id, "home")
		assert_true(plea.length() > 10 and plea.length() <= AiPrompts.PETITION_MAX_CHARS, plea)


func test_memories_are_read_as_text() -> void:
	var w := _w()
	var p: Person = _living()[0]
	var saved := p.memories.duplicate()
	p.memories.append({"tick": w.tick - 60, "kind": "social", "text": "Shared bread with the neighbours", "who": 0})
	p.memories.append({"tick": w.tick, "kind": "faith", "text": "Saw a light over the shrine", "who": 0})
	var text := AiPrompts.facts_text(AiPrompts.person_facts(w, p.id))
	assert_true(text.contains("Recent memories: Saw a light over the shrine; Shared bread with the neighbours"), "newest first")
	p.memories = saved


func test_chat_round_trip_with_mock_on_a_real_world() -> void:
	var ai: Node = load("res://src/autoload/ai.gd").new()
	ai.host_override = 1
	(Engine.get_main_loop() as SceneTree).root.add_child(ai)
	ai.configure({"provider": "mock", "mock": {"response": "{\"reply\":\"*nods* The work never ends.\"}"}})
	var p: Person = _living()[1]
	var t: AiTicket = ai.dialogue(_w(), p.id, "What is your work?", 1)
	assert_true(t.done and t.source == "ai")
	assert_eq(t.text, "The work never ends.")
	var req: Dictionary = ai.scheduler.provider.last_request
	assert_true(str(req["prompt"]).contains(AiPrompts.full_name(p)))
	ai.free()


func test_doubters_stay_doubters_in_fallbacks() -> void:
	var w := _w()
	var found := false
	for p in _living():
		if p.stage >= Person.Stage.TEEN and int(p.traits.get("pious", 50)) <= 30:
			var saved: float = p.needs["faith"]
			for faith in [90.0, 50.0, 10.0]:
				p.needs["faith"] = faith
				var line := AiPrompts.dialogue_fallback(w, p.id, "Do you pray?")
				assert_false(line.contains("I feel you near") or line.contains("I knew you were listening"), "%s: %s" % [p.first_name, line])
			p.needs["faith"] = saved
			found = true
	assert_true(found, "valley has a doubter")


func test_work_answer_follows_the_current_action() -> void:
	var w := _w()
	for p in _living():
		if p.profession == "" or p.activity == "":
			continue
		var line := AiPrompts.dialogue_fallback(w, p.id, "What is your work?")
		if not (p.action in ["work", "haul", "build", "stock_pantry"]):
			assert_false(line.contains("Today it is"), "%s is %s, not working: %s" % [p.first_name, p.action, line])
