// Terrain splat shader: nine ground layers blended by two splat textures
// (tile resolution, noise-warped for organic edges), height-based blending,
// triplanar rock on slopes, macro colour variation, fertility tint and
// wet shorelines. Layers come from a Texture2DArray; layers without an asset
// texture are procedural greyscale detail colourised here.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D splat0 : filter_linear, repeat_disable;
uniform sampler2D splat1 : filter_linear, repeat_disable;
uniform sampler2DArray albedo_arr : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray normal_arr : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform int textured_mask = 0;
uniform float world_size_m = 384.0;
uniform float water_level = 10.0;
uniform sampler2D surface_tex : filter_linear, repeat_disable;   // water surface near water, 0 elsewhere
uniform float wetness = 0.0;   // rain: darker, glossier ground and puddles
uniform sampler2D overlay_tex : filter_nearest, repeat_disable;   // UI overlay, one texel per tile
uniform float overlay_alpha = 0.0;
uniform float normal_strength = 0.6;
// Beyond this camera distance the anti-tiling second sample and the normal
// maps fade out (mipmapped detail there is sub-pixel anyway): a per-preset
// cost lever (graphics.md §2, terrain_detail_distance).
uniform float detail_far = 150.0;

// grass, meadow, dirt, sand, forest, tilled, path, cobble, rock
const float SCALE[9] = float[](5.0, 5.5, 4.0, 3.5, 4.5, 3.0, 3.2, 2.4, 7.0);
// Metres per repeat when the layer is a real (ASSETS) texture.
const float TEX_SCALE[9] = float[](3.5, 4.0, 3.5, 3.5, 3.5, 7.0, 3.0, 2.5, 7.0);
const vec3 C_DARK[9] = vec3[](
	vec3(0.20, 0.36, 0.07), vec3(0.34, 0.47, 0.11), vec3(0.33, 0.24, 0.15),
	vec3(0.66, 0.58, 0.42), vec3(0.20, 0.21, 0.09), vec3(0.27, 0.18, 0.11),
	vec3(0.50, 0.41, 0.29), vec3(0.42, 0.40, 0.37), vec3(0.36, 0.35, 0.33));
const vec3 C_LIGHT[9] = vec3[](
	vec3(0.42, 0.62, 0.15), vec3(0.62, 0.70, 0.24), vec3(0.54, 0.41, 0.27),
	vec3(0.88, 0.80, 0.62), vec3(0.40, 0.36, 0.17), vec3(0.45, 0.31, 0.19),
	vec3(0.74, 0.63, 0.46), vec3(0.72, 0.68, 0.60), vec3(0.64, 0.61, 0.56));

varying vec3 w_pos;
varying vec3 w_nrm;
varying float fert;

vec3 to_linear(vec3 c) {
	return pow(c, vec3(2.2));
}

void vertex() {
	w_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	w_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	fert = COLOR.r;
}

