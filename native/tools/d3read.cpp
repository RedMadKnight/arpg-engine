// d3read: the native reader without Godot, for checking it against other readers on a whole game
// folder. Prints only names and SHA-256 hashes, never game content.
//
//   d3read GAME_DIR NAMES_FILE|* OUT_FILE        hash of each file's bytes
//   d3read GAME_DIR tex:PATTERN OUT_FILE          hash of level 0 of each texture, decoded to RGBA
//   d3read GAME_DIR app:PATTERN OUT_FILE          hash of each appearance's canonical model dump
//   d3read GAME_DIR ani:PATTERN OUT_FILE          hash of each animation's canonical curve dump (on ps3
//                                                 and x360 with Anim\<stem>\0000.can when present)
//                                                 (D3READ_DUMP=DIR writes the dumps; formats at app_dump
//                                                 and ani_dump below)
//   d3read GAME_DIR scn:PATTERN OUT_FILE          hash of each scene's canonical dump (scn_dump)
//   d3read GAME_DIR mrk:PATTERN OUT_FILE          hash of each marker set's canonical dump (mrk_dump)
//   d3read GAME_DIR wrl:PATTERN OUT_FILE          hash of each world's canonical dump with its layout
//                                                 (wrl_dump; scenes and marker sets found by the index)
//   d3read GAME_DIR lit:PATTERN OUT_FILE          hash of each light's canonical dump (lit_dump)
//   d3read GAME_DIR nav:PATTERN OUT_FILE          hash of each scene's navigation dump (nav_dump; on ps3
//                                                 and x360 with Scene\<stem>\0000.nav when present)
//   d3read GAME_DIR phm:PATTERN OUT_FILE          hash of each collision file's dump (phm_dump)
//   d3read GAME_DIR acr:PATTERN OUT_FILE          hash of each actor's "A type appearance anim-set" line
//   d3read GAME_DIR toc OUT_FILE                  the CoreTOC index: "N group handle name" per name,
//                                                 "H group handle lowered-name" per name lookup
#include "d3/animation.h"
#include "d3/appearance.h"
#include "d3/collision.h"
#include "d3/game_folder.h"
#include "d3/light.h"
#include "d3/navigation.h"
#include "d3/texture.h"
#include "d3/world.h"

#include <chrono>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <iostream>
#include <map>
#include <string>
#include <vector>

namespace {

// SHA-256 (FIPS 180-4).
struct Sha256 {
	uint32_t h[8] = { 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19 };
	static uint32_t rotr(uint32_t x, int n) { return (x >> n) | (x << (32 - n)); }

	void block(const uint8_t *p) {
		static const uint32_t k[64] = {
			0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
			0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
			0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
			0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
			0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
			0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
			0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
			0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2
		};
		uint32_t w[64];
		for (int i = 0; i < 16; i++) {
			w[i] = uint32_t(p[4 * i]) << 24 | uint32_t(p[4 * i + 1]) << 16 | uint32_t(p[4 * i + 2]) << 8 | p[4 * i + 3];
		}
		for (int i = 16; i < 64; i++) {
			uint32_t s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >> 3);
			uint32_t s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >> 10);
			w[i] = w[i - 16] + s0 + w[i - 7] + s1;
		}
		uint32_t a = h[0], b = h[1], c = h[2], d = h[3], e = h[4], f = h[5], g = h[6], hh = h[7];
		for (int i = 0; i < 64; i++) {
			uint32_t t1 = hh + (rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25)) + ((e & f) ^ (~e & g)) + k[i] + w[i];
			uint32_t t2 = (rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22)) + ((a & b) ^ (a & c) ^ (b & c));
			hh = g;
			g = f;
			f = e;
			e = d + t1;
			d = c;
			c = b;
			b = a;
			a = t1 + t2;
		}
		h[0] += a;
		h[1] += b;
		h[2] += c;
		h[3] += d;
		h[4] += e;
		h[5] += f;
		h[6] += g;
		h[7] += hh;
	}

	std::string of(const std::vector<uint8_t> &data) {
		size_t n = data.size(), i = 0;
		for (; i + 64 <= n; i += 64) {
			block(data.data() + i);
		}
		uint8_t tail[128] = {};
		size_t rest = n - i;
		for (size_t j = 0; j < rest; j++) {
			tail[j] = data[i + j];
		}
		tail[rest] = 0x80;
		size_t total = rest + 9 <= 64 ? 64 : 128;
		uint64_t bits = uint64_t(n) * 8;
		for (int j = 0; j < 8; j++) {
			tail[total - 1 - j] = uint8_t(bits >> (8 * j));
		}
		block(tail);
		if (total == 128) {
			block(tail + 64);
		}
		static const char *hex = "0123456789abcdef";
		std::string out;
		for (uint32_t v : h) {
			for (int j = 28; j >= 0; j -= 4) {
				out.push_back(hex[(v >> j) & 15]);
			}
		}
		return out;
	}
};


