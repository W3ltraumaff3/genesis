extends TestCase
## Player trade (economy.md §6b.2): offers, gifts, contracts over days,
## caravans that carry goods and coins, conservation, validation of
## malicious client commands, determinism and saves.

const AREAS := ["sim", "econ", "coop"]

const GAME := "res://src/autoload/game.gd"
const SAVE := "res://src/autoload/save.gd"


## Co-op, own town per player: three towns on a Valley map (seed 36: towns
## 2 and 3 are 43 road tiles apart).
func _coop(mode: String = "coop") -> World:
	var w := SimSetup.start_new_world(192, 36, mode, [1, 2, 3], "wagon", "normal", true)
	Sim.step(w)
	return w


func _town_of(w: World, player: int) -> Town:
	return w.towns[int(w.player_homes[player])]


func _books(w: World, msg: String) -> void:
	assert_eq(SimEconomy.money_total(w), SimEconomy.money_expected(w), "books balance: " + msg)


func _run_until_caravans_arrive(w: World) -> void:
	var guard := 0
	while not w.caravans.is_empty() and guard < 3000:
		Sim.step(w)
		guard += 1


func test_offer_accept_moves_goods_by_caravan() -> void:
	var w := _coop()
	var a := _town_of(w, 2)
	var b := _town_of(w, 3)
	assert_true(SimTrade.connected(w, a, b), "the towns are linked by road")
	a.stock["wood"] = 100
	b.treasury = 200
	w.caravans.clear()
	var total := SimEconomy.money_total(w)
	var r := SimCommands.execute(w, 2, {"type": "offer_trade", "town": a.id, "to": b.id, "give": "wood", "give_amount": 40,
		"want": "coins", "want_amount": 30})
	assert_true(bool(r["ok"]), "offer made: %s" % r)
	assert_false(bool(r["shipped"]), "waits for the other god")
	assert_eq(w.deals.size(), 1, "one open offer")
	assert_eq(SimTowns.stock(a, "wood"), 100, "nothing reserved yet")
	assert_eq(str(SimCommands.validate(w, 2, {"type": "accept_trade", "offer": r["id"]})["code"]), "not_your_town",
		"the offering god cannot accept for the other town")
	var acc := SimCommands.execute(w, 3, {"type": "accept_trade", "offer": r["id"]})
	assert_true(bool(acc["ok"]), "accepted: %s" % acc)
	assert_true(w.deals.is_empty(), "offer closed")
	assert_eq(SimTowns.stock(a, "wood"), 60, "the wood left at once")
	assert_eq(b.treasury, 170, "the buyer paid at once")
	assert_eq(w.caravans.size(), 1, "one caravan on the road")
	var c: Dictionary = w.caravans[0]
	assert_eq(str(c["kind"]), "deal", "a deal caravan")
	assert_eq(int(c["pay_to"]), a.id, "coins go to the seller on arrival")
	assert_eq(SimEconomy.money_total(w), total, "coins on the road still count")
	_books(w, "on the road")
	var wood_b := SimTowns.stock(b, "wood")
	var coins_a := a.treasury
	_run_until_caravans_arrive(w)
	assert_true(SimTowns.stock(b, "wood") >= wood_b + 40 - 10, "the wood arrived (minus what builders took)")
	assert_true(a.treasury >= coins_a + 30 - 5, "the seller was paid")
	assert_eq(int(a.ledger.get("deal_earned", 0)), 30, "booked as earned")
	assert_eq(int(b.ledger.get("deal_paid", 0)), 30, "booked as paid")
	_books(w, "after arrival")
	assert_true(SimEvents.count(w, "trade_accepted", a.id) >= 1, "event for the seller")


