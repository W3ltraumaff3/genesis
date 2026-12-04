class_name TrackLine
extends RefCounted
## A drivable line through a sequence of tiles (graphics.md §9): road lanes of
## the ambient traffic, caravan routes, and rail, tram and monorail tracks.
##
## Each tile is crossed on a quadratic curve from the middle of its entry edge
## to the middle of its exit edge (a diagonal step passes the shared corner),
## shifted `lane` metres to the right of the direction of travel, so turns are
## smooth and consecutive tiles join without gaps. Positions are in metres on
## the ground plane: Vector2(x, z) with tile (x, y) centred at
## (x * 2 + 1, y * 2 + 1).
##
## Feeding a track (the rail/tram/monorail sim lands later): pass an ordered
## list of tiles to `TrackLine.new().build(tiles)`, or an unordered set to
## `TrackLine.chain(tiles)`, which splits it into ordered lines at ends and
## junctions (ValleyTraffic.set_track_tiles does this).

const HALF := World.TILE_SIZE * 0.5

var tiles: Array[Vector2i] = []
var lane := 0.0
var loop := false
## Per tile: curve control points and lengths.
var p0 := PackedVector2Array()
var p1 := PackedVector2Array()
var p2 := PackedVector2Array()
var seg_len := PackedFloat32Array()
var cum := PackedFloat32Array()      ## arc length at the start of each tile
var length := 0.0
## After smooth(): the line as a polyline (long rail cars on tile corners).
var poly := PackedVector2Array()
var poly_cum := PackedFloat32Array()
var _tile_scale := 1.0               ## smoothed length / tile-curve length


static func centre(t: Vector2i) -> Vector2:
	return Vector2(float(t.x) * World.TILE_SIZE + HALF, float(t.y) * World.TILE_SIZE + HALF)


## Right-hand side of a heading on the ground (+X east, +Z south).
static func right_of(d: Vector2) -> Vector2:
	return Vector2(-d.y, d.x)


## Control points [p0, p1, p2] and arc length for crossing `cur` from `prev`
## towards `nxt` (prev == cur: start of a line; nxt == cur: end of a line).
static func curve(prev: Vector2i, cur: Vector2i, nxt: Vector2i, lane_m: float) -> Array:
	var c := centre(cur)
	var din := Vector2(cur - prev)
	var dout := Vector2(nxt - cur)
	if din == Vector2.ZERO:
		din = dout
	if dout == Vector2.ZERO:
		dout = din
	if din == Vector2.ZERO:
		return [c, c, c, 0.0]
	var nin := din.normalized()
	var nout := dout.normalized()
	var a := c - din * HALF + right_of(nin) * lane_m
	var b := c + dout * HALF + right_of(nout) * lane_m
	var m := (a + b) * 0.5
	var cr := nin.cross(nout)
	if absf(cr) > 0.01:
		# Intersection of the entry and exit lines.
		var t := (b - a).cross(nout) / cr
		m = a + nin * t
	elif nin.dot(nout) < 0.0:
		# U-turn at a dead end: swing out to the tile centre and back.
		m = c + nin * HALF * 0.9
	var ln := 0.0
	var last := a
	for k in range(1, 7):
		var p := bezier(a, m, b, float(k) / 6.0)
		ln += last.distance_to(p)
		last = p
	return [a, m, b, ln]


static func bezier(a: Vector2, m: Vector2, b: Vector2, t: float) -> Vector2:
	var s := 1.0 - t
	return a * (s * s) + m * (2.0 * s * t) + b * (t * t)


static func bezier_dir(a: Vector2, m: Vector2, b: Vector2, t: float) -> Vector2:
	var d := (m - a) * (2.0 * (1.0 - t)) + (b - m) * (2.0 * t)
	return d.normalized() if d.length_squared() > 1e-10 else (b - a).normalized()


## Builds the curves for an ordered tile list. `closed`: the line is a loop
## (the last tile links back to the first).
func build(path: Array, lane_m := 0.0, closed := false) -> TrackLine:
	tiles.clear()
	for t in path:
		tiles.append(Vector2i(t))
	lane = lane_m
	loop = closed and tiles.size() > 3
	var n := tiles.size()
	p0.resize(n)
	p1.resize(n)
	p2.resize(n)
	seg_len.resize(n)
	cum.resize(n)
	length = 0.0
	for i in n:
		var prev := tiles[i - 1] if i > 0 else (tiles[n - 1] if loop else tiles[i])
		var nxt := tiles[i + 1] if i < n - 1 else (tiles[0] if loop else tiles[i])
		var cv := curve(prev, tiles[i], nxt, lane)
		p0[i] = cv[0]
		p1[i] = cv[1]
		p2[i] = cv[2]
		seg_len[i] = cv[3]
		cum[i] = length
		length += float(cv[3])
	return self


## Replaces the tile curves with a moving average over `window_m` (either
## side), sampled every `step_m`: gentle curves for long rail cars. The ends
## stay where they are; a loop stays closed.
func smooth(window_m: float, step_m := 0.5) -> TrackLine:
	if length <= step_m * 2.0:
		return self
	var n := int(ceil(length / step_m)) + 1
	var raw := PackedVector2Array()
	for i in n:
		raw.append(pos_at(minf(float(i) * step_m, length - 0.0001 if loop else length)))
	var k := int(window_m / step_m)
	var out := PackedVector2Array()
	out.resize(n)
	var m := n - 1 if loop else n
	for i in n:
		var kk := k if loop else mini(k, mini(i, n - 1 - i))
		var acc := Vector2.ZERO
		for j in range(i - kk, i + kk + 1):
			acc += raw[posmod(j, m) if loop else j]
		out[i] = acc / float(2 * kk + 1)
	if loop:
		out[n - 1] = out[0]
	poly = out
	poly_cum.resize(n)
	var total := 0.0
	for i in n:
		if i > 0:
			total += poly[i].distance_to(poly[i - 1])
		poly_cum[i] = total
	_tile_scale = total / maxf(length, 1e-4)
	length = total
	return self


