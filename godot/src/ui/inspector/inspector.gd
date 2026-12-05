class_name Inspector
extends PanelContainer
## Inspector (left): details of the selected person, building, household or
## town. Person: portrait, age and stage, clickable family links, household
## and home (move), job assignment, needs, happiness breakdown with reasons,
## traits, memories, devotion, current activity and a chat with Ai.dialogue
## (typing indicator, offline fallback). Building: state and construction
## needs ("Waiting for 8 stone"), residents/workers, coverage, condition,
## demolish/upgrade. Town: overview, stock, policies, alerts.
## Co-op (ui.md §11c): relatives in another town say where they live
## ("(in Oakford)"); a shareable service has a "Shared with neighbours"
## toggle and lists the towns it also serves; a site of another god's town
## takes materials from the player's towns ("Send materials…"); every site
## lists who contributed ("Oakford sent 30 stone").

const WIDTH := 410

var ui: GameUi
var kind := ""
var id := 0

var _scroll: ScrollContainer
var _body: VBoxContainer
var _updaters: Array[Callable] = []
var _sig := ""
var _chat_log: VBoxContainer
var _chat_input: LineEdit
var _chat_typing: Label
var _chat_history: Dictionary = {}     ## person id -> [{god, reply, source}]
var _chat_busy: Dictionary = {}        ## person id -> true while waiting
var _dots := 0.0
var _send_open := false                ## "Send materials…" rows shown
var _send_from := 0                    ## town the materials come from (0 = first)


func _ready() -> void:
	name = "Inspector"
	theme_type_variation = "GamePanel"
	custom_minimum_size = Vector2(WIDTH, 0)
	visible = false
	size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_scroll)
	_body = GameUiStyle.vbox(10)
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_body)
	ui.selection_changed.connect(_on_selection)


func _on_selection(k: String, i: int) -> void:
	if k != kind or i != id:
		_send_open = false
	kind = k
	id = i
	_sig = ""
	visible = k != "" and i != 0
	refresh()
	_scroll.scroll_vertical = 0


func refresh() -> void:
	if not visible or ui == null:
		return
	var w := ui.world()
	if w == null:
		return
	var sig := _signature(w)
	if sig == "":
		ui.select("", 0)
		return
	if sig != _sig:
		_sig = sig
		_rebuild(w)
	for u in _updaters:
		u.call()
	_fit_height()


## As tall as the content, at most the free height of the left column.
func _fit_height() -> void:
	var col := get_parent() as Control
	if col == null:
		return
	var used := 0.0
	for c in col.get_children():
		if c != self and (c as Control).visible:
			used += (c as Control).get_combined_minimum_size().y + 10.0
	# The room comes from the column's anchors and offsets, not its size: a
	# container grows to fit its children, so measuring it fed the panel's own
	# height back in and the panel grew to the bottom, then shrank again
	# (0.3.0 playtest; the event cards had the same bug).
	var room := col.size.y
	var holder := col.get_parent() as Control
	if holder != null:
		room = holder.size.y * (col.anchor_bottom - col.anchor_top) + col.offset_bottom - col.offset_top
	var avail := maxf(200.0, room - used - 36.0)
	var want := _body.get_combined_minimum_size().y + 4.0
	var h := minf(want, avail)
	if absf(_scroll.custom_minimum_size.y - h) >= 2.0:
		_scroll.custom_minimum_size.y = h


func _process(delta: float) -> void:
	if _chat_typing != null and is_instance_valid(_chat_typing) and _chat_typing.visible:
		_dots += delta * 3.0
		var n := int(_dots) % 4
		_chat_typing.text = (_chat_typing.get_meta("base", "") as String) + ".".repeat(n)


## Changes in these values rebuild the panel; everything else updates in place.
func _signature(w: World) -> String:
	match kind:
		"person":
			var p: Person = w.people.get(id)
			if p == null:
				return ""
			var hh: Household = w.households.get(p.household_id)
			return "p%d|%s|%d|%d|%d|%d|%d|%s|%d|%d|%d|%s|%d|%d|%s" % [id, p.alive, p.stage, p.partner_id, p.household_id,
				hh.home_id if hh != null else 0, p.workplace_id, p.profession, GameUiData.children_of(w, id).size(),
				p.memories.size(), w.structures_revision, SimLifeGoals.goal_id(p), p.goal_offer.size(), p.goal_history.size(),
				_kin_towns(w, p)]
		"structure":
			var s: Structure = w.structures.get(id)
			if s == null:
				return ""
			return "s%d|%d|%d|%d|%d|%s|%s|%d" % [id, s.state, s.level, w.structures_revision, w.people_rev, s.consecrated, s.shared,
				w.towns.size()]
		"town":
			var t: Town = w.towns.get(id)
			return "" if t == null else "t%d|%d|%d|%s" % [id, t.tier, w.structures_revision, GameUiData.blessing_left(w, t) > 0]
		"household":
			var hh: Household = w.households.get(id)
			return "" if hh == null else "h%d|%d|%d|%d" % [id, hh.home_id, hh.member_ids.size(), w.people_rev]
	return ""


func _rebuild(w: World) -> void:
	var keep_text := _chat_input.text if _chat_input != null and is_instance_valid(_chat_input) else ""
	var keep_scroll := _scroll.scroll_vertical
	GameUiStyle.clear(_body)
	_updaters.clear()
	_chat_log = null
	_chat_input = null
	_chat_typing = null
	match kind:
		"person":
			_build_person(w, w.people[id])
		"structure":
			_build_structure(w, w.structures[id])
		"town":
			_build_town(w, w.towns[id])
		"household":
			_build_household(w, w.households[id])
	if _chat_input != null:
		_chat_input.text = keep_text
	_scroll.set_deferred("scroll_vertical", keep_scroll)


# --- building blocks ---------------------------------------------------------------------

func _header(tex: Texture2D, title: String, subtitle: String, tex_size: int = 84) -> HBoxContainer:
	var h := GameUiStyle.hbox(12)
	var pic := TextureRect.new()
	pic.texture = tex
	pic.custom_minimum_size = Vector2(tex_size, tex_size)
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	h.add_child(pic)
	var v := GameUiStyle.vbox(2)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	var t := GameUiStyle.label(title, "PanelTitle", true)
	v.add_child(t)
	var s := GameUiStyle.label(subtitle, "Muted", true)
	s.add_theme_font_size_override("font_size", GameUiStyle.FONT_SMALL)
	v.add_child(s)
	h.add_child(v)
	var close := GameUiStyle.button("✕", "GhostButton", func() -> void: ui.select("", 0), tr("Close (Esc)"))
	close.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	h.add_child(close)
	_body.add_child(h)
	return h


func _section(title: String) -> VBoxContainer:
	var v := GameUiStyle.vbox(5)
	var l := GameUiStyle.label(title.to_upper(), "SectionTitle")
	v.add_child(l)
	_body.add_child(v)
	return v


func _kv(parent: Container, key: String, value: String) -> Label:
	var h := GameUiStyle.hbox(8)
	var k := GameUiStyle.label(key, "SmallMuted")
	k.custom_minimum_size = Vector2(110, 0)
	h.add_child(k)
	var v := GameUiStyle.label(value, "Small", true)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(v)
	parent.add_child(h)
	return v


func _bar_row(parent: Container, key: String, value: float, color: Color = Color(0, 0, 0, 0)) -> ProgressBar:
	var h := GameUiStyle.hbox(8)
	var k := GameUiStyle.label(key, "SmallMuted")
	k.custom_minimum_size = Vector2(96, 0)
	h.add_child(k)
	var b := GameUiStyle.need_bar(value, 10, color)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(b)
	parent.add_child(h)
	return b


## Where a person's relatives live, so a move to another town rebuilds the panel.
static func _kin_towns(w: World, p: Person) -> String:
	var parts: Array[String] = [str(p.town_id)]
	var kin: Array[int] = []
	for par in p.parent_ids:
		kin.append(int(par))
	kin.append(p.partner_id)
	for c in GameUiData.children_of(w, p.id):
		kin.append(int(c))
	for k in kin:
		var q: Person = w.people.get(k)
		if q != null:
			parts.append(str(q.town_id))
	return ",".join(parts)


## " (in Oakford)" when the living person `q` lives in another town than
## `home_town` ("" otherwise).
static func away_note(w: World, q: Person, home_town: int) -> String:
	if q == null or not q.alive or home_town == 0 or q.town_id == home_town or q.town_id == 0:
		return ""
	var t: Town = w.towns.get(q.town_id)
	return " " + TranslationServer.translate("(in %s)") % t.name if t != null else ""


func _person_chip(w: World, pid: int, role: String = "", home_town: int = 0) -> Button:
	var p: Person = w.people.get(pid)
	var b := Button.new()
	b.theme_type_variation = "RowButton"
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.icon = UiIcons.portrait(p, 48)
	b.add_theme_constant_override("icon_max_width", 26)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	if p == null:
		b.text = tr("Unknown")
		return b
	var years := GameUiData.age_years(w, p)
	b.text = "%s%s, %d" % [p.first_name, (" " + p.family_name) if role == "" else "", years]
	if role != "":
		b.text = "%s · %s" % [b.text, role]
	b.text += away_note(w, p, home_town)
	if not p.alive:
		b.modulate = Color(1, 1, 1, 0.55)
		b.text += " †"
	b.tooltip_text = tr("%s, %s. Click to inspect") % [GameUiData.display_name(p), GameUiData.stage_name(p.stage).to_lower()]
	b.pressed.connect(func() -> void: ui.select_person(pid))
	return b


