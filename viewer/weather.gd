## A world's weather (world_info "weather", a .wth read by D3Game.weather_info): its intensity (the
## file's curve over its duration, or a script's override), its fog (the parameters when it is not
## raining and when it is, blended by the intensity: ours), its particle (rain, snow, spores) kept
## at the hero, its sound looped, and its lightning: while the intensity is at the file's Lightning
## Threshold or above, a flash (the .lit, and the lightning effect group) every Lightning Delay
## (+ a random part of the Delta), the thunder (a .snd) up to Thunder Delay Max after it.
## The scripts' Weather calls (hydra_more.gd): WeatherOverride (world, weather) puts another weather
## on a world, ClearWeatherOverride takes it off, WeatherIntensityOverride (world, intensity,
## seconds) holds the intensity, WeatherTriggerLightning strikes once.
## A place's own weather: the weather volume (marker type 5) the hero stands in, the smallest of those that hold
## him, before a script's; the generated part's he is in (dungeon.gd own_of) before the world's. A generated world with a
## list of weathers (WorldServerData arWeatherSNOs: the rifts' levels) has one of them, the same while it stands;
## a rift population's own list goes before it (main.gd world_weather_of).
## A weather's particle is of eType 9, a physics particle (d3sno 70_particles.md PA10.6): its .phy's gravity,
## wind and drag move it (native D3Particles step_body).
## Its lights (braki2 319, _lights): the sun turned by the set's altitude (0..75 degrees) and azimuth,
## its shadows as strong as the shadow colour's red byte says, its colour and strength from the set's
## Sun Light Scene .lit, with a second sun for the actors from its Sun Light Actor (each falls on its own:
## light_curves.gd layers_of); the set's Player Lights (Scene and Actor) on the hero's HP_light hardpoint
## and its Local Player Head Light on HP_head, moving with it. Ours: the two sets switch at intensity
## one half (their numbers blend); a set without a player light uses D3PlayerLight_Scene (the
## globals' default is not read), one without an actors' one D3PlayerLight_Actor; the AO and
## normal map factors, depth of field are not used, its colour correction is
## grading.gd's.
## Its fog (braki2 326): distance fog from Fog Start to Fog End, all fog there (Godot's depth fog: a
## smoothstep between, not the game's curve), the camera's zoom (its wide view, OrbitCamera.zoom_z;
## nothing drives it yet) moving the distances toward the Zoom Fog ones (the normal ones where those
## are 0); the world's Environment far plane cap on the game's camera (start); its height fog
## (_height_fog: height_fog.gdshader on the camera) from Height Fog Start (none) down to Height Fog
## End (all), a set without one (both 0) fading it (ours: the unfogged defaults are not read).
## Its wind (_blow) goes to the cloth, the foliage and the physics particles; its sky actor (_put_sky) stands round the hero; in Adventure
## Mode the weather shown is one of those it lists as its random ones (_variant); in the cold ones people's
## breath shows (_breathe). Rain
## that ripples splashes on the ground round the hero (_splash). The rings it draws into the water's map: ripple_maps.gd;
## its local wind is read by nothing in the game. Ours: the fog's strength (FOG_MOST) and the blending, and that
## a weather shown stays at least MIN_HOLD seconds: a script's change asked for sooner waits (the
## last one asked wins; asking for the weather shown drops it), the same weather is not restarted.
extends Node

const FOG_MOST := 1.0           # the fog's strength at its end distance: all fog (braki2 326)
const PARTICLE_HEIGHT := 0.0
const MIN_HOLD := 90.0          # seconds a weather shown stays before a script's change (ours)

var main: Node = null
var info := {}                  # the weather shown: weather_info
var file := ""
var shown := ""                 # what is shown for it: itself, or one of its random ones (_variant)
var starting := false
var world := ""                 # the shown world's name ("trOUT_Town")
var world_weather := ""         # the world's own weather file
var overrides := {}             # world name (lower case) -> weather file a script put on it
var told := -1.0                # the intensity the shaders were last given
var held := -1.0                # a script's intensity, while held_until is ahead
var held_until := 0.0
var clock := 0.0
var particle: Node3D = null
var player: AudioStreamPlayer = null
var next_strike := INF
var strike_now := false
var shown_at := -INF            # when the weather shown was put on
var base := ""                  # the world's or a script's, shown where no place has its own
var zones: Array = []           # the world's weather volumes: main.gd _weather_zone
var place := ""                 # the weather of the place the hero is in ("" none)
var place_volume := false       # it is a volume's (else a part's)
var place_wait := 0.0
var pending := ""               # a script's weather waiting for MIN_HOLD to pass
var has_pending := false
var scripted := false           # the base shown is a script's
var variants := randi()         # what a game's pick among the random weathers is made of (_variant)
var wind := Vector3.ZERO        # the wind now, units a second, in the world's space (y up)
var sky: Node3D = null          # the weather's sky actor
var breath_at := 0.0
var blend := 1.0                # how far the weather shown has come from the one before it
var left := {}                  # what that one showed as it went: {fogged, colour, span, band, alt, az, shadow}
var seen := {}                  # the same of now
const BLEND_FRAMES := 60.0      # flBlendApproachSpeed is a share of the way a frame (ours: of 60 a second)


