class_name ViewMaterials
extends RefCounted
## Shared textures and materials for the valley view. Everything is created
## once and reused; procedural fallbacks are used whenever an asset texture
## (res://assets/textures/<name>/albedo.png ...) is missing.

const TEX_DIR := "res://assets/textures"
const SHADER_DIR := "res://src/shaders"

static var _noise: Texture2D
static var _noise_normal: Texture2D
static var _cache: Dictionary = {}
static var _building: Dictionary = {}
## Materials whose `night` uniform follows the day cycle.
static var _night_materials: Array[ShaderMaterial] = []
static var night := 0.0


## Seamless tiling value noise (R = fbm, G = cellular-ish, B = fine, A = 1).
static func noise_texture() -> Texture2D:
	if _noise != null:
		return _noise
	var size := 256
	var a := FastNoiseLite.new()
	a.seed = 11
	a.frequency = 0.02
	a.fractal_octaves = 5
	var b := FastNoiseLite.new()
	b.seed = 23
	b.noise_type = FastNoiseLite.TYPE_CELLULAR
	b.frequency = 0.03
	b.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB
	var c := FastNoiseLite.new()
	c.seed = 37
	c.frequency = 0.09
	c.fractal_octaves = 2
	var ia := a.get_seamless_image(size, size, false, false, 0.1, true)
	var ib := b.get_seamless_image(size, size, false, false, 0.1, true)
	var ic := c.get_seamless_image(size, size, false, false, 0.1, true)
	ia.convert(Image.FORMAT_L8)
	ib.convert(Image.FORMAT_L8)
	ic.convert(Image.FORMAT_L8)
	var ra := ia.get_data()
	var rb := ib.get_data()
	var rc := ic.get_data()
	var out := PackedByteArray()
	out.resize(size * size * 4)
	for i in size * size:
		out[i * 4] = ra[i]
		out[i * 4 + 1] = rb[i]
		out[i * 4 + 2] = rc[i]
		out[i * 4 + 3] = 255
	var img := Image.create_from_data(size, size, false, Image.FORMAT_RGBA8, out)
	img.generate_mipmaps()
	_noise = ImageTexture.create_from_image(img)
	return _noise


## Tiling normal map derived from fbm noise (for water and fallbacks).
static func noise_normal_texture() -> Texture2D:
	if _noise_normal != null:
		return _noise_normal
	var n := FastNoiseLite.new()
	n.seed = 5
	n.frequency = 0.035
	n.fractal_octaves = 4
	var img := n.get_seamless_image(256, 256, false, false, 0.1, true)
	img.convert(Image.FORMAT_RGBA8)
	img.bump_map_to_normal_map(6.0)
	img.generate_mipmaps()
	_noise_normal = ImageTexture.create_from_image(img)
	return _noise_normal


## Loads an asset image (imported or raw PNG); null when missing.
static func load_image(name: String, channel := "albedo") -> Image:
	var path := "%s/%s/%s.png" % [TEX_DIR, name, channel]
	var img: Image = null
	if ResourceLoader.exists(path):
		var tex := load(path) as Texture2D
		if tex != null:
			img = tex.get_image()
	elif FileAccess.file_exists(path):
		img = Image.load_from_file(ProjectSettings.globalize_path(path))
	if img == null or img.is_empty():
		return null
	if img.is_compressed():
		img.decompress()
	return img


static func has_texture(name: String) -> bool:
	var path := "%s/%s/albedo.png" % [TEX_DIR, name]
	return ResourceLoader.exists(path) or FileAccess.file_exists(path)


static func asset_texture(name: String, channel := "albedo") -> Texture2D:
	var key := name + "/" + channel
	if _cache.has(key):
		return _cache[key]
	var img := load_image(name, channel)
	var tex: Texture2D = null
	if img != null:
		if img.get_width() > 1024:
			img.resize(1024, 1024 * img.get_height() / img.get_width(), Image.INTERPOLATE_LANCZOS)
		img.convert(Image.FORMAT_RGBA8)
		img.generate_mipmaps()
		tex = ImageTexture.create_from_image(img)
	_cache[key] = tex
	return tex


