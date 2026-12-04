extends TestCase
## Several towns and rival gods (economy.md §6, faith_and_goals.md §7):
## routes, caravans, prices, founding, migration, congregations, builder
## restriction, standings and win conditions.

const AREAS := ["sim", "econ"]


func _rivals(seed_value: int = 31) -> World:
	var w := SimSetup.start_new_world(384, seed_value, "rivals", [1, 2], "wagon")
	Sim.step(w)
	return w


func _towns(w: World) -> Array[Town]:
	var out: Array[Town] = []
	for tid in World.sorted_ids(w.towns):
		out.append(w.towns[tid])
	return out


func test_trade_between_two_towns() -> void:
	var w := _rivals(36)
	var ts := _towns(w)
	assert_eq(ts.size(), 2, "two towns")
	var a := ts[0]
	var b := ts[1]
	var r := SimTrade.route(w, a, b)
	assert_true(bool(r["ok"]), "the old trails connect the towns")
	assert_true(int(r["length"]) > 10 and (r["path"] as PackedVector2Array).size() >= 2, "a route with a path")
	# Just past the daily 09:00 dispatch, so only this caravan is on the road
	# until it arrives (new worlds begin at 07:00).
	Sim.run(w, posmod(9 * World.TICKS_PER_HOUR + 1 - w.tick, World.TICKS_PER_DAY))
	while not w.caravans.is_empty():
		Sim.step(w)
	a.ledger.erase("trade_in")
	b.ledger.erase("trade_out")
	a.stock["wood"] = 400
	b.stock["wood"] = 0
	b.treasury = 300
	assert_true(SimTrade.price(w, b, "wood") > SimTrade.price(w, a, "wood"), "scarce wood is dear")
	var total := SimEconomy.money_total(w)
	var wood_total := SimTowns.stock(a, "wood") + SimTowns.stock(b, "wood")
	SimTrade.dispatch(w)
	assert_eq(w.caravans.size(), 1, "a caravan set out")
	var c: Dictionary = w.caravans[0]
	assert_eq(int(c["from"]), a.id, "from the town with plenty")
	assert_eq(str(c["good"]), "wood", "carrying wood")
	assert_true(int(c["coins"]) > 0 and b.treasury == 300 - int(c["coins"]), "the buyer paid up front")
	assert_eq(SimEconomy.money_total(w), total, "coins travel with the caravan")
	var mid := SimTrade.caravan_pos(w, c)
	assert_true(mid.x >= 0.0 and mid.y >= 0.0, "caravan has a position")
	while not w.caravans.is_empty():
		Sim.step(w)
	assert_true(SimTowns.stock(b, "wood") >= int(c["amount"]), "wood arrived")
	assert_eq(int(a.ledger.get("trade_in", 0)), int(c["coins"]), "seller paid")
	assert_eq(int(b.ledger.get("trade_out", 0)), int(c["coins"]), "buyer booked")
	assert_eq(SimEconomy.money_total(w), SimEconomy.money_expected(w), "books balance")
	# A closed border stops trade.
	b.stock["wood"] = 0
	b.policies["trade_open"] = false
	SimTrade.dispatch(w)
	assert_true(w.caravans.is_empty(), "closed border, no caravan")
	assert_eq(str(SimCommands.validate(w, 1, {"type": "set_policy", "town": b.id, "policy": "trade_open", "value": true})["code"]),
		"not_your_town", "only the town's god sets its policy")
	assert_true(bool(SimCommands.execute(w, 2, {"type": "set_policy", "town": b.id, "policy": "trade_open", "value": true})["ok"]), "reopened")
	assert_eq(str(SimCommands.validate(w, 2, {"type": "set_policy", "town": b.id, "policy": "tax", "value": "extreme"})["code"]), "bad_value", "bad tax")
	assert_eq(str(SimCommands.validate(w, 2, {"type": "set_policy", "town": b.id, "policy": "curfew", "value": 1})["code"]), "bad_policy", "bad policy")


func after_each() -> void:
	SimEconData._cache.erase("economy.found.daughter_towns")


## 0.3.0 playtest: "daughter towns can go". One settlement per player.
func test_daughter_towns_are_off() -> void:
	var w := SimSetup.start_new_world(192, 33, "solo", [1], "wagon")
	var town: Town = _towns(w)[0]
	town.tier = Town.Tier.VILLAGE
	var r := SimCommands.validate(w, 1, {"type": "send_founders", "town": town.id, "site": 1, "households": [], "cart": {"wood": 40, "food": 40}})
	assert_eq(str(r.get("code", "")), "one_settlement", "refused: %s" % r)
	assert_false(SimTrade.daughter_towns(), "switched off in economy.json")


