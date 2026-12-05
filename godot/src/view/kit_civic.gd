class_name KitCivic
extends RefCounted
## Services and civic buildings of the later eras (graphics.md §8): guild
## hall, library and aqueduct (early modern), rail station and hospital
## (industrial), tram stop, department store, fire and police stations
## (electric), office, university and stadium (modern), park plaza. Same
## local frame as BuildingKit (footprint x 0..w, z 0..d, front +Z); every id
## draws construction stages 0-3, night-light anchors and glows; variants by
## seed. Big walls use the facade shader (windows drawn, not modelled).

const IDS := ["guild_hall", "library", "aqueduct", "rail_station", "hospital", "tram_stop", "department_store", "fire_station",
	"police_station", "office", "university", "stadium", "park_plaza", "substation", "metro_station"]

const GOLD := Color(0.95, 0.75, 0.28)
const COPPER := Color(0.42, 0.66, 0.56)
const RED := Color(0.72, 0.12, 0.08)
const LAWN := Color(0.32, 0.5, 0.2)
const WATER := Color(0.2, 0.42, 0.46)


static func build(c: BuildingKit.Ctx, type: String, w: float, d: float, stage: int, _opts: Variant) -> void:
	match type:
		"guild_hall": _guild_hall(c, w, d, stage)
		"library": _library(c, w, d, stage)
		"aqueduct": _aqueduct(c, w, d, stage)
		"rail_station": _rail_station(c, w, d, stage)
		"hospital": _hospital(c, w, d, stage)
		"tram_stop": _tram_stop(c, w, d, stage)
		"department_store": _department_store(c, w, d, stage)
		"fire_station": _fire_station(c, w, d, stage)
		"police_station": _police_station(c, w, d, stage)
		"office": _office(c, w, d, stage)
		"university": _university(c, w, d, stage)
		"stadium": _stadium(c, w, d, stage)
		"park_plaza": _park_plaza(c, w, d, stage)
		"substation": _substation(c, w, d, stage)
		"metro_station": _metro_station(c, w, d, stage)
		_: BuildingKit._placeholder(c, w, d)


# =============================================================================
# Shared civic parts
# =============================================================================

## Gable roof: ridge along X (`ridge_x`) or Z, slopes in `key`, gable walls
## in `wall_key`. Returns the ridge height.
static func _gable(c: BuildingKit.Ctx, key: String, x0: float, z0: float, w: float, d: float, y: float, rise: float, col: Color,
		wall_key: String, wall_col: Color, ridge_x: bool, over := 0.25) -> float:
	var b := c.b
	var half := (d if ridge_x else w) * 0.5
	var ye := y - over * rise / half
	var yr := y + rise
	var sl := sqrt((half + over) * (half + over) + (yr - ye) * (yr - ye))
	if ridge_x:
		var zm := z0 + d * 0.5
		var L := w + over * 2.0
		for s in [-1.0, 1.0]:
			var ze: float = zm + s * (half + over)
			b.quad_uv(key, Vector3(x0 - over, yr, zm), Vector3(x0 + w + over, yr, zm), Vector3(x0 + w + over, ye, ze), Vector3(x0 - over, ye, ze),
					Vector2(0, 0), Vector2(L, 0), Vector2(L, sl), Vector2(0, sl), col, Vector3(0, 1, s))
		for e in [0, 1]:
			var x: float = x0 if e == 0 else x0 + w
			b.tri_n(wall_key, Vector3(x, y, z0), Vector3(x, y, z0 + d), Vector3(x, yr, zm), wall_col, Vector3(-1.0 if e == 0 else 1.0, 0, 0),
					Vector2(0, -y), Vector2(d, -y), Vector2(d * 0.5, -yr))
		b.box(key, Vector3(x0 - over - 0.05, yr - 0.08, zm - 0.12), Vector3(x0 + w + over + 0.05, yr + 0.08, zm + 0.12), col.darkened(0.15))
	else:
		var xm := x0 + w * 0.5
		var L := d + over * 2.0
		for s in [-1.0, 1.0]:
			var xe: float = xm + s * (half + over)
			b.quad_uv(key, Vector3(xm, yr, z0 - over), Vector3(xm, yr, z0 + d + over), Vector3(xe, ye, z0 + d + over), Vector3(xe, ye, z0 - over),
					Vector2(0, 0), Vector2(L, 0), Vector2(L, sl), Vector2(0, sl), col, Vector3(s, 1, 0))
		for e in [0, 1]:
			var z: float = z0 if e == 0 else z0 + d
			b.tri_n(wall_key, Vector3(x0, y, z), Vector3(x0 + w, y, z), Vector3(xm, yr, z), wall_col, Vector3(0, 0, -1.0 if e == 0 else 1.0),
					Vector2(0, -y), Vector2(w, -y), Vector2(w * 0.5, -yr))
		b.box(key, Vector3(xm - 0.12, yr - 0.08, z0 - over - 0.05), Vector3(xm + 0.12, yr + 0.08, z0 + d + over + 0.05), col.darkened(0.15))
	c.top(yr + 0.1)
	return yr


## Low hip roof (slate or copper) over a rectangle; returns its top.
static func _hip(c: BuildingKit.Ctx, key: String, x0: float, z0: float, w: float, d: float, y: float, rise: float, col: Color, over := 0.2) -> float:
	var inset := minf(w, d) * 0.5 - 0.05
	var ix := minf(inset, w * 0.5 - 0.05)
	BuildingKit._hexa(c, key, [Vector3(x0 - over, y, z0 - over), Vector3(x0 + w + over, y, z0 - over), Vector3(x0 + w + over, y, z0 + d + over),
		Vector3(x0 - over, y, z0 + d + over), Vector3(x0 + ix, y + rise, z0 + inset), Vector3(x0 + w - ix, y + rise, z0 + inset),
		Vector3(x0 + w - ix, y + rise, z0 + d - inset), Vector3(x0 + ix, y + rise, z0 + d - inset)], col)
	c.top(y + rise)
	return y + rise


## Classical column with base and capital.
static func _column(c: BuildingKit.Ctx, p: Vector3, h: float, r: float, col: Color) -> void:
	var b := c.b
	b.box("ashlar", p + Vector3(-r * 1.35, 0, -r * 1.35), p + Vector3(r * 1.35, 0.22, r * 1.35), col)
	b.cylinder("ashlar", p + Vector3(0, 0.22, 0), r, r * 0.86, h - 0.46, 8, col, false, true)
	b.box("ashlar", p + Vector3(-r * 1.4, h - 0.24, -r * 1.4), p + Vector3(r * 1.4, h, r * 1.4), col.lightened(0.05))


## Triangular pediment (front face at z1) with sloped top in `roof_key`.
static func _pediment(c: BuildingKit.Ctx, x0: float, x1: float, z0: float, z1: float, y: float, rise: float, col: Color, roof_key := "ashlar",
		roof_col := Color(0, 0, 0, 0)) -> void:
	var b := c.b
	var xm := (x0 + x1) * 0.5
	var rc := col if roof_col.a <= 0.0 else roof_col
	b.tri_n("ashlar", Vector3(x0, y, z1), Vector3(x1, y, z1), Vector3(xm, y + rise, z1), col.darkened(0.06), Vector3(0, 0, 1),
			Vector2(0, -y), Vector2(x1 - x0, -y), Vector2((x1 - x0) * 0.5, -y - rise))
	b.tri_n("ashlar", Vector3(x0, y, z0), Vector3(x1, y, z0), Vector3(xm, y + rise, z0), col.darkened(0.06), Vector3(0, 0, -1))
	var sl := Vector2((x1 - x0) * 0.5, rise).length()
	b.quad_uv(roof_key, Vector3(x0 - 0.1, y - 0.05, z0), Vector3(x0 - 0.1, y - 0.05, z1 + 0.12), Vector3(xm, y + rise + 0.1, z1 + 0.12), Vector3(xm, y + rise + 0.1, z0),
			Vector2(0, 0), Vector2(z1 - z0, 0), Vector2(z1 - z0, sl), Vector2(0, sl), rc, Vector3(-rise, (x1 - x0) * 0.5, 0))
	b.quad_uv(roof_key, Vector3(x1 + 0.1, y - 0.05, z0), Vector3(x1 + 0.1, y - 0.05, z1 + 0.12), Vector3(xm, y + rise + 0.1, z1 + 0.12), Vector3(xm, y + rise + 0.1, z0),
			Vector2(0, 0), Vector2(z1 - z0, 0), Vector2(z1 - z0, sl), Vector2(0, sl), rc, Vector3(rise, (x1 - x0) * 0.5, 0))
	b.box("ashlar", Vector3(x0 - 0.12, y - 0.12, z0), Vector3(x1 + 0.12, y + 0.02, z1 + 0.14), col.lightened(0.04))
	c.top(y + rise + 0.1)


## A portico of `n` columns in front of a face at z = zf (columns stand at
## zf + depth); floor at y0, columns h tall; returns the pediment top.
static func _portico(c: BuildingKit.Ctx, x0: float, x1: float, zf: float, y0: float, h: float, depth: float, n: int, col: Color,
		roof_key := "ashlar", roof_col := Color(0, 0, 0, 0)) -> float:
	var b := c.b
	b.box("ashlar", Vector3(x0, -0.5, zf - 0.05), Vector3(x1, y0, zf + depth), col.darkened(0.05))
	for i in n:
		var x := x0 + 0.35 + (x1 - x0 - 0.7) * float(i) / float(n - 1)
		_column(c, Vector3(x, y0, zf + depth - 0.4), h, 0.22, col)
	var ye := y0 + h
	b.box("ashlar", Vector3(x0 - 0.05, ye, zf - 0.05), Vector3(x1 + 0.05, ye + 0.55, zf + depth + 0.05), col)
	b.box("plain", Vector3(x0 + (x1 - x0) * 0.25, ye + 0.15, zf + depth + 0.05), Vector3(x1 - (x1 - x0) * 0.25, ye + 0.38, zf + depth + 0.07), col.darkened(0.35))
	var rise := (x1 - x0) * 0.17
	_pediment(c, x0 - 0.05, x1 + 0.05, zf - 0.05, zf + depth + 0.05, ye + 0.55, rise, col, roof_key, roof_col)
	c.light(Vector3((x0 + x1) * 0.5, y0 + h * 0.5, zf + depth + 0.4))
	return ye + 0.55 + rise


## Steps descending towards +Z from a floor at `top` (front at z0).
static func _steps(c: BuildingKit.Ctx, x0: float, x1: float, z0: float, top: float, n: int, run := 0.3, col := KitParts.LIGHT_STONE) -> void:
	for s in n:
		var y := top - top * float(s) / float(n)
		c.b.box("ashlar", Vector3(x0, -0.4, z0), Vector3(x1, y, z0 + run * float(s + 1)), col.darkened(0.03 * float(s)))


## Dome on a drum: drum radius r at `p` (base), drum height dh; copper or
## slate dome with ribs (detail) and a lantern with a gilded ball.
static func _dome(c: BuildingKit.Ctx, p: Vector3, r: float, dh: float, key: String, col: Color, stone: Color) -> float:
	var b := c.b
	b.cylinder("ashlar", p, r, r, dh, 14, stone, false, true)
	# Drum windows.
	for i in 8:
		var a := TAU * float(i) / 8.0
		var n := Vector3(cos(a), 0, sin(a))
		var q := p + n * (r + 0.01) + Vector3(0, dh * 0.5, 0)
		var t := Vector3(-sin(a), 0, cos(a))
		b.quad_uv("glass", q - t * 0.18 + Vector3(0, 0.35, 0), q + t * 0.18 + Vector3(0, 0.35, 0), q + t * 0.18 - Vector3(0, 0.35, 0), q - t * 0.18 - Vector3(0, 0.35, 0),
				Vector2.ZERO, Vector2(0.36, 0), Vector2(0.36, 0.7), Vector2(0, 0.7), Color.WHITE, n)
	b.cylinder("ashlar", p + Vector3(0, dh, 0), r + 0.12, r + 0.12, 0.2, 14, stone.lightened(0.06), false, true)
	var base := p + Vector3(0, dh + 0.2, 0)
	var rings := 4
	for k in rings:
		var a0 := PI * 0.5 * float(k) / float(rings)
		var a1 := PI * 0.5 * float(k + 1) / float(rings)
		b.cylinder(key, base + Vector3(0, r * sin(a0), 0), r * cos(a0), r * cos(a1) + 0.001, r * (sin(a1) - sin(a0)), 14, col, false, true)
	for i in 8:
		var a := TAU * float(i) / 8.0
		var prev := base + Vector3(cos(a) * r, 0, sin(a) * r)
		for k in range(1, 5):
			var t := PI * 0.5 * float(k) / 4.0
			var q := base + Vector3(cos(a) * r * cos(t), r * sin(t), sin(a) * r * cos(t)) * 1.02
			c.d.beam(key, prev, q, 0.08, col.lightened(0.12))
			prev = q
	var top := base + Vector3(0, r * 0.96, 0)
	b.cylinder("ashlar", top, r * 0.2, r * 0.2, r * 0.32, 8, stone, false, true)
	b.cylinder(key, top + Vector3(0, r * 0.32, 0), r * 0.26, 0.02, r * 0.3, 8, col)
	b.blob("metal", top + Vector3(0, r * 0.68, 0), Vector3(0.12, 0.12, 0.12), GOLD)
	c.top(top.y + r * 0.8)
	return top.y + r * 0.8


## A tall round-arched window (face frame) with a stone surround.
static func _arch_win(c: BuildingKit.Ctx, cx: float, sy: float, ww: float, wh: float, frame: Color, key := "ashlar", light := true) -> void:
	var b := c.b
	var hw := ww * 0.5
	var top := sy + wh
	b.quad("glass", Vector3(cx - hw, top, 0.03), Vector3(cx + hw, top, 0.03), Vector3(cx + hw, sy, 0.03), Vector3(cx - hw, sy, 0.03), Color.WHITE,
			Vector2.ZERO, Vector2(ww, wh))
	var segs := 4
	for i in segs:
		var a0 := PI * float(i) / float(segs)
		var a1 := PI * float(i + 1) / float(segs)
		var p0 := Vector3(cx + cos(a0) * hw, top + sin(a0) * hw, 0.03)
		var p1 := Vector3(cx + cos(a1) * hw, top + sin(a1) * hw, 0.03)
		b.tri_n("glass", Vector3(cx, top, 0.03), p0, p1, Color.WHITE, Vector3(0, 0, 1), Vector2(hw, 0), Vector2(p0.x - cx + hw, top - p0.y), Vector2(p1.x - cx + hw, top - p1.y))
		var o0 := Vector3(cx + cos(a0) * (hw + 0.07), top + sin(a0) * (hw + 0.07), 0.04)
		var o1 := Vector3(cx + cos(a1) * (hw + 0.07), top + sin(a1) * (hw + 0.07), 0.04)
		b.beam(key, o0, o1, 0.14, frame)
	b.box(key, Vector3(cx - hw - 0.14, sy - 0.1, -0.02), Vector3(cx - hw, top, 0.1), frame)
	b.box(key, Vector3(cx + hw, sy - 0.1, -0.02), Vector3(cx + hw + 0.14, top, 0.1), frame)
	b.box(key, Vector3(cx - 0.1, top + hw - 0.05, -0.02), Vector3(cx + 0.1, top + hw + 0.22, 0.13), frame.lightened(0.08))
	c.d.box(key, Vector3(cx - hw - 0.2, sy - 0.18, -0.02), Vector3(cx + hw + 0.2, sy - 0.05, 0.16), frame)
	if light:
		c.light(Vector3(cx, sy + wh * 0.6, 0.9))


