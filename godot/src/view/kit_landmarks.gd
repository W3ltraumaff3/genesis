class_name KitLandmarks
extends RefCounted
## Procedural stand-ins for the ten stage landmarks (plan §5, graphics.md §8)
## until their Pixal3D model exists (LandmarkModels). Every landmark draws
## stakes (stage 0), a foundation with materials (1), the finished building
## revealed bottom-up to 45 % inside scaffolding (2) and the finished
## building (3). The same scaffolding surrounds a GLB model while it rises.

const T := World.TILE_SIZE
const IDS := ["founders_totem", "stone_circle", "bell_tower", "clock_tower", "cathedral", "observatory", "crystal_palace",
	"radio_tower", "grand_opera", "sky_spire"]
const GOLD := Color(0.95, 0.75, 0.25)
const COPPER := Color(0.4, 0.66, 0.56)


## opts "model_height" > 0: the GLB model is drawn by the view; the kit
## only adds the site around it (foundation, scaffolding up to the revealed
## height `progress` x model height, materials) or the base when finished.
static func build(c: BuildingKit.Ctx, type: String, w: float, d: float, stage: int, opts: Variant) -> void:
	var o: Dictionary = opts if opts is Dictionary else {}
	var mh := float(o.get("model_height", 0.0))
	if mh > 0.0 and stage >= 1:
		var key := "stone" if IDS.find(type) < 5 else "concrete"
		c.b.box(key, Vector3(0.3, -1.0, 0.3), Vector3(w - 0.3, 0.06, d - 0.3), c.stone if key == "stone" else KitParts.CONCRETES[0])
		var podium_h := float(ViewCatalog.landmark_shape(type).get("podium", 0.0))
		if stage < 3:
			var h := mh * reveal_share(float(o.get("progress", 0.5)))
			podium(c, w, d, podium_h, h)
			scaffold(c, w, d, maxf(h + 1.5, 2.5), mh > 25.0)
			BuildingKit._piles(c, w, d - 1.0, stage)
		else:
			podium(c, w, d, podium_h, podium_h)
		c.top(mh)
		return
	if stage == 0:
		BuildingKit._stakes(c, 0.3, 0.3, w - 0.6, d - 0.6)
		return
	if stage == 1:
		foundation(c, type, w, d)
		BuildingKit._piles(c, w, d - 1.0, 1)
		return
	_finished(c, type, w, d)
	_to_height(c, ViewCatalog.landmark_height(type))
	if stage == 2:
		var h := c.height
		var cut := maxf(h * 0.45, 2.0)
		c.b.clip_above(cut)
		c.d.clip_above(cut)
		c.lights.clear()
		c.glows.clear()
		c.smoke.clear()
		c.height = cut
		scaffold(c, w, d, cut, type == "radio_tower" or type == "sky_spire")
		BuildingKit._piles(c, w, d - 1.0, 2)


static func _finished(c: BuildingKit.Ctx, type: String, w: float, d: float) -> void:
	match type:
		"founders_totem": _totem(c, w, d)
		"stone_circle": _stone_circle(c, w, d)
		"bell_tower": _bell_tower(c, w, d)
		"clock_tower": _clock_tower(c, w, d)
		"cathedral": _cathedral(c, w, d)
		"observatory": _observatory(c, w, d)
		"crystal_palace": _crystal_palace(c, w, d)
		"radio_tower": _radio_tower(c, w, d)
		"grand_opera": _grand_opera(c, w, d)
		_: _sky_spire(c, w, d)


## Stretches the finished stand-in to the landmark's height (the GLB model's
## height, ViewCatalog.LANDMARK_SHAPE) with its lights, glows and smoke.
static func _to_height(c: BuildingKit.Ctx, target: float) -> void:
	if target <= 0.0 or c.height <= 0.1:
		return
	var k := target / c.height
	if absf(k - 1.0) < 0.01:
		return
	c.b.stretch_y(k)
	c.d.stretch_y(k)
	for arr: PackedVector3Array in [c.lights, c.glows, c.smoke]:
		for i in arr.size():
			arr[i].y *= k
	for s in c.spinners:
		s["pos"] = Vector3(s["pos"].x, s["pos"].y * k, s["pos"].z)
	c.height = target


## Share of a landmark model shown at construction `progress` (0..1).
static func reveal_share(progress: float) -> float:
	return clampf((progress - 0.08) / 0.9, 0.03, 1.0)


## Stage 1 (and under a rising GLB model): the landmark's foundation.
static func foundation(c: BuildingKit.Ctx, type: String, w: float, d: float) -> void:
	var key := "stone" if IDS.find(type) < 5 else "concrete"
	var col := c.stone if key == "stone" else KitParts.CONCRETES[0]
	c.b.box(key, Vector3(0.4, -1.0, 0.4), Vector3(w - 0.4, 0.35, d - 0.4), col)


## Timber (or steel) scaffolding around the footprint up to `h`, with plank
## decks every 2 m, ladders, and a tower crane for tall builds.
static func scaffold(c: BuildingKit.Ctx, w: float, d: float, h: float, crane: bool) -> void:
	var b := c.b
	var pole := Color(0.66, 0.54, 0.38)
	var deck := Color(0.7, 0.58, 0.4)
	var m := 0.25
	var sides := [[Vector3(m, 0, m), Vector3(w - m, 0, m)], [Vector3(w - m, 0, m), Vector3(w - m, 0, d - m)],
		[Vector3(w - m, 0, d - m), Vector3(m, 0, d - m)], [Vector3(m, 0, d - m), Vector3(m, 0, m)]]
	for sd in sides:
		var a: Vector3 = sd[0]
		var e: Vector3 = sd[1]
		var L := a.distance_to(e)
		var n := maxi(2, ceili(L / 2.2))
		for i in n + 1:
			var p := a.lerp(e, float(i) / float(n))
			b.cylinder("planks", p + Vector3(0, -0.2, 0), 0.06, 0.05, h + 1.2, 5, pole, false)
		var y := 2.0
		while y < h + 0.5:
			b.beam("planks", a + Vector3(0, y, 0), e + Vector3(0, y, 0), 0.08, pole)
			var inward := (Vector3(w * 0.5, 0, d * 0.5) - (a + e) * 0.5).normalized()
			var q0 := a + Vector3(0, y + 0.04, 0)
			var q1 := e + Vector3(0, y + 0.04, 0)
			b.quad_uv("planks", q0, q1, q1 + inward * 0.6, q0 + inward * 0.6, Vector2.ZERO, Vector2(L, 0), Vector2(L, 0.6), Vector2(0, 0.6), deck, Vector3.UP)
			# Diagonal brace on every other level.
			if int(y / 2.0) % 2 == 0:
				b.beam("planks", a + Vector3(0, y - 2.0, 0), a.lerp(e, minf(1.0, 2.2 / L)) + Vector3(0, y, 0), 0.05, pole)
			y += 2.0
	c.top(h + 1.0)
	if crane:
		KitParts.crane(c, Vector3(w + 1.2, 0, d * 0.4), h + 12.0, maxf(w, 10.0))


