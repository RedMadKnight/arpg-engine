class_name Physics
extends Node
## What the game leaves to its physics (a Death that is one "_Ragdoll" frame, a rock a script lets
## go, a bridge that gives way, the bodies on it): ours, one small engine every such fall goes
## through. Bodies are points with a spin, thrown or let go in game space (z up), pulled down by
## GRAVITY, landing on the floor under them: a standing surface (a bridge, while it stands) or the
## walk map's ground. Where there is neither (a pit) they fall on and are gone FALL_GONE below where
## they started. On landing they bounce a little, slide, and rest; a surface that gives way wakes the
## bodies resting on it.
##
## A body moves one of: a node (its position in its parent, game units through the parent's scale),
## or a bone of a skeleton (its pose; the bones of one skeleton are written parents first).

const GRAVITY := 80.0      # game units a second squared (ours, as the traps' falls)
const BOUNCE := 0.25       # of the speed into the floor, back out
const SLIDE := 0.45        # of the speed along the floor kept at a landing
const REST_SPEED := 2.0    # slower than this into the floor: it rests
const FALL_GONE := 40.0    # game units below its start a body over nothing is gone
const STEP := 1.0 / 60.0   # the longest step a frame is cut into

var main: Node             # walk_map, and the space the pieces stand in (the walker's parent)
var space: Node3D          # game space
var bodies: Array = []     # the moving and resting bodies (Dictionary each)
var surfaces: Array = []   # {piece, keys (Dictionary Vector2i -> true), top, standing}


func clear() -> void:
	bodies.clear()
	surfaces.clear()


## Ground that holds what falls on it while it stands (Cain's bridge): `keys` its walk-map squares.
func add_surface(piece: Node3D, keys: Array, top: float) -> void:
	var set := {}
	for k: Vector2i in keys:
		set[k] = true
	surfaces.append({"piece": piece, "keys": set, "top": top, "standing": true})


func surface_of(piece: Node3D) -> Dictionary:
	for s: Dictionary in surfaces:
		if s["piece"] == piece:
			return s
	return {}


## The surface gives way: there is nothing under its squares any more, and what rested on it falls.
func give_way(piece: Node3D) -> void:
	var s := surface_of(piece)
	if s.is_empty() or not s["standing"]:
		return
	s["standing"] = false
	for b: Dictionary in bodies:
		if b.get("on", null) == s:
			b["resting"] = false
			b["on"] = null


## The floor under game point `p` (at or below `z`), or NAN where there is none.
func floor_at(p: Vector3, z := INF) -> float:
	var wm: WalkMap = main.get("walk_map")
	var key := wm.cell_of(p) if wm != null else Vector2i.ZERO
	for s: Dictionary in surfaces:
		if (s["keys"] as Dictionary).has(key):
			return float(s["top"]) if s["standing"] and float(s["top"]) <= z + 0.5 else NAN
	return wm.height_at(p) if wm != null else NAN


func _surface_at(p: Vector3) -> Variant:
	var wm: WalkMap = main.get("walk_map")
	if wm == null:
		return null
	var key := wm.cell_of(p)
	for s: Dictionary in surfaces:
		if s["standing"] and (s["keys"] as Dictionary).has(key):
			return s
	return null


## Whether ground that was there gave way under `p` (a body dying there falls).
func gave_way_under(p: Vector3) -> bool:
	var wm: WalkMap = main.get("walk_map")
	if wm == null:
		return false
	var key := wm.cell_of(p)
	for s: Dictionary in surfaces:
		if not s["standing"] and (s["keys"] as Dictionary).has(key):
			return true
	return false


## Lets a node go (or throws it: `velocity` in game units a second, `spin` an axis times radians a
## second). `low`: how far its origin stands above its lowest point, game units. `centre`: the point
## of it (in its own space) that moves, its origin when ZERO. `landed(body_point)` is called at its
## first landing, `gone()` when it fell away (it is hidden then).
func drop(node: Node3D, velocity := Vector3.ZERO, spin := Vector3.ZERO, low := 0.0, centre := Vector3.ZERO,
		landed := Callable(), gone := Callable()) -> void:
	var to_game := to_game_of(node.get_parent() as Node3D)
	var at: Vector3 = to_game * (node.transform * centre)
	bodies.append({"node": node, "to_game": to_game, "from_game": to_game.affine_inverse(), "at": at,
			"v": velocity, "spin": spin, "angle": 0.0, "basis0": node.basis, "centre": centre, "low": low,
			"start_z": at.z, "landed": landed, "gone": gone, "resting": false, "on": null, "hit": false})


