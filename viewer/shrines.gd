extends Node
## Shrines, pylons and health wells, as the game uses them (gizmo types PowerUp 10 and HealingWell 9,
## the actor's Gizmo Type tag 0x10301):
## - a shrine or pylon is used, its own light goes out, and it renews SHRINE_RENEW seconds later, wherever
##   the hero is by then (the user's choice: the game's stays used for good, Gizmo_State 1); one whose use
##   a script waits for stays used until the hero comes into a world again, so its scene is told once. Its
##   actor's Power On Operate (0x10360, a Power SNO) is the buff, lasting that power's Buff Duration
##   Min (0x513c0) + a random part of Buff Duration Delta (0x513d0) seconds (the tag's default 15 s
##   when the power has none); Heals On Operate (0x10706) heals and restores the hero fully;
## - a health well heals and restores the hero while it has charges (Gizmo_Charges): Num Charges
##   (0x103a0, default 1) at most, one taken per use; Recharge Time (0x10319, ticks) after a use one
##   charge comes back each recharge time until full. Its light is out while it is empty (ours: the
##   game plays its empty/closing animations).
## The game's activation effects (shrine_activate_*_Global) flare on it with its sound
## (Object_shrine_activate), and the hero wears the game's shrine buff effects (actor_shrine_buff_*)
## while the buff lasts.
##
## What a buff does is its power's (braki2 142): a power whose script runs here (power_scripts.gd runs)
## is cast by the hero and its buffs count as the scripts' do; otherwise the power's tags: Shrine Buff
## Attribute (0x9ab00, an actor attribute) set to Shrine Buff Bonus (0x9ab01, a formula), or up to
## four Generic Buff Attribute 0..3 (0xa0100 + 0x10 n) with their Formula (0xa0101 + 0x10 n); a set
## but invalid attribute cancels the whole buff. The attributes count on the hero through the engine's
## stat names (set_bonuses.gd stat_name, power_scripts.gd EXTRA_STATS: an experience attribute adds
## into the gear's experience group, not as a factor of its own); one the engine has no name for does
## nothing. Not done: the share to allies (Shrine Buff Allies 0x9ab02 within Shrine Buff Radius
## 0x9ab03: the engine's follower has no stats) and Has_Infinite_Shrine_Buffs (36000 ticks).
## A power with neither (ours, as before), after the kind's name:
## - Blessed: damage taken x BLESSED_TAKEN;
## - Enlightened: experience + ENLIGHTENED_XP;
## - Fortune: gold find + FORTUNE_GOLD;
## - Frenzied: attack speed x FRENZIED_SPEED;
## - Reloaded (and Skill), and the Channeling pylon: skills cost nothing;
## - Hoarder: each kill spills gold (HOARD_GOLD);
## - the Shield pylon: no damage taken;
## - the Power, Conduit and Speed pylons: the buff and its time only (their effects are not wired).

var main: Node
var buffs := {}    # kind -> {"until": time, "fx": [nodes on the hero], "data": its power's, "stats": {stat: amount}}
var spent := {}    # a used shrine or pylon (main.gd _thing_key) -> {"until": time (INF: a script's), "piece"}
var wells := {}    # a health well (main.gd _thing_key) -> {"charges", "max", "every", "next", "piece"}
var infos := {}    # actor -> its actor_info, read once

