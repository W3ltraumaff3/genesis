class_name LobbyPanel
extends ShellDialog
## The Players panel (ui.md §2.8), for the host ("Players and invites") and
## clients ("Players"): everyone in the world with colour, name, their town,
## role, ping and connection state (Net.status_of), and "Go to their town"
## (camera jump through Main.go_to_town). The host also gets roles,
## permissions, kick and ban, plus how friends can join: LAN and internet
## addresses with copy buttons and the UPnP status. While a new multiplayer
## world waits for players (Game.waiting) a header shows "Waiting for players
## (n/max)" and, for the host, Start (any time, even alone); while it runs the
## host can pause and continue it here. Clients only read and jump.

const ROLE_NAMES := {"host": "Host", "builder": "Builder", "visitor": "Visitor"}
const PERM_NAMES := [["build", "Build"], ["demolish", "Demolish"], ["spend", "Spend stock"], ["powers", "Powers"]]

var players_box: VBoxContainer
var invite_box: VBoxContainer
## Tests: interfaces for the invite list instead of the machine's.
var test_interfaces: Array = []
var upnp_label: Label
var waiting_box: PanelContainer
var waiting_title: Label
var waiting_caption: Label
var start_button: Button
var invite_panel: PanelContainer
## Player id -> the Label with their state and ping (updated in place, so the
## host's open pickers survive the 2 s status updates).
var status_labels: Dictionary = {}
## Player id -> their "Go to their town" button.
var goto_buttons: Dictionary = {}
var _hooked: Array = []
var _confirm_kick := -1
var _confirm_ban := false


func _init() -> void:
	super._init()
	dialog_width = UiTokens.DIALOG_WIDTH_L
	title_text = TranslationServer.translate("Players and invites") if is_host() else TranslationServer.translate("Players")


func build() -> void:
	var cols := UiKit.hbox(UiTokens.SPACE_XL)
	body.add_child(cols)
	var left := UiKit.vbox(UiTokens.SPACE_M)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.6
	waiting_box = PanelContainer.new()
	waiting_box.theme_type_variation = "InsetPanel"
	var wrow := UiKit.hbox(UiTokens.SPACE_M)
	var wtext := UiKit.vbox(2)
	wtext.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	waiting_title = UiKit.label("", "HeaderSmall")
	waiting_caption = UiKit.label("", "Caption", true)
	wtext.add_child(waiting_title)
	wtext.add_child(waiting_caption)
	wrow.add_child(wtext)
	start_button = UiKit.button(tr("Start"), "PrimaryButton", start_world)
	start_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	start_button.custom_minimum_size = Vector2(150, 0)
	wrow.add_child(start_button)
	waiting_box.add_child(wrow)
	left.add_child(waiting_box)
	left.add_child(UiKit.section(tr("In this world")))
	players_box = UiKit.vbox(UiTokens.SPACE_S)
	left.add_child(players_box)
	cols.add_child(left)
	var right := PanelContainer.new()
	right.theme_type_variation = "InsetPanel"
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	invite_box = UiKit.vbox(UiTokens.SPACE_M)
	right.add_child(invite_box)
	right.visible = is_host()
	invite_panel = right
	cols.add_child(right)
	add_footer_spacer()
	add_footer_button(tr("Done"), "PrimaryButton", back, 140)
	for pair in [["Session", "players_changed"], ["Net", "players_changed"], ["Net", "upnp_status_changed"],
			["Game", "clock_changed"], ["Game", "command_applied"], ["Net", "player_status_changed"]]:
		var n := ShellApi.node(pair[0])
		if n != null and n.has_signal(pair[1]):
			var cb := func(_a: Variant = null, _b: Variant = null) -> void: refresh()
			if pair[1] == "player_status_changed":
				cb = func(_a: Variant = null, _b: Variant = null) -> void: refresh_status()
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
	_build_waiting()
	_build_players()
	if is_host():
		_build_invites()
	refit()


## Ping and connection state only (Net.player_status_changed, every 2 s).
func refresh_status() -> void:
	for id in status_labels:
		var l: Label = status_labels[id]
		if is_instance_valid(l):
			_apply_status(l, int(id))


## True on the host (or solo/dedicated): role, permission and kick controls.
static func is_host() -> bool:
	return not ShellApi.is_client()