void put_u16(std::vector<uint8_t> &out, uint16_t v) {
	out.push_back(uint8_t(v));
	out.push_back(uint8_t(v >> 8));
}

void put_f32(std::vector<uint8_t> &out, float f) {
	uint32_t v;
	std::memcpy(&v, &f, 4);
	for (int k = 0; k < 4; k++) {
		out.push_back(uint8_t(v >> (8 * k)));
	}
}

std::string hex_f32(const float *v, int n) {
	std::string out;
	char buf[16];
	for (int i = 0; i < n; i++) {
		uint32_t bits;
		std::memcpy(&bits, &v[i], 4);
		std::snprintf(buf, sizeof buf, " %08x", bits);
		out += buf;
	}
	return out;
}

std::string hex_transform(const d3::Transform &t) {
	return hex_f32(t.q, 4) + hex_f32(t.t, 3) + hex_f32(&t.s, 1);
}

const char *kind_name(d3::DrawKind k) {
	return k == d3::DrawKind::Fat ? "fat" : k == d3::DrawKind::Ps3 ? "ps3" : "packed";
}

std::string draw_line(const char *tag, const d3::Draw &d) {
	std::vector<uint8_t> b;
	for (float f : d.positions) put_f32(b, f);
	for (float f : d.normals) put_f32(b, f);
	for (float f : d.uv1) put_f32(b, f);
	for (uint16_t v : d.uv2_raw) put_u16(b, v);
	b.insert(b.end(), d.colours_1.begin(), d.colours_1.end());
	b.insert(b.end(), d.colours_2.begin(), d.colours_2.end());
	for (uint16_t v : d.indices) put_u16(b, v);
	for (uint16_t v : d.joints) put_u16(b, v);
	b.insert(b.end(), d.weights.begin(), d.weights.end());
	char head[96];
	std::snprintf(head, sizeof head, "%s %s %d %zu %zu ", tag, kind_name(d.kind), d.skinned ? 1 : 0, d.vertex_count(),
			d.indices.size());
	return head + Sha256().of(b) + "\n";
}

// The canonical dump of a parsed appearance, one line per item:
//   A build version bones hardpoints sub-objects "skipped" [index ...]
//   B hash parent rest rest-inverse local (bind bind-inverse | -)  transforms as float32 bit patterns
//   H hash flag bone rotation position
//   S geo-set index material sub-hash flags cloth cloth-only cloth-vertices index-count name bias scale
//   D|F kind skinned vertices indices sha256(positions normals uv1 uv2 colours indices joints weights)
//   I influence-count sha256(bone, weight byte triples)
std::string app_dump(const d3::Appearance &a) {
	std::string out = "A " + a.build + " " + std::to_string(a.version) + " " + std::to_string(a.bones.size()) + " " +
			std::to_string(a.hardpoints.size()) + " " + std::to_string(a.sub_objects.size()) + " skipped";
	for (int i : a.skipped) out += " " + std::to_string(i);
	out += "\n";
	char buf[128];
	for (const d3::Bone &b : a.bones) {
		std::snprintf(buf, sizeof buf, "B %08x %d", b.name_hash, b.parent);
		out += buf + hex_transform(b.rest) + hex_transform(b.rest_inverse) + hex_transform(b.local);
		out += b.has_bind ? hex_transform(b.bind) + hex_transform(b.bind_inverse) : std::string(" -");
		out += "\n";
	}
	for (const d3::Hardpoint &h : a.hardpoints) {
		std::snprintf(buf, sizeof buf, "H %08x %08x %d", h.hash, h.flag, h.bone);
		out += buf + hex_f32(h.rotation, 4) + hex_f32(h.position, 3) + "\n";
	}
	for (const d3::SubObject &s : a.sub_objects) {
		std::snprintf(buf, sizeof buf, "S %d %d %08x %08x %08x %d %d %u %d ", s.geo_set, s.index, s.material_hash,
				s.sub_hash, s.flags, s.has_cloth ? 1 : 0, s.cloth_only ? 1 : 0, s.cloth_vertex_count, s.index_count);
		out += buf + s.name + hex_f32(s.bias, 3) + hex_f32(s.scale, 3) + "\n";
		for (const d3::Draw &d : s.draws) out += draw_line("D", d);
		if (s.has_fat) out += draw_line("F", s.fat);
		if (!s.influences.empty()) out += "I " + std::to_string(s.influences.size() / 6) + " " + Sha256().of(s.influences) + "\n";
	}
	return out;
}