func new_game() -> void:
	variants = randi()


func start(g: Object, w: Dictionary, world_name: String, its: String) -> void:
	world = world_name.get_file().get_basename()
	world_weather = its
	var cam: Node = main.get("camera")
	if cam != null:
		cam.set("far_cap", maxf(float(w.get("far_plane_cap", 0.0)), 0.0))
	held = -1.0
	starting = true  # (a world just built: its look at once)
	base = String(overrides.get(world.to_lower(), world_weather))
	scripted = overrides.has(world.to_lower())
	has_pending = false
	place = ""
	place_wait = 0.0
	_look_round()
	_show(g, _due())
	starting = false


## The weather due where the hero is: a volume's, a script's, a part's, the world's.
func _due() -> String:
	if place.is_empty() or not place_volume and scripted:
		return base
	return place


func _look_round() -> void:
	var walker: Variant = main.get("walker")
	if not is_instance_valid(walker):
		return
	var at: Vector3 = (walker as Node3D).position
	var least := INF
	place = ""
	place_volume = false
	for z: Dictionary in zones:
		if float(z["size"]) < least and main._in_sound_zone(z, at) \
				and (String(z["range"]).is_empty() or bool(main.call("_range_holds", z["range"]))):
			least = z["size"]
			place = z["weather"]
			place_volume = true
	if place.is_empty():
		place = String(main.call("part_weather", at))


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
	if path == base:
		scripted = overrides.has(world.to_lower())
		has_pending = false  # back to the weather shown: nothing changes
		if not _is_shown():
			_show(main.call("_native_game"), _due())
		return
	if clock - shown_at >= MIN_HOLD:
		_set_base(path)
	else:
		pending = path
		has_pending = true


func _set_base(path: String) -> void:
	base = path
	scripted = overrides.has(world.to_lower())
	shown_at = clock
	has_pending = false
	if not _is_shown():
		_show(main.call("_native_game"), _due())


## Whether what is due is what is shown (a script's own weather is shown itself, not one of its random ones).
func _is_shown() -> bool:
	if _due() != file:
		return false
	var g: Object = main.call("_native_game")
	return file.is_empty() or g == null or not bool(g.call("has", file)) or _variant(g, file, g.call("weather_info", file)) == shown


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
	if starting:
		shown_at = clock
	left = {} if starting else seen.duplicate()
	blend = 1.0 if left.is_empty() else 0.0
	info = g.call("weather_info", path) if g != null and not path.is_empty() and bool(g.call("has", path)) else {}
	shown = _variant(g, path, info)
	if shown != path:
		info = g.call("weather_info", shown)
	if main.get("grading") != null:
		main.grading.call("show_look", g, info.get("grading", []), starting, bool(info.get("retro", false)))
	if info.is_empty():
		seen = {}
		blend = 1.0
		_fog(false, Color.BLACK, Vector2.ZERO)
		_no_lights()
		return
	_put_sky(g)
	var part := String(info.get("particle", ""))
	if not part.is_empty():
		particle = _weather_particle(g, part)  # put in the world in _process
	_put_sound()
	next_strike = clock + _delay()
	_apply()


## The weather to show for one: in Adventure Mode one of those it lists as its random ones (by night, overcast..),
## the same for the whole game and for all of its weather group, so that lands side by side match; else itself (the
## story keeps to its own: ours, as is what the pick is made of).
func _variant(g: Object, path: String, data: Dictionary) -> String:
	var list: Array = (data.get("random", []) as Array).filter(func(f: String) -> bool: return not f.is_empty())
	if list.is_empty() or not bool(main.get("adventure_mode")) or scripted and path == base:
		return path
	var group := int(data.get("weather_group", -1))
	var pick := hash([variants, group if group >= 0 else hash(path)])
	var other := String(list[pick % list.size()])
	return other if bool(g.call("has", other)) else path


