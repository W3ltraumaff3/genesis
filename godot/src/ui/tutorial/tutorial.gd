class_name TutorialCards
extends PanelContainer
## The first 20 minutes as goal cards (plan §3, tutorial.md §2): roofs,
## building, food, newcomers, prayers, the hamlet tier. Each card checks the
## world and moves on by itself, points at its control and marks a spot;
## Back, Skip step, Show me, and Skip tutorial (remembered in
## user://ui_game.cfg). Texts come from tutorial.json goal_cards.
##
## Also the tutorial layer's anchor in the HUD (GameUi builds this node and
## calls on_world_started / refresh): it adds the pointer overlay
## (TutorialOverlay), the contextual tips (TutorialTips) and, in the
## tutorial valley, the guided panel (TutorialGuided, tutorial.md §1).

const CFG := "user://ui_game.cfg"
## Tips the goal cards teach themselves while they run.
const COVERED_TIPS: Array[String] = ["first_homeless", "first_settlers", "first_prayer", "first_shortage", "first_site_waiting"]

var ui: GameUi
var step := -1
var active := false
var persist := true
var guided: TutorialGuided
var tips: TutorialTips
var overlay: TutorialOverlay
var _start_pop := 0
var _start_homes := 0
var _opened_powers := false
var _step_time := 0.0

var _counter: Label
var _title: Label
var _text: Label
var _bar: ProgressBar
var _value: Label
var _next: Button
var _back: Button
var _show_btn: Button
var _art: TextureRect


## The cards as [id, title, text, button text ("" = completes by itself)].
static func steps() -> Array:
	var out: Array = []
	for c in TutorialData.goal_cards():
		var d: Dictionary = c
		out.append([str(d.get("id", "")), str(d.get("title", "")), str(d.get("text", "")), str(d.get("button", ""))])
	return out


func _ready() -> void:
	name = "Tutorial"
	theme_type_variation = "GameCard"
	custom_minimum_size = Vector2(340, 0)
	visible = false
	var v := GameUiStyle.vbox(8)
	add_child(v)
	var art := Control.new()
	art.custom_minimum_size = Vector2(0, 8)
	v.add_child(art)
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 16)
	m.add_theme_constant_override("margin_right", 16)
	var inner := GameUiStyle.vbox(6)
	m.add_child(inner)
	v.add_child(m)
	var head := GameUiStyle.hbox(8)
	_art = TextureRect.new()
	_art.texture = UiIcons.glyph("flag", 48)
	_art.custom_minimum_size = Vector2(22, 22)
	_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	head.add_child(_art)
	_counter = GameUiStyle.label("", "Hint")
	head.add_child(_counter)
	head.add_child(GameUiStyle.spacer())
	head.add_child(GameUiStyle.button(tr("Skip tutorial"), "GhostButton", skip_all, tr("Hide the tutorial for good")))
	inner.add_child(head)
	_title = GameUiStyle.label("", "CardTitle", true)
	inner.add_child(_title)
	_text = GameUiStyle.label("", "Small", true)
	inner.add_child(_text)
	var row := GameUiStyle.hbox(8)
	_bar = GameUiStyle.need_bar(0.0, 8, GameUiStyle.GOLD)
	_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_bar)
	_value = GameUiStyle.label("", "Hint")
	row.add_child(_value)
	inner.add_child(row)
	var buttons := GameUiStyle.hbox(8)
	buttons.alignment = BoxContainer.ALIGNMENT_END
	_back = GameUiStyle.button(tr("Back"), "GhostButton", prev_step, tr("The previous card"))
	buttons.add_child(_back)
	buttons.add_child(GameUiStyle.spacer())
	_show_btn = GameUiStyle.button(tr("Show me"), "SecondaryButton", show_me, tr("Show me how"))
	_show_btn.visible = false
	buttons.add_child(_show_btn)
	buttons.add_child(GameUiStyle.button(tr("Skip step"), "SecondaryButton", next_step))
	_next = GameUiStyle.button("", "PrimaryButton", next_step)
	buttons.add_child(_next)
	inner.add_child(buttons)
	if ui != null:
		ui.powers.visibility_changed.connect(func() -> void:
			if ui.powers.visible:
				_opened_powers = true)


