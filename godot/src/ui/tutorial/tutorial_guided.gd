class_name TutorialGuided
extends PanelContainer
## The guided tutorial in the tutorial valley (tutorial.md §1.4, §1.5): the
## instruction panel at the top right (it steps aside for the Miracles panel
## and the big windows; a spacer keeps the right column below it), plus the logic
## that runs a chapter: checks against the world and HUD, highlights and
## world markers (TutorialOverlay), pausing while explaining, gated build
## categories, "Show me", Back / Skip step / Skip chapter / Exit, the end card.

signal ended

const REFRESH := 0.25

const WIDTH := 352.0

var ui: GameUi
var overlay: TutorialOverlay
## Holds the panel's room at the top of the HUD's right column.
var spacer: Control
var director := TutorialDirector.new()

var _base: Dictionary = {}
var _step_time := 0.0
## Panel height for column_crowded (tests; <= 0: the laid-out height).
var height_override := -1.0
var _evening_to := -1               ## fast-forward target tick ("evening" pre), -1: none
var _acc := 0.0
var _commands: Array[String] = []
var _spot: Dictionary = {}           ## marker spot of the current step {tile: Vector2i, size: Vector2i}
var _completing := -1.0             ## > 0: the check passed, advance when it runs out
var _input_was := true
var _gated: Array[String] = []       ## build categories disabled by this step
var _mode := "step"                  ## step | end | confirm_exit
var _shown_hint := false
var _want_speed := -1               ## the step's speed (-1: the player's choice)

var _chapter_lbl: Label
var _counter: Label
var _title: Label
var _text: Label
var _hint: Label
var _bar_row: HBoxContainer
var _bar: ProgressBar
var _value: Label
var _done_lbl: Label
var _main_row: HBoxContainer
var _extra_row: HBoxContainer
var back_button: Button
var skip_button: Button
var continue_button: Button
var show_button: Button
var guide_button: Button
var skip_chapter_button: Button
var exit_button: Button
## End card / exit confirmation buttons (rebuilt per mode).
var action_buttons: Dictionary = {}
var _actions: VBoxContainer


func _ready() -> void:
	name = "TutorialGuided"
	theme_type_variation = "GameCard"
	custom_minimum_size = Vector2(WIDTH, 0)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var m := MarginContainer.new()
	for side in ["left", "right"]:
		m.add_theme_constant_override("margin_" + side, 16)
	m.add_theme_constant_override("margin_top", 10)
	m.add_theme_constant_override("margin_bottom", 6)
	add_child(m)
	var v := GameUiStyle.vbox(6)
	m.add_child(v)
	var head := GameUiStyle.hbox(8)
	var icon := TextureRect.new()
	icon.texture = UiIcons.glyph("scroll", 48)
	icon.custom_minimum_size = Vector2(22, 22)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	head.add_child(icon)
	_chapter_lbl = GameUiStyle.label("", "Hint", true)
	_chapter_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_chapter_lbl)
	_counter = GameUiStyle.label("", "Hint")
	head.add_child(_counter)
	v.add_child(head)
	_title = GameUiStyle.label("", "CardTitle", true)
	v.add_child(_title)
	_text = GameUiStyle.label("", "Small", true)
	v.add_child(_text)
	_hint = GameUiStyle.label("", "Small", true)
	_hint.add_theme_color_override("font_color", GameUiStyle.WOOD)
	_hint.visible = false
	v.add_child(_hint)
	_bar_row = GameUiStyle.hbox(8)
	_bar = GameUiStyle.need_bar(0.0, 8, GameUiStyle.GOLD)
	_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bar_row.add_child(_bar)
	_value = GameUiStyle.label("", "Hint")
	_bar_row.add_child(_value)
	v.add_child(_bar_row)
	_done_lbl = GameUiStyle.label(tr("Well done!"), "CardTitle")
	_done_lbl.add_theme_color_override("font_color", GameUiStyle.LEAF)
	_done_lbl.visible = false
	v.add_child(_done_lbl)
	_main_row = GameUiStyle.hbox(6)
	_main_row.alignment = BoxContainer.ALIGNMENT_END
	back_button = GameUiStyle.button(tr("Back"), "GhostButton", go_back, tr("The previous step"))
	_main_row.add_child(back_button)
	_main_row.add_child(GameUiStyle.spacer())
	skip_button = GameUiStyle.button(tr("Skip step"), "SecondaryButton", skip_step, tr("Go on without doing this step"))
	_main_row.add_child(skip_button)
	show_button = GameUiStyle.button(tr("Show me"), "SecondaryButton", show_me, tr("Show me how"))
	_main_row.add_child(show_button)
	continue_button = GameUiStyle.button(tr("Continue"), "PrimaryButton", press_continue)
	_main_row.add_child(continue_button)
	v.add_child(_main_row)
	_actions = GameUiStyle.vbox(6)
	_actions.visible = false
	v.add_child(_actions)
	_extra_row = GameUiStyle.hbox(4)
	guide_button = GameUiStyle.button(tr("Guide"), "GhostButton", open_guide, tr("More about this in the Guide (F1)"))
	_extra_row.add_child(guide_button)
	_extra_row.add_child(GameUiStyle.spacer())
	skip_chapter_button = GameUiStyle.button(tr("Skip chapter"), "GhostButton", skip_chapter, tr("Jump to the end of this chapter"))
	_extra_row.add_child(skip_chapter_button)
	exit_button = GameUiStyle.button(tr("Exit tutorial"), "GhostButton", ask_exit, tr("Leave the guided tutorial"))
	_extra_row.add_child(exit_button)
	for b: Button in [back_button, skip_button, show_button, continue_button, guide_button, skip_chapter_button, exit_button]:
		b.add_theme_font_size_override("font_size", GameUiStyle.FONT_SMALL)
	v.add_child(_extra_row)
	director.changed.connect(_on_changed)
	visible = false


