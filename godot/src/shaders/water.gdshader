// Stylised river/pond water: depth-tinted refraction of the bed, two
// scrolling normal layers, fresnel sky reflection with sun glints, soft
// shoreline foam and a little sparkle.
shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform vec3 shallow_color : source_color = vec3(0.32, 0.66, 0.64);
uniform vec3 deep_color : source_color = vec3(0.04, 0.24, 0.34);
uniform vec3 foam_color : source_color = vec3(0.95, 0.97, 0.95);
uniform float clarity = 1.1;          // metres to reach deep colour
uniform float refraction = 0.035;
uniform float foam_amount = 1.0;
uniform vec2 flow = vec2(0.0, 0.25);  // m/s
uniform float night = 0.0;
uniform float rain = 0.0;

varying vec3 w_pos;
varying vec3 v_flow;   // xy flow direction (-1..1), z steepness

void vertex() {
	w_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_flow = vec3(COLOR.rg * 2.0 - 1.0, COLOR.b);
}

vec3 scene_world(vec2 uv, float depth, mat4 inv_proj, mat4 inv_view) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec4 ndc = vec4(vec3(uv, depth) * 2.0 - 1.0, 1.0);   // OpenGL: depth -1..1
#else
	vec4 ndc = vec4(uv * 2.0 - 1.0, depth, 1.0);
#endif
	vec4 v = inv_proj * ndc;
	v.xyz /= v.w;
	return (inv_view * vec4(v.xyz, 1.0)).xyz;
}

void fragment() {
	vec2 p = w_pos.xz;
	// Flow map (two phases so the texture never stretches): rivers follow the
	// surface gradient, still water drifts gently.
	vec2 fdir = length(v_flow.xy) > 0.05 ? v_flow.xy * (0.6 + v_flow.z * 1.6) : flow * 0.6;
	float ph0 = fract(TIME * 0.25);
	float ph1 = fract(TIME * 0.25 + 0.5);
	float wgt = abs(ph0 * 2.0 - 1.0);
	vec2 base1 = p * 0.09;
	vec2 base2 = p * 0.21;
	vec3 na = texture(normal_tex, base1 - fdir * ph0 * 0.35).xyz * 2.0 - 1.0;
	vec3 nb = texture(normal_tex, base1 - fdir * ph1 * 0.35 + 0.5).xyz * 2.0 - 1.0;
	vec3 n1 = mix(na, nb, wgt);
	vec3 n2 = texture(normal_tex, base2 + vec2(TIME * 0.02, -TIME * 0.015)).xyz * 2.0 - 1.0;
	vec3 nm = normalize(vec3(n1.xy * (1.0 + v_flow.z) + n2.xy * 0.7, 1.6));
	// Rain: expanding ripple rings on a jittered grid.
	if (rain > 0.0) {
		vec2 cell = floor(p * 1.6);
		vec2 f = fract(p * 1.6) - 0.5;
		float h = fract(sin(dot(cell, vec2(12.9898, 78.233))) * 43758.5453);
		float t = fract(TIME * 1.3 + h);
		float r = length(f - (vec2(h, fract(h * 7.3)) - 0.5) * 0.5);
		float ring = (1.0 - smoothstep(0.0, 0.05, abs(r - t * 0.45))) * (1.0 - t);
		nm.xy += normalize(f + 1e-4) * ring * 1.5 * rain;
		nm = normalize(nm);
	}
	NORMAL_MAP = nm * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 0.6;

	float d0 = texture(depth_tex, SCREEN_UV).r;
	vec3 bed = scene_world(SCREEN_UV, d0, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX);
	float depth = max(w_pos.y - bed.y, 0.0);
	// Refract, but never pick up things in front of the water.
	vec2 ruv = SCREEN_UV + nm.xy * refraction * clamp(depth, 0.0, 1.0);
	float d1 = texture(depth_tex, ruv).r;
	vec3 bed1 = scene_world(ruv, d1, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX);
	if (bed1.y > w_pos.y) {
		ruv = SCREEN_UV;
	} else {
		depth = max(w_pos.y - bed1.y, 0.0);
	}
	vec3 refr = textureLod(screen_tex, ruv, clamp(depth * 0.8, 0.0, 2.5)).rgb;
	float trans = exp(-depth / clarity);
	vec3 water = mix(deep_color, shallow_color, trans);
	// View-dependent: grazing angles reflect more.
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	vec3 body = refr * mix(water * 1.7, vec3(0.9, 1.0, 1.0), trans * 0.45) * (1.0 - fres * 0.6);

	// Shoreline foam: thin band where depth is small, broken up by noise.
	float fn = texture(noise_tex, p * 0.35 + vec2(TIME * 0.03, TIME * 0.02)).g;
	float fn2 = texture(noise_tex, p * 0.9 - TIME * 0.05).b;
	float band = 1.0 - smoothstep(0.0, 0.32 + fn * 0.25, depth);
	float foam = band * smoothstep(0.35, 0.7, fn2 + band * 0.4) * foam_amount;
	float ripples = smoothstep(0.62, 0.9, fn2) * (1.0 - smoothstep(0.0, 0.8, depth)) * 0.25 * foam_amount;
	// Rapids: white water where the river drops.
	float rapids = smoothstep(0.25, 0.8, v_flow.z) * smoothstep(0.4, 0.75, texture(noise_tex, p * 0.5 - fdir * TIME * 0.6).g);
	foam = clamp(foam + ripples + rapids, 0.0, 1.0);

	ALBEDO = mix(water * 0.18, foam_color, foam);
	EMISSION = body * (1.0 - foam) * (1.0 - night * 0.6);
	ROUGHNESS = mix(0.04, 0.6, foam);
	METALLIC = 0.0;
	SPECULAR = 0.6;
	// Fade the edge where the surface meets the shore.
	ALPHA = clamp(depth * 6.0, 0.0, 1.0) * 0.6 + 0.4;
}
