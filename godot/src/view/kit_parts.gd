class_name KitParts
extends RefCounted
## Shared parts for the later-era buildings of BuildingKit (graphics.md §8):
## facade walls whose windows the shader draws, flat roofs and parapets,
## cornices, shop fronts, construction sites with scaffolding and tower
## cranes, chimneys, street furniture. Same local frame as BuildingKit
## (footprint x 0..w, z 0..d, front +Z). Parts that only matter close up go
## to the detail builder `c.d`, which the view hides beyond DETAIL_RANGE.


## Brick, stucco and concrete palettes (sRGB tints relative to the textures).
const BRICKS := [Color(0.54, 0.25, 0.17), Color(0.47, 0.22, 0.16), Color(0.68, 0.53, 0.37), Color(0.41, 0.21, 0.16), Color(0.58, 0.31, 0.21)]
const STUCCOS := [Color(0.93, 0.88, 0.76), Color(0.9, 0.8, 0.62), Color(0.92, 0.78, 0.7), Color(0.84, 0.86, 0.82), Color(0.95, 0.93, 0.88),
	Color(0.8, 0.85, 0.82), Color(0.88, 0.72, 0.55)]
const CONCRETES := [Color(0.74, 0.73, 0.7), Color(0.8, 0.77, 0.7), Color(0.68, 0.68, 0.67), Color(0.86, 0.84, 0.8)]
const GLASS_TINTS := [Color(0.55, 0.7, 0.85), Color(0.5, 0.75, 0.72), Color(0.7, 0.72, 0.75), Color(0.45, 0.55, 0.75)]
const IRON := Color(0.16, 0.19, 0.18)
const SLATE := Color(0.32, 0.34, 0.39)
const LIGHT_STONE := Color(0.86, 0.82, 0.72)


static func pick(c: BuildingKit.Ctx, arr: Array) -> Color:
	return arr[c.rng.randi_range(0, arr.size() - 1)]


## Runs `fn(L)` in each face frame of the rectangle (front +Z first, then
## right, back, left); `mask` bit 0 front, 1 right, 2 back, 3 left.
static func each_face(c: BuildingKit.Ctx, x0: float, z0: float, w: float, d: float, fn: Callable, mask := 15) -> void:
	var frames := [[Vector3(x0, 0, z0 + d), 0.0, w], [Vector3(x0 + w, 0, z0 + d), PI * 0.5, d],
		[Vector3(x0 + w, 0, z0), PI, w], [Vector3(x0, 0, z0), -PI * 0.5, d]]
	for i in 4:
		if mask & (1 << i) == 0:
			continue
		var f: Array = frames[i]
		c.push(f[0], f[1])
		fn.call(float(f[2]), i)
		c.pop()


## Facade walls around a rectangle between y0 and y1: windows on bays of
## about `bay` metres, one storey per material floor height.
static func facade_box(c: BuildingKit.Ctx, key: String, x0: float, z0: float, w: float, d: float, y0: float, y1: float, bay: float, col: Color,
		mask := 15) -> void:
	each_face(c, x0, z0, w, d, func(L: float, _i: int) -> void:
		c.b.facade(key, L, y0, y1, maxi(1, roundi(L / bay)), col), mask)


## A plain (windowless) wall box.
static func wall_box(c: BuildingKit.Ctx, key: String, x0: float, z0: float, w: float, d: float, y0: float, y1: float, col: Color) -> void:
	c.b.box(key, Vector3(x0, y0, z0), Vector3(x0 + w, y1, z0 + d), col, 0.85)


