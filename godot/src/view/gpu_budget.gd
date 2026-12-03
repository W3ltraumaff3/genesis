class_name GpuBudget
extends RefCounted
## "Leave GPU room for local AI" (docs/specs/graphics.md §3): keeps the
## measured GPU time per frame at or below a share of the frame interval by
## lowering the 3D resolution scale, then stepping costly effects down, then
## the scale further. Pure logic (no nodes): the valley feeds it the measured
## GPU time and applies `apply(params)` to its quality dictionary.

const MODES := ["off", "balanced", "strong"]
## Share of the frame interval the game may keep the GPU busy.
const TARGET_SHARE := {"balanced": 0.6, "strong": 0.4}
const MIN_SCALE := 0.5
## Effects step down before the scale goes below this.
const SOFT_FLOOR := 0.67
const SCALE_STEP := 0.05
## Effect levels, cheapest-looking first.
const EFFECTS := ["ssil", "shadows", "volumetric_fog", "sdfgi"]
const OVER := 1.08          ## smoothed > target * OVER: back off
const UNDER := 0.8          ## smoothed < target * UNDER (for UNDER_SECS): restore
const UNDER_SECS := 1.0
const RESTORE_HEADROOM := 0.95   ## a restore must be predicted to stay below this share of the target
const SMOOTH_SECS := 0.35

var mode := "off"
## The preset's own render scale (the budget never goes above it).
var max_scale := 1.0
var scale := 1.0
## 0 = all effects as the preset says, n = the first n EFFECTS stepped down.
var effect_level := 0
var smoothed_ms := 0.0
var target_ms := 0.0
var _cool := 0.0
var _under := 0.0
## Rough GPU cost share of each effect (for restore predictions).
const EFFECT_COST := {"ssil": 0.06, "shadows": 0.1, "volumetric_fog": 0.03, "sdfgi": 0.1}


func configure(new_mode: String, preset_scale: float) -> void:
	var m := new_mode if MODES.has(new_mode) else "off"
	max_scale = clampf(preset_scale, MIN_SCALE, 1.0)
	if m != mode or m == "off":
		scale = max_scale
		effect_level = 0
		smoothed_ms = 0.0
		_cool = 0.0
		_under = 0.0
	mode = m
	scale = minf(scale, max_scale)


func enabled() -> bool:
	return mode != "off"


## Target GPU time for a frame interval (ms).
static func target_for(m: String, interval_ms: float) -> float:
	return float(TARGET_SHARE.get(m, 1.0)) * interval_ms


## Feeds one frame's GPU time. Returns true when scale or effect level changed.
func update(gpu_ms: float, delta: float, interval_ms: float) -> bool:
	if mode == "off":
		return false
	target_ms = target_for(mode, interval_ms)
	if gpu_ms <= 0.0 or delta <= 0.0:
		return false
	if smoothed_ms <= 0.0:
		smoothed_ms = gpu_ms
	else:
		smoothed_ms = lerpf(smoothed_ms, gpu_ms, 1.0 - exp(-delta / SMOOTH_SECS))
	_cool -= delta
	if smoothed_ms < target_ms * UNDER:
		_under += delta
	else:
		_under = 0.0
	if _cool > 0.0:
		return false
	if smoothed_ms > target_ms * OVER:
		return _back_off()
	if _under >= UNDER_SECS:
		return _restore()
	return false


func _floor() -> float:
	return minf(SOFT_FLOOR if effect_level < EFFECTS.size() else MIN_SCALE, max_scale)


func _back_off() -> bool:
	var floor_scale := _floor()
	if scale > floor_scale + 0.001:
		# GPU cost ~ pixels ~ scale^2: aim at the target, at most 3 steps at once.
		var want := scale * sqrt(target_ms / smoothed_ms)
		var steps := clampi(ceili((scale - want) / SCALE_STEP), 1, 3)
		scale = maxf(floor_scale, _quantize(scale - steps * SCALE_STEP))
		_cool = 0.6
		_assume_scaled(scale + steps * SCALE_STEP, scale)
		return true
	if effect_level < EFFECTS.size():
		effect_level += 1
		_cool = 1.5
		smoothed_ms *= 1.0 - float(EFFECT_COST[EFFECTS[effect_level - 1]])
		return true
	return false


func _restore() -> bool:
	var limit := target_ms * RESTORE_HEADROOM
	var soft := minf(SOFT_FLOOR, max_scale)
	if scale < soft - 0.001:
		return _raise_scale(soft, limit)
	if effect_level > 0:
		var cost := float(EFFECT_COST[EFFECTS[effect_level - 1]])
		if smoothed_ms / maxf(1.0 - cost, 0.01) > limit:
			return false
		effect_level -= 1
		smoothed_ms /= maxf(1.0 - cost, 0.01)
		_cool = 2.0
		_under = 0.0
		return true
	if scale < max_scale - 0.001:
		return _raise_scale(max_scale, limit)
	return false


func _raise_scale(cap: float, limit: float) -> bool:
	var next := minf(cap, _quantize(scale + SCALE_STEP))
	var predicted := smoothed_ms * (next * next) / maxf(scale * scale, 0.01)
	if predicted > limit:
		return false
	var before := scale
	scale = next
	_assume_scaled(before, scale)
	_cool = 0.8
	_under = 0.0
	return true


## The smoothed time follows a scale change at once (no waiting for the EMA).
func _assume_scaled(from: float, to: float) -> void:
	smoothed_ms *= (to * to) / maxf(from * from, 0.01)


static func _quantize(v: float) -> float:
	return roundf(v / SCALE_STEP) * SCALE_STEP


## The quality dictionary with the budget's scale and stepped-down effects.
func apply(params: Dictionary) -> Dictionary:
	var p := params.duplicate()
	if mode == "off":
		return p
	p["render_scale"] = scale
	if scale < 0.999:
		p["scaling_mode"] = Viewport.SCALING_3D_MODE_FSR
	for i in effect_level:
		match str(EFFECTS[i]):
			"ssil":
				p["ssil"] = false
			"shadows":
				p["shadow_distance"] = float(p.get("shadow_distance", 320.0)) * 0.6
				p["soft_shadows"] = maxi(int(p.get("soft_shadows", RenderingServer.SHADOW_QUALITY_SOFT_LOW)) - 1,
					RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW)
			"volumetric_fog":
				p["volumetric_fog"] = false
			"sdfgi":
				p["sdfgi"] = false
	return p


func stats() -> Dictionary:
	return {"mode": mode, "target_ms": target_ms, "gpu_ms": smoothed_ms, "scale": scale, "effect_level": effect_level}
