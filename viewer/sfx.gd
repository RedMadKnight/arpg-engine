## Sound effects of the actors' animations: an animation's keyed attachments (D3Game.animation_info
## "events", kept on the bound Animation as meta "events") play as they pass. An attachment of a sound
## (attach kind 3) plays that sound at the actor; a footstep (trigger kind 8) plays the actor's
## footstep sound: its actor tag for the surface under it (`surface_at`, main.gd: the scene part's
## .srf), run 0x10200 + the surface's type, walk 0x11000 + type; with no surface known or no sound
## for it, dirt, then grass and stone, are tried. An actor with the tag 0x11200 (footstep particles)
## leaves the surface's footstep and footprint particles too. An event plays with its
## chance (the byte at +8: 0 never, 255 always; braki 63) after its delay (a random whole tick count in
## [delay min, min + delta]); an animation started part-way plays the events it already passed with a
## start offset (the time passed since the key), dropped past the sample's end. An actor's same sound
## waits REPEAT_ACTOR to play again, any actor's REPEAT_ANY, when the module gives no play rules. A
## sound plays by its .snd record (braki 62, audio.gd sound_pick): its instance limit among these
## voices, cooldown, "not near the player", volume and pitch with their random spread, delay and fade-in,
## and its own distance falloff measured from the hero (hero_at), not from the camera; past the
## falloff maximum it does not start. Godot pans it; its own attenuation is off then.
extends Node

const AudioLib := preload("res://viewer/audio.gd")
const TRIGGER_FOOTSTEP := 8
const ATTACH_SOUND := 3
const FOOTSTEP_RUN := [0x10201, 0x10200, 0x10202]   # Run Dirt, Run Grass, Run Stone
const FOOTSTEP_WALK := [0x11001, 0x11000, 0x11002]  # Walk Dirt, Walk Grass, Walk Stone
const VOICES := 24
const UNIT_SIZE := 30.0
const MAX_DISTANCE := 160.0
const REPEAT_ACTOR := 1.5   # seconds before an actor's same sound (not a footstep) plays again
const REPEAT_ANY := 0.12    # seconds before any actor's same sound plays again

var g: Object = null
var audio: Node = null           # Audio (sound_stream)
var players: Array = []          # the AnimationPlayers to follow
var last := {}                   # player -> [animation name, position]
var footsteps := {}              # actor path -> [run sound, walk sound] (the fallback)
var surface_steps := {}          # [actor path, surface type, walking] -> sound ("" none)
var surface_at: Callable         # (node) -> surface_info of what it stands on ({} unknown): main.gd
var hero_at: Callable            # () -> the hero's position (game space): the falloff's listener, main.gd
var look_at_key: Callable        # (node, a look_events row): an effect group or a particle of an animation: main.gd
var step_particles: Callable     # (particle file, node): a footstep's particle at its feet: main.gd
const TAG_STEP_RUN := 0x10200
const TAG_STEP_WALK := 0x11000
const TAG_STEP_SLIDE := 0x11100
const STEP_SLIDES := 2      # a step event's kind: 0 runs, 1 walks, 2 slides (a monk's strikes)
const TAG_STEP_PARTICLES := 0x11200
var voices: Array[AudioStreamPlayer3D] = []
var next_voice := 0
var played := {}            # [actor node id, sound] or sound -> when (seconds)
var heard: Array[String] = []   # the sounds played lately (newest last), for tests and the status line


func _ready() -> void:
	for i in VOICES:
		var p := AudioStreamPlayer3D.new()
		p.bus = "Effects"
		p.unit_size = UNIT_SIZE
		p.max_distance = MAX_DISTANCE
		add_child(p)
		voices.append(p)
	(audio.get("duckers") as Array).append_array(voices)


func clear() -> void:
	players = []
	last.clear()
	played.clear()
	for v in voices:
		v.stop()


## The events of an animation_info permutation worth hearing: [time, sound file, trigger, footstep
## kind, chance, delay min (s), delay delta (s)] each.
static func sound_events(perm: Dictionary) -> Array:
	var out := []
	for e: Dictionary in perm.get("events", []):
		var file := String(e.get("file", ""))
		var trigger := int(e.get("trigger", -1))
		if (int(e.get("attach", -1)) == ATTACH_SOUND and file.ends_with(".snd")) or trigger == TRIGGER_FOOTSTEP:
			out.append([float(e.get("time", 0.0)), file if file.ends_with(".snd") else "", trigger,
					int(e.get("footstep", 0)), _chance(e), float(e.get("delay_min", 0.0)),
					float(e.get("delay_delta", 0.0))])
	return out


