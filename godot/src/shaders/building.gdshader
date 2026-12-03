// Shared material for the procedural building kit, props, bark and rocks.
// `kind` selects the surface: procedural detail (roof tile rows, stone
// courses, plank boards, wood grain, thatch, glass panes that glow at night)
// or an ASSETS texture when `use_tex` is set. Vertex COLOR = tint (rgb) and
// ambient occlusion (a); UV in metres; UV2.x = height above the base.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform int kind = 0;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool use_tex = false;
uniform bool use_normal = false;
uniform float tex_scale = 2.0;
uniform vec3 tex_ref : source_color = vec3(1.0);   // palette colour the texture already represents
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform float night = 0.0;
uniform float wetness = 0.0;
// Per building: windows lit at night (occupied homes, busy workplaces) and a
// highlight for hover/selection.
instance uniform float lit = 1.0;
instance uniform float highlight = 0.0;
// Merged town blocks (ValleyBuildings): CUSTOM0.x = the building's slot in
// this texture (lit, highlight, origin x, origin z); 0 = a mesh of its own.
uniform sampler2D state_tex : filter_nearest, repeat_disable;
// See-through (bark only): matches foliage.gdshader.
uniform vec3 focus_pos = vec3(0.0);
uniform float see_through = 0.0;

float ign(vec2 p) {
	return fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715))));
}

varying vec3 w_pos;
varying vec3 w_nrm;
varying vec3 o_pos;
varying float v_lit;
varying float v_high;

const int PLASTER = 0;
const int TIMBER = 1;
const int ROOF = 2;
const int STONE = 3;
const int PLANKS = 4;
const int THATCH = 5;
const int CLOTH = 6;
const int GLASS = 7;
const int PLAIN = 8;
const int COBBLE = 9;
const int METAL = 10;
const int EMBER = 11;
const int BARK = 12;
const int ROCK = 13;
const int POOL = 14;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void vertex() {
	w_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	w_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	o_pos = MODEL_MATRIX[3].xyz;
	v_lit = lit;
	v_high = highlight;
	if (CUSTOM0.x > 0.5) {
		int s = int(CUSTOM0.x + 0.5);
		ivec2 px = ivec2((s % 256) * 2, s / 256);
		vec4 st = texelFetch(state_tex, px, 0);
		v_lit = st.x;
		v_high = st.y;
		o_pos = vec3(st.z, 0.0, st.w);
		// Tangents are kept in the building's own space: turn them by its yaw.
		vec2 cs = texelFetch(state_tex, px + ivec2(1, 0), 0).xy;
		// The engine built BINORMAL from the unturned tangent: keep its sign only.
		float w = dot(BINORMAL, cross(NORMAL, TANGENT)) < 0.0 ? -1.0 : 1.0;
		TANGENT = vec3(cs.x * TANGENT.x + cs.y * TANGENT.z, TANGENT.y, -cs.y * TANGENT.x + cs.x * TANGENT.z);
		BINORMAL = normalize(cross(NORMAL, TANGENT)) * w;
	}
}

