class_name SimEconomy
extends RefCounted
## Coins, wages, rent, taxes, the market, traveling traders, tools,
## production bonuses, food security and alerts (economy.md §3-§5).
##
## Money only enters through the start endowment and trader purchases of
## surplus, and only leaves through trader sales; everything else moves
## coins between treasuries and purses. `reconcile` books any other change
## (SIM-LIFE: emigrants taking their purse, festivals) as "life" so the
## ledger always balances.

## The player's materials (SimCatalog.GOODS).
const GOODS: Array[String] = SimCatalog.GOODS
## Mood label of a goods purchase (a market sale refreshes it).
const GOODS_MOOD := "New things at home"


# --- Setup and the ledger ---------------------------------------------------

## First sight of a town: start coins (treasury, purses) scaled by the
## difficulty's "start", starting materials by its "start_goods".
static func ensure_town(w: World, town: Town) -> void:
	if bool(town.econ.get("init", false)):
		return
	town.econ["init"] = true
	# Coins the town already holds (set up by SIM) count as its start money.
	var added := town.treasury
	for hid in World.sorted_ids(w.households):
		var h: Household = w.households[hid]
		if h.town_id == town.id:
			added += h.purse
	_money(w)["start"] = int(_money(w).get("start", 0)) + added
	_money(w)["expected"] = int(_money(w).get("expected", 0)) + added
	reconcile(w)
	added = 0
	var m := SimDifficulty.mult(w, "start")
	if not bool(town.econ.get("no_endowment", false)):
		if town.treasury == 0:
			town.treasury = roundi(SimEconData.f("economy.start.treasury", 50.0) * m)
			added += town.treasury
		var purse := roundi(SimEconData.f("economy.start.purse", 15.0) * m)
		for hid in World.sorted_ids(w.households):
			var hh: Household = w.households[hid]
			if hh.town_id == town.id and hh.purse == 0:
				hh.purse = purse
				added += purse
		# The founders' cart: Hard keeps it whole (its costs are higher
		# already), so the first woodcutter stays affordable (economy.md §8).
		var mg := SimDifficulty.mult(w, "start_goods")
		if not is_equal_approx(mg, 1.0) and w.tick == SimSetup.start_tick(w):
			for g in GOODS:
				town.stock[g] = roundi(float(SimTowns.stock(town, g)) * mg)
	_money(w)["start"] = int(_money(w).get("start", 0)) + added
	_money(w)["expected"] = money_total(w)
	town.econ["meals_seen"] = int(town.stats.get("meals", 0))
	town.econ["tier_seen"] = town.tier


static func _money(w: World) -> Dictionary:
	if not w.econ.has("money"):
		w.econ["money"] = {"start": 0, "trader_in": 0, "trader_out": 0, "life": 0, "expected": 0, "spent": 0, "bonus_in": 0}
	return w.econ["money"]


## Coins in the world: treasuries, purses and caravans on the road.
static func money_total(w: World) -> int:
	var n := 0
	for tid in w.towns:
		n += (w.towns[tid] as Town).treasury
	for hid in w.households:
		n += (w.households[hid] as Household).purse
	for c in w.caravans:
		n += int(c.get("coins", 0))
	return n


## Books coin changes made outside ECON (life events) since the last pass.
static func reconcile(w: World) -> void:
	var m := _money(w)
	var total := money_total(w)
	var diff := total - int(m.get("expected", 0))
	if diff != 0:
		m["life"] = int(m.get("life", 0)) + diff
	m["expected"] = total


## Sources minus sinks; equals money_total() when the books balance.
static func money_expected(w: World) -> int:
	var m := _money(w)
	return int(m.get("start", 0)) + int(m.get("trader_in", 0)) - int(m.get("trader_out", 0)) + int(m.get("life", 0)) 		- int(m.get("spent", 0)) + int(m.get("bonus_in", 0))


static func book(town: Town, key: String, amount: int) -> void:
	if amount != 0:
		town.ledger[key] = int(town.ledger.get(key, 0)) + amount


## External flows (traders) keep the world totals in step.
static func _external(w: World, town: Town, key: String, amount: int) -> void:
	var m := _money(w)
	m[key] = int(m.get(key, 0)) + amount
	m["expected"] = int(m.get("expected", 0)) + (amount if key == "trader_in" else -amount)
	book(town, key, amount)


## Coins leaving the valley from the treasury (builders' fees, upkeep,
## research, landmarks; plan §2 "Coins"): booked as `key` in the town
## ledger and as "spent" in the world's money books. Returns what was paid.
static func spend(w: World, town: Town, key: String, amount: int) -> int:
	var n := mini(maxi(0, amount), town.treasury)
	if n <= 0:
		return 0
	reconcile(w)
	town.treasury -= n
	var m := _money(w)
	m["spent"] = int(m.get("spent", 0)) + n
	m["expected"] = int(m.get("expected", 0)) - n
	book(town, key, -n)
	return n


## Coins entering the treasury from a bonus (landmark, tech; e.g. market
## income): booked as `key` and as "bonus_in" in the money books.
static func mint(w: World, town: Town, key: String, amount: int) -> void:
	if amount <= 0:
		return
	reconcile(w)
	town.treasury += amount
	var m := _money(w)
	m["bonus_in"] = int(m.get("bonus_in", 0)) + amount
	m["expected"] = int(m.get("expected", 0)) + amount
	book(town, key, amount)


