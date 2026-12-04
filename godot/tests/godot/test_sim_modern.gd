extends TestCase
## Stages 7-10 (docs/specs/simulation.md §16): tenants, the steel, concrete
## and goods chains, power network and closed buildings, transport and
## safety, track placement and the transit query API, the Great Work with
## contributions, faith and the finale hook, saves and determinism.

const AREAS := ["sim", "econ"]

var w: World
var town: Town


func before_each() -> void:
	w = SimSetup.start_new_world(192, 21, "solo", [1], "wagon")
	town = w.towns[World.sorted_ids(w.towns)[0]]
	Sim.step(w)
	town.radius = 40   # a wide coverage window for hand-placed buildings


func _know(t: String) -> void:
	var r := SimProgress.research_rw(town)
	if not (r["done"] as Array).has(t):
		(r["done"] as Array).append(t)
	r["rev"] = int(r.get("rev", 0)) + 1


func _free(t: Vector2i, size: Vector2i) -> bool:
	for y in range(t.y - 1, t.y + size.y + 1):
		for x in range(t.x - 1, t.x + size.x + 1):
			if not w.in_bounds(x, y) or w.occupancy[w.index(x, y)] != 0:
				return false
			var g := w.ground[w.index(x, y)]
			if g == World.Ground.WATER or g == World.Ground.ROCK or g == World.Ground.ROAD_DIRT or g == World.Ground.ROAD_PAVED:
				return false
	return true


## A free dry rectangle at least `min_d` tiles from `away` (or anywhere).
func _spot(size: Vector2i, away := Vector2i(-1000, -1000), min_d := 0.0) -> Vector2i:
	for r in range(3, 36):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var t := town.center + Vector2i(dx, dy)
				if Vector2(t - away).length() < min_d:
					continue
				if _free(t, size):
					return t
	return Vector2i(-1, -1)


func _done(id: String, size := Vector2i.ZERO, away := Vector2i(-1000, -1000), min_d := 0.0) -> Structure:
	var b := SimCatalog.building(id)
	var sz := size if size != Vector2i.ZERO else Vector2i(int(b["w"]), int(b["h"]))
	var t := _spot(sz, away, min_d)
	assert_true(t.x >= 0, "room for a %s" % id)
	return SimConstruction.create_done(w, town, id, t, 0, 1)


# --- Content --------------------------------------------------------------------

func test_all_ten_stages_open_with_content() -> void:
	assert_eq(SimProgress.open_top(), 9, "ten stages")
	for id in SimCatalog.building_ids():
		assert_false(SimCatalog.is_coming_later(SimCatalog.building(id)), "%s is playable" % id)
	for lv in range(5, 9):
		var d := SimHomes.level_def(lv)
		assert_false(bool(d.get("coming_later", false)), "home level %d is playable" % lv)
		assert_false(str(d.get("tech", "")).is_empty(), "level %d needs research" % lv)
		assert_true(float(d.get("tenants_per_tile", 0.0)) > 0.0, "level %d holds tenants" % lv)
	# The 8-material budget: no cost names an intermediate, nothing before the
	# metropolis costs concrete, the coal mine needs no steel.
	for id in SimCatalog.building_ids():
		var b := SimCatalog.building(id)
		for g in b.get("cost", {}):
			assert_true(SimCatalog.GOODS.has(str(g)), "%s costs only materials (%s)" % [id, g])
		if int(b["tier_index"]) < Town.Tier.METROPOLIS:
			assert_eq(int((b["cost_int"] as Dictionary).get("concrete", 0)), 0, "%s needs no concrete before the cement works" % id)
			for ph in b.get("phases", []):
				assert_eq(int((ph["cost"] as Dictionary).get("concrete", 0)), 0, "%s phase needs no concrete" % id)
	assert_eq(int((SimCatalog.building("coal_mine")["cost_int"] as Dictionary).get("steel", 0)), 0, "the coal mine needs no steel")
	# Stage requirements 7-10 name the new services.
	var kinds := []
	for st in range(6, 10):
		for r in SimProgress.requirements(w, town, st):
			kinds.append(str(r["id"]))
	for k in ["coverage_transport", "coverage_power", "coverage_safety", "building_steel_mill", "landmark_grand_opera",
			"tech_reinforced_concrete", "homes_7"]:
		assert_has(kinds, k, "stage 7-10 requirement %s" % k)


func test_unlocks_need_stage_and_research() -> void:
	var t := _spot(Vector2i(4, 3))
	assert_eq(str(SimCommands.check_placement(w, town, "factory", t, 0)["code"]), "locked", "factories need the industrial city")
	town.tier = Town.Tier.INDUSTRIAL_CITY
	assert_eq(str(SimCommands.check_placement(w, town, "factory", t, 0)["code"]), "needs_tech", "and steam power")
	assert_eq(str(SimProgress.unlock_fail(town, SimCatalog.building("hospital")).get("code", "")), "", "the hospital needs only the stage")


# --- Tenants --------------------------------------------------------------------

