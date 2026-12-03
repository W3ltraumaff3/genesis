class_name PowersPanel
extends PanelContainer
## Miracles (F): the god powers palette with faith costs and targeting, and
## the petitions (prayers) of the villagers.
##
## Powers are sent as one command (ECON: "use_power", fields power, town,
## target kind/id, tile). Costs come from ECON's balance (`balance.json`
## "powers": {id: {cost, ...}}) when present, else plan §4.5. Petitions come
## from `Town.petitions` / `World.petitions` (answer with "answer_petition");
## without them the panel lists the most urgent needs as prayers that a
## matching power can answer.

const POWERS: Array[Dictionary] = [
	{"id": "hasten", "name": "Hasten construction", "cost": 1, "per": "per work hour", "target": "site", "glyph": "hourglass",
		"text": "Finish a building site at once with a golden flash.", "target_text": "a building site"},
	{"id": "bless", "name": "Bless field", "cost": 15, "target": "field", "glyph": "sparkle",
		"text": "+50% harvest from a field for 2 days.", "target_text": "a farm field"},
	{"id": "rain", "name": "Gentle rain", "cost": 20, "target": "tile", "radius": 6, "glyph": "rain",
		"text": "Soft rain raises the fertility of the land and puts out fires.", "target_text": "a place"},
	{"id": "heal", "name": "Heal", "cost": 10, "target": "person", "glyph": "cross",
		"text": "Cures sickness; health back to full.", "target_text": "a villager"},
	{"id": "provide", "name": "Provide", "cost": 20, "per": "10 food", "target": "household", "glyph": "bread",
		"text": "10 food appears in a household's pantry.", "target_text": "a home"},
	{"id": "inspire", "name": "Inspire", "cost": 15, "target": "person", "glyph": "sun",
		"text": "A villager's mood rises by 25 for a day.", "target_text": "a villager"},
	{"id": "nudge", "name": "Nudge hearts", "cost": 20, "target": "person", "glyph": "heart",
		"text": "+15 affection between two people. They may refuse.", "target_text": "the first villager"},
	{"id": "command", "name": "Command", "cost": 10, "target": "person", "glyph": "exclaim",
		"text": "Turn a suggestion into an order. Breeds fear and resentment.", "target_text": "a villager"},
	{"id": "smite", "name": "Smite", "cost": 0, "target": "tile", "radius": 1, "glyph": "bolt",
		"text": "Free, but fear-based faith yields less and drives people away.", "target_text": "a place"},
]

var ui: GameUi
var _faith: Label
var _grid: GridContainer
var _btns: Dictionary = {}
var _tab_powers: Button
var _tab_prayers: Button
var _powers_box: Control
var _prayers_box: VBoxContainer
var _petition_texts: Dictionary = {}
var _sig := ""
var quick: HBoxContainer
var quick_panel: PanelContainer


func _ready() -> void:
	name = "PowersPanel"
	theme_type_variation = "GamePanel"
	custom_minimum_size = Vector2(420, 0)
	visible = false
	var v := GameUiStyle.vbox(10)
	add_child(v)
	var head := GameUiStyle.hbox(8)
	var icon := TextureRect.new()
	icon.texture = UiIcons.icon("faith", 64)
	icon.custom_minimum_size = Vector2(30, 30)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	head.add_child(icon)
	var title := GameUiStyle.label(tr("Miracles"), "PanelTitle")
	head.add_child(title)
	head.add_child(GameUiStyle.spacer())
	_faith = GameUiStyle.label("", "Value")
	head.add_child(_faith)
	head.add_child(GameUiStyle.button("✕", "GhostButton", func() -> void: visible = false, tr("Close (F)")))
	v.add_child(head)
	var tabs := GameUiStyle.hbox(6)
	var group := ButtonGroup.new()
	_tab_powers = _tab(tr("Powers"), group, true)
	_tab_prayers = _tab(tr("Prayers"), group, false)
	tabs.add_child(_tab_powers)
	tabs.add_child(_tab_prayers)
	v.add_child(tabs)
	_grid = GridContainer.new()
	_grid.columns = 3
	_grid.add_theme_constant_override("h_separation", 8)
	_grid.add_theme_constant_override("v_separation", 8)
	_powers_box = _grid
	v.add_child(_grid)
	for p in POWERS:
		var b := _power_button(p)
		_btns[p["id"]] = b
		_grid.add_child(b)
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(0, 330)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_prayers_box = GameUiStyle.vbox(8)
	_prayers_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(_prayers_box)
	sc.visible = false
	v.add_child(sc)
	_tab_powers.pressed.connect(func() -> void:
		_grid.visible = true
		sc.visible = false)
	_tab_prayers.pressed.connect(func() -> void:
		_grid.visible = false
		sc.visible = true
		_sig = ""
		refresh())
	_build_quick()


