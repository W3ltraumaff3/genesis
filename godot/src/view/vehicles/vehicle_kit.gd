class_name VehicleKit
extends RefCounted
## Procedural vehicles for the valley's traffic (graphics.md §8), in the spirit
## of BuildingKit: code-built meshes, one shared material, variants by seed.
##
## Local frame: forward is -Z, the axle line across X, y = 0 the ground. Every
## mesh is re-centred so its footprint is centred on the origin; `info(kind)`
## gives its length/width. One surface per mesh: UV2.x holds the surface kind
## (vehicle.gdshader), UV2.y a pivot height for legs that swing (animals,
## walkers, cyclists). Paint and clothes vary per instance (INSTANCE_CUSTOM),
## so one mesh serves every colour of a kind.

## Surface kinds (UV2.x), matching vehicle.gdshader.
const KIND := {
	"paint": 0, "trim": 1, "wood": 2, "metal": 3, "iron": 4, "glass": 5, "window": 6,
	"lamp_f": 7, "lamp_r": 8, "lantern": 9, "cloth": 10, "tint": 11, "rubber": 12,
	"hide": 13, "skin": 14, "leg_a": 15, "leg_b": 16, "canvas": 17,
}

## Motor vehicles and rail cars are drawn a little under real size: the
## valley's houses are compact and its streets one 2 m tile wide. Animals,
## carts and their people keep villager scale.
const SCALE := {"bicycle": 0.9, "early_car": 0.85, "early_lorry": 0.85, "car": 0.82, "van": 0.82, "bus": 0.78,
	"lorry": 0.8, "steam_loco": 0.85, "tender": 0.85, "rail_coach": 0.85, "goods_wagon": 0.85, "emu_cab": 0.82,
	"emu_car": 0.82, "tram": 0.82, "tram_modern": 0.8, "monorail_cab": 0.82, "monorail_car": 0.82}

## Per kind: variants (mesh shapes), top speed m/s, leg stride m (0 = no legs),
## lights ("" none, "lantern", "lamps": front and rear), paint palette.
const SPEC := {
	"hand_cart": {"variants": 3, "speed": 0.95, "stride": 1.2, "lights": "lantern", "paint": "rustic"},
	"ox_cart": {"variants": 2, "speed": 0.8, "stride": 1.3, "lights": "lantern", "paint": "rustic"},
	"horse_cart": {"variants": 3, "speed": 1.7, "stride": 2.0, "lights": "lantern", "paint": "rustic"},
	"covered_wagon": {"variants": 2, "speed": 1.4, "stride": 1.9, "lights": "lantern", "paint": "canvas"},
	"carriage": {"variants": 2, "speed": 2.6, "stride": 2.4, "lights": "lantern", "paint": "coach"},
	"coach": {"variants": 2, "speed": 2.3, "stride": 2.4, "lights": "lantern", "paint": "coach"},
	"dray": {"variants": 2, "speed": 1.6, "stride": 2.0, "lights": "lantern", "paint": "coach"},
	"bicycle": {"variants": 2, "speed": 2.6, "stride": 1.6, "lights": "lamps", "paint": "bike"},
	"early_car": {"variants": 2, "speed": 3.8, "stride": 0.0, "lights": "lamps", "paint": "early_car"},
	"early_lorry": {"variants": 2, "speed": 3.0, "stride": 0.0, "lights": "lamps", "paint": "early_car"},
	"car": {"variants": 3, "speed": 5.4, "stride": 0.0, "lights": "lamps", "paint": "car"},
	"van": {"variants": 1, "speed": 4.8, "stride": 0.0, "lights": "lamps", "paint": "lorry"},
	"bus": {"variants": 1, "speed": 4.0, "stride": 0.0, "lights": "lamps", "paint": "bus"},
	"lorry": {"variants": 2, "speed": 4.0, "stride": 0.0, "lights": "lamps", "paint": "lorry"},
	"steam_loco": {"variants": 1, "speed": 6.0, "stride": 0.0, "lights": "lamps", "paint": "loco"},
	"tender": {"variants": 1, "speed": 6.0, "stride": 0.0, "lights": "", "paint": "loco"},
	"rail_coach": {"variants": 1, "speed": 6.0, "stride": 0.0, "lights": "", "paint": "rail_coach"},
	"goods_wagon": {"variants": 2, "speed": 6.0, "stride": 0.0, "lights": "", "paint": "goods"},
	"emu_cab": {"variants": 1, "speed": 9.0, "stride": 0.0, "lights": "lamps", "paint": "emu"},
	"emu_car": {"variants": 1, "speed": 9.0, "stride": 0.0, "lights": "", "paint": "emu"},
	"tram": {"variants": 1, "speed": 4.0, "stride": 0.0, "lights": "lamps", "paint": "tram"},
	"tram_modern": {"variants": 1, "speed": 5.0, "stride": 0.0, "lights": "lamps", "paint": "emu"},
	"monorail_cab": {"variants": 1, "speed": 8.0, "stride": 0.0, "lights": "lamps", "paint": "emu"},
	"monorail_car": {"variants": 1, "speed": 8.0, "stride": 0.0, "lights": "", "paint": "emu"},
}

## Paint palettes (sRGB), picked per instance.
const PALETTES := {
	"rustic": [Color(0.55, 0.4, 0.25), Color(0.5, 0.36, 0.22), Color(0.44, 0.3, 0.2), Color(0.42, 0.18, 0.12), Color(0.24, 0.34, 0.42)],
	"canvas": [Color(0.9, 0.86, 0.74), Color(0.86, 0.8, 0.66), Color(0.8, 0.76, 0.66), Color(0.72, 0.62, 0.48)],
	"coach": [Color(0.42, 0.08, 0.08), Color(0.1, 0.2, 0.14), Color(0.1, 0.13, 0.26), Color(0.07, 0.07, 0.08), Color(0.5, 0.36, 0.1)],
	"bike": [Color(0.08, 0.08, 0.09), Color(0.12, 0.26, 0.5), Color(0.55, 0.1, 0.08), Color(0.2, 0.36, 0.2), Color(0.85, 0.85, 0.82)],
	"early_car": [Color(0.05, 0.05, 0.06), Color(0.05, 0.05, 0.06), Color(0.08, 0.16, 0.1), Color(0.3, 0.07, 0.07), Color(0.08, 0.1, 0.22), Color(0.36, 0.3, 0.2)],
	"car": [Color(0.92, 0.92, 0.9), Color(0.7, 0.71, 0.72), Color(0.08, 0.08, 0.09), Color(0.35, 0.36, 0.38), Color(0.62, 0.08, 0.07),
		Color(0.1, 0.2, 0.45), Color(0.12, 0.26, 0.2), Color(0.72, 0.66, 0.52), Color(0.9, 0.72, 0.1), Color(0.22, 0.42, 0.62)],
	"bus": [Color(0.75, 0.1, 0.08), Color(0.92, 0.78, 0.2), Color(0.15, 0.35, 0.62), Color(0.2, 0.5, 0.3)],
	"lorry": [Color(0.92, 0.92, 0.9), Color(0.18, 0.32, 0.6), Color(0.68, 0.12, 0.1), Color(0.2, 0.42, 0.24), Color(0.85, 0.55, 0.12)],
	"loco": [Color(0.06, 0.06, 0.07), Color(0.12, 0.3, 0.16), Color(0.36, 0.08, 0.06)],
	"rail_coach": [Color(0.42, 0.2, 0.1), Color(0.36, 0.08, 0.07), Color(0.12, 0.24, 0.14)],
	"goods": [Color(0.42, 0.18, 0.12), Color(0.35, 0.33, 0.3), Color(0.24, 0.26, 0.3)],
	"emu": [Color(0.75, 0.1, 0.1), Color(0.12, 0.3, 0.62), Color(0.15, 0.5, 0.35), Color(0.9, 0.55, 0.1)],
	"tram": [Color(0.62, 0.1, 0.08), Color(0.12, 0.34, 0.2), Color(0.85, 0.66, 0.15), Color(0.12, 0.22, 0.46)],
}

## Clothes and canvas colours (vehicle.gdshader TINTS, same order).
const TINTS := [Color(0.42, 0.32, 0.22), Color(0.52, 0.18, 0.14), Color(0.22, 0.3, 0.45), Color(0.32, 0.4, 0.24),
	Color(0.62, 0.56, 0.42), Color(0.18, 0.18, 0.2), Color(0.55, 0.45, 0.3), Color(0.72, 0.68, 0.6),
	Color(0.3, 0.22, 0.3), Color(0.68, 0.38, 0.16), Color(0.25, 0.42, 0.5), Color(0.75, 0.74, 0.72),
	Color(0.45, 0.12, 0.2), Color(0.14, 0.2, 0.3), Color(0.58, 0.5, 0.18), Color(0.85, 0.35, 0.25)]

const WOOD := Color(0.5, 0.35, 0.21)
const WOOD_D := Color(0.36, 0.24, 0.15)
const IRON := Color(0.16, 0.16, 0.17)
const STRAW := Color(0.85, 0.7, 0.38)
const SKIN := [Color(0.92, 0.74, 0.6), Color(0.78, 0.58, 0.42), Color(0.55, 0.38, 0.26), Color(0.95, 0.8, 0.68)]
const HORSES := [Color(0.42, 0.25, 0.14), Color(0.55, 0.32, 0.16), Color(0.14, 0.11, 0.1), Color(0.68, 0.66, 0.62), Color(0.32, 0.2, 0.12)]
const OXEN := [Color(0.62, 0.52, 0.4), Color(0.4, 0.28, 0.18), Color(0.78, 0.72, 0.62)]

## LOD levels: 0 full detail (near), 1 simplified (far).
const LODS := 2


class Ctx:
	var b := MeshBuilder.new()
	var rng := RandomNumberGenerator.new()
	var lod := 0
	var variant := 0
	var _stack: Array[Transform3D] = []

	func push(origin: Vector3, yaw := 0.0) -> void:
		_stack.append(b.xform)
		b.xform = b.xform * Transform3D(Basis(Vector3.UP, yaw), origin)

	func pop() -> void:
		b.xform = _stack.pop_back()

	func segs(n: int) -> int:
		return n if lod == 0 else maxi(5, n / 2)


static var _meshes: Dictionary = {}   ## "kind/variant/lod" -> ArrayMesh
static var _info: Dictionary = {}     ## kind -> {length, width, height}
static var _material: ShaderMaterial
static var _glow_material: ShaderMaterial


