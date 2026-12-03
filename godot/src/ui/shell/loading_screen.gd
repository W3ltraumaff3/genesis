class_name LoadingScreen
extends ShellScreen
## Full-screen loading view with the Flux loading art, the world's name, a
## status line, a progress bar and rotating gameplay tips.
##   set_progress(0.4, tr("Raising the hills ..."))   finish() fades it out.

const TIPS := [
	"Villagers build what you plan: place blueprints and watch them haul wood and stone.",
	"Open the village register with P to see how every person is doing.",
	"A family that has a home, food and work is a happy family. Happy people pray more.",
	"Settler cards show who wants to join. Accept them only when you have room.",
	"Faith pays for miracles. Spend it on a hungry household, or save it for the chapel.",
	"Roads make hauling faster. Keep the storehouse close to where people work.",
	"Children grow up, fall in love and found their own households.",
	"Every problem has a readable cause: hover a mood or a bar to see why.",
	"Press Space to pause and plan. Nothing is lost while you think.",
	"In Co-op valley each god earns their own faith from the people devoted to them.",
	"The world map (M) shows every town, road and trader in the valley.",
	"Villagers remember: a miracle at the right moment is talked about for years.",
]

var heading := ""
var caption := ""
var progress := 0.0
var shown_progress := 0.0
var tip_seconds := 7.0

var backdrop: ArtBackdrop
var bar: ProgressBar
var status_label: Label
var tip_label: Label
var heading_label: Label
var caption_label: Label
var _tip_index := 0
var _tip_time := 0.0
var _rng := RandomNumberGenerator.new()


func build() -> void:
	backdrop = ArtBackdrop.new()
	backdrop.art = "loading" if ArtBackdrop.load_art("loading") != null else "menu"
	backdrop.bottom_shade = 0.95
	backdrop.zoom_from = 1.04
	backdrop.zoom_to = 1.12
	backdrop.drift_seconds = 60.0
	backdrop.parallax_px = 6.0
	add_child(backdrop)

	var bottom := MarginContainer.new()
	bottom.anchor_left = 0.0
	bottom.anchor_right = 1.0
	bottom.anchor_top = 1.0
	bottom.anchor_bottom = 1.0
	bottom.offset_top = -330
	bottom.add_theme_constant_override("margin_left", 160)
	bottom.add_theme_constant_override("margin_right", 160)
	bottom.add_theme_constant_override("margin_bottom", 72)
	bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bottom)
	var v := UiKit.vbox(UiTokens.SPACE_M)
	v.alignment = BoxContainer.ALIGNMENT_END
	bottom.add_child(v)
	heading_label = UiKit.label(heading, "HeaderLarge")
	heading_label.add_theme_color_override("font_color", UiTokens.CREAM)
	heading_label.add_theme_font_size_override("font_size", 52)
	heading_label.add_theme_color_override("font_shadow_color", Color(0.05, 0.02, 0.0, 0.75))
	heading_label.add_theme_constant_override("shadow_offset_y", 3)
	heading_label.add_theme_constant_override("shadow_outline_size", 10)
	v.add_child(heading_label)
	caption_label = UiKit.label(caption, "LabelOnWood")
	caption_label.add_theme_color_override("font_color", UiTokens.CREAM_SOFT)
	v.add_child(caption_label)
	v.add_child(UiKit.gap(UiTokens.SPACE_S))
	bar = ProgressBar.new()
	bar.theme_type_variation = "LoadingBar"
	bar.custom_minimum_size = Vector2(0, 18)
	bar.max_value = 1.0
	bar.step = 0.0
	bar.show_percentage = false
	v.add_child(bar)
	var row := UiKit.hbox(UiTokens.SPACE_M)
	status_label = UiKit.label("", "LabelOnWood")
	status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(status_label)
	v.add_child(row)
	v.add_child(UiKit.gap(UiTokens.SPACE_S))
	var tip_row := UiKit.hbox(UiTokens.SPACE_M)
	var tip_head := UiKit.label(tr("Tip"), "KeyHint")
	tip_head.add_theme_color_override("font_color", UiTokens.GOLD_BRIGHT)
	tip_head.add_theme_stylebox_override("normal", GenesisTheme.flat(Color(0, 0, 0, 0.3), Color(UiTokens.GOLD, 0.6), 1, 5, Vector4(8, 1, 8, 2)))
	tip_head.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	tip_row.add_child(tip_head)
	tip_label = UiKit.label("", "LabelOnWood", true)
	tip_label.add_theme_font_override("font", GenesisTheme.font("serif"))
	tip_label.add_theme_font_size_override("font_size", 22)
	tip_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tip_row.add_child(tip_label)
	v.add_child(tip_row)
	_rng.randomize()
	_tip_index = _rng.randi_range(0, TIPS.size() - 1)
	tip_label.text = tr(TIPS[_tip_index])


func back() -> bool:
	return true   # can't cancel world generation with Esc


func set_heading(title: String, sub: String = "") -> void:
	heading = title
	caption = sub
	if heading_label != null:
		heading_label.text = title
		caption_label.text = sub


## 0..1 progress (the bar eases towards it) and an optional status line.
func set_progress(value: float, status: String = "") -> void:
	progress = clampf(value, 0.0, 1.0)
	if status != "" and status_label != null:
		status_label.text = status


func current_tip() -> String:
	return tip_label.text if tip_label != null else ""


func next_tip() -> void:
	_tip_index = (_tip_index + 1) % TIPS.size()
	_tip_time = 0.0
	if tip_label == null:
		return
	var t := create_tween()
	t.tween_property(tip_label, "modulate:a", 0.0, UiTokens.MEDIUM)
	t.tween_callback(func() -> void: tip_label.text = tr(TIPS[_tip_index]))
	t.tween_property(tip_label, "modulate:a", 1.0, UiTokens.SLOW)


func _process(delta: float) -> void:
	shown_progress = move_toward(shown_progress, progress, delta * 1.6)
	shown_progress = lerpf(shown_progress, progress, clampf(delta * 6.0, 0.0, 1.0))
	if bar != null:
		bar.value = shown_progress
	_tip_time += delta
	if _tip_time >= tip_seconds:
		next_tip()


## Fills the bar and fades out.
func finish() -> void:
	progress = 1.0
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
	t.tween_interval(0.15)
	t.tween_property(self, "modulate:a", 0.0, UiTokens.FADE)
	t.tween_callback(queue_free)