const TAG_GIZMO_TYPE := 0x10301
const TAG_POWER_ON_OPERATE := 0x10360   # TAG_ACTOR_GIZMO_POWER_ON_OPERATE (Power SNO, group 29)
const TAG_HEALS_ON_OPERATE := 0x10706   # TAG_ACTOR_POWERUP_HEALS_ON_OPERATE
const TAG_NUM_CHARGES := 0x103a0        # TAG_ACTOR_GIZMO_NUM_CHARGES (default 1)
const TAG_RECHARGE_TIME := 0x10319      # TAG_ACTOR_GIZMO_RECHARGE_TIME (ticks)
const TAG_BUFF_DURATION_MIN := 0x513c0  # power: Buff Duration Min (seconds; default 15)
const TAG_BUFF_DURATION_DELTA := 0x513d0
const BUFF_DURATION_DEFAULT := 15.0
const TAG_SHRINE_BUFF_ATTRIBUTE := 0x9ab00  # power: TAG_POWER_SHRINE_BUFF_ATTRIBUTE (actor attribute)
const TAG_SHRINE_BUFF_BONUS := 0x9ab01      # power: TAG_POWER_SHRINE_BUFF_BONUS (formula)
const TAG_GENERIC_BUFF_ATTRIBUTE := 0xa0100  # power: Generic Buff Attribute n at 0xa0100 + 0x10 n
const TAG_GENERIC_BUFF_FORMULA := 0xa0101    # its Formula n at 0xa0101 + 0x10 n
const GENERIC_BUFFS := 4
const NO_ATTRIBUTE := -1                     # the attribute tags' default (0xffffffff)
## Shrine attributes the engine's stat names lack (Switch ids): Gold_Find_Uncapped (in Gold_Find_Total
## it is added as Gold_Find is, uncapped: ours, the engine's gold_find), Magic_Find_Uncapped (the
## Desecrated Fortune shrine's: added outside the 3.0 cap of Magic_Find_Total, main.gd) and
## Experience_Bonus_Percent_Super_Scalar (the Desecrated Enlightened shrine's: its own factor, main.gd
## _kill_xp).
const SHRINE_STATS := {51: "gold_find", 61: "magic_find_uncapped", 1326: "xp_super"}
## The attributes' count (Switch: the largest id, 1401, + 1; d3sno x360_attributes switch_id): a shrine
## or generic buff attribute at or past it is invalid.
const ATTRIBUTE_COUNT := 1402
## The integer attributes (data type 1) as inclusive Switch id ranges [first, last, ...] (d3sno
## x360_attributes by switch_id); every other id is a float one (an id the table lacks too: ours).
const INT_ATTRIBUTE_RANGES := [
		1, 9, 30, 30, 41, 46, 48, 49, 57, 59, 66, 66, 69, 69, 76, 76, 100, 100, 102, 113,
		121, 121, 138, 138, 141, 141, 143, 143, 145, 145, 148, 149, 156, 156, 191, 191, 255, 255, 260, 260,
		280, 280, 290, 297, 302, 303, 305, 305, 307, 307, 309, 309, 318, 328, 338, 338, 352, 352, 355, 360,
		363, 365, 368, 369, 371, 371, 375, 379, 381, 381, 386, 387, 389, 396, 398, 404, 418, 422, 424, 426,
		433, 434, 436, 452, 454, 457, 459, 466, 470, 479, 481, 486, 488, 492, 523, 528, 530, 532, 544, 549,
		553, 553, 555, 560, 563, 563, 566, 566, 571, 571, 577, 578, 581, 581, 583, 583, 588, 654, 656, 660,
		662, 663, 667, 671, 673, 673, 675, 675, 682, 685, 688, 694, 703, 708, 710, 717, 720, 721, 723, 723,
		725, 725, 727, 732, 741, 741, 744, 745, 753, 759, 761, 803, 805, 805, 807, 845, 847, 1058, 1061, 1061,
		1064, 1066, 1068, 1070, 1072, 1073, 1075, 1088, 1092, 1096, 1098, 1109, 1111, 1111, 1130, 1134, 1207, 1207, 1210, 1211,
		1213, 1218, 1220, 1263, 1269, 1286, 1289, 1290, 1292, 1292, 1294, 1298, 1301, 1307, 1309, 1310, 1312, 1321, 1328, 1331,
		1335, 1335, 1337, 1338, 1342, 1346, 1352, 1352, 1354, 1355, 1357, 1364, 1371, 1372, 1375, 1375, 1377, 1380, 1382, 1388,
		1390, 1393, 1396, 1397, 1399, 1401]
