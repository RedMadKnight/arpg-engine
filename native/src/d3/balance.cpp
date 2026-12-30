#include "balance.h"

#include "tags.h"
#include "view.h"

namespace d3 {

namespace {

const uint32_t SIGNATURE = 0xDEADBEEF;
const size_t TYPE_AT = 0x1C;
const size_t FIXED_END = 0x248;  // switch (d3sno balance.FIXED_END)
const size_t ITEM_TYPES_SLOT = 0x28, ITEM_TYPE_ROW = 96;
const size_t ITEMS_SLOT = 0x38, ITEM_ROW = 696;
const size_t MONSTER_LEVELS_SLOT = 0x78, MONSTER_LEVEL_ROW = 240, MONSTER_HEALTH_AT = 0x14;
const size_t MONSTER_DAMAGE_AT = 0x2C, MONSTER_DAMAGE_DELTA_AT = 0x30;  // Dmg, DmgDelta
const size_t MONSTER_CONSOLE_HEALTH_AT = 0xD4, MONSTER_CONSOLE_DAMAGE_AT = 0xD8;  // the console scalars
const size_t HANDICAPS_SLOT = 0x148, HANDICAP_ROW = 32;
const size_t RIFT_TIERS_SLOT = 0x218, RIFT_TIER_ROW = 56;
const size_t EXPERIENCE_SLOT = 0x48, EXPERIENCE_ROW = 496, MONSTER_XP_AT = 0xAC;
const size_t LOOT_SLOT = 0xC8, LOOT_ROW = 92;
const size_t LABELS_SLOT = 0xB8, LABEL_ROW = 32;
const size_t HEROES_SLOT = 0x98, HERO_ROW = 264;
const size_t AFFIXES_SLOT = 0x88, AFFIX_ROW = 544;
const size_t SOCKETED_SLOT = 0x108, SOCKETED_ROW = 1176;
const size_t SALVAGE_SLOT = 0x158, SALVAGE_ROW = 16;
const size_t RECIPES_SLOT = 0x1B8, RECIPE_ROW = 96;
const size_t ENCHANT_SCALARS_SLOT = 0x208, ENCHANT_SCALAR_ROW = 8;
const size_t SET_BONUSES_SLOT = 0x178, SET_BONUS_ROW = 224;
const size_t FORMULA_TABLES_SLOT = 0x1A8, FORMULA_TABLE_ROW = 1024 + 4 * FORMULA_TABLE_COLUMNS;
const size_t PARAGON_SLOT = 0x1E8, PARAGON_ROW = 400;
const size_t EXPERIENCE_ALT_SLOT = 0x58, EXPERIENCE_ALT_ROW = 128;
const size_t TRANSMUTE_SLOT = 0x228, TRANSMUTE_ROW = 136;
const size_t LEVEL_MODIFIERS_SLOT = 0x128, LEVEL_MODIFIER_ROW = 92;  // d3sno balance.TABLES 26
const size_t QUALITY_CLASSES_SLOT = 0x138, QUALITY_CLASS_ROW = 120;  // d3sno balance.TABLES 27
const size_t CLASS_STATS_AT = 0xBC;
const size_t HIRELINGS_SLOT = 0x168, HIRELING_ROW = 88;  // d3sno balance.TABLES 4
const size_t HIRELING_STATS_AT = 0x12C, HIRELING_ABSORB_AT = 0x16C;
const size_t TREASURE_MODIFIER = 132;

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

// `count` attribute specifiers from `at` (24 bytes each: attribute, parameter, the formula code's
// pair at +0x10); the unused ones (attribute -1) are left out.
std::vector<AffixAttribute> attributes_at(const bin::View &v, uint64_t at, int count, const char *what) {
	std::vector<AffixAttribute> out;
	for (int i = 0; i < count; i++, at += 24) {
		AffixAttribute a;
		a.attribute = v.i32(at);
		if (a.attribute == -1) {
			continue;
		}
		a.param = v.i32(at + 4);
		bin::Pair p = v.pair(at + 0x10, what);
		if (p.size > 0) {
			bin::View code = v.pair_data(p, what);
			a.code.assign(code.data, code.data + code.size);
		}
		out.push_back(a);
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
				for (int i = 0; i < 5; i++) {
					t.labels[i] = v.i32(row + 0x4C + 4 * i);
				}
				t.max_sockets = v.i32(row + 0x24);
				t.enchant_level = v.i32(row + 0x20);
				for (int i = 0; i < 3; i++) {
					t.inherent_affixes[i] = v.i32(row + 0x3C + 4 * i);
				}
				t.inherent_family = v.i32(row + 0x48);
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
				it.flags = v.u32(row + 0x20);
				it.level = v.i32(row + 0x28);
				it.required_level = v.i32(row + 0x5C);
				for (int i = 0; i < 5; i++) {
					it.labels[i] = v.i32(row + 0xB4 + 4 * i);
				}
				it.damage_min = v.f32(row + 0xCC);
				it.damage_delta = v.f32(row + 0xD0);
				it.attacks_per_second = v.f32(row + 0xDC);
				it.armor = v.f32(row + 0xE0);
				it.damage_min_variance = v.f32(row + 0xD4);
				it.damage_delta_variance = v.f32(row + 0xD8);
				it.armor_delta = v.f32(row + 0xE4);
				it.base_item = v.i32(row + 0x7C);
				it.bonus_affixes = v.i32(row + 0x34);
				it.max_stack = v.i32(row + 0x44);
				it.cost = v.i32(row + 0x48);
				it.sell_override = v.i32(row + 0x54);
				it.cost_alt = v.i32(row + 0x4C);
				it.random_item_treasure = v.i32(row + 0x84);
				it.max_sockets = v.i32(row + 0x40);
				it.enchant_cost = v.i32(row + 0x6C);
				it.enchant_cost_x1 = v.i32(row + 0x70);
				it.rare_prefix = v.i32(row + 0x94);
				it.rare_suffix = v.i32(row + 0x98);
				it.transmog_cost = v.i32(row + 0x78);
				for (int i = 0; i < 3; i++) {
					it.salvage[i] = v.i32(row + 0x88 + 4 * i);
				}
				it.identify_cost = v.i32(row + 0x50);
				it.crafter_level = v.i32(row + 0x60);
				it.durability = v.i32(row + 0x64);
				it.durability_variance = v.i32(row + 0x68);
				it.transmog_level = v.i32(row + 0x74);
				it.set = v.i32(row + 0x80);
				it.start_effect = v.i32(row + 0x9C);
				it.main_effect = v.i32(row + 0x298);
				it.skill0 = v.i32(row + 0xE8);
				for (int i = 0; i < 4; i++) {
					it.portrait[i] = v.i32(row + 0xA4 + 4 * i);
				}
				for (int i = 0; i < 10; i++) {
					const int32_t r = v.i32(row + 0x11C + 4 * i);
					if (r != -1 && r != 0) {
						it.recipes_granted.push_back(r);
					}
				}
				for (int i = 0; i < 8; i++) {
					const int32_t t = v.i32(row + 0x144 + 4 * i);
					if (t != -1 && t != 0) {
						it.transmogs_granted.push_back(t);
					}
				}
				const int32_t n_enchant = v.i32(row + 0x1F0), n_enchant_x1 = v.i32(row + 0x224);
				for (int i = 0; i < 6; i++) {
					if (i < n_enchant) {
						it.enchant_ingredients.emplace_back(v.i32(row + 0x1F4 + 8 * i), v.i32(row + 0x1F8 + 8 * i));
					}
					if (i < n_enchant_x1) {
						it.enchant_ingredients_x1.emplace_back(v.i32(row + 0x228 + 8 * i), v.i32(row + 0x22C + 8 * i));
					}
				}
				it.bonus_major = v.i32(row + 0x38);
				it.affix_level = v.i32(row + 0x30);
				it.bonus_minor = v.i32(row + 0x3C);
				it.legendary_weight = v.i32(row + 0x164);
				for (int i = 0; i < 6; i++) {
					it.legendary_families[i] = v.i32(row + 0x188 + 4 * i);
					it.legendary_levels[i] = v.i32(row + 0x1A0 + 4 * i);
				}
				bin::Pair ap = v.pair(row + 0x108, "item attributes");
				if (ap.size >= 24) {
					bin::View specs = v.pair_data(ap, "item attributes");
					for (uint64_t at = 0; at + 24 <= specs.size; at += 24) {
						AffixAttribute a;
						a.attribute = specs.i32(at);
						a.param = specs.i32(at + 4);
						bin::Pair fp = specs.pair(at + 0x10, "item attribute formula");
						if (fp.size > 0) {
							bin::View code = v.pair_data(fp, "item attribute formula");
							a.code.assign(code.data, code.data + code.size);
						}
						it.attributes.push_back(a);
					}
				}
				auto jewel = [&](size_t at, AffixAttribute &a) {
					a.attribute = v.i32(row + at);
					a.param = v.i32(row + at + 4);
					bin::Pair fp = v.pair(row + at + 0x10, "jewel attribute formula");
					if (fp.size > 0) {
						bin::View code = v.pair_data(fp, "jewel attribute formula");
						a.code.assign(code.data, code.data + code.size);
					}
				};
				jewel(0x260, it.jewel_upgrade);
				jewel(0x278, it.jewel_secondary);
				it.jewel_secondary_rank = v.i32(row + 0x290);
				it.jewel_max_rank = v.i32(row + 0x294);
				out.items.push_back(it);
			}
		} else if (out.type == BALANCE_MONSTER_LEVELS) {
			for (uint64_t row : rows_of(v, MONSTER_LEVELS_SLOT, MONSTER_LEVEL_ROW, "monster levels")) {
				v.need(row, MONSTER_LEVEL_ROW, "monster level row");
				out.monster_health.push_back(v.f32(row + MONSTER_HEALTH_AT));
				out.monster_xp.push_back(v.f32(row + MONSTER_XP_AT));
				out.monster_damage.push_back(v.f32(row + MONSTER_DAMAGE_AT));
				out.monster_damage_delta.push_back(v.f32(row + MONSTER_DAMAGE_DELTA_AT));
				out.monster_console_health.push_back(v.f32(row + MONSTER_CONSOLE_HEALTH_AT));
				out.monster_console_damage.push_back(v.f32(row + MONSTER_CONSOLE_DAMAGE_AT));
				std::vector<float> columns;
				for (size_t k = 0; k < MONSTER_LEVEL_ROW / 4; ++k) {
					columns.push_back(k == 0 ? float(v.i32(row)) : v.f32(row + 4 * k));  // +0 LvlMin is an integer
				}
				out.monster_rows.push_back(columns);
			}
		} else if (out.type == BALANCE_EXPERIENCE) {
			for (uint64_t row : rows_of(v, EXPERIENCE_SLOT, EXPERIENCE_ROW, "experience")) {
				v.need(row, EXPERIENCE_ROW, "experience row");
				ExperienceLevel e;
				e.delta_xp = int64_t(uint64_t(v.u32(row)) | (uint64_t(v.u32(row + 4)) << 32));
				e.life_per_vitality = v.f32(row + 0x14);
				for (int t = 0; t < 7; t++) {
					e.quest_xp[t] = v.i32(row + 0x18 + 4 * t);
				}
				for (int t = 0; t < 6; t++) {
					e.quest_gold[t] = v.i32(row + 0x34 + 4 * t);
				}
				for (int c = 0; c < HERO_CLASSES; c++) {
					for (int s = 0; s < 4; s++) {
						e.stats[c][s] = v.i32(row + CLASS_STATS_AT + 16 * c + 4 * s);
					}
				}
				for (int t = 0; t < 3; t++) {
					e.lore_xp[t] = v.i32(row + 0x4C + 4 * t);
				}
				for (int t = 0; t < 5; t++) {
					e.challenge_xp[t] = v.i32(row + 0x58 + 4 * t);
					e.challenge_gold[t] = v.i32(row + 0x6C + 4 * t);
					e.bounty_xp[t] = v.i32(row + 0x80 + 4 * t);
					e.bounty_gold[t] = v.i32(row + 0x94 + 4 * t);
				}
				for (int c = 0; c < 4; c++) {
					for (int s = 0; s < 4; s++) {
						e.hireling_stats[c][s] = v.i32(row + HIRELING_STATS_AT + 16 * c + 4 * s);
					}
					e.hireling_absorb[c] = v.f32(row + HIRELING_ABSORB_AT + 4 * c);
				}
				out.experience.push_back(e);
			}
		} else if (out.type == BALANCE_HIRELINGS) {
			for (uint64_t row : rows_of(v, HIRELINGS_SLOT, HIRELING_ROW, "hirelings")) {
				v.need(row, HIRELING_ROW, "hireling row");
				Hireling h;
				h.name = row_name(v, row);
				h.actor = v.i32(row + 0x18);
				h.proxy = v.i32(row + 0x1C);
				h.summoned = v.i32(row + 0x20);
				h.inventory = v.i32(row + 0x24);
				h.primary_attribute = v.i32(row + 0x28);
				for (int k = 0; k < 4; k++) {
					h.stats[k] = v.f32(row + 0x2C + 4 * k);
				}
				h.crit_damage_cap = v.f32(row + 0x3C);
				h.crit_base = v.f32(row + 0x40);
				h.crit_cap = v.f32(row + 0x44);
				for (int k = 0; k < 3; k++) {
					h.looks[k] = v.f32(row + 0x4C + 4 * k);
				}
				out.hirelings.push_back(h);
			}
		} else if (out.type == BALANCE_HEROES) {
			for (uint64_t row : rows_of(v, HEROES_SLOT, HERO_ROW, "heroes")) {
				v.need(row, HERO_ROW, "hero row");
				Hero h;
				h.name = row_name(v, row);
				h.male = v.i32(row + 0x18);
				h.female = v.i32(row + 0x1C);
				h.primary_attribute = v.i32(row + 0x48);
				for (int i = 0; i < 4; i++) {
					h.stats[i] = v.f32(row + 0x54 + 4 * i);
				}
				h.life = v.f32(row + 0x64);
				h.life_per_level = v.f32(row + 0x68);
				h.resource = v.f32(row + 0x78);
				h.crit_damage_cap = v.f32(row + 0xA8);
				h.crit_percent_base = v.f32(row + 0xAC);
				h.crit_percent_cap = v.f32(row + 0xB0);
				for (size_t at = 0x18; at + 4 <= HERO_ROW; at += 4) {
					// +0x18..+0x50 are SNOs, enums and integers (d3sno's HeroData); the rest floats
					bool whole = at <= 0x50 && at != 0x4C;
					h.columns.push_back(whole ? float(v.i32(row + at)) : v.f32(row + at));
				}
				out.heroes.push_back(h);
			}
		} else if (out.type == BALANCE_AFFIXES) {
			for (uint64_t row : rows_of(v, AFFIXES_SLOT, AFFIX_ROW, "affixes")) {
				v.need(row, AFFIX_ROW, "affix row");
				Affix a;
				a.name = row_name(v, row);
				a.frequency = v.i32(row + 0x1C);
				a.level_min = v.i32(row + 0x4C);
				a.level_max = v.i32(row + 0x50);
				a.required_level = v.i32(row + 0x5C);
				a.cost = v.i32(row + 0x54);
				a.family = v.i32(row + 0x7C);
				for (int i = 0; i < 24; i++) {
					const int32_t t = v.i32(row + 0xA4 + 4 * i);
					if (t != -1 && t != 0) {
						a.allowed_types.push_back(t);
					}
				}
				for (int i = 0; i < 24; i++) {
					const int32_t t = v.i32(row + 0x104 + 4 * i);
					if (t != -1 && t != 0) {
						a.legendary_types.push_back(t);
					}
				}
				a.converts_to = v.i32(row + 0x6C);
				a.exclusion = v.i32(row + 0x88);
				for (int i = 0; i < 6; i++) {
					a.excluded[i] = v.i32(row + 0x8C + 4 * i);
				}
				a.quality = v.i32(row + 0x164);
				a.affix_type = v.i32(row + 0x168);
				a.group = v.i32(row + 0x218);
				for (int i = 0; i < 11; i++) {
					a.class_frequency[i] = v.i32(row + 0x20 + 4 * i);
				}
				a.effect_type = v.i32(row + 0x64);
				a.effect_level = v.i32(row + 0x68);
				a.uprank = v.i32(row + 0x70);
				a.rare_prefix = v.i32(row + 0x74);
				a.rare_suffix = v.i32(row + 0x78);
				a.family2 = v.i32(row + 0x80);
				a.player_class = v.i32(row + 0x84);
				for (int i = 0; i < 4; i++) {
					const uint64_t at = row + 0x170 + 24 * uint64_t(i);
					AffixAttribute attr;
					attr.attribute = v.i32(at);
					if (attr.attribute == -1) {
						continue;
					}
					attr.param = v.i32(at + 4);
					bin::Pair p = v.pair(at + 0x10, "affix formula");
					if (p.size > 0) {
						bin::View code = v.pair_data(p, "affix formula");
						attr.code.assign(code.data, code.data + code.size);
					}
					a.attributes.push_back(attr);
				}
				out.affixes.push_back(a);
			}
		} else if (out.type == BALANCE_SOCKETED) {
			for (uint64_t row : rows_of(v, SOCKETED_SLOT, SOCKETED_ROW, "socketed effects")) {
				v.need(row, SOCKETED_ROW, "socketed effect row");
				SocketedEffect e;
				e.name = row_name(v, row);
				e.item = v.i32(row + 0x18);
				e.item_type = v.i32(row + 0x1C);
				for (int i = 0; i < 3; i++) {
					const uint64_t at = row + 0x20 + 24 * uint64_t(i);
					AffixAttribute a;
					a.attribute = v.i32(at);
					if (a.attribute == -1) {
						continue;
					}
					a.param = v.i32(at + 4);
					bin::Pair p = v.pair(at + 0x10, "socketed formula");
					if (p.size > 0) {
						bin::View code = v.pair_data(p, "socketed formula");
						a.code.assign(code.data, code.data + code.size);
					}
					e.attributes.push_back(a);
				}
				out.socketed.push_back(e);
			}
		} else if (out.type == BALANCE_RECIPES) {
			for (uint64_t row : rows_of(v, RECIPES_SLOT, RECIPE_ROW, "recipes")) {
				v.need(row, RECIPE_ROW, "recipe row");
				RecipeEntry r;
				r.name = row_name(v, row);
				r.gbid = gbid(r.name);
				r.recipe = v.i32(row + 0x18);
				r.crafter = v.i32(row + 0x1C);
				r.flags = v.i32(row + 0x20);
				r.level = v.i32(row + 0x24);
				r.cost = v.i32(row + 0x28);
				const int32_t n = v.i32(row + 0x2C);
				for (int i = 0; i < 6 && i < n; i++) {
					r.ingredients.emplace_back(v.i32(row + 0x30 + 8 * i), v.i32(row + 0x34 + 8 * i));
				}
				out.recipes.push_back(r);
			}
		} else if (out.type == BALANCE_SALVAGE) {
			for (uint64_t row : rows_of(v, SALVAGE_SLOT, SALVAGE_ROW, "salvage levels")) {
				v.need(row, SALVAGE_ROW, "salvage row");
				SalvageLevel s;
				for (int i = 0; i < 4; i++) {
					s.treasure[i] = v.i32(row + 4 * i);
				}
				out.salvage.push_back(s);
			}
		} else if (out.type == BALANCE_ENCHANT_SCALARS) {
			for (uint64_t row : rows_of(v, ENCHANT_SCALARS_SLOT, ENCHANT_SCALAR_ROW, "enchant cost scalars")) {
				v.need(row, ENCHANT_SCALAR_ROW, "enchant scalar row");
				out.enchant_scalars.emplace_back(v.i32(row), v.f32(row + 4));
			}
		} else if (out.type == BALANCE_LABELS) {
			for (uint64_t row : rows_of(v, LABELS_SLOT, LABEL_ROW, "labels")) {
				v.need(row, LABEL_ROW, "label row");
				Label l;
				l.name = row_name(v, row);
				l.index = v.i32(row + 0x18);
				out.labels.push_back(l);
			}
		} else if (out.type == BALANCE_LOOT) {
			for (uint64_t row : rows_of(v, LOOT_SLOT, LOOT_ROW, "loot distribution")) {
				v.need(row, LOOT_ROW, "loot row");
				LootLevel l;
				l.level = v.i32(row);
				for (int i = 0; i < 3; i++) {
					l.weight[i] = v.i32(row + 0x4 + 4 * i);
					l.min[i] = v.i32(row + 0x10 + 4 * i);
					l.delta[i] = v.i32(row + 0x1C + 4 * i);
				}
				for (int i = 0; i < ITEM_QUALITIES; i++) {
					l.quality[i] = v.f32(row + 0x28 + 4 * i);
				}
				out.loot.push_back(l);
			}
		} else if (out.type == BALANCE_ITEM_LEVEL_MODIFIERS) {
			for (uint64_t row : rows_of(v, LEVEL_MODIFIERS_SLOT, LEVEL_MODIFIER_ROW, "item level modifiers")) {
				v.need(row, LEVEL_MODIFIER_ROW, "item level modifier row");
				ItemLevelModifier m;
				m.level_difference = v.i32(row);
				for (int i = 0; i < ITEM_QUALITIES; i++) {
					m.scalar[i] = v.f32(row + 0x4 + 4 * i);
				}
				out.level_modifiers.push_back(m);
			}
		} else if (out.type == BALANCE_QUALITY_CLASSES) {
			for (uint64_t row : rows_of(v, QUALITY_CLASSES_SLOT, QUALITY_CLASS_ROW, "quality classes")) {
				v.need(row, QUALITY_CLASS_ROW, "quality class row");
				QualityClass q;
				q.name = row_name(v, row);
				for (int i = 0; i < ITEM_QUALITIES; i++) {
					q.scalar[i] = v.f32(row + 0x1C + 4 * i);
					q.add[i] = v.f32(row + 0x48 + 4 * i);
				}
				out.quality_classes.push_back(q);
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
		} else if (out.type == BALANCE_SET_BONUSES) {
			for (uint64_t row : rows_of(v, SET_BONUSES_SLOT, SET_BONUS_ROW, "set bonuses")) {
				v.need(row, SET_BONUS_ROW, "set bonus row");
				SetBonus b;
				b.name = row_name(v, row);
				b.set = v.i32(row + 0x18);
				b.required = v.i32(row + 0x1C);
				b.attributes = attributes_at(v, row + 0x20, 8, "set bonus formula");
				out.set_bonuses.push_back(b);
			}
		} else if (out.type == BALANCE_PARAGON) {
			for (uint64_t row : rows_of(v, PARAGON_SLOT, PARAGON_ROW, "paragon bonuses")) {
				v.need(row, PARAGON_ROW, "paragon bonus row");
				ParagonBonus b;
				b.name = row_name(v, row);
				b.points_max = v.i32(row + 0x18);
				b.attributes = attributes_at(v, row + 0x20, 4, "paragon formula");
				b.category = v.i32(row + 0x80);
				b.index = v.i32(row + 0x84);
				b.player_class = v.i32(row + 0x88);
				for (size_t i = 0; i < 256 && v.data[row + 0x8C + i] != 0; i++) {  // the row is checked whole above
					b.icon.push_back(char(v.data[row + 0x8C + i]));
				}
				out.paragon.push_back(b);
			}
		} else if (out.type == BALANCE_EXPERIENCE_ALT) {
			for (uint64_t row : rows_of(v, EXPERIENCE_ALT_SLOT, EXPERIENCE_ALT_ROW, "paragon experience")) {
				v.need(row, EXPERIENCE_ALT_ROW, "paragon experience row");
				out.experience_alt.push_back(int64_t(uint64_t(v.u32(row)) | (uint64_t(v.u32(row + 4)) << 32)));
			}
		} else if (out.type == BALANCE_TRANSMUTE) {
			for (uint64_t row : rows_of(v, TRANSMUTE_SLOT, TRANSMUTE_ROW, "transmute recipes")) {
				v.need(row, TRANSMUTE_ROW, "transmute recipe row");
				TransmuteRecipe r;
				r.name = row_name(v, row);
				r.action = v.i32(row + 0x18);
				const int32_t n = v.i32(row + 0x7C);
				for (int i = 0; i < 8 && i < n; i++) {
					const uint64_t at = row + 0x1C + 12 * uint64_t(i);
					r.ingredients.push_back({ v.i32(at), v.i32(at + 4), v.i32(at + 8) });
				}
				r.page = v.i32(row + 0x80);
				r.hidden = v.i32(row + 0x84);
				out.transmute.push_back(r);
			}
		} else if (out.type == BALANCE_RIFT_TIERS) {
			for (uint64_t row : rows_of(v, RIFT_TIERS_SLOT, RIFT_TIER_ROW, "tiered loot run levels")) {
				v.need(row, RIFT_TIER_ROW, "tiered loot run level");
				RiftTier t;
				t.health = v.f32(row);
				t.damage = v.f32(row + 0x4);
				t.magic_find = v.f32(row + 0x8);
				t.gold_find = v.f32(row + 0xC);
				t.xp_bonus = v.f32(row + 0x10);
				t.legendary_bonus = v.f32(row + 0x14);
				t.blood_shard_bonus = v.f32(row + 0x18);
				t.ancient_chance = v.f32(row + 0x1C);
				t.gem_upgrades = v.i32(row + 0x20);
				t.empower_cost = int64_t(uint64_t(v.u32(row + 0x28)) | (uint64_t(v.u32(row + 0x2C)) << 32));
				t.xp_reduction = v.f32(row + 0x34);
				out.rift_tiers.push_back(t);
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
		out.abandon_time = v.f32(0x10 + 0x2C);
		out.warn_radius = v.f32(0x10 + 0x30);
		out.require_los = v.i32(0x10 + 0x34);
		for (int i = 0; i < count; i++) {
			out.modifiers.push_back(v.f32(at + 4 * uint64_t(i)));
		}
		if (build == "switch" && size >= 0x10 + 0x3B0) {
			out.gold = v.i32(0x10 + 0x2A4);
			for (int i = 0; i < 5; i++) {
				out.treasure[i] = v.i32(0x10 + 0x39C + 4 * uint64_t(i));
			}
		}
		if (build == "switch" && size >= 0x10 + 0x554) {
			out.bar_with_owner = v.i32(0x10 + 0x550);
		}
		if (build == "switch" && size >= 0x10 + 0x3C0) {
			out.flee_chance = v.f32(0x10 + 0x3B4);
			out.flee_cooldown = v.f32(0x10 + 0x3B8);
			out.flee_cooldown_delta = v.f32(0x10 + 0x3BC);
		}
		if (build == "switch" && size >= 0x10 + 0x42C) {
			out.summon_per_cast = v.i32(0x10 + 0x3C0);
			out.summon_life = v.f32(0x10 + 0x3C4);
			out.summon_max_alive = v.i32(0x10 + 0x3C8);
			out.summon_max_total = v.i32(0x10 + 0x3CC);
			for (int i = 0; i < 6; i++) {
				out.summon_actors[i] = v.i32(0x10 + 0x414 + 4 * uint64_t(i));
			}
		}
		if (build == "switch" && size >= 0x10 + 0x464) {
			for (int i = 0; i < 3; i++) {
				out.target_styles[i] = v.i32(0x10 + 0x458 + 4 * uint64_t(i));
			}
		}
		if (build == "switch" && size >= 0x10 + 0x488) {
			std::vector<TagRecord> tags;
			try {  // a map that cannot be read leaves the rest of the monster as it is
				bin::Pair pair = v.pair(0x10 + 0x480, "monster tag map pair");
				if (pair.size != 0) {
					v.pair_data(pair, "monster tag map");
					bin::read_tag_records(v, pair.file_offset(), pair.file_offset() + pair.size, "monster", true, tags);
				}
				out.tags_read = true;
			} catch (const bin::FormatError &) {
			}
			for (const TagRecord &t : tags) {
				if (t.tag == 0x20900 && t.type == 2) {
					out.revived = t.value;
				}
				std::vector<uint8_t> code;
				if (t.type == bin::TAG_FORMULA && t.formula_at != 0) {
					// its head (8 words: the text length at word 5, the code length at word 7), the text
					// padded to 4 bytes, then the code (tags.h skip_formula checked the bounds)
					const uint64_t text_length = v.u32(t.formula_at + 20), code_length = v.u32(t.formula_at + 28);
					const uint64_t code_at = t.formula_at + 32 + ((text_length + 3) & ~uint64_t(3));
					code.assign(v.data + code_at, v.data + code_at + code_length);
				}
				out.tags.push_back(t);
				out.tag_codes.push_back(std::move(code));
			}
		}
		if (size >= 0x10 + 0x3DC) {
			out.lore = v.i32(0x10 + 0x3D8);
			out.inventory = v.i32(0x10 + 0x3D0);
			out.secondary_inventory = v.i32(0x10 + 0x3D4);
		}
		if (build == "switch" && size >= 0x10 + 0x544) {
			out.no_corpse = v.i32(0x10 + 0x540) != 0;
		}
		if (build == "switch" && size >= 0x10 + 0x54C) {
			out.attacker_cap_state = v.i32(0x10 + 0x548);
		}
	} catch (const bin::FormatError &e) {
		error = e.what();
		return false;
	}
	return true;
}

bool parse_condition(const uint8_t *data, size_t size, const std::string &build, Condition &out, std::string &error) {
	out = Condition();
	if (build != "switch") {
		error = "conditions are read on Switch only (" + build + ")";
		return false;
	}
	try {
		bin::View v{ data, size, false };
		const uint64_t r = 0x10;
		v.need(0, r + 0x4D8, "condition record");
		if (v.u32(0) != SIGNATURE) {
			bin::raise("bad SNO signature");
		}
		out.male = v.i32(r + 0xC) != 0;
		out.female = v.i32(r + 0x10) != 0;
		for (int c = 0; c < HERO_CLASSES; c++) {
			out.classes[c] = v.i32(r + 0x14 + 4 * uint64_t(c)) != 0;
		}
		out.story = v.i32(r + 0x30) != 0;
		out.adventure = v.i32(r + 0x34) != 0;
		out.at_max_level = v.i32(r + 0x38) != 0;
		out.below_max_level = v.i32(r + 0x3C) != 0;
		out.level_min = v.i32(r + 0xC4);
		out.level_max = v.i32(r + 0xC8);
		for (int i = 0; i < 5; i++) {
			out.ranks[i] = v.i32(r + 0x148 + 4 * uint64_t(i)) != 0;
		}
		// the other tests (d3sno layouts names; slots of a repeated field share its name)
		static const struct {
			uint32_t at, count, step;
			const char *name;
		} ints[] = { { 0x40, 3, 8, "lore" }, { 0x58, 3, 16, "quest" }, { 0x88, 1, 4, "reward_act" },
			{ 0x8C, 2, 4, "reward_acts" }, { 0x94, 3, 16, "item" }, { 0xCC, 2, 4, "lootee_level" },
			{ 0xD4, 2, 4, "difficulty_level" }, { 0xDC, 2, 4, "rift_tier" }, { 0xE8, 2, 4, "act" },
			{ 0xF0, 2, 4, "players" }, { 0xF8, 1, 4, "world" }, { 0xFC, 1, 4, "level_area" },
			{ 0x100, 1, 4, "quest_range" }, { 0x104, 1, 4, "follower" }, { 0x10C, 3, 8, "label" },
			{ 0x124, 3, 12, "skill" }, { 0x15C, 4, 4, "blood_shards" }, { 0x16C, 15, 4, "monster_actor" },
			{ 0x4A8, 3, 12, "buff_power" }, { 0x4D0, 2, 4, "recipes" } };
		for (const auto &f : ints) {
			for (uint32_t i = 0; i < f.count; i++) {
				int32_t value = v.i32(r + f.at + f.step * i);
				if (value != -1 && value != 0) {
					out.others.push_back(f.name);
					break;
				}
			}
		}
		for (int t = 0; t < 6; t++) {
			if (v.data[r + 0x1A8 + 128 * uint64_t(t)] != 0) {
				out.others.push_back(t < 3 ? "game_flag" : "player_flag");
				break;
			}
		}
	} catch (const bin::FormatError &e) {
		error = e.what();
		return false;
	}
	return true;
}

bool parse_formula_tables(const uint8_t *data, size_t size, const std::string &build, std::vector<float> &out,
		std::string &error) {
	out.clear();
	if (build != "switch") {
		error = "formula tables are read on Switch only (" + build + ")";
		return false;
	}
	try {
		bin::View v{ data, size, false };
		v.need(0, FORMULA_TABLES_SLOT + 8, "formula tables");
		if (v.u32(0) != SIGNATURE) {
			bin::raise("bad SNO signature");
		}
		for (uint64_t row : rows_of(v, FORMULA_TABLES_SLOT, FORMULA_TABLE_ROW, "formula tables")) {
			v.need(row, FORMULA_TABLE_ROW, "formula table row");
			for (int i = 0; i < FORMULA_TABLE_COLUMNS; i++) {
				out.push_back(v.f32(row + 1024 + 4 * uint64_t(i)));
			}
		}
	} catch (const bin::FormatError &e) {
		error = e.what();
		return false;
	}
	return true;
}

bool parse_treasure_class(const uint8_t *data, size_t size, const std::string &build, TreasureClass &out,
		std::string &error) {
	out = TreasureClass();
	if (build != "switch") {
		error = "treasure classes are read on Switch only (" + build + ")";
		return false;
	}
	try {
		bin::View v{ data, size, false };
		v.need(0, 0x10 + 0x34, "treasure class record");
		if (v.u32(0) != SIGNATURE) {
			bin::raise("bad SNO signature");
		}
		out.no_drop_chance = v.f32(0x10 + 0xC);
		out.choose = v.i32(0x10 + 0x10);
		out.forced_level = v.i32(0x10 + 0x14);
		out.ancient_difficulty = v.i32(0x10 + 0x18);
		uint32_t count = v.u32(0x10 + 0x1C);
		bin::Pair p = v.pair(0x10 + 0x28, "modifiers");
		if (uint64_t(p.size) != uint64_t(count) * TREASURE_MODIFIER) {
			bin::raise("modifiers: pair size " + std::to_string(p.size) + " for " + std::to_string(count));
		}
		bin::View mods = v.pair_data(p, "modifiers");
		for (uint32_t i = 0; i < count; i++) {
			uint64_t at = uint64_t(i) * TREASURE_MODIFIER;
			DropModifier m;
			m.kind = mods.i32(at);
			m.sub_treasure = mods.i32(at + 0x4);
			m.chance = mods.f32(at + 0x8);
			m.weight = mods.i32(at + 0xC);
			m.quality = mods.i32(at + 0x10);
			m.label = mods.i32(at + 0x14);
			m.condition = mods.i32(at + 0x1C);
			m.item = mods.i32(at + 0x20);
			m.quantity = mods.i32(at + 0x58);
			m.quantity_range = mods.i32(at + 0x5C);
			m.gold_scale = mods.f32(at + 0x7C);
			m.boss_drop = mods.i32(at + 0x78) != 0;
			m.try_stack = mods.i32(at + 0x74) != 0;
			for (int k = 0; k < 5; k++) {
				m.label_masks[k] = mods.u32(at + 0x60 + 4 * uint64_t(k));
			}
			out.modifiers.push_back(m);
		}
	} catch (const bin::FormatError &e) {
		error = e.what();
		return false;
	}
	return true;
}

}  // namespace d3
