class_name TreeKit
extends RefCounted
## Procedural nature meshes: stylised trees per `tree_kinds` (0 oak, 1 birch,
## 2 pine, 3 fruit) with leaf-card canopies (near) and blob canopies (far),
## bushes, rocks, grass clumps, flowers and reeds. Surfaces: "bark", "leaf"
## (alpha-scissor cards), "needle" (solid foliage), "rock", "plain".

const OAK := 0
const BIRCH := 1
const PINE := 2
const FRUIT := 3
const VARIANTS := 3

static var _leaf_tex: ImageTexture
static var _materials: Dictionary = {}


## Leaf-cluster texture: overlapping pointed leaves around a twig.
static func leaf_texture() -> ImageTexture:
	if _leaf_tex != null:
		return _leaf_tex
	var asset := _asset_leaf_texture()
	if asset != null:
		_leaf_tex = asset
		return _leaf_tex
	var s := 128
	var data := PackedByteArray()
	data.resize(s * s * 4)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var leaves: Array[PackedFloat32Array] = []
	# (cx, cy, angle, length, width, shade)
	for i in 26:
		var a := rng.randf_range(0.0, TAU)
		var r := sqrt(rng.randf()) * 0.3
		var cx := 0.5 + cos(a) * r
		var cy := 0.5 + sin(a) * r
		# Inner leaves darker (self-shadowing inside the clump).
		var shade := lerpf(0.62, 1.0, r / 0.3) * rng.randf_range(0.85, 1.0)
		leaves.append(PackedFloat32Array([cx, cy, a + rng.randf_range(-0.7, 0.7), rng.randf_range(0.16, 0.24), rng.randf_range(0.07, 0.1), shade]))
	for y in s:
		for x in s:
			var u := (float(x) + 0.5) / float(s)
			var v := (float(y) + 0.5) / float(s)
			var best := -1.0
			var shade := 0.0
			for lf in leaves:
				var dx := u - lf[0]
				var dy := v - lf[1]
				var ca := cos(lf[2])
				var sa := sin(lf[2])
				var lu := dx * ca + dy * sa      # along the leaf
				var lv := -dx * sa + dy * ca     # across
				var t := lu / lf[3] + 0.5
				if t <= 0.0 or t >= 1.0:
					continue
				var half := lf[4] * pow(sin(t * PI), 0.75) * 0.5
				if absf(lv) < half:
					var rib := 1.0 - 0.18 * (1.0 - smoothstep(0.0, 0.18, absf(lv) / half))
					var k := lf[5] * rib * (0.85 + 0.15 * t)
					if k > best:
						best = k
						shade = k
			var o := (y * s + x) * 4
			if best > 0.0:
				var g := int(clampf(shade, 0.0, 1.0) * 255.0)
				data[o] = g
				data[o + 1] = g
				data[o + 2] = g
				data[o + 3] = 255
			else:
				data[o] = 128
				data[o + 1] = 128
				data[o + 2] = 128
				data[o + 3] = 0
	var img := Image.create_from_data(s, s, false, Image.FORMAT_RGBA8, data)
	img.generate_mipmaps()
	_leaf_tex = ImageTexture.create_from_image(img)
	return _leaf_tex


