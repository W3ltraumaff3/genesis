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
const JADE_GLASS := Color(0.5, 0.84, 0.86)  ## the hybrid needle, tuned to the GLB's jade


# =============================================================================
# Crystal Palace
# =============================================================================

## The jewel of the industrial city: a raised marble terrace with an arcade
## and grand stairs; an octagonal crystal hall with pishtaq portals traced in
## gold; roof chhatris; a faceted crystal onion dome with gold ribs on a drum
## and a gold finial reaching `h`; two domed side pavilions; four faceted
## crystal minarets with gold-rimmed balconies; light shafts at night.
static func crystal_palace(c: BuildingKit.Ctx, w: float, d: float, h: float) -> void:
	var b := c.b
	var cx := w * 0.5
	var cz := d * 0.5
	var ty := 2.4
	_palace_terrace(c, w, d, ty)
	# The hall.
	var a := minf(d * 0.5 - 1.3, 7.0)
	var wall_top := ty + 12.0
	var hall := octo(cx, cz, a, a * 0.3)
	walls(c, "crystal", hall, ty, wall_top, CRYSTAL)
	var cornice := octo(cx, cz, a + 0.22, a * 0.3)
	walls(c, "metal", cornice, wall_top, wall_top + 0.45, GOLD)
	var parapet := octo(cx, cz, a + 0.12, a * 0.3)
	walls(c, "ashlar", parapet, wall_top + 0.45, wall_top + 1.1, MARBLE)
	cap(c, "ashlar", parapet, wall_top + 1.1, MARBLE)
	for k in 4:
		c.push(Vector3(cx, 0, cz), PI * 0.5 * float(k))
		_pishtaq(c, a, ty, wall_top + 2.6, k == 0)
		c.pop()
	var r := a - a * 0.15 - 1.2
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_chhatri(c, Vector3(cx + sx * r * 0.8, wall_top + 1.1, cz + sz * r * 0.8), 1.05)
	# Drum, faceted onion dome with gold ribs, finial.
	var dy := wall_top + 1.1
	var dr := a * 0.66
	lathe(c, "crystal", Vector3(cx, dy, cz), [Vector2(dr, 0.0), Vector2(dr, 2.5)], 16, CRYSTAL, true)
	b.cylinder("metal", Vector3(cx, dy + 2.5, cz), dr + 0.2, dr + 0.2, 0.4, 16, GOLD, true, false)
	var base := dy + 2.9
	var dh := h - base - 2.6
	var prof: Array[Vector2] = []
	for q in [[0.98, 0.0], [1.16, 0.11], [1.24, 0.26], [1.2, 0.42], [1.05, 0.57], [0.8, 0.71], [0.5, 0.83], [0.2, 0.93], [0.05, 0.99], [0.0, 1.0]]:
		prof.append(Vector2(dr * float(q[0]), dh * float(q[1])))
	lathe(c, "crystal", Vector3(cx, base, cz), prof, 16, CRYSTAL, true)
	for k in 8:
		var ang := TAU * float(k) / 8.0
		var dir := Vector3(cos(ang), 0, sin(ang))
		for j in prof.size() - 2:
			b.beam("metal", Vector3(cx, base + prof[j].y, cz) + dir * (prof[j].x + 0.05),
				Vector3(cx, base + prof[j + 1].y, cz) + dir * (prof[j + 1].x + 0.05), 0.14, GOLD)
	var top := base + dh
	b.cylinder("metal", Vector3(cx, top - 0.1, cz), 0.3, 0.12, 1.3, 8, GOLD, false)
	b.blob("metal", Vector3(cx, top + 1.45, cz), Vector3(0.4, 0.4, 0.4), GOLD)
	b.cylinder("metal", Vector3(cx, top + 1.8, cz), 0.1, 0.0, maxf(h - top - 1.8, 0.3), 6, GOLD, false)
	c.top(h)
	# Side pavilions (where the terrace is wide enough).
	if cx - a - 3.9 - 2.6 > 1.6:
		for sx: float in [-1.0, 1.0]:
			_pavilion(c, Vector3(cx + sx * (a + 3.9), ty, cz), 2.5)
	# Minarets on the terrace corners.
	var mh := h * 0.86 - ty
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_minaret(c, Vector3(cx + sx * (cx - 1.5), ty, cz + sz * (cz - 1.5)), mh)
	# Light shafts at night: uplights before the hall and at the minarets.
	for sx: float in [-1.0, 1.0]:
		var p := Vector3(cx + sx * (a * 0.55), ty, cz + a + 1.2)
		b.cylinder("beam", p, 0.35, 1.9, h - ty - 2.0, 10, Color(1.0, 0.86, 0.62, 0.22), false)
		for sz: float in [-1.0, 1.0]:
			var m := Vector3(cx + sx * (cx - 1.5), ty, cz + sz * (cz - 1.5)) + Vector3(-sx, 0, -sz).normalized() * 1.4
			b.cylinder("beam", m, 0.25, 1.0, mh - 1.0, 8, Color(0.7, 0.92, 1.0, 0.2), false)
	c.glow(Vector3(cx, dy + 1.5, cz + dr + 0.6))
	c.glow(Vector3(cx - a * 0.55, ty + 0.5, cz + a + 1.2))
	c.glow(Vector3(cx + a * 0.55, ty + 0.5, cz + a + 1.2))


