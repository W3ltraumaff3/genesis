class_name KitHomes
extends RefCounted
## Homes of every level on any lot (graphics.md §8, plan §4): a lot keeps its
## footprint at every level and only grows in height and detail; joined lots
## (a rectangle of neighbouring lots) become one building on the combined
## footprint that keeps the rhythm of the original lots along the street
## (party walls, a door and its own colour per lot).
##
## Levels: 1 cottage, 2 house, 3 townhouse (half-timbered, BuildingKit),
## 4 rowhouse (stucco or brick, slate mansard), 5 tenement (brick, cornice,
## shops), 6 apartment (modernist stucco or concrete, balconies, flat roof),
## 7 high-rise (concrete, punched or ribbon windows), 8 skyscraper (glass
## curtain wall, setback, crown). Windows above the ground floor are drawn by
## the facade shader; sills and balconies go to the near-only detail mesh.

const T := World.TILE_SIZE


## `size` in tiles (unrotated), `lots` Array of Rect2i in local tiles (may be
## empty: a single lot, or the lots are guessed from the size).
static func home(c: BuildingKit.Ctx, size: Vector2i, stage: int, level: int, lots: Array) -> void:
	var w := float(size.x) * T
	var d := float(size.y) * T
	var units := front_units(size, lots)
	var rows := lot_rows(size, lots)
	if level <= 3:
		if units.size() <= 1 and rows <= 1:
			match level:
				1: BuildingKit._cottage(c, w, d, stage)
				2: BuildingKit._house(c, w, d, stage, 2, false)
				_: BuildingKit._house(c, w, d, stage, 3, true)
		elif rows <= 1:
			_timber_row(c, d, stage, level, units)
		else:
			var pitch := deg_to_rad(c.rng.randf_range(46.0, 52.0))
			var r := BuildingKit._timber_building(c, w, d, stage, Vector2(0.35, 0.45), level, w >= d, pitch,
					{"stone_ground": level >= 2, "chimney": c.rng.randf_range(0.2, 0.8)})
			if r["done"]:
				BuildingKit._flower_clump(c, Vector3(0.6, 0, d - 0.2), 0.25, 3)
		return
	_masonry(c, w, d, size, stage, level, units)


## The original lots along the front edge as [x0, x1] in metres, left to right.
static func front_units(size: Vector2i, lots: Array) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for l in lots:
		if l is Rect2i and (l as Rect2i).end.y == size.y:
			out.append(Vector2(float((l as Rect2i).position.x) * T, float((l as Rect2i).end.x) * T))
	if out.is_empty():
		var n := 1 if size.x <= 3 else roundi(float(size.x) / 2.0)
		for i in n:
			out.append(Vector2(float(size.x) * T * float(i) / float(n), float(size.x) * T * float(i + 1) / float(n)))
	out.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	return out


## Rows of lots from front to back (1 for a single row).
static func lot_rows(size: Vector2i, lots: Array) -> int:
	var ys := {}
	for l in lots:
		if l is Rect2i:
			ys[(l as Rect2i).position.y] = true
	if not ys.is_empty():
		return ys.size()
	return 1 if size.y <= 3 else maxi(1, roundi(float(size.y) / 2.5))


## Joined lots at levels 1-3: a row of narrow gabled timber houses sharing
## their side walls, each with its own colours and roof pitch.
static func _timber_row(c: BuildingKit.Ctx, d: float, stage: int, level: int, units: Array[Vector2]) -> void:
	for i in units.size():
		var u := units[i]
		var uw := u.y - u.x
		c.plaster = BuildingKit.PLASTERS[c.rng.randi_range(0, BuildingKit.PLASTERS.size() - 1)]
		c.roof = BuildingKit.ROOFS[c.rng.randi_range(0, BuildingKit.ROOFS.size() - 1)]
		c.shutter = BuildingKit.SHUTTERS[c.rng.randi_range(0, BuildingKit.SHUTTERS.size() - 1)]
		c.door = BuildingKit.DOORS[c.rng.randi_range(0, BuildingKit.DOORS.size() - 1)]
		c.push(Vector3(u.x, 0, 0))
		var mx0 := 0.3 if i == 0 else 0.04
		var floors := level
		var pitch := deg_to_rad(c.rng.randf_range(50.0, 58.0))
		var r := BuildingKit._timber_building(c, uw, d, stage, Vector2(0.04, 0.45), floors, false, pitch,
				{"stone_ground": level >= 3 or c.rng.randf() < 0.3, "chimney": c.rng.randf_range(0.3, 0.7), "jetty": 0.0})
		if r["done"] and c.rng.randf() < 0.5:
			BuildingKit._flower_clump(c, Vector3(uw * 0.25 + mx0 * 0.0, 0, d - 0.2), 0.18, 2)
		c.pop()