# --- lifecycle -----------------------------------------------------------------------

## Starts (or continues with) a chapter in the running world.
func begin(chapter_id: String) -> bool:
	if ui == null or ui.world() == null or TutorialData.steps(chapter_id, features()).is_empty():
		return false
	var ch := TutorialData.chapter(chapter_id)
	var prep: Array = ch.get("prepare", [])
	if not prep.is_empty() and ui.game != null and bool(ui.game.get("simulating")):
		TutorialWorld.prepare(ui.world(), ui.player_id(), prep)
	TutorialSession.chapter = chapter_id
	_hook_commands(true)
	if ui.goals_panel != null:
		ui.goals_panel.set_collapsed(true)
	visible = true
	_mode = "step"
	# start() emits `changed`, which enters the first step.
	return director.start(chapter_id, features())


## Ends the guided mode (the world keeps running at 1x).
func stop() -> void:
	_evening_to = -1
	_lift_gates()
	if overlay != null:
		overlay.clear()
	_hook_commands(false)
	director.stop()
	visible = false
	if spacer != null:
		spacer.visible = false
	if ui != null and ui.world() != null:
		_set_speed(1)
		if ui.goals_panel != null:
			ui.goals_panel.set_collapsed(false)
	ended.emit()


func is_running() -> bool:
	return director.is_running()


## Features of SIM's speed controls (tutorial.md §1.6).
func features() -> Dictionary:
	var g: Object = ui.game if ui != null else null
	return {
		"game.auto_slow": g != null and g.has_signal("slowed_down"),
		"game.speed_locked": g != null and "speed_locked" in g,
		"game.skip_to_morning": g != null and g.has_method("skip_to_morning"),
	}


func _hook_commands(on: bool) -> void:
	if ui == null or ui.game == null or not ui.game.has_signal("command_applied"):
		return
	var connected := ui.game.is_connected("command_applied", _on_command)
	if on and not connected:
		ui.game.connect("command_applied", _on_command)
	elif not on and connected:
		ui.game.disconnect("command_applied", _on_command)


func _exit_tree() -> void:
	_hook_commands(false)


