#include "balance.h"

#include "view.h"

namespace d3 {

namespace {

const uint32_t SIGNATURE = 0xDEADBEEF;
const size_t TYPE_AT = 0x1C;
const size_t FIXED_END = 0x248;  // switch (d3sno balance.FIXED_END)
const size_t ITEM_TYPES_SLOT = 0x28, ITEM_TYPE_ROW = 96;
const size_t ITEMS_SLOT = 0x38, ITEM_ROW = 696;
const size_t MONSTER_LEVELS_SLOT = 0x78, MONSTER_LEVEL_ROW = 240, MONSTER_HEALTH_AT = 0x14;
const size_t HANDICAPS_SLOT = 0x148, HANDICAP_ROW = 32;

// The row's name: the text its first pair addresses, up to the first zero (d3sno _name_text:
// printable ASCII only, else no name).
std::string row_name(const bin::View &v, uint64_t row) {
	bin::View text = v.pair_data(v.pair(row, "name pair"), "name");
	std::string out;
	for (size_t i = 0; i < text.size && text.data[i] != 0; i++) {
		uint8_t c = text.data[i];
		if (c < 0x20 || c >= 0x7F) {
			return std::string();
		}
		out.push_back(char(c));
	}
	return out;
}

// The rows of the table at `slot`: their file positions.
std::vector<uint64_t> rows_of(const bin::View &v, size_t slot, size_t row_size, const char *what) {
	bin::Pair p = v.pair(slot, what);
	bin::View table = v.pair_data(p, what);
	if (table.size % row_size) {
		bin::raise(std::string(what) + ": " + std::to_string(table.size) + " bytes is not a multiple of " +
				std::to_string(row_size));
	}
	std::vector<uint64_t> out;
	for (size_t at = 0; at < table.size; at += row_size) {
		out.push_back(p.file_offset() + at);
	}
	return out;
}

}  // namespace

int32_t gbid(const std::string &name) {
	if (name.empty()) {
		return -1;
	}
	uint32_t value = 0;
	size_t n = name.size() < 255 ? name.size() : 255;
	for (size_t i = 0; i < n; i++) {
		uint8_t byte = uint8_t(name[i]);
		if (byte >= 0x41 && byte <= 0x5A) {
			byte += 32;
		}
		value = value * 33 + uint32_t(int32_t(int8_t(byte)));  // the byte as signed (d3sno _hash)
	}
	return int32_t(value);
}

bool parse_balance(const uint8_t *data, size_t size, const std::string &build, BalanceFile &out,
		std::string &error) {
	out = BalanceFile();
	if (build != "switch") {
		error = "game balance tables are read on Switch only (" + build + ")";
		return false;
	}
	try {
		bin::View v{ data, size, false };
		v.need(0, FIXED_END, "fixed part");
		if (v.u32(0) != SIGNATURE) {
			bin::raise("bad SNO signature");
		}
		out.type = v.i32(TYPE_AT, "type word");
		if (out.type == BALANCE_ITEM_TYPES) {
			for (uint64_t row : rows_of(v, ITEM_TYPES_SLOT, ITEM_TYPE_ROW, "item types")) {
				v.need(row, ITEM_TYPE_ROW, "item type row");
				ItemType t;
				t.name = row_name(v, row);
				t.gbid = gbid(t.name);
				t.parent = v.i32(row + 0x18);
				t.flags = v.u32(row + 0x28);
				for (int i = 0; i < 4; i++) {
					t.body_slots[i] = v.i32(row + 0x2C + 4 * i);
				}
				out.item_types.push_back(t);
			}
		} else if (out.type == BALANCE_ITEMS) {
			for (uint64_t row : rows_of(v, ITEMS_SLOT, ITEM_ROW, "items")) {
				v.need(row, ITEM_ROW, "item row");
				Item it;
				it.name = row_name(v, row);
				it.gbid = gbid(it.name);
				it.actor = v.i32(row + 0x18);
				it.type = v.i32(row + 0x1C);
				out.items.push_back(it);
			}
		} else if (out.type == BALANCE_MONSTER_LEVELS) {
			for (uint64_t row : rows_of(v, MONSTER_LEVELS_SLOT, MONSTER_LEVEL_ROW, "monster levels")) {
				v.need(row, MONSTER_LEVEL_ROW, "monster level row");
				out.monster_health.push_back(v.f32(row + MONSTER_HEALTH_AT));
			}
		} else if (out.type == BALANCE_HANDICAPS) {
			for (uint64_t row : rows_of(v, HANDICAPS_SLOT, HANDICAP_ROW, "handicap levels")) {
				v.need(row, HANDICAP_ROW, "handicap row");
				Handicap h;
				h.health = v.f32(row);
				h.damage = v.f32(row + 0x4);
				h.magic_find = v.f32(row + 0x8);
				h.gold_find = v.f32(row + 0xC);
				h.xp_bonus = v.f32(row + 0x10);
				out.handicaps.push_back(h);
			}
		}
	} catch (const bin::FormatError &e) {
		error = e.what();
		return false;
	}
	return true;
}

bool parse_monster(const uint8_t *data, size_t size, const std::string &build, Monster &out, std::string &error) {
	out = Monster();
	try {
		bin::View v{ data, size, build != "switch" };
		bool ps3 = build == "ps3";
		uint64_t at = 0x10 + (ps3 ? 0x54 : 0x44);
		int count = ps3 ? 142 : 146;
		v.need(0, at + 4 * uint64_t(count), "monster record");
		if (v.u32(0) != SIGNATURE) {
			bin::raise("bad SNO signature");
		}
		out.flags = v.u32(0x10 + 0xC);
		out.actor = v.i32(0x10 + 0x10);
		out.type = v.i32(0x10 + 0x18);
		out.race = v.i32(0x10 + 0x1C);
		out.idle_radius = v.f32(0x10 + 0x24);
		out.combat_radius = v.f32(0x10 + 0x28);
		for (int i = 0; i < count; i++) {
			out.modifiers.push_back(v.f32(at + 4 * uint64_t(i)));
		}
	} catch (const bin::FormatError &e) {
		error = e.what();
		return false;
	}
	return true;
}

}  // namespace d3
