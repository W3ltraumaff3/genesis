class_name PersonKit
extends RefCounted
## Low-poly villager parts (ArrayMesh, white with shading in vertex colour so a
## per-instance tint colours them) and the appearance table: skin, hair,
## clothing palettes per profession, hair styles and hats.

static var _meshes: Dictionary = {}
static var _material: ShaderMaterial

const SKIN := [Color(0.98, 0.82, 0.7), Color(0.94, 0.75, 0.6), Color(0.86, 0.64, 0.48), Color(0.72, 0.5, 0.36), Color(0.55, 0.37, 0.26), Color(0.98, 0.86, 0.76)]
const HAIR := [Color(0.18, 0.12, 0.08), Color(0.35, 0.22, 0.12), Color(0.55, 0.36, 0.18), Color(0.85, 0.68, 0.38), Color(0.62, 0.25, 0.12), Color(0.1, 0.08, 0.07)]
const SCARVES := [Color(0.75, 0.25, 0.2), Color(0.3, 0.45, 0.7), Color(0.88, 0.76, 0.4), Color(0.42, 0.56, 0.36), Color(0.92, 0.9, 0.84)]
const GREY_HAIR := [Color(0.78, 0.76, 0.74), Color(0.62, 0.6, 0.58), Color(0.9, 0.9, 0.88)]
## Profession -> [tops], [bottoms], hat ("" none, straw, cap, hood), apron colour or null.
const STYLE := {
	"farmer": [[Color(0.72, 0.58, 0.32), Color(0.55, 0.6, 0.35), Color(0.8, 0.72, 0.55)], [Color(0.42, 0.32, 0.22), Color(0.35, 0.38, 0.45)], "straw", null],
	"woodcutter": [[Color(0.32, 0.45, 0.25), Color(0.6, 0.25, 0.18)], [Color(0.35, 0.28, 0.2)], "cap", null],
	"builder": [[Color(0.68, 0.5, 0.32), Color(0.55, 0.45, 0.4)], [Color(0.4, 0.33, 0.26)], "cap", Color(0.5, 0.35, 0.2)],
	"miner": [[Color(0.45, 0.45, 0.48), Color(0.4, 0.36, 0.32)], [Color(0.3, 0.28, 0.26)], "hood", null],
	"craftsman": [[Color(0.6, 0.35, 0.2), Color(0.45, 0.5, 0.55)], [Color(0.35, 0.3, 0.25)], "", Color(0.45, 0.3, 0.18)],
	"merchant": [[Color(0.22, 0.35, 0.65), Color(0.6, 0.15, 0.15), Color(0.5, 0.25, 0.5)], [Color(0.3, 0.25, 0.22)], "cap", null],
	"baker": [[Color(0.92, 0.88, 0.8)], [Color(0.45, 0.38, 0.3)], "cap", Color(0.97, 0.96, 0.92)],
	"healer": [[Color(0.35, 0.52, 0.35), Color(0.45, 0.55, 0.4)], [Color(0.35, 0.45, 0.32)], "hood", null],
	"priest": [[Color(0.92, 0.9, 0.84)], [Color(0.92, 0.9, 0.84)], "", null],
	"teacher": [[Color(0.2, 0.25, 0.42), Color(0.4, 0.2, 0.2)], [Color(0.25, 0.25, 0.3)], "", null],
	"": [[Color(0.72, 0.2, 0.15), Color(0.25, 0.4, 0.68), Color(0.85, 0.75, 0.45), Color(0.35, 0.55, 0.3), Color(0.6, 0.35, 0.55), Color(0.9, 0.85, 0.75)], [Color(0.4, 0.3, 0.22), Color(0.3, 0.3, 0.35), Color(0.45, 0.38, 0.28)], "", null],
}


static func material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = ViewMaterials.shader("person")
	return _material


