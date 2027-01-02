## The lights whose .lit curves change over time (torches, candles, magic lights, flashes): colours, intensities,
## radii and falloff at the light's age. A curve's time is age / the .lit's duration; a light with flag bit 0
## lasts and wraps between the curve's loop points, another plays once and holds the end. Each curve of a light
## draws its own r once, between the node's min and max, as particle curves do (particle_system.gd sample);
## the colours and intensities share one, the inner radius has none (its least). Its distribution and scalar
## function are not used, nor is state B (two files blend to it by the distance to the hero).
## A light is full up to its inner radius r and falls in a straight line to 0 at its outer R (the clean-room
## description braki2 _opis_effect_scalars, E5); Godot's falls by (1 - (d / range)^4)^2, so its range is the one
## that is at half where the game's is: midway from r to R (ours). A light's ambient part, which the game adds whichever way a
## surface faces, is added to its colour (ours: Godot's lights have none).
## Lights farther than REACH from what the camera looks at wait (ours).
extends Node

const ParticleSystem := preload("res://viewer/particle_system.gd")
const REACH := 90.0
const FAR_LOOK := 0.2   # seconds between the looks at one farther off
const TICKS := 60.0
const PATHS := ["color", "intensity", "ambient_color", "ambient_intensity", "inner_radius", "radius", "falloff",
		"specular_color", "specular_intensity"]
const SHINES := ["color", "intensity", "ambient_color", "ambient_intensity", "specular_color", "specular_intensity"]
const HALF_AT := 0.7358   # of a Godot light's range, where (1 - x^4)^2 is a half
const TYPE_POINT := 1     # falls by its own numbers, not in a line
const RANDOM_START := 512 # flag bit 9
# What a mesh is lit as (its layers): a character is on Godot's first layer, as every mesh is by default.
const LAYER_CHARACTER := 1
const LAYER_SCENE := 2    # a scene's own mesh
const LAYER_SCENERY := 4  # an actor lit as scenery (its tag Lighting Type 0)

class Entry:
	var light: Light3D
	var curves := {}     # path -> [curve ({"nodes": [[time, min, max], ...]}), r, loop start, loop end]
	var span := 1.0      # seconds
	var lasts := true
	var age := 0.0
	var rest := 0.0      # seconds until one out of REACH is looked at again
	var scale := 1.0     # of the energy
	var least := 0.0
	var most := INF
	var now := {}        # path -> its value

var entries: Array[Entry] = []


## Whether a path of a light's state has more than one node.
static func moves(state: Dictionary) -> bool:
	return PATHS.any(func(p: String) -> bool: return ((state.get(p, {}) as Dictionary).get("nodes", []) as Array).size() > 1)


## A path as particle_system.gd's sample takes a curve.
static func curve_of(path: Dictionary) -> Dictionary:
	return {"nodes": (path.get("nodes", []) as Array).map(func(n: Dictionary) -> Array: return [n["time"], n["min"], n["max"]])}


## The layers a light with these "ignore actor type" flags falls on: bit 0 not on characters, bit 4 not on scenes
## nor on actors lit as scenery, bits 1 and 3 not on interior and on exterior scenes (which one a scene is, is
## not read: only a light with both leaves the scenes out).
static func layers_of(ignore: int) -> int:
	var on := 0xFFFFF
	if ignore & 1:
		on &= ~LAYER_CHARACTER
	if ignore & 16:
		on &= ~(LAYER_SCENE | LAYER_SCENERY)
	if ignore & 2 and ignore & 8:
		on &= ~LAYER_SCENE
	return on