func _on_command(cmd: Dictionary, res: Dictionary) -> void:
	if bool(res.get("ok", false)):
		var type := str(cmd.get("type", ""))
		_commands.append(type)
		# Answer on a prayer casts its miracle with the prayer attached
		# (PowersPanel.answer_prayer): that answers it too.
		if type != "answer_petition" and int(cmd.get("petition", 0)) != 0:
			_commands.append("answer_petition")


# --- steps -----------------------------------------------------------------------------

func _on_changed() -> void:
	if not director.is_running():
		return
	if director.state == "end":
		_show_end()
	else:
		_mode = "step"
		_enter_step()


func _enter_step() -> void:
	var s := director.current()
	if s.is_empty():
		return
	_lift_gates()
	_step_time = 0.0
	_completing = -1.0
	_commands.clear()
	_spot = {}
	_shown_hint = false
	_evening_to = -1
	if not director.in_review():
		_pre(s.get("pre", {}))
	var ctx := context(_needs_save_info(s))
	_base = TutorialChecks.baseline(s.get("check", {}), ctx)
	var info := str(s.get("kind", "info")) == "info"
	_want_speed = int(s.get("speed", 0 if info else 1))
	if _want_speed >= 0:
		_set_speed(_want_speed)
	var allow: Array = s.get("allow", [])
	if not allow.is_empty() and not director.in_review():
		_gate(allow)
	if overlay != null:
		overlay.set_target(str(s.get("target", "")))
		var mk: Dictionary = s.get("marker", {})
		overlay.set_marker(_marker.bind(mk) if not mk.is_empty() else Callable())
	_draw_step()
	_acc = REFRESH


func _draw_step() -> void:
	var s := director.current()
	var ch := director.chapter()
	_actions.visible = false
	_main_row.visible = true
	_extra_row.visible = true
	_done_lbl.visible = false
	_chapter_lbl.text = tr("Chapter %d of %d · %s") % [director.chapter_number(), TutorialData.chapters().size(), tr(str(ch.get("title", "")))]
	_counter.text = tr("Step %d of %d") % [director.step_number(), director.step_count()]
	_title.text = tr(str(s.get("title", "")))
	_text.text = tr(str(s.get("text", "")))
	_hint.text = tr(str(s.get("hint", "")))
	_hint.visible = _shown_hint and _hint.text != ""
	var cont := director.needs_continue()
	continue_button.visible = cont
	continue_button.text = tr("Continue")
	skip_button.visible = not cont
	show_button.visible = false
	back_button.disabled = director.index == 0
	guide_button.visible = TutorialData.has_topic(str(s.get("guide", "")))
	_bar_row.visible = not cont and str((s.get("check", {}) as Dictionary).get("type", "")) in ["placed", "built", "roads", "camera_moved", "camera_turned", "camera_zoomed"]
	_bar.value = 0.0
	_value.text = ""
	skip_chapter_button.visible = true


func _process(delta: float) -> void:
	if not director.is_running() or ui == null or ui.world() == null:
		if spacer != null and spacer.visible:
			spacer.visible = false
		return
	place()
	# The step's speed holds at its start (entering the game sets 1x after
	# the HUD) and after a shell menu closes (the pause menu resumes at 1x).
	var back_from_menu := ui.input_enabled and not _input_was
	_input_was = ui.input_enabled
	if _mode != "step":
		return
	if _want_speed >= 0 and ui.input_enabled and (_step_time < 0.6 or back_from_menu):
		_set_speed(_want_speed)
	if _evening_to >= 0:
		run_to_evening(0.012)
	_step_time += delta
	_enforce_gates()
	if _completing > 0.0:
		_completing -= delta
		if _completing <= 0.0:
			_completing = -1.0
			director.complete_step()
		return
	_acc += delta
	if _acc < REFRESH:
		return
	_acc = 0.0
	var s := director.current()
	if s.is_empty() or director.needs_continue():
		return
	var after := float(TutorialData.panel_cfg().get("hint_after", 20.0))
	if not show_button.visible and _step_time >= after:
		show_button.visible = s.has("show") or s.has("hint")
		if not s.has("show"):
			_reveal_hint()
	var r := TutorialChecks.evaluate(s.get("check", {}), context(_needs_save_info(s)), _base)
	if _bar_row.visible:
		_bar.value = float(r.get("value", 0.0)) * 100.0
		_value.text = str(r.get("text", ""))
	if bool(r.get("done", false)):
		_step_done()