## Flat roof slab with a parapet and coping; returns the roof surface height.
static func flat_roof(c: BuildingKit.Ctx, x0: float, z0: float, w: float, d: float, y: float, parapet: float, wall_key: String, wall_col: Color,
		roof_key := "asphalt", roof_col := Color(0.3, 0.3, 0.31)) -> float:
	var b := c.b
	b.box(roof_key, Vector3(x0 + 0.05, y - 0.1, z0 + 0.05), Vector3(x0 + w - 0.05, y + 0.05, z0 + d - 0.05), roof_col)
	if parapet > 0.0:
		var t := 0.18
		b.box(wall_key, Vector3(x0, y, z0 + d - t), Vector3(x0 + w, y + parapet, z0 + d), wall_col)
		b.box(wall_key, Vector3(x0, y, z0), Vector3(x0 + w, y + parapet, z0 + t), wall_col)
		b.box(wall_key, Vector3(x0, y, z0 + t), Vector3(x0 + t, y + parapet, z0 + d - t), wall_col)
		b.box(wall_key, Vector3(x0 + w - t, y, z0 + t), Vector3(x0 + w, y + parapet, z0 + d - t), wall_col)
		b.box("concrete", Vector3(x0 - 0.04, y + parapet, z0 - 0.04), Vector3(x0 + w + 0.04, y + parapet + 0.07, z0 + d + 0.04), wall_col.lightened(0.15))
	c.top(y + parapet + 0.07)
	return y + 0.05


## A projecting band (cornice, string course) around the rectangle.
static func band(c: BuildingKit.Ctx, key: String, x0: float, z0: float, w: float, d: float, y: float, h: float, out: float, col: Color, mask := 15) -> void:
	var b := c.b
	if mask & 1:
		b.box(key, Vector3(x0 - out, y, z0 + d - 0.05), Vector3(x0 + w + out, y + h, z0 + d + out), col)
	if mask & 4:
		b.box(key, Vector3(x0 - out, y, z0 - out), Vector3(x0 + w + out, y + h, z0 + 0.05), col)
	if mask & 2:
		b.box(key, Vector3(x0 + w - 0.05, y, z0), Vector3(x0 + w + out, y + h, z0 + d), col)
	if mask & 8:
		b.box(key, Vector3(x0 - out, y, z0), Vector3(x0 + 0.05, y + h, z0 + d), col)
	c.top(y + h)


## Cornice with a deeper top and small brackets (detail) under it.
static func cornice(c: BuildingKit.Ctx, key: String, x0: float, z0: float, w: float, d: float, y: float, col: Color, mask := 15) -> void:
	band(c, key, x0, z0, w, d, y, 0.14, 0.12, col.darkened(0.05), mask)
	band(c, key, x0, z0, w, d, y + 0.14, 0.2, 0.3, col, mask)
	if mask & 1:
		var n := maxi(2, int(w / 0.7))
		for i in n + 1:
			var x := x0 + w * float(i) / float(n)
			c.d.box(key, Vector3(x - 0.06, y - 0.22, z0 + d), Vector3(x + 0.06, y + 0.14, z0 + d + 0.22), col.darkened(0.1))


## Window sills (and lintels) as detail boxes under a facade's windows.
## Matches the shader grid of the facade `key` on a face of length L.
static func sills(c: BuildingKit.Ctx, key: String, L: float, y0: float, y1: float, bay: float, col: Color, lintel := false) -> void:
	var f: Array = ViewMaterials.FACADES[key]
	var fh: float = f[2]
	var win: Vector4 = f[3]
	var bays := maxi(1, roundi(L / bay))
	var bw := L / float(bays)
	var floors := int(floor((y1 - y0) / fh + 0.01))
	for fl in floors:
		var sy := y0 + (float(fl) + win.z) * fh
		var ty := sy + win.y * fh
		for i in bays:
			var cx := (float(i) + 0.5) * bw
			var hw := win.x * bw * 0.5
			c.d.box("concrete", Vector3(cx - hw - 0.06, sy - 0.07, -0.01), Vector3(cx + hw + 0.06, sy, 0.1), col)
			if lintel:
				c.d.box("concrete", Vector3(cx - hw - 0.05, ty, -0.01), Vector3(cx + hw + 0.05, ty + 0.13, 0.05), col)