static func materials() -> Dictionary:
	if not _materials.is_empty():
		return _materials
	var bm := ViewMaterials.building_materials()
	var bark := ShaderMaterial.new()
	bark.shader = ViewMaterials.shader("building")
	bark.set_shader_parameter("kind", 12)
	bark.set_shader_parameter("noise_tex", ViewMaterials.noise_texture())
	var tex := ViewMaterials.asset_texture("bark")
	if tex != null:
		bark.set_shader_parameter("albedo_tex", tex)
		bark.set_shader_parameter("use_tex", true)
		bark.set_shader_parameter("tex_scale", 1.5)
	var rock := ShaderMaterial.new()
	rock.shader = ViewMaterials.shader("building")
	rock.set_shader_parameter("kind", 13)
	rock.set_shader_parameter("noise_tex", ViewMaterials.noise_texture())
	var leaf := ShaderMaterial.new()
	leaf.shader = ViewMaterials.shader("foliage")
	leaf.set_shader_parameter("noise_tex", ViewMaterials.noise_texture())
	leaf.set_shader_parameter("leaf_tex", leaf_texture())
	leaf.set_shader_parameter("use_leaf_tex", true)
	leaf.set_shader_parameter("wind_strength", 0.35)
	leaf.set_shader_parameter("instanced_tint", true)
	leaf.set_shader_parameter("translucency", 0.35)
	var needle := ShaderMaterial.new()
	needle.shader = ViewMaterials.shader("foliage")
	needle.set_shader_parameter("noise_tex", ViewMaterials.noise_texture())
	needle.set_shader_parameter("wind_strength", 0.2)
	needle.set_shader_parameter("instanced_tint", true)
	needle.set_shader_parameter("keep_normals", true)
	needle.set_shader_parameter("translucency", 0.25)
	var blob := ShaderMaterial.new()
	blob.shader = ViewMaterials.shader("foliage")
	blob.set_shader_parameter("noise_tex", ViewMaterials.noise_texture())
	blob.set_shader_parameter("wind_strength", 0.15)
	blob.set_shader_parameter("instanced_tint", true)
	blob.set_shader_parameter("translucency", 0.3)
	_materials = {"bark": bark, "rock": rock, "leaf": leaf, "needle": needle, "blob": blob, "plain": bm["plain"]}
	bark.set_shader_parameter("see_through", 1.0)
	for m in [leaf, needle, blob, bark]:
		ViewMaterials.register_foliage(m)
	return _materials


# --- canopy helpers -------------------------------------------------------

## Leaf cards scattered in an ellipsoid; normals blend cluster and canopy
## directions; colour darkens towards the inside and bottom.
static func _cluster(b: MeshBuilder, c: Vector3, r: Vector3, cards: int, card: float, canopy_c: Vector3,
		dark: Color, light: Color, rng: RandomNumberGenerator, droop := 0.0) -> void:
	for i in cards:
		var d := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1))
		if d.length() > 1.0:
			d = d.normalized()
		d = d.normalized() * pow(rng.randf(), 0.35)
		var p := c + Vector3(d.x * r.x, d.y * r.y, d.z * r.z)
		var out := ((p - c).normalized() * 0.6 + (p - canopy_c).normalized() * 0.4).normalized()
		var outside := clampf(d.length(), 0.0, 1.0)
		var up := clampf((p.y - (canopy_c.y - r.y)) / (r.y * 2.5), 0.0, 1.0)
		var col := dark.lerp(light, clampf(outside * 0.6 + up * 0.5 + rng.randf_range(-0.1, 0.1), 0.0, 1.0))
		col.a = lerpf(0.45, 1.0, clampf(outside * 0.7 + up * 0.4, 0.0, 1.0))
		var sz := card * rng.randf_range(0.75, 1.25)
		# Card orientation: roughly facing outwards, random roll.
		var nrm := (out + Vector3(rng.randf_range(-0.5, 0.5), rng.randf_range(-0.3, 0.6), rng.randf_range(-0.5, 0.5))).normalized()
		var t1 := nrm.cross(Vector3.UP if absf(nrm.y) < 0.9 else Vector3.RIGHT).normalized()
		var t2 := nrm.cross(t1).normalized()
		var roll := rng.randf_range(0.0, TAU)
		var ax := t1 * cos(roll) + t2 * sin(roll)
		var ay := nrm.cross(ax).normalized()
		ay += Vector3(0, -droop, 0)
		var h := sz * 0.5
		var p0 := p - ax * h - ay * h
		var p1 := p + ax * h - ay * h
		var p2 := p + ax * h + ay * h
		var p3 := p - ax * h + ay * h
		var i0 := b.vert("leaf", p0, out, col, Vector2(0, 1))
		var i1 := b.vert("leaf", p1, out, col, Vector2(1, 1))
		var i2 := b.vert("leaf", p2, out, col, Vector2(1, 0))
		var i3 := b.vert("leaf", p3, out, col, Vector2(0, 0))
		b.tri_idx("leaf", i0, i2, i1)
		b.tri_idx("leaf", i0, i3, i2)


