class_name KitLines
extends RefCounted
## Network tiles (graphics.md §8): rail track, power lines, avenues and the
## monorail. Each tile joins the neighbours given by the link mask (E 1,
## W 2, S 4, N 8; -1 unknown = a straight piece along X): a straight piece,
## a quarter curve between two perpendicular links, or stubs from the centre
## for ends and junctions. The tile spans x and z 0..2 m.

const T := World.TILE_SIZE
const E := 1
const W := 2
const S := 4
const N := 8
const RAIL_GAUGE := 0.45   ## half the distance between the rails (rail station tracks match)


static func build(c: BuildingKit.Ctx, type: String, w: float, d: float, stage: int, links: int) -> void:
	var paths := paths_for(links)
	match type:
		"rail": _rail(c, paths, stage)
		"power_line": _power_line(c, paths, links, stage)
		"road_avenue": _avenue(c, links, paths, stage)
		"monorail": _monorail(c, paths, links, stage)


## Centre lines of the tile as polylines (local metres, y = 0).
static func paths_for(links: int) -> Array[PackedVector3Array]:
	var m := links
	if m <= 0 or m == E or m == W:
		m = E | W
	elif m == S or m == N:
		m = S | N
	var mid := Vector3(T * 0.5, 0, T * 0.5)
	var edge := {E: Vector3(T, 0, T * 0.5), W: Vector3(0, 0, T * 0.5), S: Vector3(T * 0.5, 0, T), N: Vector3(T * 0.5, 0, 0)}
	var out: Array[PackedVector3Array] = []
	if m == (E | W):
		out.append(PackedVector3Array([edge[W], edge[E]]))
		return out
	if m == (S | N):
		out.append(PackedVector3Array([edge[N], edge[S]]))
		return out
	# A quarter curve between two perpendicular links (arc around the corner).
	for pair in [[E, S], [S, W], [W, N], [N, E]]:
		if m == (int(pair[0]) | int(pair[1])):
			var a: Vector3 = edge[pair[0]]
			var b: Vector3 = edge[pair[1]]
			var corner := Vector3(a.x if absf(a.x - T * 0.5) > 0.1 else b.x, 0, a.z if absf(a.z - T * 0.5) > 0.1 else b.z)
			var pts := PackedVector3Array()
			for i in 7:
				var t := float(i) / 6.0
				var va := a - corner
				var vb := b - corner
				var ang := t * PI * 0.5
				pts.append(corner + va * cos(ang) + vb * sin(ang))
			out.append(pts)
			return out
	# Ends and junctions: a straight piece through when both opposite links
	# exist, stubs from the centre for the others.
	if m & E and m & W:
		out.append(PackedVector3Array([edge[W], edge[E]]))
	else:
		for k in [E, W]:
			if m & k:
				out.append(PackedVector3Array([mid, edge[k]]))
	if m & S and m & N:
		out.append(PackedVector3Array([edge[N], edge[S]]))
	else:
		for k in [S, N]:
			if m & k:
				out.append(PackedVector3Array([mid, edge[k]]))
	return out


## Calls fn(p, dir, len) for each segment of every path.
static func _segments(paths: Array[PackedVector3Array], fn: Callable) -> void:
	for pts in paths:
		for i in pts.size() - 1:
			var a := pts[i]
			var b := pts[i + 1]
			fn.call(a, b)


static func _rail(c: BuildingKit.Ctx, paths: Array[PackedVector3Array], stage: int) -> void:
	var bb := c.b
	if stage == 0:
		_segments(paths, func(a: Vector3, b: Vector3) -> void:
			bb.beam("plain", a + Vector3(0, 0.3, 0), b + Vector3(0, 0.3, 0), 0.015, Color(0.95, 0.92, 0.85)))
		for pts in paths:
			bb.box("planks", pts[0] + Vector3(-0.04, -0.2, -0.04), pts[0] + Vector3(0.04, 0.45, 0.04), Color(0.62, 0.48, 0.3))
		return
	# Ballast bed: a low trapezoid along each segment.
	_segments(paths, func(a: Vector3, b: Vector3) -> void:
		var dir := (b - a).normalized()
		var side := Vector3(-dir.z, 0, dir.x)
		var ext := dir * 0.08
		BuildingKit._hexa(c, "ballast", [a - ext - side * 0.95 + Vector3(0, -0.1, 0), a - ext + side * 0.95 + Vector3(0, -0.1, 0), b + ext + side * 0.95 + Vector3(0, -0.1, 0), b + ext - side * 0.95 + Vector3(0, -0.1, 0),
			a - ext - side * 0.7 + Vector3(0, 0.18, 0), a - ext + side * 0.7 + Vector3(0, 0.18, 0), b + ext + side * 0.7 + Vector3(0, 0.18, 0), b + ext - side * 0.7 + Vector3(0, 0.18, 0)],
			Color(0.45, 0.4, 0.34)))
	if stage == 1:
		BuildingKit._stone_pile(c, Vector3(T * 0.8, 0.1, T * 0.8), 2)
		return
	# Sleepers every ~0.55 m along the path.
	for pts in paths:
		var acc := 0.25
		for i in pts.size() - 1:
			var a := pts[i]
			var b := pts[i + 1]
			var L := a.distance_to(b)
			var dir := (b - a) / maxf(L, 0.001)
			while acc < L:
				var p := a + dir * acc
				bb.obox("planks", p + Vector3(0, 0.22, 0), Vector3(0.22, 0.09, 1.35), Color(0.36, 0.27, 0.2), atan2(-dir.z, dir.x))
				acc += 0.55
			acc -= L
	if stage == 2:
		bb.obox("steel", Vector3(T * 0.5, 0.35, T * 0.2), Vector3(1.6, 0.08, 0.1), Color(0.45, 0.42, 0.4), 0.3)
		return
	# Rails.
	_segments(paths, func(a: Vector3, b: Vector3) -> void:
		var dir := (b - a).normalized()
		var side := Vector3(-dir.z, 0, dir.x)
		for s in [-1.0, 1.0]:
			var o: Vector3 = side * RAIL_GAUGE * s + Vector3(0, 0.3, 0)
			bb.beam("steel", a + o - dir * 0.02, b + o + dir * 0.02, 0.07, Color(0.52, 0.5, 0.48)))
	c.top(0.4)


