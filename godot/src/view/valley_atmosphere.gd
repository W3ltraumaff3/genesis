class_name ValleyAtmosphere
extends Node3D
## Lighting and atmosphere: WorldEnvironment (custom painterly sky, SDFGI,
## SSAO, SSIL, glow, depth + volumetric fog, AgX, warm/teal LUT grading) and a
## DirectionalLight3D that is the sun by day and the moon by night, all driven
## by the hour of day through a keyed palette (dawn, morning, noon, golden
## hour, dusk, night).

## Palette keys: hour -> values. Colours in sRGB.
const KEYS := [
	{"h": 0.0, "sun": Color(0.62, 0.72, 1.0), "sun_e": 1.15, "zen": Color(0.07, 0.11, 0.24), "hor": Color(0.15, 0.21, 0.36), "glow": Color(0.35, 0.45, 0.75), "glow_s": 0.15, "amb": Color(0.46, 0.56, 0.88), "amb_e": 0.75, "fog": Color(0.07, 0.09, 0.17), "exp": 1.6, "cl": Color(0.2, 0.25, 0.38), "cs": Color(0.08, 0.1, 0.17), "star": 1.0},
	{"h": 4.6, "sun": Color(0.62, 0.7, 1.0), "sun_e": 0.95, "zen": Color(0.05, 0.08, 0.18), "hor": Color(0.16, 0.18, 0.3), "glow": Color(0.5, 0.4, 0.6), "glow_s": 0.2, "amb": Color(0.5, 0.56, 0.86), "amb_e": 0.8, "fog": Color(0.14, 0.15, 0.24), "exp": 1.3, "cl": Color(0.2, 0.22, 0.34), "cs": Color(0.08, 0.09, 0.16), "star": 0.8},
	{"h": 6.0, "sun": Color(1.0, 0.66, 0.42), "sun_e": 1.3, "zen": Color(0.24, 0.36, 0.62), "hor": Color(0.98, 0.72, 0.58), "glow": Color(1.0, 0.6, 0.35), "glow_s": 0.9, "amb": Color(0.62, 0.64, 0.78), "amb_e": 0.5, "fog": Color(0.78, 0.78, 0.84), "exp": 1.05, "cl": Color(1.0, 0.72, 0.58), "cs": Color(0.45, 0.42, 0.55), "star": 0.0},
	{"h": 8.0, "sun": Color(1.0, 0.86, 0.68), "sun_e": 2.4, "zen": Color(0.27, 0.48, 0.82), "hor": Color(0.82, 0.86, 0.9), "glow": Color(1.0, 0.82, 0.6), "glow_s": 0.5, "amb": Color(0.7, 0.76, 0.86), "amb_e": 0.55, "fog": Color(0.78, 0.84, 0.9), "exp": 0.92, "cl": Color(1.0, 0.97, 0.92), "cs": Color(0.58, 0.64, 0.76), "star": 0.0},
	{"h": 12.5, "sun": Color(1.0, 0.92, 0.8), "sun_e": 3.1, "zen": Color(0.22, 0.45, 0.84), "hor": Color(0.74, 0.84, 0.94), "glow": Color(1.0, 0.9, 0.75), "glow_s": 0.3, "amb": Color(0.72, 0.8, 0.92), "amb_e": 0.6, "fog": Color(0.74, 0.83, 0.93), "exp": 0.9, "cl": Color(1.0, 1.0, 0.98), "cs": Color(0.6, 0.67, 0.8), "star": 0.0},
	{"h": 16.5, "sun": Color(1.0, 0.82, 0.58), "sun_e": 2.8, "zen": Color(0.25, 0.45, 0.8), "hor": Color(0.86, 0.84, 0.82), "glow": Color(1.0, 0.75, 0.5), "glow_s": 0.55, "amb": Color(0.74, 0.74, 0.82), "amb_e": 0.65, "fog": Color(0.86, 0.82, 0.78), "exp": 1.0, "cl": Color(1.0, 0.93, 0.82), "cs": Color(0.6, 0.6, 0.72), "star": 0.0},
	{"h": 18.6, "sun": Color(1.0, 0.76, 0.5), "sun_e": 3.3, "zen": Color(0.24, 0.4, 0.74), "hor": Color(1.0, 0.76, 0.52), "glow": Color(1.0, 0.6, 0.28), "glow_s": 1.0, "amb": Color(0.72, 0.7, 0.8), "amb_e": 0.75, "fog": Color(0.86, 0.76, 0.7), "exp": 1.12, "cl": Color(1.0, 0.72, 0.55), "cs": Color(0.5, 0.42, 0.62), "star": 0.0},
	{"h": 19.6, "sun": Color(1.0, 0.6, 0.32), "sun_e": 1.7, "zen": Color(0.26, 0.32, 0.6), "hor": Color(1.0, 0.62, 0.42), "glow": Color(1.0, 0.5, 0.25), "glow_s": 1.1, "amb": Color(0.62, 0.56, 0.7), "amb_e": 0.45, "fog": Color(0.8, 0.62, 0.58), "exp": 1.1, "cl": Color(1.0, 0.6, 0.45), "cs": Color(0.45, 0.35, 0.52), "star": 0.0},
	{"h": 20.6, "sun": Color(0.7, 0.66, 0.95), "sun_e": 0.9, "zen": Color(0.1, 0.12, 0.3), "hor": Color(0.5, 0.35, 0.45), "glow": Color(0.8, 0.4, 0.4), "glow_s": 0.5, "amb": Color(0.52, 0.52, 0.8), "amb_e": 0.75, "fog": Color(0.3, 0.25, 0.36), "exp": 1.25, "cl": Color(0.45, 0.32, 0.4), "cs": Color(0.14, 0.13, 0.22), "star": 0.4},
	{"h": 22.0, "sun": Color(0.62, 0.72, 1.0), "sun_e": 1.15, "zen": Color(0.07, 0.11, 0.24), "hor": Color(0.15, 0.21, 0.36), "glow": Color(0.35, 0.45, 0.75), "glow_s": 0.15, "amb": Color(0.46, 0.56, 0.88), "amb_e": 0.75, "fog": Color(0.07, 0.09, 0.17), "exp": 1.6, "cl": Color(0.2, 0.25, 0.38), "cs": Color(0.08, 0.1, 0.17), "star": 1.0},
	{"h": 24.0, "sun": Color(0.62, 0.72, 1.0), "sun_e": 1.15, "zen": Color(0.07, 0.11, 0.24), "hor": Color(0.15, 0.21, 0.36), "glow": Color(0.35, 0.45, 0.75), "glow_s": 0.15, "amb": Color(0.46, 0.56, 0.88), "amb_e": 0.75, "fog": Color(0.07, 0.09, 0.17), "exp": 1.6, "cl": Color(0.2, 0.25, 0.38), "cs": Color(0.08, 0.1, 0.17), "star": 1.0},
]

