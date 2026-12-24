## The world's scripts: each marker's Script 1-6 tags name a .scr whose message map says which events
## it answers (d3sno script_event ids) and which Lua function handles them; the function runs in
## lua_vm.gd with Hydra, the game's script calls, as far as we have them (the others are logged once
## and answer nil). Quest ranges show and hide the markers' actors; spawners in a range that holds put
## out their monsters; conversations, kills, events and flags move the quests (quests.gd).
##
## Our choices, not rules from the data: a handler gets (self actor, the other actor, ...) as its
## arguments; actors are numbers (ours); a trigger's reach is its Proximity Detector Radius, else the
## larger of its box radii, else 10; Heart Beat's interval is in ticks of 1/60 s; a spawner's monster
## is the actor named like the spawner without "Spawner_" and "_Immediate"; the hero is actor 1.
extends Node

const Lua := preload("res://viewer/lua_vm.gd")
const AnimTags := preload("res://viewer/anim_tags.gd")
const HydraMore := preload("res://viewer/hydra_more.gd")

const EV_ACTOR_KILLED := 0
const EV_SPAWNED := 4
const EV_ACTIVATED := 7
const EV_TOWN_PORTAL := 18     # Player Town Portal (d3sno cov_enums_core script_event)
const EV_BOSS_RESET := 52      # Boss Encounter Reset (the same)
const EV_CONV_STARTED := 9
const EV_CONV_FINISHED := 10
const EV_HEART_BEAT := 11
const EV_GIZMO := 21
const EV_USER := 27
const EV_STEP_COMPLETED := 29
const EV_RANGE_CHANGED := 32
const EV_QUEST_COMPLETED := 34
const EV_GROUP_KILLED := 37
const EV_ENTERED_WORLD := 38
const EV_IN_RANGE := 40
const EV_TRIGGER_ENTERED := 41
const EV_TRIGGER_EXITED := 42
const EV_HEALTH_RANGE := 5        # Actor Health Entered Range (filter 3: the range of its life's share)
const EV_ENTERED_AREA := 39       # Player Entered Level Area (filter 6: the level area)
const EV_TIMED_ELAPSED := 44      # Timed Event Time Elapsed (filter 23: the timed event)
const FILTER_LEVEL_AREA := 6
const FILTER_TIMED_EVENT := 23
const FILTER_FLOAT_RANGE := [3, 22]
const FILTER_INTERVAL := 16
const FILTER_STRING_HASH := 7
const FILTER_VARIABLE := 21  # a conductor's message: the actor its proxy links by that name (our reading)
const FILTER_CONVERSATION := 11
const SCRIPT_TAGS := [0x80208, 0x85000, 0x85001, 0x85002, 0x85003, 0x85004]
const TAG_CONVERSATION_LIST := 0x80700
const TAG_GENERIC_CONVERSATION := 0x80f00
const TAG_GENERIC_CONVERSATION_LIST := 0x80f01
const TAG_GENERIC_CONDUCTOR := 0x80f04
const TAG_GENERIC_MUSIC := 0x80f05
const TAG_RADIUS := 0x81000
const TAG_BOX_X := 0x80004
const TAG_BOX_Y := 0x80005
const TAG_AI_DISABLED := 0x80209  # AI Disabled (d3sno)
const TAG_START_DISABLED := 0x80801  # Start Disabled (d3sno)
const TAG_PORTAL_DEST := 0x80a02  # a portal's destination world (d3sno)
const TAG_PRIMARY_GROUP := 0x8020e
const TAG_SECONDARY_GROUP := 0x8020f
const TAG_MAX_CONCURRENT := 0x82004
const TAG_MAX_GENERATED := 0x82005
## A spawner's times, in ticks of 1/60 s (d3sno's tag names): the first monster after
## First Spawn Min + a random part of First Spawn Delta, each next one after Next Spawn Min + a random
## part of Next Spawn Delta, while fewer than Max Concurrent of its monsters live, until it has put
## out Max Generated. The monster is Spawn Actor SNO (else the one the spawner's name says).
const TAG_FIRST_SPAWN_MIN := 0x82000
const TAG_FIRST_SPAWN_DELTA := 0x82001
const TAG_NEXT_SPAWN_MIN := 0x82002
const TAG_NEXT_SPAWN_DELTA := 0x82003
const TAG_SPAWN_MONSTER := 0x82013  # Spawn Monster SNO (d3sno), a monster record
const TAG_SPAWN_ACTOR := 0x82010
const ACTOR_TAG_SPAWN_ACTOR := 0x1ff30  # the same on a spawner actor (d3sno)
const PLAYER := 1.0
const TRIGGER_REACH := 10.0
const SPAWN_REACH := 70.0
const WAVE_REACH := 100.0     # an idle spawner this near a group's last kill still keeps the group (ours)     # spawners put out their monsters when the hero is this near (ours)
const PLACE_EVENTS := [EV_TRIGGER_ENTERED, EV_IN_RANGE, EV_TRIGGER_EXITED, EV_HEART_BEAT]

var main: Node = null
var g: Object = null
var quests: RefCounted = null
var vms := {}                 # script path -> {"vm", "messages"}
var actors := {}              # id -> {"marker", "piece", "actor", "hosts": [script paths], "range", "alive", ...}
var next_id := 100.0
var by_group := {}            # group hash -> [ids]
var threads: Array = []       # [{"thread", "vm", "until" (ms), "wait": "conversation"/""}]
var queues := {}              # script actor id -> its queued actions (_queue_calls)
var fading := {}              # actors with a queued fade (delete_at)
const WATCH_SLACK := 15.0     # game units beyond a trigger's reach still looked at every frame
const WATCH_SPEED := 80.0     # game units a second the hero may close in (a run, a dash): the next look
const WATCH_MOST_MS := 1000   # and never later than this (a scene's warp moves the hero at once)
var inside := {}              # "id|script|message" -> true while the hero is inside
var beats := {}               # "id|script|message" -> next beat (ms)
var missing := {}             # Hydra names not done yet, logged once
var spawned_count := {}       # spawner id -> how many it put out (afresh each time the world is
                              # built, as its placed monsters are: a portal's Summoners come back,
                              # and so does what comes out of it)
## The scenes (conductors of three phases or more) that have run to their end: not started again,
## kept in the save (ours: the gate's waves and Leah's inn are fought once).
var conductors_done := {}
var groups_dead := {}         # group hash -> true once its last monster died (this world)
var talks_done := {}          # conversation handle -> true once it finished (this world)
var messages: Array[String] = []  # what the scripts did, for the dev panel
var hydra := Lua.LuaTable.new()
var conversation_lists := {}  # actor id -> conversation list path a script set
var watched: Array = []       # [id, script path, message index, message] for place and time events
var spawners: Array = []      # ids of spawner markers
var trigger_goals: Array = []  # [id, trigger name] the current quest steps wait for the hero to enter
var conductors := {}          # conductor name -> {"id", "vm", "info", "phase", "listen", "stopped"}
const EV_STEP_BECAME_CURRENT := 28  # a conductor's sequence waiting on a quest step (filters: quest, step name)
const FILTER_GROUP := 17
const FILTER_LINK_GROUP := 21  # Actor Killed on an actor whose marker links to the one killed, by the link's
                               # group (the Lyceum portal's Summoners): our reading of the filter's value
const FILTER_ACTOR := 4  # an actor SNO
const QUEUE_FADE_MS := 4000  # the longest a queued fade waits for the walk before it (ours)
const FILTER_QUEST := 15


func setup(the_main: Node, game: Object, the_quests: RefCounted) -> void:
	main = the_main
	g = game
	quests = the_quests
	_spawner_names.clear()
	_build_hydra()
	quests.changed.connect(_on_quests_changed)
	quests.quest_done.connect(_on_quest_done)


## A quest complete: the scripts' and scenes' Quest Completed (filter 15: that quest; none: any).
func _on_quest_done(quest: String) -> void:
	var stem := quest.get_file().get_basename().to_lower()
	var fits := func(msg: Dictionary) -> bool:
		for f: Dictionary in msg["filters"]:
			if int(f["kind"]) == FILTER_QUEST:
				return String(f["text"]).to_lower() == stem
		return true
	for id: float in actors.keys():
		if _active(id):
			_fire(id, EV_QUEST_COMPLETED, [id, PLAYER], fits)
	for cn: String in conductors.keys():
		_fire_conductor(cn, EV_QUEST_COMPLETED, [PLAYER], fits)


## The hero came into another level area (main: the scene it stands in): objective 4, and the
## scripts' Player Entered Level Area (filter 6: that area's handle; none: any).
func entered_area(area: String) -> void:
	quests.area = area  # told again to the quests after a step change
	quests.happened("area", area)
	var handle := int(g.call("sno_handle", 22, area.get_file().get_basename()))
	var fits := func(msg: Dictionary) -> bool:
		for f: Dictionary in msg["filters"]:
			if int(f["kind"]) == FILTER_LEVEL_AREA:
				return _signed(int(f["value"])) == _signed(handle)
		return true
	for id: float in actors.keys():
		if _hosts_scripts(id) and _active(id):
			_fire(id, EV_ENTERED_AREA, [id, PLAYER], fits)
	for cn: String in conductors.keys():
		_fire_conductor(cn, EV_ENTERED_AREA, [PLAYER], fits)


## A user event (27) sent for the hero (EventSend, the town portal's StoneOfRecallUsed): the quests
## waiting for it, the threads in WaitForUserEvent for it, and the scripts whose message's string hash
## names it (filter 7); to the actor `to` only, and the scenes, when one is given.
func user_event(name: String, to := -1.0) -> void:
	_note("event " + name)
	quests.happened("event", name)
	_release("event|" + name.to_lower())
	var hsh := hash33_ci(name)
	for id: float in actors.keys():
		if to >= 0.0 and id != to and not actors[id].has("conductor"):
			continue
		if _active(id):
			_fire(id, EV_USER, [to if to >= 0.0 else id, PLAYER], func(msg: Dictionary) -> bool:
				for f: Dictionary in msg["filters"]:
					if int(f["kind"]) == FILTER_STRING_HASH:
						return String(f["text"]).to_lower() == name.to_lower() or _signed(int(f["value"])) == hsh
				return false)


## The hero began the town portal's cast: Player Town Portal (18) to the scripts and the scenes.
func town_portal_cast() -> void:
	_note("town portal")
	for id: float in actors.keys():
		if _active(id):
			_fire(id, EV_TOWN_PORTAL, [id, PLAYER])
	for cn: String in conductors.keys():
		_fire_conductor(cn, EV_TOWN_PORTAL, [PLAYER], Callable())


## A boss encounter's script (its Reset, Complete or Start: boss_encounters.gd) run at `handler`
## (OnReset, OnComplete, OnStart) with its players as a table: the hero, the one player.
func encounter_script(path: String, handler: String) -> void:
	if path.is_empty() or g == null:
		return
	var v := _vm(path)
	if v.is_empty():
		return
	var label := "%s %s" % [path.get_file().get_basename(), handler]
	_note(label)
	_run(v["vm"], handler, [_table([PLAYER])], label)


## A boss encounter reset (main _boss_reset): Boss Encounter Reset (52) to the scripts and the scenes.
func boss_encounter_reset() -> void:
	_note("boss encounter reset")
	for id: float in actors.keys():
		if _active(id):
			_fire(id, EV_BOSS_RESET, [id, PLAYER])
	for cn: String in conductors.keys():
		_fire_conductor(cn, EV_BOSS_RESET, [PLAYER], Callable())


## Wakes the threads waiting for `reason` (WaitForUserEvent, WaitForActorKilled).
func _release(reason: String) -> void:
	for t: Dictionary in threads:
		if String(t["wait"]) == reason:
			t["until"] = 0


## The hero came into another scene: objective 5.
func entered_scene(scene: String) -> void:
	quests.happened("scene", scene)


## A monster was struck: its share of life went from `before` to `after` (1 full). Actor Health
## Entered Range runs when the share comes into the message's range (filter 3: low, high as floats).
func health_changed(piece: Node3D, before: float, after: float) -> void:
	if not piece.has_meta("script_id"):
		return
	var id := float(piece.get_meta("script_id"))
	_fire(id, EV_HEALTH_RANGE, [id, PLAYER], func(msg: Dictionary) -> bool:
		for f: Dictionary in msg["filters"]:
			if int(f["kind"]) == 3:
				var lo := _float_bits(int(f["value"]))
				var hi := _float_bits(int(f["second"]))
				if hi < lo:
					hi = lo
				return after >= lo and after <= hi and not (before >= lo and before <= hi)
		return false)
	for cn: String in conductors.keys():
		_fire_conductor(cn, EV_HEALTH_RANGE, [id, PLAYER], func(msg: Dictionary) -> bool:
			var want := _actor_filter(msg)
			if want >= 0 and want != int(g.call("sno_handle", 1, String(piece.get_meta("actor", "")).get_file().get_basename())):
				return false
			for f: Dictionary in msg["filters"]:
				if int(f["kind"]) == 3:
					var lo := _float_bits(int(f["value"]))
					var hi := maxf(lo, _float_bits(int(f["second"])))
					return after >= lo and after <= hi and not (before >= lo and before <= hi)
			return false)


static func _float_bits(v: int) -> float:
	var bits := PackedByteArray()
	bits.resize(4)
	bits.encode_u32(0, v & 0xFFFFFFFF)
	return bits.decode_float(0)


## Timed events the scripts started (TimedEventStart): name -> [ends at (ms), its SNO handle].
var timed := {}


## A timed event's length in seconds, from its TimedEvent .tme file (level_areas.gd); 0 when none.
func _timed_length(name: String) -> float:
	var path := "TimedEvent" + char(92) + name + ".tme"
	if name.is_empty() or not g.call("has", path):
		return 0.0
	return maxf(preload("res://viewer/level_areas.gd").timed_seconds(g.call("read", path)), 0.0)


func _timed_tick(now: int) -> void:
	for name: String in timed.keys():
		var t: Array = timed[name]
		if now < int(t[0]):
			continue
		timed.erase(name)
		_note("timed event %s over" % name)
		quests.happened("timed", name)
		var handle := int(t[1])
		var fits := func(msg: Dictionary) -> bool:
			for f: Dictionary in msg["filters"]:
				if int(f["kind"]) == FILTER_TIMED_EVENT:
					return handle == 0 or _signed(int(f["value"])) == _signed(handle)
			return true
		for id: float in actors.keys():
			if _active(id):
				_fire(id, EV_TIMED_ELAPSED, [id, PLAYER], fits)
		for cn: String in conductors.keys():
			_fire_conductor(cn, EV_TIMED_ELAPSED, [PLAYER], fits)


## A conductor's heart beats (event 11, every Interval ticks of 60 a second, filter 16): Cain's after
## his rescue looks whether the undead are near him and cowers (EMOTE_01) or stands (NEUTRAL).
func _conductor_beats(now: int) -> void:
	for cn: String in conductors.keys():
		var c: Dictionary = conductors[cn]
		if c["stopped"]:
			continue
		for list: Array in [c["global"], c["listen"]]:
			for l: Dictionary in list.duplicate():
				var msg: Dictionary = l["msg"]
				if int(msg["event"]) != EV_HEART_BEAT:
					continue
				var every := 1000
				for f: Dictionary in msg["filters"]:
					if int(f["kind"]) == FILTER_INTERVAL and int(f["value"]) > 0:
						every = int(f["value"]) * 1000 / 60
				var key := "%s|%s" % [cn, l["handler"]]
				if not beats.has(key):
					beats[key] = now + every
				elif now >= int(beats[key]):
					beats[key] = now + every
					_fire_conductor(cn, EV_HEART_BEAT, [PLAYER], func(m: Dictionary) -> bool: return m == msg)


func _note(text: String) -> void:
	messages.append(text)
	if messages.size() > 200:
		messages.remove_at(0)


## A new world: its markers with actors ([{"m": marker, "piece": Node3D or null}]).
func world_ready(entries: Array) -> void:
	if main.get("script_view") != null:  # a scene left half way in the last world ends with it
		main.script_view.call("sequence", false)
	actors.clear()
	by_group.clear()
	_range_ids.clear()
	threads.clear()
	queues.clear()
	inside.clear()
	beats.clear()
	spawned_count.clear()
	groups_dead.clear()
	talks_done.clear()
	conversation_lists.clear()
	node_paths.clear()
	next_id = 100.0
	watched.clear()
	fading.clear()
	_of_handle.clear()
	_linkers_of.clear()
	_handled = 0
	spawners.clear()
	trigger_goals.clear()
	conductors.clear()
	for e: Dictionary in entries:
		var m: Dictionary = e["m"]
		var tags: Dictionary = m.get("tags", {})
		var id := next_id
		next_id += 1.0
		var hosts: Array = []
		for t in SCRIPT_TAGS:
			if tags.has(t):
				var name := String(g.call("sno_name", 35, int(tags[t])))
				if not name.is_empty():
					var path := "Script\\" + name + ".scr"
					if _vm(path) != null:
						hosts.append(path)
		var piece: Node3D = e.get("piece")
		if piece != null:
			piece.set_meta("script_id", id)
		actors[id] = {"marker": m, "piece": piece, "actor": String(m.get("actor", "")), "hosts": hosts,
				"range": String(m.get("quest_range", "")), "alive": true, "deleted": false,
				"name": String(m.get("actor", "")).get_file().get_basename()}
		for t in [TAG_PRIMARY_GROUP, TAG_SECONDARY_GROUP]:
			if tags.has(t):
				var gh := int(tags[t])
				if not by_group.has(gh):
					by_group[gh] = []
				by_group[gh].append(id)
		for path: String in hosts:
			var v := _vm(path)
			for mi in (v["messages"] as Array).size():
				if int(v["messages"][mi]["event"]) in PLACE_EVENTS:
					watched.append([id, path, mi, v["messages"][mi]])
		# Start Disabled (marker tag 0x80801, d3sno): it waits unseen for a script's ActorEnable (Cain
		# comes out of the door, then the Cain of the bridge after it); not a portal's (its use, ours)
		if int(tags.get(TAG_START_DISABLED, 0)) != 0 and not tags.has(TAG_PORTAL_DEST):
			actors[id]["hidden"] = true
		if _is_spawner(String(actors[id]["name"])):
			spawners.append(id)
			# AI Disabled on a spawner: it waits for a script's ActorEnableAI (the gate's waves 2 and 3)
			actors[id]["dormant"] = int(tags.get(TAG_AI_DISABLED, 0)) != 0
		elif piece != null and int(tags.get(TAG_AI_DISABLED, 0)) != 0:
			piece.set_meta("ai_off", true)  # stands as placed (eating, sleeping) until a script wakes it
	_group_ranges(by_group)
	apply_ranges(false)
	for id: float in actors:
		if _active(id):
			_fire(id, EV_ACTIVATED, [id])
	for id: float in actors:
		if _active(id):
			_fire(id, EV_ENTERED_WORLD, [id, PLAYER])
	_appear()
	_find_trigger_goals()


