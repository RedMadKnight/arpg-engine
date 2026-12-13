## Nephalem Rifts (Adventure Mode): the dungeon finder (DungeonFinder\X1_DungeonFinderEngine.dfn,
## d3sno's DungeonFinderDefinition, Switch layout) read here, the rift's state kept by main.gd.
##
## An array field of d3sno's table is 8 bytes of its own and then the pair (offset from 0x10, size).
## The record at 0x10: its level tables (field +0x10, pair at +0x18, 72 bytes each). A level table: its
## tileset world (+0, group 48), weight (+4), transitions to the next world (field +8, pair at +0x10, 16
## bytes each: world +0, weight +4, not in tiered rifts +8, table index +12), populations (field +0x18,
## pair at +0x20, 80 bytes each:
## level area +0, population name 64 bytes +4, weight +0x44, PlayStation only +0x48, not in tiered
## rifts +0x4C), spawn density multiplier (+0x28), elite density multiplier (+0x2C), gizmo density
## multiplier (+0x30), boss encounter (+0x34, group 15: the rift guardian), elite population (+0x38, a
## level area), not in tiered rifts (+0x3C).
extends RefCounted

const PATH := "DungeonFinder\\X1_DungeonFinderEngine.dfn"
const GREATER_PATH := "DungeonFinder\\X1_DungeonFinderEngine_GreaterRift.dfn"
const TIERS_PATH := "GameBalance\\x1_TieredLootRunLevels.gam"  # type 49, D3Game.balance_info "rift_tiers"
const HEADER := 16
const TABLE := 72
const TRANSITION := 16
const POPULATION := 80


## [{world, weight, transitions [{world, weight, table}], populations [{area, name, weight}],
## density, elite_density, gizmo_density, boss_encounter, elite_area}] (handles; world, area and
## encounter as handles, main.gd names them). [] for a short or big-endian file.
static func read(bytes: PackedByteArray) -> Array:
	if bytes.size() < HEADER + 0x24 or bytes.decode_u32(0) == 0xEFBEADDE:
		return []
	var r := HEADER
	var at := HEADER + bytes.decode_s32(r + 0x18)
	var n := bytes.decode_s32(r + 0x1C) / TABLE
	var out: Array = []
	for i in n:
		var t := at + i * TABLE
		if t < 0 or t + TABLE > bytes.size():
			break
		var table := {"world": bytes.decode_s32(t), "weight": bytes.decode_float(t + 4),
				"density": bytes.decode_float(t + 0x28), "elite_density": bytes.decode_float(t + 0x2C),
				"gizmo_density": bytes.decode_float(t + 0x30), "boss_encounter": bytes.decode_s32(t + 0x34),
				"elite_area": bytes.decode_s32(t + 0x38), "not_tiered": bytes.decode_s32(t + 0x3C) != 0,
				"transitions": [], "populations": []}
		var ta := HEADER + bytes.decode_s32(t + 0x10)
		for k in bytes.decode_s32(t + 0x14) / TRANSITION:
			var e := ta + k * TRANSITION
			if e + TRANSITION <= bytes.size():
				table["transitions"].append({"world": bytes.decode_s32(e), "weight": bytes.decode_float(e + 4),
						"not_tiered": bytes.decode_s32(e + 8) != 0, "table": bytes.decode_s32(e + 12)})
		var pa := HEADER + bytes.decode_s32(t + 0x20)
		for k in bytes.decode_s32(t + 0x24) / POPULATION:
			var e := pa + k * POPULATION
			if e + POPULATION <= bytes.size():
				table["populations"].append({"area": bytes.decode_s32(e),
						"name": bytes.slice(e + 4, e + 68).get_string_from_utf8(), "weight": bytes.decode_float(e + 0x44),
						"playstation_only": bytes.decode_s32(e + 0x48) != 0, "not_tiered": bytes.decode_s32(e + 0x4C) != 0})
		out.append(table)
	return out


## A greater rift's share of `tables`: those not marked out of tiered rifts, with their transitions
## and populations likewise.
static func tiered(tables: Array) -> Array:
	var out: Array = []
	for t: Dictionary in tables:
		if bool(t.get("not_tiered", false)):
			continue
		var c := t.duplicate()
		c["transitions"] = (t["transitions"] as Array).filter(func(e: Dictionary) -> bool: return not bool(e.get("not_tiered", false)))
		c["populations"] = (t["populations"] as Array).filter(func(e: Dictionary) -> bool: return not bool(e.get("not_tiered", false)))
		out.append(c)
	return out


## The progress a rift needs: `percent` (the globals' loot run experience percent to complete) of the
## experience of the hero's level (`level_xp`; of the last level that has one at the top).
static func target(percent: float, level_xp: int, last_level_xp: int) -> float:
	return maxf(percent, 1.0) / 100.0 * float(level_xp if level_xp > 0 else maxi(last_level_xp, 1))


## One of `options` by its "weight" (all equal when none has one); {} for none.
static func weighted(rng: RandomNumberGenerator, options: Array) -> Dictionary:
	var total := 0.0
	for o: Dictionary in options:
		total += maxf(float(o.get("weight", 0.0)), 0.0)
	if options.is_empty():
		return {}
	if total <= 0.0:
		return options[rng.randi_range(0, options.size() - 1)]
	var x := rng.randf() * total
	for o: Dictionary in options:
		x -= maxf(float(o.get("weight", 0.0)), 0.0)
		if x <= 0.0:
			return o
	return options[-1]
