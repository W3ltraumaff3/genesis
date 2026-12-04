class_name MeshBuilder
extends RefCounted
## Accumulates triangles grouped by a material key and commits them into one
## ArrayMesh (one surface per key). Geometry is transformed by `xform`.
## Winding: front faces are clockwise seen from the front (Godot convention);
## every add_* helper takes care of that and writes flat or given normals.
##
## Vertex channels: COLOR = tint (rgb) + ambient occlusion (a), UV = material
## space in metres, UV2.x = height above the building base (for grime).

var xform := Transform3D.IDENTITY
var base_y := 0.0          ## UV2.x = local y - base_y (height above ground)
var uv2_y := 0.0           ## UV2.y: facade bay width in metres (0 = no facade)
var _surfaces: Dictionary = {}   ## key -> Dictionary of packed arrays
var _order: Array[String] = []


func _surf(key: String) -> Dictionary:
	if not _surfaces.has(key):
		_surfaces[key] = {
			"v": PackedVector3Array(), "n": PackedVector3Array(), "c": PackedColorArray(),
			"uv": PackedVector2Array(), "uv2": PackedVector2Array(), "i": PackedInt32Array(),
		}
		_order.append(key)
	return _surfaces[key]


func has_geometry() -> bool:
	for k in _order:
		if (_surfaces[k]["i"] as PackedInt32Array).size() > 0:
			return true
	return false


func keys() -> Array[String]:
	return _order.duplicate()


func vertex_count() -> int:
	var n := 0
	for k in _order:
		n += (_surfaces[k]["v"] as PackedVector3Array).size()
	return n


## Adds one vertex in local space (before `xform`) and returns its index.
func vert(key: String, p: Vector3, n: Vector3, col: Color, uv: Vector2) -> int:
	var s := _surf(key)
	# Typed locals share the stored arrays (an `as` cast would copy them).
	var verts: PackedVector3Array = s["v"]
	var norms: PackedVector3Array = s["n"]
	var cols: PackedColorArray = s["c"]
	var uvs: PackedVector2Array = s["uv"]
	var uv2s: PackedVector2Array = s["uv2"]
	verts.append(xform * p)
	norms.append((xform.basis * n).normalized())
	cols.append(col)
	uvs.append(uv)
	uv2s.append(Vector2(p.y - base_y, uv2_y))
	return verts.size() - 1


func tri_idx(key: String, a: int, b: int, c: int) -> void:
	var idx: PackedInt32Array = _surf(key)["i"]
	idx.append(a)
	idx.append(b)
	idx.append(c)


## Triangle a, b, c (clockwise seen from the front). Flat shaded.
func tri(key: String, a: Vector3, b: Vector3, c: Vector3, col: Color, uva := Vector2.ZERO,
		uvb := Vector2.ZERO, uvc := Vector2.ZERO) -> void:
	var n := (c - a).cross(b - a).normalized()
	var ia := vert(key, a, n, col, uva)
	var ib := vert(key, b, n, col, uvb)
	var ic := vert(key, c, n, col, uvc)
	tri_idx(key, ia, ib, ic)


## Quad a, b, c, d (clockwise seen from the front). UVs default to metres
## along a->b (u) and a->d (v).
func quad(key: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color,
		uv0 := Vector2.ZERO, uv_size := Vector2(-1, -1), ao_bottom := 1.0) -> void:
	var n := (c - a).cross(b - a)
	if n.length_squared() < 1e-12:
		n = (d - a).cross(c - a)
	n = n.normalized()
	var su := (b - a).length() if uv_size.x < 0 else uv_size.x
	var sv := (d - a).length() if uv_size.y < 0 else uv_size.y
	var cb := Color(col.r, col.g, col.b, col.a * ao_bottom)
	var ia := vert(key, a, n, col, uv0)
	var ib := vert(key, b, n, col, uv0 + Vector2(su, 0))
	var ic := vert(key, c, n, cb, uv0 + Vector2(su, sv))
	var id := vert(key, d, n, cb, uv0 + Vector2(0, sv))
	tri_idx(key, ia, ib, ic)
	tri_idx(key, ia, ic, id)


