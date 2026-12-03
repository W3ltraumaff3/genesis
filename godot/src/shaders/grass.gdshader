// GPU-placed grass and flowers. Instances come from one jittered pattern per
// chunk (MultiMesh); the vertex shader lifts them onto the terrain height map,
// keeps or drops each instance by the foliage density texture (R grass,
// G flowers), fades them out with camera distance and bends them in the wind.
// Colours follow the terrain's macro variation so grass and ground agree.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_lambert_wrap, specular_schlick_ggx, world_vertex_coords;

uniform sampler2D height_tex : filter_linear, repeat_disable;
uniform sampler2D foliage_tex : filter_linear_mipmap, repeat_disable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform float grid_step = 1.0;
uniform float grid_n = 383.0;
uniform float world_size_m = 384.0;
uniform float fade_start = 60.0;
uniform float fade_end = 110.0;
uniform int channel = 0;
uniform bool use_vertex_color = false;
uniform vec3 color_root : source_color = vec3(0.1, 0.22, 0.04);
uniform vec3 color_tip : source_color = vec3(0.42, 0.6, 0.15);
uniform float patchiness = 0.0;
uniform float patch_freq = 0.05;
uniform float patch_seed = 0.0;
uniform float density_scale = 1.0;
uniform float wind = 1.0;
uniform float blade_height = 0.55;
// Grass only: beyond the flower meshes (they shrink away between these
// distances) the blade tips take on a faint tint of the same flower patches.
uniform float flower_tint_start = 0.0;
uniform float flower_tint_end = 0.0;

varying vec3 v_col;
varying float v_h;
varying vec3 v_wpos;
varying float v_flower;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	vec2 g = (origin.xz - 1.0) / grid_step;
	vec2 huv = (g + 0.5) / grid_n;
	float hgt = texture(height_tex, huv).r;
	vec2 fuv = origin.xz / world_size_m;
	vec4 fol = texture(foliage_tex, fuv);
	float dens = channel == 0 ? fol.r : fol.g;
	// Flowers gather at meadow edges (water, forest, paths, fields; the edge
	// mask blurred over ~8 m) and thin out in the open.
	float edge = smoothstep(0.04, 0.4, textureLod(foliage_tex, fuv, 2.0).b);
	if (channel == 1) {
		dens *= mix(0.6, 1.8, edge);
	}
	v_flower = fol.g * mix(0.6, 1.8, edge);
	float rnd = hash(origin.xz + patch_seed);
	if (patchiness > 0.0) {
		float n = texture(noise_tex, origin.xz * patch_freq + patch_seed).r;
		dens *= mix(1.0, smoothstep(0.42, 0.68, n) * 2.2, patchiness);
	}
	float present = step(rnd, dens * density_scale);
	if (fuv.x < 0.0 || fuv.y < 0.0 || fuv.x > 1.0 || fuv.y > 1.0) {
		present = 0.0;
	}
	float dist = distance(origin.xz, CAMERA_POSITION_WORLD.xz) + max(CAMERA_POSITION_WORLD.y - hgt - 30.0, 0.0) * 0.4;
	float fade = 1.0 - smoothstep(fade_start, fade_end, dist);
	float s = present * fade * (0.75 + 0.5 * hash(origin.zx));
	vec3 local = (VERTEX - origin) * s;
	float hf = clamp(local.y / blade_height, 0.0, 1.0);
	// Wind: travelling gusts plus a gentle flutter.
	vec2 wdir = normalize(vec2(1.0, 0.35));
	float gust = texture(noise_tex, origin.xz * 0.012 - wdir * TIME * 0.06).r;
	float sway = sin(TIME * 2.2 + origin.x * 0.35 + origin.z * 0.25) * 0.25 + (gust - 0.35) * 1.3;
	local.xz += wdir * sway * hf * hf * 0.28 * wind;
	local.y *= 1.0 - 0.15 * abs(sway) * hf * wind;
	VERTEX = vec3(origin.x, hgt - 0.03, origin.z) + local;
	v_wpos = VERTEX;
	v_h = hf;
	vec3 base = use_vertex_color ? pow(COLOR.rgb, vec3(2.2)) * (0.82 + 0.18 * hash(origin.xz * 1.7)) : mix(color_root, color_tip, hf);
	v_col = base;
	// Normals mostly up so grass is lit like the ground it covers.
	NORMAL = normalize(mix(NORMAL, vec3(0.0, 1.0, 0.0), use_vertex_color ? 0.35 : 0.8));
}

void fragment() {
	// MSAA shades at the pixel centre even outside thin blades/petals: the
	// extrapolated varyings must not go negative (black specks).
	vec3 c = max(v_col, vec3(0.0));
	float vh = clamp(v_h, 0.0, 1.0);
	if (!use_vertex_color) {
		float macro = texture(noise_tex, v_wpos.xz * 0.0045).r;
		float macro2 = texture(noise_tex, v_wpos.xz * 0.0011 + 0.3).r;
		vec2 fuv = v_wpos.xz / world_size_m;
		float fert = texture(foliage_tex, fuv).r;
		vec3 lush = vec3(0.92, 1.05, 0.78);
		vec3 dry = vec3(1.22, 1.02, 0.62);
		vec3 tint = mix(dry, lush, clamp(fert * 1.0 + (macro - 0.5) * 0.9, 0.0, 1.0));
		tint *= 0.88 + 0.24 * macro2;
		c *= tint * (0.92 + 0.16 * macro);
		c *= 0.85 + 0.3 * hash(floor(v_wpos.xz * 3.0));
		if (flower_tint_end > 0.0 && vh > 0.45) {
			float d = distance(v_wpos, CAMERA_POSITION_WORLD);
			float w = smoothstep(flower_tint_start, flower_tint_end, d);
			vec2 cell = floor(v_wpos.xz * 2.2);
			float pn = texture(noise_tex, v_wpos.xz * 0.045 + 3.1).r;
			float here = v_flower * smoothstep(0.42, 0.68, pn) * 1.6;
			float h1 = hash(cell + 7.7);
			if (w > 0.0 && h1 < here) {
				float pick = hash(cell + 1.3);
				vec3 fc = pick < 0.4 ? vec3(0.78, 0.74, 0.62) : (pick < 0.65 ? vec3(0.78, 0.6, 0.18) : (pick < 0.85 ? vec3(0.36, 0.28, 0.56) : (pick < 0.95 ? vec3(0.3, 0.36, 0.7) : vec3(0.56, 0.14, 0.08))));
				c = mix(c, pow(fc, vec3(2.2)) * 1.15, 0.85 * w);
			}
		}
	}
	ALBEDO = c * mix(0.55, 1.0, vh);
	ROUGHNESS = 0.85;
	SPECULAR = 0.25;
	BACKLIGHT = c * 0.35;
}
