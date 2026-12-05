class_name BuildBar
extends PanelContainer
## Build bar (bottom): categories with icons, building cards with cost
## badges, locked items greyed with their unlock hint, the demolish and
## upgrade tools and the construction queue (prioritize / cancel sites).

const CATEGORIES: Array[String] = ["homes", "food", "industry", "services", "faith", "decoration", "roads", "landmarks"]
const CATEGORY_NAMES := {
	"homes": "Homes", "food": "Food", "industry": "Industry", "services": "Services", "faith": "Faith",
	"decoration": "Decoration", "roads": "Roads", "landmarks": "Landmarks",
}

var ui: GameUi
var category := "homes"
const CARD_W := 108
const CARD_H := 120
var collapsed := false

var _tabs: Dictionary = {}      ## category -> Button
var _items: HBoxContainer
var _item_btns: Dictionary = {} ## building id -> {button, costs: {good: Label}, lock}
var _tools: Dictionary = {}
var _sites_btn: Button
var _sites_pop: PanelContainer
var _sites_list: VBoxContainer
var _scroll: ScrollContainer
var _sites_scroll: ScrollContainer


func _ready() -> void:
	name = "BuildBar"
	theme_type_variation = "HudFloat"
	anchor_left = 0.5
	anchor_right = 0.5
	anchor_top = 1.0
	anchor_bottom = 1.0
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	var v := GameUiStyle.vbox(8)
	add_child(v)
	var head := GameUiStyle.hbox(2)
	v.add_child(head)
	var group := ButtonGroup.new()
	for cat in CATEGORIES:
		var b := Button.new()
		b.theme_type_variation = "CategoryTab"
		b.toggle_mode = true
		b.button_group = group
		b.focus_mode = Control.FOCUS_NONE
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.text = tr(CATEGORY_NAMES[cat])
		b.set_meta("label", b.text)
		b.icon = UiIcons.category(cat, 48)
		b.expand_icon = false
		b.add_theme_constant_override("icon_max_width", 24)
		b.tooltip_text = tr("Build: %s") % tr(CATEGORY_NAMES[cat])
		b.pressed.connect(set_category.bind(cat))
		_tabs[cat] = b
		head.add_child(b)
	head.add_child(GameUiStyle.spacer())
	_sites_btn = _tool_button("hourglass", "", tr("Construction queue: reorder or cancel sites"), _toggle_sites)
	head.add_child(_sites_btn)
	_tools["upgrade"] = _tool_button("up", "", tr("Upgrade a building (U)"), func() -> void: ui.build_tool.start_tool("upgrade"))
	_tools["demolish"] = _tool_button("x", "", tr("Demolish a building or cancel a blueprint (X)"), func() -> void: ui.build_tool.start_tool("demolish"))
	head.add_child(_tools["upgrade"])
	head.add_child(_tools["demolish"])
	var fold := GameUiStyle.button("▾", "HudButton", toggle_collapsed, tr("Fold the build bar (B)"))
	head.add_child(fold)
	_scroll = ScrollContainer.new()
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_scroll.custom_minimum_size = Vector2(0, CARD_H + 40)
	v.add_child(_scroll)
	_items = GameUiStyle.hbox(10)
	_scroll.add_child(_items)
	_sites_pop = PanelContainer.new()
	_sites_pop.theme_type_variation = "GamePanel"
	_sites_pop.visible = false
	_sites_pop.custom_minimum_size = Vector2(460, 0)
	var sv := GameUiStyle.vbox(6)
	sv.add_child(GameUiStyle.label(tr("Construction queue"), "PanelTitle"))
	sv.add_child(GameUiStyle.label(tr("Sites at the top are built first."), "Caption"))
	var sscroll := ScrollContainer.new()
	_sites_scroll = sscroll
	sscroll.custom_minimum_size = Vector2(0, 320)
	sscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_sites_list = GameUiStyle.vbox(6)
	_sites_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sscroll.add_child(_sites_list)
	sv.add_child(sscroll)
	_sites_pop.add_child(sv)
	_sites_pop.top_level = true
	add_child(_sites_pop)
	set_category("homes")
	ui.tool_changed.connect(_on_tool_changed)
	ui.selection_changed.connect(func(_k: String, _i: int) -> void: _layout.call_deferred())


