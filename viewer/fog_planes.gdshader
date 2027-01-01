// Sheets of mist (scene_fogPlanes*, scene_interactive_fogPlanes* and their kin), as our clean-room description gives
// them (braki2 _opis_actor_programs A008, A015, A076, A181, A248): the colour of the picture in slot 19, the opacity
// twice the product of three pictures' (slots 12, 14 and 19), each with its own scale and scroll. The plain ones take
// no light and go out near the camera; the interactive ones are lit by the place, with twice the vertices' colour added,
// and parted where the hero went and something stirred them (viewer/ripple_maps.gd).
// Ours: the soft edge where a sheet meets the scene (`soft`, in units), and that the two
// sheets that add their light (scene_add_*) are laid over like the rest.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled;

#include "res://viewer/rings.gdshaderinc"

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform sampler2D fog_a : filter_linear_mipmap, repeat_enable, hint_default_white;        // slot 12
uniform sampler2D fog_b : filter_linear_mipmap, repeat_enable, hint_default_white;        // slot 14
uniform sampler2D fog_c : filter_linear_mipmap, repeat_enable, hint_default_transparent;  // slot 19
uniform vec4 uv_a = vec4(1.0, 1.0, 0.0, 0.0);
uniform vec4 uv_b = vec4(1.0, 1.0, 0.0, 0.0);
uniform vec4 uv_c = vec4(1.0, 1.0, 0.0, 0.0);
uniform bool held_c = false;  // that picture is not repeated
uniform vec3 tint = vec3(1.0);  // (water.gdshader)
uniform bool lit = false;
uniform bool parted = false;  // the interactive ones
uniform bool near_fade = false;
uniform bool vertex_alpha = false;
uniform float soft = 4.0;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 at_c = UV * uv_c.xy + uv_c.zw * TIME;
	vec4 c = texture(fog_c, held_c ? clamp(at_c, vec2(0.0), vec2(1.0)) : at_c);
	float a = 2.0 * c.a * texture(fog_a, UV * uv_a.xy + uv_a.zw * TIME).a * texture(fog_b, UV * uv_b.xy + uv_b.zw * TIME).a;
	if (vertex_alpha) {
		a *= COLOR.a;
	}
	if (near_fade) {
		a *= clamp(-VERTEX.z * 0.025, 0.0, 1.0);
	}
	a = clamp(a, 0.0, 1.0);
	a *= parted ? 1.0 - ring_at(world_pos.xz, rings_at.w) : 1.0;
	float depth = textureLod(depth_tex, SCREEN_UV, 0.0).r;
	vec4 behind = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	a *= clamp((VERTEX.z - behind.z / behind.w) / soft, 0.0, 1.0);
	vec3 by_light = lit ? c.rgb * tint : vec3(0.0);
	ALBEDO = pow(by_light, vec3(2.2));
	EMISSION = lit ? max(pow(min(by_light * 0.5 + c.rgb * 2.0 * COLOR.rgb, vec3(1.0)), vec3(2.2)) - pow(by_light * 0.5, vec3(2.2)), vec3(0.0))
			: pow(c.rgb, vec3(2.2));
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	ALPHA *= a;
}
