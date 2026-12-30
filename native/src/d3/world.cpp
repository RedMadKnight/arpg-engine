#include "world.h"
#include "tags.h"
#include "view.h"

#include <algorithm>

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
		if (build != "ps3") {
			s.music = e.i32(0x24 + 0x34);
			s.ambient = e.i32(0x24 + 0x38);
			s.reverb = e.i32(0x24 + 0x3C);
			for (uint64_t k = 0; k < 3; k++) {
				s.previous[k] = e.i32(0x40 + 4 * k);
				s.next[k] = e.i32(0x4C + 4 * k);
			}
		}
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

const uint64_t CLUSTER_SIZE = 0xB8;
const uint64_t SUB_GROUP_SIZE = 32;
const uint64_t SUB_ENTRY_SIZE = 32;
const uint64_t SUB_LABEL_SIZE = 8;

SubSceneGroup read_sub_group(const View &view, const View &g) {
	SubSceneGroup out;
	out.condition = g.i32(0);
	out.count = g.i32(4);
	int32_t n = g.i32(8);
	View entries = view.pair_data(g.pair(0x18), "sub-scene entries");
	if (n < 0 || entries.size != uint64_t(n) * SUB_ENTRY_SIZE) {
		raise("sub-scene entries of " + std::to_string(entries.size) + " bytes for " + std::to_string(n));
	}
	for (uint64_t at = 0; at < entries.size; at += SUB_ENTRY_SIZE) {
		View e = entries.sub(at, SUB_ENTRY_SIZE);
		SubSceneEntry entry;
		entry.scene = e.i32(0);
		entry.weight = e.i32(4);
		int32_t labels = e.i32(8);
		View l = view.pair_data(e.pair(0x18), "sub-scene labels");
		if (labels < 0 || l.size != uint64_t(labels) * SUB_LABEL_SIZE) {
			raise("sub-scene labels of " + std::to_string(l.size) + " bytes for " + std::to_string(labels));
		}
		for (uint64_t k = 0; k < l.size; k += SUB_LABEL_SIZE) {
			entry.labels.push_back({ l.i32(k), l.i32(k + 4) });
		}
		out.entries.push_back(entry);
	}
	return out;
}

std::vector<SceneCluster> read_clusters(const View &view, const View &raw, int32_t count) {
	std::vector<SceneCluster> out;
	if (count < 0 || raw.size != uint64_t(count) * CLUSTER_SIZE) {
		raise("clusters of " + std::to_string(raw.size) + " bytes for " + std::to_string(count));
	}
	for (uint64_t at = 0; at < raw.size; at += CLUSTER_SIZE) {
		View c = raw.sub(at, CLUSTER_SIZE);
		SceneCluster cluster;
		for (uint64_t k = 0; k < 128 && c.data[k]; k++) {
			cluster.name.push_back(char(c.data[k]));
		}
		cluster.id = c.i32(0x80);
		int32_t groups = c.i32(0x84);
		View g = view.pair_data(c.pair(0x90), "sub-scene groups");
		if (groups < 0 || g.size != uint64_t(groups) * SUB_GROUP_SIZE) {
			raise("sub-scene groups of " + std::to_string(g.size) + " bytes for " + std::to_string(groups));
		}
		for (uint64_t k = 0; k < g.size; k += SUB_GROUP_SIZE) {
			cluster.groups.push_back(read_sub_group(view, g.sub(k, SUB_GROUP_SIZE)));
		}
		cluster.default_group = read_sub_group(view, c.sub(0x98, SUB_GROUP_SIZE));
		out.push_back(cluster);
	}
	return out;
}

const uint64_t LABEL_RULE_SIZE = 176, LABEL_ENTRY_SIZE = 20;

