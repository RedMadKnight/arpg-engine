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
##
## A ragdoll's joints (its Appearance's constraints, drop_bones `joints`) hold its pieces together,
## solved each step after the pieces move (positions first, then their speeds from how far the joints
## moved them): every joint holds its two anchor points together; a weld and a breakable also hold the
## two pieces' turn as it was; a ragdoll joint keeps the child within its cone and twist, a hinge turns
## about its axis between its limits. A breakable joint breaks when it has to pull harder than its
## strength (impulse: mass times speed); joint friction slows the pieces turning against each other. A
## bone with no body (no shape of mass: the dummy anchor of a breakable) holds its end where it stands.

const GRAVITY := 80.0      # game units a second squared (ours, as the traps' falls; the .phy has none)
const BOUNCE := 0.25       # of the speed into the floor, back out (without a .phy)
const SLIDE := 0.45        # of the speed along the floor kept at a landing (without a .phy)
const TICKS := 60.0        # the game's simulation rate: the .phy's per-tick values times this
const REST_SPEED := 2.0    # slower than this into the floor: it rests
const FALL_GONE := 40.0    # game units below its start a body with no floor under it at all is gone
const STEP := 1.0 / 60.0   # the longest step a frame is cut into
const LOST := 600.0        # game units below its start a body is gone whatever is under it
const ITERATIONS := 4       # joint solving passes a step (without a .phy)
const SKIN := 0.1          # game units: a body lies this far over what holds it, its way is tested from there

signal fell(at: Vector3, speed: float)  # a body's first landing (game space; units a second downward)

var main: Node             # walk_map, and the space the pieces stand in (the walker's parent)
var space: Node3D          # game space
var bodies: Array = []     # the moving and resting bodies (Dictionary each)
var surfaces := {}         # its piece's id -> {piece, keys (Dictionary Vector2i -> true), top, standing}
var surfaces_at := {}      # walk-map square -> the surfaces that hold it, in their order (each step of each bone asks)
var jointed: Array = []    # the bone groups with joints
var world_body: StaticBody3D  # the scenes' collision, in game space
const WORLD_LAYER := 1 << 19  # its own collision layer: nothing else of ours collides
const FLOOR_SLOPE := 0.5      # a normal pointing up at least this much is floor, else wall


## A body's behaviour from a .phy (D3Game.physics_info), or the defaults when `phy` is empty.
static func material(phy: Dictionary) -> Dictionary:
	if phy.is_empty():
		return {"gravity": true, "bounce": BOUNCE, "slide": SLIDE, "damp": 0.0, "spin_damp": 0.0, "lift": 0.0,
				"iterations": ITERATIONS}
	var flags := int(phy.get("flags", 0))
	return {"gravity": flags & 4 != 0,  # bit 2: affected by gravity
			"bounce": clampf(float(phy.get("restitution", 0.0)), 0.0, 1.0),
			"slide": clampf(1.0 - float(phy.get("friction", 0.3)), 0.0, 1.0),
			"damp": float(phy.get("linear_damping", 0.0)),
			"spin_damp": float(phy.get("angular_damping", 0.0)),
			"lift": float(phy.get("air_buoyancy", 0.0)) * TICKS * TICKS,  # per tick squared
			"iterations": maxi(1, int(phy.get("iterations", ITERATIONS)))}


func clear() -> void:
	for b: Dictionary in bodies:
		if b.has("group"):
			_let_go(b["group"])
	bodies.clear()
	surfaces.clear()
	surfaces_at.clear()
	jointed.clear()
	if is_instance_valid(world_body):
		world_body.queue_free()
	world_body = null


## The scenes' collision as the world's floor and walls, under `parent` (a node in game space): `pieces`
## [transform, mesh name, triangles (three points each, in the mesh's own space)], one per placed scene.
## A mesh is made a shape once and placed by each scene's transform, not copied point by point: the
## Bogs' million triangles as one shape took seconds to build.
func set_world_collision(pieces: Array, parent: Node3D) -> void:
	if is_instance_valid(world_body):
		world_body.queue_free()
	world_body = null
	var body := StaticBody3D.new()
	body.name = "PhysicsWorld"
	body.collision_layer = WORLD_LAYER
	body.collision_mask = 0
	var shapes := {}  # mesh name -> its shape
	for p: Array in pieces:
		var tris: PackedVector3Array = p[2]
		if tris.size() < 3:
			continue
		if not shapes.has(p[1]):
			var shape := ConcavePolygonShape3D.new()
			shape.backface_collision = true
			shape.set_faces(tris)
			shapes[p[1]] = shape
		var holder := CollisionShape3D.new()
		holder.shape = shapes[p[1]]
		holder.transform = p[0]
		body.add_child(holder)
	if shapes.is_empty():
		body.free()
		return
	world_body = body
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
	var s := {"piece": piece, "keys": set, "top": top, "standing": true}
	if not surfaces.has(piece.get_instance_id()):
		surfaces[piece.get_instance_id()] = s
	for k: Vector2i in set:
		if not surfaces_at.has(k):
			surfaces_at[k] = []
		surfaces_at[k].append(s)


