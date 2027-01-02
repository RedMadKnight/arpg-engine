## A particle system whose particles are actors (kind 1: Tempest Rush's rush of air, its staff's glow,
## an orb's light; main.gd _particle_node): its actor shown as the particles that live at once: the spawn
## rate times a particle's life, 1 to MAX_COPIES (ours: the game sends out each one). Each copy is a
## particle of its own age, a particle's life apart: its opacity is the particle alpha curve at that age
## times the system's alpha at the system's own time, its size the particle's times the system's (PA10.1,
## PA10.3: a plague pool fades in and spreads; held at its first alpha, 0, it was never seen), and its glow materials' wipes move with that age (viewer/glow.gdshader): every
## part main.gd _glow_materials drew (a shape of light's or a projectile's, an effect shader map's FX part),
## whatever its blend.
## At each birth a copy draws, as d3sno says a particle does (70_particles.md PA10): its own r for its
## curves, its place in the emitter's shape (a ring in the radius range with a height in the height range,
## a sphere, a box between two corners) and moves by its position curves over its age. So the copies of
## Tempest Rush's rush of air stand at their own heights and their edges do not fall on one line
## (73_fx_shader_alphaMult_charge.md CH11).
## It moves by all the motion curves a card does (d3_particles.cpp step): along the world's or the system's
## axes, out from a cylinder's axis or the origin and round it (its launch velocities are for an actor with a
## rigid body only). It stands as its facing says, each frame anew (_faced); the spin about its orientation axis,
## a world one (its own random one when the file names none), shows with the facings UP and FULL_SCREEN only
## (_opis_particle_cards 1 and 5), and so does a random launch turn about its own x axis (flag bit 12); with flag
## bit 24 it stands by its middle, not its origin (ours: the middle of its meshes' box for the game's sphere).
## A burst (a system count at its start and no spawn rate: Fists of Thunder's wave of force, two
## particles at once and none after) is that many copies born together, each living one particle life
## and then gone, not born again. Each copy's size follows the particle scale curve over its age (the
## wave of force grows and fades; held at its first size it stood as a still dome).
extends Node3D

const MAX_COPIES := 4
const GLOW := preload("res://viewer/glow.gdshader")
const ParticleSystem := preload("res://viewer/particle_system.gd")
const FxLayers := preload("res://viewer/fx_layers.gd")

var life := 0.0                 # a particle's life in seconds; 0: lives as long as the system
var alpha_curve: Variant = null
var duration := 0.0             # the system's own length in seconds (a finite one's particles are not born again after it)
var infinite := true
var ended: Array = []           # per copy: whether it is gone for good
var time := 0.0
var materials: Array = []       # per copy: its glow ShaderMaterials
var curves: Dictionary = {}
var emitter := 1                # the emitter's shape code (PA10.5)
var births: Array = []          # per copy: [the age it was last born at, r, its place in the emitter]
var burst := false
var sizes: Array = []           # per copy: its scale at the particle scale's first node
var bases: Array = []           # per copy: how its actor stood in it
var states: Array = []          # per copy: its motion since its birth (_born)
var moves := false              # whether a curve moves or turns the copies beyond their position curves
var facing := 7                 # the file's nFacing
var spins := false              # whether a spin curve is above 0 anywhere
var flags := 0                  # the file's dwFlags
var middles: Array = []         # per copy: the middle of its meshes in its own space (flag bit 24)
const RANDOM_LAUNCH_SPIN := 1 << 12
const ABOUT_ITS_MIDDLE := 1 << 24
const SPINNING := [1, 8]        # UP, FULL_SCREEN: the facings that leave the orientation alone
const MOVING := ["motion_cartesian_vel",
		"motion_cartesian_acc", "motion_relative_cartesian_vel", "ext_motion_relative_cartesian_acc",
		"motion_cylinder_radial_vel", "motion_cylinder_angle_vel", "ext_motion_cylinder_radial_pos",
		"ext_motion_sphere_radial_vel", "ext_motion_sphere_radial_pos"]


