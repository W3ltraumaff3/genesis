class_name PowersPanel
extends PanelContainer
## Miracles (F): the god powers palette with faith costs and targeting, the
## faith pool against its soft cap, and the petitions (prayers) of the
## villagers (ui.md §10).
##
## Powers are ECON commands (faith_and_goals.md §3), e.g. {type:
## "power_heal", person}, sent through GameUi.submit (Net on hosts and
## clients, NET permission "powers"). Prices come from SimPowers.cost
## (powers.json, with the tier multiplier); the palette validates a probe
## command on the (replica) world (SimEconCommands.validate is pure) to show
## disabled states with a readable reason. Petitions come from
## `Town.petitions` (answer with "answer_petition"); without them the panel
## lists the most urgent needs as prayers that a matching power can answer.

const POWERS: Array[Dictionary] = [
	{"id": "hasten", "cmd": "power_hasten", "name": "Hasten construction", "cost": 1, "per": "per work hour", "target": "site", "glyph": "hourglass",
		"text": "Finish a building site at once with a golden flash.", "target_text": "a building site"},
	{"id": "bless", "cmd": "power_bless_field", "name": "Bless field", "cost": 15, "target": "field", "glyph": "sparkle",
		"text": "+50% harvest from a field for 2 days.", "target_text": "a farm field"},
	{"id": "rain", "cmd": "power_rain", "name": "Gentle rain", "cost": 20, "target": "tile", "radius": 6, "glyph": "rain",
		"text": "Soft rain makes the soil around fields more fertile.", "target_text": "a place near fields"},
	{"id": "heal", "cmd": "power_heal", "name": "Heal", "cost": 10, "target": "person", "glyph": "cross",
		"text": "Cures sickness; health back to full.", "target_text": "a villager"},
	{"id": "provide", "cmd": "power_provide", "name": "Provide", "cost": 2, "per": "per food", "amount": 10, "target": "household", "glyph": "bread",
		"text": "10 food appears in a household's pantry.", "target_text": "a home"},
	{"id": "inspire", "cmd": "power_inspire", "name": "Inspire", "cost": 15, "target": "person", "glyph": "sun",
		"text": "A villager's mood rises by 25 for a day.", "target_text": "a villager"},
	{"id": "nudge", "cmd": "power_nudge_hearts", "name": "Nudge hearts", "cost": 20, "target": "person", "second": "person", "glyph": "heart",
		"text": "+15 affection between two people. They may refuse.", "target_text": "the first villager"},
	{"id": "mediate", "cmd": "power_mediate", "name": "Mediate feud", "cost": 25, "target": "person", "second": "person", "glyph": "speech",
		"text": "Ends a feud between two households if both trust you enough.", "target_text": "someone from one family"},
	{"id": "move", "cmd": "power_move_structure", "name": "Lift and move", "cost": 5, "target": "structure", "second": "tile", "glyph": "up",
		"text": "Pick up a finished building and set it down somewhere else.", "target_text": "a finished building"},
	{"id": "lift", "cmd": "power_move_person", "name": "Lift a person", "cost": 0, "target": "person", "second": "tile", "glyph": "person",
		"text": "Carry someone across the valley. Free, but it frightens those who see it.", "target_text": "a villager"},
	{"id": "command", "cmd": "power_command", "name": "Command", "cost": 10, "target": "person", "second": "structure", "glyph": "exclaim",
		"text": "Order someone to a job, even a full one. Breeds fear and resentment.", "target_text": "a villager"},
	{"id": "smite", "cmd": "power_smite", "name": "Smite", "cost": 0, "target": "person", "glyph": "bolt",
		"text": "Free, but fear-based faith yields less and drives people away.", "target_text": "a villager"},
	# Big works: late-game sinks for a full pool (faith_and_goals.md §3b).
	{"id": "bless_town", "cmd": "power_bless_town", "name": "Bless the town", "cost": 80, "per": "per resident", "target": "town", "glyph": "flower",
		"big": true, "text": "A blessed season: every field yields more and everyone's mood rises.", "target_text": "one of your towns"},
	{"id": "consecrate", "cmd": "power_consecrate", "name": "Consecrate", "cost": 120, "target": "holy", "glyph": "flame", "big": true,
		"text": "Prayers at a consecrated shrine or chapel count double; a garden or fountain becomes a holy site.",
		"target_text": "a shrine, chapel, garden or fountain"},
	{"id": "convert", "cmd": "power_convert", "name": "Sermon in a rival town", "short": "Sermon", "cost": 100, "per": "per resident",
		"target": "town", "radius": 14, "glyph": "book", "big": true, "rivals": true,
		"text": "People near the centre of a rival's town turn towards you.", "target_text": "a rival god's town"},
]
## Structure types a god can consecrate (SimPowers: shrine, chapel, holy sites).
const HOLY_TYPES: Array[String] = ["shrine", "chapel", "garden", "fountain"]
## Which failure to explain when no candidate works (most useful first).
const CONSECRATE_ORDER: Array[String] = ["not_enough_faith", "tier_too_low_power", "not_your_town", "already_consecrated", "not_finished"]
const CONVERT_ORDER: Array[String] = ["not_enough_faith", "too_soon", "no_town"]

