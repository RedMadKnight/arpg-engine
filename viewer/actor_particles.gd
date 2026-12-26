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


## The number of copies for a system's curves (D3Game.particle_info "curves"), and the timing read from them.
func read(from: Dictionary, shape := 1, seconds := 0.0, endless := true) -> int:
	duration = seconds
	infinite = endless
	curves = from
	emitter = shape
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
	_process(0.0)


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


var sized := false
var slept_at := -1.0  # ParticleSystem.clock when it began to wait


## Whether a waiting one is to be placed again (particle_system.gd wake_waiting): near and seen, or its
## burst's time over.
func wanted() -> bool:
	if not is_inside_tree():
		return false
	if burst and time + ParticleSystem.clock - slept_at >= life:
		return true
	return is_visible_in_tree() and global_position.distance_to(ParticleSystem.centre) <= ParticleSystem.reach


func _process(delta: float) -> void:
	if slept_at >= 0.0:  # (this frame's own delta is added below)
		time += maxf(ParticleSystem.clock - slept_at - delta, 0.0)
		slept_at = -1.0
	if not sized and is_inside_tree():
		sized = true
		ParticleSystem.own_size(self)
	time += delta
	if delta > 0.0 and not (burst and time >= life) and (not is_visible_in_tree()
			or global_position.distance_to(ParticleSystem.centre) > ParticleSystem.reach):
		slept_at = ParticleSystem.clock
		set_process(false)
		ParticleSystem.sleepers.append(self)
		return  # unseen or far (as particle_system.gd waits): its copies are placed again once near
	var first_size := _first(curves.get("particle_scale"), 1.0)
	var over := not infinite and duration > 0.0 and time >= duration
	var system_alpha := _system("system_alpha", 1.0)
	var system_scale := _system("system_scale", 1.0)
	for k in materials.size():
		var age := fmod(time + life * k / materials.size(), life) if life > 0.0 else time
		if burst:  # born together, once
			age = time
			if time >= life:
				var gone := get_child(k) as Node3D
				if gone != null:
					gone.visible = false
				continue
		var birth: Array = births[k]
		if not burst and over and (life <= 0.0 or age < float(birth[0])):  # its last life is over
			ended[k] = true
		if ended[k]:
			if get_child(k) is Node3D:
				(get_child(k) as Node3D).visible = false
			continue
		if age < float(birth[0]):  # born again: its own draw and place
			birth[1] = randf()
			birth[2] = _place()
		birth[0] = age
		var u := age / life if life > 0.0 else 0.0
		var r := float(birth[1])
		var fade := float(ParticleSystem.sample(alpha_curve, u, r, 1.0)) * system_alpha
		var at: Vector3 = birth[2]
		for key: String in ["motion_relative_cartesian_pos", "motion_cartesian_pos"]:
			var off: Variant = ParticleSystem.sample(curves.get(key), u, r, Vector3.ZERO)
			if off is Vector3:
				at += off
		var copy := get_child(k) as Node3D
		if copy != null:
			copy.position = at
			copy.scale = (sizes[k] as Vector3) * system_scale
			if curves.has("particle_scale") and absf(first_size) > 1e-4:
				copy.scale = (sizes[k] as Vector3) * system_scale * float(ParticleSystem.sample(curves["particle_scale"], u, r, first_size)) / first_size
		# (the particle colour is not the actor's: an actor is drawn white with the particle's alpha only)
		for m: ShaderMaterial in materials[k]:
			FxLayers.tell(m, "fade", fade)
			FxLayers.tell(m, "age", age if life > 0.0 else -1.0)
