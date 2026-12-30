// The game's 2-D interface files: dialogs (.ui: a flat list of controls with their attributes),
// fonts (.fnt: pre-rendered glyph atlases and metrics per point size) and Anim2D (.an2: flip-books of
// named texture frames). Layouts and meanings from a clean-room description of the game files (names
// from d3sno's type tables).
//
// Dialogs: Switch and X360 (368-byte controls, 24-byte lists) and PS3 (272-byte controls, 16-byte
// lists). Attribute ids are those of the build (X360 and PS3 renumber some: the caller maps them).
// Fonts: metrics and glyphs on Switch and X360; the atlases' pixels on Switch (Tegra block-linear).
// Anim2D: every build.
#pragma once

#include <cstddef>
#include <cstdint>
#include <map>
#include <string>
#include <vector>

namespace d3 {

struct UiAttributes {
	std::map<uint64_t, std::string> strings;
	std::map<uint64_t, int32_t> ints;
	std::map<uint64_t, float> floats;
};

// An override of attributes on a descendant (by its dot path below) of what uses the style.
struct UiChildSpec {
	std::string path;
	UiAttributes attributes;
};

// A control's key-framed animations (Switch and X360): the keys of all of them (time, value), each
// animation a range of one kind's keys, and what property each drives.
struct UiAnimation {
	struct Track { std::string name; int32_t type = 0, first = 0, last = 0; };
	struct Binding { std::string animation; int32_t property = 0; float scale = 1; };
	std::vector<std::pair<float, int32_t>> ints;
	std::vector<std::pair<float, float>> floats;
	struct Point { float t = 0, x = 0, y = 0; };
	std::vector<Point> points;
	std::vector<Track> tracks;
	std::vector<Binding> bindings;
};

struct UiControl {
	int32_t ordinal = 0;
	uint64_t key = 0, parent_key = 0;  // FNV-1a 64 of the lower-cased full dot path / of the parent's
	std::string name, parent_path;
	int32_t type = 0;                  // UIT_*: 2 window, 3 button, 4 text, 12 progress bar, 38 stack panel ...
	UiAttributes attributes;           // its inline style
	std::vector<UiChildSpec> child_specs;
	UiAnimation animation;
};

struct UiStyle {
	std::string name;
	UiAttributes attributes;
	std::vector<UiChildSpec> child_specs;
};

struct UiDialog {
	std::vector<UiControl> controls;   // in nOrdinal order
	std::vector<UiStyle> styles;
};

struct FontGlyph {
	uint32_t code = 0;
	int32_t frame = -1;                // in its atlas, -1 no image
	int32_t atlas = -1;
	float bearing_x = 0, bearing_y = 0, height = 0, advance = 0;  // pixels
};

struct FontSize {
	float point_size = 0;
	uint32_t resolution = 0;           // bit 1 HD (720p), bit 5 900p, bit 0 SD, bit 2 PAL
	float height = 0, ascender = 0, descender = 0, line_gap = 0, advance_y = 0, icon_height = 0;  // pixels
	std::vector<FontGlyph> glyphs;
	struct Kerning { uint32_t first = 0, second = 0; float x = 0; };
	std::vector<Kerning> kernings;
};

struct FontAtlas {
	uint32_t width = 0, height = 0;
	uint32_t resolution = 0;
	std::vector<float> frames;         // u0, v0, u1, v1 per frame
	std::vector<uint8_t> pixels;       // width * height coverage, row by row (empty when not decoded)
};

struct Font {
	std::string face, original;
	float line_gap_adjustment = 0, space_scalar = 1;
	std::vector<FontAtlas> atlases;
	std::vector<FontSize> sizes;
};

struct Anim2D {
	int32_t collection = 0;            // 0 item, 1 map, 2 UI images
	int32_t mode = 0;                  // 0 once, 2 loop
	float rate = 0;                    // frames per tick (x 60 per second)
	struct Frame { std::string name; uint8_t rgba[4] = { 0, 0, 0, 0 }; };
	std::vector<Frame> frames;
};

bool parse_ui(const uint8_t *data, size_t size, const std::string &build, UiDialog &out, std::string &error);
bool parse_font(const uint8_t *data, size_t size, const std::string &build, Font &out, std::string &error);
bool parse_anim2d(const uint8_t *data, size_t size, const std::string &build, Anim2D &out, std::string &error);

// FNV-1a 64 over the lower-cased text: a UI control's or style's key.
uint64_t ui_key(const std::string &text);

}  // namespace d3
