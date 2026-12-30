## Music, ambience and voices of a world, read from the game folder through the native D3Game.
##
## A world names its music (.mus) and its ambience (.ams). The music is a playlist: each entry is a
## sample of a sound bank (by its hash) with a start position drawn from [start, start + delta) and an
## end position (in samples at 44,100 Hz), faded in and out over its fade times (ticks, 60 a second);
## entries follow each other in random order after the playlist's delay. The ambience loops its
## background sound and plays its random sounds now and then. A sound (.snd) picks one of its
## permutations by weight. Samples come back as Ogg Vorbis files or as 16-bit PCM (see D3Game.sound_sample).
extends Node

const SAMPLE_RATE := 44100.0
const TICK := 1.0 / 60.0
const SILENT_DB := -60.0
const BUS_VOLUME := { "Music": -4.0, "Ambience": -2.0, "Voice": 0.0, "Effects": -2.0 }
## The bus a sound (.snd) plays on, by its record's type (an effect, music, narration, ambience, interface).
const TYPE_BUS: Array[String] = ["Effects", "Music", "Voice", "Ambience", "Effects"]
const TYPE_AMBIENT := 3
## Ducking (braki2 416): while a sound with a duck amount below 0 plays, a global level goes down to the
## deepest such amount at 12 dB a second, and back at 9; it lowers what neither is of the ambient type, ducks
## others itself nor has its "not ducked" flag. The lowered ones play on their bus's "…Ducked" branch.
const DUCK_DOWN := 12.0
const DUCK_BACK := 9.0
const DUCKED := "Ducked"
const VOICE_DUCK := -7.0  # a spoken line, played from its bank: the amount of nearly every dialogue record
const WORLD_BUS := "AmbienceWorld"  # ambient sounds with a place: with the reverb, unlike the background
const PLACED_BUS := "EffectsWorld"  # effects with a place: so too, unlike the interface's
const DUCKED_BUSES: Array[String] = ["Music", "Voice", "Effects", PLACED_BUS]
var duckers: Array = []      # the players looked at for ducking (sfx.gd and emitters.gd add theirs)
var duck_level := 0.0
var play_near := Callable()  # (sound, random row): a random ambient sound at a place around the hero (main.gd)

var g: Object = null
## (kind, name, then) -> whether the file is still to be read, `then` called once it is (live_reader.gd
## postpone, set by main.gd); invalid: everything is read when it is wanted.
var fetch := Callable()
var music_player: AudioStreamPlayer
var ambient_player: AudioStreamPlayer
var voice_player: AudioStreamPlayer
var effect_players: Array[AudioStreamPlayer] = []
var music := {}
var ambient := {}
var music_volume := 0.0
var music_end := -1.0        # playback position (seconds) where the current entry fades out
var music_wait := -1.0       # seconds left before the next entry
var random_wait: Array[float] = [-1.0, -1.0]
var fade: Tween = null
var muted := false
var streams := {}            # "bank|hash" -> AudioStream (null when unreadable)
var menu_on := false         # the menus' music plays (the start screens, the loading screen)

## The menus' music: the game's title screen playlist (music_titlescreen.mus, 9 entries of the title
## and credits bank), played like a world's; it goes on through the loading screen until the world's
## own music starts (start_world). The choice of that playlist is ours.
const MENU_MUSIC := "Music\\music_titlescreen.mus"
## The buttons' sounds (Sound\\UI_*.snd, the game's): a click, the start screens' click, a light
## mouse-over. Which goes with which button is ours.
const CLICK := "Sound\\UI_Generic_Button_Click.snd"
const MENU_CLICK := "Sound\\UI_Console_mainMenu_click.snd"
const HOVER := "Sound\\UI_Console_mouseover_light.snd"


func _ready() -> void:
	music_player = _player("Music")
	ambient_player = _player("Ambience")
	voice_player = _player("Voice")
	for i in 4:
		effect_players.append(_player("Effects"))
	_branch(PLACED_BUS, "Effects")
	for b: String in DUCKED_BUSES:
		_branch(b + DUCKED, b)
	duckers.append_array(effect_players)
	duckers.append(voice_player)


func _player(bus: String) -> AudioStreamPlayer:
	if AudioServer.get_bus_index(bus) == -1:
		AudioServer.add_bus()
		var at := AudioServer.bus_count - 1
		AudioServer.set_bus_name(at, bus)
		AudioServer.set_bus_send(at, "Master")
		AudioServer.set_bus_volume_db(at, BUS_VOLUME.get(bus, 0.0))
	var p := AudioStreamPlayer.new()
	p.bus = bus
	add_child(p)
	return p


## A bus that plays into another.
func _branch(bus: String, into: String) -> void:
	if AudioServer.get_bus_index(bus) == -1:
		AudioServer.add_bus()
		AudioServer.set_bus_name(AudioServer.bus_count - 1, bus)
		AudioServer.set_bus_send(AudioServer.bus_count - 1, into)


func world_bus() -> void:
	_branch(WORLD_BUS, "Ambience")


## The bus that plays into `bus` as heard from out of sight (braki2 416): duller and quieter by numbers of ours.
const MUFFLED := "Muffled"
const MUFFLED_HZ := 900.0
const MUFFLED_DB := -8.0
func muffled(bus: String) -> String:
	var name := bus + MUFFLED
	if AudioServer.get_bus_index(name) == -1 and AudioServer.get_bus_index(bus) != -1:
		_branch(name, bus)
		var at := AudioServer.get_bus_index(name)
		AudioServer.set_bus_volume_db(at, MUFFLED_DB)
		var low := AudioEffectLowPassFilter.new()
		low.cutoff_hz = MUFFLED_HZ
		AudioServer.add_bus_effect(at, low)
	return name