static func kinds() -> Array[String]:
	var out: Array[String] = []
	for k in SPEC:
		out.append(str(k))
	return out


static func variants(kind: String) -> int:
	return int((SPEC.get(kind, {}) as Dictionary).get("variants", 1))


static func speed(kind: String) -> float:
	return float((SPEC.get(kind, {}) as Dictionary).get("speed", 2.0))


static func stride(kind: String) -> float:
	return float((SPEC.get(kind, {}) as Dictionary).get("stride", 0.0))


static func lights(kind: String) -> String:
	return str((SPEC.get(kind, {}) as Dictionary).get("lights", ""))


static func palette(kind: String) -> Array:
	return PALETTES.get(str((SPEC.get(kind, {}) as Dictionary).get("paint", "car")), PALETTES["car"])


## {length, width, height} in metres (variant 0, full detail).
static func info(kind: String) -> Dictionary:
	if not _info.has(kind):
		mesh(kind, 0, 0)
	return _info.get(kind, {"length": 3.0, "width": 1.4, "height": 1.5})


static func length_of(kind: String) -> float:
	return float(info(kind)["length"])


## The shared material (one for every vehicle mesh).
static func material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = load("res://src/view/vehicles/vehicle.gdshader")
		_material.set_shader_parameter("noise_tex", ViewMaterials.noise_texture())
		ViewMaterials.register_night(_material)
	return _material


## Additive ground glow under headlights (a quad 1 x 1, scaled per instance).
static func glow_material() -> ShaderMaterial:
	if _glow_material == null:
		_glow_material = ShaderMaterial.new()
		_glow_material.shader = load("res://src/view/vehicles/headlight_glow.gdshader")
		ViewMaterials.register_night(_glow_material)
	return _glow_material


static func glow_mesh() -> ArrayMesh:
	var key := "glow"
	if _meshes.has(key):
		return _meshes[key]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pts := [Vector3(-0.5, 0, -1.0), Vector3(0.5, 0, -1.0), Vector3(0.5, 0, 0.0), Vector3(-0.5, 0, 0.0)]
	var uvs := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
	for i in [0, 1, 2, 0, 2, 3]:
		st.set_normal(Vector3.UP)
		st.set_uv(uvs[i])
		st.add_vertex(pts[i])
	var m := st.commit()
	m.surface_set_material(0, glow_material())
	_meshes[key] = m
	return m


## The mesh of a kind/variant at a LOD (cached).
static func mesh(kind: String, variant := 0, lod := 0) -> ArrayMesh:
	variant = clampi(variant, 0, variants(kind) - 1)
	lod = clampi(lod, 0, LODS - 1)
	var key := "%s/%d/%d" % [kind, variant, lod]
	if _meshes.has(key):
		return _meshes[key]
	var c := Ctx.new()
	c.lod = lod
	c.variant = variant
	c.rng.seed = hash(kind) ^ (variant * 7919)
	_build(c, kind)
	var m := _commit(c.b, float(SCALE.get(kind, 1.0)))
	_meshes[key] = m
	if variant == 0 and lod == 0:
		var bb := m.get_aabb()
		_info[kind] = {"length": bb.size.z, "width": bb.size.x, "height": bb.size.y}
	return m


static func clear_cache() -> void:
	_meshes.clear()
	_info.clear()


static func _build(c: Ctx, kind: String) -> void:
	match kind:
		"hand_cart": _hand_cart(c)
		"ox_cart": _ox_cart(c)
		"horse_cart": _horse_cart(c)
		"covered_wagon": _covered_wagon(c)
		"carriage": _carriage(c)
		"coach": _coach(c)
		"dray": _dray(c)
		"bicycle": _bicycle(c)
		"early_car": _early_car(c)
		"early_lorry": _early_lorry(c)
		"car": _car(c)
		"van": _van(c)
		"bus": _bus(c)
		"lorry": _lorry(c)
		"steam_loco": _steam_loco(c)
		"tender": _tender(c)
		"rail_coach": _rail_coach(c)
		"goods_wagon": _goods_wagon(c)
		"emu_cab": _emu(c, true)
		"emu_car": _emu(c, false)
		"tram": _tram(c)
		"tram_modern": _tram_modern(c)
		"monorail_cab": _monorail(c, true)
		"monorail_car": _monorail(c, false)
		_: c.b.box("paint", Vector3(-0.6, 0.2, -1.2), Vector3(0.6, 1.2, 1.2), Color.WHITE)


