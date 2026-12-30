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
// The _sideproj kin (`side_projection`) lay their textures on steep faces from the side, in the
// world's upright planes, so a cliff is not the ground's picture stretched down it; there the first
// two layers take their side textures (slots 12 and 14, which d3sno names alpha layer 1 and 2 but
// which on these shaders hold rock walls) when the part has them. The steepness at which the side
// takes over, and the side textures' size (the ground's, `world_tiling` per world unit), are ours.
// Lightmap as in lightmapped.gdshaderinc.
#include "res://viewer/lightmapped.gdshaderinc"

uniform sampler2D layer_tex[4] : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool has_layer[4];
uniform sampler2D mask_tex : hint_default_black, filter_linear, repeat_disable;
uniform float tiling = 16.0;
uniform bool side_projection = false;
uniform sampler2D side_tex[2] : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool has_side[2];
uniform float world_tiling = 0.1333;  // repeats per world unit: tiling over a scene of 120 units

varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

// The ground's colour with every texture read at `at`; `side` uses the side textures.
vec3 ground(vec2 at, vec4 w, bool side) {
	vec3 c = texture(albedo_tex, at).rgb;
	for (int i = 0; i < 4; i++) {
		if (has_layer[i]) {
			vec3 l = (side && i < 2 && has_side[i]) ? texture(side_tex[i], at).rgb : texture(layer_tex[i], at).rgb;
			c = mix(c, l, w[i]);
		}
	}
	return c;
}

void fragment() {
	vec4 w = texture(mask_tex, UV);
	vec3 c = ground(UV * tiling, w, false);
	if (side_projection) {
		vec3 n = normalize(world_normal);
		float steep = 1.0 - smoothstep(0.45, 0.75, abs(n.y));
		if (steep > 0.0) {
			vec2 along_x = vec2(world_pos.z, -world_pos.y) * world_tiling;  // a face looking along x
			vec2 along_z = vec2(world_pos.x, -world_pos.y) * world_tiling;  // a face looking along z
			float fx = abs(n.x) / max(abs(n.x) + abs(n.z), 0.0001);
			fx = smoothstep(0.3, 0.7, fx);
			vec3 side = mix(ground(along_z, w, true), ground(along_x, w, true), fx);
			c = mix(c, side, steep);
		}
	}
	float light = texture(lightmap_tex, vec2(UV2.x, UV2.y * lightmap_v_scale)).r;
	ALBEDO = c * mix(1.0, light, lightmap_strength);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
#ifdef VERTEX_BLEND
	ALPHA = COLOR.a;  // the stored vertex alpha: 0 where the part fades into the ground around it
#endif
}
