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
// Facade windows (graphics.md §8): 0 none, 1 punched, 2 ribbon, 3 curtain
// wall, 4 factory sash. Bays from UV2.y (bay width, m) along u; floors of
// `floor_h` up from the facade's bottom (v = -height). win = window width and
// height (fractions of bay and floor), sill (fraction), pane size (m).
uniform int facade = 0;
uniform float floor_h = 3.2;
uniform vec4 win = vec4(0.5, 0.55, 0.25, 0.35);
uniform vec3 win_light : source_color = vec3(1.0, 0.62, 0.28);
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
const int BRICK = 15;
const int ASHLAR = 16;
const int IRON = 17;
const int CONCRETE = 18;
const int STEEL = 19;
const int ASPHALT = 20;
const int SLATE = 21;
const int COPPER = 22;
const int PAVING = 23;
const int BALLAST = 24;
const int LAMP = 25;
const int CRYSTAL = 26;
const int MIRROR = 27;
const int FALLS = 28;

// Anti-aliased grid line: 1 on a line of half-width `hw` (cell units).
float grid_line(float x, float hw) {
	float f = fract(x);
	float d = min(f, 1.0 - f);
	float w = fwidth(x);
	return 1.0 - smoothstep(hw - w, hw + w, d);
}

// Fades fine procedural detail out where a cell gets smaller than a few pixels.
float detail_fade(vec2 cell) {
	vec2 fw = fwidth(cell);
	return 1.0 - smoothstep(0.18, 0.45, max(fw.x, fw.y));
}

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
		if (kind == IRON || kind == STEEL) {
			metal = 0.5;
			rough = 0.5;
			spec = 0.5;
		} else if (kind == COPPER) {
			metal = 0.25;
			rough = 0.6;
		} else if (kind == SLATE) {
			rough = 0.6;
			spec = 0.45;
		}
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

	if (!use_tex && kind == BRICK) {
		// Running bond, stylised (0.42 x 0.14 m) so it reads at game scale.
		vec2 bc = vec2(uv.x / 0.42, uv.y / 0.14);
		float r = floor(bc.y);
		bc.x += 0.5 * mod(r, 2.0);
		float h = hash12(floor(bc) + bh * 7.0);
		float fade = detail_fade(bc);
		float mortar = max(grid_line(bc.x, 0.035), grid_line(bc.y, 0.07)) * fade;
		vec3 brick = base * (0.8 + 0.36 * h * fade) * (0.9 + 0.2 * n_hi);
		col = mix(brick, base * 0.55 + vec3(0.12), mortar * 0.55);
		col *= 1.0 - (1.0 - smoothstep(0.0, 2.5, UV2.x)) * 0.15;
		nmap = normalize(vec3(0.0, mortar * 0.6, 1.0)) * 0.5 + 0.5;
		nmap_depth = 0.6;
		rough = 0.9;
	} else if (!use_tex && kind == ASHLAR) {
		vec2 bc = vec2(uv.x / 0.95, uv.y / 0.48);
		float r = floor(bc.y);
		bc.x += 0.37 * mod(r, 3.0);
		float h = hash12(floor(bc) + bh * 3.0);
		float fade = detail_fade(bc);
		float joint = max(grid_line(bc.x, 0.012), grid_line(bc.y, 0.022)) * fade;
		col = base * (0.92 + 0.12 * h * fade) * (0.94 + 0.1 * n_hi);
		col = mix(col, base * 0.62, joint);
		float streak = smoothstep(0.55, 0.9, texture(noise_tex, vec2(uv.x * 0.6, uv.y * 0.05) + bh).r);
		col *= 1.0 - streak * 0.1;
		rough = 0.8;
	} else if (!use_tex && kind == IRON) {
		col *= 0.85 + 0.25 * n_hi;
		rough = 0.5;
		metal = 0.55;
		spec = 0.5;
	} else if (!use_tex && kind == CONCRETE) {
		// Formwork panels, blotches and rain streaks.
		vec2 pc = vec2(uv.x / 1.2, uv.y / 0.6);
		float fade = detail_fade(pc);
		float seam = max(grid_line(pc.x, 0.008), grid_line(pc.y, 0.014)) * fade;
		float blot = texture(noise_tex, uv * 0.21 + bh).r;
		float streak = texture(noise_tex, vec2(uv.x * 1.3, uv.y * 0.04) + bh).g;
		col *= (0.88 + 0.2 * blot) * (0.95 + 0.08 * n_hi);
		col *= 1.0 - smoothstep(0.55, 0.9, streak) * 0.14;
		col *= 1.0 - seam * 0.16;
		rough = 0.92;
	} else if (!use_tex && kind == STEEL) {
		// Profiled sheet: vertical ribs.
		float rib = uv.x / 0.25;
		float fade = detail_fade(vec2(rib, 1.0));
		float s2 = sin(rib * 6.2832);
		col *= (0.9 + 0.1 * s2 * fade) * (0.92 + 0.12 * n_hi);
		nmap = normalize(vec3(cos(rib * 6.2832) * 0.5 * fade, 0.0, 1.0)) * 0.5 + 0.5;
		nmap_depth = 1.0;
		rough = 0.45;
		metal = 0.55;
		spec = 0.5;
	} else if (!use_tex && kind == ASPHALT) {
		float g = texture(noise_tex, uv * 1.9).b;
		float p = texture(noise_tex, uv * 0.13 + bh).r;
		col *= (0.82 + 0.28 * g) * (0.86 + 0.24 * p);
		rough = 0.93;
	} else if (!use_tex && kind == SLATE) {
		float row_h = 0.26;
		float r = floor(uv.y / row_h);
		float fu = uv.x / 0.32 + 0.5 * mod(r, 2.0);
		float h = hash12(vec2(floor(fu), r) + bh * 5.0);
		float tv = fract(uv.y / row_h);
		float fade = detail_fade(vec2(fu, uv.y / row_h));
		col *= mix(1.0, (0.82 + 0.28 * h) * mix(0.72, 1.04, smoothstep(0.0, 0.25, tv)), fade);
		float lich = smoothstep(0.7, 0.88, texture(noise_tex, w_pos.xz * 0.15 + uv * 0.05).g + n_lo * 0.25);
		col = mix(col, vec3(0.5, 0.52, 0.4) * 0.6, lich * 0.3);
		rough = 0.55;
		spec = 0.45;
	} else if (!use_tex && kind == COPPER) {
		float p = texture(noise_tex, uv * 0.4 + bh).r;
		col = mix(base, base * vec3(0.72, 0.86, 0.8), p * 0.5);
		col *= 0.9 + 0.16 * n_hi;
		rough = 0.55;
		metal = 0.25;
	} else if (!use_tex && kind == PAVING) {
		vec2 pc = uv / 0.6;
		float fade = detail_fade(pc);
		float joint = max(grid_line(pc.x, 0.03), grid_line(pc.y, 0.03)) * fade;
		float h = hash12(floor(pc) + bh);
		col *= (0.9 + 0.12 * h * fade) * (0.92 + 0.12 * n_hi);
		col = mix(col, col * 0.6, joint);
		rough = 0.88;
	} else if (!use_tex && kind == BALLAST) {
		float e = texture(noise_tex, uv * 1.6).g;
		float st2 = smoothstep(0.03, 0.12, e);
		col = mix(base * 0.45, base * (0.8 + 0.4 * texture(noise_tex, floor(uv * 9.0) / 53.0).r), st2);
		rough = 0.95;
	} else if (kind == LAMP) {
		// Lamps, signs and warning lights: glow after dusk.
		emit = base * (0.2 + 3.5 * night);
		rough = 0.4;
	} else if (kind == CRYSTAL) {
		// Crystal (landmarks): prismatic panes in a fine white frame grid
		// (metres). Every pane is tilted a little (its own facet), the edge
		// of the glass shifts between aqua and rose (thin-film fresnel),
		// panes catch the sun as sparkles, and the inside glows at night.
		vec2 cell = uv / vec2(1.1, 1.4);
		vec2 pid = floor(cell);
		vec2 pg = fract(cell);
		float fw = detail_fade(cell * 6.0);
		float bar = clamp((1.0 - smoothstep(0.0, 0.045, min(pg.x, 1.0 - pg.x)))
			+ (1.0 - smoothstep(0.0, 0.035, min(pg.y, 1.0 - pg.y))), 0.0, 1.0) * fw;
		float h1 = hash12(pid + o_pos.xz * 0.13);
		float h2 = hash12(pid * 1.7 + 3.1);
		nmap = normalize(vec3((h1 - 0.5) * 0.55, (h2 - 0.5) * 0.55, 1.0)) * 0.5 + 0.5;
		nmap_depth = fw;
		float fr = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.0);
		float phase = fr * 5.0 + w_pos.y * 0.12 + h1 * 2.5;
		vec3 film = mix(vec3(0.55, 1.0, 0.92), vec3(1.0, 0.72, 0.88), 0.5 + 0.5 * sin(phase));
		// Bright, glassy panes: the tint, a prismatic brightness per facet and
		// a thin-film edge; light seems to pass through (a faint day glow).
		float facet = 0.7 + 0.6 * h1;
		vec3 pane = mix(base * 0.5, film, 0.15 + 0.55 * fr) * facet;
		col = mix(pane, vec3(0.95, 0.96, 0.97), bar * 0.85);
		rough = mix(0.02, 0.35, bar);
		spec = 1.0;
		metal = 0.35 * (1.0 - bar);
		// Sparkles: panes flash as the view moves (fade with distance).
		float glint = pow(hash12(pid * 3.3 + floor(dot(VIEW, vec3(17.0, 23.0, 29.0)) * 1.5)), 24.0) * fw;
		emit = vec3(1.0, 0.98, 0.94) * glint * 4.0 * (1.0 - night * 0.7);
		float pulse = 0.85 + 0.15 * sin(TIME * 0.5 + w_pos.y * 0.25 + h1 * 6.0);
		vec3 inner = mix(base, film, 0.4) * (0.6 + 0.6 * h2);
		emit += inner * (1.0 - bar * 0.85) * (0.07 * (1.0 - night) + 0.42 * night) * pulse;
	} else if (kind == FALLS) {
		// Falling water: streaks running down (UV.y in metres grows down a
		// face), foam where it lands, a cool glow at night.
		float s1 = texture(noise_tex, vec2(uv.x * 0.35, uv.y * 0.08 - TIME * 0.45)).r;
		float s2 = texture(noise_tex, vec2(uv.x * 0.9 + 0.3, uv.y * 0.2 - TIME * 0.8)).g;
		float streak = smoothstep(0.35, 0.8, s1 * 0.6 + s2 * 0.5);
		col = mix(base * 0.55, vec3(0.92, 0.97, 1.0), streak * 0.75);
		rough = 0.15;
		spec = 0.6;
		emit = vec3(0.35, 0.75, 1.0) * (0.3 + streak) * 0.5 * night;
	} else if (kind == MIRROR) {
		// Still reflecting pool: dark water, sharp reflections, faint ripples.
		vec2 q = w_pos.xz * 0.9;
		float r1 = texture(noise_tex, q * 0.3 + TIME * 0.02).r;
		float r2 = texture(noise_tex, q * 0.31 - TIME * 0.015).r;
		nmap = normalize(vec3((r1 - r2) * 0.08, (r1 + r2 - 1.0) * 0.08, 1.0)) * 0.5 + 0.5;
		nmap_depth = 1.0;
		col = base * 0.22;
		rough = 0.03;
		spec = 0.65;
	}
	if (facade > 0 && UV2.y > 0.01) {
		// Windows on a bay x floor grid.
		if (kind == GLASS) {
			emit = vec3(0.0);
			col = vec3(0.14, 0.17, 0.2);
			rough = 0.3;
			spec = 0.5;
		}
		vec2 cell = vec2(uv.x / UV2.y, -uv.y / floor_h);
		vec2 id = floor(cell);
		vec2 f = fract(cell);
		float fade = detail_fade(cell * vec2(4.0, 3.0));
		float half_w = win.x * 0.5;
		float inside;
		vec2 wpos;   // position inside the window opening, 0..1
		if (facade == 3) {
			inside = step(f.y, win.y);
			wpos = vec2(f.x, f.y / win.y);
		} else if (facade == 2) {
			inside = step(win.z, f.y) * step(f.y, win.z + win.y);
			wpos = vec2(f.x, (f.y - win.z) / win.y);
		} else {
			inside = step(0.5 - half_w, f.x) * step(f.x, 0.5 + half_w) * step(win.z, f.y) * step(f.y, win.z + win.y);
			wpos = vec2((f.x - 0.5 + half_w) / win.x, (f.y - win.z) / win.y);
		}
		float hw = hash12(id + o_pos.xz * 0.731);
		vec3 glass = mix(vec3(0.05, 0.07, 0.09), vec3(0.17, 0.21, 0.27), smoothstep(0.0, 1.0, wpos.y));
		if (facade == 3) {
			glass = mix(vec3(0.06, 0.1, 0.15), vec3(0.2, 0.27, 0.34), wpos.y * 0.6 + 0.25 * hash12(floor(cell * vec2(2.0, 1.0)) * 0.37 + bh));
			glass *= mix(vec3(1.0), base * 1.7, 0.7);   // tinted glazing per building (vertex colour)
		}
		// Curtains or blinds in some windows (upper part of the pane).
		float curtain = facade == 3 ? 0.0 : step(0.55, hw);
		vec3 cur_col = mix(vec3(0.86, 0.8, 0.68), vec3(0.62, 0.55, 0.45), hash12(id + 3.1));
		glass = mix(glass, cur_col * 0.5, curtain * step(0.6, wpos.y) * 0.85);
		// Glazing bars: sash panes (1), factory panes (4), mullions (2, 3).
		float pane_u = facade == 4 ? 8.0 : (facade == 1 ? 2.0 : (facade == 3 ? 2.0 : 4.0));
		float pane_v = facade == 4 ? 6.0 : (facade == 1 ? 3.0 : 1.0);
		float bars = max(grid_line(wpos.x * pane_u, 0.03 * pane_u), grid_line(wpos.y * pane_v, 0.022 * pane_v));
		if (facade == 3) {
			bars = grid_line(wpos.x * pane_u, 0.02 * pane_u);
		}
		float edge = min(min(wpos.x, 1.0 - wpos.x) * win.x * UV2.y, min(wpos.y, 1.0 - wpos.y) * win.y * floor_h);
		float frame = (1.0 - smoothstep(0.04, 0.07, edge)) * (facade == 3 ? 0.0 : 1.0);
		bars = max(bars, frame) * fade;
		vec3 frame_col = vec3(0.88, 0.86, 0.8);
		if (facade == 2 || facade == 3) {
			frame_col = vec3(0.24, 0.26, 0.28);
		} else if (facade == 4) {
			frame_col = vec3(0.18, 0.2, 0.19);
		}
		vec3 wcol = mix(glass, frame_col, bars);
		// Reveal: a shadow under the lintel and down one side of the opening.
		float reveal = (1.0 - smoothstep(0.0, 0.14, 1.0 - wpos.y)) * 0.45 + (1.0 - smoothstep(0.0, 0.08, wpos.x)) * 0.3;
		wcol *= 1.0 - reveal * (facade == 3 ? 0.0 : fade);
		// Night: most windows of a lit building glow (offices cooler).
		vec2 lid = facade == 3 ? floor(cell * vec2(2.0, 1.0)) : id;
		float on = step(facade == 3 ? 0.58 : (facade == 2 ? 0.45 : 0.4), hash12(lid * 1.31 + o_pos.xz * 0.173)) * clamp(v_lit, 0.0, 1.0);
		vec3 lamp = win_light * (0.6 + 0.5 * hash12(lid + 7.7));
		if (facade == 3) {
			// Offices behind tinted glass: dimmer, a mix of warm and cool.
			lamp = mix(win_light, vec3(1.0, 0.82, 0.6), step(0.6, hash12(lid + 2.3))) * (0.35 + 0.3 * hash12(lid + 7.7));
		}
		lamp = mix(lamp, cur_col * win_light * 1.3, curtain * 0.5);
		// Far away the grid averages out instead of shimmering.
		float cover = (facade == 3 || facade == 2) ? win.y : win.x * win.y;
		vec3 avg_w = mix(col, glass * 0.9, cover);
		float wsel = inside * fade;
		col = mix(mix(col, avg_w, 1.0 - fade), wcol, wsel);
		float glow_k = facade == 3 ? 1.1 : (facade == 2 ? 1.5 : 3.0);
		emit += lamp * (1.0 - bars) * on * night * glow_k * inside * fade;
		emit += lamp * on * night * cover * glow_k * 0.45 * (1.0 - fade);
		emit += lamp * (1.0 - bars) * on * 0.03 * inside;
		rough = mix(rough, 0.1, wsel * (1.0 - bars));
		spec = mix(spec, 0.7, wsel * (1.0 - bars));
		metal = mix(metal, 0.0, wsel);
		nmap = mix(nmap, vec3(0.5, 0.5, 1.0), inside);
		if (facade == 3) {
			// Vertical mullions over the spandrels too.
			col = mix(col, frame_col, grid_line(cell.x * 2.0, 0.03) * fade * (1.0 - inside));
		}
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