const HAS_INFINITE_SHRINE_BUFFS := 1358  # attribute Has_Infinite_Shrine_Buffs (Switch id)
const INFINITE_SHRINE_TIME := 36000.0 / 60.0  # its shrine buff's 36000 ticks
const SkillsLib := preload("res://viewer/skills.gd")
const SetBonusesLib := preload("res://viewer/set_bonuses.gd")
const PowerScriptsLib := preload("res://viewer/power_scripts.gd")
const GIZMO_HEALING_WELL := 9
const GIZMO_POWER_UP := 10
const GIZMO_POOL := 79  # a Pool of Reflection: rest experience (main.gd grant_rest_xp, braki2 384)
const TAG_ACTIVATION_MESSAGE := 0x10380  # Powerup Activation Msg Label: a label's hash in Gizmos.stl
const POWER_GROUP := 29
const TICKS := 60.0
const BUFF_TIME := 120.0     # a buff whose power cannot be read (ours)
const BLESSED_TAKEN := 0.75
const ENLIGHTENED_XP := 0.25
const FORTUNE_GOLD := 0.25
const FRENZIED_SPEED := 1.25
const HOARD_GOLD := Vector2i(10, 40)
const POOL_MESSAGE := 3692163613  # "Experience gained increased by 25%." in Gizmos.stl (its label not known)
const SHRINE_RENEW := 180.0  # a used shrine or pylon can be used again (the user's choice, ours)
const WELL_REFILL := 60.0    # a well whose Recharge Time is 0 (ours)
const KINDS := ["Blessed", "Enlightened", "Fortune", "Frenzied", "Hoarder", "Reloaded", "Skill"]
## The pylons' kinds by a word of their actor's or power's name (ours: their reading of the names).
const PYLON_WORDS := {"infinite_casting": "Channeling", "channel": "Channeling", "invulnerable": "Shield",
		"shield": "Shield", "electrified": "Conduit", "conduit": "Conduit", "run_speed": "Speed",
		"speed": "Speed", "damage": "Power", "power": "Power"}
const P := "Particle\\"
const ACTIVATE := [P + "shrine_activate_castBeams1_Global.prt", P + "shrine_activate_crystals_Global.prt",
		P + "shrine_activate_discBeams_Global.prt", P + "shrine_activate_flash_Global.prt"]
const ON_HERO := [P + "actor_shrine_buff_glow.prt", P + "actor_shrine_buff_rays.prt",
		P + "actor_shrine_buff_sparkleDust.prt"]
const SOUND := "Sound\\Object_shrine_activate.snd"
const HEAL_ON_HERO := [P + "actor_shrine_buff_sparkleDust.prt"]


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


## The shrine kind of an actor by its name ("Blessed", ..., "Well", a pylon's kind), or "".
static func kind_of(actor: String) -> String:
	var n := actor.get_file().get_basename().to_lower()
	if n.begins_with("healthwell"):
		return "Well"
	if not n.contains("shrine") and not n.contains("pylon"):
		return ""
	for k: String in KINDS:
		if n.ends_with("_" + k.to_lower()):
			return "Reloaded" if k == "Skill" else k
	return _pylon_kind(n)


static func _pylon_kind(n: String) -> String:
	if not n.contains("lr_") and not n.contains("pylon"):
		return ""
	for w: String in PYLON_WORDS:
		if n.contains(w):
			return String(PYLON_WORDS[w])
	return ""


func _info(actor: String) -> Dictionary:
	if not infos.has(actor):
		var g: Object = main.call("_native_game")
		infos[actor] = (g.call("actor_info", actor) as Dictionary) if g != null and g.call("has", actor) else {}
	return infos[actor]


## A shrine, pylon or well: by its gizmo type, else by its name.
func is_shrine(piece: Node3D) -> bool:
	return not _kind(piece).is_empty()


