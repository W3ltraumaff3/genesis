extends TestCase
## Growing together (economy.md §6b.6): agreement, touching territories,
## and a merge that keeps every person, household, structure, coin, ledger
## line, feud, petition, settler group, caravan and contract.

const AREAS := ["sim", "econ", "coop"]


func _world(mode: String = "coop") -> World:
	var w := SimSetup.start_new_world(192, 36, mode, [1, 2, 3], "wagon", "normal", true)
	Sim.run(w, 30)
	return w


func _town_of(w: World, player: int) -> Town:
	return w.towns[int(w.player_homes[player])]


## Lets two towns' land touch (as if they had grown a few stages).
func _grow(a: Town, b: Town) -> void:
	var d := int(ceil(Vector2(a.center - b.center).length()))
	a.radius = d / 2 + 2
	b.radius = d / 2 + 2


func _count(d: Dictionary, town_id: int) -> int:
	var n := 0
	for id in d:
		if int(d[id].get("town_id")) == town_id:
			n += 1
	return n


func test_proposals_need_agreement_touching_land_and_a_road() -> void:
	var w := _world()
	var a := _town_of(w, 2)
	var b := _town_of(w, 3)
	var cmd := {"type": "propose_merge", "town": a.id, "other": b.id, "name": "Twinford"}
	assert_eq(str(SimCommands.validate(w, 2, cmd)["code"]), "not_touching", "their land must touch")
	_grow(a, b)
	assert_eq(str(SimCommands.validate(w, 3, cmd)["code"]), "not_your_town", "B's god can't propose for A")
	assert_eq(str(SimCommands.validate(w, 2, {"type": "propose_merge", "town": a.id, "other": b.id,
		"name": "A name far too long for any town in the valley"})["code"]), "bad_name", "name length")
	assert_eq(str(SimCommands.validate(w, 2, {"type": "propose_merge", "town": a.id, "other": a.id})["code"]), "same_town", "itself")
	var r := SimCommands.execute(w, 2, cmd)
	assert_true(bool(r["ok"]) and not bool(r["merged"]), "proposed: %s" % r)
	assert_eq(str(SimCommands.validate(w, 2, cmd)["code"]), "merge_pending", "one proposal at a time")
	assert_eq(str(SimCommands.validate(w, 2, {"type": "accept_merge", "merge": r["id"]})["code"]), "not_your_town",
		"the proposer can't accept for B")
	assert_eq(str(SimCommands.validate(w, 1, {"type": "cancel_merge", "merge": r["id"]})["code"]), "not_yours", "outsiders can't cancel")
	assert_eq(str(SimCommands.validate(w, 3, {"type": "accept_merge", "merge": 424242})["code"]), "no_merge", "unknown proposal")
	assert_true(bool(SimCommands.execute(w, 3, {"type": "cancel_merge", "merge": r["id"]})["ok"]), "declined")
	assert_eq(w.towns.size(), 3, "still three towns")
	# Unanswered proposals expire.
	var r2 := SimCommands.execute(w, 2, cmd)
	Sim.run(w, (int(SimEconData.get_value("economy.coop.merge.days", 3)) + 1) * World.TICKS_PER_DAY)
	assert_true(SimMerge.find(w, int(r2["id"])).is_empty(), "expired")
	# No road: no merge.
	for i in w.ground.size():
		if w.ground[i] == World.Ground.ROAD_DIRT or w.ground[i] == World.Ground.ROAD_PAVED:
			w.ground[i] = World.Ground.GRASS
	w.road_revision += 1
	assert_eq(str(SimCommands.validate(w, 2, cmd)["code"]), "not_linked", "a road must link them")


