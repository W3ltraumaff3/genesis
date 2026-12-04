extends TestCase
## Settler group stories: prompt, seeded fallback, Ai.group_backstory
## (docs/specs/ai.md §3, §6).

const AREAS := ["ai"]


func _group(seed := 12345) -> Dictionary:
	return {"id": 77, "town": 1, "kind": "family", "family_name": "Vogel", "backstory_seed": seed, "members": [
		{"first_name": "Marta", "sex": Person.Sex.FEMALE, "age": 31.4, "traits": ["hard-working", "warm"], "skills": {"forestry": 55.0, "farming": 10.0}},
		{"first_name": "Hagen", "sex": Person.Sex.MALE, "age": 33.0, "traits": ["stubborn"], "skills": {"building": 40.0}},
		{"first_name": "Anton", "sex": Person.Sex.MALE, "age": 6.0, "traits": ["curious"], "skills": {}},
	]}


func test_prompt_lists_the_travellers() -> void:
	var spec := AiPrompts.group_backstory(null, 1, _group())
	assert_eq(spec["purpose"], "group_backstory")
	assert_eq(spec["priority"], 1)
	assert_eq(spec["subject_key"], "group:77")
	var prompt: String = spec["prompt"]
	assert_true(prompt.contains("- Marta, woman of 31, hard-working and warm, skilled at forestry"), prompt)
	assert_true(prompt.contains("- Hagen, man of 33, stubborn, skilled at building"))
	assert_true(prompt.contains("- Anton, boy of 6, curious"))
	assert_true(prompt.contains("family name Vogel"))
	assert_true(AiPrompts.group_backstory(null, 1, {"members": []}).is_empty())


func test_fallback_is_seeded_and_names_everyone() -> void:
	var a := AiPrompts.group_backstory_fallback(null, 1, _group(1))
	assert_eq(a, AiPrompts.group_backstory_fallback(null, 1, _group(1)), "same seed, same story")
	assert_true(a.begins_with("The Vogel family (Marta and Hagen, with little Anton) came "), a)
	assert_true(a.length() <= AiPrompts.GROUP_MAX_CHARS)
	var stories := {}
	for s in 12:
		stories[AiPrompts.group_backstory_fallback(null, 1, _group(s))] = true
	assert_true(stories.size() >= 6, "seeds vary the story")
	var single := {"kind": "single", "backstory_seed": 5, "members": [{"first_name": "Ida", "sex": Person.Sex.FEMALE, "age": 24}]}
	var one := AiPrompts.group_backstory_fallback(null, 1, single)
	assert_true(one.begins_with("Ida came "), one)
	assert_true(one.contains("She hopes"), one)
	var elders := {"kind": "elders", "backstory_seed": 9, "members": [{"first_name": "Greta", "age": 66}, {"first_name": "Jon", "age": 68}]}
	assert_true(AiPrompts.group_backstory_fallback(null, 1, elders).begins_with("Old Greta and Jon came "))
	assert_true(AiPrompts.group_backstory_fallback(null, 1, {}).begins_with("Travellers came"))


func test_real_sim_group() -> void:
	var w := SimSetup.start_new_world(192, 5, "solo", [1], "big_valley")
	var town: Town = w.towns[w.towns.keys()[0]]
	var r := RandomNumberGenerator.new()
	r.seed = 99
	var g := SimMigration.make_group(w, town, r)
	assert_false(g.is_empty())
	var spec := AiPrompts.group_backstory(w, town.id, g)
	for m: Dictionary in g["members"]:
		assert_true(str(spec["prompt"]).contains(str(m["first_name"])))
	var story := AiPrompts.group_backstory_fallback(w, town.id, g)
	assert_true(story.length() > 20 and story.length() <= AiPrompts.GROUP_MAX_CHARS, story)
	assert_true(str(spec["prompt"]).contains(town.name))


func test_ai_group_backstory_with_mock_and_disabled() -> void:
	var ai: Node = load("res://src/autoload/ai.gd").new()
	ai.host_override = 1
	(Engine.get_main_loop() as SceneTree).root.add_child(ai)
	ai.configure({"provider": "mock", "allow_background_headless": true,
		"mock": {"response": "{\"text\":\"The Vogels came over the pass with one goat and great hopes.\"}"}})
	var off: AiTicket = ai.group_backstory(null, 1, _group())
	assert_eq(off.source, "fallback", "settler stories are off by default (ai.md §12.1: background AI is prayers only)")
	assert_eq(off.text, AiPrompts.group_backstory_fallback(null, 1, _group()))
	assert_eq(ai.scheduler.provider.calls, 0, "no model request")
	ai.background_purposes.append("group_backstory")
	var t: AiTicket = ai.group_backstory(null, 1, _group())
	assert_true(t.done and t.source == "ai")
	assert_eq(t.text, "The Vogels came over the pass with one goat and great hopes.")
	ai.configure({"provider": "disabled"})
	var f: AiTicket = ai.group_backstory(null, 1, _group())
	assert_eq(f.source, "fallback")
	assert_eq(f.text, AiPrompts.group_backstory_fallback(null, 1, _group()))
	ai.free()
