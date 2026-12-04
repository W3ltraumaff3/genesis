extends TestCase
## Speech bubbles on the map (ui.md §11b): BubblePicker sources (chats,
## flirts, grumbles, events), the cap, one bubble per person, the person
## cooldown and the gap between new bubbles, events before chats, the
## selected villager first, off-screen speakers, text from the AI cache;
## the ValleyBubbles layer draws at most the cap, honours the setting and
## stays cheap per frame.

const AREAS := ["view"]

var w: World
var town: Town


func before_each() -> void:
	w = SimSetup.start_new_world(192, 71, "solo", [1], "wagon")
	town = w.towns[World.sorted_ids(w.towns)[0]]
	Sim.step(w)
	ShellPrefs.configure(false)


func after_each() -> void:
	ShellPrefs.configure(false)


func _pair(sex_a: int = Person.Sex.FEMALE, sex_b: int = Person.Sex.MALE) -> Array[Person]:
	var a := SimPeople.create(w, town, SimPeople.create_household(w, town, "Lark"), sex_a, 26.0, town.center)
	var b := SimPeople.create(w, town, SimPeople.create_household(w, town, "Wren"), sex_b, 27.0, town.center)
	for p in [a, b]:
		(p as Person).action = "socialize"
		(p as Person).inside = 0
	b.pos = a.pos + Vector2(1, 0)
	return [a, b]


func _vis(ids: Array) -> Dictionary:
	var out := {}
	for id in ids:
		out[int(id)] = 20.0
	return out


func _event(kind: String, people: Array, data: Dictionary = {}, households: Array = []) -> void:
	SimEvents.add(w, kind, town.id, "%s happened \"Please hear me\"" % kind, people, households, data)


func test_chat_kinds_follow_relations() -> void:
	var pair := _pair()
	var a: Person = pair[0]
	var b: Person = pair[1]
	assert_eq(BubblePicker.chat_kind(w, a, b), "chat", "strangers chat")
	SimSocial.rel(a, b.id)["affection"] = 40.0
	SimSocial.rel(b, a.id)["affection"] = 40.0
	assert_eq(BubblePicker.chat_kind(w, a, b), "flirt", "two singles who like each other flirt")
	SimSocial.rel(a, b.id)["resentment"] = 80.0
	SimSocial.rel(a, b.id)["affection"] = 0.0
	assert_eq(BubblePicker.chat_kind(w, a, b), "grumble", "a rival grumbles")


func test_two_people_together_get_one_bubble() -> void:
	var pair := _pair()
	var bp := BubblePicker.new()
	var vis := _vis([pair[0].id, pair[1].id])
	bp.step(w, 0.0, vis)   # first pass only marks the events seen
	bp.step(w, 1.0, vis)
	assert_eq(bp.active.size(), 1, "one bubble for the pair")
	assert_true(str(bp.active[0]["text"]).length() > 0, "with a line")
	bp.step(w, 4.0, vis)
	assert_eq(bp.active.size(), 1, "the other one does not talk over them")


func test_off_screen_people_never_speak() -> void:
	var pair := _pair()
	var bp := BubblePicker.new()
	bp.step(w, 0.0, {})
	bp.step(w, 1.0, {})
	assert_true(bp.active.is_empty(), "nobody on screen, no bubble")
	bp.step(w, 2.0, _vis([pair[0].id]))
	assert_true(bp.active.is_empty(), "a pair needs both on screen")
	bp.step(w, 3.0, _vis([pair[0].id, pair[1].id]))
	assert_eq(bp.active.size(), 1)
	bp.step(w, 4.0, {})
	assert_true(bp.active.is_empty(), "the bubble ends when they leave the screen")