## A bus with a sound's own effects (its record's: filters, distortion, echo..) that plays into `bus`; `bus` itself
## when it has none, or when all DSP_MOST of them are being heard. `player` is the one that will play there. Copies
## of a sound share theirs, so their parameters' random spread is drawn once a bus (ours).
const DSP_MOST := 16
var dsp_slots: Array = []  # {"bus", "sound" (its info), "into", "players": instance ids}
func dsp_bus(info: Dictionary, bus: String, player: Node) -> String:
	var wanted: Array = info.get("dsp", [])
	if wanted.is_empty() or AudioServer.get_bus_index(bus) == -1:
		return bus
	var slot := {}
	for s: Dictionary in dsp_slots:
		if s["into"] == bus and is_same(s["sound"], info):
			slot = s
			break
	if slot.is_empty():
		var made: Array[AudioEffect] = []
		for e: Array in wanted:
			var effect := dsp_effect(int(e[0]), e[1], e[2])
			if effect != null:
				made.append(effect)
		if made.is_empty():
			return bus
		if dsp_slots.size() < DSP_MOST:
			world_bus()  # (a bus plays only into one made before it)
			slot = {"bus": "Dsp%02d" % dsp_slots.size()}
			_branch(slot["bus"], bus)
			dsp_slots.append(slot)
		else:
			for s: Dictionary in dsp_slots:
				if not _dsp_heard(s):
					slot = s
					break
			if slot.is_empty():
				return bus
		var at := AudioServer.get_bus_index(slot["bus"])
		while AudioServer.get_bus_effect_count(at) > 0:
			AudioServer.remove_bus_effect(at, 0)
		for effect in made:
			AudioServer.add_bus_effect(at, effect)
		AudioServer.set_bus_send(at, bus)
		slot["sound"] = info
		slot["into"] = bus
		slot["players"] = {}
	slot["players"][player.get_instance_id()] = true
	return slot["bus"]


func _dsp_heard(slot: Dictionary) -> bool:
	for id: int in (slot["players"] as Dictionary).keys():
		var p: Object = instance_from_id(id) if is_instance_id_valid(id) else null
		if p != null and String(p.get("bus")).begins_with(slot["bus"]) \
				and (bool(p.get("playing")) or Time.get_ticks_msec() < int(p.get_meta("busy", 0))):
			return true
		(slot["players"] as Dictionary).erase(id)
	return false


## An effect of a sound's record, by its type (native/src/d3/sound.h SoundDsp) and parameters (each `least` and up
## to `more` added); null for the two no record has (flange, reverb) and an unknown one. Ours: how Godot's stand for them
## (its filters' resonance, an equaliser's ten bands for the one of any frequency).
static func dsp_effect(type: int, least: PackedFloat32Array, more: PackedFloat32Array) -> AudioEffect:
	var v: Array[float] = []
	for k in least.size():
		v.append(least[k] + randf() * more[k])
	match type:
		0:  # dry, three wet mixes, delay (ms), rate (Hz), depth, feedback
			var c := AudioEffectChorus.new()
			c.voice_count = 3
			c.dry = clampf(v[0], 0.0, 1.0)
			c.wet = 1.0
			for k in 3:
				c.set_voice_level_db(k, linear_to_db(clampf(v[1 + k], 0.0001, 1.0)))
				c.set_voice_delay_ms(k, clampf(v[4], 0.0, 50.0))
				c.set_voice_rate_hz(k, clampf(v[5], 0.1, 20.0))
				c.set_voice_depth_ms(k, clampf(v[6], 0.0, 1.0) * CHORUS_DEPTH)
				c.set_voice_cutoff_hz(k, 20500.0)
			return c
		1:  # threshold (dB), attack (ms), release (ms), make-up gain (dB)
			var c := AudioEffectCompressor.new()
			c.threshold = clampf(v[0], -60.0, 0.0)
			c.attack_us = clampf(v[1] * 1000.0, 20.0, 2000.0)
			c.release_ms = clampf(v[2], 20.0, 2000.0)
			c.gain = clampf(v[3], -20.0, 20.0)
			return c
		2:  # how much
			var d := AudioEffectDistortion.new()
			d.mode = AudioEffectDistortion.MODE_OVERDRIVE
			d.drive = clampf(v[0], 0.0, 1.0)
			return d
		3:  # delay (ms), what is left each time round, channels, dry, wet
			var d := AudioEffectDelay.new()
			d.dry = clampf(v[3], 0.0, 1.0)
			d.tap1_active = true
			d.tap1_delay_ms = clampf(v[0], 0.0, 1500.0)
			d.tap1_level_db = linear_to_db(clampf(v[4], 0.0001, 1.0))
			d.tap1_pan = 0.0
			d.tap2_active = false
			d.feedback_active = v[1] > 0.0
			d.feedback_delay_ms = d.tap1_delay_ms
			d.feedback_level_db = linear_to_db(clampf(v[1], 0.0001, 0.95))
			d.feedback_lowpass = 16000.0
			return d
		5, 6, 7:  # cutoff (Hz), resonance (1: none)
			var f: AudioEffectFilter = AudioEffectHighPassFilter.new() if type == 5 else AudioEffectLowPassFilter.new()
			f.cutoff_hz = clampf(v[0], 10.0, 20500.0)
			f.resonance = clampf(0.5 * v[1], 0.5, 1.0) if type != 7 else 0.5
			f.db = AudioEffectFilter.FILTER_12DB
			return f
		8:  # centre (Hz), width (octaves), gain (1: unchanged)
			var q := AudioEffectEQ10.new()
			var gain := linear_to_db(clampf(v[2], 0.05, 6.0))
			for band in q.get_band_count():
				var off := absf(log(31.25 * pow(2.0, band) / maxf(v[0], 20.0)) / log(2.0))
				q.set_band_gain_db(band, gain * exp(-pow(off / maxf(v[1] * 0.5, 0.5), 2.0)))
			return q
	return null
const CHORUS_DEPTH := 20.0  # ms at a depth of 1


## The pitch a sound's Doppler factor gives, its source coming nearer at `speed` units a second.
const SOUND_SPEED := 1125.0  # units a second: a unit taken for a foot (ours)
static func doppler_pitch(factor: float, speed: float) -> float:
	return clampf(SOUND_SPEED / maxf(SOUND_SPEED - factor * speed, 1.0), 0.5, 2.0)


## The bus for a sound's record; `placed`: it has a place in the world.
static func bus_for(info: Dictionary, placed := false) -> String:
	var type := int(info.get("type", 0))
	var bus: String = TYPE_BUS[type] if type >= 0 and type < TYPE_BUS.size() else "Effects"
	if type == TYPE_AMBIENT:
		return WORLD_BUS if placed and AudioServer.get_bus_index(WORLD_BUS) != -1 else bus
	if placed and bus == "Effects":
		bus = PLACED_BUS
	return bus if float(info.get("duck", 0.0)) < 0.0 or int(info.get("flags", 0)) & SND_NOT_DUCKED else bus + DUCKED


