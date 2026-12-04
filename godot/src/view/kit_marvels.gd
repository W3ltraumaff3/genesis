class_name KitMarvels
extends RefCounted
## Procedural designs of the two late marvels (graphics.md §8), drawn when
## ViewCatalog.LANDMARK_SHAPE says "model": "procedural" (and as the fallback
## while no GLB exists): the Crystal Palace, a crystal Taj Mahal on a marble
## terrace, and the Sky Spire, a 170 m terraced tower that tapers to a
## glowing needle. Frame: the landmark's building area (x 0..w, z 0..d,
## front +Z); KitGrounds lays the gardens around it.

const MARBLE := Color(0.94, 0.92, 0.88)
const MARBLE_SHADE := Color(0.84, 0.81, 0.76)
const CRYSTAL := Color(0.72, 0.9, 1.0)
const GOLD := Color(0.96, 0.78, 0.3)
const WHITE_FIN := Color(0.92, 0.92, 0.9)
const LIGHT_LINE := Color(0.62, 0.9, 1.0)
const SPIRE_GLASS := Color(0.55, 0.75, 0.92)
const GREEN := Color(0.26, 0.5, 0.18)


# =============================================================================
# Crystal Palace
# =============================================================================

## Marble terrace with front steps, an octagonal crystal hall with white
## pishtaq portals, four corner chhatris, a crystal onion dome on a drum with
## white ribs and a gold finial reaching `h`, four crystal minarets.
static func crystal_palace(c: BuildingKit.Ctx, w: float, d: float, h: float) -> void:
	var b := c.b
	var cx := w * 0.5
	var cz := d * 0.5
	var ty := 1.0
	# Terrace with a cornice and steps down to the garden axis.
	b.box("ashlar", Vector3(0.1, -0.5, 0.1), Vector3(w - 0.1, ty, d - 0.1), MARBLE_SHADE)
	b.box("ashlar", Vector3(0.0, ty - 0.18, 0.0), Vector3(w, ty, d), MARBLE)
	for s in 3:
		var z := d + 0.35 * float(3 - s)
		b.box("ashlar", Vector3(cx - 3.2, -0.3, d - 0.1), Vector3(cx + 3.2, ty * float(s + 1) / 4.0, z), MARBLE.darkened(0.03 * float(s)))
	# The hall.
	var a := minf(d * 0.5 - 0.6, 4.0)
	var ch := a * 0.3
	var wall_top := ty + 7.4
	var hall := octo(cx, cz, a, ch)
	walls(c, "crystal", hall, ty, wall_top, CRYSTAL)
	var cornice := octo(cx, cz, a + 0.18, ch)
	walls(c, "ashlar", cornice, wall_top, wall_top + 0.5, MARBLE)
	cap(c, "ashlar", cornice, wall_top + 0.5, MARBLE)
	# Pishtaq portals on the four main faces (the front one lit).
	for k in 4:
		c.push(Vector3(cx, 0, cz), PI * 0.5 * float(k))
		_pishtaq(c, a, ty, wall_top + 1.1, k == 0)
		c.pop()
	# Chhatris on the roof corners.
	var r := a - ch * 0.5 - 0.7
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_chhatri(c, Vector3(cx + sx * r * 0.82, wall_top + 0.5, cz + sz * r * 0.82), 0.62)
	# Drum, onion dome with ribs, finial.
	var dy := wall_top + 0.5
	b.cylinder("crystal", Vector3(cx, dy, cz), 2.9, 2.9, 2.0, 20, CRYSTAL, false, true)
	b.cylinder("ashlar", Vector3(cx, dy + 2.0, cz), 3.1, 3.1, 0.3, 20, MARBLE, true, true)
	var base := dy + 2.3
	var prof: Array[Vector2] = [Vector2(2.95, 0.0), Vector2(3.45, 0.8), Vector2(3.8, 1.9), Vector2(3.75, 3.0), Vector2(3.3, 4.1),
		Vector2(2.45, 5.0), Vector2(1.4, 5.8), Vector2(0.55, 6.5), Vector2(0.14, 6.9), Vector2(0.0, 7.0)]
	lathe(c, "crystal", Vector3(cx, base, cz), prof, 24, CRYSTAL)
	for k in 8:
		var ang := TAU * float(k) / 8.0
		var dir := Vector3(cos(ang), 0, sin(ang))
		for j in prof.size() - 2:
			var p0 := Vector3(cx, base + prof[j].y, cz) + dir * (prof[j].x + 0.04)
			var p1 := Vector3(cx, base + prof[j + 1].y, cz) + dir * (prof[j + 1].x + 0.04)
			b.beam("ashlar", p0, p1, 0.12, MARBLE)
	var top := base + 7.0
	b.cylinder("metal", Vector3(cx, top - 0.1, cz), 0.2, 0.1, 1.3, 8, GOLD, false)
	b.blob("metal", Vector3(cx, top + 1.5, cz), Vector3(0.32, 0.32, 0.32), GOLD)
	b.cylinder("metal", Vector3(cx, top + 1.75, cz), 0.09, 0.0, maxf(h - top - 1.75, 0.5), 6, GOLD, false)
	c.top(maxf(h, top + 2.25))
	# Minarets on the terrace corners.
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_minaret(c, Vector3(cx + sx * (cx - 0.95), ty, cz + sz * (cz - 0.95)), h * 0.8 - ty)
	c.glow(Vector3(cx, dy + 1.0, cz + 3.0))


