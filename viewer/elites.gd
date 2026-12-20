## Elite monsters: champions, rares and the rares' minions, from the game's data, and the ranks the
## monster files give (Monster flags: bit 0 Is Unique, bit 2 Is Elite, bit 5 Is Boss, bit 4 Is Female;
## d3sno's names).
##
## From the data (GameBalance, d3sno's row layouts, switch build):
## - MonsterAffixes.gam (table type 18, slot 0xE8, 664-byte rows; d3sno cov_gam_row_fields_switch):
##   the row name (pair at 0x0), gbid (0x10), Frequency (0x18), AffixLevelMin / Max (0x1C, 0x20),
##   ValidFor (0x24: 0 all, 1 rares only, 2 ranged monsters only, 3 champions only), BaseElement (0x28,
##   a damage type, -1 none), AffixType (0x2C: 9 the random elite affixes), AvailableForUniques (0x30),
##   Shown (0x34), Defensive (0x38), CrowdControl (0x3C), the attribute formulas (10 x 24 bytes from
##   0x40: the attribute 0x0, its parameter 0x4, the formula pair at +0x10) and a rare minion's own
##   ones (10 x 24 bytes from 0x130, the same), the power run where it dies (On_Death_Power 0x220), the
##   powers a rare minion, a champion and a rare get (On_Spawn_Power 0x224, 0x228, 0x22C, power SNOs;
##   spawn_power) and the allowed-by-level bytes (99 at 0x230).
##   Their names: MonsterAffixNames.stl under the row name.
## - MonsterNames.gam (type 19, slot 0xF8, 160-byte rows): the row name (pair at 0x0: ColdAuraPrefix001),
##   AffixType (0x18: 0 prefix, 1 suffix) and AffixEffect (0x1C, text: the affix the name goes with, or
##   Generic). Their words: MonsterNames.stl under the row name, "[m]...[f]..." when they differ by sex.
##
## The Switch rows store gbid 0: a row's gbid is then the game balance id of its name (D3Game gbid).
##
## How many and which affixes an elite gets is the game's rule (roll): the count from the monster
## level's four affix weights (MonsterLevels 0xDC..0xE8), the eligible rows by their frequencies. Each
## affix's attribute formulas and its rank's base row are applied as the game's (attributes_of,
## base_row; main.gd _make_elite); there is no rank damage multiplier. Ours: the life multiplier when
## the monster file gives none, the colours. An affix's on-spawn power whose script runs here
## (power_scripts.gd) is started on the monster (main.gd _make_elite, braki2 189); for the others what
## the affix does is ours (affixes.gd, after their names; Fast's speed and Juggernaut's life in main.gd).
extends RefCounted

const AFFIX_FILE := "GameBalance\\MonsterAffixes.gam"
const NAME_FILE := "GameBalance\\MonsterNames.gam"
const AFFIX_SLOT := 0xE8
const AFFIX_ROW := 664
const NAME_SLOT := 0xF8
const NAME_ROW := 160
const ELITE_AFFIX := 9
const VALID_ALL := 0
const VALID_RARE := 1
const RANGED_ONLY := 2
const VALID_CHAMPION := 3
const LEVEL_BYTES := 0x230  # 99 bytes: may a monster of level n have it (index n - 1)
const LEVELS := 99
const MOST_AFFIXES := 8

const FLAG_UNIQUE := 1
const FLAG_ELITE := 4
const FLAG_FEMALE := 16
const FLAG_BOSS := 32

const CHAMPION := "champion"
const RARE := "rare"
const MINION := "minion"
const UNIQUE := "unique"
const BOSS := "boss"

