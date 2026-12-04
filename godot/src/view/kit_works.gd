class_name KitWorks
extends RefCounted
## Production chains and the camp (graphics.md §8): tent and campfire;
## clay pit, brickworks, iron mine, smithy (stage 5); sand pit, glassworks,
## sheep farm, weaver (stage 6); factory, coal mine, steel mill (stage 7);
## power plant (stage 8); cement works (stage 9). Same frame as BuildingKit
## (footprint x 0..w, z 0..d, front +Z); small near-only parts go to `c.d`.
## Every builder draws stages 0 (stakes), 1 (foundation and materials),
## 2 (frame / scaffolding) and 3 (finished, with lights, glows and smoke).

const IDS := ["tent", "campfire", "clay_pit", "brickworks", "iron_mine", "smithy", "sand_pit", "glassworks", "sheep_farm",
	"weaver", "factory", "coal_mine", "steel_mill", "power_plant", "cement_works"]

const CANVAS := [Color(0.9, 0.86, 0.74), Color(0.82, 0.76, 0.6), Color(0.86, 0.8, 0.68), Color(0.78, 0.74, 0.62)]
const CLAY := Color(0.64, 0.38, 0.24)
const SAND := Color(0.88, 0.77, 0.52)
const COAL := Color(0.12, 0.11, 0.11)
const ORE := Color(0.42, 0.24, 0.18)
const ROCK := Color(0.5, 0.49, 0.46)
const ROPE := Color(0.72, 0.62, 0.42)
const DARK := Color(0.04, 0.035, 0.03)
const WOOD := Color(0.52, 0.37, 0.22)


static func build(c: BuildingKit.Ctx, type: String, w: float, d: float, stage: int, _opts: Variant) -> void:
	match type:
		"tent": _tent(c, w, d, stage)
		"campfire": _campfire(c, w, d, stage)
		"clay_pit": _clay_pit(c, w, d, stage)
		"brickworks": _brickworks(c, w, d, stage)
		"iron_mine": _iron_mine(c, w, d, stage)
		"smithy": _smithy(c, w, d, stage)
		"sand_pit": _sand_pit(c, w, d, stage)
		"glassworks": _glassworks(c, w, d, stage)
		"sheep_farm": _sheep_farm(c, w, d, stage)
		"weaver": _weaver(c, w, d, stage)
		"factory": _factory(c, w, d, stage)
		"coal_mine": _coal_mine(c, w, d, stage)
		"steel_mill": _steel_mill(c, w, d, stage)
		"power_plant": _power_plant(c, w, d, stage)
		"cement_works": _cement_works(c, w, d, stage)
		_: BuildingKit._placeholder(c, w, d)


# =============================================================================
# Shared helpers
# =============================================================================

## Cylinder from p0 to p1 (any direction) on builder `bld`.
static func _cyl(bld: MeshBuilder, key: String, p0: Vector3, p1: Vector3, r0: float, r1: float, segs: int, col: Color, caps := true) -> void:
	var dir := p1 - p0
	var length := dir.length()
	if length < 1e-4:
		return
	var y := dir / length
	var ref := Vector3.UP if absf(y.y) < 0.95 else Vector3.RIGHT
	var x := ref.cross(y).normalized()
	var z := x.cross(y).normalized()
	var saved := bld.xform
	var saved_base := bld.base_y
	bld.xform = saved * Transform3D(Basis(x, y, z), p0)
	bld.base_y = saved_base - p0.y
	bld.cylinder(key, Vector3.ZERO, r0, r1, length, segs, col, caps, true)
	bld.xform = saved
	bld.base_y = saved_base


## A log lying on the ground from p0 to p1 (centre line at radius height).
static func _log(c: BuildingKit.Ctx, p0: Vector3, p1: Vector3, r: float, col := WOOD) -> void:
	_cyl(c.b, "planks", p0 + Vector3(0, r, 0), p1 + Vector3(0, r, 0), r, r * 0.92, 7, col)


## Gable roof in any surface key (slate, roof tiles, steel) with gable walls
## in `wall_key`. Same frame convention as BuildingKit._roof. Returns the ridge.
static func _gable(c: BuildingKit.Ctx, key: String, x0: float, z0: float, w: float, d: float, y: float, pitch: float, ridge_x: bool,
		roof_col: Color, wall_key: String, wall_col: Color, oe := 0.35, og := 0.25) -> float:
	var L := w if ridge_x else d
	var S := d if ridge_x else w
	if ridge_x:
		c.push(Vector3(x0, 0, z0), 0.0)
	else:
		c.push(Vector3(x0 + w, 0, z0), -PI * 0.5)
	var b := c.b
	var tp := tan(pitch)
	var rise := S * 0.5 * tp
	var yr := y + rise
	var ye := y - oe * tp
	var slope := (S * 0.5 + oe) / cos(pitch)
	var th := 0.14
	for side in [-1.0, 1.0]:
		var sf: float = side
		var ve := -oe if sf < 0.0 else S + oe
		var a := Vector3(-og, ye, ve)
		var e := Vector3(L + og, ye, ve)
		var f := Vector3(L + og, yr, S * 0.5)
		var g := Vector3(-og, yr, S * 0.5)
		var want := Vector3(0, cos(pitch), sf * sin(pitch))
		b.quad_uv(key, a, e, f, g, Vector2(-og, slope), Vector2(L + og, slope), Vector2(L + og, 0), Vector2(-og, 0), roof_col, want)
		var dn := Vector3(0, -th, 0)
		b.quad_uv("timber", a + dn, e + dn, f + dn, g + dn, Vector2.ZERO, Vector2(L, 0), Vector2(L, 1), Vector2(0, 1), Color(0.3, 0.22, 0.15), -want)
		b.quad_uv(key, a, e, e + dn, a + dn, Vector2.ZERO, Vector2(L, 0), Vector2(L, th), Vector2(0, th), roof_col.darkened(0.2), Vector3(0, 0, sf))
	for end in 2:
		var u := 0.0 if end == 0 else L
		var n := Vector3(-1, 0, 0) if end == 0 else Vector3(1, 0, 0)
		b.tri_n(wall_key, Vector3(u, y, 0), Vector3(u, y, S), Vector3(u, yr, S * 0.5), wall_col, n, Vector2(0, -y), Vector2(S, -y), Vector2(S * 0.5, -yr))
		# Verge boards along the gable slopes.
		b.quad_uv(key, Vector3(u - og if end == 0 else u + og, ye, -oe), Vector3(u - og if end == 0 else u + og, yr, S * 0.5),
				Vector3(u - og if end == 0 else u + og, yr - th, S * 0.5), Vector3(u - og if end == 0 else u + og, ye - th, -oe),
				Vector2.ZERO, Vector2(slope, 0), Vector2(slope, th), Vector2(0, th), roof_col.darkened(0.2), n)
		b.quad_uv(key, Vector3(u - og if end == 0 else u + og, ye, S + oe), Vector3(u - og if end == 0 else u + og, yr, S * 0.5),
				Vector3(u - og if end == 0 else u + og, yr - th, S * 0.5), Vector3(u - og if end == 0 else u + og, ye - th, S + oe),
				Vector2.ZERO, Vector2(slope, 0), Vector2(slope, th), Vector2(0, th), roof_col.darkened(0.2), n)
	b.box(key, Vector3(-og - 0.04, yr - 0.06, S * 0.5 - 0.12), Vector3(L + og + 0.04, yr + 0.08, S * 0.5 + 0.12), roof_col.darkened(0.15))
	c.pop()
	c.top(yr + 0.1)
	return yr


## Open lean-to shed on posts (roof sloping to the front): racks, goods.
static func _shed(c: BuildingKit.Ctx, x0: float, z0: float, w: float, d: float, h_back: float, h_front: float, key: String, roof_col: Color) -> void:
	var b := c.b
	for p in [Vector2(x0, z0), Vector2(x0 + w, z0), Vector2(x0, z0 + d), Vector2(x0 + w, z0 + d), Vector2(x0 + w * 0.5, z0 + d), Vector2(x0 + w * 0.5, z0)]:
		var q: Vector2 = p
		var h := h_back if q.y < z0 + 0.01 else h_front
		b.box("timber", Vector3(q.x - 0.08, 0, q.y - 0.08), Vector3(q.x + 0.08, h, q.y + 0.08), c.timber)
	b.box("timber", Vector3(x0 - 0.1, h_front - 0.16, z0 + d - 0.09), Vector3(x0 + w + 0.1, h_front, z0 + d + 0.09), c.timber)
	var a := Vector3(x0 - 0.3, h_back + 0.12, z0 - 0.3)
	var e := Vector3(x0 + w + 0.3, h_back + 0.12, z0 - 0.3)
	var f := Vector3(x0 + w + 0.3, h_front - 0.05, z0 + d + 0.45)
	var g := Vector3(x0 - 0.3, h_front - 0.05, z0 + d + 0.45)
	var len_s := a.distance_to(g)
	b.quad_uv(key, a, e, f, g, Vector2.ZERO, Vector2(w + 0.6, 0), Vector2(w + 0.6, len_s), Vector2(0, len_s), roof_col, Vector3(0, 1, 0.3))
	var dn := Vector3(0, -0.08, 0)
	b.quad_uv("timber", a + dn, e + dn, f + dn, g + dn, Vector2.ZERO, Vector2(1, 0), Vector2(1, 1), Vector2(0, 1), Color(0.32, 0.23, 0.15), Vector3(0, -1, -0.3))
	b.quad_uv(key, g, f, f + dn, g + dn, Vector2.ZERO, Vector2(w, 0), Vector2(w, 0.08), Vector2(0, 0.08), roof_col.darkened(0.2), Vector3(0, 0, 1))
	c.top(h_back + 0.2)


## Stack of bricks on a pallet (rows of small blocks), detail beyond the base.
static func _brick_stack(c: BuildingKit.Ctx, p: Vector3, col: Color, layers := 4, rot := 0.0) -> void:
	c.push(p, rot)
	c.b.box("planks", Vector3(-0.5, 0, -0.4), Vector3(0.5, 0.12, 0.4), Color(0.6, 0.47, 0.3))
	c.b.box("brick", Vector3(-0.46, 0.12, -0.36), Vector3(0.46, 0.12 + 0.14 * float(layers), 0.36), col)
	c.d.box("planks", Vector3(-0.5, 0.12 + 0.14 * float(layers), -0.02), Vector3(0.5, 0.15 + 0.14 * float(layers), 0.02), Color(0.6, 0.47, 0.3))
	c.pop()


## Rough heap of material (clay, sand, coal, ore) from a few jittered blobs.
static func _heap(c: BuildingKit.Ctx, p: Vector3, r: float, h: float, col: Color, n := 3) -> void:
	c.b.blob("plain", p + Vector3(0, h * 0.25, 0), Vector3(r, h, r * 0.9), col, c.rng, 0.18, 1)
	for i in n - 1:
		var a := c.rng.randf() * TAU
		var q := p + Vector3(cos(a) * r * 0.6, 0, sin(a) * r * 0.5)
		c.b.blob("plain", q + Vector3(0, h * 0.15, 0), Vector3(r * 0.6, h * 0.65, r * 0.55), col.darkened(c.rng.randf() * 0.12), c.rng, 0.2, 1)


## Narrow-gauge track from a to b (rails and sleepers, horizontal).
static func _track(c: BuildingKit.Ctx, a: Vector3, e: Vector3) -> void:
	var dir := (e - a).normalized()
	var side := dir.cross(Vector3.UP).normalized()
	var length := a.distance_to(e)
	var n := maxi(2, int(length / 0.55))
	for i in n + 1:
		var p := a.lerp(e, float(i) / float(n))
		c.b.beam("planks", p - side * 0.45 + Vector3(0, 0.04, 0), p + side * 0.45 + Vector3(0, 0.04, 0), 0.09, Color(0.4, 0.3, 0.2))
	for s in [-0.3, 0.3]:
		var sf: float = s
		c.b.beam("iron", a + side * sf + Vector3(0, 0.12, 0), e + side * sf + Vector3(0, 0.12, 0), 0.06, Color(0.3, 0.28, 0.27))


