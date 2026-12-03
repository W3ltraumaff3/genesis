class_name PerfAdvisor
extends RefCounted
## Runtime safety net for the detected preset (docs/specs/graphics.md §2a):
## watches the first minute of play and, when frames are well under the cap
## and the graphics card is the bottleneck, suggests the next lighter preset
## once per session. Pure logic: the valley feeds frame and GPU times.

const WATCH_SECS := 60.0
## Suggest when the average frame rate is below this share of the cap.
const SLOW_SHARE := 0.75
## ... and the GPU is busy for at least this share of the frame (GPU-bound).
const GPU_BOUND_SHARE := 0.7

var watched := 0.0
var frames := 0
var gpu_sum := 0.0
var gpu_frames := 0
var done := false


## One frame. Returns the preset to suggest ("" = nothing (yet)).
func feed(delta: float, gpu_ms: float, cap_fps: int, preset: String, active: bool) -> String:
	if done or not active or delta <= 0.0 or delta > 0.5:
		return ""
	watched += delta
	frames += 1
	if gpu_ms > 0.0:
		gpu_sum += gpu_ms
		gpu_frames += 1
	if watched < WATCH_SECS:
		return ""
	done = true
	var fps := float(frames) / watched
	var cap := float(cap_fps if cap_fps > 0 else 60)
	if fps >= cap * SLOW_SHARE:
		return ""
	var frame_ms := 1000.0 / maxf(fps, 1.0)
	if gpu_frames > 0 and gpu_sum / float(gpu_frames) < frame_ms * GPU_BOUND_SHARE:
		return ""   # the processor, not the graphics card, holds it back
	return GraphicsPresets.lighter(preset)