func test_send_founders_founds_a_town() -> void:
	SimEconData._cache["economy.found.daughter_towns"] = true   # the switched-off mechanics stay tested
	var w := SimSetup.start_new_world(384, 33, "solo", [1], "big_valley")
	Sim.step(w)
	var town: Town = _towns(w)[0]
	var hh: Household = SimEconomy.households_of(w, town.id)[0]
	var site := -1
	for k in w.town_sites.size():
		if Vector2(w.town_sites[k]["tile"] - town.center).length() > 40.0:
			site = k
			break
	assert_true(site >= 0, "a free site")
	var cmd := {"type": "send_founders", "town": town.id, "site": site, "households": [hh.id], "cart": {"wood": 40, "food": 40, "stone": 10}}
	assert_eq(str(SimCommands.validate(w, 1, cmd)["code"]), "tier_too_low", "needs a hamlet")
	town.tier = Town.Tier.HAMLET
	var small := cmd.duplicate(true)
	small["cart"] = {"wood": 5}
	assert_eq(str(SimCommands.validate(w, 1, small)["code"]), "cart_too_small", "a cart of materials")
	var all: Array = []
	for h in SimEconomy.households_of(w, town.id):
		all.append(h.id)
	var everyone := cmd.duplicate(true)
	everyone["households"] = all
	assert_eq(str(SimCommands.validate(w, 1, everyone)["code"]), "no_households", "someone must stay")
	var taken := cmd.duplicate(true)
	taken["site"] = town.site_id
	assert_eq(str(SimCommands.validate(w, 1, taken)["code"]), "site_taken", "site taken")
	var wood0 := SimTowns.stock(town, "wood")
	var members := SimTowns.members(w, hh).size()
	var res := SimCommands.execute(w, 1, cmd)
	assert_true(bool(res["ok"]), "founded: %s" % res)
	var nt: Town = w.towns[int(res["id"])]
	assert_eq(nt.founder_player, 1, "same god")
	assert_eq(hh.town_id, nt.id, "the household moved")
	assert_eq(nt.population, members, "its people live there")
	assert_eq(SimTowns.stock(nt, "wood"), 40, "the cart arrived")
	assert_eq(SimTowns.stock(town, "wood"), wood0 - 40, "and left the old stock")
	var has_store := false
	for sid in SimTowns.index(w, nt.id)["storages"]:
		has_store = true
	assert_true(has_store, "a stockpile stands")
	Sim.run(w, 600)
	for p in SimTowns.members(w, hh):
		assert_true(Vector2(p.pos - Vector2(nt.center)).length() < float(nt.radius) + 6.0, "%s lives in the new town" % p.first_name)
	assert_eq(SimEconomy.money_total(w), SimEconomy.money_expected(w), "books balance")


func test_migration_prefers_a_better_town() -> void:
	var w := _rivals(37)
	var ts := _towns(w)
	var a := ts[0]
	var b := ts[1]
	for k in 4:
		SimSetup.place_done(w, b, "cottage", b.center, b.radius)
	b.stock["food"] = 500
	SimTowns.hourly(w, a)
	SimTowns.hourly(w, b)
	assert_true(SimHooks.town_desirability(w, b) > SimHooks.town_desirability(w, a), "b is more desirable")
	var hh: Household = SimEconomy.households_of(w, a.id)[0]
	assert_eq(SimTrade.migration_target(w, a, hh), b.id, "a family would move to b")
	assert_eq(SimTrade.migration_target(w, b, SimEconomy.households_of(w, b.id)[0]), 0, "nobody leaves b for a")


func test_congregations_and_builder_restriction() -> void:
	var w := _rivals(35)
	var a: Town = _towns(w)[0]
	var people := SimTowns.residents(w, a.id)
	var p: Person = w.people[people[0]]
	assert_eq(SimFaith.congregation(w, p), a.founder_player, "follows the town's god")
	assert_true(SimFaith.devotion(p, 2) < SimFaith.devotion(p, 1), "barely knows the rival")
	var spot := SimSetup.find_spot(w, a, "cottage", a.center, 20)
	var res := SimCommands.execute(w, 1, {"type": "place_blueprint", "building": "cottage", "tile": spot["tile"], "rotation": spot["rotation"], "town": a.id})
	var site: Structure = w.structures[int(res["id"])]
	assert_true(SimHooks.may_work_on(w, p, site), "a believer builds")
	p.devotion[1] = 5.0
	p.devotion[2] = 90.0
	assert_eq(SimFaith.congregation(w, p), 2, "converted")
	assert_false(SimHooks.may_work_on(w, p, site), "won't build the other god's blueprint")
	assert_true(SimConstruction.plan_task(w, a, p).is_empty(), "no construction task for the convert")
	var road := SimConstruction.create(w, a, "road_dirt", spot["tile"] + Vector2i(0, -3), 0, 1)
	assert_true(SimHooks.may_work_on(w, p, road), "roads are shared")
	var solo := SimSetup.start_new_world(192, 35, "solo", [1], "wagon")
	var sp: Person = solo.people[solo.person_ids()[0]]
	var ss := SimConstruction.create(solo, solo.towns[World.sorted_ids(solo.towns)[0]], "cottage", Vector2i(3, 3), 0, 2)
	assert_true(SimHooks.may_work_on(solo, sp, ss), "no restriction outside rival gods")
	# Poaching: a rival's miracle in another town.
	w.faith_pools[2] = 50.0
	var q: Person = w.people[people[1]]
	q.needs["health"] = 20.0
	var d2 := SimFaith.devotion(q, 2)
	assert_true(bool(SimCommands.execute(w, 2, {"type": "power_heal", "person": q.id})["ok"]), "rival heals across the border")
	assert_true(SimFaith.devotion(q, 2) >= d2 + 15.0, "won some devotion")


