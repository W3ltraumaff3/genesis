class_name VillagerCuts
extends RefCounted
## Era garment cuts on the existing villager bodies, computed once per body
## mesh and cut (KitCharacterLibrary.body_meshes caches them).
##
## A body mesh is split into its connected pieces; pieces that hang around the
## hips below the belt (tunic hem, dress skirt, robe tail) are "skirts",
## aprons are found by zone. A cut moves the skirt's lower edge up to a new
## hem height (t-shirt, jacket, knee-length coat, midi or knee skirt, a short
## top over trousers) and narrows it towards the waist; blend shapes move
## along. Every vertex also gets its rest position in CUSTOM0 so the shader
## can draw cuts the geometry doesn't have (jacket V, tie, breeches,
## stockings, stripes) without per-person materials.

## Cut -> [from, to, share, flare]: the hem lands at `from - share * (from - to)`
## between two body heights (hip, knee, ankle); flare caps how much wider than
## its waist the shortened piece stays.
const CUTS := {
	"short": ["hip", "knee", 0.15, 1.1], "jacket": ["hip", "knee", 0.3, 1.15], "pants": ["hip", "knee", 0.12, 1.08],
	"coat": ["knee", "ankle", 0.08, 1.6], "knee": ["knee", "ankle", 0.08, 1.4], "midi": ["knee", "ankle", 0.45, 1.6],
}
## Aprons over a shortened skirt end no higher than this far above the knee (share of height).
const APRON_ABOVE_KNEE := 0.02
## Zones (godot/tools/blender/villager_lib.py).
const Z_TOP := 1
const Z_ACCENT := 3
const Z_BOTTOM := 4
const Z_BELT := 7
const Z_APRON := 8


static func global_rests(bones: Array) -> Dictionary:
	var out := {}
	var xf: Array[Transform3D] = []
	xf.resize(bones.size())
	var done: Array[bool] = []
	done.resize(bones.size())
	for i in bones.size():
		var chain: Array[int] = []
		var j := i
		while j >= 0 and not done[j]:
			chain.push_front(j)
			j = int(bones[j][1])
		for c in chain:
			var parent := int(bones[c][1])
			xf[c] = (xf[parent] * (bones[c][2] as Transform3D)) if parent >= 0 else (bones[c][2] as Transform3D)
			done[c] = true
		out[str(bones[i][0])] = xf[i]
	return out


## Heights (H, hip, spine, chest, belt, sh, knee, ankle), arm root x, hip
## centre z and torso slices (half width, front and back z by height) of a body.
static func measure(bones: Array, info: Dictionary, mesh: Mesh) -> Dictionary:
	var gr := global_rests(bones)
	var h := float(info.get("height", (gr["Head"] as Transform3D).origin.y + 0.27 if gr.has("Head") else 1.7))
	var m := {"H": h}
	for e in [["hip", "Hips", 0.5], ["spine", "Spine", 0.57], ["chest", "Chest", 0.66], ["sh", "LeftUpperArm", 0.79],
			["knee", "LeftLowerLeg", 0.27], ["ankle", "LeftFoot", 0.05]]:
		m[e[0]] = (gr[e[1]] as Transform3D).origin.y if gr.has(e[1]) else h * float(e[2])
	m["ua_x"] = absf((gr["LeftUpperArm"] as Transform3D).origin.x) if gr.has("LeftUpperArm") else h * 0.11
	m["cz"] = (gr["Hips"] as Transform3D).origin.z if gr.has("Hips") else 0.0
	var verts := PackedVector3Array()
	var uv2 := PackedVector2Array()
	if mesh != null and mesh.get_surface_count() > 0:
		var arr := mesh.surface_get_arrays(0)
		verts = arr[Mesh.ARRAY_VERTEX]
		if arr[Mesh.ARRAY_TEX_UV2] != null:
			uv2 = arr[Mesh.ARRAY_TEX_UV2]
	m["belt"] = belt_height(verts, uv2, float(m["spine"]))
	var ys := PackedFloat32Array()
	var sl := PackedVector3Array()
	var lim := float(m["ua_x"]) * 1.12
	var yy := float(m["hip"]) - 0.06 * h
	while yy <= float(m["sh"]) + 0.04 * h:
		var w := 0.0
		var f := -INF
		var b := INF
		for p in verts:
			if absf(p.y - yy) > 0.012 * h or absf(p.x) > lim:
				continue
			w = maxf(w, absf(p.x))
			if absf(p.x) < 0.04 * h:
				f = maxf(f, p.z)
				b = minf(b, p.z)
		if w > 0.0 and f > b:
			ys.append(yy)
			sl.append(Vector3(w, f, b))
		yy += 0.02 * h
	m["slice_y"] = ys
	m["slices"] = sl
	return m


