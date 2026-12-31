## Loot, experience and hero levels from the game balance tables (D3Game.balance_info,
## treasure_class_info, monster_info; layouts from d3sno).
##
## A monster's drop is its normal treasure class (.mon, d3sno layouts monster +0x3A0). A treasure
## class drops nothing with its no-drop chance; otherwise it picks one of its modifiers by weight
## (choose kinds 0 and 3) or rolls each by its chance (1 and 2). A modifier is a nested treasure class
## (kind 0), a random item by label (1), one item (2), a random legendary (3) or one the looter's class
## can use (4; none: any). It runs its quantity (+0x58) plus a random 0 to its extra (+0x5C) times (a
## kind-2 item once). A modifier with a condition file (+0x1C) takes part only when the player meets it
## (passes()). The art test, beta quest and placeholder item tables are left out.
## Legendaries come only from these entries: in a "one of" class each legendary entry is tried first,
## in order, at its weight's share of all the weights times legendary_scale() plus the pity bonus
## (pity_bonus); one that fails drops out of the weighted pick. In an "all of" class a legendary entry
## (kind 3 or 4, a kind-2 legendary, or the boss-specific-drop flag +0x78) rolls its own chance the
## same way. A legendary that drops resets the pity time unless its chance was a sure one.
## A label is a bit number into the five 32-bit label words (our reading: the label 46 of
## NormalGold is word 1 bit 14, the bit only the item type Gold sets; label 1 is Melee's bit): an item
## carries the labels of its item type and the types above it. Among the items with the bit, not
## flagged as never dropping, one is picked by its item drop table weight at the loot level
## (_item_by_label). Gold is the label of the Gold item type: an amount from the loot distribution row
## of the level (gold()), times the modifier's gold multiplier and the gold find. A treasure class's
## no-drop chance is raised to the monster file's no-drop scale (roll).
##
## Experience: a kill gives the monster levels table's Exp at the monster's level, times one plus the
## difficulty's bonus; a hero level ends after the experience table's DeltaXP. A hero class's
## (Characters.gam) strength, dexterity, intelligence and vitality start at its level-1 values and grow
## each level N reached by the experience table's row N for its class (no points to spend); its life
## is its base, plus life per level above 1, plus vitality times the level's life per vitality (our
## reading of the fields). Its damage is scaled by one plus its primary attribute / 100 (our reading).
##
## Item quality (roll_quality): the loot distribution row of the loot level (LootDistribution.gam,
## "quality": 11 chances, inferior, normal, superior, magic with 1-3 affixes, rare with 4-6, legendary,
## special), each times the item level modifier of loot level - item level (ItemLevelModifiers.gam; no
## row: the item is normal), then the treasure class entry's quality class (QualityClasses.gam: scalar
## times the chance plus add; a nested class hands its class down to entries without one), then
## 1 + Magic Find x MF_SHARE (0.3 for the rares, 1 for the rest). The qualities are walked from special
## down to inferior (legendary skipped), each with its own draw; inferior wins when reached. An item type
## flagged always magic is at least magic-1, one flagged never magic stays normal.
## Affixes (1xx_AffixList.gam, D3Game.balance_info "affixes"): a quality's count (AFFIX_COUNTS) split
## into majors and minors (affix_split), plus the item row's bonus major, minor and random counts, at
## most MAX_AFFIXES; the item type's inherent affixes first. An affix qualifies when its level range
## holds the affix level (item level + max(row AffixLevel, loot level - item level)), its quality mask
## holds the item's quality, its group fits the draw (AffixGroup 0 major, 1 minor; our reading from the
## names: Str, Damage 0; Gold, Thorns 1), its allowed types hold the item's type or a parent, neither of
## its two families is on the item, its class (+0x84) does not clash with a class affix on the item,
## and (the second draw of a 2- or 3-affix magic item) its AffixType (0 prefix, 1 suffix: the
## Unknown/RecognizedPrefix and -Suffix rows) differs from the first's. It is picked by frequency times
## its class weight (+0x20) for the looter's class (ours: the targeted rare and magic chances are not
## read; no class known: no class weight). An attribute's value is its
## formula run with the item level (formula class 2) and the item's seed, so that the item's affix
## gbids and seed (kept in the save's base_affixes and seed) give the same values when read again.
##
## Legendary and unique items (item flags 0 and 2) never drop by label; a legendary entry (above)
## drops one of them (legendary_drop). Its target class: a class-targeted entry (kind 4) the looter's;
## a random one (kind 3) by smart loot: below the hero's Targeted_Legendary_Chance (a whole percent)
## the looter's, and the chance goes back to the globals' base; else one of the 7 classes at random
## and the chance grows by the globals' increment plus 0 to its delta. Among the rows with a legendary
## drop weight (+0x164), at most the loot level (no slack), with the entry's labels (+0x14, +0x18,
## when set), not test or deprecated, hardcore-only only for a hardcore hero, torment-only only from
## Torment or in a greater rift, not season-locked (+0x25C; ours: no seasons), one is picked by its
## weight times its class weight for the target (+0x168, 7 ints: DemonHunter, Barbarian, Wizard,
## WitchDoctor, Monk, Crusader, Necromancer). None: again with no class and no class weights; none
## still: an item by the entry's label. A legendary for another class than the looter's (not a
## follower's special item) is never primal. Its item level: legendary_level of the loot level.
## Its affixes are its own: for each of its legendary affix families (+0x188) the family's affix (of
## any affix table) with the highest minimum level at most the legendary item level (family_affix;
## the row's family level +0x1A0 only when made with no loot level: crafted, Kadala's), plus its bonus
## affixes (+0x34) and its major and minor ones (+0x38, +0x3C) drawn with the target class's affix
## class weights; each upranked; its own attributes (ptAttributes) count too. Quest items (type Quest)
## never drop; the quest scripts give them (main.gd give_quest_item).
extends RefCounted

const SkillsLib := preload("res://viewer/skills.gd")

## Kadala's mystery items' legendary chance (main.gd reveal_mystery; ours), times the difficulty's
## multiplier. Drops have no flat chance: their treasure classes' legendary entries give them.
const LEGENDARY_ODDS := 0.02
## The globals' legendary chance multipliers by difficulty (globals.gd), set by main; the difficulty.
var legendary_multipliers: Array = []
## The legendary entries' factors (main.gd sets them as items drop): whether the hero is in a rift (x2,
## a Nephalem or a greater one), and in a greater rift its tier's legendary drop bonus (tiered loot run
## levels; the factor is 1 + it, and the difficulty's multiplier is not used there), -1 outside.
var in_rift := false
var rift_legendary_bonus := -1.0
## The pity timer (Item_Unlucky_Bonus_Secs / _Allow): every durability loss tick (globals' durability
## loss frequency, seconds) with a kill that gave experience adds the tick; the bonus is the globals'
## unlucky chance per hour (server data +508) times the hours past the unlucky minimum (+504; the two
## fields just before the legendary multipliers). Kept for the session only (ours: not saved).
var unlucky_secs := 0.0
var unlucky_tick := 1.0
var unlucky_min_hours := 1.0
var unlucky_per_hour := 0.0
## A roll with magic and gold find suppressed (a mystery item's, Kadala's; braki2 144, main.gd sets it
## for the roll): a legendary entry takes its natural chance with none of the factors (legendary_scale
## 1), no pity bonus and no pity reset (legendary_hit); a kind-3 entry's legendary is a plain pick by
## the rows' legendary weights with no class weights, though its smart-loot counter still moves; a kind-4
## entry keeps the hero's class weights (legendary_drop; braki2 236).
var suppress_find := false
var _unlucky_window := -1
## Ancient legendaries (ancient_roll): only when the legendary item level is at least ANCIENT_LEVEL
## (the drop's level, not the hero's). The chance: a greater rift's tier's (rift_ancient_chance), else
## by difficulty: none from Normal to Master, from Torment I the globals' arAncientLegendaryChance at
## difficulty - TORMENT_1 (13 entries, Torment I to XIII); a crafted one the globals' crafter chance. An
## ancient is primal (flPrimalAncientLegendaryChance) once the hero's best solo greater rift reaches
## nMinimumAchievedRiftLevelToRollPrimalAncients, and not when the drop is primal-locked.
## What it changes (restore): the formulas' item level is the legendary item level + 1 (+ 2 for an
## ancient or primal), each affix is upranked once more when its uprank affix has another step
## (uprank), and a primal's formulas run at their maximum. No scale on the row's damage and armour.
const ANCIENT_LEVEL := 70
const TORMENT_1 := 4
var ancient_chances: Array = []
var crafter_ancient_chance := 0.0
var rift_ancient_chance := -1.0  # in a greater rift its tier's ancient chance (main.gd sets it), else -1
var primal_chance := 0.0
var primal_level := 70
var rift_best := 0   # the hero's best greater rift tier (main.gd sets it)
var difficulty := 0
## Never a legendary drop: test only 8, deprecated 9 (as NEVER_DROPS). Hardcore only 19, torment only
## 21 and tiered loot run only 23 by the game (legendary_allowed; 23 ours: in a greater rift only).
const NEVER_LEGENDARY := (1 << 8) | (1 << 9)
const FLAG_HARDCORE_ONLY := 1 << 19
const FLAG_TORMENT_ONLY := 1 << 21
const FLAG_TIERED_RIFT_ONLY := 1 << 23
## Smart loot (legendary_drop): the hero's Targeted_Legendary_Chance, a whole percent (main.gd keeps it
## with the hero; -1: not set yet, the base then, ours), and the globals' base, increment and its random
## extra (server data +468, +472, +476).
var targeted_legendary := -1
var targeted_base := 0
var targeted_increment := 0
var targeted_delta := 0
var hardcore := false  # the hero's (hardcore-only legendaries; main.gd sets it)
## The per-class legendary drop weights' order in an item row (ItemDefinition +0x168, 7 ints:
## DemonHunterDropWeight ... NecromancerDropWeight), by class_key of the HeroData name.
const CLASS_WEIGHT_ORDER := ["demonhunter", "barbarian", "wizard", "witchdoctor", "monk", "crusader", "necromancer"]
## The followers' special items' types: a legendary of one is never primal-locked.
const FOLLOWER_SPECIALS := ["TemplarSpecial", "ScoundrelSpecial", "EnchantressSpecial"]
## Item rows read from the Items tables' bytes (item_extras: fields the balance reader leaves out;
## Switch: slot 0x38, 696-byte rows): the class weights (+0x168), nSeasonRequiredToDrop (+0x25C),
## VacuumPickup (+0x2A4).
const ITEMS_SLOT := 0x38
const ITEM_ROW := 696
const ITEM_CLASS_WEIGHTS := 0x168
const ITEM_SEASON := 0x25C
const ITEM_VACUUM := 0x2A4
var item_files: Array = []  # [file, first index in items, its row count]
var _extras_read := false