## Sills on every face of a facade box (only faces longer than 1.5 m).
static func sills_box(c: BuildingKit.Ctx, key: String, x0: float, z0: float, w: float, d: float, y0: float, y1: float, bay: float, col: Color,
		lintel := false, mask := 15) -> void:
	each_face(c, x0, z0, w, d, func(L: float, _i: int) -> void:
		sills(c, key, L, y0, y1, bay, col, lintel), mask)


## Ground-floor shop front on a face frame: glazing, stall riser, fascia
## with a lit sign, an awning in a cloth colour. Adds night lights.
static func shop_front(c: BuildingKit.Ctx, x0: float, x1: float, h: float, frame_col: Color, sign_col: Color, awning := true) -> void:
	var b := c.b
	var L := x1 - x0
	b.box("timber", Vector3(x0, 0.0, -0.02), Vector3(x1, 0.55, 0.1), frame_col)
	b.quad("glass", Vector3(x0 + 0.1, h - 0.75, 0.04), Vector3(x1 - 0.1, h - 0.75, 0.04), Vector3(x1 - 0.1, 0.55, 0.04), Vector3(x0 + 0.1, 0.55, 0.04), Color.WHITE,
			Vector2.ZERO, Vector2(L - 0.2, h - 1.3))
	var n := maxi(1, int(L / 1.4))
	for i in n + 1:
		var x := x0 + 0.05 + (L - 0.1) * float(i) / float(n)
		b.box("timber", Vector3(x - 0.06, 0.55, -0.02), Vector3(x + 0.06, h - 0.7, 0.1), frame_col)
	b.box("timber", Vector3(x0 - 0.05, h - 0.75, -0.02), Vector3(x1 + 0.05, h - 0.2, 0.14), frame_col)
	b.box("lamp", Vector3(x0 + L * 0.2, h - 0.65, 0.14), Vector3(x1 - L * 0.2, h - 0.3, 0.16), sign_col)
	if awning:
		var cl: Array = BuildingKit.CLOTHS[c.rng.randi_range(0, BuildingKit.CLOTHS.size() - 1)]
		var strips := maxi(2, int(L / 0.45))
		for i in strips:
			var a := x0 + L * float(i) / float(strips)
			var e := x0 + L * float(i + 1) / float(strips)
			var col: Color = cl[i % 2]
			c.d.quad_uv("cloth", Vector3(a, h - 0.8, 0.12), Vector3(e, h - 0.8, 0.12), Vector3(e, h - 1.25, 1.0), Vector3(a, h - 1.25, 1.0),
					Vector2.ZERO, Vector2(1, 0), Vector2(1, 1), Vector2(0, 1), col, Vector3(0, 1, 0.5))
			c.d.quad_uv("cloth", Vector3(a, h - 0.8, 0.12), Vector3(e, h - 0.8, 0.12), Vector3(e, h - 1.25, 1.0), Vector3(a, h - 1.25, 1.0),
					Vector2.ZERO, Vector2(1, 0), Vector2(1, 1), Vector2(0, 1), col.darkened(0.25), Vector3(0, -1, -0.5))
	c.light(Vector3((x0 + x1) * 0.5, 1.6, 1.0))


## A front door with a fanlight and steps (face frame), `y0` floor level.
static func door(c: BuildingKit.Ctx, cx: float, y0: float, col: Color, frame_col: Color, steps := true, w := 1.0, h := 2.3) -> void:
	var b := c.b
	b.box("planks", Vector3(cx - w * 0.5, y0, -0.06), Vector3(cx + w * 0.5, y0 + h, 0.0), col)
	b.box("glass", Vector3(cx - w * 0.45, y0 + h + 0.05, -0.03), Vector3(cx + w * 0.45, y0 + h + 0.4, 0.0), Color.WHITE)
	b.box("concrete", Vector3(cx - w * 0.5 - 0.15, y0, -0.02), Vector3(cx - w * 0.5, y0 + h + 0.55, 0.08), frame_col)
	b.box("concrete", Vector3(cx + w * 0.5, y0, -0.02), Vector3(cx + w * 0.5 + 0.15, y0 + h + 0.55, 0.08), frame_col)
	b.box("concrete", Vector3(cx - w * 0.5 - 0.25, y0 + h + 0.45, -0.02), Vector3(cx + w * 0.5 + 0.25, y0 + h + 0.62, 0.16), frame_col)
	b.box("metal", Vector3(cx + w * 0.3, y0 + h * 0.45, 0.0), Vector3(cx + w * 0.36, y0 + h * 0.5, 0.05), Color(0.75, 0.6, 0.3))
	if steps and y0 > 0.1:
		var n := maxi(1, int(y0 / 0.18))
		for s in n:
			var top := y0 - float(s) * (y0 / float(n))
			b.box("ashlar", Vector3(cx - w * 0.5 - 0.15, -0.3, 0.0), Vector3(cx + w * 0.5 + 0.15, top, 0.3 + float(s) * 0.3), LIGHT_STONE.darkened(0.05 * float(s)))
	c.light(Vector3(cx, y0 + h + 0.3, 1.0))


