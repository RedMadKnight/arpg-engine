## The game's boss encounters (BossEncounter\*.bos) and the boss portals (gizmo type 66) that lead to
## them. A .bos is 120 bytes; our reading of the game data (nothing describes the layout to us): after
## the file's 16-byte header and its own fields, the 32-bit values at
##   72  the entrance number the hero arrives at in the boss's world (172, 191 the Butcher's...)
##   80  the encounter's quest range (QuestRange: Diablo_Fight, Butcher_Fight...)
##   84, 88, 92  the boss's worlds (the first the arena; Diablo's shadow realm and last phase after it)
##   100 the boss world's script (A4_DiabloWorldScript...)
##   112 the level area the encounter belongs to, the one the boss portal stands in (A1_trDun_Leoric03)
##   116 the boss actor (Butcher, Diablo...)
## -1 where unset. A boss portal's marker names no world; its encounter is found by the marker's quest
## range (the encounter's), else by the portal actor's name (Boss_Portal_Butcher -> Butcher.bos,
## x1_Fortress_Malthael_Boss_Portal -> x1_fortress_MalthaelFight.bos): ours.
extends RefCounted

const GIZMO_BOSS_PORTAL := 66
const GROUP_WORLD := 48
const GROUP_RANGE := 58
const GROUP_AREA := 22
const GROUP_ACTOR := 1
const GROUP_SCRIPT := 35
const AT_ENTRANCE := 72
const AT_RANGE := 80
const AT_WORLDS := [84, 88, 92]
const AT_SCRIPT := 100
const AT_AREA := 112
const AT_BOSS := 116
const NAME_WORDS := ["x1_boss_portal_", "boss_portal_", "bossportal_", "_boss_portal", "_bossportal", "_portal",
		"x1_", "a1_", "a2_", "a3_", "a4_", "p1_", "p6_", "fight", "_"]

static var encounters: Array = []  # read once: [{"name", "entrance", "range", "worlds", "script", "area", "boss"}]


## One .bos read from its bytes: {} when it is too short.
static func parse(g: Object, name: String, bytes: PackedByteArray) -> Dictionary:
	if bytes.size() < AT_BOSS + 4:
		return {}
	var worlds: Array = []
	for at: int in AT_WORLDS:
		var w := _named(g, GROUP_WORLD, bytes.decode_s32(at), "Worlds", "wrl")
		if not w.is_empty():
			worlds.append(w)
	return {"name": name.get_file().get_basename(), "entrance": bytes.decode_s32(AT_ENTRANCE),
			"range": _named(g, GROUP_RANGE, bytes.decode_s32(AT_RANGE), "QuestRange", "qsr"), "worlds": worlds,
			"script": _named(g, GROUP_SCRIPT, bytes.decode_s32(AT_SCRIPT), "Script", "scr"),
			"area": _named(g, GROUP_AREA, bytes.decode_s32(AT_AREA), "LevelArea", "lvl"),
			"boss": _named(g, GROUP_ACTOR, bytes.decode_s32(AT_BOSS), "Actor", "acr")}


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


## A name cut down to compare a portal's with an encounter's (prefixes, "portal", "fight" left out).
static func key_of(name: String) -> String:
	var k := name.get_file().get_basename().to_lower()
	for w: String in NAME_WORDS:
		k = k.replace(w, "")
	return k


## The encounter a boss portal's marker opens: by its quest range, else by the actor's name. {} none.
static func of_portal(g: Object, actor: String, quest_range: String) -> Dictionary:
	var list := all(g)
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