## A refund of coins spent earlier (a cancelled blueprint's fee).
static func refund(w: World, town: Town, key: String, amount: int) -> void:
	if amount <= 0:
		return
	reconcile(w)
	town.treasury += amount
	var m := _money(w)
	m["spent"] = int(m.get("spent", 0)) - amount
	m["expected"] = int(m.get("expected", 0)) + amount
	book(town, key, amount)


# --- Market economy -----------------------------------------------------------

## True once the town has a finished market with a merchant (Village unlock).
static func market_on(w: World, town: Town) -> bool:
	var key := "market_%d" % town.id
	var cached: Array = w.cache.get(key, [])
	if not cached.is_empty() and int(cached[0]) == w.tick / World.TICKS_PER_HOUR:
		return bool(cached[1])
	var on := false
	var tenants := SimTenants.sim_staffing(w, town)   # tenants staff services too (simulation.md §16b)
	for sid in SimTowns.index(w, town.id)["workplaces"]:
		var s: Structure = w.structures[sid]
		if s.type == "market" and SimTowns.workers_of(w, sid) + int(tenants.get(sid, 0)) >= SimEconData.i("economy.market.min_merchants", 1):
			on = true
			break
	w.cache[key] = [w.tick / World.TICKS_PER_HOUR, on]
	return on


static func tax_rate(town: Town) -> float:
	return SimEconData.f("economy.tax_rate." + str(town.policies.get("tax", "normal")), 0.2)


static func rent(town: Town) -> int:
	return SimEconData.i("economy.rent." + str(town.policies.get("tax", "normal")), 2)


static func households_of(w: World, town_id: int) -> Array[Household]:
	var out: Array[Household] = []
	for hid in World.sorted_ids(w.households):
		var hh: Household = w.households[hid]
		if hh.town_id == town_id and not hh.member_ids.is_empty():
			out.append(hh)
	return out


static func is_worker(p: Person) -> bool:
	return p.alive and (p.workplace_id != 0 or p.profession == "builder" or p.profession == "hauler")


## Daily 18:00: wages (minus tax) from the treasury, rent and goods
## purchases into it. Before the market economy only the minute counters
## move, so the first payday does not pay for the communal days.
static func payday(w: World, town: Town) -> void:
	reconcile(w)
	var on := market_on(w, town)
	var wage := SimEconData.f("economy.wage_per_hour", 0.6)
	var rate := tax_rate(town)
	var unpaid := 0
	var taxed := 0
	for pid in SimTowns.residents(w, town.id):
		var p: Person = w.people[pid]
		var minutes := int(p.stats.get("work_minutes", 0)) + int(p.stats.get("build_minutes", 0))
		var delta := maxi(0, minutes - p.paid_minutes)
		p.paid_minutes = minutes
		if not on:
			continue
		p.wage_acc += float(delta) / 60.0 * wage
		var gross := int(floor(p.wage_acc))
		p.wage_acc -= floor(p.wage_acc)
		if gross <= 0 and p.wages_owed <= 0:
			continue
		# Tax on today's wage only; owed wages are already net.
		var tax := roundi(float(gross) * rate)
		var net := gross - tax + p.wages_owed
		var paid := mini(net, town.treasury)
		town.treasury -= paid
		p.wages_owed = net - paid
		var hh: Household = w.households.get(p.household_id)
		if hh != null:
			hh.purse += paid
		else:
			town.treasury += paid
		book(town, "wages", paid)
		book(town, "tax", tax)
		taxed += tax
		if p.wages_owed > 0:
			unpaid += 1
	town.econ["unpaid"] = unpaid
	if not on:
		return
	var r := rent(town)
	var gp := SimEconData.i("economy.market.goods_price", 6)
	for hh in households_of(w, town.id):
		if hh.home_id != 0 and r > 0:
			var pay := mini(r, hh.purse)
			hh.purse -= pay
			town.treasury += pay
			book(town, "rent", pay)
			taxed += pay
		# Goods (one consumer good, plan §2): bought from the town's stock,
		# only once the last purchase's "New things at home" wears off
		# (0.3.1 playtest: daily buying ate goods for no extra mood).
		var wants_goods := hh.purse > SimEconData.i("economy.market.goods_threshold", 30) and not has_new_things(w, hh)
		if wants_goods and input_free(w, town, "goods") <= 0:
			SimFlows.missed(town, "goods", "households", 1)
		elif wants_goods:
			SimTowns.take_stock(town, "goods", 1, "households")
			hh.purse -= gp
			town.treasury += gp
			book(town, "goods", gp)
			town.stats["goods_sold"] = int(town.stats.get("goods_sold", 0)) + 1
			for p in SimTowns.members(w, hh):
				SimEcon.add_mood(w, p, GOODS_MOOD, SimEconData.f("economy.market.goods_mood", 4.0),
					24 * SimEconData.i("economy.market.goods_days", 2))
	# Tenants' rent and goods, offices' business coins (simulation.md §16b).
	taxed += SimTenants.payday(w, town)
	# Landmark and tech bonus on rent and tax (comes from outside: booked).
	var bonus := SimProgress.effect(w, town, "market_income")
	if bonus > 0.0 and taxed > 0:
		_money(w)["expected"] = money_total(w)
		mint(w, town, "market_bonus", roundi(float(taxed) * bonus))
	_money(w)["expected"] = money_total(w)


