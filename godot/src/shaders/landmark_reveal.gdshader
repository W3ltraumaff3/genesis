// A landmark model (Pixal3D GLB) rising bottom-up while it is built
// (graphics.md §7): the look of the model's StandardMaterial3D (albedo,
// normal and roughness maps) with everything above the per-instance
// `reveal_y` (metres above the building base) discarded, and a warm band of
// fresh work along the cut.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec4 albedo : source_color = vec4(1.0);
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool use_albedo_tex = false;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool use_normal_tex = false;
uniform sampler2D orm_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform bool use_orm_tex = false;
uniform float roughness = 0.8;
uniform float metallic = 0.0;
instance uniform float reveal_y = 100000.0;

varying float local_y;

void vertex() {
	local_y = VERTEX.y;
}

void fragment() {
	if (local_y > reveal_y) {
		discard;
	}
	vec4 c = albedo;
	if (use_albedo_tex) {
		c *= texture(albedo_tex, UV);
	}
	float band = 1.0 - smoothstep(0.0, 0.35, reveal_y - local_y);
	ALBEDO = mix(c.rgb, c.rgb * vec3(1.08, 0.98, 0.88), band);
	ROUGHNESS = use_orm_tex ? texture(orm_tex, UV).g * roughness : roughness;
	METALLIC = metallic;
	if (use_normal_tex) {
		NORMAL_MAP = texture(normal_tex, UV).rgb;
	}
}
