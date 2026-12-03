extends TestCase
## World generation: determinism, site counts per size, dry buildable sites,
## rivers that flow downhill, sensible heights and the 512² time budget.

const AREAS := ["sim"]


func _terrain_hash(w: World) -> int:
	return SimCodec.terrain_hash(w)


func test_same_seed_same_world() -> void:
	var a := WorldGen.generate(192, 7)
	var b := WorldGen.generate(192, 7)
	var c := WorldGen.generate(192, 8)
	assert_eq(_terrain_hash(a), _terrain_hash(b), "same seed, same terrain")
	assert_eq(str(a.town_sites), str(b.town_sites), "same seed, same sites")
	assert_true(_terrain_hash(a) != _terrain_hash(c), "different seed, different terrain")


func test_site_counts_per_size() -> void:
	for size in [192, 384]:
		for seed_value in [1, 2]:
			var w := WorldGen.generate(size, seed_value)
			var r := WorldGen.site_range(size)
			assert_true(w.town_sites.size() >= r.x and w.town_sites.size() <= r.y,
				"size %d seed %d: %d sites, want %s" % [size, seed_value, w.town_sites.size(), r])


func test_512_within_budget_and_site_count() -> void:
	var t0 := Time.get_ticks_msec()
	var w := WorldGen.generate(512, 3)
	var ms := Time.get_ticks_msec() - t0
	assert_true(ms < 5000, "512² generated in %d ms (budget 5000)" % ms)
	var r := WorldGen.site_range(512)
	assert_true(w.town_sites.size() >= r.x and w.town_sites.size() <= r.y, "512: %d sites" % w.town_sites.size())


func test_sites_dry_flat_spaced_and_scored() -> void:
	var w := WorldGen.generate(192, 4)
	assert_false(w.town_sites.is_empty(), "has sites")
	var rocks := w.rock_mask()
	var prev_score := 2.0
	for s in w.town_sites:
		var c: Vector2i = s["tile"]
		assert_true(w.in_bounds(c.x, c.y), "site in bounds")
		var score := float(s["score"])
		assert_true(score > 0.0 and score <= 1.0, "score 0..1: %s" % score)
		assert_true(score <= prev_score, "sites ordered by score")
		prev_score = score
		for dy in range(-2, 3):
			for dx in range(-2, 3):
				var i := w.index(c.x + dx, c.y + dy)
				assert_true(w.ground[i] != World.Ground.WATER, "site %s dry" % c)
				assert_true(w.ground[i] != World.Ground.ROCK and rocks[i] == 0, "site %s not rock" % c)
				assert_true(w.slope_at(c.x + dx, c.y + dy) < 1.0, "site %s flat" % c)
		for o in w.town_sites:
			if o["id"] != s["id"]:
				assert_true(Vector2(c - (o["tile"] as Vector2i)).length() > 30.0, "sites spaced apart")
	# A trail starts at every site.
	for s in w.town_sites:
		var c: Vector2i = s["tile"]
		assert_eq(w.ground[w.index(c.x, c.y)], World.Ground.ROAD_DIRT, "trail reaches site %s" % c)


func test_river_flows_downhill_to_the_edge() -> void:
	var w := WorldGen.generate(192, 5)
	var water := 0
	var border_water := 0
	for y in w.size:
		for x in w.size:
			var i := w.index(x, y)
			if w.ground[i] == World.Ground.WATER:
				water += 1
				assert_true(w.water_surface[i] > w.height[i], "water surface above the bed")
				if x == 0 or y == 0 or x == w.size - 1 or y == w.size - 1:
					border_water += 1
	assert_true(water > 300, "enough water tiles (%d)" % water)
	assert_true(border_water > 0, "the river leaves the map")
	assert_true(w.water_level > 0.0 and w.water_level < 10.0, "water_level is the low mouth surface (%s)" % w.water_level)
	# Following the lowest neighbouring surface from the highest river tile
	# never climbs: the river is carved monotonically downhill.
	var start := -1
	var best := -INF
	for i in w.size * w.size:
		if w.ground[i] == World.Ground.WATER and w.water_surface[i] > best:
			best = w.water_surface[i]
			start = i
	var cur := start
	var steps := 0
	while steps < 2000:
		steps += 1
		var x := cur % w.size
		var y := cur / w.size
		var nxt := -1
		var lowest := w.water_surface[cur]
		for o: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			if not w.in_bounds(x + o.x, y + o.y):
				continue
			var j := w.index(x + o.x, y + o.y)
			if w.ground[j] == World.Ground.WATER and w.water_surface[j] < lowest:
				lowest = w.water_surface[j]
				nxt = j
		if nxt < 0:
			break
		cur = nxt
	assert_true(w.water_surface[cur] < best, "water descends from the source")


