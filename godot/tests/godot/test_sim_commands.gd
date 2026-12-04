extends TestCase
## Command validation: every rejection has a clear code and reason.

const AREAS := ["sim"]

var w: World
var town: Town


func before_each() -> void:
	w = SimSetup.start_new_world(192, 11, "solo", [1], "wagon")
	town = w.towns[World.sorted_ids(w.towns)[0]]


func _place(building: String, tile: Vector2i, rotation: int = 0, player: int = 1) -> Dictionary:
	return SimCommands.execute(w, player, {"type": "place_blueprint", "building": building, "tile": tile, "rotation": rotation, "town": town.id})


func _find_tile(pred: Callable) -> Vector2i:
	for y in range(2, w.size - 2):
		for x in range(2, w.size - 2):
			if pred.call(x, y):
				return Vector2i(x, y)
	return Vector2i(-1, -1)


func _code(res: Dictionary) -> String:
	return str(res.get("code", ""))


func test_valid_placement_and_log() -> void:
	var spot := SimSetup.find_spot(w, town, "cottage", town.center, 20)
	assert_true(bool(spot["ok"]), "a cottage spot exists")
	var res := _place("cottage", spot["tile"], spot["rotation"])
	assert_true(bool(res["ok"]), "placed: %s" % res)
	assert_true(w.structures.has(int(res["id"])), "structure created")
	var s: Structure = w.structures[int(res["id"])]
	assert_eq(s.state, Structure.State.PLANNED, "starts as a blueprint")
	assert_eq(s.stage, 0, "stakes")
	assert_eq(w.command_log.size(), 1, "logged")
	assert_eq(int(w.command_log[0]["tick"]), w.tick, "logged with tick")
	# Same place again: occupied.
	assert_eq(_code(_place("cottage", spot["tile"], spot["rotation"])), "occupied")
	assert_eq(w.command_log.size(), 1, "rejected commands are not logged")


func test_tile_formats_are_normalized() -> void:
	var spot := SimSetup.find_spot(w, town, "garden", town.center, 20)
	var t: Vector2i = spot["tile"]
	var res := SimCommands.execute(w, 1, {"type": "place_blueprint", "building": "garden", "tile": [t.x, t.y], "town": float(town.id)})
	assert_true(bool(res["ok"]), "array tile + float ids accepted: %s" % res)
	assert_true(w.command_log[0]["cmd"]["tile"] is Vector2i, "log holds the canonical Vector2i")


func test_rejections_have_reasons() -> void:
	town.radius = w.size   # territory everywhere, to reach water and rock
	assert_eq(_code(SimCommands.execute(w, 1, {})), "bad_command")
	assert_eq(_code(SimCommands.execute(w, 1, {"type": "fly"})), "unknown_type")
	assert_eq(_code(_place("castle", town.center)), "unknown_building")
	assert_eq(_code(_place("cottage", Vector2i(w.size - 1, 5))), "out_of_bounds")
	assert_eq(_code(_place("cottage", Vector2i(-3, 5))), "out_of_bounds")
	assert_eq(_code(_place("cottage", town.center, 7)), "bad_rotation")
	assert_eq(_code(_place("chapel", town.center)), "locked")
	assert_eq(_code(SimCommands.execute(w, 1, {"type": "place_blueprint", "building": "well", "tile": town.center, "town": 999})), "no_town")
	assert_eq(_code(SimCommands.execute(w, -1, {"type": "cancel_blueprint", "structure": 1})), "unknown_player")
	var water := _find_tile(func(x: int, y: int) -> bool: return w.ground[w.index(x, y)] == World.Ground.WATER)
	assert_eq(_code(_place("well", water)), "water")
	var rock := _find_tile(func(x: int, y: int) -> bool: return w.ground[w.index(x, y)] == World.Ground.ROCK)
	assert_eq(_code(_place("well", rock)), "rock")
	var trail := _find_tile(func(x: int, y: int) -> bool: return w.ground[w.index(x, y)] == World.Ground.ROAD_DIRT and w.structure_at(x, y) == null)
	assert_eq(_code(_place("well", trail)), "on_road")
	var steep := _find_tile(func(x: int, y: int) -> bool:
		var g := w.ground[w.index(x, y)]
		return w.slope_at(x, y) > 1.6 and w.slope_at(x, y) < 3.0 and g != World.Ground.ROCK and g != World.Ground.WATER \
			and w.rock_mask()[w.index(x, y)] == 0 and w.structure_at(x, y) == null)
	if steep.x >= 0:
		assert_eq(_code(_place("lantern", steep)), "slope")
	# Far from any road (a bench is decoration: no road needed).
	var lonely := _find_tile(func(x: int, y: int) -> bool:
		return w.ground[w.index(x, y)] == World.Ground.GRASS and w.slope_at(x, y) < 0.3 \
			and w.ground[w.index(x, y + 1)] == World.Ground.GRASS and w.rock_mask()[w.index(x, y + 1)] == 0 \
			and not SimCommands.has_road_access(w, Vector2i(x, y), Vector2i.ONE, 3) and w.rock_mask()[w.index(x, y)] == 0 \
			and SimCommands.count_nearby(w, w.tree_mask(), Vector2i(x, y), Vector2i.ONE, 2) == 0)
	assert_true(lonely.x >= 0, "found a tile far from roads")
	assert_eq(_code(_place("well", lonely)), "no_road")
	assert_true(bool(_place("bench", lonely)["ok"]), "decoration needs no road")


