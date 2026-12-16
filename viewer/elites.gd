## Elite monsters: champions, rares and the rares' minions, from the game's data, and the ranks the
## monster files give (Monster flags: bit 0 Is Unique, bit 5 Is Boss, bit 4 Is Female; d3sno's names).
##
## From the data (GameBalance, d3sno's row layouts, switch build):
## - MonsterAffixes.gam (table type 18, slot 0xE8, 664-byte rows): the row name (pair at 0x0), Frequency
##   (0x18), ValidFor (0x24: 2 only on the ranged-only affixes, our reading), AffixType (0x2C: 9 the
##   elite affixes), Shown (0x34), and the power a champion and a rare get (On_Spawn_Power_Champion
##   0x228, On_Spawn_Power_Rare 0x22C, power SNOs). Their names: MonsterAffixNames.stl under the row name.
## - MonsterNames.gam (type 19, slot 0xF8, 160-byte rows): the row name (pair at 0x0: ColdAuraPrefix001),
##   AffixType (0x18: 0 prefix, 1 suffix) and AffixEffect (0x1C, text: the affix the name goes with, or
##   Generic). Their words: MonsterNames.stl under the row name, "[m]...[f]..." when they differ by sex.
##
## Ours: how many affixes, the life, damage, speed and experience multipliers, the
## colours. What the affixes do is ours too (affixes.gd), after their names.
extends RefCounted

const AFFIX_FILE := "GameBalance\\MonsterAffixes.gam"
const NAME_FILE := "GameBalance\\MonsterNames.gam"
const AFFIX_SLOT := 0xE8
const AFFIX_ROW := 664
const NAME_SLOT := 0xF8
const NAME_ROW := 160
const ELITE_AFFIX := 9
const RANGED_ONLY := 2

const FLAG_UNIQUE := 1
const FLAG_FEMALE := 16
const FLAG_BOSS := 32

const CHAMPION := "champion"
const RARE := "rare"
const MINION := "minion"
const UNIQUE := "unique"
const BOSS := "boss"

## rank -> [life, damage, experience] multipliers. The experience a kill gives: x3 a champion, x5 a
## rare, x1 the rest (the game's). The life (ours) only when the monster file gives none for the rank:
## a champion's, a rare's and a minion's is its file's (RANK_LIFE) times the globals' elite life scalar
## of the difficulty, a unique's and a boss's the unique and boss scalar (main.gd _make_elite,
## _life_top). The damage is ours.
const SCALES := {CHAMPION: [3.0, 1.5, 3.0], RARE: [4.0, 1.75, 5.0], MINION: [1.5, 1.2, 1.0],
		UNIQUE: [1.0, 1.5, 1.0], BOSS: [1.0, 2.0, 1.0]}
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
const FAST := "Fast"
const FAST_SPEED := 1.35  # ours
const JUGGERNAUT := "Juggernaut"
const JUGGERNAUT_LIFE := 1.5  # ours

var affixes: Array = []     # {"key", "text", "frequency", "champion", "rare"}
var prefixes := {}          # affix key or "Generic" -> [word]
var suffixes := {}


func _init(g: Object, locale: String) -> void:
	var texts := _list(g, "MonsterAffixNames", locale)
	var b: PackedByteArray = g.call("read", AFFIX_FILE) if g.call("has", AFFIX_FILE) else PackedByteArray()
	for at: int in _rows(b, AFFIX_SLOT, AFFIX_ROW):
		var key := _text(b, at)
		if b.decode_s32(at + 0x2C) != ELITE_AFFIX or b.decode_s32(at + 0x18) <= 0 or b.decode_s32(at + 0x34) == 0 \
				or b.decode_s32(at + 0x24) == RANGED_ONLY or key.contains("Don't Use"):
			continue
		var text := String(texts.get(_hash(key), ""))
		if text.is_empty():
			continue
		affixes.append({"key": key, "text": text, "frequency": b.decode_s32(at + 0x18),
				"champion": b.decode_s32(at + 0x228) > 0, "rare": b.decode_s32(at + 0x22C) > 0})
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


static func _list(g: Object, name: String, locale: String) -> Dictionary:
	for loc: String in [locale, "enUS"]:
		var path := "StringList\\" + name + ".stl|" + loc
		if g.call("has", path):
			return g.call("string_list", path)
	return {}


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


## `count` different affixes a `rank` can have, by their frequencies.
func roll(rng: RandomNumberGenerator, rank: String) -> Array:
	var pool := affixes.filter(func(a: Dictionary) -> bool: return bool(a[rank]))
	var out: Array = []
	for k in int(AFFIX_COUNT.get(rank, 1)):
		var total := 0
		for a: Dictionary in pool:
			total += int(a["frequency"])
		if total <= 0:
			break
		var r := rng.randi_range(0, total - 1)
		for a: Dictionary in pool:
			r -= int(a["frequency"])
			if r < 0:
				out.append(a)
				pool.erase(a)
				break
	return out


## A rare's name: a prefix and a suffix, of its first affix when the lists have words for it, else
## generic ones; in the monster's sex where the words differ.
func rare_name(rng: RandomNumberGenerator, rolled: Array, female: bool) -> String:
	var pick := func(by: Dictionary) -> String:
		var key := String(rolled[0]["key"]) if not rolled.is_empty() else ""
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
## its spread; of the level's life and life spread). {"minion_groups": [{weight, items [{handle, min,
## max, spread_min, spread_max}]}], "champion_groups": [{weight, items [{handle, count}]}],
## "rank_life": [6 floats], "no_drop_scale": the power its treasure classes' no-drop chances take
## (0x3B0), "health_drops": its four health drop records (0x2A8, 12 bytes each: normal, champion, rare,
## minion), [{chance, item (gbid), style (0 never, 1-4 every 20/25/33/50%, 5 on death, 6 on pack
## death)}]}; {} for a short or big-endian file.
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
	var drops: Array = []
	for k in 4:
		var at := r + 0x2A8 + 12 * k
		drops.append({"chance": b.decode_float(at), "item": b.decode_s32(at + 4), "style": b.decode_s32(at + 8)})
	return {"minion_groups": minions, "champion_groups": champions, "rank_life": life,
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


## The rank a monster file gives (its flags): boss, unique or "".
static func rank_of_flags(flags: int) -> String:
	if flags & FLAG_BOSS:
		return BOSS
	if flags & FLAG_UNIQUE:
		return UNIQUE
	return ""