func test_cap_gap_and_cooldown() -> void:
	var ids: Array = []
	for k in 6:
		var pair := _pair()
		pair[0].pos = Vector2(10 + k * 10, 10)
		pair[1].pos = Vector2(10 + k * 10 + 1, 10)
		ids.append(pair[0].id)
		ids.append(pair[1].id)
	var bp := BubblePicker.new()
	var vis := _vis(ids)
	bp.step(w, 0.0, vis)
	bp.step(w, 1.0, vis)
	bp.step(w, 1.2, vis)
	assert_eq(bp.active.size(), 1, "a new bubble at most every %.1f s" % BubblePicker.MIN_GAP_S)
	var t := 1.0
	for i in 20:
		t += 0.25
		bp.step(w, t, vis)
		assert_true(bp.active.size() <= BubblePicker.MAX_VISIBLE, "never more than the cap")
	assert_eq(bp.active.size(), BubblePicker.MAX_VISIBLE, "fills up to the cap")
	var speakers := {}
	for b in bp.active:
		assert_false(speakers.has(int(b["pid"])), "one bubble per person")
		speakers[int(b["pid"])] = true
	# Cooldown: once a bubble ends, the same person waits before speaking again.
	var first := int(bp.active[0]["pid"])
	t += BubblePicker.LIFE_MAX_S + 0.1
	bp.step(w, t, vis)
	assert_false(bp.speaking(first) and t - 1.0 < BubblePicker.PERSON_COOLDOWN_S, "cooldown respected")


func test_events_before_chats_and_selected_first() -> void:
	var pair := _pair()
	var c := SimPeople.create(w, town, SimPeople.create_household(w, town, "Finch"), Person.Sex.MALE, 30.0, town.center)
	c.pos = Vector2(80, 80)
	var bp := BubblePicker.new()
	var vis := _vis([pair[0].id, pair[1].id, c.id])
	bp.step(w, 0.0, {})
	_event("petition", [c.id])
	bp.step(w, 2.0, vis)
	assert_eq(int(bp.active[0]["pid"]), c.id, "the prayer before small talk")
	assert_eq(str(bp.active[0]["kind"]), "prayer")
	assert_eq(str(bp.active[0]["text"]), "Please hear me", "the prayer's own words")
	var bp2 := BubblePicker.new()
	bp2.step(w, 0.0, {})
	_event("insult", [pair[0].id, pair[1].id])
	_event("petition", [c.id])
	bp2.step(w, 2.0, vis, pair[0].id)
	assert_eq(int(bp2.active[0]["pid"]), pair[0].id, "the selected villager wins the slot")


func test_event_sources() -> void:
	var pair := _pair()
	var a: Person = pair[0]
	var b: Person = pair[1]
	var cases := {"insult": "insult", "nudge": "flirt", "wedding": "wedding", "goal_fulfilled": "dream",
		"petition_answered": "thanks", "petition_expired": "sigh"}
	for k in cases:
		SimEvents.add(w, k, town.id, "x", [a.id, b.id], [], {"thanks": "Thank you!", "sigh": "Nobody listens..."})
		var got := BubblePicker.from_event(w, w.events[-1])
		assert_eq(got.size(), 1, "%s gives a bubble" % k)
		assert_eq(str(got[0]["kind"]), str(cases[k]), "%s -> %s" % [k, cases[k]])
		assert_eq(int(got[0]["pid"]), a.id, "spoken by the first person")
	SimEvents.add(w, "petition_answered", town.id, "x", [a.id], [], {"thanks": "Thank you!"})
	assert_eq(str(BubblePicker.from_event(w, w.events[-1])[0]["text"]), "Thank you!", "the SIM's thanks line")
	var hh := SimPeople.create_household(w, town, "Pair")
	SimLife.move_person(w, a, hh)
	var baby := SimPeople.create(w, town, hh, Person.Sex.FEMALE, 0.0, town.center, true)
	baby.parent_ids = PackedInt32Array([a.id, b.id])
	SimEvents.add(w, "birth", town.id, "born", [baby.id])
	var nb := BubblePicker.from_event(w, w.events[-1])
	assert_eq(str(nb[0]["kind"]), "newborn", "a newborn makes the parent speak")
	assert_eq(int(nb[0]["pid"]), a.id, "the parent, not the baby")
	SimEvents.add(w, "miracle", town.id, "A field was blessed", [], [], {"tile": Vector2i(roundi(a.pos.x), roundi(a.pos.y))})
	var mi := BubblePicker.from_event(w, w.events[-1])
	assert_eq(str(mi[0]["kind"]), "miracle", "a witness reacts to a miracle")


func test_old_events_are_not_replayed() -> void:
	var pair := _pair()
	_event("insult", [pair[0].id, pair[1].id])
	var bp := BubblePicker.new()
	bp.step(w, 0.0, _vis([pair[0].id, pair[1].id]))
	assert_true(bp.pending.is_empty(), "the past stays quiet when the view starts")