// The canonical dump of a parsed animation:
//   N build version flags playback-mode appearance-handle permutations
//   P flags name frame-rate bones blend-weights keyframes attachments average-velocity has-data
//     sha256(track hashes, u32 LE)
//   C t|r|s sha256(per track: u32 key count, u32 frames, values as float32 LE)   one per kind
//   X  (instead of the C lines when a curve does not decode)
std::string ani_dump(const d3::AniFile &a) {
	char buf[160];
	std::snprintf(buf, sizeof buf, "N %s %u %u %u %d %zu\n", a.build.c_str(), a.version, a.flags, a.playback_mode,
			a.appearance_handle, a.permutations.size());
	std::string out = buf;
	for (const d3::AniPermutation &p : a.permutations) {
		std::vector<uint8_t> hashes;
		for (uint32_t h : p.track_hashes) {
			for (int k = 0; k < 4; k++) hashes.push_back(uint8_t(h >> (8 * k)));
		}
		std::snprintf(buf, sizeof buf, "P %08x ", p.flags);
		out += buf + p.name + hex_f32(&p.frame_rate, 1);
		std::snprintf(buf, sizeof buf, " %u %u %u %u", p.bone_count, p.blend_weight_count, p.keyframes, p.attachment_count);
		out += buf + hex_f32(p.average_velocity, 3) + (p.has_data ? " 1 " : " 0 ") + Sha256().of(hashes) + "\n";
		if (!p.has_data) continue;
		d3::DecodedPermutation c;
		std::string error;
		if (!d3::decode_permutation(p, a.big, c, &error)) {
			out += "X\n";
			continue;
		}
		const std::pair<const char *, const std::vector<d3::AniCurve> *> kinds[] = { { "t", &c.translation },
			{ "r", &c.rotation }, { "s", &c.scale } };
		for (const auto &kind : kinds) {
			std::vector<uint8_t> b;
			for (const d3::AniCurve &curve : *kind.second) {
				uint32_t n = uint32_t(curve.frames.size());
				for (int k = 0; k < 4; k++) b.push_back(uint8_t(n >> (8 * k)));
				for (uint32_t f : curve.frames) {
					for (int k = 0; k < 4; k++) b.push_back(uint8_t(f >> (8 * k)));
				}
				for (double v : curve.values) put_f32(b, float(v));
			}
			out += std::string("C ") + kind.first + " " + Sha256().of(b) + "\n";
		}
	}
	return out;
}

std::string hex_f64(const double *v, int n) {
	std::string out;
	char buf[24];
	for (int i = 0; i < n; i++) {
		uint64_t bits;
		std::memcpy(&bits, &v[i], 8);
		std::snprintf(buf, sizeof buf, " %016llx", (unsigned long long)bits);
		out += buf;
	}
	return out;
}

std::string u32_line(const char *tag, const std::vector<uint32_t> &values) {
	std::string out = std::string(tag) + " " + std::to_string(values.size());
	for (uint32_t v : values) out += " " + std::to_string(v);
	return out + "\n";
}