## What the game says as it is used (its actor's Powerup Activation Msg Label), "" for none.
func _message(info: Dictionary) -> String:
	var label := int(_tag(info, TAG_ACTIVATION_MESSAGE, 0.0)) & 0xFFFFFFFF
	return "" if label == 0 or label == 0xFFFFFFFF else String(main.call("gizmo_text", label))


## The kind of `piece`: "Well", "Pool", a shrine's or pylon's kind, "Shrine" for a power-up gizmo of no known
## kind, or "".
func _kind(piece: Node3D) -> String:
	var actor := String(piece.get_meta("actor", ""))
	var named := kind_of(actor)
	var info := _info(actor)
	var gizmo := int(info.get("gizmo_type", -1))
	if gizmo == GIZMO_HEALING_WELL:
		return "Well"
	if gizmo == GIZMO_POOL:
		return "Pool"
	if not named.is_empty() or gizmo != GIZMO_POWER_UP:
		return named
	var by_power := _pylon_kind(_power_of(info).get_file().get_basename().to_lower())
	return by_power if not by_power.is_empty() else "Shrine"


## The Power On Operate of an actor's info ("" for none).
func _power_of(info: Dictionary) -> String:
	var handle := int((info.get("sno_tags", {}) as Dictionary).get(TAG_POWER_ON_OPERATE, -1))
	var g: Object = main.call("_native_game")
	if handle <= 0 or g == null:
		return ""
	var name := String(g.call("sno_name", POWER_GROUP, handle))
	return "" if name.is_empty() else "Power\\%s.pow" % name


func _tag(info: Dictionary, tag: int, default: float) -> float:
	var tags: Dictionary = info.get("tags", {})
	return float(tags[tag]) if tags.has(tag) else default


## The buff's seconds: the power's Buff Duration Min + a random part of its Delta.
func _duration(power: String) -> float:
	var g: Object = main.call("_native_game")
	if power.is_empty() or g == null or not g.call("has", power):
		return BUFF_TIME
	var low := BUFF_DURATION_DEFAULT
	if not String(g.call("power_disassemble", power, TAG_BUFF_DURATION_MIN)).is_empty():
		low = float((g.call("power_evaluate", power, TAG_BUFF_DURATION_MIN, {}, "maximum", 0) as Dictionary).get("value", low))
	var delta := 0.0
	if not String(g.call("power_disassemble", power, TAG_BUFF_DURATION_DELTA)).is_empty():
		delta = float((g.call("power_evaluate", power, TAG_BUFF_DURATION_DELTA, {}, "maximum", 0) as Dictionary).get("value", 0.0))
	var out: float = low + randf() * maxf(delta, 0.0)
	return out if out > 0.0 else BUFF_DURATION_DEFAULT


## A power's tag record (any map), {} when none has it.
func _power_tag(power: String, tag: int) -> Dictionary:
	var g: Object = main.call("_native_game")
	if g == null or power.is_empty() or not g.call("has", power):
		return {}
	for records: Variant in ((SkillsLib.info_of(g, power) as Dictionary).get("maps", {}) as Dictionary).values():
		for r: Dictionary in records:
			if int(r["tag"]) == tag:
				return r
	return {}


## A formula tag of a power worked out (0 when the power has none).
func _power_formula(power: String, tag: int) -> float:
	var g: Object = main.call("_native_game")
	if g == null or power.is_empty() or String(g.call("power_disassemble", power, tag)).is_empty():
		return 0.0
	return float((g.call("power_evaluate", power, tag, {}, "maximum", 0) as Dictionary).get("value", 0.0))


