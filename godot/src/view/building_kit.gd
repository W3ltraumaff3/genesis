class_name BuildingKit
extends RefCounted
## Procedural modular half-timbered building kit (plan §7.3). `build()` turns
## a catalog id, construction stage and variant seed into a mesh plus anchor
## points (window/lantern lights, chimney smoke, spinning parts such as a
## waterwheel or windmill sails).
##
## Local frame: the unrotated footprint spans x 0..w*2 m and z 0..h*2 m, y = 0
## is the ground at the base; the front (door) faces +Z. Surface keys map to
## ViewMaterials.building_materials() plus "leaf"/"crop"/"water".

const T := World.TILE_SIZE

const PLASTERS := [Color(0.93, 0.84, 0.66), Color(0.92, 0.87, 0.76), Color(0.88, 0.71, 0.45), Color(0.92, 0.77, 0.62), Color(0.86, 0.79, 0.65), Color(0.94, 0.86, 0.7)]
const TIMBERS := [Color(0.26, 0.16, 0.1), Color(0.31, 0.2, 0.12), Color(0.21, 0.14, 0.1)]
const ROOFS := [Color(0.72, 0.29, 0.15), Color(0.62, 0.23, 0.13), Color(0.8, 0.39, 0.19), Color(0.55, 0.21, 0.14), Color(0.7, 0.35, 0.19), Color(0.5, 0.3, 0.22)]
const STONES := [Color(0.72, 0.68, 0.6), Color(0.66, 0.62, 0.56), Color(0.76, 0.7, 0.6)]
const SHUTTERS := [Color(0.24, 0.4, 0.56), Color(0.3, 0.46, 0.26), Color(0.58, 0.22, 0.16), Color(0.45, 0.32, 0.2), Color(0.2, 0.33, 0.3)]
const DOORS := [Color(0.42, 0.24, 0.13), Color(0.36, 0.2, 0.12), Color(0.25, 0.36, 0.48), Color(0.45, 0.18, 0.12)]
const FLOWERS := [Color(0.92, 0.15, 0.12), Color(0.95, 0.45, 0.65), Color(0.98, 0.95, 0.9), Color(0.98, 0.82, 0.15), Color(0.6, 0.35, 0.85), Color(0.98, 0.55, 0.15)]
const CLOTHS := [[Color(0.7, 0.1, 0.08), Color(0.93, 0.87, 0.74)], [Color(0.12, 0.26, 0.58), Color(0.93, 0.87, 0.74)], [Color(0.18, 0.42, 0.16), Color(0.92, 0.85, 0.66)], [Color(0.85, 0.5, 0.06), Color(0.6, 0.12, 0.08)]]
const STRAW := Color(0.85, 0.7, 0.38)
const LEAF := Color(0.2, 0.42, 0.12)


class Ctx:
	var b := MeshBuilder.new()
	## Near-only detail (sills, balconies, rooftop clutter): its own mesh that
	## the view hides beyond ValleyBuildings.DETAIL_RANGE (graphics.md §8).
	var d := MeshBuilder.new()
	var rng := RandomNumberGenerator.new()
	var plaster := Color.WHITE
	var timber := Color.BLACK
	var roof := Color.RED
	var stone := Color.GRAY
	var shutter := Color.BLUE
	var door := Color.BROWN
	var lights := PackedVector3Array()
	var glows := PackedVector3Array()
	var smoke := PackedVector3Array()
	var spinners: Array[Dictionary] = []
	var height := 0.0
	var no_fence := false
	var _stack: Array[Transform3D] = []

	func push(origin: Vector3, yaw := 0.0) -> void:
		_stack.append(b.xform)
		b.xform = b.xform * Transform3D(Basis(Vector3.UP, yaw), origin)
		d.xform = b.xform

	func pop() -> void:
		b.xform = _stack.pop_back()
		d.xform = b.xform

	func light(p: Vector3) -> void:
		lights.append(b.xform * p)

	func glow(p: Vector3) -> void:
		glows.append(b.xform * p)

	func top(y: float) -> void:
		height = maxf(height, y)


## Catalog ids with a builder of their own (test_view_kits.gd checks that
## every catalog id is here; anything else is a neutral placeholder).
const BUILDERS := ["cottage", "house", "townhouse", "tavern", "healer", "workshop", "storehouse", "woodcutter",
	"mill_bakery", "market", "well", "fountain", "shrine", "chapel", "town_hall", "school", "quarry", "farm_field",
	"garden", "lantern", "bench", "flower_bed", "road_dirt", "road_paved", "stockpile", "cemetery", "bridge",
	# Later homes (levels 4-8; graphics.md §8).
	"rowhouse", "tenement", "apartment", "highrise", "skyscraper",
	# Camp and the later eras (KitEras).
	"tent", "campfire", "clay_pit", "brickworks", "iron_mine", "smithy", "guild_hall", "library", "aqueduct",
	"sand_pit", "glassworks", "sheep_farm", "weaver", "factory", "coal_mine", "steel_mill", "rail_station", "rail",
	"hospital", "power_plant", "power_line", "tram_stop", "department_store", "fire_station", "police_station",
	"office", "cement_works", "university", "stadium", "road_avenue", "monorail", "park_plaza",
	# Stage landmarks (procedural stand-ins until their GLB exists; KitLandmarks).
	"founders_totem", "stone_circle", "bell_tower", "clock_tower", "cathedral", "observatory", "crystal_palace",
	"radio_tower", "grand_opera", "sky_spire"]

## Home level of each home id (upgrade in place, plan §4). A structure's own
## `level` (opts "level") can raise it: the same lot grows level by level.
const HOME_LEVELS := {"cottage": 1, "house": 2, "townhouse": 3, "rowhouse": 4, "tenement": 5, "apartment": 6, "highrise": 7, "skyscraper": 8}

static var _warned: Dictionary = {}


## Result: {"mesh": ArrayMesh, "lights": PackedVector3Array (windows/doors),
## "glows": PackedVector3Array (lanterns, forge), "smoke": PackedVector3Array,
## "spinners": Array of {mesh, pos, axis, speed}, "height": float,
## "placeholder": bool (true: no builder for this id), "detail": ArrayMesh or
## null (near-only parts)}.
## opts: "near_water", "ruin", "no_fence"; "level" (home level 1-8), "size"
## (Vector2i tiles, unrotated: joined home lots or a footprint that differs
## from the catalog), "lots" (Array of Rect2i, the original lots of a joined
## home in local tiles), "links" (int mask E1 W2 S4 N8 of linked neighbours
## for rails, power lines, avenues and the monorail).
static func build(type: String, stage: int, variant_seed: int, opts: Dictionary = {}) -> Dictionary:
	var c := Ctx.new()
	c.rng.seed = variant_seed
	c.plaster = PLASTERS[c.rng.randi_range(0, PLASTERS.size() - 1)]
	c.timber = TIMBERS[c.rng.randi_range(0, TIMBERS.size() - 1)]
	c.roof = ROOFS[c.rng.randi_range(0, ROOFS.size() - 1)]
	c.stone = STONES[c.rng.randi_range(0, STONES.size() - 1)]
	c.shutter = SHUTTERS[c.rng.randi_range(0, SHUTTERS.size() - 1)]
	c.door = DOORS[c.rng.randi_range(0, DOORS.size() - 1)]
	c.no_fence = bool(opts.get("no_fence", false))
	var size := ViewCatalog.size_of(type)
	var osize: Variant = opts.get("size", null)
	if osize is Vector2i and (osize as Vector2i).x > 0 and (osize as Vector2i).y > 0:
		size = osize
	var w := float(size.x) * T
	var d := float(size.y) * T
	stage = clampi(stage, 0, 3)
	if bool(opts.get("ruin", false)):
		stage = 1
	var placeholder := false
	match type:
		"cottage", "house", "townhouse", "rowhouse", "tenement", "apartment", "highrise", "skyscraper":
			var lv := maxi(int(HOME_LEVELS[type]), int(opts.get("level", 0)))
			KitHomes.home(c, size, stage, clampi(lv, 1, 8), opts.get("lots", []))
		"tavern": _tavern(c, w, d, stage)
		"healer": _healer(c, w, d, stage)
		"workshop": _workshop(c, w, d, stage)
		"storehouse": _storehouse(c, w, d, stage)
		"woodcutter": _woodcutter(c, w, d, stage)
		"mill_bakery": _mill(c, w, d, stage, bool(opts.get("near_water", true)))
		"market": _market(c, w, d, stage)
		"well": _well(c, w, d, stage)
		"fountain": _fountain(c, w, d, stage)
		"shrine": _shrine(c, w, d, stage)
		"chapel": _chapel(c, w, d, stage)
		"town_hall": _town_hall(c, w, d, stage)
		"school": _school(c, w, d, stage)
		"quarry": _quarry(c, w, d, stage)
		"farm_field": _field(c, w, d, stage)
		"garden": _garden(c, w, d, stage)
		"lantern": _lantern(c, w, d, stage)
		"bench": _bench_site(c, w, d, stage)
		"flower_bed": _flower_bed(c, w, d, stage)
		"road_dirt", "road_paved": _road(c, w, d, type == "road_paved")
		"stockpile": _stockpile(c, w, d, stage)
		"cemetery": _cemetery(c, w, d, stage)
		"bridge":
			# On its own (previews, tests): a one-bay bridge from bank to bank.
			# The valley passes the real neighbours and heights (ValleyBuildings).
			return bridge(true, BRIDGE_CLEARANCE, -0.8, variant_seed, {"sides": [SIDE_LAND, SIDE_LAND, SIDE_WATER, SIDE_WATER],
				"banks": [0.2, 0.2, 0.0, 0.0], "stage": stage, "ruin": bool(opts.get("ruin", false))})
		_ when KitEras.IDS.has(type):
			KitEras.build(c, type, w, d, stage, opts)
		_ when KitLandmarks.IDS.has(type):
			KitLandmarks.build(c, type, w, d, stage, opts)
		_:
			if not _warned.has(type):
				_warned[type] = true
				push_warning("BuildingKit: no builder for '%s', drawing a placeholder" % type)
			_placeholder(c, w, d)
			placeholder = true
	if not c.b.has_geometry():
		_stakes(c, 0.2, 0.2, w - 0.4, d - 0.4)
	# A hillside building (mine, quarry, pit) stands on a rock foot down to
	# the lowest ground under it: carved into the slope, never floating.
	var skirt := float(opts.get("skirt", 0.0))
	if skirt > 0.25:
		# A dry-stone retaining wall with an earth top: a terrace cut into the hill.
		c.b.box("stone", Vector3(0.05, -skirt - 0.4, 0.05), Vector3(w - 0.05, -0.12, d - 0.05), Color(0.5, 0.47, 0.42))
		c.b.box("plain", Vector3(0.0, -0.12, 0.0), Vector3(w, -0.01, d), Color(0.43, 0.34, 0.24))
	var mats := ViewMaterials.building_materials()
	var mesh := c.b.commit(mats)
	var detail: ArrayMesh = c.d.commit(mats) if c.d.has_geometry() else null
	return {"mesh": mesh, "lights": c.lights, "glows": c.glows, "smoke": c.smoke, "spinners": c.spinners, "height": maxf(c.height, 0.5),
		"placeholder": placeholder, "detail": detail}


# =============================================================================
# Construction stages and generic parts
# =============================================================================

static func _stakes(c: Ctx, x0: float, z0: float, w: float, d: float) -> void:
	var b := c.b
	var wood := Color(0.62, 0.48, 0.3)
	var pts := [Vector3(x0, 0, z0), Vector3(x0 + w, 0, z0), Vector3(x0 + w, 0, z0 + d), Vector3(x0, 0, z0 + d)]
	for p in pts:
		b.box("planks", p + Vector3(-0.04, -0.2, -0.04), p + Vector3(0.04, 0.6, 0.04), wood)
	for i in 4:
		var a: Vector3 = pts[i]
		var e: Vector3 = pts[(i + 1) % 4]
		b.beam("plain", a + Vector3(0, 0.45, 0), e + Vector3(0, 0.45, 0), 0.015, Color(0.95, 0.92, 0.85))
		var mid := (a + e) * 0.5
		b.box("planks", mid + Vector3(-0.03, -0.2, -0.03), mid + Vector3(0.03, 0.4, 0.03), wood)
	# A few pegs and a small pile ready for the builders.
	_logs(c, Vector3(x0 + w * 0.7, 0, z0 + d * 0.65), 4, 1.6)


static func _logs(c: Ctx, p: Vector3, count: int, length: float) -> void:
	var col := Color(0.55, 0.4, 0.26)
	var r := 0.11
	var row := 0
	var placed := 0
	while placed < count:
		var in_row := maxi(1, 4 - row)
		for i in in_row:
			if placed >= count:
				break
			var cx := p.x + (float(i) - float(in_row - 1) * 0.5) * r * 2.05
			var y := p.y + r + float(row) * r * 1.75
			var saved := c.b.xform
			c.b.xform = saved * Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(cx, y, p.z - length * 0.5))
			c.b.cylinder("planks", Vector3.ZERO, r, r * 0.95, length, 7, col, true, true)
			c.b.xform = saved
			placed += 1
		row += 1


static func _stone_pile(c: Ctx, p: Vector3, count: int) -> void:
	for i in count:
		var o := Vector3(c.rng.randf_range(-0.4, 0.4), 0, c.rng.randf_range(-0.3, 0.3))
		var s := Vector3(c.rng.randf_range(0.3, 0.45), c.rng.randf_range(0.2, 0.3), c.rng.randf_range(0.25, 0.35))
		var y := 0.0 if i < count * 0.6 else 0.24
		c.b.obox("stone", p + o + Vector3(0, y + s.y * 0.5, 0), s, c.stone, c.rng.randf_range(-0.4, 0.4))


static func _piles(c: Ctx, w: float, d: float, stage: int) -> void:
	_logs(c, Vector3(w * 0.15, 0, d + 0.5), 6 - stage, 1.8)
	_stone_pile(c, Vector3(w * 0.8, 0, d + 0.45), 4 + stage)


static func _plinth(c: Ctx, x0: float, z0: float, w: float, d: float, top := 0.5) -> void:
	c.b.box("stone", Vector3(x0 - 0.1, -1.0, z0 - 0.1), Vector3(x0 + w + 0.1, top, z0 + d + 0.1), c.stone)


## Bare timber frame for stage 2: posts, beams, rafters and scaffolding.
static func _frame_only(c: Ctx, x0: float, z0: float, w: float, d: float, floors: int, ridge_x: bool, pitch: float) -> void:
	var b := c.b
	var y := 0.5
	var col := Color(0.6, 0.45, 0.28)
	for f in floors:
		var h := 2.5 if f == 0 else 2.3
		var nx := maxi(2, roundi(w / 1.3))
		var nz := maxi(2, roundi(d / 1.3))
		for i in nx + 1:
			var x := x0 + w * float(i) / float(nx)
			b.box("timber", Vector3(x - 0.08, y, z0 - 0.08), Vector3(x + 0.08, y + h, z0 + 0.08), col)
			b.box("timber", Vector3(x - 0.08, y, z0 + d - 0.08), Vector3(x + 0.08, y + h, z0 + d + 0.08), col)
		for i in range(1, nz):
			var z := z0 + d * float(i) / float(nz)
			b.box("timber", Vector3(x0 - 0.08, y, z - 0.08), Vector3(x0 + 0.08, y + h, z + 0.08), col)
			b.box("timber", Vector3(x0 + w - 0.08, y, z - 0.08), Vector3(x0 + w + 0.08, y + h, z + 0.08), col)
		b.box("timber", Vector3(x0 - 0.1, y + h - 0.18, z0 - 0.1), Vector3(x0 + w + 0.1, y + h, z0 + 0.1), col)
		b.box("timber", Vector3(x0 - 0.1, y + h - 0.18, z0 + d - 0.1), Vector3(x0 + w + 0.1, y + h, z0 + d + 0.1), col)
		b.box("timber", Vector3(x0 - 0.1, y + h - 0.18, z0), Vector3(x0 + 0.1, y + h, z0 + d), col)
		b.box("timber", Vector3(x0 + w - 0.1, y + h - 0.18, z0), Vector3(x0 + w + 0.1, y + h, z0 + d), col)
		# Braces at the corners.
		b.beam("timber", Vector3(x0 + 0.1, y + 0.1, z0 + d), Vector3(x0 + 0.9, y + h - 0.2, z0 + d), 0.12, col)
		b.beam("timber", Vector3(x0 + w - 0.1, y + 0.1, z0 + d), Vector3(x0 + w - 0.9, y + h - 0.2, z0 + d), 0.12, col)
		y += h
	# Rafters.
	var span := d if ridge_x else w
	var length := w if ridge_x else d
	var rise := span * 0.5 * tan(pitch)
	var n := maxi(2, roundi(length / 0.9))
	for i in n + 1:
		var u := length * float(i) / float(n)
		var a: Vector3
		var m: Vector3
		var e: Vector3
		if ridge_x:
			a = Vector3(x0 + u, y, z0 - 0.2)
			m = Vector3(x0 + u, y + rise, z0 + d * 0.5)
			e = Vector3(x0 + u, y, z0 + d + 0.2)
		else:
			a = Vector3(x0 - 0.2, y, z0 + u)
			m = Vector3(x0 + w * 0.5, y + rise, z0 + u)
			e = Vector3(x0 + w + 0.2, y, z0 + u)
		b.beam("timber", a, m, 0.1, col)
		b.beam("timber", e, m, 0.1, col)
	if ridge_x:
		b.beam("timber", Vector3(x0, y + rise, z0 + d * 0.5), Vector3(x0 + w, y + rise, z0 + d * 0.5), 0.14, col)
	else:
		b.beam("timber", Vector3(x0 + w * 0.5, y + rise, z0), Vector3(x0 + w * 0.5, y + rise, z0 + d), 0.14, col)
	c.top(y + rise)
	_scaffold(c, x0, z0 + d, w, y)


