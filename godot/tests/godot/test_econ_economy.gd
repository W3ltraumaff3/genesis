extends TestCase
## Economy (economy.md §3-§5, §8): ledger, wages/rent/market flows, traders,
## tools, alerts, difficulty multipliers.

const AREAS := ["sim", "econ"]


func _world(preset: String = "wagon", seed_value: int = 21, difficulty: String = "") -> World:
	var w := SimSetup.start_new_world(192, seed_value, "solo", [1], preset)
	if not difficulty.is_empty():
		var res := SimCommands.execute(w, 0, {"type": "configure_world", "difficulty": difficulty})
		assert_true(bool(res["ok"]), "difficulty %s accepted: %s" % [difficulty, res])
	Sim.step(w)
	return w


func _town(w: World) -> Town:
	return w.towns[World.sorted_ids(w.towns)[0]]


## A staffed market (the market economy switches on).
func _open_market(w: World, town: Town) -> Structure:
	town.tier = maxi(town.tier, Town.Tier.MARKET_TOWN)   # markets come with the market town
	town.econ["tier_seen"] = town.tier
	var m := SimSetup.place_done(w, town, "market", town.center, 20)
	assert_true(m != null, "market placed")
	for pid in SimTowns.residents(w, town.id):
		var p: Person = w.people[pid]
		if SimTowns.can_work(p) and p.stage == Person.Stage.ADULT and p.workplace_id == 0:
			SimTowns.take_job(w, p, m.id)
			break
	w.cache.erase("market_%d" % town.id)
	assert_true(SimEconomy.market_on(w, town), "market economy on")
	return m


func _purses(w: World, town: Town) -> int:
	var n := 0
	for hh in SimEconomy.households_of(w, town.id):
		n += hh.purse
	return n


func test_start_money_and_ledger_balance() -> void:
	var w := _world("big_valley")
	var town := _town(w)
	assert_eq(town.treasury, SimCatalog.bali("big_valley.treasury", SimEconData.i("economy.start.treasury")), "start treasury")
	for hh in SimEconomy.households_of(w, town.id):
		assert_eq(hh.purse, SimEconData.i("economy.start.purse"), "start purse")
	assert_eq(SimEconomy.money_total(w), SimEconomy.money_expected(w), "books balance at the start")
	_open_market(w, town)
	town.policies["auto_trade"] = false
	var t0 := town.treasury
	var p0 := _purses(w, town)
	Sim.run(w, 2 * World.TICKS_PER_DAY)
	var l := town.ledger
	assert_true(int(l.get("wages", 0)) > 0, "wages were paid (%s)" % l)
	assert_true(int(l.get("rent", 0)) > 0, "rent was paid")
	assert_true(int(l.get("market", 0)) > 0, "households bought food")
	assert_true(int(l.get("tax", 0)) > 0, "wage tax kept")
	var inflow := int(l.get("rent", 0)) + int(l.get("market", 0)) + int(l.get("goods", 0))
	# Coins spent out of the valley (upkeep, fees, research) are booked negative.
	var spent := int(l.get("upkeep", 0)) + int(l.get("construction", 0)) + int(l.get("research", 0)) + int(l.get("market_bonus", 0))
	assert_eq(town.treasury - t0, inflow - int(l.get("wages", 0)) + int(l.get("trader_in", 0)) - int(l.get("trader_out", 0)) + spent,
		"treasury change matches the ledger")
	assert_eq(_purses(w, town) - p0, int(l.get("wages", 0)) - inflow, "purses change matches the ledger")
	assert_eq(SimEconomy.money_total(w), SimEconomy.money_expected(w), "no free money")
	assert_eq(int((w.econ["money"] as Dictionary)["life"]), 0, "no unexplained flows")


