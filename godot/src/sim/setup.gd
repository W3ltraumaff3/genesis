class_name SimSetup
extends RefCounted
## New worlds, founding towns and start presets (plan §3 "first 20 minutes",
## §4.8): the wagon start (2 households, a cart of materials, a shrine and a
## stockpile) and the "big_valley" preset (30 people and a few houses).

const PRESETS: Array[String] = ["wagon", "big_valley"]
const MODES: Array[String] = ["solo", "coop", "rivals"]
## Own towns that fit comfortably per world size (simulation.md §11a):
## worldgen makes 4 / 8 / 12 sites, so one stays free for daughter towns.
const PLAYER_CAPACITY := {192: 3, 384: 6, 512: 8}
const SIZES: Array[int] = [192, 384, 512]


## Creates and populates a world. `players`: ids (int) or {id, name} dicts.
## Mode "big_valley" is accepted as solo + the big_valley preset.
## `difficulty` ("gentle", "normal", "hard") is applied at the first tick
## (starting materials) and logged for replays by SimEcon.
## `own_towns` (co-op only; rival gods always): every player gets their own
## start of `preset` at their own fair site (start_sites); false = one shared
## town founded by the first player (or the world, player 0, without players).
## `max_players` > 0 (multiplayer): the world has that many town spots
## (town_spots_full); with own towns a site is reserved for every player slot
## up to it (World.reserved_sites), so every later joiner up to the cap gets
## their own start; 0 caps and reserves nothing.
static func start_new_world(size: int, seed_value: int, mode: String, players: Array, preset: String = "wagon",
		difficulty: String = "normal", own_towns: bool = false, max_players: int = 0) -> World:
	if mode == "big_valley":
		mode = "solo"
		preset = "big_valley"
	var w := WorldGen.generate(size, seed_value)
	# Day 1 begins in the morning (balance.json time.start_hour), so the
	# first look at a new valley is in daylight.
	w.tick = new_world_tick()
	w.econ["start_tick"] = w.tick
	SimWeather.ensure(w)
	w.mode = mode if MODES.has(mode) else "solo"
	w.start_preset = preset if PRESETS.has(preset) else "wagon"
	w.own_towns = w.mode == "rivals" or (w.mode == "coop" and own_towns)
	SimDeposits.complete_kinds(w)   # every kind at every site, except in co-op
	for pl in players:
		if pl is Dictionary:
			w.players.append({"id": int(pl.get("id", 1)), "name": str(pl.get("name", "Player"))})
		else:
			w.players.append({"id": int(pl), "name": "Player %d" % int(pl)})
	if max_players > 0 and w.mode != "solo":
		w.max_players = max_players
	if w.town_sites.is_empty():
		return w
	if w.own_towns:
		# Each player their own start at fair, distinct sites; without players
		# (dedicated server) towns come as players join (join_player).
		var ids: Array[int] = []
		for pl in w.players:
			ids.append(int(pl["id"]))
		var sites := start_sites(w, maxi(ids.size(), max_players))
		if max_players > 0:
			# Reserved first, so the starting towns' buildings stay off them too.
			for k in range(ids.size(), sites.size()):
				w.reserved_sites.append(sites[k])
		for k in ids.size():
			if k < sites.size():
				var town := start_town(w, sites[k], ids[k], w.start_preset)
				w.player_homes[ids[k]] = town.id
			else:
				w.player_homes[ids[k]] = host_town_id(w)
	else:
		# One shared town: the first player's (co-op without players: the world's).
		var pid := int(w.players[0]["id"]) if not w.players.is_empty() else 0
		start_town(w, 0, pid, w.start_preset)
	# After the start buildings, so they keep catalog costs (like a replay).
	w.difficulty = difficulty if SimDifficulty.is_valid(difficulty) else "normal"
	return w


## The tick new worlds begin on: 07:00 of day 1 (balance.json time.start_hour).
static func new_world_tick() -> int:
	return SimCatalog.bali("time.start_hour", 7) * World.TICKS_PER_HOUR


## The tick a world created by start_new_world began on (host-side, kept in
## World.econ); 0 for worlds made otherwise (tests, saves from before).
static func start_tick(w: World) -> int:
	return int(w.econ.get("start_tick", 0))


## True when players get their own start towns (rival gods always).
static func uses_own_towns(w: World) -> bool:
	return w.mode == "rivals" or (w.mode == "coop" and w.own_towns)


## Founds a town of `preset` ("wagon" or "big_valley") at `site_id` for `player`.
static func start_town(w: World, site_id: int, player: int, preset: String) -> Town:
	if preset == "big_valley":
		return populate_big_valley(w, site_id, player)
	return found_wagon_town(w, site_id, "", player)