## Lattice pylons carry three conductors and an earth wire; pylons stand on
## ends, corners and junctions and on every other straight tile (by seed).
static func _power_line(c: BuildingKit.Ctx, paths: Array[PackedVector3Array], links: int, stage: int) -> void:
	var b := c.b
	var straight := links <= 0 or links == (E | W) or links == (S | N) or links == E or links == W or links == S or links == N
	var pylon := not straight or c.rng.randf() < 0.25 or links <= 0
	var along_x := links <= 0 or (links & (E | W)) != 0
	var mid := Vector3(T * 0.5, 0, T * 0.5)
	var h := 10.0
	var grey := Color(0.55, 0.57, 0.58)
	if stage == 0:
		BuildingKit._stakes(c, 0.5, 0.5, T - 1.0, T - 1.0)
		return
	if pylon:
		b.box("concrete", mid + Vector3(-0.7, -0.4, -0.7), mid + Vector3(0.7, 0.2, 0.7), KitParts.CONCRETES[2])
	if stage == 1:
		return
	var top := h if stage >= 3 else h * 0.55
	if pylon:
		# Four tapering legs with cross bracing.
		var base := 0.55
		var tip := 0.22
		var legs := [Vector3(-1, 0, -1), Vector3(1, 0, -1), Vector3(1, 0, 1), Vector3(-1, 0, 1)]
		for l in legs:
			b.beam("steel", mid + l * base + Vector3(0, 0.2, 0), mid + l * tip + Vector3(0, top, 0), 0.07, grey)
		var y := 0.2
		var k := 0
		while y < top - 0.8:
			var y2 := minf(y + 1.6, top)
			var r0 := lerpf(base, tip, y / top)
			var r1 := lerpf(base, tip, y2 / top)
			for i in 4:
				var la: Vector3 = legs[i]
				var lb: Vector3 = legs[(i + 1) % 4]
				if k % 2 == 0:
					b.beam("steel", mid + la * r0 + Vector3(0, y, 0), mid + lb * r1 + Vector3(0, y2, 0), 0.03, grey)
				else:
					b.beam("steel", mid + lb * r0 + Vector3(0, y, 0), mid + la * r1 + Vector3(0, y2, 0), 0.03, grey)
			y = y2
			k += 1
		if stage >= 3:
			# Cross-arms across the line with insulators.
			var across := Vector3(0, 0, 1) if along_x else Vector3(1, 0, 0)
			for arm in [[h - 2.4, 1.5], [h - 0.9, 1.1]]:
				var ay: float = arm[0]
				var aw: float = arm[1]
				b.beam("steel", mid + Vector3(0, ay, 0) - across * aw, mid + Vector3(0, ay, 0) + across * aw, 0.1, grey)
				for s in [-1.0, 1.0]:
					var p: Vector3 = mid + Vector3(0, ay, 0) + across * aw * s * 0.92
					c.d.cylinder("plain", p - Vector3(0, 0.45, 0), 0.06, 0.06, 0.45, 5, Color(0.55, 0.6, 0.55))
			b.cylinder("steel", mid + Vector3(0, top, 0), 0.08, 0.02, 1.0, 4, grey)
	c.top(top + 1.0)
	if stage < 3:
		return
	# Conductors and the earth wire follow the paths.
	_segments(paths, func(a: Vector3, e: Vector3) -> void:
		var dir := (e - a).normalized()
		var side := Vector3(-dir.z, 0, dir.x)
		for wire in [[h - 2.85, 1.38], [h - 2.85, -1.38], [h - 1.35, 1.0], [h - 1.35, -1.0], [h + 0.95, 0.0]]:
			var o: Vector3 = side * float(wire[1]) + Vector3(0, float(wire[0]), 0)
			b.beam("plain", a + o, e + o, 0.025, Color(0.15, 0.15, 0.16)))