## Mine cart (iron tub on wheels) with a load.
static func _tub(c: BuildingKit.Ctx, p: Vector3, rot: float, load: Color) -> void:
	c.push(p, rot)
	var b := c.b
	b.box("iron", Vector3(-0.42, 0.25, -0.3), Vector3(0.42, 0.8, 0.3), Color(0.32, 0.3, 0.28))
	b.box("iron", Vector3(-0.46, 0.76, -0.34), Vector3(0.46, 0.82, 0.34), Color(0.25, 0.24, 0.22))
	b.blob("plain", Vector3(0, 0.82, 0), Vector3(0.38, 0.16, 0.26), load, c.rng, 0.25)
	for x in [-0.28, 0.28]:
		for z in [-0.32, 0.32]:
			_cyl(c.d, "iron", Vector3(float(x), 0.14, float(z) - 0.03), Vector3(float(x), 0.14, float(z) + 0.03), 0.14, 0.14, 8, Color(0.2, 0.2, 0.2))
	c.pop()


## Timber stage-2 frame for a simple shed or hall plus piles of material.
static func _frame_stage(c: BuildingKit.Ctx, x0: float, z0: float, bw: float, bd: float, w: float, d: float, floors: int, ridge_x: bool, stage: int) -> bool:
	if stage == 0:
		BuildingKit._stakes(c, x0, z0, bw, bd)
		return false
	if stage < 3:
		BuildingKit._plinth(c, x0, z0, bw, bd, 0.3)
		if stage == 2:
			BuildingKit._frame_only(c, x0, z0, bw, bd, floors, ridge_x, deg_to_rad(40.0))
		BuildingKit._piles(c, w, d - 0.6, stage)
		return false
	return true


# =============================================================================
# Camp (stage 1)
# =============================================================================

## Canvas tent of the first settlers: a ridge tent or a round bell tent,
## guy ropes, bedrolls and a lantern at the open flap.
static func _tent(c: BuildingKit.Ctx, w: float, d: float, stage: int) -> void:
	var b := c.b
	var cx := w * 0.5
	var cz := d * 0.5
	if stage == 0:
		BuildingKit._stakes(c, 0.4, 0.4, w - 0.8, d - 0.8)
		return
	var canvas: Color = CANVAS[c.rng.randi_range(0, CANVAS.size() - 1)]
	var bell := c.rng.randf() < 0.45
	b.box("cloth", Vector3(cx - 1.5, -0.05, cz - 1.5), Vector3(cx + 1.5, 0.03, cz + 1.5), Color(0.45, 0.38, 0.28))
	if stage == 1:
		# Poles laid out and the canvas still rolled up.
		_log(c, Vector3(cx - 1.2, 0, cz - 0.6), Vector3(cx + 1.2, 0, cz - 0.6), 0.05)
		_log(c, Vector3(cx - 1.2, 0, cz - 0.4), Vector3(cx + 1.0, 0, cz - 0.4), 0.05)
		_cyl(c.b, "cloth", Vector3(cx - 0.9, 0.22, cz + 0.5), Vector3(cx + 0.9, 0.22, cz + 0.5), 0.22, 0.22, 8, canvas)
		_crate(c, Vector3(cx + 1.2, 0, cz + 1.2))
		return
	if bell:
		var r := 1.65
		var hw := 0.55
		var top := 2.7
		b.cylinder("planks", Vector3(cx, 0, cz), 0.05, 0.05, top + 0.25, 6, WOOD, false)
		if stage >= 3:
			b.cylinder("cloth", Vector3(cx, 0.0, cz), r, r, hw, 16, canvas, false, true)
			b.cylinder("cloth", Vector3(cx, hw, cz), r + 0.08, 0.05, top - hw, 16, canvas, false, true)
			b.cylinder("cloth", Vector3(cx, hw - 0.02, cz), r + 0.1, r + 0.08, 0.1, 16, canvas.darkened(0.12), false, true)
			# Door flap: a dark opening and the canvas tied back.
			b.quad("plain", Vector3(cx - 0.35, hw + 0.9, cz + r + 0.02), Vector3(cx + 0.35, hw + 0.9, cz + r + 0.02), Vector3(cx + 0.4, 0.02, cz + r + 0.02),
					Vector3(cx - 0.4, 0.02, cz + r + 0.02), DARK)
			b.tri_n("cloth", Vector3(cx + 0.35, hw + 0.9, cz + r + 0.04), Vector3(cx + 0.75, 0.05, cz + r + 0.1), Vector3(cx + 0.4, 0.05, cz + r + 0.05),
					canvas.darkened(0.08), Vector3(0, 0, 1))
			b.blob("cloth", Vector3(cx + 0.55, hw + 0.15, cz + r + 0.1), Vector3(0.12, 0.12, 0.1), canvas.darkened(0.15))
			b.blob("ember", Vector3(cx, top + 0.27, cz), Vector3(0.05, 0.05, 0.05), Color.WHITE)
		else:
			b.cylinder("cloth", Vector3(cx, hw, cz), r + 0.08, 0.05, top - hw, 16, canvas, false, true)
		# Guy ropes and pegs.
		for i in 8:
			var a := TAU * float(i) / 8.0 + PI / 8.0
			var dir := Vector3(cos(a), 0, sin(a))
			var p0 := Vector3(cx, hw + 0.05, cz) + dir * (r + 0.05)
			var p1 := Vector3(cx, 0.0, cz) + dir * (r + 0.85)
			c.d.beam("plain", p0, p1, 0.015, ROPE)
			c.d.box("planks", p1 + Vector3(-0.03, -0.05, -0.03), p1 + Vector3(0.03, 0.15, 0.03), WOOD)
		c.top(top + 0.3)
		if stage >= 3:
			BuildingKit._lantern_box(c, Vector3(cx - 0.75, hw + 0.75, cz + r + 0.12))
			c.light(Vector3(cx, 1.2, cz + r + 0.8))
	else:
		var hw := 1.35
		var zb := cz - 1.45
		var zf := cz + 1.45
		var ridge := 2.05
		var eave := 0.3
		for z in [zb, zf]:
			b.box("planks", Vector3(cx - 0.05, 0, float(z) - 0.05), Vector3(cx + 0.05, ridge + 0.2, float(z) + 0.05), WOOD)
		b.beam("planks", Vector3(cx, ridge, zb - 0.1), Vector3(cx, ridge, zf + 0.1), 0.07, WOOD)
		var sides: Array = [-1.0, 1.0] if stage >= 3 else [-1.0]
		for side in sides:
			var sf: float = side
			var ea := Vector3(cx + sf * hw, eave, zb)
			var ef := Vector3(cx + sf * hw, eave, zf)
			var ra := Vector3(cx, ridge, zb)
			var rf := Vector3(cx, ridge, zf)
			b.quad_uv("cloth", ra, rf, ef, ea, Vector2.ZERO, Vector2(2.9, 0), Vector2(2.9, 1.8), Vector2(0, 1.8), canvas, Vector3(sf, 0.8, 0))
			b.quad_uv("cloth", ra, rf, ef, ea, Vector2.ZERO, Vector2(2.9, 0), Vector2(2.9, 1.8), Vector2(0, 1.8), canvas.darkened(0.3), Vector3(-sf, -0.8, 0))
			b.quad_uv("cloth", ea, ef, Vector3(ef.x, 0.0, zf), Vector3(ea.x, 0.0, zb), Vector2.ZERO, Vector2(2.9, 0), Vector2(2.9, 0.3), Vector2(0, 0.3),
					canvas.darkened(0.06), Vector3(sf, 0, 0))
			# A darker patch on the canvas.
			if c.rng.randf() < 0.6:
				var t := c.rng.randf_range(0.25, 0.6)
				var pz := lerpf(zb + 0.4, zf - 0.8, c.rng.randf())
				var pa := ra.lerp(ea, t) + Vector3(sf * 0.01, 0.01, 0) + Vector3(0, 0, pz - zb)
				b.quad_uv("cloth", pa, pa + Vector3(0, 0, 0.5), pa + Vector3(0, 0, 0.5) + (ea - ra).normalized() * 0.45, pa + (ea - ra).normalized() * 0.45,
						Vector2.ZERO, Vector2(0.5, 0), Vector2(0.5, 0.45), Vector2(0, 0.45), canvas.darkened(0.18), Vector3(sf, 0.8, 0))
			# Guy ropes to pegs.
			for z in [zb + 0.3, cz, zf - 0.3]:
				var p0 := Vector3(cx + sf * hw, eave, float(z))
				var p1 := Vector3(cx + sf * (hw + 0.7), 0.0, float(z))
				c.d.beam("plain", p0, p1, 0.015, ROPE)
				c.d.box("planks", p1 + Vector3(-0.03, -0.05, -0.03), p1 + Vector3(0.03, 0.15, 0.03), WOOD)
		if stage >= 3:
			# Closed back, open front with the flaps tied back.
			b.tri_n("cloth", Vector3(cx - hw, eave, zb), Vector3(cx + hw, eave, zb), Vector3(cx, ridge, zb), canvas.darkened(0.05), Vector3(0, 0, -1))
			b.quad("cloth", Vector3(cx - hw, eave, zb), Vector3(cx + hw, eave, zb), Vector3(cx + hw, 0, zb), Vector3(cx - hw, 0, zb), canvas.darkened(0.05))
			b.tri_n("plain", Vector3(cx - hw + 0.15, 0.02, zf - 0.05), Vector3(cx + hw - 0.15, 0.02, zf - 0.05), Vector3(cx, ridge - 0.1, zf - 0.05), DARK, Vector3(0, 0, 1))
			for sf in [-1.0, 1.0]:
				var s: float = sf
				b.tri_n("cloth", Vector3(cx, ridge, zf + 0.02), Vector3(cx + s * hw, eave, zf + 0.02), Vector3(cx + s * (hw - 0.35), 0.05, zf + 0.3),
						canvas.darkened(0.1), Vector3(0, 0.2, 1))
			c.d.beam("plain", Vector3(cx, ridge + 0.15, zf + 0.05), Vector3(cx, 0, zf + 1.0), 0.015, ROPE)
			c.d.beam("plain", Vector3(cx, ridge + 0.15, zb - 0.05), Vector3(cx, 0, zb - 1.0), 0.015, ROPE)
			BuildingKit._lantern_box(c, Vector3(cx + 0.18, 1.35, zf + 0.12))
			c.light(Vector3(cx, 1.0, zf + 0.9))
			# A bedroll showing inside the entrance.
			b.blob("cloth", Vector3(cx - 0.3, 0.12, zf - 0.6), Vector3(0.35, 0.12, 0.25), Color(0.55, 0.22, 0.15))
		c.top(ridge + 0.2)
	if stage >= 3:
		match c.rng.randi_range(0, 2):
			0: BuildingKit._barrel(c, Vector3(w - 0.4, 0, d - 0.4), 0.7)
			1: _crate(c, Vector3(0.45, 0, d - 0.45))
			_: BuildingKit._sack(c, Vector3(w - 0.45, 0, d - 0.35))


static func _crate(c: BuildingKit.Ctx, p: Vector3) -> void:
	BuildingKit._crate(c, p, 0.5, c.rng.randf_range(-0.5, 0.5))