## The glass podium a landmark model stands on (ViewCatalog.LANDMARK_SHAPE
## "podium" metres; the Grand Opera's shells crown a foyer block), built
## storey by storey up to `upto` while the site rises.
static func podium(c: BuildingKit.Ctx, w: float, d: float, top: float, upto: float) -> void:
	if top <= 0.0:
		return
	var m := 0.3
	var fh := 4.0
	var col := KitParts.CONCRETES[3]
	var y := 0.0
	while y < minf(top, upto) - 0.01:
		var y1 := minf(y + fh, top)
		KitParts.facade_box(c, "f_glass", m, m, w - 2.0 * m, d - 2.0 * m, y, y1 - 0.4, 1.8, Color(0.86, 0.92, 0.96))
		KitParts.band(c, "concrete", m, m, w - 2.0 * m, d - 2.0 * m, y1 - 0.4, 0.4, 0.06, col)
		c.b.box("concrete", Vector3(m + 0.1, y1 - 0.4, m + 0.1), Vector3(w - m - 0.1, y1 - 0.05, d - m - 0.1), col)
		c.top(y1)
		y = y1
	if upto >= top:
		# Entrance canopy on the street front and the roof terrace edge.
		c.b.box("concrete", Vector3(w * 0.25, 3.4, d - m - 0.05), Vector3(w * 0.75, 3.6, d + 0.6), col)
		KitParts.band(c, "concrete", m, m, w - 2.0 * m, d - 2.0 * m, top, 0.9, 0.0, col)
		c.top(top + 0.9)


static func _plinth(c: BuildingKit.Ctx, x0: float, z0: float, x1: float, z1: float, top: float, col: Color) -> void:
	c.b.box("stone", Vector3(x0, -1.0, z0), Vector3(x1, top, z1), col)


# =============================================================================
# The ten landmarks
# =============================================================================

## Founders' Totem: a carved pole with painted bands and wings, the god's
## sign glowing on top, inside a ring of stones around a sacred fire.
static func _totem(c: BuildingKit.Ctx, w: float, d: float) -> void:
	var b := c.b
	var cx := w * 0.5
	var cz := d * 0.5
	# Stone ring and the fire in front of the pole.
	for i in 14:
		var a := TAU * float(i) / 14.0
		var p := Vector3(cx + cos(a) * (w * 0.5 - 0.5), 0, cz + sin(a) * (d * 0.5 - 0.5))
		b.blob("rock", p + Vector3(0, 0.15, 0), Vector3(0.32, 0.28, 0.3), c.stone, c.rng, 0.2)
	var fire := Vector3(cx, 0, cz + 1.4)
	for i in 8:
		var a := TAU * float(i) / 8.0
		b.blob("rock", fire + Vector3(cos(a) * 0.55, 0.1, sin(a) * 0.55), Vector3(0.16, 0.13, 0.15), c.stone.darkened(0.2), c.rng, 0.2)
	b.box("ember", fire + Vector3(-0.3, 0.0, -0.3), fire + Vector3(0.3, 0.08, 0.3), Color.WHITE)
	for i in 5:
		var a := TAU * float(i) / 5.0
		b.beam("planks", fire + Vector3(cos(a) * 0.4, 0.05, sin(a) * 0.4), fire + Vector3(0, 0.75, 0), 0.08, Color(0.4, 0.28, 0.18))
	c.glow(fire + Vector3(0, 0.6, 0))
	c.smoke.append(fire + Vector3(0, 1.2, 0))
	# The pole: carved sections in alternating radii and colours.
	var y := 0.0
	var paints := [Color(0.62, 0.22, 0.14), Color(0.9, 0.78, 0.45), Color(0.18, 0.32, 0.45), Color(0.55, 0.4, 0.25)]
	for k in 7:
		var r := 0.32 if k % 2 == 0 else 0.4
		var h := 0.9 if k % 2 == 0 else 0.6
		b.cylinder("timber", Vector3(cx, y, cz), r, r * 0.92, h, 10, paints[k % 4], true, true)
		if k % 2 == 1:
			# A carved face: eyes and a beak.
			b.box("plain", Vector3(cx - 0.18, y + 0.32, cz + r - 0.02), Vector3(cx - 0.06, y + 0.42, cz + r + 0.03), Color(0.95, 0.92, 0.8))
			b.box("plain", Vector3(cx + 0.06, y + 0.32, cz + r - 0.02), Vector3(cx + 0.18, y + 0.42, cz + r + 0.03), Color(0.95, 0.92, 0.8))
			b.obox("timber", Vector3(cx, y + 0.2, cz + r + 0.12), Vector3(0.14, 0.12, 0.3), paints[(k + 2) % 4], 0.0, 0.4)
		y += h
	# Wings.
	for s in [-1.0, 1.0]:
		for f in 4:
			var fy := y - 0.9 + float(f) * 0.12
			b.obox("planks", Vector3(cx + s * (0.9 + float(f) * 0.1), fy, cz), Vector3(1.3 - float(f) * 0.15, 0.1, 0.12), paints[f % 4], 0.0, 0.0, s * (0.25 + float(f) * 0.08))
	b.cylinder("timber", Vector3(cx, y, cz), 0.25, 0.08, 0.7, 8, paints[2])
	b.blob("ember", Vector3(cx, y + 1.0, cz), Vector3(0.3, 0.3, 0.3), Color.WHITE)
	c.glow(Vector3(cx, y + 1.0, cz))
	# Ribbons on stakes around the ring.
	for i in 4:
		var a := TAU * float(i) / 4.0 + PI * 0.25
		var p := Vector3(cx + cos(a) * (w * 0.5 - 0.9), 0, cz + sin(a) * (d * 0.5 - 0.9))
		b.box("timber", p + Vector3(-0.04, 0, -0.04), p + Vector3(0.04, 1.9, 0.04), Color(0.45, 0.32, 0.2))
		b.box("cloth", p + Vector3(0.04, 1.2, -0.01), p + Vector3(0.34, 1.85, 0.01), BuildingKit.CLOTHS[i][0])
	c.top(y + 1.4)


## Stone Circle: standing stones and trilithons around an altar.
static func _stone_circle(c: BuildingKit.Ctx, w: float, d: float) -> void:
	var b := c.b
	var cx := w * 0.5
	var cz := d * 0.5
	var r := minf(w, d) * 0.5 - 1.0
	var grey := Color(0.66, 0.65, 0.6)
	b.cylinder("plain", Vector3(cx, -0.05, cz), r + 0.9, r + 0.9, 0.08, 20, Color(0.36, 0.46, 0.22), true, true)
	var n := 12
	for i in n:
		var a := TAU * float(i) / float(n)
		var p := Vector3(cx + cos(a) * r, 0, cz + sin(a) * r)
		var tall := c.rng.randf_range(2.4, 3.2)
		var col := grey.darkened(c.rng.randf() * 0.2)
		b.obox("stone", p + Vector3(0, tall * 0.5 - 0.3, 0), Vector3(0.75, tall + 0.6, 0.45), col, -a + PI * 0.5, c.rng.randf_range(-0.06, 0.06))
		if i % 3 == 0:
			# Trilithon lintel to the next stone.
			var a2 := TAU * float(i + 1) / float(n)
			var p2 := Vector3(cx + cos(a2) * r, 0, cz + sin(a2) * r)
			b.beam("stone", p + Vector3(0, 2.75, 0), p2 + Vector3(0, 2.75, 0), 0.5, grey.darkened(0.1))
	# Inner horseshoe of smaller stones and the altar.
	for i in 5:
		var a := PI * 0.75 + PI * 1.5 * float(i) / 4.0
		var p := Vector3(cx + cos(a) * r * 0.5, 0, cz + sin(a) * r * 0.5)
		b.obox("stone", p + Vector3(0, 0.7, 0), Vector3(0.5, 1.8, 0.35), grey.lightened(0.05), -a)
	b.box("stone", Vector3(cx - 0.9, -0.2, cz - 0.45), Vector3(cx + 0.9, 0.55, cz + 0.45), grey.darkened(0.15))
	for i in 3:
		var p := Vector3(cx - 0.5 + float(i) * 0.5, 0.55, cz + 0.2)
		b.cylinder("plain", p, 0.05, 0.05, 0.2, 5, Color(0.95, 0.92, 0.8))
		b.blob("ember", p + Vector3(0, 0.25, 0), Vector3(0.03, 0.05, 0.03), Color.WHITE)
	c.glow(Vector3(cx, 0.9, cz + 0.2))
	BuildingKit._flower_clump(c, Vector3(cx + 1.3, 0, cz + 1.0), 0.3, 4)
	c.top(3.2)


