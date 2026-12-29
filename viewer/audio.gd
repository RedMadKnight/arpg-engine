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
const BUS_VOLUME := { "Music": -4.0, "Ambience": -8.0, "Voice": 0.0, "Effects": -2.0 }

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
		prepared[background] = sound_stream(background)


var prepared: Dictionary = {}  # ambience sound -> its stream, decoded by prepare_world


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
	music = g.call("music_info", mus) if not mus.is_empty() else {}
	var ams := String(world.get("ambient", ""))
	ambient = g.call("ambient_info", ams) if not ams.is_empty() else {}
	world_music = mus
	world_ambient = ams
	music_file = mus
	ambient_file = ams
	if not music.get("entries", []).is_empty():
		music_wait = 0.0
	var background := String(ambient.get("background", ""))
	if not background.is_empty():
		var s: AudioStream = prepared[background] if prepared.has(background) else sound_stream(background)
		prepared = {}
		if s != null:
			_loop(s)
			ambient_player.stream = s
			ambient_player.play()
	for i in 2:
		random_wait[i] = _random_period(i)


## The music and ambience follow the scene the hero stands in (braki 67): its scene specification's
## music and ambience, a field left empty keeping the world's. Asking for the music already playing does
## nothing; another fades the current one out over SCENE_FADE and starts its own playlist; another
## ambience fades the background loop over SCENE_FADE (out, then the new one in: ours, the game cross-fades)
## and restarts the two random-sound timers. Audio-volume markers (type 4), positional ambient markers
## (type 6), reverb and overlay (non-looping) music are not done.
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


func scene_sound(mus: String, ams: String) -> void:
	if menu_on or g == null:
		return
	var want_music := mus if not mus.is_empty() else world_music
	var want_ambient := ams if not ams.is_empty() else world_ambient
	if want_music != music_file:
		if fetch.is_valid() and bool(fetch.call("music", want_music, Callable())):
			return  # being read: changed at a next asking
		music_file = want_music
		var next := scene_info("music", want_music)
		if music_player.playing:
			_fade_music(SILENT_DB, SCENE_FADE)
			fade.tween_callback(music_player.stop)
		music = next
		music_end = -1.0
		# (the next starts just after the old one's fade has stopped it)
		music_wait = SCENE_FADE + 0.25 if not next.get("entries", []).is_empty() else -1.0
	if want_ambient != ambient_file:
		if fetch.is_valid() and bool(fetch.call("ambient", want_ambient, Callable())):
			return
		var next_ambient := scene_info("ambient", want_ambient)
		var background := String(next_ambient.get("background", ""))
		if fetch.is_valid() and bool(fetch.call("sound", background, Callable())):
			return  # being read: changed at a next asking (main.gd asks four times a second)
		ambient_file = want_ambient
		ambient = next_ambient
		var s: AudioStream = sound_stream(background) if not background.is_empty() else null
		if s != null:
			_loop(s)
		if ambient_fade != null:
			ambient_fade.kill()
		ambient_fade = create_tween()
		if ambient_player.playing:
			ambient_fade.tween_property(ambient_player, "volume_db", SILENT_DB, SCENE_FADE / 2.0)
		ambient_fade.tween_callback(func() -> void:
			ambient_player.stop()
			ambient_player.stream = s
			if s != null:
				ambient_player.volume_db = SILENT_DB
				ambient_player.play())
		if s != null:
			ambient_fade.tween_property(ambient_player, "volume_db", 0.0, SCENE_FADE / 2.0)
		for i in 2:
			random_wait[i] = _random_period(i)


## Everything stops, except the menus' music (it goes on through the loading screen).
func stop() -> void:
	for p: AudioStreamPlayer in [ambient_player, voice_player] + effect_players:
		if p != null:
			p.stop()
	random_wait = [-1.0, -1.0]
	ambient = {}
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
	music_end = -1.0
	music_wait = -1.0