## The number of copies for a system's curves (D3Game.particle_info "curves"), and the timing read from them.
func read(from: Dictionary, shape := 1, seconds := 0.0, endless := true, faces := 7, bits := 0) -> int:
	facing = faces
	flags = bits
	duration = seconds
	infinite = endless
	curves = from
	emitter = shape
	moves = MOVING.any(func(k: String) -> bool: return curves.has(k))
	spins = facing in SPINNING and ["ext_orientation_velocity", "ext_orientation_position"].any(func(k: String) -> bool:
		return ((curves.get(k, {}) as Dictionary).get("nodes", []) as Array).any(func(n: Array) -> bool:
			return maxf(float(n[1]), float(n[2])) > 1e-6))
	life = _first(curves.get("particle_duration"), 0.0)
	alpha_curve = curves.get("particle_alpha")
	var rate := _first(curves.get("system_spawn_rate"), 0.0)
	var count := _first(curves.get("system_count"), 0.0)
	burst = life > 0.0 and rate <= 0.0 and count >= 1.0
	if burst:
		return clampi(roundi(count), 1, MAX_COPIES)
	return clampi(roundi(rate * life), 1, MAX_COPIES) if life > 0.0 and rate > 0.0 else 1


## A curve's first node, between its min and max (the scalar curves held for the system's life).
static func _first(curve: Variant, default: float) -> float:
	return float(ParticleSystem.sample(curve, 0.0, 0.5, default))


## A system's curve at its time now: wrapped inside the curve's loop once past it (d3sno 70_particles.md PA10.1).
func _system(key: String, default: float) -> float:
	var curve: Variant = curves.get(key)
	if curve == null:
		return default
	var u := time / duration if duration > 0.0 else 0.0
	var loop: Vector2 = (curve as Dictionary).get("loop", Vector2(0, 1))
	if u > loop.y:
		u = loop.x + fmod(u - loop.x, loop.y - loop.x) if loop.y > loop.x else loop.y
	return float(ParticleSystem.sample(curve, u, 0.5, default))


func _init() -> void:
	set_meta("of_actors", true)  # particle_system.gd own_size


func _ready() -> void:
	for copy in get_children():
		var own: Array = []
		for mi: MeshInstance3D in copy.find_children("*", "MeshInstance3D", true, false):
			if mi.mesh != null:
				for s in mi.mesh.get_surface_count():
					var m := mi.get_surface_override_material(s) as ShaderMaterial
					if m != null and (m.shader == GLOW or m.has_meta("glow")):  # main.gd _glow_materials, any blend
						own.append(m)
		materials.append(own)
		births.append([INF, 0.5, Vector3.ZERO])
		ended.append(false)
		sizes.append((copy as Node3D).scale if copy is Node3D else Vector3.ONE)
		bases.append((copy as Node3D).basis.orthonormalized() if copy is Node3D and absf((copy as Node3D).basis.determinant()) > 1e-9 else Basis.IDENTITY)
		states.append({})
		radii.append(_radius_of(copy as Node3D) if copy is Node3D else 0.0)
		middles.append(_middle_of(copy as Node3D) if flags & ABOUT_ITS_MIDDLE and copy is Node3D else Vector3.ZERO)
	_process(0.0)
	for birth: Array in births:  # born anew with the first frame, once it stands where it was put
		birth[0] = INF


static func _middle_of(copy: Node3D) -> Vector3:
	return _box_of(copy).get_center()


static func _radius_of(copy: Node3D) -> float:
	var box := _box_of(copy)
	return box.get_center().length() + box.size.length() * 0.5


static func _box_of(copy: Node3D) -> AABB:
	var box := AABB()
	for mi: MeshInstance3D in copy.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		var at := Transform3D.IDENTITY
		var n: Node = mi
		while n != copy and n is Node3D:
			at = (n as Node3D).transform * at
			n = n.get_parent()
		var one := at * mi.get_aabb()
		box = one if box.size == Vector3.ZERO else box.merge(one)
	return box