func _tool_button(glyph: String, text: String, tip: String, cb: Callable) -> Button:
	var b := Button.new()
	b.theme_type_variation = "CategoryTab"
	b.toggle_mode = true
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.text = text
	b.icon = UiIcons.glyph(glyph, 40)
	b.add_theme_constant_override("icon_max_width", 20)
	b.tooltip_text = tip
	b.pressed.connect(cb)
	return b


func _on_tool_changed(t: String) -> void:
	for k in _tools:
		(_tools[k] as Button).set_pressed_no_signal(t == k)
	for id in _item_btns:
		var b: Button = _item_btns[id]["button"]
		b.set_pressed_no_signal((t == "place" or t == "road") and ui.build_tool.building == id)


func toggle_collapsed() -> void:
	collapsed = not collapsed
	_scroll.visible = not collapsed
	_layout()


func set_category(cat: String) -> void:
	category = cat
	# set_pressed_no_signal bypasses the ButtonGroup: release the other tabs too
	# (the tutorial switches categories while the player had picked another).
	for k in _tabs:
		(_tabs[k] as Button).set_pressed_no_signal(k == cat)
	if collapsed:
		toggle_collapsed()
	_rebuild_items()


## Items of the category grouped by stage (plan §2): each stage's cards sit in
## a framed group with the stage name above them (one line, no gaps between
## groups to scroll past); buildings of later updates (coming_later) stay hidden.
func _rebuild_items() -> void:
	GameUiStyle.clear(_items)
	_item_btns.clear()
	var by_stage: Dictionary = {}
	for id in SimCatalog.building_ids():
		var b := SimCatalog.building(id)
		if str(b.get("category", "")) != category or SimCatalog.is_coming_later(b):
			continue
		var st := int(b.get("tier_index", 0))
		if not by_stage.has(st):
			by_stage[st] = []
		(by_stage[st] as Array).append(id)
	var stages: Array = by_stage.keys()
	stages.sort()
	for st in stages:
		var cards := GameUiStyle.hbox(8)
		for id in by_stage[st]:
			cards.add_child(_item(str(id), SimCatalog.building(str(id))))
		_items.add_child(_stage_group(int(st), cards))
	refresh()


## A frame around one stage's cards with the stage name on top.
func _stage_group(st: int, cards: Control) -> Control:
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", GameUiStyle.flat(Color(GameUiStyle.GOLD, 0.07), Color(GameUiStyle.GOLD, 0.5), 1, 10,
			Vector4(6, 2, 6, 6)))
	frame.mouse_filter = Control.MOUSE_FILTER_PASS
	var v := GameUiStyle.vbox(2)
	frame.add_child(v)
	v.add_child(_stage_header(st))
	v.add_child(cards)
	return frame


func _stage_header(st: int) -> Label:
	var l := GameUiStyle.label(GameUiData.tier_name(st), "Hint")
	l.add_theme_font_size_override("font_size", GameUiStyle.FONT_MIN)
	l.add_theme_color_override("font_color", GameUiStyle.GOLD)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	l.tooltip_text = tr("Stage %d: %s") % [st + 1, GameUiData.tier_name(st)]
	l.mouse_filter = Control.MOUSE_FILTER_STOP
	l.set_meta("stage_header", st)
	return l


