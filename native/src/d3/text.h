// String lists (.stl), ported from d3sno text.py (parse_string_list) and sno.py (hash33).
//
// The record starts at file 0x10; the pair at 0x28 names the entries, 24 bytes each: the text's pair
// at +8 (UTF-8, ending in a NUL) and the label's hash at +16 (hash33 of the label, case-sensitive).
// Entries keep file order; a label hash that repeats keeps its first text, as d3sno's by_hash.
#pragma once

#include <cstddef>
#include <cstdint>
#include <string>
#include <unordered_map>
#include <vector>

namespace d3 {

struct StringEntry {
	uint32_t label_hash = 0;
	std::string text;  // UTF-8, without the NUL
};

struct StringList {
	std::vector<StringEntry> entries;
	std::unordered_map<uint32_t, std::string> by_hash;
};

// d3sno hash33: value = value * 33 + byte, the byte taken as signed (latin-1 text), modulo 2^32.
uint32_t hash33(const std::string &text);

bool parse_string_list(const uint8_t *data, size_t size, const std::string &build, StringList &out,
		std::string *error);

}  // namespace d3