## Clock face (lit at night) facing +Z at p, with hands.
static func _clock(c: BuildingKit.Ctx, p: Vector3, r: float) -> void:
	var b := c.b
	var saved := b.xform
	b.xform = saved * Transform3D(Basis(Vector3.RIGHT, PI * 0.5), p)
	b.cylinder("metal", Vector3(0, -0.03, 0), r + 0.09, r + 0.09, 0.06, 14, Color(0.14, 0.14, 0.13))
	b.cylinder("lamp", Vector3(0, 0.0, 0), r, r, 0.05, 14, Color(0.95, 0.92, 0.8))
	b.xform = saved
	var ah := c.rng.randf() * TAU
	var am := c.rng.randf() * TAU
	for k in 2:
		var a := ah if k == 0 else am
		var L := r * (0.55 if k == 0 else 0.85)
		var dir := Vector3(-sin(a), cos(a), 0)
		b.obox("metal", p + dir * L * 0.5 + Vector3(0, 0, 0.08), Vector3(0.06 if k == 0 else 0.04, L, 0.02), Color(0.08, 0.08, 0.08), 0.0, 0.0, a)


## A flagpole with a flag (cloth) at p.
static func _flag(c: BuildingKit.Ctx, p: Vector3, h: float, col: Color) -> void:
	c.b.cylinder("metal", p, 0.04, 0.03, h, 5, Color(0.8, 0.8, 0.78), false)
	c.b.blob("metal", p + Vector3(0, h, 0), Vector3(0.06, 0.06, 0.06), GOLD)
	c.d.quad_uv("cloth", p + Vector3(0.04, h - 0.1, 0), p + Vector3(1.0, h - 0.18, 0.05), p + Vector3(1.0, h - 0.75, 0.05), p + Vector3(0.04, h - 0.7, 0),
			Vector2.ZERO, Vector2(1, 0), Vector2(1, 1), Vector2(0, 1), col, Vector3(0, 0, 1))
	c.d.quad_uv("cloth", p + Vector3(0.04, h - 0.1, 0), p + Vector3(1.0, h - 0.18, 0.05), p + Vector3(1.0, h - 0.75, 0.05), p + Vector3(0.04, h - 0.7, 0),
			Vector2.ZERO, Vector2(1, 0), Vector2(1, 1), Vector2(0, 1), col.darkened(0.2), Vector3(0, 0, -1))
	c.top(p.y + h)


## A lit sign board (face frame) with a few dark "letters".
static func _sign_board(c: BuildingKit.Ctx, x0: float, x1: float, y: float, h: float, col: Color, letter: Color, z := 0.1) -> void:
	var b := c.b
	b.box("metal", Vector3(x0 - 0.05, y - 0.05, z - 0.06), Vector3(x1 + 0.05, y + h + 0.05, z), Color(0.15, 0.15, 0.15))
	b.box("lamp", Vector3(x0, y, z), Vector3(x1, y + h, z + 0.03), col)
	var n := maxi(3, int((x1 - x0) / 0.38))
	for i in n:
		var lx := x0 + (x1 - x0) * (float(i) + 0.5) / float(n)
		c.d.box("plain", Vector3(lx - 0.1, y + h * 0.22, z + 0.03), Vector3(lx + 0.1, y + h * 0.78, z + 0.045), letter)
	c.glow(Vector3((x0 + x1) * 0.5, y + h * 0.5, z + 0.4))


## Paving apron with a kerb (decks, forecourts).
static func _apron(c: BuildingKit.Ctx, x0: float, z0: float, x1: float, z1: float, y := 0.06) -> void:
	c.b.box("paving", Vector3(x0, -0.3, z0), Vector3(x1, y, z1), KitParts.LIGHT_STONE.darkened(0.12))


## A few lights spread over a facade face (the shader draws the windows).
static func _face_lights(c: BuildingKit.Ctx, x0: float, z0: float, w: float, d: float, y0: float, y1: float, per_face := 1) -> void:
	KitParts.each_face(c, x0, z0, w, d, func(L: float, i: int) -> void:
		for k in per_face if i == 0 else 1:
			c.light(Vector3(L * (float(k) + 0.5) / float(per_face if i == 0 else 1), lerpf(y0, y1, 0.35 + 0.3 * float(k % 2)), 0.9)), 15)


# =============================================================================
# Early modern (stage 6)
# =============================================================================

## Flemish guild hall: stone arcade ground floor, brick upper floors with
## sash windows, a stepped gable to the street with a gilded emblem, slate
## roof, guild banners and a hanging sign.
static func _guild_hall(c: BuildingKit.Ctx, w: float, d: float, stage: int) -> void:
	var x0 := 0.4
	var z0 := 0.5
	var bw := w - 0.8
	var zf := d - 0.8
	var bd := zf - z0
	var yg := 3.8
	var top := yg + 6.4
	if not KitParts.site(c, x0, z0, bw, bd, top + 4.0, stage, "masonry", Vector2(w, d)):
		return
	var b := c.b
	var stone := KitParts.LIGHT_STONE.darkened(c.rng.randf() * 0.12)
	var brick := KitParts.pick(c, KitParts.BRICKS)
	b.box("ashlar", Vector3(x0, -0.6, z0), Vector3(x0 + bw, yg, z0 + bd), stone, 0.9)
	KitParts.facade_box(c, "f_brick", x0, z0, bw, bd, yg, top, 1.35, brick)
	KitParts.sills_box(c, "f_brick", x0, z0, bw, bd, yg, top, 1.35, stone, true, 1)
	KitParts.band(c, "ashlar", x0, z0, bw, bd, yg - 0.1, 0.22, 0.08, stone)
	KitParts.band(c, "ashlar", x0, z0, bw, bd, yg + 3.15, 0.12, 0.05, stone)
	# Ground floor arcade: arched door in the middle, arched windows beside it.
	c.push(Vector3(x0, 0, zf + 0.02))
	_arch_win(c, bw * 0.5, 0.0, 1.4, 2.2, stone.lightened(0.05), "ashlar", false)
	b.box("planks", Vector3(bw * 0.5 - 0.62, 0.0, 0.035), Vector3(bw * 0.5 + 0.62, 2.15, 0.06), BuildingKit.DOORS[c.rng.randi_range(0, 3)].darkened(0.15))
	c.light(Vector3(bw * 0.5, 2.6, 1.0))
	_arch_win(c, bw * 0.17, 0.9, 0.8, 1.6, stone)
	_arch_win(c, bw * 0.83, 0.9, 0.8, 1.6, stone)
	# Gilded emblem over the door and two guild banners.
	b.box("ashlar", Vector3(bw * 0.5 - 0.45, 3.0, 0.0), Vector3(bw * 0.5 + 0.45, 3.65, 0.12), stone.darkened(0.1))
	b.blob("metal", Vector3(bw * 0.5, 3.32, 0.16), Vector3(0.24, 0.24, 0.08), GOLD)
	var cl: Array = BuildingKit.CLOTHS[c.rng.randi_range(0, BuildingKit.CLOTHS.size() - 1)]
	for s in [0.18, 0.82]:
		c.d.box("metal", Vector3(bw * s - 0.03, yg + 2.9, 0.0), Vector3(bw * s + 0.03, yg + 2.95, 0.4), KitParts.IRON)
		b.box("cloth", Vector3(bw * s - 0.3, yg + 0.6, 0.32), Vector3(bw * s + 0.3, yg + 2.9, 0.36), cl[0])
		b.box("cloth", Vector3(bw * s - 0.12, yg + 1.5, 0.36), Vector3(bw * s + 0.12, yg + 2.0, 0.37), cl[1])
	BuildingKit._lantern_box(c, Vector3(bw * 0.5 - 1.15, 2.3, 0.15))
	BuildingKit._lantern_box(c, Vector3(bw * 0.5 + 1.15, 2.3, 0.15))
	c.pop()
	# Steep slate roof, ridge to the street, and a stepped gable in front.
	var rise := bd * 0.5 * tan(deg_to_rad(56.0))
	_gable(c, "slate", x0, z0, bw, bd, top, rise, KitParts.SLATE, "brick", brick, false, 0.12)
	var steps := 5
	var sh := (rise + 0.7) / float(steps)
	for i in steps:
		var ins := bw * 0.5 * float(i) / float(steps) * 0.98
		var y0 := top + float(i) * sh
		b.box("brick", Vector3(x0 + ins - 0.05, y0, zf - 0.32), Vector3(x0 + bw - ins + 0.05, y0 + sh, zf + 0.04), brick)
		b.box("ashlar", Vector3(x0 + ins - 0.1, y0 + sh, zf - 0.36), Vector3(x0 + ins + bw * 0.5 / float(steps), y0 + sh + 0.12, zf + 0.08), stone)
		b.box("ashlar", Vector3(x0 + bw - ins - bw * 0.5 / float(steps), y0 + sh, zf - 0.36), Vector3(x0 + bw - ins + 0.1, y0 + sh + 0.12, zf + 0.08), stone)
	var apex := top + float(steps) * sh
	b.blob("metal", Vector3(x0 + bw * 0.5, apex + 0.35, zf - 0.14), Vector3(0.16, 0.16, 0.16), GOLD)
	c.top(apex + 0.5)
	# Gable windows (lit) and a round oculus.
	c.push(Vector3(x0, 0, zf + 0.04))
	_gwin(c, bw * 0.3, top + 0.5, 0.6, 1.0, stone)
	_gwin(c, bw * 0.7, top + 0.5, 0.6, 1.0, stone)
	_gwin(c, bw * 0.5, top + 2.1, 0.55, 0.8, stone)
	c.pop()
	KitParts.chimney(c, Vector3(x0 + bw * 0.82, top + rise * 0.25, z0 + bd * 0.3), 0.5, 0.6, rise * 0.95, brick, true, 2)
	BuildingKit._flower_clump(c, Vector3(0.35, 0, d - 0.25), 0.2, 3)
	if c.rng.randf() < 0.6:
		KitParts.street_lamp(c, Vector3(w - 0.3, 0, d - 0.25))


## A small rectangular stone-framed window (face frame).
static func _gwin(c: BuildingKit.Ctx, cx: float, sy: float, ww: float, wh: float, frame: Color, light := true) -> void:
	var b := c.b
	b.quad("glass", Vector3(cx - ww * 0.5, sy + wh, 0.03), Vector3(cx + ww * 0.5, sy + wh, 0.03), Vector3(cx + ww * 0.5, sy, 0.03), Vector3(cx - ww * 0.5, sy, 0.03),
			Color.WHITE, Vector2.ZERO, Vector2(ww, wh))
	b.box("ashlar", Vector3(cx - ww * 0.5 - 0.1, sy - 0.1, -0.01), Vector3(cx + ww * 0.5 + 0.1, sy, 0.1), frame)
	b.box("ashlar", Vector3(cx - ww * 0.5 - 0.1, sy + wh, -0.01), Vector3(cx + ww * 0.5 + 0.1, sy + wh + 0.12, 0.1), frame)
	b.box("ashlar", Vector3(cx - ww * 0.5 - 0.1, sy, -0.01), Vector3(cx - ww * 0.5, sy + wh, 0.08), frame)
	b.box("ashlar", Vector3(cx + ww * 0.5, sy, -0.01), Vector3(cx + ww * 0.5 + 0.1, sy + wh, 0.08), frame)
	if light:
		c.light(Vector3(cx, sy + wh * 0.5, 0.9))


## Neoclassical library: raised on a rusticated plinth, a giant-order
## portico with a pediment, tall windows, and a copper dome or hip roof.
static func _library(c: BuildingKit.Ctx, w: float, d: float, stage: int) -> void:
	var x0 := 0.45
	var z0 := 0.45
	var bw := w - 0.9
	var zf := d - 1.9
	var bd := zf - z0
	var plinth := 0.9
	var top := plinth + 7.2
	if not KitParts.site(c, x0, z0, bw, bd, top + 3.0, stage, "masonry", Vector2(w, d)):
		return
	var b := c.b
	var stone := Color(0.86, 0.82, 0.72).darkened(c.rng.randf() * 0.1)
	b.box("ashlar", Vector3(x0 - 0.05, -0.6, z0 - 0.05), Vector3(x0 + bw + 0.05, plinth, z0 + bd + 0.05), stone.darkened(0.12))
	KitParts.facade_box(c, "f_ashlar", x0, z0, bw, bd, plinth, top, 1.5, stone, 14)
	KitParts.sills_box(c, "f_ashlar", x0, z0, bw, bd, plinth, top, 1.5, stone.lightened(0.05), true, 10)
	# Front: lower floor plain with the doors (behind the portico), upper windows.
	b.box("ashlar", Vector3(x0, plinth, zf - 0.02), Vector3(x0 + bw, plinth + 3.6, zf), stone)
	c.push(Vector3(x0, 0, zf + 0.03))
	b.facade("f_ashlar", bw, plinth + 3.6, top, 3, stone)
	KitParts.door(c, bw * 0.5, plinth, Color(0.3, 0.2, 0.14), stone.lightened(0.05), false, 1.2, 2.7)
	_gwin(c, bw * 0.17, plinth + 0.9, 0.7, 1.7, stone.lightened(0.05))
	_gwin(c, bw * 0.83, plinth + 0.9, 0.7, 1.7, stone.lightened(0.05))
	c.pop()
	KitParts.cornice(c, "ashlar", x0, z0, bw, bd, top, stone)
	var pt := _portico(c, x0 + 0.5, x0 + bw - 0.5, zf, plinth, top - plinth - 0.55, 1.05, 4, stone.lightened(0.04))
	_steps(c, x0 + 0.6, x0 + bw - 0.6, zf + 1.05, plinth, 4, 0.2, stone.darkened(0.05))
	# Stone lions on the step cheeks.
	for x in [x0 + 0.35, x0 + bw - 0.35]:
		b.box("ashlar", Vector3(x - 0.25, -0.3, zf + 0.9), Vector3(x + 0.25, plinth + 0.1, zf + 1.85), stone.darkened(0.08))
		c.d.blob("ashlar", Vector3(x, plinth + 0.4, zf + 1.4), Vector3(0.18, 0.3, 0.38), stone.darkened(0.15), c.rng, 0.1)
		c.d.blob("ashlar", Vector3(x, plinth + 0.7, zf + 1.65), Vector3(0.16, 0.18, 0.16), stone.darkened(0.15))
	var y := top + 0.34
	if c.rng.randf() < 0.65:
		y = KitParts.flat_roof(c, x0, z0, bw, bd, y, 0.6, "ashlar", stone)
		_dome(c, Vector3(x0 + bw * 0.5, y, z0 + bd * 0.5), minf(bw, bd) * 0.32, 1.1, "copper", COPPER, stone)
	else:
		_hip(c, "copper", x0, z0, bw, bd, y, 1.6, COPPER, 0.15)
		b.box("glass", Vector3(x0 + bw * 0.35, y + 1.2, z0 + bd * 0.3), Vector3(x0 + bw * 0.65, y + 1.75, z0 + bd * 0.7), Color.WHITE)
	c.top(pt)
	_face_lights(c, x0, z0, bw, bd, plinth, top, 1)
	KitParts.street_lamp(c, Vector3(0.3, 0, d - 0.3))
	KitParts.street_lamp(c, Vector3(w - 0.3, 0, d - 0.3))


