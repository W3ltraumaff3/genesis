// Light beams and shafts (landmarks at night, graphics.md §8): additive and
// unshaded, soft at the silhouette, fading out towards the far end. The
// vertex colour is the light; its alpha is the fade length in hundreds of
// metres measured along UV.y (metres from the beam's far end, as
// MeshBuilder.cylinder writes it). Off by day, no shadows.
shader_type spatial;
render_mode blend_add, unshaded, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform float night = 0.0;
uniform float strength = 0.7;

void fragment() {
	if (IN_SHADOW_PASS) {
		discard;
	}
	float fade_len = max(COLOR.a * 100.0, 1.0);
	float along = clamp(UV.y / fade_len, 0.0, 1.0);
	float edge = pow(abs(dot(normalize(NORMAL), VIEW)), 1.5);
	float on = smoothstep(0.15, 0.7, night);
	ALBEDO = COLOR.rgb * along * along * edge * on * strength;
	ALPHA = 1.0;
}