## Timber Bell Tower: stone base, tapering timber frame with braces, an open
## belfry with the bell, a shingled spire.
static func _bell_tower(c: BuildingKit.Ctx, w: float, d: float) -> void:
	var b := c.b
	var cx := w * 0.5
	var cz := d * 0.5
	var base := minf(w, d) * 0.5 - 0.6
	_plinth(c, cx - base - 0.3, cz - base - 0.3, cx + base + 0.3, cz + base + 0.3, 0.8, c.stone)
	var h := 11.0
	var top := base * 0.65
	var legs := [Vector3(-1, 0, -1), Vector3(1, 0, -1), Vector3(1, 0, 1), Vector3(-1, 0, 1)]
	var wood := c.timber.lightened(0.05)
	for l in legs:
		b.beam("timber", Vector3(cx, 0.8, cz) + l * base, Vector3(cx, h, cz) + l * top, 0.28, wood)
	var y := 0.8
	while y < h - 3.0:
		var y2 := y + 2.4
		var r0 := lerpf(base, top, (y - 0.8) / (h - 0.8))
		var r1 := lerpf(base, top, (y2 - 0.8) / (h - 0.8))
		for i in 4:
			var la: Vector3 = legs[i]
			var lb: Vector3 = legs[(i + 1) % 4]
			b.beam("timber", Vector3(cx, y, cz) + la * r0, Vector3(cx, y2, cz) + lb * r1, 0.16, wood)
			b.beam("timber", Vector3(cx, y, cz) + lb * r0, Vector3(cx, y2, cz) + la * r1, 0.16, wood)
			b.beam("timber", Vector3(cx, y2, cz) + la * r1, Vector3(cx, y2, cz) + lb * r1, 0.2, wood)
		y = y2
	# Boarded lower belfry walls, open arches above, the bell.
	var by := h - 3.4
	b.box("planks", Vector3(cx - top - 0.1, by - 1.2, cz - top - 0.1), Vector3(cx + top + 0.1, by, cz + top + 0.1), Color(0.5, 0.36, 0.22))
	b.box("planks", Vector3(cx - top - 0.15, by, cz - top - 0.15), Vector3(cx + top + 0.15, by + 0.15, cz + top + 0.15), wood)
	b.cylinder("metal", Vector3(cx, h - 2.4, cz), 0.6, 0.28, 0.95, 12, Color(0.78, 0.58, 0.25))
	b.box("timber", Vector3(cx - top, h - 1.4, cz - 0.08), Vector3(cx + top, h - 1.25, cz + 0.08), wood)
	b.box("planks", Vector3(cx - top - 0.3, h - 0.15, cz - top - 0.3), Vector3(cx + top + 0.3, h, cz + top + 0.3), wood)
	# Spire.
	var apex := Vector3(cx, h + 5.0, cz)
	var cs := [Vector3(cx - top - 0.4, h, cz - top - 0.4), Vector3(cx + top + 0.4, h, cz - top - 0.4), Vector3(cx + top + 0.4, h, cz + top + 0.4), Vector3(cx - top - 0.4, h, cz + top + 0.4)]
	for i in 4:
		var a: Vector3 = cs[i]
		var e: Vector3 = cs[(i + 1) % 4]
		var mid := (a + e) * 0.5
		b.tri_n("roof", a, e, apex, c.roof.darkened(0.1), (mid - Vector3(cx, mid.y, cz)).normalized() + Vector3(0, 0.3, 0),
				Vector2(0, 5.2), Vector2(a.distance_to(e), 5.2), Vector2(a.distance_to(e) * 0.5, 0))
	b.beam("metal", apex, apex + Vector3(0, 1.0, 0), 0.06, GOLD)
	b.blob("metal", apex + Vector3(0, 1.05, 0), Vector3(0.12, 0.12, 0.12), GOLD)
	BuildingKit._lantern_box(c, Vector3(cx - base - 0.2, 0.8, cz + base + 0.35))
	c.top(apex.y + 1.2)


