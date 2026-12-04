extends TestCase
## Construction: blueprints consume exactly the catalog cost from the town
## stock, pass through the stages and finish; cancel and demolish refund.

const AREAS := ["sim"]

var w: World
var town: Town


func before_each() -> void:
	w = SimSetup.start_new_world(192, 21, "solo", [1], "wagon")
	town = w.towns[World.sorted_ids(w.towns)[0]]


func _place(building: String) -> Structure:
	var spot := SimSetup.find_spot(w, town, building, town.center, 20)
	assert_true(bool(spot["ok"]), "spot for %s" % building)
	var res := SimCommands.execute(w, 1, {"type": "place_blueprint", "building": building, "tile": spot["tile"], "rotation": spot["rotation"], "town": town.id})
	assert_true(bool(res["ok"]), "placed %s: %s" % [building, res])
	return w.structures[int(res["id"])]


func _run_until(s: Structure, max_ticks: int) -> Array[int]:
	var stages: Array[int] = []
	var t := 0
	while t < max_ticks and s.state != Structure.State.DONE:
		Sim.step(w)
		t += 1
		if stages.is_empty() or stages[stages.size() - 1] != s.stage:
			stages.append(s.stage)
	return stages


func test_cottage_consumes_exact_cost_and_finishes() -> void:
	var before := town.stock.duplicate()
	var s := _place("cottage")
	var rev := w.structures_revision
	var stages := _run_until(s, 3 * World.TICKS_PER_DAY)
	assert_eq(s.state, Structure.State.DONE, "finished within 3 days (%s, progress %.2f)" % [SimConstruction.status_text(w, s), s.progress])
	assert_eq(s.stage, 3, "final stage")
	assert_true(stages.has(1) and stages.has(2), "passed foundation and frame: %s" % [stages])
	assert_true(w.structures_revision > rev, "revision bumped")
	var cost := SimConstruction.cost_of(s)
	for g in ["wood", "stone", "tools"]:
		var used := int(before.get(g, 0)) - SimTowns.stock(town, g)
		assert_eq(used, int(cost.get(g, 0)), "used exactly the %s cost" % g)
		assert_eq(int(s.delivered.get(g, 0)), int(cost.get(g, 0)), "delivered == cost for %s" % g)
	assert_true(s.incoming.is_empty(), "no reservations left")
	# The finished home takes a household within the hour.
	Sim.run(w, 61)
	var housed := 0
	for hid in w.households:
		if (w.households[hid] as Household).home_id == s.id:
			housed += 1
	assert_eq(housed, 1, "one household moved in")


func test_shortage_stops_progress_at_material_share() -> void:
	town.stock["stone"] = 3
	town.policies["auto_trade"] = false   # no traveling trader buying the stone
	var s := _place("shrine")   # (cottages cost no stone since the stage 7-10 balance pass)
	# Build until the materials run out: at least a day, longer when the
	# builders need the next morning (that depends on the generated valley).
	# No fieldstones gathered by hand meanwhile (a stuck site's way out after
	# a day, economy.gd scavenge): this test is about the material cap.
	var t := 0
	while t < 3 * World.TICKS_PER_DAY and (t < World.TICKS_PER_DAY or SimConstruction.has_work(w, town, s)):
		town.econ["stuck_stone"] = w.tick
		Sim.step(w)
		t += 1
	assert_true(s.state != Structure.State.DONE, "can't finish without stone")
	assert_true(s.progress <= SimConstruction.material_fraction(s) + 0.0001, "progress capped by materials")
	assert_eq(int(s.delivered.get("stone", 0)), 3, "all stone delivered")
	assert_eq(SimTowns.stock(town, "stone"), 0, "stock emptied, never negative")
	assert_true(SimConstruction.status_text(w, s).begins_with("Waiting for"), "readable shortage: %s" % SimConstruction.status_text(w, s))
	# More stone arrives: the site finishes.
	town.stock["stone"] = 10
	_run_until(s, 2 * World.TICKS_PER_DAY)
	assert_eq(s.state, Structure.State.DONE, "finished after the delivery")
	assert_eq(SimTowns.stock(town, "stone"), 10 - (int(SimConstruction.cost_of(s)["stone"]) - 3), "used exactly the rest")