## Own towns that fit comfortably on a world of `size` tiles.
static func player_capacity(size: int) -> int:
	return int(PLAYER_CAPACITY.get(size, PLAYER_CAPACITY[SIZES[0]]))


## The smallest world size >= `size` with room for `players` own towns (the
## largest size when none has).
static func size_for_players(players: int, size: int = 0) -> int:
	for s in SIZES:
		if s >= size and player_capacity(s) >= players:
			return s
	return maxi(size, SIZES[SIZES.size() - 1])


## Town spots in use (simulation.md §11a): every town, every site absorbed by
## a merge and every reserved site counts once.
static func town_spots_used(w: World) -> int:
	var used := {}
	for tid in w.towns:
		var t: Town = w.towns[tid]
		used["town %d" % t.id if t.site_id < 0 else t.site_id] = true
		for m in t.merged_from:
			var sid := int(m.get("site", -1))
			if sid >= 0:
				used[sid] = true
	for sid in w.reserved_sites:
		used[sid] = true
	return used.size()


## True when a world made for `max_players` has no town spot left: no new
## town may be founded (one spot per player). Never for worlds without a cap.
static func town_spots_full(w: World) -> bool:
	return w.max_players > 0 and town_spots_used(w) >= w.max_players


## True when `site_id` is kept for a player still to come.
static func is_reserved(w: World, site_id: int) -> bool:
	return w.reserved_sites.has(site_id)


## The reserved site whose land holds `tile` and is nearer to it than
## `town`'s centre (-1 = none). Placement refuses such tiles (reserved_site).
static func reserved_at(w: World, tile: Vector2i, town: Town = null) -> int:
	for sid in w.reserved_sites:
		if sid < 0 or sid >= w.town_sites.size():
			continue
		var site: Dictionary = w.town_sites[sid]
		var r := float(int(site["radius"]))
		var d := Vector2(tile - (site["tile"] as Vector2i)).length_squared()
		if d > r * r:
			continue
		if town != null and Vector2(tile - town.center).length_squared() <= d:
			continue
		return sid
	return -1


## Fair start sites for `count` players: free sites (no town) of the best,
## most similar value (best score first), whose territories don't overlap a
## town or an earlier pick (overlapping ones only when nothing else is left).
## Never one site twice; fewer when the world is full. Reserved sites are
## neither picked nor overlapped. Deterministic.
static func start_sites(w: World, count: int) -> Array[int]:
	var out: Array[int] = []
	var centers: Array = []   # [tile, radius] of towns, reserved sites and picks
	var taken: Dictionary = {}
	for sid in w.reserved_sites:
		if sid >= 0 and sid < w.town_sites.size():
			taken[sid] = true
			centers.append([w.town_sites[sid]["tile"], int(w.town_sites[sid]["radius"])])
	for tid in World.sorted_ids(w.towns):
		var t: Town = w.towns[tid]
		taken[t.site_id] = true
		for m in t.merged_from:
			taken[int(m.get("site", -1))] = true
		centers.append([t.center, t.radius])
	var order: Array = []
	for s in w.town_sites:
		order.append(s)
	order.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["score"]) > float(b["score"]) if float(a["score"]) != float(b["score"]) else int(a["id"]) < int(b["id"]))
	for pass_k in 2:
		for s: Dictionary in order:
			if out.size() >= count:
				return out
			var id := int(s["id"])
			if taken.has(id) or out.has(id):
				continue
			if pass_k == 0:
				var near := false
				for c: Array in centers:
					if Vector2((s["tile"] as Vector2i) - (c[0] as Vector2i)).length() < float(int(s["radius"]) + int(c[1])):
						near = true
						break
				if near:
					continue
			out.append(id)
			centers.append([s["tile"], int(s["radius"])])
	return out


## The first town a player founded, else null.
static func town_of_player(w: World, player: int) -> Town:
	if player == 0:
		return null
	for tid in World.sorted_ids(w.towns):
		if (w.towns[tid] as Town).founder_player == player:
			return w.towns[tid]
	return null


## The town a player plays from: their home (own start or the town they
## joined), else the first town they founded, else 0.
static func home_town_id(w: World, player: int) -> int:
	var h := int(w.player_homes.get(player, 0))
	if h != 0 and w.towns.has(h):
		return h
	var own := town_of_player(w, player)
	return own.id if own != null else 0