## rank -> [life, experience] multipliers. The experience a kill gives: x3 a champion, x5 a rare, x1
## the rest (the game's). The life (ours) only when the monster file gives none for the rank: a
## champion's, a rare's and a minion's is its file's (RANK_LIFE) times the globals' elite life scalar
## of the difficulty, a unique's and a boss's the unique and boss scalar (main.gd _make_elite,
## _life_top). No damage multiplier: a rank's extra stats are its base row's formulas (base_row).
const SCALES := {CHAMPION: [3.0, 3.0], RARE: [4.0, 5.0], MINION: [1.5, 1.0], UNIQUE: [1.0, 1.0], BOSS: [1.0, 1.0]}
## rank -> where its life factor is in a monster file's rank life (monster_spawns "rank_life"; its
## spread the next)
const RANK_LIFE := {CHAMPION: 0, RARE: 2, MINION: 4}
## rank -> colour of its name, its bar, its light and its minimap dot (ours, as the game's look)
const COLOURS := {CHAMPION: Color(0.45, 0.62, 1.0), RARE: Color(1.0, 0.88, 0.3), MINION: Color(0.95, 0.85, 0.55),
		UNIQUE: Color(1.0, 0.6, 0.2), BOSS: Color(1.0, 0.45, 0.15)}
## rank -> treasure class index of the monster file (first kill, normal, rare, champion, champion light):
## a rare's minion, a unique and a boss use the normal one; a champion the champion light one while
## others of its pack live (main.gd _reward)
const TREASURE := {CHAMPION: 3, RARE: 2}
const TREASURE_CHAMPION_LIGHT := 4
const AFFIX_COUNT := {CHAMPION: 1, RARE: 2}  # ours, for the early levels
## MonsterLevels columns (the offset / 4) of the monster 1..4 affix weights (0xDC..0xE8)
const AFFIX_WEIGHT_COLUMN := 0xDC / 4
const FAST := "Fast"
const FAST_SPEED := 1.35  # ours, when its on-spawn power does not run (its row has no formulas)
const JUGGERNAUT := "Juggernaut"
const JUGGERNAUT_LIFE := 1.5  # ours, when its on-spawn power does not run (as Fast)
## The rank base rows (the game's global GBIDs 83 champion, 84 rare minion, 85 rare, 86 unique and
## boss): added to every monster of the rank after its own affixes. Their global GBID list is not in
## the data we read; the rows are the non-random ones (AffixType not 9) of these names (ours, from the
## Switch MonsterAffixes.gam: Movement_Scalar formulas and the rank's on-spawn power). A normal monster
## gets none.
const BASE_ROWS := {CHAMPION: "ChampionBase", MINION: "Minion", RARE: "Rare", UNIQUE: "Unique", BOSS: "Unique"}
## The attributes the affix formulas set (Switch attribute ids, d3sno x360_attributes switch_id) ->
## name; an entry with a parameter is kept as "Name#param" (Immunity#1: fire).
const AFFIX_ATTRIBUTES := {96: "Resistance_All", 125: "Hitpoints_Percent", 171: "Movement_Scalar",
		200: "Attacks_Per_Second_Bonus", 293: "Immunity", 450: "Removes_Body_On_Death",
		561: "Damage_Type_Override", 562: "Minion_Count_Bonus_Percent", 578: "Base_Element",
		579: "Projectile_Amount_Bonus_Percent",
		# the champion brain's timers (braki2 355)
		567: "Champion_Clone_Time_Min_In_Seconds", 568: "Champion_Clone_Time_Delta_In_Seconds",
		569: "Champion_Clone_Hitpoint_Bonus_Percent", 570: "Champion_Clone_Damage_Bonus_Percent",
		572: "Champion_Ghostly_Inactive_Time_Min_In_Seconds", 573: "Champion_Ghostly_Inactive_Time_Delta_In_Seconds",
		574: "Champion_Ghostly_Active_Time_Min_In_Seconds", 575: "Champion_Ghostly_Active_Time_Delta_In_Seconds"}
## the integer ones (truncated): merged by the largest of the value there and the new one; the others
## (floats) added (braki2 212)
const INT_ATTRIBUTES := ["Immunity", "Base_Element", "Removes_Body_On_Death", "Damage_Type_Override"]
const INT_DEFAULTS := {"Base_Element": -1.0, "Damage_Type_Override": -1.0}  # the others 0
const ATTRIBUTE_NONE := -1  # an entry naming no attribute ends the list
const ATTRIBUTE_ENTRIES := 10
const ATTRIBUTE_ENTRY := 24
const ATTRIBUTES_AT := 0x40
const MINION_ATTRIBUTES_AT := 0x130

