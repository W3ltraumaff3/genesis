// Villager hair (and beards): the base cap is solid, the lock cards (UV >= 0)
// sample the strand texture with alpha scissor, catch a soft sheen and sway a
// little toward their tips. Zones as in villager.gdshader (hair, ties, ribbons).
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_lambert_wrap, specular_schlick_ggx;

instance uniform vec4 c_hair : source_color = vec4(0.35, 0.2, 0.1, 1.0);
instance uniform vec4 c_hat2 : source_color = vec4(0.6, 0.2, 0.15, 1.0);
instance uniform float highlight = 0.0;

uniform sampler2D strands : source_color, filter_linear_mipmap, repeat_disable;
uniform float sway = 0.007;
uniform float rim = 0.22;
uniform float night = 0.0;   // ViewMaterials.night (0 day .. 1 night)

varying flat int zone;

void vertex() {
	zone = int(UV2.x + 0.5);
	if (UV.x >= 0.0) {
		float k = UV.y * UV.y;
		VERTEX.x += sin(TIME * 1.6 + VERTEX.y * 6.0 + VERTEX.z * 3.0) * sway * k;
		VERTEX.z += cos(TIME * 1.2 + VERTEX.x * 5.0) * sway * k;
	}
}

void fragment() {
	vec3 c = c_hair.rgb;
	if (zone == 11) c = c_hat2.rgb;
	else if (zone == 19) c = pow(vec3(0.8, 0.16, 0.12), vec3(2.2));
	else if (zone == 12) c = pow(vec3(0.52, 0.53, 0.57), vec3(2.2));
	float a = 1.0;
	float shade = 0.82;
	if (UV.x >= 0.0) {
		vec4 t = texture(strands, UV);
		a = t.a;
		shade = t.r * 1.12;
	}
	ALBEDO = c * shade;
	ALPHA = a;
	ALPHA_SCISSOR_THRESHOLD = 0.45;
	ROUGHNESS = 0.55;
	SPECULAR = 0.45;
	float fr = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	EMISSION = c * fr * rim + vec3(1.0, 0.82, 0.45) * (0.1 + fr * 1.4) * highlight;
	// Cool moonlit rim so villagers read at night like the buildings do.
	EMISSION += vec3(0.32, 0.42, 0.68) * ALBEDO * fr * 0.9 * night;
}