func test_wages_tax_and_rent() -> void:
	var w := _world("big_valley")
	var town := _town(w)
	_open_market(w, town)
	for pid in SimTowns.residents(w, town.id):
		var p: Person = w.people[pid]
		p.paid_minutes = int(p.stats.get("work_minutes", 0)) + int(p.stats.get("build_minutes", 0))
		p.wage_acc = 0.0
	var worker: Person = null
	for pid in SimTowns.residents(w, town.id):
		var p: Person = w.people[pid]
		if p.workplace_id != 0:
			worker = p
			break
	worker.stats["work_minutes"] = int(worker.stats.get("work_minutes", 0)) + 600
	var hh: Household = w.households[worker.household_id]
	for h in SimEconomy.households_of(w, town.id):
		h.purse = 10
	var t0 := town.treasury
	var l0 := town.ledger.duplicate()
	SimEconomy.payday(w, town)
	var gross := int(floor(10.0 * SimEconData.f("economy.wage_per_hour")))
	var tax := roundi(float(gross) * SimEconData.f("economy.tax_rate.normal"))
	var rent := SimEconData.i("economy.rent.normal") if hh.home_id != 0 else 0
	assert_eq(hh.purse, 10 + gross - tax - rent, "net wage minus rent")
	assert_eq(int(town.ledger.get("wages", 0)) - int(l0.get("wages", 0)), gross - tax, "wages booked net")
	assert_eq(int(town.ledger.get("tax", 0)) - int(l0.get("tax", 0)), tax, "tax booked")
	var rent_in := int(town.ledger.get("rent", 0)) - int(l0.get("rent", 0))
	assert_true(rent_in >= rent, "rent collected")
	assert_eq(town.treasury - t0, rent_in - (gross - tax), "treasury paid the net wage and took rent")
	# High taxes keep more.
	town.policies["tax"] = "high"
	assert_true(SimEconomy.tax_rate(town) > SimEconData.f("economy.tax_rate.normal"), "high tax rate")
	# An empty treasury owes wages.
	town.treasury = 0
	worker.stats["work_minutes"] = int(worker.stats["work_minutes"]) + 600
	SimEconomy.payday(w, town)
	assert_true(worker.wages_owed > 0, "unpaid wages are owed")
	assert_eq(int(town.econ.get("unpaid", 0)), 1, "one worker unpaid")
	var labels: Array = []
	for m in SimHooks.happiness_modifiers(w, worker):
		labels.append(m["label"])
	assert_has(labels, "Wages unpaid", "unpaid wages hurt")
	# Owed wages are paid later without being taxed twice.
	var owed := worker.wages_owed
	var tax_before := int(town.ledger.get("tax", 0))
	var wages_before := int(town.ledger.get("wages", 0))
	town.treasury = 100
	SimEconomy.payday(w, town)
	assert_eq(worker.wages_owed, 0, "owed wages paid")
	assert_eq(int(town.ledger.get("tax", 0)), tax_before, "no second tax")
	assert_eq(int(town.ledger.get("wages", 0)) - wages_before, owed, "exactly the owed wage was paid")
	town.treasury = 0
	worker.stats["work_minutes"] = int(worker.stats["work_minutes"]) + 600
	SimEconomy.payday(w, town)
	SimEconomy.update_alerts(w, town)
	var ids: Array = []
	for a in town.alerts:
		ids.append(a["id"])
	assert_has(ids, "wages", "wage alert")
	SimEconomy.reconcile(w)
	assert_eq(SimEconomy.money_total(w), SimEconomy.money_expected(w), "books still balance")


func test_no_wages_before_the_market() -> void:
	var w := _world("big_valley")
	var town := _town(w)
	var p0 := _purses(w, town)
	Sim.run(w, World.TICKS_PER_DAY)
	assert_false(SimEconomy.market_on(w, town), "no market")
	assert_eq(_purses(w, town), p0, "communal economy: purses untouched")
	assert_eq(int(town.ledger.get("wages", 0)), 0, "no wages")