// The canonical dump of a parsed scene:
//   S appearance collision look-hash xp-density|- bounds(6) marker-bounds(6) warnings
//   X|I|M count handles...   exclusions, inclusions, marker sets
std::string scn_dump(const d3::SceneInfo &s) {
	char buf[96];
	std::snprintf(buf, sizeof buf, "S %d %d %08x", s.appearance, s.collision_mesh, s.look_hash);
	std::string out = buf;
	out += s.has_xp_density ? hex_f32(&s.xp_density, 1) : std::string(" -");
	out += hex_f32(s.bounds.centre, 3) + hex_f32(s.bounds.half_extent, 3) + hex_f32(s.marker_bounds.centre, 3) +
			hex_f32(s.marker_bounds.half_extent, 3) + " " + std::to_string(s.warnings.size()) + "\n";
	return out + u32_line("X", s.exclusions) + u32_line("I", s.inclusions) + u32_line("M", s.marker_sets);
}

// The canonical dump of a parsed marker set:
//   M markers flags label bounds(6) circles specials...
//   C x y z                                                   per no-spawn circle
//   K name-hash type group handle rotation(4) position(3) scale links a:b...   per marker
//   T type tag value | E                                      its tag records; E when reading stopped
std::string mrk_dump(const d3::MarkerSet &m) {
	char buf[96];
	std::snprintf(buf, sizeof buf, "M %zu %08x %d", m.markers.size(), m.flags, m.label);
	std::string out = buf + hex_f32(m.bounds.centre, 3) + hex_f32(m.bounds.half_extent, 3) + " " + std::to_string(m.circles.size());
	for (uint16_t v : m.special_indices) out += " " + std::to_string(v);
	out += "\n";
	for (const auto &c : m.circles) out += "C" + hex_f32(c.data(), 3) + "\n";
	for (const d3::Marker &k : m.markers) {
		std::snprintf(buf, sizeof buf, "K %08x %u %d %d", k.name_hash, k.type, k.group, k.handle);
		float scale = k.scale();
		out += buf + hex_f32(k.rotation, 4) + hex_f32(k.position, 3) + hex_f32(&scale, 1) + " " +
				std::to_string(k.links.size());
		for (const auto &l : k.links) out += " " + std::to_string(l.first) + ":" + std::to_string(l.second);
		out += "\n";
		for (const d3::TagRecord &t : k.tags) {
			std::snprintf(buf, sizeof buf, "T %u %08x %08x\n", t.type, t.tag, uint32_t(t.value));
			out += buf;
		}
		if (!k.tag_error.empty()) out += "E\n";
	}
	return out;
}

// The canonical dump of a parsed world and its layout:
//   W generated has-server generators lists skybox music ambient reverb weather script seed warnings
//   S count handles...                                         the world's own marker sets
//   E group handle rotation(4) position(3) level-areas(4) cluster    per scene entry
//   L set scene|-1 type group handle conditional position(3) rotation(4)   per placed marker (float64)
//   Z sub-scene-slots, then "missing scenes" and "missing sets" lines
// A float as d3sno's JSON gives it: non-finite values by name, else its float32 bits.
std::string f32_or_name(float f) {
	if (std::isnan(f)) {
		return " nan";
	}
	if (std::isinf(f)) {
		return f > 0 ? " inf" : " -inf";
	}
	return hex_f32(&f, 1);
}

