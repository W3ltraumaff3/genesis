class_name SimSetup
extends RefCounted
## New worlds, founding towns and start presets (plan §3 "first 20 minutes",
## §4.8): the wagon start (2 households, a cart of materials, a shrine and a
## stockpile) and the "big_valley" preset (30 people and a few houses).

const PRESETS: Array[String] = ["wagon", "big_valley"]
const MODES: Array[String] = ["solo", "coop", "rivals"]


## Creates and populates a world. `players`: ids (int) or {id, name} dicts.
## Mode "big_valley" is accepted as solo + the big_valley preset.
## `difficulty` ("gentle", "normal", "hard") is applied at the first tick
## (starting materials) and logged for replays by SimEcon.
static func start_new_world(size: int, seed_value: int, mode: String, players: Array, preset: String = "wagon",
		difficulty: String = "normal") -> World:
	if mode == "big_valley":
		mode = "solo"
		preset = "big_valley"
	var w := WorldGen.generate(size, seed_value)
	w.mode = mode if MODES.has(mode) else "solo"
	for pl in players:
		if pl is Dictionary:
			w.players.append({"id": int(pl.get("id", 1)), "name": str(pl.get("name", "Player"))})
		else:
			w.players.append({"id": int(pl), "name": "Player %d" % int(pl)})
	if w.town_sites.is_empty():
		return w
	# Without players (dedicated server) co-op gets a shared town founded by
	# the world (player 0); rival gods found their own when they join.
	var founders: Array = [w.players[0]] if not w.players.is_empty() else [{"id": 0}]
	if w.mode == "rivals":
		founders = w.players.slice(0, mini(w.players.size(), w.town_sites.size()))
	for k in founders.size():
		var pid := int(founders[k]["id"])
		if preset == "big_valley" and k == 0:
			populate_big_valley(w, k, pid)
		else:
			found_wagon_town(w, k, "", pid)
	# After the start buildings, so they keep catalog costs (like a replay).
	w.difficulty = difficulty if SimDifficulty.is_valid(difficulty) else "normal"
	return w


## Adds a player to `World.players` if missing (Session id).
static func ensure_player(w: World, id: int, name: String = "") -> void:
	for pl in w.players:
		if int(pl.get("id", -1)) == id:
			return
	w.players.append({"id": id, "name": name if not name.is_empty() else "Player %d" % id})


## A town name like "Willowbrook", unique in the world ("names" stream).
static func town_name(w: World) -> String:
	var r := w.rng.stream("names")
	var pre := SimCatalog.names("town_prefix")
	var suf := SimCatalog.names("town_suffix")
	var used: Dictionary = {}
	for tid in w.towns:
		used[(w.towns[tid] as Town).name] = true
	for attempt in 40:
		var n := str(pre[r.randi_range(0, pre.size() - 1)]) + str(suf[r.randi_range(0, suf.size() - 1)])
		if not used.has(n):
			return n
	return "Town %d" % (w.towns.size() + 1)


static func _new_town(w: World, site_id: int, name: String, player: int) -> Town:
	var site: Dictionary = w.town_sites[site_id]
	var town := Town.new()
	town.id = w.new_id()
	town.name = name if not name.is_empty() else town_name(w)
	town.founder_player = player
	town.center = site["tile"]
	town.site_id = site_id
	town.radius = int(site["radius"])
	town.tier = Town.Tier.CAMP
	town.founded_tick = w.tick
	for g in SimCatalog.GOODS:
		town.stock[g] = 0
	w.towns[town.id] = town
	return town