func _tab(text: String, group: ButtonGroup, on: bool) -> Button:
	var b := Button.new()
	b.theme_type_variation = "TabPill"
	b.toggle_mode = true
	b.button_group = group
	b.button_pressed = on
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	return b


func _build_quick() -> void:
	quick = GameUiStyle.hbox(4)
	quick.name = "QuickBar"
	var panel := PanelContainer.new()
	panel.theme_type_variation = "HudFloat"
	panel.name = "QuickPanel"
	panel.add_child(quick)
	for spec: Array in [
		["people", tr("Register"), "P", func() -> void: ui.toggle_register()],
		["map", tr("World map"), "M", func() -> void: ui.toggle_world_map()],
		["faith", tr("Miracles"), "F", func() -> void: toggle()],
	]:
		var b := Button.new()
		b.theme_type_variation = "HudToggle"
		b.focus_mode = Control.FOCUS_NONE
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.icon = UiIcons.icon(spec[0], 48) if spec[0] == "faith" else UiIcons.glyph(spec[0], 48)
		b.add_theme_constant_override("icon_max_width", 26)
		b.text = spec[1]
		b.tooltip_text = "%s (%s)" % [spec[1], spec[2]]
		b.custom_minimum_size = Vector2(0, 42)
		b.pressed.connect(spec[3])
		quick.add_child(b)
	quick_panel = panel


func toggle() -> void:
	visible = not visible
	if visible:
		_sig = ""
		refresh()


func _power_button(p: Dictionary) -> Button:
	var b := Button.new()
	b.theme_type_variation = "BuildItem"
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.custom_minimum_size = Vector2(124, 92)
	var v := GameUiStyle.vbox(2)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 6)
	var icon := TextureRect.new()
	icon.texture = UiIcons.glyph(str(p["glyph"]), 64)
	icon.custom_minimum_size = Vector2(0, 34)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(icon)
	var n := GameUiStyle.label(tr(str(p["name"])), "Hint")
	n.add_theme_color_override("font_color", GameUiStyle.INK)
	n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	n.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(n)
	var c := GameUiStyle.label("", "Hint")
	c.name = "Cost"
	c.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	c.add_theme_color_override("font_color", GameUiStyle.GOLD_DEEP)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(c)
	b.add_child(v)
	b.pressed.connect(func() -> void: use(str(p["id"])))
	return b


## The power definitions with ECON's costs when it has them.
static func defs() -> Array[Dictionary]:
	var bal: Variant = SimCatalog.bal("powers", {})
	var out: Array[Dictionary] = []
	for p in POWERS:
		var d := p.duplicate()
		if bal is Dictionary and (bal as Dictionary).has(d["id"]):
			var e: Variant = bal[d["id"]]
			if e is Dictionary:
				d["cost"] = int((e as Dictionary).get("cost", d["cost"]))
			elif e is int or e is float:
				d["cost"] = int(e)
		out.append(d)
	return out


static func def(id: String) -> Dictionary:
	for d in defs():
		if str(d["id"]) == id:
			return d
	return {}


static func command_kind() -> String:
	return GameUi.command_type(["use_power", "power", "cast_power"])


func cost_text(d: Dictionary) -> String:
	var c := int(d["cost"])
	if d.has("per"):
		return tr("%d faith %s") % [c, tr(str(d["per"]))]
	return tr("Free") if c == 0 else tr("%d faith") % c


func use(id: String) -> void:
	var d := def(id)
	if d.is_empty():
		return
	if command_kind() == "":
		ui.toast(tr("Miracles arrive with the faith update"), "info")
		return
	d["cost_text"] = cost_text(d)
	d["name"] = tr(str(d["name"]))
	ui.build_tool.start_power(d, func(target: Dictionary) -> void: _cast(d, target))