## A spawner with no quest range of its own takes the range of a spawner of its primary group (the
## crawlers at Tristram's gate share GizmoGroup2 with the GateAttack1 spawners): our reading, as
## the data names no range for them, and without it they would come before the attack begins.
func _group_ranges(by_group: Dictionary) -> void:
	for id: float in spawners:
		var a: Dictionary = actors[id]
		var gh := int(a["marker"].get("tags", {}).get(TAG_PRIMARY_GROUP, 0))
		if not String(a["range"]).is_empty() or not by_group.has(gh):
			continue
		for mate: float in by_group[gh]:
			if spawners.has(mate) and not String(actors[mate]["range"]).is_empty():
				a["range"] = actors[mate]["range"]
				break


## Whether the spawner `id` waits for an earlier wave: its group is the one a current step's Kill
## Group objective names (the last wave, GizmoGroup2 at the gate) and another group's spawners of
## the same quest range still have monsters alive or to put out. Our reading of the waves.
func _earlier_wave_left(id: float) -> bool:
	var a: Dictionary = actors[id]
	var gh := int(a["marker"].get("tags", {}).get(TAG_PRIMARY_GROUP, 0))
	if gh == 0 or String(a["range"]).is_empty() or not _goal_groups().has(gh):
		return false
	var hero_at := _position(PLAYER)
	for sid: float in spawners:
		var other: Dictionary = actors[sid]
		if sid == id or other["range"] != a["range"] or not _active(sid):
			continue
		if int(other["marker"].get("tags", {}).get(TAG_PRIMARY_GROUP, 0)) == gh:
			continue
		for put: float in other.get("put_out", []):
			if actors[put]["alive"]:
				return true
		if int(spawned_count.get(sid, 0)) < _most(sid) and _position(sid).distance_to(hero_at) <= SPAWN_REACH 				and not other.get("dormant", false) and other["alive"]:
			return true  # (a dormant one waits for a script: a later wave, Cain's third)
	return false


## The group hashes the quests' current steps want killed (objective 11, Kill Group).
func _goal_groups() -> Array:
	var out := []
	for q: String in quests.open():
		for st: Dictionary in quests.open_sets(q):
			for o: Dictionary in st["objectives"]:
				if int(o["kind"]) == 11:
					out.append(hash33_ci(String(o["text_1"])))
					out.append(hash33(String(o["text_1"])))
	return out


const ESCORT_REACH := 30.0  # game units: an Enter Trigger's escort is this near the one entering


## The triggers the quests' current steps wait for (objective 7, Enter Trigger, d3sno's name: the
## trigger's marker name, which we match by its hash): [id, name, escort]. An escort (the objective's
## second target, an actor) must stand within ESCORT_REACH of the hero as it enters. Not done: the
## name an adventure's markers take ("<adventure>:<name>").
func _find_trigger_goals() -> void:
	trigger_goals.clear()
	var by_hash := {}  # the world's markers by their name's hash
	for id: float in actors:
		var h := int(actors[id]["marker"].get("hash", 0))
		if not by_hash.has(h):
			by_hash[h] = []
		by_hash[h].append(id)
	for q: String in quests.open():  # a waiting quest's unassigned set too (a side quest's start)
		for st: Dictionary in quests.open_sets(q):
			if int(st["next_step"]) < 0:
				continue
			for o: Dictionary in st["objectives"]:
				if int(o["kind"]) != 7:
					continue
				var text := String(o["text_1"])
				var escort := String((o["targets"] as Array)[1]) if (o["targets"] as Array).size() > 1 else ""
				var hashes := [hash33_ci(text), hash33(text)]
				for h: int in (hashes if hashes[0] != hashes[1] else [hashes[0]]):
					for id: float in by_hash.get(h, []):
						trigger_goals.append([id, text, escort])


## A placed actor the story brings into the world (one with a quest range, when the range starts to
## hold) is spawned for its own scripts: the Spawned message with itself as the spawned and the
## spawner (how the conductor proxies' GenericConductorStartOnActorSpawned starts their scene). Once
## per showing. Our choice: those with no range are left out, as they hold the adventure mode's and
## the random events' scenes (X1_OpenWorld, bounties), which the story does not play; except, while a
## boss encounter runs in its arena, a conductor proxy whose scene is no such one (Azmodan's fight has
## no range of its own: main boss_encounter_running).
func _appear() -> void:
	var fight: bool = main.call("boss_encounter_running")
	for id: float in actors.keys():
		var a: Dictionary = actors[id]
		var on := _active(id)
		if on and not a.get("appeared", false) and not a.get("spawned", false) and not spawners.has(id) \
				and not a["hosts"].is_empty() and (not String(a["range"]).is_empty() or fight and _fight_proxy(id)):
			a["appeared"] = true
			_fire(id, EV_SPAWNED, [id, id])
		elif not on:
			a["appeared"] = false


## A conductor proxy whose scene is the story's: not the adventure mode's or a random event's.
func _fight_proxy(id: float) -> bool:
	var con: Variant = _marker_sno(id, TAG_GENERIC_CONDUCTOR, 54)
	if con == null or String(con).is_empty():
		return false
	var n := String(con).to_lower()
	return not (n.contains("openworld") or n.begins_with("x1_event") or n.begins_with("px_") or n.contains("bounty"))


## --- Conductors (.con): a scripted scene in phases. ConductorStart loads its chunk in a Lua state of
## its own. Phase 0 (its hash the same in every conductor) holds the listeners kept the whole run:
## Phase_0_Init runs and its sequences wait for their messages; then phase 1 is entered (a conductor
## of one phase runs that one). Entering a phase runs Phase_<p>_Init, starts each sequence whose
## message is event -1 (Phase_<p>_Sequence_<s>_Start), and lets the others wait for theirs (a user
## event, a conversation finished, a group killed, a quest step), a repeatable one each time.
## ConductorAdvancePhase moves on, ConductorStop ends it. Our reading of the data: in Leah_Inn only
## phase 1 sends the event phase 0 waits for, and phase 0's handler takes the actor as its 4th
## parameter. ---

## The actors a script's text names (its string constants that are actor files).
func _actors_named_in(proto: Dictionary, out: Array = []) -> Array:
	for k: Variant in proto.get("constants", []):
		if k is String and not String(k).is_empty() and String(k).length() < 80:
			var acr := "Actor" + char(92) + String(k) + ".acr"
			if not out.has(acr) and bool(g.call("has", acr)):
				out.append(acr)
	for p: Dictionary in proto.get("protos", []):
		_actors_named_in(p, out)
	return out


func start_conductor(name: String, at: Vector3, proxy: Variant = null) -> void:
	if conductors.has(name) or conductors_done.has(name):
		return
	var path := "Conductor\\" + name + ".con"
	var info: Dictionary = g.call("conductor_info", path) if g.call("has", path) else {}
	if info.is_empty() or not info.has("chunk"):
		_note("conductor %s: not read" % name)
		return
	var vm := Lua.new()
	var own := Lua.LuaTable.new()  # its Hydra: the shared one, with the calls that act on this conductor
	own.fallback = func(k: Variant) -> Variant: return hydra.get_value(k)
	# a new phase interrupts the sequence that moved to it (the game's sequences of a phase left are
	# Interrupted): its thread ends there, so a second advance further on in it is not made (Cain's
	# rescue moved past its waves at once)
	own.set_value("ConductorAdvancePhase", func(_a: Array) -> Variant:
		_enter_phase(name, int(conductors[name]["phase"]) + 1)
		return Lua.Suspend.new(PHASE_LEFT, 0.0))
	own.set_value("ConductorSkipToPhase", func(a: Array) -> Variant:
		var p: Variant = Lua._arg(a, 0)
		if p is float:
			_enter_phase(name, int(p))
		return Lua.Suspend.new(PHASE_LEFT, 0.0))
	own.set_value("ConductorStop", func(_a: Array) -> Array:
		_stop_conductor(name)
		return [])
	vm.globals.set_value("Hydra", own)
	_load_library(vm)  # the game's script library (EscortWarp, ShuffleTable, AllDead...), as for scripts
	for acr: String in _actors_named_in(info["chunk"]):  # those it may put out, built before it does
		if not actors.values().any(func(a: Dictionary) -> bool: return String(a["marker"].get("actor", "")) == acr):
			main.warm_actor(acr)
	var th := vm.start(vm.load_chunk(info["chunk"]), [], path)
	vm.resume(th)
	if th.failed != "":
		_note("%s: %s" % [path.get_file(), th.failed])
	var id := next_id
	next_id += 1.0
	actors[id] = {"marker": {"position": at, "tags": {}}, "piece": null, "actor": "", "hosts": [], "range": "",
			"alive": true, "deleted": false, "name": "conductor " + name, "conductor": name}
	if not (proxy is float):  # the marker whose Generic Script Conductor tag names it
		for other: float in actors:
			var tags: Dictionary = actors[other]["marker"].get("tags", {})
			if tags.has(TAG_GENERIC_CONDUCTOR) and String(g.call("sno_name", 54, int(tags[TAG_GENERIC_CONDUCTOR]))) == name:
				proxy = other
				break
	conductors[name] = {"id": id, "vm": vm, "info": info, "phase": -1, "listen": [], "global": [], "stopped": false,
			"proxy": proxy if proxy is float else float(id)}
	_note("conductor %s: %d phases" % [name, (info["phases"] as Array).size()])
	if (info["phases"] as Array).size() > 1:
		_enter_phase(name, 0, false)
		conductors[name]["global"] = conductors[name]["listen"]
		_enter_phase(name, 1)
	else:
		_enter_phase(name, 0)


func _enter_phase(name: String, phase: int, moves_on := true) -> void:
	var c: Dictionary = conductors[name]
	var phases: Array = c["info"]["phases"]
	c["listen"] = []
	if c["stopped"] or phase >= phases.size():
		_stop_conductor(name)
		return
	c["phase"] = phase
	_note("conductor %s: phase %d" % [name, phase])
	var vm: Lua = c["vm"]
	var own := [float(c["proxy"]), float(phase), 0.0]
	_run(vm, "Phase_%d_Init" % phase, own, "conductor " + name)
	var seqs: Array = phases[phase]["sequences"]
	c["waiting"] = {}  # the once-only sequences not run yet: when none is left, the next phase
	c["moves_on"] = moves_on
	for s in seqs.size():
		if not bool(seqs[s]["repeatable"]):
			c["waiting"][s] = true
	for s in seqs.size():
		var handler := "Phase_%d_Sequence_%d_Start" % [phase, s]
		for msg: Dictionary in seqs[s]["messages"]:
			if int(msg["event"]) == -1:
				c["waiting"].erase(s)
				_run(vm, handler, own, "conductor %s seq %d" % [name, s])
			else:
				c["listen"].append({"msg": msg, "handler": handler, "repeat": bool(seqs[s]["repeatable"]), "seq": s})
	_phase_done(name, phase)
	_catch_up.call_deferred(name)


## A scene that waits for a group to die, or a conversation to end, that already happened in this
## world before it listened (it started late, or after a load): it hears it now (ours: the game's
## scenes start before their waves and talks).
func _catch_up(name: String) -> void:
	var c: Dictionary = conductors.get(name, {})
	if c.is_empty() or c["stopped"]:
		return
	for l: Dictionary in (c["listen"] as Array).duplicate():
		var msg: Dictionary = l["msg"]
		var ev := int(msg["event"])
		if ev != EV_GROUP_KILLED and ev != EV_CONV_FINISHED:
			continue
		for f: Dictionary in msg["filters"]:
			var past := (ev == EV_GROUP_KILLED and int(f["kind"]) == FILTER_GROUP and groups_dead.has(_signed(int(f["value"])))) \
					or (ev == EV_CONV_FINISHED and int(f["kind"]) == FILTER_CONVERSATION and talks_done.has(int(f["value"])))
			if past:
				_fire_conductor(name, ev, [float(c["id"]), PLAYER], func(m: Dictionary) -> bool: return m == msg)
				return  # the lists changed: a next phase catches up on its own


## A phase whose once-only sequences have all run moves on to the next (no conductor read calls
## ConductorAdvancePhase in AdriasCellar; ours: unless a handler already moved it, and not phase 0
## of a conductor of several, whose listeners stay).
func _phase_done(name: String, phase: int) -> void:
	var c: Dictionary = conductors[name]
	var seqs: Array = c["info"]["phases"][phase]["sequences"]
	var once := seqs.filter(func(q: Dictionary) -> bool: return not bool(q["repeatable"])).size()
	if c["stopped"] or int(c["phase"]) != phase or not c["moves_on"] or once == 0 or not (c["waiting"] as Dictionary).is_empty():
		return
	_enter_phase(name, phase + 1)


func _stop_conductor(name: String) -> void:
	var c: Dictionary = conductors[name]
	if not c["stopped"] and (c["info"]["phases"] as Array).size() >= 3:
		conductors_done[name] = true
	if not c["stopped"]:
		c["stopped"] = true
		c["listen"] = []
		c["global"] = []
		_note("conductor %s: stopped" % name)


## A conductor's sequence waiting for the hero to enter a trigger named in its message (event 41,
## the name as a string-hash filter): the marker of that name, by its hash, and its reach. With an
## actor filter (4) it waits for that kind of actor instead (Cain reaching CainTrigger after his jump,
## a skeleton reaching the bridge's SkeletonKillNode).
func _conductor_triggers(hero: Node3D) -> void:
	for name: String in conductors.keys():
		var c: Dictionary = conductors[name]
		if c["stopped"]:
			continue
		for list: Array in [c["global"], c["listen"]]:
			for l: Dictionary in list:
				var msg: Dictionary = l["msg"]
				if int(msg["event"]) == EV_IN_RANGE:
					if _group_in_range(msg, hero):
						_fire_conductor(name, EV_IN_RANGE, [float(c["id"]), PLAYER], func(m: Dictionary) -> bool: return m == msg)
						return
					continue
				if int(msg["event"]) != EV_TRIGGER_ENTERED:
					continue
				if l.get("trigger") == null:
					l["trigger"] = null
					for f: Dictionary in msg["filters"]:
						if int(f["kind"]) == FILTER_STRING_HASH:
							l["trigger"] = _named(String(f["text"]))
						elif int(f["kind"]) == FILTER_VARIABLE:  # the scene's own link of that name (Azmodan's)
							var v: Variant = (c["vm"] as Object).get("globals").get_value(String(f["text"]))
							var linked := _linked(c["proxy"], String(f["text"])) if not (v is float) else []
							l["trigger"] = v if v is float else linked[0] if not linked.is_empty() else _named(String(f["text"]))
				var tid: Variant = l["trigger"]
				if not (tid is float) or not actors.has(tid):
					continue
				var at := _position(tid)
				var reach := _reach(actors[tid], {"filters": []})
				var who: Variant = null
				if not l.has("entrant"):  # an actor filter (4): that kind of actor enters, not the hero
					l["entrant"] = ""
					for f: Dictionary in msg["filters"]:
						if int(f["kind"]) == FILTER_ACTOR:
							l["entrant"] = String(g.call("sno_name", 1, int(f["value"]))).to_lower()
				if String(l["entrant"]).is_empty():
					if _inside(hero, at, reach):
						who = PLAYER
				else:
					for p: Node3D in main.world_actors:  # (every frame: where it stands first, its name last)
						if is_instance_valid(p) and _inside(p, at, reach) and p.visible and not p.get_meta("dead", false) \
								and String(p.get_meta("actor", "")).get_file().get_basename().to_lower() == l["entrant"]:
							who = float(p.get_meta("script_id")) if p.has_meta("script_id") else PLAYER
							break
				if who != null:
					_fire_conductor(name, EV_TRIGGER_ENTERED, [tid, who], func(m: Dictionary) -> bool: return m == msg)
					return  # the lists changed: the rest on the next frame


static func _inside(p: Node3D, at: Vector3, reach: float) -> bool:
	return Vector2(p.position.x - at.x, p.position.y - at.y).length() <= reach and absf(p.position.z - at.z) < 25.0


## Event 40 of a scene: the hero within the radius (filter 22, a float; else 40) of a live actor of
## the group (filter 17) or of the name (filter 7).
var _snos := {}  # actor path -> its SNO handle


