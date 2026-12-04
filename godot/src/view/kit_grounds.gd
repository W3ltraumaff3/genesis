class_name KitGrounds
extends RefCounted
## Landmark grounds (graphics.md §8): the garden ring a landmark keeps
## inside its footprint so it never vanishes between its neighbours
## (ViewCatalog.LANDMARK_SHAPE "grounds", landmark_area). Lawn, gravel
## paths, clipped hedges, flower beds, trees at the edge and fountains;
## styles: "palace" (a long reflecting pool on the front axis between
## cypress rows), "plaza" (a round paved plaza with a ring of water jets
## and light strips) and "formal" (a hedged lawn border). Frame: the whole
## footprint, x 0..w, z 0..d metres, front +Z; `area` is the building.
## Small parts (flowers, jets, benches) go to the near-only detail mesh.

const LAWN := Color(0.36, 0.55, 0.2)
const LAWN_DARK := Color(0.3, 0.48, 0.17)
const HEDGE := Color(0.17, 0.35, 0.13)
const GRAVEL := Color(0.8, 0.74, 0.62)
const MARBLE := Color(0.93, 0.91, 0.87)
const WATER := Color(0.16, 0.34, 0.42)
const JET := Color(0.86, 0.94, 1.0)
const STRIP := Color(0.55, 0.88, 1.0)
const BLOOMS := [Color(0.95, 0.3, 0.4), Color(0.98, 0.82, 0.2), Color(0.98, 0.96, 0.92), Color(0.62, 0.4, 0.9), Color(0.98, 0.55, 0.2)]


## `model`: a GLB model stands in the area (it brings its own terrace, so
## the palace pool starts closer).
static func garden(c: BuildingKit.Ctx, style: String, w: float, d: float, area: Rect2, model := false) -> void:
	match style:
		"palace": _palace(c, w, d, area, model)
		"plaza": _plaza(c, w, d, area)
		"moat": _moat(c, w, d, area)
		_: _formal(c, w, d, area)


## Before the landmark is finished the ring is a raw site: dirt, materials.
static func site(c: BuildingKit.Ctx, w: float, d: float, area: Rect2) -> void:
	var dirt := Color(0.45, 0.35, 0.24)
	_around(c, "plain", w, d, area, -0.3, 0.03, dirt)
	var front := area.end.y
	if d - front > 2.0:
		BuildingKit._logs(c, Vector3(w * 0.2, 0, front + (d - front) * 0.5), 4, 1.8)
		BuildingKit._stone_pile(c, Vector3(w * 0.75, 0, front + (d - front) * 0.5), 5)
	else:
		BuildingKit._logs(c, Vector3(area.position.x * 0.5 + 0.2, 0, d * 0.3), 3, 1.6)
		BuildingKit._stone_pile(c, Vector3(w - area.position.x * 0.5, 0, d * 0.6), 4)


# --- styles ------------------------------------------------------------------

