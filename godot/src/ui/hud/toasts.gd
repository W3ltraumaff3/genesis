class_name UiToasts
extends VBoxContainer
## Short messages under the top bar (command results, hints). They fade out
## after a few seconds; at most four at a time. While a window is open under
## them the stack starts below its title bar, tabs and toolbar (QA: toasts
## covered the register's title, tabs and filter pills). The same message
## again within its life counts up ("Not enough wood (×3)") instead of
## stacking; messages of one `group` replace each other (slow-downs).
## The stack is in ToastAvoid.GROUP itself, so the shell's toasts stay below.

const LIFETIME := 3.6
const MAX := 4
const TOP := GameUiStyle.HUD_HEIGHT + 14
const HEIGHT := 246

var ui: GameUi


func _ready() -> void:
	name = "Toasts"
	add_to_group(ToastAvoid.GROUP)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 6)
	alignment = BoxContainer.ALIGNMENT_BEGIN
	set_anchors_preset(Control.PRESET_CENTER_TOP)
	anchor_left = 0.5
	anchor_right = 0.5
	offset_left = -320
	offset_right = 320
	offset_top = TOP
	offset_bottom = TOP + HEIGHT


func show_toast(text: String, kind: String = "info", group: String = "") -> void:
	if text.strip_edges() == "":
		return
	# Same message again: count it instead of stacking; same group: replace.
	for c in get_children():
		if c.has_meta("text") and str(c.get_meta("text")) == text:
			var n := int(c.get_meta("count", 1)) + 1
			c.set_meta("count", n)
			c.set_meta("born", Time.get_ticks_msec())
			(c as CanvasItem).modulate.a = 1.0
			_label_of(c).text = "%s (×%d)" % [text, n]
			return
		if group != "" and str(c.get_meta("group", "")) == group:
			c.set_meta("text", text)
			c.set_meta("count", 1)
			c.set_meta("born", Time.get_ticks_msec())
			(c as CanvasItem).modulate.a = 1.0
			_label_of(c).text = text
			return
	while get_child_count() >= MAX:
		var old := get_child(0)
		remove_child(old)
		old.queue_free()
	if kind == "error":
		GameUiStyle.sound("ui_error")
	elif kind == "ok":
		GameUiStyle.sound("ui_confirm")
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var edge := GameUiStyle.LEAF_LIGHT if kind == "ok" else (GameUiStyle.BERRY_LIGHT if kind == "error" else GameUiStyle.GOLD)
	var sb := GameUiStyle.flat(Color(0.13, 0.08, 0.04, 0.94), edge, 0, 12, Vector4(14, 8, 16, 8))
	sb.border_width_left = 4
	p.add_theme_stylebox_override("panel", GameUiStyle.shadowed(sb, 8, Vector2(0, 3)))
	var h := GameUiStyle.hbox(10)
	var icon := TextureRect.new()
	icon.texture = UiIcons.glyph("up" if kind == "ok" else ("x" if kind == "error" else "info"), 40)
	icon.custom_minimum_size = Vector2(20, 20)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	h.add_child(icon)
	var l := GameUiStyle.label(text, "ToastLabel")
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	h.add_child(l)
	p.add_child(h)
	p.set_meta("text", text)
	p.set_meta("group", group)
	p.set_meta("born", Time.get_ticks_msec())
	add_child(p)
	p.modulate.a = 0.0
	var tw := p.create_tween()
	tw.tween_property(p, "modulate:a", 1.0, 0.18)


static func _label_of(toast: Node) -> Label:
	return toast.find_children("*", "Label", true, false)[0] as Label


## The toasts on screen (global canvas coordinates; empty when none), so
## other toast stacks keep clear of them.
func toast_avoid_rect() -> Rect2:
	var r := Rect2()
	for c in get_children():
		var ctl := c as Control
		if ctl == null or ctl.is_queued_for_deletion():
			continue
		r = ctl.get_global_rect() if r.size == Vector2.ZERO else r.merge(ctl.get_global_rect())
	return r


func _process(_delta: float) -> void:
	var top := ToastAvoid.top(self, TOP)
	if absf(offset_top - top) > 0.5:
		offset_top = top
		offset_bottom = top + HEIGHT
	var now := Time.get_ticks_msec()
	for c in get_children():
		var age := float(now - int(c.get_meta("born", now))) / 1000.0
		if age > LIFETIME:
			(c as CanvasItem).modulate.a = clampf(1.0 - (age - LIFETIME) / 0.5, 0.0, 1.0)
			if age > LIFETIME + 0.5:
				remove_child(c)
				c.queue_free()
