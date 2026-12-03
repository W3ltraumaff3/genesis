class_name LobbyPanel
extends ShellDialog
## "Players and invites" for the host: everyone in the world with colour,
## role and permissions (Session), kick and ban, plus how friends can join:
## LAN and internet addresses with copy buttons and the UPnP status.

const ROLE_NAMES := {"host": "Host", "builder": "Builder", "visitor": "Visitor"}
const PERM_NAMES := [["build", "Build"], ["demolish", "Demolish"], ["spend", "Spend stock"], ["powers", "Powers"]]

var players_box: VBoxContainer
var invite_box: VBoxContainer
var upnp_label: Label
var _hooked: Array = []
var _confirm_kick := -1
var _confirm_ban := false


func _init() -> void:
	super._init()
	dialog_width = UiTokens.DIALOG_WIDTH_L
	title_text = TranslationServer.translate("Players and invites")


func build() -> void:
	var cols := UiKit.hbox(UiTokens.SPACE_XL)
	body.add_child(cols)
	var left := UiKit.vbox(UiTokens.SPACE_M)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.6
	left.add_child(UiKit.section(tr("In this world")))
	players_box = UiKit.vbox(UiTokens.SPACE_S)
	left.add_child(players_box)
	cols.add_child(left)
	var right := PanelContainer.new()
	right.theme_type_variation = "InsetPanel"
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	invite_box = UiKit.vbox(UiTokens.SPACE_M)
	right.add_child(invite_box)
	cols.add_child(right)
	add_footer_spacer()
	add_footer_button(tr("Done"), "PrimaryButton", back, 140)
	for pair in [["Session", "players_changed"], ["Net", "players_changed"], ["Net", "upnp_status_changed"]]:
		var n := ShellApi.node(pair[0])
		if n != null and n.has_signal(pair[1]):
			var cb := func(_a: Variant = null) -> void: refresh()
			n.connect(pair[1], cb)
			_hooked.append([n, pair[1], cb])
	refresh()


func _exit_tree() -> void:
	for h in _hooked:
		if is_instance_valid(h[0]) and (h[0] as Object).is_connected(h[1], h[2]):
			(h[0] as Object).disconnect(h[1], h[2])
	_hooked.clear()


func refresh() -> void:
	if players_box == null:
		return
	_build_players()
	_build_invites()
	refit()


# --- players ------------------------------------------------------------------------

func players() -> Array:
	var p: Variant = ShellApi.prop("Session", "players", {})
	var out: Array = []
	if p is Dictionary:
		var ids: Array = (p as Dictionary).keys()
		ids.sort()
		for id in ids:
			out.append(p[id])
	return out


func _build_players() -> void:
	for c in players_box.get_children():
		c.queue_free()
	var me := ShellApi.local_player_id()
	var list := players()
	if list.is_empty():
		players_box.add_child(UiKit.label(tr("Nobody here yet."), "Caption"))
		return
	for p in list:
		players_box.add_child(_player_row(p, int(p.get("id", 0)) == me))


func _player_row(p: Dictionary, is_me: bool) -> Control:
	var id := int(p.get("id", 0))
	var card := PanelContainer.new()
	card.theme_type_variation = "CardPanel"
	var v := UiKit.vbox(UiTokens.SPACE_S)
	card.add_child(v)
	var top := UiKit.hbox(UiTokens.SPACE_M)
	var dot := Panel.new()
	dot.custom_minimum_size = Vector2(22, 22)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var col: Variant = p.get("color", Color.GRAY)
	dot.add_theme_stylebox_override("panel", GenesisTheme.flat(col if col is Color else Color(str(col)), UiTokens.WOOD_DARK, 2, 11, Vector4.ZERO))
	top.add_child(dot)
	var name_col := UiKit.vbox(0)
	name_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_col.add_child(UiKit.label(str(p.get("name", "?")) + ("  " + tr("(you)") if is_me else ""), "HeaderSmall"))
	var online := bool(p.get("connected", false)) or is_me
	var st := UiKit.label(tr("Online") if online else tr("Away"), "Caption")
	st.add_theme_color_override("font_color", UiTokens.LEAF if online else UiTokens.INK_FAINT)
	name_col.add_child(st)
	top.add_child(name_col)
	var role := str(p.get("role", "builder"))
	if is_me or role == "host":
		top.add_child(UiKit.label(tr(ROLE_NAMES.get(role, role)), "KeyHint"))
	else:
		var roles: Array = ["builder", "visitor"]
		var names: Array = []
		for r in roles:
			names.append(tr(ROLE_NAMES[r]))
		var opt := UiKit.option(names, maxi(roles.find(role), 0))
		opt.custom_minimum_size = Vector2(150, 40)
		opt.size_flags_horizontal = Control.SIZE_SHRINK_END
		opt.item_selected.connect(func(i: int) -> void: ShellApi.call_on("Net", "set_player_role", [id, roles[i]]))
		top.add_child(opt)
		if _confirm_kick == id:
			top.add_child(UiKit.button(tr("Keep"), "GhostButton", func() -> void:
				_confirm_kick = -1
				refresh()))
			top.add_child(UiKit.button(tr("Ban") if _confirm_ban else tr("Remove"), "DangerButton", kick.bind(id, _confirm_ban)))
		else:
			top.add_child(UiKit.button(tr("Remove"), "GhostButton", func() -> void:
				_confirm_kick = id
				_confirm_ban = false
				refresh()))
			top.add_child(UiKit.button(tr("Ban"), "GhostButton", func() -> void:
				_confirm_kick = id
				_confirm_ban = true
				refresh()))
	v.add_child(top)
	if not is_me and role != "host":
		var perms := UiKit.hbox(UiTokens.SPACE_L)
		var given: Dictionary = p.get("perms", {}) if p.get("perms") is Dictionary else {}
		for pr in PERM_NAMES:
			var c := UiKit.check(tr(pr[1]), bool(given.get(pr[0], false)), false)
			c.disabled = role == "visitor"
			c.toggled.connect(func(on: bool) -> void: ShellApi.call_on("Net", "set_permission", [id, pr[0], on]))
			perms.add_child(c)
		v.add_child(UiKit.margin(perms, 34, 0, 0, 0))
	return card