func test_goods_for_goods_two_caravans_and_gifts() -> void:
	var w := _coop()
	var a := _town_of(w, 2)
	var b := _town_of(w, 3)
	w.caravans.clear()
	a.stock["stone"] = 50
	b.stock["tools"] = 20
	var r := SimCommands.execute(w, 2, {"type": "offer_trade", "town": a.id, "to": b.id, "give": "stone", "give_amount": 30,
		"want": "tools", "want_amount": 8})
	assert_true(bool(SimCommands.execute(w, 3, {"type": "accept_trade", "offer": r["id"]})["ok"]), "accepted")
	assert_eq(w.caravans.size(), 2, "a caravan each way")
	assert_eq(SimTowns.stock(a, "stone"), 20, "stone left A")
	assert_eq(SimTowns.stock(b, "tools"), 12, "tools left B")
	_run_until_caravans_arrive(w)
	assert_true(int(b.stats.get("imported_stone", 0)) >= 30 and int(a.stats.get("imported_tools", 0)) >= 8, "both arrived")
	# A gift needs no answer.
	a.stock["food"] = 80
	var g := SimCommands.execute(w, 2, {"type": "offer_trade", "town": a.id, "to": b.id, "give": "food", "give_amount": 25,
		"want_amount": 0})
	assert_true(bool(g["ok"]) and bool(g["shipped"]), "a gift leaves at once")
	assert_true(w.deals.is_empty(), "nothing to answer")
	# Coins as a gift.
	var coins := a.treasury
	var cg := SimCommands.execute(w, 2, {"type": "offer_trade", "town": a.id, "to": b.id, "give": "coins", "give_amount": 10,
		"want_amount": 0})
	assert_true(bool(cg["ok"]), "coin gift: %s" % cg)
	assert_eq(a.treasury, coins - 10, "coins left")
	var b_coins := b.treasury
	_run_until_caravans_arrive(w)
	assert_true(b.treasury >= b_coins + 10 - 20, "coins arrived (wages may have been paid meanwhile)")
	_books(w, "gifts")


func test_own_towns_ship_at_once_in_solo() -> void:
	# The same valley in solo, with the god's own second and third town at
	# the co-op players' sites: one god decides for both, an offer ships at once.
	var coop := _coop()
	var w := SimSetup.start_new_world(192, 36, "solo", [1], "wagon")
	var a := SimSetup.found_wagon_town(w, _town_of(coop, 2).site_id, "", 1)
	var b := SimSetup.found_wagon_town(w, _town_of(coop, 3).site_id, "", 1)
	Sim.step(w)
	assert_true(SimTrade.connected(w, a, b), "linked")
	a.stock["wood"] = 60
	b.treasury = 100
	var r := SimCommands.execute(w, 1, {"type": "offer_trade", "town": a.id, "to": b.id, "give": "wood", "give_amount": 20,
		"want": "coins", "want_amount": 5})
	assert_true(bool(r["ok"]) and bool(r["shipped"]), "shipped at once: %s" % r)
	assert_true(w.deals.is_empty(), "no offer waits")
	var k := SimCommands.execute(w, 1, {"type": "propose_contract", "town": a.id, "from": a.id, "to": b.id, "good": "wood",
		"amount": 5, "coins": 0, "every": 1})
	assert_true(bool(k["ok"]) and bool(k["active"]), "a contract between own towns is active at once")