func _flow() -> HFlowContainer:
	var f := HFlowContainer.new()
	f.add_theme_constant_override("h_separation", 4)
	f.add_theme_constant_override("v_separation", 4)
	return f


# --- person ---------------------------------------------------------------------------------

func _build_person(w: World, p: Person) -> void:
	var years := GameUiData.age_years(w, p)
	var sub := "%s · %d %s · %s" % [GameUiData.stage_name(p.stage), years, tr("years") if years != 1 else tr("year"),
		tr("female") if p.sex == Person.Sex.FEMALE else tr("male")]
	if not p.alive:
		var dt: Variant = GameUiData.field(p, "death_tick")
		sub = tr("Died in year %d, aged %d") % [GameUiData.year_of(int(dt) if dt != null and int(dt) >= 0 else w.tick), years]
		var cause := str(GameUiData.field(p, "death_cause", ""))
		if cause != "":
			sub += " · " + tr(cause)
	_header(UiIcons.portrait(p, 128), GameUiData.display_name(p), sub, 92)
	var actions := GameUiStyle.hbox(6)
	actions.add_child(GameUiStyle.button(tr("Locate"), "SecondaryButton", func() -> void: ui.select_person(id, true), tr("Move the camera to them")))
	actions.add_child(GameUiStyle.button(tr("Follow"), "SecondaryButton", func() -> void: ui.follow_person(id), tr("Keep the camera on them (double-click in the world)")))
	actions.add_child(GameUiStyle.button(tr("Family tree"), "SecondaryButton", func() -> void:
		ui.register.show_family(p.family_name, id), tr("Open the family tree")))
	if p.alive:
		var mb := GameUiStyle.button(tr("Miracles"), "SecondaryButton", func() -> void: ui.powers.open_for(id),
			tr("Open Miracles with them as the target (F)"))
		mb.name = "MiraclesFor"
		mb.icon = UiIcons.icon("faith", 48)
		mb.add_theme_constant_override("icon_max_width", 18)
		for k in ["icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_focus_color", "icon_hover_pressed_color"]:
			mb.add_theme_color_override(k, Color.WHITE)
		actions.add_child(mb)
	for b in actions.get_children():
		(b as Button).add_theme_font_size_override("font_size", GameUiStyle.FONT_SMALL)
	_body.add_child(actions)
	# Activity and flags.
	var now := GameUiStyle.label("", "Small", true)
	now.add_theme_color_override("font_color", GameUiStyle.WOOD)
	_body.add_child(now)
	var note := GameUiStyle.label("", "Small", true)
	note.add_theme_color_override("font_color", GameUiStyle.BERRY)
	_body.add_child(note)
	var flags := _flow()
	_body.add_child(flags)
	var pid := p.id
	_updaters.append(func() -> void:
		var q: Person = ui.world().people.get(pid)
		if q != null:
			note.text = GameUiData.status_note(q)
			note.visible = note.text != "")
	_updaters.append(func() -> void:
		var q: Person = ui.world().people.get(pid)
		if q == null:
			return
		now.text = ("“%s”" % q.activity) if q.activity != "" else tr("Resting")
		GameUiStyle.clear(flags)
		for f in GameUiData.status_flags(ui.world(), q):
			var chip := PanelContainer.new()
			chip.theme_type_variation = "Badge"
			var h := GameUiStyle.hbox(4)
			var ic := TextureRect.new()
			ic.texture = UiIcons.glyph(str(GameUiData.STATUS_GLYPHS[f]), 32)
			ic.custom_minimum_size = Vector2(16, 16)
			ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			h.add_child(ic)
			h.add_child(GameUiStyle.label(tr(str(GameUiData.STATUS_TEXT[f])), "Hint"))
			chip.add_child(h)
			flags.add_child(chip))
	# Family.
	var fam := _section(tr("Family"))
	var links := _flow()
	fam.add_child(links)
	var home := p.town_id
	for par in p.parent_ids:
		if w.people.has(par):
			links.add_child(_person_chip(w, par, tr("mother") if (w.people[par] as Person).sex == Person.Sex.FEMALE else tr("father"), home))
	if p.partner_id != 0 and w.people.has(p.partner_id):
		var partner: Person = w.people[p.partner_id]
		links.add_child(_person_chip(w, p.partner_id, tr("wife") if partner.sex == Person.Sex.FEMALE else tr("husband"), home))
	for c in GameUiData.children_of(w, p.id):
		links.add_child(_person_chip(w, c, tr("daughter") if (w.people[c] as Person).sex == Person.Sex.FEMALE else tr("son"), home))
	for s in GameUiData.siblings_of(w, p):
		links.add_child(_person_chip(w, s, tr("sister") if (w.people[s] as Person).sex == Person.Sex.FEMALE else tr("brother"), home))
	if links.get_child_count() == 0:
		fam.add_child(GameUiStyle.label(tr("No relatives in the valley."), "Caption"))
	# Home and work.
	var hw := _section(tr("Home and work"))
	var hh: Household = w.households.get(p.household_id)
	var hrow := GameUiStyle.hbox(6)
	var hh_id := hh.id if hh != null else 0
	var hb := GameUiStyle.button(tr("The %s household") % hh.name if hh != null else tr("No household"), "LinkButtonInk",
		func() -> void: ui.select("household", hh_id))
	hrow.add_child(GameUiStyle.label(tr("Household"), "SmallMuted"))
	hrow.add_child(hb)
	hw.add_child(hrow)
	_home_row(w, p, hh, hw)
	_job_row(w, p, hw)
	# Needs and happiness.
	var nd := _section(tr("Needs"))
	var bars: Dictionary = {}
	for k in GameUiData.NEED_ORDER:
		bars[k] = _bar_row(nd, tr(str(GameUiData.NEED_NAMES[k])), float(p.needs.get(k, 50.0)))
	var hp := _section(tr("Happiness"))
	var hbar := _bar_row(hp, tr("Overall"), p.happiness)
	var reasons := GameUiStyle.vbox(2)
	hp.add_child(reasons)
	_updaters.append(func() -> void:
		var q: Person = ui.world().people.get(pid)
		if q == null:
			return
		for k in bars:
			var b: ProgressBar = bars[k]
			var v := float(q.needs.get(k, 50.0))
			b.value = v
			GameUiStyle.set_bar_color(b, GameUiStyle.mood_color(v))
		hbar.value = q.happiness
		GameUiStyle.set_bar_color(hbar, GameUiStyle.mood_color(q.happiness))
		GameUiStyle.clear(reasons)
		var rs := GameUiData.happiness_reasons(ui.world(), q)
		for i in mini(rs.size(), 6):
			var r: Dictionary = rs[i]
			var h := GameUiStyle.hbox(8)
			var val := float(r["value"])
			var vl := GameUiStyle.label(("+%d" % int(val)) if val > 0 else str(int(val)), "Value")
			vl.custom_minimum_size = Vector2(40, 0)
			vl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			vl.add_theme_font_size_override("font_size", GameUiStyle.FONT_SMALL)
			vl.add_theme_color_override("font_color", GameUiStyle.LEAF if val > 0 else GameUiStyle.BERRY)
			h.add_child(vl)
			h.add_child(GameUiStyle.label(str(r["text"]), "Small"))
			reasons.add_child(h))
	_build_dream(w, p)
	# Character: trait words, temperament, skills.
	_build_character(p)
	# Devotion (faith and rival gods).
	var dev := GameUiData.devotion(p)
	if not dev.is_empty():
		var dsec := _section(tr("Devotion"))
		var multi := dev.size() > 1
		var fear: Variant = GameUiData.field(p, "fear")
		var grudge: Variant = GameUiData.field(p, "god_resentment")
		for god in dev:
			var col := ui.player_color(int(god)) if int(god) != 0 else GameUiStyle.GOLD
			var name := (ui.player_name(int(god)) if int(god) != 0 else tr("The gods")) if multi else tr("Belief")
			_bar_row(dsec, name, float(dev[god]), col)
			if fear is Dictionary and float((fear as Dictionary).get(god, 0.0)) >= 5.0:
				_bar_row(dsec, tr("Fear"), float(fear[god]), GameUiStyle.SKY)
			if grudge is Dictionary and float((grudge as Dictionary).get(god, 0.0)) >= 5.0:
				_bar_row(dsec, tr("Resentment"), float(grudge[god]), GameUiStyle.BERRY_LIGHT)
		if bool(GameUiData.field(p, "has_tool", false)):
			dsec.add_child(GameUiStyle.label(tr("Works with a tool (+25%)"), "Caption"))
	# Bonds.
	var bonds := GameUiData.bonds(w, p)
	if not bonds.is_empty():
		var bsec := _section(tr("Friends and rivals"))
		var bf := _flow()
		bsec.add_child(bf)
		for bd in bonds:
			var chip := _person_chip(w, int(bd["id"]), tr(str(bd["kind"])))
			if str(bd["kind"]) in ["rival", "feud"]:
				chip.add_theme_color_override("font_color", GameUiStyle.BERRY)
			bf.add_child(chip)
	# Memories (newest first).
	if not p.memories.is_empty():
		var msec := _section(tr("Memories"))
		var shown := 0
		for i in range(p.memories.size() - 1, -1, -1):
			var m: Variant = p.memories[i]
			var line := str(m.get("text", m.get("kind", ""))) if m is Dictionary else str(m)
			var tl := GameUiStyle.label("• " + line, "Small", true)
			msec.add_child(tl)
			shown += 1
			if shown >= 6:
				break
	if p.alive:
		_build_chat(w, p)


