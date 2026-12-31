extends Node
## The game's effect groups (.efg, D3Game.effect_group_info) played on an actor or at a place, for the
## scripts' ActorPlayEffectGroup and its kin: each item after its delay, by its attach kind, a particle
## system and a light (on the actor's hardpoint, when the actor has a body), a sound, an effect actor, a
## camera shake, a pad vibration (attachment type 12: main.gd vibrate, braki2 197), another effect
## group (an actor or particle item of group 14, played with this one and
## removed with it, at most NESTING deep) and a rope (group 32, ropes.gd) from the actor to the other one
## a script names (a rope effect group, an actor-to-actor one); an explosion (.xpl: a push for the
## bodies falling about, physics.gd) and a camera shake (.shk, shakes.gd) through main.jolt. When the
## group picks (nMaxToPick above 0), that many
## items are drawn by weight; else all are played. A particle system that runs forever stays until the
## script removes the group (ActorRemoveComplexEffect: it plays its outro) or its actor goes; one that
## ends is told to stop at its duration, plays its outro and goes with its last particles.

const ParticleSystemLib := preload("res://viewer/particle_system.gd")


## An event's chance byte: 0 never; else it happens when a random whole 0..254 is at most it (255 always).
static func chance_passes(byte: int) -> bool:
	return byte > 0 and randi_range(0, 254) <= byte

const ACTOR_LINGER := 5.0     # an effect actor's longest time (ours, as a power's effect; main.gd effect_release)
const ATTACH_ACTOR := 0
const ATTACH_PARTICLE := 1
const ATTACH_LIGHT := 2
const ATTACH_SOUND := 3
const ATTACH_AMBIENT := 5
const ATTACH_EXPLOSION := 6
const ATTACH_SHAKE := 11
const ATTACH_VIBRATION := 12
const GROUP_EFFECT_GROUP := 14
const GROUP_ROPE := 32
const NESTING := 4
const TRIGGER_TRAIL := 4
const TRIGGER_GROUP := 16
const TRIGGER_LOOK := 13
const TRIGGER_LOOK_OFF := 31
const TRIGGER_FLASH := 32
const TRIGGER_SPAWN := 25

var main: Node
var view: Node                # viewer/script_view.gd, for the shakes
var infos := {}               # file -> effect_group_info
var playing := {}             # handle -> [nodes]
var nested := {}              # handle -> [handles of the groups it played]
var _depth := 0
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
## Its ropes go to `other` (an actor's node), at the heights `ends` (on the piece, on the other).
func play(name: String, piece: Node3D, at: Vector3, other: Node3D = null, ends := Vector2(-1, -1)) -> int:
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
	born[handle] = Time.get_ticks_msec()
	_prune()
	if keep_next:
		keep_next = false
		kept[handle] = true
	var app := ""
	if piece != null:
		app = String((g.call("actor_info", String(piece.get_meta("actor", ""))) as Dictionary).get("appearance", ""))
	for item: Dictionary in _picked(info, piece):
		if not chance_passes(int(item.get("chance_byte", 255))):
			continue  # its chance byte: 0 never, else a draw of 0..254 at most it (the description's 9.9)
		var wait := float(item.get("delay", 0.0)) + randf() * float(item.get("delay_delta", 0.0))
		if wait <= 0.0:
			_item(g, handle, item, piece, app, at, other, ends)
		else:
			var then := era
			var who := [piece, other]  # (held in a list: one gone by then is no captured null, which would mean "at the place")
			get_tree().create_timer(wait).timeout.connect(func() -> void:
				if int(item.get("group", -1)) == GROUP_ROPE and typeof(who[1]) != TYPE_NIL and not is_instance_valid(who[1]):
					return  # a rope to one who has gone
				if then == era and playing.has(handle) and (typeof(who[0]) == TYPE_NIL or is_instance_valid(who[0])):
					_item(g, handle, item, who[0], app, at, who[1] if is_instance_valid(who[1]) else null, ends))
	return handle


## A rope (a .rop) from `from` to `to` (nodes or places) at those heights, as a handle to remove.
func play_rope(file: String, from: Variant, from_height: float, to: Variant, to_height: float, longest := 0.0) -> int:
	var ropes: Node = main.get("ropes")
	var node: Node3D = ropes.call("play", file, from, from_height, to, to_height, longest) if ropes != null else null
	if node == null:
		return 0
	var handle := _next
	_next += 1
	playing[handle] = [node]
	born[handle] = Time.get_ticks_msec()
	_prune()
	return handle


## A node put out elsewhere (a rope an actor wears) as a handle to remove.
func hold(node: Node3D) -> int:
	var handle := _next
	_next += 1
	playing[handle] = [node]
	born[handle] = Time.get_ticks_msec()
	return handle


var kept := {}       # the handles somebody takes away (a buff's, and its nested ones'): a rope of theirs without end stays
var keep_next := false
var buff_ends := {}  # a channelled power's buff handle -> how long after its removal it ends
var born := {}       # handle -> when it was played (msec): the ones whose nodes all went are let go
var pruned_at := 0
const PRUNE_EVERY := 2000   # msec between the looks
const PRUNE_AFTER := 15000  # msec a group is kept at least (its delayed items still to come)


## The handles whose nodes are all gone (a hit's, a death's: played and never removed) are let go, so
## the lists do not grow with every blow (braki2 318). A buff's or a nested one's waits for remove().
func _prune() -> void:
	var now := Time.get_ticks_msec()
	if now - pruned_at < PRUNE_EVERY:
		return
	pruned_at = now
	var held := {}
	for h: Variant in buff_on.values():
		held[h] = true
	for h: Variant in nested.keys():
		for sub: Variant in nested[h]:
			held[sub] = true
	for h: Variant in born.keys():
		if now - int(born[h]) < PRUNE_AFTER or held.has(h) or buff_ends.has(h):
			continue
		if (nested.get(h, []) as Array).any(func(sub: Variant) -> bool: return playing.has(sub)):
			continue  # its nested groups still play: a holder of this handle ends them by it
		var alive := false
		for node: Variant in playing.get(h, []):
			if is_instance_valid(node):
				alive = true
				break
		if not alive:
			born.erase(h)
			cut_short.erase(h)
			playing.erase(h)
			nested.erase(h)


## The buff looks on `piece` end (its death: the game's buff visuals go with the buff attributes).
func end_buffs_on(piece: Node3D) -> void:
	var prefix := "%d|" % piece.get_instance_id()
	for key: String in buff_on.keys():
		if key.begins_with(prefix):
			var h: int = buff_on[key]
			buff_on.erase(key)
			buff_until.erase(key)
			remove(h)
	end_burrow_trail(piece)


## What spell_effects.gd puts on one that goes under the ground.
func end_burrow_trail(piece: Node3D) -> void:
	if piece.has_meta("burrow_trail"):
		remove(int(piece.get_meta("burrow_trail")))
		piece.remove_meta("burrow_trail")


## The buff looks of a power on an actor: of its buff `n`, -1 of every one. How many were there; `end` takes
## them away.
func buff_looks(piece: Node3D, power: String, n: int, end := false) -> int:
	var found := 0
	for key: String in buff_on.keys():
		var parts := key.split("|")
		if parts.size() < 3 or parts[0] != str(piece.get_instance_id()) or parts[1].get_file().get_basename().nocasecmp_to(power.get_file().get_basename()) != 0 \
				or n >= 0 and (parts[2].hex_to_int() & 0xff) != (n / 10) * 0x10 + n % 10:
			continue
		var h: int = buff_on[key]
		if not playing.has(h):
			continue
		found += 1
		if end:
			buff_on.erase(key)
			buff_until.erase(key)
			remove(h)
	return found


## What a handle plays cut loose from its actor: systems and ropes go out, an actor stays in the world where it is,
## a sound or a light is only forgotten.
func cut_loose(handle: int) -> void:
	for sub: int in nested.get(handle, []):
		cut_loose(sub)
	nested.erase(handle)
	var world := main.walker.get_parent() as Node3D if main.walker != null and is_instance_valid(main.walker) else null
	for node: Variant in playing.get(handle, []):
		if not is_instance_valid(node):
			continue
		if (node as Node).has_method("stop_and_free"):
			(node as Node).call("stop_and_free")
		elif (node as Node).name.begins_with("Rope_"):
			ParticleSystemLib.let_go(node)
		elif node is Node3D and (node as Node).has_meta("actor") and world != null and (node as Node).is_inside_tree():
			(node as Node3D).reparent(world)
	playing.erase(handle)
	born.erase(handle)
	kept.erase(handle)
	cut_short.erase(handle)


