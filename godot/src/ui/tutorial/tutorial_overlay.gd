class_name TutorialOverlay
extends Control
## Draws the tutorial's pointers over the HUD (tutorial.md §1.4.2-1.4.3): a
## pulsing gold outline and a bobbing arrow at the highlighted control, and a
## ring with a label at a spot in the valley ("Place it here"), projected
## through the camera every frame. Mouse transparent; the last child of
## GameUi so it draws above the panels.

const GOLD := Color("#f4cc6c")
const GOLD_DEEP := Color("#a8772a")
const INK := Color(0.16, 0.09, 0.03, 0.85)

var ui: GameUi
## Highlight target id (TutorialTargets) or "".
var target_id := ""
## Returns {tile: Vector2 (top-left), size: Vector2 (tiles), label: String} or {}.
var marker_fn: Callable = Callable()
var _t := 0.0
var _target_rect := Rect2()
var _has_target := false
var _marker: Dictionary = {}
var _was_drawing := false


func _ready() -> void:
	name = "TutorialOverlay"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	z_index = 20
	focus_mode = Control.FOCUS_NONE


func clear() -> void:
	target_id = ""
	marker_fn = Callable()
	_has_target = false
	_marker = {}
	queue_redraw()


func set_target(id: String) -> void:
	target_id = id


func set_marker(fn: Callable) -> void:
	marker_fn = fn


func is_pointing() -> bool:
	return _has_target or not _marker.is_empty()


## The highlighted control right now (null when hidden or none).
func target_control() -> Control:
	return TutorialTargets.resolve(ui, target_id) if target_id != "" else null


func _process(delta: float) -> void:
	_t += delta
	_has_target = false
	if target_id != "" and ui != null:
		var c := target_control()
		if c != null:
			var inv := get_global_transform_with_canvas().affine_inverse()
			_target_rect = inv * c.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, c.size)
			_has_target = _target_rect.size.x > 1.0
	_marker = {}
	if marker_fn.is_valid():
		var m: Variant = marker_fn.call()
		if m is Dictionary:
			_marker = m
	var drawing := _has_target or not _marker.is_empty()
	if drawing or _was_drawing:
		queue_redraw()
	_was_drawing = drawing


func _draw() -> void:
	var pulse := 0.5 + 0.5 * sin(_t * 4.0)
	if not _marker.is_empty():
		_draw_marker(pulse)
	if _has_target:
		_draw_target(pulse)


func _draw_target(pulse: float) -> void:
	var r := _target_rect.grow(4.0 + 3.0 * pulse)
	var col := Color(GOLD, 0.65 + 0.35 * pulse)
	draw_rect(r.grow(3.0), Color(GOLD_DEEP, 0.25 * pulse), false, 6.0)
	draw_rect(r, col, false, 3.0)
	# Arrow from the screen centre's side, bobbing towards the control.
	var vs := size
	var c := r.get_center()
	var dir := (c - vs * 0.5)
	if dir.length() < 1.0:
		dir = Vector2(0, 1)
	dir = dir.normalized()
	# Point along the dominant axis so the arrow never covers the control.
	if absf(dir.x) > absf(dir.y):
		dir = Vector2(signf(dir.x), 0)
	else:
		dir = Vector2(0, signf(dir.y))
	var edge := c - dir * (r.size * 0.5).dot(dir.abs())
	var tip := edge - dir * (8.0 + 10.0 * pulse)
	_arrow(tip, dir, col)


func _arrow(tip: Vector2, dir: Vector2, col: Color) -> void:
	var back := tip - dir * 34.0
	var side := Vector2(-dir.y, dir.x)
	var pts := PackedVector2Array([tip, back + side * 15.0, back + side * 6.0, back - dir * 18.0 + side * 6.0,
		back - dir * 18.0 - side * 6.0, back - side * 6.0, back - side * 15.0])
	var shadow := PackedVector2Array()
	for p in pts:
		shadow.append(p + Vector2(2, 3))
	draw_colored_polygon(shadow, Color(0, 0, 0, 0.35))
	draw_colored_polygon(pts, col)
	pts.append(pts[0])
	draw_polyline(pts, Color(GOLD_DEEP, 0.9), 2.0)


func _draw_marker(pulse: float) -> void:
	if ui == null or ui.ghost == null:
		return
	var tile: Vector2 = _marker.get("tile", Vector2.ZERO)
	var sz: Vector2 = _marker.get("size", Vector2.ONE)
	# tile_to_screen gives viewport pixels; bring them into our canvas.
	var corners: Array[Vector2] = []
	for k: Vector2 in [Vector2(0, 0), Vector2(sz.x, 0), Vector2(sz.x, sz.y), Vector2(0, sz.y)]:
		var p := ui.ghost.tile_to_screen(tile + k - Vector2(0.5, 0.5))
		if p.x < -999.0:
			return
		corners.append(_to_local(p))
	var centre := Vector2.ZERO
	for p in corners:
		centre += p
	centre /= 4.0
	var col := Color(GOLD, 0.55 + 0.45 * pulse)
	var vs := size
	var on_screen := Rect2(Vector2(24, 24), vs - Vector2(48, 48)).has_point(centre)
	if on_screen:
		var poly := PackedVector2Array(corners)
		draw_colored_polygon(poly, Color(GOLD, 0.12 + 0.1 * pulse))
		poly.append(corners[0])
		draw_polyline(poly, col, 3.0)
		var rad := 18.0 + 8.0 * pulse
		draw_arc(centre, rad, 0.0, TAU, 40, col, 3.0)
		_arrow(centre - Vector2(0, rad + 6.0 + 8.0 * pulse), Vector2(0, 1), col)
		_label(centre - Vector2(0, rad + 72.0), str(_marker.get("label", "")))
	else:
		# Off screen: an arrow at the edge, pointing the way.
		var c := centre.clamp(Vector2(48, 96), vs - Vector2(48, 120))
		var dir := (centre - c).normalized()
		if dir == Vector2.ZERO:
			dir = Vector2(0, 1)
		_arrow(c + dir * 20.0, dir, col)
		_label(c - dir * 40.0, str(_marker.get("label", "")))


## Viewport pixels -> this control's coordinates (GameUi may be scaled).
func _to_local(p: Vector2) -> Vector2:
	return get_global_transform_with_canvas().affine_inverse() * p


func _label(at: Vector2, text: String) -> void:
	if text == "":
		return
	var font := get_theme_default_font()
	var fs := 18
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var r := Rect2(at - Vector2(w * 0.5 + 10.0, 15.0), Vector2(w + 20.0, 28.0))
	draw_rect(r, INK, true)
	draw_rect(r, Color(GOLD, 0.8), false, 1.5)
	draw_string(font, Vector2(r.position.x + 10.0, r.position.y + 20.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, GOLD)
