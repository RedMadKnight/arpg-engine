#include "explosion.h"

#include "view.h"

namespace d3 {

namespace {

bin::View open(const uint8_t *data, size_t size, const std::string &build, size_t need, const char *what) {
	bin::View v{ data, size, build != "switch" };
	v.need(0, need, what);
	if (v.u32(0) != 0xDEADBEEF) {
		bin::raise("bad SNO signature");
	}
	return v;
}

}  // namespace

bool parse_explosion(const uint8_t *data, size_t size, const std::string &build, Explosion &out, std::string &error) {
	out = Explosion();
	try {
		bin::View v = open(data, size, build, 0x4C, "explosion record");
		out.type = v.i32(0x1C);
		out.flags = v.u32(0x20);
		for (int i = 0; i < 3; i++) {
			out.direction[i] = v.f32(0x24 + 4 * i);
		}
		out.magnitude = v.f32(0x30);
		out.min_radius = v.f32(0x34);
		out.delta_radius = v.f32(0x38);
		out.min_scale = v.f32(0x3C);
		out.delta_scale = v.f32(0x40);
		out.duration = v.i32(0x44);
		out.chance = v.f32(0x48);
		return true;
	} catch (const bin::FormatError &e) {
		error = e.what();
		return false;
	}
}

bool parse_shake(const uint8_t *data, size_t size, const std::string &build, Shake &out, std::string &error) {
	out = Shake();
	try {
		bool ps3 = build == "ps3";
		size_t path = ps3 ? 40 : 48, pair_at = ps3 ? 32 : 40;
		bin::View v = open(data, size, build, 0x30 + 8 * path, "shake record");
		out.flags = v.u32(0x1C);
		out.duration = v.i32(0x20);
		out.outro = v.i32(0x24);
		out.min_range = v.f32(0x28);
		out.max_range = v.f32(0x2C);
		for (int c = 0; c < 8; c++) {
			uint64_t p = 0x30 + path * uint64_t(c);
			ShakeCurve &curve = out.curves[c];
			curve.components = c < 2 ? 3 : 1;
			int32_t count = v.i32(p);
			curve.loop_start = v.f32(p + 4);
			curve.loop_end = v.f32(p + 8);
			curve.distribution = v.i32(p + 12);
			bin::Pair nodes = v.pair(p + pair_at);
			size_t node = curve.components == 3 ? 28 : 12;
			if (count < 0 || uint64_t(count) * node > nodes.size) {
				bin::raise("shake curve runs past its data");
			}
			v.need(nodes.file_offset(), uint64_t(count) * node, "shake nodes");
			for (int32_t i = 0; i < count; i++) {
				uint64_t n = nodes.file_offset() + node * uint64_t(i);
				ShakeCurve::Node k;
				int m = curve.components;
				for (int a = 0; a < m; a++) {
					k.min[a] = v.f32(n + 4 * a);
					k.max[a] = v.f32(n + 4 * (m + a));
				}
				k.time = v.f32(n + 8 * m);
				curve.nodes.push_back(k);
			}
		}
		return true;
	} catch (const bin::FormatError &e) {
		error = e.what();
		return false;
	}
}

}  // namespace d3