## Market Clock Tower: square stone shaft with string courses, lit clock
## faces on four sides, an open lantern stage and a copper spire.
static func _clock_tower(c: BuildingKit.Ctx, w: float, d: float) -> void:
	var b := c.b
	var cx := w * 0.5
	var cz := d * 0.5
	var s := minf(w, d) * 0.5 - 1.2
	var stone := Color(0.78, 0.72, 0.6)
	_plinth(c, cx - s - 0.6, cz - s - 0.6, cx + s + 0.6, cz + s + 0.6, 0.6, stone.darkened(0.15))
	var h := 18.0
	b.box("ashlar", Vector3(cx - s, 0.6, cz - s), Vector3(cx + s, h, cz + s), stone, 0.85)
	for y in [4.5, 9.0, 13.0]:
		b.box("ashlar", Vector3(cx - s - 0.1, y, cz - s - 0.1), Vector3(cx + s + 0.1, y + 0.25, cz + s + 0.1), stone.lightened(0.08))
	b.box("ashlar", Vector3(cx - s - 0.25, h, cz - s - 0.25), Vector3(cx + s + 0.25, h + 0.35, cz + s + 0.25), stone.lightened(0.1))
	for f in 4:
		var yaw := PI * 0.5 * float(f)
		var out := Vector3(sin(yaw), 0, cos(yaw))
		c.push(Vector3(cx, 0, cz) + out * s, yaw)
		# Clock face with hands, lit at night.
		var saved := b.xform
		b.xform = saved * Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, h - 2.4, 0.02))
		b.cylinder("ashlar", Vector3.ZERO, 1.05, 1.05, 0.12, 16, stone.lightened(0.15))
		b.cylinder("lamp", Vector3(0, 0.12, 0), 0.92, 0.92, 0.02, 16, Color(0.98, 0.94, 0.8))
		b.xform = saved
		b.beam("metal", Vector3(0, h - 2.4, 0.18), Vector3(0.0, h - 1.75, 0.18), 0.06, Color(0.1, 0.1, 0.1))
		b.beam("metal", Vector3(0, h - 2.4, 0.18), Vector3(0.45, h - 2.6, 0.18), 0.06, Color(0.1, 0.1, 0.1))
		c.light(Vector3(0, h - 2.4, 1.0))
		# Tall slit windows and the door (front).
		for y in [5.5, 9.8]:
			b.quad("glass", Vector3(-0.25, y + 2.0, 0.02), Vector3(0.25, y + 2.0, 0.02), Vector3(0.25, y, 0.02), Vector3(-0.25, y, 0.02), Color.WHITE, Vector2.ZERO, Vector2(0.5, 2.0))
		if f == 0:
			b.box("planks", Vector3(-0.6, 0.6, -0.04), Vector3(0.6, 3.2, 0.02), c.door)
			b.box("ashlar", Vector3(-0.85, 3.2, -0.02), Vector3(0.85, 3.6, 0.15), stone.lightened(0.1))
			c.light(Vector3(0, 3.0, 1.0))
		c.pop()
	# Open lantern stage on columns, then the copper spire.
	var ly := h + 0.35
	for p in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		b.cylinder("ashlar", Vector3(cx + p.x * (s - 0.3), ly, cz + p.y * (s - 0.3)), 0.22, 0.22, 2.6, 8, stone)
	b.cylinder("metal", Vector3(cx, ly + 0.6, cz), 0.55, 0.3, 0.9, 10, Color(0.78, 0.58, 0.25))
	b.box("ashlar", Vector3(cx - s - 0.15, ly + 2.6, cz - s - 0.15), Vector3(cx + s + 0.15, ly + 2.95, cz + s + 0.15), stone.lightened(0.08))
	var apex := Vector3(cx, ly + 9.0, cz)
	var base := ly + 2.95
	var cs := [Vector3(cx - s, base, cz - s), Vector3(cx + s, base, cz - s), Vector3(cx + s, base, cz + s), Vector3(cx - s, base, cz + s)]
	for i in 4:
		var a: Vector3 = cs[i]
		var e: Vector3 = cs[(i + 1) % 4]
		var mid := (a + e) * 0.5
		b.tri_n("copper", a, e, apex, COPPER, (mid - Vector3(cx, mid.y, cz)).normalized() + Vector3(0, 0.25, 0),
				Vector2(0, 6), Vector2(a.distance_to(e), 6), Vector2(a.distance_to(e) * 0.5, 0))
	b.beam("metal", apex, apex + Vector3(0, 1.4, 0), 0.07, GOLD)
	b.blob("metal", apex + Vector3(0, 0.6, 0), Vector3(0.2, 0.2, 0.2), GOLD)
	# Market lamps at the corners of the plinth.
	KitParts.street_lamp(c, Vector3(0.6, 0, d - 0.6))
	KitParts.street_lamp(c, Vector3(w - 0.6, 0, d - 0.6))
	c.top(apex.y + 1.4)


