class_name OverlayBar
extends VBoxContainer
## Overlay toggles (bottom left, ui.md §11c): every coverage the town can
## build (water, running water, market, bakery, faith, healer, school,
## entertainment, power, transport, safety) and the land views (beauty,
## happiness, jobs, territory, deposits). The active overlay is projected
## onto the terrain by GameUi.ghost, with a legend card. O cycles through
## the available ones.
##
## Adaptive: a flat icon row while FLAT_MAX or fewer overlays are available
## (the early game); beyond that the row folds into the categories Needs,
## City and Land (a click opens a labelled grid above the strip) plus the
## overlays used last. Placing a service building shows its coverage on its
## own (show_auto) and gives the previous overlay back afterwards.

const FLAT_MAX := 9
const RECENT := 2

var ui: GameUi
var current := ""
## Overlays with a button for the current town (OverlayGrids.available).
var shown: Array[String] = []
## True while the strip shows categories instead of every overlay.
var folded := false
## The category whose grid is open ("" = none).
var open_group := ""

var _buttons: Dictionary = {}
var _groups: Dictionary = {}       ## category -> Button
var _pins_sep: VSeparator
var _pop: PanelContainer
var _pop_title: Label
var _pop_grid: GridContainer
var _recent: Array[String] = []
var _auto := false                 ## the current overlay was put up by show_auto
var _before := ""                  ## the overlay show_auto replaced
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
	_pop = PanelContainer.new()
	_pop.name = "OverlayGroup"
	_pop.theme_type_variation = "HudFloat"
	_pop.visible = false
	_pop.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var pv := GameUiStyle.vbox(4)
	_pop_title = GameUiStyle.label("", "HudValue")
	pv.add_child(_pop_title)
	_pop_grid = GridContainer.new()
	_pop_grid.columns = 2
	_pop_grid.add_theme_constant_override("h_separation", 4)
	_pop_grid.add_theme_constant_override("v_separation", 4)
	pv.add_child(_pop_grid)
	_pop.add_child(pv)
	add_child(_pop)
	for g in OverlayGrids.GROUPS:
		var gb := Button.new()
		gb.theme_type_variation = "HudToggle"
		gb.toggle_mode = true
		gb.focus_mode = Control.FOCUS_NONE
		gb.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		gb.icon = UiIcons.glyph(str(OverlayGrids.GROUP_GLYPHS[g]), 48)
		gb.add_theme_constant_override("icon_max_width", 20)
		gb.text = tr(str(OverlayGrids.GROUP_NAMES[g]))
		gb.custom_minimum_size = Vector2(0, 40)
		gb.visible = false
		gb.pressed.connect(func() -> void: open_category("" if open_group == g else g))
		_groups[g] = gb
		h.add_child(gb)
	_pins_sep = VSeparator.new()
	_pins_sep.visible = false
	h.add_child(_pins_sep)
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
	_sync_buttons()


func cycle() -> void:
	var kinds: Array[String] = shown if not shown.is_empty() else OverlayGrids.KINDS
	var i := kinds.find(current)
	if i < 0:
		set_overlay(kinds[0])
	elif i == kinds.size() - 1:
		set_overlay("")
	else:
		set_overlay(kinds[i + 1])


## Shows `kind` (any overlay, available or not); "" hides the overlay.
## `auto` marks it as put up by show_auto (not a pick of the player's).
func set_overlay(kind: String, auto := false) -> void:
	if kind != "" and not OverlayGrids.KINDS.has(kind):
		kind = ""   # no overlay for this kind: never an empty legend
	if not auto:
		_auto = false
		if kind != "":
			_recent.erase(kind)
			_recent.push_front(kind)
			_recent.resize(mini(_recent.size(), RECENT))
	current = kind
	open_group = ""
	_sync_buttons()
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


## Placing a building: show the overlay `kind` it serves (the player's own
## overlay comes back with end_auto); "" ends it.
func show_auto(kind: String) -> void:
	if kind == "":
		end_auto()
		return
	if not _auto:
		_before = current
	_auto = true
	if current != kind:
		set_overlay(kind, true)


