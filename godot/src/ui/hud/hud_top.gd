class_name HudTop
extends PanelContainer
## Top HUD bar: town selector with tier progress, resource and mood chips,
## calendar and clock, speed controls, AI status, players and the menu.

## Speeds come from Game (simulation.md §2a): pause, 1x, 2x, 5x, 10x.
const GameScript := preload("res://src/autoload/game.gd")
const SPEED_KEYS := {0: "Space", 1: "1", 2: "2", 5: "3", 10: "4"}

var ui: GameUi

var _town_btn: Button
var _town_menu: PopupMenu
var _tier_icon: TextureRect
var _tier_text: Label
var _tier_bar: ProgressBar
var _research_btn: Button
var _town_box: HBoxContainer
var _chips: Dictionary = {}       ## key -> {panel, value, caption}
var _date: Label
var _clock: Label
var _clock_icon: TextureRect
var _speed_btns: Dictionary = {}  ## speed -> Button
var _lock_btn: Button
var _skip_btn: Button
var _hooked_game: Node = null
var _ai_chip: PanelContainer
var _ai_label: Label
var _ai_icon: TextureRect
var _players: HBoxContainer
var _players_chip: PanelContainer
var _faith_bar: ProgressBar
var _last_speed := 1
var _compact := false


func _ready() -> void:
	name = "HudTop"
	theme_type_variation = "HudBar"
	set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	offset_bottom = GameUiStyle.HUD_HEIGHT
	mouse_filter = Control.MOUSE_FILTER_STOP
	var row := GameUiStyle.hbox(6)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	add_child(row)
	_build_town(row)
	row.add_child(_vsep())
	for spec: Array in [
		["people", "people", "Villagers"], ["beds", "bed", "Beds"], ["food", "food", "Food"],
		["wood", "wood", "Wood"], ["stone", "stone", "Stone"], ["tools", "tools", "Tools"],
		["goods", "goods", "Goods"], ["bricks", "bricks", "Bricks"], ["steel", "steel", "Steel"], ["concrete", "concrete", "Concrete"],
		["coins", "coins", "Coins"], ["faith", "faith", "Faith"], ["happiness", "smile", "Happiness"],
		["attract", "star", "Appeal"],
	]:
		row.add_child(_chip(spec[0], spec[1], tr(spec[2])))
	row.add_child(GameUiStyle.spacer())
	_build_clock(row)
	row.add_child(_vsep())
	_build_speed(row)
	row.add_child(_vsep())
	_build_status(row)


func _vsep() -> VSeparator:
	var s := VSeparator.new()
	s.add_theme_stylebox_override("separator", GameUiStyle.flat(Color(1, 0.85, 0.6, 0.16), Color(0, 0, 0, 0), 0, 0, Vector4(1, 6, 1, 6)))
	s.add_theme_constant_override("separation", 10)
	return s


func _icon(tex: Texture2D, size: int = 26) -> TextureRect:
	var r := TextureRect.new()
	r.texture = tex
	r.custom_minimum_size = Vector2(size, size)
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


