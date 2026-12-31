## The world's traps (ours, after the game's actors; how the game's scripts set them off is not read):
## a chandelier or a brazier that falls, a log stack or a dropping log that rolls, stones, rocks or a
## grate that come down, a punji trap that snaps. Found by their actors (names, gizmo kind) in every
## world, set off once:
##  - those the hero can break (gizmo Destroyable Object 48, Breakable Chest 23: chandeliers, braziers,
##    log stacks) by a blow or a click, as other breakable things;
##  - by a switch (a trap's switch, gizmo 1 with "Switch" in its name: the cathedral's chandelier
##    chains) used by the hero: the trap its marker links to (the link names the trap marker's hash
##    in the same scene; of two traps with that hash, the nearer one not fallen yet), else the
##    nearest within SWITCH_REACH;
##  - those that come down by themselves (gizmo 60: stones, rocks, dropping logs, grates, punji
##    traps, censers) when the hero comes within NEAR of them.
## Set off, a trap plays its Death 1 (the fall), its sounds of messages 17 and 22 play at once and
## those of 25 as it lands (the roll, the crash). Landed, it shows its broken look (BROKEN_LOOK), flies
## apart as a broken thing does and
## its remains sink away after REMAINS_TIME, and every monster within its reach (its size; a log's
## along its roll) takes TRAP_SHARE of its life (an elite ELITE_SHARE): the hero is not hurt.
extends RefCounted

const WORDS := ["chandelier_trap", "braizer_trap", "leoric_chandelier", "logstack_trap", "dropping_log",
		"falling_stones", "fallingrocks", "falling_rocks", "falling_grate", "fallingcenser", "punji_trap",
		"spike_trap"]
const SPRUNG_KINDS := [23, 48, 60]
const BY_ITSELF := 60       # gizmo of the traps that come down when the hero is near
const NEAR := 10.0          # game units beyond its own size
const SWITCH_REACH := 70.0
const MIN_REACH := 11.0
const ROLL := 28.0          # how far a log rolls (ours)
const TRAP_SHARE := 1.0     # of a monster's life: an ordinary one dies (ours)
const ELITE_SHARE := 0.3
const SOUND_MESSAGES := [17, 22, 25]
const LAND_HEIGHT := 1.5    # world units: a bone this near the floor has landed
const LAND_CHECK := 0.05
const OWN_FALL := 0.3       # a Death 1 shorter than this is a pose, not a fall
## The appearance's look of a trap broken on the floor: hash33 "b", the second look, which draws the
## loose pieces (a brazier's shards and coals, a chandelier's arms) its bones carry apart, where "a"
## draws it whole (our reading of the looks' drawn parts).
const BROKEN_LOOK := 98
const GRAVITY := Physics.GRAVITY  # of a fall the game leaves to physics (the one engine's)

var main: Node = null
var traps: Array = []        # [{"piece", "reach", "rolls", "kind", "sprung", "scene", "hash", "placed_at"}]
var switches := {}           # switch piece -> [scene, linked marker hash]
var _kinds := {}             # actor -> [is a trap, gizmo, radius] (read once)


func clear() -> void:
	traps.clear()
	switches.clear()


## A placed actor and its marker `m`: listed when it is a trap (true) or a trap's switch.
func consider(g: Object, piece: Node3D, m: Dictionary) -> bool:
	var name := String(piece.get_meta("actor", "")).get_file().to_lower()
	if _is_switch(name):
		var links: Array = m.get("links", [])
		if not links.is_empty():
			switches[piece] = [m.get("scene", -1), int(links[0][0]), m.get("placed_at")]
		return false
	var spec := _spec(g, String(piece.get_meta("actor", "")))
	if not bool(spec[0]):
		return false
	var s := piece.basis.x.length()
	traps.append({"piece": piece, "reach": maxf(MIN_REACH, float(spec[2]) * s), "kind": int(spec[1]),
			"rolls": name.contains("log"), "sprung": false, "scene": m.get("scene", -1), "hash": int(m.get("hash", 0)),
			"placed_at": m.get("placed_at")})
	return true


static func _is_switch(name: String) -> bool:
	return name.contains("trap") and name.contains("switch")


func _spec(g: Object, actor: String) -> Array:
	if not _kinds.has(actor):
		var name := actor.get_file().to_lower()
		var info: Dictionary = g.call("actor_info", actor) if g != null and g.call("has", actor) else {}
		var gizmo := int(info.get("gizmo_type", -1))
		var named := WORDS.any(func(w: String) -> bool: return name.contains(w))
		var ext: Vector3 = info.get("box_extent", Vector3.ZERO)
		var r := maxf(float(info.get("cylinder_radius", 0.0)), maxf(ext.x, ext.y))
		_kinds[actor] = [named and gizmo in SPRUNG_KINDS, gizmo, r]
	return _kinds[actor]


