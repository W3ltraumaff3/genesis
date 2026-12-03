class_name JoinDialog
extends ShellDialog
## "Join a valley": games announced on the local network (live list), direct
## connect by address (host, host:port, [v6]:port), the last server, a
## password prompt and a connecting view with snapshot progress. The app
## enters the game on Net.world_received (docs/specs/ui.md §2.4).

signal join_requested(ip: String, port: int, password: String)

const DEFAULT_PORT := 24713
const MODE_NAMES := {"solo": "Solo", "coop": "Co-op valley", "rivals": "Rival gods"}

var name_edit: LineEdit
var address_edit: LineEdit
var connect_button: Button
var lan_list: VBoxContainer
var lan_status: Label
var error_label: Label
var last_button: Button
var password_box: PanelContainer
var password_label: Label
var password_edit: LineEdit
var browse_box: VBoxContainer
var connecting_box: VBoxContainer
var connecting_label: Label
var connecting_detail: Label
var progress: ProgressBar
var state := "browse"   ## browse | connecting
## The game we are joining or about to join: {ip, port, name, password(bool)}.
var target: Dictionary = {}
var _net_hooked := false
var _dots := 0.0


func _init() -> void:
	super._init()
	dialog_width = UiTokens.DIALOG_WIDTH_M
	title_text = TranslationServer.translate("Join a valley")
	subtitle_text = TranslationServer.translate("Play in a friend's world. Worlds keep running while you are away.")


## "host:port", "host", "[v6]:port" -> {ip, port}; {} when invalid.
static func parse_address(text: String, default_port: int = DEFAULT_PORT) -> Dictionary:
	var t := text.strip_edges()
	if t == "":
		return {}
	var host_part := t
	var port := default_port
	if t.begins_with("["):
		var close_i := t.find("]")
		if close_i < 0:
			return {}
		host_part = t.substr(1, close_i - 1)
		var rest := t.substr(close_i + 1)
		if rest.begins_with(":"):
			if not rest.substr(1).is_valid_int():
				return {}
			port = int(rest.substr(1))
		elif rest != "":
			return {}
	elif t.count(":") == 1:
		host_part = t.get_slice(":", 0)
		var p := t.get_slice(":", 1)
		if not p.is_valid_int():
			return {}
		port = int(p)
	if host_part == "" or port <= 0 or port > 65535 or host_part.contains(" "):
		return {}
	return {"ip": host_part, "port": port}


static func format_address(ip: String, port: int) -> String:
	var host := "[%s]" % ip if ip.contains(":") else ip
	return host if port == DEFAULT_PORT else "%s:%d" % [host, port]


func build() -> void:
	browse_box = UiKit.vbox(UiTokens.SPACE_L)
	body.add_child(browse_box)
	name_edit = UiKit.line_edit(ShellApi.player_name(), tr("How others see you"), 24)
	browse_box.add_child(UiKit.row(tr("Your name"), name_edit, "", 150))

	# LAN.
	var lan_head := UiKit.hbox(UiTokens.SPACE_M)
	var lan_title := UiKit.label(tr("On your network"), "HeaderSmall")
	lan_head.add_child(lan_title)
	lan_head.add_child(UiKit.spacer())
	lan_status = UiKit.label("", "Caption")
	lan_head.add_child(lan_status)
	browse_box.add_child(lan_head)
	lan_list = UiKit.vbox(UiTokens.SPACE_S)
	browse_box.add_child(lan_list)

	# Direct connect.
	browse_box.add_child(UiKit.section(tr("Direct connect"), tr("Ask the host for their address. The port is optional (default 24713).")))
	address_edit = UiKit.line_edit(str(ShellPrefs.get_value("join", "last_address")), tr("e.g. 192.168.1.20 or myhost.example:24713"), 120)
	address_edit.text_submitted.connect(func(_t: String) -> void: _connect_direct())
	connect_button = UiKit.button(tr("Connect"), "", _connect_direct, 150)
	browse_box.add_child(UiKit.hbox(UiTokens.SPACE_M, [address_edit, connect_button]))
	last_button = UiKit.button("", "GhostButton", _rejoin_last)
	last_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	last_button.visible = false
	browse_box.add_child(last_button)
	var last: Variant = ShellApi.call_on("Net", "last_server", [], {})
	if last is Dictionary and str((last as Dictionary).get("ip", "")) != "":
		var ls: Dictionary = last
		last_button.text = tr("Rejoin %s  (%s)") % [str(ls.get("name", tr("last world"))), format_address(str(ls["ip"]), int(ls.get("port", DEFAULT_PORT)))]
		last_button.visible = true

	# Password prompt.
	password_box = PanelContainer.new()
	password_box.theme_type_variation = "InsetPanel"
	var pv := UiKit.vbox(UiTokens.SPACE_S)
	password_label = UiKit.label("", "", true)
	pv.add_child(password_label)
	password_edit = UiKit.line_edit("", tr("Password"), 64)
	password_edit.secret = true
	password_edit.text_submitted.connect(func(_t: String) -> void: _submit_password())
	pv.add_child(UiKit.hbox(UiTokens.SPACE_M, [password_edit, UiKit.button(tr("Join"), "PrimaryButton", _submit_password, 130)]))
	password_box.add_child(pv)
	password_box.visible = false
	browse_box.add_child(password_box)

	error_label = UiKit.label("", "ErrorLabel", true)
	error_label.visible = false
	body.add_child(error_label)

	# Connecting view.
	connecting_box = UiKit.vbox(UiTokens.SPACE_M)
	connecting_box.visible = false
	connecting_label = UiKit.label("", "HeaderMedium", true)
	connecting_box.add_child(connecting_label)
	connecting_detail = UiKit.label("", "Muted", true)
	connecting_box.add_child(connecting_detail)
	progress = ProgressBar.new()
	progress.custom_minimum_size = Vector2(0, 22)
	progress.show_percentage = false
	progress.max_value = 1.0
	progress.step = 0.0
	connecting_box.add_child(progress)
	connecting_box.add_child(UiKit.hbox(0, [UiKit.spacer(), UiKit.button(tr("Cancel"), "GhostButton", cancel_connect)]))
	body.add_child(connecting_box)

	add_footer_button(tr("Back"), "GhostButton", back, 120)
	_hook_net(true)
	ShellApi.call_on("Net", "start_lan_discovery")
	refresh_lan()


