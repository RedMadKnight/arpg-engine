## Files read on a thread of their own while the game is played, so that a sound, an effect, an item's
## model or a voice met for the first time does not hold the frame up (each took 10 to 90 ms: read,
## decompressed and decoded in the middle of a fight). Whoever wants to use one calls postpone(): when it
## is not read yet, the call is put off until it is, a few frames later, and made then; it is made at once,
## reading for itself, when nothing can be read here (no helper game open, the world being built).
##
## The thread has a D3Game of its own: one of main.gd's helpers (HELPER), at work only while a world is
## built (main._stop_ahead stops this one). It touches no node and no table of the main thread: what it
## read is handed over in tick(), once a frame, into the same caches the main thread fills itself.
extends RefCounted

const AudioLib := preload("res://viewer/audio.gd")
const ParticleSystem := preload("res://viewer/particle_system.gd")

const HELPER := 1
const MOST_WAIT := 1500   # ms: read by whoever wants it after that
const HAND_OVER := 4000   # microseconds of handing over in a frame (at least one result)
const PARTICLE_ACTORS := 1
const DEEP := 4           # how far a file's own files are followed (an effect's actor's particles' actors ...)

var main: Node
var lock := Mutex.new()
var jobs: Array = []      # under lock: [kind, name], the next first
var later: Array = []     # under lock: those nobody waits for, read when `jobs` are done
var made: Array = []      # under lock: [kind, name, result]
var halt := false         # under lock
var thread: Thread = null
var asked := {}           # "kind:name" -> true until handed over
var waits: Array = []     # [kind, name, what to do then, the latest time (ms)]
var needs := {}           # "kind:name" -> [[kind, name]] it needs besides itself
var actors_done := {}     # actor file -> true once its model is made (or it has none)
var at_once := ""         # "kind:name" whose call put off is being made: it is not put off again


func open() -> bool:
	if not (main.ahead_threads as Array).is_empty() or (main.helpers as Array).size() <= HELPER:
		return false
	main.ahead_lock.lock()
	var state := String(main.helper_state[HELPER]) if main.helper_state.size() > HELPER else ""
	main.ahead_lock.unlock()
	return state == "open"


## Whether `kind` `name` is yet to be read; it is asked for then, and `then` (when valid) called once it is
## there. Kinds: "sound" (.snd: its record and one of its samples at least), "sample" ("bank|hash"),
## "particle" (.prt with its textures and the actor its particles are), "actor" (.acr: its model, its
## standing animation and its own particles), "voice" (.cnv: its voice bank's samples),
## "music" (.mus) and "ambient" (.ams): their records.
func postpone(kind: String, name: String, then := Callable()) -> bool:
	if name.is_empty() or at_once == kind + ":" + name or not open() or ready(kind, name):
		return false
	ask(kind, name)
	if then.is_valid():
		waits.append([kind, name, then, Time.get_ticks_msec() + MOST_WAIT])
	return true


func ask(kind: String, name: String, first := true) -> void:
	var key := kind + ":" + name
	if asked.has(key):
		return
	asked[key] = true
	lock.lock()
	(jobs if first else later).append([kind, name])
	lock.unlock()
	_run()


func ready(kind: String, name: String, deep := 0) -> bool:
	match kind:
		"sound":
			if not main.audio.sound_infos.has(name):
				return false
			var info: Dictionary = main.audio.sound_infos[name]
			var keys := _samples_of(info)
			var there := keys.filter(func(k: String) -> bool: return main.audio.streams.has(k))
			if keys.is_empty() or there.size() == keys.size():
				return true
			if there.is_empty() or int(info.get("flags", 0)) & AudioLib.SND_IN_ORDER:
				return false
			for k: String in keys:  # the rest for the next times
				if not main.audio.streams.has(k):
					ask("sample", k, false)
			return true
		"sample":
			return main.audio.streams.has(name)
		"particle":
			if not main.particle_infos.has(name):
				return false
			for t: String in _card_textures(main.particle_infos[name]):
				if not main.particle_textures.has(t):
					return false
		"actor":
			if not main.world_pieces.has(name) and not actors_done.has(name):
				return false
		"music", "ambient":
			return main.audio.scene_infos.has(kind + ":" + name)
		"voice":
			return main.audio.bank_cache.has(AudioLib.voice_bank(name))
	if deep < DEEP:
		for n: Array in needs.get(kind + ":" + name, []):
			if not ready(n[0], n[1], deep + 1):
				ask(n[0], n[1])
				return false
	return true


