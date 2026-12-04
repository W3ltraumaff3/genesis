class_name ValleyBubbles
extends CanvasLayer
## Speech bubbles above villagers (ui.md §11b): BubblePicker chooses who says
## what every 0.25 s; this layer draws the few active bubbles as small
## parchment panels with a tail, placed each frame above the villager's head
## (Camera3D.unproject_position), fading in, out and with distance. On the
## host the text may come from the AI cache (Ai.bubble_line); clients and
## offline games use templates. Off with ShellPrefs gameplay.bubbles.

const PICK_EVERY_S := 0.25
const MAX_DIST := 70.0
const FADE_FROM := 40.0
const FADE_S := 0.35
const HEAD := 2.35
## Characters per bubble line (text is wrapped by hand, see wrap_text()).
const LINE_CHARS := 30
## Pixels kept free at the screen edges.
const EDGE := 6.0

var world: World
var people: ValleyPeople
var picker := BubblePicker.new()
## The Ai autoload when present (host AI lines), else null.
var ai: Node
var enabled := true
var _pick_timer := 0.0
var _prefs_timer := 0.0
var _now := 0.0
var _pool: Array[PanelContainer] = []
## Microseconds of the last frame's work (benchmarks).
var last_usec := 0


class Tail extends Control:
	## Below the label: the bottom content margin (6) less the border (2), so
	## the tail covers the border where it joins.
	const BOTTOM := 4.0
	var color := Color("#fbf3df")
	var border := Color("#8a6a3a")

	## The panel container stretches this over its content rect, so the
	## tail is drawn below that rect: across the bottom border and out.
	func _draw() -> void:
		var w := size.x
		var y := size.y + BOTTOM
		var pts := PackedVector2Array([Vector2(w * 0.5 - 7, y), Vector2(w * 0.5 + 7, y), Vector2(w * 0.5, y + 9)])
		draw_colored_polygon(pts, color)
		draw_line(pts[1], pts[2], border, 1.5, true)
		draw_line(pts[2], pts[0], border, 1.5, true)


func _ready() -> void:
	layer = 1
	name = "Bubbles"
	for i in BubblePicker.MAX_VISIBLE + 1:
		_pool.append(_make_panel())
	if ai == null and is_inside_tree():
		ai = get_node_or_null("/root/Ai")


func setup(w: World, p: ValleyPeople) -> void:
	world = w
	people = p
	picker.reset()


func _make_panel() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#fbf3df")
	sb.border_color = Color("#8a6a3a")
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 5
	sb.content_margin_bottom = 6
	sb.shadow_color = Color(0, 0, 0, 0.25)
	sb.shadow_size = 3
	panel.add_theme_stylebox_override("panel", sb)
	var label := Label.new()
	label.name = "Text"
	# No autowrap: an autowrapped label in a pooled panel measures its height
	# against a stale width and the panel grows into a tall empty box.
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_color", Color("#3a2a18"))
	label.add_theme_font_size_override("font_size", 15)
	var f := GameUiStyle.font("sans_bold")
	if f != null:
		label.add_theme_font_override("font", f)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(label)
	var tail := Tail.new()
	tail.name = "Tail"
	tail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(tail)
	panel.visible = false
	add_child(panel)
	return panel


## Called by Valley every frame with the real delta.
func update(delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	_now += delta
	_prefs_timer -= delta
	if _prefs_timer <= 0.0:
		_prefs_timer = 1.0
		enabled = bool(ShellPrefs.get_value("gameplay", "bubbles"))
	if world == null or people == null or not enabled:
		_hide_all()
		last_usec = Time.get_ticks_usec() - t0
		return
	var camera: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	if camera == null:
		return
	_pick_timer -= delta
	if _pick_timer <= 0.0:
		_pick_timer = PICK_EVERY_S
		var vis := people.visible_people(MAX_DIST, camera)
		var line_fn := Callable()
		if ai != null and ai.has_method("bubble_line"):
			line_fn = Callable(ai, "bubble_line")
		picker.step(world, _now, vis, people.focused_id(), line_fn)
		picker.retext(line_fn)
	_draw_bubbles(camera)
	last_usec = Time.get_ticks_usec() - t0


func _hide_all() -> void:
	for p in _pool:
		p.visible = false


func _draw_bubbles(camera: Camera3D) -> void:
	var k := 0
	for b in picker.active:
		if k >= _pool.size():
			break
		var head := people.head_position(int(b["pid"]))
		if head == Vector3.INF or not camera.is_position_in_frustum(head):
			continue
		var panel := _pool[k]
		k += 1
		var label := panel.get_node("Text") as Label
		var text := wrap_text(str(b["text"]))
		if label.text != text:
			label.text = text
			panel.reset_size()
			panel.size = panel.get_combined_minimum_size()
		var age := _now - float(b["born"])
		var life := float(b["life"])
		var a := clampf(minf(age / FADE_S, (life - age) / FADE_S), 0.0, 1.0)
		var dist := camera.global_position.distance_to(head)
		a *= clampf(1.0 - (dist - FADE_FROM) / (MAX_DIST - FADE_FROM) * 0.7, 0.3, 1.0)
		panel.modulate = Color(1, 1, 1, a)
		var at := camera.unproject_position(head)
		var pos := Vector2(at.x - panel.size.x * 0.5, at.y - panel.size.y - 12.0 + (1.0 - a) * 6.0)
		var screen := get_viewport().get_visible_rect().size
		pos.x = clampf(pos.x, EDGE, maxf(EDGE, screen.x - panel.size.x - EDGE))
		pos.y = clampf(pos.y, EDGE, maxf(EDGE, screen.y - panel.size.y - EDGE))
		panel.position = pos
		panel.visible = a > 0.01
	for i in range(k, _pool.size()):
		_pool[i].visible = false


## Breaks `text` into lines of at most LINE_CHARS at word boundaries (a word
## longer than a line stays whole).
static func wrap_text(text: String, line_chars: int = LINE_CHARS) -> String:
	var lines: PackedStringArray = []
	var cur := ""
	for word in text.strip_edges().split(" ", false):
		if cur != "" and cur.length() + 1 + word.length() > line_chars:
			lines.append(cur)
			cur = word
		else:
			cur = word if cur == "" else cur + " " + word
	if cur != "":
		lines.append(cur)
	return "\n".join(lines)


## Bubbles drawn right now (tests).
func shown() -> int:
	var n := 0
	for p in _pool:
		if p.visible:
			n += 1
	return n