## Where players go when the world is full: the town of the lowest player id
## that has one (the host), else the first town (0 without towns).
static func host_town_id(w: World) -> int:
	var best := 0
	var best_player := 1 << 30
	for tid in World.sorted_ids(w.towns):
		var t: Town = w.towns[tid]
		if t.founder_player > 0 and t.founder_player < best_player:
			best_player = t.founder_player
			best = tid
	if best == 0 and not w.towns.is_empty():
		best = int(World.sorted_ids(w.towns)[0])
	return best


## A player joins a running world (command `join_player`, host only).
## Own-town worlds: a returning player keeps their town; a new one gets their
## start of the world's preset at their reserved site (the first of
## World.reserved_sites), else the best free site (the wagon rolls in from
## the trail: event `player_arrived`); with no free site left they join the
## host's town as a builder (event `player_joined_town`, reason "world_full").
## Shared-town worlds: the player builds in the shared town.
## Returns { town, site, existing, full } (town 0 = none yet).
static func join_player(w: World, player: int, player_name: String = "") -> Dictionary:
	ensure_player(w, player, player_name)
	var shown := player_name if not player_name.is_empty() else _player_label(w, player)
	var home := home_town_id(w, player)
	if home != 0:
		w.player_homes[player] = home
		return {"town": home, "site": (w.towns[home] as Town).site_id, "existing": true, "full": false}
	if not uses_own_towns(w):
		var shared := host_town_id(w)
		return {"town": shared, "site": (w.towns[shared] as Town).site_id if shared != 0 else -1, "existing": false,
			"full": false}
	var sites: Array[int] = []
	while sites.is_empty() and not w.reserved_sites.is_empty():
		# Released for this player: their start goes where it was kept.
		var sid := w.reserved_sites[0]
		w.reserved_sites.remove_at(0)
		if sid >= 0 and sid < w.town_sites.size() and not _site_has_town(w, sid):
			sites.append(sid)
	if sites.is_empty() and not town_spots_full(w):
		sites = start_sites(w, 1)
	if sites.is_empty():
		var host := host_town_id(w)
		w.player_homes[player] = host
		if host != 0:
			var ht: Town = w.towns[host]
			SimEvents.add(w, "player_joined_town", host, "The valley is full: %s builds in %s" % [shown, ht.name], [], [],
				{"player": player, "reason": "world_full"})
		return {"town": host, "site": -1, "existing": false, "full": true}
	var town := start_town(w, sites[0], player, w.start_preset)
	w.player_homes[player] = town.id
	var text := "%s's wagon arrives at %s" % [shown, town.name]
	if w.start_preset == "wagon":
		_roll_in(w, town)
	else:
		text = "%s's people settle %s" % [shown, town.name]
	SimEvents.add(w, "player_arrived", town.id, text, town_people(w, town), [], {"player": player, "site": sites[0],
		"preset": w.start_preset})
	return {"town": town.id, "site": sites[0], "existing": false, "full": false}


static func _site_has_town(w: World, site_id: int) -> bool:
	for tid in w.towns:
		if (w.towns[tid] as Town).site_id == site_id:
			return true
	return false


static func _player_label(w: World, player: int) -> String:
	for pl in w.players:
		if int(pl.get("id", -1)) == player:
			return str(pl.get("name", "Player %d" % player))
	return "Player %d" % player


## Ids of a town's people (ascending).
static func town_people(w: World, town: Town) -> Array:
	var out: Array = []
	for pid in w.person_ids():
		if (w.people[pid] as Person).town_id == town.id:
			out.append(pid)
	return out


## The wagon's families start on the old trail at the town's edge and walk in.
static func _roll_in(w: World, town: Town) -> void:
	var entry := SimMigration.entry_point(w, town)
	var nav := SimNav.for_town(w, town.id)
	var k := 0
	for pid in town_people(w, town):
		var p: Person = w.people[pid]
		var t := nav.nearest_walkable(w, entry + Vector2i(k % 2, k / 2), 4)
		p.pos = Vector2(t)
		p.prev_pos = p.pos
		k += 1
	w.mark_people_changed()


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