func _duck(delta: float) -> void:
	var deepest := 0.0
	for p: Node in duckers:
		if is_instance_valid(p) and bool(p.get("playing")):
			deepest = minf(deepest, float(p.get_meta("duck", 0.0)))
	var next := duck_toward(duck_level, deepest, delta)
	if next == duck_level:
		return
	duck_level = next
	for b: String in DUCKED_BUSES:
		var at := AudioServer.get_bus_index(b + DUCKED)
		if at != -1:
			AudioServer.set_bus_volume_db(at, duck_level)


static func duck_toward(level: float, deepest: float, delta: float) -> float:
	if deepest < 0.0 and deepest < level:
		return maxf(deepest, level - DUCK_DOWN * delta)
	return minf(minf(deepest, 0.0), level + DUCK_BACK * delta)


## The reverb of the place the hero stands in (.rev), on the sounds that have a place. The files hold the
## usual environmental reverb properties; what the engine's reverb makes of them is ours: its feedback from
## the decay time (its delay lines are about 0.031 s long), its damping from the decay of the high notes, its
## strength from the room's and the late reverb's levels; no early reflections of their own.
const REVERB_LINE := 0.031
const REVERB_LEAST := 0.01
var reverb_file := ""
var world_reverb := ""
var reverbs: Array[AudioEffectReverb] = []


static func reverb_values(info: Dictionary) -> Dictionary:
	var wet := db_to_linear(float(info.get("room", -100.0)) + float(info.get("reverb", 0.0)))
	var decay := clampf(float(info.get("decay_time", 1.0)), 0.1, 10.0)
	return {"wet": clampf(wet, 0.0, 0.7), "room_size": clampf((pow(10.0, -3.0 * REVERB_LINE / decay) - 0.7) / 0.28, 0.0, 1.0),
			"damping": clampf(1.0 - float(info.get("decay_hf_ratio", 1.0)), 0.0, 1.0),
			"spread": clampf(float(info.get("diffusion", 1.0)), 0.0, 1.0),
			"predelay_msec": clampf(float(info.get("reverb_delay", 0.02)) * 1000.0, 20.0, 300.0)}


func set_reverb(file: String) -> void:
	if g == null or file == reverb_file:
		return
	reverb_file = file
	if reverbs.is_empty():
		world_bus()
		for b: String in [PLACED_BUS, WORLD_BUS]:
			var fx := AudioEffectReverb.new()
			fx.predelay_feedback = 0.0
			fx.dry = 1.0
			AudioServer.add_bus_effect(AudioServer.get_bus_index(b), fx, 0)
			reverbs.append(fx)
	var values := reverb_values(scene_info("reverb", file))
	var heard: bool = values["wet"] >= REVERB_LEAST
	for i in reverbs.size():
		for k: String in values:
			reverbs[i].set(k, values[k])
		AudioServer.set_bus_effect_enabled(AudioServer.get_bus_index([PLACED_BUS, WORLD_BUS][i]), 0, heard)


## Starts the music and ambience a world names (world_info "music" and "ambient").
## The world's music and ambience read and the ambience decoded ahead (no node touched: main.gd runs
## it on a thread while the loading screen draws); start_world then finds the stream cached.
func prepare_world(game: Object, world: Dictionary) -> void:
	g = game
	var ams := String(world.get("ambient", ""))
	var info: Dictionary = g.call("ambient_info", ams) if not ams.is_empty() else {}
	var background := String(info.get("background", ""))
	prepared = {}
	if not background.is_empty():
		prepared[background] = background_pick(background, true)


var prepared: Dictionary = {}  # ambience sound -> its background_pick, decoded by prepare_world


func menu_music(game: Object) -> void:
	if menu_on or game == null:
		return
	stop()
	g = game
	if not g.call("has", MENU_MUSIC):
		return
	music = g.call("music_info", MENU_MUSIC)
	if not music.get("entries", []).is_empty():
		music_wait = 0.0
		menu_on = true


func start_world(game: Object, world: Dictionary) -> void:
	menu_on = false
	stop()
	g = game
	var mus := String(world.get("music", ""))
	var own: Dictionary = g.call("music_info", mus) if not mus.is_empty() else {}
	if loops(own):
		music = own
	else:
		overlay = own
	_intro(String(world.get("intro_music", "")), world.get("intro_cooldown", Vector2.ZERO))
	var ams := String(world.get("ambient", ""))
	ambient = g.call("ambient_info", ams) if not ams.is_empty() else {}
	world_music = mus
	world_ambient = ams
	music_file = mus
	ambient_file = ams
	world_reverb = String(world.get("reverb", ""))
	set_reverb(world_reverb)
	if not _playlist().get("entries", []).is_empty():
		music_wait = 0.0
	var background := String(ambient.get("background", ""))
	if not background.is_empty():
		var pick: Dictionary = prepared[background] if prepared.has(background) else background_pick(background)
		prepared = {}
		if not pick.is_empty():
			ambient_player.stream = pick["stream"]
			ambient_player.bus = dsp_bus(pick["info"], "Ambience", ambient_player)
			ambient_player.volume_db = float(pick["volume_db"])
			ambient_player.pitch_scale = float(pick["pitch"])
			ambient_player.play()
	_restart_randoms()


func _restart_randoms() -> void:
	for i in 2:
		random_wait[i] = random_period(ambient, i)
	fixed_wait = fixed_first(ambient)


## The world's intro music (its Environment's), once as the hero comes in, before the world's own; not again
## until its cool-down, a time between its two, has passed.
var intro_until := {}  # intro music -> when it may play again (seconds)


func _intro(file: String, cooldown: Vector2) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if file.is_empty() or now < float(intro_until.get(file, -1.0)):
		return
	var info := scene_info("music", file)
	if info.get("entries", []).is_empty():
		return
	overlay_next = overlay
	intro_until[file] = now + randf_range(cooldown.x, maxf(cooldown.x, cooldown.y))
	overlay = info
	intro_on = true


