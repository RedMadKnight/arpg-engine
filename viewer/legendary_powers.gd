extends RefCounted
## Legendary powers: a legendary item's own power (Item_Power_Passive, attribute 1288, its power as
## the parameter, its value the attribute's formula: VALUE1 of the description), a set's power (the
## same attribute in SetItemBonuses.gam) and the powers worn in Kanai's Cube.
##
## The words are the game's: ItemPassivePowerDescriptions.stl, keyed by the case-sensitive hash33 of
## the power's file name (ItemPassive_Unique_Boots_007_x1 -> "Burn the ground you walk on, ..."),
## [{VALUE1} * 100] filled in from the value. What a power does is read from its English words by
## the patterns below (EFFECTS): our reading of the descriptions, not the game's power scripts.
## Powers whose words fit none of them are shown but do nothing. A power that runs from its own script
## (power_scripts.gd, braki2 185: its chunk uses only what the engine has) is not read from its words:
## main.gd power_totals leaves it out; the words stay the fallback for the others.

const ITEM_POWER_PASSIVE := 1288
const POWER_GROUP := 29
const LIST := "StringList\\ItemPassivePowerDescriptions.stl|"

## The kinds a description can be read as. Each pattern is matched on the English words with the
## value filled in and the colours taken out; the groups say the skill and the number.
##   skill_damage  a skill's damage up by a share       {skill, amount}
##   skill_cost    a skill's resource cost down          {skill, amount}
##   skill_cooldown_share / skill_cooldown_seconds        {skill, amount}
##   taken         all damage taken down, no condition  {amount}
##   low_life_crit every blow critical below a life share {amount}
##   gold_heals    gold picked up heals as much          {}
##   burn          the ground walked on burns, weapon damage a second {amount}
##   proc          a chance on a blow to deal a weapon blow around the foe {amount, element}
const NAME := "([A-Z][A-Za-z' -]*?[A-Za-z])"
const NUM := "([0-9]+(?:\\.[0-9]+)?)"
var EFFECTS: Array = [
	["skill_damage", "(?:[Tt]he )?damage of " + NAME + " is increased by " + NUM + "%"],
	["skill_damage", "[Ii]ncreases? the damage of " + NAME + " by " + NUM + "%"],
	["skill_damage", "^" + NAME + " (?:now )?deals " + NUM + "% (?:increased|more) damage"],
	["skill_damage", "^" + NAME + " (?:[a-z ,]+ and )?(?:has its|its) damage (?:is )?increased by " + NUM + "%"],
	["skill_damage", "^" + NAME + " damage is increased by " + NUM + "%"],
	["skill_damage", "^" + NAME + " (?:now )?[a-z][^.%]*? and (?:deals " + NUM + "% increased damage|has its damage increased by " + NUM + "%)"],
	["skill_cost", "[Rr]educes? the [A-Za-z ]*?cost of " + NAME + " by " + NUM + "%"],
	["skill_cooldown_share", "[Rr]educes? the cooldown of " + NAME + " by " + NUM + "%"],
	["skill_cooldown_seconds", "[Rr]educes? the cooldown of " + NAME + " by " + NUM + " seconds?"],
	["taken", "^[Rr]educes? (?:all )?damage taken by " + NUM + "%\\.?$"],
	["low_life_crit", "[Ww]hile below " + NUM + "% Life, all attacks are guaranteed Critical Hits"],
	["gold_heals", "^Picking up gold heals you"],
	["burn", "^Burn the ground you walk on, dealing " + NUM + "% weapon damage each second"],
	["proc", "^" + NUM + "% chance to .+ when (?:attacking|you hit)"],
	["proc", "^" + NUM + "% chance (?:on hit|on attack|when attacking) to"],
	["proc", "^Performing an attack has an? " + NUM + "% chance to"],
	["proc", "^()Chance (?:on hit|on attack|when attacking) to .*weapon damage"],
]
const ELEMENTS := {"fire": "fire", "fireball": "fire", "burn": "fire", "frozen": "cold", "cold": "cold", "ice": "cold",
	"lightning": "lightning", "poison": "poison", "acid": "poison", "holy": "holy", "arcane": "arcane"}