## every row: {"key", "gbid", "text" ("" when it has no name), "frequency", "level_min", "level_max",
## "levels" (PackedByteArray), "valid_for", "element", "type", "uniques", "shown", "defensive",
## "crowd_control", "champion", "rare" (has the rank's on-spawn power), "for_minions" (has minion
## attributes or a rare minion's on-spawn power), "attributes", "minion_attributes" (_attribute_entries)}
var affixes: Array = []
var by_gbid := {}           # gbid -> its row
var prefixes := {}          # affix key or "Generic" -> [word]
var suffixes := {}


func _init(g: Object, locale: String) -> void:
	var texts := _list(g, "MonsterAffixNames", locale)
	var b: PackedByteArray = g.call("read", AFFIX_FILE) if g.call("has", AFFIX_FILE) else PackedByteArray()
	for at: int in _rows(b, AFFIX_SLOT, AFFIX_ROW):
		var key := _text(b, at)
		var minion_list := _attribute_entries(b, at + MINION_ATTRIBUTES_AT)
		var gbid := b.decode_s32(at + 0x10)
		if gbid == 0 and not key.is_empty():
			gbid = int(ClassDB.class_call_static("D3Game", "gbid", key))
		var a := {"key": key, "gbid": gbid, "text": String(texts.get(_hash(key), "")),
				"frequency": b.decode_s32(at + 0x18), "level_min": b.decode_s32(at + 0x1C),
				"level_max": b.decode_s32(at + 0x20), "levels": b.slice(at + LEVEL_BYTES, at + LEVEL_BYTES + LEVELS),
				"valid_for": b.decode_s32(at + 0x24), "element": b.decode_s32(at + 0x28),
				"type": b.decode_s32(at + 0x2C), "uniques": b.decode_s32(at + 0x30) != 0,
				"shown": b.decode_s32(at + 0x34) != 0, "defensive": b.decode_s32(at + 0x38) != 0,
				"crowd_control": b.decode_s32(at + 0x3C) != 0,
				"champion": b.decode_s32(at + 0x228) > 0, "rare": b.decode_s32(at + 0x22C) > 0,
				"for_minions": minion_list.any(func(e: Dictionary) -> bool: return not (e["code"] as PackedByteArray).is_empty()) \
						or b.decode_s32(at + 0x224) > 0,
				"attributes": _attribute_entries(b, at + ATTRIBUTES_AT), "minion_attributes": minion_list,
				"death_power": _power_path(g, b.decode_s32(at + 0x220)),
				"spawn_powers": {MINION: _power_path(g, b.decode_s32(at + 0x224)),
					CHAMPION: _power_path(g, b.decode_s32(at + 0x228)), RARE: _power_path(g, b.decode_s32(at + 0x22C))}}
		affixes.append(a)
		by_gbid[int(a["gbid"])] = a
	var words := _list(g, "MonsterNames", locale)
	var n: PackedByteArray = g.call("read", NAME_FILE) if g.call("has", NAME_FILE) else PackedByteArray()
	for at: int in _rows(n, NAME_SLOT, NAME_ROW):
		var word := String(words.get(_hash(_text(n, at)), ""))
		if word.is_empty():
			continue
		var effect := n.slice(at + 0x1C, at + 0x9C).get_string_from_ascii()
		var into: Dictionary = prefixes if n.decode_s32(at + 0x18) == 0 else suffixes
		if not into.has(effect):
			into[effect] = []
		into[effect].append(word)


## A row's attribute entries from `at`: [{"attribute", "param", "code" (the formula's bytes, empty
## when it has none)}], up to the first whose attribute is -1 (none).
static func _attribute_entries(b: PackedByteArray, at: int) -> Array:
	var out: Array = []
	for k in ATTRIBUTE_ENTRIES:
		var e := at + ATTRIBUTE_ENTRY * k
		if e + ATTRIBUTE_ENTRY > b.size() or b.decode_s32(e) == ATTRIBUTE_NONE:
			break
		var o := b.decode_u32(e + 0x10) + 0x10
		var size := b.decode_u32(e + 0x14)
		var code := b.slice(o, o + size) if size > 0 and o + size <= b.size() else PackedByteArray()
		out.append({"attribute": b.decode_s32(e), "param": b.decode_s32(e + 4), "code": code})
	return out