## The music and ambience follow the scene the hero stands in (braki 67): its scene specification's
## music and ambience, a field left empty keeping the world's. Asking for the music already playing does
## nothing; another fades the current one out over SCENE_FADE and starts its own playlist; another
## ambience fades the background loop over SCENE_FADE (out, then the new one in: ours, the game cross-fades)
## and restarts the two random-sound timers. A music that does not loop (its flag 0 off) plays each of its
## entries once over the looping one, which comes back after it.
const SCENE_FADE := 2.0
var world_music := ""     # the world's own music and ambience files
var world_ambient := ""
var music_file := ""      # the music and ambience now asked for
var ambient_file := ""
var ambient_fade: Tween = null


var scene_infos := {}   # "music:file", "ambient:file" -> music_info, ambient_info


## A music's or an ambience's record, read once ({} without a file).
func scene_info(kind: String, file: String) -> Dictionary:
	if file.is_empty():
		return {}
	var key := kind + ":" + file
	if not scene_infos.has(key):
		scene_infos[key] = g.call(kind + "_info", file)
	return scene_infos[key]


func scene_sound(mus: String, ams: String, rev := "") -> void:
	if menu_on or g == null:
		return
	set_reverb(rev if not rev.is_empty() else world_reverb)
	var want_music := mus if not mus.is_empty() else world_music
	var want_ambient := ams if not ams.is_empty() else world_ambient
	if want_music != music_file:
		if fetch.is_valid() and bool(fetch.call("music", want_music, Callable())):
			return  # being read: changed at a next asking
		music_file = want_music
		var next := scene_info("music", want_music)
		if not loops(next) and not next.get("entries", []).is_empty():
			overlay_next = {}
			if next == overlay:
				return  # it still plays
			overlay = next
			intro_on = false
			next = music
		elif intro_on and not overlay.is_empty():  # a world's intro music plays out first
			music = next
			return
		else:
			if next == music and not music.is_empty():
				return  # the looping one asked for again: it plays, or is back once the overlay has ended
			overlay = {}
		music_at = -1
		music_count = 0
		music_next = {}
		if music_player.playing:
			_fade_music(SILENT_DB, SCENE_FADE)
			fade.tween_callback(music_player.stop)
		music = next
		music_end = -1.0
		# (the next starts just after the old one's fade has stopped it)
		music_wait = SCENE_FADE + 0.25 if not _playlist().get("entries", []).is_empty() else -1.0
	if want_ambient != ambient_file:
		if fetch.is_valid() and bool(fetch.call("ambient", want_ambient, Callable())):
			return
		var next_ambient := scene_info("ambient", want_ambient)
		var background := String(next_ambient.get("background", ""))
		if fetch.is_valid() and bool(fetch.call("sound", background, Callable())):
			return  # being read: changed at a next asking (main.gd asks four times a second)
		ambient_file = want_ambient
		ambient = next_ambient
		var pick := background_pick(background)
		var s: AudioStream = pick.get("stream")
		if ambient_fade != null:
			ambient_fade.kill()
		ambient_fade = create_tween()
		if ambient_player.playing:
			ambient_fade.tween_property(ambient_player, "volume_db", SILENT_DB, SCENE_FADE / 2.0)
		ambient_fade.tween_callback(func() -> void:
			ambient_player.stop()
			ambient_player.stream = s
			if s != null:
				ambient_player.bus = dsp_bus(pick["info"], "Ambience", ambient_player)
				ambient_player.volume_db = SILENT_DB
				ambient_player.pitch_scale = float(pick["pitch"])
				ambient_player.play())
		if s != null:
			ambient_fade.tween_property(ambient_player, "volume_db", float(pick["volume_db"]), SCENE_FADE / 2.0)
		_restart_randoms()


## Everything stops, except the menus' music (it goes on through the loading screen).
func stop() -> void:
	for p: AudioStreamPlayer in [ambient_player, voice_player] + ([voice_tail] if voice_tail != null else []) + effect_players:
		if p != null:
			p.stop()
	random_wait = [-1.0, -1.0]
	fixed_wait = -1.0
	ambient = {}
	set_reverb("")
	if ambient_fade != null:
		ambient_fade.kill()
	if ambient_player != null:
		ambient_player.volume_db = 0.0
	if menu_on:
		return
	if music_player != null:
		music_player.stop()
	if fade != null:
		fade.kill()
	music = {}
	overlay = {}
	overlay_next = {}
	intro_on = false
	music_at = -1
	music_count = 0
	music_next = {}
	music_end = -1.0
	music_wait = -1.0
	music_randoms = [-1.0, -1.0]


func toggle_mute() -> bool:
	muted = not muted
	AudioServer.set_bus_mute(AudioServer.get_bus_index("Master"), muted)
	return muted


func _process(delta: float) -> void:
	_duck(delta)
	if music_wait >= 0.0:
		music_wait -= delta
		if music_wait < 0.0:
			_next_music()
	elif music_end > 0.0 and music_player.playing and music_player.get_playback_position() >= music_end:
		music_end = -1.0
		_fade_out_music()
	elif not music_player.playing and not _playlist().is_empty() and (fade == null or not fade.is_running()):
		var list := _playlist()
		music_end = -1.0  # (a sample over before its set end)
		if not overlay.is_empty() and music_count >= (overlay.get("entries", []) as Array).size():
			overlay = overlay_next  # each of its entries has played: back to the looping one
			overlay_next = {}
			intro_on = false
			music_at = -1
			music_count = 0
			music_wait = 0.0 if not _playlist().get("entries", []).is_empty() else -1.0
		else:
			music_wait = float(list.get("delay_min", 0.0)) + randf() * float(list.get("delay_delta", 0.0))
	for i in 2:
		if random_wait[i] >= 0.0:
			random_wait[i] -= delta
			if random_wait[i] < 0.0:
				_play_random((ambient.get("random", []) as Array)[i])
				random_wait[i] = random_period(ambient, i)
		if music_randoms[i] >= 0.0 and music_player.playing:  # the playlist's own stray sounds
			music_randoms[i] -= delta
			if music_randoms[i] < 0.0:
				var rows: Array = _playlist().get("random", [])
				if i < rows.size():
					play_sound(String(rows[i].get("sound", "")))
				music_randoms[i] = random_period(_playlist(), i)
	if fixed_wait >= 0.0:
		fixed_wait -= delta
		if fixed_wait < 0.0:
			play_sound(String(ambient.get("fixed", "")))
			fixed_wait = maxf(0.1, float(ambient.get("interval_length", 0.0)))