func surface_of(piece: Node3D) -> Dictionary:
	return surfaces.get(piece.get_instance_id(), {})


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
	for s: Dictionary in surfaces_at.get(key, []):
		if s["standing"] and float(s["top"]) <= top + 0.5:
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
	for s: Dictionary in surfaces_at.get(key, []):
		if not s["standing"]:
			return NAN
	return wm.height_at(p) if wm != null else NAN


func _surface_at(p: Vector3) -> Variant:
	if surfaces_at.is_empty():
		return null
	var wm: WalkMap = main.get("walk_map")
	if wm == null:
		return null
	var key := wm.cell_of(p)
	for s: Dictionary in surfaces_at.get(key, []):
		if s["standing"]:
			return s
	return null


## Whether `p` is in the world's collision where ground gave way: the scene's collision keeps floors
## there that broke (Cain's bridge has two), so under it nothing holds; what falls there is gone.
func _gone_at(p: Vector3) -> bool:
	if surfaces_at.is_empty():
		return false
	var wm: WalkMap = main.get("walk_map")
	if wm == null:
		return false
	var key := wm.cell_of(p)
	for s: Dictionary in surfaces_at.get(key, []):
		if not s["standing"] and p.z <= float(s["top"]) + 1.0:
			return true
	return false


## Whether ground that was there gave way under `p` (a body dying there falls).
func gave_way_under(p: Vector3) -> bool:
	var wm: WalkMap = main.get("walk_map")
	if wm == null:
		return false
	var key := wm.cell_of(p)
	for s: Dictionary in surfaces_at.get(key, []):
		if not s["standing"]:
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
			"v": velocity, "spin": spin, "turn": Basis.IDENTITY, "basis0": node.basis, "centre": centre, "low": low,
			"start_z": at.z, "landed": landed, "gone": gone, "rested": rested, "resting": false, "on": null,
			"hit": false, "mat": mat if not mat.is_empty() else material({})})


## Lets bones of a skeleton go, each {bone, velocity, spin} (game units), and where the ragdoll has
## them its shape's "centre" (bone space) and "low" (game units; else `low`); "wait": seconds it
## holds before it goes (a crack running through ground that gives way). The bones not listed
## keep their poses; listed ones are written parents first, so a child flies on its own. `landed(at)`
## is called at each bone's first landing; `mat` as material(). A part's "mass" and "reach" (game
## units, how far its mass spreads: its turning) weigh it against the others its joints pull.
## `joints`: {type (0 hinge, 1 ragdoll, 2 ball, 3 weld, 4 breakable), a, b (bones), anchor_a, anchor_b
## (the joint in each bone's space), frame_a, frame_b (its turn in each), axis (its twist or hinge axis,
## joint space), cone, twist_low, twist_high, hinge_low, hinge_high (radians), friction, strength}.
## `touched(material, impulse, at)`: at each bone's first contact, its part's "material" (its shape's), its mass times
## the speed it came down at over 60 (a contact's impulse as the files give it).
func drop_bones(sk: Skeleton3D, parts: Array, low := 0.25, landed := Callable(), mat := {}, joints := [],
		touched := Callable()) -> void:
	var to_game := to_game_of(sk)
	var group := {"sk": sk, "bodies": [], "by_bone": {}, "joints": [], "to_game": to_game, "left": GROUP_MOST,
			"iterations": int((mat if not mat.is_empty() else material({}))["iterations"])}
	parts.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
		return _depth(sk, int(x["bone"])) < _depth(sk, int(y["bone"])))
	for p: Dictionary in parts:
		var pose := sk.get_bone_global_pose(int(p["bone"]))
		var centre: Vector3 = p.get("centre", Vector3.ZERO)
		var at: Vector3 = to_game * (pose * centre)
		var b := {"sk": sk, "group": group, "bone": int(p["bone"]), "to_game": to_game,
				"from_game": to_game.affine_inverse(), "at": at, "v": p["velocity"],
				"spin": _into(to_game.affine_inverse().basis, p["spin"]),  # turns in the skeleton's space
				"turn": Basis.IDENTITY, "basis0": pose.basis, "centre": centre, "low": float(p.get("low", low)),
				"mass": maxf(float(p.get("mass", 1.0)), 0.001), "reach": maxf(float(p.get("reach", p.get("low", low))), 0.1),
				"dx": Vector3.ZERO, "dturn": Vector3.ZERO,
				"start_z": at.z, "landed": landed, "gone": Callable(), "rested": Callable(), "resting": false,
				"on": null, "hit": false, "mat": mat if not mat.is_empty() else material({}),
				"wait": float(p.get("wait", 0.0)), "explosion": float(p.get("explosion", 1.0)),
				"partial": bool(p.get("partial", false)), "material": int(p.get("material", 0)), "touched": touched}
		(group["bodies"] as Array).append(b)
		group["by_bone"][int(p["bone"])] = b
		bodies.append(b)
	for j: Dictionary in joints:
		var held := j.duplicate()
		held["rel0"] = _orient(group, int(j["a"])).inverse() * _orient(group, int(j["b"]))  # welded as they stand
		held["perp"] = _perpendicular(j.get("axis", Vector3.RIGHT))
		(group["joints"] as Array).append(held)
	if not (group["joints"] as Array).is_empty():
		jointed.append(group)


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