## The raised terrace: marble with a gold edge, an arcade of pointed niches on
## the front and grand stairs down to the garden axis.
static func _palace_terrace(c: BuildingKit.Ctx, w: float, d: float, ty: float) -> void:
	var b := c.b
	var cx := w * 0.5
	b.box("ashlar", Vector3(0.1, -0.5, 0.1), Vector3(w - 0.1, ty, d - 0.1), MARBLE_SHADE)
	b.box("ashlar", Vector3(0.0, ty - 0.3, 0.0), Vector3(w, ty, d), MARBLE)
	b.box("metal", Vector3(-0.02, ty - 0.42, d - 0.06), Vector3(w + 0.02, ty - 0.3, d + 0.02), GOLD)
	var sw := 9.0
	# Arcade niches either side of the stairs.
	var n := int((cx - sw * 0.5 - 0.6) / 1.8)
	for sx: float in [-1.0, 1.0]:
		for i in n:
			var x := cx + sx * (sw * 0.5 + 0.9 + 1.8 * float(i) + 0.45)
			b.box("ashlar", Vector3(x - 0.55, 0.1, d - 0.12), Vector3(x + 0.55, ty - 0.75, d - 0.04), MARBLE_SHADE.darkened(0.25))
			b.beam("metal", Vector3(x - 0.55, ty - 1.05, d + 0.0), Vector3(x, ty - 0.6, d + 0.0), 0.07, GOLD)
			b.beam("metal", Vector3(x + 0.55, ty - 1.05, d + 0.0), Vector3(x, ty - 0.6, d + 0.0), 0.07, GOLD)
	# Grand stairs with marble cheeks.
	var steps := 6
	var run := 0.38
	for s in steps:
		var y1 := ty * float(s + 1) / float(steps)
		b.box("ashlar", Vector3(cx - sw * 0.5, -0.3, d - 0.1), Vector3(cx + sw * 0.5, y1, d + run * float(steps - s)), MARBLE.darkened(0.02 * float(s % 2)))
	for sx: float in [-1.0, 1.0]:
		var x := cx + sx * (sw * 0.5 + 0.3)
		b.box("ashlar", Vector3(x - 0.3, -0.3, d - 0.1), Vector3(x + 0.3, ty + 0.5, d + run * float(steps)), MARBLE)
		b.blob("metal", Vector3(x, ty + 0.75, d + run * float(steps) - 0.3), Vector3(0.22, 0.25, 0.22), GOLD)