## One surface: UV2 = (kind, pivot); the footprint re-centred on the origin.
static func _commit(b: MeshBuilder, scale := 1.0) -> ArrayMesh:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var uvs := PackedVector2Array()
	var uv2s := PackedVector2Array()
	var idx := PackedInt32Array()
	var mn := Vector3(INF, INF, INF)
	var mx := Vector3(-INF, -INF, -INF)
	for key in b.keys():
		var s: Dictionary = b._surfaces[key]
		var parts := str(key).split("@")
		var kind := float(KIND.get(parts[0], 0))
		var pivot := float(parts[1]) if parts.size() > 1 else 0.0
		var base := verts.size()
		var v: PackedVector3Array = s["v"]
		verts.append_array(v)
		norms.append_array(s["n"])
		cols.append_array(s["c"])
		uvs.append_array(s["uv"])
		for p in v:
			uv2s.append(Vector2(kind, pivot))
			mn = mn.min(p)
			mx = mx.max(p)
		for i in (s["i"] as PackedInt32Array):
			idx.append(base + i)
	var shift := Vector3(-(mn.x + mx.x) * 0.5, 0.0, -(mn.z + mx.z) * 0.5)
	for i in verts.size():
		verts[i] = (verts[i] + shift) * scale
	for i in uv2s.size():
		var u2 := uv2s[i]
		u2.y *= scale
		uv2s[i] = u2
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	arrays[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	m.surface_set_material(0, material())
	return m


# --- shape helpers -------------------------------------------------------------------

## Extrudes a convex side profile (points (z, y)) across x0..x1.
static func _prism(c: Ctx, key: String, prof: Array, x0: float, x1: float, col: Color) -> void:
	var b := c.b
	var n := prof.size()
	var cen := Vector2.ZERO
	for p: Vector2 in prof:
		cen += p
	cen /= float(n)
	for i in n:
		var p: Vector2 = prof[i]
		var q: Vector2 = prof[(i + 1) % n]
		var e := q - p
		if e.length_squared() < 1e-8:
			continue
		var nr := Vector2(-e.y, e.x)
		if nr.dot((p + q) * 0.5 - cen) < 0.0:
			nr = -nr
		var ln := e.length()
		b.quad_uv(key, Vector3(x0, p.y, p.x), Vector3(x1, p.y, p.x), Vector3(x1, q.y, q.x), Vector3(x0, q.y, q.x),
				Vector2(x0, 0), Vector2(x1, 0), Vector2(x1, ln), Vector2(x0, ln), col, Vector3(0, nr.y, nr.x))
	for side in [x0, x1]:
		var want := Vector3(-1.0 if side == x0 else 1.0, 0, 0)
		var p0: Vector2 = prof[0]
		for i in range(1, n - 1):
			var p1: Vector2 = prof[i]
			var p2: Vector2 = prof[i + 1]
			b.tri_n(key, Vector3(side, p0.y, p0.x), Vector3(side, p1.y, p1.x), Vector3(side, p2.y, p2.x), col, want,
					Vector2(p0.x, p0.y), Vector2(p1.x, p1.y), Vector2(p2.x, p2.y))


## A body with chamfered top edges front and back: z0 (front) .. z1, y0 .. y1.
static func _body(c: Ctx, key: String, z0: float, z1: float, y0: float, y1: float, hw: float, cf: float, col: Color, cb := -1.0) -> void:
	var back := cf if cb < 0.0 else cb
	var prof: Array = [Vector2(z0, y0), Vector2(z0, y1 - cf), Vector2(z0 + cf, y1), Vector2(z1 - back, y1), Vector2(z1, y1 - back), Vector2(z1, y0)]
	_prism(c, key, prof, -hw, hw, col)


## A wheel with its axle along X, centred at `p`.
static func _wheel(c: Ctx, p: Vector3, r: float, w: float, key: String, col: Color, hub_key := "", hub_col := Color.BLACK, spokes := 0) -> void:
	var b := c.b
	var saved := b.xform
	b.xform = saved * Transform3D(Basis(Vector3(0, 0, 1), -PI * 0.5), p + Vector3(-w * 0.5, 0, 0))
	b.cylinder(key, Vector3.ZERO, r, r, w, c.segs(14), col)
	if hub_key != "":
		b.cylinder(hub_key, Vector3(0, -0.01, 0), r * 0.32, r * 0.32, w + 0.02, c.segs(8), hub_col)
	b.xform = saved
	if spokes > 0 and c.lod == 0:
		for side in [-1.0, 1.0]:
			var x: float = p.x + side * (w * 0.5 + 0.006)
			for k in spokes:
				var a := PI * float(k) / float(spokes)
				var d := Vector3(0, sin(a), cos(a)) * r * 0.86
				b.beam(hub_key if hub_key != "" else key, Vector3(x, p.y, p.z) - d, Vector3(x, p.y, p.z) + d, maxf(0.018, r * 0.07), hub_col)


## A pair of wheels on an axle at height r, z position `z`, track half-width `hw`.
static func _axle(c: Ctx, z: float, r: float, hw: float, w: float, key: String, col: Color, hub_key := "", hub_col := Color.BLACK, spokes := 0) -> void:
	for s in [-1.0, 1.0]:
		_wheel(c, Vector3(s * hw, r, z), r, w, key, col, hub_key, hub_col, spokes)
	if c.lod == 0:
		c.b.beam("iron", Vector3(-hw, r, z), Vector3(hw, r, z), 0.05, IRON)


## A lamp face (quad facing `dir` ±Z) at p.
static func _lamp(c: Ctx, key: String, p: Vector3, sx: float, sy: float, dir: float) -> void:
	var b := c.b
	var z := p.z
	var col := Color(1, 1, 1)
	b.quad_uv(key, Vector3(p.x - sx, p.y + sy, z), Vector3(p.x + sx, p.y + sy, z), Vector3(p.x + sx, p.y - sy, z), Vector3(p.x - sx, p.y - sy, z),
			Vector2.ZERO, Vector2(1, 0), Vector2(1, 1), Vector2(0, 1), col, Vector3(0, 0, dir))


## Window band on both sides (x = ±hw) from z0 to z1 between y0 and y1,
## split into panes with pillars of the body colour behind.
static func _side_windows(c: Ctx, key: String, z0: float, z1: float, y0: float, y1: float, hw: float, panes: int, gap := 0.08) -> void:
	var b := c.b
	var step := (z1 - z0) / float(maxi(panes, 1))
	for s in [-1.0, 1.0]:
		var x: float = s * (hw + 0.008)
		for i in panes:
			var a := z0 + float(i) * step + gap * 0.5
			var e := a + step - gap
			b.quad_uv(key, Vector3(x, y1, a), Vector3(x, y1, e), Vector3(x, y0, e), Vector3(x, y0, a),
					Vector2(a, y1), Vector2(e, y1), Vector2(e, y0), Vector2(a, y0), Color(1, 1, 1), Vector3(s, 0, 0))


## End window (windscreen) facing dir (-1 front, +1 back) at z, slanted by `lean` m.
static func _end_window(c: Ctx, key: String, z: float, y0: float, y1: float, hw: float, dir: float, lean := 0.0) -> void:
	var zb := z
	var zt := z - dir * lean
	c.b.quad_uv(key, Vector3(-hw, y1, zt), Vector3(hw, y1, zt), Vector3(hw, y0, zb), Vector3(-hw, y0, zb),
			Vector2.ZERO, Vector2(1, 0), Vector2(1, 1), Vector2(0, 1), Color(1, 1, 1), Vector3(0, lean * 0.5, dir).normalized())


# --- people and animals ----------------------------------------------------------------

## A walking (or pushing) figure, facing -Z, feet at p. Legs swing (leg_a/leg_b).
static func _walker(c: Ctx, p: Vector3, push := false, hat := true) -> void:
	var b := c.b
	var skin: Color = SKIN[c.rng.randi_range(0, SKIN.size() - 1)]
	var hip := 0.72
	var trousers := Color(0.32, 0.26, 0.2).darkened(c.rng.randf() * 0.3)
	var pa := "leg_a@%.2f" % hip
	var pb := "leg_b@%.2f" % hip
	for s in [-1.0, 1.0]:
		var key: String = pa if s < 0.0 else pb
		b.box(key, p + Vector3(s * 0.1 - 0.055, 0.0, -0.06), p + Vector3(s * 0.1 + 0.055, hip, 0.06), trousers)
		if c.lod == 0:
			b.box(key, p + Vector3(s * 0.1 - 0.06, 0.0, -0.11), p + Vector3(s * 0.1 + 0.06, 0.08, 0.07), Color(0.18, 0.13, 0.1))
	# Tunic (tinted per instance) and head.
	b.box("tint", p + Vector3(-0.19, hip - 0.12, -0.12), p + Vector3(0.19, hip + 0.52, 0.12), Color(1, 1, 1))
	b.blob("skin", p + Vector3(0, hip + 0.68, 0), Vector3(0.11, 0.13, 0.11), skin)
	if c.lod == 0:
		var arm_y := hip + 0.44
		for s in [-1.0, 1.0]:
			var sh: Vector3 = p + Vector3(s * 0.22, arm_y, 0)
			var hand: Vector3 = p + (Vector3(s * 0.2, hip + 0.2, -0.45) if push else Vector3(s * 0.25, hip + 0.02, 0.0))
			b.beam("tint", sh, hand, 0.08, Color(0.92, 0.92, 0.92))
			b.blob("skin", hand, Vector3(0.045, 0.045, 0.045), skin)
		if hat:
			b.cylinder("cloth", p + Vector3(0, hip + 0.77, 0), 0.17, 0.08, 0.1, 8, Color(0.48, 0.4, 0.26))


## A seated figure (driver), facing -Z, seat surface at p.
static func _sitter(c: Ctx, p: Vector3, top_hat := false) -> void:
	var b := c.b
	var skin: Color = SKIN[c.rng.randi_range(0, SKIN.size() - 1)]
	var trousers := Color(0.25, 0.22, 0.2)
	if c.lod == 0:
		for s in [-1.0, 1.0]:
			b.box("cloth", p + Vector3(s * 0.1 - 0.06, 0.0, -0.38), p + Vector3(s * 0.1 + 0.06, 0.12, 0.02), trousers)
			b.box("cloth", p + Vector3(s * 0.1 - 0.055, -0.42, -0.4), p + Vector3(s * 0.1 + 0.055, 0.02, -0.3), trousers)
	b.box("tint", p + Vector3(-0.18, 0.0, -0.08), p + Vector3(0.18, 0.55, 0.14), Color(1, 1, 1))
	b.blob("skin", p + Vector3(0, 0.7, 0.02), Vector3(0.105, 0.125, 0.105), skin)
	if c.lod == 0:
		for s in [-1.0, 1.0]:
			b.beam("tint", p + Vector3(s * 0.21, 0.46, 0.02), p + Vector3(s * 0.16, 0.25, -0.3), 0.075, Color(0.92, 0.92, 0.92))
		if top_hat:
			b.cylinder("cloth", p + Vector3(0, 0.79, 0.02), 0.15, 0.15, 0.03, 8, Color(0.06, 0.06, 0.07))
			b.cylinder("cloth", p + Vector3(0, 0.8, 0.02), 0.09, 0.095, 0.2, 8, Color(0.06, 0.06, 0.07))
		else:
			b.cylinder("cloth", p + Vector3(0, 0.79, 0.02), 0.16, 0.08, 0.1, 8, Color(0.45, 0.38, 0.26))


## A horse facing -Z, hooves at p (shoulder height ~1.25 m).
static func _horse(c: Ctx, p: Vector3, coat: Color, heavy := false) -> void:
	var b := c.b
	var k := 1.12 if heavy else 1.0
	var body_y := 0.98 * k
	var leg_top := 0.9 * k
	var pa := "leg_a@%.2f" % leg_top
	var pb := "leg_b@%.2f" % leg_top
	b.blob("hide", p + Vector3(0, body_y, 0.0), Vector3(0.23 * k, 0.27 * k, 0.6 * k), coat, null, 0.0, 1 if c.lod == 0 else 0)
	# Legs: front-left + rear-right swing together (leg_a), the others opposite.
	var dark := coat.darkened(0.25)
	for spec in [[-1.0, -0.42, pa], [1.0, 0.42, pa], [1.0, -0.42, pb], [-1.0, 0.42, pb]]:
		var x: float = spec[0] * 0.13 * k
		var z: float = spec[1] * k
		var key: String = spec[2]
		b.box(key, p + Vector3(x - 0.05 * k, 0.06, z - 0.05 * k), p + Vector3(x + 0.05 * k, leg_top, z + 0.05 * k), coat)
		b.box(key, p + Vector3(x - 0.055 * k, 0.0, z - 0.06 * k), p + Vector3(x + 0.055 * k, 0.09, z + 0.06 * k), Color(0.12, 0.1, 0.08) if not heavy else Color(0.85, 0.82, 0.78))
	# Neck and head.
	var neck0 := p + Vector3(0, body_y + 0.08, -0.45 * k)
	var head := p + Vector3(0, body_y + 0.5 * k, -0.78 * k)
	b.beam("hide", neck0, head + Vector3(0, -0.05, 0.08), 0.2 * k, coat)
	var saved := b.xform
	b.xform = saved * Transform3D(Basis(Vector3.RIGHT, 0.75), head + Vector3(0, -0.07, -0.08))
	b.blob("hide", Vector3.ZERO, Vector3(0.09 * k, 0.1 * k, 0.24 * k), coat, null, 0.0, 1 if c.lod == 0 else 0)
	b.xform = saved
	if c.lod == 0:
		for s in [-1.0, 1.0]:
			b.beam("hide", head + Vector3(s * 0.05, 0.05, 0.1), head + Vector3(s * 0.06, 0.18, 0.13), 0.04, dark)
		# Mane and tail.
		b.beam("hide", neck0 + Vector3(0, 0.12, 0.05), head + Vector3(0, 0.08, 0.12), 0.06, dark.darkened(0.3))
		b.beam("hide", p + Vector3(0, body_y + 0.12, 0.58 * k), p + Vector3(0, body_y - 0.45, 0.72 * k), 0.08, dark.darkened(0.3))
		# Collar for the harness.
		b.cylinder("wood", neck0 + Vector3(0, -0.1, 0.02), 0.2 * k, 0.17 * k, 0.12, 8, Color(0.3, 0.2, 0.12))


## An ox facing -Z, hooves at p (low and broad, with horns and a yoke).
static func _ox(c: Ctx, p: Vector3, coat: Color) -> void:
	var b := c.b
	var leg_top := 0.66
	var pa := "leg_a@%.2f" % leg_top
	var pb := "leg_b@%.2f" % leg_top
	b.blob("hide", p + Vector3(0, 0.85, 0.0), Vector3(0.3, 0.32, 0.62), coat, null, 0.0, 1 if c.lod == 0 else 0)
	for spec in [[-1.0, -0.4, pa], [1.0, 0.42, pa], [1.0, -0.4, pb], [-1.0, 0.42, pb]]:
		var x: float = spec[0] * 0.17
		var z: float = spec[1]
		b.box(str(spec[2]), p + Vector3(x - 0.065, 0.0, z - 0.065), p + Vector3(x + 0.065, leg_top, z + 0.065), coat.darkened(0.1))
	var head := p + Vector3(0, 0.86, -0.72)
	b.blob("hide", head, Vector3(0.15, 0.16, 0.2), coat, null, 0.0, 1 if c.lod == 0 else 0)
	if c.lod == 0:
		for s in [-1.0, 1.0]:
			b.beam("trim", head + Vector3(s * 0.1, 0.12, 0.02), head + Vector3(s * 0.3, 0.26, -0.04), 0.045, Color(0.88, 0.84, 0.72))
		b.beam("hide", p + Vector3(0, 1.0, 0.6), p + Vector3(0, 0.45, 0.68), 0.06, coat.darkened(0.3))
		b.box("wood", head + Vector3(-0.42, 0.12, 0.16), head + Vector3(0.42, 0.22, 0.26), WOOD_D)


static func _coat(c: Ctx) -> Color:
	return HORSES[c.rng.randi_range(0, HORSES.size() - 1)]


# --- loads ---------------------------------------------------------------------------

static func _load(c: Ctx, kind: int, x0: float, x1: float, z0: float, z1: float, y: float) -> void:
	var b := c.b
	match kind:
		0:   # barrels
			var n := int((z1 - z0) / 0.5)
			for i in n:
				for s in [-1.0, 1.0]:
					var x: float = (x0 + x1) * 0.5 + s * (x1 - x0) * 0.24
					var z := z0 + 0.25 + float(i) * 0.5
					b.cylinder("wood", Vector3(x, y, z), 0.2, 0.2, 0.5, c.segs(10), WOOD.lightened(0.1))
					if c.lod == 0:
						b.cylinder("iron", Vector3(x, y + 0.08, z), 0.205, 0.205, 0.04, 10, IRON, false)
						b.cylinder("iron", Vector3(x, y + 0.38, z), 0.205, 0.205, 0.04, 10, IRON, false)
		1:   # sacks
			var n := int((z1 - z0) / 0.4)
			for i in n:
				for s in [-1.0, 1.0]:
					var x: float = (x0 + x1) * 0.5 + s * (x1 - x0) * 0.22
					b.blob("cloth", Vector3(x, y + 0.16, z0 + 0.22 + float(i) * 0.4), Vector3(0.2, 0.16, 0.18), Color(0.78, 0.7, 0.52).darkened(c.rng.randf() * 0.15), c.rng, 0.15)
		2:   # hay
			b.blob("cloth", Vector3((x0 + x1) * 0.5, y + 0.25, (z0 + z1) * 0.5), Vector3((x1 - x0) * 0.55, 0.42, (z1 - z0) * 0.55), STRAW, c.rng, 0.12, 1)
		3:   # crates
			var n := int((z1 - z0) / 0.55)
			for i in n:
				var z := z0 + 0.05 + float(i) * 0.55
				var h := 0.42 + c.rng.randf() * 0.12
				b.box("wood", Vector3(x0 + 0.06, y, z), Vector3(x1 - 0.06, y + h, z + 0.48), WOOD.lightened(0.18).darkened(c.rng.randf() * 0.15))
		4:   # logs
			for i in 5:
				var x := x0 + 0.12 + float(i % 3) * (x1 - x0 - 0.24) / 2.0
				var yy := y + 0.1 + float(i / 3) * 0.17
				var saved := c.b.xform
				c.b.xform = saved * Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(x, yy, z0 - 0.15))
				b.cylinder("wood", Vector3.ZERO, 0.09, 0.09, z1 - z0 + 0.3, c.segs(8), Color(0.45, 0.32, 0.2))
				c.b.xform = saved