static func mesh(name: String) -> ArrayMesh:
	if _meshes.has(name):
		return _meshes[name]
	var b := MeshBuilder.new()
	var w := Color(1, 1, 1, 1)
	match name:
		"torso":
			# Waist (y 0) to shoulders (0.58), oval cross-section.
			_tube(b, [Vector2(0.0, 0.16), Vector2(0.18, 0.165), Vector2(0.42, 0.2), Vector2(0.55, 0.19), Vector2(0.6, 0.08)], 0.72, w)
			b.cylinder("p", Vector3(0, 0.0, 0), 0.17, 0.17, 0.06, 10, Color(0.45, 0.4, 0.35, 1), false, true)
		"hips":
			_tube(b, [Vector2(-0.12, 0.15), Vector2(0.02, 0.165)], 0.75, w)
		"skirt":
			_tube(b, [Vector2(-0.9, 0.3), Vector2(-0.5, 0.25), Vector2(-0.1, 0.18), Vector2(0.02, 0.165)], 0.85, w)
		"hem":
			_tube(b, [Vector2(-0.32, 0.22), Vector2(-0.1, 0.18), Vector2(0.02, 0.165)], 0.8, w)
		"robe":
			_tube(b, [Vector2(-0.98, 0.3), Vector2(-0.5, 0.24), Vector2(0.02, 0.17)], 0.85, w)
		"apron":
			b.quad("p", Vector3(-0.15, 0.25, 0.135), Vector3(0.15, 0.25, 0.135), Vector3(0.21, -0.62, 0.21), Vector3(-0.21, -0.62, 0.21), w)
			b.quad("p", Vector3(-0.15, 0.25, 0.13), Vector3(-0.21, -0.62, 0.2), Vector3(0.21, -0.62, 0.2), Vector3(0.15, 0.25, 0.13), w)
		"leg":
			# Hip pivot at 0; foot at -0.85.
			b.cylinder("p", Vector3(0, -0.8, 0), 0.06, 0.085, 0.8, 8, w, true, true)
			b.blob("p", Vector3(0, -0.82, 0.05), Vector3(0.065, 0.05, 0.12), Color(0.3, 0.28, 0.26, 1))
		"arm":
			# Shoulder pivot at 0; wrist at -0.58.
			b.cylinder("p", Vector3(0, -0.58, 0), 0.042, 0.058, 0.6, 7, w, true, true)
			b.blob("p", Vector3(0, 0, 0), Vector3(0.065, 0.065, 0.065), w)
		"hand":
			b.blob("p", Vector3(0, 0, 0), Vector3(0.045, 0.06, 0.035), w)
		"head":
			b.blob("p", Vector3(0, 0.12, 0), Vector3(0.115, 0.135, 0.12), w, null, 0.0, 2)
			b.blob("p", Vector3(0, 0.1, 0.115), Vector3(0.022, 0.03, 0.03), Color(0.95, 0.85, 0.82, 1))
			b.cylinder("p", Vector3(0, -0.04, 0), 0.05, 0.05, 0.08, 6, w, false, true)
			# Face: eyes, brows, rosy cheeks and a small smile (vertex colours
			# multiply the skin tint).
			for sx in [-1.0, 1.0]:
				b.blob("p", Vector3(sx * 0.042, 0.142, 0.106), Vector3(0.015, 0.019, 0.01), Color(0.08, 0.06, 0.06, 1))
				b.blob("p", Vector3(sx * 0.038, 0.148, 0.114), Vector3(0.005, 0.005, 0.004), Color(1, 1, 1, 1))
				b.obox("p", Vector3(sx * 0.044, 0.178, 0.104), Vector3(0.04, 0.009, 0.01), Color(0.25, 0.17, 0.12, 1), sx * 0.15, 0.0, -sx * 0.18)
				b.blob("p", Vector3(sx * 0.068, 0.098, 0.088), Vector3(0.024, 0.016, 0.012), Color(1.0, 0.72, 0.72, 1))
			b.blob("p", Vector3(0, 0.07, 0.112), Vector3(0.028, 0.009, 0.01), Color(0.62, 0.3, 0.3, 1))
		"head_far":
			b.blob("p", Vector3(0, 0.12, 0), Vector3(0.115, 0.135, 0.12), w, null, 0.0, 1)
			b.cylinder("p", Vector3(0, -0.04, 0), 0.05, 0.05, 0.08, 6, w, false, true)
		"hair_ponytail":
			b.blob("p", Vector3(0, 0.15, -0.01), Vector3(0.126, 0.122, 0.132), w, null, 0.0, 2)
			b.blob("p", Vector3(0, 0.16, -0.13), Vector3(0.045, 0.045, 0.045), w)
			b.blob("p", Vector3(0, 0.02, -0.16), Vector3(0.05, 0.16, 0.05), w)
		"hair_curly":
			b.blob("p", Vector3(0, 0.15, -0.01), Vector3(0.125, 0.12, 0.13), w, null, 0.0, 2)
			for i in 14:
				var a := TAU * float(i) / 14.0
				b.blob("p", Vector3(cos(a) * 0.115, 0.17 + sin(a * 2.0) * 0.03, sin(a) * 0.12 - 0.02), Vector3(0.045, 0.045, 0.045), w)
		"hair_short":
			b.blob("p", Vector3(0, 0.15, -0.01), Vector3(0.125, 0.12, 0.13), w, null, 0.0, 2)
		"hair_long":
			b.blob("p", Vector3(0, 0.15, -0.01), Vector3(0.127, 0.125, 0.132), w, null, 0.0, 2)
			b.blob("p", Vector3(0, 0.02, -0.07), Vector3(0.12, 0.2, 0.08), w)
		"hair_bun":
			b.blob("p", Vector3(0, 0.15, -0.01), Vector3(0.126, 0.12, 0.13), w, null, 0.0, 2)
			b.blob("p", Vector3(0, 0.2, -0.13), Vector3(0.07, 0.07, 0.07), w)
		"hair_braid":
			b.blob("p", Vector3(0, 0.15, -0.01), Vector3(0.127, 0.123, 0.132), w, null, 0.0, 2)
			for i in 4:
				b.blob("p", Vector3(0, 0.04 - float(i) * 0.08, -0.12 - float(i) * 0.01), Vector3(0.04, 0.05, 0.04), w)
		"beard":
			b.blob("p", Vector3(0, 0.04, 0.07), Vector3(0.09, 0.08, 0.07), w)
		"hat_straw":
			b.cylinder("p", Vector3(0, 0.22, 0), 0.26, 0.24, 0.025, 14, w, true, true)
			b.cylinder("p", Vector3(0, 0.22, 0), 0.12, 0.1, 0.12, 10, w, true, true)
			b.cylinder("p", Vector3(0, 0.25, 0), 0.122, 0.122, 0.03, 10, Color(0.55, 0.2, 0.15, 1), false, true)
		"hat_cap":
			b.blob("p", Vector3(0, 0.22, -0.01), Vector3(0.135, 0.08, 0.14), w)
			b.blob("p", Vector3(0.0, 0.25, -0.08), Vector3(0.07, 0.07, 0.07), w)
		"hat_hood":
			b.blob("p", Vector3(0, 0.14, -0.02), Vector3(0.15, 0.17, 0.155), w, null, 0.0, 2)
			b.cylinder("p", Vector3(0, -0.06, -0.02), 0.2, 0.15, 0.1, 10, w, false, true)
		"hat_scarf":
			b.blob("p", Vector3(0, 0.16, -0.015), Vector3(0.135, 0.13, 0.14), w, null, 0.0, 2)
			b.blob("p", Vector3(0, 0.08, -0.14), Vector3(0.05, 0.04, 0.04), w)
			b.quad("p", Vector3(-0.05, 0.08, -0.15), Vector3(0.05, 0.08, -0.15), Vector3(0.07, -0.05, -0.17), Vector3(-0.07, -0.05, -0.17), w)
		"hat_toque":
			b.cylinder("p", Vector3(0, 0.2, 0), 0.125, 0.15, 0.16, 12, w, true, true)
			b.blob("p", Vector3(0, 0.38, 0), Vector3(0.16, 0.06, 0.16), w)
		"tool_cane":
			b.cylinder("p", Vector3(0, -0.85, 0.08), 0.018, 0.018, 0.9, 5, Color(0.42, 0.3, 0.2, 1))
			b.beam("p", Vector3(0, 0.05, 0.08), Vector3(0, 0.05, -0.04), 0.03, Color(0.42, 0.3, 0.2, 1))
		"carry_logs":
			for i in 3:
				var o := Vector3((float(i) - 1.0) * 0.09, float(i % 2) * 0.07, 0)
				b.beam("p", o + Vector3(0, 0, -0.55), o + Vector3(0, 0, 0.55), 0.09, Color(0.58, 0.42, 0.26, 1).darkened(float(i) * 0.08))
		"carry_stone":
			b.blob("p", Vector3(0, 0, 0), Vector3(0.2, 0.15, 0.17), Color(0.66, 0.64, 0.6, 1))
		"carry_sack":
			b.blob("p", Vector3(0, 0, 0), Vector3(0.2, 0.25, 0.16), Color(0.86, 0.8, 0.62, 1))
			b.blob("p", Vector3(0, 0.24, 0), Vector3(0.06, 0.05, 0.06), Color(0.7, 0.62, 0.45, 1))
		"baby_bundle":
			b.blob("p", Vector3(0, 0, 0), Vector3(0.1, 0.09, 0.17), Color(0.95, 0.93, 0.85, 1))
			b.blob("p", Vector3(0, 0.03, 0.15), Vector3(0.06, 0.06, 0.06), Color(0.98, 0.84, 0.72, 1))
		"tool_hoe":
			b.cylinder("p", Vector3(0, -0.4, 0), 0.02, 0.02, 1.5, 5, Color(0.55, 0.4, 0.25, 1))
			b.box("p", Vector3(-0.02, -0.45, 0.0), Vector3(0.02, -0.4, 0.2), Color(0.45, 0.45, 0.48, 1))
		"tool_axe":
			b.cylinder("p", Vector3(0, -0.15, 0), 0.022, 0.022, 0.8, 5, Color(0.55, 0.4, 0.25, 1))
			b.box("p", Vector3(-0.015, 0.5, 0.0), Vector3(0.015, 0.65, 0.16), Color(0.55, 0.55, 0.58, 1))
		"tool_pick":
			b.cylinder("p", Vector3(0, -0.15, 0), 0.022, 0.022, 0.85, 5, Color(0.55, 0.4, 0.25, 1))
			b.beam("p", Vector3(0, 0.62, -0.22), Vector3(0, 0.66, 0.22), 0.03, Color(0.45, 0.45, 0.48, 1))
		"tool_hammer":
			b.cylinder("p", Vector3(0, -0.1, 0), 0.018, 0.018, 0.4, 5, Color(0.55, 0.4, 0.25, 1))
			b.box("p", Vector3(-0.04, 0.26, -0.03), Vector3(0.04, 0.33, 0.09), Color(0.4, 0.4, 0.42, 1))
		"tool_crate":
			b.box("p", Vector3(-0.2, -0.17, -0.15), Vector3(0.2, 0.17, 0.15), Color(0.68, 0.5, 0.3, 1))
			b.box("p", Vector3(-0.21, -0.03, -0.16), Vector3(0.21, 0.03, 0.16), Color(0.5, 0.36, 0.2, 1))
		"tool_basket":
			b.cylinder("p", Vector3(0, -0.12, 0), 0.1, 0.14, 0.14, 8, Color(0.72, 0.56, 0.32, 1), true, true)
			b.blob("p", Vector3(0, 0.03, 0), Vector3(0.1, 0.04, 0.1), Color(0.8, 0.2, 0.15, 1))
	var m := b.commit()
	if m.get_surface_count() > 0:
		m.surface_set_material(0, material())
	_meshes[name] = m
	return m