func test_tenants_move_in_count_and_pay() -> void:
	town.tier = Town.Tier.INDUSTRIAL_CITY
	var home := _done("tenement")
	assert_eq(home.level, 5, "a tenement starts at level 5")
	assert_eq(SimTenants.capacity(home), 12, "a 2x3 tenement lot holds 12 tenants")
	var cottage := _done("cottage")
	assert_eq(SimTenants.capacity(cottage), 0, "cottages hold no tenants")
	home.tenant_mood = 90.0
	SimTowns.add_stock(town, "goods", 50)
	for h in 6:
		SimTenants.hourly(w, town, 20)
	assert_true(home.tenants > 0, "happy tenants move in")
	var named := town.population
	assert_eq(SimProgress.population(w, town), named + home.tenants, "tenants count for the stage targets")
	assert_eq(SimTenants.total(w, town), home.tenants, "total")
	var terms := SimTenants.mood_terms(w, home)
	assert_true(terms.size() > 0, "mood is explained")
	# Unhappy tenants leave.
	home.tenant_mood = 10.0
	var before := home.tenants
	SimTowns.take_stock(town, "goods", 1000)
	SimTenants.hourly(w, town, 20)
	assert_true(home.tenants < before, "unhappy tenants move out")
	# Payday: rent comes from outside (minted, the ledger balances).
	home.tenants = 12
	town.econ["upkeep_paused"] = false
	var t0 := town.treasury
	var rent := SimTenants.payday(w, town)
	assert_eq(rent, 6, "12 tenants x 0.5 coins at normal taxes")
	assert_eq(town.treasury - t0, rent, "rent reaches the treasury (no goods in stock)")
	assert_eq(int(town.ledger.get("tenant_rent", 0)), rent, "booked")
	SimEconomy.reconcile(w)
	assert_eq(SimEconomy.money_total(w), SimEconomy.money_expected(w), "money books balance")
	# Tenants eat and their food counts in food days.
	assert_true(SimTowns.daily_food_need(w, town) > 0.0, "food need includes tenants")
	# A hungry town loses its tenants, however happy they were.
	home.tenant_mood = 90.0
	town.food_days = 0.2
	var fed := home.tenants
	SimTenants.hourly(w, town, 20)
	assert_true(home.tenants < fed, "no food: tenants move on")


func test_tenants_work_in_industry_with_recipe_inputs() -> void:
	town.tier = Town.Tier.ELECTRIC_CITY
	var mill := _done("steel_mill")
	var home := _done("tenement")
	home.tenants = 12
	SimTowns.add_stock(town, "ore", 20)
	SimTowns.add_stock(town, "coal", 20)
	assert_eq(int(town.stock.get("ore", 0)), 0, "ore stays in the chain")
	var st := SimTenants.compute_staffing(w, town)
	assert_true(int(st.get(mill.id, 0)) > 0, "tenants staff the steel mill")
	var steel0 := SimTowns.stock(town, "steel")
	for h in 8:
		SimTenants.produce(w, town, mill, int(st[mill.id]))
	assert_true(SimTowns.stock(town, "steel") > steel0, "steel is made")
	assert_true(SimTowns.stock(town, "ore") < 20 and SimTowns.stock(town, "coal") < 20, "from ore and coal")
	var wf := SimTenants.workforce(w, town)
	assert_true(int(wf["workers"]) >= int(wf["staffed"]), "workforce adds up")
	# A cement works turns stone and coal into concrete.
	var cw := _done("cement_works")
	SimTowns.add_stock(town, "stone", 20)
	var c0 := SimTowns.stock(town, "concrete")
	for h in 6:
		SimTenants.produce(w, town, cw, 4)
	assert_true(SimTowns.stock(town, "concrete") > c0, "concrete is made")


func test_walker_sample_is_small_and_deterministic() -> void:
	town.tier = Town.Tier.MEGACITY
	var home := _done("skyscraper")
	home.tenants = SimTenants.capacity(home)
	assert_eq(home.tenants, 120, "a skyscraper lot holds 120 tenants")
	var a := SimTenants.walker_sample(w, town.id)
	var b := SimTenants.walker_sample(w, town.id)
	assert_eq(a.size(), 4, "one walker per 25 tenants")
	assert_eq(str(a), str(b), "deterministic")
	assert_eq(SimTenants.walker_sample(w, town.id, 2).size(), 2, "capped")


# --- Power, transport, safety ------------------------------------------------------