## The weather's sky: its actor (clouds, a far city below) round the hero wherever they are (ours: the record only
## names it), painted, without the fog and shadows.
func _put_sky(g: Object) -> void:
	var actor := String(info.get("skybox", ""))
	if actor.is_empty() or not bool(g.call("has", actor)):
		return
	var at := shown
	if not starting and bool(main.live_reader.call("postpone", "actor", actor, func() -> void:
			if shown == at and sky == null:
				_put_sky(main.call("_native_game")))):
		return
	var data: Dictionary = g.call("actor_info", actor)
	sky = main.call("_world_piece", g, String(data.get("appearance", "")), data.get("looks", []), actor)
	if sky == null:
		return
	sky.name = "WeatherSky"
	for mi: MeshInstance3D in sky.find_children("*", "MeshInstance3D", true, false):
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var shader := String(mi.get_meta("shader", "")).to_lower()
		for i in mi.mesh.get_surface_count() if mi.mesh != null else 0:
			var worn := mi.get_active_material(i)
			var layer: ShaderMaterial = null
			if worn is BaseMaterial3D or worn != null and worn.has_meta("lit"):
				layer = ShaderMaterial.new()
				layer.shader = SKY_SHADER
				layer.set_shader_parameter("albedo_tex", (worn as BaseMaterial3D).albedo_texture if worn is BaseMaterial3D
						else (worn as ShaderMaterial).get_shader_parameter("albedo_tex"))
				layer.set_shader_parameter("whole", shader.begins_with("scene_skybox_opaque"))
			elif worn is ShaderMaterial and (worn as ShaderMaterial).shader != null:
				if shader.contains("skybox_clouds") and not worn.has_meta("fx_layers"):
					mi.visible = false  # its cloud masks are not in the material: their product, its opacity, is none (ours)
					continue
				layer = worn.duplicate() as ShaderMaterial
				layer.shader = _fogless(layer.shader)
			if layer != null:
				layer.render_priority = SKY_FIRST if shader.begins_with("scene_skybox_opaque") else SKY_FIRST + 1
				var pass_of: Material = layer
				while pass_of.next_pass != null:  # (its further passes just after it)
					pass_of.next_pass = pass_of.next_pass.duplicate()
					pass_of.next_pass.render_priority = pass_of.render_priority + 1
					pass_of = pass_of.next_pass
				mi.set_surface_override_material(i, layer)


## The sky's own materials have no fog (the clean-room _opis_actor_programs A039, A055): drawn over the height fog
## (priority -100), before every other see-through thing.
const SKY_SHADER := preload("res://viewer/sky.gdshader")
const SKY_FIRST := -99
var fogless := {}  # a shader -> the same without fog
func _fogless(shader: Shader) -> Shader:
	if not fogless.has(shader):
		var copy := shader
		if shader.code.contains("\nrender_mode ") and not shader.code.contains("fog_disabled"):
			copy = Shader.new()
			var at := shader.code.find("\nrender_mode ") + 1  # (the first: a second would name the mode twice)
			copy.code = shader.code.insert(at + "render_mode ".length(), "fog_disabled, ")
		fogless[shader] = copy
	return fogless[shader]


## The wind of now: along the weather's path of nodes (each a least and a most) over its duration, swelling and
## falling between the two (how often, and GUST for a path without a spread: ours); none in a weather without a path.
const GUST := 0.6
const GUST_RATE := 0.23
func _blow(delta: float) -> void:
	var path: Array = info.get("wind", []) if not world.is_empty() else []
	var to := Vector3.ZERO
	if not path.is_empty():
		var span := maxf(float(info.get("wind_duration", 0.0)), 0.001)
		var t := fmod(clock, span) / span
		var from: Array = path[0]
		var next: Array = path[0]
		for n: Array in path:
			next = n
			if float(n[2]) > t:
				break
			from = n
		var k := clampf((t - float(from[2])) / maxf(float(next[2]) - float(from[2]), 0.0001), 0.0, 1.0)
		var least := (from[0] as Vector3).lerp(next[0], k)
		var most := (from[1] as Vector3).lerp(next[1], k)
		var swell := sin(TAU * GUST_RATE * clock) * sin(TAU * GUST_RATE * 0.37 * clock)
		to = least.lerp(most, 0.5 + 0.5 * swell) if not least.is_equal_approx(most) else most * (1.0 + GUST * swell)
	wind = wind.lerp(Vector3(to.x, to.z, -to.y), 1.0 - exp(-2.0 * delta))
	RenderingServer.global_shader_parameter_set(&"wind", wind)
	if ClassDB.class_exists(&"D3Particles") and ClassDB.class_has_method(&"D3Particles", &"set_wind"):
		ClassDB.class_call_static(&"D3Particles", &"set_wind", wind)