## A pishtaq on the face at z = a (local frame of the face): white pilasters
## and lintel rising above the roof, a pointed arch, a lit doorway (front).
static func _pishtaq(c: BuildingKit.Ctx, a: float, y0: float, y1: float, door: bool) -> void:
	var b := c.b
	var z0 := a - 0.05
	var z1 := a + 0.32
	var hw := minf(1.9, a * 0.5)
	b.box("ashlar", Vector3(-hw - 0.4, y0, z0), Vector3(-hw, y1, z1), MARBLE)
	b.box("ashlar", Vector3(hw, y0, z0), Vector3(hw + 0.4, y1, z1), MARBLE)
	b.box("ashlar", Vector3(-hw - 0.4, y1 - 1.0, z0), Vector3(hw + 0.4, y1, z1), MARBLE)
	var spring := y0 + (y1 - y0) * 0.5
	var apex := y1 - 1.3
	b.beam("ashlar", Vector3(-hw, spring, z1 - 0.12), Vector3(0, apex, z1 - 0.12), 0.24, MARBLE)
	b.beam("ashlar", Vector3(hw, spring, z1 - 0.12), Vector3(0, apex, z1 - 0.12), 0.24, MARBLE)
	b.box("ashlar", Vector3(-hw, y0, z0), Vector3(hw, y0 + 0.25, z1), MARBLE_SHADE)
	if door:
		b.box("lamp", Vector3(-0.75, y0 + 0.25, a + 0.02), Vector3(0.75, y0 + 3.0, a + 0.1), Color(1.0, 0.86, 0.6))
		c.light(Vector3(0, y0 + 1.6, a + 0.8))


## A small domed kiosk on four slim columns.
static func _chhatri(c: BuildingKit.Ctx, p: Vector3, r: float) -> void:
	var b := c.b
	b.cylinder("ashlar", p, r, r, 0.2, 10, MARBLE, true, false)
	for k in 4:
		var ang := TAU * float(k) / 4.0 + PI * 0.25
		b.cylinder("ashlar", p + Vector3(cos(ang) * r * 0.7, 0.2, sin(ang) * r * 0.7), 0.07, 0.07, 1.1, 5, MARBLE, false)
	b.cylinder("ashlar", p + Vector3(0, 1.3, 0), r * 1.05, r * 1.05, 0.15, 10, MARBLE, true, true)
	lathe(c, "crystal", p + Vector3(0, 1.45, 0), [Vector2(r * 0.9, 0.0), Vector2(r * 1.05, 0.45), Vector2(r * 0.7, 0.95),
		Vector2(r * 0.15, 1.3), Vector2(0.0, 1.4)], 10, CRYSTAL)
	b.cylinder("metal", p + Vector3(0, 2.8, 0), 0.05, 0.0, 0.5, 4, GOLD, false)
	c.top(p.y + 3.3)