## Avenue tile: the asphalt is painted into the terrain like a paved road
## (ValleyTerrain); the kit adds lane markings along the links, kerbs and a
## pavement on the open sides, and a street tree or lamp on some tiles.
static func _avenue(c: BuildingKit.Ctx, links: int, paths: Array[PackedVector3Array], stage: int) -> void:
	var b := c.b
	if stage < 3:
		BuildingKit._stakes(c, 0.3, 0.3, T - 0.6, T - 0.6)
		return
	var m := links if links > 0 else (E | W)
	b.box("asphalt", Vector3(0, -0.2, 0), Vector3(T, 0.03, T), Color(0.3, 0.3, 0.31))
	# Dashed centre marking.
	_segments(paths, func(a: Vector3, e: Vector3) -> void:
		var L := a.distance_to(e)
		var dir := (e - a) / maxf(L, 0.001)
		var t := 0.15
		while t < L - 0.1:
			var p0 := a + dir * t
			var p1 := a + dir * minf(t + 0.5, L)
			b.beam("plain", p0 + Vector3(0, 0.035, 0), p1 + Vector3(0, 0.035, 0), 0.08, Color(0.92, 0.9, 0.82))
			t += 1.0)
	# Pavement and kerb on sides without a neighbour.
	var sides := [[S, Vector3(0, 0, T - 0.45), Vector3(T, 0, T)], [N, Vector3(0, 0, 0), Vector3(T, 0, 0.45)],
		[E, Vector3(T - 0.45, 0, 0), Vector3(T, 0, T)], [W, Vector3(0, 0, 0), Vector3(0.45, 0, T)]]
	var open: Array = []
	for sd in sides:
		if m & int(sd[0]) == 0:
			var a: Vector3 = sd[1]
			var e: Vector3 = sd[2]
			b.box("paving", Vector3(a.x, -0.2, a.z), Vector3(e.x, 0.15, e.z), Color(0.68, 0.66, 0.62))
			open.append(sd)
	if not open.is_empty():
		var sd: Array = open[0]
		var p := (Vector3(sd[1]) + Vector3(sd[2])) * 0.5 + Vector3(0, 0.15, 0)
		var r := c.rng.randf()
		if r < 0.3:
			KitParts.tree(c, p, 0.75)
		elif r < 0.55:
			KitParts.street_lamp(c, p, true)


## Elevated guideway on concrete columns (columns on ends, corners and every
## other straight tile) with a lit edge strip.
static func _monorail(c: BuildingKit.Ctx, paths: Array[PackedVector3Array], links: int, stage: int) -> void:
	var b := c.b
	var mid := Vector3(T * 0.5, 0, T * 0.5)
	var h := 6.5
	var col := Color(0.82, 0.8, 0.76)
	var straight := links <= 0 or links == (E | W) or links == (S | N)
	var column := not straight or c.rng.randf() < 0.5 or links <= 0
	if stage == 0:
		BuildingKit._stakes(c, 0.5, 0.5, T - 1.0, T - 1.0)
		return
	if column:
		b.box("concrete", mid + Vector3(-0.6, -0.4, -0.6), mid + Vector3(0.6, 0.15, 0.6), col.darkened(0.1))
		if stage >= 2:
			b.cylinder("concrete", mid + Vector3(0, 0.15, 0), 0.32, 0.3, (h - 0.6 if stage >= 3 else h * 0.5), 10, col, false)
	if stage < 3:
		return
	if column:
		b.box("concrete", mid + Vector3(-0.7, h - 0.8, -0.7), mid + Vector3(0.7, h - 0.5, 0.7), col)
	_segments(paths, func(a: Vector3, e: Vector3) -> void:
		var dir := (e - a).normalized()
		var side := Vector3(-dir.z, 0, dir.x)
		var y0 := Vector3(0, h - 0.5, 0)
		BuildingKit._hexa(c, "concrete", [a - side * 0.38 + y0, a + side * 0.38 + y0, e + side * 0.38 + y0, e - side * 0.38 + y0,
			a - side * 0.38 + y0 + Vector3(0, 0.9, 0), a + side * 0.38 + y0 + Vector3(0, 0.9, 0), e + side * 0.38 + y0 + Vector3(0, 0.9, 0), e - side * 0.38 + y0 + Vector3(0, 0.9, 0)], col)
		for s in [-1.0, 1.0]:
			var o: Vector3 = side * 0.4 * s + Vector3(0, h + 0.2, 0)
			c.d.beam("lamp", a + o, e + o, 0.04, Color(0.55, 0.75, 1.0)))
	c.top(h + 0.5)