## The events of an animation_info permutation that show something: [time, file (.efg, .prt), hardpoint
## hash, attach type, chance, delay min (s), delay delta (s)] each. An animation of any actor carries
## them: a hero's skill, a monster's blow, a dying body.
static func look_events(perm: Dictionary) -> Array:
	var out := []
	for e: Dictionary in perm.get("events", []):
		var file := String(e.get("file", ""))
		if file.get_extension() in ["shk", "xpl", "trl", "lit", "acr"] or e.has("flash") or int(e.get("trigger", -1)) == 7:  # the event itself, after the rest
			out.append([float(e.get("time", 0.0)), file, int(e.get("hardpoint", 0)), int(e.get("attach", 0)),
					_chance(e), float(e.get("delay_min", 0.0)), float(e.get("delay_delta", 0.0)), 1.0, e])
		elif file.ends_with(".efg") or file.ends_with(".prt"):
			out.append([float(e.get("time", 0.0)), file, int(e.get("hardpoint", 0)), int(e.get("attach", 0)),
					_chance(e), float(e.get("delay_min", 0.0)), float(e.get("delay_delta", 0.0)), float(e.get("particle_scalar", 1.0))])
	return out


## An actor that is there as long as the animation plays (main.gd _animation_event): not too late for it.
static func _lasting(e: Array) -> bool:
	return e.size() > 8 and String(e[1]).ends_with(".acr") and int((e[8] as Dictionary).get("trigger", -1)) == 0


## An event's chance (0..1). The keyed attachment's chance is one byte at +8 (three padding bytes after
## it, zero in every Switch .ani; 255 in 90 % of the events): 0 never, else (byte + 1) / 255, 255
## always (braki 63, checked in the data). A module without "chance_byte" (an older build) read the
## word as a float, which says nothing: always then.
static func _chance(e: Dictionary) -> float:
	if not e.has("chance_byte"):
		return 1.0
	return clampf(float(e.get("chance", 1.0)), 0.0, 1.0)


## A delay drawn in whole ticks (1/60 s) from [low, low + spread] (seconds).
static func _delay(low: float, spread: float) -> float:
	var ticks := roundi(low * 60.0) + (randi() % (roundi(spread * 60.0) + 1) if spread > 0.0 else 0)
	return maxf(0.0, ticks / 60.0)


## The players that run (main.gd turns the far ones off four times a second): looked over again as often,
## a share each frame, or all at once when one comes or goes. A town has ~1600 players and only tens run.
const AWAKE_EVERY := 0.25
const LOOK_LATE := 0.25  # s: an animation started further past a look than this does not show it (ours)
var awake := {}  # the players that run -> true
var awake_next := 0
var awake_of := 0


func _awake_if(p: Variant) -> void:
	if is_instance_valid(p) and (p as AnimationPlayer).active:
		awake[p] = true


func _process(delta: float) -> void:
	if g == null or audio == null:
		return
	# some each frame, all when one came or went
	if players.size() != awake_of:
		awake_of = players.size()
		for p: Variant in players:
			_awake_if(p)
	for i in mini(awake_of, ceili(awake_of * delta / AWAKE_EVERY)):
		if awake_next >= awake_of:
			awake_next = 0
		_awake_if(players[awake_next])
		awake_next += 1
	for who: Variant in awake.keys():
		if not is_instance_valid(who):  # (untyped: gone since)
			awake.erase(who)
			continue
		var p: AnimationPlayer = who
		if not p.active:
			awake.erase(who)
			continue
		if not p.is_playing():
			continue
		var name := p.current_animation
		var anim := p.get_animation(name) if not name.is_empty() else null
		if anim == null:
			continue
		var now := p.current_animation_position
		var before: Array = last.get(p, ["", -1.0])
		last[p] = [name, now]
		if (anim.get_meta("events", []) as Array).is_empty() and (anim.get_meta("looks", []) as Array).is_empty():
			continue
		var fresh: bool = before[0] != name  # just started (maybe part-way)
		var from := float(before[1]) if not fresh else -0.001
		if from < 0.0 and not fresh:
			from = -0.001
		var piece := p.get_node_or_null(p.root_node) as Node3D
		if piece == null or not piece.visible:
			continue
		keys_passed(piece, anim, from, now, fresh)


