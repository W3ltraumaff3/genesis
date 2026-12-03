// Villager parts: vertex colour (AO in alpha) times a per-instance tint, a soft
// rim light so small figures read against the ground.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

instance uniform vec4 tint : source_color = vec4(1.0);
instance uniform float highlight = 0.0;
uniform float rim = 0.25;

void fragment() {
	vec3 c = pow(clamp(COLOR.rgb, 0.0, 1.0), vec3(2.2)) * tint.rgb;   // see foliage.gdshader
	ALBEDO = c;
	ROUGHNESS = 0.78;
	SPECULAR = 0.3;
	AO = clamp(COLOR.a, 0.0, 1.0);
	AO_LIGHT_AFFECT = 0.4;
	float f = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	EMISSION = c * f * rim + vec3(1.0, 0.82, 0.45) * (0.1 + f * 1.4) * highlight;
}