var ui: GameUi
var _faith: Label
var _faith_bar: ProgressBar
var _faith_row: Control
var _grid: GridContainer
var _big_grid: GridContainer
var _btns: Dictionary = {}
var _tab_powers: Button
var _tab_prayers: Button
var _powers_box: VBoxContainer
var _prayers_box: VBoxContainer
var _petition_texts: Dictionary = {}
var _sig := ""
## Last palette status per power id (see status()); for tooltips and tests.
var last_status: Dictionary = {}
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
	head.add_child(GameUiStyle.button("✕", "GhostButton", func() -> void: visible = false, tr("Close (F)")))
	v.add_child(head)
	# Faith against the soft cap.
	var fv := GameUiStyle.vbox(3)
	fv.mouse_filter = Control.MOUSE_FILTER_STOP
	_faith = GameUiStyle.label("", "Value")
	_faith.name = "FaithText"
	_faith.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fv.add_child(_faith)
	_faith_bar = GameUiStyle.need_bar(0.0, 8, GameUiStyle.GOLD)
	_faith_bar.name = "FaithBar"
	_faith_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fv.add_child(_faith_bar)
	_faith_row = fv
	v.add_child(fv)
	var tabs := GameUiStyle.hbox(6)
	var group := ButtonGroup.new()
	_tab_powers = _tab(tr("Powers"), group, true)
	_tab_prayers = _tab(tr("Prayers"), group, false)
	tabs.add_child(_tab_powers)
	tabs.add_child(_tab_prayers)
	v.add_child(tabs)
	_powers_box = GameUiStyle.vbox(8)
	_grid = _make_grid()
	_powers_box.add_child(_grid)
	_powers_box.add_child(GameUiStyle.label(tr("Big works").to_upper(), "SectionTitle"))
	_big_grid = _make_grid()
	_powers_box.add_child(_big_grid)
	v.add_child(_powers_box)
	for p in POWERS:
		var b := _power_button(p)
		_btns[p["id"]] = b
		(_big_grid if bool(p.get("big", false)) else _grid).add_child(b)
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(0, 330)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_prayers_box = GameUiStyle.vbox(8)
	_prayers_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(_prayers_box)
	sc.visible = false
	v.add_child(sc)
	_tab_powers.pressed.connect(func() -> void:
		_powers_box.visible = true
		sc.visible = false)
	_tab_prayers.pressed.connect(func() -> void:
		_powers_box.visible = false
		sc.visible = true
		_sig = ""
		refresh())
	_build_quick()


func _make_grid() -> GridContainer:
	var g := GridContainer.new()
	g.columns = 3
	g.add_theme_constant_override("h_separation", 8)
	g.add_theme_constant_override("v_separation", 8)
	return g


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
		b.set_meta("label", spec[1])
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
	b.name = "Power_%s" % str(p["id"])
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
	var n := GameUiStyle.label(tr(str(p.get("short", p["name"]))), "Hint")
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


## The palette button of a power (tests).
func button(id: String) -> Button:
	return _btns.get(id)


# --- definitions, prices and reasons (static: no UI needed) ---------------------------

static func _t(text: String) -> String:
	return TranslationServer.translate(text)


