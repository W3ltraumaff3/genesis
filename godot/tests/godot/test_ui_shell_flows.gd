extends TestCase
## Shell flows with fake services: the new-world options dictionary, address
## parsing, settings round trips, saves list, join/password handling, the
## lobby, sessions started by the app and Esc/pause handling.

const AREAS := ["ui"]
const Fakes := preload("res://tests/godot/test_ui_shell_fakes.gd")
const PREFS_TEST := "user://test_ui_shell_prefs.cfg"

var fakes: Fakes


func before_each() -> void:
	fakes = Fakes.new()
	fakes.install()


func after_each() -> void:
	fakes.uninstall()


# --- new world ------------------------------------------------------------------------

func test_new_world_solo_options() -> void:
	var d := NewWorldDialog.new()
	Fakes.mount(d)
	d.name_edit.text = "  Willowmere "
	d.seed_edit.text = "42"
	var o := d.options()
	assert_eq(o["name"], "Willowmere")
	assert_eq(o["mode"], "solo")
	assert_eq(o["size"], 192, "solo suggests Valley")
	assert_eq(o["seed"], 42)
	assert_eq(o["preset"], "wagon", "wagon start is the default")
	assert_eq(o["difficulty"], "normal")
	assert_eq(o["player_name"], "Mara", "solo uses the Settings name")
	assert_false(o.has("host"), "no host block in solo")
	assert_eq(NewWorldDialog.validate(o), "")
	Fakes.unmount(d)


func test_new_world_coop_and_rivals_options() -> void:
	var d := NewWorldDialog.new()
	Fakes.mount(d)
	d.mode_cards.select("coop", true)
	assert_true(d.host_box.visible, "host settings shown for co-op")
	assert_eq(int(d.size_cards.value), 512, "co-op with 8 own towns suggests Highlands")
	d.port_edit.text = "25000"
	d.password_edit.text = "pw"
	d.max_players.step(-2)
	assert_eq(int(d.size_cards.value), 384, "co-op with 6 suggests Region")
	d.upnp_check.button_pressed = false
	d.preset_seg.select("big_valley", true)
	d.difficulty_seg.select("hard", true)
	var o := d.options()
	assert_eq(o["mode"], "coop")
	assert_eq(o["preset"], "big_valley")
	assert_eq(o["difficulty"], "hard")
	assert_eq(o["host"], {"port": 25000, "password": "pw", "max_players": 6, "upnp": false, "lan": true})
	assert_eq(NewWorldDialog.validate(o), "")
	d.mode_cards.select("rivals", true)
	assert_eq(d.max_players.value, 4, "rival gods: at most 4")
	d.size_cards.select("512", true)
	d.mode_cards.select("solo", true)
	assert_eq(int(d.size_cards.value), 512, "a size the player picked stays")
	assert_false(d.host_box.visible)
	Fakes.unmount(d)


func test_new_world_validation() -> void:
	assert_true(NewWorldDialog.validate({"name": "", "size": 192, "mode": "solo"}) != "", "needs a name")
	assert_true(NewWorldDialog.validate({"name": "A", "size": 100, "mode": "solo"}) != "", "needs a valid size")
	var bad_port := {"name": "A", "size": 384, "mode": "coop", "player_name": "M",
			"host": {"port": -1, "max_players": 4}}
	assert_true(NewWorldDialog.validate(bad_port) != "", "port checked")
	var too_many := {"name": "A", "size": 384, "mode": "rivals", "player_name": "M",
			"host": {"port": 24713, "max_players": 6}}
	assert_true(NewWorldDialog.validate(too_many) != "", "rivals capped at 4")
	var no_name := {"name": "A", "size": 384, "mode": "coop", "player_name": " ",
			"host": {"port": 24713, "max_players": 4}}
	assert_true(NewWorldDialog.validate(no_name) != "", "host needs a player name")
	assert_eq(NewWorldDialog.parse_port("24713"), 24713)
	assert_eq(NewWorldDialog.parse_port("80"), -1, "privileged ports refused")
	assert_eq(NewWorldDialog.parse_port("70000"), -1)
	assert_eq(NewWorldDialog.parse_port("abc"), -1)
	assert_eq(NewWorldDialog.seed_from_text("123"), 123)
	assert_eq(NewWorldDialog.seed_from_text("river"), NewWorldDialog.seed_from_text("river"), "word seeds are stable")
	assert_true(NewWorldDialog.seed_from_text("river") >= 0)


