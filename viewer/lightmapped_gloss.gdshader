// An opaque part of a location with its lightmap and a gloss map (scene_opaque_gloss, prop_opaque_gloss, their
// floors): its highlight is the gloss times the light's own (the material's specular colour and power) times
// one and the environment picture, which slides with the screen; without such a light there is none, unlike on
// actors (the clean-room description of the lit gloss programs). The game's sum is of stored values (see lit.gdshader).
shader_type spatial;
render_mode cull_back;
#include "res://viewer/lightmapped.gdshaderinc"

uniform sampler2D env_tex : filter_linear_mipmap, repeat_enable, hint_default_black;
uniform sampler2D gloss_tex : filter_linear_mipmap, repeat_enable, hint_default_black;
uniform vec3 emissive = vec3(0.0); // the material's emissive colour: light of its own on the lightmapped texture
uniform vec3 specular = vec3(0.0);
uniform float power = 1.0;

varying vec3 shine;

void fragment() {
	ALBEDO = lightmapped(UV, UV2).rgb;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	vec3 body = pow(max(ALBEDO, vec3(0.0)), vec3(1.0 / 2.2));
	EMISSION = pow(min(body * (0.5 + emissive), vec3(1.0)), vec3(2.2)) - pow(body * 0.5, vec3(2.2));
	vec2 at = vec2(SCREEN_UV.x, 1.0 - SCREEN_UV.y) + 0.5 * NORMAL.xy;
	shine = texture(gloss_tex, UV).rgb * (vec3(1.0) + texture(env_tex, at).rgb);
}
//LIGHT