static func _scaffold(c: Ctx, x0: float, zf: float, w: float, h: float) -> void:
	var b := c.b
	var pole := Color(0.66, 0.54, 0.38)
	var n := maxi(2, ceili(w / 1.7))
	for i in n + 1:
		var x := x0 + w * float(i) / float(n)
		b.cylinder("planks", Vector3(x, -0.2, zf + 0.9), 0.05, 0.045, h + 0.8, 5, pole, false)
		b.cylinder("planks", Vector3(x, -0.2, zf + 0.25), 0.05, 0.045, h + 0.6, 5, pole, false)
	var lv := 1.3
	while lv < h:
		b.beam("planks", Vector3(x0, lv, zf + 0.9), Vector3(x0 + w, lv, zf + 0.9), 0.07, pole)
		b.box("planks", Vector3(x0, lv + 0.03, zf + 0.2), Vector3(x0 + w, lv + 0.08, zf + 0.95), Color(0.7, 0.58, 0.4))
		lv += 1.3
	# Ladder.
	b.beam("planks", Vector3(x0 + w + 0.3, 0, zf + 1.4), Vector3(x0 + w + 0.3, h, zf + 1.0), 0.06, pole)
	b.beam("planks", Vector3(x0 + w + 0.75, 0, zf + 1.4), Vector3(x0 + w + 0.75, h, zf + 1.0), 0.06, pole)
	var r := 0.3
	while r < h:
		var t := r / h
		b.beam("planks", Vector3(x0 + w + 0.3, r, zf + 1.4 - t * 0.4), Vector3(x0 + w + 0.75, r, zf + 1.4 - t * 0.4), 0.04, pole)
		r += 0.35


# =============================================================================
# Walls, openings and roofs (face-local frames: x along the face, +Z outwards)
# =============================================================================

static func _window(c: Ctx, cx: float, sy: float, ww: float, wh: float, shutters: bool, box: bool, stone_frame := false) -> void:
	var b := c.b
	var x0 := cx - ww * 0.5
	var x1 := cx + ww * 0.5
	b.quad("glass", Vector3(x0, sy + wh, 0.02), Vector3(x1, sy + wh, 0.02), Vector3(x1, sy, 0.02), Vector3(x0, sy, 0.02), Color.WHITE, Vector2(0, 0), Vector2(ww, wh))
	var fk := "stone" if stone_frame else "timber"
	var fc := c.stone.lightened(0.15) if stone_frame else c.timber
	var t := 0.09 if not stone_frame else 0.14
	b.box(fk, Vector3(x0 - t, sy - t, -0.02), Vector3(x0, sy + wh + t, 0.07), fc)
	b.box(fk, Vector3(x1, sy - t, -0.02), Vector3(x1 + t, sy + wh + t, 0.07), fc)
	b.box(fk, Vector3(x0, sy + wh, -0.02), Vector3(x1, sy + wh + t, 0.07), fc)
	b.box(fk, Vector3(x0 - t - 0.04, sy - t, -0.02), Vector3(x1 + t + 0.04, sy, 0.13), fc)
	# Central mullion.
	b.box("timber", Vector3(cx - 0.025, sy, 0.0), Vector3(cx + 0.025, sy + wh, 0.045), c.timber)
	if shutters:
		var sw := ww * 0.5
		for side in [-1.0, 1.0]:
			var sx: float = cx + side * (ww * 0.5 + t + sw * 0.5 + 0.02)
			b.box("planks", Vector3(sx - sw * 0.5, sy - 0.02, 0.04), Vector3(sx + sw * 0.5, sy + wh + 0.02, 0.09), c.shutter)
			b.box("planks", Vector3(sx - sw * 0.5, sy + wh * 0.3, 0.09), Vector3(sx + sw * 0.5, sy + wh * 0.3 + 0.06, 0.11), c.shutter.darkened(0.25))
	if box:
		var bx0 := x0 - 0.06
		var bx1 := x1 + 0.06
		b.box("planks", Vector3(bx0, sy - t - 0.24, 0.05), Vector3(bx1, sy - t - 0.04, 0.3), Color(0.45, 0.3, 0.18))
		var n := int(ww / 0.12)
		for i in n:
			var fx := bx0 + 0.07 + (bx1 - bx0 - 0.14) * float(i) / float(maxi(n - 1, 1))
			var fz := c.rng.randf_range(0.12, 0.24)
			var leaf_c := LEAF.lerp(Color(0.3, 0.55, 0.15), c.rng.randf())
			b.blob("plain", Vector3(fx, sy - t - 0.02, fz), Vector3(0.09, 0.08, 0.08), leaf_c)
			if c.rng.randf() < 0.75:
				var fc2: Color = FLOWERS[c.rng.randi_range(0, FLOWERS.size() - 1)]
				b.blob("plain", Vector3(fx + c.rng.randf_range(-0.03, 0.03), sy - t + 0.06, fz + 0.03), Vector3(0.055, 0.045, 0.055), fc2)
		# Trailing greenery.
		for i in 3:
			var tx := c.rng.randf_range(bx0 + 0.05, bx1 - 0.05)
			b.blob("plain", Vector3(tx, sy - t - 0.32, 0.28), Vector3(0.06, 0.14, 0.05), LEAF)
	c.light(Vector3(cx, sy + wh * 0.5, 0.9))


static func _door(c: Ctx, cx: float, y0: float, dw: float, dh: float, stone_frame := false) -> void:
	var b := c.b
	var x0 := cx - dw * 0.5
	var x1 := cx + dw * 0.5
	b.box("planks", Vector3(x0, y0, -0.05), Vector3(x1, y0 + dh, 0.02), c.door)
	# Iron bands and handle.
	b.box("metal", Vector3(x0 + 0.05, y0 + dh * 0.25, 0.02), Vector3(x1 - 0.2, y0 + dh * 0.25 + 0.05, 0.035), Color(0.15, 0.14, 0.13))
	b.box("metal", Vector3(x0 + 0.05, y0 + dh * 0.72, 0.02), Vector3(x1 - 0.2, y0 + dh * 0.72 + 0.05, 0.035), Color(0.15, 0.14, 0.13))
	b.blob("metal", Vector3(x1 - 0.14, y0 + dh * 0.5, 0.05), Vector3(0.035, 0.035, 0.03), Color(0.2, 0.18, 0.14))
	var fk := "stone" if stone_frame else "timber"
	var fc := c.stone.lightened(0.15) if stone_frame else c.timber
	var t := 0.12 if not stone_frame else 0.18
	b.box(fk, Vector3(x0 - t, y0, -0.02), Vector3(x0, y0 + dh + t, 0.08), fc)
	b.box(fk, Vector3(x1, y0, -0.02), Vector3(x1 + t, y0 + dh + t, 0.08), fc)
	b.box(fk, Vector3(x0 - t - 0.06, y0 + dh, -0.02), Vector3(x1 + t + 0.06, y0 + dh + t + 0.04, 0.1), fc)
	# Doorstep.
	b.box("stone", Vector3(x0 - 0.2, -0.3, 0.0), Vector3(x1 + 0.2, minf(y0, 0.5) - 0.02, 0.45), c.stone.lightened(0.05))
	if y0 > 0.3:
		b.box("stone", Vector3(x0 - 0.15, -0.3, 0.0), Vector3(x1 + 0.15, y0 * 0.5, 0.75), c.stone)
	c.light(Vector3(cx, y0 + dh + 0.3, 1.0))


## Timber framing on a plastered face of length L between y0 and y1.
## `openings`: Array of Vector4(x_center, width, y_bottom, y_top) to keep braces clear.
static func _face_timber(c: Ctx, L: float, y0: float, y1: float, openings: Array[Vector4], panels: int) -> void:
	var b := c.b
	var col := c.timber
	var pw := L / float(panels)
	for i in panels + 1:
		var x := clampf(float(i) * pw, 0.08, L - 0.08)
		b.box("timber", Vector3(x - 0.08, y0, -0.02), Vector3(x + 0.08, y1, 0.05), col)
	b.box("timber", Vector3(-0.02, y0, -0.02), Vector3(L + 0.02, y0 + 0.16, 0.06), col)
	b.box("timber", Vector3(-0.02, y1 - 0.16, -0.02), Vector3(L + 0.02, y1, 0.06), col)
	for i in panels:
		var px0 := float(i) * pw + 0.08
		var px1 := float(i + 1) * pw - 0.08
		var has := false
		for o in openings:
			if o.x > px0 and o.x < px1:
				has = true
		if has:
			continue
		var mid := y0 + (y1 - y0) * 0.45
		var style := c.rng.randi_range(0, 3)
		if i == 0 or i == panels - 1:
			style = 0 if c.rng.randf() < 0.7 else style
		match style:
			0:
				# Diagonal brace leaning to the nearer corner.
				if float(i) < float(panels) * 0.5:
					b.beam("timber", Vector3(px0, y0 + 0.16, 0.015), Vector3(px1, y1 - 0.16, 0.015), 0.12, col)
				else:
					b.beam("timber", Vector3(px1, y0 + 0.16, 0.015), Vector3(px0, y1 - 0.16, 0.015), 0.12, col)
			1:
				# St Andrew's cross under a rail.
				b.box("timber", Vector3(px0, mid - 0.07, -0.02), Vector3(px1, mid + 0.07, 0.05), col)
				b.beam("timber", Vector3(px0, y0 + 0.16, 0.015), Vector3(px1, mid, 0.015), 0.1, col)
				b.beam("timber", Vector3(px1, y0 + 0.16, 0.015), Vector3(px0, mid, 0.015), 0.1, col)
			2:
				b.box("timber", Vector3(px0, mid - 0.07, -0.02), Vector3(px1, mid + 0.07, 0.05), col)
			_:
				b.beam("timber", Vector3(px0, y0 + 0.16, 0.015), Vector3((px0 + px1) * 0.5, mid, 0.015), 0.1, col)
				b.beam("timber", Vector3(px1, y0 + 0.16, 0.015), Vector3((px0 + px1) * 0.5, mid, 0.015), 0.1, col)


## A full face: framing (or stone), windows and optional door.
static func _face(c: Ctx, L: float, y0: float, y1: float, opts: Dictionary) -> void:
	var stone: bool = opts.get("stone", false)
	var has_door: bool = opts.get("door", false)
	var panels := maxi(1, roundi(L / 1.25))
	var pw := L / float(panels)
	var openings: Array[Vector4] = []
	var door_panel := -1
	if has_door:
		door_panel = clampi(int(opts.get("door_panel", panels / 2)), 0, panels - 1)
		var dcx := (float(door_panel) + 0.5) * pw
		var dw := minf(1.0, pw - 0.3)
		_door(c, dcx, y0 if y0 < 0.6 else 0.5, dw, 2.0, stone)
		openings.append(Vector4(dcx, dw, y0, y0 + 2.0))
	var wprob: float = opts.get("window_prob", 0.8)
	var shutters: bool = opts.get("shutters", true)
	var boxes: float = opts.get("boxes", 0.5)
	for i in panels:
		if i == door_panel:
			continue
		if c.rng.randf() > wprob and not (panels <= 2 and i == 0):
			continue
		var cx := (float(i) + 0.5) * pw
		var ww := clampf(pw - 0.5, 0.45, 0.8)
		var wh := minf(1.0, (y1 - y0) * 0.42)
		var sy := y0 + (y1 - y0) * 0.36
		_window(c, cx, sy, ww, wh, shutters and pw > 1.05, c.rng.randf() < boxes, stone)
		openings.append(Vector4(cx, ww, sy, sy + wh))
	if not stone:
		_face_timber(c, L, y0, y1, openings, panels)
	else:
		# Corner quoins.
		for x in [0.0, L]:
			var yy := y0
			var k := 0
			while yy < y1 - 0.1:
				var ext := 0.32 if k % 2 == 0 else 0.2
				var xa: float = x - ext if x > 0.0 else x
				var xb: float = x if x > 0.0 else x + ext
				c.b.box("stone", Vector3(xa, yy, -0.02), Vector3(xb, minf(yy + 0.3, y1), 0.04), c.stone.lightened(0.12))
				yy += 0.32
				k += 1


## Applies `_face` to the four sides of a rectangle (front = +Z).
static func _faces(c: Ctx, x0: float, z0: float, w: float, d: float, y0: float, y1: float, front: Dictionary, side: Dictionary) -> void:
	c.push(Vector3(x0, 0, z0 + d), 0.0)
	_face(c, w, y0, y1, front)
	c.pop()
	var back := side.duplicate()
	back["door"] = false
	c.push(Vector3(x0 + w, 0, z0), PI)
	_face(c, w, y0, y1, back)
	c.pop()
	c.push(Vector3(x0 + w, 0, z0 + d), PI * 0.5)
	_face(c, d, y0, y1, side)
	c.pop()
	var left := side.duplicate()
	left["door"] = false
	c.push(Vector3(x0, 0, z0), -PI * 0.5)
	_face(c, d, y0, y1, left)
	c.pop()


## Gable roof over the rectangle starting at height y. Ridge along X or Z.
## opts: overhang, gable_overhang, thatch, gable_window, chimney (-1 none, else 0..1 along ridge), stone_gable
static func _roof(c: Ctx, x0: float, z0: float, w: float, d: float, y: float, pitch: float, ridge_x: bool, opts: Dictionary = {}) -> float:
	var L := w if ridge_x else d
	var S := d if ridge_x else w
	if ridge_x:
		c.push(Vector3(x0, 0, z0), 0.0)
	else:
		c.push(Vector3(x0 + w, 0, z0), -PI * 0.5)
	var b := c.b
	var oe: float = opts.get("overhang", 0.5)
	var og: float = opts.get("gable_overhang", 0.35)
	var thatch: bool = opts.get("thatch", false)
	var key := "thatch" if thatch else "roof"
	var rcol := STRAW.lerp(Color(0.7, 0.55, 0.3), c.rng.randf() * 0.4) if thatch else c.roof
	var tp := tan(pitch)
	var rise := S * 0.5 * tp
	var yr := y + rise
	var ye := y - oe * tp
	var th := 0.3 if thatch else 0.16
	var slope_len := (S * 0.5 + oe) / cos(pitch)
	var under := Color(0.3, 0.2, 0.13)
	for side in [-1.0, 1.0]:
		var ve: float = -oe if side < 0.0 else S + oe
		var vr := S * 0.5
		var a := Vector3(-og, ye, ve)
		var bb := Vector3(L + og, ye, ve)
		var cc := Vector3(L + og, yr, vr)
		var dd := Vector3(-og, yr, vr)
		var want := Vector3(0, cos(pitch), side * sin(pitch))
		b.quad_uv(key, a, bb, cc, dd, Vector2(-og, slope_len), Vector2(L + og, slope_len), Vector2(L + og, 0), Vector2(-og, 0), rcol, want)
		var dn := Vector3(0, -th, 0)
		b.quad_uv("timber", a + dn, bb + dn, cc + dn, dd + dn, Vector2(0, 0), Vector2(L, 0), Vector2(L, 1), Vector2(0, 1), under, -want)
		# Eave fascia and gable bargeboards.
		b.quad_uv("timber", a, bb, bb + dn, a + dn, Vector2(0, 0), Vector2(L, 0), Vector2(L, th), Vector2(0, th), c.timber if not thatch else rcol.darkened(0.2), Vector3(0, 0, side))
		b.quad_uv("timber", a, dd, dd + dn, a + dn, Vector2(0, 0), Vector2(slope_len, 0), Vector2(slope_len, th), Vector2(0, th), c.timber, Vector3(-1, 0, 0))
		b.quad_uv("timber", bb, cc, cc + dn, bb + dn, Vector2(0, 0), Vector2(slope_len, 0), Vector2(slope_len, th), Vector2(0, th), c.timber, Vector3(1, 0, 0))
	# Ridge cap.
	if thatch:
		b.box("thatch", Vector3(-og - 0.05, yr - 0.2, S * 0.5 - 0.3), Vector3(L + og + 0.05, yr + 0.18, S * 0.5 + 0.3), rcol.darkened(0.15))
	else:
		b.box("roof", Vector3(-og - 0.06, yr - 0.08, S * 0.5 - 0.16), Vector3(L + og + 0.06, yr + 0.1, S * 0.5 + 0.16), c.roof.darkened(0.12))
	# Gable walls.
	var stone_gable: bool = opts.get("stone_gable", false)
	for end in [0, 1]:
		if end == 0:
			c.push(Vector3(0, 0, 0), -PI * 0.5)
		else:
			c.push(Vector3(L, 0, S), PI * 0.5)
		var wk := "stone" if stone_gable else "plaster"
		var wc := c.stone if stone_gable else c.plaster
		b.tri_n(wk, Vector3(0, y, 0), Vector3(S, y, 0), Vector3(S * 0.5, yr, 0), wc, Vector3(0, 0, 1), Vector2(0, -y), Vector2(S, -y), Vector2(S * 0.5, -yr))
		if not stone_gable:
			b.box("timber", Vector3(S * 0.5 - 0.08, y, -0.02), Vector3(S * 0.5 + 0.08, yr - 0.05, 0.05), c.timber)
			var cy := y + rise * 0.42
			var half := S * 0.5 * (1.0 - 0.42)
			b.box("timber", Vector3(S * 0.5 - half + 0.05, cy - 0.07, -0.02), Vector3(S * 0.5 + half - 0.05, cy + 0.07, 0.05), c.timber)
			b.beam("timber", Vector3(0.15, y + 0.08, 0.015), Vector3(S * 0.5, yr - 0.08, 0.015), 0.14, c.timber)
			b.beam("timber", Vector3(S - 0.15, y + 0.08, 0.015), Vector3(S * 0.5, yr - 0.08, 0.015), 0.14, c.timber)
		if bool(opts.get("gable_window", false)) and rise > 1.4 and (end == 1 or c.rng.randf() < 0.5):
			_window(c, S * 0.5 + (0.0 if stone_gable else 0.45), y + 0.25, 0.5, 0.6, false, false, stone_gable)
		c.pop()
	# Chimney.
	var ch: float = opts.get("chimney", -1.0)
	if ch >= 0.0:
		var cu := clampf(L * ch, 0.6, L - 0.6)
		var cv := S * 0.5 + (0.55 if c.rng.randf() < 0.5 else -0.55)
		var ctop := yr + 0.9
		b.box("stone", Vector3(cu - 0.32, y - 0.4, cv - 0.32), Vector3(cu + 0.32, ctop, cv + 0.32), c.stone.darkened(0.05))
		b.box("stone", Vector3(cu - 0.4, ctop, cv - 0.4), Vector3(cu + 0.4, ctop + 0.12, cv + 0.4), c.stone.darkened(0.15))
		b.box("plain", Vector3(cu - 0.2, ctop + 0.12, cv - 0.2), Vector3(cu + 0.2, ctop + 0.16, cv + 0.2), Color(0.05, 0.04, 0.04))
		c.smoke.append(b.xform * Vector3(cu, ctop + 0.25, cv))
	c.pop()
	c.top(yr + 0.2)
	return yr


