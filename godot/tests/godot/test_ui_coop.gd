extends TestCase
## Trade window (ui.md §11c): builds for host and client, the offer and
## contract composers validate against the replica, incoming offers can be
## accepted or declined, contracts, caravans, towns with deposits and
## merging, the valley; co-op event cards.

const AREAS := ["ui"]

var game: Node
var ui: GameUi
var rec: TradeRecordingNet


func before_each() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	game = load("res://src/autoload/game.gd").new()
	game.name = "Game"
	tree.root.add_child(game)
	game.call("start_new_world", 192, 36, "coop", [1, 2, 3], "wagon", "", "normal", true)
	game.call("step_tick")
	ui = (load("res://src/ui/game_ui.tscn") as PackedScene).instantiate() as GameUi
	ui.bind_game(game)
	tree.root.add_child(ui)
	ui.tutorial.persist = false
	rec = TradeRecordingNet.new()
	ui.net = rec


func after_each() -> void:
	for type in ["AudioStreamPlayer", "AudioStreamPlayer2D", "AudioStreamPlayer3D"]:
		for n in (Engine.get_main_loop() as SceneTree).root.find_children("*", type, true, false):
			n.call("stop")
			n.set("stream", null)
	if ui != null:
		ui.net = null
		ui.free()
		ui = null
	if rec != null:
		rec.free()
		rec = null
	if game != null:
		game.free()
		game = null


func _w() -> World:
	return game.get("world")


func _town_of(player: int) -> Town:
	return _w().towns[int(_w().player_homes[player])]


## Applies what the window sent as the recorded player (the host's job).
func _apply_sent() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for c in rec.sent:
		out.append(game.call("submit_command", rec.player, c))
		game.call("step_tick")
	rec.sent.clear()
	return out


func _buttons(text: String) -> Array[Button]:
	var out: Array[Button] = []
	for n in ui.trade.find_children("*", "Button", true, false):
		if (n as Button).text == text and (n as Button).is_visible_in_tree():
			out.append(n as Button)
	return out


func _labels_text() -> String:
	var parts: Array[String] = []
	for n in ui.trade.find_children("*", "Label", true, false):
		parts.append((n as Label).text)
	return "\n".join(parts)


func test_window_opens_and_every_tab_builds() -> void:
	rec.player = 2
	assert_false(ui.trade.visible, "closed at first")
	ui.toggle_trade(0)
	assert_true(ui.trade.visible, "open")
	for t in TradeWindow.TABS.size():
		ui.trade.show_tab(t)
		assert_true(ui.trade._content.get_child_count() > 0, "tab %d has content" % t)
	ui.toggle_register()
	assert_false(ui.trade.visible, "the register replaces it")
	ui.toggle_trade(4)
	assert_eq(ui.trade.tab, 4, "opens on the asked tab")
	assert_true(ui.close_top(), "Esc closes it")
	assert_false(ui.trade.visible, "closed")
	assert_true(GameUi.has_command("offer_trade") and GameUi.has_command("propose_merge"), "co-op commands are known")


func test_offer_composer_validates_and_sends() -> void:
	rec.player = 2
	var a := _town_of(2)
	var b := _town_of(3)
	a.stock["wood"] = 50
	ui.toggle_trade(0)
	assert_eq(ui.trade.my_towns(_w()), [a.id] as Array[int], "player 2 decides only for A")
	ui.trade.offer_from = a.id
	ui.trade.offer_to = b.id
	ui.trade.offer_give = "wood"
	ui.trade.offer_give_n = 80
	ui.trade.offer_want = "coins"
	ui.trade.offer_want_n = 10
	ui.trade.show_tab(0)
	assert_false(bool(ui.trade.last_check["ok"]), "not enough wood")
	assert_eq(str(ui.trade.last_check["code"]), "not_enough_goods", "the simulation's reason")
	assert_true(_labels_text().contains("Not enough in the storehouse"), "the reason is shown")
	assert_true(_buttons("Offer")[0].disabled, "Offer disabled")
	ui.trade.offer_give_n = 30
	ui.trade.show_tab(0)
	assert_true(bool(ui.trade.last_check["ok"]), "valid now: %s" % ui.trade.last_check)
	var b_offer := _buttons("Offer")[0]
	assert_false(b_offer.disabled, "Offer enabled")
	b_offer.pressed.emit()
	assert_eq(rec.sent.size(), 1, "one command")
	assert_eq(str(rec.sent[0]["type"]), "offer_trade", "offer_trade")
	var res := _apply_sent()
	assert_true(bool(res[0]["ok"]), "the host accepts it: %s" % res[0])
	assert_eq(_w().deals.size(), 1, "an open offer")
	# B's god sees it incoming and accepts.
	rec.player = 3
	ui.trade.show_tab(0)
	var acc := _buttons("Accept")
	assert_eq(acc.size(), 1, "an Accept button for B's god")
	assert_false(acc[0].disabled, "fundable")
	acc[0].pressed.emit()
	assert_eq(str(rec.sent[0]["type"]), "accept_trade", "accept sent")
	_apply_sent()
	assert_true(_w().deals.is_empty(), "accepted")
	ui.trade.show_tab(2)
	assert_true(_labels_text().contains("Deal:"), "the caravan is listed: %s" % _labels_text())
	assert_true(_buttons("Show").size() >= 1, "and can be followed")
	# A gift.
	rec.player = 2
	ui.trade.offer_want = ""
	ui.trade.show_tab(0)
	assert_eq(_buttons("Send gift").size(), 1, "a gift button")