## The base row of a monster `rank` (BASE_ROWS), {} for a normal monster or when the data has none.
func base_row(rank: String) -> Dictionary:
	var key := String(BASE_ROWS.get(rank, ""))
	if key.is_empty():
		return {}
	for a: Dictionary in affixes:
		if int(a["type"]) != ELITE_AFFIX and String(a["key"]) == key:
			return a
	return {}


## The attributes `rows` (MonsterAffixes rows) give a monster of `level` (braki2 212): each row's
## entries (a rare minion's, `minion`, its minion list instead) run with the level as the item and the
## monster level inputs (formula classes 2 and 3), an integer one truncated, into a set of the row's own
## where an attribute named twice keeps the last value; a row with a base element sets Base_Element
## in it. Each row's set is then merged into the monster's (from `base`, its own attributes when
## known; ours: the caller gives none) by the attribute's rule: the floats added, the integer ones
## (INT_ATTRIBUTES) the largest of the value there (INT_DEFAULTS, else 0) and the row's. Name
## (AFFIX_ATTRIBUTES, "Name#param" with a parameter) -> value; entries of other attributes left out.
static func attributes_of(g: Object, rows: Array, level: int, minion: bool, base := {}) -> Dictionary:
	var out := base.duplicate()
	if g == null:
		return out
	for a: Dictionary in rows:
		var row := {}
		for e: Dictionary in a.get("minion_attributes" if minion else "attributes", []):
			var name := String(AFFIX_ATTRIBUTES.get(int(e["attribute"]), ""))
			if name.is_empty():
				continue
			var key := name if int(e["param"]) < 0 else "%s#%d" % [name, int(e["param"])]
			var code: PackedByteArray = e["code"]
			var v := 0.0
			if not code.is_empty():
				v = float((g.call("formula_run", code, {2: level, 3: level}, "", 0) as Dictionary).get("value", 0.0))
			row[key] = float(int(v)) if name in INT_ATTRIBUTES else v
		if int(a.get("element", -1)) >= 0:
			row["Base_Element"] = float(int(a["element"]))
		for key: String in row:
			var name := key.get_slice("#", 0)
			if name in INT_ATTRIBUTES:
				out[key] = maxf(float(out.get(key, INT_DEFAULTS.get(name, 0.0))), float(row[key]))
			else:
				out[key] = float(out.get(key, 0.0)) + float(row[key])
	return out


static func _list(g: Object, name: String, locale: String) -> Dictionary:
	for loc: String in [locale, "enUS"]:
		var path := "StringList\\" + name + ".stl|" + loc
		if g.call("has", path):
			return g.call("string_list", path)
	return {}


## A power SNO's file path ("" for none).
static func _power_path(g: Object, handle: int) -> String:
	if handle <= 0:
		return ""
	var n := String(g.call("sno_name", 29, handle))
	return "" if n.is_empty() else "Power" + char(92) + n + ".pow"


## The power an affix row starts on a monster of `rank` when it is made (braki2 189): On Spawn Power
## for a rare minion (+0x224), a champion (+0x228), else (a rare, a unique, a boss, a normal monster)
## +0x22C; "" for none.
static func spawn_power(row: Dictionary, rank: String) -> String:
	var powers: Dictionary = row.get("spawn_powers", {})
	return String(powers.get(rank if rank in [MINION, CHAMPION] else RARE, ""))


static func _hash(s: String) -> int:
	return ClassDB.class_call_static("D3Game", "hash33", s)


static func _rows(b: PackedByteArray, slot: int, row: int) -> Array:
	var out: Array = []
	if b.size() < slot + 8:
		return out
	var at := b.decode_u32(slot) + 0x10
	var size := b.decode_u32(slot + 4)
	if at + size > b.size():
		return out
	for k in range(0, size - row + 1, row):
		out.append(at + k)
	return out


## A row's name: the (offset, size) pair at its start, the offset from the file's 16-byte header.
static func _text(b: PackedByteArray, at: int) -> String:
	var o := b.decode_u32(at) + 0x10
	var size := b.decode_u32(at + 4)
	return b.slice(o, o + size).get_string_from_ascii() if size > 0 and o + size <= b.size() else ""


