extends TestCase
## In-game UI against a real world: every panel instantiates and refreshes,
## inspector views, overlays, windows, and 200 simulated ticks with the UI
## attached produce no script errors.

const AREAS := ["ui"]

var game: Node
var ui: GameUi


func before_each() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	game = load("res://src/autoload/game.gd").new()
	game.name = "Game"
	tree.root.add_child(game)
	game.call("start_new_world", 192, 7)
	ui = (load("res://src/ui/game_ui.tscn") as PackedScene).instantiate() as GameUi
	ui.bind_game(game)
	tree.root.add_child(ui)
	ui.tutorial.persist = false
	ui.tutorial.on_world_started()


func after_each() -> void:
	silence_audio((Engine.get_main_loop() as SceneTree).root)
	ui.free()
	game.free()


## A sound still playing when the test process quits keeps its stream alive.
static func silence_audio(root: Node) -> void:
	for type in ["AudioStreamPlayer", "AudioStreamPlayer2D", "AudioStreamPlayer3D"]:
		for n in root.find_children("*", type, true, false):
			n.call("stop")
			n.set("stream", null)


func _world() -> World:
	return game.get("world")


func test_scene_instantiates_with_every_panel() -> void:
	assert_true(ui != null, "game_ui.tscn instantiates as GameUi")
	for p in [ui.hud_top, ui.alerts, ui.goals_panel, ui.powers, ui.toasts, ui.build_bar, ui.inspector, ui.register,
			ui.cards, ui.overlay_bar, ui.world_map, ui.tutorial, ui.help, ui.ghost, ui.build_tool]:
		assert_true(p != null and (p as Node).is_inside_tree(), "panel in tree: %s" % p)
	assert_true(ui.town_id != 0, "a town is selected")
	ui.refresh_all()
	var s := ui.summary()
	assert_true(int(s["people"]) >= 5, "wagon start has people: %s" % s["people"])
	assert_true(ui.tutorial.visible, "tutorial shows on a fresh wagon start")
	assert_true(ui.theme != null, "theme applied")


## SIM: the Character section printed trait words from the raw temperament,
## so a baby showed traits it does not have yet. Words follow
## SimLife.traits_for (babies none, children their strongest, adults three).
func test_inspector_traits_follow_the_life_stage() -> void:
	var w := _world()
	var t: Town = w.towns[ui.town_id]
	var p: Person = w.people[int(SimTowns.residents(w, t.id)[0])]
	p.temperament = {"diligent": 95, "sociable": 5, "pious": 90, "curious": 10, "kind": 85, "temper": 50}
	for stage in [Person.Stage.BABY, Person.Stage.CHILD, Person.Stage.ADULT]:
		p.stage = stage
		var shown := SimLife.traits_shown(stage)
		var words := Inspector.shown_traits(p)
		assert_eq(words, SimLife.traits_for(p.temperament, stage), "stage %d: the shown traits" % stage)
		assert_true(words.size() <= shown, "stage %d: at most %d words" % [stage, shown])
		assert_true(Inspector.temperament_lines(p).size() <= shown, "stage %d: temperament words limited" % stage)
	p.stage = Person.Stage.BABY
	p.traits.assign(["stubborn", "warm"])   # stale raw list: still hidden for a baby
	assert_eq(SimLife.traits_shown(Person.Stage.BABY), 0, "babies show no traits")
	assert_true(Inspector.shown_traits(p).is_empty(), "no trait words for a baby")
	assert_true(Inspector.temperament_lines(p).is_empty(), "no temperament words for a baby")
	ui.select_person(p.id, false)
	ui.refresh_all()
	assert_true(ui.inspector.find_child("Temperament", true, false) == null, "no temperament line in the baby's inspector")
	for b in ui.inspector.find_children("*", "PanelContainer", true, false):
		if (b as PanelContainer).theme_type_variation == "Badge":
			for l in b.find_children("*", "Label", true, false):
				assert_false(["Stubborn", "Warm", "Hard-working"].has((l as Label).text), "no trait badge for a baby: %s" % (l as Label).text)
	p.stage = Person.Stage.ADULT
	ui.select("", 0)
	ui.select_person(p.id, false)
	ui.refresh_all()
	assert_true(ui.inspector.find_child("Temperament", true, false) != null, "an adult shows their temperament")


