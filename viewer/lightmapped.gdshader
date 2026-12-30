// An opaque part of a location with its lightmap (see lightmapped.gdshaderinc).
shader_type spatial;
#include "res://viewer/lightmapped.gdshaderinc"

void fragment() {
	ALBEDO = lightmapped(UV, UV2).rgb;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
