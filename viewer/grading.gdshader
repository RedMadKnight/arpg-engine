// A weather's colour correction over the finished 3D picture, under the interface: two 64-cube colour
// tables, `middle` and `edge`, mixed by the mask texture (white: the middle one).
shader_type canvas_item;
render_mode unshaded, blend_disabled;

uniform sampler2D screen : hint_screen_texture, filter_nearest, repeat_disable;
uniform sampler3D middle : filter_linear, repeat_disable;
uniform sampler3D edge : filter_linear, repeat_disable;
uniform sampler2D mask : filter_linear, repeat_disable;
uniform float strength = 1.0;

void fragment() {
	vec3 c = clamp(textureLod(screen, SCREEN_UV, 0.0).rgb, 0.0, 1.0);
	vec3 at = c * (63.0 / 64.0) + 0.5 / 64.0;
	vec3 graded = mix(texture(edge, at).rgb, texture(middle, at).rgb, texture(mask, UV).r);
	COLOR = vec4(mix(c, graded, strength), 1.0);
}