func end_auto() -> void:
	if not _auto:
		return
	_auto = false
	set_overlay(_before, true)


## Opens the labelled grid of category `g` above the strip ("" closes it).
func open_category(g: String) -> void:
	open_group = g if OverlayGrids.GROUPS.has(g) else ""
	for c in _pop_grid.get_children():
		_pop_grid.remove_child(c)
		c.free()
	if open_group != "":
		_pop_title.text = tr(str(OverlayGrids.GROUP_NAMES[open_group]))
		for k: String in OverlayGrids.GROUPS[open_group]:
			if not shown.has(k):
				continue
			var b := Button.new()
			b.name = "Pick_" + k
			b.theme_type_variation = "HudToggle"
			b.toggle_mode = true
			b.focus_mode = Control.FOCUS_NONE
			b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			b.icon = UiIcons.glyph(str(OverlayGrids.GLYPHS[k]), 48)
			b.add_theme_constant_override("icon_max_width", 20)
			b.text = tr(str(OverlayGrids.NAMES[k]))
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.custom_minimum_size = Vector2(150, 36)
			b.tooltip_text = tr(str(OverlayGrids.HINTS[k]))
			b.set_pressed_no_signal(k == current)
			b.pressed.connect(func() -> void: set_overlay("" if current == k else k))
			_pop_grid.add_child(b)
	_sync_buttons()


## Overlays in the open category's grid (tests).
func category_kinds() -> Array[String]:
	var out: Array[String] = []
	for c in _pop_grid.get_children():
		out.append(str(c.name).trim_prefix("Pick_"))
	return out


## Strip buttons currently visible, in order (tests).
func strip_kinds() -> Array[String]:
	var out: Array[String] = []
	for k in OverlayGrids.KINDS:
		if (_buttons[k] as Button).visible:
			out.append(k)
	return out


## Which overlays the strip offers and how (flat or by category).
func _update_shown() -> void:
	var w := ui.world() if ui != null else null
	var list := OverlayGrids.available(w, ui.town() if ui != null else null) if w != null else OverlayGrids.ALWAYS.duplicate()
	if list != shown:
		shown = list
		folded = shown.size() > FLAT_MAX
		if not folded:
			open_group = ""
		if open_group != "":
			open_category(open_group)
	_sync_buttons()


func _sync_buttons() -> void:
	if _buttons.is_empty():
		return
	var avail: Array[String] = shown if not shown.is_empty() else OverlayGrids.ALWAYS
	for k in _buttons:
		var b := _buttons[k] as Button
		b.set_pressed_no_signal(k == current)
		if folded:
			b.visible = avail.has(k) and (_recent.has(k) or k == current)
		else:
			b.visible = avail.has(k) or k == current
	var any_pin := false
	for k in _buttons:
		any_pin = any_pin or (_buttons[k] as Button).visible
	for g in _groups:
		var gb := _groups[g] as Button
		gb.visible = folded
		gb.set_pressed_no_signal(g == open_group or (open_group == "" and (OverlayGrids.GROUPS[g] as Array).has(current)))
	_pins_sep.visible = folded and any_pin
	_pop.visible = folded and open_group != ""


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
	_update_shown()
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
		_ when OverlayGrids.COVERAGE.has(kind):
			var provs := OverlayGrids.providers(w, kind)
			var homes: Array = SimTowns.index(w, t.id)["homes"]
			var ok := 0
			for sid in homes:
				var h: Structure = w.structures[sid]
				if OverlayGrids.coverage_at(w, kind, Vector2i(Vector2(h.tile) + Vector2(h.footprint) * 0.5), provs) > 0.0:
					ok += 1
			var text := tr("%d of %d homes served") % [ok, homes.size()]
			var lv := OverlayGrids.home_level_needing(kind)
			if lv > 0:
				text += "\n" + tr("Homes need it from level %d (%s)") % [lv, tr(SimHomes.level_name(lv))]
			return text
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