func _item(id: String, b: Dictionary) -> Button:
	var btn := Button.new()
	btn.theme_type_variation = "BuildItem"
	btn.toggle_mode = true
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var cost: Dictionary = b.get("cost_int", {})
	# Costs on at most two lines: two per line on a normal card; landmarks with
	# more materials get a wider card (about 44 px per extra cost on a line).
	var per_row := maxi(2, ceili(cost.size() / 2.0))
	var card_w := CARD_W + (per_row - 2) * 44
	btn.custom_minimum_size = Vector2(card_w, CARD_H)
	btn.clip_contents = true
	var v := GameUiStyle.vbox(2)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Fixed to the card (not grown by its content), so icon, name and costs stay centred.
	v.position = Vector2(6, 6)
	v.size = Vector2(card_w - 12, CARD_H - 12)
	var icon := TextureRect.new()
	icon.texture = UiIcons.building(id, 96)
	icon.custom_minimum_size = Vector2(0, 54 if cost.size() <= 2 else 40)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(icon)
	var name := GameUiStyle.label(GameUiData.building_name(id), "Hint")
	name.add_theme_color_override("font_color", GameUiStyle.INK)
	name.add_theme_font_size_override("font_size", GameUiStyle.FONT_CAPTION)
	name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name.clip_text = true
	name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(name)
	# Costs: per_row per line (icon + amount each).
	var costs := GameUiStyle.vbox(0)
	costs.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var row: HBoxContainer = null
	var cost_labels: Dictionary = {}
	for g in SimCatalog.GOODS:
		if not cost.has(g):
			continue
		if row == null or row.get_child_count() >= per_row * 2:
			row = GameUiStyle.hbox(3)
			row.alignment = BoxContainer.ALIGNMENT_CENTER
			row.mouse_filter = Control.MOUSE_FILTER_IGNORE
			costs.add_child(row)
		var gi := TextureRect.new()
		gi.texture = UiIcons.icon(g, 32)
		gi.custom_minimum_size = Vector2(14, 14)
		gi.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		gi.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		gi.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(gi)
		var cl := GameUiStyle.label(str(int(cost[g])), "Hint")
		cl.add_theme_font_size_override("font_size", GameUiStyle.FONT_MIN)
		cl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(cl)
		cost_labels[g] = cl
	if cost.is_empty():
		var free := GameUiStyle.label(tr("Free"), "Hint")
		free.add_theme_font_size_override("font_size", GameUiStyle.FONT_MIN)
		free.mouse_filter = Control.MOUSE_FILTER_IGNORE
		free.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		costs.add_child(free)
	v.add_child(costs)
	btn.add_child(v)
	var lock := TextureRect.new()
	# A padlock in the corner (the chain glyph read as two stray circles).
	lock.texture = UiIcons.glyph("lock", 32)
	lock.custom_minimum_size = Vector2(18, 18)
	lock.size = Vector2(18, 18)
	lock.position = Vector2(card_w - 24, 6)
	lock.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	lock.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lock.visible = false
	btn.add_child(lock)
	btn.pressed.connect(func() -> void: _pick(id))
	_item_btns[id] = {"button": btn, "costs": cost_labels, "lock": lock, "icon": icon}
	return btn


func _pick(id: String) -> void:
	var t := ui.town()
	if t != null and is_locked(id, t):
		ui.toast(lock_text(id, t), "info")
		(_item_btns[id]["button"] as Button).set_pressed_no_signal(false)
		return
	if (ui.tool == "place" or ui.tool == "road") and ui.build_tool.building == id:
		ui.build_tool.cancel()
		return
	ui.build_tool.start_place(id)


static func is_locked(id: String, t: Town) -> bool:
	return not SimProgress.is_unlocked(t, SimCatalog.building(id))


## What unlocks a locked building: its stage or its research.
static func lock_text(id: String, t: Town) -> String:
	var b := SimCatalog.building(id)
	var why := SimProgress.unlock_fail(t, b)
	match str(why.get("code", "")):
		"needs_tech":
			return GameUiData.t("%s needs research: %s (open Research, T)") % [GameUiData.building_name(id), str(why["detail"])]
		"coming_later":
			return GameUiData.t("%s comes with a later update") % GameUiData.building_name(id)
	return GameUiData.t("%s unlocks when %s becomes a %s") % [GameUiData.building_name(id), t.name,
		GameUiData.tier_name(int(b["tier_index"])).to_lower()]