## Mean height of the belt zone (fallback when a body has none).
static func belt_height(verts: PackedVector3Array, uv2: PackedVector2Array, fallback: float) -> float:
	var sum := 0.0
	var n := 0
	for i in mini(verts.size(), uv2.size()):
		if int(uv2[i].x + 0.5) == Z_BELT:
			sum += verts[i].y
			n += 1
	return sum / float(n) if n > 0 else fallback


## New hem height of a cut (INF: no cut).
static func cut_height(m: Dictionary, cut: String) -> float:
	if not CUTS.has(cut):
		return INF
	var c: Array = CUTS[cut]
	var a := float(m[c[0]])
	return a - float(c[2]) * (a - float(m[c[1]]))


## Connected pieces of a mesh (vertices welded by position): piece id per
## vertex. Union-find inlined (this runs once per body mesh, ~2-6k vertices).
static func pieces(verts: PackedVector3Array, idx: PackedInt32Array) -> PackedInt32Array:
	var n := verts.size()
	var parent := PackedInt32Array()
	parent.resize(n)
	var weld := {}
	for i in n:
		var key := Vector3i((verts[i] * 4000.0).round())
		var w: int = weld.get(key, -1)
		if w < 0:
			weld[key] = i
			parent[i] = i
		else:
			parent[i] = w
	for t in range(0, idx.size(), 3):
		var a := idx[t]
		while parent[a] != a:
			parent[a] = parent[parent[a]]
			a = parent[a]
		for e in 2:
			var b := idx[t + 1 + e]
			while parent[b] != b:
				parent[b] = parent[parent[b]]
				b = parent[b]
			if b != a:
				parent[b] = a
	for i in n:
		var r := i
		while parent[r] != r:
			r = parent[r]
		parent[i] = r
	return parent


## "skirt" (a hem, skirt or coat tail around the hips), "apron" or "".
static func piece_kind(d: Dictionary, verts: PackedVector3Array, belt: float, m: Dictionary) -> String:
	var h := float(m["H"])
	var lo: Vector3 = d["min"]
	var hi: Vector3 = d["max"]
	if hi.y > belt + 0.08 * h or lo.y > float(m["hip"]) - 0.04 * h:
		return ""
	var zones: Dictionary = d["zones"]
	var best := -1
	var best_n := -1
	for z in zones:
		if int(zones[z]) > best_n:
			best_n = int(zones[z])
			best = int(z)
	if best == Z_APRON:
		return "apron"
	if not best in [Z_TOP, Z_ACCENT, Z_BOTTOM] or lo.x > -0.03 * h or hi.x < 0.03 * h:
		return ""
	# A ring around the body (not two trouser legs): its lowest band reaches
	# the centre line in front or behind.
	var cz := float(m["cz"])
	var band := lo.y + (hi.y - lo.y) * 0.2
	for i in d["ids"]:
		var p := verts[i]
		if p.y <= band and absf(p.x) < 0.02 * h and absf(p.z - cz) > 0.07 * h:
			return "skirt"
	return ""


## Cut-independent analysis of a body mesh, per surface: belt height, piece
## class per vertex (1 body, 2 skirt) and the skirt/apron pieces
## [{kind, ids, lo, top}]. Cached per mesh.
static var _analysis: Dictionary = {}


static func analyse(am: ArrayMesh, m: Dictionary) -> Array:
	var key := am.get_instance_id()
	if _analysis.has(key):
		return _analysis[key]
	var h := float(m["H"])
	var out: Array = []
	for s in am.get_surface_count():
		var arr := am.surface_get_arrays(s)
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var n := verts.size()
		var uv2: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV2] if arr[Mesh.ARRAY_TEX_UV2] != null else PackedVector2Array()
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		var belt := belt_height(verts, uv2, float(m["belt"]))
		var piece := pieces(verts, idx)
		# Bounds per piece, then zones and vertices only for pieces below the belt.
		var slot := {}
		var lo := PackedVector3Array()
		var hi := PackedVector3Array()
		for i in n:
			var k: int = slot.get(piece[i], -1)
			if k < 0:
				k = lo.size()
				slot[piece[i]] = k
				lo.append(verts[i])
				hi.append(verts[i])
			else:
				lo[k] = lo[k].min(verts[i])
				hi[k] = hi[k].max(verts[i])
		var cand := {}
		for pid in slot:
			var k: int = slot[pid]
			if hi[k].y <= belt + 0.08 * h and lo[k].y <= float(m["hip"]) - 0.04 * h:
				cand[pid] = {"min": lo[k], "max": hi[k], "zones": {}, "ids": []}
		for i in n:
			if cand.has(piece[i]):
				var d: Dictionary = cand[piece[i]]
				var z := int(uv2[i].x + 0.5) if i < uv2.size() else 0
				var zones: Dictionary = d["zones"]
				zones[z] = int(zones.get(z, 0)) + 1
				(d["ids"] as Array).append(i)
		var cls := PackedFloat32Array()
		cls.resize(n)
		cls.fill(1.0)
		var found: Array = []
		for pid in cand:
			var d: Dictionary = cand[pid]
			var kind := piece_kind(d, verts, belt, m)
			if kind == "":
				continue
			if kind == "skirt":
				for i in d["ids"]:
					cls[i] = 2.0
			found.append({"kind": kind, "ids": d["ids"], "lo": (d["min"] as Vector3).y, "top": (d["max"] as Vector3).y})
		out.append({"belt": belt, "cls": cls, "pieces": found})
	_analysis[key] = out
	return out