## An explosion (D3Game.explosion_info) at `centre` (game space) pushes the bodies still moving or
## lying on something that may give way (those on the ground for good are let be): by impulse(), times
## a ragdoll bone's explosion factor (its actor's, drop_bones "explosion"); one blast changes a bone's
## speed by at most BLAST_MOST (BLAST_MOST_PARTIAL for a partial ragdoll). A "melee" explosion pushes a
## full ragdoll only once (the first melee blast after it falls), never a partial one or a loose body
## (drop). Each body is pushed with its chance; one lasting `duration` pushes again every tick until
## then (each tick its chance again; the cap is per tick, ours) (braki 69).
const BLAST_MOST := 50.0          # game units a second
const BLAST_MOST_PARTIAL := 20.0
var blasts: Array = []
signal blasted(x: Dictionary)  # each blast, each tick it pushes (critters die by it, braki 79)


func explode(centre: Vector3, info: Dictionary, frame := Basis.IDENTITY) -> void:
	if info.is_empty():
		return
	var dir: Vector3 = info.get("direction", Vector3.ZERO)
	if int(info.get("type", 0)) == 1:
		dir = frame * dir
	blasts.append({"centre": centre, "info": info, "dir": dir.normalized() if dir.length() > 0.0001 else Vector3.ZERO,
			"left": float(info.get("duration", 0.0)), "once": float(info.get("duration", 0.0)) <= 0.0})


## The speed change (game units a second, one tick's) an explosion blast (explode's) gives at `at`
## (game space), before the chance and the target's own factor: inside its radius fully, fading to
## nothing over its falloff past it. Radial ones push away from the centre (towards it when the speed
## is below 0), their direction added as a bias; the others along their direction, in the source's
## turn or the world's, a zero one counting as radial. A random scale in [scale, scale + scale_delta]
## each time. ZERO beyond its reach. The one impulse ragdolls and critters (blasted: main's
## _blast_critters) take.
func impulse(x: Dictionary, at: Vector3) -> Vector3:
	var info: Dictionary = x["info"]
	var radius := float(info.get("radius", 0.0))
	var falloff := float(info.get("falloff", 0.0))
	var speed := float(info.get("speed", 0.0))
	var radial := int(info.get("type", 0)) == 0 or (x["dir"] as Vector3) == Vector3.ZERO
	var away: Vector3 = at - (x["centre"] as Vector3)
	var d := away.length()
	if d > radius + falloff:
		return Vector3.ZERO
	var strength := 1.0 if d <= radius or falloff <= 0.0 else 1.0 - (d - radius) / falloff
	var way: Vector3 = (away.normalized() if d > 0.0001 else Vector3(0, 0, 1)) * signf(speed) + (x["dir"] as Vector3) \
			if radial else x["dir"]
	var scale := float(info.get("scale", 1.0)) + randf() * float(info.get("scale_delta", 0.0))
	return way.normalized() * absf(speed) * strength * scale


