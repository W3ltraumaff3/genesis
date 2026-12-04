class_name OverlayBar
extends VBoxContainer
## Overlay toggles (bottom left): water, faith, market, healer and school
## coverage, beauty, happiness heat, jobs, territory/devotion and deposits
## (with a colour key, ui.md §11c). The active
## overlay is projected onto the terrain by GameUi.ghost, with a legend card.
## O cycles through them.

var ui: GameUi
var current := ""

var _buttons: Dictionary = {}
var _legend: PanelContainer
var _legend_title: Label
var _legend_text: Label
var _legend_stats: Label
var _legend_keys: GridContainer
var _rev := -1
var _town := -1
var _built_at := 0


func _ready() -> void:
	name = "OverlayBar"
	add_theme_constant_override("separation", 8)
	set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	_legend = PanelContainer.new()
	_legend.theme_type_variation = "HudFloat"
	_legend.visible = false
	_legend.custom_minimum_size = Vector2(300, 0)
	_legend.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var lv := GameUiStyle.vbox(4)
	_legend_title = GameUiStyle.label("", "HudValue")
	_legend_text = GameUiStyle.label("", "HudCaption", true)
	_legend_text.custom_minimum_size = Vector2(276, 0)
	_legend_stats = GameUiStyle.label("", "HudCaption", true)
	_legend_stats.add_theme_color_override("font_color", GameUiStyle.GOLD_BRIGHT)
	lv.add_child(_legend_title)
	lv.add_child(_legend_text)
	_legend_keys = GridContainer.new()
	_legend_keys.name = "LegendKeys"
	_legend_keys.columns = 2
	_legend_keys.add_theme_constant_override("h_separation", 12)
	_legend_keys.add_theme_constant_override("v_separation", 2)
	_legend_keys.visible = false
	lv.add_child(_legend_keys)
	lv.add_child(_legend_stats)
	_legend.add_child(lv)
	add_child(_legend)
	var strip := PanelContainer.new()
	strip.theme_type_variation = "HudFloat"
	strip.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var h := GameUiStyle.hbox(2)
	var cap := GameUiStyle.label(tr("Overlays"), "HudCaption")
	cap.add_theme_font_size_override("font_size", GameUiStyle.FONT_MIN)
	var capbox := GameUiStyle.vbox(0)
	capbox.alignment = BoxContainer.ALIGNMENT_CENTER
	capbox.add_child(cap)
	capbox.add_child(GameUiStyle.label("O", "HudCaption"))
	h.add_child(capbox)
	for k in OverlayGrids.KINDS:
		var b := Button.new()
		b.theme_type_variation = "HudToggle"
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.icon = UiIcons.glyph(str(OverlayGrids.GLYPHS[k]), 48)
		b.add_theme_constant_override("icon_max_width", 24)
		b.custom_minimum_size = Vector2(40, 40)
		b.tooltip_text = "%s\n%s" % [tr(str(OverlayGrids.NAMES[k])), tr(str(OverlayGrids.HINTS[k]))]
		b.pressed.connect(func() -> void: set_overlay("" if current == k else k))
		_buttons[k] = b
		h.add_child(b)
	strip.add_child(h)
	add_child(strip)


func cycle() -> void:
	var kinds := OverlayGrids.KINDS
	var i := kinds.find(current)
	if i < 0:
		set_overlay(kinds[0])
	elif i == kinds.size() - 1:
		set_overlay("")
	else:
		set_overlay(kinds[i + 1])


func set_overlay(kind: String) -> void:
	if kind != "" and not OverlayGrids.KINDS.has(kind):
		kind = ""   # no overlay for this kind: never an empty legend
	current = kind
	for k in _buttons:
		(_buttons[k] as Button).set_pressed_no_signal(k == kind)
	_rev = -1
	if kind == "":
		_legend.visible = false
		if ui != null and ui.ghost != null:
			ui.ghost.clear_overlay()
		return
	_legend.visible = true
	_legend_title.text = tr(str(OverlayGrids.NAMES[kind]))
	_legend_title.add_theme_color_override("font_color", (OverlayGrids.COLORS[kind] as Color).lightened(0.3))
	_legend_text.text = tr(str(OverlayGrids.HINTS[kind]))
	_fill_keys(kind)
	refresh()