func test_malicious_and_invalid_offers_are_refused() -> void:
	var w := _coop()
	var a := _town_of(w, 2)
	var b := _town_of(w, 3)
	var c := _town_of(w, 1)
	a.stock["wood"] = 50
	var before := SimCodec.state_hash(w)
	var base := {"type": "offer_trade", "town": a.id, "to": b.id, "give": "wood", "give_amount": 10, "want": "coins", "want_amount": 5}
	var cases := [
		[{"give": "gold"}, "bad_good"], [{"give": "clay"}, "bad_good"], [{"want": "iron"}, "bad_good"],
		[{"give": "coins", "want": "coins"}, "bad_good"], [{"give_amount": -5}, "bad_amount"], [{"give_amount": 0}, "bad_amount"],
		[{"give_amount": 1000000}, "bad_amount"], [{"want_amount": -1}, "bad_amount"], [{"give_amount": "lots"}, "bad_amount"],
		[{"give_amount": [1, 2]}, "bad_amount"], [{"to": a.id}, "same_town"], [{"to": 999999}, "no_town"],
		[{"town": "x"}, "no_town"], [{"give_amount": 51}, "not_enough_goods"], [{"give": "coins", "give_amount": 99999, "want": "wood"}, "bad_amount"],
		[{"give": "coins", "give_amount": 9999, "want": "wood"}, "not_enough_coins"],
	]
	for k in cases:
		var cmd := base.duplicate()
		cmd.merge(k[0], true)
		var res := SimCommands.validate(w, 2, cmd)
		assert_eq(str(res["code"]), str(k[1]), "refused %s" % [k[0]])
		assert_false(str(res["reason"]).is_empty(), "with a reason")
	assert_eq(str(SimCommands.validate(w, 3, base)["code"]), "not_your_town", "nobody offers from another god's town")
	assert_eq(str(SimCommands.validate(w, 1, base)["code"]), "not_your_town", "not even the host's god")
	assert_true(bool(SimCommands.validate(w, 0, base)["ok"]), "the world may")
	# Garbage never crashes and never changes the world.
	var r := RandomNumberGenerator.new()
	r.seed = 5
	var values: Array = [null, "", "wood", "coins", -1, 0, 1, a.id, b.id, c.id, 3.5, NAN, 1e30, true, [], {}, Vector2(1, 1)]
	var keys: Array = ["town", "to", "give", "give_amount", "want", "want_amount", "offer", "contract", "merge", "from", "good",
		"amount", "coins", "every", "deliveries", "structure", "enabled", "other", "name"]
	for i in 400:
		var cmd := {"type": SimCoop.TYPES[r.randi_range(0, SimCoop.TYPES.size() - 1)]}
		for k in keys:
			if r.randf() < 0.4:
				cmd[k] = values[r.randi_range(0, values.size() - 1)]
		var res := SimCommands.validate(w, 1 + r.randi_range(0, 3), cmd)
		assert_true(res.has("ok") and res.has("reason"), "always a result")
	assert_eq(SimCodec.state_hash(w), before, "validation never changes the world")
	for i in 200:
		var cmd := {"type": SimCoop.TYPES[r.randi_range(0, SimCoop.TYPES.size() - 1)]}
		for k in keys:
			if r.randf() < 0.4:
				cmd[k] = values[r.randi_range(0, values.size() - 1)]
		assert_true(SimCommands.execute(w, 1 + r.randi_range(0, 3), cmd).has("ok"), "execute always answers")
	Sim.run(w, 200)
	_books(w, "after fuzzing")
	assert_true(SimInvariants.check(w).is_empty(), "invariants hold: %s" % [SimInvariants.check(w)])


func test_answers_cancel_decline_and_unfunded_accept() -> void:
	var w := _coop()
	var a := _town_of(w, 2)
	var b := _town_of(w, 3)
	a.stock["stone"] = 40
	var r := SimCommands.execute(w, 2, {"type": "offer_trade", "town": a.id, "to": b.id, "give": "stone", "give_amount": 30,
		"want": "coins", "want_amount": 10})
	assert_eq(str(SimCommands.validate(w, 3, {"type": "cancel_trade", "offer": r["id"]})["code"]), "not_yours", "only the offerer cancels")
	assert_eq(str(SimCommands.validate(w, 2, {"type": "decline_trade", "offer": r["id"]})["code"]), "not_your_town",
		"only the receiver declines")
	# The offerer spends the stone meanwhile: the offer can't be accepted.
	a.stock["stone"] = 5
	assert_eq(str(SimCommands.validate(w, 3, {"type": "accept_trade", "offer": r["id"]})["code"]), "not_enough_goods", "unfunded")
	assert_true(bool(SimCommands.execute(w, 3, {"type": "decline_trade", "offer": r["id"]})["ok"]), "declined")
	assert_eq(str(SimCommands.validate(w, 3, {"type": "accept_trade", "offer": r["id"]})["code"]), "no_offer", "gone")
	a.stock["stone"] = 40
	var r2 := SimCommands.execute(w, 2, {"type": "offer_trade", "town": a.id, "to": b.id, "give": "stone", "give_amount": 10,
		"want": "coins", "want_amount": 1})
	assert_true(bool(SimCommands.execute(w, 2, {"type": "cancel_trade", "offer": r2["id"]})["ok"]), "cancelled")
	assert_true(w.deals.is_empty(), "no offers left")
	# Open offers expire after coop.offer_days.
	var r3 := SimCommands.execute(w, 2, {"type": "offer_trade", "town": a.id, "to": b.id, "give": "stone", "give_amount": 10,
		"want": "coins", "want_amount": 1})
	assert_true(bool(r3["ok"]), "offered")
	Sim.run(w, (int(SimEconData.get_value("economy.coop.offer_days", 3)) + 1) * World.TICKS_PER_DAY)
	assert_true(w.deals.is_empty(), "expired")
	assert_true(SimEvents.count(w, "trade_expired", a.id) >= 1, "expiry event")