func test_start_emits_options_and_remembers_host_settings() -> void:
	var d := NewWorldDialog.new()
	Fakes.mount(d)
	var got: Array = []
	d.start_requested.connect(func(o: Dictionary) -> void: got.append(o))
	d.mode_cards.select("coop", true)
	d.player_edit.text = "Hosty"
	d.port_edit.text = "24999"
	d._on_start()
	assert_eq(got.size(), 1, "start_requested once")
	assert_eq(ShellPrefs.get_value("host", "port"), 24999, "last port remembered")
	assert_eq(fakes.settings.player_name, "Hosty", "host name saved to Settings")
	d.name_edit.text = ""
	d._on_start()
	assert_eq(got.size(), 1, "invalid options don't start")
	assert_true(d.error_label.visible)
	Fakes.unmount(d)


# --- join -------------------------------------------------------------------------------

func test_parse_address() -> void:
	assert_eq(JoinDialog.parse_address("192.168.1.5"), {"ip": "192.168.1.5", "port": 24713})
	assert_eq(JoinDialog.parse_address(" host.example:25000 "), {"ip": "host.example", "port": 25000})
	assert_eq(JoinDialog.parse_address("[::1]:24800"), {"ip": "::1", "port": 24800})
	assert_eq(JoinDialog.parse_address("[fe80::1]"), {"ip": "fe80::1", "port": 24713})
	assert_eq(JoinDialog.parse_address(""), {})
	assert_eq(JoinDialog.parse_address("host:abc"), {})
	assert_eq(JoinDialog.parse_address("host:70000"), {})
	assert_eq(JoinDialog.parse_address("my host"), {})
	assert_eq(JoinDialog.parse_address("[::1"), {})
	assert_eq(JoinDialog.format_address("10.0.0.2", 24713), "10.0.0.2")
	assert_eq(JoinDialog.format_address("10.0.0.2", 25000), "10.0.0.2:25000")
	assert_eq(JoinDialog.format_address("::1", 25000), "[::1]:25000")


func test_parse_address_agrees_with_net() -> void:
	if not ResourceLoader.exists("res://src/autoload/net.gd"):
		return
	var net := load("res://src/autoload/net.gd") as Script
	if not ShellSaves.script_has(net, "parse_address"):
		return
	for t in ["192.168.1.5", "h:25000", "[::1]:24800", "", "h:x", "a b", "[::1"]:
		assert_eq(JoinDialog.parse_address(t), net.call("parse_address", t), "parse_address(%s)" % t)


func test_join_direct_and_password_flow() -> void:
	var d := JoinDialog.new()
	Fakes.mount(d)
	assert_true(fakes.net.called("start_lan_discovery").size() > 0, "LAN discovery started")
	d.address_edit.text = "nonsense:port"
	d._connect_direct()
	assert_true(d.error_label.visible, "bad address explained")
	assert_eq(fakes.net.called("join"), [])
	d.address_edit.text = "10.0.0.7:25000"
	d._connect_direct()
	assert_eq(fakes.net.called("join"), ["join", "10.0.0.7", 25000, "Mara", ""])
	assert_eq(d.state, "connecting")
	assert_eq(ShellPrefs.get_value("join", "last_address"), "10.0.0.7:25000")
	fakes.net.snapshot_progress.emit(5, 10)
	assert_near(d.progress.value, 0.5)
	fakes.net.connection_failed.emit("NET_ERR_PASSWORD")
	assert_eq(d.state, "browse")
	assert_true(d.password_box.visible, "password prompt after a wrong password")
	d.password_edit.text = "secret"
	fakes.net.calls.clear()
	d._submit_password()
	assert_eq(fakes.net.called("join"), ["join", "10.0.0.7", 25000, "Mara", "secret"])
	fakes.net.connection_failed.emit("NET_ERR_FULL")
	assert_eq(d.error_label.text, "text:NET_ERR_FULL", "errors use Net.reason_text")
	d.back()
	Fakes.unmount(d)
	assert_true(fakes.net.called("stop_lan_discovery").size() > 0, "LAN discovery stopped")


