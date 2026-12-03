// Ambient birds (bird_layer.gd). Every bird of a flock replays the flock's
// recent path from a small history texture (BirdFlocks), a fixed delay behind
// the leader, offset in the path frame with its own weave; it banks into turns,
// flaps in bursts or glides, lands on its own spot, walks, pecks, paddles or
// perches. The wings are bent without bones: hinges at the shoulder and the
// wrist (|x| from the species metrics), with flap, glide sweep, upstroke fold
// and a full fold when sitting.
//
// One material per species (uniforms below); the far mesh's zones are +32.
// Instance data (MultiMesh): INSTANCE_CUSTOM = (flock row, seed, size, delay);
// transform columns are raw data: x = (slot right, slot up, palette variant),
// y = (ground yaw, slope dx, slope dz), z = (walk radius, spot kind, -), origin =
// landing spot. The node sits at the world origin; this shader positions the
// bird itself (skip_vertex_transform).
shader_type spatial;
render_mode skip_vertex_transform, cull_disabled, diffuse_burley, specular_schlick_ggx;

const int HIST = 32;
const float DT = 0.1;

uniform sampler2D hist : filter_nearest, repeat_disable;
uniform sampler2D palette : source_color, filter_nearest, repeat_disable;
uniform int head_col = 0;      // history column of the newest sample
uniform float head_age = 0.0;  // seconds since the newest sample
uniform float clock = 0.0;     // seconds (wrapped)

uniform vec4 hinge;   // shoulder |x|, wrist |x|, span |x|, standing height
uniform vec4 flap;    // beat Hz, amplitude, mean angle, hand lag (rad)
uniform vec4 glide;   // dihedral, hand sweep, upstroke fold (rad), tail spread
uniform vec4 motion;  // burst period (s), burst on fraction, weave amplitude (m), pattern
uniform vec4 look;    // palette row, roughness, sheen, mottle
uniform vec4 look2;   // mottle of the variant, dark wing tips below, weave Hz, -
uniform vec4 lodv;    // -, LOD distance, size, -

varying float v_zone;
varying float v_ao;
varying float v_alt;
varying float v_tint;
varying float v_span;
varying vec3 v_local;

mat3 rot_x(float a) { float c = cos(a); float s = sin(a); return mat3(vec3(1.0, 0.0, 0.0), vec3(0.0, c, s), vec3(0.0, -s, c)); }
mat3 rot_y(float a) { float c = cos(a); float s = sin(a); return mat3(vec3(c, 0.0, -s), vec3(0.0, 1.0, 0.0), vec3(s, 0.0, c)); }
mat3 rot_z(float a) { float c = cos(a); float s = sin(a); return mat3(vec3(c, s, 0.0), vec3(-s, c, 0.0), vec3(0.0, 0.0, 1.0)); }

vec4 fetch(int k, int texel, int row) {
	return texelFetch(hist, ivec2((k % HIST) * 2 + texel, row), 0);
}