## The attributes a shrine power's tags set: {"set": whether any attribute tag is set, "attrs":
## [[attribute, param, value]], "shrine": from the Shrine Buff pair}. The Shrine Buff pair wins, else the
## Generic Buff pairs; an integer attribute's value rounded. "attrs" is empty (the buff not started)
## when a set one is invalid, or when the generic ones hold no float attribute (braki2 237). An
## attribute tag's value is the attribute's key: its id in the low 12 bits, its parameter above (0 or
## 0xfffff: none; ours: the shrine powers' tags hold plain ids).
func _buff_attributes(power: String) -> Dictionary:
	var out: Array = []
	var shrine := _power_tag(power, TAG_SHRINE_BUFF_ATTRIBUTE)
	if not shrine.is_empty() and int(shrine.get("value", NO_ATTRIBUTE)) != NO_ATTRIBUTE:
		var key := _attribute_key(int(shrine["value"]))
		if key.is_empty():
			return {"set": true, "attrs": [], "shrine": true}
		var bonus := _power_formula(power, TAG_SHRINE_BUFF_BONUS)
		var one: float = bonus if _float_attribute(int(key[0])) else roundf(bonus)
		return {"set": true, "attrs": [[key[0], key[1], one]], "shrine": true}
	var any_float := false
	var any_set := false
	for n in GENERIC_BUFFS:
		var rec := _power_tag(power, TAG_GENERIC_BUFF_ATTRIBUTE + 0x10 * n)
		if rec.is_empty() or int(rec.get("value", NO_ATTRIBUTE)) == NO_ATTRIBUTE:
			continue
		any_set = true
		var key := _attribute_key(int(rec["value"]))
		if key.is_empty():
			return {"set": true, "attrs": [], "shrine": false}
		var value := _power_formula(power, TAG_GENERIC_BUFF_FORMULA + 0x10 * n)
		if _float_attribute(int(key[0])):
			any_float = true
		else:
			value = roundf(value)
		out.append([key[0], key[1], value])
	return {"set": any_set, "attrs": out if any_float else [], "shrine": false}


## [id, param] of an attribute key, [] when it names no attribute (id 0, 0xfff or past the count).
static func _attribute_key(value: int) -> Array:
	var id := value & 0xfff
	if id <= 0 or id == 0xfff or id >= ATTRIBUTE_COUNT:
		return []
	var param := (value >> 12) & 0xfffff
	return [id, -1 if param == 0xfffff or param == 0 else param]


## Whether a Switch attribute id is a float one (not in INT_ATTRIBUTE_RANGES).
static func _float_attribute(id: int) -> bool:
	for i in range(0, INT_ATTRIBUTE_RANGES.size(), 2):
		if id >= int(INT_ATTRIBUTE_RANGES[i]) and id <= int(INT_ATTRIBUTE_RANGES[i + 1]):
			return false
	return true


## The stats the running data buffs give (stat -> amount), for main.gd gear_stats.
func stats() -> Dictionary:
	var out := {}
	for b: Dictionary in buffs.values():
		var own: Dictionary = b.get("stats", {})
		for k: String in own:
			out[k] = float(out.get(k, 0.0)) + float(own[k])
	return out


## Another game: every shrine and well fresh.
func new_game() -> void:
	spent.clear()
	wells.clear()


## The hero comes into a world of the same game: shrines and wells go on renewing by their times; those
## of scripts are free again, for scenes that begin anew.
func new_world() -> void:
	for key: String in spent.keys():
		if float(spent[key]["until"]) == INF:
			spent.erase(key)


func clear() -> void:
	for b: Dictionary in buffs.values():
		_free(b["fx"])
	buffs.clear()


## A world built again: its used shrines dark, its empty wells dark.
func restore(pieces: Array) -> void:
	for piece: Variant in pieces:
		if not is_instance_valid(piece) or not (piece as Node3D).has_meta("actor"):
			continue
		var key := String(main.call("_thing_key", piece))
		if spent.has(key):
			spent[key]["piece"] = piece
			(piece as Node3D).set_meta("shrine_used", true)
			_light(piece, false)
			main.call("_change_look", piece, MESSAGE_USED, true)
		elif wells.has(key):
			wells[key]["piece"] = piece
			_light(piece, int(wells[key]["charges"]) > 0)
			if is_inf(float(wells[key]["every"])) and int(wells[key]["charges"]) <= 0:
				(piece as Node3D).set_meta("shrine_used", true)
				main.call("_change_look", piece, MESSAGE_USED, true)


