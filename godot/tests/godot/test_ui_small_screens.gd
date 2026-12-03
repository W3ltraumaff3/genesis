extends TestCase
## Small screens (QA at 1280x720): text stays readable at every common
## resolution, the top bar folds instead of pushing buttons off screen, the
## bottom bars drop their texts so the build bar fits between them, windows
## grow left instead of past the right edge, and toasts never cover an open
## window's title bar, tabs or toolbar, nor each other.

const AREAS := ["ui"]
const RESOLUTIONS: Array[Vector2i] = [Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1920, 1080),
		Vector2i(2560, 1440), Vector2i(3840, 2160)]

var game: Node
var ui: GameUi


func before_each() -> void:
	ShellPrefs.configure(false)
	var tree := Engine.get_main_loop() as SceneTree
	game = load("res://src/autoload/game.gd").new()
	game.name = "Game"
	tree.root.add_child(game)
	game.call("start_new_world", 192, 23, "solo", [1], "big_valley")
	ui = (load("res://src/ui/game_ui.tscn") as PackedScene).instantiate() as GameUi
	ui.bind_game(game)
	tree.root.add_child(ui)
	ui.tutorial.persist = false


func after_each() -> void:
	for type in ["AudioStreamPlayer", "AudioStreamPlayer2D", "AudioStreamPlayer3D"]:
		for n in (Engine.get_main_loop() as SceneTree).root.find_children("*", type, true, false):
			n.call("stop")
			n.set("stream", null)
	ui.free()
	game.free()


## Containers sort on the next frame; tests run synchronously, so sort the
## tree top-down by hand.
static func _sort(n: Node) -> void:
	if n is Container:
		n.notification(Container.NOTIFICATION_SORT_CHILDREN)
	for c in n.get_children():
		_sort(c)


## The UI laid out as on a window of `logical` canvas units (what the
## canvas_items stretch gives the HUD).
func _resize(logical: Vector2) -> void:
	ui.size = logical
	ui.refresh_all()
	ui.powers._layout()
	ui.build_bar._layout()
	_sort(ui)


func test_text_stays_readable_at_every_resolution() -> void:
	for res in RESOLUTIONS:
		var stretch := minf(res.x / 1920.0, res.y / 1080.0)
		var eff := stretch * ShellPrefs.content_scale_for(res, 1.0)
		assert_true(GameUiStyle.FONT_MIN * eff >= 12.99, "%s: smallest text %.1f px" % [res, GameUiStyle.FONT_MIN * eff])
		assert_true(UiTokens.FONT_CAPTION * eff >= 13.9, "%s: captions %.1f px" % [res, UiTokens.FONT_CAPTION * eff])
		assert_true(UiTokens.FONT_BODY * eff >= 17.5, "%s: body %.1f px" % [res, UiTokens.FONT_BODY * eff])
	# 1080p and above keep the player's interface size untouched.
	assert_near(ShellPrefs.content_scale_for(Vector2i(1920, 1080), 1.25), 1.25)
	assert_near(ShellPrefs.content_scale_for(Vector2i(3840, 2160), 1.0), 1.0)
	# The player's choice still counts on small windows.
	assert_true(ShellPrefs.content_scale_for(Vector2i(1280, 720), 1.25) > ShellPrefs.content_scale_for(Vector2i(1280, 720), 1.0))
	var logical := ShellPrefs.logical_size_for(Vector2i(1280, 720), 1.0)
	assert_near(logical.y, 1080.0 * 0.6667 / UiTokens.MIN_EFFECTIVE_SCALE, 1.0, "720p lays out like %s" % logical)
	# Applied to a window, and refitted when it changes size.
	var win := Window.new()
	win.size = Vector2i(1280, 720)
	ShellPrefs.apply_ui_scale(win)
	assert_eq(win.content_scale_mode, Window.CONTENT_SCALE_MODE_CANVAS_ITEMS)
	assert_near(win.content_scale_factor, ShellPrefs.content_scale_for(Vector2i(1280, 720), 1.0), 0.001)
	win.free()
	assert_true(GameUiStyle.theme().get_font_size("font_size", "Hint") >= GameUiStyle.FONT_CAPTION, "key hints are caption sized")