static func is_waiting() -> bool:
	return bool(ShellApi.prop("Game", "waiting", false))


func connected_count() -> int:
	var n := 0
	var me := ShellApi.local_player_id()
	for p in players():
		if bool(p.get("connected", false)) or int(p.get("id", 0)) == me:
			n += 1
	return n


## True while the world is paused (not waiting).
static func is_paused() -> bool:
	return not is_waiting() and int(ShellApi.prop("Game", "speed", 1)) == 0


func _build_waiting() -> void:
	if is_waiting():
		waiting_box.visible = true
		waiting_title.text = tr("Waiting for players (%d/%d)") % [connected_count(), int(ShellApi.prop("Net", "max_players", 8))]
		waiting_caption.text = tr("Start whenever you like, alone or together. Players who join later get their own start too.") \
				if is_host() else tr("The host starts the world. Look around meanwhile.")
		start_button.text = tr("Start")
		start_button.visible = is_host()
		return
	# Running: the host may pause and continue here; clients see who paused.
	var paused := is_paused()
	waiting_box.visible = (is_host() and ShellApi.has_world()) or paused
	if not waiting_box.visible:
		return
	var by := int(ShellApi.prop("Game", "paused_by", 0))
	var who := str(ShellApi.call_on("Session", "player_name", [by], "")) if by != 0 else ""
	if paused:
		waiting_title.text = tr("Paused by %s") % who if who != "" else tr("The world is paused")
		waiting_caption.text = tr("Continue when everyone is ready.") if is_host() else tr("The host continues the world.")
	else:
		waiting_title.text = tr("The world is running")
		waiting_caption.text = tr("Pause it for everyone, for a break or a talk.")
	start_button.text = tr("Continue") if paused else tr("Pause")
	start_button.visible = is_host()


## Host: ends waiting for players (any number of players) and closes the
## panel; while running, pauses or continues the world for everyone.
func start_world() -> void:
	if not is_host():
		return
	if not is_waiting():
		toggle_pause()
		return
	if ShellApi.has(ShellApi.game(), "start_play"):
		ShellApi.call_on("Game", "start_play", [ShellApi.local_player_id()])
	else:
		ShellApi.call_on("Game", "set_speed", [1])
	app_call("toast", [tr("The world is running.")])
	back()


## Host: pause (by the local player) or continue the running world.
func toggle_pause() -> void:
	if not is_host() or is_waiting():
		return
	var me := ShellApi.local_player_id()
	if is_paused():
		if ShellApi.has(ShellApi.game(), "start_play"):
			ShellApi.call_on("Game", "start_play", [me])
		else:
			ShellApi.call_on("Game", "set_speed", [1])
	else:
		var g := ShellApi.game()
		if g != null and g.has_method("set_speed") and g.get_method_argument_count("set_speed") >= 2:
			g.call("set_speed", 0, me)
		else:
			ShellApi.call_on("Game", "set_speed", [0])
	refresh()


## Id of the town a player plays from (0 when none yet).
static func town_id_of(id: int) -> int:
	var w: Object = ShellApi.world()
	if w == null or not ("towns" in w):
		return 0
	var towns: Dictionary = w.get("towns")
	var homes: Variant = w.get("player_homes") if "player_homes" in w else {}
	var tid := int((homes as Dictionary).get(id, 0)) if homes is Dictionary else 0
	if tid == 0 or not towns.has(tid):
		for k in World.sorted_ids(towns):
			if int((towns[k] as Object).get("founder_player")) == id:
				tid = int(k)
				break
	return tid if towns.has(tid) else 0


## Ping and connection state of a player from Net ({ping, state}); without
## Net from the Session's connected flag.
static func status_of(p: Dictionary, is_me: bool) -> Dictionary:
	var id := int(p.get("id", 0))
	var st: Variant = ShellApi.call_on("Net", "status_of", [id], null)
	if st is Dictionary and (st as Dictionary).has("state"):
		return st
	return {"ping": -1, "state": "connected" if bool(p.get("connected", false)) or is_me else "away"}


## "Online  ·  42 ms" / "Reconnecting ..." / "Away".
static func status_text(st: Dictionary) -> String:
	var state := str(st.get("state", "away"))
	var text := TranslationServer.translate(str({"connected": "Online", "reconnecting": "Reconnecting ...",
			"away": "Away"}.get(state, "Away")))
	var ping := int(st.get("ping", -1))
	if state == "connected" and ping > 0:
		text += "  ·  " + TranslationServer.translate("%d ms") % ping
	return text


