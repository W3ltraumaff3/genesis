class_name ShellDialog
extends ShellScreen
## A centred parchment dialog over a dimmed scrim: header (title, subtitle,
## close button), scrollable body, footer row of buttons.

var title_text := ""
var subtitle_text := ""
var dialog_width := UiTokens.DIALOG_WIDTH_M
var scrollable := true
var show_close := true
var scrim_color := UiTokens.SCRIM
## > 0: the scrolling body keeps this height (tabbed dialogs don't jump).
var body_height := 0.0

var panel: PanelContainer
var body: VBoxContainer
var footer: HBoxContainer
## Fixed content between the header and the scrolling body (tabs, filters).
var subheader: VBoxContainer
var title_label: Label
var subtitle_label: Label
var close_button: Button
var scroll: ScrollContainer
var _center: CenterContainer
var _head: HBoxContainer


func _ready() -> void:
	_frame()
	build()
	animate_in()
	focus_default.call_deferred()


func _frame() -> void:
	add_child(UiKit.scrim(scrim_color))
	_center = CenterContainer.new()
	_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_center)
	panel = PanelContainer.new()
	panel.custom_minimum_size = Vector2(dialog_width, 0)
	_center.add_child(panel)
	var outer := UiKit.vbox(UiTokens.SPACE_L)
	panel.add_child(outer)
	# Header.
	var head := UiKit.hbox(UiTokens.SPACE_M)
	_head = head
	add_to_group(ToastAvoid.GROUP)
	var titles := UiKit.vbox(2)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_label = UiKit.label(title_text, "HeaderLarge")
	titles.add_child(title_label)
	subtitle_label = UiKit.label(subtitle_text, "Muted", true)
	subtitle_label.visible = subtitle_text != ""
	titles.add_child(subtitle_label)
	head.add_child(titles)
	if show_close:
		close_button = UiKit.icon_button("icon_close", tr("Close (Esc)"), back, "x")
		close_button.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		head.add_child(close_button)
	outer.add_child(head)
	outer.add_child(UiKit.separator(true))
	subheader = UiKit.vbox(UiTokens.SPACE_M)
	subheader.visible = false
	outer.add_child(subheader)
	body = UiKit.vbox(UiTokens.SPACE_L)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if scrollable:
		scroll = ScrollContainer.new()
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		scroll.follow_focus = true
		var pad := UiKit.margin(body, 0, 0, 10, 4)
		pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scroll.add_child(pad)
		outer.add_child(scroll)
	else:
		outer.add_child(body)
	footer = UiKit.hbox(UiTokens.SPACE_M)
	footer.alignment = BoxContainer.ALIGNMENT_END
	outer.add_child(footer)
	resized.connect(_fit)
	_fit.call_deferred()


## The header (global canvas coordinates): toasts stay below it.
func toast_avoid_rect() -> Rect2:
	if panel == null or _head == null:
		return Rect2()
	var p := panel.get_global_rect()
	return Rect2(p.position, Vector2(p.size.x, _head.get_global_rect().end.y - p.position.y))


## Keeps the dialog inside the screen: the body scrolls when it is too tall.
func _fit() -> void:
	if scroll == null or not is_inside_tree():
		return
	var max_h := size.y * 0.9 if size.y > 0 else 900.0
	var chrome := 230.0 + (subheader.get_combined_minimum_size().y + 16.0 if subheader.visible else 0.0)
	var want := body_height if body_height > 0.0 else body.get_combined_minimum_size().y + 8
	scroll.custom_minimum_size = Vector2(0, clampf(want, 60.0, maxf(max_h - chrome, 120.0)))


func refit() -> void:
	_fit.call_deferred()


func set_title(t: String, sub: String = "") -> void:
	title_text = t
	subtitle_text = sub
	if title_label != null:
		title_label.text = t
		subtitle_label.text = sub
		subtitle_label.visible = sub != ""


func animate_in() -> void:
	modulate.a = 0.0
	var t := create_tween().set_parallel(true)
	t.tween_property(self, "modulate:a", 1.0, UiTokens.MEDIUM)
	if panel != null:
		panel.pivot_offset = Vector2(dialog_width * 0.5, 200)
		panel.scale = Vector2(0.97, 0.97)
		t.tween_property(panel, "scale", Vector2.ONE, UiTokens.SLOW).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func add_footer_button(text: String, variation: String, callback: Callable, min_width: int = 150) -> Button:
	var b := UiKit.button(text, variation, callback, min_width)
	footer.add_child(b)
	return b


func add_footer_spacer() -> void:
	footer.add_child(UiKit.spacer())
