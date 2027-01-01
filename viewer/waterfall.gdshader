// A waterfall (scene_transparent_5_layer), as the same description gives it: up to four pictures (slots 1, 11, 13,
// 15), each with its own scale and scroll, laid over each other by the four channels of the mask (slot 19), the
// piece's own. Twice the vertices' colour dims or brightens it; their
// alpha does not count.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back;
#include "res://viewer/lightmapped.gdshaderinc"

uniform sampler2D layer_0 : filter_linear_mipmap_anisotropic, repeat_enable, hint_default_transparent;
uniform sampler2D layer_1 : filter_linear_mipmap_anisotropic, repeat_enable, hint_default_transparent;
uniform sampler2D layer_2 : filter_linear_mipmap_anisotropic, repeat_enable, hint_default_transparent;
uniform sampler2D layer_3 : filter_linear_mipmap_anisotropic, repeat_enable, hint_default_transparent;
uniform vec4 layer_uv[4];
uniform vec3 tint = vec3(1.0);  // (water.gdshader)
uniform sampler2D mask_tex : filter_linear_mipmap, repeat_enable, hint_default_black;
uniform bool held_mask = false;  // the mask is not repeated
uniform vec4 mask_uv = vec4(1.0, 1.0, 0.0, 0.0);

vec2 place(vec2 uv, vec4 how) {
	return uv * how.xy + how.zw * TIME;
}

void fragment() {
	vec2 at_mask = UV * mask_uv.xy + mask_uv.zw * TIME;
	vec4 mask = texture(mask_tex, held_mask ? clamp(at_mask, vec2(0.0), vec2(1.0)) : at_mask);
	vec3 c = vec3(0.0);
	float clear = 1.0;
	vec4 layers[4] = { texture(layer_0, place(UV, layer_uv[0])), texture(layer_1, place(UV, layer_uv[1])),
			texture(layer_2, place(UV, layer_uv[2])), texture(layer_3, place(UV, layer_uv[3])) };
	for (int i = 0; i < 4; i++) {
		vec4 t = layers[i];
		float a = t.a * mask[i];
		c = mix(c, t.rgb, a);
		clear *= 1.0 - a;
	}
	float whole = 1.0 - clear;
	if (whole <= 0.0) {
		discard;
	}
	float light = texture(lightmap_tex, vec2(UV2.x, UV2.y * lightmap_v_scale)).r;
	ALBEDO = pow(min(c / whole * 2.0 * COLOR.rgb * tint, vec3(1.0)), vec3(2.2)) * mix(1.0, light, lightmap_strength);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	ALPHA *= whole;
}
