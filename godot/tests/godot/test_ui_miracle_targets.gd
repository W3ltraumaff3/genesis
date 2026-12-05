extends TestCase
## Miracles on the selected person (ui.md §10 "Targeting a person"): the
## target follows the selection and the chip drops it, Miracles buttons in
## the register and the inspector, person and household powers cast without
## a map click, second targets from lists (nudge partners under SIM's
## courtship rules, feuds to mediate, workplaces to command), the one /
## several / none rule with readable reasons, the chooser popup and its map
## fallback, and the register's Single / Feuding filters.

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


func after_each() -> void:
	_silence_audio((Engine.get_main_loop() as SceneTree).root)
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


## Miracles play sounds; a playback still running at exit keeps its stream alive.
static func _silence_audio(root: Node) -> void:
	for type in ["AudioStreamPlayer", "AudioStreamPlayer2D", "AudioStreamPlayer3D"]:
		for n in root.find_children("*", type, true, false):
			n.call("stop")
			n.set("stream", null)


func _w() -> World:
	return game.get("world")


func _town() -> Town:
	return _w().towns[ui.town_id]


## Commands go to a recording host instead of the game (the same path a
## multiplayer host uses), so the test sees exactly what would be sent.
func _record() -> void:
	rec = RecordingNet.new()
	ui.net = rec