func is_trap(piece: Node3D) -> bool:
	return _entry(piece) != {}


func _entry(piece: Node3D) -> Dictionary:
	for t: Dictionary in traps:
		if t["piece"] == piece:
			return t
	return {}


## A switch used: whether it is a trap's switch (its trap then set off).
func switch_used(piece: Node3D) -> bool:
	if not _is_switch(String(piece.get_meta("actor", "")).get_file().to_lower()):
		return false
	var link: Array = switches.get(piece, [])
	var best: Dictionary = {}
	var near := SWITCH_REACH if link.is_empty() else INF
	for t: Dictionary in traps:
		if t["sprung"] or not is_instance_valid(t["piece"]):
			continue
		if not link.is_empty() and (t["scene"] != link[0] or int(t["hash"]) != int(link[1]) or t["placed_at"] != link[2]):
			continue  # linked: only the traps its link names
		var d: float = main.call("_flat_distance", (t["piece"] as Node3D).position, piece.position)
		if d < near:
			near = d
			best = t
	if not best.is_empty():
		spring(best["piece"])
	return true


## Each frame of play: the traps that come down by themselves, when the hero is near.
func tick() -> void:
	var hero: Node3D = main.get("walker")
	if hero == null or not is_instance_valid(hero):
		return
	for t: Dictionary in traps:
		if t["sprung"] or int(t["kind"]) != BY_ITSELF or not is_instance_valid(t["piece"]):
			continue
		var p: Node3D = t["piece"]
		if absf(p.position.z - hero.position.z) < 25.0 and \
				float(main.call("_flat_distance", p.position, hero.position)) < float(t["reach"]) + NEAR:
			spring(p)


## Sets a trap off: its fall, its sounds, the monsters in its reach hurt. Once.
func spring(piece: Node3D) -> void:
	var t := _entry(piece)
	if t.is_empty() or t["sprung"] or not is_instance_valid(piece):
		return
	t["sprung"] = true
	piece.set_meta("broken", true)
	piece.set_meta("looted", true)
	main.call("_mark_used", piece, "broken")  # fallen for good: gone when the world is built again
	for b: Dictionary in main.get("blockers"):
		if b["piece"] == piece:
			b["gone"] = true
			main.call("_sync_blocker", b)
	var g: Object = main.call("_native_game")
	# its Death 1: a fall of its own (a log's roll, stones coming down), else (a chandelier, a brazier:
	# the game drops them by physics, their Death 1 is the broken pose where it hangs) that pose,
	# then the whole of it falls under gravity until its lowest bone meets the floor
	var start_low := _lowest(piece)
	var length: float = main.call("_act_once", g, piece, main.get("TAG_DEATH"), true, 0.05, false)
	# a hanging one (a chandelier, a brazier) falls at once, its Death 1 played on the way down: its
	# fall takes the same time wherever the hero is (a brazier's 3.3 s Death no longer holds it up)
	var dropped := length < OWN_FALL or start_low >= LAND_HEIGHT
	if dropped:
		length = _drop(piece)
	var info: Dictionary = g.call("actor_info", String(piece.get_meta("actor", "")))
	var sfx: Object = main.get("sfx")
	for e: Dictionary in info.get("events", []):
		var sound := String(e["file"])
		if int(e["message"]) in SOUND_MESSAGES and int(e["attach"]) == 3 and sound.ends_with(".snd") and sfx != null:
			var at := piece.global_position
			if int(e["message"]) == 25:
				t["landing_sounds"] = (t.get("landing_sounds", []) as Array) + [sound]
			else:
				sfx.call("play_at", sound, at)
	# it lands when its lowest bone comes down to the floor (watched every LAND_CHECK); a trap that
	# stands on the floor already (a log stack, a punji trap) strikes halfway through its animation
	t["fall_end"] = Time.get_ticks_msec() + int(length * 1000.0)
	t["landed"] = false
	if dropped or start_low < LAND_HEIGHT:
		main.get_tree().create_timer(length if dropped else length * 0.5).timeout.connect(_strikes.bind(t))
	else:
		_watch_fall(t)
	main.get_tree().create_timer(length + 0.05).timeout.connect(_lands.bind(t))


func _watch_fall(t: Dictionary) -> void:
	if t["landed"] or not is_instance_valid(t["piece"]):
		return
	if _lowest(t["piece"]) < LAND_HEIGHT:
		_strikes(t)
		return
	if Time.get_ticks_msec() >= int(t["fall_end"]):
		return  # its animation ends above the floor: the rest of the fall follows (_lands)
	main.get_tree().create_timer(LAND_CHECK).timeout.connect(_watch_fall.bind(t))