## Tooltip text for a catalog entry.
static func describe(id: String) -> String:
	var b := SimCatalog.building(id)
	var lines: Array[String] = []
	lines.append("%s  (%d×%d)" % [GameUiData.building_name(id), int(b.get("w", 1)), int(b.get("h", 1))])
	# What it is for, in a sentence (buildings.json "about"), then the facts.
	if str(b.get("about", "")) != "":
		lines.append(GameUiData.t(str(b["about"])))
	var what: Array[String] = []
	if int(b.get("households", 0)) > 0:
		var cap := SimHomes.catalog_capacity(id)
		what.append(GameUiData.t("Home level %d for %d household(s), %d beds; grows in place when upgraded") % [SimHomes.start_level(b), cap.y, cap.x])
	if SimCatalog.is_landmark(b):
		what.append(GameUiData.t("Landmark built in %d phases; needed for the next stage; choose a lasting bonus when finished") % (b.get("phases", []) as Array).size())
	var jobs: Dictionary = b.get("jobs_int", {})
	for k in jobs:
		what.append(GameUiData.t("%d %s jobs") % [int(jobs[k]), GameUiData.t(str(GameUiData.PROFESSION_NAMES.get(k, str(k).capitalize()))).to_lower()])
	if int(b.get("tenants", 0)) > 0:
		what.append(GameUiData.t("Room for %d tenants, who pay rent") % int(b["tenants"]))
	if bool(b.get("tenant_jobs", false)):
		what.append(GameUiData.t("tenants can work here too"))
	if b.has("produces"):
		var inputs: Dictionary = SimCatalog.bal("production.recipes.%s.inputs" % str(b["recipe"]), {}) if b.has("recipe") else {}
		if inputs.is_empty():
			what.append(GameUiData.t("Produces %s") % TradeWindow.good_name(str(b["produces"])).to_lower())
		else:
			var ins: Array[String] = []
			for g in inputs:
				ins.append(TradeWindow.amount_text(str(g), int(inputs[g])))
			what.append(GameUiData.t("Makes %s from %s") % [TradeWindow.good_name(str(b["produces"])).to_lower(), " + ".join(ins)])
	if int(b.get("business_coins", 0)) > 0:
		what.append(GameUiData.t("Earns %d coins a day per worker") % int(b["business_coins"]))
	if float(b.get("knowledge", 0.0)) > 0.0:
		what.append(GameUiData.t("Adds %s knowledge a day for research while staffed") % str(b["knowledge"]))
	if float(b.get("faith_bonus", 0.0)) > 1.0:
		what.append(GameUiData.t("Prayer here yields ×%s faith") % str(b["faith_bonus"]))
	if int(b.get("graves", 0)) > 0:
		what.append(GameUiData.t("Room for %d graves") % int(b["graves"]))
	var fx: Dictionary = b.get("effects", {})
	if fx.has("market_income"):
		what.append(GameUiData.t("Market income +%d%%") % roundi(float(fx["market_income"]) * 100.0))
	if fx.has("prod.all"):
		what.append(GameUiData.t("All production +%d%%") % roundi(float(fx["prod.all"]) * 100.0))
	for k in OverlayGrids.kinds_of(b):
		what.append(GameUiData.t("%s within %d tiles") % [GameUiData.t(str(OverlayGrids.NAMES[k])), int(OverlayGrids.reach_of(b, k))])
	if b.has("beauty"):
		what.append(GameUiData.t("Beauty +%d") % int(b["beauty"]))
	if b.has("speed"):
		what.append(GameUiData.t("Walking ×%.1f") % float(b["speed"]))
	if bool(b.get("storage", false)):
		what.append(GameUiData.t("Stores the town's goods"))
	if b.has("upgrade_of"):
		what.append(GameUiData.t("Upgrade of the %s") % GameUiData.building_name(str(b["upgrade_of"])).to_lower())
	if not what.is_empty():
		lines.append(_sentence(what))
	var needs: Array[String] = []
	if int(b.get("upkeep", 0)) > 0:
		needs.append(GameUiData.t("Upkeep %d coins a day (closes when unpaid)") % int(b["upkeep"]))
	if bool(b.get("needs_power", false)):
		needs.append(GameUiData.t("needs power"))
	if bool(b.get("fire_risk", false)):
		needs.append(GameUiData.t("can catch fire without a fire station nearby"))
	if not needs.is_empty():
		lines.append(_sentence(needs))
	lines.append(GameUiData.t("Cost: %s · %s work hours") % [BuildTool._cost_text(b), str(b.get("work_hours", 0))])
	if SimCatalog.needs_road_access(b):
		lines.append(GameUiData.t("Needs a road within 2 tiles"))
	match str(b.get("needs_nearby", "")):
		"forest":
			lines.append(GameUiData.t("Needs forest nearby"))
		"rock":
			lines.append(GameUiData.t("Needs rock nearby"))
	return "\n".join(lines)