// The canonical dump of a scene's navigation (floats as their float32 bits):
//   H width height type squares edges(top bottom left right) height_min height_max edge_height
//     edge_flags cells neighbours coarse_feet coarse_inverse coarse_squares coarse_w coarse_h lookups
//     borders has_sections
//   G z flags per grid entry; C min(3) max(3) flags count first per cell; N flags cell per neighbour;
//   Q flags count first per coarse square; K flags cell per lookup; B cell sides per border;
//   F the special flag bytes in hex; X a warning per line.
std::string nav_dump(const d3::Navigation &n) {
	const d3::NavHeader &h = n.header;
	std::string out = "H";
	for (uint32_t u : { h.width, h.height, h.type, h.square_count, h.edge_top, h.edge_bottom, h.edge_left, h.edge_right }) {
		out += " " + std::to_string(u);
	}
	out += hex_f32(&h.height_min, 1) + hex_f32(&h.height_max, 1) + hex_f32(&h.edge_height, 1) + " " +
			std::to_string(h.edge_flags) + " " + std::to_string(h.cell_count) + " " + std::to_string(h.neighbour_count) +
			hex_f32(&h.coarse_feet, 1) + hex_f32(&h.coarse_feet_inverse, 1);
	for (uint32_t u : { h.coarse_squares, h.coarse_width, h.coarse_height, h.lookup_count, h.border_count }) {
		out += " " + std::to_string(u);
	}
	out += n.has_sections ? " 1\n" : " 0\n";
	auto pairs = [&](const char *tag, const std::vector<d3::NavPair16> &rows) {
		for (const d3::NavPair16 &p : rows) {
			out += std::string(tag) + " " + std::to_string(p.a) + " " + std::to_string(p.b) + "\n";
		}
	};
	pairs("G", n.grid);
	for (const d3::NavCell &c : n.cells) {
		out += "C" + hex_f32(c.min, 3) + hex_f32(c.max, 3) + " " + std::to_string(c.flags) + " " +
				std::to_string(c.neighbour_count) + " " + std::to_string(c.first_neighbour) + "\n";
	}
	pairs("N", n.neighbours);
	for (const d3::CoarseSquare &q : n.coarse) {
		out += "Q " + std::to_string(q.flags) + " " + std::to_string(q.count) + " " + std::to_string(q.first_lookup) + "\n";
	}
	pairs("K", n.lookups);
	pairs("B", n.borders);
	out += "F ";
	char buf[4];
	for (uint8_t b : n.special_flags) {
		std::snprintf(buf, sizeof buf, "%02x", b);
		out += buf;
	}
	out += "\n";
	for (const std::string &w : n.warnings) {
		out += "X " + w + "\n";
	}
	return out;
}

// The canonical dump of a collision file: "P flags meshes", per mesh
// "M centre(3) half(3) scale(3) tree_height triangle_count flags material nodes table vertices",
// "V x y z w" per stored vertex row, "T v0 v1 v2 n0 n1 n2 material flags" per triangle in use;
// "X warning" per warning.
std::string phm_dump(const d3::CollisionFile &c) {
	std::string out = "P " + std::to_string(c.flags) + " " + std::to_string(c.meshes.size()) + "\n";
	for (const d3::CollisionMesh &m : c.meshes) {
		out += "M" + hex_f32(m.centre, 3) + hex_f32(m.half_extent, 3) + hex_f32(m.box_scale, 3) + " " +
				std::to_string(m.tree_height) + " " + std::to_string(m.triangle_count) + " " + std::to_string(m.flags) + " " +
				std::to_string(m.material) + " " + std::to_string(m.node_count) + " " + std::to_string(m.table_count) + " " +
				std::to_string(m.vertex_count()) + "\n";
		for (size_t i = 0; i < m.vertex_count(); i++) {
			out += "V" + hex_f32(&m.rows[i * 4], 4) + "\n";
		}
		for (const d3::CollisionTriangle &t : m.triangles) {
			out += "T";
			for (int32_t v : { t.vertices[0], t.vertices[1], t.vertices[2], t.neighbours[0], t.neighbours[1], t.neighbours[2] }) {
				out += " " + std::to_string(v);
			}
			out += " " + std::to_string(t.material) + " " + std::to_string(t.flags) + "\n";
		}
	}
	for (const std::string &w : c.warnings) {
		out += "X " + w + "\n";
	}
	return out;
}