## The breath of the hero, the follower and the people near, while the weather is one of the cold ones (flag bit 0)
## and they are out of doors with it: g_actor_frostBreath at their mouth. The files say no more; who, and how often,
## is ours.
const BREATH := "Particle\\g_actor_frostBreath.prt"
const COLD := 1
const BREATH_REACH := 45.0
const BREATH_EVERY := Vector2(3.0, 4.5)
const BREATHING_MOST := 10
func _breathe() -> void:
	if clock < breath_at:
		return
	breath_at = clock + 0.4
	if not int(info.get("flags", 0)) & COLD:
		return
	var g: Object = main.call("_native_game")
	if g == null or not bool(g.call("has", BREATH)):
		return
	var hero: Node3D = main.walker
	var who: Array = [hero, main.get("follower_piece")]
	for piece: Variant in main.get("folk"):
		if is_instance_valid(piece) and (piece as Node3D).position.distance_to(hero.position) < BREATH_REACH \
				and not bool(main.call("_target_foe", piece)):
			who.append(piece)
			if who.size() >= BREATHING_MOST:
				break
	for piece: Variant in who:
		if not is_instance_valid(piece) or not (piece as Node3D).is_visible_in_tree() or bool(piece.get_meta("dead", false)) \
				or clock < float(piece.get_meta("breath_at", 0.0)):
			continue
		var first: bool = not piece.has_meta("breath_at")
		piece.set_meta("breath_at", clock + randf_range(BREATH_EVERY.x, BREATH_EVERY.y) * (randf() if first else 1.0))
		if first:
			continue
		var known: bool = (main.get("trail_points") as Dictionary).has(String(main.call("worn_app", piece)))
		var mouth := _mouth(g, piece)
		if mouth != 0:
			main.call("_spray", g, piece, [0.0, BREATH, mouth, 1])
		if not known:
			break  # (its model's record was read just now: the others at the next look)


## The hardpoint an actor breathes from: its mouth, else its head; 0 none.
func _mouth(g: Object, piece: Node3D) -> int:
	var app := String(main.call("worn_app", piece))
	if app.is_empty():
		return 0
	var has: Array = (main.call("hardpoints_of", g, app) as Array).map(func(h: Dictionary) -> int: return int(h.get("hash", 0)))
	for name in ["hp_mouth", "hp_head"]:
		var hash := int(ClassDB.class_call_static("D3Game", "hash33", name))
		if hash in has:
			return hash
	return 0


## The weather's own sound, looped (once it is read, when it is met in play).
func _put_sound() -> void:
	var sound := String(info.get("sound", ""))
	if not sound.ends_with(".snd") or main.get("audio") == null:
		return
	var at := shown
	if not starting and bool(main.live_reader.call("postpone", "sound", sound, func() -> void:
			if shown == at and player == null:
				_put_sound())):
		return
	var pick: Dictionary = main.audio.call("background_pick", sound, starting)
	if pick.is_empty():
		return
	player = AudioStreamPlayer.new()
	player.volume_db = float(pick["volume_db"])
	player.pitch_scale = float(pick["pitch"])
	player.bus = main.audio.call("dsp_bus", pick["info"], "Effects", player) if AudioServer.get_bus_index("Effects") != -1 \
			else "Master"
	player.stream = pick["stream"]
	add_child(player)
	player.play()


## A weather's particle (eType 9: drops its .phy moves, native D3Particles), or null.
func _weather_particle(g: Object, part: String) -> Node3D:
	var infos: Dictionary = main.get("particle_infos")
	if not infos.has(part):
		infos[part] = g.call("particle_info", part)
	var data: Dictionary = (infos[part] as Dictionary).duplicate()
	if data.is_empty():
		return null
	data["hold_frames"] = true  # its sheets' frames are variants: one each, kept (particle_system.gd)
	return main.ParticleSystem.build(g, part, func(tex: String) -> Array: return main.call("_particle_texture", g, tex), data)


## A weather with the Causes Ripples flag (bit 1) keeps 75 x its intensity rain impacts alive on the ground round the
## hero (braki2 _opis_left_actors 9). Ours: which system it is (by its name; the globals' field is not found) and how far
## they fall. The system itself is born nowhere (its count is 0): it is given the ground's points to be born on, a
## share of them far below by the intensity.
const RIPPLES := 2
const RAIN_IMPACT := "Particle\\g_rainImpact.prt"
const SPLASHES := 75
const SPLASH_REACH := 60.0
const SPLASH_EVERY := 0.1
const SPLASH_POINTS := 150
const BORN_ON_POINTS := 6       # an emitter type that takes set_emitter_triangles
var splashes: Node3D = null
var splash_at := 0.0


