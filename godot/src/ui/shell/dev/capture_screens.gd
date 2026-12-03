extends Node
## Dev tool: renders every shell screen and saves screenshots (docs/specs/ui.md §8).
## Needs a GPU (take the GPU lock, docs/specs/README.md §5):
##   godot --path godot --resolution 1920x1080 res://src/ui/shell/dev/capture_screens.tscn -- out=docs/screenshots/ui [only=menu,join]
## Uses demo data for lists (LAN games, saves, players); nothing is written to user://.

const MAIN := "res://src/main.tscn"

var out_dir := "res://docs/screenshots/ui"
var only: PackedStringArray = []
var app: Node


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			out_dir = a.trim_prefix("out=")
			if not out_dir.begins_with("res://") and not out_dir.is_absolute_path():
				out_dir = "res://" + out_dir
		elif a.begins_with("only="):
			only = a.trim_prefix("only=").split(",", false)
	ShellPrefs.configure(false)
	ShellPrefs.reset_to_defaults()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir))
	_run.call_deferred()


func _wants(n: String) -> bool:
	return only.is_empty() or only.has(n)


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if img.get_width() > 1920:
		img.resize(1920, int(round(img.get_height() * 1920.0 / img.get_width())), Image.INTERPOLATE_LANCZOS)
	var path := ProjectSettings.globalize_path(out_dir.path_join(n + ".jpg"))
	img.save_jpg(path, 0.86)
	print("saved ", path)


func _run() -> void:
	var settings := get_node_or_null("/root/Settings")
	if settings != null and "player_name" in settings:
		settings.set("player_name", "Mara")
	var packed := load(MAIN) as PackedScene
	app = packed.instantiate()
	app.set("splash_enabled", false)
	app.set("valley_scene", "")
	var no_hud: Array[String] = []
	app.set("hud_scenes", no_hud)
	get_tree().root.add_child.call_deferred(app)
	await get_tree().process_frame
	await get_tree().process_frame
	if _wants("splash"):
		var s := SplashScreen.new()
		s.duration = 30.0
		app.call("push_screen", s, app.get("overlay_root"))
		await _wait(2.6)
		await _shot("01_splash")
		s.queue_free()
		await _wait(0.2)
	if _wants("menu"):
		await _wait(1.5)
		await _shot("02_main_menu")
	if _wants("new"):
		var d: NewWorldDialog = app.call("open_new_world")
		d.name_edit.text = "Willowmere"
		await _wait(0.9)
		await _shot("03_new_world_solo")
		d.mode_cards.select("coop", true)
		d.max_players.set_value(6)
		await _wait(0.5)
		d.scroll.scroll_vertical = 10000
		await _wait(0.4)
		await _shot("04_new_world_coop")
		d.close()
		await _wait(0.3)
	if _wants("join"):
		var j: JoinDialog = app.call("open_join")
		await _wait(0.4)
		j.refresh_lan([
			{"name": "Tobias", "world": "Amberdale", "ip": "192.168.1.23", "port": 24713, "players": 2, "max_players": 4, "mode": "coop", "password": false},
			{"name": "Elin", "world": "Rival Highlands", "ip": "192.168.1.40", "port": 24800, "players": 3, "max_players": 4, "mode": "rivals", "password": true},
		])
		j.address_edit.text = "my-home-server.example:24713"
		await _wait(0.8)
		await _shot("05_join")
		j.target = {"ip": "192.168.1.23", "port": 24713, "name": "Amberdale — Tobias"}
		j._set_state("connecting")
		j.connecting_label.text = tr("Joining %s") % "Amberdale — Tobias"
		j._on_progress(14, 22)
		await _wait(0.8)
		await _shot("06_join_connecting")
		j._set_state("browse")
		j.close()
		await _wait(0.3)
	if _wants("load"):
		var l: LoadDialog = app.call("open_load")
		var now := int(Time.get_unix_time_from_system())
		l.show_entries([
			{"name": "willowmere", "title": "Willowmere", "modified": now - 1800, "mode": "solo", "size": 192, "towns": 1, "people": 34, "tick": 1440 * 9 + 300},
			{"name": "amberdale", "title": "Amberdale", "modified": now - 90000, "mode": "coop", "size": 384, "towns": 3, "people": 118, "tick": 1440 * 31},
			{"name": "rival_highlands", "title": "Rival Highlands", "modified": now - 86400 * 12, "mode": "rivals", "size": 512, "towns": 4, "people": 203, "tick": 1440 * 50},
		])
		await _wait(0.8)
		await _shot("07_load")
		l._ask_delete("amberdale")
		await _wait(0.4)
		await _shot("08_load_delete")
		l.close()
		await _wait(0.3)
	if _wants("settings"):
		var st: SettingsDialog = app.call("open_settings")
		await _wait(0.8)
		await _shot("09_settings_graphics")
		for tab in ["audio", "gameplay", "ai", "player"]:
			st.show_tab(tab)
			await _wait(0.5)
			await _shot("10_settings_%s" % tab)
		st.close()
		await _wait(0.3)
	if _wants("loading"):
		var ls: LoadingScreen = app.call("show_loading", "Willowmere", "Solo  ·  Valley")
		ls.set_progress(0.62, tr("Laying old trails between the valleys ..."))
		await _wait(2.0)
		await _shot("11_loading")
		ls.queue_free()
		app.set("loading", null)
		await _wait(0.3)
	if _wants("pause") or _wants("lobby"):
		# A painted stand-in for the valley behind the in-game menus.
		var bg := ArtBackdrop.new()
		bg.motes = false
		(app.get("hud") as Control).add_child(bg)
		var m: Variant = app.get("menu")
		if m is ShellScreen:
			(m as ShellScreen).close()
		app.set("menu", null)
		app.set("state", 4)
		(app.get("hud") as Control).visible = true
		await _wait(0.4)
		var toasts: ToastStack = app.get("toasts")
		if _wants("pause"):
			var p: PauseMenu = app.call("open_pause")
			toasts.toast("Saved Willowmere", "success")
			await _wait(0.9)
			await _shot("12_pause")
			p.close()
			await _wait(0.3)
		if _wants("lobby"):
			var session := get_node_or_null("/root/Session")
			if session != null:
				session.call("reset", "coop")
				session.call("register", "key-mara-000000000000000000000000", "Mara", "host")
				var t: int = session.call("register", "key-tobias-0000000000000000000000", "Tobias", "builder")
				var e: int = session.call("register", "key-elin-00000000000000000000000000", "Elin", "visitor")
				session.call("set_connected", t, true)
				session.call("set_connected", e, false)
			var lp: LobbyPanel = app.call("open_lobby")
			toasts.show_banner("Connection to the host lost. Reconnecting ... (52 s)", "Leave")
			toasts.toast("Tobias joined the valley")
			await _wait(1.0)
			await _shot("13_lobby")
			lp.close()
	print("capture done")
	get_tree().quit()