// rgb = linear albedo, a = height for blending.
vec4 layer_albedo(int i, vec2 p, float macro, float detail) {
	bool textured = (textured_mask & (1 << i)) != 0;
	vec2 uv = p / (textured ? TEX_SCALE[i] : SCALE[i]);
	if (textured && i == 5) {
		uv = uv.yx;
	}
	vec4 t = texture(albedo_arr, vec3(uv, float(i)));
	if (textured) {
		// Anti-tiling: blend with a second, rotated and offset sample (near only).
		// (Structured layers - furrows, cobbles - keep one sample: no ghosting.)
		if (detail > 0.0 && i != 5 && i != 7) {
			vec2 uv2 = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * uv * 0.87 + vec2(0.37, 0.71);
			vec4 t2 = texture(albedo_arr, vec3(uv2, float(i)));
			float k = smoothstep(0.35, 0.65, texture(noise_tex, p * 0.031 + float(i) * 0.17).r) * detail;
			t = mix(t, t2, k);
		}
		float l = dot(t.rgb, vec3(0.3, 0.5, 0.2));
		vec3 c = t.rgb;
		if (i <= 1) {
			c *= vec3(0.72, 0.9, 0.5) * mix(vec3(1.06, 1.0, 0.86), vec3(0.9, 1.04, 1.0), macro);
		} else if (i == 4) {
			c *= vec3(0.62, 0.72, 0.5);
		} else if (i == 2) {
			// Earthy brown rather than the texture's orange.
			c = mix(vec3(l), c, 0.65) * vec3(0.82, 0.74, 0.64);
		} else if (i == 8) {
			c = mix(vec3(l), c, 0.5) * vec3(0.86, 0.88, 0.9);
		}
		return vec4(c, l);
	}
	float d = t.r;
	vec4 nz = texture(noise_tex, uv * 0.73);
	float speck = texture(noise_tex, uv * 3.1).b;
	float v = clamp(d * 0.8 + speck * 0.35 - 0.1, 0.0, 1.0);
	vec3 c = mix(C_DARK[i], C_LIGHT[i], smoothstep(0.15, 0.85, v));
	float h = d;
	if (i == 7) {
		// Cobbles: cells with dark mortar joints, per-stone tint.
		float edge = texture(noise_tex, uv * 1.3).g;
		float stones = smoothstep(0.035, 0.14, edge);
		float tint = texture(noise_tex, floor(uv * 9.0) / 37.0).r;
		c = mix(vec3(0.26, 0.24, 0.21), c * (0.78 + 0.45 * tint) * vec3(1.03, 1.0, 0.95), stones);
		h = stones * 0.8 + d * 0.2;
	} else if (i == 8) {
		c *= 0.82 + 0.3 * nz.g;
		h = 0.5 + 0.5 * nz.g;
	} else if (i == 0 || i == 1) {
		// Clover/darker clumps and dry blades.
		c = mix(c, c * vec3(0.72, 0.86, 0.62), smoothstep(0.55, 0.85, nz.g));
		c = mix(c, vec3(0.70, 0.66, 0.36), smoothstep(0.78, 0.95, speck) * 0.4);
	} else if (i == 4) {
		// Leaf litter: warm brown flecks.
		c = mix(c, vec3(0.52, 0.33, 0.15), smoothstep(0.6, 0.9, speck) * 0.6);
	} else if (i == 5) {
		// Furrows.
		float f = sin(p.x * 3.4 + d * 1.5) * 0.5 + 0.5;
		c *= 0.78 + 0.32 * f;
		h = f;
	} else if (i == 6) {
		c = mix(c, C_DARK[i] * 0.85, smoothstep(0.7, 0.95, nz.g) * 0.5);
	}
	return vec4(to_linear(c), h);
}

vec3 layer_normal(int i, vec2 p) {
	bool textured = (textured_mask & (1 << i)) != 0;
	vec2 uv = p / (textured ? TEX_SCALE[i] : SCALE[i]);
	if (textured && i == 5) {
		uv = uv.yx;
	}
	vec3 n = texture(normal_arr, vec3(uv, float(i))).xyz * 2.0 - 1.0;
	return n;
}