func test_join_lan_list() -> void:
	var d := JoinDialog.new()
	Fakes.mount(d)
	var games := [
		{"name": "Open", "ip": "192.168.1.2", "port": 24713, "players": 1, "max_players": 4, "mode": "coop", "password": false},
		{"name": "Locked", "ip": "192.168.1.3", "port": 24713, "players": 2, "max_players": 4, "mode": "rivals", "password": true},
	]
	d.refresh_lan(games)
	var rows := 0
	for c in d.lan_list.get_children():
		if not c.is_queued_for_deletion():
			rows += 1
	assert_eq(rows, 2, "one row per game")
	d.select_game(games[1])
	assert_true(d.password_box.visible, "locked game asks for the password first")
	assert_eq(fakes.net.called("join"), [])
	d.select_game(games[0])
	assert_eq(fakes.net.called("join"), ["join", "192.168.1.2", 24713, "Mara", ""])
	d.name_edit.text = ""
	fakes.net.calls.clear()
	d._set_state("browse")
	d.select_game(games[0])
	assert_eq(fakes.net.called("join"), [], "no join without a name")
	Fakes.unmount(d)


# --- settings ---------------------------------------------------------------------------

func test_prefs_round_trip_on_disk() -> void:
	ShellPrefs.configure(true, PREFS_TEST)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PREFS_TEST))
	var cfg := ConfigFile.new()
	cfg.set_value("graphics", "preset", "ultra")   # a section Settings owns
	cfg.save(PREFS_TEST)
	ShellPrefs.reload_prefs()
	assert_eq(ShellPrefs.get_value("audio", "music"), ShellPrefs.DEFAULTS["audio"]["music"], "defaults")
	ShellPrefs.set_value("audio", "music", 0.25)
	ShellPrefs.set_value("gameplay", "auto_accept_settlers", true)
	ShellPrefs.set_value("display", "fps_cap", 60)
	ShellPrefs.reload_prefs()
	assert_near(float(ShellPrefs.get_value("audio", "music")), 0.25)
	assert_eq(ShellPrefs.get_value("gameplay", "auto_accept_settlers"), true)
	assert_eq(ShellPrefs.get_value("display", "fps_cap"), 60)
	var back := ConfigFile.new()
	back.load(PREFS_TEST)
	assert_eq(back.get_value("graphics", "preset"), "ultra", "other sections kept")
	# Bad types in the file fall back to defaults.
	back.set_value("gameplay", "edge_pan", "yes please")
	back.save(PREFS_TEST)
	ShellPrefs.reload_prefs()
	assert_eq(ShellPrefs.get_value("gameplay", "edge_pan"), true)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PREFS_TEST))
	ShellPrefs.configure(false)


func test_prefs_notify() -> void:
	var seen: Array = []
	var cb := func(s: String, k: String, v: Variant) -> void: seen.append([s, k, v])
	ShellPrefs.notifier.changed.connect(cb)
	ShellPrefs.set_value("gameplay", "edge_pan", false)
	ShellPrefs.set_value("gameplay", "edge_pan", false)
	ShellPrefs.notifier.changed.disconnect(cb)
	assert_eq(seen, [["gameplay", "edge_pan", false]], "one notification per real change")