## Aqueduct segment: two tiers of stone arches along X carrying a water
## channel (segments placed end to end join into one arcade), with a small
## domed cistern house and a fountain basin in front.
static func _aqueduct(c: BuildingKit.Ctx, w: float, d: float, stage: int) -> void:
	var b := c.b
	var stone := Color(0.8, 0.74, 0.62).darkened(c.rng.randf() * 0.12)
	var z0 := 0.35
	var z1 := 1.55
	if stage == 0:
		BuildingKit._stakes(c, 0.2, z0, w - 0.4, z1 - z0)
		BuildingKit._stone_pile(c, Vector3(w * 0.5, 0, d - 0.8), 5)
		return
	var bay := 2.0
	var n := maxi(1, roundi(w / bay))
	bay = w / float(n)
	var pier := 0.3
	var ys := 2.9
	var r1 := bay * 0.5 - pier
	var t1 := ys + r1 + 0.4
	if stage == 1:
		for i in n + 1:
			var x := float(i) * bay
			b.box("ashlar", Vector3(maxf(x - pier, 0.0), -0.6, z0), Vector3(minf(x + pier, w), ys * 0.55, z1), stone)
		BuildingKit._stone_pile(c, Vector3(w * 0.3, 0, d - 0.7), 6)
		BuildingKit._stone_pile(c, Vector3(w * 0.7, 0, d - 0.6), 5)
		return
	for i in n + 1:
		var x := float(i) * bay
		b.box("ashlar", Vector3(maxf(x - pier, 0.0), -0.6, z0 - 0.08), Vector3(minf(x + pier, w), ys, z1 + 0.08), stone.darkened(0.04))
		b.box("ashlar", Vector3(maxf(x - pier - 0.06, 0.0), ys - 0.18, z0 - 0.12), Vector3(minf(x + pier + 0.06, w), ys, z1 + 0.12), stone.lightened(0.05))
	for i in n:
		_arch_span(c, float(i) * bay + pier, float(i + 1) * bay - pier, ys, t1, z0, z1, stone)
	if stage == 2:
		for i in n:
			var cx := (float(i) + 0.5) * bay
			for z in [z0 + 0.2, z1 - 0.2]:
				b.box("planks", Vector3(cx - 0.05, 0.0, z - 0.05), Vector3(cx + 0.05, ys + r1 - 0.1, z + 0.05), Color(0.6, 0.45, 0.28))
			b.box("planks", Vector3(cx - r1, ys + r1 - 0.15, z0 + 0.1), Vector3(cx + r1, ys + r1 - 0.05, z1 - 0.1), Color(0.62, 0.48, 0.3))
		BuildingKit._scaffold(c, 0.0, z1, w, t1 + 0.6)
		BuildingKit._stone_pile(c, Vector3(w * 0.5, 0, d - 0.6), 5)
		c.top(t1 + 1.5)
		return
	b.box("ashlar", Vector3(0.0, t1 - 0.2, z0 - 0.1), Vector3(w, t1, z1 + 0.1), stone.lightened(0.07))
	# Upper tier: twice as many smaller arches.
	var m := n * 2
	var bay2 := w / float(m)
	var p2 := 0.2
	var ys2 := t1 + 0.9
	var r2 := bay2 * 0.5 - p2
	var t2 := ys2 + r2 + 0.3
	var za := z0 + 0.15
	var zb := z1 - 0.15
	for i in m + 1:
		var x := float(i) * bay2
		b.box("ashlar", Vector3(maxf(x - p2, 0.0), t1, za), Vector3(minf(x + p2, w), ys2, zb), stone)
	for i in m:
		_arch_span(c, float(i) * bay2 + p2, float(i + 1) * bay2 - p2, ys2, t2, za, zb, stone)
	# Water channel on top: side walls, water, coping.
	b.box("ashlar", Vector3(0.0, t2 - 0.05, za), Vector3(w, t2 + 0.5, za + 0.25), stone.lightened(0.04))
	b.box("ashlar", Vector3(0.0, t2 - 0.05, zb - 0.25), Vector3(w, t2 + 0.5, zb), stone.lightened(0.04))
	b.box("ashlar", Vector3(0.0, t2 - 0.05, za + 0.25), Vector3(w, t2 + 0.15, zb - 0.25), stone.darkened(0.2))
	b.box("pool", Vector3(0.0, t2 + 0.15, za + 0.25), Vector3(w, t2 + 0.38, zb - 0.25), WATER)
	for z in [za - 0.04, zb - 0.21]:
		b.box("ashlar", Vector3(0.0, t2 + 0.5, z), Vector3(w, t2 + 0.6, z + 0.29), stone.lightened(0.1))
	c.top(t2 + 0.6)
	# Cistern house with a copper dome, fed by a pipe from the channel.
	var hx := w * (0.5 if c.rng.randf() < 0.5 else 0.3)
	var hz0 := z1 + 0.2
	var hw := 1.3
	var hz1 := d - 1.25
	b.box("ashlar", Vector3(hx - hw, -0.4, hz0), Vector3(hx + hw, 2.6, hz1), stone.lightened(0.03))
	b.box("ashlar", Vector3(hx - hw - 0.1, 2.6, hz0 - 0.1), Vector3(hx + hw + 0.1, 2.85, hz1 + 0.1), stone.lightened(0.1))
	_hip(c, "copper", hx - hw, hz0, hw * 2.0, hz1 - hz0, 2.85, 1.1, COPPER, 0.1)
	c.push(Vector3(hx - hw, 0, hz1))
	_arch_win(c, hw, 0.0, 0.9, 1.5, stone.lightened(0.1), "ashlar", false)
	b.box("planks", Vector3(hw - 0.42, 0.0, 0.035), Vector3(hw + 0.42, 1.45, 0.06), Color(0.3, 0.22, 0.15))
	c.light(Vector3(hw, 2.0, 0.8))
	c.pop()
	c.d.box("iron", Vector3(hx - 0.08, 1.8, z0 + 0.6), Vector3(hx + 0.08, t2, z0 + 0.76), KitParts.IRON)
	# Fountain basin in front with a lion-head spout.
	var fz := d - 0.6
	var fx := hx + (hw + 1.4 if hx < w * 0.45 else -hw - 1.4)
	fx = clampf(fx, 1.0, w - 1.0)
	b.cylinder("ashlar", Vector3(fx, -0.3, fz), 0.75, 0.75, 0.85, 12, stone, true, false)
	b.cylinder("pool", Vector3(fx, 0.5, fz), 0.66, 0.66, 0.02, 12, WATER, true, true)
	b.box("ashlar", Vector3(fx - 0.2, 0.0, fz - 0.95), Vector3(fx + 0.2, 1.6, fz - 0.6), stone.lightened(0.05))
	c.d.blob("metal", Vector3(fx, 1.25, fz - 0.55), Vector3(0.12, 0.12, 0.1), Color(0.55, 0.45, 0.25))
	c.d.beam("pool", Vector3(fx, 1.2, fz - 0.5), Vector3(fx, 0.55, fz - 0.15), 0.05, Color(0.75, 0.85, 0.9))
	BuildingKit._flower_clump(c, Vector3(0.5, 0, d - 0.4), 0.25, 3)
	BuildingKit._flower_clump(c, Vector3(w - 0.5, 0, d - 0.4), 0.25, 3)


## One arch between piers x0..x1 springing at ys, wall top at `top`, through
## the wall from z0 to z1: spandrel faces front and back, soffit underneath.
static func _arch_span(c: BuildingKit.Ctx, x0: float, x1: float, ys: float, top: float, z0: float, z1: float, col: Color) -> void:
	var b := c.b
	var r := (x1 - x0) * 0.5
	var cx := (x0 + x1) * 0.5
	var segs := 6
	for i in segs:
		var t0 := PI * float(i) / float(segs)
		var t1 := PI * float(i + 1) / float(segs)
		var p0 := Vector3(cx - cos(t0) * r, ys + sin(t0) * r, 0)
		var p1 := Vector3(cx - cos(t1) * r, ys + sin(t1) * r, 0)
		b.quad_uv("ashlar", Vector3(p0.x, p0.y, z0), Vector3(p1.x, p1.y, z0), Vector3(p1.x, p1.y, z1), Vector3(p0.x, p0.y, z1),
				Vector2(t0 * r, 0), Vector2(t1 * r, 0), Vector2(t1 * r, z1 - z0), Vector2(t0 * r, z1 - z0), col.darkened(0.25), Vector3(cx, ys, 0) - (p0 + p1) * 0.5)
		for zz in [z0, z1]:
			var nz := -1.0 if zz == z0 else 1.0
			b.quad_uv("ashlar", Vector3(p0.x, top, zz), Vector3(p1.x, top, zz), Vector3(p1.x, p1.y, zz), Vector3(p0.x, p0.y, zz),
					Vector2(p0.x, -top), Vector2(p1.x, -top), Vector2(p1.x, -p1.y), Vector2(p0.x, -p0.y), col, Vector3(0, 0, nz))
		# Voussoir ring (lighter) on the front face.
		b.beam("ashlar", Vector3(p0.x, p0.y, z1 + 0.05) + (p0 - Vector3(cx, ys, 0)).normalized() * 0.1,
				Vector3(p1.x, p1.y, z1 + 0.05) + (p1 - Vector3(cx, ys, 0)).normalized() * 0.1, 0.2, col.lightened(0.08))


# =============================================================================
# Industrial (stage 7)
# =============================================================================

