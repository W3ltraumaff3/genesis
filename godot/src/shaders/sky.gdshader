// Stylised painterly sky: zenith/horizon gradient driven by the day cycle,
// warm glow around the sun, sun disc, drifting fbm clouds lit from the sun
// side (golden at dusk), stars and a moon at night.
shader_type sky;

uniform vec3 zenith_color : source_color = vec3(0.25, 0.48, 0.85);
uniform vec3 horizon_color : source_color = vec3(0.75, 0.85, 0.95);
uniform vec3 glow_color : source_color = vec3(1.0, 0.75, 0.45);
uniform vec3 ground_color : source_color = vec3(0.35, 0.38, 0.3);
uniform vec3 cloud_light : source_color = vec3(1.0, 0.97, 0.92);
uniform vec3 cloud_shadow : source_color = vec3(0.55, 0.6, 0.72);
uniform float sky_energy = 1.0;
uniform float glow_strength = 0.4;
uniform float cloud_coverage = 0.5;
uniform float star_strength = 0.0;
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);
uniform vec3 moon_dir = vec3(0.0, -1.0, 0.0);
uniform float sun_disc = 1.0;
uniform float cloud_time = 0.0;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.55;
	for (int i = 0; i < 4; i++) {
		v += texture(noise_tex, p).r * a;
		p = p * 2.03 + vec2(0.17, 0.31);
		a *= 0.5;
	}
	return v;
}

float hash(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

void sky() {
	vec3 d = normalize(EYEDIR);
	float up = d.y;
	float t = clamp(up, 0.0, 1.0);
	vec3 col = mix(horizon_color, zenith_color, pow(t, 0.55));
	// Below the horizon: fade to a hazy ground tone (rarely visible).
	col = mix(col, ground_color, smoothstep(0.0, -0.25, up));

	float sd = max(dot(d, normalize(sun_dir)), 0.0);
	float horizon_band = 1.0 - smoothstep(0.0, 0.45, abs(up));
	col += glow_color * (pow(sd, 8.0) * 0.65 + pow(sd, 2.5) * 0.25 * horizon_band) * glow_strength;
	col += glow_color * horizon_band * 0.12 * glow_strength;

	// Clouds on a virtual plane.
	float cloud_dens = 0.0;
	if (up > 0.0) {
		// Fluffy cumulus on a virtual plane: billowy shape from two fbm layers,
		// shaded by a fake "thickness" (sample towards the sun) so undersides
		// darken and sun-facing rims glow.
		vec2 cuv = d.xz / (up + 0.1) * 0.3;
		vec2 drift = vec2(cloud_time * 0.004, cloud_time * 0.0015);
		float shape = fbm(cuv * 0.32 + drift) * 0.8 + fbm(cuv * 0.8 - drift * 1.7 + 3.0) * 0.35;
		float dens = smoothstep(0.78 - cloud_coverage * 0.45, 0.98 - cloud_coverage * 0.3, shape);
		vec2 to_sun = normalize(sun_dir.xz + vec2(1e-4)) * 0.06;
		float shape_s = fbm((cuv + to_sun) * 0.32 + drift) * 0.8 + fbm((cuv + to_sun) * 0.8 - drift * 1.7 + 3.0) * 0.35;
		float thick = clamp((shape_s - shape) * 6.0 + 0.5, 0.0, 1.0);
		float fade = smoothstep(0.0, 0.2, up);
		dens *= fade;
		cloud_dens = dens;
		vec3 lit = mix(cloud_light * 1.15, cloud_shadow, clamp(thick * 0.8 + smoothstep(0.85, 1.25, shape) * 0.35, 0.0, 1.0));
		lit += glow_color * pow(sd, 3.0) * 0.8 * glow_strength;
		float rim = (1.0 - smoothstep(0.0, 0.4, dens)) * pow(sd, 6.0);
		col = mix(col, lit, dens * 0.95);
		col += glow_color * rim * 1.5 * glow_strength * fade;
	}

	// Sun disc.
	float disc = smoothstep(0.9993, 0.9997, sd) * sun_disc;
	col += vec3(18.0, 14.0, 10.0) * disc * max(LIGHT0_ENERGY, 0.2);

	// Moon at night (also in the radiance map: it lights the night a little).
	if (star_strength > 0.001 && up > 0.0) {
		float md = dot(d, normalize(moon_dir));
		col += vec3(0.9, 0.93, 1.0) * smoothstep(0.99955, 0.99975, md) * 3.0 * star_strength;
		col += vec3(0.4, 0.5, 0.7) * pow(max(md, 0.0), 60.0) * 0.25 * star_strength;
	}
	// Stars: small, steady points of varied brightness, background pass only.
	// No TIME here, so the sky's radiance map is not re-rendered every frame.
	if (!AT_CUBEMAP_PASS && star_strength > 0.001 && up > 0.0) {
		vec3 p = d * 320.0;
		vec3 cell = floor(p);
		float h = hash(cell);
		if (h > 0.965) {
			vec3 jit = vec3(hash(cell + 11.3), hash(cell + 27.1), hash(cell + 41.7));
			vec3 off = p - (cell + 0.2 + 0.6 * jit);
			off -= d * dot(off, d);
			float dist = length(off);
			float px = max(length(fwidth(p)) * 0.5, 0.02);
			float mag = pow((h - 0.965) / 0.035, 4.0);
			float core = 1.0 - smoothstep(px * 0.4, px * 1.5, dist);
			vec3 tint = mix(vec3(1.0, 0.87, 0.72), vec3(0.78, 0.86, 1.0), hash(cell + 5.0));
			float clear = smoothstep(0.08, 0.45, up) * (1.0 - cloud_dens);
			col += tint * core * (0.12 + 1.5 * mag) * star_strength * clear;
		}
	}
	COLOR = col * sky_energy;
}
