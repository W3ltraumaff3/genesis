extends TestCase
## Area selection in the Demolish (X) and Upgrade (U) tools (ui.md §2.9):
## dragging a rectangle collects what the action would affect (landmarks never
## in a bulk demolish, locked or not upgradable structures skipped), releasing
## arms it, the next click sends one command per structure, right-click or Esc
## drops the selection, and a plain click keeps the single action.

const AREAS := ["ui"]

var game: Node
var ui: GameUi
var rec: RecordingNet


func before_each() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	game = load("res://src/autoload/game.gd").new()
	game.name = "Game"
	tree.root.add_child(game)
	game.call("start_new_world", 192, 23, "solo", [1], "big_valley")
	ui = (load("res://src/ui/game_ui.tscn") as PackedScene).instantiate() as GameUi
	ui.bind_game(game)
	tree.root.add_child(ui)
	ui.tutorial.persist = false


func after_each() -> void:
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


func _town() -> Town:
	return _w().towns[ui.town_id]


## Commands go to a recording host instead of the game, so the test sees
## exactly what would be sent (the multiplayer path).
func _record() -> void:
	rec = RecordingNet.new()
	ui.net = rec


func _sent(type: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for c in rec.sent:
		if str(c.get("type", "")) == type:
			out.append(c)
	return out


## Top-left corner of a `size` rectangle of free, buildable land in the town
## (every tile takes a dirt road), nearest the centre.
func _clear_spot(size: Vector2i) -> Vector2i:
	var w := _w()
	var t := _town()
	t.radius = maxi(t.radius, 24)
	var r := t.radius - 2
	var ok := {}
	for y in range(t.center.y - r, t.center.y + r + 1):
		for x in range(t.center.x - r, t.center.x + r + 1):
			var p := Vector2i(x, y)
			if w.in_bounds(x, y) and w.ground[w.index(x, y)] != World.Ground.ROAD_DIRT and w.ground[w.index(x, y)] != World.Ground.ROAD_PAVED \
					and bool(SimCommands.check_placement(w, t, "road_dirt", p, 0)["ok"]):
				ok[p] = true
	var best := Vector2i(-1, -1)
	var best_d := INF
	for p: Vector2i in ok:
		var d := Vector2(p - t.center).length_squared()
		if d >= best_d:
			continue
		var fits := true
		for dy in size.y:
			for dx in size.x:
				if not ok.has(p + Vector2i(dx, dy)):
					fits = false
					break
			if not fits:
				break
		if fits:
			best = p
			best_d = d
	assert_true(best.x >= 0, "free land of %s in the town" % size)
	return best


func _done(id: String, tile: Vector2i) -> Structure:
	return SimConstruction.create_done(_w(), _town(), id, tile, 0, 1)


func _site(id: String, tile: Vector2i) -> Structure:
	return SimConstruction.create(_w(), _town(), id, tile, 0, 1)


func _ids(sel: Dictionary) -> Array[int]:
	var out: Array[int] = []
	for sid in sel["ids"]:
		out.append(int(sid))
	out.sort()
	return out


func _sorted(list: Array[Structure]) -> Array[int]:
	var out: Array[int] = []
	for s in list:
		out.append(s.id)
	out.sort()
	return out


func _pave_unlocked() -> void:
	var t := _town()
	t.tier = maxi(t.tier, Town.Tier.TOWN)
	var done: Array = SimProgress.research_rw(t)["done"]
	if not done.has("stone_paving"):
		done.append("stone_paving")


func _drag(a: Vector2i, b: Vector2i) -> void:
	ui.build_tool.area_begin(a)
	ui.build_tool.area_move(b)


# --- demolish --------------------------------------------------------------------------

func test_drag_demolish_collects_and_keeps_landmarks() -> void:
	var o := _clear_spot(Vector2i(9, 5))
	var totem := _done("founders_totem", o)
	var well := _done("well", o + Vector2i(4, 0))
	var lantern := _done("lantern", o + Vector2i(5, 0))
	var bench := _site("bench", o + Vector2i(6, 0))
	var roads: Array[Structure] = []
	for i in 3:
		roads.append(_done("road_dirt", o + Vector2i(4 + i, 2)))
	assert_true(SimCatalog.is_landmark(SimCatalog.building(totem.type)), "the totem is a landmark")
	_record()
	ui.build_tool.start_tool("demolish")
	_drag(o, o + Vector2i(8, 4))
	assert_true(ui.build_tool.area_dragging(), "dragging")
	var sel := ui.build_tool.area_selection()
	var want: Array[Structure] = [well, lantern, bench]
	want.append_array(roads)
	assert_eq(_ids(sel), _sorted(want), "everything in the rectangle but the landmark")
	assert_false((sel["ids"] as Array).has(totem.id), "the landmark is never in a bulk demolish")
	assert_eq(int(sel["landmarks"]), 1, "one landmark kept")
	assert_eq(int(sel["sites"]), 1, "the bench is a site")
	assert_eq(int(sel["done"]), 5, "five finished")
	var tip := ui.build_tool.area_tip()
	assert_eq(str(tip["title"]), "Demolish 6 buildings")
	assert_has(str(tip["text"]), "half the materials back")
	assert_has(str(tip["text"]), "1 unfinished: materials return")
	assert_has(str(tip["text"]), "the landmark is kept")
	assert_has(str(tip["text"]), "release to select")
	assert_eq(ui.build_tool._tip_title.text, "Demolish 6 buildings", "the floating tip shows the summary")
	assert_true(ui.ghost._ghost.visible, "the area is drawn")
	# Releasing arms; nothing is sent yet.
	assert_true(ui.build_tool.area_end(o + Vector2i(8, 4), false))
	assert_true(ui.build_tool.area_armed(), "armed after a real drag")
	assert_eq(rec.sent.size(), 0, "nothing sent on release")
	assert_has(str(ui.build_tool.area_tip()["text"]), "click to confirm")
	# The confirming click goes through the real input path.
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	assert_true(ui.build_tool.handle_input(click), "the click is taken")
	assert_eq(_sent("demolish").size(), 5, "one demolish per finished structure")
	var cancels := _sent("cancel_blueprint")
	assert_eq(cancels.size(), 1, "the site is cancelled")
	assert_eq(int(cancels[0]["structure"]), bench.id)
	var sent_ids: Array[int] = []
	for c in rec.sent:
		sent_ids.append(int(c["structure"]))
	sent_ids.sort()
	assert_eq(sent_ids, _sorted(want), "exactly the selection")
	assert_eq(ui.tool, "", "without Shift the tool ends")


func test_demolish_roads_only_and_shift_keeps_the_tool() -> void:
	var o := _clear_spot(Vector2i(6, 1))
	for i in 6:
		_done("road_dirt", o + Vector2i(i, 0))
	_record()
	ui.build_tool.start_tool("demolish")
	_drag(o, o + Vector2i(5, 0))
	assert_eq(str(ui.build_tool.area_tip()["title"]), "Demolish 6 road tiles", "roads are counted as tiles")
	ui.build_tool.area_end(o + Vector2i(5, 0), false)
	assert_eq(ui.build_tool.apply_area(true), 6)
	assert_eq(_sent("demolish").size(), 6)
	assert_eq(ui.tool, "demolish", "Shift keeps the tool")
	assert_false(ui.build_tool.area_armed(), "the selection is used up")


# --- upgrade ---------------------------------------------------------------------------

func test_bulk_upgrade_paves_each_dirt_tile_and_skips_others() -> void:
	_pave_unlocked()
	var o := _clear_spot(Vector2i(6, 2))
	var roads: Array[Structure] = []
	for i in 5:
		roads.append(_done("road_dirt", o + Vector2i(i, 0)))
	var unfinished := _site("road_dirt", o + Vector2i(5, 0))
	var well := _done("well", o + Vector2i(0, 1))
	var per_tile := int((SimCatalog.building("road_paved").get("cost_int", {}) as Dictionary).get("stone", 0)) \
		- int((SimCatalog.building("road_dirt").get("cost_int", {}) as Dictionary).get("stone", 0))
	_town().stock["stone"] = 100
	_record()
	ui.build_tool.start_tool("upgrade")
	_drag(o, o + Vector2i(5, 1))
	var sel := ui.build_tool.area_selection()
	assert_eq(_ids(sel), _sorted(roads), "only the finished dirt roads")
	assert_false((sel["ids"] as Array).has(unfinished.id), "an unfinished road is skipped")
	assert_false((sel["ids"] as Array).has(well.id), "a well has no upgrade")
	assert_eq(int(sel["locked"]), 0)
	var tip := ui.build_tool.area_tip()
	assert_eq(str(tip["title"]), "Upgrade 5 road tiles to paved road")
	assert_has(str(tip["text"]), "%d stone" % (5 * per_tile), "the summed cost")
	assert_eq(tip["color"], GameUiStyle.LEAF_LIGHT, "enough stone")
	# Short of stone: amber, like the place ghost.
	_town().stock["stone"] = 2
	ui.build_tool.refresh()
	tip = ui.build_tool.area_tip()
	if per_tile * 5 > 2:
		assert_has(str(tip["text"]), "short of %d stone" % (5 * per_tile - 2))
		assert_eq(tip["color"], GameUiStyle.AMBER_LIGHT, "short goods in amber")
	ui.build_tool.area_end(o + Vector2i(5, 1), false)
	assert_true(ui.build_tool.area_armed())
	ui.build_tool.apply_area(false)
	var ups := _sent("upgrade")
	assert_eq(ups.size(), 5, "one upgrade per tile")
	var sent_ids: Array[int] = []
	for c in ups:
		assert_eq(str(c.get("building", "")), "road_paved", "to paved road")
		sent_ids.append(int(c["structure"]))
	sent_ids.sort()
	assert_eq(sent_ids, _sorted(roads))
	assert_eq(rec.sent.size(), 5, "nothing else sent")
	assert_eq(ui.tool, "", "the tool ends without Shift")


func test_locked_upgrade_is_counted_not_sent() -> void:
	var t := _town()
	(SimProgress.research_rw(t)["done"] as Array).erase("stone_paving")
	var o := _clear_spot(Vector2i(3, 1))
	for i in 3:
		_done("road_dirt", o + Vector2i(i, 0))
	assert_false(SimProgress.is_unlocked(t, SimCatalog.building("road_paved")), "paving is locked here")
	_record()
	ui.build_tool.start_tool("upgrade")
	_drag(o, o + Vector2i(2, 0))
	var sel := ui.build_tool.area_selection()
	assert_eq((sel["cmds"] as Array).size(), 0, "nothing to send")
	assert_eq(int(sel["locked"]), 3, "three locked")
	var tip := ui.build_tool.area_tip()
	assert_eq(str(tip["title"]), "Nothing to upgrade here")
	assert_has(str(tip["text"]), "3 locked")
	ui.build_tool.area_end(o + Vector2i(2, 0), false)
	assert_false(ui.build_tool.area_armed(), "an empty selection is not armed")
	assert_eq(rec.sent.size(), 0)
	assert_eq(ui.tool, "upgrade", "the tool stays")


# --- single clicks and cancelling ------------------------------------------------------

func test_plain_click_keeps_the_single_actions() -> void:
	_pave_unlocked()
	var o := _clear_spot(Vector2i(3, 1))
	var well := _done("well", o)
	var road := _done("road_dirt", o + Vector2i(2, 0))
	_record()
	ui.build_tool.start_tool("demolish")
	ui.build_tool.area_begin(o)
	ui.build_tool.area_end(o, false)
	assert_false(ui.build_tool.area_armed(), "a click is not an area")
	assert_eq(ui.build_tool._armed, well.id, "the first click asks")
	assert_eq(rec.sent.size(), 0)
	ui.build_tool.area_begin(o)
	ui.build_tool.area_end(o, false)
	assert_eq(_sent("demolish").size(), 1, "the second click demolishes")
	assert_eq(int(_sent("demolish")[0]["structure"]), well.id)
	assert_eq(ui.tool, "", "and ends the tool")
	ui.build_tool.start_tool("upgrade")
	ui.build_tool.area_begin(road.tile)
	ui.build_tool.area_end(road.tile, false)
	var ups := _sent("upgrade")
	assert_eq(ups.size(), 1, "one click upgrades one road")
	assert_eq(int(ups[0]["structure"]), road.id)
	assert_eq(str(ups[0]["building"]), "road_paved")


func test_right_click_and_esc_drop_the_area() -> void:
	var o := _clear_spot(Vector2i(4, 1))
	for i in 4:
		_done("road_dirt", o + Vector2i(i, 0))
	_record()
	ui.build_tool.start_tool("demolish")
	_drag(o, o + Vector2i(3, 0))
	ui.build_tool.area_end(o + Vector2i(3, 0), false)
	assert_true(ui.build_tool.area_armed())
	var right := InputEventMouseButton.new()
	right.button_index = MOUSE_BUTTON_RIGHT
	right.pressed = true
	assert_true(ui.build_tool.handle_input(right), "right-click taken")
	assert_false(ui.build_tool.area_armed(), "right-click drops the selection")
	assert_eq(ui.tool, "demolish", "the tool stays")
	# Esc does the same; a second Esc ends the tool.
	_drag(o, o + Vector2i(3, 0))
	ui.build_tool.area_end(o + Vector2i(3, 0), false)
	assert_true(ui.build_tool.area_armed())
	assert_true(ui.close_top(), "Esc handled")
	assert_false(ui.build_tool.area_armed(), "Esc drops the selection")
	assert_eq(ui.tool, "demolish")
	assert_true(ui.close_top())
	assert_eq(ui.tool, "", "the next Esc ends the tool")
	# A right-click while dragging drops the drag too.
	ui.build_tool.start_tool("demolish")
	_drag(o, o + Vector2i(3, 0))
	ui.build_tool.handle_input(right)
	assert_false(ui.build_tool.area_dragging(), "drag dropped")
	assert_eq(rec.sent.size(), 0, "nothing was ever sent")


class RecordingNet extends Node:
	var sent: Array[Dictionary] = []

	func is_host() -> bool:
		return true

	func is_client() -> bool:
		return false

	func is_online() -> bool:
		return true

	func local_player_id() -> int:
		return 1

	func submit_command(cmd: Dictionary) -> int:
		sent.append(cmd.duplicate(true))
		return sent.size()