func remove(handle: int) -> void:
	if buff_ends.has(handle):
		var after := float(buff_ends[handle])
		buff_ends.erase(handle)
		get_tree().create_timer(after).timeout.connect(func() -> void: remove(handle))
		return
	for sub: int in nested.get(handle, []):
		remove(sub)
	nested.erase(handle)
	for node: Variant in playing.get(handle, []):  # some may be freed already (their time was up)
		if is_instance_valid(node):
			if (node as Node).has_method("stop_and_free"):
				(node as Node).call("stop_and_free")  # a particle system plays its outro first
			elif (node as Node).name.begins_with("Rope_"):
				ParticleSystemLib.let_go(node)  # the sparks on it fade
			else:
				if (node as Node).has_method("tell_end"):
					(node as Node).call("tell_end")
				(node as Node).queue_free()
	playing.erase(handle)
	born.erase(handle)
	kept.erase(handle)
	cut_short.erase(handle)


## The items played: by topology (nEffectWeightMethod 12, EFFECT_WEIGHT_BY_TOPOLOGY: the item at the
## actor's Topology, actor tag 0x10450, as master_phys_death's ten: a rat's 6 is red_tiny, a ghost's 9
## ghost_death; our reading of the order), else all, or nMinToPick..nMaxToPick of them drawn by weight.
const WEIGHT_BY_TOPOLOGY := 12
const WEIGHT_PICK_ONE := 0
const WEIGHT_PICK_SOME := 1
const WEIGHT_PICK_ALL := 2
const WEIGHT_BY_RESOURCE := 3
const WEIGHT_BY_TEAM := 5
const WEIGHT_BY_RARITY := 7
const WEIGHT_BY_HARDWARE := 8
const WEIGHT_BY_WEAPON := 9
const WEIGHT_BY_LOOK := 10
const WEIGHT_BY_DAMAGE_TYPE := 11
const WEIGHT_BY_GENDER := 13
const WEIGHT_BY_FRIENDLY := 14
const WEIGHT_BY_CLASS := 16
const WEIGHT_BY_GAME_TYPE := 17
const WEIGHT_BY_RUNE := 15  # EFFECT_WEIGHT_BY_RUNE (d3sno f58_enums EffectWeightMethod)
const TAG_TOPOLOGY := 0x10450
# a rank's item (the clean-room description braki2 _opis_effect_scalars C; which number is which rank by the items)
const BY_RANK := {"": 0, "champion": 1, "rare": 2, "minion": 3, "unique": 5, "boss": 6}
const CLASS_ORDER := ["demonhunter", "barbarian", "wizard", "witchdoctor", "monk", "crusader", "necro"]


static func class_order(actor: String) -> int:
	for i in CLASS_ORDER.size():
		if actor.to_lower().contains(CLASS_ORDER[i]):
			return i
	return -1


## Whose class and gender an effect goes by: a class's own body (the hero, a mirror image), else the hero.
func _who(piece: Node3D) -> String:
	var actor := String(piece.get_meta("actor", "")).get_file().get_basename().to_lower() if piece != null else ""
	if class_order(actor) >= 0 and actor.contains("male"):
		return actor
	return String(main.get("player_choice")).get_file().get_basename().to_lower()


## The effect level, or the effect type, of a weapon the hero holds: of its highest affix that names an effect
## (braki2 _opis_left_actors 12). What the hero plays goes by the main hand, what a held weapon plays by that weapon;
## 0 for everyone else.
func _held_effect(piece: Node3D, level: bool) -> int:
	if piece == null:
		return 0
	var worn: Dictionary = main.get("equipped")
	var hand: int = main.SLOT_RIGHT_HAND
	if piece != main.get("walker"):
		var held := (main.get("held_weapons") as Array).filter(func(w: Array) -> bool: return is_same(w[0], piece))
		if held.is_empty():
			return 0
		if held[0][1] and worn.has(main.SLOT_LEFT_HAND):
			hand = main.SLOT_LEFT_HAND
	return int(main.call("_weapon_effect", worn.get(hand, {}), level))


func _picked(info: Dictionary, piece: Node3D = null) -> Array:
	var items: Array = info.get("items", [])
	if int(info.get("weight_method", 0)) == WEIGHT_BY_RUNE and not items.is_empty():
		# by the rune of the group's power the hero has chosen (a power not the hero's has none): the
		# item at a fixed index, 0 with no rune, 1 .. 5 for A .. E (the clean-room description's point 10);
		# a group with fewer items: nothing
		var rune := int((main.get("skill_runes") as Dictionary).get(String(info.get("power", "")), -1))
		return [items[rune + 1]] if rune + 1 >= 0 and rune + 1 < items.size() else []
	if int(info.get("weight_method", 0)) == WEIGHT_BY_TOPOLOGY and not items.is_empty():
		var topology := 0
		var g: Object = main.call("_native_game")
		if piece != null and g != null:
			var actor := String(piece.get_meta("actor", ""))
			if not actor.is_empty() and bool(g.call("has", actor)):
				topology = int(((g.call("actor_info", actor) as Dictionary).get("tags", {}) as Dictionary).get(TAG_TOPOLOGY, 0))
		return [items[clampi(topology, 0, items.size() - 1)]]
	if items.is_empty():
		return []
	# the other weight methods (braki2 _opis_power_visuals 6): one item, never all of them (playing every
	# variant stacked a hardware class's low-end stand-ins, a friendly and a hostile tint, under the effect)
	match int(info.get("weight_method", 0)):
		WEIGHT_PICK_ONE:
			return _by_weight(items, 1)
		WEIGHT_PICK_SOME:
			pass
		WEIGHT_PICK_ALL:
			return items
		WEIGHT_BY_HARDWARE:  # the high class: the last variant
			return [items[items.size() - 1]]
		WEIGHT_BY_TEAM, WEIGHT_BY_FRIENDLY:  # 0 friendly to the player, 1 hostile
			var hostile: bool = piece != null and piece != main.get("walker") and bool(piece.get_meta("creature", false)) \
					and bool(main.call("_foe", piece))
			return [items[clampi(1 if hostile else 0, 0, items.size() - 1)]]
		WEIGHT_BY_GENDER:  # a man's, a woman's: the shouts, a death's scream
			return [items[mini(1 if _who(piece).contains("female") else 0, items.size() - 1)]]
		WEIGHT_BY_CLASS:  # in the order of the files' own groups (SkillSwitch_castLoopSwitch)
			var kind := class_order(_who(piece))
			return [items[kind]] if kind >= 0 and kind < items.size() else []
		WEIGHT_BY_WEAPON, WEIGHT_BY_DAMAGE_TYPE:  # by the held weapon's effect: how strong it is, or of which damage
			return [items[clampi(_held_effect(piece, int(info["weight_method"]) == WEIGHT_BY_WEAPON), 0, items.size() - 1)]]
		WEIGHT_BY_LOOK:  # every item for the look it is in now: how each kind of a monster dies, a champion's glow
			var look: int = main.call("drawn_look", piece) if piece != null else 0
			return items.filter(func(it: Dictionary) -> bool: return look != 0 and int(it.get("when_look", 0)) == look)
		WEIGHT_BY_RARITY:
			var whose := _whose(piece)
			var at := int(BY_RANK.get(String(main.call("_rank", whose)) if whose != null else "", 0))
			return [items[at]] if at < items.size() else []
		WEIGHT_BY_RESOURCE:  # (the damage type an Unholy Shield was hit by most: not kept, so none)
			return []
		WEIGHT_BY_GAME_TYPE:
			return [items[0]]  # (ours: the first variant)
		_:
			return []  # an unknown method plays nothing
	var most := int(info.get("max_pick", 0))
	if most <= 0 or most >= items.size():
		return items
	return _by_weight(items, randi_range(maxi(int(info.get("min_pick", 0)), 1), most))


## Whose effect it is: the actor a piece of an effect goes along with, else itself.
static func _whose(piece: Node3D) -> Node3D:
	var out := piece
	while out != null and out.has_meta("effect_owner"):
		var id := int(out.get_meta("effect_owner"))
		out = instance_from_id(id) as Node3D if is_instance_id_valid(id) else null
	return out


## `count` of `items` drawn by weight, none twice (all weights 0: evenly).
func _by_weight(items: Array, count: int) -> Array:
	var left := items.duplicate()
	var out := []
	while out.size() < count and not left.is_empty():
		var total := 0.0
		for it: Dictionary in left:
			total += maxf(float(it.get("weight", 0)), 0.0)
		var roll := randf() * total
		var pick := randi() % left.size() if total <= 0.0 else 0
		for i in left.size() if total > 0.0 else 0:
			roll -= maxf(float(left[i].get("weight", 0)), 0.0)
			if roll <= 0.0:
				pick = i
				break
		out.append(left[pick])
		left.remove_at(pick)
	return out


