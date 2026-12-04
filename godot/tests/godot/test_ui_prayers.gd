extends TestCase
## Prayers tab and life goals in the HUD (ui.md §10 "Prayers tab", §11):
## Answer builds the matching miracle with its targets prefilled (the
## prayer's own wish first), nothing is cast before the player picks, the
## pick answers the prayer; deed prayers, disabled reasons, urgency order,
## card art fallbacks, the register's Dream column and the inspector's
## Dream section.

const AREAS := ["ui"]

var game: Node
var ui: GameUi
var rec: RecordingNet


func before_each() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	game = load("res://src/autoload/game.gd").new()
	game.name = "Game"
	tree.root.add_child(game)
	game.call("start_new_world", 192, 95, "solo", [1], "wagon")
	ui = (load("res://src/ui/game_ui.tscn") as PackedScene).instantiate() as GameUi
	ui.bind_game(game)
	tree.root.add_child(ui)
	ui.tutorial.persist = false
	_w().faith_pools[1] = 5000.0
	for pid in SimTowns.residents(_w(), ui.town_id):
		(_w().people[pid] as Person).devotion[1] = 80.0


func after_each() -> void:
	for type in ["AudioStreamPlayer", "AudioStreamPlayer2D", "AudioStreamPlayer3D"]:
		for n in (Engine.get_main_loop() as SceneTree).root.find_children("*", type, true, false):
			n.call("stop")
			n.set("stream", null)
	if ui != null:
		ui.net = null
		ui.free()
		ui = null
	if rec != null:
		rec.free()
		rec = null
	if game != null:
		game.free()
		game = null


func _w() -> World:
	return game.get("world")


func _town() -> Town:
	return _w().towns[ui.town_id]


func _record() -> void:
	rec = RecordingNet.new()
	ui.net = rec


func _person(name: String, sex: int, age: float) -> Person:
	var hh := SimPeople.create_household(_w(), _town(), name)
	var p := SimPeople.create(_w(), _town(), hh, sex, age, _town().center)
	p.devotion[1] = 80.0
	return p


func _quiet_others() -> void:
	for pid in SimTowns.residents(_w(), ui.town_id):
		(_w().people[pid] as Person).leaving = true
	_w().mark_people_changed()


func _petition(kind: String, pid: int) -> Dictionary:
	for c: Array in SimFaith.candidates(_w(), _town()):
		if str(c[0]) == kind and int(c[1]) == pid:
			return SimFaith.add_petition(_w(), _town(), kind, pid, int(c[2]), str(c[3]), c[4])
	return {}


func _open_prayers() -> void:
	if not ui.powers.visible:
		ui.powers.toggle()
	ui.powers._tab_prayers.button_pressed = true
	ui.powers._tab_prayers.pressed.emit()
	ui.refresh_all()


