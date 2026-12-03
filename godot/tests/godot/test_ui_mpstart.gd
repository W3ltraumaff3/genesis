extends TestCase
## Waiting for players in the UI (ui.md §2.8): the session banner and the
## lobby's waiting header instantiate, Start is host-only (and works with any
## number of players), clients' speed controls are disabled, and the new
## world dialog offers own or shared towns in co-op.

const AREAS := ["ui"]
const Fakes := preload("res://tests/godot/test_ui_shell_fakes.gd")


class ClientNet extends Node:
	var max_players := 8

	func is_client() -> bool:
		return true

	func is_host() -> bool:
		return false

	func is_online() -> bool:
		return true

	func local_player_id() -> int:
		return 2


class WaitingGame extends Node:
	var world: Object = null
	var world_name := ""
	var speed := 0
	var waiting := true
	var started_by := -1

	func start_play(by: int = 0) -> void:
		waiting = false
		speed = 1
		started_by = by

	func set_speed(v: int) -> void:
		speed = v

	func is_authority() -> bool:
		return true

	func save_current(_n: String = "") -> Error:
		return OK

	func close_world() -> void:
		world = null


var game: Node
var ui: GameUi
var fakes: Fakes


func after_each() -> void:
	if ui != null and is_instance_valid(ui):
		ui.free()
	if game != null and is_instance_valid(game):
		game.free()
	if fakes != null:
		fakes.uninstall()
	ui = null
	game = null
	fakes = null


func _game_ui() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	game = load("res://src/autoload/game.gd").new()
	game.name = "Game"
	tree.root.add_child(game)
	game.call("start_new_world", 192, 21, "coop", [{"id": 1, "name": "Mara"}, {"id": 2, "name": "Tobias"}], "wagon", "",
			"normal", true)
	game.call("begin_waiting")
	ui = (load("res://src/ui/game_ui.tscn") as PackedScene).instantiate() as GameUi
	ui.bind_game(game)
	tree.root.add_child(ui)
	ui.tutorial.persist = false
	ui.session_banner.online_override = true


func test_banner_waiting_and_host_start() -> void:
	_game_ui()
	var b := ui.session_banner
	assert_true(b != null and b.is_inside_tree(), "banner in the HUD")
	ui.refresh_all()
	assert_eq(b.state(), "waiting")
	assert_true(b.visible, "shown while waiting")
	assert_true(b._title.text.begins_with("Waiting for players"), b._title.text)
	assert_true(b._start_btn.visible, "host gets Start")
	assert_true(b._lobby_btn.visible, "and Players and invites")
	# Start works with a single player present.
	b._start()
	assert_false(bool(game.get("waiting")), "started")
	assert_eq(int(game.get("speed")), 1)
	ui.refresh_all()
	assert_false(b.visible, "hidden while running")
	# Host pause shows who paused.
	game.call("set_speed", 0, 1)
	ui.refresh_all()
	assert_eq(b.state(), "paused")
	assert_true(b._continue_btn.visible, "host can continue")
	ui.hud_top.toggle_pause()
	assert_eq(int(game.get("speed")), 1, "Space continues")


func test_client_controls_disabled() -> void:
	_game_ui()
	var fake := ClientNet.new()
	ui.net = fake
	ui._on_world_started()
	ui.refresh_all()
	var b := ui.session_banner
	assert_eq(b.state(), "waiting")
	assert_false(b._start_btn.visible, "no Start for clients")
	assert_false(b._buttons.visible, "no host buttons")
	for s in ui.hud_top._speed_btns:
		var btn: Button = ui.hud_top._speed_btns[s]
		assert_true(btn.disabled, "speed %d disabled on clients" % s)
		assert_eq(btn.tooltip_text, "Only the host can change the speed")
	for btn: Button in [ui.hud_top._lock_btn, ui.hud_top._skip_btn]:
		assert_true(btn.disabled, "lock and skip disabled on clients")
		assert_eq(btn.tooltip_text, "Only the host can change the speed")
	ui.hud_top.set_speed(5)
	ui.hud_top.toggle_lock()
	ui.hud_top.skip_to_morning()
	assert_true(bool(game.get("waiting")), "a client's speed key does nothing")
	assert_false(bool(game.get("speed_locked")) or bool(game.get("skipping")), "nor its lock or skip")
	assert_eq(ui.town_id, GameUiData.home_town(game.get("world"), 2), "the client looks at their own town")
	ui.net = null
	fake.free()


