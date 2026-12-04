extends TestCase
## Ten-stage progression (plans/PROGRESSION_PLAN.md, simulation.md §14):
## stage requirements and unlocks, the four-tier save migration, research,
## landmarks with a chosen bonus, home levels and joined homes, the stage 5-6
## chains and the coin costs (economy.md §3a).

const AREAS := ["sim", "econ"]

var w: World
var town: Town


func before_each() -> void:
	w = SimSetup.start_new_world(192, 21, "solo", [1], "wagon")
	town = w.towns[World.sorted_ids(w.towns)[0]]
	Sim.step(w)


func _ids(list: Array) -> Array:
	var out: Array = []
	for r in list:
		out.append(str(r["id"]))
	return out


## A free, dry rectangle of `size` tiles near the centre (for hand-placed homes).
func _free_rect(size: Vector2i) -> Vector2i:
	for r in range(4, 40):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var t := town.center + Vector2i(dx, dy)
				var ok := true
				for y in range(t.y - 1, t.y + size.y + 2):
					for x in range(t.x - 1, t.x + size.x + 1):
						if not w.in_bounds(x, y) or w.occupancy[w.index(x, y)] != 0 or w.ground[w.index(x, y)] == World.Ground.WATER:
							ok = false
				if ok:
					return t
	return Vector2i(-1, -1)


func _know(t: String) -> void:
	var r := SimProgress.research_rw(town)
	if not (r["done"] as Array).has(t):
		(r["done"] as Array).append(t)
	r["rev"] = int(r.get("rev", 0)) + 1


func _staff(s: Structure) -> void:
	for pid in SimTowns.residents(w, town.id):
		var p: Person = w.people[pid]
		if SimTowns.can_work(p) and p.stage == Person.Stage.ADULT and p.workplace_id == 0 and SimTowns.workers_of(w, s.id) < SimCatalog.job_slots(SimCatalog.building(s.type)):
			SimTowns.take_job(w, p, s.id)


# --- Stages ---------------------------------------------------------------------

func test_ten_stages_and_where_buildings_moved() -> void:
	assert_eq(SimCatalog.TIER_IDS.size(), 10, "ten stages")
	assert_eq(SimCatalog.TIER_IDS[3], "market_town", "stage 4 is the market town")
	assert_eq(Town.Tier.TOWN, 4, "Town is stage 5")
	var at := {"house": "market_town", "school": "market_town", "market": "market_town", "chapel": "town",
		"quarry": "hamlet", "workshop": "hamlet", "storehouse": "village", "clay_pit": "town", "glassworks": "city", "founders_totem": "camp",
		"cathedral": "town", "observatory": "city", "sky_spire": "megacity"}
	for id in at:
		assert_eq(str(SimCatalog.building(id).get("tier", "")), str(at[id]), "%s stage" % id)
	# Every stage 1-10 has exactly one landmark.
	for st in SimProgress.stage_count():
		var lm := SimProgress.landmark_for_stage(st)
		assert_false(lm.is_empty(), "landmark of stage %d" % (st + 1))
		assert_true(SimCatalog.is_landmark(SimCatalog.building(lm)), "%s is a landmark" % lm)
		assert_eq(SimProgress.bonuses(lm).size(), 3, "%s offers three bonuses" % lm)
	assert_false(SimCatalog.is_coming_later(SimCatalog.building("factory")), "stage 7+ buildings are playable (§15)")
	var spot := SimSetup.find_spot(w, town, "cottage", town.center, 20)
	assert_eq(str(SimCommands.check_placement(w, town, "factory", spot["tile"], 0)["code"]), "locked", "factories need the industrial city")
	assert_eq(str(SimCommands.check_placement(w, town, "market", spot["tile"], 0)["code"]), "locked", "markets need the market town")
	assert_eq(SimProgress.open_top(), 9, "all ten stages are playable in this version")