## Cathedral: a gothic nave with aisles, tall lancet windows, buttresses and
## a steep slate roof, a rose window between two west towers with spires at
## the front, a polygonal apse at the back.
static func _cathedral(c: BuildingKit.Ctx, w: float, d: float) -> void:
	var b := c.b
	var stone := Color(0.8, 0.76, 0.66).darkened(c.rng.randf() * 0.08)
	var nave_w := w * 0.42
	var nx0 := (w - nave_w) * 0.5
	var z0 := 2.6
	var zf := d - 3.6
	var nave_h := 13.0
	var aisle_h := 7.0
	_plinth(c, 0.3, 0.3, w - 0.3, d - 0.3, 0.6, stone.darkened(0.15))
	# Aisles with lean-to roofs.
	for s in [-1.0, 1.0]:
		var ax0: float = 0.8 if s < 0.0 else nx0 + nave_w
		var ax1: float = nx0 if s < 0.0 else w - 0.8
		b.box("ashlar", Vector3(ax0, 0.6, z0), Vector3(ax1, aisle_h, zf), stone, 0.85)
		var outer: float = ax0 if s < 0.0 else ax1
		var inner: float = ax1 if s < 0.0 else ax0
		b.quad_uv("slate", Vector3(outer - s * 0.3, aisle_h - 0.2, z0), Vector3(outer - s * 0.3, aisle_h - 0.2, zf), Vector3(inner, aisle_h + 2.2, zf), Vector3(inner, aisle_h + 2.2, z0),
				Vector2.ZERO, Vector2(zf - z0, 0), Vector2(zf - z0, 3), Vector2(0, 3), KitParts.SLATE, Vector3(-s, 1, 0))
		# Lancet windows and buttresses with pinnacles along the aisle.
		var n := 5
		for i in n:
			var z := z0 + (zf - z0) * (float(i) + 0.5) / float(n)
			var face := Vector3(outer, 0, z)
			c.push(face, -PI * 0.5 if s < 0.0 else PI * 0.5)
			b.quad("glass", Vector3(-0.45, 5.6, 0.02), Vector3(0.45, 5.6, 0.02), Vector3(0.45, 2.0, 0.02), Vector3(-0.45, 2.0, 0.02), Color.WHITE, Vector2.ZERO, Vector2(0.9, 3.6))
			b.tri("glass", Vector3(-0.45, 5.6, 0.02), Vector3(0.0, 6.3, 0.02), Vector3(0.45, 5.6, 0.02), Color.WHITE)
			c.light(Vector3(0, 3.8, 1.0))
			c.pop()
			var bz := z0 + (zf - z0) * float(i) / float(n)
			var bx0: float = outer - 0.6 if s < 0.0 else outer - 0.1
			b.box("ashlar", Vector3(bx0, 0.6, bz - 0.3), Vector3(bx0 + 0.7, aisle_h + 0.6, bz + 0.3), stone.darkened(0.05))
			b.cylinder("ashlar", Vector3(outer, aisle_h + 0.6, bz), 0.22, 0.02, 1.6, 4, stone.lightened(0.05))
			# Flying buttress to the nave wall.
			b.beam("ashlar", Vector3(outer, aisle_h + 0.2, bz), Vector3(inner, nave_h - 1.6, bz), 0.32, stone)
	# Nave with clerestory windows and a steep roof.
	b.box("ashlar", Vector3(nx0, 0.6, z0), Vector3(nx0 + nave_w, nave_h, zf), stone, 0.85)
	for s in [-1.0, 1.0]:
		var x: float = nx0 if s < 0.0 else nx0 + nave_w
		for i in 5:
			var z := z0 + (zf - z0) * (float(i) + 0.5) / 5.0
			c.push(Vector3(x, 0, z), -PI * 0.5 if s < 0.0 else PI * 0.5)
			b.quad("glass", Vector3(-0.4, nave_h - 1.2, 0.02), Vector3(0.4, nave_h - 1.2, 0.02), Vector3(0.4, aisle_h + 2.6, 0.02), Vector3(-0.4, aisle_h + 2.6, 0.02), Color.WHITE)
			c.pop()
	BuildingKit._hexa(c, "slate", [Vector3(nx0 - 0.3, nave_h, z0), Vector3(nx0 + nave_w + 0.3, nave_h, z0), Vector3(nx0 + nave_w + 0.3, nave_h, zf), Vector3(nx0 - 0.3, nave_h, zf),
		Vector3(nx0 + nave_w * 0.5 - 0.05, nave_h + nave_w * 0.85, z0), Vector3(nx0 + nave_w * 0.5 + 0.05, nave_h + nave_w * 0.85, z0), Vector3(nx0 + nave_w * 0.5 + 0.05, nave_h + nave_w * 0.85, zf), Vector3(nx0 + nave_w * 0.5 - 0.05, nave_h + nave_w * 0.85, zf)],
		KitParts.SLATE)
	# Crossing spire (flèche).
	var fl := Vector3(w * 0.5, nave_h + nave_w * 0.85, (z0 + zf) * 0.5)
	b.cylinder("copper", fl, 0.6, 0.02, 7.0, 8, COPPER)
	# Apse at the back.
	var ac := Vector3(w * 0.5, 0.6, z0)
	for i in 5:
		var a0 := PI + PI * float(i) / 5.0
		var a1 := PI + PI * float(i + 1) / 5.0
		var p0 := ac + Vector3(cos(a0), 0, sin(a0)) * nave_w * 0.5
		var p1 := ac + Vector3(cos(a1), 0, sin(a1)) * nave_w * 0.5
		BuildingKit._hexa(c, "ashlar", [ac, p0, p1, ac + (p1 - ac) * 0.01, ac + Vector3(0, nave_h - 1.5, 0), p0 + Vector3(0, nave_h - 1.5, 0), p1 + Vector3(0, nave_h - 1.5, 0), ac + (p1 - ac) * 0.01 + Vector3(0, nave_h - 1.5, 0)], stone)
	b.cylinder("slate", ac + Vector3(0, nave_h - 1.5, 0), nave_w * 0.55, 0.05, 3.5, 10, KitParts.SLATE, false)
	# West front: two towers with spires and the rose window between them.
	var tw := (w - nave_w) * 0.5 - 0.2
	var th := 22.0
	for s in [0, 1]:
		var tx0: float = 0.5 if s == 0 else w - 0.5 - tw
		b.box("ashlar", Vector3(tx0, 0.6, zf - 0.5), Vector3(tx0 + tw, th, d - 0.8), stone, 0.85)
		for y in [7.0, 14.0, th]:
			b.box("ashlar", Vector3(tx0 - 0.12, y - 0.3, zf - 0.62), Vector3(tx0 + tw + 0.12, y, d - 0.68), stone.lightened(0.08))
		c.push(Vector3(tx0 + tw * 0.5, 0, d - 0.8))
		# Pointed belfry opening with louvres.
		b.quad("plain", Vector3(-0.38, th - 2.2, 0.02), Vector3(0.38, th - 2.2, 0.02), Vector3(0.38, th - 4.4, 0.02), Vector3(-0.38, th - 4.4, 0.02), Color(0.1, 0.08, 0.07))
		b.tri("plain", Vector3(-0.38, th - 2.2, 0.02), Vector3(0.0, th - 1.6, 0.02), Vector3(0.38, th - 2.2, 0.02), Color(0.1, 0.08, 0.07))
		for k in 4:
			b.box("planks", Vector3(-0.36, th - 4.2 + float(k) * 0.5, 0.0), Vector3(0.36, th - 4.1 + float(k) * 0.5, 0.08), Color(0.35, 0.27, 0.2))
		b.quad("glass", Vector3(-0.35, 11.5, 0.02), Vector3(0.35, 11.5, 0.02), Vector3(0.35, 8.0, 0.02), Vector3(-0.35, 8.0, 0.02), Color.WHITE)
		c.light(Vector3(0, 9.5, 1.0))
		c.pop()
		var sx := tx0 + tw * 0.5
		var sz := (zf - 0.5 + d - 0.8) * 0.5
		var r := tw * 0.5 + 0.1
		b.cylinder("slate", Vector3(sx, th, sz), r, 0.03, 10.0, 8, KitParts.SLATE.darkened(0.1), false)
		for k in 4:
			var a := TAU * float(k) / 4.0 + PI * 0.25
			b.cylinder("ashlar", Vector3(sx + cos(a) * r, th, sz + sin(a) * r), 0.18, 0.02, 2.2, 4, stone)
		b.beam("metal", Vector3(sx, th + 10.0, sz), Vector3(sx, th + 11.2, sz), 0.07, GOLD)
	# Facade between the towers: portal, rose window, gable.
	c.push(Vector3(w * 0.5, 0, d - 1.0))
	var pw := nave_w * 0.5
	b.box("ashlar", Vector3(-pw, 0.6, -2.4), Vector3(pw, nave_h + 0.5, 0.2), stone, 0.85)
	b.box("planks", Vector3(-1.0, 0.6, 0.18), Vector3(1.0, 4.4, 0.24), c.door.darkened(0.2))
	for k in 4:
		var ins := 0.25 + 0.22 * float(k)
		b.beam("ashlar", Vector3(-1.0 - ins, 4.4, 0.22 + float(3 - k) * 0.08), Vector3(0.0, 5.8 + ins * 0.8, 0.22 + float(3 - k) * 0.08), 0.2, stone.lightened(0.06))
		b.beam("ashlar", Vector3(1.0 + ins, 4.4, 0.22 + float(3 - k) * 0.08), Vector3(0.0, 5.8 + ins * 0.8, 0.22 + float(3 - k) * 0.08), 0.2, stone.lightened(0.06))
	var saved := b.xform
	b.xform = saved * Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 9.4, 0.2))
	b.cylinder("ashlar", Vector3.ZERO, 2.0, 2.0, 0.15, 20, stone.lightened(0.1))
	b.cylinder("glass", Vector3(0, 0.15, 0), 1.7, 1.7, 0.02, 20, Color.WHITE)
	b.xform = saved
	for k in 8:
		var a := TAU * float(k) / 8.0
		b.beam("ashlar", Vector3(0, 9.4, 0.38), Vector3(cos(a) * 1.7, 9.4 + sin(a) * 1.7, 0.38), 0.08, stone.lightened(0.1))
	b.box("lamp", Vector3(-0.15, 9.25, 0.36), Vector3(0.15, 9.55, 0.4), Color(0.9, 0.5, 0.3))
	c.light(Vector3(0, 9.4, 1.6))
	c.light(Vector3(0, 3.0, 1.4))
	c.pop()
	for s in 3:
		b.box("ashlar", Vector3(w * 0.5 - 3.0, -0.4, d - 0.8), Vector3(w * 0.5 + 3.0, 0.6 - float(s) * 0.2, d - 0.5 + float(s) * 0.3), stone.darkened(0.05))
	c.top(th + 11.2)