var fixed_wait := -1.0


## A random ambient sound: at a place around the hero when its record says how far (its radius), else 2D.
func _play_random(r: Dictionary) -> void:
	if play_near.is_valid() and float(r.get("radius_min", 0.0)) + float(r.get("radius_delta", 0.0)) > 0.0:
		play_near.call(String(r.get("sound", "")), r)
	else:
		play_sound(String(r.get("sound", "")))


## A place around `at` at a random sound's distance (its radius: a minimum and a random share of its delta).
static func around(at: Vector3, r: Dictionary) -> Vector3:
	var far := float(r.get("radius_min", 0.0)) + randf() * float(r.get("radius_delta", 0.0))
	return at + Vector3(far, 0, 0).rotated(Vector3(0, 0, 1), randf() * TAU)


## Seconds before an ambience's fixed-interval sound first plays (its offset); -1 without one.
static func fixed_first(info: Dictionary) -> float:
	return maxf(0.0, float(info.get("interval_offset", 0.0))) if not String(info.get("fixed", "")).is_empty() else -1.0


static func random_period(info: Dictionary, i: int) -> float:
	var r: Array = info.get("random", [])
	if i >= r.size() or String(r[i].get("sound", "")).is_empty():
		return -1.0
	return maxf(1.0, float(r[i].get("period_min", 0.0)) + randf() * float(r[i].get("period_delta", 0.0)))


var music_next := {}  # the entry drawn, its sample being read
var overlay := {}      # a music that does not loop, played over `music` (music_info)
var overlay_next := {} # and the one after it (a world's own that does not loop, after its intro)
var intro_on := false  # the overlay is the world's intro music
var music_at := -1     # the entry played last
var music_count := 0   # entries played since the playlist began
var music_fade := 2.0  # seconds the current entry fades out over
var music_randoms: Array[float] = [-1.0, -1.0]
const MUS_LOOPS := 1
const MUS_SHUFFLE := 2
const MUS_NOT_DUCKED := 4


static func loops(info: Dictionary) -> bool:
	return info.is_empty() or int(info.get("flags", MUS_LOOPS)) & MUS_LOOPS != 0


func _playlist() -> Dictionary:
	return overlay if not overlay.is_empty() else music


## The entry after `last` (-1 none yet) of a playlist of `count`: at random, not the same twice running,
## when it shuffles, else the next in order (as one that does not loop always goes: ours).
static func next_entry(flags: int, count: int, last: int) -> int:
	if count <= 1:
		return 0
	if flags & MUS_SHUFFLE == 0:
		return (last + 1) % count
	if last < 0:
		return randi() % count
	return (last + 1 + randi() % (count - 1)) % count


func _next_music() -> void:
	var list := _playlist()
	var entries: Array = list.get("entries", [])
	if entries.is_empty():
		return
	var e: Dictionary = music_next if not music_next.is_empty() and entries.has(music_next) \
			else entries[next_entry(MUS_SHUFFLE if menu_on else int(list.get("flags", 0)) if overlay.is_empty() else 0, entries.size(), music_at)]
	music_next = {}
	if fetch.is_valid() and bool(fetch.call("sample", "%s|%d" % [String(e.get("bank", "")), int(e.get("sample_hash", 0))], Callable())):
		music_next = e
		music_wait = 0.1  # being read: looked at again
		return
	var s := sample_stream(String(e.get("bank", "")), int(e.get("sample_hash", 0)))
	music_at = entries.find(e)
	music_count += 1
	if s == null:
		music_wait = 5.0 if overlay.is_empty() else -1.0
		return
	if music_count == 1:
		for i in 2:
			music_randoms[i] = random_period(list, i)
	var length := s.get_length()
	var start := (float(e.get("start_min", 0)) + randf() * float(e.get("start_delta", 0))) / SAMPLE_RATE
	if start >= length - 5.0:
		start = 0.0
	var end := float(e.get("end", 0)) / SAMPLE_RATE
	var fade_out := float(e.get("fade_out_time", 0)) * TICK
	music_end = (end if end > start else length) - fade_out
	music_fade = maxf(fade_out, 0.05)
	music_player.bus = "Music" if int(list.get("flags", 0)) & MUS_NOT_DUCKED else "Music" + DUCKED
	music_volume = float(list.get("volume_db", 0.0)) + float(e.get("volume_db", 0.0))
	music_player.stream = s
	var fade_in := float(e.get("fade_in_time", 0)) * TICK
	music_player.volume_db = SILENT_DB if fade_in > 0.0 else music_volume
	music_player.play(start)
	if fade_in > 0.0:
		_fade_music(music_volume, fade_in)


func _fade_out_music() -> void:
	_fade_music(SILENT_DB, music_fade)
	fade.tween_callback(music_player.stop)


func _fade_music(to: float, seconds: float) -> void:
	if fade != null:
		fade.kill()
	fade = create_tween()
	fade.tween_property(music_player, "volume_db", to, seconds)


## Plays a sound (.snd) once on a free effects player (2D), by its record's rules (sound_pick):
## its instance limit among the effects players, cooldown, volume and pitch with their random spread,
## delay and fade-in. Returns its length in seconds (0 if none or refused).
func play_sound(sound: String) -> float:
	if fetch.is_valid() and bool(fetch.call("sound", sound, play_sound.bind(sound))):
		return 0.0  # played as soon as it is read
	var info := sound_rules(sound)
	var free: AudioStreamPlayer = null
	if int(info.get("flags", 0)) & SND_LIMIT and int(info.get("limit", 0)) > 0:
		var copies: Array = []
		for p in effect_players:
			if p.playing and String(p.get_meta("sound", "")) == sound:
				copies.append(p)
		if copies.size() >= int(info["limit"]):
			if int(info.get("limit_rule", 0)) == 0:
				return 0.0
			free = _limit_victim(copies, int(info.get("limit_rule", 0)), Callable())
			free.stop()
	var pick := sound_pick(sound)
	if pick.is_empty():
		return 0.0
	var s: AudioStream = pick["stream"]
	if free == null:
		for p in effect_players:
			if not p.playing:
				free = p
				break
	if free == null:
		free = effect_players[0]
	free.stream = s
	free.set_meta("sound", sound)
	free.set_meta("started", Time.get_ticks_msec())
	_start(free, pick)
	return s.get_length() + float(pick["delay"])