## Charbagh: lawn quarters, a long reflecting pool on the axis between
## cypresses, gravel walks round the terrace, hedged borders, flower beds,
## two round fountains, lanterns and trees at the edge.
static func _palace(c: BuildingKit.Ctx, w: float, d: float, area: Rect2, model: bool) -> void:
	var b := c.b
	var cx := w * 0.5
	lawn(c, w, d)
	var front := area.end.y
	# Gravel walk round the terrace and the paved axis to the street.
	_around(c, "plain", w, d, area.grow(1.0), 0.0, 0.14, GRAVEL, area)
	var pool := pool_rect(w, d, area, model)
	var z_pool0 := pool.position.y
	var z_pool1 := pool.end.y
	b.box("paving", Vector3(cx - 2.6, 0.0, front), Vector3(cx + 2.6, 0.15, d), KitParts.LIGHT_STONE)
	# The reflecting pool with its marble coping.
	reflecting_pool(c, pool)
	for k in 3:
		var z := lerpf(z_pool0 + 1.0, z_pool1 - 1.0, float(k) / 2.0)
		_jet(c, Vector3(cx, 0.1, z), 0.9)
	# Cypress rows along the axis.
	var n := maxi(2, int((d - front - 1.0) / 1.6))
	for i in n:
		var z := front + 1.0 + (d - front - 2.0) * (float(i) + 0.5) / float(n)
		for sx: float in [-1.0, 1.0]:
			cypress(c, Vector3(cx + sx * 3.3, 0.1, z), 1.0 + 0.08 * float(i % 2))
	# Lawn quarters either side: flower borders and a round fountain each.
	for sx: float in [-1.0, 1.0]:
		var x0: float = cx + sx * 4.1
		var x1: float = (w - 0.9) if sx > 0.0 else 0.9
		var lo := minf(x0, x1)
		var hi := maxf(x0, x1)
		if hi - lo < 2.0:
			continue
		var mid := Vector3((lo + hi) * 0.5, 0.0, front + (d - front) * 0.5)
		round_fountain(c, mid, minf(1.3, (hi - lo) * 0.3))
		flower_bed(c, Rect2(lo + 0.3, d - 1.3, hi - lo - 0.6, 0.6))
		flower_bed(c, Rect2(lo + 0.3, front + 1.0, hi - lo - 0.6, 0.6))
	# Lanterns at the pool corners, benches facing the water.
	for sx: float in [-1.0, 1.0]:
		for z in [z_pool0 - 0.3, z_pool1 + 0.2]:
			KitParts.street_lamp(c, Vector3(cx + sx * 2.1, 0.08, z), false)
		BuildingKit._bench(c, Vector3(cx + sx * 4.0, 0.1, (z_pool0 + z_pool1) * 0.5), -sx * PI * 0.5, 1.4)
	# Hedges round the edge (a gate on the axis), trees along sides and back.
	hedge_border(c, w, d, 6.0)
	_edge_trees(c, w, d, area)


## The plaza round a tower whose octagonal base fills the building area:
## paving with a light strip round the base, planted corner gardens with a
## marble curb, trees and lamps where the octagon leaves the lot corners
## free (the Sky Spire's wings land in them).
static func _plaza(c: BuildingKit.Ctx, w: float, d: float, area: Rect2) -> void:
	var b := c.b
	var cx := area.get_center().x
	var cz := area.get_center().y
	b.box("paving", Vector3(0.0, -0.3, 0.0), Vector3(w, 0.18, d), KitParts.LIGHT_STONE.lightened(0.04), 0.9)
	var a := minf(area.size.x, area.size.y) * 0.5 - 0.3
	KitMarvels.ring_cap(c, "lamp", KitMarvels.ring(cx, cz, a + 1.0), KitMarvels.ring(cx, cz, a + 0.85), 0.2, STRIP)
	var e := a * 0.414
	var reach := cx + cz + a + e + 1.3
	for k in 4:
		var sx := -1.0 if k % 2 == 0 else 1.0
		var sz := -1.0 if k < 2 else 1.0
		# The triangle between the lot corner and a line parallel to the chamfer.
		var corner := Vector2(cx + sx * (w * 0.5 - 0.3), cz + sz * (d * 0.5 - 0.3))
		var off := reach - cx - cz
		var on_z := Vector2(cx + sx * (off - (d * 0.5 - 0.3)), corner.y)
		var on_x := Vector2(corner.x, cz + sz * (off - (w * 0.5 - 0.3)))
		if absf(on_z.x - cx) >= w * 0.5 - 0.6:
			continue
		_planter(c, [corner, on_z, on_x])
		var mid := (corner + on_z + on_x) / 3.0
		var diag := Vector2(sx, sz).normalized()
		var across := Vector2(-diag.y, diag.x)
		for s: float in [-1.0, 1.0]:
			var t := mid + across * s * 1.7 - diag * 0.4
			round_tree(c, Vector3(t.x, 0.55, t.y), 0.75)
		var lp := mid + diag * 1.4
		KitParts.street_lamp(c, Vector3(lp.x, 0.55, lp.y), true)
		flower_bed(c, Rect2(mid.x - 0.5 - diag.x * 2.0, mid.y - 0.3 - diag.y * 2.0, 1.0, 0.6))
	c.light(Vector3(cx, 0.4, cz + a + 1.5))


