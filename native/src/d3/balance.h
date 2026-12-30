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

#include "tags.h"

namespace d3 {

const int BALANCE_GROUP = 20;
const int32_t BALANCE_ITEM_TYPES = 1, BALANCE_ITEMS = 2, BALANCE_EXPERIENCE = 3, BALANCE_MONSTER_LEVELS = 5,
		BALANCE_HEROES = 7, BALANCE_AFFIXES = 8, BALANCE_LABELS = 11, BALANCE_SOCKETED = 21, BALANCE_LOOT = 12, BALANCE_HANDICAPS = 28,
		BALANCE_SALVAGE = 29, BALANCE_RECIPES = 32, BALANCE_ENCHANT_SCALARS = 46, BALANCE_RIFT_TIERS = 49,
		BALANCE_SET_BONUSES = 33, BALANCE_PARAGON = 40, BALANCE_EXPERIENCE_ALT = 48, BALANCE_TRANSMUTE = 50,
		BALANCE_ITEM_LEVEL_MODIFIERS = 26, BALANCE_QUALITY_CLASSES = 27, BALANCE_HIRELINGS = 4;
const int TREASURE_GROUP = 52;

// A hero level (type 3, experience: slot 0x48, 496-byte rows, one per level from 1; d3sno
// cov_gam_row_fields_switch ExperienceLevel): the experience from this level to the next (DeltaXP,
// i64 +0), life per vitality (+0x14), and per hero class strength, dexterity, intelligence and
// vitality (+0xBC demon hunter, +0xCC barbarian, +0xDC wizard, +0xEC witch doctor, +0xFC monk,
// +0x10C crusader, +0x11C necromancer; 4 i32 each), the quest rewards by tier: experience
// (QuestRewardTier1..7, +0x18..) and gold (QuestRewardGoldTier1..6, +0x34..); the challenge bonus
// experience (+0x58, 5) and gold (+0x6C, 5); the bounty experience (+0x80, 5: kill unique, kill boss,
// event, clear dungeon, camps) and gold (+0x94, 5); per follower class (none, templar, scoundrel,
// enchantress) the attributes awarded at this level (+0x12C, 4 records of str, dex, int, vit) and the
// damage absorbed (+0x16C, 4 floats).
const int HERO_CLASSES = 7;
struct ExperienceLevel {
	int64_t delta_xp = 0;
	float life_per_vitality = 0;
	int32_t stats[HERO_CLASSES][4] = {};
	int32_t quest_xp[7] = {}, quest_gold[6] = {};
	int32_t challenge_xp[5] = {}, challenge_gold[5] = {}, bounty_xp[5] = {}, bounty_gold[5] = {};
	int32_t hireling_stats[4][4] = {};
	int32_t lore_xp[3] = {};  // LoreRewardTier1..3 (+0x4C): learning a page or book of lore
	float hireling_absorb[4] = {};
};

// A follower class (type 4, hirelings: slot 0x168, 88-byte rows; d3sno HirelingEntry): its name, actor
// (+0x18), proxy (+0x1C), summoned actor (+0x20), inventory (+0x24), primary damage attribute (+0x28),
// base strength, dexterity, intelligence, vitality (+0x2C.., floats), crit damage cap (+0x3C), crit
// percent base (+0x40) and cap (+0x44).
struct Hireling {
	std::string name;
	int32_t actor = -1, proxy = -1, summoned = -1, inventory = -1, primary_attribute = -1;
	float stats[4] = {};
	float crit_damage_cap = 0, crit_base = 0, crit_cap = 0;
	float looks[3] = {};  // +0x4C the hero's levels from which it wears its light, medium and heavy look
};

// Gold by level (type 12, loot distribution: slot 0xC8, 92-byte rows; LootDistEntry): the level
// (+0), the weights of no, small and large gold (+4, +8, +0xC), their minimums (+0x10..) and ranges
// (+0x1C..), and the item quality chances (+0x28, 11 floats: inferior, normal, superior, magic with 1,
// 2 and 3 affixes, rare with 4, 5 and 6, legendary, special; d3sno LootDistEntry InferiorChance..).
const int ITEM_QUALITIES = 11;
struct LootLevel {
	int32_t level = 0;
	int32_t weight[3] = {}, min[3] = {}, delta[3] = {};
	float quality[ITEM_QUALITIES] = {};
};
// An item level modifier (type 26, slot 0x128, 92-byte rows; d3sno ItemLevelModifier): the loot level
// minus the item's level (+0) and a scalar per item quality (+4, 11 floats, the loot distribution's order).
struct ItemLevelModifier {
	int32_t level_difference = 0;
	float scalar[ITEM_QUALITIES] = {};
};
// A quality class (type 27, slot 0x138, 120-byte rows; d3sno QualityClass): its name, a scalar per item
// quality (+0x1C, 11 floats) and an amount added after it (+0x48, 11 floats).
struct QualityClass {
	std::string name;
	float scalar[ITEM_QUALITIES] = {}, add[ITEM_QUALITIES] = {};
};

// A treasure class (.trs, group 52, d3sno layouts treasure_class; record at 0x10): the chance that
// nothing drops (+0xC), how its modifiers are picked (+0x10: 0 one of by weight, 1 all of by chance, 2
// all of shared, 3 one of shared), a forced item level (+0x14) and its drop modifiers (count +0x1C,
// pair +0x28, 132 bytes each, d3sno drop_modifier): drop kind +0 (0 treasure class, 1 item label, 2
// item, 3 legendary, 4 class-targeted legendary), sub treasure class +4, chance +8, weight +0xC,
// quality class row +0x10, item label +0x14, condition (group 51) +0x1C, item row (gbid) +0x20, quantity +0x58, label masks +0x60 (5 words) and its random extra +0x5C, gold
// multiplier +0x7C.
// The boss-specific-drop flag: the bool at +0x78 (d3sno drop_modifier boss_drop).
struct DropModifier {
	int32_t kind = -1, sub_treasure = -1, weight = 0, label = -1, condition = -1, quality = -1, item = -1, quantity = 0, quantity_range = 0;
	bool boss_drop = false, try_stack = false;  // +0x74: added to an earlier drop of the same item
	float chance = 0, gold_scale = 0;
	uint32_t label_masks[5] = { 0, 0, 0, 0, 0 };  // +0x60
};
struct TreasureClass {
	float no_drop_chance = 0;
	int32_t choose = -1, forced_level = 0, ancient_difficulty = -1;  // +0x18: a bag's, for its ancients (-1 the game's)
	std::vector<DropModifier> modifiers;
};
// A condition (.cnd, group 51, d3sno layouts condition; record at 0x10, 1240 bytes): the tests d3sno's
// evaluate_condition checks (male +0xC, female +0x10, one bool per hero class +0x14 (7), player level
// minimum and maximum +0xC4/+0xC8, 0 no limit), the mode and level tests (story +0x30, adventure +0x34,
// at maximum level +0x38, below it +0x3C), the monster rank tests (+0x148 normal, champion, rare,
// unique, boss), and the names of the other tests that are set (an i32 not -1 or 0, a text not empty:
// d3sno _is_set), which are not evaluated here.
const int CONDITION_GROUP = 51;
struct Condition {
	bool male = false, female = false;
	bool classes[HERO_CLASSES] = {};
	int32_t level_min = 0, level_max = 0;
	bool story = false, adventure = false, at_max_level = false, below_max_level = false;
	bool ranks[5] = {};
	std::vector<std::string> others;
};
bool parse_condition(const uint8_t *data, size_t size, const std::string &build, Condition &out, std::string &error);

// The formula tables (PowerFormulaTables.gam, type 36): each row's 76 values.
const int FORMULA_TABLE_COLUMNS = 76;
bool parse_formula_tables(const uint8_t *data, size_t size, const std::string &build, std::vector<float> &out,
		std::string &error);

bool parse_treasure_class(const uint8_t *data, size_t size, const std::string &build, TreasureClass &out,
		std::string &error);

// A difficulty (type 28, handicap levels: slot 0x148, 32-byte rows, d3sno cov_gam_row_fields_switch
// HandicapLevel): the monsters' health and damage scalars, magic and gold find, experience bonus.
struct Handicap {
	float health = 1, damage = 1, magic_find = 0, gold_find = 0, xp_bonus = 0;
};
const int MONSTER_GROUP = 25;

// A greater rift tier (type 49, tiered loot run levels: slot 0x218, 56-byte rows, d3sno
// cov_gam_row_fields_switch TieredLootRunLevel): the monsters' health and damage scalars, magic and gold
// find, experience bonus, legendary drop bonus, blood shard bonus, ancient legendary chance, gem
// upgrade charges (+0x20), experience reduction scalar (+0x34).
struct RiftTier {
	float health = 1, damage = 1, magic_find = 0, gold_find = 0, xp_bonus = 0, legendary_bonus = 0;
	float blood_shard_bonus = 0, ancient_chance = 0, xp_reduction = 0;
	int32_t gem_upgrades = 0;
	int64_t empower_cost = 0;  // gold an empowered rift of the tier costs (+0x28)
};

struct ItemType {
	std::string name;
	int32_t gbid = -1;
	int32_t parent = -1;  // the parent type's gbid, -1 for none
	uint32_t flags = 0;   // Usable, AlwaysMagic, Usable<class>... (bits as stored)
	int32_t body_slots[4] = { 0, 0, 0, 0 };  // gBodySlots values
	int32_t labels[5] = { -1, -1, -1, -1, -1 };  // +0x4C
	int32_t max_sockets = 0;  // +0x24 MaxSockets
	int32_t enchant_level = 0;  // +0x20 the Mystic's level needed to enchant one; 0: its parent's
	// +0x3C InherentAffix1..3 (affix gbids) and +0x48 InherentAffixFamily1 (a family gbid); -1 or 0 none
	int32_t inherent_affixes[3] = { -1, -1, -1 };
	int32_t inherent_family = -1;
};

struct AffixAttribute {
	int32_t attribute = -1, param = -1;
	std::vector<uint8_t> code;
};
struct Item {
	std::string name;
	int32_t gbid = -1;
	int32_t set = -1;  // +0x80 Set: the set it belongs to (the set bonuses' Set gbid), -1 none
	int32_t actor = -1;  // SNO handle of the item's actor (group 1), -1 for none
	int32_t type = -1;   // its item type's gbid
	// +0x20 flags (bit 4 NoRandomDrop as d3sno lists the flags), item level +0x28, required level +0x5C,
	// labels +0xB4 (5), damage minimum and range +0xCC/+0xD0, attacks a second +0xDC, armor +0xE0
	uint32_t flags = 0;
	int32_t level = 0, required_level = 0;
	int32_t labels[5] = { -1, -1, -1, -1, -1 };
	float damage_min = 0, damage_delta = 0, attacks_per_second = 0, armor = 0;
	float damage_min_variance = 0, damage_delta_variance = 0, armor_delta = 0;  // what each copy rolls on top
	int32_t base_item = -1;  // the item (gbid) whose damage and armour it takes (+0x7C)
	// a legendary's: random affixes besides its own (+0x34), its drop weight (+0x164), its six affix
	// families (+0x188, gbids as the affixes' AffixFamily0, -1 none) and their levels (+0x1A0)
	int32_t bonus_affixes = 0, legendary_weight = 0;
	int32_t max_stack = 0;  // +0x44: how many share one place (0 or 1: none)
	int32_t cost = 0, sell_override = 0;  // +0x48 Cost, +0x54 SellOverrideCost (gold)
	// +0x4C CostAlt: the price in a vendor's special currency (Kadala's Blood Shards); +0x84
	// RandomItemTreasureClass (group 52, -1 none): a mystery item's roll (d3sno ItemDefinition)
	int32_t cost_alt = 0, random_item_treasure = -1;
	int32_t bonus_major = 0, bonus_minor = 0;  // +0x38, +0x3C: random primary and secondary affixes
	int32_t affix_level = 0;  // +0x30 AffixLevel: the affix level bonus over the item's level
	int32_t legendary_families[6] = { -1, -1, -1, -1, -1, -1 };
	int32_t legendary_levels[6] = { 0, 0, 0, 0, 0, 0 };
	// its own attributes (ptAttributes: the pair at +0x108, 24-byte specifiers as an affix's)
	std::vector<AffixAttribute> attributes;
	// A legendary gem: its upgrade attribute (+0x260 attribute, +0x264 param, formula pair +0x270) and
	// its secondary effect (+0x278, +0x27C, formula pair +0x288) from rank +0x290 on, its highest rank
	// +0x294 (d3sno cov_gam_row_fields_switch ItemDefinition Jewel*).
	AffixAttribute jewel_upgrade, jewel_secondary;
	int32_t jewel_secondary_rank = 0, jewel_max_rank = 0;
	// the artisans' (d3sno cov_gam_row_fields_switch ItemDefinition): MaxSockets +0x40, EnchantAffixCost
	// +0x6C (X1 +0x70), TransmogCost +0x78, salvage treasure classes normal/magic/rare +0x88 (group 52,
	// -1 none), the enchant ingredients (count +0x1F0, six [gbid, quantity] from +0x1F4; X1 +0x224/+0x228)
	int32_t rare_prefix = -1, rare_suffix = -1;  // the string lists of its rare names' words
	int32_t max_sockets = 0, enchant_cost = 0, enchant_cost_x1 = 0, transmog_cost = 0;
	int32_t salvage[3] = { -1, -1, -1 };
	// IdentifyCost +0x50, CrafterRequiredLevel +0x60, Base Durability +0x64 and DurabilityVariance
	// +0x68, TransmogUnlockCrafterLevel +0x74, RecipeToGrant +0x11C (10 recipe gbids, a plan's) and
	// TransmogsToGrant +0x144 (8 item gbids)
	int32_t identify_cost = 0, crafter_level = 0, durability = 0, durability_variance = 0, transmog_level = 0;
	std::vector<int32_t> recipes_granted, transmogs_granted;
	// StartEffect +0x9C and MainEffect +0x298 (group 14, effect groups; -1 none) and the portrait's
	// pictures as image hashes: background +0xA4, health bar +0xA8, banner +0xAC, frame +0xB0
	int32_t skill0 = -1;  // +0xE8: a weapon's own attack (a power, group 29)
	int32_t start_effect = -1, main_effect = -1, portrait[4] = { 0, 0, 0, 0 };
	std::vector<std::pair<int32_t, int32_t>> enchant_ingredients, enchant_ingredients_x1;
};
// An artisan's recipe (type 32, recipes: slot 0x1B8, 96-byte rows; d3sno RecipeEntry): its recipe
// (+0x18, group 49), crafter (+0x1C: 0 blacksmith, 1 jeweler, 2 mystic, gCrafterTypes), flags (+0x20),
// level (+0x24), gold cost (+0x28) and up to six ingredients (count +0x2C, [gbid, quantity] from +0x30).
struct RecipeEntry {
	std::string name;
	int32_t gbid = -1, recipe = -1, crafter = -1, flags = 0, level = 0, cost = 0;
	std::vector<std::pair<int32_t, int32_t>> ingredients;
};
// Salvage by item level (type 29, slot 0x158, 16-byte rows; ItemSalvageLevel): the treasure classes
// for a normal, magic, rare and legendary item.
struct SalvageLevel {
	int32_t treasure[4] = { -1, -1, -1, -1 };
};

// A hero class (type 7, heroes: slot 0x98, 264-byte rows; HeroData): male and female actors (+0x18,
// +0x1C), the attribute that drives its damage (+0x48: 0 strength, 1 dexterity, 2 intelligence, as
// d3sno's enum lists the attributes), strength, dexterity, intelligence and vitality at level 1
// (+0x54..+0x60), life (+0x64) and life per level (+0x68), primary resource base (+0x78), and the
// critical hit's damage cap (+0xA8), chance at base (+0xAC) and chance cap (+0xB0) (d3sno's HeroData).
struct Hero {
	std::string name;
	int32_t male = -1, female = -1, primary_attribute = -1;
	float stats[4] = { 0, 0, 0, 0 };
	float life = 0, life_per_level = 0, resource = 0;
	float crit_damage_cap = 0, crit_percent_base = 0, crit_percent_cap = 0;
	// the row's four-byte fields from +0x18 on as floats, field k at +0x18 + 4k (d3sno
	// cov_gam_row_fields_switch.tsv names them: ClassDamageReductionPercent +0x70, PrimaryResourceBase
	// +0x78, ...; the SNO, enum and integer fields up to +0x50 as their whole values)
	std::vector<float> columns;
};

// A label (type 11, labels: slot 0xB8, 32-byte rows): its name and index (+0x18).
struct Label {
	std::string name;
	int32_t index = -1;
};

// An item affix (type 8, affixes: slot 0x88, 544-byte rows; d3sno cov_gam_row_fields_switch
// AffixTableEntry): its frequency (+0x1C), affix levels (+0x4C, +0x50), required level (+0x5C), first
// family (+0x7C), the item types it may roll on (+0xA4, 24 gbids, -1 unused), its quality levels
// (+0x164), its type (+0x168) and group (+0x218), and four attributes from +0x170, 24 bytes each: the
// attribute id (+0), its parameter (+4) and the formula's code, the pair at +0x10.
struct Affix {
	std::string name;
	int32_t frequency = 0, level_min = 0, level_max = 0, required_level = 0, family = -1;
	int32_t cost = 0;  // +0x54 Cost: what the affix adds to an item's price
	int32_t quality = 0, affix_type = 0, group = 0;
	// the frequency weight per class (+0x20, 11: demon hunter, barbarian, wizard, witch doctor, monk,
	// crusader, necromancer, no hireling, templar, scoundrel, enchantress), the legendary uprank affix
	// (+0x70, a gbid), the second family (+0x80) and the class the affix is for (+0x84, gPlayerClasses, -1 any)
	int32_t class_frequency[11] = {};
	int32_t effect_type = -1, effect_level = 0;  // the glow it gives a weapon, and how strong
	int32_t uprank = -1, family2 = -1, player_class = -1;
	int32_t converts_to = -1;             // +0x6C: what it is instead on a legendary of a type it does not allow
	int32_t exclusion = -1, excluded[6];  // +0x88 its category; +0x8C the categories it does not go with
	std::vector<int32_t> legendary_types;  // +0x104: the types it allows besides, on a legendary
	int32_t rare_prefix = -1, rare_suffix = -1;  // the string lists of the words it lends a rare item's name
	std::vector<int32_t> allowed_types;
	std::vector<AffixAttribute> attributes;
};
// What a socketed item gives (type 21, socketed effects: slot 0x108, 1176-byte rows; d3sno
// SocketedEffectsTableEntry): the gem (+0x18, an item gbid), the item type it is set in (+0x1C) and
// three attributes from +0x20, 24 bytes each (attribute, parameter, formula code at the pair +0x10).
struct SocketedEffect {
	std::string name;
	int32_t item = -1, item_type = -1;
	std::vector<AffixAttribute> attributes;
};
// A set's bonus (type 33, slot 0x178, 224-byte rows; d3sno SetItemBonusTableEntry): the set (+0x18,
// the gbid the items' Set names), how many of its pieces it needs (+0x1C) and eight attributes from
// +0x20, 24 bytes each (attribute, parameter, formula code at the pair +0x10).
struct SetBonus {
	std::string name;
	int32_t set = -1, required = 0;
	std::vector<AffixAttribute> attributes;
};
// A paragon bonus (type 40, slot 0x1E8, 400-byte rows; d3sno ParagonBonus): its most points (+0x18),
// four attributes from +0x20 (24 bytes each, as a set bonus's), its category (+0x80: 0 core, 1
// offense, 2 defense, 3 utility), place in the category (+0x84), hero class (+0x88, gPlayerClasses,
// -1 every class) and icon name (+0x8C, 256 bytes).
struct ParagonBonus {
	std::string name, icon;
	int32_t points_max = 0, category = 0, index = 0, player_class = -1;
	std::vector<AffixAttribute> attributes;
};
// A Kanai's cube recipe (type 50, slot 0x228, 136-byte rows; d3sno TransmuteRecipe): its action
// (+0x18, gTransmuteRecipeActionTypes), up to eight ingredients from +0x1C (12 bytes each: kind,
// value, quantity; the count at +0x7C), its page (+0x80) and hidden flag (+0x84).
struct TransmuteRecipe {
	std::string name;
	int32_t action = 0, page = 0, hidden = 0;
	std::vector<std::vector<int32_t>> ingredients;  // [kind, value, quantity]
};
struct BalanceFile {
	int32_t type = -1;  // the table type word
	std::vector<ItemType> item_types;  // type 1 only
	std::vector<Item> items;           // type 2 only
	// type 5 (monster levels, slot 0x78, 240-byte rows, one per level from 1): each row's health
	// minimum, the f32 at +0x14 (d3sno balance _MONSTER_HEALTH_AT, what formula class 101 reads)
	std::vector<float> monster_health;
	std::vector<Handicap> handicaps;  // type 28, in the game's order (the easiest first)
	std::vector<RiftTier> rift_tiers;  // type 49, tier 1 first
	std::vector<float> monster_damage;        // type 5: each row's Dmg (+0x2C)
	std::vector<float> monster_damage_delta;  // type 5: each row's DmgDelta (+0x30)
	std::vector<float> monster_console_health;  // type 5: ConsoleHealthScalar (+0xD4)
	std::vector<float> monster_console_damage;  // type 5: ConsoleDamageScalar (+0xD8)
	std::vector<float> monster_xp;            // type 5: each row's Exp (+0xAC)
	// type 5: each row's 60 four-byte columns as floats (column k at +4k; d3sno
	// cov_gam_row_fields_switch.tsv names them: Armor +0x28, DmgFire +0x34, ResistPhysical +0xB0, ...)
	std::vector<std::vector<float>> monster_rows;
	std::vector<ExperienceLevel> experience;  // type 3
	std::vector<Hireling> hirelings;          // type 4
	std::vector<LootLevel> loot;              // type 12
	std::vector<ItemLevelModifier> level_modifiers;  // type 26
	std::vector<QualityClass> quality_classes;       // type 27
	std::vector<Label> labels;                // type 11
	std::vector<Hero> heroes;                 // type 7
	std::vector<Affix> affixes;               // type 8
	std::vector<SocketedEffect> socketed;     // type 21
	std::vector<RecipeEntry> recipes;         // type 32
	std::vector<SalvageLevel> salvage;        // type 29
	std::vector<std::pair<int32_t, float>> enchant_scalars;  // type 46: [use count, cost multiplier]
	std::vector<SetBonus> set_bonuses;          // type 33
	std::vector<ParagonBonus> paragon;          // type 40
	std::vector<int64_t> experience_alt;        // type 48: each paragon level's DeltaXP (i64 +0)
	std::vector<TransmuteRecipe> transmute;     // type 50
};

// A monster (.mon, d3sno records "monster"; record at 0x10): its flags (+0xC: bit 0 unique, 1 large,
// 2 elite, 3 hireling or pet, 4 female, 5 boss), actor (+0x10), monster type (+0x18), race (+0x1C),
// awareness radius when idle (+0x24) and in combat (+0x28), target abandon time (+0x2C, seconds), warn-others
// radius (+0x30) and require line of sight for all targets (+0x34, 0 or 1), and its attribute modifier slots (+0x44 on Switch and x360, 146 floats; +0x54 on ps3, 142),
// indexed as d3sno's monster_attribute_indices.tsv (4 GBA_HITPOINTS, 5 GBA_HITPOINTS_FACTOR_LEVEL).
struct Monster {
	uint32_t flags = 0;
	int32_t actor = -1;
	int32_t type = -1;
	int32_t race = -1;
	float idle_radius = 0, combat_radius = 0;
	int32_t bar_with_owner = 0;  // its life bar shows with its owner's (+0x550, bShowHealthBarWithOwnerOnConsole)
	float abandon_time = 0, warn_radius = 0;
	int32_t require_los = 0;
	std::vector<float> modifiers;
	// Switch (d3sno layouts nx monster, record-relative): gold granted (+0x2A4) and the treasure
	// classes (group 52, -1 none) first kill (+0x39C), normal (+0x3A0), rare (+0x3A4), champion
	// (+0x3A8) and champion minion (+0x3AC); left at their defaults in a shorter record.
	int32_t gold = 0;
	int32_t attacker_cap_state = -1;  // snoAIStateAttackerCapReached (+0x548, AIState): merged onto its brain
	bool no_corpse = false;  // bDoesNotDropNecroCorpse (+0x540): leaves a necromancer none
	int32_t treasure[5] = { -1, -1, -1, -1, -1 };
	// its flee roll when an ally dies near it (Switch): chance (+0x3B4, 0..1), cooldown min (+0x3B8,
	// seconds) and its random extra (+0x3BC); 0 in a shorter record.
	float flee_chance = 0, flee_cooldown = 0, flee_cooldown_delta = 0;
	// a vendor's goods (d3sno layouts nx monster): Inventory +0x3D0 and Secondary Inventory +0x3D4
	// treasure classes (group 52, -1 none)
	int32_t inventory = -1, secondary_inventory = -1;
	// its summons (Switch): per cast (+0x3C0), lifetime in seconds (+0x3C4), most alive at once
	// (+0x3C8) and in all (+0x3CC), and up to six summoned actors (+0x414, group 1, -1 none)
	int32_t summon_per_cast = 0, summon_max_alive = 0, summon_max_total = 0;
	float summon_life = 0;
	int32_t summon_actors[6] = { -1, -1, -1, -1, -1, -1 };
	// the bestiary lore entry learnt by killing it (group 59, -1 none): record +0x3D8 in every build
	int32_t lore = -1;
	// its AI target styles (Switch, d3sno layouts nx MonsterDefinition eAITargetStyleNormal 1112 = +0x458,
	// Champion +0x45C, Rare +0x460): 0 closest plus threatened .. 10 melee pet; -1 when not read
	int32_t target_styles[3] = { -1, -1, -1 };
	// from its tag map (d3sno layouts nx monster tag_map, record +0x480; d3sno cov_tags monster 0x20900
	// TAG_MONSTER_NECRO_REVIVED_MONSTER_SNO, an actor): what a necromancer's Revive raises from its
	// corpse (group 1, -1 none); `tags_read` false when the map could not be read
	int32_t revived = -1;
	bool tags_read = false;
	// every record of that map (braki2 350, 351: the generic attack groups 0x20100..0x2080E and their
	// AI states), and for each formula record its compiled code (tag_codes, same order; empty otherwise)
	std::vector<TagRecord> tags;
	std::vector<std::vector<uint8_t>> tag_codes;
};

bool parse_monster(const uint8_t *data, size_t size, const std::string &build, Monster &out, std::string &error);

// d3sno's gbid: the case-insensitive hash33 of the name (cut to 255 bytes) as signed 32-bit; -1 for "".
int32_t gbid(const std::string &name);

// Reads the item types or items of a .gam file. Other table types parse to an empty file (their
// type word set); false with `error` for a damaged file or a build other than Switch.
bool parse_balance(const uint8_t *data, size_t size, const std::string &build, BalanceFile &out,
		std::string &error);

}  // namespace d3