## Observatory: a round drum with pilasters under a copper dome with an open
## slit and the telescope, beside a small stone wing.
static func _observatory(c: BuildingKit.Ctx, w: float, d: float) -> void:
	var b := c.b
	var stone := Color(0.82, 0.78, 0.68)
	var cx := w * 0.5
	var cz := d * 0.45
	var r := minf(w, d) * 0.3
	_plinth(c, 0.4, 0.4, w - 0.4, d - 0.4, 0.8, stone.darkened(0.15))
	# Wing at the front with the entrance.
	b.box("ashlar", Vector3(cx - r * 1.2, 0.8, cz), Vector3(cx + r * 1.2, 5.0, d - 1.0), stone, 0.85)
	b.box("ashlar", Vector3(cx - r * 1.2 - 0.1, 5.0, cz - 0.1), Vector3(cx + r * 1.2 + 0.1, 5.4, d - 0.9), stone.lightened(0.08))
	c.push(Vector3(cx, 0, d - 1.0))
	KitParts.door(c, 0.0, 0.8, c.door.darkened(0.2), stone.lightened(0.1), true, 1.2, 2.6)
	for x in [-2.2, 2.2]:
		BuildingKit._window(c, x, 1.8, 0.8, 1.8, false, false, true)
	c.pop()
	# Drum and dome.
	b.cylinder("ashlar", Vector3(cx, 0.8, cz), r, r, 6.0, 16, stone, false, true)
	for k in 8:
		var a := TAU * float(k) / 8.0
		b.box("ashlar", Vector3(cx + cos(a) * r - 0.2, 0.8, cz + sin(a) * r - 0.2), Vector3(cx + cos(a) * r + 0.2, 6.8, cz + sin(a) * r + 0.2), stone.lightened(0.05))
	b.cylinder("ashlar", Vector3(cx, 6.8, cz), r + 0.3, r + 0.3, 0.4, 16, stone.lightened(0.1), true, true)
	var rings := 6
	for i in rings:
		var a0 := PI * 0.5 * float(i) / float(rings)
		var a1 := PI * 0.5 * float(i + 1) / float(rings)
		b.cylinder("copper", Vector3(cx, 7.2 + sin(a0) * r, cz), cos(a0) * r, cos(a1) * r, (sin(a1) - sin(a0)) * r, 16, COPPER, i == rings - 1, true)
	# Observation slit and the telescope tube.
	b.box("plain", Vector3(cx - 0.35, 7.3, cz), Vector3(cx + 0.35, 7.2 + r * 1.02, cz + r + 0.05), Color(0.08, 0.08, 0.1))
	b.beam("metal", Vector3(cx, 7.6, cz), Vector3(cx, 7.2 + r * 1.15, cz + r * 0.7), 0.4, Color(0.75, 0.6, 0.3))
	c.glow(Vector3(cx, 7.6, cz + r * 0.5))
	c.top(7.2 + r * 1.2)


## Crystal Palace: a cast-iron and glass exhibition hall with a barrel-vaulted
## nave and a taller transept, iron ribs over the glass, flags on top.
static func _crystal_palace(c: BuildingKit.Ctx, w: float, d: float) -> void:
	var b := c.b
	var iron := Color(0.85, 0.86, 0.84)
	b.box("ashlar", Vector3(0.3, -0.6, 0.6), Vector3(w - 0.3, 0.6, d - 0.6), Color(0.76, 0.72, 0.64))
	var z0 := 1.0
	var z1 := d - 1.0
	var wall_h := 5.0
	# Glass walls on an iron grid.
	b.box("glass", Vector3(0.6, 0.6, z0), Vector3(w - 0.6, wall_h, z1), Color.WHITE)
	var n := int((w - 1.2) / 1.2)
	for i in n + 1:
		var x := 0.6 + (w - 1.2) * float(i) / float(n)
		for z in [z0, z1]:
			b.box("iron", Vector3(x - 0.06, 0.6, z - 0.06), Vector3(x + 0.06, wall_h, z + 0.06), iron)
	for y in [0.6, 2.8, wall_h]:
		for z in [z0, z1]:
			b.box("iron", Vector3(0.6, y - 0.06, z - 0.07), Vector3(w - 0.6, y + 0.08, z + 0.07), iron)
	# Barrel vault over the nave (along X).
	var r := (z1 - z0) * 0.5
	var segs := 8
	for i in segs:
		var a0 := PI * float(i) / float(segs)
		var a1 := PI * float(i + 1) / float(segs)
		var p0 := Vector3(0, wall_h + sin(a0) * r * 0.7, z0 + r - cos(a0) * r)
		var p1 := Vector3(0, wall_h + sin(a1) * r * 0.7, z0 + r - cos(a1) * r)
		b.quad_uv("glass", p0 + Vector3(0.6, 0, 0), p0 + Vector3(w - 0.6, 0, 0), p1 + Vector3(w - 0.6, 0, 0), p1 + Vector3(0.6, 0, 0),
				Vector2.ZERO, Vector2(w, 0), Vector2(w, 1), Vector2(0, 1), Color.WHITE, (p0 + p1) * 0.5 - Vector3(0, wall_h, z0 + r))
		for k in range(0, n + 1, 2):
			var x := 0.6 + (w - 1.2) * float(k) / float(n)
			b.beam("iron", p0 + Vector3(x, 0.05, 0), p1 + Vector3(x, 0.05, 0), 0.1, iron)
	# End walls of the vault (glass fans).
	for x in [0.6, w - 0.6]:
		for i in segs:
			var a0 := PI * float(i) / float(segs)
			var a1 := PI * float(i + 1) / float(segs)
			b.tri_n("glass", Vector3(x, wall_h, z0 + r), Vector3(x, wall_h + sin(a0) * r * 0.7, z0 + r - cos(a0) * r), Vector3(x, wall_h + sin(a1) * r * 0.7, z0 + r - cos(a1) * r),
					Color.WHITE, Vector3(1 if x > w * 0.5 else -1, 0, 0))
	# Taller transept across the middle.
	var tx := w * 0.5
	var tw := 2.6
	var tr := (d - 0.4) * 0.5
	b.box("glass", Vector3(tx - tw, 0.6, 0.4), Vector3(tx + tw, wall_h + 2.0, d - 0.4), Color.WHITE)
	for i in segs:
		var a0 := PI * float(i) / float(segs)
		var a1 := PI * float(i + 1) / float(segs)
		var p0 := Vector3(tx + cos(a0) * tw, wall_h + 2.0 + sin(a0) * tw, 0.4)
		var p1 := Vector3(tx + cos(a1) * tw, wall_h + 2.0 + sin(a1) * tw, 0.4)
		b.quad_uv("glass", p0, p1, p1 + Vector3(0, 0, d - 0.8), p0 + Vector3(0, 0, d - 0.8), Vector2.ZERO, Vector2(1, 0), Vector2(1, d), Vector2(0, d), Color.WHITE,
				(p0 + p1) * 0.5 - Vector3(tx, wall_h + 2.0, 0.4))
		for z in [0.4, d * 0.5, d - 0.4]:
			b.beam("iron", p0 + Vector3(0, 0.05, z - 0.4), p1 + Vector3(0, 0.05, z - 0.4), 0.12, iron)
		b.tri_n("glass", Vector3(tx, wall_h + 2.0, d - 0.4), p0 + Vector3(0, 0, d - 0.8), p1 + Vector3(0, 0, d - 0.8), Color.WHITE, Vector3(0, 0, 1))
	var _tr := tr
	for x in [tx - tw, tx + tw]:
		b.box("iron", Vector3(x - 0.08, 0.6, d - 0.48), Vector3(x + 0.08, wall_h + 2.0, d - 0.32), iron)
	# Entrance, flags.
	c.push(Vector3(tx, 0, d - 0.4))
	b.box("iron", Vector3(-1.4, 0.6, 0.0), Vector3(1.4, 3.6, 0.12), iron)
	b.box("planks", Vector3(-1.1, 0.6, 0.12), Vector3(1.1, 3.2, 0.16), Color(0.25, 0.3, 0.35))
	c.light(Vector3(0, 2.8, 1.0))
	c.pop()
	for x in [tx - tw, tx + tw, 1.0, w - 1.0]:
		var top := wall_h + 2.0 + tw if absf(x - tx) < tw + 0.1 else wall_h + r * 0.7
		var fz := d * 0.5 if absf(x - tx) < tw + 0.1 else z0 + r
		b.cylinder("iron", Vector3(x, top - 0.3, fz), 0.05, 0.04, 3.0, 5, iron, false)
		b.box("cloth", Vector3(x + 0.05, top + 1.8, fz - 0.01), Vector3(x + 1.0, top + 2.6, fz + 0.01), BuildingKit.CLOTHS[c.rng.randi_range(0, 3)][0])
	for i in 6:
		c.light(Vector3(w * float(i + 1) / 7.0, 2.6, d - 0.2))
	c.top(wall_h + 2.0 + tw + 2.7)