func _step_done() -> void:
	_done_lbl.visible = true
	_hint.visible = false
	show_button.visible = false
	GameUiStyle.sound("ui_confirm")
	var tw := create_tween()
	modulate = Color(1.25, 1.2, 0.95)
	tw.tween_property(self, "modulate", Color.WHITE, 0.6)
	_completing = float(TutorialData.panel_cfg().get("advance_delay", 1.0))


## Top right under the bar; left of the Miracles panel while it is open; at
## the top left while the register, world map or guide covers the right side,
## while the right column's cards would not fit below it, and where it would
## cover the middle of the view next to the Miracles panel (short screens,
## 1366x768 logical: QA at 1280x720, 150 %).
func place() -> void:
	var vs := ui.view_size()
	var top := float(GameUiStyle.HUD_HEIGHT) + 12.0
	var home := vs.x - 16.0 - WIDTH
	var x := home
	var wide := false
	reset_size()
	for win: Control in [ui.register, ui.world_map, ui.help]:
		if win != null and win.visible:
			wide = true
	if wide:
		x = 16.0
	elif ui.powers != null and ui.powers.visible and ui.powers.size.x > 0.0:
		x = minf(x, ui.powers.position.x - 12.0 - WIDTH)
		if x < vs.x * 0.5 and x + WIDTH > vs.x * 0.5:
			x = _left_slot()
	elif column_crowded():
		x = _left_slot()
	x = maxf(16.0, x)
	position = Vector2(x, top)
	if spacer != null:
		var keep := visible and is_equal_approx(x, home)
		spacer.visible = keep
		spacer.custom_minimum_size = Vector2(0, size.y if keep else 0.0)


## Left edge for the panel on the left: right of the inspector when one
## shows, unless that would cover the middle of the view (where markers and
## the camera's focus are; QA at 1366x768 logical: it hid the market's spot),
## then over the inspector's top at the left edge.
func _left_slot() -> float:
	var lx := 16.0
	if ui.inspector != null and ui.inspector.visible and ui.left_column != null:
		lx = maxf(lx, ui.left_column.get_global_rect().end.x / maxf(0.01, ui.scale.x) + 12.0)
		if lx + WIDTH > ui.view_size().x * 0.5 - 60.0:
			lx = 16.0
	return lx


## True when the right column's cards and panels would not fit below the
## panel's spacer (the column's room from its anchors, as EventCards.overflow).
func column_crowded() -> bool:
	var col := ui.right_column if ui != null else null
	if col == null or not is_inside_tree():
		return false
	var sep := float(col.get_theme_constant("separation"))
	var used := 0.0
	for c in col.get_children():
		if c != spacer and c is Control and (c as Control).visible:
			used += (c as Control).get_combined_minimum_size().y + sep
	var holder := col.get_parent() as Control
	var room := col.size.y
	if holder != null:
		room = holder.size.y * (col.anchor_bottom - col.anchor_top) + col.offset_bottom - col.offset_top
	var h := height_override if height_override > 0.0 else size.y
	return used + h + sep > room


## Only the save step reads the save's header (file IO).
static func _needs_save_info(s: Dictionary) -> bool:
	return str((s.get("check", {}) as Dictionary).get("type", "")) == "saved"