## Brick or concrete chimney stack with pots; adds a smoke anchor when lit.
static func chimney(c: BuildingKit.Ctx, p: Vector3, w: float, d: float, h: float, col: Color, smoke := true, pots := 2) -> void:
	var b := c.b
	b.box("brick", p + Vector3(-w * 0.5, 0, -d * 0.5), p + Vector3(w * 0.5, h, d * 0.5), col)
	b.box("concrete", p + Vector3(-w * 0.5 - 0.05, h, -d * 0.5 - 0.05), p + Vector3(w * 0.5 + 0.05, h + 0.1, d * 0.5 + 0.05), col.lightened(0.2))
	for i in pots:
		var x := (float(i) + 0.5) / float(pots) * w - w * 0.5
		c.d.cylinder("roof", p + Vector3(x, h + 0.1, 0), 0.09, 0.07, 0.3, 6, Color(0.66, 0.36, 0.22))
	if smoke:
		c.smoke.append(c.b.xform * (p + Vector3(0, h + 0.5, 0)))
	c.top(p.y + h + 0.4)


## Round industrial smokestack (brick or steel) with bands; smoke at the top.
static func stack(c: BuildingKit.Ctx, p: Vector3, r: float, h: float, key: String, col: Color, smoke := true) -> void:
	var b := c.b
	b.box(key, p + Vector3(-r * 1.3, 0, -r * 1.3), p + Vector3(r * 1.3, 1.2, r * 1.3), col.darkened(0.08))
	b.cylinder(key, p + Vector3(0, 1.2, 0), r, r * 0.72, h - 1.2, 10, col, false, true)
	for k in 3:
		var y := h * (0.45 + 0.22 * float(k))
		var rr := lerpf(r, r * 0.72, (y - 1.2) / (h - 1.2))
		b.cylinder("iron", p + Vector3(0, y, 0), rr + 0.06, rr + 0.06, 0.22, 10, IRON, false, true)
	b.cylinder(key, p + Vector3(0, h, 0), r * 0.82, r * 0.82, 0.35, 10, col.darkened(0.15), false, true)
	b.cylinder("plain", p + Vector3(0, h + 0.3, 0), r * 0.68, r * 0.68, 0.02, 10, Color(0.04, 0.04, 0.04), true, false)
	if smoke:
		c.smoke.append(c.b.xform * (p + Vector3(0, h + 0.6, 0)))
		c.smoke.append(c.b.xform * (p + Vector3(0.2, h + 1.6, 0.1)))
	c.top(p.y + h + 0.4)