## A monster's affixes, as the game builds them for every rank (braki2 126): `given` first (a rare
## minion's share of its rare's list, for_minions; a spawner's), then the monster file's own
## (`monster` "affixes", gbids), then random ones. A champion's and a rare's count is one to four by
## the monster level's four affix weights (`weights`, MonsterLevels "Monster 1..4 Affix Weight"), each
## own Shown affix shifting the weights down a slot (all 0: one), at most MOST_AFFIXES in all. A normal
## monster's, a unique's, a boss's and a rare minion's (`rank` NORMAL, UNIQUE, BOSS, MINION) is its
## monster file's random affix count (`monster` "random_affixes", 0x42C; no spawner's extra here)
## clamped to 1 .. MOST_AFFIXES less those present, none when that count is below 1. The count is
## first lowered to the rows that may go on it (_eligible); with one or none to pick the Defensive
## rows are left out. Each is picked by Frequency, none twice. After a pick, an elemental one leaves
## out the rows of other elements, a Defensive one the other Defensive ones, a Crowd Control one the
## other Crowd Control ones. Not here: the rank's hidden base affix row (added when the monster is made:
## base_row), the game's affix-choosing script. `ranged`: the monster shoots (the ranged-only rows);
## `level` the monster level.
const NORMAL := ""
func roll(rng: RandomNumberGenerator, rank: String, level: int, weights: Array, monster := {}, ranged := false,
		given := []) -> Array:
	var out: Array = []
	var element := -1
	for a: Dictionary in given:
		if not a in out:
			out.append(a)
			if element < 0 and int(a["element"]) >= 0:
				element = int(a["element"])
	var own: Array = []
	for gbid: int in monster.get("affixes", []):
		if by_gbid.has(gbid) and not by_gbid[gbid] in out:
			out.append(by_gbid[gbid])
			own.append(by_gbid[gbid])
			if element < 0 and int(by_gbid[gbid]["element"]) >= 0:
				element = int(by_gbid[gbid]["element"])
	var count := 0
	if rank in [CHAMPION, RARE]:
		var w: Array = []
		for k in 4:
			w.append(maxf(float(weights[k]), 0.0) if k < weights.size() else 0.0)
		for a: Dictionary in own:
			if bool(a["shown"]):
				w.pop_front()
				w.append(0.0)
		count = 1
		var sum := 0.0
		for x: float in w:
			sum += x
		if sum > 0.0:
			var r := rng.randf() * sum
			for k in 4:
				r -= float(w[k])
				if r < 0.0:
					count = k + 1
					break
		count = mini(count, MOST_AFFIXES - out.size())
	else:
		var asked := int(monster.get("random_affixes", 0))
		if asked >= 1:
			count = mini(asked, maxi(MOST_AFFIXES - out.size(), 0))
	if count <= 0:
		return out
	var disallowed: Array = monster.get("disallowed", [])
	var pool := affixes.filter(func(a: Dictionary) -> bool:
		return not a in out and _eligible(a, rank, level, element, disallowed, ranged))
	count = mini(count, pool.size())  # lowered to the rows there are first
	if count <= 1:
		pool = pool.filter(func(a: Dictionary) -> bool: return not bool(a["defensive"]))
	for k in count:
		var total := 0
		for a: Dictionary in pool:
			total += int(a["frequency"])
		if total <= 0:
			break
		var r := rng.randi_range(0, total - 1)
		var got: Dictionary = {}
		for a: Dictionary in pool:
			r -= int(a["frequency"])
			if r < 0:
				got = a
				break
		if got.is_empty():
			break
		out.append(got)
		pool.erase(got)
		var e := int(got["element"])
		if e >= 0:
			pool = pool.filter(func(a: Dictionary) -> bool: return int(a["element"]) < 0 or int(a["element"]) == e)
		if bool(got["defensive"]):
			pool = pool.filter(func(a: Dictionary) -> bool: return not bool(a["defensive"]))
		if bool(got["crowd_control"]):
			pool = pool.filter(func(a: Dictionary) -> bool: return not bool(a["crowd_control"]))
	return out