## How strongly the rain makes rings on the water, 0 when this weather makes none (ripple_maps.gd).
func ripples() -> float:
	return intensity() if int(info.get("flags", 0)) & RIPPLES != 0 else 0.0


func _splash() -> void:
	var wanted: bool = int(info.get("flags", 0)) & RIPPLES != 0 and intensity() > 0.01 and main.get("walk_map") != null \
			and not main.walk_map.is_empty()
	if not wanted:
		if splashes != null and is_instance_valid(splashes):
			splashes.visible = false
		return
	if splashes == null or not is_instance_valid(splashes):
		var g: Object = main.call("_native_game")
		if g == null or not bool(g.call("has", RAIN_IMPACT)) or main.walker.get_parent() == null:
			return
		var data: Dictionary = (g.call("particle_info", RAIN_IMPACT) as Dictionary).duplicate(true)
		data["emitter_type"] = BORN_ON_POINTS
		data["curves"]["system_count"]["nodes"] = [[0.0, float(SPLASHES), float(SPLASHES)]]
		splashes = main.ParticleSystem.build(g, RAIN_IMPACT, func(tex: String) -> Array: return main.call("_particle_texture", g, tex), data)
		if splashes == null:
			info["flags"] = int(info["flags"]) & ~RIPPLES
			return
		main.walker.get_parent().add_child(splashes)
		splash_at = 0.0
		_splash_points()
		if splashes.has_method("start"):
			splashes.call("start")
	splashes.visible = true
	if clock >= splash_at:
		_splash_points()


## Where the next drops hit: the ground's height at random places round the hero.
func _splash_points() -> void:
	splash_at = clock + SPLASH_EVERY
	var at: Vector3 = main.walker.position
	splashes.position = at
	var points := PackedVector3Array()
	var falling := intensity()
	for i in SPLASH_POINTS:
		var p := at + Vector3(randf_range(-SPLASH_REACH, SPLASH_REACH), randf_range(-SPLASH_REACH, SPLASH_REACH), 0.0)
		var ground := float(main.walk_map.height_at(p)) if (i + 0.5) / SPLASH_POINTS < falling else NAN
		p.z = ground if not is_nan(ground) else at.z - 1000.0  # (no known ground there: unseen)
		p -= at
		points.append_array([p, p + Vector3(0.02, 0, 0), p + Vector3(0, 0.02, 0)])
	splashes.sim.call("set_emitter_triangles", points)


func _stop() -> void:
	if splashes != null and is_instance_valid(splashes):
		splashes.queue_free()
	splashes = null
	if particle != null and is_instance_valid(particle):
		particle.queue_free()
	if sky != null and is_instance_valid(sky):
		sky.queue_free()
	sky = null
	particle = null  # one never put in a world is freed above too
	if player != null:
		player.queue_free()
	player = null
	next_strike = INF
	strike_now = false


func _delay() -> float:
	return float(info.get("lightning_delay", 0.0)) + randf() * float(info.get("lightning_delay_delta", 0.0))


func _fog(on: bool, colour: Color, span: Vector2, most := 1.0) -> void:
	var env: Environment = main.get("scene_env")
	if env == null:
		_height_fog(false, colour, Vector2.ZERO, Vector2.ZERO, 0.0)
		return
	env.fog_enabled = on
	if on:
		env.fog_mode = Environment.FOG_MODE_DEPTH
		env.fog_sky_affect = 0.0  # the background (the void beyond the scenes) stays as it is
		env.fog_light_color = colour
		env.fog_density = FOG_MOST * most
		env.fog_depth_curve = 1.0
		env.fog_depth_begin = span.x
		env.fog_depth_end = maxf(span.y, span.x + 1.0)
		env.fog_height_density = 0.0  # (height fog: _height_fog)
	if not on:
		_height_fog(false, colour, Vector2.ZERO, Vector2.ZERO, 0.0)


## A set's height fog band: none when the set is not fogged or the band has no width.
static func _band(set: Dictionary) -> Vector2:
	var band: Vector2 = set.get("height_fog", Vector2.ZERO)
	return band if bool(set.get("fogged", false)) and absf(band.x - band.y) > 0.01 else Vector2.ZERO