## Godot's range for a light full up to `inner` that ends at `outer`.
static func range_of(inner: float, outer: float) -> float:
	return (outer + clampf(inner, 0.0, outer)) * 0.5 / HALF_AT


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
	light.light_cull_mask = layers_of(int(info.get("ignore_flags", 0)))
	var line := int(info.get("type", 4)) != TYPE_POINT
	if line and light is OmniLight3D:
		(light as OmniLight3D).omni_attenuation = 0.0
	elif line and light is SpotLight3D:
		(light as SpotLight3D).spot_attenuation = 0.0
	var shine := randf()
	for p: String in PATHS:
		var path: Dictionary = (states[0] as Dictionary).get(p, {})
		if (path.get("nodes", []) as Array).is_empty() or (p == "inner_radius" and not line) \
				or (p.begins_with("ambient") and light is DirectionalLight3D):  # (the sun's is the world's ambient light)
			continue
		var loop: Vector2 = path.get("loop", Vector2.ZERO)
		e.curves[p] = [curve_of(path), shine if p in SHINES else 0.0 if p == "inner_radius" else randf(), loop.x, loop.y]
	if anywhere and e.lasts or int(info.get("flags", 0)) & RANDOM_START:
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
		e.rest -= delta
		if e.rest > 0.0:
			e.age += delta
			continue
		if not e.light.is_inside_tree():
			continue
		e.age += delta
		if not (e.light is DirectionalLight3D) and e.light.global_position.distance_squared_to(ParticleSystem.centre) > REACH * REACH:
			e.rest = FAR_LOOK
			continue
		_show(e)
	if gone:
		entries = entries.filter(func(e: Entry) -> bool: return is_instance_valid(e.light))


func _show(e: Entry) -> void:
	var u := e.age / e.span
	var light := e.light
	for p: String in e.curves:
		var c: Array = e.curves[p]
		e.now[p] = ParticleSystem.sample(c[0], time_at(u, e.lasts, c[2], c[3]), c[1], null)
	_shine(e)
	light.light_specular = specular_of(e.now.get("specular_color"), float(e.now.get("specular_intensity", 0.0)))
	if e.now.has("radius"):
		var far := maxf(float(e.now["radius"]), 0.0)
		if not (light is DirectionalLight3D) and not is_zero_approx(_attenuation(light)):
			far *= float(light.get_meta("reach_scale", 1.0))
		else:
			far = range_of(float(e.now.get("inner_radius", 0.0)), far) * float(light.get_meta("reach_scale", 1.0))
		if light is OmniLight3D:
			(light as OmniLight3D).omni_range = far
		elif light is SpotLight3D:
			(light as SpotLight3D).spot_range = far
	if e.now.has("falloff") and light is SpotLight3D:
		var half := float(e.now["falloff"])
		(light as SpotLight3D).spot_angle = rad_to_deg(half) if half > 0.0 else 45.0


static func _attenuation(light: Light3D) -> float:
	return (light as OmniLight3D).omni_attenuation if light is OmniLight3D else (light as SpotLight3D).spot_attenuation


## How strong its highlights are (lit_materials.gd): its specular colour's brightest part times its intensity, both
## as stored; 0 when the file has none, as near half of them (ours: they take the light's own hue).
static func specular_of(colour: Variant, strength: float) -> float:
	if not colour is Color:
		return 0.0
	var c: Color = colour
	return maxf(maxf(c.r, maxf(c.g, c.b)) * strength, 0.0)


## Its colour and energy: the colour times its intensity, and the ambient one times its own.
static func _shine(e: Entry) -> void:
	var colour: Variant = e.now.get("color")
	var energy := float(e.now.get("intensity", 1.0))
	var fill: Variant = e.now.get("ambient_color")
	var fill_energy := float(e.now.get("ambient_intensity", 0.0)) if fill is Color else 0.0
	if not colour is Color:
		if e.now.has("intensity"):
			e.light.light_energy = clampf(energy * e.scale, e.least, e.most)
		return
	var c: Color = colour
	if fill_energy > 0.0:
		c = c.srgb_to_linear()  # (Godot takes a light's colour so before its energy)
		var f: Color = (fill as Color).srgb_to_linear()
		var sum := Vector3(c.r, c.g, c.b) * maxf(energy, 0.0) + Vector3(f.r, f.g, f.b) * fill_energy
		energy = maxf(maxf(sum.x, sum.y), sum.z)
		sum /= maxf(energy, 0.0001)
		c = Color(sum.x, sum.y, sum.z).linear_to_srgb()
	e.light.light_color = Color(c.r, c.g, c.b)
	if e.now.has("intensity") or fill_energy > 0.0:
		e.light.light_energy = clampf(energy * e.scale, e.least, e.most)
