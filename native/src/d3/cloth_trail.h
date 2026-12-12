// Cloth settings (.clt: stiffness, density, damping, wind and collision switches; the cloth mesh
// itself is in the appearance) and trails (.trl: a ribbon left behind a moving point: its length in
// samples, life and fade, colour and opacity over its life and along it, and its material). Layouts
// and meanings from a clean-room description of the game files (names from d3sno's type tables).
// Switch and X360; PS3 (100-byte cloth without its local wind, 280-byte trail records).
#pragma once

#include <cstddef>
#include <cstdint>
#include <string>
#include <vector>

namespace d3 {

struct Cloth {
	uint32_t flags = 0;              // bit 1 collides with spheres, bit 2 with the owner's own
	int32_t pre_steps = 0;
	float density = 1, from_parent = 0, stretching = 1, horizontal = 1, bending = 1;
	float explosion = 0, wind = 1, buoyancy = 0;  // buoyancy: per tick squared
	float stability = 1, damping = 0, friction = 0;
	int32_t planes[4] = { 0, 0, 0, 0 };
	int32_t wind_type = 0;           // 0 the level's, 1 local_wind
	float local_wind[3] = { 0, 0, 0 };
};

struct TrailCurve {
	float loop_start = 0, loop_end = 1;
	bool color = false;
	struct Node { float min[4] = { 0, 0, 0, 0 }, max[4] = { 0, 0, 0, 0 }; float time = 0; };
	std::vector<Node> nodes;         // colours 0..1 (r, g, b, a); floats in min[0], max[0]
};

struct TrailTexture {
	int32_t slot = 0, texture = -1;
	float tiling[2] = { 1, 1 }, scroll[2] = { 0, 0 };  // scroll: texture lengths a tick
};

struct Trail {
	uint32_t flags = 0;
	int32_t length = 0, length_delta = 0;  // samples
	int32_t duration = 0, duration_delta = 0, outro = 0, outro_delta = 0;  // ticks
	TrailCurve color_over_time, color_over_length, alpha, alpha_over_length;
	int32_t type = 0, circle_segments = 0;
	int32_t shader_map = -1;
	int32_t sort = 0;
	std::vector<TrailTexture> textures;
};

bool parse_cloth(const uint8_t *data, size_t size, const std::string &build, Cloth &out, std::string &error);
bool parse_trail(const uint8_t *data, size_t size, const std::string &build, Trail &out, std::string &error);

}  // namespace d3