## Hourly market purchases: households in market reach top up their pantry
## from the stock and pay the market price into the treasury.
## True while a member still enjoys the last goods purchase (more than
## `economy.market.goods_rebuy_hours` of "New things at home" left).
static func has_new_things(w: World, hh: Household) -> bool:
	var until := w.tick + SimEconData.i("economy.market.goods_rebuy_hours", 6) * World.TICKS_PER_HOUR
	for p in SimTowns.members(w, hh):
		for e in p.mood_effects:
			if str(e["label"]) == GOODS_MOOD and int(e["until"]) > until:
				return true
	return false


static func market_hour(w: World, town: Town) -> void:
	if not market_on(w, town):
		return
	var target := SimEconData.i("economy.market.pantry_target", 6)
	var price := maxi(1, roundi(SimEconData.f("economy.prices.food", 1.0)))
	for hh in households_of(w, town.id):
		if hh.home_id == 0 or not bool(SimCoverage.home(w, hh.home_id).get("market", false)):
			continue
		var have := int(hh.pantry.get("food", 0))
		var want := mini(target - have, SimTowns.stock(town, "food"))
		want = mini(want, hh.purse / price)
		if want <= 0:
			continue
		var got := SimTowns.take_stock(town, "food", want, "households")
		hh.pantry["food"] = have + got
		hh.purse -= got * price
		town.treasury += got * price
		book(town, "market", got * price)


# --- Traders ------------------------------------------------------------------

static func trader_present(w: World, town: Town) -> bool:
	return not town.trader.is_empty() and w.tick < int(town.trader.get("until", 0))


static func _trader_arrives(w: World, town: Town) -> void:
	var prem := SimEconData.f("economy.trader.sell_premium", 1.6) * SimDifficulty.mult(w, "trader_premium")
	var disc := SimEconData.f("economy.trader.buy_discount", 0.6) * (1.0 + SimProgress.effect(w, town, "trade_prices"))
	var sells := {}
	var buys := {}
	for g in GOODS:
		var base := SimEconData.f("economy.prices." + g, 1.0)
		sells[g] = snappedf(base * prem, 0.01)
		buys[g] = snappedf(base * disc, 0.01)
	var hours := SimEconData.i("economy.trader.leave_hour", 16) - SimEconData.i("economy.trader.arrive_hour", 10)
	town.trader = {"until": w.tick + hours * World.TICKS_PER_HOUR, "sells": sells, "buys": buys,
		"stock": SimEconData.d("economy.trader.stock").duplicate(), "demand": SimEconData.d("economy.trader.demand").duplicate()}
	town.stats["traders"] = int(town.stats.get("traders", 0)) + 1
	SimEcon.event(w, "trader", town.id, "A traveling trader stopped at %s" % town.name)
	if bool(town.policies.get("auto_trade", true)):
		auto_trade(w, town)


## Price of `amount` units (buy: rounded up, sell: rounded down).
static func trade_quote(town: Town, good: String, amount: int) -> int:
	if amount > 0:
		return int(ceil(float(amount) * float((town.trader.get("sells", {}) as Dictionary).get(good, 0.0)) - 0.0001))
	return int(floor(float(-amount) * float((town.trader.get("buys", {}) as Dictionary).get(good, 0.0)) + 0.0001))


## Checks a trade with the present trader; {} when fine, else a fail code.
static func trade_check(w: World, town: Town, good: String, amount: int) -> String:
	if not trader_present(w, town):
		return "no_trader"
	if not GOODS.has(good):
		return "bad_good"
	if amount == 0 or absi(amount) > 1000:
		return "bad_amount"
	if amount > 0:
		if int((town.trader["stock"] as Dictionary).get(good, 0)) < amount:
			return "trader_sold_out"
		if town.treasury < trade_quote(town, good, amount):
			return "not_enough_coins"
	else:
		if SimTowns.stock(town, good) < -amount:
			return "not_enough_goods"
		if int((town.trader["demand"] as Dictionary).get(good, 0)) < -amount:
			return "trader_sold_out"
	return ""


## Buys (amount > 0) or sells (amount < 0). Returns coins moved (+ received).
static func trade(w: World, town: Town, good: String, amount: int) -> int:
	if not trade_check(w, town, good, amount).is_empty():
		return 0
	reconcile(w)
	var coins := trade_quote(town, good, amount)
	if amount > 0:
		town.trader["stock"][good] = int(town.trader["stock"][good]) - amount
		SimTowns.add_stock(town, good, amount, "trader")
		town.treasury -= coins
		_external(w, town, "trader_out", coins)
		town.stats["bought_" + good] = int(town.stats.get("bought_" + good, 0)) + amount
		return -coins
	town.trader["demand"][good] = int(town.trader["demand"][good]) + amount
	SimTowns.take_stock(town, good, -amount, "trader")
	town.treasury += coins
	_external(w, town, "trader_in", coins)
	town.stats["sold_" + good] = int(town.stats.get("sold_" + good, 0)) - amount
	return coins