## The check context (TutorialChecks) from the world and the HUD.
func context(with_save: bool = false) -> Dictionary:
	var ctx := {"world": ui.world(), "town": ui.town(), "selection": ui.selection.duplicate(),
		"category": ui.build_bar.category if ui.build_bar != null else "",
		"overlay": ui.overlay_bar.current if ui.overlay_bar != null else "",
		"commands": _commands.duplicate()}
	var rig := ui.camera_rig()
	if rig != null and "target" in rig:
		ctx["cam"] = {"target": rig.get("target"), "yaw": float(rig.get("yaw")) if "yaw" in rig else 0.0,
			"distance": float(rig.get("distance")) if "distance" in rig else 0.0}
	ctx["panels"] = {"register": ui.register.visible, "register_tab": ui.register.tabs.current_tab if ui.register.tabs != null else -1,
		"powers": ui.powers.visible, "world_map": ui.world_map.visible, "help": ui.help.visible,
		"goals": ui.goals_panel.visible and not ui.goals_panel.collapsed, "inspector": ui.inspector.visible}
	var g: Object = ui.game
	if g != null:
		ctx["speed"] = int(g.get("speed"))
		ctx["speeds"] = speeds()
		ctx["speed_locked"] = bool(g.get("speed_locked")) if "speed_locked" in g else false
		var save := ShellApi.save()
		var name := str(g.get("world_name")) if "world_name" in g else ""
		if with_save and save != null and name != "" and save.has_method("world_info"):
			ctx["save_info"] = save.call("world_info", name)
	var app := TutorialLauncher.app_node()
	ctx["menu_open"] = app != null and app.has_method("top_screen") and app.call("top_screen") is PauseMenu
	return ctx


## Game.SPEEDS (SIM's list; fallback without it: [0, 1, 2, 5, 10]).
func speeds() -> Array:
	var g: Object = ui.game if ui != null else null
	if g != null and g.get_script() != null:
		var v: Variant = (g.get_script() as Script).get_script_constant_map().get("SPEEDS")
		if v is Array:
			return v
	return [0, 1, 2, 5, 10]


## Sets the speed through the top bar (keeps its buttons in step); a speed
## the game lacks becomes the nearest slower one.
func _set_speed(want: int) -> void:
	if ui == null or ui.game == null or ui.is_client():
		return
	var pick := 0
	for s in speeds():
		if int(s) <= want:
			pick = maxi(pick, int(s))
	if int(ui.game.get("speed")) == pick and not bool(ui.game.get("waiting")):
		return
	if ui.hud_top != null:
		ui.hud_top.set_speed(pick)
	else:
		ui.game.call("set_speed", pick)


# --- markers -------------------------------------------------------------------------

func _marker(mk: Dictionary) -> Dictionary:
	var w := ui.world()
	var t := ui.town()
	if w == null or t == null:
		return {}
	match str(mk.get("type", "")):
		"spot":
			if _spot.is_empty() or (_step_time > 0.0 and fmod(_step_time, 1.0) < 0.02 and not _spot_ok(mk)):
				_spot = find_spot(w, t, str(mk.get("building", "")))
			if _spot.is_empty():
				return {}
			return {"tile": Vector2(_spot["tile"]), "size": Vector2(_spot["size"]), "label": tr("Place it here")}
		"structure":
			var s := newest(w, t, str(mk.get("building", "")))
			if s == null:
				return {}
			return {"tile": Vector2(s.tile), "size": Vector2(s.footprint), "label": tr("Here")}
		"person":
			var p := first_villager(w, t)
			if p == null:
				return {}
			var f := float(ui.game.call("tick_fraction")) if ui.game != null and ui.game.has_method("tick_fraction") else 1.0
			return {"tile": p.prev_pos.lerp(p.pos, f), "size": Vector2.ONE, "label": tr("Click a villager")}
		"town":
			return {"tile": Vector2(t.center) - Vector2(1, 1), "size": Vector2(3, 3), "label": tr("Your town")}
	return {}


func _spot_ok(mk: Dictionary) -> bool:
	if _spot.is_empty():
		return false
	var r := SimCommands.check_placement(ui.world(), ui.town(), str(mk.get("building", "")), _spot["tile"], int(_spot["rotation"]))
	return bool(r.get("ok", false))


## A free valid spot near the town centre: {tile, size, rotation} or {}.
static func find_spot(w: World, t: Town, building: String) -> Dictionary:
	if building == "" or not SimCatalog.has_building(building):
		return {}
	var r := SimSetup.find_spot(w, t, building, t.center, 26)
	if not bool(r.get("ok", false)):
		return {}
	var fp := SimCatalog.footprint(SimCatalog.building(building), int(r["rotation"]))
	return {"tile": r["tile"], "size": fp, "rotation": int(r["rotation"])}