## A crystal minaret of height `h` from `p`: tapering shaft, three marble
## balconies, a lantern with a small dome and a gold tip (a glow on top).
static func _minaret(c: BuildingKit.Ctx, p: Vector3, h: float) -> void:
	var b := c.b
	var shaft := h - 3.4
	b.cylinder("ashlar", p, 0.78, 0.74, 0.6, 10, MARBLE, true, false)
	b.cylinder("crystal", p + Vector3(0, 0.6, 0), 0.6, 0.44, shaft - 0.6, 10, CRYSTAL, false)
	for f in [0.38, 0.7, 1.0]:
		var y: float = p.y + shaft * f
		b.cylinder("ashlar", Vector3(p.x, y - 0.25, p.z), 0.6, 0.85, 0.25, 10, MARBLE, false, true)
		b.cylinder("ashlar", Vector3(p.x, y, p.z), 0.85, 0.85, 0.18, 10, MARBLE, true, true)
	var ly := p.y + shaft + 0.18
	b.cylinder("crystal", Vector3(p.x, ly, p.z), 0.42, 0.42, 1.2, 8, CRYSTAL, false)
	lathe(c, "crystal", Vector3(p.x, ly + 1.2, p.z), [Vector2(0.5, 0.0), Vector2(0.58, 0.35), Vector2(0.38, 0.8), Vector2(0.1, 1.1),
		Vector2(0.0, 1.2)], 8, CRYSTAL)
	b.cylinder("metal", Vector3(p.x, ly + 2.3, p.z), 0.05, 0.0, maxf(p.y + h - ly - 2.3, 0.3), 4, GOLD, false)
	c.glow(Vector3(p.x, ly + 0.6, p.z))
	c.top(p.y + h)


# =============================================================================
# Sky Spire
# =============================================================================

