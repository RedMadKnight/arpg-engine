extends Node
## Shrines, pylons and health wells, as the game uses them (gizmo types PowerUp 10 and HealingWell 9,
## the actor's Gizmo Type tag 0x10301):
## - a shrine or pylon is used once a game (Gizmo_State 1 for good; its own light goes out): its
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
var spent := {}    # a used shrine or pylon (main.gd _thing_key) -> true, for the rest of the game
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
## Shrine attributes the engine's stat names lack (Switch ids; ours: the closest engine stat):
## Gold_Find_Uncapped, Magic_Find_Uncapped (the Desecrated Fortune shrine's) and
## Experience_Bonus_Percent_Super_Scalar (the Desecrated Enlightened shrine's: its own factor, main.gd
## _kill_xp).
const SHRINE_STATS := {51: "gold_find", 61: "magic_find", 1326: "xp_super"}
const SkillsLib := preload("res://viewer/skills.gd")
const SetBonusesLib := preload("res://viewer/set_bonuses.gd")
const PowerScriptsLib := preload("res://viewer/power_scripts.gd")
const GIZMO_HEALING_WELL := 9
const GIZMO_POWER_UP := 10
const POWER_GROUP := 29
const TICKS := 60.0
const BUFF_TIME := 120.0     # a buff whose power cannot be read (ours)
const BLESSED_TAKEN := 0.75
const ENLIGHTENED_XP := 0.25
const FORTUNE_GOLD := 0.25
const FRENZIED_SPEED := 1.25
const HOARD_GOLD := Vector2i(10, 40)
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


## The kind of `piece`: "Well", a shrine's or pylon's kind, "Shrine" for a power-up gizmo of no known
## kind, or "".
func _kind(piece: Node3D) -> String:
	var actor := String(piece.get_meta("actor", ""))
	var named := kind_of(actor)
	var info := _info(actor)
	var gizmo := int(info.get("gizmo_type", -1))
	if gizmo == GIZMO_HEALING_WELL:
		return "Well"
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


## The attributes a shrine power's tags set: [[attribute, param, value]]; the Shrine Buff pair, else the
## Generic Buff pairs. [] when none is set or a set one is invalid (the whole buff cancelled). An
## attribute tag's value is the attribute's key: its id in the low 12 bits, its parameter above (0 or
## 0xfffff: none; ours: the shrine powers' tags hold plain ids).
func _buff_attributes(power: String) -> Array:
	var out: Array = []
	var shrine := _power_tag(power, TAG_SHRINE_BUFF_ATTRIBUTE)
	if not shrine.is_empty() and int(shrine.get("value", NO_ATTRIBUTE)) != NO_ATTRIBUTE:
		var key := _attribute_key(int(shrine["value"]))
		if key.is_empty():
			return []
		return [[key[0], key[1], _power_formula(power, TAG_SHRINE_BUFF_BONUS)]]
	for n in GENERIC_BUFFS:
		var rec := _power_tag(power, TAG_GENERIC_BUFF_ATTRIBUTE + 0x10 * n)
		if rec.is_empty() or int(rec.get("value", NO_ATTRIBUTE)) == NO_ATTRIBUTE:
			continue
		var key := _attribute_key(int(rec["value"]))
		if key.is_empty():
			return []
		out.append([key[0], key[1], _power_formula(power, TAG_GENERIC_BUFF_FORMULA + 0x10 * n)])
	return out


## [id, param] of an attribute key, [] when it names no attribute (id 0 or 0xfff).
static func _attribute_key(value: int) -> Array:
	var id := value & 0xfff
	if id == 0 or id == 0xfff:
		return []
	var param := (value >> 12) & 0xfffff
	return [id, -1 if param == 0xfffff or param == 0 else param]


## The stats the running data buffs give (stat -> amount), for main.gd gear_stats.
func stats() -> Dictionary:
	var out := {}
	for b: Dictionary in buffs.values():
		var own: Dictionary = b.get("stats", {})
		for k: String in own:
			out[k] = float(out.get(k, 0.0)) + float(own[k])
	return out