func _heal() -> void:
	main.set("life", main.get("life_max"))
	var gear: Dictionary = main.call("gear_stats")
	main.set("resource", float(main.call("_resource_top")) + float(gear.get("resource_max", 0.0)))


## Whether `piece` is a used shrine or an empty well, where a use does nothing.
func used_up(piece: Node3D) -> bool:
	var key := String(main.call("_thing_key", piece))
	return spent.has(key) or wells.has(key) and int(wells[key]["charges"]) <= 0


## The hero's buffs hear of the use (OnGizmoOperatedEffect).
func _told(piece: Node3D, info: Dictionary) -> void:
	if main.get("power_scripts") != null:
		main.power_scripts.call("hero_event", "OnGizmoOperatedEffect", [piece, float(info.get("gizmo_type", -1))])


## Uses a shrine, pylon or well the hero reached: true when `piece` is one (used or not).
func use(piece: Node3D) -> bool:
	var kind := _kind(piece)
	if kind.is_empty():
		return false
	var name: String = main.call("_creature_name", piece)
	var info := _info(String(piece.get_meta("actor", "")))
	var key := String(main.call("_thing_key", piece))
	if kind == "Pool":
		var pool := _well(key, piece, info)
		if int(pool["charges"]) <= 0:
			return true
		pool["charges"] = int(pool["charges"]) - 1
		main.call("grant_rest_xp")
		_told(piece, info)
		_heal()
		_flare(piece)
		_on_hero(HEAL_ON_HERO, 2.0)
		if int(pool["charges"]) <= 0:
			_light(piece, false)
			piece.set_meta("shrine_used", true)
			main.call("_change_look", piece, MESSAGE_USED)
		var bonus := String(main.call("gizmo_text", POOL_MESSAGE))
		main.call("_status", bonus if not bonus.is_empty() else name)
		return true
	if kind == "Well":
		var well := _well(key, piece, info)
		if int(well["charges"]) <= 0:
			main.call("_status", "%s: %d s" % [name, ceili(float(well["next"]) - _now())])
			return true
		if int(well["charges"]) >= int(well["max"]):
			well["next"] = _now() + float(well["every"])  # the recharge counts from the first use
		well["charges"] = int(well["charges"]) - 1
		_told(piece, info)
		_heal()
		_flare(piece)
		_on_hero(HEAL_ON_HERO, 2.0)
		if int(well["charges"]) <= 0:
			_light(piece, false)
		main.call("_status", "%s (%d/%d)" % [name, int(well["charges"]), int(well["max"])])
		return true
	if spent.has(key):  # Gizmo_State 1: nothing happens
		return true
	var scripting: Object = main.get("scripting")
	var of_script: bool = scripting != null and bool(scripting.call("awaits_use", piece))
	spent[key] = {"until": INF if of_script else _now() + SHRINE_RENEW, "piece": piece}
	piece.set_meta("shrine_used", true)
	_told(piece, info)
	_light(piece, false)  # its light goes out until it renews
	main.call("_change_look", piece, MESSAGE_USED)
	_flare(piece)
	if _tag(info, TAG_HEALS_ON_OPERATE, 0.0) != 0.0:
		_heal()
		_on_hero(HEAL_ON_HERO, 2.0)
	var power := _power_of(info)
	var time := _duration(power)
	var scripts: Node = main.get("power_scripts")
	var data := false
	var gives := {}
	if scripts != null and not power.is_empty() and bool(scripts.call("runs", power)):
		if buffs.has(kind):
			_free(buffs[kind]["fx"])
		var walker: Node3D = main.get("walker")
		scripts.call("cast", power, null, walker.position if walker != null else piece.position)
		data = true
	else:
		var tagged := _buff_attributes(power)
		var attrs: Array = tagged["attrs"]
		data = bool(tagged["set"])
		if data and attrs.is_empty():  # an invalid attribute, or generic ones with no float: no buff
			return true
		if buffs.has(kind):
			_free(buffs[kind]["fx"])
		if bool(tagged["shrine"]) and scripts != null \
				and float(scripts.call("hero_attribute", HAS_INFINITE_SHRINE_BUFFS)) > 0.0:
			time = INFINITE_SHRINE_TIME
		for a: Array in attrs:
			var stat := SetBonusesLib.stat_name({"attribute": int(a[0]), "param": int(a[1])})
			if stat.is_empty():
				stat = String(PowerScriptsLib.EXTRA_STATS.get(int(a[0]), SHRINE_STATS.get(int(a[0]), "")))
			if not stat.is_empty():
				gives[stat] = float(gives.get(stat, 0.0)) + float(a[2])
	buffs[kind] = {"until": _now() + time, "fx": _on_hero(ON_HERO, 0.0), "data": data, "stats": gives}
	var said := _message(info)
	main.call("_status", said if not said.is_empty() else "%s: %d s" % [name, int(time)])
	if main.get("hud") != null:  # its icon at once
		main.get("hud").call("set_buffs", left())
	return true


