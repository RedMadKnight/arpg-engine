#include "collision.h"
#include "view.h"

#include <set>

namespace d3 {

namespace {

using namespace bin;

const uint32_t SIGNATURE = 0xDEADBEEF;
const uint32_t LEAF = 3;
const uint64_t VERTEX_SIZE = 16;

// Field positions in a mesh record, and record sizes, from d3sno's _FIELDS (x360 as Switch).
struct Layout {
	uint64_t mesh_size, node_size, triangle_size;
	uint64_t centre, half, scale, nodes, vertices, triangles, entries, height;
	uint64_t vertex_pair, triangle_pair, node_pair, flags, material;
};
const Layout SWITCH_X360 = { 112, 16, 28, 0x18, 0x24, 0x30, 0x3C, 0x40, 0x44, 0, 0x48, 0x50, 0x58, 0x60, 0x68, 0x6C };
const Layout PS3 = { 136, 8, 16, 0x20, 0x2C, 0x38, 0x44, 0x48, 0x4C, 0x54, 0x5C, 0x60, 0x68, 0x78, 0x80, 0x84 };

struct Node {
	uint32_t data;
	uint16_t a;  // ps3: the leaf's triangle count
};

View sized(const View &file, const View &record, uint64_t at, uint64_t size, const char *what) {
	Pair p = record.pair(at, what);
	if (p.size != size) {
		raise(std::string(what) + ": pair size " + std::to_string(p.size) + ", expected " + std::to_string(size));
	}
	return file.pair_data(p, what);
}

// d3sno _walk_tree: every leaf slot's triangle index, in leaf order.
std::vector<int64_t> walk_tree(const std::vector<Node> &nodes, bool ps3) {
	const int shift = ps3 ? 2 : 6;
	std::vector<int64_t> leaves;
	std::vector<bool> seen(nodes.size(), false);
	std::vector<uint64_t> pending;
	if (!nodes.empty()) {
		pending.push_back(0);
	}
	while (!pending.empty()) {
		uint64_t index = pending.back();
		pending.pop_back();
		if (index >= nodes.size()) {
			raise("tree node " + std::to_string(index) + " of " + std::to_string(nodes.size()));
		}
		if (seen[index]) {
			raise("tree node " + std::to_string(index) + " is reached twice");
		}
		seen[index] = true;
		const Node &n = nodes[index];
		if ((n.data & 3) == LEAF) {
			int64_t first = n.data >> shift;
			int64_t count = ps3 ? n.a : (n.data >> 2) & 15;
			for (int64_t k = 0; k < count; k++) {
				leaves.push_back(first + k);
			}
		} else {
			uint64_t right = n.data >> shift;
			if (right < 2) {
				raise("tree node " + std::to_string(index) + " has right child offset " + std::to_string(right));
			}
			pending.push_back(index + right);
			pending.push_back(index + 1);
		}
	}
	return leaves;
}

CollisionMesh read_mesh(const View &file, const View &r, bool ps3, std::vector<std::string> &warnings, size_t number) {
	const Layout &f = ps3 ? PS3 : SWITCH_X360;
	CollisionMesh m;
	int32_t node_count = r.i32(f.nodes);
	int32_t vertex_count = r.i32(f.vertices);
	int32_t triangle_count = r.i32(f.triangles);
	int32_t entries = ps3 ? r.i32(f.entries) : triangle_count;
	if (node_count < 0 || vertex_count < 0 || triangle_count < 0 || entries < 0) {
		raise("negative count in a collision mesh");
	}
	if (entries < triangle_count) {
		raise(std::to_string(entries) + " table entries for " + std::to_string(triangle_count) + " triangles");
	}
	for (int k = 0; k < 3; k++) {
		m.centre[k] = r.f32(f.centre + 4 * k);
	}
	View vertices = sized(file, r, f.vertex_pair, uint64_t(vertex_count) * VERTEX_SIZE, "vertices");
	m.rows.reserve(size_t(vertex_count) * 4);
	for (uint64_t i = 0; i + 4 <= vertices.size; i += 4) {
		m.rows.push_back(vertices.f32(i));
	}
	View table_raw = sized(file, r, f.triangle_pair, uint64_t(entries) * f.triangle_size, "triangles");
	std::vector<CollisionTriangle> table;
	for (uint64_t i = 0; i + f.triangle_size <= table_raw.size; i += f.triangle_size) {
		CollisionTriangle t;
		if (!ps3) {
			for (int k = 0; k < 3; k++) {
				t.vertices[k] = table_raw.i32(i + 4 * k);
				t.neighbours[k] = table_raw.i32(i + 12 + 4 * k);
			}
			t.material = table_raw.u16(i + 24);
			t.flags = table_raw.u16(i + 26);
		} else {
			for (int k = 0; k < 3; k++) {
				t.vertices[k] = table_raw.u16(i + 2 * k);
				uint16_t n = table_raw.u16(i + 6 + 2 * k);
				t.neighbours[k] = n == 0xFFFF ? -1 : n;
			}
			t.material = table_raw.u16(i + 12);
			t.flags = table_raw.u16(i + 14);
		}
		table.push_back(t);
	}
	View nodes_raw = sized(file, r, f.node_pair, uint64_t(node_count) * f.node_size, "nodes");
	std::vector<Node> nodes;
	for (uint64_t i = 0; i + f.node_size <= nodes_raw.size; i += f.node_size) {
		if (!ps3) {
			nodes.push_back({ nodes_raw.u32(i + 12), 0 });
		} else {
			nodes.push_back({ nodes_raw.u32(i), nodes_raw.u16(i + 4) });
		}
	}
	std::vector<int64_t> leaves = walk_tree(nodes, ps3);
	std::set<int64_t> distinct;
	for (int64_t index : leaves) {
		if (index >= entries) {
			raise("leaf triangle past " + std::to_string(entries) + " table entries");
		}
		distinct.insert(index);
	}
	if (distinct.size() != leaves.size()) {
		warnings.push_back("mesh " + std::to_string(number) + ": a triangle lies in more than one leaf");
	}
	if (distinct.size() != size_t(triangle_count)) {
		warnings.push_back("mesh " + std::to_string(number) + ": leaves hold " + std::to_string(distinct.size()) +
				" of " + std::to_string(triangle_count) + " triangles");
	}
	if (!ps3) {
		m.triangles = table;
	} else {
		std::set<int64_t> placed;
		for (int64_t index : leaves) {
			if (placed.insert(index).second) {
				m.triangles.push_back(table[size_t(index)]);
			}
		}
	}
	for (const CollisionTriangle &t : m.triangles) {
		for (int k = 0; k < 3; k++) {
			if (t.vertices[k] < 0 || t.vertices[k] >= vertex_count) {
				raise("triangle vertex " + std::to_string(t.vertices[k]) + " of " + std::to_string(vertex_count));
			}
		}
	}
	for (int k = 0; k < 3; k++) {
		m.half_extent[k] = r.f32(f.half + 4 * k);
		m.box_scale[k] = r.f32(f.scale + 4 * k);
	}
	m.tree_height = r.i32(f.height);
	m.triangle_count = triangle_count;
	m.flags = r.u32(f.flags);
	m.material = r.u32(f.material);
	m.node_count = nodes.size();
	m.table_count = table.size();
	return m;
}

}  // namespace

bool parse_collision(const uint8_t *data, size_t size, const std::string &build, CollisionFile &out, std::string *error) {
	out = CollisionFile();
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
		const bool ps3 = build == "ps3";
		const Layout &l = ps3 ? PS3 : SWITCH_X360;
		int32_t count = v.i32(0x20, "mesh count");
		Pair p = v.pair(0x24, "meshes pair");
		if (count < 0 || uint64_t(p.size) != uint64_t(count) * l.mesh_size) {
			raise("meshes of " + std::to_string(p.size) + " bytes for " + std::to_string(count));
		}
		View raw = v.pair_data(p, "meshes");
		for (int32_t i = 0; i < count; i++) {
			out.meshes.push_back(read_mesh(v, raw.sub(uint64_t(i) * l.mesh_size, l.mesh_size), ps3, out.warnings, size_t(i)));
		}
		out.flags = v.u32(0x1C);
		return true;
	} catch (const FormatError &e) {
		if (error) {
			*error = e.what();
		}
		out = CollisionFile();
		return false;
	}
}

}  // namespace d3
