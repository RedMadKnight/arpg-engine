// Leaves and grass of a location (shader maps named scene_foliage*) with their lightmap (see
// lightmapped.gdshaderinc). Their textures are leaf atlases whose alpha is almost all 0 or 1, so the
// leaves are cut out sharply (alpha scissor, edges smoothed by alpha to coverage) instead of blended:
// they then hide one another in depth order rather than smearing into one flat sheet. Light also
// shines through a leaf from behind (BACKLIGHT). All our own choices: the game's foliage shader is
// not described.
shader_type spatial;
render_mode cull_disabled;
#include "res://viewer/lightmapped.gdshaderinc"
uniform float cutoff = 0.5;
uniform float translucency = 0.45;

void fragment() {
	vec4 c = lightmapped(UV, UV2);
	ALBEDO = c.rgb;
	ALPHA = c.a;
	ALPHA_SCISSOR_THRESHOLD = cutoff;
	ALPHA_ANTIALIASING_EDGE = 0.3;
	ALPHA_TEXTURE_COORDINATE = UV * vec2(textureSize(albedo_tex, 0));
	BACKLIGHT = c.rgb * translucency;
	ROUGHNESS = 1.0;
}