## Radio Tower: a red-and-white steel lattice mast with platforms, antennas
## and warning lights, a transmitter house at its foot.
static func _radio_tower(c: BuildingKit.Ctx, w: float, d: float) -> void:
	var b := c.b
	var cx := w * 0.5
	var cz := d * 0.45
	var h := 64.0
	var base := minf(w, d) * 0.5 - 0.8
	var red := Color(0.8, 0.18, 0.12)
	var white := Color(0.92, 0.92, 0.9)
	for p in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		b.box("concrete", Vector3(cx + p.x * base - 0.5, -0.4, cz + p.y * base - 0.5), Vector3(cx + p.x * base + 0.5, 0.4, cz + p.y * base + 0.5), KitParts.CONCRETES[0])
	var legs := [Vector3(-1, 0, -1), Vector3(1, 0, -1), Vector3(1, 0, 1), Vector3(-1, 0, 1)]
	var y := 0.4
	var k := 0
	var sec := 4.0
	while y < h - 0.1:
		var y2 := minf(y + sec, h)
		var t0 := pow((y - 0.4) / h, 0.6)
		var t1 := pow((y2 - 0.4) / h, 0.6)
		var r0 := lerpf(base, 0.35, t0)
		var r1 := lerpf(base, 0.35, t1)
		var col := red if (k / 2) % 2 == 0 else white
		for i in 4:
			var la: Vector3 = legs[i]
			var lb: Vector3 = legs[(i + 1) % 4]
			b.beam("steel", Vector3(cx, y, cz) + la * r0, Vector3(cx, y2, cz) + la * r1, 0.12, col)
			b.beam("steel", Vector3(cx, y, cz) + la * r0, Vector3(cx, y2, cz) + lb * r1, 0.05, col)
			b.beam("steel", Vector3(cx, y2, cz) + la * r1, Vector3(cx, y2, cz) + lb * r1, 0.06, col)
		if k == 6 or k == 11:
			b.box("steel", Vector3(cx - r1 - 0.5, y2 - 0.1, cz - r1 - 0.5), Vector3(cx + r1 + 0.5, y2 + 0.05, cz + r1 + 0.5), white.darkened(0.2))
			for i in 4:
				var a := TAU * float(i) / 4.0
				c.d.cylinder("steel", Vector3(cx + cos(a) * (r1 + 0.3), y2, cz + sin(a) * (r1 + 0.3)), 0.25, 0.25, 0.9, 8, white)
			b.box("lamp", Vector3(cx - 0.12, y2 + 0.05, cz + r1 + 0.4), Vector3(cx + 0.12, y2 + 0.3, cz + r1 + 0.6), Color(1.0, 0.12, 0.06))
			c.glow(Vector3(cx, y2 + 0.2, cz + r1 + 0.5))
		y = y2
		k += 1
	b.cylinder("steel", Vector3(cx, h, cz), 0.12, 0.04, 8.0, 6, white, false)
	b.box("lamp", Vector3(cx - 0.15, h + 8.0, cz - 0.15), Vector3(cx + 0.15, h + 8.35, cz + 0.15), Color(1.0, 0.12, 0.06))
	c.glow(Vector3(cx, h + 8.2, cz))
	# Transmitter house.
	b.box("brick", Vector3(0.5, -0.4, d - 3.2), Vector3(w * 0.55, 3.6, d - 0.6), KitParts.BRICKS[0])
	KitParts.flat_roof(c, 0.5, d - 3.2, w * 0.55 - 0.5, 2.6, 3.6, 0.3, "brick", KitParts.BRICKS[0])
	c.push(Vector3(0.5, 0, d - 0.6))
	b.box("planks", Vector3(0.6, 0.0, -0.04), Vector3(1.6, 2.3, 0.02), Color(0.25, 0.3, 0.35))
	b.box("glass", Vector3(2.0, 1.2, -0.02), Vector3(3.0, 2.4, 0.02), Color.WHITE)
	c.light(Vector3(1.1, 2.4, 1.0))
	c.pop()
	c.top(h + 8.4)