func _blast(x: Dictionary, ticks: float) -> void:
	var info: Dictionary = x["info"]
	var melee := bool(info.get("melee", false))
	var pushed := {}  # the ragdolls (their skeletons' ids) a melee blast pushed now: each only once
	for b: Dictionary in bodies:
		if b.get("done", false) or randf() > float(info.get("chance", 1.0)):
			continue
		if b.has("sk") and not is_instance_valid(b["sk"]):
			continue
		if melee and (not b.has("sk") or bool(b.get("partial", false)) \
				or (bool((b["group"] as Dictionary).get("melee_hit", false)) and not pushed.has((b["sk"] as Object).get_instance_id()))):
			continue
		var dv := impulse(x, b["at"]) * float(b.get("explosion", 1.0)) * ticks
		if dv == Vector3.ZERO:
			continue
		if b.has("sk"):  # a ragdoll bone (a loose body is not held back)
			dv = dv.limit_length(BLAST_MOST_PARTIAL if bool(b.get("partial", false)) else BLAST_MOST)
		if melee:
			(b["group"] as Dictionary)["melee_hit"] = true
			pushed[(b["sk"] as Object).get_instance_id()] = true
		b["v"] = (b["v"] as Vector3) + dv
		b["resting"] = false


func _physics_process(delta: float) -> void:
	for x: Dictionary in blasts:
		_blast(x, 1.0 if x["once"] else minf(delta, 0.1) * TICKS)
		blasted.emit(x)
		x["left"] = float(x["left"]) - delta
	blasts = blasts.filter(func(x: Dictionary) -> bool: return not x["once"] and float(x["left"]) > 0.0)
	if bodies.is_empty():
		return
	var left := minf(delta, 0.1)  # the physics frame: the world's collision may be asked now
	# even steps: a frame cut by STEP could leave a rest of no length (a doubled game speed), and the way the
	# joints moved a bone over so short a time was a speed without end, its place no number at all
	var steps := steps_of(left)
	var dt := left / maxi(steps, 1)
	for n in steps:
		for b: Dictionary in bodies:
			if not b["resting"]:
				_step(b, dt)
		for g: Dictionary in jointed:
			_solve(g, dt)
	_still_groups(delta)
	var groups := {}
	var keep: Array = []
	for b: Dictionary in bodies:
		if b.has("sk"):
			if is_instance_valid(b["sk"]) and b.has("group"):
				groups[(b["sk"] as Object).get_instance_id()] = b["group"]  # (the group holds its bodies: no key)
		elif is_instance_valid(b["node"]):
			_write_node(b)
		if b.has("sk") and not is_instance_valid(b["sk"]) or not b.has("sk") and not is_instance_valid(b["node"]):
			if b.has("group"):
				_let_go(b["group"])
			continue
		if b.get("done", false):
			continue
		keep.append(b)
	for g: Dictionary in groups.values():
		_write_bones(g)
		if (g["bodies"] as Array).all(func(b: Dictionary) -> bool: return b.get("done", false)):
			_let_go(g)
	bodies = keep
	jointed = jointed.filter(func(g: Dictionary) -> bool:
		return is_instance_valid(g["sk"]) and (g["bodies"] as Array).any(func(b: Dictionary) -> bool: return not b.get("done", false)))


## A body of bones (a ragdoll) lies still for good once all its bones rest, or GROUP_MOST seconds after
## it fell whatever they do (ours: its joints kept nudging resting bones awake, and every body that ever
## fell was solved and written into its skeleton each frame, the game slower with every kill): its
## bones done, written once more as they lie.
const GROUP_MOST := 4.0
func _still_groups(delta: float) -> void:
	var seen := {}
	for b: Dictionary in bodies:
		if not b.has("group") or b.get("done", false):
			continue
		var g: Dictionary = b["group"]
		if not is_instance_valid(g["sk"]):
			continue
		var id := (g["sk"] as Object).get_instance_id()
		if seen.has(id):
			continue
		seen[id] = true
		g["left"] = float(g.get("left", GROUP_MOST)) - delta
		var still := float(g["left"]) <= 0.0 or (g["bodies"] as Array).all(func(x: Dictionary) -> bool:
				return x.get("done", false) or x["resting"])
		if still:
			for x: Dictionary in g["bodies"]:
				x["done"] = true
				x["resting"] = true


