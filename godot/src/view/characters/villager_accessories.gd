class_name VillagerAccessories
extends RefCounted
## Era accessories built in code, in the kit's format: every vertex carries a
## zone id and baked occlusion in UV2, so they use the shared villager
## material (villager.gdshader) and take their colours from the wearer's
## palette (hat, hat2, belt) - no extra materials.
##
## Hats are modelled on the kit's reference head (adult_m, Godot space) and
## bound to HeadAcc like the Blender-built hats, so HeadAcc's pose scale fits
## them to every body (kit and licensed). Bags are built per body variant from
## its measured torso and bound to the hips and chest.

const SKIN_ZONE := 0
const BELT := 7
const HAT := 10
const HAT2 := 11
const METAL := 12
const SOLE := 22
## Head centre of the reference body (HeadAcc rest, kit adult_m).
const HC := Vector3(0.0, 1.548, 0.006)
## Segments around for LOD 0 and 1.
const SEGS: Array[int] = [18, 10]


class Geo:
	var v := PackedVector3Array()
	var uv2 := PackedVector2Array()
	var bones := PackedInt32Array()
	var idx := PackedInt32Array()

	func add(p: Vector3, zone: int, ao: float = 1.0, bone: int = 0) -> int:
		v.append(p)
		uv2.append(Vector2(float(zone), ao))
		bones.append(bone)
		return v.size() - 1

	func tri(a: int, b: int, c: int) -> void:
		idx.append_array([a, b, c])

	func quad(a: int, b: int, c: int, d: int) -> void:
		tri(a, b, c)
		tri(a, c, d)

	func transform(t: Transform3D, from: int = 0) -> void:
		for i in range(from, v.size()):
			v[i] = t * v[i]

	## Skinned mesh with smooth normals (the shader lights both sides, so
	## the winding only has to be consistent within a piece).
	func mesh() -> ArrayMesh:
		var n := PackedVector3Array()
		n.resize(v.size())
		for t in range(0, idx.size(), 3):
			var a := v[idx[t]]
			var fn := -(v[idx[t + 1]] - a).cross(v[idx[t + 2]] - a)
			for k in 3:
				n[idx[t + k]] += fn
		var bw := PackedInt32Array()
		var ww := PackedFloat32Array()
		for i in v.size():
			n[i] = n[i].normalized() if n[i].length_squared() > 1e-12 else Vector3.UP
			bw.append_array([bones[i], 0, 0, 0])
			ww.append_array([1.0, 0.0, 0.0, 0.0])
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = v
		arr[Mesh.ARRAY_NORMAL] = n
		var uv := PackedVector2Array()
		uv.resize(v.size())
		uv.fill(Vector2(-1.0, -1.0))
		arr[Mesh.ARRAY_TEX_UV] = uv
		arr[Mesh.ARRAY_TEX_UV2] = uv2
		arr[Mesh.ARRAY_BONES] = bw
		arr[Mesh.ARRAY_WEIGHTS] = ww
		arr[Mesh.ARRAY_INDEX] = idx
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		return m


## Surface of revolution. rings: [[height, radius, zone(, ao)], ...] bottom to
## top; a band takes the zone of its lower ring. axis "y" (vertical through
## `c`) or "z" (front-back, for bonnets). `deform(ring, angle, p) -> p`
## reshapes it; angles a0..a1 (0 = front for "y", up for "z") leave it open.
static func lathe(g: Geo, c: Vector3, rings: Array, segs: int, deform: Callable = Callable(), axis := "y",
		a0 := -PI, a1 := PI) -> void:
	var closed := is_equal_approx(a1 - a0, TAU)
	var cols := segs if closed else segs + 1
	var grid: Array = []   ## per ring: [ids for the band below (zone of ring-1), ids for the band above]
	for i in rings.size():
		var r: Array = rings[i]
		var pos := PackedVector3Array()
		for j in cols:
			var a := a0 + (a1 - a0) * float(j) / float(segs)
			var p: Vector3
			if axis == "y":
				p = c + Vector3(sin(a) * float(r[1]), float(r[0]), cos(a) * float(r[1]))
			else:
				p = c + Vector3(sin(a) * float(r[1]), cos(a) * float(r[1]), float(r[0]))
			if deform.is_valid():
				p = deform.call(i, a, p)
			pos.append(p)
		var ao := float(r[3]) if r.size() > 3 else 1.0
		var below := PackedInt32Array()
		var above := PackedInt32Array()
		var z_up := int(r[2])
		var z_down := int((rings[i - 1] as Array)[2]) if i > 0 else z_up
		for j in cols:
			above.append(g.add(pos[j], z_up, ao))
		if z_down == z_up:
			below = above
		else:
			for j in cols:
				below.append(g.add(pos[j], z_down, ao))
		grid.append([below, above])
	for i in rings.size() - 1:
		var lo: PackedInt32Array = grid[i][1]
		var hi: PackedInt32Array = grid[i + 1][0]
		for j in segs:
			var j1 := (j + 1) % cols if closed else j + 1
			g.quad(lo[j], lo[j1], hi[j1], hi[j])