func kick(id: int, ban: bool) -> void:
	_confirm_kick = -1
	ShellApi.call_on("Net", "kick", [id, ban])
	refresh()


# --- invites ---------------------------------------------------------------------------

## Private IPv4 addresses of this machine (LAN invites).
static func lan_addresses() -> Array[String]:
	var out: Array[String] = []
	for a in IP.get_local_addresses():
		var s := str(a)
		if s.begins_with("192.168.") or s.begins_with("10.") or _is_172_private(s):
			if not out.has(s):
				out.append(s)
	out.sort()
	return out


static func _is_172_private(s: String) -> bool:
	if not s.begins_with("172."):
		return false
	var parts := s.split(".")
	return parts.size() == 4 and int(parts[1]) >= 16 and int(parts[1]) <= 31


## Player-facing UPnP status: {text, ok (true/false/null while pending)}.
static func describe_upnp(status: String) -> Dictionary:
	if status == "ok":
		return {"text": TranslationServer.translate("Your router opened the port. Friends can join over the internet."), "ok": true}
	if status == "pending":
		return {"text": TranslationServer.translate("Asking your router to open the port ..."), "ok": null}
	if status == "":
		return {"text": TranslationServer.translate("Port opening is switched off. Friends on your network can still join."), "ok": null}
	return {"text": TranslationServer.translate("Your router did not open the port. Forward the UDP port to this PC, or play on the same network."), "ok": false}


func _build_invites() -> void:
	for c in invite_box.get_children():
		c.queue_free()
	invite_box.add_child(UiKit.label(tr("Invite friends"), "HeaderSmall"))
	var port := int(ShellApi.prop("Net", "active_port", JoinDialog.DEFAULT_PORT))
	invite_box.add_child(UiKit.label(tr("On your network"), "Muted"))
	var lan := lan_addresses()
	if lan.is_empty():
		invite_box.add_child(UiKit.label(tr("No network address found."), "Caption"))
	for ip in lan:
		invite_box.add_child(_address_row(JoinDialog.format_address(ip, port)))
	invite_box.add_child(UiKit.label(tr("Over the internet"), "Muted"))
	var ext := str(ShellApi.prop("Net", "external_ip", ""))
	if ext != "":
		invite_box.add_child(_address_row(JoinDialog.format_address(ext, port)))
	var up := describe_upnp(str(ShellApi.prop("Net", "upnp_status", "")))
	upnp_label = UiKit.label(str(up["text"]), "Caption", true)
	if up["ok"] != null:
		upnp_label.add_theme_color_override("font_color", UiTokens.LEAF if bool(up["ok"]) else UiTokens.BERRY)
	invite_box.add_child(upnp_label)
	invite_box.add_child(UiKit.separator())
	var mode := str(ShellApi.prop("Session", "mode", "coop"))
	invite_box.add_child(UiKit.label("%s  ·  %s" % [tr(ShellSaves.MODE_NAMES.get(mode, mode)),
			tr("up to %d players") % int(ShellApi.prop("Net", "max_players", 8))], "Caption"))
	invite_box.add_child(UiKit.label(tr("UDP port %d") % port, "Caption"))


func _address_row(text: String) -> Control:
	var h := UiKit.hbox(UiTokens.SPACE_S)
	var e := UiKit.line_edit(text)
	e.editable = false
	h.add_child(e)
	h.add_child(UiKit.button(tr("Copy"), "SecondaryButton", func() -> void:
		DisplayServer.clipboard_set(text)
		app_call("toast", [tr("Copied %s") % text])))
	return h
