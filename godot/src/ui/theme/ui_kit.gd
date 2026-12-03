class_name UiKit
extends RefCounted
## Small factories so every screen is built the same way (docs/specs/ui.md §4).
## All helpers return plain Godot controls styled by the shared theme through
## `theme_type_variation`.

const T := preload("res://src/ui/theme/ui_tokens.gd")


static func label(text: String, variation: String = "", wrap: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	if variation != "":
		l.theme_type_variation = variation
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


static func button(text: String, variation: String = "", on_pressed: Callable = Callable(), min_width: int = 0) -> Button:
	var b := Button.new()
	b.text = text
	if variation != "":
		b.theme_type_variation = variation
	if on_pressed.is_valid():
		b.pressed.connect(on_pressed)
	b.custom_minimum_size = Vector2(min_width, T.BUTTON_HEIGHT if variation != "GhostButton" and variation != "IconButton" else 0)
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	return b


static func icon_button(icon_name: String, tooltip: String, on_pressed: Callable = Callable(), fallback_text: String = "") -> Button:
	var b := Button.new()
	b.theme_type_variation = "IconButton"
	var t := GenesisTheme.tex(icon_name)
	if t != null:
		b.icon = t
	else:
		b.text = fallback_text
	b.tooltip_text = tooltip
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if on_pressed.is_valid():
		b.pressed.connect(on_pressed)
	return b


static func vbox(sep: int = -1, children: Array = []) -> VBoxContainer:
	var v := VBoxContainer.new()
	if sep >= 0:
		v.add_theme_constant_override("separation", sep)
	for c in children:
		v.add_child(c)
	return v


static func hbox(sep: int = -1, children: Array = []) -> HBoxContainer:
	var h := HBoxContainer.new()
	if sep >= 0:
		h.add_theme_constant_override("separation", sep)
	for c in children:
		h.add_child(c)
	return h


static func spacer(horizontal: bool = true) -> Control:
	var c := Control.new()
	if horizontal:
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	else:
		c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


static func gap(px: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(px, px)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


static func margin(child: Control, l: int, t: int = -1, r: int = -1, b: int = -1) -> MarginContainer:
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", l)
	m.add_theme_constant_override("margin_top", t if t >= 0 else l)
	m.add_theme_constant_override("margin_right", r if r >= 0 else l)
	m.add_theme_constant_override("margin_bottom", b if b >= 0 else (t if t >= 0 else l))
	if child != null:
		m.add_child(child)
	return m


static func separator(ornament: bool = false) -> HSeparator:
	var s := HSeparator.new()
	if ornament:
		s.theme_type_variation = "OrnamentSeparator"
	return s


static func line_edit(text: String = "", placeholder: String = "", max_len: int = 0) -> LineEdit:
	var e := LineEdit.new()
	e.text = text
	e.placeholder_text = placeholder
	if max_len > 0:
		e.max_length = max_len
	e.custom_minimum_size = Vector2(0, 44)
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	e.caret_blink = true
	e.select_all_on_focus = true
	return e


static func option(items: Array, selected: int = 0) -> OptionButton:
	var o := OptionButton.new()
	for it in items:
		o.add_item(str(it))
	if selected >= 0 and selected < items.size():
		o.select(selected)
	o.custom_minimum_size = Vector2(0, 44)
	o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	o.focus_mode = Control.FOCUS_ALL
	o.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	return o


static func check(text: String, on: bool, switch: bool = true) -> BaseButton:
	var c: Button = CheckButton.new() if switch else CheckBox.new()
	c.text = text
	c.button_pressed = on
	c.focus_mode = Control.FOCUS_ALL
	c.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	return c


## A labelled form row: [label (fixed width)] [control (expands)] [hint].
static func row(label_text: String, control: Control, hint: String = "", label_width: int = 220) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", T.SPACE_L)
	var l := label(label_text)
	l.theme_type_variation = "Muted"
	l.custom_minimum_size = Vector2(label_width, 0)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	h.add_child(l)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(control)
	if hint != "":
		var c := label(hint, "Caption")
		c.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		h.add_child(c)
	return h


## A section heading with an optional caption under it.
static func section(title: String, caption: String = "") -> VBoxContainer:
	var v := vbox(2)
	v.add_child(label(title, "HeaderSmall"))
	if caption != "":
		v.add_child(label(caption, "Caption", true))
	return v


## A full-rect dimmed backdrop that blocks clicks.
static func scrim(color: Color = T.SCRIM) -> ColorRect:
	var r := ColorRect.new()
	r.color = color
	r.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	r.mouse_filter = Control.MOUSE_FILTER_STOP
	return r


## Wires up/down focus neighbours through a list of controls (keyboard and
## controller navigation), wrapping around.
static func chain_focus(controls: Array, wrap: bool = true) -> void:
	var list: Array[Control] = []
	for c in controls:
		if c is Control and (c as Control).focus_mode != Control.FOCUS_NONE and (c as Control).is_visible_in_tree():
			list.append(c)
	var n := list.size()
	for i in n:
		var c := list[i]
		var prev := list[(i - 1 + n) % n] if (wrap or i > 0) else c
		var next := list[(i + 1) % n] if (wrap or i < n - 1) else c
		c.focus_neighbor_top = c.get_path_to(prev)
		c.focus_neighbor_bottom = c.get_path_to(next)
		c.focus_previous = c.get_path_to(prev)
		c.focus_next = c.get_path_to(next)


## Human-readable relative date ("today 14:05", "yesterday", "12 Mar 2026").
static func relative_date(unix: int, now_unix: int = -1) -> String:
	if unix <= 0:
		return ""
	var now := now_unix if now_unix >= 0 else int(Time.get_unix_time_from_system())
	var bias := int(Time.get_time_zone_from_system().get("bias", 0)) * 60
	var d := Time.get_datetime_dict_from_unix_time(unix + bias)
	var today := Time.get_datetime_dict_from_unix_time(now + bias)
	var days := int(floor(float(now + bias) / 86400.0)) - int(floor(float(unix + bias) / 86400.0))
	if days == 0 and d["day"] == today["day"]:
		return TranslationServer.translate("Today %02d:%02d") % [d["hour"], d["minute"]]
	if days == 1:
		return TranslationServer.translate("Yesterday %02d:%02d") % [d["hour"], d["minute"]]
	const MONTHS := ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
	return "%d %s %d" % [d["day"], TranslationServer.translate(MONTHS[int(d["month"]) - 1]), d["year"]]


## In-game date from a tick (1 tick = 1 minute, 1440 per day, 6 days per year).
static func game_date(tick: int, ticks_per_day: int = 1440, days_per_year: int = 6) -> String:
	var day_total := int(tick / ticks_per_day)
	var year := int(day_total / days_per_year) + 1
	var day := day_total % days_per_year + 1
	return TranslationServer.translate("Year %d, day %d") % [year, day]


## Fades a control in (and slides it up a little).
static func appear(c: Control, delay: float = 0.0, rise: float = 12.0) -> Tween:
	c.modulate.a = 0.0
	var t := c.create_tween()
	t.set_parallel(true)
	t.tween_property(c, "modulate:a", 1.0, T.MEDIUM).set_delay(delay)
	if rise != 0.0 and not (c.get_parent() is Container):
		var p := c.position
		c.position = p + Vector2(0, rise)
		t.tween_property(c, "position", p, T.SLOW).set_delay(delay).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	return t
