class_name World
extends RefCounted
## The whole simulated world. Pure data + rules entry points; no nodes, no
## rendering, no wall clock, no network. Host-authoritative: only the host
## mutates it (through Commands at tick boundaries); clients hold a replica
## filled by the net codec.
##
## CONTRACT (docs/specs/README.md §3): the fields below are read by VIEW, NET
## and UI. SIM may add fields; renaming or removing one needs the coordinator.

## World sizes in tiles (plan §4.8). One tile = TILE_SIZE metres.
const TILE_SIZE := 2.0
const SIZE_VALLEY := 192
const SIZE_REGION := 384
const SIZE_HIGHLANDS := 512

## Ground kinds stored in `ground` (one byte per tile).
enum Ground { GRASS, MEADOW, DIRT, ROCK, SAND, WATER, FIELD, FOREST_FLOOR, ROAD_DIRT, ROAD_PAVED }

## Ticks: 1 tick = 1 game minute.
const TICKS_PER_HOUR := 60
const TICKS_PER_DAY := 1440
const DAYS_PER_YEAR := 6

var seed: int = 0
var size: int = SIZE_VALLEY
var tick: int = 0

## Terrain, row-major, index = y * size + x.
var height := PackedFloat32Array()      ## metres above sea level
var ground := PackedByteArray()         ## World.Ground values
var fertility := PackedByteArray()      ## 0..255
var water_level: float = 0.0            ## metres; tiles below it are water
var terrain_revision: int = 0           ## bump on any terrain change

## Nature. Trees as tile positions plus a species/variant byte.
var tree_tiles := PackedVector2Array()
var tree_kinds := PackedByteArray()     ## 0 oak, 1 birch, 2 pine, 3 fruit
var rock_tiles := PackedVector2Array()

## Candidate town locations from world generation:
## [{ "id": int, "tile": Vector2i, "radius": int, "score": float }]
var town_sites: Array[Dictionary] = []

## Entities by stable integer id.
var towns: Dictionary = {}       ## int -> Town
var households: Dictionary = {}  ## int -> Household
var people: Dictionary = {}      ## int -> Person
var structures: Dictionary = {}  ## int -> Structure
var structures_revision: int = 0 ## bump when any structure is added/removed/changes state

var next_id: int = 1

## --- SIM additions (not renamed contract fields) ---------------------------

## Host-only fields NET must not sync (replay log, caches, transient grids).
const NET_SKIP: Array[String] = ["command_log", "occupancy", "navs", "cache", "gen_ms", "people_rev", "econ", "road_revision",
	"history"]

## Game mode: "solo", "coop" or "rivals" (plan §6.5).
var mode: String = "solo"
## Players known to this world: [{ "id": int, "name": String }].
var players: Array[Dictionary] = []
## Start preset of this world ("wagon", "big_valley"); late joiners get the same.
var start_preset: String = "wagon"
## Every player gets their own start town (co-op "own town per player";
## always on for rival gods). False: one shared town (co-op "one shared town").
var own_towns: bool = false
## Player id -> the town they play from: their own start, or the town they
## joined as a builder when no free site was left (SimSetup.join_player).
var player_homes: Dictionary = {}
## Player slots of this world (own towns): sites were reserved for up to this
## many players when it was created (0 = no reservations).
var max_players: int = 0
## Site ids kept free for players still to come (best first); join_player takes
## the first. Nobody may build on or found a town at them (SimSetup.reserved_at).
var reserved_sites: Array[int] = []

## --- ECON additions (docs/specs/economy.md, faith_and_goals.md) -----------
## Difficulty preset id ("gentle", "normal", "hard"); see SimDifficulty.
var difficulty: String = "normal"
## Running scenario: {} in the sandbox, else { id, state, day_limit, text, result }.
var scenario: Dictionary = {}
## Spendable faith per god: player id -> float.
var faith_pools: Dictionary = {}
## Goods travelling between towns: [{ id, from, to, good, amount, coins, depart, arrive }].
var caravans: Array[Dictionary] = []
## Rival gods: { win: "tier"|"devotees"|"open", years: int, winner: int, reason: String }.
var rivals: Dictionary = {}
## Faith income of each god over the last day: player id -> float (UI).
var faith_income: Dictionary = {}
## Soft cap of each god's pool (faith_and_goals.md §1b): player id -> float.
var faith_caps: Dictionary = {}
## Host-only economy bookkeeping (not synced): money totals ("money": {start, trader_in, trader_out, life}),
## faith income per god, ids for petitions/caravans, ECON events without SIM-LIFE.
var econ: Dictionary = {}
## Water surface height (m) per tile; 0.0 on dry land. Rivers descend, so one
## global `water_level` cannot describe them: VIEW should draw water where
## `ground == WATER` at this height. `water_level` is the lowest surface.
var water_surface := PackedFloat32Array()
## Bumped when trees or rocks are removed/added (VIEW rebuilds foliage).
var nature_revision: int = 0
## Seeded random streams (saved and hashed with the world).
var rng: SimRng = SimRng.new()
## Replay log of accepted commands: [{ "tick": int, "player": int, "cmd": Dictionary }].
var command_log: Array[Dictionary] = []
## Event log for UI cards and the chronicle (see SimEvents), newest last.
var events: Array[Dictionary] = []
var next_event_id: int = 1
## Settler groups waiting for an answer: town id -> [group dictionaries].
var pending_settlers: Dictionary = {}
## Feuds between households: [{ id, a, b, cause, started, heat }].
var feuds: Array[Dictionary] = []
## The sky (SimWeather): { kind, intensity, wind, wet, until, local: [...] }.
var weather: Dictionary = {}
## Per-player auto-accept of settlers: player id -> bool.
var auto_accept: Dictionary = {}

