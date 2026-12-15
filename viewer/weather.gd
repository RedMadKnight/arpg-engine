## A world's weather (world_info "weather", a .wth read by D3Game.weather_info): its intensity (the
## file's curve over its duration, or a script's override), its fog (the parameters when it is not
## raining and when it is, blended by the intensity: ours), its particle (rain, snow, spores) kept
## at the hero, its sound looped, and its lightning: while the intensity is at the file's Lightning
## Threshold or above, a flash (the .lit, and the lightning effect group) every Lightning Delay
## (+ a random part of the Delta), the thunder (a .snd) up to Thunder Delay Max after it.
## The scripts' Weather calls (hydra_more.gd): WeatherOverride (world, weather) puts another weather
## on a world, ClearWeatherOverride takes it off, WeatherIntensityOverride (world, intensity,
## seconds) holds the intensity, WeatherTriggerLightning strikes once.
## A weather's particle is of eType 9, a physics particle (d3sno 70_particles.md PA10.6); drawn as cards, without
## the physics body (ours).
## Not done: the sun's altitude and azimuth, the shadow colour, height fog, the skybox actor and the
## random weathers a weather lists. Ours: the fog's strength (FOG_MOST) and the blending, and that
## a weather shown stays at least MIN_HOLD seconds: a script's change asked for sooner waits (the
## last one asked wins; asking for the weather shown drops it), the same weather is not restarted.
extends Node

const FOG_MOST := 0.3           # the fog's strength at its end distance (ours)
const PARTICLE_HEIGHT := 0.0
const MIN_HOLD := 90.0          # seconds a weather shown stays before a script's change (ours)

var main: Node = null
var info := {}                  # the weather shown: weather_info
var file := ""
var world := ""                 # the shown world's name ("trOUT_Town")
var world_weather := ""         # the world's own weather file
var overrides := {}             # world name (lower case) -> weather file a script put on it
var held := -1.0                # a script's intensity, while held_until is ahead
var held_until := 0.0
var clock := 0.0
var particle: Node3D = null
var player: AudioStreamPlayer = null
var next_strike := INF
var strike_now := false
var shown_at := -INF            # when the weather shown was put on
var pending := ""               # a script's weather waiting for MIN_HOLD to pass
var has_pending := false


func start(g: Object, w: Dictionary, world_name: String) -> void:
	world = world_name.get_file().get_basename()
	world_weather = String(w.get("weather", ""))
	held = -1.0
	_show(g, String(overrides.get(world.to_lower(), world_weather)))


## A script's WeatherOverride: `weather` (a name, or a .wth file) on the world `name`.
func override(name: String, weather: String) -> void:
	var path := weather if weather.ends_with(".wth") else "Weather\\" + weather + ".wth"
	var g: Object = main.call("_native_game")
	if g == null or not bool(g.call("has", path)):
		return
	overrides[name.to_lower()] = path
	if name.to_lower() == world.to_lower():
		_want(path)


func clear_override(name: String) -> void:
	overrides.erase(name.to_lower())
	if name.to_lower() == world.to_lower():
		_want(world_weather)


## A script's change to `path`: at once once the weather shown has stayed MIN_HOLD, else when it has.
func _want(path: String) -> void:
	if path == file:
		has_pending = false  # back to the weather shown: nothing changes
		return
	if clock - shown_at >= MIN_HOLD:
		_show(main.call("_native_game"), path)
	else:
		pending = path
		has_pending = true


## A script's WeatherIntensityOverride on the world `name`, for `seconds`.
func hold(name: String, intensity: float, seconds: float) -> void:
	if name.to_lower() != world.to_lower() and not name.is_empty():
		return
	held = clampf(intensity, 0.0, 1.0)
	held_until = clock + seconds


func strike() -> void:
	strike_now = true


func intensity() -> float:
	if held >= 0.0 and clock < held_until:
		return held
	var nodes: Array = info.get("intensity", [])
	if nodes.is_empty():
		return 0.0
	var span := maxf(float(info.get("duration", 0.0)), 0.001)
	var t := fmod(clock, span) / span
	var before: Vector3 = nodes[0]
	for n: Vector3 in nodes:
		if n.z > t:
			var k := (t - before.z) / maxf(n.z - before.z, 0.0001)
			return lerpf((before.x + before.y) * 0.5, (n.x + n.y) * 0.5, clampf(k, 0.0, 1.0))
		before = n
	return (before.x + before.y) * 0.5


func _show(g: Object, path: String) -> void:
	_stop()
	file = path
	shown_at = clock
	has_pending = false
	info = g.call("weather_info", path) if g != null and not path.is_empty() and bool(g.call("has", path)) else {}
	if info.is_empty():
		_fog(false, Color.BLACK, Vector2.ZERO)
		return
	var part := String(info.get("particle", ""))
	if not part.is_empty():
		particle = _weather_particle(g, part)  # put in the world in _process
	var sound := String(info.get("sound", ""))
	if sound.ends_with(".snd") and main.get("audio") != null:
		var s: AudioStream = main.audio.call("sound_stream", sound)
		if s != null:
			main.audio.call("_loop", s)
			player = AudioStreamPlayer.new()
			player.bus = "Effects" if AudioServer.get_bus_index("Effects") != -1 else "Master"
			player.stream = s
			add_child(player)
			player.play()
	next_strike = clock + _delay()
	_apply()