std::vector<LabelRule> read_label_rules(const View &view, const View &raw, int32_t count) {
	std::vector<LabelRule> out;
	if (count < 0 || raw.size != uint64_t(count) * LABEL_RULE_SIZE) {
		raise("label rules of " + std::to_string(raw.size) + " bytes for " + std::to_string(count));
	}
	for (uint64_t at = 0; at < raw.size; at += LABEL_RULE_SIZE) {
		View r = raw.sub(at, LABEL_RULE_SIZE);
		LabelRule rule;
		for (uint64_t k = 0; k < 128 && r.data[k]; k++) {
			rule.name.push_back(char(r.data[k]));
		}
		rule.condition = r.i32(0x80);
		rule.condition_flags = r.i32(0x84);
		for (uint64_t k = 0; k < 4; k++) {
			rule.params[k] = r.i32(0x88 + 4 * k);
		}
		rule.choose = r.i32(0x98);
		int32_t entries = r.i32(0x9C);
		View e = view.pair_data(r.pair(0xA8), "label entries");
		if (entries < 0 || e.size != uint64_t(entries) * LABEL_ENTRY_SIZE) {
			raise("label entries of " + std::to_string(e.size) + " bytes for " + std::to_string(entries));
		}
		for (uint64_t k = 0; k < e.size; k += LABEL_ENTRY_SIZE) {
			rule.entries.push_back({ e.i32(k), e.i32(k + 4), e.f32(k + 8), e.i32(k + 12), e.i32(k + 16) });
		}
		out.push_back(rule);
	}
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
	try {
		world.label_rules = read_label_rules(view, view.pair_data(r.pair(0x30), "label rules"), r.i32(0x20));
		world.label_rules_read = true;
	} catch (const FormatError &e) {
		world.label_rules.clear();
		world.warnings.push_back(std::string("label rules not read: ") + e.what());
	}
	if (build != "ps3") {
		View w = view.pair_data(r.pair(0x88), "weathers");
		for (uint64_t at = 0; at + 4 <= w.size; at += 4) {
			world.weathers.push_back(w.i32(at));
		}
	}
	r.i32(0x38);
	int32_t cluster_count = r.i32(0x40);
	View clusters = view.pair_data(r.pair(0x50), "clusters");
	try {  // D3_opis 72: records of 0xB8 bytes; one that does not fit leaves none and a warning
		world.clusters = read_clusters(view, clusters, cluster_count);
	} catch (const FormatError &e) {
		world.clusters.clear();
		world.warnings.push_back(std::string("scene clusters not read: ") + e.what());
	}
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
		out.flags = view.u32(body(0x0C));
		for (int k = 0; k < 4; k++) {
			out.dist_nodes[k] = view.i32(body(0x70 + 4 * k));
		}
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
		if (!ps3) {
			out.sky_colour = view.u32(body(0x60));
			out.irradiance = view.i32(body(0xA4));
			out.irradiance_dead = view.i32(body(0xA8));
			out.intro_music = view.i32(body(0x8C));
			out.intro_cooldown[0] = view.f32(body(0x90));
			out.intro_cooldown[1] = view.f32(body(0x94));
		}
		if (!ps3) {  // (the Environment starts 0x40 before its weather; ps3's layout differs: not read)
			out.far_plane_cap = view.f32(body(0xAC));
		}
	});
	if (!ok) {
		out = WorldFile();
	}
	return ok;
}

namespace {

// D3_opis 72, SC7: xorshift32, state seed ^ ((cluster id + 1) * 0x9E3779B9), 0 -> 0x9E3779B9 (d3sno's own)
struct FillRandom {
	uint32_t x;
	FillRandom(uint32_t seed, int32_t cluster) {
		x = seed ^ (uint32_t(cluster + 1) * 0x9E3779B9u);
		if (x == 0) {
			x = 0x9E3779B9u;
		}
	}
	uint32_t next() {
		x ^= x << 13;
		x ^= x >> 17;
		x ^= x << 5;
		return x;
	}
	// an index into `weights` by weight (negative as 0); all 0: next() mod n
	size_t pick(const std::vector<int32_t> &weights) {
		uint64_t total = 0;
		for (int32_t w : weights) {
			total += uint64_t(w > 0 ? w : 0);
		}
		if (total == 0) {
			return size_t(next() % uint32_t(weights.size()));
		}
		uint64_t r = next() % total;
		for (size_t i = 0; i < weights.size(); i++) {
			uint64_t w = uint64_t(weights[i] > 0 ? weights[i] : 0);
			if (r < w) {
				return i;
			}
			r -= w;
		}
		return weights.size() - 1;
	}
};

}  // namespace