## Whether an item's file is still to be read (live_reader.gd): the item is put out once it is, when its
## group still plays and what it is on is still there.
func _put_off(kind: String, g: Object, handle: int, item: Dictionary, piece: Node3D, app: String, at: Vector3,
		other: Node3D, ends: Vector2) -> bool:
	var reader: Object = main.get("live_reader")
	if reader == null:
		return false
	var on := piece.get_instance_id() if piece != null else 0  # (their ids: either may be freed by then)
	var to := other.get_instance_id() if other != null else 0
	return bool(reader.call("postpone", kind, String(item.get("file", "")), func() -> void:
		if playing.has(handle) and (on == 0 or is_instance_id_valid(on)) and (to == 0 or is_instance_id_valid(to)):
			_item(g, handle, item, instance_from_id(on) as Node3D if on != 0 else null, app, at,
					instance_from_id(to) as Node3D if to != 0 else null, ends)))


## Building particle systems and effect actors takes 1 to 5 ms each, and one blow may set off dozens (its own
## look, the deaths it causes with theirs): once BUILD_MOST of a frame went on them, the rest are put out in
## the next frames, in order. In play only (as the background reading: else all at once).
const BUILD_MOST := 2000  # microseconds
var build_frame := -1
var build_spent := 0
var to_build: Array[Callable] = []


func _process(delta: float) -> void:
	_follow()
	_step_bound(delta)
	if not carried.is_empty():
		_carry()
	while not to_build.is_empty():
		if _build_full():
			return
		(to_build.pop_front() as Callable).call()


## The world shown is left: what was still to be built belonged to it.
func forget_waiting() -> void:
	to_build.clear()
	following.clear()
	carried.clear()
	bound.clear()
	era += 1


var era := 0  # the worlds left so far: what was delayed in another does not come


func _build_full() -> bool:
	var frame := Engine.get_process_frames()
	if frame != build_frame:
		build_frame = frame
		build_spent = 0
	return build_spent > BUILD_MOST


func _item(g: Object, handle: int, item: Dictionary, piece: Node3D, app: String, at: Vector3,
		other: Node3D = null, ends := Vector2(-1, -1)) -> void:
	var built := int(item.get("attach", -1)) in [ATTACH_PARTICLE, ATTACH_ACTOR] \
			and not int(item.get("group", -1)) in [GROUP_EFFECT_GROUP, GROUP_ROPE]
	if not built:
		_put_out(g, handle, item, piece, app, at, other, ends)
		return
	if (_build_full() or not to_build.is_empty()) and _in_play():
		var on := piece.get_instance_id() if piece != null else 0
		var to := other.get_instance_id() if other != null else 0
		to_build.append(func() -> void:
			if playing.has(handle) and (on == 0 or is_instance_id_valid(on)) and (to == 0 or is_instance_id_valid(to)):
				_build(g, handle, item, instance_from_id(on) as Node3D if on != 0 else null, app, at,
						instance_from_id(to) as Node3D if to != 0 else null, ends))
		return
	_build(g, handle, item, piece, app, at, other, ends)


func _in_play() -> bool:
	var reader: Object = main.get("live_reader")
	return reader != null and bool(reader.call("open"))


func _build(g: Object, handle: int, item: Dictionary, piece: Node3D, app: String, at: Vector3, other: Node3D,
		ends: Vector2) -> void:
	var t0 := Time.get_ticks_usec()
	_put_out(g, handle, item, piece, app, at, other, ends)
	build_spent += Time.get_ticks_usec() - t0


## One event of a file that is no group's (a rope's own) put out on `piece`, or at `at`: gone with the piece.
func play_item(item: Dictionary, piece: Node3D, at: Vector3) -> int:
	var g: Object = main.call("_native_game")
	if g == null or main.walker == null or not is_instance_valid(main.walker) or not chance_passes(int(item.get("chance_byte", 255))):
		return 0
	var handle := _next
	_next += 1
	playing[handle] = []
	born[handle] = Time.get_ticks_msec()
	var wait := float(item.get("delay", 0.0)) + randf() * float(item.get("delay_delta", 0.0))
	var free := item.duplicate()
	free["hardpoint"] = 0  # (the piece stands where it says)
	if wait <= 0.0:
		_item(g, handle, free, piece, "", at)
	else:
		var on := piece.get_instance_id() if piece != null else 0
		var then := era
		get_tree().create_timer(wait).timeout.connect(func() -> void:
			if then == era and playing.has(handle) and (on == 0 or is_instance_id_valid(on)):
				_item(g, handle, free, instance_from_id(on) as Node3D if on != 0 else null, "", at))
	return handle


## What a message puts on an actor (its triggered events), at its own hardpoint; the handle to take it away by.
func play_event(item: Dictionary, piece: Node3D) -> int:
	var g: Object = main.call("_native_game")
	if g == null or main.walker == null or not is_instance_valid(main.walker) or not piece.is_inside_tree():
		return 0
	var handle := _next
	_next += 1
	playing[handle] = []
	born[handle] = Time.get_ticks_msec()
	_prune()
	var wait := float(item.get("delay", 0.0)) + randf() * float(item.get("delay_delta", 0.0))
	if wait <= 0.0:
		_event_now(g, handle, item, piece)
	else:
		var on := piece.get_instance_id()
		var then := era
		get_tree().create_timer(wait).timeout.connect(func() -> void:
			if then == era and playing.has(handle) and is_instance_id_valid(on) and (instance_from_id(on) as Node3D).is_inside_tree():
				_event_now(g, handle, item, instance_from_id(on) as Node3D))
	return handle


func _event_now(g: Object, handle: int, item: Dictionary, piece: Node3D) -> void:
	var app := String(piece.get_meta("app", ""))
	if app.is_empty():
		app = String((g.call("actor_info", String(piece.get_meta("actor", ""))) as Dictionary).get("appearance", ""))
	if int(item.get("trigger", 0)) != TRIGGER_SPAWN or not int(item.get("attach", -1)) in [ATTACH_PARTICLE, ATTACH_LIGHT]:
		_item(g, handle, item, piece, app, piece.position)
		return
	# spawned: left in the world where its hardpoint is now
	var hash := int(item.get("hardpoint", 0))
	if main.call("_hardpoint_local", g, app, hash) == null:
		return
	var free := item.duplicate()
	free["spot"] = (main.walker.get_parent() as Node3D).global_transform.affine_inverse() * (main.call("_hardpoint_now", g, piece, app, hash) as Transform3D)
	_item(g, handle, free, null, "", (free["spot"] as Transform3D).origin)


## An event of a particle file (particle_events.gd) of `system`: `at` where it comes (global), `along` gives that
## each frame for one that is added, `speed`: the message scalar of a system it makes that says none of its own.
## (An actor and the changes of an owner's look are left out: three files in all.)
func play_of_particle(system: Node3D, item: Dictionary, at: Transform3D, along: Callable, speed: float) -> void:
	var g: Object = main.call("_native_game")
	var trigger := int(item.get("trigger", 0))
	if g == null or main.walker == null or not is_instance_valid(main.walker) or not trigger in [0, TRIGGER_GROUP, TRIGGER_SPAWN] \
			or not chance_passes(int(item.get("chance_byte", 255))) or speed < float(item.get("min_speed", 0.0)):
		return
	var again := float(item.get("repeat", 0.0)) + randf() * float(item.get("repeat_delta", 0.0))
	if again > 0.0 and along.is_valid():  # as long as the system lives, or the particle it is for
		var whose := [system]
		var when := era
		get_tree().create_timer(maxf(again, ParticleSystemLib.EventsLib.LEAST_REPEAT)).timeout.connect(func() -> void:
			if when != era or not is_instance_valid(whose[0]) or not along.is_valid():
				return
			var now: Variant = along.call()
			if now != null:
				play_of_particle(whose[0], item, now, along, speed))
	var wait := float(item.get("delay", 0.0)) + randf() * float(item.get("delay_delta", 0.0))
	if wait > 0.0:  # gone with its system, or with the particle it was for
		var who := [system]
		var then := era
		get_tree().create_timer(wait).timeout.connect(func() -> void:
			if then != era or not is_instance_valid(who[0]):
				return
			var now: Variant = along.call() if along.is_valid() else null
			if now != null:
				_of_particle(g, who[0], item, now, along, speed))
		return
	_of_particle(g, system, item, at, along, speed)


const MOST_OF_PARTICLES := 80  # systems put out by others' particles that live at once (ours)
var of_particles: Array = []   # their ids