## A tapered limb as a 5-sided tube from p0 to p1.
static func _limb(b: MeshBuilder, p0: Vector3, p1: Vector3, r0: float, r1: float, col: Color) -> void:
	var d := p1 - p0
	var length := d.length()
	if length < 0.01:
		return
	var fwd := d / length
	var ref := Vector3.UP if absf(fwd.y) < 0.95 else Vector3.RIGHT
	var right := ref.cross(fwd).normalized()
	var up := fwd.cross(right).normalized()
	var saved := b.xform
	b.xform = saved * Transform3D(Basis(right, fwd, -up), p0)
	b.cylinder("bark", Vector3.ZERO, r0, r1, length, 6, col, false, true)
	b.xform = saved


# --- trees -------------------------------------------------------------------

## Builds a tree mesh. lod 0 = leaf cards, lod 1 = blob canopy (far),
## lod 2 = horizon tree (three blobs: ~1/3 of lod 1), lod 3 =
## shadow proxy of lod 0 (same crown, a third of the leaf cards, larger).
static func tree(kind: int, variant: int, lod := 0) -> ArrayMesh:
	if lod == 3 and kind == PINE:
		lod = 1   # pines are light already; their far mesh is the proxy
	var rng := RandomNumberGenerator.new()
	rng.seed = kind * 1000 + variant * 17 + 3
	var b := MeshBuilder.new()
	match kind:
		PINE:
			_pine(b, rng, lod)
		BIRCH:
			_broadleaf(b, rng, lod, 1)
		FRUIT:
			_broadleaf(b, rng, lod, 3)
		_:
			_broadleaf(b, rng, lod, 0)
	var m := materials()
	return b.commit({"bark": m["bark"], "leaf": m["leaf"], "needle": m["needle"], "blob": m["blob"], "plain": m["plain"]})


static func _broadleaf(b: MeshBuilder, rng: RandomNumberGenerator, lod: int, kind: int) -> void:
	var bark_col := Color(0.36, 0.27, 0.2)
	var dark := Color(0.07, 0.19, 0.04)
	var light := Color(0.3, 0.5, 0.1)
	var trunk_h := rng.randf_range(2.4, 3.2)
	var crown_r := rng.randf_range(2.2, 2.8)
	var crown_h := rng.randf_range(2.2, 2.8)
	var trunk_r := 0.32
	var clusters := 9
	var cards := 46
	var card := 1.35
	var droop := 0.0
	if kind == 1:
		bark_col = Color(0.88, 0.86, 0.8)
		dark = Color(0.14, 0.28, 0.05)
		light = Color(0.48, 0.64, 0.14)
		trunk_h = rng.randf_range(3.5, 4.5)
		crown_r = rng.randf_range(1.7, 2.1)
		crown_h = rng.randf_range(3.0, 3.6)
		trunk_r = 0.18
		clusters = 8
		cards = 34
		card = 1.0
		droop = 0.25
	elif kind == 3:
		bark_col = Color(0.33, 0.24, 0.18)
		dark = Color(0.1, 0.25, 0.05)
		light = Color(0.36, 0.56, 0.13)
		trunk_h = rng.randf_range(1.4, 1.8)
		crown_r = rng.randf_range(1.8, 2.2)
		crown_h = rng.randf_range(1.6, 1.9)
		trunk_r = 0.2
		clusters = 6
		cards = 38
		card = 1.0
	var top := Vector3(rng.randf_range(-0.25, 0.25), trunk_h, rng.randf_range(-0.25, 0.25))
	_limb(b, Vector3(0, -0.4, 0), top, trunk_r * 1.25, trunk_r * 0.7, bark_col)
	# Root flare.
	var proxy := lod == 3
	if proxy:
		lod = 0
		cards = int(cards / 3.0)
		card *= 1.6
	for i in (4 if lod == 0 and not proxy else 0):
		var a := TAU * float(i) / 4.0 + rng.randf()
		_limb(b, Vector3(cos(a) * trunk_r * 0.3, 0.5, sin(a) * trunk_r * 0.3), Vector3(cos(a) * trunk_r * 1.8, -0.2, sin(a) * trunk_r * 1.8), trunk_r * 0.45, trunk_r * 0.2, bark_col)
	var canopy_c := top + Vector3(0, crown_h * 0.75, 0)
	var centers: Array[Vector3] = []
	for i in clusters:
		var a := TAU * float(i) / float(clusters) + rng.randf_range(-0.3, 0.3)
		var rr := crown_r * rng.randf_range(0.45, 0.8)
		var yy := rng.randf_range(-0.35, 0.65) * crown_h
		if i == 0:
			rr = 0.0
			yy = crown_h * 0.55
		var c := canopy_c + Vector3(cos(a) * rr, yy, sin(a) * rr)
		centers.append(c)
		if i > 0 and lod == 0 and not proxy:
			_limb(b, top + Vector3(0, -0.2, 0), c.lerp(top, 0.25), trunk_r * 0.5, trunk_r * 0.18, bark_col)
	if lod == 0:
		for c in centers:
			var r := Vector3(crown_r * 0.55, crown_h * 0.5, crown_r * 0.55) * rng.randf_range(0.85, 1.15)
			_cluster(b, c, r, cards, card, canopy_c, dark, light, rng, droop)
		if kind == 3 and not proxy:
			# Apples on the outside of the crown.
			for i in 26:
				var d := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.6, 1), rng.randf_range(-1, 1)).normalized()
				var p := canopy_c + Vector3(d.x * crown_r * 1.05, d.y * crown_h * 0.9, d.z * crown_r * 1.05)
				b.blob("plain", p, Vector3(0.09, 0.09, 0.09), Color(0.78, 0.12, 0.08, 1.0))
	else:
		for ci in centers.size():
			if ci > (4 if lod == 1 else 2):
				break
			var c := centers[ci].lerp(canopy_c, 0.25)
			var r := Vector3(crown_r * 0.75, crown_h * 0.62, crown_r * 0.75)
			var col := dark.lerp(light, 0.35)
			if lod == 2:
				# Lower the crown onto the missing trunk's place a little less.
				b.blob("blob", c, r * (1.05 if ci == 0 else 0.95), col, rng, 0.12, 1 if ci == 0 else 0)
			else:
				b.blob("blob", c, r, col, rng, 0.12, 1)