## Box of walls (plaster or stone) between y0 and y1.
static func _walls(c: Ctx, x0: float, z0: float, w: float, d: float, y0: float, y1: float, stone: bool) -> void:
	c.b.box("stone" if stone else "plaster", Vector3(x0, y0, z0), Vector3(x0 + w, y1, z0 + d), c.stone if stone else c.plaster, 0.85)


## Multi-storey half-timbered body with jettied upper floors and a gable roof.
static func _timber_body(c: Ctx, x0: float, z0: float, w: float, d: float, floors: int, ridge_x: bool,
		pitch: float, opts: Dictionary) -> float:
	var y := 0.5
	var stone_ground: bool = opts.get("stone_ground", false)
	var jetty: float = opts.get("jetty", 0.22)
	var cz0 := z0
	var cd := d
	var cx0 := x0
	var cw := w
	for f in floors:
		var h := 2.55 if f == 0 else 2.35
		if f > 0:
			# Jetty: upper floors project on the eave sides.
			if ridge_x:
				cz0 -= jetty
				cd += jetty * 2.0
			else:
				cx0 -= jetty
				cw += jetty * 2.0
			var n := int((cw if ridge_x else cd) / 0.55)
			for i in n:
				var t := (float(i) + 0.5) / float(n)
				if ridge_x:
					c.b.box("timber", Vector3(cx0 + cw * t - 0.07, y - 0.14, cz0 - 0.02), Vector3(cx0 + cw * t + 0.07, y, cz0 + cd + 0.02), c.timber)
				else:
					c.b.box("timber", Vector3(cx0 - 0.02, y - 0.14, cz0 + cd * t - 0.07), Vector3(cx0 + cw + 0.02, y, cz0 + cd * t + 0.07), c.timber)
		var st := stone_ground and f == 0
		_walls(c, cx0, cz0, cw, cd, y, y + h, st)
		var front := {"stone": st, "door": f == 0, "shutters": not st and c.rng.randf() < 0.75, "boxes": 0.6 if f > 0 else 0.4, "window_prob": 0.85}
		var side := {"stone": st, "door": false, "shutters": front["shutters"], "boxes": 0.3, "window_prob": 0.55}
		if opts.has("door_panel"):
			front["door_panel"] = opts["door_panel"]
		_faces(c, cx0, cz0, cw, cd, y, y + h, front, side)
		y += h
	var ropts := {
		"chimney": opts.get("chimney", c.rng.randf_range(0.15, 0.85)),
		"gable_window": floors >= 2 or c.rng.randf() < 0.5,
		"thatch": opts.get("thatch", false),
		"overhang": 0.55 if not ridge_x else 0.5,
	}
	_roof(c, cx0, cz0, cw, cd, y, pitch, ridge_x, ropts)
	return y


## Common entry for half-timbered buildings with stage handling.
static func _timber_building(c: Ctx, w: float, d: float, stage: int, margin: Vector2, floors: int, ridge_x: bool, pitch: float, opts: Dictionary) -> Dictionary:
	var x0 := margin.x
	var z0 := margin.y
	var bw := w - margin.x * 2.0
	var bd := d - margin.y * 2.0
	if stage == 0:
		_stakes(c, x0, z0, bw, bd)
		return {"done": false}
	_plinth(c, x0, z0, bw, bd)
	if stage == 1:
		_piles(c, w, d, stage)
		return {"done": false}
	if stage == 2:
		_frame_only(c, x0, z0, bw, bd, floors, ridge_x, pitch)
		_piles(c, w, d, stage)
		return {"done": false}
	var top := _timber_body(c, x0, z0, bw, bd, floors, ridge_x, pitch, opts)
	return {"done": true, "top": top, "x0": x0, "z0": z0, "w": bw, "d": bd}


# =============================================================================
# Props
# =============================================================================

static func _barrel(c: Ctx, p: Vector3, s := 1.0) -> void:
	var col := Color(0.5, 0.33, 0.18)
	c.b.cylinder("planks", p, 0.3 * s, 0.3 * s, 0.85 * s, 10, col, true, true)
	c.b.cylinder("planks", p + Vector3(0, 0.2 * s, 0), 0.33 * s, 0.33 * s, 0.45 * s, 10, col, false, true)
	for hy in [0.12, 0.7]:
		c.b.cylinder("metal", p + Vector3(0, hy * s, 0), 0.315 * s, 0.315 * s, 0.05 * s, 10, Color(0.2, 0.19, 0.18), false, true)


static func _crate(c: Ctx, p: Vector3, s := 0.6, rot := 0.0) -> void:
	c.b.obox("planks", p + Vector3(0, s * 0.5, 0), Vector3(s, s, s), Color(0.62, 0.46, 0.28), rot)
	c.b.obox("timber", p + Vector3(0, s * 0.5, 0), Vector3(s + 0.03, s * 0.12, s + 0.03), Color(0.45, 0.32, 0.2), rot)


static func _sack(c: Ctx, p: Vector3) -> void:
	c.b.blob("cloth", p + Vector3(0, 0.25, 0), Vector3(0.24, 0.3, 0.2), Color(0.85, 0.78, 0.6), c.rng, 0.08)


static func _lantern_post(c: Ctx, p: Vector3, h := 2.6) -> void:
	var b := c.b
	b.box("timber", p + Vector3(-0.07, 0, -0.07), p + Vector3(0.07, h, 0.07), c.timber)
	b.box("timber", p + Vector3(-0.05, h - 0.1, -0.05), p + Vector3(0.45, h, 0.05), c.timber)
	_lantern_box(c, p + Vector3(0.4, h - 0.45, 0))
	b.box("stone", p + Vector3(-0.15, -0.2, -0.15), p + Vector3(0.15, 0.15, 0.15), c.stone)


static func _lantern_box(c: Ctx, p: Vector3) -> void:
	var b := c.b
	b.box("metal", p + Vector3(-0.1, 0.3, -0.1), p + Vector3(0.1, 0.34, 0.1), Color(0.12, 0.11, 0.1))
	b.cylinder("metal", p + Vector3(0, 0.34, 0), 0.13, 0.02, 0.12, 4, Color(0.12, 0.11, 0.1))
	b.box("glass", p + Vector3(-0.08, 0.02, -0.08), p + Vector3(0.08, 0.3, 0.08), Color.WHITE)
	b.box("metal", p + Vector3(-0.1, 0.0, -0.1), p + Vector3(0.1, 0.03, 0.1), Color(0.12, 0.11, 0.1))
	c.glow(p + Vector3(0, 0.16, 0))


static func _bench(c: Ctx, p: Vector3, rot := 0.0, length := 1.5) -> void:
	var b := c.b
	var col := Color(0.55, 0.38, 0.22)
	c.push(p, rot)
	b.box("planks", Vector3(-length * 0.5, 0.42, -0.2), Vector3(length * 0.5, 0.48, 0.2), col)
	b.box("planks", Vector3(-length * 0.5, 0.55, -0.24), Vector3(length * 0.5, 0.85, -0.19), col)
	for x in [-length * 0.4, length * 0.4]:
		b.box("timber", Vector3(x - 0.05, 0.0, -0.18), Vector3(x + 0.05, 0.42, 0.18), c.timber)
		b.box("timber", Vector3(x - 0.04, 0.42, -0.24), Vector3(x + 0.04, 0.85, -0.18), c.timber)
	c.pop()


static func _fence(c: Ctx, a: Vector3, e: Vector3, gap := -1.0) -> void:
	var b := c.b
	var col := Color(0.52, 0.4, 0.27)
	var length := a.distance_to(e)
	var n := maxi(1, roundi(length / 1.2))
	for i in n + 1:
		var t := float(i) / float(n)
		if gap >= 0.0 and absf(t - gap) < 0.6 / length:
			continue
		var p := a.lerp(e, t)
		b.box("planks", p + Vector3(-0.05, -0.1, -0.05), p + Vector3(0.05, 0.9, 0.05), col.darkened(c.rng.randf() * 0.2))
	for hy in [0.4, 0.75]:
		if gap < 0.0:
			b.beam("planks", a + Vector3(0, hy, 0), e + Vector3(0, hy, 0), 0.06, col)
		else:
			var g0 := a.lerp(e, maxf(gap - 0.6 / length, 0.0))
			var g1 := a.lerp(e, minf(gap + 0.6 / length, 1.0))
			b.beam("planks", a + Vector3(0, hy, 0), g0 + Vector3(0, hy, 0), 0.06, col)
			b.beam("planks", g1 + Vector3(0, hy, 0), e + Vector3(0, hy, 0), 0.06, col)


static func _flower_clump(c: Ctx, p: Vector3, r: float, n: int, palette: Array = FLOWERS) -> void:
	var b := c.b
	for i in n:
		var a := c.rng.randf() * TAU
		var rr := sqrt(c.rng.randf()) * r
		var q := p + Vector3(cos(a) * rr, 0, sin(a) * rr)
		b.blob("plain", q + Vector3(0, 0.1, 0), Vector3(0.12, 0.12, 0.12), LEAF.lerp(Color(0.32, 0.55, 0.18), c.rng.randf()), c.rng, 0.2)
		var fc: Color = palette[c.rng.randi_range(0, palette.size() - 1)]
		b.blob("plain", q + Vector3(c.rng.randf_range(-0.04, 0.04), 0.22, c.rng.randf_range(-0.04, 0.04)), Vector3(0.06, 0.05, 0.06), fc)


static func _lavender(c: Ctx, p: Vector3, n: int) -> void:
	var b := c.b
	for i in n:
		var q := p + Vector3(c.rng.randf_range(-0.25, 0.25), 0, c.rng.randf_range(-0.25, 0.25))
		b.blob("plain", q + Vector3(0, 0.12, 0), Vector3(0.18, 0.14, 0.18), Color(0.35, 0.45, 0.3), c.rng, 0.2)
		for k in 5:
			var t := q + Vector3(c.rng.randf_range(-0.14, 0.14), 0.3 + c.rng.randf() * 0.12, c.rng.randf_range(-0.14, 0.14))
			b.blob("plain", t, Vector3(0.03, 0.09, 0.03), Color(0.55, 0.4, 0.85).lerp(Color(0.42, 0.28, 0.72), c.rng.randf()))


## Ivy climbing a wall corner with hanging blossoms (wisteria or roses).
## `p` is the corner at ground level, `out` points away from the wall.
static func _climber(c: Ctx, p: Vector3, out: Vector3, height: float) -> void:
	var b := c.b
	var wisteria := c.rng.randf() < 0.6
	var bloom := Color(0.62, 0.45, 0.88) if wisteria else Color(0.95, 0.45, 0.55)
	var y := 0.2
	var side := out.cross(Vector3.UP).normalized()
	while y < height:
		var spread := 0.15 + 0.35 * (y / height)
		for k in 2:
			var q := p + out * 0.12 + side * c.rng.randf_range(-spread, spread) + Vector3(0, y + c.rng.randf_range(-0.1, 0.1), 0)
			b.blob("plain", q, Vector3(0.2, 0.17, 0.12), LEAF.lerp(Color(0.25, 0.48, 0.14), c.rng.randf()), c.rng, 0.25)
		y += 0.28
	var n := 7 if wisteria else 9
	for i in n:
		var q := p + out * 0.2 + side * c.rng.randf_range(-0.55, 0.55) + Vector3(0, height - c.rng.randf_range(0.0, 0.5), 0)
		if wisteria:
			b.blob("plain", q - Vector3(0, 0.15, 0), Vector3(0.07, 0.2, 0.07), bloom.lerp(Color(0.75, 0.6, 0.95), c.rng.randf() * 0.5))
		else:
			b.blob("plain", q, Vector3(0.06, 0.055, 0.06), bloom.lerp(Color(0.98, 0.85, 0.85), c.rng.randf() * 0.4))


static func _sign(c: Ctx, p: Vector3, col: Color, emblem: Color) -> void:
	# Bracket from the wall with a hanging board.
	var b := c.b
	b.box("metal", p + Vector3(-0.03, 0, 0), p + Vector3(0.03, 0.04, 0.9), Color(0.15, 0.14, 0.13))
	b.beam("metal", p + Vector3(0, -0.3, 0.02), p + Vector3(0, 0.02, 0.5), 0.03, Color(0.15, 0.14, 0.13))
	b.box("planks", p + Vector3(-0.03, -0.55, 0.3), p + Vector3(0.03, -0.05, 0.85), col)
	b.box("plain", p + Vector3(-0.045, -0.42, 0.45), p + Vector3(0.045, -0.18, 0.7), emblem)


static func _bunting(c: Ctx, a: Vector3, e: Vector3, sag := 0.4) -> void:
	var b := c.b
	var n := maxi(3, int(a.distance_to(e) / 0.35))
	var prev := a
	for i in range(1, n + 1):
		var t := float(i) / float(n)
		var p := a.lerp(e, t) - Vector3(0, sin(t * PI) * sag, 0)
		b.beam("plain", prev, p, 0.012, Color(0.9, 0.88, 0.8))
		if i < n:
			var fc: Color = [Color(0.85, 0.2, 0.15), Color(0.95, 0.8, 0.2), Color(0.25, 0.45, 0.75), Color(0.95, 0.95, 0.9), Color(0.3, 0.6, 0.3)][i % 5]
			var dir := (p - prev).normalized() * 0.11
			b.tri("cloth", p - dir, p + dir, p + Vector3(0, -0.24, 0), fc)
			b.tri("cloth", p + dir, p - dir, p + Vector3(0, -0.24, 0), fc)
		prev = p


static func _woodpile(c: Ctx, p: Vector3, rot: float) -> void:
	c.push(p, rot)
	var b := c.b
	for row in 4:
		for i in 6:
			var saved := b.xform
			b.xform = saved * Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(-0.55 + float(i) * 0.2 + (0.1 if row % 2 == 1 else 0.0), 0.1 + float(row) * 0.18, -0.35))
			b.cylinder("planks", Vector3.ZERO, 0.09, 0.09, 0.7, 6, Color(0.6, 0.44, 0.28).darkened(c.rng.randf() * 0.2), true, true)
			b.xform = saved
	b.box("timber", Vector3(-0.7, 0.85, -0.45), Vector3(0.7, 0.9, 0.45), c.timber)
	c.pop()


# =============================================================================
# Building types
# =============================================================================