func test_merge_keeps_everything() -> void:
	var w := _world()
	var a := _town_of(w, 2)
	var b := _town_of(w, 3)
	var c := _town_of(w, 1)
	_grow(a, b)
	a.tier = Town.Tier.HAMLET   # A has the higher stage: A stays
	# State in B that must follow: a feud, a petition, waiting settlers, a
	# caravan between A and B, a contract with C, an open offer A -> B.
	var hb: Array = SimEconomy.households_of(w, b.id)
	SimSocial.start_feud(w, (hb[0] as Household).id, (hb[1] as Household).id, "insult")
	var pe := SimFaith.add_petition(w, b, "food", (hb[0] as Household).member_ids[0], (hb[0] as Household).id, "Bread, please")
	var group := SimMigration.make_group(w, b, w.rng.stream("migration"))
	var waiting: Array = w.pending_settlers.get(b.id, [])
	waiting.append(group)
	w.pending_settlers[b.id] = waiting
	b.stock["stone"] = 40
	b.treasury = 120
	a.stock["wood"] = 50
	b.ledger["rent"] = 7
	a.ledger["rent"] = 5
	var deal := SimCommands.execute(w, 2, {"type": "offer_trade", "town": a.id, "to": b.id, "give": "wood", "give_amount": 10,
		"want": "coins", "want_amount": 3})
	assert_true(bool(SimCommands.execute(w, 3, {"type": "accept_trade", "offer": deal["id"]})["ok"]), "a caravan A <-> B")
	SimCommands.execute(w, 2, {"type": "offer_trade", "town": a.id, "to": b.id, "give": "wood", "give_amount": 5,
		"want": "coins", "want_amount": 1})
	var k := SimCommands.execute(w, 3, {"type": "propose_contract", "town": b.id, "from": b.id, "to": c.id, "good": "stone",
		"amount": 5, "coins": 2, "every": 2})
	assert_true(bool(SimCommands.execute(w, 1, {"type": "accept_contract", "contract": k["id"]})["ok"]), "a contract B -> C")
	var people := _count(w.people, a.id) + _count(w.people, b.id)
	var households := _count(w.households, a.id) + _count(w.households, b.id)
	var structures := _count(w.structures, a.id) + _count(w.structures, b.id)
	var stone := SimTowns.stock(a, "stone") + SimTowns.stock(b, "stone")
	var money := SimEconomy.money_total(w)
	var b_id := b.id
	var b_site := b.site_id
	var r := SimCommands.execute(w, 2, {"type": "propose_merge", "town": a.id, "other": b.id, "name": "Twinford"})
	var m := SimCommands.execute(w, 3, {"type": "accept_merge", "merge": r["id"]})
	assert_true(bool(m["ok"]) and bool(m["merged"]), "merged: %s" % m)
	assert_eq(int(m["town"]), a.id, "the higher stage stays")
	assert_false(w.towns.has(b_id), "B is gone")
	assert_eq(a.name, "Twinford", "the chosen name")
	assert_eq(_count(w.people, a.id), people, "every person")
	assert_eq(_count(w.households, a.id), households, "every household")
	assert_eq(_count(w.structures, a.id), structures, "every structure")
	assert_eq(_count(w.people, b_id) + _count(w.households, b_id) + _count(w.structures, b_id), 0, "nothing left in B")
	assert_true(SimTowns.stock(a, "stone") >= stone, "stores added (and the caravan between them unloaded)")
	assert_eq(SimEconomy.money_total(w), money, "not a coin lost")
	assert_eq(SimEconomy.money_total(w), SimEconomy.money_expected(w), "books balance")
	assert_eq(int(a.ledger.get("rent", 0)), 12, "ledgers added")
	assert_has(a.co_gods, 3, "B's god is a god of the merged town")
	assert_eq(int(w.player_homes[3]), a.id, "B's god's home follows")
	assert_true(SimDeals.may_deal(w, 3, a), "and decides there")
	var feud_ok := false
	for f in w.feuds:
		if int(f.get("town", a.id)) == a.id:
			feud_ok = true
		assert_true(int(f.get("town", a.id)) != b_id, "no feud points at B")
	assert_true(feud_ok, "the feud moved along")
	var has_pe := false
	for p in a.petitions:
		if int(p["id"]) == int(pe["id"]):
			has_pe = true
	assert_true(has_pe, "the prayer moved along")
	assert_false(w.pending_settlers.has(b_id), "settlers wait at the merged town")
	assert_true((w.pending_settlers.get(a.id, []) as Array).size() >= 1, "settler group kept")
	for cv in w.caravans:
		assert_true(int(cv["from"]) != b_id and int(cv["to"]) != b_id, "no caravan to B")
		assert_true(int(cv["from"]) != int(cv["to"]), "no caravan within one town")
	assert_true(w.deals.is_empty(), "the offer between them is void")
	var kc := SimDeals.find(w.contracts, int(k["id"]))
	assert_eq(int(kc["from"]), a.id, "the contract with C follows")
	assert_true(Vector2(a.center - Vector2i(w.town_sites[b_site]["tile"])).length() <= float(a.radius), "the land covers both")
	assert_eq(str(SimCommands.validate(w, 4, {"type": "found_town", "site": b_site})["code"]), "site_taken", "B's site is taken")
	assert_true(SimEvents.count(w, "towns_merged", a.id) == 1, "event")
	assert_true(SimInvariants.check(w).is_empty(), "invariants: %s" % [SimInvariants.check(w)])
	# The merged town lives on: save, load, keep running.
	var back := SimCodec.from_dict(SimCodec.to_dict(w))
	assert_eq(SimCodec.state_hash(back), SimCodec.state_hash(w), "save round trip")
	Sim.run(w, World.TICKS_PER_DAY)
	Sim.run(back, World.TICKS_PER_DAY)
	assert_eq(SimCodec.state_hash(back), SimCodec.state_hash(w), "same future after load")
	assert_true(SimInvariants.check(w).is_empty(), "healthy a day later: %s" % [SimInvariants.check(w)])
	assert_eq(SimEconomy.money_total(w), SimEconomy.money_expected(w), "books balance a day later")