func test_cancel_refunds_delivered_materials() -> void:
	var s := _place("cottage")
	var total_before := SimTowns.stock(town, "wood")
	var t := 0
	while int(s.delivered.get("wood", 0)) == 0 and t < World.TICKS_PER_DAY:
		Sim.step(w)
		t += 1
	assert_true(int(s.delivered.get("wood", 0)) > 0, "some wood delivered")
	var res := SimCommands.execute(w, 1, {"type": "cancel_blueprint", "structure": s.id})
	assert_true(bool(res["ok"]), "cancelled")
	# Haulers already carrying wood bring it back when they arrive.
	Sim.run(w, 240)
	var carried := 0
	for pid in w.people:
		var p: Person = w.people[pid]
		if p.carry_good == "wood":
			carried += p.carry_amount
	assert_eq(SimTowns.stock(town, "wood") + carried, total_before, "all wood back in stock")


func test_demolish_refunds_half_and_evicts() -> void:
	var s := _place("cottage")
	_run_until(s, 3 * World.TICKS_PER_DAY)
	Sim.run(w, 61)
	var wood := SimTowns.stock(town, "wood")
	var res := SimCommands.execute(w, 1, {"type": "demolish", "structure": s.id})
	assert_true(bool(res["ok"]), "demolished")
	assert_eq(SimTowns.stock(town, "wood"), wood + int(SimConstruction.cost_of(s).get("wood", 0)) / 2, "half the wood back")
	assert_false(w.structures.has(s.id), "removed")
	for hid in w.households:
		assert_true((w.households[hid] as Household).home_id != s.id, "household evicted")
	assert_eq(w.structure_at(s.tile.x, s.tile.y), null, "tiles free again")


func test_road_and_field_change_ground() -> void:
	var road := _place("road_dirt")
	var field := _place("farm_field")
	var rev := w.terrain_revision
	_run_until(field, 2 * World.TICKS_PER_DAY)
	_run_until(road, World.TICKS_PER_DAY)
	assert_eq(field.state, Structure.State.DONE, "field done")
	assert_eq(w.ground[w.index(field.tile.x, field.tile.y)], World.Ground.FIELD, "field ground")
	assert_eq(w.ground[w.index(road.tile.x, road.tile.y)], World.Ground.ROAD_DIRT, "road ground")
	assert_true(w.terrain_revision > rev, "terrain revision bumped")


func test_construction_clears_trees() -> void:
	town.radius = 40
	var spot := Vector2i(-1, -1)
	var trees := w.tree_mask()
	for y in range(town.center.y - 30, town.center.y + 30):
		for x in range(town.center.x - 30, town.center.x + 30):
			if trees[w.index(x, y)] != 0 and bool(SimCommands.check_placement(w, town, "garden", Vector2i(x, y), 0)["ok"]):
				spot = Vector2i(x, y)
				break
		if spot.x >= 0:
			break
	if spot.x < 0:
		return
	var nature := w.nature_revision
	var res := SimCommands.execute(w, 1, {"type": "place_blueprint", "building": "garden", "tile": spot, "town": town.id})
	var s: Structure = w.structures[int(res["id"])]
	_run_until(s, World.TICKS_PER_DAY)
	assert_eq(s.state, Structure.State.DONE, "garden done")
	assert_true(w.nature_revision > nature, "nature revision bumped")
	for dy in s.footprint.y:
		for dx in s.footprint.x:
			assert_eq(w.tree_mask()[w.index(spot.x + dx, spot.y + dy)], 0, "no tree under the garden")


func test_bridge_placement_rules() -> void:
	town.tier = Town.Tier.VILLAGE
	town.radius = w.size
	var water := Vector2i(-1, -1)
	var inland := Vector2i(-1, -1)
	for y in range(2, w.size - 2):
		for x in range(2, w.size - 2):
			if w.ground[w.index(x, y)] != World.Ground.WATER or w.structure_at(x, y) != null:
				continue
			var bank := false
			var all_water := true
			for o: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var t := Vector2i(x, y) + o
				if w.ground[w.index(t.x, t.y)] != World.Ground.WATER or w.structure_at(t.x, t.y) != null:
					bank = true
					all_water = false
			if bank and water.x < 0:
				water = Vector2i(x, y)
			if all_water and inland.x < 0:
				inland = Vector2i(x, y)
	assert_true(water.x >= 0, "a bank tile")
	assert_eq(str(SimCommands.check_placement(w, town, "bridge", town.center + Vector2i(3, 3), 0)["code"]) in ["needs_water", "occupied", "outside_territory", "other_territory"], true, "not on land")
	if inland.x >= 0:
		assert_eq(str(SimCommands.check_placement(w, town, "bridge", inland, 0)["code"]), "bridge_unanchored", "must start at a bank")
	var res := SimCommands.check_placement(w, town, "bridge", water, 0)
	assert_true(bool(res["ok"]), "bridge from the bank: %s" % res)
	var s := SimConstruction.create_done(w, town, "bridge", water, 0, 1)
	assert_eq(w.ground[w.index(water.x, water.y)], World.Ground.WATER, "the water stays")
	var nav := SimNav.for_town(w, town.id)
	if nav.contains(water):
		assert_true(nav.is_walkable(w, water), "walkable")
	SimCommands.execute(w, 1, {"type": "demolish", "structure": s.id})
	assert_eq(w.ground[w.index(water.x, water.y)], World.Ground.WATER, "demolishing leaves water")