func _poly_at(s: float) -> int:
	var lo := 0
	var hi := poly_cum.size() - 2
	while lo < hi:
		var mid := (lo + hi + 1) >> 1
		if poly_cum[mid] <= s:
			lo = mid
		else:
			hi = mid - 1
	return lo


func _seg_at(s: float) -> int:
	var lo := 0
	var hi := cum.size() - 1
	while lo < hi:
		var mid := (lo + hi + 1) >> 1
		if cum[mid] <= s:
			lo = mid
		else:
			hi = mid - 1
	return lo


func _wrap(s: float) -> float:
	if loop and length > 0.0:
		return fposmod(s, length)
	return clampf(s, 0.0, length)


## Position at arc length s (clamped to the ends, wrapped on a loop).
func pos_at(s: float) -> Vector2:
	if tiles.is_empty():
		return Vector2.ZERO
	s = _wrap(s)
	if not poly.is_empty():
		var j := _poly_at(s)
		var f := clampf((s - poly_cum[j]) / maxf(poly_cum[j + 1] - poly_cum[j], 1e-5), 0.0, 1.0)
		return poly[j].lerp(poly[j + 1], f)
	var i := _seg_at(s)
	var t := clampf((s - cum[i]) / maxf(seg_len[i], 1e-4), 0.0, 1.0)
	return bezier(p0[i], p1[i], p2[i], t)


func dir_at(s: float) -> Vector2:
	if tiles.is_empty():
		return Vector2(0, -1)
	s = _wrap(s)
	if not poly.is_empty():
		var j := _poly_at(s)
		var d := poly[j + 1] - poly[j]
		return d.normalized() if d.length_squared() > 1e-10 else Vector2(0, -1)
	var i := _seg_at(s)
	var t := clampf((s - cum[i]) / maxf(seg_len[i], 1e-4), 0.0, 1.0)
	return bezier_dir(p0[i], p1[i], p2[i], t)


func tile_at(s: float) -> Vector2i:
	if tiles.is_empty():
		return Vector2i.ZERO
	return tiles[_seg_at(_wrap(s) / _tile_scale)]


## Arc length at the middle of tile index i.
func s_of_tile(i: int) -> float:
	return (cum[clampi(i, 0, cum.size() - 1)] + seg_len[clampi(i, 0, seg_len.size() - 1)] * 0.5) * _tile_scale


## Splits an unordered set of track tiles into ordered lines: runs between
## ends and junctions, closed rings as loops. Deterministic (by tile order).
## Returns [{tiles: Array[Vector2i], loop: bool}].
static func chain(set_tiles: Array) -> Array:
	var has := {}
	for t in set_tiles:
		has[Vector2i(t)] = true
	var keys: Array = has.keys()
	keys.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.y < b.y or (a.y == b.y and a.x < b.x))
	var nbr := {}
	for t: Vector2i in keys:
		var out: Array[Vector2i] = []
		for d in 4:
			if has.has(t + RoadGraph.DIRS[d]):
				out.append(t + RoadGraph.DIRS[d])
		for d in range(4, 8):
			var o := RoadGraph.DIRS[d]
			if has.has(t + o) and not has.has(t + Vector2i(o.x, 0)) and not has.has(t + Vector2i(0, o.y)):
				out.append(t + o)
		nbr[t] = out
	var used := {}   # edge key -> true
	var lines: Array = []
	var walk := func(start: Vector2i, first: Vector2i) -> Array[Vector2i]:
		var line: Array[Vector2i] = [start]
		var prev := start
		var cur := first
		used[_edge(prev, cur)] = true
		while true:
			line.append(cur)
			var nb: Array = nbr[cur]
			if nb.size() != 2:
				break
			var nx: Vector2i = nb[0] if nb[1] == prev else nb[1]
			if used.has(_edge(cur, nx)):
				break
			used[_edge(cur, nx)] = true
			prev = cur
			cur = nx
		return line
	# Runs from ends and junctions first.
	for t: Vector2i in keys:
		var nb: Array = nbr[t]
		if nb.size() == 2:
			continue
		for n2: Vector2i in nb:
			if not used.has(_edge(t, n2)):
				lines.append({"tiles": walk.call(t, n2), "loop": false})
		if nb.is_empty():
			lines.append({"tiles": [t] as Array[Vector2i], "loop": false})
	# What is left are rings.
	for t: Vector2i in keys:
		for n2: Vector2i in nbr[t]:
			if not used.has(_edge(t, n2)):
				var ring: Array[Vector2i] = walk.call(t, n2)
				if ring.size() > 1 and ring[ring.size() - 1] == t:
					ring.pop_back()
				lines.append({"tiles": ring, "loop": true})
	return lines


static func _edge(a: Vector2i, b: Vector2i) -> String:
	if a.y < b.y or (a.y == b.y and a.x < b.x):
		return "%d,%d-%d,%d" % [a.x, a.y, b.x, b.y]
	return "%d,%d-%d,%d" % [b.x, b.y, a.x, a.y]