func test_top_bar_folds_to_fit() -> void:
	var narrow := ShellPrefs.logical_size_for(Vector2i(1280, 720), 1.0)
	_resize(narrow)
	var top := ui.hud_top
	var row := top.get_child(0) as Control
	assert_true(ui.top_fit.fold >= 1, "folded at 720p")
	# The speed group keeps every control (lock and skip to morning too).
	for b: Button in [top._lock_btn, top._skip_btn]:
		assert_true(b.is_visible_in_tree(), "%s stays on the bar" % b.tooltip_text)
	for sp in top._speed_btns:
		assert_true((top._speed_btns[sp] as Button).is_visible_in_tree(), "speed %d stays" % sp)
	assert_true(row.get_combined_minimum_size().x <= narrow.x - 28.0, "the row fits: %s of %s" % [row.get_combined_minimum_size().x, narrow.x])
	for b in top.find_children("*", "BaseButton", true, false):
		var r := (b as Control).get_global_rect()
		if (b as Control).is_visible_in_tree():
			assert_true(r.end.x <= narrow.x + 1.0, "top bar button on screen: %s" % r)
	if ui.top_fit.fold >= 4:
		assert_has(str(top._chips["happiness"]["panel"].tooltip_text), "Appeal", "Appeal moves to the tooltip")
	# Wide again: the bar unfolds.
	_resize(Vector2(1920, 1080))
	_resize(Vector2(1920, 1080))
	assert_true(ui.top_fit.fold <= 2, "unfolded at 1080p (fold %d)" % ui.top_fit.fold)
	assert_true((top._chips["attract"]["panel"] as Control).visible, "Appeal chip back")
	assert_true((top._chips["faith"]["caption"] as Label).visible, "faith income caption shown at 1080p")


func test_bottom_bars_fit_on_narrow_screens() -> void:
	var narrow := ShellPrefs.logical_size_for(Vector2i(1280, 720), 1.0)
	_resize(narrow)
	assert_true(ui.narrow(), "narrow at 720p")
	for b in ui.powers.quick.get_children():
		assert_eq((b as Button).text, "", "quick bar shows icons only")
	assert_true(ui.powers.quick_panel.position.x + ui.powers.quick_panel.size.x <= narrow.x, "quick bar on screen")
	# The build bar fits between the corner bars at 720p and 900p (QA: at
	# 1600x900 its labelled tabs covered the last overlay buttons).
	for res in [Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1920, 1080)]:
		var vp := ShellPrefs.logical_size_for(res, 1.0)
		_resize(vp)
		var bar := ui.build_bar
		var left := vp.x * 0.5 + bar.offset_left
		var right := vp.x * 0.5 + bar.offset_right
		assert_true(bar.offset_right - bar.offset_left >= bar.get_combined_minimum_size().x - 1.0, "%s: no squeezed bar" % res)
		assert_true(left >= ui.overlay_bar.strip_right(), "%s: build bar right of the overlay strip: %s vs %s" % [res, left, ui.overlay_bar.strip_right()])
		assert_true(right <= ui.powers.quick_panel.position.x, "%s: build bar left of the quick bar: %s vs %s" % [res, right, ui.powers.quick_panel.position.x])
	_resize(Vector2(1920, 1080))
	assert_false(ui.narrow())
	assert_eq((ui.powers.quick.get_child(0) as Button).text, "Register", "texts back at 1080p")


func test_windows_grow_left_on_narrow_screens() -> void:
	var narrow := ShellPrefs.logical_size_for(Vector2i(1280, 720), 1.0)
	_resize(narrow)
	ui.toggle_register(0)
	ui.register.people.rebuild()
	ui.register._layout()
	var p := ui.register.panel
	assert_true(p.position.x + p.size.x <= narrow.x - 15.0, "register inside the screen: %s + %s" % [p.position.x, p.size.x])
	assert_true(p.position.x >= 15.0, "and not past the left edge")
	ui.register.close()