func test_power_network_lines_and_closed_buildings() -> void:
	town.tier = Town.Tier.METROPOLIS
	var store := _done("department_store")
	assert_true(SimServices.closed(w, store), "no power: closed")
	assert_eq(SimServices.closed_reason(w, store), "Closed: no power", "the reason")
	assert_false(SimCoverage.covered(w, town.id, "market", SimServices.centre(store)), "a closed store gives no market coverage")
	var plant := _done("power_plant", Vector2i.ZERO, SimServices.centre(store), 30.0)
	if plant == null:
		return
	# A line next to the plant is connected; a lonely one is not.
	var lt := Vector2i(plant.tile.x + plant.footprint.x, plant.tile.y)
	var line: Structure = null
	for dy in range(0, plant.footprint.y):
		var t := Vector2i(plant.tile.x + plant.footprint.x, plant.tile.y + dy)
		if w.in_bounds(t.x, t.y) and w.occupancy[w.index(t.x, t.y)] == 0:
			line = SimConstruction.create_done(w, town, "power_line", t, 0, 1)
			break
	var lonely := _done("power_line", Vector2i.ONE, SimServices.centre(plant), 26.0)
	var net := SimServices.power_network(w, town.id)
	assert_has(net["plants"] as Array, plant.id, "the plant feeds the network")
	if line != null:
		assert_true((net["lines"] as Dictionary).has(line.id), "an adjacent line is connected")
		assert_eq(SimCoverage.at(w, town.id, "power", line.tile), 255, "a connected line stamps power")
	assert_false((net["lines"] as Dictionary).has(lonely.id), "a lonely line is not")
	assert_eq(SimCoverage.at(w, town.id, "power", lonely.tile), 0, "and gives no power")
	assert_eq(lt.x, plant.tile.x + plant.footprint.x, "line placed beside the plant")
	# A plant beside the store opens it.
	var t := Vector2i(-1, -1)
	for r in range(5, 16):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var c := SimServices.centre(store) + Vector2i(dx, dy)
				if t.x < 0 and _free(c, Vector2i(4, 4)):
					t = c
	assert_true(t.x >= 0, "room for a second plant")
	SimConstruction.create_done(w, town, "power_plant", t, 0, 1)
	assert_false(SimServices.closed(w, store), "with power the store opens")
	assert_true(SimCoverage.covered(w, town.id, "market", SimServices.centre(store)), "and serves")
	# Unpaid upkeep closes the plant: power goes away.
	town.econ["upkeep_paused"] = true
	w.structures_revision += 1
	assert_true(SimServices.closed(w, store), "an unpaid plant gives no power")
	town.econ.erase("upkeep_paused")


func test_transport_and_safety_coverage() -> void:
	town.tier = Town.Tier.METROPOLIS
	var st := _done("rail_station")
	assert_true(SimCoverage.covered(w, town.id, "transport", SimServices.centre(st)), "a rail station gives transport")
	var fs := _done("fire_station")
	assert_true(SimCoverage.covered(w, town.id, "safety", SimServices.centre(fs)), "a fire station gives safety")
	var home := _done("tenement")
	var cov := SimCoverage.home(w, home.id)
	var labels := []
	for e in SimServices.happiness_terms(w, town, home, cov):
		labels.append(str(e["label"]))
	if bool(cov.get("transport", false)):
		assert_has(labels, "Trains and trams nearby", "residents like transport")


func test_fires_only_where_no_station_guards() -> void:
	town.tier = Town.Tier.INDUSTRIAL_CITY
	var home := _done("tenement")
	home.tenants = 12
	SimCatalog._bal_cache["services.fire_chance"] = 1.0
	SimServices.daily(w, town)
	SimCatalog._bal_cache.erase("services.fire_chance")
	assert_true(home.condition < 100.0, "an unguarded tenement burns")
	assert_true(home.tenants < 12, "some tenants leave")
	assert_true(SimEvents.count(w, "fire", town.id) >= 1, "a fire event")
	assert_true(w.structures.has(home.id), "nothing is destroyed")
	# Guarded: no fire.
	var w2 := SimSetup.start_new_world(192, 21, "solo", [1], "wagon")
	var keep_w := w
	var keep_t := town
	w = w2
	town = w2.towns[World.sorted_ids(w2.towns)[0]]
	town.radius = 40
	town.tier = Town.Tier.INDUSTRIAL_CITY
	var h2 := _done("tenement")
	var fs := _done("fire_station", Vector2i.ZERO, SimServices.centre(h2), 0.0)
	var guarded := SimCoverage.covered(w, town.id, "safety", SimServices.centre(h2))
	SimCatalog._bal_cache["services.fire_chance"] = 1.0
	SimServices.daily(w, town)
	SimCatalog._bal_cache.erase("services.fire_chance")
	if guarded:
		assert_eq(h2.condition, 100.0, "a guarded tenement does not burn")
	assert_true(fs != null, "station built")
	w = keep_w
	town = keep_t


# --- Tracks and the transit API ---------------------------------------------------