const AFFIX_TABLE := "1xx_AffixList.gam"
## Affix attributes the hero's numbers use (Switch attribute ids, d3sno ps3_attributes switch_id).
## life_percent: Hitpoints_Max_Percent_Bonus_Item (a share, 0.1 = 10%); damage_bonus:
## Damage_Weapon_Bonus_Flat; life_on_hit: Hitpoints_On_Hit; xp_bonus: Experience_Bonus_Percent (a
## share); xp_flat: Experience_Bonus (experience per kill); gold_find: Gold_Find (a share); sockets: Sockets.
const AFFIX_STATS := {1203: "strength", 1204: "dexterity", 1205: "intelligence", 1206: "vitality",
		34: "armor", 135: "life_percent", 239: "damage_bonus", 347: "life_on_hit", 78: "xp_bonus", 77: "xp_flat",
		50: "gold_find", 386: "sockets",
		# a weapon's bleed on hit (Switch attribute ids, d3sno's attribute table): its chance, damage
		# base and delta (Weapon_On_Hit_Bleed_Proc_Chance / _Damage_Base / _Damage_Delta)
		1143: "bleed_chance", 1144: "bleed_damage", 1145: "bleed_delta",
		# defence (Switch attribute ids, d3sno's attribute table): block chance (Block_Chance_Item,
		# _Bonus_Item; Block_Chance_Uncapped_Bonus), block amount (Block_Amount_Item_Min, _Delta,
		# _Item_Bonus; Block_Amount_Bonus_Percent), dodge (Dodge_Chance_Bonus, _Melee, _Ranged,
		# _Additive), absorb (Damage_Absorb_Percent, _All), the reductions (Damage_Percent_Reduction_From_
		# Ranged, _Melee, _Elites) and thorns (Thorns_Percent, _Percent_All, Thorns_Fixed)
		264: "block_chance", 263: "block_chance", 266: "block_uncapped", 272: "block_min",
		273: "block_delta", 274: "block_min", 269: "block_percent", 275: "dodge_chance",
		276: "dodge_melee", 277: "dodge_ranged", 278: "dodge_additive", 257: "absorb_physical",
		752: "absorb_all", 1123: "ranged_reduction", 1124: "melee_reduction", 1126: "elite_reduction",
		331: "thorns_percent", 332: "thorns_percent", 334: "thorns",
		# health globes (Switch ids, d3sno's x360 attribute table): Health_Globe_Bonus_Chance and
		# Health_Globe_Bonus_Mult_Chance (shares)
		82: "globe_chance", 83: "globe_chance_mult",
		# what a health globe gives (braki2 141): Health_Globe_Bonus_Health (life per globe),
		# Increased_Health_From_Globes_Percent (and its _Total), Bonus_Health_Percent_Per_Second_From_
		# Globes (and its _Total), Mana_Gained_From_Globes_Percent, Mana_Gained_From_Globes and
		# Faster_Healing_Percent
		86: "globe_health", 87: "globe_heal_bonus", 88: "globe_heal_bonus", 89: "globe_heal_rate",
		90: "globe_heal_rate", 91: "globe_mana_percent", 92: "globe_mana", 72: "faster_healing",
		# Gold_PickUp_Radius: the yards added to the gold and globe pickup radius
		1071: "pickup_radius",
		# Health_Potion_Bonus_Heal_Percent (braki2 253): the share of life a potion heals more
		742: "potion_heal",
		# crowd control on the hero (braki2 187; Switch ids): CrowdControl_Reduction (combined as the
		# reductions) and Debuff_Duration_Reduction_Percent (added)
		702: "cc_reduction", 1067: "debuff_reduction",
		# the attributes a player meets on most rares and legendaries (braki2 282; Switch ids, named as
		# set_bonuses.gd STATS so every source sums into one stat): Magic_Find, Damage_Percent_Bonus_Vs_
		# Elites, Resource_Regen_Per_Second, Attacks_Per_Second_Percent, Power_Cooldown_Reduction_Percent_
		# All, Crit_Percent_Bonus_Capped, Crit_Damage_Percent, Resource_Cost_Reduction_Percent_All,
		# Movement_Scalar, Splash_Damage_Effect_Percent (area damage), Hitpoints_Regen_Per_Second,
		# Resource_Max_Bonus, Damage_Percent_All_From_Skills, Steal_Health_Percent, Resource_On_Hit,
		# Hitpoints_On_Kill
		60: "magic_find", 1129: "elite_damage", 158: "resource_regen", 203: "attack_speed",
		210: "cooldown_reduction", 248: "crit_chance", 253: "crit_damage", 735: "cost_reduction",
		171: "move_speed", 1350: "area_damage", 126: "life_regen", 152: "resource_max", 221: "skills_damage",
		340: "life_steal", 342: "resource_on_hit", 348: "life_per_kill",
		# a weapon's damage raised (braki2 282): Damage_Weapon_Bonus_Min and _Bonus_Delta (+min-max
		# damage, on any item) and Damage_Weapon_Percent_Bonus (+% of the weapon's own damage); the weapon's
		# own speed: Attacks_Per_Second_Item_Bonus (added) and _Item_Percent (+%)
		237: "weapon_bonus_min", 229: "weapon_bonus_delta", 240: "weapon_percent",
		197: "weapon_speed_bonus", 195: "weapon_speed_percent"}
## Attributes with a power (its SNO handle) as their parameter (braki2 282; Switch ids): Power_Damage_
## Percent_Bonus (+% damage of one skill), Power_Crit_Percent_Bonus (+ crit chance of it), Power_
## Cooldown_Reduction (seconds off its cooldown), Power_Resource_Reduction (resource off its cost).
## Stat <name>_<handle>.
const POWER_PARAM_STATS := {1191: "power_damage", 1198: "power_crit", 1195: "power_cooldown", 1193: "power_cost"}
## Damage_Dealt_Percent_Bonus (Switch 244) with the damage type (RESIST_KINDS order) as its parameter:
## stat damage_dealt_<type> (as set_bonuses.gd).
const DAMAGE_DEALT_BONUS := 244
## The stats an item row carries on its own (a shield's block chance and amount), counted for every
## item, not only a legendary's (base_stats).
const BASE_ROW_STATS := ["block_chance", "block_uncapped", "block_min", "block_delta", "block_percent"]
## The reductions and chances that sum between sources as 1 - (1 - a)(1 - b) (the attribute table's
## aggregation 7), not by adding.
const COMBINED_STATS := ["melee_reduction", "ranged_reduction", "elite_reduction", "dodge_chance",
		"dodge_melee", "dodge_ranged", "absorb_physical", "absorb_all", "cc_reduction"]
## Resistances: attribute 93 with the damage type as its parameter (0 physical, 1 fire, 2 lightning,
## 3 cold, 4 poison, 5 arcane, 6 holy: read from the affixes' names, PhysicalResist ... ArcaneResist),
## and 96 for every type (ResistAll). Stat names resist_<type> and resist_all.
const RESIST_KINDS := ["physical", "fire", "lightning", "cold", "poison", "arcane", "holy"]
## Spending_Resource_Heals_Percent (Switch id 73, d3sno x360_attributes; its parameter the resource
## type): life healed per point of that resource spent (ours: read as life per point), stat
## spend_heals_<type>, kept as a share.
const SPENDING_HEALS := 73
## Attributes with the resource type as their parameter (Switch ids, d3sno x360_attributes; braki2
## 215): Resource_Gain_Bonus_Percent (1074), Resource_On_Hit_Bonus_Pct (343), Resource_On_Hit_Bonus
## (344). Stat <name>_<type>, or the plain name when no type is given.
const RESOURCE_PARAM_STATS := {1074: "resource_gain_bonus", 343: "resource_on_hit_pct", 344: "resource_on_hit_bonus"}
## Stats named by a prefix and a parameter that are kept as shares (not rounded).
const SHARE_PREFIXES := ["spend_heals_", "resource_gain_bonus", "resource_on_hit_pct", "resource_on_hit_bonus",
		"damage_dealt_", "power_damage_", "power_crit_", "power_cooldown_", "power_cost_"]


## A stat name for an affix attribute ({attribute, param}), "" when the engine has no use for it.
static func stat_name(attr: Dictionary) -> String:
	var id := int(attr["attribute"])
	if id == 93:
		var p := int(attr.get("param", -1))
		return "resist_" + RESIST_KINDS[p] if p >= 0 and p < RESIST_KINDS.size() else ""
	if id == 96:
		return "resist_all"
	if id == SPENDING_HEALS:  # per resource type (braki2 214): spend_heals_<type>
		var kind := int(attr.get("param", -1))
		return "spend_heals_%d" % kind if kind >= 0 else ""
	if id in RESOURCE_PARAM_STATS:  # per resource type (braki2 215): <stat>_<type>; no type: the plain stat
		var rtype := int(attr.get("param", -1))
		var stem := String(RESOURCE_PARAM_STATS[id])
		return "%s_%d" % [stem, rtype] if rtype >= 0 else stem
	if id == DAMAGE_DEALT_BONUS:  # per damage type: damage_dealt_<type>
		var p := int(attr.get("param", -1))
		return "damage_dealt_" + RESIST_KINDS[p] if p >= 0 and p < RESIST_KINDS.size() else ""
	if id in POWER_PARAM_STATS:  # per power: <stat>_<handle>
		var power := int(attr.get("param", -1))
		return "%s_%d" % [POWER_PARAM_STATS[id], power] if power > 0 else ""
	return AFFIX_STATS.get(id, "")


## Whether a stat is kept as a share (not rounded to a whole number).
static func is_share(name: String) -> bool:
	return name in SHARE_STATS or name in COMBINED_STATS or SHARE_PREFIXES.any(func(p: String) -> bool: return name.begins_with(p))


## The stats kept as shares (not rounded to whole numbers).
const SHARE_STATS := ["life_percent", "xp_bonus", "gold_find", "bleed_chance",
		# paragon and set bonuses (paragon.gd, set_bonuses.gd); resource and life regeneration are per second
		"move_speed", "move_speed_uncapped", "attack_speed", "cooldown_reduction", "crit_chance", "crit_damage", "armor_percent",
		"area_damage", "cost_reduction", "elite_damage", "melee_reduction", "ranged_reduction", "elite_reduction",
		"magic_find", "magic_find_uncapped", "resource_regen", "block_chance", "block_uncapped", "block_percent", "dodge_chance",
		"dodge_melee", "dodge_ranged", "dodge_additive", "absorb_physical", "absorb_all", "thorns_percent",
		"globe_chance", "globe_chance_mult", "potion_heal", "cc_reduction", "debuff_reduction",
		"globe_heal_bonus", "globe_heal_rate", "globe_mana_percent", "faster_healing", "xp_super",
		"resource_gain_bonus",  # Resource_Gain_Bonus_Percent (set_bonuses.gd STATS, braki2 110)
		"cost_reduction_flat",  # Resource_Cost_Reduction_Amount (set_bonuses.gd STATS, braki2 111)
		"knockback_scalar",  # Knockback_Attack_Scalar (set_bonuses.gd STATS, braki2 220)
		"life_steal", "skills_damage", "weapon_percent", "weapon_speed_bonus", "weapon_speed_percent"]
## Item qualities (the loot distribution's order): 0 inferior, 1 normal, 2 superior, 3-5 magic with 1-3
## affixes, 6-8 rare with 4-6, 9 legendary, 10 special.
const QUALITIES := 11
const QUALITY_INFERIOR := 0
const QUALITY_NORMAL := 1
const QUALITY_MAGIC_1 := 3
const QUALITY_RARE_4 := 6
const QUALITY_LEGENDARY := 9
## Affixes by quality (normal, legendary and special: none of their own).
const AFFIX_COUNTS := [1, 0, 1, 1, 2, 3, 4, 5, 6, 0, 0]
## How much of the Magic Find a quality's chance takes: 0.3 for the rares, 0.1 legendary (not walked).
const MF_SHARE := [1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 0.3, 0.3, 0.3, 0.1, 1.0]
## An item type's own flags (+0x28; our reading from the types that set them): bit 1 always magic
## (Jewelry, Ring, Amulet, Orb, Mojo, Quiver ...), bit 6 never magic (Utility, Gem, Quest, Gold ...).
const ALWAYS_MAGIC := 1 << 1
const NEVER_MAGIC := 1 << 6
const GROUP_MAJOR := 0
const GROUP_MINOR := 1
const MAX_AFFIXES := 6
var level_modifiers := {}  # loot level - item level -> its 11 quality scalars (ItemLevelModifiers.gam)
var quality_classes := {}  # quality class gbid -> {scalar, add} (QualityClasses.gam)
## Magic_Find_Total for the drops rolled now (main.gd sets it): the difficulty's (a greater rift's
## tier's) plus gear and paragon at most 3.0.
var magic_find := 0.0