func _sno_of(actor: String) -> int:
	if actor.is_empty():
		return -2
	if not _snos.has(actor):
		_snos[actor] = int(g.call("sno_handle", 1, actor.get_file().get_basename()))
	return _snos[actor]


func _group_in_range(msg: Dictionary, hero: Node3D) -> bool:
	var gh := 0
	var named := ""
	var reach := 40.0
	var want := -1
	for f: Dictionary in msg["filters"]:
		match int(f["kind"]):
			FILTER_GROUP: gh = _signed(int(f["value"]))
			FILTER_STRING_HASH: named = String(f["text"]).to_lower()
			FILTER_ACTOR: want = int(f["value"])  # an actor of a kind (Maghda's fight: the hero near her)
			22:
				var bytes := PackedByteArray([0, 0, 0, 0])
				bytes.encode_u32(0, int(f["value"]))
				reach = bytes.decode_float(0)
	if gh == 0 and named.is_empty() and want < 0:
		return false
	var hashes := [hash33_ci(named), hash33(named)] if not named.is_empty() else []
	var ids: Array = by_group.get(gh, []) if gh != 0 else _range_candidates(named, hashes, want)
	for id: float in ids:  # looked at every frame: the cheap tests first
		var a: Dictionary = actors.get(id, {})
		if a.is_empty() or not a["alive"] or a["deleted"]:
			continue
		var at := _position(id)
		if Vector2(hero.position.x - at.x, hero.position.y - at.y).length() > reach or spawners.has(id):
			continue
		if want >= 0 and (_sno_of(String(a["actor"])) != want or not _active(id)):
			continue  # not that kind, or another mode's copy
		if not named.is_empty() and String(a["name"]).to_lower() != named \
				and not hashes.has(int(a["marker"].get("hash", 0))):
			continue
		return true
	return false


## The actors a range message without a group can mean (of its name or its kind), worked out again only
## when the world's actors change: a listening scene looked at all of them every frame, and they grow
## with every spawn (ours).
var _range_ids := {}  # "name|kind" -> [actors.size(), ids]


func _range_candidates(named: String, hashes: Array, want: int) -> Array:
	var key := "%s|%d" % [named, want]
	var known: Array = _range_ids.get(key, [])
	if not known.is_empty() and int(known[0]) == actors.size():
		return known[1]
	var out := []
	for id: float in actors:
		var a: Dictionary = actors[id]
		if want >= 0 and _sno_of(String(a["actor"])) != want:
			continue
		if not named.is_empty() and String(a["name"]).to_lower() != named \
				and not hashes.has(int(a["marker"].get("hash", 0))):
			continue
		out.append(id)
	_range_ids[key] = [actors.size(), out]
	return out


func _fire_conductor(name: String, event: int, args: Array, check: Callable) -> void:
	var c: Dictionary = conductors.get(name, {})
	if c.is_empty() or c["stopped"]:
		return
	for list: Array in [c["global"], c["listen"]]:
		for l: Dictionary in list.duplicate():
			var msg: Dictionary = l["msg"]
			if int(msg["event"]) != event or (check.is_valid() and not check.call(msg)):
				continue
			var in_phase: bool = is_same(list, c["listen"])
			var phase := int(c["phase"])
			if not l["repeat"]:
				list.erase(l)
				if in_phase:
					for other: Dictionary in list.duplicate():  # the sequence's other messages
						if other.get("seq", -1) == l.get("seq", -2):
							list.erase(other)
					(c["waiting"] as Dictionary).erase(l.get("seq", -1))
			_note("conductor %s: %s" % [name, l["handler"]])
			# a sequence's handler takes three of the conductor's own first, then the message's: Leah_Inn
			# reads its proxy (the marker that started it, whose links name the villagers) 1st and the
			# actor 4th; the 2nd and 3rd (ours: phase, 0) are unread there
			_run(c["vm"], String(l["handler"]), [float(c["proxy"]), float(c["phase"]), 0.0] + args, "conductor " + name)
			if in_phase and not l["repeat"]:
				_phase_done(name, phase)
				return


func _vm(path: String) -> Dictionary:
	if not vms.has(path):
		var info: Dictionary = g.call("script_info", path) if g.call("has", path) else {}
		if info.is_empty() or not info.has("chunk"):
			vms[path] = null
			return {}
		var vm := Lua.new()
		vm.globals.set_value("Hydra", hydra)
		for k: String in HydraMore.CRAFTER_TYPES:  # the crafter types, should a script read them bare
			vm.globals.set_value(k, float(HydraMore.CRAFTER_TYPES[k]))
		_load_library(vm)
		var th := vm.start(vm.load_chunk(info["chunk"]), [], path)
		vm.resume(th)
		if th.failed != "":
			_note("%s: %s" % [path.get_file(), th.failed])
		vms[path] = {"vm": vm, "messages": info["messages"]}
	var v: Variant = vms[path]
	return v if v != null else {}


## The game's own script library (Script\\HydraInit.scr: EscortWarp, AllDead, CallOnTable, ...), run in
## every script's machine before the script: its globals are what the scripts call besides Hydra.
const LIBRARY := "Script\\HydraInit.scr"
var library_chunk: Variant = null  # its chunk once read, false when there is none


func _load_library(vm: Lua) -> void:
	if library_chunk == null:
		var info: Dictionary = g.call("script_info", LIBRARY) if g.call("has", LIBRARY) else {}
		library_chunk = info.get("chunk", false)
	if library_chunk is Dictionary:
		var th := vm.start(vm.load_chunk(library_chunk), [], LIBRARY)
		vm.resume(th)
		if th.failed != "":
			_note("%s: %s" % [LIBRARY.get_file(), th.failed])


## Whether the actor `id` holds back until a talk is had (quests.waits_for_talk): by its own quest
## range, or the range of the spawner that put it out.
func held_for_talk(id: float) -> bool:
	var a: Dictionary = actors.get(id, {})
	if a.is_empty():
		return false
	var r := String(a["range"])
	if r.is_empty():
		r = String((a["marker"] as Dictionary).get("quest_range", ""))
	return quests.waits_for_talk(r)


func _active(id: float) -> bool:
	var a: Dictionary = actors.get(id, {})
	return not a.is_empty() and not a["deleted"] and quests.range_active(a["range"]) \
			and bool(main.call("actor_unlocked", String(a["actor"])))  # an artisan or follower: once unlocked


## Whether an actor has a script an event could reach (_fire): most of a world's thousands have none.
func _hosts_scripts(id: float) -> bool:
	var a: Dictionary = actors.get(id, {})
	return not a.is_empty() and (a.has("conductor") or not (a["hosts"] as Array).is_empty())


## Shows the actors whose quest range holds and hides the others.
## Shows the actors the story and the scripts hold, hides the rest: faded in and out while the hero
## plays (main.fade_shown), at once as a world is built (`fade` false).
func apply_ranges(fade := true) -> void:
	for id: float in actors:
		var a: Dictionary = actors[id]
		var piece: Node3D = a["piece"]
		if piece != null and is_instance_valid(piece) and not piece.get_meta("broken", false) \
				and not piece.get_meta("unseen", false):  # (an invisible wall a script put out stays so)
			# (a thing broken is left to its fall and sinking: a range still holding it does not show it whole)
			var on: bool = (_active(id) or a.get("enabled", false)) and not a.get("hidden", false) \
					and not piece.get_meta("sunk", false)
			if fade and piece.is_inside_tree():
				main.fade_shown(piece, on)
			elif piece.visible != on:
				piece.visible = on


func _on_quests_changed() -> void:
	apply_ranges()
	_appear()
	_find_trigger_goals()
	for name: String in conductors.keys():
		_fire_conductor(name, EV_STEP_BECAME_CURRENT, [], func(msg: Dictionary) -> bool:
			var quest := ""
			var step := ""
			for f: Dictionary in msg["filters"]:
				if int(f["kind"]) == FILTER_QUEST:
					quest = "Quest\\" + String(f["text"]) + ".qst"
				elif int(f["kind"]) == FILTER_STRING_HASH:
					step = String(f["text"])
			return not quest.is_empty() and quests.step_is_current(quest, step))
	# a step completed: a message naming the quest and step waits for that one (the conductors'),
	# one naming none hears each change
	var step_done := func(msg: Dictionary) -> bool:
		var quest := ""
		var step := ""
		for f: Dictionary in msg["filters"]:
			if int(f["kind"]) == FILTER_QUEST:
				quest = "Quest\\" + String(f["text"]) + ".qst"
			elif int(f["kind"]) == FILTER_STRING_HASH:
				step = String(f["text"])
		if quest.is_empty() or step.is_empty():
			return true
		return quests.step_is_done(quest, step)
	for id: float in actors.keys():
		if _hosts_scripts(id) and _active(id):
			_fire(id, EV_RANGE_CHANGED, [id])
			_fire(id, EV_STEP_COMPLETED, [id], step_done)


## Runs the handlers of an actor's scripts that answer an event (and whose filters fit `check`).
func _fire(id: float, event: int, args: Array, check := Callable()) -> void:
	var a: Dictionary = actors.get(id, {})
	if a.is_empty():
		return
	if a.has("conductor"):
		_fire_conductor(String(a["conductor"]), event, args, check)
		return
	for path: String in a["hosts"]:
		var v := _vm(path)
		if v.is_empty():
			continue
		for mi in (v["messages"] as Array).size():
			var msg: Dictionary = v["messages"][mi]
			if int(msg["event"]) != event:
				continue
			if check.is_valid() and not check.call(msg):
				continue
			_run(v["vm"], String(msg["handler"]), args, "%s %s" % [a["name"], path.get_file().get_basename()])


## A script's ActorSetNodePath (the blacksmith to his cellar, PATH_B): the actor walks the path's
## nodes, the markers PathXNode (the nearest next, ours: their order is not read) then PathXEndNode,
## and at each fires Actor Reached Path Node (event 6, filter 7: the node's name hash) for its
## scripts (CellarReached opens the cellar). One set to lead (AISTATESET_GBID_TYPE_ESCORT_LEAD)
## waits while the hero is more than LEAD_WAIT away (ours).
const EV_PATH_NODE := 6
const LEAD_WAIT := 35.0
const NODE_NEAR := 25.0       # a walker stopped this near a node it cannot reach is at it (ours)
const NODE_STUCK_MS := 1500
var node_paths := {}  # actor id -> {"nodes": [marker ids], "at": index, "sent": bool}


func _set_node_path(id: float, path: String) -> void:
	var letter := path.trim_prefix("PATH_").to_upper()
	var middle: Array = []
	var ends: Array = []
	for nid: float in actors:
		var kind := String(actors[nid]["marker"].get("actor", "")).get_file().get_basename()
		if kind.to_upper() == "PATH%sNODE" % letter:
			middle.append(nid)
		elif kind.to_upper() == "PATH%sENDNODE" % letter:
			ends.append(nid)
	var order: Array = []
	var from := _position(id)
	while not middle.is_empty():
		var best: float = middle[0]
		for nid: float in middle:
			if _position(nid).distance_to(from) < _position(best).distance_to(from):
				best = nid
		middle.erase(best)
		order.append(best)
		from = _position(best)
	order.append_array(ends)
	if order.is_empty():
		_note("%s: no nodes of %s" % [actors[id]["name"], path])
		return
	node_paths[id] = {"nodes": order, "at": 0, "sent": false}


func _step_node_paths() -> void:
	for id: float in node_paths.keys():
		var p: Dictionary = node_paths[id]
		var piece: Node3D = _piece(id)
		if piece == null or not is_instance_valid(piece) or actors[id]["deleted"]:
			node_paths.erase(id)
			continue
		var node: float = p["nodes"][int(p["at"])]
		if bool(p["sent"]):
			if piece.has_meta("go_to"):
				# a node in a closed doorway (the cellar's): stopped near it, it is there
				var now := Time.get_ticks_msec()
				if piece.position.distance_to(p.get("was", Vector3.INF)) > 0.3:
					p["was"] = piece.position
					p["still_since"] = now
					continue
				if now - int(p.get("still_since", now)) < NODE_STUCK_MS or _flat(piece.position, _position(node)) > NODE_NEAR:
					continue
				piece.remove_meta("go_to")
			p["sent"] = false  # arrived
			var hash := int(actors[node]["marker"].get("hash", 0)) & 0xffffffff
			_note("%s reached %s" % [actors[id]["name"], actors[node]["name"]])
			p["at"] = int(p["at"]) + 1
			if int(p["at"]) >= (p["nodes"] as Array).size():
				node_paths.erase(id)
			_fire(id, EV_PATH_NODE, [id, node], func(msg: Dictionary) -> bool:
				for f: Dictionary in msg.get("filters", []):
					if int(f["kind"]) == 7 and (int(f["value"]) & 0xffffffff) != hash:
						return false
				return true)
			continue
		if piece.get_meta("lead", false) and main.walker != null \
				and _flat(piece.position, main.walker.position) > LEAD_WAIT:
			continue  # the hero is behind: it waits
		piece.set_meta("go_to", _position(node))
		p["sent"] = true


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.y - b.y).length()


func _run(vm: Lua, handler: String, args: Array, label: String) -> void:
	var fn: Variant = vm.globals.get_value(handler)
	if fn == null:
		return
	var th: Lua.LuaThread = vm.start(fn, args, label)
	entered_handler = handler.begins_with("On_Trigger_On_Actor_Entered")
	vm.resume(th)
	entered_handler = false
	_after(vm, th)


## A callout a trigger plays as the hero walks in (Player_EnteredGame_Callout's greeting in New
## Tristram) is said once a game: the game keeps its triggers for the game, we build the world
## again at each entry (ours). Cleared when a hero is loaded (main.gd).
var said_this_game := {}
var entered_handler := false


const QUEUE_WAIT_MS := 20000  # the longest a script waits for an actor's queued walk (ours)
const PHASE_LEFT := "phase left"


func _after(vm: Lua, th: Lua.LuaThread) -> void:
	if th.failed != "":
		_note("%s: %s" % [th.name, th.failed])
		return
	if th.suspended != null:
		var s: Lua.Suspend = th.suspended
		if s.reason == PHASE_LEFT:
			return  # its phase left: the thread ends
		threads.append({"thread": th, "vm": vm, "until": Time.get_ticks_msec() + int(s.seconds * 1000.0),
				"wait": s.reason})


## The spawners are looked at SPAWN_LOOK_MS apart, not every frame (ours).
const SPAWN_LOOK_MS := 100
var spawn_look_at := 0


func _process(_delta: float) -> void:
	if main == null or g == null:
		return
	var now := Time.get_ticks_msec()
	if not timed.is_empty():
		_timed_tick(now)
	_conductor_beats(now)
	_step_queues()
	_step_node_paths()
	for t: Dictionary in threads.duplicate():
		var waiting_talk: bool = t["wait"] == "conversation" and main.talk != null and String(main.talk.get("current")) != ""
		if String(t["wait"]).begins_with("queue|"):  # an actor's queued walk (Leah to the gate first)
			var qid := String(t["wait"]).get_slice("|", 1).to_float()
			var walker := _piece(qid)
			if ((walker != null and walker.has_meta("go_to")) or queues.has(qid)) and now < int(t["until"]) + QUEUE_WAIT_MS:
				continue
		if now >= int(t["until"]) and not waiting_talk:
			threads.erase(t)
			var vm: Lua = t["vm"]
			vm.resume(t["thread"], [])
			_after(vm, t["thread"])
	var hero: Node3D = main.walker
	if hero == null or not is_instance_valid(hero):
		return
	for w: Array in watched:
		if w.size() >= 11 and now < int(w[10]):
			continue  # far from the hero: not looked at again before the hero could be there
		var id: float = w[0]
		if not _active(id):
			continue
		var a: Dictionary = actors[id]
		var path: String = w[1]
		var msg: Dictionary = w[3]
		if w.size() < 11:  # worked out once (a town watches hundreds): key, label, reach, event, beat, actor filter
			w.append("%d|%s|%d" % [int(id), path, int(w[2])])
			w.append("%s %s" % [a["name"], path.get_file().get_basename()])
			w.append(_reach(a, msg))
			w.append(int(msg["event"]))
			var beat := 1000
			for f: Dictionary in msg["filters"]:
				if int(f["kind"]) == FILTER_INTERVAL and int(f["value"]) > 0:
					beat = int(f["value"]) * 1000 / 60
			w.append(beat)
			w.append(_actor_filter(msg))
			w.append(0)
		var ev: int = w[7]
		var key: String = w[4]
		var label: String = w[5]
		if ev == EV_HEART_BEAT:
			var v := _vm(path)
			var every: int = w[8]
			if now >= int(beats.get(key, 0)):
				beats[key] = now + every
				_run(v["vm"], String(msg["handler"]), [id, 0.0, 0.0], label)
			continue
		var at := _position(id)
		var reach: float = w[6]
		var want: int = w[9]
		if want < 0 and not inside.has(key):  # the hero far off: next look when it could have come (ours)
			var gap := Vector2(hero.position.x - at.x, hero.position.y - at.y).length() - reach
			if gap > WATCH_SLACK:
				w[10] = now + mini(int((gap - WATCH_SLACK) / WATCH_SPEED * 1000.0), WATCH_MOST_MS)
				continue
		var v := _vm(path)
		# who must come in: the hero, or with an actor filter an actor of that SNO (Leah at the
		# cathedral gate: her own arrival runs her part)
		var who: float = PLAYER
		var body: Node3D = hero
		if want >= 0:
			body = null
			for other: float in _actors_of(want):
				var op := _piece(other)
				if op != null and op.is_visible_in_tree() and _active(other):
					who = other
					body = op
					if Vector2(op.position.x - at.x, op.position.y - at.y).length() <= reach:
						break
			if body == null:
				continue
		var d := Vector2(body.position.x - at.x, body.position.y - at.y).length()
		var now_in := d <= reach and absf(body.position.z - at.z) < 25.0
		var was_in := inside.has(key)
		if now_in and not was_in:
			inside[key] = true
			if ev != EV_TRIGGER_EXITED:
				_run(v["vm"], String(msg["handler"]), [id, who, 0.0, 0.0, 0.0], label)
		elif not now_in and was_in:
			inside.erase(key)
			if ev == EV_TRIGGER_EXITED:
				_run(v["vm"], String(msg["handler"]), [id, who], label)
	for id: float in fading.keys():  # queued fades: when the walk is done, or its time is up
		var a: Dictionary = actors.get(id, {})
		if not a.has("delete_at"):
			fading.erase(id)
		elif not a["deleted"]:
			var piece: Node3D = _piece(id)
			if now >= int(a["delete_at"]) or piece == null or not piece.has_meta("go_to"):
				a.erase("delete_at")
				a["hidden"] = true
				a["deleted"] = true
				apply_ranges()
	_conductor_triggers(hero)
	for tg: Array in trigger_goals.duplicate():
		var at := _position(tg[0])
		var reach := _reach(actors[tg[0]], {"filters": []})
		if Vector2(hero.position.x - at.x, hero.position.y - at.y).length() <= reach and absf(hero.position.z - at.z) < 25.0:
			if not String(tg[2]).is_empty() and not _escort_near(String(tg[2]), hero.position):
				continue  # the one escorted is not with the hero: the trigger does not count yet
			_note("entered " + String(tg[1]))
			trigger_goals.erase(tg)
			quests.happened("trigger", String(tg[1]))
	if now >= spawn_look_at:  # (every frame it took ~3 ms in a town; its waits are seconds)
		spawn_look_at = now + SPAWN_LOOK_MS
		_spawn_ready()


