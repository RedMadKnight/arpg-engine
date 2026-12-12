// The hero seen through what stands between them and the camera (roofs, walls): an overlay pass
// drawn only where the scene's depth is nearer than the hero's own surface, and what is nearer is
// not the hero itself (a hand before the hip, the hair over a shoulder): a point of the scene within
// the hero's own upright cylinder (`hero_at`, `hero_reach`, `hero_height`) does not count. Our own effect.
shader_type spatial;
render_mode unshaded, depth_draw_never, depth_test_disabled, cull_back, blend_mix;

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform vec4 tint : source_color = vec4(0.55, 0.75, 1.0, 0.45);
uniform float gap = 0.6; // how much nearer the scene must be (world units)
uniform vec3 hero_at = vec3(0.0, -100000.0, 0.0); // the hero's feet (world)
uniform float hero_reach = 0.0;  // the hero's own cylinder: its radius
uniform float hero_height = 0.0; // and its height

void fragment() {
	float depth = texture(depth_tex, SCREEN_UV).r;
	vec4 at = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	float scene_z = at.z / at.w;
	if (scene_z < VERTEX.z + gap) {
		discard;
	}
	vec3 seen = (INV_VIEW_MATRIX * vec4(at.xyz / at.w, 1.0)).xyz; // what stands in front, in the world
	if (length(seen.xz - hero_at.xz) < hero_reach && seen.y > hero_at.y - 0.5 && seen.y < hero_at.y + hero_height) {
		discard; // the hero's own body
	}
	ALBEDO = tint.rgb;
	ALPHA = tint.a;
}