static func _pine(b: MeshBuilder, rng: RandomNumberGenerator, lod: int) -> void:
	var bark_col := Color(0.32, 0.22, 0.16)
	var height := rng.randf_range(8.0, 11.0)
	var base_r := rng.randf_range(2.0, 2.6)
	_limb(b, Vector3(0, -0.4, 0), Vector3(0, height * 0.92, 0), 0.3, 0.08, bark_col)
	var tiers := 6 if lod == 0 else (4 if lod == 1 else 3)
	var dark := Color(0.04, 0.13, 0.06)
	var light := Color(0.14, 0.3, 0.12)
	var segs := 11 if lod == 0 else (7 if lod == 1 else 5)
	for t in tiers:
		var f := float(t) / float(tiers)
		var y0 := lerpf(1.6, height * 0.78, f)
		var r := base_r * (1.0 - f * 0.78) * rng.randf_range(0.92, 1.08)
		var th := (height - 1.6) / float(tiers) * 1.7
		var tip := Vector3(rng.randf_range(-0.1, 0.1), y0 + th, rng.randf_range(-0.1, 0.1))
		var ring: Array[Vector3] = []
		for i in segs:
			var a := TAU * float(i) / float(segs) + float(t) * 0.4
			var rr := r * (1.0 if i % 2 == 0 else 0.78) * rng.randf_range(0.9, 1.1)
			ring.append(Vector3(cos(a) * rr, y0 - (0.35 if i % 2 == 0 else 0.0) + rng.randf_range(-0.1, 0.1), sin(a) * rr))
		var inner: Array[Vector3] = []
		for i in segs:
			inner.append(ring[i] * Vector3(0.45, 1.0, 0.45) + Vector3(0, 0.35, 0))
		for i in segs:
			var p0 := ring[i]
			var p1 := ring[(i + 1) % segs]
			var n0 := (Vector3(p0.x, r * 0.8, p0.z)).normalized()
			var n1 := (Vector3(p1.x, r * 0.8, p1.z)).normalized()
			var nt := Vector3.UP
			var ct := light
			ct.a = 1.0
			var cb := dark
			cb.a = 0.55
			var i0 := b.vert("needle", tip, nt, ct, Vector2(0.5, 0))
			var i1 := b.vert("needle", p0, n0, cb.lerp(light, 0.3), Vector2(0, 1))
			var i2 := b.vert("needle", p1, n1, cb.lerp(light, 0.3), Vector2(1, 1))
			b.tri_idx("needle", i0, i2, i1)
			# Underside skirt towards the trunk: every corner gets an outward-down
			# normal (opposite normals on one triangle interpolate through zero
			# and normalise to NaN: black pixels that glow/DOF spread into discs).
			var d0 := Vector3(p0.x, -0.3 * r, p0.z).normalized()
			var d1 := Vector3(p1.x, -0.3 * r, p1.z).normalized()
			var u0 := b.vert("needle", inner[i], d0, cb, Vector2(0, 0))
			var u1 := b.vert("needle", inner[(i + 1) % segs], d1, cb, Vector2(1, 0))
			var j1 := b.vert("needle", p0, d0, cb, Vector2(0, 1))
			var j2 := b.vert("needle", p1, d1, cb, Vector2(1, 1))
			b.tri_idx("needle", j1, j2, u1)
			b.tri_idx("needle", j1, u1, u0)


