class_name GraphicsPresets
extends RefCounted
## Quality presets for the valley view (plan §7.6). Settings stores the chosen
## preset name; the view reads `params()`.

const NAMES := ["low", "medium", "high", "ultra"]

const PRESETS := {
	"low": {
		"sdfgi": false, "ssil": false, "ssao": false, "volumetric_fog": false, "glow": true,
		"sdfgi_cascades": 4, "shadow_size": 2048, "shadow_distance": 180.0, "shadow_splits": 2,
		"shadow_blur": 1.0, "soft_shadows": RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW,
		"msaa": Viewport.MSAA_DISABLED, "ssaa": Viewport.SCREEN_SPACE_AA_FXAA, "taa": false,
		"render_scale": 0.77, "scaling_mode": Viewport.SCALING_3D_MODE_FSR, "lod_threshold": 2.0,
		"foliage_density": 0.35, "grass_distance": 55.0, "night_lights": 8, "smoke": false,
		"people_detail": 0, "grass_far_blades": 8, "sky_radiance": Sky.RADIANCE_SIZE_64,
		"tree_near": 90.0, "tree_shadow_proxy": true, "grass_near": 24.0, "horizon_density": 0.35,
		"terrain_lod_distance": 140.0, "terrain_detail_distance": 50.0, "horizon_detail": false,
	},
	"medium": {
		"sdfgi": false, "ssil": false, "ssao": false, "volumetric_fog": false, "glow": true,
		"sdfgi_cascades": 4, "shadow_size": 4096, "shadow_distance": 240.0, "shadow_splits": 2,
		"shadow_blur": 1.3, "soft_shadows": RenderingServer.SHADOW_QUALITY_SOFT_LOW,
		"msaa": Viewport.MSAA_2X, "ssaa": Viewport.SCREEN_SPACE_AA_FXAA, "taa": false,
		"render_scale": 1.0, "scaling_mode": Viewport.SCALING_3D_MODE_BILINEAR, "lod_threshold": 1.0,
		"foliage_density": 0.65, "grass_distance": 85.0, "night_lights": 16, "smoke": true,
		"people_detail": 1, "grass_far_blades": 8, "sky_radiance": Sky.RADIANCE_SIZE_128,
		"tree_near": 120.0, "tree_shadow_proxy": true, "grass_near": 36.0, "horizon_density": 0.6,
		"terrain_lod_distance": 170.0, "terrain_detail_distance": 90.0, "horizon_detail": false,
	},
	"high": {
		"sdfgi": true, "ssil": true, "ssao": true, "volumetric_fog": true, "glow": true,
		"sdfgi_cascades": 5, "shadow_size": 4096, "shadow_distance": 320.0, "shadow_splits": 4,
		"shadow_blur": 1.6, "soft_shadows": RenderingServer.SHADOW_QUALITY_SOFT_HIGH,
		"msaa": Viewport.MSAA_2X, "ssaa": Viewport.SCREEN_SPACE_AA_FXAA, "taa": false,
		"render_scale": 1.0, "scaling_mode": Viewport.SCALING_3D_MODE_BILINEAR, "lod_threshold": 1.0,
		"foliage_density": 1.0, "grass_distance": 120.0, "night_lights": 24, "smoke": true,
		"people_detail": 2, "grass_far_blades": 8,
		"tree_near": 150.0, "tree_shadow_proxy": true, "terrain_detail_distance": 150.0, "horizon_detail": false,
	},
	"ultra": {
		"sdfgi": true, "ssil": true, "ssao": true, "volumetric_fog": true, "glow": true,
		"sdfgi_cascades": 6, "shadow_size": 8192, "shadow_distance": 400.0, "shadow_splits": 4,
		"shadow_blur": 1.8, "soft_shadows": RenderingServer.SHADOW_QUALITY_SOFT_ULTRA,
		"msaa": Viewport.MSAA_4X, "ssaa": Viewport.SCREEN_SPACE_AA_FXAA, "taa": true,
		"render_scale": 1.0, "scaling_mode": Viewport.SCALING_3D_MODE_BILINEAR, "lod_threshold": 0.5,
		"foliage_density": 1.4, "grass_distance": 160.0, "night_lights": 32, "smoke": true,
		"people_detail": 2, "grass_far_blades": 14,
		"tree_near": 150.0, "tree_shadow_proxy": false, "terrain_detail_distance": 260.0,
	},
}


## 3D pixels above which pixel-bound effects get cheaper (2560x1440).
const HIGH_RES_PIXELS := 2560 * 1440
## Above 1920x1080 GI resolves at half resolution (it is soft light anyway).
const GI_HALF_PIXELS := 1920 * 1080


