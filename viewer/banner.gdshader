shader_type spatial;
// The player's banner (the game's shader map "banner"): its shape's red is the cloth's shading, its green where the
// pattern goes (the trim elsewhere), its blue the cut-out; the sigil and its accent lie over it by the second UV, which
// each placement's own mesh lays out. Each dye is a ramp from its dark tint to its light one.
render_mode cull_disabled, specular_disabled;

uniform sampler2D shape : filter_linear_mipmap, repeat_disable;
uniform sampler2D pattern : filter_linear_mipmap, repeat_disable;
uniform sampler2D sigil : filter_linear_mipmap, repeat_disable;
uniform sampler2D accent : filter_linear_mipmap, repeat_disable;
uniform vec4 shape_light = vec4(1.0);
uniform vec4 shape_dark = vec4(0.0);
uniform vec4 pattern_light = vec4(1.0);
uniform vec4 pattern_dark = vec4(0.0);
uniform vec4 sigil_light = vec4(1.0);
uniform vec4 sigil_dark = vec4(0.0);


void fragment() {
	vec3 t = texture(shape, UV).rgb;
	float p = texture(pattern, UV).r;
	float s = max(texture(sigil, UV2).r, texture(accent, UV2).r);
	vec3 trim = mix(shape_dark.rgb, shape_light.rgb, clamp(1.1 * t.r, 0.0, 1.0));
	vec3 field = mix(pattern_dark.rgb, pattern_light.rgb, clamp(t.r * (0.2 * p + 0.6), 0.0, 1.0));
	vec3 sign = mix(sigil_dark.rgb, sigil_light.rgb, clamp(1.1 * t.r, 0.0, 1.0));
	vec3 c = mix(mix(trim, field, t.g), sign, s);  // (the tints and masks are as the files hold them)
	ALBEDO = pow(c, vec3(2.2));
	ROUGHNESS = 1.0;
	ALPHA = t.b;
	ALPHA_SCISSOR_THRESHOLD = 0.4;
}