## A raised planter on the polygon `pts`: marble curb, lawn top, a light
## strip on the curb.
static func _planter(c: BuildingKit.Ctx, pts: Array) -> void:
	var b := c.b
	var mid := Vector2.ZERO
	for p: Vector2 in pts:
		mid += p
	mid /= float(pts.size())
	var top := 0.55
	for i in pts.size():
		var p: Vector2 = pts[i]
		var q: Vector2 = pts[(i + 1) % pts.size()]
		var out := Vector3((p + q).x * 0.5 - mid.x, 0, (p + q).y * 0.5 - mid.y)
		var L := p.distance_to(q)
		b.quad_uv("ashlar", Vector3(p.x, top, p.y), Vector3(q.x, top, q.y), Vector3(q.x, 0.0, q.y), Vector3(p.x, 0.0, p.y),
			Vector2(0, 0), Vector2(L, 0), Vector2(L, top), Vector2(0, top), MARBLE, out)
		b.beam("lamp", Vector3(p.x, top + 0.03, p.y).lerp(Vector3(mid.x, top + 0.03, mid.y), 0.04),
			Vector3(q.x, top + 0.03, q.y).lerp(Vector3(mid.x, top + 0.03, mid.y), 0.04), 0.08, STRIP)
	for i in pts.size():
		var p: Vector2 = pts[i]
		var q: Vector2 = pts[(i + 1) % pts.size()]
		b.tri_n("plain", Vector3(mid.x, top, mid.y), Vector3(p.x, top, p.y), Vector3(q.x, top, q.y), LAWN, Vector3.UP)


## A paved ring round a model that fills its lot: a water channel along
## the lot edge with jets (open on the four axes), marble coping with a
## light strip, modern lamps on the corners.
static func _moat(c: BuildingKit.Ctx, w: float, d: float, area: Rect2) -> void:
	var b := c.b
	b.box("paving", Vector3(0.0, -0.3, 0.0), Vector3(w, 0.18, d), KitParts.LIGHT_STONE.lightened(0.04), 0.9)
	var m := 0.12
	var cw := minf(1.3, area.position.x - m - 0.35)
	if cw < 0.3:
		return
	var gate := 3.2
	# Each side as [start, end] along it with a gap in the middle.
	for side in 4:
		var horizontal := side < 2
		var length := w if horizontal else d
		for half in 2:
			var s0 := m if half == 0 else length * 0.5 + gate * 0.5
			var s1 := length * 0.5 - gate * 0.5 if half == 0 else length - m
			var r := Rect2()
			if horizontal:
				var z0 := m if side == 0 else d - m - cw
				r = Rect2(s0, z0, s1 - s0, cw)
			else:
				var x0 := m if side == 2 else w - m - cw
				r = Rect2(x0, s0, cw, s1 - s0)
			_channel(c, r)
			var n := int((s1 - s0) / 2.4)
			for i in n:
				var t := (float(i) + 0.5) / float(n)
				var p := Vector3(r.position.x + r.size.x * (t if horizontal else 0.5), 0.32,
					r.position.y + r.size.y * (0.5 if horizontal else t))
				_jet(c, p, 0.9)
	for k in 4:
		var px := 0.6 if k % 2 == 0 else w - 1.9
		var pz := 0.75 if k < 2 else d - 0.75
		KitParts.street_lamp(c, Vector3(px, 0.18, pz), true)
	c.light(Vector3(w * 0.5, 0.4, d - 0.8))


## A straight stretch of channel: marble coping round water, a light strip.
static func _channel(c: BuildingKit.Ctx, r: Rect2) -> void:
	var b := c.b
	var t := 0.14
	var horizontal := r.size.x > r.size.y
	# Marble coping along the long sides, a dark mirror of water between.
	b.box("ashlar", Vector3(r.position.x - t, 0.0, r.position.y - t), Vector3(r.end.x + t, 0.3, r.end.y + t), MARBLE)
	if horizontal:
		b.box("ashlar", Vector3(r.position.x - t, 0.3, r.position.y - t), Vector3(r.end.x + t, 0.46, r.position.y), MARBLE)
		b.box("ashlar", Vector3(r.position.x - t, 0.3, r.end.y), Vector3(r.end.x + t, 0.46, r.end.y + t), MARBLE)
	else:
		b.box("ashlar", Vector3(r.position.x - t, 0.3, r.position.y - t), Vector3(r.position.x, 0.46, r.end.y + t), MARBLE)
		b.box("ashlar", Vector3(r.end.x, 0.3, r.position.y - t), Vector3(r.end.x + t, 0.46, r.end.y + t), MARBLE)
	b.box("mirror", Vector3(r.position.x, 0.3, r.position.y), Vector3(r.end.x, 0.4, r.end.y), WATER.lightened(0.1))
	if horizontal:
		b.box("lamp", Vector3(r.position.x, 0.46, r.end.y + 0.02), Vector3(r.end.x, 0.5, r.end.y + 0.1), STRIP)
	else:
		b.box("lamp", Vector3(r.end.x + 0.02, 0.46, r.position.y), Vector3(r.end.x + 0.1, 0.5, r.end.y), STRIP)


