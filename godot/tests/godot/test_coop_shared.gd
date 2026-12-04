extends TestCase
## Shared services (economy.md §6b.5) and contributions / the Great Work
## (§6b.4): coverage across linked towns, sharing on and off, daily fees,
## cutting off a town that can't pay; materials sent to a friend's site,
## the Great Work waiting for every town's part, the valley progress.

const AREAS := ["sim", "econ", "coop"]


## Three own towns, all at Village stage so healers may be built.
func _coop(mode: String = "coop") -> World:
	var w := SimSetup.start_new_world(192, 36, mode, [1, 2, 3], "wagon", "normal", true)
	Sim.step(w)
	for tid in w.towns:
		(w.towns[tid] as Town).tier = Town.Tier.VILLAGE
	return w


func _town_of(w: World, player: int) -> Town:
	return w.towns[int(w.player_homes[player])]


## A finished building of `type` in `town`, as close to `toward` as it fits.
func _place(w: World, town: Town, type: String, toward: Vector2i) -> Structure:
	var dir := Vector2(toward - town.center).normalized()
	var near := town.center + Vector2i(roundi(dir.x * float(town.radius - 6)), roundi(dir.y * float(town.radius - 6)))
	return SimSetup.place_done(w, town, type, near, town.radius)


func _with_reach(value: Variant) -> void:
	SimEconData._cache["economy.coop.shared.reach"] = value


func after_each() -> void:
	SimEconData._cache.erase("economy.coop.shared.reach")


func test_a_healer_serves_the_linked_neighbour() -> void:
	var w := _coop()
	var a := _town_of(w, 2)
	var b := _town_of(w, 3)
	var healer := _place(w, a, "healer", b.center)
	var home := _place(w, b, "cottage", a.center)
	assert_true(healer != null and home != null, "a healer in A, a home in B")
	_with_reach(10.0)   # the whole neighbour is in reach for this test
	assert_true(bool(SimCoverage.home(w, home.id).get("health", false)), "B's home is served by A's healer")
	assert_eq(int(SimShared.extra(w, home.id).get("health", 0)), a.id, "served by A")
	assert_has(SimShared.served_towns(w, healer), b.id, "the healer knows whom it serves")
	assert_true(SimCoverage.homes_share(w, b.id, "health").x >= 1, "counts for B's coverage share")
	# The owner turns sharing off.
	assert_eq(str(SimCommands.validate(w, 3, {"type": "set_sharing", "structure": healer.id, "enabled": false})["code"]),
		"not_your_town", "only A's god decides")
	assert_eq(str(SimCommands.validate(w, 2, {"type": "set_sharing", "structure": home.id, "enabled": false})["code"]),
		"not_service", "homes are not services")
	assert_true(bool(SimCommands.execute(w, 2, {"type": "set_sharing", "structure": healer.id, "enabled": false})["ok"]), "off")
	assert_false(bool(SimCoverage.home(w, home.id).get("health", false)), "no longer served")
	assert_true(bool(SimCommands.execute(w, 2, {"type": "set_sharing", "structure": healer.id, "enabled": "yes"})["ok"]), "on again")
	assert_true(bool(SimCoverage.home(w, home.id).get("health", false)), "served again")
	# Real reach: served exactly when within radius x reach.
	_with_reach(null)
	SimEconData._cache.erase("economy.coop.shared.reach")
	w.cache.erase("shared_cov")
	var r := float((SimCatalog.building("healer")["coverage"] as Dictionary)["health"]) * float(SimEconData.get_value("economy.coop.shared.reach", 1.5))
	var c := Vector2(healer.tile) + Vector2(healer.footprint) * 0.5 - Vector2(0.5, 0.5)
	var near := c.distance_to(Vector2(home.tile + home.footprint / 2)) <= r or c.distance_to(Vector2(home.entrance)) <= r
	assert_eq(SimShared.extra(w, home.id).has("health"), near, "the reach rule")


