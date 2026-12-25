## The gate gizmos (type 59: Stonefort's catapult lifts, Zoltun Kulle's sand walls), raised by scripts
## (braki2 _opis_gates_and_actor_powers, A): GateIncrementTriggeringCount and GateDecrementTriggeringCount
## change a count; from 0 to above it the gate begins to open, back at 0 it closes, or halts where it is
## when it Never Closes. The count's size does not matter for the speed. The position runs evenly from 0 to
## 1 in the Opening Time (back in the Closing Time), the Opening animation posed by it; at 1 the way is
## free, the scripts are told (Gate Gizmo Opened) and the gate stays open for good.
extends RefCounted

const GIZMO_GATE := 59
const TAG_OPEN_TIME := 0x39000     # ticks (0: at once)
const TAG_CLOSE_TIME := 0x39001
const TAG_NEVER_CLOSES := 0x39006
const TICKS := 60.0
const LONGEST_STEP := 0.25  # seconds a frame moves a gate by at most (a hitch, a load)

var s: Node  # scripting.gd
var moving := {}  # script id -> true
var last_ms := 0


func _init(scripting: Node) -> void:
	s = scripting


func clear() -> void:
	moving.clear()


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


func step(now: int) -> void:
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