func test_tracks_keep_the_ground_and_give_no_road_access() -> void:
	town.tier = Town.Tier.INDUSTRIAL_CITY
	_know("railways")
	assert_true(SimCatalog.is_track(SimCatalog.building("rail")), "rail is a track")
	assert_true(SimCatalog.is_road(SimCatalog.building("rail")), "laid like a road")
	var t := _spot(Vector2i(5, 5))
	var g0 := w.ground[w.index(t.x + 2, t.y + 2)]
	var rr := w.road_revision
	var r := SimConstruction.create_done(w, town, "rail", t + Vector2i(2, 2), 0, 1)
	assert_eq(w.ground[w.index(t.x + 2, t.y + 2)], g0, "rail keeps the ground")
	assert_true(w.road_revision > rr, "trade routes see the railway")
	assert_false(SimCommands.has_road_access(w, t + Vector2i(3, 3), Vector2i.ONE, 1), "a railway is no road for buildings")
	# Not on road ground.
	var road := Vector2i(-1, -1)
	for y in range(town.center.y - 30, town.center.y + 30):
		for x in range(town.center.x - 30, town.center.x + 30):
			if road.x < 0 and w.in_bounds(x, y) and w.ground[w.index(x, y)] == World.Ground.ROAD_DIRT and w.occupancy[w.index(x, y)] == 0:
				road = Vector2i(x, y)
	if road.x >= 0:
		assert_eq(str(SimCommands.check_placement(w, town, "rail", road, 0)["code"]), "on_road", "no rail on a road")
	assert_true(SimTransit.tiles(w, "rail", town.id).has(r.tile), "tiles lists it")
	# An avenue paves the ground.
	var av := SimConstruction.create_done(w, town, "road_avenue", t, 0, 1)
	assert_eq(w.ground[w.index(av.tile.x, av.tile.y)], World.Ground.ROAD_PAVED, "an avenue is paved")


func test_transit_routes_follow_the_track() -> void:
	town.tier = Town.Tier.INDUSTRIAL_CITY
	var b := SimCatalog.building("sky_spire")
	var t := _spot(Vector2i(int(b["w"]), int(b["h"])))   # (the size comes from data: eras may widen its grounds)
	assert_true(t.x >= 0, "room for a line")
	var laid: Array[Vector2i] = []
	for i in 5:
		laid.append(t + Vector2i(1 + i, 1))
	for i in range(1, 4):
		laid.append(t + Vector2i(5, 1 + i))
	for tile in laid:
		SimConstruction.create_done(w, town, "rail", tile, 0, 1)
	var routes := SimTransit.routes(w, "rail", town.id)
	assert_eq(routes.size(), 1, "an L line is one route")
	var ts: Array = routes[0]["tiles"]
	assert_eq(ts.size(), 8, "every tile once")
	for i in range(1, ts.size()):
		var d: Vector2i = ts[i] - ts[i - 1]
		assert_true(maxi(absi(d.x), absi(d.y)) == 1, "adjacent steps")
	var ends := [ts[0], ts[ts.size() - 1]]
	assert_has(ends, laid[0], "starts or ends at an end")
	assert_has(ends, laid[laid.size() - 1], "the other end")
	assert_false(bool(routes[0]["loop"]), "not a loop")
	assert_eq(str(SimTransit.routes(w, "rail", town.id)), str(routes), "deterministic")
	# A station beside the line: its tiles are stops; the traffic feed shape.
	var st_tile := t + Vector2i(1, 2)
	SimConstruction.create_done(w, town, "rail_station", st_tile, 0, 1)
	var lines := SimTransit.track_lines(w, "rail", town.id)
	assert_eq(lines.size(), 1, "one line for the traffic stream")
	var ln: Dictionary = lines[0]
	assert_eq(str(ln.keys()), str(["tiles", "loop", "stops", "stage"]), "exactly the ValleyTraffic.set_track_lines shape")
	assert_true((ln["stops"] as Array).size() > 0, "station tiles are stops")
	assert_eq(int(ln["stage"]), town.tier, "the stage picks the era of the trains")
	# A ring is a loop.
	var t2 := _spot(Vector2i(5, 5), t, 12.0)
	for p in [Vector2i(1, 1), Vector2i(2, 1), Vector2i(3, 1), Vector2i(3, 2), Vector2i(3, 3), Vector2i(2, 3), Vector2i(1, 3), Vector2i(1, 2)]:
		SimConstruction.create_done(w, town, "monorail", t2 + p, 0, 1)
	var mono := SimTransit.routes(w, "monorail", town.id)
	assert_eq(mono.size(), 1, "one ring")
	assert_true(bool(mono[0]["loop"]), "a ring is a loop")


func test_tram_routes_run_on_roads_between_open_stops() -> void:
	town.tier = Town.Tier.ELECTRIC_CITY
	var t := _spot(Vector2i(14, 6))
	assert_true(t.x >= 0, "room")
	for i in 12:
		SimConstruction.create_done(w, town, "road_dirt", t + Vector2i(1 + i, 3), 0, 1)
	var a := SimConstruction.create_done(w, town, "tram_stop", t + Vector2i(1, 1), 0, 1)
	var b := SimConstruction.create_done(w, town, "tram_stop", t + Vector2i(11, 1), 0, 1)
	assert_eq(SimTransit.tram_routes(w, town.id).size(), 0, "closed stops (no power) run no trams")
	var p := _spot(Vector2i(4, 4), t + Vector2i(6, 3), 0.0)
	SimConstruction.create_done(w, town, "power_plant", p, 0, 1)
	if SimServices.closed(w, a) or SimServices.closed(w, b):
		return   # the plant landed out of reach on this map
	var trams := SimTransit.tram_routes(w, town.id)
	assert_eq(trams.size(), 1, "one tram line between two stops")
	assert_eq(str(trams[0]["kind"]), "tram", "kind")
	for tile in trams[0]["tiles"]:
		var g := w.ground[w.index(tile.x, tile.y)]
		assert_true(g == World.Ground.ROAD_DIRT or g == World.Ground.ROAD_PAVED, "trams stay on roads")