## Dream: the life goal, how it is going and the last outcome (ui.md §11b).
func _build_dream(w: World, p: Person) -> void:
	if not p.alive or p.stage < Person.Stage.ADULT:
		return
	var last := SimLifeGoals.last_outcome(w, p)
	if not SimLifeGoals.has_goal(p) and p.goal_offer.is_empty() and last == "":
		return
	var sec := _section(tr("Dream"))
	sec.name = "DreamSection"
	if SimLifeGoals.has_goal(p):
		var main := GameUiStyle.label(tr("Dreams of %s") % SimLifeGoals.dream(w, p), "Value", true)
		main.name = "DreamText"
		sec.add_child(main)
		var hint := GameUiStyle.label("", "Small", true)
		hint.add_theme_color_override("font_color", GameUiStyle.WOOD)
		sec.add_child(hint)
		var pid := p.id
		_updaters.append(func() -> void:
			var q: Person = ui.world().people.get(pid)
			if q != null and SimLifeGoals.has_goal(q):
				hint.text = SimLifeGoals.hint(ui.world(), q)
				hint.visible = hint.text != "")
	elif not p.goal_offer.is_empty():
		sec.add_child(GameUiStyle.label(tr("Thinking about what they want from life…"), "Small", true))
	if last != "":
		var ll := GameUiStyle.label(last, "Hint", true)
		sec.add_child(ll)


func _home_row(w: World, p: Person, hh: Household, parent: Container) -> void:
	var h := GameUiStyle.hbox(8)
	var k := GameUiStyle.label(tr("Home"), "SmallMuted")
	k.custom_minimum_size = Vector2(110, 0)
	h.add_child(k)
	var opt := OptionButton.new()
	opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	opt.focus_mode = Control.FOCUS_NONE
	opt.add_theme_font_size_override("font_size", GameUiStyle.FONT_SMALL)
	var cur := hh.home_id if hh != null else 0
	opt.add_item(GameUiData.home_text(w, p) if cur != 0 else tr("No home"), cur)
	var move_type := GameUi.command_type(["move_household", "move_home", "assign_home"])
	if hh != null and p.alive:
		var size := SimTowns.members(w, hh).size()
		for sid in SimTowns.index(w, hh.town_id)["homes"]:
			if sid == cur:
				continue
			var s: Structure = w.structures[sid]
			var cap := SimHomes.capacity(s)
			var load := SimTowns.home_load(w, sid)
			if load.y < cap.y and load.x + size <= cap.x:
				opt.add_item(tr("Move to the %s (%d free beds)") % [tr(SimHomes.name_of(s)).to_lower(), cap.x - load.x], sid)
	opt.disabled = move_type == "" or opt.item_count < 2
	opt.tooltip_text = tr("Move the household to another free home") if move_type != "" else tr("Moving house arrives with the families update")
	if opt.item_count < 2 and move_type != "":
		opt.tooltip_text = tr("No other home has room for this household")
	opt.item_selected.connect(func(i: int) -> void:
		var to := opt.get_item_id(i)
		if to != cur and hh != null:
			ui.submit({"type": move_type, "household": hh.id, "home": to, "structure": to}))
	h.add_child(opt)
	if cur != 0:
		h.add_child(GameUiStyle.button("◎", "GhostButton", func() -> void: ui.select_structure(cur), tr("Show the home")))
	parent.add_child(h)


func _job_row(w: World, p: Person, parent: Container) -> void:
	var h := GameUiStyle.hbox(8)
	var k := GameUiStyle.label(tr("Job"), "SmallMuted")
	k.custom_minimum_size = Vector2(110, 0)
	h.add_child(k)
	if not SimTowns.can_work(p):
		h.add_child(GameUiStyle.label(GameUiData.job_text(w, p), "Small"))
		parent.add_child(h)
		return
	var opt := OptionButton.new()
	opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	opt.focus_mode = Control.FOCUS_NONE
	opt.add_theme_font_size_override("font_size", GameUiStyle.FONT_SMALL)
	opt.add_item(tr("No job"), 0)
	opt.add_item(tr("Builder"), -1)
	var sel := 0
	if p.workplace_id == 0 and p.profession == "builder":
		sel = 1
	for sid in SimTowns.index(w, p.town_id)["workplaces"]:
		var s: Structure = w.structures[sid]
		var slots := SimCatalog.job_slots(SimCatalog.building(s.type))
		var used := SimTowns.workers_of(w, sid)
		if sid != p.workplace_id and used >= slots:
			continue
		opt.add_item("%s (%d/%d)" % [GameUiData.building_name(s.type), used, slots], sid)
		if sid == p.workplace_id:
			sel = opt.item_count - 1
	opt.select(sel)
	opt.tooltip_text = tr("Suggest a job. They take it if a slot is free.")
	var pid := p.id
	opt.item_selected.connect(func(i: int) -> void:
		var wp := opt.get_item_id(i)
		var cmd := {"type": "assign_job", "person": pid, "workplace": maxi(0, wp)}
		if wp == -1:
			cmd["profession"] = "builder"
		ui.submit(cmd, func(r: Dictionary) -> void:
			if bool(r.get("ok", false)):
				ui.toast(tr("%s takes the job") % (ui.world().people[pid] as Person).first_name, "ok")))
	h.add_child(opt)
	if p.workplace_id != 0:
		var wp_id := p.workplace_id
		h.add_child(GameUiStyle.button("◎", "GhostButton", func() -> void: ui.select_structure(wp_id), tr("Show the workplace")))
	parent.add_child(h)


# --- chat ----------------------------------------------------------------------------------

func _build_chat(w: World, p: Person) -> void:
	var sec := _section(tr("Talk to %s") % p.first_name)
	var inset := PanelContainer.new()
	inset.theme_type_variation = "GameInset"
	var v := GameUiStyle.vbox(6)
	inset.add_child(v)
	_chat_log = GameUiStyle.vbox(6)
	v.add_child(_chat_log)
	_chat_typing = GameUiStyle.label("", "Caption")
	_chat_typing.set_meta("base", tr("%s is thinking") % p.first_name)
	_chat_typing.visible = bool(_chat_busy.get(p.id, false))
	v.add_child(_chat_typing)
	var row := GameUiStyle.hbox(6)
	_chat_input = LineEdit.new()
	_chat_input.placeholder_text = tr("Ask %s something…") % p.first_name
	_chat_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_input.max_length = 240
	_chat_input.add_theme_font_size_override("font_size", GameUiStyle.FONT_SMALL)
	var pid := p.id
	_chat_input.text_submitted.connect(func(_t: String) -> void: _send(pid))
	row.add_child(_chat_input)
	row.add_child(GameUiStyle.button(tr("Ask"), "PrimaryButton", func() -> void: _send(pid)))
	v.add_child(row)
	sec.add_child(inset)
	var hist: Array = _chat_history.get(p.id, [])
	if hist.is_empty():
		var hint := GameUiStyle.label(tr("Ask about their family, their work, or what worries them."), "Caption", true)
		_chat_log.add_child(hint)
	for e in hist:
		_add_bubble(str(e["god"]), true, "")
		if str(e.get("reply", "")) != "":
			_add_bubble(str(e["reply"]), false, str(e.get("source", "")))


func _add_bubble(text: String, mine: bool, source: String) -> void:
	if _chat_log == null or not is_instance_valid(_chat_log):
		return
	var row := GameUiStyle.hbox(0)
	var p := PanelContainer.new()
	var bg := Color(GameUiStyle.GOLD, 0.28) if mine else Color(1, 1, 1, 0.65)
	var sb := GameUiStyle.flat(bg, Color(0.42, 0.29, 0.14, 0.2), 1, 12, Vector4(10, 6, 10, 6))
	if mine:
		sb.corner_radius_bottom_right = 3
	else:
		sb.corner_radius_bottom_left = 3
	p.add_theme_stylebox_override("panel", sb)
	var l := GameUiStyle.label(text, "Small", true)
	l.custom_minimum_size = Vector2(250, 0)
	p.add_child(l)
	if not mine and source == "fallback":
		p.tooltip_text = tr("The AI was not available, so this answer comes from a simple template.")
	if mine:
		row.add_child(GameUiStyle.spacer())
		row.add_child(p)
	else:
		row.add_child(p)
		row.add_child(GameUiStyle.spacer())
	_chat_log.add_child(row)


func _send(pid: int) -> void:
	if _chat_input == null or bool(_chat_busy.get(pid, false)):
		return
	var q := _chat_input.text.strip_edges()
	if q == "":
		return
	_chat_input.text = ""
	var hist: Array = _chat_history.get(pid, [])
	var past: Array = []
	for e in hist:
		past.append({"god": e["god"], "reply": e.get("reply", "")})
	var entry := {"god": q, "reply": "", "source": ""}
	hist.append(entry)
	_chat_history[pid] = hist
	if hist.size() == 1:
		GameUiStyle.clear(_chat_log)
	_add_bubble(q, true, "")
	_chat_busy[pid] = true
	if _chat_typing != null:
		_chat_typing.visible = true
	var reply := await ask(pid, q, past)
	entry["reply"] = str(reply.get("text", ""))
	entry["source"] = str(reply.get("source", ""))
	_chat_busy[pid] = false
	if kind == "person" and id == pid and _chat_log != null and is_instance_valid(_chat_log):
		_chat_typing.visible = false
		_add_bubble(entry["reply"], false, entry["source"])
		_scroll.set_deferred("scroll_vertical", 100000)


