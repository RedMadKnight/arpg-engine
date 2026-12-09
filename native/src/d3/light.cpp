#include "light.h"
#include "view.h"

namespace d3 {

const char *const LIGHT_PATH_NAMES[PATH_COUNT] = {
	"inner_radius", "radius", "attenuation_0", "attenuation_1", "attenuation_2", "hotspot", "falloff",
	"ambient_color", "ambient_intensity", "color", "intensity", "specular_color", "specular_intensity",
};

namespace {

using namespace bin;

const uint32_t SIGNATURE = 0xDEADBEEF;
const uint64_t NODE_SIZE = 12;
const uint64_t TEXTURE_ANIMATION_PAIR = 24;  // tMatTexProjected.pTexAnimCompParams (bytes)

// Record positions (from file 0x10) of each build, from d3sno's LightDefinition rows.
struct Layout {
	uint64_t duration, priority, max_distance;
	uint64_t state[2];
	uint64_t path_size, nodes_pair;  // a path's size, and where in it the nodes pair is
	uint64_t size;                   // the record (the last field's end)
};
const Layout SWITCH_X360 = { 48, 52, 56, { 64, 688 }, 48, 40, 1312 };
const Layout PS3 = { 44, 48, 52, { 56, 576 }, 40, 32, 1096 };

PathKind kind_of(int path) {
	if (path == PATH_HOTSPOT || path == PATH_FALLOFF) {
		return PathKind::Angle;
	}
	if (path == PATH_AMBIENT_COLOR || path == PATH_COLOR || path == PATH_SPECULAR_COLOR) {
		return PathKind::Color;
	}
	return PathKind::Float;
}

LightPath read_path(const View &v, uint64_t at, const Layout &l, int index) {
	LightPath p;
	p.kind = kind_of(index);
	p.count = v.i32(at, "path header");
	p.loop_start = v.f32(at + 4);
	p.loop_end = v.f32(at + 8);
	p.distribution = v.i32(at + 12);
	p.scalar_function = v.i32(at + 16);
	p.lerp_zero = v.f32(at + 20);
	p.lerp_one = v.f32(at + 24);
	View nodes = v.pair_data(v.pair(at + l.nodes_pair, "path nodes"), "path nodes");
	for (uint64_t i = 0; i + NODE_SIZE <= nodes.size; i += NODE_SIZE) {
		PathNode n;
		if (p.kind == PathKind::Color) {
			for (int k = 0; k < 4; k++) {
				n.min_rgba[k] = nodes.data[i + k];
				n.max_rgba[k] = nodes.data[i + 4 + k];
			}
		} else {
			n.min = nodes.f32(i);
			n.max = nodes.f32(i + 4);
		}
		n.time = nodes.f32(i + 8);
		p.nodes.push_back(n);
	}
	return p;
}

}  // namespace

bool parse_light(const uint8_t *data, size_t size, const std::string &build, LightFile &out, std::string *error) {
	out = LightFile();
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
		const Layout &l = build == "ps3" ? PS3 : SWITCH_X360;
		v.need(0x10, l.size, "LightDefinition");
		const uint64_t r = 0x10;
		out.handle = v.i32(r + 0);
		out.flags = v.u32(r + 12);
		out.ignore_flags = v.u32(r + 16);
		out.type = v.i32(r + 20);
		out.projected_texture = v.i32(r + 40);
		out.duration = v.i32(r + l.duration);
		out.priority = v.i32(r + l.priority);
		out.max_player_distance = v.f32(r + l.max_distance);
		v.pair_data(v.pair(r + TEXTURE_ANIMATION_PAIR, "texture animation"), "texture animation");
		for (int s = 0; s < 2; s++) {
			for (int i = 0; i < PATH_COUNT; i++) {
				out.states[s][i] = read_path(v, r + l.state[s] + uint64_t(i) * l.path_size, l, i);
			}
		}
		return true;
	} catch (const FormatError &e) {
		if (error) {
			*error = e.what();
		}
		out = LightFile();
		return false;
	}
}

}  // namespace d3
