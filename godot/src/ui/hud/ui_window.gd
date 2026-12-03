class_name UiWindow
extends Control
## A large in-game window (register, world map, help): parchment panel with
## a title bar and close button. `modal` windows dim the game behind them;
## others leave the inspector on the left visible.

var ui: GameUi
var panel: PanelContainer
var body: VBoxContainer
var title_label: Label
var header: HBoxContainer
var modal := false
var _scrim: ColorRect


func _setup_window(title: String, icon: Texture2D, hotkey: String) -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	add_to_group(ToastAvoid.GROUP)
	_scrim = ColorRect.new()
	_scrim.color = Color(0.09, 0.05, 0.02, 0.45)
	_scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	_scrim.visible = modal
	_scrim.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and (e as InputEventMouseButton).pressed:
			close())
	add_child(_scrim)
	panel = PanelContainer.new()
	panel.theme_type_variation = "GamePanel"
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(panel)
	var v := GameUiStyle.vbox(10)
	panel.add_child(v)
	header = GameUiStyle.hbox(10)
	if icon != null:
		var ic := TextureRect.new()
		ic.texture = icon
		ic.custom_minimum_size = Vector2(32, 32)
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		header.add_child(ic)
	title_label = GameUiStyle.label(title, "PanelTitle")
	title_label.add_theme_font_size_override("font_size", 30)
	header.add_child(title_label)
	header.add_child(GameUiStyle.spacer())
	if hotkey != "":
		header.add_child(GameUiStyle.label(hotkey, "KeyHint"))
	header.add_child(GameUiStyle.button("✕", "GhostButton", close, tr("Close (Esc)")))
	v.add_child(header)
	body = GameUiStyle.vbox(10)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(body)


## The title bar and the controls right under it: tab bar and the open
## tab's toolbar (global canvas coordinates). Toasts stay below them (QA:
## toasts covered the register's People/Households tabs and filter pills).
func toast_avoid_rect() -> Rect2:
	if panel == null or header == null or not visible:
		return Rect2()
	var p := panel.get_global_rect()
	var bottom := maxf(header.get_global_rect().end.y, chrome_bottom(body))
	# Never push toasts into the lower half of a window.
	bottom = minf(bottom, p.position.y + p.size.y * 0.5)
	return Rect2(p.position, Vector2(p.size.x, bottom - p.position.y))


## Lower edge (global) of the leading controls of `c`: a tab bar (and the
## open tab's own leading controls), toolbars and filter rows, up to the
## first content that fills the window (a list, a scroll area, anything that
## expands). -INF when there is none.
static func chrome_bottom(c: Control) -> float:
	var bottom := -INF
	if c == null:
		return bottom
	for ch in c.get_children():
		var ctl := ch as Control
		if ctl == null or not ctl.visible:
			continue
		if ctl is TabContainer:
			var tc := ctl as TabContainer
			bottom = maxf(bottom, tc.get_tab_bar().get_global_rect().end.y)
			var page := tc.get_current_tab_control()
			if page != null:
				bottom = maxf(bottom, chrome_bottom(page))
			break
		if ctl is Tree and (ctl as Tree).column_titles_visible:
			# A table's sortable column titles are controls too.
			var tree := ctl as Tree
			var font := tree.get_theme_font("title_button_font")
			var h := font.get_height(tree.get_theme_font_size("title_button_font_size")) if font != null else 24.0
			var sb := tree.get_theme_stylebox("title_button_normal")
			h += sb.get_minimum_size().y if sb != null else 8.0
			var panel_sb := tree.get_theme_stylebox("panel")
			h += panel_sb.get_margin(SIDE_TOP) if panel_sb != null else 0.0
			bottom = maxf(bottom, tree.get_global_rect().position.y + h * tree.get_global_transform().get_scale().y)
			break
		if ctl is Tree or ctl is ScrollContainer or ctl is ItemList or (ctl.size_flags_vertical & Control.SIZE_EXPAND) != 0:
			break
		bottom = maxf(bottom, ctl.get_global_rect().end.y)
	return bottom


## Panel rectangle for the current viewport (override for other layouts).
func _panel_rect(vp: Vector2) -> Rect2:
	var w := minf(1240.0, vp.x - 470.0)
	var top := float(GameUiStyle.HUD_HEIGHT) + 16.0
	return Rect2(vp.x - w - 16.0, top, w, vp.y - top - 90.0)


func _layout() -> void:
	var vp := ui.view_size() if ui != null else get_viewport_rect().size
	var r := _panel_rect(vp)
	# Content wider than the planned rect (narrow screens): grow to the left
	# instead of past the right edge, so the close button stays on screen.
	panel.custom_minimum_size = Vector2.ZERO
	var need := panel.get_combined_minimum_size()
	if need.x > r.size.x:
		var w := minf(need.x, vp.x - 32.0)
		r = Rect2(maxf(16.0, r.end.x - w), r.position.y, w, r.size.y)
	panel.position = r.position
	panel.size = r.size
	panel.custom_minimum_size = r.size


func open(_tab: int = -1) -> void:
	if not visible:
		GameUiStyle.sound("ui_open")
	visible = true
	_layout()
	refresh()


func close() -> void:
	if visible:
		GameUiStyle.sound("ui_close")
	visible = false


func refresh() -> void:
	pass


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and visible and panel != null:
		_layout()