## Whether a living actor of `actor` stands within ESCORT_REACH of `at` (an Enter Trigger's escort).
func _escort_near(actor: String, at: Vector3) -> bool:
	for piece: Variant in main.get("world_actors"):
		if is_instance_valid(piece) and String((piece as Node3D).get_meta("actor", "")) == actor \
				and not bool((piece as Node3D).get_meta("dead", false)) \
				and Vector2((piece as Node3D).position.x - at.x, (piece as Node3D).position.y - at.y).length() <= ESCORT_REACH:
			return true
	return false


func _reach(a: Dictionary, msg: Dictionary) -> float:
	for f: Dictionary in msg["filters"]:
		if int(f["kind"]) in FILTER_FLOAT_RANGE:
			var bits := PackedByteArray()
			bits.resize(4)
			bits.encode_u32(0, int(f["value"]))
			var r := bits.decode_float(0)
			if r > 0.0:
				return r
	var tags: Dictionary = a["marker"].get("tags", {})
	if tags.has(TAG_RADIUS) and float(tags[TAG_RADIUS]) > 0.0:
		return float(tags[TAG_RADIUS])
	if tags.has(TAG_BOX_X) or tags.has(TAG_BOX_Y):
		return maxf(float(tags.get(TAG_BOX_X, 0.0)), float(tags.get(TAG_BOX_Y, 0.0)))
	return TRIGGER_REACH


func _position(id: float) -> Vector3:
	if id == PLAYER:
		return main.walker.position if main.walker != null else Vector3.ZERO
	var a: Dictionary = actors.get(id, {})
	if a.is_empty():
		return Vector3.ZERO
	var piece: Node3D = a["piece"]
	if piece != null and is_instance_valid(piece):
		return piece.position
	return a["marker"].get("position", Vector3.ZERO)


# --- what the world tells the scripts ---

## A conversation ended: the quests hear it; the scripts of its NPCs (and of filters naming it) too.
## A conversation began: the scripts of its NPCs (and of filters naming it) hear it.
func conversation_started(conversation: String) -> void:
	_conversation_event(conversation, EV_CONV_STARTED)


func conversation_played(conversation: String) -> void:
	quests.happened("conversation", conversation)
	_conversation_event(conversation, EV_CONV_FINISHED)


func _conversation_event(conversation: String, event: int) -> void:
	var handle := int(g.call("sno_handle", 12, conversation.get_file().get_basename()))
	if event == EV_CONV_FINISHED:
		talks_done[handle] = true
	var info: Dictionary = g.call("conversation_info", conversation)
	var npcs: Array = info.get("npcs", [])
	for id: float in actors.keys():
		var a: Dictionary = actors[id]
		if (a["hosts"].is_empty() and not a.has("conductor")) or not _active(id):
			continue
		var is_npc: bool = not npcs.is_empty() and String(npcs[0]) == a["actor"]
		_fire(id, event, [id, PLAYER], func(msg: Dictionary) -> bool:
			for f: Dictionary in msg["filters"]:
				if int(f["kind"]) == FILTER_CONVERSATION:
					return int(f["value"]) == handle
			return is_npc)


## A monster died: its kill, its group's when the group has none left, and the scripts. An illusion
## (a monster's copy, meta "illusion") counts for no quest, as the game leaves out victims with
## Illusion set. Not done: the game's player-team victims and summoned monsters (Summoned_By_ACDID)
## left out of Kill Monster From Group, untargetable ones out of Kill Any Monster In Level Area.
func killed(piece: Node3D) -> void:
	var actor := String(piece.get_meta("actor", ""))
	var counts := not bool(piece.get_meta("illusion", false))
	if counts:
		quests.happened("monster", actor)
		_group_members_killed(piece)
	if piece.has_meta("script_id"):
		_release("killed|%s" % float(piece.get_meta("script_id")))  # WaitForActorKilled
	var area := String(main.call("area_at", piece.position)) if counts else ""
	if not area.is_empty():  # objectives 17 and 16: in a level area, or one below it (its parent's)
		var elite := _elite_pack_done(piece)
		for la: String in [area, _area_parent(area)]:
			if la.is_empty():
				continue
			quests.happened("monster_in_area", la)
			if elite:
				quests.happened("elite_in_area", la)
	if not conductors.is_empty():  # the scenes counting kills of an actor (filter: its actor SNO)
		var handle := int(g.call("sno_handle", 1, actor.get_file().get_basename()))
		for cn: String in conductors.keys():
			_fire_conductor(cn, EV_ACTOR_KILLED, [float(piece.get_meta("script_id", -1)), PLAYER], func(msg: Dictionary) -> bool:
				for f: Dictionary in msg["filters"]:
					if int(f["kind"]) == FILTER_ACTOR:
						return int(f["value"]) == handle
				return false)
	if not piece.has_meta("script_id"):
		return
	var id := float(piece.get_meta("script_id"))
	var a: Dictionary = actors.get(id, {})
	if a.is_empty():
		return
	a["alive"] = false
	_fire(id, EV_ACTOR_KILLED, [id, PLAYER])
	_fire_linkers(id)
	for gh: int in a.get("groups", []):
		var left := false
		for other: float in by_group.get(gh, []):
			if actors[other]["alive"] and actors[other].get("spawned", false):
				left = true
			elif spawners.has(other) and int(spawned_count.get(other, 0)) < _most(other) \
					and (_active(other) or _position(other).distance_to(piece.position) <= WAVE_REACH):
				left = true  # a spawner of the group still has monsters to put out (an idle one too, near
				# the kill: the gate's waves start a moment after its first crawlers, which may die before)
		if not left:
			var name := String(a.get("group_names", {}).get(gh, ""))
			if not name.is_empty():
				quests.happened("group", name)
			_note("group %d killed" % gh)
			groups_dead[gh] = true
			for other: float in actors.keys():
				_fire(other, EV_GROUP_KILLED, [other, PLAYER], func(msg: Dictionary) -> bool:
					for f: Dictionary in msg["filters"]:
						if int(f["kind"]) == FILTER_GROUP:
							return _signed(int(f["value"])) == gh
					return true)


## Objective 14 (Kill Monster From Group): each group of the dead (its marker's primary and secondary
## group, the groups it was spawned into) by name, once.
func _group_members_killed(piece: Node3D) -> void:
	if not piece.has_meta("script_id") or not actors.has(float(piece.get_meta("script_id"))):
		return
	var a: Dictionary = actors[float(piece.get_meta("script_id"))]
	var hashes: Array = (a.get("groups", []) as Array).duplicate()
	var tags: Dictionary = a["marker"].get("tags", {})
	for t in [TAG_PRIMARY_GROUP, TAG_SECONDARY_GROUP]:
		if tags.has(t) and not hashes.has(int(tags[t])):
			hashes.append(int(tags[t]))
	var told := {}
	for gh: int in hashes:
		var name := String(a.get("group_names", {}).get(gh, ""))
		if name.is_empty():
			name = _group_name(gh)
		if not name.is_empty() and not told.has(name.to_lower()):
			told[name.to_lower()] = true
			quests.happened("group_member", name)


## Objective 16: a rare counts at once, a champion when its pack has no member left alive.
func _elite_pack_done(piece: Node3D) -> bool:
	var rank := String(piece.get_meta("rank", ""))
	if rank == "rare":
		return true
	if rank != "champion":
		return false
	for other: Variant in main.get("world_actors"):
		if is_instance_valid(other) and other != piece and String((other as Node3D).get_meta("rank", "")) == "champion" \
				and (other as Node3D).get_meta("pack", -1) == piece.get_meta("pack", -2) \
				and not bool((other as Node3D).get_meta("dead", false)):
			return false
	return true


## A level area's parent (its file's parent field, level_areas.gd), "" when none.
func _area_parent(area: String) -> String:
	var v: Dictionary = main.call("_level_area", g, area.get_file().get_basename())
	var parent := int(v.get("parent", 0))
	if parent == 0 or parent == -1:
		return ""
	var n := String(g.call("sno_name", 22, parent))
	return "" if n.is_empty() or n == area.get_file().get_basename() else "LevelArea" + char(92) + n + ".lvl"


## Actor Killed on the actors whose markers link to `id` (the cultists' portal, linked to its summoners
## in its group Summoners): the handlers that filter on the link's group, given the linker and the dead.
func _fire_linkers(id: float) -> void:
	var dead := int(actors[id]["marker"].get("hash", 0))
	if dead == 0:
		return
	_index_actors()
	for other: float in (_linkers_of.get(dead, []) as Array).duplicate():
		if other == id or not actors.has(other):
			continue
		for link: Array in actors[other]["marker"].get("links", []):
			if int(link[0]) != dead:
				continue
			var lg := _signed(int(link[1]))
			_fire(other, EV_ACTOR_KILLED, [other, id], func(msg: Dictionary) -> bool:
				for f: Dictionary in msg["filters"]:
					if int(f["kind"]) == FILTER_LINK_GROUP:
						return _signed(int(f["value"])) == lg or _signed(hash33_ci(String(f.get("text", "")))) == lg
				return false)
			break


## The hero used a gizmo (a door, a lever).
func operated(piece: Node3D) -> void:
	var actor := String(piece.get_meta("actor", ""))
	quests.happened("actor", actor)
	if piece.has_meta("script_id"):
		_fire(float(piece.get_meta("script_id")), EV_GIZMO, [float(piece.get_meta("script_id")), PLAYER])
	if not conductors.is_empty() and not actor.is_empty():  # the scenes waiting for this kind of gizmo used
		# (the Skeleton King's crown: SkeletonKingFightActivate's phase 1 raises the King)
		var handle := int(g.call("sno_handle", 1, actor.get_file().get_basename()))
		for cn: String in conductors.keys():
			_fire_conductor(cn, EV_GIZMO, [float(piece.get_meta("script_id", -1)), PLAYER], func(msg: Dictionary) -> bool:
				for f: Dictionary in msg["filters"]:
					if int(f["kind"]) == FILTER_ACTOR:
						return int(f["value"]) == handle
				return false)


## How fast an actor runs in the game: its monster's Running_Rate (modifier 55, d3sno
## monster_attribute_indices; read as game units a tick at RATE_TICKS ticks a second: Cain_Intro 1.3,
## his skeletons 0.55), else its Run animation's root motion, else main.WALK_SPEED.
const RUNNING_RATE := 55
const RATE_TICKS := 25.0  # our reading of the rate's unit (Cain's skeletons die as the rock over the bridge hits it)
var _run_speeds := {}


func _run_speed(piece: Node3D) -> float:
	var actor := String(piece.get_meta("actor", ""))
	if not _run_speeds.has(actor):
		var speed := 0.0
		var mon := "Monster" + char(92) + actor.get_file().get_basename() + ".mon"
		if bool(g.call("has", mon)):
			var mods: Array = (g.call("monster_info", mon) as Dictionary).get("modifiers", [])
			if mods.size() > RUNNING_RATE:
				speed = float(mods[RUNNING_RATE]) * RATE_TICKS
		if speed <= 0.0:
			for an: Dictionary in (g.call("actor_info", actor) as Dictionary).get("animations", []):
				if int(an["tag"]) == main.TAG_RUN and not String(an["name"]).is_empty() \
						and String(an.get("map", "default")) == "default":
					var perms: Array = g.call("animation_info", String(an["name"]))
					if not perms.is_empty():
						speed = (perms[0].get("average_velocity", Vector3.ZERO) as Vector3).length() * 60.0
					break
		_run_speeds[actor] = speed if speed > 0.0 else main.WALK_SPEED
	return _run_speeds[actor]


## The conversation list a script set for an actor, else its marker's (tag Conversation List).
func conversation_list_of(piece: Node3D) -> String:
	if not piece.has_meta("script_id"):
		return ""
	var id := float(piece.get_meta("script_id"))
	if conversation_lists.has(id):
		return conversation_lists[id]
	var tags: Dictionary = actors[id]["marker"].get("tags", {})
	if tags.has(TAG_CONVERSATION_LIST):
		var n := String(g.call("sno_name", 13, int(tags[TAG_CONVERSATION_LIST])))
		return "ConversationList\\" + n + ".cnl" if not n.is_empty() else ""
	return ""


## The conversations an actor offers because a quest waits for them (ours: an objective "had
## conversation" of a quest's current step, or of its unassigned set while it waits, whose primary NPC
## is this actor), not yet heard.
func quest_conversations(actor: String) -> Array:
	return quest_talkers().get(actor, [])


## Every actor a quest waits for (as quest_conversations), at once: actor -> its conversations. Each
## conversation's first NPC read once.
var _first_npc := {}  # conversation -> its primary NPC's actor ("" none)
func quest_talkers() -> Dictionary:
	var out := {}
	for q: String in quests.open():
		var sets: Array = quests.open_sets(q)
		for si in sets.size():
			if int(sets[si]["next_step"]) < 0:
				continue  # a set the game skips
			for o: Dictionary in sets[si]["objectives"]:
				var c := String(o["targets"][0])
				# not had in this step (one heard before must be had again)
				if int(o["kind"]) != 0 or c.is_empty() or quests.objective_met(q, si, o):
					continue
				if not _first_npc.has(c):
					var npcs: Array = (g.call("conversation_info", c) as Dictionary).get("npcs", [])
					_first_npc[c] = String(npcs[0]) if not npcs.is_empty() else ""
				var who := String(_first_npc[c])
				if who.is_empty():
					continue
				if not out.has(who):
					out[who] = []
				if not (out[who] as Array).has(c):
					out[who].append(c)
	return out


## Whether a conversation an NPC has may be offered now (its talk menu, its gossip), by the progress
## and the conversations heard (ours, after the data):
##  - one another conversation unlocks (snoConvUnlocks of those in `locked_by`) waits until one of
##    them is heard;
##  - a quest's conversation (kinds 11 quest standard, 12 quest float, 13 quest event) is heard once;
##  - one a conversation list holds is offered while one of its entries' conditions holds (the list
##    the NPC has now, when it has one, else the entries with a condition of every list naming it);
##    one no list holds is offered only when it is not a menu or quest conversation (an ambient line).
const QUEST_CONVERSATION_KINDS := [11, 12, 13]
const LISTED_ONLY_KINDS := [10, 11, 12, 13]
var _entries_by_conversation := {}  # conversation -> [[list, entry]] over every list, read once


func conversation_allowed(c: Dictionary, piece: Node3D) -> bool:
	_hostile_memo.clear()
	var name := String(c["name"])
	var kind := int(c["kind"])
	var locked_by: Array = c.get("locked_by", [])
	if not locked_by.is_empty() and not locked_by.any(func(x: Variant) -> bool: return quests.heard.has(String(x))):
		return false
	if kind in QUEST_CONVERSATION_KINDS and quests.heard.has(name) \
			and not quest_talkers().values().any(func(cs: Variant) -> bool: return (cs as Array).has(name)):
		return false  # (one a quest step waits for is had again: heard before, it does not count)
	var own_list := conversation_list_of(piece) if piece != null else ""
	var entries: Array = _entries_of(name).filter(func(le: Array) -> bool:
			return own_list.is_empty() or String(le[0]) == own_list)
	if entries.is_empty():
		return kind not in LISTED_ONLY_KINDS
	for le: Array in entries:
		# an entry with no condition counts only in the list the NPC has: in another list it holds
		# wherever that list is given (a follower's, an act's hub)
		if (not own_list.is_empty() or _has_condition(le[1])) and _entry_holds(le[1], piece):
			return true
	return false


static func _has_condition(e: Dictionary) -> bool:
	return int(e["requirement"]) != 0 and ["quest_current", "quest_assigned", "quest_active", "quest_complete",
			"quest_range"].any(func(k: String) -> bool: return not String(e[k]).is_empty())