## A weather's particle (eType 9, its curves a card system's):
## drawn as a card system (ours), or null.
func _weather_particle(g: Object, part: String) -> Node3D:
	var infos: Dictionary = main.get("particle_infos")
	if not infos.has(part):
		infos[part] = g.call("particle_info", part)
	var data: Dictionary = (infos[part] as Dictionary).duplicate()
	if data.is_empty():
		return null
	data["kind"] = 0
	data["hold_frames"] = true  # its sheets' frames are variants: one each, kept (particle_system.gd)
	return main.ParticleSystem.build(g, part, func(tex: String) -> Array: return main.call("_particle_texture", g, tex), data)


func _stop() -> void:
	if particle != null and is_instance_valid(particle):
		particle.queue_free()
	particle = null  # one never put in a world is freed above too
	if player != null:
		player.queue_free()
	player = null
	next_strike = INF
	strike_now = false


func _delay() -> float:
	return float(info.get("lightning_delay", 0.0)) + randf() * float(info.get("lightning_delay_delta", 0.0))


func _fog(on: bool, colour: Color, span: Vector2) -> void:
	var env: Environment = main.get("scene_env")
	if env == null:
		return
	env.fog_enabled = on
	if on:
		env.fog_mode = Environment.FOG_MODE_DEPTH
		env.fog_sky_affect = 0.0  # the background (the void beyond the scenes) stays as it is
		env.fog_light_color = colour
		env.fog_density = FOG_MOST
		env.fog_depth_begin = span.x
		env.fog_depth_end = maxf(span.y, span.x + 1.0)


func _apply() -> void:
	var params: Array = info.get("params", [])
	if params.size() < 2:
		return
	var k := intensity()
	var dry: Dictionary = params[0]
	var wet: Dictionary = params[1]
	var fogged := bool(dry["fogged"]) or bool(wet["fogged"])
	_fog(fogged, (dry["fog_color"] as Color).lerp(wet["fog_color"], k), (dry["fog"] as Vector2).lerp(wet["fog"], k))


func _process(delta: float) -> void:
	clock += delta
	if has_pending and clock - shown_at >= MIN_HOLD:
		_show(main.call("_native_game"), pending)
	if info.is_empty() or main == null or main.get("walker") == null or not is_instance_valid(main.walker):
		return
	_apply()
	if particle != null and is_instance_valid(particle):
		if particle.get_parent() == null and main.walker.get_parent() != null:
			main.walker.get_parent().add_child(particle)
			if particle.has_method("start"):
				particle.call("start")
		particle.position = main.walker.position + Vector3(0, 0, PARTICLE_HEIGHT)
		particle.visible = intensity() > 0.05
	var threshold := float(info.get("lightning_threshold", 1.0))
	var can := not String(info.get("lightning", "")).is_empty() or not String(info.get("lightning_group", "")).is_empty()
	if strike_now or (can and intensity() >= threshold and clock >= next_strike):
		strike_now = false
		next_strike = clock + maxf(_delay(), 0.5)
		_flash()
	elif clock >= next_strike:
		next_strike = clock + maxf(_delay(), 0.5)


func _flash() -> void:
	var g: Object = main.call("_native_game")
	if g == null:
		return
	var at: Vector3 = main.walker.position
	var lit := String(info.get("lightning", ""))
	if not lit.is_empty():
		var light: Light3D = main.call("game_light", g, lit)
		var l: Dictionary = (main.get("light_infos") as Dictionary).get(lit, {})
		if light == null and int(l.get("type", -1)) == 0 and not (l.get("states", []) as Array).is_empty():
			var sky := DirectionalLight3D.new()  # a directional lightning: from above, the .lit's colour and intensity
			var state: Dictionary = l["states"][0]
			var colour: Variant = main.call("_first_node", state, "color", Color.WHITE)
			sky.light_color = colour if colour is Color else Color.WHITE
			sky.light_energy = maxf(float(main.call("_first_node", state, "intensity", 1.0)), 0.0)
			sky.rotation_degrees = Vector3(randf_range(20, 70), randf_range(0, 360), 0)
			light = sky
		if light != null:
			light.position = at + Vector3(randf_range(-30, 30), randf_range(-30, 30), 20)
			main.walker.get_parent().add_child(light)
			get_tree().create_timer(maxf(float(l.get("duration", 0)) / 60.0, 0.2)).timeout.connect(light.queue_free)
	var group := String(info.get("lightning_group", ""))
	if not group.is_empty() and main.get("effect_groups") != null:
		main.effect_groups.call("play", group.get_file().get_basename(), null, at)
	var thunder := String(info.get("thunder", ""))
	if not thunder.is_empty() and main.get("sfx") != null:
		var wait := randf() * float(info.get("thunder_delay_max", 0.0))
		get_tree().create_timer(wait).timeout.connect(func() -> void:
			if is_instance_valid(main.walker):
				main.sfx.call("play_at", thunder, main.walker.global_position))
