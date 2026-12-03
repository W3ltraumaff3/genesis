extends TestCase
## The F1 Guide and the tutorial menu (tutorial.md §1.1, §4): search, the
## generated building and key topics, chapters named per topic, the guide
## window in the HUD, the main menu's Tutorial entry, the chapter menu and
## the Show tips preference.

const AREAS := ["ui"]


func before_each() -> void:
	TutorialStore.configure(false)
	TutorialData.reset_cache()


func test_search() -> void:
	var all := TutorialData.search("")
	assert_eq(all.size(), TutorialData.guide_topics().size(), "an empty search lists everything")
	var roads := TutorialData.search("road")
	assert_true(not roads.is_empty() and roads[0] == "roads", "title matches first: %s" % [roads])
	assert_has(TutorialData.search("ROAD"), "roads", "case-insensitive")
	assert_has(TutorialData.search("upnp"), "multiplayer_host", "keywords match")
	assert_has(TutorialData.search("faith limit"), "faith", "every word must match")
	assert_true(TutorialData.search("zzqx").is_empty(), "nothing for nonsense")
	assert_has(TutorialData.search("cottage"), "building:cottage", "building topics are searchable")


func test_generated_topics() -> void:
	var cottage := TutorialData.topic("building:cottage")
	assert_eq(str(cottage.get("section", "")), "buildings")
	assert_true(str(cottage.get("text", "")).contains("wood"), "building topic shows the cost: %s" % cottage.get("text", ""))
	var keys := TutorialData.topic("controls")
	var names: Array[String] = []
	for k in keys.get("keys", []):
		names.append(str((k as Array)[0]))
	for want in ["Esc", "F5", "F1", "Space"]:
		assert_has(names, want, "controls list %s" % want)
	assert_has(TutorialData.chapters_for_topic("camera"), "camera", "the camera chapter teaches the camera topic")


func test_guide_window_in_the_hud() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var game: Node = load("res://src/autoload/game.gd").new()
	game.name = "Game"
	tree.root.add_child(game)
	game.call("start_new_world", 192, 7)
	var ui := (load("res://src/ui/game_ui.tscn") as PackedScene).instantiate() as GameUi
	ui.bind_game(game)
	tree.root.add_child(ui)
	ui.tutorial.persist = false
	assert_true(ui.help is GuideWindow, "F1 opens the guide")
	var g := ui.help as GuideWindow
	assert_false(g.visible)
	g.open_topic("faith")
	assert_true(g.visible, "open_topic shows the guide")
	assert_eq(g.current_topic, "faith")
	var hits := g.filter("market")
	assert_has(hits, "market")
	assert_true(g.topic_buttons.has("building:market"), "the list shows search hits")
	assert_false(g.topic_buttons.has("camera"), "and only those")
	g.filter("")
	assert_eq(g.topic_buttons.size(), TutorialData.guide_topics().size(), "every topic listed without a search")
	g.open_topic("no_such_topic")
	assert_eq(g.current_topic, "getting_started", "unknown topics open the start page")
	ui._hotkey(_key(KEY_F1))
	assert_false(g.visible, "F1 closes it again")
	ui.free()
	game.free()


static func _key(code: Key) -> InputEventKey:
	var e := InputEventKey.new()
	e.keycode = code
	e.pressed = true
	return e


func test_main_menu_has_tutorial() -> void:
	var m := MainMenu.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(m)
	assert_true(m.buttons.has("tutorial"), "Tutorial in the main menu")
	var ids: Array = []
	for it in MainMenu.ITEMS:
		ids.append(it[0])
	assert_eq(ids.find("tutorial"), ids.find("new") + 1, "right after New world")
	var got := [""]
	m.action.connect(func(id: String) -> void: got[0] = id)
	(m.buttons["tutorial"] as Button).pressed.emit()
	assert_eq(got[0], "tutorial")
	m.free()


func test_chapter_menu() -> void:
	var d := TutorialMenu.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(d)
	assert_eq(d.play_buttons.size(), TutorialData.chapters().size(), "a Play button per chapter")
	assert_eq(d.start_button.text, "Start from the beginning")
	assert_true(d.reset_button.disabled, "nothing to reset yet")
	TutorialStore.mark_done("camera")
	d.refresh()
	assert_eq(d.start_button.text, "Continue with chapter 2")
	assert_false(d.reset_button.disabled)
	var got := [""]
	d.play_requested.connect(func(id: String) -> void: got[0] = id)
	(d.play_buttons["faith"] as Button).pressed.emit()
	assert_eq(got[0], "faith", "Play picks a chapter")
	d.start_button.pressed.emit()
	assert_eq(got[0], "building", "Continue plays the first chapter not done")
	d._confirm_reset()   # no app: resets at once
	assert_eq(d.start_button.text, "Start from the beginning")
	d.free()


func test_tips_preference_default() -> void:
	assert_true(bool(ShellPrefs.DEFAULTS["gameplay"].get("tips", false)), "tips on by default")