## The events of an animation of `piece` whose times lie after `from` and up to `now` (seconds; a `now`
## before `from`: it looped), seen and heard. `fresh`: it has just started, maybe part-way.
func keys_passed(piece: Node3D, anim: Animation, from: float, now: float, fresh := false) -> void:
	if look_at_key.is_valid():
		for e: Array in anim.get_meta("looks", []):
			var due: float = e[0]
			if not ((due > from and due <= now) if now >= from else (due > from or due <= now)) \
					or fresh and now - due > LOOK_LATE and not _lasting(e) or float(e[4]) <= 0.0 or randf() >= float(e[4]):
				continue
			var hold := _delay(float(e[5]), float(e[6]))
			if hold <= 0.0:
				look_at_key.call(piece, e)
			else:
				var id := piece.get_instance_id()  # (it may be gone by then)
				get_tree().create_timer(hold).timeout.connect(func() -> void:
					if is_instance_id_valid(id) and bool(instance_from_id(id).get("visible")):
						look_at_key.call(instance_from_id(id), e))
	for e: Array in anim.get_meta("events", []):
		var t: float = e[0]
		var passed := (t > from and t <= now) if now >= from else (t > from or t <= now)  # looped
		if not passed or float(e[4]) <= 0.0 or randf() >= float(e[4]):
			continue
		# an animation started past the key: the sound starts that far into its sample
		var offset := maxf(0.0, now - t) if fresh else 0.0
		var wait := _delay(float(e[5]), float(e[6])) if e.size() > 6 else 0.0
		if wait <= 0.0:
			_play(e, piece, offset)
		else:
			var id := piece.get_instance_id()
			get_tree().create_timer(wait).timeout.connect(func() -> void:
				if is_instance_id_valid(id) and bool(instance_from_id(id).get("visible")):
					_play(e, instance_from_id(id), offset))


func _play(e: Array, piece: Node3D, offset := 0.0) -> void:
	var file: String = e[1]
	if int(e[2]) == TRIGGER_FOOTSTEP and file.is_empty():
		var actor := String(piece.get_meta("actor", ""))
		var ground: Dictionary = surface_at.call(piece) if surface_at.is_valid() else {}
		if not ground.is_empty():
			file = _surface_step(actor, int(ground["type"]), int(e[3]) == 1, int(e[3]) == STEP_SLIDES)
			if step_particles.is_valid() and _leaves_steps(actor):
				for k: String in ["footstep", "footprint"]:
					if not String(ground.get(k, "")).is_empty():
						step_particles.call(String(ground[k]), piece)
		if file.is_empty():
			file = _footstep(actor, int(e[3]) == 1)
	if file.is_empty():
		return
	var now := Time.get_ticks_msec() / 1000.0
	var mine := [piece.get_instance_id(), file]
	if not (audio.call("sound_rules", file) as Dictionary).has("flags"):  # no record rules: our windows
		if int(e[2]) != TRIGGER_FOOTSTEP and now - float(played.get(mine, -100.0)) < REPEAT_ACTOR:
			return
		if now - float(played.get(file, -100.0)) < REPEAT_ANY:
			return
	played[mine] = now
	played[file] = now
	play_at(file, piece.global_position, offset, 0.0, piece)  # keyframe events carry impulse 0


## The sounds of a blow landing, by the hit-by kind of the actor tags 0x16000..0x16007 (d3sno
## cov_tags: blade, blunt, hand to hand, arrow, fire, ice, lightning, poison). No actor we looked at
## sets those tags; these are the game's generic Combat_ sounds of the same kinds, matched by name
## (our reading).
const HIT_SOUNDS := {
	"blade": "Combat_ImpactSword", "blunt": "Combat_ImpactBlow", "hand": "Combat_ImpactHtH",
	"arrow": "Combat_ImpactArrow", "fire": "Combat_GetHitBy_Fire", "ice": "Combat_GetHitBy_Ice",
	"lightning": "Combat_GetHitBy_Lightning", "poison": "Combat_GetHitBy_Poison",
}
## The kind of blow a hero class lands with its basic attack: a monk's fists, a demon hunter's bolts,
## the rest their weapon's blade (by the actor's name).
static func hero_blow(actor: String) -> String:
	var n := actor.get_file().to_lower()
	return "hand" if n.begins_with("monk") else "arrow" if n.begins_with("demonhunter") else "blade"