func _of_particle(g: Object, system: Node3D, item: Dictionary, at: Transform3D, along: Callable, speed: float) -> void:
	var file := String(item.get("file", ""))
	var attach := int(item.get("attach", -1))
	var place: Vector3 = (main.walker.get_parent() as Node3D).to_local(at.origin)
	if int(item.get("group", -1)) == GROUP_EFFECT_GROUP:
		if file.ends_with(".efg") and _depth < NESTING and bool(g.call("has", file)):  # its items as if they were the file's own
			if not infos.has(file):
				infos[file] = g.call("effect_group_info", file)
			_depth += 1
			for sub: Dictionary in _picked(infos[file]):
				play_of_particle(system, sub, at, along, speed)
			_depth -= 1
		return
	if int(item.get("group", -1)) == GROUP_ROPE or attach == ATTACH_ACTOR or (attach != ATTACH_AMBIENT and main.menus.call("is_loading")):
		return  # (as a world is made ready nothing in it is heard or sent flying)
	if attach == ATTACH_PARTICLE:
		if file.is_empty():
			return
		var who := [system]
		var then := era
		var again := func() -> void:  # (what it goes along with may be gone by then)
			if then != era or not is_instance_valid(who[0]):
				return
			var now: Variant = along.call() if along.is_valid() else at
			if now != null:
				_of_particle(g, who[0], item, now, along, speed)
		var reader: Object = main.get("live_reader")
		if reader != null and bool(reader.call("postpone", "particle", file, again)):
			return  # put out once it is read
		of_particles = of_particles.filter(func(id: int) -> bool: return is_instance_id_valid(id))
		if of_particles.size() >= MOST_OF_PARTICLES:
			return
		if _build_full() and _in_play():
			if to_build.size() < MOST_OF_PARTICLES:
				to_build.append(again)
			return
		var t0 := Time.get_ticks_usec()
		var node: Node3D = main.call("_particle_node", g, file, 1.0)
		if node == null:
			return
		of_particles.append(node.get_instance_id())
		node.position = place
		main.walker.get_parent().add_child(node)
		if node.get("events") != null:
			node.events.deep = int(system.events.deep) + 1
		var added := int(item.get("trigger", 0)) != TRIGGER_SPAWN and along.is_valid()
		node.global_transform = Transform3D(at.basis.scaled(node.global_basis.get_scale()), at.origin)
		if added and node.get_script() != ParticleSystemLib:
			carried.append([node, along])
		if node.get_script() == ParticleSystemLib:
			if added:
				node.follow = along
				node.leaves = true
			ParticleSystemLib.strength(node, float(item.get("particle_scalar", speed)))
			node.start()
		var p: Dictionary = (main.get("particle_infos") as Dictionary).get(file, {})
		if not bool(p.get("infinite", false)):
			_stop_later(node, float(p.get("duration", 0.0)), float(p.get("outro", 0.0)))
		elif not added:
			_stop_later(node, ACTOR_LINGER, float(p.get("outro", 0.0)))  # nothing takes it away: not for ever (ours)
		build_spent += Time.get_ticks_usec() - t0
		return
	if attach == ATTACH_LIGHT:
		var light: Light3D = main.call("game_light", g, file) if file.ends_with(".lit") else null
		of_particles = of_particles.filter(func(id: int) -> bool: return is_instance_id_valid(id))
		if light == null or of_particles.size() >= MOST_OF_PARTICLES:
			if light != null:
				light.free()
			return
		of_particles.append(light.get_instance_id())
		light.position = place
		main.walker.get_parent().add_child(light)
		var l: Dictionary = (main.get("light_infos") as Dictionary).get(file, {})
		var goes := int(item.get("trigger", 0)) != TRIGGER_SPAWN and along.is_valid()
		if goes:
			carried.append([light, along])
		if not (int(l.get("flags", 0)) & 1):
			_free_later(light, float(l.get("duration", 0)) / 60.0 + 0.1)
		elif not goes:
			_free_later(light, ACTOR_LINGER)  # nothing takes it away: not for ever (ours)
		return
	var handle := _next
	_next += 1
	playing[handle] = []
	born[handle] = Time.get_ticks_msec()
	_prune()
	var own := item.duplicate()
	own["hardpoint"] = 0  # (not used here)
	_put_out(g, handle, own, system if (attach == ATTACH_AMBIENT or attach == ATTACH_SOUND and file.ends_with(".snd") and bool(main.sfx.call("loops", file))) \
			and int(item.get("trigger", 0)) != TRIGGER_SPAWN else null, "", place)


## An effect actor of an item: one added goes with its owner, on the hardpoint named, turned as it is; one spawned
## (trigger 25) stands where that was. Its size is the event's times its owner's (the clean-room description
## braki2 _opis_effect_scalars, B2 and B3), or its own when the event says to leave the owner's out.
func _actor(g: Object, file: String, item: Dictionary, piece: Node3D, app: String, place: Vector3) -> Node3D:
	var size := maxf(float(item.get("scale", 1.0)), 0.01)
	if piece == null or not piece.is_inside_tree():
		return main.call("effect_at", file, place, 0.0, 1.0, false, true, null, size)
	var spot: Variant = main.call("_hardpoint_local", g, app, int(item.get("hardpoint", 0)))
	if spot == null:
		return null  # as a particle: none on a hardpoint its appearance lacks
	var world: Node3D = main.walker.get_parent()
	var hash := int(item.get("hardpoint", 0))
	var spawned := int(item.get("trigger", 0)) == TRIGGER_SPAWN
	var by := 1.0 if spawned else _attachment_scale(piece, hash)  # (only what is attached)
	var own := 1.0 if bool(item.get("ignore_owner_scale", false)) else _scale_in(world, piece) * by
	var at := world.global_transform.affine_inverse() * (main.call("_hardpoint_now", g, piece, app, hash) as Transform3D)
	var node: Node3D = main.call("effect_at", file, at.origin, 0.0, 1.0, false, not item.has("stays"), null if spawned else piece,
			size * own, at.basis.orthonormalized())
	if node != null and not spawned:  # it stands in the world, not in its owner: no part of its body to light or break
		following.append([node, main.call("_hardpoint_follower", g, piece, app, hash), piece, size * (1.0 if bool(item.get("ignore_owner_scale", false)) else by),
				bool(item.get("ignore_owner_scale", false))])
	elif node != null:
		main.call("loose_pieces", node, file)
	return node


## The Attachment Scale Factor (actor tag 0x1000A) of whom an effect's actor is put on: not at the shoulders'
## and the helm's hardpoints (_opis_buff_attach C2).
const UNSCALED_HARDPOINTS := [0x4309CE7C, 0x68EB36EF, 0x51DC501D]
func _attachment_scale(piece: Node3D, hardpoint: int) -> float:
	if (hardpoint & 0xFFFFFFFF) in UNSCALED_HARDPOINTS:
		return 1.0
	var by := float(main.call("own_tag", piece, main.TAG_ATTACHMENT_SCALE))
	return by if by > 0.0 else 1.0


static func _scale_in(world: Node3D, piece: Node3D) -> float:
	return piece.global_basis.get_scale().x / maxf(world.global_basis.get_scale().x, 0.0001)


var carried := []    # [[a light or a system of actors put out by a particle file, where it is each frame]]


## Those that go along with a system or a particle: gone with it.
func _carry() -> void:
	carried = carried.filter(func(c: Array) -> bool:
		if not is_instance_valid(c[0]) or (c[0] as Node).is_queued_for_deletion():
			return false
		var at: Variant = (c[1] as Callable).call() if (c[1] as Callable).is_valid() else null
		var node: Node3D = c[0]
		if at == null:
			if node.has_method("tell_end"):
				node.call("tell_end")
			node.queue_free()
			return false
		node.global_transform = Transform3D((at as Transform3D).basis.scaled(node.global_basis.get_scale()), (at as Transform3D).origin)
		return true)


var following := []  # [[effect actor, where its hardpoint is, its owner, its size, whether its own alone]]


## The effect actors that go along with their owner. Its owner gone, one ends (its particles play their outro);
## the owner dead, it burns out where it is; the owner hidden, it is too.
func _follow() -> void:
	if following.is_empty() or main.walker == null or not is_instance_valid(main.walker):
		following.clear()
		return
	var world := main.walker.get_parent() as Node3D
	var back := world.global_transform.affine_inverse()
	var kept := []
	for f: Array in following:
		if not is_instance_valid(f[0]) or (f[0] as Node).is_queued_for_deletion():
			continue
		var node: Node3D = f[0]
		if not is_instance_valid(f[2]) or not (f[2] as Node3D).is_inside_tree():
			ParticleSystemLib.let_go(node)
			continue
		var piece: Node3D = f[2]
		kept.append(f)
		var now: Variant = (f[1] as Callable).call()
		node.visible = now != null or piece.has_meta("dead")
		if now == null:
			continue
		var at := back * (now as Transform3D)
		var size := float(f[3]) * (1.0 if f[4] else _scale_in(world, piece))
		node.transform = Transform3D(at.basis.orthonormalized().scaled(Vector3.ONE * size), at.origin)
	following = kept