func test_settings_dialog_writes_settings() -> void:
	var d := SettingsDialog.new()
	Fakes.mount(d)
	d.set_preset("low")
	assert_eq(fakes.settings.graphics_preset, "low")
	assert_false(d.toggles["sdfgi"].button_pressed, "toggles follow the preset")
	d.set_override(true, "sdfgi")
	assert_eq(fakes.settings.graphics_overrides, {"sdfgi": true})
	d.reset_overrides()
	assert_eq(fakes.settings.graphics_overrides, {}, "reset clears overrides")
	d.set_ai("model", "llama3:8b")
	assert_eq(fakes.settings.ai["model"], "llama3:8b")
	assert_eq(fakes.settings.ai["provider"], "ollama", "other AI keys kept")
	d.provider_seg.select("disabled", true)
	assert_eq(fakes.settings.ai["provider"], "disabled")
	assert_true(d.model_option.disabled, "model picker off when AI is off")
	d.volume_rows["music"].slider.value = 0.3
	assert_near(float(ShellPrefs.get_value("audio", "music")), 0.3)
	d.auto_accept_check.button_pressed = true
	assert_eq(ShellPrefs.get_value("gameplay", "auto_accept_settlers"), true)
	d.set_color(3)
	assert_eq(ShellPrefs.get_value("player", "color"), 3)
	d.player_name_edit.text = "Elin"
	d.back()
	assert_eq(fakes.settings.player_name, "Elin", "name saved on close")
	assert_true(fakes.settings.saves > 0, "Settings.save_settings called")
	Fakes.unmount(d)


## Settings names the interface size a small window allows (1280x720 at
## 150 % lays out like 100 %, ShellPrefs.ui_scale_note).
func test_settings_note_when_interface_size_is_limited() -> void:
	ShellPrefs.set_value("gameplay", "ui_scale", 1.5, false)
	var d := SettingsDialog.new()
	d.note_window = Vector2i(1280, 720)
	Fakes.mount(d)
	d._refresh_ui_scale_note()
	assert_true(d.ui_scale_note.visible, "note shown")
	assert_has(d.ui_scale_note.text, "Interface size limited to 100 %")
	d.note_window = Vector2i(1920, 1080)
	ShellPrefs.set_value("gameplay", "ui_scale", 1.0, false)
	d._refresh_ui_scale_note()
	assert_false(d.ui_scale_note.visible, "no note when the size fits")
	Fakes.unmount(d)


func test_audio_tab_music_style_and_volumes() -> void:
	fakes.audio.music_style = "medieval"
	var d := SettingsDialog.new()
	Fakes.mount(d)
	assert_eq(d.music_seg.value, "original", "a missing pack shows the style that actually plays")
	assert_true(d.music_seg.button("medieval").disabled, "unlicensed pack can't be picked")
	assert_true(d.music_seg.button("medieval").tooltip_text.contains("Import the licensed pack"))
	assert_true(d.music_hint.visible)
	d.music_seg.select("original", true)
	d.set_music_style("medieval")
	assert_eq(fakes.audio.music_style, "medieval", "Audio.set_music_style called")
	assert_eq(ShellPrefs.get_value("audio", "music_style"), "medieval")
	assert_true(d.volume_rows.has("ui"), "interface sounds slider")
	d.volume_rows["ui"].slider.value = 0.4
	assert_near(float(ShellPrefs.get_value("audio", "ui")), 0.4)
	d.preview_volume("sfx")
	assert_eq(fakes.audio.played, ["ui_confirm"] as Array[String], "preview plays a sound")
	Fakes.unmount(d)
	fakes.audio.licensed = true
	var d2 := SettingsDialog.new()
	Fakes.mount(d2)
	assert_false(d2.music_seg.button("medieval").disabled, "licensed pack selectable")
	assert_false(d2.music_hint.visible)
	Fakes.unmount(d2)
	# Same dB mapping as AUDIO (20*log10).
	assert_near(ShellPrefs.linear_to_bus_db(0.5), linear_to_db(0.5), 0.0001)
	assert_near(ShellPrefs.linear_to_bus_db(0.0), -80.0, 0.0001)


func test_lan_title() -> void:
	assert_eq(JoinDialog.lan_title({"name": "Mara", "world": "Willowmere"}), "Willowmere — Mara")
	assert_eq(JoinDialog.lan_title({"name": "Mara", "world": ""}), "Mara")
	assert_eq(JoinDialog.lan_title({"name": "Mara"}), "Mara")