const SUNRISE := 5.6
const SUNSET := 20.3

var env: Environment
var world_env: WorldEnvironment
var scrub: HdrScrub
var sun: DirectionalLight3D
var sky_mat: ShaderMaterial
var night := 0.0            ## 0 day .. 1 full night (window lights)
var hour := 12.0
var sun_dir := Vector3.UP   ## direction towards the sun
var sun_color := Color.WHITE
var fog_base_density := 0.00045
var volumetric := true
var _cloud_time := 0.0
var _applied_hour := -100.0
var _luts: Array[ImageTexture3D] = []
## Weather mix from ValleyWeather: cloud cover and rain 0..1.
var weather_cloud := 0.0
var weather_rain := 0.0


func set_weather_mix(cloud: float, rain: float) -> void:
	if absf(cloud - weather_cloud) < 0.01 and absf(rain - weather_rain) < 0.01:
		return
	weather_cloud = cloud
	weather_rain = rain
	_applied_hour = -100.0
	set_hour(hour)


func _ready() -> void:
	if env == null:
		setup()


func setup() -> void:
	if env != null:
		return   # already set up (_ready and explicit calls must not duplicate the sun)
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky_mat = ShaderMaterial.new()
	sky_mat.shader = ViewMaterials.shader("sky")
	sky_mat.set_shader_parameter("noise_tex", ViewMaterials.noise_texture())
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_256
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.75
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.0
	env.tonemap_agx_contrast = 1.45
	env.tonemap_agx_white = 12.0
	env.ssao_enabled = true
	env.ssao_radius = 1.6
	env.ssao_intensity = 2.2
	env.ssao_power = 1.6
	env.ssao_detail = 0.6
	env.ssao_light_affect = 0.15
	env.ssil_enabled = true
	env.ssil_radius = 6.0
	env.ssil_intensity = 0.8
	env.sdfgi_enabled = true
	env.sdfgi_use_occlusion = true
	env.sdfgi_read_sky_light = true
	env.sdfgi_cascades = 5
	env.sdfgi_min_cell_size = 0.25
	env.sdfgi_y_scale = Environment.SDFGI_Y_SCALE_75_PERCENT
	env.sdfgi_energy = 0.9
	env.sdfgi_bounce_feedback = 0.4
	env.glow_enabled = true
	env.glow_intensity = 0.4
	env.glow_strength = 1.0
	env.glow_bloom = 0.04
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.glow_hdr_threshold = 0.9
	env.glow_hdr_scale = 2.0
	env.set("glow_levels/1", 0.0)
	env.set("glow_levels/2", 0.6)
	env.set("glow_levels/3", 1.0)
	env.set("glow_levels/4", 0.8)
	env.set("glow_levels/5", 0.6)
	env.set("glow_levels/6", 0.3)
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_density = fog_base_density
	env.fog_aerial_perspective = 0.45
	env.fog_sky_affect = 0.08
	env.fog_sun_scatter = 0.06
	env.fog_height = 14.0
	env.fog_height_density = 0.004
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = 0.006
	env.volumetric_fog_anisotropy = 0.5
	env.volumetric_fog_length = 140.0
	env.volumetric_fog_detail_spread = 2.0
	env.volumetric_fog_sky_affect = 0.0
	env.volumetric_fog_ambient_inject = 0.4
	env.volumetric_fog_temporal_reprojection_enabled = true
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.22
	env.adjustment_contrast = 1.1
	for i in 5:
		_luts.append(make_lut(float(i) / 4.0))
	env.adjustment_color_correction = _luts[0]
	world_env = WorldEnvironment.new()
	world_env.environment = env
	# NaN/Inf safety net before DOF and glow (needs a RenderingDevice:
	# not in the Compatibility renderer or headless).
	if RenderingServer.get_rendering_device() != null:
		scrub = HdrScrub.new()
		var comp := Compositor.new()
		comp.compositor_effects = [scrub]
		world_env.compositor = comp
	add_child(world_env)

	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 320.0
	sun.directional_shadow_split_1 = 0.06
	sun.directional_shadow_split_2 = 0.16
	sun.directional_shadow_split_3 = 0.4
	sun.directional_shadow_blend_splits = true
	sun.shadow_blur = 1.6
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 1.2
	sun.light_angular_distance = 1.2
	sun.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_AND_SKY
	sun.light_volumetric_fog_energy = 0.8
	add_child(sun)
	set_hour(10.0)


