## The lights whose .lit curves change over time (torches, candles, magic lights, flashes): colour, intensity,
## radius and falloff at the light's age. A curve's time is age / the .lit's duration; a light with flag bit 0
## lasts and wraps between the curve's loop points, another plays once and holds the end. Each curve of a light
## draws its own r once, between the node's min and max, as particle curves do (particle_system.gd sample);
## its distribution and scalar function are not used, nor is state B (when it is, is not read).
## Lights farther than REACH from what the camera looks at wait (ours).
extends Node

const ParticleSystem := preload("res://viewer/particle_system.gd")
const REACH := 90.0
const TICKS := 60.0
const PATHS := ["color", "intensity", "radius", "falloff"]

class Entry:
	var light: Light3D
	var curves := {}     # path -> [curve ({"nodes": [[time, min, max], ...]}), r, loop start, loop end]
	var span := 1.0      # seconds
	var lasts := true
	var age := 0.0
	var scale := 1.0     # of the energy
	var least := 0.0
	var most := INF

var entries: Array[Entry] = []


## Whether a path of a light's state has more than one node.
static func moves(state: Dictionary) -> bool:
	return PATHS.any(func(p: String) -> bool: return ((state.get(p, {}) as Dictionary).get("nodes", []) as Array).size() > 1)


## A path as particle_system.gd's sample takes a curve.
static func curve_of(path: Dictionary) -> Dictionary:
	return {"nodes": (path.get("nodes", []) as Array).map(func(n: Dictionary) -> Array: return [n["time"], n["min"], n["max"]])}


## Where a curve is read at `u` (age / duration): a lasting light's wraps between its loop points.
static func time_at(u: float, lasts: bool, from: float, to: float) -> float:
	if lasts and to > from and u > to:
		return from + fmod(u - from, to - from)
	return clampf(u, 0.0, 1.0)


## Sets the light as its .lit (D3Game.light_info) starts, and drives it from here on when a curve moves.
## `anywhere`: a lasting one starts at a random place of its loop (a world's torches, not all as one: ours).
func add(light: Light3D, info: Dictionary, anywhere := false, scale := 1.0, least := 0.0, most := INF) -> void:
	if light.has_meta("curves"):
		drop(light)
	var states: Array = info.get("states", [])
	if states.is_empty():
		return
	var e := Entry.new()
	e.light = light
	e.span = maxf(float(info.get("duration", 0)) / TICKS, 0.05)
	e.lasts = (int(info.get("flags", 0)) & 1) != 0
	e.scale = scale
	e.least = least
	e.most = most
	for p: String in PATHS:
		var path: Dictionary = (states[0] as Dictionary).get(p, {})
		if (path.get("nodes", []) as Array).is_empty():
			continue
		var loop: Vector2 = path.get("loop", Vector2.ZERO)
		e.curves[p] = [curve_of(path), randf(), loop.x, loop.y]
	if anywhere and e.lasts:
		e.age = randf() * e.span
	_show(e)
	for p: String in e.curves.keys():  # one node: set for good
		if (e.curves[p][0]["nodes"] as Array).size() < 2:
			e.curves.erase(p)
	if not e.curves.is_empty():
		entries.append(e)
		light.set_meta("curves", true)


func drop(light: Light3D) -> void:
	entries = entries.filter(func(e: Entry) -> bool: return is_instance_valid(e.light) and e.light != light)


func _process(delta: float) -> void:
	if not ParticleSystem.live:
		return
	var gone := false
	for e in entries:
		if not is_instance_valid(e.light):
			gone = true
			continue
		if not e.light.is_inside_tree():
			continue
		e.age += delta
		if not (e.light is DirectionalLight3D) and e.light.global_position.distance_squared_to(ParticleSystem.centre) > REACH * REACH:
			continue
		_show(e)
	if gone:
		entries = entries.filter(func(e: Entry) -> bool: return is_instance_valid(e.light))


func _show(e: Entry) -> void:
	var u := e.age / e.span
	var light := e.light
	for p: String in e.curves:
		var c: Array = e.curves[p]
		var v: Variant = ParticleSystem.sample(c[0], time_at(u, e.lasts, c[2], c[3]), c[1], null)
		match p:
			"color":
				if v is Color:
					light.light_color = Color(v.r, v.g, v.b)
			"intensity":
				light.light_energy = clampf(float(v) * e.scale, e.least, e.most)
			"radius":
				var far := maxf(float(v), 0.0) * float(light.get_meta("reach_scale", 1.0))
				if light is OmniLight3D:
					(light as OmniLight3D).omni_range = far
				elif light is SpotLight3D:
					(light as SpotLight3D).spot_range = far
			"falloff":
				if light is SpotLight3D:
					(light as SpotLight3D).spot_angle = rad_to_deg(float(v)) if float(v) > 0.0 else 45.0
