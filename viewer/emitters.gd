## Ambient sounds with a place of their own (.ams): the world's ambient-sound markers (marker type 6, a
## capsule of the marker's Capsule Length) and what actors and effect groups put on themselves (an event of
## attach kind 5): fires, falling water, machines, portals. Each loops its background sound, by that
## sound's own falloff from the hero, and plays its random sounds and its fixed-interval sound now and then.
##
## A spot is a node, so it goes with the actor or effect it is on. Ours: at most MOST backgrounds play at
## once, the loudest; how fast a loop comes and goes (GLIDE); the capsule lies along the marker's X axis.
extends Node

const AudioLib := preload("res://viewer/audio.gd")
const MOST := 16
const LOOK_EVERY := 0.25
const FAR := 200.0          # game units: past it a spot is not looked at
const GLIDE := 60.0         # dB a second

class Spot extends Node3D:
	var file := ""
	var half := 0.0             # half the capsule's length
	var quest_range := ""       # "" always
	var info := {}
	var known := false
	var waits: Array[float] = [-1.0, -1.0]
	var fixed_wait := -1.0
	var near := false           # within FAR and its range holds, at the last look

	## The point of the capsule nearest to `p`.
	func nearest(p: Vector3) -> Vector3:
		if half <= 0.0:
			return global_position
		var axis := global_basis.x.normalized()
		return global_position + axis * clampf((p - global_position).dot(axis), -half, half)

var main: Node = null
var audio: Node = null
var spots: Array[Spot] = []
var players: Array[AudioStreamPlayer3D] = []
var on := {}                # Spot instance id -> its player
var look_wait := 0.0


func _ready() -> void:
	audio.call("world_bus")
	for i in MOST:
		var p := AudioStreamPlayer3D.new()
		p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
		p.attenuation_filter_db = 0.0
		p.max_distance = 0.0
		p.volume_db = AudioLib.SILENT_DB
		add_child(p)
		players.append(p)
	(audio.get("duckers") as Array).append_array(players)


func clear() -> void:
	for s in spots:
		if is_instance_valid(s):
			s.queue_free()
	spots.clear()
	on.clear()
	for p in players:
		p.stop()


## A spot playing `file`, put under `parent` (null without either).
func add(file: String, parent: Node3D, at := Transform3D.IDENTITY, length := 0.0, quest_range := "") -> Spot:
	if parent == null or not file.ends_with(".ams"):
		return null
	var s := Spot.new()
	s.file = file
	s.half = length * 0.5
	s.quest_range = quest_range
	s.transform = at
	parent.add_child(s)
	spots.append(s)
	return s


## As add, but a spot of that file already on `parent` serves (an effect group played again on one actor).
func add_once(file: String, parent: Node3D, at := Transform3D.IDENTITY) -> Spot:
	for c in parent.get_children():
		if c is Spot and (c as Spot).file == file and not c.is_queued_for_deletion():
			return c
	return add(file, parent, at)


## What of an actor's events are its ambient sounds from the start: [file, hardpoint] each.
static func standing(info: Dictionary) -> Array:
	var out: Array = []
	for e: Dictionary in info.get("events", []):
		if int(e["message"]) == 1000 and int(e["trigger"]) in [0, 25] and int(e["attach"]) == 5 \
				and String(e["file"]).ends_with(".ams"):
			out.append([String(e["file"]), int(e["hardpoint"])])
	return out


## Puts an actor's ambient sounds (standing) on its piece.
func put_on(g: Object, piece: Node3D, app: String, rows: Array) -> void:
	for r: Array in rows:
		var spot: Variant = main.call("_hardpoint_local", g, app, int(r[1]))
		if spot != null:  # a hardpoint its appearance lacks: no attachment
			add(String(r[0]), piece, spot)


func _process(delta: float) -> void:
	if main.walker == null or not is_instance_valid(main.walker) or not main.walker.is_inside_tree():
		return
	if not main.world_sound_on:  # the menus, a world not shown yet
		if not on.is_empty():
			for p in players:
				p.stop()
			on.clear()
		return
	var hero: Vector3 = main.walker.global_position
	look_wait -= delta
	if look_wait <= 0.0:
		look_wait = LOOK_EVERY
		_look(hero)
	for p in players:
		if not p.playing:
			continue
		var goal := float(p.get_meta("goal", AudioLib.SILENT_DB))
		p.volume_db = move_toward(p.volume_db, goal, GLIDE * delta)
		if goal <= AudioLib.SILENT_DB and p.volume_db <= AudioLib.SILENT_DB:
			p.stop()
	for s in spots:
		if is_instance_valid(s) and s.near and s.known:
			_tick(s, hero, delta)