# --- medieval ----------------------------------------------------------------------------

static func _cart_bed(c: Ctx, z0: float, z1: float, hw: float, y: float, side_h: float, col: Color) -> void:
	var b := c.b
	b.box("wood", Vector3(-hw, y, z0), Vector3(hw, y + 0.08, z1), col)
	if side_h > 0.0:
		b.box("wood", Vector3(-hw, y + 0.08, z0), Vector3(-hw + 0.05, y + side_h, z1), col.darkened(0.08))
		b.box("wood", Vector3(hw - 0.05, y + 0.08, z0), Vector3(hw, y + side_h, z1), col.darkened(0.08))
		b.box("wood", Vector3(-hw, y + 0.08, z1 - 0.05), Vector3(hw, y + side_h, z1), col.darkened(0.12))
		b.box("wood", Vector3(-hw, y + 0.08, z0), Vector3(hw, y + side_h, z0 + 0.05), col.darkened(0.12))


static func _hanging_lantern(c: Ctx, p: Vector3) -> void:
	var b := c.b
	b.beam("iron", p + Vector3(0, 0.25, 0), p + Vector3(0, 0.1, 0), 0.015, IRON)
	b.box("lantern", p + Vector3(-0.05, -0.06, -0.05), p + Vector3(0.05, 0.08, 0.05), Color(1, 0.8, 0.5))
	if c.lod == 0:
		b.box("iron", p + Vector3(-0.065, 0.08, -0.065), p + Vector3(0.065, 0.11, 0.065), IRON)


static func _hand_cart(c: Ctx) -> void:
	var b := c.b
	var col := WOOD
	_cart_bed(c, -1.0, 0.1, 0.38, 0.42, 0.24, col)
	_axle(c, -0.42, 0.3, 0.46, 0.06, "wood", WOOD_D, "iron", IRON, 5)
	for s in [-1.0, 1.0]:
		b.beam("wood", Vector3(s * 0.32, 0.45, 0.05), Vector3(s * 0.3, 0.82, 0.62), 0.05, col)
	b.beam("wood", Vector3(-0.3, 0.82, 0.62), Vector3(0.3, 0.82, 0.62), 0.04, col)
	b.beam("wood", Vector3(0.0, 0.42, -1.0), Vector3(0.0, 0.0, -1.0), 0.05, col)
	_load(c, [1, 2, 3][c.variant % 3], -0.34, 0.34, -0.95, 0.05, 0.5)
	_walker(c, Vector3(0, 0, 0.98), true)
	if c.lod == 0:
		_hanging_lantern(c, Vector3(0.3, 0.6, 0.6))


static func _shafts(c: Ctx, z_cart: float, z_tip: float, hw: float, y0: float, y1: float) -> void:
	for s in [-1.0, 1.0]:
		c.b.beam("wood", Vector3(s * hw, y0, z_cart), Vector3(s * hw * 0.9, y1, z_tip), 0.055, WOOD_D)


static func _ox_cart(c: Ctx) -> void:
	var b := c.b
	_ox(c, Vector3(0, 0, -1.65), OXEN[c.rng.randi_range(0, OXEN.size() - 1)])
	_cart_bed(c, -0.75, 0.85, 0.55, 0.62, 0.32, WOOD)
	_axle(c, 0.05, 0.5, 0.64, 0.09, "wood", WOOD_D, "iron", IRON, 0)
	if c.lod == 0:
		b.beam("wood", Vector3(0, 0.66, -0.75), Vector3(0, 1.0, -2.3), 0.07, WOOD_D)
	_load(c, [2, 4][c.variant % 2], -0.5, 0.5, -0.7, 0.8, 0.7)
	_walker(c, Vector3(-0.62, 0, -1.25), false)
	if c.lod == 0:
		b.beam("wood", Vector3(-0.47, 0.95, -1.4), Vector3(-0.2, 1.7, -2.0), 0.025, WOOD_D)
		_hanging_lantern(c, Vector3(0.52, 0.9, 0.84))


static func _horse_cart(c: Ctx) -> void:
	_horse(c, Vector3(0, 0, -1.75), _coat(c))
	_cart_bed(c, -0.65, 0.95, 0.55, 0.62, 0.28, WOOD.darkened(c.rng.randf() * 0.15))
	_axle(c, 0.25, 0.48, 0.64, 0.08, "wood", WOOD_D, "iron", IRON, 6)
	_shafts(c, -0.6, -2.0, 0.35, 0.68, 0.98)
	var load_kind: int = [0, 1, 3][c.variant % 3]
	_load(c, load_kind, -0.5, 0.5, -0.1, 0.9, 0.7)
	c.b.box("wood", Vector3(-0.5, 0.7, -0.62), Vector3(0.5, 0.82, -0.3), WOOD_D)
	_sitter(c, Vector3(0, 0.82, -0.45))
	if c.lod == 0:
		_hanging_lantern(c, Vector3(0.55, 1.02, -0.62))


static func _covered_wagon(c: Ctx) -> void:
	var b := c.b
	for s in [-1.0, 1.0]:
		_horse(c, Vector3(s * 0.34, 0, -2.4), _coat(c), c.variant == 1)
	b.beam("wood", Vector3(0, 0.62, -1.1), Vector3(0, 0.9, -2.9), 0.07, WOOD_D)
	_cart_bed(c, -1.15, 1.35, 0.62, 0.68, 0.3, WOOD)
	_axle(c, -0.7, 0.42, 0.7, 0.08, "wood", WOOD_D, "iron", IRON, 6)
	_axle(c, 0.9, 0.52, 0.7, 0.08, "wood", WOOD_D, "iron", IRON, 6)
	# Canvas over hoops: a half barrel of cloth (tinted per instance).
	var segs := 7 if c.lod == 0 else 4
	var r := 0.66
	var y0 := 0.98
	var z0 := -0.95
	var z1 := 1.4
	for i in segs:
		var a0 := PI * float(i) / float(segs)
		var a1 := PI * float(i + 1) / float(segs)
		var p0 := Vector2(cos(a0) * r, y0 + sin(a0) * r * 1.05)
		var p1 := Vector2(cos(a1) * r, y0 + sin(a1) * r * 1.05)
		b.quad_uv("canvas", Vector3(p0.x, p0.y, z0), Vector3(p1.x, p1.y, z0), Vector3(p1.x, p1.y, z1), Vector3(p0.x, p0.y, z1),
				Vector2(0, 0), Vector2(0.4, 0), Vector2(0.4, 2.0), Vector2(0, 2.0), Color(1, 1, 1), Vector3(cos((a0 + a1) * 0.5), sin((a0 + a1) * 0.5), 0))
		# Inner face (darker), seen from the open ends.
		b.quad_uv("canvas", Vector3(p0.x, p0.y, z1), Vector3(p1.x, p1.y, z1), Vector3(p1.x, p1.y, z0), Vector3(p0.x, p0.y, z0),
				Vector2(0, 0), Vector2(0.4, 0), Vector2(0.4, 2.0), Vector2(0, 2.0), Color(0.45, 0.45, 0.45), -Vector3(cos((a0 + a1) * 0.5), sin((a0 + a1) * 0.5), 0))
	b.box("wood", Vector3(-0.6, 0.7, -1.38), Vector3(0.6, 0.86, -1.0), WOOD_D)
	_sitter(c, Vector3(-0.15, 0.86, -1.18))
	if c.lod == 0:
		_hanging_lantern(c, Vector3(0.62, 1.3, -0.98))
		_load(c, 0, -0.5, 0.5, 0.9, 1.4, 0.76)


# --- early modern --------------------------------------------------------------------------