static func shader(name: String) -> Shader:
	var key := "shader:" + name
	if not _cache.has(key):
		_cache[key] = load("%s/%s.gdshader" % [SHADER_DIR, name])
	return _cache[key]


## Foliage materials whose see-through fade follows the camera focus.
static var _foliage_materials: Array[ShaderMaterial] = []


static func register_foliage(m: ShaderMaterial) -> void:
	if not _foliage_materials.has(m):
		_foliage_materials.append(m)


static func set_focus(p: Vector3) -> void:
	for m in _foliage_materials:
		m.set_shader_parameter("focus_pos", p)


static var wetness := 0.0


static func set_wetness(v: float) -> void:
	if absf(v - wetness) < 0.005:
		return
	wetness = v
	for m in _night_materials:
		m.set_shader_parameter("wetness", v)


## Scales the wind of all foliage materials (base wind kept in metadata).
static func set_wind(factor: float) -> void:
	for m in _foliage_materials:
		if not m.has_meta("base_wind"):
			var b: Variant = m.get_shader_parameter("wind_strength")
			m.set_meta("base_wind", float(b) if b != null else 0.3)
		m.set_shader_parameter("wind_strength", float(m.get_meta("base_wind")) * factor)


static func register_night(m: ShaderMaterial) -> void:
	if not _night_materials.has(m):
		_night_materials.append(m)
	m.set_shader_parameter("night", night)


static func set_night(v: float) -> void:
	night = v
	for m in _night_materials:
		m.set_shader_parameter("night", v)


## Building kit materials by surface key (see BuildingKit). Kinds 15+ are the
## later eras (graphics.md §8): brick, dressed stone (ashlar), cast iron,
## concrete, steel, asphalt, slate, copper, paving, rail ballast.
const KINDS := {
	"plaster": 0, "timber": 1, "roof": 2, "stone": 3, "planks": 4, "thatch": 5,
	"cloth": 6, "glass": 7, "plain": 8, "cobble": 9, "metal": 10, "ember": 11, "rock": 13, "pool": 14,
	"brick": 15, "ashlar": 16, "iron": 17, "concrete": 18, "steel": 19, "asphalt": 20,
	"slate": 21, "copper": 22, "paving": 23, "ballast": 24, "lamp": 25, "crystal": 26, "mirror": 27, "falls": 28,
}
const KIND_TEXTURE := {
	"plaster": "plaster", "timber": "timber", "roof": "roof_tiles", "stone": "stone_wall",
	"planks": "wood_planks", "thatch": "thatch", "cobble": "cobblestone",
	"brick": "brick", "ashlar": "dressed_stone", "iron": "cast_iron", "concrete": "concrete",
	"steel": "steel_panel", "asphalt": "asphalt", "slate": "slate_roof", "copper": "copper_patina",
	"paving": "sidewalk_paving", "ballast": "rail_ballast",
}

## Facade materials: a wall kind with windows drawn by the shader on a grid
## of bays (UV2.y = bay width in metres) and floors (`floor_h`), so a tall
## building is a few quads and still shows hundreds of windows that light up
## at night (graphics.md §8). key -> [wall key, mode, floor_h, win (w, h, sill
## as fractions of bay and floor, pane size m), night colour].
## Modes: 1 punched windows, 2 ribbon windows, 3 curtain wall, 4 factory sash.
const FACADES := {
	"f_brick": ["brick", 1, 3.2, Vector4(0.46, 0.56, 0.24, 0.34), Color(1.0, 0.62, 0.28)],
	"f_plaster": ["plaster", 1, 3.2, Vector4(0.44, 0.56, 0.24, 0.34), Color(1.0, 0.64, 0.3)],
	"f_ashlar": ["ashlar", 1, 3.6, Vector4(0.42, 0.62, 0.2, 0.4), Color(1.0, 0.7, 0.36)],
	"f_concrete": ["concrete", 1, 3.0, Vector4(0.62, 0.5, 0.28, 0.6), Color(1.0, 0.72, 0.42)],
	"f_office": ["concrete", 2, 3.4, Vector4(0.9, 0.5, 0.3, 0.9), Color(0.82, 0.9, 1.0)],
	"f_glass": ["glass", 3, 3.6, Vector4(0.5, 0.82, 0.0, 1.5), Color(0.85, 0.92, 1.0)],
	"f_factory": ["brick", 4, 4.6, Vector4(0.66, 0.62, 0.2, 0.3), Color(1.0, 0.78, 0.45)],
}