## Camp fire: a ring of stones, a tipi of burning logs, a cooking tripod,
## log benches around it.
static func _campfire(c: BuildingKit.Ctx, w: float, d: float, stage: int) -> void:
	var b := c.b
	var cx := w * 0.5
	var cz := d * 0.5
	if stage == 0:
		BuildingKit._stakes(c, 0.5, 0.5, w - 1.0, d - 1.0)
		return
	b.cylinder("plain", Vector3(cx, -0.05, cz), 0.62, 0.62, 0.07, 10, Color(0.16, 0.12, 0.1), true, true)
	for i in 11:
		var a := TAU * float(i) / 11.0 + c.rng.randf_range(-0.1, 0.1)
		var p := Vector3(cx + cos(a) * 0.68, 0.1, cz + sin(a) * 0.68)
		b.obox("stone", p, Vector3(0.26, 0.22, 0.2) * c.rng.randf_range(0.85, 1.15), c.stone.darkened(c.rng.randf() * 0.2), -a)
	if stage == 1:
		BuildingKit._logs(c, Vector3(cx + 1.1, 0, cz + 1.2), 4, 1.0)
		return
	# Log benches around the fire (three sides, the front stays open).
	for k in 3:
		var a := PI * 0.5 + PI * 0.5 * float(k) + PI * 0.5
		var dir := Vector3(cos(a), 0, sin(a))
		var tang := Vector3(-dir.z, 0, dir.x)
		var m := Vector3(cx, 0, cz) + dir * 1.45
		_log(c, m - tang * 0.6, m + tang * 0.6, 0.16, WOOD.darkened(c.rng.randf() * 0.15))
	# Tipi of logs.
	for i in 6:
		var a := TAU * float(i) / 6.0 + 0.3
		var foot := Vector3(cx + cos(a) * 0.42, 0.05, cz + sin(a) * 0.42)
		b.beam("planks", foot, Vector3(cx, 0.75, cz), 0.09, Color(0.32, 0.22, 0.14) if stage >= 3 else WOOD)
	if stage < 3:
		BuildingKit._logs(c, Vector3(cx + 1.3, 0, cz - 1.3), 6, 1.0)
		return
	b.blob("ember", Vector3(cx, 0.12, cz), Vector3(0.36, 0.12, 0.36), Color.WHITE, c.rng, 0.2)
	for i in 4:
		var a := TAU * float(i) / 4.0 + 0.7
		b.blob("ember", Vector3(cx + cos(a) * 0.1, 0.42, cz + sin(a) * 0.1), Vector3(0.1, 0.32, 0.1), Color.WHITE)
	b.blob("ember", Vector3(cx, 0.55, cz), Vector3(0.12, 0.42, 0.12), Color.WHITE)
	c.glow(Vector3(cx, 0.6, cz))
	c.smoke.append(c.b.xform * Vector3(cx, 1.3, cz))
	# Cooking tripod with a pot.
	var top := Vector3(cx, 1.75, cz)
	for i in 3:
		var a := TAU * float(i) / 3.0 + 0.5
		b.beam("timber", Vector3(cx + cos(a) * 0.95, 0.0, cz + sin(a) * 0.95), top, 0.06, c.timber)
	c.d.beam("metal", top, top - Vector3(0, 0.75, 0), 0.02, Color(0.2, 0.2, 0.2))
	b.cylinder("metal", Vector3(cx, 0.68, cz), 0.2, 0.24, 0.32, 10, Color(0.15, 0.15, 0.15), true, true)
	c.top(1.9)
	BuildingKit._woodpile(c, Vector3(w - 0.5, 0, 0.7), PI * 0.5)
	BuildingKit._barrel(c, Vector3(0.5, 0, 0.5), 0.7)


# =============================================================================
# Stage 5: clay, bricks, iron, smithy
# =============================================================================

## Clay pit: a cut clay face with spoil heaps, a puddle in the dig, planks
## to wheel over, and a drying shed with rows of green bricks.
static func _clay_pit(c: BuildingKit.Ctx, w: float, d: float, stage: int) -> void:
	var b := c.b
	if stage == 0:
		BuildingKit._stakes(c, 0.3, 0.3, w - 0.6, d - 0.6)
		return
	# The dig: a dark wet floor and the stepped face at the back.
	b.box("plain", Vector3(0.4, -0.1, 0.4), Vector3(w - 0.4, 0.04, d * 0.62), CLAY.darkened(0.35), 0.8)
	var steps := 1 if stage == 1 else 3
	for i in steps:
		var z := 0.3 + float(i) * 0.65
		var h := 1.9 - float(i) * 0.6
		b.box("plain", Vector3(0.3, -0.3, z), Vector3(w - 0.3, h, z + 0.7), CLAY.darkened(0.06 * float(i)), 0.75)
		b.box("plain", Vector3(0.3, h - 0.12, z), Vector3(w - 0.3, h + 0.04, z + 0.72), Color(0.36, 0.42, 0.2))
	_heap(c, Vector3(w - 0.9, 0, d * 0.5), 0.8, 0.6, CLAY, 3)
	if stage == 1:
		BuildingKit._logs(c, Vector3(1.2, 0, d - 0.7), 4, 1.6)
		return
	b.box("pool", Vector3(1.0, 0.05, d * 0.42), Vector3(2.6, 0.06, d * 0.58), Color(0.32, 0.28, 0.2))
	b.box("planks", Vector3(2.9, 0.04, 1.6), Vector3(3.3, 0.12, d * 0.6), Color(0.55, 0.42, 0.27))
	# Drying shed at the front with racks of green bricks.
	var sx := 0.4
	var sz := d - 2.0
	var sw := w * 0.55
	if stage == 2:
		for p in [Vector3(sx, 0, sz), Vector3(sx + sw, 0, sz), Vector3(sx, 0, sz + 1.5), Vector3(sx + sw, 0, sz + 1.5)]:
			b.box("timber", p + Vector3(-0.08, 0, -0.08), p + Vector3(0.08, 2.2, 0.08), c.timber)
		BuildingKit._logs(c, Vector3(w - 1.2, 0, d - 0.6), 4, 1.6)
		return
	_shed(c, sx, sz, sw, 1.5, 2.4, 2.0, "roof", c.roof)
	for r in 2:
		var z := sz + 0.35 + float(r) * 0.8
		b.box("planks", Vector3(sx + 0.3, 0.55, z - 0.2), Vector3(sx + sw - 0.3, 0.6, z + 0.2), Color(0.55, 0.42, 0.27))
		b.box("planks", Vector3(sx + 0.3, 1.25, z - 0.2), Vector3(sx + sw - 0.3, 1.3, z + 0.2), Color(0.55, 0.42, 0.27))
		for lv in [0.6, 1.3]:
			var n := int((sw - 0.8) / 0.26)
			for i in n:
				var x := sx + 0.45 + float(i) * 0.26
				c.d.box("plain", Vector3(x - 0.09, float(lv), z - 0.13), Vector3(x + 0.09, float(lv) + 0.08, z + 0.13), CLAY.lightened(0.18))
	BuildingKit._lantern_box(c, Vector3(sx + sw * 0.5, 1.75, sz + 1.6))
	c.light(Vector3(sx + sw * 0.5, 1.5, sz + 2.2))
	# Wheelbarrow, spades and lumps of clay.
	BuildingKit._cart(c, Vector3(w - 1.1, 0, d - 0.8), -0.6)
	c.d.beam("timber", Vector3(w - 0.5, 0, d - 1.6), Vector3(w - 0.35, 1.2, d - 1.75), 0.04, WOOD)
	c.d.box("metal", Vector3(w - 0.58, -0.05, d - 1.65), Vector3(w - 0.42, 0.2, d - 1.55), Color(0.4, 0.4, 0.42))
	for i in 3:
		c.d.blob("plain", Vector3(w - 1.8 + float(i) * 0.3, 0.1, d - 0.4), Vector3(0.16, 0.12, 0.14), CLAY, c.rng, 0.2)


## Brickworks: a brick bottle kiln with a glowing stoke hole and smoke, a
## long open drying shed and stacks of fired bricks in the yard.
static func _brickworks(c: BuildingKit.Ctx, w: float, d: float, stage: int) -> void:
	var b := c.b
	var brick: Color = [KitParts.BRICKS[0], KitParts.BRICKS[1], KitParts.BRICKS[4]][c.rng.randi_range(0, 2)]
	var kx := w * 0.68
	var kz := d * 0.36
	if stage == 0:
		BuildingKit._stakes(c, 0.4, 0.4, w - 0.8, d - 0.8)
		return
	b.cylinder("stone", Vector3(kx, -0.4, kz), 1.7, 1.7, 0.7, 14, c.stone, true, false)
	_heap(c, Vector3(1.1, 0, 1.0), 0.8, 0.55, CLAY, 3)
	if stage == 1:
		_brick_stack(c, Vector3(1.0, 0, d - 0.8), brick, 3)
		_brick_stack(c, Vector3(2.2, 0, d - 0.8), brick, 2, 0.2)
		BuildingKit._logs(c, Vector3(w - 1.0, 0, d - 0.6), 5, 1.6)
		return
	var full := stage >= 3
	var kh := 4.4 if full else 2.2
	b.cylinder("brick", Vector3(kx, 0.3, kz), 1.55, 1.55 - 0.5 * (kh / 4.4), kh, 14, brick, not full, true)
	if not full:
		for i in 6:
			var a := TAU * float(i) / 6.0
			b.cylinder("planks", Vector3(kx + cos(a) * 2.0, -0.2, kz + sin(a) * 2.0), 0.05, 0.045, 3.4, 5, Color(0.66, 0.54, 0.38), false)
		b.cylinder("planks", Vector3(kx, 2.4, kz), 2.1, 2.1, 0.08, 12, Color(0.7, 0.58, 0.4), true, true)
		_brick_stack(c, Vector3(1.0, 0, d - 0.8), brick, 4)
		BuildingKit._frame_only(c, 0.35, 1.0, w * 0.4, d - 2.2, 1, false, deg_to_rad(35.0))
		return
	# Bottle neck, bands and the stoke hole.
	b.cylinder("brick", Vector3(kx, 4.7, kz), 1.05, 0.5, 2.0, 14, brick.darkened(0.05), false, true)
	b.cylinder("brick", Vector3(kx, 6.7, kz), 0.56, 0.56, 0.3, 12, brick.darkened(0.15), false, true)
	b.cylinder("plain", Vector3(kx, 6.98, kz), 0.42, 0.42, 0.02, 10, DARK, true, false)
	for y in [1.5, 3.0, 4.2]:
		var yf: float = y
		var rr := 1.55 - 0.5 * ((yf - 0.3) / 4.4)
		b.cylinder("iron", Vector3(kx, yf, kz), rr + 0.04, rr + 0.04, 0.12, 14, KitParts.IRON, false, true)
	c.push(Vector3(kx, 0, kz + 1.5))
	b.box("brick", Vector3(-0.6, 0.3, -0.1), Vector3(0.6, 1.4, 0.35), brick.darkened(0.08))
	b.quad("plain", Vector3(-0.32, 1.05, 0.36), Vector3(0.32, 1.05, 0.36), Vector3(0.32, 0.35, 0.36), Vector3(-0.32, 0.35, 0.36), DARK)
	b.box("ember", Vector3(-0.25, 0.36, 0.2), Vector3(0.25, 0.6, 0.34), Color.WHITE)
	c.glow(Vector3(0, 0.8, 0.6))
	c.pop()
	c.smoke.append(c.b.xform * Vector3(kx, 7.3, kz))
	c.top(7.0)
	# Drying shed along the left side.
	var sw := w * 0.4
	_shed(c, 0.3, 0.8, sw, d - 2.4, 2.6, 2.1, "roof", c.roof)
	for i in 3:
		var z := 1.3 + float(i) * 0.75
		b.box("planks", Vector3(0.55, 0.0, z - 0.25), Vector3(0.3 + sw - 0.25, 0.08, z + 0.25), Color(0.55, 0.42, 0.27))
		b.box("plain", Vector3(0.6, 0.08, z - 0.2), Vector3(0.3 + sw - 0.3, 0.75 + 0.15 * float(i % 2), z + 0.2), CLAY.lightened(0.15), 0.85)
	# Fired bricks stacked in the yard.
	for i in 3:
		_brick_stack(c, Vector3(w * 0.5 + float(i) * 1.05, 0, d - 0.65), brick.lerp(KitParts.pick(c, KitParts.BRICKS), 0.3), c.rng.randi_range(3, 6),
				c.rng.randf_range(-0.15, 0.15))
	BuildingKit._cart(c, Vector3(1.2, 0, d - 0.6), 0.2)
	c.light(Vector3(kx, 1.6, kz + 2.4))
	BuildingKit._lantern_box(c, Vector3(0.45, 1.8, d - 1.55))