## The newest structure of a type in the town.
static func newest(w: World, t: Town, building: String) -> Structure:
	var best: Structure = null
	for sid in SimTowns.index(w, t.id)["all"]:
		var s: Structure = w.structures[sid]
		if s.type == building and (best == null or s.id > best.id):
			best = s
	return best


## The first resident who is outdoors (else any).
static func first_villager(w: World, t: Town) -> Person:
	var any: Person = null
	for pid in SimTowns.residents(w, t.id):
		var p: Person = w.people[pid]
		if not p.alive:
			continue
		if p.inside == 0 and p.stage >= Person.Stage.CHILD:
			return p
		if any == null:
			any = p
	return any


# --- gates ---------------------------------------------------------------------------

func _gate(allow: Array) -> void:
	var tabs: Variant = ui.build_bar.get("_tabs") if ui.build_bar != null else null
	if not (tabs is Dictionary):
		return
	for cat in tabs:
		var b: Button = tabs[cat]
		if not allow.has(cat) and not b.disabled:
			b.disabled = true
			_gated.append(str(cat))
	if not allow.has(ui.build_bar.category):
		ui.build_bar.set_category(str(allow[0]))


func _lift_gates() -> void:
	var tabs: Variant = ui.build_bar.get("_tabs") if ui != null and ui.build_bar != null else null
	if tabs is Dictionary:
		for cat in _gated:
			if (tabs as Dictionary).has(cat):
				((tabs as Dictionary)[cat] as Button).disabled = false
	_gated.clear()


## A placement tool of a category this lesson does not teach is cancelled.
func _enforce_gates() -> void:
	if _gated.is_empty() or ui.build_tool == null:
		return
	if ui.tool != "place" and ui.tool != "road":
		return
	var cat := str(SimCatalog.building(ui.build_tool.building).get("category", ""))
	if _gated.has(cat):
		ui.build_tool.cancel()
		ui.toast(tr("Not in this lesson: finish the step or skip it first"), "info")


# --- actions ---------------------------------------------------------------------------

func press_continue() -> void:
	if _mode == "step" and director.needs_continue():
		director.complete_step()


func skip_step() -> void:
	if _mode == "step":
		director.skip_step()


func go_back() -> void:
	if _mode == "confirm_exit":
		_mode = "step"
		if director.state == "end":
			_show_end()
		else:
			_draw_step()
		return
	director.back()


func skip_chapter() -> void:
	director.skip_chapter()


func open_guide() -> void:
	var topic := str(director.current().get("guide", ""))
	if ui.help is GuideWindow:
		(ui.help as GuideWindow).open_topic(topic)
	else:
		ui.help.visible = true


func _reveal_hint() -> void:
	_shown_hint = true
	_hint.visible = _hint.text != ""


## "Show me" (tutorial.md §1.4.4).
func show_me() -> void:
	var s := director.current()
	_reveal_hint()
	do_action(s.get("show", {}))


