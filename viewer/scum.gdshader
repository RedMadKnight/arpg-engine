// Scum and algae on the water (scene_river_scum*), as our clean-room description gives it (braki2
// _opis_water_programs 12): one picture (slot 11), its opacity twice the product of three pictures' (11, 12, 14), each
// with its own scale and scroll, and of the river mask, parted where the mist is; lit by the place, with twice the vertices' colour added. Ours:
// the sum of stored values as if the light were a half (see water.gdshader), and all of it is drawn after the water (the game lays
// most of it under, where our water would not show it).
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back;

#include "res://viewer/rings.gdshaderinc"

uniform sampler2D scum_a : filter_linear_mipmap, repeat_enable, hint_default_transparent;  // slot 11
uniform sampler2D scum_b : filter_linear_mipmap, repeat_enable, hint_default_white;        // slot 12
uniform sampler2D scum_c : filter_linear_mipmap, repeat_enable, hint_default_white;        // slot 14
uniform sampler2D river_mask : filter_linear_mipmap, repeat_enable, hint_default_black;    // slot 55
uniform bool held_mask = false;  // that one is not repeated
uniform vec4 uv_a = vec4(1.0, 1.0, 0.0, 0.0);
uniform vec4 uv_b = vec4(1.0, 1.0, 0.0, 0.0);
uniform vec4 uv_c = vec4(1.0, 1.0, 0.0, 0.0);
uniform vec3 tint = vec3(1.0);

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec4 t = texture(scum_a, UV * uv_a.xy + uv_a.zw * TIME);
	float a = 2.0 * t.a * texture(scum_b, UV * uv_b.xy + uv_b.zw * TIME).a * texture(scum_c, UV * uv_c.xy + uv_c.zw * TIME).a
			* texture(river_mask, held_mask ? clamp(UV, vec2(0.0), vec2(1.0)) : UV).r;
	a *= 1.0 - ring_at(world_pos.xz, rings_at.w);
	vec3 lit = t.rgb * tint;
	ALBEDO = pow(lit, vec3(2.2));
	EMISSION = max(pow(min(lit * 0.5 + t.rgb * 2.0 * COLOR.rgb, vec3(1.0)), vec3(2.2)) - pow(lit * 0.5, vec3(2.2)), vec3(0.0));
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	ALPHA *= clamp(a, 0.0, 1.0);
}