func test_inspector_views() -> void:
	var w := _world()
	var t: Town = w.towns[ui.town_id]
	var pid := int(SimTowns.residents(w, t.id)[0])
	ui.select_person(pid, false)
	ui.refresh_all()
	assert_true(ui.inspector.visible, "inspector opens for a person")
	assert_eq(ui.inspector.kind, "person")
	var sid := int(SimTowns.index(w, t.id)["all"][0])
	ui.select_structure(sid, false)
	ui.refresh_all()
	assert_eq(ui.inspector.kind, "structure")
	ui.select("town", t.id)
	ui.refresh_all()
	assert_eq(ui.inspector.kind, "town")
	var hid := (w.people[pid] as Person).household_id
	ui.select("household", hid)
	ui.refresh_all()
	assert_eq(ui.inspector.kind, "household")
	ui.select("", 0)
	assert_false(ui.inspector.visible, "closes with no selection")


func test_chat_fallback_without_ai() -> void:
	var w := _world()
	var pid := int(w.person_ids()[0])
	ui.select_person(pid, false)
	ui.refresh_all()
	var r: Dictionary = await ui.inspector.ask(pid, "How is the harvest?")
	assert_true(str(r.get("text", "")) != "", "fallback answer without the Ai autoload")


func test_windows_and_overlays() -> void:
	ui.toggle_register(0)
	assert_true(ui.register.visible, "register opens")
	for i in 3:
		ui.register.tabs.current_tab = i
		ui.register.refresh()
	assert_true(ui.register.people.tree.get_root().get_child_count() > 0, "people rows")
	ui.toggle_world_map()
	assert_true(ui.world_map.visible and not ui.register.visible, "map replaces the register")
	ui.world_map.refresh()
	ui.world_map.close()
	for k in OverlayGrids.KINDS:
		ui.overlay_bar.set_overlay(k)
		ui.overlay_bar.refresh()
		assert_eq(ui.overlay_bar.current, k)
	ui.overlay_bar.set_overlay("")
	ui.powers.toggle()
	assert_true(ui.powers.visible, "miracles panel opens")
	ui.powers.refresh()
	ui.help.visible = true
	assert_true(ui.close_top(), "Esc closes the help")
	assert_false(ui.help.visible)


func test_hotkeys_and_speed() -> void:
	var k := InputEventKey.new()
	k.pressed = true
	k.keycode = KEY_3
	ui._unhandled_input(k)
	assert_eq(int(game.get("speed")), 5, "3 sets 5x")
	k.keycode = KEY_SPACE
	ui._unhandled_input(k)
	assert_eq(int(game.get("speed")), 0, "space pauses")
	ui._unhandled_input(k)
	assert_eq(int(game.get("speed")), 5, "space resumes the last speed")
	k.keycode = KEY_P
	ui._unhandled_input(k)
	assert_true(ui.register.visible, "P opens the register")
	k.keycode = KEY_ESCAPE
	ui._unhandled_input(k)
	assert_false(ui.register.visible, "Esc closes it")
	game.call("set_speed", 0)


func test_200_ticks_with_ui_attached() -> void:
	var w := _world()
	var t: Town = w.towns[ui.town_id]
	# Plan a few things through the UI's own command path.
	var spot := SimSetup.find_spot(w, t, "cottage", t.center, 20)
	ui.submit({"type": "place_blueprint", "building": "cottage", "tile": [spot["tile"].x, spot["tile"].y],
		"rotation": spot["rotation"], "town": t.id})
	var spot2 := SimSetup.find_spot(w, t, "farm_field", t.center, 24)
	ui.submit({"type": "place_blueprint", "building": "farm_field", "tile": [spot2["tile"].x, spot2["tile"].y],
		"rotation": spot2["rotation"], "town": t.id})
	ui.toggle_register(0)
	ui.overlay_bar.set_overlay("happiness")
	var pid := int(w.person_ids()[0])
	ui.select_person(pid, false)
	var t0 := w.tick
	for i in 200:
		game.call("step_tick")
		if i % 10 == 0:
			ui.refresh_all()
	ui.select_structure(int(SimTowns.index(w, t.id)["all"][0]), false)
	ui.refresh_all()
	assert_eq(w.tick, t0 + 200)
	assert_true((SimTowns.index(w, t.id)["all"] as Array).size() >= 2, "blueprints placed through the UI")