func test_contract_composer_and_rows() -> void:
	rec.player = 3
	var a := _town_of(2)
	var b := _town_of(3)
	ui.toggle_trade(1)
	ui.trade.contract_from = a.id
	ui.trade.contract_to = b.id
	ui.trade.contract_good = "food"
	ui.trade.contract_every = 40
	ui.trade.show_tab(1)
	assert_false(bool(ui.trade.last_check["ok"]), "every 40 days is refused")
	ui.trade.contract_every = 5
	ui.trade.show_tab(1)
	assert_true(bool(ui.trade.last_check["ok"]), "valid: %s" % ui.trade.last_check)
	assert_eq(int(ui.trade.contract_command()["town"]), b.id, "proposed from the side player 3 decides for")
	_buttons("Propose")[0].pressed.emit()
	_apply_sent()
	assert_eq(_w().contracts.size(), 1, "proposed")
	rec.player = 2
	ui.trade.show_tab(1)
	assert_eq(_buttons("Agree").size(), 1, "the supplier can agree")
	_buttons("Agree")[0].pressed.emit()
	_apply_sent()
	assert_eq(str(_w().contracts[0]["state"]), "active", "active")
	ui.trade.show_tab(1)
	assert_true(_labels_text().contains("Next delivery in"), "next delivery shown")
	rec.player = 1
	ui.trade.show_tab(1)
	assert_eq(_buttons("Cancel").size(), 0, "an outsider can't cancel")


func test_towns_tab_shows_deposits_and_offers_merging() -> void:
	rec.player = 2
	var a := _town_of(2)
	var b := _town_of(3)
	ui.toggle_trade(3)
	var text := _labels_text()
	assert_true(text.contains("Deposits: Rich:"), "deposits per town: %s" % text)
	assert_true(text.contains("tiles by road"), "road links")
	assert_eq(_buttons("Merge…").size(), 0, "no merge while their land is apart")
	var d := int(ceil(Vector2(a.center - b.center).length()))
	a.radius = d / 2 + 2
	b.radius = d / 2 + 2
	ui.trade.show_tab(3)
	assert_eq(_buttons("Merge…").size(), 1, "touching: merge offered")
	ui.trade.merge_dialog(a.id, b.id)
	var dlg: ConfirmationDialog = null
	for n in ui.trade.get_children():
		if n is ConfirmationDialog:
			dlg = n
	assert_true(dlg != null, "a name dialog")
	var edit: LineEdit = dlg.find_children("*", "LineEdit", true, false)[0]
	edit.text = "Twinford"
	dlg.confirmed.emit()
	assert_eq(str(rec.sent[0]["type"]), "propose_merge", "proposed")
	assert_eq(str(rec.sent[0]["name"]), "Twinford", "with the name")
	_apply_sent()
	rec.player = 3
	ui.trade.show_tab(3)
	assert_eq(_buttons("Agree (Twinford)").size(), 1, "B's god can agree")
	_buttons("Agree (Twinford)")[0].pressed.emit()
	_apply_sent()
	assert_eq(_w().towns.size(), 2, "merged")
	ui.trade.show_tab(4)
	assert_true(_labels_text().contains("The valley:"), "valley tab")


func test_client_without_spend_permission() -> void:
	var fake := TradeSession.new()
	var real: Node = ui.session
	ui.session = fake
	rec.player = 2
	_town_of(2).stock["wood"] = 50
	ui.trade.offer_from = _town_of(2).id
	ui.trade.offer_to = _town_of(3).id
	ui.trade.offer_give_n = 5
	ui.toggle_trade(0)
	assert_eq(str(ui.trade.last_check.get("code", "")), "PERM_SPEND", "no spend permission")
	assert_true(_buttons("Offer")[0].disabled, "disabled")
	ui.session = real
	fake.free()


func test_coop_event_cards() -> void:
	var card := EventFeed.from_event(_w(), {"id": 9001, "kind": "trade_offered", "tick": 10, "town": _town_of(3).id,
		"text": "Oakford offers Elmstead: 40 wood for 10 coins"})
	assert_true(bool(card["news"]), "every god sees co-op news")
	assert_true(str(card["art"]) in ["trade_caravan", "arrival"], "trade art or its fallback")
	var wed := EventFeed.from_event(_w(), {"id": 9002, "kind": "cross_town_wedding", "tick": 10, "town": _town_of(3).id, "text": "x"})
	assert_true(str(wed["art"]) in ["cross_town_wedding", "wedding"], "wedding art or its fallback")


class TradeRecordingNet extends Node:
	var sent: Array[Dictionary] = []
	var player := 2

	func is_host() -> bool:
		return true

	func is_client() -> bool:
		return false

	func is_online() -> bool:
		return true

	func local_player_id() -> int:
		return player

	func submit_command(cmd: Dictionary) -> int:
		sent.append(cmd.duplicate(true))
		return sent.size()


class TradeSession extends Node:
	func check_command(_id: int, _cmd: Dictionary, _world: Object = null) -> String:
		return "PERM_SPEND"

	func player_name(id: int) -> String:
		return "God %d" % id

	func player_color(_id: int) -> Color:
		return Color.GOLD