## The lowest of a piece's bones above its own place (world units; INF with no skeleton).
func _lowest(piece: Node3D) -> float:
	var found := piece.find_children("*", "Skeleton3D", true, false)
	if found.is_empty():
		return 0.0
	var sk: Skeleton3D = found[0]
	var lowest := INF
	for b in sk.get_bone_count():
		lowest = minf(lowest, (sk.global_transform * sk.get_bone_global_pose(b).origin).y)
	return lowest - piece.global_position.y


## A hanging thing falls: its skeleton moves down under GRAVITY until its lowest bone is at the
## floor (the piece's own place). Returns the fall's time (0.1 when it stands on the floor already).
func _drop(piece: Node3D) -> float:
	var found := piece.find_children("*", "Skeleton3D", true, false)
	if found.is_empty():
		return 0.1
	var sk: Skeleton3D = found[0]
	var height := _lowest(piece)
	if height < 1.0:
		return 0.1
	var time := sqrt(2.0 * height / GRAVITY)
	var start := sk.global_position
	var fall: Tween = piece.create_tween()  # (bound to the piece: gone with it)
	fall.tween_method(func(t: float) -> void:
		if not is_instance_valid(sk):
			return
		sk.global_position = start - Vector3(0.0, minf(0.5 * GRAVITY * t * t, height), 0.0)
		var low := _lowest(piece)  # its animation may carry it lower meanwhile: never under the floor
		if low < 0.0:
			sk.global_position.y -= low
		, 0.0, time, time)
	return time


## Its fall over: still above the floor (a brazier's animation only tears it loose), it drops the
## rest of the way; on the floor it strikes, flies apart where it lies and its remains sink away.
func _lands(t: Dictionary) -> void:
	if not is_instance_valid(t["piece"]):  # (gone with its world meanwhile)
		return
	var piece: Node3D = t["piece"]
	if not t.get("dropped", false) and _lowest(piece) >= LAND_HEIGHT:
		t["dropped"] = true
		main.get_tree().create_timer(_drop(piece)).timeout.connect(_lands.bind(t))
		return
	_strikes(t)
	var g: Object = main.call("_native_game")
	main.call("_actor_player", piece).pause()  # its animation stops where it lies: the pieces fly from there
	main.call("_set_look", piece, BROKEN_LOOK)  # its pieces in place of the whole (a chandelier's arms)
	main.call("_shatter", g, piece, true)
	var sink: Tween = main.create_tween()
	sink.tween_interval(float(main.get("REMAINS_TIME")))
	sink.tween_property(piece, "position:z", -float(main.get("SINK_DEPTH")), float(main.get("SINK_TIME"))).as_relative()
	sink.tween_callback(preload("res://viewer/alive.gd").then(piece, func(piece: Node3D) -> void:
		piece.visible = false
		piece.process_mode = Node.PROCESS_MODE_DISABLED))


## It strikes the floor (once): its landing sounds, and the monsters under it hurt.
func _strikes(t: Dictionary) -> void:
	if t["landed"] or not is_instance_valid(t["piece"]):
		return
	var piece: Node3D = t["piece"]
	t["landed"] = true
	var sfx: Object = main.get("sfx")
	if sfx != null:
		for sound: String in t.get("landing_sounds", []):
			sfx.call("play_at", sound, piece.global_position)
	var reach: float = t["reach"]
	var along := Vector2(piece.basis.x.x, piece.basis.x.y).normalized()
	var hurt := 0  # how many it reached
	for other: Node3D in (main.get("world_actors") as Array).duplicate():
		if not is_instance_valid(other) or not other.visible or not bool(main.call("_foe", other)):
			continue
		var d := Vector2(other.position.x - piece.position.x, other.position.y - piece.position.y)
		var inside := d.length() <= reach
		if not inside and t["rolls"]:  # a log rolls: a strip along its length's crosswise line, both ways
			var side := Vector2(-along.y, along.x)
			inside = absf(d.dot(along)) <= reach and absf(d.dot(side)) <= ROLL
		if not inside or absf(other.position.z - piece.position.z) > 20.0:
			continue
		var top: float = main.call("_life_top", other)
		var share := ELITE_SHARE if String(main.call("_rank", other)) in ["champion", "rare", "unique", "boss"] else TRAP_SHARE
		main.set("blow_of", {"trap": main.call("_sno_number", 1, String(piece.get_meta("actor", "")))})
		main.call("hurt_foe", other, top * share)
		main.set("blow_of", {})
		if not is_instance_valid(other) or bool(other.get_meta("dead", false)) \
				or float(other.get_meta("life", 1.0)) <= 0.0:  # (a death its power replaces comes later)
			main.streaks.trap_killed()
		hurt += 1