## Starts a player on a sound_pick: its volume (dB, plus `gain_db`) and pitch, after its delay, faded in.
func _start(p: Node, pick: Dictionary, gain_db := 0.0, offset := 0.0) -> void:
	var volume := float(pick["volume_db"]) + gain_db
	p.set("pitch_scale", float(pick["pitch"]))
	p.set_meta("volume", volume)
	var info: Dictionary = pick.get("info", {})
	p.set_meta("duck", float(info.get("duck", 0.0)))
	p.set("bus", dsp_bus(info, bus_for(info, p is AudioStreamPlayer3D), p))
	p.set_meta("busy", Time.get_ticks_msec() + int(1000.0 * float(pick["delay"])))
	if offset <= 0.0 and int(info.get("flags", 0)) & SND_RANDOM_START and pick["stream"] != null:
		offset = randf() * (pick["stream"] as AudioStream).get_length()
	if p.has_meta("fading"):  # what it played before was still coming or going
		(p.get_meta("fading") as Tween).kill()
		p.remove_meta("fading")
	var fade_in := float(pick["fade_in"])
	p.set("volume_db", SILENT_DB if fade_in > 0.0 else volume)
	var started := int(p.get_meta("started", 0))
	var go := func() -> void:
		if not is_instance_valid(p) or int(p.get_meta("started", 0)) != started:
			return  # (another plays there by now, or it was ended before it began)
		p.call("play", offset)
		if fade_in > 0.0:
			var fade := create_tween()
			fade.tween_property(p, "volume_db", volume, fade_in)
			p.set_meta("fading", fade)
	if float(pick["delay"]) > 0.0:
		get_tree().create_timer(float(pick["delay"])).timeout.connect(go)
	else:
		go.call()


## Of the playing copies of a sound at its instance limit, the one to stop (rule 1 the oldest, 2 the
## newest, 3 the quietest, 4 the farthest; `distance_of` (player) -> distance, for 4 and the falloff).
static func _limit_victim(copies: Array, rule: int, distance_of: Callable) -> Node:
	var best: Node = copies[0]
	var best_v := INF
	for c: Node in copies:
		var started := float(c.get_meta("started", 0))
		var d: float = distance_of.call(c) if distance_of.is_valid() else 0.0
		var v := started if rule == 1 else -started if rule == 2 \
				else float(c.get_meta("volume", 0.0)) + float(c.get_meta("falloff_db", 0.0)) if rule == 3 else -d
		if v < best_v:
			best_v = v
			best = c
	return best


## Speaks a voice line (a stream from voice_stream); the voice before it stops.
## `over`: the voice before it, due to end after this one begins, is heard out.
func play_voice(s: AudioStream, over := false) -> void:
	if over and voice_player.playing:
		if voice_tail == null:
			voice_tail = _player("Voice")
			duckers.append(voice_tail)
		var before := voice_player
		voice_player = voice_tail
		voice_tail = before
	voice_player.stop()
	if s != null:
		voice_player.stream = s
		voice_player.set_meta("duck", VOICE_DUCK)
		voice_player.play()


func stop_voice() -> void:
	voice_player.stop()
	if voice_tail != null:
		voice_tail.stop()


var voice_tail: AudioStreamPlayer = null


## A Sound record's flags (sound_info "flags", braki 62): play each permutation once, loops, limit
## instances, new permutation per loop, not near the player, play in order, follow the source, never
## occluded, no back-to-back repeat, random start, not ducked, conversation.
const SND_EACH_ONCE := 1 << 1
const SND_LOOPS := 1 << 2
const SND_LIMIT := 1 << 3
const SND_NOT_NEAR := 1 << 5
const SND_NEW_EACH_LOOP := 1 << 4
const SND_IN_ORDER := 1 << 6
const SND_NOT_MUFFLED := 1 << 8
const SND_NO_REPEAT := 1 << 9
const SND_RANDOM_START := 1 << 10
const SND_NOT_DUCKED := 1 << 11
const SND_NEAR := 25.0  # game units: "not near the player" sounds within it do not play
var sound_infos := {}   # sound -> sound_info (cached)
var sound_last := {}    # sound -> the permutation row played last (flag 9)
var sound_cycle := {}   # sound -> {row: true} played in this cycle (flags 1 and 6)
var sound_when := {}    # sound -> when it last played (seconds), for its cooldown (across all actors)


## A sound's record (D3Game.sound_info, cached): "permutations" and, read from the module, its rules.
func sound_rules(sound: String) -> Dictionary:
	if g == null or sound.is_empty():
		return {}
	if not sound_infos.has(sound):
		sound_infos[sound] = g.call("sound_info", sound)
	return sound_infos[sound]


