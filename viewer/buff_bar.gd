## What the player frame and the skill buttons show of the hero's buffs, read from the powers' own tags. A buff is
## a power's buff N on the hero (power_scripts.gd live, main.gd skill_buffs); tag T of buff N is
## base + N, the number written in decimal (buff 10 of 0x42100 is 0x42110):
## Icon 0x42100 (a UI image; none: not shown), Is Harmful 0x42200, Show Duration 0x42300, Is Displayed 0x42500
## (shown unless it is there and 0), Show Active On Skill Button 0x42900, Show Duration On Skill Button 0x43100.
## Its words are BuffTooltips.stl's "<power>_<N>" and "<power>_<N>_desc". Ours: one icon for a power's buffs
## with the same image (the longest time, the most instances), the harmful ones last and written in red, a skill
## button's bar the share of the longest of its shown buffs. A buff that merges its tooltip (Merges Tooltip 0x42600)
## has no icon beside the buff it merges into (Merge Tooltip Index 0x42700), whose words get its own while both are
## on (that it then has no icon is our reading). Not used: Player Can Cancel and Show In Buff Holder (which holder is
## not read).
extends RefCounted

const SkillsLib := preload("res://viewer/skills.gd")
const UiDialogLib := preload("res://viewer/ui_dialog.gd")
const ICON := 0x42100
const HARMFUL := 0x42200
const SHOW_TIME := 0x42300
const DISPLAYED := 0x42500
const MERGES := 0x42600
const MERGE_INTO := 0x42700
const ON_BUTTON := 0x42900
const TIME_ON_BUTTON := 0x43100
const MOST := 32
const PLACES := 14  # 2 rows of 7

var looks := {}   # "power|n" -> {"icon", "harmful", "timed", "button", "button_time", "text"} ({} not shown)
var texts := {}   # BuffTooltips.stl
var locale := ""
var female := SkillsLib.TextMarks.female


static func tag_of(base: int, n: int) -> int:
	return base + (n / 10) * 0x10 + n % 10


func look(g: Object, power: String, n: int, shown_in: String, else_in: String) -> Dictionary:
	if locale != shown_in or female != SkillsLib.TextMarks.female:  # (the words are the hero's own form)
		locale = shown_in
		female = SkillsLib.TextMarks.female
		looks.clear()
		var file := "StringList\\BuffTooltips.stl|"
		texts = g.call("string_list", file + (shown_in if g.call("has", file + shown_in) else else_in))
	var key := "%s|%d" % [power, n]
	if not looks.has(key):
		var out := {}
		if n >= 0 and n < MOST:
			var image := SkillsLib.int_tag(g, power, tag_of(ICON, n), 0)
			var icon: Texture2D = UiDialogLib.frame_of(image) if image != 0 and image != -1 \
					and SkillsLib.int_tag(g, power, tag_of(DISPLAYED, n), 1) != 0 else null
			out = {"icon": icon, "image": image, "harmful": SkillsLib.int_tag(g, power, tag_of(HARMFUL, n), 0) != 0,
					"timed": SkillsLib.int_tag(g, power, tag_of(SHOW_TIME, n), 0) != 0,
					"into": SkillsLib.int_tag(g, power, tag_of(MERGE_INTO, n), 0) if SkillsLib.int_tag(g, power, tag_of(MERGES, n), 0) != 0 else -1,
					"button": SkillsLib.int_tag(g, power, tag_of(ON_BUTTON, n), 0) != 0,
					"button_time": SkillsLib.int_tag(g, power, tag_of(TIME_ON_BUTTON, n), 0) != 0, "text": _words(g, power, n)}
		looks[key] = out
	return looks[key]


func _words(g: Object, power: String, n: int) -> String:
	var label := "%s_%d" % [power.get_file().get_basename(), n]
	var name := String(texts.get(SkillsLib.label_hash(label), ""))
	var said := SkillsLib.describe(g, power, texts, 1, label + "_desc")
	said = RegEx.create_from_string("[[][^]]*[]]").sub(said, "", true)
	return name if said.is_empty() or said.contains("?") else (name + "\n" + said).strip_edges()  # (a value the engine has not: no text)


