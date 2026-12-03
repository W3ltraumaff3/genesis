class_name TutorialTips
extends PanelContainer
## Contextual tips in normal games (tutorial.md §3): the first time
## something happens (a prayer, settlers, an unhappy villager, a shortage, a
## trader, a tier-up, nightfall ...) a short tip slides in under the top bar.
## Each tip shows once per profile (TutorialStore), one at a time, with a gap
## between tips, never while a decision card, a window or a menu is open.
##
## `poll()` runs at 1 Hz (TutorialCards.refresh): detect -> queue; `tick()`
## decides what to show. Both take the time from `now_fn` so tests can run
## the rules without waiting.

const TIERUP := "first_tierup"
const SHORTAGE_IDS: Array[String] = ["food", "hunger", "materials", "construction", "wood", "stone", "tools"]

var ui: GameUi
## Seconds; tests replace it.
var now_fn: Callable = func() -> float: return float(Time.get_ticks_msec()) / 1000.0
## Tips only run inside the real game (the app shell), unless forced (tests).
var force_enabled := false
## Tips the goal cards already teach while they run (TutorialCards sets it).
var covered: Array[String] = []

var queue: Array[String] = []
var current := ""
var _shown_at := 0.0
var _last_shown := -100000.0
var _started_at := -1.0
var _tiers: Dictionary = {}          ## town id -> tier when first seen this session
## Night only counts once this session has seen the day (worlds start at
## midnight: "Night falls" at the first minute would be odd).
var _seen_day := false

var _icon: TextureRect
var _title: Label
var _text: Label
var learn_button: Button
var ok_button: Button
var off_button: Button


func _ready() -> void:
	name = "TutorialTips"
	theme_type_variation = "GameCard"
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	z_index = 15
	var m := MarginContainer.new()
	for side in ["left", "right"]:
		m.add_theme_constant_override("margin_" + side, 16)
	m.add_theme_constant_override("margin_top", 10)
	m.add_theme_constant_override("margin_bottom", 8)
	add_child(m)
	var v := GameUiStyle.vbox(4)
	m.add_child(v)
	var head := GameUiStyle.hbox(8)
	_icon = TextureRect.new()
	_icon.texture = UiIcons.glyph("info", 48)
	_icon.custom_minimum_size = Vector2(22, 22)
	_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	head.add_child(_icon)
	head.add_child(GameUiStyle.label(tr("Tip"), "Hint"))
	_title = GameUiStyle.label("", "CardTitle", true)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_title)
	v.add_child(head)
	_text = GameUiStyle.label("", "Small", true)
	v.add_child(_text)
	var row := GameUiStyle.hbox(6)
	off_button = GameUiStyle.button(tr("Don't show tips"), "GhostButton", turn_off, tr("Turn tips off (Settings > Gameplay turns them on again)"))
	row.add_child(off_button)
	row.add_child(GameUiStyle.spacer())
	learn_button = GameUiStyle.button(tr("Learn more"), "SecondaryButton", learn_more, tr("Open this topic in the Guide (F1)"))
	row.add_child(learn_button)
	ok_button = GameUiStyle.button(tr("Got it"), "PrimaryButton", dismiss)
	row.add_child(ok_button)
	for b: Button in [off_button, learn_button, ok_button]:
		b.add_theme_font_size_override("font_size", GameUiStyle.FONT_SMALL)
	v.add_child(row)


func rules() -> Dictionary:
	return TutorialData.tips_rules()


func reset_session() -> void:
	queue.clear()
	_tiers.clear()
	_seen_day = false
	_started_at = -1.0
	if current != "":
		dismiss()


func enabled() -> bool:
	if not force_enabled:
		if not is_inside_tree() or get_tree().get_first_node_in_group("app_shell") == null:
			return false
	return bool(GameUi.pref("gameplay", "tips", true))


## The town tips are about: the local god's home town, else the selected one.
func tip_town() -> Town:
	var w := ui.world() if ui != null else null
	if w == null:
		return null
	var home := GameUiData.home_town(w, ui.player_id())
	if home != 0 and w.towns.has(home):
		return w.towns[home]
	return ui.town()


## 1 Hz: what happened, then what to show.
func poll() -> void:
	if ui == null or ui.world() == null:
		return
	if not enabled():
		if current != "":
			dismiss()
		return
	var now := float(now_fn.call())
	if _started_at < 0.0:
		_started_at = now
	for id in detect(ui.world(), tip_town(), ui.summary() if ui.town() == tip_town() else {}):
		offer(id)
	tick(now, blocked())


## Queues a tip unless it was shown before or waits already.
func offer(id: String) -> void:
	if id == "" or id == current or queue.has(id) or TutorialStore.tip_seen(id) or covered.has(id):
		return
	var d := TutorialData.tip(id)
	if d.is_empty():
		return
	if bool(d.get("host_only", false)) and ui != null and ui.is_client():
		return
	queue.append(id)
	var cap := int(rules().get("max_queue", 3))
	while queue.size() > cap:
		queue.pop_front()   # dropped, not seen: it can come back later