func do_action(a: Dictionary) -> void:
	if a.is_empty() or ui == null:
		return
	var arg: Variant = a.get("arg", "")
	var t := ui.town()
	var w := ui.world()
	var rig := ui.camera_rig()
	match str(a.get("do", "")):
		"category":
			ui.build_bar.set_category(str(arg))
		"pick":
			var id := str(arg)
			var cat := str(SimCatalog.building(id).get("category", ""))
			if ui.build_bar.collapsed:
				ui.build_bar.toggle_collapsed()
			ui.build_bar.set_category(cat)
			if not (ui.tool in ["place", "road"] and ui.build_tool.building == id):
				ui.build_tool.start_place(id)
			_focus_marker()
		"focus":
			_focus_marker()
		"focus_town":
			if t != null:
				ui.focus_tile(Vector2(t.center))
		"open":
			match str(arg):
				"register":
					if not ui.register.visible:
						ui.toggle_register(0)
				"register_households":
					ui.world_map.close()
					ui.register.open(1)
				"powers":
					if not ui.powers.visible:
						ui.powers.toggle()
				"overlay":
					ui.overlay_bar.set_overlay("water")
				"goals":
					ui.goals_panel.set_collapsed(false)
		"select_town":
			if t != null:
				ui.select("town", t.id)
		"select_person":
			var p := first_villager(w, t) if w != null and t != null else null
			if p != null:
				ui.select_person(p.id, true)
		"select_structure":
			var st := newest(w, t, str(arg)) if w != null and t != null else null
			if st != null:
				ui.select_structure(st.id, true)
		"prayers":
			if not ui.powers.visible:
				ui.powers.toggle()
			var tab: Variant = ui.powers.get("_tab_prayers")
			if tab is Button:
				(tab as Button).button_pressed = true
				(tab as Button).pressed.emit()
		"power":
			if not ui.powers.visible:
				ui.powers.toggle()
			var tab2: Variant = ui.powers.get("_tab_powers")
			if tab2 is Button:
				(tab2 as Button).button_pressed = true
				(tab2 as Button).pressed.emit()
			ui.powers.use(str(arg), false)   # show the map pick, even with someone selected
		"speed":
			if str(arg) == "fastest":
				_set_speed(TutorialChecks.fastest(speeds()))
			else:
				_set_speed(int(arg))
		"lock":
			if ui.hud_top != null and not bool(ui.game.get("speed_locked")):
				ui.hud_top.toggle_lock()
		"skip":
			if ui.hud_top != null:
				ui.hud_top.skip_to_morning()
		"camera_move":
			if rig != null and "target" in rig:
				rig.set("target", Vector3(rig.get("target")) + Vector3(0, 0, -24))
		"camera_turn":
			if rig != null and "yaw" in rig:
				rig.set("yaw", float(rig.get("yaw")) + 0.9)
		"camera_zoom":
			if rig != null and "distance" in rig:
				var d := float(rig.get("distance"))
				rig.set("distance", d - 20.0 if d > 50.0 else d + 20.0)


func _pre(a: Dictionary) -> void:
	if a.is_empty():
		return
	match str(a.get("do", "")):
		"camera_away":
			var rig := ui.camera_rig()
			var t := ui.town()
			if rig != null and "target" in rig and t != null:
				var c := Vector3((t.center.x + 0.5) * World.TILE_SIZE, 0, (t.center.y + 0.5) * World.TILE_SIZE)
				var tg: Vector3 = rig.get("target")
				if Vector2(tg.x - c.x, tg.z - c.z).length() < 40.0:
					rig.set("target", Vector3(c.x + 46.0, tg.y, c.z + 34.0))
		"category":
			ui.build_bar.set_category(str(a.get("arg", "homes")))
		"speed":
			_set_speed(int(a.get("arg", 1)))
		"evening":
			# Skip to morning works only at night (Game.can_skip): run the
			# world on to the evening, a slice per frame, paused meanwhile.
			var w := ui.world()
			_evening_to = TutorialWorld.evening_tick(w) if w != null and not ui.is_client() else -1
			if _evening_to >= 0:
				_set_speed(0)


## Advances the world towards `_evening_to` for at most `budget` seconds (all
## of it when budget <= 0), through Game.step_tick so the view and the event
## feed see every tick; then runs on at 1x.
func run_to_evening(budget: float) -> void:
	var w := ui.world() if ui != null else null
	if w == null or ui.game == null or not ui.game.has_method("step_tick"):
		_evening_to = -1
		return
	var t0 := Time.get_ticks_usec()
	while w.tick < _evening_to and (budget <= 0.0 or float(Time.get_ticks_usec() - t0) < budget * 1e6):
		ui.game.call("step_tick")
	if w.tick >= _evening_to:
		_evening_to = -1
		_set_speed(1)


func evening_pending() -> bool:
	return _evening_to >= 0


