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
## The floor and the walls are the scenes' own collision meshes (PhysMesh .phm, set_world_collision),
## else the walk map's ground: a body's way each step is a ray against them; one that hits a slope
## lands, one that hits a wall bounces off it.
##
## A body moves one of: a node (its position in its parent, game units through the parent's scale),
## or a bone of a skeleton (its pose; the bones of one skeleton are written parents first).
##
## How a body behaves is the game's own where the data has it: an actor's Physics\*.phy (material():
## gravity on or off, friction, restitution, linear and angular damping, air buoyancy) and, for a
## ragdoll, each bone's collision shape in its Appearance (the point that moves is the shape's centre,
## its height above its lowest point the shape's); without them the defaults below.

const GRAVITY := 80.0      # game units a second squared (ours, as the traps' falls; the .phy has none)
const BOUNCE := 0.25       # of the speed into the floor, back out (without a .phy)
const SLIDE := 0.45        # of the speed along the floor kept at a landing (without a .phy)
const TICKS := 60.0        # the game's simulation rate: the .phy's per-tick values times this
const REST_SPEED := 2.0    # slower than this into the floor: it rests
const FALL_GONE := 40.0    # game units below its start a body with no floor under it at all is gone
const STEP := 1.0 / 60.0   # the longest step a frame is cut into
const LOST := 600.0        # game units below its start a body is gone whatever is under it
const SKIN := 0.1          # game units: a body lies this far over what holds it, its way is tested from there

var main: Node             # walk_map, and the space the pieces stand in (the walker's parent)
var space: Node3D          # game space
var bodies: Array = []     # the moving and resting bodies (Dictionary each)
var surfaces: Array = []   # {piece, keys (Dictionary Vector2i -> true), top, standing}
var world_body: StaticBody3D  # the scenes' collision, in game space
const WORLD_LAYER := 1 << 19  # its own collision layer: nothing else of ours collides
const FLOOR_SLOPE := 0.5      # a normal pointing up at least this much is floor, else wall


## A body's behaviour from a .phy (D3Game.physics_info), or the defaults when `phy` is empty.
static func material(phy: Dictionary) -> Dictionary:
	if phy.is_empty():
		return {"gravity": true, "bounce": BOUNCE, "slide": SLIDE, "damp": 0.0, "spin_damp": 0.0, "lift": 0.0}
	var flags := int(phy.get("flags", 0))
	return {"gravity": flags & 4 != 0,  # bit 2: affected by gravity
			"bounce": clampf(float(phy.get("restitution", 0.0)), 0.0, 1.0),
			"slide": clampf(1.0 - float(phy.get("friction", 0.3)), 0.0, 1.0),
			"damp": float(phy.get("linear_damping", 0.0)),
			"spin_damp": float(phy.get("angular_damping", 0.0)),
			"lift": float(phy.get("air_buoyancy", 0.0)) * TICKS * TICKS}  # per tick squared


func clear() -> void:
	bodies.clear()
	surfaces.clear()
	if is_instance_valid(world_body):
		world_body.queue_free()
	world_body = null


## The scenes' collision triangles (game space, three points each) as the world's floor and walls,
## under `parent` (a node in game space).
func set_world_collision(triangles: PackedVector3Array, parent: Node3D) -> void:
	if is_instance_valid(world_body):
		world_body.queue_free()
	world_body = null
	if triangles.size() < 3:
		return
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(triangles)
	var holder := CollisionShape3D.new()
	holder.shape = shape
	world_body = StaticBody3D.new()
	world_body.name = "PhysicsWorld"
	world_body.collision_layer = WORLD_LAYER
	world_body.collision_mask = 0
	world_body.add_child(holder)
	parent.add_child(world_body)
	space = parent


## The first hit of the world's collision from `from` to `to` (game space): {position, normal} in
## game space, or empty.
func ray(from: Vector3, to: Vector3) -> Dictionary:
	if not is_instance_valid(world_body) or not world_body.is_inside_tree():
		return {}
	var xf := world_body.get_parent_node_3d().global_transform
	var q := PhysicsRayQueryParameters3D.create(xf * from, xf * to, WORLD_LAYER)
	q.hit_back_faces = true
	var hit := world_body.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return {}
	var inv := xf.affine_inverse()
	return {"position": inv * (hit["position"] as Vector3), "normal": (inv.basis * (hit["normal"] as Vector3)).normalized()}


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