std::vector<SubSceneFill> fill_sub_scenes(const WorldFile &world, const WorldLayout &layout, uint32_t seed,
		const std::vector<int32_t> &conditions, const std::vector<std::pair<int32_t, int32_t>> &needed) {
	std::vector<SubSceneFill> out;
	std::vector<bool> met(needed.size(), false);  // (ours: each need is met once in the world)
	std::map<int32_t, std::vector<const PlacedMarker *>> slots;  // by cluster id, in layout order
	for (const PlacedMarker &p : layout.markers) {
		if (p.marker.type == MARKER_SUB_SCENE && p.in_scene && p.scene.cluster_id >= 0) {
			slots[p.scene.cluster_id].push_back(&p);
		}
	}
	for (const auto &by_cluster : slots) {  // increasing id
		const SceneCluster *cluster = nullptr;
		for (const SceneCluster &c : world.clusters) {
			if (c.id == by_cluster.first) {
				cluster = &c;
			}
		}
		if (cluster == nullptr) {
			continue;
		}
		const std::vector<const PlacedMarker *> &mine = by_cluster.second;
		FillRandom rng(seed, cluster->id);
		std::vector<std::pair<const SubSceneEntry *, int>> picks;  // the entry, the need it meets (-1: none)
		size_t forced = 0;  // those come first, so that too few slots never drop them
		for (const SubSceneGroup &g : cluster->groups) {
			bool holds = g.condition == -1;
			for (int32_t c : conditions) {
				holds = holds || c == g.condition;
			}
			if (!holds || g.entries.empty()) {
				continue;
			}
			std::vector<bool> used(g.entries.size(), false);
			for (int32_t k = 0; k < g.count; k++) {
				int need = -1;
				for (size_t i = 0; i < g.entries.size() && need < 0; i++) {
					for (size_t n = 0; n < needed.size() && need < 0; n++) {
						bool fits = !used[i] && !met[n] && g.entries[i].scene == needed[n].first && needed[n].second == -1;
						for (const SubSceneLabel &l : g.entries[i].labels) {
							fits = fits || (!used[i] && !met[n] && g.entries[i].scene == needed[n].first
									&& l.label == needed[n].second);
						}
						if (fits) {
							need = int(n);
							met[n] = true;
							used[i] = true;
							picks.insert(picks.begin() + long(forced++), { &g.entries[i], need });
						}
					}
				}
				if (need >= 0) {
					continue;
				}
				std::vector<int32_t> weights;
				std::vector<size_t> index;
				for (size_t i = 0; i < g.entries.size(); i++) {
					if (!used[i]) {
						weights.push_back(g.entries[i].weight);
						index.push_back(i);
					}
				}
				if (weights.empty()) {  // every entry taken: the group starts over
					std::fill(used.begin(), used.end(), false);
					k--;
					continue;
				}
				size_t i = index[rng.pick(weights)];
				used[i] = true;
				picks.push_back({ &g.entries[i], -1 });
			}
		}
		if (picks.size() > mine.size()) {
			picks.resize(mine.size());
		}
		const SubSceneGroup &fallback = cluster->default_group;
		while (picks.size() < mine.size()) {
			if (fallback.entries.empty()) {
				break;
			}
			std::vector<int32_t> weights;
			for (const SubSceneEntry &e : fallback.entries) {
				weights.push_back(e.weight);
			}
			picks.push_back({ &fallback.entries[rng.pick(weights)], -1 });
		}
		std::vector<const PlacedMarker *> order(mine);  // Fisher-Yates: the picks onto the slots
		std::vector<std::pair<const SubSceneEntry *, int>> handed(picks);
		for (size_t i = handed.size(); i > 1; i--) {
			size_t j = size_t(rng.next() % uint32_t(i));
			std::swap(handed[i - 1], handed[j]);
		}
		for (size_t s = 0; s < order.size() && s < handed.size(); s++) {
			const PlacedMarker &slot = *order[s];
			const SubSceneEntry &e = *handed[s].first;
			const int need = handed[s].second;
			SubSceneFill fill;
			fill.parent = slot.entry;
			fill.entry.group = SCENE_GROUP;
			fill.entry.handle = uint32_t(e.scene);
			for (int i = 0; i < 3; i++) {
				fill.entry.position[i] = float(slot.position[i]);
			}
			for (int i = 0; i < 4; i++) {
				fill.entry.rotation[i] = float(slot.rotation[i]);
			}
			for (int i = 0; i < 4; i++) {
				fill.entry.level_areas[i] = slot.scene.level_areas[i];
			}
			fill.entry.cluster_id = -1;
			if (need >= 0 && needed[size_t(need)].second != -1) {
				fill.label = needed[size_t(need)].second;
			} else if (!e.labels.empty()) {
				std::vector<int32_t> weights;
				for (const SubSceneLabel &l : e.labels) {
					weights.push_back(l.weight);
				}
				fill.label = e.labels[rng.pick(weights)].label;
			}
			out.push_back(fill);
		}
	}
	return out;
}

