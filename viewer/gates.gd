## The gate gizmos (type 59: Stonefort's catapult lifts, Zoltun Kulle's sand walls), raised by scripts
## (braki2 _opis_gates_and_actor_powers, A): GateIncrementTriggeringCount and GateDecrementTriggeringCount
## change a count; from 0 to above it the gate begins to open, back at 0 it closes, or halts where it is
## when it Never Closes. The count's size does not matter for the speed. The position runs evenly from 0 to
## 1 in the Opening Time (back in the Closing Time), the Opening animation posed by it; at 1 the way is
## free, the scripts are told (Gate Gizmo Opened) and the gate stays open for good.
##
## And the pressure plates (type 58; the same folder's _opis_meter_plates_leftovers, 2): whoever comes onto
## one adds 1 to the count of every gate its marker links to, whoever leaves takes 1 away; the plate goes down
## with someone on it and comes up free, and its scripts hear Trigger Entered and Trigger Exited.
extends RefCounted

const GIZMO_GATE := 59
const GIZMO_PLATE := 58
const EV_ENTERED := 41
const EV_EXITED := 42
const TAG_PLATE_ONCE := 0x81004         # marker: gone once a script heard of it
const ACTOR_TAG_PLATE_ONCE := 0x10130  # the same on its actor
const TAG_OPEN_TIME := 0x39000     # ticks (0: at once)
const TAG_CLOSE_TIME := 0x39001
const TAG_NEVER_CLOSES := 0x39006
const TICKS := 60.0
const LONGEST_STEP := 0.25  # seconds a frame moves a gate by at most (a hitch, a load)

var s: Node  # scripting.gd
var moving := {}  # script id -> true
var last_ms := 0
var plates := {}     # script id -> {who stands on it (instance id): [their script id, whether they count]}
var looked_to := -1.0  # the actors with a smaller id were looked through for plates


func _init(scripting: Node) -> void:
	s = scripting


func clear() -> void:
	moving.clear()
	plates.clear()
	looked_to = -1.0


## Where a gate stands, 0 (closed) to 1 (open).
static func position_of(piece: Node3D) -> float:
	if piece == null:
		return 0.0
	return 1.0 if bool(piece.get_meta("opened", false)) else float(piece.get_meta("gate_at", 0.0))


## The count changed by `by`. False when the piece is no gate.
func change_count(id: float, piece: Node3D, by: int) -> bool:
	var info: Dictionary = s.get("g").call("actor_info", String(piece.get_meta("actor", ""))) if piece != null else {}
	if int(info.get("gizmo_type", -1)) != GIZMO_GATE:
		return false
	if bool(piece.get_meta("opened", false)):
		return true  # open for good
	var had := int(piece.get_meta("gate_count", 0))
	var count := had + by
	piece.set_meta("gate_count", count)
	var tags: Dictionary = info.get("tags", {})
	var main: Node = s.get("main")
	if had == 0 and count > 0:
		main.call("_mark_used", piece, "opened")  # left on its way up, it stands open on the next visit (ours)
		piece.set_meta("gate_speed", speed_of(tags, TAG_OPEN_TIME))
	elif had > 0 and count == 0:
		main.used_things.erase(main.call("_thing_key", piece))
		piece.set_meta("gate_speed", 0.0 if int(tags.get(TAG_NEVER_CLOSES, 0)) != 0 else -speed_of(tags, TAG_CLOSE_TIME))
	else:
		return true
	if moving.is_empty():
		last_ms = Time.get_ticks_msec()
	moving[id] = true
	return true


## The part of its way a gate goes in a second.
static func speed_of(tags: Dictionary, tag: int) -> float:
	var ticks := float(tags.get(tag, 0))
	return TICKS / ticks if ticks > 0.0 else INF


static func stepped(at: float, speed: float, seconds: float) -> float:
	return clampf(at + (speed * seconds if is_finite(speed) else signf(speed)), 0.0, 1.0)