## What open sites still need beyond the stock, per good.
static func site_shortfall(w: World, town: Town) -> Dictionary:
	var need := {}
	for sid in SimTowns.index(w, town.id)["sites"]:
		var s: Structure = w.structures[sid]
		var cost := SimConstruction.cost_of(s)
		for g in cost:
			need[g] = int(need.get(g, 0)) + maxi(0, int(cost[g]) - int(s.delivered.get(g, 0)))
	var out := {}
	for g in need:
		var short := int(need[g]) - SimTowns.stock(town, str(g))
		if short > 0:
			out[g] = short
	return out


static func food_need_per_day(w: World, town: Town) -> float:
	return SimTowns.daily_food_need(w, town) * SimDifficulty.mult(w, "food")


## Automatic trading policy: sell surplus first, then buy what sites lack
## within a share of the treasury. Food is bought by hand (`trade`).
static func auto_trade(w: World, town: Town) -> void:
	var per_day := maxf(1.0, food_need_per_day(w, town))
	var food_keep := int(per_day * SimEconData.f("economy.trader.food_surplus_days", 8.0))
	var sell := {"food": SimTowns.stock(town, "food") - food_keep}
	var surplus := SimEconData.d("economy.trader.surplus")
	for g in surplus:
		sell[g] = SimTowns.stock(town, str(g)) - int(surplus[g])
	for g in GOODS:
		var n := mini(int(sell.get(g, 0)), int((town.trader["demand"] as Dictionary).get(g, 0)))
		if n > 0:
			trade(w, town, g, -n)
	# (two days of upkeep stay in the treasury: closed services lose their coverage)
	var reserve := SimCoins.upkeep_per_day(w, town) * SimEconData.i("economy.trader.upkeep_reserve_days", 2)
	var budget := int(float(maxi(0, town.treasury - reserve)) * SimEconData.f("economy.trader.budget_share", 0.5))
	var wants := site_shortfall(w, town)
	if market_on(w, town):
		var keep := SimEconData.i("economy.market.goods_keep", 8) - SimTowns.stock(town, "goods")
		if keep > 0:
			wants["goods"] = int(wants.get("goods", 0)) + keep
	for g in GOODS:
		var n := mini(int(wants.get(g, 0)), int((town.trader["stock"] as Dictionary).get(g, 0)))
		while n > 0 and trade_quote(town, g, n) > budget:
			n -= 1
		if n > 0:
			budget += trade(w, town, g, n)


# --- Tools and production bonuses ---------------------------------------------

## Stock of `good` a workshop may use as a recipe input: what open sites
## still need and `production.input_reserve` stay (simulation.md §4).
## Chain intermediates (clay, ore, ...) have no reserve. Cached per hour.
static func input_free(w: World, town: Town, good: String, recipe := "") -> int:
	var have := SimTowns.stock(town, good)
	if SimCatalog.is_chain_good(good):
		# A chain input saved for the recipe that needs it most (ore for steel).
		var pr: Dictionary = (SimCatalog.bal("production.chain_priority", {}) as Dictionary).get(good, {})
		if pr.is_empty() or recipe == str(pr.get("recipe", "")) or not _staffed_kind(w, town, str(pr.get("building", ""))):
			return have
		return have - int(pr.get("keep", 0))
	var key := "input_hold_%d" % town.id
	var cached: Array = w.cache.get(key, [])
	var hour := w.tick / World.TICKS_PER_HOUR
	var hold: Dictionary
	if not cached.is_empty() and int(cached[0]) == hour:
		hold = cached[1]
	else:
		hold = (SimCatalog.bal("production.input_reserve", {}) as Dictionary).duplicate()
		for sid in SimTowns.index(w, town.id)["sites"]:
			var s: Structure = w.structures[sid]
			var cost := SimConstruction.cost_of(s)
			for g in cost:
				hold[g] = int(hold.get(g, 0)) + maxi(0, int(cost[g]) - int(s.delivered.get(g, 0)))
			# A landmark holds its later phases too (saving up for it).
			for i in range(s.phase + 1, SimConstruction.phases(s).size()):
				var later := SimConstruction.phase_cost(w, s, i)
				for g in later:
					hold[g] = int(hold.get(g, 0)) + int(later[g])
		w.cache[key] = [hour, hold]
	return have - int(hold.get(good, 0))


## True when a building of `type` in the town has staff (cached per hour).
static func _staffed_kind(w: World, town: Town, type: String) -> bool:
	var key := "staffed_%s_%d" % [type, town.id]
	var cached: Array = w.cache.get(key, [])
	var hour := w.tick / World.TICKS_PER_HOUR
	if not cached.is_empty() and int(cached[0]) == hour:
		return bool(cached[1])
	var on := false
	var tenants := SimTenants.sim_staffing(w, town)
	for sid in SimTowns.index(w, town.id)["workplaces"]:
		var s: Structure = w.structures[sid]
		if s.type == type and (SimTowns.workers_of(w, sid) > 0 or int(tenants.get(sid, 0)) > 0):
			on = true
			break
	w.cache[key] = [hour, on]
	return on