static func _cottage(c: Ctx, w: float, d: float, stage: int) -> void:
	var thatch := c.rng.randf() < 0.3
	var r := _timber_building(c, w, d, stage, Vector2(0.42, 0.5), 1, true, deg_to_rad(c.rng.randf_range(48.0, 54.0)), {"thatch": thatch, "chimney": c.rng.randf_range(0.2, 0.8)})
	if not r["done"]:
		return
	var x0: float = r["x0"]
	var bw: float = r["w"]
	_flower_clump(c, Vector3(x0 + 0.3, 0, d - 0.25), 0.25, 3)
	if c.rng.randf() < 0.35:
		_climber(c, Vector3(x0 + bw, 0, d - 0.5), Vector3(0.7, 0, 0.7).normalized(), 2.6)
	if c.rng.randf() < 0.6:
		_lavender(c, Vector3(x0 + bw - 0.3, 0, d - 0.25), 2)
	if c.rng.randf() < 0.5:
		_woodpile(c, Vector3(w - 0.15, 0, d * 0.5), PI * 0.5)
	else:
		_barrel(c, Vector3(w - 0.25, 0, d - 0.6), 0.8)


static func _house(c: Ctx, w: float, d: float, stage: int, floors: int, stone_ground: bool) -> void:
	var pitch := deg_to_rad(c.rng.randf_range(50.0, 56.0))
	var r := _timber_building(c, w, d, stage, Vector2(0.35, 0.45), floors, false, pitch, {"stone_ground": stone_ground or c.rng.randf() < 0.3, "chimney": c.rng.randf_range(0.25, 0.75)})
	if not r["done"]:
		return
	var x0: float = r["x0"]
	var bw: float = r["w"]
	if floors >= 3:
		c.push(Vector3(x0 + bw * 0.5 - 1.1, 0, d - 0.3), 0.0)
		_lantern_box(c, Vector3(0.0, 2.2, 0.15))
		c.pop()
	_flower_clump(c, Vector3(x0 + bw - 0.2, 0, d - 0.2), 0.2, 3)
	if c.rng.randf() < 0.4:
		_climber(c, Vector3(x0, 0, d - 0.45), Vector3(-0.7, 0, 0.7).normalized(), 3.2)
	if c.rng.randf() < 0.5:
		_barrel(c, Vector3(x0 + 0.1, 0, d - 0.15), 0.7)


static func _tavern(c: Ctx, w: float, d: float, stage: int) -> void:
	var r := _timber_building(c, w, d, stage, Vector2(0.35, 0.6), 2, true, deg_to_rad(48.0), {"stone_ground": true, "chimney": 0.2, "door_panel": 2})
	if not r["done"]:
		return
	var x0: float = r["x0"]
	var bw: float = r["w"]
	var top: float = r["top"]
	# Second chimney.
	c.b.box("stone", Vector3(x0 + bw * 0.82 - 0.3, top, d * 0.5 + 0.2), Vector3(x0 + bw * 0.82 + 0.3, top + 2.9, d * 0.5 + 0.8), c.stone)
	c.smoke.append(Vector3(x0 + bw * 0.82, top + 3.1, d * 0.5 + 0.5))
	# Hanging sign with a golden tankard.
	c.push(Vector3(x0 + bw * 0.5 + 1.0, 0, d - 0.6), 0.0)
	_sign(c, Vector3(0.0, 2.95, 0.0), Color(0.35, 0.22, 0.12), Color(0.95, 0.75, 0.25))
	c.pop()
	# Lanterns flanking the door and a beer garden.
	_lantern_box(c, Vector3(x0 + bw * 0.5 - 0.95, 2.2, d - 0.48))
	_lantern_box(c, Vector3(x0 + bw * 0.5 + 0.95, 2.2, d - 0.48))
	_bench(c, Vector3(x0 + 0.9, 0, d - 0.1), PI, 1.4)
	_barrel(c, Vector3(x0 + bw - 0.3, 0, d - 0.3), 0.9)
	_barrel(c, Vector3(x0 + bw - 0.9, 0, d - 0.2), 0.9)


static func _healer(c: Ctx, w: float, d: float, stage: int) -> void:
	var r := _timber_building(c, w, d, stage, Vector2(0.4, 0.9), 1, true, deg_to_rad(55.0), {"chimney": 0.7})
	if not r["done"]:
		return
	# Herb garden in front: rows of herbs and lavender.
	for i in 4:
		var x := 0.5 + float(i) * 0.95
		if i % 2 == 0:
			_lavender(c, Vector3(x, 0, d - 0.35), 2)
		else:
			_flower_clump(c, Vector3(x, 0, d - 0.35), 0.25, 3, [Color(0.98, 0.95, 0.9), Color(0.98, 0.82, 0.15)])
	c.push(Vector3(1.0, 0, d - 0.9), 0.0)
	_sign(c, Vector3(0, 2.6, 0.0), Color(0.3, 0.22, 0.15), Color(0.3, 0.65, 0.3))
	c.pop()


static func _workshop(c: Ctx, w: float, d: float, stage: int) -> void:
	var x0 := 0.35
	var z0 := 0.5
	var bw := w - 0.7
	var bd := d - 1.0
	if stage == 0:
		_stakes(c, x0, z0, bw, bd)
		return
	_plinth(c, x0, z0, bw, bd, 0.25)
	if stage < 3:
		if stage == 2:
			_frame_only(c, x0, z0, bw, bd, 1, true, deg_to_rad(35.0))
		_piles(c, w, d, stage)
		return
	var b := c.b
	# Stone back wall and side walls, open front with posts.
	b.box("stone", Vector3(x0, 0.25, z0), Vector3(x0 + bw, 2.7, z0 + 0.4), c.stone)
	b.box("stone", Vector3(x0, 0.25, z0), Vector3(x0 + 0.35, 2.7, z0 + bd), c.stone)
	b.box("plaster", Vector3(x0 + bw - 0.25, 0.25, z0), Vector3(x0 + bw, 2.7, z0 + bd), c.plaster)
	var none: Array[Vector4] = []
	c.push(Vector3(x0 + bw, 0, z0 + bd), PI * 0.5)
	_face_timber(c, bd, 0.25, 2.7, none, 2)
	c.pop()
	for x in [x0 + 0.2, x0 + bw * 0.5, x0 + bw - 0.15]:
		b.box("timber", Vector3(x - 0.1, 0.25, z0 + bd - 0.2), Vector3(x + 0.1, 2.7, z0 + bd), c.timber)
	b.box("timber", Vector3(x0, 2.55, z0 + bd - 0.22), Vector3(x0 + bw, 2.75, z0 + bd + 0.02), c.timber)
	_roof(c, x0, z0, bw, bd, 2.7, deg_to_rad(32.0), true, {"overhang": 0.7, "chimney": -1.0})
	# Forge with glowing coals and its chimney.
	b.box("stone", Vector3(x0 + 0.4, 0.25, z0 + 0.4), Vector3(x0 + 1.5, 1.0, z0 + 1.3), c.stone.darkened(0.1))
	b.box("ember", Vector3(x0 + 0.55, 1.0, z0 + 0.55), Vector3(x0 + 1.35, 1.06, z0 + 1.15), Color.WHITE)
	b.box("stone", Vector3(x0 + 0.6, 1.0, z0 + 0.4), Vector3(x0 + 1.3, 5.0, z0 + 0.85), c.stone.darkened(0.15))
	c.smoke.append(Vector3(x0 + 0.95, 5.2, z0 + 0.62))
	c.glow(Vector3(x0 + 0.95, 1.6, z0 + 1.2))
	# Anvil on a stump, workbench and tools.
	b.cylinder("planks", Vector3(x0 + 2.2, 0.25, z0 + 1.8), 0.25, 0.25, 0.5, 8, Color(0.5, 0.36, 0.22))
	b.box("metal", Vector3(x0 + 1.95, 0.75, z0 + 1.7), Vector3(x0 + 2.45, 0.95, z0 + 1.9), Color(0.22, 0.22, 0.24))
	b.box("metal", Vector3(x0 + 2.45, 0.85, z0 + 1.75), Vector3(x0 + 2.65, 0.93, z0 + 1.85), Color(0.22, 0.22, 0.24))
	b.box("planks", Vector3(x0 + 0.5, 0.95, z0 + bd - 0.7), Vector3(x0 + 1.7, 1.05, z0 + bd - 0.25), Color(0.55, 0.4, 0.25))
	for x in [x0 + 0.6, x0 + 1.6]:
		b.box("timber", Vector3(x - 0.05, 0.25, z0 + bd - 0.65), Vector3(x + 0.05, 0.95, z0 + bd - 0.3), c.timber)
	_barrel(c, Vector3(w - 0.4, 0, d - 0.3), 0.8)
	_crate(c, Vector3(0.5, 0, d - 0.3), 0.5, 0.3)


static func _storehouse(c: Ctx, w: float, d: float, stage: int) -> void:
	var x0 := 0.35
	var z0 := 0.45
	var bw := w - 0.7
	var bd := d - 1.0
	if stage == 0:
		_stakes(c, x0, z0, bw, bd)
		return
	_plinth(c, x0, z0, bw, bd, 0.6)
	if stage < 3:
		if stage == 2:
			_frame_only(c, x0, z0, bw, bd, 1, true, deg_to_rad(45.0))
		_piles(c, w, d, stage)
		return
	var b := c.b
	var wood := Color(0.55, 0.38, 0.22)
	b.box("planks", Vector3(x0, 0.6, z0), Vector3(x0 + bw, 3.4, z0 + bd), wood, 0.8)
	# Corner posts and a beam.
	for x in [x0, x0 + bw]:
		for z in [z0, z0 + bd]:
			b.box("timber", Vector3(x - 0.1, 0.6, z - 0.1), Vector3(x + 0.1, 3.4, z + 0.1), c.timber)
	b.box("timber", Vector3(x0 - 0.05, 3.2, z0 + bd - 0.05), Vector3(x0 + bw + 0.05, 3.4, z0 + bd + 0.1), c.timber)
	# Big double door.
	var cx := x0 + bw * 0.5
	c.push(Vector3(0, 0, z0 + bd), 0.0)
	b.box("planks", Vector3(cx - 1.1, 0.6, 0.0), Vector3(cx - 0.02, 2.9, 0.06), wood.darkened(0.2))
	b.box("planks", Vector3(cx + 0.02, 0.6, 0.0), Vector3(cx + 1.1, 2.9, 0.06), wood.darkened(0.2))
	b.beam("timber", Vector3(cx - 1.05, 0.7, 0.07), Vector3(cx - 0.07, 2.8, 0.07), 0.1, c.timber)
	b.beam("timber", Vector3(cx + 1.05, 0.7, 0.07), Vector3(cx + 0.07, 2.8, 0.07), 0.1, c.timber)
	b.box("timber", Vector3(cx - 1.2, 2.9, -0.02), Vector3(cx + 1.2, 3.05, 0.1), c.timber)
	b.box("stone", Vector3(cx - 1.3, -0.3, 0.0), Vector3(cx + 1.3, 0.55, 0.6), c.stone)
	c.light(Vector3(cx, 3.2, 0.9))
	c.pop()
	_roof(c, x0, z0, bw, bd, 3.4, deg_to_rad(42.0), true, {"overhang": 0.6, "gable_window": true})
	# Goods outside.
	_crate(c, Vector3(0.4, 0, d - 0.3), 0.55, 0.2)
	_crate(c, Vector3(0.45, 0.55, d - 0.3), 0.45, -0.3)
	_sack(c, Vector3(w - 0.5, 0, d - 0.25))
	_sack(c, Vector3(w - 0.9, 0, d - 0.2))
	_barrel(c, Vector3(w - 0.35, 0, d - 0.75), 0.8)


static func _woodcutter(c: Ctx, w: float, d: float, stage: int) -> void:
	var x0 := 0.4
	var z0 := 0.4
	var bw := w * 0.62
	var bd := d - 1.4
	if stage == 0:
		_stakes(c, x0, z0, bw, bd)
		return
	_plinth(c, x0, z0, bw, bd, 0.3)
	if stage < 3:
		if stage == 2:
			_frame_only(c, x0, z0, bw, bd, 1, true, deg_to_rad(42.0))
		_piles(c, w, d, stage)
		return
	var b := c.b
	var wood := Color(0.48, 0.33, 0.2)
	b.box("planks", Vector3(x0, 0.3, z0), Vector3(x0 + bw, 2.5, z0 + bd), wood, 0.8)
	c.push(Vector3(x0, 0, z0 + bd), 0.0)
	_door(c, bw * 0.35, 0.3, 0.85, 1.9)
	_window(c, bw * 0.78, 1.2, 0.45, 0.55, true, false)
	c.pop()
	_roof(c, x0, z0, bw, bd, 2.5, deg_to_rad(40.0), true, {"overhang": 0.45, "chimney": 0.8})
	# Log stacks and a chopping block with an axe.
	_logs(c, Vector3(x0 + bw + 0.65, 0, z0 + 1.0), 10, 2.0)
	_woodpile(c, Vector3(x0 + bw * 0.5, 0, d - 0.5), 0.0)
	b.cylinder("planks", Vector3(w - 0.5, 0, d - 0.4), 0.28, 0.28, 0.45, 9, Color(0.55, 0.4, 0.26))
	b.beam("timber", Vector3(w - 0.5, 0.45, d - 0.4), Vector3(w - 0.35, 1.05, d - 0.55), 0.04, Color(0.5, 0.36, 0.22))
	b.box("metal", Vector3(w - 0.58, 0.42, d - 0.45), Vector3(w - 0.42, 0.6, d - 0.36), Color(0.5, 0.5, 0.52))


static func _waterwheel_mesh(radius: float, width: float) -> ArrayMesh:
	var b := MeshBuilder.new()
	var col := Color(0.42, 0.3, 0.18)
	var n := 12
	# Axis along local X: build in YZ plane.
	for side in [-width * 0.5, width * 0.5]:
		for i in n:
			var a0 := TAU * float(i) / float(n)
			var a1 := TAU * float(i + 1) / float(n)
			var p0 := Vector3(side, sin(a0) * radius, cos(a0) * radius)
			var p1 := Vector3(side, sin(a1) * radius, cos(a1) * radius)
			b.beam("timber", p0, p1, 0.12, col)
		for i in 6:
			var a := TAU * float(i) / 6.0
			b.beam("timber", Vector3(side, 0, 0), Vector3(side, sin(a) * radius, cos(a) * radius), 0.09, col)
	for i in n:
		var a := TAU * (float(i) + 0.5) / float(n)
		var dir := Vector3(0, sin(a), cos(a))
		var tang := Vector3(0, cos(a), -sin(a))
		var p := dir * (radius - 0.2)
		var basis := Basis(Vector3.RIGHT, dir, tang)
		b.xform = Transform3D(basis, p)
		b.box("planks", Vector3(-width * 0.5, -0.22, -0.03), Vector3(width * 0.5, 0.22, 0.03), col.lightened(0.1))
		b.xform = Transform3D.IDENTITY
	b.cylinder("timber", Vector3(-width * 0.5 - 0.3, 0, 0), 0.12, 0.12, 0.01, 6, col)
	var saved := b.xform
	b.xform = Transform3D(Basis(Vector3.FORWARD, PI * 0.5), Vector3(-width * 0.5 - 0.35, 0, 0))
	b.cylinder("timber", Vector3.ZERO, 0.13, 0.13, width + 0.7, 8, col.darkened(0.2))
	b.xform = saved
	return b.commit(ViewMaterials.building_materials())


## Classic common sails (Dutch/English windmill): each arm (the whip) runs
## through the middle of a rectangular lattice that starts a quarter of the
## radius out from the hub, widens a little towards the tip, with crossbars
## over the full width on both sides of the whip, rails along both edges and
## sailcloth spread over the lattice behind it (the inner bays left open).
## The four sails are mirror-symmetric about their whips, so no angle shows a
## hooked cross. Turns about local Z; the front faces +Z.
static func _sails_mesh(radius: float) -> ArrayMesh:
	var b := MeshBuilder.new()
	var wood := Color(0.45, 0.33, 0.2)
	var frame := Color(0.6, 0.47, 0.32)
	var cloth := Color(0.94, 0.9, 0.8)
	var r0 := radius * 0.24
	var hw0 := radius * 0.085
	var hw1 := radius * 0.115
	var bars := 9
	for i in 4:
		var a := TAU * float(i) / 4.0 + PI * 0.25
		var dir := Vector3(cos(a), sin(a), 0)
		var perp := Vector3(-sin(a), cos(a), 0)
		# Whip: from the hub through the middle of the sail to the tip.
		b.beam("timber", Vector3(0, 0, 0.05), dir * (radius + 0.15) + Vector3(0, 0, 0.05), 0.13, wood)
		var hw := func(t: float) -> float: return lerpf(hw0, hw1, t)
		var at := func(t: float) -> Vector3: return dir * lerpf(r0, radius, t)
		# Rails along both edges.
		for s in [-1.0, 1.0]:
			b.beam("timber", at.call(0.0) + perp * s * hw0 + Vector3(0, 0, 0.06), at.call(1.0) + perp * s * hw1 + Vector3(0, 0, 0.06), 0.05, frame)
		# Crossbars over the full width, both sides of the whip.
		for k in bars + 1:
			var t := float(k) / float(bars)
			var p: Vector3 = at.call(t) + Vector3(0, 0, 0.07)
			var h: float = hw.call(t)
			b.beam("timber", p - perp * h, p + perp * h, 0.04, frame)
		# Sailcloth behind the lattice on both halves; the two inner bays stay
		# open (a sail partly reefed towards the hub).
		var c0 := 2.0 / float(bars)
		for s in [-1.0, 1.0]:
			var q0: Vector3 = at.call(c0) + perp * s * 0.07
			var q1: Vector3 = at.call(1.0) + perp * s * 0.07
			var q2: Vector3 = at.call(1.0) + perp * s * hw1 * 0.97
			var q3: Vector3 = at.call(c0) + perp * s * float(hw.call(c0)) * 0.97
			var cz := Vector3(0, 0, 0.01)
			for face in [1.0, -1.0]:
				b.quad_uv("cloth", q0 + cz, q1 + cz, q2 + cz, q3 + cz, Vector2.ZERO, Vector2(1, 0), Vector2(1, 1), Vector2(0, 1),
						cloth, Vector3(0, 0, face))
	# Hub boss and the end of the windshaft.
	var saved := b.xform
	b.xform = Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0, 0, 0.2))
	b.cylinder("timber", Vector3.ZERO, 0.3, 0.24, 0.7, 10, wood.darkened(0.15))
	b.xform = saved
	b.blob("metal", Vector3(0, 0, 0.22), Vector3(0.18, 0.18, 0.1), Color(0.2, 0.19, 0.18))
	return b.commit(ViewMaterials.building_materials())


