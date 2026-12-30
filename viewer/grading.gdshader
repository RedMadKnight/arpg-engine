// A weather's colour correction over the finished 3D picture, under the interface: two 64-cube colour
// tables, `middle` and `edge`, mixed by the mask texture (white: the middle one).
shader_type canvas_item;
render_mode unshaded, blend_disabled;

uniform sampler2D screen : hint_screen_texture, filter_nearest, repeat_disable;
uniform sampler3D middle : filter_linear, repeat_disable;
uniform sampler3D edge : filter_linear, repeat_disable;
uniform sampler2D mask : filter_linear, repeat_disable;
uniform float strength = 1.0;
uniform float lines = 0.0; // a retro look: so many dots in the picture's height (0 none)

void fragment() {
	vec2 from = SCREEN_UV;
	if (lines > 0.0) {
		vec2 dots = vec2(lines * SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x, lines);
		from = (floor(from * dots) + 0.5) / dots;
	}
	vec3 c = clamp(textureLod(screen, from, 0.0).rgb, 0.0, 1.0);
	vec3 at = c * (63.0 / 64.0) + 0.5 / 64.0;
	vec3 graded = mix(texture(edge, at).rgb, texture(middle, at).rgb, texture(mask, UV).r);
	COLOR = vec4(mix(c, graded, strength), 1.0);
}