static func _carriage(c: Ctx) -> void:
	var b := c.b
	_horse(c, Vector3(0, 0, -2.2), _coat(c))
	_shafts(c, -0.9, -2.45, 0.38, 0.75, 1.0)
	_axle(c, -0.65, 0.36, 0.6, 0.06, "paint", Color(1, 1, 1), "iron", IRON, 6)
	_axle(c, 0.85, 0.5, 0.64, 0.06, "paint", Color(1, 1, 1), "iron", IRON, 7)
	# Boat-shaped body.
	_prism(c, "paint", [Vector2(-0.95, 0.75), Vector2(-0.8, 1.05), Vector2(1.15, 1.2), Vector2(1.2, 0.85), Vector2(0.9, 0.62), Vector2(-0.3, 0.62)], -0.5, 0.5, Color(1, 1, 1))
	b.box("trim", Vector3(-0.51, 1.0, -0.6), Vector3(0.51, 1.04, 1.1), Color(0.75, 0.6, 0.25))
	# Seats and the folding hood.
	b.box("cloth", Vector3(-0.45, 1.05, 0.45), Vector3(0.45, 1.15, 1.1), Color(0.3, 0.12, 0.1))
	if c.variant == 0:
		# Quarter arc from the back of the seat up and forward.
		for i in 4:
			var a0 := PI * 0.5 * float(i) / 4.0
			var a1 := PI * 0.5 * float(i + 1) / 4.0
			var q0 := Vector2(1.12 - (1.0 - cos(a0)) * 0.55, 1.15 + sin(a0) * 0.62)
			var q1 := Vector2(1.12 - (1.0 - cos(a1)) * 0.55, 1.15 + sin(a1) * 0.62)
			b.quad_uv("cloth", Vector3(-0.48, q0.y, q0.x), Vector3(0.48, q0.y, q0.x), Vector3(0.48, q1.y, q1.x), Vector3(-0.48, q1.y, q1.x),
					Vector2.ZERO, Vector2(1, 0), Vector2(1, 0.3), Vector2(0, 0.3), Color(0.12, 0.1, 0.09), Vector3(0, sin(a0) + 0.2, cos(a0)).normalized())
	_sitter(c, Vector3(0.0, 1.18, 0.8), true)
	b.box("wood", Vector3(-0.42, 1.05, -0.95), Vector3(0.42, 1.25, -0.62), Color(0.15, 0.12, 0.1))
	_sitter(c, Vector3(-0.1, 1.25, -0.75), true)
	if c.lod == 0:
		for s in [-1.0, 1.0]:
			b.box("lantern", Vector3(s * 0.47 - 0.05, 1.3, -0.98), Vector3(s * 0.47 + 0.05, 1.44, -0.9), Color(1, 0.85, 0.6))


static func _coach(c: Ctx) -> void:
	var b := c.b
	for s in [-1.0, 1.0]:
		_horse(c, Vector3(s * 0.34, 0, -2.75), _coat(c))
	b.beam("wood", Vector3(0, 0.66, -1.3), Vector3(0, 0.92, -3.25), 0.07, WOOD_D)
	_axle(c, -0.85, 0.42, 0.68, 0.07, "paint", Color(1, 1, 1), "iron", IRON, 6)
	_axle(c, 1.0, 0.56, 0.68, 0.07, "paint", Color(1, 1, 1), "iron", IRON, 7)
	# Enclosed body slung between the axles.
	_prism(c, "paint", [Vector2(-0.75, 0.82), Vector2(-0.85, 1.6), Vector2(-0.7, 2.0), Vector2(0.95, 2.0), Vector2(1.1, 1.6), Vector2(1.0, 0.82), Vector2(0.75, 0.7), Vector2(-0.5, 0.7)], -0.58, 0.58, Color(1, 1, 1))
	_side_windows(c, "window", -0.55, 0.8, 1.38, 1.8, 0.58, 2, 0.12)
	b.box("trim", Vector3(-0.6, 1.25, -0.84), Vector3(0.6, 1.3, 1.08), Color(0.75, 0.6, 0.25))
	b.box("trim", Vector3(-0.62, 2.0, -0.72), Vector3(0.62, 2.06, 0.97), Color(0.1, 0.09, 0.08))
	if c.lod == 0:
		_load(c, 3, -0.5, 0.5, -0.4, 0.75, 2.06)
	# Driver's box at the front.
	b.box("wood", Vector3(-0.5, 1.45, -1.45), Vector3(0.5, 1.6, -0.85), Color(0.12, 0.1, 0.09))
	b.box("paint", Vector3(-0.5, 0.9, -1.5), Vector3(0.5, 1.45, -1.35), Color(0.85, 0.85, 0.85))
	_sitter(c, Vector3(0.0, 1.6, -1.15), true)
	for s in [-1.0, 1.0]:
		b.box("lantern", Vector3(s * 0.55 - 0.06, 1.55, -1.5), Vector3(s * 0.55 + 0.06, 1.72, -1.4), Color(1, 0.85, 0.6))
		if c.lod == 0:
			b.box("iron", Vector3(s * 0.55 - 0.07, 1.72, -1.51), Vector3(s * 0.55 + 0.07, 1.76, -1.39), IRON)


# --- industrial ----------------------------------------------------------------------------

static func _dray(c: Ctx) -> void:
	var b := c.b
	for s in [-1.0, 1.0]:
		_horse(c, Vector3(s * 0.36, 0, -2.55), _coat(c), true)
	b.beam("wood", Vector3(0, 0.55, -1.25), Vector3(0, 0.95, -3.1), 0.07, WOOD_D)
	_axle(c, -0.85, 0.36, 0.66, 0.08, "paint", Color(1, 1, 1), "iron", IRON, 6)
	_axle(c, 1.05, 0.44, 0.66, 0.08, "paint", Color(1, 1, 1), "iron", IRON, 6)
	b.box("paint", Vector3(-0.68, 0.55, -1.35), Vector3(0.68, 0.68, 1.5), Color(1, 1, 1))
	b.box("trim", Vector3(-0.69, 0.68, -1.35), Vector3(0.69, 0.76, 1.5), Color(0.8, 0.65, 0.3))
	_load(c, 0 if c.variant == 0 else 3, -0.6, 0.6, -0.6, 1.45, 0.76)
	b.box("wood", Vector3(-0.6, 0.76, -1.35), Vector3(0.6, 1.2, -0.95), Color(0.2, 0.15, 0.1))
	_sitter(c, Vector3(-0.15, 1.2, -1.15))
	if c.lod == 0:
		for s in [-1.0, 1.0]:
			b.box("lantern", Vector3(s * 0.62 - 0.05, 1.1, -1.4), Vector3(s * 0.62 + 0.05, 1.24, -1.32), Color(1, 0.85, 0.6))


static func _steam_loco(c: Ctx) -> void:
	var b := c.b
	var blk := Color(1, 1, 1)
	# Frame and buffer beam.
	b.box("iron", Vector3(-0.55, 0.45, -3.0), Vector3(0.55, 0.65, 2.6), IRON)
	b.box("trim", Vector3(-0.8, 0.5, -3.15), Vector3(0.8, 0.8, -3.0), Color(0.62, 0.1, 0.08))
	for s in [-1.0, 1.0]:
		b.cylinder("iron", Vector3(s * 0.55, 0.66, -3.15), 0.08, 0.08, 0.01, 6, IRON)
		var saved := b.xform
		b.xform = saved * Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(s * 0.55, 0.65, -3.15))
		b.cylinder("metal", Vector3.ZERO, 0.07, 0.1, 0.2, 8, Color(0.7, 0.7, 0.7))
		b.xform = saved
	# Boiler along Z.
	var saved2 := b.xform
	b.xform = saved2 * Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0, 1.35, 1.0))
	b.cylinder("paint", Vector3.ZERO, 0.62, 0.62, 3.6, c.segs(16), blk)
	b.cylinder("iron", Vector3(0, 3.6, 0), 0.66, 0.66, 0.45, c.segs(16), IRON)
	if c.lod == 0:
		for k in 3:
			b.cylinder("trim", Vector3(0, 0.6 + float(k) * 1.0, 0), 0.635, 0.635, 0.05, 16, Color(0.8, 0.62, 0.25), false)
	b.xform = saved2
	# Chimney, dome and safety valve.
	b.cylinder("iron", Vector3(0, 1.85, -2.7), 0.16, 0.2, 0.62, c.segs(10), IRON)
	b.cylinder("iron", Vector3(0, 2.42, -2.7), 0.23, 0.2, 0.1, c.segs(10), IRON)
	b.cylinder("trim", Vector3(0, 1.85, -1.0), 0.24, 0.17, 0.38, c.segs(10), Color(0.8, 0.62, 0.25))
	# Cab at the back.
	b.box("paint", Vector3(-0.8, 0.65, 1.0), Vector3(0.8, 2.3, 2.6), blk)
	b.box("iron", Vector3(-0.88, 2.3, 0.9), Vector3(0.88, 2.4, 2.7), IRON)
	_side_windows(c, "glass", 1.15, 1.6, 1.75, 2.1, 0.8, 1)
	_end_window(c, "glass", 0.99, 1.85, 2.15, 0.55, -1.0)
	# Driving wheels and the leading truck.
	for z in [-0.1, 0.8, 1.7]:
		_axle(c, z, 0.56, 0.62, 0.1, "trim", Color(0.55, 0.08, 0.06), "iron", IRON, 8)
	_axle(c, -2.3, 0.32, 0.6, 0.08, "trim", Color(0.55, 0.08, 0.06), "iron", IRON, 6)
	if c.lod == 0:
		for s in [-1.0, 1.0]:
			b.beam("metal", Vector3(s * 0.74, 0.5, -0.1), Vector3(s * 0.74, 0.5, 1.7), 0.06, Color(0.7, 0.7, 0.72))
			b.box("iron", Vector3(s * 0.62 - 0.12, 0.55, -2.4), Vector3(s * 0.62 + 0.12, 0.95, -1.6), IRON)
	_lamp(c, "lamp_f", Vector3(0, 2.1, -3.0), 0.11, 0.1, -1.0)
	b.box("iron", Vector3(-0.13, 1.98, -2.98), Vector3(0.13, 2.22, -2.85), IRON)