func _build_town(row: HBoxContainer) -> void:
	var box := GameUiStyle.hbox(8)
	_tier_icon = _icon(UiIcons.glyph("crown", 64), 34)
	box.add_child(_tier_icon)
	var v := GameUiStyle.vbox(-2)
	_town_btn = GameUiStyle.button("", "HudButton", _open_town_menu, tr("Your towns ( [ and ] switch, Home jumps there)"))
	_town_btn.add_theme_font_override("font", GameUiStyle.font("display"))
	_town_btn.add_theme_font_size_override("font_size", 22)
	_town_btn.add_theme_color_override("font_color", GameUiStyle.GOLD_BRIGHT)
	_town_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_town_btn.add_theme_stylebox_override("normal", GameUiStyle.empty(Vector4(2, 0, 6, 0)))
	_town_btn.add_theme_stylebox_override("hover", GameUiStyle.flat(Color(1, 0.85, 0.55, 0.12), Color(0, 0, 0, 0), 0, 6, Vector4(2, 0, 6, 0)))
	_town_btn.add_theme_stylebox_override("pressed", GameUiStyle.flat(Color(1, 0.85, 0.55, 0.2), Color(0, 0, 0, 0), 0, 6, Vector4(2, 0, 6, 0)))
	v.add_child(_town_btn)
	var tier_row := GameUiStyle.hbox(6)
	_tier_text = GameUiStyle.label("", "HudCaption")
	tier_row.add_child(_tier_text)
	_tier_bar = GameUiStyle.need_bar(0.0, 6, GameUiStyle.GOLD)
	_tier_bar.custom_minimum_size = Vector2(70, 6)
	_tier_bar.add_theme_stylebox_override("background", GameUiStyle.flat(Color(1, 1, 1, 0.12), Color(0, 0, 0, 0), 0, 3, Vector4.ZERO))
	tier_row.add_child(_tier_bar)
	_research_btn = GameUiStyle.button("", "GhostButton", func() -> void: ui.toggle_research(), tr("Research (T)"))
	_research_btn.icon = UiIcons.icon("research", 32)
	_research_btn.add_theme_constant_override("icon_max_width", 16)
	_research_btn.add_theme_font_size_override("font_size", GameUiStyle.FONT_MIN)
	tier_row.add_child(_research_btn)
	v.add_child(tier_row)
	box.add_child(v)
	box.mouse_filter = Control.MOUSE_FILTER_PASS
	_town_box = box
	box.tooltip_text = ""
	row.add_child(box)
	_town_menu = PopupMenu.new()
	_town_menu.id_pressed.connect(func(id: int) -> void:
		ui.set_town(id)
		var t := ui.town()
		if t != null:
			ui.focus_tile(Vector2(t.center)))
	add_child(_town_menu)


func _chip(key: String, glyph: String, caption: String) -> PanelContainer:
	var p := PanelContainer.new()
	p.theme_type_variation = "HudChip"
	p.mouse_filter = Control.MOUSE_FILTER_STOP
	var h := GameUiStyle.hbox(6)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tex: Texture2D = UiIcons.icon(glyph, 52) if glyph in ["food", "wood", "stone", "tools", "goods", "bricks", "steel", "concrete", "coins", "faith"] else UiIcons.glyph(glyph, 52)
	h.add_child(_icon(tex, 26))
	var v := GameUiStyle.vbox(-4)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var value := GameUiStyle.label("0", "HudValue")
	value.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var cap := GameUiStyle.label(caption, "HudCaption")
	cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(value)
	if key == "faith":
		# Pool against the soft cap (faith_and_goals.md §1b).
		_faith_bar = GameUiStyle.need_bar(0.0, 4, GameUiStyle.GOLD)
		_faith_bar.name = "FaithBar"
		_faith_bar.custom_minimum_size = Vector2(64, 4)
		_faith_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_faith_bar.add_theme_stylebox_override("background", GameUiStyle.flat(Color(1, 1, 1, 0.12), Color(0, 0, 0, 0), 0, 2, Vector4.ZERO))
		v.add_child(_faith_bar)
	v.add_child(cap)
	h.add_child(v)
	p.add_child(h)
	_chips[key] = {"panel": p, "value": value, "caption": cap}
	p.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and (e as InputEventMouseButton).pressed and (e as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			_chip_clicked(key))
	return p


func _build_clock(row: HBoxContainer) -> void:
	var p := PanelContainer.new()
	p.theme_type_variation = "HudChip"
	var h := GameUiStyle.hbox(8)
	_clock_icon = _icon(UiIcons.glyph("sun", 52), 26)
	h.add_child(_clock_icon)
	var v := GameUiStyle.vbox(-4)
	_clock = GameUiStyle.label("06:00", "HudValue")
	_date = GameUiStyle.label("", "HudCaption")
	v.add_child(_clock)
	v.add_child(_date)
	h.add_child(v)
	p.add_child(h)
	p.tooltip_text = tr("One game day passes in about 5 minutes at normal speed. A year has 6 days.")
	row.add_child(p)