func _focus_marker() -> void:
	var mk: Dictionary = director.current().get("marker", {})
	if mk.is_empty():
		return
	var m := _marker(mk)
	if m.is_empty():
		return
	var tile: Vector2 = m["tile"]
	var sz: Vector2 = m["size"]
	ui.focus_tile(tile + sz * 0.5 - Vector2(0.5, 0.5))


# --- end of a chapter, exit -------------------------------------------------------------

func _show_end() -> void:
	_mode = "end"
	_lift_gates()
	if overlay != null:
		overlay.clear()
	_set_speed(0)
	tidy_up()
	var ch := director.chapter()
	var nxt := director.next_chapter_id()
	_chapter_lbl.text = tr("Chapter %d of %d · %s") % [director.chapter_number(), TutorialData.chapters().size(), tr(str(ch.get("title", "")))]
	_counter.text = ""
	_done_lbl.visible = false
	_bar_row.visible = false
	_hint.visible = false
	if director.skipped:
		_title.text = tr("Chapter skipped")
	elif nxt == "":
		_title.text = tr("You are ready")
	else:
		_title.text = tr("Chapter complete")
	if nxt == "":
		_text.text = tr("That was the whole tutorial. The valley is yours: build, watch them live, and press F1 whenever you want to look something up.")
	else:
		_text.text = tr(str(ch.get("summary", ""))) + "\n" + tr("Next: %s") % tr(str(TutorialData.chapter(nxt).get("title", "")))
	_main_row.visible = false
	_extra_row.visible = false
	_fill_actions([] if nxt == "" else [["next", tr("Next chapter"), "PrimaryButton"]],
			[["menu", tr("Tutorial menu"), "SecondaryButton"], ["keep", tr("Keep playing here"), "SecondaryButton"],
			["back", tr("Back"), "GhostButton"]])


func ask_exit() -> void:
	_mode = "confirm_exit"
	_title.text = tr("Leave the tutorial?")
	_text.text = tr("Keep playing this valley as a normal game, or go back to the main menu. Chapters you finished stay done.")
	_hint.visible = false
	_bar_row.visible = false
	_done_lbl.visible = false
	_main_row.visible = false
	_extra_row.visible = false
	_fill_actions([], [["keep", tr("Keep playing here"), "PrimaryButton"], ["main", tr("Main menu"), "SecondaryButton"],
			["back", tr("Stay in the tutorial"), "GhostButton"]])


func _fill_actions(first: Array, rest: Array) -> void:
	for c in _actions.get_children():
		c.queue_free()
	action_buttons.clear()
	for spec: Array in first + rest:
		var id := str(spec[0])
		var b := GameUiStyle.button(str(spec[1]), str(spec[2]), _action.bind(id))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		action_buttons[id] = b
		_actions.add_child(b)
	_actions.visible = true


func _action(id: String) -> void:
	var app := TutorialLauncher.app_node()
	match id:
		"next":
			var nxt := director.next_chapter_id()
			if nxt == "":
				return
			if director.next_continues_here():
				begin(nxt)
			elif app != null:
				_finish_quietly()
				TutorialLauncher.start(app, nxt)
		"menu":
			_finish_quietly()
			if app != null:
				TutorialLauncher.to_menu(app, true)
		"main":
			_finish_quietly()
			if app != null:
				TutorialLauncher.to_menu(app, false)
		"keep":
			stop()
			TutorialLauncher.keep_playing()
			ui.toast(tr("The valley is yours. Press F1 for the Guide."), "ok")
		"back":
			go_back()


## Closes what a chapter opened, so the next one starts clean.
func tidy_up() -> void:
	if ui == null:
		return
	if ui.tool != "":
		ui.build_tool.cancel()
	ui.powers.visible = false
	ui.register.close()
	ui.world_map.close()
	ui.help.visible = false
	if ui.overlay_bar.current != "":
		ui.overlay_bar.set_overlay("")
	ui.select("", 0)


func _finish_quietly() -> void:
	_lift_gates()
	if overlay != null:
		overlay.clear()
	_hook_commands(false)
	director.stop()
	visible = false
	if spacer != null:
		spacer.visible = false