## Tools in the stock that open sites don't still need.
static func spare_tools(w: World, town: Town) -> int:
	var need := 0
	for sid in SimTowns.index(w, town.id)["sites"]:
		var s: Structure = w.structures[sid]
		need += maxi(0, int(SimConstruction.cost_of(s).get("tools", 0)) - int(s.delivered.get("tools", 0)))
	return SimTowns.stock(town, "tools") - need


## Hourly: workers (by id) take the spare tools of the stock; a tool in use
## stays in the stock until it wears out.
static func hand_out_tools(w: World, town: Town) -> void:
	var spare := spare_tools(w, town)
	for pid in SimTowns.residents(w, town.id):
		var p: Person = w.people[pid]
		p.has_tool = spare > 0 and is_worker(p)
		if p.has_tool:
			spare -= 1


## Tool wear of one worker-step; a whole worn tool leaves the stock.
static func _wear(town: Town, amount: float) -> void:
	var acc := float(town.econ.get("tool_wear", 0.0)) + amount
	while acc >= 1.0:
		acc -= 1.0
		if SimTowns.take_stock(town, "tools", 1, "wear") > 0:
			town.stats["tools_worn"] = int(town.stats.get("tools_worn", 0)) + 1
	town.econ["tool_wear"] = acc


## Base output per worker-hour of a workplace for this person (SIM's formula).
static func base_rate(w: World, p: Person, s: Structure, good: String) -> float:
	var rate := SimCatalog.balf("production.%s.per_worker_hour" % SimPeople.production_key(SimCatalog.building(s.type)), 0.5)
	if good == "food":
		var fw := SimCatalog.balf("production.food.fertility_weight", 0.6)
		rate *= (1.0 - fw) + fw * SimPeople.field_fertility(w, s) * 2.0
	if p.stage == Person.Stage.TEEN or p.stage == Person.Stage.ELDER:
		rate *= 0.5
	return rate


## Extra output share of a workplace (tool, blessing, bakery), excluding tools.
static func site_bonus(w: World, town: Town, s: Structure, good: String) -> float:
	var m := 0.0
	if good == "food":
		if s.blessed_until > w.tick:
			m += SimEconData.f("economy.bonus.blessing", 0.5)
		if _bakery_staffed(w, town) and SimCoverage.covered(w, town.id, "bakery", s.tile + s.footprint / 2):
			m += SimEconData.f("economy.bonus.bakery", 0.5) + SimProgress.effect(w, town, "bakery")
	# Resource sites: fertile soil, river power (economy.md §6b.1).
	m += SimDeposits.bonus(w, s)
	return m


static func _bakery_staffed(w: World, town: Town) -> bool:
	var key := "bakery_%d" % town.id
	var cached: Array = w.cache.get(key, [])
	if not cached.is_empty() and int(cached[0]) == w.tick / World.TICKS_PER_HOUR:
		return bool(cached[1])
	var on := false
	for sid in SimTowns.index(w, town.id)["workplaces"]:
		var s: Structure = w.structures[sid]
		if s.type == "mill_bakery" and SimTowns.workers_of(w, sid) + int(SimTenants.sim_staffing(w, town).get(sid, 0)) > 0:
			on = true
			break
	w.cache[key] = [w.tick / World.TICKS_PER_HOUR, on]
	return on


## Every 10 ticks: bonus output for people in a work step, tool wear,
## faster building with tools.
static func fine(w: World) -> void:
	var hours := float(SimEcon.FINE) / float(World.TICKS_PER_HOUR)
	var wear := SimEconData.f("economy.tools.wear_per_hour", 2.5) / 100.0 * hours
	for tid in World.sorted_ids(w.towns):
		var town: Town = w.towns[tid]
		var tool_bonus := SimEconData.f("economy.tools.bonus", 0.25) + SimProgress.effect(w, town, "tool_bonus")
		for pid in SimTowns.residents(w, tid):
			var p: Person = w.people[pid]
			if p.steps.is_empty():
				continue
			var st: Dictionary = p.steps[0]
			if str(st.get("k", "")) != "act" or not st.has("go") or p.timer <= 0:
				continue
			var fx := str(st.get("fx", ""))
			if fx == "work":
				var s: Structure = w.structures.get(int(st.get("id", 0)))
				if s == null or s.state != Structure.State.DONE:
					continue
				var good := str(SimCatalog.building(s.type).get("produces", ""))
				if good.is_empty() or SimCoins.structure_paused(w, s):
					continue
				var m := site_bonus(w, town, s, good)
				if p.has_tool:
					m += tool_bonus
					_wear(town, wear)
				if m > 0.0:
					s.work_accum += base_rate(w, p, s, good) * m * hours
			elif fx == "build" and p.has_tool:
				var site: Structure = w.structures.get(int(st.get("id", 0)))
				if site == null or site.state == Structure.State.DONE:
					continue
				_wear(town, wear)
				if site.progress < SimConstruction.work_cap(w, site) - SimConstruction.EPS:
					var rate := SimCatalog.balf("construction.builder_rate", 1.0) if p.profession == "builder" \
						else SimCatalog.balf("construction.helper_rate", 0.5)
					SimConstruction.add_work(w, site, rate * tool_bonus * hours)