# =============================================================================
# Levels 4-8: masonry, concrete and glass
# =============================================================================

## Storeys above the ground floor by level and lot area (graphics.md §8):
## height follows the footprint, so a single lot tops out as a slim
## mid-rise and real towers need joined lots. Columns: one 2x3 lot (6 tiles),
## two lots (12 tiles), four lots (24 tiles); in between it interpolates,
## smaller lots lose a little, bigger joins gain up to `HUGE` more.
const UPPER := [[0, 0, 0], [0, 0, 0], [0, 0, 0], [0, 0, 0], [2, 2, 3], [3, 4, 4], [4, 5, 6], [6, 10, 13], [8, 15, 24]]
const HUGE := [0, 0, 0, 0, 0, 0, 1, 3, 8]


static func upper_floors(level: int, size: Vector2i) -> int:
	var lots := float(size.x * size.y) / 6.0
	var row: Array = UPPER[clampi(level, 0, 8)]
	var f: float
	if lots <= 1.0:
		f = float(row[0]) * lerpf(0.85, 1.0, clampf((lots - 0.5) / 0.5, 0.0, 1.0))
	elif lots <= 2.0:
		f = lerpf(float(row[0]), float(row[1]), lots - 1.0)
	elif lots <= 4.0:
		f = lerpf(float(row[1]), float(row[2]), (lots - 2.0) / 2.0)
	else:
		f = float(row[2]) + float(HUGE[clampi(level, 0, 8)]) * clampf((lots - 4.0) / 4.0, 0.0, 1.0)
	return maxi(1, roundi(f))


static func _masonry(c: BuildingKit.Ctx, w: float, d: float, size: Vector2i, stage: int, level: int, units: Array[Vector2]) -> void:
	# The body fills the lot: neighbours touch side by side (a terrace), a
	# strip in front for steps and a small yard behind.
	var mx := 0.06
	var x0 := mx
	var bw := w - mx * 2.0
	var z0 := 0.3 if level < 7 else 0.2
	var zf := d - (0.75 if level <= 5 else 0.5)
	var bd := zf - z0
	var up := upper_floors(level, size)
	var style := c.rng.randi_range(0, 2)
	var key := _facade_key(level, style)
	var fh: float = ViewMaterials.FACADES[key][2]
	var yg := _ground_height(level)
	var top := yg + float(up) * fh
	var era := "masonry" if level <= 5 else ("steel" if level == 8 else "concrete")
	if not KitParts.site(c, x0, z0, bw, bd, top + 2.0, stage, era, Vector2(w, d)):
		return
	match level:
		4: _rowhouse(c, x0, z0, bw, bd, w, d, yg, top, key, units)
		5: _tenement(c, x0, z0, bw, bd, w, d, yg, top, key, units)
		6: _apartment(c, x0, z0, bw, bd, w, d, yg, top, key, units)
		7: _highrise(c, x0, z0, bw, bd, w, d, yg, top, key, units, style)
		_: _skyscraper(c, x0, z0, bw, bd, w, d, yg, top, key, units, style)


static func _facade_key(level: int, style: int) -> String:
	match level:
		4: return "f_plaster" if style != 2 else "f_brick"
		5: return "f_brick" if style != 1 else "f_plaster"
		6: return "f_plaster" if style == 0 else "f_concrete"
		7: return "f_office" if style == 2 else "f_concrete"
	return "f_glass"


static func _ground_height(level: int) -> float:
	match level:
		4: return 3.6
		5: return 3.9
		6: return 3.6
		7: return 4.2
	return 6.0


## Unit-local front face: runs `fn(unit_index, x0, x1)` in the front face frame.
static func _front(c: BuildingKit.Ctx, x0: float, zf: float, fn: Callable, units: Array[Vector2]) -> void:
	c.push(Vector3(x0, 0, zf))
	for i in units.size():
		var u := units[i]
		var a := maxf(u.x - x0, 0.0)
		var e := minf(u.y - x0, units[units.size() - 1].y - x0 * 2.0)
		fn.call(i, a, e)
	c.pop()