func test_territory_and_needs_nearby() -> void:
	var far := town.center + Vector2i(town.radius + 3, 0)
	assert_eq(_code(_place("garden", far)), "outside_territory")
	# Quarry needs rock: find a valid-looking spot without rock around.
	var spot := SimSetup.find_spot(w, town, "storehouse", town.center, 20)
	if bool(spot["ok"]) and SimCommands.count_rock_nearby(w, spot["tile"], Vector2i(3, 3), 8) < 3:
		town.tier = Town.Tier.VILLAGE
		var res := SimCommands.check_placement(w, town, "quarry", spot["tile"], 0)
		assert_true(_code(res) in ["needs_rock", "occupied", "slope", "blocks_door", "door_blocked"], "quarry without rock: %s" % res)


func test_blueprint_lifecycle_commands() -> void:
	var spot := SimSetup.find_spot(w, town, "cottage", town.center, 20)
	var id := int(_place("cottage", spot["tile"], spot["rotation"])["id"])
	var spot2 := SimSetup.find_spot(w, town, "well", town.center, 20)
	var id2 := int(_place("well", spot2["tile"], spot2["rotation"])["id"])
	var res := SimCommands.execute(w, 1, {"type": "prioritize_blueprint", "structure": id2})
	assert_true(bool(res["ok"]), "prioritize ok")
	assert_eq(SimTowns.sites_by_priority(w, town.id)[0], id2, "prioritized site first")
	assert_eq(_code(SimCommands.execute(w, 1, {"type": "demolish", "structure": id})), "not_finished")
	assert_true(bool(SimCommands.execute(w, 1, {"type": "cancel_blueprint", "structure": id})["ok"]), "cancel ok")
	assert_false(w.structures.has(id), "cancelled blueprint removed")
	assert_eq(_code(SimCommands.execute(w, 1, {"type": "cancel_blueprint", "structure": id})), "no_structure")
	var shrine := -1
	for sid in w.structures:
		if (w.structures[sid] as Structure).type == "shrine":
			shrine = sid
	assert_eq(_code(SimCommands.execute(w, 1, {"type": "cancel_blueprint", "structure": shrine})), "not_blueprint")


func test_assign_job_rules() -> void:
	var child: Person = null
	var adult: Person = null
	for pid in w.person_ids():
		var p: Person = w.people[pid]
		if p.stage == Person.Stage.CHILD and child == null:
			child = p
		if p.stage == Person.Stage.ADULT and adult == null:
			adult = p
	var shrine := 0
	for sid in w.structures:
		if (w.structures[sid] as Structure).type == "shrine":
			shrine = sid
	assert_eq(_code(SimCommands.execute(w, 1, {"type": "assign_job", "person": child.id, "workplace": 0, "profession": "builder"})), "too_young")
	assert_eq(_code(SimCommands.execute(w, 1, {"type": "assign_job", "person": 9999, "workplace": 0})), "no_person")
	assert_eq(_code(SimCommands.execute(w, 1, {"type": "assign_job", "person": adult.id, "workplace": shrine})), "not_workplace")
	assert_eq(_code(SimCommands.execute(w, 1, {"type": "assign_job", "person": adult.id, "workplace": 0, "profession": "king"})), "bad_profession")
	var res := SimCommands.execute(w, 1, {"type": "assign_job", "person": adult.id, "workplace": 0, "profession": "builder"})
	assert_true(bool(res["ok"]), "make builder")
	assert_eq(adult.profession, "builder")
	# A finished farm: two slots, the third worker is refused.
	var spot := SimSetup.find_spot(w, town, "farm_field", town.center, 20)
	var farm := SimConstruction.create_done(w, town, "farm_field", spot["tile"], spot["rotation"], 1)
	var adults: Array[Person] = []
	for pid in w.person_ids():
		var p: Person = w.people[pid]
		if p.stage == Person.Stage.ADULT:
			adults.append(p)
	for k in 2:
		assert_true(bool(SimCommands.execute(w, 1, {"type": "assign_job", "person": adults[k].id, "workplace": farm.id})["ok"]), "slot %d" % k)
		assert_eq(adults[k].profession, "farmer")
	assert_eq(_code(SimCommands.execute(w, 1, {"type": "assign_job", "person": adults[2].id, "workplace": farm.id})), "no_free_slot")


