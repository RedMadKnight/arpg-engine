// Scene navigation (ported from d3sno's navigation.py): the square grid of a .scn (height and flags
// per square, with an edge around it), the navigation cells (boxes with flags) and their neighbour
// edges, the coarse grid of cell lookups, the borders and the special flags. On Switch the sections
// are in the scene; on ps3 and x360 they are in the scene's .nav (Scene\<stem>\0000.nav), laid out
// back to back, and the scene holds their counts.
#pragma once

#include <cstddef>
#include <cstdint>
#include <string>
#include <vector>

namespace d3 {

const uint32_t NAV_FLAG_WALK = 1u << 0;
const uint16_t NEIGHBOUR_BORDER = 0xFFFF;
const uint16_t BORDER_INDEX_BASE = 0x8000;
const float SQUARE_SIZE = 2.5f;  // the side of a grid square in world units (d3sno square_in_world)

struct NavHeader {
	uint32_t width = 0, height = 0, type = 0, square_count = 0;
	uint32_t edge_top = 0, edge_bottom = 0, edge_left = 0, edge_right = 0;
	float height_min = 0, height_max = 0, edge_height = 0;
	uint32_t edge_flags = 0;
	uint32_t cell_count = 0, neighbour_count = 0;
	float coarse_feet = 0, coarse_feet_inverse = 0;
	uint32_t coarse_squares = 0, coarse_width = 0, coarse_height = 0;
	uint32_t lookup_count = 0, border_count = 0;

	int64_t inner_width() const { return int64_t(width) - edge_left - edge_right; }
	int64_t inner_height() const { return int64_t(height) - edge_top - edge_bottom; }
	// Grid, cells, neighbours, coarse grid, lookups and borders, in bytes.
	void section_sizes(uint64_t out[6]) const;
};

struct NavCell {
	float min[3], max[3];
	uint16_t flags, neighbour_count;
	uint32_t first_neighbour;
};

struct NavPair16 {  // a neighbour (flags, cell), a lookup (flags, cell) or a border (cell, sides)
	uint16_t a, b;
};

struct CoarseSquare {
	uint16_t flags, count, first_lookup;
};

struct Navigation {
	NavHeader header;
	bool has_sections = true;  // false: ps3 or x360 without its .nav
	std::vector<NavPair16> grid;  // (z, flags) per inner square, row by row
	std::vector<NavCell> cells;
	std::vector<NavPair16> neighbours;
	std::vector<CoarseSquare> coarse;
	std::vector<NavPair16> lookups;
	std::vector<NavPair16> borders;  // (cell, sides)
	std::vector<uint8_t> special_flags;
	std::vector<std::string> warnings;

	// d3sno Navigation.square, layer 0: the height and flags of square (x, y) of the full mesh
	// (the edge squares take the edge height and flags). False outside the mesh.
	bool square(int64_t x, int64_t y, float &height, uint32_t &flags, bool &is_edge) const;
};

// A .scn; on ps3 and x360 also its .nav (nav null when there is none: a scene whose sections are
// not all empty then comes back with has_sections false).
bool parse_navigation(const uint8_t *data, size_t size, const std::string &build, const uint8_t *nav,
		size_t nav_size, Navigation &out, std::string *error);

}  // namespace d3