## Copy of a body mesh with the cut applied to its skirt/hem/apron pieces and
## the rest position in CUSTOM0: (x / H, (y - belt) / H, (z - hip z) / H, 1 body | 2 skirt).
static func dress_mesh(src: Mesh, m: Dictionary, cut: String) -> ArrayMesh:
	var am := src as ArrayMesh
	var out := ArrayMesh.new()
	if am == null:
		return out
	out.blend_shape_mode = am.blend_shape_mode
	for i in am.get_blend_shape_count():
		out.add_blend_shape(am.get_blend_shape_name(i))
	var h := float(m["H"])
	var cz := float(m["cz"])
	var target := cut_height(m, cut)
	var an := analyse(am, m)
	for s in am.get_surface_count():
		var arr := am.surface_get_arrays(s)
		var bsa := am.surface_get_blend_shape_arrays(s)
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var n := verts.size()
		var sa: Dictionary = an[s]
		var belt := float(sa["belt"])
		var cls: PackedFloat32Array = sa["cls"]
		var moved := verts.duplicate()
		var changed: Array = []
		if target != INF:
			for pc in sa["pieces"]:
				var ids: Array = pc["ids"]
				var t_here := target
				if pc["kind"] == "apron":
					t_here = maxf(target, float(m["knee"]) + APRON_ABOVE_KNEE * h)
				var np := _shorten(verts, ids, float(pc["lo"]), float(pc["top"]), t_here, float(CUTS[cut][3]), cz, h)
				for k in np.size():
					moved[int(ids[k])] = np[k]
				if not np.is_empty():
					changed.append_array(ids)
		var custom := PackedFloat32Array()
		custom.resize(n * 4)
		for i in n:
			var p := moved[i]
			custom[i * 4] = p.x / h
			custom[i * 4 + 1] = (p.y - belt) / h
			custom[i * 4 + 2] = (p.z - cz) / h
			custom[i * 4 + 3] = cls[i]
		if not changed.is_empty():
			for b in bsa.size():
				var bs: Array = bsa[b]
				var bv: PackedVector3Array = bs[Mesh.ARRAY_VERTEX]
				if bv.size() == n:
					for i in changed:
						bv[i] += moved[i] - verts[i]
					bs[Mesh.ARRAY_VERTEX] = bv
		arr[Mesh.ARRAY_VERTEX] = moved
		arr[Mesh.ARRAY_CUSTOM0] = custom
		var flags := (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) | 			(am.surface_get_format(s) & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS)
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, bsa, {}, flags)
		out.surface_set_material(s, am.surface_get_material(s))
	return out


## New positions of a piece (aligned with `ids`; empty = unchanged) whose hem
## moves from `lo` up to `target`, keeping its top, the new hem at most
## `flare` times the waist radius.
static func _shorten(verts: PackedVector3Array, ids: Array, lo: float, top: float,
		target: float, flare: float, cz: float, h: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	if target <= lo + 0.005 or top - target < 0.01:
		return out
	var r_top := 0.0
	var n_top := 0
	var r_bot := 0.0
	var n_bot := 0
	for i in ids:
		var p := verts[i]
		var r := Vector2(p.x, p.z - cz).length()
		if p.y > top - 0.03 * h:
			r_top += r
			n_top += 1
		elif p.y < lo + 0.03 * h:
			r_bot += r
			n_bot += 1
	var kb := 1.0
	if n_top > 0 and n_bot > 0:
		kb = clampf(flare * (r_top / n_top) / (r_bot / n_bot), 0.45, 1.0)
	for i in ids:
		var p := verts[i]
		var t := clampf((p.y - lo) / (top - lo), 0.0, 1.0)
		var k := lerpf(kb, 1.0, t)
		out.append(Vector3(p.x * k, target + t * (top - target), cz + (p.z - cz) * k))
	return out