## Warm highlights / teal shadows split toning with a gentle S-curve.
## `night` 0..1 additionally pulls dark tones towards moonlit blue while bright
## (lamp-lit) tones keep their warmth.
static func make_lut(night_amount := 0.0) -> ImageTexture3D:
	var s := 17
	var images: Array[Image] = []
	for b in s:
		var data := PackedByteArray()
		data.resize(s * s * 3)
		for g in s:
			for r in s:
				var c := Vector3(float(r), float(g), float(b)) / float(s - 1)
				var l := c.dot(Vector3(0.2126, 0.7152, 0.0722))
				var shadow := Vector3(0.93, 1.0, 1.06)
				var high := Vector3(1.06, 1.0, 0.9)
				var ws := pow(1.0 - l, 2.0) * 0.55
				var wh := pow(l, 1.6) * 0.5
				c = c.lerp(c * shadow, ws)
				c = c.lerp(c * high, wh)
				if night_amount > 0.0:
					# Mid tones go moonlit blue; only bright (lamp-lit) tones keep warmth.
					var keep := smoothstep(0.42, 0.8, l)
					var moon := Vector3(0.5, 0.68, 1.0) * (l * 1.2 + 0.05)
					c = c.lerp(moon.lerp(c, keep), night_amount * 0.7)
					# Lift the deepest shadows so roads and roofs stay readable.
					c += Vector3(0.025, 0.035, 0.06) * night_amount * (1.0 - smoothstep(0.0, 0.35, l))
				# S-curve.
				c = Vector3(_s(c.x), _s(c.y), _s(c.z))
				var i := (g * s + r) * 3
				data[i] = clampi(roundi(c.x * 255.0), 0, 255)
				data[i + 1] = clampi(roundi(c.y * 255.0), 0, 255)
				data[i + 2] = clampi(roundi(c.z * 255.0), 0, 255)
		images.append(Image.create_from_data(s, s, false, Image.FORMAT_RGB8, data))
	var tex := ImageTexture3D.new()
	tex.create(Image.FORMAT_RGB8, s, s, s, false, images)
	return tex