const LEVEL_SLACK := 2
## The top hero level (Reaper of Souls': 70). The experience table goes on past it (to 100, every
## row past 70 the same filler), so the top is the game's rule, not the table's length.
const TOP_LEVEL := 70
const MAX_DEPTH := 10
const FLAG_LEGENDARY := 1 << 0
const FLAG_UNIQUE := 1 << 2
const FLAG_NO_RANDOM_DROP := 1 << 4
## Never dropped here (d3sno's flag order, checked on the names of the items that set them): legendary
## 0, unique 2, no random drop 4, test only 8, deprecated 9, hardcore only 19, torment only 21, tiered
## loot run only 23, and 27 (set on the Transmog rows only: looks, no damage; our reading).
const NEVER_DROPS := FLAG_LEGENDARY | FLAG_UNIQUE | FLAG_NO_RANDOM_DROP | (1 << 8) | (1 << 9) | (1 << 19) \
		| (1 << 21) | (1 << 23) | (1 << 27)
## Item tables left out: the art tests, the beta quest items and the placeholders (by file name).
const SKIPPED_TABLES := ["arttest", "quests_beta", "randomplaceholder"]
const KIND_TREASURE := 0
const KIND_LABEL := 1
const KIND_ITEM := 2
const KIND_LEGENDARY := 3
const KIND_CLASS_LEGENDARY := 4
const STAT_NAMES := ["strength", "dexterity", "intelligence", "vitality"]

var g: Object = null
var items: Array = []           # item rows (all Items*.gam)
var by_gbid := {}               # item gbid -> row
var by_name := {}               # item row name -> the first row so named
var item_types := {}            # item type gbid -> its row (name, parent, body_slots, labels)
var type_masks := {}            # item type gbid -> PackedInt64Array(5): its labels and its ancestors'
var gold_bits: Array = []       # [word, bit] of the Gold item type's labels
var loot_rows: Array = []
var experience: Array = []
var heroes: Array = []
var monster_xp := PackedFloat32Array()
var gear_xp := PackedFloat32Array()  # per hero level from 1: the experience table's GearXPScalar
var treasures := {}             # path -> treasure_class_info
var by_label := {}              # label -> items
var conditions := {}            # path -> its tests (conditions.gd read)
var affixes: Array = []         # the affixes that may roll (read on first use)
var affix_by_gbid := {}         # affix gbid -> its row
var by_family := {}             # affix family gbid -> its affixes
var legendaries: Array = []     # the legendary and unique items that may drop (read on first use)
var socketed := {}              # gem gbid -> its socketed effects (SocketedEffects.gam), read on first use
## The player the conditions test: its hero class index (Characters.gam order), gender and level.
var player := {"class": -1, "female": false, "level": 1}


var tables := {}  # balance file -> its balance_info, during _init (_balance)


## A balance table's info: as read ahead, else read now.
func _balance(f: String) -> Dictionary:
	return tables[f] if tables.has(f) else g.call("balance_info", f)


## `read`: balance file -> its balance_info, read ahead (main.gd's indexer); the rest read when wanted.
func _init(game: Object, read := {}) -> void:
	g = game
	tables = read
	var gpath := "Globals" + char(92) + "globals.glo"
	if g != null and g.call("has", gpath):
		var globals: Dictionary = preload("res://viewer/globals.gd").read(g.call("file_bytes", gpath))
		legendary_multipliers = globals.get("legendary_multipliers", [])
		unlucky_tick = maxf(float(globals.get("durability_loss_frequency", 1.0)), 0.001)
		unlucky_min_hours = float(globals.get("unlucky_min_hours", 1.0))
		unlucky_per_hour = float(globals.get("unlucky_chance_per_hour", 0.0))
		ancient_chances = globals.get("ancient_chances", [])
		primal_chance = float(globals.get("primal_ancient_chance", 0.0))
		crafter_ancient_chance = float(globals.get("crafter_ancient_chance", 0.0))
		primal_level = int(globals.get("primal_rift_level", 70)) if int(globals.get("primal_rift_level", 0)) > 0 else 70
		targeted_base = int(globals.get("targeted_legendary_base", 0))
		targeted_increment = int(globals.get("targeted_legendary_increment", 0))
		targeted_delta = int(globals.get("targeted_legendary_delta", 0))
		targeted_class_item_chance = float(globals.get("targeted_class_item_chance", 0.0))
	var bs := char(92)
	var types: Array = []
	for f: String in g.call("list", "GameBalance" + bs + "*.gam"):
		var b: Dictionary = _balance(f)
		match int(b.get("type", -1)):
			1: types.append_array(b.get("item_types", []))
			2:
				if not SKIPPED_TABLES.any(func(t: String) -> bool: return f.get_file().to_lower().contains(t)):
					item_files.append([f, items.size(), (b.get("items", []) as Array).size()])
					items.append_array(b.get("items", []))
			3:
				if experience.is_empty() or f.get_file().to_lower() == "experiencetable.gam":
					experience = b.get("experience", [])
					gear_xp = gear_xp_scalars(g.call("read", f))
			5: monster_xp = b.get("monster_xp", PackedFloat32Array())
			7: heroes = b.get("heroes", [])
			12: loot_rows = b.get("loot", [])
			25: drop_table_file = f
			51: currency_file = f
			26:
				for m: Dictionary in b.get("level_modifiers", []):
					level_modifiers[int(m["level_difference"])] = m["scalar"]
			27:
				for q: Dictionary in b.get("quality_classes", []):
					quality_classes[int(q["gbid"])] = q
	var by_type := {}
	for t: Dictionary in types:
		by_type[int(t["gbid"])] = t
	item_types = by_type
	for t: Dictionary in types:
		var mask := PackedInt64Array([0, 0, 0, 0, 0])
		var at: Variant = t
		var guard := 0
		while at != null and guard < 32:
			for k in 5:
				mask[k] |= int((at as Dictionary)["labels"][k]) & 0xFFFFFFFF
			at = by_type.get(int((at as Dictionary)["parent"]))
			guard += 1
		type_masks[int(t["gbid"])] = mask
		if String(t["name"]) == "Gold":
			for k in 5:
				for b in 32:
					if int(t["labels"][k]) & (1 << b):
						gold_bits.append([k, b])
	for it: Dictionary in items:
		by_gbid[int(it["gbid"])] = it
	for it: Dictionary in items:
		_take_base(it, by_gbid.get(int(it.get("base_item", -1)), {}))
		if not by_name.has(String(it["name"])):
			by_name[String(it["name"])] = it
	_list_by_label()
	tables = {}  # what is kept is taken out above; the whole tables held on cost about 200 MB


## by_label: every item under each label it or its type (or a type above it) has, all labels in one go: gone
## through for a label at its first drop, the items took 6 ms of a fight's frame each time.
func _list_by_label() -> void:
	by_label = {}
	for it: Dictionary in items:
		if int(it["flags"]) & NEVER_BY_LABEL:
			continue
		var mask: Variant = type_masks.get(int(it["type"]))
		if mask == null:
			continue
		for word in 5:
			var bits: int = int((mask as PackedInt64Array)[word]) | (int(it["labels"][word]) & 0xFFFFFFFF)
			var label := word * 32
			while bits != 0:
				if bits & 1:
					if not by_label.has(label):
						by_label[label] = []
					by_label[label].append(it)
				bits >>= 1
				label += 1


## Whether a condition file ("" for none) holds (conditions.gd) in the situation main.gd gives (`situation`), with the
## player and the level the class is rolled at; the lootee's own rank and actor only while its treasure is rolled (`lootee`).
const Conditions := preload("res://viewer/conditions.gd")
var situation: Callable
var lootee := {}   # "lootee_rank", "lootee_actor", "lootee_level"
var facts := {}    # the situation of the roll going on


func passes(condition: String) -> bool:
	if condition.is_empty():
		return true
	if not conditions.has(condition):
		conditions[condition] = Conditions.read(g.call("read", condition), func(group: int, handle: int) -> String:
				return String(g.call("sno_name", group, handle))) if g.call("has", condition) else {}
	var s := facts.duplicate()
	s.merge({"class": int(player["class"]), "female": bool(player["female"]), "level": int(player["level"]),
			"top": mini(experience.size() + 1, TOP_LEVEL)}, true)
	s.merge(lootee, true)
	return Conditions.holds(conditions[condition], s)


## The drops of a treasure class for a monster of `level`: [{"gold": amount} or {"item": row,
## "quality_class": the entry's quality class gbid, -1 none}].
## `no_drop_scale`: the monster file's no-drop scale (elites.gd monster_spawns), the power each treasure
## class's no-drop chance is raised to (1: as it is; ours: one of 0 or less as 1).
func roll(treasure: String, level: int, gold_find := 0.0, no_drop_scale := 1.0) -> Array:
	var out: Array = []
	no_drop_power = no_drop_scale if no_drop_scale > 0.0 else 1.0
	facts = situation.call() if situation.is_valid() else {}
	facts["lootee_level"] = level
	_roll(treasure, level, gold_find, out, 0)
	no_drop_power = 1.0
	return out


var bag_difficulty := -1  # the difficulty a bag's treasure class names for its ancients (-1: the game's)
var in_bag := false  # a bag's contents: no bad-luck bonus (nor magic or gold find: main.gd _drop_treasure)
var no_drop_power := 1.0  # the roll's no-drop scale (roll)


## `quality`: the quality class a nesting entry hands down (-1 none).
func _roll(treasure: String, level: int, gold_find: float, out: Array, depth: int, quality := -1) -> void:
	if treasure.is_empty() or depth > MAX_DEPTH:
		return
	var tc := _treasure(treasure)
	var no_drop := float(tc.get("no_drop_chance", 0.0))
	if tc.is_empty() or no_drop >= 1.0 or (no_drop > 0.0 and randf() < pow(no_drop, no_drop_power)):
		return
	var mods: Array = (tc["modifiers"] as Array).filter(func(m: Dictionary) -> bool: return passes(String(m.get("condition", ""))))
	var choose := int(tc["choose"])
	if choose == 0 or choose == 3:
		var weights: Array = mods.map(func(m: Dictionary) -> int: return maxi(0, int(m["weight"])))
		var total := 0
		for w: int in weights:
			total += w
		if total <= 0:
			return
		for i in mods.size():  # the legendary entries first, each at its share of all the weights
			if int(mods[i]["kind"]) in [KIND_LEGENDARY, KIND_CLASS_LEGENDARY] and int(weights[i]) > 0:
				if legendary_hit(float(weights[i]) / total):
					_modifier(mods[i], level, gold_find, out, depth, quality)
					return
				weights[i] = 0
		var left := 0
		for w: int in weights:
			left += w
		if left <= 0:
			return
		var r := randi() % left
		for i in mods.size():
			r -= int(weights[i])
			if r < 0:
				_modifier(mods[i], level, gold_find, out, depth, quality)
				return
	elif choose == 1 or choose == 2:
		for m: Dictionary in mods:
			var hit := legendary_hit(float(m["chance"])) if _legendary_entry(m) else randf() < float(m["chance"])
			if hit:
				_modifier(m, level, gold_find, out, depth, quality)


