## Paragon levels: past the hero's top level the experience goes to paragon levels (the game's
## ExperienceTableAlt.gam, DeltaXP per paragon level from 1), one count for every hero of the account,
## normal and hardcore apart. Each paragon level gives a point in one of the four categories in turn
## (core, offense, defense, utility: the paragon bonuses' Category 0..3; the turn order is the
## commonly described one). A bonus (ParagonBonuses.gam) takes points up to its PointsMax and gives
## its attributes' formulas once per point; the class bonuses (PlayerClass) show only for that class.
## Kept in user://paragon.json beside the heroes folder (ours: the game keeps it on its servers).
## Two bonuses, Life Regeneration and Life per Hit, go by the hero's level (the game's formula tables): the top
## one, as paragon points count only there. A category takes at most the sum of its bonuses' PointsMax; the points a full
## offense, defense or utility category cannot take go to core (itself held to its own sum). Taking
## back a category's points costs the globals' nParagonCategoryResetCost in gold (reset_gold).
extends RefCounted

const HeroesLib := preload("res://viewer/heroes.gd")
const FILE := "paragon.json"
const TOP_LEVEL := 70
const HERO_LEVEL := 3  # the formulas' identifier of the level of the one a power or bonus is on
const CATEGORIES := ["Core", "Offense", "Defense", "Utility"]
## A paragon bonus's attribute (Switch ids, d3sno ps3_attributes switch_id) -> the engine's stat name.
const STATS := {10: "strength", 11: "dexterity", 12: "intelligence", 13: "vitality", 171: "move_speed",
		152: "resource_max", 203: "attack_speed", 210: "cooldown_reduction", 248: "crit_chance",
		253: "crit_damage", 134: "life_percent", 32: "armor_percent", 96: "resist_all", 126: "life_regen",
		1350: "area_damage", 735: "cost_reduction", 347: "life_on_hit", 50: "gold_find"}
## The game's English words for the bonuses (shown through main's word list; ours where it has none).
const WORDS := {"strength": "Strength", "dexterity": "Dexterity", "intelligence": "Intelligence",
		"vitality": "Vitality", "move_speed": "Movement Speed", "resource_max": "Maximum Resource",
		"attack_speed": "Attack Speed", "cooldown_reduction": "Cooldown Reduction",
		"crit_chance": "Critical Hit Chance", "crit_damage": "Critical Hit Damage", "life_percent": "Life",
		"armor_percent": "Armor", "resist_all": "Resistance To All Elements", "area_damage": "Area Damage",
		"cost_reduction": "Resource Cost Reduction", "life_regen": "Life Regeneration", "life_on_hit": "Life per Hit", "gold_find": "Gold Find"}
## gPlayerClasses (d3sno cov_enums_core): the class a class bonus is for, by the hero's actor name.
const CLASS_KEYS := ["demonhunter", "barbarian", "wizard", "witchdoctor", "monk", "crusader", "necro"]

var bonuses: Array = []          # {name, category, index, class, max, stat, per_point}
var category_max: Array = []     # every bonus row's [category, class, PointsMax], the left out ones too
var reset_gold := 0              # gold to take back a category's points (globals' nParagonCategoryResetCost)
var xp_table := PackedInt64Array()
var data := {}                   # "normal" / "hardcore" -> {level, xp, spent: {bonus name: points}}
var file_override := ""          # the tests' file


## The paragon bonuses and the paragon experience table of the game.
func read_game(g: Object) -> void:
	bonuses.clear()
	category_max.clear()
	if g == null:
		return
	var path := "GameBalance" + char(92)
	for b: Dictionary in (g.call("balance_info", path + "ParagonBonuses.gam") as Dictionary).get("paragon", []):
		category_max.append([int(b["category"]), int(b["player_class"]), int(b["points_max"])])
		var attrs: Array = b.get("attributes", [])
		if attrs.is_empty():
			continue
		var stat: String = STATS.get(int(attrs[0]["attribute"]), "")
		var per := float((g.call("formula_run", attrs[0]["code"], {HERO_LEVEL: TOP_LEVEL}) as Dictionary).get("value", 0.0))
		if stat.is_empty() or per == 0.0:
			continue  # an attribute the engine has no use for, or a formula it cannot run (above)
		bonuses.append({"name": String(b["name"]), "category": int(b["category"]), "index": int(b["index"]),
				"class": int(b["player_class"]), "max": int(b["points_max"]), "stat": stat, "per_point": per,
				"icon": String(b.get("icon", ""))})
	xp_table = (g.call("balance_info", path + "ExperienceTableAlt.gam") as Dictionary).get("experience_alt",
			PackedInt64Array())


## The class index (gPlayerClasses) of a hero actor, -1 when none matches.
static func class_of(actor: String) -> int:
	var low := actor.to_lower()
	for i in CLASS_KEYS.size():
		if low.contains(CLASS_KEYS[i]):
			return i
	return -1


## How many of `level` paragon levels' points fall in `category` (0 core .. 3 utility), each level
## giving its point to the next category in turn, core first.
static func points_in(level: int, category: int) -> int:
	return level / 4 + (1 if level % 4 > category else 0)