## Iron mine: a timber-framed adit in a rock outcrop, a track bringing ore
## tubs out to a heap, a sorting shed and lanterns at the portal.
static func _iron_mine(c: BuildingKit.Ctx, w: float, d: float, stage: int) -> void:
	var b := c.b
	if stage == 0:
		BuildingKit._stakes(c, 0.3, 0.3, w - 0.6, d - 0.6)
		return
	# Rock outcrop along the back.
	var px := w * 0.4
	var rock := ROCK.darkened(0.12)
	BuildingKit._hexa(c, "plain", [Vector3(0.1, -0.4, 0.1), Vector3(w - 0.1, -0.4, 0.1), Vector3(w - 0.1, -0.4, 1.75), Vector3(0.1, -0.4, 1.75),
		Vector3(0.3, 3.1, 0.2), Vector3(w - 0.3, 2.7, 0.2), Vector3(w - 0.35, 2.3, 1.55), Vector3(0.35, 2.5, 1.6)], rock)
	BuildingKit._hexa(c, "plain", [Vector3(0.3, 3.0, 0.2), Vector3(w - 0.3, 2.6, 0.2), Vector3(w - 0.35, 2.25, 1.55), Vector3(0.35, 2.45, 1.6),
		Vector3(0.4, 3.12, 0.25), Vector3(w - 0.4, 2.72, 0.25), Vector3(w - 0.45, 2.36, 1.5), Vector3(0.45, 2.56, 1.55)], Color(0.32, 0.4, 0.18))
	for i in 7:
		var x := 0.4 + (w - 0.8) * float(i) / 6.0
		var hh := c.rng.randf_range(0.35, 0.7)
		b.blob("plain", Vector3(x, 2.6 + hh * 0.3, c.rng.randf_range(0.4, 1.2)), Vector3(0.55, hh, 0.5), rock.darkened(c.rng.randf() * 0.2), c.rng, 0.35)
	for i in 3:
		b.blob("plain", Vector3(c.rng.randf_range(0.6, w - 0.6), 3.0, c.rng.randf_range(0.3, 1.0)), Vector3(0.45, 0.4, 0.45), BuildingKit.LEAF.lerp(Color(0.3, 0.45, 0.15), c.rng.randf()), c.rng, 0.2)
	# Boulders breaking the outline of the outcrop.
	for i in 9:
		var x := 0.25 + (w - 0.5) * float(i) / 8.0
		if absf(x - px) < 1.0:
			continue
		var y := c.rng.randf_range(0.3, 2.0)
		b.blob("plain", Vector3(x, y, 1.55 - y * 0.08), Vector3(0.5, 0.42, 0.4) * c.rng.randf_range(0.8, 1.3), rock.lerp(ORE, c.rng.randf() * 0.3).darkened(c.rng.randf() * 0.2), c.rng, 0.35)
	for side in 2:
		var x := 0.15 if side == 0 else w - 0.15
		b.blob("plain", Vector3(x, 1.4, 0.9), Vector3(0.4, 1.4, 0.8), rock.darkened(0.1), c.rng, 0.3)
	for i in 4:
		b.blob("plain", Vector3(c.rng.randf_range(0.4, w - 0.4), 0.2, c.rng.randf_range(1.6, 2.1)), Vector3(0.38, 0.3, 0.34), rock.darkened(0.08), c.rng, 0.35)
	# The dark adit.
	b.quad("plain", Vector3(px - 0.75, 2.05, 1.62), Vector3(px + 0.75, 2.05, 1.62), Vector3(px + 0.75, 0.0, 1.62), Vector3(px - 0.75, 0.0, 1.62), DARK)
	if stage == 1:
		BuildingKit._logs(c, Vector3(w - 1.2, 0, d - 0.8), 6, 1.8)
		BuildingKit._stone_pile(c, Vector3(1.0, 0, d - 0.8), 4)
		return
	# Timber portal set into the rock.
	var tc := Color(0.4, 0.29, 0.18)
	for s in [-1.0, 1.0]:
		var sf: float = s
		b.box("timber", Vector3(px + sf * 0.85 - 0.12, 0, 1.55), Vector3(px + sf * 0.85 + 0.12, 2.3, 1.85), tc)
		b.beam("timber", Vector3(px + sf * 0.85, 1.6, 1.9), Vector3(px + sf * 0.4, 2.15, 1.9), 0.1, tc)
	b.box("timber", Vector3(px - 1.15, 2.2, 1.5), Vector3(px + 1.15, 2.45, 1.92), tc)
	b.box("planks", Vector3(px - 1.3, 2.45, 1.3), Vector3(px + 1.3, 2.55, 2.2), WOOD)
	_track(c, Vector3(px, 0, 1.4), Vector3(px, 0, d - 0.3))
	if stage == 2:
		BuildingKit._logs(c, Vector3(w - 1.2, 0, d - 0.8), 3, 1.8)
		return
	# Ore tubs, the ore heap and a sorting shed with a roof.
	_tub(c, Vector3(px, 0, 2.6), 0.0, ORE)
	_tub(c, Vector3(px, 0, d - 1.4), 0.0, ORE.darkened(0.1))
	_heap(c, Vector3(w - 1.2, 0, d - 1.5), 0.9, 0.7, ORE, 4)
	b.box("planks", Vector3(px + 0.6, 0, d - 1.5), Vector3(w - 2.0, 0.5, d - 1.2), WOOD)
	_shed(c, 0.3, 2.2, px - 1.1, 2.0, 2.4, 2.0, "roof", c.roof)
	b.box("planks", Vector3(0.45, 0.0, 2.4), Vector3(px - 1.0, 0.9, 2.8), WOOD.darkened(0.1))
	for i in 3:
		c.d.blob("plain", Vector3(0.7 + float(i) * 0.4, 0.95, 2.6), Vector3(0.16, 0.12, 0.15), ORE, c.rng, 0.25)
	BuildingKit._lantern_box(c, Vector3(px - 0.85, 1.75, 1.95))
	BuildingKit._lantern_box(c, Vector3(px + 0.85, 1.75, 1.95))
	c.light(Vector3(px, 1.2, 2.6))
	c.d.beam("timber", Vector3(w - 0.5, 0, d - 0.4), Vector3(w - 0.35, 1.3, d - 0.55), 0.04, WOOD)
	c.top(3.6)


## Smithy: a stone forge house with a big brick chimney, the forge glowing
## through the open front, an anvil under a lean-to, quench trough and
## grinding wheel; a horseshoe sign.
static func _smithy(c: BuildingKit.Ctx, w: float, d: float, stage: int) -> void:
	var b := c.b
	var x0 := 0.3
	var z0 := 0.35
	var bw := w - 0.6
	var bd := d - 1.55
	if not _frame_stage(c, x0, z0, bw, bd, w, d, 1, true, stage):
		return
	BuildingKit._plinth(c, x0, z0, bw, bd, 0.25)
	var h := 2.9
	# Stone back and sides, an open front between timber posts.
	b.box("stone", Vector3(x0, 0.25, z0), Vector3(x0 + bw, h, z0 + 0.4), c.stone)
	b.box("stone", Vector3(x0, 0.25, z0), Vector3(x0 + 0.4, h, z0 + bd), c.stone)
	b.box("stone", Vector3(x0 + bw - 0.4, 0.25, z0), Vector3(x0 + bw, h, z0 + bd), c.stone)
	c.push(Vector3(x0 + bw, 0, z0 + bd), PI * 0.5)
	BuildingKit._window(c, bd * 0.5, 1.2, 0.5, 0.6, false, false, true)
	c.pop()
	for x in [x0 + 0.2, x0 + bw - 0.2]:
		b.box("timber", Vector3(float(x) - 0.12, 0.25, z0 + bd - 0.25), Vector3(float(x) + 0.12, h, z0 + bd), c.timber)
	b.box("timber", Vector3(x0, h - 0.25, z0 + bd - 0.28), Vector3(x0 + bw, h, z0 + bd + 0.02), c.timber)
	b.box("plain", Vector3(x0 + 0.4, 0.25, z0 + 0.4), Vector3(x0 + bw - 0.4, h - 0.25, z0 + 0.42), Color(0.12, 0.1, 0.09))
	_gable(c, "roof", x0, z0, bw, bd, h, deg_to_rad(38.0), true, c.roof, "stone", c.stone)
	# Forge hearth, hood and the big chimney through the roof.
	var fx := x0 + 0.5
	b.box("stone", Vector3(fx, 0.25, z0 + 0.4), Vector3(fx + 1.1, 1.0, z0 + 1.4), c.stone.darkened(0.12))
	b.box("ember", Vector3(fx + 0.15, 1.0, z0 + 0.55), Vector3(fx + 0.95, 1.07, z0 + 1.25), Color.WHITE)
	b.box("brick", Vector3(fx + 0.1, 1.6, z0 + 0.4), Vector3(fx + 1.0, 2.2, z0 + 1.3), KitParts.BRICKS[0])
	KitParts.chimney(c, Vector3(fx + 0.55, 2.2, z0 + 0.75), 0.8, 0.75, 3.6, KitParts.BRICKS[0], true, 1)
	c.glow(Vector3(fx + 0.55, 1.4, z0 + 1.6))
	# Bellows.
	b.box("planks", Vector3(fx + 1.15, 0.6, z0 + 0.5), Vector3(fx + 1.7, 0.85, z0 + 1.2), Color(0.4, 0.26, 0.16))
	# Anvil on its block out front, quench trough, grinding wheel.
	var ax := x0 + bw * 0.62
	var az := d - 0.75
	b.cylinder("planks", Vector3(ax, 0, az), 0.24, 0.26, 0.45, 8, WOOD)
	b.box("metal", Vector3(ax - 0.25, 0.45, az - 0.1), Vector3(ax + 0.22, 0.68, az + 0.1), Color(0.2, 0.2, 0.22))
	b.box("metal", Vector3(ax + 0.22, 0.56, az - 0.06), Vector3(ax + 0.4, 0.66, az + 0.06), Color(0.2, 0.2, 0.22))
	b.box("planks", Vector3(x0 + 0.3, 0, d - 0.85), Vector3(x0 + 1.4, 0.55, d - 0.4), WOOD.darkened(0.1))
	b.box("pool", Vector3(x0 + 0.38, 0.5, d - 0.78), Vector3(x0 + 1.32, 0.52, d - 0.47), Color(0.18, 0.2, 0.2))
	_cyl(c.d, "stone", Vector3(w - 0.55, 0.6, d - 0.7), Vector3(w - 0.4, 0.6, d - 0.7), 0.35, 0.35, 10, c.stone.lightened(0.1))
	c.d.box("timber", Vector3(w - 0.62, 0, d - 0.75), Vector3(w - 0.56, 0.6, d - 0.65), c.timber)
	c.d.box("timber", Vector3(w - 0.39, 0, d - 0.75), Vector3(w - 0.33, 0.6, d - 0.65), c.timber)
	# Horseshoe sign.
	c.push(Vector3(x0 + 0.2, 0, z0 + bd))
	BuildingKit._sign(c, Vector3(0.0, 2.6, 0.0), Color(0.3, 0.2, 0.12), Color(0.55, 0.55, 0.58))
	c.pop()
	c.light(Vector3(x0 + bw * 0.5, 1.6, z0 + bd + 0.8))
	BuildingKit._barrel(c, Vector3(w - 0.4, 0, 0.45), 0.7)


# =============================================================================
# Stage 6: sand, glass, sheep, cloth
# =============================================================================

## Sand pit: pale sand heaps, a wooden sieve frame, a chute feeding carts,
## a small slate-roofed shed.
static func _sand_pit(c: BuildingKit.Ctx, w: float, d: float, stage: int) -> void:
	var b := c.b
	if stage == 0:
		BuildingKit._stakes(c, 0.3, 0.3, w - 0.6, d - 0.6)
		return
	b.box("plain", Vector3(0.3, -0.1, 0.3), Vector3(w - 0.3, 0.05, d * 0.7), SAND.darkened(0.1), 0.85)
	# A sandy bank along the back with grass on top.
	b.box("plain", Vector3(0.3, -0.3, 0.3), Vector3(w - 0.3, 1.6, 1.0), SAND.darkened(0.04), 0.8)
	b.box("plain", Vector3(0.3, 1.55, 0.3), Vector3(w - 0.3, 1.66, 1.0), Color(0.38, 0.44, 0.2))
	_heap(c, Vector3(1.4, 0, 2.0), 1.0, 0.9, SAND, 3)
	if stage == 1:
		BuildingKit._logs(c, Vector3(w - 1.2, 0, d - 0.8), 4, 1.6)
		return
	_heap(c, Vector3(w - 1.4, 0, 2.2), 0.9, 0.75, SAND.lightened(0.05), 3)
	# Sieve: an inclined frame on legs with a dark mesh.
	var sx := w * 0.45
	var sz := 2.6
	for s in [-0.55, 0.55]:
		var sf: float = s
		b.beam("timber", Vector3(sx + sf, 0, sz - 0.4), Vector3(sx + sf, 1.6, sz - 0.6), 0.08, WOOD)
		b.beam("timber", Vector3(sx + sf, 0, sz + 0.5), Vector3(sx + sf, 0.9, sz + 0.3), 0.08, WOOD)
	b.quad_uv("plain", Vector3(sx - 0.55, 1.55, sz - 0.55), Vector3(sx + 0.55, 1.55, sz - 0.55), Vector3(sx + 0.55, 0.85, sz + 0.35), Vector3(sx - 0.55, 0.85, sz + 0.35),
			Vector2.ZERO, Vector2(1, 0), Vector2(1, 1), Vector2(0, 1), Color(0.25, 0.22, 0.18), Vector3(0, 1, 0.6))
	b.box("timber", Vector3(sx - 0.6, 0.82, sz + 0.3), Vector3(sx + 0.6, 0.92, sz + 0.4), WOOD)
	_heap(c, Vector3(sx, 0, sz + 0.75), 0.55, 0.35, SAND.lightened(0.12), 2)
	if stage == 2:
		BuildingKit._frame_only(c, 0.4, d - 2.0, 2.2, 1.5, 1, true, deg_to_rad(38.0))
		return
	# Shed, carts and tools.
	b.box("planks", Vector3(0.4, 0.0, d - 2.0), Vector3(2.6, 2.1, d - 0.5), Color(0.5, 0.36, 0.22), 0.8)
	c.push(Vector3(0.4, 0, d - 0.5))
	BuildingKit._door(c, 0.7, 0.0, 0.8, 1.8)
	BuildingKit._window(c, 1.65, 1.0, 0.45, 0.5, false, false)
	c.pop()
	_gable(c, "slate", 0.4, d - 2.0, 2.2, 1.5, 2.1, deg_to_rad(36.0), true, KitParts.SLATE, "planks", Color(0.5, 0.36, 0.22))
	BuildingKit._cart(c, Vector3(w - 1.3, 0, d - 1.0), 0.4)
	c.d.blob("plain", Vector3(w - 1.3, 0.75, d - 1.0), Vector3(0.45, 0.2, 0.3), SAND, c.rng, 0.2)
	c.d.beam("timber", Vector3(w - 0.4, 0, d - 0.5), Vector3(w - 0.3, 1.2, d - 0.65), 0.04, WOOD)
	BuildingKit._lantern_box(c, Vector3(2.75, 1.7, d - 0.45))


