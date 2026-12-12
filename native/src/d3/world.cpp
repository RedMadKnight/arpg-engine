#include "world.h"
#include "tags.h"
#include "view.h"

namespace d3 {

namespace {

using namespace bin;

const uint32_t SIGNATURE = 0xDEADBEEF;
const uint64_t SCENE_FIXED = 0x218;
const uint64_t MARKER_SET_FIXED = 0xC8;
const uint64_t MARKER_SIZE = 88;
const uint64_t CIRCLE_SIZE = 12;
const uint64_t LINK_SIZE = 8;
const uint32_t SCALE_TAG = 0x80000;
const uint64_t GENERATOR_SIZE = 120;
const uint64_t LIST_SIZE = 24;
const uint64_t COMMAND_SIZE = 152;
const uint64_t COMMAND_NAME = 128;
const uint64_t CELL_SIZE = 36;

uint64_t body(uint64_t at) { return 0x10 + at; }

void check_header(const uint8_t *data, size_t size, const std::string &build) {
	if (build != "ps3" && build != "switch" && build != "x360") {
		raise("unknown build " + build);
	}
	if (size < 0x1C) {
		raise("file of " + std::to_string(size) + " bytes is too short for an SNO header");
	}
	View view{ data, size, build != "switch" };
	if (view.u32(0) != SIGNATURE) {
		raise("bad SNO signature");
	}
}

void read_floats(const View &v, uint64_t at, float *out, int n, const char *what) {
	for (int i = 0; i < n; i++) {
		out[i] = v.f32(at + 4 * uint64_t(i), what);
	}
}

Bounds read_bounds(const View &v, uint64_t at) {
	Bounds b;
	read_floats(v, body(at), b.centre, 3, "bounds");
	read_floats(v, body(at) + 12, b.half_extent, 3, "bounds");
	return b;
}

std::vector<uint32_t> u32_list(const View &v, uint64_t at, const char *what) {
	View raw = v.pair_data(v.pair(body(at), what), what);
	if (raw.size % 4) {
		raise(std::string(what) + ": " + std::to_string(raw.size) + " bytes is not a list of u32");
	}
	std::vector<uint32_t> out;
	for (uint64_t i = 0; i < raw.size; i += 4) {
		out.push_back(raw.u32(i));
	}
	return out;
}

Marker read_marker(const View &view, uint64_t at) {
	view.need(at, MARKER_SIZE, "marker");
	View r = view.sub(at, MARKER_SIZE);
	Pair tag_pair = r.pair(0x30);
	int32_t link_count = r.i32(0x40);
	Pair link_pair = r.pair(0x44);
	if (link_count < 0 || link_pair.size != uint64_t(link_count) * LINK_SIZE) {
		raise("links size " + std::to_string(link_pair.size) + " for " + std::to_string(link_count));
	}
	View links = view.pair_data(link_pair, "marker links");
	Marker m;
	for (uint64_t i = 0; i < links.size; i += LINK_SIZE) {
		m.links.emplace_back(links.u32(i), links.u32(i + 4));
	}
	m.name_hash = r.u32(0);
	m.type = r.u32(8);
	read_floats(r, 0x0C, m.rotation, 4, "marker rotation");
	read_floats(r, 0x1C, m.position, 3, "marker position");
	m.group = r.i32(0x28);
	m.handle = r.i32(0x2C);
	View tags = view.pair_data(tag_pair, "marker tag map");
	if (tags.size) {
		try {  // lenient, as d3sno reads marker maps: the records before a problem stay
			read_tag_records(tags, 0, tags.size, "marker", true, m.tags);
		} catch (const FormatError &e) {
			m.tag_error = e.what();
		}
	}
	return m;
}

std::vector<SceneEntry> read_entries(const View &view, const View &record, const std::string &build) {
	Pair pair = record.pair(0);
	int32_t count = record.i32(8);
	uint64_t size = build == "ps3" ? 240 : 256;
	if (count < 0 || pair.size != uint64_t(count) * size) {
		raise("scene chunk size " + std::to_string(pair.size) + " for " + std::to_string(count) + " entries");
	}
	View raw = view.pair_data(pair, "scene chunk");
	uint64_t cluster_at = build != "ps3" ? 0xAC : 0x9C;
	std::vector<SceneEntry> out;
	for (int32_t i = 0; i < count; i++) {
		View e = raw.sub(uint64_t(i) * size, size);
		SceneEntry s;
		s.group = e.i32(0);
		s.handle = e.u32(4);
		read_floats(e, 8, s.rotation, 4, "scene rotation");
		read_floats(e, 0x18, s.position, 3, "scene position");
		for (int k = 0; k < 4; k++) {
			s.level_areas[k] = e.i32(0x30 + 4 * uint64_t(k));
		}
		s.cluster_id = e.i32(cluster_at);
		out.push_back(s);
	}
	return out;
}

std::vector<TagRecord> read_tags(const View &view, const Pair &pair, const std::string &name) {
	std::vector<TagRecord> out;
	View tags = view.pair_data(pair, "tag map");
	if (tags.size) {
		read_tag_records(tags, 0, tags.size, name, true, out);
	}
	return out;
}

// d3sno 0.32 world._read_generator
Generator read_generator(const View &view, const View &g, const std::string &build) {
	Generator out;
	uint64_t tile_size = build == "ps3" ? 72 : 80;
	uint64_t cluster_at = build == "ps3" ? 0x44 : 0x48;
	Pair tiles_pair = g.pair(0);
	View tiles = view.pair_data(tiles_pair, "tiles");
	if (tiles.size % tile_size) {
		raise("tiles of " + std::to_string(tiles.size) + " bytes");
	}
	for (uint64_t at = 0; at < tiles.size; at += tile_size) {
		View t = tiles.sub(at, tile_size);
		DrlgTile tile;
		tile.exits = t.i32(0);
		tile.tile_set = t.i32(4);
		tile.scene = t.i32(8);
		tile.weight = t.i32(0xC);
		tile.tags = read_tags(view, t.pair(0x10), "tile");
		tile.custom_kind = t.i32(0x20);
		tile.size_x = t.i32(0x24);
		tile.size_y = t.i32(0x28);
		tile.anchor[0] = t.i32(0x2C);
		tile.anchor[1] = t.i32(0x30);
		View cells = view.pair_data(t.pair(0x34), "custom tile cells");
		if (cells.size % CELL_SIZE) {
			raise("custom tile cells of " + std::to_string(cells.size) + " bytes");
		}
		for (uint64_t c = 0; c < cells.size; c += CELL_SIZE) {
			CustomCell cell;
			cell.enabled = cells.i32(c);
			cell.tile_type = cells.i32(c + 4);
			cell.tile_set = cells.i32(c + 8);
			cell.scene = cells.i32(c + 0xC);
			cell.height = cells.i32(c + 0x10);
			for (int k = 0; k < 4; k++) {
				cell.exit_heights[k] = cells.i32(c + 0x14 + 4 * uint64_t(k));
			}
			tile.cells.push_back(cell);
		}
		tile.cluster_id = t.i32(cluster_at);
		out.tiles.push_back(tile);
	}
	int32_t count = g.i32(0x40);
	View commands = view.pair_data(g.pair(0x44), "commands");
	if (commands.size % COMMAND_SIZE || count < 0 || commands.size / COMMAND_SIZE != uint64_t(count)) {
		raise(std::to_string(count) + " commands in " + std::to_string(commands.size) + " bytes");
	}
	for (uint64_t at = 0; at < commands.size; at += COMMAND_SIZE) {
		View c = commands.sub(at, COMMAND_SIZE);
		DrlgCommand command;
		for (uint64_t k = 0; k < COMMAND_NAME && c.data[k]; k++) {
			command.name.push_back(char(c.data[k]));
		}
		command.kind = c.i32(COMMAND_NAME);
		command.tags = read_tags(view, c.pair(0x84), "command");
		out.commands.push_back(command);
	}
	View parents = view.pair_data(g.pair(0x58), "parent indices");
	if (parents.size % 4) {
		raise("parent indices of " + std::to_string(parents.size) + " bytes");
	}
	for (uint64_t at = 0; at < parents.size; at += 4) {
		out.parents.push_back(parents.i32(at));
	}
	out.tags = read_tags(view, g.pair(0x68), "generator");
	return out;
}

void read_server(const View &view, const Pair &pair, const std::string &build, WorldFile &world) {
	uint64_t size = build == "ps3" ? 112 : 144;
	if (pair.size != size) {
		raise("server block of " + std::to_string(pair.size) + " bytes");
	}
	View r = view.pair_data(pair, "server block");
	View generators = view.pair_data(r.pair(0), "generators");
	if (generators.size % GENERATOR_SIZE) {
		raise("generators of " + std::to_string(generators.size) + " bytes");
	}
	for (uint64_t at = 0; at < generators.size; at += GENERATOR_SIZE) {
		world.generators.push_back(read_generator(view, generators.sub(at, GENERATOR_SIZE), build));
		world.generator_count++;
	}
	View lists = view.pair_data(r.pair(0x10), "scene lists");
	if (lists.size % LIST_SIZE) {
		raise("scene lists of " + std::to_string(lists.size) + " bytes");
	}
	bool any_entries = false;
	for (uint64_t at = 0; at < lists.size; at += LIST_SIZE) {
		world.scene_lists.push_back(read_entries(view, lists.sub(at, LIST_SIZE), build));
		any_entries = any_entries || !world.scene_lists.back().empty();
	}
	if (world.generator_count && any_entries) {
		world.warnings.push_back("world has both scene lists and generator data");
	}
	r.i32(0x38);
	r.i32(0x40);
	view.pair_data(r.pair(0x50), "clusters");
	for (int k = 0; k < 4; k++) {
		r.i32(0x58 + 4 * uint64_t(k));
	}
	world.script = r.i32(build != "ps3" ? 0x74 : 0x68);
	world.seed = r.i32(build != "ps3" ? 0x78 : 0x6C);
}

template <typename F>
bool guarded(std::string *error, F body_fn) {
	try {
		body_fn();
		return true;
	} catch (const FormatError &e) {
		if (error) {
			*error = e.what();
		}
		return false;
	}
}

// d3sno transform.quat_multiply, in doubles and in the same order.
void quat_multiply(const double a[4], const double b[4], double out[4]) {
	double ax = a[0], ay = a[1], az = a[2], aw = a[3];
	double bx = b[0], by = b[1], bz = b[2], bw = b[3];
	double r[4] = {
		aw * bx + ax * bw + ay * bz - az * by,
		aw * by - ax * bz + ay * bw + az * bx,
		aw * bz + ax * by - ay * bx + az * bw,
		aw * bw - ax * bx - ay * by - az * bz,
	};
	for (int i = 0; i < 4; i++) {
		out[i] = r[i];
	}
}

// d3sno transform.rotate: q v q*.
void rotate(const double q[4], const double v[3], double out[3]) {
	double conjugate[4] = { -q[0], -q[1], -q[2], q[3] };
	double vq[4] = { v[0], v[1], v[2], 0.0 };
	double t[4], r[4];
	quat_multiply(q, vq, t);
	quat_multiply(t, conjugate, r);
	out[0] = r[0];
	out[1] = r[1];
	out[2] = r[2];
}

}  // namespace

float Marker::scale() const {
	for (const TagRecord &t : tags) {
		if (t.tag == SCALE_TAG) {
			return t.type == TAG_FLOAT ? t.as_float() : 1.0f;
		}
	}
	return 1.0f;
}

std::vector<SceneEntry> WorldFile::scene_entries() const {
	std::vector<SceneEntry> out;
	for (const auto &list : scene_lists) {
		out.insert(out.end(), list.begin(), list.end());
	}
	return out;
}

bool parse_scene_info(const uint8_t *data, size_t size, const std::string &build, SceneInfo &out, std::string *error) {
	out = SceneInfo();
	bool ok = guarded(error, [&] {
		check_header(data, size, build);
		View view{ data, size, build != "switch" };
		view.need(0, body(SCENE_FIXED), "scene fixed part");
		if (build == "switch") {
			out.has_xp_density = true;
			out.xp_density = view.f32(body(0x208));
			out.appearance = view.i32(body(0x20C));
			out.collision_mesh = view.i32(body(0x210));
		} else {  // ps3, and x360 (8 zero bytes at body 0x208, the handles at the ps3 positions)
			out.appearance = view.i32(body(0x210));
			out.collision_mesh = view.i32(body(0x214));
			if (build == "x360" && (view.u32(body(0x208)) || view.u32(body(0x20C)))) {
				out.warnings.push_back("x360 scene: body 0x208..0x20F is not zero");
			}
		}
		out.bounds = read_bounds(view, 0x10);
		out.marker_bounds = read_bounds(view, 0x28);
		out.exclusions = u32_list(view, 0xA0, "exclusions");
		out.inclusions = u32_list(view, 0xE0, "inclusions");
		out.marker_sets = u32_list(view, 0x120, "marker sets");
		out.look_hash = view.u32(body(0x160));
	});
	if (!ok) {
		out = SceneInfo();
	}
	return ok;
}

bool parse_marker_set(const uint8_t *data, size_t size, const std::string &build, MarkerSet &out, std::string *error) {
	out = MarkerSet();
	bool ok = guarded(error, [&] {
		check_header(data, size, build);
		View view{ data, size, build != "switch" };
		view.need(0, body(MARKER_SET_FIXED), "marker set fixed part");
		Pair pair = view.pair(body(0x0C));
		if (pair.size % MARKER_SIZE) {
			raise("markers of " + std::to_string(pair.size) + " bytes");
		}
		view.pair_data(pair, "markers");
		for (uint64_t i = 0; i < pair.size / MARKER_SIZE; i++) {
			out.markers.push_back(read_marker(view, pair.file_offset() + i * MARKER_SIZE));
		}
		View circles = view.pair_data(view.pair(body(0x50)), "no-spawn circles");
		if (circles.size % CIRCLE_SIZE) {
			raise("circles of " + std::to_string(circles.size) + " bytes");
		}
		for (uint64_t at = 0; at < circles.size; at += CIRCLE_SIZE) {
			out.circles.push_back({ circles.f32(at), circles.f32(at + 4), circles.f32(at + 8) });
		}
		int32_t special_count = view.i32(body(0xB0));
		Pair special_pair = view.pair(body(0xB4));
		if (special_count < 0 || special_pair.size != uint64_t(special_count) * 2) {
			raise("special index size " + std::to_string(special_pair.size));
		}
		View special = view.pair_data(special_pair, "special indices");
		out.bounds = read_bounds(view, 0x90);
		out.flags = view.u32(body(0xA8));
		out.label = view.i32(body(0xAC));
		for (int32_t i = 0; i < special_count; i++) {
			out.special_indices.push_back(special.u16(2 * uint64_t(i)));
		}
	});
	if (!ok) {
		out = MarkerSet();
	}
	return ok;
}

bool parse_world(const uint8_t *data, size_t size, const std::string &build, WorldFile &out, std::string *error) {
	out = WorldFile();
	bool ok = guarded(error, [&] {
		check_header(data, size, build);
		View view{ data, size, build != "switch" };
		bool ps3 = build == "ps3";
		view.need(0, body(ps3 ? 0x100 : 0xC0), "world fixed part");
		Pair pair = view.pair(body(0x10), "server block pair");
		if (pair.size) {
			out.has_server = true;
			read_server(view, pair, build, out);
		}
		out.skybox_word = view.i32(body(ps3 ? 0xD4 : 0x84));
		out.is_generated = view.u32(body(0x0C));
		out.marker_sets = u32_list(view, 0x20, "world marker sets");
		out.music = view.i32(body(ps3 ? 0xD8 : 0x88));
		out.ambient = view.i32(body(ps3 ? 0xDC : 0x98));
		out.reverb = view.i32(body(ps3 ? 0xE0 : 0x9C));
		out.weather = view.i32(body(ps3 ? 0xE4 : 0xA0));
	});
	if (!ok) {
		out = WorldFile();
	}
	return ok;
}

WorldLayout lay_out_world(const WorldFile &world, const std::map<uint32_t, SceneInfo> &scenes,
		const std::map<uint32_t, MarkerSet> &sets) {
	WorldLayout layout;
	auto place = [&](PlacedMarker &&placed) {
		if (placed.marker.type == MARKER_SUB_SCENE) {
			layout.sub_scene_slots++;
		}
		layout.markers.push_back(std::move(placed));
	};
	for (const SceneEntry &entry : world.scene_entries()) {
		auto scene = scenes.find(entry.handle);
		if (scene == scenes.end()) {
			layout.missing_scenes.push_back(entry.handle);
			continue;
		}
		double q[4] = { entry.rotation[0], entry.rotation[1], entry.rotation[2], entry.rotation[3] };
		for (uint32_t set_handle : scene->second.marker_sets) {
			auto set = sets.find(set_handle);
			if (set == sets.end()) {
				layout.missing_marker_sets.push_back(set_handle);
				continue;
			}
			for (const Marker &marker : set->second.markers) {
				double v[3] = { marker.position[0], marker.position[1], marker.position[2] };
				double moved[3];
				rotate(q, v, moved);
				PlacedMarker p;
				p.marker = marker;
				p.marker_set = set_handle;
				p.in_scene = true;
				p.scene = entry;
				for (int i = 0; i < 3; i++) {
					p.position[i] = double(entry.position[i]) + moved[i];
				}
				double mq[4] = { marker.rotation[0], marker.rotation[1], marker.rotation[2], marker.rotation[3] };
				quat_multiply(q, mq, p.rotation);
				p.conditional = !set->second.always_active();
				p.label = set->second.label;
				place(std::move(p));
			}
		}
	}
	for (uint32_t set_handle : world.marker_sets) {
		auto set = sets.find(set_handle);
		if (set == sets.end()) {
			layout.missing_marker_sets.push_back(set_handle);
			continue;
		}
		for (const Marker &marker : set->second.markers) {
			PlacedMarker p;
			p.marker = marker;
			p.marker_set = set_handle;
			for (int i = 0; i < 3; i++) {
				p.position[i] = double(marker.position[i]) - 0.0;
			}
			for (int i = 0; i < 4; i++) {
				p.rotation[i] = marker.rotation[i];
			}
			place(std::move(p));
		}
	}
	return layout;
}

}  // namespace d3