## Whether a MonsterAffixes row may be rolled on a monster of `rank` and `level` whose base element
## is `element` (-1 none): a random elite affix (AffixType 9) with a frequency, not in the monster's
## disallowed list, of no element or the same, within its levels (both bounds set: between them;
## else its allowed-by-level byte), of its ValidFor (rares, champions, ranged monsters), a unique's
## or a boss's only when available for uniques. Ours: rows named "Don't Use" left out.
static func _eligible(a: Dictionary, rank: String, level: int, element: int, disallowed: Array, ranged: bool) -> bool:
	if int(a["type"]) != ELITE_AFFIX or int(a["frequency"]) <= 0 or int(a["gbid"]) in disallowed \
			or String(a["key"]).contains("Don't Use"):
		return false
	if element >= 0 and int(a["element"]) >= 0 and int(a["element"]) != element:
		return false
	var lo := int(a["level_min"])
	var hi := int(a["level_max"])
	if lo >= 0 and hi >= 0:
		if level < lo or level > hi:
			return false
	else:
		var bytes: PackedByteArray = a["levels"]
		var i := clampi(level, 1, LEVELS) - 1
		if i >= bytes.size() or bytes[i] == 0:
			return false
	match int(a["valid_for"]):
		VALID_RARE:
			if rank != RARE:
				return false
		VALID_CHAMPION:
			if rank != CHAMPION:
				return false
		RANGED_ONLY:
			if not ranged:
				return false
	if rank in [UNIQUE, BOSS] and not bool(a["uniques"]):
		return false
	return true


## The affixes a rare's minions take from it: those with minion attributes or a rare minion's power,
## of its list without its monster file's own (`own`, gbids: those stay with the rare; braki2 126).
static func for_minions(rolled: Array, own := []) -> Array:
	return rolled.filter(func(a: Dictionary) -> bool: return bool(a["for_minions"]) and not int(a["gbid"]) in own)


## The names shown for `rolled`: the Shown ones that have a name.
static func shown_names(rolled: Array) -> Array:
	var out: Array = []
	for a: Dictionary in rolled:
		if bool(a.get("shown", true)) and not String(a.get("text", "")).is_empty():
			out.append(String(a["text"]))
	return out


## A rare's name: a prefix and a suffix, of its first affix when the lists have words for it, else
## generic ones; in the monster's sex where the words differ.
func rare_name(rng: RandomNumberGenerator, rolled: Array, female: bool) -> String:
	var pick := func(by: Dictionary) -> String:
		var shown := rolled.filter(func(a: Dictionary) -> bool: return bool(a.get("shown", true)))
		var key := String(shown[0]["key"]) if not shown.is_empty() else ""
		var list: Array = by.get(key, []) if rng.randf() < 0.5 else []
		if list.is_empty():
			list = by.get("Generic", [])
		return _sexed(String(list[rng.randi_range(0, list.size() - 1)]), female) if not list.is_empty() else ""
	return (pick.call(prefixes) + pick.call(suffixes)).strip_edges()


static func _sexed(word: String, female: bool) -> String:
	var m := word.find("[m]")
	var f := word.find("[f]")
	if m < 0 or f < 0:
		return word
	return word.substr(f + 3) if female else word.substr(m + 3, f - m - 3)


## A monster file's own packs (Monster .mon, Switch layout, the record at 0x10, d3sno's names): its
## minion spawn groups (pair at 0x4A0; 24 bytes each: weight 0x0, items pair 0x10; an item 20 bytes:
## actor 0x0, count min 0x4, count max 0x8, spread min 0xC, spread max 0x10) and its champion spawn
## groups (pair at 0x4B8; 24 bytes each: weight 0x4, items pair 0x10; an item 8 bytes: actor 0x0,
## count 0x4), and its life by rank (0x28C to 0x2A0: champion, its spread, rare, its spread, minion,
## its spread; of the level's life and life spread), its random affix count (0x42C), its own affixes
## (4 gbids at 0x430) and its disallowed ones (6 at 0x440; -1 none). {"minion_groups": [{weight,
## items [{handle, min, max, spread_min, spread_max}]}], "champion_groups": [{weight, items [{handle,
## count}]}], "rank_life": [6 floats], "random_affixes", "affixes", "disallowed", "no_drop_scale": the
## power its treasure classes' no-drop chances take (0x3B0), "health_drops": its four health drop
## records (0x2A8, 12 bytes each: normal, champion, rare, minion), [{chance, item (gbid), style (0
## never, 1-4 every 20/25/33/50%, 5 on death, 6 on pack death)}]}; {} for a short or big-endian file.
const MONSTER_HEADER := 0x10