## A place in the emitter's shape (PA10.5; radius and height are ranges, the box two corners).
func _place() -> Vector3:
	var r_lo := float(ParticleSystem.sample(curves.get("emitter_radius"), 0.0, 0.0, 0.0))
	var r_hi := float(ParticleSystem.sample(curves.get("emitter_radius"), 0.0, 1.0, 0.0))
	match emitter:
		4, 10:
			var z := randf() * 2.0 - 1.0
			if emitter == 10:
				z = absf(z)
			var f := r_lo / r_hi if r_hi != 0.0 else 0.0
			var d := r_hi * sqrt(f * f + randf() * (1.0 - f * f))
			var a := randf() * TAU
			var ring := sqrt(maxf(1.0 - z * z, 0.0))
			return Vector3(cos(a) * ring, sin(a) * ring, z) * d
		5, 9:
			var a := randf() * TAU
			var d := lerpf(r_lo, r_hi, randf())
			var h_lo := float(ParticleSystem.sample(curves.get("emitter_height"), 0.0, 0.0, 0.0))
			var h_hi := float(ParticleSystem.sample(curves.get("emitter_height"), 0.0, 1.0, 0.0))
			return Vector3(cos(a) * d, sin(a) * d, lerpf(h_lo, h_hi, randf()))
		8:
			var lo: Variant = ParticleSystem.sample(curves.get("emitter_box_extents"), 0.0, 0.0, Vector3.ZERO)
			var hi: Variant = ParticleSystem.sample(curves.get("emitter_box_extents"), 0.0, 1.0, Vector3.ZERO)
			if lo is Vector3 and hi is Vector3:
				return Vector3(lerpf(lo.x, hi.x, randf()), lerpf(lo.y, hi.y, randf()), lerpf(lo.z, hi.z, randf()))
	return Vector3.ZERO


func _vector(key: String, u: float, r: float) -> Vector3:
	var v: Variant = ParticleSystem.sample(curves.get(key), u, r, Vector3.ZERO)
	return v if v is Vector3 else Vector3.ZERO


func _number(key: String, u: float, r: float) -> float:
	return float(ParticleSystem.sample(curves.get(key), u, r, 0.0))


static func _any_way() -> Vector3:
	var z := randf() * 2.0 - 1.0
	var a := randf() * TAU
	return Vector3(cos(a) * sqrt(1.0 - z * z), sin(a) * sqrt(1.0 - z * z), z)


## A copy's motion at its birth: its speed, its way across the cylinder's axis, its turning axis (the world's).
func _born(r: float, world: Basis) -> Dictionary:
	var axis := _axis(0.0, r, world)
	var across := axis.cross(Vector3.RIGHT if absf(axis.x) < 0.9 else Vector3.UP).normalized().rotated(axis, randf() * TAU)
	var about := _vector("orientation_axis", 0.0, r)
	return {"speed": Vector3.ZERO, "across": across, "moved": Vector3.ZERO,
			"about": about.normalized() if about.length() > 1e-5 else _any_way(), "turned": 0.0,
			"launch": randf() * TAU if facing in SPINNING and flags & RANDOM_LAUNCH_SPIN else 0.0,
			"way": Vector3.RIGHT, "stands": Basis.IDENTITY,
			"radial": 0.0, "sphere": 0.0}  # (their first value is a jump outwards)


## How a copy stands: d the way out from the origin or the way it moves, the mesh's axes by the facing's table;
## a d straight up leaves it as it stood.
func _faced(s: Dictionary, at: Vector3, world: Basis) -> Basis:
	var up := world * Vector3(0, 0, 1)
	var way: Vector3 = s["way"]
	if s.has("at"):
		var moved: Vector3 = at - (s["at"] as Vector3)
		if moved.length() > 0.001:
			way = moved.normalized()
			s["way"] = way
	s["at"] = at
	var d := way
	match facing:
		0, 13:  # 13 CAMERA_LOCKED_TO_XY: upright, towards the camera's heading
			var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
			if camera == null:
				return s["stands"]
			d = global_basis.orthonormalized().inverse() * camera.global_basis.z  # towards the camera
			if facing == 13:
				d -= up * d.dot(up)
		4, 5, 11:
			var out := at - up * at.dot(up) if facing == 4 else at
			d = out if out.length() > 0.001 else way
		2, 3, 12:
			pass
		_:
			return s["stands"]
	d = d.normalized()
	var side := up.cross(d)
	if side.length() <= 1e-5:
		return s["stands"]
	side = side.normalized()
	var top := d.cross(side)
	s["stands"] = Basis(-top, side, d) if facing in [3, 4, 5] else Basis(d, side, top)
	return s["stands"]


func _axis(u: float, r: float, world: Basis) -> Vector3:
	var axis := _vector("motion_cylinder_axis", u, r)
	return world * (axis.normalized() if axis.length() > 1e-5 else Vector3(0, 0, 1))