## A ground-floor window with a stone surround (face frame).
static func _gwindow(c: BuildingKit.Ctx, cx: float, sy: float, ww: float, wh: float, frame_col: Color, light := true) -> void:
	var b := c.b
	b.quad("glass", Vector3(cx - ww * 0.5, sy + wh, 0.03), Vector3(cx + ww * 0.5, sy + wh, 0.03), Vector3(cx + ww * 0.5, sy, 0.03), Vector3(cx - ww * 0.5, sy, 0.03),
			Color.WHITE, Vector2.ZERO, Vector2(ww, wh))
	b.box("ashlar", Vector3(cx - ww * 0.5 - 0.12, sy - 0.12, 0.0), Vector3(cx - ww * 0.5, sy + wh, 0.08), frame_col)
	b.box("ashlar", Vector3(cx + ww * 0.5, sy - 0.12, 0.0), Vector3(cx + ww * 0.5 + 0.12, sy + wh, 0.08), frame_col)
	b.box("ashlar", Vector3(cx - ww * 0.5 - 0.16, sy + wh, 0.0), Vector3(cx + ww * 0.5 + 0.16, sy + wh + 0.2, 0.1), frame_col)
	c.d.box("ashlar", Vector3(cx - ww * 0.5 - 0.16, sy - 0.16, 0.0), Vector3(cx + ww * 0.5 + 0.16, sy - 0.04, 0.14), frame_col)
	if light:
		c.light(Vector3(cx, sy + wh * 0.5, 0.9))