func _build_speed(row: HBoxContainer) -> void:
	var group := ButtonGroup.new()
	var h := GameUiStyle.hbox(3)
	var keys := SPEED_KEYS
	for s in GameScript.SPEEDS:
		var b := Button.new()
		b.theme_type_variation = "HudToggle"
		b.toggle_mode = true
		b.button_group = group
		b.focus_mode = Control.FOCUS_NONE
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		if s == 0:
			b.icon = UiIcons.glyph("pause", 32)
			b.expand_icon = false
			b.add_theme_constant_override("icon_max_width", 18)
			b.tooltip_text = tr("Pause (%s)") % keys[s]
		else:
			b.text = "%d×" % s
			b.tooltip_text = tr("Speed %d× (%s)") % [s, keys[s]]
		b.custom_minimum_size = Vector2(44, 34)
		b.pressed.connect(set_speed.bind(s))
		_speed_btns[s] = b
		h.add_child(b)
	_lock_btn = _speed_tool("unlock", tr("Lock speed: keep this speed even when something happens"))
	_lock_btn.toggle_mode = true
	_lock_btn.pressed.connect(toggle_lock)
	h.add_child(_lock_btn)
	_skip_btn = _speed_tool("moon", tr("Skip to morning (N): fast-forward to 07:00"))
	_skip_btn.toggle_mode = true
	_skip_btn.pressed.connect(skip_to_morning)
	h.add_child(_skip_btn)
	row.add_child(h)


func _speed_tool(glyph: String, tip: String) -> Button:
	var b := Button.new()
	b.theme_type_variation = "HudToggle"
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.icon = UiIcons.glyph(glyph, 32)
	b.expand_icon = false
	b.add_theme_constant_override("icon_max_width", 20)
	b.tooltip_text = tip
	b.custom_minimum_size = Vector2(40, 34)
	return b


func _build_status(row: HBoxContainer) -> void:
	_ai_chip = PanelContainer.new()
	_ai_chip.theme_type_variation = "HudChip"
	var h := GameUiStyle.hbox(6)
	_ai_icon = _icon(UiIcons.glyph("ai", 48), 22)
	h.add_child(_ai_icon)
	_ai_label = GameUiStyle.label(tr("AI"), "HudCaption")
	h.add_child(_ai_label)
	_ai_chip.add_child(h)
	row.add_child(_ai_chip)
	_players_chip = PanelContainer.new()
	_players_chip.theme_type_variation = "HudChip"
	_players = GameUiStyle.hbox(4)
	_players_chip.add_child(_players)
	_players_chip.visible = false
	row.add_child(_players_chip)
	var help := Button.new()
	help.theme_type_variation = "HudButton"
	help.icon = UiIcons.glyph("help", 40)
	help.add_theme_constant_override("icon_max_width", 24)
	help.tooltip_text = tr("Keys and help (F1)")
	help.focus_mode = Control.FOCUS_NONE
	help.pressed.connect(func() -> void: ui.help.visible = not ui.help.visible)
	row.add_child(help)
	var menu := Button.new()
	menu.theme_type_variation = "HudButton"
	menu.icon = UiIcons.glyph("menu", 40)
	menu.add_theme_constant_override("icon_max_width", 24)
	menu.tooltip_text = tr("Menu (Esc)")
	menu.focus_mode = Control.FOCUS_NONE
	menu.pressed.connect(func() -> void: ui.menu_requested.emit())
	row.add_child(menu)


# --- behaviour ------------------------------------------------------------------------

func set_speed(s: int) -> void:
	if ui == null or ui.game == null:
		return
	if ui.is_client():
		ui.toast(tr("Only the host can change the speed"), "info")
		_sync_speed()
		return
	if s > 0:
		_last_speed = s
	# A speed above 0 also starts a world that waits for players.
	ui.game.call("set_speed", s, ui.player_id())
	_sync_speed()


## Lock speed (host): no auto slow-down while locked.
func toggle_lock() -> void:
	if ui == null or ui.game == null:
		return
	if ui.is_client():
		ui.toast(tr("Only the host can change the speed"), "info")
	elif ui.game.has_method("set_speed_lock"):
		var on := not bool(ui.game.get("speed_locked"))
		ui.game.call("set_speed_lock", on)
		ui.toast(tr("Speed locked: it stays when something happens") if on else tr("Speed unlocked: events slow the game down"), "info")
	_sync_speed()


## Skip to morning (host, key N); pressed again while skipping it stops.
func skip_to_morning() -> void:
	if ui == null or ui.game == null:
		return
	if ui.is_client():
		ui.toast(tr("Only the host can change the speed"), "info")
	elif bool(ui.game.get("skipping")):
		ui.game.call("cancel_skip")
	elif ui.game.has_method("skip_to_morning"):
		var r: Dictionary = ui.game.call("skip_to_morning")
		if not bool(r.get("ok", false)):
			ui.toast(tr(str(r.get("reason", ""))), "info")
	_sync_speed()