## What an item does to the actor itself: true when it is such a one (or can do nothing here).
func _on_actor(g: Object, item: Dictionary, piece: Node3D, app: String) -> bool:
	var h1 := int(item.get("hardpoint", 0))
	var h2 := int(item.get("hardpoint2", 0))
	match int(item.get("trigger", 0)):
		TRIGGER_FLASH:
			if piece != null and item.has("flash"):
				main.call("_hit_flash", piece, item["flash"])
		10, 14, 39:  # its alpha, its shadow, a fade (main.gd LOOK_EVENTS)
			if piece != null:
				main.call("look_event", piece, item)
		TRIGGER_LOOK:  # (not a hero's body, dressed by what is worn: ours)
			if piece != null and piece != main.walker and item.has("look"):
				if not piece.has_meta("look_before"):
					piece.set_meta("look_before", main.call("drawn_look", piece))
				main.call("_set_look", piece, int(item["look"]))
		TRIGGER_LOOK_OFF:  # as it was before
			if piece != null and piece.has_meta("look_before"):
				main.call("_set_look", piece, int(piece.get_meta("look_before")))
				piece.remove_meta("look_before")
		TRIGGER_TRAIL:
			var file := String(item.get("file", ""))
			if piece != null and file.ends_with(".trl") and h1 != 0 and h2 != 0 and bool(g.call("has", app)):
				main.call("lay_trail", file, piece, main.call("hardpoints_of", g, app), h1, h2)
		_:
			return false
	return true


func _put_out(g: Object, handle: int, item: Dictionary, piece: Node3D, app: String, at: Vector3,
		other: Node3D = null, ends := Vector2(-1, -1)) -> void:
	var before := (playing.get(handle, []) as Array).size()
	_make(g, handle, item, piece, app, at, other, ends)
	var after: Array = playing.get(handle, [])
	for i in range(before, after.size()):
		_bind(item, piece, after[i])


# What ends with its owner's animation or life (an event's trigger flags; the clean-room description braki2
# _opis_effect_scalars, B7): of each pair the first cuts it off, the other lets a system play its outro.
const ENDS_WITH_ANIMATION := 1 << 0 | 1 << 2
const ENDS_WITH_LIFE := 1 << 1 | 1 << 3
const ENDS_WITH_DEATH := 1 << 7 | 1 << 8  # its owner lives again
const CUTS_OFF := 1 << 0 | 1 << 1 | 1 << 7
const BOUND_EVERY := 0.05
const BOUND_AFTER := 0.1  # s within which the animation it comes with may start just after it, out of a looping one (ours)
var bound: Array = []     # [[what, its owner, flags, since, a voice's start, the animation, where in it, whether dead, whether new]]
var bound_wait := 0.0
var cut_short := {}  # the handles something of which ended so: a refreshed buff's plays again
var hums: Array = []  # [a looping sound on an actor, its handle, since when (msec)] of handles nobody takes away

func _bind(item: Dictionary, piece: Node3D, what: Variant) -> void:
	if bool(item.get("ignore_owner_alpha", false)) and what is Node3D and is_instance_valid(what):
		what.set_meta("own_alpha", true)
	elif piece != null and is_instance_valid(piece) and what is Node3D and is_instance_valid(what) and piece.is_ancestor_of(what) \
			and float(main.call("event_alpha", piece)) < 1.0:
		main.call("_draw_alpha", piece)  # put on one half gone: as much of it
	var flags := int(item.get("trigger_flags", 0)) & (ENDS_WITH_ANIMATION | ENDS_WITH_LIFE | ENDS_WITH_DEATH)
	if flags == 0 or piece == null or not is_instance_valid(what) or int(item.get("trigger", 0)) == TRIGGER_SPAWN:
		return
	var player := _player_of(piece)
	bound.append([what, piece, flags, Time.get_ticks_msec(), int(what.get_meta("started", 0)), _animation_of(player),
			player.current_animation_position if player != null and player.is_playing() else 0.0, _is_dead(piece), true])


func _player_of(piece: Node3D) -> AnimationPlayer:
	var player: Variant = main.walker_player if piece == main.walker else piece.get_node_or_null("Idle")
	return player as AnimationPlayer if is_instance_valid(player) else null


## The animation it is in: one played to its end and held is still that one.
static func _animation_of(player: AnimationPlayer) -> String:
	return String(player.assigned_animation) if player != null else ""


func _is_dead(piece: Node3D) -> bool:
	return piece.get_meta("dead", false) or piece == main.walker and bool(main.get("hero_dead"))


func _step_bound(delta: float) -> void:
	bound_wait -= delta
	if bound_wait > 0.0 or bound.is_empty() and hums.is_empty():
		return
	bound_wait = BOUND_EVERY
	var now := Time.get_ticks_msec()
	hums = hums.filter(func(m: Array) -> bool:
		if not is_instance_valid(m[0]) or (m[0] as Node).is_queued_for_deletion():
			return false
		if now - int(m[2]) < ACTOR_LINGER * 1000.0 or (playing.get(m[1], []) as Array).any(func(n: Variant) -> bool:
				return is_instance_valid(n) and not (n as Node).is_queued_for_deletion() and not hums.any(func(o: Array) -> bool: return is_same(o[0], n))):
			return true
		(m[0] as Node).queue_free()
		return false)
	var left := []
	for b: Array in bound:
		if not is_instance_valid(b[0]) or not is_instance_valid(b[1]) or (b[0] as Node).is_queued_for_deletion() \
				or b[0] is AudioStreamPlayer3D and int(b[0].get_meta("started", 0)) != b[4]:
			continue
		var owner_of: Node3D = b[1]
		var dead := _is_dead(owner_of)
		var player := _player_of(owner_of)
		var playing_now := _animation_of(player)
		var at := player.current_animation_position if player != null and player.is_playing() else float(b[6])
		if b[8] and (playing_now != b[5] or now - int(b[3]) >= BOUND_AFTER * 1000.0):
			b[8] = false
			if playing_now != b[5] and _loops(player, b[5]):  # it came just before its own animation
				b[5] = playing_now
				b[6] = at
		var gone := 0
		if int(b[2]) & ENDS_WITH_ANIMATION and (playing_now != b[5] or at < float(b[6]) and not _loops(player, playing_now)):
			gone |= int(b[2]) & ENDS_WITH_ANIMATION
		b[6] = at
		if dead and not b[7]:
			gone |= int(b[2]) & ENDS_WITH_LIFE
		elif b[7] and not dead:
			gone |= int(b[2]) & ENDS_WITH_DEATH
		if gone == 0:
			left.append(b)
		else:
			_end(b[0], gone & CUTS_OFF != 0, int(b[4]))
			for h: Variant in playing:
				if (playing[h] as Array).any(func(n: Variant) -> bool: return is_same(n, b[0])):
					cut_short[h] = true
	bound = left


static func _loops(player: AnimationPlayer, name: String) -> bool:
	return name.is_empty() or player == null or not player.has_animation(name) \
			or player.get_animation(name).loop_mode != Animation.LOOP_NONE


## Ends something of an effect: cut off, or as it goes out by itself.
func _end(node: Node, cut: bool, started := 0) -> void:
	if node is AudioStreamPlayer3D:
		main.sfx.call("hush", node, started)
	elif node.has_method("stop_and_free") and not cut:
		if bool((node.get("info") as Dictionary).get("infinite", false)):  # (one with an end plays on to it)
			node.call("stop_and_free")
	elif node.has_method("let_out") and not cut:  # a system whose particles are actors
		var left := float(node.call("let_out"))
		if left >= 0.0:
			_free_later(node, left)
	else:
		if node.has_method("tell_end"):
			node.call("tell_end")
		ParticleSystemLib.let_go(node)  # the systems on it play their outro