## Quad with explicit per-vertex UVs; if `want` is given the winding is
## flipped as needed so the face normal points along `want`.
func quad_uv(key: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
		ua: Vector2, ub: Vector2, uc: Vector2, ud: Vector2, col: Color, want := Vector3.ZERO) -> void:
	var n := (c - a).cross(b - a)
	if want != Vector3.ZERO and n.dot(want) < 0.0:
		quad_uv(key, a, d, c, b, ua, ud, uc, ub, col)
		return
	n = n.normalized()
	var ia := vert(key, a, n, col, ua)
	var ib := vert(key, b, n, col, ub)
	var ic := vert(key, c, n, col, uc)
	var id := vert(key, d, n, col, ud)
	tri_idx(key, ia, ib, ic)
	tri_idx(key, ia, ic, id)


## Triangle oriented towards `want`.
func tri_n(key: String, a: Vector3, b: Vector3, c: Vector3, col: Color, want: Vector3,
		uva := Vector2.ZERO, uvb := Vector2.ZERO, uvc := Vector2.ZERO) -> void:
	var n := (c - a).cross(b - a)
	if n.dot(want) < 0.0:
		tri(key, a, c, b, col, uva, uvc, uvb)
	else:
		tri(key, a, b, c, col, uva, uvb, uvc)


## Axis-aligned box from min to max corner (local space).
func box(key: String, mn: Vector3, mx: Vector3, col: Color, ao_bottom := 1.0) -> void:
	var x0 := mn.x
	var y0 := mn.y
	var z0 := mn.z
	var x1 := mx.x
	var y1 := mx.y
	var z1 := mx.z
	# Side faces: quad(top-left, top-right, bottom-right, bottom-left) seen from outside.
	# +Z face
	quad(key, Vector3(x0, y1, z1), Vector3(x1, y1, z1), Vector3(x1, y0, z1), Vector3(x0, y0, z1), col,
			Vector2(x0, -y1), Vector2(-1, -1), ao_bottom)
	# -Z face
	quad(key, Vector3(x1, y1, z0), Vector3(x0, y1, z0), Vector3(x0, y0, z0), Vector3(x1, y0, z0), col,
			Vector2(-x1, -y1), Vector2(-1, -1), ao_bottom)
	# +X face
	quad(key, Vector3(x1, y1, z1), Vector3(x1, y1, z0), Vector3(x1, y0, z0), Vector3(x1, y0, z1), col,
			Vector2(-z1, -y1), Vector2(-1, -1), ao_bottom)
	# -X face
	quad(key, Vector3(x0, y1, z0), Vector3(x0, y1, z1), Vector3(x0, y0, z1), Vector3(x0, y0, z0), col,
			Vector2(z0, -y1), Vector2(-1, -1), ao_bottom)
	# top
	quad(key, Vector3(x0, y1, z0), Vector3(x1, y1, z0), Vector3(x1, y1, z1), Vector3(x0, y1, z1), col,
			Vector2(x0, z0))
	# bottom
	quad(key, Vector3(x0, y0, z1), Vector3(x1, y0, z1), Vector3(x1, y0, z0), Vector3(x0, y0, z0), col,
			Vector2(x0, z0))


## Box centred at `c` with full size `s`, rotated by `rot_y` around Y and
## optionally tilted (`tilt_x` around local X) - for beams and braces.
func obox(key: String, c: Vector3, s: Vector3, col: Color, rot_y := 0.0, tilt_x := 0.0, tilt_z := 0.0) -> void:
	var saved := xform
	var b := Basis.from_euler(Vector3(tilt_x, rot_y, tilt_z))
	xform = saved * Transform3D(b, c)
	var saved_base := base_y
	base_y = base_y - c.y
	box(key, -s * 0.5, s * 0.5, col)
	base_y = saved_base
	xform = saved