## QA: at 720p toasts covered the register's title (and its close button).
func test_toasts_stay_below_open_window_titles() -> void:
	_resize(Vector2(1920, 1080))
	ui.toast("Saved Meadowbrook", "ok")
	ui.toasts._process(0.0)
	assert_eq(ui.toasts.offset_top, float(UiToasts.TOP), "under the top bar while nothing is open")
	ui.toggle_register(0)
	_sort(ui.register)
	var title := ui.register.toast_avoid_rect()
	assert_true(title.size.y > 20.0, "the register has a title bar: %s" % title)
	ui.toasts._process(0.0)
	var top_global := (ui.toasts.get_parent() as CanvasItem).get_global_transform() * Vector2(0.0, ui.toasts.offset_top)
	assert_true(top_global.y >= title.end.y, "toasts start below the title bar: %s vs %s" % [top_global.y, title.end.y])
	# Screenshot QA: toasts sat on the register's People/Households tabs and
	# filter pills. They start below those too.
	var tab_bar := ui.register.tabs.get_tab_bar().get_global_rect()
	assert_true(top_global.y >= tab_bar.end.y, "below the tabs: %s vs %s" % [top_global.y, tab_bar.end.y])
	var pills := (ui.register.people.get_child(0) as Control).get_global_rect()
	assert_true(top_global.y >= pills.end.y, "below the filter pills: %s vs %s" % [top_global.y, pills.end.y])
	var table := ui.register.people.tree.get_global_rect()
	assert_true(top_global.y >= table.position.y + 20.0, "and below the table's column titles: %s vs %s" % [top_global.y, table.position.y])
	var panel := ui.register.panel.get_global_rect()
	assert_true(top_global.y <= panel.position.y + panel.size.y * 0.5, "but in the upper half of the window")
	ui.register.close()
	ui.toasts._process(0.0)
	assert_eq(ui.toasts.offset_top, float(UiToasts.TOP), "back under the top bar")
	# The shell's toast stack avoids a dialog's header the same way.
	var stack := ToastStack.new()
	var dlg := ShellDialog.new()
	dlg.title_text = "Settings"
	dlg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var host := Control.new()
	host.size = Vector2(1376, 774)
	(Engine.get_main_loop() as SceneTree).root.add_child(host)
	host.add_child(dlg)
	host.add_child(stack)
	for c: Control in [dlg, stack]:
		c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dlg.body.add_child(Control.new())
	_sort(host)
	dlg.panel.position = Vector2(300, 40)
	_sort(dlg.panel)
	var head := dlg.toast_avoid_rect()
	assert_true(head.size.y > 20.0, "the dialog has a header: %s" % head)
	stack.toast("Saved", "success")
	assert_true(stack._list.offset_top >= head.end.y, "shell toasts below the dialog header: %s vs %s" % [stack._list.offset_top, head.end.y])
	host.free()


## Screenshot QA: "Saved Meadowbrook" (shell toasts) lay on top of "Not enough
## wood" (HUD toasts). The shell's stack goes below the HUD's; a repeated
## message counts up instead of stacking; one group keeps one toast.
func test_toast_stacks_do_not_cover_each_other() -> void:
	_resize(Vector2(1920, 1080))
	ui.toast("Not enough wood: the cart needs 30", "error")
	ui.toast("Not enough wood: the cart needs 30", "error")
	ui.toast("Not enough wood: the cart needs 30", "error")
	assert_eq(ui.toasts.get_child_count(), 1, "one toast for the same message")
	var label := UiToasts._label_of(ui.toasts.get_child(0))
	assert_eq(label.text, "Not enough wood: the cart needs 30 (×3)", "counted")
	ui.toast("Slowed down: a birth", "info", "slowed_down")
	ui.toast("Slowed down: a wedding", "info", "slowed_down")
	assert_eq(ui.toasts.get_child_count(), 2, "one slow-down toast")
	assert_eq(UiToasts._label_of(ui.toasts.get_child(1)).text, "Slowed down: a wedding", "the latest reason")
	_sort(ui)
	var hud := ui.toasts.toast_avoid_rect()
	assert_true(hud.size.y > 20.0, "the HUD toasts report where they are: %s" % hud)
	var stack := ToastStack.new()
	ui.add_child(stack)
	stack.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stack.toast("Saved Meadowbrook", "success")
	stack._process(0.0)
	var top := (stack._list.get_parent() as CanvasItem).get_global_transform() * Vector2(0.0, stack._list.offset_top)
	assert_true(top.y >= hud.end.y, "shell toasts below the HUD toasts: %s vs %s" % [top.y, hud.end.y])
	# The HUD stack never avoids itself.
	ui.toasts._process(0.0)
	assert_eq(ui.toasts.offset_top, float(UiToasts.TOP), "HUD toasts stay under the top bar")
	stack.free()


