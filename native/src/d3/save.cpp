#include "d3/save.h"

#include <algorithm>
#include <cstring>

namespace d3 {
namespace save {

// ---- XOR stream (spec 2) ----

void xor_decode(uint8_t *data, size_t size) {
	uint64_t state = XOR_SEED;
	for (size_t i = 0; i < size; i++) {
		uint8_t stored = data[i];
		data[i] = uint8_t(stored ^ (state & 0xFF));
		state = (state >> 8) | (uint64_t(stored) << 56);
	}
}

void xor_encode(uint8_t *data, size_t size) {
	uint64_t state = XOR_SEED;
	for (size_t i = 0; i < size; i++) {
		uint8_t stored = uint8_t(data[i] ^ (state & 0xFF));
		data[i] = stored;
		state = (state >> 8) | (uint64_t(stored) << 56);
	}
}

// ---- wire ----

void put_varint(std::string &out, uint64_t v) {
	while (v >= 0x80) {
		out.push_back(char(uint8_t(v) | 0x80));
		v >>= 7;
	}
	out.push_back(char(uint8_t(v)));
}

bool get_varint(const uint8_t *&p, const uint8_t *end, uint64_t &v) {
	v = 0;
	for (int shift = 0; shift < 70; shift += 7) {
		if (p >= end) return false;
		uint8_t b = *p++;
		v |= uint64_t(b & 0x7F) << shift;
		if (!(b & 0x80)) return true;
	}
	return false;
}

namespace {

void put_fixed(std::string &out, uint64_t v, int n) {
	for (int i = 0; i < n; i++) out.push_back(char(uint8_t(v >> (8 * i))));
}

uint64_t get_fixed(const uint8_t *p, int n) {
	uint64_t v = 0;
	for (int i = 0; i < n; i++) v |= uint64_t(p[i]) << (8 * i);
	return v;
}

}  // namespace

Wire wire_of(Type t) {
	switch (t) {
		case Type::Fixed32:
		case Type::SFixed32:
		case Type::Float: return FIXED32;
		case Type::Fixed64:
		case Type::SFixed64:
		case Type::Double: return FIXED64;
		case Type::String:
		case Type::Bytes:
		case Type::Message: return LENGTH;
		default: return VARINT;
	}
}

bool is_scalar(Type t) { return wire_of(t) != LENGTH; }

uint64_t bits_of(Type t, int64_t v) {
	switch (t) {
		case Type::UInt32:
		case Type::Fixed32:
		case Type::SFixed32: return uint64_t(uint32_t(v));
		case Type::Int32: return uint64_t(int64_t(int32_t(v)));  // sign-extended: 10 bytes when negative
		case Type::SInt32: return zigzag32(int32_t(v));
		case Type::SInt64: return zigzag64(v);
		case Type::Bool: return v ? 1 : 0;
		default: return uint64_t(v);
	}
}

int64_t value_of(Type t, uint64_t bits) {
	switch (t) {
		case Type::UInt32:
		case Type::Fixed32: return int64_t(uint32_t(bits));
		case Type::Int32:
		case Type::SFixed32: return int32_t(uint32_t(bits));
		case Type::SInt32: return unzigzag32(uint32_t(bits));
		case Type::SInt64: return unzigzag64(bits);
		case Type::Bool: return bits ? 1 : 0;
		default: return int64_t(bits);
	}
}

uint64_t bits_of_real(Type t, double v) {
	if (t == Type::Float) {
		float f = float(v);
		uint32_t b;
		std::memcpy(&b, &f, 4);
		return b;
	}
	uint64_t b;
	std::memcpy(&b, &v, 8);
	return b;
}

double real_of(Type t, uint64_t bits) {
	if (t == Type::Float) {
		uint32_t b = uint32_t(bits);
		float f;
		std::memcpy(&f, &b, 4);
		return f;
	}
	double d;
	std::memcpy(&d, &bits, 8);
	return d;
}

const Field *Message::by_number(uint32_t n) const {
	for (const Field &f : fields)
		if (f.number == n) return &f;
	return nullptr;
}

const Field *Message::by_name(const std::string &n) const {
	for (const Field &f : fields)
		if (n == f.name) return &f;
	return nullptr;
}

// ---- schema (spec 4-8) ----
// Fields the spec says to keep as unknown, or does not name, are left out: they round-trip raw.
// "Keep opaque" fields are Bytes. Fields the spec gives without R are Optional.

namespace schema {

#define REQ(n, name, t) Field{n, name, Type::t, Label::Required}
#define REQD(n, name, t, d) Field{n, name, Type::t, Label::Required, d}
#define OPT(n, name, t) Field{n, name, Type::t, Label::Optional}
#define OPTD(n, name, t, d) Field{n, name, Type::t, Label::Optional, d}
#define REP(n, name, t) Field{n, name, Type::t, Label::Repeated}
#define REPP(n, name, t) Field{n, name, Type::t, Label::Repeated, 0, nullptr, true}
#define RMSG(n, name, m) Field{n, name, Type::Message, Label::Required, 0, &m}
#define OMSG(n, name, m) Field{n, name, Type::Message, Label::Optional, 0, &m}
#define LMSG(n, name, m) Field{n, name, Type::Message, Label::Repeated, 0, &m}

extern const Message EntityId, Handle, BitPackedGbidArray, SavedAttribute, SavedAttributes;
extern const Message HeroDigest, VisualEquipment, VisualItem, CosmeticItem, QuestHistoryEntry;
extern const Message SavedData, SkillWithRune, SavePointData, SavedConversations, HirelingSavedData,
		HirelingInfo, SavedItemLink, SavedQuest, QuestRewardHistoryEntry, HeroConsoleData, VendorSeed,
		EquipmentManagerData, Loadout, LoadoutItem, LoadoutPotion;
extern const Message ItemList, SavedItem, Generator, RareItemName, EmbeddedGenerator, CurrencySavedData, Currency;
extern const Message AccountDigest, Banner, AccountPartition, CrafterSavedData, Crafter, AccountConsoleData,
		CosmeticData;
extern const Message AccountProfile, ClassInfo, HeroMiniProfile;

const Message EntityId{"EntityId", {REQ(1, "id_high", UInt64), REQ(2, "id_low", UInt64)}};
const Message Handle{"Handle", {REQD(1, "game_balance_type", SInt32, -1), REQD(2, "gbid", SFixed32, -1)}};
const Message BitPackedGbidArray{"BitPackedGbidArray",
		{REP(1, "elements", SFixed32), OPT(2, "bitfield", Bytes), OPT(3, "bitfield_leading_null_bytes", Int32)}};
const Message SavedAttribute{"SavedAttribute", {REQ(1, "key", SInt32), REQ(2, "value", SInt32)}};
const Message SavedAttributes{"SavedAttributes", {OMSG(1, "gb_handle", Handle), LMSG(2, "attributes", SavedAttribute)}};

// hero (spec 5)
const Message VisualItem{"VisualItem", {OPTD(1, "gbid", SFixed32, -1), OPT(2, "dye_type", SInt32),
		OPT(3, "item_effect_type", SInt32), OPTD(4, "effect_level", SInt32, -1)}};
const Message CosmeticItem{"CosmeticItem", {OPTD(1, "gbid", SFixed32, -1)}};
const Message VisualEquipment{"VisualEquipment",
		{LMSG(1, "visual_item", VisualItem), LMSG(2, "cosmetic_item", CosmeticItem)}};
const Message QuestHistoryEntry{"QuestHistoryEntry",
		{REQD(1, "sno_quest", SFixed32, -1), OPTD(3, "highest_played_quest_step", SInt32, -3)}};
const Message HeroDigest{"Digest", {
		REQ(1, "version", UInt32), RMSG(2, "hero_id", EntityId), OPT(3, "hero_name", String),
		REQ(4, "gbid_class", SFixed32), REQ(5, "level", SInt32), REQ(6, "player_flags", UInt32),
		RMSG(7, "visual_equipment", VisualEquipment), LMSG(8, "quest_history", QuestHistoryEntry),
		REQ(9, "last_played_act", SInt32), REQ(10, "highest_unlocked_act", SInt32),
		REQD(13, "last_played_quest", SFixed32, -1), REQD(14, "last_played_quest_step", SInt32, -1),
		REQ(15, "time_played", UInt32), OPT(17, "create_time", UInt32), OPT(18, "last_played_time", UInt32),
		OPT(19, "delete_time", UInt32), OPT(22, "season_created", UInt32), OMSG(24, "original_hero_id", EntityId),
		OPT(25, "highest_solo_rift_completed", UInt32)}};
const Message SkillWithRune{"SkillWithRune", {REQD(1, "sno_skill", SFixed32, -1), OPTD(2, "rune_type", SInt32, -1)}};
const Message SavePointData{"SavePointData_Proto", {REQD(1, "sno_world", SFixed32, -1),
		REQD(2, "savepoint_number", SInt32, -1), REQ(3, "creates_portal", UInt32)}};
const Message SavedConversations{"SavedConversations", {REQ(1, "played_conversations_bitfield", Bytes),
		REP(2, "sno_saved_conversations", SFixed32), OPT(3, "sno_saved_conversations_bitfield", Bytes),
		OPT(4, "bitfield_leading_null_bytes", Int32)}};
const Message HirelingInfo{"Info", {REQ(1, "hireling_class", SInt32), REQD(2, "gbid_name", SFixed32, -1),
		REP(5, "power_key_params", SInt32), REQ(6, "dead", Bool)}};
const Message HirelingSavedData{"Hireling.SavedData", {LMSG(1, "hirelings", HirelingInfo),
		REQ(2, "active_hireling", UInt32), REQ(3, "available_hirelings_bitfield", UInt32)}};
const Message SavedItemLink{"SavedItemLink", {REQD(1, "x", SInt32, -1), REQD(2, "y", SInt32, -1)}};
const Message SavedData{"SavedData", {
		REQ(1, "time_played", UInt32), REQ(2, "activated_waypoints", UInt32),
		RMSG(3, "hireling_saved_data", HirelingSavedData), REQ(4, "last_level_time", UInt32),
		RMSG(5, "learned_lore", BitPackedGbidArray), RMSG(6, "saved_conversations", SavedConversations),
		REP(7, "sno_traits", SFixed32), RMSG(8, "save_point", SavePointData),
		REQD(9, "gbid_potion_button", SFixed32, -1), LMSG(10, "active_skills", SkillWithRune),
		REQ(11, "skill_slot_ever_assigned", Bytes), REQ(12, "skill_version", UInt32),
		REP(13, "boss_kill_flags", UInt32), OPT(14, "event_flags", UInt32), OPT(15, "skill_kit_version", UInt32),
		OMSG(16, "potion_button_item", SavedItemLink), OPTD(17, "main_quest_handicap_snapshot", Int32, -1),
		REP(18, "gbid_legendary_powers", SFixed32)}};
const Message SavedQuest{"SavedQuest", {REQD(1, "sno_quest", SFixed32, -1), REQD(3, "current_step_uid", SInt32, -1),
		REPP(4, "objective_state", SInt32), REPP(5, "failure_condition_state", SInt32)}};
const Message QuestRewardHistoryEntry{"QuestRewardHistoryEntry", {REQ(1, "sno_quest", SFixed32),
		REQD(2, "step_uid", SInt32, -1), OPT(4, "difficulty_flags", UInt32)}};
const Message VendorSeed{"RandomItemVendorSeed", {REQ(1, "item_slot_key", SInt32), REQ(2, "random_item_seed", SInt32),
		OPTD(3, "random_item_carry", SInt32, 666)}};
const Message HeroConsoleData{"ConsoleData", {OPT(1, "hero_profile", Bytes), OPTD(2, "last_played_handicap", SInt32, 2),
		OPT(3, "killer_name", String), OPT(4, "last_played_adventure_mode_act", SInt32),
		LMSG(5, "random_item_vendor_seed_list", VendorSeed)}};
const Message LoadoutItem{"EquippedItem", {REQ(1, "item_id_low", SFixed64), REP(2, "gbid_sockets", SFixed32)}};
const Message LoadoutPotion{"EquippedPotion", {REQ(1, "item_id_low", SFixed64), REQ(2, "gbid_potion", SFixed32)}};
const Message Loadout{"Loadout", {LMSG(1, "equipped_items", LoadoutItem), LMSG(2, "active_skills", SkillWithRune),
		REP(3, "sno_traits", SFixed32), REP(4, "gbid_legendary_powers", SFixed32), OPT(5, "name", String),
		OPT(6, "tab_icon", SInt32), OMSG(7, "equipped_potion", LoadoutPotion)}};
const Message EquipmentManagerData{"EquipmentManagerData", {LMSG(1, "loadouts", Loadout)}};

// items (spec 6)
const Message RareItemName{"RareItemName", {REQ(1, "item_name_is_prefix", Bool), REQ(2, "sno_affix_string_list", SFixed32),
		REQ(3, "affix_string_list_index", SInt32), REQ(4, "item_string_list_index", SInt32)}};
const Message EmbeddedGenerator{"EmbeddedGenerator", {RMSG(1, "id", EntityId), RMSG(2, "generator", Generator)}};
const Message Generator{"Generator", {
		REQ(1, "seed", UInt32), RMSG(2, "gb_handle", Handle), REP(3, "base_affixes", SFixed32),
		OMSG(4, "rare_item_name", RareItemName), REQ(6, "flags", UInt32), REQ(7, "durability", UInt32),
		REQ(8, "stack_size", UInt64), OPT(9, "dye_type", UInt32), OPTD(10, "item_quality_level", SInt32, 1),
		OPT(11, "item_binding_level", SInt32), OPT(12, "max_durability", UInt32),
		LMSG(13, "contents", EmbeddedGenerator), OPT(16, "legendary_item_level", UInt32),
		OPTD(17, "transmog_gbid", SFixed32, -1), OPT(18, "season_created", UInt32),
		OPT(19, "max_durability_original", UInt32), OPTD(20, "enchanted_affix_old", SFixed32, -1),
		OPTD(21, "enchanted_affix_new", SFixed32, -1), OPTD(22, "legendary_base_item_gbid", SFixed32, -1),
		OPT(23, "enchanted_affix_seed", UInt32), OPT(24, "enchanted_affix_count", UInt32),
		OPT(27, "jewel_rank", SInt32), OPT(30, "hardcore", Bool), OPT(32, "cube_enchanted_gem_type", UInt32),
		OPTD(33, "cube_enchanted_gem_rank", SInt32, -1)}};
const Message SavedItem{"SavedItem", {
		RMSG(1, "id", EntityId), OMSG(2, "owner_entity_id", EntityId), OMSG(3, "socket_id", EntityId),
		REQ(4, "hireling_class", SInt32), REQ(5, "item_slot", SInt32), REQ(6, "square_index", SInt32),
		REQ(7, "used_socket_count", UInt32), OMSG(8, "generator", Generator)}};
const Message ItemList{"ItemList", {LMSG(1, "items", SavedItem)}};
const Message Currency{"Currency", {REQ(2, "count", Int64), OPT(3, "id", UInt32), OPT(4, "data_persist_flags", UInt32)}};
const Message CurrencySavedData{"CurrencySavedData", {LMSG(1, "currency", Currency)}};

// account (spec 8)
const Message Banner{"Banner", {
		REQ(1, "shape", UInt32), REQ(2, "sigil_main", UInt32), REQ(3, "sigil_accent", UInt32),
		REQ(4, "pattern_color", UInt32), REQ(5, "background_color", UInt32), REQ(6, "sigil_color", UInt32),
		REQ(7, "sigil_placement", UInt32), REQ(8, "pattern", UInt32), REQ(9, "use_sigil_variant", Bool),
		OPT(10, "epic_banner", UInt32)}};
const Message AccountDigest{"Account.Digest", {
		REQ(1, "version", UInt32), RMSG(2, "last_played_hero_id", EntityId), RMSG(3, "banner_configuration", Banner),
		REQ(4, "flags", UInt32), OPT(7, "season_id", UInt32), REP(9, "alt_levels", UInt32),
		OPT(10, "stash_tabs_rewarded_from_seasons", UInt32), OPT(11, "rebirths_used", UInt32),
		OPT(12, "patch_version", String), OPT(14, "completed_solo_rift", Bool)}};
const Message Crafter{"CrafterData", {REP(1, "recipes", SFixed32), REQ(3, "level", Int32),
		OPT(5, "recipes_bitfield", Bytes), OPT(6, "bitfield_leading_null_bytes", Int32)}};
const Message CrafterSavedData{"CrafterSavedData", {LMSG(1, "crafter_data", Crafter),
		OMSG(2, "transmog_data", BitPackedGbidArray), OMSG(4, "extracted_legendaries_data", BitPackedGbidArray)}};
const Message AccountPartition{"AccountPartition", {
		REQ(1, "partition_id", Int32), RMSG(2, "saved_attributes", SavedAttributes), OMSG(3, "items", ItemList),
		OMSG(4, "crafter_data", CrafterSavedData), OPT(6, "stash_icons", Bytes), OPT(7, "accepted_license_bits", UInt64),
		OPT(8, "alt_level", UInt32), OMSG(9, "currency_data", CurrencySavedData), OPT(10, "flags", UInt32),
		OPT(11, "console_partition_data", Bytes)}};
const Message AccountConsoleData{"Account.ConsoleData", {OPT(1, "version_required", UInt32),
		OPT(4, "has_demo_save", Bool), OPT(6, "progress", Float), OPTD(14, "console_cube_base_seed", UInt32, 666)}};
const Message CosmeticData{"CosmeticData", {OMSG(1, "cosmetic_items", BitPackedGbidArray)}};

// profile (spec 8)
const Message ClassInfo{"ClassInfo", {OPT(1, "playtime", UInt64), OPT(2, "highest_level", UInt32)}};
const Message HeroMiniProfile{"HeroMiniProfile", {REQ(1, "hero_id", UInt32), REQ(2, "hero_name", String),
		REQ(3, "gbid_class", SFixed32), REQ(4, "hero_flags", UInt32), REQ(5, "hero_level", UInt32),
		RMSG(6, "visual_equipment", VisualEquipment)}};
const Message AccountProfile{"Profile.AccountProfile", {
		OPT(6, "monsters_killed", UInt64), OPT(7, "elites_killed", UInt64), OPT(8, "gold_collected", UInt64),
		OMSG(11, "class_info_11", ClassInfo), OMSG(12, "class_info_12", ClassInfo), OMSG(13, "class_info_13", ClassInfo),
		OMSG(14, "class_info_14", ClassInfo), OMSG(15, "class_info_15", ClassInfo), OMSG(16, "class_info_16", ClassInfo),
		OMSG(17, "class_info_17", ClassInfo), OPT(24, "paragon_level", UInt32), OPT(25, "paragon_experience", UInt64),
		OPT(27, "paragon_level_hardcore", UInt32), OPT(28, "paragon_experience_hardcore", UInt64),
		LMSG(34, "heroes", HeroMiniProfile)}};

#undef REQ
#undef REQD
#undef OPT
#undef OPTD
#undef REP
#undef REPP
#undef RMSG
#undef OMSG
#undef LMSG

}  // namespace schema

const Message HERO{"D3.Hero.SavedDefinition", {
		Field{1, "version", Type::UInt32, Label::Required},
		Field{2, "digest", Type::Message, Label::Optional, 0, &schema::HeroDigest},
		Field{3, "saved_attributes", Type::Message, Label::Required, 0, &schema::SavedAttributes},
		Field{4, "saved_data", Type::Message, Label::Optional, 0, &schema::SavedData},
		Field{5, "saved_quest", Type::Message, Label::Repeated, 0, &schema::SavedQuest},
		Field{6, "items", Type::Message, Label::Optional, 0, &schema::ItemList},
		Field{7, "quest_reward_history", Type::Message, Label::Repeated, 0, &schema::QuestRewardHistoryEntry},
		Field{8, "accepted_license_bits", Type::UInt64, Label::Optional},
		Field{10, "console_data", Type::Message, Label::Optional, 0, &schema::HeroConsoleData},
		Field{11, "equipment_manager_data", Type::Message, Label::Optional, 0, &schema::EquipmentManagerData}}};

const Message ACCOUNT{"D3.Account.SavedDefinition", {
		Field{1, "version", Type::UInt32, Label::Required},
		Field{2, "digest", Type::Message, Label::Optional, 0, &schema::AccountDigest},
		Field{3, "saved_attributes", Type::Message, Label::Optional, 0, &schema::SavedAttributes},
		Field{9, "seen_tutorials", Type::Bytes, Label::Optional},
		Field{19, "create_time", Type::UInt32, Label::Optional},
		Field{20, "partitions", Type::Message, Label::Repeated, 0, &schema::AccountPartition},
		Field{21, "console_data", Type::Message, Label::Optional, 0, &schema::AccountConsoleData},
		Field{23, "account_wide_transmog_data", Type::Message, Label::Optional, 0, &schema::BitPackedGbidArray},
		Field{24, "account_wide_cosmetic_item_data", Type::Message, Label::Optional, 0, &schema::CosmeticData},
		Field{26, "account_wide_currency_data", Type::Message, Label::Optional, 0, &schema::CurrencySavedData},
		Field{27, "delivered_rewards", Type::Bytes, Label::Optional},
		Field{28, "consumables", Type::Bytes, Label::Optional}}};

const Message PROFILE{"D3.Console.Profile", {
		Field{1, "account_profile", Type::Message, Label::Required, 0, &schema::AccountProfile},
		Field{2, "fallen_heroes", Type::Bytes, Label::Repeated}}};  // HeroInfo: not described, kept whole

// ---- parse ----

namespace {

constexpr int MAX_DEPTH = 64;

bool parse_into(const uint8_t *p, const uint8_t *end, const Message *schema, Node &out, std::string *error, int depth);

// One occurrence of a field; false when the bytes are not a message.
bool read_field(const uint8_t *&p, const uint8_t *end, const Message *schema, Node &out, std::string *error, int depth) {
	uint64_t key;
	if (!get_varint(p, end, key)) {
		if (error) *error = "truncated field key";
		return false;
	}
	uint32_t number = uint32_t(key >> 3);
	uint8_t wire = uint8_t(key & 7);
	if (number == 0 || (key >> 3) > 0x1FFFFFFF) {
		if (error) *error = "bad field number";
		return false;
	}
	Entry e;
	e.number = number;
	switch (wire) {
		case VARINT:
			if (!get_varint(p, end, e.bits)) {
				if (error) *error = "truncated varint";
				return false;
			}
			break;
		case FIXED64:
		case FIXED32: {
			int n = wire == FIXED64 ? 8 : 4;
			if (end - p < n) {
				if (error) *error = "truncated fixed field";
				return false;
			}
			e.bits = get_fixed(p, n);
			p += n;
			break;
		}
		case LENGTH: {
			uint64_t len;
			if (!get_varint(p, end, len) || len > uint64_t(end - p)) {
				if (error) *error = "truncated length-delimited field";
				return false;
			}
			e.bytes.assign(reinterpret_cast<const char *>(p), size_t(len));
			p += len;
			break;
		}
		default:
			if (error) *error = "unsupported wire type " + std::to_string(wire);
			return false;
	}
	e.wire = Wire(wire);
	const Field *f = schema ? schema->by_number(number) : nullptr;
	if (f) {
		Wire want = wire_of(f->type);
		if (e.wire == want) {
			if (f->type == Type::Message) {
				auto sub = std::make_unique<Node>();
				const uint8_t *b = reinterpret_cast<const uint8_t *>(e.bytes.data());
				if (depth < MAX_DEPTH && parse_into(b, b + e.bytes.size(), f->msg, *sub, nullptr, depth + 1)) {
					e.field = f;
					e.sub = std::move(sub);
					e.bytes.clear();
				}
			} else {
				e.field = f;
			}
		} else if (e.wire == LENGTH && f->label == Label::Repeated && is_scalar(f->type)) {
			// packed: one blob of values; kept raw when it does not parse whole
			std::vector<Entry> values;
			const uint8_t *q = reinterpret_cast<const uint8_t *>(e.bytes.data());
			const uint8_t *qe = q + e.bytes.size();
			bool ok = true;
			while (ok && q < qe) {
				Entry v;
				v.number = number;
				v.wire = want;
				v.field = f;
				if (want == VARINT) {
					ok = get_varint(q, qe, v.bits);
				} else {
					int n = want == FIXED64 ? 8 : 4;
					ok = qe - q >= n;
					if (ok) {
						v.bits = get_fixed(q, n);
						q += n;
					}
				}
				if (ok) values.push_back(std::move(v));
			}
			if (ok) {
				for (Entry &v : values) out.entries.push_back(std::move(v));
				return true;
			}
		}
	}
	out.entries.push_back(std::move(e));
	return true;
}

bool parse_into(const uint8_t *p, const uint8_t *end, const Message *schema, Node &out, std::string *error, int depth) {
	out.schema = schema;
	out.entries.clear();
	while (p < end)
		if (!read_field(p, end, schema, out, error, depth)) return false;
	return true;
}

}  // namespace

bool parse(const uint8_t *data, size_t size, const Message &schema, Node &out, std::string *error) {
	return parse_into(data, data + size, &schema, out, error, 0);
}

void missing_required(const Node &node, std::vector<std::string> &out, const std::string &prefix) {
	if (!node.schema) return;
	for (const Field &f : node.schema->fields) {
		bool present = false;
		int index = 0;
		for (const Entry &e : node.entries) {
			if (e.field != &f) continue;
			present = true;
			if (e.sub) {
				std::string path = prefix + f.name;
				if (f.label == Label::Repeated) path += "[" + std::to_string(index) + "]";
				missing_required(*e.sub, out, path + ".");
			}
			index++;
		}
		if (!present && f.label == Label::Required) out.push_back(prefix + f.name);
	}
}

void fill_required(Node &node) {
	if (!node.schema) return;
	for (Entry &e : node.entries)
		if (e.sub) fill_required(*e.sub);
	for (const Field &f : node.schema->fields) {
		if (f.label != Label::Required) continue;
		bool present = false;
		for (const Entry &e : node.entries) present = present || e.field == &f;
		if (present) continue;
		Entry e;
		e.number = f.number;
		e.wire = wire_of(f.type);
		e.field = &f;
		if (f.type == Type::Message) {
			e.sub = std::make_unique<Node>();
			e.sub->schema = f.msg;
			fill_required(*e.sub);
		} else if (is_scalar(f.type)) {
			e.bits = f.type == Type::Float || f.type == Type::Double ? bits_of_real(f.type, double(f.def))
																	 : bits_of(f.type, f.def);
		}
		node.entries.push_back(std::move(e));
	}
}

// ---- encode ----

namespace {

void put_value(std::string &out, const Entry &e) {
	switch (e.wire) {
		case VARINT: put_varint(out, e.bits); break;
		case FIXED64: put_fixed(out, e.bits, 8); break;
		case FIXED32: put_fixed(out, e.bits, 4); break;
		default: break;
	}
}

void encode_into(const Node &node, std::string &out) {
	std::vector<const Entry *> order;
	order.reserve(node.entries.size());
	for (const Entry &e : node.entries) order.push_back(&e);
	std::stable_sort(order.begin(), order.end(), [](const Entry *a, const Entry *b) { return a->number < b->number; });
	for (size_t i = 0; i < order.size(); i++) {
		const Entry &e = *order[i];
		if (e.field && e.field->packed && is_scalar(e.field->type) && e.wire != LENGTH) {
			std::string blob;
			size_t j = i;
			for (; j < order.size() && order[j]->field == e.field && order[j]->wire != LENGTH; j++) put_value(blob, *order[j]);
			put_varint(out, (uint64_t(e.number) << 3) | LENGTH);
			put_varint(out, blob.size());
			out += blob;
			i = j - 1;
			continue;
		}
		put_varint(out, (uint64_t(e.number) << 3) | e.wire);
		if (e.wire == LENGTH) {
			if (e.sub) {
				std::string sub;
				encode_into(*e.sub, sub);
				put_varint(out, sub.size());
				out += sub;
			} else {
				put_varint(out, e.bytes.size());
				out += e.bytes;
			}
		} else {
			put_value(out, e);
		}
	}
}

}  // namespace

std::string encode(const Node &node) {
	std::string out;
	encode_into(node, out);
	return out;
}

// ---- helpers ----

int32_t attribute_key(int32_t saved_id, int32_t parameter) {
	return int32_t((uint32_t(saved_id) & 0xFFFu) | (uint32_t(parameter) << 12));
}

std::vector<int32_t> unpack_bits(const uint8_t *bits, size_t size, int32_t leading) {
	std::vector<int32_t> out;
	if (leading < 0) leading = 0;
	for (size_t j = 0; j < size; j++)
		for (int b = 0; b < 8; b++)
			if (bits[j] & (1 << b)) out.push_back(int32_t((size_t(leading) + j) * 8 + size_t(b)));
	return out;
}

void pack_bits(std::vector<int32_t> indices, std::string &bits, int32_t &leading) {
	bits.clear();
	leading = 0;
	indices.erase(std::remove_if(indices.begin(), indices.end(), [](int32_t i) { return i < 0; }), indices.end());
	if (indices.empty()) return;
	std::sort(indices.begin(), indices.end());
	indices.erase(std::unique(indices.begin(), indices.end()), indices.end());
	if (indices.front() >= 32) leading = indices.front() / 8;
	bits.assign(size_t(indices.back() / 8 - leading + 1), '\0');
	for (int32_t i : indices) bits[size_t(i / 8 - leading)] |= char(1 << (i % 8));
}

uint64_t hero_id_for_name(const std::string &name, const std::vector<uint64_t> &taken) {
	uint64_t h = 0xcbf29ce484222325ull;
	for (unsigned char c : name) {
		h ^= c;
		h *= 0x100000001b3ull;
	}
	for (;;) {
		bool clash = h == 0;
		for (uint64_t t : taken) clash = clash || uint32_t(t) == uint32_t(h);
		if (!clash) return h;
		h++;
	}
}

}  // namespace save
}  // namespace d3