## Shows, keeps or hides the tip for this moment.
func tick(now: float, is_blocked: bool) -> void:
	var r := rules()
	if current != "":
		if now - _shown_at >= float(r.get("lifetime", 20.0)):
			dismiss()
		return
	if is_blocked or queue.is_empty():
		return
	if _started_at >= 0.0 and now - _started_at < float(r.get("first_delay", 20.0)):
		return
	if now - _last_shown < float(r.get("min_gap", 45.0)):
		return
	show_tip(queue.pop_front(), now)


func show_tip(id: String, now: float) -> void:
	var d := TutorialData.tip(id)
	current = id
	_shown_at = now
	_last_shown = now
	TutorialStore.mark_tip(id)
	_title.text = tr(str(d.get("title", "")))
	_text.text = tr(str(d.get("text", "")))
	learn_button.visible = TutorialData.has_topic(str(d.get("guide", "")))
	visible = true
	_layout()
	modulate.a = 0.0
	if is_inside_tree():
		create_tween().tween_property(self, "modulate:a", 1.0, 0.25)
	GameUiStyle.sound("ui_open")


func dismiss() -> void:
	current = ""
	visible = false


func learn_more() -> void:
	var d := TutorialData.tip(current)
	dismiss()
	if ui != null and ui.help is GuideWindow:
		(ui.help as GuideWindow).open_topic(str(d.get("guide", "")))


func turn_off() -> void:
	dismiss()
	queue.clear()
	GameUi.set_pref("gameplay", "tips", false)
	if ui != null:
		ui.toast(tr("Tips are off. Settings > Gameplay turns them on again."), "info")


## True while a tip must wait: guided tutorial, decision cards, windows,
## shell menus, the session banner.
func blocked() -> bool:
	if ui == null:
		return true
	if not ui.input_enabled:
		return true
	if ui.tutorial != null and ui.tutorial.guided != null and ui.tutorial.guided.is_running():
		return true
	for c in ui.cards.shown:
		if bool((c as Dictionary).get("actionable", false)):
			return true
	for win: Control in [ui.register, ui.world_map, ui.help]:
		if win != null and win.visible:
			return true
	if ui.session_banner != null and ui.session_banner.visible:
		return true
	return false


func _process(_delta: float) -> void:
	if visible:
		_layout()


func _layout() -> void:
	if ui == null:
		return
	var vs := ui.view_size()
	var w := minf(480.0, vs.x - 40.0)
	custom_minimum_size = Vector2(w, 0)
	reset_size()
	var y := float(GameUiStyle.HUD_HEIGHT) + 12.0
	# Below the toasts (same place, top centre) while any are up.
	if ui.toasts != null and ui.toasts.get_child_count() > 0:
		y = ui.toasts.position.y + ui.toasts.get_combined_minimum_size().y + 8.0
	position = Vector2((vs.x - w) * 0.5, y)


# --- detection --------------------------------------------------------------------

## Tip ids whose moment has come in `t` (in json order).
func detect(w: World, t: Town, sm: Dictionary = {}) -> Array[String]:
	var out: Array[String] = []
	if w == null or t == null:
		return out
	if not _tiers.has(t.id):
		_tiers[t.id] = t.tier
	var h := w.hour()
	if h >= 7.0 and h < 18.0:
		_seen_day = true
	for d in TutorialData.tips():
		var id := str((d as Dictionary).get("id", ""))
		if TutorialStore.tip_seen(id) or (id == "first_night" and not _seen_day):
			continue
		if happening(id, w, t, sm, int(_tiers[t.id])):
			out.append(id)
	return out


## True when the moment of tip `id` is now (`start_tier`: the town's tier when
## this session first saw it).
static func happening(id: String, w: World, t: Town, sm: Dictionary = {}, start_tier: int = -1) -> bool:
	match id:
		"first_prayer":
			return not SimFaith.open_petitions(t).is_empty()
		"first_settlers":
			return TutorialWorld._waiting_groups(w, t.id) > 0
		"first_unhappy":
			for pid in SimTowns.residents(w, t.id):
				var p: Person = w.people[pid]
				if p.alive and p.stage >= Person.Stage.CHILD and p.happiness < 30.0:
					return true
			return false
		"first_shortage":
			for a in GameUiData.alerts(w, t, sm):
				if SHORTAGE_IDS.has(str(a.get("id", ""))):
					return true
			return false
		"first_homeless":
			return t.homeless > 0
		"first_trader":
			return SimEconomy.trader_present(w, t)
		"first_tierup":
			return start_tier >= 0 and t.tier > start_tier
		"first_night":
			var h := w.hour()
			return h >= 20.0 or h < 4.0
		"first_feud":
			for f in w.feuds:
				if int((f as Dictionary).get("town", 0)) == t.id:
					return true
			return false
		"faith_high":
			var player := t.founder_player if t.founder_player != 0 else 1
			var cap := SimFaith.cap(w, player)
			return cap > 0.0 and SimFaith.pool(w, player) >= cap * 0.8
		"first_site_waiting":
			for sid in SimTowns.index(w, t.id)["sites"]:
				if SimConstruction.status_text(w, w.structures[sid]).begins_with("Waiting for "):
					return true
			return false
	return false
