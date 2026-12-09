// Light definitions (.lit, SNO group 23), ported from d3sno: the LightDefinition rows of its layout
// table (f62_layouts.tsv) as effects.decode reads them, on Switch, x360 and ps3.
//
// The record starts at file 0x10. A light has a type, flags, a duration and two states (A and B),
// each of 13 curves ("paths"): a header (node count, loop points, distribution, scalar function)
// and a pair naming its nodes. A node is (min, max, time); in colour paths min and max are four
// RGBA bytes as stored, else floats (angles in the hotspot and falloff paths).
//
// What the values do when the game draws a light is not described by d3sno; the viewer's use of
// them (lights.gd / main.gd) is its own reading.
#pragma once

#include <array>
#include <cstddef>
#include <cstdint>
#include <string>
#include <vector>

namespace d3 {

const int LIGHT_GROUP = 23;

// LightType (d3sno f58_enums.tsv)
const int32_t LIGHT_DIRECTIONAL = 0, LIGHT_POINT = 1, LIGHT_SPOT = 2, LIGHT_CYLINDRICAL = 3, LIGHT_POINT_LINEAR = 4;

enum class PathKind { Float, Angle, Color };

struct PathNode {
	float min = 0, max = 0, time = 0;           // float and angle paths
	std::array<uint8_t, 4> min_rgba{}, max_rgba{};  // colour paths, as stored
};

struct LightPath {
	PathKind kind = PathKind::Float;
	int32_t count = 0;  // the stored node count (d3sno reports, and keeps, a count that differs)
	float loop_start = 0, loop_end = 0;
	int32_t distribution = 0, scalar_function = 0;
	float lerp_zero = 0, lerp_one = 0;
	std::vector<PathNode> nodes;  // as many as the pair holds (size / 12)
};

// The 13 paths of a state, in stored order.
enum LightPathIndex {
	PATH_INNER_RADIUS, PATH_RADIUS, PATH_ATTENUATION_0, PATH_ATTENUATION_1, PATH_ATTENUATION_2, PATH_HOTSPOT,
	PATH_FALLOFF, PATH_AMBIENT_COLOR, PATH_AMBIENT_INTENSITY, PATH_COLOR, PATH_INTENSITY, PATH_SPECULAR_COLOR,
	PATH_SPECULAR_INTENSITY, PATH_COUNT
};

extern const char *const LIGHT_PATH_NAMES[PATH_COUNT];

struct LightFile {
	int32_t handle = 0;
	uint32_t flags = 0;         // bit 0 infinite duration, bit 2 cross-fade with player distance
	uint32_t ignore_flags = 0;  // bit 0 actors, 1 interiors, 3 exteriors, 4 scenes and scene actors
	int32_t type = 0;           // LIGHT_*
	int32_t projected_texture = -1;
	int32_t duration = 0;       // ticks, 60 per second
	int32_t priority = 0;
	float max_player_distance = 0;
	std::array<std::array<LightPath, PATH_COUNT>, 2> states;
};

// false with *error set when d3sno would refuse the file.
bool parse_light(const uint8_t *data, size_t size, const std::string &build, LightFile &out, std::string *error);

}  // namespace d3
