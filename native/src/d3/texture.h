// .tex files: the header, where each element of a level lies in the payload (ps3 linear or
// Morton, Switch block-linear, x360 tiled), and decoding to 8-bit RGBA. A port of d3sno's
// texture.py and x360_texture.py (D3CPKUnpack, MIT).
#pragma once

#include <cstdint>
#include <string>
#include <vector>

namespace d3 {

struct Texture {
	std::string build;
	uint32_t format = 0;
	uint32_t width = 0, height = 0, faces = 1, depth = 1;
	int32_t mip_min = 0, mip_max = 0;
	float lightmap_v_scale = 0;  // flConsoleLightmapVScale (d3sno texture.py): a lightmap's V scale, 0 for none
	// d3sno texture.py frames: the count at 0x220, the pair at 0x224, 20 bytes each (hash, u0, v0, u1, v1)
	struct Frame {
		uint32_t hash = 0;
		float u0 = 0, v0 = 0, u1 = 0, v1 = 0;
	};
	std::vector<Frame> frames;
	const uint8_t *payload = nullptr;  // into the file's bytes
	size_t payload_size = 0;
	// Switch container
	uint32_t nv_target = 0, nv_mip_count = 0, nv_slice_size = 0, nv_layout = 0;
	uint32_t nv_mip_offsets[17] = {};
	size_t nv_image_offset = 0, nv_image_size = 0;

	int levels() const { return mip_max - mip_min + 1; }
	uint32_t level_width(int level) const { return width >> level ? width >> level : 1; }
	uint32_t level_height(int level) const { return height >> level ? height >> level : 1; }
	uint32_t level_depth(int level) const { return depth >> level ? depth >> level : 1; }
};

// Parse a .tex of this build ("ps3", "switch" or "x360"); data must outlive the result.
bool parse_texture(const uint8_t *data, size_t size, const std::string &build, Texture &tex, std::string &error);

// One level of one face (or volume slice) as RGBA, width x height x 4 bytes.
bool decode_texture(const Texture &tex, int level, int face, int z, std::vector<uint8_t> &rgba, uint32_t &width,
		uint32_t &height, std::string &error);

// 1, 3 or 5 for a texture stored in DXT1, DXT3 or DXT5 blocks, else 0.
int block_format(const Texture &tex);

// The first face's blocks as stored: its first level, or (chain) level after level down to 1 x 1, as
// Godot's Image takes them (those of one block the file lacks in one colour, the mean); chain comes back
// false for a file with one level only: the game draws it so. False when the file is not in blocks, is a
// volume or its levels end earlier.
bool texture_blocks(const Texture &tex, bool &chain, std::vector<uint8_t> &out, std::string &error);

}  // namespace d3