## Street lamp: cast-iron post (gas era) or a steel mast (modern).
static func street_lamp(c: BuildingKit.Ctx, p: Vector3, modern := false) -> void:
	var b := c.b
	if modern:
		# The arm runs along the street (+X) so the lamp stays on the lot.
		b.cylinder("steel", p, 0.08, 0.06, 5.5, 6, Color(0.5, 0.52, 0.55), false)
		b.beam("steel", p + Vector3(0, 5.4, 0), p + Vector3(1.0, 5.6, 0), 0.08, Color(0.5, 0.52, 0.55))
		b.box("lamp", p + Vector3(0.8, 5.45, -0.15), p + Vector3(1.25, 5.55, 0.15), Color(1.0, 0.9, 0.7))
		c.glow(p + Vector3(1.0, 5.3, 0))
	else:
		b.cylinder("iron", p, 0.12, 0.12, 0.5, 8, IRON)
		b.cylinder("iron", p + Vector3(0, 0.5, 0), 0.06, 0.045, 2.6, 6, IRON, false)
		b.box("iron", p + Vector3(-0.2, 3.05, -0.2), p + Vector3(0.2, 3.1, 0.2), IRON)
		b.box("lamp", p + Vector3(-0.15, 3.1, -0.15), p + Vector3(0.15, 3.5, 0.15), Color(1.0, 0.75, 0.45))
		b.cylinder("iron", p + Vector3(0, 3.5, 0), 0.24, 0.03, 0.22, 6, IRON)
		c.glow(p + Vector3(0, 3.3, 0))
	c.top(p.y + 5.6 if modern else p.y + 3.8)


## A street tree in a small planter.
static func tree(c: BuildingKit.Ctx, p: Vector3, s := 1.0) -> void:
	var b := c.b
	b.box("concrete", p + Vector3(-0.45, -0.1, -0.45) * s, p + Vector3(0.45, 0.35, 0.45) * s, CONCRETES[0])
	b.cylinder("timber", p + Vector3(0, 0.3 * s, 0), 0.08 * s, 0.06 * s, 2.0 * s, 6, Color(0.32, 0.24, 0.17))
	b.blob("plain", p + Vector3(0, 2.6 * s, 0), Vector3(1.0, 0.95, 1.0) * s, BuildingKit.LEAF.lerp(Color(0.32, 0.52, 0.18), c.rng.randf()), c.rng, 0.2)
	b.blob("plain", p + Vector3(0.35, 2.2, 0.2) * s + Vector3(0, 0, 0), Vector3(0.6, 0.5, 0.6) * s, BuildingKit.LEAF.lerp(Color(0.25, 0.45, 0.15), c.rng.randf()), c.rng, 0.2)
	c.top(p.y + 3.6 * s)


## Rooftop clutter for flat roofs (detail): vents, air-conditioning boxes,
## a stair house, a water tank, antennas.
static func roof_clutter(c: BuildingKit.Ctx, x0: float, z0: float, w: float, d: float, y: float, modern: bool) -> void:
	var b := c.d
	var n := clampi(int(w * d / 12.0), 1, 6)
	for i in n:
		var p := Vector3(c.rng.randf_range(x0 + 0.6, x0 + w - 0.6), y, c.rng.randf_range(z0 + 0.6, z0 + d - 0.6))
		if modern and c.rng.randf() < 0.6:
			b.box("steel", p + Vector3(-0.4, 0, -0.3), p + Vector3(0.4, 0.6, 0.3), Color(0.72, 0.74, 0.76))
			b.cylinder("plain", p + Vector3(0, 0.6, 0), 0.22, 0.22, 0.02, 8, Color(0.15, 0.15, 0.16))
		else:
			b.cylinder("metal", p, 0.12, 0.12, 0.5, 6, Color(0.5, 0.5, 0.5))
			b.cylinder("metal", p + Vector3(0, 0.5, 0), 0.2, 0.02, 0.15, 6, Color(0.45, 0.45, 0.45))
	if w * d > 10.0:
		var sx := x0 + w * c.rng.randf_range(0.25, 0.6)
		var sz := z0 + d * c.rng.randf_range(0.25, 0.5)
		c.b.box("concrete", Vector3(sx, y, sz), Vector3(sx + minf(2.0, w * 0.35), y + 2.4, sz + minf(1.8, d * 0.3)), CONCRETES[1])
		c.top(y + 2.4)
	if modern and c.rng.randf() < 0.6:
		var ax := x0 + w * c.rng.randf_range(0.2, 0.8)
		var az := z0 + d * c.rng.randf_range(0.2, 0.8)
		b.cylinder("steel", Vector3(ax, y, az), 0.04, 0.03, 3.5, 4, Color(0.6, 0.6, 0.62), false)
		b.beam("steel", Vector3(ax - 0.5, y + 2.8, az), Vector3(ax + 0.5, y + 2.8, az), 0.03, Color(0.6, 0.6, 0.62))