static func _mill(c: Ctx, w: float, d: float, stage: int, near_water: bool) -> void:
	var r := _timber_building(c, w, d, stage, Vector2(0.5, 0.55), 2, true, deg_to_rad(46.0), {"stone_ground": true, "chimney": 0.15})
	if not r["done"]:
		return
	var x0: float = r["x0"]
	var bw: float = r["w"]
	var z0: float = r["z0"]
	var bd: float = r["d"]
	if near_water:
		var hub := Vector3(x0 + bw + 0.65, 1.3, z0 + bd * 0.5)
		c.b.box("timber", Vector3(x0 + bw, 1.2, hub.z - 0.15), Vector3(hub.x + 0.5, 1.4, hub.z + 0.15), c.timber)
		c.b.box("stone", Vector3(hub.x + 0.45, -0.8, hub.z - 0.4), Vector3(hub.x + 0.8, 1.3, hub.z + 0.4), c.stone)
		# Wooden flume bringing water to the wheel.
		c.b.box("planks", Vector3(hub.x - 0.4, 3.0, hub.z - 0.45), Vector3(hub.x + 0.4, 3.15, hub.z + 3.5), Color(0.45, 0.32, 0.2))
		c.spinners.append({"mesh": _waterwheel_mesh(1.75, 0.7), "pos": c.b.xform * hub, "axis": Vector3(1, 0, 0), "speed": -0.6})
	else:
		var hub2 := Vector3(x0 + bw * 0.5, r["top"] + 1.2, z0 + bd + 0.55)
		c.spinners.append({"mesh": _sails_mesh(4.0), "pos": hub2, "axis": Vector3(0, 0, 1), "speed": 0.5})
	# Bakery oven on the west side.
	var b := c.b
	b.box("stone", Vector3(0.05, 0.0, z0 + 0.4), Vector3(x0 + 0.05, 1.3, z0 + 1.8), c.stone.darkened(0.08))
	b.cylinder("stone", Vector3(0.25, 1.3, z0 + 1.1), 0.55, 0.15, 0.6, 8, c.stone.darkened(0.08))
	_sack(c, Vector3(x0 + 0.5, 0, d - 0.25))
	_sack(c, Vector3(x0 + 0.95, 0, d - 0.2))
	_crate(c, Vector3(x0 + bw - 0.4, 0, d - 0.3), 0.5, 0.4)


static func _stall(c: Ctx, p: Vector3, rot: float, colors: Array, goods: int) -> void:
	var b := c.b
	c.push(p, rot)
	var wood := Color(0.52, 0.37, 0.22)
	var w := 2.0
	var dd := 1.1
	for x in [-w * 0.5, w * 0.5]:
		b.box("timber", Vector3(x - 0.05, 0, -dd * 0.5 - 0.05), Vector3(x + 0.05, 2.3, -dd * 0.5 + 0.05), wood)
		b.box("timber", Vector3(x - 0.05, 0, dd * 0.5 - 0.05), Vector3(x + 0.05, 1.9, dd * 0.5 + 0.05), wood)
	b.box("planks", Vector3(-w * 0.5, 0.82, -dd * 0.5 + 0.05), Vector3(w * 0.5, 0.9, dd * 0.5), wood.lightened(0.1))
	b.box("planks", Vector3(-w * 0.5, 0.2, dd * 0.5 - 0.06), Vector3(w * 0.5, 0.82, dd * 0.5), wood)
	# Cloth skirt in the stall colour.
	b.box("cloth", Vector3(-w * 0.5 + 0.05, 0.35, dd * 0.5), Vector3(w * 0.5 - 0.05, 0.88, dd * 0.5 + 0.02), colors[0])
	# Striped awning sloping to the front.
	var strips := 8
	for i in strips:
		var x0 := -w * 0.5 - 0.15 + (w + 0.3) * float(i) / float(strips)
		var x1 := -w * 0.5 - 0.15 + (w + 0.3) * float(i + 1) / float(strips)
		var col: Color = colors[i % 2]
		var a := Vector3(x0, 2.35, -dd * 0.5 - 0.1)
		var bb := Vector3(x1, 2.35, -dd * 0.5 - 0.1)
		var cc := Vector3(x1, 1.85, dd * 0.5 + 0.45)
		var e := Vector3(x0, 1.85, dd * 0.5 + 0.45)
		b.quad_uv("cloth", a, bb, cc, e, Vector2.ZERO, Vector2(1, 0), Vector2(1, 1), Vector2(0, 1), col, Vector3(0, 1, 0.3))
		b.quad_uv("cloth", a, bb, cc, e, Vector2.ZERO, Vector2(1, 0), Vector2(1, 1), Vector2(0, 1), col.darkened(0.2), Vector3(0, -1, -0.3))
		# Scalloped valance.
		b.tri_n("cloth", e, cc, (e + cc) * 0.5 + Vector3(0, -0.2, 0), col, Vector3(0, 0, 1))
		b.tri_n("cloth", e, cc, (e + cc) * 0.5 + Vector3(0, -0.2, 0), col, Vector3(0, 0, -1))
	# Goods.
	var palette := [
		[Color(0.8, 0.12, 0.1), Color(0.9, 0.3, 0.12)],   # apples
		[Color(0.7, 0.48, 0.25), Color(0.82, 0.6, 0.32)],  # bread
		[Color(0.35, 0.6, 0.2), Color(0.5, 0.7, 0.25)],    # cabbages
		[Color(0.92, 0.5, 0.1), Color(0.95, 0.7, 0.2)],    # pumpkins / carrots
		[Color(0.95, 0.85, 0.4), Color(0.9, 0.78, 0.3)],   # cheese
	]
	for k in 3:
		var g: Array = palette[(goods + k) % palette.size()]
		var bx := -w * 0.5 + 0.4 + float(k) * 0.62
		b.box("planks", Vector3(bx - 0.25, 0.9, -0.3), Vector3(bx + 0.25, 1.0, 0.25), Color(0.6, 0.45, 0.28))
		for i in 7:
			var q := Vector3(bx + c.rng.randf_range(-0.18, 0.18), 1.05 + c.rng.randf() * 0.06, c.rng.randf_range(-0.22, 0.18))
			var sz := 0.06 if (goods + k) % palette.size() == 0 else 0.09
			b.blob("plain", q, Vector3(sz, sz * 0.85, sz), (g[i % 2] as Color), c.rng, 0.1)
	_crate(c, Vector3(w * 0.5 + 0.3, 0, -0.1), 0.45, 0.3)
	b.blob("planks", Vector3(-w * 0.5 - 0.3, 0.2, 0.2), Vector3(0.25, 0.2, 0.25), Color(0.7, 0.55, 0.3))
	c.glow(Vector3(0, 2.1, 0.3))
	c.pop()


static func _market(c: Ctx, w: float, d: float, stage: int) -> void:
	if stage == 0:
		_stakes(c, 0.4, 0.4, w - 0.8, d - 0.8)
		return
	if stage < 3:
		_piles(c, w, d - 1.0, stage)
		return
	var cloths := CLOTHS.duplicate()
	var start := c.rng.randi_range(0, 3)
	_stall(c, Vector3(1.4, 0, 1.3), PI, cloths[start % 4], 0)
	_stall(c, Vector3(w - 1.3, 0, 1.6), -PI * 0.5, cloths[(start + 1) % 4], 1)
	_stall(c, Vector3(1.6, 0, d - 1.4), 0.0, cloths[(start + 2) % 4], 2)
	_stall(c, Vector3(w - 1.5, 0, d - 1.2), PI * 0.25, cloths[(start + 3) % 4], 3)
	_bunting(c, Vector3(0.9, 2.3, 0.75), Vector3(w - 0.75, 2.3, 1.1), 0.35)
	_bunting(c, Vector3(1.1, 1.9, d - 0.8), Vector3(w - 0.75, 2.3, 1.1), 0.4)
	_barrel(c, Vector3(w * 0.5, 0, d * 0.5 - 0.2), 0.8)
	_crate(c, Vector3(w * 0.5 + 0.5, 0, d * 0.5 + 0.2), 0.5, 0.5)
	_sack(c, Vector3(w * 0.5 - 0.5, 0, d * 0.5 + 0.4))


static func _well(c: Ctx, w: float, d: float, stage: int) -> void:
	var cx := w * 0.5
	var cz := d * 0.5
	if stage == 0:
		_stakes(c, 0.2, 0.2, w - 0.4, d - 0.4)
		return
	var b := c.b
	b.cylinder("stone", Vector3(cx, -0.5, cz), 0.75, 0.75, 1.2 if stage >= 3 else 0.6, 10, c.stone, true, false)
	if stage < 3:
		return
	b.cylinder("stone", Vector3(cx, 0.7, cz), 0.82, 0.82, 0.12, 10, c.stone.lightened(0.1), true, false)
	b.cylinder("plain", Vector3(cx, 0.72, cz), 0.6, 0.6, 0.02, 10, Color(0.05, 0.08, 0.1), true, true)
	for s in [-1.0, 1.0]:
		b.box("timber", Vector3(cx + s * 0.7 - 0.07, 0.6, cz - 0.07), Vector3(cx + s * 0.7 + 0.07, 2.2, cz + 0.07), c.timber)
	b.beam("timber", Vector3(cx - 0.75, 1.65, cz), Vector3(cx + 0.75, 1.65, cz), 0.1, c.timber)
	b.beam("plain", Vector3(cx, 1.6, cz), Vector3(cx, 1.05, cz), 0.02, Color(0.7, 0.6, 0.4))
	b.cylinder("planks", Vector3(cx, 0.85, cz), 0.14, 0.16, 0.22, 8, Color(0.5, 0.35, 0.2))
	_roof(c, cx - 0.85, cz - 0.65, 1.7, 1.3, 2.15, deg_to_rad(45.0), true, {"overhang": 0.25, "gable_overhang": 0.15})
	_flower_clump(c, Vector3(cx + 0.9, 0, cz + 0.75), 0.2, 3)


static func _fountain(c: Ctx, w: float, d: float, stage: int) -> void:
	var cx := w * 0.5
	var cz := d * 0.5
	if stage == 0:
		_stakes(c, 0.3, 0.3, w - 0.6, d - 0.6)
		return
	var b := c.b
	var sc := c.stone.lightened(0.08)
	b.cylinder("stone", Vector3(cx, -0.4, cz), 1.75, 1.75, 0.95, 8, sc, true, false)
	if stage < 3:
		return
	b.cylinder("pool", Vector3(cx, 0.55, cz), 1.62, 1.62, 0.05, 16, Color(0.2, 0.42, 0.46), true, true)
	for i in 16:
		var a0 := TAU * float(i) / 16.0
		var a1 := TAU * float(i + 1) / 16.0
		b.beam("stone", Vector3(cx + cos(a0) * 1.7, 0.66, cz + sin(a0) * 1.7), Vector3(cx + cos(a1) * 1.7, 0.66, cz + sin(a1) * 1.7), 0.2, sc.lightened(0.1))
	b.cylinder("stone", Vector3(cx, 0.4, cz), 0.32, 0.25, 1.1, 8, sc, true, true)
	b.cylinder("stone", Vector3(cx, 1.45, cz), 0.25, 0.8, 0.22, 10, sc, true, true)
	b.cylinder("pool", Vector3(cx, 1.67, cz), 0.7, 0.7, 0.02, 12, Color(0.2, 0.42, 0.46), true, true)
	b.cylinder("stone", Vector3(cx, 1.6, cz), 0.12, 0.08, 0.5, 6, sc, true, true)
	b.blob("stone", Vector3(cx, 2.15, cz), Vector3(0.14, 0.14, 0.14), sc)
	for i in 4:
		var a := TAU * float(i) / 4.0 + PI * 0.25
		_flower_clump(c, Vector3(cx + cos(a) * 2.0, 0, cz + sin(a) * 2.0) * Vector3(1, 1, 1), 0.2, 2)


static func _shrine(c: Ctx, w: float, d: float, stage: int) -> void:
	var cx := w * 0.5
	var cz := d * 0.5
	if stage == 0:
		_stakes(c, 0.3, 0.3, w - 0.6, d - 0.6)
		return
	var b := c.b
	b.box("stone", Vector3(0.3, -0.5, 0.3), Vector3(w - 0.3, 0.25, d - 0.3), c.stone)
	b.box("stone", Vector3(0.7, 0.25, 0.7), Vector3(w - 0.7, 0.5, d - 0.7), c.stone.lightened(0.05))
	if stage < 3:
		_stone_pile(c, Vector3(cx, 0.5, cz), 4)
		return
	# Pedestal and a robed figure raising a glowing orb.
	var marble := Color(0.9, 0.88, 0.82)
	b.box("stone", Vector3(cx - 0.4, 0.5, cz - 0.4), Vector3(cx + 0.4, 1.4, cz + 0.4), c.stone.lightened(0.12))
	b.box("stone", Vector3(cx - 0.5, 1.4, cz - 0.5), Vector3(cx + 0.5, 1.5, cz + 0.5), c.stone.lightened(0.15))
	b.cylinder("plain", Vector3(cx, 1.5, cz), 0.42, 0.2, 1.4, 10, marble, true, true)
	b.blob("plain", Vector3(cx, 3.05, cz), Vector3(0.17, 0.2, 0.17), marble)
	b.blob("plain", Vector3(cx, 2.85, cz), Vector3(0.25, 0.12, 0.2), marble)
	b.beam("plain", Vector3(cx + 0.2, 2.75, cz), Vector3(cx + 0.45, 3.4, cz + 0.1), 0.09, marble)
	b.beam("plain", Vector3(cx - 0.2, 2.75, cz), Vector3(cx - 0.15, 2.3, cz + 0.25), 0.09, marble)
	b.blob("ember", Vector3(cx + 0.48, 3.55, cz + 0.12), Vector3(0.13, 0.13, 0.13), Color.WHITE)
	c.glow(Vector3(cx + 0.48, 3.55, cz + 0.12))
	# Candles and flowers.
	for i in 5:
		var a := TAU * float(i) / 5.0
		var p := Vector3(cx + cos(a) * 0.62, 0.5, cz + sin(a) * 0.62)
		b.cylinder("plain", p, 0.04, 0.04, 0.18, 5, Color(0.95, 0.92, 0.8))
		b.blob("ember", p + Vector3(0, 0.22, 0), Vector3(0.025, 0.04, 0.025), Color.WHITE)
	for p in [Vector3(0.5, 0.25, 0.5), Vector3(w - 0.5, 0.25, 0.5), Vector3(0.5, 0.25, d - 0.5), Vector3(w - 0.5, 0.25, d - 0.5)]:
		_lavender(c, p, 1)