static func _s(x: float) -> float:
	x = clampf(x, 0.0, 1.0)
	var y := x * x * (3.0 - 2.0 * x)
	return lerpf(x, y, 0.18)


static func _key_blend(h: float) -> Dictionary:
	var a: Dictionary = KEYS[0]
	var b: Dictionary = KEYS[KEYS.size() - 1]
	for i in KEYS.size() - 1:
		if h >= float(KEYS[i]["h"]) and h <= float(KEYS[i + 1]["h"]):
			a = KEYS[i]
			b = KEYS[i + 1]
			break
	var span := maxf(float(b["h"]) - float(a["h"]), 0.001)
	var t := smoothstep(0.0, 1.0, (h - float(a["h"])) / span)
	var out := {}
	for k in a:
		var va: Variant = a[k]
		var vb: Variant = b[k]
		if va is Color:
			out[k] = (va as Color).lerp(vb as Color, t)
		else:
			out[k] = lerpf(float(va), float(vb), t)
	return out


## Direction towards the sun for an hour (east at sunrise, south at noon).
static func sun_direction(h: float) -> Vector3:
	var day := (h - SUNRISE) / (SUNSET - SUNRISE)
	var el := sin(day * PI) * deg_to_rad(56.0)
	if day < 0.0 or day > 1.0:
		el = -absf(sin(day * PI)) * deg_to_rad(30.0) - 0.05
	var az := lerpf(0.15, PI - 0.15, day)
	return Vector3(cos(el) * cos(az), sin(el), cos(el) * sin(az) * 0.85 + 0.3).normalized()