## Glassworks: a tall brick glass cone with a glowing furnace mouth and
## smoke from its top, a brick workshop hall in front with crates of glass.
static func _glassworks(c: BuildingKit.Ctx, w: float, d: float, stage: int) -> void:
	var b := c.b
	var brick := KitParts.pick(c, KitParts.BRICKS)
	var cx := w * 0.5
	var cz := 2.1
	var r0 := 1.85
	if stage == 0:
		BuildingKit._stakes(c, 0.3, 0.3, w - 0.6, d - 0.6)
		return
	b.cylinder("stone", Vector3(cx, -0.4, cz), r0 + 0.15, r0 + 0.15, 0.7, 16, c.stone, true, false)
	if stage == 1:
		_brick_stack(c, Vector3(1.0, 0, d - 0.7), brick, 4)
		_brick_stack(c, Vector3(2.2, 0, d - 0.7), brick, 3, 0.2)
		_heap(c, Vector3(w - 1.0, 0, d - 1.0), 0.7, 0.5, SAND, 2)
		return
	var full := stage >= 3
	var ch := 7.6 if full else 3.6
	var r1 := r0 - (r0 - 0.62) * (ch / 7.6)
	b.cylinder("brick", Vector3(cx, 0.3, cz), r0, r1, ch, 16, brick, not full, true)
	if not full:
		for i in 8:
			var a := TAU * float(i) / 8.0
			b.cylinder("planks", Vector3(cx + cos(a) * (r0 + 0.4), -0.2, cz + sin(a) * (r0 + 0.4)), 0.05, 0.045, 4.6, 5, Color(0.66, 0.54, 0.38), false)
		for y in [1.4, 2.8, 4.0]:
			b.cylinder("planks", Vector3(cx, float(y), cz), r0 + 0.45, r0 + 0.45, 0.07, 12, Color(0.7, 0.58, 0.4), false, true)
		_heap(c, Vector3(w - 1.0, 0, d - 1.0), 0.7, 0.5, SAND, 2)
		return
	b.cylinder("brick", Vector3(cx, 7.9, cz), 0.66, 0.66, 0.35, 12, brick.darkened(0.15), false, true)
	b.cylinder("plain", Vector3(cx, 8.22, cz), 0.5, 0.5, 0.02, 10, DARK, true, false)
	for y in [2.2, 4.4, 6.2]:
		var yf: float = y
		var rr := r0 - (r0 - 0.62) * ((yf - 0.3) / 7.6)
		b.cylinder("iron", Vector3(cx, yf, cz), rr + 0.04, rr + 0.04, 0.12, 16, KitParts.IRON, false, true)
	c.smoke.append(c.b.xform * Vector3(cx, 8.6, cz))
	c.smoke.append(c.b.xform * Vector3(cx + 0.2, 9.4, cz))
	c.top(8.3)
	# Workshop hall in front of the cone, its gable to the street.
	var hx := 0.35
	var hz := cz + 0.9
	var hw := w - 0.7
	var hd := d - hz - 0.8
	var hh := 3.6
	b.box("brick", Vector3(hx, -0.4, hz), Vector3(hx + hw, 0.4, hz + hd), brick.darkened(0.1))
	KitParts.facade_box(c, "f_factory", hx, hz, hw, hd, 0.4, hh, 1.5, brick, 11)
	_gable(c, "slate", hx, hz, hw, hd, hh, deg_to_rad(32.0), true, KitParts.SLATE, "brick", brick)
	c.push(Vector3(hx, 0, hz + hd))
	b.box("brick", Vector3(-0.02, 0.4, -0.02), Vector3(hw + 0.02, hh, 0.0), brick)
	b.box("planks", Vector3(hw * 0.5 - 0.75, 0.4, 0.0), Vector3(hw * 0.5 + 0.75, 2.6, 0.06), Color(0.3, 0.38, 0.32))
	b.box("ashlar", Vector3(hw * 0.5 - 0.95, 2.6, -0.02), Vector3(hw * 0.5 + 0.95, 2.85, 0.1), KitParts.LIGHT_STONE)
	b.box("ember", Vector3(hw * 0.5 - 0.6, 1.2, 0.07), Vector3(hw * 0.5 - 0.1, 2.3, 0.08), Color.WHITE)
	for k in [0.18, 0.82]:
		BuildingKit._window(c, hw * float(k), 1.2, 0.7, 1.3, false, false, true)
	c.light(Vector3(hw * 0.5, 2.0, 1.0))
	c.glow(Vector3(hw * 0.5 - 0.35, 1.7, 0.4))
	c.pop()
	# Crates of glass and sand sacks.
	for i in 2:
		var p := Vector3(0.6 + float(i) * 0.7, 0, d - 0.4)
		BuildingKit._crate(c, p, 0.5, c.rng.randf_range(-0.2, 0.2))
		c.d.box("glass", p + Vector3(-0.2, 0.5, -0.15), p + Vector3(0.2, 0.62, 0.15), Color.WHITE)
	BuildingKit._sack(c, Vector3(w - 0.6, 0, d - 0.35))
	BuildingKit._sack(c, Vector3(w - 1.0, 0, d - 0.3))
	KitParts.street_lamp(c, Vector3(w - 0.3, 0, d - 0.25))


## Sheep farm: a stone farmhouse with a slate roof, a dry-stone wall around
## the pasture, sheep grazing, a hay rack and a water trough.
static func _sheep_farm(c: BuildingKit.Ctx, w: float, d: float, stage: int) -> void:
	var b := c.b
	if stage == 0:
		BuildingKit._stakes(c, 0.3, 0.3, w - 0.6, d - 0.6)
		return
	# Dry-stone wall (gap at the front).
	var m := 0.25
	var wc := c.stone.darkened(0.08)
	var hw := 0.4 if stage == 1 else 0.85
	for seg in [[Vector2(m, m), Vector2(w - m, m)], [Vector2(w - m, m), Vector2(w - m, d - m)], [Vector2(m, d - m), Vector2(w * 0.5 - 0.7, d - m)],
			[Vector2(w * 0.5 + 0.7, d - m), Vector2(w - m, d - m)]]:
		var a: Vector2 = seg[0]
		var e: Vector2 = seg[1]
		b.box("stone", Vector3(minf(a.x, e.x) - 0.17, -0.3, minf(a.y, e.y) - 0.17), Vector3(maxf(a.x, e.x) + 0.17, hw, maxf(a.y, e.y) + 0.17), wc, 0.85)
		if stage >= 2:
			b.box("stone", Vector3(minf(a.x, e.x) - 0.2, hw, minf(a.y, e.y) - 0.2), Vector3(maxf(a.x, e.x) + 0.2, hw + 0.1, maxf(a.y, e.y) + 0.2), wc.lightened(0.08))
	# Farmhouse along the left side.
	var fx := m + 0.15
	var fz := m + 0.15
	var fw := 3.2
	var fd := d * 0.55
	if not _frame_stage(c, fx, fz, fw, fd, w, d, 1, false, stage):
		return
	BuildingKit._plinth(c, fx, fz, fw, fd, 0.3)
	b.box("stone", Vector3(fx, 0.3, fz), Vector3(fx + fw, 2.8, fz + fd), c.stone, 0.85)
	c.push(Vector3(fx + fw, 0, fz + fd), PI * 0.5)
	BuildingKit._door(c, fd * 0.35, 0.3, 0.9, 2.0, true)
	BuildingKit._window(c, fd * 0.72, 1.2, 0.6, 0.75, true, true, true)
	c.pop()
	c.push(Vector3(fx, 0, fz + fd))
	BuildingKit._window(c, fw * 0.5, 1.2, 0.6, 0.75, true, false, true)
	c.pop()
	_gable(c, "slate", fx, fz, fw, fd, 2.8, deg_to_rad(42.0), false, KitParts.SLATE, "stone", c.stone)
	KitParts.chimney(c, Vector3(fx + fw * 0.5, 4.0, fz + 0.5), 0.5, 0.5, 1.1, c.stone.darkened(0.1), true, 1)
	# Hay rack and trough in the pasture.
	var hx := w * 0.6
	b.box("timber", Vector3(hx - 0.8, 0, 1.0), Vector3(hx + 0.8, 0.12, 1.5), c.timber)
	for x in [hx - 0.75, hx + 0.75]:
		b.box("timber", Vector3(float(x) - 0.05, 0, 1.2), Vector3(float(x) + 0.05, 1.2, 1.3), c.timber)
	b.box("thatch", Vector3(hx - 0.75, 0.5, 1.05), Vector3(hx + 0.75, 1.15, 1.45), BuildingKit.STRAW)
	b.box("planks", Vector3(w - 1.5, 0, d * 0.55), Vector3(w - 0.6, 0.4, d * 0.55 + 0.4), WOOD)
	b.box("pool", Vector3(w - 1.45, 0.36, d * 0.55 + 0.05), Vector3(w - 0.65, 0.37, d * 0.55 + 0.35), Color(0.2, 0.3, 0.32))
	BuildingKit._haystack(c, Vector3(w - 1.1, 0, 1.2), 0.9)
	# Sheep.
	var n := c.rng.randi_range(6, 9)
	for i in n:
		var p := Vector3(c.rng.randf_range(fx + fw + 0.6, w - 0.7), 0, c.rng.randf_range(1.9, d - 0.8))
		_sheep(c, p, c.rng.randf() * TAU)
	c.light(Vector3(fx + fw + 0.6, 1.5, fz + fd * 0.35))


static func _sheep(c: BuildingKit.Ctx, p: Vector3, rot: float) -> void:
	c.push(p, rot)
	var wool := Color(0.93, 0.9, 0.82).darkened(c.rng.randf() * 0.15)
	var b := c.b
	b.blob("cloth", Vector3(0, 0.5, 0), Vector3(0.3, 0.24, 0.42), wool, c.rng, 0.12)
	var face := Color(0.15, 0.13, 0.12) if c.rng.randf() < 0.7 else Color(0.85, 0.8, 0.72)
	b.blob("plain", Vector3(0, 0.62, 0.42), Vector3(0.1, 0.11, 0.15), face)
	c.d.blob("plain", Vector3(0.1, 0.68, 0.36), Vector3(0.07, 0.03, 0.04), face)
	c.d.blob("plain", Vector3(-0.1, 0.68, 0.36), Vector3(0.07, 0.03, 0.04), face)
	for x in [-0.14, 0.14]:
		for z in [-0.25, 0.25]:
			c.d.box("plain", Vector3(float(x) - 0.035, 0, float(z) - 0.035), Vector3(float(x) + 0.035, 0.33, float(z) + 0.035), Color(0.15, 0.13, 0.12))
	c.pop()


