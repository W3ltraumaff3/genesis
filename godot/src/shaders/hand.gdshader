// The god's hand: lit, translucent warm gold with an inner glow and a cool
// blue rim (references/01-divine-hand.png); sparkle noise drifts over it.
shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec3 base : source_color = vec3(0.92, 0.62, 0.28);
uniform vec3 glow : source_color = vec3(1.0, 0.6, 0.22);
uniform vec3 rim : source_color = vec3(0.45, 0.72, 1.0);
uniform float strength = 1.0;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;

varying vec3 l_pos;

void vertex() {
	l_pos = VERTEX;
}

void fragment() {
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.2);
	float sp = texture(noise_tex, l_pos.xz * 1.3 + vec2(TIME * 0.05, TIME * 0.08)).b;
	float spark = smoothstep(0.78, 0.92, sp);
	ALBEDO = base;
	ROUGHNESS = 0.35;
	SPECULAR = 0.6;
	EMISSION = glow * (0.35 + 0.3 * sp) * strength + rim * fres * 3.0 * strength + vec3(1.0, 0.95, 0.8) * spark * 1.5 * strength;
	ALPHA = clamp(0.82 + fres * 0.2, 0.0, 1.0);
}
