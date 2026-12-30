## Set bonuses: the items of a set (an item row's Set, +0x80) worn together give the set's bonuses
## (SetItemBonuses.gam: one row per bonus, the set's gbid and how many pieces it needs, up to eight
## attributes each). The set's own row (its name, Set -1) names it: ItemSets.stl, keyed by the
## case-sensitive hash33 of that name. The attributes the engine counts become stats (STATS below and
## loot.gd stat_name); a bonus's legendary power (Item_Power_Passive, its power as the parameter) is
## named in the tooltip and kept in `powers`, run from its script as the worn items' powers are
## (main.gd passive_list, power_scripts.gd; braki2 185).
extends RefCounted

const LootLib := preload("res://viewer/loot.gd")
const ITEM_POWER_PASSIVE := 1288  # Item_Power_Passive (d3sno ps3_attributes switch_id)
const NAMES := "StringList\\ItemSets.stl|"
## Set bonus attributes the engine counts beyond the item affixes' (Switch ids, d3sno ps3_attributes).
const STATS := {60: "magic_find", 1129: "elite_damage", 334: "thorns", 1124: "melee_reduction",
		1123: "ranged_reduction", 1126: "elite_reduction", 158: "resource_regen", 203: "attack_speed",
		210: "cooldown_reduction", 248: "crit_chance", 253: "crit_damage", 735: "cost_reduction",
		171: "move_speed", 1350: "area_damage", 126: "life_regen", 152: "resource_max", 12: "intelligence",
		13: "vitality", 221: "skills_damage",  # Damage_Percent_All_From_Skills
		340: "life_steal", 342: "resource_on_hit", 348: "life_per_kill",  # Steal_Health_Percent, Resource_On_Hit, Hitpoints_On_Kill
		1074: "resource_gain_bonus",  # Resource_Gain_Bonus_Percent (braki2 110: every resource gain raised by it)
		69: "cost_reduction_flat",  # Resource_Cost_Reduction_Amount (braki2 111: a flat cost reduction)
		193: "knockback_scalar"}  # Knockback_Attack_Scalar (braki2 220: a knockback's magnitude and height x (1 + it))

var by_set := {}     # set gbid -> [{required, stats: {stat: amount}, powers: [power SNO handle]}]
var names := {}      # set gbid -> its name in the chosen language ("" when none)


func read_game(g: Object, language := "enUS") -> void:
	by_set.clear()
	names.clear()
	if g == null:
		return
	var texts: Dictionary = {}
	if g.call("has", NAMES + language):
		texts = g.call("string_list", NAMES + language)
	elif g.call("has", NAMES + "enUS"):
		texts = g.call("string_list", NAMES + "enUS")
	var rows: Array = (g.call("balance_info", "GameBalance" + char(92) + "SetItemBonuses.gam") as Dictionary).get("set_bonuses", [])
	for r: Dictionary in rows:
		var set_id := int(r["set"])
		if set_id == -1:  # the set's own row: its name
			names[int(ClassDB.class_call_static("D3Game", "gbid", String(r["name"])))] = String(texts.get(
					int(ClassDB.class_call_static("D3Game", "hash33", String(r["name"]))), ""))
			continue
		var stats := {}
		var powers: Array = []
		for a: Dictionary in r.get("attributes", []):
			var id := int(a["attribute"])
			if id == ITEM_POWER_PASSIVE:  # [its power, its value: VALUE1 of its words]
				powers.append([int(a["param"]), float((g.call("formula_run", a["code"], {2: 70, 3: 70}) as Dictionary).get("value", 0.0))])
				continue
			var stat := stat_name(a)
			if stat.is_empty():
				continue
			var v := float((g.call("formula_run", a["code"], {2: 70, 3: 70}) as Dictionary).get("value", 0.0))
			stats[stat] = float(stats.get(stat, 0.0)) + v
		if int(r["required"]) > 0 and (not stats.is_empty() or not powers.is_empty()):
			if not by_set.has(set_id):
				by_set[set_id] = []
			by_set[set_id].append({"required": int(r["required"]), "stats": stats, "powers": powers})
	for list: Array in by_set.values():
		list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["required"]) < int(b["required"]))


## A set bonus attribute's stat name: the affixes' names first, then STATS ("" when neither).
## Damage_Dealt_Percent_Bonus (244) has the damage type as its parameter: damage_dealt_<type>.
const DAMAGE_DEALT_BONUS := 244
static func stat_name(attr: Dictionary) -> String:
	if int(attr["attribute"]) == DAMAGE_DEALT_BONUS:
		var p := int(attr.get("param", -1))
		return "damage_dealt_" + LootLib.RESIST_KINDS[p] if p >= 0 and p < LootLib.RESIST_KINDS.size() else ""
	if int(attr["attribute"]) in LootLib.POWER_PARAM_STATS:
		return ""  # one power's bonus: the script buffs' are read as script attributes (_script_attr), not here
	var name := LootLib.stat_name(attr)
	return name if not name.is_empty() else String(STATS.get(int(attr["attribute"]), ""))


## How many pieces of each set the items hold: set gbid -> count.
static func count_sets(items: Array) -> Dictionary:
	var out := {}
	for it: Dictionary in items:
		var s := int(it.get("set", -1))
		if s != -1 and s != 0:
			out[s] = int(out.get(s, 0)) + 1
	return out


## The bonuses the worn items earn: {stats: {stat: amount}, powers: [[power handle, value]], active: [[set,
## required]]}.
func earned(worn: Array) -> Dictionary:
	var stats := {}
	var powers: Array = []
	var active: Array = []
	var counts := count_sets(worn)
	for s: int in counts:
		for b: Dictionary in by_set.get(s, []):
			if int(counts[s]) >= int(b["required"]):
				active.append([s, int(b["required"])])
				powers.append_array(b["powers"])
				for k: String in b["stats"]:
					stats[k] = float(stats.get(k, 0.0)) + float(b["stats"][k])
	return {"stats": stats, "powers": powers, "active": active}
