// Explosions (.xpl: a push given to the bodies around a point) and camera shakes (.shk: eight curves
// over the shake's time: position amplitude and frequency, roll, pitch and yaw amplitude and
// frequency). Layouts and meanings from a clean-room description of the game files (names from
// d3sno's type tables). Switch and X360 (80-byte explosions, 48-byte curve headers); PS3 (76 and 40).
#pragma once

#include <cstddef>
#include <cstdint>
#include <string>
#include <vector>

namespace d3 {

struct Explosion {
	int32_t type = 0;             // 0 radial, 1 along the source's own frame, 2 along the world's
	uint32_t flags = 0;           // bit 0 melee
	float direction[3] = { 0, 0, 0 };  // not normalised
	float magnitude = 0;          // speed change a tick (x 60 a second); below 0 pulls in
	float min_radius = 0, delta_radius = 0;
	float min_scale = 1, delta_scale = 0;
	int32_t duration = 0;         // ticks; 0 one tick
	float chance = 100;           // percent
};

struct ShakeCurve {
	float loop_start = 0, loop_end = 1;
	int32_t distribution = 0;     // how a value between a node's min and max is drawn
	int components = 1;           // 3 for vectors
	struct Node { float min[3] = { 0, 0, 0 }, max[3] = { 0, 0, 0 }; float time = 0; };
	std::vector<Node> nodes;      // times 0..1 over the shake's duration
};

struct Shake {
	uint32_t flags = 0;           // bit 0 loops, bit 1 the owning player's camera only
	int32_t duration = 0, outro = 0;  // ticks
	float min_range = 0, max_range = 0;
	// position amplitude, position frequency, roll amplitude, roll frequency, pitch amplitude, pitch
	// frequency, yaw amplitude, yaw frequency
	ShakeCurve curves[8];
};

bool parse_explosion(const uint8_t *data, size_t size, const std::string &build, Explosion &out, std::string &error);
bool parse_shake(const uint8_t *data, size_t size, const std::string &build, Shake &out, std::string &error);

}  // namespace d3
