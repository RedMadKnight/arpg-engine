## Loot, experience and hero levels from the game balance tables (D3Game.balance_info,
## treasure_class_info, monster_info; layouts from d3sno).
##
## A monster's drop is its normal treasure class (.mon, d3sno layouts monster +0x3A0). A treasure
## class drops nothing with its no-drop chance; otherwise it picks one of its modifiers by weight
## (choose kinds 0 and 3) or rolls each by its chance (1 and 2). A modifier is a nested treasure class
## (kind 0), a random item by label (1) or one item (2); kinds 3 and 4 (legendaries) are left out. A
## modifier with a condition file (+0x1C) takes part only when the player meets it (passes()). The art
## test, beta quest and placeholder item tables are left out.
## A label is a bit number into the five 32-bit label words (our reading: the label 46 of
## NormalGold is word 1 bit 14, the bit only the item type Gold sets; label 1 is Melee's bit): an item
## carries the labels of its item type and the types above it. Among the items with the bit, not
## flagged as never dropping (NEVER_DROPS), one is picked
## whose item level is at most LEVEL_SLACK above the monster's (else the lowest). Gold is the label
## of the Gold item type: an amount from the loot distribution row of the level (small or large gold
## by their weights, minimum plus a random part of the range), times the modifier's gold scale and
## the difficulty's gold find.
##
## Experience: a kill gives the monster levels table's Exp at the monster's level, times one plus the
## difficulty's bonus; a hero level ends after the experience table's DeltaXP. A hero class's
## (Characters.gam) strength, dexterity, intelligence and vitality start at its level-1 values and grow
## each level by the experience table's row for its class; its life is its base, plus life per level
## above 1, plus vitality times the level's life per vitality (our reading of the fields). Its damage
## is scaled by one plus its primary attribute / 100 (our reading).
##
## Affixes (1xx_AffixList.gam, D3Game.balance_info "affixes"): an equippable item that drops is
## normal, magic (1 or 2 affixes) or rare (3 or 4) by QUALITY_ODDS (our rule; the game's own quality
## classes are not read). Its affixes are picked by frequency among those whose level range holds the
## item's level and whose allowed item types hold its type or a parent type, one per affix family, and
## only those whose attributes the hero's numbers use (AFFIX_STATS). An attribute's value is its
## formula run with the item level (formula class 2) and the item's seed, so that the item's affix
## gbids and seed (kept in the save's base_affixes and seed) give the same values when read again.
##
## Legendary and unique items (item flags 0 and 2) never drop by label; instead a wearable drop is
## one of them with LEGENDARY_ODDS (ours), picked by its legendary drop weight (+0x164) among those
## not above the monster's level by more than LEVEL_SLACK (else the lowest). Its affixes are its own:
## for each of its legendary affix families (+0x188) the family's affix (of any affix table) whose
## level range holds the family's level (+0x1A0; 0: the item's level), plus its bonus affixes (+0x34)
## and its major and minor ones (+0x38, +0x3C) rolled as a magic item's; its own attributes
## (ptAttributes) count too. Quest items (type Quest) never drop; the quest
## scripts give them (main.gd give_quest_item).
extends RefCounted

const LEGENDARY_ODDS := 0.02
## The globals' legendary chance multipliers by difficulty (globals.gd), set by main; the difficulty.
var legendary_multipliers: Array = []
## Ancient legendaries (globals: arAncientLegendaryChance by difficulty, flPrimalAncientLegendaryChance
## of an ancient being primal once nMinimumAchievedRiftLevelToRollPrimalAncients is reached). An
## ancient's affixes, damage and armour are ANCIENT_SCALE times a normal roll's; a primal's at their
## maximum times that (the commonly described rule; ours as a number). Only at the top level.
const ANCIENT_SCALE := 1.3
var ancient_chances: Array = []
var primal_chance := 0.0
var primal_level := 70
var rift_best := 0   # the hero's best greater rift tier (main.gd sets it)
var legendary_factor := 1.0  # a greater rift tier's legendary bonus (main.gd sets it as items drop)
var difficulty := 0
## Never a legendary drop: test only 8, deprecated 9, hardcore only 19, torment only 21, tiered loot
## run only 23 (as NEVER_DROPS).
const NEVER_LEGENDARY := (1 << 8) | (1 << 9) | (1 << 19) | (1 << 21) | (1 << 23)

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
		331: "thorns_percent", 332: "thorns_percent", 334: "thorns"}
