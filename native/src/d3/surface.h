// Surfaces (.srf, SNO group 43: what is walked on: its type and its splash and footstep particles) and
// materials (.mat, group 57: a scene material's shader map, colours, textures and tags). Layouts and
// meanings from a clean-room description of the game files (field and tag names from d3sno's tables),
// on Switch, X360 and PS3.
//
// A scene sub-object names its surface (appearance SubObject +0x50, PS3 +0x3C). The surface's type
// indexes the walking actor's footstep sound tags: run 0x10200 + type, walk 0x11000 + type, slide
// 0x11100 + type.
#pragma once

#include <cstddef>
#include <cstdint>
#include <string>
#include <vector>

namespace d3 {

const int SURFACE_GROUP = 43, MATERIAL_GROUP = 57;

// SurfaceType
const int32_t SURFACE_GRASS = 0, SURFACE_DIRT = 1, SURFACE_STONE = 2, SURFACE_METAL = 3, SURFACE_LAVA = 4,
		SURFACE_ICE = 5, SURFACE_FLESH = 6, SURFACE_WATER = 7, SURFACE_METAL_GRATE = 8, SURFACE_PAVEMENT = 9,
		SURFACE_SLIME = 10, SURFACE_WOOD = 11, SURFACE_CARPET = 12, SURFACE_BONE = 13, SURFACE_SNOW = 14,
		SURFACE_BLOOD = 15;

struct Surface {
	int32_t type = 0;
	// particles (group 27, -1 none): splash (0x50000), its ripple (0x50001), at each footstep
	// (0x50004), the footprint left behind (0x50005)
	int32_t splash = -1, ripple = -1, footstep = -1, footprint = -1;
};

struct MaterialTexture {
	int32_t slot = 0;      // ShaderTex: 1 diffuse, 2 lightmap, 3 normal map, 4 env map, 5 gloss, 11.. layers
	int32_t texture = -1;  // group 44, -1 slot declared without a texture
};

struct SceneMaterial {
	int32_t shader_map = -1;  // group 36
	float ambient[4] = { 1, 1, 1, 1 }, diffuse[4] = { 1, 1, 1, 1 }, specular[4] = { 0, 0, 0, 0 },
		  emissive[4] = { 0, 0, 0, 0 };
	float power = 0;        // specular exponent, 0 default
	int32_t sort = 0;       // draw order among transparent surfaces
	std::vector<MaterialTexture> textures;
	// tags: the surface of each of the five diffuse layers (0x30400.., layer n with diffuse slot 1, 11,
	// 13, 15, 17), the clutter particles growing from them (0x30200..), not walkable (0x30104), the
	// normal map's scale (0x30102, 1 unset)
	int32_t surface_layers[5] = { -1, -1, -1, -1, -1 };
	int32_t clutter_layers[5] = { -1, -1, -1, -1, -1 };
	bool non_walkable = false;
	float normal_scale = 1;
};

bool parse_surface(const uint8_t *data, size_t size, const std::string &build, Surface &out, std::string &error);
bool parse_scene_material(const uint8_t *data, size_t size, const std::string &build, SceneMaterial &out,
		std::string &error);

}  // namespace d3