func test_graphics_toggles_are_real_preset_keys() -> void:
	if not ResourceLoader.exists("res://src/view/graphics_presets.gd"):
		return
	var presets: Dictionary = (load("res://src/view/graphics_presets.gd") as Script).get_script_constant_map()["PRESETS"]
	for t in SettingsDialog.TOGGLES:
		for p in presets:
			assert_true((presets[p] as Dictionary).has(t[0]), "%s is a %s preset field" % [t[0], p])
	for k in ["render_scale", "foliage_density"]:
		assert_true((presets["high"] as Dictionary).has(k), k)


func test_describe_ai_check() -> void:
	assert_eq(SettingsDialog.describe_check({"ok": true, "latency_ms": 42, "models": ["a", "b"]}),
			"Connected in 42 ms. 2 models available.")
	assert_true(SettingsDialog.describe_check({"ok": false, "error": "unreachable"}).begins_with("Can't reach"))
	assert_true(SettingsDialog.describe_check({"ok": false, "error": "HTTP 500"}).contains("HTTP 500"))


# --- saves ------------------------------------------------------------------------------

func test_saves_list_and_delete() -> void:
	var now := int(Time.get_unix_time_from_system())
	fakes.save.worlds = {
		"old_world": {"modified": now - 5000, "mode": "solo", "size": 192, "towns": 1, "people": 12, "tick": 1440 * 7},
		"new_world": {"modified": now - 10, "mode": "coop", "size": 384, "towns": 3, "people": 80, "tick": 0},
	}
	var list := ShellSaves.list()
	assert_eq(list.size(), 2)
	assert_eq(list[0]["name"], "new_world", "newest first")
	assert_eq(list[0]["title"], "New World")
	assert_eq(ShellSaves.newest()["name"], "new_world")
	assert_eq(ShellSaves.summary(list[1]), "Solo  ·  Valley  ·  1 town  ·  12 people  ·  Year 2, day 2")
	assert_eq(ShellSaves.unique_name("old_world"), "old_world 2")
	assert_eq(ShellSaves.unique_name("Fresh"), "Fresh")
	var d := LoadDialog.new()
	Fakes.mount(d)
	assert_eq(d.entries.size(), 2)
	var loaded: Array = []
	d.load_requested.connect(func(n: String, h: bool) -> void: loaded.append([n, h]))
	d._play("old_world")
	assert_eq(loaded, [["old_world", true]])
	d._ask_delete("old_world")
	assert_eq(fakes.save.deleted, [], "delete waits for confirmation")
	assert_true(d.back(), "Esc cancels the confirmation")
	assert_false(d.is_closing(), "dialog stays open")
	d._ask_delete("old_world")
	d._delete("old_world")
	assert_eq(fakes.save.deleted, ["old_world"])
	assert_eq(d.entries.size(), 1)
	Fakes.unmount(d)


func test_main_menu_continue() -> void:
	var m := MainMenu.new()
	Fakes.mount(m)
	assert_false(m.buttons["continue"].get_parent().visible, "no Continue without saves")
	fakes.save.worlds = {"vale": {"modified": int(Time.get_unix_time_from_system()) - 60}}
	m.refresh()
	assert_true(m.buttons["continue"].get_parent().visible, "Continue once a save exists")
	assert_eq(m.last_save()["name"], "vale")
	var got: Array = []
	m.action.connect(func(id: String) -> void: got.append(id))
	m.buttons["join"].emit_signal("pressed")
	assert_eq(got, ["join"])
	Fakes.unmount(m)


# --- lobby ------------------------------------------------------------------------------

func test_lobby_players_and_kick() -> void:
	var p := LobbyPanel.new()
	Fakes.mount(p)
	assert_eq(p.players().size(), 3)
	p.kick(2, true)
	assert_eq(fakes.net.called("kick"), ["kick", 2, true])
	assert_eq(LobbyPanel.describe_upnp("ok")["ok"], true)
	assert_eq(LobbyPanel.describe_upnp("failed: discover (3)")["ok"], false)
	assert_eq(LobbyPanel.describe_upnp("pending")["ok"], null)
	for ip in LobbyPanel.lan_addresses():
		assert_true(ip.begins_with("192.168.") or ip.begins_with("10.") or ip.begins_with("172."), "private only: %s" % ip)
	Fakes.unmount(p)