## Parts joined into one line: the first capitalised, the rest lower case
## ("8 merchant jobs, earns 3 coins a day per worker").
static func _sentence(parts: Array[String]) -> String:
	var out: Array[String] = []
	for i in parts.size():
		var p := parts[i]
		out.append(p.left(1).to_upper() + p.substr(1) if i == 0 else p.left(1).to_lower() + p.substr(1))
	return ", ".join(out)


func refresh() -> void:
	var t := ui.town() if ui != null else null
	if t == null:
		return
	for id in _item_btns:
		var d: Dictionary = _item_btns[id]
		var btn: Button = d["button"]
		var locked := is_locked(id, t)
		var b := SimCatalog.building(id)
		var tip := describe(id)
		if locked:
			tip += "\n\n" + tr("Locked: %s") % lock_text(id, t)
			var checks := GameUiData.tier_checklist(ui.world(), t, ui.summary())
			if int(b["tier_index"]) == t.tier + 1:
				for c in checks:
					if not bool(c["done"]):
						tip += "\n  · %s (%s)" % [str(c["label"]), str(c["value"])]
		btn.tooltip_text = tip
		(d["lock"] as Control).visible = locked
		btn.modulate = Color(1, 1, 1, 0.55) if locked else Color.WHITE
		(d["icon"] as CanvasItem).self_modulate = Color(0.55, 0.55, 0.55) if locked else Color.WHITE
		var cost: Dictionary = b.get("cost_int", {})
		for g in d["costs"]:
			var l: Label = d["costs"][g]
			var short := SimTowns.stock(t, str(g)) < int(cost[g])
			l.add_theme_color_override("font_color", GameUiStyle.BERRY if short else GameUiStyle.INK_SOFT)
	var n := (SimTowns.index(ui.world(), t.id)["sites"] as Array).size()
	_sites_btn.text = str(n) if n > 0 else ""
	if _sites_pop.visible:
		_fill_sites()
	_layout()


func _layout() -> void:
	var vp := ui.view_size()
	# Sit between the overlay strip / inspector on the left and the quick bar /
	# right column on the right; centred when there is room.
	var lo := 16.0
	var hi := vp.x - 16.0
	if ui.overlay_bar != null:
		lo = maxf(lo, ui.overlay_bar.strip_right() + 12.0)
	if ui.inspector != null and ui.inspector.visible:
		lo = maxf(lo, ui.left_column.get_global_rect().end.x / ui.scale.x + 12.0)
	if ui.powers != null and ui.powers.quick_panel != null:
		hi = minf(hi, ui.powers.quick_panel.position.x - 12.0)
	# Category tabs show their icon only (the tooltip names it) on narrow
	# screens and whenever the labelled tabs would not fit between the bars.
	_tab_labels(not ui.narrow())
	if get_combined_minimum_size().x > hi - lo:
		_tab_labels(false)
	reset_size()
	var w := minf(get_combined_minimum_size().x, maxf(hi - lo, minf(560.0, vp.x - 32.0)))
	var cx := clampf(vp.x * 0.5, lo + w * 0.5, maxf(lo + w * 0.5, hi - w * 0.5))
	offset_left = cx - vp.x * 0.5 - w * 0.5
	offset_right = cx - vp.x * 0.5 + w * 0.5
	offset_bottom = -12
	offset_top = -12 - get_combined_minimum_size().y
	if _sites_pop.visible:
		_sites_pop.reset_size()
		_sites_pop.position = Vector2(get_global_rect().end.x - _sites_pop.size.x, get_global_rect().position.y - _sites_pop.size.y - 8)


