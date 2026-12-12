#include "cloth_trail.h"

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

// A curve: node count +0, loop points +4/+8, its node pair at `pair_at`; 12-byte nodes (min, max,
// time), colours as four bytes r, g, b, a.
void curve(const bin::View &v, uint64_t at, uint64_t pair_at, bool color, TrailCurve &out) {
	out.color = color;
	int32_t count = v.i32(at);
	out.loop_start = v.f32(at + 4);
	out.loop_end = v.f32(at + 8);
	bin::Pair p = v.pair(at + pair_at);
	if (count < 0 || uint64_t(count) * 12 > p.size) {
		bin::raise("trail curve runs past its data");
	}
	v.need(p.file_offset(), uint64_t(count) * 12, "trail curve");
	for (int32_t i = 0; i < count; i++) {
		uint64_t n = p.file_offset() + 12 * uint64_t(i);
		TrailCurve::Node k;
		if (color) {
			for (int c = 0; c < 4; c++) {
				k.min[c] = v.data[n + c] / 255.0f;
				k.max[c] = v.data[n + 4 + c] / 255.0f;
			}
		} else {
			k.min[0] = v.f32(n);
			k.max[0] = v.f32(n + 4);
		}
		k.time = v.f32(n + 8);
		out.nodes.push_back(k);
	}
}

}  // namespace

bool parse_cloth(const uint8_t *data, size_t size, const std::string &build, Cloth &out, std::string &error) {
	out = Cloth();
	try {
		bool ps3 = build == "ps3";
		bin::View v = open(data, size, build, ps3 ? 0x64 : 0x74, "cloth record");
		out.flags = v.u32(0x1C);
		out.pre_steps = v.i32(0x20);
		out.density = v.f32(0x24);
		out.from_parent = v.f32(0x28);
		out.stretching = v.f32(0x2C);
		out.horizontal = v.f32(0x30);
		out.bending = v.f32(0x34);
		out.explosion = v.f32(0x38);
		out.wind = v.f32(0x3C);
		out.buoyancy = v.f32(0x40);
		out.stability = v.f32(0x44);
		out.damping = v.f32(0x48);
		out.friction = v.f32(0x4C);
		for (int i = 0; i < 4; i++) {
			out.planes[i] = v.i32(0x50 + 4 * i);
		}
		if (!ps3) {
			out.wind_type = v.i32(0x64);
			for (int i = 0; i < 3; i++) {
				out.local_wind[i] = v.f32(0x68 + 4 * i);
			}
		}
		return true;
	} catch (const bin::FormatError &e) {
		error = e.what();
		return false;
	}
}

bool parse_trail(const uint8_t *data, size_t size, const std::string &build, Trail &out, std::string &error) {
	out = Trail();
	try {
		bool ps3 = build == "ps3";
		bin::View v = open(data, size, build, ps3 ? 0x128 : 0x168, "trail record");
		out.flags = v.u32(0x1C);
		out.length = v.i32(0x20);
		out.length_delta = v.i32(0x24);
		out.duration = v.i32(0x28);
		out.duration_delta = v.i32(0x2C);
		out.outro = v.i32(0x30);
		out.outro_delta = v.i32(0x34);
		uint64_t step = ps3 ? 40 : 48, pair_at = ps3 ? 0x20 : 0x28;
		curve(v, 0x38, pair_at, true, out.color_over_time);
		curve(v, 0x38 + step, pair_at, true, out.color_over_length);
		curve(v, 0x38 + 2 * step, pair_at, false, out.alpha);
		curve(v, 0x38 + 3 * step, pair_at, false, out.alpha_over_length);
		out.type = v.i32(ps3 ? 0xD8 : 0xF8);
		out.circle_segments = v.i32(ps3 ? 0xDC : 0xFC);
		out.shader_map = v.i32(ps3 ? 0xE0 : 0x100);
		out.sort = v.i32(ps3 ? 0x108 : 0x148);
		bin::Pair list = v.pair(ps3 ? 0x10C : 0x14C);
		size_t entry = ps3 ? 24 : 32;
		uint64_t anim_at = ps3 ? 4 : 8, tex_at = ps3 ? 20 : 0x18;
		v.need(list.file_offset(), list.size, "trail textures");
		for (uint64_t at = list.file_offset(); at + entry <= list.file_offset() + list.size; at += entry) {
			TrailTexture t;
			t.slot = v.i32(at);
			t.texture = v.i32(at + tex_at);
			bin::Pair block = v.pair(at + anim_at);
			if (block.size >= 144) {
				v.need(block.file_offset(), 144, "texture animation");
				uint64_t b = block.file_offset();
				t.tiling[0] = v.f32(b + 4 * 1);
				t.tiling[1] = v.f32(b + 4 * 6);
				// the scroll's low (u, v) at words 18-19 and its high at 21-22 (one of them is mostly 0:
				// the other then; else their middle)
				auto either = [](float lo, float hi) { return lo == 0 ? hi : hi == 0 ? lo : (lo + hi) * 0.5f; };
				t.scroll[0] = either(v.f32(b + 4 * 18), v.f32(b + 4 * 21));
				t.scroll[1] = either(v.f32(b + 4 * 19), v.f32(b + 4 * 22));
			} else if (block.size >= 20) {
				v.need(block.file_offset(), 20, "texture animation");
				uint64_t b = block.file_offset();
				t.tiling[0] = v.f32(b + 4);
				t.tiling[1] = v.f32(b + 8);
				t.scroll[0] = v.f32(b + 12);
				t.scroll[1] = v.f32(b + 16);
			}
			out.textures.push_back(t);
		}
		return true;
	} catch (const bin::FormatError &e) {
		error = e.what();
		return false;
	}
}

}  // namespace d3
