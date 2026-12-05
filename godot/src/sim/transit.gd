class_name SimTransit
extends RefCounted
## Transit queries (docs/specs/simulation.md §16e): open rail stations and
## tram stops, and tram routes along the roads. Track tiles were retired in
## 0.3.1 (no catalog building has `track`), so tiles()/routes() return
## nothing. Nothing here changes the world; results are plain data cached
## per structures (and terrain) revision, so they work on clients too.

const KINDS: Array[String] = ["rail", "power", "monorail"]
const N4: Array[Vector2i] = [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1)]
const DIAG: Array[Vector2i] = [Vector2i(1, 1), Vector2i(-1, 1), Vector2i(-1, -1), Vector2i(1, -1)]


## Finished track structures of `kind`: { Vector2i tile: structure id }
## (one town, or every town with town_id -1).
static func _track_map(w: World, kind: String, town_id: int) -> Dictionary:
	var key := "transit_map_%s_%d" % [kind, town_id]
	var cached: Array = w.cache.get(key, [])
	if not cached.is_empty() and int(cached[0]) == w.structures_revision:
		return cached[1]
	var out := {}
	for sid in World.sorted_ids(w.structures):
		var s: Structure = w.structures[sid]
		if s.state != Structure.State.DONE or (town_id >= 0 and s.town_id != town_id):
			continue
		if SimCatalog.track_kind(SimCatalog.building(s.type)) == kind:
			out[s.tile] = sid
	w.cache[key] = [w.structures_revision, out]
	return out


static func _less(a: Vector2i, b: Vector2i) -> bool:
	return a.y < b.y or (a.y == b.y and a.x < b.x)


## Finished track tiles of a kind (rail, power, monorail), sorted by row.
static func tiles(w: World, kind: String, town_id: int = -1) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for t in _track_map(w, kind, town_id):
		out.append(t)
	out.sort_custom(_less)
	return out