func test_rival_borders_and_missing_roads() -> void:
	var w := _coop("rivals")
	var a := _town_of(w, 2)
	var b := _town_of(w, 3)
	a.stock["wood"] = 50
	var cmd := {"type": "offer_trade", "town": a.id, "to": b.id, "give": "wood", "give_amount": 10, "want": "coins", "want_amount": 5}
	assert_true(bool(SimCommands.validate(w, 2, cmd)["ok"]), "open borders: trade between rivals")
	b.policies["trade_open"] = false
	assert_eq(str(SimCommands.validate(w, 2, cmd)["code"]), "border_closed", "closed border")
	b.policies["trade_open"] = true
	# No road: the trails are torn up.
	for i in w.ground.size():
		if w.ground[i] == World.Ground.ROAD_DIRT or w.ground[i] == World.Ground.ROAD_PAVED:
			w.ground[i] = World.Ground.GRASS
	w.road_revision += 1
	assert_eq(str(SimCommands.validate(w, 2, cmd)["code"]), "no_route", "no road, no caravan")


func test_contract_delivers_over_days_and_breaks_down() -> void:
	var w := _coop()
	var a := _town_of(w, 2)
	var b := _town_of(w, 3)
	w.caravans.clear()
	a.stock["food"] = 400
	b.treasury = 500
	var p := SimCommands.execute(w, 3, {"type": "propose_contract", "town": b.id, "from": a.id, "to": b.id, "good": "food",
		"amount": 20, "coins": 30, "every": 2, "deliveries": 3})
	assert_true(bool(p["ok"]) and not bool(p["active"]), "proposed by the buyer: %s" % p)
	assert_eq(str(SimCommands.validate(w, 3, {"type": "accept_contract", "contract": p["id"]})["code"]), "not_your_town",
		"the proposer can't accept its own proposal")
	assert_true(bool(SimCommands.execute(w, 2, {"type": "accept_contract", "contract": p["id"]})["ok"]), "the supplier agrees")
	var k := SimDeals.find(w.contracts, int(p["id"]))
	assert_eq(str(k["state"]), "active", "active")
	# Three deliveries, every two days, then it ends.
	Sim.run(w, 7 * World.TICKS_PER_DAY)
	assert_true(SimDeals.find(w.contracts, int(p["id"])).is_empty(), "ended after its deliveries")
	assert_eq(int(b.ledger.get("deal_paid", 0)), 90, "paid three times")
	assert_eq(int(a.ledger.get("deal_earned", 0)), 90, "earned three times")
	assert_true(int(b.stats.get("imported_food", 0)) >= 60, "60 food arrived")
	assert_true(SimEvents.count(w, "contract_ended", a.id) >= 1, "ended event")
	_books(w, "contract")
	# An open-ended contract the supplier can't serve breaks down.
	var q := SimCommands.execute(w, 2, {"type": "propose_contract", "town": a.id, "from": a.id, "to": b.id, "good": "steel",
		"amount": 5, "coins": 0, "every": 1, "deliveries": 0})
	assert_true(bool(q["ok"]), "steel contract proposed")
	assert_true(bool(SimCommands.execute(w, 3, {"type": "accept_contract", "contract": q["id"]})["ok"]), "accepted")
	Sim.run(w, 4 * World.TICKS_PER_DAY)
	assert_true(SimDeals.find(w.contracts, int(q["id"])).is_empty(), "broke down after missed deliveries")
	assert_true(SimEvents.count(w, "contract_missed", a.id) >= 3, "missed deliveries were told")
	# Cancel by either side.
	var c := SimCommands.execute(w, 2, {"type": "propose_contract", "town": a.id, "from": a.id, "to": b.id, "good": "food",
		"amount": 5, "coins": 1, "every": 3})
	assert_true(bool(SimCommands.execute(w, 3, {"type": "accept_contract", "contract": c["id"]})["ok"]), "accepted")
	assert_eq(str(SimCommands.validate(w, 1, {"type": "cancel_contract", "contract": c["id"]})["code"]), "not_yours", "outsiders can't cancel")
	assert_true(bool(SimCommands.execute(w, 3, {"type": "cancel_contract", "contract": c["id"]})["ok"]), "the buyer cancels")
	assert_eq(str(SimCommands.validate(w, 2, {"type": "propose_contract", "town": a.id, "from": a.id, "to": b.id, "good": "food",
		"amount": 5, "coins": 1, "every": 40})["code"]), "bad_days", "every 1..30 days")