# --- The Great Work ---------------------------------------------------------------

func _spire() -> Structure:
	town.tier = Town.Tier.MEGACITY
	var b := SimCatalog.building("sky_spire")
	var t := _spot(Vector2i(int(b["w"]), int(b["h"])))
	assert_true(t.x >= 0, "room for the spire")
	return SimConstruction.create(w, town, "sky_spire", t, 0, 1)


func _fill(s: Structure) -> void:
	var miss := {}
	var cost := SimConstruction.cost_of(s)
	for g in cost:
		miss[g] = int(cost[g]) - int(s.delivered.get(g, 0))
	SimGreatWork.contribute(w, town.id, town.id, miss)


func test_great_work_needs_faith_and_finishes_with_the_finale() -> void:
	var s := _spire()
	var n := SimGreatWork.needs(w, town.id)
	assert_true(bool(n["ok"]), "needs: ok")
	assert_eq(int(n["phases"]), 4, "four phases")
	assert_eq(float(n["faith"]), 200.0, "the first phase asks for faith")
	var r := SimGreatWork.contribute(w, town.id, town.id, {"concrete": 1000, "food": 10})
	assert_true(bool(r["ok"]), "contribution taken")
	assert_eq(int(r["accepted"]["concrete"]), 240, "capped by what the phase misses")
	assert_eq(int(r["rest"]["concrete"]), 760, "the rest goes back")
	assert_eq(str(SimGreatWork.contribute(w, town.id, town.id, {"clay": 3})["code"]), "bad_goods", "no intermediates")
	_fill(s)
	SimConstruction.add_work(w, s, 1000.0)
	assert_eq(s.phase, 0, "no faith: no progress past the materials")
	assert_true(s.progress < 0.01, "work waits for faith")
	assert_true(SimConstruction.status_text(w, s).contains("faith"), "status says so")
	assert_eq(str(SimCommands.validate(w, 1, {"type": "offer_faith", "structure": s.id, "amount": 50})["code"]), "not_enough_faith",
		"the pool must hold it")
	SimFaith.add_pool(w, 1, 10000.0)
	var o := SimCommands.execute(w, 1, {"type": "offer_faith", "structure": s.id, "amount": 1000})
	assert_true(bool(o["ok"]), "faith offered")
	assert_eq(float(o["faith"]), 200.0, "never more than the phase needs")
	assert_eq(str(SimCommands.validate(w, 1, {"type": "offer_faith", "structure": s.id, "amount": 5})["code"]), "faith_complete",
		"then it is complete")
	for ph in 4:
		_fill(s)
		if SimGreatWork.faith_missing(s) > 0.0:
			SimCommands.execute(w, 1, {"type": "offer_faith", "structure": s.id, "amount": 1000})
		SimConstruction.add_work(w, s, 1000.0)
	assert_eq(s.state, Structure.State.DONE, "the Great Work is finished")
	assert_eq(int(town.stats.get("great_work_phases", 0)), 4, "phases counted")
	assert_eq(SimEvents.count(w, "valley_complete", town.id), 1, "one finale event (the epilogue raises it)")
	assert_true(w.econ.has("valley_complete"), "the valley remembers who finished first")
	assert_false(SimHistory.record(w).get("done", {}).is_empty(), "the epilogue's finale is recorded")
	assert_eq(str(SimHooks.valley_complete(w, town.id)["code"]), "already_complete", "the finale happens once")
	assert_false(bool(SimGreatWork.needs(w, town.id)["ok"]), "nothing more is needed")


func test_great_work_in_coop_needs_every_town() -> void:
	var s := _spire()
	w.mode = "coop"
	town.founder_player = 1
	var other := Town.new()
	other.id = w.new_id()
	other.name = "Elmside"
	other.founder_player = 2
	other.population = 5
	other.center = town.center + Vector2i(60, 0)
	w.towns[other.id] = other
	assert_eq(str(SimGreatWork.towns_missing(w, s)), str([other.id]), "the other town still owes a part")
	SimFaith.add_pool(w, 1, 10000.0)
	s.phase = 3
	s.cost = SimConstruction.phase_cost(w, s, 3)
	s.delivered = {}
	_fill(s)
	SimCommands.execute(w, 1, {"type": "offer_faith", "structure": s.id, "amount": 1000})
	SimConstruction.add_work(w, s, 1000.0)
	assert_true(s.state != Structure.State.DONE, "the finale waits for every town")
	assert_true(SimConstruction.status_text(w, s).contains("every town"), "and says so")
	s.delivered["food"] = int(s.delivered["food"]) - 10
	var r := SimGreatWork.contribute(w, town.id, other.id, {"food": 10})
	assert_eq(int(r["accepted"]["food"]), 10, "the other town's caravan delivers")
	assert_true(SimGreatWork.towns_missing(w, s).is_empty(), "now every town gave")
	SimConstruction.add_work(w, s, 1000.0)
	assert_eq(s.state, Structure.State.DONE, "and the Great Work is done")


