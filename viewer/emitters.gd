## Ambient sounds with a place of their own (.ams): the world's ambient-sound markers (marker type 6, a
## capsule of the marker's Capsule Length) and what actors and effect groups put on themselves (an event of
## attach kind 5): fires, falling water, machines, portals. Each loops its background sound, by that
## sound's own falloff from the hero, and plays its random sounds and its fixed-interval sound now and then.
## A looping sound (.snd flag bit 2) that an actor or an effect puts on is a spot too, of that sound alone.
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
	var event := false          # a sound by itself: at once and from its start, ended over its fade-out
	var was := Vector3.INF      # where it was heard last frame, for its Doppler
	var bone := -2              # the joint its sound goes by (scene_info "joint"): -2 not looked for, -1 none
	var skeleton: Skeleton3D = null
	var turned := Quaternion.IDENTITY
	var speed := 0.0            # radians a second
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
## The spots are looked at some each frame, all of them in LOOK_EVERY (a bog's thousand at once held every 15th
## frame for over 10 ms); a sound an effect just put on is weighed at once against those of the last round.
var look_next := -1         # the next to look at in this round, the last first; -1 a new round
var round_heard: Array = []  # what this round heard so far [[loudness, spot, place, gain], ...]
var round_near: Array = []
var round_ranges := {}
var heard_last: Array = []  # of the last whole round
var near_last: Array = []   # its near spots
var fresh: Array = []       # sounds put on since the last frame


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
	look_next = -1
	for list: Array in [round_heard, round_near, heard_last, near_last, fresh]:
		list.clear()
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


## A spot of one looping sound (.snd), under `parent` until the spot is freed. Each effect has its own, so
## that one's end does not end another's; of those alike on one actor one is heard (_one_each).
func add_sound(sound: String, parent: Node3D, at := Transform3D.IDENTITY) -> Spot:
	if parent == null:
		return null
	var s := Spot.new()
	s.file = sound
	s.info = {"background": sound}
	s.known = true
	s.event = true
	s.transform = at
	parent.add_child(s)
	spots.append(s)
	fresh.append(s)
	return s


## As add, but a spot of that file already on `parent` serves (an effect group played again on one actor).
func add_once(file: String, parent: Node3D, at := Transform3D.IDENTITY) -> Spot:
	for c in parent.get_children():
		if c is Spot and (c as Spot).file == file and not c.is_queued_for_deletion():
			return c
	return add(file, parent, at)


## What of an actor's events are its ambient sounds and its sounds from the start: [file, hardpoint] each
## (put_on plays of the latter the looping ones).
static func standing(info: Dictionary) -> Array:
	var out: Array = []
	for e: Dictionary in info.get("events", []):
		if int(e["message"]) == 1000 and int(e["trigger"]) in [0, 25] and (int(e["attach"]) == 5 \
				and String(e["file"]).ends_with(".ams") or int(e["attach"]) == 3 and String(e["file"]).ends_with(".snd")):
			out.append([String(e["file"]), int(e["hardpoint"])])
	return out


## Puts an actor's ambient sounds (standing) on its piece.
func put_on(g: Object, piece: Node3D, app: String, rows: Array) -> void:
	for r: Array in rows:
		var one := String(r[0]).ends_with(".snd")
		if one and not main.sfx.loops(String(r[0])):
			continue
		var spot: Variant = main.call("_hardpoint_local", g, app, int(r[1]))
		if spot != null:  # a hardpoint its appearance lacks: no attachment
			if one:
				add_sound(String(r[0]), piece, spot)
			else:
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
	_look_at_some(hero, delta)
	for p in players:
		if not p.playing:
			continue
		var goal := float(p.get_meta("goal", AudioLib.SILENT_DB))
		p.volume_db = move_toward(float(p.get_meta("level", p.volume_db)), goal,
				float(p.get_meta("glide_out" if goal <= AudioLib.SILENT_DB else "glide", GLIDE)) * delta)
		if goal <= AudioLib.SILENT_DB and p.volume_db <= AudioLib.SILENT_DB:
			p.stop()
	for id: int in on:
		if is_instance_id_valid(id):
			_go_along(instance_from_id(id), on[id], hero, delta)
			if ((instance_from_id(id) as Spot).info).has("joint"):
				_swing(instance_from_id(id), on[id], delta)
	for s: Variant in near_last:
		if is_instance_valid(s) and s.near and s.known:
			_tick(s, hero, delta)


## A playing spot's loop goes where the spot goes; its pitch follows its speed by the sound's Doppler factor.
func _go_along(s: Spot, p: AudioStreamPlayer3D, hero: Vector3, delta: float) -> void:
	if not s.is_inside_tree():
		return
	var at := s.nearest(hero)
	p.global_position = at
	var factor := float(p.get_meta("doppler", 0.0))
	if factor == 0.0 or delta <= 0.0:
		return
	if s.was.is_finite():
		var nearer := clampf((s.was.distance_to(hero) - at.distance_to(hero)) / delta, -FASTEST, FASTEST)
		p.pitch_scale = lerpf(p.pitch_scale, float(p.get_meta("pitch", 1.0)) * AudioLib.doppler_pitch(factor, nearer), 0.3)
	s.was = at