func _modifier(m: Dictionary, level: int, gold_find: float, out: Array, depth: int, quality := -1) -> void:
	if int(m.get("quality", -1)) != -1:
		quality = int(m["quality"])  # the entry's own quality class, else the one handed down
	var count := maxi(0, int(m["quantity"]) + randi_range(0, maxi(0, int(m["quantity_range"]))))
	match int(m["kind"]):
		KIND_TREASURE:
			for i in count:
				_roll(String(m["treasure"]), level, gold_find, out, depth + 1, quality)
		KIND_LABEL:
			var label := int(m["label"])
			if label < 0:
				return
			if [label / 32, label % 32] in gold_bits:
				out.append({"gold": gold(level, float(m["gold_scale"]), gold_find, bool(m.get("ignore_gold", false)))})
				return
			for i in count:
				var pick := _item_by_label(label, level, int(m.get("label2", -1)))
				if not pick.is_empty() and not (bool(m.get("try_stack", false)) and _stacks(out, pick, 1)):
					out.append({"item": pick, "quality_class": quality})
		KIND_ITEM:
			var it: Dictionary = by_gbid.get(int(m["item"]), {})
			if not it.is_empty() and count > 0 and not (bool(m.get("try_stack", false)) and _stacks(out, it, count)):
				# a thing to wear given by its name has the affixes the entry names, and none names any: a plain one
				# (a hero's first weapon, a cosmetic), its quality never rolled; a legendary is made as ever (enchant)
				if wearable(it) and not is_legendary(it) and not it.has("seed"):
					it = restore(it, [], randi() & 0x7FFFFFFF)
					if not it.has("seed"):  # (one without damage or armour comes back as its row: marked as made)
						it = it.duplicate()
						it.merge({"affixes": [], "seed": randi() & 0x7FFFFFFF, "quality": 0, "stats": {}}, true)
				out.append({"item": it, "quality_class": quality, "count": count})
		KIND_LEGENDARY, KIND_CLASS_LEGENDARY:
			for i in count:
				var leg := legendary_drop(m, level)
				if not leg.is_empty():
					# (an item by label, when no legendary fits, rolls its quality as one)
					out.append({"item": leg} if leg.has("seed") else {"item": leg, "quality_class": quality})


## Whether a drop of `count` of an item goes wholly onto an earlier one of the same item in `out`, up to its
## stack (bTryStack). One that does not fit fills that one and stays, its own count as it was (as in the game).
static func _stacks(out: Array, it: Dictionary, count: int) -> bool:
	var most := int(it.get("max_stack", 1))
	if most <= 1:
		return false
	for d: Dictionary in out:
		if not d.has("item") or d["item"].has("seed") or int(d["item"].get("gbid", 0)) != int(it.get("gbid", -1)):
			continue
		var has := int(d.get("count", 1))
		if has >= most:
			continue
		d["count"] = mini(has + count, most)
		return has + count <= most
	return false


## A treasure class's info (treasure_class_info), read once, with what its drop modifiers' bytes add
## (d3sno drop_modifier, 132 bytes, the pair at record +0x28): the second item label (+0x18, "label2")
## and the ignore-gold-ranges flag (+0x80, "ignore_gold").
const TREASURE_MODIFIERS := 0x10 + 0x28
const MODIFIER_SIZE := 132


func _treasure(treasure: String) -> Dictionary:
	if not treasures.has(treasure):
		var tc: Dictionary = g.call("treasure_class_info", treasure) if g.call("has", treasure) else {}
		if not tc.is_empty():
			var b: PackedByteArray = g.call("read", treasure)
			var mods: Array = tc.get("modifiers", [])
			var raw := raw_array(b, TREASURE_MODIFIERS, MODIFIER_SIZE)
			if raw.size() == mods.size():
				for k in mods.size():
					mods[k]["label2"] = b.decode_s32(int(raw[k]) + 0x18)
					mods[k]["ignore_gold"] = b.decode_s32(int(raw[k]) + 0x80) != 0
		treasures[treasure] = tc
	return treasures[treasure]


## The starts of an array's elements of `size` bytes in a file read whole: the pair (offset from the
## 16-byte header, size) at `at`; [] when it does not fit.
static func raw_array(b: PackedByteArray, at: int, size: int) -> Array:
	var out: Array = []
	if at < 0 or at + 8 > b.size() or b.decode_u32(0) != 0xDEADBEEF:
		return out
	var o := b.decode_u32(at) + 0x10
	var n := b.decode_u32(at + 4)
	if n <= 0 or n % size != 0 or o + n > b.size():
		return out
	for k in n / size:
		out.append(o + k * size)
	return out


## The rows of a balance table read from its file's bytes (its pair at `slot`, rows of `row_size`).
static func raw_rows(b: PackedByteArray, slot: int, row_size: int) -> Array:
	var out: Array = []
	if b.size() < slot + 8 or b.decode_u32(0) != 0xDEADBEEF:
		return out
	var at := b.decode_u32(slot) + 0x10
	var size := b.decode_u32(slot + 4)
	if size <= 0 or size % row_size != 0 or at + size > b.size():
		return out
	for k in size / row_size:
		out.append(at + k * row_size)
	return out


## The item rows' fields the balance reader leaves out (ITEMS_SLOT): "class_weights" (7 ints),
## "season" and "vacuum", read once from the Items tables' bytes, row by row as `items` holds them.
func _read_item_extras() -> void:
	if _extras_read or g == null:
		return
	_extras_read = true
	for entry: Array in item_files:
		var b: PackedByteArray = g.call("read", String(entry[0]))
		var rows := raw_rows(b, ITEMS_SLOT, ITEM_ROW)
		if rows.size() != int(entry[2]):
			continue
		for k in rows.size():
			var it: Dictionary = items[int(entry[1]) + k]
			var at := int(rows[k])
			var w := PackedInt32Array()
			for c in CLASS_WEIGHT_ORDER.size():
				w.append(b.decode_s32(at + ITEM_CLASS_WEIGHTS + 4 * c))
			it["class_weights"] = w
			it["season"] = b.decode_s32(at + ITEM_SEASON)
			it["vacuum"] = b.decode_s32(at + ITEM_VACUUM)


## A HeroData class name as a key ("Demon Hunter" -> "demonhunter").
static func class_key(name: String) -> String:
	return name.to_lower().replace(" ", "").replace("_", "")


## The looter's class key ("" when not known).
func looter_class() -> String:
	var index := int(player.get("class", -1))
	return class_key(String(heroes[index]["name"])) if index >= 0 and index < heroes.size() else ""


## A class key's place in `heroes` (Characters.gam order: the affixes' class weights), -1 none.
func hero_index(key: String) -> int:
	for i in heroes.size():
		if class_key(String(heroes[i]["name"])) == key:
			return i
	return -1


## The item a legendary entry (kind 3 or 4) drops at the loot `level`; see the top of the file.
func legendary_drop(m: Dictionary, level: int) -> Dictionary:
	var own := looter_class()
	var target := own
	if int(m["kind"]) == KIND_LEGENDARY:
		# smart loot's Targeted_Legendary_Chance moves on every kind-3 roll, a Kadala purchase's too
		if targeted_legendary < 0:
			targeted_legendary = targeted_base
		if not own.is_empty() and randf() < targeted_legendary / 100.0:
			targeted_legendary = targeted_base
		else:
			targeted_legendary += targeted_increment + randi_range(0, maxi(0, targeted_delta))
			target = String(CLASS_WEIGHT_ORDER.pick_random())
		if suppress_find:  # Kadala's "ignore the class legendary drop weight": the class plays no part
			target = ""  # (the item's affixes then for no class either: ours)
	# a kind-4 (class-targeted) entry keeps the hero's class and its weights even for Kadala (braki2 236)
	var labels := [int(m.get("label", -1)), int(m.get("label2", -1))]
	var row := _pick_legendary(level, target, labels)
	if row.is_empty() and not target.is_empty():  # (a random legendary's retry too: ours)
		row = _pick_legendary(level, "", labels)
	if row.is_empty():
		var label := int(m.get("label", -1))
		return _item_by_label(label, level) if label >= 0 else {}
	var lock := target != own and not _follower_special(row) and not suppress_find
	return rolled_legendary(row, level, false, lock, target)


## The legendary and unique rows that may ever drop (read on first use).
func _legendary_pool() -> Array:
	if legendaries.is_empty():
		for it: Dictionary in items:
			if is_legendary(it) and int(it.get("legendary_weight", 0)) > 0 and not int(it["flags"]) & NEVER_LEGENDARY \
					and wearable(it) and not is_quest(it):
				legendaries.append(it)
	return legendaries


## Whether a legendary row may drop now: hardcore-only for a hardcore hero, torment-only from Torment
## or in a greater rift, tiered-rift-only in a greater rift (ours), no season lock (ours: no seasons).
func legendary_allowed(it: Dictionary) -> bool:
	var flags := int(it.get("flags", 0))
	var greater := rift_legendary_bonus >= 0.0
	if flags & FLAG_HARDCORE_ONLY and not hardcore:
		return false
	if flags & FLAG_TORMENT_ONLY and difficulty < TORMENT_1 and not greater:
		return false
	if flags & FLAG_TIERED_RIFT_ONLY and not greater:
		return false
	return int(it.get("season", 0)) <= 0


## Whether an item carries a label (a bit of its type's labels or its own); a label below 1 is none
## (ours: the entries' unset labels).
func has_label(it: Dictionary, label: int) -> bool:
	if label < 1:
		return true
	var word := label / 32
	if word >= 5:
		return false
	var mask: Variant = type_masks.get(int(it.get("type", -1)))
	var own := int(it["labels"][word]) & 0xFFFFFFFF if it.has("labels") else 0
	var types := int((mask as PackedInt64Array)[word]) if mask != null else 0
	return (types | own) & (1 << (label % 32)) != 0


## A legendary row for `target` (a class key; "": no class, no class weights) at most `level`, with
## the `labels`, by its legendary drop weight times its class weight; {} when none fits.
func _pick_legendary(level: int, target: String, labels: Array) -> Dictionary:
	_read_item_extras()
	var col := CLASS_WEIGHT_ORDER.find(target)
	var fit: Array = []
	var weights: Array = []
	var total := 0
	for it: Dictionary in _legendary_pool():
		if int(it["level"]) > level or not legendary_allowed(it) \
				or not labels.all(func(l: int) -> bool: return has_label(it, l)):
			continue
		var w := int(it["legendary_weight"])
		if col >= 0:
			var cw: PackedInt32Array = it.get("class_weights", PackedInt32Array())
			w *= int(cw[col]) if col < cw.size() else 1
		if w > 0:
			fit.append(it)
			weights.append(w)
			total += w
	if fit.is_empty():
		return {}
	var roll := randi() % total
	for i in fit.size():
		roll -= int(weights[i])
		if roll < 0:
			return fit[i]
	return fit[-1]


## Whether an item is a follower's special item (FOLLOWER_SPECIALS).
func _follower_special(row: Dictionary) -> bool:
	return type_chain(int(row.get("type", -1))).any(func(t: int) -> bool:
		return String(item_types[t]["name"]) in FOLLOWER_SPECIALS)


## Whether a modifier is a legendary entry of an "all of" class: kind 3 or 4, a kind-2 legendary item,
## or one with the boss-specific-drop flag.
func _legendary_entry(m: Dictionary) -> bool:
	var kind := int(m["kind"])
	return kind == KIND_LEGENDARY or kind == KIND_CLASS_LEGENDARY or bool(m.get("boss_drop", false)) \
			or (kind == KIND_ITEM and is_legendary(by_gbid.get(int(m["item"]), {})))