## Rail station: a brick station building with a clock gable, arched
## windows and an iron-and-glass entrance canopy; behind it a platform and a
## glazed cast-iron train shed over a track along X (centre z = 1 m). The
## last 2 m of the track run into a covered tunnel mouth: trains come up
## from underground there (simulation.md §16e; no track to lay).
static func _rail_station(c: BuildingKit.Ctx, w: float, d: float, stage: int) -> void:
	var b := c.b
	var full := w
	w = maxf(4.0, full - 2.0)   # station, platform and shed; the portal takes the rest
	var x0 := 0.35
	var bw := w - 0.7
	var bz0 := 2.45   # track and platform behind, the station building in front
	var zf := d - 0.35
	var bd := zf - bz0
	var yg := 4.2
	var brick := KitParts.pick(c, KitParts.BRICKS)
	var stone := KitParts.LIGHT_STONE.darkened(c.rng.randf() * 0.1)
	# Track bed is laid from stage 1 on; the tunnel mouth from stage 2.
	if stage >= 1:
		_track(c, full, 1.0, stage >= 2)
	if stage >= 2:
		_tunnel_mouth(c, w, full)
	if not KitParts.site(c, x0, bz0, bw, bd, 9.0, stage, "masonry", Vector2(full, d)):
		if stage == 2:
			for i in 5:
				var x := w * (float(i) + 0.5) / 5.0
				b.box("iron", Vector3(x - 0.08, 0.0, 0.12), Vector3(x + 0.08, 4.0, 0.28), KitParts.IRON)
				b.box("iron", Vector3(x - 0.08, 0.55, bz0 - 0.33), Vector3(x + 0.08, 4.0, bz0 - 0.17), KitParts.IRON)
		return
	# Platform.
	b.box("ashlar", Vector3(0.0, -0.3, 1.9), Vector3(w, 0.5, bz0), stone.darkened(0.1))
	b.box("paving", Vector3(0.0, 0.5, 1.9), Vector3(w, 0.56, bz0), stone.darkened(0.02))
	c.d.box("plain", Vector3(0.0, 0.565, 1.95), Vector3(w, 0.57, 2.05), Color(0.95, 0.85, 0.3))
	# Station building: single-storey wings, a two-storey centre pavilion.
	var pw := 3.6
	var px0 := x0 + bw * 0.5 - pw * 0.5
	b.box("ashlar", Vector3(x0, -0.6, bz0), Vector3(x0 + bw, 0.6, zf), stone.darkened(0.05))
	b.box("brick", Vector3(x0, 0.6, bz0), Vector3(x0 + bw, yg, zf), brick, 0.9)
	KitParts.band(c, "ashlar", x0, bz0, bw, bd, yg - 0.25, 0.25, 0.06, stone)
	b.box("brick", Vector3(px0, yg, bz0), Vector3(px0 + pw, yg + 3.2, zf + 0.2), brick)
	c.push(Vector3(px0, 0, zf + 0.2))
	b.facade("f_brick", pw, yg, yg + 3.2, 2, brick)
	c.pop()
	_gable(c, "slate", x0, bz0, px0 - x0, bd, yg, 1.3, KitParts.SLATE, "brick", brick, true, 0.2)
	_gable(c, "slate", px0 + pw, bz0, x0 + bw - px0 - pw, bd, yg, 1.3, KitParts.SLATE, "brick", brick, true, 0.2)
	var gy := yg + 3.2
	b.box("ashlar", Vector3(px0 - 0.1, gy - 0.15, bz0 - 0.1), Vector3(px0 + pw + 0.1, gy + 0.05, zf + 0.3), stone)
	_gable(c, "slate", px0, bz0, pw, bd + 0.2, gy + 0.05, 2.1, KitParts.SLATE, "brick", brick, false, 0.15)
	_clock(c, Vector3(px0 + pw * 0.5, gy + 0.85, zf + 0.26), 0.55)
	c.light(Vector3(px0 + pw * 0.5, gy + 0.8, zf + 1.0))
	# Front: three arched entrances in the pavilion, arched windows on the wings.
	c.push(Vector3(x0, 0, zf + 0.02))
	for k in 3:
		var ax := px0 - x0 + pw * (float(k) + 0.5) / 3.0
		_arch_win(c, ax, 0.6, 0.8, 2.0, stone, "ashlar", k == 1)
		b.box("planks", Vector3(ax - 0.36, 0.6, 0.035), Vector3(ax + 0.36, 2.0, 0.06), Color(0.25, 0.3, 0.22))
	var ww := px0 - x0
	for k in 2:
		_arch_win(c, ww * (float(k) + 0.5) / 2.0, 1.1, 0.75, 1.7, stone)
		_arch_win(c, ww + pw + ww * (float(k) + 0.5) / 2.0, 1.1, 0.75, 1.7, stone)
	# Iron and glass entrance canopy on brackets (kept on the lot).
	var cd := maxf(d - zf - 0.1, 0.15)
	b.box("glass", Vector3(px0 - x0 - 0.3, 3.35, 0.05), Vector3(px0 - x0 + pw + 0.3, 3.42, cd), Color.WHITE)
	b.box("iron", Vector3(px0 - x0 - 0.3, 3.3, cd - 0.05), Vector3(px0 - x0 + pw + 0.3, 3.45, cd + 0.03), KitParts.IRON)
	for k in 4:
		var kx := px0 - x0 - 0.2 + (pw + 0.4) * float(k) / 3.0
		c.d.beam("iron", Vector3(kx, 2.9, 0.02), Vector3(kx, 3.32, cd - 0.05), 0.06, KitParts.IRON)
	_sign_board(c, px0 - x0 + 0.5, px0 - x0 + pw - 0.5, 3.55, 0.45, Color(0.95, 0.9, 0.75), Color(0.12, 0.14, 0.2), 0.08)
	c.pop()
	# Train shed: cast-iron columns and a glazed barrel vault over track and platform.
	var cols := maxi(3, roundi(w / 2.5))
	var vy := 4.0
	var span := bz0 - 0.1
	var vr := span * 0.5
	var vz := 0.05 + vr
	for i in cols + 1:
		var x := clampf(w * float(i) / float(cols), 0.1, w - 0.1)
		b.cylinder("iron", Vector3(x, 0.0, 0.2), 0.08, 0.07, vy, 6, KitParts.IRON, false)
		b.cylinder("iron", Vector3(x, 0.55, bz0 - 0.25), 0.08, 0.07, vy - 0.55, 6, KitParts.IRON, false)
		var prev := Vector3(x, vy, vz - vr)
		for k in range(1, 7):
			var t := PI * float(k) / 6.0
			var q := Vector3(x, vy + sin(t) * vr * 0.8, vz - cos(t) * vr)
			b.beam("iron", prev, q, 0.08, KitParts.IRON)
			prev = q
	for k in 6:
		var t0 := PI * float(k) / 6.0
		var t1 := PI * float(k + 1) / 6.0
		var za := vz - cos(t0) * vr
		var zb := vz - cos(t1) * vr
		var ya := vy + sin(t0) * vr * 0.8
		var yb := vy + sin(t1) * vr * 0.8
		var key := "glass" if k != 0 and k != 5 else "slate"
		b.quad_uv(key, Vector3(0.0, ya, za), Vector3(w, ya, za), Vector3(w, yb, zb), Vector3(0.0, yb, zb),
				Vector2(0, 0), Vector2(w, 0), Vector2(w, 0.8), Vector2(0, 0.8), KitParts.SLATE if key == "slate" else Color.WHITE,
				Vector3(0, 1, (za + zb) * 0.5 - vz))
	b.box("iron", Vector3(0.0, vy + vr * 0.8, vz - 0.25), Vector3(w, vy + vr * 0.8 + 0.25, vz + 0.25), KitParts.IRON)
	b.box("iron", Vector3(0.0, vy - 0.12, 0.05), Vector3(w, vy, 0.3), KitParts.IRON)
	b.box("iron", Vector3(0.0, vy - 0.12, bz0 - 0.3), Vector3(w, vy, bz0 - 0.1), KitParts.IRON)
	c.top(gy + 2.3)
	# Platform lamps and benches.
	for i in 3:
		var lx := w * (float(i) + 0.5) / 3.0
		c.d.box("iron", Vector3(lx - 0.02, vy - 0.9, bz0 - 0.3), Vector3(lx + 0.02, vy - 0.1, bz0 - 0.26), KitParts.IRON)
		BuildingKit._lantern_box(c, Vector3(lx, vy - 1.3, bz0 - 0.28))
		if i != 1:
			BuildingKit._bench(c, Vector3(lx + 0.9, 0.56, bz0 - 0.2), PI, 1.0)
	BuildingKit._crate(c, Vector3(w - 0.6, 0.56, 2.1), 0.4, 0.2)
	BuildingKit._barrel(c, Vector3(0.5, 0.56, 2.15), 0.6)
	KitParts.street_lamp(c, Vector3(0.3, 0, d - 0.2))
	KitParts.street_lamp(c, Vector3(w - 0.3, 0, d - 0.2))


## The tunnel mouth over the track's last metres (x0..x1, track row z 0..2):
## a closed stone block (it hides the cars as they sink below ground), a dark
## arched opening facing the platform, a parapet and turf on top.
static func _tunnel_mouth(c: BuildingKit.Ctx, x0: float, x1: float) -> void:
	var b := c.b
	var stone := KitParts.LIGHT_STONE.darkened(0.18)
	var dark := Color(0.035, 0.03, 0.028)
	var h := 3.5
	b.box("ashlar", Vector3(x0, -0.5, -0.1), Vector3(x1, h, 2.25), stone, 0.9)
	# Opening (stepped to an arch) and its stone ring.
	b.box("plain", Vector3(x0 - 0.04, 0.05, 0.22), Vector3(x0 - 0.01, 2.55, 1.78), dark)
	b.box("plain", Vector3(x0 - 0.04, 2.55, 0.38), Vector3(x0 - 0.01, 2.85, 1.62), dark)
	b.box("plain", Vector3(x0 - 0.04, 2.85, 0.62), Vector3(x0 - 0.01, 3.02, 1.38), dark)
	b.box("ashlar", Vector3(x0 - 0.12, 0.0, 0.05), Vector3(x0 - 0.02, 3.1, 0.22), stone.lightened(0.1))
	b.box("ashlar", Vector3(x0 - 0.12, 0.0, 1.78), Vector3(x0 - 0.02, 3.1, 1.95), stone.lightened(0.1))
	b.box("ashlar", Vector3(x0 - 0.12, 3.02, 0.05), Vector3(x0 - 0.02, 3.22, 1.95), stone.lightened(0.1))
	# Parapet and turf.
	b.box("ashlar", Vector3(x0 - 0.15, h, -0.15), Vector3(x1 + 0.05, h + 0.3, 2.3), stone.lightened(0.06))
	b.box("plain", Vector3(x0 + 0.1, h + 0.3, -0.05), Vector3(x1 - 0.05, h + 0.36, 2.2), LAWN)
	c.light(Vector3(x0 - 0.3, 3.0, 1.0))
	c.top(h + 0.4)


## A straight track along X at z = cz: ballast, sleepers and steel rails.
static func _track(c: BuildingKit.Ctx, w: float, cz: float, rails: bool) -> void:
	var b := c.b
	b.box("ballast", Vector3(0.0, -0.3, cz - 0.95), Vector3(w, 0.1, cz + 0.95), Color(0.48, 0.45, 0.4))
	if not rails:
		return
	var n := maxi(2, roundi(w / 0.6))
	for i in n:
		var x := (float(i) + 0.5) * w / float(n)
		b.box("planks", Vector3(x - 0.11, 0.08, cz - 0.7), Vector3(x + 0.11, 0.18, cz + 0.7), Color(0.32, 0.24, 0.18))
	for s in [-0.45, 0.45]:
		b.box("steel", Vector3(0.0, 0.18, cz + s - 0.04), Vector3(w, 0.3, cz + s + 0.04), Color(0.5, 0.48, 0.46))


## Hospital: a three-storey brick block with stone dressings, a projecting
## entrance pavilion with a pediment and a lit red cross, hip slate roof.
static func _hospital(c: BuildingKit.Ctx, w: float, d: float, stage: int) -> void:
	var x0 := 0.4
	var z0 := 0.45
	var bw := w - 0.8
	var zf := d - 2.0   # pavilion (0.6 m) and canopy (1.3 m) stay on the lot
	var bd := zf - z0
	var y0 := 0.6
	var top := y0 + 3.0 * 3.2
	if not KitParts.site(c, x0, z0, bw, bd, top + 2.0, stage, "masonry", Vector2(w, d)):
		return
	var b := c.b
	var brick := KitParts.pick(c, KitParts.BRICKS)
	var stone := KitParts.LIGHT_STONE.darkened(c.rng.randf() * 0.08)
	b.box("ashlar", Vector3(x0, -0.6, z0), Vector3(x0 + bw, y0, z0 + bd), stone.darkened(0.08))
	KitParts.facade_box(c, "f_brick", x0, z0, bw, bd, y0, top, 1.45, brick)
	KitParts.sills_box(c, "f_brick", x0, z0, bw, bd, y0, top, 1.45, stone, true, 15)
	for k in 2:
		KitParts.band(c, "ashlar", x0, z0, bw, bd, y0 + 3.2 * float(k + 1) - 0.05, 0.12, 0.05, stone)
	KitParts.cornice(c, "ashlar", x0, z0, bw, bd, top, stone)
	_hip(c, "slate", x0, z0, bw, bd, top + 0.34, 1.6, KitParts.SLATE, 0.3)
	KitParts.chimney(c, Vector3(x0 + 0.8, top + 0.6, z0 + bd * 0.5), 0.5, 0.6, 2.0, brick, c.rng.randf() < 0.5, 2)
	KitParts.chimney(c, Vector3(x0 + bw - 0.8, top + 0.6, z0 + bd * 0.5), 0.5, 0.6, 2.0, brick, false, 2)
	# Entrance pavilion.
	var pw := 2.6
	var px := x0 + bw * 0.5 - pw * 0.5
	var ph := top + 0.7
	b.box("ashlar", Vector3(px, -0.6, zf - 0.1), Vector3(px + pw, ph, zf + 0.6), stone)
	_pediment(c, px - 0.05, px + pw + 0.05, zf - 0.1, zf + 0.62, ph, 1.0, stone, "slate", KitParts.SLATE)
	c.push(Vector3(px, 0, zf + 0.63))
	KitParts.door(c, pw * 0.5, y0, Color(0.85, 0.86, 0.82), stone.lightened(0.05), false, 1.4, 2.4)
	_arch_win(c, pw * 0.5, y0 + 3.9, 0.9, 1.5, stone.lightened(0.06))
	_arch_win(c, pw * 0.5, y0 + 7.1, 0.9, 1.2, stone.lightened(0.06))
	# Lit red cross in the pediment.
	var cy := ph + 0.45
	b.box("lamp", Vector3(pw * 0.5 - 0.42, cy - 0.42, 0.04), Vector3(pw * 0.5 + 0.42, cy + 0.42, 0.07), Color(0.95, 0.95, 0.92))
	b.box("lamp", Vector3(pw * 0.5 - 0.32, cy - 0.1, 0.07), Vector3(pw * 0.5 + 0.32, cy + 0.1, 0.09), Color(0.9, 0.08, 0.06))
	b.box("lamp", Vector3(pw * 0.5 - 0.1, cy - 0.32, 0.07), Vector3(pw * 0.5 + 0.1, cy + 0.32, 0.09), Color(0.9, 0.08, 0.06))
	c.glow(Vector3(pw * 0.5, cy, 0.5))
	# Canopy over the entrance.
	b.box("iron", Vector3(pw * 0.5 - 1.1, 3.15, 0.0), Vector3(pw * 0.5 + 1.1, 3.25, 1.3), KitParts.IRON)
	b.box("glass", Vector3(pw * 0.5 - 1.05, 3.25, 0.05), Vector3(pw * 0.5 + 1.05, 3.3, 1.25), Color.WHITE)
	c.pop()
	_steps(c, px + 0.2, px + pw - 0.2, zf + 0.6, y0, 3, 0.15)
	_face_lights(c, x0, z0, bw, bd, y0, top, 3)
	BuildingKit._bench(c, Vector3(x0 + 1.0, 0, d - 0.25), PI, 1.3)
	BuildingKit._flower_clump(c, Vector3(x0 + bw - 1.0, 0, d - 0.3), 0.3, 4)
	KitParts.tree(c, Vector3(w - 0.9, 0, d - 0.9), 0.75)
	KitParts.street_lamp(c, Vector3(0.3, 0, d - 0.2))


# =============================================================================
# Electric era (stage 8)
# =============================================================================

## Substation (2x1): a fenced gravel yard with two transformers on concrete
## plinths, porcelain insulators and a small brick switch house; a yellow
## warning sign on the fence (graphics.md §8 "Underground transit").
static func _substation(c: BuildingKit.Ctx, w: float, d: float, stage: int) -> void:
	var b := c.b
	if stage == 0:
		BuildingKit._stakes(c, 0.15, 0.15, w - 0.3, d - 0.3)
		return
	b.box("plain", Vector3(0.05, -0.2, 0.05), Vector3(w - 0.05, 0.06, d - 0.05), Color(0.52, 0.5, 0.46))
	if stage == 1:
		BuildingKit._crate(c, Vector3(w * 0.5, 0.06, d * 0.5), 0.5, 0.3)
		c.top(1.0)
		return
	var brick := KitParts.pick(c, KitParts.BRICKS)
	var concrete := Color(0.62, 0.6, 0.56)
	var steel := Color(0.36, 0.42, 0.4)
	# Switch house at the west end.
	b.box("brick", Vector3(0.2, 0.06, 0.25), Vector3(1.35, 2.2, d - 0.25), brick, 0.8)
	b.box("slate", Vector3(0.12, 2.2, 0.17), Vector3(1.43, 2.35, d - 0.17), KitParts.SLATE)
	b.box("planks", Vector3(1.35, 0.06, d * 0.5 - 0.35), Vector3(1.38, 1.9, d * 0.5 + 0.35), steel)
	if stage == 2:
		c.top(2.4)
		return
	# Two transformers with cooling fins and three insulators each.
	for k in 2:
		var x := 1.9 + float(k) * 1.0
		b.box("concrete", Vector3(x - 0.38, 0.06, d * 0.5 - 0.45), Vector3(x + 0.38, 0.3, d * 0.5 + 0.45), concrete)
		b.box("steel", Vector3(x - 0.3, 0.3, d * 0.5 - 0.35), Vector3(x + 0.3, 1.35, d * 0.5 + 0.35), steel)
		for f in 4:
			var fz := d * 0.5 - 0.3 + float(f) * 0.2
			b.box("steel", Vector3(x + 0.3, 0.4, fz - 0.03), Vector3(x + 0.38, 1.2, fz + 0.03), steel.darkened(0.15))
		for i in 3:
			var iz := d * 0.5 - 0.22 + float(i) * 0.22
			b.cylinder("plain", Vector3(x, 1.35, iz), 0.05, 0.04, 0.45, 6, Color(0.55, 0.32, 0.22), false)
	# Fence on posts and the warning sign.
	var y := 0.06
	for e: Array in [[Vector3(0.08, y, 0.08), Vector3(w - 0.08, y, 0.08)], [Vector3(w - 0.08, y, 0.08), Vector3(w - 0.08, y, d - 0.08)],
			[Vector3(w - 0.08, y, d - 0.08), Vector3(1.45, y, d - 0.08)]]:
		var a3: Vector3 = e[0]
		var b3: Vector3 = e[1]
		var n := maxi(1, int(a3.distance_to(b3) / 0.8))
		for i in n + 1:
			var p := a3.lerp(b3, float(i) / float(n))
			b.box("steel", p + Vector3(-0.025, 0, -0.025), p + Vector3(0.025, 1.5, 0.025), steel)
		b.beam("steel", a3 + Vector3(0, 1.45, 0), b3 + Vector3(0, 1.45, 0), 0.02, steel)
		b.beam("steel", a3 + Vector3(0, 0.75, 0), b3 + Vector3(0, 0.75, 0), 0.015, steel)
	b.box("lamp", Vector3(w - 1.2, 0.85, d - 0.06), Vector3(w - 0.8, 1.25, d - 0.04), Color(0.98, 0.82, 0.1))
	b.box("plain", Vector3(w - 1.03, 0.92, d - 0.035), Vector3(w - 0.97, 1.18, d - 0.03), Color(0.08, 0.06, 0.04))
	c.glow(Vector3(1.4, 2.0, d * 0.5))
	c.top(2.4)