func test_answer_opens_nudge_with_the_suggested_partner() -> void:
	_quiet_others()
	var a := _person("Lark", Person.Sex.FEMALE, 26.0)
	var b := _person("Wren", Person.Sex.MALE, 27.0)
	var c := _person("Finch", Person.Sex.MALE, 29.0)
	a.needs["social"] = 20.0
	SimSocial.rel(a, b.id)["affection"] = 30.0
	SimSocial.rel(b, a.id)["affection"] = 30.0
	var pe := _petition("partner", a.id)
	assert_eq(int(pe["data"]["other"]), b.id, "Wren is the suggested match")
	_open_prayers()
	var btn := ui.powers.find_child("Answer_%d" % int(pe["id"]), true, false) as Button
	assert_true(btn != null, "the prayer row has Answer")
	assert_false(btn.disabled, "it can be answered")
	_record()
	btn.pressed.emit()
	assert_eq(rec.sent.size(), 0, "nothing is cast before the player confirms")
	assert_eq(ui.powers.target_pid, a.id, "the petitioner is the miracle target")
	assert_has(ui.powers.choice_title, "Answer %s's prayer" % a.first_name)
	assert_has(ui.powers.choice_title, "Nudge hearts")
	var first: Dictionary = ui.powers.choice_options[0]
	assert_true(bool(first["suggested"]), "the prayer's wish comes first")
	assert_eq(int(first["cmd"]["other"]), b.id, "with Wren")
	assert_eq(int(first["cmd"]["person"]), a.id, "and Lark")
	assert_eq(int(first["cmd"]["petition"]), int(pe["id"]), "the command names the prayer")
	var others: Array[int] = []
	for o in ui.powers.choice_options:
		others.append(int(o["cmd"]["other"]))
	assert_has(others, c.id, "other matches are offered too")
	ui.powers.choose(0)
	assert_eq(rec.sent.size(), 1, "confirmed: one command")
	assert_eq(str(rec.sent[0]["type"]), "power_nudge_hearts")
	# Through the real game the prayer gets answered.
	ui.net = null
	ui.powers.answer_prayer(int(pe["id"]))
	ui.powers.choose(0)
	game.call("apply_pending")
	assert_eq(str(pe["state"]), "answered", "the prayer is answered")
	assert_true(str(_w().events[-1]["text"]).contains("thanks the god") or SimEvents.count(_w(), "petition_answered") > 0,
		"the villager thanks the god")


func test_answer_heal_is_one_confirm_without_the_map() -> void:
	var a := _person("Ash", Person.Sex.MALE, 40.0)
	a.needs["health"] = 30.0
	var pe := _petition("heal", a.id)
	assert_false(pe.is_empty(), "a heal prayer")
	_record()
	ui.powers.answer_prayer(int(pe["id"]))
	assert_eq(ui.powers.choice_options.size(), 1, "one option")
	assert_eq(str(ui.powers.choice_options[0]["cmd"]["type"]), "power_heal")
	var person := int(ui.powers.choice_options[0]["cmd"]["person"])
	assert_eq(person, int(pe["data"].get("target", a.id)), "heals the sick one")
	var has_map := false
	for i in ui.powers.choice_menu.item_count:
		if ui.powers.choice_menu.get_item_id(i) == PowersPanel.CHOICE_MAP:
			has_map = true
	assert_false(has_map, "no map pick for a one-target answer")
	ui.powers.choose(0)
	assert_eq(str(rec.sent[0]["type"]), "power_heal", "sent after the pick")


func test_answer_feud_and_work_prefill() -> void:
	var a := _person("Oak", Person.Sex.MALE, 45.0)
	var b := _person("Elm", Person.Sex.FEMALE, 44.0)
	b.devotion[1] = 80.0
	SimSocial.start_feud(_w(), a.household_id, b.household_id, "insult")
	var pe := _petition("feud", a.id)
	var plan := MiracleTargets.petition_plan(_w(), 1, ui.town_id, pe)
	assert_eq(str(plan["power"]), "mediate")
	assert_true(bool(plan["ok"]), "mediation possible: %s" % plan["reason"])
	assert_eq(int(plan["options"][0]["cmd"]["feud"]), int(pe["data"]["feud"]), "that feud first")
	var wc := SimSetup.place_done(_w(), _town(), "woodcutter", _town().center, 20)
	var idle := _person("Idle", Person.Sex.MALE, 30.0)
	# Work prayers come only after a whole day without a job (faith_and_goals.md §4a).
	_town().econ["jobless_since"] = {str(idle.id): _w().tick - World.TICKS_PER_DAY}
	var pw := _petition("work", idle.id)
	assert_false(pw.is_empty(), "work prayer")
	plan = MiracleTargets.petition_plan(_w(), 1, ui.town_id, pw)
	assert_eq(str(plan["power"]), "command")
	assert_true(bool(plan["options"][0]["suggested"]), "suggested workplace first")
	assert_eq(int(plan["options"][0]["cmd"]["workplace"]), int(pw["data"]["workplace"]), "the prayer's workplace")
	assert_true(wc != null)