## QA: the lobby listed a virtual adapter (172.20.x, Hyper-V/WSL) before the
## real LAN address. Real adapters come first (192.168 > 10 > 172.16-31),
## virtual ones (vEthernet, WSL, Docker, VirtualBox, VMware ...) last and
## only as a quiet line; link-local, loopback, public and IPv6 are left out.
func test_lan_addresses_rank_real_adapters_first() -> void:
	var ifaces := [
		{"name": "{A1}", "friendly": "vEthernet (WSL (Hyper-V firewall))", "addresses": ["172.20.16.1", "fe80::1"]},
		{"name": "{B2}", "friendly": "Ethernet", "addresses": ["10.0.0.5"]},
		{"name": "{C3}", "friendly": "Wi-Fi", "addresses": ["192.168.1.23", "169.254.3.4", "fe80::2"]},
		{"name": "docker0", "friendly": "", "addresses": ["172.17.0.1"]},
		{"name": "{D4}", "friendly": "VirtualBox Host-Only Network", "addresses": ["192.168.56.1"]},
		{"name": "{E5}", "friendly": "Loopback Pseudo-Interface 1", "addresses": ["127.0.0.1"]},
		{"name": "{F6}", "friendly": "Ethernet 2", "addresses": ["81.2.3.4"]},
	]
	var c := LobbyPanel.lan_candidates(ifaces)
	var ips: Array[String] = []
	var virtual: Array[bool] = []
	for e in c:
		ips.append(str(e["ip"]))
		virtual.append(bool(e["virtual"]))
	assert_eq(ips, ["192.168.1.23", "10.0.0.5", "192.168.56.1", "172.17.0.1", "172.20.16.1"] as Array[String], "ranked")
	assert_eq(virtual, [false, false, true, true, true] as Array[bool], "virtual flags")
	assert_eq(str(c[0]["adapter"]), "Wi-Fi", "adapter name for the row")
	for n in ["Ethernet", "Wi-Fi", "WLAN", "Realtek PCIe GbE Family Controller", "Intel(R) Ethernet Connection I219-V", "eth0", "wlan0", "enp3s0"]:
		assert_false(LobbyPanel.is_virtual_adapter(n), "real: %s" % n)
	for n in ["vEthernet (Default Switch)", "VMware Network Adapter VMnet8", "virbr0", "veth12ab", "br-3f2a", "tap0",
			"Bluetooth Network Connection", "Hyper-V Virtual Ethernet Adapter", "vboxnet0", "tun0"]:
		assert_true(LobbyPanel.is_virtual_adapter(n), "virtual: %s" % n)
	assert_eq(LobbyPanel.private_rank("169.254.1.1"), -1, "link-local")
	assert_eq(LobbyPanel.private_rank("172.32.0.1"), -1, "not private")
	# The invite list: Copy rows for real adapters, virtual ones as a quiet line.
	var p := LobbyPanel.new()
	p.test_interfaces = ifaces
	Fakes.mount(p)
	p.refresh()
	var rows: Array[String] = []
	for e in p.invite_box.find_children("*", "LineEdit", true, false):
		rows.append((e as LineEdit).text)
	assert_true(rows.size() >= 2 and rows[0].begins_with("192.168.1.23") and rows[1].begins_with("10.0.0.5"), "real addresses first: %s" % [rows])
	for r in rows:
		assert_false(r.begins_with("172.20.") or r.begins_with("172.17.") or r.begins_with("192.168.56."), "no Copy row for a virtual adapter: %s" % r)
	var quiet := p.invite_box.find_child("VirtualAddresses", true, false) as Label
	assert_true(quiet != null and quiet.text.contains("172.20.16.1"), "virtual adapters named quietly")
	Fakes.unmount(p)
	# Only virtual adapters: they are shown (better than nothing).
	var only: Array[Dictionary] = LobbyPanel.lan_candidates([ifaces[0]])
	assert_true(only.size() == 1 and str(only[0]["ip"]) == "172.20.16.1", "a virtual adapter still shows when it is all there is")