func _cast(d: Dictionary, target: Dictionary, extra: Dictionary = {}) -> void:
	var cmd := {"type": command_kind(), "power": d["id"], "town": ui.town_id, "target_kind": target["kind"],
		"target": int(target.get("id", 0))}
	var tile: Vector2i = target.get("tile", Vector2i(-1, -1))
	if tile.x >= 0:
		cmd["tile"] = [tile.x, tile.y]
	match str(target["kind"]):
		"person":
			cmd["person"] = int(target["id"])
		"structure":
			cmd["structure"] = int(target["id"])
		"household":
			cmd["household"] = int(target["id"])
	cmd.merge(extra, true)
	if str(d["id"]) == "nudge" and not extra.has("other"):
		var second := d.duplicate()
		second["target_text"] = tr("the second villager")
		ui.toast(tr("Now pick the second villager"), "info")
		ui.build_tool.start_power(second, func(t2: Dictionary) -> void:
			_cast(d, target, {"other": int(t2.get("id", 0)), "person_b": int(t2.get("id", 0))}))
		return
	ui.submit(cmd, func(r: Dictionary) -> void:
		if bool(r.get("ok", false)):
			ui.toast(tr("%s!") % tr(str(d["name"])), "ok"))


func refresh() -> void:
	var w := ui.world() if ui != null else null
	if w == null:
		return
	var faith := float(ui.summary().get("faith", 0.0))
	var inc := float(ui.summary().get("faith_income", -1.0))
	_faith.text = tr("%d faith") % int(faith) + (("  (+%d/day)" % int(inc)) if inc >= 0.0 else "")
	var available := command_kind() != ""
	for d in defs():
		var b: Button = _btns[d["id"]]
		var c := int(d["cost"])
		(b.find_child("Cost", true, false) as Label).text = cost_text(d)
		var afford := faith >= float(c)
		b.disabled = not available or (not afford and not d.has("per"))
		var tip := "%s\n%s\n%s · %s" % [tr(str(d["name"])), tr(str(d["text"])), cost_text(d), tr("Target: %s") % tr(str(d["target_text"]))]
		if not available:
			tip += "\n" + tr("Miracles arrive with the faith update")
		elif not afford:
			tip += "\n" + tr("Not enough faith yet")
		b.tooltip_text = tip
	var n := petitions(w).size()
	_tab_prayers.text = tr("Prayers (%d)") % n if n > 0 else tr("Prayers")
	if visible and _prayers_box.get_parent().visible:
		_fill_prayers(w)
	_layout()


func _layout() -> void:
	var vp := get_viewport_rect().size
	var qp := quick_panel
	if qp != null:
		qp.reset_size()
		qp.position = Vector2(vp.x - qp.size.x - 16, vp.y - qp.size.y - 14)
	if visible:
		reset_size()
		var bottom := (qp.position.y if qp != null else vp.y) - 10.0
		position = Vector2(vp.x - size.x - 16, bottom - size.y)


# --- petitions ---------------------------------------------------------------------------

## Open petitions: SIM/ECON's list, else derived from urgent needs.
## [{ id, person, need, text, power, derived }]
func petitions(w: World) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var t := ui.town()
	var src: Variant = GameUiData.field(t, "petitions")
	if src == null:
		src = GameUiData.field(w, "petitions")
	if src is Array or src is Dictionary:
		var items: Array = src if src is Array else (src as Dictionary).values()
		for e in items:
			if not (e is Dictionary):
				continue
			var d: Dictionary = e
			if bool(d.get("answered", false)) or (d.has("town") and t != null and int(d["town"]) != t.id):
				continue
			out.append({"id": d.get("id", 0), "person": int(d.get("person", d.get("person_id", 0))), "need": str(d.get("need", "")),
				"text": str(d.get("text", "")), "power": _power_for(str(d.get("need", ""))), "derived": false,
				"expires": int(d.get("expires", d.get("expires_tick", 0)))})
		return out
	if t == null:
		return out
	for pid in SimTowns.residents(w, t.id):
		var p: Person = w.people[pid]
		var need := ""
		if float(p.needs.get("health", 100.0)) < 45.0:
			need = "health"
		elif float(p.needs.get("hunger", 100.0)) < 20.0:
			need = "hunger"
		elif p.happiness < 25.0:
			need = "fun"
		if need != "":
			out.append({"id": "d%d" % pid, "person": pid, "need": need, "text": "", "power": _power_for(need), "derived": true, "expires": 0})
		if out.size() >= 8:
			break
	return out