## A blow of `kind` (a HIT_SOUNDS key) landing at a point. Held to the frame's end: when the game's
## own hit sound or hit effects were heard there meanwhile (hit_heard, main.gd _hit_shown, braki 65),
## this stand-in is dropped.
var pending_hits: Array = []   # [kind, at] waiting for the frame's end
var heard_hits: Array = []     # the points whose blow the game's own hit look and sound covered
func play_hit(kind: String, at: Vector3) -> void:
	if pending_hits.is_empty():
		_flush_hits.call_deferred()
	pending_hits.append([kind, at])


## The game's own hit sound or effect played at `at` this frame.
func hit_heard(at: Vector3) -> void:
	if pending_hits.is_empty() and heard_hits.is_empty():
		_flush_hits.call_deferred()  # cleared at the frame's end even with no stand-in waiting
	heard_hits.append(at)


func _flush_hits() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	for h: Array in pending_hits:
		var at: Vector3 = h[1]
		if heard_hits.any(func(p: Vector3) -> bool: return p.distance_to(at) < 0.5):
			continue
		var name: String = HIT_SOUNDS.get(String(h[0]), HIT_SOUNDS["blunt"])
		if now - float(played.get(name, -100.0)) < REPEAT_ANY:
			continue
		played[name] = now
		play_at("Sound" + char(92) + name + ".snd", at)
	pending_hits.clear()
	heard_hits.clear()


## Plays a sound (.snd) at a point, `offset` seconds into its sample (none past its end), with an
## `impulse` (1 a plain play, 0 an animation key's event: no impulse attenuation), by its record's
## rules (braki 62): limit, cooldown, not near the hero, falloff from the hero. One started from an actor
## (`by`) that is out of the hero's sight is muffled (braki2 416). `last_voice` is what plays it (null none).
var last_voice: AudioStreamPlayer3D = null
func play_at(sound: String, at: Vector3, offset := 0.0, impulse := 1.0, by: Variant = null) -> void:
	last_voice = null
	var known: Dictionary = (audio.get("sound_infos") as Dictionary).get(sound, {})
	if float(known.get("falloff_max", 0.0)) > 0.0 and hero_at.is_valid() \
			and at.distance_to(hero_at.call()) >= float(known["falloff_max"]):
		return  # out of hearing: not worth reading
	var fetch: Callable = audio.get("fetch")
	if fetch.is_valid() and bool(fetch.call("sound", sound, play_at.bind(sound, at, offset, impulse,
			by if is_instance_valid(by) else null))):
		return  # played as soon as it is read (live_reader.gd)
	var info: Dictionary = audio.call("sound_rules", sound)
	var flags := int(info.get("flags", 0))
	var near: Vector3 = hero_at.call() if hero_at.is_valid() else at
	var d := at.distance_to(near)
	var v: AudioStreamPlayer3D = null
	if flags & AudioLib.SND_LIMIT and int(info.get("limit", 0)) > 0:
		var copies: Array = []
		for c in voices:
			if c.playing and String(c.get_meta("sound", "")) == sound:
				copies.append(c)
		if copies.size() >= int(info["limit"]):
			if int(info.get("limit_rule", 0)) == 0:
				return
			v = AudioLib._limit_victim(copies, int(info.get("limit_rule", 0)),
					func(c: Node) -> float: return (c as Node3D).global_position.distance_to(near)) as AudioStreamPlayer3D
			v.stop()
	if flags & AudioLib.SND_NOT_NEAR and hero_at.is_valid() and d <= AudioLib.SND_NEAR:
		return
	var ruled := info.has("falloff_max")
	if ruled and float(info["falloff_max"]) > 0.0 and d >= float(info["falloff_max"]):
		return
	var pick: Dictionary = audio.call("sound_pick", sound, impulse)
	if pick.is_empty():
		return
	var s: AudioStream = pick["stream"]
	if offset > 0.0 and offset >= s.get_length():
		return
	if v == null:
		v = _free_voice(int(info.get("priority", 0)))
		if v == null:
			return
	v.set_meta("priority", int(info.get("priority", 0)))
	v.stop()
	v.stream = s
	v.global_position = at
	var gain := 1.0
	if ruled:
		gain = AudioLib.falloff_gain(info, d)
		v.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
		v.attenuation_filter_db = 0.0
		v.max_distance = 0.0  # (the falloff is the hero's; the microphone stands farther off)
	else:  # no rules of its own (ours): by its distance from the hero too
		if d > MAX_DISTANCE:
			return
		gain = minf(1.0, UNIT_SIZE / maxf(d, 0.1))
		v.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
		v.attenuation_filter_db = 0.0
		v.max_distance = 0.0
	var gain_db := linear_to_db(maxf(gain, 0.0001))
	v.set_meta("sound", sound)
	v.set_meta("started", Time.get_ticks_msec())
	v.set_meta("falloff_db", gain_db)
	v.set_meta("fade_out", float(pick["fade_out"]))
	audio.call("_start", v, pick, gain_db, offset)
	if is_instance_valid(by) and (by as Node).has_meta("los_hidden") and not flags & AudioLib.SND_NOT_MUFFLED:
		v.bus = audio.call("muffled", String(v.bus))
	last_voice = v
	heard.append(sound.get_file())
	if heard.size() > 64:
		heard.pop_front()