func _sent(type: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for c in rec.sent:
		if str(c.get("type", "")) == type:
			out.append(c)
	return out


func _household(name: String) -> Household:
	return SimPeople.create_household(_w(), _town(), name)


func _person(hh: Household, sex: int, age: float) -> Person:
	return SimPeople.create(_w(), _town(), hh, sex, age, _town().center)


## Everyone already in the valley stops courting (married to nobody but
## leaving is the simplest flag can_court reads), so lists hold only ours.
func _quiet_others() -> void:
	var w := _w()
	for pid in SimTowns.residents(w, ui.town_id):
		(w.people[pid] as Person).leaving = true
	w.mark_people_changed()


func _open() -> void:
	if not ui.powers.visible:
		ui.powers.toggle()
	ui.refresh_all()


# --- target and chip --------------------------------------------------------------------

func test_target_follows_the_selection_and_the_chip_drops_it() -> void:
	var w := _w()
	var ids := SimTowns.residents(w, ui.town_id)
	var a: Person = w.people[ids[0]]
	var b: Person = w.people[ids[1]]
	_open()
	assert_eq(ui.powers.target_pid, 0, "no target at first")
	assert_eq(ui.powers.target_text(), "", "no chip")
	ui.select_person(a.id, false)
	ui.refresh_all()
	assert_eq(ui.powers.target_pid, a.id, "the selected person is the target")
	assert_has(ui.powers.target_text(), GameUiData.display_name(a), "the chip names them")
	# Selecting a building drops the person target.
	var shrine_id := int(SimTowns.index(w, ui.town_id)["all"][0])
	ui.select_structure(shrine_id, false)
	assert_eq(ui.powers.target_pid, 0, "a building is no miracle target")
	ui.select_person(a.id, false)
	ui.powers.clear_target()
	ui.refresh_all()
	assert_eq(ui.powers.target_pid, 0, "✕ drops the target")
	assert_eq(str(ui.selection["kind"]), "person", "the selection stays")
	assert_eq(ui.powers.target_text(), "", "chip hidden")
	# Without a target a person power picks on the map again.
	ui.powers.use("heal")
	assert_eq(ui.tool, "power", "map targeting")
	ui.build_tool.cancel()
	# open_for from the register: closes it, selects and targets.
	ui.powers.visible = false
	ui.toggle_register(0)
	assert_true(ui.register.visible, "register open")
	ui.powers.open_for(b.id)
	assert_true(ui.powers.visible, "panel open")
	assert_false(ui.register.visible, "the register would cover the panel")
	assert_eq(ui.powers.target_pid, b.id, "target set")
	assert_eq(int(ui.selection["id"]), b.id, "and selected")
	# The person dies: the target drops out.
	b.alive = false
	ui.refresh_all()
	assert_eq(ui.powers.target_pid, 0, "the dead are no target")


func test_miracles_buttons_in_register_and_inspector() -> void:
	var w := _w()
	var ids := SimTowns.residents(w, ui.town_id)
	var a: Person = w.people[ids[0]]
	var b: Person = w.people[ids[1]]
	# Inspector.
	ui.select_person(a.id, false)
	ui.refresh_all()
	var mb := ui.inspector.find_child("MiraclesFor", true, false) as Button
	assert_true(mb != null, "the person inspector has a Miracles button")
	mb.pressed.emit()
	assert_true(ui.powers.visible, "it opens the panel")
	assert_eq(ui.powers.target_pid, a.id, "with them as the target")
	# Register row button.
	ui.powers.visible = false
	ui.toggle_register(0)
	ui.refresh_all()
	var pt := ui.register.people
	var item: TreeItem = pt._items.get(b.id)
	assert_true(item != null, "b has a row")
	assert_true(item.get_button_count(PeopleTab.Col.NAME) == 1, "the row has the Miracles button")
	pt._on_button(item, PeopleTab.Col.NAME, PeopleTab.BTN_MIRACLES, MOUSE_BUTTON_LEFT)
	assert_true(ui.powers.visible, "row button opens Miracles")
	assert_eq(ui.powers.target_pid, b.id, "for that person")
	assert_false(ui.register.visible, "register closed")
	# F with the register open brings the panel to the front too.
	ui.powers.visible = false
	ui.toggle_register(0)
	ui.powers.toggle()
	assert_false(ui.register.visible, "opening Miracles closes the register")


# --- person and household powers -------------------------------------------------------

func test_person_powers_cast_on_the_target_without_the_map() -> void:
	_record()
	var w := _w()
	var a: Person = w.people[SimTowns.residents(w, ui.town_id)[0]]
	ui.select_person(a.id, false)
	_open()
	var heal := ui.powers.button("heal")
	assert_false(heal.disabled, "heal applies")
	assert_true((heal.get_node("TargetBadge") as TextureRect).visible, "marked with their portrait")
	assert_has(heal.tooltip_text, GameUiData.display_name(a), "tooltip names the target")
	assert_true(ui.powers.button("bless").get_node_or_null("TargetBadge") == null, "field powers have no badge")
	assert_has(ui.powers.button("bless").tooltip_text, "Picks a target on the map")
	ui.powers.use("heal")
	assert_true(ui.tool != "power", "no map click")
	var sent := _sent("power_heal")
	assert_eq(sent.size(), 1, "heal sent")
	assert_eq(int(sent[0]["person"]), a.id, "on the target")
	assert_eq(int(sent[0]["town"]), a.town_id)
	# Provide uses their household.
	ui.powers.use("provide")
	var pv := _sent("power_provide")
	assert_eq(pv.size(), 1, "provide sent")
	assert_eq(int(pv[0]["household"]), a.household_id, "on the target's household")
	assert_eq(int(pv[0]["amount"]), 10)
	assert_has(ui.powers.button("provide").tooltip_text, "household")
	# Lift a person: the place still comes from the map.
	ui.powers.use("lift")
	assert_eq(ui.tool, "power", "lift picks the place on the map")
	assert_eq(str(ui.build_tool.power.get("target", "")), "tile")
	ui.build_tool.cancel()
	# The tutorial's demonstration keeps the map pick.
	ui.powers.use("inspire", false)
	assert_eq(ui.tool, "power", "direct = false picks on the map")
	ui.build_tool.cancel()


func test_cast_on_the_target_reaches_the_simulation() -> void:
	var w := _w()
	var a: Person = w.people[SimTowns.residents(w, ui.town_id)[0]]
	a.needs["health"] = 30.0
	ui.powers.open_for(a.id)
	ui.powers.use("heal")
	game.call("step_tick")
	assert_true(float(a.needs["health"]) >= 99.0, "healed through the target path")


func test_not_enough_faith_disables_with_the_reason() -> void:
	var w := _w()
	w.faith_pools[1] = 3.0
	var a: Person = w.people[SimTowns.residents(w, ui.town_id)[0]]
	ui.powers.open_for(a.id)
	ui.refresh_all()
	assert_true(ui.powers.button("heal").disabled, "heal disabled")
	assert_has(ui.powers.button("heal").tooltip_text, "Not enough faith")


# --- nudge hearts ----------------------------------------------------------------------

func test_nudge_partners_follow_the_courtship_rules() -> void:
	_quiet_others()
	var w := _w()
	var hh_a := _household("Ashdown")
	var a := _person(hh_a, Person.Sex.FEMALE, 25.0)
	var sib := _person(hh_a, Person.Sex.MALE, 27.0)
	var mum := _person(hh_a, Person.Sex.FEMALE, 50.0)
	a.parent_ids = PackedInt32Array([mum.id])
	sib.parent_ids = PackedInt32Array([mum.id])
	mum.leaving = true
	var b1 := _person(_household("Brook"), Person.Sex.MALE, 30.0)
	var b2 := _person(_household("Cole"), Person.Sex.MALE, 22.0)
	var hh_m := _household("Marsh")
	var m1 := _person(hh_m, Person.Sex.MALE, 35.0)
	var m2 := _person(hh_m, Person.Sex.FEMALE, 33.0)
	m1.partner_id = m2.id
	m2.partner_id = m1.id
	var kid := _person(_household("Dale"), Person.Sex.MALE, 10.0)
	var elder := _person(_household("Elm"), Person.Sex.MALE, 70.0)
	var away := _person(_household("Ford"), Person.Sex.MALE, 28.0)
	away.town_id = 0
	w.mark_people_changed()
	# B2 and A like each other: first.
	SimEcon.add_affection(w, a, b2, 40.0)
	var list := MiracleTargets.nudge_partners(w, a)
	var got: Array = []
	for o in list:
		got.append(int(o["id"]))
	assert_eq(got, [b2.id, b1.id], "only free singles, best affection first: %s" % [got])
	for o in list:
		var q: Person = w.people[int(o["id"])]
		assert_true(SimSocial.can_court(w, q) and not SimSocial.are_kin(a, q), "SIM would let them court")
	assert_false(got.has(sib.id), "no kin")
	assert_false(got.has(m1.id) or got.has(m2.id), "no married")
	assert_false(got.has(kid.id) or got.has(elder.id), "no children or elders")
	assert_false(got.has(away.id), "same town only")
	assert_has(str(list[0]["text"]), "Cole family", "family in the row")
	assert_has(str(list[0]["text"]), "Fond of each other", "affection word")
	assert_has(str(list[1]["text"]), "Also looking", "b1 has no crush yet")
	# B2's crush is A: the hint says so.
	assert_eq(MiracleTargets.looking_hint(w, a, b2), "Sweet on %s" % a.first_name)
	# Disabled reasons for targets who can't court.
	assert_eq(MiracleTargets.court_block(w, m1), "Already married")
	assert_eq(MiracleTargets.court_block(w, kid), "Too young to court")
	assert_eq(MiracleTargets.court_block(w, elder), "Too old to court")
	_record()
	ui.powers.open_for(m1.id)
	ui.refresh_all()
	assert_true(ui.powers.button("nudge").disabled, "married: nudge disabled")
	assert_has(ui.powers.button("nudge").tooltip_text, "Already married")
	ui.powers.open_for(kid.id)
	ui.refresh_all()
	assert_has(ui.powers.button("nudge").tooltip_text, "Too young to court")
	# Several partners: the chooser opens with A's candidates, nothing sent yet.
	ui.powers.open_for(a.id)
	ui.refresh_all()
	assert_false(ui.powers.button("nudge").disabled, "a single with partners")
	assert_has(ui.powers.button("nudge").tooltip_text, "Click to choose (2 options)")
	ui.powers.use("nudge")
	assert_eq(ui.powers.choice_options.size(), 2, "two partners offered")
	assert_has(ui.powers.choice_title, "a match for %s" % a.first_name)
	assert_eq(_sent("power_nudge_hearts").size(), 0, "nothing sent before choosing")
	var menu := ui.powers.choice_menu
	assert_true(menu.item_count >= 4, "header, two rows, map fallback: %d" % menu.item_count)
	assert_true(menu.get_item_index(PowersPanel.CHOICE_MAP) >= 0, "Pick on the map… row")
	ui.powers.choose(1)
	var sent := _sent("power_nudge_hearts")
	assert_eq(sent.size(), 1, "sent after choosing")
	assert_eq(int(sent[0]["person"]), a.id)
	assert_eq(int(sent[0]["other"]), b1.id, "the chosen partner")
	# Only one partner left: used at once.
	b1.partner_id = elder.id
	w.mark_people_changed()
	ui.powers.use("nudge")
	sent = _sent("power_nudge_hearts")
	assert_eq(sent.size(), 2, "one option: auto-picked")
	assert_eq(int(sent[1]["other"]), b2.id)
	# None: disabled with the reason.
	b2.partner_id = mum.id
	w.mark_people_changed()
	ui.refresh_all()
	assert_true(ui.powers.button("nudge").disabled, "nobody free")
	assert_has(ui.powers.button("nudge").tooltip_text, "is free to court")


## Singles of a town linked by road are offered too, their town in the row
## (ui.md §11c); a crush across the road reads "Sweet on".
func test_nudge_partners_include_a_linked_town() -> void:
	var w := SimSetup.start_new_world(192, 36, "coop", [1, 2, 3], "wagon", "normal", true)
	Sim.step(w)
	var a: Town = w.towns[int(w.player_homes[2])]
	var b: Town = w.towns[int(w.player_homes[3])]
	assert_true(SimCrossTown.linked(w, a, b), "linked by road")
	var p: Person = w.people[SimSetup._add_family(w, a, 1, 0).member_ids[0]]
	var q: Person = w.people[SimSetup._add_family(w, b, 1, 0).member_ids[0]]
	SimEcon.add_affection(w, q, p, 40.0)
	var row: Dictionary = {}
	for o in MiracleTargets.nudge_partners(w, p):
		if int(o["id"]) == q.id:
			row = o
	assert_false(row.is_empty(), "the single of the linked town is offered")
	assert_eq(int(row["town"]), b.id, "with their town")
	assert_true(str(row["text"]).begins_with("%s, %d · of %s · " % [GameUiData.display_name(q), GameUiData.age_years(w, q), b.name]),
		"town after the age: %s" % row["text"])
	assert_eq(str(row["hint"]), "Sweet on %s" % p.first_name, "crush across the road")
	# Not linked any more: only the own town.
	b.population = 0
	for o in MiracleTargets.nudge_partners(w, p):
		assert_eq((w.people[int(o["id"])] as Person).town_id, a.id, "own town only when not linked")


func test_nudge_picked_on_the_map_continues_into_the_list() -> void:
	_quiet_others()
	_record()
	var a := _person(_household("Ashdown"), Person.Sex.FEMALE, 25.0)
	var b1 := _person(_household("Brook"), Person.Sex.MALE, 30.0)
	_person(_household("Cole"), Person.Sex.MALE, 22.0)
	_w().mark_people_changed()
	_open()
	ui.powers.use("nudge")
	assert_eq(ui.tool, "power", "no target: the first villager on the map")
	ui.build_tool.cancel()
	ui.powers._cast(PowersPanel.def("nudge"), {"kind": "person", "id": a.id, "tile": Vector2i(a.pos.round())})
	assert_eq(ui.powers.choice_options.size(), 2, "the partner comes from the list")
	# The chooser's map fallback starts the old second pick.
	ui.powers.choose(PowersPanel.CHOICE_MAP)
	assert_eq(ui.tool, "power", "map pick for the partner")
	assert_eq(str(ui.build_tool.power.get("target", "")), "person")
	ui.build_tool.cancel()
	assert_true(b1 != null)


# --- mediate --------------------------------------------------------------------------

func test_mediate_with_zero_one_and_two_feuds() -> void:
	_record()
	var w := _w()
	var hh_a := _household("Ashdown")
	var a := _person(hh_a, Person.Sex.FEMALE, 30.0)
	var hh_b := _household("Brook")
	var b_young := _person(hh_b, Person.Sex.MALE, 20.0)
	var b_old := _person(hh_b, Person.Sex.MALE, 45.0)
	var hh_c := _household("Cole")
	var c := _person(hh_c, Person.Sex.FEMALE, 40.0)
	for pid in w.person_ids():
		(w.people[pid] as Person).devotion[1] = 80.0
	w.mark_people_changed()
	ui.powers.open_for(a.id)
	ui.refresh_all()
	# None.
	assert_true(ui.powers.button("mediate").disabled, "no feud: disabled")
	assert_has(ui.powers.button("mediate").tooltip_text, "No feud")
	# One: the other family is targeted at once, through its eldest adult.
	SimSocial.start_feud(w, hh_a.id, hh_b.id, "insult")
	ui.refresh_all()
	assert_false(ui.powers.button("mediate").disabled, "one feud: enabled")
	assert_eq(MiracleTargets.representative(w, hh_b.id), b_old.id, "the eldest adult speaks for the family")
	ui.powers.use("mediate")
	var sent := _sent("power_mediate")
	assert_eq(sent.size(), 1, "mediated without a choice")
	var f := SimSocial.feud_between(w, hh_a.id, hh_b.id)
	assert_eq(int(sent[0]["feud"]), int(f["id"]), "the feud id")
	assert_eq(int(sent[0]["person"]), a.id)
	assert_eq(int(sent[0]["other"]), b_old.id)
	assert_true(bool(PowersPanel.check_command(w, 1, sent[0])["ok"]), "the sim accepts it")
	# Two: a chooser lists both families (hottest first).
	SimSocial.start_feud(w, hh_a.id, hh_c.id, "theft")
	f["heat"] = 30.0
	ui.refresh_all()
	ui.powers.use("mediate")
	assert_eq(_sent("power_mediate").size(), 1, "nothing sent yet")
	assert_eq(ui.powers.choice_options.size(), 2, "two feuds offered")
	assert_has(str(ui.powers.choice_options[0]["text"]), "The Cole", "hottest feud first")
	assert_has(str(ui.powers.choice_options[0]["text"]), "over a theft", "cause shown")
	assert_has(str(ui.powers.choice_options[1]["text"]), "heat 30", "heat shown")
	ui.powers.choose(0)
	sent = _sent("power_mediate")
	assert_eq(sent.size(), 2)
	assert_eq(int(sent[1]["other"]), c.id, "the Coles' representative")
	# Low trust on one side: shown disabled with the reason, the other auto-picked.
	for pid in hh_c.member_ids:
		(w.people[pid] as Person).devotion[1] = 5.0
	var tc := MiracleTargets.check(w, 1, ui.town_id, PowersPanel.def("mediate"), a.id)
	assert_eq(int(tc["valid"]), 1, "one feud still mediable")
	var low: Dictionary = {}
	for o in tc["options"]:
		if not bool(o["ok"]):
			low = o
	assert_has(str(low.get("reason", "")), "trust", "the low-trust feud says why")
	for pid in hh_b.member_ids:
		(w.people[pid] as Person).devotion[1] = 5.0
	ui.refresh_all()
	assert_true(ui.powers.button("mediate").disabled, "nobody trusts you: disabled")
	assert_has(ui.powers.button("mediate").tooltip_text, "trust")
	assert_true(b_young != null)


func test_mediate_reaches_the_simulation() -> void:
	var w := _w()
	var hh_a := _household("Ashdown")
	var a := _person(hh_a, Person.Sex.FEMALE, 30.0)
	var hh_b := _household("Brook")
	_person(hh_b, Person.Sex.MALE, 45.0)
	for pid in w.person_ids():
		(w.people[pid] as Person).devotion[1] = 80.0
	SimSocial.start_feud(w, hh_a.id, hh_b.id, "insult")
	ui.powers.open_for(a.id)
	ui.powers.use("mediate")
	game.call("step_tick")
	assert_true(SimSocial.feud_between(w, hh_a.id, hh_b.id).is_empty(), "the feud ended")


# --- command ---------------------------------------------------------------------------

func test_command_lists_workplaces() -> void:
	_record()
	var w := _w()
	var t := _town()
	var a := _person(_household("Ashdown"), Person.Sex.FEMALE, 30.0)
	var kid := _person(_household("Dale"), Person.Sex.MALE, 8.0)
	w.mark_people_changed()
	ui.powers.open_for(kid.id)
	ui.refresh_all()
	assert_true(ui.powers.button("command").disabled, "children can't be commanded to work")
	assert_has(ui.powers.button("command").tooltip_text, "can't work")
	var before := MiracleTargets.workplace_options(w, a)
	var field := SimSetup.place_done(w, t, "farm_field", t.center + Vector2i(6, 6), 14)
	var wood := SimSetup.place_done(w, t, "woodcutter", t.center + Vector2i(-6, 6), 16)
	assert_true(field != null and wood != null, "workplaces placed")
	# Fill the field.
	var slots := SimCatalog.job_slots(SimCatalog.building(field.type))
	for pid in SimTowns.residents(w, t.id):
		var q: Person = w.people[pid]
		if q.id != a.id and SimTowns.can_work(q) and SimTowns.workers_of(w, field.id) < slots:
			SimTowns.take_job(w, q, field.id)
	var opts := MiracleTargets.workplace_options(w, a)
	assert_eq(opts.size(), before.size() + 2, "both new workplaces offered")
	var by_id: Dictionary = {}
	for o in opts:
		by_id[int(o["structure"])] = o
	assert_has(str(by_id[field.id]["text"]), "full", "a full workplace says so")
	assert_has(str(by_id[wood.id]["text"]), "free", "open slots shown")
	var first_full := -1
	for i in opts.size():
		if int(opts[i]["used"]) >= int(opts[i]["slots"]) and first_full < 0:
			first_full = i
		if first_full >= 0:
			assert_true(int(opts[i]["used"]) >= int(opts[i]["slots"]), "open slots first")
	ui.powers.open_for(a.id)
	ui.refresh_all()
	ui.powers.use("command")
	assert_eq(ui.powers.choice_options.size(), opts.size(), "the chooser lists the workplaces")
	var idx := -1
	for i in ui.powers.choice_options.size():
		if int(ui.powers.choice_options[i]["structure"]) == wood.id:
			idx = i
	ui.powers.choose(idx)
	var sent := _sent("power_command")
	assert_eq(sent.size(), 1, "command sent")
	assert_eq(int(sent[0]["workplace"]), wood.id, "to the chosen workplace")
	assert_eq(int(sent[0]["person"]), a.id)
	# Their own workplace is not offered.
	SimTowns.take_job(w, a, wood.id)
	for o in MiracleTargets.workplace_options(w, a):
		assert_true(int(o["structure"]) != wood.id, "not their current job")


# --- register filters ------------------------------------------------------------------

func test_register_single_and_feuding_filters() -> void:
	var w := _w()
	var hh_a := _household("Ashdown")
	var a := _person(hh_a, Person.Sex.FEMALE, 25.0)
	var hh_b := _household("Brook")
	var kid := _person(hh_b, Person.Sex.MALE, 8.0)
	w.mark_people_changed()
	assert_true(PeopleTab.matches(w, a, "single", ""), "a single adult")
	assert_false(PeopleTab.matches(w, kid, "single", ""), "a child is not")
	assert_false(PeopleTab.matches(w, a, "feuding", ""), "no feud yet")
	SimSocial.start_feud(w, hh_a.id, hh_b.id, "insult")
	assert_true(PeopleTab.matches(w, a, "feuding", ""), "feuding")
	assert_true(PeopleTab.matches(w, kid, "feuding", ""), "the whole family")
	ui.toggle_register(0)
	ui.register.people.filter = "feuding"
	ui.register.people.rebuild()
	var shown := ui.register.people.filtered_ids(w)
	assert_true(shown.has(a.id) and shown.has(kid.id), "both families listed")
	for pid in shown:
		assert_true(GameUiData.household_feuds(w, (w.people[pid] as Person).household_id) > 0, "only feuding families")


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


# --- lift and move ----------------------------------------------------------------------

func test_lift_and_move_previews_the_real_footprint() -> void:
	_record()
	var w := _w()
	var t := _town()
	t.radius = maxi(t.radius, 24)
	t.tier = maxi(t.tier, int(SimCatalog.building("storehouse").get("tier_index", 0)))   # (a non-square building)
	var depot := SimSetup.place_done(w, t, "storehouse", t.center + Vector2i(-6, -6), t.radius)
	assert_true(depot != null, "a storehouse to lift")
	var dest: Dictionary = SimSetup.find_spot(w, t, "storehouse", t.center + Vector2i(8, 6), t.radius)
	assert_true(bool(dest.get("ok", false)), "a free spot")
	var spot: Vector2i = dest["tile"]
	_open()
	ui.powers._cast(PowersPanel.def("move"), {"kind": "structure", "id": depot.id, "tile": depot.tile})
	assert_eq(ui.tool, "power", "now pick where to set it down")
	var bt := ui.build_tool
	assert_eq(bt.rotation, depot.rotation, "starts as it stands")
	var fp := SimCatalog.footprint(SimCatalog.building("storehouse"), bt.rotation)
	# The cursor is the centre of the footprint, as when placing a new building.
	var cursor := spot + Vector2i((fp.x - 1) / 2, (fp.y - 1) / 2)
	var target: Dictionary = bt._power_target(cursor)
	assert_eq(target["tile"], spot, "the corner follows the footprint")
	assert_true(bool(bt.power_check(target)["ok"]), "free spot: green")
	var other := SimSetup.place_done(w, t, "well", t.center + Vector2i(-6, 6), t.radius)
	assert_false(bool(bt.power_check(bt._power_target(other.tile))["ok"]), "on another building: red")
	# R turns the carried building.
	bt.rotate()
	assert_eq(int(bt._power_target(cursor)["rotation"]), (depot.rotation + 1) % 4, "R rotates")
	bt.rotate(-1)
	bt.hover = cursor
	bt._click(false)
	var sent := _sent("power_move_structure")
	assert_eq(sent.size(), 1, "move sent")
	assert_eq(SimCommands.to_tile(sent[0]["tile"]), spot, "to the previewed corner")
	assert_eq(int(sent[0]["rotation"]), depot.rotation, "with the previewed rotation")


func test_command_order_wish_then_open_jobs_then_full() -> void:
	var w := _w()
	var t := _town()
	t.radius = maxi(t.radius, 24)
	var a := _person(_household("Ashdown"), Person.Sex.FEMALE, 30.0)
	for row: Array in [["woodcutter", Vector2i(-8, 6)], ["farm_field", Vector2i(8, 8)], ["farm_field", Vector2i(10, -8)],
			["workshop", Vector2i(-9, -7)]]:
		assert_true(SimSetup.place_done(w, t, str(row[0]), t.center + (row[1] as Vector2i), t.radius) != null, "%s placed" % row[0])
	# One farm field full, one woodcutter job taken.
	var fields: Array[int] = []
	for sid in SimTowns.index(w, t.id)["workplaces"]:
		if (w.structures[sid] as Structure).type == "farm_field":
			fields.append(int(sid))
	var helpers := [_person(_household("Brook"), Person.Sex.MALE, 30.0), _person(_household("Cole"), Person.Sex.MALE, 30.0)]
	for q: Person in helpers:
		SimTowns.take_job(w, q, fields[0])
	w.mark_people_changed()
	var opts := MiracleTargets.workplace_options(w, a)
	assert_true(opts.size() >= 4, "a few workplaces: %d" % opts.size())
	# Without a wish: open jobs (most first, A-Z within), then full ones A-Z.
	var seen_full := false
	for i in opts.size():
		var o: Dictionary = opts[i]
		var free := int(o["slots"]) - int(o["used"])
		if free <= 0:
			seen_full = true
		else:
			assert_false(seen_full, "open jobs before full ones")
		if i == 0:
			continue
		var prev: Dictionary = opts[i - 1]
		var pf := int(prev["slots"]) - int(prev["used"])
		if free > 0 and pf > 0:
			assert_true(pf > free or (pf == free and str(prev["name"]).naturalnocasecmp_to(str(o["name"])) <= 0),
				"%s (%d) before %s (%d)" % [prev["name"], pf, o["name"], free])
		elif free <= 0 and pf <= 0:
			assert_true(str(prev["name"]).naturalnocasecmp_to(str(o["name"])) <= 0, "full ones A-Z")
	# A work prayer's workplace comes first, marked as their wish.
	var last: Dictionary = opts[opts.size() - 1]
	_town().petitions.append({"id": 9901, "kind": "work", "person": a.id, "household": a.household_id, "state": "open",
		"data": {"target": a.id, "workplace": int(last["structure"]), "had": a.workplace_id}})
	var with_wish := MiracleTargets.workplace_options(w, a)
	assert_eq(int(with_wish[0]["structure"]), int(last["structure"]), "the wish leads")
	assert_true(str(with_wish[0]["text"]).begins_with("Their wish"), "and says so: %s" % with_wish[0]["text"])
