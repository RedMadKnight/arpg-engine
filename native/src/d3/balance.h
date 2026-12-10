// Game balance tables (.gam, SNO group 20), ported from d3sno balance.py: the item types (type 1,
// ItemTypeDefinition) and the items (type 2, ItemDefinition) of a Switch build, with the row fields
// of d3sno's cov_gam_row_fields_switch.tsv that the engine uses.
//
// The file's type word is at 0x1C. A table's rows are addressed by the pair at its slot (item types
// 0x28, 96-byte rows; items 0x38, 696-byte rows). A row starts with its name (the pair at +0, text
// up to the first zero); its game balance id is the gbid of that name (d3sno BalanceRow.id; the
// header's gbid field at +0x10 is 0 in the game's files). An item type then has its parent type's id
// (+0x18), its flags (+0x28) and four body slots (+0x2C); an item its actor (SNO handle, +0x18) and
// its item type's id (+0x1C). Other builds keep these tables elsewhere (d3sno's ps3 rows differ,
// x360 has its own table list) and are not read here.
#pragma once

#include <cstddef>
#include <cstdint>
#include <string>
#include <vector>

namespace d3 {

const int BALANCE_GROUP = 20;
const int32_t BALANCE_ITEM_TYPES = 1, BALANCE_ITEMS = 2;

struct ItemType {
	std::string name;
	int32_t gbid = -1;
	int32_t parent = -1;  // the parent type's gbid, -1 for none
	uint32_t flags = 0;   // Usable, AlwaysMagic, Usable<class>... (bits as stored)
	int32_t body_slots[4] = { 0, 0, 0, 0 };  // gBodySlots values
};

struct Item {
	std::string name;
	int32_t gbid = -1;
	int32_t actor = -1;  // SNO handle of the item's actor (group 1), -1 for none
	int32_t type = -1;   // its item type's gbid
};

struct BalanceFile {
	int32_t type = -1;  // the table type word
	std::vector<ItemType> item_types;  // type 1 only
	std::vector<Item> items;           // type 2 only
};

// d3sno's gbid: the case-insensitive hash33 of the name (cut to 255 bytes) as signed 32-bit; -1 for "".
int32_t gbid(const std::string &name);

// Reads the item types or items of a .gam file. Other table types parse to an empty file (their
// type word set); false with `error` for a damaged file or a build other than Switch.
bool parse_balance(const uint8_t *data, size_t size, const std::string &build, BalanceFile &out,
		std::string &error);

}  // namespace d3