void vertex() {
	int row = int(INSTANCE_CUSTOM.r + 0.5);
	float seed = INSTANCE_CUSTOM.g;
	float bsize = INSTANCE_CUSTOM.b;
	float delay = INSTANCE_CUSTOM.a;
	vec3 slot = MODEL_MATRIX[0].xyz;
	vec3 gd = MODEL_MATRIX[1].xyz;
	vec3 wd = MODEL_MATRIX[2].xyz;
	vec3 spot = MODEL_MATRIX[3].xyz;
	float tc = clock;

	// --- the flock path at this bird's delay (Catmull-Rom) ---
	float back = clamp((delay - head_age) / DT, 1.0, float(HIST) - 3.0);
	float kf = float(head_col + HIST * 4) - back;
	float k0f = floor(kf);
	float t = kf - k0f;
	int k0 = int(k0f);
	vec3 a = fetch(k0 - 1, 0, row).xyz;
	vec4 b4 = fetch(k0, 0, row);
	vec4 c4 = fetch(k0 + 1, 0, row);
	vec3 b = b4.xyz;
	vec3 c = c4.xyz;
	vec3 d = fetch(k0 + 2, 0, row).xyz;
	vec3 k1 = -a + c;
	vec3 k2 = 2.0 * a - 5.0 * b + 4.0 * c - d;
	vec3 k3 = -a + 3.0 * b - 3.0 * c + d;
	vec3 P = 0.5 * (2.0 * b + k1 * t + k2 * t * t + k3 * t * t * t);
	vec3 V = 0.5 * (k1 + 2.0 * k2 * t + 3.0 * k3 * t * t) / DT;
	float bank = mix(b4.w, c4.w, t);
	vec4 st = mix(fetch(k0, 1, row), fetch(k0 + 1, 1, row), t);
	float land_raw = clamp(st.x, 0.0, 1.0);
	float land = smoothstep(0.0, 1.0, land_raw);
	float hide = clamp(st.z, 0.0, 1.0);

	// --- flight frame, weave and bank ---
	float spd = length(V);
	vec3 fwd = spd > 0.3 ? V / spd : vec3(sin(gd.x), 0.0, cos(gd.x));
	vec3 right = cross(fwd, vec3(0.0, 1.0, 0.0));
	right = length(right) > 1e-3 ? normalize(right) : vec3(1.0, 0.0, 0.0);
	vec3 up = cross(right, fwd);
	float wa = motion.z;
	float wf = look2.z * TAU;
	float f1 = wf * (0.7 + 0.6 * fract(seed * 7.13));
	float f2 = wf * (0.6 + 0.5 * fract(seed * 3.71));
	float f3 = wf * (0.5 + 0.5 * fract(seed * 5.19));
	// Weave: sideways, up (never below the path) and along the path.
	vec3 w = vec3(wa * sin(tc * f1 + seed * 40.0), 0.2 * wa * (1.0 + sin(tc * f2 + seed * 77.0)), 0.5 * wa * sin(tc * f3 + seed * 13.0));
	vec3 wv = vec3(wa * f1 * cos(tc * f1 + seed * 40.0), 0.2 * wa * f2 * cos(tc * f2 + seed * 77.0), 0.5 * wa * f3 * cos(tc * f3 + seed * 13.0));
	float acc_r = -wa * f1 * f1 * sin(tc * f1 + seed * 40.0);
	vec3 fwd_h = length(fwd.xz) > 0.05 ? normalize(vec3(fwd.x, 0.0, fwd.z)) : fwd;
	vec3 fly_p = P + right * (slot.x + w.x) + up * (slot.y + w.y) + fwd_h * w.z;
	vec3 fly_f = normalize(V + right * wv.x + up * wv.y + fwd_h * (wv.z + 0.01));
	float fly_bank = clamp(bank - atan(acc_r / 9.81), -1.2, 1.2);

	// --- on the ground, perch or water ---
	int kind = int(wd.y + 0.5);
	int pattern = int(motion.w + 0.5);
	float u = tc * (0.35 + 0.3 * seed);
	float hop = 0.0;
	if (pattern == 3) {
		// Songbirds hop: the walk advances in jumps.
		float hp = tc * (1.6 + 0.8 * seed);
		u = (floor(hp) + smoothstep(0.0, 0.35, fract(hp))) * 0.6;
		hop = sin(PI * clamp(fract(hp) / 0.35, 0.0, 1.0));
	}
	float wr = kind == 1 ? 0.0 : wd.x;
	vec2 walk = wr * vec2(sin(u * 0.53 + seed * 9.0), sin(u * 0.41 + seed * 5.0));
	vec2 walk_v = wr * vec2(0.53 * cos(u * 0.53 + seed * 9.0), 0.41 * cos(u * 0.41 + seed * 5.0));
	float yaw = length(walk_v) > 0.06 * max(wr, 0.01) && wr > 0.0 ? atan(walk_v.x, walk_v.y) : gd.x + 0.6 * sin(tc * 0.11 + seed * 8.0);
	float pitch = 0.0;
	if (kind == 0) {
		pitch = -0.6 * smoothstep(0.7, 0.95, sin(tc * 1.3 * (0.8 + 0.4 * seed) + seed * 20.0));
	} else if (kind == 2) {
		pitch = -1.25 * smoothstep(0.96, 1.0, sin(tc * 0.23 + seed * 31.0));
	}
	float S = lodv.z * bsize;
	vec3 G = spot + vec3(walk.x, dot(gd.yz, walk), walk.y);
	G.y += hinge.w * S + (kind == 0 ? 0.035 * S * hop : 0.0);
	if (kind == 2) {
		G.y += 0.012 * sin(tc * 1.3 + seed * 5.0);
	}
	vec3 g_f = vec3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch));

	// --- blend flight and ground ---
	float trans = 4.0 * land_raw * (1.0 - land_raw);
	vec3 pos = mix(fly_p, G, land);
	vec3 bf = normalize(mix(fly_f, g_f, land) + vec3(0.0, 0.8 * trans, 0.0));
	float roll = fly_bank * (1.0 - land);
	vec3 br = cross(bf, vec3(0.0, 1.0, 0.0));
	br = length(br) > 1e-3 ? normalize(br) : right;
	vec3 bu = cross(br, bf);
	vec3 rr = br * cos(roll) + bu * sin(roll);
	vec3 ru = bu * cos(roll) - br * sin(roll);

	// --- distance: LOD choice, a slightly larger silhouette far away ---
	vec3 cam = MAIN_CAM_INV_VIEW_MATRIX[3].xyz;
	float dist = length(pos - cam);
	bool near_mesh = dist < lodv.y * (0.85 + 0.3 * seed);
	float zone_raw = UV.x;
	bool far_mesh = zone_raw > 31.5;
	float zone_f = far_mesh ? zone_raw - 32.0 : zone_raw;
	if (far_mesh == near_mesh || hide > 0.995 || dist > 900.0) {
		// Behind the camera, every vertex on one point: nothing is rasterised.
		VERTEX = vec3(0.0, 0.0, 10.0);
		NORMAL = vec3(0.0, 0.0, 1.0);
		v_span = 0.0;
		v_local = vec3(0.0);
	} else {
		S *= clamp(dist / 45.0, 1.0, 1.6) * (1.0 - hide);

		// --- wings: flap, glide, fold ---
		float ph = fract(tc / motion.x + seed);
		float pat = smoothstep(0.0, 0.04, ph) * (1.0 - smoothstep(motion.y - 0.05, motion.y, ph));
		float flock_flap = clamp(st.y, 0.0, 1.0);
		float flapw;
		float fold = land;
		if (pattern == 0) {
			flapw = flock_flap;
		} else if (pattern == 2) {
			flapw = max(flock_flap, pat);
		} else {
			flapw = flock_flap * pat;
		}
		if (pattern == 3) {
			fold = max(fold, flock_flap * (1.0 - pat) * 0.9);
		}
		flapw = max(flapw * (1.0 - land), trans);
		float hz = flap.x * (0.92 + 0.16 * seed) * (1.0 + 0.3 * trans);
		float phase = tc * hz * TAU + seed * TAU;
		float arm = mix(glide.x, flap.z + flap.y * sin(phase), flapw) * (1.0 - fold);
		float hand = mix(glide.x * 0.5, flap.y * 0.55 * sin(phase - flap.w), flapw) * (1.0 - fold);
		float sweep = mix(glide.y, glide.z * max(0.0, cos(phase)), flapw) * (1.0 - fold);

		vec3 v = VERTEX;
		vec3 n = NORMAL;
		int zone = int(zone_f + 0.5);
		v_span = 0.0;
		if (zone == 8 || zone == 9 || zone == 14) {
			float sx = v.x < 0.0 ? -1.0 : 1.0;
			vec3 p = vec3(abs(v.x) - hinge.x, v.y, v.z);
			vec3 nn = vec3(n.x * sx, n.y, n.z);
			v_span = clamp(p.x / max(hinge.z - hinge.x, 1e-3), 0.0, 1.0);
			// Folded, the feathers slide over each other: a narrow wing, no fan.
			p.z *= mix(1.0, 0.4, fold);
			float arm_len = hinge.y - hinge.x;
			float arm_scale = mix(1.0, 0.25, fold);
			if (p.x > arm_len) {
				mat3 rh = rot_z(hand) * rot_y(-sweep);
				p = vec3(arm_len * arm_scale, 0.0, 0.0) + rh * (p - vec3(arm_len, 0.0, 0.0));
				nn = rh * nn;
			} else {
				p.x *= arm_scale;
			}
			mat3 ra = rot_z(-0.75 * fold) * rot_y(-1.5 * fold) * rot_z(arm);
			p = ra * p;
			nn = ra * nn;
			p.x += hinge.x * (1.0 - 0.3 * fold);
			p.y -= 0.12 * hinge.x * fold;
			v = vec3(p.x * sx, p.y, p.z);
			n = vec3(nn.x * sx, nn.y, nn.z);
		} else if (zone == 10) {
			v.x *= 1.0 + glide.w * (1.0 - flapw) * (1.0 - land);
		} else if (zone == 11) {
			v.y = mix(-0.33 * hinge.w, v.y, land);
		}
		v_local = VERTEX;
		float bob = -0.05 * hinge.z * cos(phase) * flapw;
		vec3 world = pos + (rr * v.x + ru * (v.y + bob) - bf * v.z) * S;
		vec3 nw = rr * n.x + ru * n.y - bf * n.z;
		VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
		NORMAL = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);
	}
	v_zone = zone_f;
	v_ao = UV.y;
	v_alt = slot.z;
	v_tint = 0.9 + 0.18 * fract(seed * 13.7);
}

