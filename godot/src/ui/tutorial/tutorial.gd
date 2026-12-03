class_name TutorialCards
extends PanelContainer
## The first 20 minutes as goal cards (plan §3): roofs, building, food,
## newcomers, prayers, the hamlet tier. Each step checks the world and moves
## on by itself; steps and the whole tutorial can be skipped. The choice to
## skip is remembered in user://ui_game.cfg.

const CFG := "user://ui_game.cfg"

var ui: GameUi
var step := -1
var active := false
var persist := true
var _start_pop := 0
var _start_homes := 0
var _opened_powers := false

var _counter: Label
var _title: Label
var _text: Label
var _bar: ProgressBar
var _value: Label
var _next: Button
var _art: TextureRect


## [id, title, text, button text ("" = completes by itself)]
const STEPS: Array = [
	["welcome", "Welcome to your valley", "A wagon brought two families to this valley. You are their god and their planner. Move the camera with WASD or the screen edges, turn with Q and E, zoom with the wheel.", "Let's begin"],
	["roof", "Give everyone a roof", "Open Homes in the build bar and place two cottages near the wagon. Villagers haul the materials and build them; placing costs nothing yet.", ""],
	["build", "Watch them build", "A cottage takes about half a day. Speed time up with 2 or 3, and click a building site to see what it still needs.", ""],
	["food", "Feed the hamlet", "Food runs out without farms. Place a farm field (Food) and a woodcutter's lodge near the forest (Industry). Both need a road nearby, except the field.", ""],
	["settlers", "Newcomers", "An inviting valley draws settlers: free beds, jobs and food. When a family asks to join, welcome them with their card.", ""],
	["faith", "Hear their prayers", "Villagers pray at the shrine and give you faith. Open Miracles (F) to answer prayers and work wonders.", ""],
	["hamlet", "Grow into a hamlet", "Reach 12 villagers, everyone housed, with food for 3 days. The goals panel shows what is still missing.", ""],
	["done", "A hamlet is born", "Well done! The village tier unlocks quarries, markets, taverns and more at 30 people. The valley is yours now.", "Close"],
]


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
	buttons.add_child(GameUiStyle.button(tr("Skip step"), "SecondaryButton", next_step))
	_next = GameUiStyle.button("", "PrimaryButton", next_step)
	buttons.add_child(_next)
	inner.add_child(buttons)
	if ui != null:
		ui.powers.visibility_changed.connect(func() -> void:
			if ui.powers.visible:
				_opened_powers = true)


func _cfg() -> ConfigFile:
	var c := ConfigFile.new()
	if persist:
		c.load(CFG)
	return c


func on_world_started() -> void:
	var w := ui.world()
	var t := ui.town()
	active = false
	visible = false
	if w == null or t == null:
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
	_show()


func skip_all() -> void:
	active = false
	visible = false
	if persist:
		var c := _cfg()
		c.set_value("tutorial", "skipped", true)
		c.save(CFG)
		GameUi.set_pref("gameplay", "tutorial", false)
	if ui != null:
		ui.toast(tr("Tutorial hidden. Press F1 for keys and help."), "info")


func next_step() -> void:
	if not active:
		return
	step += 1
	if step >= STEPS.size():
		active = false
		visible = false
		return
	_show()


func _show() -> void:
	var s: Array = STEPS[step]
	visible = true
	_counter.text = tr("Step %d of %d") % [step + 1, STEPS.size()]
	_title.text = tr(str(s[1]))
	_text.text = tr(str(s[2]))
	_next.text = tr(str(s[3])) if str(s[3]) != "" else tr("Next")
	_next.visible = str(s[3]) != ""
	if str(s[0]) == "roof":
		ui.build_bar.set_category("homes")
	elif str(s[0]) == "food":
		ui.build_bar.set_category("food")
	refresh()


## Progress of the current step: [fraction, text].
func progress() -> Array:
	var w := ui.world()
	var t := ui.town()
	if w == null or t == null:
		return [0.0, ""]
	var idx := SimTowns.index(w, t.id)
	match str(STEPS[step][0]):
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


func refresh() -> void:
	if not active or ui == null or ui.world() == null:
		return
	if str(STEPS[step][3]) != "":
		_bar.get_parent().visible = false
		return
	_bar.get_parent().visible = true
	var pr := progress()
	_bar.value = float(pr[0]) * 100.0
	_value.text = str(pr[1])
	if float(pr[0]) >= 1.0:
		ui.toast(tr("Goal reached: %s") % tr(str(STEPS[step][1])), "ok")
		next_step()
