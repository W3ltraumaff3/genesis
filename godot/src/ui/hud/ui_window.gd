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


## The title bar (global canvas coordinates): toasts stay below it.
func toast_avoid_rect() -> Rect2:
	if panel == null or header == null or not visible:
		return Rect2()
	var p := panel.get_global_rect()
	return Rect2(p.position, Vector2(p.size.x, header.get_global_rect().end.y - p.position.y))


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
