// Tree canopies, bushes and crops: alpha-scissored leaf cards (or solid
// needles), spherical "canopy" normals for soft volumetric shading,
// translucency, per-instance tint (INSTANCE_CUSTOM) and a two-frequency wind.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform sampler2D leaf_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform bool use_leaf_tex = false;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform float wind_strength = 0.3;
uniform float alpha_cut = 0.5;
uniform bool keep_normals = true;   // don't flip normals on back faces (canopy normals)
uniform bool instanced_tint = false;
uniform float translucency = 0.55;
uniform float saturation = 1.0;
// See-through foliage: dither out leaves near the camera and around the line
// of sight to the camera focus (skipped in the orthographic shadow pass).
uniform vec3 focus_pos = vec3(0.0);
uniform float see_through = 1.0;

varying vec3 v_tint;
varying vec3 v_wpos;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	float h = max(VERTEX.y, 0.0);
	float t = TIME;
	float phase = origin.x * 0.21 + origin.z * 0.17;
	float gust = texture(noise_tex, origin.xz * 0.006 - vec2(t * 0.03, t * 0.012)).r;
	float sway = sin(t * 1.1 + phase) * 0.6 + sin(t * 2.3 + phase * 1.7) * 0.25 + (gust - 0.5) * 1.4;
	float bend = h * h * 0.012 * wind_strength;
	VERTEX.x += sway * bend;
	VERTEX.z += sway * bend * 0.45;
	// Leaf flutter.
	float fl = sin(t * 6.0 + VERTEX.x * 3.1 + VERTEX.z * 2.3 + phase) * 0.03 * wind_strength * step(0.01, h);
	VERTEX.y += fl;
	v_tint = vec3(1.0);
	v_wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	if (instanced_tint) {
		v_tint = INSTANCE_CUSTOM.rgb * 2.0;
	}
}

float ign(vec2 p) {
	return fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715))));
}

void fragment() {
	if (see_through > 0.0 && PROJECTION_MATRIX[3][3] < 0.5) {
		vec3 wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
		vec3 cam = CAMERA_POSITION_WORLD;
		vec3 seg = focus_pos - cam;
		float len2 = max(dot(seg, seg), 1.0);
		float t = clamp(dot(wp - cam, seg) / len2, 0.0, 1.0);
		float d = distance(wp, cam + seg * t);
		float radius = mix(1.5, 5.5, t) * step(t, 0.9);
		float keep = smoothstep(radius * 0.55, radius, d);
		keep = max(keep, smoothstep(0.88, 0.95, t));
		keep *= smoothstep(2.5, 7.0, length(VERTEX));
		if (keep < ign(FRAGCOORD.xy)) {
			discard;
		}
	}
	vec4 t = vec4(1.0);
	if (use_leaf_tex) {
		t = texture(leaf_tex, UV);
	}
	// With MSAA the shader runs at the pixel centre even where only a sample
	// is covered, so attributes extrapolate past thin triangles (pine tips):
	// a vertex colour below zero made pow() return NaN (the black dots).
	vec3 c = pow(clamp(COLOR.rgb, 0.0, 1.0), vec3(2.2)) * t.rgb * v_tint;
	if (!use_leaf_tex) {
		// Solid canopies: break the surface into leafy clumps.
		float n1 = texture(noise_tex, v_wpos.xz * 0.35 + v_wpos.y * 0.21).g;
		float n2 = texture(noise_tex, v_wpos.xy * 0.9 + v_wpos.zz * 0.4).r;
		c *= 0.62 + 0.55 * smoothstep(0.15, 0.85, n1 * 0.6 + n2 * 0.5);
	}
	float l = dot(c, vec3(0.3, 0.59, 0.11));
	c = mix(vec3(l), c, saturation);
	ALBEDO = c;
	ALPHA = t.a;
	// Keep canopies full at distance: blurred alpha mips need a lower cut.
	float far_k = clamp(length(fwidth(UV)) * 40.0, 0.0, 1.0);
	ALPHA_SCISSOR_THRESHOLD = mix(alpha_cut, 0.18, far_k);
	if (use_leaf_tex) {
		ALPHA_ANTIALIASING_EDGE = 0.25;
		ALPHA_TEXTURE_COORDINATE = UV * vec2(256.0);
	}
	if (keep_normals && !FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	// Guard: a degenerate interpolated normal normalises to NaN (black pixel).
	if (any(isnan(NORMAL))) {
		NORMAL = (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz;
	}
	// Kept (unflipped) normals on back faces point away from the camera; the
	// screen-space GI passes (SSIL, SDFGI) can turn those into NaN pixels at
	// silhouettes, which depth of field spreads into black discs. Bend them to
	// grazing instead (only back-facing silhouette pixels change).
	float nv = dot(NORMAL, VIEW);
	if (nv < 0.05) {
		NORMAL = normalize(NORMAL + VIEW * (0.05 - nv));
	}
	ROUGHNESS = 0.78;
	SPECULAR = 0.3;
	BACKLIGHT = c * translucency;
	AO = clamp(COLOR.a, 0.0, 1.0);
	AO_LIGHT_AFFECT = 0.6;
}
