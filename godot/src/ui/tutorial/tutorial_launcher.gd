class_name TutorialLauncher
extends RefCounted
## Starts tutorial chapters through the normal shell flow (tutorial.md §1.2):
## loading screen, Net.start_solo, Main.generate_world, Main.enter_game. The
## `tutorial` save is removed when the player leaves the tutorial and when
## the chapter menu opens, so it never shows up under Continue or Load.

## The app shell (main.gd) or null.
static func app_node() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.get_first_node_in_group("app_shell") if tree != null else null


static func save_name() -> String:
	return str(TutorialData.world_cfg().get("save_name", "tutorial"))


## Main menu > Tutorial: the chapter menu.
static func open_menu(app: Node) -> TutorialMenu:
	cleanup_save()
	var d := TutorialMenu.new()
	d.play_requested.connect(func(id: String) -> void: start(app, id))
	if app != null and app.has_method("push_screen"):
		app.call("push_screen", d)
	return d


## Plays a chapter in a fresh tutorial valley (its setup), leaving the
## running world first.
static func start(app: Node, chapter_id: String) -> void:
	var ch := TutorialData.chapter(chapter_id)
	if app == null or ch.is_empty() or bool(app.get("busy")):
		return
	if int(app.get("state")) == 4:   # Main.State.GAME
		app.call("leave_to_menu", false)
	_hook_exit(app)
	app.set("busy", true)
	var setup := str(ch.get("setup", "wagon"))
	TutorialSession.request(chapter_id, setup, save_name())
	TutorialStore.set_last(chapter_id)
	app.call("close_all_screens")
	var ls: LoadingScreen = app.call("show_loading", TranslationServer.translate("Tutorial"),
			TranslationServer.translate(str(ch.get("title", ""))))
	ls.set_progress(0.04, TranslationServer.translate("Preparing the practice valley ..."))
	var tree := app.get_tree()
	await tree.process_frame
	await tree.process_frame
	var player := ShellApi.player_name()
	if player == "":
		player = TranslationServer.translate("Player")
	app.call("begin_session", "solo", player, {}, true)
	var pid := ShellApi.local_player_id()
	var cfg := TutorialData.world_cfg()
	var main_app: Variant = app
	var w: Object = await main_app.generate_world(int(cfg.get("size", 192)), int(cfg.get("seed", 4711)), "solo",
			[{"id": pid, "name": player}], TutorialWorld.preset_for(setup), save_name())
	if not (w is World):
		ShellApi.call_on("Net", "leave", ["failed"])
		TutorialSession.clear()
		app.set("busy", false)
		app.call("leave_to_menu", false)
		app.call("show_message", TranslationServer.translate("The tutorial could not start"),
				TranslationServer.translate("World generation is not available in this build."))
		return
	TutorialWorld.apply_setup(w as World, setup, pid)
	var g := ShellApi.game()
	if g != null and "difficulty" in g:
		g.set("difficulty", (w as World).difficulty)
	await main_app.enter_game()
	app.set("busy", false)


## Leaves the tutorial world (not saved) and opens the chapter menu again.
static func to_menu(app: Node, open_chapters: bool = true) -> void:
	if app == null:
		return
	app.call("leave_to_menu", false)
	TutorialSession.clear()
	cleanup_save()
	if open_chapters:
		open_menu(app)


## "Keep playing here": the tutorial valley becomes a normal save.
static func keep_playing() -> void:
	var g := ShellApi.game()
	TutorialSession.clear()
	if g != null and "world_name" in g:
		g.set("world_name", ShellSaves.unique_name(TranslationServer.translate("Tutorial valley")))
		ShellApi.call_on("Game", "save_current")
	cleanup_save()


static func cleanup_save() -> void:
	var save := ShellApi.save()
	var n := save_name()
	var g := ShellApi.game()
	# Never delete the save of the world that is running under that name.
	if g != null and str(g.get("world_name")) == n and g.get("world") != null:
		return
	if save != null and save.has_method("has_world") and bool(save.call("has_world", n)):
		save.call("delete_world", n)


static func _hook_exit(app: Node) -> void:
	var cb := Callable(TutorialLauncher, "_on_game_exited")
	if app.has_signal("game_exited") and not app.is_connected("game_exited", cb):
		app.connect("game_exited", cb)


## Leaving the tutorial world in any way ends the session and removes its save.
static func _on_game_exited() -> void:
	var g := ShellApi.game()
	var running := str(g.get("world_name")) if g != null else ""
	if running == "" or running == save_name():
		TutorialSession.clear()
	cleanup_save()