## Ai.dialogue with a template fallback when there is no Ai autoload.
## Network clients get the host's answer when NET routes AI requests; until
## then Ai answers locally (template fallback on clients).
func ask(pid: int, question: String, past: Array = []) -> Dictionary:
	var w := ui.world()
	var ai := ui.ai
	if ai != null and ai.has_method("dialogue"):
		var t: Variant = ai.call("dialogue", w, pid, question, ui.player_id(), past)
		if t is AiTicket:
			var r: Dictionary = await (t as AiTicket).wait()
			if str(r.get("text", "")) != "":
				return r
	return {"ok": true, "text": AiPrompts.dialogue_fallback(w, pid, question), "source": "fallback"}


# --- structure -----------------------------------------------------------------------------

func _build_structure(w: World, s: Structure) -> void:
	var b := SimCatalog.building(s.type)
	var state: String = [tr("Blueprint"), tr("Under construction"), tr("Finished"), tr("Ruin")][s.state]
	var sub := state
	if s.consecrated:
		sub += " · " + holy_label(s)
	if s.owner_player != 0 and (w.players.size() > 1 or w.mode != "solo"):
		sub += " · " + tr("placed by %s") % ui.player_name(s.owner_player)
	_header(UiIcons.building(s.type, 128), GameUiData.building_name(s.type), sub, 76)
	var sid := s.id
	if s.state != Structure.State.DONE:
		var con := _section(tr("Construction"))
		var status := GameUiStyle.label("", "Value", true)
		con.add_child(status)
		var bar := _bar_row(con, tr("Progress"), s.progress * 100.0, GameUiStyle.GOLD)
		var goods := GameUiStyle.vbox(3)
		con.add_child(goods)
		var builders := GameUiStyle.label("", "Caption", true)
		con.add_child(builders)
		_updaters.append(func() -> void:
			var st: Structure = ui.world().structures.get(sid)
			if st == null:
				return
			var txt := SimConstruction.status_text(ui.world(), st)
			status.text = tr(txt)
			status.add_theme_color_override("font_color", GameUiStyle.BERRY if txt.begins_with("Waiting") else GameUiStyle.INK)
			bar.value = st.progress * 100.0
			GameUiStyle.clear(goods)
			var cost := SimConstruction.cost_of(st)
			for g in SimCatalog.GOODS:
				if not cost.has(g):
					continue
				var h := GameUiStyle.hbox(6)
				var ic := TextureRect.new()
				ic.texture = UiIcons.icon(g, 32)
				ic.custom_minimum_size = Vector2(18, 18)
				ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
				h.add_child(ic)
				var dl := int(st.delivered.get(g, 0))
				var inc := int(st.incoming.get(g, 0))
				var line := tr("%d / %d %s delivered") % [dl, int(cost[g]), tr(g)]
				if inc > 0:
					line += " · " + tr("%d on the way") % inc
				var l := GameUiStyle.label(line, "Small")
				if dl >= int(cost[g]):
					l.add_theme_color_override("font_color", GameUiStyle.LEAF)
				h.add_child(l)
				goods.add_child(h)
			var n := 0
			for pid in SimTowns.residents(ui.world(), st.town_id):
				var q: Person = ui.world().people[pid]
				if q.target_id == sid and (q.action == "build" or q.action == "haul"):
					n += 1
			builders.text = tr("%d villagers working here now") % n if n > 0 else tr("Nobody is working here right now"))
		var row := GameUiStyle.hbox(8)
		row.add_child(GameUiStyle.button(tr("Build first"), "SecondaryButton", func() -> void:
			ui.submit({"type": "prioritize_blueprint", "structure": sid}, func(r: Dictionary) -> void:
				if bool(r.get("ok", false)):
					ui.toast(tr("Builders will go there first"), "ok")), tr("Move this site to the front of the queue")))
		row.add_child(GameUiStyle.button(tr("Cancel"), "DangerButton", func() -> void: ui.build_tool.demolish(sid), tr("Remove the blueprint; delivered materials return")))
		_hasten_button(row, s)
		con.add_child(row)
		_kv(con, tr("Work"), tr("%s hours for builders") % str(snappedf(SimConstruction.work_hours_of(s), 0.1)))
		if SimGreatWork.is_site(s):
			_great_work_rows(w, s)
		_contribution_rows(w, s, con)
		_send_section(w, s)
	else:
		_built_details(w, s, b)
	var desc := _section(tr("About"))
	desc.add_child(GameUiStyle.label(BuildBar.describe(s.type), "Caption", true))


func _hasten_button(row: HBoxContainer, s: Structure) -> void:
	var type := PowersPanel.command_for(PowersPanel.def("hasten"))
	if type == "":
		return
	var hours := SimConstruction.work_hours_of(s) * (1.0 - s.progress)
	var cost := maxi(1, int(ceil(hours * float(PowersPanel.def("hasten")["cost"]))))
	var sid := s.id
	var b := GameUiStyle.button(tr("Hasten (%d faith)") % cost, "PrimaryButton", func() -> void:
		ui.submit({"type": type, "power": "hasten", "structure": sid, "target": sid, "town": s.town_id}), tr("Finish it now with a golden flash"))
	row.add_child(b)


func _built_details(w: World, s: Structure, b: Dictionary) -> void:
	var sid := s.id
	var info := _section(tr("Status"))
	var cond := _bar_row(info, tr("Condition"), s.condition)
	_updaters.append(func() -> void:
		var st: Structure = ui.world().structures.get(sid)
		if st != null:
			cond.value = st.condition)
	if s.level > 1 and not SimCatalog.is_home(b):
		_kv(info, tr("Level"), str(s.level))
	_holy_rows(w, s, info)
	_contribution_rows(w, s, info)
	_sharing_rows(w, s, info)
	if SimCatalog.is_landmark(b):
		_landmark_rows(w, s)
	_chain_rows(w, s, b)
	if SimCatalog.is_home(b):
		var sec := _section(tr("Residents"))
		var load := SimTowns.home_load(w, sid)
		var cap := SimHomes.capacity(s)
		_kv(sec, tr("Home"), tr("%s, level %d") % [tr(SimHomes.name_of(s)), s.level])
		_kv(sec, tr("Beds"), tr("%d of %d taken · room for %d households") % [load.x, cap.x, cap.y])
		var tcap := SimTenants.capacity(s)
		if tcap > 0:
			var tl := _kv(sec, tr("Tenants"), tr("%d / %d (mood %d)") % [s.tenants, tcap, roundi(s.tenant_mood)])
			var why: Array[String] = []
			for e in SimTenants.mood_terms(w, s):
				why.append("%s %+d" % [tr(str(e["label"])), roundi(float(e["value"]))])
			tl.tooltip_text = "\n".join(why)
			tl.mouse_filter = Control.MOUSE_FILTER_PASS
		var any := false
		for hid in World.sorted_ids(w.households):
			var hh: Household = w.households[hid]
			if hh.home_id != sid:
				continue
			any = true
			var hb := GameUiStyle.button(tr("The %s household") % hh.name, "LinkButtonInk", func() -> void: ui.select("household", hid))
			sec.add_child(hb)
			var f := _flow()
			for p in SimTowns.members(w, hh):
				f.add_child(_person_chip(w, p.id))
			sec.add_child(f)
		if not any:
			sec.add_child(GameUiStyle.label(tr("Empty. A household without a home will move in within the hour."), "Caption", true))
		_home_growth(w, s)
	var slots := SimCatalog.job_slots(b)
	if slots > 0:
		var sec := _section(tr("Workers"))
		var f := _flow()
		var n := 0
		for pid in SimTowns.residents(w, s.town_id):
			var p: Person = w.people[pid]
			if p.workplace_id == sid:
				f.add_child(_person_chip(w, pid, tr(str(GameUiData.PROFESSION_NAMES.get(p.profession, p.profession)))))
				n += 1
		_kv(sec, tr("Jobs"), tr("%d of %d filled") % [n, slots])
		sec.add_child(f)
		if n < slots:
			sec.add_child(GameUiStyle.label(tr("Free jobs are filled every hour by villagers without work."), "Caption", true))
		if b.has("produces"):
			_kv(sec, tr("Produces"), tr(str(b["produces"])))
	var kinds := OverlayGrids.kinds_of(b)
	if not kinds.is_empty():
		var sec := _section(tr("Coverage"))
		var c := Vector2(s.tile) + Vector2(s.footprint) * 0.5
		for k in kinds:
			var reach := OverlayGrids.reach_of(b, k)
			var homes := 0
			for hid in SimTowns.index(w, s.town_id)["homes"]:
				var h: Structure = w.structures[hid]
				if (Vector2(h.tile) + Vector2(h.footprint) * 0.5).distance_to(c) <= reach:
					homes += 1
			_kv(sec, tr(str(OverlayGrids.NAMES[k])), tr("%d tiles around · reaches %d homes") % [int(reach), homes])
		if b.has("power_relay") and s.state == Structure.State.DONE:
			# Substations pass power on only inside powered land (simulation.md §16d).
			var on := SimServices.relay_connected(w, s)
			var st := GameUiStyle.label(tr("Connected: passes power on") if on
				else tr("Not connected: no power reaches it. Move it inside powered land (yellow on the Power overlay)."), "Small", true)
			st.add_theme_color_override("font_color", GameUiStyle.LEAF if on else GameUiStyle.BERRY)
			sec.add_child(st)
		# A button per overlay (the aqueduct feeds water and running water).
		var row_cov := GameUiStyle.hbox(6)
		for k in kinds:
			var label := tr("Show coverage") if kinds.size() == 1 else tr("Show %s") % tr(str(OverlayGrids.NAMES[k])).to_lower()
			row_cov.add_child(GameUiStyle.button(label, "SecondaryButton", func() -> void: ui.overlay_bar.set_overlay(k)))
		sec.add_child(row_cov)
	var row := GameUiStyle.hbox(8)
	var up := BuildTool.upgrade_target(s.type)
	if up != "":
		var ub := GameUiStyle.button(tr("Upgrade to %s") % GameUiData.building_name(up).to_lower(), "PrimaryButton",
			func() -> void: ui.build_tool.upgrade(sid), BuildTool._cost_text(SimCatalog.building(up)))
		ub.disabled = GameUi.command_type(["upgrade", "upgrade_structure"]) == ""
		if ub.disabled:
			ub.tooltip_text = tr("Upgrades arrive with the economy update")
		row.add_child(ub)
	row.add_child(GameUiStyle.button(tr("Demolish"), "DangerButton", demolish_selected, tr("Half the materials come back (Del)")))
	_body.add_child(row)