func _entries_of(conversation: String) -> Array:
	if _entries_by_conversation.is_empty() and g != null:
		for list: String in g.call("list", "ConversationList" + char(92) + "*.cnl"):
			for e: Dictionary in g.call("conversation_list_info", list):
				var c := String(e["conversation"])
				if not _entries_by_conversation.has(c):
					_entries_by_conversation[c] = []
				_entries_by_conversation[c].append([list, e])
		_entries_by_conversation[""] = []  # read
	return _entries_by_conversation.get(conversation, [])


## The conversations of a list whose entries' tests pass now (a script's callout list; `piece` the
## one who speaks, when known).
func list_conversations(list: String, piece: Node3D = null) -> Array:
	var out := []
	_hostile_memo.clear()
	for e: Dictionary in _list_entries(list):
		if (int(e["flags"]) & ENTRY_DIVIDER) != 0 or String(e["conversation"]).is_empty():
			continue
		if _entry_holds(e, piece):
			out.append(String(e["conversation"]))
	return out


# --- an NPC's conversations, its "!" / "?" and what a click does (the game's rules, D3_opis braki 41) ---
## An NPC's conversations come from its conversation lists only: the one it has now (its marker's or a
## script's, conversation_list_of), then its actor's NPC Backstory Conversation List. A list is walked
## in order: a divider entry (flags bit 17) ends the walk when a conversation was already taken, else
## it is skipped; an entry with no conversation is skipped; each other whose test passes adds its own.
## The first conversation is the important one when its kind starts on talk (6, 7, 9, 11, 12, 13) and
## the hero has not heard it (or its flags have bit 21, always important; kind 9 heard or not): a
## click plays it at once; otherwise the talk menu offers those of kinds 2, 6, 7, 10, 11, 12, 13. The
## icon over the NPC is the important one's icon field, else the first one of the menu that does not
## start on talk and is not heard (gossip). Ours: an NPC with no list at all keeps the conversations
## where it is the primary NPC (conversation_allowed) and the "!" of a quest step waiting for one;
## not done: the cooldowns (Banter_Cooldown, Callout_Cooldown), a script's Conversation_Icon_Override,
## the hero's saved event flags (special event: never set), rift town / rift paid (never).
const TAG_BACKSTORY_LIST := 0x10915   # actor: NPC Backstory Conversation List (cov_tags)
const TAG_KNOWN_CLASS := 0x1009e      # actor: Known Only To Class
const TAG_KNOWN_GENDER := 0x1009f     # actor: Known Only To Gender
const TAG_MARKER_KNOWN_CLASS := 0x80815
const TAG_MARKER_KNOWN_GENDER := 0x80816
const ENTRY_DIVIDER := 1 << 17
const AUTO_START_KINDS := [6, 7, 9, 11, 12, 13]
const TALK_MENU_KINDS := [2, 6, 7, 10, 11, 12, 13]
const ALWAYS_IMPORTANT := 1 << 21  # conversation flags
const HOSTILE_REACH := 200.0       # a hostile this near the NPC (entry flags bit 8)
const ACT_STEP := 100              # quest act field: 0, 100 .. 400
var _backstory := {}   # actor -> its backstory list path ("" none)
var _list_cache := {}  # list path -> its entries
var _heads := {}       # conversation -> {kind, flags, icon}
var _locked := {}      # actor -> {conversation: the conversations whose end unlocks it}
var _hostile_memo := {}  # piece -> bool, for one look (npc_talk)
var _actor_tags := {}    # actor -> its tags (actor_info), read once


## An NPC's lists, the one it has now first ([] none).
func npc_lists(piece: Node3D) -> Array:
	var out := []
	var own := conversation_list_of(piece)
	if not own.is_empty():
		out.append(own)
	var actor := String(piece.get_meta("actor", ""))
	if not _backstory.has(actor):
		var tags: Dictionary = (g.call("actor_info", actor) as Dictionary).get("sno_tags", {})
		var handle := int(tags.get(TAG_BACKSTORY_LIST, -1))
		var n := String(g.call("sno_name", 13, handle)) if handle != -1 and handle != 0 else ""
		_backstory[actor] = "ConversationList" + char(92) + n + ".cnl" if not n.is_empty() else ""
	var back := String(_backstory[actor])
	if not back.is_empty() and not out.has(back):
		out.append(back)
	return out


func _list_entries(list: String) -> Array:
	if not _list_cache.has(list):
		_list_cache[list] = g.call("conversation_list_info", list) if g != null else []
	return _list_cache[list]


## A conversation's kind, flags and icon, read once.
func conversation_head(c: String) -> Dictionary:
	if not _heads.has(c):
		var info: Dictionary = g.call("conversation_info", c)
		_heads[c] = {"kind": int(info.get("kind", -1)), "flags": int(info.get("flags", 0)), "icon": int(info.get("icon", 0))}
	return _heads[c]


## What an NPC offers now: {"lists": whether it has any, "conversations": [its lists' walked],
## "kinds": {conversation: kind}, "important": the one a click plays at once ("" none), "icon": over
## it (0 none)}.
func npc_talk(piece: Node3D) -> Dictionary:
	_hostile_memo.clear()
	var out := {"lists": false, "conversations": [], "kinds": {}, "important": "", "icon": 0}
	if g == null or piece == null:
		return out
	var lists := npc_lists(piece)
	if lists.is_empty():
		return out
	out["lists"] = true
	var convs: Array = []
	for list: String in lists:
		var taken := 0
		for e: Dictionary in _list_entries(list):
			if (int(e["flags"]) & ENTRY_DIVIDER) != 0:
				if taken > 0:
					break
				continue
			var c := String(e["conversation"])
			if c.is_empty() or convs.has(c):
				continue
			if _entry_holds(e, piece):
				convs.append(c)
				taken += 1
	out["conversations"] = convs
	for c: String in convs:
		out["kinds"][c] = int(conversation_head(c)["kind"])
	var icon_of := ""
	if not convs.is_empty():
		var head := conversation_head(String(convs[0]))
		if int(head["kind"]) in AUTO_START_KINDS and (int(head["kind"]) == 9 or not quests.heard.has(String(convs[0])) \
				or (int(head["flags"]) & ALWAYS_IMPORTANT) != 0):
			out["important"] = String(convs[0])
			icon_of = String(convs[0])
	if icon_of.is_empty():  # gossip: the first of the menu that does not start on talk, not heard
		for c: String in convs:
			var kind := int(conversation_head(c)["kind"])
			if kind in TALK_MENU_KINDS and kind not in AUTO_START_KINDS and not quests.heard.has(c):
				icon_of = c
				break
	if not icon_of.is_empty():
		var head := conversation_head(icon_of)
		if (int(head["flags"]) & ALWAYS_IMPORTANT) != 0 or not quests.heard.has(icon_of):
			out["icon"] = maxi(int(head["icon"]), 0)
	return out


## A list entry's test (its 332 bytes, D3_opis braki 41): the conversation's file there, the NPC's
## known-only class and gender, the class flags, then its requirement (0 none, 1 all, 2 one) over the
## conditions present, each with its negate bit in the entry's flags.
func _entry_holds(e: Dictionary, piece: Node3D = null) -> bool:
	var c := String(e["conversation"])
	if c.is_empty() or (g != null and not bool(g.call("has", c))):
		return false
	var cls := _hero_class()
	var female := String(main.get("player_choice")).to_lower().contains("female") if main != null else false
	if piece != null:
		var actor := String(piece.get_meta("actor", ""))
		if not _actor_tags.has(actor):
			_actor_tags[actor] = (g.call("actor_info", actor) as Dictionary).get("tags", {})
		var atags: Dictionary = _actor_tags[actor]
		var mtags: Dictionary = {}
		if piece.has_meta("script_id") and actors.has(float(piece.get_meta("script_id"))):
			mtags = actors[float(piece.get_meta("script_id"))]["marker"].get("tags", {})
		var known_class := _signed(int(atags.get(TAG_KNOWN_CLASS, mtags.get(TAG_MARKER_KNOWN_CLASS, -1))))
		var known_gender := _signed(int(atags.get(TAG_KNOWN_GENDER, mtags.get(TAG_MARKER_KNOWN_GENDER, -1))))
		if known_class >= 0 and cls >= 0 and known_class != cls:
			return false
		if known_gender >= 0 and known_gender != (1 if female else 0):
			return false
	if e.has("class_flags") and cls >= 0 and (int(e["class_flags"]) & (1 << cls)) == 0:
		return false
	var req := int(e["requirement"])
	if req == 0:
		return true
	var fl := int(e["flags"])
	var tests: Array = []  # [negate bit, test]
	if int(e.get("crafter", -1)) != -1:
		tests.append([0, func() -> bool: return main != null and bool(main.call("crafter_unlocked", int(e["crafter"])))])
	if int(e.get("special_event", -1)) != -1:
		tests.append([19, func() -> bool: return false])  # the hero's saved event flags: not kept (ours)
	if not String(e["label"]).is_empty():
		tests.append([1, func() -> bool: return quests.flags.has(String(e["label"]))])
	if not String(e["player_flag"]).is_empty():
		tests.append([18, func() -> bool: return quests.flags.has("player:" + String(e["player_flag"]))])
	if int(e.get("item", -1)) != -1 and int(e.get("item", -1)) != 0:
		tests.append([2, func() -> bool: return _quest_item_had(int(e["item"]))])
	if not String(e["quest_current"]).is_empty():
		tests.append([3, func() -> bool: return quests.state.has(String(e["quest_current"])) \
				and int(quests.state[String(e["quest_current"])]) == int(e["quest_current_step"])])
	if not String(e["quest_assigned"]).is_empty():
		tests.append([4, func() -> bool: return _quest_by_act(String(e["quest_assigned"]), false)])
	if not String(e["quest_active"]).is_empty():
		tests.append([16, func() -> bool: return _quest_active(String(e["quest_active"]))])
	if not String(e["quest_complete"]).is_empty():
		tests.append([5, func() -> bool: return _quest_by_act(String(e["quest_complete"]), true)])
	if not String(e["quest_range"]).is_empty():
		tests.append([6, func() -> bool: return quests.range_active(String(e["quest_range"]))])
	if not (e.get("level_areas", []) as Array).is_empty():
		tests.append([13, func() -> bool: return _stands_in(piece, e["level_areas"])])
	if fl & (1 << 8):
		tests.append([7, func() -> bool: return _hostile_near(piece)])
	if fl & (1 << 10):
		tests.append([9, func() -> bool: return _unlocked(c, piece)])
	if fl & (1 << 12):
		tests.append([11, func() -> bool: return quests.heard.has(c)])
	if fl & (1 << 15):
		tests.append([14, func() -> bool: return _speakers_found(c)])
	if fl & (1 << 20):
		tests.append([21, func() -> bool: return main != null and bool(main.get("adventure_mode"))])
	if fl & (1 << 22):
		tests.append([23, func() -> bool: return false])  # a rift's town: never in the campaign
	if fl & (1 << 24):
		tests.append([25, func() -> bool: return false])  # a rift paid for
	for t: Array in tests:
		var holds: bool = bool((t[1] as Callable).call()) != bool((fl >> int(t[0])) & 1)
		if req == 2 and holds:
			return true
		if req != 2 and not holds:
			return false
	return req != 2


## The hero's class index (talk.gd HERO_CLASSES, the class flags' bits), -1 unknown.
func _hero_class() -> int:
	var choice := String(main.get("player_choice")) if main != null else ""
	return int(preload("res://viewer/talk.gd").HERO_CLASSES.get(choice.get_file().get_basename().get_slice("_", 0).to_lower(), -1))


## Quest assigned / complete in an entry: a quest of the current act by its state (assigned: it left
## its waiting state), one of another act by its act coming before the current one.
func _quest_by_act(q: String, complete: bool) -> bool:
	var cur_quest := String(quests.current_quest())
	var cur_act := int(quests.act_of.get(cur_quest, 0))
	var raw := int(quests.info(q).get("act", -1))  # 0, 100 .. 400 (3000 the open world)
	var act := int(quests.act_of[q]) if quests.act_of.has(q) else (-1 if raw < 0 else int(raw / float(ACT_STEP)))
	if act < 0 or act > 4 or act == cur_act:
		if complete:
			return quests.is_complete(q)
		return quests.state.has(q) and int(quests.state[q]) != quests.START
	return act < cur_act


## A quest started, not complete, not failed.
func _quest_active(q: String) -> bool:
	return quests.state.has(q) and int(quests.state[q]) >= 0 and not quests.failed.has(q)


## A quest item (its GBID) found or held: one given or picked up (quests' "item:<name>" flags).
func _quest_item_had(gbid: int) -> bool:
	for f: String in quests.flags:
		if f.begins_with("item:") and int(g.call("gbid", f.trim_prefix("item:"))) == gbid:
			return true
	return false


## The NPC (else the hero) stands in one of the level areas.
func _stands_in(piece: Node3D, areas: Variant) -> bool:
	var here := String(main.call("area_at", piece.position)) if piece != null else ""
	if here.is_empty():
		here = String(main.get("hero_area"))
	for a: Variant in areas:
		if String(a).to_lower() == here.to_lower():
			return true
	return false


## A living, shown hostile within HOSTILE_REACH of the NPC (else the hero).
func _hostile_near(piece: Node3D) -> bool:
	var key: Variant = piece if piece != null else PLAYER
	if _hostile_memo.has(key):
		return _hostile_memo[key]
	var at := piece.position if piece != null else _position(PLAYER)
	var found := false
	for other: Variant in main.get("world_actors"):
		if not is_instance_valid(other) or other == piece:
			continue
		var o := other as Node3D
		if o.visible and o.get_meta("creature", false) and not o.get_meta("dead", false) \
				and Vector2(o.position.x - at.x, o.position.y - at.y).length() <= HOSTILE_REACH and bool(main.call("_foe", o)):
			found = true
			break
	_hostile_memo[key] = found
	return found


## A conversation unlocked for the hero: the end of one that unlocks it (snoConvUnlocks) heard.
func _unlocked(c: String, piece: Node3D) -> bool:
	var actor := String(piece.get_meta("actor", "")) if piece != null else ""
	if not _locked.has(actor):
		var by := {}
		for one: Dictionary in g.call("conversations_with", actor):
			by[String(one["name"])] = one.get("locked_by", [])
		_locked[actor] = by
	for x: Variant in (_locked[actor] as Dictionary).get(c, []):
		if quests.heard.has(String(x)):
			return true
	return false


## Every speaker of a conversation (its primary and alternate NPCs) stands in the world.
func _speakers_found(c: String) -> bool:
	for who: Variant in (g.call("conversation_info", c) as Dictionary).get("npcs", []):
		if String(who).is_empty():
			continue
		var there := false
		for other: Variant in main.get("world_actors"):
			if is_instance_valid(other) and String((other as Node3D).get_meta("actor", "")) == String(who) \
					and not bool((other as Node3D).get_meta("dead", false)):
				there = true
				break
		if not there:
			return false
	return true


# --- spawners ---

## Ours, not the data's: a quest step that wants a group killed whose spawners still sleep (AI
## Disabled, waiting for a scene) while none of its monsters lives near the hero waits STALL_MS, then
## the scene starters near the hero (GenericConductorStartOnActorInRangeOfSelf) fire as if he came
## within their reach. Tristram's gate: its starter stands ~120 from where the fight is, its reach 100.
const STALL_MS := 3000
const STALL_REACH := 250.0
var stalled_since := 0


func _wake_stalled_scene(hero_at: Vector3) -> void:
	var goals: Variant = null  # asked for once a sleeping spawner is near
	var sleeping := false
	for sid: float in spawners:
		var a: Dictionary = actors[sid]
		if not a.get("dormant", false) or _position(sid).distance_to(hero_at) > SPAWN_REACH:
			continue
		if goals == null:
			goals = _goal_groups()
		if (goals as Array).has(int(a["marker"].get("tags", {}).get(TAG_PRIMARY_GROUP, 0))) \
				and int(spawned_count.get(sid, 0)) < _most(sid) and _active(sid):
			sleeping = true
			break
	if sleeping:
		for id: float in actors:
			var o: Dictionary = actors[id]
			if o.get("spawned", false) and o["alive"] and _position(id).distance_to(hero_at) <= SPAWN_REACH:
				sleeping = false
				break
	if not sleeping:
		stalled_since = 0
		return
	if stalled_since == 0:
		stalled_since = Time.get_ticks_msec()
		return
	if Time.get_ticks_msec() - stalled_since < STALL_MS:
		return
	stalled_since = 0
	for id: float in actors.keys():
		var o: Dictionary = actors[id]
		if not _active(id) or not o["marker"].get("tags", {}).has(TAG_GENERIC_CONDUCTOR) \
				or _position(id).distance_to(hero_at) > STALL_REACH:
			continue
		var running := conductors.values().any(func(c: Dictionary) -> bool:
				return not c["stopped"] and is_equal_approx(float(c["proxy"]), id))
		if not running and (o["hosts"] as Array).any(func(h: String) -> bool: return h.contains("InRangeOfSelf")):
			_note("%s: the waves wait; its scene starts (ours)" % o["name"])
			_fire(id, EV_IN_RANGE, [id, PLAYER])


