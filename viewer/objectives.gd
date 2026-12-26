## What the quests under way point at (braki2 _opis_register_quest_actor 3): the actors an objective is
## about are marked as a script's quest actors are (main.gd quest_actor: the minimap's icon, a creature's
## ring), and a bounty's target is pinged on the minimap.
##
## Marked: of every quest's step now, its objectives and bonus objectives not met whose flags hold bit 1:
## a monster or a gizmo by its actor, the members of a group, the champions and rares of a level area, and
## the last foes of a world to be cleared once FEW_LEFT or fewer live in it (those that can be targeted).
## Pinged: a started bounty's target actor, the scene its event is in, or the way on toward what it asks
## for; within PING_RANGE of the hero, from any distance once he has been in the bounty's area for the
## quest's ping time; a boss's way always. Ours: looked over once a second, not as each thing changes; the
## way of an area objective is the one in the scene the bounty requires.
extends Node

const ScriptingLib := preload("res://viewer/scripting.gd")

const MARKS := 2          # the objective flag that marks the actors
const FEW_LEFT := 15
const PING_RANGE := 200.0
const EACH := 1.0         # seconds between two looks
const KIND_BOSS := 1
const BOUNTY_TYPE := 5

var main: Node = null
var clock := 0.0
var marked := {}          # actor node -> true: marked here
var foes_in := -1         # the world shown (main world_serial) some foe to be cleared was seen in
var in_area := {}         # bounty -> seconds the hero has been in its area
var area_of := ""         # the hero the times are of


func _process(delta: float) -> void:
	clock += delta
	if clock < EACH:
		return
	var passed := clock
	clock = 0.0
	if main == null or main.quests == null or main.walker == null or main.current_hero.is_empty() or main.scripting == null \
			or main.menus.call("is_loading"):
		return
	mark()
	point(passed)


## The objectives not met of the steps under way, the bonus ones too: [[quest, objective, the quest's level area]].
static func waited(quests: Object) -> Array:
	var out: Array = []
	for q: String in quests.state:
		var step := int(quests.state[q])
		if step < 0 or quests.failed.has(q):
			continue
		var area := String(quests.info(q).get("level_area", ""))
		var sets: Array = quests.open_sets(q)
		for si in sets.size():
			for o: Dictionary in sets[si]["objectives"]:
				if not quests.objective_met(q, si, o):
					out.append([q, o, area])
		var bonus: Array = quests.step_info(q, step).get("bonus_sets", [])
		for bi in bonus.size():
			for o: Dictionary in bonus[bi]["objectives"]:
				if not quests.bonus_met(q, bi, o):
					out.append([q, o, area])
	return out


## What of an actor's the objectives look for: {"actors", "gizmos", "groups": {name's hash: true},
## "areas" (of elites), "clear": this world is to be cleared, "last": its last foes are marked}.
static func sought(objectives: Array, world: String) -> Dictionary:
	var out := {"actors": {}, "gizmos": {}, "groups": {}, "areas": {}, "clear": false, "last": false}
	for e: Array in objectives:
		var o: Dictionary = e[1]
		var target := String((o["targets"] as Array)[0]).to_lower()
		var marks := int(o.get("flags", 0)) & MARKS != 0
		if int(o["kind"]) == 18 and target == world.to_lower():
			out["clear"] = true
			out["last"] = out["last"] or marks
		if not marks:
			continue
		match int(o["kind"]):
			2:
				out["actors"][target] = true
			3:
				out["gizmos"][target] = true
			11, 14:
				out["groups"][ScriptingLib.hash33_ci(String(o["text_1"]))] = true
			16:
				out["areas"][target if not target.is_empty() else String(e[2]).to_lower()] = true
	return out


func mark() -> void:
	var world := String(main.current_hero.get("world", ""))
	var want := sought(waited(main.quests), world)
	var actors: Dictionary = want["actors"]
	var gizmos: Dictionary = want["gizmos"]
	var groups: Dictionary = want["groups"]
	var areas: Dictionary = want["areas"]
	var now := {}
	var foes: Array = []
	if not (actors.is_empty() and gizmos.is_empty() and groups.is_empty() and areas.is_empty() and not want["clear"]):
		for p: Variant in main.world_actors:
			if not is_instance_valid(p) or p.get_meta("dead", false):
				continue
			var piece := p as Node3D
			if want["clear"] and piece.get_meta("creature", false) and main._to_clear(piece):
				foes.append(piece)
			if not piece.visible:
				continue
			var actor := String(piece.get_meta("actor", "")).to_lower()
			if piece.get_meta("creature", false):
				if actors.has(actor) and main._foe(piece):
					now[piece] = true
				if not areas.is_empty() and String(piece.get_meta("rank", "")) in ["champion", "rare"] and main._foe(piece):
					var area := String(main.area_at(piece.position))
					if areas.has(area.to_lower()) or areas.has(String(main.scripting._area_parent(area)).to_lower()):
						now[piece] = true
			elif gizmos.has(actor) and (main._usable(piece) or main._is_switch(piece)) and not main._not_for_hero(piece) \
					and not (piece.get_meta("opened", false) or piece.get_meta("looted", false) or piece.get_meta("broken", false)):
				now[piece] = true
			if not groups.is_empty() and piece.has_meta("script_id") and main._foe(piece) \
					and (main.scripting.group_hashes(piece) as Array).any(func(h: int) -> bool: return groups.has(h)):
				now[piece] = true
	if want["last"] and foes.size() <= FEW_LEFT:
		for piece: Node3D in foes:
			if piece.visible and main._targetable(piece):  # (not one under ground now)
				now[piece] = true
	if not foes.is_empty():
		foes_in = main.world_serial
	elif want["clear"] and main.adventure_mode and foes_in == main.world_serial:  # the last went another way than by a death (a script took it away)
		foes_in = -1
		main.quests.happened("world_cleared", world)
	for piece: Variant in marked.keys():
		if not is_instance_valid(piece):
			marked.erase(piece)
		elif not now.has(piece):
			main.quest_actor(piece, false, "objective")
			marked.erase(piece)
	for piece: Node3D in now:
		main.quest_actor(piece, true, "objective")
		marked[piece] = true