## A hedged lawn border with flower beds (smaller landmarks).
static func _formal(c: BuildingKit.Ctx, w: float, d: float, area: Rect2) -> void:
	lawn(c, w, d)
	_around(c, "plain", w, d, area.grow(0.6), 0.0, 0.14, GRAVEL, area)
	c.b.box("paving", Vector3(w * 0.5 - 1.2, 0.0, area.end.y), Vector3(w * 0.5 + 1.2, 0.15, d), KitParts.LIGHT_STONE)
	hedge_border(c, w, d, 2.6)
	_edge_trees(c, w, d, area)


# --- pieces ------------------------------------------------------------------

## The reflecting pool of the "palace" grounds (x/z metres in the footprint):
## clear of the procedural palace's front stairs, closer to a GLB model.
static func pool_rect(w: float, d: float, area: Rect2, model := false) -> Rect2:
	var z0 := area.end.y + (1.2 if model else 3.0)
	return Rect2(w * 0.5 - 1.4, z0, 2.8, maxf(d - 1.2 - z0, 1.0))


static func lawn(c: BuildingKit.Ctx, w: float, d: float) -> void:
	c.b.box("plain", Vector3(0.0, -0.3, 0.0), Vector3(w, 0.1, d), LAWN, 0.9)


## Clipped hedges 0.35 m inside the footprint edge, a gate of `gate`
## metres on the front axis.
static func hedge_border(c: BuildingKit.Ctx, w: float, d: float, gate: float) -> void:
	var m := 0.35
	var t := 0.55
	var h := 0.75
	var cx := w * 0.5
	_hedge(c, Vector3(m, 0, m), Vector3(w - m, h, m + t))
	_hedge(c, Vector3(m, 0, m), Vector3(m + t, h, d - m))
	_hedge(c, Vector3(w - m - t, 0, m), Vector3(w - m, h, d - m))
	_hedge(c, Vector3(m, 0, d - m - t), Vector3(cx - gate * 0.5, h, d - m))
	_hedge(c, Vector3(cx + gate * 0.5, 0, d - m - t), Vector3(w - m, h, d - m))
	for sx: float in [-1.0, 1.0]:
		# Clipped balls on the gate posts.
		var p := Vector3(cx + sx * (gate * 0.5 + 0.3), 0.0, d - m - t * 0.5)
		c.b.blob("plain", p + Vector3(0, h + 0.3, 0), Vector3(0.4, 0.38, 0.4), HEDGE.lightened(0.08), c.rng, 0.05)


static func _hedge(c: BuildingKit.Ctx, mn: Vector3, mx: Vector3) -> void:
	c.b.box("plain", mn, mx, HEDGE.lerp(LAWN_DARK, c.rng.randf() * 0.3), 0.7)
	c.d.box("plain", Vector3(mn.x + 0.05, mx.y, mn.z + 0.05), Vector3(mx.x - 0.05, mx.y + 0.06, mx.z - 0.05), HEDGE.lightened(0.12))


## A tall slim cypress.
static func cypress(c: BuildingKit.Ctx, p: Vector3, s := 1.0) -> void:
	c.b.cylinder("timber", p, 0.09 * s, 0.07 * s, 0.7 * s, 5, Color(0.3, 0.22, 0.15), false)
	c.b.blob("plain", p + Vector3(0, 2.3 * s, 0), Vector3(0.55, 2.0, 0.55) * s, HEDGE.lerp(Color(0.2, 0.32, 0.16), c.rng.randf()), c.rng, 0.06)
	c.top(p.y + 4.3 * s)


