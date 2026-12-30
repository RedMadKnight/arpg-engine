// A lit body of an actor or cloth (shader maps actor_..._gloss, ..._glow, cloth_..._gloss): the part's texture
// lit, plus its environment picture times its gloss map times a half (always there, whatever the light), plus
// its glow map times the texture, which no light touches; the material's specular colour gives a highlight on
// top (the clean-room description of the lit gloss programs). The game adds these up on the stored values: here
// the sum's gain over the lit colour is turned into light, the lit colour taken as half the texture (ours).
// A dyed one (the lines after //DYE): its tint map's red is the place along the dye's row of the ramp, its blue how
// much of the colour is the dye's.
// viewer/lit_materials.gd makes the variants (see-through, no shadow received, with a highlight, dyed).
shader_type spatial;
render_mode cull_back;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D env_tex : filter_linear_mipmap, repeat_disable, hint_default_black;
uniform sampler2D gloss_tex : filter_linear_mipmap, repeat_enable, hint_default_black;
uniform sampler2D glow_tex : filter_linear_mipmap, repeat_enable, hint_default_black;
uniform vec3 emissive = vec3(0.0); // the material's emissive colour: light of its own on the texture
uniform vec3 specular = vec3(0.0);
uniform float power = 1.0;
//DYE uniform sampler2D tint_tex : filter_linear_mipmap, repeat_enable, hint_default_black;
//DYE uniform sampler2D ramp_tex : filter_linear, repeat_disable;
//DYE uniform float dye_row = 0.0;

#include "res://viewer/appearance_fx.gdshaderinc"
uniform sampler2D mask_tex : filter_linear_mipmap, repeat_enable, hint_default_white;
uniform bool ghost = false;  // the actor_ghost programs: opacity times slot 19's and the FX function's value

varying vec3 shine;

vec3 stored(vec3 c) {
	return pow(max(c, vec3(0.0)), vec3(1.0 / 2.2));
}

void fragment() {
	vec4 t = texture(albedo_tex, UV);
	//DYE vec3 mask = texture(tint_tex, UV).rgb;
	//DYE t.rgb = pow(mix(stored(t.rgb), texture(ramp_tex, vec2(mask.r, dye_row)).rgb, mask.b), vec3(2.2));
	ALBEDO = t.rgb;
	float moving = fx_value(TIME);
	//ALPHA *= t.a * (ghost ? texture(mask_tex, UV).a * moving : 1.0);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	vec3 body = stored(t.rgb);
	vec3 env = texture(env_tex, vec2(0.5) - 0.5 * vec2(NORMAL.x, NORMAL.y)).rgb;
	shine = env * texture(gloss_tex, UV).rgb * 0.5;
	vec3 more = body * (texture(glow_tex, UV).rgb * moving + emissive) + shine;
	vec3 base = body * 0.5;
	EMISSION = pow(min(base + more, vec3(1.0)), vec3(2.2)) - pow(base, vec3(2.2));
}
//LIGHT