## A well's charges, read from its actor's tags the first time it is used.
func _well(key: String, piece: Node3D, info: Dictionary) -> Dictionary:
	if not wells.has(key):
		var top := maxi(1, int(_tag(info, TAG_NUM_CHARGES, 1.0)))
		var every: float = _tag(info, TAG_RECHARGE_TIME, 0.0) / TICKS
		if int(info.get("gizmo_type", -1)) == GIZMO_POOL:
			every = INF  # used once (ours: what its 300 ticks of Recharge Time do is not known)
		wells[key] = {"charges": top, "max": top, "every": every if every > 0.0 else WELL_REFILL,
				"next": INF if is_inf(every) else 0.0, "piece": piece}
	wells[key]["piece"] = piece  # (the world built again: another node)
	return wells[key]


## A generated level's shrines (ours: the game's shrine spawning is not read): SHRINES of the global
## shrines and, WELL_CHANCE of the time, a health well, on squares of the walkable ground at least
## SHRINE_AWAY from the hero, picked by the level's own random numbers.
const SHRINES := 2
const WELL_CHANCE := 0.7
const SHRINE_AWAY := 40.0
const PLACED := ["Shrine_Global_Blessed", "Shrine_Global_Enlightened", "Shrine_Global_Fortune",
		"Shrine_Global_Frenzied", "Shrine_Global_Hoarder", "Shrine_Global_Reloaded"]
func place(rng: RandomNumberGenerator, squares: Array) -> int:
	var walker: Node3D = main.get("walker")
	var map: Object = main.get("walk_map")
	if walker == null or map == null or squares.is_empty():
		return 0
	var actors: Array = []
	for i in SHRINES:
		actors.append("Actor\\%s.acr" % PLACED[rng.randi() % PLACED.size()])
	if rng.randf() < WELL_CHANCE:
		actors.append("Actor\\HealthWell_Global.acr")
	var put := 0
	for actor: String in actors:
		for attempt in 30:
			var at: Vector3 = map.call("centre_of", squares[rng.randi() % squares.size()])
			if Vector2(at.x - walker.position.x, at.y - walker.position.y).length() < SHRINE_AWAY:
				continue
			var piece: Node3D = main.call("spawn_monster", actor, at, false)
			if piece != null:
				piece.set_meta("creature", false)  # used, not fought
				var pickable: Array = main.get("world_actors")
				if not pickable.has(piece):
					pickable.append(piece)
				restore([piece])  # one used before the hero left stands where it stood: still dark
				put += 1
			break
	return put