## A swinging thing's creak (a sign, a cage, a shutter): as loud and as high as its joint turns fast, between the
## file's two speeds each (radians a second: our reading of the unit). Its volume is a share of the sound's own.
func _swing(s: Spot, p: AudioStreamPlayer3D, delta: float) -> void:
	p.set_meta("level", p.volume_db)  # what the glide goes on from; the turning only takes off it
	if s.bone >= 0 and not is_instance_valid(s.skeleton):
		s.bone = -2
	if s.bone == -2:
		var piece := s.get_parent()
		var app := String(piece.get_meta("app", "")) if piece != null else ""
		var g: Object = main.call("_native_game")
		var skeletons: Array = piece.find_children("*", "Skeleton3D", true, false) if piece != null else []
		if g != null and not app.is_empty() and not skeletons.is_empty():
			var bones: Array = (g.call("appearance_info", app) as Dictionary).get("bones", [])
			for sk: Skeleton3D in skeletons:
				if sk.get_bone_count() == bones.size():
					s.skeleton = sk
					break
			if s.skeleton != null:
				for i in bones.size():
					if int(s.info["joint"]) in (bones[i].get("joints", []) as Array):
						s.bone = i
			if s.bone < 0:
				s.bone = -1  # it has no such joint
		if s.bone >= 0:
			s.turned = s.skeleton.get_bone_pose_rotation(s.bone)
	if s.bone < 0 or delta <= 0.0:  # (its model not in yet: still)
		p.volume_db = AudioLib.SILENT_DB + 0.5 if s.bone < 0 else p.volume_db
		return
	var now := s.skeleton.get_bone_pose_rotation(s.bone)
	s.speed = lerpf(s.speed, minf(now.angle_to(s.turned) / delta, 20.0), minf(1.0, delta * 8.0))
	s.turned = now
	var loud := _between(s.info["joint_volume"], s.speed)
	p.volume_db = maxf(minf(p.volume_db, float(p.get_meta("goal", 0.0)) + linear_to_db(maxf(loud, 0.0001))), AudioLib.SILENT_DB + 0.5)
	p.pitch_scale = float(p.get_meta("pitch", 1.0)) * pow(2.0, float(s.info["joint_semitones"]) * _between(s.info["joint_pitch"], s.speed) / 12.0)


static func _between(least_more: Vector2, speed: float) -> float:
	if least_more.y <= 0.0:
		return 1.0 if speed >= least_more.x else 0.0
	return clampf((speed - least_more.x) / least_more.y, 0.0, 1.0)


const FASTEST := 300.0  # units a second: faster is a jump (ours)


## Of the looping sounds of actors and effects ([loudness, spot, ...], the loudest first) those to hear: one of
## a kind on one actor, and no more of a kind than its .snd's instance limit.
func _one_each(heard: Array) -> Array:
	var had := {}
	var many := {}
	return heard.filter(func(h: Array) -> bool:
		var s: Spot = h[1]
		if not s.event:
			return true
		var key := [s.get_parent().get_instance_id(), s.file] if s.get_parent() != main.walker.get_parent() else [s.get_instance_id(), s.file]
		if had.has(key):
			return false
		var rules: Dictionary = audio.call("sound_rules", s.file)
		if int(rules.get("flags", 0)) & AudioLib.SND_LIMIT and int(rules.get("limit", 0)) > 0 \
				and int(many.get(s.file, 0)) >= int(rules["limit"]):
			return false
		had[key] = true
		many[s.file] = int(many.get(s.file, 0)) + 1
		return true)


## Out of the hero's sight behind something, its body not drawn (main.gd _los_show): still heard, muffled.
static func _unseen(s: Spot) -> bool:
	var on_it := s.get_parent() as Node3D
	return on_it != null and on_it.has_meta("los_hidden") and on_it.is_visible_in_tree()


