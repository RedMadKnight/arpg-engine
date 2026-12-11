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


## Everything stops, except the menus' music (it goes on through the loading screen).
func stop() -> void:
	for p: AudioStreamPlayer in [ambient_player, voice_player] + effect_players:
		if p != null:
			p.stop()
	random_wait = [-1.0, -1.0]
	ambient = {}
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


func _next_music() -> void:
	var entries: Array = music.get("entries", [])
	if entries.is_empty():
		return
	var e: Dictionary = entries[randi() % entries.size()]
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


## Plays a sound (.snd) once on a free effects player; returns its length in seconds (0 if none).
func play_sound(sound: String) -> float:
	var s := sound_stream(sound)
	if s == null:
		return 0.0
	for p in effect_players:
		if not p.playing:
			p.stream = s
			p.play()
			return s.get_length()
	effect_players[0].stream = s
	effect_players[0].play()
	return s.get_length()


## Speaks a voice line (a stream from voice_stream); the voice before it stops.
func play_voice(s: AudioStream) -> void:
	voice_player.stop()
	if s != null:
		voice_player.stream = s
		voice_player.play()


func stop_voice() -> void:
	voice_player.stop()


## One permutation of a sound, drawn by weight.
func sound_stream(sound: String) -> AudioStream:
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


## The voice of one line of a conversation: the sample of the conversation's voice bank (D_<name>)
## whose length is nearest the line's display time. The bank holds one sample per spoken line, in an
## order the files do not say; the display time of a line is close to its sample's length.
func voice_stream(conversation: String, seconds: float, used: Dictionary) -> AudioStream:
	if g == null or seconds <= 0.0:
		return null
	var bank := "SoundBank" + char(92) + "D_" + conversation.get_file().get_basename() + ".sbk"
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
	return bank_rows("SoundBank" + char(92) + "D_" + conversation.get_file().get_basename() + ".sbk").size()


## A conversation's voice sample by its place in the bank, or null.
func voice_at(conversation: String, index: int) -> AudioStream:
	var bank := "SoundBank" + char(92) + "D_" + conversation.get_file().get_basename() + ".sbk"
	var rows := bank_rows(bank)
	if index < 0 or index >= rows.size():
		return null
	return sample_stream(bank, int(rows[index][0]))


var bank_cache := {}


## A bank's rows: [sample hash, seconds] each, the seconds from the sample file's FSB5 header.
func bank_rows(bank: String) -> Array:
	if bank_cache.has(bank):
		return bank_cache[bank]
	var rows := []
	var b: PackedByteArray = g.call("read", bank)
	if b.size() >= 0x34:
		var at := b.decode_u32(0x1C) + 0x10
		var count := b.decode_s32(0x30)
		var folder := bank.get_basename()
		for i in count:
			if at + 16 * (i + 1) > b.size():
				break
			var seconds := -1.0
			var fsb: PackedByteArray = g.call("read", folder + char(92) + "%04d.fsb" % i)
			if fsb.size() >= 68 and fsb.slice(0, 4).get_string_from_ascii() == "FSB5":
				var word := fsb.decode_u64(60)
				var rate: int = [0, 8000, 11000, 11025, 16000, 22050, 24000, 32000, 44100, 48000, 0, 0, 0, 0, 0, 0][(word >> 1) & 15]
				if rate > 0:
					seconds = float(word >> 34) / rate
			rows.append([b.decode_u32(at + 16 * i), seconds])
	bank_cache[bank] = rows
	return rows