## A pishtaq on the face at z = a (local frame of the face): marble
## pilasters and lintel rising above the roof, a pointed arch traced in gold,
## a lit doorway on the front.
static func _pishtaq(c: BuildingKit.Ctx, a: float, y0: float, y1: float, door: bool) -> void:
	var b := c.b
	var z0 := a - 0.05
	var z1 := a + 0.4
	var hw := minf(3.0, a * 0.45)
	b.box("ashlar", Vector3(-hw - 0.55, y0, z0), Vector3(-hw, y1, z1), MARBLE)
	b.box("ashlar", Vector3(hw, y0, z0), Vector3(hw + 0.55, y1, z1), MARBLE)
	b.box("ashlar", Vector3(-hw - 0.55, y1 - 1.4, z0), Vector3(hw + 0.55, y1, z1), MARBLE)
	b.box("metal", Vector3(-hw - 0.6, y1 - 0.12, z0), Vector3(hw + 0.6, y1 + 0.06, z1 + 0.05), GOLD)
	var spring := y0 + (y1 - y0) * 0.5
	var apex := y1 - 1.8
	for sx: float in [-1.0, 1.0]:
		b.beam("ashlar", Vector3(sx * hw, spring, z1 - 0.15), Vector3(0, apex, z1 - 0.15), 0.32, MARBLE)
		b.beam("metal", Vector3(sx * (hw - 0.22), spring, z1 + 0.02), Vector3(0, apex - 0.25, z1 + 0.02), 0.09, GOLD)
		b.box("metal", Vector3(sx * (hw - 0.05) - 0.05, y0, z1 - 0.02), Vector3(sx * (hw - 0.05) + 0.05, spring, z1 + 0.04), GOLD)
	b.box("ashlar", Vector3(-hw, y0, z0), Vector3(hw, y0 + 0.3, z1), MARBLE_SHADE)
	if door:
		b.box("lamp", Vector3(-1.1, y0 + 0.3, a + 0.02), Vector3(1.1, y0 + 4.2, a + 0.1), Color(1.0, 0.86, 0.6))
		c.light(Vector3(0, y0 + 2.2, a + 1.0))


## A domed kiosk on four slim columns (faceted crystal dome, gold tip).
static func _chhatri(c: BuildingKit.Ctx, p: Vector3, r: float) -> void:
	var b := c.b
	b.cylinder("ashlar", p, r, r, 0.25, 8, MARBLE, true, false)
	for k in 4:
		var ang := TAU * float(k) / 4.0 + PI * 0.25
		b.cylinder("ashlar", p + Vector3(cos(ang) * r * 0.72, 0.25, sin(ang) * r * 0.72), 0.09, 0.09, 1.5, 5, MARBLE, false)
	b.cylinder("metal", p + Vector3(0, 1.75, 0), r * 1.06, r * 1.06, 0.18, 8, GOLD, true, true)
	lathe(c, "crystal", p + Vector3(0, 1.93, 0), [Vector2(r * 0.9, 0.0), Vector2(r * 1.05, 0.5), Vector2(r * 0.72, 1.1),
		Vector2(r * 0.16, 1.55), Vector2(0.0, 1.65)], 8, CRYSTAL, true)
	b.cylinder("metal", p + Vector3(0, 3.55, 0), 0.07, 0.0, 0.7, 4, GOLD, false)
	c.top(p.y + 4.3)


## A side pavilion: a crystal octagon with a gold band and a faceted dome.
static func _pavilion(c: BuildingKit.Ctx, p: Vector3, a: float) -> void:
	var b := c.b
	var pts := octo(p.x, p.z, a, a * 0.3)
	walls(c, "crystal", pts, p.y, p.y + 6.5, CRYSTAL)
	var band := octo(p.x, p.z, a + 0.15, a * 0.3)
	walls(c, "metal", band, p.y + 6.5, p.y + 6.85, GOLD)
	cap(c, "ashlar", band, p.y + 6.85, MARBLE)
	lathe(c, "crystal", Vector3(p.x, p.y + 6.85, p.z), [Vector2(a * 0.8, 0.0), Vector2(a * 0.95, 0.9), Vector2(a * 0.65, 2.3),
		Vector2(a * 0.15, 3.3), Vector2(0.0, 3.5)], 12, CRYSTAL, true)
	b.cylinder("metal", Vector3(p.x, p.y + 10.3, p.z), 0.1, 0.0, 1.4, 5, GOLD, false)
	c.top(p.y + 11.7)