## Metro station (2x2): a raised paved plaza with an open stairwell going
## down (a dark well under the street), railings, a glass-and-steel canopy
## over the stairs and a lit "M" sign on a pole (graphics.md §8).
static func _metro_station(c: BuildingKit.Ctx, w: float, d: float, stage: int) -> void:
	var b := c.b
	if stage == 0:
		BuildingKit._stakes(c, 0.15, 0.15, w - 0.3, d - 0.3)
		return
	var stone := KitParts.LIGHT_STONE.darkened(0.05)
	var steel := Color(0.24, 0.3, 0.36)
	var top := 0.7
	# Plaza on a plinth with the stairwell cut out (x 0.9..w-0.9, z 0.5..d-1.3).
	var sx0 := 0.9
	var sx1 := w - 0.9
	var sz0 := 0.5
	var sz1 := d - 1.3
	b.box("ashlar", Vector3(0.0, -0.3, 0.0), Vector3(w, top, sz0), stone)
	b.box("ashlar", Vector3(0.0, -0.3, sz1), Vector3(w, top, d), stone)
	b.box("ashlar", Vector3(0.0, -0.3, sz0), Vector3(sx0, top, sz1), stone)
	b.box("ashlar", Vector3(sx1, -0.3, sz0), Vector3(w, top, sz1), stone)
	b.box("paving", Vector3(0.0, top, 0.0), Vector3(w, top + 0.03, d), stone.lightened(0.06))
	if stage == 1:
		c.top(1.0)
		return
	# Steps down into the dark (the lower ones fade into shadow).
	var n := 6
	for i in n:
		var z := sz0 + (sz1 - sz0) * float(i) / float(n)
		var y := top - (float(i) + 1.0) * 0.11
		var col := stone.darkened(0.25 + 0.12 * float(i))
		b.box("ashlar", Vector3(sx0, y - 0.11, z), Vector3(sx1, y, sz1), col)
	b.box("plain", Vector3(sx0, -0.02, sz1 - 0.6), Vector3(sx1, 0.02, sz1), Color(0.03, 0.03, 0.035))
	# Railings on both sides of the stairwell.
	for x in [sx0 - 0.04, sx1 + 0.04]:
		b.beam("steel", Vector3(x, top + 0.95, sz0), Vector3(x, top + 0.95, sz1), 0.03, steel)
		for k in 4:
			var z2 := sz0 + (sz1 - sz0) * float(k) / 3.0
			b.box("steel", Vector3(x - 0.025, top, z2 - 0.025), Vector3(x + 0.025, top + 0.95, z2 + 0.025), steel)
	if stage == 2:
		c.top(top + 1.0)
		return
	# Canopy over the stairs.
	for p in [Vector2(sx0 - 0.1, sz1 + 0.1), Vector2(sx1 + 0.1, sz1 + 0.1)]:
		b.box("steel", Vector3(p.x - 0.05, top, p.y - 0.05), Vector3(p.x + 0.05, top + 2.5, p.y + 0.05), steel)
	b.box("steel", Vector3(sx0 - 0.25, top + 2.5, sz0 - 0.1), Vector3(sx1 + 0.25, top + 2.6, sz1 + 0.3), steel)
	b.box("glass", Vector3(sx0 - 0.2, top + 2.6, sz0 - 0.05), Vector3(sx1 + 0.2, top + 2.64, sz1 + 0.25), Color.WHITE)
	b.box("lamp", Vector3(sx0, top + 2.42, sz1 - 0.3), Vector3(sx1, top + 2.48, sz1), Color(1.0, 0.94, 0.8))
	c.glow(Vector3(w * 0.5, top + 2.2, sz1))
	# Sign: a pole with a lit blue disc and a white "M".
	var sp := Vector3(w - 0.4, top, d - 0.4)
	b.cylinder("steel", sp, 0.05, 0.05, 2.8, 6, steel, false)
	var saved := b.xform
	b.xform = saved * Transform3D(Basis(Vector3.RIGHT, PI * 0.5), sp + Vector3(0, 2.95, 0.0))
	b.cylinder("lamp", Vector3.ZERO, 0.34, 0.34, 0.06, 14, Color(0.12, 0.32, 0.8))
	b.xform = saved
	var mz := sp.z + 0.04
	var my := sp.y + 2.95
	var white := Color(0.98, 0.98, 0.98)
	for e: Array in [[-0.16, -0.16, -0.16, 0.16], [0.16, -0.16, 0.16, 0.16], [-0.16, 0.16, 0.0, 0.0], [0.16, 0.16, 0.0, 0.0]]:
		b.beam("lamp", Vector3(sp.x + float(e[0]), my + float(e[1]), mz), Vector3(sp.x + float(e[2]), my + float(e[3]), mz), 0.035, white)
	c.glow(Vector3(sp.x, my, mz + 0.3))
	BuildingKit._bench(c, Vector3(0.5, top + 0.03, d - 0.5), PI * 0.5, 1.0)
	c.top(top + 3.4)


## Tram stop: a paved platform with a steel-and-glass shelter, a bench, a
## lit advert, a stop sign and an overhead-wire mast reaching over the road.
static func _tram_stop(c: BuildingKit.Ctx, w: float, d: float, stage: int) -> void:
	var b := c.b
	if stage == 0:
		BuildingKit._stakes(c, 0.15, 0.2, w - 0.3, d - 0.4)
		return
	var stone := KitParts.LIGHT_STONE.darkened(0.08)
	b.box("ashlar", Vector3(0.08, -0.3, 0.15), Vector3(w - 0.08, 0.25, d - 0.1), stone)
	b.box("paving", Vector3(0.15, 0.25, 0.2), Vector3(w - 0.15, 0.27, d - 0.2), stone.lightened(0.05))
	var steel := Color(0.22, 0.32, 0.28) if c.rng.randf() < 0.5 else Color(0.5, 0.52, 0.55)
	var mast := Vector3(0.3, 0.25, d - 0.35)
	b.cylinder("steel", mast, 0.1, 0.07, 6.2, 8, steel, false)
	if stage == 1:
		BuildingKit._stone_pile(c, Vector3(w * 0.5, 0.25, d * 0.5), 3)
		c.top(6.4)
		return
	# Shelter frame.
	var sz0 := 0.35
	var sz1 := 1.9
	for p in [Vector2(0.2, sz0), Vector2(w - 0.2, sz0), Vector2(0.2, sz1), Vector2(w - 0.2, sz1)]:
		b.box("steel", Vector3(p.x - 0.05, 0.27, p.y - 0.05), Vector3(p.x + 0.05, 2.5, p.y + 0.05), steel)
	b.box("steel", Vector3(0.05, 2.5, sz0 - 0.15), Vector3(w - 0.05, 2.62, sz1 + 0.35), steel)
	if stage == 2:
		c.top(6.4)
		return
	b.box("glass", Vector3(0.05, 2.62, sz0 - 0.1), Vector3(w - 0.05, 2.66, sz1 + 0.3), Color.WHITE)
	b.box("glass", Vector3(0.2, 0.5, sz0 - 0.03), Vector3(w - 0.2, 2.4, sz0 + 0.02), Color.WHITE)
	b.box("glass", Vector3(0.17, 0.5, sz0), Vector3(0.22, 2.4, sz1 - 0.5), Color.WHITE)
	# Lit advert panel on the open end.
	b.box("steel", Vector3(w - 0.26, 0.4, sz0 + 0.2), Vector3(w - 0.14, 2.3, sz1 - 0.3), steel)
	b.box("lamp", Vector3(w - 0.14, 0.6, sz0 + 0.3), Vector3(w - 0.12, 2.1, sz1 - 0.4), KitParts.pick(c, [Color(0.9, 0.6, 0.3), Color(0.5, 0.75, 0.95), Color(0.95, 0.85, 0.5)]))
	BuildingKit._bench(c, Vector3(w * 0.5, 0.27, sz0 + 0.4), 0.0, w - 0.6)
	b.box("lamp", Vector3(w * 0.5 - 0.2, 2.45, sz1 - 0.2), Vector3(w * 0.5 + 0.2, 2.5, sz1 + 0.1), Color(1.0, 0.92, 0.75))
	c.glow(Vector3(w * 0.5, 2.3, sz1))
	# Stop sign.
	var sp := Vector3(w - 0.35, 0.27, d - 0.4)
	b.cylinder("steel", sp, 0.04, 0.04, 2.6, 6, Color(0.6, 0.6, 0.6), false)
	var saved := b.xform
	b.xform = saved * Transform3D(Basis(Vector3.RIGHT, PI * 0.5), sp + Vector3(0, 2.55, 0.02))
	b.cylinder("lamp", Vector3.ZERO, 0.28, 0.28, 0.04, 12, Color(0.95, 0.8, 0.15))
	b.xform = saved
	c.d.box("lamp", sp + Vector3(-0.13, 2.47, 0.07), sp + Vector3(0.13, 2.63, 0.08), Color(0.1, 0.45, 0.2))
	# Overhead wire: bracket arm over the road and the contact wire along X.
	var top := mast + Vector3(0, 6.0, 0)
	b.beam("steel", top, top + Vector3(0, 0, 3.0), 0.07, steel)
	b.beam("steel", mast + Vector3(0, 4.6, 0), top + Vector3(0, 0, 1.8), 0.04, steel)
	c.d.beam("plain", Vector3(-1.0, top.y - 0.2, top.z + 2.6), Vector3(w + 1.0, top.y - 0.2, top.z + 2.6), 0.02, Color(0.15, 0.13, 0.1))
	c.d.beam("plain", top + Vector3(0, 0, 2.6), Vector3(0.3, top.y - 0.2, top.z + 2.6), 0.015, Color(0.15, 0.13, 0.1))
	c.top(6.4)


## Department store: four storeys of stone or cream terracotta with big
## windows, shop fronts with awnings on the street and the corner, an
## entrance marquee, a lit rooftop sign and flags.
static func _department_store(c: BuildingKit.Ctx, w: float, d: float, stage: int) -> void:
	var x0 := 0.2
	var z0 := 0.35
	var bw := w - 0.4
	var zf := d - 1.6   # marquee (1.5 m) and awnings stay on the lot
	var bd := zf - z0
	var yg := 4.4
	var moderne := c.rng.randf() < 0.45
	var key := "f_office" if moderne else "f_ashlar"
	var fh: float = ViewMaterials.FACADES[key][2]
	var top := yg + fh * 3.0
	if not KitParts.site(c, x0, z0, bw, bd, top + 2.0, stage, "masonry" if not moderne else "concrete", Vector2(w, d)):
		return
	var b := c.b
	var stone := Color(0.9, 0.84, 0.7).darkened(c.rng.randf() * 0.1)
	var frame := Color(0.16, 0.2, 0.18).lerp(c.shutter, 0.4)
	b.box("ashlar", Vector3(x0, -0.5, z0), Vector3(x0 + bw, yg, z0 + bd), stone.darkened(0.12), 0.9)
	KitParts.facade_box(c, key, x0, z0, bw, bd, yg, top, 1.6 if moderne else 1.4, stone)
	if not moderne:
		KitParts.sills_box(c, key, x0, z0, bw, bd, yg, top, 1.4, stone.lightened(0.05), true, 3)
	KitParts.band(c, "ashlar", x0, z0, bw, bd, yg - 0.2, 0.25, 0.1, stone)
	# Shop fronts on the front and the right side, a marquee over the doors.
	c.push(Vector3(x0, 0, zf + 0.01))
	var mid := bw * 0.5
	KitParts.shop_front(c, 0.15, mid - 0.9, yg - 0.3, frame, Color(0.95, 0.9, 0.7), true)
	KitParts.shop_front(c, mid + 0.9, bw - 0.15, yg - 0.3, frame, Color(0.95, 0.9, 0.7), true)
	b.box("glass", Vector3(mid - 0.85, 0.0, 0.02), Vector3(mid + 0.85, 2.9, 0.05), Color.WHITE)
	b.box("metal", Vector3(mid - 1.0, 2.9, -0.02), Vector3(mid + 1.0, 3.05, 0.1), frame)
	b.box("metal", Vector3(mid - 1.25, 3.15, 0.0), Vector3(mid + 1.25, 3.5, 1.5), frame)
	b.box("lamp", Vector3(mid - 1.2, 3.18, 1.5), Vector3(mid + 1.2, 3.46, 1.53), Color(1.0, 0.85, 0.55))
	c.light(Vector3(mid, 2.0, 1.2))
	c.glow(Vector3(mid, 3.0, 1.6))
	c.pop()
	c.push(Vector3(x0 + bw, 0, zf), PI * 0.5)
	KitParts.shop_front(c, 0.2, bd - 0.2, yg - 0.3, frame, Color(0.95, 0.9, 0.7), false)   # side street: no awning over the neighbour
	c.pop()
	if moderne:
		# Vertical sign blade on the corner.
		b.box("steel", Vector3(x0 + bw - 0.05, yg + 0.5, zf - 0.35), Vector3(x0 + bw + 0.5, top - 0.3, zf - 0.15), frame)
		b.box("lamp", Vector3(x0 + bw + 0.5, yg + 0.7, zf - 0.33), Vector3(x0 + bw + 0.53, top - 0.5, zf - 0.17), Color(1.0, 0.4, 0.3))
		b.box("lamp", Vector3(x0 + bw - 0.05, yg + 0.7, zf - 0.13), Vector3(x0 + bw + 0.5, top - 0.5, zf - 0.11), Color(1.0, 0.4, 0.3))
		c.glow(Vector3(x0 + bw + 0.7, (yg + top) * 0.5, zf - 0.25))
		var y := KitParts.flat_roof(c, x0, z0, bw, bd, top, 0.9, "ashlar", stone)
		KitParts.roof_clutter(c, x0, z0, bw, bd, y, true)
	else:
		KitParts.cornice(c, "ashlar", x0, z0, bw, bd, top, stone)
		var y := KitParts.flat_roof(c, x0, z0, bw, bd, top + 0.34, 0.7, "ashlar", stone)
		# Corner cupola.
		_dome(c, Vector3(x0 + bw - 1.0, y, zf - 1.0), 0.75, 1.2, "copper", COPPER, stone)
		# Rooftop sign on a steel frame.
		c.push(Vector3(x0, 0, zf - 0.6))
		for k in 3:
			c.d.box("steel", Vector3(0.5 + float(k) * 1.4 - 0.04, y, -0.04), Vector3(0.5 + float(k) * 1.4 + 0.04, y + 1.2, 0.04), Color(0.3, 0.3, 0.3))
		_sign_board(c, 0.3, 3.4, y + 1.0, 0.8, Color(0.98, 0.9, 0.6), Color(0.6, 0.1, 0.08), 0.05)
		c.pop()
		_flag(c, Vector3(x0 + 0.4, y + 0.6, z0 + 0.5), 3.0, Color(0.75, 0.15, 0.12))
	_face_lights(c, x0, z0, bw, bd, yg, top, 2)
	KitParts.street_lamp(c, Vector3(0.25, 0, d - 0.15), moderne)