func _make(g: Object, handle: int, item: Dictionary, piece: Node3D, app: String, at: Vector3,
		other: Node3D = null, ends := Vector2(-1, -1)) -> void:
	if _on_actor(g, item, piece, app):
		return
	var file := String(item.get("file", ""))
	var place := at
	if piece != null:  # (it may stand in another node: a proxy's look, a particle that is an actor)
		var world := main.walker.get_parent() as Node3D if main.walker != null and is_instance_valid(main.walker) else null
		place = world.to_local(piece.global_position) if world != null and piece.is_inside_tree() else piece.position
	var group := int(item.get("group", -1))
	if group == GROUP_EFFECT_GROUP and file.ends_with(".efg"):
		if _depth < NESTING:
			_depth += 1
			keep_next = kept.has(handle)
			var sub := play(file, piece, at, other, ends)
			keep_next = false
			_depth -= 1
			if sub != 0:
				if not nested.has(handle):
					nested[handle] = []
				nested[handle].append(sub)
		return
	if group == GROUP_ROPE:
		var ropes: Node = main.get("ropes")
		if file.ends_with(".rop") and ropes != null and other != null and is_instance_valid(other):
			var from: Variant = piece if piece != null else at
			var node: Node3D = ropes.call("play", file, from, ends.x if ends.x >= 0.0 else ropes.get("DEFAULT_HEIGHT"),
					other, ends.y if ends.y >= 0.0 else ropes.get("DEFAULT_HEIGHT"))
			if node != null:
				playing[handle].append(node)
		elif file.ends_with(".rop") and ropes != null and piece != null and other == null \
				and int(item.get("hardpoint", 0)) != 0 and int(item.get("hardpoint2", 0)) != 0:
			var worn: Node3D = ropes.call("play_on", file, piece, app, int(item["hardpoint"]), int(item["hardpoint2"]), kept.has(handle))
			if worn != null:  # between two places on the actor itself
				playing[handle].append(worn)
		return
	match int(item.get("attach", -1)):
		ATTACH_PARTICLE:
			if file.is_empty() or _put_off("particle", g, handle, item, piece, app, at, other, ends):
				return
			# a hardpoint its appearance lacks: no attachment (point 9.3)
			if piece != null and main.call("_hardpoint_local", g, app, int(item.get("hardpoint", 0))) == null:
				return
			# the item's scale is not the system's (the clean-room description's point 9.4)
			var node: Node3D = main.call("_particle_node", g, file, 1.0)
			if node == null:
				return
			if piece != null:
				main.call("_mount_on_hardpoint", g, piece, app, int(item.get("hardpoint", 0)), node)
			else:
				if main.walker == null or not is_instance_valid(main.walker):
					node.queue_free()  # the world is being changed: nowhere to put it
					return
				node.position = at
				if item.has("spot"):
					node.transform = item["spot"]
				main.walker.get_parent().add_child(node)
			ParticleSystemLib.strength(node, float(item.get("particle_scalar", 1.0)))
			if node.has_method("start"):
				node.call("start")
			playing[handle].append(node)
			var p: Dictionary = (main.get("particle_infos") as Dictionary).get(file, {})
			if not bool(p.get("infinite", false)):
				_stop_later(node, float(p.get("duration", 0.0)), float(p.get("outro", 0.0)))
			elif item.has("spot"):
				_stop_later(node, ACTOR_LINGER, float(p.get("outro", 0.0)))  # nothing takes it away: not for ever (ours)
		ATTACH_LIGHT:
			if not file.ends_with(".lit"):
				return
			var light: Light3D = main.call("game_light", g, file)
			if light == null:
				return
			if piece != null:
				var spot: Variant = main.call("_hardpoint_local", g, app, int(item.get("hardpoint", 0)))
				if spot == null:
					light.queue_free()  # as a particle: none on a hardpoint its appearance lacks
					return
				light.position = (spot as Transform3D).origin
				piece.add_child(light)
			else:
				light.position = at
				main.walker.get_parent().add_child(light)
			playing[handle].append(light)
			var l: Dictionary = (main.get("light_infos") as Dictionary).get(file, {})
			if not (int(l.get("flags", 0)) & 1):  # bit 0: it lasts until removed
				_free_later(light, float(l.get("duration", 0)) / 60.0 + 0.1)
			elif item.has("spot"):
				_free_later(light, ACTOR_LINGER)
		ATTACH_SOUND:
			if file.ends_with(".snd") and main.get("sfx") != null:
				if main.get("emitters") != null and bool(main.sfx.call("loops", file)):  # on until it is taken away
					var where: Variant = main.call("_hardpoint_local", g, app, int(item.get("hardpoint", 0))) if piece != null else Transform3D(Basis.IDENTITY, at)
					var hum: Node3D = main.emitters.call("add_sound", file, piece if piece != null else main.walker.get_parent(),
							where) if where != null else null
					if hum != null:
						playing[handle].append(hum)
						if piece == null:
							_free_later(hum, ACTOR_LINGER)  # as an ambient sound's
						elif not kept.has(handle):  # till the rest of its group is over (ours)
							hums.append([hum, handle, Time.get_ticks_msec()])
					return
				main.sfx.call("play_at", file, piece.global_position if piece != null else main.walker.get_parent().to_global(at),
						0.0, 1.0, piece)
				_bind(item, piece, main.sfx.get("last_voice"))
		ATTACH_AMBIENT:
			if file.ends_with(".ams") and main.get("emitters") != null and main.walker != null and is_instance_valid(main.walker):
				var spot: Variant = main.call("_hardpoint_local", g, app, int(item.get("hardpoint", 0))) if piece != null else Transform3D(Basis.IDENTITY, at)
				if spot == null:
					return
				var node: Node3D = main.emitters.call("add_once" if piece != null else "add", file, piece if piece != null else main.walker.get_parent(), spot)
				if node != null:
					playing[handle].append(node)
					if piece == null:
						_free_later(node, ACTOR_LINGER)  # at a place nothing takes away: not for ever (ours)
		ATTACH_ACTOR:
			if file.ends_with(".acr"):
				if _put_off("actor", g, handle, item, piece, app, at, other, ends):
					return
				if item.has("stays") and piece != null and _animation_of(_player_of(piece)) != String(item["stays"]):
					return  # its owner has gone on to another animation meanwhile
				var deep: int = main.effect_depth  # (put off, it is still as deep as the look it is on)
				main.effect_depth = maxi(deep, int(piece.get_meta("effect_deep", 0)) if piece != null else 0)
				var node: Node3D = _actor(g, file, item, piece, app, place)
				main.effect_depth = deep
				if node != null:
					playing[handle].append(node)
					var life := float(item.get("actor_life", 0.0))  # (a spawned one's own; ours: its animation's length, at most that)
					if not item.has("stays"):  # (else: till its owner's animation ends, _bind)
						main.call("effect_release", node, life if life > 0.0 and int(item.get("trigger", 0)) == TRIGGER_SPAWN else ACTOR_LINGER)
		ATTACH_VIBRATION:  # a Vibration SNO (group 68) for the pad
			main.call("vibrate", int(item.get("handle", 0)), place, piece)
		ATTACH_SHAKE, ATTACH_EXPLOSION:
			if file.ends_with(".shk") or file.ends_with(".xpl"):
				main.call("jolt", file, piece, at)
			elif int(item["attach"]) == ATTACH_SHAKE and view != null:
				view.call("shake")


# --- powers the scripts cast (ActorTriggerPowerAt*, QActorPower) ---
# What is shown, from the power's tags (d3sno cov_tags names): the caster plays its Animation Tag
# (0x40200); its casting and generic effect groups play on the caster, its Contact Frame effect group
# and Target Impact effect group on the target CONTACT_TIME later, its buffs' effect groups (Buff 0..31)
# on the target for their buff's time (buff_seconds); its Projectile Actor flies from the caster to the target at
# PROJECTILE_SPEED, and its Explosion and Ground Impact actors show where it lands (or at the contact
# time when it has none). What the power does (damage, buffs' numbers) is not done: its formulas are
# not read. The female casting groups are played when the male ones are missing. CONTACT_TIME is ours.
const TAG_ANIMATION := 0x40200
const CASTING := [0x40204, 0x40801]          # Casting Effect Group - Male, Male 2
const CASTING_FEMALE := [0x40851, 0x40854]
const CONTACT := [0x40800, 0x40802]          # Contact Frame Effect Group - Male, Male 2
const CONTACT_FEMALE := [0x40853, 0x40855]
const COMBO_CASTING := [0x40860, 0x40880]    # Combo 0 Casting Effect Group - Male, Female (combo n at +n)
const COMBO_CONTACT := [0x40870, 0x40890]    # Combo 0 Contact Frame Effect Group - Male, Female
const TARGET_IMPACT := 0x40107               # Target Impact Effect Group
# Generic Effect Group 0 and 1, Source-Dest: no moment of their own (some built-in powers use them); a scripted
# power's script plays what it wants, the others show them with the cast (ours)
const BUILT_IN_GROUPS := [0x40205, 0x40600, 0x40203]
const TAG_PROJECTILE := 0x40100
const LANDING_ACTORS := [0x40101, 0x40102]
const BUFF_FIRST := 0x42000           # Buff 0 .. 9 are 0x42000 .. 0x42009, Buff 10 .. 31 0x42010 .. 0x42031
const CONTACT_TIME := 0.5
# A buff's look lasts as its buff (the clean-room description of buffs): its time from its power's Buff
# Duration Min + a draw of Delta (seconds, formulas; 0 lasts on), a harmful one's else from its longest
# crowd control or damage-over-time tag; else the game's own default, 15 s. A channelled power's own
# buffs end with its channel (their caller), 0.1 s after. The scripts' own times (their formulas named in
# their Lua) are not read: ours.
const BUFF_DEFAULT := 15.0
const TAG_BUFF_MIN := 0x513C0
const TAG_BUFF_DELTA := 0x513D0
const TAG_CHANNELLED := 0x502D0
const BUFF_CHANNEL_AFTER := 0.1
const CC_TIMES := [[0x50C20, 0x50C30], [0x50F60, 0x50F70], [0xA9010, 0xA9020], [0x50C70, 0x50C80],
		[0x50C90, 0x50CA0], [0xA7221, 0xA7222], [0x50C50, 0x50C60], [0x51410, 0], [0x86000, 0],
		[0x508B8, 0], [0x508C8, 0], [0x508D8, 0], [0x508E8, 0], [0x508F8, 0],
		[0x20505, 0], [0x20515, 0], [0x20605, 0], [0x20805, 0]]
