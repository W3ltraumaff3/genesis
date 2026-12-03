class_name AlertsTray
extends VBoxContainer
## Alerts under the top bar: one pill per problem ("Food for 1.5 days"),
## click to unfold the cause chain ("2 of 4 farm jobs empty" -> "Nobody is
## free to hire" -> "No free beds ...") with a button that shows the place.

const MAX_SHOWN := 4

var ui: GameUi
var _open_id := ""
var _sig := ""


func _ready() -> void:
	name = "AlertsTray"
	add_theme_constant_override("separation", 6)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func refresh() -> void:
	var w := ui.world() if ui != null else null
	if w == null:
		return
	var list := GameUiData.alerts(w, ui.town(), ui.summary())
	var sig := ""
	for a in list:
		sig += "%s|%s|%s|%s;" % [a["id"], a["title"], a["severity"], ",".join(PackedStringArray(a["chain"]))]
	sig += _open_id
	if sig == _sig:
		return
	_sig = sig
	GameUiStyle.clear(self)
	var shown := 0
	for a in list:
		if shown >= MAX_SHOWN:
			break
		add_child(_pill(a))
		if str(a["id"]) == _open_id:
			add_child(_chain(a))
		shown += 1
	if list.size() > MAX_SHOWN:
		var more := GameUiStyle.label(tr("+%d more") % (list.size() - MAX_SHOWN), "HudCaption")
		more.add_theme_constant_override("outline_size", 4)
		more.add_theme_color_override("font_outline_color", Color(0.1, 0.05, 0, 0.7))
		add_child(more)


func _pill(a: Dictionary) -> Control:
	var sev := str(a["severity"])
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.text = str(a["title"])
	b.icon = UiIcons.glyph(str(a["glyph"]), 40)
	b.add_theme_constant_override("icon_max_width", 22)
	b.add_theme_constant_override("h_separation", 8)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	var bg := Color(GameUiStyle.BERRY, 0.92) if sev == "alert" else (Color(0.55, 0.36, 0.1, 0.92) if sev == "warn" else Color(0.2, 0.3, 0.38, 0.9))
	var edge := GameUiStyle.BERRY_LIGHT if sev == "alert" else (GameUiStyle.AMBER_LIGHT if sev == "warn" else GameUiStyle.SKY_LIGHT)
	var pad := Vector4(10, 5, 14, 5)
	b.add_theme_stylebox_override("normal", GameUiStyle.shadowed(GameUiStyle.flat(bg, edge, 1, 16, pad), 6, Vector2(0, 2)))
	b.add_theme_stylebox_override("hover", GameUiStyle.flat(bg.lightened(0.12), edge, 1, 16, pad))
	b.add_theme_stylebox_override("pressed", GameUiStyle.flat(bg.darkened(0.1), edge, 2, 16, pad))
	b.add_theme_color_override("font_color", GameUiStyle.CREAM)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_font_override("font", GameUiStyle.font("sans_bold"))
	b.add_theme_font_size_override("font_size", GameUiStyle.FONT_SMALL)
	b.tooltip_text = tr("Why? Click to see the causes")
	b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var id := str(a["id"])
	b.pressed.connect(func() -> void:
		_open_id = "" if _open_id == id else id
		_sig = ""
		refresh())
	return b


func _chain(a: Dictionary) -> Control:
	var p := PanelContainer.new()
	p.theme_type_variation = "HudPopup"
	p.custom_minimum_size = Vector2(360, 0)
	p.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var v := GameUiStyle.vbox(6)
	p.add_child(v)
	var chain: Array = a["chain"]
	if chain.is_empty():
		v.add_child(GameUiStyle.label(tr("No known cause."), "HudCaption"))
	var depth := 0
	for c in chain:
		var h := GameUiStyle.hbox(6)
		h.add_child(_indent(depth))
		var arrow := GameUiStyle.label("↳" if depth > 0 else "•", "HudValue")
		arrow.add_theme_color_override("font_color", GameUiStyle.GOLD)
		h.add_child(arrow)
		var l := GameUiStyle.label(str(c), "HudCaption", true)
		l.add_theme_color_override("font_color", GameUiStyle.CREAM)
		l.add_theme_font_size_override("font_size", GameUiStyle.FONT_SMALL)
		l.custom_minimum_size = Vector2(290 - depth * 14, 0)
		h.add_child(l)
		v.add_child(h)
		depth += 1
	var focus: Dictionary = a.get("focus", {})
	if not focus.is_empty() and int(focus.get("id", 0)) != 0:
		var row := GameUiStyle.hbox(6)
		row.add_child(GameUiStyle.spacer())
		row.add_child(GameUiStyle.button(tr("Show me"), "HudToggle", func() -> void: _focus(focus)))
		v.add_child(row)
	return p


func _indent(depth: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(depth * 14, 0)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


func _focus(focus: Dictionary) -> void:
	var id := int(focus.get("id", 0))
	match str(focus.get("kind", "")):
		"structure":
			ui.select_structure(id)
		"person":
			ui.select_person(id)
		"household":
			var hh: Household = ui.world().households.get(id)
			if hh != null and not hh.member_ids.is_empty():
				ui.select_person(hh.member_ids[0])
		"town":
			var t: Town = ui.world().towns.get(id)
			if t != null:
				ui.select("town", id)
				ui.focus_tile(Vector2(t.center))