## The game reopens on the monitor the player last used (owner: two
## 2560x1440 screens), with the last windowed size and position, fitted to
## screens that still exist.
func test_window_placement_prefs() -> void:
	ShellPrefs.configure(false)
	assert_eq(ShellPrefs.pick_screen(1, 2, 0), 1, "the saved second screen")
	assert_eq(ShellPrefs.pick_screen(2, 2, 0), 0, "a screen that is gone: the primary")
	assert_eq(ShellPrefs.pick_screen(-1, 2, 1), 1, "nothing saved: the primary")
	assert_eq(ShellPrefs.pick_screen(3, 1, 0), 0, "one screen left")
	assert_eq(ShellPrefs.pick_screen(0, 0, 0), 0, "no screen info")
	var right := Rect2i(2560, 0, 2560, 1400)   # usable area of the second screen
	assert_eq(ShellPrefs.fit_window_rect(Vector2i(2700, 100), Vector2i(1600, 900), right), Rect2i(2700, 100, 1600, 900), "kept as saved")
	assert_eq(ShellPrefs.fit_window_rect(Vector2i(100, 100), Vector2i(1600, 900), right).position, Vector2i(2560, 100), "moved onto the screen")
	assert_eq(ShellPrefs.fit_window_rect(Vector2i(4000, 1000), Vector2i(1600, 900), right), Rect2i(3520, 500, 1600, 900), "pulled back inside")
	assert_eq(ShellPrefs.fit_window_rect(Vector2i(2600, 0), Vector2i(4000, 3000), right).size, Vector2i(2560, 1400), "never larger than the screen")
	assert_eq(ShellPrefs.fit_window_rect(Vector2i(2600, 0), Vector2i(300, 200), right).size, ShellPrefs.MIN_WINDOW, "not uselessly small")
	assert_eq(ShellPrefs.fit_window_rect(Vector2i.ZERO, Vector2i.ZERO, right), Rect2i(), "nothing saved")
	var small := Rect2i(0, 0, 800, 600)
	assert_eq(ShellPrefs.fit_window_rect(Vector2i(0, 0), Vector2i(1600, 900), small).size, Vector2i(800, 600), "a small screen")
	# Defaults and a stored placement round trip (memory only in tests).
	assert_eq(int(ShellPrefs.get_value("display", "screen")), -1, "no screen saved yet")
	ShellPrefs.set_value("display", "screen", 1)
	ShellPrefs.set_value("display", "window_position", Vector2i(2700, 80))
	ShellPrefs.set_value("display", "window_size", Vector2i(1600, 900))
	assert_eq(ShellPrefs._vec(ShellPrefs.get_value("display", "window_size")), Vector2i(1600, 900))
	assert_eq(ShellPrefs._vec("garbage"), Vector2i.ZERO, "a broken value is ignored")
	# Headless: nothing is moved, nothing crashes; one screen means no Monitor option.
	ShellPrefs.restore_window()
	ShellPrefs.remember_window()
	ShellPrefs.move_to_screen(5)
	assert_true(ShellPrefs.screen_names().size() < 2, "no monitor list headless")
	var d := SettingsDialog.new()
	Fakes.mount(d)
	assert_true(d.monitor_option == null, "no Monitor row with one screen")
	Fakes.unmount(d)
	ShellPrefs.configure(false)


# --- app flow ----------------------------------------------------------------------------

func _main() -> Node:
	var main: Node = (load("res://src/main.tscn") as PackedScene).instantiate()
	main.set("valley_scene", "")
	var no_hud: Array[String] = []
	main.set("hud_scenes", no_hud)
	main.set("splash_enabled", false)
	main.set("release_caches_on_exit", false)
	Fakes.mount(main)
	return main


