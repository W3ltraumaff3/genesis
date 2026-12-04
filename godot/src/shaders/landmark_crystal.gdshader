// A crystal landmark model (Pixal3D GLB, graphics.md §8): the model's own
// texture (albedo, normal and roughness maps), with a crystal finish where
// the texture is glassy (aqua, jade, teal): smoother and more reflective, an
// aqua/rose thin-film rim, sparkles in the sun and a soft inner glow that
// brightens at night. Marble and gold keep their texture. Like the reveal
// shader it discards everything above the per-instance `reveal_y`.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec4 albedo : source_color = vec4(1.0);
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool use_albedo_tex = false;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool use_normal_tex = false;
uniform sampler2D orm_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform bool use_orm_tex = false;
uniform float roughness = 0.8;
uniform float metallic = 0.0;
uniform float night = 0.0;
uniform vec3 glow_color : source_color = vec3(0.62, 0.95, 1.0);
instance uniform float reveal_y = 100000.0;

varying float local_y;
varying vec3 w_pos;

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

void vertex() {
	local_y = VERTEX.y;
	w_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	if (local_y > reveal_y) {
		discard;
	}
	vec4 c = albedo;
	if (use_albedo_tex) {
		c *= texture(albedo_tex, UV);
	}
	vec3 a = c.rgb;
	float band = 1.0 - smoothstep(0.0, 0.35, reveal_y - local_y);
	// Glassy where the texture leans to aqua / jade (green-blue over red).
	float glassy = smoothstep(0.02, 0.12, max(a.g, a.b) - a.r);
	float rough = use_orm_tex ? texture(orm_tex, UV).g * roughness : roughness;
	float fr = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.5);
	vec3 film = mix(vec3(0.55, 1.0, 0.92), vec3(1.0, 0.72, 0.9), 0.5 + 0.5 * sin(fr * 6.0 + w_pos.y * 0.15));
	vec3 col = mix(a, a * 1.12 + film * fr * 0.3, glassy);
	ALBEDO = mix(col, col * vec3(1.08, 0.98, 0.88), band);
	ROUGHNESS = mix(rough, 0.07, glassy);
	METALLIC = mix(metallic, 0.25, glassy);
	SPECULAR = mix(0.5, 0.95, glassy);
	if (use_normal_tex) {
		NORMAL_MAP = texture(normal_tex, UV).rgb;
	}
	// Sparkles: small cells flash as the view moves (only near enough).
	vec3 cell = floor(w_pos * 2.0);
	float near = 1.0 - smoothstep(60.0, 160.0, length(VERTEX));
	float sp = pow(hash13(cell + floor(dot(VIEW, vec3(13.0, 17.0, 19.0)) * 2.0)), 28.0) * glassy * near;
	float pulse = 0.85 + 0.15 * sin(TIME * 0.5 + w_pos.y * 0.2);
	vec3 inner = mix(a, glow_color, 0.5) * glassy * (0.05 * (1.0 - night) + 0.75 * night) * pulse;
	EMISSION = vec3(1.0, 0.98, 0.94) * sp * 3.0 * (1.0 - 0.7 * night) + inner + a * 0.08 * night * (1.0 - glassy);
}