namespace {

// The game's generator (state * 1791398085 + carry), as described; its seed's use is ours.
struct GameRandom {
	uint32_t state, carry = 666;
	explicit GameRandom(uint32_t seed) : state(seed) {}
	uint32_t next() {
		uint64_t v = uint64_t(state) * 1791398085ull + carry;
		state = uint32_t(v);
		carry = uint32_t(v >> 32);
		return state;
	}
};

const float LABEL_WEIGHT_LEAST = 0.000001f;

struct LabelRun {
	const std::vector<std::vector<int32_t>> &potential;
	const std::vector<std::pair<double, double>> &places;
	GameRandom &rng;
	SceneLabels on;
	std::vector<size_t> chosen;  // the scenes the rule at hand chose

	bool put(const LabelEntry &e) {  // false: not (fully) done
		if (e.label == -1) {
			return true;
		}
		if (!(e.weight > LABEL_WEIGHT_LEAST)) {
			return false;
		}
		std::vector<size_t> candidates;
		for (size_t i = 0; i < potential.size(); i++) {
			if (std::find(potential[i].begin(), potential[i].end(), e.label) == potential[i].end()) {
				continue;
			}
			if ((e.flags & 8) && std::find(chosen.begin(), chosen.end(), i) != chosen.end()) {
				continue;
			}
			candidates.push_back(i);
		}
		if (candidates.empty()) {
			return false;
		}
		if (e.flags & 1) {
			for (size_t i : candidates) {
				on[i].insert(e.label);
			}
			return true;
		}
		uint32_t span = e.count_max > e.count_min ? uint32_t(e.count_max - e.count_min) : 0;
		int64_t n = int64_t(e.count_min) + int64_t(rng.next() % (uint64_t(span) + 1));
		for (int64_t k = 0; k < n; k++) {
			if (candidates.empty()) {
				return false;
			}
			size_t pick = 0;
			if (e.flags & 2) {  // the farthest from the nearest scene chosen before; the first with none
				double best = -1.0;
				for (size_t c = 0; c < candidates.size() && !chosen.empty(); c++) {
					double near = -1.0;
					for (size_t other : chosen) {
						double dx = places[candidates[c]].first - places[other].first;
						double dy = places[candidates[c]].second - places[other].second;
						double d = dx * dx + dy * dy;
						near = near < 0.0 || d < near ? d : near;
					}
					if (near > best) {
						best = near;
						pick = c;
					}
				}
			} else {
				pick = size_t(rng.next() % uint32_t(candidates.size()));
			}
			size_t scene = candidates[pick];
			candidates.erase(candidates.begin() + ptrdiff_t(pick));
			if (on[scene].insert(e.label).second) {
				chosen.push_back(scene);
			}
		}
		return true;
	}