func test_rival_gods_merge_only_by_agreement_and_share_the_town() -> void:
	var w := _world("rivals")
	var a := _town_of(w, 2)
	var b := _town_of(w, 3)
	_grow(a, b)
	var r := SimCommands.execute(w, 2, {"type": "propose_merge", "town": a.id, "other": b.id})
	assert_false(bool(r["merged"]), "a rival must agree")
	assert_true(bool(SimCommands.execute(w, 3, {"type": "accept_merge", "merge": r["id"]})["ok"]), "agreed")
	var kept: Town = w.towns.get(a.id) if w.towns.has(a.id) else w.towns[b.id]
	assert_true(SimCommands._may_act(w, 2, kept) and SimCommands._may_act(w, 3, kept), "both gods build there")
	var spot := SimSetup.find_spot(w, kept, "cottage", kept.center, kept.radius)
	assert_true(bool(SimCommands.validate(w, 3, {"type": "place_blueprint", "building": "cottage", "tile": spot["tile"],
		"rotation": spot["rotation"], "town": kept.id})["ok"]), "the second god may build")
	assert_false(SimCommands._may_act(w, 1, kept), "a third god may not")
	Sim.run(w, World.TICKS_PER_DAY)
	assert_true(SimInvariants.check(w).is_empty(), "healthy: %s" % [SimInvariants.check(w)])


func test_one_god_merges_own_towns_at_once() -> void:
	var coop := _world()
	var w := SimSetup.start_new_world(192, 36, "solo", [1], "wagon")
	var a := SimSetup.found_wagon_town(w, _town_of(coop, 2).site_id, "", 1)
	var b := SimSetup.found_wagon_town(w, _town_of(coop, 3).site_id, "", 1)
	Sim.run(w, 30)
	_grow(a, b)
	var r := SimCommands.execute(w, 1, {"type": "propose_merge", "town": b.id, "other": a.id, "name": ""})
	assert_true(bool(r["ok"]) and bool(r["merged"]), "merged at once: %s" % r)
	assert_eq(w.towns.size(), 2, "two towns left of three")
	var kept: Town = w.towns[int(r["town"])]
	assert_eq(kept.id, mini(a.id, b.id), "same stage: the older town stays")
	assert_true(SimInvariants.check(w).is_empty(), "healthy")