static func _tilt(g: Geo, from: int, deg: float, pivot := HC) -> void:
	var t := Transform3D(Basis(Vector3.RIGHT, deg_to_rad(deg)), Vector3.ZERO)
	t = Transform3D(Basis.IDENTITY, pivot) * t * Transform3D(Basis.IDENTITY, -pivot)
	g.transform(t, from)


## Hat mesh (bound to bone 0 = HeadAcc), lod 0 or 1; null for unknown names.
static func hat(name: String, lod: int) -> ArrayMesh:
	var g := Geo.new()
	var s := SEGS[clampi(lod, 0, 1)]
	match name:
		"top_hat":
			var b := HC + Vector3(0, 0.075, 0)
			lathe(g, b, [[-0.004, 0.214, HAT, 0.85], [0.0, 0.2, HAT], [0.006, 0.158, HAT, 0.7]], s,
				func(i: int, a: float, p: Vector3) -> Vector3: return p + Vector3(0, 0.028 * pow(sin(a), 2) if i == 0 else 0.0, 0))
			lathe(g, b, [[0.0, 0.158, HAT2], [0.036, 0.157, HAT], [0.205, 0.166, HAT], [0.208, 0.0, HAT]], s)
			_tilt(g, 0, -5.0)
		"bowler":
			var b := HC + Vector3(0, 0.07, 0)
			lathe(g, b, [[-0.004, 0.196, HAT, 0.85], [0.0, 0.183, HAT], [0.005, 0.157, HAT, 0.7]], s,
				func(i: int, a: float, p: Vector3) -> Vector3: return p + Vector3(0, 0.03 * pow(sin(a), 2) if i == 0 else 0.0, 0))
			lathe(g, b, [[0.0, 0.158, HAT2], [0.026, 0.157, HAT], [0.08, 0.153, HAT], [0.122, 0.124, HAT], [0.148, 0.07, HAT],
				[0.156, 0.0, HAT]], s)
			_tilt(g, 0, -5.0)
		"fedora":
			var b := HC + Vector3(0, 0.066, 0)
			lathe(g, b, [[-0.01, 0.214, HAT, 0.85], [0.0, 0.19, HAT], [0.005, 0.156, HAT, 0.7]], s,
				func(i: int, a: float, p: Vector3) -> Vector3:
					if i != 0:
						return p
					return p + Vector3(0, -0.024 * maxf(0.0, cos(a)) + 0.022 * maxf(0.0, -cos(a)), 0))
			lathe(g, b, [[0.0, 0.157, HAT2], [0.03, 0.155, HAT], [0.1, 0.149, HAT], [0.128, 0.132, HAT], [0.138, 0.075, HAT],
				[0.12, 0.0, HAT]], s,
				func(i: int, a: float, p: Vector3) -> Vector3:
					# Pinched front, creased crown.
					var k := 0.13 * maxf(0.0, cos(a)) * clampf(float(i - 1) / 3.0, 0.0, 1.0)
					return Vector3(p.x * (1.0 - k), p.y, b.z + (p.z - b.z) * (1.0 - k * 0.4)))
			_tilt(g, 0, -4.0)
		"flat_cap":
			# Low, flat crown pulled forward over a short peak (newsboy / flat cap).
			var b := HC + Vector3(0, 0.07, 0)
			var fwd := [0.0, 0.006, 0.016, 0.024, 0.026, 0.026]
			lathe(g, b, [[0.0, 0.147, HAT, 0.8], [0.016, 0.153, HAT], [0.034, 0.158, HAT], [0.05, 0.15, HAT], [0.062, 0.1, HAT],
				[0.066, 0.0, HAT]], s,
				func(i: int, _a: float, p: Vector3) -> Vector3: return p + Vector3(0, 0, float(fwd[i])))
			lathe(g, b, [[0.004, 0.145, HAT2, 0.8], [-0.012, 0.198, HAT2, 0.8]], maxi(6, s / 2), Callable(), "y", -1.05, 1.05)
			_tilt(g, 0, 9.0)
		"tricorn":
			var b := HC + Vector3(0, 0.07, 0)
			lathe(g, b, [[0.0, 0.152, HAT, 0.7], [0.012, 0.176, HAT], [0.0, 0.205, HAT], [0.012, 0.209, HAT2]], s * 2,
				func(i: int, a: float, p: Vector3) -> Vector3:
					var k := pow(absf(cos(1.5 * a)), 2.0)   # 1 at the three corners (front, back left, back right)
					var lift := float([0.0, 0.035, 0.1, 0.112][i]) * (1.0 - k)
					var grow := 1.0 + float([0.0, 0.08, 0.2, 0.2][i]) * k
					return Vector3(b.x + (p.x - b.x) * grow, p.y + lift, b.z + (p.z - b.z) * grow))
			lathe(g, b, [[0.0, 0.156, HAT], [0.06, 0.15, HAT], [0.1, 0.11, HAT], [0.118, 0.0, HAT]], s)
			_tilt(g, 0, -4.0)
		"cloche":
			var b := HC + Vector3(0, 0.045, 0)
			lathe(g, b, [[-0.076, 0.19, HAT, 0.8], [-0.068, 0.172, HAT], [-0.05, 0.168, HAT2], [-0.022, 0.166, HAT],
				[0.06, 0.158, HAT], [0.125, 0.12, HAT], [0.16, 0.06, HAT], [0.17, 0.0, HAT]], s)
			_tilt(g, 0, -18.0)
		"bonnet":
			var b := HC + Vector3(0, 0.02, 0)
			lathe(g, b, [[-0.168, 0.0, HAT, 0.8], [-0.156, 0.085, HAT], [-0.11, 0.152, HAT], [-0.045, 0.171, HAT],
				[-0.02, 0.173, HAT2], [0.06, 0.178, HAT], [0.118, 0.192, HAT], [0.136, 0.206, HAT, 0.85]], s,
				Callable(), "z", -2.2, 2.2)
		"hard_hat":
			var b := HC + Vector3(0, 0.04, 0)
			lathe(g, b, [[0.0, 0.2, HAT2, 0.85], [0.008, 0.186, HAT2], [0.012, 0.166, HAT, 0.7]], s,
				func(i: int, a: float, p: Vector3) -> Vector3:
					var k := 1.0 + (0.22 if i == 0 else 0.1) * pow(maxf(0.0, cos(a)), 2.0)
					return Vector3(b.x + (p.x - b.x) * k, p.y, b.z + (p.z - b.z) * k))
			lathe(g, b, [[0.008, 0.167, HAT], [0.07, 0.165, HAT], [0.13, 0.133, HAT], [0.17, 0.076, HAT], [0.183, 0.0, HAT]], s)
			# A ridge over the crown.
			lathe(g, b + Vector3(0, 0.0, 0), [[0.11, 0.02, HAT], [0.19, 0.016, HAT]], 4, Callable(), "z", -1.2, 1.2)
			_tilt(g, 0, -4.0)
		"beanie":
			var b := HC + Vector3(0, 0.03, 0)
			lathe(g, b, [[-0.02, 0.152, HAT2, 0.85], [0.022, 0.154, HAT2], [0.025, 0.148, HAT], [0.08, 0.143, HAT], [0.125, 0.108, HAT],
				[0.152, 0.05, HAT], [0.158, 0.0, HAT]], s)
			_tilt(g, 0, -8.0)
		_:
			return null
	return g.mesh()


