class_name UiStepper
extends HBoxContainer
## [ - ]  value  [ + ] integer picker (themed replacement for SpinBox).

signal changed(value: int)

var value: int = 0
var min_value: int = 0
var max_value: int = 100
var _label := Label.new()
var _minus: Button
var _plus: Button


func setup(val: int, min_v: int, max_v: int) -> UiStepper:
	min_value = min_v
	max_value = max_v
	add_theme_constant_override("separation", UiTokens.SPACE_S)
	_minus = UiKit.button("-", "SecondaryButton", step.bind(-1))
	_minus.custom_minimum_size = Vector2(44, 40)
	_plus = UiKit.button("+", "SecondaryButton", step.bind(1))
	_plus.custom_minimum_size = Vector2(44, 40)
	_label.custom_minimum_size = Vector2(56, 0)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.theme_type_variation = "HeaderSmall"
	add_child(_minus)
	add_child(_label)
	add_child(_plus)
	set_value(val)
	return self


func step(delta: int) -> void:
	var before := value
	set_value(value + delta)
	if value != before:
		changed.emit(value)


func set_range(min_v: int, max_v: int) -> void:
	min_value = min_v
	max_value = max_v
	set_value(value)


func set_value(v: int) -> void:
	value = clampi(v, min_value, max_value)
	_label.text = str(value)
	if _minus != null:
		_minus.disabled = value <= min_value
		_plus.disabled = value >= max_value