func test_requirements_gate_every_stage() -> void:
	var hamlet := _ids(SimProgress.requirements(w, town, Town.Tier.HAMLET))
	for want in ["people", "housed", "food_days", "landmark_founders_totem"]:
		assert_has(hamlet, want, "hamlet needs")
	var village := _ids(SimProgress.requirements(w, town, Town.Tier.VILLAGE))
	assert_has(village, "landmark_stone_circle", "the hamlet's landmark")
	assert_has(village, "tech_crop_rotation", "the hamlet's required research")
	var market := _ids(SimProgress.requirements(w, town, Town.Tier.MARKET_TOWN))
	for want in ["coverage_water", "coverage_faith", "coverage_health", "landmark_bell_tower", "tech_masonry"]:
		assert_has(market, want, "market town needs")
	var city := _ids(SimProgress.requirements(w, town, Town.Tier.CITY))
	for want in ["coverage_school", "homes_3", "tech_brick_kilns", "tech_smelting", "landmark_cathedral"]:
		assert_has(city, want, "city needs")
	# Nothing in the list is "just wait": every requirement is something to build, research or grow.
	for st in range(1, SimProgress.open_top() + 1):
		for r in SimProgress.requirements(w, town, st):
			assert_true(str(r["kind"]) in ["people", "housed", "food", "happiness", "building", "landmark", "coverage", "homes", "tech"],
				"known requirement kind %s" % r["kind"])
	assert_false(SimProgress.update_stage(w, town), "a fresh camp is no hamlet")


func test_a_camp_becomes_a_hamlet_when_everything_is_met() -> void:
	# Twelve people in homes, food, and the Founders' Totem.
	while SimTowns.residents(w, town.id).size() < 12:
		var hh := SimPeople.create_household(w, town, "Extra%d" % SimTowns.residents(w, town.id).size())
		SimPeople.create(w, town, hh, 0, 30.0, town.center)
		SimPeople.create(w, town, hh, 1, 28.0, town.center)
	for k in 6:
		SimSetup.place_done(w, town, "cottage", town.center, 20)
	SimTowns.assign_homes(w, town)
	town.stock["food"] = 400
	SimTowns.update_stats(w, town)
	SimEconomy.hourly(w, town, 8)
	assert_false(SimProgress.update_stage(w, town), "the totem is still missing")
	var req := SimProgress.requirements(w, town, Town.Tier.HAMLET)
	for r in req:
		if str(r["id"]) != "landmark_founders_totem":
			assert_true(bool(r["ok"]), "%s met (%s / %s)" % [r["id"], r["have"], r["need"]])
	var totem := SimSetup.place_done(w, town, "founders_totem", town.center, 24)
	assert_true(totem != null, "totem placed")
	var r0 := town.radius
	assert_true(SimProgress.update_stage(w, town), "now a hamlet")
	assert_eq(town.tier, Town.Tier.HAMLET, "stage 2")
	assert_true(town.radius > r0, "territory grows with the stage")


# --- Save migration ---------------------------------------------------------------

func test_four_tier_saves_load_as_stages() -> void:
	var t2 := SimSetup.found_wagon_town(w, 1 if w.town_sites.size() > 1 else 0, "Oldtown", 1) if w.town_sites.size() > 1 else null
	town.tier = 2   # an old "village"
	town.econ["tier_seen"] = 2
	town.stats["tier_up_tick_2"] = 777
	var h := SimConstruction.create_done(w, town, "house", _free_rect(Vector2i(3, 3)), 0, 1)
	h.level = 1   # old saves had no levels
	if t2 != null:
		t2.tier = 3   # an old "town"
	var d := SimCodec.to_dict(w)
	d["format"] = 1
	var w2 := SimCodec.from_dict(d)
	var nt: Town = w2.towns[town.id]
	assert_eq(nt.tier, Town.Tier.MARKET_TOWN, "village -> market town (no unlocked building lost)")
	assert_eq(int(nt.econ["tier_seen"]), Town.Tier.MARKET_TOWN, "no second stage-up reward")
	assert_eq(int(nt.stats.get("tier_up_tick_3", 0)), 777, "stage history renamed")
	assert_true(SimProgress.has_tech(nt, "crop_rotation") and SimProgress.has_tech(nt, "masonry"), "passed stages' research is known")
	assert_true(SimProgress.is_unlocked(nt, SimCatalog.building("market")), "markets stay buildable")
	assert_eq((w2.structures[h.id] as Structure).level, 2, "an old house is a level 2 home")
	if t2 != null:
		assert_eq((w2.towns[t2.id] as Town).tier, Town.Tier.TOWN, "town -> town")
	# A current save is not migrated twice.
	var d2 := SimCodec.to_dict(w2)
	assert_eq(int(d2["format"]), SimCodec.FORMAT, "saved in the new format")
	var w3 := SimCodec.from_dict(d2)
	assert_eq((w3.towns[town.id] as Town).tier, Town.Tier.MARKET_TOWN, "loads unchanged")
	assert_eq(SimCodec.state_hash(w3), SimCodec.state_hash(w2), "round trip keeps the state")