func test_standings_and_win_conditions() -> void:
	var w := _rivals(36)
	var ts := _towns(w)
	var table := SimRivals.standings(w)
	assert_eq(table.size(), 2, "two gods")
	var total := 0
	for row in table:
		total += int(row["devotees"])
		assert_true(row.has("faith") and row.has("best_tier") and row.has("share"), "row fields")
	assert_eq(total, w.people.size(), "every villager follows someone")
	assert_true(bool(SimCommands.execute(w, 1, {"type": "configure_world", "rivals_win": "tier"})["ok"]), "first to Town tier")
	assert_eq(str(SimCommands.validate(w, 1, {"type": "configure_world", "rivals_win": "chess"})["code"]), "bad_win", "unknown win")
	SimRivals.daily(w)
	assert_eq(int(w.rivals["winner"]), 0, "nobody yet")
	ts[1].tier = Town.Tier.TOWN
	SimRivals.daily(w)
	assert_eq(int(w.rivals["winner"]), ts[1].founder_player, "god 2 reached Town tier first")
	var w2 := _rivals(37)
	SimCommands.execute(w2, 1, {"type": "configure_world", "rivals_win": "devotees", "rivals_years": 1})
	var t2: Town = _towns(w2)[0]
	for pid in SimTowns.residents(w2, _towns(w2)[1].id):
		var p: Person = w2.people[pid]
		p.devotion[t2.founder_player] = 95.0
	SimRivals.daily(w2)
	assert_eq(int(w2.rivals["winner"]), 0, "not before the year is out")
	w2.tick = World.DAYS_PER_YEAR * World.TICKS_PER_DAY
	SimRivals.daily(w2)
	assert_eq(int(w2.rivals["winner"]), t2.founder_player, "most devotees after a year")
	assert_true(str(w2.rivals["reason"]).contains("devotees"), "reason text")


func test_unhappy_family_moves_to_a_better_town_instead_of_leaving() -> void:
	var w := _rivals(37)
	var ts := _towns(w)
	var a := ts[0]
	var b := ts[1]
	for k in 4:
		SimSetup.place_done(w, b, "cottage", b.center, b.radius)
	b.stock["food"] = 500
	SimTowns.hourly(w, a)
	SimTowns.hourly(w, b)
	var hh: Household = SimEconomy.households_of(w, a.id)[0]
	var n := SimTowns.members(w, hh).size()
	var pop_b := b.population
	SimMigration.depart(w, hh, ["test"])
	assert_eq(hh.town_id, b.id, "moved to the better town")
	for p in SimTowns.members(w, hh):
		assert_eq(p.town_id, b.id, "%s lives in %s" % [p.first_name, b.name])
		assert_false(p.leaving, "not walking out of the valley")
	assert_eq(b.population, pop_b + n, "b grew")
	assert_eq(SimEcon.events_since(w, 0, "moved_town").size(), 1, "an event tells the story")
	Sim.run(w, 200)
	assert_true(w.households.has(hh.id), "the household still exists")
	# Difficulty sets the emigration threshold used by the life simulation.
	w.difficulty = "hard"
	assert_eq(SimHooks.emigration_mood(w), 35.0, "hard")
	w.difficulty = "normal"
	assert_eq(SimHooks.emigration_mood(w), SimCatalog.balf("migration.emigration_mood"), "normal follows balance.json")


func test_friends_gossip_about_the_gods() -> void:
	var w := SimSetup.start_new_world(192, 38, "solo", [1], "wagon")
	Sim.step(w)
	var ids := w.person_ids()
	var a: Person = w.people[ids[0]]
	var b: Person = w.people[ids[1]]
	a.devotion[1] = 20.0
	b.devotion[1] = 90.0
	SimEcon.add_affection(w, a, b, 80.0)
	var before := SimFaith.devotion(a, 1)
	SimFaith._gossip(w, a, SimFaith.gods(w))
	assert_true(SimFaith.devotion(a, 1) > before, "a devout friend raises devotion (%.1f -> %.1f)" % [before, SimFaith.devotion(a, 1)])
