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
##
## The selected person is the miracle target (target_pid): person and
## household powers act on them without a map click, second targets (nudge
## partner, feud, workplace) come from MiracleTargets' lists: one valid
## choice is used at once, several open the chooser popup, none disables the
## power with the reason (ui.md §10 "Targeting a person").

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
## The person miracles act on (ui.md §10 "Targeting a person"): follows the
## selected person; 0 = powers pick their target on the map.
var target_pid := 0
## MiracleTargets.check per power id for the current target (tooltips, tests).
var target_status: Dictionary = {}
## The open second-target chooser: its header and entries (tests).
var choice_title := ""
var choice_options: Array[Dictionary] = []
var choice_menu: PopupMenu
var _choice_power: Dictionary = {}
var _choice_target: Dictionary = {}
## The chooser offers "Pick on the map…" (second-target lists, not prayer answers of one-target powers).
var _choice_map := true
## The last prayer plan Answer built (MiracleTargets.petition_plan; tests).
var last_plan: Dictionary = {}
## Prayer texts asked from the host once (client), by "id:state".
var _asked_texts: Dictionary = {}
var _target_chip: PanelContainer
var _target_pic: TextureRect
var _target_name: Label
var _target_hint: Label
const CHOICE_MAP := 100000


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
	_target_chip = _build_target_chip()
	v.add_child(_target_chip)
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
	choice_menu = PopupMenu.new()
	choice_menu.name = "MiracleChoice"
	choice_menu.id_pressed.connect(choose)
	add_child(choice_menu)
	if ui != null:
		ui.selection_changed.connect(_on_selection)


## The chip under the faith bar: who the miracles act on, with ✕ to drop them.
func _build_target_chip() -> PanelContainer:
	var chip := PanelContainer.new()
	chip.name = "TargetChip"
	chip.theme_type_variation = "GameRow"
	chip.visible = false
	var h := GameUiStyle.hbox(8)
	chip.add_child(h)
	_target_pic = TextureRect.new()
	_target_pic.custom_minimum_size = Vector2(38, 38)
	_target_pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_target_pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	h.add_child(_target_pic)
	var v := GameUiStyle.vbox(0)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_target_name = GameUiStyle.label("", "Value")
	_target_name.name = "TargetName"
	v.add_child(_target_name)
	_target_hint = GameUiStyle.label(tr("Miracles act on them"), "Hint")
	v.add_child(_target_hint)
	h.add_child(v)
	var x := GameUiStyle.button("✕", "GhostButton", clear_target, tr("Drop the target: powers pick on the map again"))
	x.name = "ClearTarget"
	h.add_child(x)
	return chip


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
		["trade_offer", tr("Trade"), "K", func() -> void: ui.toggle_trade()],
		["goods", tr("Goods"), "I", func() -> void: ui.toggle_goods()],
		["faith", tr("Miracles"), "F", func() -> void: toggle()],
	]:
		var b := Button.new()
		b.theme_type_variation = "HudToggle"
		b.focus_mode = Control.FOCUS_NONE
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.icon = UiIcons.icon(spec[0], 48) if spec[0] in ["faith", "trade_offer", "goods"] else UiIcons.glyph(spec[0], 48)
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
		_on_open()


## Opening: the register and the world map would cover the panel.
func _on_open() -> void:
	if ui != null:
		if ui.register != null and ui.register.visible:
			ui.register.close()
		if ui.world_map != null and ui.world_map.visible:
			ui.world_map.close()
	_sig = ""
	refresh()


## Opens the panel on the Prayers tab (prayer cards that hold several prayers).
func open_prayers() -> void:
	visible = true
	_tab_prayers.button_pressed = true
	_tab_prayers.pressed.emit()
	_on_open()


## Opens the panel with `pid` selected as the miracle target (the register's
## and the inspector's Miracles buttons).
func open_for(pid: int) -> void:
	if ui == null or MiracleTargets.person(ui.world(), pid) == null:
		return
	if not (ui.selection["kind"] == "person" and int(ui.selection["id"]) == pid):
		ui.select_person(pid, false)
	target_pid = pid
	visible = true
	_tab_powers.button_pressed = true
	_tab_powers.pressed.emit()
	_on_open()


func _on_selection(kind: String, id: int) -> void:
	set_target(id if kind == "person" else 0)