## The stats an item row carries on its own (a shield's block chance and amount), counted for every
## item, not only a legendary's (base_stats).
const BASE_ROW_STATS := ["block_chance", "block_uncapped", "block_min", "block_delta", "block_percent"]
## The reductions and chances that sum between sources as 1 - (1 - a)(1 - b) (the attribute table's
## aggregation 7), not by adding.
const COMBINED_STATS := ["melee_reduction", "ranged_reduction", "elite_reduction", "dodge_chance",
		"dodge_melee", "dodge_ranged", "absorb_physical", "absorb_all"]
## Resistances: attribute 93 with the damage type as its parameter (0 physical, 1 fire, 2 lightning,
## 3 cold, 4 poison, 5 arcane, 6 holy: read from the affixes' names, PhysicalResist ... ArcaneResist),
## and 96 for every type (ResistAll). Stat names resist_<type> and resist_all.
const RESIST_KINDS := ["physical", "fire", "lightning", "cold", "poison", "arcane", "holy"]


## A stat name for an affix attribute ({attribute, param}), "" when the engine has no use for it.
static func stat_name(attr: Dictionary) -> String:
	var id := int(attr["attribute"])
	if id == 93:
		var p := int(attr.get("param", -1))
		return "resist_" + RESIST_KINDS[p] if p >= 0 and p < RESIST_KINDS.size() else ""
	if id == 96:
		return "resist_all"
	return AFFIX_STATS.get(id, "")


## The stats kept as shares (not rounded to whole numbers).
const SHARE_STATS := ["life_percent", "xp_bonus", "gold_find", "bleed_chance",
		# paragon and set bonuses (paragon.gd, set_bonuses.gd); resource and life regeneration are per second
		"move_speed", "attack_speed", "cooldown_reduction", "crit_chance", "crit_damage", "armor_percent",
		"area_damage", "cost_reduction", "elite_damage", "melee_reduction", "ranged_reduction", "elite_reduction",
		"magic_find", "resource_regen", "block_chance", "block_uncapped", "block_percent", "dodge_chance",
		"dodge_melee", "dodge_ranged", "dodge_additive", "absorb_physical", "absorb_all", "thorns_percent"]
const QUALITY_ODDS := [0.55, 0.9]  # below the first: normal; below the second: magic; else rare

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
const STAT_NAMES := ["strength", "dexterity", "intelligence", "vitality"]

var g: Object = null
var items: Array = []           # item rows (all Items*.gam)
var by_gbid := {}               # item gbid -> row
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
var conditions := {}            # path -> condition_info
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
		ancient_chances = globals.get("ancient_chances", [])
		primal_chance = float(globals.get("primal_ancient_chance", 0.0))
		primal_level = int(globals.get("primal_rift_level", 70)) if int(globals.get("primal_rift_level", 0)) > 0 else 70
	var bs := char(92)
	var types: Array = []
	for f: String in g.call("list", "GameBalance" + bs + "*.gam"):
		var b: Dictionary = _balance(f)
		match int(b.get("type", -1)):
			1: types.append_array(b.get("item_types", []))
			2:
				if not SKIPPED_TABLES.any(func(t: String) -> bool: return f.get_file().to_lower().contains(t)):
					items.append_array(b.get("items", []))
			3:
				if experience.is_empty() or f.get_file().to_lower() == "experiencetable.gam":
					experience = b.get("experience", [])
					gear_xp = gear_xp_scalars(g.call("read", f))
			5: monster_xp = b.get("monster_xp", PackedFloat32Array())
			7: heroes = b.get("heroes", [])
			12: loot_rows = b.get("loot", [])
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
	tables = {}  # what is kept is taken out above; the whole tables held on cost about 200 MB


## Whether `player` meets a condition file ("" for none): d3sno evaluate_condition's tests (gender,
## class, player level), story mode (ours: always) and not adventure mode, the maximum level tests
## (the experience table's last level), and a normal monster's rank; a condition that sets any other
## test (lore, quest, item, act, world, flags...) is not met (ours: those are not evaluated).
func passes(condition: String) -> bool:
	if condition.is_empty():
		return true
	if not conditions.has(condition):
		conditions[condition] = g.call("condition_info", condition) if g.call("has", condition) else {}
	var c: Dictionary = conditions[condition]
	if c.is_empty() or not (c["others"] as PackedStringArray).is_empty() or bool(c["adventure"]):
		return false
	var female := bool(player["female"])
	if (bool(c["male"]) and female) or (bool(c["female"]) and not female):
		return false
	var classes: Array = c["classes"]
	var index := int(player["class"])
	if classes.any(func(b: bool) -> bool: return b) and not (index >= 0 and index < classes.size() and classes[index]):
		return false
	var level := int(player["level"])
	if (int(c["level_min"]) > 0 and level < int(c["level_min"])) or (int(c["level_max"]) > 0 and level > int(c["level_max"])):
		return false
	var top := mini(experience.size() + 1, TOP_LEVEL)
	if (bool(c["at_max_level"]) and level < top) or (bool(c["below_max_level"]) and level >= top):
		return false
	var ranks: Array = c["ranks"]
	return not ranks.any(func(b: bool) -> bool: return b) or bool(ranks[0])