func test_fees_are_paid_and_an_unpaid_town_is_cut_off() -> void:
	var w := _coop()
	var a := _town_of(w, 2)
	var b := _town_of(w, 3)
	var healer := _place(w, a, "healer", b.center)
	var home := _place(w, b, "cottage", a.center)
	_with_reach(10.0)
	SimEconomy.reconcile(w)
	b.treasury = 100
	var a0 := a.treasury
	SimShared.daily(w)
	var fee: int = int(SimEconData.get_value("economy.coop.shared.fee_per_home", 1)) * (SimTowns.index(w, b.id)["homes"] as Array).size()
	assert_true(fee > 0, "B has homes")
	assert_eq(b.treasury, 100 - fee, "B paid for its served homes")
	assert_eq(a.treasury, a0 + fee, "A earned it")
	assert_eq(int(b.ledger.get("service_fee_out", 0)), fee, "booked out")
	assert_eq(int(a.ledger.get("service_fee_in", 0)), fee, "booked in")
	assert_eq(SimEconomy.money_total(w), SimEconomy.money_expected(w), "books balance")
	# Broke: pays what it has and is cut off for a day.
	b.treasury = 0
	SimShared.daily(w)
	assert_has(a.shared_cut, b.id, "cut off")
	assert_false(bool(SimCoverage.home(w, home.id).get("health", false)), "no service while cut off")
	assert_true(SimEvents.count(w, "service_cut", b.id) >= 1, "told")
	b.treasury = 50
	SimShared.daily(w)
	assert_false(a.shared_cut.has(b.id), "paid again: served again")
	assert_true(bool(SimCoverage.home(w, home.id).get("health", false)), "served")
	assert_true(healer.shared, "still shared")
	# Rival gods with a closed border share nothing.
	var r := _coop("rivals")
	var ra := _town_of(r, 2)
	var rb := _town_of(r, 3)
	var rh := _place(r, ra, "healer", rb.center)
	var rhome := _place(r, rb, "cottage", ra.center)
	assert_true(bool(SimCoverage.home(r, rhome.id).get("health", false)), "open borders: shared")
	rb.policies["trade_open"] = false
	r.cache.erase("shared_cov")
	assert_false(bool(SimCoverage.home(r, rhome.id).get("health", false)), "closed borders: not shared")
	assert_true(rh != null, "rival healer")


func test_contributions_to_a_friends_site() -> void:
	var w := _coop()
	var a := _town_of(w, 2)
	var b := _town_of(w, 3)
	var spot := SimSetup.find_spot(w, b, "healer", b.center, b.radius)
	var site := SimConstruction.create(w, b, "healer", spot["tile"], int(spot["rotation"]), 3)
	a.stock["stone"] = 60
	var need := SimContrib.remaining(w, site, "stone")
	assert_true(need > 0, "the healer needs stone")
	var cmd := {"type": "contribute", "town": a.id, "structure": site.id, "good": "stone", "amount": need}
	assert_eq(str(SimCommands.validate(w, 3, cmd)["code"]), "not_your_town", "B's god can't send A's stone")
	assert_eq(str(SimCommands.validate(w, 2, {"type": "contribute", "town": a.id, "structure": site.id, "good": "stone",
		"amount": need + 1})["code"]), "bad_amount", "never more than the site needs")
	assert_eq(str(SimCommands.validate(w, 2, {"type": "contribute", "town": a.id, "structure": site.id, "good": "clay",
		"amount": 1})["code"]), "bad_good", "only the eight materials")
	assert_eq(str(SimCommands.validate(w, 3, {"type": "contribute", "town": b.id, "structure": site.id, "good": "stone",
		"amount": 1})["code"]), "same_town", "a town builds its own sites itself")
	var r := SimCommands.execute(w, 2, cmd)
	assert_true(bool(r["ok"]), "sent: %s" % r)
	assert_eq(SimContrib.remaining(w, site, "stone"), 0, "nothing more needed while it is on the road")
	assert_eq(str(SimCommands.validate(w, 2, cmd)["code"]), "not_needed", "a second load is refused")
	var guard := 0
	while not w.caravans.is_empty() and guard < 2000:
		Sim.step(w)
		guard += 1
	assert_eq(SimContrib.given(site, a.id), need, "the stone went into the site")
	var cost := SimConstruction.cost_of(site)
	assert_true(int(site.delivered.get("stone", 0)) <= int(cost.get("stone", 0)), "never over-delivered")
	assert_true(SimInvariants.check(w).is_empty(), "invariants: %s" % [SimInvariants.check(w)])


