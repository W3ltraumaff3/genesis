extends TestCase
## Co-op people and places in the UI (ui.md §11c): nudge partners from a
## linked town with their town in the row, the register and family tree
## naming other towns, the inspector's "(in Oakford)", sharing toggle and
## "Send materials…" rows (each validated before it is sent), contributions
## in a site's status, the Deposits overlay and the world map's deposit
## texts, valley stage and Trade button.

const AREAS := ["ui"]

var game: Node
var ui: GameUi
var rec: CoopRecordingNet


func before_each() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	game = load("res://src/autoload/game.gd").new()
	game.name = "Game"
	tree.root.add_child(game)
	game.call("start_new_world", 192, 36, "coop", [1, 2, 3], "wagon", "", "normal", true)
	game.call("step_tick")
	for tid in _w().towns:
		(_w().towns[tid] as Town).tier = Town.Tier.VILLAGE
	ui = (load("res://src/ui/game_ui.tscn") as PackedScene).instantiate() as GameUi
	ui.bind_game(game)
	tree.root.add_child(ui)
	ui.tutorial.persist = false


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


## Town of player 2 (A) and player 3 (B): linked by a short road.
func _town_of(player: int) -> Town:
	return _w().towns[int(_w().player_homes[player])]


## Commands go to a recording host as `player` (what a multiplayer host would get).
func _as_player(player: int) -> void:
	if rec == null:
		rec = CoopRecordingNet.new()
	rec.player = player
	ui.net = rec


