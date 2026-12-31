// Water in a location (shader maps scene_river*, scene_large_water*): our own stand-in for the
// game's water shaders, which d3sno does not describe. The part's diffuse slot holds a water normal
// map; two copies of it drift over each other (the drift is our own choice: the materials name no
// texture animation). The stored vertex alpha (the colour's fourth byte, 0 at a river's banks)
// fades the edges, as it does on every river of Tristram.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, specular_schlick_ggx;

uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform vec4 tint : source_color = vec4(0.10, 0.20, 0.24, 1.0);
uniform float opacity = 0.82;
uniform float normal_strength = 0.6;
// the ripples move toward higher V (sampling at UV + drift * TIME moves them against the drift): every
// waterfall of Tristram drops as its V grows, and the rivers that feed them are laid out the same way
uniform vec2 drift_a = vec2(0.015, -0.06);  // UV per second
uniform vec2 drift_b = vec2(-0.03, -0.04);
uniform bool vertex_alpha = true;
uniform float ripple_light = 0.35;

void fragment() {
	vec3 a = texture(normal_tex, UV + drift_a * TIME).rgb;
	vec3 b = texture(normal_tex, UV * 1.37 + drift_b * TIME).rgb;
	NORMAL_MAP = normalize(mix(a, b, 0.5) * 2.0 - 1.0) * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = normal_strength;
	// the ripples also lighten and darken the water a little, so the drift shows under any light
	float ripple = (a.r - 0.5) + (b.g - 0.5);
	ALBEDO = max(tint.rgb + vec3(ripple * ripple_light), vec3(0.0));  // never below black
	ROUGHNESS = 0.08;
	SPECULAR = 0.8;
	ALPHA *= opacity * (vertex_alpha ? COLOR.a : 1.0);
}

// its glints: the light's own specular strength (light_curves.gd) is for the game's materials, not for this stand-in
void light() {
	DIFFUSE_LIGHT += max(dot(NORMAL, LIGHT), 0.0) * ATTENUATION * LIGHT_COLOR / PI;
	SPECULAR_LIGHT += pow(max(dot(NORMAL, normalize(LIGHT + VIEW)), 0.0), 300.0) * 2.0 * ATTENUATION * LIGHT_COLOR / PI;
}