## Level 4: Georgian/Biedermeier terrace. Raised ground floor with steps,
## sash windows, a string course, slate mansard with dormers per bay and
## chimney stacks on the party walls; every lot its own stucco colour.
static func _rowhouse(c: BuildingKit.Ctx, x0: float, z0: float, bw: float, bd: float, w: float, d: float, yg: float, top: float,
		key: String, units: Array[Vector2]) -> void:
	var b := c.b
	var brick := key == "f_brick"
	var wall_key := "brick" if brick else "plaster"
	var base_col := KitParts.pick(c, KitParts.BRICKS) if brick else KitParts.pick(c, KitParts.STUCCOS)
	var stone := KitParts.LIGHT_STONE
	var bay := 1.9
	# Rusticated stone base, ground floor walls, upper facade on the sides/back.
	b.box("ashlar", Vector3(x0 - 0.04, -0.6, z0 - 0.04), Vector3(x0 + bw + 0.04, 0.7, z0 + bd + 0.04), stone.darkened(0.1))
	b.box(wall_key, Vector3(x0, 0.7, z0), Vector3(x0 + bw, yg, z0 + bd), base_col, 0.9)
	KitParts.facade_box(c, key, x0, z0, bw, bd, yg, top, bay, base_col, 14)
	KitParts.band(c, "ashlar", x0, z0, bw, bd, yg - 0.05, 0.18, 0.06, stone)
	var tints: Array[Color] = []
	_front(c, x0, z0 + bd, func(i: int, a: float, e: float) -> void:
		var col := base_col if i == 0 else (KitParts.pick(c, KitParts.BRICKS) if brick else KitParts.pick(c, KitParts.STUCCOS))
		tints.append(col)
		var L := e - a
		c.push(Vector3(a, 0, 0))
		b.facade(key, L, yg, top, maxi(1, roundi(L / bay)), col)
		b.box(wall_key, Vector3(0, 0.7, -0.02), Vector3(L, yg, 0.0), col)
		KitParts.sills(c, key, L, yg, top, bay, stone, true)
		# Door to one side, a window beside it.
		var left := i % 2 == 0
		var dx := 0.8 if left else L - 0.8
		KitParts.door(c, dx, 0.7, BuildingKit.DOORS[c.rng.randi_range(0, 3)].darkened(0.1), stone, true, 0.95, 2.2)
		var wx := L - 1.25 if left else 1.25
		if L > 2.6:
			_gwindow(c, wx, 1.4, 0.9, 1.6, stone)
		# Party-wall pilaster.
		if i > 0:
			b.box("ashlar", Vector3(-0.1, 0.7, 0.0), Vector3(0.1, top, 0.1), stone.darkened(0.05))
		c.pop(), units)
	# Mansard: steep lower slope with dormers, low upper slope.
	var y := top
	KitParts.cornice(c, "ashlar", x0, z0, bw, bd, y, stone)
	y += 0.34
	var inset := 0.75
	var mh := 2.3
	BuildingKit._hexa(c, "slate", [Vector3(x0 - 0.05, y, z0 - 0.05), Vector3(x0 + bw + 0.05, y, z0 - 0.05), Vector3(x0 + bw + 0.05, y, z0 + bd + 0.05), Vector3(x0 - 0.05, y, z0 + bd + 0.05),
		Vector3(x0 + 0.06, y + mh, z0 + inset), Vector3(x0 + bw - 0.06, y + mh, z0 + inset), Vector3(x0 + bw - 0.06, y + mh, z0 + bd - inset), Vector3(x0 + 0.06, y + mh, z0 + bd - inset)], KitParts.SLATE)
	var ridge := minf(1.2, (bd - inset * 2.0) * 0.4)
	BuildingKit._hexa(c, "slate", [Vector3(x0 + 0.06, y + mh, z0 + inset), Vector3(x0 + bw - 0.06, y + mh, z0 + inset), Vector3(x0 + bw - 0.06, y + mh, z0 + bd - inset), Vector3(x0 + 0.06, y + mh, z0 + bd - inset),
		Vector3(x0 + 0.06, y + mh + ridge, z0 + bd * 0.5 - 0.05), Vector3(x0 + bw - 0.06, y + mh + ridge, z0 + bd * 0.5 - 0.05), Vector3(x0 + bw - 0.06, y + mh + ridge, z0 + bd * 0.5 + 0.05), Vector3(x0 + 0.06, y + mh + ridge, z0 + bd * 0.5 + 0.05)],
		KitParts.SLATE.darkened(0.08))
	c.top(y + mh + ridge)
	# Dormers on the front slope, one per bay.
	var n := maxi(1, roundi(bw / bay))
	for i in n:
		var cx := x0 + (float(i) + 0.5) * bw / float(n)
		var fz := z0 + bd + 0.05 - inset * 0.45
		var dy := y + 0.5
		b.box(wall_key, Vector3(cx - 0.45, dy, fz - 0.9), Vector3(cx + 0.45, dy + 1.25, fz), tints[0] if not tints.is_empty() else base_col)
		b.quad("glass", Vector3(cx - 0.3, dy + 1.05, fz + 0.01), Vector3(cx + 0.3, dy + 1.05, fz + 0.01), Vector3(cx + 0.3, dy + 0.2, fz + 0.01), Vector3(cx - 0.3, dy + 0.2, fz + 0.01),
				Color.WHITE, Vector2.ZERO, Vector2(0.6, 0.85))
		BuildingKit._hexa(c, "slate", [Vector3(cx - 0.55, dy + 1.25, fz - 1.0), Vector3(cx + 0.55, dy + 1.25, fz - 1.0), Vector3(cx + 0.55, dy + 1.25, fz + 0.1), Vector3(cx - 0.55, dy + 1.25, fz + 0.1),
			Vector3(cx - 0.02, dy + 1.75, fz - 1.0), Vector3(cx + 0.02, dy + 1.75, fz - 1.0), Vector3(cx + 0.02, dy + 1.75, fz + 0.1), Vector3(cx - 0.02, dy + 1.75, fz + 0.1)], KitParts.SLATE)
		c.light(Vector3(cx, dy + 0.6, fz + 0.8))
	# Chimney stacks on the party walls (and the outer gables).
	var xs: Array[float] = [x0 + 0.35, x0 + bw - 0.35]
	for i in range(1, units.size()):
		xs.append(units[i].x)
	for x in xs:
		KitParts.chimney(c, Vector3(x, y + mh - 0.4, z0 + bd * 0.5), 0.55, 0.9, 1.6, KitParts.pick(c, KitParts.BRICKS), c.rng.randf() < 0.5, 3)
	# Front railings and a lamp.
	var fz2 := z0 + bd
	if c.rng.randf() < 0.6:
		for i in units.size():
			var u := units[i]
			c.d.box("iron", Vector3(u.x + 1.4, 0.0, fz2 + 0.55), Vector3(u.y - 0.2, 0.9, fz2 + 0.58), KitParts.IRON)
	if c.rng.randf() < 0.5:
		KitParts.street_lamp(c, Vector3(x0 + 0.25, 0, d - 0.2))


