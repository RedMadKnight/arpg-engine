## The game's Condition files (.cnd, group 51): every test of one, and whether it holds. A treasure class's entry, a
## level area's spawn group or gizmo and an encounter's choice may name one; it holds when all the tests it sets do
## (braki2 382). The Switch layout (d3sno's ConditionDefinition), the record at 0x10.
extends RefCounted

const RECORD := 0x10
const SIZE := 0x4D8
const RANKS := ["", "champion", "rare", "unique", "boss"]  # bNormal .. bBoss (elites.gd's ranks)
const NAMES := {"lore": 59, "quest": 31, "world": 48, "area": 22, "range": 58, "skill": 29, "monster": 1, "buff": 29}


## The tests a file sets: {"tests": [[kind, ...]]}, {} for one that cannot be read. `named`: (group, handle) -> a
## SNO's name.
static func read(b: PackedByteArray, named: Callable) -> Dictionary:
	if b.size() < RECORD + SIZE or b.decode_u32(0) == 0xEFBEADDE:
		return {}
	var i := func(at: int) -> int: return b.decode_s32(RECORD + at)
	var name := func(kind: String, at: int) -> String: return String(named.call(NAMES[kind], b.decode_s32(RECORD + at)))
	var tests: Array = []
	if i.call(0x0C) != 0 or i.call(0x10) != 0:
		tests.append(["gender", i.call(0x0C) != 0, i.call(0x10) != 0])
	var classes := range(7).filter(func(k: int) -> bool: return i.call(0x14 + 4 * k) != 0)
	if not classes.is_empty():
		tests.append(["class", classes])
	for t: Array in [[0x30, "story"], [0x34, "adventure"], [0x38, "top_level"], [0x3C, "below_top"], [0x90, "all_acts"]]:
		if i.call(t[0]) != 0:
			tests.append([t[1]])
	for k in 3:
		if i.call(0x40 + 8 * k) > 0 and i.call(0x44 + 8 * k) >= 0:
			tests.append(["lore", name.call("lore", 0x40 + 8 * k), i.call(0x44 + 8 * k) == 1])
		var at := 0x58 + 16 * k
		if i.call(at) > 0:
			tests.append(["quest", {"quest": "Quest\\" + name.call("quest", at) + ".qst", "step": i.call(at + 4),
					"completed": i.call(at + 8), "assigned": i.call(at + 12)}])
		at = 0x94 + 16 * k
		if i.call(at) != 0 and i.call(at) != -1:
			tests.append(["item", i.call(at) & 0xFFFFFFFF, i.call(at + 4) != 0, i.call(at + 8), i.call(at + 12)])
		if i.call(0x10C + 8 * k) != 0 and i.call(0x10C + 8 * k) != -1:
			tests.append(["unknown", "label"])
		at = 0x124 + 12 * k
		if i.call(at) > 0:
			tests.append(["skill", name.call("skill", at), i.call(at + 4), i.call(at + 8)])
		at = 0x4A8 + 12 * k
		if i.call(at) > 0:
			tests.append(["unknown", "buff"])
	if i.call(0x88) >= 0:
		tests.append(["reward_act", i.call(0x88)])
	if i.call(0x8C) != 0:
		tests.append(["unknown", "bonus_act"])
	for t: Array in [[0xC4, "level"], [0xCC, "lootee_level"]]:  # (a most of 0: none)
		if i.call(t[0]) > 0 or i.call(t[0] + 4) > 0:
			tests.append([t[1], i.call(t[0]), i.call(t[0] + 4) if i.call(t[0] + 4) > 0 else 0x7FFFFFFF])
	for t: Array in [[0xD4, "difficulty"], [0xE8, "act"]]:  # (-1: none)
		if i.call(t[0]) >= 0 or i.call(t[0] + 4) >= 0:
			tests.append([t[1], i.call(t[0]), i.call(t[0] + 4) if i.call(t[0] + 4) >= 0 else 0x7FFFFFFF])
	if i.call(0xDC) >= 0 or i.call(0xE0) >= 0:
		tests.append(["tier", i.call(0xDC), i.call(0xE0)])
	if i.call(0xF0) > 1:
		tests.append(["unknown", "players"])
	for t: Array in [[0xF8, "world"], [0xFC, "area"], [0x100, "range"]]:
		if i.call(t[0]) > 0:
			tests.append([t[1], name.call(t[1], t[0])])
	if i.call(0x104) > 0 and i.call(0x108) >= 0:
		tests.append(["unknown", "follower"])
	var ranks := range(5).filter(func(k: int) -> bool: return i.call(0x148 + 4 * k) != 0)
	if not ranks.is_empty():
		tests.append(["rank", ranks.map(func(k: int) -> String: return RANKS[k])])
	if range(4).any(func(k: int) -> bool: return i.call(0x15C + 4 * k) > 0):
		tests.append(["unknown", "online"])  # platinum, the doubled goblins
	var monsters := range(15).filter(func(k: int) -> bool: return i.call(0x16C + 4 * k) > 0)
	if not monsters.is_empty():
		tests.append(["monster", monsters.map(func(k: int) -> String: return name.call("monster", 0x16C + 4 * k).to_lower())])
	for k in 6:
		var at: int = RECORD + 0x1A8 + 128 * k
		var flag := b.slice(at, at + 128).get_string_from_utf8()
		if not flag.is_empty():
			tests.append(["game_flag" if k < 3 else "player_flag", flag])
	if i.call(0x4D0) != 0 or i.call(0x4D4) != 0:
		tests.append(["unknown", "recipes"])
	return {"tests": tests}


