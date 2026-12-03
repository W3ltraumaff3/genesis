class_name SessionBanner
extends PanelContainer
## Multiplayer clock banner under the top bar (docs/specs/ui.md §2.8):
##   waiting  "Waiting for players (n/max)": who is here, with colour and
##            town; the host gets Start (any time, even alone) and Players and
##            invites; everyone else reads who will start.
##   paused   "Paused by <name>"; the host gets Continue.
## Hidden in solo and while the world runs. Also turns the local player's
## join news (`player_arrived`, `player_joined_town` with data.player = me)
## into a toast once.

var ui: GameUi
## Tests and screenshots: show the banner without a network session.
var online_override := false

var _icon: TextureRect
var _title: Label
var _caption: Label
var _players: HFlowContainer
var _buttons: HBoxContainer
var _start_btn: Button
var _lobby_btn: Button
var _continue_btn: Button
var _state := ""
var _world_ref: World = null
var _seen_event := -1


func _ready() -> void:
	name = "SessionBanner"
	theme_type_variation = "HudFloat"
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_CENTER_TOP)
	anchor_left = 0.5
	anchor_right = 0.5
	offset_left = -280
	offset_right = 280
	offset_top = GameUiStyle.HUD_HEIGHT + 10
	custom_minimum_size = Vector2(560, 0)
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	visible = false
	var v := GameUiStyle.vbox(8)
	add_child(v)
	var head := GameUiStyle.hbox(10)
	_icon = TextureRect.new()
	_icon.custom_minimum_size = Vector2(30, 30)
	_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_icon.texture = UiIcons.glyph("hourglass", 60)
	head.add_child(_icon)
	var tv := GameUiStyle.vbox(0)
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title = GameUiStyle.label("", "HudTitle")
	_caption = GameUiStyle.label("", "HudCaption", true)
	tv.add_child(_title)
	tv.add_child(_caption)
	head.add_child(tv)
	v.add_child(head)
	_players = HFlowContainer.new()
	_players.add_theme_constant_override("h_separation", 14)
	_players.add_theme_constant_override("v_separation", 4)
	v.add_child(_players)
	_buttons = GameUiStyle.hbox(8)
	_buttons.alignment = BoxContainer.ALIGNMENT_END
	_lobby_btn = GameUiStyle.button(tr("Players and invites"), "SecondaryButton", _open_lobby,
			tr("Who is here, roles and permissions, and how friends can join"))
	_start_btn = GameUiStyle.button(tr("Start"), "PrimaryButton", _start,
			tr("Start the world now. Players who join later get their own start too."))
	_start_btn.icon = UiIcons.glyph("play", 32)
	_continue_btn = GameUiStyle.button(tr("Continue"), "PrimaryButton", _start, tr("Continue (Space)"))
	_continue_btn.icon = UiIcons.glyph("play", 32)
	for b: Button in [_lobby_btn, _start_btn, _continue_btn]:
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_constant_override("icon_max_width", 18)
		_buttons.add_child(b)
	v.add_child(_buttons)


func _game() -> Node:
	return ui.game if ui != null else null


func is_online() -> bool:
	if online_override:
		return true
	return ui != null and ui.net != null and ui.net.has_method("is_online") and bool(ui.net.call("is_online"))


func is_host() -> bool:
	return ui != null and not ui.is_client()


## "waiting", "paused" or "" (hidden).
func state() -> String:
	var g := _game()
	if g == null or ui.world() == null or not is_online():
		return ""
	if "waiting" in g and bool(g.get("waiting")):
		return "waiting"
	if int(g.get("speed")) == 0:
		return "paused"
	return ""


func refresh() -> void:
	if ui == null:
		return
	var w := ui.world()
	_notify_local(w)
	_state = state()
	visible = _state != ""
	if not visible:
		_place_toasts()
		return
	var host := is_host()
	var g := _game()
	if _state == "waiting":
		var here := connected_players()
		var cap := int(ui.net.get("max_players")) if ui.net != null and "max_players" in ui.net else 8
		_icon.texture = UiIcons.glyph("hourglass", 60)
		_title.text = tr("Waiting for players (%d/%d)") % [here.size(), cap]
		if host:
			_caption.text = tr("Start whenever you like, alone or together. Players who join later get their own start too.")
		else:
			_caption.text = tr("%s starts the world. Look around meanwhile.") % host_name()
	else:
		var by := int(g.get("paused_by")) if "paused_by" in g else 0
		_icon.texture = UiIcons.glyph("pause", 60)
		_title.text = tr("Paused by %s") % (ui.player_name(by) if by != 0 and ui.player_name(by) != "" else tr("the host"))
		_caption.text = tr("Press Space or a speed button to continue.") if host else tr("Only the host can continue the world.")
	_build_players(w)
	_start_btn.visible = host and _state == "waiting"
	_lobby_btn.visible = host and _state == "waiting"
	_continue_btn.visible = host and _state == "paused"
	_buttons.visible = host
	_players.visible = _state == "waiting"
	reset_size()
	# Centred under the top bar whatever the content width.
	offset_left = -size.x * 0.5
	offset_right = size.x * 0.5
	_place_toasts()