func _exit_tree() -> void:
	_hook_net(false)
	ShellApi.call_on("Net", "stop_lan_discovery")


func focus_default() -> void:
	if not is_inside_tree():
		return
	if name_edit.text.strip_edges() == "":
		name_edit.grab_focus()
	else:
		address_edit.grab_focus()


func _hook_net(on: bool) -> void:
	var net := ShellApi.net()
	if net == null or on == _net_hooked:
		return
	_net_hooked = on
	var pairs := [["lan_games_changed", refresh_lan], ["connected", _on_connected],
			["connection_failed", _on_failed], ["snapshot_progress", _on_progress]]
	for p in pairs:
		if not net.has_signal(p[0]):
			continue
		if on and not net.is_connected(p[0], p[1]):
			net.connect(p[0], p[1])
		elif not on and net.is_connected(p[0], p[1]):
			net.disconnect(p[0], p[1])


func _process(delta: float) -> void:
	_dots += delta
	if state == "browse" and lan_status != null:
		var listening := bool(ShellApi.prop("Net", "lan_listening", false))
		if ShellApi.net() == null:
			lan_status.text = tr("Networking unavailable")
		elif not listening:
			lan_status.text = tr("Discovery unavailable (port 24714 busy)")
		else:
			lan_status.text = tr("Searching") + ".".repeat(int(_dots * 2.0) % 4)
	elif state == "connecting" and bool(ShellApi.call_on("Net", "is_reconnecting", [], false)):
		connecting_detail.text = tr("Trying again... %d s left") % int(float(ShellApi.call_on("Net", "reconnect_time_left", [], 0.0)))


## Rebuilds the LAN rows from Net.lan_games (or `games` in tests).
func refresh_lan(games: Variant = null) -> void:
	if lan_list == null:
		return
	var list: Array = games if games is Array else ShellApi.prop("Net", "lan_games", [])
	for c in lan_list.get_children():
		c.queue_free()
	if list.is_empty():
		var empty := PanelContainer.new()
		empty.theme_type_variation = "InsetPanel"
		var l := UiKit.label(tr("No games found yet. The host needs \"Announce on my local network\" switched on."), "Caption", true)
		empty.add_child(l)
		lan_list.add_child(empty)
	else:
		for g in list:
			lan_list.add_child(_lan_row(g))
	refit()


