// Tag maps (ported from d3sno's power.py read_tag_map): a u32 record count, then records of
// {u32 type, u32 tag, value}. Types 0 to 3, 5 and 6 (and 7 where a map may hold it) have a 4-byte
// value; type 4 is a formula (a head, its NUL-terminated text and its code), read past here.
#pragma once

#include "view.h"

#include <cstdint>
#include <cstring>
#include <string>
#include <vector>

namespace d3 {

struct TagRecord {
	uint32_t type = 0;  // 1: float, 2: an SNO handle, 4: a formula
	uint32_t tag = 0;
	int32_t value = 0;  // 4-byte records; formulas keep 0
	uint64_t formula_at = 0;  // type 4: the file offset of its formula head (0 otherwise)
	float as_float() const {
		float f;
		std::memcpy(&f, &value, 4);
		return f;
	}
};

namespace bin {

const uint32_t TAG_FLOAT = 1;
const uint32_t TAG_FORMULA = 4;
const uint32_t TAG_START_LOCATION = 7;

// Past a formula record's value at `pos` (d3sno's _read_formula checks).
inline uint64_t skip_formula(const View &view, uint64_t pos, uint64_t end) {
	if (pos + 32 > end) {
		raise("formula head overruns the map");
	}
	uint32_t head[8];
	for (int i = 0; i < 8; i++) {
		head[i] = view.u32(pos + 4 * i);
	}
	for (int i : { 0, 1, 2, 3, 4, 6 }) {
		if (head[i] != 0) {
			raise("formula zero word " + std::to_string(i) + " is not zero");
		}
	}
	uint64_t text_length = head[5], code_length = head[7];
	if (text_length == 0) {
		raise("formula text length omits the NUL");
	}
	if (code_length % 4) {
		raise("formula code length is not a multiple of 4");
	}
	uint64_t text_at = pos + 32;
	uint64_t padded = (text_length + 3) & ~uint64_t(3);
	uint64_t code_at = text_at + padded;
	if (code_at + code_length > end) {
		raise("formula overruns the map");
	}
	view.need(text_at, padded, "formula text");
	if (view.data[text_at + text_length - 1] != 0) {
		raise("formula text lacks its NUL");
	}
	for (uint64_t i = text_length; i < padded; i++) {
		if (view.data[text_at + i] != 0) {
			raise("formula text padding is not zero");
		}
	}
	return code_at + code_length;
}

// The records of the map at [pos, end), appended to `out` as they are read (so a caller that
// catches the FormatError keeps the records before the problem). `type_7` accepts type 7.
inline void read_tag_records(const View &view, uint64_t pos, uint64_t end, const std::string &name, bool type_7,
		std::vector<TagRecord> &out) {
	if (end - pos < 4) {
		raise("tag map " + name + " too short for its count");
	}
	uint32_t count = view.u32(pos);
	pos += 4;
	size_t first = out.size();
	while (pos < end) {
		if (pos + 8 > end) {
			raise("record overruns tag map " + name);
		}
		TagRecord t;
		t.type = view.u32(pos);
		t.tag = view.u32(pos + 4);
		pos += 8;
		if (t.type == TAG_FORMULA) {
			t.formula_at = pos;
			pos = skip_formula(view, pos, end);
		} else if (t.type <= 6 || (type_7 && t.type == TAG_START_LOCATION)) {
			if (pos + 4 > end) {
				raise("record overruns tag map " + name);
			}
			t.value = view.i32(pos);
			pos += 4;
		} else {
			raise("tag type " + std::to_string(t.type) + " rejected");
		}
		for (size_t i = first; i < out.size(); i++) {
			if (out[i].tag == t.tag) {
				raise("a tag repeats in map " + name);
			}
		}
		out.push_back(t);
	}
	if (out.size() - first != count) {
		raise("tag map " + name + " declares " + std::to_string(count) + " records, holds " +
				std::to_string(out.size() - first));
	}
}

}  // namespace bin
}  // namespace d3