func test_trade_is_deterministic_saved_and_replayed() -> void:
	var a := _session()
	var b := _session()
	assert_eq(SimCodec.state_hash(a), SimCodec.state_hash(b), "identical runs hash equal")
	var kinds := {}
	for e in a.command_log:
		kinds[str(e["cmd"]["type"])] = true
	for t in ["offer_trade", "accept_trade", "propose_contract", "accept_contract"]:
		assert_true(kinds.has(t), "logged %s" % t)
	var r: World = load(GAME).replay(192, 36, "coop", [1, 2, 3], "wagon", a.command_log, a.tick, true)
	assert_eq(SimCodec.state_hash(r), SimCodec.state_hash(a), "replay reproduces the trade")
	var save: GDScript = load(SAVE)
	var c: World = save.from_bytes(save.to_bytes(a))
	assert_eq(SimCodec.state_hash(c), SimCodec.state_hash(a), "loaded world hashes equal")
	assert_eq(var_to_str(c.contracts), var_to_str(a.contracts), "contracts saved")
	assert_eq(var_to_str(c.caravans), var_to_str(a.caravans), "caravans saved")
	Sim.run(a, 2000)
	Sim.run(c, 2000)
	assert_eq(SimCodec.state_hash(c), SimCodec.state_hash(a), "same future after load")
	_books(a, "replayed session")


func _session() -> World:
	var w := SimSetup.start_new_world(192, 36, "coop", [1, 2, 3], "wagon", "normal", true)
	var a := _town_of(w, 2)
	var b := _town_of(w, 3)
	for h in 60:
		if h == 2:
			var r := SimCommands.execute(w, 2, {"type": "offer_trade", "town": a.id, "to": b.id, "give": "wood", "give_amount": 10,
				"want": "coins", "want_amount": 4})
			SimCommands.execute(w, 3, {"type": "accept_trade", "offer": r.get("id", 0)})
		if h == 3:
			var p := SimCommands.execute(w, 3, {"type": "propose_contract", "town": b.id, "from": a.id, "to": b.id, "good": "food",
				"amount": 3, "coins": 2, "every": 1})
			SimCommands.execute(w, 2, {"type": "accept_contract", "contract": p.get("id", 0)})
		if h == 50:
			SimCommands.execute(w, 2, {"type": "offer_trade", "town": a.id, "to": b.id, "give": "stone", "give_amount": 2,
				"want": "tools", "want_amount": 1})
		Sim.run(w, World.TICKS_PER_HOUR)
	return w


func test_snapshot_carries_coop_state() -> void:
	var w := _session()
	var tracker := NetDeltaTracker.new()
	tracker.reset(w)
	var rep := NetReplica.new()
	assert_true(rep.load_snapshot(tracker.snapshot(w)), "snapshot loads: %s" % rep.error)
	assert_eq(var_to_str(rep.world.deals), var_to_str(w.deals), "offers on the client")
	assert_eq(var_to_str(rep.world.contracts), var_to_str(w.contracts), "contracts on the client")
	assert_eq(var_to_str(rep.world.deposits), var_to_str(w.deposits), "deposits on the client")
	assert_eq(rep.state_hash(), tracker.state_hash(), "hash agrees")
	var a := _town_of(w, 2)
	var b := _town_of(w, 3)
	a.stock["wood"] = 99
	SimCommands.execute(w, 2, {"type": "offer_trade", "town": a.id, "to": b.id, "give": "wood", "give_amount": 9,
		"want": "coins", "want_amount": 2})
	var res := rep.apply_delta(tracker.step(w))
	assert_false(res.has("error"), "delta applies")
	assert_eq(var_to_str(rep.world.deals), var_to_str(w.deals), "a new offer reaches the client")