## The power definitions with ECON's base costs (powers.json) when present:
## `cost` is the flat price, the price per unit, or the minimum.
static func defs() -> Array[Dictionary]:
	var table: Dictionary = GameUiData.data_file("powers").get("powers", {})
	var out: Array[Dictionary] = []
	for p in POWERS:
		var d := p.duplicate()
		var e: Variant = table.get(str(d["cmd"]))
		if e is Dictionary:
			var ed: Dictionary = e
			if ed.has("cost"):
				d["cost"] = int(ed["cost"])
			elif ed.has("per_hour"):
				d["cost"] = int(ed["per_hour"])
			elif ed.has("per_food"):
				d["cost"] = int(ed["per_food"])
			elif ed.has("per_person"):
				d["cost"] = int(ed.get("min", ed["per_person"]))
			elif ed.has("cost_shrine"):
				d["cost"] = int(ed["cost_shrine"])
		out.append(d)
	return out


static func def(id: String) -> Dictionary:
	for d in defs():
		if str(d["id"]) == id:
			return d
	return {}


## Command type for a power: ECON's own ("power_heal") or a generic one.
static func command_for(d: Dictionary) -> String:
	if GameUi.has_command(str(d.get("cmd", ""))):
		return str(d["cmd"])
	return GameUi.command_type(["use_power", "power", "cast_power"])


static func command_kind() -> String:
	return command_for(POWERS[3])


## Effect text with the live balance values for the big works.
static func describe(d: Dictionary) -> String:
	var cmd := str(d.get("cmd", ""))
	match str(d.get("id", "")):
		"bless_town":
			return _t("A blessed season for %d days: every finished field yields +%d%%, everyone's mood +%d and devotion grows.") % [
				int(SimPowers.pv(cmd, "days", 3.0)), int(round(SimPowers.pv("power_bless_field", "bonus", 0.5) * 100.0)),
				int(SimPowers.pv(cmd, "mood", 8.0))]
		"consecrate":
			return _t("Prayers at a consecrated shrine or chapel count double and the residents' devotion grows. At the Town tier a garden or fountain becomes a holy site: faith reaches %d tiles, +%d beauty.") % [
				int(SimPowers.pv(cmd, "holy_site_radius", 12.0)), int(SimPowers.pv(cmd, "holy_site_beauty", 10.0))]
		"convert":
			return _t("A sermon: people within %d tiles of a rival town's centre gain +%d devotion to you and lose %d for their god. Once every %d days per town.") % [
				int(SimPowers.pv(cmd, "radius", 14.0)), int(SimPowers.pv(cmd, "devotion", 10.0)),
				int(SimPowers.pv(cmd, "rival_loss", 5.0)), int(SimPowers.pv(cmd, "cooldown_days", 2.0))]
	return _t(str(d.get("text", "")))


## The pricing rule ("10 faith", "6 faith per resident (min 80)" ...).
static func rule_text(d: Dictionary) -> String:
	var cmd := str(d.get("cmd", ""))
	match str(d.get("id", "")):
		"bless_town", "convert":
			return _t("%d faith per resident (min %d)") % [int(SimPowers.pv(cmd, "per_person", 6.0)), int(SimPowers.pv(cmd, "min", 80.0))]
		"consecrate":
			return _t("Shrine %d · chapel %d · holy site %d faith") % [int(SimPowers.pv(cmd, "cost_shrine", 120.0)),
				int(SimPowers.pv(cmd, "cost_chapel", 250.0)), int(SimPowers.pv(cmd, "cost_holy_site", 400.0))]
	var c := int(d["cost"])
	if d.has("per"):
		if d.has("amount"):
			return _t("%d faith") % (c * int(d["amount"]))
		return _t("%d faith %s") % [c, _t(str(d["per"]))]
	if bool(SimEconData.get_value("powers.powers.%s.tier_scale" % cmd, false)):
		return _t("%d faith, more in bigger towns") % c
	return _t("Free") if c == 0 else _t("%d faith") % c


static func price_text(cost: int) -> String:
	return _t("Free") if cost == 0 else _t("%d faith") % cost


## The real price of a command (SimPowers.cost, tier multiplier included); -1 unknown.
static func price(w: World, cmd: Dictionary) -> int:
	if w == null or not SimPowers.TYPES.has(str(cmd.get("type", ""))):
		return -1
	return SimPowers.cost(w, SimEconCommands.normalize(cmd))


## Ticks until `player` may preach in `town` again (0 = now).
static func sermon_wait(w: World, player: int, town: Town) -> int:
	if town == null:
		return 0
	var last := int(town.stats.get("sermon_%d" % player, -1000000))
	return maxi(0, last + int(SimPowers.pv("power_convert", "cooldown_days", 2.0)) * World.TICKS_PER_DAY - w.tick)