## Founds a town with the wagon: stockpile, shrine, 2 households (5-6 people),
## the wagon's goods in the town stock and two builders.
static func found_wagon_town(w: World, site_id: int, name: String, player: int) -> Town:
	var town := _new_town(w, site_id, name, player)
	var wagon: Dictionary = SimCatalog.bal("wagon.stock", {})
	for g in wagon:
		town.stock[g] = int(wagon[g])
	town.treasury = SimCatalog.bali("wagon.treasury", 50)
	place_done(w, town, "stockpile", town.center, 8)
	place_done(w, town, "shrine", town.center, 10)
	var r := w.rng.stream("people")
	var total := r.randi_range(SimCatalog.bali("wagon.people_min", 5), SimCatalog.bali("wagon.people_max", 6))
	var first := 3
	_add_family(w, town, 2, first - 2)
	_add_family(w, town, 2, total - first - 2)
	_assign_builders(w, town, SimCatalog.bali("wagon.builders", 2))
	SimTowns.hourly(w, town)
	return town


## Big valley: a working village of 30 people with roads, a few cottages,
## fields, a woodcutter, well and storehouse; some families still camp.
static func populate_big_valley(w: World, site_id: int, player: int) -> Town:
	var town := _new_town(w, site_id, "", player)
	var stock: Dictionary = SimCatalog.bal("big_valley.stock", {})
	for g in stock:
		town.stock[g] = int(stock[g])
	town.treasury = SimCatalog.bali("big_valley.treasury", 150)
	_lay_streets(w, town)
	place_done(w, town, "stockpile", town.center, 10)
	place_done(w, town, "shrine", town.center, 12)
	place_done(w, town, "storehouse", town.center, 14)
	place_done(w, town, "well", town.center, 12)
	for k in SimCatalog.bali("big_valley.cottages", 5):
		place_done(w, town, "cottage", town.center, 18)
	place_done(w, town, "farm_field", town.center + Vector2i(8, 6), 18)
	place_done(w, town, "farm_field", town.center + Vector2i(-8, 6), 18)
	place_done(w, town, "woodcutter", town.center, 20)
	var r := w.rng.stream("people")
	var target := SimCatalog.bali("big_valley.people", 30)
	var count := 0
	while count < target:
		var left := target - count
		var kind := r.randi_range(0, 9)
		var adults := 2
		var kids := 0
		if kind < 5:
			kids = r.randi_range(1, 2)
		elif kind < 7:
			adults = 1
		elif kind < 9:
			kids = 0
		else:
			kids = 0
		if adults + kids > left:
			kids = maxi(0, left - adults)
			adults = mini(adults, left)
		var hh := _add_family(w, town, adults, kids, kind == 9)
		count += hh.member_ids.size()
	_assign_builders(w, town, 2)
	SimTowns.hourly(w, town)
	return town


## Creates a household: `adults` (a couple when 2) and `kids` children.
static func _add_family(w: World, town: Town, adults: int, kids: int, elders: bool = false) -> Household:
	var r := w.rng.stream("people")
	var hh := SimPeople.create_household(w, town, SimPeople.new_family_name(w))
	var base_age := r.randf_range(24.0, 40.0) if not elders else r.randf_range(60.0, 70.0)
	var parents: Array[int] = []
	for a in adults:
		var sex := Person.Sex.FEMALE if a == 0 else Person.Sex.MALE
		if adults == 1:
			sex = Person.Sex.FEMALE if r.randf() < 0.5 else Person.Sex.MALE
		var p := SimPeople.create(w, town, hh, sex, base_age + r.randf_range(-3.0, 3.0), camp_tile(w, town))
		parents.append(p.id)
	if parents.size() == 2:
		(w.people[parents[0]] as Person).partner_id = parents[1]
		(w.people[parents[1]] as Person).partner_id = parents[0]
	for k in kids:
		var age := clampf(base_age - r.randf_range(20.0, 30.0), 1.0, 16.0)
		var sex := Person.Sex.FEMALE if r.randf() < 0.5 else Person.Sex.MALE
		var c := SimPeople.create(w, town, hh, sex, age, camp_tile(w, town))
		c.parent_ids = PackedInt32Array(parents)
	return hh


