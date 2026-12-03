// Fireflies (valley_ambient.gd): small camera-facing glows low over meadows,
// forest edges and banks. Each one flashes for about half a second every few
// seconds (long dark phases), rising a little while it glows, and drifts
// slowly. Instance origin = resting point; INSTANCE_CUSTOM.r = seed.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, skip_vertex_transform, fog_disabled;

uniform float clock = 0.0;
uniform float fade = 0.0;      // night, weather and camera distance (0..1)
uniform float size = 0.32;     // quad size (m); the bright core is much smaller
uniform vec3 color : source_color = vec3(0.85, 1.0, 0.35);

varying float v_glow;

void vertex() {
	float seed = INSTANCE_CUSTOM.r;
	vec3 base = MODEL_MATRIX[3].xyz;
	float period = 3.5 + 2.5 * fract(seed * 7.31);
	float cyc = fract(clock / period + seed);
	// A soft flash of about half a second, sometimes a double flash, then
	// darkness for the rest of the cycle.
	float flash = smoothstep(0.0, 0.04, cyc) * (1.0 - smoothstep(0.08, 0.16, cyc));
	if (fract(seed * 3.7) > 0.6) {
		flash = max(flash, smoothstep(0.2, 0.23, cyc) * (1.0 - smoothstep(0.25, 0.31, cyc)));
	}
	vec3 drift = vec3(sin(clock * 0.21 + seed * 30.0), 0.4 * sin(clock * 0.17 + seed * 11.0), sin(clock * 0.19 + seed * 7.0)) * 0.7;
	vec3 world = base + drift + vec3(0.0, 0.25 * smoothstep(0.0, 0.12, cyc), 0.0);
	vec3 view = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
	v_glow = flash * fade;
	VERTEX = v_glow > 0.002 ? view + vec3(VERTEX.xy * size, 0.0) : vec3(0.0, 0.0, 10.0);
}

void fragment() {
	float r = length(UV - vec2(0.5)) * 2.0;
	float core = smoothstep(0.28, 0.0, r);
	float halo = smoothstep(1.0, 0.0, r) * smoothstep(1.0, 0.0, r) * 0.3;
	ALBEDO = color * (core * 1.3 + halo) * v_glow;
}
