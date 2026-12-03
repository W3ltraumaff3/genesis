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