# --- bags --------------------------------------------------------------------------

## Box (flat shaded): centre, half sizes, zone, bone.
static func _box(g: Geo, c: Vector3, h: Vector3, zone: int, bone: int, ao_bottom := 0.75) -> void:
	var faces := [
		[Vector3.RIGHT, Vector3.UP, Vector3.BACK], [Vector3.LEFT, Vector3.UP, Vector3.FORWARD],
		[Vector3.UP, Vector3.BACK, Vector3.RIGHT], [Vector3.DOWN, Vector3.FORWARD, Vector3.RIGHT],
		[Vector3.BACK, Vector3.UP, Vector3.LEFT], [Vector3.FORWARD, Vector3.UP, Vector3.RIGHT],
	]
	for f in faces:
		var n: Vector3 = f[0]
		var u: Vector3 = f[1]
		var w: Vector3 = f[2]
		var ids := PackedInt32Array()
		for k in [[-1, -1], [1, -1], [1, 1], [-1, 1]]:
			var p := c + n * h * 1.0 + u * h * float(k[0]) + w * h * float(k[1])
			ids.append(g.add(p, zone, ao_bottom if p.y < c.y else 1.0, bone))
		g.quad(ids[0], ids[1], ids[2], ids[3])


## A strap along points (on the body surface), width w, facing out from (0, y, cz).
static func _strap(g: Geo, pts: PackedVector3Array, bones: PackedInt32Array, w: float, zone: int, cz: float) -> void:
	var prev := PackedInt32Array()
	for i in pts.size():
		var p := pts[i]
		var t := (pts[mini(i + 1, pts.size() - 1)] - pts[maxi(i - 1, 0)]).normalized()
		var out := Vector3(p.x, 0.0, p.z - cz).normalized()
		if absf(t.y) > 0.98 and out.length() < 0.1:
			out = Vector3.FORWARD
		var side := t.cross(out).normalized() * w * 0.5
		var a := g.add(p - side, zone, 0.9, bones[i])
		var b := g.add(p + side, zone, 0.9, bones[i])
		if prev.size() == 2:
			g.quad(prev[0], prev[1], b, a)
		prev = PackedInt32Array([a, b])