func _lan_row(g: Dictionary) -> Control:
	var card := PanelContainer.new()
	card.theme_type_variation = "CardPanel"
	var h := UiKit.hbox(UiTokens.SPACE_M)
	card.add_child(h)
	var v := UiKit.vbox(2)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var title := UiKit.hbox(UiTokens.SPACE_S)
	title.add_child(UiKit.label(lan_title(g), "HeaderSmall"))
	if bool(g.get("password", false)):
		var lock := TextureRect.new()
		lock.texture = GenesisTheme.tex("icon_lock")
		lock.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		lock.tooltip_text = tr("Needs a password")
		title.add_child(lock)
	v.add_child(title)
	var full := int(g.get("players", 0)) >= int(g.get("max_players", 8))
	var cap := "%s  ·  %s  ·  %s" % [tr(MODE_NAMES.get(str(g.get("mode", "")), str(g.get("mode", "")))),
			tr("%d/%d players") % [int(g.get("players", 0)), int(g.get("max_players", 8))],
			format_address(str(g.get("ip", "")), int(g.get("port", DEFAULT_PORT)))]
	v.add_child(UiKit.label(cap, "Caption"))
	h.add_child(v)
	var b := UiKit.button(tr("Full") if full else tr("Join"), "PrimaryButton", select_game.bind(g), 110)
	b.disabled = full
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(b)
	return card


## "World name — host name" (just the host when the host announces no world).
static func lan_title(g: Dictionary) -> String:
	var host := str(g.get("name", "?"))
	var world := str(g.get("world", "")).strip_edges()
	return "%s — %s" % [world, host] if world != "" and world != host else host


## Join a listed game (asks for the password first when it has one).
func select_game(g: Dictionary) -> void:
	target = {"ip": str(g.get("ip", "")), "port": int(g.get("port", DEFAULT_PORT)), "name": lan_title(g),
			"password": bool(g.get("password", false))}
	if bool(target["password"]):
		_ask_password(tr("%s needs a password.") % target["name"])
	else:
		start_join("")


func _connect_direct() -> void:
	var a := parse_address(address_edit.text)
	if a.is_empty():
		show_error(tr("That address doesn't look right. Use a name or IP, optionally with :port."))
		return
	ShellPrefs.set_value("join", "last_address", address_edit.text.strip_edges())
	target = {"ip": a["ip"], "port": a["port"], "name": format_address(a["ip"], a["port"]), "password": false}
	start_join("")


func _rejoin_last() -> void:
	var last: Variant = ShellApi.call_on("Net", "last_server", [], {})
	if not (last is Dictionary) or str((last as Dictionary).get("ip", "")) == "":
		return
	target = {"ip": str(last["ip"]), "port": int(last.get("port", DEFAULT_PORT)), "name": str(last.get("name", "")),
			"password": false}
	start_join("")


func _ask_password(text: String) -> void:
	password_label.text = text
	password_box.visible = true
	password_edit.text = ""
	refit()
	if is_inside_tree():
		password_edit.grab_focus.call_deferred()


func _submit_password() -> void:
	if target.is_empty():
		return
	start_join(password_edit.text)


func start_join(password: String) -> void:
	var player := name_edit.text.strip_edges()
	if player == "":
		show_error(ShellApi.reason_text("NET_ERR_NAME"))
		name_edit.grab_focus()
		return
	if player != ShellApi.player_name():
		ShellApi.set_player_name(player)
	show_error("")
	_set_state("connecting")
	connecting_label.text = tr("Joining %s") % str(target.get("name", ""))
	connecting_detail.text = tr("Connecting to %s ...") % format_address(str(target["ip"]), int(target["port"]))
	progress.value = 0.0
	join_requested.emit(str(target["ip"]), int(target["port"]), password)
	ShellApi.call_on("Net", "join", [str(target["ip"]), int(target["port"]), player, password])


func cancel_connect() -> void:
	ShellApi.call_on("Net", "leave", ["cancelled"])
	_set_state("browse")


func _set_state(s: String) -> void:
	state = s
	browse_box.visible = s == "browse"
	connecting_box.visible = s == "connecting"
	refit()


func show_error(text: String) -> void:
	error_label.text = text
	error_label.visible = text != ""
	refit()


func _on_connected() -> void:
	connecting_detail.text = tr("Connected. Receiving the valley ...")


func _on_progress(done: int, total: int) -> void:
	if total > 0:
		progress.value = float(done) / float(total)
		connecting_detail.text = tr("Receiving the valley ... %d %%") % int(100.0 * float(done) / float(total))


func _on_failed(reason: String) -> void:
	_set_state("browse")
	if reason == "NET_ERR_PASSWORD":
		_ask_password(ShellApi.reason_text(reason) + " " + tr("Try again:"))
		show_error("")
		return
	show_error(ShellApi.reason_text(reason))


func back() -> bool:
	if state == "connecting":
		cancel_connect()
		return true
	if password_box != null and password_box.visible:
		password_box.visible = false
		refit()
		return true
	close()
	return true