## Fire station: red-brick engine house with two big red doors, a hose
## drying tower with a bell and a flag, a lit sign and a hydrant.
static func _fire_station(c: BuildingKit.Ctx, w: float, d: float, stage: int) -> void:
	var x0 := 0.3
	var z0 := 0.45
	var bw := w - 1.9
	var zf := d - 1.2
	var bd := zf - z0
	var yg := 4.0
	var top := yg + 3.2
	if not KitParts.site(c, x0, z0, w - 0.6, bd, 13.0, stage, "masonry", Vector2(w, d)):
		return
	var b := c.b
	var brick: Color = KitParts.BRICKS[c.rng.randi_range(0, 1)]
	var stone := KitParts.LIGHT_STONE.darkened(c.rng.randf() * 0.08)
	b.box("ashlar", Vector3(x0, -0.6, z0), Vector3(x0 + bw, 0.3, z0 + bd), stone.darkened(0.1))
	b.box("brick", Vector3(x0, 0.3, z0), Vector3(x0 + bw, yg, z0 + bd), brick, 0.9)
	KitParts.facade_box(c, "f_brick", x0, z0, bw, bd, yg, top, 1.35, brick)
	KitParts.sills_box(c, "f_brick", x0, z0, bw, bd, yg, top, 1.35, stone, true, 1)
	KitParts.band(c, "ashlar", x0, z0, bw, bd, yg - 0.15, 0.2, 0.07, stone)
	KitParts.cornice(c, "ashlar", x0, z0, bw, bd, top, stone)
	_gable(c, "slate", x0, z0, bw, bd, top + 0.34, 1.5, KitParts.SLATE, "brick", brick, true, 0.25)
	# Engine doors.
	c.push(Vector3(x0, 0, zf + 0.01))
	for k in 2:
		var cx := bw * (0.27 + 0.46 * float(k))
		var dw := 1.5
		b.box("planks", Vector3(cx - dw * 0.5, 0.0, 0.0), Vector3(cx + dw * 0.5, 3.0, 0.08), RED)
		b.box("glass", Vector3(cx - dw * 0.5 + 0.1, 2.2, 0.08), Vector3(cx + dw * 0.5 - 0.1, 2.8, 0.1), Color.WHITE)
		c.d.box("planks", Vector3(cx - 0.03, 0.05, 0.08), Vector3(cx + 0.03, 2.95, 0.11), RED.darkened(0.3))
		for yy in [0.8, 1.6]:
			c.d.box("planks", Vector3(cx - dw * 0.5 + 0.06, yy, 0.08), Vector3(cx + dw * 0.5 - 0.06, yy + 0.06, 0.11), RED.darkened(0.3))
		for s in [-1.0, 1.0]:
			b.box("ashlar", Vector3(cx + s * (dw * 0.5 + 0.08) - 0.08, 0.0, -0.02), Vector3(cx + s * (dw * 0.5 + 0.08) + 0.08, 3.1, 0.12), stone)
		b.box("ashlar", Vector3(cx - dw * 0.5 - 0.2, 3.0, -0.02), Vector3(cx + dw * 0.5 + 0.2, 3.25, 0.14), stone)
		b.box("lamp", Vector3(cx - 0.12, 3.35, 0.05), Vector3(cx + 0.12, 3.6, 0.2), Color(1.0, 0.8, 0.5))
		c.glow(Vector3(cx, 3.45, 0.4))
		c.light(Vector3(cx, 2.4, 1.0))
	_sign_board(c, bw * 0.5 - 0.4, bw * 0.5 + 0.4, 3.35, 0.5, Color(0.95, 0.2, 0.12), Color(0.98, 0.92, 0.8), 0.04)
	c.pop()
	# Hose tower at the right.
	var tx := x0 + bw + 0.1
	var tw := w - 0.3 - tx
	var tz := z0 + 0.3
	var td := 1.6
	var th := 12.0
	b.box("ashlar", Vector3(tx, -0.6, tz), Vector3(tx + tw, 0.3, tz + td), stone.darkened(0.1))
	b.box("brick", Vector3(tx, 0.3, tz), Vector3(tx + tw, th, tz + td), brick)
	KitParts.facade_box(c, "f_brick", tx, tz, tw, td, 1.0, th - 1.4, 1.2, brick, 1)
	b.box("ashlar", Vector3(tx - 0.12, th, tz - 0.12), Vector3(tx + tw + 0.12, th + 0.2, tz + td + 0.12), stone)
	# Open belvedere with a bell and a pyramid roof.
	for p in [Vector2(tx, tz), Vector2(tx + tw, tz), Vector2(tx, tz + td), Vector2(tx + tw, tz + td)]:
		b.box("brick", Vector3(p.x - 0.12, th + 0.2, p.y - 0.12), Vector3(p.x + 0.12, th + 1.6, p.y + 0.12), brick)
	b.cylinder("metal", Vector3(tx + tw * 0.5, th + 0.7, tz + td * 0.5), 0.28, 0.12, 0.45, 8, Color(0.75, 0.55, 0.2))
	b.box("ashlar", Vector3(tx - 0.15, th + 1.6, tz - 0.15), Vector3(tx + tw + 0.15, th + 1.75, tz + td + 0.15), stone)
	_hip(c, "slate", tx - 0.05, tz - 0.05, tw + 0.1, td + 0.1, th + 1.75, 1.0, KitParts.SLATE, 0.12)
	_flag(c, Vector3(tx + tw * 0.5, th + 2.6, tz + td * 0.5), 1.8, RED)
	c.push(Vector3(tx, 0, tz + td))
	_gwin(c, tw * 0.5, 0.8, 0.55, 1.6, stone)
	c.pop()
	# Apron, hydrant, a hose reel.
	_apron(c, x0, zf, x0 + bw, d - 0.05, 0.04)
	var hy := Vector3(w - 0.5, 0, d - 0.5)
	c.b.cylinder("iron", hy, 0.14, 0.12, 0.7, 8, RED)
	c.b.blob("iron", hy + Vector3(0, 0.72, 0), Vector3(0.15, 0.1, 0.15), RED.darkened(0.2))
	c.d.cylinder("iron", hy + Vector3(-0.2, 0.4, 0), 0.06, 0.06, 0.12, 6, RED.darkened(0.2))
	_face_lights(c, x0, z0, bw, bd, yg, top, 2)


## Police station: a stone-dressed two-storey building with steps, a blue
## lamp over the door, a lit sign, a flag and a blue police call box.
static func _police_station(c: BuildingKit.Ctx, w: float, d: float, stage: int) -> void:
	var x0 := 0.3
	var z0 := 0.4
	var bw := w - 0.6
	var zf := d - 0.85
	var bd := zf - z0
	var y0 := 0.6
	var key := "f_brick" if c.rng.randf() < 0.55 else "f_ashlar"
	var fh: float = ViewMaterials.FACADES[key][2]
	var top := y0 + fh * 2.0
	if not KitParts.site(c, x0, z0, bw, bd, top + 2.0, stage, "masonry", Vector2(w, d)):
		return
	var b := c.b
	var stone := KitParts.LIGHT_STONE.darkened(c.rng.randf() * 0.1)
	var wall := KitParts.pick(c, KitParts.BRICKS) if key == "f_brick" else stone
	var blue := Color(0.12, 0.22, 0.5)
	b.box("ashlar", Vector3(x0, -0.6, z0), Vector3(x0 + bw, y0, z0 + bd), stone.darkened(0.1))
	KitParts.facade_box(c, key, x0, z0, bw, bd, y0 + fh, top, 1.4, wall, 15)
	KitParts.facade_box(c, key, x0, z0, bw, bd, y0, y0 + fh, 1.4, wall, 14)
	KitParts.sills_box(c, key, x0, z0, bw, bd, y0 + fh, top, 1.4, stone, true, 1)
	b.box("brick" if key == "f_brick" else "ashlar", Vector3(x0, y0, zf - 0.02), Vector3(x0 + bw, y0 + fh, zf), wall)
	KitParts.band(c, "ashlar", x0, z0, bw, bd, y0 + fh - 0.06, 0.14, 0.06, stone)
	KitParts.cornice(c, "ashlar", x0, z0, bw, bd, top, stone)
	var y := KitParts.flat_roof(c, x0, z0, bw, bd, top + 0.34, 0.6, "ashlar", stone)
	_flag(c, Vector3(x0 + bw * 0.5, y, z0 + bd * 0.5), 3.2, blue)
	c.push(Vector3(x0, 0, zf + 0.02))
	KitParts.door(c, bw * 0.5, y0, Color(0.08, 0.12, 0.2), stone.lightened(0.05), true, 1.1, 2.3)
	for k in 2:
		_gwin(c, bw * (0.17 + 0.66 * float(k)), y0 + 0.8, 0.9, 1.5, stone)
	# Blue lamp on a bracket and the sign board.
	c.d.box("iron", Vector3(bw * 0.5 - 0.03, y0 + 3.0, 0.0), Vector3(bw * 0.5 + 0.03, y0 + 3.05, 0.5), KitParts.IRON)
	b.box("lamp", Vector3(bw * 0.5 - 0.15, y0 + 2.55, 0.32), Vector3(bw * 0.5 + 0.15, y0 + 2.95, 0.62), Color(0.3, 0.5, 1.0))
	b.box("iron", Vector3(bw * 0.5 - 0.18, y0 + 2.95, 0.29), Vector3(bw * 0.5 + 0.18, y0 + 3.02, 0.65), KitParts.IRON)
	c.glow(Vector3(bw * 0.5, y0 + 2.75, 0.8))
	_sign_board(c, bw * 0.5 - 1.3, bw * 0.5 + 1.3, y0 + 3.15, 0.38, Color(0.2, 0.35, 0.8), Color(0.95, 0.95, 0.98), 0.05)
	c.pop()
	# Police call box at the front corner.
	var pb := Vector3(w - 0.55, 0, d - 0.45)
	b.box("plain", pb + Vector3(-0.35, 0, -0.35), pb + Vector3(0.35, 2.3, 0.35), blue)
	b.box("plain", pb + Vector3(-0.4, 2.3, -0.4), pb + Vector3(0.4, 2.45, 0.4), blue.darkened(0.2))
	for k in 3:
		c.d.box("plain", pb + Vector3(-0.28, 0.3 + float(k) * 0.55, 0.35), pb + Vector3(0.28, 0.7 + float(k) * 0.55, 0.37), blue.darkened(0.25))
	b.box("lamp", pb + Vector3(-0.07, 2.45, -0.07), pb + Vector3(0.07, 2.65, 0.07), Color(0.95, 0.95, 1.0))
	c.d.box("lamp", pb + Vector3(-0.3, 2.0, 0.351), pb + Vector3(0.3, 2.2, 0.36), Color(0.95, 0.95, 1.0))
	c.glow(pb + Vector3(0, 2.55, 0))
	_face_lights(c, x0, z0, bw, bd, y0, top, 2)


# =============================================================================
# Modern (stages 9-10)
# =============================================================================