# --- co-op: contributions, sharing, sending materials (ui.md §11c) ---------------------------

## "Oakford sent 30 stone, 10 wood" per contributing town (by town id).
static func contribution_lines(w: World, s: Structure) -> Array[String]:
	var out: Array[String] = []
	if s == null:
		return out
	var ids: Array[int] = []
	for k in s.contributions:
		ids.append(int(k))
	ids.sort()
	for tid in ids:
		var given: Dictionary = s.contributions.get(str(tid), {})
		var parts: Array[String] = []
		for g in SimDeals.goods():
			if int(given.get(g, 0)) > 0:
				parts.append("%d %s" % [int(given[g]), TranslationServer.translate(str(GameUiData.GOOD_NAMES.get(g, g))).to_lower()])
		if parts.is_empty():
			continue
		var t: Town = w.towns.get(tid)
		var who: String = t.name if t != null else TranslationServer.translate("A town that is gone")
		out.append(TranslationServer.translate("%s sent %s") % [who, ", ".join(parts)])
	return out


func _contribution_rows(w: World, s: Structure, parent: Container) -> void:
	var lines := contribution_lines(w, s)
	if lines.is_empty():
		return
	var box := GameUiStyle.vbox(2)
	box.name = "Contributions"
	for line in lines:
		var l := GameUiStyle.label(line, "Small", true)
		l.add_theme_color_override("font_color", GameUiStyle.LEAF)
		box.add_child(l)
	parent.add_child(box)


## "Also serves: Oakford, Elmstead", "No neighbour town in reach", or that
## only its own town uses it while sharing is off.
static func served_text(w: World, s: Structure) -> String:
	if not s.shared:
		return TranslationServer.translate("Only its own town uses it")
	var names: Array[String] = []
	for tid in SimShared.served_towns(w, s):
		names.append((w.towns[tid] as Town).name)
	if names.is_empty():
		return TranslationServer.translate("No neighbour town in reach")
	return TranslationServer.translate("Also serves: %s") % ", ".join(names)


## The set_sharing command that turns a building's sharing on or off.
static func sharing_command(s: Structure, enabled: bool) -> Dictionary:
	return {"type": "set_sharing", "structure": s.id, "enabled": enabled}


## A finished shareable service: the "Shared with neighbours" toggle and whom it serves.
func _sharing_rows(w: World, s: Structure, parent: Container) -> void:
	if not SimShared.is_shareable(s) or s.state != Structure.State.DONE or w.towns.size() < 2:
		return
	var sid := s.id
	var cb := CheckButton.new()
	cb.name = "SharedToggle"
	cb.text = tr("Shared with neighbours")
	cb.focus_mode = Control.FOCUS_ALL
	cb.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	cb.add_theme_font_size_override("font_size", GameUiStyle.FONT_SMALL)
	cb.button_pressed = s.shared
	parent.add_child(cb)
	var served := GameUiStyle.label("", "Caption", true)
	served.name = "SharedServes"
	parent.add_child(served)
	var about := tr("Homes of towns linked by road within reach use it too; they pay a share of its upkeep.")
	var update := func() -> void:
		var st: Structure = ui.world().structures.get(sid)
		if st == null or not is_instance_valid(cb):
			return
		cb.set_pressed_no_signal(st.shared)
		var r := SimCommands.validate(ui.world(), ui.player_id(), sharing_command(st, not st.shared))
		cb.disabled = not bool(r["ok"])
		cb.tooltip_text = about if bool(r["ok"]) else about + "\n" + tr(str(r["reason"]))
		served.text = served_text(ui.world(), st)
	cb.toggled.connect(func(on: bool) -> void:
		var st: Structure = ui.world().structures.get(sid)
		if st == null:
			return
		var cmd := sharing_command(st, on)
		var r := SimCommands.validate(ui.world(), ui.player_id(), cmd)
		if not bool(r["ok"]):
			cb.set_pressed_no_signal(st.shared)
			ui.toast(tr(str(r["reason"])), "error")
			return
		ui.submit(cmd, func(res: Dictionary) -> void:
			if not bool(res.get("ok", false)) and is_instance_valid(cb):
				var s2: Structure = ui.world().structures.get(sid)
				if s2 != null:
					cb.set_pressed_no_signal(s2.shared)))
	update.call()
	_updaters.append(update)


## Towns `player` may send materials from to `s` (populated towns they
## decide for, other than the site's own), ascending ids.
static func sender_towns(w: World, player: int, s: Structure) -> Array[int]:
	var out: Array[int] = []
	for tid in World.sorted_ids(w.towns):
		var t: Town = w.towns[tid]
		if int(tid) != s.town_id and t.population > 0 and SimDeals.may_deal(w, player, t):
			out.append(int(tid))
	return out


## True when `player` may help build `s`: a site of a town they don't decide for.
static func takes_help(w: World, player: int, s: Structure) -> bool:
	return SimContrib.accepts(w, s) and not SimDeals.may_deal(w, player, w.towns.get(s.town_id))


## The goods a site still needs from outside (SimContrib.remaining > 0).
static func needed_goods(w: World, s: Structure) -> Array[String]:
	var out: Array[String] = []
	for g in SimDeals.goods():
		if SimContrib.remaining(w, s, g) > 0:
			out.append(g)
	return out


static func contribute_command(from_town: int, s: Structure, good: String, amount: int) -> Dictionary:
	return {"type": "contribute", "town": from_town, "structure": s.id, "good": good, "amount": amount}


## "Send materials…": a row per good the site still needs, with an amount and
## a Send button, each validated (SimCommands.validate) before it is sent.
func _send_section(w: World, s: Structure) -> void:
	var me := ui.player_id()
	if not takes_help(w, me, s):
		return
	var senders := sender_towns(w, me, s)
	var sid := s.id
	var site_town: Town = w.towns.get(s.town_id)
	var sec := _section(tr("Help build"))
	sec.name = "SendMaterials"
	if senders.is_empty():
		sec.add_child(GameUiStyle.label(tr("You have no town to send materials from."), "Caption", true))
		return
	if not senders.has(_send_from):
		_send_from = senders[0]
	var toggle := GameUiStyle.button(tr("Send materials…"), "SecondaryButton", Callable(),
		tr("Send materials from your town to this site of %s; a caravan brings them") % (site_town.name if site_town != null else "?"))
	toggle.name = "SendToggle"
	toggle.focus_mode = Control.FOCUS_ALL
	toggle.toggle_mode = true
	toggle.button_pressed = _send_open
	sec.add_child(toggle)
	var box := GameUiStyle.vbox(4)
	box.name = "SendRows"
	box.visible = _send_open
	sec.add_child(box)
	toggle.toggled.connect(func(on: bool) -> void:
		_send_open = on
		box.visible = on)
	if senders.size() > 1:
		var fh := GameUiStyle.hbox(8)
		fh.add_child(GameUiStyle.label(tr("From"), "SmallMuted"))
		var opt := OptionButton.new()
		opt.name = "SendFrom"
		opt.focus_mode = Control.FOCUS_ALL
		opt.add_theme_font_size_override("font_size", GameUiStyle.FONT_SMALL)
		opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		for tid in senders:
			opt.add_item((w.towns[tid] as Town).name, tid)
			if tid == _send_from:
				opt.select(opt.item_count - 1)
		opt.item_selected.connect(func(i: int) -> void:
			_send_from = opt.get_item_id(i)
			_sig = "")
		fh.add_child(opt)
		box.add_child(fh)
	else:
		box.add_child(GameUiStyle.label(tr("From %s") % (w.towns[senders[0]] as Town).name, "Caption"))
	var goods := needed_goods(w, s)
	if goods.is_empty():
		box.add_child(GameUiStyle.label(tr("Everything it needs is delivered or on the way."), "Caption", true))
		return
	var from_town: Town = w.towns.get(_send_from)
	var rows: Array[Dictionary] = []
	for g in goods:
		var h := GameUiStyle.hbox(6)
		h.name = "Send_" + g
		var ic := TextureRect.new()
		ic.texture = UiIcons.icon(g, 32)
		ic.custom_minimum_size = Vector2(18, 18)
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		h.add_child(ic)
		var l := GameUiStyle.label("", "Small")
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(l)
		var left := SimContrib.remaining(w, s, g)
		var spin := SpinBox.new()
		spin.name = "Amount"
		spin.min_value = 1
		spin.max_value = maxi(1, left)
		spin.step = 1
		spin.focus_mode = Control.FOCUS_ALL
		spin.custom_minimum_size = Vector2(96, 0)
		spin.value = clampi(mini(left, SimTowns.stock(from_town, g) if from_town != null else 0), 1, maxi(1, left))
		h.add_child(spin)
		var good := g
		var send := GameUiStyle.button(tr("Send"), "PrimaryButton", func() -> void: send_good(sid, good, int(spin.value)))
		send.name = "Send"
		send.focus_mode = Control.FOCUS_ALL
		send.add_theme_font_size_override("font_size", GameUiStyle.FONT_CAPTION)
		h.add_child(send)
		box.add_child(h)
		rows.append({"good": g, "label": l, "spin": spin, "send": send})
	var update := func() -> void:
		var st: Structure = ui.world().structures.get(sid)
		if st == null:
			return
		var from: Town = ui.world().towns.get(_send_from)
		for r in rows:
			var g2 := str(r["good"])
			var need := SimContrib.remaining(ui.world(), st, g2)
			var have: int = SimTowns.stock(from, g2) if from != null else 0
			var name := tr(str(GameUiData.GOOD_NAMES.get(g2, g2)))
			(r["label"] as Label).text = tr("%s: %d needed · %d in stock") % [name, need, have]
			var sp: SpinBox = r["spin"]
			sp.max_value = maxi(1, need)
			var chk := SimCommands.validate(ui.world(), ui.player_id(), contribute_command(_send_from, st, g2, int(sp.value)))
			var b2: Button = r["send"]
			b2.disabled = not bool(chk["ok"])
			if bool(chk["ok"]):
				b2.tooltip_text = tr("Send %d %s from %s") % [int(sp.value), name.to_lower(), from.name if from != null else "?"]
			else:
				b2.tooltip_text = tr(str(chk["reason"]))
	for r in rows:
		(r["spin"] as SpinBox).value_changed.connect(func(_v: float) -> void: update.call())
	update.call()
	_updaters.append(update)