## Wrought-iron balcony (face frame) at height y: slab, railing, brackets.
static func iron_balcony(c: BuildingKit.Ctx, x0: float, x1: float, y: float, depth := 0.55) -> void:
	var b := c.d
	b.box("ashlar", Vector3(x0, y - 0.12, 0.0), Vector3(x1, y, depth), LIGHT_STONE)
	b.box("iron", Vector3(x0, y + 0.9, depth - 0.04), Vector3(x1, y + 0.95, depth), IRON)
	b.box("iron", Vector3(x0, y + 0.9, 0.0), Vector3(x0 + 0.04, y + 0.95, depth), IRON)
	b.box("iron", Vector3(x1 - 0.04, y + 0.9, 0.0), Vector3(x1, y + 0.95, depth), IRON)
	var n := maxi(2, int((x1 - x0) / 0.14))
	for i in n + 1:
		var x := x0 + (x1 - x0) * float(i) / float(n)
		b.box("iron", Vector3(x - 0.012, y, depth - 0.03), Vector3(x + 0.012, y + 0.9, depth - 0.01), IRON)


## Concrete balcony with a solid parapet (face frame).
static func concrete_balcony(c: BuildingKit.Ctx, x0: float, x1: float, y: float, col: Color, depth := 0.9, rail := Color(0, 0, 0, 0)) -> void:
	var b := c.d
	b.box("concrete", Vector3(x0, y - 0.16, 0.0), Vector3(x1, y, depth), col)
	if rail.a > 0.0:
		b.box("glass", Vector3(x0, y, depth - 0.04), Vector3(x1, y + 1.0, depth), Color.WHITE)
		b.box("steel", Vector3(x0, y + 1.0, depth - 0.06), Vector3(x1, y + 1.05, depth + 0.01), rail)
	else:
		b.box("concrete", Vector3(x0, y, depth - 0.1), Vector3(x1, y + 1.0, depth), col.lightened(0.06))
		b.box("concrete", Vector3(x0, y, 0.0), Vector3(x0 + 0.1, y + 1.0, depth), col.lightened(0.06))
		b.box("concrete", Vector3(x1 - 0.1, y, 0.0), Vector3(x1, y + 1.0, depth), col.lightened(0.06))


# =============================================================================
# Construction sites (stages 0-2) for masonry and modern buildings
# =============================================================================