## --- CO-OP additions (economy.md §6b) -----------------------------------------
## Resource sites: [{ id, kind, tile: Vector2i, radius, grade (1 poor, 2 rich), site (-1 wild) }] (SimDeposits).
var deposits: Array[Dictionary] = []
## Open trade offers between towns (SimDeals): [{ id, from, to, by, give, give_amount, want, want_amount, created, expires }].
var deals: Array[Dictionary] = []
## Standing contracts (SimDeals): [{ id, from, to, by, good, amount, coins, every, deliveries, done, missed, next, state }].
var contracts: Array[Dictionary] = []
## Merge proposals (SimMerge): [{ id, town, other, by, name, created, expires }].
var merges: Array[Dictionary] = []
## Generation time in milliseconds (informational, not hashed).
var gen_ms: int = 0
## The valley's bounded history for the book and the finale (SimHistory,
## simulation.md §15): saved and hashed, host only.
var history: Dictionary = {}
## What clients get of it: a copy the host publishes when chapters change
## (stage, landmark, prose, finale) and once a game day. Synced, not saved.
var history_view: Dictionary = {}

## Transient caches (rebuilt on load, never saved or hashed).
var occupancy := PackedInt32Array()   ## structure id per tile, 0 = free
var navs: Dictionary = {}             ## town id -> SimNav
var cache: Dictionary = {}           ## per-system derived data (see SimTowns.index)
var people_rev: int = 0               ## bumped by mark_people_changed (births, deaths, moves)
var _person_order := PackedInt32Array()
var _order_dirty := true
var _tree_mask := PackedByteArray()
var _rock_mask := PackedByteArray()
var _mask_rev: int = -1
var _terrain_log: Array = []
## Bumped with every logged ground change (roads, fields); trade routes key
## their cache on it. Transient.
var road_revision: int = 0


## Per-tile masks of trees (kind + 1, 0 = none) and rocks (1 = rock).
func tree_mask() -> PackedByteArray:
	_ensure_masks()
	return _tree_mask


func rock_mask() -> PackedByteArray:
	_ensure_masks()
	return _rock_mask


func _ensure_masks() -> void:
	if _mask_rev == nature_revision and _tree_mask.size() == size * size:
		return
	_tree_mask = PackedByteArray()
	_tree_mask.resize(size * size)
	_rock_mask = PackedByteArray()
	_rock_mask.resize(size * size)
	for k in tree_tiles.size():
		var t := tree_tiles[k]
		_tree_mask[index(int(t.x), int(t.y))] = tree_kinds[k] + 1
	for t in rock_tiles:
		_rock_mask[index(int(t.x), int(t.y))] = 1
	_mask_rev = nature_revision


## Removes trees (and rocks when `rocks` is true) inside a tile rectangle.
## Returns the number of trees removed.
func clear_nature(rect: Rect2i, rocks: bool = false) -> int:
	# Fast path: nothing there (the masks are cheap to look up).
	var tm := tree_mask()
	var rm := rock_mask()
	var any := false
	for y in range(maxi(0, rect.position.y), mini(size, rect.end.y)):
		for x in range(maxi(0, rect.position.x), mini(size, rect.end.x)):
			var i := index(x, y)
			if tm[i] != 0 or (rocks and rm[i] != 0):
				any = true
	if not any:
		return 0
	var removed := 0
	var keep_t := PackedVector2Array()
	var keep_k := PackedByteArray()
	for k in tree_tiles.size():
		var t := tree_tiles[k]
		if rect.has_point(Vector2i(int(t.x), int(t.y))):
			removed += 1
		else:
			keep_t.append(t)
			keep_k.append(tree_kinds[k])
	var rocks_removed := 0
	if rocks:
		var keep_r := PackedVector2Array()
		for t in rock_tiles:
			if rect.has_point(Vector2i(int(t.x), int(t.y))):
				rocks_removed += 1
			else:
				keep_r.append(t)
		if rocks_removed > 0:
			rock_tiles = keep_r
	if removed > 0:
		tree_tiles = keep_t
		tree_kinds = keep_k
	if removed > 0 or rocks_removed > 0:
		# Keep the masks in step instead of rebuilding them from the lists.
		var masks_fresh := _mask_rev == nature_revision
		nature_revision += 1
		if masks_fresh:
			for y in range(maxi(0, rect.position.y), mini(size, rect.end.y)):
				for x in range(maxi(0, rect.position.x), mini(size, rect.end.x)):
					_tree_mask[index(x, y)] = 0
					if rocks:
						_rock_mask[index(x, y)] = 0
			_mask_rev = nature_revision
		note_terrain_change(rect, "n")
	return removed


