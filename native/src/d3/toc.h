// CoreTOC: the (group, handle) -> name index of the SNO files (ported from d3sno's index.py).
//
// ps3: big-endian count, then 136-byte records (group, handle, 128-byte name).
// Switch: 70 group counts, 70 block offsets, 70 counts again, one word (the highest handle); each
// group's block holds 12-byte records (group, handle, name offset) and then the names.
// x360: the Switch layout big-endian, in six files (CommonTOC.dat, Act1TOC.dat .. Act5TOC.dat);
// its third array holds totals over all six, and its blocks are 4-aligned.
#pragma once

#include <cstddef>
#include <cstdint>
#include <string>
#include <vector>

namespace d3 {

struct TocEntry {
	int32_t group = 0;
	int32_t handle = 0;
	std::string name;  // Latin-1
};

// The entries of one index file of the given build ("ps3", "switch", "x360", or "pc": as Switch's, its third
// array unknown and so not checked). False with *error set.
bool parse_core_toc(const uint8_t *data, size_t size, const std::string &build, std::vector<TocEntry> &out,
		std::string *error);

// The folder and the extension of a group's files; null for a group with none known.
struct SnoKind {
	int group;
	const char *folder, *ext;
};
const SnoKind *sno_kind(int group);

// Whether a file's base name is an index file: CoreTOC.dat, CommonTOC.dat or Act1TOC.dat .. Act5TOC.dat (any case).
bool is_index_name(const std::string &base_name);

}  // namespace d3