## The tier a command needs (bless the town, consecrate); 0 = none.
static func needed_tier(w: World, cmd: Dictionary) -> int:
	var type := str(cmd.get("type", ""))
	if type == "power_bless_town":
		return int(SimPowers.pv(type, "min_tier", 2.0))
	if type == "power_consecrate":
		var s: Structure = w.structures.get(int(cmd.get("structure", 0)))
		if s != null and not (s.type == "shrine" or s.type == "chapel"):
			return int(SimPowers.pv(type, "holy_site_tier", 3.0))
		return int(SimPowers.pv(type, "min_tier", 2.0))
	return 0


static func _cmd_town(w: World, cmd: Dictionary) -> Town:
	if cmd.has("structure"):
		var s: Structure = w.structures.get(int(cmd["structure"]))
		if s != null:
			return w.towns.get(s.town_id)
	return w.towns.get(int(cmd.get("town", 0)))


## A readable reason for a rejected power command (ui.md §10).
static func reason_text(w: World, player: int, cmd: Dictionary, res: Dictionary) -> String:
	var code := str(res.get("code", ""))
	var town := _cmd_town(w, cmd)
	var tname := town.name if town != null else _t("this town")
	match code:
		"not_enough_faith":
			return _t("Not enough faith (%d needed, you have %d)") % [price(w, cmd), int(SimFaith.pool(w, player))]
		"tier_too_low_power":
			var need := GameUiData.tier_name(needed_tier(w, cmd))
			if town != null:
				return _t("Needs a %s (%s is a %s)") % [need, tname, GameUiData.tier_name(town.tier)]
			return _t("Needs a %s") % need
		"already_blessed":
			return _t("%s is already blessed (%s)") % [tname, GameUiData.time_left_text(GameUiData.blessing_left(w, town))]
		"already_consecrated":
			return _t("Already consecrated")
		"not_holy":
			return _t("Only a shrine, a chapel, a garden or a fountain can be consecrated")
		"not_rivals":
			return _t("Sermons only exist between rival gods")
		"own_town":
			return _t("These people already follow you; preach in a rival's town")
		"too_soon":
			return _t("You preached in %s recently (again in %s)") % [tname, GameUiData.duration_text(sermon_wait(w, player, town))]
		"not_your_town":
			return _t("Only in your own towns")
		"not_finished":
			return _t("Only finished buildings")
		"no_town":
			return _t("Nobody lives there")
		"no_rival_town":
			return _t("No rival town to preach in yet")
		"no_holy_place":
			return _t("Build a shrine, a chapel, a garden or a fountain to consecrate")
	var r := str(res.get("reason", code))
	return _t(r) if r != "" else _t("That did not work")


## Validates a power command on the world without changing it:
## {ok, code, reason (readable), cost (-1 unknown), cost_text}.
static func check_command(w: World, player: int, cmd: Dictionary) -> Dictionary:
	var r: Dictionary = SimEconCommands.validate(w, player, cmd)
	var cost := price(w, cmd)
	var out := {"ok": bool(r.get("ok", false)), "code": str(r.get("code", "")), "reason": "", "cost": cost,
		"cost_text": price_text(cost) if cost >= 0 else ""}
	if not bool(out["ok"]):
		out["reason"] = reason_text(w, player, cmd, r)
	return out


## Finished shrines, chapels, gardens and fountains of a town (sorted ids).
static func holy_candidates(w: World, town: Town) -> Array[int]:
	var out: Array[int] = []
	if w == null or town == null:
		return out
	for sid in SimTowns.index(w, town.id)["all"]:
		var s: Structure = w.structures[sid]
		if s.state == Structure.State.DONE and HOLY_TYPES.has(s.type):
			out.append(int(sid))
	out.sort()
	return out


