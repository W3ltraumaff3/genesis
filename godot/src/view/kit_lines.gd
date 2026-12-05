class_name KitLines
extends RefCounted
## Network tiles (graphics.md §8): avenues (rail, power lines and the
## monorail were retired in 0.3.1). Each tile joins the neighbours given by the link mask (E 1,
## W 2, S 4, N 8; -1 unknown = a straight piece along X): a straight piece,
## a quarter curve between two perpendicular links, or stubs from the centre
## for ends and junctions. The tile spans x and z 0..2 m.

const T := World.TILE_SIZE
const E := 1
const W := 2
const S := 4
const N := 8


static func build(c: BuildingKit.Ctx, type: String, w: float, d: float, stage: int, links: int) -> void:
	var paths := paths_for(links)
	match type:
		"road_avenue": _avenue(c, links, paths, stage)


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