## Office tower: a stone podium with a glazed lobby and canopy, a curtain
## wall or ribbon-window shaft, a machine room and a lit company sign.
static func _office(c: BuildingKit.Ctx, w: float, d: float, stage: int) -> void:
	var x0 := 0.45
	var z0 := 0.4
	var bw := w - 0.9
	var zf := d - 0.75
	var bd := zf - z0
	var style := c.rng.randi_range(0, 2)
	var key := "f_office" if style == 1 else "f_glass"
	var fh: float = ViewMaterials.FACADES[key][2]
	var yg := 4.8
	var floors := c.rng.randi_range(4, 7)
	var top := yg + fh * float(floors)
	if not KitParts.site(c, x0, z0, bw, bd, top, stage, "steel" if key == "f_glass" else "concrete", Vector2(w, d)):
		return
	var b := c.b
	var stone := Color(0.75, 0.73, 0.7).darkened(c.rng.randf() * 0.3)
	var tint := KitParts.pick(c, KitParts.GLASS_TINTS) if style != 2 else Color(0.35, 0.38, 0.42)
	var fin := Color(0.62, 0.65, 0.68) if style == 0 else (Color(0.24, 0.26, 0.29) if style == 2 else KitParts.pick(c, KitParts.CONCRETES))
	# Podium with a recessed lobby.
	b.box("ashlar", Vector3(x0, -0.6, z0), Vector3(x0 + bw, 0.15, z0 + bd), stone)
	b.box("ashlar", Vector3(x0, 0.15, z0), Vector3(x0 + bw, yg, z0 + bd - 0.8), stone)
	b.box("glass", Vector3(x0 + 0.3, 0.15, z0 + bd - 0.82), Vector3(x0 + bw - 0.3, yg - 0.4, z0 + bd - 0.78), Color.WHITE)
	for k in 4:
		var px := x0 + 0.15 + (bw - 0.3) * float(k) / 3.0
		b.box("ashlar", Vector3(px - 0.15, 0.15, z0 + bd - 0.3), Vector3(px + 0.15, yg, z0 + bd), stone.lightened(0.05))
	b.box("ashlar", Vector3(x0 - 0.05, yg - 0.4, z0), Vector3(x0 + bw + 0.05, yg, z0 + bd + 0.05), stone.lightened(0.08))
	b.box("steel", Vector3(x0 + bw * 0.3, 3.0, z0 + bd), Vector3(x0 + bw * 0.7, 3.15, z0 + bd + 1.3), fin)
	c.light(Vector3(x0 + bw * 0.5, 2.2, z0 + bd + 0.6))
	c.light(Vector3(x0 + bw * 0.2, 2.2, z0 + bd + 0.6))
	# Shaft.
	KitParts.facade_box(c, key, x0, z0, bw, bd, yg, top, 1.5 if key == "f_glass" else 1.3, tint if key == "f_glass" else fin)
	if key == "f_glass":
		for p in [Vector2(x0, z0), Vector2(x0 + bw, z0), Vector2(x0, z0 + bd), Vector2(x0 + bw, z0 + bd)]:
			b.box("steel", Vector3(p.x - 0.14, yg, p.y - 0.14), Vector3(p.x + 0.14, top, p.y + 0.14), fin)
		if style == 2:
			KitParts.each_face(c, x0, z0, bw, bd, func(L: float, _i: int) -> void:
				var m := maxi(1, roundi(L / 1.5))
				for k in range(1, m):
					c.d.box("steel", Vector3(L * float(k) / float(m) - 0.04, yg, 0.0), Vector3(L * float(k) / float(m) + 0.04, top, 0.18), fin))
	else:
		KitParts.each_face(c, x0, z0, bw, bd, func(L: float, _i: int) -> void:
			var m := maxi(1, roundi(L / 1.3))
			for k in m + 1:
				var x := L * float(k) / float(m)
				c.d.box("concrete", Vector3(x - 0.07, yg, 0.0), Vector3(x + 0.07, top, 0.25), fin.lightened(0.06)))
	b.box("steel", Vector3(x0 - 0.05, top, z0 - 0.05), Vector3(x0 + bw + 0.05, top + 0.8, z0 + bd + 0.05), fin)
	var y := top + 0.8
	b.box("concrete", Vector3(x0 + bw * 0.25, y, z0 + bd * 0.3), Vector3(x0 + bw * 0.75, y + 2.4, z0 + bd * 0.75), fin.darkened(0.05))
	KitParts.roof_clutter(c, x0, z0, bw, bd, y, true)
	# Company sign on the top edge.
	c.push(Vector3(x0, 0, z0 + bd + 0.05))
	_sign_board(c, bw * 0.2, bw * 0.8, top + 0.05, 0.7, KitParts.pick(c, [Color(0.35, 0.7, 1.0), Color(1.0, 0.55, 0.2), Color(0.95, 0.95, 0.98)]), Color(0.1, 0.12, 0.15), 0.02)
	c.pop()
	b.box("lamp", Vector3(x0 + bw * 0.5 - 0.1, y + 2.4, z0 + bd * 0.5 - 0.1), Vector3(x0 + bw * 0.5 + 0.1, y + 2.6, z0 + bd * 0.5 + 0.1), Color(1.0, 0.12, 0.08))
	c.glow(Vector3(x0 + bw * 0.5, y + 2.5, z0 + bd * 0.5))
	c.top(y + 2.6)
	_face_lights(c, x0, z0, bw, bd, yg, top, 3)
	KitParts.tree(c, Vector3(0.45, 0, d - 0.35), 0.75)
	KitParts.street_lamp(c, Vector3(w - 0.3, 0, d - 0.15), true)


## University: a grand stone main building with a portico and a copper dome
## on a drum, a modern glass or concrete wing behind, a quad with lawn and
## trees, front lawns, lamps and flags.
static func _university(c: BuildingKit.Ctx, w: float, d: float, stage: int) -> void:
	var x0 := 0.4
	var bw := w - 0.8
	var mz0 := d * 0.4
	var zf := d - 1.5
	var md := zf - mz0
	var plinth := 0.9
	var top := plinth + 7.2
	if not KitParts.site(c, x0, mz0, bw, md, top + 4.0, stage, "masonry", Vector2(w, d)):
		if stage == 2:
			# The modern wing's skeleton rises behind.
			KitParts.site(c, x0 + 0.2, 0.3, bw * 0.5, mz0 - 0.5, 13.0, 2, "concrete", Vector2(w, d))
		return
	var b := c.b
	var stone := Color(0.86, 0.82, 0.72).darkened(c.rng.randf() * 0.1)
	b.box("ashlar", Vector3(x0 - 0.05, -0.6, mz0 - 0.05), Vector3(x0 + bw + 0.05, plinth, zf + 0.05), stone.darkened(0.12))
	KitParts.facade_box(c, "f_ashlar", x0, mz0, bw, md, plinth, top, 1.5, stone, 14)
	# Front: wings with windows, the centre behind the portico.
	var pw := 4.0
	var px0 := x0 + bw * 0.5 - pw * 0.5
	c.push(Vector3(x0, 0, zf + 0.03))
	b.facade("f_ashlar", px0 - x0, plinth, top, 2, stone)
	c.push(Vector3(px0 - x0 + pw, 0, 0))
	b.facade("f_ashlar", x0 + bw - px0 - pw, plinth, top, 2, stone)
	c.pop()
	b.box("ashlar", Vector3(px0 - x0, plinth, -0.02), Vector3(px0 - x0 + pw, top, 0.0), stone)
	KitParts.door(c, bw * 0.5, plinth, Color(0.28, 0.2, 0.14), stone.lightened(0.05), false, 1.3, 2.9)
	_arch_win(c, bw * 0.5 - 1.2, plinth + 0.8, 0.6, 1.8, stone.lightened(0.05))
	_arch_win(c, bw * 0.5 + 1.2, plinth + 0.8, 0.6, 1.8, stone.lightened(0.05))
	_arch_win(c, bw * 0.5, plinth + 4.4, 0.9, 1.9, stone.lightened(0.05))
	c.pop()
	KitParts.sills_box(c, "f_ashlar", x0, mz0, bw, md, plinth, top, 1.5, stone.lightened(0.05), true, 10)
	KitParts.cornice(c, "ashlar", x0, mz0, bw, md, top, stone)
	var y := KitParts.flat_roof(c, x0, mz0, bw, md, top + 0.34, 0.7, "ashlar", stone)
	_portico(c, px0, px0 + pw, zf, plinth, top - plinth - 0.55, 1.2, 6, stone.lightened(0.04), "copper", COPPER)
	_steps(c, px0 + 0.1, px0 + pw - 0.1, zf + 1.2, plinth, 3, 0.1, stone.darkened(0.05))
	if c.rng.randf() < 0.5:
		_dome(c, Vector3(x0 + bw * 0.5, y, mz0 + md * 0.45), 1.6, 1.6, "copper", COPPER, stone)
	else:
		_campanile(c, Vector3(x0 + bw * 0.5, y, mz0 + md * 0.45), 2.2, 7.5, stone)
	_flag(c, Vector3(x0 + 0.6, y, mz0 + 0.6), 3.0, Color(0.12, 0.25, 0.55))
	_flag(c, Vector3(x0 + bw - 0.6, y, mz0 + 0.6), 3.0, Color(0.55, 0.12, 0.15))
	# Modern wing behind (left), a quad with lawn and trees (right).
	var wkey := "f_glass" if c.rng.randf() < 0.5 else "f_office"
	var wfh: float = ViewMaterials.FACADES[wkey][2]
	var wx0 := x0 + 0.2
	var ww := bw * 0.5
	var wz0 := 0.3
	var wd := mz0 - 0.5
	var wtop := 0.3 + wfh * 3.0
	var wcol := KitParts.pick(c, KitParts.GLASS_TINTS) if wkey == "f_glass" else KitParts.pick(c, KitParts.CONCRETES)
	b.box("concrete", Vector3(wx0, -0.6, wz0), Vector3(wx0 + ww, 0.3, wz0 + wd), KitParts.CONCRETES[2])
	KitParts.facade_box(c, wkey, wx0, wz0, ww, wd, 0.3, wtop, 1.5, wcol)
	KitParts.flat_roof(c, wx0, wz0, ww, wd, wtop, 0.5, "concrete", KitParts.CONCRETES[0])
	b.box("glass", Vector3(wx0 + ww * 0.3, 0.3, wz0 + wd), Vector3(wx0 + ww * 0.55, wtop - 0.3, mz0), Color.WHITE)
	var qx0 := wx0 + ww + 0.3
	b.box("plain", Vector3(qx0, -0.2, 0.3), Vector3(x0 + bw, 0.06, mz0 - 0.2), LAWN, 0.9)
	b.box("paving", Vector3(qx0 + (x0 + bw - qx0) * 0.45, -0.2, 0.3), Vector3(qx0 + (x0 + bw - qx0) * 0.55, 0.08, mz0 - 0.2), KitParts.LIGHT_STONE.darkened(0.1))
	KitParts.tree(c, Vector3(qx0 + 0.8, 0, 1.2), 0.85)
	KitParts.tree(c, Vector3(x0 + bw - 0.8, 0, mz0 - 1.2), 0.8)
	BuildingKit._bench(c, Vector3(x0 + bw - 1.0, 0.06, 1.0), PI * 0.5, 1.2)
	# Front lawns and lamps.
	for side in [0, 1]:
		var lx0 := x0 + 0.1 if side == 0 else px0 + pw + 0.2
		var lx1 := px0 - 0.2 if side == 0 else x0 + bw - 0.1
		b.box("plain", Vector3(lx0, -0.2, zf + 0.15), Vector3(lx1, 0.06, d - 0.15), LAWN, 0.9)
		BuildingKit._flower_clump(c, Vector3((lx0 + lx1) * 0.5, 0.06, d - 0.6), 0.35, 5)
	KitParts.street_lamp(c, Vector3(px0 - 0.1, 0, d - 0.25))
	KitParts.street_lamp(c, Vector3(px0 + pw + 0.1, 0, d - 0.25))
	_face_lights(c, x0, mz0, bw, md, plinth, top, 2)
	_face_lights(c, wx0, wz0, ww, wd, 0.3, wtop, 1)


## A clock tower (campanile) on a roof: stone shaft, clocks on all sides,
## an open belfry and a copper spire.
static func _campanile(c: BuildingKit.Ctx, p: Vector3, s: float, h: float, stone: Color) -> void:
	var b := c.b
	var x0 := p.x - s * 0.5
	var z0 := p.z - s * 0.5
	b.box("ashlar", Vector3(x0, p.y - 0.5, z0), Vector3(x0 + s, p.y + h, z0 + s), stone)
	KitParts.band(c, "ashlar", x0, z0, s, s, p.y + h - 2.4, 0.2, 0.08, stone.lightened(0.06))
	KitParts.each_face(c, x0, z0, s, s, func(L: float, _i: int) -> void:
		_clock(c, Vector3(L * 0.5, p.y + h - 1.2, 0.02), 0.62)
		_gwin(c, L * 0.5, p.y + 1.0, 0.35, 1.4, stone.lightened(0.05), false))
	var by := p.y + h
	for q in [Vector2(x0, z0), Vector2(x0 + s, z0), Vector2(x0, z0 + s), Vector2(x0 + s, z0 + s)]:
		b.box("ashlar", Vector3(q.x - 0.25, by, q.y - 0.25), Vector3(q.x + 0.25, by + 2.0, q.y + 0.25), stone)
	b.cylinder("metal", Vector3(p.x, by + 0.6, p.z), 0.42, 0.18, 0.7, 10, Color(0.75, 0.55, 0.2))
	b.box("ashlar", Vector3(x0 - 0.3, by + 2.0, z0 - 0.3), Vector3(x0 + s + 0.3, by + 2.3, z0 + s + 0.3), stone.lightened(0.06))
	var apex := Vector3(p.x, by + 5.2, p.z)
	var cs := [Vector3(x0 - 0.2, by + 2.3, z0 - 0.2), Vector3(x0 + s + 0.2, by + 2.3, z0 - 0.2), Vector3(x0 + s + 0.2, by + 2.3, z0 + s + 0.2), Vector3(x0 - 0.2, by + 2.3, z0 + s + 0.2)]
	for i in 4:
		var a: Vector3 = cs[i]
		var e: Vector3 = cs[(i + 1) % 4]
		var mid := (a + e) * 0.5
		b.tri_n("copper", a, e, apex, COPPER, (mid - Vector3(p.x, mid.y, p.z)).normalized() + Vector3(0, 0.35, 0),
				Vector2(0, 3.0), Vector2(a.distance_to(e), 3.0), Vector2(a.distance_to(e) * 0.5, 0))
	b.blob("metal", apex + Vector3(0, 0.15, 0), Vector3(0.14, 0.14, 0.14), GOLD)
	c.glow(Vector3(p.x, p.y + h - 1.2, z0 + s + 0.6))
	c.top(apex.y + 0.3)


