class_name FamilyTreeView
extends VBoxContainer
## Register, Family tree tab: pick a family (or search a name), see its
## generations as rows with partners linked, children below, the deceased
## greyed with their years, married-in partners linking to their own family,
## and optional friend/rival lines. Drag to pan, wheel to zoom. Relatives
## living in another town than the selected one show it under their name
## ("in Oakford", ui.md §11c).

const SLOT := 186.0
const ROW := 150.0
const CARD := Vector2(166, 66)

var ui: GameUi
var family := ""
var layout: Dictionary = {}
var show_bonds := false
var zoom := 1.0
var pan := Vector2.ZERO
var highlight := 0

var _family_opt: OptionButton
var _search: LineEdit
var _bonds_cb: CheckBox
var _canvas: Control
var _info: Label
var _names: Array[String] = []
var _dragging := false
var _drag_moved := 0.0
var _hover := 0
var _sig := ""
var _rects: Dictionary = {}       ## pid -> Rect2 (canvas space)
var _from_rects: Dictionary = {}  ## pid -> Rect2 of the "from the X family" link


func _ready() -> void:
	add_theme_constant_override("separation", 8)
	var bar := GameUiStyle.hbox(8)
	bar.add_child(GameUiStyle.label(tr("Family"), "SmallMuted"))
	_family_opt = OptionButton.new()
	_family_opt.focus_mode = Control.FOCUS_NONE
	_family_opt.custom_minimum_size = Vector2(240, 0)
	_family_opt.item_selected.connect(func(i: int) -> void: show_family(_family_opt.get_item_text(i).split("  (")[0]))
	bar.add_child(_family_opt)
	_search = LineEdit.new()
	_search.placeholder_text = tr("Find a person…")
	_search.custom_minimum_size = Vector2(220, 0)
	_search.clear_button_enabled = true
	_search.text_submitted.connect(func(t: String) -> void: find_person(t))
	bar.add_child(_search)
	bar.add_child(GameUiStyle.button(tr("Find"), "SecondaryButton", func() -> void: find_person(_search.text)))
	bar.add_child(GameUiStyle.spacer())
	_bonds_cb = CheckBox.new()
	_bonds_cb.text = tr("Friends and rivals")
	_bonds_cb.focus_mode = Control.FOCUS_NONE
	_bonds_cb.toggled.connect(func(on: bool) -> void:
		show_bonds = on
		_canvas.queue_redraw())
	bar.add_child(_bonds_cb)
	bar.add_child(GameUiStyle.button("−", "SecondaryButton", func() -> void: _zoom_at(1.0 / 1.2, _canvas.size * 0.5), tr("Zoom out (wheel)")))
	bar.add_child(GameUiStyle.button("+", "SecondaryButton", func() -> void: _zoom_at(1.2, _canvas.size * 0.5), tr("Zoom in (wheel)")))
	bar.add_child(GameUiStyle.button(tr("Fit"), "SecondaryButton", fit, tr("Show the whole family")))
	add_child(bar)
	var frame := PanelContainer.new()
	frame.theme_type_variation = "GameInset"
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_canvas = Control.new()
	_canvas.clip_contents = true
	_canvas.mouse_filter = Control.MOUSE_FILTER_STOP
	_canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_canvas.draw.connect(_draw_tree)
	_canvas.gui_input.connect(_canvas_input)
	_canvas.resized.connect(func() -> void: _canvas.queue_redraw())
	frame.add_child(_canvas)
	add_child(frame)
	_info = GameUiStyle.label(tr("Drag to move · wheel to zoom · click a person to inspect · double-click to find them in the valley"), "Caption")
	add_child(_info)