// "L handle flags ignore type texture duration priority distance", then per state and path
// "P state path count loop_start loop_end distribution function at_zero at_one" and a line
// "N min max time" per node (colours as 8 hex digits of the stored bytes).
std::string lit_dump(const d3::LightFile &l) {
	std::string out = "L " + std::to_string(l.handle) + " " + std::to_string(l.flags) + " " +
			std::to_string(l.ignore_flags) + " " + std::to_string(l.type) + " " + std::to_string(l.projected_texture) +
			" " + std::to_string(l.duration) + " " + std::to_string(l.priority) + f32_or_name(l.max_player_distance) + "\n";
	char buf[64];
	for (int s = 0; s < 2; s++) {
		for (int i = 0; i < d3::PATH_COUNT; i++) {
			const d3::LightPath &p = l.states[s][i];
			out += "P " + std::to_string(s) + " " + std::to_string(i) + " " + std::to_string(p.count) +
					f32_or_name(p.loop_start) + f32_or_name(p.loop_end) + " " + std::to_string(p.distribution) + " " +
					std::to_string(p.scalar_function) + f32_or_name(p.lerp_zero) + f32_or_name(p.lerp_one) + "\n";
			for (const d3::PathNode &n : p.nodes) {
				if (p.kind == d3::PathKind::Color) {
					std::snprintf(buf, sizeof buf, "N %02x%02x%02x%02x %02x%02x%02x%02x", n.min_rgba[0], n.min_rgba[1],
							n.min_rgba[2], n.min_rgba[3], n.max_rgba[0], n.max_rgba[1], n.max_rgba[2], n.max_rgba[3]);
					out += buf + f32_or_name(n.time) + "\n";
				} else {
					out += "N" + f32_or_name(n.min) + f32_or_name(n.max) + f32_or_name(n.time) + "\n";
				}
			}
		}
	}
	return out;
}

std::string wrl_dump(const d3::WorldFile &w, const d3::WorldLayout &layout) {
	char buf[160];
	std::snprintf(buf, sizeof buf, "W %u %d %zu %zu %d %d %d %d %d %d %d %zu\n", w.is_generated, w.has_server ? 1 : 0,
			w.generator_count, w.scene_lists.size(), w.skybox_word, w.music, w.ambient, w.reverb, w.weather, w.script,
			w.seed, w.warnings.size());
	std::string out = buf + u32_line("S", w.marker_sets);
	for (const d3::SceneEntry &e : w.scene_entries()) {
		std::snprintf(buf, sizeof buf, "E %d %u", e.group, e.handle);
		out += buf + hex_f32(e.rotation, 4) + hex_f32(e.position, 3);
		std::snprintf(buf, sizeof buf, " %d %d %d %d %d\n", e.level_areas[0], e.level_areas[1], e.level_areas[2],
				e.level_areas[3], e.cluster_id);
		out += buf;
	}
	for (const d3::PlacedMarker &p : layout.markers) {
		std::snprintf(buf, sizeof buf, "L %u %lld %u %d %d %d", p.marker_set, p.in_scene ? (long long)p.scene.handle : -1LL,
				p.marker.type, p.marker.group, p.marker.handle, p.conditional ? 1 : 0);
		out += buf + hex_f64(p.position, 3) + hex_f64(p.rotation, 4) + "\n";
	}
	out += "Z " + std::to_string(layout.sub_scene_slots) + "\n" + u32_line("missing scenes", layout.missing_scenes) +
			u32_line("missing sets", layout.missing_marker_sets);
	return out;
}

// Reads the scenes and marker sets of a world through the index, as the engine does.
d3::WorldLayout load_layout(const d3::GameFolder &game, const d3::WorldFile &w) {
	std::map<uint32_t, d3::SceneInfo> scenes;
	std::map<uint32_t, d3::MarkerSet> sets;
	std::vector<uint8_t> data;
	std::string name, error;
	for (const d3::SceneEntry &e : w.scene_entries()) {
		if (scenes.count(e.handle) || !game.sno_name(d3::SCENE_GROUP, e.handle, name) ||
				!game.read("Scene\\" + name + ".scn", data, &error)) {
			continue;
		}
		d3::SceneInfo s;
		if (d3::parse_scene_info(data.data(), data.size(), game.build(), s, &error)) {
			scenes[e.handle] = s;
		}
	}
	std::vector<uint32_t> wanted;
	for (const auto &s : scenes) wanted.insert(wanted.end(), s.second.marker_sets.begin(), s.second.marker_sets.end());
	wanted.insert(wanted.end(), w.marker_sets.begin(), w.marker_sets.end());
	for (uint32_t h : wanted) {
		if (sets.count(h) || !game.sno_name(d3::MARKER_SET_GROUP, h, name) ||
				!game.read("MarkerSet\\" + name + ".mrk", data, &error)) {
			continue;
		}
		d3::MarkerSet m;
		if (d3::parse_marker_set(data.data(), data.size(), game.build(), m, &error)) {
			sets[h] = m;
		}
	}
	return d3::lay_out_world(w, scenes, sets);
}

}  // namespace

