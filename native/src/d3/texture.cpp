#include <cstring>
#include "texture.h"

#include <algorithm>

namespace d3 {

namespace {

const size_t PAYLOAD_AT = 0x40;
const int MAX_MIPS = 17;
const uint32_t NV_TARGET_2D = 1, NV_TARGET_3D = 2, NV_TARGET_CUBE = 8;
const uint32_t NV_3D_LAYOUT = 0x40, NV_3D_DEPTH = 16;

enum Kind { DXT1, DXT3, DXT5, ARGB8888, ARGB1555, L8, A8, UNKNOWN };

struct Format {
	Kind kind;
	uint32_t bpp;  // bytes per element
	uint32_t nv;   // the Switch container's pixel format
};

Format format_of(uint32_t code) {
	switch (code) {
		case 9:
		case 10:
			return { DXT1, 8, 66 };
		case 11:
			return { DXT3, 16, 67 };
		case 12:
		case 43:
			return { DXT5, 16, 68 };
		case 0:
			return { ARGB8888, 4, 37 };
		case 4:
			return { ARGB1555, 2, 59 };
		case 7:
			return { L8, 1, 1 };
		case 23:
			return { A8, 1, 1 };
		default:
			return { UNKNOWN, 0, 0 };
	}
}

bool is_dxt(Kind k) { return k == DXT1 || k == DXT3 || k == DXT5; }

struct View {
	const uint8_t *data;
	size_t size;
	bool big;
	uint32_t u32(size_t pos) const {
		const uint8_t *p = data + pos;
		return big ? uint32_t(p[0]) << 24 | uint32_t(p[1]) << 16 | uint32_t(p[2]) << 8 | p[3]
				   : uint32_t(p[3]) << 24 | uint32_t(p[2]) << 16 | uint32_t(p[1]) << 8 | p[0];
	}
	uint64_t u64le(size_t pos) const {
		uint64_t v = 0;
		for (int i = 7; i >= 0; i--) {
			v = v << 8 | data[pos + i];
		}
		return v;
	}
};

bool fail(std::string &error, const std::string &message) {
	error = message;
	return false;
}

// One "HBvN" block of the Switch container: where its data starts and how long it is.
bool nv_block(const View &v, size_t pos, uint32_t wanted, size_t &start, size_t &size, std::string &error) {
	static const uint8_t magic[4] = { 0x48, 0x42, 0x76, 0x4E };
	if (pos + 40 > v.size || !std::equal(magic, magic + 4, v.data + pos)) {
		return fail(error, "expected a block header");
	}
	uint32_t header = v.u32(pos + 4);
	uint64_t data_size = v.u64le(pos + 8);
	uint64_t data_offset = v.u64le(pos + 16);
	uint32_t kind = v.u32(pos + 24);
	if (header != 36) {
		return fail(error, "block header size " + std::to_string(header));
	}
	if (kind != wanted) {
		return fail(error, "block type " + std::to_string(kind) + ", expected " + std::to_string(wanted));
	}
	if (pos + data_offset + data_size > v.size) {
		return fail(error, "block data: data too short");
	}
	start = size_t(pos + data_offset);
	size = size_t(data_size);
	return true;
}

bool parse_nv(Texture &tex, std::string &error) {
	View v{ tex.payload, tex.payload_size, false };
	static const uint8_t magic[4] = { 0x44, 0x46, 0x76, 0x4E };
	if (v.size < 16 || !std::equal(magic, magic + 4, v.data)) {
		return fail(error, "payload lacks the container header");
	}
	if (v.u32(4) != 16 || v.u32(8) != 1 || v.u32(12) != 1) {
		return fail(error, "unexpected container header");
	}
	size_t info_at, info_size;
	if (!nv_block(v, 16, 2, info_at, info_size, error)) {
		return false;
	}
	if (info_size != 120) {
		return fail(error, "texture info of " + std::to_string(info_size) + " bytes");
	}
	uint64_t data_size = v.u64le(info_at);
	uint32_t nv_width = v.u32(info_at + 12), nv_height = v.u32(info_at + 16), nv_depth = v.u32(info_at + 20);
	tex.nv_target = v.u32(info_at + 24);
	uint32_t pixel_format = v.u32(info_at + 28);
	tex.nv_mip_count = v.u32(info_at + 32);
	tex.nv_slice_size = v.u32(info_at + 36);
	for (int i = 0; i < MAX_MIPS; i++) {
		tex.nv_mip_offsets[i] = v.u32(info_at + 0x28 + 4 * i);
	}
	tex.nv_layout = v.u32(info_at + 0x6C);
	size_t image_at, image_size;
	if (!nv_block(v, info_at + 120, 3, image_at, image_size, error)) {
		return false;
	}
	size_t end_at, end_size;
	if (!nv_block(v, size_t(image_at + data_size), 5, end_at, end_size, error)) {
		return false;
	}
	tex.nv_image_offset = image_at;
	tex.nv_image_size = image_size;
	// the checks of d3sno's _check_nv that raise
	if (tex.nv_target != NV_TARGET_2D && tex.nv_target != NV_TARGET_3D && tex.nv_target != NV_TARGET_CUBE) {
		return fail(error, "texture target " + std::to_string(tex.nv_target));
	}
	if (tex.nv_target != NV_TARGET_3D && tex.nv_layout > 8) {
		return fail(error, "layout word " + std::to_string(tex.nv_layout));
	}
	if (tex.nv_target == NV_TARGET_3D && tex.nv_layout != NV_3D_LAYOUT) {
		return fail(error, "3D layout word " + std::to_string(tex.nv_layout));
	}
	if (nv_width != tex.width || nv_height != tex.height || nv_depth != tex.depth) {
		return fail(error, "container size differs from the header");
	}
	if (format_of(tex.format).nv != pixel_format) {
		return fail(error, "container format " + std::to_string(pixel_format) + " with format " +
						std::to_string(tex.format));
	}
	return true;
}

void element_grid(const Texture &tex, int level, uint32_t &wb, uint32_t &hb) {
	wb = tex.level_width(level);
	hb = tex.level_height(level);
	if (is_dxt(format_of(tex.format).kind)) {
		wb = (wb + 3) / 4;
		hb = (hb + 3) / 4;
	}
}

uint32_t level_block_height(const Texture &tex, uint32_t hb) {
	uint32_t bh = 1u << tex.nv_layout;
	while (bh > 1 && hb <= (bh / 2) * 8) {
		bh /= 2;
	}
	return bh;
}

uint64_t ps3_level_bytes(const Texture &tex, int level) {
	uint32_t wb, hb;
	element_grid(tex, level, wb, hb);
	return uint64_t(wb) * hb * format_of(tex.format).bpp * tex.level_depth(level);
}

bool ps3_offsets(const Texture &tex, int level, int face, int z, std::vector<size_t> &out, std::string &error) {
	uint64_t chain = 0, before = 0;
	for (int m = 0; m < tex.levels(); m++) {
		chain += ps3_level_bytes(tex, m);
		if (m < level) {
			before += ps3_level_bytes(tex, m);
		}
	}
	uint64_t stride = (chain + 127) & ~uint64_t(127);
	uint64_t start = uint64_t(face) * stride + before;
	uint64_t size = ps3_level_bytes(tex, level);
	if (start + size > tex.payload_size) {
		return fail(error, "level " + std::to_string(level) + " runs past the payload");
	}
	Format f = format_of(tex.format);
	if (tex.depth == 1) {
		for (uint64_t at = start; at < start + size; at += f.bpp) {
			out.push_back(size_t(at));
		}
		return true;
	}
	if (f.kind != ARGB8888) {
		return fail(error, "volume in format " + std::to_string(tex.format));
	}
	uint32_t sizes[3] = { tex.level_width(level), tex.level_height(level), tex.level_depth(level) };
	std::vector<uint32_t> tables[3];
	for (int a = 0; a < 3; a++) {
		tables[a].assign(sizes[a], 0);
	}
	int out_bit = 0;
	for (int bit = 0; bit < 32; bit++) {
		for (int a = 0; a < 3; a++) {
			if ((uint64_t(1) << bit) < sizes[a]) {
				for (uint32_t value = 0; value < sizes[a]; value++) {
					if (value >> bit & 1) {
						tables[a][value] |= 1u << out_bit;
					}
				}
				out_bit++;
			}
		}
	}
	for (uint32_t y = 0; y < sizes[1]; y++) {
		uint32_t row = tables[1][y] | tables[2][uint32_t(z)];
		for (uint32_t x = 0; x < sizes[0]; x++) {
			uint64_t at = start + uint64_t(tables[0][x] | row) * 4;
			if (at + 4 > start + size) {
				return fail(error, "Morton address past the level");
			}
			out.push_back(size_t(at));
		}
	}
	return true;
}

bool switch_offsets(const Texture &tex, int level, int face, int z, std::vector<size_t> &out, std::string &error) {
	if (level >= std::min<int>(int(tex.nv_mip_count), MAX_MIPS)) {
		return fail(error, "no level " + std::to_string(level) + " in the container");
	}
	uint32_t bpp = format_of(tex.format).bpp;
	uint32_t wb, hb;
	element_grid(tex, level, wb, hb);
	if (uint64_t(wb) * hb * bpp > tex.nv_image_size) {
		return fail(error, "level " + std::to_string(level) + " is larger than the image data");
	}
	bool is_3d = tex.nv_target == NV_TARGET_3D;
	uint32_t bh = is_3d ? 1 : level_block_height(tex, hb);
	uint64_t gob_width = (uint64_t(wb) * bpp + 63) / 64;
	uint64_t rows = (hb + 7) / 8;
	uint64_t base = tex.nv_mip_offsets[level] + (is_3d ? 0 : uint64_t(face) * tex.nv_slice_size);
	int64_t limit = int64_t(tex.nv_image_size) - int64_t(bpp);
	std::vector<std::pair<uint64_t, uint64_t>> x_part(wb);
	for (uint32_t x = 0; x < wb; x++) {
		uint64_t xb = uint64_t(x) * bpp;
		x_part[x] = { xb / 64, (xb % 64 / 32) * 256 + (xb % 32 / 16) * 32 + xb % 16 };
	}
	out.reserve(size_t(wb) * hb);
	for (uint32_t y = 0; y < hb; y++) {
		uint64_t row = y / (8 * bh), gob_y = y / 8 % bh, y_in = (y % 8 / 2) * 64 + (y % 2) * 16;
		for (uint32_t x = 0; x < wb; x++) {
			uint64_t gob_x = x_part[x].first, x_in = x_part[x].second, at;
			if (is_3d) {
				uint64_t gob = (uint64_t(z) / NV_3D_DEPTH * rows + row) * gob_width + gob_x;
				at = base + (gob * NV_3D_DEPTH + uint64_t(z) % NV_3D_DEPTH) * 512 + y_in + x_in;
			} else {
				at = base + ((row * gob_width + gob_x) * bh + gob_y) * 512 + y_in + x_in;
			}
			if (int64_t(at) > limit) {
				return fail(error, "block-linear address past the image data");
			}
			out.push_back(size_t(tex.nv_image_offset + at));
		}
	}
	return true;
}

// --- x360 ---------------------------------------------------------------------------------------

uint64_t round_up(uint64_t v, uint64_t step) { return (v + step - 1) / step * step; }

int ceil_log2(uint64_t v) {
	int n = 0;
	v = v ? v - 1 : 0;
	while (v) {
		n++;
		v >>= 1;
	}
	return n;
}

int log2_exact(uint32_t v) {
	int n = 0;
	while ((1u << n) < v) {
		n++;
	}
	return n;
}

uint64_t tiled_element(uint64_t x, uint64_t y, uint64_t pitch, uint32_t bpe) {
	int b = log2_exact(bpe);
	uint64_t macro = ((x >> 5) + (y >> 5) * (pitch >> 5)) << (b + 7);
	uint64_t micro = ((x & 7) + ((y & 6) << 2)) << b;
	uint64_t t = macro + ((micro & ~uint64_t(15)) << 1) + (micro & 15) + ((y & 8) << (3 + b)) + ((y & 1) << 4);
	uint64_t u = ((t & ~uint64_t(511)) << 3) + ((t & 448) << 2) + (t & 63) + ((y & 16) << 7) +
			(((((y & 8) >> 2) + (x >> 3)) & 3) << 6);
	return u >> b;
}

uint32_t volume_element(uint32_t x, uint32_t y, uint32_t z) {
	auto bit = [&](char axis, int i) -> uint32_t {
		uint32_t v = axis == 'x' ? x : axis == 'y' ? y : z;
		return (v >> i) & 1;
	};
	// element-index bit -> the coordinate bits xored into it
	uint32_t bits[18] = {
		bit('x', 0), bit('x', 1), bit('y', 0), bit('x', 2), bit('x', 3), bit('x', 4) ^ bit('y', 3) ^ bit('z', 2),
		bit('y', 1), bit('y', 2), bit('z', 0), bit('y', 3) ^ bit('z', 2), bit('z', 1), bit('x', 5),
		bit('y', 4), bit('y', 5), bit('z', 2), bit('z', 3), bit('z', 4), bit('z', 5)
	};
	uint32_t e = 0;
	for (int i = 0; i < 18; i++) {
		e |= bits[i] << i;
	}
	return e;
}

bool x360_offsets(const Texture &tex, int level, int face, int z, std::vector<size_t> &out, std::string &error) {
	Format f = format_of(tex.format);
	bool dxt = is_dxt(f.kind);
	if (tex.depth != 1) {
		if (!(f.kind == ARGB8888 && tex.width == 64 && tex.height == 64 && tex.depth == 64 && tex.levels() == 1 &&
					tex.faces == 1)) {
			return fail(error, "x360 volume: only 64 x 64 x 64 ARGB8888 with one level is known");
		}
		if (tex.payload_size < 64u * 64 * 64 * 4) {
			return fail(error, "volume payload is short");
		}
		for (uint32_t y = 0; y < 64; y++) {
			for (uint32_t x = 0; x < 64; x++) {
				out.push_back(size_t(volume_element(x, y, uint32_t(z))) * 4);
			}
		}
		return true;
	}
	auto elements = [&](uint64_t w, uint64_t h, uint64_t &we, uint64_t &he) {
		we = dxt ? (w + 3) / 4 : w;
		he = dxt ? (h + 3) / 4 : h;
	};
	auto surface_bytes = [&](uint64_t w, uint64_t h) {
		uint64_t we, he;
		elements(w, h, we, he);
		return round_up(round_up(we, 32) * round_up(he, 32) * f.bpp, 4096);
	};
	int levels = tex.levels();
	int packed_from = -1;
	if (levels > 1) {
		for (int l = 0; l < levels; l++) {
			if (std::min(tex.level_width(l), tex.level_height(l)) <= 16) {
				packed_from = l;
				break;
			}
		}
	}
	// walk the layout up to the wanted surface; the whole size is checked against the payload
	uint64_t offset = 0, found_offset = 0, found_pitch = 0, ox = 0, oy = 0;
	bool found = false;
	int own = packed_from < 0 ? levels : packed_from;
	for (int l = 0; l < own; l++) {
		uint64_t w = tex.level_width(l), h = tex.level_height(l), we, he;
		elements(w, h, we, he);
		for (uint32_t fc = 0; fc < tex.faces; fc++) {
			if (l == level && int(fc) == face) {
				found = true;
				found_offset = offset;
				found_pitch = round_up(we, 32);
			}
			offset += surface_bytes(w, h);
		}
	}
	if (packed_from >= 0) {
		uint64_t fw = tex.level_width(packed_from), fh = tex.level_height(packed_from), we, he;
		elements(fw, fh, we, he);
		uint64_t size = surface_bytes(fw, fh);
		bool wide = ceil_log2(fw) > ceil_log2(fh);
		uint64_t longer = uint64_t(1) << ceil_log2(std::max<uint64_t>(std::max(fw, fh), 1));
		uint64_t divisor = dxt ? 4 : 1;
		for (uint32_t fc = 0; fc < tex.faces; fc++) {
			for (int l = packed_from; l < levels; l++) {
				int p = l - packed_from;
				uint64_t tx, ty;
				if (p < 3) {
					tx = wide ? 0 : (16u >> p);
					ty = wide ? (16u >> p) : 0;
				} else {
					uint64_t step = longer >> (p - 2);
					tx = wide ? step : 0;
					ty = wide ? 0 : step;
				}
				if (l == level && int(fc) == face) {
					found = true;
					found_offset = offset;
					found_pitch = round_up(we, 32);
					ox = tx / divisor;
					oy = ty / divisor;
				}
			}
			offset += size;
		}
	}
	if (tex.payload_size < offset) {
		return fail(error, "payload of " + std::to_string(tex.payload_size) + " bytes, the x360 layout needs " +
						std::to_string(offset));
	}
	if (!found) {
		return fail(error, "no level " + std::to_string(level) + ", face " + std::to_string(face));
	}
	uint64_t we, he;
	elements(tex.level_width(level), tex.level_height(level), we, he);
	for (uint64_t y = 0; y < he; y++) {
		for (uint64_t x = 0; x < we; x++) {
			out.push_back(size_t(found_offset + tiled_element(x + ox, y + oy, found_pitch, f.bpp) * f.bpp));
		}
	}
	return true;
}

// --- pixels --------------------------------------------------------------------------------------

void rgb565(uint32_t v, uint8_t *c) {
	uint32_t r = v >> 11 & 31, g = v >> 5 & 63, b = v & 31;
	c[0] = uint8_t(r << 3 | r >> 2);
	c[1] = uint8_t(g << 2 | g >> 4);
	c[2] = uint8_t(b << 3 | b >> 2);
}

void decode_dxt(const std::vector<uint8_t> &raw, uint32_t width, uint32_t height, Kind kind, std::vector<uint8_t> &out) {
	uint32_t wb = (width + 3) / 4, hb = (height + 3) / 4;
	size_t block = kind == DXT1 ? 8 : 16;
	out.assign(size_t(width) * height * 4, 0);
	for (uint32_t by = 0; by < hb; by++) {
		uint32_t rows = std::min<uint32_t>(4, height - by * 4);
		for (uint32_t bx = 0; bx < wb; bx++) {
			const uint8_t *at = raw.data() + (size_t(by) * wb + bx) * block;
			const uint8_t *col = at + (block - 8);
			uint32_t c0 = col[0] | col[1] << 8, c1 = col[2] | col[3] << 8;
			uint32_t bits = uint32_t(col[4]) | uint32_t(col[5]) << 8 | uint32_t(col[6]) << 16 | uint32_t(col[7]) << 24;
			uint8_t pal[4][4];
			uint8_t a[3], b[3];
			rgb565(c0, a);
			rgb565(c1, b);
			bool three = kind == DXT1 && c0 <= c1;
			for (int i = 0; i < 3; i++) {
				pal[0][i] = a[i];
				pal[1][i] = b[i];
				if (three) {
					pal[2][i] = uint8_t((a[i] + b[i]) / 2);
					pal[3][i] = 0;
				} else {
					pal[2][i] = uint8_t((2 * a[i] + b[i]) / 3);
					pal[3][i] = uint8_t((a[i] + 2 * b[i]) / 3);
				}
			}
			pal[0][3] = pal[1][3] = pal[2][3] = 255;
			pal[3][3] = three ? 0 : 255;
			uint8_t px[16][4];
			for (int i = 0; i < 16; i++) {
				std::copy(pal[bits >> (2 * i) & 3], pal[bits >> (2 * i) & 3] + 4, px[i]);
			}
			if (kind == DXT3) {
				uint64_t alpha = 0;
				for (int i = 7; i >= 0; i--) {
					alpha = alpha << 8 | at[i];
				}
				for (int i = 0; i < 16; i++) {
					px[i][3] = uint8_t((alpha >> (4 * i) & 15) * 17);
				}
			} else if (kind == DXT5) {
				uint32_t a0 = at[0], a1 = at[1], al[8] = { a0, a1 };
				if (a0 > a1) {
					for (int i = 1; i < 7; i++) {
						al[i + 1] = ((7 - i) * a0 + i * a1) / 7;
					}
				} else {
					for (int i = 1; i < 5; i++) {
						al[i + 1] = ((5 - i) * a0 + i * a1) / 5;
					}
					al[6] = 0;
					al[7] = 255;
				}
				uint64_t codes = 0;
				for (int i = 7; i >= 2; i--) {
					codes = codes << 8 | at[i];
				}
				for (int i = 0; i < 16; i++) {
					px[i][3] = uint8_t(al[codes >> (3 * i) & 7]);
				}
			}
			uint32_t columns = std::min<uint32_t>(4, width - bx * 4);
			for (uint32_t py = 0; py < rows; py++) {
				uint8_t *target = out.data() + ((size_t(by) * 4 + py) * width + size_t(bx) * 4) * 4;
				for (uint32_t c = 0; c < columns; c++) {
					std::copy(px[py * 4 + c], px[py * 4 + c] + 4, target + c * 4);
				}
			}
		}
	}
}

void decode_elements(Kind kind, bool ps3_rules, bool switch_argb, const std::vector<uint8_t> &raw, uint32_t width,
		uint32_t height, std::vector<uint8_t> &out) {
	size_t count = size_t(width) * height;
	if (is_dxt(kind)) {
		decode_dxt(raw, width, height, kind, out);
		return;
	}
	out.assign(count * 4, 0);
	if (kind == ARGB1555) {
		for (size_t i = 0; i < count; i++) {
			uint32_t w = ps3_rules ? uint32_t(raw[2 * i]) << 8 | raw[2 * i + 1] : uint32_t(raw[2 * i + 1]) << 8 | raw[2 * i];
			auto e5 = [](uint32_t v) { return uint8_t(v << 3 | v >> 2); };
			uint8_t first = e5(w >> 10 & 31), middle = e5(w >> 5 & 31), last = e5(w & 31);
			out[4 * i] = ps3_rules ? first : last;
			out[4 * i + 1] = middle;
			out[4 * i + 2] = ps3_rules ? last : first;
			out[4 * i + 3] = (w >> 15) ? 255 : 0;
		}
	} else if (kind == ARGB8888) {
		if (switch_argb) {
			std::copy(raw.begin(), raw.begin() + int64_t(count * 4), out.begin());
			return;
		}
		for (size_t i = 0; i < count; i++) {
			out[4 * i] = raw[4 * i + 1];
			out[4 * i + 1] = raw[4 * i + 2];
			out[4 * i + 2] = raw[4 * i + 3];
			out[4 * i + 3] = raw[4 * i];
		}
	} else if (kind == L8) {
		for (size_t i = 0; i < count; i++) {
			out[4 * i] = out[4 * i + 1] = out[4 * i + 2] = raw[i];
			out[4 * i + 3] = 255;
		}
	} else {
		for (size_t i = 0; i < count; i++) {
			out[4 * i + 3] = raw[i];
		}
	}
}

}  // namespace

bool parse_texture(const uint8_t *data, size_t size, const std::string &build, Texture &tex, std::string &error) {
	tex = Texture();
	tex.build = build;
	bool big = build != "switch";
	View v{ data, size, big };
	if (size < 0x1C) {
		return fail(error, "file too short for an SNO header");
	}
	if (v.u32(0) != 0xDEADBEEF) {
		return fail(error, "bad SNO signature");
	}
	if (size < PAYLOAD_AT + 8) {
		return fail(error, "texture header: data too short");
	}
	tex.format = v.u32(0x20);
	tex.width = v.u32(0x24);
	tex.height = v.u32(0x28);
	tex.faces = v.u32(0x2C);
	tex.depth = v.u32(0x30);
	if (tex.width == 0 || tex.height == 0) {
		return fail(error, "texture size " + std::to_string(tex.width) + "x" + std::to_string(tex.height));
	}
	if (tex.faces != 1 && tex.faces != 6) {
		return fail(error, "face count " + std::to_string(tex.faces));
	}
	if (tex.depth != 1 && tex.depth != 64) {
		return fail(error, "depth " + std::to_string(tex.depth));
	}
	tex.mip_min = int32_t(v.u32(0x38));
	tex.mip_max = int32_t(v.u32(0x3C));
	int levels = tex.mip_max - tex.mip_min + 1;
	if (levels < 1 || levels > MAX_MIPS) {
		return fail(error, "mip range " + std::to_string(tex.mip_min) + " to " + std::to_string(tex.mip_max));
	}
	// d3sno texture._ORDER_FIELDS: the V scale at 0x264 on ps3, 0x278 on switch (x360 as switch)
	size_t scale_at = build == "ps3" ? 0x264 : 0x278;
	if (size >= scale_at + 4) {
		uint32_t bits = v.u32(scale_at);
		std::memcpy(&tex.lightmap_v_scale, &bits, 4);
	}
	if (size >= 0x22C) {
		int32_t frame_count = int32_t(v.u32(0x220));
		uint32_t frames_at = v.u32(0x224), frames_size = v.u32(0x228);
		uint64_t frames_file = uint64_t(frames_at) + 0x10;
		if (frame_count < 0 || uint64_t(frames_size) != uint64_t(frame_count) * 20) {
			return fail(error, "frame pair size " + std::to_string(frames_size) + " for " +
					std::to_string(frame_count) + " frames");
		}
		if (frames_size && frames_file + frames_size > size) {
			return fail(error, "frames run past the end of the file");
		}
		auto f32 = [&](uint64_t at) {
			uint32_t bits = v.u32(size_t(at));
			float f;
			std::memcpy(&f, &bits, 4);
			return f;
		};
		for (int32_t i = 0; i < frame_count; i++) {
			uint64_t at = frames_file + uint64_t(i) * 20;
			tex.frames.push_back({ v.u32(size_t(at)), f32(at + 4), f32(at + 8), f32(at + 12), f32(at + 16) });
		}
	}
	uint32_t offset = v.u32(PAYLOAD_AT), psize = v.u32(PAYLOAD_AT + 4);
	uint64_t file_offset = uint64_t(offset) + 0x10;
	if (psize == 0) {
		if (offset != 0 && file_offset > size) {
			return fail(error, "payload: offset past the end");
		}
	} else {
		if (file_offset + psize > size) {
			return fail(error, "payload runs past the end of the file");
		}
		if (file_offset + psize != size) {
			return fail(error, "payload does not end the file");
		}
		tex.payload = data + file_offset;
		tex.payload_size = psize;
	}
	if (build == "switch" && tex.payload_size) {
		return parse_nv(tex, error);
	}
	return true;
}

namespace {

// One level's elements (pixels or blocks) in reading order, as stored.
bool level_elements(const Texture &tex, int level, int face, int z, std::vector<uint8_t> &raw, uint32_t &width,
		uint32_t &height, std::string &error) {
	Format f = format_of(tex.format);
	if (f.kind == UNKNOWN) {
		return fail(error, "unknown texture format " + std::to_string(tex.format));
	}
	std::vector<size_t> offsets;
	bool x360 = tex.build == "x360";
	if (x360) {
		if (level < 0 || level >= tex.levels() || face < 0 || face >= int(tex.faces)) {
			return fail(error, "no level " + std::to_string(level) + ", face " + std::to_string(face));
		}
		if (tex.depth != 1 && (z < 0 || z >= 64)) {
			return fail(error, "no slice " + std::to_string(z));
		}
		if (!x360_offsets(tex, level, face, z, offsets, error)) {
			return false;
		}
		width = tex.depth != 1 ? 64 : tex.level_width(level);
		height = tex.depth != 1 ? 64 : tex.level_height(level);
	} else {
		if (!tex.payload_size) {
			return fail(error, "texture has no payload");
		}
		if (level < 0 || level >= tex.levels()) {
			return fail(error, "no level " + std::to_string(level) + ": the file has " + std::to_string(tex.levels()));
		}
		if (face < 0 || face >= int(tex.faces)) {
			return fail(error, "no face " + std::to_string(face));
		}
		if (z < 0 || uint32_t(z) >= tex.level_depth(level)) {
			return fail(error, "no slice " + std::to_string(z) + " in level " + std::to_string(level));
		}
		uint32_t wb, hb;
		element_grid(tex, level, wb, hb);
		if (uint64_t(wb) * hb * f.bpp > tex.payload_size) {
			return fail(error, "level " + std::to_string(level) + " is larger than the payload");
		}
		bool ok = tex.build == "ps3" ? ps3_offsets(tex, level, face, z, offsets, error)
									 : switch_offsets(tex, level, face, z, offsets, error);
		if (!ok) {
			return false;
		}
		width = tex.level_width(level);
		height = tex.level_height(level);
	}
	raw.clear();
	raw.reserve(offsets.size() * f.bpp);
	for (size_t at : offsets) {
		size_t stop = std::min(at + f.bpp, tex.payload_size);
		if (at < stop) {
			raw.insert(raw.end(), tex.payload + at, tex.payload + stop);
		}
	}
	if (raw.size() < offsets.size() * f.bpp) {
		raw.resize(offsets.size() * f.bpp, 0);  // d3sno would read short here; the checks above prevent it
	}
	if (x360 && is_dxt(f.kind)) {
		// DXT blocks have the two bytes of every 16-bit word swapped; swapped back they are standard
		for (size_t i = 0; i + 1 < raw.size(); i += 2) {
			std::swap(raw[i], raw[i + 1]);
		}
	}
	return true;
}

}  // namespace

bool decode_texture(const Texture &tex, int level, int face, int z, std::vector<uint8_t> &rgba, uint32_t &width,
		uint32_t &height, std::string &error) {
	std::vector<uint8_t> raw;
	if (!level_elements(tex, level, face, z, raw, width, height, error)) {
		return false;
	}
	Format f = format_of(tex.format);
	bool x360 = tex.build == "x360";
	// x360 ARGB1555 is the stored big-endian word and ARGB8888 is A, R, G, B: the ps3 rules
	decode_elements(f.kind, tex.build == "ps3" || x360, tex.build == "switch", raw, width, height, rgba);
	return true;
}

int block_format(const Texture &tex) {
	switch (format_of(tex.format).kind) {
		case DXT1:
			return 1;
		case DXT3:
			return 3;
		case DXT5:
			return 5;
		default:
			return 0;
	}
}

namespace {

// One block of one colour, the mean of the pixels.
std::vector<uint8_t> mean_block(const std::vector<uint8_t> &rgba, Kind kind) {
	uint64_t sum[4] = {};
	size_t count = rgba.size() / 4;
	for (size_t i = 0; i < count * 4; i++) {
		sum[i % 4] += rgba[i];
	}
	uint32_t mean[4];
	for (int c = 0; c < 4; c++) {
		mean[c] = count ? uint32_t((sum[c] + count / 2) / count) : 0;
	}
	std::vector<uint8_t> out;
	if (kind == DXT3) {
		out.assign(8, uint8_t((mean[3] + 8) / 17 * 17));
	} else if (kind == DXT5) {
		out = { uint8_t(mean[3]), uint8_t(mean[3]), 0, 0, 0, 0, 0, 0 };
	}
	uint32_t colour = (mean[0] * 31 + 127) / 255 << 11 | (mean[1] * 63 + 127) / 255 << 5 | (mean[2] * 31 + 127) / 255;
	for (int i = 0; i < 2; i++) {
		out.push_back(uint8_t(colour));
		out.push_back(uint8_t(colour >> 8));
	}
	out.insert(out.end(), 4, 0);
	return out;
}

}  // namespace

bool texture_blocks(const Texture &tex, bool &chain, std::vector<uint8_t> &out, std::string &error) {
	out.clear();
	if (!block_format(tex) || tex.depth != 1 || tex.width % 4 || tex.height % 4) {  // (some drivers take whole blocks only)
		return fail(error, "no blocks to hand on");
	}
	std::vector<uint8_t> raw;
	for (int level = 0;; level++) {
		uint32_t w = tex.level_width(level), h = tex.level_height(level);
		if (level < tex.levels()) {
			if (!level_elements(tex, level, 0, 0, raw, w, h, error)) {
				return false;
			}
		} else if (level == 1) {
			chain = false;  // one level is all the game has
			return true;
		} else if (w > 4 || h > 4) {
			return fail(error, "the file's levels end early");
		} else if (level == tex.levels()) {  // the last ones, of one block each: the mean of the level before
			std::vector<uint8_t> rgba;
			uint32_t lw = 0, lh = 0;
			if (!decode_texture(tex, level - 1, 0, 0, rgba, lw, lh, error)) {
				return false;
			}
			raw = mean_block(rgba, format_of(tex.format).kind);
		}
		out.insert(out.end(), raw.begin(), raw.end());
		if (!chain || (w == 1 && h == 1)) {
			return true;
		}
	}
}

}  // namespace d3