func test_great_work_needs_a_part_from_every_town() -> void:
	var w := _coop()
	var a := _town_of(w, 2)
	var b := _town_of(w, 3)
	var c := _town_of(w, 1)
	# The Great Work's catalog entry comes with the progression stream; any
	# site stands in for it here.
	SimEconData._cache["economy.coop.great_work.id"] = "healer"
	var spot := SimSetup.find_spot(w, a, "healer", a.center, a.radius)
	var gw := SimConstruction.create(w, a, "healer", spot["tile"], int(spot["rotation"]), 2)
	gw.delivered = SimConstruction.cost_of(gw).duplicate()
	assert_true(SimContrib.needs_parts(w), "co-op with own towns")
	assert_eq(SimContrib.missing(w, gw).size(), 2, "B and C still owe a part")
	SimConstruction.add_work(w, gw, 1000.0)
	assert_true(gw.state != Structure.State.DONE, "can't be finished alone")
	assert_true(SimConstruction.status_text(w, gw).begins_with("Waiting for a part from"), "says so")
	var part := SimContrib.part_size(w, gw)
	gw.contributions[str(b.id)] = {"stone": part}
	gw.contributions[str(c.id)] = {"wood": part}
	assert_true(SimContrib.may_finish(w, gw), "every town gave its part")
	SimConstruction.add_work(w, gw, 1.0)
	assert_eq(gw.state, Structure.State.DONE, "the Great Work is finished")
	var v := SimContrib.valley(w)
	assert_eq((v["towns"] as Array).size(), 3, "three towns in the valley")
	c.tier = Town.Tier.HAMLET
	v = SimContrib.valley(w)
	assert_eq(int(v["stage"]), Town.Tier.HAMLET, "the valley stage is the lowest town stage")
	assert_true(bool((v["great_work"] as Dictionary).get("done", false)), "shown as done")
	SimEconData._cache.erase("economy.coop.great_work.id")
	# Solo: the builder may finish alone.
	var s := SimSetup.start_new_world(192, 36, "solo", [1], "wagon")
	assert_false(SimContrib.needs_parts(s), "solo needs no parts")


func test_contributions_to_a_landmark_follow_its_phases() -> void:
	var w := _coop()
	var a := _town_of(w, 2)
	var b := _town_of(w, 3)
	var spot := SimSetup.find_spot(w, b, "stone_circle", b.center, b.radius)
	assert_true(bool(spot["ok"]), "room for the Stone Circle")
	var lm := SimConstruction.create(w, b, "stone_circle", spot["tile"], int(spot["rotation"]), 3)
	assert_true(SimContrib.accepts(w, lm), "a landmark takes help")
	assert_true(SimContrib.total_units(w, lm) > SimConstruction.total_cost(lm), "the whole build counts every phase")
	# Phase 1 needs wood only: stone is refused until its phase.
	a.stock["stone"] = 80
	a.stock["wood"] = 40
	assert_eq(str(SimCommands.validate(w, 2, {"type": "contribute", "town": a.id, "structure": lm.id, "good": "stone",
		"amount": 5})["code"]), "not_needed", "no stone in the first phase")
	var need := SimContrib.remaining(w, lm, "wood")
	assert_true(bool(SimCommands.execute(w, 2, {"type": "contribute", "town": a.id, "structure": lm.id, "good": "wood",
		"amount": need})["ok"]), "wood for phase 1")
	var guard := 0
	while not w.caravans.is_empty() and guard < 2000:
		Sim.step(w)
		guard += 1
	assert_eq(SimContrib.given(lm, a.id), need, "the wood went into the landmark")
	# Phase 2: stone is wanted now.
	lm.delivered = lm.cost.duplicate()
	SimConstruction.add_work(w, lm, 1000.0)
	assert_eq(lm.phase, 1, "the first phase is done")
	var stone := SimContrib.remaining(w, lm, "stone")
	assert_true(stone > 0, "the second phase needs stone")
	assert_true(bool(SimCommands.validate(w, 2, {"type": "contribute", "town": a.id, "structure": lm.id, "good": "stone",
		"amount": stone})["ok"]), "stone for phase 2")
	assert_true(SimInvariants.check(w).is_empty(), "invariants: %s" % [SimInvariants.check(w)])