static func _chapel(c: Ctx, w: float, d: float, stage: int) -> void:
	var x0 := 0.45
	var z0 := 0.45
	var bw := w - 0.9
	var bd := d - 2.4
	var b := c.b
	if stage == 0:
		_stakes(c, x0, z0, bw, d - 0.9)
		return
	_plinth(c, x0, z0, bw, d - 0.9, 0.6)
	if stage < 3:
		if stage == 2:
			_frame_only(c, x0, z0, bw, bd, 2, false, deg_to_rad(55.0))
		_piles(c, w, d, stage)
		return
	var wall_h := 5.0
	var sc := c.stone.lightened(0.05)
	c.stone = sc
	b.box("stone", Vector3(x0, 0.6, z0), Vector3(x0 + bw, wall_h, z0 + bd), sc, 0.85)
	# Tall arched windows and buttresses on the long sides.
	for side in [0, 1]:
		if side == 0:
			c.push(Vector3(x0 + bw, 0, z0 + bd), PI * 0.5)
		else:
			c.push(Vector3(x0, 0, z0), -PI * 0.5)
		var n := 3
		for i in n:
			var cx := bd * (float(i) + 0.5) / float(n)
			b.quad("glass", Vector3(cx - 0.32, 3.9, 0.02), Vector3(cx + 0.32, 3.9, 0.02), Vector3(cx + 0.32, 1.7, 0.02), Vector3(cx - 0.32, 1.7, 0.02), Color.WHITE, Vector2.ZERO, Vector2(0.64, 2.2))
			b.tri("glass", Vector3(cx - 0.32, 3.9, 0.02), Vector3(cx, 4.3, 0.02), Vector3(cx + 0.32, 3.9, 0.02), Color.WHITE, Vector2(0, 0), Vector2(0.32, -0.4), Vector2(0.64, 0))
			b.box("stone", Vector3(cx - 0.45, 1.55, -0.02), Vector3(cx + 0.45, 1.7, 0.14), sc.lightened(0.1))
			b.beam("stone", Vector3(cx - 0.42, 3.85, 0.04), Vector3(cx, 4.42, 0.04), 0.12, sc.lightened(0.1))
			b.beam("stone", Vector3(cx + 0.42, 3.85, 0.04), Vector3(cx, 4.42, 0.04), 0.12, sc.lightened(0.1))
			c.light(Vector3(cx, 2.6, 1.0))
		for i in n + 1:
			var bx := bd * float(i) / float(n)
			b.box("stone", Vector3(bx - 0.22, 0.6, 0.0), Vector3(bx + 0.22, 3.4, 0.5), sc.darkened(0.04))
			b.box("stone", Vector3(bx - 0.22, 0.6, 0.0), Vector3(bx + 0.22, 1.5, 0.75), sc.darkened(0.04))
		c.pop()
	_roof(c, x0, z0, bw, bd, wall_h, deg_to_rad(56.0), false, {"overhang": 0.45, "gable_overhang": 0.3, "stone_gable": true, "gable_window": false})
	# Rose window on the rear gable (visible from the plaza side too).
	# Bell tower in front.
	var tw := 2.3
	var tx0 := x0 + bw * 0.5 - tw * 0.5
	var tz0 := z0 + bd - 0.3
	var th := 10.5
	b.box("stone", Vector3(tx0, 0.6, tz0), Vector3(tx0 + tw, th, tz0 + tw), sc, 0.85)
	b.box("stone", Vector3(tx0 - 0.1, th - 3.0, tz0 - 0.1), Vector3(tx0 + tw + 0.1, th - 2.85, tz0 + tw + 0.1), sc.lightened(0.1))
	b.box("stone", Vector3(tx0 - 0.12, th - 0.15, tz0 - 0.12), Vector3(tx0 + tw + 0.12, th, tz0 + tw + 0.12), sc.lightened(0.1))
	for f in 4:
		var yaw := PI * 0.5 * float(f)
		var center := Vector3(tx0 + tw * 0.5, 0, tz0 + tw * 0.5)
		var off := Vector3(sin(yaw), 0, cos(yaw)) * tw * 0.5
		var right := Vector3(cos(yaw), 0, -sin(yaw))
		c.push(center + off - right * tw * 0.5, yaw)
		# Belfry opening (dark) with an arch.
		b.quad("plain", Vector3(0.6, th - 0.6, 0.02), Vector3(tw - 0.6, th - 0.6, 0.02), Vector3(tw - 0.6, th - 2.6, 0.02), Vector3(0.6, th - 2.6, 0.02), Color(0.05, 0.04, 0.04))
		b.tri("plain", Vector3(0.6, th - 0.6, 0.02), Vector3(tw * 0.5, th - 0.25, 0.02), Vector3(tw - 0.6, th - 0.6, 0.02), Color(0.05, 0.04, 0.04))
		if f == 0:
			# Round window (clock-like) above the door.
			b.cylinder("glass", Vector3(tw * 0.5, th - 4.2, 0.0), 0.5, 0.5, 0.01, 12, Color.WHITE)
			var saved := b.xform
			b.xform = saved * Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(tw * 0.5, th - 4.2, 0.03))
			b.cylinder("glass", Vector3.ZERO, 0.55, 0.55, 0.02, 14, Color.WHITE, true, false)
			b.xform = saved
			c.light(Vector3(tw * 0.5, th - 4.2, 0.8))
		c.pop()
	# Bell.
	b.cylinder("metal", Vector3(tx0 + tw * 0.5, th - 2.3, tz0 + tw * 0.5), 0.45, 0.2, 0.7, 10, Color(0.75, 0.55, 0.2))
	# Pyramid roof with a golden cross.
	var apex := Vector3(tx0 + tw * 0.5, th + 3.4, tz0 + tw * 0.5)
	var corners := [Vector3(tx0 - 0.25, th, tz0 - 0.25), Vector3(tx0 + tw + 0.25, th, tz0 - 0.25), Vector3(tx0 + tw + 0.25, th, tz0 + tw + 0.25), Vector3(tx0 - 0.25, th, tz0 + tw + 0.25)]
	for i in 4:
		var a: Vector3 = corners[i]
		var e: Vector3 = corners[(i + 1) % 4]
		var mid := (a + e) * 0.5
		var outward := (mid - Vector3(apex.x, mid.y, apex.z)).normalized() + Vector3(0, 0.5, 0)
		var sl := a.distance_to(apex)
		b.tri_n("roof", a, e, apex, c.roof, outward, Vector2(0, sl), Vector2(a.distance_to(e), sl), Vector2(a.distance_to(e) * 0.5, 0))
	b.beam("metal", apex, apex + Vector3(0, 1.1, 0), 0.08, Color(0.95, 0.75, 0.25))
	b.beam("metal", apex + Vector3(-0.3, 0.75, 0), apex + Vector3(0.3, 0.75, 0), 0.07, Color(0.95, 0.75, 0.25))
	c.top(apex.y + 1.1)
	# Door, steps and banners on the tower front.
	c.push(Vector3(tx0, 0, tz0 + tw), 0.0)
	b.box("planks", Vector3(tw * 0.5 - 0.6, 0.6, -0.05), Vector3(tw * 0.5 + 0.6, 2.9, 0.03), c.door)
	b.beam("stone", Vector3(tw * 0.5 - 0.75, 2.8, 0.06), Vector3(tw * 0.5, 3.4, 0.06), 0.18, sc.lightened(0.12))
	b.beam("stone", Vector3(tw * 0.5 + 0.75, 2.8, 0.06), Vector3(tw * 0.5, 3.4, 0.06), 0.18, sc.lightened(0.12))
	b.box("stone", Vector3(tw * 0.5 - 0.78, 0.6, -0.02), Vector3(tw * 0.5 - 0.6, 2.85, 0.1), sc.lightened(0.12))
	b.box("stone", Vector3(tw * 0.5 + 0.6, 0.6, -0.02), Vector3(tw * 0.5 + 0.78, 2.85, 0.1), sc.lightened(0.12))
	for s in 3:
		b.box("stone", Vector3(-0.4, -0.4, 0.0), Vector3(tw + 0.4, 0.6 - float(s) * 0.2, 0.35 + float(s) * 0.35), sc.darkened(0.03 * float(s)))
	for s in [-1.0, 1.0]:
		var bx: float = tw * 0.5 + s * 1.5
		b.box("metal", Vector3(bx - 0.03, 4.4, 0.0), Vector3(bx + 0.03, 4.46, 0.35), Color(0.2, 0.18, 0.15))
		b.box("cloth", Vector3(bx - 0.32, 2.2, 0.28), Vector3(bx + 0.32, 4.4, 0.32), Color(0.18, 0.28, 0.62))
		b.box("plain", Vector3(bx - 0.12, 3.3, 0.32), Vector3(bx + 0.12, 3.55, 0.335), Color(0.95, 0.78, 0.3))
	c.light(Vector3(tw * 0.5, 3.0, 1.3))
	c.pop()
	_lavender(c, Vector3(x0 + 0.3, 0.6, d - 0.6), 2)
	_lavender(c, Vector3(x0 + bw - 0.3, 0.6, d - 0.6), 2)


static func _town_hall(c: Ctx, w: float, d: float, stage: int) -> void:
	var r := _timber_building(c, w, d, stage, Vector2(0.4, 0.45), 3, true, deg_to_rad(50.0), {"stone_ground": true, "chimney": 0.15, "door_panel": 3})
	if not r["done"]:
		return
	var x0: float = r["x0"]
	var bw: float = r["w"]
	var z0: float = r["z0"]
	var bd: float = r["d"]
	var top: float = r["top"]
	var rise := bd * 0.5 * tan(deg_to_rad(50.0))
	# Clock turret on the ridge.
	var cx := x0 + bw * 0.5
	var cz := z0 + bd * 0.5
	var b := c.b
	b.box("plaster", Vector3(cx - 0.6, top + rise - 0.6, cz - 0.6), Vector3(cx + 0.6, top + rise + 1.4, cz + 0.6), c.plaster)
	b.cylinder("plain", Vector3(cx, top + rise + 0.6, cz + 0.61), 0.35, 0.35, 0.01, 12, Color(0.95, 0.92, 0.8))
	var apex := Vector3(cx, top + rise + 3.0, cz)
	var cs := [Vector3(cx - 0.8, top + rise + 1.4, cz - 0.8), Vector3(cx + 0.8, top + rise + 1.4, cz - 0.8), Vector3(cx + 0.8, top + rise + 1.4, cz + 0.8), Vector3(cx - 0.8, top + rise + 1.4, cz + 0.8)]
	for i in 4:
		var a: Vector3 = cs[i]
		var e: Vector3 = cs[(i + 1) % 4]
		var mid := (a + e) * 0.5
		b.tri_n("roof", a, e, apex, c.roof, (mid - Vector3(cx, mid.y, cz)).normalized() + Vector3(0, 0.5, 0), Vector2(0, 2), Vector2(1.6, 2), Vector2(0.8, 0))
	c.top(apex.y)
	for s in [-1.0, 1.0]:
		var bx: float = cx + s * 1.8
		b.box("cloth", Vector3(bx - 0.3, 3.2, d - 0.38), Vector3(bx + 0.3, 5.2, d - 0.34), Color(0.62, 0.15, 0.12))
	_lantern_post(c, Vector3(0.4, 0, d - 0.2))
	_lantern_post(c, Vector3(w - 0.9, 0, d - 0.2))


static func _school(c: Ctx, w: float, d: float, stage: int) -> void:
	var r := _timber_building(c, w, d, stage, Vector2(0.45, 1.2), 2, true, deg_to_rad(48.0), {"chimney": 0.8})
	if not r["done"]:
		return
	# Little bell gable and a yard fence.
	var x0: float = r["x0"]
	var bw: float = r["w"]
	c.b.box("timber", Vector3(x0 + bw * 0.3 - 0.4, r["top"] + 2.2, d * 0.5 - 0.1), Vector3(x0 + bw * 0.3 + 0.4, r["top"] + 3.2, d * 0.5 + 0.1), c.timber)
	c.b.cylinder("metal", Vector3(x0 + bw * 0.3, r["top"] + 2.4, d * 0.5), 0.2, 0.1, 0.35, 8, Color(0.75, 0.55, 0.2))
	_fence(c, Vector3(0.2, 0, d - 0.15), Vector3(w - 0.2, 0, d - 0.15), 0.5)
	_bench(c, Vector3(w * 0.25, 0, d - 0.7), 0.0, 1.3)


static func _quarry(c: Ctx, w: float, d: float, stage: int) -> void:
	if stage == 0:
		_stakes(c, 0.3, 0.3, w - 0.6, d - 0.6)
		return
	var b := c.b
	var rock := Color(0.62, 0.6, 0.55)
	# Stepped rock face at the back.
	for i in 3:
		var z := 0.3 + float(i) * 0.7
		var h := 2.6 - float(i) * 0.8
		b.box("stone", Vector3(0.3, -0.5, z), Vector3(w - 0.3, h, z + 0.75), rock.darkened(0.05 * float(i)))
	for i in 7:
		b.blob("rock", Vector3(c.rng.randf_range(0.5, w - 0.5), 2.2 + c.rng.randf() * 0.6, c.rng.randf_range(0.2, 1.0)), Vector3(0.6, 0.4, 0.5), rock, c.rng, 0.25)
	if stage < 3:
		return
	# Cut blocks, a crane and a cart.
	for i in 6:
		var p := Vector3(0.7 + float(i % 3) * 0.75, 0.0 + float(i / 3) * 0.42, d - 1.2)
		b.box("stone", p, p + Vector3(0.65, 0.4, 0.5), c.stone.lightened(c.rng.randf() * 0.1))
	var cr := Color(0.5, 0.36, 0.22)
	b.beam("timber", Vector3(w - 1.6, 0, d - 2.2), Vector3(w - 1.2, 3.6, d - 1.8), 0.14, cr)
	b.beam("timber", Vector3(w - 0.8, 0, d - 1.4), Vector3(w - 1.2, 3.6, d - 1.8), 0.14, cr)
	b.beam("timber", Vector3(w - 1.2, 3.5, d - 1.8), Vector3(w - 3.2, 3.9, d - 2.4), 0.11, cr)
	b.beam("plain", Vector3(w - 3.1, 3.85, d - 2.4), Vector3(w - 3.1, 1.6, d - 2.4), 0.02, Color(0.7, 0.6, 0.4))
	b.box("stone", Vector3(w - 3.35, 1.1, d - 2.6), Vector3(w - 2.85, 1.6, d - 2.2), c.stone)
	_cart(c, Vector3(w - 1.0, 0, d - 0.6), 0.3)


static func _cart(c: Ctx, p: Vector3, rot: float) -> void:
	c.push(p, rot)
	var b := c.b
	var col := Color(0.52, 0.36, 0.2)
	b.box("planks", Vector3(-0.6, 0.45, -0.4), Vector3(0.6, 0.55, 0.4), col)
	b.box("planks", Vector3(-0.6, 0.55, -0.4), Vector3(0.6, 0.8, -0.35), col)
	b.box("planks", Vector3(-0.6, 0.55, 0.35), Vector3(0.6, 0.8, 0.4), col)
	for s in [-1.0, 1.0]:
		var saved := b.xform
		b.xform = saved * Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 0.35, s * 0.47 - 0.04))
		b.cylinder("planks", Vector3.ZERO, 0.35, 0.35, 0.08, 10, col.darkened(0.2))
		b.xform = saved
	b.beam("timber", Vector3(0.6, 0.5, -0.15), Vector3(1.6, 0.3, -0.15), 0.06, col)
	b.beam("timber", Vector3(0.6, 0.5, 0.15), Vector3(1.6, 0.3, 0.15), 0.06, col)
	c.pop()


static func _field(c: Ctx, w: float, d: float, stage: int) -> void:
	var b := c.b
	var crop := c.rng.randi_range(0, 9)
	if stage == 0:
		_stakes(c, 0.2, 0.2, w - 0.4, d - 0.4)
		return
	# Fence around (with a gate gap at the front) unless model fences are used.
	var m := 0.15
	if not c.no_fence:
		_fence(c, Vector3(m, 0, m), Vector3(w - m, 0, m))
		_fence(c, Vector3(m, 0, d - m), Vector3(w - m, 0, d - m), 0.5)
		_fence(c, Vector3(m, 0, m), Vector3(m, 0, d - m))
		_fence(c, Vector3(w - m, 0, m), Vector3(w - m, 0, d - m))
	# Furrow ridges.
	var rows := int((w - 0.8) / 0.55)
	for i in rows:
		var x := 0.55 + float(i) * 0.55
		b.box("plain", Vector3(x - 0.16, -0.1, 0.45), Vector3(x + 0.16, 0.07, d - 0.45), Color(0.36, 0.25, 0.15), 0.8)
	if stage == 1:
		return
	var grown := stage >= 3
	for i in rows:
		var x := 0.55 + float(i) * 0.55
		var z := 0.6
		while z < d - 0.6:
			var p := Vector3(x + c.rng.randf_range(-0.05, 0.05), 0.05, z)
			if not grown:
				b.blob("crop", p + Vector3(0, 0.06, 0), Vector3(0.08, 0.08, 0.08), Color(0.35, 0.62, 0.18, 1.0))
			elif crop < 6:
				# Wheat: a tuft of stalks with golden heads.
				for k in 5:
					var off := Vector3(c.rng.randf_range(-0.12, 0.12), 0, c.rng.randf_range(-0.12, 0.12))
					var h := c.rng.randf_range(0.75, 1.0)
					var lean := Vector3(c.rng.randf_range(-0.08, 0.08), 0, c.rng.randf_range(-0.08, 0.08))
					var top := p + off + Vector3(0, h, 0) + lean
					var stalk := Color(0.82, 0.68, 0.32, 0.8)
					b.quad("crop", p + off + Vector3(-0.012, 0, 0), p + off + Vector3(0.012, 0, 0), top + Vector3(0.012, -0.15, 0), top + Vector3(-0.012, -0.15, 0), stalk)
					b.blob("crop", top + Vector3(0, -0.05, 0), Vector3(0.025, 0.09, 0.025), Color(0.93, 0.76, 0.35, 1.0).darkened(c.rng.randf() * 0.15))
			elif crop < 8:
				b.blob("crop", p + Vector3(0, 0.15, 0), Vector3(0.2, 0.17, 0.2), Color(0.42, 0.66, 0.3, 1.0).darkened(c.rng.randf() * 0.15), c.rng, 0.2)
				b.blob("crop", p + Vector3(0, 0.22, 0), Vector3(0.11, 0.1, 0.11), Color(0.7, 0.85, 0.5, 1.0))
			else:
				for k in 3:
					var q := p + Vector3(c.rng.randf_range(-0.1, 0.1), 0, c.rng.randf_range(-0.08, 0.08))
					b.blob("crop", q + Vector3(0, 0.18, 0), Vector3(0.05, 0.2, 0.05), Color(0.3, 0.55, 0.15, 1.0))
			z += 0.36
	if grown and crop < 6 and c.rng.randf() < 0.6:
		_scarecrow(c, Vector3(w * c.rng.randf_range(0.3, 0.7), 0, d * c.rng.randf_range(0.3, 0.7)))
	if grown and crop < 6:
		# Harvested corner: a couple of haystacks.
		_haystack(c, Vector3(w - 0.75, 0, 0.75), 1.0)
		if c.rng.randf() < 0.5:
			_haystack(c, Vector3(w - 1.6, 0, 0.6), 0.75)