void fragment() {
	float detail = 1.0 - smoothstep(detail_far * 0.75, detail_far, distance(w_pos, CAMERA_POSITION_WORLD));
	vec2 uv = w_pos.xz / world_size_m;
	vec4 nw = texture(noise_tex, w_pos.xz * 0.019);
	vec2 warp = (nw.rb - 0.5) * (2.6 / world_size_m);
	vec4 s0 = texture(splat0, uv + warp);
	vec4 s1 = texture(splat1, uv + warp);
	float macro = texture(noise_tex, w_pos.xz * 0.0045).r;
	float macro2 = texture(noise_tex, w_pos.xz * 0.0011 + 0.3).r;
	// Outside the world: blend to grass with forest patches.
	float outside = clamp(max(max(-uv.x, uv.x - 1.0), max(-uv.y, uv.y - 1.0)) * world_size_m / 24.0, 0.0, 1.0);
	s0 = mix(s0, vec4(0.25 * macro, 0.0, 0.0, smoothstep(0.45, 0.6, macro2) * 0.9), outside);
	s1 = mix(s1, vec4(0.0), outside);

	float w[9];
	w[1] = s0.r; w[2] = s0.g; w[3] = s0.b; w[4] = s0.a;
	w[5] = s1.r; w[6] = s1.g; w[7] = s1.b;
	float slope = 1.0 - w_nrm.y;
	float tufts = smoothstep(0.45, 0.75, texture(noise_tex, w_pos.xz * 0.09).r) * (1.0 - smoothstep(0.15, 0.35, slope));
	float rockw = max(s1.a * 0.95 * (1.0 - tufts * 0.8), smoothstep(0.32, 0.5, slope + (nw.g - 0.5) * 0.25));
	float sum = s0.r + s0.g + s0.b + s0.a + s1.r + s1.g + s1.b;
	w[0] = max(0.0, 1.0 - sum);
	float wsum = 0.0;
	for (int i = 0; i < 8; i++) {
		w[i] *= (1.0 - rockw);
		wsum += w[i];
	}
	w[8] = rockw;
	wsum += rockw;

	vec4 smp[9];
	float hmax = -10.0;
	for (int i = 0; i < 9; i++) {
		smp[i] = vec4(0.0);
		if (w[i] > 0.003) {
			if (i == 8) {
				vec3 bw = pow(abs(w_nrm), vec3(4.0));
				bw /= (bw.x + bw.y + bw.z);
				smp[i] = layer_albedo(8, w_pos.zy, macro, detail) * bw.x + layer_albedo(8, w_pos.xz, macro, detail) * bw.y
					+ layer_albedo(8, w_pos.xy, macro, detail) * bw.z;
				smp[i].rgb *= 0.9 + 0.12 * sin(w_pos.y * 2.3 + nw.r * 5.0);
			} else {
				smp[i] = layer_albedo(i, w_pos.xz, macro, detail);
			}
			hmax = max(hmax, w[i] / wsum + smp[i].a * 0.55);
		}
	}
	vec3 col = vec3(0.0);
	vec3 nrm = vec3(0.0);
	float tot = 0.0;
	float grassy = 0.0;
	for (int i = 0; i < 9; i++) {
		if (w[i] > 0.003) {
			float b = max(w[i] / wsum + smp[i].a * 0.55 - (hmax - 0.22), 0.0);
			col += smp[i].rgb * b;
			if (detail > 0.0) {
				nrm += layer_normal(i, w_pos.xz) * b * detail;
			}
			if (i == 0 || i == 1 || i == 4) {
				grassy += b;
			}
			tot += b;
		}
	}
	col /= max(tot, 1e-4);
	nrm /= max(tot, 1e-4);
	grassy /= max(tot, 1e-4);

	// Macro variation and fertility on grassy layers: lush where fertile, sun-dried patches elsewhere.
	vec3 lush = vec3(0.92, 1.05, 0.78);
	vec3 dry = vec3(1.22, 1.02, 0.62);
	vec3 tint = mix(dry, lush, clamp(fert * 1.1 + (macro - 0.5) * 0.9, 0.0, 1.0));
	tint *= 0.88 + 0.24 * macro2;
	col = mix(col, col * tint, grassy);
	col *= 0.92 + 0.16 * macro;

	// Wet shorelines and the river bed.
	float surf = texture(surface_tex, uv).r;
	float wet = surf > 0.5 ? 1.0 - smoothstep(surf + 0.02, surf + 0.6, w_pos.y) : 0.0;
	col *= 1.0 - 0.42 * wet;
	if (surf > 0.5 && w_pos.y < surf) {
		col = mix(col, col * vec3(0.55, 0.7, 0.62), clamp((surf - w_pos.y) * 0.8, 0.0, 1.0));
	}
	// Rain: everything darkens a little; flat dips gather glossy puddles.
	float puddle = 0.0;
	if (wetness > 0.0) {
		col *= 1.0 - 0.28 * wetness;
		float pn = texture(noise_tex, w_pos.xz * 0.13).r * 0.7 + texture(noise_tex, w_pos.xz * 0.41).b * 0.3;
		float flat_ground = smoothstep(0.08, 0.02, slope) * (1.0 - rockw);
		puddle = smoothstep(0.58, 0.66, pn) * flat_ground * wetness * (0.6 + 0.4 * (w[6] + w[2] + w[5]));
		col = mix(col, col * vec3(0.45, 0.5, 0.55), puddle);
		wet = max(wet, wetness * 0.6);
	}

	vec3 n = normalize(w_nrm + vec3(nrm.x, 0.0, nrm.y) * normal_strength);
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	if (overlay_alpha > 0.0) {
		vec4 ov = texture(overlay_tex, uv);
		col = mix(col, ov.rgb, ov.a * overlay_alpha);
	}
	ALBEDO = col;
	ROUGHNESS = mix(mix(0.94, 0.3, wet), 0.03, puddle);
	if (puddle > 0.0) {
		NORMAL = normalize(mix(NORMAL, (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz, puddle));
	}
	SPECULAR = 0.3;
}