## Big valley: a working village of 30 people, everyone housed: streets,
## a cottage per household, fields for the food the village eats, wood and
## stone production, tools, a well, a storehouse and a shrine. One clan of
## three generations (grandparents, their grown child's family) lives here.
static func populate_big_valley(w: World, site_id: int, player: int) -> Town:
	var town := _new_town(w, site_id, "", player)
	var stock: Dictionary = SimCatalog.bal("big_valley.stock", {})
	for g in stock:
		town.stock[g] = int(stock[g])
	town.treasury = SimCatalog.bali("big_valley.treasury", 150)
	# People first: the buildings follow from who lives here.
	var r := w.rng.stream("people")
	var target := SimCatalog.bali("big_valley.people", 30)
	var households: Array[Household] = _add_clan(w, town)
	var count := 0
	for hh in households:
		count += hh.member_ids.size()
	while count < target:
		var left := target - count
		var kind := r.randi_range(0, 9)
		var adults := 2
		var kids := 0
		if kind < 5:
			kids = r.randi_range(1, 2)
		elif kind < 7:
			adults = 1
		if adults + kids > left:
			kids = maxi(0, left - adults)
			adults = mini(adults, left)
		var hh := _add_family(w, town, adults, kids, kind == 9)
		households.append(hh)
		count += hh.member_ids.size()
	_lay_streets(w, town)
	place_done(w, town, "stockpile", town.center, 10)
	place_done(w, town, "shrine", town.center, 12)
	place_done(w, town, "storehouse", town.center, 14)
	place_done(w, town, "well", town.center, 12)
	var homes := 0
	for hh in households:
		if place_done(w, town, "cottage", town.center, town.radius) != null:
			homes += 1
	var fields := maxi(2, int(ceil(float(count) / float(SimCatalog.bali("big_valley.people_per_field", 6)))))
	for k in fields:
		var dir := Vector2i(8, 6) if k % 2 == 0 else Vector2i(-8, 6)
		place_done(w, town, "farm_field", town.center + dir * (1 + k / 2), town.radius)
	for k in 2:
		place_done(w, town, "woodcutter", town.center, town.radius)
	place_done(w, town, "quarry", town.center, town.radius)
	place_done(w, town, "workshop", town.center, town.radius)
	_assign_builders(w, town, 2)
	SimTowns.hourly(w, town)
	# Anyone left without a home lives in a tent... but should not: report it.
	town.stats["start_homes"] = homes
	return town


## Grandparents, their grown child with a partner and grandchildren in a
## home of their own: the valley's first three-generation family.
static func _add_clan(w: World, town: Town) -> Array[Household]:
	var r := w.rng.stream("people")
	var elders := _add_family(w, town, 2, 0, true)
	var grand: Array[int] = []
	for pid in elders.member_ids:
		grand.append(pid)
	var young := SimPeople.create_household(w, town, elders.name)
	var child := SimPeople.create(w, town, young, Person.Sex.FEMALE if r.randf() < 0.5 else Person.Sex.MALE,
		r.randf_range(30.0, 38.0), camp_tile(w, town))
	child.parent_ids = PackedInt32Array(grand)
	var spouse := SimPeople.create(w, town, young, Person.Sex.MALE if child.sex == Person.Sex.FEMALE else Person.Sex.FEMALE,
		SimPeople.age_years(w, child) + r.randf_range(-3.0, 3.0), camp_tile(w, town))
	child.partner_id = spouse.id
	spouse.partner_id = child.id
	for k in 2:
		var kid := SimPeople.create(w, town, young, Person.Sex.FEMALE if r.randf() < 0.5 else Person.Sex.MALE,
			r.randf_range(2.0, 11.0), camp_tile(w, town))
		kid.parent_ids = PackedInt32Array([child.id, spouse.id])
	return [elders, young]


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


## A main street east-west, a cross street and two side streets, as finished
## dirt roads (stopping at water, rock or steep ground).
static func _lay_streets(w: World, town: Town) -> void:
	var c := town.center
	var lines: Array = [[c, Vector2i(1, 0), 18], [c, Vector2i(-1, 0), 18], [c, Vector2i(0, 1), 14], [c, Vector2i(0, -1), 14],
		[c + Vector2i(0, 7), Vector2i(1, 0), 12], [c + Vector2i(0, 7), Vector2i(-1, 0), 12],
		[c + Vector2i(0, -7), Vector2i(1, 0), 12], [c + Vector2i(0, -7), Vector2i(-1, 0), 12]]
	for line: Array in lines:
		var start: Vector2i = line[0]
		var dir: Vector2i = line[1]
		for k in int(line[2]):
			var t := start + dir * k
			if not w.in_bounds(t.x, t.y) or w.ground[w.index(t.x, t.y)] == World.Ground.ROAD_DIRT or w.structure_at(t.x, t.y) != null:
				continue
			if bool(SimCommands.check_placement(w, town, "road_dirt", t, 0)["ok"]):
				SimConstruction.create_done(w, town, "road_dirt", t, 0, town.founder_player)
			elif k > 2:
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