## Level 5: brick tenement (1880s): shops or doors on the ground floor,
## string courses, iron balconies on the piano nobile, a heavy cornice, a low
## slate roof behind a parapet, chimneys on the party walls.
static func _tenement(c: BuildingKit.Ctx, x0: float, z0: float, bw: float, bd: float, w: float, d: float, yg: float, top: float,
		key: String, units: Array[Vector2]) -> void:
	var b := c.b
	var brick := key == "f_brick"
	var wall_key := "brick" if brick else "plaster"
	var base_col := KitParts.pick(c, KitParts.BRICKS) if brick else KitParts.pick(c, KitParts.STUCCOS)
	var stone := KitParts.LIGHT_STONE.darkened(c.rng.randf() * 0.1)
	var bay := 1.75
	var fh: float = ViewMaterials.FACADES[key][2]
	b.box("ashlar", Vector3(x0, -0.6, z0), Vector3(x0 + bw, yg, z0 + bd), stone.darkened(0.05), 0.9)
	KitParts.facade_box(c, key, x0, z0, bw, bd, yg, top, bay, base_col, 14)
	KitParts.band(c, "ashlar", x0, z0, bw, bd, yg - 0.1, 0.24, 0.08, stone)
	KitParts.band(c, "ashlar", x0, z0, bw, bd, yg + fh - 0.02, 0.1, 0.05, stone, 1)
	_front(c, x0, z0 + bd, func(i: int, a: float, e: float) -> void:
		var L := e - a
		var col := base_col if i == 0 else base_col.lerp(KitParts.pick(c, KitParts.BRICKS) if brick else KitParts.pick(c, KitParts.STUCCOS), 0.6)
		c.push(Vector3(a, 0, 0))
		b.facade(key, L, yg, top, maxi(1, roundi(L / bay)), col)
		KitParts.sills(c, key, L, yg, top, bay, stone, true)
		if c.rng.randf() < 0.55:
			KitParts.shop_front(c, 0.15, L - 0.15, yg - 0.1, Color(0.18, 0.24, 0.2).lerp(c.shutter, 0.5), Color(0.95, 0.85, 0.6), true)
		else:
			KitParts.door(c, L * 0.5, 0.3, c.door.darkened(0.2), stone, true, 1.1, 2.5)
			if L > 3.0:
				_gwindow(c, L * 0.18, 1.0, 0.7, 1.8, stone)
				_gwindow(c, L * 0.82, 1.0, 0.7, 1.8, stone)
		# Iron balcony on the first upper floor (some lots), and a party pilaster.
		if c.rng.randf() < 0.6:
			KitParts.iron_balcony(c, L * 0.12, L * 0.88, yg + 0.02)
		if i > 0:
			b.box("ashlar", Vector3(-0.12, yg, 0.0), Vector3(0.12, top, 0.08), stone.darkened(0.08))
		c.pop(), units)
	# Bay windows (oriels) on some single lots for silhouette.
	KitParts.cornice(c, "ashlar", x0, z0, bw, bd, top, stone)
	var y := KitParts.flat_roof(c, x0, z0, bw, bd, top + 0.34, 0.6, wall_key, base_col, "slate", KitParts.SLATE)
	BuildingKit._hexa(c, "slate", [Vector3(x0 + 0.2, y, z0 + 0.2), Vector3(x0 + bw - 0.2, y, z0 + 0.2), Vector3(x0 + bw - 0.2, y, z0 + bd - 0.2), Vector3(x0 + 0.2, y, z0 + bd - 0.2),
		Vector3(x0 + 0.9, y + 1.4, z0 + bd * 0.5 - 0.1), Vector3(x0 + bw - 0.9, y + 1.4, z0 + bd * 0.5 - 0.1), Vector3(x0 + bw - 0.9, y + 1.4, z0 + bd * 0.5 + 0.1), Vector3(x0 + 0.9, y + 1.4, z0 + bd * 0.5 + 0.1)],
		KitParts.SLATE)
	c.top(y + 1.4)
	var xs: Array[float] = [x0 + 0.4, x0 + bw - 0.4]
	for i in range(1, units.size()):
		xs.append(units[i].x)
	for x in xs:
		KitParts.chimney(c, Vector3(x, y, z0 + bd * (0.3 if c.rng.randf() < 0.5 else 0.65)), 0.6, 0.7, 2.2, base_col.darkened(0.1) if brick else KitParts.pick(c, KitParts.BRICKS), c.rng.randf() < 0.45, 4)
	if c.rng.randf() < 0.6:
		KitParts.street_lamp(c, Vector3(x0 + 0.25, 0, d - 0.15))