## Lathe: profile of (y, radius) points around Y with an oval (z-scaled) section.
static func _tube(b: MeshBuilder, prof: Array, zscale: float, col: Color) -> void:
	var segs := 10
	for k in prof.size() - 1:
		var p0: Vector2 = prof[k]
		var p1: Vector2 = prof[k + 1]
		for i in segs:
			var a0 := TAU * float(i) / float(segs)
			var a1 := TAU * float(i + 1) / float(segs)
			var d0 := Vector3(cos(a0), 0, sin(a0) * zscale)
			var d1 := Vector3(cos(a1), 0, sin(a1) * zscale)
			var v00 := d0 * p0.y + Vector3(0, p0.x, 0)
			var v01 := d1 * p0.y + Vector3(0, p0.x, 0)
			var v10 := d0 * p1.y + Vector3(0, p1.x, 0)
			var v11 := d1 * p1.y + Vector3(0, p1.x, 0)
			var n0 := Vector3(cos(a0), (p0.y - p1.y) / maxf(p1.x - p0.x, 0.01) * 0.5, sin(a0)).normalized()
			var n1 := Vector3(cos(a1), (p0.y - p1.y) / maxf(p1.x - p0.x, 0.01) * 0.5, sin(a1)).normalized()
			var ao0 := Color(col.r, col.g, col.b, 0.75 + 0.25 * clampf(p0.x + 0.5, 0.0, 1.0))
			var ao1 := Color(col.r, col.g, col.b, 0.75 + 0.25 * clampf(p1.x + 0.5, 0.0, 1.0))
			var i0 := b.vert("p", v10, n0, ao1, Vector2.ZERO)
			var i1 := b.vert("p", v11, n1, ao1, Vector2.ZERO)
			var i2 := b.vert("p", v01, n1, ao0, Vector2.ZERO)
			var i3 := b.vert("p", v00, n0, ao0, Vector2.ZERO)
			b.tri_idx("p", i0, i2, i1)
			b.tri_idx("p", i0, i3, i2)
	var top: Vector2 = prof[prof.size() - 1]
	b.cylinder("p", Vector3(0, top.x - 0.001, 0), top.y, top.y, 0.002, segs, col, true, false)