func test_deed_prayers_have_no_answer_button() -> void:
	var a := _person("Camp", Person.Sex.FEMALE, 30.0)
	var pe := SimFaith.add_petition(_w(), _town(), "home", a.id, a.household_id, "We need a roof over our heads")
	var plan := MiracleTargets.petition_plan(_w(), 1, ui.town_id, pe)
	assert_true(bool(plan["deed"]), "answered by building")
	assert_has(str(plan["reason"]), "Answered by building")
	_open_prayers()
	assert_true(ui.powers.find_child("Answer_%d" % int(pe["id"]), true, false) == null, "no Answer button")


func test_bigger_home_prayer_points_at_upgrades() -> void:
	var a := _person("Full", Person.Sex.FEMALE, 30.0)
	var hh: Household = _w().households[a.household_id]
	var home := SimSetup.place_done(_w(), _town(), "cottage", _town().center, 30)
	assert_true(home != null, "a cottage")
	hh.home_id = home.id
	var pe := SimFaith.add_petition(_w(), _town(), "bigger_home", hh.member_ids[0], hh.id, "Our family needs a bigger home")
	var plan := MiracleTargets.petition_plan(_w(), 1, ui.town_id, pe)
	assert_true(bool(plan["deed"]), "answered by a deed")
	assert_has(str(plan["reason"]), "more beds")
	assert_has(str(plan["reason"]), "upgrade")


func test_answer_disabled_without_faith() -> void:
	var a := _person("Ash", Person.Sex.MALE, 40.0)
	a.needs["health"] = 30.0
	var pe := _petition("heal", a.id)
	_w().faith_pools[1] = 0.0
	var plan := MiracleTargets.petition_plan(_w(), 1, ui.town_id, pe)
	assert_false(bool(plan["ok"]), "not affordable")
	assert_has(str(plan["reason"]), "Not enough faith")
	_open_prayers()
	var btn := ui.powers.find_child("Answer_%d" % int(pe["id"]), true, false) as Button
	assert_true(btn != null and btn.disabled, "Answer disabled")
	assert_has(btn.tooltip_text, "Not enough faith", "with the reason")


func test_prayers_sorted_by_urgency() -> void:
	var a := _person("Ash", Person.Sex.MALE, 40.0)
	var b := _person("Bay", Person.Sex.FEMALE, 30.0)
	SimFaith.add_petition(_w(), _town(), "child", b.id, b.household_id, "Bless us with a child", {"target": b.id})
	a.needs["health"] = 30.0
	SimFaith.add_petition(_w(), _town(), "heal", a.id, a.household_id, "Please heal me", {"target": a.id})
	var list := ui.powers.petitions(_w())
	assert_eq(str(list[0]["kind"]), "heal", "most urgent first")


func test_batched_thanks_name_each_villager() -> void:
	var a := _person("Ash", Person.Sex.MALE, 40.0)
	var b := _person("Birch", Person.Sex.FEMALE, 33.0)
	# The second event's text is bare (as a test fixture once had it): the
	# card still names her and quotes her thanks.
	var e1 := {"id": 9001, "kind": "petition_answered", "tick": _w().tick, "town": ui.town_id, "people": [a.id],
		"text": "%s thanks the god: \"Healed!\"" % SimEvents.full_name(a), "data": {"thanks": "Healed!"}}
	var e2 := {"id": 9002, "kind": "petition_answered", "tick": _w().tick, "town": ui.town_id, "people": [b.id],
		"text": "thanks", "data": {"thanks": "You heard me!"}}
	var c1 := EventFeed.from_event(_w(), e1)
	var c2 := EventFeed.from_event(_w(), e2)
	assert_eq(str(c2["title"]), "%s thanks the god: \"You heard me!\"" % SimEvents.full_name(b), "her own words")
	ui.cards.queue.clear()
	ui.cards._enqueue(c1)
	assert_true(ui.cards._merge(c2), "the second thanks joins the first card")
	var text := str(ui.cards.queue[0]["text"])
	assert_true(text.contains(a.first_name) and text.contains("Healed!"), "first line: " + text)
	assert_true(text.contains(b.first_name) and text.contains("You heard me!"), "second line: " + text)
	var e3 := {"id": 9003, "kind": "petition_expired", "tick": _w().tick, "town": ui.town_id, "people": [b.id],
		"text": "x", "data": {"sigh": "Nobody listens."}}
	assert_eq(str(EventFeed.from_event(_w(), e3)["title"]), "%s sighs: \"Nobody listens.\"" % SimEvents.full_name(b), "sighs too")