## The drops of a treasure class for a monster of `level`: [{"gold": amount} or {"item": row}].
func roll(treasure: String, level: int, gold_find := 0.0) -> Array:
	var out: Array = []
	_roll(treasure, level, gold_find, out, 0)
	return out


func _roll(treasure: String, level: int, gold_find: float, out: Array, depth: int) -> void:
	if treasure.is_empty() or depth > MAX_DEPTH:
		return
	if not treasures.has(treasure):
		treasures[treasure] = g.call("treasure_class_info", treasure) if g.call("has", treasure) else {}
	var tc: Dictionary = treasures[treasure]
	if tc.is_empty() or randf() < float(tc["no_drop_chance"]):
		return
	var mods: Array = (tc["modifiers"] as Array).filter(func(m: Dictionary) -> bool: return passes(String(m.get("condition", ""))))
	var choose := int(tc["choose"])
	if choose == 0 or choose == 3:
		var total := 0
		for m: Dictionary in mods:
			total += maxi(0, int(m["weight"]))
		if total <= 0:
			return
		var r := randi() % total
		for m: Dictionary in mods:
			r -= maxi(0, int(m["weight"]))
			if r < 0:
				_modifier(m, level, gold_find, out, depth)
				return
	elif choose == 1 or choose == 2:
		for m: Dictionary in mods:
			if randf() < float(m["chance"]):
				_modifier(m, level, gold_find, out, depth)


func _modifier(m: Dictionary, level: int, gold_find: float, out: Array, depth: int) -> void:
	var count := maxi(1, int(m["quantity"]) + (randi() % (int(m["quantity_range"]) + 1) if int(m["quantity_range"]) > 0 else 0))
	match int(m["kind"]):
		KIND_TREASURE:
			for i in count:
				_roll(String(m["treasure"]), level, gold_find, out, depth + 1)
		KIND_LABEL:
			var label := int(m["label"])
			if label < 0:
				return
			if [label / 32, label % 32] in gold_bits:
				out.append({"gold": gold(level, float(m["gold_scale"]), gold_find)})
				return
			var pick := _item_by_label(label, level)
			if not pick.is_empty():
				out.append({"item": pick})
		KIND_ITEM:
			var it: Dictionary = by_gbid.get(int(m["item"]), {})
			if not it.is_empty():
				out.append({"item": it})


func _item_by_label(label: int, level: int) -> Dictionary:
	if not by_label.has(label):
		var list: Array = []
		var word := label / 32
		var bit := 1 << (label % 32)
		for it: Dictionary in items:
			if int(it["flags"]) & NEVER_DROPS:
				continue
			var mask: Variant = type_masks.get(int(it["type"]))
			if mask == null:
				continue
			if (int((mask as PackedInt64Array)[word]) | (int(it["labels"][word]) & 0xFFFFFFFF)) & bit:
				list.append(it)
		by_label[label] = list
	var all: Array = by_label[label]
	if all.is_empty():
		return {}
	var fit := all.filter(func(it: Dictionary) -> bool: return int(it["level"]) <= level + LEVEL_SLACK)
	if fit.is_empty():
		var low := 1 << 30
		for it: Dictionary in all:
			low = mini(low, int(it["level"]))
		fit = all.filter(func(it: Dictionary) -> bool: return int(it["level"]) == low)
	return fit[randi() % fit.size()]