# --- Research -------------------------------------------------------------------

func test_research_through_commands() -> void:
	var cmd := {"type": "research", "town": town.id, "tech": "crop_rotation"}
	assert_eq(str(SimCommands.validate(w, 1, cmd)["code"]), "tech_locked", "hamlet research needs the hamlet")
	assert_eq(str(SimCommands.validate(w, 1, {"type": "research", "town": town.id, "tech": "nope"})["code"]), "unknown_tech")
	town.tier = Town.Tier.HAMLET
	var res := SimCommands.execute(w, 1, cmd)
	assert_true(bool(res["ok"]), "research starts: %s" % res)
	assert_eq(str(SimProgress.research(town)["current"]), "crop_rotation", "current tech")
	assert_eq(str(w.command_log[w.command_log.size() - 1]["cmd"]["type"]), "research", "logged for replay")
	assert_true(SimProgress.knowledge_per_day(w, town) > 0.0, "the elders' lore makes knowledge before any school")
	var f0 := SimProgress.prod_factor(w, town, "food")
	var days := 0
	while not SimProgress.has_tech(town, "crop_rotation") and days < 10:
		Sim.run(w, World.TICKS_PER_DAY)
		days += 1
	assert_true(SimProgress.has_tech(town, "crop_rotation"), "learned within %d days" % days)
	assert_true(SimProgress.prod_factor(w, town, "food") > f0, "its effect applies")
	assert_eq(SimEcon.events_since(w, 0, "research_done").size(), 1, "research_done event")
	assert_eq(str(SimCommands.validate(w, 1, cmd)["code"]), "tech_known", "known techs can't be researched again")
	# A school makes knowledge with a teacher.
	town.tier = Town.Tier.MARKET_TOWN
	var school := SimSetup.place_done(w, town, "school", town.center, 24)
	var k0 := SimProgress.knowledge_per_day(w, town)
	_staff(school)
	assert_true(SimProgress.knowledge_per_day(w, town) > k0, "a staffed school adds knowledge")
	# Techs gate buildings.
	town.tier = Town.Tier.TOWN
	assert_eq(str(SimProgress.unlock_fail(town, SimCatalog.building("brickworks")).get("code", "")), "needs_tech", "brick kilns first")
	_know("brick_kilns")
	assert_true(SimProgress.is_unlocked(town, SimCatalog.building("brickworks")), "then brickworks")
	assert_true(SimProgress.required_techs(Town.Tier.TOWN).has("smelting"), "required techs are marked")


# --- Landmarks ----------------------------------------------------------------