## Sets the miracle target (0 = none: powers pick on the map).
func set_target(pid: int) -> void:
	if ui != null and MiracleTargets.person(ui.world(), pid) == null:
		pid = 0
	if pid == target_pid:
		return
	target_pid = pid
	if choice_menu != null and choice_menu.visible:
		choice_menu.hide()
	if visible:
		refresh()


## The chip's ✕: drop the target (the selection stays).
func clear_target() -> void:
	set_target(0)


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
	if MiracleTargets.applies(p):
		# The target's portrait in the corner: this power acts on them.
		var badge := TextureRect.new()
		badge.name = "TargetBadge"
		badge.visible = false
		badge.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		badge.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		badge.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
		badge.offset_left = -30
		badge.offset_top = 4
		badge.offset_right = -4
		badge.offset_bottom = 30
		b.add_child(badge)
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
			return _t("Prayers at a consecrated shrine or chapel count double and the residents' devotion grows. From the %s stage a garden or fountain becomes a holy site: faith reaches %d tiles, +%d beauty.") % [
				GameUiData.tier_name(int(SimPowers.pv(cmd, "holy_site_tier", 4.0))).to_lower(),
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


## Uses a power: on the miracle target when it applies to them and `direct`
## (no map click), else BuildTool's map targeting.
func use(id: String, direct: bool = true) -> void:
	var d := def(id)
	if d.is_empty():
		return
	if command_for(d) == "":
		ui.toast(tr("Miracles arrive with the faith update"), "info")
		return
	var st := status(ui.world(), ui.player_id(), id, ui.town_id)
	d["cost_text"] = str(st["cost_text"])
	d["name"] = tr(str(d["name"]))
	if direct and MiracleTargets.applies(d) and MiracleTargets.person(ui.world(), target_pid) != null:
		cast_on(d, target_pid)
		return
	if not d.has("second"):
		var plain := d.duplicate()   # the check must not capture the dictionary that holds it
		d["check"] = func(target: Dictionary) -> Dictionary: return check_target(plain, target)
	ui.build_tool.start_power(d, func(target: Dictionary) -> void: _cast(d, target))


## Casts a person or household power on person `pid`: at once, through the
## second-target choice, or (lift a person) with the place picked on the map.
func cast_on(d: Dictionary, pid: int) -> void:
	if not may_use_powers():
		ui.toast(tr("The host has not allowed you to use miracles"), "error")
		return
	var tc := MiracleTargets.check(ui.world(), ui.player_id(), ui.town_id, d, pid)
	if not bool(tc["ok"]):
		ui.toast(str(tc["reason"]) if str(tc["reason"]) != "" else tr("That did not work"), "error")
		return
	if str(tc["second"]) == "list":
		_offer(d, tc["target"], tc)
		return
	_cast(d, tc["target"])


## Validates a picked target before sending (single-step powers):
## {ok, reason, cost_text}.
func check_target(d: Dictionary, target: Dictionary) -> Dictionary:
	var w := ui.world()
	if w == null:
		return {"ok": false, "reason": tr("No world is running"), "cost_text": ""}
	return check_command(w, ui.player_id(), command(d, target))


## The command for a power on a picked target (see _cast for second targets).
func command(d: Dictionary, target: Dictionary) -> Dictionary:
	return MiracleTargets.build_command(ui.world(), ui.town_id, command_for(d), d, target)


func _cast(d: Dictionary, target: Dictionary, extra: Dictionary = {}) -> void:
	var cmd := command(d, target)
	cmd.merge(extra, true)
	var second := str(d.get("second", ""))
	if second != "" and not extra.has("_second"):
		if MiracleTargets.lists_second(d) and str(target.get("kind", "")) == "person":
			# Picked on the map: the second target still comes from the list.
			var tc := MiracleTargets.check(ui.world(), ui.player_id(), ui.town_id, d, int(target.get("id", 0)))
			if not bool(tc["ok"]):
				ui.toast(str(tc["reason"]), "error")
				return
			_offer(d, target, tc)
			return
		_pick_second_on_map(d, target)
		return
	_send(d, cmd)


## The map pick of the second target: the place for lift a person and lift
## and move, or (the chooser's "Pick on the map…") the other villager or the
## workplace.
func _pick_second_on_map(d: Dictionary, target: Dictionary) -> void:
	var second := str(d.get("second", ""))
	var d2 := d.duplicate()
	d2.erase("second")
	d2.erase("check")
	d2["target"] = second
	d2["radius"] = 0
	var what := {"person": tr("the second villager"), "structure": tr("the workplace"), "tile": tr("where to set it down")}
	d2["target_text"] = str(what.get(second, ""))
	var w := ui.world()
	var carried: Structure = w.structures.get(int(target.get("id", 0))) if w != null and str(target.get("kind", "")) == "structure" else null
	if second == "tile" and carried != null:
		# Lift and move: the ghost shows the building's real footprint and
		# door (R rotates) and turns red where it cannot be set down.
		d2["carry"] = {"structure": carried.id, "type": carried.type, "rotation": carried.rotation}
		var first := d.duplicate()
		var picked := target.duplicate()
		d2["check"] = func(t2: Dictionary) -> Dictionary:
			var tt: Vector2i = t2.get("tile", Vector2i(-1, -1))
			var c := command(first, picked)
			c.merge({"tile": [tt.x, tt.y], "rotation": int(t2.get("rotation", 0))}, true)
			return check_command(ui.world(), ui.player_id(), c)
	ui.toast(tr("Now pick %s") % str(what.get(second, "")), "info")
	ui.build_tool.start_power(d2, func(t2: Dictionary) -> void:
		var more := {"_second": true}
		if second == "person":
			more["other"] = int(t2.get("id", 0))
		elif second == "tile":
			var tt: Vector2i = t2.get("tile", Vector2i(-1, -1))
			more["tile"] = [tt.x, tt.y]
			if t2.has("rotation"):
				more["rotation"] = int(t2["rotation"])
		else:
			more["workplace"] = int(t2.get("id", 0))
		_cast(d, target, more))


# --- second-target chooser ----------------------------------------------------------------

## One valid choice is used at once, several open the chooser, none explains
## why (ui.md §10 "Second targets come from a list").
func _offer(d: Dictionary, target: Dictionary, tc: Dictionary) -> void:
	var opts: Array = tc["options"]
	var valid: Array[Dictionary] = []
	for o in opts:
		if bool((o as Dictionary)["ok"]):
			valid.append(o)
	if valid.is_empty():
		ui.toast(str(tc["reason"]), "error")
		return
	if valid.size() == 1:
		_send(d, valid[0]["cmd"], str(valid[0].get("short", "")))
		return
	var w := ui.world()
	var p := MiracleTargets.person(w, int(target.get("id", 0)))
	var who := p.first_name if p != null else ""
	var heads := {"nudge": tr("%s: a match for %s"), "mediate": tr("%s: which feud of the %s family?"),
		"command": tr("%s: where should %s work?")}
	var whom := who
	if str(d["id"]) == "mediate" and p != null:
		whom = GameUiData.household_name(w, p)
	choice_title = str(heads.get(str(d["id"]), "%s: %s")) % [tr(str(d["name"])), whom]
	choice_options.clear()
	for o in opts:
		choice_options.append(o)
	_choice_power = d
	_choice_target = target
	_choice_map = true
	_show_choice(w)


func _show_choice(w: World) -> void:
	var m := choice_menu
	m.clear()
	m.add_separator(choice_title)
	for i in choice_options.size():
		var o: Dictionary = choice_options[i]
		var icon: Texture2D = null
		if int(o.get("person", 0)) != 0:
			icon = UiIcons.portrait(w.people.get(int(o["person"])), 48)
		elif str(o.get("type", "")) != "":
			icon = UiIcons.building(str(o["type"]), 48)
		if icon != null:
			m.add_icon_item(icon, str(o["text"]), i)
			m.set_item_icon_max_width(m.get_item_index(i), 30)
		else:
			m.add_item(str(o["text"]), i)
		var idx := m.get_item_index(i)
		m.set_item_disabled(idx, not bool(o["ok"]))
		m.set_item_tooltip(idx, str(o.get("tip", "")) if bool(o["ok"]) else str(o["reason"]))
	if _choice_map:
		m.add_separator()
		m.add_icon_item(UiIcons.glyph("map", 32), tr("Pick on the map…"), CHOICE_MAP)
		m.set_item_icon_max_width(m.get_item_index(CHOICE_MAP), 22)
	if not is_inside_tree():
		return
	var scale := ui.scale.x if ui != null else 1.0
	m.content_scale_factor = scale
	m.max_size = Vector2i(0, int(get_viewport().get_visible_rect().size.y * 0.7))
	m.add_theme_color_override("font_separator_color", GameUiStyle.WOOD)
	m.reset_size()
	m.popup()
	# Its size is known once shown: left of the panel (which sits at the
	# right edge), level with the power's button, inside the window.
	var btn := button(str(_choice_power.get("id", "")))
	var at := btn.get_screen_position() if btn != null and btn.is_visible_in_tree() else get_screen_position()
	var win := get_viewport().get_visible_rect().size
	var sz := Vector2(m.size)
	at.x = clampf(get_screen_position().x - sz.x - 8.0, 8.0, maxf(8.0, win.x - sz.x - 8.0))
	at.y = clampf(at.y, 8.0, maxf(8.0, win.y - sz.y - 8.0))
	m.position = Vector2i(at)


## Picks entry `index` of the open chooser (CHOICE_MAP: pick on the map).
func choose(index: int) -> void:
	var d := _choice_power
	var target := _choice_target
	if d.is_empty():
		return
	if choice_menu.visible:
		choice_menu.hide()
	_choice_power = {}
	_choice_target = {}
	if index == CHOICE_MAP:
		_pick_second_on_map(d, target)
		return
	if index < 0 or index >= choice_options.size():
		return
	var o: Dictionary = choice_options[index]
	if not bool(o["ok"]):
		ui.toast(str(o["reason"]), "error")
		return
	_send(d, o["cmd"], str(o.get("short", "")))


## Sends a power command; the success toast names what was chosen.
func _send(d: Dictionary, cmd: Dictionary, what: String = "") -> void:
	cmd = cmd.duplicate()
	cmd.erase("_second")
	ui.submit(cmd, func(r: Dictionary) -> void:
		if bool(r.get("ok", false)):
			if r.has("accepted") and not bool(r["accepted"]):
				ui.toast(tr("They did not take the hint this time"), "info")
			else:
				ui.toast((tr("%s: %s") % [tr(str(d["name"])), what]) if what != "" else tr("%s!") % tr(str(d["name"])), "ok")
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
	var tp := MiracleTargets.person(w, target_pid)
	if tp == null and target_pid != 0:
		target_pid = 0
	_update_target_chip(w, tp)
	target_status.clear()
	var portrait: Texture2D = UiIcons.portrait(tp, 48) if tp != null else null
	for d in defs():
		var id := str(d["id"])
		var st := status(w, player, id, ui.town_id)
		var on_target := tp != null and visible and MiracleTargets.applies(d) and bool(st["visible"])
		var tc: Dictionary = {}
		if on_target:
			# Checked against the chosen person: the real commands, their price.
			tc = MiracleTargets.check(w, player, ui.town_id, d, tp.id)
			target_status[id] = tc
			for k in ["ok", "code", "reason"]:
				st[k] = tc[k]
			if int(tc["cost"]) >= 0:
				st["cost"] = tc["cost"]
				st["cost_text"] = tc["cost_text"]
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
		var badge := b.get_node_or_null("TargetBadge") as TextureRect
		if badge != null:
			badge.visible = on_target
			badge.texture = portrait
			badge.modulate = Color(1, 1, 1, 1.0 if bool(st["ok"]) else 0.45)
		var tip := "%s\n%s\n%s · %s" % [tr(str(d["name"])), describe(d), rule_text(d), tr("Target: %s") % tr(str(d["target_text"]))]
		if on_target:
			var whom := GameUiData.display_name(tp)
			if str(d["target"]) == "household":
				whom = tr("the %s household") % GameUiData.household_name(w, tp)
			tip = "%s\n%s\n%s · %s" % [tr(str(d["name"])), describe(d), rule_text(d), tr("On: %s") % whom]
			if bool(tc.get("ok", false)):
				tip += "\n" + _target_plan(tc)
		elif tp != null:
			tip += "\n" + tr("Picks a target on the map")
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


func _update_target_chip(w: World, tp: Person) -> void:
	if _target_chip == null:
		return
	_target_chip.visible = tp != null
	if tp == null:
		return
	_target_pic.texture = UiIcons.portrait(tp, 64)
	_target_name.text = "%s, %d" % [GameUiData.display_name(tp), GameUiData.age_years(w, tp)]
	var fam := GameUiData.household_name(w, tp)
	_target_hint.text = tr("Miracles act on them") + ((" · " + tr("the %s household") % fam) if fam != "" else "")
	_target_chip.tooltip_text = tr("Selected in the register, the inspector or the world. ✕ drops them so the powers pick on the map.")


## What a click will do with the target (tooltip line).
func _target_plan(tc: Dictionary) -> String:
	match str(tc.get("second", "")):
		"list":
			var valid: Array[Dictionary] = []
			for o in tc["options"]:
				if bool((o as Dictionary)["ok"]):
					valid.append(o)
			if valid.size() == 1:
				return tr("Click: %s") % str(valid[0].get("short", ""))
			return tr("Click to choose (%d options)") % valid.size()
		"tile":
			return tr("Click, then pick the place on the map")
	return tr("Click to use it on them")


## The current miracle target's name ("" = none; tests).
func target_text() -> String:
	return _target_name.text if _target_chip != null and _target_chip.visible else ""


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
			# Trade (K) stays reachable from the world map and cards, Goods (I)
			# from the material chips; on narrow screens their buttons would
			# squeeze the build bar.
			if str(b.get_meta("label", "")) in [tr("Trade"), tr("Goods")]:
				(b as Button).visible = not icons_only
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
				"kind": need, "text": str(d.get("text", "")), "power": _power_for(need), "derived": false, "cost": int(d.get("cost", -1)),
				"expires": int(d.get("expires", d.get("expires_tick", 0))), "urgency": int(d.get("urgency", SimPetitions.urgency(need))),
				"data": d.get("data", {}), "state": state, "household": int(d.get("household", 0))})
		# Most urgent first, then the one that runs out soonest.
		out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			if int(a["urgency"]) != int(b["urgency"]):
				return int(a["urgency"]) > int(b["urgency"])
			if int(a["expires"]) != int(b["expires"]):
				return int(a["expires"]) < int(b["expires"])
			return str(a["id"]) < str(b["id"]))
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