func _look(hero: Vector3) -> void:
	var ranges := {}
	var heard: Array = []  # [gain, spot, place, rules]
	for i in range(spots.size() - 1, -1, -1):
		var s := spots[i]
		if not is_instance_valid(s) or s.is_queued_for_deletion():
			spots.remove_at(i)
			continue
		s.near = false
		if not s.is_inside_tree() or not s.is_visible_in_tree():
			continue
		var place := s.nearest(hero)
		var d := place.distance_to(hero)
		if d > FAR:
			continue
		if not s.quest_range.is_empty():
			if not ranges.has(s.quest_range):
				ranges[s.quest_range] = bool(main.call("_range_holds", s.quest_range))
			if not ranges[s.quest_range]:
				continue
		if not s.known:
			var fetch: Callable = audio.get("fetch")
			if fetch.is_valid() and bool(fetch.call("ambient", s.file, Callable())):
				continue  # being read
			s.info = audio.call("scene_info", "ambient", s.file)
			s.known = true
			for k in 2:
				s.waits[k] = AudioLib.random_period(s.info, k)
			s.fixed_wait = AudioLib.fixed_first(s.info)
		s.near = true
		var background := String(s.info.get("background", ""))
		if background.is_empty():
			continue
		var fetch_sound: Callable = audio.get("fetch")
		if fetch_sound.is_valid() and bool(fetch_sound.call("sound", background, Callable())):
			continue
		var rules: Dictionary = audio.call("sound_rules", background)
		var gain := AudioLib.falloff_gain(rules, d)
		if gain > 0.001:
			heard.append([gain * db_to_linear(float(rules.get("volume", 0.0))), s, place, gain])
	heard.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	if heard.size() > MOST:
		heard.resize(MOST)
	var kept := {}
	for h: Array in heard:
		kept[(h[1] as Spot).get_instance_id()] = true
	for id: int in on.keys():
		if not kept.has(id):
			(on[id] as AudioStreamPlayer3D).set_meta("goal", AudioLib.SILENT_DB)
			on.erase(id)
	for h: Array in heard:
		var s: Spot = h[1]
		var id := s.get_instance_id()
		if not on.has(id):
			var p := _free_player()
			if p == null:
				continue
			var pick: Dictionary = audio.call("background_pick", String(s.info["background"]))
			if pick.is_empty():
				continue
			p.stream = pick["stream"]
			p.pitch_scale = float(pick["pitch"])
			p.volume_db = AudioLib.SILENT_DB
			p.bus = audio.call("bus_for", pick["info"], true)
			p.set_meta("duck", float((pick["info"] as Dictionary).get("duck", 0.0)))
			p.set_meta("volume", float(pick["volume_db"]))
			p.play(randf() * p.stream.get_length())  # (each somewhere else in its loop: ours)
			on[id] = p
		var player: AudioStreamPlayer3D = on[id]
		player.global_position = h[2]
		player.set_meta("goal", maxf(float(player.get_meta("volume", 0.0)) + linear_to_db(float(h[3])), AudioLib.SILENT_DB + 1.0))


## A player no spot holds: a silent one, else one on its way out.
func _free_player() -> AudioStreamPlayer3D:
	var going: AudioStreamPlayer3D = null
	var held := on.values()
	for p in players:
		if p in held:
			continue
		if not p.playing:
			return p
		if going == null or p.volume_db < going.volume_db:
			going = p
	return going


func _tick(s: Spot, hero: Vector3, delta: float) -> void:
	for i in 2:
		if s.waits[i] >= 0.0:
			s.waits[i] -= delta
			if s.waits[i] < 0.0:
				var r: Dictionary = (s.info["random"] as Array)[i]
				main.sfx.call("play_at", String(r["sound"]), AudioLib.around(s.nearest(hero), r))
				s.waits[i] = AudioLib.random_period(s.info, i)
	if s.fixed_wait >= 0.0:
		s.fixed_wait -= delta
		if s.fixed_wait < 0.0:
			main.sfx.call("play_at", String(s.info["fixed"]), s.nearest(hero))
			s.fixed_wait = maxf(0.1, float(s.info.get("interval_length", 0.0)))