## Overlay, tips and the guided panel live beside the cards in the HUD.
func _ensure_layers() -> void:
	if ui == null or not ui.is_inside_tree():
		return
	if overlay == null:
		overlay = TutorialOverlay.new()
		overlay.ui = ui
		ui.add_child(overlay)
	if tips == null:
		tips = TutorialTips.new()
		tips.ui = ui
		ui.add_child(tips)
	if guided == null and get_parent() != null:
		# The panel floats (it steps aside for Miracles and the big windows);
		# a spacer at the top of the right column keeps the cards below it.
		var spacer := Control.new()
		spacer.name = "TutorialSpace"
		spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		spacer.visible = false
		get_parent().add_child(spacer)
		get_parent().move_child(spacer, get_index())
		guided = TutorialGuided.new()
		guided.ui = ui
		guided.overlay = overlay
		guided.spacer = spacer
		ui.add_child(guided)
		guided.ended.connect(func() -> void:
			if overlay != null:
				overlay.clear())
	# Keep the pointers above everything added since.
	if overlay.get_index() != ui.get_child_count() - 1:
		ui.move_child(overlay, ui.get_child_count() - 1)


func _cfg() -> ConfigFile:
	var c := ConfigFile.new()
	if persist:
		c.load(CFG)
	return c


func on_world_started() -> void:
	_ensure_layers()
	var w := ui.world()
	var t := ui.town()
	active = false
	visible = false
	if overlay != null:
		overlay.clear()
	if tips != null:
		tips.reset_session()
	if guided != null and guided.is_running():
		guided.stop()
	if w == null or t == null:
		return
	if _start_guided():
		return
	var skipped := bool(_cfg().get_value("tutorial", "skipped", false)) if persist else false
	if persist and not bool(GameUi.pref("gameplay", "tutorial", true)):
		skipped = true
	# Only for fresh starts: the first two game days of a wagon town. A rival
	# god is not taught on someone else's town (QA: a joining rival saw
	# "Give everyone a roof" for the host's camp).
	if skipped or t.tier > Town.Tier.CAMP or w.tick - t.founded_tick > World.TICKS_PER_DAY * 2:
		return
	if w.mode == "rivals" and t.founder_player != ui.player_id():
		return
	_start_pop = t.population if t.population > 0 else SimTowns.residents(w, t.id).size()
	_start_homes = (SimTowns.index(w, t.id)["homes"] as Array).size()
	_opened_powers = false
	active = true
	step = 0
	_show_card()


## The tutorial valley of this session (solo only): the guided chapter.
func _start_guided() -> bool:
	if guided == null or not TutorialSession.pending() or ui.is_client():
		return false
	var name := str(ui.game.get("world_name")) if ui.game != null and "world_name" in ui.game else ""
	if not TutorialSession.is_tutorial_world(name):
		return false
	var net := ui.net
	if net != null and net.has_method("is_online") and bool(net.call("is_online")):
		return false
	return guided.begin(TutorialSession.chapter)


func skip_all() -> void:
	active = false
	visible = false
	if overlay != null:
		overlay.clear()
	if persist:
		var c := _cfg()
		c.set_value("tutorial", "skipped", true)
		c.save(CFG)
		GameUi.set_pref("gameplay", "tutorial", false)
	if ui != null:
		ui.toast(tr("Tutorial hidden. Press F1 for the Guide."), "info")


func next_step() -> void:
	if not active:
		return
	step += 1
	if step >= steps().size():
		active = false
		visible = false
		if overlay != null:
			overlay.clear()
		return
	_show_card()


func prev_step() -> void:
	if not active or step <= 0:
		return
	step -= 1
	_show_card()


## Kept for dev_ui_shots (screenshots set `step` and call this).
func _show() -> void:
	_show_card()


func _card() -> Dictionary:
	var cards := TutorialData.goal_cards()
	return cards[step] if step >= 0 and step < cards.size() else {}


func _show_card() -> void:
	var s: Array = steps()[step]
	var card := _card()
	visible = true
	_step_time = 0.0
	_counter.text = tr("Step %d of %d") % [step + 1, steps().size()]
	_title.text = tr(str(s[1]))
	_text.text = tr(str(s[2]))
	_next.text = tr(str(s[3])) if str(s[3]) != "" else tr("Next")
	_next.visible = str(s[3]) != ""
	_back.visible = step > 0
	_show_btn.visible = false
	if str(s[0]) == "roof":
		ui.build_bar.set_category("homes")
	elif str(s[0]) == "food":
		ui.build_bar.set_category("food")
	if overlay != null and (guided == null or not guided.is_running()):
		overlay.set_target(str(card.get("target", "")))
		var mk: Dictionary = card.get("marker", {})
		overlay.set_marker(_marker.bind(mk) if not mk.is_empty() else Callable())
	refresh()