## Level 6: modernist apartment block (1920s-50s): white or pale stucco or
## concrete, a band of balconies per floor, a stair window strip, a flat
## roof with a parapet and a rooftop stair house / water tank.
static func _apartment(c: BuildingKit.Ctx, x0: float, z0: float, bw: float, bd: float, w: float, d: float, yg: float, top: float,
		key: String, units: Array[Vector2]) -> void:
	var b := c.b
	var concrete := key == "f_concrete"
	var wall_key := "concrete" if concrete else "plaster"
	var base_col := KitParts.pick(c, KitParts.CONCRETES) if concrete else KitParts.pick(c, KitParts.STUCCOS).lightened(0.15)
	var accent := KitParts.pick(c, KitParts.STUCCOS).darkened(0.25)
	var bay := 2.0
	var fh: float = ViewMaterials.FACADES[key][2]
	b.box(wall_key, Vector3(x0, -0.6, z0), Vector3(x0 + bw, yg, z0 + bd), accent, 0.9)
	KitParts.facade_box(c, key, x0, z0, bw, bd, yg, top, bay, base_col, 14)
	var floors := int((top - yg) / fh + 0.01)
	_front(c, x0, z0 + bd, func(i: int, a: float, e: float) -> void:
		var L := e - a
		c.push(Vector3(a, 0, 0))
		b.facade(key, L, yg, top, maxi(1, roundi(L / bay)), base_col)
		# Entrance with a canopy, glass block stair strip above it.
		var ex := L * (0.3 if i % 2 == 0 else 0.7)
		b.box("glass", Vector3(ex - 0.6, 0.0, -0.02), Vector3(ex + 0.6, 2.6, 0.02), Color.WHITE)
		b.box("concrete", Vector3(ex - 0.9, 2.7, 0.0), Vector3(ex + 0.9, 2.85, 1.2), KitParts.CONCRETES[3])
		c.light(Vector3(ex, 2.4, 1.0))
		b.box("glass", Vector3(ex - 0.3, yg + 0.3, 0.0), Vector3(ex + 0.3, top - 0.4, 0.05), Color.WHITE)
		for k in [0.15, 0.85]:
			if absf(L * k - ex) > 1.0 and L > 2.6:
				_gwindow(c, L * k, 0.9, 1.1, 1.5, base_col.darkened(0.1))
		# Balconies on alternating sides of the stair strip.
		var bx0 := 0.25 if ex > L * 0.5 else ex + 0.5
		var bx1 := ex - 0.5 if ex > L * 0.5 else L - 0.25
		if bx1 - bx0 > 0.9:
			for f in floors:
				KitParts.concrete_balcony(c, bx0, bx1, yg + float(f) * fh + 0.05, base_col, 0.85,
						Color(0.2, 0.22, 0.24) if not concrete else Color(0, 0, 0, 0))
		if i > 0:
			b.box(wall_key, Vector3(-0.08, yg, 0.0), Vector3(0.08, top, 0.12), accent)
		c.pop(), units)
	KitParts.band(c, wall_key, x0, z0, bw, bd, yg - 0.12, 0.12, 0.08, accent)
	var y := KitParts.flat_roof(c, x0, z0, bw, bd, top, 0.9, wall_key, base_col)
	KitParts.roof_clutter(c, x0, z0, bw, bd, y, false)
	if c.rng.randf() < 0.5:
		var tp := Vector3(x0 + bw * 0.7, y, z0 + bd * 0.4)
		for sx in [-0.5, 0.5]:
			for sz in [-0.5, 0.5]:
				c.d.box("timber", tp + Vector3(sx - 0.05, 0, sz - 0.05), tp + Vector3(sx + 0.05, 1.2, sz + 0.05), Color(0.35, 0.26, 0.18))
		b.cylinder("planks", tp + Vector3(0, 1.2, 0), 0.8, 0.8, 1.6, 10, Color(0.5, 0.36, 0.24))
		b.cylinder("metal", tp + Vector3(0, 2.8, 0), 0.85, 0.05, 0.5, 10, Color(0.3, 0.3, 0.3))
		c.top(y + 3.3)
	if c.rng.randf() < 0.5:
		KitParts.tree(c, Vector3(w - 0.6, 0, d - 0.3), 0.8)