## What the palette shows for a power with `town_id` selected:
## {visible, ok, code, reason, cost (-1 unknown), cost_text}.
static func status(w: World, player: int, id: String, town_id: int) -> Dictionary:
	var d := def(id)
	var out := {"visible": true, "ok": false, "code": "", "reason": "", "cost": -1, "cost_text": ""}
	if d.is_empty() or w == null:
		out["code"] = "unknown"
		return out
	out["cost_text"] = rule_text(d)
	if bool(d.get("rivals", false)) and w.mode != "rivals":
		out["visible"] = false
		out["code"] = "not_rivals"
		out["reason"] = reason_text(w, player, {}, out)
		return out
	var type := str(d["cmd"])
	if not GameUi.has_command(type):
		out["code"] = "no_command"
		out["reason"] = _t("Miracles arrive with the faith update")
		return out
	match id:
		"bless_town":
			var r := check_command(w, player, {"type": type, "town": town_id})
			r["visible"] = true
			if int(r["cost"]) < 0:
				r["cost_text"] = out["cost_text"]
			return r
		"consecrate":
			var cmds: Array[Dictionary] = []
			for sid in holy_candidates(w, w.towns.get(town_id)):
				cmds.append({"type": type, "structure": sid})
			return _best(w, player, cmds, CONSECRATE_ORDER, "no_holy_place", out, "%d faith")
		"convert":
			var cmds: Array[Dictionary] = []
			for tid in World.sorted_ids(w.towns):
				var t: Town = w.towns[tid]
				if t.founder_player != player and t.population > 0:
					cmds.append({"type": type, "town": tid})
			return _best(w, player, cmds, CONVERT_ORDER, "no_rival_town", out, "from %d faith")
	# Small miracles: priced for the selected town (tier multiplier), enough faith?
	var probe := {"type": type, "town": town_id}
	if d.has("amount"):
		probe["amount"] = int(d["amount"])
	var cost := int(SimPowers.pv(type, "min", 1.0)) if id == "hasten" else price(w, probe)
	out["cost"] = cost
	if id != "hasten" and cost >= 0:
		out["cost_text"] = price_text(cost)
	if cost >= 0 and SimFaith.pool(w, player) + 0.0001 < float(cost):
		out["code"] = "not_enough_faith"
		out["reason"] = reason_text(w, player, probe, out) if id != "hasten" else _t("Not enough faith yet")
		return out
	out["ok"] = true
	return out


## The cheapest valid command of `cmds`, else the most useful failure.
static func _best(w: World, player: int, cmds: Array[Dictionary], order: Array[String], none_code: String,
		out: Dictionary, fmt: String) -> Dictionary:
	if cmds.is_empty():
		out["code"] = none_code
		out["reason"] = reason_text(w, player, {}, {"code": none_code})
		return out
	var best := -1
	var fails: Dictionary = {}   # code -> cheapest {cmd, res}
	var cheapest := -1
	for cmd in cmds:
		var r := check_command(w, player, cmd)
		var c := int(r["cost"])
		if bool(r["ok"]):
			if best < 0 or c < best:
				best = c
			continue
		if str(r["code"]) != "already_consecrated" and c >= 0 and (cheapest < 0 or c < cheapest):
			cheapest = c
		var code := str(r["code"])
		if not fails.has(code) or c < int((fails[code] as Dictionary)["cost"]):
			fails[code] = r
	if best >= 0:
		out["ok"] = true
		out["cost"] = best
		out["cost_text"] = _t(fmt) % best
		return out
	if cheapest >= 0:
		out["cost"] = cheapest
		out["cost_text"] = _t(fmt) % cheapest
	var pick: Dictionary = {}
	for code in order:
		if fails.has(code):
			pick = fails[code]
			break
	if pick.is_empty():
		pick = fails[fails.keys()[0]]
	out["code"] = pick["code"]
	out["reason"] = pick["reason"]
	return out


# --- palette -------------------------------------------------------------------------------

## False on a client whose host withheld the NET permission "powers".
func may_use_powers() -> bool:
	if ui == null or not ui.is_client() or ui.session == null or not ui.session.has_method("can"):
		return true
	return bool(ui.session.call("can", ui.player_id(), "powers"))


func cost_text(d: Dictionary) -> String:
	return rule_text(d)


func use(id: String) -> void:
	var d := def(id)
	if d.is_empty():
		return
	if command_for(d) == "":
		ui.toast(tr("Miracles arrive with the faith update"), "info")
		return
	var st := status(ui.world(), ui.player_id(), id, ui.town_id)
	d["cost_text"] = str(st["cost_text"])
	d["name"] = tr(str(d["name"]))
	if not d.has("second"):
		var plain := d.duplicate()   # the check must not capture the dictionary that holds it
		d["check"] = func(target: Dictionary) -> Dictionary: return check_target(plain, target)
	ui.build_tool.start_power(d, func(target: Dictionary) -> void: _cast(d, target))


