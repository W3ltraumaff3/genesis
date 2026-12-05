extends TestCase
## The Goods window (ui.md §11d): opens with I, from the quick bar and from a
## material chip on that good; one row per good with a status; a row opens
## where the good comes from and goes; the tip names waiting workshops,
## empty jobs and how many more of the best maker would cover a shortage,
## and what to do with a surplus.

const AREAS := ["ui"]

var game: Node
var ui: GameUi


func before_each() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	game = load("res://src/autoload/game.gd").new()
	game.name = "Game"
	tree.root.add_child(game)
	game.call("start_new_world", 192, 41, "solo", [1], "wagon")
	ui = (load("res://src/ui/game_ui.tscn") as PackedScene).instantiate() as GameUi
	ui.bind_game(game)
	tree.root.add_child(ui)
	ui.tutorial.persist = false


func after_each() -> void:
	ui.free()
	game.free()


func _w() -> World:
	return game.get("world")


func _town() -> Town:
	return _w().towns[ui.town_id]


func _unlock_all() -> void:
	var t := _town()
	t.tier = SimProgress.stage_count() - 1
	var r := SimProgress.research_rw(t)
	for id in SimProgress.tech_ids():
		(r["done"] as Array).append(id)


## A goods record with three equal full days of `day` ({good: {why: n}}),
## `wait` ({type: {good: minutes}}) and `miss` ({good: {why: n}}).
func _record(day: Dictionary, wait := {}, miss := {}) -> void:
	var days: Array = [{"g": {}, "wait": {}, "miss": {}}]
	for i in 3:
		days.append({"g": day.duplicate(true), "wait": wait.duplicate(true), "miss": miss.duplicate(true)})
	_town().flows = {"day": _w().day(), "days": days}


func _done(id: String) -> Structure:
	var w := _w()
	var t := _town()
	var b := SimCatalog.building(id)
	var size := Vector2i(int(b["w"]), int(b["h"]))
	for r in range(4, 40):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var at := t.center + Vector2i(dx, dy)
				if _free(at, size):
					return SimConstruction.create_done(w, t, id, at, 0, 1)
	assert_true(false, "room for a %s" % id)
	return null


func _free(at: Vector2i, size: Vector2i) -> bool:
	var w := _w()
	for y in range(at.y - 1, at.y + size.y + 1):
		for x in range(at.x - 1, at.x + size.x + 1):
			if not w.in_bounds(x, y) or w.occupancy[w.index(x, y)] != 0:
				return false
			var g := w.ground[w.index(x, y)]
			if g == World.Ground.WATER or g == World.Ground.ROCK or g == World.Ground.ROAD_DIRT or g == World.Ground.ROAD_PAVED:
				return false
	return true


func _row(rep: Dictionary, good: String) -> Dictionary:
	for r: Dictionary in rep["rows"]:
		if str(r["good"]) == good:
			return r
	return {}


func test_opens_from_the_key_the_quick_bar_and_a_chip() -> void:
	ui.toggle_goods()
	assert_true(ui.goods.visible, "I opens it")
	ui.refresh_all()
	assert_true(ui.goods.find_child("Good_food", true, false) != null, "a row for food")
	assert_true(ui.goods.find_child("Good_wood", true, false) != null, "a row for wood")
	ui.toggle_goods()
	assert_false(ui.goods.visible, "I closes it")
	var found := false
	for b in ui.powers.quick.get_children():
		if str(b.get_meta("label", "")) == "Goods":
			found = true
			(b as Button).pressed.emit()
	assert_true(found, "a Goods button in the quick bar")
	assert_true(ui.goods.visible)
	ui.goods.close()
	ui.hud_top.call("_chip_clicked", "wood")
	assert_true(ui.goods.visible, "a material chip opens it")
	assert_eq(ui.goods.selected, "wood", "on that good")
	ui.refresh_all()
	assert_true(ui.goods.find_child("Detail", true, false) != null, "the picked good shows where it comes from")
	ui.toggle_trade()
	assert_false(ui.goods.visible, "other big windows close it")