## Grand Opera: a Beaux-Arts stone palace with an arcaded front, paired
## columns, statues, a copper roof and dome over the stage house.
static func _grand_opera(c: BuildingKit.Ctx, w: float, d: float) -> void:
	var b := c.b
	var stone := Color(0.86, 0.8, 0.66)
	var fx0 := 0.8
	var fx1 := w - 0.8
	var zb := 0.8
	var zf := d - 2.2
	_plinth(c, 0.4, 0.4, w - 0.4, d - 0.4, 0.9, stone.darkened(0.2))
	# Main block and the taller stage house behind.
	b.box("ashlar", Vector3(fx0, 0.9, zb + 3.0), Vector3(fx1, 10.0, zf), stone, 0.85)
	KitParts.facade_box(c, "f_ashlar", fx0, zb + 3.0, fx1 - fx0, zf - zb - 3.0, 4.6, 10.0, 2.0, stone, 10)
	b.box("ashlar", Vector3(fx0 + 1.5, 0.9, zb), Vector3(fx1 - 1.5, 15.0, zb + 4.5), stone.darkened(0.05), 0.85)
	BuildingKit._hexa(c, "copper", [Vector3(fx0 + 1.3, 15.0, zb - 0.2), Vector3(fx1 - 1.3, 15.0, zb - 0.2), Vector3(fx1 - 1.3, 15.0, zb + 4.7), Vector3(fx0 + 1.3, 15.0, zb + 4.7),
		Vector3(fx0 + 2.5, 17.5, zb + 2.2), Vector3(fx1 - 2.5, 17.5, zb + 2.2), Vector3(fx1 - 2.5, 17.5, zb + 2.3), Vector3(fx0 + 2.5, 17.5, zb + 2.3)], COPPER)
	KitParts.cornice(c, "ashlar", fx0, zb + 3.0, fx1 - fx0, zf - zb - 3.0, 10.0, stone.lightened(0.08))
	BuildingKit._hexa(c, "copper", [Vector3(fx0, 10.35, zb + 3.0), Vector3(fx1, 10.35, zb + 3.0), Vector3(fx1, 10.35, zf), Vector3(fx0, 10.35, zf),
		Vector3(fx0 + 1.5, 12.0, zb + 4.5), Vector3(fx1 - 1.5, 12.0, zb + 4.5), Vector3(fx1 - 1.5, 12.0, zf - 1.5), Vector3(fx0 + 1.5, 12.0, zf - 1.5)], COPPER)
	# Dome over the auditorium.
	var dc := Vector3(w * 0.5, 12.0, (zb + 3.0 + zf) * 0.5 + 0.5)
	var r := minf(w, d) * 0.22
	b.cylinder("ashlar", dc, r + 0.2, r + 0.2, 1.2, 16, stone, false, true)
	for i in 6:
		var a0 := PI * 0.5 * float(i) / 6.0
		var a1 := PI * 0.5 * float(i + 1) / 6.0
		b.cylinder("copper", dc + Vector3(0, 1.2 + sin(a0) * r, 0), cos(a0) * r, cos(a1) * r, (sin(a1) - sin(a0)) * r, 16, COPPER, i == 5, true)
	b.blob("metal", dc + Vector3(0, 1.4 + r, 0), Vector3(0.35, 0.5, 0.35), GOLD)
	# Front: arcade on the ground floor, paired columns above, attic with statues.
	c.push(Vector3(fx0, 0, zf))
	var L := fx1 - fx0
	var bays := 7
	b.box("ashlar", Vector3(0, 0.9, -0.1), Vector3(L, 4.6, 0.3), stone.darkened(0.05))
	for i in bays:
		var cx := L * (float(i) + 0.5) / float(bays)
		b.quad("glass", Vector3(cx - 0.7, 3.6, 0.32), Vector3(cx + 0.7, 3.6, 0.32), Vector3(cx + 0.7, 0.9, 0.32), Vector3(cx - 0.7, 0.9, 0.32), Color.WHITE)
		b.tri("glass", Vector3(cx - 0.7, 3.6, 0.32), Vector3(cx, 4.2, 0.32), Vector3(cx + 0.7, 3.6, 0.32), Color.WHITE)
		c.light(Vector3(cx, 2.4, 1.2))
		b.quad("glass", Vector3(cx - 0.5, 8.6, 0.32), Vector3(cx + 0.5, 8.6, 0.32), Vector3(cx + 0.5, 5.4, 0.32), Vector3(cx - 0.5, 5.4, 0.32), Color.WHITE)
		c.light(Vector3(cx, 7.0, 1.2))
	for i in bays + 1:
		var x := L * float(i) / float(bays)
		for s in [-0.28, 0.28]:
			b.cylinder("ashlar", Vector3(clampf(x + s, 0.25, L - 0.25), 4.9, 0.45), 0.2, 0.17, 4.7, 10, stone.lightened(0.1), true, true)
	b.box("ashlar", Vector3(-0.1, 4.6, -0.1), Vector3(L + 0.1, 4.9, 0.6), stone.lightened(0.08))
	b.box("ashlar", Vector3(-0.1, 9.6, -0.1), Vector3(L + 0.1, 10.4, 0.7), stone.lightened(0.08))
	b.box("ashlar", Vector3(0.3, 10.4, 0.0), Vector3(L - 0.3, 11.8, 0.4), stone)
	for i in 5:
		var sx := L * (float(i) + 0.5) / 5.0
		b.box("ashlar", Vector3(sx - 0.3, 11.8, 0.0), Vector3(sx + 0.3, 12.2, 0.5), stone.lightened(0.05))
		b.cylinder("metal", Vector3(sx, 12.2, 0.25), 0.22, 0.14, 1.1, 8, GOLD.darkened(0.2))
		b.blob("metal", Vector3(sx, 13.45, 0.25), Vector3(0.16, 0.18, 0.16), GOLD.darkened(0.2))
	# Grand steps and lamps.
	for s in 4:
		b.box("ashlar", Vector3(-0.2, -0.3, 0.3), Vector3(L + 0.2, 0.9 - float(s) * 0.22, 0.6 + float(s) * 0.4), stone.darkened(0.05 * float(s)))
	c.pop()
	KitParts.street_lamp(c, Vector3(0.7, 0, d - 0.6))
	KitParts.street_lamp(c, Vector3(w - 0.7, 0, d - 0.6))
	c.top(dc.y + 1.9 + r)


## Sky Spire, the Great Work: a tapering glass tower in four setbacks with
## a spiral of lit fins, a sky garden, a needle and a beacon, on a podium
## plaza with trees.
static func _sky_spire(c: BuildingKit.Ctx, w: float, d: float) -> void:
	var b := c.b
	var cx := w * 0.5
	var cz := d * 0.5
	var fin := Color(0.85, 0.87, 0.9)
	b.box("paving", Vector3(0.2, -0.6, 0.2), Vector3(w - 0.2, 0.5, d - 0.2), Color(0.8, 0.78, 0.74))
	for p in [Vector2(1.2, 1.2), Vector2(w - 1.2, 1.2), Vector2(1.2, d - 1.2), Vector2(w - 1.2, d - 1.2)]:
		KitParts.tree(c, Vector3(p.x, 0.5, p.y), 0.85)
	var y := 0.5
	var half := minf(w, d) * 0.5 - 2.0
	var tiers := [[22.0, 1.0], [26.0, 0.82], [24.0, 0.64], [20.0, 0.46]]
	var tint := Color(0.5, 0.72, 0.9)
	for t in tiers.size():
		var th: float = tiers[t][0]
		var hs: float = half * float(tiers[t][1])
		KitParts.facade_box(c, "f_glass", cx - hs, cz - hs, hs * 2.0, hs * 2.0, y, y + th, 1.6, tint)
		b.box("steel", Vector3(cx - hs - 0.1, y + th, cz - hs - 0.1), Vector3(cx + hs + 0.1, y + th + 0.5, cz + hs + 0.1), fin)
		b.box("lamp", Vector3(cx - hs - 0.12, y + th + 0.05, cz + hs + 0.08), Vector3(cx + hs + 0.12, y + th + 0.15, cz + hs + 0.14), Color(0.6, 0.8, 1.0))
		# Spiral fins on the corners.
		for k in 4:
			var a := PI * 0.5 * float(k) + float(t) * 0.35
			var p := Vector3(cx + cos(a) * hs * 1.3, 0, cz + sin(a) * hs * 1.3)
			b.beam("steel", p + Vector3(0, y, 0), p.lerp(Vector3(cx, 0, cz), 0.12) + Vector3(0, y + th, 0), 0.3, fin)
		if t == 2:
			# Sky garden on the setback.
			for k in 4:
				var a := PI * 0.5 * float(k) + PI * 0.25
				KitParts.tree(c, Vector3(cx + cos(a) * hs * 0.9, y + th + 0.5, cz + sin(a) * hs * 0.9), 0.6)
		y += th + 0.5
	# Entrance and lobby.
	c.push(Vector3(cx, 0, cz + half))
	b.box("steel", Vector3(-3.0, 5.0, 0.0), Vector3(3.0, 5.3, 2.5), fin)
	c.light(Vector3(0, 3.0, 1.5))
	c.light(Vector3(-2.0, 3.0, 1.5))
	c.light(Vector3(2.0, 3.0, 1.5))
	c.pop()
	# Crown, needle and beacon.
	b.cylinder("steel", Vector3(cx, y, cz), half * 0.3, 0.3, 10.0, 8, fin, false)
	b.cylinder("steel", Vector3(cx, y + 10.0, cz), 0.3, 0.05, 16.0, 6, fin, false)
	b.blob("lamp", Vector3(cx, y + 26.3, cz), Vector3(0.5, 0.5, 0.5), Color(0.7, 0.9, 1.0))
	c.glow(Vector3(cx, y + 26.3, cz))
	c.top(y + 26.8)