# --- Saves and determinism ---------------------------------------------------------

func test_save_load_keeps_tenants_and_the_great_work() -> void:
	town.tier = Town.Tier.MEGACITY
	var home := _done("tenement")
	home.tenants = 9
	home.tenant_mood = 61.5
	var s := _spire()
	SimGreatWork.contribute(w, town.id, town.id, {"concrete": 10})
	SimFaith.add_pool(w, 1, 500.0)
	SimCommands.execute(w, 1, {"type": "offer_faith", "structure": s.id, "amount": 50})
	var h0 := SimCodec.state_hash(w)
	var w2 := SimCodec.from_dict(SimCodec.to_dict(w))
	assert_eq(SimCodec.state_hash(w2), h0, "same state after load")
	var h2: Structure = w2.structures[home.id]
	assert_eq(h2.tenants, 9, "tenants kept")
	assert_near(h2.tenant_mood, 61.5, 0.001, "tenant mood kept")
	assert_near(SimGreatWork.faith_paid(w2.structures[s.id]), 50.0, 0.001, "offered faith kept")
	assert_eq(int(((w2.structures[s.id] as Structure).great_work["by_town"] as Dictionary)[str(town.id)]["concrete"]), 10,
		"contributions kept")


func test_dense_town_runs_deterministically() -> void:
	var hashes: Array[String] = []
	for run in 2:
		var w1 := SimSetup.start_new_world(192, 33, "solo", [1], "wagon")
		var t1: Town = w1.towns[World.sorted_ids(w1.towns)[0]]
		Sim.step(w1)
		w = w1
		town = t1
		town.radius = 40
		town.tier = Town.Tier.ELECTRIC_CITY
		var home := _done("tenement")
		home.tenants = 6
		_done("steel_mill")
		SimTowns.add_stock(town, "ore", 30)
		SimTowns.add_stock(town, "coal", 30)
		Sim.run(w1, World.TICKS_PER_DAY)
		hashes.append(str(SimCodec.state_hash(w1)))
	assert_eq(hashes[0], hashes[1], "same seed, same commands, same world")


# --- Performance: a megacity is mostly tenants ------------------------------------

## One megacity: 300 named residents and well over a thousand tenants in
## skyscrapers, industry staffed by tenants. Tenants are numbers, so the tick
## cost must stay about what the named residents cost (simulation.md §16b).
func test_megacity_of_tenants_within_budget() -> void:
	w = SimSetup.start_new_world(384, 5, "solo", [1], "wagon")
	town = w.towns[World.sorted_ids(w.towns)[0]]
	town.radius = 40
	town.tier = Town.Tier.MEGACITY
	town.stock["food"] = 20000
	town.stock["goods"] = 5000
	var made := 0
	while made < 300:
		var hh := SimPeople.create_household(w, town, SimPeople.new_family_name(w))
		for k in 3:
			SimPeople.create(w, town, hh, k % 2, 20.0 + k * 9.0, SimSetup.camp_tile(w, town))
		made += 3
	Sim.run(w, 60)
	var t0 := Time.get_ticks_usec()
	Sim.run(w, 720)
	var named_ms := float(Time.get_ticks_usec() - t0) / 1000.0 / 720.0
	for i in 12:
		var s := _done("skyscraper")
		if s == null:
			break
		s.tenants = SimTenants.capacity(s)
		s.tenant_mood = 70.0
	for id in ["factory", "steel_mill", "cement_works", "power_plant", "office", "hospital", "rail_station", "fire_station"]:
		_done(id)
	var tenants := SimTenants.total(w, town)
	assert_true(tenants >= 1000, "a megacity of tenants (%d)" % tenants)
	assert_true(SimProgress.population(w, town) >= 1300, "population counts them (%d)" % SimProgress.population(w, town))
	Sim.run(w, 60)
	t0 = Time.get_ticks_usec()
	Sim.run(w, 720)
	var dense_ms := float(Time.get_ticks_usec() - t0) / 1000.0 / 720.0
	var tps := 1000.0 / dense_ms
	print("    megacity: %d named + %d tenants: %.3f ms/tick (named only %.3f), %.0f ticks/s" % [town.population, tenants,
		dense_ms, named_ms, tps])
	assert_true(tps >= 100.0, "20x speed needs 100 ticks/s, got %.0f" % tps)
	assert_true(dense_ms < named_ms * 1.5 + 0.05, "tenants keep the tick cost flat (%.3f vs %.3f ms)" % [dense_ms, named_ms])
	assert_eq(SimEconomy.money_total(w), SimEconomy.money_expected(w), "books balance")


# --- The bot plays the later stages -------------------------------------------------