## A faceted crystal minaret of height `h` from `p`: marble base, tapering
## shaft, three gold-rimmed balconies, a lantern with a faceted dome and a
## gold tip (a glow on top).
static func _minaret(c: BuildingKit.Ctx, p: Vector3, h: float) -> void:
	var b := c.b
	var shaft := h - 4.2
	b.cylinder("ashlar", p, 1.25, 1.15, 1.0, 8, MARBLE, true, false)
	lathe(c, "crystal", p + Vector3(0, 1.0, 0), [Vector2(0.95, 0.0), Vector2(0.68, shaft - 1.0)], 8, CRYSTAL, true)
	for f in [0.36, 0.68, 1.0]:
		var y: float = p.y + shaft * f
		b.cylinder("ashlar", Vector3(p.x, y - 0.35, p.z), 0.75, 1.2, 0.35, 8, MARBLE, false, true)
		b.cylinder("ashlar", Vector3(p.x, y, p.z), 1.2, 1.2, 0.22, 8, MARBLE, true, true)
		b.cylinder("metal", Vector3(p.x, y + 0.22, p.z), 1.22, 1.22, 0.1, 8, GOLD, false, false)
	var ly := p.y + shaft + 0.22
	lathe(c, "crystal", Vector3(p.x, ly, p.z), [Vector2(0.62, 0.0), Vector2(0.62, 1.5)], 8, CRYSTAL, true)
	lathe(c, "crystal", Vector3(p.x, ly + 1.5, p.z), [Vector2(0.75, 0.0), Vector2(0.82, 0.45), Vector2(0.5, 1.0), Vector2(0.12, 1.4),
		Vector2(0.0, 1.5)], 8, CRYSTAL, true)
	b.cylinder("metal", Vector3(p.x, ly + 2.9, p.z), 0.07, 0.0, maxf(p.y + h - ly - 2.9, 0.3), 4, GOLD, false)
	c.glow(Vector3(p.x, ly + 0.75, p.z))
	c.top(p.y + h)


# =============================================================================
# Sky Spire
# =============================================================================

## The finale: a stepped mountain of six planted glass terraces filling the
## lot to 42 m, with waterfalls down the steps and a crystal atrium over the
## entrance; four white wings flaring from the lot corners up to the shaft;
## a shaft of glass segments on a strong concave taper with white fins and
## light lines; a glowing crystal crown in three halo rings, a needle, a
## beacon at `h` and a beam of light into the night sky.
static func sky_spire(c: BuildingKit.Ctx, w: float, d: float, h: float) -> void:
	var cx := w * 0.5
	var cz := d * 0.5
	var half := minf(w, d) * 0.5 - 0.3
	var steps := [[7.5, 1.0], [15.0, 0.91], [22.5, 0.83], [30.0, 0.76], [37.5, 0.69], [45.0, 0.63]]
	var shaft0 := half * 0.56
	var y := 0.0
	for t in steps.size():
		var top: float = steps[t][0]
		var a: float = half * float(steps[t][1])
		var pts := ring(cx, cz, a)
		walls(c, "f_glass", pts, y + 0.7, top - 0.9, SPIRE_GLASS, 1.8)
		walls(c, "ashlar", pts, y, y + 0.7, MARBLE_SHADE)
		walls(c, "ashlar", ring(cx, cz, a + 0.2), top - 0.9, top, MARBLE)
		var next_a: float = half * float(steps[t + 1][1]) if t + 1 < steps.size() else shaft0
		_terrace(c, cx, cz, a + 0.2, next_a, top, t % 2 == 0)
		for k in 4:
			if k == 0 and t < 3:
				continue   # the atrium covers the front of the lower steps
			_cascade(c, cx, cz, a + 0.2, y, top, PI * 0.5 * float(k), t == 0)
		y = top
	_atrium(c, cx, cz, half, half * float(steps[2][1]) + 0.2, float(steps[2][0]))
	# Four wings flare from the lot corners into the shaft.
	var wing_top := 104.0
	for k in 4:
		var ang := PI * 0.25 + PI * 0.5 * float(k)
		_flare(c, Vector3(cx, 0, cz), Vector3(cos(ang), 0, sin(ang)), shaft0 * 0.95, half * 1.38, wing_top, y, h - 32.0)
	_shaft(c, cx, cz, y, h - 32.0, shaft0, half * 0.12, "f_glass")
	_crown(c, cx, cz, h - 32.0, half * 0.12, h)