func _hook_game() -> void:
	if ui == null or ui.game == null or _hooked_game == ui.game:
		return
	_hooked_game = ui.game
	if ui.game.has_signal("slowed_down"):
		ui.game.connect("slowed_down", _on_slowed_down)
	if ui.game.has_signal("skip_changed"):
		ui.game.connect("skip_changed", func(_on: bool) -> void: _sync_speed())


func _on_slowed_down(text: String) -> void:
	if ui != null and not text.is_empty():
		ui.toast(tr(text), "info", "slowed_down")
	_sync_speed()


func toggle_pause() -> void:
	if ui == null or ui.game == null:
		return
	var cur := int(ui.game.get("speed"))
	set_speed(_last_speed if cur == 0 else 0)


func _sync_speed() -> void:
	var cur := int(ui.game.get("speed")) if ui != null and ui.game != null else 1
	var waiting := ui != null and ui.game != null and "waiting" in ui.game and bool(ui.game.get("waiting"))
	if waiting:
		cur = 0
	var client := ui != null and ui.is_client()
	var keys := SPEED_KEYS
	_hook_game()
	var skipping := ui != null and ui.game != null and "skipping" in ui.game and bool(ui.game.get("skipping"))
	for s in _speed_btns:
		var b: Button = _speed_btns[s]
		b.set_pressed_no_signal(s == cur)
		b.disabled = client
		if client:
			b.tooltip_text = tr("Only the host can change the speed")
		elif s == 0:
			b.tooltip_text = tr("Pause (%s)") % keys[s]
		else:
			b.tooltip_text = (tr("Start the world at %d× (%s)") if waiting else tr("Speed %d× (%s)")) % [s, keys[s]]
	if _lock_btn != null:
		var locked := ui != null and ui.game != null and "speed_locked" in ui.game and bool(ui.game.get("speed_locked"))
		_lock_btn.set_pressed_no_signal(locked)
		_lock_btn.icon = UiIcons.glyph("lock" if locked else "unlock", 32)
		_lock_btn.disabled = client
		_lock_btn.tooltip_text = tr("Only the host can change the speed") if client \
			else tr("Lock speed: keep this speed even when something happens")
	if _skip_btn != null:
		_skip_btn.set_pressed_no_signal(skipping)
		var why := ""
		if client:
			why = tr("Only the host can change the speed")
		elif not skipping and ui != null and ui.game != null and ui.game.has_method("can_skip"):
			var c: Dictionary = ui.game.call("can_skip")
			if not bool(c.get("ok", false)):
				why = tr(str(c.get("reason", "")))
		_skip_btn.disabled = not why.is_empty()
		_skip_btn.tooltip_text = why if not why.is_empty() else (tr("Skipping to morning… (N stops)") if skipping
			else tr("Skip to morning (N): fast-forward to 07:00"))
	if skipping and _date != null:
		_date.text = tr("Skipping to morning…")


func _open_town_menu() -> void:
	var w := ui.world()
	if w == null:
		return
	_town_menu.clear()
	for tid in GameUiData.town_ids(w):
		var t: Town = w.towns[tid]
		var who := ""
		if w.players.size() > 1 or w.mode != "solo":
			who = "  ·  " + ui.player_name(t.founder_player) if t.founder_player != 0 else ""
			if t.founder_player != 0 and not _is_connected(t.founder_player):
				who += " (%s)" % tr("away")
		_town_menu.add_icon_item(UiIcons.glyph("crown", 24), "%s  (%s, %d)%s" % [t.name, GameUiData.tier_name(t.tier), t.population, who], tid)
	_town_menu.reset_size()
	_town_menu.position = Vector2i(_town_btn.get_screen_position() + Vector2(0, (_town_btn.size.y + 4) * ui.scale.y))
	_town_menu.content_scale_factor = ui.scale.x
	_town_menu.popup()


## False when the Session knows the player and they are not connected.
func _is_connected(pid: int) -> bool:
	var sess := ui.session
	if sess == null or not ("players" in sess):
		return true
	var ps: Dictionary = sess.get("players")
	return not ps.has(pid) or bool((ps[pid] as Dictionary).get("connected", true)) or pid == ui.player_id()


