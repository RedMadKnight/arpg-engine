## The game's boss encounters (BossEncounter\*.bos) and the boss portals (gizmo type 66) that lead to
## them. A .bos is 120 bytes (BossEncounterDefinition, d3sno f62 layout; the offsets below count the
## file's 16-byte header): the 32-bit values at
##   28, 32, 36, 40  string labels (name, information, join instruction, taunt; Boss_Strings.stl), 44 the
##       mural (a picture frame's hash)
##   48  Reset On Fail: a reset deletes the boss worlds, built afresh next time
##   52  Work As Portal Before Quest Range: before its range the portal is a plain portal
##   56  Cleanup Monsters And Powers: on completion the foes left die (no XP, no loot)
##   60  Reset Quest Step: a reset with Reset On Fail moves the quest back to the range's first step
##   64  Always Work As Portal In Open World: in Adventure Mode a plain portal
##   68  Show UI In Single Player
##   72  the entrance number the hero arrives at in the first world (172, 191 the Butcher's...)
##   76  the warp's fade-in time (float, seconds)
##   80  the encounter's quest range (QuestRange: Diablo_Fight, Butcher_Fight...)
##   84, 88, 92, 96  the boss worlds (the first the arena; Diablo's shadow realm and last phase after it)
##   100, 104, 108  the scripts: Reset (OnReset), Complete (OnComplete), Start (OnStart)
##   112 the waypoint level area the encounter belongs to (the waypoint map's, in Adventure Mode)
##   116 the boss actor (Butcher, Diablo...)
## -1 where unset. A boss portal's marker names no world; the portal actor's SNO tag 0x103AD names its
## encounter (all 35 boss portals have one: Cain's door Boss_Portal_BinklesHulkOut -> A1_LeahHulkOut.bos).
## Without it: found by the marker's quest range (the encounter's), else by the portal actor's name (Boss_Portal_Butcher -> Butcher.bos,
## x1_Fortress_Malthael_Boss_Portal -> x1_fortress_MalthaelFight.bos): ours.
extends RefCounted

const GIZMO_BOSS_PORTAL := 66
const AT_NAME := 28
const AT_TAUNT := 40
const AT_MURAL := 44
const TAG_ENCOUNTER := 0x103ad
const GROUP_ENCOUNTER := 64
const GROUP_WORLD := 48
const GROUP_RANGE := 58
const GROUP_AREA := 22
const GROUP_ACTOR := 1
const GROUP_SCRIPT := 35
const AT_RESET_ON_FAIL := 48
const AT_PORTAL_BEFORE_RANGE := 52
const AT_CLEANUP := 56
const AT_RESET_QUEST_STEP := 60
const AT_PORTAL_IN_OPEN_WORLD := 64
const AT_SHOW_UI := 68
const AT_ENTRANCE := 72
const AT_FADE_IN := 76
const AT_RANGE := 80
const AT_WORLDS := [84, 88, 92, 96]
const AT_SCRIPTS := [100, 104, 108]  # Reset, Complete, Start
const AT_AREA := 112
const AT_BOSS := 116
const NAME_WORDS := ["x1_boss_portal_", "boss_portal_", "bossportal_", "_boss_portal", "_bossportal", "_portal",
		"x1_", "a1_", "a2_", "a3_", "a4_", "p1_", "p6_", "fight", "_"]

## read once: [{"name", "entrance", "fade", "range", "worlds", "reset", "complete", "start" (scripts),
## "area", "boss", "reset_on_fail", "portal_before_range", "cleanup", "reset_quest_step",
## "portal_in_open_world", "show_ui"}]
static var encounters: Array = []