## The hybrid Sky Spire's needle (graphics.md §8): rises from the summit of
## the GLB mountain at `p` (its cut, half-width `r0` there) to `h` as a
## crystal shaft on a concave taper with fins, light lines and sky-garden
## rings, crowned like the procedural spire.
static func spire_needle(c: BuildingKit.Ctx, p: Vector3, r0: float, h: float) -> void:
	var a0 := maxf(r0 * 1.05, 1.8)
	var a_end := clampf(a0 * 0.45, 0.9, 1.4)
	# The model's own needle flows into the shaft: a faceted crystal flare
	# sunk into the summit, a light ring where the shaft begins.
	var y0 := p.y + 3.0
	lathe(c, "crystal", Vector3(p.x, p.y - 3.0, p.z), [Vector2(a0 * 1.55, 0.0), Vector2(a0 * 1.3, 2.0),
		Vector2(a0 * 1.12, 4.2), Vector2(a0 * 1.02, 6.0)], 8, JADE_GLASS, true)
	walls(c, "lamp", ring(p.x, p.z, a0 + 0.08), y0 - 0.2, y0, LIGHT_LINE)
	_shaft(c, p.x, p.z, y0, h - 32.0, a0, a_end, "crystal", JADE_GLASS)
	_crown(c, p.x, p.z, h - 32.0, a_end, h)


## A shaft of 14 octagonal segments from y0 to y1 on a concave taper from
## half-width a0 to a1: walls of `key` (facade glass or crystal), white
## bands and setbacks, fins with light lines, lit sky gardens on every
## fourth setback.
static func _shaft(c: BuildingKit.Ctx, cx: float, cz: float, y0: float, y1: float, a0: float, a1: float, key: String, tint := CRYSTAL) -> void:
	var n := 14
	var seg_h := (y1 - y0) / float(n)
	for i in n:
		var a := _shaft_a(a0, a1, float(i) / float(n))
		var next := _shaft_a(a0, a1, float(i + 1) / float(n))
		var s0 := y0 + float(i) * seg_h
		var s1 := s0 + seg_h
		if key == "crystal":
			walls(c, "crystal", ring(cx, cz, a), s0, s1 - 0.45, tint)
		else:
			walls(c, key, ring(cx, cz, a), s0, s1 - 0.45, SPIRE_GLASS, 1.6)
		var band := ring(cx, cz, a + 0.12)
		walls(c, "ashlar", band, s1 - 0.45, s1, MARBLE)
		ring_cap(c, "ashlar", band, ring(cx, cz, next), s1, MARBLE)
		_fins(c, cx, cz, a, s0, s1, clampf(a * 0.09, 0.25, 0.4))
		if i % 4 == 3:
			_sky_garden(c, cx, cz, a + 0.12, next, s1)


## Crown of light from `cy` (shaft half-width a_end there) to `h`: crystal
## lantern, glowing spike, three halo rings, a needle with light rings, the
## beacon and a beam of light into the night sky.
static func _crown(c: BuildingKit.Ctx, cx: float, cz: float, cy: float, a_end: float, h: float) -> void:
	var b := c.b
	walls(c, "crystal", ring(cx, cz, a_end), cy, cy + 4.0, CRYSTAL)
	_fins(c, cx, cz, a_end, cy, cy + 4.0, 0.3)
	lathe(c, "lamp", Vector3(cx, cy + 4.0, cz), [Vector2(a_end * 1.1, 0.0), Vector2(a_end * 1.5, 2.6), Vector2(a_end * 0.75, 9.0),
		Vector2(0.35, 13.0), Vector2(0.0, 13.4)], 8, Color(0.7, 0.9, 1.0), true)
	for k in 3:
		var hy := cy + 3.0 + float(k) * 4.0
		var hr := maxf(a_end * (2.3 - 0.4 * float(k)), a_end + 1.2)
		for i in 24:
			KitGrounds._ring_piece(c, "lamp", cx, cz, hr - 0.14, hr, TAU * float(i) / 24.0, TAU * float(i + 1) / 24.0, hy, hy + 0.18, LIGHT_LINE)
		for s in 4:
			var ang := PI * 0.25 + PI * 0.5 * float(s) + float(k) * 0.4
			var dir := Vector3(cos(ang), 0, sin(ang))
			b.beam("steel", Vector3(cx, hy + 0.09, cz) + dir * a_end * 0.8, Vector3(cx, hy + 0.09, cz) + dir * (hr - 0.1), 0.08, WHITE_FIN)
	var ny := cy + 16.5
	b.cylinder("steel", Vector3(cx, ny, cz), 0.4, 0.05, h - ny - 0.6, 8, WHITE_FIN, false)
	for k in 3:
		b.cylinder("lamp", Vector3(cx, ny + 2.5 + float(k) * 3.5, cz), 0.34, 0.32, 0.25, 8, LIGHT_LINE)
	b.blob("lamp", Vector3(cx, h - 0.45, cz), Vector3(0.5, 0.6, 0.5), Color(1.0, 0.97, 0.92))
	b.cylinder("beam", Vector3(cx, h - 0.2, cz), 0.45, 4.0, 300.0, 10, Color(0.65, 0.88, 1.0, 1.0), false)
	b.cylinder("beam", Vector3(cx, cy + 4.0, cz), a_end * 1.6, a_end * 2.6, 9.0, 12, Color(0.6, 0.85, 1.0, 0.09), false)
	c.glow(Vector3(cx, h - 0.4, cz))
	c.glow(Vector3(cx, cy + 7.0, cz))
	c.top(h)