## Preset values adjusted for the 3D render resolution (docs/specs/graphics.md
## §2): above 2560x1440 GI resolves at half resolution and the soft-shadow
## filter goes one step lower; the extra pixels hide both.
## `pixels`/`height`: the window. A `render_height` (> 0, below the window's)
## renders the 3D view at that many lines, upscaled with FSR; the UI stays at
## native resolution. The thresholds below look at the 3D render pixels.
static func for_resolution(p: Dictionary, pixels: int, height := 0) -> Dictionary:
	var out := p.duplicate()
	var rh := int(p.get("render_height", 0))
	if rh > 0 and height > 0:
		var sc := clampf(float(rh) / float(height), 0.25, 1.0)
		out["render_scale"] = sc
		if sc < 0.999 and int(p.get("scaling_mode", Viewport.SCALING_3D_MODE_BILINEAR)) == Viewport.SCALING_3D_MODE_BILINEAR:
			out["scaling_mode"] = Viewport.SCALING_3D_MODE_FSR
	var scale := float(out.get("render_scale", 1.0))
	pixels = int(float(pixels) * scale * scale)
	if pixels > GI_HALF_PIXELS:
		out["gi_half_res"] = true
	if pixels > HIGH_RES_PIXELS:
		var soft := int(p.get("soft_shadows", RenderingServer.SHADOW_QUALITY_SOFT_LOW))
		out["soft_shadows"] = maxi(soft - 1, mini(soft, RenderingServer.SHADOW_QUALITY_SOFT_LOW))
	return out


const TIERS_PATH := "res://src/view/gpu_tiers.json"
static var _tiers: Dictionary = {}


## What this PC's graphics adapter and screen look like (RenderingServer).
static func adapter_info() -> Dictionary:
	var screen := DisplayServer.screen_get_size() if DisplayServer.get_name() != "headless" else Vector2i(1920, 1080)
	return {
		"name": RenderingServer.get_video_adapter_name(),
		"vendor": RenderingServer.get_video_adapter_vendor(),
		"type": int(RenderingServer.get_video_adapter_type()),
		"method": RenderingServer.get_current_rendering_method(),
		"pixels": screen.x * screen.y,
		"height": screen.y,
	}


## Recommended preset for an adapter (docs/specs/graphics.md §2a):
## {preset, tier, reason}. `info` as adapter_info(). Integrated, software and
## virtual adapters and the Compatibility renderer get Low; discrete cards by
## the keyword table in gpu_tiers.json (unknown discrete cards: High); a
## mid-range card driving more than 2560x1440 gets one step lower.
static func recommend(info: Dictionary) -> Dictionary:
	var name := str(info.get("name", "")).to_lower()
	var method := str(info.get("method", "forward_plus"))
	if method != "" and method != "forward_plus":
		return {"preset": "low", "tier": "low", "reason": "renderer"}
	var tier := _tier_of(name)
	var reason := "table"
	if tier == "":
		match int(info.get("type", -1)):
			RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU, RenderingDevice.DEVICE_TYPE_CPU, RenderingDevice.DEVICE_TYPE_VIRTUAL_GPU:
				tier = "low"
				reason = "type"
			RenderingDevice.DEVICE_TYPE_DISCRETE_GPU:
				tier = "high"
				reason = "type"
			_:
				tier = "medium"
				reason = "unknown"
	elif int(info.get("type", -1)) == RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU:
		tier = "low"   # an integrated GPU never gets more, whatever its name says
	if tier == "high" and _in_tier(name, "top"):
		tier = "top"
	var preset := tier
	if tier == "top":
		preset = "high"
	# The render resolution is part of the recommendation: at most the tier's
	# lines, upscaled to the screen (graphics.md §2a).
	var screen_h := int(info.get("height", 0))
	var cap := int(RENDER_CAP.get(tier, 1080))
	var render_h := 0
	if screen_h > cap:
		render_h = cap
	return {"preset": preset, "tier": tier, "reason": reason, "render_height": render_h, "screen_height": screen_h}


## Highest 3D render resolution (lines) recommended per tier; above it the
## view renders at this height and FSR upscales to the screen.
const RENDER_CAP := {"low": 800, "medium": 1080, "high": 1440, "top": 2160}
## Render resolutions offered in Settings (lines; 0 = native).
const RENDER_HEIGHTS: Array[int] = [0, 2160, 1440, 1080, 900, 800, 720]


## "High at 1440p (upscaled to 4K)" style label for a recommendation.
static func describe(preset: String, render_h: int, screen_h: int) -> String:
	var name := preset.capitalize()
	if render_h <= 0 or (screen_h > 0 and render_h >= screen_h):
		return name
	return "%s at %s (upscaled to %s)" % [name, lines_name(render_h), lines_name(screen_h)]


static func lines_name(h: int) -> String:
	match h:
		2160:
			return "4K"
		_:
			return "%dp" % h


static func _in_tier(name: String, tier: String) -> bool:
	_tier_of("")
	for key in _tiers.get(tier, []):
		if name.contains(str(key)):
			return true
	return false


static func _tier_of(name: String) -> String:
	if _tiers.is_empty() and FileAccess.file_exists(TIERS_PATH):
		var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(TIERS_PATH))
		if d is Dictionary:
			_tiers = d
	for tier in ["low", "medium", "high"]:
		for key in _tiers.get(tier, []):
			if name.contains(str(key)):
				return tier
	return ""


## The next lighter preset ("" below Low).
static func lighter(name: String) -> String:
	var i := NAMES.find(name)
	return NAMES[i - 1] if i > 0 else ""


static func params(name: String) -> Dictionary:
	var key := name.to_lower()
	if not PRESETS.has(key):
		key = "high"
	var out: Dictionary = (PRESETS[key] as Dictionary).duplicate()
	out["name"] = key
	return out
