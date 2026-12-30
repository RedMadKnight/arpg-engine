// A part of a location with transparent pixels (leaves, grass, overlays) and its lightmap (see
// lightmapped.gdshaderinc). Drawn with a depth pre-pass, so the solid pixels of leaves hide what lies
// behind them in the right order and only the soft edges blend.
shader_type spatial;
render_mode depth_prepass_alpha, cull_disabled;
#include "res://viewer/lightmapped.gdshaderinc"

void fragment() {
	vec4 c = lightmapped(UV, UV2);
	ALBEDO = c.rgb;
	ALPHA *= c.a; // (times what a fading wall leaves)
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