static func _haystack(c: Ctx, p: Vector3, s: float) -> void:
	var b := c.b
	b.cylinder("thatch", p + Vector3(0, -0.1, 0), 0.55 * s, 0.5 * s, 0.6 * s, 10, STRAW, false, true)
	b.cylinder("thatch", p + Vector3(0, 0.5 * s, 0), 0.5 * s, 0.05, 0.75 * s, 10, STRAW.darkened(0.06), true, true)
	b.beam("timber", p + Vector3(0, 0.3 * s, 0), p + Vector3(0, 1.45 * s, 0), 0.04, Color(0.45, 0.32, 0.2))


static func _scarecrow(c: Ctx, p: Vector3) -> void:
	var b := c.b
	var wood := Color(0.5, 0.36, 0.22)
	b.box("timber", p + Vector3(-0.04, 0, -0.04), p + Vector3(0.04, 1.9, 0.04), wood)
	b.box("timber", p + Vector3(-0.6, 1.4, -0.03), p + Vector3(0.6, 1.47, 0.03), wood)
	b.blob("cloth", p + Vector3(0, 1.25, 0), Vector3(0.28, 0.35, 0.16), Color(0.55, 0.22, 0.15))
	b.blob("thatch", p + Vector3(0, 1.8, 0), Vector3(0.14, 0.16, 0.14), STRAW)
	b.cylinder("thatch", p + Vector3(0, 1.88, 0), 0.32, 0.08, 0.16, 10, STRAW.darkened(0.1))


static func _garden(c: Ctx, w: float, d: float, stage: int) -> void:
	if stage == 0:
		_stakes(c, 0.2, 0.2, w - 0.4, d - 0.4)
		return
	var b := c.b
	if not c.no_fence:
		_fence(c, Vector3(0.15, 0, 0.15), Vector3(w - 0.15, 0, 0.15))
		_fence(c, Vector3(0.15, 0, d - 0.15), Vector3(w - 0.15, 0, d - 0.15), 0.5)
		_fence(c, Vector3(0.15, 0, 0.15), Vector3(0.15, 0, d - 0.15))
		_fence(c, Vector3(w - 0.15, 0, 0.15), Vector3(w - 0.15, 0, d - 0.15))
	for i in 3:
		var z := 0.6 + float(i) * 1.0
		b.box("plain", Vector3(0.5, -0.1, z - 0.3), Vector3(w - 0.5, 0.12, z + 0.3), Color(0.33, 0.23, 0.14), 0.8)
		if stage < 3:
			continue
		var x := 0.7
		while x < w - 0.6:
			if i == 1:
				_lavender(c, Vector3(x, 0.1, z), 1)
			else:
				b.blob("crop", Vector3(x, 0.25, z), Vector3(0.18, 0.15, 0.18), Color(0.35, 0.6, 0.22, 1.0).lerp(Color(0.5, 0.7, 0.3, 1.0), c.rng.randf()), c.rng, 0.2)
				if c.rng.randf() < 0.4:
					b.blob("plain", Vector3(x + 0.08, 0.3, z + 0.08), Vector3(0.07, 0.07, 0.07), Color(0.92, 0.45, 0.1))
			x += 0.45


static func _lantern(c: Ctx, w: float, d: float, stage: int) -> void:
	if stage < 3:
		_stakes(c, 0.6, 0.6, 0.8, 0.8)
		return
	_lantern_post(c, Vector3(w * 0.5 - 0.2, 0, d * 0.5))


static func _bench_site(c: Ctx, w: float, d: float, stage: int) -> void:
	if stage < 3:
		_stakes(c, 0.4, 0.6, 1.2, 0.8)
		return
	_bench(c, Vector3(w * 0.5, 0, d * 0.5), 0.0)
	_flower_clump(c, Vector3(w * 0.5 + 0.95, 0, d * 0.5 - 0.1), 0.15, 2)


static func _flower_bed(c: Ctx, w: float, d: float, stage: int) -> void:
	var b := c.b
	var sc := c.stone.lightened(0.05)
	var m := 0.25
	b.box("stone", Vector3(m, -0.1, m), Vector3(w - m, 0.22, m + 0.15), sc)
	b.box("stone", Vector3(m, -0.1, d - m - 0.15), Vector3(w - m, 0.22, d - m), sc)
	b.box("stone", Vector3(m, -0.1, m), Vector3(m + 0.15, 0.22, d - m), sc)
	b.box("stone", Vector3(w - m - 0.15, -0.1, m), Vector3(w - m, 0.22, d - m), sc)
	b.box("plain", Vector3(m + 0.15, -0.1, m + 0.15), Vector3(w - m - 0.15, 0.16, d - m - 0.15), Color(0.3, 0.2, 0.12), 0.8)
	if stage < 3:
		return
	var palette: Array = [FLOWERS[c.rng.randi_range(0, FLOWERS.size() - 1)], FLOWERS[c.rng.randi_range(0, FLOWERS.size() - 1)], Color(0.98, 0.95, 0.9)]
	_flower_clump(c, Vector3(w * 0.5, 0.12, d * 0.5), 0.55, 9, palette)
	if c.rng.randf() < 0.5:
		_lavender(c, Vector3(w * 0.5, 0.12, d * 0.5), 1)


static func _road(c: Ctx, w: float, d: float, paved: bool) -> void:
	# Roads are painted into the terrain; add a few pebbles or kerb stones.
	# A stray pebble on some dirt tiles; paved tiles are all terrain texture.
	var n := 0 if paved else c.rng.randi_range(0, 1)
	for i in n:
		var p := Vector3(c.rng.randf_range(0.1, w - 0.1), 0.0, c.rng.randf_range(0.1, d - 0.1))
		var s := c.rng.randf_range(0.05, 0.1)
		c.b.blob("rock", p, Vector3(s * 1.3, s * 0.6, s), Color(0.46, 0.44, 0.4))
	if paved:
		c.b.box("plain", Vector3(w * 0.5 - 0.01, -0.2, d * 0.5 - 0.01), Vector3(w * 0.5 + 0.01, -0.19, d * 0.5 + 0.01), Color(0.3, 0.3, 0.3))


## Neutral stand-in for an id without a builder (graphics.md §6): a grey
## plinth and a marker post, never a house (no windows, chimneys or lights).
static func _placeholder(c: Ctx, w: float, d: float) -> void:
	var b := c.b
	b.box("stone", Vector3(0.15, -0.3, 0.15), Vector3(w - 0.15, 0.25, d - 0.15), Color(0.6, 0.6, 0.58))
	b.box("planks", Vector3(w * 0.5 - 0.06, 0.25, d * 0.5 - 0.06), Vector3(w * 0.5 + 0.06, 1.6, d * 0.5 + 0.06), Color(0.5, 0.38, 0.25))
	b.box("plain", Vector3(w * 0.5 - 0.35, 1.15, d * 0.5 + 0.06), Vector3(w * 0.5 + 0.35, 1.5, d * 0.5 + 0.1), Color(0.86, 0.82, 0.72))
	c.top(1.6)


# =============================================================================
# Bridges (graphics.md §6)
# =============================================================================

## Neighbour codes of a bridge tile's sides.
const SIDE_WATER := 0
const SIDE_LAND := 1
const SIDE_BRIDGE := 2
## Deck height above the highest water surface under a bridge (m) and the
## length of the ramp from a deck end down to the bank (m).
const BRIDGE_CLEARANCE := 1.0
const BRIDGE_RAMP := 1.6
## Walking height above the water while the deck is not built yet: the plank
## walkway (stage 0) and the work platform (stage 1).
const BRIDGE_WALK := [0.18, 0.32]


## Where villagers walk on a bridge tile in `stage`, relative to the water
## surface (`deck_y`: the finished deck top, same reference).
static func bridge_walk_y(stage: int, deck_y: float, ruin := false) -> float:
	if ruin:
		return 0.0
	if stage <= 1:
		return float(BRIDGE_WALK[maxi(stage, 0)])
	return deck_y


## Arch springing height for a deck at `deck_y` (relative to the water):
## a semicircle where the deck is high enough, a flatter segmental arch that
## keeps its opening above the water on low decks.
static func bridge_spring(deck_y: float) -> float:
	var crown := deck_y - 0.42
	return minf(maxf(crown - (T * 0.5 - 0.25), 0.08), crown - 0.25)


## One tile of a stone arch bridge, shared by the `bridge` building and road
## tiles over water. Local frame: the tile spans x and z 0..T, y = 0 is the
## water surface; `deck_y` is the deck top and `bed_y` the river bed (same
## reference). `along_x`: travel direction (the arches open along the river,
## across the travel axis). opts:
## - "sides": [E, W, S, N] neighbour codes (SIDE_WATER, SIDE_LAND,
##   SIDE_BRIDGE). Default: bridge tiles at both ends of the travel axis and
##   open water at the sides, i.e. one bay in the middle of a bridge.
## - "banks": [E, W, S, N] bank height at the foot of each ramp (relative).
## - "pier_hi": draw the pier at the far end of the travel axis (false when
##   the next tile there is a bridge tile with the same axis: it draws it).
## - "stage": 0 stakes, 1 piers and abutments, 2 arches on centring and the
##   bare deck, 3 finished. "ruin": broken piers only.
## Parapets run along the sides of the crossing (open water or a bank beside
## the deck); end pieces (abutment, ramp, wing walls and end posts) only where
## the crossing meets land; bridge sides stay open so neighbouring tiles join
## into one continuous deck. An end over open water (a bridge still growing)
## stays open.
static func bridge(along_x: bool, deck_y: float, bed_y: float, variant_seed: int, opts: Dictionary = {}) -> Dictionary:
	var c := Ctx.new()
	c.rng.seed = variant_seed
	c.stone = STONES[c.rng.randi_range(0, STONES.size() - 1)]
	var default_sides := [SIDE_BRIDGE, SIDE_BRIDGE, SIDE_WATER, SIDE_WATER] if along_x else [SIDE_WATER, SIDE_WATER, SIDE_BRIDGE, SIDE_BRIDGE]
	var sides: Array = opts.get("sides", default_sides)
	var banks: Array = opts.get("banks", [0.0, 0.0, 0.0, 0.0])
	var ruin := bool(opts.get("ruin", false))
	var stage := 1 if ruin else clampi(int(opts.get("stage", 3)), 0, 3)
	# Axis frame: u along travel, v across. World [E, W, S, N] -> [u+, u-, v+, v-].
	var map := [0, 1, 2, 3] if along_x else [3, 2, 0, 1]
	var s: Array[int] = []
	var bk: Array[float] = []
	for k in 4:
		s.append(int(sides[map[k]]))
		bk.append(float(banks[map[k]]))
	if along_x:
		c.push(Vector3.ZERO, 0.0)
	else:
		# Local +X (u) runs north (-Z), local +Z (v) east (+X).
		c.push(Vector3(0, 0, T), PI * 0.5)
	var D := deck_y
	var bottom := minf(bed_y, -0.3) - 0.5
	var ys := bridge_spring(D)
	if stage == 0:
		_bridge_stakes(c, s, bk, bed_y)
	else:
		var top := ys if stage == 1 else D - 0.35
		for end in 2:
			var code := s[1] if end == 0 else s[0]
			var u := 0.0 if end == 0 else T
			if code == SIDE_LAND:
				_bridge_abutment(c, u, -1.0 if end == 0 else 1.0, bottom, top, s)
			elif end == 0 or bool(opts.get("pier_hi", true)):
				_bridge_pier(c, u, bottom, top, s, ys)
		# A bank along the side: a retaining wall under the deck.
		if s[3] == SIDE_LAND:
			c.b.box("stone", Vector3(0.0, bottom, -0.5), Vector3(T, top, 0.25), c.stone.darkened(0.08))
		if s[2] == SIDE_LAND:
			c.b.box("stone", Vector3(0.0, bottom, T - 0.25), Vector3(T, top, T + 0.5), c.stone.darkened(0.08))
		if stage == 1:
			if not ruin:
				_bridge_platform(c, bed_y)
		else:
			_bridge_arch(c, D, ys, s)
			c.b.box("stone", Vector3(0.0, D - 0.35, 0.0), Vector3(T, D - 0.05, T), c.stone)
			if stage == 2:
				_bridge_centring(c, D, ys, bed_y, s)
			else:
				_bridge_parapets(c, D, s)
			for k in 2:
				if s[k] == SIDE_LAND:
					_bridge_ramp(c, k, D, bk[k], s, stage >= 3)
	c.pop()
	c.top(D + 1.0)
	return {"mesh": c.b.commit(ViewMaterials.building_materials()), "lights": c.lights, "glows": c.glows, "smoke": c.smoke,
		"spinners": c.spinners, "height": c.height, "placeholder": false}


## Convex block from four bottom and four top corners (same order).
static func _hexa(c: Ctx, key: String, p: Array, col: Color) -> void:
	var ctr := Vector3.ZERO
	for q in p:
		ctr += q
	ctr /= 8.0
	for f in [[0, 1, 2, 3], [7, 6, 5, 4], [0, 4, 5, 1], [1, 5, 6, 2], [2, 6, 7, 3], [3, 7, 4, 0]]:
		var a: Vector3 = p[f[0]]
		var b: Vector3 = p[f[1]]
		var cc: Vector3 = p[f[2]]
		var d: Vector3 = p[f[3]]
		var lu := a.distance_to(b)
		var lv := a.distance_to(d)
		var want := ((a + b + cc + d) * 0.25 - ctr).normalized()
		c.b.quad_uv(key, a, b, cc, d, Vector2.ZERO, Vector2(lu, 0), Vector2(lu, lv), Vector2(0, lv), col, want)


## A pier across the river at `u` with pointed cutwaters on open-water sides.
static func _bridge_pier(c: Ctx, u: float, bottom: float, top: float, s: Array[int], ys: float) -> void:
	var v0 := 0.05 if s[3] == SIDE_WATER else 0.0
	var v1 := T - 0.05 if s[2] == SIDE_WATER else T
	c.b.box("stone", Vector3(u - 0.25, bottom, v0), Vector3(u + 0.25, top, v1), c.stone.darkened(0.05))
	var ct := minf(ys + 0.1, top)
	var cut := c.stone.darkened(0.12)
	if s[3] == SIDE_WATER:
		_hexa(c, "stone", [Vector3(u - 0.22, bottom, v0), Vector3(u + 0.22, bottom, v0), Vector3(u + 0.03, bottom, -0.42), Vector3(u - 0.03, bottom, -0.42),
			Vector3(u - 0.22, ct + 0.3, v0), Vector3(u + 0.22, ct + 0.3, v0), Vector3(u + 0.03, ct, -0.42), Vector3(u - 0.03, ct, -0.42)], cut)
	if s[2] == SIDE_WATER:
		_hexa(c, "stone", [Vector3(u + 0.22, bottom, v1), Vector3(u - 0.22, bottom, v1), Vector3(u - 0.03, bottom, T + 0.42), Vector3(u + 0.03, bottom, T + 0.42),
			Vector3(u + 0.22, ct + 0.3, v1), Vector3(u - 0.22, ct + 0.3, v1), Vector3(u - 0.03, ct, T + 0.42), Vector3(u + 0.03, ct, T + 0.42)], cut)


## The abutment where a deck end meets the bank: a heavy block built into
## the bank, a little wider than the deck on open-water sides.
static func _bridge_abutment(c: Ctx, u: float, out: float, bottom: float, top: float, s: Array[int]) -> void:
	var a := u - out * 0.3
	var e := u + out * 0.8
	var v0 := -0.2 if s[3] == SIDE_WATER else 0.0
	var v1 := T + 0.2 if s[2] == SIDE_WATER else T
	c.b.box("stone", Vector3(minf(a, e), bottom, v0), Vector3(maxf(a, e), top, v1), c.stone.darkened(0.08))


## Stage 1: a timber work platform between the rising piers.
static func _bridge_platform(c: Ctx, bed_y: float) -> void:
	var wood := Color(0.6, 0.45, 0.28)
	var y := float(BRIDGE_WALK[1])
	c.b.box("planks", Vector3(0.25, y - 0.07, 0.35), Vector3(T - 0.25, y, T - 0.35), wood)
	for p in [Vector2(0.4, 0.45), Vector2(T - 0.4, 0.45), Vector2(0.4, T - 0.45), Vector2(T - 0.4, T - 0.45)]:
		c.b.box("planks", Vector3(p.x - 0.05, bed_y - 0.2, p.y - 0.05), Vector3(p.x + 0.05, y - 0.07, p.y + 0.05), wood.darkened(0.2))
	_stone_pile(c, Vector3(T * 0.5, y, T * 0.5), 3)