## Three wide terraces (glass, white stone, planted edges), a shaft of
## glass segments stepping in towards the top with white fins and light
## lines on its four corners and sky gardens every third setback, a
## glowing crystal crown, a needle and a beacon at `h`.
static func sky_spire(c: BuildingKit.Ctx, w: float, d: float, h: float) -> void:
	var b := c.b
	var cx := w * 0.5
	var cz := d * 0.5
	var half := minf(w, d) * 0.5 - 0.9
	# Four terraces: [top, half-size] (regular octagons).
	var tiers := [[8.0, half], [17.0, half * 0.85], [27.0, half * 0.72], [38.0, half * 0.61]]
	var y := 0.0
	var shaft0 := half * 0.52
	for t in tiers.size():
		var top: float = tiers[t][0]
		var a: float = tiers[t][1]
		var pts := ring(cx, cz, a)
		walls(c, "f_glass", pts, y + 0.6, top - 0.8, SPIRE_GLASS, 1.8)
		walls(c, "ashlar", pts, y, y + 0.6, MARBLE_SHADE)
		var rim := ring(cx, cz, a + 0.18)
		walls(c, "ashlar", rim, top - 0.8, top, MARBLE)
		var next_a: float = tiers[t + 1][1] if t + 1 < tiers.size() else shaft0
		_terrace(c, cx, cz, a + 0.18, next_a, top, t < 2)
		_fins(c, cx, cz, a, y, top - 0.8, 0.5)
		y = top
	# Four white wings climb the terraces on the diagonals, a light line on
	# their sloping edge, and lead the eye into the shaft.
	for k in [1, 3, 5, 7]:
		var pts := ring(cx, cz, half)
		var dir := (Vector3(pts[k].x, 0, pts[k].y) - Vector3(cx, 0, cz)).normalized()
		_wing(c, Vector3(cx, 0, cz), dir, shaft0 * 1.082, half * 1.082 + 0.3, 7.4, 62.0)
	# Entrance canopy and lobby lights on the street front.
	b.box("ashlar", Vector3(cx - 3.0, 4.6, cz + half - 0.1), Vector3(cx + 3.0, 4.9, cz + half + 2.2), WHITE_FIN)
	b.box("lamp", Vector3(cx - 2.8, 4.55, cz + half + 0.2), Vector3(cx + 2.8, 4.6, cz + half + 2.0), Color(1.0, 0.9, 0.75))
	for k in 3:
		c.light(Vector3(cx - 2.0 + 2.0 * float(k), 2.6, cz + half + 1.0))
	# The shaft: short segments stepping in along a concave curve.
	var crown_y := h - 32.0
	var n := 14
	var seg_h := (crown_y - y) / float(n)
	var a_end := half * 0.19
	for i in n:
		var a := _shaft_a(shaft0, a_end, float(i) / float(n))
		var next := _shaft_a(shaft0, a_end, float(i + 1) / float(n))
		var y0 := y + float(i) * seg_h
		var y1 := y0 + seg_h
		walls(c, "f_glass", ring(cx, cz, a), y0, y1 - 0.45, SPIRE_GLASS, 1.6)
		var band := ring(cx, cz, a + 0.12)
		walls(c, "ashlar", band, y1 - 0.45, y1, MARBLE)
		ring_cap(c, "ashlar", band, ring(cx, cz, next), y1, MARBLE)
		_fins(c, cx, cz, a, y0, y1, 0.36)
		if i % 4 == 3:
			_sky_garden(c, cx, cz, a + 0.12, next, y1)
	# Crystal crown, needle and beacon.
	var a_top := a_end
	var cy := crown_y
	walls(c, "crystal", ring(cx, cz, a_top), cy, cy + 4.0, CRYSTAL)
	_fins(c, cx, cz, a_top, cy, cy + 4.0, 0.3)
	lathe(c, "lamp", Vector3(cx, cy + 4.0, cz), [Vector2(a_top * 1.1, 0.0), Vector2(a_top * 1.45, 2.6), Vector2(a_top * 0.75, 9.0),
		Vector2(0.35, 13.0), Vector2(0.0, 13.4)], 8, Color(0.7, 0.9, 1.0))
	var ny := cy + 16.5
	b.cylinder("steel", Vector3(cx, ny, cz), 0.36, 0.05, h - ny - 0.5, 8, WHITE_FIN, false)
	b.blob("lamp", Vector3(cx, h - 0.35, cz), Vector3(0.35, 0.42, 0.35), Color(1.0, 0.96, 0.9))
	for k in 3:
		b.cylinder("lamp", Vector3(cx, ny + 2.5 + float(k) * 3.5, cz), 0.32, 0.3, 0.25, 8, LIGHT_LINE)
	c.glow(Vector3(cx, h - 0.3, cz))
	c.glow(Vector3(cx, cy + 7.0, cz))
	c.top(h)