func _apply() -> void:
	var params: Array = info.get("params", [])
	if params.size() < 2:
		seen = {}
		_height_fog(false, Color.BLACK, Vector2.ZERO, Vector2.ZERO, 0.0)
		return
	var k := intensity()
	var dry: Dictionary = params[0]
	var wet: Dictionary = params[1]
	var fogged := bool(dry["fogged"]) or bool(wet["fogged"])
	var span := _zoomed(dry).lerp(_zoomed(wet), k)
	var colour := (dry["fog_color"] as Color).lerp(wet["fog_color"], k)
	var most := 1.0 if fogged else 0.0
	if blend < 1.0:  # on its way from the weather before
		most = lerpf(float(left["most"]), most, blend)
		if float(left["most"]) > 0.0:
			span = (left["span"] as Vector2).lerp(span, blend) if fogged else left["span"]
			colour = (left["colour"] as Color).lerp(colour, blend) if fogged else left["colour"]
	seen["most"] = most
	seen["span"] = span
	seen["colour"] = colour
	_fog(most > 0.001, colour, span, most)
	_height_fog(fogged, colour, _band(dry), _band(wet), k)
	_lights(dry, wet, k)


## The height fog pass (height_fog.gdshader) on the camera: the band of whichever set has one (both:
## blended), faded by the share of the blend whose set has one; hidden when none.
var height_fog_node: MeshInstance3D = null


func _height_fog(on: bool, colour: Color, dry: Vector2, wet: Vector2, k: float) -> void:
	var has_dry := dry != Vector2.ZERO
	var has_wet := wet != Vector2.ZERO
	var share := lerpf(1.0 if has_dry else 0.0, 1.0 if has_wet else 0.0, k) if on else 0.0
	var band: Vector2 = dry.lerp(wet, k) if has_dry and has_wet else (dry if has_dry else wet)
	if blend < 1.0 and float(left.get("height", 0.0)) > 0.001:  # the band of the weather before
		band = (left["band"] as Vector2).lerp(band, blend) if share > 0.001 else left["band"]
	if blend < 1.0:
		share = lerpf(float(left.get("height", 0.0)), share, blend)
	seen["height"] = share
	seen["band"] = band
	if share <= 0.001:
		if height_fog_node != null and is_instance_valid(height_fog_node):
			height_fog_node.visible = false
		return
	var cam: Camera3D = main.get("camera")
	if cam == null or not is_instance_valid(cam):
		return
	if height_fog_node == null or not is_instance_valid(height_fog_node) or height_fog_node.get_parent() != cam:
		if height_fog_node != null and is_instance_valid(height_fog_node):
			height_fog_node.queue_free()
		height_fog_node = MeshInstance3D.new()
		height_fog_node.name = "HeightFog"
		height_fog_node.mesh = QuadMesh.new()
		height_fog_node.extra_cull_margin = 16384.0  # (drawn over the whole screen wherever it stands)
		height_fog_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mat := ShaderMaterial.new()
		mat.shader = load("res://viewer/height_fog.gdshader")
		mat.render_priority = -100  # (before the other see-through things: effects stay over the fog)
		height_fog_node.material_override = mat
		height_fog_node.position = Vector3(0, 0, -1)
		cam.add_child(height_fog_node)
	var mat: ShaderMaterial = height_fog_node.material_override
	mat.set_shader_parameter("fog_colour", colour)
	mat.set_shader_parameter("top", maxf(band.x, band.y))
	mat.set_shader_parameter("bottom", minf(band.x, band.y))
	mat.set_shader_parameter("strength", share)
	height_fog_node.visible = true


## A set's fog distances at the camera's zoom: the normal ones toward its zoom fog ones.
func _zoomed(set: Dictionary) -> Vector2:
	var normal: Vector2 = set["fog"]
	var zoom: Vector2 = set.get("zoom_fog", Vector2.ZERO)
	if zoom == Vector2.ZERO:
		return normal
	var cam: Node = main.get("camera")
	var z := clampf(float(cam.get("zoom_z")), 0.0, 1.0) if cam != null else 0.0
	return normal.lerp(zoom, z)


## --- The weather's lights (braki2 319) ---
const SUN_ENERGY := 1.2        # the sun's strength for a .lit intensity of 1 (ours)
const SUN_MOST := 75.0         # the altitude's clamp (degrees)
const DEFAULT_PLAYER_LIGHT := "Light\\D3PlayerLight_Scene.lit"
const DEFAULT_PLAYER_LIGHT_ACTOR := "Light\\D3PlayerLight_Actor.lit"
var sun_default := {}          # the scene sun as _build_scene made it, put back without a weather
var hero_lights: Array = []    # the lights on the hero
var hero_body := ""            # what they were made for: the player light, the head light, the hero
var hero_own := ""          # the one for the actors
var hero_head := ""
var hero_id := 0
var sun_colour_key := ""
var actor_colour_key := ""
var wet_lights := false        # the wet set's lights shown (switched at WET_ON, back at WET_OFF)
var sun_shown := Vector3(NAN, NAN, NAN)  # altitude, azimuth, shadow last put on the sun
const WET_ON := 0.55
const WET_OFF := 0.45


