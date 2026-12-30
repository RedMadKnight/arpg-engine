## Things that hang and swing in the wind (lanterns, chandeliers, signs, the hanged, shutters, a weathervane): an actor
## whose own physics (.phy, flags) has both gravity and wind, and whose appearance has joints. Each jointed bone near the
## hero is a pendulum about its joint: its shape's centre pulled down, pushed by the weather's wind (times the actor's
## Wind Factor), slowed by the .phy's angular damping, a hinge about its axis between its limits, a ragdoll joint within
## its cone. Ours: how strongly the wind pushes (as the cloth's), its gusts, a little drag of our own, the reach.
extends Node

const PhysicsLib := preload("res://viewer/physics.gd")
const ClothLib := preload("res://viewer/cloth.gd")
const PHY_GRAVITY := 4
const PHY_WIND := 8
const REACH := 70.0
const MOST := 24
const LOOK_EVERY := 0.3
const DRAG := 0.4        # a second, over the .phy's
const FASTEST := 12.0    # radians a second

var main: Node = null
var specs := {}          # actor -> {"factor", "damp", "joints": [[bone, parent, type, pivot, centre, axis, low, high]]}, {} none
var hanging: Array = []  # [piece, spec, skeleton or null, states or null, phase]
var near: Array = []
var next_look := 0.0
var clock := 0.0


func _ready() -> void:
	process_priority = 90  # after the animations


func clear() -> void:
	hanging.clear()
	near.clear()


func put_on(g: Object, piece: Node3D, app: String, actor: String) -> void:
	if g == null or piece == null or app.is_empty() or actor.is_empty() or piece.has_meta("creature"):
		return
	if not specs.has(actor):
		specs[actor] = _spec(g, app, actor)
	if not (specs[actor] as Dictionary).is_empty():
		hanging.append([piece, specs[actor], null, null, randf() * 100.0])


static func _spec(g: Object, app: String, actor: String) -> Dictionary:
	var info: Dictionary = g.call("actor_info", actor) if bool(g.call("has", actor)) else {}
	var phy_file := String(info.get("physics", ""))
	if phy_file.is_empty() or float(info.get("wind_factor", 0.0)) <= 0.0:
		return {}
	var phy: Dictionary = g.call("physics_info", phy_file)
	var flags := int(phy.get("flags", 0))
	if flags & PHY_GRAVITY == 0 or flags & PHY_WIND == 0 or float(phy.get("drag", 0.0)) > 0.0:
		return {}  # (one with a drag floats: the debris of the void)
	var bones: Array = (g.call("ragdoll", app) as Dictionary).get("bones", [])
	var joints: Array = []
	for b in bones.size():
		var shapes: Array = bones[b]["shapes"]
		if shapes.is_empty():
			continue
		for j: Dictionary in bones[b]["joints"]:
			if int(j["type"]) > 2:
				continue
			var frame: Transform3D = j["frame"]
			joints.append([b, int(j["type"]), frame.origin, shapes[0]["centroid"], (frame.basis * (j["twist_axis"] as Vector3)).normalized(),
					float(j["hinge_low"]), float(j["hinge_high"]), float(j["cone"])])
			break
	if joints.is_empty():
		return {}
	return {"factor": float(info["wind_factor"]), "damp": float(phy.get("angular_damping", 0.0)), "joints": joints, "bones": bones.size()}


func _process(delta: float) -> void:
	clock += delta
	if clock >= next_look:
		next_look = clock + LOOK_EVERY
		_look()
	if near.is_empty() or delta <= 0.0:
		return
	var weather: Node = main.get("weather")
	var wind := (weather.get("wind") as Vector3) * ClothLib.PUSH if weather != null else Vector3.ZERO
	for h: Array in near:
		if is_instance_valid(h[0]) and is_instance_valid(h[2]) and (h[0] as Node3D).is_visible_in_tree() \
				and not h[0].get_meta("broken", false) and not h[0].get_meta("dead", false):
			_swing(h, wind, minf(delta, 0.05))