## Prayers of the selected town settled in the last day (answered, fulfilled
## or ignored), newest first: the villager's reaction shows under the list.
func recent_prayers(w: World) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var t := ui.town()
	if t == null or not ("petitions" in t):
		return out
	for pe in t.petitions:
		var state := str(pe.get("state", ""))
		if state in ["answered", "fulfilled", "expired"] and w.tick - int(pe.get("closed", pe.get("expires", 0))) < World.TICKS_PER_DAY:
			out.append(pe)
	out.reverse()
	return out.slice(0, 3)


## A prayer's text: the AI's wording when there is one (Ai.petition_cached;
## a client asks the host once), else the SIM's own line.
func prayer_text(w: World, pe: Dictionary, state: String) -> String:
	var pet_id := int(pe.get("id", 0))
	if ui != null and ui.ai != null and ui.ai.has_method("petition_cached"):
		var cached := str(ui.ai.call("petition_cached", pet_id, state))
		if cached != "":
			return cached
		var key := "%d:%s" % [pet_id, state]
		if ui.is_client() and not _asked_texts.has(key) and ui.ai.has_method("petition_text"):
			_asked_texts[key] = true
			var tk: Variant = ui.ai.call("petition_text", w, pet_id, state)
			if tk is AiTicket:
				(tk as AiTicket).completed.connect(func(_o: bool, _t: String, _e: String) -> void: _sig = "", CONNECT_ONE_SHOT)
	return AiLifePrompts.petition_fallback(pe, state)


