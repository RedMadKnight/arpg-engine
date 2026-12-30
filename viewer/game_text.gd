## The game's own words for our interface, in the chosen language. An English label is looked up
## among the enUS entries of a few string lists (LISTS, the first list that has it wins; a trailing
## colon is ignored), and the same entry of the chosen language's list is returned. A label no list
## has stays English (our own words: Developer Tools, the camera keys).
extends RefCounted

const LISTS := ["ConsolePause", "GameOptions", "General", "ConsoleInventory", "ConsoleCharacterDetails",
		"ConsoleNavMenu", "ConsoleSkills", "Console", "H2OLayout", "Bnet_EscapeMenu", "Bnet_Campaign",
		"Bnet_Strings", "Bnet_Profile", "HeroDetails", "SkillsUI", "X1_ConsoleParagon",
		"UIToolTips", "UIPowers", "Achievements", "Errors", "Vendor", "ConsoleHeroCreate", "Tutorials",
		"ConsoleArtisan", "Gizmos", "ConsoleLeaderboards", "Bnet_HeroSelect", "ItemQuality",
		"Bnet_GameSettings", "ConsoleGameSettings", "WaypointMap", "Pets"]

var g: Object = null
var locale := "enUS"
var where := {}     # English text -> [list, key]
var lists := {}     # list -> {key: text} in the locale


func _init(game: Object = null, wanted := "enUS") -> void:
	g = game
	if g == null:
		return
	for name: String in LISTS:
		var path := "StringList" + char(92) + name + ".stl|enUS"
		if not bool(g.call("has", path)):
			continue
		var d: Dictionary = g.call("string_list", path)
		for k in d:
			var v := String(d[k]).strip_edges()
			if v.ends_with(":"):
				v = v.left(-1)
			if not v.is_empty() and v.length() < 60 and not where.has(v):
				where[v] = [name, k]
	set_locale(wanted)


func set_locale(wanted: String) -> void:
	locale = wanted
	lists.clear()


## The label in the chosen language, or the label itself.
func text(english: String) -> String:
	if g == null or locale == "enUS" or not where.has(english):
		return english
	var at: Array = where[english]
	var list: String = at[0]
	if not lists.has(list):
		var path := "StringList" + char(92) + list + ".stl|" + locale
		lists[list] = g.call("string_list", path) if bool(g.call("has", path)) else {}
	var out := String((lists[list] as Dictionary).get(at[1], english)).strip_edges()
	if out.ends_with(":") and not english.ends_with(":"):
		out = out.left(-1)
	if out.begins_with("["):  # forms by gender ([ms]...[fs]...[ah]...): the standalone one, else the first
		out = forms(out)
	return out if not out.is_empty() else english


## A text with forms by gender and number ("[ms]starożytny[fs]starożytna...[ah]Starożytne"): its
## [ah] form (a heading), else its first.
static func forms(text: String) -> String:
	var found := {}
	var first := ""
	for m: RegExMatch in RegEx.create_from_string("\\[([a-z]+)\\]([^\\[]*)").search_all(text):
		found[m.get_string(1)] = m.get_string(2).strip_edges()
		if first.is_empty():
			first = m.get_string(2).strip_edges()
	return String(found.get("ah", first)) if not found.is_empty() else text
