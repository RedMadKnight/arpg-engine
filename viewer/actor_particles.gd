## A particle system whose particles are actors (kind 1: Tempest Rush's rush of air, its staff's glow,
## an orb's light; main.gd _particle_node): its actor shown as the particles that live at once: the spawn
## rate times a particle's life, 1 to MAX_COPIES (ours: the game sends out each one). Each copy is a
## particle of its own age, a particle's life apart: its opacity is the particle alpha curve at that age
## times the system's alpha, and its glow materials' wipes move with that age (viewer/glow.gdshader).
extends Node3D

const MAX_COPIES := 4
const GLOW := preload("res://viewer/glow.gdshader")
const ParticleSystem := preload("res://viewer/particle_system.gd")

var life := 0.0                 # a particle's life in seconds; 0: lives as long as the system
var alpha_curve: Variant = null
var system_alpha := 1.0
var time := 0.0
var materials: Array = []       # per copy: its glow ShaderMaterials


## The number of copies for a system's curves (D3Game.particle_info "curves"), and the timing read from them.
func read(curves: Dictionary) -> int:
	life = _first(curves.get("particle_duration"), 0.0)
	alpha_curve = curves.get("particle_alpha")
	system_alpha = _first(curves.get("system_alpha"), 1.0)
	var rate := _first(curves.get("system_spawn_rate"), 0.0)
	return clampi(roundi(rate * life), 1, MAX_COPIES) if life > 0.0 and rate > 0.0 else 1


## A curve's first node, between its min and max (the scalar curves held for the system's life).
static func _first(curve: Variant, default: float) -> float:
	return float(ParticleSystem.sample(curve, 0.0, 0.5, default))


func _ready() -> void:
	for copy in get_children():
		var own: Array = []
		for mi: MeshInstance3D in copy.find_children("*", "MeshInstance3D", true, false):
			if mi.mesh != null:
				for s in mi.mesh.get_surface_count():
					var m := mi.get_surface_override_material(s) as ShaderMaterial
					if m != null and m.shader == GLOW:
						own.append(m)
		materials.append(own)
	_process(0.0)


func _process(delta: float) -> void:
	time += delta
	for k in materials.size():
		var age := fmod(time + life * k / materials.size(), life) if life > 0.0 else time
		var fade := float(ParticleSystem.sample(alpha_curve, age / life if life > 0.0 else 0.0, 0.5, 1.0)) * system_alpha
		for m: ShaderMaterial in materials[k]:
			m.set_shader_parameter("fade", fade)
			m.set_shader_parameter("age", age if life > 0.0 else -1.0)