func set_hour(h: float) -> void:
	h = fposmod(h, 24.0)
	if absf(h - _applied_hour) < 0.004:
		return   # ~15 game seconds: nothing visible changes
	_applied_hour = h
	hour = h
	var k := _key_blend(hour)
	sun_dir = sun_direction(hour)
	var elev := rad_to_deg(asin(sun_dir.y))
	night = 1.0 - smoothstep(-3.0, 7.0, elev)
	var moon := Vector3(-sun_dir.x * 0.6 + 0.2, absf(sun_dir.y) * 0.6 + 0.45, -sun_dir.z * 0.5 - 0.4).normalized()
	var light_dir := sun_dir
	var e: float = k["sun_e"]
	sun_color = k["sun"]
	# Weather: clouds swallow the sun and grey the sky.
	var wc := weather_cloud
	var grey := Color(0.56, 0.6, 0.66).lerp(Color(0.05, 0.06, 0.09), night)
	for key in ["zen", "hor", "glow", "cl", "fog", "amb"]:
		var cv: Color = k[key]
		k[key] = cv.lerp(grey * (1.25 if key == "cl" else 1.0), wc * (0.85 if key != "glow" else 0.95))
	k["cs"] = (k["cs"] as Color).lerp(grey * 0.55, wc)
	k["glow_s"] = float(k["glow_s"]) * (1.0 - 0.8 * wc)
	k["amb_e"] = float(k["amb_e"]) * (1.0 + 0.35 * wc)
	k["exp"] = float(k["exp"]) * (1.0 + 0.12 * wc)
	sun_color = sun_color.lerp(Color(0.8, 0.84, 0.9), wc * 0.6)
	if elev < -1.0:
		light_dir = moon
	else:
		# Fade the sun into the horizon.
		e *= smoothstep(-1.0, 3.0, elev)
	if elev < 1.0:
		e = maxf(e, 0.9 * smoothstep(-1.0, -6.0, elev))
	e *= 1.0 - 0.72 * wc - 0.2 * weather_rain
	sun.light_color = sun_color
	sun.light_energy = e
	sun.shadow_opacity = lerpf(1.0, 0.55, night)
	var up := Vector3.UP if absf(light_dir.y) < 0.98 else Vector3.FORWARD
	sun.look_at_from_position(Vector3.ZERO, -light_dir, up)
	sky_mat.set_shader_parameter("zenith_color", k["zen"])
	sky_mat.set_shader_parameter("horizon_color", k["hor"])
	sky_mat.set_shader_parameter("glow_color", k["glow"])
	sky_mat.set_shader_parameter("glow_strength", k["glow_s"])
	sky_mat.set_shader_parameter("cloud_light", k["cl"])
	sky_mat.set_shader_parameter("cloud_shadow", k["cs"])
	sky_mat.set_shader_parameter("star_strength", k["star"])
	# More (and more colourful) clouds around sunrise and sunset.
	var dusk := exp(-pow((hour - 19.0) / 1.6, 2.0)) + exp(-pow((hour - 6.5) / 1.4, 2.0))
	sky_mat.set_shader_parameter("cloud_coverage", lerpf(0.55 + 0.12 * dusk, 1.0, wc))
	sky_mat.set_shader_parameter("sun_dir", sun_dir)
	sky_mat.set_shader_parameter("moon_dir", moon)
	sky_mat.set_shader_parameter("sun_disc", smoothstep(-2.0, 1.0, elev))
	sky_mat.set_shader_parameter("ground_color", (k["fog"] as Color).darkened(0.3))
	env.ambient_light_color = k["amb"]
	# The night sky is dark: lean on the flat (blue) ambient so the valley reads.
	env.ambient_light_sky_contribution = lerpf(0.75, 0.25, night)
	env.ambient_light_energy = k["amb_e"]
	env.fog_light_color = k["fog"]
	env.fog_light_energy = 1.0
	env.tonemap_exposure = k["exp"]
	# Morning haze, clearer noon, a touch of dusk mist.
	var haze := 1.0 + 0.9 * exp(-pow((hour - 7.0) / 1.6, 2.0)) - 0.35 * exp(-pow((hour - 19.0) / 1.2, 2.0))
	env.fog_density = fog_base_density * haze * (1.0 + 1.5 * wc + 4.0 * weather_rain)
	env.volumetric_fog_density = 0.0009 * haze if volumetric else 0.0
	env.volumetric_fog_albedo = (k["fog"] as Color).lerp(Color.WHITE, 0.4)
	# Moonlight drains colour: less saturation at night.
	env.adjustment_saturation = lerpf(1.22, 0.85, night)
	if not _luts.is_empty():
		env.adjustment_color_correction = _luts[clampi(roundi(night * 4.0), 0, 4)]


func _process(delta: float) -> void:
	_cloud_time += delta
	if sky_mat != null:
		sky_mat.set_shader_parameter("cloud_time", _cloud_time)


## Applies a quality dictionary from Settings.graphics_params().
func apply_quality(q: Dictionary) -> void:
	if env == null:
		setup()
	env.sdfgi_enabled = bool(q.get("sdfgi", true))
	env.ssil_enabled = bool(q.get("ssil", true))
	env.ssao_enabled = bool(q.get("ssao", true))
	volumetric = bool(q.get("volumetric_fog", true))
	env.volumetric_fog_enabled = volumetric
	env.glow_enabled = bool(q.get("glow", true))
	if scrub != null:
		scrub.enabled = bool(q.get("hdr_scrub", true))
	env.sdfgi_cascades = int(q.get("sdfgi_cascades", 5))
	sun.directional_shadow_max_distance = float(q.get("shadow_distance", 320.0))
	var splits := int(q.get("shadow_splits", 4))
	if splits >= 4:
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	elif splits >= 2:
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	else:
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.shadow_blur = float(q.get("shadow_blur", 1.6))
	var radiance := int(q.get("sky_radiance", Sky.RADIANCE_SIZE_256)) as Sky.RadianceSize
	if env.sky.radiance_size != radiance:
		env.sky.radiance_size = radiance
	_applied_hour = -100.0
	set_hour(hour)