func _spawn_ready() -> void:
	var hero_at := _position(PLAYER)
	_wake_stalled_scene(hero_at)
	for id: float in spawners:
		var a: Dictionary = actors[id]
		if not a["alive"] or a.get("dormant", false) or _position(id).distance_to(hero_at) > SPAWN_REACH or not _active(id):
			continue
		var tags: Dictionary = a["marker"].get("tags", {})
		var most := _most(id)
		if int(spawned_count.get(id, 0)) >= most:
			continue
		if not a.has("spawn_at"):
			a["spawn_at"] = Time.get_ticks_msec() + _ticks(tags, TAG_FIRST_SPAWN_MIN, TAG_FIRST_SPAWN_DELTA)
		if Time.get_ticks_msec() < int(a["spawn_at"]):
			continue
		if _earlier_wave_left(id):
			a["spawn_at"] = Time.get_ticks_msec() + _ticks(tags, TAG_FIRST_SPAWN_MIN, TAG_FIRST_SPAWN_DELTA)
			continue
		var living := 0
		for put: float in a.get("put_out", []):
			if actors[put]["alive"]:
				living += 1
		if living >= maxi(int(tags.get(TAG_MAX_CONCURRENT, 0)), 1):
			continue
		var monster := "Actor\\" + String(a["name"]).trim_prefix("Spawner_").replace("_Immediate", "") + ".acr"
		if tags.has(TAG_SPAWN_ACTOR):
			var n := String(g.call("sno_name", 1, int(tags[TAG_SPAWN_ACTOR])))
			if not n.is_empty():
				monster = "Actor\\" + n + ".acr"
		elif tags.has(TAG_SPAWN_MONSTER):  # a monster record (group 25): its actor
			var mon := "Monster\\%s.mon" % String(g.call("sno_name", 25, int(tags[TAG_SPAWN_MONSTER])))
			if g.call("has", mon):
				var act := String((g.call("monster_info", mon) as Dictionary).get("actor", ""))
				if not act.is_empty():
					monster = act
		else:  # the spawner actor's own Spawn Actor SNO tag (actor tag 0x1ff30, d3sno)
			var own: Dictionary = (g.call("actor_info", "Actor\\" + String(a["name"]) + ".acr") as Dictionary).get("sno_tags", {})
			if own.has(ACTOR_TAG_SPAWN_ACTOR):
				var n := String(g.call("sno_name", 1, int(own[ACTOR_TAG_SPAWN_ACTOR])))
				if not n.is_empty():
					monster = "Actor\\" + n + ".acr"
		if not g.call("has", monster):
			spawned_count[id] = most
			_note("%s: no %s to put out" % [a["name"], monster.get_file()])
			continue
		var at: Vector3 = a["marker"]["position"] + Vector3(randf_range(-2.0, 2.0), randf_range(-2.0, 2.0), 0.0)
		spawned_count[id] = int(spawned_count.get(id, 0)) + 1
		a["spawn_at"] = Time.get_ticks_msec() + maxi(_ticks(tags, TAG_NEXT_SPAWN_MIN, TAG_NEXT_SPAWN_DELTA), 250)
		var groups := []
		for t in [TAG_PRIMARY_GROUP, TAG_SECONDARY_GROUP]:
			if tags.has(t):
				groups.append(int(tags[t]))
		var nid := _spawn_actor(monster, at, a["marker"], groups)
		if nid < 0.0:
			continue
		if not a.has("put_out"):
			a["put_out"] = []
		a["put_out"].append(nid)
		_fire(id, EV_SPAWNED, [nid, id])


## Milliseconds from a spawner's Min and Delta tags (ticks): Min plus a random part of Delta.
## Puts out `monster` at `at` as a script actor in `groups` (hashes); its id, or -1.
## The creature a script puts another out at, as it stands now (null for a marker, the hero, a gizmo).
func _creature_at(id: Variant) -> Node3D:
	var piece := _piece(id) if id is float and actors.has(id) else null
	return piece if piece != null and piece.get_meta("creature", false) else null


func _spawn_actor(monster: String, at: Vector3, marker: Dictionary, groups: Array, like: Node3D = null) -> float:
	var piece: Node3D = main.call("spawn_monster", monster, at)
	if piece == null:
		return -1.0
	if like != null:  # put out in a creature's place (the blacksmith's wife, a villager turned): it
		var size := piece.transform.basis.get_scale().x  # faces as that one faced then
		piece.transform = Transform3D(like.transform.basis.orthonormalized().scaled(Vector3.ONE * size), piece.position)
		piece.set_meta("in_place", true)  # its way in starts above ground (main play_scripted_once)
		piece.visible = false  # and it fades in as the other fades out (deleted by the same scene)
		main.call("fade_shown", piece, true)
	elif marker.has("rotation"):  # it faces as the marker it comes at: its animations' moves are laid out
		# from there (the Skeleton King rises off his throne and walks down its steps); a spawner's
		# monsters, a script's ActorSpawnActor / ActorSpawnMonster at an actor alike
		var size := piece.transform.basis.get_scale().x
		var turn: float = main.call("_basis_of", marker["rotation"]).get_euler().z
		piece.transform = Transform3D(Basis(Vector3(0, 0, 1), turn).scaled(Vector3.ONE * size), piece.position)
	var nid := next_id
	next_id += 1.0
	piece.set_meta("script_id", nid)
	actors[nid] = {"marker": marker, "piece": piece, "actor": monster, "hosts": [], "range": "",
			"alive": true, "deleted": false, "spawned": true, "groups": [], "group_names": {},
			"name": monster.get_file().get_basename()}
	for gh: int in groups:
		_join_group(nid, gh)
	if not conductors.is_empty():  # the scenes waiting for this actor to come (filter: its actor SNO)
		var handle := int(g.call("sno_handle", 1, monster.get_file().get_basename()))
		for cn: String in conductors.keys():
			_fire_conductor(cn, EV_SPAWNED, [nid, PLAYER], func(msg: Dictionary) -> bool:
				for f: Dictionary in msg["filters"]:
					if int(f["kind"]) == FILTER_ACTOR:
						return int(f["value"]) == handle
					if int(f["kind"]) == FILTER_GROUP:  # one of a group (the gate's wave: the guards call)
						return groups.has(_signed(int(f["value"])))
				return false)
	return nid


## A piece the engine put out itself (a hero's pet, main.gd spawn_hero_pet) as a script actor: its id,
## kept on the piece (made once; again after a world's actors were cleared). On the players' team, not
## counted as spawned (the scripts' kill-all-monsters leaves it).
func adopt_piece(piece: Node3D) -> float:
	if piece.has_meta("script_id") and actors.has(float(piece.get_meta("script_id"))):
		return float(piece.get_meta("script_id"))
	var actor := String(piece.get_meta("actor", ""))
	var nid := next_id
	next_id += 1.0
	piece.set_meta("script_id", nid)
	actors[nid] = {"marker": {"position": piece.position}, "piece": piece, "actor": actor, "hosts": [], "range": "",
			"alive": true, "deleted": false, "spawned": false, "groups": [], "group_names": {},
			"name": actor.get_file().get_basename(), "team": "TEAM_PLAYER_0", "enabled": true}
	return nid


func _join_group(id: float, gh: int) -> void:
	var a: Dictionary = actors[id]
	if not a.has("groups"):
		a["groups"] = []
		a["group_names"] = {}
	if not (a["groups"] as Array).has(gh):
		a["groups"].append(gh)
		a["group_names"][gh] = _group_name(gh)
	if not by_group.has(gh):
		by_group[gh] = []
	if not by_group[gh].has(id):
		by_group[gh].append(id)


static func _ticks(tags: Dictionary, min_tag: int, delta_tag: int) -> int:
	var ticks := int(tags.get(min_tag, 0)) + randi_range(0, maxi(int(tags.get(delta_tag, 0)), 0))
	return ticks * 1000 / 60


func _most(id: float) -> int:
	var tags: Dictionary = actors[id]["marker"].get("tags", {})
	return maxi(int(tags.get(TAG_MAX_GENERATED, tags.get(TAG_MAX_CONCURRENT, 1))), 1)


## A group's name from its hash: the quests' Kill Group objectives name them.
func _group_name(gh: int) -> String:
	for q: String in quests.state:
		for st: Dictionary in quests.info(q).get("steps", []):
			for s: Dictionary in st["sets"]:
				for o: Dictionary in s["objectives"]:
					var t := String(o["text_1"])
					if not t.is_empty() and hash33_ci(t) == gh:
						return t
	return ""


## As hash33_ci without folding the case.
static func hash33(text: String) -> int:
	var v := 0
	for b in text.to_ascii_buffer():
		var signed: int = b - 256 if b >= 0x80 else b
		v = (v * 33 + signed) & 0xFFFFFFFF
	return v - 0x100000000 if v >= 0x80000000 else v


## d3sno sno.hash33_ci, as a signed 32-bit number like the tags hold.
static func hash33_ci(text: String) -> int:
	var v := 0
	for b in text.to_ascii_buffer():
		if b >= 0x41 and b <= 0x5A:
			b += 32
		var signed: int = b - 256 if b >= 0x80 else b
		v = (v * 33 + signed) & 0xFFFFFFFF
	return v - 0x100000000 if v >= 0x80000000 else v


# --- Hydra: the game's script calls ---