static func status_color(st: Dictionary) -> Color:
	match str(st.get("state", "away")):
		"connected":
			return UiTokens.LEAF
		"reconnecting":
			return UiTokens.GOLD_DEEP
	return UiTokens.INK_FAINT


## Name of the town a player plays from ("" when none), for the player list.
static func town_text(id: int) -> String:
	var tid := town_id_of(id)
	if tid == 0:
		return ""
	var t: Object = (ShellApi.world().get("towns") as Dictionary)[tid]
	if int(t.get("founder_player")) == id:
		return str(t.get("name"))
	return TranslationServer.translate("builds in %s") % str(t.get("name"))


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
	status_labels.clear()
	goto_buttons.clear()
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
	var info := UiKit.hbox(UiTokens.SPACE_S)
	var st := UiKit.label("", "Caption")
	status_labels[id] = st
	_apply_status(st, id)
	info.add_child(st)
	var town := town_text(id)
	if town != "":
		info.add_child(UiKit.label("·  " + town, "Caption"))
	name_col.add_child(info)
	top.add_child(name_col)
	var tid := town_id_of(id)
	if tid != 0:
		var go := UiKit.button(tr("Go to my town") if is_me else tr("Go to their town"), "SecondaryButton",
				go_to_town.bind(tid))
		var tname := str(((ShellApi.world().get("towns") as Dictionary)[tid] as Object).get("name"))
		go.tooltip_text = tr("Move the camera to %s") % tname
		go.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		goto_buttons[id] = go
		top.add_child(go)
	var role := str(p.get("role", "builder"))
	if is_me or role == "host" or not is_host():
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
	if not is_me and role != "host" and is_host():
		var perms := UiKit.hbox(UiTokens.SPACE_L)
		var given: Dictionary = p.get("perms", {}) if p.get("perms") is Dictionary else {}
		for pr in PERM_NAMES:
			var c := UiKit.check(tr(pr[1]), bool(given.get(pr[0], false)), false)
			c.disabled = role == "visitor"
			c.toggled.connect(func(on: bool) -> void: ShellApi.call_on("Net", "set_permission", [id, pr[0], on]))
			perms.add_child(c)
		v.add_child(UiKit.margin(perms, 34, 0, 0, 0))
	return card


func _apply_status(l: Label, id: int) -> void:
	var me := id == ShellApi.local_player_id()
	var p: Dictionary = {"id": id}
	for q in players():
		if int(q.get("id", 0)) == id:
			p = q
	var st := status_of(p, me)
	l.text = status_text(st)
	l.add_theme_color_override("font_color", status_color(st))


## Closes the menus and looks at the town (Main.go_to_town).
func go_to_town(town_id: int) -> void:
	app_call("go_to_town", [town_id])


func kick(id: int, ban: bool) -> void:
	_confirm_kick = -1
	ShellApi.call_on("Net", "kick", [id, ban])
	refresh()


# --- invites ---------------------------------------------------------------------------

## Adapter names that are virtual (Hyper-V, WSL, Docker, VirtualBox, VMware,
## container bridges, VPN tunnels, Bluetooth): friends on the LAN cannot
## reach the host there. Matched lowercase against the name and friendly name.
const VIRTUAL_ADAPTERS: Array[String] = ["vethernet", "hyper-v", "wsl", "docker", "virtualbox", "vbox",
		"vmware", "vmnet", "virbr", "veth", "br-", "lxc", "lxd", "cni", "flannel", "podman", "loopback",
		"bluetooth", "tap", "tun", "utun", "zerotier", "tailscale", "wireguard", "npcap", "teredo", "isatap",
		"virtual"]


## Private IPv4 addresses of this machine for LAN invites, best first: real
## adapters before virtual ones, 192.168.x before 10.x before 172.16-31.x
## (the usual range of WSL, Hyper-V and Docker). Link-local 169.254.x, IPv6
## and public addresses are left out.
static func lan_addresses() -> Array[String]:
	var out: Array[String] = []
	for e in lan_candidates(_interfaces()):
		out.append(str(e["ip"]))
	return out


