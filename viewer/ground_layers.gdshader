// The layered ground of a location (scene_opaque_5_layer_floor and its _sideproj, gloss and vertalpha
// kin): the base diffuse (slot 1) with up to four ground layers over it (SHADERTEX_DIFFUSE_LAYER_1..4,
// slots 11, 13, 15, 17), each laid on by one channel of the scene's world mask (SHADERTEX_ALPHA, slot
// 19, the *_worldMask texture: red layer 1, green 2, blue 3, alpha 4). On these parts the first
// texture coordinate is the part's place in its scene, 0 to 1 over the scene (it is so on every such
// part of Tristram), and the mask, a picture of the whole scene, is read there; the second coordinate
// feeds only the lightmap (d3sno shader_uv2.tsv: these shaders read it at the lightmap's stage only).
// The base and the layers repeat `tiling` times over the scene: the game's shader constants that set
// this are not in the data, so the number is ours (main.gd GROUND_TILING). Which channel goes with
// which layer, and that the layers are laid in order over the base, is our reading of the masks.
// Lightmap as in lightmapped.gdshaderinc.
shader_type spatial;
#include "res://viewer/lightmapped.gdshaderinc"

uniform sampler2D layer_tex[4] : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool has_layer[4];
uniform sampler2D mask_tex : filter_linear, repeat_disable;
uniform float tiling = 16.0;

void fragment() {
	vec2 tiled = UV * tiling;
	vec3 c = texture(albedo_tex, tiled).rgb;
	vec4 w = texture(mask_tex, UV);
	for (int i = 0; i < 4; i++) {
		if (has_layer[i]) {
			c = mix(c, texture(layer_tex[i], tiled).rgb, w[i]);
		}
	}
	float light = texture(lightmap_tex, vec2(UV2.x, UV2.y * lightmap_v_scale)).r;
	ALBEDO = c * mix(1.0, light, lightmap_strength);
	ROUGHNESS = 1.0;
}
