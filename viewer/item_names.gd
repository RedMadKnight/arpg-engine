## Magic and rare items' names from their affixes. A magic item: its first prefix affix's word, its own name, its
## first suffix affix's words (Affixes.stl by the affix's name; affix type 0 prefix, 1 suffix; 6, the superior
## and inferior rolls, names a normal item too). A rare one: two words, one of the item's kind and one of an
## affix: the item row and the affix row each name a string list of first words and one of second words (Rare
## Name Prefix and Suffix String List). Either the item's first word and the affix's second, or the affix's first
## and the item's second (the save's RareItemName: which way, the affix's list, and the two places in the lists).
## Words are in the gender of the noun they go with ("[ms]..[fs].." forms). Ours: a rolled item's name is drawn from
## its seed, so it needs no keeping; the first affix of a kind names a magic one.
extends RefCounted

const LISTS := 42                 # the StringList group
const PREFIX := 0
const SUFFIX := 1
const MADE := 6
const KEYS := ["rare_first", "rare_list", "rare_affix", "rare_item"]  # a kept name (main.gd ITEM_STATE_KEYS)

var g: Object = null
var loot: Object = null
var locale := ""
var fallback := "enUS"
var lists := {}   # list name -> its texts (label hash -> text)


func _init(game: Object, of: Object, shown_in: String, else_in: String) -> void:
	g = game
	loot = of
	locale = shown_in
	fallback = else_in


func texts(list: String) -> Dictionary:
	if not lists.has(list):
		var file := "StringList\\%s.stl|" % list
		var own: bool = g.call("has", file + locale)
		lists[list] = g.call("string_list", file + (locale if own else fallback)) if own or g.call("has", file + fallback) else {}
	return lists[list]


## The grammar tag a text starts with ("ms"), "" none.
static func gender_of(text: String) -> String:
	return text.substr(1, text.find("]") - 1) if text.begins_with("[") and text.contains("]") else ""


## A text's form for a gender: "[ms]a[fs]b" -> b for "fs"; the first when it has none for it; as it is untagged.
static func form(text: String, gender: String) -> String:
	if gender_of(text).is_empty():
		return text
	var at := text.find("[%s]" % gender) if not gender.is_empty() else 0
	at = maxi(at, 0)
	var from := text.find("]", at) + 1
	var to := text.find("[", from)
	return text.substr(from, (to if to >= 0 else text.length()) - from)


static func raised(text: String) -> String:
	return text.left(1).to_upper() + text.substr(1) if not text.is_empty() else text


func _affix(gbid: Variant) -> Dictionary:
	return (loot.get("affix_by_gbid") as Dictionary).get(int(gbid), {}) if loot != null else {}


func _list_name(handle: int) -> String:
	return String(g.call("sno_name", LISTS, handle)) if handle > 0 else ""


## A rare item's name as the save writes it: {"rare_first": 1 the item's word first, "rare_list": the affix's
## list, "rare_affix", "rare_item": the places in the two lists}; {} when it has none.
func rare_parts(it: Dictionary) -> Dictionary:
	if it.has("rare_list"):
		var kept := {}
		for k: String in KEYS:
			kept[k] = int(it.get(k, 0))
		return kept
	if int(it.get("rare_prefix", -1)) <= 0 or int(it.get("rare_suffix", -1)) <= 0:
		return {}
	var rng := RandomNumberGenerator.new()
	rng.seed = int(it.get("seed", 0)) * 31 + int(it.get("gbid", 0))
	var first := rng.randi() & 1
	var from: Array = []
	for gbid: Variant in it.get("affixes", []):
		var list := int(_affix(gbid).get("rare_suffix" if first == 1 else "rare_prefix", -1))
		if list > 0 and not texts(_list_name(list)).is_empty():
			from.append(list)
	if from.is_empty():
		return {}
	var list: int = from[rng.randi() % from.size()]
	var own := texts(_list_name(int(it["rare_prefix" if first == 1 else "rare_suffix"])))
	if own.is_empty():
		return {}
	return {"rare_first": first, "rare_list": list, "rare_affix": rng.randi() % texts(_list_name(list)).size(),
			"rare_item": rng.randi() % own.size()}


## The item's name, `base` its row's own text (its grammar tag still on it); "" when it has only that one.
func name_of(it: Dictionary, base: String) -> String:
	if int(it.get("unidentified", 0)) != 0:
		return ""
	match int(it.get("quality", 0)):
		2:
			var parts := rare_parts(it)
			if parts.is_empty():
				return ""
			var item_first := int(parts["rare_first"]) == 1
			var kind: Array = texts(_list_name(int(it.get("rare_prefix" if item_first else "rare_suffix", -1)))).values()
			var lent: Array = texts(_list_name(int(parts["rare_list"]))).values()
			if int(parts["rare_item"]) not in range(kind.size()) or int(parts["rare_affix"]) not in range(lent.size()):
				return ""
			var noun := String(kind[int(parts["rare_item"])])
			var word := form(String(lent[int(parts["rare_affix"])]), gender_of(noun))
			return raised(("%s %s" % ([form(noun, ""), word] if item_first else [word, form(noun, "")])).strip_edges())
		0, 1:
			var before := ""
			var after := ""
			var words := texts("Affixes") if not (it.get("affixes", []) as Array).is_empty() else {}
			for gbid: Variant in it.get("affixes", []):
				var a := _affix(gbid)
				var text := String(words.get(ClassDB.class_call_static("D3Game", "hash33", String(a.get("name", ""))), ""))
				var kind := int(a.get("affix_type", -1))
				if kind in [PREFIX, MADE] and before.is_empty():
					before = form(text, gender_of(base))
				elif kind == SUFFIX and after.is_empty():
					after = form(text, "")
			if before.is_empty() and after.is_empty():
				return ""
			return raised(" ".join([before, form(base, ""), after].filter(func(w: String) -> bool: return not w.is_empty())))
	return ""
