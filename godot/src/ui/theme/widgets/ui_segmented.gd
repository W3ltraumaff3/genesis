class_name UiSegmented
extends HBoxContainer
## A row of pill toggles where exactly one is selected (difficulty, presets,
## settings tabs). Keyboard: left/right moves between pills.

signal changed(id: String)

var value: String = ""
var _buttons: Dictionary = {}   ## id -> Button
var _group := ButtonGroup.new()


## options: [[id, label], ...] or [[id, label, tooltip], ...]
func setup(options: Array, selected: String = "") -> UiSegmented:
	add_theme_constant_override("separation", UiTokens.SPACE_S)
	for o in options:
		var id := str(o[0])
		var b := Button.new()
		b.text = str(o[1])
		b.theme_type_variation = "TabPill"
		b.toggle_mode = true
		b.button_group = _group
		b.focus_mode = Control.FOCUS_ALL
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		if o.size() > 2:
			b.tooltip_text = str(o[2])
		b.pressed.connect(_on_pressed.bind(id))
		add_child(b)
		_buttons[id] = b
	select(selected if selected != "" and _buttons.has(selected) else (str(options[0][0]) if not options.is_empty() else ""))
	return self


func select(id: String, emit: bool = false) -> void:
	if not _buttons.has(id):
		return
	value = id
	# set_pressed_no_signal bypasses the ButtonGroup: release the others ourselves.
	for k in _buttons:
		(_buttons[k] as Button).set_pressed_no_signal(k == id)
	if emit:
		changed.emit(id)


func button(id: String) -> Button:
	return _buttons.get(id)


func set_option_disabled(id: String, disabled: bool) -> void:
	if _buttons.has(id):
		(_buttons[id] as Button).disabled = disabled


func _on_pressed(id: String) -> void:
	if id == value:
		return
	value = id
	changed.emit(id)