## The floor under game point `p` (at or below `z`, p's own height when INF), or NAN where there is
## none: a standing surface, else the world's collision, else the walk map.
func floor_at(p: Vector3, z := INF) -> float:
	var wm: WalkMap = main.get("walk_map")
	var key := wm.cell_of(p) if wm != null else Vector2i.ZERO
	var top := p.z if z == INF else z
	for s: Dictionary in surfaces:
		if s["standing"] and (s["keys"] as Dictionary).has(key) and float(s["top"]) <= top + 0.5:
			return float(s["top"])
	if is_instance_valid(world_body):
		var from := Vector3(p.x, p.y, top + 0.5)
		for i in 8:
			var hit := ray(from, Vector3(p.x, p.y, top - 400.0))
			if hit.is_empty():
				return NAN
			if not _gone_at(hit["position"]):
				return (hit["position"] as Vector3).z
			from = (hit["position"] as Vector3) - Vector3(0, 0, 0.05)  # ground that gave way: on down
		return NAN
	for s: Dictionary in surfaces:
		if not s["standing"] and (s["keys"] as Dictionary).has(key):
			return NAN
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


## Whether `p` is in the world's collision where ground gave way: the scene's collision keeps floors
## there that broke (Cain's bridge has two), so under it nothing holds; what falls there is gone.
func _gone_at(p: Vector3) -> bool:
	var wm: WalkMap = main.get("walk_map")
	if wm == null:
		return false
	var key := wm.cell_of(p)
	for s: Dictionary in surfaces:
		if not s["standing"] and (s["keys"] as Dictionary).has(key) and p.z <= float(s["top"]) + 1.0:
			return true
	return false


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
## first landing, `gone()` when it fell away (it is hidden then), `rested()` when it lies still for good.
func drop(node: Node3D, velocity := Vector3.ZERO, spin := Vector3.ZERO, low := 0.0, centre := Vector3.ZERO,
		landed := Callable(), gone := Callable(), rested := Callable(), mat := {}) -> void:
	var to_game := to_game_of(node.get_parent() as Node3D)
	var at: Vector3 = to_game * (node.transform * centre)
	bodies.append({"node": node, "to_game": to_game, "from_game": to_game.affine_inverse(), "at": at,
			"v": velocity, "spin": spin, "angle": 0.0, "basis0": node.basis, "centre": centre, "low": low,
			"start_z": at.z, "landed": landed, "gone": gone, "rested": rested, "resting": false, "on": null,
			"hit": false, "mat": mat if not mat.is_empty() else material({})})


## Lets bones of a skeleton go, each {bone, velocity, spin} (game units), and where the ragdoll has
## them its shape's "centre" (bone space) and "low" (game units; else `low`); "wait": seconds it
## holds before it goes (a crack running through ground that gives way). The bones not listed
## keep their poses; listed ones are written parents first, so a child flies on its own. `landed(at)`
## is called at each bone's first landing; `mat` as material().
func drop_bones(sk: Skeleton3D, parts: Array, low := 0.25, landed := Callable(), mat := {}) -> void:
	var to_game := to_game_of(sk)
	var group := {"sk": sk, "bodies": []}
	parts.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
		return _depth(sk, int(x["bone"])) < _depth(sk, int(y["bone"])))
	for p: Dictionary in parts:
		var pose := sk.get_bone_global_pose(int(p["bone"]))
		var centre: Vector3 = p.get("centre", Vector3.ZERO)
		var at: Vector3 = to_game * (pose * centre)
		var b := {"sk": sk, "group": group, "bone": int(p["bone"]), "to_game": to_game,
				"from_game": to_game.affine_inverse(), "at": at, "v": p["velocity"],
				"spin": _into(to_game.affine_inverse().basis, p["spin"]),  # turns in the skeleton's space
				"angle": 0.0, "basis0": pose.basis, "centre": centre, "low": float(p.get("low", low)),
				"start_z": at.z, "landed": landed, "gone": Callable(), "rested": Callable(), "resting": false,
				"on": null, "hit": false, "mat": mat if not mat.is_empty() else material({}),
				"wait": float(p.get("wait", 0.0))}
		(group["bodies"] as Array).append(b)
		bodies.append(b)


## A game-space spin (axis times rate) in another space, its rate kept.
static func _into(basis: Basis, spin: Vector3) -> Vector3:
	var rate := spin.length()
	return (basis * spin).normalized() * rate if rate > 0.0 else spin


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