## Deterministic appearance for a person.
static func appearance(p: Person) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = p.appearance_seed
	var style: Array = STYLE.get(p.profession, STYLE[""])
	var tops: Array = style[0]
	var bottoms: Array = style[1]
	var female := p.sex == Person.Sex.FEMALE
	var elder := p.stage == Person.Stage.ELDER
	var hair_c: Color = (GREY_HAIR if elder else HAIR)[rng.randi_range(0, (GREY_HAIR if elder else HAIR).size() - 1)]
	var hair: String = ["hair_short", "hair_short", "hair_curly"][rng.randi_range(0, 2)]
	if female:
		hair = ["hair_long", "hair_bun", "hair_braid", "hair_ponytail", "hair_curly"][rng.randi_range(0, 4)]
	elif rng.randf() < (0.4 if elder else 0.12):
		hair = ""
	var hat: String = style[2]
	if hat != "" and rng.randf() < 0.3:
		hat = ""
	if hat == "" and female and rng.randf() < 0.3:
		hat = "hat_scarf" if rng.randf() < 0.6 else "hat_hood"
	if p.profession == "baker":
		hat = "hat_toque"
	elif p.profession == "farmer" and female and hat == "hat_straw" and rng.randf() < 0.5:
		hat = "hat_scarf"
	elif hat != "" and not hat.begins_with("hat_"):
		hat = "hat_" + hat
	var top: Color = tops[rng.randi_range(0, tops.size() - 1)]
	var bottom: Color = bottoms[rng.randi_range(0, bottoms.size() - 1)]
	top = top.lerp(Color(rng.randf(), rng.randf(), rng.randf()), 0.08)
	var scale := 1.0
	match p.stage:
		Person.Stage.BABY: scale = 0.36
		Person.Stage.CHILD: scale = 0.6
		Person.Stage.TEEN: scale = 0.86
		Person.Stage.ELDER: scale = 0.97
	var lower := "skirt" if female else "hem"
	if p.profession == "priest" or p.profession == "healer":
		lower = "robe"
	return {
		"skin": SKIN[rng.randi_range(0, SKIN.size() - 1)],
		"hair": hair, "hair_color": hair_c, "hat": hat,
		"hat_color": Color(0.88, 0.75, 0.42) if hat == "hat_straw" else (Color(0.97, 0.96, 0.92) if hat == "hat_toque" else (SCARVES[rng.randi_range(0, SCARVES.size() - 1)] if hat == "hat_scarf" else top.darkened(0.25))),
		"cane": elder and rng.randf() < 0.6,
		"top": top, "bottom": bottom if not female else top.lerp(bottom, 0.5).darkened(0.1),
		"lower": lower, "apron": style[3],
		"beard": not female and p.stage >= Person.Stage.ADULT and rng.randf() < 0.35,
		"scale": scale * rng.randf_range(0.95, 1.05),
		"width": rng.randf_range(0.92, 1.12),
		"head_scale": 1.32 if p.stage <= Person.Stage.CHILD else 1.12,
	}