func refresh() -> void:
	var w := ui.world() if ui != null else null
	if w == null:
		return
	var names := FamilyTreeLayout.family_names(w)
	if names != _names:
		_names = names
		_family_opt.clear()
		for n in names:
			var count := 0
			for pid in w.people:
				if (w.people[pid] as Person).family_name == n:
					count += 1
			_family_opt.add_item("%s  (%d)" % [n, count])
	if family == "" and not names.is_empty():
		var sel := int(ui.selection["id"]) if ui.selection["kind"] == "person" else 0
		var p: Person = w.people.get(sel)
		show_family(p.family_name if p != null else names[0], sel)
		return
	var sig := "%s|%d" % [family, w.people_rev]
	if sig != _sig:
		_sig = sig
		layout = FamilyTreeLayout.compute(w, family)
	_canvas.queue_redraw()


func show_family(name: String, focus_pid: int = 0) -> void:
	var w := ui.world() if ui != null else null
	if w == null:
		return
	family = name
	_sig = ""
	layout = FamilyTreeLayout.compute(w, family)
	_sig = "%s|%d" % [family, w.people_rev]
	highlight = focus_pid
	for i in _family_opt.item_count:
		if _family_opt.get_item_text(i).split("  (")[0] == name:
			_family_opt.select(i)
	if focus_pid != 0 and (layout["nodes"] as Dictionary).has(focus_pid):
		center_on(focus_pid)
	else:
		fit()
	_canvas.queue_redraw()


## Searches a name; switches to that person's family and centres on them.
func find_person(query: String) -> bool:
	var w := ui.world()
	var q := query.strip_edges().to_lower()
	if w == null or q == "":
		return false
	for pid in World.sorted_ids(w.people):
		var p: Person = w.people[pid]
		if GameUiData.display_name(p).to_lower().contains(q):
			show_family(p.family_name, pid)
			return true
	ui.toast(tr("Nobody called “%s” in the valley") % query.strip_edges(), "info")
	return false


func node_pos(pid: int) -> Vector2:
	var n: Dictionary = layout["nodes"][pid]
	return Vector2(float(n["x"]) * SLOT, float(n["gen"]) * ROW)


func center_on(pid: int) -> void:
	zoom = 1.0
	var c := node_pos(pid) + CARD * 0.5
	pan = _canvas.size * 0.5 - c * zoom
	_canvas.queue_redraw()


func fit() -> void:
	if layout.is_empty() or (layout["nodes"] as Dictionary).is_empty():
		return
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for pid in layout["nodes"]:
		var p := node_pos(int(pid))
		lo = Vector2(minf(lo.x, p.x), minf(lo.y, p.y))
		hi = Vector2(maxf(hi.x, p.x + CARD.x), maxf(hi.y, p.y + CARD.y))
	var area := _canvas.size if _canvas.size.x > 10.0 else Vector2(1100, 560)
	var span := (hi - lo) + Vector2(80, 80)
	zoom = clampf(minf(area.x / span.x, area.y / span.y), 0.35, 1.25)
	pan = area * 0.5 - (lo + hi) * 0.5 * zoom
	_canvas.queue_redraw()


func _zoom_at(f: float, at: Vector2) -> void:
	var nz := clampf(zoom * f, 0.3, 2.2)
	pan = at - (at - pan) * (nz / zoom)
	zoom = nz
	_canvas.queue_redraw()


func _canvas_input(e: InputEvent) -> void:
	if e is InputEventMouseButton:
		var mb := e as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_zoom_at(1.12, mb.position)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_zoom_at(1.0 / 1.12, mb.position)
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_dragging = true
				_drag_moved = 0.0
				if mb.double_click:
					var hit := _hit(mb.position)
					if hit != 0:
						ui.select_person(hit, true)
			else:
				_dragging = false
				if _drag_moved < 4.0:
					_click(mb.position)
		_canvas.accept_event()
	elif e is InputEventMouseMotion:
		var mm := e as InputEventMouseMotion
		if _dragging:
			pan += mm.relative
			_drag_moved += mm.relative.length()
			_canvas.queue_redraw()
		else:
			var h := _hit(mm.position)
			if h != _hover:
				_hover = h
				_canvas.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if h != 0 else Control.CURSOR_ARROW
				_canvas.queue_redraw()