## The bounties' pings, for the minimap to draw.
func point(passed: float) -> void:
	if main.minimap == null:
		return
	var out: Array = []
	var hero := "%s|%d" % [main.current_hero.get("id", ""), hash(main.current_hero.get("bounties", {}))]
	if area_of != hero:  # another game
		area_of = hero
		in_area = {}
	if main.adventure_mode:
		for e: Array in waited(main.quests):
			var info: Dictionary = main.quests.info(e[0])
			if int(info.get("type", -1)) != BOUNTY_TYPE:
				continue
			var far := int(info.get("bounty_kind", -1)) == KIND_BOSS or float(in_area.get(e[0], 0.0)) >= float(info.get("bounty_ping_time", 60.0))
			for what: Variant in _places(info, e[1]):
				var at: Vector3 = (what as Node3D).position if what is Node3D else what
				if (far or Vector2(at.x, at.y).distance_to(Vector2(main.walker.position.x, main.walker.position.y)) <= PING_RANGE) and not out.has(what):
					out.append(what)
		for q: String in main.quests.state:
			if int(main.quests.state[q]) >= 0 and int((main.quests.info(q) as Dictionary).get("type", -1)) == BOUNTY_TYPE \
					and main._in_bounty_area(main.quests.info(q)):
				in_area[q] = float(in_area.get(q, 0.0)) + passed
	main.minimap.sought = out


## Where an objective of a bounty is in this world: actors and places.
func _places(info: Dictionary, o: Dictionary) -> Array:
	var here := String(main.current_hero.get("world", "")).to_lower()
	var target := String((o["targets"] as Array)[0])
	var kind := int(o["kind"])
	var out: Array = []
	match kind:
		2, 3:
			for p: Variant in main.world_actors:
				if is_instance_valid(p) and (p as Node3D).visible and not p.get_meta("dead", false) and not p.get_meta("opened", false) \
						and String(p.get_meta("actor", "")).to_lower() == target.to_lower():
					out.append(p)
			if out.is_empty() and not String(info.get("bounty_actor_world", "")).is_empty():
				out = _ways_to(String(info["bounty_actor_world"]), here)
			if out.is_empty() and int(info.get("bounty_kind", -1)) == KIND_BOSS:
				for w: Dictionary in main.ways:
					if not String(w.get("encounter", "")).is_empty() and not main._way_shut(w):
						out.append(w["position"])
		6, 18:
			out = _ways_to(target, here)
		4, 8:
			if kind == 4 and (main.area_boxes as Array).any(func(b: Array) -> bool: return String(b[1]).to_lower() == target.to_lower()):
				return out  # he is in its world
			out = _in_scene(int(info.get("bounty_required_scene", -1)), int(info.get("bounty_label", -1)), kind == 4)
	return out


func _ways_to(world: String, here: String) -> Array:
	var out: Array = []
	if world.to_lower() != here:
		for w: Dictionary in main.ways:
			if (w["worlds"] as Array).any(func(x: Variant) -> bool: return String(x).to_lower() == world.to_lower()):
				out.append(w["position"])
	return out


## The middle of a scene laid in this world, or (`way`) the ways out that stand in it; of a scene laid more
## than once the one its label is on in.
func _in_scene(scene: int, label: int, way: bool) -> Array:
	var labelled: Array = main.label_spots.get(label, [])
	var g: Object = main._native_game()
	var out: Array = []
	var name := String(g.call("sno_name", 33, scene)).to_lower() if g != null and scene > 0 else ""
	if name.is_empty():
		return out
	for b: Array in main.area_boxes:
		if String(b[2]).get_file().get_basename().to_lower() != name:
			continue
		var box: AABB = b[0]
		if not labelled.is_empty() and not labelled.any(func(p: Vector3) -> bool:
				return p.x >= box.position.x and p.x <= box.end.x and p.y >= box.position.y and p.y <= box.end.y):
			continue
		var inside: Array = (main.ways as Array).filter(func(w: Dictionary) -> bool:
			var p: Vector3 = w["position"]
			return way and p.x >= box.position.x and p.x <= box.end.x and p.y >= box.position.y and p.y <= box.end.y)
		if inside.is_empty():
			out.append(box.get_center())
		for w: Dictionary in inside:
			out.append(w["position"])
	return out