float hash3(vec3 p) {
	return fract(sin(dot(floor(p), vec3(12.9898, 78.233, 37.719))) * 43758.5453);
}

void fragment() {
	int zone = int(v_zone + 0.5);
	bool wing = zone == 8 || zone == 9 || zone == 14;
	int pz = zone;
	if (wing && !FRONT_FACING) {
		pz = zone == 8 ? 16 : 17;
	}
	int prow = int(look.x + 0.5) + (v_alt > 0.5 ? 1 : 0);
	vec3 col = texelFetch(palette, ivec2(pz, prow), 0).rgb;
	if (zone == 9 || zone == 14 || zone == 10) {
		// Separate flight feathers: faint bands along the span / tail.
		float k = zone == 10 ? v_local.x * 260.0 : v_span * 44.0;
		col *= 0.86 + 0.14 * smoothstep(-0.4, 0.4, sin(k));
	}
	if (wing && !FRONT_FACING) {
		col = mix(col, col * 0.25, look2.y * smoothstep(0.78, 0.95, v_span));
	}
	float mottle = v_alt > 0.5 ? max(look.w, look2.x) : look.w;
	if (mottle > 0.0 && zone != 6 && zone != 7 && zone != 11) {
		float nz = hash3(v_local * vec3(90.0, 150.0, 70.0));
		col *= 1.0 - mottle * 0.38 * nz;
	}
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	col += look.z * vec3(0.03, 0.04, 0.09) * fres;
	ALBEDO = col * v_tint * mix(1.0, v_ao, 0.85);
	// Feathers are matt; only the body plumage of glossy species shines a little.
	ROUGHNESS = zone == 7 ? 0.15 : (wing || zone == 10 ? max(look.y, 0.85) : look.y);
	SPECULAR = zone == 7 ? 0.8 : (wing || zone == 10 ? 0.08 : 0.25 + 0.1 * look.z);
	if (wing || zone == 10) {
		BACKLIGHT = col * 0.3;
	}
}