func _lights(dry: Dictionary, wet: Dictionary, k: float) -> void:
	var sun: DirectionalLight3D = main.get("scene_sun")
	if sun == null or not is_instance_valid(sun) or not dry.has("sun"):
		return
	if sun_default.is_empty():
		sun_default = {"basis": sun.basis, "colour": sun.light_color, "energy": sun.light_energy,
				"shadow": sun.shadow_opacity}
	var a: Vector2 = dry["sun"]
	var b: Vector2 = wet["sun"]
	var alt := deg_to_rad(clampf(lerpf(a.x, b.x, k), 0.0, SUN_MOST))
	var az := lerp_angle(deg_to_rad(a.y), deg_to_rad(b.y), k)
	var shadow := clampf(lerpf(float(dry.get("shadow_strength", 1.0)), float(wet.get("shadow_strength", 1.0)), k), 0.0, 1.0)
	if blend < 1.0 and left.has("sun"):
		var from: Vector3 = left["sun"]
		alt = lerpf(from.x, alt, blend)
		az = lerp_angle(from.y, az, blend)
		shadow = lerpf(from.z, shadow, blend)
	var now := Vector3(alt, az, shadow)
	seen["sun"] = now
	if not now.is_equal_approx(sun_shown):
		sun_shown = now
		# the game's direction (+z up) in Godot's (+y up): (x, y, z) -> (x, z, -y), as the world's StoredAxes
		var to_sun := Vector3(cos(alt) * cos(az), cos(alt) * sin(az), sin(alt))
		sun.basis = Basis.looking_at(-Vector3(to_sun.x, to_sun.z, -to_sun.y), Vector3.UP)
		sun.shadow_opacity = shadow
	if k >= WET_ON:
		wet_lights = true
	elif k <= WET_OFF:
		wet_lights = false
	var set: Dictionary = wet if wet_lights else dry
	var g: Object = main.call("_native_game")
	var sun_lit := String(set.get("sun_light_scene", ""))
	if sun_lit.is_empty():
		sun_lit = String(set.get("sun_light_actor", ""))
	# the game has a sun for the scenes and one for the actors, each falling on its own (light_curves.gd
	# layers_of); one alone falls on all
	var actor_lit := String(set.get("sun_light_actor", ""))
	if (sun_lit != sun_colour_key or actor_lit != actor_colour_key) and g != null:
		sun_colour_key = sun_lit
		actor_colour_key = actor_lit
		if actor_lit == sun_lit or _lit_state(g, actor_lit).is_empty() or _lit_state(g, sun_lit).is_empty():
			actor_lit = ""
		var state := _lit_state(g, sun_lit)
		var colour: Variant = main.call("_first_node", state, "color", null) if not state.is_empty() else null
		sun.light_color = Color(colour.r, colour.g, colour.b) if colour is Color else sun_default["colour"]
		sun.light_energy = clampf(float(main.call("_first_node", state, "intensity", 1.0)) * SUN_ENERGY, 0.2, 2.5) \
				if not state.is_empty() else float(sun_default["energy"])
		if main.get("light_curves") != null:  # (some suns waver)
			if state.is_empty():
				main.light_curves.call("drop", sun)
				sun.light_specular = 1.0
			else:
				main.light_curves.call("add", sun, (main.get("light_infos") as Dictionary)[sun_lit], false, SUN_ENERGY, 0.2, 2.5)
		_actor_sun(sun, actor_lit)
	if actor_sun != null and is_instance_valid(actor_sun):
		actor_sun.basis = sun.basis
		actor_sun.visible = sun.visible
		actor_sun.shadow_enabled = sun.shadow_enabled
		actor_sun.shadow_opacity = sun.shadow_opacity
	_hero_lights(g, set)


var actor_sun: DirectionalLight3D = null


## The sun of the actors beside the scene's, or none ("").
func _actor_sun(sun: DirectionalLight3D, lit: String) -> void:
	if actor_sun != null and is_instance_valid(actor_sun):
		main.light_curves.call("drop", actor_sun)
		actor_sun.queue_free()
	actor_sun = null
	if lit.is_empty() or sun.get_parent() == null:
		sun.light_cull_mask = 0xFFFFF
		return
	actor_sun = DirectionalLight3D.new()
	actor_sun.name = "ActorSun"
	actor_sun.directional_shadow_mode = sun.directional_shadow_mode
	actor_sun.directional_shadow_max_distance = sun.directional_shadow_max_distance
	actor_sun.shadow_bias = sun.shadow_bias
	actor_sun.shadow_normal_bias = sun.shadow_normal_bias
	sun.get_parent().add_child(actor_sun)
	main.light_curves.call("add", actor_sun, (main.get("light_infos") as Dictionary)[lit], false, SUN_ENERGY, 0.2, 2.5)


