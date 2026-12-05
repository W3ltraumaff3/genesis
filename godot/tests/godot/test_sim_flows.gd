extends TestCase
## The goods record (economy.md §3c): every stock change carries a reason,
## the record adds up to the real stock change, days roll and average, and
## workshops waiting for inputs are counted. Plus the 0.3.1 goods balance:
## households buy goods only once the last purchase wore off, and one sheep
## farm keeps a weaver busy.

const AREAS := ["sim", "econ"]

var w: World
var town: Town


func before_each() -> void:
	w = SimSetup.start_new_world(192, 21, "solo", [1], "wagon")
	town = w.towns[World.sorted_ids(w.towns)[0]]
	Sim.step(w)
	town.radius = 40


func _spot(size: Vector2i) -> Vector2i:
	for r in range(3, 36):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var t := town.center + Vector2i(dx, dy)
				if _free(t, size):
					return t
	return Vector2i(-1, -1)


func _free(t: Vector2i, size: Vector2i) -> bool:
	for y in range(t.y - 1, t.y + size.y + 1):
		for x in range(t.x - 1, t.x + size.x + 1):
			if not w.in_bounds(x, y) or w.occupancy[w.index(x, y)] != 0:
				return false
			var g := w.ground[w.index(x, y)]
			if g == World.Ground.WATER or g == World.Ground.ROCK or g == World.Ground.ROAD_DIRT or g == World.Ground.ROAD_PAVED:
				return false
	return true


func _done(id: String) -> Structure:
	var b := SimCatalog.building(id)
	var t := _spot(Vector2i(int(b["w"]), int(b["h"])))
	assert_true(t.x >= 0, "room for a %s" % id)
	return SimConstruction.create_done(w, town, id, t, 0, 1)


## Sum of every recorded change of `good` over all kept days.
func _recorded(good: String) -> int:
	var n := 0
	for e: Dictionary in town.flows.get("days", []):
		var row: Dictionary = (e["g"] as Dictionary).get(good, {})
		for why in row:
			n += int(row[why])
	return n


func test_note_roll_and_summary() -> void:
	town.flows = {}
	SimFlows.roll(w, town)
	SimFlows.note(town, "wood", "make:woodcutter", 10)
	SimFlows.note(town, "wood", "sites", -4)
	SimFlows.note(town, "wood", "", 99)
	var s := SimFlows.summary(town)
	assert_eq(int(s["days"]), 0, "today so far before the first full day")
	var wood: Dictionary = s["goods"]["wood"]
	assert_eq(float(wood["made"]), 10.0)
	assert_eq(float(wood["used"]), 4.0)
	assert_eq(float(wood["net"]), 6.0)
	assert_false((wood["in"] as Dictionary).has(""), "an empty reason is not a flow")
	# Days roll, the summary averages the full days, a reason both ways nets.
	for d in 5:
		w.tick += World.TICKS_PER_DAY
		SimFlows.roll(w, town)
		SimFlows.note(town, "wood", "make:woodcutter", 6)
		SimFlows.note(town, "wood", "trader", 3)
		SimFlows.note(town, "wood", "trader", -5)
	assert_eq((town.flows["days"] as Array).size(), SimFlows.KEEP_DAYS + 1, "today and three full days")
	s = SimFlows.summary(town)
	assert_eq(int(s["days"]), 3)
	wood = s["goods"]["wood"]
	assert_eq(float(wood["in"]["make:woodcutter"]), 6.0, "six a day")
	assert_eq(float(wood["out"]["trader"]), 2.0, "the trader took two a day on balance")
	assert_false((wood["in"] as Dictionary).has("trader"))


