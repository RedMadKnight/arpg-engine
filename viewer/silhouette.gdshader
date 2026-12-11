// The hero seen through what stands between them and the camera (roofs, walls): an overlay pass
// drawn only where the scene's depth is nearer than the hero's own surface. Our own effect.
shader_type spatial;
render_mode unshaded, depth_draw_never, depth_test_disabled, cull_back, blend_mix;

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform vec4 tint : source_color = vec4(0.55, 0.75, 1.0, 0.45);
uniform float gap = 0.6; // how much nearer the scene must be (world units)

void fragment() {
	float depth = texture(depth_tex, SCREEN_UV).r;
	vec4 at = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	float scene_z = at.z / at.w;
	if (scene_z < VERTEX.z + gap) {
		discard;
	}
	ALBEDO = tint.rgb;
	ALPHA = tint.a;
}