## Weaver: a narrow brick workshop with its gable to the street and long
## rows of windows for the looms, cloth drying on a tenter frame outside.
static func _weaver(c: BuildingKit.Ctx, w: float, d: float, stage: int) -> void:
	var b := c.b
	var brick := KitParts.pick(c, KitParts.BRICKS)
	var x0 := 0.2
	var z0 := 0.3
	var bw := w - 0.4
	var bd := d - 2.0
	var top := 3.2 + 3.2 * 2.0
	if not KitParts.site(c, x0, z0, bw, bd, top, stage, "masonry", Vector2(w, d)):
		return
	b.box("stone", Vector3(x0, -0.5, z0), Vector3(x0 + bw, 3.2, z0 + bd), c.stone, 0.85)
	KitParts.facade_box(c, "f_brick", x0, z0, bw, bd, 3.2, top, 1.25, brick)
	KitParts.sills_box(c, "f_brick", x0, z0, bw, bd, 3.2, top, 1.25, KitParts.LIGHT_STONE, false, 3)
	KitParts.band(c, "ashlar", x0, z0, bw, bd, 3.1, 0.18, 0.06, KitParts.LIGHT_STONE)
	c.push(Vector3(x0, 0, z0 + bd))
	BuildingKit._door(c, bw * 0.5, 0.0, 1.0, 2.2, true)
	BuildingKit._window(c, bw * 0.17, 1.1, 0.5, 1.2, false, false, true)
	BuildingKit._window(c, bw * 0.83, 1.1, 0.5, 1.2, false, false, true)
	c.pop()
	c.push(Vector3(x0 + bw, 0, z0 + bd), PI * 0.5)
	for k in 3:
		BuildingKit._window(c, bd * (0.2 + 0.3 * float(k)), 1.1, 0.6, 1.2, false, false, true)
	c.pop()
	var yr := _gable(c, "slate", x0, z0, bw, bd, top, deg_to_rad(52.0), false, KitParts.SLATE, "brick", brick, 0.25, 0.2)
	# Hoist beam and door in the gable (cloth bales were winched up).
	c.push(Vector3(x0, 0, z0 + bd))
	b.box("planks", Vector3(bw * 0.5 - 0.4, top + 0.2, -0.04), Vector3(bw * 0.5 + 0.4, top + 1.6, 0.0), Color(0.3, 0.36, 0.3))
	b.beam("timber", Vector3(bw * 0.5, yr - 0.8, -0.2), Vector3(bw * 0.5, yr - 0.8, 0.9), 0.14, c.timber)
	c.d.beam("plain", Vector3(bw * 0.5, yr - 0.85, 0.85), Vector3(bw * 0.5, top - 0.5, 0.85), 0.02, ROPE)
	c.pop()
	KitParts.chimney(c, Vector3(x0 + bw * 0.5, yr - 1.0, z0 + 0.8), 0.55, 0.55, 1.6, brick.darkened(0.1), true, 2)
	# Tenter frame with coloured cloth drying in front.
	var cl: Array = BuildingKit.CLOTHS[c.rng.randi_range(0, BuildingKit.CLOTHS.size() - 1)]
	var tz := d - 0.85
	for x in [0.35, w - 0.35]:
		b.box("timber", Vector3(float(x) - 0.05, 0, tz - 0.05), Vector3(float(x) + 0.05, 1.9, tz + 0.05), c.timber)
	b.box("timber", Vector3(0.3, 1.85, tz - 0.04), Vector3(w - 0.3, 1.92, tz + 0.04), c.timber)
	var strips := 3
	for i in strips:
		var a := 0.45 + (w - 0.9) * float(i) / float(strips)
		var e := 0.45 + (w - 0.9) * float(i + 1) / float(strips) - 0.08
		var col: Color = cl[i % 2] if i < 2 else KitParts.pick(c, KitParts.STUCCOS).darkened(0.1)
		b.quad("cloth", Vector3(a, 1.82, tz + 0.01), Vector3(e, 1.82, tz + 0.01), Vector3(e, 0.6, tz + 0.01), Vector3(a, 0.6, tz + 0.01), col)
		b.quad("cloth", Vector3(e, 1.82, tz - 0.01), Vector3(a, 1.82, tz - 0.01), Vector3(a, 0.6, tz - 0.01), Vector3(e, 0.6, tz - 0.01), col.darkened(0.2))
	c.push(Vector3(x0 + bw, 0, z0 + bd))
	BuildingKit._sign(c, Vector3(-0.3, 2.7, 0.0), Color(0.3, 0.2, 0.12), cl[0])
	c.pop()
	BuildingKit._lantern_box(c, Vector3(x0 + bw * 0.5 - 0.9, 2.2, z0 + bd + 0.1))


# =============================================================================
# Stage 7-9: factory, coal, steel, power, cement
# =============================================================================

## Factory: a two-storey brick hall with tall many-paned windows, pilasters,
## a sawtooth north-light roof, a round brick chimney and a loading door.
static func _factory(c: BuildingKit.Ctx, w: float, d: float, stage: int) -> void:
	var b := c.b
	var brick := KitParts.pick(c, KitParts.BRICKS)
	var x0 := 0.25
	var z0 := 0.3
	var bw := w - 1.9
	var bd := d - 1.1
	var floors := 2
	var top := 0.4 + 4.6 * float(floors)
	if not KitParts.site(c, x0, z0, bw, bd, top, stage, "masonry", Vector2(w, d)):
		return
	b.box("stone", Vector3(x0, -0.5, z0), Vector3(x0 + bw, 0.4, z0 + bd), c.stone.darkened(0.1))
	KitParts.facade_box(c, "f_factory", x0, z0, bw, bd, 0.4, top, 1.6, brick)
	# Pilasters between the bays and a corbelled cornice.
	KitParts.each_face(c, x0, z0, bw, bd, func(L: float, i: int) -> void:
		var n := maxi(1, roundi(L / 1.6))
		for k in n + 1:
			var x := L * float(k) / float(n)
			c.b.box("brick", Vector3(x - 0.14, 0.4, -0.01), Vector3(x + 0.14, top, 0.14), brick.darkened(0.08))
		if i == 0:
			c.d.box("ashlar", Vector3(-0.05, 4.95, -0.01), Vector3(L + 0.05, 5.1, 0.1), KitParts.LIGHT_STONE), 15)
	KitParts.band(c, "brick", x0, z0, bw, bd, top, 0.5, 0.12, brick.darkened(0.12))
	var y := top + 0.5
	# Sawtooth roof: glazing facing the street, slopes rising to it.
	var n := maxi(2, roundi(bd / 2.0))
	var dz := bd / float(n)
	var rise := 1.5
	for k in n:
		var za := z0 + dz * float(k)
		var zb := za + dz
		b.quad_uv("slate", Vector3(x0, y, za), Vector3(x0 + bw, y, za), Vector3(x0 + bw, y + rise, zb), Vector3(x0, y + rise, zb),
				Vector2.ZERO, Vector2(bw, 0), Vector2(bw, dz), Vector2(0, dz), KitParts.SLATE, Vector3(0, 1, -0.7))
		b.quad_uv("glass", Vector3(x0, y + rise, zb), Vector3(x0 + bw, y + rise, zb), Vector3(x0 + bw, y, zb), Vector3(x0, y, zb),
				Vector2.ZERO, Vector2(bw, 0), Vector2(bw, rise), Vector2(0, rise), Color.WHITE, Vector3(0, 0, 1))
		for side in 2:
			var x := x0 if side == 0 else x0 + bw
			b.tri_n("brick", Vector3(x, y, za), Vector3(x, y, zb), Vector3(x, y + rise, zb), brick.darkened(0.12), Vector3(-1 if side == 0 else 1, 0, 0))
		b.box("iron", Vector3(x0 - 0.05, y + rise - 0.05, zb - 0.06), Vector3(x0 + bw + 0.05, y + rise + 0.08, zb + 0.04), KitParts.IRON)
	c.top(y + rise)
	# Big loading door, office door and the name board.
	c.push(Vector3(x0, 0, z0 + bd))
	b.box("planks", Vector3(bw * 0.3 - 1.0, 0.4, 0.0), Vector3(bw * 0.3 + 1.0, 3.4, 0.16), Color(0.25, 0.32, 0.28))
	b.box("ashlar", Vector3(bw * 0.3 - 1.15, 3.4, -0.01), Vector3(bw * 0.3 + 1.15, 3.65, 0.2), KitParts.LIGHT_STONE)
	for k in 3:
		c.d.box("iron", Vector3(bw * 0.3 - 0.95, 0.9 + float(k) * 0.9, 0.16), Vector3(bw * 0.3 + 0.95, 0.96 + float(k) * 0.9, 0.2), KitParts.IRON)
	KitParts.door(c, bw * 0.78, 0.4, Color(0.3, 0.2, 0.14), KitParts.LIGHT_STONE, true, 0.9, 2.2)
	b.box("lamp", Vector3(bw * 0.5 - 1.4, top - 0.9, 0.12), Vector3(bw * 0.5 + 1.4, top - 0.35, 0.18), Color(0.95, 0.86, 0.6))
	c.light(Vector3(bw * 0.3, 2.5, 1.0))
	c.pop()
	# Chimney on the right of the hall, a water tank and the yard.
	KitParts.stack(c, Vector3(x0 + bw + 0.85, 0, z0 + 1.0), 0.55, 17.0, "brick", brick.darkened(0.05))
	var tx := x0 + bw + 0.85
	var tz := z0 + bd - 1.0
	for sx in [-0.45, 0.45]:
		for sz in [-0.45, 0.45]:
			b.box("iron", Vector3(tx + float(sx) - 0.05, 0, tz + float(sz) - 0.05), Vector3(tx + float(sx) + 0.05, 4.0, tz + float(sz) + 0.05), KitParts.IRON)
	b.cylinder("iron", Vector3(tx, 4.0, tz), 0.65, 0.65, 1.4, 10, Color(0.35, 0.3, 0.26))
	b.cylinder("iron", Vector3(tx, 5.4, tz), 0.7, 0.05, 0.4, 10, KitParts.IRON)
	BuildingKit._barrel(c, Vector3(w - 0.4, 0, d - 0.4), 0.8)
	BuildingKit._crate(c, Vector3(0.6, 0, d - 0.35), 0.5, 0.2)
	BuildingKit._crate(c, Vector3(1.2, 0, d - 0.35), 0.5, -0.3)
	KitParts.street_lamp(c, Vector3(w - 0.3, 0, d - 0.25))