func _build_hydra() -> void:
	var h := hydra
	h.fallback = func(k: Variant) -> Variant:
		var name := String(k)
		if name == name.to_upper() and name.contains("_"):  # a constant (AIBEHAVIOR_TYPE_..., TAG_...): its name
			return name
		return func(_a: Array) -> Array:
			if not missing.has(name):
				missing[name] = true
				_note("Hydra.%s: not done yet" % name)
			return [null]
	# the game
	h.set_value("GameIsConsole", func(_a: Array) -> Array: return [true])
	h.set_value("GameIsOpenWorld", func(_a: Array) -> Array: return [bool(main.get("adventure_mode"))])  # Adventure Mode
	h.set_value("GameIsSeasonal", func(_a: Array) -> Array: return [false])
	h.set_value("PlayerGetNumInGame", func(_a: Array) -> Array: return [1.0])
	h.set_value("TraceScreen", func(a: Array) -> Array:
		_note("trace: " + Lua.to_text(Lua._arg(a, 0)))
		return [])
	h.set_value("GetRandomFloat", func(a: Array) -> Array:
		return [randf_range(float(Lua._arg(a, 0) if Lua._arg(a, 0) != null else 0.0), float(Lua._arg(a, 1) if Lua._arg(a, 1) != null else 1.0))])
	h.set_value("TimeGetGameTime", func(_a: Array) -> Array: return [Time.get_ticks_msec() * 60.0 / 1000.0])
	h.set_value("Wait", func(a: Array) -> Variant:
		return Lua.Suspend.new("", float(Lua._arg(a, 0) if Lua._arg(a, 0) != null else 0.0)))
	h.set_value("WaitForQEmpty", func(a: Array) -> Variant:  # (actor): until its queued walk is done
		var id: Variant = Lua._arg(a, 0)
		return Lua.Suspend.new("queue|%s" % id if id is float else "", 0.5))
	h.set_value("WaitForConversationFinished", func(_a: Array) -> Variant: return Lua.Suspend.new("conversation", 0.1))
	# quests, flags, events
	h.set_value("QuestRangeValid", func(a: Array) -> Array:
		return [quests.range_active("QuestRange\\%s.qsr" % Lua.to_text(Lua._arg(a, 0)))])
	h.set_value("QuestStepIsCurrent", func(a: Array) -> Array:
		var step: Variant = Lua._arg(a, 1)
		return [quests.step_is_current(_quest(a), step if step is String else int(step))])
	h.set_value("QuestIsComplete", func(a: Array) -> Array: return [quests.is_complete(_quest(a))])
	h.set_value("QuestIsAssigned", func(a: Array) -> Array:
		var q := _quest(a)
		return [quests.state.has(q) and int(quests.state[q]) != quests.DONE])
	h.set_value("EventSend", func(a: Array) -> Array:
		# (name, actor): sent to that actor; its own scripts hear it, and the scenes with it as the one
		# it is about (Blacksmith_Wife: TRANSFORM to each villager, who turns into a zombie); else to all
		var target: Variant = Lua._arg(a, 1)
		user_event(Lua.to_text(Lua._arg(a, 0)), float(target) if target is float and actors.has(target) else -1.0)
		return [])
	h.set_value("GameFlagSet", func(a: Array) -> Array:
		var name := Lua.to_text(Lua._arg(a, 0))
		_note("flag " + name)
		quests.happened("flag", name)
		return [])
	h.set_value("GameFlagIsSet", func(a: Array) -> Array: return [quests.flags.has(Lua.to_text(Lua._arg(a, 0)))])
	h.set_value("PlayerFlagSet", func(a: Array) -> Array:  # (player, flag[, value]): false clears it (the
		var flag := "player:" + Lua.to_text(Lua._arg(a, 1 if a.size() > 1 else 0))  # Cain rescue film's flag)
		if a.size() > 2 and (Lua._arg(a, 2) == null or Lua._arg(a, 2) is bool and not Lua._arg(a, 2)):
			quests.flags.erase(flag)
		else:
			quests.flags[flag] = true
			quests.happened("player_flag", flag.trim_prefix("player:"))  # objective 9
		return [])
	h.set_value("PlayCutsceneForPlayer", func(a: Array) -> Array:
		var n := int(Lua._arg(a, 0))
		_note("cutscene %d" % n)
		if main != null and main.has_method("play_interstitial"):
			main.call("play_interstitial", n)
		return [])
	h.set_value("PlayAnniversaryCutsceneForPlayer", func(_a: Array) -> Array:
		_note("anniversary cutscene")
		if main != null and main.has_method("play_anniversary"):
			main.call("play_anniversary")
		return [])
	h.set_value("PlayerFlagIsSet", func(a: Array) -> Array:
		return [quests.flags.has("player:" + Lua.to_text(Lua._arg(a, 1 if a.size() > 1 else 0)))])
	# actors
	h.set_value("PlayerActors", func(_a: Array) -> Array:
		var list := Lua.LuaTable.new()
		list.set_value(1.0, PLAYER)
		return [list])
	h.set_value("ActorGetClosestPlayer", func(_a: Array) -> Array: return [PLAYER])
	h.set_value("ActorIsValid", func(a: Array) -> Array:
		var id: Variant = Lua._arg(a, 0)
		return [id is float and (id == PLAYER or (actors.has(id) and not actors[id]["deleted"]))])
	h.set_value("ActorIsAlive", func(a: Array) -> Array:
		var id: Variant = Lua._arg(a, 0)
		return [id is float and (id == PLAYER or (actors.has(id) and actors[id]["alive"] and not actors[id]["deleted"]))])
	h.set_value("ActorIDFromName", func(a: Array) -> Array:
		var name := Lua.to_text(Lua._arg(a, 0))
		var id: Variant = _named(name)
		# "...Follower" (Leah_AdriasHutFollower) names the actor as the hero's follower: none until it
		# follows (talked to), so the gate is not opened for a Leah who never came along
		if id != null and name.to_lower().ends_with("follower"):
			var piece := _piece(id)
			if piece == null or not bool(piece.get_meta("follow", false)):
				return [null]
		return [id])
	h.set_value("ActorsInGroup", func(a: Array) -> Array:  # (group name, or its hash: ActorGetPrimaryGroup's)
		var grp: Variant = Lua._arg(a, 0)
		return [_table(by_group.get(int(grp) if grp is float else hash33_ci(Lua.to_text(grp)), []))])
	h.set_value("ActorsLinkedByActor", func(a: Array) -> Array: return [_table(_linked(Lua._arg(a, 0), ""))])
	h.set_value("ActorsLinkedByActorInGroup", func(a: Array) -> Array:
		return [_table(_linked(Lua._arg(a, 0), Lua.to_text(Lua._arg(a, 1))))])
	h.set_value("ActorDistanceBetweenActors", func(a: Array) -> Array:
		return [_position(float(Lua._arg(a, 0))).distance_to(_position(float(Lua._arg(a, 1))))])
	h.set_value("ActorDistanceSquaredBetweenActors", func(a: Array) -> Array:
		return [_position(float(Lua._arg(a, 0))).distance_squared_to(_position(float(Lua._arg(a, 1))))])
	for name in ["ActorEnable", "ActorDisable", "ActorDelete", "ActorFadeAndDelete", "QActorFadeAndDelete", "ActorKill"]:
		var n: String = name
		h.set_value(n, func(a: Array) -> Array:
			var id: Variant = Lua._arg(a, 0)
			if id is float and actors.has(id):
				var act: Dictionary = actors[id]
				if n == "QActorFadeAndDelete":
					# queued: after the actor's walk (or a few seconds), as its queue would run it
					act["delete_at"] = Time.get_ticks_msec() + QUEUE_FADE_MS
					fading[id] = true
					_note("%s %s" % [n, act["name"]])
					return []
				if n == "ActorEnable":
					act["hidden"] = false
					act["enabled"] = true  # shown even out of its quest range: the script wants it (a scene played again)
				elif n == "ActorKill":  # it dies where it stands (a monster struck, a gizmo its Death)
					act["alive"] = false
					if spawners.has(id):  # a spawner killed puts out no more (until the world is built again)
						spawned_count[id] = _most(id)
					var piece := _piece(id)
					if piece != null:
						main.kill_scripted(piece)
						_note("%s %s" % [n, act["name"]])
						return []
				else:
					act["hidden"] = true
					if n != "ActorDisable":
						act["deleted"] = true
				_note("%s %s" % [n, act["name"]])
				apply_ranges()
			return [])
	# conversations
	h.set_value("ActorPlayConversation", func(a: Array) -> Array:
		_say(_conversation(a), Lua._arg(a, 0) if Lua._arg(a, 0) is float else null)
		return [true])
	h.set_value("ActorPlaySimpleConversation", func(a: Array) -> Array:
		_say(_conversation(a), Lua._arg(a, 1) if Lua._arg(a, 1) is float else null)
		return [true])
	h.set_value("PlayConversation", func(a: Array) -> Array:
		_say(_conversation(a), null)
		return [true])
	h.set_value("ActorSetConversationList", func(a: Array) -> Array:
		var id: Variant = Lua._arg(a, 0)
		var list := Lua.to_text(Lua._arg(a, 1))
		if id is float:
			var cnl := "ConversationList\\%s.cnl" % list
			if conversation_lists.get(id, "") == cnl:  # set again each heart beat: said once
				return []
			conversation_lists[id] = cnl
			_note("%s talks from %s" % [actors.get(id, {}).get("name", "?"), list])
		return [])
	h.set_value("ActorPlayRandomConversationFromList", func(a: Array) -> Array:
		var id: Variant = Lua._arg(a, 0)
		var list := ""
		for x in a:
			if x is String:
				list = "ConversationList\\%s.cnl" % x
		var convs := list_conversations(list) if not list.is_empty() else []
		if not convs.is_empty():
			_say(String(convs.pick_random()), id if id is float else null)  # chatter: again and again
		return [])
	h.set_value("GetMarkerTagGenericScriptConversation", func(a: Array) -> Array:
		return [_marker_sno(Lua._arg(a, 0), TAG_GENERIC_CONVERSATION, 12)])
	h.set_value("GetMarkerTagGenericScriptConversationList", func(a: Array) -> Array:
		return [_marker_sno(Lua._arg(a, 0), TAG_GENERIC_CONVERSATION_LIST, 13)])
	h.set_value("GetMarkerTagGenericScriptMusic", func(a: Array) -> Array:
		return [_marker_sno(Lua._arg(a, 0), TAG_GENERIC_MUSIC, 62)])
	h.set_value("GetMarkerTagGenericScriptConductor", func(a: Array) -> Array:
		return [_marker_sno(Lua._arg(a, 0), TAG_GENERIC_CONDUCTOR, 54)])
	h.set_value("ReferenceConversation", func(a: Array) -> Array: return [Lua._arg(a, 0)])
	h.set_value("ShowTutorial", func(a: Array) -> Array:  # a tip (journal.gd)
		main.call("show_tutorial", Lua.to_text(Lua._arg(a, 0)))
		return [])
	h.set_value("MusicPlay", func(a: Array) -> Array:
		_note("music " + Lua.to_text(Lua._arg(a, 0)))
		return [])
	h.set_value("ConductorStart", func(a: Array) -> Array:
		var name := Lua.to_text(Lua._arg(a, 0))
		var caller: Variant = Lua._arg(a, 1)
		_note("conductor %s (from %s)" % [name, _shown(caller)])
		start_conductor(name, _position(PLAYER), caller if caller is float and actors.has(caller) else null)
		return [])
	h.set_value("ActorSpawnActor", func(a: Array) -> Array:  # (what: an actor's name, where: an actor, ...)
		var what := Lua.to_text(Lua._arg(a, 0))
		var at_id: Variant = Lua._arg(a, 1)
		var monster := "Actor\\" + what + ".acr"
		if not (at_id is float) or not g.call("has", monster):
			_note("ActorSpawnActor %s: not found" % what)
			return [null]
		var marker: Dictionary = actors[at_id]["marker"] if actors.has(at_id) else {"position": _position(at_id), "tags": {}}
		if spawners.has(at_id):  # a spawner's: the one it put out itself already stands (the Cain scene's
			for put: float in actors[at_id].get("put_out", []):  # king's ghost came twice; ours)
				if actors[put]["alive"] and not actors[put]["deleted"] and String(actors[put]["name"]) == what:
					_note("%s already out at %s" % [what, _shown(at_id)])
					return [put]
		var nid := _spawn_actor(monster, _position(at_id), marker, [], _creature_at(at_id))
		_note("%s put out at %s" % [what, _shown(at_id)])
		if nid >= 0.0 and spawners.has(at_id):  # counted as the spawner's own: it puts out no other
			spawned_count[at_id] = int(spawned_count.get(at_id, 0)) + 1
			if not actors[at_id].has("put_out"):
				actors[at_id]["put_out"] = []
			actors[at_id]["put_out"].append(nid)
		return [nid if nid >= 0.0 else null])
	h.set_value("ActorsInTriggerBounds", func(a: Array) -> Array:  # the hero and actors inside a trigger
		var id: Variant = Lua._arg(a, 0)
		var inside_ids := []
		if id is float and actors.has(id):
			var tags: Dictionary = actors[id]["marker"].get("tags", {})
			var at := _position(id)
			var radius := float(tags.get(TAG_RADIUS, 0.0))
			var half := Vector2(float(tags.get(TAG_BOX_X, 0.0)), float(tags.get(TAG_BOX_Y, 0.0))) / 2.0
			if radius <= 0.0 and half == Vector2.ZERO:
				radius = TRIGGER_REACH
			for other: float in [PLAYER] + actors.keys():
				if other == id or (other != PLAYER and (actors[other]["deleted"] or not actors[other]["alive"])):
					continue
				var d := _position(other) - at
				if (radius > 0.0 and Vector2(d.x, d.y).length() <= radius) or \
						(radius <= 0.0 and absf(d.x) <= half.x and absf(d.y) <= half.y):
					inside_ids.append(other)
		return [_table(inside_ids)])
	# preload hints and calls on what we do not have (hirelings, damage caps): done as nothing
	for hint in ["ReferenceEffectGroup", "ReferenceConversation", "ReferenceQuest", "RegisterQuestActor",
			"ActorSetDamageCap"]:
		h.set_value(hint, func(_a: Array) -> Array: return [])
	h.set_value("PlayerGetCurrentHireling", func(_a: Array) -> Array: return [null])  # no hireling
	h.set_value("PlayerLearnLore", func(a: Array) -> Array:  # (player, lore entry): kept as a flag
		var lore := Lua.to_text(Lua._arg(a, 1))
		_note("lore " + lore)
		main.call("learn_lore", lore, true)
		quests.flags["lore:" + lore] = true
		return [])
	h.set_value("WaypointActivate", func(a: Array) -> Array:  # (waypoint): kept as a flag
		var wp := Lua.to_text(Lua._arg(a, 0))
		_note("waypoint " + wp)
		quests.flags["waypoint:" + wp] = true
		return [])
	h.set_value("ItemGiveQuestItem", func(a: Array) -> Array:  # (item name): a quest item the hero holds
		var item := Lua.to_text(Lua._arg(a, 0))
		_note("quest item " + item)
		quests.flags["item:" + item] = true
		if main != null:
			main.call("give_quest_item", item)  # into the hero's backpack
		quests.happened("item", item)
		return [])
	h.set_value("ActorSetPrimaryGroup", func(a: Array) -> Array:
		var id: Variant = Lua._arg(a, 0)
		if id is float and actors.has(id):
			_join_group(id, hash33_ci(Lua.to_text(Lua._arg(a, 1))))
		return [])
	h.set_value("QActorEventSend", func(a: Array) -> Array:  # (actor, event): the event to that actor
		var target: Variant = Lua._arg(a, 0)
		var name := Lua.to_text(Lua._arg(a, 1))
		_note("event %s to %s" % [name, _shown(target)])
		var hsh := hash33_ci(name)
		var fits := func(msg: Dictionary) -> bool:
			for f: Dictionary in msg["filters"]:
				if int(f["kind"]) == FILTER_STRING_HASH:
					return String(f["text"]).to_lower() == name.to_lower() or _signed(int(f["value"])) == hsh
			return false
		if target is float and actors.has(target):
			_fire(target, EV_USER, [target, PLAYER], fits)
		for cn: String in conductors.keys():  # the scenes hear it about that actor
			_fire_conductor(cn, EV_USER, [target, PLAYER], fits)
		return [])
	h.set_value("ActorSetAIBehavior", func(a: Array) -> Array:  # escort-follow: it follows the hero
		var id: Variant = Lua._arg(a, 0)
		var how := Lua.to_text(Lua._arg(a, 1))
		_note("ActorSetAIBehavior %s %s" % [_shown(id), how])
		var piece: Node3D = _piece(id)
		if piece != null:
			piece.set_meta("follow", how.contains("ESCORT_FOLLOW"))
			piece.set_meta("lead", how.contains("ESCORT_LEAD"))  # it leads: waits for the hero (ActorSetNodePath)
			main.call("set_ai_behavior", piece, main.call("ai_choice", Lua._arg(a, 1), true))  # braki2 357
		return [])
	h.set_value("ActorSetNodePath", func(a: Array) -> Array:  # (actor, path, end node): walk it
		var id: Variant = Lua._arg(a, 0)
		var path := Lua.to_text(Lua._arg(a, 1))
		_note("ActorSetNodePath %s %s %s" % [_shown(id), path, Lua.to_text(Lua._arg(a, 2))])
		if id is float and actors.has(id):
			_set_node_path(id, path)
		return [])
	h.set_value("EscortWarp", func(a: Array) -> Array:  # the follower put beside the hero
		var piece: Node3D = _piece(Lua._arg(a, 0))
		if piece != null and main.walker != null:
			piece.position = main.walker.position + Vector3(3.0, 3.0, 0.0)
		return [])
	# A walk goes at the actor's walking pace; a run or a sprint at its running rate (_run_speed);
	# QActorMoveToLocationWithinTime (actor, where, animation, seconds) as fast as it takes to
	# be there in its time (Cain running to the bridge in 2 s, ahead of the skeletons).
	for walk_name in ["QActorWalkToLocation", "QActorRunToLocation", "QActorRunToFrontOf", "QActorWalkToFrontOf",
			"QActorMoveToFrontOf", "QActorMoveToLocation", "QActorMoveToLocationWithinTime",
			"QActorTownWalkToLocation", "QActorSprintToLocation", "QActorRunToLocationSpider"]:
		var wn: String = walk_name
		h.set_value(wn, func(a: Array) -> Array:  # (actor, where: an actor, ...)
			var piece: Node3D = _piece(Lua._arg(a, 0))
			var to: Variant = Lua._arg(a, 1)
			_note("%s %s %s" % [wn, _shown(Lua._arg(a, 0)), _shown(to)])
			if piece != null and to is float:
				var at := _position(to)
				piece.set_meta("go_to", at)
				var speed := 0.0
				if wn.contains("Run") or wn.contains("Sprint"):
					speed = _run_speed(piece)
				var secs: Variant = Lua._arg(a, 3)
				if wn.ends_with("WithinTime") and secs is float and float(secs) > 0.0:
					var flat := Vector2(at.x - piece.position.x, at.y - piece.position.y).length()
					speed = maxf(flat / float(secs), main.WANDER_SPEED)
				if speed > 0.0:
					piece.set_meta("go_speed", speed)
				else:
					piece.remove_meta("go_speed")
			return [])
	# (actor, anim tag): the actor's idle becomes that animation (zombies eating bodies), or it plays
	# it once
	for once: bool in [false, true]:
		var call_name := "QActorAnim" if once else "ActorSetIdleAnim"
		h.set_value(call_name, func(a: Array) -> Array:
			var tag := _anim_tag(a[1] if a.size() > 1 else null)
			var shown := false
			var piece := _piece(Lua._arg(a, 0))
			if piece != null and tag >= 0:
				shown = main.play_scripted_once(piece, tag) if once else main.set_idle_animation(piece, tag)
				if shown and once:
					main.scripted_blow(piece, tag)
			_note("%s %s %s%s" % [call_name, _shown(a[0] if a.size() > 0 else null), _shown(a[1] if a.size() > 1 else null),
					"" if shown else " (none)"])
			return [])
	h.set_value("ActorEnableAI", func(a: Array) -> Array:  # (actor, on): a monster off stands still
		var piece := _piece(Lua._arg(a, 0))
		var on: Variant = Lua._arg(a, 1)
		_note("ActorEnableAI %s %s" % [_shown(Lua._arg(a, 0)), _shown(on)])
		if piece != null:
			piece.set_meta("ai_off", on == null or on == false)
			piece.set_meta("script_ai", not (on == null or on == false))  # woken by its scene (main _off_ground_waits)
		var sid: Variant = Lua._arg(a, 0)
		if sid is float and spawners.has(sid):  # a spawner switched on puts out its monsters
			actors[sid]["dormant"] = on == null or on == false
		return [])
	h.set_value("ActorWarpToActor", func(a: Array) -> Array:  # (actor, to): put beside it (a follower left behind)
		var piece := _piece(Lua._arg(a, 0))
		var to: Variant = Lua._arg(a, 1)
		_note("ActorWarpToActor %s %s" % [_shown(Lua._arg(a, 0)), _shown(to)])
		if piece != null and to is float and (to == PLAYER or actors.has(to)):
			main.warp_beside(piece, _position(to))  # a marker with no model (a trigger) by its place
		return [])
	h.set_value("ActorResetFollowTarget", func(_a: Array) -> Array: return [])  # ours follow the hero
	h.set_value("GetActorVariable", func(a: Array) -> Array:  # (actor, name): what a script kept on it
		var id: Variant = Lua._arg(a, 0)
		if id is float and actors.has(id):
			return [(actors[id].get("vars", {}) as Dictionary).get(Lua.to_text(Lua._arg(a, 1)))]
		return [null])
	h.set_value("SetActorVariable", func(a: Array) -> Array:  # (actor, name, value)
		var id: Variant = Lua._arg(a, 0)
		if id is float and actors.has(id):
			var act: Dictionary = actors[id]
			if not act.has("vars"):
				act["vars"] = {}
			act["vars"][Lua.to_text(Lua._arg(a, 1))] = Lua._arg(a, 2)
		return [])
	h.set_value("ActorGizmoIsDisabled", func(a: Array) -> Array:  # ours never are
		return [false])
	h.set_value("ActorGizmoIsDoorOpen", func(a: Array) -> Array:
		var piece := _piece(Lua._arg(a, 0))
		return [piece != null and bool(piece.get_meta("opened", false))])
	h.set_value("ActorGizmoOperate", func(a: Array) -> Array:  # (gizmo): used, as the hero would
		var piece := _piece(Lua._arg(a, 0))
		_note("ActorGizmoOperate %s%s" % [_shown(Lua._arg(a, 0)), "" if piece != null else " (no piece)"])
		if piece != null and not bool(piece.get_meta("opened", false)):
			main.operate_scripted(piece)
		return [])
	h.set_value("ActorSetEnemyTarget", func(a: Array) -> Array:  # (actor, target): it goes for the target
		var piece := _piece(Lua._arg(a, 0))
		_note("ActorSetEnemyTarget %s %s" % [_shown(Lua._arg(a, 0)), _shown(Lua._arg(a, 1))])
		if piece != null:
			main.set_foe_hunting(piece)
		return [])
	h.set_value("ActorGetConversationStatus", func(a: Array) -> Array:  # whether it offers a talk: ours no
		return [false])
	h.set_value("ActorIsNearHostiles", func(a: Array) -> Array:  # (actor, radius): a live monster near
		var at := _position(float(Lua._arg(a, 0))) if Lua._arg(a, 0) is float else Vector3.INF
		var reach := float(Lua._arg(a, 1)) if Lua._arg(a, 1) is float else 40.0
		for id: float in actors:
			var o: Dictionary = actors[id]
			var foe: bool = o.get("spawned", false) or (o["piece"] != null and is_instance_valid(o["piece"]) 					and main._foe(o["piece"]))  # placed ones too (Cain's first skeletons)
			if foe and o["alive"] and _position(id).distance_to(at) <= reach:
				return [true]
		return [false])
	h.set_value("ActorAddAITarget", func(a: Array) -> Array:  # (actor, target): it wakes to fight
		var piece := _piece(Lua._arg(a, 0))
		_note("ActorAddAITarget %s %s" % [_shown(Lua._arg(a, 0)), _shown(Lua._arg(a, 1))])
		if piece != null:
			piece.set_meta("ai_off", false)
		return [])
	# accepted, no effect of ours yet: a leash to a place, an AI state, the queue cleared
	h.set_value("ActorSetAIState", func(a: Array) -> Array:  # (actor, state): aggressive ones fight (ours)
		var piece := _piece(Lua._arg(a, 0))
		var state := Lua.to_text(Lua._arg(a, 1))
		_note("ActorSetAIState %s %s" % [_shown(Lua._arg(a, 0)), state])
		if piece != null and state.contains("AGGRESSIVE") and bool(main.call("_foe", piece)):
			main.call("set_foe_hunting", piece)  # a foe made aggressive: after the hero
		elif piece != null:
			piece.set_meta("fights", state.contains("AGGRESSIVE"))
		if piece != null:  # its brain's slot (braki2 357)
			main.call("set_ai_state", piece, main.call("ai_choice", Lua._arg(a, 1), false))
		return [])
	_more_hydra(h)
	for name in ["QActorStopAllQueuedActions", "ActorSetTeam", "ActorSetInvulnerable",
			"ActorSetNoDamage", "ActorSetCollidable", "ActorSheathWeapons", "ActorSetGuardObject",
			"QActorFaceActor", "QActorFaceSameAsActor",
			"ActorSilenceBanter", "ActorSetConversationStatus", "ActorGizmoSetDisabled", "ActorSetTargetable",
			"ActorSetCannotBeTargetedByAI", "MinimapActivateMarker", "MinimapDeactivateMarker", "ActorPlayEffectGroup"]:
		var n: String = name
		h.set_value(n, func(a: Array) -> Array:
			_note("%s %s" % [n, " ".join(a.map(func(x: Variant) -> String: return _shown(x)))])
			return [])
	HydraMore.install(self, h)  # the rest of the calls (and better answers for some of the above)
	# a leash to a place (braki2 353): (actor, radius, anchor) the anchor's place, else its own
	h.set_value("ActorSetAITether", func(a: Array) -> Array:
		var piece := _piece(Lua._arg(a, 0))
		_note("ActorSetAITether %s %s %s" % [_shown(Lua._arg(a, 0)), _shown(Lua._arg(a, 1)), _shown(Lua._arg(a, 2))])
		if piece != null:
			var anchor := _piece(Lua._arg(a, 2))
			main.call("set_tether", piece, float(Lua._arg(a, 1)) if Lua._arg(a, 1) is float else 0.0,
					anchor.position if anchor != null else piece.position)
		return [])
	h.set_value("ActorClearAITether", func(a: Array) -> Array:
		var piece := _piece(Lua._arg(a, 0))
		if piece != null:
			main.call("clear_tether", piece)
		return [])
	_queue_calls(h)