# --- Hourly and daily -------------------------------------------------------------

static func hourly(w: World, town: Town, hour: int) -> void:
	reconcile(w)
	SimFlows.roll(w, town)
	# SIM set food_days this tick (hourly stats); scale by the difficulty.
	town.food_days = town.food_days / maxf(0.1, SimDifficulty.mult(w, "food"))
	hand_out_tools(w, town)
	if market_on(w, town) and not bool(town.econ.get("market_seen", false)):
		town.econ["market_seen"] = true
		town.stats["market_open"] = 1
		SimEcon.event(w, "market_open", town.id, "%s opened its market: wages, rent and shopping begin" % town.name)
	market_hour(w, town)
	if trader_present(w, town) == false and not town.trader.is_empty():
		town.trader = {}
	var interval := maxi(1, SimEconData.i("economy.trader.interval_days", 2))
	if hour == SimEconData.i("economy.trader.arrive_hour", 10) and (w.day() + town.id) % interval == 0 \
			and town.population > 0 and town.trader.is_empty():
		_trader_arrives(w, town)
	if hour == 18:
		payday(w, town)
	scavenge(w, town, hour)
	update_alerts(w, town)
	_money(w)["expected"] = money_total(w)


## 06:00: food eaten scaled by the difficulty (Hard takes more from the
## stock, Gentle gives some back), with a fractional carry.
static func daily(w: World, town: Town) -> void:
	var meals := int(town.stats.get("meals", 0))
	var delta := meals - int(town.econ.get("meals_seen", meals))
	town.econ["meals_seen"] = meals
	var extra := float(delta * SimCatalog.bali("meal.food", 1)) * (SimDifficulty.mult(w, "food") - 1.0) \
		+ float(town.econ.get("food_carry", 0.0))
	var n := int(extra)
	town.econ["food_carry"] = extra - float(n)
	if n > 0:
		var got := SimTowns.take_stock(town, "food", n, "households")
		town.stats["food_spoiled"] = int(town.stats.get("food_spoiled", 0)) + got
	elif n < 0:
		SimTowns.add_stock(town, "food", -n, "households")
		town.stats["food_saved"] = int(town.stats.get("food_saved", 0)) - n
	# Nobody-hungry streak for goals.
	var hungry := false
	for pid in SimTowns.residents(w, town.id):
		if float((w.people[pid] as Person).needs.get("hunger", 100.0)) < 20.0:
			hungry = true
			break
	town.stats["fed_days"] = 0 if hungry else int(town.stats.get("fed_days", 0)) + 1


## A way out of a material deadlock: when a site has waited a whole day for
## wood (stone) that the town has none of and no woodcutter (quarry) to
## make, builders and idle adults gather deadwood (fieldstones) by hand
## during work hours, slowly and only up to a small stock.
static func scavenge(w: World, town: Town, hour: int) -> void:
	var short := site_shortfall(w, town)
	for pair: Array in [["wood", "woodcutter"], ["stone", "quarry"]]:
		var g := str(pair[0])
		var key := "stuck_" + g
		if int(short.get(g, 0)) <= 0 or SimTowns.stock(town, g) > 0 or _has_done(w, town, str(pair[1])):
			town.econ.erase(key)
			continue
		if not town.econ.has(key):
			town.econ[key] = w.tick
		if w.tick - int(town.econ[key]) < SimEconData.i("economy.scavenge.wait_hours", 24) * World.TICKS_PER_HOUR:
			continue
		if hour < SimEconData.i("economy.scavenge.start_hour", 7) or hour >= SimEconData.i("economy.scavenge.end_hour", 18):
			continue
		var hands := 0
		for pid in SimTowns.residents(w, town.id):
			var p: Person = w.people[pid]
			if p.stage == Person.Stage.ADULT and p.workplace_id == 0 and not p.leaving:
				hands += 1
		var acc := float(town.econ.get("scavenge_" + g, 0.0)) + float(hands) * SimEconData.f("economy.scavenge." + g, 0.5)
		var n := int(acc)
		town.econ["scavenge_" + g] = acc - float(n)
		if n > 0:
			SimTowns.add_stock(town, g, n, "gathered")
			town.stats["gathered_" + g] = int(town.stats.get("gathered_" + g, 0)) + n
			town.econ[key] = w.tick - World.TICKS_PER_DAY   # keep gathering while stuck


# --- Housing helpers ----------------------------------------------------------------

## Free beds in finished homes (beds minus housed people).
static func free_beds(w: World, town: Town) -> int:
	var beds := 0
	var homes: Array = SimTowns.index(w, town.id)["homes"]
	for sid in homes:
		beds += SimHomes.beds(w.structures[sid])
	var housed := 0
	for hh in households_of(w, town.id):
		if hh.home_id != 0:
			housed += SimTowns.members(w, hh).size()
	return maxi(0, beds - housed)