## The steps a frame of `delta` seconds is cut into, none longer than STEP (by more than a rounding).
static func steps_of(delta: float) -> int:
	return ceili(delta / STEP - 0.01) if delta > 0.0001 else 0


func _step(b: Dictionary, dt: float) -> void:
	if not (b["at"] as Vector3).is_finite() or not (b["v"] as Vector3).is_finite():
		b["done"] = true  # no place: a ray from there would try every triangle of the world, every step
		b["resting"] = true
		return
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
	var sp: Vector3 = b["spin"]
	if sp.length() > 0.00001:
		b["turn"] = (Basis(sp.normalized(), sp.length() * dt) * (b["turn"] as Basis)).orthonormalized()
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
		b["floor_z"] = floor
		if not b["hit"]:
			b["hit"] = true
			fell.emit(at, -v.z)
			if b.has("touched") and (b["touched"] as Callable).is_valid():
				(b["touched"] as Callable).call(int(b["material"]), float(b.get("mass", 1.0)) * -v.z / 60.0, at)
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
	return (b["turn"] as Basis) * (b["basis0"] as Basis)


# --- joints ---

## The body of a bone of the group, null where it has none or it is down for good (it holds then).
func _end(g: Dictionary, bone: int) -> Variant:
	var b: Variant = (g["by_bone"] as Dictionary).get(bone, null)
	return b if b != null and not b.get("done", false) else null


## A point in a bone's space, now, in game space.
func _anchor(g: Dictionary, bone: int, local: Vector3) -> Vector3:
	var b: Variant = (g["by_bone"] as Dictionary).get(bone, null)
	if b != null:
		var to_game: Transform3D = b["to_game"]
		return (b["at"] as Vector3) + to_game.basis * (_turn(b) * (local - (b["centre"] as Vector3)))
	var sk: Skeleton3D = g["sk"]
	return (g["to_game"] as Transform3D) * (sk.get_bone_global_pose(bone) * local)


## A bone's turn now, in game space (no scale).
func _orient(g: Dictionary, bone: int) -> Basis:
	var b: Variant = (g["by_bone"] as Dictionary).get(bone, null)
	var to_game: Transform3D = g["to_game"]
	if b != null:
		return (to_game.basis * _turn(b)).orthonormalized()
	return (to_game.basis * (g["sk"] as Skeleton3D).get_bone_global_pose(bone).basis).orthonormalized()


static func _perpendicular(axis: Vector3) -> Vector3:
	var other := Vector3.UP if absf(axis.normalized().dot(Vector3.UP)) < 0.9 else Vector3.RIGHT
	return axis.cross(other).normalized()


func _inv_mass(b: Variant) -> float:
	return 0.0 if b == null else 1.0 / float(b["mass"])


func _inv_turn(b: Variant) -> float:  # a ball's: its mass spread `reach` from its centre
	return 0.0 if b == null else 1.0 / (float(b["mass"]) * float(b["reach"]) * float(b["reach"]))


## Moves a body by `dx` and turns it by `rot` (both game space: rot an axis times an angle).
func _shift(b: Variant, dx: Vector3, rot: Vector3) -> void:
	if b == null:
		return
	b["at"] = (b["at"] as Vector3) + dx
	b["dx"] = (b["dx"] as Vector3) + dx
	var angle := rot.length()
	if angle > 0.000001:
		var r := _into((b["from_game"] as Transform3D).basis, rot)
		b["turn"] = (Basis(r.normalized(), angle) * (b["turn"] as Basis)).orthonormalized()
		b["dturn"] = (b["dturn"] as Vector3) + r


## Turns a and b against each other by `rot` (game space; b turns by it, a by its opposite) in
## the share of how easily each turns.
func _turn_apart(a: Variant, b: Variant, rot: Vector3) -> float:
	var wa := _inv_turn(a)
	var wb := _inv_turn(b)
	if wa + wb <= 0.0:
		return 0.0
	_shift(a, Vector3.ZERO, -rot * wa / (wa + wb))
	_shift(b, Vector3.ZERO, rot * wb / (wa + wb))
	return rot.length() / (wa + wb)