## Neighbours of a track tile: the 4 orthogonal ones, and a diagonal one
## only where no orthogonal tile links the two already (so an L corner is
## one bend, not a triangle).
static func _links(m: Dictionary, t: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for d in N4:
		if m.has(t + d):
			out.append(t + d)
	for d in DIAG:
		var o := t + d
		if m.has(o) and not m.has(Vector2i(t.x + d.x, t.y)) and not m.has(Vector2i(t.x, t.y + d.y)):
			out.append(o)
	return out


## Simple polylines of the track graph between ends and junctions (loops
## for closed rings): [{ id, kind, town, tiles: Array[Vector2i], loop,
## stations: [ids] }], deterministic order.
static func routes(w: World, kind: String, town_id: int = -1) -> Array[Dictionary]:
	var key := "transit_routes_%s_%d" % [kind, town_id]
	var cached: Array = w.cache.get(key, [])
	if not cached.is_empty() and int(cached[0]) == w.structures_revision:
		return cached[1]
	var m := _track_map(w, kind, town_id)
	var all := tiles(w, kind, town_id)
	var used := {}   # "a|b" edge keys walked
	var out: Array[Dictionary] = []
	var ends: Array[Vector2i] = []
	for t in all:
		if _links(m, t).size() != 2:
			ends.append(t)
	for start in ends:
		for nb in _links(m, start):
			if used.has(_edge(start, nb)):
				continue
			out.append(_walk(w, m, kind, start, nb, used))
	# Rings without any end or junction.
	for t in all:
		for nb in _links(m, t):
			if not used.has(_edge(t, nb)):
				var r := _walk(w, m, kind, t, nb, used)
				r["loop"] = true
				out.append(r)
	# Single isolated tiles are routes of one tile.
	for t in all:
		if _links(m, t).is_empty():
			var one: Array[Vector2i] = [t]
			out.append({"tiles": one, "loop": false})
	var final: Array[Dictionary] = []
	for i in out.size():
		var r: Dictionary = out[i]
		var ts: Array[Vector2i] = r["tiles"]
		var sid := int(m.get(ts[0], 0))
		var tid := (w.structures[sid] as Structure).town_id if sid != 0 else town_id
		final.append({"id": i + 1, "kind": kind, "town": tid, "tiles": ts, "loop": bool(r.get("loop", false)),
			"stations": _stations_on(w, kind, ts), "stops": _stop_tiles(w, kind, ts), "stage": _stage_of(w, tid)})
	w.cache[key] = [w.structures_revision, final]
	return final


static func _edge(a: Vector2i, b: Vector2i) -> String:
	return "%d,%d|%d,%d" % [a.x, a.y, b.x, b.y] if _less(a, b) else "%d,%d|%d,%d" % [b.x, b.y, a.x, a.y]


static func _walk(_w: World, m: Dictionary, _kind: String, start: Vector2i, first: Vector2i, used: Dictionary) -> Dictionary:
	var path: Array[Vector2i] = [start]
	var prev := start
	var cur := first
	used[_edge(start, first)] = true
	while true:
		path.append(cur)
		var links := _links(m, cur)
		if links.size() != 2 or cur == start:
			break
		var nxt := links[0] if links[0] != prev else links[1]
		if used.has(_edge(cur, nxt)):
			break
		used[_edge(cur, nxt)] = true
		prev = cur
		cur = nxt
	return {"tiles": path, "loop": path.size() > 2 and path[path.size() - 1] == start}


## The lines of a mode in the traffic stream's shape (ValleyTraffic.
## set_track_lines(mode, lines)): [{ tiles: Array[Vector2i], loop: bool,
## stops: Array[Vector2i], stage: int }] for mode "rail", "tram" or
## "monorail"; every town (town_id -1) or one. Lines shorter than 2 tiles
## are left out.
static func track_lines(w: World, mode: String, town_id: int = -1) -> Array:
	var src: Array[Dictionary] = []
	if mode == "tram":
		var ids: Array = World.sorted_ids(w.towns) if town_id < 0 else [town_id]
		for tid in ids:
			src.append_array(tram_routes(w, int(tid)))
	else:
		src = routes(w, mode, town_id)
	var out: Array = []
	for r in src:
		if (r["tiles"] as Array).size() >= 2:
			out.append({"tiles": r["tiles"], "loop": r["loop"], "stops": r["stops"], "stage": r["stage"]})
	return out


## The era of a town's vehicles: its stage index (0 when unknown).
static func _stage_of(w: World, town_id: int) -> int:
	var t: Town = w.towns.get(town_id)
	return t.tier if t != null else 0


## Route tiles next to a rail station (trains halt with their head there).
static func _stop_tiles(w: World, kind: String, ts: Array[Vector2i]) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if kind != "rail":
		return out
	for t in ts:
		var near := false
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				if w.in_bounds(t.x + dx, t.y + dy):
					var s := w.structure_at(t.x + dx, t.y + dy)
					if s != null and s.type == "rail_station" and s.state == Structure.State.DONE:
						near = true
		if near:
			out.append(t)
	return out


## Rail stations (rail) touching a route (8 neighbours of any tile).
static func _stations_on(w: World, kind: String, ts: Array[Vector2i]) -> Array[int]:
	var out: Array[int] = []
	if kind != "rail":
		return out
	for t in ts:
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				if not w.in_bounds(t.x + dx, t.y + dy):
					continue
				var s := w.structure_at(t.x + dx, t.y + dy)
				if s != null and s.type == "rail_station" and s.state == Structure.State.DONE and not out.has(s.id):
					out.append(s.id)
	out.sort()
	return out


## Open rail stations ("rail") or tram stops ("tram"), ascending ids.
static func stations(w: World, kind: String, town_id: int = -1) -> Array[int]:
	var type := "rail_station" if kind == "rail" else "tram_stop"
	var out: Array[int] = []
	for sid in World.sorted_ids(w.structures):
		var s: Structure = w.structures[sid]
		if s.type == type and s.state == Structure.State.DONE and (town_id < 0 or s.town_id == town_id) \
				and not SimServices.closed(w, s):
			out.append(sid)
	return out


## Tram lines: road paths from every open tram stop to the nearest other
## one of the town (trams run on the roads): [{ id, kind: "tram", town,
## tiles, loop: false, stations: [a, b] }].
static func tram_routes(w: World, town_id: int) -> Array[Dictionary]:
	var key := "transit_tram_%d" % town_id
	var sig := "%d|%d" % [w.structures_revision, w.terrain_revision]
	var cached: Array = w.cache.get(key, [])
	if not cached.is_empty() and str(cached[0]) == sig:
		return cached[1]
	var out: Array[Dictionary] = []
	var stops := stations(w, "tram", town_id)
	var town: Town = w.towns.get(town_id)
	var done := {}
	if town != null and stops.size() >= 2:
		for a in stops:
			var r := _road_path(w, town, w.structures[a], stops)
			if r.is_empty():
				continue
			var b := int(r["to"])
			var pair := "%d_%d" % [mini(a, b), maxi(a, b)]
			if done.has(pair):
				continue
			done[pair] = true
			var tt: Array[Vector2i] = r["tiles"]
			var ends: Array[Vector2i] = [tt[0], tt[tt.size() - 1]]
			out.append({"id": out.size() + 1, "kind": "tram", "town": town_id, "tiles": tt, "loop": false,
				"stations": [a, b], "stops": ends, "stage": _stage_of(w, town_id)})
	w.cache[key] = [sig, out]
	return out


static func _is_road_ground(w: World, t: Vector2i) -> bool:
	if not w.in_bounds(t.x, t.y):
		return false
	var g := w.ground[w.index(t.x, t.y)]
	return g == World.Ground.ROAD_DIRT or g == World.Ground.ROAD_PAVED


## Road tiles next to a structure's footprint.
static func _road_ring(w: World, s: Structure) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for y in range(s.tile.y - 1, s.tile.y + s.footprint.y + 1):
		for x in range(s.tile.x - 1, s.tile.x + s.footprint.x + 1):
			var t := Vector2i(x, y)
			if _is_road_ground(w, t):
				out.append(t)
	return out


## BFS over road ground from a stop to the nearest other stop: { to, tiles }.
static func _road_path(w: World, town: Town, from: Structure, stops: Array[int]) -> Dictionary:
	var goal := {}
	for sid in stops:
		if sid == from.id:
			continue
		for t in _road_ring(w, w.structures[sid]):
			goal[t] = sid
	if goal.is_empty():
		return {}
	var parent := {}
	var queue: Array[Vector2i] = []
	for t in _road_ring(w, from):
		parent[t] = t
		queue.append(t)
	var limit := (town.radius + 6) * (town.radius + 6) * 4
	var head := 0
	while head < queue.size() and head < limit:
		var t := queue[head]
		head += 1
		if goal.has(t):
			var path: Array[Vector2i] = []
			var c := t
			while parent[c] != c:
				path.append(c)
				c = parent[c]
			path.append(c)
			path.reverse()
			return {"to": int(goal[t]), "tiles": path}
		for d in N4:
			var n := t + d
			if not parent.has(n) and _is_road_ground(w, n):
				parent[n] = t
				queue.append(n)
	return {}
