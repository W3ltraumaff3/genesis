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
	ui.hud_top.set_speed(5)
	assert_true(bool(game.get("waiting")), "a client's speed key does nothing")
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