func test_line_fn_replaces_and_clips() -> void:
	var pair := _pair()
	var bp := BubblePicker.new()
	var vis := _vis([pair[0].id, pair[1].id])
	bp.step(w, 0.0, {})
	var calls: Array = []
	var fn := func(key: String, kind: String, speaker: int, other: int, fallback: String, _about: String) -> String:
		calls.append([key, kind, speaker, other, fallback])
		return "word ".repeat(40)
	bp.step(w, 1.0, vis, 0, fn)
	assert_eq(calls.size(), 1, "asked once")
	assert_true(str(bp.active[0]["text"]).length() <= BubblePicker.MAX_CHARS, "clipped to %d" % BubblePicker.MAX_CHARS)
	assert_eq(str(calls[0][4]).length() > 0, true, "the template is the fallback")


func test_wrap_breaks_lines_at_words() -> void:
	assert_eq(ValleyBubbles.wrap_text("Busy, busy, always busy."), "Busy, busy, always busy.", "short text stays one line")
	var long := ValleyBubbles.wrap_text("I will not be alone much longer, I can feel it in my bones today")
	for line in long.split("\n"):
		assert_true(line.length() <= ValleyBubbles.LINE_CHARS, "line fits: " + line)
	assert_eq(long.replace("\n", " "), "I will not be alone much longer, I can feel it in my bones today", "no words lost")
	assert_eq(ValleyBubbles.wrap_text(""), "", "empty stays empty")


func test_layer_draws_capped_honours_setting_and_is_cheap() -> void:
	var d := DemoWorld.create(5)
	var t := ValleyTerrain.new()
	t.build(d.world)
	var root := (Engine.get_main_loop() as SceneTree).root
	var pv := ValleyPeople.new()
	root.add_child(pv)
	pv.setup(d.world, t)
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.current = true
	# Everyone stands together and chats near the camera.
	var ids: Array = d.world.people.keys()
	ids.sort()
	var at: Person = d.world.people[ids[0]]
	var k := 0
	for id in ids:
		var p: Person = d.world.people[id]
		p.alive = true
		p.inside = 0
		p.stage = Person.Stage.ADULT
		p.action = "socialize"
		p.pos = at.pos + Vector2(float(k % 8) * 1.5, float(k / 8) * 1.5)
		p.prev_pos = p.pos
		k += 1
	var centre := Vector3(at.pos.x * 2.0 + 6.0, t.height_at(at.pos.x * 2.0 + 6.0, at.pos.y * 2.0 + 6.0), at.pos.y * 2.0 + 6.0)
	cam.position = centre + Vector3(0, 18, 26)
	cam.look_at(centre)
	var b := ValleyBubbles.new()
	root.add_child(b)
	b.setup(d.world, pv)
	var total := 0
	var frames := 0
	for f in 120:
		pv.update(0.5, 1.0 / 60.0, cam.global_position)
		b.update(1.0 / 60.0)
		assert_true(b.shown() <= BubblePicker.MAX_VISIBLE, "never more than the cap on screen")
		total += b.last_usec
		frames += 1
	assert_true(b.shown() >= 1, "people chatting on screen get bubbles (%d people)" % ids.size())
	var screen := root.get_visible_rect().size
	for c in b.get_children():
		var panel := c as PanelContainer
		if panel != null and panel.visible:
			assert_true(panel.size.y < 110.0, "a bubble stays small (%s)" % str(panel.size))
			assert_true(panel.size.x <= 340.0, "a bubble stays narrow (%s)" % str(panel.size))
			if screen.x >= 400.0 and screen.y >= 300.0:
				assert_true(Rect2(Vector2.ZERO, screen).encloses(Rect2(panel.position, panel.size)), "a bubble stays on screen (%s %s in %s)" % [str(panel.position), str(panel.size), str(screen)])
	var avg_ms := float(total) / float(frames) / 1000.0
	assert_true(avg_ms < 0.5, "bubbles cost %.3f ms per frame" % avg_ms)
	ShellPrefs.set_value("gameplay", "bubbles", false)
	for f in 70:
		b.update(1.0 / 60.0)
	assert_eq(b.shown(), 0, "the setting hides them all")
	b.free()
	cam.free()
	pv.free()
	t.free()