## Stage 0 stakes, 1 foundation with materials, 2 the structure rising in its
## frame (masonry: half-height walls in scaffolding; concrete/steel: the full
## skeleton of floors and columns). Tall frames get a tower crane. Returns
## true when the building is finished (stage 3) and should be drawn.
static func site(c: BuildingKit.Ctx, x0: float, z0: float, w: float, d: float, height: float, stage: int, era: String, plot: Vector2) -> bool:
	if stage >= 3:
		return true
	if stage == 0:
		BuildingKit._stakes(c, x0, z0, w, d)
		return false
	var b := c.b
	b.box("concrete" if era != "masonry" else "stone", Vector3(x0 - 0.1, -1.0, z0 - 0.1), Vector3(x0 + w + 0.1, 0.35, z0 + d + 0.1),
			CONCRETES[0] if era != "masonry" else c.stone)
	_materials(c, era, plot, stage)
	if stage == 1:
		if era != "masonry":
			# Starter bars sticking out of the slab.
			var n := maxi(2, int(w / 1.6))
			var m := maxi(2, int(d / 1.6))
			for i in n + 1:
				for k in m + 1:
					if i != 0 and i != n and k != 0 and k != m:
						continue
					var p := Vector3(x0 + 0.25 + (w - 0.5) * float(i) / float(n), 0.35, z0 + 0.25 + (d - 0.5) * float(k) / float(m))
					b.box("iron", p + Vector3(-0.03, 0, -0.03), p + Vector3(0.03, 1.1, 0.03), Color(0.35, 0.22, 0.15))
		if height > 14.0:
			crane(c, Vector3(x0 + w + 0.8, 0, z0 + d * 0.3), minf(height * 0.6, 30.0) + 8.0, maxf(w, 10.0))
		return false
	if era == "masonry":
		var hh := minf(height * 0.55, 9.0)
		var col: Color = BRICKS[c.rng.randi_range(0, BRICKS.size() - 1)]
		var t := 0.35
		b.box("brick", Vector3(x0, 0.35, z0), Vector3(x0 + w, hh, z0 + t), col)
		b.box("brick", Vector3(x0, 0.35, z0 + d - t), Vector3(x0 + w * 0.35, hh, z0 + d), col)
		b.box("brick", Vector3(x0 + w * 0.65, 0.35, z0 + d - t), Vector3(x0 + w, hh * 0.8, z0 + d), col)
		b.box("brick", Vector3(x0, 0.35, z0), Vector3(x0 + t, hh * 0.9, z0 + d), col)
		b.box("brick", Vector3(x0 + w - t, 0.35, z0), Vector3(x0 + w, hh, z0 + d), col)
		BuildingKit._scaffold(c, x0, z0 + d, w, hh + 1.0)
		c.top(hh + 1.8)
		return false
	# Concrete / steel skeleton.
	var floors := maxi(1, int(height / 3.2))
	var fh := height / float(floors)
	var steel := era == "steel"
	var col := Color(0.45, 0.5, 0.56) if steel else CONCRETES[2]
	var key := "steel" if steel else "concrete"
	var nx := maxi(1, int(w / 3.5))
	var nz := maxi(1, int(d / 3.5))
	var built := floors if floors <= 4 else int(float(floors) * 0.8)
	for f in built:
		var y := 0.35 + float(f) * fh
		for i in nx + 1:
			for k in nz + 1:
				var p := Vector3(x0 + 0.2 + (w - 0.4) * float(i) / float(nx), y, z0 + 0.2 + (d - 0.4) * float(k) / float(nz))
				b.box(key, p + Vector3(-0.18, 0, -0.18), p + Vector3(0.18, fh - 0.25, 0.18), col)
		b.box(key, Vector3(x0, y + fh - 0.25, z0), Vector3(x0 + w, y + fh, z0 + d), col.lightened(0.05))
	var top_y := 0.35 + float(built) * fh
	# Safety netting / scaffold on the front up to the top deck.
	if not steel and built <= 6:
		BuildingKit._scaffold(c, x0, z0 + d, w, top_y)
	c.top(top_y)
	if height > 10.0:
		crane(c, Vector3(x0 + w + 0.8, 0, z0 + d * 0.3), top_y + 8.0, maxf(w, 10.0))
	return false


## Bricks on pallets, steel beams or sand heaps beside a site.
static func _materials(c: BuildingKit.Ctx, era: String, plot: Vector2, stage: int) -> void:
	var b := c.b
	var p := Vector3(plot.x * 0.15 + 0.3, 0, plot.y - 0.5)
	for i in 3 - mini(stage, 2):
		var q := p + Vector3(float(i) * 1.1, 0, 0)
		b.box("planks", q + Vector3(-0.45, 0, -0.35), q + Vector3(0.45, 0.12, 0.35), Color(0.62, 0.48, 0.3))
		b.box("brick", q + Vector3(-0.4, 0.12, -0.3), q + Vector3(0.4, 0.62, 0.3), BRICKS[i % BRICKS.size()])
	if era != "masonry":
		var s := Vector3(plot.x * 0.75, 0, plot.y - 0.45)
		for k in 3:
			b.box("steel", s + Vector3(-1.2, 0.12 * float(k), -0.08 - 0.2 * float(k)), s + Vector3(1.2, 0.12 * float(k) + 0.12, 0.08 - 0.2 * float(k)), Color(0.45, 0.32, 0.25))