## The rows a hero of the looter's class can use (Callable() when its class is not known).
func _class_filter() -> Callable:
	var index := int(player.get("class", -1))
	if index < 0 or index >= heroes.size():
		return Callable()
	var cls := String(heroes[index]["name"])
	return func(r: Dictionary) -> bool: return usable_by(int(r.get("type", -1)), cls)


## The legendary entries' factor: Magic Find (1 + 0.1 x Magic_Find_Total), the difficulty's multiplier
## (not in a greater rift), x2 in a rift, 1 + a greater rift tier's legendary bonus.
func legendary_scale() -> float:
	if suppress_find:
		return 1.0
	var greater := rift_legendary_bonus >= 0.0
	var scale := 1.0 + float(MF_SHARE[QUALITY_LEGENDARY]) * magic_find
	if not greater and not legendary_multipliers.is_empty():
		scale *= float(legendary_multipliers[clampi(difficulty, 0, legendary_multipliers.size() - 1)])
	if in_rift:
		scale *= 2.0
	if greater:
		scale *= 1.0 + rift_legendary_bonus
	return scale


## The pity bonus added to a legendary entry's chance.
func pity_bonus() -> float:
	if in_bag:
		return 0.0
	return unlucky_per_hour * maxf(0.0, unlucky_secs / 3600.0 - unlucky_min_hours)


## A kill that gave experience: its durability loss tick counts toward the pity time (once a tick).
func note_kill() -> void:
	var window := int(Time.get_ticks_msec() / 1000.0 / unlucky_tick)
	if window != _unlucky_window:
		_unlucky_window = window
		unlucky_secs += unlucky_tick


## A legendary entry of `natural` chance (its weight's share, or its own chance) tried: with the
## factors and the pity bonus; a hit resets the pity time unless the chance was a sure one.
func legendary_hit(natural: float) -> bool:
	if natural <= 0.0:
		return false
	if suppress_find:
		return randf() < natural
	var hit := randf() < natural * legendary_scale() + pity_bonus()
	if hit and natural < 0.999:
		unlucky_secs = 0.0
	return hit


## An item by label (kind 1) at the loot `level`: among the items with the label (not NEVER_DROPS but
## for the hardcore-only, torment-only and tiered-rift-only ones, which legendary_allowed judges), with
## the globals' targeted class item chance only those the looter's class can use, one by its item drop
## table weight at the level (drop_weight; none or 0: it never drops so). Without the drop table: one
## at most LEVEL_SLACK above the level, else the lowest (ours, as before).
const NEVER_BY_LABEL := NEVER_DROPS & ~(FLAG_HARDCORE_ONLY | FLAG_TORMENT_ONLY | FLAG_TIERED_RIFT_ONLY)
var targeted_class_item_chance := 0.0


func _item_by_label(label: int, level: int, label2 := -1) -> Dictionary:
	_read_item_extras()
	var all: Array = (by_label.get(label, []) as Array).filter(legendary_allowed)
	if label2 > 0 and label2 != label:  # it must carry both
		all = all.filter(func(it: Dictionary) -> bool: return has_label(it, label2))
	if all.is_empty():
		return {}
	_read_drop_table()
	if drop_weights.is_empty():
		var fit := all.filter(func(it: Dictionary) -> bool: return int(it["level"]) <= level + LEVEL_SLACK)
		if fit.is_empty():
			var low := 1 << 30
			for it: Dictionary in all:
				low = mini(low, int(it["level"]))
			fit = all.filter(func(it: Dictionary) -> bool: return int(it["level"]) == low)
		return fit[randi() % fit.size()]
	var index := int(player.get("class", -1))
	if index >= 0 and index < heroes.size() and randf() < targeted_class_item_chance:
		var cls := String(heroes[index]["name"])
		all = all.filter(func(it: Dictionary) -> bool: return usable_by(int(it.get("type", -1)), cls))
	var weights: Array = all.map(func(it: Dictionary) -> int: return drop_weight(it, level))
	var total := 0
	for w: int in weights:
		total += w
	if total <= 0:
		return {}
	var roll := randi() % total
	for i in all.size():
		roll -= int(weights[i])
		if roll < 0:
			return all[i]
	return {}


## The currencies (CurrencyConversions, GameBalance type 51, 64-byte rows: Linked Items at 0x1C, five
## item gbids; bAutoPickup at 0x38), read on first use: item gbid -> whether walking over it takes it.
## The table's slot: CURRENCY_SLOT (ours: the one after the transmute recipes' 0x228), else the first
## pair of the file that holds whole rows.
const CURRENCY_SLOT := 0x238
const CURRENCY_ROW := 64
var currency_file := ""
var currencies := {}
var _currencies_read := false


func _read_currencies() -> void:
	if _currencies_read or g == null or currency_file.is_empty():
		return
	_currencies_read = true
	var b: PackedByteArray = g.call("read", currency_file)
	var rows := raw_rows(b, CURRENCY_SLOT, CURRENCY_ROW)
	var slot := 0x28
	while rows.is_empty() and slot < 0x300:
		rows = raw_rows(b, slot, CURRENCY_ROW)
		slot += 0x10
	for row: int in rows:
		var auto := b.decode_s32(row + 0x38) != 0
		for k in 5:
			var gbid := b.decode_s32(row + 0x1C + 4 * k)
			if gbid != -1 and gbid != 0:
				currencies[gbid] = auto or bool(currencies.get(gbid, false))


## Whether an item is a currency walked over and taken: 1 yes, 0 a currency that is not, -1 no
## currency (or the table not read).
func currency_pickup(gbid: int) -> int:
	_read_currencies()
	return -1 if not currencies.has(gbid) else (1 if bool(currencies[gbid]) else 0)


## The item drop table (GameBalance type 25, Switch slot 0x118, 904-byte rows: the name pair at 0x0,
## 110 drop weights by level from 0x18, 110 vendor weights after): item name (lower case) -> its drop
## weights; read on first use.
const DROP_TABLE_SLOT := 0x118
const DROP_TABLE_ROW := 904
const DROP_TABLE_LEVELS := 110
var drop_table_file := ""
var drop_weights := {}
var _drop_table_read := false


func _read_drop_table() -> void:
	if _drop_table_read or g == null or drop_table_file.is_empty():
		return
	_drop_table_read = true
	var b: PackedByteArray = g.call("read", drop_table_file)
	for row: int in raw_rows(b, DROP_TABLE_SLOT, DROP_TABLE_ROW):
		var name := raw_name(b, row).to_lower()
		if name.is_empty():
			continue
		var w := PackedInt32Array()
		for k in DROP_TABLE_LEVELS * 2:
			w.append(b.decode_s32(row + 0x18 + 4 * k))
		drop_weights[name] = w
	var by_name := {}  # the rows found again by the items' names
	for it: Dictionary in items:
		var key := String(it.get("name", "")).to_lower()
		if drop_weights.has(key):
			by_name[key] = drop_weights[key]
	drop_weights = by_name


## Rolled for a vendor's goods: the drop table's second half, its vendor weights (0: never sold).
var for_vendor := false


## An item's drop table weight at the loot `level` (index level - 1, clamped); 0 when it has no row.
func drop_weight(it: Dictionary, level: int) -> int:
	var w: Variant = drop_weights.get(String(it.get("name", "")).to_lower())
	if w == null:
		return 0
	var list: PackedInt32Array = w
	var at := clampi(level, 1, DROP_TABLE_LEVELS) - 1 + (DROP_TABLE_LEVELS if for_vendor else 0)
	return maxi(0, list[at]) if at < list.size() else 0


## A balance row's name (the pair at the row's start, offset from the 16-byte header), "" when unreadable.
static func raw_name(b: PackedByteArray, row: int) -> String:
	if row + 8 > b.size():
		return ""
	var at := b.decode_u32(row) + 0x10
	var n := b.decode_u32(row + 4)
	if n <= 0 or at + n > b.size():
		return ""
	var out := ""
	for i in n:
		var c := b[at + i]
		if c == 0:
			break
		if c < 0x20 or c >= 0x7F:
			return ""
		out += char(c)
	return out


## A gold amount at the loot `level`: one of the loot distribution row's three (minimum, range) pairs
## by its three gold weights, minimum plus 0 to the range (1 when the entry ignores the gold ranges);
## then round(the entry's gold multiplier x whole part of (that x (1 + gold find))). A multiplier of 0
## or less counts as 1 (ours).
func gold(level: int, scale := 1.0, gold_find := 0.0, ignore_ranges := false) -> int:
	var row := loot_row(level)
	var base := 1
	if not ignore_ranges and not row.is_empty():
		var total := 0
		for k in 3:
			total += maxi(0, int(row["weight"][k]))
		var pick := 0
		if total > 0:
			var r := randi() % total
			for k in 3:
				r -= maxi(0, int(row["weight"][k]))
				if r < 0:
					pick = k
					break
		base = int(row["min"][pick]) + randi_range(0, maxi(0, int(row["delta"][pick])))
	return int(round((scale if scale > 0.0 else 1.0) * floorf(base * (1.0 + gold_find))))


## The experience a kill of a monster of `level` gives.
func kill_xp(level: int, bonus := 0.0) -> int:
	if monster_xp.is_empty():
		return 0
	return int(round(monster_xp[clampi(level, 1, monster_xp.size()) - 1] * (1.0 + bonus)))


## The monster level table's experience for a monster of `level` (its Exp column), 0 without the table.
func monster_xp_at(level: int) -> float:
	return monster_xp[clampi(level, 1, monster_xp.size()) - 1] if not monster_xp.is_empty() else 0.0


## The experience table's (ExperienceTable.gam, type 3, Switch: slot 0x48, 496-byte rows) GearXPScalar
## (row 0x1EC) of each hero level: how much the gear's experience bonus counts at that level.
const EXPERIENCE_SLOT := 0x48
const EXPERIENCE_ROW := 496
const GEAR_XP_AT := 0x1EC


static func gear_xp_scalars(b: PackedByteArray) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	if b.size() < EXPERIENCE_SLOT + 8 or b.decode_u32(0) != 0xDEADBEEF:
		return out
	var at := b.decode_u32(EXPERIENCE_SLOT) + 0x10
	var size := b.decode_u32(EXPERIENCE_SLOT + 4)
	if size <= 0 or size % EXPERIENCE_ROW != 0 or at + size > b.size():
		return out
	for k in size / EXPERIENCE_ROW:
		out.append(b.decode_float(at + k * EXPERIENCE_ROW + GEAR_XP_AT))
	return out


## The gear experience scalar at hero `level`; 1 when the table gives none (ours).
func gear_xp_scalar(level: int) -> float:
	return gear_xp[clampi(level, 1, gear_xp.size()) - 1] if not gear_xp.is_empty() else 1.0


## The experience from `level` to the next (0 at the last).
func level_xp(level: int) -> int:
	return int(experience[level - 1]["delta_xp"]) if level >= 1 and level <= experience.size() else 0


## The hero class row of a hero actor (its male or female actor), else {}.
func hero_class(actor: String) -> Dictionary:
	for h: Dictionary in heroes:
		if String(h["male"]).to_lower() == actor.to_lower() or String(h["female"]).to_lower() == actor.to_lower():
			return h
	return {}