func _fill_prayers(w: World) -> void:
	var list := petitions(w)
	var recent := recent_prayers(w)
	var texts: Array[String] = []
	for pt in list:
		if not bool(pt["derived"]):
			texts.append(prayer_text(w, pt, "open"))
	for pe in recent:
		texts.append(prayer_text(w, pe, str(pe["state"])))
	var sig := str(list) + str(texts) + str(recent.size()) + str(int(SimFaith.pool(w, ui.player_id())) / 5)
	if sig == _sig:
		return
	_sig = sig
	GameUiStyle.clear(_prayers_box)
	if list.is_empty():
		_prayers_box.add_child(GameUiStyle.label(tr("No prayers right now. Content villagers pray in thanks at the shrine."), "Muted", true))
	for pt in list:
		_prayers_box.add_child(_prayer_row(w, pt))
	if not recent.is_empty():
		_prayers_box.add_child(GameUiStyle.label(tr("Lately").to_upper(), "SectionTitle"))
		for pe in recent:
			_prayers_box.add_child(_reaction_row(w, pe))


## A settled prayer, greyed: who, and their thanks or sigh.
func _reaction_row(w: World, pe: Dictionary) -> Control:
	var p: Person = w.people.get(int(pe.get("person", 0)))
	var panel := PanelContainer.new()
	panel.theme_type_variation = "GameRow"
	panel.modulate = Color(1, 1, 1, 0.72)
	var h := GameUiStyle.hbox(8)
	panel.add_child(h)
	var pic := TextureRect.new()
	pic.texture = UiIcons.portrait(p, 48)
	pic.custom_minimum_size = Vector2(30, 30)
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	h.add_child(pic)
	var state := str(pe["state"])
	var who := p.first_name if p != null else "?"
	var head := tr("%s: answered") % who if state != "expired" else tr("%s: no answer came") % who
	var v := GameUiStyle.vbox(2)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(GameUiStyle.label(head, "Hint"))
	var tl := GameUiStyle.label("“%s”" % prayer_text(w, pe, state), "Small", true)
	tl.add_theme_font_override("font", GameUiStyle.font("serif"))
	tl.add_theme_color_override("font_color", GameUiStyle.LEAF if state != "expired" else GameUiStyle.BERRY)
	v.add_child(tl)
	h.add_child(v)
	return panel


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
	if not bool(pt["derived"]):
		text = prayer_text(w, pt, "open")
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
		var plan := MiracleTargets.petition_plan(w, ui.player_id(), ui.town_id, _sim_petition(w, pt))
		if bool(plan["deed"]):
			var dl := GameUiStyle.label(str(plan["reason"]), "Hint", true)
			dl.add_theme_color_override("font_color", GameUiStyle.WOOD)
			v.add_child(dl)
		else:
			var d := def(str(plan["power"]))
			var cost_line := ""
			for o in plan["options"]:
				if bool((o as Dictionary)["ok"]):
					cost_line = str((o as Dictionary).get("cost_text", ""))
					break
			var label := tr("Answer: %s") % tr(str(d.get("short", d.get("name", "")))) if not d.is_empty() else tr("Answer")
			var tip := str(plan["reason"])
			if bool(plan["ok"]):
				tip = tr("Opens %s for them, ready to cast") % tr(str(d.get("name", ""))) + ((" · " + cost_line) if cost_line != "" else "")
			var ab := GameUiStyle.button(label, "PrimaryButton", func() -> void: answer_prayer(int(pet_id)), tip)
			ab.name = "Answer_%d" % int(pet_id)
			ab.disabled = not bool(plan["ok"]) or not may_use_powers()
			if not d.is_empty():
				ab.icon = UiIcons.glyph(str(d["glyph"]), 32)
				ab.add_theme_constant_override("icon_max_width", 18)
			row.add_child(ab)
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