## Stage 0: stakes marking the piers, string lines, a plank walkway across
## and building material piled on the banks.
static func _bridge_stakes(c: Ctx, s: Array[int], bk: Array[float], bed_y: float) -> void:
	var b := c.b
	var wood := Color(0.62, 0.48, 0.3)
	for u in [0.25, T - 0.25]:
		for v in [0.15, T - 0.15]:
			b.box("planks", Vector3(u - 0.05, bed_y - 0.2, v - 0.05), Vector3(u + 0.05, 0.75, v + 0.05), wood)
	for v in [0.15, T - 0.15]:
		b.beam("plain", Vector3(0.25, 0.62, v), Vector3(T - 0.25, 0.62, v), 0.015, Color(0.95, 0.92, 0.85))
	var y := float(BRIDGE_WALK[0])
	b.box("planks", Vector3(0.0, y - 0.06, T * 0.5 - 0.3), Vector3(T, y, T * 0.5 + 0.3), Color(0.58, 0.43, 0.27))
	for u in [0.3, T - 0.3]:
		b.box("planks", Vector3(u - 0.08, y - 0.2, T * 0.5 - 0.45), Vector3(u + 0.08, y - 0.06, T * 0.5 + 0.45), wood.darkened(0.25))
	if s[1] == SIDE_LAND:
		_stone_pile(c, Vector3(-1.0, bk[1], T * 0.35), 4)
		_logs(c, Vector3(-0.9, bk[1], T * 0.75), 3, 1.2)
	if s[0] == SIDE_LAND:
		_stone_pile(c, Vector3(T + 1.0, bk[0], T * 0.65), 4)


## Arch ring (voussoirs) and spandrel walls on open faces, the vault soffit
## across the tile.
static func _bridge_arch(c: Ctx, D: float, ys: float, s: Array[int]) -> void:
	var b := c.b
	var sc := c.stone
	var a := T * 0.5 - 0.25
	var crown := D - 0.42
	var v0 := 0.05 if s[3] == SIDE_WATER else 0.0
	var v1 := T - 0.05 if s[2] == SIDE_WATER else T
	var segs := 8
	for i in segs:
		var t0 := PI * float(i) / float(segs)
		var t1 := PI * float(i + 1) / float(segs)
		var p0 := Vector3(T * 0.5 - cos(t0) * a, ys + sin(t0) * (crown - ys), 0.0)
		var p1 := Vector3(T * 0.5 - cos(t1) * a, ys + sin(t1) * (crown - ys), 0.0)
		var inward := Vector3(T * 0.5, ys, 0.0) - (p0 + p1) * 0.5
		b.quad_uv("stone", p0 + Vector3(0, 0, v0), p1 + Vector3(0, 0, v0), p1 + Vector3(0, 0, v1), p0 + Vector3(0, 0, v1),
				Vector2(t0 * a, 0), Vector2(t1 * a, 0), Vector2(t1 * a, T), Vector2(t0 * a, T), sc.darkened(0.22), inward)
		if s[3] == SIDE_WATER:
			b.beam("stone", p0 + Vector3(0, 0, 0.17), p1 + Vector3(0, 0, 0.17), 0.32, sc.lightened(0.06))
			b.quad_uv("stone", Vector3(p0.x, D - 0.3, 0.05), Vector3(p1.x, D - 0.3, 0.05), Vector3(p1.x, p1.y, 0.05), Vector3(p0.x, p0.y, 0.05),
					Vector2(p0.x, D), Vector2(p1.x, D), Vector2(p1.x, p1.y), Vector2(p0.x, p0.y), sc, Vector3(0, 0, -1))
		if s[2] == SIDE_WATER:
			b.beam("stone", p0 + Vector3(0, 0, T - 0.17), p1 + Vector3(0, 0, T - 0.17), 0.32, sc.lightened(0.06))
			b.quad_uv("stone", Vector3(p0.x, D - 0.3, T - 0.05), Vector3(p1.x, D - 0.3, T - 0.05), Vector3(p1.x, p1.y, T - 0.05), Vector3(p0.x, p0.y, T - 0.05),
					Vector2(p0.x, D), Vector2(p1.x, D), Vector2(p1.x, p1.y), Vector2(p0.x, p0.y), sc, Vector3(0, 0, 1))


## Stage 2: timber centring under the arch, props down to the river bed,
## scaffold poles on open faces and stone blocks waiting on the deck.
static func _bridge_centring(c: Ctx, D: float, ys: float, bed_y: float, s: Array[int]) -> void:
	var b := c.b
	var wood := Color(0.62, 0.47, 0.3)
	var a := T * 0.5 - 0.25
	var crown := D - 0.42
	for v in [0.45, T - 0.45]:
		var prev := Vector3.ZERO
		for i in 7:
			var t := PI * float(i) / 6.0
			var p := Vector3(T * 0.5 - cos(t) * (a - 0.06), ys + sin(t) * (crown - ys - 0.1) - 0.06, v)
			if i > 0:
				b.beam("planks", prev, p, 0.08, wood)
			prev = p
		for u in [T * 0.5 - 0.4, T * 0.5, T * 0.5 + 0.4]:
			var t := acos(clampf((T * 0.5 - u) / (a - 0.06), -1.0, 1.0))
			var y := ys + sin(t) * (crown - ys - 0.1) - 0.1
			b.box("planks", Vector3(u - 0.04, bed_y - 0.2, v - 0.04), Vector3(u + 0.04, y, v + 0.04), wood.darkened(0.15))
	for k in [3, 2]:
		if s[k] != SIDE_WATER:
			continue
		var v := -0.35 if k == 3 else T + 0.35
		for u in [0.3, T - 0.3]:
			b.cylinder("planks", Vector3(u, bed_y - 0.2, v), 0.05, 0.045, D + 1.4 - bed_y, 5, wood, false)
		b.beam("planks", Vector3(0.3, D + 0.6, v), Vector3(T - 0.3, D + 0.6, v), 0.07, wood)
	b.obox("stone", Vector3(T * 0.3, D + 0.1, T * 0.4), Vector3(0.45, 0.3, 0.35), c.stone, 0.3)
	b.obox("stone", Vector3(T * 0.62, D + 0.08, T * 0.62), Vector3(0.4, 0.26, 0.3), c.stone.darkened(0.05), -0.2)


## Stage 3: cobbled deck, parapets with coping along the sides (not towards
## another bridge tile), end posts where a parapet meets the bank.
static func _bridge_parapets(c: Ctx, D: float, s: Array[int]) -> void:
	var b := c.b
	var sc := c.stone
	var cv0 := 0.3 if s[3] != SIDE_BRIDGE else 0.0
	var cv1 := T - 0.3 if s[2] != SIDE_BRIDGE else T
	b.box("cobble", Vector3(0.0, D - 0.05, cv0), Vector3(T, D, cv1), Color(0.62, 0.58, 0.52))
	for k in [3, 2]:
		if s[k] == SIDE_BRIDGE:
			continue
		var z := 0.0 if k == 3 else T - 0.3
		b.box("stone", Vector3(0.0, D - 0.35, z), Vector3(T, D + 0.6, z + 0.3), sc.lightened(0.04))
		b.box("stone", Vector3(0.0, D + 0.6, z - 0.03), Vector3(T, D + 0.7, z + 0.33), sc.lightened(0.12))
		for end in 2:
			if s[1 - end] != SIDE_LAND:
				continue
			var u := 0.0 if end == 0 else T
			b.box("stone", Vector3(u - 0.2, D - 0.35, z - 0.06), Vector3(u + 0.2, D + 0.9, z + 0.36), sc.lightened(0.08))
			b.box("stone", Vector3(u - 0.24, D + 0.9, z - 0.1), Vector3(u + 0.24, D + 1.0, z + 0.4), sc.lightened(0.14))


## A ramp from the deck down to the bank at deck end `k` (axis frame: 0 u+,
## 1 u-), with wing walls continuing the parapets.
static func _bridge_ramp(c: Ctx, k: int, D: float, bank: float, s: Array[int], kerbs: bool) -> void:
	if bank > D - 0.1:
		return   # the bank is as high as the deck: the abutment meets it
	var R := BRIDGE_RAMP
	var r0 := 0.3 if s[3] != SIDE_BRIDGE else 0.0
	var r1 := T - 0.3 if s[2] != SIDE_BRIDGE else T
	var edge := T if k == 0 else 0.0
	var out := 1.0 if k == 0 else -1.0
	var foot := bank - 0.02
	var low := minf(bank, 0.0) - 0.6
	var pts := func(along: float, y: float, off: float) -> Vector3:
		return Vector3(edge + out * off, y, along)
	_hexa(c, "stone", [pts.call(r0, low, 0.0), pts.call(r1, low, 0.0), pts.call(r1, low, R), pts.call(r0, low, R),
		pts.call(r0, D - 0.05, 0.0), pts.call(r1, D - 0.05, 0.0), pts.call(r1, foot - 0.05, R), pts.call(r0, foot - 0.05, R)], c.stone.darkened(0.06))
	_hexa(c, "cobble", [pts.call(r0, D - 0.05, 0.0), pts.call(r1, D - 0.05, 0.0), pts.call(r1, foot - 0.05, R), pts.call(r0, foot - 0.05, R),
		pts.call(r0, D, 0.0), pts.call(r1, D, 0.0), pts.call(r1, foot, R), pts.call(r0, foot, R)], Color(0.62, 0.58, 0.52))
	if not kerbs:
		return
	for side in [3, 2]:
		if s[side] == SIDE_BRIDGE:
			continue
		var a := 0.0 if side == 3 else T - 0.3
		var e := a + 0.3
		_hexa(c, "stone", [pts.call(a, low, 0.0), pts.call(e, low, 0.0), pts.call(e, low, R), pts.call(a, low, R),
			pts.call(a, D + 0.6, 0.0), pts.call(e, D + 0.6, 0.0), pts.call(e, foot + 0.3, R), pts.call(a, foot + 0.3, R)], c.stone.lightened(0.04))


## Open-air store of the first settlers: logs, stone, crates and sacks under a
## lean-to, with the supply wagon parked beside it.
static func _stockpile(c: Ctx, w: float, d: float, stage: int) -> void:
	if stage == 0:
		_stakes(c, 0.3, 0.3, w - 0.6, d - 0.6)
		return
	var b := c.b
	# Lean-to roof on four posts.
	var wood := Color(0.5, 0.36, 0.22)
	for p in [Vector3(0.4, 0, 0.4), Vector3(w - 0.4, 0, 0.4), Vector3(0.4, 0, 1.9), Vector3(w - 0.4, 0, 1.9)]:
		var hgt: float = 2.3 if p.z < 1.0 else 1.8
		b.box("timber", p + Vector3(-0.07, 0, -0.07), p + Vector3(0.07, hgt, 0.07), wood)
	b.quad_uv("planks", Vector3(0.2, 2.4, 0.2), Vector3(w - 0.2, 2.4, 0.2), Vector3(w - 0.2, 1.85, 2.2), Vector3(0.2, 1.85, 2.2),
			Vector2(0, 0), Vector2(w, 0), Vector2(w, 2), Vector2(0, 2), Color(0.55, 0.4, 0.25), Vector3(0, 1, 0.3))
	b.quad_uv("planks", Vector3(0.2, 2.36, 0.2), Vector3(w - 0.2, 2.36, 0.2), Vector3(w - 0.2, 1.81, 2.2), Vector3(0.2, 1.81, 2.2),
			Vector2(0, 0), Vector2(w, 0), Vector2(w, 2), Vector2(0, 2), Color(0.4, 0.28, 0.18), Vector3(0, -1, -0.3))
	_logs(c, Vector3(1.0, 0, 1.2), 9, 1.6)
	_stone_pile(c, Vector3(w - 0.9, 0, 1.1), 6)
	if stage < 3:
		return
	_crate(c, Vector3(0.5, 0, d - 0.6), 0.55, 0.2)
	_crate(c, Vector3(0.55, 0.55, d - 0.6), 0.45, -0.25)
	_sack(c, Vector3(1.3, 0, d - 0.5))
	_sack(c, Vector3(1.7, 0, d - 0.45))
	_barrel(c, Vector3(w - 0.5, 0, d - 0.5), 0.85)


## Fenced graveyard with headstones, crosses and a dark yew.
static func _cemetery(c: Ctx, w: float, d: float, stage: int) -> void:
	if stage == 0:
		_stakes(c, 0.3, 0.3, w - 0.6, d - 0.6)
		return
	var b := c.b
	var sc := c.stone.darkened(0.05)
	var m := 0.25
	for seg in [[Vector3(m, 0, m), Vector3(w - m, 0, m)], [Vector3(m, 0, m), Vector3(m, 0, d - m)], [Vector3(w - m, 0, m), Vector3(w - m, 0, d - m)]]:
		var a: Vector3 = seg[0]
		var e: Vector3 = seg[1]
		var mn := Vector3(minf(a.x, e.x) - 0.15, -0.3, minf(a.z, e.z) - 0.15)
		var mx := Vector3(maxf(a.x, e.x) + 0.15, 0.7, maxf(a.z, e.z) + 0.15)
		b.box("stone", mn, mx, sc)
		b.box("stone", mn + Vector3(-0.03, 1.0, -0.03), Vector3(mx.x + 0.03, 0.78, mx.z + 0.03), sc.lightened(0.1))
	# Front wall with a gate gap.
	b.box("stone", Vector3(m - 0.15, -0.3, d - m - 0.15), Vector3(w * 0.5 - 0.6, 0.7, d - m + 0.15), sc)
	b.box("stone", Vector3(w * 0.5 + 0.6, -0.3, d - m - 0.15), Vector3(w - m + 0.15, 0.7, d - m + 0.15), sc)
	for s in [-1.0, 1.0]:
		var gx: float = w * 0.5 + s * 0.68
		b.box("stone", Vector3(gx - 0.14, -0.3, d - m - 0.18), Vector3(gx + 0.14, 1.2, d - m + 0.18), sc.lightened(0.08))
	if stage < 3:
		return
	var rows := 3
	for r in rows:
		for k in 4:
			var p := Vector3(0.9 + float(k) * (w - 1.8) / 3.0, 0, 1.0 + float(r) * (d - 2.2) / float(rows - 1))
			p.x += c.rng.randf_range(-0.12, 0.12)
			var lean := c.rng.randf_range(-0.12, 0.12)
			if c.rng.randf() < 0.3:
				b.obox("timber", p + Vector3(0, 0.45, 0), Vector3(0.07, 0.9, 0.07), c.timber, 0.0, lean)
				b.obox("timber", p + Vector3(0, 0.68, 0), Vector3(0.42, 0.07, 0.07), c.timber, 0.0, lean)
			else:
				var stone := Color(0.7, 0.68, 0.64).darkened(c.rng.randf() * 0.25)
				b.obox("stone", p + Vector3(0, 0.32, 0), Vector3(0.42, 0.64, 0.12), stone, c.rng.randf_range(-0.1, 0.1), lean)
				b.cylinder("stone", p + Vector3(0, 0.6, -0.06), 0.21, 0.21, 0.12, 8, stone, true, true)
			b.box("plain", p + Vector3(-0.25, -0.05, 0.12), p + Vector3(0.25, 0.06, 0.9), Color(0.3, 0.42, 0.18), 0.85)
			if c.rng.randf() < 0.5:
				_flower_clump(c, p + Vector3(0, 0.05, 0.4), 0.12, 1)
	# A dark yew in the corner.
	b.cylinder("timber", Vector3(w - 0.8, -0.2, 0.8), 0.14, 0.1, 1.2, 6, Color(0.3, 0.22, 0.16))
	b.blob("plain", Vector3(w - 0.8, 2.0, 0.8), Vector3(0.75, 1.3, 0.75), Color(0.08, 0.2, 0.1), c.rng, 0.15, 1)


## Loose props for yard scatter (origin at the base centre).
const PROPS := ["barrel", "crate", "cart", "haybale", "sack", "firewood", "wheelbarrow"]


static func prop_mesh(name: String) -> ArrayMesh:
	var c := Ctx.new()
	c.rng.seed = name.hash()
	c.stone = STONES[0]
	c.timber = TIMBERS[0]
	match name:
		"barrel": _barrel(c, Vector3.ZERO, 0.9)
		"crate":
			_crate(c, Vector3.ZERO, 0.55, 0.0)
			_crate(c, Vector3(0.05, 0.55, 0.0), 0.42, 0.35)
		"cart": _cart(c, Vector3.ZERO, 0.0)
		"haybale": _haystack(c, Vector3.ZERO, 0.8)
		"sack":
			_sack(c, Vector3.ZERO)
			_sack(c, Vector3(0.35, 0, 0.1))
		"firewood": _woodpile(c, Vector3.ZERO, 0.0)
		"wheelbarrow": _cart(c, Vector3.ZERO, 0.0)
		_: _crate(c, Vector3.ZERO, 0.5, 0.0)
	return c.b.commit(ViewMaterials.building_materials())