## Colour key of the deposits overlay: a swatch per kind (rich solid, poor light).
func _fill_keys(kind: String) -> void:
	for c in _legend_keys.get_children():
		_legend_keys.remove_child(c)
		c.free()
	_legend_keys.visible = kind == "deposits"
	if kind != "deposits":
		return
	for k in SimDeposits.kinds():
		var row := GameUiStyle.hbox(4)
		for rich in [true, false]:
			var sw := ColorRect.new()
			var col := OverlayGrids.deposit_color(k)
			sw.color = col if rich else Color(col.lightened(0.25), 0.55)
			sw.custom_minimum_size = Vector2(12, 12)
			sw.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			sw.tooltip_text = tr("Rich") if rich else tr("Poor")
			row.add_child(sw)
		var name := tr(SimDeposits.name_of(k))
		row.add_child(GameUiStyle.label(name.left(1).to_upper() + name.substr(1), "HudCaption"))
		_legend_keys.add_child(row)


## Names of the deposit kinds the legend shows, in order (for tests).
func legend_keys() -> Array[String]:
	var out: Array[String] = []
	if _legend_keys == null or not _legend_keys.visible:
		return out
	for row in _legend_keys.get_children():
		out.append((row.get_child(row.get_child_count() - 1) as Label).text)
	return out


func refresh() -> void:
	_layout()
	if current == "" or ui == null:
		return
	var w := ui.world()
	if w == null:
		return
	var live := current in ["happiness", "jobs", "territory"]
	var now := Time.get_ticks_msec()
	if w.structures_revision == _rev and _town == ui.town_id and (not live or now - _built_at < 3000):
		return
	_rev = w.structures_revision
	_town = ui.town_id
	_built_at = now
	var res := OverlayGrids.build(w, current, ui.player_color)
	ui.ghost.show_overlay(res["rect"], res["image"], int(res["stride"]))
	_legend_stats.text = _stats(w, current)


func _stats(w: World, kind: String) -> String:
	var t := ui.town()
	if t == null:
		return ""
	match kind:
		"water", "faith", "market", "health", "school":
			var provs := OverlayGrids.providers(w, kind)
			var homes: Array = SimTowns.index(w, t.id)["homes"]
			var ok := 0
			for sid in homes:
				var h: Structure = w.structures[sid]
				if OverlayGrids.coverage_at(w, kind, Vector2i(Vector2(h.tile) + Vector2(h.footprint) * 0.5), provs) > 0.0:
					ok += 1
			return tr("%d of %d homes served") % [ok, homes.size()]
		"jobs":
			var s := ui.summary()
			return tr("%d of %d jobs filled · %d without work") % [int(s["workers"]), int(s["jobs"]), int(s["unemployed"])]
		"happiness":
			return tr("Average happiness %d") % int(ui.summary()["happiness"])
		"territory":
			return tr("%d towns in the world") % w.towns.size()
		"deposits":
			return tr("%s: %s") % [t.name, OverlayGrids.deposit_text(SimDeposits.of_town(w, t))]
	return ""


## Right edge of the toggle strip (UI units), for the build bar layout.
func strip_right() -> float:
	return position.x + size.x if visible else 0.0


func _layout() -> void:
	# Narrow screens: slimmer toggles, so the build bar keeps its room.
	var slim := ui.narrow()
	for k in _buttons:
		var b := _buttons[k] as Button
		var want := Vector2(32, 40) if slim else Vector2(40, 40)
		if b.custom_minimum_size != want:
			b.custom_minimum_size = want
			b.add_theme_constant_override("icon_max_width", 20 if slim else 24)
	reset_size()
	var vp := ui.view_size()
	position = Vector2(16, vp.y - size.y - 14)