# --- small nature -------------------------------------------------------------

static func bush(variant: int, lod := 0) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 900 + variant
	var b := MeshBuilder.new()
	var dark := Color(0.12, 0.26, 0.07)
	var light := Color(0.38, 0.56, 0.15)
	if variant == 1:
		dark = Color(0.1, 0.22, 0.1)
		light = Color(0.3, 0.48, 0.2)
	elif variant == 2:
		dark = Color(0.18, 0.28, 0.06)
		light = Color(0.52, 0.62, 0.18)
	var cc := Vector3(0, 0.55, 0)
	for i in 4:
		var c := Vector3(rng.randf_range(-0.5, 0.5), rng.randf_range(0.35, 0.75), rng.randf_range(-0.5, 0.5))
		if lod == 0:
			_cluster(b, c, Vector3(0.75, 0.55, 0.75), 16, 0.8, cc, dark, light, rng)
		else:
			b.blob("blob", c, Vector3(0.75, 0.55, 0.75), dark.lerp(light, 0.5), rng, 0.15, 1)
	if variant == 2 and lod == 0:
		# Flowering bush (wild rose).
		for i in 14:
			var d := Vector3(rng.randf_range(-1, 1), rng.randf_range(0.1, 1), rng.randf_range(-1, 1)).normalized()
			b.blob("plain", cc + d * Vector3(0.95, 0.65, 0.95), Vector3(0.07, 0.05, 0.07), Color(0.95, 0.55, 0.7, 1.0))
	var m := materials()
	return b.commit({"leaf": m["leaf"], "blob": m["blob"], "plain": m["plain"]})