func _flare(piece: Node3D) -> void:
	for file: String in ACTIVATE:
		var n: Node3D = main.call("effect_at", file, piece.position)
		if n != null:
			get_tree().create_timer(3.0).timeout.connect(n.queue_free)
	if main.get("sfx") != null:
		main.sfx.call("play_at", SOUND, piece.global_position)


## The effects on the hero, following it; freed after `life` seconds (0: kept until freed).
func _on_hero(files: Array, life: float) -> Array:
	var out: Array = []
	var walker: Node3D = main.get("walker")
	if walker == null:
		return out
	for file: String in files:
		var n: Node3D = main.call("effect_at", file, walker.position)
		if n == null:
			continue
		n.reparent(walker, true)
		out.append(n)
		if life > 0.0:
			get_tree().create_timer(life).timeout.connect(n.queue_free)
	return out


func _free(nodes: Array) -> void:
	for n: Variant in nodes:
		if is_instance_valid(n):
			(n as Node).queue_free()


const MESSAGE_USED := 22  # main.gd's
func _light(piece: Node3D, on: bool) -> void:
	var was := not bool(piece.get_meta("unlit", false))
	piece.set_meta("unlit", not on)
	if was and not on:
		main.call("_end_actor_effects", piece)  # its own events' groups and ropes
	elif on and not was:
		main.call("_end_actor_effects", piece)  # those of its use
		(main.get("start_waiting") as Array).erase(piece)
		main.call("_start_effects", piece)
	var pointed: Array = piece.get_meta("hilight", [])  # shown under the pointer only
	for n: Node in piece.find_children("*", "Node3D", true, false):
		if n.get_script() != null and n.has_method("emit_from") and not (on and pointed.has(n)):
			(n as Node3D).visible = on


func _process(_delta: float) -> void:
	var now := _now()
	for key: String in spent.keys():
		if now >= float(spent[key]["until"]):
			var piece: Variant = spent[key]["piece"]
			spent.erase(key)
			if is_instance_valid(piece):
				(piece as Node3D).remove_meta("shrine_used")
				_light(piece, true)
	for key: String in wells:  # a charge back each recharge time, until full
		var well: Dictionary = wells[key]
		while int(well["charges"]) < int(well["max"]) and now >= float(well["next"]):
			well["charges"] = int(well["charges"]) + 1
			well["next"] = float(well["next"]) + float(well["every"])
			if int(well["charges"]) == 1 and is_instance_valid(well["piece"]):
				_light(well["piece"], true)
	for kind: String in buffs.keys():
		if now >= float(buffs[kind]["until"]):
			_free(buffs[kind]["fx"])
			buffs.erase(kind)
			main.call("_status", "%s: %s" % [kind, "0 s"])


func has(kind: String) -> bool:
	return buffs.has(kind)


## A buff running by the kind's name only (its power gave no attributes and no script): the older
## effects below (ours).
func _named(kind: String) -> bool:
	return buffs.has(kind) and not bool(buffs[kind].get("data", false))


## Seconds left of each buff, for the bar: {kind: seconds}.
func left() -> Dictionary:
	var out := {}
	for kind: String in buffs:
		out[kind] = maxf(0.0, float(buffs[kind]["until"]) - _now())
	return out


func taken() -> float:
	if _named("Shield"):
		return 0.0
	return BLESSED_TAKEN if _named("Blessed") else 1.0


func xp_bonus() -> float:
	return ENLIGHTENED_XP if _named("Enlightened") else 0.0


func gold_find() -> float:
	return FORTUNE_GOLD if _named("Fortune") else 0.0


func attack_speed() -> float:
	return FRENZIED_SPEED if _named("Frenzied") else 1.0


func free_skills() -> bool:
	return _named("Reloaded") or _named("Channeling")


## A kill while Hoarder lasts: gold spills from it.
func killed(piece: Node3D) -> void:
	if _named("Hoarder"):
		main.call("_drop", main.call("_native_game"), {"gold": randi_range(HOARD_GOLD.x, HOARD_GOLD.y)}, piece.position)
