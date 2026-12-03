class_name SplashScreen
extends ShellScreen
## Opening title: the valley art fades up behind a golden "GENESIS" and the
## tagline, then hands over to the main menu. Any key, click or controller
## button skips it.

signal finished

var duration := 3.2
var _done := false
var _title: Label
var _tagline: Label
var _backdrop: ArtBackdrop
var _black: ColorRect


func build() -> void:
	_backdrop = ArtBackdrop.new()
	_backdrop.art = "menu"
	_backdrop.zoom_from = 1.18
	_backdrop.zoom_to = 1.22
	_backdrop.parallax_px = 0.0
	add_child(_backdrop)
	add_child(UiKit.scrim(Color(0.06, 0.03, 0.01, 0.42)))
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var v := UiKit.vbox(UiTokens.SPACE_S)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	center.add_child(v)
	_title = UiKit.label("GENESIS", "TitleLabel")
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_font_size_override("font_size", 132)
	_title.add_theme_color_override("font_color", UiTokens.GOLD_BRIGHT)
	v.add_child(_title)
	var orn := UiKit.separator(true)
	orn.custom_minimum_size = Vector2(420, 0)
	orn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(orn)
	_tagline = UiKit.label(tr("Build, they live."), "HeaderMedium")
	_tagline.add_theme_color_override("font_color", UiTokens.CREAM)
	_tagline.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_tagline)
	_black = ColorRect.new()
	_black.color = Color.BLACK
	_black.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_black)


func animate_in() -> void:
	_title.modulate.a = 0.0
	_tagline.modulate.a = 0.0
	_title.pivot_offset = Vector2(400, 70)
	_title.scale = Vector2(0.94, 0.94)
	var t := create_tween()
	t.tween_property(_black, "color:a", 0.0, 1.1)
	t.parallel().tween_property(_title, "modulate:a", 1.0, 1.4).set_delay(0.3)
	t.parallel().tween_property(_title, "scale", Vector2.ONE, 2.4).set_delay(0.3).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	t.parallel().tween_property(_tagline, "modulate:a", 1.0, 1.0).set_delay(1.2)
	t.tween_interval(maxf(duration - 2.4, 0.2))
	t.tween_callback(finish)


func _unhandled_input(event: InputEvent) -> void:
	if _done:
		return
	if (event is InputEventKey or event is InputEventMouseButton or event is InputEventJoypadButton) and event.is_pressed():
		get_viewport().set_input_as_handled()
		finish()


func back() -> bool:
	finish()
	return true


func finish() -> void:
	if _done:
		return
	_done = true
	finished.emit()
	close()


func close() -> void:
	if _closing:
		return
	_closing = true
	release_mouse()
	closed.emit()
	if not is_inside_tree():
		queue_free()
		return
	var t := create_tween()
	t.tween_property(self, "modulate:a", 0.0, UiTokens.FADE)
	t.tween_callback(queue_free)