## A sound asked to play, by its record (braki 62): {} when its cooldown (ticks, kept per .snd) has not
## passed or nothing resolves; else {"stream", "volume_db" (global volume + `impulse`'s attenuation +
## the permutation's random spread), "pitch" (linear: 2^(semitones/12) of global + random spread),
## "delay", "fade_in", "fade_out" (seconds), "row", "info"}. The permutation: rows of weight > 0 that
## resolve; flag 9 skips the row played last (unless it is the only one); flags 1 and 6 skip the rows
## played in this cycle (cleared when none is left); flag 6 takes the first in order, else a weighted
## random pick. An impulse of 0 (an animation key's events) gives 0 dB; a plain play uses 1.
func sound_pick(sound: String, impulse := 1.0) -> Dictionary:
	var info := sound_rules(sound)
	var perms: Array = info.get("permutations", [])
	if perms.is_empty():
		return {}
	var now := Time.get_ticks_msec() / 1000.0
	var cooldown := float(info.get("cooldown", 0.0))
	if cooldown > 0.0 and now - float(sound_when.get(sound, -1e9)) < cooldown:
		return {}
	var flags := int(info.get("flags", 0))
	var rows: Array = []
	for i in perms.size():
		if int(perms[i].get("weight", 0)) > 0:
			rows.append(i)
	if rows.is_empty():  # no weights at all (an older reading): every row
		for i in perms.size():
			rows.append(i)
	if not flags & SND_IN_ORDER and rows.size() > 1 and fetch.is_valid():
		# those read already, while the others are still being read for the next times (live_reader.gd)
		var there := rows.filter(func(i: int) -> bool:
				return streams.get("%s|%d" % [String(perms[i].get("bank", "")), int(perms[i].get("sample_hash", 0))]) != null)
		if not there.is_empty() and there.size() < rows.size():
			rows = there
	if flags & SND_NO_REPEAT and rows.size() > 1:
		rows.erase(int(sound_last.get(sound, -1)))
	if flags & (SND_EACH_ONCE | SND_IN_ORDER):
		var done: Dictionary = sound_cycle.get(sound, {})
		var left: Array = rows.filter(func(i: int) -> bool: return not done.has(i))
		if left.is_empty():
			done = {}
			sound_cycle[sound] = done
		else:
			rows = left
	var row := -1
	var stream: AudioStream = null
	while not rows.is_empty() and stream == null:
		row = rows[0]
		if not flags & SND_IN_ORDER:
			var total := 0
			for i in rows:
				total += maxi(1, int(perms[i].get("weight", 0)))
			var roll := randi() % maxi(1, total)
			for i in rows:
				roll -= maxi(1, int(perms[i].get("weight", 0)))
				if roll < 0:
					row = i
					break
		var p: Dictionary = perms[row]
		stream = sample_stream(String(p.get("bank", "")), int(p.get("sample_hash", 0)))
		rows.erase(row)
	if stream == null:
		return {}
	sound_when[sound] = now
	sound_last[sound] = row
	if flags & (SND_EACH_ONCE | SND_IN_ORDER):
		var done: Dictionary = sound_cycle.get(sound, {})
		done[row] = true
		sound_cycle[sound] = done
	var p: Dictionary = perms[row]
	var att := 0.0
	if impulse != 0.0:
		var f := clampf((impulse - float(info.get("impulse_min", 0.0))) / float(info["impulse_delta"]), 0.0, 1.0) \
				if float(info.get("impulse_delta", 0.0)) > 0.0 else (1.0 if impulse >= float(info.get("impulse_min", 0.0)) else 0.0)
		att = float(info.get("impulse_att_min", 0.0)) + f * (float(info.get("impulse_att_max", 0.0)) - float(info.get("impulse_att_min", 0.0)))
	var volume := float(info.get("volume", 0.0)) + att + float(p.get("volume_min", 0.0)) + randf() * float(p.get("volume_delta", 0.0))
	var semitones := float(info.get("pitch", 0.0)) + float(p.get("pitch_min", 0.0)) + randf() * float(p.get("pitch_delta", 0.0))
	return {"stream": stream, "volume_db": volume, "pitch": clampf(pow(2.0, semitones / 12.0), 0.25, 4.0),
			"delay": float(p.get("delay", 0.0)), "fade_in": float(p.get("fade_in", 0.0)),
			"fade_out": float(p.get("fade_out", 0.0)), "row": row, "info": info}


## The distance falloff of a sound (braki 62) as a gain 0..1 at `d` game units: full inside the
## minimum, silent past the maximum; type 1 inverse 1 / (1 + rolloff (d - min) / min) (min at least 1),
## 2 linear, 3 linear in dB (-50 dB at the maximum), 0 none.
static func falloff_gain(info: Dictionary, d: float) -> float:
	var low := float(info.get("falloff_min", 0.0))
	var high := float(info.get("falloff_max", 0.0))
	var kind := int(info.get("falloff_type", 1))
	if kind == 0 or d <= low:
		return 1.0
	if d >= high:
		return 0.0
	var share := (d - low) / maxf(0.001, high - low)
	match kind:
		1:
			return 1.0 / (1.0 + float(info.get("rolloff", 1.0)) * (d - low) / maxf(1.0, low))
		2:
			return 1.0 - share
		_:
			return db_to_linear(-50.0 * share)


## A sound to loop as a background: its sound_pick with the stream looped ({} when none). One that takes a new
## permutation at each loop goes from one to the next, faded across as its record says, through those read already
## (`whole`: all, up to LOOP_MOST; their own volume and pitch spread left out: ours).
const LOOP_MOST := 8
func background_pick(sound: String, whole := false) -> Dictionary:
	if sound.is_empty():
		return {}
	var pick := sound_pick(sound)
	if pick.is_empty():
		var any := _any_stream(sound)
		if any == null:
			return {}
		pick = {"stream": any, "volume_db": float(sound_rules(sound).get("volume", 0.0)), "pitch": 1.0, "info": sound_rules(sound)}
	var info: Dictionary = pick["info"]
	var turns: Array[AudioStream] = [pick["stream"]]
	if int(info.get("flags", 0)) & SND_NEW_EACH_LOOP:
		var perms: Array = (info["permutations"] as Array).duplicate()
		perms.shuffle()
		for p: Dictionary in perms:
			var key := "%s|%d" % [String(p.get("bank", "")), int(p.get("sample_hash", 0))]
			var s: AudioStream = sample_stream(String(p.get("bank", "")), int(p.get("sample_hash", 0))) \
					if whole or not fetch.is_valid() else streams.get(key)
			if s != null and s not in turns and int(p.get("weight", 0)) > 0:
				turns.append(s)
			if turns.size() >= LOOP_MOST:
				break
	if turns.size() == 1:
		pick["stream"] = looped(pick["stream"])
		return pick
	var list := AudioStreamPlaylist.new()
	list.shuffle = true
	list.loop = true
	var shortest: float = turns.map(func(s: AudioStream) -> float: return s.get_length()).min()
	list.fade_time = clampf(float(info.get("cross_fade", 0.0)), 0.0, shortest * 0.4)
	list.stream_count = turns.size()
	for i in turns.size():
		var turn := turns[i]
		if turn is AudioStreamOggVorbis and list.fade_time > 0.0:
			# a playlist starts the next at a stream's last beat and fades what comes after it: one beat, that much short
			turn = turn.duplicate()
			(turn as AudioStreamOggVorbis).beat_count = 1
			(turn as AudioStreamOggVorbis).bpm = 60.0 / (turns[i].get_length() - list.fade_time)
		list.set_list_stream(i, turn)
	pick["stream"] = list
	return pick