## Beam from p0 to p1 with square cross-section `w`.
func beam(key: String, p0: Vector3, p1: Vector3, w: float, col: Color) -> void:
	var d := p1 - p0
	var length := d.length()
	if length < 1e-4:
		return
	var fwd := d / length
	var up := Vector3.UP if absf(fwd.y) < 0.95 else Vector3.RIGHT
	var right := up.cross(fwd).normalized()
	var up2 := fwd.cross(right).normalized()
	var saved := xform
	var saved_base := base_y
	var mid := (p0 + p1) * 0.5
	xform = saved * Transform3D(Basis(right, up2, fwd), mid)
	base_y = base_y - mid.y
	box(key, Vector3(-w * 0.5, -w * 0.5, -length * 0.5), Vector3(w * 0.5, w * 0.5, length * 0.5), col)
	base_y = saved_base
	xform = saved


## Cylinder/cone along +Y from `base` with radii r0 (bottom) and r1 (top).
func cylinder(key: String, base: Vector3, r0: float, r1: float, h: float, segs: int, col: Color,
		caps := true, smooth := true) -> void:
	var top := base + Vector3(0, h, 0)
	var slope := (r0 - r1) / maxf(h, 1e-4)
	for i in segs:
		var a0 := TAU * float(i) / float(segs)
		var a1 := TAU * float(i + 1) / float(segs)
		var d0 := Vector3(cos(a0), 0, sin(a0))
		var d1 := Vector3(cos(a1), 0, sin(a1))
		var p00 := base + d0 * r0
		var p01 := base + d1 * r0
		var p10 := top + d0 * r1
		var p11 := top + d1 * r1
		if smooth:
			var n0 := (d0 + Vector3(0, slope, 0)).normalized()
			var n1 := (d1 + Vector3(0, slope, 0)).normalized()
			var u0 := float(i) / float(segs) * TAU * r0
			var u1 := float(i + 1) / float(segs) * TAU * r0
			var i0 := vert(key, p10, n0, col, Vector2(u0, 0))
			var i1 := vert(key, p11, n1, col, Vector2(u1, 0))
			var i2 := vert(key, p01, n1, col, Vector2(u1, h))
			var i3 := vert(key, p00, n0, col, Vector2(u0, h))
			tri_idx(key, i0, i2, i1)
			tri_idx(key, i0, i3, i2)
		else:
			quad(key, p11, p10, p00, p01, col)
		if caps:
			if r1 > 0.001:
				tri(key, top, p10, p11, col)
			if r0 > 0.001:
				tri(key, base, p01, p00, col)


## Facade wall (graphics.md §8): a quad in the current frame from x 0..L at
## z = 0 (outward +Z), y0..y1, whose shader draws windows on `bays` bays per
## L and floors from y0 up. UV = metres (u from the left edge, v = -height
## above y0), UV2.y = bay width.
func facade(key: String, L: float, y0: float, y1: float, bays: int, col: Color, z := 0.0) -> void:
	var saved := uv2_y
	uv2_y = L / float(maxi(bays, 1))
	quad_uv(key, Vector3(0, y1, z), Vector3(L, y1, z), Vector3(L, y0, z), Vector3(0, y0, z),
			Vector2(0, -(y1 - y0)), Vector2(L, -(y1 - y0)), Vector2(L, 0), Vector2(0, 0), col, Vector3(0, 0, 1))
	uv2_y = saved