func _look_at_some(hero: Vector3, delta: float) -> void:
	if look_next < 0:
		look_next = spots.size() - 1
		round_heard = []
		round_near = []
		round_ranges = {}
	look_next = mini(look_next, spots.size() - 1)
	for _n in ceili(spots.size() * delta / LOOK_EVERY):
		if look_next < 0:
			break
		var s: Variant = spots[look_next]
		if not is_instance_valid(s) or (s as Spot).is_queued_for_deletion():
			spots.remove_at(look_next)
		else:
			var row := _hear(s, hero, round_ranges)
			if (s as Spot).near:
				round_near.append(s)
			if not row.is_empty():
				round_heard.append(row)
		look_next -= 1
	var whole := look_next < 0
	if whole:
		heard_last = round_heard
		near_last = round_near
	if not fresh.is_empty():
		for s: Variant in fresh:
			if is_instance_valid(s) and not (s as Spot).is_queued_for_deletion() \
					and not heard_last.any(func(h: Array) -> bool: return is_same(h[1], s)):
				var row := _hear(s, hero, {})
				if not row.is_empty():
					heard_last.append(row)
					if look_next >= 0 and not round_heard.any(func(h: Array) -> bool: return is_same(h[1], s)):
						round_heard.append(row)  # (the round under way, from the last down, is past it)
		fresh.clear()
		whole = true
	if whole:
		heard_last = heard_last.filter(func(h: Array) -> bool:
			return is_instance_valid(h[1]) and not (h[1] as Spot).is_queued_for_deletion() and (h[1] as Spot).is_inside_tree())
		_play(heard_last.duplicate())


## A spot looked at: whether it is near (Spot.near) and how it is heard, [loudness, spot, place, gain] ([] not at all).
func _hear(s: Spot, hero: Vector3, ranges: Dictionary) -> Array:
	s.near = false
	if not s.is_inside_tree() or not (s.is_visible_in_tree() or _unseen(s)):
		return []
	if s.event and s.get_parent().get_meta("dead", false):
		return []  # what lies dead hums no more (ours)
	var place := s.nearest(hero)
	var d := place.distance_to(hero)
	if d > FAR:
		return []
	if not s.quest_range.is_empty():
		if not ranges.has(s.quest_range):
			ranges[s.quest_range] = bool(main.call("_range_holds", s.quest_range))
		if not ranges[s.quest_range]:
			return []
	if not s.known:
		var fetch: Callable = audio.get("fetch")
		if fetch.is_valid() and bool(fetch.call("ambient", s.file, Callable())):
			return []  # being read
		s.info = audio.call("scene_info", "ambient", s.file)
		s.known = true
		for k in 2:
			s.waits[k] = AudioLib.random_period(s.info, k)
		s.fixed_wait = AudioLib.fixed_first(s.info)
	s.near = true
	var background := String(s.info.get("background", ""))
	if background.is_empty():
		return []
	var fetch_sound: Callable = audio.get("fetch")
	if fetch_sound.is_valid() and bool(fetch_sound.call("sound", background, Callable())):
		return []
	var rules: Dictionary = audio.call("sound_rules", background)
	var gain := AudioLib.falloff_gain(rules, d)
	if gain <= 0.001:
		return []
	var held := 1.41 if on.has(s.get_instance_id()) else 1.0  # (3 dB: two of one sound do not take turns)
	return [gain * db_to_linear(float(rules.get("volume", 0.0))) * held, s, place, gain]


## The loudest of those heard play.
func _play(heard: Array) -> void:
	heard.sort_custom(func(a: Array, b: Array) -> bool:
		return a[0] > b[0] if a[0] != b[0] else on.has(a[1].get_instance_id()) and not on.has(b[1].get_instance_id()))
	heard = _one_each(heard)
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
			if p.has_meta("level"):
				p.remove_meta("level")
			var into := float(pick.get("fade_in", 0.0))
			var out_of := float(pick.get("fade_out", 0.0))
			p.set_meta("glide", GLIDE if not s.event else -AudioLib.SILENT_DB / maxf(into, 0.05))
			p.set_meta("glide_out", GLIDE if out_of <= 0.0 and not s.event else -AudioLib.SILENT_DB / maxf(out_of, 0.05))
			p.set_meta("doppler", float((pick["info"] as Dictionary).get("doppler", 0.0)))
			p.set_meta("pitch", float(pick["pitch"]))
			s.was = Vector3.INF
			p.set_meta("open_bus", audio.call("dsp_bus", pick["info"], audio.call("bus_for", pick["info"], true), p))
			p.set_meta("duck", float((pick["info"] as Dictionary).get("duck", 0.0)))
			p.set_meta("volume", float(pick["volume_db"]))
			var anywhere: bool = not s.event or int((pick["info"] as Dictionary).get("flags", 0)) & AudioLib.SND_RANDOM_START
			p.play(randf() * p.stream.get_length() if anywhere else 0.0)  # (a background somewhere in its loop: ours)
			on[id] = p
		var player: AudioStreamPlayer3D = on[id]
		player.global_position = h[2]
		var open := String(player.get_meta("open_bus", "Ambience"))
		var rules_of: Dictionary = audio.call("sound_rules", String(s.info["background"]))
		var bus := open if not _unseen(s) or int(rules_of.get("flags", 0)) & AudioLib.SND_NOT_MUFFLED else String(audio.call("muffled", open))
		if player.bus != bus:
			player.bus = bus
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
