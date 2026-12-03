extends TestCase
## Every shell screen builds in the scene tree without engine errors, with
## the real (stub or merged) autoloads and with fakes (docs/specs/ui.md §2).

const AREAS := ["ui"]
const Fakes := preload("res://tests/godot/test_ui_shell_fakes.gd")

var fakes: Fakes


func before_each() -> void:
	fakes = Fakes.new()
	fakes.install()


func after_each() -> void:
	fakes.uninstall()


func _mount(s: Node) -> Node:
	return Fakes.mount(s)


func test_screens_instantiate() -> void:
	var screens: Array = [MainMenu.new(), SplashScreen.new(), NewWorldDialog.new(), JoinDialog.new(), LoadDialog.new(),
			SettingsDialog.new(), LoadingScreen.new(), PauseMenu.new(), LobbyPanel.new(),
			MessageDialog.new().as_confirm("Leave?", "Sure?", "Leave"), MessageDialog.new().as_info("Hello", "World")]
	for s in screens:
		_mount(s)
		assert_true((s as Control).is_inside_tree(), "%s in tree" % (s as Object).get_script().get_global_name())
		assert_true((s as Control).get_child_count() > 0, "%s built children" % (s as Object).get_script().get_global_name())
		Fakes.unmount(s)


func test_screens_without_autoloads() -> void:
	# An empty root: no Game, Net, Session, Settings, Save, Ai.
	var empty := Node.new()
	ShellApi.use_root(empty)
	for s in [MainMenu.new(), NewWorldDialog.new(), JoinDialog.new(), LoadDialog.new(), SettingsDialog.new(),
			LobbyPanel.new(), PauseMenu.new()]:
		_mount(s)
		assert_true((s as Control).get_child_count() > 0, "builds without services")
		Fakes.unmount(s)
	empty.free()
	ShellApi.use_root(fakes.root)


func test_backdrop_and_toasts() -> void:
	var b := ArtBackdrop.new()
	_mount(b)
	b._process(0.1)
	assert_true(b.get_child_count() >= 1, "motes added")
	Fakes.unmount(b)
	var t := ToastStack.new()
	_mount(t)
	for i in 6:
		t.toast("Hello %d" % i, "success")
	assert_true(t.toast_count() <= ToastStack.MAX_TOASTS, "toasts capped")
	t.show_banner("Lost", "Leave")
	assert_true(t.banner_visible())
	assert_eq(t.banner_text(), "Lost")
	t.hide_banner()
	assert_false(t.banner_visible())
	Fakes.unmount(t)


func test_main_scene_boots_to_menu() -> void:
	var main: Node = (load("res://src/main.tscn") as PackedScene).instantiate()
	main.set("valley_scene", "")
	var no_hud: Array[String] = []
	main.set("hud_scenes", no_hud)
	main.set("splash_enabled", false)
	main.set("release_caches_on_exit", false)
	_mount(main)
	assert_true(main.get_node_or_null("WorldRoot") != null, "WorldRoot")
	assert_true(main.get_node_or_null("HudRoot/Hud") is Control, "HudRoot/Hud")
	assert_true(main.get_node_or_null("ShellLayer/ShellRoot") is Control, "ShellRoot")
	assert_true(main.get_node_or_null("OverlayLayer/OverlayRoot") is Control, "OverlayRoot")
	assert_true(main.get("menu") is MainMenu, "main menu shown")
	assert_eq(int(main.get("state")), 2, "state MENU")
	assert_true(main.is_in_group("app_shell"))
	assert_true((main.get_node("HudRoot/Hud") as Control).theme != null, "HUD root carries the theme")
	Fakes.unmount(main)


func test_settings_tabs_switch() -> void:
	var d := SettingsDialog.new()
	_mount(d)
	for t in SettingsDialog.TABS:
		d.show_tab(t[0])
		assert_true((d.pages[t[0]] as Control).visible, "tab %s visible" % t[0])
		for other in d.pages:
			if other != t[0]:
				assert_false((d.pages[other] as Control).visible, "%s hidden while %s shown" % [other, t[0]])
	Fakes.unmount(d)


func test_loading_screen_progress_and_tips() -> void:
	var l := LoadingScreen.new()
	l.set_heading("Willowmere", "Solo")
	_mount(l)
	l.set_progress(0.5, "Half way")
	assert_eq(l.status_label.text, "Half way")
	assert_near(l.progress, 0.5)
	var first := l.current_tip()
	assert_true(first != "", "a tip is shown")
	l._process(0.5)
	assert_true(l.bar.value > 0.0, "bar moves towards the progress")
	assert_true(l.back(), "Esc is swallowed while loading")
	assert_false(l.is_closing(), "loading can't be cancelled with Esc")
	Fakes.unmount(l)


## QA: the splash and loading screens kept their scrims clickable while they
## faded out, so the first click on the main menu (or the HUD) was eaten.
func test_closing_screens_let_clicks_through() -> void:
	for s: ShellScreen in [SplashScreen.new(), LoadingScreen.new(), MessageDialog.new().as_info("Hello", "World")]:
		_mount(s)
		s.close()
		assert_true(s.is_closing())
		var stack: Array[Node] = [s]
		while not stack.is_empty():
			var n: Node = stack.pop_back()
			if n is Control:
				assert_eq((n as Control).mouse_filter, Control.MOUSE_FILTER_IGNORE,
						"%s: %s ignores the mouse while closing" % [s.get_script().get_global_name(), n.get_path()])
			stack.append_array(n.get_children())
		Fakes.unmount(s)