## The look of the buff that `b` merges into at last (through others that merge too); {} when that one is not on or has
## no icon, or they merge in a ring.
func _merged_into(g: Object, held: Array, b: Dictionary, how: Dictionary, shown_in: String, else_in: String) -> Dictionary:
	var seen := [int(b["n"])]
	var last := {}
	var into := int(how.get("into", -1))
	while into >= 0:
		if into in seen:
			return {}
		seen.append(into)
		if not held.any(func(o: Dictionary) -> bool: return o["power"] == b["power"] and int(o["n"]) == into):
			break
		var other := look(g, String(b["power"]), into, shown_in, else_in)
		if other.is_empty() or other["icon"] == null:
			break
		last = other
		into = int(other.get("into", -1))
	return last


## Its kind on the bar (braki2 _opis_left_powers 7): a pet's, one of the hero's own skills, harmful, any other.
static func _kind(power: String, harmful: bool) -> int:
	var its := power.get_file().to_lower()
	if its.begins_with("pet_") or its.contains("_pet"):
		return 0  # (by its name: ours)
	if harmful:
		return 2
	return 1 if CLASSES.any(func(c: String) -> bool: return its.begins_with(c)) else 3


const CLASSES := ["barbarian_", "monk_", "wizard_", "witchdoctor_", "demonhunter_", "x1_crusader_", "p6_necro_"]


## The buffs of `held` ([{"power", "n", "from", "until", "count"}]) to show at `now`: {"frame": [{"icon", "left"
## (-1 no time), "count", "harmful", "text"}], "buttons": power -> {"count", "share", "on"}}.
func shown(g: Object, held: Array, now: float, shown_in: String, else_in: String) -> Dictionary:
	var by := {}
	var order: Array = []
	var buttons := {}
	var merged := []  # [the icon's key, words]
	for b: Dictionary in held:
		var how := look(g, String(b["power"]), int(b["n"]), shown_in, else_in)
		if how.is_empty():
			continue
		var left := float(b["until"]) - now
		if how["button"] or how["button_time"]:
			var s: Dictionary = buttons.get(b["power"], {"count": 0, "share": 0.0, "on": false})
			s["on"] = true
			s["count"] = maxi(int(s["count"]), int(b["count"]))
			if how["button_time"] and left < INF:
				s["share"] = maxf(float(s["share"]), left / maxf(float(b["until"]) - float(b["from"]), 0.01))
			buttons[b["power"]] = s
		if how["icon"] == null:
			continue
		var other := _merged_into(g, held, b, how, shown_in, else_in)
		if not other.is_empty():
			merged.append(["%s|%d" % [b["power"], other["image"]], how["text"]])
			if other["image"] != how["image"]:
				continue  # (of the same image: its time and count join below)
		var key := "%s|%d" % [b["power"], how["image"]]
		var t := left if how["timed"] and left < INF else -1.0
		if by.has(key):
			var e: Dictionary = by[key]
			e["left"] = maxf(float(e["left"]), t)
			e["count"] = maxi(int(e["count"]), int(b["count"]))
			e["harmful"] = bool(e["harmful"]) and bool(how["harmful"])
			continue
		by[key] = {"icon": how["icon"], "left": t, "count": int(b["count"]), "harmful": how["harmful"],
				"kind": _kind(String(b["power"]), bool(how["harmful"])),
				"text": how["text"] if other.is_empty() else other["text"]}  # (its own words are joined below)
		order.append(by[key])
	for m: Array in merged:
		var e: Dictionary = by.get(m[0], {})
		if not e.is_empty() and not String(m[1]).is_empty() and not String(e["text"]).contains(m[1]):
			e["text"] = (String(e["text"]) + "\n" + String(m[1])).strip_edges()
	if order.size() > PLACES:  # full: the lowest kinds, the last gained of them first, are left out
		var kept := []
		for kind in 4:
			kept.append_array(order.filter(func(e: Dictionary) -> bool: return int(e["kind"]) == kind))
		kept.resize(PLACES)
		order = order.filter(func(e: Dictionary) -> bool: return kept.any(func(o: Dictionary) -> bool: return is_same(o, e)))
	var frame: Array = order.filter(func(e: Dictionary) -> bool: return not e["harmful"])
	frame.append_array(order.filter(func(e: Dictionary) -> bool: return e["harmful"]))
	return {"frame": frame, "buttons": buttons}