func test_upgrade_cottage_to_house_in_place() -> void:
	var s := _place("cottage")
	_run_until(s, 3 * World.TICKS_PER_DAY)
	Sim.run(w, 61)
	var hh_id := 0
	for hid in w.households:
		if (w.households[hid] as Household).home_id == s.id:
			hh_id = hid
	assert_true(hh_id != 0, "a family lives there")
	var cmd := {"type": "upgrade", "structure": s.id}
	assert_eq(str(SimCommands.execute(w, 1, cmd)["code"]), "locked", "houses come with the market town")
	town.tier = Town.Tier.MARKET_TOWN
	assert_eq(str(SimCommands.execute(w, 1, cmd)["code"]), "needs_tech", "and timber framing")
	SimProgress.research_rw(town)["done"].append("timber_framing")
	if not bool(SimCoverage.home(w, s.id).get("water", false)):
		assert_eq(str(SimCommands.execute(w, 1, cmd)["code"]), "needs_services", "a house needs water nearby")
		SimSetup.place_done(w, town, "well", s.entrance, 8)
	town.stock["wood"] = 200
	town.stock["stone"] = 200
	town.stock["tools"] = 20
	town.policies["auto_trade"] = false   # no trader selling the surplus meanwhile
	var before := town.stock.duplicate()
	var fp := s.footprint
	var tile := s.tile
	var beds := SimHomes.beds(s)
	var res := SimCommands.execute(w, 1, cmd)
	assert_true(bool(res["ok"]), "upgrade accepted: %s" % res)
	assert_eq(s.type, "cottage", "the lot keeps its type")
	assert_eq(s.level, 2, "level 2 is being built")
	assert_eq(s.state, Structure.State.BUILDING, "under construction")
	assert_eq((w.households[hh_id] as Household).home_id, s.id, "the family stays")
	assert_eq(str(SimCommands.execute(w, 1, cmd)["code"]), "busy_upgrading", "one upgrade at a time")
	var cost := SimHomes.upgrade_cost(s, 2)
	_run_until(s, 4 * World.TICKS_PER_DAY)
	assert_eq(s.state, Structure.State.DONE, "upgrade finished")
	assert_eq(s.upgrade_from, "", "no longer upgrading")
	for g in cost:
		assert_eq(int(before[g]) - SimTowns.stock(town, g), int(cost[g]), "paid the upgrade's %s" % g)
	assert_eq(s.footprint, fp, "the footprint never changes")
	assert_eq(s.tile, tile, "nor the lot")
	assert_true(SimHomes.beds(s) > beds, "more beds (%d -> %d)" % [beds, SimHomes.beds(s)])


func test_cancel_upgrade_restores_and_paved_road() -> void:
	town.tier = Town.Tier.TOWN   # paved roads are a Town building
	SimProgress.research_rw(town)["done"].append("stone_paving")
	var road := _place("road_dirt")
	_run_until(road, World.TICKS_PER_DAY)
	town.stock["stone"] = 50
	var res := SimCommands.execute(w, 1, {"type": "upgrade", "structure": road.id, "building": "road_paved"})
	assert_true(bool(res["ok"]), "pave a dirt road: %s" % res)
	assert_eq(road.type, "road_paved", "paving")
	assert_true(bool(SimCommands.execute(w, 1, {"type": "cancel_blueprint", "structure": road.id})["ok"]), "cancel the upgrade")
	assert_true(w.structures.has(road.id), "the road is still there")
	assert_eq(road.type, "road_dirt", "back to dirt")
	assert_eq(road.state, Structure.State.DONE, "finished again")
	SimCommands.execute(w, 1, {"type": "upgrade", "structure": road.id, "building": "road_paved"})
	_run_until(road, World.TICKS_PER_DAY)
	assert_eq(road.state, Structure.State.DONE, "paved")
	assert_eq(w.ground[w.index(road.tile.x, road.tile.y)], World.Ground.ROAD_PAVED, "paved ground")
	assert_eq(str(SimCommands.execute(w, 1, {"type": "upgrade", "structure": road.id, "building": "house"})["code"]), "cannot_upgrade")