func _tab_labels(on: bool) -> void:
	for k in _tabs:
		var tab: Button = _tabs[k]
		tab.text = str(tab.get_meta("label", "")) if on else ""
		tab.custom_minimum_size.x = 0.0 if on else 46.0


func _toggle_sites() -> void:
	_sites_pop.visible = not _sites_pop.visible
	_sites_btn.set_pressed_no_signal(_sites_pop.visible)
	if _sites_pop.visible:
		_fill_sites()
	_layout()


func _fill_sites() -> void:
	var w := ui.world()
	var t := ui.town()
	GameUiStyle.clear(_sites_list)
	if w == null or t == null:
		return
	var ids: Array = SimTowns.sites_by_priority(w, t.id)
	var roads := 0
	for sid in ids:
		var s: Structure = w.structures[sid]
		if SimCatalog.is_road(SimCatalog.building(s.type)):
			roads += 1
			continue
		_sites_list.add_child(_site_row(w, s))
	if roads > 0:
		_sites_list.add_child(GameUiStyle.label(tr("+ %d road tiles") % roads, "Caption"))
	if not ids.is_empty():
		var crew := GameUiStyle.label(tr("Builders: %d / %d") % [SimTowns.builder_count(w, t.id), SimTowns.crew_target(w, t)], "Caption")
		crew.tooltip_text = tr("The builder crew grows with the town while there is something to build: people without a job first, then a worker from the busiest workplace.")
		crew.mouse_filter = Control.MOUSE_FILTER_STOP
		crew.set_meta("crew", true)
		_sites_list.add_child(crew)
	if ids.is_empty():
		_sites_list.add_child(GameUiStyle.label(tr("Nothing under construction. Pick a building below."), "Muted", true))
	# As tall as the rows (at most 320 px), so short queues stay compact.
	var rows := 0
	for c in _sites_list.get_children():
		rows += 1 if c is PanelContainer else 0
	_sites_scroll.custom_minimum_size.y = clampf(float(rows) * 74.0 + 30.0, 60.0, 320.0)


func _site_row(w: World, s: Structure) -> Control:
	var p := PanelContainer.new()
	p.theme_type_variation = "GameRow"
	var h := GameUiStyle.hbox(8)
	p.add_child(h)
	var icon := TextureRect.new()
	icon.texture = UiIcons.building(s.type, 64)
	icon.custom_minimum_size = Vector2(36, 36)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	h.add_child(icon)
	var v := GameUiStyle.vbox(2)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var name := GameUiStyle.label(GameUiData.building_name(s.type), "Value")
	name.add_theme_font_size_override("font_size", GameUiStyle.FONT_SMALL)
	v.add_child(name)
	var status := SimConstruction.status_text(w, s)
	var sl := GameUiStyle.label(tr(status), "Caption")
	if status.begins_with("Waiting"):
		sl.add_theme_color_override("font_color", GameUiStyle.BERRY)
	v.add_child(sl)
	var bar := GameUiStyle.need_bar(s.progress * 100.0, 6, GameUiStyle.GOLD)
	v.add_child(bar)
	h.add_child(v)
	var sid := s.id
	h.add_child(GameUiStyle.button("⇧", "GhostButton", func() -> void:
		ui.submit({"type": "prioritize_blueprint", "structure": sid}, func(_r: Dictionary) -> void: _fill_sites.call_deferred()),
		tr("Build this first")))
	h.add_child(GameUiStyle.button("◎", "GhostButton", func() -> void: ui.select_structure(sid), tr("Show")))
	h.add_child(GameUiStyle.button("✕", "GhostButton", func() -> void:
		ui.build_tool.demolish(sid)
		_fill_sites.call_deferred(), tr("Cancel (materials return)")))
	return p