func test_trader_premium_and_round_trip_loss() -> void:
	var w := _world()
	var town := _town(w)
	var bad := SimCommands.execute(w, 1, {"type": "trade", "town": town.id, "good": "wood", "amount": 10})
	assert_eq(str(bad["code"]), "no_trader", "no trader yet")
	SimEconomy._trader_arrives(w, town)
	assert_true(SimEconomy.trader_present(w, town), "trader in town")
	var buy := SimEconomy.trade_quote(town, "wood", 10)
	var sell := SimEconomy.trade_quote(town, "wood", -10)
	assert_eq(buy, int(ceil(10.0 * 2.0 * SimEconData.f("economy.trader.sell_premium"))), "buy at a premium")
	assert_eq(sell, int(floor(10.0 * 2.0 * SimEconData.f("economy.trader.buy_discount"))), "sell at a discount")
	assert_true(buy > sell, "a round trip loses money")
	var t0 := town.treasury
	var wood0 := SimTowns.stock(town, "wood")
	var r1 := SimCommands.execute(w, 1, {"type": "trade", "town": town.id, "good": "wood", "amount": 10})
	assert_true(bool(r1["ok"]), "bought: %s" % r1)
	var r2 := SimCommands.execute(w, 1, {"type": "trade", "town": town.id, "good": "wood", "amount": -10})
	assert_true(bool(r2["ok"]), "sold: %s" % r2)
	assert_eq(SimTowns.stock(town, "wood"), wood0, "wood back where it was")
	assert_eq(town.treasury, t0 - buy + sell, "lost the premium")
	assert_eq(SimEconomy.money_total(w), SimEconomy.money_expected(w), "books balance")
	assert_eq(str(SimCommands.validate(w, 1, {"type": "trade", "town": town.id, "good": "wood", "amount": 999})["code"]),
		"trader_sold_out", "trader stock is limited")
	assert_eq(str(SimCommands.validate(w, 1, {"type": "trade", "town": town.id, "good": "gold", "amount": 1})["code"]), "bad_good", "unknown good")
	assert_eq(str(SimCommands.validate(w, 1, {"type": "trade", "town": town.id, "good": "stone", "amount": -500})["code"]),
		"not_enough_goods", "can't sell what we don't have")
	town.treasury = 0
	assert_eq(str(SimCommands.validate(w, 1, {"type": "trade", "town": town.id, "good": "tools", "amount": 2})["code"]),
		"not_enough_coins", "can't pay")
	# Hard traders charge more.
	var hw := _world("wagon", 21, "hard")
	var ht := _town(hw)
	SimEconomy._trader_arrives(hw, ht)
	assert_true(SimEconomy.trade_quote(ht, "wood", 10) > buy, "hard traders are dearer")


func test_auto_trade_sells_surplus_and_buys_site_needs() -> void:
	var w := _world()
	var town := _town(w)
	town.stock["wood"] = 400
	town.stock["stone"] = 0
	var spot := SimSetup.find_spot(w, town, "shrine", town.center, 20)
	SimCommands.execute(w, 1, {"type": "place_blueprint", "building": "shrine", "tile": spot["tile"], "rotation": spot["rotation"], "town": town.id})
	var t0 := town.treasury
	SimEconomy._trader_arrives(w, town)
	assert_true(SimTowns.stock(town, "wood") < 400, "surplus wood sold")
	assert_true(SimTowns.stock(town, "stone") > 0, "missing stone bought")
	assert_true(int(town.ledger.get("trader_in", 0)) > 0 and int(town.ledger.get("trader_out", 0)) > 0, "both directions booked")
	assert_eq(town.treasury, t0 + int(town.ledger["trader_in"]) - int(town.ledger["trader_out"]), "treasury follows the trades")
	assert_eq(SimEconomy.money_total(w), SimEconomy.money_expected(w), "books balance")


func test_tools_wear_and_boost_production() -> void:
	var made := {}
	for with_tools in [false, true]:
		var w := SimSetup.start_new_world(192, 23, "solo", [1], "wagon")
		var town := _town(w)
		SimSetup.place_done(w, town, "farm_field", town.center + Vector2i(6, 6), 14)
		SimSetup.place_done(w, town, "farm_field", town.center + Vector2i(-6, 6), 14)
		for pid in SimTowns.residents(w, town.id):
			var p: Person = w.people[pid]
			if p.profession == "builder":
				p.profession = ""
		town.stock["tools"] = 20 if with_tools else 0
		SimTowns.hourly(w, town)
		# Three working days and the fourth's morning (the world begins at 07:00).
		Sim.run(w, 3 * World.TICKS_PER_DAY + 6 * World.TICKS_PER_HOUR)
		made[with_tools] = int(town.stats.get("made_food", 0))
		if with_tools:
			var worn := int(town.stats.get("tools_worn", 0))
			assert_true(worn > 0, "tools wore out (%d, wear %.2f)" % [worn, float(town.econ.get("tool_wear", 0.0))])
			assert_eq(SimTowns.stock(town, "tools"), 20 - worn, "worn tools left the stock")
			var equipped := 0
			for pid in SimTowns.residents(w, town.id):
				if (w.people[pid] as Person).has_tool:
					equipped += 1
			assert_true(equipped > 0, "workers carry tools")
	assert_true(float(made[true]) > float(made[false]) * 1.12, "tools raise output (%d vs %d)" % [made[true], made[false]])