## A round garden tree without planter.
static func round_tree(c: BuildingKit.Ctx, p: Vector3, s := 1.0) -> void:
	var b := c.b
	b.cylinder("timber", p, 0.13 * s, 0.09 * s, 2.2 * s, 6, Color(0.32, 0.24, 0.17))
	b.blob("plain", p + Vector3(0, 2.9 * s, 0), Vector3(1.25, 1.1, 1.25) * s, BuildingKit.LEAF.lerp(Color(0.34, 0.54, 0.18), c.rng.randf()), c.rng, 0.2)
	b.blob("plain", p + Vector3(0.45, 2.4, 0.25) * s, Vector3(0.75, 0.6, 0.75) * s, BuildingKit.LEAF.lerp(Color(0.26, 0.46, 0.15), c.rng.randf()), c.rng, 0.2)
	c.top(p.y + 4.1 * s)


## Trees along the sides and the back of the ring (where it is wide enough).
static func _edge_trees(c: BuildingKit.Ctx, w: float, d: float, area: Rect2) -> void:
	var side := area.position.x
	if side >= 1.6:
		var n := maxi(1, int(area.size.y / 4.5))
		for i in n:
			var z := area.position.y + area.size.y * (float(i) + 0.5) / float(n)
			round_tree(c, Vector3(side * 0.5, 0.1, z), _fit_tree(side))
			round_tree(c, Vector3(w - side * 0.5, 0.1, z), _fit_tree(side))
	var back := area.position.y
	if back >= 1.6:
		var n := maxi(2, int(w / 5.0))
		for i in n:
			var x := w * (float(i) + 0.5) / float(n)
			if absf(x - w * 0.5) < 2.0:
				continue
			round_tree(c, Vector3(x, 0.1, back * 0.5), _fit_tree(back))


## Tree scale whose crown stays inside a strip `width` metres wide.
static func _fit_tree(width: float) -> float:
	return clampf((width * 0.5 - 0.1) / 1.45, 0.5, 1.0)


## Flower bed: soil with rows of blooms (detail).
static func flower_bed(c: BuildingKit.Ctx, r: Rect2) -> void:
	c.b.box("plain", Vector3(r.position.x, 0.0, r.position.y), Vector3(r.end.x, 0.16, r.end.y), Color(0.32, 0.22, 0.14), 0.8)
	var col: Color = BLOOMS[c.rng.randi_range(0, BLOOMS.size() - 1)]
	var x := r.position.x + 0.2
	while x < r.end.x - 0.1:
		var z := r.position.y + 0.15
		while z < r.end.y - 0.05:
			c.d.blob("plain", Vector3(x, 0.2, z), Vector3(0.14, 0.12, 0.14), BuildingKit.LEAF.lerp(Color(0.35, 0.58, 0.2), c.rng.randf()), null, 0.0, 0)
			c.d.blob("plain", Vector3(x, 0.3, z), Vector3(0.09, 0.07, 0.09), col.lerp(Color.WHITE, c.rng.randf() * 0.2), null, 0.0, 0)
			z += 0.3
		x += 0.35


## Long still pool with marble coping (the "mirror" material).
static func reflecting_pool(c: BuildingKit.Ctx, r: Rect2) -> void:
	var b := c.b
	var t := 0.28
	b.box("ashlar", Vector3(r.position.x - t, 0.0, r.position.y - t), Vector3(r.end.x + t, 0.22, r.position.y), MARBLE)
	b.box("ashlar", Vector3(r.position.x - t, 0.0, r.end.y), Vector3(r.end.x + t, 0.22, r.end.y + t), MARBLE)
	b.box("ashlar", Vector3(r.position.x - t, 0.0, r.position.y), Vector3(r.position.x, 0.22, r.end.y), MARBLE)
	b.box("ashlar", Vector3(r.end.x, 0.0, r.position.y), Vector3(r.end.x + t, 0.22, r.end.y), MARBLE)
	b.box("mirror", Vector3(r.position.x, 0.0, r.position.y), Vector3(r.end.x, 0.16, r.end.y), WATER.darkened(0.2))