	bool apply(const LabelEntry &e) {
		return put(e) || !(e.flags & 4);
	}

	bool holds(const LabelRule &r, const LabelGame &game) const {
		bool yes = false;
		if (r.condition == 0) {
			yes = true;
		} else if (r.condition == 2) {  // params: the label, and 0 this world or 1 the whole game
			if (r.params[1] == 0 || r.params[1] == 1) {
				for (const std::set<int32_t> &labels : on) {
					yes = yes || labels.count(r.params[0]) > 0;
				}
				yes = yes || (r.params[1] == 1 && game.elsewhere.count(r.params[0]) > 0);
			}
		} else if (r.condition == 3) {
			yes = game.open_world;
		}
		return (r.condition_flags & 1) ? !yes : yes;
	}

	bool run(const LabelRule &r, const LabelGame &game) {
		if (r.entries.empty() || r.choose == 0 || !holds(r, game)) {
			return true;
		}
		chosen.clear();
		if (r.choose < 0 || size_t(r.choose) >= r.entries.size()) {
			for (const LabelEntry &e : r.entries) {
				if (!apply(e)) {
					return false;
				}
			}
			return true;
		}
		std::vector<const LabelEntry *> left;
		int32_t picks = r.choose;
		for (const LabelEntry &e : r.entries) {
			if (game.open_world && e.weight > 0.0f && game.required.count(e.label) > 0) {
				apply(e);  // a bounty's: taken outright, one choice used up
				picks--;
			} else {
				left.push_back(&e);
			}
		}
		for (; picks > 0; picks--) {
			double total = 0.0;
			for (const LabelEntry *e : left) {
				total += e->weight;
			}
			if (left.empty() || !(total > 0.0)) {
				return false;
			}
			double at = total * (double(rng.next()) / 4294967296.0), sum = 0.0;
			size_t pick = left.size() - 1;
			for (size_t i = 0; i < left.size(); i++) {
				sum += left[i]->weight;
				if (at <= sum) {
					pick = i;
					break;
				}
			}
			const LabelEntry *e = left[pick];
			left.erase(left.begin() + ptrdiff_t(pick));
			if (!apply(*e)) {
				return false;
			}
		}
		return true;
	}
};

}  // namespace

SceneLabels run_label_rules(const std::vector<LabelRule> &rules, const std::vector<std::vector<int32_t>> &potential,
		const std::vector<std::pair<double, double>> &places, const LabelGame &game, bool &failed) {
	GameRandom rng(game.seed);
	SceneLabels on(potential.size());
	failed = false;
	for (int attempt = 0; attempt < std::max(game.attempts, 1); attempt++) {
		LabelRun run{ potential, places, rng, SceneLabels(potential.size()), {} };
		failed = false;
		for (const LabelRule &r : rules) {
			if (!run.run(r, game)) {
				failed = true;
				break;
			}
		}
		on = run.on;
		if (!failed) {
			break;
		}
	}
	return on;
}

WorldLayout lay_out_world(const WorldFile &world, const std::map<uint32_t, SceneInfo> &scenes,
		const std::map<uint32_t, MarkerSet> &sets, const SceneLabels *labels) {
	WorldLayout layout;
	auto place = [&](PlacedMarker &&placed) {
		if (placed.marker.type == MARKER_SUB_SCENE) {
			layout.sub_scene_slots++;
		}
		layout.markers.push_back(std::move(placed));
	};
	size_t index = 0;
	for (const SceneEntry &entry : world.scene_entries()) {
		const size_t at = index++;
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
			if (labels != nullptr && !set->second.always_active()
					&& (at >= labels->size() || (*labels)[at].count(set->second.label) == 0)) {
				continue;  // nothing switched it on in this scene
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
				p.entry = at;
				for (int i = 0; i < 3; i++) {
					p.position[i] = double(entry.position[i]) + moved[i];
				}
				double mq[4] = { marker.rotation[0], marker.rotation[1], marker.rotation[2], marker.rotation[3] };
				quat_multiply(q, mq, p.rotation);
				p.conditional = labels == nullptr && !set->second.always_active();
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
