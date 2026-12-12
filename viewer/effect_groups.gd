extends Node
## The game's effect groups (.efg, D3Game.effect_group_info) played on an actor or at a place, for the
## scripts' ActorPlayEffectGroup and its kin: each item after its delay, by its attach kind, a particle
## system (on the actor's hardpoint, when the actor has a body), a sound, an effect actor, a camera
## shake; lights and explosions are not shown yet. When the group picks (nMaxToPick above 0), that many
## items are drawn by weight; else all are played. A particle system that runs forever stays until the
## script removes the group (ActorRemoveComplexEffect) or its actor goes; one that ends is freed after
## its duration and outro (and LINGER more for its last particles, ours).

const LINGER := 2.0
const ACTOR_LINGER := 5.0     # an effect actor's time (ours, as a power's effect)
const ATTACH_ACTOR := 0
const ATTACH_PARTICLE := 1
const ATTACH_SOUND := 3
const ATTACH_SHAKE := 11

var main: Node
var view: Node                # viewer/script_view.gd, for the shakes
var infos := {}               # file -> effect_group_info
var playing := {}             # handle -> [nodes]
var _next := 1


func setup(owner: Node, script_view: Node) -> void:
	main = owner
	view = script_view


## The group's file for a script's name ("LeahTraining_Fizzle"), "" when there is none.
func file_of(name: String) -> String:
	var g: Object = main.call("_native_game")
	if g == null or name.is_empty():
		return ""
	var file := name if name.ends_with(".efg") else "EffectGroup\\" + name + ".efg"
	return file if bool(g.call("has", file)) else ""


## Plays the group on `piece` (null: at `at`, in the game's space). Its handle, 0 when nothing played.
func play(name: String, piece: Node3D, at: Vector3) -> int:
	var g: Object = main.call("_native_game")
	var file := file_of(name)
	if g == null or file.is_empty() or main.walker == null or not is_instance_valid(main.walker):
		return 0
	if not infos.has(file):
		infos[file] = g.call("effect_group_info", file)
	var info: Dictionary = infos[file]
	var handle := _next
	_next += 1
	playing[handle] = []
	var app := ""
	if piece != null:
		app = String((g.call("actor_info", String(piece.get_meta("actor", ""))) as Dictionary).get("appearance", ""))
	for item: Dictionary in _picked(info):
		var wait := float(item.get("delay", 0.0)) + randf() * float(item.get("delay_delta", 0.0))
		if wait <= 0.0:
			_item(g, handle, item, piece, app, at)
		else:
			get_tree().create_timer(wait).timeout.connect(func() -> void:
				if playing.has(handle) and (piece == null or is_instance_valid(piece)):
					_item(g, handle, item, piece, app, at))
	return handle


func remove(handle: int) -> void:
	for node: Variant in playing.get(handle, []):  # some may be freed already (their time was up)
		if is_instance_valid(node):
			(node as Node).queue_free()
	playing.erase(handle)


## The items played: all, or nMinToPick..nMaxToPick of them drawn by weight.
func _picked(info: Dictionary) -> Array:
	var items: Array = info.get("items", [])
	var most := int(info.get("max_pick", 0))
	if most <= 0 or most >= items.size():
		return items
	var count := randi_range(maxi(int(info.get("min_pick", 0)), 1), most)
	var left := items.duplicate()
	var out := []
	while out.size() < count and not left.is_empty():
		var total := 0.0
		for it: Dictionary in left:
			total += maxf(float(it.get("weight", 0)), 0.0)
		var roll := randf() * total
		var pick := 0
		for i in left.size():
			roll -= maxf(float(left[i].get("weight", 0)), 0.0)
			if roll <= 0.0:
				pick = i
				break
		out.append(left[pick])
		left.remove_at(pick)
	return out


func _item(g: Object, handle: int, item: Dictionary, piece: Node3D, app: String, at: Vector3) -> void:
	var file := String(item.get("file", ""))
	var place: Vector3 = piece.position if piece != null else at
	match int(item.get("attach", -1)):
		ATTACH_PARTICLE:
			if file.is_empty():
				return
			var scale := float(item.get("scale", 1.0))
			var node: Node3D = main.call("_particle_node", g, file, scale if scale > 0.0 else 1.0)
			if node == null:
				return
			if piece != null:
				node.position = main.call("_hardpoint_position", g, app, int(item.get("hardpoint", 0))) if not app.is_empty() else Vector3.ZERO
				piece.add_child(node)
			else:
				node.position = at
				main.walker.get_parent().add_child(node)
			if node.has_method("start"):
				node.call("start")
			playing[handle].append(node)
			var p: Dictionary = (main.get("particle_infos") as Dictionary).get(file, {})
			if not bool(p.get("infinite", false)):
				_free_later(node, float(p.get("duration", 0.0)) + float(p.get("outro", 0.0)) + LINGER)
		ATTACH_SOUND:
			if file.ends_with(".snd") and main.get("sfx") != null:
				main.sfx.call("play_at", file, piece.global_position if piece != null else main.walker.get_parent().to_global(at))
		ATTACH_ACTOR:
			if file.ends_with(".acr"):
				var node: Node3D = main.call("effect_at", file, place)
				if node != null:
					playing[handle].append(node)
					_free_later(node, ACTOR_LINGER)
		ATTACH_SHAKE:
			if view != null:
				view.call("shake")


func _free_later(node: Node, seconds: float) -> void:
	get_tree().create_timer(maxf(seconds, 0.5)).timeout.connect(func() -> void:
		if is_instance_valid(node):
			node.queue_free())