static func _tender(c: Ctx) -> void:
	var b := c.b
	b.box("iron", Vector3(-0.55, 0.45, -1.8), Vector3(0.55, 0.62, 1.8), IRON)
	b.box("paint", Vector3(-0.8, 0.62, -1.7), Vector3(0.8, 1.75, 1.7), Color(1, 1, 1))
	b.blob("iron", Vector3(0, 1.75, -0.4), Vector3(0.7, 0.28, 1.0), Color(0.08, 0.08, 0.09), c.rng, 0.2, 1 if c.lod == 0 else 0)
	for z in [-1.1, -0.3, 0.5, 1.3]:
		_axle(c, z, 0.36, 0.62, 0.08, "trim", Color(0.55, 0.08, 0.06), "iron", IRON, 0)
	_lamp(c, "lamp_r", Vector3(0.5, 1.4, 1.71), 0.06, 0.06, 1.0)


static func _bogies(c: Ctx, z0: float, z1: float, r: float) -> void:
	for z in [z0, z1]:
		for dz in [-0.45, 0.45]:
			_axle(c, z + dz, r, 0.62, 0.08, "iron", IRON, "metal", Color(0.6, 0.6, 0.6), 0)
		c.b.box("iron", Vector3(-0.7, r - 0.05, z - 0.75), Vector3(0.7, r + 0.2, z + 0.75), IRON)


static func _rail_coach(c: Ctx) -> void:
	var b := c.b
	_bogies(c, -2.3, 2.3, 0.36)
	b.box("paint", Vector3(-0.88, 0.62, -3.3), Vector3(0.88, 2.0, 3.3), Color(1, 1, 1))
	b.box("trim", Vector3(-0.89, 0.62, -3.3), Vector3(0.89, 0.8, 3.3), Color(0.2, 0.12, 0.08))
	_side_windows(c, "window", -3.0, 3.0, 1.3, 1.8, 0.88, 7)
	# Arched roof as a low prism.
	_prism(c, "trim", [Vector2(-3.35, 2.0), Vector2(-3.35, 2.12), Vector2(-2.9, 2.3), Vector2(2.9, 2.3), Vector2(3.35, 2.12), Vector2(3.35, 2.0)], -0.92, 0.92, Color(0.35, 0.35, 0.36))
	for s in [-1.0, 1.0]:
		b.box("iron", Vector3(-0.3, 0.9, s * 3.3), Vector3(0.3, 1.5, s * 3.3 + s * 0.15), IRON)


static func _goods_wagon(c: Ctx) -> void:
	var b := c.b
	b.box("iron", Vector3(-0.55, 0.45, -2.3), Vector3(0.55, 0.62, 2.3), IRON)
	for z in [-1.5, 1.5]:
		_axle(c, z, 0.36, 0.62, 0.08, "iron", IRON, "metal", Color(0.6, 0.6, 0.6), 0)
	if c.variant == 0:
		# Open wagon with coal.
		b.box("paint", Vector3(-0.82, 0.62, -2.4), Vector3(0.82, 1.45, 2.4), Color(1, 1, 1))
		b.blob("iron", Vector3(0, 1.42, 0), Vector3(0.75, 0.2, 2.2), Color(0.07, 0.07, 0.08), c.rng, 0.25, 1 if c.lod == 0 else 0)
	else:
		# Box van with a curved roof.
		b.box("paint", Vector3(-0.85, 0.62, -2.4), Vector3(0.85, 2.0, 2.4), Color(1, 1, 1))
		_prism(c, "trim", [Vector2(-2.45, 2.0), Vector2(-2.45, 2.1), Vector2(-2.0, 2.22), Vector2(2.0, 2.22), Vector2(2.45, 2.1), Vector2(2.45, 2.0)], -0.88, 0.88, Color(0.6, 0.6, 0.58))
		if c.lod == 0:
			for s in [-1.0, 1.0]:
				b.box("iron", Vector3(s * 0.86 - 0.02, 0.8, -0.7), Vector3(s * 0.86 + 0.02, 1.9, 0.7), IRON)


# --- electric ----------------------------------------------------------------------------

static func _bicycle(c: Ctx) -> void:
	var b := c.b
	var fr := Color(1, 1, 1)
	for z in [-0.52, 0.52]:
		var saved := b.xform
		b.xform = saved * Transform3D(Basis(Vector3(0, 0, 1), -PI * 0.5), Vector3(-0.02, 0.33, z))
		b.cylinder("rubber", Vector3.ZERO, 0.33, 0.33, 0.04, c.segs(14), Color(0.05, 0.05, 0.05))
		b.xform = saved
		if c.lod == 0:
			for k in 3:
				var a := PI * float(k) / 3.0
				var d := Vector3(0, sin(a), cos(a)) * 0.29
				b.beam("metal", Vector3(0.025, 0.33, z) - d, Vector3(0.025, 0.33, z) + d, 0.012, Color(0.75, 0.75, 0.75))
	b.beam("paint", Vector3(0, 0.33, 0.52), Vector3(0, 0.75, 0.05), 0.04, fr)
	b.beam("paint", Vector3(0, 0.75, 0.05), Vector3(0, 0.82, -0.38), 0.04, fr)
	b.beam("paint", Vector3(0, 0.33, -0.52), Vector3(0, 0.95, -0.4), 0.035, fr)
	b.beam("paint", Vector3(0, 0.33, 0.0), Vector3(0, 0.82, -0.38), 0.04, fr)
	b.beam("paint", Vector3(0, 0.33, 0.0), Vector3(0, 0.33, 0.52), 0.03, fr)
	b.beam("metal", Vector3(-0.25, 0.97, -0.4), Vector3(0.25, 0.97, -0.4), 0.025, Color(0.7, 0.7, 0.7))
	b.box("iron", Vector3(-0.07, 0.8, 0.0), Vector3(0.07, 0.85, 0.18), IRON)
	_lamp(c, "lamp_f", Vector3(0, 0.82, -0.47), 0.04, 0.04, -1.0)
	_lamp(c, "lamp_r", Vector3(0, 0.62, 0.62), 0.03, 0.03, 1.0)
	# Rider, legs swinging as if pedalling.
	var skin: Color = SKIN[c.rng.randi_range(0, SKIN.size() - 1)]
	var hip := 0.86
	for s in [-1.0, 1.0]:
		var key := ("leg_a@%.2f" if s < 0.0 else "leg_b@%.2f") % hip
		b.box(key, Vector3(s * 0.09 - 0.05, 0.25, -0.02), Vector3(s * 0.09 + 0.05, hip, 0.1), Color(0.22, 0.22, 0.26))
	var torso := Transform3D(Basis(Vector3.RIGHT, -0.45), Vector3(0, hip + 0.02, 0.08))
	var saved2 := b.xform
	b.xform = saved2 * torso
	b.box("tint", Vector3(-0.17, 0, -0.1), Vector3(0.17, 0.52, 0.11), Color(1, 1, 1))
	b.xform = saved2
	b.blob("skin", Vector3(0, hip + 0.62, -0.18), Vector3(0.1, 0.12, 0.1), skin)
	if c.lod == 0:
		for s in [-1.0, 1.0]:
			b.beam("tint", Vector3(s * 0.19, hip + 0.42, -0.08), Vector3(s * 0.22, 0.98, -0.38), 0.07, Color(0.9, 0.9, 0.9))
		if c.variant == 1:
			b.cylinder("cloth", Vector3(0, hip + 0.71, -0.18), 0.14, 0.1, 0.08, 8, Color(0.25, 0.22, 0.2))


static func _spoked_axles(c: Ctx, zs: Array, r: float, hw: float) -> void:
	for z: float in zs:
		_axle(c, z, r, hw, 0.09, "rubber", Color(0.06, 0.06, 0.06), "wood", Color(0.75, 0.66, 0.5), 6)


static func _early_car(c: Ctx) -> void:
	var b := c.b
	var p := Color(1, 1, 1)
	_spoked_axles(c, [-1.0, 1.0], 0.36, 0.6)
	# Chassis, running boards and mudguards.
	b.box("iron", Vector3(-0.42, 0.32, -1.55), Vector3(0.42, 0.42, 1.45), IRON)
	for s in [-1.0, 1.0]:
		b.box("iron", Vector3(s * 0.48 - 0.1, 0.36, -0.65), Vector3(s * 0.48 + 0.1, 0.4, 0.62), IRON)
		for z in [-1.0, 1.0]:
			_prism(c, "paint", [Vector2(z - 0.4, 0.62), Vector2(z - 0.2, 0.78), Vector2(z + 0.2, 0.78), Vector2(z + 0.4, 0.62), Vector2(z + 0.35, 0.58), Vector2(z - 0.35, 0.58)], s * 0.6 - 0.13, s * 0.6 + 0.13, p)
	# Bonnet with a brass radiator.
	b.box("paint", Vector3(-0.36, 0.45, -1.55), Vector3(0.36, 0.95, -0.7), p)
	b.box("trim", Vector3(-0.38, 0.42, -1.62), Vector3(0.38, 1.0, -1.55), Color(0.82, 0.66, 0.3))
	if c.lod == 0:
		b.box("iron", Vector3(-0.3, 0.5, -1.63), Vector3(0.3, 0.92, -1.62), Color(0.1, 0.1, 0.1))
	# Body tub.
	b.box("paint", Vector3(-0.52, 0.45, -0.7), Vector3(0.52, 1.1, 1.45), p)
	b.box("cloth", Vector3(-0.48, 1.0, 0.65), Vector3(0.48, 1.3, 1.4), Color(0.2, 0.12, 0.08))
	b.box("cloth", Vector3(-0.48, 1.0, -0.35), Vector3(0.48, 1.25, 0.1), Color(0.2, 0.12, 0.08))
	_end_window(c, "glass", -0.72, 1.1, 1.55, 0.48, -1.0, 0.04)
	if c.variant == 0:
		# Tourer: canvas hood on posts.
		b.box("cloth", Vector3(-0.54, 1.85, -0.7), Vector3(0.54, 1.9, 1.3), Color(0.1, 0.09, 0.08))
		for z in [-0.68, 1.28]:
			for s in [-1.0, 1.0]:
				b.beam("iron", Vector3(s * 0.5, 1.1, z), Vector3(s * 0.5, 1.86, z), 0.03, IRON)
	else:
		# Closed saloon.
		b.box("paint", Vector3(-0.53, 1.1, -0.1), Vector3(0.53, 1.85, 1.45), p)
		_side_windows(c, "glass", 0.0, 1.35, 1.25, 1.72, 0.53, 2, 0.1)
		b.box("iron", Vector3(-0.55, 1.85, -0.72), Vector3(0.55, 1.92, 1.47), IRON)
		for s in [-1.0, 1.0]:
			b.beam("iron", Vector3(s * 0.5, 1.1, -0.7), Vector3(s * 0.5, 1.86, -0.7), 0.03, IRON)
	_sitter(c, Vector3(-0.22, 1.0, -0.15))
	if c.lod == 0:
		b.cylinder("iron", Vector3(-0.22, 1.12, -0.55), 0.14, 0.14, 0.03, 10, IRON)
		b.box("trim", Vector3(-0.2, 0.92, 1.45), Vector3(0.2, 1.22, 1.5), Color(0.15, 0.15, 0.15))
	for s in [-1.0, 1.0]:
		b.cylinder("trim", Vector3(s * 0.44, 0.88, -1.6), 0.09, 0.09, 0.0, 8, Color(0.82, 0.66, 0.3))
		var saved := b.xform
		b.xform = saved * Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(s * 0.44, 0.88, -1.5))
		b.cylinder("trim", Vector3.ZERO, 0.085, 0.085, 0.14, 8, Color(0.82, 0.66, 0.3))
		b.xform = saved
		_lamp(c, "lamp_f", Vector3(s * 0.44, 0.88, -1.645), 0.065, 0.065, -1.0)
		_lamp(c, "lamp_r", Vector3(s * 0.4, 0.7, 1.46), 0.04, 0.04, 1.0)


