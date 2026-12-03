class_name ValleyWeather
extends Node3D
## Weather: clear, overcast, drizzle, rain, storm. Source, in order: a forced
## state (`set_weather`, used by tools/menus), `world.weather` when SIM/ECON
## provides one (String kind, or {kind, intensity, wind}; read defensively),
## else clear. Local showers (the rain miracle) add a cloud's worth of rain
## around a point for a while.
##
## Drives: rain streaks around the camera focus, wet ground and puddles,
## water ripples, wetter/darker materials, cloudier/greyer sky with less
## sun, denser fog, stronger wind in grass, trees and smoke, audio rain.

## kind -> [cloud cover 0..1, rain 0..1, wind 0..1]
const STATES := {
	"clear": [0.0, 0.0, 0.25],
	"cloudy": [0.5, 0.0, 0.35],
	"overcast": [0.9, 0.0, 0.45],
	"drizzle": [0.85, 0.35, 0.4],
	"rain": [1.0, 0.75, 0.6],
	"storm": [1.0, 1.0, 1.0],
}

var world: World
var forced := ""                 ## "" = follow the world
var forced_intensity := 1.0
## Smoothed current values.
var cloud := 0.0
var rain := 0.0
var wind := 0.25
var wetness := 0.0               ## lags behind rain (ground dries slowly)
var gust := 0.0
var quality_amount := 1.0        ## rain particle density factor (presets)
var _rain_fx: GPUParticles3D
var _showers: Array[Dictionary] = []  ## {pos, radius, until}
var _time := 0.0


func _ready() -> void:
	_rain_fx = _make_rain()
	add_child(_rain_fx)


## Forces a weather kind ("" returns control to the world).
func set_weather(kind: String, intensity := 1.0) -> void:
	forced = kind if STATES.has(kind) else ""
	forced_intensity = clampf(intensity, 0.0, 1.0)


## Snaps the smoothed values to the target (screenshots, loading).
func settle() -> void:
	var t := target()
	cloud = t.x
	rain = t.y
	wind = t.z
	wetness = rain


func target() -> Vector3:
	var kind := forced
	var k := forced_intensity
	if kind == "" and world != null:
		var w: Variant = world.get("weather")
		if w is String:
			kind = str(w)
		elif w is Dictionary:
			kind = str((w as Dictionary).get("kind", "clear"))
			k = float((w as Dictionary).get("intensity", 1.0))
	if not STATES.has(kind):
		kind = "clear"
	var v: Array = STATES[kind]
	var clear: Array = STATES["clear"]
	return Vector3(lerpf(clear[0], v[0], k), lerpf(clear[1], v[1], k), lerpf(clear[2], v[2], k))


## A local shower (rain miracle) around `pos` for `seconds`.
func local_shower(pos: Vector3, radius: float, seconds: float) -> void:
	_showers.append({"pos": pos, "radius": radius, "until": _time + seconds})


func update(delta: float, focus: Vector3, cam: Vector3) -> void:
	_time += delta
	var t := target()
	var k := 1.0 - exp(-delta * 0.6)
	cloud = lerpf(cloud, t.x, k)
	rain = lerpf(rain, t.y, k)
	wind = lerpf(wind, t.z, k)
	wetness = lerpf(wetness, maxf(rain, wetness * 0.999), 1.0 - exp(-delta * (0.8 if rain > wetness else 0.03)))
	gust = (sin(_time * 0.7) * 0.5 + 0.5) * (sin(_time * 0.23 + 1.3) * 0.5 + 0.5)
	_showers = _showers.filter(func(sh: Dictionary) -> bool: return float(sh["until"]) > _time)
	# Rain streaks follow the camera focus (or a local shower near it).
	var local := 0.0
	var at := focus
	for sh in _showers:
		var p: Vector3 = sh["pos"]
		if Vector2(p.x - focus.x, p.z - focus.z).length() < 120.0:
			local = 1.0
			at = p
	var amount := maxf(rain, local * 0.8)
	_rain_fx.emitting = amount > 0.03
	_rain_fx.amount_ratio = clampf(amount * quality_amount, 0.0, 1.0)
	var box: Vector3 = (_rain_fx.process_material as ParticleProcessMaterial).emission_box_extents
	if local > 0.0 and rain < 0.05:
		(_rain_fx.process_material as ParticleProcessMaterial).emission_box_extents = Vector3(11, 1, 11)
	elif box.x < 30.0:
		(_rain_fx.process_material as ParticleProcessMaterial).emission_box_extents = Vector3(45, 1, 45)
	_rain_fx.global_position = Vector3(at.x, at.y + 26.0, at.z) if local > 0.0 and rain < 0.05 else Vector3(cam.x, maxf(cam.y, focus.y) + 14.0, cam.z).lerp(Vector3(focus.x, focus.y + 24.0, focus.z), 0.6)
	(_rain_fx.process_material as ParticleProcessMaterial).gravity = Vector3(wind * 6.0 * (0.6 + 0.4 * gust), -28.0, wind * 2.0)


## Wind for foliage shaders (multiplier on their base wind).
func wind_factor() -> float:
	return 0.6 + wind * 1.6 + gust * wind * 0.8


func _make_rain() -> GPUParticles3D:
	var ps := GPUParticles3D.new()
	ps.name = "Rain"
	ps.amount = 9000
	ps.lifetime = 1.6
	ps.preprocess = 1.6
	ps.local_coords = false
	ps.emitting = false
	ps.visibility_aabb = AABB(Vector3(-60, -60, -60), Vector3(120, 90, 120))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(45, 1, 45)
	pm.direction = Vector3(0, -1, 0)
	pm.spread = 2.0
	pm.initial_velocity_min = 14.0
	pm.initial_velocity_max = 18.0
	pm.gravity = Vector3(1.5, -28.0, 0.5)
	pm.particle_flag_align_y = true
	ps.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.018, 0.6)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.8, 0.85, 0.92, 0.22)
	# Drops right in front of the lens would read as white bars: fade them.
	mat.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	mat.distance_fade_min_distance = 3.0
	mat.distance_fade_max_distance = 14.0
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	mat.billboard_keep_scale = true
	q.material = mat
	ps.draw_pass_1 = q
	ps.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return ps