## A free, walkable tile around the town's stores for camping.
static func camp_tile(w: World, town: Town) -> Vector2i:
	var r := w.rng.stream("people")
	var nav := SimNav.for_town(w, town.id)
	var around := SimTowns.storage_point(w, town, town.center)
	for attempt in 20:
		var t := around + Vector2i(r.randi_range(-5, 5), r.randi_range(-5, 5))
		if w.in_bounds(t.x, t.y) and w.structure_at(t.x, t.y) == null and nav.is_walkable(w, t):
			return t
	return nav.nearest_walkable(w, around, 6)


static func _assign_builders(w: World, town: Town, count: int) -> void:
	var made := 0
	for pid in w.person_ids():
		if made >= count:
			return
		var p: Person = w.people[pid]
		if p.town_id == town.id and p.stage == Person.Stage.ADULT and p.profession == "" and p.workplace_id == 0:
			# One builder per household first.
			var hh: Household = w.households.get(p.household_id)
			var taken := false
			for q in SimTowns.members(w, hh):
				if q.profession == "builder":
					taken = true
			if taken and made < count - 1:
				continue
			p.profession = "builder"
			made += 1


## Main street east-west and a cross street, as finished dirt roads.
static func _lay_streets(w: World, town: Town) -> void:
	var c := town.center
	for dir: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var reach := 16 if dir.y == 0 else 10
		for k in range(0 if dir == Vector2i(1, 0) else 1, reach):
			var t := c + dir * k
			if w.ground[w.index(t.x, t.y)] == World.Ground.ROAD_DIRT:
				continue
			if bool(SimCommands.check_placement(w, town, "road_dirt", t, 0)["ok"]):
				SimConstruction.create_done(w, town, "road_dirt", t, 0, town.founder_player)
			else:
				break


## Places a finished building at the first valid spot near `near`.
static func place_done(w: World, town: Town, building_id: String, near: Vector2i, max_r: int) -> Structure:
	var spot := find_spot(w, town, building_id, near, max_r)
	if not bool(spot["ok"]):
		return null
	return SimConstruction.create_done(w, town, building_id, spot["tile"], int(spot["rotation"]), town.founder_player)


## Searches outward from `near` (footprint centred) for a valid placement.
## Prefers rotations whose door faces a road. Deterministic.
## Returns { ok, tile, rotation } (ok false when nothing fits).
static func find_spot(w: World, town: Town, building_id: String, near: Vector2i, max_r: int, rotation: int = -1) -> Dictionary:
	var b := SimCatalog.building(building_id)
	if b.is_empty():
		return {"ok": false}
	var rots: Array[int] = [0, 1, 2, 3]
	if rotation >= 0:
		rots = [rotation]
	for r in range(0, max_r + 1):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var best_rot := -1
				var best_tile := Vector2i.ZERO
				var best_d := INF
				for rot in rots:
					var fp := SimCatalog.footprint(b, rot)
					var tile := near + Vector2i(dx, dy) - fp / 2
					if not bool(SimCommands.check_placement(w, town, building_id, tile, rot)["ok"]):
						continue
					var door := SimConstruction.entrance_for(tile, fp, rot)
					var d := _road_distance(w, door, 3)
					if d < best_d:
						best_d = d
						best_rot = rot
						best_tile = tile
				if best_rot >= 0:
					return {"ok": true, "tile": best_tile, "rotation": best_rot}
	return {"ok": false}


static func _road_distance(w: World, t: Vector2i, reach: int) -> float:
	var best := 99.0
	for dy in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			var x := t.x + dx
			var y := t.y + dy
			if not w.in_bounds(x, y):
				continue
			var g := w.ground[w.index(x, y)]
			var road := g == World.Ground.ROAD_DIRT or g == World.Ground.ROAD_PAVED
			if not road:
				var s := w.structure_at(x, y)
				road = s != null and SimCatalog.is_road(SimCatalog.building(s.type))
			if road:
				best = minf(best, Vector2(dx, dy).length())
	return best