func test_heights_trees_fertility_sensible() -> void:
	var w := WorldGen.generate(192, 6)
	var lo := INF
	var hi := -INF
	for h in w.height:
		lo = minf(lo, h)
		hi = maxf(hi, h)
	assert_true(lo >= 0.0 and hi <= 40.5 and hi - lo > 25.0, "heights %.1f..%.1f m" % [lo, hi])
	assert_true(w.tree_tiles.size() > 1500, "forests (%d trees)" % w.tree_tiles.size())
	assert_eq(w.tree_tiles.size(), w.tree_kinds.size(), "one kind per tree")
	var kinds := {}
	for k in w.tree_kinds:
		kinds[k] = true
	assert_true(kinds.size() >= 3, "several tree species")
	assert_true(w.rock_tiles.size() > 20, "rock outcrops")
	var counts := {}
	for g in w.ground:
		counts[g] = int(counts.get(g, 0)) + 1
	for g in [World.Ground.GRASS, World.Ground.MEADOW, World.Ground.FOREST_FLOOR, World.Ground.WATER, World.Ground.ROCK, World.Ground.ROAD_DIRT]:
		assert_true(int(counts.get(g, 0)) > 0, "ground kind %d present" % g)
	var fertile := 0
	for i in w.size * w.size:
		if w.ground[i] == World.Ground.WATER:
			assert_eq(w.fertility[i], 0, "water is not fertile")
		elif w.fertility[i] > 150:
			fertile += 1
	assert_true(fertile > 1000, "fertile land exists (%d tiles)" % fertile)
	for t in w.tree_tiles:
		var g := w.ground[w.index(int(t.x), int(t.y))]
		assert_true(g != World.Ground.WATER and g != World.Ground.ROAD_DIRT, "no trees in water or on trails")


func test_every_site_pair_connected() -> void:
	# Many seeds on the small map, a few on the larger ones (time budget).
	var plan := {192: [1, 2, 3, 4, 5, 6, 7, 8], 384: [11, 12, 13], 512: [21]}
	for size in plan:
		for seed_value in plan[size]:
			var w := WorldGen.generate(int(size), int(seed_value))
			assert_true(WorldGen.sites_connected(w), "size %d seed %d: all sites reachable on foot" % [size, seed_value])


func test_crossings_are_straight_one_tile_wide_bridges() -> void:
	# Every worldgen crossing is a straight span across the river: each bridge
	# tile continues along its rotation axis to land or another bridge, and no
	# bridge tile has a bridge beside it (no 2D blobs, no corner tiles).
	var total := 0
	for seed_value in [1, 2, 3, 4, 5, 6, 7, 8]:
		var w := WorldGen.generate(192, seed_value)
		var at: Dictionary = {}
		for sid in World.sorted_ids(w.structures):
			var s: Structure = w.structures[sid]
			if s.type == "bridge":
				at[s.tile] = s.rotation
		for t: Vector2i in at:
			var along := Vector2i(1, 0) if int(at[t]) == 0 else Vector2i(0, 1)
			var beside := Vector2i(along.y, along.x)
			for d in [along, -along]:
				var n: Vector2i = t + d
				var land := w.ground[w.index(n.x, n.y)] != World.Ground.WATER
				assert_true(land or at.has(n), "seed %d bridge %s: deck reaches land or bridge towards %s" % [seed_value, t, d])
				if at.has(n):
					assert_eq(int(at[n]), int(at[t]), "seed %d bridge %s: one axis along the span" % [seed_value, t])
			assert_false(at.has(t + beside) or at.has(t - beside), "seed %d bridge %s: one tile wide" % [seed_value, t])
			total += 1
	assert_true(total > 0, "some crossings")


func test_trails_cross_rivers_on_bridges() -> void:
	var found := false
	for seed_value in [1, 2, 3, 4, 5]:
		var w := WorldGen.generate(192, seed_value)
		for sid in World.sorted_ids(w.structures):
			var s: Structure = w.structures[sid]
			assert_eq(s.type, "bridge", "worldgen only builds bridges")
			assert_eq(s.state, Structure.State.DONE, "finished")
			assert_eq(w.ground[w.index(s.tile.x, s.tile.y)], World.Ground.WATER, "over water")
			assert_eq(w.structure_at(s.tile.x, s.tile.y), s, "in the occupancy grid")
			found = true
		if found:
			# Town pathfinding walks across: found a town whose grid holds a bridge.
			for site in w.town_sites:
				var town := SimSetup.found_wagon_town(w, int(site["id"]), "", 1)
				var nav := SimNav.for_town(w, town.id)
				for sid in World.sorted_ids(w.structures):
					var b: Structure = w.structures[sid]
					if b.type == "bridge" and nav.contains(b.tile):
						assert_true(nav.is_walkable(w, b.tile), "bridge walkable in town pathfinding")
				break
			break
	assert_true(found, "some trail crosses water")