## Whether all the tests of a file read (read) hold in `s`, the situation: "female", "class", "level", "top", "story",
## "act" (0, 100 .. 400, 3000 the open world), "difficulty", "tier" (a greater rift's, 0 in none), "in_rift", "world"
## and "area" (names), "lootee_level", "lootee_rank" (elites.gd's, "" normal), "lootee_actor" (a name), "reward_act", and
## what answers: "lore" (name), "quest" (test), "item" (gbid -> how many), "skill" (name -> level), "range" (name),
## "flag" and "player_flag" (name). A test of what is not known in `s`, or not kept by the engine, does not hold (but no
## word of the mode is the story, of a rift none, of a skill level 0).
static func holds(c: Dictionary, s: Dictionary) -> bool:
	return c.has("tests") and (c["tests"] as Array).all(func(t: Array) -> bool: return _holds(t, s))


static func _holds(t: Array, s: Dictionary) -> bool:
	match String(t[0]):
		"gender":
			return not (bool(t[1]) and bool(s.get("female", false))) and not (bool(t[2]) and not bool(s.get("female", false)))
		"class":
			return (t[1] as Array).has(int(s.get("class", -1)))
		"story":
			return bool(s.get("story", true))
		"adventure":
			return not bool(s.get("story", true))
		"top_level":
			return int(s.get("level", 1)) >= int(s.get("top", 70))
		"below_top":
			return int(s.get("level", 1)) < int(s.get("top", 70))
		"all_acts":
			return bool(s.get("all_acts", false))
		"level", "lootee_level", "difficulty", "act":
			return s.has(t[0]) and int(s[t[0]]) >= int(t[1]) and int(s[t[0]]) <= int(t[2])
		"tier":  # no least and a most: in no rift; else a greater rift of at least the one, below the other
			if int(t[1]) < 0:
				return not bool(s.get("in_rift", false))
			var tier := int(s.get("tier", 0))  # (from 1; the game's counts from 0)
			return tier > 0 and tier >= int(t[1]) and (int(t[2]) < 0 or tier - 1 < int(t[2]))
		"world", "area":
			return String(s.get(t[0], "")).nocasecmp_to(String(t[1])) == 0
		"rank":
			return s.has("lootee_rank") and (t[1] as Array).has(String(s["lootee_rank"]))
		"monster":
			return (t[1] as Array).has(String(s.get("lootee_actor", "")).to_lower())
		"reward_act":
			return s.has("reward_act") and int(s["reward_act"]) == int(t[1])
		"lore":
			return s.has("lore") and bool(s["lore"].call(t[1])) == bool(t[2])
		"quest", "range":
			return s.has(t[0]) and bool(s[t[0]].call(t[1]))
		"game_flag", "player_flag":
			var asks := "flag" if String(t[0]) == "game_flag" else "player_flag"
			return s.has(asks) and bool(s[asks].call(t[1]))
		"item":
			if not s.has("item"):
				return false
			var held := int(s["item"].call(int(t[1])))
			return held >= maxi(int(t[3]), 1) and (int(t[4]) <= 0 or held <= int(t[4])) if bool(t[2]) else held == 0
		"skill":
			var level := int(s["skill"].call(t[1])) if s.has("skill") else 0
			return level >= int(t[2]) and (int(t[3]) <= 0 or level <= int(t[3]))
	return false