## Buffs end and wells refill as in a game; used shrines stay used only for one game.
func new_game() -> void:
	spent.clear()
	wells.clear()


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
			(piece as Node3D).set_meta("shrine_used", true)
			_light(piece, false)
		elif wells.has(key):
			wells[key]["piece"] = piece
			_light(piece, int(wells[key]["charges"]) > 0)


func _heal() -> void:
	main.set("life", main.get("life_max"))
	var gear: Dictionary = main.call("gear_stats")
	main.set("resource", float(main.call("_resource_top")) + float(gear.get("resource_max", 0.0)))


## Uses a shrine, pylon or well the hero reached: true when `piece` is one (used or not).
func use(piece: Node3D) -> bool:
	var kind := _kind(piece)
	if kind.is_empty():
		return false
	var name: String = main.call("_creature_name", piece)
	var info := _info(String(piece.get_meta("actor", "")))
	var key := String(main.call("_thing_key", piece))
	if kind == "Well":
		var well := _well(key, piece, info)
		if int(well["charges"]) <= 0:
			main.call("_status", "%s: %d s" % [name, ceili(float(well["next"]) - _now())])
			return true
		if int(well["charges"]) >= int(well["max"]):
			well["next"] = _now() + float(well["every"])  # the recharge counts from the first use
		well["charges"] = int(well["charges"]) - 1
		_heal()
		_flare(piece)
		_on_hero(HEAL_ON_HERO, 2.0)
		if int(well["charges"]) <= 0:
			_light(piece, false)
		main.call("_status", "%s (%d/%d)" % [name, int(well["charges"]), int(well["max"])])
		return true
	if spent.has(key):  # Gizmo_State 1: nothing happens
		return true
	spent[key] = true
	piece.set_meta("shrine_used", true)
	_light(piece, false)  # its light goes out for the rest of the game
	_flare(piece)
	if _tag(info, TAG_HEALS_ON_OPERATE, 0.0) != 0.0:
		_heal()
		_on_hero(HEAL_ON_HERO, 2.0)
	var power := _power_of(info)
	var time := _duration(power)
	if buffs.has(kind):
		_free(buffs[kind]["fx"])
	var scripts: Node = main.get("power_scripts")
	var data := false
	var gives := {}
	if scripts != null and not power.is_empty() and bool(scripts.call("runs", power)):
		var walker: Node3D = main.get("walker")
		scripts.call("cast", power, null, walker.position if walker != null else piece.position)
		data = true
	else:
		var attrs := _buff_attributes(power)
		data = not attrs.is_empty()
		for a: Array in attrs:
			var stat := SetBonusesLib.stat_name({"attribute": int(a[0]), "param": int(a[1])})
			if stat.is_empty():
				stat = String(PowerScriptsLib.EXTRA_STATS.get(int(a[0]), SHRINE_STATS.get(int(a[0]), "")))
			if not stat.is_empty():
				gives[stat] = float(gives.get(stat, 0.0)) + float(a[2])
	buffs[kind] = {"until": _now() + time, "fx": _on_hero(ON_HERO, 0.0), "data": data, "stats": gives}
	main.call("_status", "%s: %d s" % [name, int(time)])
	if main.get("hud") != null:  # its icon at once
		main.get("hud").call("set_buffs", left())
	return true


## A well's charges, read from its actor's tags the first time it is used.
func _well(key: String, piece: Node3D, info: Dictionary) -> Dictionary:
	if not wells.has(key):
		var top := maxi(1, int(_tag(info, TAG_NUM_CHARGES, 1.0)))
		var every: float = _tag(info, TAG_RECHARGE_TIME, 0.0) / TICKS
		wells[key] = {"charges": top, "max": top, "every": every if every > 0.0 else WELL_REFILL,
				"next": 0.0, "piece": piece}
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


func _light(piece: Node3D, on: bool) -> void:
	for n: Node in piece.find_children("*", "Node3D", true, false):
		if n.get_script() != null and n.has_method("emit_from"):
			(n as Node3D).visible = on


func _process(_delta: float) -> void:
	var now := _now()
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