func test_food_alert_reads_as_a_cause_chain() -> void:
	var w := _world()
	var town := _town(w)
	SimSetup.place_done(w, town, "farm_field", town.center + Vector2i(6, 6), 14)
	for pid in SimTowns.residents(w, town.id):
		var p: Person = w.people[pid]
		SimTowns.take_job(w, p, 0)
		if SimTowns.can_work(p) and p.stage == Person.Stage.ADULT:
			p.profession = "builder"
	town.stock["food"] = 3
	SimTowns.update_stats(w, town)
	SimEconomy.update_alerts(w, town)
	var food: Dictionary = {}
	for a in town.alerts:
		if str(a["id"]) == "food":
			food = a
	assert_false(food.is_empty(), "food alert raised (%s)" % [town.alerts])
	var text := str(food.get("text", ""))
	assert_true(text.begins_with("Food for 0."), "starts with the days: %s" % text)
	assert_true(text.contains("2 of 2 farm slots empty"), "names the empty slots: %s" % text)
	assert_true(text.contains("no free home for new settlers"), "explains why nobody can be hired: %s" % text)
	assert_eq(str(food["level"]), "danger", "danger below 1.5 days")
	assert_eq(str(town.alerts[0]["level"]), "danger", "most severe first")
	var ids: Array = []
	for a in town.alerts:
		ids.append(a["id"])
	assert_has(ids, "homeless", "homeless alert too")


func test_difficulty_food_costs_and_start() -> void:
	var hard := _world("wagon", 21, "hard")
	var gentle := _world("wagon", 21, "gentle")
	var ht := _town(hard)
	var gt := _town(gentle)
	var wood := SimCatalog.bali("wagon.stock.wood")
	assert_eq(SimTowns.stock(ht, "wood"), wood, "hard keeps the founders' cart whole")
	var purse := roundi(SimEconData.f("economy.start.purse", 15.0) * 0.75)
	for hid in hard.households:
		assert_eq((hard.households[hid] as Household).purse, purse, "hard starts with fewer coins")
	assert_eq(SimTowns.stock(gt, "wood"), roundi(wood * 1.5), "gentle starts with more")
	var spot := SimSetup.find_spot(hard, ht, "cottage", ht.center, 20)
	var res := SimCommands.execute(hard, 1, {"type": "place_blueprint", "building": "cottage", "tile": spot["tile"], "rotation": spot["rotation"], "town": ht.id})
	var s: Structure = hard.structures[int(res["id"])]
	var base: Dictionary = SimCatalog.building("cottage")["cost_int"]
	var hard_cost := {}
	var gentle_cost := {}
	for g in base:
		hard_cost[g] = roundi(float(base[g]) * 1.25)
		gentle_cost[g] = roundi(float(base[g]) * 0.75)
	assert_eq(SimConstruction.cost_of(s), hard_cost, "hard cottages cost 25 %")
	var gs := SimConstruction.create(gentle, gt, "cottage", Vector2i(5, 5), 0, 1)
	assert_eq(SimConstruction.cost_of(gs), gentle_cost, "gentle cottages cost 25 % less")
	Sim.run(hard, 2 * World.TICKS_PER_DAY)
	Sim.run(gentle, 2 * World.TICKS_PER_DAY)
	assert_true(int(ht.stats.get("food_spoiled", 0)) > 0, "hard: people eat more")
	assert_true(int(gt.stats.get("food_saved", 0)) > 0, "gentle: people eat less")
	var meals := int(ht.econ.get("meals_seen", 0))
	assert_near(float(ht.stats.get("food_spoiled", 0)), float(meals) * 0.25, 1.01, "a quarter extra")
	assert_eq(SimDifficulty.mult(hard, "faith"), 0.75, "hard faith")
	assert_eq(SimDifficulty.mult(gentle, "emigration_mood"), 15.0, "gentle emigration threshold")
	assert_eq(SimHooks.emigration_mood(hard), 35.0, "hard emigration threshold via hook")
	assert_eq(str(SimCommands.validate(hard, 0, {"type": "configure_world", "difficulty": "brutal"})["code"]), "bad_difficulty", "unknown preset")


