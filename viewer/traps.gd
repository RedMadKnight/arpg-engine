## The world's traps (ours, after the game's actors; how the game's scripts set them off is not read):
## a chandelier or a brazier that falls, a log stack or a dropping log that rolls, stones, rocks or a
## grate that come down, a punji trap that snaps. Found by their actors (names, gizmo kind) in every
## world, set off once:
##  - those the hero can break (gizmo Destroyable Object 48, Breakable Chest 23: chandeliers, braziers,
##    log stacks) by a blow or a click, as other breakable things;
##  - by a switch (a trap's switch, gizmo 1 with "Switch" in its name: the cathedral's chandelier
##    chains) used by the hero: the nearest trap within SWITCH_REACH;
##  - those that come down by themselves (gizmo 60: stones, rocks, dropping logs, grates, punji
##    traps, censers) when the hero comes within NEAR of them.
## Set off, a trap plays its Death 1 (the fall) and holds its end, its sounds of messages 17, 22 and
## 25 play (the roll, the crash), and after the fall's middle every monster within its reach (its
## size; a log's along its roll) takes TRAP_SHARE of its life (an elite ELITE_SHARE): the hero is not hurt.
extends RefCounted

const WORDS := ["chandelier_trap", "braizer_trap", "leoric_chandelier", "logstack_trap", "dropping_log",
		"falling_stones", "fallingrocks", "falling_rocks", "falling_grate", "fallingcenser", "punji_trap",
		"spike_trap"]
const SPRUNG_KINDS := [23, 48, 60]
const BY_ITSELF := 60       # gizmo of the traps that come down when the hero is near
const NEAR := 10.0          # game units beyond its own size
const SWITCH_REACH := 70.0
const MIN_REACH := 11.0
const ROLL := 28.0          # how far a log rolls (ours)
const TRAP_SHARE := 1.0     # of a monster's life: an ordinary one dies (ours)
const ELITE_SHARE := 0.3
const SOUND_MESSAGES := [17, 22, 25]

var main: Node = null
var traps: Array = []        # [{"piece", "reach", "rolls", "kind", "sprung"}]
var _kinds := {}             # actor -> [is a trap, gizmo, radius] (read once)


func clear() -> void:
	traps.clear()


## A placed actor: listed when it is a trap. True when it is.
func consider(g: Object, piece: Node3D) -> bool:
	var spec := _spec(g, String(piece.get_meta("actor", "")))
	if not bool(spec[0]):
		return false
	var s := piece.basis.x.length()
	var name := String(piece.get_meta("actor", "")).get_file().to_lower()
	traps.append({"piece": piece, "reach": maxf(MIN_REACH, float(spec[2]) * s), "kind": int(spec[1]),
			"rolls": name.contains("log"), "sprung": false})
	return true


func _spec(g: Object, actor: String) -> Array:
	if not _kinds.has(actor):
		var name := actor.get_file().to_lower()
		var info: Dictionary = g.call("actor_info", actor) if g != null and g.call("has", actor) else {}
		var gizmo := int(info.get("gizmo_type", -1))
		var named := WORDS.any(func(w: String) -> bool: return name.contains(w))
		var ext: Vector3 = info.get("box_extent", Vector3.ZERO)
		var r := maxf(float(info.get("cylinder_radius", 0.0)), maxf(ext.x, ext.y))
		_kinds[actor] = [named and gizmo in SPRUNG_KINDS, gizmo, r]
	return _kinds[actor]


func is_trap(piece: Node3D) -> bool:
	return _entry(piece) != {}


func _entry(piece: Node3D) -> Dictionary:
	for t: Dictionary in traps:
		if t["piece"] == piece:
			return t
	return {}


## A switch used: whether it is a trap's switch (its trap then set off).
func switch_used(piece: Node3D) -> bool:
	var name := String(piece.get_meta("actor", "")).get_file().to_lower()
	if not (name.contains("trap") and name.contains("switch")):
		return false
	var best: Dictionary = {}
	var near := SWITCH_REACH
	for t: Dictionary in traps:
		if t["sprung"] or not is_instance_valid(t["piece"]):
			continue
		var d: float = main.call("_flat_distance", (t["piece"] as Node3D).position, piece.position)
		if d < near:
			near = d
			best = t
	if not best.is_empty():
		spring(best["piece"])
	return true


## Each frame of play: the traps that come down by themselves, when the hero is near.
func tick() -> void:
	var hero: Node3D = main.get("walker")
	if hero == null or not is_instance_valid(hero):
		return
	for t: Dictionary in traps:
		if t["sprung"] or int(t["kind"]) != BY_ITSELF or not is_instance_valid(t["piece"]):
			continue
		var p: Node3D = t["piece"]
		if absf(p.position.z - hero.position.z) < 25.0 and \
				float(main.call("_flat_distance", p.position, hero.position)) < float(t["reach"]) + NEAR:
			spring(p)


## Sets a trap off: its fall, its sounds, the monsters in its reach hurt. Once.
func spring(piece: Node3D) -> void:
	var t := _entry(piece)
	if t.is_empty() or t["sprung"] or not is_instance_valid(piece):
		return
	t["sprung"] = true
	piece.set_meta("broken", true)
	piece.set_meta("looted", true)
	var g: Object = main.call("_native_game")
	var length: float = main.call("_act_once", g, piece, main.get("TAG_DEATH"), true, 0.05, false)
	if length <= 0.0:
		length = 0.6
	var info: Dictionary = g.call("actor_info", String(piece.get_meta("actor", "")))
	var sfx: Object = main.get("sfx")
	for e: Dictionary in info.get("events", []):
		var sound := String(e["file"])
		if int(e["message"]) in SOUND_MESSAGES and int(e["attach"]) == 3 and sound.ends_with(".snd") and sfx != null:
			var at := piece.global_position
			var delay := length * 0.5 if int(e["message"]) == 25 else 0.0
			if delay > 0.0:
				main.get_tree().create_timer(delay).timeout.connect(func() -> void: sfx.call("play_at", sound, at))
			else:
				sfx.call("play_at", sound, at)
	main.get_tree().create_timer(maxf(0.25, length * 0.5)).timeout.connect(_lands.bind(t))


func _lands(t: Dictionary) -> void:
	var piece: Node3D = t["piece"]
	if not is_instance_valid(piece):
		return
	var reach: float = t["reach"]
	var along := Vector2(piece.basis.x.x, piece.basis.x.y).normalized()
	var hurt := 0  # how many it reached
	for other: Node3D in (main.get("world_actors") as Array).duplicate():
		if not is_instance_valid(other) or not other.visible or not bool(main.call("_foe", other)):
			continue
		var d := Vector2(other.position.x - piece.position.x, other.position.y - piece.position.y)
		var inside := d.length() <= reach
		if not inside and t["rolls"]:  # a log rolls: a strip along its length's crosswise line, both ways
			var side := Vector2(-along.y, along.x)
			inside = absf(d.dot(along)) <= reach and absf(d.dot(side)) <= ROLL
		if not inside or absf(other.position.z - piece.position.z) > 20.0:
			continue
		var top: float = main.call("_life_top", other)
		var share := ELITE_SHARE if String(main.call("_rank", other)) in ["champion", "rare", "unique", "boss"] else TRAP_SHARE
		main.call("hurt_foe", other, top * share)
		hurt += 1
