#include "text.h"
#include "view.h"

namespace d3 {

namespace {

using namespace bin;

const uint32_t SIGNATURE = 0xDEADBEEF;
const uint64_t ENTRY_SIZE = 24;

}  // namespace

uint32_t hash33(const std::string &text) {
	uint32_t value = 0;
	for (char c : text) {
		value = value * 33 + uint32_t(int32_t(int8_t(c)));
	}
	return value;
}

bool parse_string_list(const uint8_t *data, size_t size, const std::string &build, StringList &out,
		std::string *error) {
	out = StringList();
	try {
		if (build != "ps3" && build != "switch" && build != "x360") {
			raise("unknown build " + build);
		}
		if (size < 0x10) {
			raise("file of " + std::to_string(size) + " bytes is too short for an SNO header");
		}
		View v{ data, size, build != "switch" };
		if (v.u32(0) != SIGNATURE) {
			raise("bad SNO signature");
		}
		Pair entries = v.pair(0x28, "entry array pair");
		v.pair_data(entries, "entry array");
		if (entries.size % ENTRY_SIZE) {
			raise("entry array of " + std::to_string(entries.size) + " bytes is not a multiple of 24");
		}
		for (uint64_t i = 0; i < entries.size / ENTRY_SIZE; i++) {
			uint64_t at = entries.file_offset() + i * ENTRY_SIZE;
			Pair text_pair = v.pair(at + 8, "text pair");
			View text = v.pair_data(text_pair, "text");
			if (text.size == 0 || text.data[text.size - 1] != 0) {
				raise("text lacks its NUL");
			}
			StringEntry e;
			e.text.assign(reinterpret_cast<const char *>(text.data), text.size - 1);
			e.label_hash = v.u32(at + 16, "label hash");
			out.by_hash.emplace(e.label_hash, e.text);  // the first text of a repeated hash stays
			out.entries.push_back(std::move(e));
		}
	} catch (const FormatError &e) {
		if (error) {
			*error = e.what();
		}
		out = StringList();
		return false;
	}
	return true;
}

}  // namespace d3