var looped_streams := {}  # a stream -> its looping copy


## A looping copy of a stream (the stream itself also plays once elsewhere).
func looped(s: AudioStream) -> AudioStream:
	if not looped_streams.has(s):
		var copy: AudioStream = s.duplicate()
		_loop(copy)
		looped_streams[s] = copy
	return looped_streams[s]


## One permutation of a sound, drawn by its record's rules (sound_pick); null when none.
func sound_stream(sound: String) -> AudioStream:
	var pick := sound_pick(sound)
	if not pick.is_empty():
		return pick["stream"]
	return _any_stream(sound)


## One permutation of a sound drawn by weight alone (no rules), for a record the rules refuse.
func _any_stream(sound: String) -> AudioStream:
	if g == null or sound.is_empty():
		return null
	var perms: Array = (g.call("sound_info", sound) as Dictionary).get("permutations", [])
	var total := 0
	for p: Dictionary in perms:
		total += maxi(0, int(p.get("weight", 0)))
	if perms.is_empty():
		return null
	var pick := randi() % maxi(1, total)
	for p: Dictionary in perms:
		pick -= maxi(0, int(p.get("weight", 0)))
		if pick < 0 or total == 0:
			var s := sample_stream(String(p.get("bank", "")), int(p.get("sample_hash", 0)))
			if s != null:
				return s
	for p: Dictionary in perms:  # a permutation whose row is missing: any other that resolves
		var s := sample_stream(String(p.get("bank", "")), int(p.get("sample_hash", 0)))
		if s != null:
			return s
	return null


## A bank's sample as a stream (cached).
func sample_stream(bank: String, sample_hash: int) -> AudioStream:
	var key := "%s|%d" % [bank, sample_hash]
	if streams.has(key):
		return streams[key]
	var s: AudioStream = null
	if g != null and not bank.is_empty():
		s = to_stream(g.call("sound_sample", bank, sample_hash))
	streams[key] = s
	return s


## A sound_sample result as an AudioStream: Ogg Vorbis or 16-bit PCM.
static func to_stream(d: Dictionary) -> AudioStream:
	if d.is_empty():
		return null
	var data: PackedByteArray = d.get("data", PackedByteArray())
	if String(d.get("format", "")) == "ogg":
		return AudioStreamOggVorbis.load_from_buffer(data)
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = int(d.get("rate", 44100))
	wav.stereo = int(d.get("channels", 1)) == 2
	wav.data = data
	if int(d.get("loop_end", -1)) > 0:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = int(d.get("loop_start", 0))
		wav.loop_end = int(d.get("loop_end", 0))
	return wav


static func _loop(s: AudioStream) -> void:
	if s is AudioStreamOggVorbis:
		(s as AudioStreamOggVorbis).loop = true
	elif s is AudioStreamWAV:
		var w := s as AudioStreamWAV
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		if w.loop_end <= 0:
			w.loop_begin = 0
			w.loop_end = w.data.size() / (4 if w.stereo else 2)


## A conversation's voice sample by its name (the bank's hashes are of them; talk.gd _voice_names): the first
## of `names` it holds, else null.
func voice_named(conversation: String, names: Array) -> AudioStream:
	if g == null or names.is_empty():
		return null
	var bank := voice_bank(conversation)
	var rows := bank_rows(bank)
	for name: String in names:
		var hash := int(g.call("hash33", name)) & 0xFFFFFFFF
		for r: Array in rows:
			if int(r[0]) == hash:
				return sample_stream(bank, hash)
	return null


## The voice of one line of a conversation whose sample's name is not known: the sample of the conversation's voice bank (D_<name>)
## whose length is nearest the line's display time.
func voice_stream(conversation: String, seconds: float, used: Dictionary) -> AudioStream:
	if g == null or seconds <= 0.0:
		return null
	var bank := voice_bank(conversation)
	var rows := bank_rows(bank)
	var best := -1
	var gap := 1e9
	for i in rows.size():
		if used.has(i):
			continue
		var d := absf(float(rows[i][1]) - seconds)
		if d < gap:
			gap = d
			best = i
	if best == -1 or gap > maxf(1.0, seconds * 0.25):
		return null
	used[best] = true
	return sample_stream(bank, int(rows[best][0]))


## How many voice samples a conversation's bank holds.
func voice_count(conversation: String) -> int:
	if g == null:
		return 0
	return bank_rows(voice_bank(conversation)).size()


## A conversation's voice sample by its place in the bank, or null.
func voice_at(conversation: String, index: int) -> AudioStream:
	var bank := voice_bank(conversation)
	var rows := bank_rows(bank)
	if index < 0 or index >= rows.size():
		return null
	return sample_stream(bank, int(rows[index][0]))


var bank_cache := {}


## A bank's rows (read_bank_rows), read once.
func bank_rows(bank: String) -> Array:
	if not bank_cache.has(bank):
		bank_cache[bank] = read_bank_rows(g, bank)
	return bank_cache[bank]


## The voice bank of a conversation.
static func voice_bank(conversation: String) -> String:
	return "SoundBank" + char(92) + "D_" + conversation.get_file().get_basename() + ".sbk"


## A bank's rows: [sample hash, seconds] each, the seconds from the sample file's FSB5 header.
static func read_bank_rows(game: Object, bank: String) -> Array:
	var rows := []
	var b: PackedByteArray = game.call("read", bank)
	if b.size() >= 0x34:
		var at := b.decode_u32(0x1C) + 0x10
		var count := b.decode_s32(0x30)
		var folder := bank.get_basename()
		for i in count:
			if at + 16 * (i + 1) > b.size():
				break
			var seconds := -1.0
			var fsb: PackedByteArray = game.call("read", folder + char(92) + "%04d.fsb" % i)
			if fsb.size() >= 68 and fsb.slice(0, 4).get_string_from_ascii() == "FSB5":
				var word := fsb.decode_u64(60)
				var rate: int = [0, 8000, 11000, 11025, 16000, 22050, 24000, 32000, 44100, 48000, 0, 0, 0, 0, 0, 0][(word >> 1) & 15]
				if rate > 0:
					seconds = float(word >> 34) / rate
			rows.append([b.decode_u32(at + 16 * i), seconds])
	return rows
