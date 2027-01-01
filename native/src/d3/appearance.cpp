#include "appearance.h"
#include "tags.h"
#include "view.h"

#include <algorithm>
#include <iterator>
#include <cfloat>
#include <cmath>
#include <cstring>
#include <stdexcept>

namespace d3 {

namespace {

using namespace bin;

const uint32_t SIGNATURE = 0xDEADBEEF;
const int DRAW_RECORD = 160;
const int SKIN_RECORD = 104;
const int HARDPOINT_RECORD = 40;
const int FAT_VERTEX = 32;
const int BONE_RANGE_UNIT = 48;
const uint8_t FORMAT_RIGID = 0x81, FORMAT_SKINNED = 0x83;
const uint32_t SWITCH_INDEX_POOL_AT = 0x220;

void check_float32(const double *v, int n, const char *what) {
	for (int i = 0; i < n; i++) {
		if (!(std::fabs(v[i]) <= double(FLT_MAX))) {
			raise(std::string(what) + " is outside the float32 range");
		}
	}
}

View section(const View &view, int64_t count, const Pair &pair, int64_t record, const char *what) {
	if (count < 0 || int64_t(pair.size) != count * record) {
		raise(std::string(what) + ": pair size " + std::to_string(pair.size) + " != " + std::to_string(count) + " * " +
				std::to_string(record));
	}
	return view.pair_data(pair, what);
}

View padded_stream(const View &view, const Pair &pair, uint64_t needed, const char *what) {
	View raw = view.pair_data(pair, what);
	if (!(needed <= raw.size && raw.size < needed + 16)) {
		raise(std::string(what) + ": size " + std::to_string(raw.size) + ", needed " + std::to_string(needed));
	}
	return raw;
}

Transform read_transform(const View &v, uint64_t pos) {
	Transform t;
	v.need(pos, 32, "transform");
	for (int i = 0; i < 4; i++) {
		t.q[i] = v.f32(pos + 4 * i);
	}
	for (int i = 0; i < 3; i++) {
		t.t[i] = v.f32(pos + 16 + 4 * i);
	}
	t.s = v.f32(pos + 28);
	return t;
}

std::vector<uint16_t> read_indices(const View &raw, int64_t count, size_t vertices) {
	if (count % 3) {
		raise("index count " + std::to_string(count) + " is not divisible by 3");
	}
	if (uint64_t(count) * 2 > raw.size) {
		raise("index buffer too short");
	}
	std::vector<uint16_t> out(static_cast<size_t>(count));
	uint16_t top = 0;
	for (int64_t i = 0; i < count; i++) {
		out[size_t(i)] = raw.u16(uint64_t(i) * 2);
		top = std::max(top, out[size_t(i)]);
	}
	if (count && top >= vertices) {
		raise("index " + std::to_string(top) + " past " + std::to_string(vertices) + " vertices");
	}
	return out;
}

void add_position(Draw &d, const int16_t raw[3], const SubObject &sub) {
	double p[3];
	for (int k = 0; k < 3; k++) {
		p[k] = double(raw[k]) * double(sub.scale[k]) + double(sub.bias[k]);
	}
	check_float32(p, 3, "position");
	for (int k = 0; k < 3; k++) {
		d.positions.push_back(float(p[k]));
	}
}

void add_normal(Draw &d, const uint8_t *n) {
	for (int k = 0; k < 3; k++) {
		d.normals.push_back(float((int(n[k]) - 128) / 128.0));
	}
}

void add_uvs(Draw &d, const View &v, uint64_t at) {
	uint16_t u1 = v.le16(at), v1 = v.le16(at + 2), u2 = v.le16(at + 4), v2 = v.le16(at + 6);
	d.uv1.push_back(float((int(u1) - 0x8000) / 512.0));
	d.uv1.push_back(float((int(v1) - 0x8000) / 512.0));
	d.uv2_raw.push_back(u2);
	d.uv2_raw.push_back(v2);
}

void add_colour(std::vector<uint8_t> &out, const uint8_t *c, bool flip) {
	for (int k = 0; k < 4; k++) {
		out.push_back(flip ? c[3 - k] : c[k]);
	}
}

// translate palette slots to bone ids; a slot with weight 0 gives 0
void add_joints(Draw &d, const uint8_t slots[4], const uint8_t weights[4], const std::vector<int32_t> &palette) {
	for (int k = 0; k < 4; k++) {
		if (weights[k] == 0) {
			d.joints.push_back(0);
		} else if (slots[k] >= palette.size()) {
			raise("palette index " + std::to_string(slots[k]) + " past " + std::to_string(palette.size()));
		} else {
			d.joints.push_back(uint16_t(palette[slots[k]]));
		}
		d.weights.push_back(weights[k]);
	}
}

// --- bones and hardpoints ---------------------------------------------------------------------

// The ragdoll records (layouts from our clean-room description; ps3's are shorter).
void read_xyz(const View &v, uint64_t pos, float out[3]) {
	for (int k = 0; k < 3; k++) {
		out[k] = v.f32(pos + 4 * k);
	}
}

void read_shapes(const View &file, bool ps3, const View &raw, uint64_t base, Bone &b) {
	int32_t count = raw.i32(base + (ps3 ? 0x90 : 0xD4), "shape count");
	int size = ps3 ? 68 : 80;
	View shapes = section(file, count, raw.pair(base + (ps3 ? 0x94 : 0xD8)), size, "shape array");
	for (int32_t i = 0; i < count; i++) {
		uint64_t at = uint64_t(i) * size;
		CollisionShape s;
		s.flags = shapes.u32(at);
		s.type = shapes.i32(at + 0x04);
		s.material = shapes.i32(at + 0x08);
		s.degrade = shapes.i32(at + 0x0C);
		s.density = shapes.f32(at + 0x10);
		s.explosion = shapes.f32(at + 0x14);
		s.velocity = shapes.f32(at + 0x18);
		read_xyz(shapes, at + (ps3 ? 0x28 : 0x30), s.p1);
		read_xyz(shapes, at + (ps3 ? 0x34 : 0x3C), s.p2);
		s.radius = shapes.f32(at + (ps3 ? 0x40 : 0x48));
		Pair hulls = shapes.pair(at + 0x1C);
		if (s.type == 2 && hulls.size >= 96) {
			View hull = file.pair_data(hulls, "polytope");
			read_xyz(hull, 0x20, s.centroid);
			int32_t v = hull.i32(0x2C, "vertex count");
			s.volume = hull.f32(0x38);
			View verts = section(file, v, hull.pair(0x40), 12, "polytope vertices");
			for (int32_t k = 0; k < v * 3; k++) {
				s.vertices.push_back(verts.f32(uint64_t(k) * 4));
			}
		}
		b.shapes.push_back(s);
	}
}

void read_constraints(const View &file, bool ps3, int32_t count, const Pair &pair, std::vector<Constraint> &out) {
	int size = ps3 ? 228 : 236;
	View raw = section(file, count, pair, size, "constraint array");
	for (int32_t i = 0; i < count; i++) {
		uint64_t at = uint64_t(i) * size;
		Constraint c;
		c.flags = raw.u32(at + 0x08);
		c.name_hash = raw.u32(at);
		c.type = raw.i32(at + 0x0C);
		c.bone1 = raw.i32(at + 0x10);
		c.bone2 = raw.i32(at + 0x14);
		for (int k = 0; k < 4; k++) {
			c.frame_q[k] = raw.f32(at + 0x18 + 4 * k);
		}
		read_xyz(raw, at + 0x28, c.frame_t);
		read_xyz(raw, at + 0x34, c.twist_axis);
		for (int k = 0; k < 4; k++) {
			c.frame1_q[k] = raw.f32(at + 0x40 + 4 * k);
			c.frame2_q[k] = raw.f32(at + 0x5C + 4 * k);
		}
		read_xyz(raw, at + 0x50, c.frame1_t);
		read_xyz(raw, at + 0x6C, c.frame2_t);
		c.hinge_low = raw.f32(at + 0x78);
		c.hinge_high = raw.f32(at + 0x7C);
		c.cone = raw.f32(at + 0x80);
		c.twist_low = raw.f32(at + 0x84);
		c.twist_high = raw.f32(at + 0x88);
		c.friction = raw.f32(at + 0x8C);
		c.compliance = raw.f32(at + 0x90);
		c.motor = raw.f32(at + (ps3 ? 0x9C : 0xA4));
		c.strength = raw.f32(at + (ps3 ? 0xA0 : 0xA8));
		uint64_t name_at = at + (ps3 ? 0xA4 : 0xAC);
		raw.need(name_at, 64, "constraint particle");
		for (int k = 0; k < 64 && raw.data[name_at + k]; k++) {
			c.particle.push_back(char(raw.data[name_at + k]));
		}
		out.push_back(c);
	}
}

void read_ragdoll(const View &view, bool ps3, Appearance &app) {
	app.structure_flags = view.u32(0x20, "structure flags");
	app.ragdoll_degrade = view.i32(0x168, "ragdoll degrade");
	int size = ps3 ? 176 : 256;
	View raw = section(view, int64_t(app.bones.size()), view.pair(0x28), size, "bone array");
	for (size_t i = 0; i < app.bones.size(); i++) {
		uint64_t base = uint64_t(i) * size;
		read_shapes(view, ps3, raw, base, app.bones[i]);
		Pair joints = raw.pair(base + (ps3 ? 0xA0 : 0xE8));
		read_constraints(view, ps3, int32_t(joints.size / (ps3 ? 228 : 236)), joints, app.bones[i].constraints);
	}
	read_constraints(view, ps3, view.i32(0x150, "loop constraint count"), view.pair(0x154), app.loop_constraints);
}

void read_bones(const View &view, bool ps3, std::vector<Bone> &bones) {
	int32_t count = view.i32(0x24, "bone count");
	int size = ps3 ? 176 : 256;
	View raw = section(view, count, view.pair(0x28), size, "bone array");
	int parent_at = ps3 ? 4 : 8;
	uint64_t rest_at = ps3 ? 0x30 : 0x34, inverse_at = ps3 ? 0x50 : 0x54, local_at = ps3 ? 0x70 : 0x74;
	for (int32_t i = 0; i < count; i++) {
		uint64_t base = uint64_t(i) * size;
		Bone b;
		b.parent = raw.i32(base + parent_at);
		if (b.parent != -1 && !(0 <= b.parent && b.parent < i)) {
			raise("bone " + std::to_string(i) + ": parent " + std::to_string(b.parent) + " is not earlier");
		}
		b.rest = read_transform(raw, base + rest_at);
		double t[3] = { b.rest.t[0], b.rest.t[1], b.rest.t[2] };
		check_float32(t, 3, "bone translation");
		if (!ps3) {
			b.has_bind = true;
			b.bind = read_transform(raw, base + 0x94);
			b.bind_inverse = read_transform(raw, base + 0xB4);
		}
		b.name_hash = raw.u32(base);
		b.particle = raw.i32(base + (ps3 ? 0xAC : 0xF8));  // d3sno cov_layouts BoneStructure snoParticleSystem
		b.rest_inverse = read_transform(raw, base + inverse_at);
		b.local = read_transform(raw, base + local_at);
		bones.push_back(b);
	}
}

void read_hardpoints(const View &view, std::vector<Hardpoint> &out) {
	int32_t count = view.i32(0xC8, "hardpoint count");
	View raw = section(view, count, view.pair(0xCC), HARDPOINT_RECORD, "hardpoint array");
	for (int32_t i = 0; i < count; i++) {
		uint64_t at = uint64_t(i) * HARDPOINT_RECORD;
		Hardpoint h;
		h.hash = raw.u32(at);
		h.flag = raw.u32(at + 4);
		h.bone = raw.i32(at + 8);
		for (int k = 0; k < 4; k++) {
			h.rotation[k] = raw.f32(at + 12 + 4 * k);
		}
		for (int k = 0; k < 3; k++) {
			h.position[k] = raw.f32(at + 28 + 4 * k);
		}
		out.push_back(h);
	}
}

// --- ps3 --------------------------------------------------------------------------------------

std::vector<int32_t> ps3_palette(const View &r, size_t bone_count) {
	std::vector<int32_t> palette;
	for (int k = 0; k < 2; k++) {
		uint16_t start = r.u16(0x60 + 2 * k), size = r.u16(0x64 + 2 * k);
		if (start % BONE_RANGE_UNIT || size % BONE_RANGE_UNIT) {
			raise("bone range is not a multiple of 48");
		}
		for (int b = start / BONE_RANGE_UNIT; b < start / BONE_RANGE_UNIT + size / BONE_RANGE_UNIT; b++) {
			palette.push_back(b);
		}
	}
	for (int32_t b : palette) {
		if (size_t(b) >= bone_count) {
			raise("bone range reaches bone " + std::to_string(b) + " of " + std::to_string(bone_count));
		}
	}
	return palette;
}

Draw ps3_draw(const View &view, const View &r, const SubObject &sub, size_t bone_count) {
	Pair descriptor_pair = r.pair(0x08);
	if (descriptor_pair.size != 16) {
		raise("draw descriptor size " + std::to_string(descriptor_pair.size));
	}
	View descriptor = view.pair_data(descriptor_pair, "draw descriptor");
	uint8_t fmt = descriptor.data[0];
	if (fmt != FORMAT_RIGID && fmt != FORMAT_SKINNED) {
		raise("draw format " + std::to_string(fmt));
	}
	bool skinned = fmt == FORMAT_SKINNED;
	uint32_t index_count = r.u32(0x10), vertex_count = r.u32(0x24);
	if (descriptor.u16(8) != vertex_count || descriptor.u16(10) != index_count) {
		raise("draw descriptor counts differ from the draw");
	}
	int a_stride = skinned ? 10 : 6, c_stride = skinned ? 16 : 20;
	View a = padded_stream(view, r.pair(0x2C), uint64_t(vertex_count) * a_stride, "stream A");
	View c = section(view, vertex_count, r.pair(0x6C), c_stride, "stream C");
	View b{ nullptr, 0, view.big };
	if (skinned) {
		b = padded_stream(view, r.pair(0x54), uint64_t(vertex_count) * 8, "stream B");
	} else if (view.pair_data(r.pair(0x54), "stream B").size) {
		raise("stream B in a rigid draw");
	}
	View index_raw = view.pair_data(r.pair(0x18), "index buffer");
	if (index_raw.size < uint64_t(index_count) * 2) {
		raise("index buffer too small");
	}
	Draw d;
	d.kind = DrawKind::Ps3;
	d.skinned = skinned;
	d.indices = read_indices(index_raw, index_count, vertex_count);
	// the format blocks are read by d3sno's checks: a block past the end refuses the file
	view.pair_data(r.pair(0x80), "vertex format block A");
	view.pair_data(r.pair(0x90), "vertex format block B");
	std::vector<int32_t> palette;
	if (skinned) {
		palette = ps3_palette(r, bone_count);
	}
	for (uint32_t i = 0; i < vertex_count; i++) {
		uint64_t at = uint64_t(i) * a_stride, c_at = uint64_t(i) * c_stride, uv_at;
		int16_t raw[3] = { int16_t(a.data[at] << 8 | a.data[at + 1]), int16_t(a.data[at + 2] << 8 | a.data[at + 3]),
			int16_t(a.data[at + 4] << 8 | a.data[at + 5]) };
		add_position(d, raw, sub);
		if (skinned) {
			add_normal(d, a.data + at + 6);
			add_colour(d.colours_1, c.data + c_at, false);
			add_colour(d.colours_2, c.data + c_at + 4, false);
			uv_at = c_at + 8;
			const uint8_t *inf = b.data + uint64_t(i) * 8;
			uint8_t weights[4] = { inf[0], inf[2], inf[4], inf[6] }, slots[4] = { inf[1], inf[3], inf[5], inf[7] };
			add_joints(d, slots, weights, palette);
		} else {
			add_normal(d, c.data + c_at);
			add_colour(d.colours_1, c.data + c_at + 4, false);
			add_colour(d.colours_2, c.data + c_at + 8, false);
			uv_at = c_at + 12;
		}
		add_uvs(d, c, uv_at);
	}
	return d;
}

void ps3_sub_objects(const View &view, const View &raw, int32_t count, size_t bone_count, int geo_set,
		std::vector<SubObject> &out) {
	const int size = 308;
	for (int32_t i = 0; i < count; i++) {
		View r = raw.sub(uint64_t(i) * size, size);
		SubObject s;
		s.index = i;
		s.geo_set = geo_set;
		size_t n = 0;
		while (n < 128 && r.data[0x48 + n]) {
			n++;
		}
		s.name.assign(reinterpret_cast<const char *>(r.data + 0x48), n);
		for (int k = 0; k < 3; k++) {
			s.bias[k] = r.f32(0x118 + 4 * k);
			s.scale[k] = r.f32(0x124 + 4 * k);
		}
		s.material_hash = r.u32(0xC8);
		s.sub_hash = r.u32(0xCC);
		s.surface = r.i32(0x3C);
		s.fade_group = r.i32(0x40);
		s.fade_alpha = r.f32(0x44);
		s.flags = r.u32(0x00);
		s.has_cloth = r.pair(0x30).size > 0;
		int32_t vert_count = r.i32(0x04);
		s.index_count = r.i32(0x20);
		if (vert_count < 0 || s.index_count < 0) {
			raise("negative count");
		}
		s.cloth_vertex_count = uint32_t(vert_count);
		try {  // the compact influence list; unreadable or of part entries: none (d3sno's cloth_skin)
			View influence = view.pair_data(r.pair(0x10C), "influence list");
			if (influence.size % 6 == 0) {
				s.influences.assign(influence.data, influence.data + influence.size);
			}
		} catch (const FormatError &) {
		}
		int32_t draw_count = r.i32(0xFC);
		Pair draw_pair = r.pair(0x100);
		View draws_raw = section(view, draw_count, draw_pair, DRAW_RECORD, "draw array");
		for (int32_t k = 0; k < draw_count; k++) {
			s.draws.push_back(ps3_draw(view, draws_raw.sub(uint64_t(k) * DRAW_RECORD, DRAW_RECORD), s, bone_count));
		}
		out.push_back(std::move(s));
	}
}

// --- Switch and x360 --------------------------------------------------------------------------

Draw packed_vertices(const View &raw, int32_t count, int stride, const SubObject &sub) {
	Draw d;
	d.skinned = stride == 36;
	for (int32_t i = 0; i < count; i++) {
		uint64_t at = uint64_t(i) * stride;
		int16_t pos[3] = { raw.i16(at), raw.i16(at + 2), raw.i16(at + 4) };
		add_position(d, pos, sub);
		add_normal(d, raw.data + at + 8);
		add_colour(d.colours_1, raw.data + at + 12, raw.big);  // x360: byte-reversed groups
		add_colour(d.colours_2, raw.data + at + 16, raw.big);
		add_uvs(d, raw, at + 20);
	}
	return d;
}

Draw switch_skin(const View &view, const View &r, const SubObject &sub, size_t bone_count) {
	int32_t palette_count = r.i32(0x00);
	View palette_raw = section(view, palette_count, r.pair(0x04), 4, "palette");
	std::vector<int32_t> palette;
	for (int32_t i = 0; i < palette_count; i++) {
		palette.push_back(palette_raw.i32(uint64_t(i) * 4));
	}
	int32_t vertex_count = r.i32(0x18);
	View vertices = section(view, vertex_count, r.pair(0x28), 36, "skinned vertices");
	int32_t index_count = r.i32(0x30);
	View index_raw = view.pair_data(r.pair(0x40), "skinned indices");
	if (index_count < 0 || index_raw.size < uint64_t(index_count) * 2) {
		raise("skinned index pair too small for " + std::to_string(index_count));
	}
	Draw d = packed_vertices(vertices, vertex_count, 36, sub);
	d.indices = read_indices(index_raw, index_count, size_t(vertex_count));
	for (int32_t i = 0; i < vertex_count; i++) {
		const uint8_t *at = vertices.data + uint64_t(i) * 36 + 28;
		uint8_t slots[4], weights[4];
		for (int k = 0; k < 4; k++) {
			slots[k] = view.big ? at[3 - k] : at[k];
			weights[k] = view.big ? at[7 - k] : at[4 + k];
		}
		add_joints(d, slots, weights, palette);
		for (int k = 0; k < 4; k++) {
			int32_t joint = palette.empty() || weights[k] == 0 ? 0 : palette[slots[k]];
			if (weights[k] && !(0 <= joint && size_t(joint) < bone_count)) {
				raise("palette entry " + std::to_string(joint) + " is not a bone");
			}
		}
	}
	return d;
}

// A cloth record (Switch: 144 bytes): d3sno cloth.py's layout.
void read_cloth(const View &view, const Pair &at, ClothRecord &out) {
	View r = view.pair_data(at, "cloth record");
	r.need(0, 144, "cloth record");
	View v = view.pair_data(r.pair(0x04), "cloth points");
	for (uint64_t i = 0; i + 44 <= v.size; i += 44) {
		// the model's axes from the cloth's own: (z, x, y)
		out.points.push_back(v.f32(i + 8));
		out.points.push_back(v.f32(i));
		out.points.push_back(v.f32(i + 4));
		out.inv_mass.push_back(v.f32(i + 24));
		out.fat_vertex.push_back(v.i32(i + 36));
	}
	View f = view.pair_data(r.pair(0x1C), "cloth faces");
	const int32_t faces = r.i32(0x18);
	for (int64_t i = 0; i < faces && uint64_t(i + 1) * 16 <= f.size; i++) {
		for (int k = 0; k < 3; k++) {
			out.faces.push_back(f.i32(uint64_t(i) * 16 + 4 + 4 * k));
		}
	}
	View s = view.pair_data(r.pair(0x34), "cloth staples");
	for (uint64_t i = 0; i + 28 <= s.size; i += 28) {
		ClothRecord::Staple one;
		one.vertex = s.i32(i);
		for (int k = 0; k < 3; k++) {
			one.bones[k] = s.i32(i + 4 + 4 * k);
			one.weights[k] = s.f32(i + 16 + 4 * k);
		}
		out.staples.push_back(one);
	}
	for (int which = 0; which < 2; which++) {
		View c = view.pair_data(r.pair(which == 0 ? 0x4C : 0x64), "cloth constraints");
		for (uint64_t i = 0; i + 16 <= c.size; i += 16) {
			ClothRecord::Constraint one;
			one.a = c.i32(i);
			one.b = c.i32(i + 4);
			one.rest_squared = c.f32(i + 8);
			one.horizontal = c.f32(i + 12);
			(which == 0 ? out.distance : out.bending).push_back(one);
		}
	}
	View m = view.pair_data(r.pair(0x80), "cloth vertex map");
	for (uint64_t i = 0; i + 2 <= m.size; i += 2) {
		out.map.push_back(m.u16(i));
	}
}

uint64_t switch_sub_objects(const View &view, const View &raw, int32_t count, size_t bone_count, int geo_set,
		uint64_t running, std::vector<SubObject> &out, std::vector<int> &skipped) {
	const int size = 240;
	View pool = view.pair_data(view.pair(SWITCH_INDEX_POOL_AT, "index pool pair"), "index pool");
	for (int32_t i = 0; i < count; i++) {
		View r = raw.sub(uint64_t(i) * size, size);
		SubObject s;
		s.index = i;
		s.geo_set = geo_set;
		s.flags = r.u32(0x00);
		for (int k = 0; k < 3; k++) {
			s.bias[k] = r.f32(0xD8 + 4 * k);
			s.scale[k] = r.f32(0xE4 + 4 * k);
		}
		s.material_hash = r.u32(0x64);
		s.sub_hash = r.u32(0x68);
		s.surface = r.i32(0x50);
		s.fade_group = r.i32(0x54);
		s.fade_alpha = r.f32(0x58);
		s.name_info = r.u32(0x5C);
		s.has_name_info = true;
		s.has_cloth = r.pair(0x40).size > 0;
		if (s.has_cloth && !view.big) {
			try {
				read_cloth(view, r.pair(0x40), s.cloth);
			} catch (const FormatError &) {
				s.cloth = ClothRecord();
			}
		}
		s.cloth_vertex_count = r.u32(0x04);
		s.index_count = r.i32(0x28);
		int32_t vertex_count = r.i32(0xA0);
		if (s.index_count < 0 || vertex_count < 0) {
			raise("negative count");
		}
		uint64_t start = running;
		running += uint64_t(s.index_count);
		View skin_raw = view.pair_data(r.pair(0xB8), "skinning records");
		if (skin_raw.size % SKIN_RECORD) {
			raise("skinning pair size " + std::to_string(skin_raw.size));
		}
		if (vertex_count) {
			View vertices = section(view, vertex_count, r.pair(0xB0), 28, "rigid vertices");
			if ((start + uint64_t(s.index_count)) * 2 > pool.size) {
				raise("indices past the pool");
			}
			Draw d = packed_vertices(vertices, vertex_count, 28, s);
			d.indices = read_indices(pool.sub(start * 2, pool.size - start * 2), s.index_count, size_t(vertex_count));
			s.draws.push_back(std::move(d));
		} else if (s.index_count && skin_raw.size == 0) {
			if (s.has_cloth && r.pair(0x08).size == 0) {
				s.cloth_only = true;
			} else if (!s.cloth_vertex_count) {
				skipped.push_back(i);
			}
		}
		for (uint64_t k = 0; k < skin_raw.size / SKIN_RECORD; k++) {
			s.draws.push_back(switch_skin(view, skin_raw.sub(k * SKIN_RECORD, SKIN_RECORD), s, bone_count));
		}
		View influence = view.pair_data(r.pair(0xC8), "influence stream");
		if (influence.size % 6) {
			raise("influence stream size " + std::to_string(influence.size));
		}
		s.influences.assign(influence.data, influence.data + influence.size);
		out.push_back(std::move(s));
	}
	return running;
}

// --- fat vertices (the appearance's vertex and index pools) -----------------------------------

void assign_fat(const View &view, bool ps3, std::vector<SubObject> &subs) {
	uint32_t index_at = ps3 ? 0x230 : 0x220, vertex_at = ps3 ? 0x238 : 0x228;
	View index_pool = view.pair_data(view.pair(index_at, "index pool pair"), "index pool");
	View vertex_pool = view.pair_data(view.pair(vertex_at, "vertex pool pair"), "vertex pool");
	uint64_t v_run = 0, i_run = 0;
	for (SubObject &s : subs) {
		uint64_t n = s.cloth_vertex_count, count = uint64_t(s.index_count);
		if (n > 0) {
			uint64_t v_from = std::min<uint64_t>(v_run * FAT_VERTEX, vertex_pool.size);
			uint64_t v_to = std::min<uint64_t>((v_run + n) * FAT_VERTEX, vertex_pool.size);
			uint64_t i_from = std::min<uint64_t>(i_run * 2, index_pool.size);
			uint64_t i_to = std::min<uint64_t>((i_run + count) * 2, index_pool.size);
			if (v_to - v_from == n * FAT_VERTEX && i_to - i_from == count * 2) {
				View vertices = vertex_pool.sub(v_from, v_to - v_from);
				Draw d;
				d.kind = DrawKind::Fat;
				for (uint64_t at = 0; at < vertices.size; at += FAT_VERTEX) {
					double p[3] = { vertices.f32(at), vertices.f32(at + 4), vertices.f32(at + 8) };
					check_float32(p, 3, "fat position");
					for (int k = 0; k < 3; k++) {
						d.positions.push_back(float(p[k]));
					}
					add_normal(d, vertices.data + at + 12);
					add_colour(d.colours_1, vertices.data + at + 16, false);
					add_colour(d.colours_2, vertices.data + at + 20, false);
					add_uvs(d, vertices, at + 24);
				}
				try {
					d.indices = read_indices(index_pool.sub(i_from, i_to - i_from), int64_t(count), size_t(n));
				} catch (const FormatError &) {
					d.indices.clear();  // d3sno warns and keeps the vertices
				}
				s.has_fat = true;
				s.fat = d;
				if (s.draws.empty()) {
					s.draws.push_back(std::move(d));
				}
			}
			v_run += n;
		}
		i_run += count;
	}
}

// --- looks and materials (d3sno's material.py) -------------------------------------------------

void material_block(const View &view, uint64_t position, bool ps3, MaterialLook &look) {
	uint64_t size = ps3 ? 72 : 104, list_at = ps3 ? 0x2C : 0x4C, width = ps3 ? 24 : 32;
	uint64_t animation_at = ps3 ? 0x04 : 0x08, handle_at = ps3 ? 0x14 : 0x18;
	view.need(position, size, "material block");
	Pair pair = view.pair(position + list_at);
	if (pair.size % width) {
		raise("texture list of " + std::to_string(pair.size) + " bytes");
	}
	view.pair_data(pair, "texture list");
	look.shader_map = view.i32(position);
	if (!ps3) {  // ambient +4, diffuse +0x14, specular +0x24, emissive +0x34, power +0x44
		for (int k = 0; k < 4; k++) {
			look.ambient[k] = view.f32(position + 0x04 + 4 * k);
			look.diffuse[k] = view.f32(position + 0x14 + 4 * k);
			look.specular[k] = view.f32(position + 0x24 + 4 * k);
			look.emissive[k] = view.f32(position + 0x34 + 4 * k);
		}
		look.power = view.f32(position + 0x44);
	} else {  // each colour 4 bytes RGBA and a scale: specular +0x14, emissive +0x1C, power +0x24
		for (int k = 0; k < 3; k++) {
			look.specular[k] = view.data[position + 0x14 + k] / 255.0f * view.f32(position + 0x18);
			look.emissive[k] = view.data[position + 0x1C + k] / 255.0f * view.f32(position + 0x20);
		}
		look.power = view.f32(position + 0x24);
	}
	for (uint64_t i = 0; i < pair.size / width; i++) {
		uint64_t at = pair.file_offset() + i * width;
		Pair anim_pair = view.pair(at + animation_at);
		View blob = view.pair_data(anim_pair, "texture animation");
		TextureSlot slot;
		slot.type = view.u32(at);
		slot.handle = view.i32(at + handle_at);
		TextureAnimation &a = slot.animation;
		if (anim_pair.size == 12) {
			a.kind = TextureAnimation::SCALE;
			a.scale[0] = blob.f32(4);
			a.scale[1] = blob.f32(8);
		} else if (anim_pair.size == 20 && blob.u32(0) == 2) {
			a.kind = TextureAnimation::SCROLL;
			for (int k = 0; k < 2; k++) {
				float s = blob.f32(4 + 4 * k);
				a.scale[k] = s > 0 ? s : 1.0f;
				a.speed[k] = blob.f32(12 + 4 * k);
			}
		} else if (anim_pair.size == 144) {
			a.kind = TextureAnimation::FULL;
			// the 4x4 matrix's diagonal words 1 and 6 tile U and V, only when both are above 0 (d3sno
			// 70_particles.md PA7)
			if (blob.f32(4) > 0 && blob.f32(24) > 0) {
				a.scale[0] = blob.f32(4);
				a.scale[1] = blob.f32(24);
			}
			for (int k = 0; k < 6; k++) {
				a.translation[k] = blob.f32(68 + 4 * k);
			}
			a.turn = blob.f32(96);
		}
		look.textures.push_back(slot);
	}
}

// The tag map a pair at `position` names (none: an empty pair); one that cannot be read changes nothing else.
void material_tags(const View &view, uint64_t position, MaterialLook &look) {
	try {
		Pair map = view.pair(position);
		if (map.size <= 4) {
			return;
		}
		view.pair_data(map, "material tags");
		std::vector<TagRecord> tags;
		read_tag_records(view, map.file_offset(), map.file_offset() + map.size, "material", false, tags);
		for (const TagRecord &t : tags) {
			if (t.tag == 0x30100 && t.type == TAG_FLOAT && t.as_float() > 0) {
				look.edge_power = t.as_float();
			}
			if (t.tag == 0x30300 && t.type != TAG_FLOAT) {
				look.fx[0] = float(t.value);
			}
			if (t.tag >= 0x30301 && t.tag <= 0x30303 && t.type == TAG_FLOAT) {
				look.fx[t.tag - 0x30300] = t.as_float();
			}
			if (t.tag == 0x30103 && t.type != TAG_FLOAT && t.value != 0) {
				look.fx_flags |= 1;
			}
			if (t.tag == 0x30102 && t.type == TAG_FLOAT) {
				look.normal_scale = t.as_float();
			}
			if (t.tag == 0x30405 && t.type == TAG_FLOAT) {
				look.flash_power = t.as_float();
			}
		}
	} catch (const FormatError &) {
	}
}

void read_materials(const View &view, bool ps3, Appearance &app) {
	uint64_t look_count_at = ps3 ? 0x188 : 0x178, material_count_at = ps3 ? 0x18C : 0x17C;
	uint64_t materials_at = ps3 ? 0x190 : 0x180, looks_at = ps3 ? 0x1A0 : 0x190;
	int32_t look_count = view.i32(look_count_at, "look count");
	int32_t material_count = view.i32(material_count_at, "material count");
	Pair looks_pair = view.pair(looks_at);
	if (look_count < 0 || int64_t(looks_pair.size) != int64_t(look_count) * 4) {
		raise("looks of " + std::to_string(looks_pair.size) + " bytes");
	}
	View looks = view.pair_data(looks_pair, "looks");
	uint64_t record = ps3 ? 20 : 24, look_size = ps3 ? 184 : 248, look_handle_at = ps3 ? 0x60 : 0x80;
	Pair pair = view.pair(materials_at);
	if (material_count < 0 || int64_t(pair.size) != int64_t(material_count) * int64_t(record)) {
		raise("materials of " + std::to_string(pair.size) + " bytes");
	}
	view.pair_data(pair, "materials");
	for (int32_t i = 0; i < look_count; i++) {
		app.looks.push_back(looks.u32(uint64_t(i) * 4));
	}
	for (int32_t i = 0; i < material_count; i++) {
		uint64_t at = pair.file_offset() + uint64_t(i) * record;
		Pair list = view.pair(at + 8);
		if (list.size % look_size) {
			raise("per-look list of " + std::to_string(list.size) + " bytes");
		}
		view.pair_data(list, "per-look list");
		Material m;
		for (uint64_t k = 0; k < list.size / look_size; k++) {
			uint64_t base = list.file_offset() + k * look_size;
			MaterialLook look;
			look.flags = view.u32(base);
			if (!ps3) {
				look.cloth = view.i32(base + 4);
			}
			material_block(view, base + 0x18, ps3, look);
			look.material_handle = view.i32(base + look_handle_at);
			if (!ps3) {
				material_tags(view, base + 8, look);
			}
			m.per_look.push_back(std::move(look));
		}
		m.hash = view.u32(at);
		app.materials.push_back(std::move(m));
	}
}

}  // namespace

bool parse_master_material(const uint8_t *data, size_t size, const std::string &build, MaterialLook &master) {
	try {
		bool ps3 = build == "ps3";
		View view{ data, size, build != "switch" };
		master = MaterialLook();
		master.edge_power = -1;  // none given: the look's stay
		master.flash_power = -1;
		master.normal_scale = -1;
		master.fx[0] = -1;
		material_block(view, 0x30, ps3, master);
		if (!ps3) {
			material_tags(view, 0x20, master);
		}
		return true;
	} catch (const FormatError &) {
		return false;
	}
}

void apply_master_material(const MaterialLook &master, MaterialLook &look) {
	const uint32_t OWN[] = { 2, 18, 19, 55, 58 };  // light map, a blend map, alpha, river mask, one more
	if (master.shader_map != -1) {
		look.shader_map = master.shader_map;
	}
	for (int k = 0; k < 4; k++) {
		look.ambient[k] = master.ambient[k];
		look.diffuse[k] = master.diffuse[k];
		look.specular[k] = master.specular[k];
		look.emissive[k] = master.emissive[k];
	}
	look.power = master.power;
	if (master.edge_power >= 0) {
		look.edge_power = master.edge_power;
	}
	if (master.fx[0] >= 0) {
		for (int k = 0; k < 4; k++) {
			look.fx[k] = master.fx[k];
		}
	}
	look.fx_flags |= master.fx_flags;
	if (master.normal_scale >= 0) {
		look.normal_scale = master.normal_scale;
	}
	if (master.flash_power >= 0) {
		look.flash_power = master.flash_power;
	}
	std::vector<TextureSlot> slots = master.textures;
	for (const TextureSlot &own : look.textures) {
		if (std::find(std::begin(OWN), std::end(OWN), own.type) == std::end(OWN)) {
			continue;
		}
		auto same = std::find_if(slots.begin(), slots.end(), [&](const TextureSlot &t) { return t.type == own.type; });
		if (same != slots.end()) {
			*same = own;
		} else {
			slots.push_back(own);
		}
	}
	look.textures = std::move(slots);
}

bool parse_appearance(const uint8_t *data, size_t size, const std::string &build, Appearance &app, std::string *error) {
	try {
		if (build != "ps3" && build != "switch" && build != "x360") {
			raise("unknown build " + build);
		}
		if (size < 0x1C) {
			raise("file of " + std::to_string(size) + " bytes is too short for an SNO header");
		}
		bool ps3 = build == "ps3";
		View view{ data, size, build != "switch" };
		if (view.u32(0) != SIGNATURE) {
			raise("bad SNO signature");
		}
		app = Appearance();
		app.build = build;
		app.version = view.u32(4);
		read_bones(view, ps3, app.bones);
		int32_t sub_count = view.i32(0x70, "sub-object count");
		int record = ps3 ? 308 : 240;
		View subs_raw = section(view, sub_count, view.pair(0x74), record, "sub-objects");
		read_hardpoints(view, app.hardpoints);
		int32_t extra_count = view.i32(0x88, "low-poly sub-object count");
		View extra_raw = section(view, extra_count, view.pair(0x8C), record, "low-poly sub-objects");
		if (ps3) {
			ps3_sub_objects(view, subs_raw, sub_count, app.bones.size(), 0, app.sub_objects);
			ps3_sub_objects(view, extra_raw, extra_count, app.bones.size(), 1, app.sub_objects);
			bool rigid = false, skinned = false;
			for (const SubObject &s : app.sub_objects) {
				for (const Draw &d : s.draws) {
					(d.skinned ? skinned : rigid) = true;
				}
			}
			if (rigid && skinned) {
				raise("rigid and skinned draws mixed in one file");
			}
			if (skinned && app.bones.empty()) {
				raise("skinned draws in a file without bones");
			}
		} else {
			uint64_t running = switch_sub_objects(view, subs_raw, sub_count, app.bones.size(), 0, 0, app.sub_objects,
					app.skipped);
			switch_sub_objects(view, extra_raw, extra_count, app.bones.size(), 1, running, app.sub_objects, app.skipped);
		}
		assign_fat(view, ps3, app.sub_objects);
		try {  // a mesh stays usable without its ragdoll
			read_ragdoll(view, ps3, app);
			app.ragdoll_read = true;
		} catch (const FormatError &) {
			for (Bone &b : app.bones) {
				b.shapes.clear();
				b.constraints.clear();
			}
			app.loop_constraints.clear();
		}
		try {  // a mesh stays usable without its materials (d3sno warns)
			read_materials(view, ps3, app);
			app.materials_read = true;
		} catch (const FormatError &) {
			app.looks.clear();
			app.materials.clear();
		}
		return true;
	} catch (const FormatError &e) {
		if (error) {
			*error = e.what();
		}
		app = Appearance();
		return false;
	}
}

}  // namespace d3