func _chip_clicked(key: String) -> void:
	match key:
		"people", "beds", "happiness":
			ui.toggle_register(0)
		"faith":
			ui.powers.toggle()
		"coins":
			ui.select("town", ui.town_id)   # treasury, ledger, trader
		"attract":
			ui.goals_panel.set_collapsed(false)
		"food", "wood", "stone", "tools", "goods", "bricks", "steel", "concrete":
			ui.toggle_goods(key)   # where it comes from and goes (ui.md §11d)


func _set_chip(key: String, value: String, tip: String, level: int = 0) -> void:
	var c: Dictionary = _chips[key]
	(c["value"] as Label).text = value
	var p: PanelContainer = c["panel"]
	p.tooltip_text = tip
	p.theme_type_variation = ["HudChip", "HudChipWarn", "HudChipAlert"][clampi(level, 0, 2)]
	(c["caption"] as Label).visible = not _compact


func refresh() -> void:
	var w := ui.world() if ui != null else null
	if w == null:
		return
	_compact = ui.view_size().x < 1680.0
	var t := ui.town()
	var s := ui.summary()
	# Town and tier.
	if t != null:
		_town_btn.text = t.name + ("  ▾" if w.towns.size() > 1 else "")
		var checks := GameUiData.tier_checklist(w, t, s)
		var prog := GameUiData.tier_progress(checks)
		if SimProgress.at_top(t):
			_tier_text.text = GameUiData.tier_name(t.tier)
			_tier_bar.visible = false
		else:
			_tier_text.text = tr("%s · %d%% to %s") % [GameUiData.tier_name(t.tier), int(prog * 100.0), GameUiData.tier_name(t.tier + 1)]
			_tier_bar.visible = true
			_tier_bar.value = prog * 100.0
		var tip := tr("%s, a %s") % [t.name, GameUiData.tier_name(t.tier).to_lower()]
		var blessed := GameUiData.blessing_left(w, t)
		if blessed > 0:
			_tier_text.text += " · " + tr("Blessed")
			tip += "\n" + tr("Blessed season: %s") % GameUiData.time_left_text(blessed)
		if not checks.is_empty():
			tip += "\n" + tr("Next: %s") % GameUiData.tier_name(t.tier + 1)
			for c in checks:
				tip += "\n  %s %s  (%s)" % ["✓" if bool(c["done"]) else "·", str(c["label"]), str(c["value"])]
		_town_box.tooltip_text = tip
		_tier_icon.modulate = Color(0.8, 0.7, 0.6).lerp(Color(1.0, 0.85, 0.4), float(t.tier) / float(SimProgress.stage_count() - 1))
		var r := SimProgress.research(t)
		var cur := str(r.get("current", ""))
		if cur.is_empty():
			_research_btn.text = "!" if not SimProgress.required_techs(t.tier).is_empty() else ""
			_research_btn.tooltip_text = tr("Research (T): nothing is being researched")
		else:
			var cost := float(SimProgress.tech(cur).get("cost", 1))
			var pct := int(100.0 * float((r.get("progress", {}) as Dictionary).get(cur, 0.0)) / maxf(1.0, cost))
			_research_btn.text = "%d%%" % pct
			_research_btn.tooltip_text = tr("Research (T): %s, %d%%") % [tr(str(SimProgress.tech(cur).get("name", cur))), pct]
	# Chips.
	var people := int(s["people"])
	var tenants := SimTenants.total(w, t) if t != null else 0
	var ptip := tr("%d villagers in %d households\n%d children, %d elders\n%d work, %d without a job\nClick: village register (P)") % \
		[people, int(s["households"]), int(s["children"]), int(s["elders"]), int(s["workers"]), int(s["unemployed"])]
	if tenants > 0:
		# One number on the chip (0.3.1 playtest: "303+684" was a puzzle to
		# players); the split stays in the tooltip.
		ptip = tr("%d residents") % (people + tenants) + "\n" + ptip + "\n" \
			+ tr("%d tenants in dense homes (not in the register)") % tenants
	_set_chip("people", str(people + tenants), ptip)
	var homeless := int(s["homeless"])
	_set_chip("beds", "%d / %d" % [int(s["housed"]), int(s["beds"])],
		tr("%d of %d beds taken, %d free\n%d villagers sleep outside") % [int(s["housed"]), int(s["beds"]), int(s["free_beds"]), homeless],
		2 if homeless > 2 else (1 if homeless > 0 else 0))
	var flows := SimFlows.summary(t) if t != null else {}
	var fd := float(s["food_days"])
	_set_chip("food", tr("%s d") % ("%.1f" % fd if fd < 10.0 else str(int(fd))),
		tr("%d food in the stores\nEnough for %.1f days at today's appetite\nBelow 2 days people start to go hungry") % [int(s["food"]), fd]
			+ flow_line(flows, "food"),
		2 if fd < 1.0 else (1 if fd < 2.0 else 0))
	# Later materials appear with the stage that brings them (or any stock):
	# 0.3.0 playtest: steel and concrete had no chip at all.
	var from := {"goods": Town.Tier.MARKET_TOWN, "bricks": Town.Tier.TOWN, "steel": Town.Tier.INDUSTRIAL_CITY, "concrete": Town.Tier.METROPOLIS}
	for g in from:
		var shown := t != null and (int(s.get(g, 0)) > 0 or _site_need(w, t, g) > 0 or t.tier >= int(from[g]))
		(_chips[g]["panel"] as Control).visible = shown
	for g in ["wood", "stone", "tools", "goods", "bricks", "steel", "concrete"]:
		var v := int(s.get(g, 0))
		var need := _site_need(w, t, g)
		var tip := tr("%d %s in the stores") % [v, tr(g)]
		if need > 0:
			tip += "\n" + tr("Building sites still need %d") % need
		_set_chip(g, str(v), tip + flow_line(flows, g), 1 if need > v else 0)
	_set_chip("coins", str(int(s["coins"])), tr("Town treasury: %d coins\nWages, rent and trade flow through it") % int(s["coins"]))
	refresh_faith(s)
	var hp := float(s["happiness"])
	_set_chip("happiness", str(int(hp)), tr("Average happiness %d / 100\nOpen the register to see who is unhappy and why") % int(hp),
		2 if hp < 25.0 else (1 if hp < 40.0 else 0))
	var atip := tr("Appeal %d / 100: how much settlers want to come.") % int(s["attractiveness"])
	var terms: Variant = GameUiData.field(t, "attractiveness_terms")
	if terms is Array and not (terms as Array).is_empty():
		for term in terms:
			if term is Dictionary:
				var v := float((term as Dictionary).get("value", 0.0))
				atip += "\n  %s%d  %s" % ["+" if v >= 0 else "", int(round(v)), tr(str((term as Dictionary).get("label", "")))]
	else:
		atip += "\n" + tr("Raised by free beds, open jobs, food, happiness, services and beauty.")
	_set_chip("attract", str(int(s["attractiveness"])), atip)
	# Clock.
	_clock.text = GameUiData.clock_text(w.tick)
	_date.text = GameUiData.date_text(w.tick)
	var part := GameUiData.day_part(w.tick)
	_clock_icon.texture = UiIcons.glyph("sun" if part == "day" or part == "dawn" else "star", 52)
	_clock_icon.modulate = Color(1, 1, 1) if part == "day" else (Color(1, 0.8, 0.6) if part != "night" else Color(0.7, 0.8, 1.0))
	_sync_speed()
	_refresh_ai()
	_refresh_players()