## Connected players (ids ascending), visitors included.
func connected_players() -> Array:
	var out: Array = []
	var ps: Variant = ui.session.get("players") if ui.session != null and "players" in ui.session else {}
	if ps is Dictionary:
		for pid in World.sorted_ids(ps):
			if bool((ps[pid] as Dictionary).get("connected", false)) or int(pid) == ui.player_id():
				out.append(int(pid))
	return out


func host_name() -> String:
	var ps: Variant = ui.session.get("players") if ui.session != null and "players" in ui.session else {}
	if ps is Dictionary:
		for pid in World.sorted_ids(ps):
			if str((ps[pid] as Dictionary).get("role", "")) == "host":
				return str((ps[pid] as Dictionary).get("name", ""))
	return tr("The host")


func _build_players(w: World) -> void:
	GameUiStyle.clear(_players)
	for pid in connected_players():
		var h := GameUiStyle.hbox(6)
		var dot := ColorRect.new()
		dot.custom_minimum_size = Vector2(14, 14)
		dot.color = ui.player_color(pid)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(dot)
		h.add_child(GameUiStyle.label(ui.player_name(pid), "HudValue"))
		var home := GameUiData.home_town(w, pid)
		var where := ""
		if home != 0:
			var t: Town = w.towns[home]
			where = t.name if t.founder_player == pid else tr("builds in %s") % t.name
		elif ui.session != null and ui.session.has_method("role_of") and str(ui.session.call("role_of", pid)) == "visitor":
			where = tr("visitor")
		h.add_child(GameUiStyle.label(where, "HudCaption"))
		_players.add_child(h)


func _place_toasts() -> void:
	if ui == null or ui.toasts == null:
		return
	ui.toasts.offset_top = (offset_top + get_combined_minimum_size().y + 10.0) if visible else float(GameUiStyle.HUD_HEIGHT + 14)
	ui.toasts.offset_bottom = ui.toasts.offset_top + 246.0


func _start() -> void:
	var g := _game()
	if g == null or ui.is_client():
		return
	if g.has_method("start_play"):
		g.call("start_play", ui.player_id())
	else:
		g.call("set_speed", 1)
	refresh()


func _open_lobby() -> void:
	var shell := get_tree().get_first_node_in_group("app_shell") if is_inside_tree() else null
	if shell != null and shell.has_method("open_lobby"):
		shell.call("open_lobby")


## Toasts for news about the local player (their wagon arrived, or the valley
## was full and they build in another town), once per event.
func _notify_local(w: World) -> void:
	if w != _world_ref:
		_world_ref = w
		_seen_event = -1
	if w == null:
		return
	var me := ui.player_id()
	var first := _seen_event < 0
	for e in w.events:
		var id := int(e.get("id", 0))
		if id <= _seen_event:
			continue
		var data: Variant = e.get("data", {})
		var mine := data is Dictionary and int((data as Dictionary).get("player", 0)) == me
		# On the first look only news from the last game hour counts.
		if mine and (not first or int(e.get("tick", 0)) >= w.tick - World.TICKS_PER_HOUR):
			match str(e.get("kind", "")):
				"player_arrived":
					ui.toast(tr("Your people arrive in %s.") % _town_name(w, int(e.get("town", 0))), "ok")
				"player_joined_town":
					ui.toast(tr("Every town site is taken, so you build in %s with its people.") % _town_name(w, int(e.get("town", 0))), "info")
	if not w.events.is_empty():
		_seen_event = maxi(_seen_event, int(w.events[-1].get("id", 0)))
	else:
		_seen_event = maxi(_seen_event, 0)


static func _town_name(w: World, tid: int) -> String:
	var t: Town = w.towns.get(tid)
	return t.name if t != null else ""
