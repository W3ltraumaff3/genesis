class_name UiChoiceCards
extends HBoxContainer
## A row of large selectable cards (world size, game mode): title, a short
## description and an optional badge line. Exactly one is selected.

signal changed(id: String)

var value: String = ""
var _cards: Dictionary = {}   ## id -> Button
var _group := ButtonGroup.new()


## options: [{id, title, text, badge?, tooltip?}, ...]
func setup(options: Array, selected: String = "", card_height: int = 132) -> UiChoiceCards:
	add_theme_constant_override("separation", UiTokens.SPACE_M)
	for o in options:
		var id := str(o["id"])
		var b := Button.new()
		b.theme_type_variation = "CardButton"
		b.toggle_mode = true
		b.button_group = _group
		b.focus_mode = Control.FOCUS_ALL
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, card_height)
		b.tooltip_text = str(o.get("tooltip", ""))
		b.pressed.connect(_on_pressed.bind(id))
		var m := UiKit.margin(null, 18, 14, 18, 14)
		m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		m.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var v := UiKit.vbox(4)
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var title := UiKit.label(str(o.get("title", id)), "HeaderSmall")
		title.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(title)
		var text := UiKit.label(str(o.get("text", "")), "Caption", true)
		text.mouse_filter = Control.MOUSE_FILTER_IGNORE
		text.size_flags_vertical = Control.SIZE_EXPAND_FILL
		v.add_child(text)
		if str(o.get("badge", "")) != "":
			var badge := UiKit.label(str(o["badge"]), "KeyHint")
			badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
			badge.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
			v.add_child(badge)
		m.add_child(v)
		b.add_child(m)
		add_child(b)
		_cards[id] = b
	select(selected if _cards.has(selected) else (str(options[0]["id"]) if not options.is_empty() else ""))
	return self


func select(id: String, emit: bool = false) -> void:
	if not _cards.has(id):
		return
	value = id
	# set_pressed_no_signal bypasses the ButtonGroup: release the others ourselves.
	for k in _cards:
		(_cards[k] as Button).set_pressed_no_signal(k == id)
	if emit:
		changed.emit(id)


func card(id: String) -> Button:
	return _cards.get(id)


func _on_pressed(id: String) -> void:
	if id == value:
		return
	value = id
	changed.emit(id)