## Coordinator QA, 1280x720 at 125 % / 150 %: the top bar cut off the speed
## buttons and event cards covered the build bar. A big interface size on a
## small window is limited so the HUD keeps UiTokens.MIN_LOGICAL_SIZE, and
## Settings says so.
func test_big_interface_sizes_fit_small_windows() -> void:
	var small := Vector2i(1280, 720)
	assert_eq(ShellPrefs.ui_scale_note(small, 1.0), "", "100 % fits 720p")
	assert_near(ShellPrefs.effective_ui_scale(Vector2i(1920, 1080), 1.25), 1.25, 0.001, "1080p keeps 125 %")
	assert_eq(ShellPrefs.ui_scale_note(Vector2i(1920, 1080), 1.25), "")
	assert_near(ShellPrefs.effective_ui_scale(Vector2i(1920, 1080), 1.5), 1.405, 0.002, "1080p allows 140 %")
	assert_has(ShellPrefs.ui_scale_note(Vector2i(1920, 1080), 1.5), "140 %")
	assert_near(ShellPrefs.content_scale_for(Vector2i(3840, 2160), 1.25), 1.25, 0.001, "4K keeps 125 %")
	for us in [1.25, 1.5]:
		var logical := ShellPrefs.logical_size_for(small, us)
		assert_true(logical.x >= UiTokens.MIN_LOGICAL_SIZE.x and logical.y >= UiTokens.MIN_LOGICAL_SIZE.y,
				"%d %%: lays out at %s" % [int(us * 100), logical])
		assert_has(ShellPrefs.ui_scale_note(small, us), "100 %", "%d %%: Settings names the limit" % int(us * 100))
		# Still readable: never below the 100 % floor.
		assert_true(ShellPrefs.content_scale_for(small, us) >= ShellPrefs.content_scale_for(small, 1.0))
		_resize(logical)
		_resize(logical)
		var top := ui.hud_top
		var row := top.get_child(0) as Control
		assert_true(row.get_combined_minimum_size().x <= logical.x - 28.0, "%d %%: the top row fits (%s)" % [int(us * 100), row.get_combined_minimum_size().x])
		for b: Button in [top._lock_btn, top._skip_btn]:
			assert_true(b.is_visible_in_tree(), "%s stays on the bar" % b.tooltip_text)
		for b in top.find_children("*", "BaseButton", true, false):
			if (b as Control).is_visible_in_tree():
				assert_true((b as Control).get_global_rect().end.x <= logical.x + 1.0, "top bar button on screen")
		# The side columns end above the build bar where they reach over it.
		ui._fit_columns()
		var bar_left := logical.x * 0.5 + ui.build_bar.offset_left
		var bar_right := logical.x * 0.5 + ui.build_bar.offset_right
		var bar_top := logical.y + ui.build_bar.offset_top
		if bar_right > logical.x + ui.right_column.offset_left:
			assert_true(logical.y + ui.right_column.offset_bottom <= bar_top, "right column ends above the build bar")
		if bar_left < ui.left_column.offset_right:
			assert_true(logical.y + ui.left_column.offset_bottom <= bar_top, "left column ends above the build bar")
		# The Miracles panel keeps its header on screen above the quick bar.
		ui.powers.visible = true
		ui.powers._layout()
		assert_true(ui.powers.position.y >= 0.0, "Miracles panel top on screen: %s" % ui.powers.position.y)
		assert_true(ui.powers.position.y + ui.powers.size.y <= ui.powers.quick_panel.position.y, "and above the quick bar")
		ui.powers.visible = false
