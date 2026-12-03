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
		"people_detail": 0,
	},
	"medium": {
		"sdfgi": false, "ssil": false, "ssao": true, "volumetric_fog": false, "glow": true,
		"sdfgi_cascades": 4, "shadow_size": 4096, "shadow_distance": 240.0, "shadow_splits": 4,
		"shadow_blur": 1.3, "soft_shadows": RenderingServer.SHADOW_QUALITY_SOFT_LOW,
		"msaa": Viewport.MSAA_2X, "ssaa": Viewport.SCREEN_SPACE_AA_FXAA, "taa": false,
		"render_scale": 1.0, "scaling_mode": Viewport.SCALING_3D_MODE_BILINEAR, "lod_threshold": 1.0,
		"foliage_density": 0.65, "grass_distance": 85.0, "night_lights": 16, "smoke": true,
		"people_detail": 1,
	},
	"high": {
		"sdfgi": true, "ssil": true, "ssao": true, "volumetric_fog": true, "glow": true,
		"sdfgi_cascades": 5, "shadow_size": 8192, "shadow_distance": 320.0, "shadow_splits": 4,
		"shadow_blur": 1.6, "soft_shadows": RenderingServer.SHADOW_QUALITY_SOFT_HIGH,
		"msaa": Viewport.MSAA_2X, "ssaa": Viewport.SCREEN_SPACE_AA_FXAA, "taa": false,
		"render_scale": 1.0, "scaling_mode": Viewport.SCALING_3D_MODE_BILINEAR, "lod_threshold": 1.0,
		"foliage_density": 1.0, "grass_distance": 120.0, "night_lights": 24, "smoke": true,
		"people_detail": 2,
	},
	"ultra": {
		"sdfgi": true, "ssil": true, "ssao": true, "volumetric_fog": true, "glow": true,
		"sdfgi_cascades": 6, "shadow_size": 8192, "shadow_distance": 400.0, "shadow_splits": 4,
		"shadow_blur": 1.8, "soft_shadows": RenderingServer.SHADOW_QUALITY_SOFT_ULTRA,
		"msaa": Viewport.MSAA_4X, "ssaa": Viewport.SCREEN_SPACE_AA_FXAA, "taa": true,
		"render_scale": 1.0, "scaling_mode": Viewport.SCALING_3D_MODE_BILINEAR, "lod_threshold": 0.5,
		"foliage_density": 1.4, "grass_distance": 160.0, "night_lights": 32, "smoke": true,
		"people_detail": 2,
	},
}


static func params(name: String) -> Dictionary:
	var key := name.to_lower()
	if not PRESETS.has(key):
		key = "high"
	var out: Dictionary = (PRESETS[key] as Dictionary).duplicate()
	out["name"] = key
	return out