## Lattice tower crane: mast, slewing unit with cab, jib and counter-jib,
## a hook and a red warning light on top (glow).
static func crane(c: BuildingKit.Ctx, p: Vector3, h: float, jib: float) -> void:
	var b := c.b
	var yel := Color(0.92, 0.7, 0.12)
	var m := 0.45
	b.box("concrete", p + Vector3(-1.0, -0.4, -1.0), p + Vector3(1.0, 0.3, 1.0), CONCRETES[2])
	for cx in [-m, m]:
		for cz in [-m, m]:
			b.box("steel", p + Vector3(cx - 0.05, 0.3, cz - 0.05), p + Vector3(cx + 0.05, h, cz + 0.05), yel)
	var y := 0.3
	var k := 0
	while y < h - 1.0:
		var y2 := y + 1.4
		var s := 1.0 if k % 2 == 0 else -1.0
		b.beam("steel", p + Vector3(-m, y, m), p + Vector3(m, y2, m) * Vector3(s, 1, 1), 0.04, yel)
		b.beam("steel", p + Vector3(m, y, -m), p + Vector3(-m, y2, -m) * Vector3(s, 1, 1), 0.04, yel)
		b.beam("steel", p + Vector3(-m, y, -m), p + Vector3(-m, y2, m), 0.04, yel)
		b.beam("steel", p + Vector3(m, y, m), p + Vector3(m, y2, -m), 0.04, yel)
		y = y2
		k += 1
	var top := p + Vector3(0, h, 0)
	b.box("steel", top + Vector3(-0.7, 0, -0.7), top + Vector3(0.7, 0.5, 0.7), yel.darkened(0.1))
	b.box("glass", top + Vector3(0.5, -0.9, 0.3), top + Vector3(1.3, 0.0, 1.0), Color.WHITE)
	b.box("steel", top + Vector3(0.45, 0.0, 0.25), top + Vector3(1.35, 0.1, 1.05), yel)
	# Jib towards -X (over the building), counter-jib towards +X with weights.
	b.beam("steel", top + Vector3(0, 0.6, 0), top + Vector3(-jib, 0.6, 0), 0.5, yel)
	b.beam("steel", top + Vector3(0, 0.6, 0), top + Vector3(jib * 0.35, 0.6, 0), 0.45, yel)
	b.box("concrete", top + Vector3(jib * 0.26, 0.0, -0.4), top + Vector3(jib * 0.35, 0.9, 0.4), CONCRETES[2])
	b.cylinder("steel", top + Vector3(0, 0.5, 0), 0.12, 0.05, 3.0, 4, yel, false)
	b.beam("plain", top + Vector3(0, 3.4, 0), top + Vector3(-jib * 0.95, 0.85, 0), 0.02, Color(0.2, 0.2, 0.2))
	b.beam("plain", top + Vector3(0, 3.4, 0), top + Vector3(jib * 0.34, 0.85, 0), 0.02, Color(0.2, 0.2, 0.2))
	var hx := -jib * 0.6
	b.box("steel", top + Vector3(hx - 0.3, 0.2, -0.2), top + Vector3(hx + 0.3, 0.35, 0.2), Color(0.3, 0.3, 0.3))
	b.beam("plain", top + Vector3(hx, 0.2, 0), top + Vector3(hx, -h * 0.45, 0), 0.02, Color(0.15, 0.15, 0.15))
	b.box("metal", top + Vector3(hx - 0.12, -h * 0.45 - 0.3, -0.06), top + Vector3(hx + 0.12, -h * 0.45, 0.06), Color(0.85, 0.65, 0.1))
	b.box("lamp", top + Vector3(-0.1, 3.5, -0.1), top + Vector3(0.1, 3.7, 0.1), Color(1.0, 0.1, 0.05))
	c.glow(top + Vector3(0, 3.6, 0))
	c.top(top.y + 3.7)