## Validates and sends one contribution from the chosen town (the Send
## button is already disabled when it would fail).
func send_good(sid: int, good: String, amount: int) -> void:
	var w := ui.world()
	var st: Structure = w.structures.get(sid) if w != null else null
	if st == null:
		return
	var cmd := contribute_command(_send_from, st, good, amount)
	var chk := SimCommands.validate(w, ui.player_id(), cmd)
	if not bool(chk["ok"]):
		ui.toast(tr(str(chk["reason"])), "error")
		return
	var from_name := (w.towns[_send_from] as Town).name
	ui.submit(cmd, func(r: Dictionary) -> void:
		if bool(r.get("ok", false)):
			ui.toast(tr("A caravan from %s brings %d %s") % [from_name, amount, tr(str(GameUiData.GOOD_NAMES.get(good, good))).to_lower()], "ok"))

## Upgrade in place and joining neighbours (plans/PROGRESSION_PLAN.md §4):
## the next level's checklist with an Upgrade button, and one Join button
## per neighbour that forms a rectangle (with the preview).
func _home_growth(w: World, s: Structure) -> void:
	var t: Town = w.towns.get(s.town_id)
	if t == null:
		return
	var sid := s.id
	var sec := _section(tr("Grow this home"))
	var next := SimHomes.level_def(s.level + 1)
	if next.is_empty() or bool(next.get("coming_later", false)):
		sec.add_child(GameUiStyle.label(tr("The highest level for now."), "Caption", true))
	else:
		var nname := SimHomes.level_name(s.level + 1, SimHomes.lots_of(s).size(), SimHomes.is_block(s))
		sec.add_child(GameUiStyle.label(tr("Next: %s (level %d), same lot") % [tr(nname), s.level + 1], "Small", true))
		for c in SimHomes.upgrade_checklist(w, t, s):
			var l := GameUiStyle.label(("✓ " if bool(c["ok"]) else "· ") + tr(str(c["text"])), "Small" if bool(c["ok"]) else "SmallMuted", true)
			sec.add_child(l)
		var why := SimHomes.upgrade_fail(w, t, s)
		var ub := GameUiStyle.button(tr("Upgrade"), "PrimaryButton", func() -> void: ui.build_tool.upgrade_home(sid),
			tr("Rebuild in place; the family stays (U)"))
		ub.icon = UiIcons.icon("upgrade_home", 32)
		ub.add_theme_constant_override("icon_max_width", 18)
		ub.disabled = not why.is_empty()
		if not why.is_empty():
			ub.tooltip_text = tr(str(SimCommands.REASONS.get(str(why["code"]), why["code"])))
		sec.add_child(ub)
	var auto := bool(t.policies.get("auto_upgrade_homes", false))
	var ab := CheckBox.new()
	ab.text = tr("Auto-upgrade homes in %s") % t.name
	ab.button_pressed = auto
	ab.tooltip_text = tr("Homes go up a level by themselves when everything is ready, and neighbours join when families need room")
	ab.toggled.connect(func(on: bool) -> void:
		ui.submit({"type": "set_policy", "town": t.id, "policy": "auto_upgrade_homes", "value": on}))
	sec.add_child(ab)
	for opt in SimHomes.join_options(w, s):
		var pv: Dictionary = opt["preview"]
		var ids: Array = opt["ids"]
		var cost := ", ".join(PackedStringArray((pv["cost"] as Dictionary).keys().map(func(g: Variant) -> String: return "%d %s" % [int(pv["cost"][g]), tr(str(g))])))
		var jb := GameUiStyle.button(tr("Join into a %s: %d beds, %d households") % [tr(str(pv["name"])).to_lower(), int(pv["beds"]), int(pv["households"])],
			"SecondaryButton", func() -> void:
				ui.submit({"type": "join_homes", "structures": ids}, func(r: Dictionary) -> void:
					if bool(r.get("ok", false)):
						ui.toast(tr("The homes were joined"), "ok")),
			tr("Neighbours become one building on their lots; everyone stays. Costs %s") % cost)
		jb.icon = UiIcons.icon("join_homes", 32)
		jb.add_theme_constant_override("icon_max_width", 18)
		sec.add_child(jb)


## The Great Work (simulation.md §16f): what the phase still needs, the
## towns still to give a part, and an offering of the god's faith.
func _great_work_rows(w: World, s: Structure) -> void:
	var n := SimGreatWork.needs(w, s.town_id)
	if not bool(n.get("ok", false)):
		return
	var sec := _section(tr("The Great Work"))
	_kv(sec, tr("Phase"), tr("%d of %d: %s") % [int(n["phase"]) + 1, int(n["phases"]), tr(str(n["name"]))])
	_kv(sec, tr("Faith"), tr("%d of %d offered") % [roundi(float(n["faith_paid"])), roundi(float(n["faith"]))])
	var missing: Array = SimGreatWork.towns_missing(w, s)
	if not missing.is_empty():
		var names: Array[String] = []
		for tid in missing:
			var t: Town = w.towns.get(int(tid))
			if t != null:
				names.append(t.name)
		_kv(sec, tr("Still to give a part"), ", ".join(names))
	var need := ceili(SimGreatWork.faith_missing(s))
	if need <= 0:
		return
	var sid := s.id
	var cmd := {"type": "offer_faith", "structure": sid, "amount": need}
	var ok := ui.world() != null and bool(SimCommands.validate(w, ui.player_id(), cmd)["ok"])
	var b := GameUiStyle.button(tr("Offer %d faith") % need, "PrimaryButton", func() -> void:
		ui.submit({"type": "offer_faith", "structure": sid, "amount": need}, func(r: Dictionary) -> void:
			if bool(r.get("ok", false)):
				ui.toast(tr("The faithful raise the Great Work"), "ok")),
		tr("The phase can't be finished without faith from your pool"))
	b.disabled = not ok
	sec.add_child(b)


## Landmark: chosen bonus (or the choice), and what it is for.
func _landmark_rows(w: World, s: Structure) -> void:
	var t: Town = w.towns.get(s.town_id)
	if t == null:
		return
	var sec := _section(tr("Landmark"))
	var lm := s.type
	var cur := str(t.landmark_bonus.get(lm, ""))
	if cur.is_empty():
		sec.add_child(GameUiStyle.label(tr("Choose its lasting bonus: economy, people or faith."), "Small", true))
	else:
		var bd := SimProgress.bonus_def(lm, cur)
		_kv(sec, tr("Bonus"), tr(str(bd.get("name", cur))))
		sec.add_child(GameUiStyle.label(tr(str(bd.get("text", ""))), "Caption", true))
	var tid := t.id
	sec.add_child(GameUiStyle.button(tr("Choose a bonus") if cur.is_empty() else tr("Change the bonus"), "PrimaryButton",
		func() -> void: ui.landmark_choice.show_for(tid, lm)))