## Coal mine: a steel headframe with two winding wheels turning over the
## shaft, a brick engine house with tall arched windows and a chimney, a
## black coal heap and loaded tubs.
static func _coal_mine(c: BuildingKit.Ctx, w: float, d: float, stage: int) -> void:
	var b := c.b
	var brick := KitParts.pick(c, KitParts.BRICKS)
	var sx := 1.6
	var sz := d - 2.0
	var hh := 10.5
	if stage < 2:
		KitParts.site(c, 0.4, 0.4, w - 0.8, d - 1.0, hh, stage, "steel", Vector2(w, d))
		return
	var full := stage >= 3
	var steel := Color(0.36, 0.22, 0.17) if c.rng.randf() < 0.5 else Color(0.25, 0.3, 0.34)
	b.box("concrete", Vector3(sx - 1.3, -0.4, sz - 1.1), Vector3(sx + 1.3, 0.3, sz + 1.1), KitParts.CONCRETES[2])
	# Engine house at the back right.
	var ex := w * 0.48
	var ez := 0.3
	var ew := w - ex - 0.2
	var ed := 2.6
	var eh := 4.9 if full else 2.4
	b.box("stone", Vector3(ex, -0.4, ez), Vector3(ex + ew, 0.4, ez + ed), c.stone)
	if full:
		KitParts.facade_box(c, "f_factory", ex, ez, ew, ed, 0.4, eh, 1.3, brick)
		_gable(c, "slate", ex, ez, ew, ed, eh, deg_to_rad(34.0), true, KitParts.SLATE, "brick", brick)
		KitParts.stack(c, Vector3(ex + ew - 0.5, 0, ez + 0.5), 0.42, 13.0, "brick", brick.darkened(0.08))
		c.push(Vector3(ex, 0, ez + ed))
		KitParts.door(c, ew * 0.25, 0.4, Color(0.25, 0.2, 0.15), KitParts.LIGHT_STONE, true, 0.9, 2.2)
		c.pop()
	else:
		b.box("brick", Vector3(ex, 0.4, ez), Vector3(ex + ew, eh, ez + ed), brick)
		BuildingKit._scaffold(c, ex, ez + ed, ew, eh + 0.8)
	# Headframe: four legs tapering to the sheave deck, back-stays to the engine house.
	var top := hh if full else hh * 0.55
	var spread := 1.1
	var deck := 0.45
	for lx in [-1.0, 1.0]:
		for lz in [-1.0, 1.0]:
			var fx: float = lx
			var fz: float = lz
			b.beam("steel", Vector3(sx + fx * spread, 0.3, sz + fz * spread), Vector3(sx + fx * deck, top, sz + fz * deck), 0.18, steel)
	var y := 0.3
	var k := 0
	while y < top - 1.0:
		var y2 := y + 1.6
		var t1 := y / top
		var t2 := y2 / top
		var s1 := lerpf(spread, deck, t1)
		var s2 := lerpf(spread, deck, minf(t2, 1.0))
		for face in 4:
			var yaw := PI * 0.5 * float(face)
			var bas := Basis(Vector3.UP, yaw)
			var sgn := 1.0 if k % 2 == 0 else -1.0
			var a := Vector3(sx, 0, sz) + bas * Vector3(-s1 * sgn, y, s1)
			var e := Vector3(sx, 0, sz) + bas * Vector3(s2 * sgn, y2, s2)
			c.b.beam("steel", a, e, 0.06, steel)
			c.b.beam("steel", Vector3(sx, 0, sz) + bas * Vector3(-s2, y2, s2), Vector3(sx, 0, sz) + bas * Vector3(s2, y2, s2), 0.07, steel)
		y = y2
		k += 1
	if not full:
		_heap(c, Vector3(w - 1.0, 0, d - 1.0), 0.7, 0.4, COAL, 2)
		return
	# Back-stays leaning towards the engine house.
	for lx in [-1.0, 1.0]:
		var fx: float = lx
		b.beam("steel", Vector3(sx + fx * 0.4, top - 0.3, sz - 0.3), Vector3(sx + fx * 0.7, 0.3, sz - 3.6), 0.16, steel)
	b.box("steel", Vector3(sx - 0.8, top, sz - 0.8), Vector3(sx + 0.8, top + 0.2, sz + 0.8), steel.darkened(0.1))
	for lx in [-0.75, 0.75]:
		c.d.box("steel", Vector3(sx + float(lx) - 0.02, top + 0.2, sz - 0.8), Vector3(sx + float(lx) + 0.02, top + 1.0, sz + 0.8), steel)
	# The winding wheels (spinners) and their ropes to the engine house.
	var r := 1.0
	for i in 2:
		var hub := Vector3(sx + (-0.32 if i == 0 else 0.32), top + 0.2 + r, sz)
		c.spinners.append({"mesh": _sheave_mesh(r), "pos": c.b.xform * hub, "axis": Vector3(1, 0, 0), "speed": 1.4 if i == 0 else -1.4})
		c.d.beam("plain", hub + Vector3(0, r, 0), Vector3(ex + 0.6 + float(i) * 0.5, eh - 1.0, ez + ed), 0.025, Color(0.2, 0.2, 0.2))
		c.d.beam("plain", hub + Vector3(0, 0, r), Vector3(hub.x, 1.0, sz + r), 0.025, Color(0.2, 0.2, 0.2))
	c.top(top + 0.2 + r * 2.0)
	b.box("lamp", Vector3(sx - 0.08, top + 2.3, sz - 0.08), Vector3(sx + 0.08, top + 2.45, sz + 0.08), Color(1.0, 0.15, 0.08))
	c.glow(Vector3(sx, top + 2.35, sz))
	# Shaft house at the foot of the headframe.
	b.box("steel", Vector3(sx - 0.9, 0.3, sz - 0.9), Vector3(sx + 0.9, 2.8, sz + 0.9), Color(0.55, 0.5, 0.42))
	b.box("plain", Vector3(sx - 0.55, 0.3, sz + 0.9), Vector3(sx + 0.55, 2.4, sz + 0.92), DARK)
	b.box("steel", Vector3(sx - 1.05, 2.8, sz - 1.05), Vector3(sx + 1.05, 2.95, sz + 1.05), Color(0.4, 0.38, 0.35))
	BuildingKit._lantern_box(c, Vector3(sx + 0.7, 2.2, sz + 1.0))
	c.light(Vector3(sx, 1.5, sz + 1.6))
	# Coal heap and tubs on a track.
	_heap(c, Vector3(w - 1.2, 0, d - 1.3), 1.1, 0.9, COAL, 4)
	_track(c, Vector3(sx, 0, sz + 0.9), Vector3(sx, 0, d - 0.2))
	_tub(c, Vector3(sx, 0, d - 0.8), 0.0, COAL)
	_tub(c, Vector3(w - 2.6, 0, d - 0.6), 0.3, COAL)
	KitParts.street_lamp(c, Vector3(w - 0.3, 0, d - 0.2))


## A winding sheave in the YZ plane (turns about X): rim, spokes and hub.
static func _sheave_mesh(radius: float) -> ArrayMesh:
	var b := MeshBuilder.new()
	var col := Color(0.25, 0.24, 0.24)
	var n := 16
	for i in n:
		var a0 := TAU * float(i) / float(n)
		var a1 := TAU * float(i + 1) / float(n)
		b.beam("iron", Vector3(0, sin(a0) * radius, cos(a0) * radius), Vector3(0, sin(a1) * radius, cos(a1) * radius), 0.1, col)
	for i in 6:
		var a := TAU * float(i) / 6.0
		b.beam("iron", Vector3.ZERO, Vector3(0, sin(a) * radius, cos(a) * radius), 0.05, col)
	b.blob("iron", Vector3.ZERO, Vector3(0.12, 0.14, 0.14), col)
	return b.commit(ViewMaterials.building_materials())


## Steel mill: a blast furnace with its skip hoist and gas main, three hot
## stoves, a steel casting house glowing at the tap, two tall stacks.
static func _steel_mill(c: BuildingKit.Ctx, w: float, d: float, stage: int) -> void:
	var b := c.b
	var hh := 13.0
	if not KitParts.site(c, 0.5, 0.4, w - 1.0, d - 2.0, hh, stage, "steel", Vector2(w, d)):
		return
	var rust := Color(0.42, 0.26, 0.2)
	var steel := Color(0.34, 0.33, 0.33)
	b.box("concrete", Vector3(0.3, -0.4, 0.3), Vector3(w - 0.3, 0.25, d - 1.2), KitParts.CONCRETES[2].darkened(0.15))
	# Hot stoves along the back left.
	for i in 3:
		var p := Vector3(0.95 + float(i) * 1.45, 0.25, 1.0)
		b.cylinder("iron", p, 0.62, 0.62, 9.0, 12, steel.lightened(0.05 * float(i)), false, true)
		b.blob("iron", p + Vector3(0, 9.0, 0), Vector3(0.62, 0.55, 0.62), steel.darkened(0.05))
		b.cylinder("iron", p + Vector3(0, 3.0, 0), 0.65, 0.65, 0.12, 12, rust, false, true)
	# Blast furnace.
	var fx := w * 0.62
	var fz := 1.8
	b.cylinder("brick", Vector3(fx, 0.25, fz), 1.5, 1.5, 1.6, 14, KitParts.BRICKS[3])
	b.cylinder("iron", Vector3(fx, 1.85, fz), 1.35, 1.0, 9.0, 14, rust)
	for y in [3.5, 5.5, 7.5, 9.5]:
		b.cylinder("iron", Vector3(fx, float(y), fz), 1.32 - 0.035 * float(y), 1.32 - 0.035 * float(y), 0.15, 14, steel, false, true)
	b.cylinder("iron", Vector3(fx, 10.85, fz), 1.05, 0.6, 1.2, 12, steel)
	b.cylinder("iron", Vector3(fx, 12.05, fz), 0.35, 0.35, 1.0, 8, steel)
	# Gas main: uptakes and the downcomer to a dust catcher.
	for s in [-1.0, 1.0]:
		_cyl(c.b, "iron", Vector3(fx + float(s) * 0.55, 11.5, fz), Vector3(fx + float(s) * 0.55, hh + 0.8, fz), 0.18, 0.18, 8, rust, false)
	_cyl(c.b, "iron", Vector3(fx - 0.55, hh + 0.8, fz), Vector3(fx - 2.6, 7.0, fz - 0.2), 0.3, 0.3, 8, rust, false)
	b.cylinder("iron", Vector3(fx - 2.8, 3.5, fz - 0.2), 0.7, 0.7, 3.5, 10, rust.darkened(0.1), false, true)
	b.cylinder("iron", Vector3(fx - 2.8, 2.6, fz - 0.2), 0.15, 0.7, 0.9, 10, rust.darkened(0.1), false, true)
	# Skip hoist: an inclined bridge from the front right to the furnace top.
	var foot := Vector3(w - 0.6, 0.25, d - 2.0)
	var head := Vector3(fx + 0.4, hh - 0.5, fz + 0.3)
	for s in [-0.3, 0.3]:
		b.beam("steel", foot + Vector3(float(s), 0, 0), head + Vector3(float(s), 0, 0), 0.12, steel)
	var steps := 7
	for i in steps:
		var t := (float(i) + 0.5) / float(steps)
		var p := foot.lerp(head, t)
		c.d.beam("steel", p + Vector3(-0.3, 0, 0), p + Vector3(0.3, 0, 0), 0.06, steel)
		if i % 2 == 1:
			b.beam("steel", p, Vector3(p.x, 0.25, p.z), 0.1, steel)
	# Casting house in front: a steel shed open to the street, glowing tap.
	var hx := fx - 2.2
	var hz := fz + 1.6
	var hw := 3.9
	var hd := d - 1.5 - hz
	for sx in [hx, hx + hw]:
		b.box("steel", Vector3(float(sx) - 0.12, 0.25, hz), Vector3(float(sx) + 0.12, 4.4, hz + hd), Color(0.5, 0.46, 0.4))
	b.box("steel", Vector3(hx, 3.6, hz + hd - 0.15), Vector3(hx + hw, 4.4, hz + hd), Color(0.5, 0.46, 0.4))
	_gable(c, "steel", hx, hz, hw, hd, 4.4, deg_to_rad(22.0), false, Color(0.42, 0.4, 0.38), "steel", Color(0.5, 0.46, 0.4))
	b.box("plain", Vector3(hx + 0.12, 0.25, hz + 0.02), Vector3(hx + hw - 0.12, 3.6, hz + 0.05), Color(0.08, 0.07, 0.06))
	b.box("ember", Vector3(hx + 0.6, 0.26, hz + 0.4), Vector3(hx + hw - 0.6, 0.32, hz + 0.7), Color.WHITE)
	b.box("ember", Vector3(hx + hw * 0.5 - 0.12, 0.26, hz + 0.7), Vector3(hx + hw * 0.5 + 0.12, 0.32, hz + hd - 0.6), Color.WHITE)
	b.cylinder("iron", Vector3(hx + hw * 0.5, 0.25, hz + hd - 0.45), 0.45, 0.55, 0.9, 10, KitParts.IRON)
	b.cylinder("ember", Vector3(hx + hw * 0.5, 1.12, hz + hd - 0.45), 0.48, 0.48, 0.02, 10, Color.WHITE)
	c.glow(Vector3(hx + hw * 0.5, 1.2, hz + hd - 0.45))
	c.glow(Vector3(hx + hw * 0.5, 0.8, hz + 0.8))
	c.light(Vector3(hx + hw * 0.5, 2.5, hz + hd + 0.6))
	# Two stacks and flare smoke at the furnace top.
	KitParts.stack(c, Vector3(0.9, 0, d - 2.2), 0.5, 18.0, "brick", KitParts.BRICKS[1])
	KitParts.stack(c, Vector3(2.2, 0, d - 2.4), 0.45, 15.0, "iron", steel.darkened(0.1))
	c.smoke.append(c.b.xform * Vector3(fx, hh + 1.2, fz))
	c.top(hh + 1.2)
	# Ore and coke heaps by the hoist foot.
	_heap(c, Vector3(w - 1.0, 0, d - 0.8), 0.8, 0.6, ORE, 3)
	_heap(c, Vector3(w - 2.6, 0, d - 0.7), 0.7, 0.5, COAL, 2)
	KitParts.street_lamp(c, Vector3(0.4, 0, d - 0.3), true)