## QA: the side columns ran under the bottom-corner bars and a settler card
## under the tutorial and goals hung below the screen, its "Welcome them"
## button out of reach.
func test_cards_stay_above_the_quick_bar() -> void:
	ui._process(0.3)
	ui.powers._layout()
	ui._fit_columns()
	var qp := ui.powers.quick_panel
	assert_true(ui.right_column.offset_bottom <= qp.position.y - ui.view_size().y - 9.0,
			"right column ends above the quick bar: %s vs %s" % [ui.right_column.offset_bottom, qp.position.y])
	assert_true(ui.tutorial.visible, "tutorial shown")
	ui.cards.clear_all()
	ui.goals_panel.set_collapsed(false)
	var w := _world()
	SimMigration.make_group(w, w.towns[ui.town_id], w.rng.stream("migration"))
	ui.feed.poll(w)
	assert_eq(ui.cards.shown.size(), 1, "the settler card is shown")
	var card: Dictionary = ui.cards.shown[0]
	# In the game the column grows to fit its children: overflow must come
	# from the room the anchors give, not from the column's own size.
	ui.size = Vector2(1920, 1080)
	assert_true(ui.cards.overflow() > 0.0, "the settler card under tutorial and goals does not fit at 1080p")
	for i in 8:
		ui.cards.refresh()
	assert_true(ui.cards.overflow() <= 0.0 or ui.goals_panel.collapsed, "room made for the decision card (overflow %s)" % ui.cards.overflow())
	assert_eq(ui.cards.shown.size(), 1, "the decision card stays")
	# 0.3.0 playtest: the player unfolds the goals to read them; they must
	# not snap shut again while the card waits.
	if ui.goals_panel.collapsed:
		ui.goals_panel.toggle_collapsed()
	for i in 8:
		ui.cards.refresh()
	assert_false(ui.goals_panel.collapsed, "goals the player unfolded stay open while the card waits")
	ui.cards.dismiss(str(card["key"]))
	ui.cards.refresh()
	assert_false(ui.goals_panel.collapsed, "goals unfold again when the card is gone")


## QA: F1 help left out keys the player guide promises (F5, F11, Delete, Esc).
func test_help_lists_every_game_key() -> void:
	var keys: Array[String] = []
	for k in HelpOverlay.KEYS:
		keys.append(str(k[0]))
	for want in ["Esc", "F5", "F11", "Delete", "Space", "P", "M", "G", "F", "O", "B", "X", "U", "R", "F1"]:
		assert_true(keys.has(want), "help lists %s" % want)


## QA: overflow() compared against the column's own size, but a container
## grows to fit its children, so a tall card never counted as overflowing.
func test_card_overflow_uses_the_columns_room() -> void:
	var holder := Control.new()
	holder.size = Vector2(400, 1000)
	var col := VBoxContainer.new()
	holder.add_child(col)
	var tall := Control.new()
	tall.custom_minimum_size = Vector2(300, 800)
	col.add_child(tall)
	var cards := EventCards.new()
	col.add_child(cards)
	# The room the layout gives (anchors top = bottom = 0): 500 px. The
	# container still grows to its children's 800+ px, as in the game.
	col.offset_top = 0
	col.offset_bottom = 500
	assert_true(col.size.y > 800.0, "the column grew to fit (%s)" % col.size.y)
	assert_true(cards.overflow() > 300.0, "overflow against the room, not the grown size: %s" % cards.overflow())
	holder.free()
