// Light pool on the road ahead of a vehicle's headlamps at night (additive,
// no real light). UV.y 1 = at the lamps, 0 = far end; INSTANCE_CUSTOM.r scales
// the strength (lantern carts get a faint warm pool, cars a white cone).
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, shadows_disabled, fog_disabled;

uniform float night = 0.0;
uniform float wetness = 0.0;

varying float v_strength;
varying vec3 v_tone;

void vertex() {
	v_strength = INSTANCE_CUSTOM.r;
	v_tone = INSTANCE_CUSTOM.gba;
}

void fragment() {
	float along = UV.y;              // 1 at the lamps, 0 at the far end
	float across = abs(UV.x - 0.5) * 2.0;
	// A cone widening away from the lamps, brightest a little ahead of them.
	float width = mix(0.35, 1.0, 1.0 - along);
	float side = 1.0 - smoothstep(width * 0.55, width, across);
	float len = smoothstep(0.0, 0.55, along) * (1.0 - smoothstep(0.85, 1.0, along) * 0.6);
	float on = smoothstep(0.15, 0.45, night);
	float a = side * len * on * v_strength * (1.0 + wetness * 0.6);
	ALBEDO = v_tone * a * 0.16;
}
