// Villager kit material: every surface carries a zone id (UV2.x) and baked
// ambient occlusion (UV2.y). Zones take their colour from per-instance
// palette slots (skin, clothes, hair, hat) or from fixed prop colours; the
// head front samples the painted face atlas (UV, cell chosen per instance).
// Zone ids: godot/tools/blender/villager_lib.py.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_lambert_wrap, specular_schlick_ggx;

instance uniform vec4 c_skin : source_color = vec4(0.92, 0.72, 0.58, 1.0);
instance uniform vec4 c_top : source_color = vec4(0.85, 0.8, 0.68, 1.0);
instance uniform vec4 c_accent : source_color = vec4(0.4, 0.5, 0.3, 1.0);
instance uniform vec4 c_bottom : source_color = vec4(0.35, 0.3, 0.4, 1.0);
instance uniform vec4 c_shin : source_color = vec4(0.32, 0.22, 0.14, 1.0);
instance uniform vec4 c_shoes : source_color = vec4(0.3, 0.2, 0.12, 1.0);
instance uniform vec4 c_belt : source_color = vec4(0.25, 0.15, 0.1, 1.0);
instance uniform vec4 c_apron : source_color = vec4(0.94, 0.92, 0.86, 1.0);
instance uniform vec4 c_hair : source_color = vec4(0.35, 0.2, 0.1, 1.0);
instance uniform vec4 c_hat : source_color = vec4(0.85, 0.7, 0.35, 1.0);
instance uniform vec4 c_hat2 : source_color = vec4(0.6, 0.2, 0.15, 1.0);
// x: face (0..7), y: rolled sleeves (0/1), z: bits (1 waist apron, 2 bib, 4 shawl), w: blink phase.
instance uniform vec4 opts = vec4(0.0);
instance uniform float eyes_closed = 0.0;
instance uniform float highlight = 0.0;
// Era outfit (VillagerEra flags, KitCharacterLibrary): x flags, y knee height
// (relative to the belt, in body heights). Needs the rest position in CUSTOM0
// (VillagerCuts.dress_mesh); without it (medieval meshes, hats, props) nothing changes.
instance uniform vec4 style = vec4(0.0);

uniform sampler2D face_atlas : source_color, filter_linear_mipmap, repeat_disable;
uniform float rim = 0.22;
uniform float night = 0.0;   // ViewMaterials.night (0 day .. 1 night)
uniform float ao_strength = 0.75;

varying flat int zone;
varying float ao;
// Rest position: x / H, (y - belt) / H, z / H, piece (0 none, 1 body, 2 skirt).
varying vec4 rest;

const vec3 FIXED[16] = vec3[](
	vec3(0.52, 0.53, 0.57),  // 12 metal
	vec3(0.55, 0.38, 0.22),  // 13 wood
	vec3(0.88, 0.74, 0.43),  // 14 straw
	vec3(0.91, 0.87, 0.77),  // 15 linen
	vec3(0.62, 0.6, 0.56),   // 16 stone
	vec3(0.33, 0.22, 0.14),  // 17 dark wood
	vec3(0.8, 0.53, 0.26),   // 18 bread
	vec3(0.8, 0.16, 0.12),   // 19 red
	vec3(0.32, 0.56, 0.22),  // 20 green
	vec3(0.93, 0.56, 0.15),  // 21 orange
	vec3(0.18, 0.13, 0.1),   // 22 sole
	vec3(1.0),               // 23 baby face (skin)
	vec3(1.0),               // 24 apron bib
	vec3(0.86, 0.83, 0.79),  // 25 eye white
	vec3(0.36, 0.24, 0.14),  // 26 iris
	vec3(0.04, 0.03, 0.03)   // 27 pupil
);

void vertex() {
	zone = int(UV2.x + 0.5);
	ao = UV2.y;
	rest = CUSTOM0;
	int bits = int(opts.z + 0.5);
	if ((zone == 8 && (bits & 1) == 0) || (zone == 24 && (bits & 2) == 0) || (zone == 28 && (bits & 4) == 0)) {
		// Unused apron: collapse to a point (no extra mesh or draw call).
		VERTEX = vec3(0.0);
	}
}

// Anti-aliased stripe mask (1 on the stripe), fading to its average where it would shimmer.
float stripe(float v, float freq, float duty) {
	float x = v * freq;
	float w = max(fwidth(x), 1e-4);
	float f = fract(x);
	float s = smoothstep(duty - w, duty + w, f) - smoothstep(1.0 - w, 1.0, f);
	return mix(s, 1.0 - duty, clamp(w * 2.0 - 0.5, 0.0, 1.0));
}

vec3 shirt(int flags) {
	vec3 t = c_top.rgb;
	if ((flags & 128) != 0) t = mix(t, c_hat2.rgb, stripe(rest.y, 42.0, 0.55));
	if ((flags & 256) != 0) {
		float a = stripe(rest.y, 26.0, 0.72);
		float b = stripe(rest.x + rest.z * 0.7, 26.0, 0.72);
		t = mix(t * 0.92, c_hat2.rgb, clamp((a + b) * 0.5, 0.0, 0.8));
	}
	return t;
}