## Level 7: concrete high-rise (1960s-80s): punched windows with balcony
## bands or ribbon windows, a glazed lobby, a machine room and antennas.
static func _highrise(c: BuildingKit.Ctx, x0: float, z0: float, bw: float, bd: float, w: float, d: float, yg: float, top: float,
		key: String, units: Array[Vector2], style: int) -> void:
	var b := c.b
	var col := KitParts.pick(c, KitParts.CONCRETES)
	var bay := 2.2 if key == "f_concrete" else 1.6
	var fh: float = ViewMaterials.FACADES[key][2]
	# Lobby: recessed glass on pilotis.
	b.box("concrete", Vector3(x0, -0.6, z0), Vector3(x0 + bw, 0.15, z0 + bd), col.darkened(0.1))
	b.box("glass", Vector3(x0 + 0.5, 0.15, z0 + 0.5), Vector3(x0 + bw - 0.5, yg - 0.3, z0 + bd - 0.6), Color.WHITE)
	var n := maxi(2, roundi(bw / 3.0))
	for i in n + 1:
		var x := x0 + 0.2 + (bw - 0.4) * float(i) / float(n)
		b.box("concrete", Vector3(x - 0.2, 0.15, z0 + bd - 0.45), Vector3(x + 0.2, yg, z0 + bd - 0.05), col)
		b.box("concrete", Vector3(x - 0.2, 0.15, z0 + 0.05), Vector3(x + 0.2, yg, z0 + 0.45), col)
	b.box("concrete", Vector3(x0, yg - 0.3, z0), Vector3(x0 + bw, yg, z0 + bd), col.lightened(0.05))
	c.light(Vector3(x0 + bw * 0.5, 2.0, z0 + bd + 0.5))
	c.light(Vector3(x0 + bw * 0.2, 2.0, z0 + bd + 0.5))
	KitParts.facade_box(c, key, x0, z0, bw, bd, yg, top, bay, col)
	if key == "f_concrete":
		# Continuous balcony bands on the front.
		var floors := int((top - yg) / fh + 0.01)
		c.push(Vector3(x0, 0, z0 + bd))
		for f in floors:
			if (f + style) % 2 == 0 or bw > 6.0:
				KitParts.concrete_balcony(c, 0.0, bw, yg + float(f) * fh + 0.05, col, 0.9, Color(0.25, 0.27, 0.3) if style == 1 else Color(0, 0, 0, 0))
		c.pop()
		KitParts.sills_box(c, key, x0, z0, bw, bd, yg, top, bay, col.lightened(0.1), false, 14)
	else:
		# Vertical fins between the ribbon bays.
		KitParts.each_face(c, x0, z0, bw, bd, func(L: float, _i: int) -> void:
			var m := maxi(1, roundi(L / bay))
			for k in m + 1:
				var x := L * float(k) / float(m)
				c.d.box("concrete", Vector3(x - 0.06, yg, 0.0), Vector3(x + 0.06, top, 0.22), col.lightened(0.08)))
	var y := KitParts.flat_roof(c, x0, z0, bw, bd, top, 0.7, "concrete", col)
	# Machine room.
	var mw := minf(bw * 0.5, 4.0)
	var md := minf(bd * 0.5, 3.0)
	b.box("concrete", Vector3(x0 + bw * 0.5 - mw * 0.5, y, z0 + bd * 0.5 - md * 0.5), Vector3(x0 + bw * 0.5 + mw * 0.5, y + 2.6, z0 + bd * 0.5 + md * 0.5), col.darkened(0.05))
	c.top(y + 2.6)
	KitParts.roof_clutter(c, x0, z0, bw, bd, y, true)
	b.box("lamp", Vector3(x0 + bw * 0.5 - 0.08, y + 2.6, z0 + bd * 0.5 - 0.08), Vector3(x0 + bw * 0.5 + 0.08, y + 2.8, z0 + bd * 0.5 + 0.08), Color(1.0, 0.12, 0.08))
	c.glow(Vector3(x0 + bw * 0.5, y + 2.7, z0 + bd * 0.5))
	if c.rng.randf() < 0.6:
		KitParts.street_lamp(c, Vector3(x0 + 0.3, 0, d - 0.15), true)