func _marker(mk: Dictionary) -> Dictionary:
	if not active or ui == null or ui.world() == null or ui.town() == null:
		return {}
	var w := ui.world()
	var t := ui.town()
	match str(mk.get("type", "")):
		"spot":
			if not has_meta("spot_" + str(step)):
				set_meta("spot_" + str(step), TutorialGuided.find_spot(w, t, str(mk.get("building", ""))))
			var sp: Dictionary = get_meta("spot_" + str(step))
			if sp.is_empty():
				return {}
			return {"tile": Vector2(sp["tile"]), "size": Vector2(sp["size"]), "label": tr("A good spot")}
		"structure":
			var s := TutorialGuided.newest(w, t, str(mk.get("building", "")))
			if s == null or s.state == Structure.State.DONE:
				return {}
			return {"tile": Vector2(s.tile), "size": Vector2(s.footprint), "label": tr("Building site")}
	return {}


func show_me() -> void:
	var a: Dictionary = _card().get("show", {})
	if a.is_empty() or guided == null:
		return
	# The guided panel knows how to demonstrate; it works on the cards' marker.
	match str(a.get("do", "")):
		"pick":
			var id := str(a.get("arg", ""))
			ui.build_bar.set_category(str(SimCatalog.building(id).get("category", "")))
			if not (ui.tool in ["place", "road"] and ui.build_tool.building == id):
				ui.build_tool.start_place(id)
			var mk: Dictionary = _card().get("marker", {})
			var m := _marker(mk) if not mk.is_empty() else {}
			if not m.is_empty():
				ui.focus_tile(Vector2(m["tile"]) + Vector2(m["size"]) * 0.5 - Vector2(0.5, 0.5))
		_:
			guided.do_action(a)


## Progress of the current step: [fraction, text].
func progress() -> Array:
	var w := ui.world()
	var t := ui.town()
	if w == null or t == null:
		return [0.0, ""]
	var idx := SimTowns.index(w, t.id)
	match str(steps()[step][0]):
		"roof":
			var n := 0
			for sid in idx["all"]:
				if SimCatalog.is_home(SimCatalog.building((w.structures[sid] as Structure).type)):
					n += 1
			n -= _start_homes
			return [clampf(float(n) / 2.0, 0.0, 1.0), "%d / 2" % maxi(0, n)]
		"build":
			var n := (idx["homes"] as Array).size() - _start_homes
			return [1.0 if n >= 1 else 0.0, tr("%d built") % maxi(0, n)]
		"food":
			var have := 0
			for kind in ["farm_field", "woodcutter"]:
				for sid in idx["all"]:
					if (w.structures[sid] as Structure).type == kind:
						have += 1
						break
			return [float(have) / 2.0, "%d / 2" % have]
		"settlers":
			var grown := t.population - _start_pop
			return [1.0 if grown > 0 else 0.0, tr("%d new") % maxi(0, grown)]
		"faith":
			return [1.0 if _opened_powers else 0.0, ""]
		"hamlet":
			var checks := GameUiData.tier_checklist(w, t, ui.summary())
			return [1.0 if t.tier >= Town.Tier.HAMLET else GameUiData.tier_progress(checks), "%d / 12" % t.population]
	return [0.0, ""]


## 1 Hz from GameUi: the cards' progress and the tips.
func refresh() -> void:
	if tips != null and (guided == null or not guided.is_running()):
		tips.covered = COVERED_TIPS if active else ([] as Array[String])
		tips.poll()
	if not active or ui == null or ui.world() == null:
		return
	_step_time += GameUi.REFRESH_SLOW
	if str(steps()[step][3]) != "":
		_bar.get_parent().visible = false
		return
	_bar.get_parent().visible = true
	_show_btn.visible = _card().has("show") and _step_time >= float(TutorialData.panel_cfg().get("hint_after", 20.0))
	var pr := progress()
	_bar.value = float(pr[0]) * 100.0
	_value.text = str(pr[1])
	if float(pr[0]) >= 1.0:
		ui.toast(tr("Goal reached: %s") % tr(str(steps()[step][1])), "ok")
		next_step()