## The rotation (axis times angle, -PI..PI) that takes `from` to `to`.
static func _rotation_between(from: Basis, to: Basis) -> Vector3:
	var q := Quaternion((to * from.inverse()).orthonormalized())
	var angle := q.get_angle()
	if angle < 0.000001:
		return Vector3.ZERO
	if angle > PI:
		angle -= TAU
	return q.get_axis() * angle


## The angle b's `perp` stands turned from a's about `axis` (all game space).
static func _twist(axis: Vector3, pa: Vector3, pb: Vector3) -> float:
	return atan2(axis.dot(pa.cross(pb)), pa.dot(pb))


## The joints solved by the native module (D3Ragdoll) when it has it, the script's own otherwise: the same
## steps in the same order.
var native := true
## One for each body, kept with it (it keeps what does not change).
func _ragdoll(g: Dictionary) -> Object:
	if native and not g.has("solver") and ClassDB.class_has_method(&"D3Ragdoll", &"write"):
		g["solver"] = ClassDB.instantiate(&"D3Ragdoll")
	return g.get("solver") if native else null


## A body of bones that lies for good (or is gone) is let go of: it and its bones hold each other, and what
## a fight's dead were counted with stayed in memory till the game ended.
func _let_go(g: Dictionary) -> void:
	for b: Dictionary in g["bodies"]:
		b.erase("group")
	g.erase("solver")


func _solve(g: Dictionary, dt: float) -> void:
	var solver := _ragdoll(g)
	if solver != null:
		solver.call("solve", g, dt)
		return
	var live: Array = (g["joints"] as Array).filter(func(j: Dictionary) -> bool: return not j.get("broken", false))
	for j: Dictionary in live:
		j["pull"] = 0.0
	for pass_no in int(g["iterations"]):
		for j: Dictionary in live:
			var a: Variant = _end(g, int(j["a"]))
			var b: Variant = _end(g, int(j["b"]))
			if a == null and b == null:
				continue
			# the two anchors together
			var pa := _anchor(g, int(j["a"]), j["anchor_a"])
			var pb := _anchor(g, int(j["b"]), j["anchor_b"])
			var d := pb - pa
			var gap := d.length()
			if gap > 0.0001:
				var n := d / gap
				var ra := pa - ((a["at"] as Vector3) if a != null else pa)
				var rb := pb - ((b["at"] as Vector3) if b != null else pb)
				var w := _inv_mass(a) + _inv_turn(a) * ra.cross(n).length_squared() \
						+ _inv_mass(b) + _inv_turn(b) * rb.cross(n).length_squared()
				if w > 0.0:
					var push := n * (gap / w)
					_shift(a, push * _inv_mass(a), ra.cross(push) * _inv_turn(a))
					_shift(b, -push * _inv_mass(b), -rb.cross(push) * _inv_turn(b))
					j["pull"] = float(j["pull"]) + gap / w
			# their turns
			var ra_turn := _orient(g, int(j["a"]))
			var rb_turn := _orient(g, int(j["b"]))
			var type := int(j["type"])
			var ja := ra_turn * (j["frame_a"] as Basis)
			var jb := rb_turn * (j["frame_b"] as Basis)
			var axis: Vector3 = j.get("axis", Vector3.RIGHT)
			var ta := ja * axis
			var tb := jb * axis
			match type:
				3, 4:  # weld, breakable: as they stood
					var off := _rotation_between(rb_turn, ra_turn * (j["rel0"] as Basis))
					j["pull"] = float(j["pull"]) + _turn_apart(a, b, off) / (float(a["reach"]) if a != null else float(b["reach"]))
				1:  # ragdoll: within the cone, then the twist
					var swing := acos(clampf(ta.dot(tb), -1.0, 1.0))
					if swing > float(j["cone"]):
						var about := tb.cross(ta)
						if about.length() > 0.000001:
							_turn_apart(a, b, about.normalized() * (swing - float(j["cone"])))
					_limit_twist(g, j, a, b, float(j["twist_low"]), float(j["twist_high"]))
				0:  # hinge: on its axis, between its limits
					var about := tb.cross(ta)
					if about.length() > 0.000001:
						_turn_apart(a, b, about.normalized() * acos(clampf(ta.dot(tb), -1.0, 1.0)))
					_limit_twist(g, j, a, b, float(j["hinge_low"]), float(j["hinge_high"]))
		if pass_no == 0:
			for j: Dictionary in live:
				if int(j["type"]) == 4 and float(j["pull"]) / dt > float(j.get("strength", 0.0)):
					j["broken"] = true  # pulled harder than it holds
	# the speeds: what the joints moved, and their friction
	for b: Dictionary in g["bodies"]:
		if b.get("done", false):
			continue
		var dx: Vector3 = b["dx"]
		if dx.length_squared() > 0.0 or (b["dturn"] as Vector3).length_squared() > 0.0:
			b["v"] = (b["v"] as Vector3) + dx / dt
			b["spin"] = (b["spin"] as Vector3) + (b["dturn"] as Vector3) / dt
			if b.has("floor_z") and (b["at"] as Vector3).z - float(b["low"]) < float(b["floor_z"]):
				b["at"] = Vector3((b["at"] as Vector3).x, (b["at"] as Vector3).y, float(b["floor_z"]) + float(b["low"]) + SKIN * 0.5)
				b["v"] = Vector3((b["v"] as Vector3).x, (b["v"] as Vector3).y, maxf((b["v"] as Vector3).z, 0.0))
			if b["resting"] and dx.length() > 0.01:
				b["resting"] = false  # a joint pulls it on
		b["dx"] = Vector3.ZERO
		b["dturn"] = Vector3.ZERO
	for j: Dictionary in live:
		if j.get("broken", false):
			continue
		var a: Variant = _end(g, int(j["a"]))
		var b: Variant = _end(g, int(j["b"]))
		var wa := _inv_turn(a)
		var wb := _inv_turn(b)
		if wa + wb <= 0.0:
			continue
		var rel := ((b["spin"] as Vector3) if b != null else Vector3.ZERO) - ((a["spin"] as Vector3) if a != null else Vector3.ZERO)
		var slow := clampf(float(j.get("friction", 0.0)) * dt, 0.0, 0.5)
		if a != null:
			a["spin"] = (a["spin"] as Vector3) + rel * slow * wa / (wa + wb)
		if b != null:
			b["spin"] = (b["spin"] as Vector3) - rel * slow * wb / (wa + wb)