func _physics_process(delta: float) -> void:
	if bodies.is_empty():
		return
	var left := minf(delta, 0.1)  # the physics frame: the world's collision may be asked now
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
				groups[(b["sk"] as Object).get_instance_id()] = b["group"]  # (the group holds its bodies: no key)
		elif is_instance_valid(b["node"]):
			_write_node(b)
		if b.get("done", false):
			continue
		if b.has("sk") and not is_instance_valid(b["sk"]) or not b.has("sk") and not is_instance_valid(b["node"]):
			continue
		keep.append(b)
	for g: Dictionary in groups.values():
		_write_bones(g)
	bodies = keep


func _step(b: Dictionary, dt: float) -> void:
	if float(b.get("wait", 0.0)) > 0.0:
		b["wait"] = float(b["wait"]) - dt
		return
	var v: Vector3 = b["v"]
	var m: Dictionary = b["mat"]
	v.z += ((-GRAVITY if m["gravity"] else 0.0) + float(m["lift"])) * dt
	v *= maxf(0.0, 1.0 - float(m["damp"]) * dt)
	b["spin"] = (b["spin"] as Vector3) * maxf(0.0, 1.0 - float(m["spin_damp"]) * dt)
	var was: Vector3 = b["at"]
	var at: Vector3 = was + v * dt
	var low := float(b["low"])
	b["angle"] = float(b["angle"]) + (b["spin"] as Vector3).length() * dt
	var floor := NAN
	var wall := Vector3.ZERO
	var s: Variant = _surface_at(at)
	if s != null and at.z - low <= float(s["top"]) and was.z - low >= float(s["top"]) - 0.5:
		floor = float(s["top"])
	elif is_instance_valid(world_body):
		var hit := ray(was - Vector3(0, 0, low - SKIN), at - Vector3(0, 0, low))  # from a little above: not from on it
		if not hit.is_empty() and not _gone_at(hit["position"]):
			var n: Vector3 = hit["normal"]
			if n.z >= FLOOR_SLOPE:
				floor = (hit["position"] as Vector3).z
			else:
				wall = n  # a wall or a steep slope: it stops at it, a little out along its normal
				at = (hit["position"] as Vector3) + n * SKIN + Vector3(0, 0, low)
	else:
		var f := floor_at(at, was.z - low)
		if not is_nan(f) and at.z - low <= f:
			floor = f
	if wall != Vector3.ZERO and v.dot(wall) < 0.0:  # what went into it comes back a little; the rest slides along it
		v -= wall * (1.0 + float(m["bounce"])) * v.dot(wall)
		v *= lerpf(1.0, float(m["slide"]), 0.25)
	if not is_nan(floor) and v.z < 0.0:
		at.z = floor + low + SKIN * 0.5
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
				if (b["rested"] as Callable).is_valid():
					(b["rested"] as Callable).call()
		else:
			v = Vector3(v.x * float(m["slide"]), v.y * float(m["slide"]), -v.z * float(m["bounce"]))
			b["spin"] = (b["spin"] as Vector3) * float(m["slide"])
	elif at.z < float(b["start_z"]) - FALL_GONE and not _floor_below(b, at) \
			or at.z < float(b["start_z"]) - LOST:  # nothing at all under it (or it got through): gone
		b["done"] = true
		if b.has("node") and is_instance_valid(b["node"]):
			(b["node"] as Node3D).visible = false
		elif b.has("sk") and is_instance_valid(b["sk"]):
			(b["sk"] as Skeleton3D).set_bone_pose_scale(int(b["bone"]), Vector3.ONE * 0.0001)
		if (b["gone"] as Callable).is_valid():
			(b["gone"] as Callable).call()
	b["v"] = v
	b["at"] = at


## Whether there is any floor under it (asked once: then it falls until it lands).
func _floor_below(b: Dictionary, at: Vector3) -> bool:
	if not is_nan(floor_at(at)):
		b["over_floor"] = true
	return b.get("over_floor", false)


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
		var basis := _turn(b)
		var world := Transform3D(basis, (b["from_game"] as Transform3D) * (b["at"] as Vector3) - basis * (b["centre"] as Vector3))
		now[bone] = world
		var parent := sk.get_bone_parent(bone)
		var parent_world: Transform3D = Transform3D.IDENTITY if parent < 0 \
				else (now[parent] if now.has(parent) else sk.get_bone_global_pose(parent))
		var local := parent_world.affine_inverse() * world
		sk.set_bone_pose_position(bone, local.origin)
		sk.set_bone_pose_rotation(bone, local.basis.get_rotation_quaternion())