func test_move_household_rules() -> void:
	var a := _place("cottage")
	var b := _place("cottage")
	_run_until(a, 3 * World.TICKS_PER_DAY)
	_run_until(b, 3 * World.TICKS_PER_DAY)
	Sim.run(w, 61)
	var hh: Household = null
	for hid in World.sorted_ids(w.households):
		if (w.households[hid] as Household).home_id != 0:
			hh = w.households[hid]
			break
	var other := b if hh.home_id == a.id else a
	var occupied_by_other := false
	for hid in w.households:
		if (w.households[hid] as Household).home_id == other.id and hid != hh.id:
			occupied_by_other = true
	var cmd := {"type": "move_household", "household": hh.id, "home": hh.home_id}
	assert_eq(str(SimCommands.execute(w, 1, cmd)["code"]), "same_home")
	cmd["home"] = 99999
	assert_eq(str(SimCommands.execute(w, 1, cmd)["code"]), "not_a_home")
	cmd["household"] = 99999
	assert_eq(str(SimCommands.execute(w, 1, cmd)["code"]), "no_household")
	cmd = {"type": "move_household", "household": hh.id, "home": other.id}
	if occupied_by_other:
		assert_eq(str(SimCommands.execute(w, 1, cmd)["code"]), "no_room", "a cottage holds one household")
		var spot := SimSetup.find_spot(w, town, "cottage", town.center, town.radius)
		other = SimConstruction.create_done(w, town, "cottage", spot["tile"], spot["rotation"], 1)
		cmd["home"] = other.id
	var res := SimCommands.execute(w, 1, cmd)
	assert_true(bool(res["ok"]), "moved: %s" % res)
	assert_eq(hh.home_id, other.id, "new home")
	assert_eq(SimEvents.count(w, "moved_home"), 1, "event")
	assert_eq(Session_perm("move_household"), "build", "NET permission")


func Session_perm(t: String) -> String:
	var s: GDScript = load("res://src/autoload/session.gd")
	return str(s.permission_for({"type": t}))


## 0.3.0 playtest: a town of 188 still had the wagon's single builder. The
## crew grows with the town while there is something to build, first from
## people without a job, then from the fullest workplace, and shrinks back
## to the base after a day without sites.
func test_builder_crew_grows_with_the_town_and_shrinks_when_idle() -> void:
	for i in 12:
		SimSetup._add_family(w, town, 2, 0)
	var n := SimTowns.residents(w, town.id).size()
	var target := SimTowns.crew_target(w, town)
	assert_eq(target, mini(10, 2 + n / 25), "target from %d residents" % n)
	assert_true(target > 2, "a bigger town wants more builders")
	# Full employment: everyone without a job works at a woodcutter.
	var wc := SimSetup.place_done(w, town, "woodcutter", town.center + Vector2i(8, 0), 30)
	for pid in SimTowns.residents(w, town.id):
		var p: Person = w.people[pid]
		if p.stage == Person.Stage.ADULT and p.profession != "builder":
			p.workplace_id = wc.id
			p.profession = "woodcutter"
	town.food_days = 20.0
	_place("road_dirt")
	for h in target + 2:
		SimTowns.staff_crew(w, town)
		w.tick += World.TICKS_PER_HOUR
	assert_eq(SimTowns.builder_count(w, town.id), target, "the crew filled up to %d, one an hour" % target)
	assert_true(SimTowns.workers_of(w, wc.id) > 0, "the woodcutter keeps workers")
	# Nothing left to build: after a day, back to the base one an hour.
	for sid in (SimTowns.index(w, town.id)["sites"] as Array).duplicate():
		SimCommands.execute(w, 1, {"type": "cancel_blueprint", "structure": sid, "town": town.id})
	for h in 24 + target + 2:
		w.cache.clear()
		SimTowns.staff_crew(w, town)
		w.tick += World.TICKS_PER_HOUR
	w.cache.clear()
	assert_eq(SimTowns.builder_count(w, town.id), SimCatalog.bali("construction.crew.base", 2), "back to the base crew")