## Stadium: concrete stands on four sides around a striped pitch, a roofed
## main stand at the back, an entrance gate in the front stand and four
## floodlight masts whose heads glow at night.
static func _stadium(c: BuildingKit.Ctx, w: float, d: float, stage: int) -> void:
	var b := c.b
	var con := KitParts.pick(c, KitParts.CONCRETES)
	var px0 := 3.4
	var px1 := w - 3.4
	var pz0 := 3.2
	var pz1 := d - 3.0
	if stage == 0:
		BuildingKit._stakes(c, 0.3, 0.3, w - 0.6, d - 0.6)
		return
	b.box("plain", Vector3(px0 - 0.3, -0.3, pz0 - 0.3), Vector3(px1 + 0.3, 0.05, pz1 + 0.3), Color(0.42, 0.3, 0.2) if stage < 3 else Color(0.36, 0.52, 0.22))
	if stage == 1:
		b.box("concrete", Vector3(0.2, -0.5, 0.2), Vector3(w - 0.2, 0.25, pz0 - 0.5), con)
		b.box("concrete", Vector3(0.2, -0.5, pz1 + 0.5), Vector3(w - 0.2, 0.25, d - 0.2), con)
		BuildingKit._stone_pile(c, Vector3(w * 0.5, 0, d * 0.5), 6)
		return
	var seat_cols: Array = [[Color(0.75, 0.15, 0.12), Color(0.92, 0.92, 0.9)], [Color(0.12, 0.3, 0.65), Color(0.95, 0.8, 0.2)],
		[Color(0.15, 0.45, 0.2), Color(0.92, 0.92, 0.9)]][c.rng.randi_range(0, 2)]
	var tiers := 3
	var rise := 0.75
	var done := stage >= 3
	# Back and front stands (along X), end stands (along Z).
	_stand(c, Vector3(0.0, 0, pz0 - 0.2), Vector3(w, 0, 0.0), tiers + 1, rise, con, seat_cols, done, Vector3(0, 0, -1))
	_stand(c, Vector3(0.0, 0, pz1 + 0.2), Vector3(w, 0, d), tiers, rise, con, seat_cols, done, Vector3(0, 0, 1))
	_stand(c, Vector3(px0 - 0.2, 0, pz0 - 0.2), Vector3(0.0, 0, pz1 + 0.2), tiers, rise, con, seat_cols, done, Vector3(-1, 0, 0))
	_stand(c, Vector3(px1 + 0.2, 0, pz0 - 0.2), Vector3(w, 0, pz1 + 0.2), tiers, rise, con, seat_cols, done, Vector3(1, 0, 0))
	var back_h := float(tiers + 1) * rise
	if not done:
		KitParts.crane(c, Vector3(w - 1.2, 0, 1.2), 12.0, 8.0)
		return
	# Pitch: stripes, lines, goals.
	var stripes := 8
	for i in stripes:
		var xa := px0 + (px1 - px0) * float(i) / float(stripes)
		var xb := px0 + (px1 - px0) * float(i + 1) / float(stripes)
		b.box("plain", Vector3(xa, 0.05, pz0), Vector3(xb, 0.07 if i % 2 == 0 else 0.065, pz1), Color(0.3, 0.52, 0.2) if i % 2 == 0 else Color(0.36, 0.6, 0.24))
	var white := Color(0.95, 0.95, 0.92)
	var m := 0.4
	var lx0 := px0 + m
	var lx1 := px1 - m
	var lz0 := pz0 + m
	var lz1 := pz1 - m
	var ly := 0.075
	for seg in [[Vector3(lx0, ly, lz0), Vector3(lx1, ly, lz0)], [Vector3(lx0, ly, lz1), Vector3(lx1, ly, lz1)], [Vector3(lx0, ly, lz0), Vector3(lx0, ly, lz1)],
			[Vector3(lx1, ly, lz0), Vector3(lx1, ly, lz1)], [Vector3((lx0 + lx1) * 0.5, ly, lz0), Vector3((lx0 + lx1) * 0.5, ly, lz1)]]:
		c.d.box("plain", (seg[0] as Vector3) - Vector3(0.03, 0.005, 0.03), (seg[1] as Vector3) + Vector3(0.03, 0.005, 0.03), white)
	var cc := Vector3((lx0 + lx1) * 0.5, ly, (lz0 + lz1) * 0.5)
	for i in 12:
		var a0 := TAU * float(i) / 12.0
		var a1 := TAU * float(i + 1) / 12.0
		c.d.beam("plain", cc + Vector3(cos(a0), 0, sin(a0)) * 0.9, cc + Vector3(cos(a1), 0, sin(a1)) * 0.9, 0.05, white)
	for gx in [lx0, lx1]:
		var s := 1.0 if gx == lx0 else -1.0
		for gz in [cc.z - 0.6, cc.z + 0.6]:
			b.box("steel", Vector3(gx - 0.03, 0.05, gz - 0.03), Vector3(gx + 0.03, 0.8, gz + 0.03), white)
		b.box("steel", Vector3(gx - 0.03, 0.77, cc.z - 0.63), Vector3(gx + 0.03, 0.83, cc.z + 0.63), white)
		c.d.box("plain", Vector3(minf(gx, gx + s * 1.2) - 0.02, ly - 0.005, cc.z - 1.4), Vector3(maxf(gx, gx + s * 1.2) + 0.02, ly + 0.005, cc.z + 1.4), white)
	# Roof over the main (back) stand on steel posts.
	var ry := back_h + 3.2
	for i in 5:
		var x := 0.4 + (w - 0.8) * float(i) / 4.0
		b.box("steel", Vector3(x - 0.1, back_h, 0.15), Vector3(x + 0.1, ry + 0.4, 0.35), Color(0.75, 0.76, 0.78))
		c.d.beam("steel", Vector3(x, ry + 0.4, 0.25), Vector3(x, ry - 0.1, pz0 - 0.2), 0.12, Color(0.75, 0.76, 0.78))
	b.quad_uv("steel", Vector3(0.0, ry + 0.4, 0.0), Vector3(w, ry + 0.4, 0.0), Vector3(w, ry - 0.1, pz0 - 0.1), Vector3(0.0, ry - 0.1, pz0 - 0.1),
			Vector2(0, 0), Vector2(w, 0), Vector2(w, pz0), Vector2(0, pz0), Color(0.82, 0.83, 0.85), Vector3(0, 1, 0.1))
	b.quad_uv("steel", Vector3(0.0, ry + 0.3, 0.0), Vector3(w, ry + 0.3, 0.0), Vector3(w, ry - 0.2, pz0 - 0.1), Vector3(0.0, ry - 0.2, pz0 - 0.1),
			Vector2(0, 0), Vector2(w, 0), Vector2(w, pz0), Vector2(0, pz0), Color(0.55, 0.56, 0.58), Vector3(0, -1, -0.1))
	b.box("steel", Vector3(0.0, ry - 0.3, pz0 - 0.2), Vector3(w, ry - 0.05, pz0 - 0.05), seat_cols[0])
	# Scoreboard on the back of the roof.
	b.box("steel", Vector3(w * 0.5 - 1.5, ry + 0.4, 0.15), Vector3(w * 0.5 + 1.5, ry + 1.6, 0.35), Color(0.15, 0.15, 0.16))
	b.box("lamp", Vector3(w * 0.5 - 1.35, ry + 0.55, 0.35), Vector3(w * 0.5 + 1.35, ry + 1.45, 0.37), Color(0.95, 0.75, 0.3))
	# Entrance gate through the front stand.
	var gx0 := w * 0.5 - 1.2
	b.box("concrete", Vector3(gx0 - 0.3, 0.0, d - 0.6), Vector3(gx0 + 2.7, 3.4, d - 0.05), con.lightened(0.05))
	b.box("plain", Vector3(gx0, 0.0, d - 0.04), Vector3(gx0 + 2.4, 2.4, d - 0.02), Color(0.06, 0.06, 0.07))
	c.push(Vector3(gx0, 0, d - 0.02))
	_sign_board(c, 0.1, 2.3, 2.6, 0.55, seat_cols[0], seat_cols[1], 0.02)
	c.pop()
	c.light(Vector3(w * 0.5, 2.0, d + 0.6))
	# Floodlight masts at the corners.
	for p in [Vector3(0.5, 0, 0.5), Vector3(w - 0.5, 0, 0.5), Vector3(0.5, 0, d - 0.5), Vector3(w - 0.5, 0, d - 0.5)]:
		var mh := 13.0
		b.cylinder("steel", p, 0.22, 0.12, mh, 8, Color(0.7, 0.72, 0.74), false)
		var to_c: Vector3 = (Vector3(w * 0.5, 0, d * 0.5) - p).normalized()
		var head: Vector3 = p + Vector3(0, mh, 0) + to_c * 0.3
		var side := Vector3(-to_c.z, 0, to_c.x)
		b.box("steel", head - side * 0.9 + Vector3(0, -0.1, 0), head + side * 0.9 + Vector3(0, 1.3, 0) + to_c * 0.15, Color(0.35, 0.36, 0.38))
		var f: Vector3 = head + to_c * 0.17
		b.quad_uv("lamp", f - side * 0.8 + Vector3(0, 1.2, 0), f + side * 0.8 + Vector3(0, 1.2, 0), f + side * 0.8, f - side * 0.8,
				Vector2.ZERO, Vector2(1, 0), Vector2(1, 1), Vector2(0, 1), Color(1.0, 0.98, 0.9), to_c + Vector3(0, -0.4, 0))
		c.glow(f + Vector3(0, 0.6, 0))
	for k in 3:
		c.light(Vector3(px0 + (px1 - px0) * (float(k) + 0.5) / 3.0, 4.0, (pz0 + pz1) * 0.5))
	c.top(14.5)


## One stand: tiers stepping up away from the pitch across the rectangle
## a..e (y ignored); `out` points away from the pitch.
static func _stand(c: BuildingKit.Ctx, a: Vector3, e: Vector3, tiers: int, rise: float, con: Color, seats: Array, done: bool, out: Vector3) -> void:
	var b := c.b
	var x0 := minf(a.x, e.x)
	var x1 := maxf(a.x, e.x)
	var z0 := minf(a.z, e.z)
	var z1 := maxf(a.z, e.z)
	var along_x := absf(out.z) > 0.5
	var depth := (z1 - z0) if along_x else (x1 - x0)
	var run := depth / float(tiers)
	for t in tiers:
		var o0 := float(t) * run
		var y := rise * float(t + 1)
		var mn: Vector3
		var mx: Vector3
		if along_x:
			if out.z < 0.0:
				mn = Vector3(x0, -0.3, z0)
				mx = Vector3(x1, y, z1 - o0)
			else:
				mn = Vector3(x0, -0.3, z0 + o0)
				mx = Vector3(x1, y, z1)
		else:
			if out.x < 0.0:
				mn = Vector3(x0, -0.3, z0)
				mx = Vector3(x1 - o0, y, z1)
			else:
				mn = Vector3(x0 + o0, -0.3, z0)
				mx = Vector3(x1, y, z1)
		b.box("concrete", mn, mx, con.darkened(0.04 * float(t % 2)))
		if done:
			# Seat rows on the step's top, alternating colours, at its front edge.
			var col: Color = seats[t % 2]
			var sm := mn
			var sx := mx
			sm.y = y
			sx.y = y + 0.18
			if along_x:
				if out.z < 0.0:
					sm.z = mx.z - run * 0.55
				else:
					sx.z = mn.z + run * 0.55
			else:
				if out.x < 0.0:
					sm.x = mx.x - run * 0.55
				else:
					sx.x = mn.x + run * 0.55
			b.box("plain", sm, sx, col)
	c.top(rise * float(tiers) + 0.2)


## Park plaza: paving, a round fountain with jets (or a modern sculpture in a
## shallow pool), trees in planters, flower beds, benches and lamps.
static func _park_plaza(c: BuildingKit.Ctx, w: float, d: float, stage: int) -> void:
	var b := c.b
	if stage == 0:
		BuildingKit._stakes(c, 0.2, 0.2, w - 0.4, d - 0.4)
		return
	var stone := KitParts.LIGHT_STONE.darkened(c.rng.randf() * 0.1)
	var cx := w * 0.5
	var cz := d * 0.5
	if stage == 1:
		b.box("paving", Vector3(0.1, -0.3, d * 0.5), Vector3(w - 0.1, 0.06, d - 0.1), stone)
		b.box("plain", Vector3(0.1, -0.3, 0.1), Vector3(w - 0.1, 0.02, d * 0.5), Color(0.42, 0.32, 0.22))
		for i in 3:
			b.box("paving", Vector3(0.6 + float(i) * 0.9, 0.02, 0.6), Vector3(1.3 + float(i) * 0.9, 0.3, 1.2), stone.darkened(0.05))
		return
	b.box("paving", Vector3(0.1, -0.3, 0.1), Vector3(w - 0.1, 0.06, d - 0.1), stone)
	for p in [[Vector3(0.05, -0.3, 0.05), Vector3(w - 0.05, 0.14, 0.2)], [Vector3(0.05, -0.3, d - 0.2), Vector3(w - 0.05, 0.14, d - 0.05)],
			[Vector3(0.05, -0.3, 0.05), Vector3(0.2, 0.14, d - 0.05)], [Vector3(w - 0.2, -0.3, 0.05), Vector3(w - 0.05, 0.14, d - 0.05)]]:
		b.box("ashlar", p[0], p[1], stone.darkened(0.08))
	var modern := c.rng.randf() < 0.35
	var r := 1.35
	b.cylinder("ashlar", Vector3(cx, -0.2, cz), r, r, 0.65 if not modern else 0.3, 16, stone.lightened(0.06), true, false)
	b.cylinder("pool", Vector3(cx, 0.4 if not modern else 0.22, cz), r - 0.12, r - 0.12, 0.02, 16, WATER, true, true)
	if stage == 2:
		for k in 4:
			var a := TAU * float(k) / 4.0 + PI * 0.25
			b.cylinder("ashlar", Vector3(cx + cos(a) * 2.1, 0.0, cz + sin(a) * 2.1), 0.45, 0.45, 0.4, 8, stone, true, false)
		return
	if modern:
		# Abstract steel sculpture.
		for k in 3:
			var a := TAU * float(k) / 3.0 + c.rng.randf() * 0.4
			b.obox("steel", Vector3(cx + cos(a) * 0.25, 1.3, cz + sin(a) * 0.25), Vector3(0.18, 2.4, 0.5), Color(0.75, 0.3, 0.2), a, 0.25, 0.0)
		c.top(2.6)
	else:
		b.cylinder("ashlar", Vector3(cx, 0.4, cz), 0.22, 0.18, 1.1, 8, stone, true, true)
		b.cylinder("ashlar", Vector3(cx, 1.4, cz), 0.2, 0.6, 0.18, 12, stone, true, true)
		b.cylinder("pool", Vector3(cx, 1.58, cz), 0.52, 0.52, 0.02, 12, WATER, true, true)
		b.cylinder("plain", Vector3(cx, 1.55, cz), 0.06, 0.02, 0.9, 6, Color(0.82, 0.9, 0.95))
		for k in 6:
			var a := TAU * float(k) / 6.0
			c.d.beam("plain", Vector3(cx + cos(a) * 0.55, 1.58, cz + sin(a) * 0.55), Vector3(cx + cos(a) * 0.95, 0.45, cz + sin(a) * 0.95), 0.03, Color(0.82, 0.9, 0.95))
		c.top(2.5)
	# Trees in round planters on the diagonals, flower beds between.
	for k in 4:
		var a := TAU * float(k) / 4.0 + PI * 0.25
		var p := Vector3(cx + cos(a) * 2.1, 0.0, cz + sin(a) * 2.1)
		b.cylinder("ashlar", p, 0.45, 0.45, 0.4, 8, stone, true, false)
		KitParts.tree(c, p + Vector3(0, 0.05, 0), 0.75 + c.rng.randf() * 0.15)
	for k in 4:
		var a := TAU * float(k) / 4.0
		var p := Vector3(cx + cos(a) * 2.25, 0.06, cz + sin(a) * 2.25)
		b.box("plain", p + Vector3(-0.35, -0.05, -0.35), p + Vector3(0.35, 0.12, 0.35), Color(0.3, 0.2, 0.12))
		if k % 2 == 0:
			BuildingKit._bench(c, p + Vector3(cos(a) * 0.55, 0.0, sin(a) * 0.55), -a - PI * 0.5, 1.3)
		BuildingKit._flower_clump(c, p + Vector3(0, 0.1, 0), 0.3, 5)
	var modern_lamps := c.rng.randf() < 0.5
	KitParts.street_lamp(c, Vector3(0.45, 0.06, 0.45), modern_lamps)
	KitParts.street_lamp(c, Vector3(w - 0.45, 0.06, d - 0.45), modern_lamps)
	KitParts.street_lamp(c, Vector3(w - 0.45, 0.06, 0.45), modern_lamps)
	KitParts.street_lamp(c, Vector3(0.45, 0.06, d - 0.45), modern_lamps)
