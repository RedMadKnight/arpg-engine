extends Node
## Shrines and the health well: what a shrine gives is ours, after its name (the game's shrine
## powers are not read). A used shrine's own light goes out until it renews SHRINE_REFILL seconds
## later (ours) and can be used again; the game's activation
## effects (shrine_activate_*_Global) flare on it with its sound (Object_shrine_activate), and the
## hero wears the game's shrine buff effects (actor_shrine_buff_*) while the buff lasts. A health
## well fills the hero's life and fills again WELL_REFILL seconds later.
##
## Buffs (ours, in the spirit of their names), BUFF_TIME seconds each, one of each kind at a time:
## - Blessed: damage taken x BLESSED_TAKEN;
## - Enlightened: experience + ENLIGHTENED_XP;
## - Fortune: gold find + FORTUNE_GOLD;
## - Frenzied: attack speed x FRENZIED_SPEED;
## - Reloaded (and Skill): skills cost nothing;
## - Hoarder: each kill spills gold (HOARD_GOLD).

var main: Node
var buffs := {}    # kind -> {"until": time, "fx": [nodes on the hero]}
var used := {}     # a well or a shrine -> when it can be used again

const BUFF_TIME := 120.0
const BLESSED_TAKEN := 0.75
const ENLIGHTENED_XP := 0.25
const FORTUNE_GOLD := 0.25
const FRENZIED_SPEED := 1.25
const HOARD_GOLD := Vector2i(10, 40)
const WELL_REFILL := 60.0
const SHRINE_REFILL := 180.0
const KINDS := ["Blessed", "Enlightened", "Fortune", "Frenzied", "Hoarder", "Reloaded", "Skill"]
const P := "Particle\\"
const ACTIVATE := [P + "shrine_activate_castBeams1_Global.prt", P + "shrine_activate_crystals_Global.prt",
		P + "shrine_activate_discBeams_Global.prt", P + "shrine_activate_flash_Global.prt"]
const ON_HERO := [P + "actor_shrine_buff_glow.prt", P + "actor_shrine_buff_rays.prt",
		P + "actor_shrine_buff_sparkleDust.prt"]
const SOUND := "Sound\\Object_shrine_activate.snd"
const HEAL_ON_HERO := [P + "actor_shrine_buff_sparkleDust.prt"]


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


## The shrine kind of an actor ("Blessed", ..., "Well"), or "" for none.
static func kind_of(actor: String) -> String:
	var n := actor.get_file().get_basename().to_lower()
	if n.begins_with("healthwell"):
		return "Well"
	if not n.contains("shrine"):
		return ""
	for k: String in KINDS:
		if n.ends_with("_" + k.to_lower()):
			return "Reloaded" if k == "Skill" else k
	return ""


func clear() -> void:
	for b: Dictionary in buffs.values():
		_free(b["fx"])
	buffs.clear()
	used.clear()


## Uses a shrine or well the hero reached: true when `piece` is one (used or not).
func use(piece: Node3D) -> bool:
	var kind := kind_of(String(piece.get_meta("actor", "")))
	if kind.is_empty():
		return false
	var name: String = main.call("_creature_name", piece)
	if kind == "Well":
		if _now() < float(used.get(piece, 0.0)):
			main.call("_status", "%s: %d s" % [name, ceili(float(used[piece]) - _now())])
			return true
		used[piece] = _now() + WELL_REFILL
		main.set("life", main.get("life_max"))
		_flare(piece)
		_on_hero(HEAL_ON_HERO, 2.0)
		main.call("_status", name)
		return true
	if _now() < float(used.get(piece, 0.0)):
		main.call("_status", "%s: %d s" % [name, ceili(float(used[piece]) - _now())])
		return true
	used[piece] = _now() + SHRINE_REFILL
	piece.set_meta("shrine_used", true)
	_light(piece, false)  # its light goes out until it renews
	_flare(piece)
	if buffs.has(kind):
		_free(buffs[kind]["fx"])
	buffs[kind] = {"until": _now() + BUFF_TIME, "fx": _on_hero(ON_HERO, 0.0)}
	main.call("_status", "%s: %d s" % [name, int(BUFF_TIME)])
	if main.get("hud") != null:  # its icon at once
		main.get("hud").call("set_buffs", left())
	return true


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
	for piece: Variant in used.keys():  # a shrine renewed: its light back on
		if not is_instance_valid(piece):
			used.erase(piece)
		elif (piece as Node3D).get_meta("shrine_used", false) and now >= float(used[piece]):
			(piece as Node3D).set_meta("shrine_used", false)
			_light(piece, true)
	for kind: String in buffs.keys():
		if now >= float(buffs[kind]["until"]):
			_free(buffs[kind]["fx"])
			buffs.erase(kind)
			main.call("_status", "%s: %s" % [kind, "0 s"])


func has(kind: String) -> bool:
	return buffs.has(kind)


## Seconds left of each buff, for the bar: {kind: seconds}.
func left() -> Dictionary:
	var out := {}
	for kind: String in buffs:
		out[kind] = maxf(0.0, float(buffs[kind]["until"]) - _now())
	return out


func taken() -> float:
	return BLESSED_TAKEN if has("Blessed") else 1.0


func xp_bonus() -> float:
	return ENLIGHTENED_XP if has("Enlightened") else 0.0


func gold_find() -> float:
	return FORTUNE_GOLD if has("Fortune") else 0.0


func attack_speed() -> float:
	return FRENZIED_SPEED if has("Frenzied") else 1.0


func free_skills() -> bool:
	return has("Reloaded")


## A kill while Hoarder lasts: gold spills from it.
func killed(piece: Node3D) -> void:
	if has("Hoarder"):
		main.call("_drop", main.call("_native_game"), {"gold": randi_range(HOARD_GOLD.x, HOARD_GOLD.y)}, piece.position)