## Chain buildings show the intermediates of their chain (clay, ore, sand,
## wool; plan §2 "Goods budget": never in the materials bar).
func _chain_rows(w: World, s: Structure, b: Dictionary) -> void:
	var t: Town = w.towns.get(s.town_id)
	if t == null:
		return
	var goods: Array[String] = []
	var out := str(b.get("produces", ""))
	if SimCatalog.is_chain_good(out):
		goods.append(out)
	var inputs: Dictionary = SimCatalog.bal("production.%s.inputs" % SimPeople.production_key(b), {})
	for g in inputs:
		if SimCatalog.is_chain_good(str(g)) and not goods.has(str(g)):
			goods.append(str(g))
	if goods.is_empty():
		return
	var sec := _section(tr("Production chain"))
	for g in goods:
		_kv(sec, tr(str(GameUiData.GOOD_NAMES.get(g, g))), tr("%d in the chain") % SimTowns.stock(t, g))
	if not inputs.is_empty():
		var parts: Array[String] = []
		for g in inputs:
			parts.append("%d %s" % [int(inputs[g]), tr(str(GameUiData.GOOD_NAMES.get(str(g), g))).to_lower()])
		sec.add_child(GameUiStyle.label(tr("Each unit takes %s") % ", ".join(parts), "Caption", true))
	if SimCoins.structure_paused(w, s):
		var l := GameUiStyle.label(tr(SimServices.closed_reason(w, s)), "Small", true)
		l.add_theme_color_override("font_color", GameUiStyle.BERRY)
		sec.add_child(l)


## "Consecrated", or "Holy site" for a consecrated garden or fountain.
static func holy_label(s: Structure) -> String:
	if s.type == "shrine" or s.type == "chapel":
		return TranslationServer.translate("Consecrated")
	return TranslationServer.translate("Holy site")


## Consecration status and the Consecrate button (faith_and_goals.md §3b).
func _holy_rows(w: World, s: Structure, info: VBoxContainer) -> void:
	if not PowersPanel.HOLY_TYPES.has(s.type):
		return
	var cmd_type := PowersPanel.command_for(PowersPanel.def("consecrate"))
	if s.consecrated:
		var what := tr("Prayers here count double")
		if not (s.type == "shrine" or s.type == "chapel"):
			what = tr("Faith reaches %d tiles, +%d beauty") % [int(SimPowers.pv("power_consecrate", "holy_site_radius", 12.0)),
				int(SimPowers.pv("power_consecrate", "holy_site_beauty", 10.0))]
		var l := _kv(info, holy_label(s), what)
		l.add_theme_color_override("font_color", GameUiStyle.GOLD_DEEP)
		return
	if cmd_type != "power_consecrate":
		return
	var cmd := {"type": cmd_type, "structure": s.id, "power": "consecrate", "town": s.town_id}
	var bname := GameUiData.building_name(s.type)
	var about := PowersPanel.describe(PowersPanel.def("consecrate"))
	var b := GameUiStyle.button(tr("Consecrate"), "PrimaryButton", func() -> void:
		ui.submit(cmd, func(r: Dictionary) -> void:
			if bool(r.get("ok", false)):
				ui.toast(tr("The %s is consecrated") % bname.to_lower(), "ok")), about)
	b.name = "ConsecrateButton"
	info.add_child(b)
	var update := func() -> void:
		var st := PowersPanel.check_command(ui.world(), ui.player_id(), cmd)
		var cost := int(st["cost"])
		b.text = tr("Consecrate (%d faith)") % cost if cost >= 0 else tr("Consecrate")
		var allowed := ui.powers == null or ui.powers.may_use_powers()
		b.disabled = not bool(st["ok"]) or not allowed
		b.tooltip_text = about
		if not bool(st["ok"]):
			b.tooltip_text += "\n" + str(st["reason"])
		elif not allowed:
			b.tooltip_text += "\n" + tr("The host has not allowed you to use miracles")
	update.call()
	_updaters.append(update)


func demolish_selected() -> void:
	if kind != "structure":
		return
	var w := ui.world()
	var s: Structure = w.structures.get(id)
	if s == null:
		return
	var dlg := ConfirmationDialog.new()
	dlg.title = tr("Remove building")
	dlg.dialog_text = tr("Demolish the %s? Half of its materials come back.") % GameUiData.building_name(s.type).to_lower() \
		if s.state == Structure.State.DONE else tr("Cancel this blueprint? Delivered materials come back.")
	dlg.ok_button_text = tr("Demolish") if s.state == Structure.State.DONE else tr("Cancel blueprint")
	dlg.cancel_button_text = tr("Keep it")
	var sid := s.id
	dlg.confirmed.connect(func() -> void:
		ui.build_tool.demolish(sid)
		dlg.queue_free())
	dlg.canceled.connect(dlg.queue_free)
	ui.add_child(dlg)
	dlg.content_scale_factor = ui.scale.x
	dlg.popup_centered()


# --- household --------------------------------------------------------------------------------

func _build_household(w: World, hh: Household) -> void:
	var members := SimTowns.members(w, hh)
	var first: Person = members[0] if not members.is_empty() else null
	_header(UiIcons.glyph("people", 96), tr("The %s household") % hh.name,
		tr("%d members · %s") % [members.size(), GameUiData.structure_name(w, hh.home_id) if hh.home_id != 0 else tr("no home")], 64)
	var sec := _section(tr("Members"))
	var f := _flow()
	for p in members:
		f.add_child(_person_chip(w, p.id))
	sec.add_child(f)
	var money := _section(tr("Household"))
	_kv(money, tr("Purse"), tr("%d coins") % hh.purse)
	_kv(money, tr("Pantry"), tr("%d food · %.1f days") % [int(hh.pantry.get("food", 0)), GameUiData.pantry_days(w, hh)])
	var mbar := _bar_row(money, tr("Mood"), hh.mood)
	var reasons := GameUiStyle.vbox(2)
	money.add_child(reasons)
	for r in GameUiData.household_mood_reasons(w, hh):
		reasons.add_child(GameUiStyle.label("• " + r, "Small", true))
	var hid := hh.id
	_updaters.append(func() -> void:
		var h2: Household = ui.world().households.get(hid)
		if h2 != null:
			mbar.value = h2.mood
			GameUiStyle.set_bar_color(mbar, GameUiStyle.mood_color(h2.mood)))
	if GameUiData.household_leaving(hh):
		var warn := GameUiStyle.label(tr("They plan to leave the valley unless things improve."), "ErrorLabel", true)
		_body.add_child(warn)
	if hh.home_id != 0:
		var home := hh.home_id
		_body.add_child(GameUiStyle.button(tr("Show their home"), "SecondaryButton", func() -> void: ui.select_structure(home)))
	if first != null:
		var fam := first.family_name
		var pid := first.id
		_body.add_child(GameUiStyle.button(tr("Family tree"), "SecondaryButton", func() -> void: ui.register.show_family(fam, pid)))


# --- town ---------------------------------------------------------------------------------------

func _build_town(w: World, t: Town) -> void:
	var sub := GameUiData.tier_name(t.tier)
	if t.founder_player != 0:
		sub += " · " + tr("founded by %s") % ui.player_name(t.founder_player)
	_header(UiIcons.glyph("crown", 96), t.name, sub, 64)
	var s := GameUiData.summary(w, t, ui.player_id())
	var ov := _section(tr("Overview"))
	_kv(ov, tr("Villagers"), tr("%d in %d households") % [int(s["people"]), int(s["households"])])
	_kv(ov, tr("Homes"), tr("%d beds, %d free") % [int(s["beds"]), int(s["free_beds"])])
	_kv(ov, tr("Jobs"), tr("%d of %d filled") % [int(s["workers"]), int(s["jobs"])])
	_kv(ov, tr("Food"), tr("%d stored, %.1f days") % [int(s["food"]), float(s["food_days"])])
	_kv(ov, tr("Happiness"), str(int(s["happiness"])))
	_kv(ov, tr("Appeal"), str(int(s["attractiveness"])))
	if GameUiData.blessing_left(w, t) > 0:
		var tid := t.id
		var bl := _kv(ov, tr("Blessed season"), GameUiData.time_left_text(GameUiData.blessing_left(w, t)))
		bl.name = "BlessedSeason"
		bl.add_theme_color_override("font_color", GameUiStyle.GOLD_DEEP)
		_updaters.append(func() -> void:
			var tw: Town = ui.world().towns.get(tid)
			if tw != null:
				bl.text = GameUiData.time_left_text(GameUiData.blessing_left(ui.world(), tw)))
	var diff: Variant = GameUiData.field(w, "difficulty")
	if diff != null and str(diff) != "":
		_kv(ov, tr("Difficulty"), tr(str(diff).capitalize()))
	var ledger: Variant = GameUiData.field(t, "ledger")
	if ledger is Dictionary and not (ledger as Dictionary).is_empty():
		var lsec := _section(tr("Treasury"))
		_kv(lsec, tr("Coins"), str(t.treasury))
		var keys: Array = (ledger as Dictionary).keys()
		keys.sort()
		for k in keys:
			var v: Variant = ledger[k]
			if (v is int or v is float) and int(v) != 0:
				_kv(lsec, tr(str(k).replace("_", " ").capitalize()), str(int(v)))
	var st := _section(tr("Stores"))
	var f := _flow()
	for g in ["food", "wood", "stone", "tools", "coins"]:
		var chip := PanelContainer.new()
		chip.theme_type_variation = "Badge"
		var h := GameUiStyle.hbox(4)
		var ic := TextureRect.new()
		ic.texture = UiIcons.icon(g, 32)
		ic.custom_minimum_size = Vector2(18, 18)
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		h.add_child(ic)
		h.add_child(GameUiStyle.label(str(int(s[g])), "Hint"))
		chip.add_child(h)
		f.add_child(chip)
	st.add_child(f)
	_festival_section(w, t)
	_trader_section(w, t)
	var terms: Variant = GameUiData.field(t, "attractiveness_terms")
	if terms is Array and not (terms as Array).is_empty():
		var ap := _section(tr("Why settlers come"))
		for term in terms:
			if term is Dictionary:
				var h := GameUiStyle.hbox(8)
				var val := float((term as Dictionary).get("value", 0.0))
				var vl := GameUiStyle.label(("+%d" % int(round(val))) if val > 0 else str(int(round(val))), "Value")
				vl.custom_minimum_size = Vector2(40, 0)
				vl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
				vl.add_theme_font_size_override("font_size", GameUiStyle.FONT_SMALL)
				vl.add_theme_color_override("font_color", GameUiStyle.LEAF if val >= 0 else GameUiStyle.BERRY)
				h.add_child(vl)
				h.add_child(GameUiStyle.label(tr(str((term as Dictionary).get("label", ""))), "Small"))
				ap.add_child(h)
	var pol := _section(tr("Policies"))
	var policies: Variant = GameUiData.field(t, "policies")
	var pol_type := GameUi.command_type(["set_policy", "policy"])
	if policies is Dictionary and not (policies as Dictionary).is_empty():
		for k in policies:
			var row := GameUiStyle.hbox(8)
			var names := {"tax": "Taxes and rent", "auto_trade": "Trade with travelling merchants", "trade_open": "Open borders for trade"}
			var l := GameUiStyle.label(tr(str(names.get(str(k), str(k).capitalize()))), "Small")
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(l)
			var val := GameUiStyle.label(str(policies[k]), "Value")
			row.add_child(val)
			var key := str(k)
			if pol_type != "" and (policies[k] is bool):
				val.visible = false
				var cb := CheckButton.new()
				cb.button_pressed = bool(policies[k])
				cb.focus_mode = Control.FOCUS_NONE
				cb.toggled.connect(func(on: bool) -> void: ui.submit({"type": pol_type, "town": t.id, "policy": key, "value": on}))
				row.add_child(cb)
			elif pol_type != "" and key == "tax":
				val.visible = false
				var opt := OptionButton.new()
				opt.focus_mode = Control.FOCUS_NONE
				var levels := ["low", "normal", "high"]
				for lv in levels:
					opt.add_item(tr(str(lv).capitalize()))
				opt.select(maxi(0, levels.find(str(policies[k]))))
				opt.item_selected.connect(func(i: int) -> void: ui.submit({"type": pol_type, "town": t.id, "policy": "tax", "value": levels[i]}))
				row.add_child(opt)
			pol.add_child(row)
	else:
		pol.add_child(GameUiStyle.label(tr("Policies (taxes, rations, work hours) come with the town hall at the Town tier."), "Caption", true))
	var al := _section(tr("Alerts"))
	var alerts := GameUiData.alerts(w, t, s)
	if alerts.is_empty():
		al.add_child(GameUiStyle.label(tr("All is well."), "SuccessLabel"))
	for a in alerts:
		al.add_child(GameUiStyle.label("• " + str(a["title"]), "Small", true))
		for c in a["chain"]:
			var cl := GameUiStyle.label("   ↳ " + str(c), "Caption", true)
			al.add_child(cl)