## Low-poly blob (subdivided octahedron pushed to an ellipsoid) with optional
## noise displacement. Smooth normals pointing away from the centre.
func blob(key: String, c: Vector3, r: Vector3, col: Color, rng: RandomNumberGenerator = null,
		jitter := 0.0, subdiv := 1) -> void:
	var tris: Array[PackedVector3Array] = []
	var o := [Vector3.UP, Vector3.DOWN, Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]
	var faces := [[0, 3, 4], [0, 4, 2], [0, 2, 5], [0, 5, 3], [1, 4, 3], [1, 2, 4], [1, 5, 2], [1, 3, 5]]
	for f in faces:
		tris.append(PackedVector3Array([o[f[0]], o[f[1]], o[f[2]]]))
	for _s in subdiv:
		var nt: Array[PackedVector3Array] = []
		for t in tris:
			var a := t[0]
			var b := t[1]
			var cc := t[2]
			var ab := ((a + b) * 0.5).normalized()
			var bc := ((b + cc) * 0.5).normalized()
			var ca := ((cc + a) * 0.5).normalized()
			nt.append(PackedVector3Array([a, ab, ca]))
			nt.append(PackedVector3Array([ab, b, bc]))
			nt.append(PackedVector3Array([ca, bc, cc]))
			nt.append(PackedVector3Array([ab, bc, ca]))
		tris = nt
	var cache: Dictionary = {}
	for t in tris:
		var ids: Array[int] = []
		for p in t:
			var k := Vector3i(roundi(p.x * 1000), roundi(p.y * 1000), roundi(p.z * 1000))
			if not cache.has(k):
				var j := 1.0
				if rng != null and jitter > 0.0:
					j = 1.0 + rng.randf_range(-jitter, jitter)
				var pp := Vector3(p.x * r.x, p.y * r.y, p.z * r.z) * j
				var shade := 0.75 + 0.25 * (p.y * 0.5 + 0.5)
				cache[k] = vert(key, c + pp, p, Color(col.r, col.g, col.b, col.a * shade), Vector2(p.x, p.z))
			ids.append(cache[k])
		# Octahedron faces listed counter-clockwise from outside -> flip.
		tri_idx(key, ids[0], ids[2], ids[1])


## Drops every triangle that lies entirely above `y` (construction sites
## that reveal a finished building bottom-up). Vertices stay, unreferenced.
func clip_above(y: float) -> void:
	for k in _order:
		var s: Dictionary = _surfaces[k]
		var verts: PackedVector3Array = s["v"]
		var idx: PackedInt32Array = s["i"]
		var kept := PackedInt32Array()
		for t in range(0, idx.size(), 3):
			var ya := verts[idx[t]].y
			var yb := verts[idx[t + 1]].y
			var yc := verts[idx[t + 2]].y
			if minf(ya, minf(yb, yc)) <= y:
				kept.append(idx[t])
				kept.append(idx[t + 1])
				kept.append(idx[t + 2])
		s["i"] = kept


## Stretches everything built so far by `k` in height (normals follow;
## UV2.x, the height above the base, too, so facades keep their storey).
func stretch_y(k: float) -> void:
	for key in _order:
		var s: Dictionary = _surfaces[key]
		var verts: PackedVector3Array = s["v"]
		var norms: PackedVector3Array = s["n"]
		var uv2s: PackedVector2Array = s["uv2"]
		for i in verts.size():
			verts[i].y *= k
			norms[i] = Vector3(norms[i].x, norms[i].y / k, norms[i].z).normalized()
			uv2s[i].x *= k


## Surface keys that need tangents (normal-mapped materials).
const TANGENT_KEYS := ["roof", "stone", "plaster", "timber", "planks", "thatch", "cobble",
	"brick", "ashlar", "concrete", "steel", "slate", "copper", "paving", "asphalt", "ballast",
	"f_brick", "f_plaster", "f_ashlar", "f_concrete", "f_office", "f_factory"]


## Commits all surfaces. `materials` maps key -> Material (optional).
func commit(materials: Dictionary = {}, mesh: ArrayMesh = null) -> ArrayMesh:
	var m := mesh if mesh != null else ArrayMesh.new()
	for k in _order:
		var s: Dictionary = _surfaces[k]
		if (s["i"] as PackedInt32Array).is_empty():
			continue
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = s["v"]
		arrays[Mesh.ARRAY_NORMAL] = s["n"]
		arrays[Mesh.ARRAY_COLOR] = s["c"]
		arrays[Mesh.ARRAY_TEX_UV] = s["uv"]
		arrays[Mesh.ARRAY_TEX_UV2] = s["uv2"]
		arrays[Mesh.ARRAY_INDEX] = s["i"]
		if TANGENT_KEYS.has(k):
			var st := SurfaceTool.new()
			st.create_from_arrays(arrays)
			st.generate_tangents()
			arrays = st.commit_to_arrays()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var surf := m.get_surface_count() - 1
		m.surface_set_name(surf, k)
		if materials.has(k):
			m.surface_set_material(surf, materials[k])
	return m