## Keeps b's turn about the joint's axis (from a's) between `low` and `high`.
func _limit_twist(g: Dictionary, j: Dictionary, a: Variant, b: Variant, low: float, high: float) -> void:
	if low > high:
		return
	var ja := _orient(g, int(j["a"])) * (j["frame_a"] as Basis)
	var jb := _orient(g, int(j["b"])) * (j["frame_b"] as Basis)
	var axis := ja * (j.get("axis", Vector3.RIGHT) as Vector3)
	var perp: Vector3 = j["perp"]
	var pb := jb * perp
	pb = (pb - axis * axis.dot(pb)).normalized()  # its swing taken out
	var angle := _twist(axis, ja * perp, pb)
	var held := clampf(angle, low, high)
	if absf(angle - held) > 0.0001:
		_turn_apart(a, b, axis * (held - angle))


func _write_node(b: Dictionary) -> void:
	var node: Node3D = b["node"]
	var basis := _turn(b)
	var at_parent: Vector3 = (b["from_game"] as Transform3D) * (b["at"] as Vector3)
	node.basis = basis
	node.position = at_parent - basis * (b["centre"] as Vector3)


func _write_bones(group: Dictionary) -> void:
	var solver := _ragdoll(group)
	if solver != null:
		solver.call("write", group)
		return
	var sk: Skeleton3D = group["sk"]
	var now := {}
	for b: Dictionary in group["bodies"]:
		if not (b["at"] as Vector3).is_finite() or not (b["turn"] as Basis).is_finite():
			continue
		var bone := int(b["bone"])
		var basis := _turn(b)
		var world := Transform3D(basis, (b["from_game"] as Transform3D) * (b["at"] as Vector3) - basis * (b["centre"] as Vector3))
		now[bone] = world
		var parent := sk.get_bone_parent(bone)
		var parent_world: Transform3D = Transform3D.IDENTITY if parent < 0 \
				else (now[parent] if now.has(parent) else sk.get_bone_global_pose(parent))
		if is_zero_approx(parent_world.basis.determinant()) or is_zero_approx(world.basis.determinant()):
			continue  # a part its animation has shrunk to nothing: not seen, and no turn to undo
		var local := parent_world.affine_inverse() * world
		sk.set_bone_pose_position(bone, local.origin)
		sk.set_bone_pose_rotation(bone, local.basis.get_rotation_quaternion())