## The most points `category` can hold for a hero of the class: the sum of its bonuses' PointsMax
## (the class's own and the shared ones); -1 (no most) before the table is read.
func category_cap(category: int, class_index: int) -> int:
	if category_max.is_empty():
		return -1
	var n := 0
	for row: Array in category_max:
		if int(row[0]) == category and (int(row[1]) == -1 or int(row[1]) == class_index):
			n += int(row[2])
	return n


## The points `level` paragon levels give `category` for a hero of the class: points_in held to the
## category's most, with what full offense, defense and utility categories cannot take put in core.
func points_for(level: int, category: int, class_index: int) -> int:
	if category != 0:
		var cap := category_cap(category, class_index)
		return points_in(level, category) if cap < 0 else mini(points_in(level, category), cap)
	var n := points_in(level, 0)
	for c in range(1, 4):
		var cap := category_cap(c, class_index)
		if cap >= 0:
			n += maxi(0, points_in(level, c) - cap)
	var core_cap := category_cap(0, class_index)
	return n if core_cap < 0 else mini(n, core_cap)


func account(hardcore: bool) -> Dictionary:
	var key := "hardcore" if hardcore else "normal"
	if not data.has(key):
		data[key] = {"level": 0, "xp": 0, "spent": {}}
	return data[key]


func level(hardcore: bool) -> int:
	return int(account(hardcore)["level"])


## The experience from the paragon level reached to the next one (0 past the table's end).
func xp_to_next(hardcore: bool) -> int:
	var at := level(hardcore)
	return int(xp_table[at]) if at < xp_table.size() else 0


## Experience past the top hero level: paragon levels gained (how many).
func gain(hardcore: bool, amount: int) -> int:
	var acc := account(hardcore)
	acc["xp"] = int(acc["xp"]) + amount
	var gained := 0
	while xp_to_next(hardcore) > 0 and int(acc["xp"]) >= xp_to_next(hardcore):
		acc["xp"] = int(acc["xp"]) - xp_to_next(hardcore)
		acc["level"] = int(acc["level"]) + 1
		gained += 1
	return gained


## The bonuses a hero of the class may take, by category and place.
func choices(class_index: int) -> Array:
	var out := bonuses.filter(func(b: Dictionary) -> bool: return int(b["class"]) == -1 or int(b["class"]) == class_index)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return [int(a["category"]), int(a["index"])] < [int(b["category"]), int(b["index"])])
	return out


func spent(hardcore: bool, name: String) -> int:
	return int((account(hardcore)["spent"] as Dictionary).get(name, 0))


func spent_in(hardcore: bool, category: int, class_index: int) -> int:
	var n := 0
	for b: Dictionary in choices(class_index):
		if int(b["category"]) == category:
			n += spent(hardcore, String(b["name"]))
	return n


func free_points(hardcore: bool, category: int, class_index: int) -> int:
	return points_for(level(hardcore), category, class_index) - spent_in(hardcore, category, class_index)


## Puts up to `count` free points in a bonus (fewer at its most): how many went in.
func spend(hardcore: bool, name: String, class_index: int, count := 1) -> int:
	for b: Dictionary in choices(class_index):
		if String(b["name"]) != name:
			continue
		var room := int(b["max"]) - spent(hardcore, name)
		var n := mini(count, mini(room, free_points(hardcore, int(b["category"]), class_index)))
		if n <= 0:
			return 0
		(account(hardcore)["spent"] as Dictionary)[name] = spent(hardcore, name) + n
		return n
	return 0


## Takes back the points of a category (the gold, reset_gold, is taken by the caller: main.gd
## paragon_reset).
func reset(hardcore: bool, category: int) -> void:
	var s: Dictionary = account(hardcore)["spent"]
	for b: Dictionary in bonuses:
		if int(b["category"]) == category:
			s.erase(String(b["name"]))


## What the points spent give a hero of the class: stat name -> amount.
func stats(hardcore: bool, class_index: int) -> Dictionary:
	var out := {}
	for b: Dictionary in choices(class_index):
		var n := spent(hardcore, String(b["name"]))
		if n > 0:
			out[b["stat"]] = float(out.get(b["stat"], 0.0)) + n * float(b["per_point"])
	return out


func _path() -> String:
	return file_override if not file_override.is_empty() else HeroesLib.dir.get_base_dir().path_join(FILE)


func load_file(path := "") -> void:
	var at := path if not path.is_empty() else _path()
	data = {}
	if FileAccess.file_exists(at):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(at))
		if parsed is Dictionary:
			for key: String in ["normal", "hardcore"]:
				var a: Variant = (parsed as Dictionary).get(key)
				if a is Dictionary:
					var spent_ints := {}
					for k: String in (a as Dictionary).get("spent", {}):
						spent_ints[k] = int(a["spent"][k])
					data[key] = {"level": int(a.get("level", 0)), "xp": int(a.get("xp", 0)), "spent": spent_ints}


func save_file(path := "") -> void:
	var f := FileAccess.open(path if not path.is_empty() else _path(), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(data, "\t"))