## Validates a picked target before sending (single-step powers):
## {ok, reason, cost_text}.
func check_target(d: Dictionary, target: Dictionary) -> Dictionary:
	var w := ui.world()
	if w == null:
		return {"ok": false, "reason": tr("No world is running"), "cost_text": ""}
	return check_command(w, ui.player_id(), command(d, target))


## The command for a power on a picked target (see _cast for second targets).
func command(d: Dictionary, target: Dictionary) -> Dictionary:
	var cmd := {"type": command_for(d), "power": d["id"], "town": ui.town_id, "target_kind": target["kind"],
		"target": int(target.get("id", 0))}
	var tile: Vector2i = target.get("tile", Vector2i(-1, -1))
	if tile.x >= 0:
		cmd["tile"] = [tile.x, tile.y]
	var w := ui.world()
	match str(target["kind"]):
		"person":
			cmd["person"] = int(target["id"])
			var p: Person = w.people.get(int(target["id"]))
			if p != null:
				cmd["town"] = p.town_id
		"structure":
			cmd["structure"] = int(target["id"])
			var s: Structure = w.structures.get(int(target["id"]))
			if s != null:
				cmd["town"] = s.town_id
		"household":
			cmd["household"] = int(target["id"])
		"town":
			cmd["town"] = int(target["id"])
			cmd.erase("tile")
	if d.has("amount"):
		cmd["amount"] = int(d["amount"])
	return cmd


func _cast(d: Dictionary, target: Dictionary, extra: Dictionary = {}) -> void:
	var cmd := command(d, target)
	cmd.merge(extra, true)
	var second := str(d.get("second", ""))
	if second != "" and not extra.has("_second"):
		var d2 := d.duplicate()
		d2.erase("second")
		d2.erase("check")
		d2["target"] = second
		d2["radius"] = 0
		var what := {"person": tr("the second villager"), "structure": tr("the workplace"), "tile": tr("where to set it down")}
		d2["target_text"] = str(what.get(second, ""))
		ui.toast(tr("Now pick %s") % str(what.get(second, "")), "info")
		ui.build_tool.start_power(d2, func(t2: Dictionary) -> void:
			var more := {"_second": true}
			if second == "person":
				more["other"] = int(t2.get("id", 0))
			elif second == "tile":
				var tt: Vector2i = t2.get("tile", Vector2i(-1, -1))
				more["tile"] = [tt.x, tt.y]
			else:
				more["workplace"] = int(t2.get("id", 0))
			_cast(d, target, more))
		return
	cmd.erase("_second")
	ui.submit(cmd, func(r: Dictionary) -> void:
		if bool(r.get("ok", false)):
			if r.has("accepted") and not bool(r["accepted"]):
				ui.toast(tr("They did not take the hint this time"), "info")
			else:
				ui.toast(tr("%s!") % tr(str(d["name"])), "ok")
			var audio := ui.get_node_or_null("/root/Audio") if ui.is_inside_tree() else null
			var snd := {"bless": "miracle_bless", "bless_town": "miracle_bless", "consecrate": "miracle_bless", "heal": "miracle_heal",
				"rain": "miracle_rain", "hasten": "miracle_hasten"}
			if audio != null and audio.has_method("on_event") and snd.has(str(d["id"])):
				audio.call("on_event", snd[str(d["id"])], {}))