## Torso surface at height y and side x from a variant's measurements (see KitCharacterLibrary._metrics).
static func _surface(m: Dictionary, y: float, x: float, front: bool) -> float:
	var sl := _slice(m, y)
	var cz := (sl.y + sl.z) * 0.5
	var d := (sl.y - sl.z) * 0.5
	var k := sqrt(maxf(0.0, 1.0 - pow(clampf(x / maxf(sl.x, 0.01), -1.0, 1.0), 2.0)))
	return cz + (d * k if front else -d * k)


## Vector3(half width, front z, back z) of the torso at height y (interpolated).
static func _slice(m: Dictionary, y: float) -> Vector3:
	var ys: PackedFloat32Array = m["slice_y"]
	var sl: PackedVector3Array = m["slices"]
	if ys.is_empty():
		return Vector3(0.17, 0.12, -0.12)
	if y <= ys[0]:
		return sl[0]
	for i in range(1, ys.size()):
		if y <= ys[i]:
			return sl[i - 1].lerp(sl[i], (y - ys[i - 1]) / maxf(ys[i] - ys[i - 1], 1e-4))
	return sl[sl.size() - 1]


## Bag mesh for one variant (bones: 0 Hips, 1 Chest), measurements from
## KitCharacterLibrary._metrics(); null for unknown kinds.
static func bag(kind: String, m: Dictionary) -> ArrayMesh:
	var g := Geo.new()
	var k := float(m["H"]) / 1.695
	var hip := float(m["hip"])
	var sh := float(m["sh"])
	var cz := float(m.get("cz", 0.0))
	match kind:
		"satchel", "handbag":
			var big := kind == "satchel"
			var by := hip + (0.0 if big else 0.03) * k
			var side := _slice(m, by).x
			var hs := Vector3(0.028, 0.095, 0.125) * k if big else Vector3(0.03, 0.07, 0.09) * k
			var c := Vector3(-(side + hs.x + 0.008 * k), by, cz + 0.025 * k)
			_box(g, c, hs, BELT, 0)
			# Flap and buckle on the outer side.
			_box(g, c + Vector3(-hs.x - 0.004 * k, hs.y * 0.35, 0), Vector3(0.004 * k, hs.y * 0.62, hs.z * 0.98), BELT, 0, 0.9)
			_box(g, c + Vector3(-hs.x - 0.009 * k, hs.y * 0.0, 0), Vector3(0.003 * k, 0.012 * k, 0.012 * k), METAL, 0, 1.0)
			# Strap: crossbody from the left shoulder (satchel) or straight up to the right shoulder (handbag).
			var top := Vector3(c.x, by + hs.y, c.z)
			for front in [true, false]:
				var pts := PackedVector3Array()
				var bones := PackedInt32Array()
				var x0 := float(m["ua_x"]) * (0.5 if big else -0.6)
				var n := 9
				for i in n + 1:
					var t := float(i) / float(n)
					var y := lerpf(sh + 0.03 * k, top.y, t)
					var x := lerpf(x0, top.x * 0.98, t)
					var z := _surface(m, y, x, front) + (0.012 if front else -0.012) * k
					if i == n:
						z = top.z + (hs.z * 0.6 if front else -hs.z * 0.6)
					pts.append(Vector3(x, y, z))
					bones.append(1 if y > float(m["belt"]) else 0)
				_strap(g, pts, bones, 0.028 * k if big else 0.018 * k, BELT, cz)
			# Over the shoulder.
			var x0 := float(m["ua_x"]) * (0.5 if big else -0.6)
			var f := _surface(m, sh + 0.03 * k, x0, true) + 0.012 * k
			var bk := _surface(m, sh + 0.03 * k, x0, false) - 0.012 * k
			var arc := PackedVector3Array()
			var ab := PackedInt32Array()
			for i in 5:
				var t := float(i) / 4.0
				arc.append(Vector3(x0, sh + 0.03 * k + sin(t * PI) * 0.025 * k, lerpf(f, bk, t)))
				ab.append(1)
			_strap(g, arc, ab, 0.028 * k if big else 0.018 * k, BELT, cz)
		"backpack":
			var y := lerpf(float(m["belt"]), sh, 0.45)
			var hs := Vector3(0.12, 0.15, 0.055) * k
			var back := _slice(m, y).z
			var c := Vector3(0, y, back - hs.z - 0.006 * k)
			_box(g, c, hs, HAT2, 1)
			_box(g, c + Vector3(0, -hs.y * 0.35, -hs.z - 0.02 * k), Vector3(hs.x * 0.75, hs.y * 0.45, 0.02 * k), HAT2, 1, 0.85)
			for sx in [-1.0, 1.0]:
				var x := float(sx) * float(m["ua_x"]) * 0.45
				var pts := PackedVector3Array()
				var bones := PackedInt32Array()
				var mid := (_surface(m, sh, x, false) + _surface(m, sh, x, true)) * 0.5
				var ym := lerpf(sh, y, 0.6)
				var yl := y - hs.y * 0.4
				pts.append(Vector3(x, c.y + hs.y, c.z + hs.z))
				pts.append(Vector3(x, sh + 0.035 * k, mid))
				pts.append(Vector3(x, sh + 0.025 * k, _surface(m, sh, x, true) + 0.01 * k))
				pts.append(Vector3(x * 1.15, ym, _surface(m, ym, x * 1.15, true) + 0.012 * k))
				pts.append(Vector3(float(sx) * _slice(m, yl).x * 0.97, yl, (_slice(m, yl).y + _slice(m, yl).z) * 0.5))
				for i in pts.size():
					bones.append(1)
				_strap(g, pts, bones, 0.03 * k, SOLE, cz)
		_:
			return null
	return g.mesh()