## A gold amount at `level`: small or large gold of the loot distribution row by their weights.
func gold(level: int, scale := 1.0, gold_find := 0.0) -> int:
	var row: Dictionary = {}
	for r: Dictionary in loot_rows:
		if int(r["level"]) <= level:
			row = r
	if row.is_empty():
		return maxi(1, int(round(scale * (1.0 + gold_find))))
	var small := int(row["weight"][1])
	var large := int(row["weight"][2])
	var k := 2 if small + large > 0 and randi() % (small + large) >= small else 1
	var amount := int(row["min"][k]) + randi_range(0, maxi(0, int(row["delta"][k])))
	return maxi(1, int(round(amount * (scale if scale > 0.0 else 1.0) * (1.0 + gold_find))))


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
## `bonus` (attribute name -> amount: the items worn, the points spent) is added before life is
## counted from vitality.
func hero_stats(actor: String, level: int, bonus := {}) -> Dictionary:
	var h := hero_class(actor)
	if h.is_empty():
		return {}
	var index := heroes.find(h)
	var s: PackedFloat32Array = (h["stats"] as PackedFloat32Array).duplicate()
	for l in range(1, mini(level, experience.size() + 1)):
		var gain: Array = experience[l - 1]["stats"]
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


## --- Affixes ---

func _read_affixes() -> void:
	if not affix_by_gbid.is_empty():
		return
	# every affix table read for the legendaries' families (AFFIX_TABLE first: its rows win); the
	# random affixes come from AFFIX_TABLE only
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
			var attrs: Array = a["attributes"]
			if int(a["frequency"]) > 0 and not attrs.is_empty() and not (a["allowed_types"] as PackedInt32Array).is_empty() \
					and attrs.all(func(x: Dictionary) -> bool: return not stat_name(x).is_empty()):
				affixes.append(a)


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


## A dropped item: a wearable row is now and then a legendary instead (LEGENDARY_ODDS, ours, times the
## globals' multiplier of the difficulty: 1.0 to Master, 1.15 at Torment I ... 8.29 at XIII), else rolled
## normal, magic or rare (a copy with its affixes); any other row as it is.
func enchant(row: Dictionary, level := 0) -> Dictionary:
	if not wearable(row):
		return row
	if randf() < legendary_chance() * legendary_factor:
		var leg := legendary(level if level > 0 else int(row.get("level", 1)))
		if not leg.is_empty():
			return leg
	var r := randf()
	var count := 0 if r < QUALITY_ODDS[0] else (1 + randi() % 2 if r < QUALITY_ODDS[1] else 3 + randi() % 2)
	if count == 0:
		return row
	var picked := _random_affixes(row, count, {})
	if picked.is_empty():
		return row
	return restore(row, picked, randi() & 0x7FFFFFFF)


## The chance a dropped wearable item is a legendary: LEGENDARY_ODDS times the difficulty's multiplier.
func legendary_chance() -> float:
	return LEGENDARY_ODDS * (float(legendary_multipliers[clampi(difficulty, 0, legendary_multipliers.size() - 1)])
			if not legendary_multipliers.is_empty() else 1.0)


## A legendary or unique item for a monster of `level`, with its affixes; {} when none fits. `only`:
## the rows it may be (Kadala's: of one type).
func legendary(level: int, only := Callable()) -> Dictionary:
	if legendaries.is_empty():
		for it: Dictionary in items:
			if is_legendary(it) and int(it.get("legendary_weight", 0)) > 0 and not int(it["flags"]) & NEVER_LEGENDARY \
					and wearable(it) and not is_quest(it):
				legendaries.append(it)
	var pool := legendaries if not only.is_valid() else legendaries.filter(only)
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
	return rolled_legendary(row)


## A legendary row made an item: its own families' affixes and its random ones (a fresh roll).
func rolled_legendary(row: Dictionary) -> Dictionary:
	_read_affixes()
	var picked: Array = []
	var families := {}
	var own_level := maxi(1, int(row.get("level", 1)))
	for k in 6:
		var fam := int(row["legendary_families"][k])
		var list: Array = by_family.get(fam, [])
		if fam == -1 or fam == 0 or list.is_empty():
			continue
		var at := int(row["legendary_levels"][k]) if int(row["legendary_levels"][k]) > 0 else own_level
		var best: Dictionary = list[0]
		for a: Dictionary in list:  # the tier whose range holds the level, else the highest below it
			if int(a["level_min"]) <= at and at <= maxi(int(a["level_max"]), int(a["level_min"])):
				best = a
				break
			if int(a["level_min"]) <= at and int(a["level_min"]) > int(best["level_min"]):
				best = a
		picked.append(int(best["gbid"]))
		families[fam] = true
	var extra := int(row.get("bonus_affixes", 0)) + int(row.get("bonus_major", 0)) + int(row.get("bonus_minor", 0))
	picked.append_array(_random_affixes(row, extra, families))
	return restore(row, picked, randi() & 0x7FFFFFFF, ancient_roll())


