class_name RoadGraph
extends RefCounted
## The road network as the traffic sees it (graphics.md §9), derived from the
## world's contract fields only: road ground (`World.Ground.ROAD_*`, any later
## road kind such as an avenue included), finished road and bridge
## structures (roads over water are bridges). Tiles link to their four
## neighbours; a diagonal step links two road tiles only where neither corner
## is road (old worldgen trails run diagonally).

## Directions: 0 N, 1 E, 2 S, 3 W, then the diagonals NE, SE, SW, NW.
const DIRS: Array[Vector2i] = [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0),
	Vector2i(1, -1), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(-1, -1)]

var size := 0
var mask := PackedByteArray()        ## 1 = road
var links := PackedByteArray()       ## bit d = linked to the neighbour in DIRS[d]
var deg := PackedByteArray()         ## number of links per tile
var open := PackedByteArray()        ## 1 = plaza tile (road all around)
var town := PackedInt32Array()       ## owning town id per tile (0 = open country)
var parking := PackedByteArray()     ## 1 = a kerb next to a building (shops, homes)
## Bit d (0-3) = the neighbour in DIRS[d] is open land a vehicle may pull onto
## (not road, water or a structure).
var verge := PackedByteArray()
var tiles := PackedInt32Array()      ## every road tile index, ascending
var town_tiles: Dictionary = {}      ## town id -> PackedInt32Array of tile indices
var signature := 0                   ## changes when the network changes


static func road_grounds() -> PackedByteArray:
	var out := PackedByteArray()
	var keys: Array = World.Ground.keys()
	for k in keys.size():
		if str(keys[k]).begins_with("ROAD_"):
			out.append(int(World.Ground[keys[k]]))
	return out


## Builds the graph for a world.
static func from_world(w: World) -> RoadGraph:
	var g := RoadGraph.new()
	g.size = w.size
	var n := w.size * w.size
	g.mask.resize(n)
	g.mask.fill(0)
	if w.ground.size() == n:
		# Native search: a few thousand road tiles among up to 262k.
		for gv in road_grounds():
			var i := w.ground.find(gv)
			while i >= 0:
				g.mask[i] = 1
				i = w.ground.find(gv, i + 1)
	var buildings: Array[Structure] = []
	for id in World.sorted_ids(w.structures):
		var st: Structure = w.structures[id]
		var done := st.state == Structure.State.DONE or st.stage >= 3
		if ViewCatalog.is_road(st.type) or ViewCatalog.is_bridge(st.type):
			if not done:
				continue
			for dy in st.footprint.y:
				for dx in st.footprint.x:
					var t := st.tile + Vector2i(dx, dy)
					if w.in_bounds(t.x, t.y):
						g.mask[w.index(t.x, t.y)] = 1
		elif done and ViewCatalog.category_of(st.type) != "decoration":
			buildings.append(st)
	g._link()
	g._assign_towns(w)
	g._find_parking(w, buildings)
	return g


## A graph from a plain set of tiles (tests, synthetic tracks).
static func from_tiles(map_size: int, road: Array) -> RoadGraph:
	var g := RoadGraph.new()
	g.size = map_size
	g.mask.resize(map_size * map_size)
	g.mask.fill(0)
	for t: Vector2i in road:
		g.mask[t.y * map_size + t.x] = 1
	g._link()
	g.town.resize(map_size * map_size)
	g.town.fill(0)
	g.parking.resize(map_size * map_size)
	g.parking.fill(0)
	g.verge.resize(map_size * map_size)
	g.verge.fill(0)
	g.town_tiles = {0: g.tiles.duplicate()}
	return g


func is_road(t: Vector2i) -> bool:
	return t.x >= 0 and t.y >= 0 and t.x < size and t.y < size and mask[t.y * size + t.x] == 1


func idx(t: Vector2i) -> int:
	return t.y * size + t.x


func tile(i: int) -> Vector2i:
	return Vector2i(i % size, i / size)


func _link() -> void:
	var n := size * size
	links.resize(n)
	links.fill(0)
	deg.resize(n)
	deg.fill(0)
	open.resize(n)
	open.fill(0)
	tiles = PackedInt32Array()
	var h := 17
	for i in n:
		if mask[i] == 0:
			continue
		tiles.append(i)
		h = (h * 31 + i) & 0x7fffffff
		var t := tile(i)
		var bits := 0
		for d in 4:
			if is_road(t + DIRS[d]):
				bits |= 1 << d
		for d in range(4, 8):
			var o := DIRS[d]
			if is_road(t + o) and not is_road(t + Vector2i(o.x, 0)) and not is_road(t + Vector2i(0, o.y)):
				bits |= 1 << d
		links[i] = bits
		var c := 0
		for d in 8:
			if bits & (1 << d):
				c += 1
		deg[i] = c
		var around := 0
		for o in DIRS:
			if is_road(t + o):
				around += 1
		open[i] = 1 if around >= 7 else 0
	signature = h ^ tiles.size()