## Terrain and nature changes with their area, so caches (pathfinding) can
## refresh just those cells. Code that changes terrain without a call here
## makes caches rebuild completely (always correct, only slower).
func note_terrain_change(rect: Rect2i, kind: String) -> void:
	_terrain_log.append({"k": kind, "rev": terrain_revision if kind == "t" else nature_revision, "r": rect})
	if _terrain_log.size() > 256:
		_terrain_log = _terrain_log.slice(_terrain_log.size() - 256)
	if kind == "t":
		road_revision += 1


## Whether every terrain/nature bump since (t_from, n_from) is in the log.
func terrain_changes_known(t_from: int, n_from: int) -> bool:
	var t := 0
	var n := 0
	for e in _terrain_log:
		if str(e["k"]) == "t" and int(e["rev"]) > t_from:
			t += 1
		elif str(e["k"]) == "n" and int(e["rev"]) > n_from:
			n += 1
	return t == terrain_revision - t_from and n == nature_revision - n_from


func terrain_changes_since(t_from: int, n_from: int) -> Array[Rect2i]:
	var out: Array[Rect2i] = []
	for e in _terrain_log:
		if (str(e["k"]) == "t" and int(e["rev"]) > t_from) or (str(e["k"]) == "n" and int(e["rev"]) > n_from):
			out.append(e["r"])
	return out


## 64-bit hash of the canonical simulation state (see SimCodec.state_hash).
func state_hash() -> int:
	return SimCodec.state_hash(self)


func is_water(x: int, y: int) -> bool:
	return ground[index(x, y)] == Ground.WATER


## Largest height difference between a tile and its 4 neighbours (metres).
func slope_at(x: int, y: int) -> float:
	var h := height_at(x, y)
	var s := 0.0
	s = maxf(s, absf(h - height_at(x + 1, y)))
	s = maxf(s, absf(h - height_at(x - 1, y)))
	s = maxf(s, absf(h - height_at(x, y + 1)))
	s = maxf(s, absf(h - height_at(x, y - 1)))
	return s


## Day number since the world began (0-based) and hour of day.
func day() -> int:
	return tick / TICKS_PER_DAY


func hour() -> float:
	return time_of_day()


## People ids in ascending order (stable iteration order for determinism).
func person_ids() -> PackedInt32Array:
	if _order_dirty:
		var keys: Array = people.keys()
		keys.sort()
		_person_order = PackedInt32Array(keys)
		_order_dirty = false
	return _person_order


func mark_people_changed() -> void:
	_order_dirty = true
	people_rev += 1


static func sorted_ids(d: Dictionary) -> Array:
	var keys: Array = d.keys()
	keys.sort()
	return keys


## Rebuilds the tile -> structure occupancy grid from `structures`.
func rebuild_occupancy() -> void:
	occupancy = PackedInt32Array()
	occupancy.resize(size * size)
	for sid in sorted_ids(structures):
		var s: Structure = structures[sid]
		if s.state != Structure.State.RUIN:
			set_occupancy(s, s.id)


func set_occupancy(s: Structure, value: int) -> void:
	if occupancy.size() != size * size:
		occupancy.resize(size * size)
	for dy in s.footprint.y:
		for dx in s.footprint.x:
			var x := s.tile.x + dx
			var y := s.tile.y + dy
			if in_bounds(x, y):
				occupancy[index(x, y)] = value


func structure_at(x: int, y: int) -> Structure:
	if not in_bounds(x, y) or occupancy.size() != size * size:
		return null
	var sid := occupancy[index(x, y)]
	return structures.get(sid) if sid != 0 else null


func new_id() -> int:
	next_id += 1
	return next_id - 1


func index(x: int, y: int) -> int:
	return y * size + x


func in_bounds(x: int, y: int) -> bool:
	return x >= 0 and y >= 0 and x < size and y < size


func height_at(x: int, y: int) -> float:
	return height[index(clampi(x, 0, size - 1), clampi(y, 0, size - 1))]


## World-space position (metres, Godot Y up) of a tile centre.
func tile_to_world(tile: Vector2) -> Vector3:
	var h := height_at(int(tile.x), int(tile.y))
	return Vector3((tile.x + 0.5) * TILE_SIZE, h, (tile.y + 0.5) * TILE_SIZE)


## Hour of day 0..23 and fraction for lighting.
func time_of_day() -> float:
	return float(tick % TICKS_PER_DAY) / float(TICKS_PER_HOUR)