func test_landmark_phases_and_chosen_bonus() -> void:
	town.stock["wood"] = 200
	town.stock["stone"] = 200
	var spot := SimSetup.find_spot(w, town, "founders_totem", town.center, 24)
	assert_true(bool(spot["ok"]), "spot for the totem")
	var res := SimCommands.execute(w, 1, {"type": "place_blueprint", "building": "founders_totem", "tile": spot["tile"],
		"rotation": spot["rotation"], "town": town.id})
	assert_true(bool(res["ok"]), "placed: %s" % res)
	var s: Structure = w.structures[int(res["id"])]
	assert_eq(s.phase, 0, "phase 1")
	assert_eq(SimConstruction.cost_of(s), {"wood": 6}, "phase 1 materials")
	assert_true(SimConstruction.status_text(w, s).contains("phase 1 of 2"), "status names the phase")
	var spot2 := SimSetup.find_spot(w, town, "founders_totem", town.center + Vector2i(8, 8), 24)
	if bool(spot2["ok"]):
		assert_eq(str(SimCommands.check_placement(w, town, "founders_totem", spot2["tile"], 0)["code"]), "landmark_built", "one per town")
	var t := 0
	while s.state != Structure.State.DONE and t < 4 * World.TICKS_PER_DAY:
		Sim.step(w)
		t += 1
	assert_eq(s.state, Structure.State.DONE, "built in %d ticks" % t)
	assert_eq(s.phase, 1, "went through both phases")
	assert_eq(SimEcon.events_since(w, 0, "landmark_phase").size(), 1, "phase event")
	assert_eq(SimEcon.events_since(w, 0, "landmark_done").size(), 1, "landmark_done event")
	assert_eq(SimProgress.pending_choices(w, town), ["founders_totem"] as Array[String], "the bonus waits for a choice")
	var bad := {"type": "choose_landmark_bonus", "town": town.id, "landmark": "founders_totem", "bonus": "nope"}
	assert_eq(str(SimCommands.validate(w, 1, bad)["code"]), "unknown_bonus")
	var cmd := {"type": "choose_landmark_bonus", "town": town.id, "landmark": "founders_totem", "bonus": "founders_oath"}
	assert_true(bool(SimCommands.execute(w, 1, cmd)["ok"]), "first choice is free")
	assert_near(SimProgress.effect(w, town, "happiness"), 4.0, 0.001, "the oath lifts every mood")
	assert_true(SimProgress.pending_choices(w, town).is_empty(), "nothing waits any more")
	cmd["bonus"] = "gods_sign"
	SimFaith.add_pool(w, 1, -SimFaith.pool(w, 1))
	assert_eq(str(SimCommands.validate(w, 1, cmd)["code"]), "not_enough_faith", "changing costs faith")
	SimFaith.add_pool(w, 1, float(SimProgress.change_cost()) + 5.0)
	assert_true(bool(SimCommands.execute(w, 1, cmd)["ok"]), "changed for faith")
	assert_near(SimFaith.pool(w, 1), 5.0, 0.01, "the change cost was paid")
	assert_near(SimProgress.effect(w, town, "happiness"), 0.0, 0.001, "old bonus gone")
	assert_near(SimProgress.effect(w, town, "faith_income"), 0.15, 0.001, "new bonus applies")


# --- Homes ----------------------------------------------------------------------

func test_home_levels_keep_the_lot() -> void:
	var c := SimSetup.place_done(w, town, "cottage", town.center, 24)
	assert_eq(c.level, 1, "a cottage is level 1")
	assert_eq(SimHomes.capacity(c), Vector2i(4, 1), "4 beds, one household")
	var h := SimConstruction.create_done(w, town, "house", _free_rect(Vector2i(3, 3)), 0, 1)
	assert_eq(h.level, 2, "a new house starts at level 2")
	c.level = 3
	assert_true(SimHomes.capacity(c).y >= 2, "a level 3 home holds two households on the same lot")
	assert_eq(SimHomes.upgrade_fail(w, town, c).get("code", ""), "locked", "level 4 needs the city")
	assert_false(SimHomes.level_def(5).is_empty(), "levels 5-8 exist as data")
	assert_false(bool(SimHomes.level_def(5).get("coming_later", false)), "and are playable")
	assert_true(float(SimHomes.level_def(5).get("tenants_per_tile", 0.0)) > 0.0, "with tenants (stream 5 hook)")