## A white wing in the vertical plane along `dir` from `o`: from r_in to
## r_out at y0, its outer edge sloping up to r_in at y1 (0.8 m thick),
## with a light line on that edge.
static func _wing(c: BuildingKit.Ctx, o: Vector3, dir: Vector3, r_in: float, r_out: float, y0: float, y1: float) -> void:
	var b := c.b
	var side := Vector3(-dir.z, 0, dir.x) * 0.4
	var a := o + dir * r_in + Vector3(0, y0, 0)
	var e := o + dir * r_out + Vector3(0, y0, 0)
	var t := o + dir * r_in + Vector3(0, y1, 0)
	b.tri_n("ashlar", a + side, e + side, t + side, WHITE_FIN, side)
	b.tri_n("ashlar", a - side, e - side, t - side, WHITE_FIN, -side)
	var up := (Vector3(0, 1, 0) * (r_out - r_in) + dir * (y1 - y0)).normalized()
	b.quad_uv("ashlar", e + side, t + side, t - side, e - side, Vector2(0, 0), Vector2(e.distance_to(t), 0), Vector2(e.distance_to(t), 0.8),
		Vector2(0, 0.8), WHITE_FIN, up)
	b.beam("lamp", e + up * 0.06, t + up * 0.06, 0.16, LIGHT_LINE)


## Half-size of the shaft at share `t` of its height: a concave taper.
static func _shaft_a(a0: float, a1: float, t: float) -> float:
	return a1 + (a0 - a1) * pow(1.0 - t, 1.35)


## A regular octagon of half-width a round (cx, cz) (see octo).
static func ring(cx: float, cz: float, a: float) -> PackedVector2Array:
	return octo(cx, cz, a, a * 0.586)


## Roof of a terrace at `y`: a planted rim (hedge on a white curb) round the
## step from half-size `a` in to `inner`, with trees on two corners.
static func _terrace(c: BuildingKit.Ctx, cx: float, cz: float, a: float, inner: float, y: float, trees: bool) -> void:
	ring_cap(c, "concrete", ring(cx, cz, a), ring(cx, cz, inner), y, KitParts.CONCRETES[3])
	var curb := ring(cx, cz, a - 0.1)
	var bed := ring(cx, cz, a - 1.0)
	walls(c, "ashlar", curb, y, y + 0.55, MARBLE)
	ring_cap(c, "plain", curb, bed, y + 0.55, GREEN)
	if trees:
		for k in 4:
			var ang := PI * 0.5 * float(k) + PI * 0.25
			KitGrounds.round_tree(c, Vector3(cx + cos(ang) * (a - 1.7), y + 0.1, cz + sin(ang) * (a - 1.7)), 0.62)


## A sky garden on a setback: green planting round the shaft.
static func _sky_garden(c: BuildingKit.Ctx, cx: float, cz: float, a: float, inner: float, y: float) -> void:
	var bed := ring(cx, cz, a - 0.05)
	walls(c, "plain", bed, y, y + 0.5, GREEN.darkened(0.15))
	ring_cap(c, "plain", bed, ring(cx, cz, inner), y + 0.5, GREEN)
	walls(c, "lamp", ring(cx, cz, a + 0.02), y + 0.5, y + 0.62, LIGHT_LINE)


## White fins on four corners of an octagonal segment (half-width a), each
## with a light line on its outer edge; `out` is how far they stand proud.
static func _fins(c: BuildingKit.Ctx, cx: float, cz: float, a: float, y0: float, y1: float, out: float) -> void:
	var b := c.b
	var pts := ring(cx, cz, a)
	for k in [1, 3, 5, 7]:
		var corner := Vector3(pts[k].x, 0, pts[k].y)
		var dir := (corner - Vector3(cx, 0, cz)).normalized()
		var p := corner + dir * out * 0.5
		b.beam("ashlar", p + Vector3(0, y0, 0), p + Vector3(0, y1, 0), out, WHITE_FIN)
		var q := corner + dir * (out + 0.05)
		b.beam("lamp", q + Vector3(0, y0, 0), q + Vector3(0, y1, 0), 0.16, LIGHT_LINE)


# =============================================================================
# Geometry helpers
# =============================================================================

## A chamfered square (half-size a, chamfer ch) round (cx, cz), in the order
## the walls face outwards: the +Z side first, moving towards +X.
static func octo(cx: float, cz: float, a: float, ch: float) -> PackedVector2Array:
	var e := a - ch
	return PackedVector2Array([Vector2(cx - e, cz + a), Vector2(cx + e, cz + a), Vector2(cx + a, cz + e), Vector2(cx + a, cz - e),
		Vector2(cx + e, cz - a), Vector2(cx - e, cz - a), Vector2(cx - a, cz - e), Vector2(cx - a, cz + e)])