## Ends a voice before its sound does, over the sound's fade-out time; `started`: only if it still plays that one.
func hush(v: AudioStreamPlayer3D, started: int) -> void:
	if v == null or int(v.get_meta("started", -1)) != started:
		return
	v.set_meta("busy", 0)
	if not v.playing:
		v.set_meta("started", -1)  # (its delay still runs: it will not start)
		return
	if v.has_meta("fading"):
		(v.get_meta("fading") as Tween).kill()
	var fade := create_tween()
	fade.tween_property(v, "volume_db", AudioLib.SILENT_DB, maxf(float(v.get_meta("fade_out", 0.0)), HUSH_LEAST))
	fade.tween_callback(func() -> void:
		if int(v.get_meta("started", -1)) == started:
			v.stop())
	v.set_meta("fading", fade)
const HUSH_LEAST := 0.03  # seconds, so that it does not click (ours)


## Whether a sound plays on until it is ended (.snd flag bit 2).
func loops(sound: String) -> bool:
	return int((audio.call("sound_rules", sound) as Dictionary).get("flags", 0)) & AudioLib.SND_LOOPS != 0


## A voice for a sound of a priority: a silent one, else the least important's that is no more important
## than it (the oldest of those); null when all that play matter more.
func _free_voice(priority: int) -> AudioStreamPlayer3D:
	var worst: AudioStreamPlayer3D = null
	var now := Time.get_ticks_msec()
	for i in voices.size():
		var v := voices[(next_voice + i) % voices.size()]
		if not v.playing and now >= int(v.get_meta("busy", 0)):
			next_voice = (next_voice + i + 1) % voices.size()
			return v
		var p := int(v.get_meta("priority", 0))
		if p > priority:
			continue
		if worst == null or p < int(worst.get_meta("priority", 0)) or p == int(worst.get_meta("priority", 0)) \
				and int(v.get_meta("started", 0)) < int(worst.get_meta("started", 0)):
			worst = v
	return worst


## The actor's footstep sound for a surface type ("" when it has none).
func _surface_step(actor: String, type: int, walking: bool, sliding := false) -> String:
	var key := [actor, type, walking, sliding]
	if not surface_steps.has(key):
		var tags: Dictionary = (g.call("actor_info", actor) as Dictionary).get("sno_tags", {})
		var tag := (TAG_STEP_WALK if walking else TAG_STEP_RUN) + type
		if walking and not tags.has(tag):
			tag = TAG_STEP_RUN + type
		if sliding and tags.has(TAG_STEP_SLIDE + type):  # (few actors have one: else the run's)
			tag = TAG_STEP_SLIDE + type
		var name: String = g.call("sno_name", 40, int(tags[tag])) if tags.has(tag) else ""
		surface_steps[key] = "Sound" + char(92) + name + ".snd" if not name.is_empty() else ""
	return surface_steps[key]


func _leaves_steps(actor: String) -> bool:
	var key := [actor, "particles"]
	if not surface_steps.has(key):
		var tags: Dictionary = (g.call("actor_info", actor) as Dictionary).get("tags", {})
		surface_steps[key] = int(tags.get(TAG_STEP_PARTICLES, 0)) != 0
	return surface_steps[key]


func _footstep(actor: String, walking: bool) -> String:
	if actor.is_empty():
		return ""
	if not footsteps.has(actor):
		var tags: Dictionary = (g.call("actor_info", actor) as Dictionary).get("sno_tags", {})
		var pick := func(list: Array) -> String:
			for tag: int in list:
				if tags.has(tag):
					var name: String = g.call("sno_name", 40, int(tags[tag]))
					if not name.is_empty():
						return "Sound" + char(92) + name + ".snd"
			return ""
		var run: String = pick.call(FOOTSTEP_RUN)
		var walk: String = pick.call(FOOTSTEP_WALK)
		footsteps[actor] = [run, walk if not walk.is_empty() else run]
	return footsteps[actor][1 if walking else 0]