func test_rows_detail_and_chip_tooltip() -> void:
	_record({"wood": {"make:woodcutter": 30, "sites": -24, "use:workshop": -18}})
	var rep := GoodsWindow.report(_w(), _town())
	assert_eq(int(rep["days"]), 3)
	var wood := _row(rep, "wood")
	assert_eq(float(wood["made"]), 30.0)
	assert_eq(float(wood["used"]), 42.0)
	assert_eq(float(wood["net"]), -12.0)
	var uses: Array = wood["uses"]
	assert_eq(str(uses[0]["why"]), "sites", "biggest use first")
	assert_true(str(uses[1]["label"]).contains("makes tools"), "a workshop says what it makes: %s" % uses[1]["label"])
	assert_eq(str(wood["sources"][0]["label"]), GoodsWindow.building_name("woodcutter"))
	ui.hud_top.call("refresh")
	var tip := str(ui.hud_top.chip("wood")["tip"])
	assert_true(tip.contains("−12 a day (made 30, used 42)"), "the chip tooltip gives the balance: %s" % tip)
	assert_true(tip.contains("Click: where it comes from and goes"))
	ui.goods.open_good("wood")
	ui.refresh_all()
	var detail := ui.goods.find_child("Detail", true, false)
	assert_true(detail != null, "the detail is open")
	var texts: Array[String] = []
	for l in detail.find_children("*", "Label", true, false):
		texts.append((l as Label).text)
	assert_true(texts.has("Comes from") and texts.has("Goes to"), "two columns")
	assert_true(texts.has("Building sites"), "named uses: %s" % [texts])


func test_short_goods_name_the_cause_and_the_fix() -> void:
	# Households and homes found no goods: short, and with nothing that
	# makes goods yet the tip points to the trader.
	SimTowns.take_stock(_town(), "goods", 1000, "")
	_record({"goods": {"trader": 2, "households": -2}}, {}, {"goods": {"households": 9, "homes": 3}})
	var g := GoodsWindow.analyse(_w(), _town(), "goods")
	assert_eq(str(g["status"]), "short")
	assert_true(str(g["status_text"]).begins_with("Short by about 12"), str(g["status_text"]))
	assert_true(str(g["tip"]).contains("trader") or str(g["tip"]).contains("weaver"), str(g["tip"]))
	# Later: a factory waits for coal. Coal is short; goods say fix that first.
	_unlock_all()
	var f := _done("factory")
	var mine := _done("coal_mine")
	assert_true(f != null and mine != null, "a factory and a coal mine")
	_record({"goods": {"make:factory": 20, "households": -30}, "coal": {"make:coal_mine": 20, "use:factory": -20}},
		{"factory": {"coal": 6 * 60 * 3}}, {"goods": {"households": 10}})
	var counts := GoodsWindow.type_counts(_w(), _town())
	for sid in SimTowns.index(_w(), _town().id)["workplaces"]:
		var s: Structure = _w().structures[sid]
		if s.type == "factory" or s.type == "coal_mine":
			counts[s.type]["staffed"] = counts[s.type]["slots"]
	var sum := SimFlows.summary(_town())
	var coal := GoodsWindow.analyse(_w(), _town(), "coal", sum, counts)
	assert_eq(str(coal["status"]), "short", "the factory waited for coal")
	assert_true(str(coal["tip"]).contains("Factory waits about 3 h a day for coal"), str(coal["tip"]))
	assert_true(str(coal["tip"]).contains("more coal mine"), "how many more mines: %s" % coal["tip"])
	var goods := GoodsWindow.analyse(_w(), _town(), "goods", sum, counts)
	assert_true(str(goods["tip"]).contains("for coal: fix that first"), str(goods["tip"]))
	# Empty jobs come before building more.
	counts["factory"]["staffed"] = 0
	goods = GoodsWindow.analyse(_w(), _town(), "goods", sum, counts)
	assert_true(str(goods["tip"]).contains("empty jobs: workers first"), str(goods["tip"]))
	assert_false(str(goods["tip"]).contains("would cover it"), "no more factories while jobs are empty")


func test_surplus_and_the_best_maker() -> void:
	_unlock_all()
	assert_eq(str(GoodsWindow.best_maker(_w(), _town(), "goods")["type"]), "factory", "the factory makes most goods")
	SimTowns.add_stock(_town(), "ore", 300, "")
	_record({"ore": {"make:iron_mine": 10, "use:smithy": -4}})
	var ore := GoodsWindow.analyse(_w(), _town(), "ore")
	assert_eq(str(ore["status"]), "piling")
	assert_true(str(ore["tip"]).contains("6 a day more than you use"), str(ore["tip"]))
	assert_true(str(ore["tip"]).contains("steel mill"), "names a building that uses ore: %s" % ore["tip"])
	assert_false(str(ore["tip"]).contains("Sell"), "chain goods cannot be sold")
	assert_eq(GoodsWindow.signed_text(-12.0), "−12")
	assert_eq(GoodsWindow.amount_text(0.44), "0.4")
	assert_eq(GoodsWindow.amount_text(6.0), "6")