static func _early_lorry(c: Ctx) -> void:
	var b := c.b
	var p := Color(1, 1, 1)
	_spoked_axles(c, [-1.35, 1.25], 0.4, 0.64)
	b.box("iron", Vector3(-0.45, 0.38, -2.1), Vector3(0.45, 0.5, 2.3), IRON)
	b.box("paint", Vector3(-0.38, 0.5, -2.1), Vector3(0.38, 1.05, -1.2), p)
	b.box("trim", Vector3(-0.4, 0.46, -2.17), Vector3(0.4, 1.1, -2.1), Color(0.25, 0.25, 0.26))
	b.box("paint", Vector3(-0.6, 0.5, -1.2), Vector3(0.6, 1.1, -0.3), p)
	b.box("paint", Vector3(-0.62, 2.0, -1.3), Vector3(0.62, 2.07, -0.2), p)
	for z in [-1.2, -0.32]:
		for s in [-1.0, 1.0]:
			b.beam("iron", Vector3(s * 0.57, 1.1, z), Vector3(s * 0.57, 2.0, z), 0.04, IRON)
	_end_window(c, "glass", -1.19, 1.15, 1.75, 0.52, -1.0)
	_sitter(c, Vector3(-0.22, 1.05, -0.65))
	# Flat bed with sides and a load.
	_cart_bed(c, -0.25, 2.35, 0.7, 0.55, 0.38, WOOD)
	_load(c, 1 if c.variant == 0 else 3, -0.6, 0.6, -0.15, 2.25, 0.63)
	for s in [-1.0, 1.0]:
		_lamp(c, "lamp_f", Vector3(s * 0.32, 0.95, -2.18), 0.07, 0.07, -1.0)
		_lamp(c, "lamp_r", Vector3(s * 0.55, 0.62, 2.36), 0.04, 0.04, 1.0)


static func _tram(c: Ctx) -> void:
	var b := c.b
	var cream := Color(0.92, 0.86, 0.7)
	_bogies(c, -1.9, 1.9, 0.3)
	# Lower panels in the livery colour, cream window band, clerestory roof.
	_body(c, "paint", -3.6, 3.6, 0.5, 1.25, 0.9, 0.0, Color(1, 1, 1))
	_body(c, "trim", -3.6, 3.6, 1.25, 2.25, 0.88, 0.0, cream)
	_side_windows(c, "window", -3.2, 3.2, 1.38, 2.08, 0.88, 7)
	for d in [-1.0, 1.0]:
		_end_window(c, "window", d * 3.6 + d * 0.005, 1.38, 2.08, 0.6, d)
	_prism(c, "paint", [Vector2(-3.75, 2.25), Vector2(-3.6, 2.42), Vector2(3.6, 2.42), Vector2(3.75, 2.25)], -0.95, 0.95, Color(1, 1, 1))
	b.box("trim", Vector3(-0.42, 2.42, -2.6), Vector3(0.42, 2.62, 2.6), cream.darkened(0.1))
	if c.lod == 0:
		b.box("window", Vector3(-0.43, 2.45, -2.4), Vector3(0.43, 2.58, 2.4), Color(1, 1, 1))
		# Trolley pole to the overhead wire.
		b.beam("iron", Vector3(0, 2.65, 0.8), Vector3(0, 4.1, -1.9), 0.05, IRON)
		b.box("iron", Vector3(-0.2, 2.62, 0.6), Vector3(0.2, 2.75, 1.0), IRON)
		# Destination boxes.
		for d in [-1.0, 1.0]:
			b.box("lantern", Vector3(-0.3, 2.28, d * 3.62 - 0.03), Vector3(0.3, 2.4, d * 3.62 + 0.03), Color(1, 0.9, 0.7))
	for d in [-1.0, 1.0]:
		_lamp(c, "lamp_f" if d < 0.0 else "lamp_r", Vector3(0, 0.95, d * 3.61), 0.1, 0.1, d)


# --- modern --------------------------------------------------------------------------------

static func _rubber_axles(c: Ctx, zs: Array, r: float, hw: float, w := 0.2) -> void:
	for z: float in zs:
		_axle(c, z, r, hw, w, "rubber", Color(0.05, 0.05, 0.05), "metal", Color(0.65, 0.66, 0.68), 0)


static func _car(c: Ctx) -> void:
	var b := c.b
	var p := Color(1, 1, 1)
	var hw := 0.72
	var shapes := [
		# sedan: body profile, cabin profile, wheel z
		{"body": [Vector2(-1.95, 0.3), Vector2(-1.97, 0.6), Vector2(-1.25, 0.78), Vector2(1.3, 0.82), Vector2(1.95, 0.7), Vector2(1.97, 0.32), Vector2(1.8, 0.2), Vector2(-1.8, 0.2)],
			"cabin": [Vector2(-0.95, 0.78), Vector2(-0.3, 1.3), Vector2(0.85, 1.3), Vector2(1.35, 0.82)], "wheels": [-1.25, 1.25]},
		# hatchback
		{"body": [Vector2(-1.65, 0.3), Vector2(-1.67, 0.6), Vector2(-1.0, 0.8), Vector2(1.55, 0.85), Vector2(1.67, 0.6), Vector2(1.65, 0.3), Vector2(1.5, 0.2), Vector2(-1.5, 0.2)],
			"cabin": [Vector2(-0.75, 0.8), Vector2(-0.15, 1.35), Vector2(1.35, 1.35), Vector2(1.6, 0.85)], "wheels": [-1.05, 1.1]},
		# SUV
		{"body": [Vector2(-1.95, 0.38), Vector2(-1.97, 0.82), Vector2(-1.3, 1.0), Vector2(1.95, 1.02), Vector2(1.97, 0.4), Vector2(1.8, 0.28), Vector2(-1.8, 0.28)],
			"cabin": [Vector2(-0.95, 1.0), Vector2(-0.4, 1.6), Vector2(1.85, 1.6), Vector2(1.95, 1.02)], "wheels": [-1.25, 1.25]},
	]
	var s: Dictionary = shapes[c.variant % shapes.size()]
	var r := 0.36 if c.variant == 2 else 0.31
	_rubber_axles(c, s["wheels"], r, hw - 0.1)
	_prism(c, "paint", s["body"], -hw, hw, p)
	var cab: Array = s["cabin"]
	_prism(c, "glass", cab, -hw + 0.06, hw - 0.06, Color(1, 1, 1))
	# Roof slab and pillars over the glass.
	var r0: Vector2 = cab[1]
	var r1: Vector2 = cab[2]
	b.box("paint", Vector3(-hw + 0.05, r0.y - 0.01, r0.x + 0.03), Vector3(hw - 0.05, r0.y + 0.05, r1.x - 0.02), p)
	if c.lod == 0:
		var mid := (r0.x + r1.x) * 0.5 + 0.1
		for sx in [-1.0, 1.0]:
			b.box("paint", Vector3(sx * (hw - 0.06) - 0.025, (cab[0] as Vector2).y, mid - 0.06), Vector3(sx * (hw - 0.06) + 0.025, r0.y, mid + 0.06), p)
		# Bumpers and a grille.
		var body: Array = s["body"]
		var zf: float = (body[1] as Vector2).x
		var zb: float = (body[5] as Vector2).x if c.variant != 2 else (body[4] as Vector2).x
		b.box("iron", Vector3(-hw + 0.02, 0.24, zf - 0.04), Vector3(hw - 0.02, 0.4, zf + 0.12), Color(0.12, 0.12, 0.13))
		b.box("iron", Vector3(-hw + 0.02, 0.24, zb - 0.12), Vector3(hw - 0.02, 0.4, zb + 0.04), Color(0.12, 0.12, 0.13))
		for sx in [-1.0, 1.0]:
			b.box("iron", Vector3(sx * hw - 0.05, (cab[0] as Vector2).y - 0.02, (cab[0] as Vector2).x + 0.15), Vector3(sx * hw + 0.05 * sx, (cab[0] as Vector2).y + 0.1, (cab[0] as Vector2).x + 0.28), Color(0.1, 0.1, 0.1))
	var body2: Array = s["body"]
	var front: float = (body2[1] as Vector2).x - 0.005
	var back: float = (body2[5] as Vector2).x + 0.005 if c.variant != 2 else (body2[4] as Vector2).x + 0.005
	var ly := 0.58 if c.variant != 2 else 0.8
	for sx in [-1.0, 1.0]:
		_lamp(c, "lamp_f", Vector3(sx * (hw - 0.2), ly, front), 0.13, 0.05, -1.0)
		_lamp(c, "lamp_r", Vector3(sx * (hw - 0.14), ly + 0.04, back), 0.1, 0.05, 1.0)