## A chance named with no number ("Chance on hit to ...") counts as this (ours); a proc that names
## no weapon damage deals one weapon blow (ours).
const PROC_CHANCE := 0.1
## Words that make an effect last a while or hold only at times: such a sentence is not read (its
## effect would count all the time).
static var _conditional := RegEx.create_from_string("(?i) for [0-9.?]+ seconds?| while | after | when | during | for (?:every|each) |stack")
static var _harmless := RegEx.create_from_string("(?i)weapon damage|smite|hurl|cast a|explode|lob|blast|fireball|fiery|orb|chain lightning|shock pulse|nova|bolts")
static var _share := RegEx.create_from_string("([0-9]+(?:\\.[0-9]+)?)(?:-([0-9]+(?:\\.[0-9]+)?))?% weapon damage")

var texts := {}       # hash33(power file name) -> its words in the chosen language
var texts_en := {}    # the same in English (what the patterns read)
var names := {}       # power handle -> its file name
var _effects := {}    # "handle:value" -> its effects (cached)
var _g: Object = null


func read_game(g: Object, language := "enUS") -> void:
	_g = g
	texts.clear()
	texts_en.clear()
	names.clear()
	_effects.clear()
	_rolled.clear()
	if g == null:
		return
	if g.call("has", LIST + "enUS"):
		texts_en = g.call("string_list", LIST + "enUS")
	texts = g.call("string_list", LIST + language) if g.call("has", LIST + language) else texts_en


func power_name(handle: int) -> String:
	if not names.has(handle):
		names[handle] = String(_g.call("sno_name", POWER_GROUP, handle)) if _g != null else ""
	return String(names[handle])


static func _key(name: String) -> int:
	return int(ClassDB.class_call_static("D3Game", "hash33", name))


## An item's power (from its row's own attributes): [handle, value]; [-1, 0] when it has none. The
## value is the attribute's formula, rolled with the item's seed (as loot.gd restore rolls its own
## attributes; the same seed gives the same value), or its maximum for `best` (the cube's).
var _rolled := {}  # "gbid:seed:best" -> [handle, value]


func item_power(item: Dictionary, best := false) -> Array:
	best = best or int(item.get("ancient", 0)) == 2  # a primal's power at its best too
	var key := "%d:%d:%s" % [int(item.get("gbid", 0)), int(item.get("seed", 0)), best]
	if not _rolled.has(key):
		_rolled[key] = _item_power(item, best)
	return _rolled[key]


func _item_power(item: Dictionary, best: bool) -> Array:
	var own: Array = item.get("attributes", [])
	for j in own.size():
		var a: Dictionary = own[j]
		if int(a.get("attribute", -1)) != ITEM_POWER_PASSIVE:
			continue
		var value := 0.0
		var code: PackedByteArray = a.get("code", PackedByteArray())
		if _g != null and not code.is_empty():
			var level := maxi(1, int(item.get("level", 1)))
			var r: Dictionary = _g.call("formula_run", code, {2: level}, "maximum" if best else "",
					int(item.get("seed", 0)) + 997 + j)
			value = float(r.get("value", 0.0))
		return [int(a.get("param", -1)), value]
	return [-1, 0.0]


## A power's words, the value filled in, colours out: in the chosen language, or English.
func describe(handle: int, value: float, english := false) -> String:
	var table: Dictionary = texts_en if english else texts
	var text := String(table.get(_key(power_name(handle)), ""))
	if text.is_empty() and not english:
		text = String(texts_en.get(_key(power_name(handle)), ""))
		english = true
	var shown_in := TextMarks.locale
	if english:
		TextMarks.locale = "enUS"
	var said := fill(text, value)
	TextMarks.locale = shown_in
	return said


## [ ... {VALUE1} ... ] -> the expression's number; {VALUE1} or {VALUE} alone -> the value; the
## colour marks out; |4second:seconds; and the like chosen (text_marks.gd).
const TextMarks := preload("res://viewer/text_marks.gd")


