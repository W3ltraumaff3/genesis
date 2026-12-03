class_name ResearchWindow
extends UiWindow
## Research (T): knowledge per day and where it comes from, the tech being
## researched, and the techs of every stage reached so far (plans/
## PROGRESSION_PLAN.md §3). Techs the next stage needs are marked; the next
## stage's techs are shown locked. Choosing one sends the `research` command.

var _head: VBoxContainer
var _list: VBoxContainer
var _sig := ""


func _ready() -> void:
	name = "Research"
	modal = true
	_setup_window(tr("Research"), UiIcons.icon("knowledge_book" if ResourceLoader.exists(UiIcons.ICONS + "knowledge_book.png") else "knowledge", 64), "T")
	_head = GameUiStyle.vbox(6)
	body.add_child(_head)
	body.add_child(HSeparator.new())
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_list = GameUiStyle.vbox(10)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(_list)
	body.add_child(sc)


func _panel_rect(vp: Vector2) -> Rect2:
	var w := minf(760.0, vp.x - 64.0)
	var top := float(GameUiStyle.HUD_HEIGHT) + 16.0
	return Rect2((vp.x - w) * 0.5, top, w, vp.y - top - 90.0)


func open(_tab: int = -1) -> void:
	_sig = ""
	super.open(_tab)


func refresh() -> void:
	if not visible or ui == null:
		return
	var w := ui.world()
	var t := ui.town()
	if w == null or t == null:
		return
	var r := SimProgress.research(t)
	var cur := str(r.get("current", ""))
	var prog: Dictionary = r.get("progress", {})
	var sig := "%d|%s|%d|%d|%d" % [t.id, cur, (r["done"] as Array).size(), int(float(prog.get(cur, 0.0)) * 10.0), t.tier]
	if sig == _sig:
		return
	_sig = sig
	_fill_head(w, t, r)
	_fill_list(w, t, r)


func _fill_head(w: World, t: Town, r: Dictionary) -> void:
	GameUiStyle.clear(_head)
	var kpd := SimProgress.knowledge_per_day(w, t)
	var line := GameUiStyle.label(tr("Knowledge: %.1f per day") % kpd, "Value")
	var tip := ""
	for term in SimProgress.knowledge_terms(w, t):
		tip += "%s  +%.1f\n" % [tr(str(term["label"])), float(term["value"])]
	line.tooltip_text = tip.strip_edges()
	line.mouse_filter = Control.MOUSE_FILTER_STOP
	_head.add_child(line)
	_head.add_child(GameUiStyle.label(tr("Schools, libraries and pupils make knowledge. Pick what to learn next; nothing is lost while you choose."), "Caption", true))
	var cur := str(r.get("current", ""))
	if cur.is_empty():
		var banked := float(r.get("bank", 0.0))
		_head.add_child(GameUiStyle.label(tr("Nothing being researched (%.0f knowledge saved up)") % banked, "SmallMuted", true))
		return
	var td := SimProgress.tech(cur)
	var cost := float(td.get("cost", 1))
	var have := float((r.get("progress", {}) as Dictionary).get(cur, 0.0))
	var h := GameUiStyle.hbox(8)
	var name := GameUiStyle.label(tr("Researching: %s") % tr(str(td.get("name", cur))), "Small")
	name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(name)
	var days := (cost - have) / maxf(0.1, SimProgress.knowledge_per_day(w, t))
	h.add_child(GameUiStyle.label(tr("%.0f / %.0f · about %.1f days") % [have, cost, days], "Hint"))
	_head.add_child(h)
	_head.add_child(GameUiStyle.need_bar(100.0 * have / maxf(1.0, cost), 8, GameUiStyle.GOLD))


func _fill_list(w: World, t: Town, r: Dictionary) -> void:
	GameUiStyle.clear(_list)
	var top := mini(t.tier + 1, SimProgress.open_top())
	for st in range(1, top + 1):
		var ids := SimProgress.techs_of_stage(st)
		if ids.is_empty():
			continue
		var title := GameUiStyle.label(tr(SimProgress.stage_name(st)).to_upper(), "SectionTitle")
		_list.add_child(title)
		if st > t.tier:
			_list.add_child(GameUiStyle.label(tr("Opens when %s becomes a %s.") % [t.name, tr(SimProgress.stage_name(st)).to_lower()], "Caption", true))
		for id in ids:
			_list.add_child(_tech_row(w, t, r, id))


func _tech_row(w: World, t: Town, r: Dictionary, id: String) -> Control:
	var td := SimProgress.tech(id)
	var p := PanelContainer.new()
	p.theme_type_variation = "GameRow"
	var h := GameUiStyle.hbox(10)
	p.add_child(h)
	var v := GameUiStyle.vbox(2)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var nh := GameUiStyle.hbox(6)
	var name := GameUiStyle.label(tr(str(td.get("name", id))), "Value")
	name.add_theme_font_size_override("font_size", GameUiStyle.FONT_SMALL)
	nh.add_child(name)
	if bool(td.get("required", false)):
		var req := GameUiStyle.label(tr("needed for the next stage"), "Hint")
		req.add_theme_color_override("font_color", GameUiStyle.BERRY)
		req.tooltip_text = tr("The town can only reach its next stage once this is known")
		req.mouse_filter = Control.MOUSE_FILTER_STOP
		nh.add_child(req)
	v.add_child(nh)
	var text := tr(str(td.get("text", "")))
	var unlocks: Array[String] = []
	for bid in SimCatalog.building_ids():
		if str(SimCatalog.building(bid).get("tech", "")) == id and not SimCatalog.is_coming_later(SimCatalog.building(bid)):
			unlocks.append(GameUiData.building_name(bid))
	if not unlocks.is_empty():
		text += " " + tr("Unlocks: %s.") % ", ".join(unlocks)
	v.add_child(GameUiStyle.label(text, "Caption", true))
	var coins := SimProgress.coins_for_tech(w, t, id)
	var cost_text := tr("%d knowledge") % int(td.get("cost", 0))
	if coins > 0 and not (r.get("paid", []) as Array).has(id):
		cost_text += " · " + tr("%d coins") % coins
	v.add_child(GameUiStyle.label(cost_text, "Hint"))
	h.add_child(v)
	var cur := str(r.get("current", ""))
	if SimProgress.has_tech(t, id):
		var done := GameUiStyle.label(tr("Known"), "Hint")
		done.add_theme_color_override("font_color", GameUiStyle.LEAF)
		h.add_child(done)
	elif cur == id:
		var prog := float((r.get("progress", {}) as Dictionary).get(id, 0.0))
		h.add_child(GameUiStyle.label(tr("Researching %d%%") % int(100.0 * prog / maxf(1.0, float(td.get("cost", 1)))), "Hint"))
	else:
		var why := SimProgress.research_fail(w, t, id)
		var b := GameUiStyle.button(tr("Research"), "PrimaryButton", func() -> void:
			ui.submit({"type": "research", "town": t.id, "tech": id}, func(_res: Dictionary) -> void:
				_sig = ""
				refresh.call_deferred()))
		b.disabled = not why.is_empty()
		if not why.is_empty():
			b.tooltip_text = tr(str(SimCommands.REASONS.get(why, why)))
			var after: Array = td.get("after", [])
			if why == "tech_after" and not after.is_empty():
				b.tooltip_text += ": " + str(SimProgress.tech(str(after[0])).get("name", after[0]))
		h.add_child(b)
	return p