func test_joining_homes() -> void:
	var t := _free_rect(Vector2i(6, 4))
	assert_true(t.x >= 0, "free land")
	var a := SimConstruction.create_done(w, town, "cottage", t, 0, 1)
	var b := SimConstruction.create_done(w, town, "cottage", t + Vector2i(2, 0), 0, 1)
	var c := SimConstruction.create_done(w, town, "cottage", t + Vector2i(0, 2), 0, 1)
	var far := SimConstruction.create_done(w, town, "cottage", t + Vector2i(4, 2), 0, 1)
	var hha := SimPeople.create_household(w, town, "Alder")
	SimPeople.create(w, town, hha, 0, 30.0, t)
	hha.home_id = a.id
	var hhb := SimPeople.create_household(w, town, "Birch")
	SimPeople.create(w, town, hhb, 1, 30.0, t)
	SimPeople.create(w, town, hhb, 0, 33.0, t)
	hhb.home_id = b.id
	# Invalid shapes.
	assert_eq(str(SimHomes.join_preview(w, [a.id])["code"]), "join_needs_two", "two at least")
	assert_eq(str(SimHomes.join_preview(w, [a.id, b.id, c.id])["code"]), "join_shape", "an L is no rectangle")
	assert_eq(str(SimHomes.join_preview(w, [a.id, far.id])["code"]), "join_shape", "a gap is no rectangle")
	b.level = 2
	assert_eq(str(SimHomes.join_preview(w, [a.id, b.id])["code"]), "join_levels", "same level only")
	b.level = 1
	var pv := SimHomes.join_preview(w, [b.id, a.id])
	assert_true(bool(pv["ok"]), "two cottages side by side: %s" % pv)
	assert_eq(pv["footprint"], Vector2i(4, 2), "combined footprint")
	assert_eq(int(pv["beds"]), 4 + 4 + 2, "beds = sum + joining bonus")
	assert_eq(int(pv["households"]), 2, "room for both households")
	assert_eq(str(pv["name"]), "Double cottage", "named for the preview")
	# Through the command path (network shapes: ids as strings).
	town.stock["wood"] = 50
	town.stock["stone"] = 50
	var res := SimCommands.execute(w, 1, {"type": "join_homes", "structures": [str(b.id), a.id]})
	assert_true(bool(res["ok"]), "joined: %s" % res)
	assert_eq(int(res["id"]), a.id, "the lowest id stays")
	assert_false(w.structures.has(b.id), "the other lot is part of it now")
	assert_eq(a.footprint, Vector2i(4, 2), "joined footprint")
	assert_eq(a.lots.size(), 2, "the original lots are kept for the view")
	assert_eq(hha.home_id, a.id, "household A stays")
	assert_eq(hhb.home_id, a.id, "household B lives there too")
	assert_eq(w.structure_at(t.x + 3, t.y + 1), a, "occupancy covers both lots")
	assert_eq(SimTowns.stock(town, "wood"), 50 - 8, "joining cost paid")
	assert_eq(SimInvariants.check(w).size(), 0, "invariants hold: %s" % [SimInvariants.check(w)])
	# Joined twice: the 2x1 pair and the pair below form a 2x2 block of lots.
	var d := SimConstruction.create_done(w, town, "cottage", t + Vector2i(2, 2), 0, 1)
	var pair := SimHomes.join_preview(w, [c.id, d.id])
	assert_true(bool(pair["ok"]), "second pair")
	SimHomes.join(w, [c.id, d.id])
	var block := SimHomes.join_preview(w, [a.id, c.id])
	assert_true(bool(block["ok"]), "a block of four lots: %s" % block)
	SimHomes.join(w, [a.id, c.id])
	assert_eq(a.lots.size(), 4, "four lots")
	assert_true(SimHomes.is_block(a), "a 2x2 block")
	assert_eq(SimHomes.join_preview(w, [a.id, far.id])["code"], "join_too_big", "at most four lots")
	# Upgrades as one building and survives save/load.
	var d2 := SimCodec.to_dict(w)
	var w2 := SimCodec.from_dict(d2)
	var a2: Structure = w2.structures[a.id]
	assert_eq(a2.lots, a.lots, "lots saved")
	assert_eq(a2.footprint, a.footprint, "footprint saved")
	assert_eq(SimHomes.capacity(a2), SimHomes.capacity(a), "same capacity after loading")


# --- Chains, deposits, coins ---------------------------------------------------

func test_brick_chain_keeps_clay_inside_the_chain() -> void:
	town.tier = Town.Tier.TOWN
	_know("brick_kilns")
	var pit := SimSetup.place_done(w, town, "clay_pit", town.center, 40)
	var works := SimSetup.place_done(w, town, "brickworks", town.center, 30)
	if pit == null:
		# This site has no clay deposit in reach: clay can't be dug here.
		var spot := SimSetup.find_spot(w, town, "clay_pit", town.center, 40)
		assert_false(bool(spot["ok"]), "only placeable at a clay deposit")
		return
	assert_true(works != null, "brickworks placed")
	_staff(pit)
	_staff(works)
	town.stock["wood"] = 200
	Sim.run(w, World.TICKS_PER_DAY)
	assert_true(int(town.stats.get("made_clay", 0)) > 0, "clay was dug")
	assert_true(int(town.stats.get("made_bricks", 0)) > 0, "bricks were fired")
	assert_false(town.stock.has("clay"), "clay never enters the materials")
	assert_false(SimCatalog.GOODS.has("clay"), "clay is no material")
	assert_true(SimCatalog.GOODS.size() <= 8, "at most eight materials")
	assert_true(SimCatalog.GOODS.has("bricks") and SimCatalog.GOODS.has("goods"), "bricks and goods are materials")