static func monster_spawns(b: PackedByteArray) -> Dictionary:
	var r := MONSTER_HEADER
	if b.size() < r + 0x4C0 or b.decode_u32(0) != 0xDEADBEEF:
		return {}
	var minions: Array = []
	for at: int in _array(b, r + 0x4A0, 24):
		var items: Array = []
		for it: int in _array(b, at + 0x10, 20):
			items.append({"handle": b.decode_s32(it), "min": b.decode_s32(it + 4), "max": b.decode_s32(it + 8),
					"spread_min": b.decode_s32(it + 0x0C), "spread_max": b.decode_s32(it + 0x10)})
		minions.append({"weight": b.decode_float(at), "items": items})
	var champions: Array = []
	for at: int in _array(b, r + 0x4B8, 24):
		var items: Array = []
		for it: int in _array(b, at + 0x10, 8):
			items.append({"handle": b.decode_s32(it), "count": b.decode_s32(it + 4)})
		champions.append({"weight": b.decode_float(at + 4), "items": items})
	var life: Array = []
	for k in 6:
		life.append(b.decode_float(r + 0x28C + 4 * k))
	var own: Array = []
	for k in 4:  # the list ends at the first empty one
		if b.decode_s32(r + 0x430 + 4 * k) == -1:
			break
		own.append(b.decode_s32(r + 0x430 + 4 * k))
	var barred: Array = []
	for k in 6:
		if b.decode_s32(r + 0x440 + 4 * k) != -1:
			barred.append(b.decode_s32(r + 0x440 + 4 * k))
	var drops: Array = []
	for k in 4:
		var at := r + 0x2A8 + 12 * k
		drops.append({"chance": b.decode_float(at), "item": b.decode_s32(at + 4), "style": b.decode_s32(at + 8)})
	return {"minion_groups": minions, "champion_groups": champions, "rank_life": life,
			"random_affixes": b.decode_s32(r + 0x42C), "affixes": own, "disallowed": barred,
			"no_drop_scale": b.decode_float(r + 0x3B0), "health_drops": drops}


## The starts of an array's elements of `size` bytes: the pair (offset from the 16-byte header,
## size) at `at`.
static func _array(b: PackedByteArray, at: int, size: int) -> Array:
	var out: Array = []
	if at < 0 or at + 8 > b.size():
		return out
	var o := b.decode_u32(at) + MONSTER_HEADER
	var n := b.decode_u32(at + 4)
	if n <= 0 or n % size != 0 or o + n > b.size():
		return out
	for k in n / size:
		out.append(o + k * size)
	return out


## One of a monster's spawn `groups` by its float weight: a roll up to their total, the first whose
## running sum reaches it (those weighing about nothing left out); {} when none weighs anything.
static func pick_group(rng: RandomNumberGenerator, groups: Array) -> Dictionary:
	var total := 0.0
	for gr: Dictionary in groups:
		if float(gr["weight"]) > 0.0001:
			total += float(gr["weight"])
	if total <= 0.0:
		return {}
	var x := rng.randf() * total
	var last := {}
	for gr: Dictionary in groups:
		if float(gr["weight"]) <= 0.0001:
			continue
		last = gr
		x -= float(gr["weight"])
		if x <= 0.0:
			return gr
	return last