## A waterfall down one main face of a step (yaw: the face's direction, 0 =
## +Z): a basin on the roof edge, the falling sheet, a pool at the foot on
## the ground step.
static func _cascade(c: BuildingKit.Ctx, cx: float, cz: float, a: float, y0: float, y1: float, yaw: float, ground: bool) -> void:
	var b := c.b
	c.push(Vector3(cx, 0, cz), yaw)
	var hw := 1.3
	var z := a + 0.12
	b.box("ashlar", Vector3(-hw - 0.25, y1, a - 1.6), Vector3(hw + 0.25, y1 + 0.45, a + 0.05), MARBLE)
	b.box("water", Vector3(-hw, y1 + 0.3, a - 1.45), Vector3(hw, y1 + 0.42, a - 0.05), KitGrounds.WATER)
	b.quad_uv("falls", Vector3(-hw, y1 + 0.42, z), Vector3(hw, y1 + 0.42, z), Vector3(hw, y0, z), Vector3(-hw, y0, z),
		Vector2(0, 0), Vector2(hw * 2.0, 0), Vector2(hw * 2.0, y1 + 0.42 - y0), Vector2(0, y1 + 0.42 - y0), Color(0.55, 0.78, 0.86), Vector3(0, 0, 1))
	if ground:
		b.box("ashlar", Vector3(-hw - 0.6, 0.0, a), Vector3(hw + 0.6, 0.45, a + 1.3), MARBLE)
		b.box("water", Vector3(-hw - 0.4, 0.3, a + 0.05), Vector3(hw + 0.4, 0.42, a + 1.1), KitGrounds.WATER)
	c.pop()


## A crystal atrium over the entrance: a glass slope from the ground in
## front of the base up to the third step, a lit lobby and a canopy.
static func _atrium(c: BuildingKit.Ctx, cx: float, cz: float, half: float, a_top: float, y_top: float) -> void:
	var b := c.b
	var hw0 := half * 0.42
	var hw1 := half * 0.28
	var z0 := cz + half + 0.6
	var z1 := cz + a_top
	var p0 := Vector3(cx - hw0, 0.2, z0)
	var p1 := Vector3(cx + hw0, 0.2, z0)
	var p2 := Vector3(cx + hw1, y_top, z1)
	var p3 := Vector3(cx - hw1, y_top, z1)
	var up := (p3 - p0).normalized()
	var nrm := up.cross(Vector3.RIGHT).normalized() * -1.0
	b.quad_uv("crystal", p3, p2, p1, p0, Vector2(0, 0), Vector2(hw1 * 2.0, 0), Vector2(hw0 * 2.0, p0.distance_to(p3)), Vector2(0, p0.distance_to(p3)),
		CRYSTAL, nrm)
	for sx: float in [-1.0, 1.0]:
		var a := Vector3(cx + sx * hw0, 0.2, z0)
		var t := Vector3(cx + sx * hw1, y_top, z1)
		var back := Vector3(cx + sx * hw0, 0.2, z1)
		b.tri_n("crystal", a, t, back, CRYSTAL, Vector3(sx, 0, 0))
		b.beam("metal", a, t, 0.25, GOLD)
	b.beam("metal", p3, p2, 0.25, GOLD)
	b.box("metal", Vector3(cx - hw0, 0.0, z0 - 0.1), Vector3(cx + hw0, 0.35, z0 + 0.3), GOLD)
	b.box("lamp", Vector3(cx - 2.0, 0.3, z0 - 0.4), Vector3(cx + 2.0, 3.6, z0 - 0.3), Color(1.0, 0.88, 0.7))
	for k in 3:
		c.light(Vector3(cx - 2.5 + 2.5 * float(k), 2.5, z0 + 0.8))