## The SIM petition behind a list row (with kind, data, id).
func _sim_petition(w: World, pt: Dictionary) -> Dictionary:
	var pe := SimFaith.find_petition(w, int(pt.get("id", 0))) if str(pt.get("id", "")).is_valid_int() else {}
	if not pe.is_empty():
		return pe
	return {"id": pt.get("id", 0), "kind": pt.get("kind", pt.get("need", "")), "person": pt.get("person", 0),
		"household": pt.get("household", 0), "data": pt.get("data", {}), "text": pt.get("text", "")}


## Answer on a prayer: the matching miracle opens with its targets filled in
## (the petitioner becomes the miracle target) and a confirmation list with
## the prayer's own wish first. Nothing is cast until the player picks.
func answer_prayer(petition_id: int) -> void:
	var w := ui.world()
	var pe := SimFaith.find_petition(w, petition_id) if w != null else {}
	var plan := MiracleTargets.petition_plan(w, ui.player_id(), ui.town_id, pe)
	last_plan = plan
	if bool(plan["deed"]) or not bool(plan["ok"]):
		ui.toast(str(plan["reason"]) if str(plan["reason"]) != "" else tr("That did not work"), "info" if bool(plan["deed"]) else "error")
		return
	if not may_use_powers():
		ui.toast(tr("The host has not allowed you to use miracles"), "error")
		return
	var d := def(str(plan["power"]))
	d["name"] = tr(str(d["name"]))
	var pid := int(plan["person"])
	var p := MiracleTargets.person(w, pid)
	if p != null:
		if not (ui.selection["kind"] == "person" and int(ui.selection["id"]) == pid):
			ui.select_person(pid, false)
		target_pid = pid
	visible = true
	_tab_powers.button_pressed = true
	_tab_powers.pressed.emit()
	_on_open()
	var who := p.first_name if p != null else "?"
	choice_title = tr("Answer %s's prayer: %s") % [who, str(d["name"])]
	choice_options.clear()
	for o in plan["options"]:
		choice_options.append(o)
	_choice_power = d
	_choice_target = MiracleTargets.first_target(d, p) if p != null else {}
	_choice_map = MiracleTargets.lists_second(d) and p != null
	_show_choice(w)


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