## Level 8: glass skyscraper: stone-clad podium with a double-height lobby,
## a curtain-wall shaft with corner fins, a setback upper shaft and a crown
## (spire, stepped crown or a mast) with a red warning light.
static func _skyscraper(c: BuildingKit.Ctx, x0: float, z0: float, bw: float, bd: float, w: float, d: float, yg: float, top: float,
		key: String, units: Array[Vector2], style: int) -> void:
	var b := c.b
	var tint := KitParts.pick(c, KitParts.GLASS_TINTS)
	var fin := Color(0.62, 0.65, 0.68) if style != 1 else Color(0.2, 0.22, 0.25)
	var stone := Color(0.78, 0.76, 0.72).darkened(c.rng.randf() * 0.25)
	var bay := 1.6
	var fh: float = ViewMaterials.FACADES[key][2]
	# Podium and lobby.
	b.box("ashlar", Vector3(x0, -0.6, z0), Vector3(x0 + bw, yg, z0 + bd), stone, 0.9)
	c.push(Vector3(x0, 0, z0 + bd))
	b.box("glass", Vector3(0.4, 0.1, 0.01), Vector3(bw - 0.4, yg - 0.6, 0.04), Color.WHITE)
	b.box("steel", Vector3(0.0, yg - 0.6, 0.0), Vector3(bw, yg - 0.3, 1.6), fin)
	c.light(Vector3(bw * 0.5, 2.5, 1.0))
	c.light(Vector3(bw * 0.2, 2.5, 1.0))
	c.light(Vector3(bw * 0.8, 2.5, 1.0))
	c.pop()
	# Shaft and setback.
	var floors := int((top - yg) / fh + 0.01)
	var lower := maxi(2, int(float(floors) * (0.68 if style != 2 else 1.0)))
	var y1 := yg + float(lower) * fh
	KitParts.facade_box(c, key, x0, z0, bw, bd, yg, y1, bay, tint)
	_corner_fins(c, x0, z0, bw, bd, yg, y1, fin)
	var sx0 := x0
	var sz0 := z0
	var sw := bw
	var sd := bd
	if lower < floors:
		var inset := minf(0.6, minf(bw, bd) * 0.12)
		sx0 += inset
		sz0 += inset
		sw -= inset * 2.0
		sd -= inset * 2.0
		b.box("steel", Vector3(x0, y1, z0), Vector3(x0 + bw, y1 + 0.25, z0 + bd), fin)
		KitParts.facade_box(c, key, sx0, sz0, sw, sd, y1 + 0.25, top, bay, tint)
		_corner_fins(c, sx0, sz0, sw, sd, y1 + 0.25, top, fin)
	b.box("steel", Vector3(sx0, top, sz0), Vector3(sx0 + sw, top + 0.6, sz0 + sd), fin)
	var y := top + 0.6
	var cx := sx0 + sw * 0.5
	var cz := sz0 + sd * 0.5
	# The crown keeps its proportions to the shaft (a short tower on one lot
	# gets a short spire or mast).
	var needle := clampf((top - yg) * 0.22, 4.0, 12.0)
	match style:
		0:
			# Stepped crown and a spire.
			for k in 3:
				var s := 0.75 - 0.2 * float(k)
				b.box("steel", Vector3(cx - sw * s * 0.5, y, cz - sd * s * 0.5), Vector3(cx + sw * s * 0.5, y + 1.4, cz + sd * s * 0.5), fin.lightened(0.05 * float(k)))
				y += 1.4
			b.cylinder("steel", Vector3(cx, y, cz), 0.25, 0.02, needle * 0.75, 6, fin.lightened(0.2), false)
			y += needle * 0.75
		1:
			# Lit glass crown.
			b.box("glass", Vector3(sx0 + 0.3, y, sz0 + 0.3), Vector3(sx0 + sw - 0.3, y + 3.0, sz0 + sd - 0.3), Color.WHITE)
			b.box("lamp", Vector3(sx0 + 0.25, y + 3.0, sz0 + 0.25), Vector3(sx0 + sw - 0.25, y + 3.15, sz0 + sd - 0.25), Color(0.75, 0.85, 1.0))
			y += 3.15
		_:
			# Flat top with a mast.
			KitParts.roof_clutter(c, sx0, sz0, sw, sd, y, true)
			b.cylinder("steel", Vector3(cx, y, cz), 0.18, 0.06, needle, 6, Color(0.75, 0.2, 0.15), false)
			y += needle
	b.box("lamp", Vector3(cx - 0.1, y, cz - 0.1), Vector3(cx + 0.1, y + 0.25, cz + 0.1), Color(1.0, 0.1, 0.05))
	c.glow(Vector3(cx, y + 0.1, cz))
	c.top(y + 0.25)
	KitParts.tree(c, Vector3(x0 + 0.4, 0, d - 0.2), 0.7)


static func _corner_fins(c: BuildingKit.Ctx, x0: float, z0: float, w: float, d: float, y0: float, y1: float, col: Color) -> void:
	for p in [Vector2(x0, z0), Vector2(x0 + w, z0), Vector2(x0, z0 + d), Vector2(x0 + w, z0 + d)]:
		c.b.box("steel", Vector3(p.x - 0.12, y0, p.y - 0.12), Vector3(p.x + 0.12, y1, p.y + 0.12), col)
