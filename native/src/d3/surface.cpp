#include "surface.h"

#include <cstring>

#include "view.h"

namespace d3 {

namespace {

const uint32_t SIGNATURE = 0xDEADBEEF;

// A tag map: u32 count, then count entries of 12 bytes {u32 value type (0 int, 1 float, 2 SNO), u32
// key, 4-byte value}. Calls back with (key, the value's position).
template <typename F>
void each_tag(const bin::View &v, uint64_t at, F &&f) {
	uint32_t count = v.u32(at, "tag map");
	if (count > 4096) {
		bin::raise("tag map too long");
	}
	v.need(at + 4, uint64_t(count) * 12, "tag map");
	for (uint32_t i = 0; i < count; i++) {
		uint64_t e = at + 4 + uint64_t(i) * 12;
		f(v.u32(e + 4), e + 8);
	}
}

}  // namespace

bool parse_surface(const uint8_t *data, size_t size, const std::string &build, Surface &out, std::string &error) {
	out = Surface();
	try {
		bin::View v{ data, size, build != "switch" };
		v.need(0, 0x30, "surface record");
		if (v.u32(0) != SIGNATURE) {
			bin::raise("bad SNO signature");
		}
		out.type = v.i32(0x24);
		bin::Pair tags = v.pair(0x28);  // the tag map (Switch/X360 at 0x38, PS3 0x34)
		if (tags.size >= 4) {
			each_tag(v, tags.file_offset(), [&](uint32_t key, uint64_t at) {
				int32_t sno = v.i32(at);
				switch (key) {
					case 0x50000: out.splash = sno; break;
					case 0x50001: out.ripple = sno; break;
					case 0x50004: out.footstep = sno; break;
					case 0x50005: out.footprint = sno; break;
					default: break;
				}
			});
		}
		return true;
	} catch (const bin::FormatError &e) {
		error = e.what();
		return false;
	}
}

bool parse_scene_material(const uint8_t *data, size_t size, const std::string &build, SceneMaterial &out,
		std::string &error) {
	out = SceneMaterial();
	try {
		bool ps3 = build == "ps3";
		bin::View v{ data, size, build != "switch" };
		v.need(0, ps3 ? 0x78 : 0x98, "material record");
		if (v.u32(0) != SIGNATURE) {
			bin::raise("bad SNO signature");
		}
		out.shader_map = v.i32(0x30);
		float *colours[4] = { out.ambient, out.diffuse, out.specular, out.emissive };
		for (int c = 0; c < 4; c++) {
			if (ps3) {  // 4 bytes RGBA (0..255, in file order), then an intensity folded into r, g, b
				uint64_t at = 0x34 + 8 * uint64_t(c);
				v.need(at, 8, "colour");
				float k = v.f32(at + 4);
				for (int i = 0; i < 4; i++) {
					colours[c][i] = data[at + i] / 255.0f * (i < 3 ? k : 1.0f);
				}
			} else {
				for (int i = 0; i < 4; i++) {
					colours[c][i] = v.f32(0x34 + 16 * uint64_t(c) + 4 * uint64_t(i));
				}
			}
		}
		out.power = v.f32(ps3 ? 0x54 : 0x74);
		out.sort = v.i32(ps3 ? 0x58 : 0x78);
		bin::Pair list = v.pair(ps3 ? 0x5C : 0x7C);
		size_t entry = ps3 ? 24 : 32, tex_at = ps3 ? 0x14 : 0x18;
		for (uint64_t at = list.file_offset(); at + entry <= list.file_offset() + list.size; at += entry) {
			MaterialTexture t;
			t.slot = v.i32(at);
			t.texture = v.i32(at + tex_at);
			out.textures.push_back(t);
		}
		bin::Pair tags = v.pair(0x20);
		if (tags.size >= 4) {
			each_tag(v, tags.file_offset(), [&](uint32_t key, uint64_t at) {
				if (key >= 0x30400 && key <= 0x30404) {
					out.surface_layers[key - 0x30400] = v.i32(at);
				} else if (key >= 0x30200 && key <= 0x30204) {
					out.clutter_layers[key - 0x30200] = v.i32(at);
				} else if (key == 0x30104) {
					out.non_walkable = v.i32(at) != 0;
				} else if (key == 0x30102) {
					out.normal_scale = v.f32(at);
				}
			});
		}
		return true;
	} catch (const bin::FormatError &e) {
		error = e.what();
		return false;
	}
}

}  // namespace d3
