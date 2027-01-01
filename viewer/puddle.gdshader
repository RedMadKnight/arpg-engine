// A puddle (scene_puddle, scene_puddle_vertAlpha), as the same description gives it: its picture with the light map,
// and a picture of the surroundings, sliding with the screen, where its gloss map lets it show; its picture's alpha
// (times the vertices', for the second map) is its edge. Its rings (rain, steps) shift that picture.
// Ours: no highlight, and the vertices' colour is not added (it is black on every one looked at).
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back;
#include "res://viewer/lightmapped.gdshaderinc"

#include "res://viewer/rings.gdshaderinc"

uniform sampler2D env_tex : filter_linear_mipmap, repeat_enable, hint_default_black;
uniform sampler2D gloss_tex : filter_linear_mipmap, repeat_enable, hint_default_black;
uniform vec4 uv_own = vec4(1.0, 1.0, 0.0, 0.0);
uniform vec2 env_drift = vec2(0.0);
uniform vec3 tint = vec3(1.0);  // (water.gdshader)
uniform bool vertex_alpha = false;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 uv = UV * uv_own.xy + uv_own.zw * TIME;
	uv = vertex_alpha ? uv : clamp(uv, vec2(0.0), vec2(1.0));  // (those without are not repeated)
	vec4 c = lightmapped(uv, UV2);
	vec2 env_at = 0.5 + 0.5 * (vec2(SCREEN_UV.x, 1.0 - SCREEN_UV.y) * 2.0 - 1.0 + NORMAL.xy) + env_drift * TIME
			+ 0.08 * normalize(vec3(ring_slope(world_pos.xz), 64.0 / 255.0)).xy;
	vec3 body = pow(max(c.rgb, vec3(0.0)), vec3(1.0 / 2.2)) + texture(gloss_tex, uv).rgb * texture(env_tex, env_at).rgb;
	ALBEDO = pow(min(body * tint, vec3(1.0)), vec3(2.2));
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	ALPHA *= c.a * (vertex_alpha ? COLOR.a : 1.0);
}