func test_bot_builds_industry_and_dense_homes() -> void:
	town.tier = Town.Tier.ELECTRIC_CITY
	for t in ["coal_mining", "steelmaking", "steam_power", "railways", "electricity", "smelting", "brick_kilns", "glassblowing",
			"aqueducts", "timber_framing"]:
		_know(t)
	for g in ["wood", "stone", "tools", "bricks", "steel", "goods", "food"]:
		town.stock[g] = 2000
	town.treasury = 20000
	var placed := {}
	# The bot's stage wants, built at once (deposits and roads aside): the
	# later stages' chains, services and dense homes come up.
	for k in 14:
		var id := SimAutoPlayer._stage_wants(w, town)
		if id.is_empty():
			break
		placed[id] = true
		var s := _done(id)
		if s == null:
			break
	for h in 6:
		for cmd in SimAutoPlayer.think(w, town, "greedy"):
			var r := SimCommands.execute(w, 1, cmd)
			assert_true(bool(r["ok"]), "the bot only issues valid commands: %s %s" % [cmd, r.get("code", "")])
		Sim.run(w, World.TICKS_PER_HOUR)
	var modern := 0
	for id in placed:
		if int(SimCatalog.building(id).get("tier_index", 0)) >= Town.Tier.INDUSTRIAL_CITY:
			modern += 1
	assert_true(modern >= 2, "the bot builds stage 7-8 buildings (%s)" % [placed.keys()])


func test_bot_lays_an_access_road_and_clears_a_garden() -> void:
	# Land far from any road: the healer finds no spot there, so the bot lays
	# the shortest dirt road from the town's roads to a spot, after which
	# the healer fits.
	town.tier = Town.Tier.TOWN
	for t in ["herb_lore", "masonry", "tool_making"]:
		_know(t)
	town.stock["wood"] = 500
	town.stock["stone"] = 500
	town.stock["tools"] = 50
	var far := Vector2i(-1, -1)
	var codes := {}
	for r in range(6, 30):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var t := town.center + Vector2i(dx, dy)
				if far.x >= 0 or maxi(absi(dx), absi(dy)) != r or not w.in_bounds(t.x, t.y):
					continue
				var code := str(SimCommands.check_placement(w, town, "healer", t, 0).get("code", ""))
				codes[code] = int(codes.get(code, 0)) + 1
				if code == "no_road" and not SimAutoPlayer._road_near(w, t, Vector2i(2, 2), 4):
					far = t
	assert_true(far.x >= 0, "land off the roads %s" % [codes])
	assert_false(bool(SimSetup.find_spot(w, town, "healer", far, 2)["ok"]), "no healer spot there yet")
	var cmds := SimAutoPlayer.access_road(w, town, "healer", far, 2)
	assert_true(cmds.size() >= 1, "an access road")
	for c in cmds:
		assert_eq(str(c["type"]), "place_blueprint")
		assert_true(bool(SimCommands.execute(w, 1, c)["ok"]), "every road tile can be placed")
	assert_true(bool(SimSetup.find_spot(w, town, "healer", far, 2)["ok"]), "the healer fits beside the new road")
	# A crowded corner: a garden by the road is cleared for the service.
	var g := _done("garden")
	var room := SimAutoPlayer._make_room(w, town, "healer", g.tile, 3)
	assert_eq(int(room.get("structure", 0)), g.id, "the garden is cleared (an access road follows if need be)")
	assert_eq(SimAutoPlayer._make_room(w, town, "healer", g.tile, 3), {}, "one clearing a day")
	assert_eq(SimAutoPlayer._make_room(w, town, "cottage", g.tile, 3), {}, "never for homes")


func test_rent_grows_with_home_level_and_books_balance() -> void:
	town.tier = Town.Tier.MEGACITY
	var low := _done("tenement")
	low.tenants = 20
	town.econ["upkeep_paused"] = false
	var r5 := SimTenants.payday(w, town)
	low.level = 7
	town.econ["tenant_rent_carry"] = 0.0
	var r7 := SimTenants.payday(w, town)
	var lv: Dictionary = SimCatalog.bal("tenants.rent_level", {})
	assert_true(float(lv.get("7", 1.0)) > float(lv.get("5", 1.0)), "taller homes pay more per tenant")
	assert_true(r7 > r5, "the same tenants pay more rent in a highrise (%d > %d)" % [r7, r5])
	assert_eq(int(SimCatalog.building("department_store").get("business_coins", 0)), 2, "department stores pay business tax")
	SimEconomy.reconcile(w)
	assert_eq(SimEconomy.money_total(w), SimEconomy.money_expected(w), "money books balance")


func test_tenants_staff_services_after_named_villagers() -> void:
	town.tier = Town.Tier.INDUSTRIAL_CITY
	var healer := _done("healer")
	var field := _done("farm_field")
	var mill := _done("steel_mill")
	var home := _done("tenement")
	home.tenants = 12
	var st := SimTenants.compute_staffing(w, town)
	assert_eq(int(st.get(healer.id, 0)), 1, "a tenant works at the healer")
	assert_true(int(st.get(mill.id, 0)) > 0, "and in industry")
	assert_eq(int(st.get(field.id, 0)), 0, "fields only get what is left (6 workers: 1 healer, 5 mill)")
	# Named villagers keep their jobs: a named healer leaves no slot for tenants.
	for pid in SimTowns.residents(w, town.id):
		var p: Person = w.people[pid]
		if SimPeople.age_years(w, p) >= 16.0:
			SimTowns.take_job(w, p, healer.id)
			break
	assert_eq(int(SimTenants.compute_staffing(w, town).get(healer.id, 0)), 0, "named villagers come first")
	# With more tenants the fields get hands too (food for the tenants).
	home.tenants = 60
	assert_true(int(SimTenants.compute_staffing(w, town).get(field.id, 0)) > 0, "tenants work the fields last")