static func _power_for(need: String) -> String:
	match need:
		"health", "sick", "heal":
			return "heal"
		"hunger", "food":
			return "provide"
		"rain", "harvest":
			return "rain"
		"fun", "social", "comfort", "faith", "mood":
			return "inspire"
	return ""


func _fill_prayers(w: World) -> void:
	var list := petitions(w)
	var sig := str(list)
	if sig == _sig:
		return
	_sig = sig
	GameUiStyle.clear(_prayers_box)
	if list.is_empty():
		_prayers_box.add_child(GameUiStyle.label(tr("No prayers right now. Content villagers pray in thanks at the shrine."), "Muted", true))
		return
	for pt in list:
		_prayers_box.add_child(_prayer_row(w, pt))


func _prayer_row(w: World, pt: Dictionary) -> Control:
	var p: Person = w.people.get(int(pt["person"]))
	var panel := PanelContainer.new()
	panel.theme_type_variation = "GameRow"
	var h := GameUiStyle.hbox(10)
	panel.add_child(h)
	var pic := TextureRect.new()
	pic.texture = UiIcons.portrait(p, 64)
	pic.custom_minimum_size = Vector2(44, 44)
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	h.add_child(pic)
	var v := GameUiStyle.vbox(4)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(GameUiStyle.label(GameUiData.display_name(p) if p != null else "?", "Value"))
	var text := str(pt["text"])
	var key := str(pt["id"])
	if text == "":
		text = str(_petition_texts.get(key, ""))
	if text == "" and p != null:
		text = AiPrompts.petition_fallback(w, p.id, str(pt["need"]))
		_petition_texts[key] = text
		_fetch_petition(key, p.id, str(pt["need"]))
	var tl := GameUiStyle.label("“%s”" % text, "Small", true)
	tl.add_theme_font_override("font", GameUiStyle.font("serif"))
	v.add_child(tl)
	var row := GameUiStyle.hbox(6)
	var pid := int(pt["person"])
	row.add_child(GameUiStyle.button(tr("Show"), "SecondaryButton", func() -> void: ui.select_person(pid)))
	var answer := GameUi.command_type(["answer_petition", "grant_petition"])
	if not bool(pt["derived"]) and answer != "":
		var pet_id: Variant = pt["id"]
		row.add_child(GameUiStyle.button(tr("Answer"), "PrimaryButton", func() -> void:
			ui.submit({"type": answer, "petition": pet_id, "town": ui.town_id}, func(r: Dictionary) -> void:
				if bool(r.get("ok", false)):
					ui.toast(tr("Your answer is felt. Devotion grows."), "ok")
					_sig = ""), tr("Grant the prayer (costs faith)")))
	var pw := str(pt["power"])
	if pw != "" and command_kind() != "":
		var d := def(pw)
		var b := GameUiStyle.button("%s (%s)" % [tr(str(d["name"])), cost_text(d)], "PrimaryButton" if bool(pt["derived"]) or answer == "" else "SecondaryButton",
			func() -> void: _direct(d, pid))
		row.add_child(b)
	v.add_child(row)
	h.add_child(v)
	return panel


## Uses a power straight on the praying person (or their household).
func _direct(d: Dictionary, pid: int) -> void:
	var w := ui.world()
	var p: Person = w.people.get(pid)
	if p == null:
		return
	var target := {"kind": "person", "id": pid, "tile": Vector2i(p.pos.round())}
	if str(d["target"]) == "household":
		target = {"kind": "household", "id": p.household_id, "tile": Vector2i(p.pos.round())}
	d["name"] = tr(str(d["name"]))
	_cast(d, target)


func _fetch_petition(key: String, pid: int, need: String) -> void:
	if ui.ai == null or not ui.ai.has_method("petition"):
		return
	var t: Variant = ui.ai.call("petition", ui.world(), pid, need)
	if t is AiTicket:
		var r: Dictionary = await (t as AiTicket).wait()
		var text := str(r.get("text", ""))
		if text != "" and str(r.get("source", "")) == "ai":
			_petition_texts[key] = text
			_sig = ""