func test_record_adds_up_to_the_stock_change() -> void:
	_done("woodcutter")
	_done("farm_field")
	for i in 30:
		Sim.step(w)
	var base := {}
	for g in SimCatalog.GOODS + SimCatalog.CHAIN_GOODS:
		base[g] = SimTowns.stock(town, g) - _recorded(g)
	# Two days of ordinary play: meals, hauling, wood, tools wearing out.
	for i in World.TICKS_PER_DAY * 2:
		Sim.step(w)
	for g in SimCatalog.GOODS + SimCatalog.CHAIN_GOODS:
		assert_eq(SimTowns.stock(town, g) - _recorded(g), int(base[g]), "every %s change is recorded" % g)
	var s := SimFlows.summary(town)
	assert_true(int(s["days"]) >= 1, "a full day is on record")
	var wood: Dictionary = (s["goods"] as Dictionary).get("wood", {})
	assert_true(float((wood.get("in", {}) as Dictionary).get("make:woodcutter", 0.0)) > 0.0, "the woodcutter made wood")
	var food: Dictionary = (s["goods"] as Dictionary).get("food", {})
	assert_true(float((food.get("out", {}) as Dictionary).get("households", 0.0)) > 0.0, "households ate")
	for g in s["goods"]:
		for side in ["in", "out"]:
			for why in (s["goods"][g][side] as Dictionary):
				var key := str(why)
				assert_true(SimFlows.REASONS.has(key) or key.begins_with("make:") or key.begins_with("use:"),
					"known reason %s" % key)


func test_workshops_waiting_for_inputs_are_counted() -> void:
	town.tier = Town.Tier.ELECTRIC_CITY
	var mill := _done("steel_mill")
	SimTowns.add_stock(town, "ore", 20, "")
	town.flows = {}
	SimFlows.roll(w, town)
	mill.work_accum = 0.0
	SimTenants.produce(w, town, mill, 4)
	SimTenants.produce(w, town, mill, 4)
	var wt: Dictionary = (town.flows["days"][0]["wait"] as Dictionary).get("steel_mill", {})
	assert_true(int(wt.get("coal", 0)) > 0, "the steel mill waited for coal")
	assert_false(wt.has("ore"), "ore was there")
	SimTowns.add_stock(town, "coal", 20, "")
	SimTenants.produce(w, town, mill, 4)
	var g: Dictionary = town.flows["days"][0]["g"]
	assert_true(int(g["steel"]["make:steel_mill"]) > 0, "steel made by the mill")
	assert_true(int(g["coal"]["use:steel_mill"]) < 0, "coal used by the mill")


func test_households_buy_goods_once_the_last_purchase_wore_off() -> void:
	var hhs := SimEconomy.households_of(w, town.id)
	assert_true(hhs.size() >= 2, "the wagon brings families")
	for hh in hhs:
		hh.purse = 200
		hh.home_id = 0
	SimTowns.add_stock(town, "goods", 40, "")
	var on_market := func() -> void: w.cache["market_%d" % town.id] = [w.tick / World.TICKS_PER_HOUR, true]
	on_market.call()
	SimEconomy.payday(w, town)
	var after_first := SimTowns.stock(town, "goods")
	assert_eq(after_first, 40 - hhs.size(), "one each")
	for hh in hhs:
		assert_true(SimEconomy.has_new_things(w, hh), "they enjoy it")
	on_market.call()
	SimEconomy.payday(w, town)
	assert_eq(SimTowns.stock(town, "goods"), after_first, "nobody buys while it lasts")
	w.tick += World.TICKS_PER_DAY
	on_market.call()
	SimEconomy.payday(w, town)
	assert_eq(SimTowns.stock(town, "goods"), after_first, "still enjoying it a day later")
	w.tick += World.TICKS_PER_DAY
	on_market.call()
	SimEconomy.payday(w, town)
	assert_eq(SimTowns.stock(town, "goods"), after_first - hhs.size(), "two days on they buy again")
	# Empty stores: the wish is recorded as unmet.
	SimTowns.take_stock(town, "goods", 1000, "")
	town.flows = {}
	SimFlows.roll(w, town)
	w.tick += World.TICKS_PER_DAY * 2
	on_market.call()
	SimEconomy.payday(w, town)
	var miss: Dictionary = town.flows["days"][0]["miss"]
	assert_eq(int(miss["goods"]["households"]), hhs.size(), "every household missed its goods")


func test_a_sheep_farm_keeps_a_weaver_busy() -> void:
	var wool_per_day := GoodsWindow.per_day(w, town, "sheep_farm")
	var weaver := GoodsWindow.per_day(w, town, "weaver")
	var need := weaver * float(int(SimCatalog.bal("production.recipes.cloth.inputs", {})["wool"]))
	assert_true(wool_per_day >= need, "one sheep farm feeds a weaver (%.1f wool, %.1f needed)" % [wool_per_day, need])
	assert_true(weaver >= 6.0, "a weaver makes about 6 goods a day")
	assert_true(GoodsWindow.per_day(w, town, "factory") > weaver * 3.0, "a factory makes far more")
