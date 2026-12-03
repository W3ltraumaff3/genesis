class_name HdrScrub
extends CompositorEffect
## Safety net before depth of field, glow and next frame's SSIL: replaces
## non-finite HDR pixels (NaN/Inf) and isolated absurdly bright ones with the
## average of their sane neighbours. One small compute pass over the resolved
## colour buffer (docs/specs/graphics.md §2a, "NaN pixels"); Forward+/Mobile only.

## Isolated pixels brighter than this (linear) and FIREFLY_RATIO times their
## brightest neighbour are treated like NaN (a flash on its way to Inf).
const FIREFLY_MIN := 64.0
const FIREFLY_RATIO := 12.0
## Anything above this is never legitimate scene light.
const CEILING := 16384.0

const SOURCE := """
#version 450
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(rgba16f, set = 0, binding = 0) uniform restrict image2D color_image;
layout(push_constant, std430) uniform Params {
	vec2 size;
	float firefly_min;
	float firefly_ratio;
	float ceiling;
	float pad0;
	float pad1;
	float pad2;
} params;

float peak(vec3 c) {
	return max(c.r, max(c.g, c.b));
}

bool broken(vec3 c) {
	return any(isnan(c)) || any(isinf(c)) || peak(c) > params.ceiling || min(c.r, min(c.g, c.b)) < 0.0;
}

void main() {
	ivec2 px = ivec2(gl_GlobalInvocationID.xy);
	ivec2 sz = ivec2(params.size);
	if (px.x >= sz.x || px.y >= sz.y) {
		return;
	}
	vec4 c = imageLoad(color_image, px);
	bool bad = broken(c.rgb);
	float p = peak(c.rgb);
	if (!bad && p < params.firefly_min) {
		return;
	}
	vec3 sum = vec3(0.0);
	float n = 0.0;
	float brightest = 0.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			if (x == 0 && y == 0) {
				continue;
			}
			vec3 q = imageLoad(color_image, clamp(px + ivec2(x, y), ivec2(0), sz - 1)).rgb;
			if (broken(q)) {
				continue;
			}
			sum += q;
			n += 1.0;
			brightest = max(brightest, peak(q));
		}
	}
	if (!bad && p < brightest * params.firefly_ratio) {
		return;   // bright, but so are its neighbours: a real highlight
	}
	imageStore(color_image, px, vec4(n > 0.0 ? sum / n : vec3(0.0), 1.0));
}
"""

var _rd: RenderingDevice
var _shader: RID
var _pipeline: RID


func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
	access_resolved_color = true
	RenderingServer.call_on_render_thread(_setup)


func _setup() -> void:
	_rd = RenderingServer.get_rendering_device()
	if _rd == null:
		return
	var src := RDShaderSource.new()
	src.language = RenderingDevice.SHADER_LANGUAGE_GLSL
	src.source_compute = SOURCE
	var spirv := _rd.shader_compile_spirv_from_source(src)
	if spirv.compile_error_compute != "":
		push_error("HdrScrub: " + spirv.compile_error_compute)
		return
	_shader = _rd.shader_create_from_spirv(spirv)
	if _shader.is_valid():
		_pipeline = _rd.compute_pipeline_create(_shader)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _shader.is_valid() and _rd != null:
		_rd.free_rid(_shader)   # frees the pipeline with it


func _render_callback(_type: int, render_data: RenderData) -> void:
	if _rd == null or not _pipeline.is_valid():
		return
	var buffers := render_data.get_render_scene_buffers() as RenderSceneBuffersRD
	if buffers == null:
		return
	var size := buffers.get_internal_size()
	if size.x == 0 or size.y == 0:
		return
	var pc := PackedFloat32Array([float(size.x), float(size.y), FIREFLY_MIN, FIREFLY_RATIO, CEILING, 0.0, 0.0, 0.0]).to_byte_array()
	var gx := ceili(size.x / 8.0)
	var gy := ceili(size.y / 8.0)
	for view in buffers.get_view_count():
		var u := RDUniform.new()
		u.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
		u.binding = 0
		u.add_id(buffers.get_color_layer(view))
		var set := UniformSetCacheRD.get_cache(_shader, 0, [u])
		var list := _rd.compute_list_begin()
		_rd.compute_list_bind_compute_pipeline(list, _pipeline)
		_rd.compute_list_bind_uniform_set(list, set, 0)
		_rd.compute_list_set_push_constant(list, pc, pc.size())
		_rd.compute_list_dispatch(list, gx, gy, 1)
		_rd.compute_list_end()