## Vertical walls on the closed outline `pts` from y0 to y1 (facing out).
## With `bay` > 0 they are facade walls (windows in the shader).
static func walls(c: BuildingKit.Ctx, key: String, pts: PackedVector2Array, y0: float, y1: float, col: Color, bay := 0.0) -> void:
	for i in pts.size():
		var p := pts[i]
		var q := pts[(i + 1) % pts.size()]
		var L := p.distance_to(q)
		if L < 0.01:
			continue
		if bay > 0.0:
			var dir := (q - p) / L
			c.push(Vector3(p.x, 0, p.y), atan2(-dir.y, dir.x))
			c.b.facade(key, L, y0, y1, maxi(1, roundi(L / bay)), col)
			c.pop()
		else:
			c.b.quad(key, Vector3(p.x, y1, p.y), Vector3(q.x, y1, q.y), Vector3(q.x, y0, q.y), Vector3(p.x, y0, p.y), col)


## Flat roof over the convex outline `pts` at `y`.
static func cap(c: BuildingKit.Ctx, key: String, pts: PackedVector2Array, y: float, col: Color) -> void:
	var mid := Vector2.ZERO
	for p in pts:
		mid += p
	mid /= float(pts.size())
	var m := Vector3(mid.x, y, mid.y)
	for i in pts.size():
		var p := pts[i]
		var q := pts[(i + 1) % pts.size()]
		c.b.tri_n(key, m, Vector3(p.x, y, p.y), Vector3(q.x, y, q.y), col, Vector3.UP, mid, p, q)


## Flat ring between two outlines of the same count at `y` (facing up).
static func ring_cap(c: BuildingKit.Ctx, key: String, outer: PackedVector2Array, inner: PackedVector2Array, y: float, col: Color) -> void:
	for i in outer.size():
		var j := (i + 1) % outer.size()
		var o0 := outer[i]
		var o1 := outer[j]
		var i0 := inner[i]
		var i1 := inner[j]
		c.b.quad_uv(key, Vector3(o0.x, y, o0.y), Vector3(o1.x, y, o1.y), Vector3(i1.x, y, i1.y), Vector3(i0.x, y, i0.y),
			o0, o1, i1, i0, col, Vector3.UP)


## Surface of revolution round `p`: profile points (radius, height above p)
## from bottom to top, smooth normals.
static func lathe(c: BuildingKit.Ctx, key: String, p: Vector3, prof: Array[Vector2], segs: int, col: Color) -> void:
	var b := c.b
	var rings: Array = []
	for j in prof.size():
		var lo := prof[maxi(j - 1, 0)]
		var hi := prof[mini(j + 1, prof.size() - 1)]
		var t := hi - lo
		var n2 := Vector2(t.y, -t.x).normalized()
		var ids := PackedInt32Array()
		for i in segs + 1:
			var ang := TAU * float(i) / float(segs)
			var dir := Vector3(cos(ang), 0, sin(ang))
			var pos := p + dir * prof[j].x + Vector3(0, prof[j].y, 0)
			var nrm := (dir * n2.x + Vector3(0, n2.y, 0)).normalized()
			ids.append(b.vert(key, pos, nrm, col, Vector2(ang * maxf(prof[j].x, 0.3), -prof[j].y)))
		rings.append(ids)
	for j in prof.size() - 1:
		var lo: PackedInt32Array = rings[j]
		var hi: PackedInt32Array = rings[j + 1]
		for i in segs:
			b.tri_idx(key, hi[i], lo[i + 1], hi[i + 1])
			b.tri_idx(key, hi[i], lo[i], lo[i + 1])
