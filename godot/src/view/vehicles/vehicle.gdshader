// Shared material for VehicleKit meshes (graphics.md §7). One surface per
// mesh: UV2.x = surface kind, UV2.y = pivot height of swinging legs.
// Per instance (MultiMesh custom data): rgb = paint (sRGB), a = tint * 8 +
// light bits * 2 + leg phase (0..1); light bits: 1 lamps on, 2 braking.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform float night = 0.0;
uniform float wetness = 0.0;

const int PAINT = 0;
const int TRIM = 1;
const int WOOD = 2;
const int METAL = 3;
const int IRON = 4;
const int GLASS = 5;
const int WINDOW = 6;
const int LAMP_F = 7;
const int LAMP_R = 8;
const int LANTERN = 9;
const int CLOTH = 10;
const int TINT = 11;
const int RUBBER = 12;
const int HIDE = 13;
const int SKIN = 14;
const int LEG_A = 15;
const int LEG_B = 16;
const int CANVAS = 17;

// Clothes and canvas colours (VehicleKit.TINTS, same order).
const vec3 TINTS[16] = vec3[16](
	vec3(0.42, 0.32, 0.22), vec3(0.52, 0.18, 0.14), vec3(0.22, 0.3, 0.45), vec3(0.32, 0.4, 0.24),
	vec3(0.62, 0.56, 0.42), vec3(0.18, 0.18, 0.2), vec3(0.55, 0.45, 0.3), vec3(0.72, 0.68, 0.6),
	vec3(0.3, 0.22, 0.3), vec3(0.68, 0.38, 0.16), vec3(0.25, 0.42, 0.5), vec3(0.75, 0.74, 0.72),
	vec3(0.45, 0.12, 0.2), vec3(0.14, 0.2, 0.3), vec3(0.58, 0.5, 0.18), vec3(0.85, 0.35, 0.25));

varying flat int v_kind;
varying flat vec3 v_paint;
varying flat vec3 v_tint;
varying flat float v_bits;
varying vec3 w_pos;

void vertex() {
	v_kind = int(UV2.x + 0.5);
	float a = INSTANCE_CUSTOM.a;
	float t = floor(a / 8.0);
	float rem = a - t * 8.0;
	float bits = floor(rem / 2.0);
	float phase = rem - bits * 2.0;
	v_bits = bits;
	v_paint = pow(clamp(INSTANCE_CUSTOM.rgb, vec3(0.0), vec3(1.0)), vec3(2.2));
	v_tint = pow(TINTS[clamp(int(t), 0, 15)], vec3(2.2));
	if (v_kind == LEG_A || v_kind == LEG_B) {
		// Legs swing from the hip: a shear along the direction of travel.
		float s = sin(phase * 6.2831853) * (v_kind == LEG_A ? 1.0 : -1.0);
		float pivot = max(UV2.y, 0.1);
		float f = clamp((pivot - VERTEX.y) / pivot, 0.0, 1.0);
		VERTEX.z += s * f * pivot * 0.38;
		VERTEX.y += max(0.0, s) * f * pivot * 0.06;
	}
	w_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 base = pow(clamp(COLOR.rgb, 0.0, 1.0), vec3(2.2));
	vec3 col = base;
	float rough = 0.8;
	float spec = 0.4;
	float metal = 0.0;
	vec3 emit = vec3(0.0);
	float lamps = mod(v_bits, 2.0);
	float brake = step(1.5, v_bits);
	float on = smoothstep(0.15, 0.45, night) * lamps;
	float n_hi = texture(noise_tex, UV * 1.3).b;
	if (v_kind == PAINT) {
		col = v_paint * base;
		rough = 0.28;
		spec = 0.55;
		CLEARCOAT = 0.5;
		CLEARCOAT_ROUGHNESS = 0.15;
	} else if (v_kind == TRIM) {
		rough = 0.4;
		spec = 0.5;
	} else if (v_kind == WOOD) {
		float g = texture(noise_tex, vec2(UV.x * 0.4, UV.y * 3.0)).r;
		col *= 0.75 + 0.45 * g;
		rough = 0.85;
	} else if (v_kind == METAL) {
		rough = 0.3;
		metal = 0.85;
	} else if (v_kind == IRON) {
		col *= 0.85 + 0.25 * n_hi;
		rough = 0.6;
		metal = 0.5;
	} else if (v_kind == GLASS || v_kind == WINDOW) {
		col = vec3(0.035, 0.045, 0.06);
		rough = 0.05;
		spec = 0.9;
		if (v_kind == WINDOW) {
			// Lit interiors at night (trams, buses, coaches, trains).
			emit = vec3(1.0, 0.78, 0.5) * 0.45 * on;
			col = mix(col, vec3(0.35, 0.28, 0.2), 0.5 * on);
		}
	} else if (v_kind == LAMP_F) {
		col = vec3(0.85, 0.85, 0.8);
		rough = 0.1;
		emit = vec3(1.0, 0.93, 0.78) * 7.0 * on;
	} else if (v_kind == LAMP_R) {
		col = vec3(0.45, 0.04, 0.03);
		rough = 0.15;
		emit = vec3(1.0, 0.06, 0.03) * (2.5 * on + 5.0 * brake * max(on, 0.35));
	} else if (v_kind == LANTERN) {
		col = vec3(0.6, 0.45, 0.25);
		float flick = 0.85 + 0.15 * sin(TIME * 9.0 + w_pos.x * 3.1 + w_pos.z * 1.7);
		emit = vec3(1.0, 0.55, 0.2) * 4.5 * on * flick;
	} else if (v_kind == CLOTH) {
		col *= 0.9 + 0.15 * n_hi;
		rough = 0.92;
		BACKLIGHT = col * 0.3;
	} else if (v_kind == CANVAS) {
		col = v_paint * base;
		col *= 0.88 + 0.18 * texture(noise_tex, UV * 0.8).r;
		rough = 0.95;
		BACKLIGHT = col * 0.45;
	} else if (v_kind == TINT) {
		col = v_tint * base;
		col *= 0.9 + 0.15 * n_hi;
		rough = 0.92;
		BACKLIGHT = col * 0.3;
	} else if (v_kind == RUBBER) {
		col = vec3(0.03);
		rough = 0.85;
	} else if (v_kind == HIDE || v_kind == LEG_A || v_kind == LEG_B) {
		col *= 0.9 + 0.18 * texture(noise_tex, UV * 2.5).r;
		rough = 0.75;
	} else if (v_kind == SKIN) {
		rough = 0.6;
		spec = 0.3;
	}
	if (wetness > 0.0 && v_kind != GLASS && v_kind != WINDOW) {
		col *= 1.0 - 0.2 * wetness;
		rough *= 1.0 - 0.45 * wetness;
	}
	// Night: the same cool moonlit rim as the buildings so silhouettes read.
	if (night > 0.0) {
		float fr = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
		emit += vec3(0.32, 0.42, 0.68) * col * fr * 0.9 * night;
	}
	ALBEDO = col;
	ROUGHNESS = rough;
	SPECULAR = spec;
	METALLIC = metal;
	EMISSION = emit;
	AO = clamp(COLOR.a, 0.0, 1.0);
	AO_LIGHT_AFFECT = 0.25;
}