const TEMPERAMENT_WORDS := {
	"diligent": ["Easy-going", "Hard-working"], "sociable": ["Private", "Sociable"], "pious": ["Doubting", "Devout"],
	"curious": ["Settled", "Curious"], "kind": ["Gruff", "Kind"], "temper": ["Calm", "Hot-tempered"],
}


## The trait words a person shows at their life stage (SimLife.traits_for:
## babies none, children their strongest, adults up to three). Never read
## from the raw temperament, which holds traits that have not shown yet.
static func shown_traits(p: Person) -> Array[String]:
	var out: Array[String] = []
	if p == null:
		return out
	if GameUiData.has_sim("SimLife", "traits_shown") and int(SimLife.traits_shown(p.stage)) <= 0:
		return out
	if GameUiData.has_sim("SimLife", "traits_for") and not p.temperament.is_empty():
		return SimLife.traits_for(p.temperament, p.stage)
	out.assign(p.traits)
	return out


## Temperament words ("Hard-working", "Calm") for the strongest leanings,
## no more than the person shows traits at their stage (none for babies).
static func temperament_lines(p: Person) -> Array[String]:
	var out: Array[String] = []
	if p == null or p.temperament.is_empty():
		return out
	var limit := 3
	if GameUiData.has_sim("SimLife", "traits_shown"):
		limit = int(SimLife.traits_shown(p.stage))
	if limit <= 0:
		return out
	# Strongest first (sorted keys: 50 - distance, then the name).
	var strong := {}
	for k in p.temperament:
		var v := int(p.temperament[k])
		if v <= 30 or v >= 70:
			strong["%03d|%s" % [50 - absi(v - 50), str(k)]] = [absi(v - 50), str(k), v]
	var keys := strong.keys()
	keys.sort()
	for i in mini(limit, keys.size()):
		var e: Array = strong[keys[i]]
		var pair: Array = TEMPERAMENT_WORDS.get(str(e[1]), [str(e[1]), str(e[1])])
		out.append(TranslationServer.translate(str(pair[0] if int(e[2]) <= 30 else pair[1])))
	return out


func _build_character(p: Person) -> void:
	var words := shown_traits(p)
	var skills: Variant = GameUiData.field(p, "skills")
	var lines := temperament_lines(p)
	if words.is_empty() and lines.is_empty() and not (skills is Dictionary and not (skills as Dictionary).is_empty()):
		return
	var sec := _section(tr("Character"))
	if not words.is_empty():
		var f := _flow()
		for wd in words:
			var chip := PanelContainer.new()
			chip.theme_type_variation = "Badge"
			chip.add_child(GameUiStyle.label(wd.capitalize(), "Hint"))
			f.add_child(chip)
		sec.add_child(f)
	if not lines.is_empty():
		var l := GameUiStyle.label(", ".join(lines), "Caption", true)
		l.name = "Temperament"
		sec.add_child(l)
	if skills is Dictionary and not (skills as Dictionary).is_empty():
		var pairs: Array = []
		for k in skills:
			pairs.append([float(skills[k]), str(k)])
		pairs.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
		for i in mini(3, pairs.size()):
			var pr: Array = pairs[i]
			if float(pr[0]) < 10.0:
				continue
			_bar_row(sec, tr(str(pr[1])).capitalize(), float(pr[0]), GameUiStyle.SKY_LIGHT)


func _festival_section(w: World, t: Town) -> void:
	if not GameUi.has_command("hold_festival"):
		return
	var sec := _section(tr("Festival"))
	var cost := SimSocial.festival_cost(w, t)
	sec.add_child(GameUiStyle.label(tr("Gather the town for music and food: spirits rise, friendships grow and feuds cool."), "Caption", true))
	var running := int(GameUiData.field(t, "festival_until", -1)) > w.tick
	var b := GameUiStyle.button(tr("Hold a festival (%d food, %d coins)") % [int(cost["food"]), int(cost["coins"])], "PrimaryButton", func() -> void:
		ui.submit({"type": "hold_festival", "town": t.id}, func(r: Dictionary) -> void:
			if bool(r.get("ok", false)):
				ui.toast(tr("Let the festival begin!"), "ok")))
	b.disabled = running
	b.tooltip_text = tr("A festival is going on right now") if running else tr("Costs food from the stores and coins from the treasury")
	sec.add_child(b)


## ECON's travelling trader (Town.trader {until, sells, buys, stock}): buy and sell.
func _trader_section(w: World, t: Town) -> void:
	var trader: Variant = GameUiData.field(t, "trader")
	if not (trader is Dictionary) or (trader as Dictionary).is_empty() or int((trader as Dictionary).get("until", 0)) <= w.tick:
		return
	if not GameUi.has_command("trade"):
		return
	var d: Dictionary = trader
	var sec := _section(tr("Trader in town"))
	sec.add_child(GameUiStyle.label(tr("A travelling merchant stays until %s. Buying costs more than selling earns.") % GameUiData.clock_text(int(d["until"])), "Caption", true))
	var sells: Dictionary = d.get("sells", {})
	var buys: Dictionary = d.get("buys", {})
	var stock: Dictionary = d.get("stock", {})
	for g in SimCatalog.GOODS:
		if not sells.has(g) and not buys.has(g):
			continue
		var row := GameUiStyle.hbox(6)
		var ic := TextureRect.new()
		ic.texture = UiIcons.icon(g, 32)
		ic.custom_minimum_size = Vector2(20, 20)
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		row.add_child(ic)
		var l := GameUiStyle.label(tr(g).capitalize(), "Small")
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(l)
		var good := g
		if sells.has(g):
			var b := GameUiStyle.button(tr("Buy 10 · %d") % int(round(float(sells[g]) * 10.0)), "SecondaryButton", func() -> void:
				ui.submit({"type": "trade", "town": t.id, "good": good, "amount": 10}, func(r: Dictionary) -> void:
					if bool(r.get("ok", false)):
						ui.toast(tr("Bought 10 %s") % tr(good), "ok")),
				tr("The trader has %d") % int(stock.get(g, 0)))
			b.add_theme_font_size_override("font_size", GameUiStyle.FONT_CAPTION)
			row.add_child(b)
		if buys.has(g):
			var b2 := GameUiStyle.button(tr("Sell 10 · %d") % int(round(float(buys[g]) * 10.0)), "SecondaryButton", func() -> void:
				ui.submit({"type": "trade", "town": t.id, "good": good, "amount": -10}, func(r: Dictionary) -> void:
					if bool(r.get("ok", false)):
						ui.toast(tr("Sold 10 %s") % tr(good), "ok")))
			b2.add_theme_font_size_override("font_size", GameUiStyle.FONT_CAPTION)
			row.add_child(b2)
		sec.add_child(row)
