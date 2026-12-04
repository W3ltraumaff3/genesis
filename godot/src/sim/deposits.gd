class_name SimDeposits
extends RefCounted
## Where chain buildings that dig something out may stand (clay, iron ore,
## sand). Simple terrain rules for now; stream 6 (co-op resource sites)
## replaces `site_ok` with uneven deposits placed by worldgen, so keep every
## caller going through this one function.
##
##   clay  water within `nearby.clay_radius` tiles (river banks, lakes)
##   ore   rock within `nearby.ore_radius` tiles (hills, cliffs)
##   sand  water within `nearby.sand_radius` tiles (river sand)
##   coal  rock within `nearby.coal_radius` tiles (seams in the hills)

const KINDS: Array[String] = ["clay", "ore", "sand", "coal"]


## True when a building needing deposit `kind` may stand on the footprint.
static func site_ok(w: World, kind: String, tile: Vector2i, fp: Vector2i) -> bool:
	match kind:
		"clay":
			return _water_near(w, tile, fp, SimCatalog.bali("nearby.clay_radius", 6)) >= SimCatalog.bali("nearby.clay_min_water", 3)
		"sand":
			return _water_near(w, tile, fp, SimCatalog.bali("nearby.sand_radius", 4)) >= SimCatalog.bali("nearby.sand_min_water", 4)
		"ore":
			return SimCommands.count_rock_nearby(w, tile, fp, SimCatalog.bali("nearby.ore_radius", 10)) >= SimCatalog.bali("nearby.ore_min_rock", 6)
		"coal":
			return SimCommands.count_rock_nearby(w, tile, fp, SimCatalog.bali("nearby.coal_radius", 10)) >= SimCatalog.bali("nearby.coal_min_rock", 4)
	return true


## Fail code for a missing deposit ("needs_clay", ...).
static func fail_code(kind: String) -> String:
	return "needs_" + kind


static func _water_near(w: World, tile: Vector2i, fp: Vector2i, radius: int) -> int:
	var n := 0
	for y in range(tile.y - radius, tile.y + fp.y + radius):
		for x in range(tile.x - radius, tile.x + fp.x + radius):
			if w.in_bounds(x, y) and w.ground[w.index(x, y)] == World.Ground.WATER:
				n += 1
	return n
