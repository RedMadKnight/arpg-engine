// Parts of a location with vertex alpha (scene_vertalpha*): the stored vertex alpha (the colour's fourth byte) times
// the picture's fades their edges.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;

void fragment() {
	vec4 c = texture(albedo_tex, UV);
	ALBEDO = c.rgb;
	ROUGHNESS = 0.9;
	SPECULAR = 0.0;
	ALPHA *= c.a * COLOR.a;
}