## A hero's attributes at `level`: {strength, dexterity, intelligence, vitality, life, primary};
## `bonus` (attribute name -> amount: the items worn, the paragon points) is added before life is
## counted from vitality. Reaching level N (2..) adds the experience table's row N (index N - 1) for
## the class; row 1 is never given.
func hero_stats(actor: String, level: int, bonus := {}) -> Dictionary:
	var h := hero_class(actor)
	if h.is_empty():
		return {}
	var index := heroes.find(h)
	var s: PackedFloat32Array = (h["stats"] as PackedFloat32Array).duplicate()
	for l in range(1, mini(level, experience.size())):
		var gain: Array = experience[l]["stats"]
		if index < gain.size():
			for i in 4:
				s[i] += float(gain[index][i])
	for i in 4:
		s[i] += float(bonus.get(STAT_NAMES[i], 0))
	var per_vit := float(experience[clampi(level, 1, experience.size()) - 1]["life_per_vitality"]) if not experience.is_empty() else 10.0
	var out := {"life": float(h["life"]) + float(h["life_per_level"]) * (level - 1) + s[3] * per_vit,
			"primary": STAT_NAMES[clampi(int(h["primary_attribute"]), 0, 2)], "class": String(h["name"]),
			# the class's critical hit chance (HeroData +0xAC, at most its cap +0xB0: 5%, 75%)
			"crit_chance": clampf(float(h.get("crit_percent_base", 0.0)), 0.0, maxf(float(h.get("crit_percent_cap", 1.0)), 0.0))}
	for i in 4:
		out[STAT_NAMES[i]] = int(s[i])
	# the class's share of every blow taken away (HeroData ClassDamageReductionPercent, +0x70: the
	# melee classes' "take less damage")
	var cols: PackedFloat32Array = h.get("columns", PackedFloat32Array())
	out["class_reduction"] = clampf(cols[HERO_CLASS_REDUCTION], 0.0, 1.0) if cols.size() > HERO_CLASS_REDUCTION else 0.0
	if cols.size() > HERO_OOC_RESOURCE:
		# the primary resource's maximum at the level (Resource_Max_Total: base + (level - 1) x per
		# level) and its regeneration a second (negative: it ebbs); the life regeneration a second and
		# the out-of-combat shares of the maxima a second
		out["resource_max"] = maxf(0.0, cols[HERO_RESOURCE_BASE] + (level - 1) * cols[HERO_RESOURCE_LEVEL])
		out["resource_regen"] = cols[HERO_RESOURCE_REGEN]
		out["base_life_regen"] = cols[HERO_LIFE_REGEN]
		out["ooc_life"] = cols[HERO_OOC_LIFE]
		out["ooc_resource"] = cols[HERO_OOC_RESOURCE]
		# the secondary resource (braki2 110: the Demon Hunter's Discipline): its RESOURCE_TYPE_* (-1:
		# none), its maximum at the level (base + (level - 1) x per level) and its regeneration a second
		out["secondary_type"] = int(cols[HERO_SECONDARY_TYPE])
		out["secondary_max"] = maxf(0.0, cols[HERO_SECONDARY_BASE] + (level - 1) * cols[HERO_SECONDARY_LEVEL])
		out["secondary_regen"] = cols[HERO_SECONDARY_REGEN]
	if cols.size() > HERO_DUAL_BOTH:
		# the class's chance that both weapons of a dual wielder strike at once (DualWieldBothAttackChance,
		# braki2 113; read only: what it starts was not traced)
		out["dual_both_chance"] = cols[HERO_DUAL_BOTH]
	return out


## HeroData fields by their place in a hero row's "columns" (field k at +0x18 + 4k; d3sno
## cov_gam_row_fields_switch.tsv).
const HERO_CLASS_REDUCTION := (0x70 - 0x18) / 4
const HERO_LIFE_REGEN := (0x6C - 0x18) / 4       # HPRegen
const HERO_RESOURCE_BASE := (0x78 - 0x18) / 4    # PrimaryResourceBase
const HERO_RESOURCE_LEVEL := (0x7C - 0x18) / 4   # PrimaryResourceFactorLevel
const HERO_RESOURCE_REGEN := (0x80 - 0x18) / 4   # PrimaryResourceRegen
const HERO_OOC_LIFE := (0xEC - 0x18) / 4         # OOCHealthRegen
const HERO_OOC_RESOURCE := (0xF0 - 0x18) / 4     # OOCManaRegen
const HERO_SECONDARY_TYPE := (0x44 - 0x18) / 4   # SecondaryResourceType (an integer column)
const HERO_SECONDARY_BASE := (0x84 - 0x18) / 4   # SecondaryResourceBase
const HERO_SECONDARY_LEVEL := (0x88 - 0x18) / 4  # SecondaryResourceFactorLevel
const HERO_SECONDARY_REGEN := (0x8C - 0x18) / 4  # SecondaryResourceRegen
const HERO_DUAL_BOTH := (0xFC - 0x18) / 4        # DualWieldBothAttackChance


## --- Affixes ---

func _read_affixes() -> void:
	if not affix_by_gbid.is_empty():
		return
	# every affix table read for the legendaries' families (AFFIX_TABLE first: its rows win); the
	# random affixes come from AFFIX_TABLE only, every one that can roll (stat_name names the attributes
	# that count; the few it does not name, such as on-hit procs, give nothing yet)
	var files: Array = Array(g.call("list", "GameBalance" + char(92) + "*.gam")).filter(func(f: String) -> bool:
		return f.get_file().to_lower().ends_with("affixlist.gam"))
	files.sort_custom(func(a: String, b: String) -> bool: return a.get_file().to_lower() == AFFIX_TABLE.to_lower())
	for f: String in files:
		var main_table := f.get_file().to_lower() == AFFIX_TABLE.to_lower()
		for a: Dictionary in (g.call("balance_info", f) as Dictionary).get("affixes", []):
			if affix_by_gbid.has(int(a["gbid"])):
				continue
			affix_by_gbid[int(a["gbid"])] = a
			if not by_family.has(int(a["family"])):
				by_family[int(a["family"])] = []
			by_family[int(a["family"])].append(a)
			if not main_table:
				continue
			if int(a["frequency"]) > 0 and not (a["allowed_types"] as PackedInt32Array).is_empty():
				affixes.append(a)


## The Mystic's level an item type needs to be enchanted: that of the highest type above it that names
## one (0: none does).
func enchant_level_needed(type_gbid: int) -> int:
	var out := 0
	for t: int in type_chain(type_gbid):
		var need := int((item_types[t] as Dictionary).get("enchant_level", 0))
		out = need if need > 0 else out
	return out


## An item type and the types above it, as gbids.
func type_chain(type_gbid: int) -> Array:
	var out: Array = []
	var at: Variant = item_types.get(type_gbid)
	var guard := 0
	while at != null and guard < 32:
		out.append(int((at as Dictionary)["gbid"]))
		at = item_types.get(int((at as Dictionary)["parent"]))
		guard += 1
	return out


## The hero classes' bits in an item type's flags (ItemTypeDefinition +0x28, d3sno's Usable<Class>
## flags; their positions read by us from the types: a wand 9, a fist weapon 13, a flail 17...).
const CLASS_BITS := {"barbarian": 8, "wizard": 9, "witchdoctor": 10, "demonhunter": 11, "monk": 13,
		"crusader": 17, "necromancer": 20}


## Whether a hero of `hero_class` (HeroData name) may use an item type: the nearest type in its
## chain with any class bit decides; none (a ring, a potion) or an unknown class: anyone.
func usable_by(type_gbid: int, hero_class: String) -> bool:
	return class_allows(type_chain(type_gbid).map(func(t: int) -> int: return int(item_types[t]["flags"])), hero_class)


## The same over the chain's flags, nearest type first.
static func class_allows(chain_flags: Array, hero_class: String) -> bool:
	var key := hero_class.to_lower().replace(" ", "").replace("_", "")
	if not CLASS_BITS.has(key):
		return true
	var all := 0
	for b: int in CLASS_BITS.values():
		all |= 1 << b
	for flags: int in chain_flags:
		if flags & all:
			return (flags >> int(CLASS_BITS[key])) & 1 == 1
	return true


## Whether an item row can be worn (its type or a parent type names a body slot).
func wearable(row: Dictionary) -> bool:
	for t: int in type_chain(int(row.get("type", -1))):
		for slot: int in (item_types[t] as Dictionary).get("body_slots", []):
			if slot > 0:
				return true
	return false


## Whether an item is a quest item (its type or a parent type is Quest).
func is_quest(row: Dictionary) -> bool:
	return type_chain(int(row.get("type", -1))).any(func(t: int) -> bool: return String(item_types[t]["name"]) == "Quest")


static func is_legendary(row: Dictionary) -> bool:
	return int(row.get("flags", 0)) & (FLAG_LEGENDARY | FLAG_UNIQUE) != 0


## A dropped item: its quality rolled at the loot `level` (roll_quality, with the entry's
## `quality_class`) and its affixes drawn (a copy with them); a legendary row (a kind-2 entry's) its own
## roll; an item rolled already (a legendary entry's) and any row not worn as it is.
func enchant(row: Dictionary, level := 0, quality_class := -1) -> Dictionary:
	if not wearable(row) or row.has("seed"):
		return row
	var loot_level := level if level > 0 else int(row.get("level", 1))
	if is_legendary(row):
		return rolled_legendary(row, loot_level)
	var picked := quality_affixes(row, roll_quality(row, loot_level, quality_class), loot_level)
	return restore(row, picked, randi() & 0x7FFFFFFF)


## --- An item's own damage and armour ---
## A row naming a base item has its damage, attack speed and armour from that one (every legendary's own are 0).
const BASE_FIELDS := ["damage_min", "damage_delta", "attacks_per_second", "armor", "armor_delta"]
const FLAG_TEST_ONLY := 1 << 8


static func _take_base(it: Dictionary, base: Dictionary) -> void:
	if base.is_empty():
		return
	for k: String in BASE_FIELDS:
		it[k] = base.get(k, 0.0)


## The base a legendary takes at its legendary `level`: of the ordinary items of its type (not legendary,
## special, for tests or a random one) that a hero of that level may wear, the one of the highest item level;
## {} for none (it keeps its own).
var _type_bases := {}   # item type -> [row], what may be a base


func base_at(row: Dictionary, level: int) -> Dictionary:
	if _type_bases.is_empty():
		for it: Dictionary in items:
			if int(it.get("flags", 0)) & (FLAG_LEGENDARY | ALWAYS_MAGIC | FLAG_TEST_ONLY) != 0 or int(it.get("required_level", 0)) <= 0 \
					or not String(it.get("random_item_treasure", "")).is_empty():
				continue
			var of := int(it.get("type", -1))
			if not _type_bases.has(of):
				_type_bases[of] = []
			(_type_bases[of] as Array).append(it)
	var best: Dictionary = {}
	for it: Dictionary in _type_bases.get(int(row.get("type", -1)), []):
		if int(it["required_level"]) <= level and (best.is_empty() or int(it.get("level", 0)) > int(best.get("level", 0))):
			best = it
	return best