## Same as lan_addresses() with the adapter name and a `virtual` flag:
## [{ip, adapter, virtual}], best first.
static func lan_candidates(interfaces: Array) -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	var seen := {}
	for iface in interfaces:
		var d: Dictionary = iface
		var adapter := str(d.get("friendly", "")).strip_edges()
		if adapter == "":
			adapter = str(d.get("name", ""))
		var virtual := is_virtual_adapter(str(d.get("name", "")) + " " + str(d.get("friendly", "")))
		for a in d.get("addresses", []):
			var ip := str(a)
			var rank := private_rank(ip)
			if rank < 0 or seen.has(ip):
				continue
			seen[ip] = true
			list.append({"ip": ip, "adapter": adapter, "virtual": virtual, "rank": rank + (10 if virtual else 0)})
	# Sorted by rank, then address.
	var keyed := {}
	for e in list:
		keyed["%02d|%s" % [int(e["rank"]), _ip_key(str(e["ip"]))]] = e
	var keys := keyed.keys()
	keys.sort()
	var out: Array[Dictionary] = []
	for k in keys:
		var e: Dictionary = keyed[k]
		e.erase("rank")
		out.append(e)
	return out


## 0 for 192.168.x, 1 for 10.x, 2 for 172.16-31.x, -1 for anything else
## (public, link-local 169.254.x, loopback, IPv6).
static func private_rank(ip: String) -> int:
	if ip.contains(":") or ip.split(".").size() != 4:
		return -1
	if ip.begins_with("192.168."):
		return 0
	if ip.begins_with("10."):
		return 1
	if _is_172_private(ip):
		return 2
	return -1


static func is_virtual_adapter(name: String) -> bool:
	var n := name.to_lower()
	for k in VIRTUAL_ADAPTERS:
		if k == "tap" or k == "tun" or k == "veth" or k == "cni":
			# Short Linux names: only as a word start ("tap0", "tun1"), not inside words.
			for word in n.replace("(", " ").replace(")", " ").replace("-", " ").split(" ", false):
				if word.begins_with(k):
					return true
			continue
		if n.contains(k):
			return true
	return false


static func _ip_key(ip: String) -> String:
	var parts := ip.split(".")
	var key := ""
	for p in parts:
		key += "%03d" % int(p)
	return key


## The machine's interfaces ({name, friendly, addresses}); falls back to the
## bare address list where interfaces are not available.
static func _interfaces() -> Array:
	var ifaces: Array = IP.get_local_interfaces()
	if ifaces.is_empty():
		return [{"name": "", "friendly": "", "addresses": IP.get_local_addresses()}]
	return ifaces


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
	var lan := lan_candidates(test_interfaces if not test_interfaces.is_empty() else _interfaces())
	if lan.is_empty():
		invite_box.add_child(UiKit.label(tr("No network address found."), "Caption"))
	# Real adapters get a Copy row; virtual ones (WSL, Hyper-V, Docker ...)
	# only a quiet line, unless there is nothing else.
	var real := lan.filter(func(e: Dictionary) -> bool: return not bool(e["virtual"]))
	for e in (real if not real.is_empty() else lan):
		invite_box.add_child(_address_row(JoinDialog.format_address(str(e["ip"]), port), str(e["adapter"])))
	if not real.is_empty() and real.size() < lan.size():
		var others: Array[String] = []
		for e in lan:
			if bool(e["virtual"]):
				others.append("%s (%s)" % [e["ip"], e["adapter"]])
		var l := UiKit.label(tr("Virtual adapters, not for friends: %s") % ", ".join(others), "Caption", true)
		l.name = "VirtualAddresses"
		invite_box.add_child(l)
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


func _address_row(text: String, adapter: String = "") -> Control:
	var h := UiKit.hbox(UiTokens.SPACE_S)
	var e := UiKit.line_edit(text)
	e.editable = false
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if adapter != "":
		e.tooltip_text = adapter
	h.add_child(e)
	if adapter != "":
		var al := UiKit.label(adapter, "Caption")
		al.clip_text = true
		al.custom_minimum_size = Vector2(90, 0)
		al.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(al)
	h.add_child(UiKit.button(tr("Copy"), "SecondaryButton", func() -> void:
		DisplayServer.clipboard_set(text)
		app_call("toast", [tr("Copied %s") % text])))
	return h