static func open_jobs(w: World, town: Town) -> int:
	var n := 0
	for sid in SimTowns.index(w, town.id)["workplaces"]:
		n += maxi(0, SimCatalog.job_slots(SimCatalog.building((w.structures[sid] as Structure).type)) - SimTowns.workers_of(w, sid))
	return n


# --- Alerts -------------------------------------------------------------------------

## Readable shortage chains (economy.md §5), most severe first.
static func update_alerts(w: World, town: Town) -> void:
	var out: Array[Dictionary] = []
	if town.population <= 0:
		town.alerts = out
		return
	var idx := SimTowns.index(w, town.id)
	var fd := town.food_days
	var warn := SimEconData.f("economy.alerts.food_warn_days", 3.0)
	var idle := 0
	for pid in SimTowns.residents(w, town.id):
		var p: Person = w.people[pid]
		if p.stage == Person.Stage.ADULT and p.workplace_id == 0 and p.profession != "builder" and p.profession != "hauler":
			idle += 1
	var beds := free_beds(w, town)
	# Food.
	if fd < warn:
		var causes: Array[String] = []
		var fields := 0
		var slots := 0
		var farmers := 0
		var poor := 0
		var planned := 0
		for sid in idx["all"]:
			var s: Structure = w.structures[sid]
			if s.type != "farm_field":
				continue
			if s.state != Structure.State.DONE:
				planned += 1
				continue
			fields += 1
			slots += SimCatalog.job_slots(SimCatalog.building(s.type))
			farmers += SimTowns.workers_of(w, sid)
			if SimPeople.field_fertility(w, s) < 0.4:
				poor += 1
		var fix := "Assign farmers"
		if fields == 0:
			causes.append("no farm field" + (" finished yet" if planned > 0 else ""))
			fix = "Build a farm field"
		elif farmers < slots:
			causes.append("%d of %d farm slots empty" % [slots - farmers, slots])
			if idle == 0:
				causes.append("nobody free to hire")
		elif float(fields * 2) * 10.0 < food_need_per_day(w, town) * 0.8:
			causes.append("%d fields can't feed %d people" % [fields, town.population])
			fix = "Build another farm field"
		if poor > 0:
			causes.append("poor soil on %d field%s" % [poor, "s" if poor > 1 else ""])
		if (farmers < slots or idle == 0) and beds == 0:
			causes.append("no free home for new settlers")
		if SimDifficulty.mult(w, "food") > 1.0:
			causes.append("people eat more on %s" % SimDifficulty.display_name(w))
		var text := "Food for %.1f days" % fd
		if not causes.is_empty():
			text += ": " + "; ".join(causes)
		out.append({"id": "food", "level": "danger" if fd < SimEconData.f("economy.alerts.food_danger_days", 1.5) else "warn",
			"text": text, "causes": causes, "fix": fix})
	# Homeless.
	if town.homeless > 0:
		var causes: Array[String] = []
		var home_sites := 0
		for sid in idx["sites"]:
			var s: Structure = w.structures[sid]
			if SimCatalog.is_home(SimCatalog.building(s.type)):
				home_sites += 1
				var st := SimConstruction.status_text(w, s)
				if st.begins_with("Waiting"):
					causes.append("%s: %s" % [str(SimCatalog.building(s.type).get("name", s.type)).to_lower(), st.to_lower()])
		if home_sites == 0:
			causes.append("no home planned")
		elif causes.is_empty():
			causes.append("%d home%s being built" % [home_sites, "s" if home_sites > 1 else ""])
		out.append({"id": "homeless", "level": "warn", "text": "%d %s without a home: %s" % [town.homeless,
			"person" if town.homeless == 1 else "people", "; ".join(causes)], "causes": causes, "fix": "Build a cottage"})
	# Materials.
	var short := {}
	for sid in idx["sites"]:
		var s: Structure = w.structures[sid]
		if s.progress >= SimConstruction.material_fraction(s) - SimConstruction.EPS:
			var cost := SimConstruction.cost_of(s)
			for g in cost:
				var miss := int(cost[g]) - int(s.delivered.get(g, 0)) - int(s.incoming.get(g, 0))
				if miss > 0:
					short[g] = int(short.get(g, 0)) + miss
	var lacking: Array[String] = []
	var causes_m: Array[String] = []
	for g in GOODS:
		var need := int(short.get(g, 0)) - SimTowns.stock(town, g)
		if need > 0:
			lacking.append("%d %s" % [need, g])
			var maker := maker_of(g)
			if not maker.is_empty() and not _has_done(w, town, maker):
				causes_m.append("no %s" % str(SimCatalog.building(maker).get("name", maker)).to_lower()
					+ (" (after a day people gather some by hand)" if g == "wood" or g == "stone" else ""))
	if not lacking.is_empty():
		if trader_present(w, town):
			causes_m.append("a trader is in town")
		out.append({"id": "materials", "level": "warn", "text": "Building stalls: waiting for %s%s" % [", ".join(lacking),
			("; " + "; ".join(causes_m)) if not causes_m.is_empty() else ""], "causes": causes_m, "fix": "Produce or buy materials"})
	# Tools.
	var no_tool := 0
	for pid in SimTowns.residents(w, town.id):
		var p: Person = w.people[pid]
		if is_worker(p) and not p.has_tool:
			no_tool += 1
	if no_tool > 0 and SimTowns.stock(town, "tools") <= 0:
		var why := "build a workshop" if not _has_done(w, town, "workshop") else "the workshop needs wood and craftsmen"
		out.append({"id": "tools", "level": "info", "text": "%d worker%s without tools (%d%% slower): %s" % [no_tool,
			"s" if no_tool > 1 else "", int(SimEconData.f("economy.tools.bonus", 0.25) * 100.0 / 1.25), why],
			"causes": [why], "fix": "Make tools"})
	# Water.
	if town.population >= 8:
		var share := SimCoverage.homes_share(w, town.id, "water")
		if share.y > 0 and share.x < share.y:
			out.append({"id": "water", "level": "warn", "text": "%d of %d homes without water: build a well nearby" % [share.y - share.x, share.y],
				"causes": ["no well within reach"], "fix": "Build a well"})
	# Wages.
	var unpaid := int(town.econ.get("unpaid", 0))
	if unpaid > 0:
		out.append({"id": "wages", "level": "warn", "text": "Treasury empty: %d worker%s unpaid; sell surplus to traders or raise taxes" % [unpaid,
			"s" if unpaid > 1 else ""], "causes": ["empty treasury"], "fix": "Sell goods"})
	# Upkeep (economy.md §3a).
	if SimCoins.paused(w, town):
		out.append({"id": "upkeep", "level": "danger", "text": "Treasury can't pay the upkeep (%d coins a day): schools, healers and workshops are closed" % int(town.econ.get("upkeep_due", 0)),
			"causes": ["empty treasury"], "fix": "Sell goods or raise taxes"})
	# A finished landmark waits for its bonus.
	var pending := SimProgress.pending_choices(w, town)
	if not pending.is_empty():
		out.append({"id": "landmark", "level": "info", "text": "Choose the lasting bonus of the %s" % str(SimCatalog.building(pending[0]).get("name", pending[0])),
			"causes": [], "fix": "Choose a bonus"})
	# Tenants moving out (simulation.md §16b).
	var unhappy: Structure = null
	for sid in SimTenants.dense_homes(w, town.id):
		var s: Structure = w.structures[sid]
		if s.tenants > 0 and s.tenant_mood < SimTenants.tv("move_out_mood", 35.0) and (unhappy == null or s.tenant_mood < unhappy.tenant_mood):
			unhappy = s
	if unhappy != null:
		var worst: Array[String] = []
		for e in SimTenants.mood_terms(w, unhappy):
			if float(e["value"]) < 0.0 and worst.size() < 3:
				worst.append(str(e["label"]).to_lower())
		out.append({"id": "tenants", "level": "warn", "text": "Tenants are leaving: %s" % ", ".join(worst), "causes": worst,
			"fix": "Bring services, goods and jobs to their homes"})
	# Mood.
	var happy := float(town.stats.get("happiness", 60.0))
	if happy < 40.0:
		var low := _lowest_needs(w, town)
		out.append({"id": "mood", "level": "danger" if happy < 25.0 else "warn", "text": "Mood is low (%d): %s" % [roundi(happy), ", ".join(low)],
			"causes": low, "fix": "Fix the largest needs"})
	# Faith.
	if w.day() >= 1 and town.faith_per_day < 1.0:
		var why_f := "no shrine" if (idx["shrines"] as Array).is_empty() else "nobody prayed today"
		out.append({"id": "faith", "level": "info", "text": "Faith income is low: %s" % why_f, "causes": [why_f], "fix": "Build a shrine"})
	var order := {"danger": 0, "warn": 1, "info": 2}
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(order[a["level"]]) < int(order[b["level"]]))
	if out.size() > SimEconData.i("economy.alerts.max", 6):
		out.resize(SimEconData.i("economy.alerts.max", 6))
	town.alerts = out