## Lets bones of a skeleton go, each {bone, velocity, spin} (game units); `low` as in drop. The bones
## not listed keep their poses; listed ones are written parents first, so a child flies on its own.
func drop_bones(sk: Skeleton3D, parts: Array, low := 0.25) -> void:
	var to_game := to_game_of(sk)
	var group := {"sk": sk, "bodies": []}
	parts.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
		return _depth(sk, int(x["bone"])) < _depth(sk, int(y["bone"])))
	for p: Dictionary in parts:
		var pose := sk.get_bone_global_pose(int(p["bone"]))
		var at: Vector3 = to_game * pose.origin
		var b := {"sk": sk, "group": group, "bone": int(p["bone"]), "to_game": to_game,
				"from_game": to_game.affine_inverse(), "at": at, "v": p["velocity"], "spin": p["spin"],
				"angle": 0.0, "basis0": pose.basis, "low": low, "start_z": at.z, "landed": Callable(),
				"gone": Callable(), "resting": false, "on": null, "hit": false}
		(group["bodies"] as Array).append(b)
		bodies.append(b)


static func _depth(sk: Skeleton3D, bone: int) -> int:
	var d := 0
	var p := sk.get_bone_parent(bone)
	while p >= 0:
		d += 1
		p = sk.get_bone_parent(p)
	return d


func to_game_of(parent: Node3D) -> Transform3D:
	if space == null or parent == null:
		return Transform3D.IDENTITY
	return space.global_transform.affine_inverse() * parent.global_transform


func _process(delta: float) -> void:
	if bodies.is_empty():
		return
	var left := minf(delta, 0.1)
	while left > 0.0:
		var dt := minf(left, STEP)
		left -= dt
		for b: Dictionary in bodies:
			if not b["resting"]:
				_step(b, dt)
	var groups := {}
	var keep: Array = []
	for b: Dictionary in bodies:
		if b.has("sk"):
			if is_instance_valid(b["sk"]):
				groups[b["group"]] = true
		elif is_instance_valid(b["node"]):
			_write_node(b)
		if b.get("done", false):
			continue
		if b.has("sk") and not is_instance_valid(b["sk"]) or not b.has("sk") and not is_instance_valid(b["node"]):
			continue
		keep.append(b)
	for g: Dictionary in groups:
		_write_bones(g)
	bodies = keep


func _step(b: Dictionary, dt: float) -> void:
	var v: Vector3 = b["v"]
	v.z -= GRAVITY * dt
	var at: Vector3 = b["at"] + v * dt
	b["angle"] = float(b["angle"]) + (b["spin"] as Vector3).length() * dt
	var floor := floor_at(at, float((b["at"] as Vector3).z) - float(b["low"]))
	if not is_nan(floor) and at.z - float(b["low"]) <= floor and v.z < 0.0:
		at.z = floor + float(b["low"])
		if not b["hit"]:
			b["hit"] = true
			if (b["landed"] as Callable).is_valid():
				(b["landed"] as Callable).call(at)
		if -v.z < REST_SPEED * 4.0 and Vector2(v.x, v.y).length() < REST_SPEED:
			v = Vector3.ZERO
			b["resting"] = true
			b["on"] = _surface_at(at)
			b["spin"] = Vector3.ZERO
			if b["on"] == null:
				b["done"] = true  # on the ground for good: written once more, then let be
		else:
			v = Vector3(v.x * SLIDE, v.y * SLIDE, -v.z * BOUNCE)
			b["spin"] = (b["spin"] as Vector3) * SLIDE
	elif at.z < float(b["start_z"]) - FALL_GONE:
		b["done"] = true
		if b.has("node") and is_instance_valid(b["node"]):
			(b["node"] as Node3D).visible = false
		if (b["gone"] as Callable).is_valid():
			(b["gone"] as Callable).call()
	b["v"] = v
	b["at"] = at


func _turn(b: Dictionary) -> Basis:
	var spin: Vector3 = b["spin"]
	var axis: Vector3 = b.get("axis", spin.normalized() if spin.length() > 0.001 else Vector3.UP)
	b["axis"] = axis
	return Basis(axis, float(b["angle"])) * (b["basis0"] as Basis)


func _write_node(b: Dictionary) -> void:
	var node: Node3D = b["node"]
	var basis := _turn(b)
	var at_parent: Vector3 = (b["from_game"] as Transform3D) * (b["at"] as Vector3)
	node.basis = basis
	node.position = at_parent - basis * (b["centre"] as Vector3)


func _write_bones(group: Dictionary) -> void:
	var sk: Skeleton3D = group["sk"]
	var now := {}
	for b: Dictionary in group["bodies"]:
		var bone := int(b["bone"])
		var world := Transform3D(_turn(b), (b["from_game"] as Transform3D) * (b["at"] as Vector3))
		now[bone] = world
		var parent := sk.get_bone_parent(bone)
		var parent_world: Transform3D = Transform3D.IDENTITY if parent < 0 \
				else (now[parent] if now.has(parent) else sk.get_bone_global_pose(parent))
		var local := parent_world.affine_inverse() * world
		sk.set_bone_pose_position(bone, local.origin)
		sk.set_bone_pose_rotation(bone, local.basis.get_rotation_quaternion())