func refresh() -> void:
	var w := ui.world() if ui != null else null
	if w == null:
		return
	var s := ui.summary()
	var faith := float(s.get("faith", 0.0))
	var inc := float(s.get("faith_income", -1.0))
	var cap := float(s.get("faith_cap", 0.0))
	var level := GameUiData.faith_level(faith, cap)
	_faith.text = tr("Faith %s") % GameUiData.faith_text(faith, cap) + (("  " + tr("(+%d/day)") % int(round(inc))) if inc >= 0.0 else "")
	_faith_bar.visible = cap > 0.0
	_faith_bar.value = clampf(faith / cap, 0.0, 1.0) * 100.0 if cap > 0.0 else 0.0
	GameUiStyle.set_bar_color(_faith_bar, GameUiStyle.faith_color(level))
	_faith_row.tooltip_text = GameUiData.faith_tooltip(faith, cap, inc)
	var allowed := may_use_powers()
	var player := ui.player_id()
	for d in defs():
		var id := str(d["id"])
		var st := status(w, player, id, ui.town_id)
		if not allowed and bool(st["visible"]):
			st["ok"] = false
			st["code"] = "PERM_POWERS"
			st["reason"] = tr("The host has not allowed you to use miracles")
		last_status[id] = st
		var b: Button = _btns[id]
		b.visible = bool(st["visible"])
		var cl := b.find_child("Cost", true, false) as Label
		cl.text = str(st["cost_text"])
		cl.add_theme_color_override("font_color", GameUiStyle.GOLD_DEEP if bool(st["ok"]) else GameUiStyle.BERRY)
		b.disabled = not bool(st["ok"])
		var tip := "%s\n%s\n%s · %s" % [tr(str(d["name"])), describe(d), rule_text(d), tr("Target: %s") % tr(str(d["target_text"]))]
		if str(st["cost_text"]) != rule_text(d) and str(st["cost_text"]) != "":
			tip += "\n" + tr("Price now: %s") % str(st["cost_text"])
		if not bool(st["ok"]) and str(st["reason"]) != "":
			tip += "\n" + str(st["reason"])
		b.tooltip_text = tip
	var n := petitions(w).size()
	_tab_prayers.text = tr("Prayers (%d)") % n if n > 0 else tr("Prayers")
	if visible and _prayers_box.get_parent().visible:
		_fill_prayers(w)
	_layout()


## Faith header text and tooltip (tests).
func faith_display() -> Dictionary:
	return {"text": _faith.text, "tip": _faith_row.tooltip_text, "bar": _faith_bar.value, "bar_visible": _faith_bar.visible}


func _layout() -> void:
	var vp := ui.view_size()
	var qp := quick_panel
	if qp != null:
		# Narrow screens: icons only (the tooltip names them) so the build bar fits.
		var icons_only := ui.narrow()
		for b in quick.get_children():
			(b as Button).text = "" if icons_only else str(b.get_meta("label", ""))
			(b as Button).custom_minimum_size.x = 48.0 if icons_only else 0.0
		qp.reset_size()
		qp.position = Vector2(vp.x - qp.size.x - 16, vp.y - qp.size.y - 14)
	if visible:
		var bottom := (qp.position.y if qp != null else vp.y) - 10.0
		# Short screens (1366x768 logical): a wider grid, one row less, so the
		# panel's header stays on screen above the quick bar.
		for cols in [3, 4]:
			_grid.columns = cols
			reset_size()
			if bottom - size.y >= 8.0:
				break
		position = Vector2(vp.x - size.x - 16, maxf(8.0, bottom - size.y))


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
			var state := str(d.get("state", "open"))
			if state != "open" or bool(d.get("answered", false)) or (d.has("town") and t != null and int(d["town"]) != t.id):
				continue
			var need := str(d.get("kind", d.get("need", "")))
			out.append({"id": d.get("id", 0), "person": int(d.get("person", d.get("person_id", 0))), "need": need,
				"text": str(d.get("text", "")), "power": _power_for(need), "derived": false, "cost": int(d.get("cost", -1)),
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
		"rain":
			return "rain"
		"harvest":
			return "bless"
		"inspire", "marriage":
			return "inspire"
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
		var cost := int(pt.get("cost", -1))
		var label := tr("Answer (%d faith)") % cost if cost > 0 else tr("Answer")
		row.add_child(GameUiStyle.button(label, "PrimaryButton", func() -> void:
			ui.submit({"type": answer, "petition": pet_id, "town": ui.town_id}, func(r: Dictionary) -> void:
				if bool(r.get("ok", false)):
					ui.toast(tr("Your answer is felt. Devotion grows."), "ok")
					_sig = ""), tr("Grant the prayer") if cost <= 0 else tr("Grant the prayer: costs %d faith") % cost))
		row.add_child(GameUiStyle.button(tr("Decline"), "SecondaryButton", func() -> void:
			ui.submit({"type": answer, "petition": pet_id, "decline": true, "town": ui.town_id}, func(r: Dictionary) -> void:
				if bool(r.get("ok", false)):
					_sig = ""), tr("Close the prayer unanswered (devotion drops a little)")))
		if int(pt.get("expires", 0)) > w.tick:
			var left := float(int(pt["expires"]) - w.tick) / float(World.TICKS_PER_HOUR)
			v.add_child(GameUiStyle.label(tr("Waits %d more hours") % int(ceil(left)), "Hint"))
	var pw := str(pt["power"])
	if pw != "" and bool(pt["derived"]) and command_for(def(pw)) != "":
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