static func _van(c: Ctx) -> void:
	var b := c.b
	var hw := 0.78
	_rubber_axles(c, [-1.35, 1.45], 0.33, hw - 0.1)
	_prism(c, "trim", [Vector2(-2.1, 0.3), Vector2(-2.12, 0.75), Vector2(-1.6, 1.05), Vector2(-1.05, 1.9), Vector2(2.1, 1.92), Vector2(2.12, 0.3), Vector2(1.9, 0.22), Vector2(-1.9, 0.22)], -hw, hw, Color(0.94, 0.94, 0.92))
	_end_window(c, "glass", -1.55, 1.06, 1.85, hw - 0.08, -1.0, 0.5)
	_side_windows(c, "glass", -1.5, -0.75, 1.15, 1.75, hw, 1)
	b.box("paint", Vector3(-hw - 0.01, 0.9, -0.5), Vector3(hw + 0.01, 1.25, 2.0), Color(1, 1, 1))
	if c.lod == 0:
		b.box("iron", Vector3(-hw + 0.02, 0.24, -2.2), Vector3(hw - 0.02, 0.42, -2.05), Color(0.12, 0.12, 0.13))
		b.box("iron", Vector3(-hw + 0.02, 0.24, 2.05), Vector3(hw - 0.02, 0.42, 2.2), Color(0.12, 0.12, 0.13))
	for sx in [-1.0, 1.0]:
		_lamp(c, "lamp_f", Vector3(sx * (hw - 0.2), 0.68, -2.125), 0.13, 0.06, -1.0)
		_lamp(c, "lamp_r", Vector3(sx * (hw - 0.1), 0.75, 2.125), 0.07, 0.12, 1.0)


static func _bus(c: Ctx) -> void:
	var b := c.b
	var hw := 0.95
	var p := Color(1, 1, 1)
	_rubber_axles(c, [-2.6, 2.4], 0.4, hw - 0.12, 0.24)
	_body(c, "paint", -4.1, 4.1, 0.3, 2.75, hw, 0.18, p)
	b.box("trim", Vector3(-hw - 0.012, 0.3, -4.12), Vector3(hw + 0.012, 0.6, 4.12), Color(0.15, 0.15, 0.16))
	_side_windows(c, "window", -3.4, 3.8, 1.25, 2.35, hw, 7, 0.1)
	_end_window(c, "window", -4.105, 0.95, 2.45, hw - 0.1, -1.0)
	_end_window(c, "window", 4.105, 1.45, 2.35, hw - 0.2, 1.0)
	# Door glass on the right side, destination sign.
	b.quad_uv("window", Vector3(hw + 0.009, 2.3, -3.95), Vector3(hw + 0.009, 2.3, -3.45), Vector3(hw + 0.009, 0.55, -3.45), Vector3(hw + 0.009, 0.55, -3.95),
			Vector2.ZERO, Vector2(1, 0), Vector2(1, 1), Vector2(0, 1), Color(1, 1, 1), Vector3(1, 0, 0))
	b.box("lantern", Vector3(-0.6, 2.5, -4.13), Vector3(0.6, 2.66, -4.1), Color(1, 0.75, 0.3))
	if c.lod == 0:
		b.box("trim", Vector3(-0.7, 2.75, -1.5), Vector3(0.7, 2.95, 1.2), Color(0.8, 0.8, 0.8))
		for sx in [-1.0, 1.0]:
			b.box("iron", Vector3(sx * (hw + 0.02), 2.0, -4.0), Vector3(sx * (hw + 0.16), 2.25, -3.9), Color(0.1, 0.1, 0.1))
	for sx in [-1.0, 1.0]:
		_lamp(c, "lamp_f", Vector3(sx * (hw - 0.22), 0.72, -4.112), 0.14, 0.07, -1.0)
		_lamp(c, "lamp_r", Vector3(sx * (hw - 0.12), 0.9, 4.112), 0.08, 0.16, 1.0)


static func _lorry(c: Ctx) -> void:
	var b := c.b
	var hw := 0.92
	var p := Color(1, 1, 1)
	_rubber_axles(c, [-2.5, 1.6, 2.45], 0.42, hw - 0.14, 0.26)
	b.box("iron", Vector3(-0.5, 0.45, -3.4), Vector3(0.5, 0.62, 3.4), IRON)
	# Cab.
	_prism(c, "paint", [Vector2(-3.45, 0.45), Vector2(-3.48, 1.5), Vector2(-3.3, 2.5), Vector2(-2.0, 2.55), Vector2(-2.0, 0.45)], -hw, hw, p)
	_end_window(c, "glass", -3.46, 1.6, 2.35, hw - 0.1, -1.0, 0.14)
	_side_windows(c, "glass", -3.2, -2.5, 1.6, 2.3, hw, 1)
	if c.lod == 0:
		b.box("iron", Vector3(-hw, 0.4, -3.55), Vector3(hw, 0.65, -3.45), Color(0.12, 0.12, 0.13))
		b.box("iron", Vector3(-0.5, 0.75, -3.5), Vector3(0.5, 1.3, -3.47), Color(0.1, 0.1, 0.11))
	# Box body (tinted) or a flatbed with crates.
	if c.variant == 0:
		b.box("tint", Vector3(-hw - 0.02, 0.65, -1.9), Vector3(hw + 0.02, 3.0, 3.45), Color(1, 1, 1))
	else:
		_cart_bed(c, -1.9, 3.45, hw, 0.62, 0.4, Color(0.4, 0.4, 0.42))
		_load(c, 3, -0.8, 0.8, -1.8, 3.4, 0.72)
		_load(c, 3, -0.8, 0.8, -1.5, 3.1, 1.25)
	for sx in [-1.0, 1.0]:
		_lamp(c, "lamp_f", Vector3(sx * (hw - 0.22), 0.85, -3.485), 0.15, 0.08, -1.0)
		_lamp(c, "lamp_r", Vector3(sx * (hw - 0.1), 0.85, 3.455), 0.08, 0.1, 1.0)


static func _emu(c: Ctx, cab: bool) -> void:
	var b := c.b
	var hw := 0.95
	var white := Color(0.93, 0.93, 0.92)
	_bogies(c, -3.1, 3.1, 0.34)
	if cab:
		_prism(c, "trim", [Vector2(-4.6, 0.55), Vector2(-4.65, 1.2), Vector2(-3.7, 2.55), Vector2(4.4, 2.55), Vector2(4.4, 0.55)], -hw, hw, white)
		_end_window(c, "glass", -4.62, 1.3, 2.45, hw - 0.25, -1.0, 0.85)
		for sx in [-1.0, 1.0]:
			_lamp(c, "lamp_f", Vector3(sx * 0.55, 0.95, -4.66), 0.14, 0.06, -1.0)
	else:
		_body(c, "trim", -4.4, 4.4, 0.55, 2.55, hw, 0.15, white)
	b.box("paint", Vector3(-hw - 0.01, 0.75, -4.0 if cab else -4.4), Vector3(hw + 0.01, 1.0, 4.4), Color(1, 1, 1))
	_side_windows(c, "window", -3.4 if cab else -4.0, 4.0, 1.35, 2.15, hw, 8, 0.06)
	if c.lod == 0:
		b.box("iron", Vector3(-0.6, 2.55, -2.5), Vector3(0.6, 2.7, 2.5), Color(0.45, 0.45, 0.46))


static func _tram_modern(c: Ctx) -> void:
	var b := c.b
	var hw := 0.95
	var white := Color(0.94, 0.94, 0.93)
	_bogies(c, -2.6, 2.6, 0.28)
	_prism(c, "trim", [Vector2(-4.0, 0.35), Vector2(-4.1, 1.0), Vector2(-3.7, 2.55), Vector2(4.0, 2.55), Vector2(4.0, 0.35)], -hw, hw, white)
	_end_window(c, "glass", -4.07, 1.05, 2.45, hw - 0.15, -1.0, 0.38)
	b.box("paint", Vector3(-hw - 0.01, 0.35, -3.9), Vector3(hw + 0.01, 0.7, 4.0), Color(1, 1, 1))
	_side_windows(c, "window", -3.3, 3.8, 1.0, 2.3, hw, 5, 0.12)
	if c.lod == 0:
		b.box("iron", Vector3(-0.5, 2.55, -1.0), Vector3(0.5, 2.75, 1.0), Color(0.4, 0.4, 0.42))
		b.beam("iron", Vector3(0, 2.75, -0.3), Vector3(0, 3.6, 0.2), 0.04, IRON)
		b.beam("iron", Vector3(0, 3.6, 0.2), Vector3(0, 4.05, -0.3), 0.04, IRON)
		b.box("iron", Vector3(-0.45, 4.03, -0.35), Vector3(0.45, 4.07, -0.25), IRON)
	for sx in [-1.0, 1.0]:
		_lamp(c, "lamp_f", Vector3(sx * 0.6, 0.85, -4.08), 0.12, 0.05, -1.0)
	b.box("lantern", Vector3(-0.5, 2.3, -3.82), Vector3(0.5, 2.45, -3.75), Color(1, 0.75, 0.3))


static func _monorail(c: Ctx, cab: bool) -> void:
	var b := c.b
	var hw := 0.95
	var white := Color(0.95, 0.95, 0.95)
	# Body hugs the beam: a skirt down to the beam's sides.
	if cab:
		_prism(c, "trim", [Vector2(-3.6, 0.0), Vector2(-3.8, 0.9), Vector2(-3.2, 2.2), Vector2(3.6, 2.2), Vector2(3.6, 0.0)], -hw, hw, white)
		_end_window(c, "glass", -3.72, 1.0, 2.05, hw - 0.2, -1.0, 0.55)
		for sx in [-1.0, 1.0]:
			_lamp(c, "lamp_f", Vector3(sx * 0.5, 0.6, -3.78), 0.14, 0.05, -1.0)
	else:
		_body(c, "trim", -3.6, 3.6, 0.0, 2.2, hw, 0.25, white)
	b.box("paint", Vector3(-hw - 0.01, 0.2, -3.3 if cab else -3.6), Vector3(hw + 0.01, 0.45, 3.6), Color(1, 1, 1))
	_side_windows(c, "window", -2.9 if cab else -3.3, 3.3, 0.85, 1.9, hw, 6, 0.1)
	b.box("iron", Vector3(-0.42, -0.55, -3.3), Vector3(0.42, 0.0, 3.3), Color(0.3, 0.3, 0.32))


# --- previews ------------------------------------------------------------------------------

## Era showcase rows (screenshots): era -> kinds.
const LINEUP := [
	["hand_cart", "ox_cart", "horse_cart", "covered_wagon"],
	["carriage", "coach", "covered_wagon", "horse_cart"],
	["dray", "steam_loco", "tender", "rail_coach", "goods_wagon"],
	["bicycle", "early_car", "early_lorry", "tram"],
	["car", "van", "bus", "lorry", "tram_modern", "emu_cab", "monorail_cab"],
]