## A white wing in the vertical plane along `dir`: its outer edge flares on
## a concave curve from `r_out` at the ground in to the shaft at `y1`, a
## light line along that edge.
static func _flare(c: BuildingKit.Ctx, o: Vector3, dir: Vector3, r_in: float, r_out: float, y1: float, shaft_y: float, crown_y: float) -> void:
	var b := c.b
	var side := Vector3(-dir.z, 0, dir.x)
	var n := 12
	var prev_in := Vector3.ZERO
	var prev_out := Vector3.ZERO
	var prev_t := 0.0
	for i in n + 1:
		var t := float(i) / float(n)
		var yy := y1 * t
		var r_core := r_in
		if yy > shaft_y:
			r_core = _shaft_a(r_in, r_in * 0.22, (yy - shaft_y) / (crown_y - shaft_y)) * 1.08
		var r := r_core + (r_out - r_in) * pow(1.0 - t, 2.4)
		var thick := lerpf(0.8, 0.3, t)
		var p_in := o + dir * (r_core * 0.7) + Vector3(0, yy, 0)
		var p_out := o + dir * r + Vector3(0, yy, 0)
		if i > 0:
			var th0 := lerpf(0.8, 0.3, prev_t)
			for s: float in [-1.0, 1.0]:
				b.quad_uv("ashlar", prev_in + side * s * th0, prev_out + side * s * th0, p_out + side * s * thick, p_in + side * s * thick,
					Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1), WHITE_FIN, side * s)
			var edge_n := (dir * (yy - prev_out.y) + Vector3(0, 1, 0) * (prev_out - p_out).dot(dir)).normalized()
			b.quad_uv("ashlar", prev_out + side * th0, prev_out - side * th0, p_out - side * thick, p_out + side * thick,
				Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1), WHITE_FIN, edge_n)
			b.beam("lamp", prev_out + edge_n * 0.06, p_out + edge_n * 0.06, 0.18, LIGHT_LINE)
		prev_in = p_in
		prev_out = p_out
		prev_t = t


## Half-size of the shaft at share `t` of its height: a strong concave taper.
static func _shaft_a(a0: float, a1: float, t: float) -> float:
	return a1 + (a0 - a1) * pow(1.0 - t, 1.5)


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
		# Off the diagonals (wings) and the axes (cascades).
		for k in 8:
			var ang := PI * 0.25 * float(k) + PI * 0.125
			KitGrounds.round_tree(c, Vector3(cx + cos(ang) * (a - 1.5), y + 0.1, cz + sin(ang) * (a - 1.5)), 0.55)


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
static func lathe(c: BuildingKit.Ctx, key: String, p: Vector3, prof: Array[Vector2], segs: int, col: Color, flat := false) -> void:
	var b := c.b
	if flat:
		# Faceted: every quad its own flat face (crystal).
		for j in prof.size() - 1:
			for i in segs:
				var a0 := TAU * float(i) / float(segs)
				var a1 := TAU * float(i + 1) / float(segs)
				var d0 := Vector3(cos(a0), 0, sin(a0))
				var d1 := Vector3(cos(a1), 0, sin(a1))
				var lo := Vector3(0, prof[j].y, 0)
				var hi := Vector3(0, prof[j + 1].y, 0)
				var q00 := p + lo + d0 * prof[j].x
				var q01 := p + lo + d1 * prof[j].x
				var q10 := p + hi + d0 * prof[j + 1].x
				var q11 := p + hi + d1 * prof[j + 1].x
				var mid := (d0 + d1).normalized()
				var u := q00.distance_to(q01)
				var v := q00.distance_to(q10)
				if prof[j + 1].x < 0.001:
					b.tri_n(key, q00, q01, q10, col, mid + Vector3(0, 0.5, 0), Vector2(0, v), Vector2(u, v), Vector2(u * 0.5, 0))
				else:
					b.quad_uv(key, q11, q10, q00, q01, Vector2(u, 0), Vector2(0, 0), Vector2(0, v), Vector2(u, v), col, mid)
		return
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