int main(int argc, char **argv) {
	if (argc < 4) {
		std::cerr << "usage: d3read GAME_DIR NAMES_FILE|* OUT_FILE\n";
		return 2;
	}
	auto t0 = std::chrono::steady_clock::now();
	d3::GameFolder game;
	if (!game.open(argv[1])) {
		std::cerr << "open: " << game.error() << "\n";
		return 1;
	}
	auto ms = [](auto a) {
		return (long long)std::chrono::duration_cast<std::chrono::milliseconds>(std::chrono::steady_clock::now() - a).count();
	};
	std::cerr << "opened " << game.archive_names().size() << " archives, " << game.file_count() << " files, build "
			  << game.build() << " in " << ms(t0) << " ms\n";
	for (const auto &u : game.unread()) {
		std::cerr << "unread archive " << u.archive << ": " << u.message << "\n";
	}
	std::string mode = argv[2];
	if (mode == "toc") {
		auto t = std::chrono::steady_clock::now();
		std::FILE *out = std::fopen(argv[3], "wb");
		if (!out) {
			std::cerr << "cannot write " << argv[3] << "\n";
			return 1;
		}
		for (const auto &n : game.sno_names()) {
			std::fprintf(out, "N %u %u %s\n", n.first.first, n.first.second, n.second.c_str());
		}
		for (const auto &h : game.sno_handles()) {
			std::fprintf(out, "H %u %u %s\n", h.first.first, h.second, h.first.second.c_str());
		}
		for (const auto &u : game.index_unread()) {
			std::fprintf(out, "ERROR %s\t%s\n", u.archive.c_str(), u.message.c_str());
		}
		std::fclose(out);
		std::cerr << "index: " << game.sno_names().size() << " names, " << game.index_unread().size()
				  << " unread, in " << ms(t) << " ms\n";
		return 0;
	}
	std::vector<std::string> names;
	bool textures = mode.rfind("tex:", 0) == 0;
	bool apps = mode.rfind("app:", 0) == 0;
	bool anis = mode.rfind("ani:", 0) == 0;
	bool scns = mode.rfind("scn:", 0) == 0;
	bool mrks = mode.rfind("mrk:", 0) == 0;
	bool wrls = mode.rfind("wrl:", 0) == 0;
	bool lits = mode.rfind("lit:", 0) == 0;
	bool navs = mode.rfind("nav:", 0) == 0;
	bool phms = mode.rfind("phm:", 0) == 0;
	bool acrs = mode.rfind("acr:", 0) == 0;
	const char *dump_dir = std::getenv("D3READ_DUMP");
	if (textures || apps || anis || scns || mrks || wrls || lits || navs || phms || acrs) {
		names = game.list(mode.substr(4));
	} else if (mode == "*") {
		names = game.list("*");
	} else {
		std::ifstream in(argv[2], std::ios::binary);
		std::string line;
		while (std::getline(in, line)) {
			while (!line.empty() && (line.back() == '\r' || line.back() == ' ')) {
				line.pop_back();
			}
			if (!line.empty()) {
				names.push_back(line);
			}
		}
	}
	std::FILE *out = std::fopen(argv[3], "wb");
	if (!out) {
		std::cerr << "cannot write " << argv[3] << "\n";
		return 1;
	}
	auto t1 = std::chrono::steady_clock::now();
	size_t failed = 0;
	uint64_t bytes = 0;
	std::vector<uint8_t> data;
	for (const std::string &name : names) {
		std::string error;
		if (!game.read(name, data, &error)) {
			std::fprintf(out, "ERROR %s\t%s\n", name.c_str(), error.c_str());
			failed++;
			continue;
		}
		if (textures) {
			d3::Texture tex;
			std::vector<uint8_t> rgba;
			uint32_t w = 0, h = 0;
			if (!d3::parse_texture(data.data(), data.size(), game.build(), tex, error) ||
					!d3::decode_texture(tex, 0, 0, 0, rgba, w, h, error)) {
				std::fprintf(out, "ERROR %s\t%s\n", name.c_str(), error.c_str());
				failed++;
				continue;
			}
			data.swap(rgba);
			std::fprintf(out, "%ux%u ", w, h);
		}
		if (apps) {
			d3::Appearance app;
			if (!d3::parse_appearance(data.data(), data.size(), game.build(), app, &error)) {
				std::fprintf(out, "ERROR %s\t%s\n", name.c_str(), error.c_str());
				failed++;
				continue;
			}
			std::string text = app_dump(app);
			if (dump_dir) {
				std::string base = name.substr(name.find_last_of("/\\") + 1);
				std::ofstream(std::string(dump_dir) + "/" + base + ".txt", std::ios::binary) << text;
			}
			data.assign(text.begin(), text.end());
		}
		if (anis) {
			std::vector<uint8_t> can;
			bool has_can = false;
			if (game.build() != "switch") {
				std::string bare = name.substr(0, name.find('|'));
				std::string ignored;
				has_can = game.read(bare.substr(0, bare.rfind('.')) + "\\0000.can", can, &ignored);
			}
			d3::AniFile ani;
			if (!d3::parse_ani(data.data(), data.size(), game.build(), has_can ? can.data() : nullptr, can.size(), ani,
						&error)) {
				std::fprintf(out, "ERROR %s\t%s\n", name.c_str(), error.c_str());
				failed++;
				continue;
			}
			std::string text = ani_dump(ani);
			if (dump_dir) {
				std::string base = name.substr(name.find_last_of("/\\") + 1);
				std::ofstream(std::string(dump_dir) + "/" + base + ".txt", std::ios::binary) << text;
			}
			data.assign(text.begin(), text.end());
		}
		if (scns || mrks || wrls || lits || navs || phms || acrs) {
			std::string text;
			bool ok;
			if (acrs) {
				d3::ActorLinks a;
				ok = d3::parse_actor_links(data.data(), data.size(), game.build(), a, &error);
				text = ok ? "A " + std::to_string(a.type) + " " + std::to_string(a.appearance) + " " +
								std::to_string(a.anim_set) + "\n"
						  : "";
			} else if (navs) {
				std::vector<uint8_t> nav;
				bool has_nav = false;
				if (game.build() != "switch") {
					std::string bare = name.substr(0, name.find('|'));
					std::string ignored;
					has_nav = game.read(bare.substr(0, bare.rfind('.')) + "\\0000.nav", nav, &ignored);
				}
				d3::Navigation n;
				ok = d3::parse_navigation(data.data(), data.size(), game.build(), has_nav ? nav.data() : nullptr,
						nav.size(), n, &error);
				text = ok ? nav_dump(n) : "";
			} else if (phms) {
				d3::CollisionFile c;
				ok = d3::parse_collision(data.data(), data.size(), game.build(), c, &error);
				text = ok ? phm_dump(c) : "";
			} else if (lits) {
				d3::LightFile l;
				ok = d3::parse_light(data.data(), data.size(), game.build(), l, &error);
				text = ok ? lit_dump(l) : "";
			} else if (scns) {
				d3::SceneInfo s;
				ok = d3::parse_scene_info(data.data(), data.size(), game.build(), s, &error);
				text = ok ? scn_dump(s) : "";
			} else if (mrks) {
				d3::MarkerSet m;
				ok = d3::parse_marker_set(data.data(), data.size(), game.build(), m, &error);
				text = ok ? mrk_dump(m) : "";
			} else {
				d3::WorldFile w;
				ok = d3::parse_world(data.data(), data.size(), game.build(), w, &error);
				text = ok ? wrl_dump(w, load_layout(game, w)) : "";
			}
			if (!ok) {
				std::fprintf(out, "ERROR %s\t%s\n", name.c_str(), error.c_str());
				failed++;
				continue;
			}
			if (dump_dir) {
				std::string base = name.substr(name.find_last_of("/\\") + 1);
				std::ofstream(std::string(dump_dir) + "/" + base + ".txt", std::ios::binary) << text;
			}
			data.assign(text.begin(), text.end());
		}
		bytes += data.size();
		std::fprintf(out, "%s %s\n", Sha256().of(data).c_str(), name.c_str());
	}
	std::fclose(out);
	std::cerr << "read " << names.size() << " files (" << failed << " failed), " << (bytes >> 20) << " MB in "
			  << ms(t1) << " ms\n";
	return 0;
}