func test_lobby_waiting_header_and_start() -> void:
	fakes = Fakes.new()
	fakes.install()
	fakes.root.remove_child(fakes.game)
	fakes.game.free()
	var wg := WaitingGame.new()
	wg.name = "Game"
	fakes.root.add_child(wg)
	var p := LobbyPanel.new()
	Fakes.mount(p)
	assert_true(p.waiting_box.visible, "waiting header")
	assert_true(p.waiting_title.text.begins_with("Waiting for players (2/8)"), p.waiting_title.text)
	assert_true(p.start_button.visible, "host has Start")
	p.start_world()
	assert_false(wg.waiting, "Start ends waiting")
	assert_eq(wg.started_by, 1, "by the host")
	Fakes.unmount(p)
	# Clients: no Start, no role controls.
	wg.waiting = true
	fakes.net.client = true
	var q := LobbyPanel.new()
	Fakes.mount(q)
	assert_false(q.start_button.visible, "clients can't start")
	q.start_world()
	assert_true(wg.waiting, "still waiting")
	var opts := 0
	for n in q.players_box.find_children("*", "OptionButton", true, false):
		opts += 1
	assert_eq(opts, 0, "no role pickers for clients")
	Fakes.unmount(q)


class PanelNet extends Node:
	signal players_changed
	signal upnp_status_changed(status: String)
	signal player_status_changed
	var client := false
	var max_players := 4
	var active_port := 24713
	var upnp_status := "ok"
	var external_ip := ""
	var status := {1: {"ping": 0, "state": "connected"}, 2: {"ping": 42, "state": "connected"},
		3: {"ping": -1, "state": "reconnecting"}}
	var calls: Array = []

	func is_client() -> bool:
		return client

	func is_host() -> bool:
		return not client

	func is_online() -> bool:
		return true

	func local_player_id() -> int:
		return 2 if client else 1

	func status_of(id: int) -> Dictionary:
		return status.get(id, {"ping": -1, "state": "away"})

	func kick(id: int, ban: bool = false) -> bool:
		calls.append(["kick", id, ban])
		return true


class RunningGame extends Node:
	var world: Object = null
	var world_name := ""
	var speed := 1
	var waiting := false
	var paused_by := 0

	func set_speed(v: int, by: int = 0) -> void:
		speed = v
		paused_by = by if v == 0 else 0

	func start_play(_by: int = 0) -> void:
		speed = 1
		paused_by = 0

	func is_authority() -> bool:
		return true


class FakeApp extends Node:
	var went: Array = []

	func go_to_town(tid: int) -> bool:
		went.append(tid)
		return true


func _players_fakes(client: bool) -> Array:
	fakes = Fakes.new()
	fakes.install()
	for n in [fakes.net, fakes.game]:
		fakes.root.remove_child(n)
		n.free()
	var net := PanelNet.new()
	net.name = "Net"
	net.client = client
	fakes.root.add_child(net)
	var g := RunningGame.new()
	g.name = "Game"
	g.world = SimSetup.start_new_world(384, 31, "coop", [{"id": 1, "name": "Mara"}, {"id": 2, "name": "Tobias"}], "wagon",
			"normal", true, 4)
	fakes.root.add_child(g)
	return [net, g]


func _count(root: Node, cls: String) -> int:
	return root.find_children("*", cls, true, false).size()


func test_players_panel_host_variant() -> void:
	var parts := _players_fakes(false)
	var net: PanelNet = parts[0]
	var g: RunningGame = parts[1]
	var w: World = g.world
	var app := FakeApp.new()
	var p := LobbyPanel.new()
	p.app = app
	Fakes.mount(p)
	assert_eq(p.title_text, "Players and invites", "host title")
	assert_true(p.invite_panel.visible, "invites for the host")
	assert_eq(p.status_labels.size(), 3, "a status per player")
	var ben: Label = p.status_labels[2]
	assert_true(ben.text.contains("Online") and ben.text.contains("42 ms"), ben.text)
	assert_true((p.status_labels[3] as Label).text.begins_with("Reconnecting"), (p.status_labels[3] as Label).text)
	assert_false((p.status_labels[1] as Label).text.contains("ms"), "no ping for the host itself")
	# Towns and the camera jump.
	assert_true(p.goto_buttons.has(1) and p.goto_buttons.has(2), "players with a town can be visited")
	assert_false(p.goto_buttons.has(3), "no town yet: no button")
	(p.goto_buttons[2] as Button).emit_signal("pressed")
	assert_eq(app.went, [SimSetup.home_town_id(w, 2)], "camera jump to Tobias's town")
	assert_true(_count(p.players_box, "OptionButton") >= 2, "host sets roles")
	# Running: the host pauses and continues here.
	assert_true(p.waiting_box.visible, "running controls for the host")
	assert_eq(p.start_button.text, "Pause")
	p.start_world()
	assert_eq(g.speed, 0, "paused")
	assert_eq(g.paused_by, 1, "by the host")
	assert_eq(p.start_button.text, "Continue")
	assert_true(p.waiting_title.text.contains("Mara"), p.waiting_title.text)
	p.start_world()
	assert_eq(g.speed, 1, "continued")
	# Status updates in place.
	ben = p.status_labels[2]
	net.status[2] = {"ping": -1, "state": "away"}
	net.player_status_changed.emit()
	assert_eq(ben.text, "Away", "status refreshed in place")
	assert_true(is_instance_valid(ben), "the row was not rebuilt")
	p.kick(3, false)
	assert_eq(net.calls, [["kick", 3, false]])
	Fakes.unmount(p)
	app.free()