## Once a frame: what was read is handed over, the calls waiting for it made.
func tick() -> void:
	if thread != null and not thread.is_alive():
		thread.wait_to_finish()
		thread = null
		_run()
	var t0 := Time.get_ticks_usec()
	while true:
		lock.lock()
		var one: Variant = made.pop_front() if not made.is_empty() else null
		lock.unlock()
		if one == null:
			break
		_hand_over(one[0], one[1], one[2])
		asked.erase("%s:%s" % [one[0], one[1]])
		if Time.get_ticks_usec() - t0 > HAND_OVER:
			break
	if waits.is_empty():
		return
	var now := Time.get_ticks_msec()
	var due: Array = []
	var left: Array = []
	for w: Array in waits:
		if now >= int(w[3]) or ready(w[0], w[1]):
			due.append(w)
		else:
			left.append(w)
	waits = left  # (what the calls put off themselves is added to it)
	t0 = Time.get_ticks_usec()
	for i in due.size():
		var w: Array = due[i]
		if i > 0 and Time.get_ticks_usec() - t0 > HAND_OVER:  # the rest in the next frame, first
			waits = due.slice(i) + waits
			break
		if (w[2] as Callable).is_valid():
			at_once = "%s:%s" % [w[0], w[1]]
			(w[2] as Callable).call()
			at_once = ""


## Everything asked for dropped, the thread done (a world built, another folder); nothing read is a node.
func stop() -> void:
	lock.lock()
	halt = true
	lock.unlock()
	if thread != null:
		thread.wait_to_finish()
		thread = null
	jobs = []
	later = []
	made = []
	halt = false
	asked = {}
	waits = []
	needs = {}
	actors_done = {}


func _run() -> void:
	if thread != null or not open():
		return
	lock.lock()
	var idle := jobs.is_empty() and later.is_empty()
	lock.unlock()
	if idle:
		return
	thread = Thread.new()
	thread.start(_work.bind(main.helpers[HELPER]))


# --- the thread ---

func _work(h: Object) -> void:
	while true:
		lock.lock()
		if halt or jobs.is_empty() and later.is_empty():
			lock.unlock()
			return
		var job: Array = jobs.pop_front() if not jobs.is_empty() else later.pop_front()
		lock.unlock()
		var result: Variant = _read(h, job[0], job[1])
		lock.lock()
		made.append([job[0], job[1], result])
		lock.unlock()


static func _read(h: Object, kind: String, name: String) -> Dictionary:
	match kind:
		"sound":
			var info: Dictionary = h.call("sound_info", name)
			var keys := _samples_of(info)
			var streams := {}
			if not keys.is_empty():
				if not int(info.get("flags", 0)) & AudioLib.SND_IN_ORDER:
					keys = [keys.pick_random()]  # (one at first: each takes up to 40 ms; ready asks for the rest)
				for k: String in keys:
					streams[k] = _sample(h, k)
			return {"info": info, "streams": streams}
		"sample":
			return {"streams": {name: _sample(h, name)}}
		"music", "ambient":
			return {"info": h.call(kind + "_info", name)}
		"voice":
			var bank := AudioLib.voice_bank(name)
			var rows := AudioLib.read_bank_rows(h, bank)
			var streams := {}
			for r: Array in rows:
				var k := "%s|%d" % [bank, int(r[0])]
				streams[k] = _sample(h, k)
			return {"bank": bank, "rows": rows, "streams": streams}
		"particle":
			var info: Dictionary = h.call("particle_info", name)
			var textures := {}
			for t: String in _card_textures(info):
				textures[t] = _card_texture(h, t)
			return {"info": info, "textures": textures}
		"actor":
			return _actor(h, name)
	return {}


static func _sample(h: Object, key: String) -> AudioStream:
	var bank := key.get_slice("|", 0)
	return AudioLib.to_stream(h.call("sound_sample", bank, key.get_slice("|", 1).to_int())) if not bank.is_empty() else null


## The sample keys (audio.gd streams) of a sound's permutations.
static func _samples_of(info: Dictionary) -> Array:
	var out: Array = []
	for p: Dictionary in info.get("permutations", []):
		var key := "%s|%d" % [String(p.get("bank", "")), int(p.get("sample_hash", 0))]
		if not String(p.get("bank", "")).is_empty() and not out.has(key):
			out.append(key)
	return out


## The textures ParticleSystem.build asks for.
static func _card_textures(info: Dictionary) -> Array:
	var out: Array = []
	if int(info.get("kind", 0)) == PARTICLE_ACTORS:
		return out
	var read: Array = [ParticleSystem.SLOT_DIFFUSE, ParticleSystem.SLOT_ALPHA]
	read.append_array(ParticleSystem.program_slots(info).values())
	for t: Dictionary in info.get("textures", []):
		var name := String(t["texture"])
		if not name.is_empty() and int(t["slot"]) in read and not out.has(name):
			out.append(name)
	return out