## Power plant: either a brick turbine hall with tall arched windows and two
## brick stacks, or a concrete hall with a hyperbolic cooling tower giving
## off steam; a transformer yard with insulators in front.
static func _power_plant(c: BuildingKit.Ctx, w: float, d: float, stage: int) -> void:
	var b := c.b
	var brick_style := c.rng.randf() < 0.5
	var hx := 0.3
	var hz := 0.3
	var hw := w * (0.62 if brick_style else 0.56)
	var hd := d - 2.6
	var hh := 0.4 + 4.6 * 2.0 if brick_style else 0.4 + 3.4 * 2.0
	if not KitParts.site(c, hx, hz, w - 0.6, hd, hh + 4.0, stage, "masonry" if brick_style else "concrete", Vector2(w, d)):
		return
	var brick := KitParts.pick(c, KitParts.BRICKS)
	var conc := KitParts.pick(c, KitParts.CONCRETES).darkened(0.12)
	if brick_style:
		b.box("stone", Vector3(hx, -0.5, hz), Vector3(hx + hw, 0.4, hz + hd), c.stone.darkened(0.1))
		KitParts.facade_box(c, "f_factory", hx, hz, hw, hd, 0.4, hh, 1.7, brick)
		KitParts.each_face(c, hx, hz, hw, hd, func(L: float, _i: int) -> void:
			var n := maxi(1, roundi(L / 1.7))
			for k in n + 1:
				var x := L * float(k) / float(n)
				c.b.box("brick", Vector3(x - 0.16, 0.4, -0.01), Vector3(x + 0.16, hh, 0.16), brick.darkened(0.1)), 15)
		KitParts.cornice(c, "ashlar", hx, hz, hw, hd, hh, KitParts.LIGHT_STONE)
		_gable(c, "slate", hx, hz, hw, hd, hh + 0.34, deg_to_rad(28.0), false, KitParts.SLATE, "brick", brick, 0.2, 0.2)
		# Boiler house and stacks to the right.
		var bx := hx + hw + 0.2
		var bw := w - bx - 0.3
		b.box("brick", Vector3(bx, -0.4, hz), Vector3(bx + bw, hh - 2.0, hz + hd), brick.darkened(0.06), 0.85)
		KitParts.flat_roof(c, bx, hz, bw, hd, hh - 2.0, 0.3, "brick", brick.darkened(0.06))
		KitParts.stack(c, Vector3(bx + bw * 0.5, hh - 2.0, hz + 0.9), 0.55, 14.0, "brick", brick.darkened(0.12))
		KitParts.stack(c, Vector3(bx + bw * 0.5, hh - 2.0, hz + hd - 0.9), 0.55, 14.0, "brick", brick.darkened(0.12))
	else:
		b.box("concrete", Vector3(hx, -0.5, hz), Vector3(hx + hw, 0.4, hz + hd), conc.darkened(0.1))
		KitParts.facade_box(c, "f_office", hx, hz, hw, hd, 0.4, hh, 1.6, conc)
		KitParts.flat_roof(c, hx, hz, hw, hd, hh, 0.5, "concrete", conc)
		KitParts.stack(c, Vector3(hx + hw - 0.8, hh, hz + 0.8), 0.45, 11.0, "concrete", conc.darkened(0.05))
		b.box("lamp", Vector3(hx + hw - 0.9, hh + 11.0, hz + 0.7), Vector3(hx + hw - 0.7, hh + 11.25, hz + 0.9), Color(1.0, 0.12, 0.06))
		c.glow(Vector3(hx + hw - 0.8, hh + 11.1, hz + 0.8))
		# Cooling tower.
		var tx := hx + hw + (w - hx - hw) * 0.5
		var tz := hz + hd * 0.5
		var prof := [[0.0, 1.0], [0.25, 0.8], [0.55, 0.66], [0.8, 0.68], [1.0, 0.76]]
		var r0 := minf((w - hx - hw) * 0.5 - 0.1, 2.4)
		var th := 12.0
		for i in prof.size() - 1:
			var a: Array = prof[i]
			var e: Array = prof[i + 1]
			b.cylinder("concrete", Vector3(tx, float(a[0]) * th + 0.6, tz), r0 * float(a[1]), r0 * float(e[1]), (float(e[0]) - float(a[0])) * th, 18,
					conc.lightened(0.05), false, true)
		b.cylinder("plain", Vector3(tx, th + 0.2, tz), r0 * 0.74, r0 * 0.74, 0.02, 14, Color(0.15, 0.15, 0.15), true, false)
		for i in 12:
			var a := TAU * float(i) / 12.0
			var p := Vector3(tx + cos(a) * r0, 0.0, tz + sin(a) * r0)
			b.beam("concrete", p, p + Vector3(cos(a + 0.5) * 0.0, 0.65, 0) - Vector3(cos(a), 0, sin(a)) * 0.05, 0.12, conc)
		for k in 3:
			c.smoke.append(c.b.xform * Vector3(tx + float(k - 1) * r0 * 0.35, th + 1.2, tz + float(k % 2) * 0.4))
		c.top(th + 0.6)
	# Transformer yard in front with insulators and a gantry.
	var yz := d - 1.9
	b.box("concrete", Vector3(0.5, -0.2, yz), Vector3(w - 0.5, 0.15, d - 0.4), KitParts.CONCRETES[2])
	for i in 3:
		var p := Vector3(1.3 + float(i) * 2.1, 0.15, yz + 0.75)
		b.box("steel", p + Vector3(-0.45, 0, -0.35), p + Vector3(0.45, 1.0, 0.35), Color(0.45, 0.5, 0.45))
		for k in 3:
			c.d.cylinder("glass", p + Vector3(-0.3 + 0.3 * float(k), 1.0, 0), 0.06, 0.06, 0.6, 6, Color.WHITE)
			c.d.cylinder("metal", p + Vector3(-0.3 + 0.3 * float(k), 1.6, 0), 0.08, 0.08, 0.05, 6, Color(0.5, 0.4, 0.3))
	for x in [0.6, w - 0.6]:
		b.box("steel", Vector3(float(x) - 0.08, 0, yz + 0.2), Vector3(float(x) + 0.08, 3.6, yz + 0.36), Color(0.55, 0.57, 0.6))
	b.box("steel", Vector3(0.5, 3.5, yz + 0.2), Vector3(w - 0.5, 3.65, yz + 0.36), Color(0.55, 0.57, 0.6))
	# Fence: posts and rails.
	var fc := Color(0.45, 0.47, 0.5)
	var fn := int((w - 0.8) / 0.9)
	for i in fn + 1:
		var x := 0.4 + (w - 0.8) * float(i) / float(fn)
		c.d.box("steel", Vector3(x - 0.03, 0, d - 0.37), Vector3(x + 0.03, 1.3, d - 0.31), fc)
	for y in [0.3, 1.2]:
		c.d.box("steel", Vector3(0.4, float(y), d - 0.36), Vector3(w - 0.4, float(y) + 0.04, d - 0.32), fc)
	c.push(Vector3(hx, 0, hz + hd))
	KitParts.door(c, hw * 0.5, 0.4, Color(0.25, 0.3, 0.32), KitParts.LIGHT_STONE if brick_style else conc, true, 1.4, 2.6)
	c.pop()
	KitParts.street_lamp(c, Vector3(0.4, 0, d - 0.6), true)


## Cement works: a row of concrete silos with a gallery on top, a steel
## preheater tower, a long rotary kiln glowing at its firing end, a conveyor
## up to the silos and a stack; everything dusted grey.
static func _cement_works(c: BuildingKit.Ctx, w: float, d: float, stage: int) -> void:
	var b := c.b
	var hh := 11.0
	if not KitParts.site(c, 0.4, 0.3, w - 0.8, d - 2.2, hh, stage, "concrete", Vector2(w, d)):
		return
	var conc: Color = (KitParts.CONCRETES[c.rng.randi_range(0, KitParts.CONCRETES.size() - 1)] as Color).lightened(0.05)
	var dust := Color(0.72, 0.71, 0.68)
	b.box("concrete", Vector3(0.3, -0.4, 0.3), Vector3(w - 0.3, 0.2, d - 1.2), conc.darkened(0.12))
	# Silos.
	var n := 3
	for i in n:
		var p := Vector3(0.95 + float(i) * 1.55, 0.2, 1.05)
		b.cylinder("concrete", p, 0.75, 0.75, 9.5, 14, conc, false, true)
		b.cylinder("concrete", p + Vector3(0, 9.5, 0), 0.78, 0.78, 0.2, 14, conc.lightened(0.08), true, true)
	var gx1 := 0.95 + float(n - 1) * 1.55
	b.box("steel", Vector3(0.6, 9.7, 0.75), Vector3(gx1 + 0.35, 10.8, 1.35), Color(0.55, 0.56, 0.58))
	c.top(10.8)
	# Preheater tower (steel frame with cyclones).
	var tx := w - 1.6
	var tz := 1.2
	for sx in [-0.8, 0.8]:
		for sz in [-0.7, 0.7]:
			b.box("steel", Vector3(tx + float(sx) - 0.1, 0.2, tz + float(sz) - 0.1), Vector3(tx + float(sx) + 0.1, hh, tz + float(sz) + 0.1), Color(0.55, 0.38, 0.22))
	for y in [3.0, 6.0, 9.0, hh]:
		b.box("steel", Vector3(tx - 0.95, float(y) - 0.15, tz - 0.85), Vector3(tx + 0.95, float(y), tz + 0.85), Color(0.5, 0.5, 0.52))
	for k in 3:
		var cy := 3.4 + float(k) * 3.0
		b.cylinder("steel", Vector3(tx - 0.35 + float(k % 2) * 0.7, cy, tz), 0.35, 0.35, 1.4, 10, dust, false, true)
		b.cylinder("steel", Vector3(tx - 0.35 + float(k % 2) * 0.7, cy - 0.8, tz), 0.08, 0.35, 0.8, 10, dust, false, true)
	# Rotary kiln on piers, sloping down to the firing hood.
	var k0 := Vector3(tx - 0.2, 2.6, tz + 1.2)
	var k1 := Vector3(1.0, 1.3, d - 2.2)
	_cyl(c.b, "steel", k0, k1, 0.55, 0.55, 12, Color(0.45, 0.4, 0.36), true)
	for t in [0.25, 0.55, 0.85]:
		var p := k0.lerp(k1, float(t))
		b.box("concrete", Vector3(p.x - 0.45, 0.2, p.z - 0.45), Vector3(p.x + 0.45, p.y - 0.45, p.z + 0.45), conc)
		_cyl(c.b, "iron", p - (k1 - k0).normalized() * 0.1, p + (k1 - k0).normalized() * 0.1, 0.62, 0.62, 12, KitParts.IRON, false)
	b.box("concrete", Vector3(k1.x - 0.9, 0.2, k1.z - 0.7), Vector3(k1.x + 0.1, 2.4, k1.z + 0.8), conc.darkened(0.05))
	c.push(Vector3(k1.x - 0.4, 0, k1.z + 0.8))
	b.box("ember", Vector3(-0.3, 0.8, 0.0), Vector3(0.3, 1.5, 0.03), Color.WHITE)
	c.glow(Vector3(0, 1.2, 0.5))
	c.pop()
	# Conveyor gallery from the ground up to the silo tops.
	var cv0 := Vector3(w * 0.45, 0.6, d - 1.8)
	var cv1 := Vector3(gx1, 9.9, 1.35)
	b.beam("steel", cv0, cv1, 0.45, Color(0.6, 0.6, 0.6))
	for t in [0.3, 0.6]:
		var p := cv0.lerp(cv1, float(t))
		b.beam("steel", p, Vector3(p.x, 0.2, p.z), 0.18, Color(0.5, 0.5, 0.52))
	KitParts.stack(c, Vector3(tx + 0.2, 0, d - 2.1), 0.42, 14.0, "concrete", conc.darkened(0.08))
	c.smoke.append(c.b.xform * Vector3(tx, hh + 0.6, tz))
	# Dust heaps, bags on pallets, the gate house.
	_heap(c, Vector3(w * 0.25, 0, d - 0.8), 0.7, 0.4, dust, 2)
	for i in 2:
		var p := Vector3(w * 0.55 + float(i) * 1.0, 0, d - 0.6)
		b.box("planks", p + Vector3(-0.45, 0, -0.35), p + Vector3(0.45, 0.12, 0.35), Color(0.6, 0.47, 0.3))
		b.box("cloth", p + Vector3(-0.4, 0.12, -0.3), p + Vector3(0.4, 0.62, 0.3), Color(0.82, 0.78, 0.68))
	b.box("concrete", Vector3(w - 1.4, 0, d - 1.1), Vector3(w - 0.3, 2.6, d - 0.3), conc)
	b.box("glass", Vector3(w - 1.3, 1.1, d - 0.3), Vector3(w - 0.4, 2.0, d - 0.28), Color.WHITE)
	KitParts.flat_roof(c, w - 1.4, d - 1.1, 1.1, 0.8, 2.6, 0.0, "concrete", conc)
	c.light(Vector3(w - 0.85, 1.6, d + 0.3))
	KitParts.street_lamp(c, Vector3(0.4, 0, d - 0.3), true)