## A copy's motion over `dt`; `at` where it stands without it.
func _step(s: Dictionary, u: float, r: float, dt: float, at: Vector3, world: Basis) -> void:
	var here: Vector3 = at + (s["moved"] as Vector3)
	s["speed"] = (s["speed"] as Vector3) + (world * _vector("motion_cartesian_acc", u, r) + _vector("ext_motion_relative_cartesian_acc", u, r)) * dt
	var v: Vector3 = (s["speed"] as Vector3) + world * _vector("motion_cartesian_vel", u, r) + _vector("motion_relative_cartesian_vel", u, r)
	var across: Vector3 = s["across"]
	var axis := _axis(u, r, world)
	var flat := here - axis * here.dot(axis)  # out from the axis where it stands; the birth's own way only while on it
	if flat.length() >= 0.001:
		across = flat.normalized()
		s["across"] = across
	var out := here.normalized() if here.length() > 1e-4 else across
	var radial := _number("ext_motion_cylinder_radial_pos", u, r)
	var sphere := _number("ext_motion_sphere_radial_pos", u, r)
	here += v * dt + out * (_number("ext_motion_sphere_radial_vel", u, r) * dt + sphere - float(s["sphere"])) \
			+ across * (_number("motion_cylinder_radial_vel", u, r) * dt + radial - float(s["radial"]))
	s["radial"] = radial
	s["sphere"] = sphere
	var turn := _number("motion_cylinder_angle_vel", u, r) * dt
	if turn != 0.0:
		here = here.rotated(axis, turn)
		s["across"] = across.rotated(axis, turn)
	s["moved"] = here - at
	s["turned"] = fposmod(float(s["turned"]) + _number("ext_orientation_velocity", u, r) * dt, TAU)


const EventsLib := preload("res://viewer/particle_events.gd")
var events: RefCounted = null  # what its file sets off (particle_events.gd)


## A copy's birth or death told: what comes with it goes along with it until it is born anew.
func _tell_copy(k: int, message: int) -> void:
	var copy := get_child(k) as Node3D
	if events == null or copy == null or not is_inside_tree():
		return
	var who := [copy, states[k], states]  # (not self: what follows may outlive this)
	var along := func() -> Variant:
		return (who[0] as Node3D).global_transform.orthonormalized() if is_instance_valid(who[0]) and (who[0] as Node3D).is_visible_in_tree() \
				and is_same(who[2][k], who[1]) else null
	events.tell_of(self, message, copy.global_transform.orthonormalized(), along, 0.0)


## It sends out no more: the seconds until its last particles are gone (-1: it has an end of its own and plays on to it).
func let_out() -> float:
	if not infinite:
		return -1.0
	closing = true
	return life
var closing := false


## Taken away before its end (effect_groups.gd remove).
func tell_end() -> void:
	if events != null:
		events.tell(self, EventsLib.STOPPED)
		events.tell(self, EventsLib.GONE)


var gone_told := {}  # the copies of a burst whose end was told


var sized := false
var slept_at := -1.0  # ParticleSystem.clock when it began to wait
var aside := false    # it waits only as it is out of the camera's view: stepped each time it is looked at there
                      # (ParticleSystem.IDLE_FRAMES; ours: a bog's 136 took 2 ms a frame)
var spread := 0.0     # how far its copies reach from it now, in its own space
var radii: Array = []  # per copy: how far its meshes reach from its origin
const VIEW_MARGIN := 15.0  # units it may move, or the view, between two looks
const LONGEST_STEP := 0.3  # seconds: of one out of view

## Whether a waiting one is to be placed again (particle_system.gd wake_waiting): near and seen, or its
## burst's time over.
func wanted() -> bool:
	if not is_inside_tree():
		return false
	if burst and time + ParticleSystem.clock - slept_at >= life:
		return true
	if aside:
		return true
	return is_visible_in_tree() and global_position.distance_to(ParticleSystem.centre) <= ParticleSystem.reach