## Rolls an item's damage and armour from its seed: the least damage plus 0 to its variance, the spread plus 0
## to its own, the armour plus 0 to its delta, each to the nearest whole (the variances are the item's own
## row's); a crafted one's damage is not varied, a primal has the whole armour.
func vary(it: Dictionary) -> void:
	var row: Dictionary = by_gbid.get(int(it.get("gbid", 0)), {})
	if row.is_empty() or not it.has("seed"):
		return
	var from := row
	if is_legendary(row) and int(it.get("item_level", 0)) > 0:
		var base := base_at(row, int(it["item_level"]))
		from = base if not base.is_empty() else row
	_take_base(it, from)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(it["seed"]) ^ 0x5bd1e995
	var share := rng.randf()
	if float(it["armor"]) > 0.0:
		it["armor"] = float(it["armor"]) + roundf(float(from.get("armor_delta", 0.0)) * (1.0 if int(it.get("ancient", 0)) == 2 else share))
	if float(it["damage_min"]) > 0.0 and int(it.get("crafted", 0)) == 0:
		it["damage_min"] = float(it["damage_min"]) + roundf(float(row.get("damage_min_variance", 0.0)) * rng.randf())
		it["damage_delta"] = float(it["damage_delta"]) + roundf(float(row.get("damage_delta_variance", 0.0)) * rng.randf())


## The loot distribution row of `level`: the row of that level, else the highest when above the table,
## the lowest when below.
func loot_row(level: int) -> Dictionary:
	var low: Dictionary = {}
	var high: Dictionary = {}
	for r: Dictionary in loot_rows:
		if int(r["level"]) == level:
			return r
		if low.is_empty() or int(r["level"]) < int(low["level"]):
			low = r
		if high.is_empty() or int(r["level"]) > int(high["level"]):
			high = r
	return high if not high.is_empty() and level > int(high["level"]) else low


## An item type's own flags (+0x28).
func type_flags(type_gbid: int) -> int:
	return int((item_types.get(type_gbid, {}) as Dictionary).get("flags", 0))


## The quality of an item row dropped at `loot_level` (0 inferior ... 8 rare with 6 affixes, 10 special;
## never 9: legendaries come from the treasure classes' own entries); see the top of the file.
func roll_quality(row: Dictionary, loot_level: int, quality_class := -1) -> int:
	var flags := type_flags(int(row.get("type", -1)))
	var dist := loot_row(loot_level)
	var scale: Variant = level_modifiers.get(loot_level - int(row.get("level", 1)))
	if flags & NEVER_MAGIC != 0 or scale == null or not dist.has("quality"):
		return QUALITY_NORMAL
	var qc: Dictionary = quality_classes.get(quality_class, {})
	var out := QUALITY_INFERIOR  # when reached, always
	for q in range(QUALITIES - 1, QUALITY_INFERIOR, -1):
		if q == QUALITY_LEGENDARY:
			continue
		var chance := float(dist["quality"][q]) * float(scale[q])
		if not qc.is_empty():
			chance = float(qc["scalar"][q]) * chance + float(qc["add"][q])
		if randf() < chance * (1.0 + magic_find * float(MF_SHARE[q])):
			out = q
			break
	if flags & ALWAYS_MAGIC != 0 and out < QUALITY_MAGIC_1:
		out = QUALITY_MAGIC_1
	return out


## How a quality's `total` affixes split into [majors, minors] ("1/3": one draw of three).
static func affix_split(total: int) -> Array:
	var third := randi() % 3 == 0
	match total:
		1: return [0, 1] if third else [1, 0]
		2: return [2, 0] if third else [1, 1]
		3: return [2, 1]
		4: return [2, 2] if third else [3, 1]
		5: return [4, 1] if third else [3, 2]
		6: return [4, 2]
	return [0, 0]


## The affixes (gbids) of an item of `quality` dropped at `loot_level`: its type's inherent ones, then
## its quality's majors and minors with the row's bonus majors, minors and random ones.
func quality_affixes(row: Dictionary, quality: int, loot_level: int) -> Array:
	_read_affixes()
	var split := affix_split(int(AFFIX_COUNTS[clampi(quality, 0, QUALITIES - 1)]))
	var families := {}
	var picked := _inherent_affixes(row, affix_level(row, loot_level), families)
	picked.append_array(_draw_affixes(row, quality, int(split[0]) + int(row.get("bonus_major", 0)),
			int(split[1]) + int(row.get("bonus_minor", 0)), int(row.get("bonus_affixes", 0)), loot_level, families,
			MAX_AFFIXES - picked.size(), -2, picked.duplicate()))
	return picked


## The level an item's affixes roll at: its level plus the row's AffixLevel bonus (+0x30) or what the
## loot level is above it, the larger.
static func affix_level(row: Dictionary, loot_level: int) -> int:
	var own := maxi(1, int(row.get("level", 1)))
	return own + maxi(int(row.get("affix_level", 0)), loot_level - own)


## The affix of a family for `level`: the one with the highest minimum level at most `level` (a tie at
## random), else the lowest (ours); -1 for none.
func family_affix(family: int, level: int) -> int:
	var list: Array = by_family.get(family, [])
	if family == -1 or family == 0 or list.is_empty():
		return -1
	var best: Array = []
	var top := -(1 << 30)
	for a: Dictionary in list:
		var low := int(a["level_min"])
		if low <= level and low > top:
			top = low
			best = [a]
		elif low <= level and low == top:
			best.append(a)
	if best.is_empty():
		var lowest: Dictionary = list[0]
		for a: Dictionary in list:
			if int(a["level_min"]) < int(lowest["level_min"]):
				lowest = a
		best = [lowest]
	return int((best.pick_random() as Dictionary)["gbid"])


## An item type's inherent affixes (+0x3C, three gbids) and, not on a legendary, its inherent family's
## affix (+0x48) at `level`; their families go into `families`.
func _inherent_affixes(row: Dictionary, level: int, families: Dictionary) -> Array:
	var t: Dictionary = item_types.get(int(row.get("type", -1)), {})
	var out: Array = []
	for gbid: int in t.get("inherent_affixes", PackedInt32Array()):
		if affix_by_gbid.has(gbid):
			out.append(gbid)
	if not is_legendary(row):
		var own := family_affix(int(t.get("inherent_family", -1)), level)
		if own != -1:
			out.append(own)
	for gbid: int in out:
		_take_families(affix_by_gbid[gbid], families)
	return out


## An affix's two families marked taken in `families` (and its class, under the key "class").
static func _take_families(a: Dictionary, families: Dictionary) -> void:
	for k: String in ["family", "family2"]:
		var fam := int(a.get(k, -1))
		if fam != -1 and fam != 0:
			families[fam] = true
	if int(a.get("player_class", -1)) >= 0:
		families["class"] = int(a["player_class"])


## The chance a mystery item is a legendary: LEGENDARY_ODDS times the difficulty's multiplier.
func legendary_chance() -> float:
	return LEGENDARY_ODDS * (float(legendary_multipliers[clampi(difficulty, 0, legendary_multipliers.size() - 1)])
			if not legendary_multipliers.is_empty() else 1.0)


## A legendary or unique item for a monster of `level`, with its affixes; {} when none fits. `only`:
## the rows it may be (Kadala's: of one type).
func legendary(level: int, only := Callable()) -> Dictionary:
	_read_item_extras()
	var pool := _legendary_pool().filter(legendary_allowed)
	if only.is_valid():
		pool = pool.filter(only)
	var fit := pool.filter(func(it: Dictionary) -> bool: return int(it["level"]) <= level + LEVEL_SLACK)
	if fit.is_empty() and not pool.is_empty():
		var low := 1 << 30
		for it: Dictionary in pool:
			low = mini(low, int(it["level"]))
		fit = pool.filter(func(it: Dictionary) -> bool: return int(it["level"]) == low)
	if fit.is_empty():
		return {}
	var total := 0
	for it: Dictionary in fit:
		total += int(it["legendary_weight"])
	var roll := randi() % maxi(total, 1)
	var row: Dictionary = fit[0]
	for it: Dictionary in fit:
		roll -= int(it["legendary_weight"])
		if roll < 0:
			row = it
			break
	return rolled_legendary(row, level)


## A legendary row made an item: its own families' affixes and its random ones (a fresh roll), each
## upranked (uprank), dropped at `loot_level` (0: its own level; legendary_level), ancient or primal by
## ancient_roll (`crafted`: at the crafter's chance; `primal_lock`: never primal). `target`: the class
## key whose affix class weights the random affixes are drawn with ("": the looter's).
func rolled_legendary(row: Dictionary, loot_level := 0, crafted := false, primal_lock := false, target := "") -> Dictionary:
	_read_affixes()
	var picked: Array = []
	var families := {}
	var own_level := maxi(1, int(row.get("level", 1)))
	var item_level := legendary_level(loot_level) if loot_level > 0 else 0
	var ancient := ancient_roll(item_level if item_level > 0 else own_level, crafted, primal_lock)
	for k in 6:
		var fam := int(row["legendary_families"][k])
		var list: Array = by_family.get(fam, [])
		if fam == -1 or fam == 0 or list.is_empty():
			continue
		# the family's level: the legendary item level (it overrides the row's), else the row's
		var at := item_level if item_level > 0 else \
				(int(row["legendary_levels"][k]) if int(row["legendary_levels"][k]) > 0 else own_level)
		var best := family_affix(fam, at)
		if best == -1:
			continue
		best = _converted(best, row)
		if not picked.has(best) and not _excluded(affix_by_gbid[best], picked):
			picked.append(best)
			_take_families(affix_by_gbid[best], families)
		families[fam] = true
	var cls := hero_index(target) if not target.is_empty() else -2
	picked.append_array(_draw_affixes(row, QUALITY_LEGENDARY, int(row.get("bonus_major", 0)), int(row.get("bonus_minor", 0)),
			int(row.get("bonus_affixes", 0)), item_level if item_level > 0 else own_level, families, MAX_AFFIXES, cls, picked.duplicate()))
	picked = picked.map(func(gbid: int) -> int: return uprank(gbid, ancient))
	return restore(row, picked, randi() & 0x7FFFFFFF, ancient, item_level)


## The affix a legendary takes for `gbid`: what that converts to, when neither of its lists allows its type.
func _converted(gbid: int, row: Dictionary) -> int:
	var a: Dictionary = affix_by_gbid.get(gbid, {})
	var to := int(a.get("converts_to", -1))
	if to == gbid or not affix_by_gbid.has(to):
		return gbid
	var chain := type_chain(int(row.get("type", -1)))
	var allowed := Array(a.get("allowed_types", [])) + Array(a.get("legendary_types", []))
	return gbid if allowed.any(func(t: int) -> bool: return chain.has(t)) else to


## Whether an affix's exclusion category and one's of `picked` (gbids) forbid each other: it is then left out,
## with none in its place.
func _excluded(a: Dictionary, picked: Array) -> bool:
	var own := int(a.get("exclusion", -1))
	var bars: PackedInt32Array = a.get("excluded", PackedInt32Array())
	return picked.any(func(gbid: Variant) -> bool:
		var b: Dictionary = affix_by_gbid.get(int(gbid), {})
		var other := int(b.get("exclusion", -1))
		return own != -1 and own != 0 and (b.get("excluded", PackedInt32Array()) as PackedInt32Array).has(own) \
				or other != -1 and other != 0 and bars.has(other))


## A legendary's item level for a loot level: the loot level, 61 to 63 raised to 64.
static func legendary_level(loot_level: int) -> int:
	return 64 if loot_level >= 61 and loot_level <= 63 else loot_level


## A legendary's affix upranked: its legendary uprank affix (+0x70) if it has one; an ancient's (or a
## primal's) once more when that one has another step.
func uprank(gbid: int, ancient := 0) -> int:
	var up := int((affix_by_gbid.get(gbid, {}) as Dictionary).get("uprank", -1))
	if not affix_by_gbid.has(up) or up == gbid:
		return gbid
	var again := int((affix_by_gbid[up] as Dictionary).get("uprank", -1))
	return again if ancient > 0 and affix_by_gbid.has(again) and again != up else up


