#include "navigation.h"
#include "view.h"

namespace d3 {

namespace {

using namespace bin;

const uint32_t SIGNATURE = 0xDEADBEEF;
const uint64_t CELL_SIZE = 32, NEIGHBOUR_SIZE = 4, COARSE_SIZE = 6, LOOKUP_SIZE = 4, BORDER_SIZE = 4,
			   GRID_ENTRY_SIZE = 4;
const uint64_t SPECIAL_FLAGS_PS3_AT = 0x228;
const uint64_t SPECIAL_FLAGS_PAIR = 0xA0;  // a file position, not a body offset
const uint16_t EMPTY_COARSE = 0xFFFF;
const char *const SECTION_NAMES[6] = { "grid", "cells", "neighbours", "coarse grid", "lookups", "borders" };
const uint64_t SECTION_PAIRS[6] = { 0x80, 0x190, 0x1A8, 0x1D0, 0x1E8, 0x200 };  // body offsets (Switch)

NavHeader read_header(const View &v) {
	auto u = [&](uint64_t body) { return v.u32(0x10 + body, "scene header"); };
	auto f = [&](uint64_t body) { return v.f32(0x10 + body, "scene header"); };
	NavHeader h;
	h.width = u(0x40);
	h.height = u(0x44);
	h.type = u(0x48);
	h.square_count = u(0x4C);
	h.edge_top = u(0x50);
	h.edge_bottom = u(0x54);
	h.edge_left = u(0x58);
	h.edge_right = u(0x5C);
	h.height_min = f(0x60);
	h.height_max = f(0x64);
	h.edge_height = f(0x68);
	h.edge_flags = u(0x6C);
	h.cell_count = u(0x180);
	h.neighbour_count = u(0x198);
	h.coarse_feet = f(0x1B0);
	h.coarse_feet_inverse = f(0x1B4);
	h.coarse_squares = u(0x1B8);
	h.coarse_width = u(0x1BC);
	h.coarse_height = u(0x1C0);
	h.lookup_count = u(0x1D8);
	h.border_count = u(0x1F0);
	return h;
}

void pairs16(const View &s, std::vector<NavPair16> &out) {
	for (uint64_t i = 0; i + 4 <= s.size; i += 4) {
		out.push_back({ s.u16(i), s.u16(i + 2) });
	}
}

void fill_sections(Navigation &nav, const View sections[6]) {
	pairs16(sections[0], nav.grid);
	const View &c = sections[1];
	for (uint64_t i = 0; i + CELL_SIZE <= c.size; i += CELL_SIZE) {
		NavCell cell;
		for (int k = 0; k < 3; k++) {
			cell.min[k] = c.f32(i + 4 * k);
			cell.max[k] = c.f32(i + 12 + 4 * k);
		}
		cell.flags = c.u16(i + 24);
		cell.neighbour_count = c.u16(i + 26);
		cell.first_neighbour = c.u32(i + 28);
		nav.cells.push_back(cell);
	}
	pairs16(sections[2], nav.neighbours);
	const View &q = sections[3];
	for (uint64_t i = 0; i + COARSE_SIZE <= q.size; i += COARSE_SIZE) {
		nav.coarse.push_back({ q.u16(i), q.u16(i + 2), q.u16(i + 4) });
	}
	pairs16(sections[4], nav.lookups);
	pairs16(sections[5], nav.borders);
}

void check_links(Navigation &nav) {
	auto &w = nav.warnings;
	const size_t cells = nav.cells.size();
	for (size_t i = 0; i < cells; i++) {
		const NavCell &c = nav.cells[i];
		if (uint64_t(c.first_neighbour) + c.neighbour_count > nav.neighbours.size()) {
			w.push_back("cell " + std::to_string(i) + ": neighbours past the table");
		}
	}
	for (size_t i = 0; i < nav.neighbours.size(); i++) {
		const NavPair16 &e = nav.neighbours[i];
		if (e.a == NEIGHBOUR_BORDER) {
			int64_t border = int64_t(e.b) - BORDER_INDEX_BASE;
			if (border < 0 || uint64_t(border) >= nav.borders.size()) {
				w.push_back("neighbour " + std::to_string(i) + ": border " + std::to_string(border) + " does not exist");
			}
		} else if (e.b >= cells) {
			w.push_back("neighbour " + std::to_string(i) + ": cell " + std::to_string(e.b) + " does not exist");
		} else if (e.a != (nav.cells[e.b].flags & 0x0FFF)) {
			w.push_back("neighbour " + std::to_string(i) + ": flags differ from the target cell");
		}
	}
	for (size_t i = 0; i < nav.coarse.size(); i++) {
		const CoarseSquare &s = nav.coarse[i];
		bool empty = s.flags == EMPTY_COARSE && s.count == 0;
		if (uint64_t(s.first_lookup) + s.count > nav.lookups.size() && !empty) {
			w.push_back("coarse square " + std::to_string(i) + ": lookups past the table");
		}
	}
	for (size_t i = 0; i < nav.lookups.size(); i++) {
		if (nav.lookups[i].b >= cells) {
			w.push_back("lookup " + std::to_string(i) + ": cell " + std::to_string(nav.lookups[i].b) + " does not exist");
		}
	}
	for (size_t i = 0; i < nav.borders.size(); i++) {
		if (nav.borders[i].a >= cells) {
			w.push_back("border " + std::to_string(i) + ": cell " + std::to_string(nav.borders[i].a) + " does not exist");
		}
	}
}

std::vector<uint8_t> bytes_of(const View &v) { return std::vector<uint8_t>(v.data, v.data + v.size); }

}  // namespace

void NavHeader::section_sizes(uint64_t out[6]) const {
	uint64_t inner = uint64_t(inner_width()) * uint64_t(inner_height());
	out[0] = GRID_ENTRY_SIZE * inner;
	out[1] = CELL_SIZE * cell_count;
	out[2] = NEIGHBOUR_SIZE * neighbour_count;
	out[3] = COARSE_SIZE * uint64_t(coarse_width) * coarse_height;
	out[4] = LOOKUP_SIZE * lookup_count;
	out[5] = BORDER_SIZE * border_count;
}

bool Navigation::square(int64_t x, int64_t y, float &h, uint32_t &flags, bool &is_edge) const {
	const NavHeader &n = header;
	if (x < 0 || y < 0 || x >= int64_t(n.width) || y >= int64_t(n.height)) {
		return false;
	}
	int64_t ix = x - n.edge_left, iy = y - n.edge_top;
	if (ix < 0 || iy < 0 || ix >= n.inner_width() || iy >= n.inner_height() || grid.empty()) {
		h = n.edge_height;
		flags = n.edge_flags;
		is_edge = true;
		return true;
	}
	size_t index = size_t(ix + n.inner_width() * iy);
	if (index >= grid.size()) {
		return false;
	}
	float span = n.height_max - n.height_min;
	h = n.height_min + span * float(double(grid[index].a) / 65535.0);
	flags = grid[index].b;
	is_edge = false;
	return true;
}

bool parse_navigation(const uint8_t *data, size_t size, const std::string &build, const uint8_t *nav,
		size_t nav_size, Navigation &out, std::string *error) {
	out = Navigation();
	try {
		if (build != "ps3" && build != "switch" && build != "x360") {
			raise("unknown build " + build);
		}
		if (size < 0x10) {
			raise("file of " + std::to_string(size) + " bytes is too short for an SNO header");
		}
		View v{ data, size, build != "switch" };
		if (v.u32(0) != SIGNATURE) {
			raise("bad SNO signature");
		}
		NavHeader &h = out.header;
		h = read_header(v);
		if (h.inner_width() < 0 || h.inner_height() < 0) {
			raise("edges leave an inner grid of " + std::to_string(h.inner_width()) + "x" + std::to_string(h.inner_height()));
		}
		const uint64_t inner = uint64_t(h.inner_width()) * uint64_t(h.inner_height());
		if (uint64_t(h.square_count) != uint64_t(h.width) * h.height) {
			out.warnings.push_back("square count " + std::to_string(h.square_count) + " for " +
					std::to_string(h.width) + "x" + std::to_string(h.height));
		}
		uint64_t sizes[6];
		h.section_sizes(sizes);
		View sections[6];
		if (build == "switch") {
			for (int i = 0; i < 6; i++) {
				Pair p = v.pair(0x10 + SECTION_PAIRS[i], SECTION_NAMES[i]);
				if (p.size != sizes[i]) {
					raise(std::string(SECTION_NAMES[i]) + ": pair size " + std::to_string(p.size) + ", expected " +
							std::to_string(sizes[i]));
				}
				sections[i] = v.pair_data(p, SECTION_NAMES[i]);
			}
			out.special_flags = bytes_of(v.pair_data(v.pair(SPECIAL_FLAGS_PAIR), "special flags"));
		} else {
			if (build == "x360") {
				out.special_flags = bytes_of(v.pair_data(v.pair(SPECIAL_FLAGS_PAIR), "special flags"));
				for (int i = 0; i < 6; i++) {
					Pair p = v.pair(0x10 + SECTION_PAIRS[i], SECTION_NAMES[i]);
					if (p.offset != 0 || p.size != 0) {
						out.warnings.push_back(std::string("x360 scene: ") + SECTION_NAMES[i] + " pair is not empty");
					}
				}
			} else {
				uint64_t n = (inner + 1) / 2;
				v.need(SPECIAL_FLAGS_PS3_AT, n, "special flags");
				out.special_flags.assign(data + SPECIAL_FLAGS_PS3_AT, data + SPECIAL_FLAGS_PS3_AT + n);
			}
			uint64_t total = 0;
			for (uint64_t s : sizes) {
				total += s;
			}
			if (nav == nullptr) {
				if (total) {
					out.has_sections = false;
					return true;
				}
				nav_size = 0;
			}
			if (nav_size != total) {
				raise(".nav of " + std::to_string(nav_size) + " bytes, expected " + std::to_string(total));
			}
			View n{ nav, nav_size, true };
			n.big = v.big;
			uint64_t pos = 0;
			for (int i = 0; i < 6; i++) {
				sections[i] = n.sub(pos, sizes[i]);
				pos += sizes[i];
			}
		}
		if (out.special_flags.size() != (inner + 1) / 2) {
			out.warnings.push_back(std::to_string(out.special_flags.size()) + " special flag bytes for " +
					std::to_string(inner) + " squares");
		}
		fill_sections(out, sections);
		check_links(out);
		return true;
	} catch (const FormatError &e) {
		if (error) {
			*error = e.what();
		}
		out = Navigation();
		return false;
	}
}

}  // namespace d3