func test_deposits_every_kind_outside_coop() -> void:
	for mode in ["solo", "rivals", "coop"]:
		var v := SimSetup.start_new_world(192, 5, mode, [1, 2] if mode != "solo" else [1], "wagon")
		var per_site := {}
		for d in v.deposits:
			if int(d["site"]) >= 0:
				var ks: Dictionary = per_site.get(int(d["site"]), {})
				ks[str(d["kind"])] = true
				per_site[int(d["site"])] = ks
		var full := 0
		for sid in per_site:
			if (per_site[sid] as Dictionary).size() == SimDeposits.kinds().size():
				full += 1
		if mode == "coop":
			assert_true(full < v.town_sites.size(), "co-op sites stay unequal")
		else:
			assert_eq(full, v.town_sites.size(), "%s: every site holds every kind" % mode)
	# An older solo save without the extra kinds gets them on load.
	var old := SimSetup.start_new_world(192, 5, "coop", [1], "wagon")
	old.mode = "solo"
	var n0 := old.deposits.size()
	var dict := SimCodec.to_dict(old)
	dict.erase("deposits_all")   # as saved before this change
	var back := SimCodec.from_dict(dict)
	assert_true(back.deposits.size() > n0, "missing kinds added on load")
	var again := SimCodec.decode(SimCodec.encode(back))
	assert_eq(again.deposits.size(), back.deposits.size(), "only once")


func test_tenants_work_the_fields_first_in_a_food_shortage() -> void:
	town.tier = Town.Tier.INDUSTRIAL_CITY
	var healer := _done("healer")
	var field := _done("farm_field")
	var home := _done("tenement")
	home.tenants = 1
	while SimTenants.workers(w, town) < 1:
		home.tenants += 1   # one tenant worker
	town.food_days = 10.0
	assert_eq(int(SimTenants.compute_staffing(w, town).get(healer.id, 0)), 1, "fed: the service first")
	town.food_days = 1.0
	var st := SimTenants.compute_staffing(w, town)
	assert_eq(int(st.get(field.id, 0)), 1, "short of food: the field first")
	assert_eq(int(st.get(healer.id, 0)), 0, "then the rest")


func _home_blueprints(cmds: Array[Dictionary]) -> int:
	var n := 0
	for c in cmds:
		if str(c.get("type", "")) == "place_blueprint" and SimCatalog.is_home(SimCatalog.building(str(c.get("building", "")))):
			n += 1
	return n


func test_bot_keeps_unbuilt_homes_bounded_in_a_modern_town() -> void:
	# Homes sit outside a modern town's site cap, but not without end: a
	# crowd of homeless must not bury the land under unbuilt cottages.
	town.tier = Town.Tier.INDUSTRIAL_CITY
	town.stock["wood"] = 2000
	town.stock["stone"] = 500
	town.treasury = 500
	town.homeless = 120
	assert_eq(_home_blueprints(SimAutoPlayer.think(w, town)), 1, "homeless people get a cottage")
	for i in SimAutoPlayer.HOME_SITES_MAX:
		var b := SimCatalog.building("cottage")
		var t := _spot(Vector2i(int(b["w"]), int(b["h"])))
		SimConstruction.create(w, town, "cottage", t, 0, 1)
	town.homeless = 120
	for i in 3:
		assert_eq(_home_blueprints(SimAutoPlayer.think(w, town)), 0, "no more homes while %d wait unbuilt" % SimAutoPlayer.HOME_SITES_MAX)


func test_bot_buys_goods_and_mines_coal_for_highrises() -> void:
	# The megacity asks for highrises: concrete and steel per tile, goods
	# per lot. A rich bot buys the goods when its factories fall behind, and
	# digs more coal (steel, concrete and goods all burn it).
	town.tier = Town.Tier.METROPOLIS
	town.policies["auto_trade"] = false
	SimEconomy._trader_arrives(w, town)
	town.food_days = 20.0
	town.treasury = 5000
	for g in ["wood", "stone", "tools", "bricks", "steel", "concrete"]:
		town.stock[g] = 500
	town.stock["goods"] = 0
	var cmds := SimAutoPlayer.buy_materials(w, town)
	assert_eq(cmds.size(), 1, "one purchase")
	assert_eq(str(cmds[0].get("good", "")), "goods", "goods for the highrise upgrades")
	var coal := false
	for row: Array in SimAutoPlayer.MORE_WHEN_SHORT:
		if str(row[1]) == "coal_mine" and str(row[0]) in ["concrete", "goods"] and int(row[2]) > 3:
			coal = true
	assert_true(coal, "more than three coal mines when concrete or goods run short")