func test_found_town_rules() -> void:
	assert_eq(_code(SimCommands.execute(w, 1, {"type": "found_town", "site": 0})), "site_taken")
	assert_eq(_code(SimCommands.execute(w, 1, {"type": "found_town", "site": 99})), "no_site")
	assert_eq(_code(SimCommands.execute(w, 1, {"type": "found_town", "site": 1})), "already_founded")
	assert_eq(_code(SimCommands.execute(w, 2, {"type": "found_town", "site": 1, "name": "x".repeat(40)})), "bad_name")
	var res := SimCommands.execute(w, 2, {"type": "found_town", "site": 1, "name": "Mossvale"})
	assert_true(bool(res["ok"]), "second god founds a town: %s" % res)
	var t2: Town = w.towns[int(res["id"])]
	assert_eq(t2.name, "Mossvale")
	assert_eq(t2.founder_player, 2)
	assert_eq(SimTowns.stock(t2, "wood"), SimCatalog.bali("wagon.stock.wood"), "wagon goods")


func test_rivals_may_only_build_at_home() -> void:
	var rw := SimSetup.start_new_world(192, 12, "rivals", [1, 2], "wagon")
	assert_eq(rw.towns.size(), 2, "one town per rival")
	var ids := World.sorted_ids(rw.towns)
	var t1: Town = rw.towns[ids[0]]
	var spot := SimSetup.find_spot(rw, t1, "garden", t1.center, 20)
	var cmd := {"type": "place_blueprint", "building": "garden", "tile": spot["tile"], "town": t1.id}
	assert_eq(_code(SimCommands.execute(rw, 2, cmd)), "not_your_town")
	assert_true(bool(SimCommands.execute(rw, 1, cmd)["ok"]), "own town ok")


func test_garbage_commands_never_crash() -> void:
	var r := RandomNumberGenerator.new()
	r.seed = 99
	var values: Array = [null, "", "abc", "12", -1, 0, 1, 3.7, NAN, 1e30, true, [], [1], ["a", "b"], {}, {"x": "q"},
		Vector2(1e20, -1e20), Vector2i(5, 5), Color.RED, PackedByteArray([1])]
	var keys: Array = ["type", "building", "tile", "rotation", "town", "structure", "person", "workplace", "site", "name", "profession", "priority"]
	var before := SimCodec.state_hash(w)
	for i in 400:
		var cmd := {}
		cmd["type"] = SimCommands.TYPES[r.randi_range(0, SimCommands.TYPES.size() - 1)] if r.randf() < 0.8 else values[r.randi_range(0, values.size() - 1)]
		for k in keys:
			if k != "type" and r.randf() < 0.5:
				cmd[k] = values[r.randi_range(0, values.size() - 1)]
		var res := SimCommands.validate(w, 1, cmd)
		assert_true(res.has("ok") and res.has("reason"), "always a result")
		if not bool(res["ok"]):
			assert_false(str(res["reason"]).is_empty(), "rejections explain why: %s" % [cmd])
	assert_eq(SimCodec.state_hash(w), before, "validation never changes the world")


func test_neighbouring_towns_keep_their_land() -> void:
	var rw := SimSetup.start_new_world(192, 13, "rivals", [1, 2], "wagon")
	var ids := World.sorted_ids(rw.towns)
	var t1: Town = rw.towns[ids[0]]
	var t2: Town = rw.towns[ids[1]]
	t1.radius = 200   # pretend t1's land reaches everywhere
	var near_t2 := SimSetup.find_spot(rw, t2, "garden", t2.center, 10)
	assert_true(bool(near_t2["ok"]), "t2 can build at home")
	var res := SimCommands.check_placement(rw, t1, "garden", near_t2["tile"], 0)
	assert_eq(str(res["code"]), "other_territory", "t1 can't build next to t2's centre")


## Owner, 0.3.0 playtest: mines and quarries are built into the mountain.
## A 4 m rise or rock ground stops a cottage, not a quarry or an iron mine.
func test_hillside_buildings_accept_slopes_and_rock_ground() -> void:
	town.tier = Town.Tier.CITY
	var spot := SimSetup.find_spot(w, town, "storehouse", town.center, 20)
	assert_true(bool(spot["ok"]), "a flat spot")
	var t: Vector2i = spot["tile"]
	for dy in 3:
		for dx in 3:
			w.height[w.index(t.x + dx, t.y + dy)] += float(dx) * 2.0
	var cottage := _code(SimCommands.check_placement(w, town, "cottage", t, 0))
	assert_eq(cottage, "slope", "a cottage on a 4 m rise")
	for id in ["quarry", "iron_mine"]:
		var code := _code(SimCommands.check_placement(w, town, id, t, 0))
		assert_true(code != "slope", "%s on a 4 m rise: %s" % [id, code])
	w.ground[w.index(t.x + 1, t.y)] = World.Ground.ROCK
	assert_true(_code(SimCommands.check_placement(w, town, "quarry", t, 0)) != "rock", "a quarry on rock ground")
	assert_true(bool(SimCatalog.building("quarry").get("hillside", false)) and not bool(SimCatalog.building("cottage").get("hillside", false)), "data flag")