func toggle_mute() -> bool:
	muted = not muted
	AudioServer.set_bus_mute(AudioServer.get_bus_index("Master"), muted)
	return muted


func _process(delta: float) -> void:
	if music_wait >= 0.0:
		music_wait -= delta
		if music_wait < 0.0:
			_next_music()
	elif music_end > 0.0 and music_player.playing and music_player.get_playback_position() >= music_end:
		music_end = -1.0
		_fade_out_music()
	elif music_end < 0.0 and not music_player.playing and not music.is_empty() and (fade == null or not fade.is_running()):
		music_wait = float(music.get("delay_min", 0.0)) + randf() * float(music.get("delay_delta", 0.0))
	for i in 2:
		if random_wait[i] >= 0.0:
			random_wait[i] -= delta
			if random_wait[i] < 0.0:
				var r: Array = ambient.get("random", [])
				play_sound(String(r[i].get("sound", "")))
				random_wait[i] = _random_period(i)


func _random_period(i: int) -> float:
	var r: Array = ambient.get("random", [])
	if i >= r.size() or String(r[i].get("sound", "")).is_empty():
		return -1.0
	return maxf(1.0, float(r[i].get("period_min", 0.0)) + randf() * float(r[i].get("period_delta", 0.0)))


var music_next := {}  # the entry drawn, its sample being read


func _next_music() -> void:
	var entries: Array = music.get("entries", [])
	if entries.is_empty():
		return
	var e: Dictionary = music_next if not music_next.is_empty() and entries.has(music_next) else entries[randi() % entries.size()]
	music_next = {}
	if fetch.is_valid() and bool(fetch.call("sample", "%s|%d" % [String(e.get("bank", "")), int(e.get("sample_hash", 0))], Callable())):
		music_next = e
		music_wait = 0.1  # being read: looked at again
		return
	var s := sample_stream(String(e.get("bank", "")), int(e.get("sample_hash", 0)))
	if s == null:
		music_wait = 5.0
		return
	var length := s.get_length()
	var start := (float(e.get("start_min", 0)) + randf() * float(e.get("start_delta", 0))) / SAMPLE_RATE
	if start >= length - 5.0:
		start = 0.0
	var end := float(e.get("end", 0)) / SAMPLE_RATE
	var fade_out := float(e.get("fade_out_time", 0)) * TICK
	music_end = (end if end > start else length) - fade_out
	music_volume = float(music.get("volume_db", 0.0)) + float(e.get("volume_db", 0.0))
	music_player.stream = s
	var fade_in := float(e.get("fade_in_time", 0)) * TICK
	music_player.volume_db = SILENT_DB if fade_in > 0.0 else music_volume
	music_player.play(start)
	if fade_in > 0.0:
		_fade_music(music_volume, fade_in)


func _fade_out_music() -> void:
	_fade_music(SILENT_DB, 2.0)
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
	var fade_in := float(pick["fade_in"])
	p.set("volume_db", SILENT_DB if fade_in > 0.0 else volume)
	var go := func() -> void:
		if not is_instance_valid(p):
			return
		p.call("play", offset)
		if fade_in > 0.0:
			create_tween().tween_property(p, "volume_db", volume, fade_in)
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
func play_voice(s: AudioStream) -> void:
	voice_player.stop()
	if s != null:
		voice_player.stream = s
		voice_player.play()


func stop_voice() -> void:
	voice_player.stop()


## A Sound record's flags (sound_info "flags", braki 62): play each permutation once, loops, limit
## instances, new permutation per loop, not near the player, play in order, follow the source, never
## occluded, no back-to-back repeat, random start, not ducked, conversation.
const SND_EACH_ONCE := 1 << 1
const SND_LOOPS := 1 << 2
const SND_LIMIT := 1 << 3
const SND_NOT_NEAR := 1 << 5
const SND_IN_ORDER := 1 << 6
const SND_NO_REPEAT := 1 << 9
const SND_RANDOM_START := 1 << 10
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