## Round fountain: marble basin, water, a pedestal bowl and jets.
static func round_fountain(c: BuildingKit.Ctx, p: Vector3, r: float) -> void:
	var b := c.b
	b.cylinder("ashlar", p + Vector3(0, -0.2, 0), r, r, 0.6, 16, MARBLE, true, false)
	b.cylinder("water", p + Vector3(0, 0.36, 0), r - 0.14, r - 0.14, 0.02, 16, WATER, true, true)
	b.cylinder("ashlar", p + Vector3(0, 0.3, 0), 0.16, 0.12, 0.8, 8, MARBLE, true, true)
	b.cylinder("ashlar", p + Vector3(0, 1.05, 0), 0.14, r * 0.42, 0.14, 12, MARBLE, true, true)
	_jet(c, p + Vector3(0, 1.2, 0), 0.7)
	for k in 6:
		var a := TAU * float(k) / 6.0
		c.d.beam("plain", p + Vector3(cos(a) * r * 0.4, 1.18, sin(a) * r * 0.4), p + Vector3(cos(a) * r * 0.75, 0.4, sin(a) * r * 0.75), 0.03, JET)
	c.top(p.y + 1.9)


## A water jet: a thin rising column with a falling crown (detail).
static func _jet(c: BuildingKit.Ctx, p: Vector3, h: float) -> void:
	c.d.cylinder("plain", p, 0.05, 0.02, h, 5, JET)
	c.d.blob("plain", p + Vector3(0, h, 0), Vector3(0.12, 0.08, 0.12), JET, null, 0.0, 0)


## Flat ring sector r0..r1, a0..a1 at y0..y1 (a short curved box).
static func _ring_piece(c: BuildingKit.Ctx, key: String, cx: float, cz: float, r0: float, r1: float, a0: float, a1: float,
		y0: float, y1: float, col: Color) -> void:
	var b := c.b
	var o := Vector3(cx, 0, cz)
	var d0 := Vector3(cos(a0), 0, sin(a0))
	var d1 := Vector3(cos(a1), 0, sin(a1))
	var p00 := o + d0 * r0
	var p01 := o + d1 * r0
	var p10 := o + d0 * r1
	var p11 := o + d1 * r1
	var up := Vector3(0, y1, 0)
	var dn := Vector3(0, y0, 0)
	b.quad_uv(key, p00 + up, p10 + up, p11 + up, p01 + up, Vector2(p00.x, p00.z), Vector2(p10.x, p10.z), Vector2(p11.x, p11.z),
		Vector2(p01.x, p01.z), col, Vector3.UP)
	var la := (p11 - p10).length()
	b.quad_uv(key, p10 + up, p11 + up, p11 + dn, p10 + dn, Vector2(0, 0), Vector2(la, 0), Vector2(la, y1 - y0), Vector2(0, y1 - y0), col,
		(d0 + d1).normalized())
	var lb := (p01 - p00).length()
	b.quad_uv(key, p00 + up, p01 + up, p01 + dn, p00 + dn, Vector2(0, 0), Vector2(lb, 0), Vector2(lb, y1 - y0), Vector2(0, y1 - y0), col,
		-(d0 + d1).normalized())


## Boxes covering `outer` (default the footprint) minus `hole` (default the
## building area) at y0..y1.
static func _around(c: BuildingKit.Ctx, key: String, w: float, d: float, hole: Rect2, y0: float, y1: float, col: Color,
		inner := Rect2()) -> void:
	# With `inner` given, `hole` is the outer rectangle and `inner` the hole.
	var outer := Rect2(0, 0, w, d)
	var h := hole
	if inner.size != Vector2.ZERO:
		outer = hole
		h = inner
	var b := c.b
	if h.position.y > outer.position.y:
		b.box(key, Vector3(outer.position.x, y0, outer.position.y), Vector3(outer.end.x, y1, h.position.y), col, 0.9)
	if outer.end.y > h.end.y:
		b.box(key, Vector3(outer.position.x, y0, h.end.y), Vector3(outer.end.x, y1, outer.end.y), col, 0.9)
	if h.position.x > outer.position.x:
		b.box(key, Vector3(outer.position.x, y0, h.position.y), Vector3(h.position.x, y1, h.end.y), col, 0.9)
	if outer.end.x > h.end.x:
		b.box(key, Vector3(h.end.x, y0, h.position.y), Vector3(outer.end.x, y1, h.end.y), col, 0.9)