## Faith chip: "420 / 950", a bar against the soft cap, income as caption.
func refresh_faith(s: Dictionary) -> void:
	var faith := float(s["faith"])
	var inc := float(s["faith_income"])
	var cap := float(s.get("faith_cap", 0.0))
	var level := GameUiData.faith_level(faith, cap)
	_set_chip("faith", GameUiData.faith_text(faith, cap), GameUiData.faith_tooltip(faith, cap, inc), 1 if level >= 2 else 0)
	var caption: Label = _chips["faith"]["caption"]
	caption.text = tr("Faith +%d/day") % int(round(inc)) if inc >= 0.0 else tr("Faith")
	_faith_bar.visible = cap > 0.0
	_faith_bar.value = clampf(faith / cap, 0.0, 1.0) * 100.0 if cap > 0.0 else 0.0
	GameUiStyle.set_bar_color(_faith_bar, GameUiStyle.faith_color(level))


## The tooltip lines of a material chip from the goods record:
## "−12 a day (made 30, used 42)" and the click hint.
static func flow_line(flows: Dictionary, good: String) -> String:
	var line := ""
	var g: Dictionary = (flows.get("goods", {}) as Dictionary).get(good, {})
	if not g.is_empty():
		line += "\n" + TranslationServer.translate("%s a day (made %s, used %s)") % [GoodsWindow.signed_text(float(g["net"])),
			GoodsWindow.amount_text(float(g["made"])), GoodsWindow.amount_text(float(g["used"]))]
	return line + "\n" + TranslationServer.translate("Click: where it comes from and goes (I)")