## The Elite Modifiers table (GameBalance, type 34: the type word at 0x1C; switch slot 0x188, 112-byte
## rows, d3sno x360_gam_tables / cov_gam_row_fields_switch): per elite class its crowd-control
## reductions (braki2 186), each a DR share and a DM time (ticks, given here in seconds): Stun (0x18,
## 0x1C), Charm (0x20, 0x24), Fear (0x38, 0x3C), Root (0x40, 0x44), Movement Slow (0x48, 0x4C, its
## ER 0x50), Attack Speed (0x54, 0x58, its ER 0x5C); and its Knockback Resist (0x60), Knockback ER
## (0x64) and Knockback Min (0x68). Consumption and Sessile (0x28..0x34) are not read (which controls
## use them was not seen). Row name (lower case) -> {"stun": [DR, DM], "charm", "fear", "root",
## "slow": [DR, DM, ER], "attack_speed": [DR, DM, ER], "resist", "er", "min"}; {} when no balance file
## holds the table. The file is found by its type (the files named with "lite" tried first, ours).
const ELITE_MODIFIERS := 34
const ELITE_MODIFIER_SLOT := 0x188
const ELITE_MODIFIER_ROW := 112


static func elite_modifiers(g: Object) -> Dictionary:
	var out := {}
	if g == null:
		return out
	var files: Array = Array(g.call("list", "GameBalance\\*lite*.gam")) + Array(g.call("list", "GameBalance\\*.gam"))
	for f: Variant in files:
		var b: PackedByteArray = g.call("read", String(f))
		if b.size() < 0x20 or b.decode_s32(0x1C) != ELITE_MODIFIERS:
			continue
		for at: int in _rows(b, ELITE_MODIFIER_SLOT, ELITE_MODIFIER_ROW):
			out[_text(b, at).to_lower()] = {"resist": b.decode_float(at + 0x60), "er": b.decode_float(at + 0x64),
					"min": b.decode_float(at + 0x68),
					"stun": [b.decode_float(at + 0x18), b.decode_s32(at + 0x1C) / 60.0],
					"charm": [b.decode_float(at + 0x20), b.decode_s32(at + 0x24) / 60.0],
					"fear": [b.decode_float(at + 0x38), b.decode_s32(at + 0x3C) / 60.0],
					"root": [b.decode_float(at + 0x40), b.decode_s32(at + 0x44) / 60.0],
					"slow": [b.decode_float(at + 0x48), b.decode_s32(at + 0x4C) / 60.0, b.decode_float(at + 0x50)],
					"attack_speed": [b.decode_float(at + 0x54), b.decode_s32(at + 0x58) / 60.0,
							b.decode_float(at + 0x5C)]}
		break
	return out


## An actor's Elite Modifiers row (braki2 208), by its elite class (the data's names, lower case):
## a player in a PvP game or a duel (`pvp_player`) "Player"; a champion, a rare, a rare's minion
## "Normal Champion", "Normal Rare", "Normal Minion"; any other monster whose monster file has Is
## Elite (`flags` bit 2) "Normal Tough"; else none: an actor of normal rank ("", a hero outside PvP
## too) "Normal Normal", a unique or a boss without Is Elite no row ({}). {} too when the table lacks
## the row. Always the "Normal" prefix: the other difficulties' rows (Nightmare, Hell, Inferno, X1,
## Dynamic) are not used.
const PLAYER_CLASS := "player"
const ELITE_MODIFIER_NAMES := {"": "normal normal", CHAMPION: "normal champion", RARE: "normal rare",
		MINION: "normal minion", PLAYER_CLASS: "player"}
const ELITE_MODIFIER_TOUGH := "normal tough"


static func elite_modifier(table: Dictionary, rank: String, flags := 0, pvp_player := false) -> Dictionary:
	var row := ""
	if pvp_player:
		row = String(ELITE_MODIFIER_NAMES[PLAYER_CLASS])
	elif rank in [CHAMPION, RARE, MINION]:
		row = String(ELITE_MODIFIER_NAMES[rank])
	elif flags & FLAG_ELITE:
		row = ELITE_MODIFIER_TOUGH
	elif rank.is_empty() or rank == PLAYER_CLASS:
		row = String(ELITE_MODIFIER_NAMES[""])
	return table.get(row, {}) if not row.is_empty() else {}


## The rank a monster file gives (its flags): boss, unique or "".
static func rank_of_flags(flags: int) -> String:
	if flags & FLAG_BOSS:
		return BOSS
	if flags & FLAG_UNIQUE:
		return UNIQUE
	return ""