const SkillsLib := preload("res://viewer/skills.gd")
const PROJECTILE_SPEED := 60.0
const PROJECTILE_HEIGHT := 4.0
var power_tags := {}                  # power file -> {tag: value}


func _tags_of(g: Object, power: String) -> Dictionary:
	if not power_tags.has(power):
		var out := {}
		var maps: Dictionary = (g.call("power_info", power) as Dictionary).get("maps", {}) if g.call("has", power) else {}
		for records: Array in maps.values():
			for r: Dictionary in records:
				if r["value"] is int and int(r["value"]) > 0 and not out.has(int(r["tag"])):
					out[int(r["tag"])] = int(r["value"])
		power_tags[power] = out
	return power_tags[power]


## The effect group a power's tag `tag` names (Generic Effect Group 0 0x40205...): its name, "" none.
func power_group(power: String, tag: int) -> String:
	var g: Object = main.call("_native_game")
	if g == null or not bool(g.call("has", power)):
		return ""
	var tags := _tags_of(g, power)
	return _group_name(g, tags[tag]) if tags.has(tag) else ""


func _group_name(g: Object, handle: int) -> String:
	return String(g.call("sno_name", 14, handle))


## How long a buff of `power` lasts (seconds; INF: on until removed).
func buff_seconds(g: Object, power: String, harmful: bool) -> float:
	if harmful:
		var most := 0.0
		for pair: Array in CC_TIMES:
			var t := SkillsLib.value_or(g, power, int(pair[0]), 0.0)
			if t >= 1.0 / 60.0:
				var extra := randf() * maxf(SkillsLib.value_or(g, power, int(pair[1]), 0.0), 0.0) if int(pair[1]) != 0 else 0.0
				most = maxf(most, t + extra)
		if most > 0.0:
			return most
	var lo := SkillsLib.value_or(g, power, TAG_BUFF_MIN, NAN)
	if not is_nan(lo):
		if lo < 0.0:
			return 1.0 / 60.0  # a negative time: one tick
		var t := lo + randf() * maxf(SkillsLib.value_or(g, power, TAG_BUFF_DELTA, 0.0), 0.0)
		return INF if t <= 0.0 else maxf(t, 1.0 / 60.0)
	return BUFF_DEFAULT


## A buff's look on `on` (one per actor, power and buff, as the game keeps one buff: a new cast refreshes
## its time), ended after `seconds` (INF: kept).
var buff_on := {}     # "actor id|power|tag" -> its handle
var buff_until := {}  # the same -> when it ends (seconds, the engine's clock)


func _buff(g: Object, power: String, tag: int, group: String, on: Node3D, at: Vector3, seconds: float) -> void:
	var key := "%d|%s|%x" % [on.get_instance_id() if on != null else 0, power, tag]
	var now := Time.get_ticks_msec() / 1000.0
	if buff_on.has(key) and playing.has(buff_on[key]) and _was_cut(buff_on[key]) and not _shows(buff_on[key]):  # all of it ended with an animation or a life
		remove(buff_on[key])
	if buff_on.has(key) and playing.has(buff_on[key]):
		buff_until[key] = maxf(float(buff_until[key]), now + seconds)
		return
	keep_next = true
	var h := play(group, on, at)
	keep_next = false
	if h == 0:
		return
	buff_on[key] = h
	buff_until[key] = now + seconds
	if seconds < INF:
		_end_buff_at(key, h, seconds)


func _was_cut(handle: int) -> bool:
	return cut_short.has(handle) or (nested.get(handle, []) as Array).any(_was_cut)


## As play, for a caller that will take the group away itself (remove): what has no end of its own stays till then.
func play_held(group: String, on: Node3D, at: Vector3, other: Node3D = null) -> int:
	keep_next = true
	var h := int(play(group, on, at, other))
	keep_next = false
	return h


## Whether anything of a handle is still there or to come.
func _shows(handle: int) -> bool:
	if not to_build.is_empty() or Time.get_ticks_msec() - int(born.get(handle, 0)) < 1000:
		return true
	return (playing.get(handle, []) as Array).any(func(n: Variant) -> bool: return is_instance_valid(n) and not n.is_queued_for_deletion() \
			and n.get("stopping") != true) or (nested.get(handle, []) as Array).any(_shows)


func _end_buff_at(key: String, h: int, seconds: float) -> void:
	get_tree().create_timer(seconds).timeout.connect(func() -> void:
		if buff_on.get(key, 0) != h:
			return
		var left := float(buff_until.get(key, 0.0)) - Time.get_ticks_msec() / 1000.0
		if left > 0.01 and left < INF:
			_end_buff_at(key, h, left)  # refreshed meanwhile
			return
		buff_on.erase(key)
		buff_until.erase(key)
		remove(h))


const BUFF_NOT_ON_PETS := 0x42800  # Buff n Dont Apply Visual To Pets (+ n itself, not written in decimal)


## Buff `n`'s look of `power` on `on` (its Buff n Effect Group: 0x42000 + the tens x 0x10 + the units),
## for a power's script holding the buff (power_scripts.gd); its handle, 0 none.
func buff_look(power: String, n: int, on: Node3D) -> int:
	var g: Object = main.call("_native_game")
	if g == null or n < 0 or n > 31 or not bool(g.call("has", power)):
		return 0
	var tags := _tags_of(g, power)
	var tag := BUFF_FIRST + (n / 10) * 0x10 + n % 10
	if not tags.has(tag) or on.has_meta("pet_owner") and int(tags.get(BUFF_NOT_ON_PETS + n, 0)) != 0:
		return 0
	keep_next = true
	var h := play(_group_name(g, tags[tag]), on, on.position)
	keep_next = false
	return h


## A power whose script runs (the hero's: cast and its contacts run it; a monster's act does not): its
## buffs' looks come with its script's buffs (buff_look), not by our times.
func _scripted(power: String) -> bool:
	var ps: Node = main.get("power_scripts")
	return ps != null and bool(ps.call("runs", power))


static func _is_buff_tag(tag: int) -> bool:
	return (tag >= 0x42000 and tag <= 0x42009) or (tag >= 0x42010 and tag <= 0x42019) \
			or (tag >= 0x42020 and tag <= 0x42029) or (tag >= 0x42030 and tag <= 0x42031)


## The power `name` cast by `caster` (a node, or null at `from`) at `target` (a node, or null at `to`).
## False when there is no such power.
func cast(name: String, caster: Node3D, from: Vector3, target: Node3D, to: Vector3) -> bool:
	var g: Object = main.call("_native_game")
	var power := name if name.ends_with(".pow") else "Power\\" + name + ".pow"
	if g == null or not bool(g.call("has", power)) or main.walker == null or not is_instance_valid(main.walker):
		return false
	var tags := _tags_of(g, power)
	if caster != null:
		from = caster.position
		if tags.has(TAG_ANIMATION) and caster != main.walker:
			main.call("play_scripted_once", caster, tags[TAG_ANIMATION])
		if tags.has(TAG_ANIMATION) and target != null and target != caster:
			main.call("_face_actor_to", caster, target.position)
	if target != null:
		to = target.position
	for t: int in [_frame_tag(g, power, caster, false)] + BUILT_IN_GROUPS:
		if tags.has(t):
			play(_group_name(g, tags[t]), caster, from)
	if caster != null and caster != main.walker and _scripted(power) and _script_cast(power, caster, target, to):
		return true
	for t: int in tags:
		if _is_buff_tag(t):  # (a power without a script of its own, or one the hero is made to use)
			# a harmful one on the target, the others on the caster (when there is one)
			var harmful := int(tags.get(t + BUFF_HARMFUL, 0)) == 1
			var on := target if harmful or caster == null else caster
			_buff(g, power, t, _group_name(g, tags[t]), on, to if on == target else from, buff_seconds(g, power, harmful))
	var who := [target, caster]  # (held in a list: either may be gone by then)
	var land := func() -> void:
		var hit: Node3D = who[0] if is_instance_valid(who[0]) else null
		var spot: Vector3 = hit.position if hit != null else to
		contact_frame(power, who[1] if is_instance_valid(who[1]) else null, from)
		if tags.has(TARGET_IMPACT):
			play(_group_name(g, tags[TARGET_IMPACT]), hit, spot)
		for t: int in LANDING_ACTORS:
			if tags.has(t):
				var actor := "Actor\\" + String(g.call("sno_name", 1, tags[t])) + ".acr"
				var node: Node3D = main.call("effect_at", actor, spot, 0.0, 1.0, false, true)
				if node != null:
					main.call("effect_release", node, ACTOR_LINGER)  # its animation's length, at most this
	var shot := "Actor\\" + String(g.call("sno_name", 1, tags[TAG_PROJECTILE])) + ".acr" if tags.has(TAG_PROJECTILE) else ""
	var lift := Vector3(0, 0, PROJECTILE_HEIGHT)
	var flying: Node3D = main.call("effect_at", shot, from + lift, atan2(to.y - from.y, to.x - from.x)) \
			if not shot.is_empty() and from.distance_to(to) > 1.0 else null
	if flying != null:
		var time := from.distance_to(to) / PROJECTILE_SPEED
		var t := create_tween()
		t.tween_property(flying, "position", to + lift, time)
		var shown := [flying]
		t.tween_callback(func() -> void:
			if is_instance_valid(shown[0]):
				ParticleSystemLib.let_go(shown[0])  # its trail stays and fades where it was
			land.call())
	else:
		get_tree().create_timer(CONTACT_TIME).timeout.connect(land)
	return true