## Text and tooltip of chip `id` (tests).
func chip(id: String) -> Dictionary:
	var c: Dictionary = _chips.get(id, {})
	if c.is_empty():
		return {}
	return {"text": (c["value"] as Label).text, "tip": (c["panel"] as PanelContainer).tooltip_text}


## The faith chip's text, caption, tooltip, bar and style (tests).
func faith_chip() -> Dictionary:
	var c: Dictionary = _chips["faith"]
	return {"text": (c["value"] as Label).text, "caption": (c["caption"] as Label).text,
		"tip": (c["panel"] as PanelContainer).tooltip_text, "bar": _faith_bar.value, "bar_visible": _faith_bar.visible,
		"style": str((c["panel"] as PanelContainer).theme_type_variation)}


func _site_need(w: World, t: Town, good: String) -> int:
	if t == null:
		return 0
	var n := 0
	for sid in SimTowns.index(w, t.id)["sites"]:
		n += maxi(0, SimConstruction.missing(w.structures[sid], good))
	return n


func _refresh_ai() -> void:
	var ai := ui.ai
	if ai == null or not ai.has_method("status"):
		_ai_label.text = tr("AI off")
		_ai_chip.tooltip_text = tr("No AI: villagers answer from simple templates.")
		_ai_icon.modulate = Color(1, 1, 1, 0.45)
		return
	var st: Dictionary = ai.call("status")
	var txt := tr("AI ready")
	var tip := ""
	var col := Color.WHITE
	if str(st.get("role", "")) == "client":
		txt = tr("AI on host")
		tip = tr("The host's AI answers chats.")
	elif not bool(st.get("enabled", false)):
		txt = tr("AI off")
		tip = tr("AI is turned off in the settings. Villagers answer from templates.")
		col = Color(1, 1, 1, 0.45)
	elif st.get("reachable") == false or not bool(st.get("healthy", true)):
		txt = tr("AI offline")
		tip = tr("The model server does not answer. Villagers answer from templates meanwhile.")
		col = Color(1.0, 0.7, 0.6)
	elif st.get("in_flight_purpose") != null:
		txt = tr("AI thinking")
		col = Color(1.0, 0.95, 0.7)
		tip = tr("Working on: %s") % str(st["in_flight_purpose"])
	else:
		tip = tr("Model: %s") % str(st.get("model", ""))
	if int(st.get("queue_depth", 0)) > 0:
		tip += "\n" + tr("%d requests waiting") % int(st["queue_depth"])
	_ai_label.text = txt
	_ai_chip.tooltip_text = tip
	_ai_icon.modulate = col


func _refresh_players() -> void:
	var sess := ui.session
	if sess == null or not ("players" in sess):
		_players_chip.visible = false
		return
	var players: Dictionary = sess.get("players")
	var online := ui.net != null and ui.net.has_method("is_online") and bool(ui.net.call("is_online"))
	if players.size() < 2 and not online:
		_players_chip.visible = false
		return
	_players_chip.visible = true
	GameUiStyle.clear(_players)
	var tip := tr("Gods in this world:")
	for pid in World.sorted_ids(players):
		var info: Dictionary = players[pid]
		var dot := ColorRect.new()
		dot.custom_minimum_size = Vector2(14, 14)
		dot.color = info.get("color", GameUiStyle.GOLD) if info.get("color") is Color else ui.player_color(int(pid))
		if not bool(info.get("connected", true)):
			dot.color.a = 0.35
		dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_players.add_child(dot)
		tip += "\n  %s (%s)%s" % [str(info.get("name", "?")), tr(str(info.get("role", ""))), "" if bool(info.get("connected", true)) else " · " + tr("away")]
	var count := GameUiStyle.label(str(players.size()), "HudCaption")
	_players.add_child(count)
	_players_chip.tooltip_text = tip