## Chain buildings stand only at a deposit of their kind (economy.md §6b.1,
## the co-op resource sites replaced the first terrain rule).
func test_deposits_need_fitting_terrain() -> void:
	var dry := Vector2i(-1, -1)
	var wet := Vector2i(-1, -1)
	for y in range(8, w.size - 8, 3):
		for x in range(8, w.size - 8, 3):
			var ok := SimDeposits.site_ok(w, "clay", Vector2i(x, y), Vector2i(3, 3))
			if ok and wet.x < 0:
				wet = Vector2i(x, y)
			elif not ok and dry.x < 0:
				dry = Vector2i(x, y)
	assert_true(dry.x >= 0 and wet.x >= 0, "the valley has clay deposits and land without")
	assert_eq(SimDeposits.site_ok(w, "ore", dry, Vector2i(3, 3)), SimDeposits.grade_near(w, "ore", dry, Vector2i(3, 3)) > 0,
		"ore follows the ore deposits")
	for b in ["clay_pit", "iron_mine", "sand_pit", "coal_mine"]:
		assert_true(SimDeposits.KINDS.has(str(SimCatalog.building(b).get("needs_nearby", ""))), "%s needs a deposit" % b)


func test_coins_for_building_upkeep_and_research() -> void:
	town.tier = Town.Tier.MARKET_TOWN
	var m := SimSetup.place_done(w, town, "market", town.center, 20)
	_staff(m)
	w.cache.erase("market_%d" % town.id)
	assert_true(SimCoins.active(w, town), "coins count once the market runs")
	town.treasury = 200
	SimEconomy.reconcile(w)
	town.stock["wood"] = 200
	town.stock["stone"] = 200
	town.stock["tools"] = 20
	var fee := SimCoins.build_fee(w, town, "healer")
	assert_true(fee > 0, "builders' fee for a healer")
	assert_eq(SimCoins.build_fee(w, town, "cottage"), 0, "homes cost materials only")
	var spot := SimSetup.find_spot(w, town, "healer", town.center, 24)
	var res := SimCommands.execute(w, 1, {"type": "place_blueprint", "building": "healer", "tile": spot["tile"], "rotation": spot["rotation"], "town": town.id})
	assert_true(bool(res["ok"]), "placed")
	assert_eq(town.treasury, 200 - fee, "fee paid")
	SimCommands.execute(w, 1, {"type": "cancel_blueprint", "structure": int(res["id"])})
	assert_eq(town.treasury, 200, "cancelled: fee back")
	SimSetup.place_done(w, town, "healer", town.center, 24)
	var due := SimCoins.upkeep_per_day(w, town)
	assert_true(due > 0, "services cost upkeep")
	SimCoins.daily(w, town)
	assert_eq(town.treasury, 200 - due, "upkeep paid")
	town.treasury = 0
	SimEconomy.reconcile(w)
	SimCoins.daily(w, town)
	assert_true(SimCoins.paused(w, town), "an empty treasury closes the services")
	SimEconomy.update_alerts(w, town)
	var ids: Array = []
	for a in town.alerts:
		ids.append(a["id"])
	assert_has(ids, "upkeep", "with a clear alert")
	town.treasury = 100
	SimEconomy.reconcile(w)
	SimCoins.daily(w, town)
	assert_false(SimCoins.paused(w, town), "paid again: services reopen")
	town.tier = Town.Tier.TOWN
	assert_true(SimProgress.coins_for_tech(w, town, "brick_kilns") > 0, "research costs coins with a market")
	assert_eq(SimEconomy.money_total(w), SimEconomy.money_expected(w), "the books balance")


func test_auto_upgrade_policy() -> void:
	town.tier = Town.Tier.MARKET_TOWN
	_know("timber_framing")
	var c := SimSetup.place_done(w, town, "cottage", town.center, 24)
	SimSetup.place_done(w, town, "well", c.entrance, 6)
	town.stock["wood"] = 200
	town.stock["stone"] = 200
	town.stock["tools"] = 20
	var cmd := {"type": "set_policy", "town": town.id, "policy": "auto_upgrade_homes", "value": true}
	assert_true(bool(SimCommands.execute(w, 1, cmd)["ok"]), "policy set")
	SimHomes.daily(w, town)
	var upgrading := 0
	for sid in SimTowns.index(w, town.id)["sites"]:
		if not (w.structures[sid] as Structure).upgrade_from.is_empty():
			upgrading += 1
	assert_true(upgrading >= 1 and upgrading <= SimCatalog.bali("homes.auto_upgrades_at_once", 2), "homes upgrade by themselves (%d)" % upgrading)