func _lit_state(g: Object, lit: String) -> Dictionary:
	if lit.is_empty() or not bool(g.call("has", lit)):
		return {}
	var infos: Dictionary = main.get("light_infos")
	if not infos.has(lit):
		infos[lit] = g.call("light_info", lit)
	var states: Array = (infos[lit] as Dictionary).get("states", [])
	return states[0] if not states.is_empty() else {}


func _hero_lights(g: Object, set: Dictionary) -> void:
	var walker: Node3D = main.get("walker")
	if g == null or walker == null or not is_instance_valid(walker):
		return
	var body := String(set.get("player_light_scene", ""))
	var own := String(set.get("player_light_actor", ""))  # as the suns: one for the scenes, one for the actors
	if body.is_empty():
		body = DEFAULT_PLAYER_LIGHT
	if own.is_empty():
		own = DEFAULT_PLAYER_LIGHT_ACTOR
	if own == body:
		own = ""
	var head := String(set.get("head_light", ""))
	var id := walker.get_instance_id()
	if body == hero_body and own == hero_own and head == hero_head and id == hero_id:
		var whole := true
		for l: Variant in hero_lights:
			if not is_instance_valid(l):
				whole = false
				break
		if whole:
			return
	_drop_hero_lights()
	hero_body = body
	hero_own = own
	hero_head = head
	hero_id = id
	var actor := String(walker.get_meta("actor", ""))
	var app := String((g.call("actor_info", actor) as Dictionary).get("appearance", "")) if not actor.is_empty() and bool(g.call("has", actor)) else ""
	for pair: Array in [[body, "hp_light"], [own, "hp_light"], [head, "hp_head"]]:
		if String(pair[0]).is_empty() or not bool(g.call("has", String(pair[0]))):
			continue
		var light: Light3D = main.call("game_light", g, String(pair[0]))
		if light == null:
			continue
		light.name = "WeatherLight_" + String(pair[1])
		var hash := int(ClassDB.class_call_static("D3Game", "hash33", String(pair[1])))
		if app.is_empty() or not bool(main.call("_mount_on_hardpoint", g, walker, app, hash, light)):
			walker.add_child(light)  # (no such hardpoint: on the hero itself)
		hero_lights.append(light)


func _drop_hero_lights() -> void:
	for l: Variant in hero_lights:
		if is_instance_valid(l):
			(l as Node).queue_free()
	hero_lights.clear()
	hero_body = ""
	hero_own = ""
	hero_head = ""
	hero_id = 0


## No weather: the scene sun as it was made, no light on the hero.
func _no_lights() -> void:
	_drop_hero_lights()
	sun_colour_key = ""
	actor_colour_key = ""
	sun_shown = Vector3(NAN, NAN, NAN)
	var sun: DirectionalLight3D = main.get("scene_sun")
	if sun_default.is_empty() or sun == null or not is_instance_valid(sun):
		return
	if main.get("light_curves") != null:
		main.light_curves.call("drop", sun)
		_actor_sun(sun, "")
	sun.light_cull_mask = 0xFFFFF
	sun.basis = sun_default["basis"]
	sun.light_color = sun_default["colour"]
	sun.light_energy = float(sun_default["energy"])
	sun.light_specular = 1.0
	sun.shadow_opacity = float(sun_default["shadow"])


func _process(delta: float) -> void:
	var now := intensity()
	if absf(now - told) > 0.002:
		told = now
		RenderingServer.global_shader_parameter_set(&"weather", now)  # clouds.gdshader
	clock += delta
	if has_pending and clock - shown_at >= MIN_HOLD:
		_set_base(pending)
	place_wait -= delta
	if place_wait <= 0.0 and not world.is_empty():
		place_wait = 0.25
		_look_round()
		if _due() != file:
			_show(main.call("_native_game"), _due())
	_blow(delta)
	if info.is_empty() or main == null or main.get("walker") == null or not is_instance_valid(main.walker):
		return
	_breathe()
	_splash()
	if sky != null and is_instance_valid(sky):
		if sky.get_parent() == null and main.walker.get_parent() != null:
			main.walker.get_parent().add_child(sky)
		sky.position = main.walker.position
	if blend < 1.0:
		var speed := float(info.get("blend_speed", 0.0))
		blend = minf(blend + speed * BLEND_FRAMES * delta, 1.0) if speed > 0.0 else 1.0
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
			if main.get("light_curves") != null:
				main.light_curves.call("add", sky, l)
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