## The first catalog building that produces `good` ("" = none).
static func maker_of(good: String) -> String:
	for id in SimCatalog.building_ids():
		var b := SimCatalog.building(id)
		if str(b.get("produces", "")) == good and not SimCatalog.is_coming_later(b):
			return id
	return ""


static func _has_done(w: World, town: Town, type: String) -> bool:
	for sid in SimTowns.index(w, town.id)["all"]:
		var s: Structure = w.structures[sid]
		if s.type == type and s.state == Structure.State.DONE:
			return true
	return false


## The two weakest average needs as words ("hunger", "no home").
static func _lowest_needs(w: World, town: Town) -> Array[String]:
	var sums := {}
	var n := 0
	for pid in SimTowns.residents(w, town.id):
		var p: Person = w.people[pid]
		n += 1
		for k in p.needs:
			sums[k] = float(sums.get(k, 0.0)) + float(p.needs[k])
	var keys: Array = sums.keys()
	keys.sort_custom(func(a: String, b: String) -> bool:
		return float(sums[a]) < float(sums[b]) if not is_equal_approx(float(sums[a]), float(sums[b])) else a < b)
	var out: Array[String] = []
	for k in keys.slice(0, 2):
		out.append(str(k))
	if town.homeless > 0:
		out.append("no home")
	return out