## One .bos read from its bytes: {} when it is too short.
static func parse(g: Object, name: String, bytes: PackedByteArray) -> Dictionary:
	if bytes.size() < AT_BOSS + 4:
		return {}
	var worlds: Array = []
	for at: int in AT_WORLDS:
		var w := _named(g, GROUP_WORLD, bytes.decode_s32(at), "Worlds", "wrl")
		if not w.is_empty():
			worlds.append(w)
	var scripts: Array = []
	for at: int in AT_SCRIPTS:
		scripts.append(_named(g, GROUP_SCRIPT, bytes.decode_s32(at), "Script", "scr"))
	return {"name": name.get_file().get_basename(), "entrance": bytes.decode_s32(AT_ENTRANCE),
			"fade": maxf(bytes.decode_float(AT_FADE_IN), 0.0),
			"range": _named(g, GROUP_RANGE, bytes.decode_s32(AT_RANGE), "QuestRange", "qsr"), "worlds": worlds,
			"reset": scripts[0], "complete": scripts[1], "start": scripts[2],
			"area": _named(g, GROUP_AREA, bytes.decode_s32(AT_AREA), "LevelArea", "lvl"),
			"boss": _named(g, GROUP_ACTOR, bytes.decode_s32(AT_BOSS), "Actor", "acr"),
			"reset_on_fail": bytes.decode_s32(AT_RESET_ON_FAIL) != 0,
			"portal_before_range": bytes.decode_s32(AT_PORTAL_BEFORE_RANGE) != 0,
			"cleanup": bytes.decode_s32(AT_CLEANUP) != 0,
			"reset_quest_step": bytes.decode_s32(AT_RESET_QUEST_STEP) != 0,
			"portal_in_open_world": bytes.decode_s32(AT_PORTAL_IN_OPEN_WORLD) != 0,
			"show_ui": bytes.decode_s32(AT_SHOW_UI) != 0,
			"title": bytes.decode_u32(AT_NAME), "taunt": bytes.decode_u32(AT_TAUNT), "mural": bytes.decode_u32(AT_MURAL)}


static func _named(g: Object, group: int, handle: int, folder: String, ext: String) -> String:
	if handle <= 0 or g == null:
		return ""
	var n := String(g.call("sno_name", group, handle))
	return "" if n.is_empty() else "%s%s%s.%s" % [folder, char(92), n, ext]


static func all(g: Object) -> Array:
	if encounters.is_empty() and g != null:
		for n: String in g.call("list", "BossEncounter" + char(92) + "*"):
			var e := parse(g, n, g.call("file_bytes", n))
			if not e.is_empty() and not (e["worlds"] as Array).is_empty():
				encounters.append(e)
	return encounters


## The encounter named `name` (its file's: Butcher), {} none.
static func named(g: Object, name: String) -> Dictionary:
	if name.is_empty():
		return {}
	for e: Dictionary in all(g):
		if String(e["name"]) == name:
			return e
	return {}


## A name cut down to compare a portal's with an encounter's (prefixes, "portal", "fight" left out).
static func key_of(name: String) -> String:
	var k := name.get_file().get_basename().to_lower()
	for w: String in NAME_WORDS:
		k = k.replace(w, "")
	return k


## The encounter a boss portal's marker opens: its actor's tag, else by its quest range, else by the actor's name. {} none.
static func of_portal(g: Object, actor: String, quest_range: String) -> Dictionary:
	var list := all(g)
	var tag := int(((g.call("actor_info", actor) as Dictionary).get("sno_tags", {}) as Dictionary).get(TAG_ENCOUNTER, 0)) if g != null else 0
	var tagged := named(g, String(g.call("sno_name", GROUP_ENCOUNTER, tag))) if tag > 0 else {}
	if not tagged.is_empty():
		return tagged
	if not quest_range.is_empty():
		for e: Dictionary in list:
			if String(e["range"]).to_lower() == quest_range.to_lower():
				return e
	var k := key_of(actor)
	if k.is_empty():
		return {}
	for e: Dictionary in list:
		if key_of(e["name"]) == k:
			return e
	for e: Dictionary in list:  # x1_Fortress_Malthael_Boss_Portal and x1_fortress_MalthaelFight
		var ek := key_of(e["name"])
		if ek.contains(k) or k.contains(ek):
			return e
	return {}