static func fill(text: String, value: float) -> String:
	var out := ""
	var at := 0
	for m: RegExMatch in RegEx.create_from_string("[[]([^][]*)[]]").search_all(text):
		out += text.substr(at, m.get_start() - at)
		at = m.get_end()
		var expr := RegEx.create_from_string("[{]VALUE[0-9]*[}]").sub(m.get_string(1), "(%s)" % str(value), true)
		var e := Expression.new()
		var result = e.execute() if e.parse(expr) == OK else null
		out += _number(float(result)) if result is float or result is int else "?"
	out += text.substr(at)
	out = RegEx.create_from_string("[{]VALUE[0-9]*[}]").sub(out, _number(value), true)
	out = RegEx.create_from_string("[{]/?c[^}]*[}]").sub(out, "", true)
	return TextMarks.resolve(out).strip_edges()


static func _number(v: float) -> String:
	if absf(v - roundf(v)) < 0.005:
		return str(int(roundf(v)))
	return String.num(v, 2)


## What a power does: a list of {kind, skill, amount, element}, read from its English words.
func effects(handle: int, value: float) -> Array:
	var key := "%d:%s" % [handle, str(value)]
	if not _effects.has(key):
		_effects[key] = read_effects(describe(handle, value, true))
	return _effects[key]


func read_effects(words: String) -> Array:
	var out: Array = []
	for sentence: String in words.split(". ", false):
		sentence = sentence.strip_edges()
		for rule: Array in EFFECTS:
			var m := RegEx.create_from_string(String(rule[1])).search(sentence)
			if m == null:
				continue
			var e := {"kind": String(rule[0])}
			var kind := String(rule[0])
			if kind != "proc" and kind != "low_life_crit" and _conditional.search(sentence) != null:
				break
			if kind.begins_with("skill_"):
				var number := m.get_string(2) if not m.get_string(2).is_empty() else m.get_string(3)
				e["amount"] = number.to_float() / (1.0 if kind == "skill_cooldown_seconds" else 100.0)
				# "Weapon Throw and Ancient Spear": each skill named
				for one: String in RegEx.create_from_string(",? and |, | or ").sub(m.get_string(1), "|", true).split("|", false):
					var each := e.duplicate()
					each["skill"] = one.strip_edges().to_lower()
					out.append(each)
				break
			elif kind == "gold_heals":
				e["amount"] = 1.0
			else:
				e["amount"] = m.get_string(1).to_float() / 100.0
			if kind == "proc":
				if _harmless.search(sentence) == null or sentence.contains(" that are "):
					break  # a summons, a pull, a charm, a cluck; a blow on some foes only: not run
				if m.get_string(1).is_empty():
					e["amount"] = PROC_CHANCE
				var s := _share.search(sentence)
				e["share"] = 1.0 if s == null else (s.get_string(1).to_float() + (s.get_string(2).to_float()
						if not s.get_string(2).is_empty() else s.get_string(1).to_float())) / 200.0
				e["element"] = ""
				for w: String in ELEMENTS:
					if sentence.to_lower().contains(w):
						e["element"] = ELEMENTS[w]
						break
			out.append(e)
			break
	return out


## All the powers in effect: [handle, value] pairs -> {kind: total} for the plain kinds,
## {kind: {skill: total}} for the skills' kinds, "procs": [{amount, element}].
func total(powers: Array) -> Dictionary:
	var out := {"procs": []}
	for p: Array in powers:
		if int(p[0]) < 0:
			continue
		for e: Dictionary in effects(int(p[0]), float(p[1])):
			var kind := String(e["kind"])
			if kind == "proc":
				out["procs"].append(e)
			elif e.has("skill"):
				if not out.has(kind):
					out[kind] = {}
				out[kind][e["skill"]] = float(out[kind].get(e["skill"], 0.0)) + float(e["amount"])
			elif kind == "low_life_crit":
				out[kind] = maxf(float(out.get(kind, 0.0)), float(e["amount"]))
			else:
				out[kind] = float(out.get(kind, 0.0)) + float(e["amount"])
	return out


## A skill's share from a skills' kind ("skill_damage", ...) for the skill's English name.
static func for_skill(totals: Dictionary, kind: String, skill_name: String) -> float:
	return float((totals.get(kind, {}) as Dictionary).get(skill_name.to_lower(), 0.0))