void fragment() {
	if (see_through > 0.0 && PROJECTION_MATRIX[3][3] < 0.5) {
		vec3 cam = CAMERA_POSITION_WORLD;
		vec3 seg = focus_pos - cam;
		float t = clamp(dot(w_pos - cam, seg) / max(dot(seg, seg), 1.0), 0.0, 1.0);
		float radius = mix(1.5, 5.5, t) * step(t, 0.9);
		float keep = max(smoothstep(radius * 0.55, radius, distance(w_pos, cam + seg * t)), smoothstep(0.88, 0.95, t));
		keep *= smoothstep(2.5, 7.0, length(VERTEX));
		if (keep < ign(FRAGCOORD.xy)) {
			discard;
		}
	}
	// Vertex colours are authored in sRGB.
	vec3 base = pow(clamp(COLOR.rgb, 0.0, 1.0), vec3(2.2));   // see foliage.gdshader (MSAA extrapolation)
	vec2 uv = UV;
	float bh = hash12(floor(o_pos.xz * 0.37) + 0.5);
	vec3 col = base;
	float rough = 0.85;
	float spec = 0.35;
	float metal = 0.0;
	vec3 emit = vec3(0.0);
	vec3 nmap = vec3(0.5, 0.5, 1.0);
	float nmap_depth = 0.0;
	float n_lo = texture(noise_tex, w_pos.xz * 0.11 + w_pos.y * 0.07).r;
	float n_hi = texture(noise_tex, uv * 1.7).b;

	if (use_tex && kind != GLASS) {
		vec2 tuv = uv / tex_scale;
		if (kind == ROOF) {
			tuv = vec2(uv.x, uv.y) / tex_scale;
		}
		vec4 t = texture(albedo_tex, tuv);
		vec3 ratio = clamp(base / max(tex_ref, vec3(0.02)), vec3(0.4), vec3(1.8));
		col = t.rgb * ratio;
		// Large-scale variation and weathering on top of the texture.
		float blot = texture(noise_tex, uv * 0.17 + bh).r;
		col *= 0.88 + 0.24 * blot;
		if (kind == PLASTER || kind == PLANKS) {
			float grime = 1.0 - smoothstep(0.0, 1.0, UV2.x);
			col = mix(col, col * vec3(0.7, 0.68, 0.58), grime * 0.5);
		}
		if (kind == ROOF || kind == STONE) {
			float moss = smoothstep(0.66, 0.85, texture(noise_tex, w_pos.xz * 0.13 + uv * 0.04).g + n_lo * 0.3);
			col = mix(col, vec3(0.33, 0.38, 0.18) * 0.75, moss * 0.35);
		}
		if (use_normal) {
			nmap = texture(normal_tex, tuv).rgb;
			nmap_depth = 1.0;
		}
		rough = kind == ROOF ? 0.72 : 0.88;
	} else if (kind == PLASTER) {
		float blot = texture(noise_tex, uv * 0.23 + bh).r;
		col *= 0.9 + 0.2 * blot;
		col *= 0.95 + 0.08 * n_hi;
		// Weathering stains below.
		float grime = 1.0 - smoothstep(0.0, 1.1, UV2.x);
		col = mix(col, col * vec3(0.72, 0.7, 0.6), grime * 0.55);
		rough = 0.92;
	} else if (kind == TIMBER) {
		float g = texture(noise_tex, vec2(uv.x * 0.35, uv.y * 3.5)).r;
		float g2 = texture(noise_tex, vec2(uv.y * 0.35, uv.x * 3.5) + 0.5).r;
		col *= 0.75 + 0.45 * mix(g, g2, 0.5);
		rough = 0.8;
	} else if (kind == ROOF) {
		// Barrel tiles: rows along v (down the slope), staggered columns along u.
		float row_h = 0.3;
		float col_w = 0.24;
		float r = floor(uv.y / row_h);
		float fu = uv.x / col_w + 0.5 * mod(r, 2.0);
		float c = floor(fu);
		float tu = fract(fu);
		float tv = fract(uv.y / row_h);
		float h = hash12(vec2(c, r) + bh * 13.0);
		col *= 0.8 + 0.34 * h;
		col *= mix(1.0, 0.75, smoothstep(0.82, 0.95, h));
		// Overlap shadow at the top of each tile, highlight at the rounded crown.
		float crown = sin(tu * 3.14159);
		col *= mix(0.62, 1.04, smoothstep(0.0, 0.35, tv)) * (0.8 + 0.25 * crown);
		// Moss and lichen.
		float moss = smoothstep(0.62, 0.8, texture(noise_tex, w_pos.xz * 0.15 + uv * 0.05).g + n_lo * 0.3);
		col = mix(col, vec3(0.36, 0.4, 0.2) * 0.7, moss * 0.45);
		nmap = normalize(vec3(cos(tu * 3.14159) * 0.6, (tv - 0.5) * -0.6, 1.0)) * 0.5 + 0.5;
		nmap_depth = 1.0;
		rough = 0.7;
		spec = 0.4;
	} else if (kind == STONE) {
		// Irregular ashlar courses.
		float course = 0.32;
		float r = floor(uv.y / course);
		float wv = 0.45 + 0.35 * hash12(vec2(r, 3.0));
		float fu = uv.x / wv + hash12(vec2(r, 7.0));
		float c = floor(fu);
		float tu = fract(fu);
		float tv = fract(uv.y / course);
		float h = hash12(vec2(c, r));
		float edge = min(min(tu, 1.0 - tu) * wv, min(tv, 1.0 - tv) * course);
		float mortar = smoothstep(0.01, 0.035, edge);
		vec3 stone = base * (0.78 + 0.4 * h) * (0.9 + 0.2 * n_hi);
		col = mix(base * 0.45, stone, mortar);
		float moss = smoothstep(0.65, 0.85, n_lo + (1.0 - smoothstep(0.0, 0.9, UV2.x)) * 0.35);
		col = mix(col, vec3(0.3, 0.36, 0.18), moss * 0.5);
		vec2 g = vec2(tu < 0.5 ? -1.0 : 1.0, tv < 0.5 ? -1.0 : 1.0) * (1.0 - smoothstep(0.0, 0.05, edge));
		nmap = normalize(vec3(g * 0.7, 1.0)) * 0.5 + 0.5;
		nmap_depth = 1.0;
		rough = 0.92;
	} else if (kind == PLANKS) {
		float bw = 0.22;
		float c = floor(uv.x / bw);
		float tu = fract(uv.x / bw);
		float h = hash12(vec2(c, 1.0) + bh);
		float g = texture(noise_tex, vec2(uv.x * 2.0, uv.y * 0.18) + h).r;
		col *= (0.72 + 0.35 * h) * (0.8 + 0.35 * g);
		col *= smoothstep(0.0, 0.06, tu) * smoothstep(1.0, 0.94, tu) * 0.5 + 0.5;
		float grime = 1.0 - smoothstep(0.0, 0.8, UV2.x);
		col *= 1.0 - grime * 0.3;
		rough = 0.85;
	} else if (kind == THATCH) {
		float s = texture(noise_tex, vec2(uv.x * 3.0, uv.y * 0.25)).r;
		float s2 = texture(noise_tex, vec2(uv.x * 9.0, uv.y * 0.6) + 0.3).b;
		col *= 0.65 + 0.5 * s * (0.7 + 0.5 * s2);
		float rows = fract(uv.y / 0.35);
		col *= mix(0.7, 1.05, smoothstep(0.0, 0.5, rows));
		rough = 0.95;
	} else if (kind == CLOTH) {
		col *= 0.9 + 0.12 * n_hi;
		rough = 0.9;
		BACKLIGHT = col * 0.35;
	} else if (kind == GLASS) {
		// Panes with muntins; warm interior glow at night (some windows dark).
		vec2 pg = fract(uv / vec2(0.32, 0.36));
		float bar = (1.0 - smoothstep(0.0, 0.07, min(pg.x, 1.0 - pg.x))) + (1.0 - smoothstep(0.0, 0.07, min(pg.y, 1.0 - pg.y)));
		bar = clamp(bar, 0.0, 1.0);
		// Some windows stay dark even in a lit house; `lit` (per building) gates all.
		float lw = step(0.22, hash12(floor(w_pos.xz * 0.8) + floor(w_pos.y * 0.4))) * clamp(v_lit, 0.0, 1.0);
		vec3 glass = vec3(0.05, 0.07, 0.09);
		col = mix(glass, vec3(0.16, 0.1, 0.06), bar);
		rough = mix(0.08, 0.8, bar);
		spec = 0.6;
		float flick = 0.9 + 0.1 * sin(TIME * 3.0 + o_pos.x * 7.0);
		emit = vec3(1.0, 0.58, 0.22) * (1.0 - bar) * lw * night * 4.0 * flick;
		emit += vec3(1.0, 0.65, 0.3) * (1.0 - bar) * 0.04 * lw;
	} else if (kind == COBBLE) {
		float e = texture(noise_tex, uv * 0.55).g;
		float st = smoothstep(0.035, 0.14, e);
		col = mix(base * 0.4, base * (0.8 + 0.4 * texture(noise_tex, floor(uv * 3.0) / 41.0).r), st);
		rough = 0.9;
	} else if (kind == METAL) {
		col *= 0.8 + 0.3 * n_hi;
		rough = 0.45;
		metal = 0.8;
	} else if (kind == EMBER) {
		float f = texture(noise_tex, uv * 0.8 + vec2(TIME * 0.05, -TIME * 0.11)).r;
		emit = vec3(1.0, 0.42, 0.1) * (1.5 + 2.5 * f) * (0.6 + 0.4 * night + 0.4);
		col = vec3(0.1, 0.05, 0.03);
	} else if (kind == BARK) {
		float s = texture(noise_tex, vec2(uv.x * 1.6, uv.y * 0.22)).r;
		float s2 = texture(noise_tex, vec2(uv.x * 4.0, uv.y * 0.5) + 0.7).g;
		col *= 0.62 + 0.55 * s;
		col *= 0.85 + 0.25 * s2;
		if (base.r > 0.75) {
			// Birch: dark horizontal lenticels and patches.
			float m = texture(noise_tex, vec2(uv.x * 0.9, uv.y * 2.6)).b;
			col = mix(col, vec3(0.08, 0.07, 0.06), smoothstep(0.66, 0.76, m) * 0.85);
		}
		float moss = smoothstep(0.55, 0.8, n_lo) * (1.0 - smoothstep(0.0, 1.5, UV2.x));
		col = mix(col, vec3(0.28, 0.36, 0.14), moss * 0.6);
		rough = 0.95;
	} else if (kind == POOL) {
		vec2 q = w_pos.xz * 1.5;
		float r1 = texture(noise_tex, q * 0.3 + TIME * 0.05).r;
		float r2 = texture(noise_tex, q * 0.31 - TIME * 0.04).r;
		nmap = normalize(vec3((r1 - r2) * 1.5, (r1 + r2 - 1.0) * 1.5, 1.0)) * 0.5 + 0.5;
		nmap_depth = 1.0;
		rough = 0.04;
		spec = 0.8;
	} else if (kind == ROCK) {
		float a = texture(noise_tex, w_pos.xz * 0.35 + w_pos.y * 0.2).r;
		float b = texture(noise_tex, w_pos.xy * 0.5 + w_pos.zz * 0.3).g;
		col *= 0.72 + 0.4 * a;
		col *= 0.85 + 0.3 * b;
		float moss = smoothstep(0.45, 0.75, w_nrm.y + (a - 0.5) * 0.8);
		col = mix(col, vec3(0.27, 0.36, 0.13), moss * 0.75);
		rough = 0.9;
	}

	if (wetness > 0.0 && kind != GLASS && kind != EMBER) {
		col *= 1.0 - 0.24 * wetness;
		rough *= 1.0 - 0.5 * wetness;
		spec = mix(spec, 0.55, wetness);
	}
	// Night: a cool moonlit rim so buildings keep their silhouette.
	if (night > 0.0 && kind != GLASS && kind != EMBER) {
		float fr = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
		emit += vec3(0.32, 0.42, 0.68) * col * fr * 0.9 * night;
	}
	if (v_high > 0.0) {
		float f = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.5);
		emit += vec3(1.0, 0.82, 0.45) * (0.08 + f * 0.9) * v_high;
	}
	ALBEDO = col;
	ROUGHNESS = rough;
	SPECULAR = spec;
	METALLIC = metal;
	EMISSION = emit;
	AO = clamp(COLOR.a, 0.0, 1.0);
	AO_LIGHT_AFFECT = 0.25;
	if (nmap_depth > 0.0) {
		NORMAL_MAP = nmap;
		NORMAL_MAP_DEPTH = nmap_depth;
	}
}
