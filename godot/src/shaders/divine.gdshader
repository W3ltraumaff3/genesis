// Additive divine light for effect meshes (pillars, rings, sweeps, the hand):
// emissive colour with a vertical fade (UV2.x = height above base), scrolling
// sparkle noise, fresnel rim and a lifetime fade driven by `strength`.
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, shadows_disabled;

uniform vec3 color : source_color = vec3(1.0, 0.85, 0.45);
uniform vec3 rim_color : source_color = vec3(0.55, 0.75, 1.0);
uniform float strength = 1.0;
uniform float height = 10.0;
uniform float scroll = 0.6;
uniform float rim = 1.0;
uniform float fade_top = 1.0;
uniform float edge_soft = 0.0;   // 1 = bright core, fading silhouette edges (light pillars)
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;

varying float v_h;

void vertex() {
	v_h = UV2.x;
}

void fragment() {
	float n = texture(noise_tex, vec2(UV.x * 0.35, UV.y * 0.12 - TIME * scroll)).r;
	float n2 = texture(noise_tex, vec2(UV.x * 0.9 + 0.3, UV.y * 0.3 - TIME * scroll * 1.7)).b;
	float fv = 1.0 - smoothstep(height * 0.35, height, v_h) * fade_top;
	float fres = pow(1.0 - abs(dot(NORMAL, VIEW)), 2.0);
	vec3 c = color * (0.55 + 0.9 * n * n2) + rim_color * fres * rim;
	float edge = mix(0.6 + 0.4 * fres, 1.0 - fres * 0.95, edge_soft);
	ALBEDO = c * strength * fv * edge;
}
