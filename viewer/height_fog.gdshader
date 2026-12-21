// A weather's height fog (braki2 326): a full-screen pass on the camera that finds, from the depth
// buffer, the world height of what each pixel shows and lays the fog colour over it by how deep it
// lies in the band: none at `top` (the weather's Height Fog Start), all at `bottom` (its Height Fog
// End), linear between (ours: the game's curve is not described). Where nothing is drawn (the void
// beyond the scenes) a view looking down counts as far below: all fog. `strength` fades it with the
// weather's blend. Godot's own height fog has no distance part; this one has none either, as the
// game's band is a height band. Ours: see-through surfaces (mist planes, water, particles) drawn
// after it are not fogged by it. Our own shader.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, depth_test_disabled, cull_disabled, fog_disabled, shadows_disabled;

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform vec4 fog_colour : source_color = vec4(0.5, 0.5, 0.5, 1.0);
uniform float top = 0.0;
uniform float bottom = -100.0;
uniform float strength = 0.0;

void vertex() {
	POSITION = vec4(VERTEX.xy * 2.0, 1.0, 1.0); // (a 1x1 quad stretched over the whole screen, at the near plane)
}

void fragment() {
	float depth = texture(depth_tex, SCREEN_UV).r;
	float k;
	if (depth <= 0.000001) { // nothing drawn (reversed depth: 0 is infinitely far)
		vec4 dir = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, 1.0, 1.0);
		vec3 ray = (INV_VIEW_MATRIX * vec4(normalize(dir.xyz / dir.w), 0.0)).xyz;
		k = ray.y < 0.0 ? 1.0 : 0.0;
	} else {
		vec4 at = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
		vec3 seen = (INV_VIEW_MATRIX * vec4(at.xyz / at.w, 1.0)).xyz;
		k = clamp((top - seen.y) / max(top - bottom, 0.001), 0.0, 1.0);
	}
	ALBEDO = fog_colour.rgb;
	ALPHA = k * strength;
}