func _sent(type: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for c in rec.sent:
		if str(c.get("type", "")) == type:
			out.append(c)
	return out


func _single(town: Town) -> Person:
	var hh := SimSetup._add_family(_w(), town, 1, 0)
	var p: Person = _w().people[hh.member_ids[0]]
	SimTowns.hourly(_w(), town)
	return p


func _find(root: Node, node_name: String) -> Node:
	return root.find_child(node_name, true, false)


func _buttons_with(root: Node, text: String) -> Array[Button]:
	var out: Array[Button] = []
	for n in root.find_children("*", "Button", true, false):
		if (n as Button).text.contains(text):
			out.append(n as Button)
	return out


## A finished building of `type` in `town`, as close to `toward` as it fits.
func _place(town: Town, type: String, toward: Vector2i) -> Structure:
	var dir := Vector2(toward - town.center).normalized()
	var near := town.center + Vector2i(roundi(dir.x * float(town.radius - 6)), roundi(dir.y * float(town.radius - 6)))
	return SimSetup.place_done(_w(), town, type, near, town.radius)


# --- nudge hearts ------------------------------------------------------------------------

func test_nudge_partners_from_a_linked_town() -> void:
	var w := _w()
	var a := _town_of(2)
	var b := _town_of(3)
	assert_true(SimCrossTown.linked(w, a, b), "the towns are linked")
	var p := _single(a)
	var q := _single(b)
	assert_true(SimSocial.can_court(w, p) and SimSocial.can_court(w, q), "both single")
	SimEcon.add_affection(w, q, p, 40.0)
	var list := MiracleTargets.nudge_partners(w, p)
	var row: Dictionary = {}
	for o in list:
		if int(o["id"]) == q.id:
			row = o
		var other: Person = w.people[int(o["id"])]
		assert_true(other.town_id == a.id or SimCrossTown.linked_ids(w, a.id, other.town_id), "own or linked town")
		assert_true(SimSocial.can_court(w, other) and not SimSocial.are_kin(p, other), "SIM would let them court")
		if other.town_id == a.id:
			assert_false(str(o["text"]).contains(" · of "), "no town for people of the same town")
	assert_false(row.is_empty(), "the single of the linked town is offered")
	assert_eq(int(row["town"]), b.id, "entry carries the town")
	assert_has(str(row["text"]), "of %s" % b.name, "the town in the row")
	assert_has(str(row["text"]), GameUiData.display_name(q), "their name")
	assert_eq(str(row["hint"]), "Sweet on %s" % p.first_name, "a crush across the road counts")
	assert_eq(MiracleTargets.crush_across(w, q), p, "crush across linked towns")
	assert_eq(int(list[0]["id"]), q.id, "best mutual affection first")


# --- register and family tree -------------------------------------------------------------

func test_register_and_family_tree_show_the_other_town() -> void:
	var w := _w()
	var a := _town_of(2)
	var b := _town_of(3)
	var parent := _single(a)
	var kid := _single(a)
	kid.family_name = parent.family_name
	kid.parent_ids = PackedInt32Array([parent.id])
	SimCrossTown.move_person(w, kid, b)
	w.mark_people_changed()
	ui.set_town(a.id)
	ui.toggle_register(0)
	var tab := ui.register.people
	tab.town_filter = 0
	tab.rebuild()
	assert_eq(tab.tree.columns, PeopleTab.TITLES.size(), "Town column with all towns")
	var it := (tab._items as Dictionary).get(kid.id) as TreeItem
	assert_true(it != null, "the kid is listed")
	assert_eq(it.get_text(PeopleTab.Col.TOWN), b.name, "their town in the column")
	tab.town_filter = -1
	tab.rebuild()
	assert_eq(tab.tree.columns, PeopleTab.TITLES.size() - 1, "no Town column for one town")
	assert_false(tab.filtered_ids(w).has(kid.id), "this town only")
	var hh := ui.register.households
	hh.town_filter = 0
	hh.rebuild()
	assert_eq(hh.tree.columns, HouseholdsTab.TITLES.size(), "households: Town column")
	var seen_b := false
	var row := hh.tree.get_root().get_first_child()
	while row != null:
		var h2: Household = w.households[int(row.get_metadata(0))]
		assert_eq(row.get_text(HouseholdsTab.Col.TOWN), b.name if h2.town_id == b.id else PeopleTab.town_name(w, h2.town_id))
		seen_b = seen_b or h2.town_id == b.id
		row = row.get_next()
	assert_true(seen_b, "households of the other town listed")
	# Family tree: the kid keeps their place and shows their town.
	var lay := FamilyTreeLayout.compute(w, parent.family_name)
	assert_true((lay["nodes"] as Dictionary).has(kid.id), "kid in the tree")
	assert_eq(int(lay["nodes"][kid.id]["town"]), b.id, "the node knows their town")
	assert_eq(FamilyTreeLayout.town_caption(w, kid, a.id), "in %s" % b.name, "town under the name")
	assert_eq(FamilyTreeLayout.town_caption(w, parent, a.id), "", "same town: nothing")
	ui.register.show_family(parent.family_name, kid.id)
	ui.register.family._canvas.queue_redraw()
	# Inspector: the child chip says where they live.
	ui.select_person(parent.id, false)
	ui.inspector.refresh()
	assert_eq(_buttons_with(ui.inspector, "(in %s)" % b.name).size(), 1, "the kid's chip names the town")
	kid.alive = false
	assert_eq(FamilyTreeLayout.town_caption(w, kid, a.id), "", "the dead as before")


# --- inspector: sharing, sending, contributions ------------------------------------------

func test_sharing_toggle_sends_set_sharing_and_is_refused_for_another_god() -> void:
	var a := _town_of(2)
	var b := _town_of(3)
	var healer := _place(a, "healer", b.center)
	assert_true(healer != null and SimShared.is_shareable(healer), "a shareable healer in A")
	_as_player(2)
	ui.set_town(a.id)
	ui.select_structure(healer.id, false)
	ui.inspector.refresh()
	var cb := _find(ui.inspector, "SharedToggle") as CheckButton
	assert_true(cb != null, "the toggle is shown")
	assert_true(cb.button_pressed, "shared by default")
	assert_false(cb.disabled, "A's god may change it")
	assert_eq(cb.focus_mode, Control.FOCUS_ALL, "focusable")
	var serves := _find(ui.inspector, "SharedServes") as Label
	assert_true(serves.text.begins_with("Also serves") or serves.text == "No neighbour town in reach", "whom it serves: %s" % serves.text)
	assert_eq(serves.text, Inspector.served_text(_w(), healer))
	cb.button_pressed = false
	var sent := _sent("set_sharing")
	assert_eq(sent.size(), 1, "set_sharing sent")
	assert_eq(int(sent[0]["structure"]), healer.id)
	assert_false(bool(sent[0]["enabled"]), "turned off")
	# Another god looks at it: disabled with the reason.
	_as_player(3)
	ui.select("", 0)
	ui.select_structure(healer.id, false)
	ui.inspector.refresh()
	cb = _find(ui.inspector, "SharedToggle") as CheckButton
	assert_true(cb.disabled, "B's god can't change A's healer")
	assert_has(cb.tooltip_text, "another god", "with the reason")
	cb.button_pressed = false
	assert_eq(_sent("set_sharing").size(), 1, "nothing sent for a refused toggle")


func test_send_materials_rows_validate_before_sending() -> void:
	var w := _w()
	var a := _town_of(2)
	var b := _town_of(3)
	var spot := SimSetup.find_spot(w, b, "healer", b.center, b.radius)
	var site := SimConstruction.create(w, b, "healer", spot["tile"], int(spot["rotation"]), 3)
	a.stock["stone"] = 60
	a.stock["wood"] = 0
	_as_player(2)
	ui.set_town(a.id)
	assert_true(Inspector.takes_help(w, 2, site), "A's god may help build B's site")
	assert_false(Inspector.takes_help(w, 3, site), "B builds it itself")
	assert_eq(Inspector.sender_towns(w, 2, site), [a.id] as Array[int], "sent from A")
	ui.select_structure(site.id, false)
	ui.inspector.refresh()
	var sec := _find(ui.inspector, "SendMaterials")
	assert_true(sec != null, "Send materials section")
	var toggle := _find(sec, "SendToggle") as Button
	assert_eq(toggle.text, "Send materials…")
	toggle.button_pressed = true
	assert_true((_find(sec, "SendRows") as Control).visible, "rows open")
	var goods := Inspector.needed_goods(w, site)
	assert_true(goods.has("stone"), "the healer needs stone: %s" % [goods])
	for g in goods:
		assert_true(_find(sec, "Send_" + g) != null, "a row for %s" % g)
	var stone_row := _find(sec, "Send_stone")
	var send := _find(stone_row, "Send") as Button
	var spin := _find(stone_row, "Amount") as SpinBox
	assert_false(send.disabled, "stone can be sent: %s" % send.tooltip_text)
	assert_eq(int(spin.value), mini(60, SimContrib.remaining(w, site, "stone")), "amount: what is needed and in stock")
	var cmd := Inspector.contribute_command(a.id, site, "stone", int(spin.value))
	assert_true(bool(SimCommands.validate(w, 2, cmd)["ok"]), "the row's command validates")
	send.emit_signal("pressed")
	var sent := _sent("contribute")
	assert_eq(sent.size(), 1, "contribute sent")
	assert_eq(int(sent[0]["town"]), a.id, "from A")
	assert_eq(int(sent[0]["structure"]), site.id)
	assert_eq(str(sent[0]["good"]), "stone")
	if goods.has("wood"):
		var wood_send := _find(_find(sec, "Send_wood"), "Send") as Button
		assert_true(wood_send.disabled, "no wood in A: disabled")
		var why := SimCommands.validate(w, 2, Inspector.contribute_command(a.id, site, "wood", 1))
		assert_eq(str(why["code"]), "not_enough_goods", "A has no wood")
		assert_has(wood_send.tooltip_text, SimCoop.reason("not_enough_goods"), "with the reason")
		wood_send.emit_signal("pressed")
		assert_eq(_sent("contribute").size(), 1, "a refused row sends nothing")
	# B's god sees no Send section on their own site; contributions show in its status.
	site.contributions = {str(a.id): {"stone": 30}}
	assert_eq(Inspector.contribution_lines(w, site), ["%s sent 30 stone" % a.name] as Array[String])
	_as_player(3)
	ui.select("", 0)
	ui.select_structure(site.id, false)
	ui.inspector.refresh()
	assert_true(_find(ui.inspector, "SendMaterials") == null, "own site: nothing to send")
	var contrib := _find(ui.inspector, "Contributions")
	assert_true(contrib != null and (contrib.get_child(0) as Label).text == "%s sent 30 stone" % a.name, "contributions in its status")


# --- overlay and world map ---------------------------------------------------------------

func test_deposits_overlay_builds_and_draws() -> void:
	var w := _w()
	assert_true(OverlayGrids.KINDS.has("deposits"), "a Deposits overlay")
	assert_false(w.deposits.is_empty(), "the world has deposits")
	var res := OverlayGrids.build(w, "deposits", ui.player_color)
	var img: Image = res["image"]
	var rect: Rect2i = res["rect"]
	var stride := int(res["stride"])
	var d: Dictionary = w.deposits[0]
	var t: Vector2i = d["tile"]
	var px := img.get_pixel((t.x - rect.position.x) / stride, (t.y - rect.position.y) / stride)
	assert_true(px.a > 0.0, "the patch is drawn at its centre")
	for dep in w.deposits:
		assert_true(OverlayGrids.DEPOSIT_COLORS.has(str(dep["kind"])), "a colour for %s" % dep["kind"])
	ui.overlay_bar.set_overlay("deposits")
	ui.overlay_bar.refresh()
	assert_eq(ui.overlay_bar.current, "deposits")
	assert_eq(ui.overlay_bar.legend_keys().size(), SimDeposits.kinds().size(), "a key per kind: %s" % [ui.overlay_bar.legend_keys()])
	ui.overlay_bar.set_overlay("water")
	assert_true(ui.overlay_bar.legend_keys().is_empty(), "the key belongs to the deposits overlay")
	ui.overlay_bar.set_overlay("")


func test_world_map_site_text_valley_and_trade() -> void:
	var w := _w()
	var free := -1
	for site in w.town_sites:
		var taken := false
		for tid in w.towns:
			if (w.towns[tid] as Town).site_id == int(site["id"]):
				taken = true
		if not taken:
			free = int(site["id"])
			break
	var any_site := free if free >= 0 else int(w.town_sites[0]["id"])
	var text := WorldMapWindow.site_text(w, any_site)
	assert_eq(text, OverlayGrids.deposit_text(SimDeposits.of_site(w, any_site)), "the site's deposits")
	assert_has(text, "Rich: ", "rich kinds named")
	assert_has(WorldMapWindow.site_tooltip(w, any_site), text, "in the tooltip")
	ui.set_town(_town_of(2).id)
	ui.toggle_world_map()
	ui.world_map.refresh()
	var stage := _find(ui.world_map, "ValleyStage") as Label
	assert_true(stage != null, "valley stage in the side panel")
	assert_has(stage.text, GameUiData.tier_name(int(SimContrib.valley(w)["stage"])))
	var tb := _find(ui.world_map, "TradeButton") as Button
	assert_true(tb != null and tb.focus_mode == Control.FOCUS_ALL, "a focusable Trade button")
	tb.emit_signal("pressed")
	assert_true(ui.trade.visible, "Trade window opened")
	if free >= 0:
		ui.world_map.hover_site(w, free)
		assert_has(ui.world_map._canvas.tooltip_text, text, "hovering a free site shows its deposits")
		ui.world_map._found_dialog(w, free)
		var dlg := _find(ui, "FoundersDialog")
		assert_true(dlg != null, "founding dialog")
		var dep := _find(dlg, "Deposits") as Label
		assert_true(dep != null and dep.text.contains(text), "deposits in the founding dialog")
		dlg.free()


class CoopRecordingNet extends Node:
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