func test_prayer_card_answers_through_the_card_queue() -> void:
	var a := _person("Ash", Person.Sex.MALE, 40.0)
	a.needs["health"] = 30.0
	var pe := _petition("heal", a.id)
	var card := {"key": "petition:test", "kind": "petition", "town": ui.town_id, "people": [a.id], "title": "x", "text": ""}
	assert_eq(EventCards.PRIORITY["petition"], 2, "prayers come after danger, before big news")
	assert_eq(ui.cards.prayer_of(card), int(pe["id"]), "the card knows its prayer")
	var row := HBoxContainer.new()
	ui.cards._add_actions(card, row)
	var btn := row.find_child("CardAnswer", true, false) as Button
	assert_true(btn != null and not btn.disabled, "the card has Answer")
	_record()
	btn.pressed.emit()
	assert_eq(rec.sent.size(), 0, "nothing cast before the pick")
	assert_eq(str(ui.powers.choice_options[0]["cmd"]["type"]), "power_heal", "the heal miracle is ready")
	row.free()
	var merged := card.duplicate()
	merged["batch"] = ["a", "b"]
	var row2 := HBoxContainer.new()
	ui.cards._add_actions(merged, row2)
	assert_true(row2.find_child("CardAnswer", true, false) == null, "a merged card opens the Prayers tab instead")
	row2.free()


func test_card_art_falls_back_until_painted() -> void:
	var art := EventFeed.art_for("petition_answered")
	assert_true(art == "prayer_answered" or art == "petition", "prayer_answered or its stand-in")
	if UiIcons.card_art("prayer_answered") == null:
		assert_eq(art, "petition", "stand-in while missing")
	var g := EventFeed.art_for("goal_fulfilled")
	assert_true(g == "life_goal" or g == "festival", "life_goal or its stand-in")


func test_register_and_inspector_show_the_dream() -> void:
	var a := _person("Lark", Person.Sex.FEMALE, 26.0)
	SimLifeGoals.offer(_w(), a)
	assert_eq(PeopleTab.goal_text(_w(), a), "Deciding…", "pending offer")
	SimLifeGoals.choose(_w(), a, "own_home", "sim")
	assert_eq(PeopleTab.goal_text(_w(), a), "A home of their own")
	assert_has(PeopleTab.goal_tip(_w(), a), "Dreams of a home of my own")
	ui.toggle_register(0)
	ui.refresh_all()
	var item: TreeItem = ui.register.people._items.get(a.id)
	assert_true(item != null, "row")
	assert_eq(item.get_text(PeopleTab.Col.GOAL), "A home of their own", "Dream column")
	ui.register.close()
	ui.select_person(a.id, false)
	ui.refresh_all()
	var sec := ui.inspector.find_child("DreamText", true, false) as Label
	assert_true(sec != null, "inspector Dream section")
	assert_has(sec.text, "a home of my own")


class RecordingNet extends Node:
	var sent: Array[Dictionary] = []

	func is_host() -> bool:
		return true

	func is_client() -> bool:
		return false

	func is_online() -> bool:
		return true

	func local_player_id() -> int:
		return 1

	func submit_command(cmd: Dictionary) -> int:
		sent.append(cmd.duplicate(true))
		return sent.size()