func _process(delta: float) -> void:
	var step := minf(delta, 0.1)
	if slept_at >= 0.0:  # (this frame's own delta is added below)
		var missed := maxf(ParticleSystem.clock - slept_at - delta, 0.0)
		time += missed
		if aside:
			step += missed
		slept_at = -1.0
	aside = false
	if not sized and is_inside_tree():
		sized = true
		ParticleSystem.own_size(self)
	time += delta
	var born := []
	if delta > 0.0 and not (burst and time >= life) and (not is_visible_in_tree()
			or global_position.distance_to(ParticleSystem.centre) > ParticleSystem.reach):
		slept_at = ParticleSystem.clock
		set_process(false)
		ParticleSystem.sleepers.append(self)
		return  # unseen or far (as particle_system.gd waits): its copies are placed again once near
	step = minf(step, LONGEST_STEP)
	spread = 0.0
	var first_size := _first(curves.get("particle_scale"), 1.0)
	var over := closing or not infinite and duration > 0.0 and time >= duration
	var system_alpha := _system("system_alpha", 1.0)
	var system_scale := _system("system_scale", 1.0)
	# the game world's axes in this system's space
	var world := Basis.IDENTITY
	if is_inside_tree() and absf(global_basis.determinant()) > 1e-9:
		world = global_basis.orthonormalized().inverse() * ParticleSystem.GAME_AXES
	for k in materials.size():
		var age := fmod(time + life * k / materials.size(), life) if life > 0.0 else time
		if burst:  # born together, once
			age = time
			if time >= life:
				var gone := get_child(k) as Node3D
				if gone != null:
					if not gone_told.has(k):
						gone_told[k] = true
						_tell_copy(k, EventsLib.DIED)
						if events != null and gone_told.size() == materials.size():
							events.tell(self, EventsLib.GONE)
					gone.visible = false
				continue
		var birth: Array = births[k]
		if not burst and over and (life <= 0.0 or age < float(birth[0])):  # its last life is over
			if not ended[k] and birth[0] != INF:
				_tell_copy(k, EventsLib.DIED)
			ended[k] = true
			if events != null and not ended.has(false):
				events.tell(self, EventsLib.GONE)
		if ended[k]:
			if get_child(k) is Node3D:
				(get_child(k) as Node3D).visible = false
			continue
		if age < float(birth[0]):  # born again: its own draw and place
			birth[1] = randf()
			birth[2] = world * _place()
			if birth[0] != INF:
				_tell_copy(k, EventsLib.DIED)
			states[k] = _born(float(birth[1]), world)
			born.append(k)
		birth[0] = age
		var u := age / life if life > 0.0 else 0.0
		var r := float(birth[1])
		var fade := float(ParticleSystem.sample(alpha_curve, u, r, 1.0)) * system_alpha
		var at: Vector3 = birth[2]
		for key: String in ["motion_relative_cartesian_pos", "motion_cartesian_pos"]:
			var off: Variant = ParticleSystem.sample(curves.get(key), u, r, Vector3.ZERO)
			if off is Vector3:
				at += world * off if key == "motion_cartesian_pos" else off
		var stands: Basis = bases[k]
		var s: Dictionary = states[k]
		if not s.is_empty():
			if moves or spins:
				if delta > 0.0:
					_step(s, u, r, step, at, world)
				at += s["moved"]
			if float(s["launch"]) != 0.0:
				stands = stands * Basis(Vector3.RIGHT, float(s["launch"]))
			if spins:  # (the two curves turn opposite ways)
				stands = Basis(world * (s["about"] as Vector3), fposmod(float(s["turned"]) - _number("ext_orientation_position", u, r), TAU)) * stands
			else:
				stands = _faced(s, at, world) * stands
		var copy := get_child(k) as Node3D
		if copy != null:
			copy.position = at
			var size: Vector3 = (sizes[k] as Vector3) * system_scale
			if curves.has("particle_scale") and absf(first_size) > 1e-4:
				size *= float(ParticleSystem.sample(curves["particle_scale"], u, r, first_size)) / first_size
			if size.x == 0.0 or size.y == 0.0 or size.z == 0.0:
				size = Vector3.ONE * 1e-4
			copy.basis = stands.scaled_local(size)
			spread = maxf(spread, at.length() + float(radii[k]) * maxf(size.x, maxf(size.y, size.z)))
			if middles[k] != Vector3.ZERO:
				copy.position -= copy.basis * (middles[k] as Vector3)
		# (the particle colour is not the actor's: an actor is drawn white with the particle's alpha only)
		for m: ShaderMaterial in materials[k]:
			FxLayers.tell(m, "fade", fade)
			FxLayers.tell(m, "age", age if life > 0.0 else -1.0)
	if events != null and delta > 0.0:  # (once it stands where it was put)
		events.tell(self, EventsLib.MADE)
		for k: int in born:
			_tell_copy(k, EventsLib.BORN)
	if delta > 0.0 and ParticleSystem.seen_from != null and is_inside_tree() and get_viewport() == ParticleSystem.seen_from \
			and not is_queued_for_deletion() and ParticleSystem.out_of_view(global_position, spread * global_basis.get_scale().x + VIEW_MARGIN):
		aside = true
		slept_at = ParticleSystem.clock
		set_process(false)
		ParticleSystem.sleepers.append(self)