## [image with mipmaps, frames, has alpha, coloured], [] unreadable (main.gd _particle_texture).
static func _card_texture(h: Object, name: String) -> Array:
	var image: Image = h.call("texture", name) if h.call("has", name) else null
	if image == null:
		return []
	image.generate_mipmaps()
	return [image, (h.call("texture_info", name) as Dictionary).get("frames", []), ParticleSystem.image_alpha(image),
			ParticleSystem.image_tinted(image)]


static func _actor(h: Object, name: String) -> Dictionary:
	var info: Dictionary = h.call("actor_info", name) if h.call("has", name) else {}
	var app := String(info.get("appearance", ""))
	var out := {"info": info, "app": app if not app.is_empty() and h.call("has", app) else "", "ani": ""}
	if String(out["app"]).is_empty():
		return out
	out["glb"] = ModelLoader.parse_glb_buffer(h.call("appearance_glb", app, false))
	out["app_info"] = h.call("appearance_info", app)
	var textures := {}
	for t: String in _main_lib()._textures_of(out["app_info"]):
		var image: Image = h.call("texture", t) if h.call("has", t) else null
		if image != null:
			var alpha := image.detect_alpha() != Image.ALPHA_NONE
			var grey: Variant = null if image.is_compressed() else _main_lib()._image_grey(image)
			image.generate_mipmaps()
			textures[t] = [image, alpha, grey]
	out["textures"] = textures
	var ani: String = _main_lib()._tagged_animation(info, _main_lib().STANDING_TAGS)
	if ani.is_empty() and not (info.get("animations", []) as Array).is_empty():
		ani = String(info["animations"][0]["name"])  # (as effect_at)
	if not ani.is_empty():
		out["ani"] = ani
		out["ani_made"] = [ModelLoader.parse_glb_buffer(h.call("animation_glb", ani, app)), h.call("animation_info", ani)]
	return out


## main.gd, for its static helpers (loaded when asked: main.gd preloads this file).
static func _main_lib() -> Variant:
	return load("res://viewer/main.gd")


# --- the main thread ---

func _hand_over(kind: String, name: String, r: Dictionary) -> void:
	var streams: Dictionary = r.get("streams", {})
	for k: String in streams:
		if not main.audio.streams.has(k):
			main.audio.streams[k] = streams[k]
	match kind:
		"sound":
			if not main.audio.sound_infos.has(name):
				main.audio.sound_infos[name] = r["info"]
		"music", "ambient":
			main.audio.scene_infos[kind + ":" + name] = r["info"]
		"voice":
			main.audio.bank_cache[r["bank"]] = r["rows"]
		"particle":
			if not main.particle_infos.has(name):
				main.particle_infos[name] = r["info"]
			for t: String in r["textures"]:
				main.keep_particle_texture(t, r["textures"][t])
			var info: Dictionary = r["info"]
			if int(info.get("kind", 0)) == PARTICLE_ACTORS and not String(info.get("actor", "")).is_empty():
				needs["particle:" + name] = [["actor", String(info["actor"])]]
		"actor":
			_take_actor(name, r)


## An actor read: its model made and kept as main.gd makes it at its first use, from what the thread read.
func _take_actor(name: String, r: Dictionary) -> void:
	actors_done[name] = true
	var g: Object = main._native_game()
	var app := String(r["app"])
	if g == null or app.is_empty():
		return
	if not main.world_pieces.has(name):
		var put := {"glb:" + app: r["glb"], "info:" + app: r["app_info"]}
		for t: String in r["textures"]:
			if not main.texture_cache.has(t):
				put["tex:" + t] = r["textures"][t]
		if not String(r["ani"]).is_empty():
			put["ani:%s|%s" % [r["ani"], app]] = r["ani_made"]
		var mine: Array = []
		main.ahead_lock.lock()
		for k: String in put:
			if not main.ahead.has(k):
				main.ahead[k] = put[k]
				mine.append(k)
		main.ahead_lock.unlock()
		var template: Node3D = main._piece_template(g, app, (r["info"] as Dictionary).get("looks", []), name)
		if template != null and not String(r["ani"]).is_empty():
			main._world_library(g, template, app, r["ani"])
		main.ahead_lock.lock()
		for k: String in mine:  # what it did not need
			main.ahead.erase(k)
		main.ahead_lock.unlock()
	var own: Array = []
	for e: Array in main._standing_particles(r["info"]):
		own.append(["particle", String(e[0])])
	needs["actor:" + name] = own

