#include "ui.h"

#include "view.h"

namespace d3 {

namespace {

const uint32_t SIGNATURE = 0xDEADBEEF;

bin::View open(const uint8_t *data, size_t size, const std::string &build, size_t need, const char *what) {
	bin::View v{ data, size, build != "switch" };
	v.need(0, need, what);
	if (v.u32(0) != SIGNATURE) {
		bin::raise("bad SNO signature");
	}
	return v;
}

uint64_t u64(const bin::View &v, uint64_t at) {
	uint64_t a = v.u32(at), b = v.u32(at + 4);
	return v.big ? (a << 32 | b) : (b << 32 | a);
}

// A text: a pair addressing its bytes, the terminating zero included.
std::string text(const bin::View &v, uint64_t at) {
	bin::Pair p = v.pair(at);
	if (p.size == 0) {
		return std::string();
	}
	v.need(p.file_offset(), p.size, "text");
	const char *s = reinterpret_cast<const char *>(v.data + p.file_offset());
	size_t n = 0;
	while (n < p.size && s[n] != 0) {
		n++;
	}
	return std::string(s, n);
}

// A list: count, then a pair to its elements (24 bytes on Switch and X360, 16 on PS3). Calls back
// with each element's position.
template <typename F>
void each(const bin::View &v, uint64_t at, size_t element, F &&f) {
	uint32_t count = v.u32(at);
	bin::Pair p = v.pair(at + 4);
	if (count == 0) {
		return;
	}
	if (uint64_t(count) * element > p.size) {
		bin::raise("list runs past its data");
	}
	v.need(p.file_offset(), uint64_t(count) * element, "list");
	for (uint32_t i = 0; i < count; i++) {
		f(p.file_offset() + uint64_t(i) * element);
	}
}

// UIDataElements: three lists (strings 24-byte elements, int32 and float 16-byte ones).
void attributes(const bin::View &v, uint64_t at, size_t list, UiAttributes &out) {
	each(v, at, 24, [&](uint64_t e) { out.strings[u64(v, e)] = text(v, e + 8); });
	each(v, at + list, 16, [&](uint64_t e) { out.ints[u64(v, e)] = v.i32(e + 8); });
	each(v, at + 2 * list, 16, [&](uint64_t e) { out.floats[u64(v, e)] = v.f32(e + 8); });
}

// Tegra block-linear (1 byte a texel): GOBs of 64 bytes x 8 rows, blocks of `block` GOBs high.
uint64_t block_linear(uint32_t x, uint32_t y, uint32_t gobs_per_row, uint32_t block) {
	uint32_t block_rows = 8 * block;
	uint64_t offset = uint64_t(y / block_rows) * gobs_per_row * block * 512;
	offset += uint64_t(x / 64) * block * 512;
	offset += uint64_t((y % block_rows) / 8) * 512;
	offset += ((x % 64) / 32) * 256 + ((y % 8) / 2) * 64 + ((x % 32) / 16) * 32 + (y % 2) * 16 + (x % 16);
	return offset;
}

}  // namespace

uint64_t ui_key(const std::string &text) {
	uint64_t h = 0xCBF29CE484222325ull;
	for (unsigned char c : text) {
		if (c >= 'A' && c <= 'Z') {
			c = c - 'A' + 'a';
		}
		h ^= c;
		h *= 0x100000001B3ull;
	}
	return h;
}

bool parse_ui(const uint8_t *data, size_t size, const std::string &build, UiDialog &out, std::string &error) {
	out = UiDialog();
	try {
		bool ps3 = build == "ps3";
		bin::View v = open(data, size, build, ps3 ? 0x88 : 0xC8, "dialog record");
		size_t list = ps3 ? 16 : 24;
		size_t control = ps3 ? 272 : 368, style = ps3 ? 112 : 160;
		size_t style_attrs = ps3 ? 0x18 : 24;
		uint64_t controls_at = 0x10 + (ps3 ? 0x10 : 0x10), styles_at = 0x10 + (ps3 ? 0x20 : 0x28);
		// a style's child specs: a list at style +96 (PS3 +0x48) of 112-byte specs (PS3 76): path pair,
		// then the attributes at +16
		size_t spec = ps3 ? 76 : 112;
		uint64_t specs_at = ps3 ? 0x48 : 96;
		auto specs = [&](uint64_t style_at, std::vector<UiChildSpec> &out_specs) {
			each(v, style_at + specs_at, spec, [&](uint64_t s) {
				UiChildSpec cs;
				cs.path = text(v, s);
				attributes(v, s + 16, list, cs.attributes);
				out_specs.push_back(std::move(cs));
			});
		};
		each(v, controls_at, control, [&](uint64_t c) {
			UiControl u;
			u.ordinal = v.i32(c);
			u.key = u64(v, c + 8);
			u.name = text(v, c + 0x10);
			u.parent_key = u64(v, c + 0x20);
			u.parent_path = text(v, c + 0x28);
			u.type = v.i32(c + 0x38);
			attributes(v, c + 0x40 + style_attrs, list, u.attributes);
			specs(c + 0x40, u.child_specs);
			if (!ps3) {  // tAnimationElements, +224: five lists
				UiAnimation &a = u.animation;
				each(v, c + 224, 8, [&](uint64_t e) { a.ints.emplace_back(v.f32(e), v.i32(e + 4)); });
				each(v, c + 248, 8, [&](uint64_t e) { a.floats.emplace_back(v.f32(e), v.f32(e + 4)); });
				each(v, c + 272, 12, [&](uint64_t e) { a.points.push_back({ v.f32(e), v.f32(e + 4), v.f32(e + 8) }); });
				each(v, c + 296, 40, [&](uint64_t e) {
					a.tracks.push_back({ text(v, e + 8), v.i32(e + 24), v.i32(e + 28), v.i32(e + 32) });
				});
				each(v, c + 320, 24, [&](uint64_t e) { a.bindings.push_back({ text(v, e), v.i32(e + 16), v.f32(e + 20) }); });
			}
			out.controls.push_back(std::move(u));
		});
		each(v, styles_at, style, [&](uint64_t s) {
			UiStyle u;
			u.name = text(v, s + 8);
			attributes(v, s + style_attrs, list, u.attributes);
			specs(s, u.child_specs);
			out.styles.push_back(std::move(u));
		});
		std::vector<UiControl> sorted(out.controls.size());
		bool dense = true;
		for (UiControl &c : out.controls) {
			if (c.ordinal < 0 || size_t(c.ordinal) >= sorted.size() || !sorted[c.ordinal].name.empty() || sorted[c.ordinal].key) {
				dense = false;
				break;
			}
			sorted[c.ordinal] = c;
		}
		if (dense) {
			out.controls = std::move(sorted);
		}
		return true;
	} catch (const bin::FormatError &e) {
		error = e.what();
		return false;
	}
}

bool parse_font(const uint8_t *data, size_t size, const std::string &build, Font &out, std::string &error) {
	out = Font();
	try {
		if (build == "ps3") {
			bin::raise("PS3 fonts are not read");
		}
		bool x360 = build != "switch";
		bin::View v = open(data, size, build, 0xE8, "font record");
		auto chars = [&](uint64_t at, size_t n) {
			const char *s = reinterpret_cast<const char *>(data + at);
			size_t k = 0;
			while (k < n && s[k] != 0) {
				k++;
			}
			return std::string(s, k);
		};
		out.face = chars(0x20, 64);
		out.original = chars(0x60, 64);
		out.line_gap_adjustment = v.f32(0xB0);
		out.space_scalar = v.f32(0xB4);
		bin::Pair textures = v.pair(0xB8);
		uint32_t texture_count = v.u32(0xC8), size_count = v.u32(0xCC);
		bin::Pair sizes = v.pair(0xD0);
		if (uint64_t(texture_count) * 40 > textures.size || uint64_t(size_count) * 88 > sizes.size) {
			bin::raise("font tables run past their data");
		}
		for (uint32_t i = 0; i < texture_count; i++) {
			uint64_t t = textures.file_offset() + 40 * uint64_t(i);
			FontAtlas a;
			a.resolution = v.u32(t);
			a.width = v.u32(t + 8);
			a.height = v.u32(t + 12);
			bin::Pair blob = v.pair(t + 16);
			uint32_t frames = v.u32(t + 28);
			bin::Pair fp = v.pair(t + 32);
			if (uint64_t(frames) * 16 > fp.size) {
				bin::raise("font frames run past their data");
			}
			for (uint32_t f = 0; f < frames * 4; f++) {
				a.frames.push_back(v.f32(fp.file_offset() + 4 * uint64_t(f)));
			}
			if (!x360 && a.width && a.height && a.width <= 4096 && a.height <= 4096) {
				// an NVN container: the texels from blob offset 512, block-linear, R8
				uint32_t gobs = (a.width + 63) / 64;
				uint32_t block = 1;
				while (block < 16 && 8 * block < a.height) {
					block *= 2;
				}
				uint32_t rows = (a.height + 8 * block - 1) / (8 * block) * 8 * block;
				uint64_t need = uint64_t(gobs) * 64 * rows;
				if (blob.size >= 512 + need) {
					const uint8_t *src = data + blob.file_offset() + 512;
					v.need(blob.file_offset() + 512, need, "font atlas");
					a.pixels.resize(size_t(a.width) * a.height);
					for (uint32_t y = 0; y < a.height; y++) {
						for (uint32_t x = 0; x < a.width; x++) {
							a.pixels[size_t(y) * a.width + x] = src[block_linear(x, y, gobs, block)];
						}
					}
				}
			}
			out.atlases.push_back(std::move(a));
		}
		for (uint32_t i = 0; i < size_count; i++) {
			uint64_t s = sizes.file_offset() + 88 * uint64_t(i);
			FontSize fs;
			auto fixed = [&](uint64_t at) { return v.i32(at) / 64.0f; };
			fs.height = fixed(s);
			fs.ascender = fixed(s + 8);
			fs.descender = fixed(s + 16);
			fs.line_gap = fixed(s + 20);
			fs.advance_y = fixed(s + 24);
			fs.resolution = v.u32(s + 32);
			uint32_t count = v.u32(s + 36);
			bin::Pair cp = v.pair(s + 40);
			uint32_t kern_count = v.u32(s + 56);
			bin::Pair kp = v.pair(s + 64);
			fs.icon_height = fixed(s + 80);
			fs.point_size = v.f32(s + 84);
			size_t g = x360 ? 16 : 24;
			if (uint64_t(count) * g > cp.size || uint64_t(kern_count) * 16 > kp.size) {
				bin::raise("glyph table runs past its data");
			}
			for (uint32_t k = 0; k < count; k++) {
				uint64_t e = cp.file_offset() + g * uint64_t(k);
				FontGlyph gl;
				gl.frame = v.i32(e + 4);
				if (x360) {
					v.need(e + 8, 8, "glyph");
					gl.bearing_x = int8_t(data[e + 8]);
					gl.bearing_y = int8_t(data[e + 9]);
					gl.height = int8_t(data[e + 10]);
					gl.advance = int8_t(data[e + 11]);
					gl.atlas = v.i16(e + 12);
					gl.code = v.u16(e + 14);
				} else {
					gl.bearing_x = v.i16(e + 8);
					gl.bearing_y = v.i16(e + 10);
					gl.height = v.i16(e + 12);
					gl.advance = v.i16(e + 14);
					gl.atlas = v.i16(e + 16);
					gl.code = v.u16(e + 18);
				}
				fs.glyphs.push_back(gl);
			}
			for (uint32_t k = 0; k < kern_count; k++) {
				uint64_t e = kp.file_offset() + 16 * uint64_t(k);
				fs.kernings.push_back({ v.u32(e), v.u32(e + 4), v.i32(e + 8) / 64.0f });
			}
			out.sizes.push_back(std::move(fs));
		}
		return true;
	} catch (const bin::FormatError &e) {
		error = e.what();
		return false;
	}
}

bool parse_anim2d(const uint8_t *data, size_t size, const std::string &build, Anim2D &out, std::string &error) {
	out = Anim2D();
	try {
		bin::View v = open(data, size, build, 0x48, "Anim2D record");
		out.collection = v.i32(0x20);
		out.mode = v.i32(0x24);
		out.rate = v.f32(0x28);
		uint32_t count = v.u32(0x3C);
		bin::Pair frames = v.pair(0x40);
		if (uint64_t(count) * 68 > frames.size) {
			bin::raise("Anim2D frames run past their data");
		}
		v.need(frames.file_offset(), uint64_t(count) * 68, "Anim2D frames");
		for (uint32_t i = 0; i < count; i++) {
			uint64_t f = frames.file_offset() + 68 * uint64_t(i);
			Anim2D::Frame fr;
			const char *s = reinterpret_cast<const char *>(data + f);
			size_t n = 0;
			while (n < 64 && s[n] != 0) {
				n++;
			}
			fr.name.assign(s, n);
			for (int k = 0; k < 4; k++) {
				fr.rgba[k] = data[f + 64 + k];
			}
			out.frames.push_back(std::move(fr));
		}
		return true;
	} catch (const bin::FormatError &e) {
		error = e.what();
		return false;
	}
}

}  // namespace d3