func _assign_towns(w: World) -> void:
	var n := size * size
	town.resize(n)
	town.fill(0)
	town_tiles = {}
	var ids := World.sorted_ids(w.towns)
	for i in tiles:
		var t := tile(i)
		var best := 0
		var best_d := INF
		for id in ids:
			var tw: Town = w.towns[id]
			var r := float(maxi(tw.radius, 8)) * 1.3
			var d := Vector2(t).distance_to(Vector2(tw.center))
			if d <= r and d < best_d:
				best_d = d
				best = int(id)
		town[i] = best
		if not town_tiles.has(best):
			town_tiles[best] = PackedInt32Array()
		var arr: PackedInt32Array = town_tiles[best]
		arr.append(i)
		town_tiles[best] = arr


func _find_parking(w: World, buildings: Array[Structure]) -> void:
	parking.resize(size * size)
	parking.fill(0)
	var blocked := {}
	for id in w.structures:
		var st: Structure = w.structures[id]
		for dy in st.footprint.y:
			for dx in st.footprint.x:
				blocked[st.tile + Vector2i(dx, dy)] = true
	verge.resize(size * size)
	verge.fill(0)
	for i in tiles:
		var t := tile(i)
		var bits := 0
		for d in 4:
			var n := t + DIRS[d]
			if n.x < 0 or n.y < 0 or n.x >= size or n.y >= size or is_road(n) or blocked.has(n):
				continue
			if w.ground.size() == size * size and w.ground[idx(n)] == World.Ground.WATER:
				continue
			bits |= 1 << d
		verge[i] = bits
	for st in buildings:
		var r := Rect2i(st.tile - Vector2i.ONE, st.footprint + Vector2i(2, 2))
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				var t := Vector2i(x, y)
				if not is_road(t):
					continue
				# Only kerbs on a street (not inside a plaza).
				if degree(t) <= 2:
					parking[idx(t)] = 1


## Linked neighbours of a tile (4-neighbours first, then diagonal links).
func neighbours(t: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if not is_road(t):
		return out
	var bits := links[idx(t)]
	for d in 8:
		if bits & (1 << d):
			out.append(t + DIRS[d])
	return out


## Open land on the right of a vehicle crossing `cur` coming from `prev`?
func verge_right(prev: Vector2i, cur: Vector2i) -> bool:
	var d := cur - prev
	var r := Vector2i(-d.y, d.x)
	var k := DIRS.find(r)
	return k >= 0 and k < 4 and is_road(cur) and (verge[idx(cur)] & (1 << k)) != 0


func degree(t: Vector2i) -> int:
	return deg[idx(t)] if is_road(t) else 0


## A plaza tile: road all around (vehicles avoid crossing squares).
func is_open(t: Vector2i) -> bool:
	return is_road(t) and open[idx(t)] == 1


## The shortest road path between two areas: from any road tile within
## `near` of `a` to the first within `near` of `b` (BFS, ties by tile order).
## Empty when they are not connected.
func path_between(a: Vector2i, b: Vector2i, near := 8) -> Array[Vector2i]:
	var parent := {}
	var queue: Array[int] = []
	for y in range(a.y - near, a.y + near + 1):
		for x in range(a.x - near, a.x + near + 1):
			var t := Vector2i(x, y)
			if is_road(t):
				parent[idx(t)] = -1
				queue.append(idx(t))
	var head := 0
	var goal := -1
	while head < queue.size():
		var i := queue[head]
		head += 1
		var t := tile(i)
		if absi(t.x - b.x) <= near and absi(t.y - b.y) <= near:
			goal = i
			break
		for nb in neighbours(t):
			var ni := idx(nb)
			if parent.has(ni):
				continue
			parent[ni] = i
			queue.append(ni)
	var out: Array[Vector2i] = []
	if goal < 0:
		return out
	var cur := goal
	while cur >= 0:
		out.append(tile(cur))
		cur = int(parent[cur])
	out.reverse()
	return out


## Shortest path between two road tiles (empty if unreachable).
func path_tiles(from: Vector2i, to: Vector2i) -> Array[Vector2i]:
	return path_between(from, to, 0)