## Whether a legendary of `item_level` rolled now is ancient (1), primal ancient (2) or neither (0);
## see ANCIENT_LEVEL.
func ancient_roll(item_level: int, crafted := false, primal_lock := false) -> int:
	if item_level < ANCIENT_LEVEL:
		return 0
	var chance := 0.0
	var hard := bag_difficulty if in_bag and bag_difficulty >= 0 else difficulty
	if crafted:
		chance = crafter_ancient_chance
	elif rift_ancient_chance >= 0.0:
		chance = rift_ancient_chance
	elif hard >= TORMENT_1 and not ancient_chances.is_empty():
		chance = float(ancient_chances[clampi(hard - TORMENT_1, 0, ancient_chances.size() - 1)])
	if randf() >= chance:
		return 0
	return 2 if not primal_lock and rift_best >= primal_level and randf() <= primal_chance else 1


## `count` random affixes (either group) for an item at its own level, as a rare's (ours: the artisans'
## crafting and enchanting), none of `families`; fewer when not enough fit.
func _random_affixes(row: Dictionary, count: int, families: Dictionary, with: Array = []) -> Array:
	return _draw_affixes(row, QUALITY_RARE_4, 0, 0, count, int(row.get("level", 1)), families, MAX_AFFIXES, -2, with)


## Affixes for an item of `quality`: `majors` major draws, then `minors` minor ones, then `randoms` of
## either group, at most `most` in all; each picked by its weight (affix_weight, with the class weights
## of `class_index`: -2 the looter's, -1 none) among those that qualify (the top of the file). The
## families taken go into `families`. One that `with` (the item's others) excludes is left out, with none in
## its place; with `redraw` it is not drawn at all (the Mystic's: ours).
func _draw_affixes(row: Dictionary, quality: int, majors: int, minors: int, randoms: int, loot_level: int,
		families: Dictionary, most := MAX_AFFIXES, class_index := -2, with: Array = [], redraw := false) -> Array:
	var draws: Array = []
	for i in majors:
		draws.append(GROUP_MAJOR)
	for i in minors:
		draws.append(GROUP_MINOR)
	for i in randoms:
		draws.append(-1)
	if draws.is_empty() or most <= 0:
		return []
	_read_affixes()
	var level := affix_level(row, loot_level)
	var chain := type_chain(int(row.get("type", -1)))
	var bit := 1 << clampi(quality, 0, 31)
	var cls := int(player.get("class", -1)) if class_index == -2 else class_index  # -2: the looter's
	var pool := affixes.filter(func(a: Dictionary) -> bool:
		return int(a["level_min"]) <= level and level <= maxi(int(a["level_max"]), int(a["level_min"])) \
				and int(a["quality"]) & bit != 0 and affix_weight(a, cls) > 0 \
				and Array(a["allowed_types"]).any(func(t: int) -> bool: return chain.has(t)))
	var picked: Array = []
	var first_type := -1
	for group: int in draws:
		if picked.size() >= most:
			break
		# the second affix of a magic item with 2 or 3: a prefix after a suffix, a suffix after a prefix
		var second := picked.size() == 1 and quality > QUALITY_MAGIC_1 and quality < QUALITY_RARE_4
		var fit := pool.filter(func(a: Dictionary) -> bool:
			return (group < 0 or int(a["group"]) == group) and _fits(a, families) and not picked.has(int(a["gbid"])) \
					and not (second and int(a["affix_type"]) == first_type) and not (redraw and _excluded(a, picked + with)))
		if fit.is_empty():
			continue
		var total := 0
		for a: Dictionary in fit:
			total += affix_weight(a, cls)
		var roll := randi() % maxi(total, 1)
		var chosen: Dictionary = fit[0]
		for a: Dictionary in fit:
			roll -= affix_weight(a, cls)
			if roll < 0:
				chosen = a
				break
		if picked.is_empty():
			first_type = int(chosen["affix_type"])
		if not _excluded(chosen, picked + with):
			picked.append(int(chosen["gbid"]))
			_take_families(chosen, families)
	return picked


## An affix's weight for the hero class `cls` (Characters.gam order, -1 none): its frequency times the
## class's weight (+0x20); no class: its frequency.
static func affix_weight(a: Dictionary, cls: int) -> int:
	var w: PackedInt32Array = a.get("class_frequency", PackedInt32Array())
	return int(a["frequency"]) * (int(w[cls]) if cls >= 0 and cls < w.size() else 1)


## Whether an affix may join an item whose taken families (and class) are `families`: neither of its
## families taken, and its class (if any) the class of the class affixes there.
static func _fits(a: Dictionary, families: Dictionary) -> bool:
	for k: String in ["family", "family2"]:
		var fam := int(a.get(k, -1))
		if fam != -1 and fam != 0 and families.has(fam):
			return false
	var cls := int(a.get("player_class", -1))
	return cls < 0 or int(families.get("class", cls)) == cls


## An item row with its affixes (gbids) and seed: a copy holding "affixes", "seed", "quality"
## (1 magic, 2 rare, 3 legendary or unique) and "stats" (attribute name -> amount; a legendary's own
## attributes counted too). A legendary's formulas take its legendary `item_level` (kept as
## "item_level"; 0: the row's level) + 1, + 2 when ancient or primal; a primal's run at their maximum.
func restore(row: Dictionary, gbids: Array, seed_value: int, ancient := 0, item_level := 0) -> Dictionary:
	if gbids.is_empty() and not is_legendary(row) and (seed_value == 0
			or (float(row.get("damage_min", 0.0)) <= 0.0 and float(row.get("armor", 0.0)) <= 0.0)):
		return row
	_read_affixes()
	var it := row.duplicate()
	var stats := {}
	var level := maxi(1, int(row.get("level", 1)))
	ancient = ancient if is_legendary(row) else 0
	if is_legendary(row):
		level = (item_level if item_level > 0 else level) + (2 if ancient > 0 else 1)
		if item_level > 0:
			it["item_level"] = item_level
	var mode := "maximum" if ancient == 2 else ""
	for i in gbids.size():
		var a: Dictionary = affix_by_gbid.get(int(gbids[i]), {})
		var attrs: Array = a.get("attributes", [])
		for j in attrs.size():
			var name := stat_name(attrs[j])
			if name.is_empty():
				continue
			var v: Dictionary = g.call("formula_run", attrs[j]["code"], {2: level}, mode, seed_value + 31 * i + j)
			stats[name] = add_stat(stats, name, float(v.get("value", 0.0)))
	if is_legendary(row):
		var own: Array = row.get("attributes", [])
		for j in own.size():
			var name := stat_name(own[j])
			if not name.is_empty() and not (own[j]["code"] as PackedByteArray).is_empty():
				var v: Dictionary = g.call("formula_run", own[j]["code"], {2: level}, mode, seed_value + 997 + j)
				stats[name] = add_stat(stats, name, float(v.get("value", 0.0)))
	it["affixes"] = gbids.map(func(x: Variant) -> int: return int(x))
	it["seed"] = seed_value
	it["quality"] = 3 if is_legendary(row) else shown_quality(gbids)
	it["stats"] = stats
	if ancient > 0:
		it["ancient"] = ancient
	vary(it)
	return it


## The quality an item with these affixes shows (0 normal, 1 magic, 2 rare): its affixes that roll on
## magic and rare items (quality mask bits 3 to 8) counted, up to three magic.
func shown_quality(gbids: Array) -> int:
	var count := 0
	for gbid: Variant in gbids:
		if int((affix_by_gbid.get(int(gbid), {}) as Dictionary).get("quality", 0)) & 0x1F8 != 0:
			count += 1
	return 0 if count == 0 else (1 if count <= 3 else 2)


## `stats[name]` plus `value`: shares kept as they are, other stats as whole numbers.
static func add_stat(stats: Dictionary, name: String, value: float) -> Variant:
	if name in COMBINED_STATS:
		return 1.0 - (1.0 - float(stats.get(name, 0.0))) * (1.0 - value)
	if is_share(name):
		return float(stats.get(name, 0.0)) + value
	return int(stats.get(name, 0)) + int(round(value))


## --- Gems in sockets ---
## An item's sockets are its Sockets affix (attribute 386). A gem set in a socket gives what the
## socketed effects table (SocketedEffects.gam, type 21) gives for the gem in the nearest item type
## of the item's chain (a helm, a weapon, a ring or amulet, the rest), its formulas run alone.

## Whether an item is a gem that can be set in a socket (type Gem).
func is_gem(row: Dictionary) -> bool:
	return type_chain(int(row.get("type", -1))).any(func(t: int) -> bool: return String(item_types[t]["name"]) == "Gem")


func _read_socketed() -> void:
	if not socketed.is_empty():
		return
	for f: String in g.call("list", "GameBalance" + char(92) + "*.gam"):
		var b: Dictionary = g.call("balance_info", f)
		for e: Dictionary in b.get("socketed", []):
			if not socketed.has(int(e["item"])):
				socketed[int(e["item"])] = []
			socketed[int(e["item"])].append(e)


## What a gem set in `item` gives (stat name -> amount); {} when the table has nothing for it.
func gem_stats(gem_gbid: int, item: Dictionary) -> Dictionary:
	_read_socketed()
	var rows: Array = socketed.get(gem_gbid, [])
	var chain := type_chain(int(item.get("type", -1)))
	var best: Dictionary = {}
	var depth := 1 << 30
	for e: Dictionary in rows:  # the effect for the nearest type up the item's chain
		var at := chain.find(int(e["item_type"]))
		if at >= 0 and at < depth:
			depth = at
			best = e
	var out := {}
	for a: Dictionary in best.get("attributes", []):
		var name := stat_name(a)
		if not name.is_empty() and name != "sockets":
			out[name] = add_stat(out, name, float((g.call("formula_run", a["code"], {SkillsLib.CLASS_HERO_LEVEL: SkillsLib.hero_level}) as Dictionary).get("value", 0.0)))
	return out


## The BASE_ROW_STATS an item's own row gives (a shield's block), its formulas run at its level; kept
## per row.
var _base_stats := {}


func base_stats(item: Dictionary) -> Dictionary:
	var key := String(item.get("name", ""))
	if not _base_stats.has(key):
		var out := {}
		var own: Array = item.get("attributes", [])
		for j in own.size():
			var name := stat_name(own[j])
			if name in BASE_ROW_STATS and not (own[j]["code"] as PackedByteArray).is_empty():
				var v: Dictionary = g.call("formula_run", own[j]["code"], {2: maxi(1, int(item.get("level", 1)))}, "", 0)
				out[name] = add_stat(out, name, float(v.get("value", 0.0)))
		_base_stats[key] = out
	return _base_stats[key]


## An item's stats with its gems': {stat name -> amount}.
## Kanai's Cube's augment (kanai_cube.gd): the attribute it adds, by its index.
const AUGMENT_STATS := ["strength", "dexterity", "intelligence", "vitality"]


func item_stats(item: Dictionary) -> Dictionary:
	var out: Dictionary = (item.get("stats", {}) as Dictionary).duplicate()
	if not is_legendary(item):  # (a legendary's own attributes are in its stats already)
		var base := base_stats(item)
		for k: String in base:
			out[k] = add_stat(out, k, float(base[k]))
	if int(item.get("augment", 0)) > 0:
		var stat: String = AUGMENT_STATS[clampi(int(item.get("augment_stat", 0)), 0, 3)]
		out[stat] = add_stat(out, stat, float(item["augment"]))
	for gem: Variant in item.get("gems", []):
		var more := gem_stats(int(gem), item)
		for k: String in more:
			out[k] = add_stat(out, k, float(more[k]))
	return out
