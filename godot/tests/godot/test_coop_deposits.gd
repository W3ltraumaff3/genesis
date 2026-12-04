extends TestCase
## Resource sites (economy.md §6b.1): deterministic, fair deposits per town
## site, placement queries for chain buildings, saves of older worlds.

const AREAS := ["sim", "econ", "coop"]


func test_deposits_are_deterministic_and_on_their_own_stream() -> void:
	var a := WorldGen.generate(192, 7)
	var b := WorldGen.generate(192, 7)
	assert_false(a.deposits.is_empty(), "worldgen placed deposits")
	assert_eq(var_to_str(a.deposits), var_to_str(b.deposits), "same seed, same deposits")
	var c := WorldGen.generate(192, 8)
	assert_true(var_to_str(a.deposits) != var_to_str(c.deposits), "another seed, other deposits")
	# Placing them again changes nothing else: their own random stream.
	var rng_before := var_to_str(a.rng.to_dict())
	var terrain := SimCodec.terrain_hash(a)
	var before := var_to_str(a.deposits)
	SimDeposits.generate(a)
	assert_eq(var_to_str(a.deposits), before, "regenerating gives the same deposits")
	assert_eq(var_to_str(a.rng.to_dict()), rng_before, "the world's random streams are untouched")
	assert_eq(SimCodec.terrain_hash(a), terrain, "terrain untouched")


func test_every_site_is_strong_in_some_and_lacks_others_fairly() -> void:
	var grades: Array = SimEconData.get_value("economy.coop.deposits.grades", [])
	var total := 0
	for g in grades:
		total += int(g)
	for size in [192, 384]:
		for seed_value in [1, 2, 3, 35, 40]:
			var w := WorldGen.generate(size, seed_value)
			var rich := {}
			for site in w.town_sites:
				var sid := int(site["id"])
				var g := SimDeposits.of_site(w, sid)
				assert_eq(SimDeposits.site_value(w, sid), total, "size %d seed %d site %d has the full value %s" % [size, seed_value, sid, g])
				var n_rich := 0
				var n_none := 0
				for k in SimDeposits.KINDS:
					var v := int(g.get(k, 0))
					if v == 2:
						n_rich += 1
						rich[k] = true
					elif v == 0:
						n_none += 1
				assert_true(n_rich >= 1 and n_none >= 1, "site %d: strong in some, lacking others %s" % [sid, g])
				# Deposits of a site lie inside its land.
				for d in w.deposits:
					if int(d["site"]) == sid:
						assert_true(Vector2((d["tile"] as Vector2i) - (site["tile"] as Vector2i)).length() <= float(int(site["radius"])) + 1.0,
							"deposit inside the site's radius")
						assert_true(w.ground[w.index((d["tile"] as Vector2i).x, (d["tile"] as Vector2i).y)] != World.Ground.WATER, "on land")
			if w.town_sites.size() >= 3:
				for k in SimDeposits.KINDS:
					if k != "river":   # river power can only go where water runs
						assert_true(rich.has(k), "size %d seed %d: %s is rich somewhere (%s)" % [size, seed_value, k, rich.keys()])


func test_start_sites_have_similar_value() -> void:
	var w := SimSetup.start_new_world(192, 36, "coop", [1, 2, 3], "wagon", "normal", true)
	var values := {}
	for tid in w.towns:
		var t: Town = w.towns[tid]
		values[SimDeposits.site_value(w, t.site_id)] = true
		assert_false(SimDeposits.describe(SimDeposits.of_site(w, t.site_id)).is_empty(), "readable summary")
	assert_eq(values.size(), 1, "every start site has the same deposit value")


func test_queries_for_chain_buildings() -> void:
	var w := WorldGen.generate(192, 11)
	var d: Dictionary = w.deposits[0]
	var kind := str(d["kind"])
	var tile: Vector2i = d["tile"]
	assert_eq(SimDeposits.grade_near(w, kind, tile, Vector2i(2, 2)), int(d["grade"]), "the deposit's own grade at its centre")
	assert_true(SimDeposits.site_ok(w, kind, tile, Vector2i(2, 2)), "a chain building may stand on it")
	var reach := int(d["radius"]) + int(SimEconData.get_value("economy.coop.deposits.reach", 2))
	assert_true(SimDeposits.site_ok(w, kind, tile + Vector2i(reach, 0), Vector2i.ONE), "at the edge of reach")
	# Far from every deposit of the kind: not allowed.
	var far := Vector2i(-1, -1)
	for y in range(0, w.size, 8):
		for x in range(0, w.size, 8):
			if SimDeposits.grade_near(w, kind, Vector2i(x, y), Vector2i(2, 2)) == 0:
				far = Vector2i(x, y)
				break
		if far.x >= 0:
			break
	assert_true(far.x >= 0, "some land has no %s" % kind)
	assert_false(SimDeposits.site_ok(w, kind, far, Vector2i(2, 2)), "no deposit, no %s building" % kind)
	assert_eq(SimDeposits.fail_code(kind), "needs_" + kind, "placement code")
	assert_true(SimDeposits.site_ok(w, "forest", far, Vector2i(2, 2)), "other needs are not deposits")
	assert_true(SimDeposits.yield_factor(w, kind, tile, Vector2i.ONE) > 0.0, "output on a deposit")
	assert_eq(SimDeposits.yield_factor(w, kind, far, Vector2i(2, 2)), 0.0, "no output without one")
	assert_true(SimDeposits.at(w, tile).size() >= 1, "at() finds it")


func test_fertile_soil_and_river_power_raise_output() -> void:
	var w := SimSetup.start_new_world(192, 36, "solo", [1], "wagon")
	var town: Town = w.towns[World.sorted_ids(w.towns)[0]]
	var field := Structure.new()
	field.id = 999999
	field.type = "farm_field"
	field.footprint = Vector2i(3, 3)
	var fertile: Dictionary = {}
	for d in w.deposits:
		if str(d["kind"]) == "fertile":
			fertile = d
			break
	assert_false(fertile.is_empty(), "a fertile deposit exists")
	field.tile = fertile["tile"]
	var values: Array = SimEconData.get_value("economy.coop.deposits.bonus_value", [])
	assert_near(SimDeposits.bonus(w, field), float(values[int(fertile["grade"])]), 0.001, "fertile soil bonus")
	assert_near(SimEconomy.site_bonus(w, town, field, "food") - SimDeposits.bonus(w, field), 0.0, 0.001, "part of the site bonus")
	field.tile = Vector2i(0, 0)
	field.id = 999998
	assert_eq(SimDeposits.bonus(w, field), 0.0, "no bonus off the deposit")


func test_save_load_and_older_saves() -> void:
	var w := SimSetup.start_new_world(192, 12, "solo", [1], "wagon")
	var d := SimCodec.to_dict(w)
	var back := SimCodec.from_dict(d)
	assert_eq(var_to_str(back.deposits), var_to_str(w.deposits), "deposits saved")
	assert_eq(SimCodec.state_hash(back), SimCodec.state_hash(w), "same state after load")
	d.erase("deposits")
	var old := SimCodec.from_dict(d)
	assert_eq(var_to_str(old.deposits), var_to_str(w.deposits), "an older save gets the same deposits")
	assert_eq(SimCodec.state_hash(old), SimCodec.state_hash(w), "and the same state")