## Metres covered by one texture repeat, and the palette colour the texture
## already represents (vertex tints are applied relative to it).
const KIND_SCALE := {"plaster": 3.0, "timber": 1.6, "roof": 6.5, "stone": 4.0, "planks": 3.0, "thatch": 3.0, "cobble": 2.5,
	"brick": 2.6, "ashlar": 3.2, "iron": 2.0, "concrete": 4.0, "steel": 3.0, "asphalt": 6.0, "slate": 3.0, "copper": 3.0,
	"paving": 5.0, "ballast": 2.5}
## Mean colour of each texture (vertex tints are applied relative to it).
const KIND_REF := {
	"plaster": Color(0.94, 0.86, 0.7), "timber": Color(0.26, 0.16, 0.1), "roof": Color(0.74, 0.37, 0.22),
	"stone": Color(0.71, 0.67, 0.59), "planks": Color(0.55, 0.4, 0.25), "thatch": Color(0.85, 0.7, 0.38),
	"cobble": Color(0.65, 0.62, 0.56),
	"brick": Color(0.6, 0.38, 0.22), "ashlar": Color(0.73, 0.69, 0.62), "iron": Color(0.26, 0.22, 0.18),
	"concrete": Color(0.59, 0.56, 0.5), "steel": Color(0.56, 0.57, 0.53), "asphalt": Color(0.35, 0.32, 0.29),
	"slate": Color(0.26, 0.27, 0.29), "copper": Color(0.49, 0.48, 0.32), "paving": Color(0.66, 0.61, 0.53),
	"ballast": Color(0.42, 0.36, 0.29),
}


static func _kind_material(sh: Shader, kind_key: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("kind", KINDS[kind_key])
	m.set_shader_parameter("noise_tex", noise_texture())
	var tex_name: String = KIND_TEXTURE.get(kind_key, "")
	var tex := asset_texture(tex_name) if tex_name != "" else null
	if tex != null:
		m.set_shader_parameter("albedo_tex", tex)
		m.set_shader_parameter("use_tex", true)
		m.set_shader_parameter("tex_scale", KIND_SCALE.get(kind_key, 2.0))
		m.set_shader_parameter("tex_ref", KIND_REF.get(kind_key, Color.WHITE))
		var nrm := asset_texture(tex_name, "normal")
		if nrm != null:
			m.set_shader_parameter("normal_tex", nrm)
			m.set_shader_parameter("use_normal", true)
	register_night(m)
	return m


static func building_materials() -> Dictionary:
	if not _building.is_empty():
		return _building
	var sh := shader("building")
	for key in KINDS:
		_building[key] = _kind_material(sh, key)
	for key in FACADES:
		var f: Array = FACADES[key]
		var m := _kind_material(sh, str(f[0]))
		m.set_shader_parameter("facade", int(f[1]))
		m.set_shader_parameter("floor_h", float(f[2]))
		m.set_shader_parameter("win", f[3])
		m.set_shader_parameter("win_light", f[4])
		_building[key] = m
	var leaf := ShaderMaterial.new()
	leaf.shader = shader("foliage")
	leaf.set_shader_parameter("noise_tex", noise_texture())
	leaf.set_shader_parameter("wind_strength", 0.25)
	_building["leaf"] = leaf
	register_foliage(leaf)
	var crop := ShaderMaterial.new()
	crop.shader = shader("foliage")
	crop.set_shader_parameter("noise_tex", noise_texture())
	crop.set_shader_parameter("wind_strength", 0.5)
	_building["crop"] = crop
	# Light beams and shafts (landmarks at night): additive, unshaded.
	var beam := ShaderMaterial.new()
	beam.shader = shader("light_beam")
	register_night(beam)
	_building["beam"] = beam
	var water := ShaderMaterial.new()
	water.shader = shader("water")
	water.set_shader_parameter("normal_tex", noise_normal_texture())
	water.set_shader_parameter("noise_tex", noise_texture())
	water.set_shader_parameter("foam_amount", 0.0)
	_building["water"] = water
	return _building