## Whether a legendary rolled now is ancient (1), primal ancient (2) or neither (0): only for a hero
## at the top level, at the difficulty's chance; primal once the hero's best greater rift reaches
## primal_level.
func ancient_roll() -> int:
	if int(player.get("level", 1)) < TOP_LEVEL or ancient_chances.is_empty():
		return 0
	if randf() >= float(ancient_chances[clampi(difficulty, 0, ancient_chances.size() - 1)]):
		return 0
	return 2 if rift_best >= primal_level and randf() < primal_chance else 1


## `count` affixes for an item, by frequency, one per family (none of `families`), only of the
## attributes the hero uses (AFFIX_STATS); fewer when not enough fit.
func _random_affixes(row: Dictionary, count: int, families: Dictionary) -> Array:
	if count <= 0:
		return []
	_read_affixes()
	var level := maxi(1, int(row.get("level", 1)))
	var chain := type_chain(int(row.get("type", -1)))
	var fit := affixes.filter(func(a: Dictionary) -> bool:
		return int(a["level_min"]) <= level and level <= maxi(int(a["level_max"]), int(a["level_min"])) \
				and Array(a["allowed_types"]).any(func(t: int) -> bool: return chain.has(t)))
	fit = fit.filter(func(a: Dictionary) -> bool: return not families.has(int(a["family"])))
	var picked: Array = []
	while picked.size() < count and not fit.is_empty():
		var total := 0
		for a: Dictionary in fit:
			total += int(a["frequency"])
		var roll := randi() % maxi(total, 1)
		var chosen: Dictionary = fit[0]
		for a: Dictionary in fit:
			roll -= int(a["frequency"])
			if roll < 0:
				chosen = a
				break
		picked.append(int(chosen["gbid"]))
		var fam := int(chosen["family"])
		if fam != -1 and fam != 0:
			families[fam] = true
		fit = fit.filter(func(a: Dictionary) -> bool:
			return a != chosen and not families.has(int(a["family"])))
	return picked


## An item row with its affixes (gbids) and seed: a copy holding "affixes", "seed", "quality"
## (1 magic, 2 rare, 3 legendary or unique) and "stats" (attribute name -> amount; a legendary's own
## attributes counted too).
func restore(row: Dictionary, gbids: Array, seed_value: int, ancient := 0) -> Dictionary:
	if gbids.is_empty() and not is_legendary(row):
		return row
	_read_affixes()
	var it := row.duplicate()
	var stats := {}
	var level := maxi(1, int(row.get("level", 1)))
	ancient = ancient if is_legendary(row) else 0
	var scale := ANCIENT_SCALE if ancient > 0 else 1.0
	var mode := "maximum" if ancient == 2 else ""
	for i in gbids.size():
		var a: Dictionary = affix_by_gbid.get(int(gbids[i]), {})
		var attrs: Array = a.get("attributes", [])
		for j in attrs.size():
			var name := stat_name(attrs[j])
			if name.is_empty():
				continue
			var v: Dictionary = g.call("formula_run", attrs[j]["code"], {2: level}, mode, seed_value + 31 * i + j)
			stats[name] = add_stat(stats, name, float(v.get("value", 0.0)) * scale)
	if is_legendary(row):
		var own: Array = row.get("attributes", [])
		for j in own.size():
			var name := stat_name(own[j])
			if not name.is_empty() and not (own[j]["code"] as PackedByteArray).is_empty():
				var v: Dictionary = g.call("formula_run", own[j]["code"], {2: level}, mode, seed_value + 997 + j)
				stats[name] = add_stat(stats, name, float(v.get("value", 0.0)) * scale)
	it["affixes"] = gbids.map(func(x: Variant) -> int: return int(x))
	it["seed"] = seed_value
	it["quality"] = 3 if is_legendary(row) else (1 if gbids.size() <= 2 else 2)
	it["stats"] = stats
	if ancient > 0:  # its damage and armour too
		it["ancient"] = ancient
		for k: String in ["damage_min", "damage_delta", "armor"]:
			if float(it.get(k, 0.0)) > 0.0:
				it[k] = float(it[k]) * scale
	return it


## `stats[name]` plus `value`: shares kept as they are, other stats as whole numbers.
static func add_stat(stats: Dictionary, name: String, value: float) -> Variant:
	if name in COMBINED_STATS:
		return 1.0 - (1.0 - float(stats.get(name, 0.0))) * (1.0 - value)
	if name in SHARE_STATS:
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
			out[name] = add_stat(out, name, float((g.call("formula_run", a["code"]) as Dictionary).get("value", 0.0)))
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