## Who came onto a plate and who left it, from those on it before and now ({instance id: script id}).
static func plate_changes(before: Dictionary, now: Dictionary) -> Array:
	return [now.keys().filter(func(k: int) -> bool: return not before.has(k)),
			before.keys().filter(func(k: int) -> bool: return not now.has(k))]


## The plates among the actors that came since the last look.
func _find_plates() -> void:
	var next: float = s.get("next_id")
	if looked_to >= next:
		return
	var actors: Dictionary = s.get("actors")
	var id := looked_to
	if id < 0.0:  # a new world: all of it, once
		for one: float in actors:
			_if_plate(one)
	else:
		while id < next:
			if actors.has(id):
				_if_plate(id)
			id += 1.0
	looked_to = next


func _if_plate(id: float) -> void:
	var there_is: Variant = s.get("actors")[id]["piece"]  # (not _piece: it builds a far one's model)
	if plates.has(id) or not is_instance_valid(there_is) or int(s.get("main").call("_gizmo_of", there_is)) != GIZMO_PLATE \
			or not bool(s.call("has_detector", id)):
		return
	var on := {}
	var there := _on_plate(id)
	for k: int in there:  # those on it from the start do not count, but for the hero (told of at the next look)
		if there[k] != s.PLAYER:
			on[k] = [there[k], false]
	plates[id] = on


## Everyone who moves about (the hero, his company, monsters, townsfolk) and stands on a plate.
func _on_plate(id: float) -> Dictionary:
	var main: Node = s.get("main")
	var out := {}
	if main.walker != null and is_instance_valid(main.walker) and bool(s.call("_in_trigger", id, main.walker.position)):
		out[main.walker.get_instance_id()] = s.PLAYER
	for w: Dictionary in main.wanderers:
		var piece: Variant = w["piece"]
		if is_instance_valid(piece) and (piece as Node3D).visible and bool(s.call("_in_trigger", id, (piece as Node3D).position)):
			out[(piece as Node3D).get_instance_id()] = float((piece as Node3D).get_meta("script_id", -1.0))
	return out


func _step_plates() -> void:
	_find_plates()
	for id: float in plates.keys():
		var piece: Node3D = s.call("_piece", id)
		if piece == null or bool(s.get("actors")[id]["deleted"]):
			plates.erase(id)
			continue
		if not bool(s.call("_there", id)):
			continue  # its time in the story is not now
		var on: Dictionary = plates[id]
		var there := _on_plate(id)
		var changes := plate_changes(on, there)
		for k: int in changes[0]:
			on[k] = [there[k], true]
			_pressed(id, piece, 1, there[k])
		for k: int in changes[1]:
			var was: Array = on[k]
			on.erase(k)
			_pressed(id, piece, -1 if was[1] else 0, was[0])


func _pressed(id: float, piece: Node3D, by: int, who: float) -> void:
	var count := int(piece.get_meta("plate_count", 0)) + by
	piece.set_meta("plate_count", count)
	if by != 0:
		s.get("main").call("press_plate", piece, count > 0)
		for gate: Variant in s.call("_linked", id, ""):
			if gate is float:
				change_count(gate, s.call("_piece", gate), by)
	s.call("plate_told", id, EV_EXITED if by <= 0 else EV_ENTERED, who)


func step(now: int) -> void:
	_step_plates()
	if moving.is_empty():
		return
	var seconds := clampf((now - last_ms) / 1000.0, 0.0, LONGEST_STEP)
	last_ms = now
	var main: Node = s.get("main")
	for id: float in moving.keys():
		var piece: Node3D = s.call("_piece", id)
		if piece == null:
			moving.erase(id)
			continue
		var speed := float(piece.get_meta("gate_speed", 0.0))
		var at := position_of(piece) if is_zero_approx(speed) else stepped(position_of(piece), speed, seconds)
		piece.set_meta("gate_at", at)
		if at >= 1.0:
			moving.erase(id)
			main.call("gate_opened", piece)
			s.call("gate_opened", id)
			continue
		main.call("pose_gate", piece, at)
		if is_zero_approx(speed) or at <= 0.0 and speed < 0.0:
			moving.erase(id)