static func rock(variant: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 500 + variant
	var b := MeshBuilder.new()
	var col := Color(0.6, 0.58, 0.54) if variant != 2 else Color(0.55, 0.52, 0.47)
	b.blob("rock", Vector3(0, 0.15, 0), Vector3(1.0, 0.6, 0.8) * rng.randf_range(0.8, 1.2), col, rng, 0.22, 2)
	if variant == 1:
		b.blob("rock", Vector3(0.7, 0.05, 0.4), Vector3(0.5, 0.35, 0.45), col, rng, 0.25, 1)
	var m := materials()
	return b.commit({"rock": m["rock"]})


## Grass clump: `blades` tapered, slightly curved blades in a small radius.
## `widen` scales the blade width (fewer, wider blades for the far LOD keep the cover).
static func grass_clump(blades: int, height: float, radius: float, seed_i := 1, widen := 1.0) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_i
	var st := MeshBuilder.new()
	for i in blades:
		var a := rng.randf_range(0.0, TAU)
		var r := sqrt(rng.randf()) * radius
		var base := Vector3(cos(a) * r, 0, sin(a) * r)
		var h := height * rng.randf_range(0.6, 1.15)
		var w := rng.randf_range(0.035, 0.06) * widen
		var lean_dir := Vector3(cos(a), 0, sin(a)) * rng.randf_range(0.0, 0.12) + Vector3(rng.randf_range(-0.2, 0.2), 0, rng.randf_range(-0.2, 0.2))
		var face := rng.randf_range(0.0, TAU)
		var side := Vector3(cos(face), 0, sin(face)) * w * 0.5
		var mid := base + Vector3(0, h * 0.55, 0) + lean_dir * h * 0.25
		var tip := base + Vector3(0, h, 0) + lean_dir * h * 0.8
		var n := side.cross(Vector3.UP).normalized()
		var c := Color(1, 1, 1, 1)
		var i0 := st.vert("grass", base - side, n, c, Vector2(0, 0))
		var i1 := st.vert("grass", base + side, n, c, Vector2(1, 0))
		var i2 := st.vert("grass", mid + side * 0.7, n, c, Vector2(1, 0.5))
		var i3 := st.vert("grass", mid - side * 0.7, n, c, Vector2(0, 0.5))
		var i4 := st.vert("grass", tip, n, c, Vector2(0.5, 1))
		st.tri_idx("grass", i0, i1, i2)
		st.tri_idx("grass", i0, i2, i3)
		st.tri_idx("grass", i3, i2, i4)
	return st.commit()


## Flowers: 0 daisy, 1 poppy, 2 lavender, 3 buttercup, 4 cornflower.
## `far`: the distant LOD (same heads and colours, a few flat petals
## instead of a petal fan and a round centre: ~1/6 of the triangles).
## A small clump of wild flowers. Heads sit among the grass tips (the grass
## is ~0.25-0.4 m), muted colours, petals cupped upwards so from above they
## read as small blooms rather than flat discs.
static func flower(kind: int, lod := 0) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7000 + kind
	var b := MeshBuilder.new()
	var stem := Color(0.2, 0.36, 0.12)
	var heads := 3
	var petal := Color(0.9, 0.88, 0.8)        # daisy: cream, not pure white
	var center := Color(0.86, 0.68, 0.18)
	var h := 0.31
	var size := 0.065
	match kind:
		1:
			petal = Color(0.74, 0.17, 0.11)   # poppy
			center = Color(0.12, 0.1, 0.08)
			h = 0.36
			size = 0.07
			heads = 2
		2:
			heads = 7
			h = 0.38
		3:
			petal = Color(0.9, 0.76, 0.24)    # buttercup
			center = Color(0.8, 0.55, 0.1)
			size = 0.045
			heads = 4
			h = 0.3
		4:
			petal = Color(0.44, 0.52, 0.84)   # cornflower
			center = Color(0.24, 0.26, 0.5)
			size = 0.05
			heads = 3
			h = 0.32
	for i in heads:
		var a := rng.randf_range(0.0, TAU)
		var r := rng.randf_range(0.0, 0.14 if kind != 2 else 0.12)
		var base := Vector3(cos(a) * r, 0, sin(a) * r)
		var hh := h * rng.randf_range(0.7, 1.12)
		var lean := Vector3(rng.randf_range(-0.07, 0.07), 0, rng.randf_range(-0.07, 0.07)) + base * 0.5
		var top := base + Vector3(0, hh, 0) + lean
		var side := Vector3(0.01, 0, 0.01)
		b.quad("f", base - side + Vector3(0, 0, 0), base + side, top + side * 0.5, top - side * 0.5, stem)
		if lod > 0:
			# Light far version: the same heads as three cupped petals (or two
			# crossed tufts), no flat squares.
			if kind == 2:
				var sp := base.lerp(top, 0.8)
				var lc := Color(0.5, 0.4, 0.7)
				b.quad("f", sp + Vector3(-0.03, 0.08, 0), sp + Vector3(0.03, 0.08, 0), sp + Vector3(0.03, -0.08, 0), sp + Vector3(-0.03, -0.08, 0), lc)
				b.quad("f", sp + Vector3(0, 0.08, -0.03), sp + Vector3(0, 0.08, 0.03), sp + Vector3(0, -0.08, 0.03), sp + Vector3(0, -0.08, -0.03), lc)
			else:
				for k in 3:
					var pa := TAU * float(k) / 3.0 + rng.randf()
					var d := Vector3(cos(pa), 0.55, sin(pa))
					var pd := Vector3(-sin(pa), 0, cos(pa)) * size * 0.8
					b.tri("f", top, top + d * size * 1.8 + pd, top + d * size * 1.8 - pd, petal)
			continue
		if kind == 2:
			# Lavender spike: stacked purple tufts.
			for k in 6:
				var t := 0.55 + float(k) * 0.08
				var p := base.lerp(top, t)
				var c := Color(0.56, 0.46, 0.74).lerp(Color(0.42, 0.33, 0.62), float(k) / 6.0)
				var s := 0.036 * (1.0 - float(k) * 0.1)
				b.quad("f", p + Vector3(-s, s, 0), p + Vector3(s, s, 0), p + Vector3(s, -s, 0), p + Vector3(-s, -s, 0), c)
				b.quad("f", p + Vector3(0, s, -s), p + Vector3(0, s, s), p + Vector3(0, -s, s), p + Vector3(0, -s, -s), c)
		else:
			var petals := 8 if kind == 0 else 5
			for k in petals:
				var pa := TAU * float(k) / float(petals) + rng.randf()
				var d := Vector3(cos(pa), 0.55, sin(pa))
				var pd := Vector3(-sin(pa), 0, cos(pa)) * size * 0.45
				var pc := petal * rng.randf_range(0.92, 1.05)
				b.tri("f", top, top + d * size + pd, top + d * size * 1.6, pc)
				b.tri("f", top, top + d * size * 1.6, top + d * size - pd, pc)
			b.blob("f", top + Vector3(0, 0.01, 0), Vector3(size * 0.35, size * 0.2, size * 0.35), center)
	return b.commit()


## Reed/cattail clump for shorelines.
static func reeds(seed_i: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_i
	var b := MeshBuilder.new()
	for i in 12:
		var a := rng.randf_range(0.0, TAU)
		var r := rng.randf_range(0.0, 0.35)
		var base := Vector3(cos(a) * r, 0, sin(a) * r)
		var h := rng.randf_range(0.9, 1.6)
		var lean := Vector3(rng.randf_range(-0.2, 0.2), 0, rng.randf_range(-0.2, 0.2))
		var top := base + Vector3(0, h, 0) + lean
		var w := 0.03
		var side := Vector3(cos(a + 1.5), 0, sin(a + 1.5)) * w
		var col := Color(0.35, 0.5, 0.18).lerp(Color(0.6, 0.62, 0.3), rng.randf())
		b.quad("f", base - side, base + side, top + side * 0.2, top - side * 0.2, col)
		if i % 4 == 0:
			var p := base.lerp(top, 0.8)
			b.cylinder("f", p, 0.035, 0.035, 0.22, 5, Color(0.36, 0.22, 0.12), true, true)
	return b.commit()



## Leaf-cluster card from ASSETS' tiling foliage texture: a crop masked to a
## soft, ragged round clump; colour reduced to shading (vertex colours give the
## hue). null when the texture is missing.
static func _asset_leaf_texture() -> ImageTexture:
	var src := ViewMaterials.load_image("foliage", "albedo")
	if src == null:
		return null
	src = src.duplicate() as Image
	src.clear_mipmaps()
	src.convert(Image.FORMAT_RGBA8)
	var cs := mini(src.get_width(), src.get_height()) / 2
	var crop := src.get_region(Rect2i(src.get_width() / 4, src.get_height() / 4, cs, cs))
	var s := 256
	crop.resize(s, s, Image.INTERPOLATE_LANCZOS)
	var data := crop.get_data()
	var out := PackedByteArray()
	out.resize(s * s * 4)
	# Mean luminance of the opaque texels, to normalise shading around ~0.9.
	var sum := 0.0
	var cnt := 0
	for i in s * s:
		if data[i * 4 + 3] > 128:
			sum += (0.3 * data[i * 4] + 0.59 * data[i * 4 + 1] + 0.11 * data[i * 4 + 2]) / 255.0
			cnt += 1
	var mean := sum / float(maxi(cnt, 1))
	for y in s:
		for x in s:
			var i := (y * s + x) * 4
			var u := (float(x) + 0.5) / float(s) - 0.5
			var v := (float(y) + 0.5) / float(s) - 0.5
			var r := sqrt(u * u + v * v)
			var ang := atan2(v, u)
			var edge := 0.43 + 0.05 * sin(ang * 5.0) + 0.03 * sin(ang * 11.0 + 1.3)
			var mask := clampf((edge - r) / 0.06, 0.0, 1.0)
			var lum := (0.3 * data[i] + 0.59 * data[i + 1] + 0.11 * data[i + 2]) / 255.0
			var shade := clampf(lum / maxf(mean, 0.05) * 0.88 * (1.0 - r * 0.5), 0.0, 1.0)
			var g := int(shade * 255.0)
			out[i] = g
			out[i + 1] = g
			out[i + 2] = g
			out[i + 3] = int(float(data[i + 3]) * mask)
	var img := Image.create_from_data(s, s, false, Image.FORMAT_RGBA8, out)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)
