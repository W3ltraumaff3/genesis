class_name TerrainLayers
extends RefCounted
## Builds the Texture2DArrays for the terrain splat shader. Each layer uses the
## ASSETS texture set when present (albedo/normal/roughness) and otherwise a
## procedural greyscale detail image that the shader colourises. The bitmask
## `mask` tells the shader which layers are real textures.

## Layer order must match terrain.gdshader.
const LAYERS := ["grass", "meadow", "dirt", "sand", "forest_floor", "tilled_soil", "path", "cobblestone", "rock"]
## Procedural detail frequency per layer.
const FREQ := [0.05, 0.045, 0.03, 0.06, 0.04, 0.03, 0.035, 0.02, 0.025]

static var _cached: Dictionary = {}


static func build() -> Dictionary:
	if not _cached.is_empty():
		return _cached
	var size := 512
	var any_asset := false
	for name in LAYERS:
		if ViewMaterials.has_texture(name):
			any_asset = true
	if any_asset:
		size = 1024
	var albedo: Array[Image] = []
	var normal: Array[Image] = []
	var mask := 0
	for li in LAYERS.size():
		var name: String = LAYERS[li]
		var a := ViewMaterials.load_image(name, "albedo")
		var nm: Image = null
		if a != null:
			mask |= 1 << li
			a = _prep(a, size)
			nm = ViewMaterials.load_image(name, "normal")
			if nm != null:
				nm = _prep(nm, size)
		else:
			a = _procedural(li, size)
		if nm == null:
			nm = a.duplicate() as Image
			nm.clear_mipmaps()
			nm.convert(Image.FORMAT_RGBA8)
			nm.bump_map_to_normal_map(2.0 if a != null and (mask & (1 << li)) != 0 else 4.0)
			nm.generate_mipmaps()
		albedo.append(a)
		normal.append(nm)
	var ta := Texture2DArray.new()
	ta.create_from_images(albedo)
	var tn := Texture2DArray.new()
	tn.create_from_images(normal)
	_cached = {"albedo": ta, "normal": tn, "mask": mask}
	return _cached


static func _prep(img: Image, size: int) -> Image:
	var out := img.duplicate() as Image
	if out.is_compressed():
		out.decompress()
	out.clear_mipmaps()
	out.convert(Image.FORMAT_RGBA8)
	if out.get_width() != size or out.get_height() != size:
		out.resize(size, size, Image.INTERPOLATE_LANCZOS)
	out.generate_mipmaps()
	return out


## Greyscale fbm detail (the shader colourises it and adds cellular variation
## from the shared noise texture).
static func _procedural(li: int, size: int) -> Image:
	var a := FastNoiseLite.new()
	a.seed = 100 + li
	a.frequency = FREQ[li]
	a.fractal_octaves = 5
	var img := a.get_seamless_image(size, size, false, false, 0.1, true)
	img.convert(Image.FORMAT_RGBA8)
	img.generate_mipmaps()
	return img