// Era outfit colour of a body zone from the rest position (VillagerEra.F_* flags).
vec3 outfit(int z, vec3 c, int flags) {
	float x = rest.x;
	float y = rest.y;
	bool skirt = rest.w > 1.5;
	bool front = rest.z > 0.0;
	vec3 hem = (flags & 2) != 0 ? c_accent.rgb : ((flags & 4) != 0 ? c_bottom.rgb : shirt(flags));
	if (z == 1 || z == 2 || z == 3) {
		if (z == 1 && (skirt || (y < -0.006 && abs(x) < 0.15))) return hem;
		vec3 col = z == 3 ? c_accent.rgb : shirt(flags);
		if ((flags & 8) != 0) {
			// Jacket: the shirt only shows in the lapels' V.
			float t = clamp((y - 0.05) / 0.17, 0.0, 1.0);
			bool v = front && z != 2 && y > 0.05 && abs(x) < 0.052 * t + 0.002;
			col = v ? shirt(flags) : c_accent.rgb;
			if (!v) return col;
		}
		if ((flags & 16) != 0 && front && z != 2 && y > 0.035 && y < 0.215) {
			float tw = 0.0068 + 0.006 * (1.0 - smoothstep(0.03, 0.16, y)) + 0.004 * smoothstep(0.195, 0.205, y);
			if (abs(x) < tw) return c_hat2.rgb;
		}
		return col;
	}
	if (z == 4) {
		if (skirt) return (flags & 7) != 0 ? hem : c_bottom.rgb;
		if ((flags & 64) != 0 || ((flags & 32) != 0 && y < style.y)) return c_shin.rgb;
		return c_bottom.rgb;
	}
	if ((z == 7 || z == 12) && (flags & 8) != 0 && abs(y) < 0.04) return c_accent.rgb;
	return c;
}

void fragment() {
	vec3 c;
	if (zone == 0 || zone == 23) c = c_skin.rgb;
	else if (zone == 1) c = c_top.rgb;
	else if (zone == 2) c = mix(c_top.rgb, c_skin.rgb, opts.y);
	else if (zone == 3 || zone == 28) c = c_accent.rgb;
	else if (zone == 4) c = c_bottom.rgb;
	else if (zone == 5) c = c_shin.rgb;
	else if (zone == 6) c = c_shoes.rgb;
	else if (zone == 7) c = c_belt.rgb;
	else if (zone == 8 || zone == 24) c = c_apron.rgb;
	else if (zone == 9) c = c_hair.rgb;
	else if (zone == 10) c = c_hat.rgb;
	else if (zone == 11) c = c_hat2.rgb;
	else c = pow(FIXED[clamp(zone - 12, 0, 15)], vec3(2.2));
	int flags = int(style.x + 0.5);
	if (flags != 0 && rest.w > 0.5 && (zone <= 7 || zone == 12)) {
		c = outfit(zone, c, flags);
		if (zone == 2) c = mix(c, c_skin.rgb, opts.y);
	}
	if (zone >= 25) {
		// Modelled eyeballs: lids "close" by taking the skin colour (blinks, sleep, prayer).
		float blink_e = step(fract(TIME * 0.23 + opts.w), 0.03);
		if (eyes_closed > 0.5 || blink_e > 0.5) c = c_skin.rgb * 0.82;
	}
	if ((zone == 0 || zone == 23) && UV.x >= 0.0) {
		float blink = step(fract(TIME * 0.23 + opts.w), 0.03);
		int face = zone == 23 ? 15 : int(opts.x + 0.5) + ((eyes_closed > 0.5 || blink > 0.5) ? 8 : 0);
		vec2 cell = vec2(float(face % 4), float(face / 4));
		vec4 f = texture(face_atlas, (cell + clamp(UV, vec2(0.002), vec2(0.998))) * 0.25);
		c = mix(c, f.rgb, f.a);
	}
	// Soft storybook shading: baked contact shadows plus a slight top-down gradient.
	float occ = mix(1.0, ao, ao_strength);
	ALBEDO = c * (0.55 + 0.45 * occ);
	ROUGHNESS = (zone == 12) ? 0.45 : 0.82;
	METALLIC = (zone == 12) ? 0.35 : 0.0;
	SPECULAR = 0.3;
	AO = occ;
	AO_LIGHT_AFFECT = 0.35;
	float fr = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	EMISSION = c * fr * rim + vec3(1.0, 0.82, 0.45) * (0.1 + fr * 1.4) * highlight;
	// Cool moonlit rim so villagers read at night like the buildings do.
	EMISSION += vec3(0.32, 0.42, 0.68) * ALBEDO * fr * 0.9 * night;
}