func _hit(pos: Vector2) -> int:
	var cp := (pos - pan) / zoom
	for pid in _rects:
		if (_rects[pid] as Rect2).has_point(cp):
			return int(pid)
	return 0


func _click(pos: Vector2) -> void:
	var cp := (pos - pan) / zoom
	for pid in _from_rects:
		if (_from_rects[pid] as Rect2).has_point(cp):
			var p: Person = ui.world().people.get(int(pid))
			if p != null:
				show_family(p.family_name, int(pid))
			return
	var hit := _hit(pos)
	if hit != 0:
		highlight = hit
		ui.select_person(hit, false)
		_canvas.queue_redraw()


# --- drawing -------------------------------------------------------------------------------

func _draw_tree() -> void:
	_rects.clear()
	_from_rects.clear()
	var w := ui.world() if ui != null else null
	if w == null or layout.is_empty():
		return
	var nodes: Dictionary = layout["nodes"]
	if nodes.is_empty():
		_canvas.draw_string(GameUiStyle.font("sans"), Vector2(24, 40), tr("Nobody of this family lives in the valley."),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 18, GameUiStyle.INK_SOFT)
		return
	_canvas.draw_set_transform(pan, 0.0, Vector2(zoom, zoom))
	# Generation bands.
	var gens := int(layout["gens"])
	var width := float(layout["width"]) * SLOT + 60.0
	for g in gens:
		var y := float(g) * ROW - 22.0
		_canvas.draw_rect(Rect2(-60, y, width + 60, ROW - 18), Color(0.42, 0.29, 0.14, 0.05 if g % 2 == 0 else 0.0))
		_canvas.draw_string(GameUiStyle.font("sans_bold"), Vector2(-52, y + 18), tr("Gen %d") % (g + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, GameUiStyle.INK_FAINT)
	var line := Color(0.35, 0.22, 0.1, 0.75)
	# Couples.
	for c: Array in layout["couples"]:
		var a := node_pos(int(c[0])) + Vector2(CARD.x, CARD.y * 0.5)
		var b := node_pos(int(c[1])) + Vector2(0, CARD.y * 0.5)
		_canvas.draw_line(a + Vector2(0, -3), b + Vector2(0, -3), GameUiStyle.GOLD_DEEP, 2.0, true)
		_canvas.draw_line(a + Vector2(0, 3), b + Vector2(0, 3), GameUiStyle.GOLD_DEEP, 2.0, true)
	# Parent -> child links (orthogonal, from the couple's middle).
	for l: Dictionary in layout["links"]:
		var parents: Array = l["parents"]
		var top := Vector2.ZERO
		if parents.size() == 2 and nodes.has(int(parents[1])):
			var pa := node_pos(int(parents[0]))
			var pb := node_pos(int(parents[1]))
			top = Vector2((pa.x + CARD.x + pb.x) * 0.5, pa.y + CARD.y * 0.5)
		else:
			top = node_pos(int(parents[0])) + Vector2(CARD.x * 0.5, CARD.y)
		var child := node_pos(int(l["child"])) + Vector2(CARD.x * 0.5, 0)
		var mid_y := child.y - 26.0
		var pts := PackedVector2Array([top, Vector2(top.x, mid_y), Vector2(child.x, mid_y), child])
		_canvas.draw_polyline(pts, line, 2.0, true)
	# Friend / rival lines.
	if show_bonds:
		for pid in nodes:
			var p: Person = w.people.get(int(pid))
			if p == null:
				continue
			for bd in GameUiData.bonds(w, p):
				var other := int(bd["id"])
				if not nodes.has(other) or other < int(pid):
					continue
				var col := GameUiStyle.LEAF if str(bd["kind"]) == "friend" else GameUiStyle.BERRY
				var a := node_pos(int(pid)) + CARD * 0.5
				var b := node_pos(other) + CARD * 0.5
				_dashed(a, b, Color(col, 0.8))
	# Cards.
	for pid in nodes:
		_draw_card(w, int(pid), nodes[pid])
	_canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _dashed(a: Vector2, b: Vector2, col: Color) -> void:
	var d := a.distance_to(b)
	var n := int(d / 12.0)
	for i in n:
		if i % 2 == 0:
			_canvas.draw_line(a.lerp(b, float(i) / n), a.lerp(b, float(i + 1) / n), col, 2.0, true)


func _draw_card(w: World, pid: int, n: Dictionary) -> void:
	var p: Person = w.people.get(pid)
	if p == null:
		return
	var pos := node_pos(pid)
	var r := Rect2(pos, CARD)
	_rects[pid] = r
	var dead := bool(n["dead"])
	var ext := bool(n["external"])
	var sel: bool = ui.selection["kind"] == "person" and int(ui.selection["id"]) == pid
	var bg := Color("#fbf3e0") if not dead else Color("#e2dbcf")
	var border := GameUiStyle.WOOD if not ext else Color(GameUiStyle.SKY, 0.8)
	if sel or pid == highlight:
		border = GameUiStyle.GOLD
	var sb := GameUiStyle.flat(bg, border, 3 if (sel or pid == highlight) else 2, 12)
	if pid == _hover:
		sb.bg_color = bg.lightened(0.4)
	sb.shadow_color = Color(0.2, 0.1, 0.0, 0.18)
	sb.shadow_size = 4
	sb.shadow_offset = Vector2(0, 2)
	_canvas.draw_style_box(sb, r)
	var tex := UiIcons.portrait(p, 96)
	var mod := Color(1, 1, 1, 0.55) if dead else Color.WHITE
	_canvas.draw_texture_rect(tex, Rect2(pos + Vector2(8, 9), Vector2(48, 48)), false, mod)
	var ink := GameUiStyle.INK if not dead else GameUiStyle.INK_FAINT
	var name := p.first_name + (" †" if dead else "")
	_canvas.draw_string(GameUiStyle.font("sans_bold"), pos + Vector2(64, 26), name, HORIZONTAL_ALIGNMENT_LEFT, CARD.x - 70, 17, ink)
	var away := FamilyTreeLayout.town_caption(w, p, ui.town_id)
	var sub := GameUiData.stage_name(p.stage) if p.alive else tr("Remembered")
	if away != "":
		# Another town: the town under the name, the age where the stage was.
		_canvas.draw_string(GameUiStyle.font("sans_bold"), pos + Vector2(64, 44), away, HORIZONTAL_ALIGNMENT_LEFT, CARD.x - 70, 13, GameUiStyle.SKY)
		sub = FamilyTreeLayout.years_text(w, p)
	else:
		_canvas.draw_string(GameUiStyle.font("sans"), pos + Vector2(64, 44), FamilyTreeLayout.years_text(w, p), HORIZONTAL_ALIGNMENT_LEFT, CARD.x - 70, 13, GameUiStyle.INK_SOFT if not dead else GameUiStyle.INK_FAINT)
	if ext:
		var from := tr("from the %s") % str(n["from"])
		var fr := Rect2(pos + Vector2(64, 49), Vector2(CARD.x - 70, 15))
		_from_rects[pid] = fr
		_canvas.draw_string(GameUiStyle.font("sans_bold"), pos + Vector2(64, 60), from + " ›", HORIZONTAL_ALIGNMENT_LEFT, CARD.x - 70, 12, GameUiStyle.SKY)
	else:
		_canvas.draw_string(GameUiStyle.font("sans"), pos + Vector2(64, 60), sub, HORIZONTAL_ALIGNMENT_LEFT, CARD.x - 70, 12, GameUiStyle.INK_FAINT)
	var dot := Color("#d98aa0") if p.sex == Person.Sex.FEMALE else GameUiStyle.SKY_LIGHT
	_canvas.draw_circle(pos + Vector2(CARD.x - 12, 12), 4.0, Color(dot, 0.9 if p.alive else 0.4))
