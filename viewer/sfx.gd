## Sound effects of the actors' animations: an animation's keyed attachments (D3Game.animation_info
## "events", kept on the bound Animation as meta "events") play as they pass. An attachment of a sound
## (attach kind 3) plays that sound at the actor; a footstep (trigger kind 8) plays the actor's
## footstep sound (its actor tag for the ground, d3sno cov_tags 0x10200.. run, 0x11000.. walk; the
## ground's material is not read, so dirt, then grass and stone, are tried). An event plays with its
## chance (below 1% taken as always); an actor's same sound waits REPEAT_ACTOR to play again, any
## actor's REPEAT_ANY. Sounds are positional: farther actors are quieter.
extends Node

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
var footsteps := {}              # actor path -> [run sound, walk sound]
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


func clear() -> void:
	players = []
	last.clear()
	played.clear()
	for v in voices:
		v.stop()


## The events of an animation_info permutation worth hearing: [time, sound file, trigger, footstep
## kind, chance] each.
static func sound_events(perm: Dictionary) -> Array:
	var out := []
	for e: Dictionary in perm.get("events", []):
		var file := String(e.get("file", ""))
		var trigger := int(e.get("trigger", -1))
		if (int(e.get("attach", -1)) == ATTACH_SOUND and file.ends_with(".snd")) or trigger == TRIGGER_FOOTSTEP:
			out.append([float(e.get("time", 0.0)), file if file.ends_with(".snd") else "", trigger,
					int(e.get("footstep", 0)), _chance(float(e.get("chance", 1.0)))])
	return out


## An event's chance; one below 1% (0 in most of the game's events, a denormal such as 3.6e-43, an
## integer's bits, in the footsteps) is taken as "always": such events would never play, and the idle,
## attack and death sounds of the monsters and every footstep have it (our reading).
static func _chance(c: float) -> float:
	return 1.0 if c < 0.01 or c > 1.0 else c


func _process(_delta: float) -> void:
	if g == null or audio == null:
		return
	for p: AnimationPlayer in players:
		if not is_instance_valid(p) or not p.active or not p.is_playing():
			continue
		var name := p.current_animation
		var anim := p.get_animation(name) if not name.is_empty() else null
		if anim == null:
			continue
		var now := p.current_animation_position
		var before: Array = last.get(p, ["", -1.0])
		last[p] = [name, now]
		var events: Array = anim.get_meta("events", [])
		if events.is_empty():
			continue
		var from := float(before[1]) if before[0] == name else -0.001
		if from < 0.0 and before[0] == name:
			from = -0.001
		var piece := p.get_node_or_null(p.root_node) as Node3D
		if piece == null or not piece.visible:
			continue
		for e: Array in events:
			var t: float = e[0]
			var passed := (t > from and t <= now) if now >= from else (t > from or t <= now)  # looped
			if passed and randf() <= float(e[4]):
				_play(e, piece)


func _play(e: Array, piece: Node3D) -> void:
	var file: String = e[1]
	if int(e[2]) == TRIGGER_FOOTSTEP and file.is_empty():
		file = _footstep(String(piece.get_meta("actor", "")), int(e[3]) == 1)
	if file.is_empty():
		return
	var now := Time.get_ticks_msec() / 1000.0
	var mine := [piece.get_instance_id(), file]
	if int(e[2]) != TRIGGER_FOOTSTEP and now - float(played.get(mine, -100.0)) < REPEAT_ACTOR:
		return
	if now - float(played.get(file, -100.0)) < REPEAT_ANY:
		return
	played[mine] = now
	played[file] = now
	play_at(file, piece.global_position)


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


## A blow of `kind` (a HIT_SOUNDS key) landing at a point.
func play_hit(kind: String, at: Vector3) -> void:
	var name: String = HIT_SOUNDS.get(kind, HIT_SOUNDS["blunt"])
	var now := Time.get_ticks_msec() / 1000.0
	if now - float(played.get(name, -100.0)) < REPEAT_ANY:
		return
	played[name] = now
	play_at("Sound" + char(92) + name + ".snd", at)


## Plays a sound (.snd) at a point.
func play_at(sound: String, at: Vector3) -> void:
	var s: AudioStream = audio.call("sound_stream", sound)
	if s == null:
		return
	var v := voices[next_voice]
	next_voice = (next_voice + 1) % voices.size()
	v.stream = s
	v.global_position = at
	v.play()
	heard.append(sound.get_file())
	if heard.size() > 64:
		heard.pop_front()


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