func _look() -> void:
	near.clear()
	var hero: Variant = main.get("walker")
	if not is_instance_valid(hero) or not (hero as Node3D).is_inside_tree():
		return
	var at := (hero as Node3D).global_position
	var found: Array = []
	for i in range(hanging.size() - 1, -1, -1):
		var h: Array = hanging[i]
		if not is_instance_valid(h[0]) or (h[0] as Node).is_queued_for_deletion():
			hanging.remove_at(i)
			continue
		var piece: Node3D = h[0]
		if not piece.is_inside_tree() or piece.get_meta("broken", false) or piece.get_meta("dead", false):
			continue
		var d := piece.global_position.distance_to(at)
		if d < REACH:
			found.append([d, h])
	found.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for f: Array in found.slice(0, MOST):
		var h: Array = f[1]
		if h[2] == null or not is_instance_valid(h[2]):
			h[2] = null
			for sk: Skeleton3D in (h[0] as Node).find_children("*", "Skeleton3D", true, false):
				if sk.get_bone_count() == int(h[1]["bones"]):
					h[2] = sk
					break
			if h[2] == null:
				continue
			h[3] = _states(h[2], h[1])
		near.append(h)


## Each joint at rest: [turn, speed, the bone's place in the skeleton, its parent's place].
static func _states(sk: Skeleton3D, spec: Dictionary) -> Array:
	var out: Array = []
	for j: Array in spec["joints"]:
		var up := sk.get_bone_parent(j[0])
		out.append([Quaternion.IDENTITY, Vector3.ZERO, sk.get_bone_global_rest(j[0]),
				sk.get_bone_global_rest(up) if up >= 0 else Transform3D.IDENTITY, up])
	return out


func _swing(h: Array, wind: Vector3, delta: float) -> void:
	var sk: Skeleton3D = h[2]
	var spec: Dictionary = h[1]
	var out_of := sk.global_basis.orthonormalized().inverse()
	var gust := 0.55 + 0.3 * sin(clock * 1.7 + h[4]) + 0.15 * sin(clock * 4.1 + h[4] * 2.3)  # ours
	var pull := out_of * (Vector3.DOWN * PhysicsLib.GRAVITY + (wind * gust * float(spec["factor"])).limit_length(ClothLib.PUSH_MOST))
	var slow := exp(-(float(spec["damp"]) + DRAG) * delta)
	var moved := {}  # bone -> how far it is from its rest, in the skeleton's space
	var joints: Array = spec["joints"]
	for i in joints.size():
		var j: Array = joints[i]
		var s: Array = h[3][i]
		var carried: Transform3D = _carried(sk, moved, s[4])
		var pivot: Vector3 = j[2]
		var arm: Vector3 = (s[2] as Transform3D) * (j[3] as Vector3) - pivot
		if arm.length() < 0.05:
			continue
		var turn: Quaternion = s[0]
		var here := turn * arm  # in the parent's space as it was at rest
		var push := here.cross(carried.basis.inverse() * pull) / arm.length_squared()
		var speed: Vector3 = (s[1] + push * delta) * slow
		if int(j[1]) == 0:
			speed = (j[4] as Vector3) * speed.dot(j[4])
		speed = speed.limit_length(FASTEST)
		var step := speed.length() * delta
		if step > 0.00001:
			turn = (Quaternion(speed.normalized(), step) * turn).normalized()
		var angle := turn.get_angle()
		if angle > 0.0001:
			var axis := turn.get_axis()
			if int(j[1]) == 0:
				var signed := wrapf(angle, -PI, PI) * signf(axis.dot(j[4]))
				if signed < float(j[5]) or signed > float(j[6]):
					turn = Quaternion(j[4], clampf(signed, float(j[5]), float(j[6])))
					speed *= -0.2
			elif float(j[7]) > 0.0 and angle > float(j[7]):
				turn = Quaternion(axis, float(j[7]))
				speed *= -0.2
		s[0] = turn
		s[1] = speed
		var about := Transform3D(Basis(turn), pivot - turn * pivot)
		moved[j[0]] = carried * about
		var local := (carried * (s[3] as Transform3D)).affine_inverse() * (moved[j[0]] as Transform3D) * (s[2] as Transform3D)
		sk.set_bone_pose_position(j[0], local.origin)
		sk.set_bone_pose_rotation(j[0], local.basis.get_rotation_quaternion())


static func _carried(sk: Skeleton3D, moved: Dictionary, bone: int) -> Transform3D:
	while bone >= 0:
		if moved.has(bone):
			return moved[bone]
		bone = sk.get_bone_parent(bone)
	return Transform3D.IDENTITY