## The looks of a power's cast alone (its casting group), for one whose script does the rest.
func cast_look(power: String, caster: Node3D) -> void:
	var g: Object = main.call("_native_game")
	if g == null:
		return
	var tags := _tags_of(g, power)
	var t := _frame_tag(g, power, caster, false)
	if tags.has(t):
		play(_group_name(g, tags[t]), caster, caster.position)


## A world's script has `caster` use a power that has a script of its own: that runs as a monster's does (its
## start, its contacts at the animation's keyframes, its end), on the caster's side, at the one it is aimed
## at whoever that is. False when it does not run here (or moves its owner: left to the looks alone).
func _script_cast(power: String, caster: Node3D, target: Node3D, to: Vector3) -> bool:
	var ps: Node = main.get("power_scripts")
	if bool(ps.call("is_walk", power)):
		return false
	var more := {"aimed": float(ps.call("_id", target)) if target != null else -1.0}
	# a creature that is not the hero's foe strikes with the hero's side, one on no side only whom it is aimed
	# at; a trap or a floor strikes the hero
	if bool(caster.get_meta("creature", false)) and not bool(main.call("_foe", caster)) and target != main.walker:
		more["side"] = true
		more["helper"] = true
		if not bool(main.call("is_hero_ally", caster)):
			more["only_aimed"] = true
	var player: AnimationPlayer = main.call("_actor_player", caster)
	# (its own act's length, not an idle's it stands in)
	var length := player.current_animation_length if player != null and player.is_playing() \
			and String(player.current_animation).begins_with("act/") \
			and player.get_animation(player.current_animation).loop_mode == Animation.LOOP_NONE else 0.0
	var contact := float(main.call("_contact_of", caster, length)) if length > 0.0 else CONTACT_TIME
	var moments: Array = main.call("_contact_moments", player) if length > 0.0 else []
	var run: Dictionary = ps.call("cast_by", power, caster, target, to, more)
	if run.is_empty():
		return false
	var at := {0: maxf(contact, 0.01)}
	for m: Array in moments:
		if int(m[0]) > 0 and bool(ps.call("has_contact", power, int(m[0]))):
			at[int(m[0])] = clampf(float(m[1]), contact, maxf(length, contact)) + 0.001 * int(m[0])
	for n: int in at:
		get_tree().create_timer(float(at[n])).timeout.connect(_script_contact.bind(caster, power, run, n))
	get_tree().create_timer(maxf(length, float((at.values() as Array).max())) + 0.02).timeout.connect(func() -> void: ps.call("finish", run))
	return true


## Untyped: the caster may be gone when the timer fires.
func _script_contact(caster: Variant, power: String, run: Dictionary, n: int) -> void:
	var ps: Node = main.get("power_scripts")
	if not is_instance_valid(caster) or (caster as Node3D).get_meta("dead", false):
		ps.call("interrupt", run)
	elif bool(ps.call("contact_enabled", power, n)):
		ps.call("contact", run, n)


## The tag of the one group a cast (or, with `contact`, a contact frame) of `power` by `caster` plays
## (braki2 _opis_contact_groups): a heroine's the female one, anyone else's the male one, neither standing in
## for the other; a combo power's its stage's; the second one when the use plays the power's alternate
## animation (`alternate`, main.gd _cast).
var alternate := {}  # the hero's power -> whether its last use took its Animation Tag 2


func _frame_tag(g: Object, power: String, caster: Variant, contact: bool) -> int:
	var hero: bool = caster != null and is_same(caster, main.walker)
	var female: bool = hero and bool(main.call("_hero_female"))
	if hero:
		var stages := SkillsLib.combo_stages(g, power)
		if stages > 0:
			var stage := posmod(int((main.combo_stage.get(power, [1, 0.0]) as Array)[0]) - 1, stages)
			return int((COMBO_CONTACT if contact else COMBO_CASTING)[1 if female else 0]) + stage
	var pair: Array = (CONTACT_FEMALE if female else CONTACT) if contact else (CASTING_FEMALE if female else CASTING)
	return int(pair[1 if hero and bool(alternate.get(power, false)) else 0])


## A contact frame of `caster`'s use of `power`: its contact group once on the caster (at `at` with none), whatever
## it hits or misses. Read from that contact's own map (a combo's from any): one without it plays nothing.
func contact_frame(power: String, caster: Node3D, at := Vector3.ZERO, n := 0) -> void:
	var g: Object = main.call("_native_game")
	if g == null or power.is_empty() or not bool(g.call("has", power)):
		return
	var tag := _frame_tag(g, power, caster, true)
	var handle := 0
	if tag in CONTACT or tag in CONTACT_FEMALE:
		handle = int(SkillsLib.contact_value(g, power, "Contact%d" % n, tag, 0.0))
	else:
		handle = int(_tags_of(g, power).get(tag, 0))
	if handle > 0:
		play(_group_name(g, handle), caster, caster.position if caster != null else at)


## The hero's own power `power` used: its casting effect group on the hero (_frame_tag), and its buffs that are not harmful (Buff N Is Harmful, 0x42200 +
## the buff's offset, not 1) on the hero. The handles returned: the caller removes them (a
## channelled power's when it ends, its buffs BUFF_CHANNEL_AFTER later); others' buffs end by their time.
const BUFF_HARMFUL := 0x200  # Buff N Is Harmful is Buff N's tag + 0x200


func hero_cast(power: String, hero: Node3D, may_channel := true) -> Array:
	var g: Object = main.call("_native_game")
	var out := []
	if g == null or hero == null or not bool(g.call("has", power)):
		return out
	var tags := _tags_of(g, power)
	for t: int in [_frame_tag(g, power, hero, false)] + ([] if _scripted(power) else BUILT_IN_GROUPS):
		if tags.has(t):
			out.append(play(_group_name(g, tags[t]), hero, hero.position))
	var channelled := may_channel and SkillsLib.value_or(g, power, TAG_CHANNELLED, 0.0) > 0.0
	for t: int in tags:
		if _is_buff_tag(t) and int(tags.get(t + BUFF_HARMFUL, 0)) != 1 and not (hero == main.walker and _scripted(power)):
			if channelled:
				var h := play(_group_name(g, tags[t]), hero, hero.position)
				if h != 0:
					buff_ends[h] = BUFF_CHANNEL_AFTER
					out.append(h)
			else:
				_buff(g, power, t, _group_name(g, tags[t]), hero, hero.position, buff_seconds(g, power, false))
	return out.filter(func(h: int) -> bool: return h != 0)


## One struck by `power`: its target impact effect group on them (a scripted power's payloads name their
## own), and its harmful buffs (Buff N Is Harmful 1) for their buff's time (buff_seconds).
func hero_contact(power: String, target: Node3D) -> void:
	var g: Object = main.call("_native_game")
	if g == null or target == null or not is_instance_valid(target) or not bool(g.call("has", power)):
		return
	var tags := _tags_of(g, power)
	if tags.has(TARGET_IMPACT) and not _scripted(power):
		play(_group_name(g, tags[TARGET_IMPACT]), target, target.position)
	for t: int in tags:
		# (a monster's blow on the hero runs no script: its looks by the data's times)
		if _is_buff_tag(t) and int(tags.get(t + BUFF_HARMFUL, 0)) == 1 and not (target != main.walker and _scripted(power)):
			_buff(g, power, t, _group_name(g, tags[t]), target, target.position, buff_seconds(g, power, true))


## A system of its own length: told to stop at its end, it plays its outro and goes once its last
## particles have (particle_system.gd stop_and_free). One on an actor's mesh (actor_particles.gd)
## goes after its outro and 2 s more for its last particles (ours).
func _stop_later(node: Node, seconds: float, outro: float) -> void:
	if not node.has_method("stop_and_free"):
		_free_later(node, seconds + outro + 2.0)
		return
	var id := node.get_instance_id()  # (a node held by the wait itself, gone before its end, is an error in the log)
	get_tree().create_timer(maxf(seconds, 0.5)).timeout.connect(func() -> void:
		if is_instance_id_valid(id):
			instance_from_id(id).call("stop_and_free"))


func _free_later(node: Node, seconds: float) -> void:
	var id := node.get_instance_id()
	get_tree().create_timer(maxf(seconds, 0.5)).timeout.connect(func() -> void:
		if is_instance_id_valid(id):
			instance_from_id(id).call("queue_free"))
