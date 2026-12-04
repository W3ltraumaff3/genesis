class_name GoalsPanel
extends PanelContainer
## Goals (G): three active milestones with progress and faith rewards, and
## the checklist for the next settlement tier. Collapses to its header.

var ui: GameUi
var collapsed := false
## The player unfolded the panel (button or G): a decision card that needs
## room folds it only when it first shows up, not again every half second
## (0.3.0 playtest: the goals snapped shut while a card waited).
var user_unfolded := false

var _body: VBoxContainer
var _goals: VBoxContainer
var _tier_title: Label
var _tier_list: VBoxContainer
var _arrow: Button
var _sig := ""
var _scenario: Label


func _ready() -> void:
	name = "GoalsPanel"
	theme_type_variation = "GamePanel"
	custom_minimum_size = Vector2(340, 0)
	var v := GameUiStyle.vbox(8)
	add_child(v)
	var head := GameUiStyle.hbox(8)
	var icon := TextureRect.new()
	icon.texture = UiIcons.glyph("flag", 48)
	icon.custom_minimum_size = Vector2(24, 24)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	head.add_child(icon)
	var title := GameUiStyle.label(tr("Goals"), "PanelTitle")
	title.add_theme_font_size_override("font_size", 22)
	head.add_child(title)
	head.add_child(GameUiStyle.spacer())
	head.add_child(GameUiStyle.label("G", "KeyHint"))
	_arrow = GameUiStyle.button("▴", "GhostButton", toggle_collapsed, tr("Fold the goals (G)"))
	head.add_child(_arrow)
	v.add_child(head)
	_body = GameUiStyle.vbox(8)
	v.add_child(_body)
	_scenario = GameUiStyle.label("", "Small", true)
	_scenario.add_theme_color_override("font_color", GameUiStyle.WOOD)
	_scenario.visible = false
	_body.add_child(_scenario)
	_goals = GameUiStyle.vbox(8)
	_body.add_child(_goals)
	_body.add_child(HSeparator.new())
	_tier_title = GameUiStyle.label("", "SectionTitle")
	_body.add_child(_tier_title)
	_tier_list = GameUiStyle.vbox(3)
	_body.add_child(_tier_list)


func toggle_collapsed() -> void:
	set_collapsed(not collapsed)
	user_unfolded = not collapsed


func set_collapsed(c: bool) -> void:
	collapsed = c
	_body.visible = not c
	_arrow.text = "▾" if c else "▴"


func refresh() -> void:
	var w := ui.world() if ui != null else null
	var t := ui.town() if ui != null else null
	if w == null or t == null:
		return
	var s := ui.summary()
	var all := GameUiData.goals(w, t, s)
	var active := GameUiData.active_goals(all, 3)
	var checks := GameUiData.tier_checklist(w, t, s)
	# Scenario (ECON: World.scenario {id, state, day_limit, text}).
	var sc: Variant = GameUiData.field(w, "scenario")
	if sc is Dictionary and not (sc as Dictionary).is_empty() and str((sc as Dictionary).get("id", "")) != "":
		var d: Dictionary = sc
		var state := str(d.get("state", "running"))
		var line := tr("Scenario: %s") % tr(str(d.get("text", d["id"])))
		if state == "won":
			line += "
" + tr("Won! %s") % str(d.get("result", ""))
		elif state == "lost":
			line += "
" + tr("Lost: %s") % str(d.get("result", ""))
		elif int(d.get("day_limit", 0)) > 0:
			line += "
" + tr("Day %d of %d") % [w.day() + 1, int(d["day_limit"])]
		_scenario.text = line
		_scenario.visible = true
	else:
		_scenario.visible = false
	var sig := str(active) + str(checks)
	if sig == _sig:
		return
	_sig = sig
	GameUiStyle.clear(_goals)
	if active.is_empty():
		_goals.add_child(GameUiStyle.label(tr("Every milestone reached. Well done!"), "Muted", true))
	for g in active:
		_goals.add_child(_goal_row(g))
	GameUiStyle.clear(_tier_list)
	if checks.is_empty():
		_tier_title.text = tr("%s: the highest tier") % GameUiData.tier_name(t.tier).to_upper()
	else:
		_tier_title.text = tr("TO BECOME A %s") % GameUiData.tier_name(t.tier + 1).to_upper()
		for c in checks:
			var h := GameUiStyle.hbox(8)
			var mark := TextureRect.new()
			mark.texture = UiIcons.glyph("up" if bool(c["done"]) else "chain", 32)
			mark.custom_minimum_size = Vector2(16, 16)
			mark.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			mark.modulate = Color.WHITE if bool(c["done"]) else Color(1, 1, 1, 0.55)
			mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			h.add_child(mark)
			var l := GameUiStyle.label(str(c["label"]), "Small" if bool(c["done"]) else "SmallMuted")
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			h.add_child(l)
			var val := GameUiStyle.label(str(c["value"]), "Hint")
			if bool(c["done"]):
				val.add_theme_color_override("font_color", GameUiStyle.LEAF)
			h.add_child(val)
			_tier_list.add_child(h)


func _goal_row(g: Dictionary) -> Control:
	var p := PanelContainer.new()
	p.theme_type_variation = "GameRow"
	var v := GameUiStyle.vbox(3)
	p.add_child(v)
	var h := GameUiStyle.hbox(6)
	var title := GameUiStyle.label(str(g["title"]), "Value")
	title.add_theme_font_size_override("font_size", GameUiStyle.FONT_SMALL)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	h.add_child(title)
	if str(g["reward"]) != "":
		var r := PanelContainer.new()
		r.theme_type_variation = "Badge"
		var rh := GameUiStyle.hbox(3)
		var fi := TextureRect.new()
		fi.texture = UiIcons.icon("faith", 32)
		fi.custom_minimum_size = Vector2(14, 14)
		fi.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		fi.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		rh.add_child(fi)
		rh.add_child(GameUiStyle.label(str(g["reward"]).trim_suffix(" faith"), "Hint"))
		r.add_child(rh)
		r.tooltip_text = tr("Reward: %s") % str(g["reward"])
		r.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		h.add_child(r)
	v.add_child(h)
	if str(g["text"]) != "":
		v.add_child(GameUiStyle.label(str(g["text"]), "Caption", true))
	var bh := GameUiStyle.hbox(8)
	var bar := GameUiStyle.need_bar(float(g["progress"]) * 100.0, 8, GameUiStyle.GOLD)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bh.add_child(bar)
	bh.add_child(GameUiStyle.label(str(g["value"]), "Hint"))
	v.add_child(bh)
	return p