func test_begin_session_solo_and_host() -> void:
	var main := _main()
	assert_eq(main.call("begin_session", "solo", "Mara", {}, true), "")
	assert_eq(fakes.net.called("start_solo"), ["start_solo", "Mara", "solo", true])
	var err: String = main.call("begin_session", "coop", "Mara", {"port": 25000, "password": "x", "max_players": 4,
			"upnp": false, "lan": true}, false)
	assert_eq(err, "")
	var h := fakes.net.called("host")
	assert_eq(h[1], "Mara")
	assert_eq(h[2], {"port": 25000, "upnp": false, "lan": true, "password": "x", "mode": "coop", "max_players": 4,
			"reset_session": false})
	fakes.net.host_result = ERR_CANT_CREATE
	err = main.call("begin_session", "rivals", "Mara", {"port": 25000}, true)
	assert_eq(err, "text:NET_ERR_PORT", "port errors explained")
	Fakes.unmount(main)


func test_back_and_pause_flow() -> void:
	var main := _main()
	var d: NewWorldDialog = main.call("open_new_world")
	assert_true(main.call("top_screen") == d)
	assert_true(main.call("handle_back"), "Esc handled")
	assert_true(d.is_closing(), "Esc closes the dialog")
	# Pretend we are in game (solo): Esc opens the pause menu and pauses the world.
	main.set("state", 4)
	var m: Variant = main.get("menu")
	if m is ShellScreen:
		(m as ShellScreen).close()
	fakes.game.speed = 2
	assert_true(main.call("handle_back"))
	var top: Variant = main.call("top_screen")
	assert_true(top is PauseMenu, "pause menu opened")
	assert_eq(fakes.game.speed, 0, "solo world paused")
	(top as PauseMenu).back()
	assert_eq(fakes.game.speed, 2, "speed restored on resume")
	# HUD cancel handlers get Esc first.
	var handler := CancelHandler.new()
	handler.add_to_group("ui_cancel_handler")
	Fakes.mount(handler)
	assert_true(main.call("handle_back"))
	assert_eq(handler.cancels, 1)
	assert_false(main.call("top_screen") is PauseMenu, "consumed Esc does not open the pause menu")
	Fakes.unmount(handler)
	# Online worlds keep running.
	fakes.net.online = true
	fakes.game.speed = 1
	main.call("open_pause")
	assert_eq(fakes.game.speed, 1, "online: no pause")
	Fakes.unmount(main)


func test_save_game_and_leave() -> void:
	var main := _main()
	fakes.game.world = RefCounted.new()
	fakes.game.world_name = "willowmere"
	main.set("state", 4)
	assert_true(main.call("save_game"))
	assert_eq(fakes.game.saves, 1)
	fakes.game.authority = false
	assert_false(main.call("save_game"), "clients can't save")
	fakes.game.authority = true
	main.call("leave_to_menu")
	assert_eq(fakes.game.saves, 2, "saved on leaving")
	assert_true(fakes.net.called("leave").size() > 0, "session left")
	assert_true(fakes.game.world == null, "world closed")
	assert_eq(int(main.get("state")), 2, "back in the menu")
	Fakes.unmount(main)


func test_hud_hooks_and_auto_accept() -> void:
	var main := _main()
	var m: Variant = main.get("menu")
	if m is ShellScreen:
		(m as ShellScreen).close()
	main.set("state", 4)
	var hud := FakeHud.new()
	(main.get("hud") as Control).add_child(hud)
	main.set("hud_instance", hud)
	hud.connect("menu_requested", Callable(main, "_on_hud_menu_requested"))
	hud.menu_requested.emit()
	var top: Variant = main.call("top_screen")
	assert_true(top is PauseMenu, "HUD menu button opens the pause menu")
	assert_false(hud.input_enabled, "HUD input off while a menu is open")
	(top as PauseMenu).back()
	assert_true(hud.input_enabled, "HUD input back on")
	ShellPrefs.set_value("gameplay", "auto_accept_settlers", true)
	assert_eq(fakes.net.called("submit_command"), ["submit_command", {"type": "set_auto_accept", "enabled": true}],
			"auto-accept setting reaches the simulation")
	Fakes.unmount(main)


class FakeHud extends Control:
	signal menu_requested
	var input_enabled := true


class CancelHandler extends Node:
	var cancels := 0

	func consume_cancel() -> bool:
		cancels += 1
		return true
