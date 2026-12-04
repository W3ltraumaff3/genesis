extends TestCase
## Progression UI (ui.md §11): research window, landmark bonus choice, the
## stage-grouped build bar with lock reasons, the home's grow section.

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
	var root := (Engine.get_main_loop() as SceneTree).root
	for type in ["AudioStreamPlayer", "AudioStreamPlayer2D", "AudioStreamPlayer3D"]:
		for n in root.find_children("*", type, true, false):
			n.call("stop")
			n.set("stream", null)
	ui.free()
	game.free()


func _world() -> World:
	return game.get("world")


func test_research_window_lists_and_starts_techs() -> void:
	var t := ui.town()
	t.tier = Town.Tier.HAMLET
	ui.toggle_research()
	assert_true(ui.research.visible, "T opens research")
	ui.research.refresh()
	var buttons := ui.research.find_children("*", "Button", true, false)
	var start: Button = null
	for b in buttons:
		if (b as Button).text == tr("Research") and not (b as Button).disabled:
			start = b
			break
	assert_true(start != null, "a tech can be started")
	start.pressed.emit()
	game.call("step_tick")
	ui.refresh_all()
	assert_false(str(SimProgress.research(t).get("current", "")).is_empty(), "the research command went through")
	assert_true(ui.close_top(), "Esc closes research")
	assert_false(ui.research.visible)


func test_landmark_choice_popup() -> void:
	var w := _world()
	var t := ui.town()
	var lm := SimSetup.place_done(w, t, "founders_totem", t.center, 24)
	assert_true(lm != null, "totem standing")
	ui.refresh_all()
	assert_true(ui.landmark_choice.visible, "the bonus choice pops up for a finished landmark")
	var picks: Array[Button] = []
	for b in ui.landmark_choice.find_children("*", "Button", true, false):
		if (b as Button).text == tr("Choose"):
			picks.append(b)
	assert_eq(picks.size(), 3, "three bonuses")
	picks[1].pressed.emit()
	game.call("step_tick")
	ui.refresh_all()
	assert_false(str(t.landmark_bonus.get("founders_totem", "")).is_empty(), "a bonus was chosen")
	assert_false(ui.landmark_choice.visible, "and the popup closed")
	ui.select_structure(lm.id, false)
	ui.refresh_all()


func test_build_bar_groups_by_stage_and_explains_locks() -> void:
	var t := ui.town()
	ui.build_bar.set_category("industry")
	var labels: Array[String] = []
	# Every stage group is a frame with its stage name above the cards, on one line.
	for g in ui.build_bar._items.get_children():
		var heads := (g as Node).find_children("*", "Label", true, false).filter(func(l: Node) -> bool: return l.has_meta("stage_header"))
		assert_eq(heads.size(), 1, "one header per stage group")
		labels.append((heads[0] as Label).text)
		assert_eq((heads[0] as Label).autowrap_mode, TextServer.AUTOWRAP_OFF, "stage names never break")
	assert_has(labels, GameUiData.tier_name(Town.Tier.VILLAGE), "a stage header for the village group")
	assert_true(ui.build_bar._item_btns.has("factory"), "stage 7-10 buildings show (locked) too")
	assert_has(labels, GameUiData.tier_name(Town.Tier.INDUSTRIAL_CITY), "a stage header for the industrial city group")
	assert_true(BuildBar.is_locked("brickworks", t), "brickworks locked at camp")
	t.tier = Town.Tier.TOWN
	assert_true(BuildBar.lock_text("brickworks", t).contains("research"), "names the research: %s" % BuildBar.lock_text("brickworks", t))
	ui.build_bar.set_category("landmarks")
	assert_true(ui.build_bar._item_btns.has("founders_totem"), "landmarks tab")


func test_home_inspector_offers_upgrade_and_join() -> void:
	var w := _world()
	var t := ui.town()
	var home: Structure = null
	for sid in SimTowns.index(w, t.id)["all"]:
		var s: Structure = w.structures[sid]
		if SimCatalog.is_home(SimCatalog.building(s.type)) and s.state == Structure.State.DONE:
			home = s
			break
	if home == null:
		home = SimSetup.place_done(w, t, "cottage", t.center, 24)
	ui.select_structure(home.id, false)
	ui.refresh_all()
	var texts: Array[String] = []
	for b in ui.inspector.find_children("*", "Button", true, false):
		texts.append((b as Button).text)
	assert_has(texts, tr("Upgrade"), "upgrade button")
	var boxes := ui.inspector.find_children("*", "CheckBox", true, false)
	assert_eq(boxes.size(), 1, "auto-upgrade checkbox")


## Owner playtest: costs ran past the card and pushed icon and name off centre.
## Every building's card content fits its card (names may trim, costs wrap).
func test_build_cards_fit_every_building() -> void:
	var n := 0
	for cat in BuildBar.CATEGORIES:
		ui.build_bar.set_category(cat)
		for id in ui.build_bar._item_btns:
			var btn: Button = ui.build_bar._item_btns[id]["button"]
			var need := (btn.get_child(0) as Control).get_combined_minimum_size()
			var card := btn.custom_minimum_size
			assert_true(need.x <= card.x - 12 and need.y <= card.y - 12, "%s fits its card: %s in %s" % [id, need, card])
			n += 1
	assert_true(n > 40, "all categories checked (%d cards)" % n)