## Calls the quest audit found the scripts using the results of (a nil there ends the script's thread
## or takes the wrong branch). Ours where the game's own rule is not known to us: one player; a
## reference is the name it was given; a world is the world shown.
func _more_hydra(h: Lua.LuaTable) -> void:
	h.set_value("BossEncounterGetPlayers", func(_a: Array) -> Array:  # the running encounter's (main)
		return [_table(main.call("boss_players"))])
	h.set_value("GetRandomInt", func(a: Array) -> Array:  # (low, high), both included
		var lo: Variant = Lua._arg(a, 0)
		var hi: Variant = Lua._arg(a, 1)
		var l := int(lo) if lo is float else 0
		var top := int(hi) if hi is float else l
		return [float(randi_range(mini(l, top), maxi(l, top)))])
	for ref in ["ReferenceActor", "ReferencePower", "ReferenceMonster"]:
		h.set_value(ref, func(a: Array) -> Array: return [Lua._arg(a, 0)])
	h.set_value("ActorGetSNOName", func(a: Array) -> Array:
		var id: Variant = Lua._arg(a, 0)
		if id is float and id == PLAYER:
			return [String(main.current_hero.get("actor", "")).get_file().get_basename()]
		if id is float and actors.has(id):
			var path := String(actors[id].get("actor", ""))
			return [path.get_file().get_basename() if not path.is_empty() else String(actors[id]["name"])]
		return [null])
	h.set_value("ActorGetWorld", func(a: Array) -> Array:
		var id: Variant = Lua._arg(a, 0)
		if id is float and (id == PLAYER or actors.has(id)):
			return [String(main.current_hero.get("world", "")).get_file().get_basename()]
		return [null])
	h.set_value("GizmoPlayAnim", func(a: Array) -> Array:  # (gizmo, anim tag): played once
		var piece := _piece(Lua._arg(a, 0))
		var tag := _anim_tag(a[1] if a.size() > 1 else null)
		if piece != null and tag >= 0:
			main.play_scripted_once(piece, tag)
		return [])
	h.set_value("ActorSpawnMonster", func(a: Array) -> Array:  # (what, where: an actor, ...)
		var what := ""
		var at_id: Variant = null
		for x in a:
			if x is String and what.is_empty():
				what = x
			elif x is float and at_id == null and (x == PLAYER or actors.has(x)):
				at_id = x
		var monster := "Actor\\" + what + ".acr"
		if at_id == null or not g.call("has", monster):
			_note("ActorSpawnMonster %s: not found" % what)
			return [null]
		var marker: Dictionary = actors[at_id]["marker"] if actors.has(at_id) else {"position": _position(at_id), "tags": {}}
		var nid := _spawn_actor(monster, _position(at_id), marker, [], _creature_at(at_id))
		return [nid if nid >= 0.0 else null])
	h.set_value("ActorsEnableLinkedByActorInGroup", func(a: Array) -> Array:
		var list := _linked(Lua._arg(a, 0), Lua.to_text(Lua._arg(a, 1)))
		for id: Variant in list:
			if id is float and actors.has(id):
				actors[id]["hidden"] = false
				if spawners.has(id):
					actors[id]["dormant"] = false
		apply_ranges()
		return [_table(list)])
	h.set_value("ActorSetInvisible", func(a: Array) -> Array:  # (actor, on)
		var id: Variant = Lua._arg(a, 0)
		if id is float and actors.has(id):
			actors[id]["hidden"] = Lua._arg(a, 1) != false and Lua._arg(a, 1) != null
			apply_ranges()
		return [])
	h.set_value("QActorDelete", func(a: Array) -> Array:  # queued: after its walk, as QActorFadeAndDelete
		var id: Variant = Lua._arg(a, 0)
		if id is float and actors.has(id):
			actors[id]["delete_at"] = Time.get_ticks_msec() + QUEUE_FADE_MS
			fading[id] = true
		return [])
	h.set_value("QuestIsActive", func(a: Array) -> Array:
		var q := _quest(a)
		return [quests.state.has(q) and int(quests.state[q]) != quests.DONE and int(quests.state[q]) != quests.START])
	h.set_value("QuestMeterSetAmount", func(_a: Array) -> Array: return [])  # no quest meter shown (ours)
	h.set_value("ActorHasItemByName", func(a: Array) -> Array:  # (actor, item): a quest item given
		var item := Lua.to_text(Lua._arg(a, 1))
		return [quests.flags.has("item:" + item)])
	h.set_value("TimedEventStart", func(a: Array) -> Array:  # (timed event, seconds?): it runs out later
		var ev: Variant = Lua._arg(a, 0)
		var name := Lua.to_text(ev)
		var handle := int(ev) if ev is float else int(g.call("sno_handle", 55, name))
		if ev is float:
			name = String(g.call("sno_name", 55, int(ev)))
		var secs := _timed_length(name)  # its TimedEvent file's duration
		if secs <= 0.0:
			secs = 60.0  # ours, when the file gives none
			for x in a.slice(1):
				if x is float and x > 0.0:
					secs = x
					break
		timed[name] = [Time.get_ticks_msec() + int(secs * 1000.0), handle]
		_note("timed event %s: %d s" % [name, int(secs)])
		return [])
	h.set_value("TimedEventHasExpired", func(a: Array) -> Array:
		var ev: Variant = Lua._arg(a, 0)
		var name := String(g.call("sno_name", 55, int(ev))) if ev is float else Lua.to_text(ev)
		return [not timed.has(name)])


## The anim set tags the scripts name: all of d3sno's cov_tags table "anim" (anim_tags.gd).
func _anim_tag(x: Variant) -> int:
	if x is float:
		return int(x)
	return int(AnimTags.TAGS.get(String(x), -1))


## The piece standing for a script actor (the hero's walker for the player), null when none.
func _piece(id: Variant) -> Node3D:
	if id is float and id == PLAYER:
		return main.walker
	if id is float and actors.has(id):
		var piece: Node3D = actors[id]["piece"]
		if piece != null and is_instance_valid(piece):
			if main.has_method("fill_piece"):  # its model, when it was to come as the camera came near
				main.call("fill_piece", piece)
			return piece
	return null


static func _signed(v: int) -> int:
	return v - 0x100000000 if v >= 0x80000000 else v


## A message's actor filter (kind 4: an actor SNO handle), -1 when it has none.
func _actor_filter(msg: Dictionary) -> int:
	for f: Dictionary in msg["filters"]:
		if int(f["kind"]) == FILTER_ACTOR and int(f["value"]) > 0:
			return int(f["value"])
	return -1


## The live actors of an actor SNO (by its handle).
## A town has ~2000 actors: each is put once under its SNO as it comes (none leaves `actors` before the
## world does), so that only those of the SNO asked for are looked at.
var _of_handle := {}  # handle -> the ids of its actors, living or not
var _handled := 0     # how many of `actors`, in their order, are in it
var _linkers_of := {}  # a marker's hash -> the ids of the actors whose markers link to it
func _index_actors() -> void:
	if _handled != actors.size():
		var ids := actors.keys()
		for i in range(_handled, ids.size()):
			var a: Dictionary = actors[ids[i]]
			for link: Array in (a["marker"] as Dictionary).get("links", []):
				var to := int(link[0])
				if not _linkers_of.has(to):
					_linkers_of[to] = []
				if not (_linkers_of[to] as Array).has(ids[i]):
					_linkers_of[to].append(ids[i])
			if String(a.get("actor", "")).is_empty():
				continue
			var h := int(g.call("sno_handle", 1, String(a["actor"]).get_file().get_basename()))
			if not _of_handle.has(h):
				_of_handle[h] = []
			_of_handle[h].append(ids[i])
		_handled = ids.size()


func _actors_of(handle: int) -> Array:
	_index_actors()
	return (_of_handle.get(handle, []) as Array).filter(func(id: float) -> bool:
		return actors[id]["alive"] and not actors[id]["deleted"])


func _shown(x: Variant) -> String:
	if x is float and actors.has(x):
		return String(actors[x]["name"])
	if x is float and x == PLAYER:
		return "hero"
	return Lua.to_text(x)


func _quest(a: Array) -> String:
	return "Quest\\%s.qst" % Lua.to_text(Lua._arg(a, 0))


func _conversation(a: Array) -> String:
	for x in a:
		if x is String:
			return "Conversation\\%s.cnv" % x
	return ""


## A conversation a script plays is said every time the script says it, heard before or not (a scene
## played again is played whole).
func _say(conversation: String, id: Variant) -> void:
	if conversation.is_empty() or not g.call("has", conversation):
		return
	if entered_handler:
		if said_this_game.has(conversation):
			_note("%s said already this game" % conversation.get_file().get_basename())
			return
		said_this_game[conversation] = true
	var speaker: Node3D = null
	if id is float and actors.has(id):
		var piece: Node3D = actors[id]["piece"]
		if piece != null and is_instance_valid(piece):
			if main.has_method("fill_piece"):
				main.call("fill_piece", piece)
			speaker = piece
	_note("says " + conversation.get_file().get_basename())
	main.talk.call("say", conversation, main.walker, main.player_choice, main.world_actors, speaker)
	main.talk.set("scripted_line", true)  # Cain across the hall in the scene: heard all the same


func _marker_sno(id: Variant, tag: int, group: int) -> Variant:
	if not (id is float and actors.has(id)):
		return null
	var tags: Dictionary = actors[id]["marker"].get("tags", {})
	if not tags.has(tag):
		return null
	return String(g.call("sno_name", group, int(tags[tag])))


## The nearest live actor to the hero whose actor (or marker) name is `name`; nil when none. One whose
## quest range holds comes before one out of it (Cain_Intro: the cinematic's copy, step 11 only, and the
## one for steps 11-19 share the name).
func _named(name: String) -> Variant:
	var best: Variant = null
	var gap := 1e18
	var lower := name.to_lower()
	var hashes := [hash33_ci(name), hash33(name)]  # a named marker: its hash (Marker.dwHash) is its name's
	for id: float in actors:
		var a: Dictionary = actors[id]
		if a["deleted"]:
			continue
		if String(a["name"]).to_lower() != lower and not hashes.has(int(a["marker"].get("hash", 0))):
			continue
		var d := _position(id).distance_squared_to(_position(PLAYER)) + (0.0 if _active(id) else 1e15)
		if d < gap:
			gap = d
			best = id
	return best


## The actors an actor's marker links to (in a group when one is named); for a marker with no links,
## those within 40 of it.
func _linked(id: Variant, group: String) -> Array:
	if not (id is float and actors.has(id)):
		return []
	var at := _position(id)
	var gh := hash33_ci(group) if not group.is_empty() else 0
	var out := []
	# the marker's own links (d3sno Marker.ptMarkerLinks: the linked marker's hash and the link's
	# group): the linked marker in the same scene, else anywhere in the world
	var mk: Dictionary = actors[id]["marker"]
	var links: Array = mk.get("links", [])
	if not links.is_empty():
		for link: Array in links:
			if gh != 0 and int(link[1]) != gh:
				continue
			var best := -1.0
			for other: float in actors:
				var om: Dictionary = actors[other]["marker"]
				if other == id or actors[other]["deleted"] or int(om.get("hash", 0)) != int(link[0]) \
						or actors[other].get("spawned", false):  # what a spawner put out bears its marker
					continue
				if best < 0.0 or int(om.get("scene", -2)) == int(mk.get("scene", -3)):
					best = other
			if best >= 0.0 and not out.has(best):
				out.append(best)
		if not out.is_empty() or gh != 0:
			return out
	# no links: the actors within 40 units (of the group, when one is named), our stand-in
	for other: float in actors:
		if other == id or actors[other]["deleted"]:
			continue
		if gh != 0 and not by_group.get(gh, []).has(other):
			continue
		if _position(other).distance_to(at) <= 40.0:
			out.append(other)
	return out


func _table(ids: Array) -> Lua.LuaTable:
	var t := Lua.LuaTable.new()
	for i in ids.size():
		t.set_value(float(i + 1), ids[i])
	return t


## The queued calls (Q...: QActorRunToLocation, QActorAnim, QActorFaceActor, QActorWait..) go into
## their actor's queue and run one after another, as the game's action queue runs them: a walk until
## the actor gets there (at most QUEUE_WAIT_MS), an animation for its length, a wait for its seconds,
## the rest at once in their turn; the script goes on meanwhile (WaitForQEmpty waits for the queue).
## Cain's rescue: he runs to the bridge, then looks up; the skeletons run to him, then face him.
const QUEUED := ["QActorWalkToLocation", "QActorRunToLocation", "QActorRunToFrontOf", "QActorWalkToFrontOf",
		"QActorMoveToFrontOf", "QActorMoveToLocation", "QActorMoveToLocationWithinTime",
		"QActorTownWalkToLocation", "QActorSprintToLocation", "QActorRunToLocationSpider", "QActorAnim",
		"QActorAnimAndNewIdle", "QActorAnimLoop", "QActorFaceActor", "QActorFaceSameAsActor", "QActorKill",
		"QActorEventSend", "QActorEventSendToActor", "QActorPower", "QActorWait", "QActorWaitForConversationFinished"]


func _queue_calls(h: Lua.LuaTable) -> void:
	for name: String in QUEUED:
		var call: Variant = h.get_value(name)
		var n := name
		h.set_value(n, func(a: Array) -> Array:
			var id: Variant = Lua._arg(a, 0)
			if not (id is float) or (id != PLAYER and not actors.has(id)):
				return (call as Callable).call(a) if call is Callable else []
			if not queues.has(id):
				queues[id] = []
			queues[id].append({"name": n, "call": call, "args": a})
			_step_queue(id)
			return [])
	h.set_value("QActorStopAllQueuedActions", func(a: Array) -> Array:
		var id: Variant = Lua._arg(a, 0)
		queues.erase(id)
		var piece := _piece(id)
		if piece != null:
			piece.remove_meta("go_to")
		return [])
	h.set_value("ActorHasQueuedActions", func(a: Array) -> Array:
		var id: Variant = Lua._arg(a, 0)
		var piece := _piece(id)
		return [queues.has(id) or (piece != null and piece.has_meta("go_to"))])


func _step_queues() -> void:
	for id: Variant in queues.keys():
		_step_queue(id)


## Runs the actor's queue as far as it goes now: the action at its head started (once) and, when it
## is over, the next.
func _step_queue(id: Variant) -> void:
	var q: Array = queues.get(id, [])
	var now := Time.get_ticks_msec()
	while not q.is_empty():
		var act: Dictionary = q[0]
		var piece := _piece(id)
		if not act.has("until"):
			act["walk"] = false
			act["until"] = now
			var n := String(act["name"])
			if n == "QActorWait":  # (actor, seconds)
				var secs: Variant = Lua._arg(act["args"], 1)
				act["until"] = now + int((float(secs) if secs is float else 0.0) * 1000.0)
			elif n == "QActorWaitForConversationFinished":
				act["talk"] = true
				act["until"] = now + QUEUE_WAIT_MS
			elif act["call"] is Callable:
				(act["call"] as Callable).call(act["args"])
				if piece != null and piece.has_meta("go_to"):
					act["walk"] = true  # to its end
					act["until"] = now + QUEUE_WAIT_MS
				elif piece != null and n != "QActorAnimLoop":
					var player: AnimationPlayer = piece.get_node_or_null("Idle") as AnimationPlayer
					if player != null and player.is_playing() and String(player.current_animation).begins_with("act/"):
						act["until"] = now + int((player.current_animation_length - player.current_animation_position) * 1000.0)
		var busy := now < int(act["until"])
		if bool(act["walk"]):
			busy = busy and piece != null and piece.has_meta("go_to")
		elif act.get("talk", false):
			busy = busy and main.talk != null and String(main.talk.get("current")) != ""
		if busy:
			return
		q.pop_front()
	queues.erase(id)


## A spawner marker: one named Spawner_.., or one whose actor is a spawner gizmo (28) naming what it
## puts out (its Spawn Actor SNO tag, 0x1ff30): Cain's rescue's waves, trDun_RescueCainSkelSpawner,
## the adventure mode's x1_Spawner_.. (d3sno's gizmo and tag names).
const GIZMO_SPAWNER := 28
var _spawner_names := {}  # actor name -> whether it is a spawner, read once per game folder


func _is_spawner(name: String) -> bool:
	if name.begins_with("Spawner_"):
		return true
	if not _spawner_names.has(name):
		var actor := "Actor\\" + name + ".acr"
		var info: Dictionary = g.call("actor_info", actor) if g.call("has", actor) else {}
		_spawner_names[name] = int(info.get("gizmo_type", -1)) == GIZMO_SPAWNER \
				and (info.get("sno_tags", {}) as Dictionary).has(ACTOR_TAG_SPAWN_ACTOR)
	return _spawner_names[name]
