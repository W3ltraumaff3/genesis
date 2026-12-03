class_name UiSliderRow
extends HBoxContainer
## Label, slider and a live value readout ("80 %", "1.25x").

signal changed(value: float)

var slider := HSlider.new()
var readout := Label.new()
var format := "%d %%"
var display_scale := 100.0


func setup(title: String, min_v: float, max_v: float, step: float, val: float, fmt: String = "%d %%",
		scale: float = 100.0, label_width: int = 220) -> UiSliderRow:
	format = fmt
	display_scale = scale
	add_theme_constant_override("separation", UiTokens.SPACE_L)
	var l := UiKit.label(title, "Muted")
	l.custom_minimum_size = Vector2(label_width, 0)
	add_child(l)
	slider.min_value = min_v
	slider.max_value = max_v
	slider.step = step
	slider.value = val
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.custom_minimum_size = Vector2(0, 28)
	slider.focus_mode = Control.FOCUS_ALL
	slider.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	slider.value_changed.connect(_on_value)
	add_child(slider)
	readout.custom_minimum_size = Vector2(72, 0)
	readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	readout.theme_type_variation = "HeaderSmall"
	add_child(readout)
	_update()
	return self


func get_value() -> float:
	return slider.value


func set_value_no_signal(v: float) -> void:
	slider.set_value_no_signal(v)
	_update()


func _on_value(v: float) -> void:
	_update()
	changed.emit(v)


func _update() -> void:
	var shown := slider.value * display_scale
	readout.text = format % (int(round(shown)) if format.contains("%d") else shown)