func test_players_panel_client_variant_and_pause_menu() -> void:
	var parts := _players_fakes(true)
	var g: RunningGame = parts[1]
	var app := FakeApp.new()
	var p := LobbyPanel.new()
	p.app = app
	Fakes.mount(p)
	assert_eq(p.title_text, "Players", "client title")
	assert_false(p.invite_panel.visible, "no invites on clients")
	assert_eq(_count(p.players_box, "OptionButton"), 0, "no role pickers")
	assert_eq(_count(p.players_box, "CheckBox") + _count(p.players_box, "CheckButton"), 0, "no permissions")
	for b in p.players_box.find_children("*", "Button", true, false):
		assert_false((b as Button).text in ["Remove", "Ban"], "no kick for clients")
	assert_false(p.waiting_box.visible, "nothing to control while running")
	assert_true(p.goto_buttons.has(2), "the client's own town")
	assert_eq((p.goto_buttons[2] as Button).text, "Go to my town")
	(p.goto_buttons[1] as Button).emit_signal("pressed")
	assert_eq(app.went.size(), 1, "clients may jump the camera")
	# Paused by the host: clients read it, without a button.
	g.speed = 0
	g.paused_by = 1
	p.refresh()
	assert_true(p.waiting_box.visible and p.waiting_title.text.contains("Mara"), p.waiting_title.text)
	assert_false(p.start_button.visible, "clients can't continue")
	p.start_world()
	assert_eq(g.speed, 0, "still paused")
	Fakes.unmount(p)
	app.free()
	# The pause menu offers Players to clients too (and to hosts), not in solo.
	for v in [[true, false, true], [true, true, true], [false, false, false]]:
		var m := PauseMenu.new()
		m.online = v[0]
		m.hosting = v[1]
		Fakes.mount(m)
		assert_eq(m.buttons.has("players"), v[2], "Players entry online=%s hosting=%s" % [v[0], v[1]])
		Fakes.unmount(m)


func test_new_world_size_fits_max_players() -> void:
	fakes = Fakes.new()
	fakes.install()
	var d := NewWorldDialog.new()
	Fakes.mount(d)
	d.mode_cards.select("coop", true)
	d.max_players.set_value(8)
	d.max_players.step(0)
	d._fit_size()
	assert_eq(int(d.size_cards.value), 512, "8 own towns: Highlands")
	d.max_players.step(-2)
	assert_eq(int(d.size_cards.value), 384, "6 fit a Region")
	d.towns_seg.select("shared", true)
	d.max_players.step(2)
	assert_eq(int(d.size_cards.value), 384, "a shared town needs no room for others")
	d.towns_seg.select("own", true)
	assert_eq(int(d.size_cards.value), 512, "own towns again: larger")
	# A size the player picked stays; the dialog explains and refuses.
	d.size_cards.select("192", true)
	assert_eq(int(d.size_cards.value), 192)
	var o := d.options()
	var why := NewWorldDialog.validate(o)
	assert_true(why.contains("room for 3 own towns") and why.contains("Choose Highlands for 8 players"), why)
	assert_true(d.size_hint.visible and d.size_hint.text == why, "shown under the sizes")
	d.max_players.set_value(6)
	assert_true(NewWorldDialog.validate(d.options()).contains("Region or Highlands for 6 players"), "both larger sizes named")
	d.max_players.set_value(3)
	assert_eq(NewWorldDialog.validate(d.options()), "", "3 players fit a Valley")
	d.towns_seg.select("shared", true)
	d.max_players.set_value(8)
	assert_eq(NewWorldDialog.validate(d.options()), "", "shared towns: any size")
	Fakes.unmount(d)


func test_new_world_towns_option() -> void:
	fakes = Fakes.new()
	fakes.install()
	var d := NewWorldDialog.new()
	Fakes.mount(d)
	assert_false(d.towns_box.visible, "solo: no towns option")
	assert_false(d.options().has("towns"))
	d.mode_cards.select("coop", true)
	assert_true(d.towns_box.visible, "co-op offers it")
	assert_eq(d.options()["towns"], "own", "own town per player by default")
	d.towns_seg.select("shared", true)
	assert_eq(d.options()["towns"], "shared")
	d.mode_cards.select("rivals", true)
	assert_false(d.towns_box.visible, "rival gods always have their own towns")
	assert_eq(d.options()["towns"], "own")
	Fakes.unmount(d)