## Owner, 0.3.0 playtest: "where do my goods always go?" Households buy
## goods at the market, but not the ones an open site (the Observatory's
## 20) still needs.
func test_market_shopping_leaves_the_goods_a_site_needs() -> void:
	var w := _world()
	var town := _town(w)
	_open_market(w, town)
	for hid in w.households:
		(w.households[hid] as Household).purse = 500
	town.stock["goods"] = 5
	town.tier = Town.Tier.CITY
	var site := SimConstruction.create(w, town, "observatory", town.center + Vector2i(12, 12), 0, 1)
	assert_true(site != null, "observatory site")
	var need := 0
	for i in SimConstruction.phases(site).size():
		need += int(SimConstruction.phase_cost(w, site, i).get("goods", 0))
	assert_true(need > 0, "the observatory needs goods")
	assert_eq(SimEconomy.input_free(w, town, "goods"), 5 - need, "the site holds the goods of all its phases")
	SimEconomy.payday(w, town)
	assert_eq(SimTowns.stock(town, "goods"), 5, "no goods sold while the site needs them")
	w.cache.clear()
	town.stock["goods"] = 30
	SimEconomy.payday(w, town)
	assert_true(SimTowns.stock(town, "goods") >= need and SimTowns.stock(town, "goods") < 30, "spare goods sold, the site's %d kept: %d" % [need, SimTowns.stock(town, "goods")])


## Owner, 0.3.0 playtest: 87,000 food in stock and six empty sheep farms.
## With plenty of food, farmers move to free slots elsewhere, one an hour;
## when food runs short they go back to the fields.
func test_labour_follows_food() -> void:
	var w := _world("big_valley")
	var town := _town(w)
	town.tier = Town.Tier.CITY
	var sheep := SimConstruction.create_done(w, town, "sheep_farm", town.center + Vector2i(14, -14), 0, 1)
	assert_true(sheep != null, "sheep farm")
	for pid in SimTowns.residents(w, town.id):
		var p: Person = w.people[pid]
		if p.stage == Person.Stage.ADULT and p.workplace_id == 0 and p.profession != "builder" and p.profession != "hauler":
			p.profession = "builder"   # nobody unemployed
	var farmers := func() -> int:
		var n := 0
		for pid in SimTowns.residents(w, town.id):
			var p: Person = w.people[pid]
			var s: Structure = w.structures.get(p.workplace_id)
			if s != null and str(SimCatalog.building(s.type).get("produces", "")) == "food":
				n += 1
		return n
	var before: int = farmers.call()
	assert_true(before > 2, "farmers to start with")
	town.food_days = 100.0
	for h in 3:
		SimTowns.balance_labour(w, town)
	assert_eq(farmers.call(), before - 3, "one farmer an hour moves to a free slot")
	for h in 12:
		SimTowns.balance_labour(w, town)
	assert_eq(SimTowns.workers_of(w, sheep.id), 2, "the sheep farm filled from the fields")
	var rich: int = farmers.call()
	town.food_days = 5.0
	for h in 3:
		SimTowns.balance_labour(w, town)
	assert_eq(farmers.call(), rich + 3, "back to the fields when food runs short, one an hour")
	town.food_days = 20.0
	var now: int = farmers.call()
	SimTowns.balance_labour(w, town)
	assert_eq(farmers.call(), now, "nothing moves between 10 and 30 days")


## 0.3.0 playtest: two smithies turned all ore into tools and the steel mill
## got none. While a steel mill has staff, other recipes leave 6 ore.
func test_smithies_leave_ore_for_a_staffed_steel_mill() -> void:
	var w := _world("big_valley")
	var town := _town(w)
	town.chain["ore"] = 7
	assert_eq(SimEconomy.input_free(w, town, "ore", "recipes.smithy_tools"), 7, "no steel mill: the smithy may use all ore")
	var mill := SimConstruction.create_done(w, town, "steel_mill", town.center + Vector2i(14, 14), 0, 1)
	w.cache.clear()
	assert_eq(SimEconomy.input_free(w, town, "ore", "recipes.smithy_tools"), 7, "an empty steel mill reserves nothing")
	for pid in SimTowns.residents(w, town.id):
		var p: Person = w.people[pid]
		if p.stage == Person.Stage.ADULT:
			SimTowns.take_job(w, p, mill.id)
			break
	w.cache.clear()
	assert_eq(SimEconomy.input_free(w, town, "ore", "recipes.smithy_tools"), 1, "a staffed mill keeps 6 ore from the smithy")
	assert_eq(SimEconomy.input_free(w, town, "ore", "recipes.steel"), 7, "the steel mill uses it all")
