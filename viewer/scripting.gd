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
const Gates := preload("res://viewer/gates.gd")
var gates := Gates.new(self)

const EV_ACTOR_KILLED := 0
const EV_DAMAGED := 1            # Actor Damaged (the one struck, who struck it)
const EV_DOOR_OPENED := 53       # Door Completely Opened (the door)
const EV_GATE_OPENED := 46       # Gate Gizmo Opened (the gate; gates.gd)
const EV_SPAWNED := 4
const EV_SIGHTED := 2           # Actor Sighted (who sees, the one seen; callouts.gd)
const EV_HIRELING_ITEM := 19    # Hireling Equipped Item
const EV_LOOT := 20             # Loot Dropped
const EV_HIRELING_SKILL := 26   # Hireling Learned Skill
const EV_OBJECTIVE_PROGRESS := 30  # Quest Objective Progressed
const EV_TIMER_LOW := 33        # Quest Timer Running Out
const EV_KILL_COUNTER := 17     # Player Kill Counter (the player, which one: 2 the killed with one blow)
const EV_HEALED := 48           # Actor Healed (who, by whom, how much)
const EV_RESURRECTED := 50      # Actor Resurrected
const EV_USED_POWER := 51       # Actor Used Power (who, the power's name, its target)
const FILTER_POWER := 27
const FILTER_ALLY := 9          # a player or what is on its side
const EV_ACTIVATED := 7
const EV_TOWN_PORTAL := 18     # Player Town Portal (d3sno cov_enums_core script_event)
const EV_BOSS_RESET := 52      # Boss Encounter Reset (the same)
const EV_CONV_STARTED := 9
const EV_CONV_FINISHED := 10
const EV_HEART_BEAT := 11
const EV_GIZMO := 21
const EV_ENTERED_GAME := 13     # Player Entered Game: once the hero's first world stands (the player)
const EV_LEFT_GAME := 14        # Player Left Game
const EV_PICKED_ITEM := 15      # Player Picked Up Item (the player, the item: filter 19 its name's hash)
const EV_QUEUE_EMPTY := 35      # the last of an actor's queued actions is over (the actor)
const EV_GAINED_LEVEL := 49     # once a grant, however many levels (the player)
const EV_SCENE_SKIPPED := 54    # the player asks to skip a scripted scene (the player)
const EV_HIRED := 56            # a follower put out for the hero, also when it is back (the follower, the player)
const EV_DISMISSED := 57        # one sent away, before it is gone
const FILTER_ITEM := 19
const EV_USER := 27
const EV_STEP_COMPLETED := 29
const EV_RANGE_CHANGED := 32
const EV_QUEST_COMPLETED := 34
const EV_GROUP_KILLED := 37
const EV_ENTERED_WORLD := 38
const EV_IN_RANGE := 40
const EV_TRIGGER_ENTERED := 41
const EV_TRIGGER_EXITED := 42
const EV_TRIGGER_PULSE := 43     # Trigger Pulse Actors In Bounds: told again and again (the trigger, a list of those in it)
const EV_HEALTH_RANGE := 5        # Actor Health Entered Range (filter 3: the range of its life's share)
const EV_ENTERED_AREA := 39       # Player Entered Level Area (filter 6: the level area)
const EV_TIMED_ELAPSED := 44      # Timed Event Time Elapsed (filters 23: the timed event, 13: ticks)
const EV_TIMED_REMAINING := 45    # Timed Event Time Remaining (the same)
const EV_CAN_OPERATE := 22        # Gizmo Can Operate (the gizmo, the player): asked before a use
const FILTER_GAME_TIME := 13
const TICKS := 60.0               # the game's ticks in a second
const FILTER_LEVEL_AREA := 6
const FILTER_TIMED_EVENT := 23
const FILTER_FLOAT_RANGE := [3, 22]
const FILTER_INTERVAL := 16
const FILTER_STRING_HASH := 7
const FILTER_VARIABLE := 21  # a conductor's message: the actor its proxy links by that name (our reading)
const FILTER_CONVERSATION := 11
const SCRIPT_TAGS := [0x80208, 0x85000, 0x85001, 0x85002, 0x85003, 0x85004, 0x85005, 0x85006, 0x85007, 0x85008]
const TAG_ACTOR_SCRIPT := 0x10173  # actor tag Script: one every actor of its kind runs, placed or put out
const TAG_CONVERSATION_LIST := 0x80700
const TAG_GENERIC_CONVERSATION := 0x80f00
const TAG_GENERIC_CONVERSATION_LIST := 0x80f01
const TAG_GENERIC_CONDUCTOR := 0x80f04
const TAG_GENERIC_MUSIC := 0x80f05
const TAG_RADIUS := 0x81000
const TAG_BOX_X := 0x80004
const TAG_BOX_Y := 0x80005
const TAG_DETECTOR := 0x81005         # marker: Proximity Detector Type (0 a sphere, 1 a box), -1 its actor's
const ACTOR_TAG_DETECTOR := 0x1014C   # actor: the same
const TAG_AI_DISABLED := 0x80209  # AI Disabled (d3sno)
const TAG_DAMAGE_DISABLED := 0x8020a
const TAG_MONSTER_RARITY := 0x8020b
const TAG_UNLOCKED_RANGE := 0x80110    # Unlocked Quest Range: not to be used before it (main.gd _still_locked)
const TAG_AI_SPECIAL_STATE := 0x80230  # AI Starts In Special State (braki2 245 0.3): till it digs itself out
const TAG_TRIGGERED_BY := 0x80900      # Triggered By Actor SNO: only that kind of actor sets the trigger off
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
const TAG_DEATH_DELAY := 0x82030  # Delay Before Death (braki2 _opis_spawner_lifetime)
const TAG_SPAWN_MONSTER := 0x82013  # Spawn Monster SNO (d3sno), a monster record
const TAG_SPAWN_ACTOR := 0x82010
const TAG_SPAWN_ENCOUNTER := 0x82014  # an encounter (group 15): one of its actors
const ACTOR_TAG_SPAWN_ACTOR := 0x1ff30  # the same on a spawner actor (d3sno)
const ACTOR_TAG_SPAWN_MONSTER := 0x1ff34
const ACTOR_TAG_SPAWN_ENCOUNTER := 0x1ff35
const PLAYER := 1.0
const TRIGGER_REACH := 10.0
const SPAWN_REACH := 70.0
const WAVE_REACH := 100.0     # an idle spawner this near a group's last kill still keeps the group (ours)     # spawners put out their monsters when the hero is this near (ours)
const TOLD_EVENTS := [EV_ACTOR_KILLED, EV_DAMAGED, EV_SPAWNED, EV_HEALTH_RANGE, EV_GIZMO, EV_CAN_OPERATE, EV_DOOR_OPENED, EV_GATE_OPENED, EV_USER,
		EV_ENTERED_GAME, EV_LEFT_GAME, EV_PICKED_ITEM, EV_QUEUE_EMPTY, EV_GAINED_LEVEL, EV_HIRED, EV_DISMISSED,
		EV_SIGHTED, EV_KILL_COUNTER, EV_HEALED, EV_RESURRECTED, EV_USED_POWER]  # (tell)
const FILTER_WORLD := 26
const PLACE_EVENTS := [EV_TRIGGER_ENTERED, EV_IN_RANGE, EV_TRIGGER_EXITED, EV_TRIGGER_PULSE, EV_HEART_BEAT]

const Callouts := preload("res://viewer/callouts.gd")
var main: Node = null
var callouts: Callouts = Callouts.new(self)  # what the hero and the follower call out by themselves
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
var conductors_done := {}     # conductor name -> the world it began in
var groups_told := {}         # group hash -> true: told killed, nobody joined it since
var groups_dead := {}         # group hash -> true once its last monster died (this world)
var talks_done := {}          # conversation handle -> true once it finished (this world)
var messages: Array[String] = []  # what the scripts did, for the dev panel
var hydra := Lua.LuaTable.new()
var conversation_lists := {}  # actor id -> conversation list path a script set
var watched: Array = []       # the place and time events' messages (_place_watched)
var spawners: Array = []      # ids of spawner markers
var trigger_goals: Array = []  # [id, trigger name] the current quest steps wait for the hero to enter
var conductors := {}          # conductor name -> {"id", "vm", "info", "phase", "listen", "stopped"}
const EV_STEP_BECAME_CURRENT := 28  # a conductor's sequence waiting on a quest step (filters: quest, step name)
const FILTER_SELF := 12         # the script's own actor (a scene's: its proxy)
const FILTER_PLAYER := 8
const FILTER_GROUP_2 := 18      # the secondary group (ours hold both kinds of group in one)
const FILTER_LINKED := 20       # any actor the script's marker links to
const WORLD_GROUP := 48         # the SNO group of worlds
const QUEST_RANGE_GROUP := 58
const TAG_DOOR_OPEN := 0x80C00        # marker: Gizmo Door Open
const TAG_DOOR_OPEN_RANGE := 0x80C10  # marker: Gizmo Door Open On Quest Range (a QuestRange SNO)
const FILTER_GROUP := 17
const FILTER_LINK_GROUP := 21  # Actor Killed on an actor whose marker links to the one killed, by the link's
                               # group (the Lyceum portal's Summoners): our reading of the filter's value
const FILTER_ACTOR := 4  # an actor SNO
const QUEUE_FADE_MS := 4000  # the longest a queued fade waits for the walk before it (ours)
const FILTER_QUEST := 15
const FILTER_OWN_SPAWNED := 25  # Actor Spawned: what the script's own spawner put out (our reading: one script)


func setup(the_main: Node, game: Object, the_quests: RefCounted) -> void:
	main = the_main
	g = game
	quests = the_quests
	_spawner_names.clear()
	_build_hydra()
	quests.changed.connect(_on_quests_changed)
	quests.step_entered.connect(_step_entered)
	quests.step_completed.connect(_step_completed)
	quests.counted.connect(callouts.counted)
	quests.quest_over.connect(func(quest: String) -> void: steps_over[quest.to_lower() + "|"] = true)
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
			_fire(id, EV_QUEST_COMPLETED, [quest.get_file().get_basename()], fits)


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
			_fire(id, EV_ENTERED_AREA, [PLAYER, float(handle)], fits)
	callouts.tell(EV_ENTERED_AREA, [PLAYER, float(handle)], fits)


## The number a script sends with a user event as its argument `i`: 0 by default.
static func sent_value(a: Array, i: int) -> float:
	var v: Variant = Lua._arg(a, i)
	return float(int(v)) if v is float or v is int else 0.0


## A user event (27: EventSend, the town portal's StoneOfRecallUsed): every script and scene whose message
## names it (its first filter) and takes the one it is sent about (its second: any, itself, the hero, an
## actor's kind...), then the quests waiting for it (braki2 _opis_quest_step_progress 4: a step it opens is
## told after them; the Armorer's scene keeps the scabbard it is about, then frees it on the step). The
## threads already in WaitForUserEvent for it go on at the next update; one that begins to wait in a handler
## of it waits for the next. `only`: the actors that alone hear it (EventSendToActor; no quest does), [] all.
## `value`: the sender's number, the handlers' last (how many foes one corpse lance hit: a set dungeon's goal).
func user_event(name: String, about := -1.0, only: Array = [], value := 0.0) -> void:
	_note("event " + name)
	_release("event|" + name.to_lower())
	tell(EV_USER, [name, about, value], Callable(), only)
	if only.is_empty():
		quests.happened("event", name)


## The hero began the town portal's cast: Player Town Portal (18) to the scripts and the scenes.
func town_portal_cast() -> void:
	_note("town portal")
	for id: float in actors.keys():
		if _active(id):
			_fire(id, EV_TOWN_PORTAL, [PLAYER])
	callouts.tell(EV_TOWN_PORTAL, [PLAYER])


## A boss encounter's script (its Reset, Complete or Start: boss_encounters.gd) run at `handler`
## (OnReset, OnComplete, OnStart) with its players as a table: the hero, the one player; then those
## who failed (OnComplete), none.
func encounter_script(path: String, handler: String) -> void:
	if path.is_empty() or g == null:
		return
	var v := _vm(path)
	if v.is_empty():
		return
	var label := "%s %s" % [path.get_file().get_basename(), handler]
	_note(label)
	_run(v["vm"], handler, [_table([PLAYER]), _table([])], label)


## A boss encounter reset (main _boss_reset): Boss Encounter Reset (52) to the scripts and the scenes. The
## scenes of its worlds (`of_fight`: world -> bool) did not run to their end: they play again next time
## (Urzael's stops itself at the reset).
func boss_encounter_reset(of_fight: Callable) -> void:
	_note("boss encounter reset")
	for cn: String in conductors:
		if of_fight.call(String(conductors[cn]["home"])):
			conductors[cn]["again"] = true
	forget_done_in(of_fight)  # those that ended while the fight went on
	for id: float in actors.keys():
		if _active(id):
			_fire(id, EV_BOSS_RESET, [0.0])


## The scenes over that began in one of these worlds (world -> bool) may run again.
func forget_done_in(of_world: Callable) -> void:
	for cn: String in conductors_done.keys():
		if of_world.call(String(conductors_done[cn])):
			conductors_done.erase(cn)


## The scenes run to their end, for the hero's save: "name|the world it began in"; and read back (an older
## save has the names alone).
func scenes_done() -> Array:
	return conductors_done.keys().map(func(cn: String) -> String: return "%s|%s" % [cn, conductors_done[cn]])


func set_scenes_done(saved: Array) -> void:
	conductors_done = {}
	for s: Variant in saved:
		conductors_done[String(s).get_slice("|", 0)] = String(s).get_slice("|", 1) if String(s).contains("|") else ""


## Wakes the threads waiting for `reason` (WaitForUserEvent, WaitForActorKilled).
func _release(reason: String) -> void:
	for t: Dictionary in threads:
		if String(t["wait"]) == reason:
			t["until"] = 0


## The hero came into another scene: objective 5.
func entered_scene(scene: String) -> void:
	quests.happened("scene", scene)


## A monster was struck: its share of life went from `before` to `after` (1 full). Actor Health
## Entered Range runs when one of the two lies in the message's range and the other does not (filter 3:
## low, high, in percent: the Butcher's 0 to 80, 60 and 40): coming into it, and leaving it as well.
func health_changed(piece: Node3D, before: float, after: float, by := PLAYER) -> void:
	if not piece.has_meta("script_id"):
		return
	var id := float(piece.get_meta("script_id"))
	if after < before:
		tell(EV_DAMAGED, [id, by])
	tell_health(id, before, after)


func tell_health(id: float, before: float, after: float) -> void:
	tell(EV_HEALTH_RANGE, [id, before * 100.0, after * 100.0], func(msg: Dictionary) -> bool:
		for f: Dictionary in msg["filters"]:
			if int(f["kind"]) == 3:
				var lo := _float_bits(int(f["value"]))
				var hi := maxf(lo, _float_bits(int(f["second"])))
				return _in_percent(after, lo, hi) != _in_percent(before, lo, hi)
		return false)


static func _in_percent(share: float, low: float, high: float) -> bool:
	return share * 100.0 >= low and share * 100.0 <= high


## Whether an actor's script hears no more of a message marked to be heard once (its listener flags, bit 1:
## the cemetery's gate opens as the hero comes near, and is not shut as they come again); marks it as heard.
const LISTEN_ONCE := 2


func _heard_out(id: float, msg: Dictionary) -> bool:
	if int(msg.get("flags", 0)) & LISTEN_ONCE == 0 or not actors.has(id):
		return false
	var once: Array = (actors[id] as Dictionary).get_or_add("heard_once", [])
	if once.any(func(m: Dictionary) -> bool: return is_same(m, msg)):
		return true
	once.append(msg)
	return false


## An event about actors told to the scripts and the scenes that hear it. Every message lists its
## parameters' filters in order (the actor killed, its killer; the trigger, who came in ...), and a
## handler takes the same ones after its own two: what they are is read from those lists and from what
## the handlers do with them. `also`: a further test of the message.
var hears := {}  # event -> [[actor id, script path, message]] of the world's own actors, found once per world


func tell(event: int, params: Array, also := Callable(), only: Array = []) -> void:
	for h: Array in hears.get(event, []):
		var id: float = h[0]
		var msg: Dictionary = h[2]
		if not actors.has(id) or not (only.is_empty() or only.has(id)):
			continue
		var host := id
		# spawned as itself (filters: any, self): what a spawner puts out runs its marker's script
		if event == EV_SPAWNED and is_same(params[0], id) and spawners.has(id) and _own_place(msg) == 1:
			host = params[1]
		if not _fits(msg, host, params) or (also.is_valid() and not also.call(msg)):
			continue
		if not is_same(id, params[0]) and not _active(id):
			continue
		if _heard_out(host, msg):
			continue
		_run(_vm(h[1])["vm"], String(msg["handler"]), [host, 0.0] + params,
				"%s %s" % [actors[id]["name"], String(h[1]).get_file().get_basename()])
	for cn: String in conductors.keys():
		if not conductors.has(cn):
			continue
		var c: Dictionary = conductors[cn]
		_fire_conductor(cn, event, params, func(msg: Dictionary) -> bool:
			return _fits(msg, float(c["proxy"]), params, c["vm"]) and (not also.is_valid() or bool(also.call(msg))))
	callouts.tell(event, params, also, only)


## Which of a message's parameters is the script's own actor, -1 none.
static func _own_place(msg: Dictionary) -> int:
	var filters: Array = msg["filters"]
	for i in filters.size():
		if int(filters[i]["kind"]) == FILTER_SELF:
			return i
	return -1


## Whether each of an event's parameters passes the message's filter in its place.
func _fits(msg: Dictionary, host: float, params: Array, vm: Lua = null) -> bool:
	var filters: Array = msg["filters"]
	for i in mini(filters.size(), params.size()):
		if int(filters[i]["kind"]) == FILTER_OWN_SPAWNED and not is_same(params[0], host):
			return false
		if _param_fits(filters[i], host, params[i], vm):
			continue
		# spawned with no spawner known, or a scene naming what comes where its spawner stands (ours)
		if i == 0 and int(msg["event"]) == EV_SPAWNED and int(filters[0]["kind"]) != FILTER_SELF \
				and _param_fits(filters[0], host, params[1], vm):
			continue
		return false
	return true


func _param_fits(f: Dictionary, host: float, p: Variant, vm: Lua = null) -> bool:
	var kind := int(f["kind"])
	if not kind in [FILTER_SELF, FILTER_PLAYER, FILTER_ALLY, FILTER_ACTOR, FILTER_STRING_HASH, FILTER_GROUP, FILTER_GROUP_2,
			FILTER_LINKED, FILTER_LINK_GROUP, FILTER_POWER]:
		return true  # any, or not about an actor: the event's own test
	var value := _signed(int(f["value"]))
	if kind == FILTER_POWER:
		return p is String and _signed(_sno_of(p, 29)) == value
	if p is String:  # an event's own name
		return kind == FILTER_STRING_HASH and (String(f["text"]).to_lower() == (p as String).to_lower() or value == hash33_ci(p))
	if not p is float:
		return false
	match kind:
		FILTER_SELF: return p == host
		FILTER_PLAYER: return p == PLAYER
		FILTER_ALLY: return p == PLAYER or _on_hero_side(p)
	if kind == FILTER_ACTOR:
		var path := String(actors[p]["actor"]) if actors.has(p) else told_actor if p < 0.0 else ""
		return not path.is_empty() and _signed(_sno_of(path)) == value
	if not actors.has(p):
		return false
	match kind:
		FILTER_GROUP, FILTER_GROUP_2: return (by_group.get(value, []) as Array).has(p)
		FILTER_STRING_HASH: return _has_name(p, String(f["text"]), value)
	if kind == FILTER_LINK_GROUP and vm != null and is_same(vm.globals.get_value(String(f["text"])), p):
		return true  # the scene keeps it under that name
	return _links_to(host, p, value if kind == FILTER_LINK_GROUP else 0)


## Whether an actor is on the hero's side: the follower, an escort, a pet, any other of the players' team.
func _on_hero_side(id: float) -> bool:
	var p := _piece(id)
	return p != null and is_instance_valid(p) and (bool(p.get_meta("follow", false)) or p.has_meta("hero_pet") \
			or String(actors.get(id, {}).get("team", "")) == "TEAM_PLAYER_0" or int(main.call("_team_of", p)) == int(main.get("TEAM_PLAYERS")))


var told_actor := ""  # the actor told of (its path) when it is no script actor (id -1)


## An actor's marker or actor of that name (its hash when the text is not kept).
func _has_name(id: float, text: String, value: int) -> bool:
	var a: Dictionary = actors[id]
	var hash := int((a["marker"] as Dictionary).get("hash", 0))
	if hash != 0 and hash == value:
		return true
	return not text.is_empty() and (String(a["name"]).to_lower() == text.to_lower() \
			or hash != 0 and hash in name_hashes(text))


## A name's two hashes (its case folded, and as it is), worked out once per name: every trigger that names
## its actors asks for them for each actor of the world.
static var _hashed := {}
static func name_hashes(text: String) -> Array:
	if not _hashed.has(text):
		_hashed[text] = [hash33_ci(text), hash33(text)]
	return _hashed[text]



## Whether an actor's marker links to another's (in the link group `gh`, 0 any). What a spawner put out
## bears its marker. With no links at all: the group's actors near it.
func _links_to(host: float, p: float, gh: int) -> bool:
	if not actors.has(host) or host == p:
		return false
	var links: Array = (actors[host]["marker"] as Dictionary).get("links", [])
	if links.is_empty():
		return gh != 0 and (by_group.get(gh, []) as Array).has(p) and _position(p).distance_to(_position(host)) <= 40.0
	var marker: Dictionary = actors[p]["marker"]
	var hash := int(marker.get("hash", 0))
	if hash == 0 or not links.any(func(link: Array) -> bool:
			return int(link[0]) == hash and (gh == 0 or _signed(int(link[1])) == gh)):
		return false
	var mk: Dictionary = actors[host]["marker"]  # (none of that hash placed nearer to it: that one is meant)
	var kin := _kinship(mk, marker)
	return kin == 3 or not (_worded_all().get(hash, []) as Array).any(func(other: float) -> bool:
		return other != host and _kinship(mk, actors[other]["marker"]) > kin)


## The places a message is about (its first filter: a trigger, an actor to come near): the actor itself,
## those it links to, those of a name, a kind or a group; [] when none is there (yet).
func _centres(id: float, msg: Dictionary, vm: Lua = null) -> Array:
	var filters: Array = msg["filters"]
	var f: Dictionary = filters[0] if not filters.is_empty() else {"kind": 0, "value": 0, "text": ""}
	var value := _signed(int(f["value"]))
	match int(f["kind"]):
		FILTER_LINKED, FILTER_LINK_GROUP:
			var own: Variant = vm.globals.get_value(String(f["text"])) if vm != null and not String(f["text"]).is_empty() else null
			if own is float and actors.has(own):
				return [own]
			if actors.has(id) and not ((actors[id]["marker"] as Dictionary).get("links", []) as Array).is_empty():
				return _linked(id, String(f["text"]) if int(f["kind"]) == FILTER_LINK_GROUP else "")
			if int(f["kind"]) == FILTER_LINK_GROUP and actors.has(id):
				var near := _linked(id, String(f["text"]))
				if not near.is_empty():
					return near
			var named: Variant = _named(String(f["text"])) if not String(f["text"]).is_empty() else null
			return [named] if named is float else [id] if actors.has(id) and vm == null else []
		FILTER_STRING_HASH, FILTER_ACTOR:
			var out := []
			for other: float in _called(f):
				if not actors[other]["deleted"] and actors[other]["alive"] and _param_fits(f, id, other):
					out.append(other)
			return out
		FILTER_GROUP, FILTER_GROUP_2:
			return (by_group.get(value, []) as Array).filter(func(other: float) -> bool:
				return actors.has(other) and actors[other]["alive"] and not actors[other]["deleted"] and not spawners.has(other))
	return [id] if actors.has(id) else []


## The actors a filter by name or by kind may mean, from a list kept by marker hash, name and kind (they
## only ever come, until the world is left): the triggers ask several times a second in a world of thousands.
var _by_word := {}  # a hash, a name in small letters or "s<sno>" -> ids
var _worded := 0    # of `actors`, how many are in it

func _worded_all() -> Dictionary:
	if _worded < actors.size():
		var ids := actors.keys()
		for i in range(_worded, ids.size()):
			for word: Variant in _index_words(ids[i]):
				if not _by_word.has(word):
					_by_word[word] = []
				(_by_word[word] as Array).append(ids[i])
		_worded = ids.size()
	return _by_word


func _index_words(id: float) -> Array:
	var a: Dictionary = actors[id]
	return [int((a["marker"] as Dictionary).get("hash", 0)), String(a["name"]).to_lower(),
			"s%d" % _signed(_sno_of(String(a["actor"])))]


func _called(f: Dictionary) -> Array:
	_worded_all()
	var value := _signed(int(f["value"]))
	if int(f["kind"]) == FILTER_ACTOR:
		return _by_word.get("s%d" % value, [])
	var text := String(f["text"])
	var words := {value: true}
	if not text.is_empty():
		for word: Variant in name_hashes(text) + [text.to_lower()]:
			words[word] = true
	var found := {}
	for word: Variant in words:
		if word is int and word == 0:
			continue
		for id: float in _by_word.get(word, []):
			found[id] = true
	var out := found.keys()
	out.sort()
	return out


static func _float_bits(v: int) -> float:
	var bits := PackedByteArray()
	bits.resize(4)
	bits.encode_u32(0, v & 0xFFFFFFFF)
	return bits.decode_float(0)


## Timed events the scripts started (TimedEventStart): name -> [ends at (ms), its SNO handle, length (ms),
## last looked at (ms)].
var timed := {}


## A timed event's length in seconds, from its TimedEvent .tme file (level_areas.gd); 0 when none.
func _timed_length(name: String) -> float:
	var path := "TimedEvent" + char(92) + name + ".tme"
	if name.is_empty() or not g.call("has", path):
		return 0.0
	return maxf(preload("res://viewer/level_areas.gd").timed_seconds(g.call("read", path)), 0.0)


## At its end the quests are told first, then the scripts of no time left (45 with 0 ticks): a cursed
## chest's scene kills its spawners at that mark, for the step that begins as the time runs out.
func _timed_tick(now: int) -> void:
	for name: String in timed.keys():
		if not timed.has(name):
			continue  # stopped by one told just now
		var t: Array = timed[name]
		var end := int(t[0])
		_timed_marks(t, mini(now, end - 1))
		if now < end or not timed.has(name) or not is_same(timed[name], t):
			continue
		timed.erase(name)
		_note("timed event %s over" % name)
		quests.happened("timed", name)
		if timed.has(name):
			continue  # begun again by the step's change: the end told now would be the new run's
		_timed_marks(t, end)
		var handle := int(t[1])
		_tell_timed(EV_TIMED_ELAPSED, handle, 0.0, func(msg: Dictionary) -> bool: return _ticks_of(msg) < 0)


## A running timed event's marks passed since it was last looked at: so many ticks gone since its start
## (44: a cursed chest's next wave), so many left to its end (45: the Jar of Souls').
func _timed_marks(t: Array, now: int) -> void:
	var from := int(t[0]) - int(t[2])
	var was := (int(t[3]) - from) * TICKS / 1000.0
	var gone := (now - from) * TICKS / 1000.0
	var whole := int(t[2]) * TICKS / 1000.0
	t[3] = now
	callouts.timer(whole - was, whole - gone)
	_tell_timed(EV_TIMED_ELAPSED, int(t[1]), gone, func(msg: Dictionary) -> bool:
		var at := _ticks_of(msg)
		return at >= 0 and at > was and at <= gone)
	_tell_timed(EV_TIMED_REMAINING, int(t[1]), whole - gone, func(msg: Dictionary) -> bool:
		var at := maxi(_ticks_of(msg), 0)
		return at < whole - was and at >= whole - gone)


func _tell_timed(event: int, handle: int, ticks: float, due: Callable) -> void:
	var fits := func(msg: Dictionary) -> bool:
		for f: Dictionary in msg["filters"]:
			if int(f["kind"]) == FILTER_TIMED_EVENT and handle != 0 and _signed(int(f["value"])) != _signed(handle):
				return false
		return bool(due.call(msg))
	for id: float in actors.keys():
		if _active(id):
			_fire(id, event, [float(handle), ticks], fits)


## The ticks a message waits for (filter 13), -1 none.
static func _ticks_of(msg: Dictionary) -> int:
	for f: Dictionary in msg["filters"]:
		if int(f["kind"]) == FILTER_GAME_TIME:
			return int(f["value"])
	return -1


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
					_fire_conductor(cn, EV_HEART_BEAT, [0.0], func(m: Dictionary) -> bool: return is_same(m, msg))


func _note(text: String) -> void:
	messages.append(text)
	if messages.size() > 200:
		messages.remove_at(0)


## --- Companions: a script's ESCORT_FOLLOW across worlds (braki2 _opis_actors_across_worlds 4) ---

const TAG_GLOBAL_FOLLOWER := 0x10c10     # Is Global Follower: Leah, Cain, Adria come on every warp
const TAG_RESTRICT_WORLDS := 0x40200     # Restrict Allowed Worlds: only into the eight worlds of
const TAG_ALLOWED_WORLD := 0x40210       # Allowed To Portal To World 0 .. 7, 0x10 apart
const ESCORT_WARP_RANGE := 30.0          # game units: how near the hero another escort must be
var companions_known := false            # this world's companions are in place (false while one is built)


## Who follows the hero now: [{"marker": its marker (text, for the save), "vars": what scripts kept on it,
## "list": the conversation list a script gave it, "global": comes on every warp, "near": near enough to come through a portal, "left": a global follower
## who stays behind (Leah before the temple): the scripts of the next world still find it by its name}].
## Only those of `ids` (looked_over), when given.
func companions(ids: Variant = null) -> Array:
	var out := []
	for id: float in (ids if ids is Array else actors):
		if not actors.has(id) or not _could_follow(actors[id]):  # (first: of thousands a few are left)
			continue
		var a: Dictionary = actors[id]
		if a.get("away", false) and not a["deleted"]:
			out.append({"marker": var_to_str(a["marker"]), "vars": var_to_str(a.get("vars", {})), "global": true,
					"near": false, "left": true})
			continue
		if not is_instance_valid(a["piece"]) or a["deleted"] or not a["alive"] or a.get("hidden", false):
			continue
		var piece: Node3D = a["piece"]
		var follows := bool(piece.get_meta("follow", false))
		var everywhere := _global_follower(String(a["actor"]))
		if piece.get_meta("dead", false) or bool(main.call("_foe", piece)) or piece.has_meta("hero_pet") or piece == main.follower_piece:
			continue
		var m: Dictionary = (a["marker"] as Dictionary).duplicate()
		m["actor"] = a["actor"]
		m["quest_range"] = a["range"]
		if not follows and (not _there(id) or _own_hash(m) == 0):
			continue
		out.append({"marker": var_to_str(m), "vars": var_to_str(a.get("vars", {})),
				"list": String(conversation_lists.get(id, "")), "global": everywhere, "left": not follows, "id": id, "run": this_run,
				"at": var_to_str(piece.position),
				"near": is_instance_valid(main.walker) and main.walker.position.distance_to(piece.position) <= ESCORT_WARP_RANGE,
				"scene": String(a.get("scene", "")) if everywhere else _scene_of(id)})
	return out


# Before a save made now and then, the world's actors (thousands, most of them things) are gone through some each
# frame for those who could follow the hero; a save for a reason goes through all of them itself.
var over_ids: Array = []
var over_next := -1  # -1: not begun
var over_kept: Array = []


func look_over(share: float) -> void:
	if over_next < 0:
		over_ids = actors.keys()
		over_kept = []
		over_next = 0
	for id: float in over_ids.slice(over_next, over_next + maxi(ceili(over_ids.size() * share), 1)):
		over_next += 1
		if actors.has(id) and _could_follow(actors[id]):
			over_kept.append(id)


## Whether it is a follower left behind, or a creature that follows the hero or is of a kind that does.
func _could_follow(a: Dictionary) -> bool:
	if a.get("away", false):
		return true
	var piece: Variant = a["piece"]
	return is_instance_valid(piece) and piece.get_meta("creature", false) \
			and (piece.get_meta("follow", false) or _global_follower(String(a["actor"])))


## Those found, once; null when not all were looked at.
func looked_over() -> Variant:
	var found: Variant = over_kept if over_next >= 0 and over_next >= over_ids.size() else null
	over_next = -1
	over_ids = []
	return found


var global_followers := {}  # actor -> bool (read once: of a thousand beasts at every save it took 50 ms)


## Whether an actor follows the hero to every world (its record's tag).
func _global_follower(actor: String) -> bool:
	if not global_followers.has(actor):
		var tags: Dictionary = (g.call("actor_info", actor) as Dictionary).get("tags", {})
		global_followers[actor] = int(tags.get(TAG_GLOBAL_FOLLOWER, 0)) != 0
	return global_followers[actor]


## The scene of an event under way in this world that keeps something on this one of its people (a variable
## of its proxy's linked actors: the lacuni's lair marks each soldier found and saved): "its world|its name";
## "" for none.
func _scene_of(id: float) -> String:
	var a: Dictionary = actors[id]
	if (a.get("vars", {}) as Dictionary).is_empty() or quests == null or quests.events_in(world_here).is_empty():
		return String(a.get("scene", ""))
	for cn: String in conductors:
		var c: Dictionary = conductors[cn]
		if not c["stopped"] and String(c["home"]) == world_here and int(c["phase"]) >= 1 and _links_to(float(c["proxy"]), id, 0) \
				and _of_event(cn):
			return world_here + "|" + cn
	return String(a.get("scene", ""))


## Whether a scene belongs to an event under way in this world: it names the quest, or its script holds an
## event or a conversation one of the quest's steps waits for.
func _of_event(name: String) -> bool:
	var info: Dictionary = conductors[name]["info"]
	var words := _words_of("con|" + name, info.get("chunk", {}))
	for q: String in quests.events_in(world_here):
		for p: Dictionary in info["phases"]:
			for s: Dictionary in p["sequences"]:
				if (s["messages"] as Array).any(func(m: Dictionary) -> bool: return _quest_named(m) == q.to_lower()):
					return true
		for st: Dictionary in quests.info(q).get("steps", []):
			for set: Dictionary in st.get("sets", []):
				for o: Dictionary in set.get("objectives", []):
					var told := ""
					match int(o.get("kind", -1)):
						0: told = String((o.get("targets", [""]) as Array)[0]).get_file().get_basename()
						13: told = String(o.get("text_1", ""))
					if not told.is_empty() and words.has(told.to_lower()):
						return true
	return false


## Whether a scene (_scene_of) of `world`, not over when the hero left, begins there from its beginning
## (back_in): one no longer known too (the hero was in another act, or the game was left and gone on with).
func _begins_anew(scene: String, world: String) -> bool:
	var name := scene.get_slice("|", 1)
	if name.is_empty() or scene.get_slice("|", 0) != world:
		return false
	if conductors.has(name) and String(conductors[name]["home"]) == world:
		if conductors[name]["stopped"]:
			return false
		_scene_left(name)
	elif conductors_done.has(name):
		return false
	return back_in(name) < 0


## The name's hash of an actor's own marker, or of the place a script put it out at (_unnamed).
static func _own_hash(m: Dictionary) -> int:
	return int(m.get("hash", m.get("place_hash", 0)))


## Whether an actor may come into `world` (its path).
func _may_enter(actor: String, world: String) -> bool:
	var tags: Dictionary = (g.call("actor_info", actor) as Dictionary).get("tags", {})
	if int(tags.get(TAG_RESTRICT_WORLDS, 0)) == 0:
		return true
	var handle := _signed(int(g.call("sno_handle", WORLD_GROUP, world.get_file().get_basename())))
	for i in 8:
		if _signed(int(tags.get(TAG_ALLOWED_WORLD + 0x10 * i, -1))) == handle:
			return true
	return false


## The companions that come along put into a new world's `entries`, before world_ready: each by its own
## marker, so its scripts, name and quest range stay its own. One whose marker stands in this very world is
## that one. `by_way`: come through a portal or a waypoint (another escort comes only so). One who cannot
## come waits in the world left, following again once the hero is back (`waiting_there`, _opis 4). Returns
## [entry, vars, list, where one waited] of each, for companions_follow.
func companions_arrive(entries: Array, kept: Array, by_way: bool, world: String) -> Array:
	var come := []
	var back: Array = waiting_there.get(world, [])
	waiting_there.erase(world)
	var quest: String = quests.current_quest() if quests != null else ""
	for c: Variant in kept + back:  # (one who came with the hero before the same one's old record)
		if not c is Dictionary:
			continue
		var m: Variant = str_to_var(String(c.get("marker", "")))
		var vars: Variant = str_to_var(String(c.get("vars", "{}")))
		if not m is Dictionary or String(m.get("actor", "")).is_empty():
			continue
		var waited: bool = back.any(func(b: Variant) -> bool: return is_same(b, c))
		var same: Callable = func(e: Array) -> bool:
			return String(e[0]["m"]["actor"]) == String(m["actor"]) and _own_hash(e[0]["m"]) == _own_hash(m)
		if waited and (come.any(same) or String(m.get("quest_range", "")).is_empty() and String(c.get("quest", "")) != quest):
			continue  # here already; or no range ends their part, and the story has gone on without them (ours)
		if not waited and not ((bool(c.get("global", false)) or by_way and bool(c.get("near", false))) \
				and _may_enter(String(m["actor"]), world)):
			# (one a scene put out is put out by it again, as it starts afresh with its world)
			if world_here.is_empty() or c.get("left", false) or int(m.get("hash", 0)) == 0:
				continue
			if world_here != world:
				_waits_nowhere(m)
				var stays: Dictionary = c.duplicate()
				stays["quest"] = quest
				(waiting_there.get_or_add(world_here, []) as Array).append(stays)
				continue
			waited = true  # the same world built again: there where they were
		var own := {}
		for e: Dictionary in entries:
			if String(e["m"].get("actor", "")) == String(m["actor"]) and _own_hash(e["m"]) == _own_hash(m) \
					and is_instance_valid(e.get("piece")):
				own = e
				break
		if not own.is_empty() and _begins_anew(String(c.get("scene", "")), world):
			# (ours: the scene finds its people as it found them first, at their places and with nothing kept on
			# them: those saved before would never be counted again, nor the foes about them be let die)
			_waits_nowhere(m)
			if int(c.get("run", 0)) == this_run:
				own["was"] = float(c.get("id", -1.0))
			for w: String in people:
				(people[w] as Dictionary).erase(_person_key({"actor": String(m["actor"]), "marker": m}))
			continue
		if c.get("left", false):
			if own.is_empty():  # still where it stayed: known here, but a world away (_position)
				entries.append({"m": m, "piece": null, "away": true})
			continue
		# (one at their own marker again: the world is built anew, and the scene their coming begins with it)
		var anew: bool = waited and not own.is_empty() and int((m.get("tags", {}) as Dictionary).get(TAG_START_DISABLED, 0)) == 0
		if own.is_empty():
			var piece: Node3D = main.call("spawn_monster", String(m["actor"]), main.walker.position, false)
			if piece == null:
				continue
			own = {"m": m, "piece": piece}
			entries.append(own)
		own["came"] = true  # the same one, not one spawned here: no Spawned event for them
		own["anew"] = anew
		_waits_nowhere(m)
		var key := _person_key({"actor": String(m["actor"]), "marker": m})
		for w: String in people:
			(people[w] as Dictionary).erase(key)  # with the hero, not left in any world
		come.append([own, vars if vars is Dictionary else {}, String(c.get("list", "")),
				str_to_var(String(c.get("at", ""))) if waited else null, String(c.get("scene", ""))])
		if int(c.get("run", 0)) == this_run:  # (an id out of a save is somebody else's now)
			own["was"] = float(c.get("id", -1.0))
	return come


## The escorts left in the worlds of this game as the hero went on: world -> [companions' records].
var waiting_there := {}


## Someone who is with the hero, or waits in another world now, waits in none of the others.
func _waits_nowhere(m: Dictionary) -> void:
	for w: String in waiting_there:
		waiting_there[w] = (waiting_there[w] as Array).filter(func(c: Dictionary) -> bool:
			var other: Dictionary = str_to_var(String(c["marker"]))
			return String(other.get("actor", "")) != String(m["actor"]) or _own_hash(other) != _own_hash(m))


## The scenes that go on into the next world: a conductor lives for the whole act, whatever world the hero
## is in, and hears what happens in any of them (braki2 _opis_conductors_across_worlds: Wortham's epilogue
## starts outside and waits for the altar in the chapel's cellar). One of the world entered itself starts
## there afresh with its actors, as its proxy tells it (ours: we build a world again at each entry).
func _scenes_kept() -> Dictionary:
	var out := {}
	var world := String((main.get("current_hero") as Dictionary).get("world", ""))
	for cn: String in conductors:
		var c: Dictionary = conductors[cn]
		if c["stopped"] or String(c["home"]) == world or int(c["act"]) != int(main.call("_hero_act")):
			continue
		for list: Array in [c["global"], c["listen"]]:
			for l: Dictionary in list:
				for k in ["triggers", "near_of", "near_ids", "near_in", "near_next", "in", "entrants", "entrants_next"]:
					l.erase(k)  # found again among this world's actors
		out[cn] = c
	return out


func _scene_actor(name: String, at: Vector3) -> Dictionary:
	return {"marker": {"position": at, "tags": {}}, "piece": null, "actor": "", "hosts": [], "range": "",
			"alive": true, "deleted": false, "name": "conductor " + name, "conductor": name}


## The townsfolk of the worlds left in this game, where they stood: world -> {key: [place, conversation
## list]}. The game keeps its worlds while it runs; ours builds one anew at each entry, and a script that
## sends someone away as they first appear, their part not begun, would send away one whom a scene had
## brought since (the enchantress at the bridge, her list waiting for the hero: braki2
## _opis_actors_across_worlds). Such a one stays, where they stood.
var people := {}
var world_here := ""


static func _person_key(a: Dictionary) -> String:
	return "%s|%s" % [a["actor"], (a["marker"].get("position", Vector3.ZERO) as Vector3).round()]


func remember_people() -> void:
	var there := {}
	for id: float in actors:
		var a: Dictionary = actors[id]
		if a["deleted"] or not a["alive"] or a.get("hidden", false) or a.get("spawned", false) or not _active(id) \
				or (a["hosts"] as Array).is_empty() or not is_instance_valid(a["piece"]):
			continue
		var piece: Node3D = a["piece"]
		if piece.get_meta("creature", false) and piece.visible and not piece.get_meta("dead", false) \
				and not bool(main.call("_foe", piece)):
			there[_person_key(a)] = [piece.position, conversation_lists.get(id, ""), piece.get_meta("follow", false)]
	people[world_here] = there


## Whether one a script sends away as they appear was here when the hero left: they stay instead.
func _stays(id: float) -> bool:
	var there: Dictionary = people.get(world_here, {})
	var key := _person_key(actors[id])
	if appearing != id or not there.has(key):
		return false
	var was: Array = there[key]
	if _piece(id) != null:
		main.warp_beside(_piece(id), was[0])
	if not String(was[1]).is_empty():
		conversation_lists[id] = was[1]
	if was[2] and _piece(id) != null:  # one who followed the hero and was left (a town portal): again
		_piece(id).set_meta("follow", true)
		main.call("set_ai_behavior", _piece(id), main.call("ai_choice", "AIBEHAVIOR_TYPE_ESCORT_FOLLOW", true))
	_note("%s stays as they were" % actors[id]["name"])
	return true


## Another game: none of the last one's scenes goes on, nor, once its world is left, its people.
var _forgetting := false


func forget_scenes() -> void:
	_forgetting = true
	left_in.clear()
	heard_counts.clear()
	conductors.clear()
	threads.clear()
	timed.clear()
	steps_new.clear()
	steps_over.clear()


## What the last world's people were still to tell at the end of their walk (QActorEventSend): the game's
## worlds go on without the hero (one with queued actions never sleeps), so it is told all the same, once
## the next world is there (Davyd on his way out of the Khamsin mine, the hero out before him).
var told_late: Array = []
var begun_here: Array = []  # the scenes the world's own markers began, to be told that the hero came


## The last world's actors are gone (its scenes for the whole act go on): what the quests tell while the
## next one is not built yet is not for them.
func leave_world() -> void:
	hero_placed()
	for id: Variant in queues:
		for act: Dictionary in queues[id]:
			if String(act["name"]) in ["QActorEventSend", "QActorEventSendToActor"] and act["call"] is Callable \
					and not act.has("until"):  # not told yet
				told_late.append(act)
	if _forgetting:
		_forgetting = false
		people.clear()
		waiting_there.clear()
		world_here = ""
		told_late.clear()
	actors.clear()
	look_ids = []
	lookers_known = false
	over_next = -1
	_by_word = {}
	_worded = 0
	hears.clear()
	watched.clear()
	spawners.clear()
	by_group.clear()
	queues.clear()
	gates.clear()
	node_paths.clear()
	fading.clear()
	_way_ids.clear()


## Whether a scene that runs began in another world than this one.
func _scene_elsewhere(name: String) -> bool:
	return conductors.has(name) and String(conductors[name]["home"]) != String((main.get("current_hero") as Dictionary).get("world", ""))


## The scenes of other worlds that run on, for the hero's save (ours: the game's save keeps none, but takes
## the hero back to where the scene begins; ours puts him where he was).
func scenes_away() -> Array:
	var out := []
	var world := String((main.get("current_hero") as Dictionary).get("world", ""))
	for cn: String in conductors:
		var c: Dictionary = conductors[cn]
		if not c["stopped"] and String(c["home"]) != world:
			out.append({"name": cn, "phase": int(c["phase"]), "home": String(c["home"]), "act": int(c["act"]),
					"left": _left_of(cn)})
	return out


## The sequences of a scene's phase not over yet: those still waiting for their message, or on their way.
func _left_of(name: String) -> Array:
	var c: Dictionary = conductors[name]
	var out: Array = (c.get("waiting", {}) as Dictionary).keys()
	for t: Dictionary in threads:
		if _runs_for(t, name, int(c["phase"])):
			var s := int(((t["thread"] as Lua.LuaThread).get_meta("of") as Array)[2])
			if not out.has(s):
				out.append(s)
	return out


## The saved scenes of other worlds, those that do not run already: each waits in its phase again.
func scenes_resume(saved: Array) -> void:
	for s: Variant in saved:
		if s is Dictionary and String(s.get("home", "")) != String((main.get("current_hero") as Dictionary).get("world", "")) \
				and int(s.get("act", -1)) == int(main.call("_hero_act")):
			start_conductor(String(s.get("name", "")), Vector3.ZERO, null, int(s.get("phase", 0)),
					(s["left"] as Array).map(func(n: Variant) -> int: return int(n)) if s.get("left") is Array else null)
			if conductors.has(String(s.get("name", ""))):
				conductors[String(s["name"])]["home"] = String(s["home"])
	if bool(main.get("adventure_mode")):
		start_bounty_scenes()


var this_run := randi_range(1, 1 << 30)  # marks the ids given since the program started
var came_as := {}  # a companion's id in the world before -> in this one: the scenes that go on know the old one


## Who an id of the last world is now: a companion who came along, else the same.
func _now(id: float) -> float:
	var turns := 0
	while not actors.has(id) and came_as.has(id) and turns < 100:
		id = came_as[id]
		turns += 1
	return id


## Once the world's scripts have begun: the companions beside the hero, following.
func companions_follow(come: Array) -> void:
	for c: Array in come:
		var piece: Node3D = c[0]["piece"] if is_instance_valid(c[0]["piece"]) else null
		if piece == null or not piece.has_meta("script_id") or not actors.has(float(piece.get_meta("script_id"))):
			continue
		var a: Dictionary = actors[float(piece.get_meta("script_id"))]
		if a["deleted"] or not _there(float(piece.get_meta("script_id"))):
			continue  # its quest range is over
		if not (c[1] as Dictionary).is_empty():
			a["vars"] = c[1]
		a["scene"] = c[4]  # (known in the worlds between, too)
		if not String(c[2]).is_empty():  # (no Spawned event comes to set it again)
			conversation_lists[float(piece.get_meta("script_id"))] = c[2]
		piece.set_meta("follow", true)
		main.call("set_ai_behavior", piece, main.call("ai_choice", "AIBEHAVIOR_TYPE_ESCORT_FOLLOW", true))
		main.warp_beside(piece, c[3] if c[3] is Vector3 else main.walker.position + Vector3(3.0, 3.0, 0.0))
		_note("%s comes along" % a["name"])
	companions_known = true


## A new world: its markers with actors ([{"m": marker, "piece": Node3D or null}]).
func world_ready(entries: Array) -> void:
	world_here = String((main.get("current_hero") as Dictionary).get("world", ""))
	if main.get("script_view") != null:  # a scene left half way in the last world ends with it
		main.script_view.call("sequence", false)
	var scenes := _scenes_kept()
	for cn: String in conductors:  # this world's own, on their way when the hero left it
		var c: Dictionary = conductors[cn]
		if not c["stopped"] and String(c["home"]) == world_here and int(c["act"]) == int(main.call("_hero_act")):
			_scene_left(cn)
	threads = threads.filter(func(t: Dictionary) -> bool:
		var th: Lua.LuaThread = t["thread"]
		return not t.has("cut") and th.has_meta("of") and scenes.has(String(th.get_meta("of")[0])))
	actors.clear()
	look_ids = []
	lookers_known = false
	over_next = -1
	_by_word = {}
	_worded = 0
	by_group.clear()
	queues.clear()
	gates.clear()
	inside.clear()
	beats.clear()
	spawned_count.clear()
	groups_dead.clear()
	groups_told.clear()
	talks_done.clear()
	conversation_lists.clear()
	node_paths.clear()
	watched.clear()  # (next_id goes on: a scene that lives on may still hold a number of the last world's)
	_way_ids.clear()
	hears.clear()
	_said_here.clear()
	fading.clear()
	_of_handle.clear()
	_handled = 0
	spawners.clear()
	trigger_goals.clear()
	conductors.clear()
	for cn: String in scenes:
		conductors[cn] = scenes[cn]
		actors[float(scenes[cn]["id"])] = _scene_actor(cn, Vector3.ZERO)
	_release_scenes()
	for e: Dictionary in entries:
		var m: Dictionary = e["m"]
		var tags: Dictionary = m.get("tags", {})
		var id := next_id
		next_id += 1.0
		if e.has("was"):
			came_as[float(e["was"])] = id
		var hosts: Array = []
		for t in SCRIPT_TAGS:
			if tags.has(t):
				var name := String(g.call("sno_name", 35, int(tags[t])))
				if not name.is_empty():
					var path := "Script\\" + name + ".scr"
					if _vm(path) != null:
						hosts.append(path)
		if int(m.get("type", -1)) == 13:  # a script marker: it bears the script itself
			var placed := "Script\\" + String(g.call("sno_name", 35, int(m.get("handle", -1)))) + ".scr"
			if bool(g.call("has", placed)) and not _vm(placed).is_empty():
				hosts.append(placed)
		var own := _own_script(String(m.get("actor", "")))
		if not own.is_empty() and not hosts.has(own):
			hosts.append(own)
		var piece: Node3D = e.get("piece")
		if piece != null:
			piece.set_meta("script_id", id)
			var said: Dictionary = m.get("tags", {})
			if int(said.get(TAG_AI_SPECIAL_STATE, 0)) != 0:
				piece.set_meta("special_state", true)
			if int(said.get(TAG_UNLOCKED_RANGE, -1)) > 0 and g != null:
				var unlocks := String(g.call("sno_name", 58, int(said[TAG_UNLOCKED_RANGE])))
				if not unlocks.is_empty():
					piece.set_meta("unlock_range", "QuestRange\\%s.qsr" % unlocks)
		actors[id] = {"marker": m, "piece": piece, "actor": String(m.get("actor", "")), "hosts": hosts,
				"range": String(m.get("quest_range", "")), "alive": true, "deleted": false,
				"name": String(m.get("actor", "")).get_file().get_basename()}
		if e.get("came", false) and not e.get("anew", false):
			actors[id]["appeared"] = true
			actors[id]["active"] = true  # (made long ago)
		if e.get("away", false):  # (its own scripts wait for its world; ours)
			actors[id]["away"] = true
			hosts.clear()
			continue
		for t in [TAG_PRIMARY_GROUP, TAG_SECONDARY_GROUP]:
			if tags.has(t):
				_join_group(id, int(tags[t]))  # (its death may be its group's: Wortham's cultists)
		watched.append_array(_listens(id))
		# Start Disabled (marker tag 0x80801, d3sno): it waits unseen for a script's ActorEnable (Cain
		# comes out of the door, then the Cain of the bridge after it); a portal's below
		# (one who came with the hero was enabled long ago, and has its wits: the mystic of Westmarch)
		var came: bool = e.get("came", false)
		if int(tags.get(TAG_START_DISABLED, 0)) != 0 and not tags.has(TAG_PORTAL_DEST) and not came \
				and not (_wave_on(id) and _monster_here(id)):
			actors[id]["hidden"] = true
			actors[id]["left_out"] = (_monster_here(id) or _is_spawner(String(actors[id]["name"]))) and _wave_gone(id)
		if piece != null and not came:
			if int(tags.get(TAG_MONSTER_RARITY, 0)) > 0:
				main.call("make_rarity", g, piece, {}, int(tags[TAG_MONSTER_RARITY]))
			if int(tags.get(TAG_DAMAGE_DISABLED, 0)) != 0 and not piece.has_meta("invulnerable") and not main.call("_monster_kind", piece):
				piece.set_meta("invulnerable", true)  # (a monster of the kind is left: ours, till what the tag does to one is known)
		if _is_spawner(String(actors[id]["name"])):
			spawners.append(id)
			if actors[id].get("hidden", false):
				if _wave_on(id):
					actors[id]["hidden"] = false
					actors[id]["called"] = _starts_at_once(id)
				else:
					actors[id]["disabled"] = true
			if g != null and g.call("has", String(actors[id]["actor"])):
				var marker: Dictionary = (actors[id]["marker"] as Dictionary).duplicate()
				marker["tags"] = _with_own(tags, _own_tags(String(actors[id]["actor"])))
				actors[id]["marker"] = marker
				actors[id]["limitless"] = _limitless(marker["tags"])
			# AI Disabled on a spawner: it waits for a script's ActorEnableAI (the gate's waves 2 and 3)
			actors[id]["dormant"] = int(tags.get(TAG_AI_DISABLED, 0)) != 0
		elif piece != null and not came and int(tags.get(TAG_AI_DISABLED, 0)) != 0 and not (_wave_on(id) and _monster_here(id)):
			piece.set_meta("ai_off", true)  # stands as placed (eating, sleeping) until a script wakes it
			piece.set_meta("hit_wakes", int(tags.get(TAG_START_DISABLED, 0)) == 0)  # (main _hit_wakes)
	_shut_portals()
	_group_ranges(by_group)
	apply_ranges(false)
	_place_watched()
	_open_doors()
	_activate(true)
	var world := String((main.get("current_hero") as Dictionary).get("world", "")).get_file().get_basename()
	var handle := _signed(int(g.call("sno_handle", WORLD_GROUP, world)))
	var here := func(msg: Dictionary) -> bool: return names_world(msg, handle)
	var waiting := conductors.keys()  # (one an actor begins as he comes waits for the next time)
	begun_here = []
	for id: float in actors:
		if _active(id):
			actors[id]["stood"] = true
			_fire(id, EV_ENTERED_WORLD, [PLAYER, float(handle)], here)
	callouts.tell(EV_ENTERED_WORLD, [PLAYER, float(handle)], here)
	_appear(false)
	_find_trigger_goals()
	var late := told_late
	told_late = []
	for act: Dictionary in late:
		(act["call"] as Callable).call(act["args"])
	for cn: String in waiting:
		_tell_arrival(cn)
	for cn: String in begun_here:
		_tell_arrival(cn)
	begun_here = []
	_release("world")


## What befalls the hero outside the world's own doings (main.gd): he enters or leaves the game, gains a level.
var in_game := false  # Player Entered Game was told


func player_event(event: int) -> void:
	tell(event, [PLAYER])


func entered_game() -> void:
	if not in_game:
		in_game = true
		tell(EV_ENTERED_GAME, [PLAYER])


func left_game() -> void:
	if in_game:
		in_game = false
		tell(EV_LEFT_GAME, [PLAYER])


func item_taken(gbid: int) -> void:
	tell(EV_PICKED_ITEM, [PLAYER, float(gbid)], func(msg: Dictionary) -> bool:
		return (msg["filters"] as Array).all(func(f: Dictionary) -> bool:
			return int(f["kind"]) != FILTER_ITEM or _signed(int(f["value"])) == _signed(gbid)))


## A follower comes to the hero's side (`here`), or is sent away.
func follower_told(piece: Node3D, here: bool) -> void:
	tell(EV_HIRED if here else EV_DISMISSED, [adopt_piece(piece), PLAYER])
	if not here:
		let_go(piece)


## The player skips a scripted scene: the running scenes that hear it put everything where it would have come.
## Whether any did.
func skip_scene() -> bool:
	var heard := conductors.values().any(func(c: Dictionary) -> bool:
		return not c["stopped"] and (c["global"] + c["listen"]).any(func(l: Dictionary) -> bool:
			return int(l["msg"]["event"]) == EV_SCENE_SKIPPED))
	if heard:
		_note("scene skipped")
		tell(EV_SCENE_SKIPPED, [PLAYER])
	return heard


## A scene hears that the hero came into the world (Player Entered World): one that waited for him to come
## back to it, and one of the world itself, whose marker stood there as he came (the inn's Black
## Soulstone). Not one an actor's script begins later: that one waits for the next time.
func _tell_arrival(name: String) -> void:
	if not conductors.has(name):
		return
	var handle := _signed(int(g.call("sno_handle", WORLD_GROUP,
			String((main.get("current_hero") as Dictionary).get("world", "")).get_file().get_basename())))
	_fire_conductor(name, EV_ENTERED_WORLD, [PLAYER, float(handle)], func(msg: Dictionary) -> bool:
		return names_world(msg, handle))


## Whether a message's world (filter 26), if it names one, is `handle`.
static func names_world(msg: Dictionary, handle: int) -> bool:
	for f: Dictionary in msg["filters"]:
		if int(f["kind"]) == FILTER_WORLD:
			return _signed(int(f["value"])) == handle
	return true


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
				_note_looker(id)
				break


## Whether the spawner `id` waits for an earlier wave: its group is the one a current step's Kill
## Group objective names (the last wave, GizmoGroup2 at the gate) and another group's spawners of
## the same quest range still have monsters alive or to put out. Our reading of the waves.
func _earlier_wave_left(id: float) -> bool:
	var a: Dictionary = actors[id]
	var gh := group_of(a)
	if gh == 0 or String(a["range"]).is_empty() or not _goal_groups().has(gh):
		return false
	var hero_at := _position(PLAYER)
	for sid: float in spawners:
		var other: Dictionary = actors[sid]
		if sid == id or other["range"] != a["range"] or not _active(sid):
			continue
		if group_of(other) == gh:
			continue
		for put: float in other.get("put_out", []):
			if actors[put]["alive"]:
				return true
		if int(spawned_count.get(sid, 0)) < _most(sid) and not other.get("limitless", false) and (other.get("called", false) or _position(sid).distance_to(hero_at) <= SPAWN_REACH) \
				and not other.get("dormant", false) and not other.get("disabled", false) and other["alive"]:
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
				var hashes := name_hashes(text)
				for h: int in (hashes if hashes[0] != hashes[1] else [hashes[0]]):
					for id: float in by_hash.get(h, []):
						trigger_goals.append([id, text, escort])


## A placed actor is spawned for its own scripts: the Spawned message with itself as the spawned and the
## spawner (how the conductor proxies' GenericConductorStartOnActorSpawned starts their scene). Once per
## showing. One with a quest range when the range starts to hold; one with none when the hero comes
## within APPEAR_REACH of it, as the game makes an actor once its place is that near the view (the
## ambush at the Skeleton King's bridge, Maghda's manor). While a boss encounter runs in its arena, at once.
const APPEAR_REACH := 120.0
var appearing := -1.0  # the actor whose Spawned scripts run now


func _appear(tell_arrival := true) -> void:
	_appear_of(actors.keys())
	if tell_arrival:
		_tell_begun()


func _appear_of(ids: Array) -> void:
	var fight: bool = main.call("boss_encounter_running")
	var hero_at := _position(PLAYER)
	for id: float in ids:
		var a: Dictionary = actors.get(id, {})
		if a.is_empty():
			continue
		if (a["hosts"] as Array).is_empty() and not a.get("appeared", false):
			continue
		var on := _active(id)
		if not on:
			a["appeared"] = false
		elif not a.get("appeared", false) and not a.get("spawned", false) and not spawners.has(id) \
				and (not String(a["range"]).is_empty() or (fight or _position(id).distance_to(hero_at) <= APPEAR_REACH)
				and _scene_of_mode(id)):
			_spawned_here(id)


func _tell_begun() -> void:
	if not begun_here.is_empty():
		var begun := begun_here
		begun_here = []
		for cn: String in begun:
			_tell_arrival(cn)


## A thing far from the hero that a script works on now is there: its own Spawned comes before, not once he
## nears it (the second crystal, enabled by its scene, would disable itself again).
func _made(id: float) -> void:
	var a: Dictionary = actors[id]
	if not a.get("appeared", false) and not a.get("spawned", false) and not (a["hosts"] as Array).is_empty() \
			and _active(id) and not spawners.has(id) and _scene_of_mode(id):
		_spawned_here(id)


func _spawned_here(id: float) -> void:
	var a: Dictionary = actors[id]
	a["appeared"] = true
	var outer := appearing
	appearing = id
	var before := conductors.keys()
	_fire(id, EV_SPAWNED, [id, id])
	appearing = outer
	if a.get("stood", false):  # there as the hero came into the world, though begun as he nears it
		a["stood"] = false
		for cn: String in conductors.keys():
			if not before.has(cn) and not begun_here.has(cn):
				begun_here.append(cn)


## Whether a conductor proxy's scene belongs to the mode played: the adventure mode's own (by name; ours)
## are not the story's.
func _scene_of_mode(id: float) -> bool:
	var con: Variant = _marker_sno(id, TAG_GENERIC_CONDUCTOR, 54)
	if con == null or bool(main.get("adventure_mode")):
		return true
	var n := String(con).to_lower()
	return not (n.contains("openworld") or n.begins_with("px_") or n.contains("bounty"))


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


## Whether a scene that runs, begun in one of the fight's worlds (`of_fight`), says itself when the boss fight
## is won (BossEncounterFlagEncounterComplete).
func scene_ends_fight(of_fight: Callable) -> bool:
	for c: Dictionary in conductors.values():
		if not c["stopped"] and of_fight.call(String(c.get("home", ""))):
			if not c.has("ends_fight"):
				c["ends_fight"] = _names(c["info"].get("chunk", {}), "BossEncounterFlagEncounterComplete")
			if c["ends_fight"]:
				return true
	return false


static func _names(proto: Dictionary, word: String) -> bool:
	return (proto.get("constants", []) as Array).any(func(k: Variant) -> bool: return k is String and k == word) \
			or (proto.get("protos", []) as Array).any(func(p: Dictionary) -> bool: return _names(p, word))


## `resume_at`: a phase to go on in, with only its sequences `left` (null: not known, all of them); what
## those that were over did is not done again (scenes_resume).
func start_conductor(name: String, at: Vector3, proxy: Variant = null, resume_at := -1, left: Variant = null) -> void:
	if conductors.has(name):
		return
	var again := back_in(name) if resume_at < 0 else -1
	if again >= 0:
		conductors_done.erase(name)
	if conductors_done.has(name):
		return
	if again < 0 and resume_at < 0:
		_forget_counts(name)  # it begins again, its foes too
	var path := "Conductor\\" + name + ".con"
	var info: Dictionary = g.call("conductor_info", path) if g.call("has", path) else {}
	if info.is_empty() or not info.has("chunk"):
		_note("conductor %s: not read" % name)
		return
	var vm := Lua.new()
	scene_vms.append(vm)
	var own := Lua.LuaTable.new()  # its Hydra: the shared one, with the calls that act on this conductor
	own.fallback = func(k: Variant) -> Variant: return hydra.get_value(k)
	own.set_value("ConductorAdvancePhase", func(_a: Array) -> Array:
		_leave_phase(name, int(conductors[name]["phase"]) + 1)
		return [])
	own.set_value("ConductorSkipToPhase", func(a: Array) -> Array:
		var p: Variant = Lua._arg(a, 0)
		if p is float:
			_leave_phase(name, int(p))
		return [])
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
	actors[id] = _scene_actor(name, at)
	if not (proxy is float):  # the marker whose Generic Script Conductor tag names it
		for other: float in actors:
			var tags: Dictionary = actors[other]["marker"].get("tags", {})
			if tags.has(TAG_GENERIC_CONDUCTOR) and String(g.call("sno_name", 54, int(tags[TAG_GENERIC_CONDUCTOR]))) == name:
				proxy = other
				break
	conductors[name] = {"id": id, "vm": vm, "info": info, "phase": -1, "listen": [], "global": [], "stopped": false,
			"home": String((main.get("current_hero") as Dictionary).get("world", "")), "act": int(main.call("_hero_act")),
			"resumed": resume_at >= 0, "left": null,
			"proxy": proxy if proxy is float else float(id)}
	_note("conductor %s: %d phases" % [name, (info["phases"] as Array).size()])
	if (info["phases"] as Array).size() > 1:
		_enter_phase(name, 0, false)
		conductors[name]["global"] = conductors[name]["listen"]
		conductors[name]["resumed"] = false
		conductors[name]["left"] = left
		conductors[name]["back"] = again >= 0
		_enter_phase(name, maxi(maxi(resume_at, again), 1))
	else:
		conductors[name]["resumed"] = false
		conductors[name]["left"] = left
		_enter_phase(name, 0)


## How the scenes of an event stood as the hero left their world, or as they ended: name -> {"phase", "home",
## "info", "quests": the event quests under way in it -> their step}. The game's worlds go on while the hero
## is in town; ours is built anew and begins its scenes again (ours).
var left_in := {}


func _scene_left(name: String) -> void:
	var c: Dictionary = conductors[name]
	var under_way: Dictionary = quests.events_in(String(c["home"])) if quests != null else {}
	if int(c["phase"]) >= 2 and not under_way.is_empty():
		left_in[name] = {"phase": int(c["phase"]), "home": String(c["home"]), "info": c["info"], "quests": under_way}
	else:
		left_in.erase(name)


## The phase a scene goes on in when it is begun again: the one it was left in, or ended in (entered anew),
## while its event stands at the step it stood at then and either waits for a talk the scene has to do with
## (Willa, brought by its last phase; in one before that he may be brought by a phase that is begun again) or would never come so far again: a phase before that waits for nothing but a step of the
## event now over (the ziggurat's chest, its fight won and the hero back from town). Else -1: from its
## beginning, or, ended, not at all.
func back_in(name: String) -> int:
	var was: Dictionary = left_in.get(name, {})
	if was.is_empty() or String(was["home"]) != String((main.get("current_hero") as Dictionary).get("world", "")):
		return -1
	var now: Dictionary = quests.events_in(String(was["home"]))
	var same := now.keys().filter(func(q: String) -> bool: return int((was["quests"] as Dictionary).get(q, -1)) == int(now[q]))
	var phases: Array = was["info"]["phases"]
	for q: String in same if conductors_done.has(name) or int(was["phase"]) == phases.size() - 1 else []:
		for talk: String in quests.talks_awaited(q):
			if _words_of("con|" + name, was["info"].get("chunk", {})).has(talk.get_file().get_basename().to_lower()):
				return int(was["phase"])
	for p in range(1, mini(int(was["phase"]), phases.size())):
		if same.any(func(q: String) -> bool: return _waits_for_past(phases[p]["sequences"], q)):
			return int(was["phase"])
	return -1


## Whether a scene's message names an event or a bounty under way, whose step was told already.
func _event_named(msg: Dictionary) -> bool:
	var quest := _quest_named(msg)
	return not quest.is_empty() and quests != null and not steps_new.has(quest) and bool(quests.event_on(quest))


## Whether a message names a quest's step that is over.
func _step_over(msg: Dictionary) -> bool:
	var step := ""
	for f: Dictionary in msg["filters"]:
		if int(f["kind"]) == FILTER_STRING_HASH:
			step = String(f["text"])
	return not step.is_empty() and (quests.state as Dictionary).keys().any(func(q: String) -> bool:
		return q.to_lower() == _quest_named(msg) and quests.step_is_done(q, step))


## Whether a phase can only be moved on by a step of this quest that is over.
func _waits_for_past(sequences: Array, quest: String) -> bool:
	var past := false
	for s: Dictionary in sequences:
		for msg: Dictionary in s["messages"]:
			if int(msg["event"]) == -1:
				continue
			if int(msg["event"]) != EV_STEP_BECAME_CURRENT or bool(s["repeatable"]) or _quest_named(msg) != quest.to_lower():
				return false
			if not _step_over(msg):
				return false
			past = true
	return past


## A script moves its scene on: the phase left hears no more at once, the new one begins when the part of
## the script that said so is over (_after: at its next wait or its end; the shaman's crypt tells its quest
## that it began just after). A second word of it in the same part is not heard (Cain's rescue moved past
## its waves at once).
func _leave_phase(name: String, to: int) -> void:
	if running == null or running.has_meta("moves"):
		return
	running.set_meta("moves", [name, int(conductors[name]["phase"]), to])
	if int(conductors[name]["phase"]) != 0 or (conductors[name]["info"]["phases"] as Array).size() == 1:
		conductors[name]["listen"] = []


func _enter_phase(name: String, phase: int, moves_on := true) -> void:
	var c: Dictionary = conductors[name]
	var phases: Array = c["info"]["phases"]
	c["listen"] = []
	var left: Variant = c.get("left")  # (a saved scene's: for the phase it goes on in alone)
	c["left"] = null
	if bool(c.get("moves_on", false)) and phase != int(c["phase"]):
		_cut_sequences(name, int(c["phase"]))
	if c["stopped"] or phase >= phases.size():
		_stop_conductor(name)
		return
	c["phase"] = phase
	_note("conductor %s: phase %d" % [name, phase])
	var vm: Lua = c["vm"]
	var own := [float(c["proxy"]), float(phase), 0.0]
	_run(vm, "Phase_%d_Init" % phase, own, "conductor " + name)
	if int(c["phase"]) != phase or c["stopped"]:
		return  # its first handler moved it on
	var seqs: Array = phases[phase]["sequences"]
	c["starting"] = false
	c["waiting"] = {}  # the once-only sequences not run yet: when none is left, the next phase
	c["moves_on"] = moves_on
	for s in seqs.size():
		if not bool(seqs[s]["repeatable"]) and (left == null or (left as Array).has(s)):
			c["waiting"][s] = true
	for s in seqs.size():  # all listen before the first starts: its first words may be for another
		for msg: Dictionary in seqs[s]["messages"]:  # (Imperius asks himself to talk, the hero beside him)
			if int(msg["event"]) != -1 and (bool(seqs[s]["repeatable"]) or left == null or (left as Array).has(s)):
				c["listen"].append({"msg": msg, "handler": "Phase_%d_Sequence_%d_Start" % [phase, s],
						"repeat": bool(seqs[s]["repeatable"]), "seq": s})
	c["starting"] = true  # not done (_phase_done) while its starts run, whatever they set off
	for s in seqs.size():
		for msg: Dictionary in seqs[s]["messages"]:
			if int(msg["event"]) == -1:
				c["waiting"].erase(s)
				if c.get("resumed", false) or (left != null and not (left as Array).has(s)):
					continue
				_run(vm, "Phase_%d_Sequence_%d_Start" % [phase, s], own, "conductor %s seq %d" % [name, s], [name, phase, s])
				if int(c["phase"]) != phase or c["stopped"]:
					return  # it moved on: this phase's other sequences do not start
	c["starting"] = false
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
		if l.get("heard", false):
			continue  # it began to listen just before the event was told
		if int(l["msg"].get("count", 0)) > 1:
			if _count_used(name, l):
				_catch_up.call_deferred(name)
				return
			continue  # counts them as they come
		var msg: Dictionary = l["msg"]
		var ev := int(msg["event"])
		if ev == EV_GATE_OPENED:  # a gate raised on an earlier visit
			for gate: Variant in _centres(float(c["proxy"]), msg, c["vm"]):
				var stands: Node3D = _piece(gate) if gate is float else null
				if stands != null and stands.get_meta("opened_before", false):
					_fire_conductor(name, ev, [gate], func(m: Dictionary) -> bool: return is_same(m, msg))
					return
		# a scene gone on with, or one of an event under way that began after its step did (the bridge's
		# reinforcements, the hero sent from below): the step it finds; one that is over comes no more
		if ev == EV_STEP_BECAME_CURRENT and (c.get("back", false) or _event_named(msg)):
			if _step_named(msg):
				var told: Array = c.get_or_add("steps_told", [])
				if not told.any(func(m: Dictionary) -> bool: return is_same(m, msg)):
					told.append(msg)
					_fire_conductor(name, ev, [0.0, 0.0, PLAYER], func(m: Dictionary) -> bool: return is_same(m, msg))
					_catch_up.call_deferred(name)
					return
			elif c.get("back", false) and not l["repeat"] and _step_over(msg):
				(c["listen"] as Array).erase(l)
				if not (c["listen"] as Array).any(func(o: Dictionary) -> bool: return o.get("seq", -1) == l.get("seq", -2)):
					(c["waiting"] as Dictionary).erase(l.get("seq", -1))
					_phase_done(name, int(c["phase"]))
				_catch_up.call_deferred(name)
				return
		# a lever pulled on an earlier visit, its event still under way: it cannot be pulled again (the only
		# one the message may mean)
		if ev == EV_GIZMO and not l["repeat"] and not (msg["filters"] as Array).is_empty() and int(msg["filters"][0]["kind"]) != 0 \
				and not (quests.events_in(String(c["home"])) as Dictionary).is_empty():
			var used: Array = _centres(float(c["proxy"]), msg, c["vm"])
			var it: Node3D = _piece(used[0]) if not used.is_empty() and used[0] is float \
					and used.all(func(o: Variant) -> bool: return o is float and _position(o).distance_to(_position(used[0])) < 1.0) else null
			if it != null and it.get_meta("opened_before", false):
				_fire_conductor(name, ev, [used[0], PLAYER], func(m: Dictionary) -> bool: return is_same(m, msg))
				_catch_up.call_deferred(name)
				return
		if ev != EV_GROUP_KILLED and ev != EV_CONV_FINISHED:
			continue
		for f: Dictionary in msg["filters"]:
			var past := (ev == EV_GROUP_KILLED and int(f["kind"]) == FILTER_GROUP and (_still_dead(_signed(int(f["value"]))) \
						or _group_past(_signed(int(f["value"]))))) \
					or (ev == EV_CONV_FINISHED and int(f["kind"]) == FILTER_CONVERSATION and (talks_done.has(int(f["value"])) \
						or _talk_past(int(f["value"]))))
			if past:
				_fire_conductor(name, ev, [_group_said(_signed(int(f["value"]))), PLAYER] if ev == EV_GROUP_KILLED else [_npc_of(int(f["value"])), PLAYER, String(f["text"])],
						func(m: Dictionary) -> bool: return is_same(m, msg))
				return  # the lists changed: a next phase catches up on its own


## Whether a group was told killed and nobody has joined it since, or none of those is left (a wave put into a group emptied before is
## still to be fought).
func _still_dead(gh: int) -> bool:
	return groups_dead.has(gh) and (groups_told.has(gh) or _in_group(gh).is_empty())


## Whether a quest's conversation was had before and cannot be had again (conversation_allowed): a scene
## begun afresh as the hero comes back would wait for it for ever (the jeweler's door, the hero out of the
## aqueduct and in again). Not one a script here names: it may be about to play it.
func _talk_past(handle: int) -> bool:
	var name := String(g.call("sno_name", 12, handle))
	var path := "Conversation" + char(92) + name + ".cnv"
	if name.is_empty() or not quests.heard.has(path) or quests.awaits_talk(path) \
			or not int((g.call("conversation_info", path) as Dictionary).get("kind", -1)) in QUEST_CONVERSATION_KINDS:
		return false
	return not _in_scripts_here(name.to_lower())


## Whether a text (lower case) stands in a script of this world's actors or of a scene now running.
func _in_scripts_here(text: String) -> bool:
	var seen := {}
	for ev: int in hears:
		for h: Array in hears[ev]:
			var path := String(h[1])
			if not seen.has(path) and vms.get(path) != null:
				seen[path] = true
				if _words_of(path, vms[path]["chunk"]).has(text):
					return true
	for cn: String in conductors:
		if _words_of("con|" + cn, conductors[cn]["info"].get("chunk", {})).has(text):
			return true
	return false


## Whether a group belongs to a part of the story that is over: each of its actors has a quest range
## that has passed (a game resumed after the fight: its foes will not come, the scene goes on).
func _group_past(gh: int) -> bool:
	var ids: Array = by_group.get(gh, [])
	return not ids.is_empty() and ids.all(func(id: float) -> bool:
		return actors.has(id) and quests.range_past(String(actors[id]["range"])))


## The sequences of a phase left that still run (07_scripts.md, "Sequence interrupts"): each is stopped,
## then its _Interrupted handler called. The one that moved the scene on ends by itself.
func _cut_sequences(name: String, phase: int) -> void:
	var cut: Array = threads.filter(func(t: Dictionary) -> bool: return _runs_for(t, name, phase))
	if cut.is_empty():
		return
	threads = threads.filter(func(t: Dictionary) -> bool: return not _runs_for(t, name, phase))
	for t: Dictionary in cut:
		t["cut"] = true
	for t: Dictionary in cut:
		_interrupted((t["thread"] as Lua.LuaThread).get_meta("of"))


func _interrupted(of: Array) -> void:
	var c: Dictionary = conductors.get(of[0], {})
	if not c.is_empty():
		_run(c["vm"], "Phase_%d_Sequence_%d_Interrupted" % [int(of[1]), int(of[2])],
				[float(c["proxy"]), float(of[1])], "conductor " + String(of[0]))


## Whether the phase of a conductor's sequence ([conductor, phase, sequence]) is over. Phase 0 of a
## conductor of several lasts as long as the conductor.
func _phase_left(of: Array) -> bool:
	var c: Dictionary = conductors.get(of[0], {})
	return not c.is_empty() and int(of[1]) != 0 and int(c["phase"]) != int(of[1])


static func _runs_for(t: Dictionary, name: String, phase: int) -> bool:
	var th: Lua.LuaThread = t["thread"]
	if not th.has_meta("of"):
		return false
	var of: Array = th.get_meta("of")
	return String(of[0]) == name and int(of[1]) == phase


## A phase whose sequences have all run to their end moves on to the next. One with a repeatable
## sequence is never done by itself, only moved on by a script (a wave fight's clock, the Drowned
## Temple's martyrs: 235 of the 255 such phases say so in a handler, the rest in a function of theirs) (32 of the 457
## conductors of several phases never call ConductorAdvancePhase, AdriasCellar's; ours: unless a handler
## already moved it, and not phase 0 of a conductor of several, whose listeners stay).
func _phase_done(name: String, phase: int) -> void:
	var c: Dictionary = conductors[name]
	var seqs: Array = c["info"]["phases"][phase]["sequences"]
	if c["stopped"] or c.get("starting", false) or int(c["phase"]) != phase or not c["moves_on"] or seqs.is_empty() or not (c["waiting"] as Dictionary).is_empty():
		return
	if seqs.any(func(q: Dictionary) -> bool: return bool(q["repeatable"])):
		return
	if threads.any(func(t: Dictionary) -> bool: return _runs_for(t, name, phase)):  # one still runs
		return
	_enter_phase(name, phase + 1)


## The machines of the scenes that are over are let go (as a world is built: none of them runs then).
var scene_vms: Array = []
func _release_scenes() -> void:
	var used: Array = conductors.values().map(func(c: Dictionary) -> Variant: return c["vm"])
	used.append_array(threads.map(func(t: Dictionary) -> Variant: return t["vm"]))
	scene_vms = scene_vms.filter(func(vm: Lua) -> bool:
		if used.any(func(u: Variant) -> bool: return is_same(u, vm)):
			return true
		vm.release([hydra])
		return false)


func _stop_conductor(name: String) -> void:
	var c: Dictionary = conductors[name]
	if not c["stopped"] and not c.get("again", false) and (c["info"]["phases"] as Array).size() >= 3:
		_scene_left(name)
		conductors_done[name] = String(c["home"])
	_forget_counts(name)
	if not c["stopped"]:
		c["stopped"] = true
		c["listen"] = []
		c["global"] = []
		for t: Dictionary in threads:  # its sequences that wait end with it (phase 0's too)
			var th: Lua.LuaThread = t["thread"]
			if th.has_meta("of") and String(th.get_meta("of")[0]) == name:
				t["cut"] = true
		threads = threads.filter(func(t: Dictionary) -> bool: return not t.has("cut"))
		_note("conductor %s: stopped" % name)


## A conductor and all it left (its waiting sequences, its clock, that it was run) gone, as if never begun.
func drop_conductor(name: String) -> void:
	if conductors.has(name):
		var c: Dictionary = conductors[name]
		c["again"] = true  # (not its end: nothing to note)
		_stop_conductor(name)
		conductors.erase(name)
	for t: Dictionary in threads:
		var th: Lua.LuaThread = t["thread"]
		if th.has_meta("of") and String(th.get_meta("of")[0]) == name:
			t["cut"] = true
	threads = threads.filter(func(t: Dictionary) -> bool: return not t.has("cut"))
	conductors_done.erase(name)
	left_in.erase(name)
	timed.erase(name + "_TimedEvent")


## A conductor's sequence waiting for the hero to enter a trigger named in its message (event 41,
## the name as a string-hash filter): the marker of that name, by its hash, and its reach. With an
## actor filter (4) it waits for that kind of actor instead (Cain reaching CainTrigger after his jump,
## a skeleton reaching the bridge's SkeletonKillNode).
## Each keeps where the hero was when it was last looked at ("from"): one that fires changes the lists, the
## rest wait for the next frame and miss nothing; one made by it starts from where the hero is now.
func _conductor_triggers(hero: Node3D) -> void:
	for name: String in conductors.keys():
		var c: Dictionary = conductors[name]
		if c["stopped"]:
			continue
		for list: Array in [c["global"], c["listen"]]:
			for l: Dictionary in list:
				var msg: Dictionary = l["msg"]
				if int(msg["event"]) == EV_IN_RANGE:
					var near := _near_of(l, float(c["proxy"]), c["vm"], hero)
					if near >= 0.0:
						_fire_conductor(name, EV_IN_RANGE, [near, PLAYER, _reach({"marker": {}}, msg)], func(m: Dictionary) -> bool: return is_same(m, msg))
						return
					continue
				if int(msg["event"]) not in [EV_TRIGGER_ENTERED, EV_TRIGGER_EXITED, EV_TRIGGER_PULSE]:
					continue
				if Time.get_ticks_msec() >= int(l.get("near_next", 0)):  # looked for again each second: one may come later
					l["near_next"] = Time.get_ticks_msec() + 1000
					l["triggers"] = _centres(float(c["proxy"]), msg, c["vm"])
				if not l.has("entrant"):  # an actor filter (4): that kind of actor enters, not the hero
					l["entrant"] = ""
					if (msg["filters"] as Array).size() > 1 and int(msg["filters"][1]["kind"]) == FILTER_ACTOR:
						l["entrant"] = "Actor\\%s.acr" % String(g.call("sno_name", 1, int(msg["filters"][1]["value"])))
				if not l.has("in"):
					l["in"] = {}  # trigger -> who is in it
				if int(l.get("placed", -1)) != placed_count or (l["from"] as Vector3).distance_to(hero.position) >= CROSS_MOST:
					l["placed"] = placed_count
					l["from"] = hero.position
				for tid: Variant in l.get("triggers", []):  # (a link group may have several: the three winches of a lift)
					if not (tid is float) or not _active(tid):
						continue
					var was: Array = l["in"].get(tid, [])
					var there := _entrants(l, tid, hero)
					if int(msg["event"]) == EV_TRIGGER_PULSE:
						var next: Dictionary = l.get_or_add("pulse_next", {})
						if there.is_empty() or Time.get_ticks_msec() < int(next.get(tid, 0)):
							continue
						next[tid] = Time.get_ticks_msec() + PULSE_MS
						_fire_conductor(name, EV_TRIGGER_PULSE, [tid, _table(there)], func(m: Dictionary) -> bool: return is_same(m, msg))
						return
					var told: Variant = changed_in(was, there, int(msg["event"]) == EV_TRIGGER_EXITED)
					l["in"][tid] = was
					if told != null:
						_fire_conductor(name, int(msg["event"]), [tid, told], func(m: Dictionary) -> bool: return is_same(m, msg))
						return  # the lists changed: the rest on the next frame
				l["from"] = hero.position


## Who is in a trigger now of those its message waits for: the hero, or the actors of the kind it names
## (looked for among all ENTRANTS_MS apart, ours).
const ENTRANTS_MS := 200
const PULSE_MS := 1000  # between two pulses of a trigger (ours)


func _entrants(l: Dictionary, tid: float, hero: Node3D) -> Array:
	var entrant := String(l["entrant"])
	if entrant.is_empty():
		entrant = _triggered_by(tid)
	if entrant.is_empty():
		return [PLAYER] if _crossed(tid, l["from"], hero.position) else []
	var now := Time.get_ticks_msec()
	var kept: Dictionary = l.get_or_add("entrants_kept", {}).get_or_add(entrant, {"next": 0, "who": []})
	if now >= int(kept["next"]):
		kept["next"] = now + ENTRANTS_MS
		kept["who"] = main.world_actors.filter(func(p: Variant) -> bool:
			return is_instance_valid(p) and String((p as Node3D).get_meta("actor", "")).nocasecmp_to(entrant) == 0)
	var out := []
	for p: Variant in kept["who"]:
		if is_instance_valid(p) and (p as Node3D).visible and not p.get_meta("dead", false) and _in_trigger(tid, (p as Node3D).position):
			var who := float(p.get_meta("script_id", PLAYER))
			if not out.has(who):
				out.append(who)
	return out


## The actor a trigger's marker says sets it off (its path), "" none: the hero.
func _triggered_by(tid: float) -> String:
	var h := int((actors.get(tid, {}).get("marker", {}) as Dictionary).get("tags", {}).get(TAG_TRIGGERED_BY, -1))
	return "Actor\\%s.acr" % String(g.call("sno_name", 1, h)) if h > 0 and g != null else ""


## One that came into a trigger (or, `leaving`, went out of it) since it was last looked at, null for none.
## `was`, those told of as in it, is brought up to date by that one; what is not asked for is just noted.
static func changed_in(was: Array, there: Array, leaving: bool) -> Variant:
	var gone := was.filter(func(w: Variant) -> bool: return not there.has(w))
	var come := there.filter(func(w: Variant) -> bool: return not was.has(w))
	var told: Variant = null
	if leaving:
		was.append_array(come)
		if not gone.is_empty():
			told = gone[0]
			was.erase(told)
	else:
		for w: Variant in gone:
			was.erase(w)
		if not come.is_empty():
			told = come[0]
			was.append(told)
	return told


## Whether a place is within a trigger: its box (OBB Radius: half its sides, turned as its marker) or the
## circle of its radius, by its detector's type (_box_of); within TRIGGER_HIGH up or down (ours).
const TRIGGER_HIGH := 25.0


## Whether the way from one place to another touches a trigger (Envy's hall has one 2 units thick across its
## entrance). Farther than CROSS_MOST is no walk of one frame: a portal, a warp (ours).
const CROSS_MOST := 30.0
var hero_was := Vector3.INF
var hero_from := Vector3.INF
var placed_count := 0  # how often the hero was put somewhere: a listener's own "from" of before is void


## The hero was put somewhere (a portal, a warp, another world), not walked there: nothing between is crossed.
func hero_placed() -> void:
	hero_was = Vector3.INF
	hero_from = Vector3.INF
	placed_count += 1


func _crossed(id: float, from: Vector3, to: Vector3) -> bool:
	if _in_trigger(id, to):
		return true
	if not from.is_finite() or from.is_equal_approx(to):
		return false
	var a: Dictionary = actors[id]
	var at := _position(id)
	var box := _box_of(a)
	if box == Vector3.ZERO:
		var near := Geometry2D.get_closest_point_to_segment(Vector2(at.x, at.y), Vector2(from.x, from.y), Vector2(to.x, to.y))
		var along := Vector2(from.x, from.y).distance_to(near) / maxf(Vector2(from.x, from.y).distance_to(Vector2(to.x, to.y)), 0.001)
		return _in_trigger(id, Vector3(near.x, near.y, lerpf(from.z, to.z, minf(along, 1.0))))
	var turn: Quaternion = (a["marker"] as Dictionary).get("rotation", Quaternion.IDENTITY)
	var back := Quaternion.IDENTITY if turn.length_squared() < 1e-12 else turn.normalized().inverse()
	var half := Vector3(box.x, box.y, maxf(box.z, TRIGGER_HIGH))
	return AABB(-half, half * 2.0).intersects_segment(back * (from - at), back * (to - at)) != null


func _in_trigger(id: float, p: Vector3) -> bool:
	var a: Dictionary = actors[id]
	var d := p - _position(id)
	var box := _box_of(a)
	if box != Vector3.ZERO:
		var turn: Quaternion = (a["marker"] as Dictionary).get("rotation", Quaternion.IDENTITY)
		var local := d if turn.length_squared() < 1e-12 else turn.normalized().inverse() * d
		return absf(local.x) <= box.x and absf(local.y) <= box.y and absf(local.z) < maxf(box.z, TRIGGER_HIGH)
	return Vector2(d.x, d.y).length() <= _reach(a, {"filters": []}) and absf(d.z) < TRIGGER_HIGH


var _detectors := {}  # actor -> its Proximity Detector Type (its tag), read once


## Whether an actor has a detector (its marker's type, else its actor's): one of type -1 notices no one.
func has_detector(id: float) -> bool:
	return _detector_of(actors[id]) >= 0


## The half sides of a box trigger, ZERO for a round one.
func _box_of(a: Dictionary) -> Vector3:
	var tags: Dictionary = (a["marker"] as Dictionary).get("tags", {})
	if _detector_of(a) != 1 or not (tags.has(TAG_BOX_X) or tags.has(TAG_BOX_Y)):
		return Vector3.ZERO  # (a box with no sides told: 1 unit in the data, ours the round reach)
	return Vector3(float(tags.get(TAG_BOX_X, 1.0)), float(tags.get(TAG_BOX_Y, 1.0)), float(tags.get(TAG_BOX_Y + 1, 1.0)))


func _detector_of(a: Dictionary) -> int:
	var tags: Dictionary = (a["marker"] as Dictionary).get("tags", {})
	var kind := _signed(int(tags.get(TAG_DETECTOR, -1)))
	if kind < 0:
		var actor := String(a.get("actor", ""))
		if not _detectors.has(actor):
			var own: Dictionary = (g.call("actor_info", actor) as Dictionary).get("tags", {}) if not actor.is_empty() else {}
			_detectors[actor] = _signed(int(own.get(ACTOR_TAG_DETECTOR, -1)))
		kind = _detectors[actor]
	return kind


var _snos := {}  # "group|name" -> its SNO handle


func _sno_of(path: String, group := 1) -> int:
	if path.is_empty():
		return -2
	var key := "%d|%s" % [group, path]
	if not _snos.has(key):
		_snos[key] = int(g.call("sno_handle", group, path.get_file().get_basename()))
	return _snos[key]


## Event 40 of a scene: the live actor its first filter means (_centres) with the hero within the radius
## (filter 22, a float; else 40) of it, -1 none; each once as the hero comes near it, and again when he
## left and came back. Which they are is worked out again a second apart, or
## when the world's actors change: they are looked at every frame (ours).
func _near_of(l: Dictionary, proxy: float, vm: Lua, hero: Node3D) -> float:
	var msg: Dictionary = l["msg"]
	var now := Time.get_ticks_msec()
	if int(l.get("near_of", -1)) != actors.size() or now >= int(l.get("near_next", 0)):
		l["near_of"] = actors.size()
		l["near_next"] = now + 1000
		l["near_ids"] = _centres(proxy, msg, vm)
		l["near_reach"] = _reach({"marker": {}}, msg)
	var reach: float = l["near_reach"]
	var near_in: Dictionary = l.get_or_add("near_in", {})
	for id: float in l["near_ids"]:
		var a: Dictionary = actors.get(id, {})
		var at := _position(id)
		if a.is_empty() or not a["alive"] or a["deleted"] \
				or Vector2(hero.position.x - at.x, hero.position.y - at.y).length() > reach or not _active(id):
			near_in.erase(id)
		elif not near_in.has(id):
			near_in[id] = true
			return id
	return -1.0


## Whether a scene's message was heard as often as it asks for (its event count: the fifth cage of a camp,
## the third summoner killed), this time counted. What was heard stays counted while the hero is away, unless
## the scene begins again; a repeatable one counts anew (ours).
var heard_counts := {}  # "scene|handler|event" -> how often


func _count_key(name: String, l: Dictionary) -> String:
	return "%s|%s|%d" % [name, l["handler"], int(l["msg"]["event"])]


func _forget_counts(name: String) -> void:
	for key: String in heard_counts.keys():
		if key.begins_with(name + "|"):
			heard_counts.erase(key)


## The things a counted message asks for that were used on an earlier visit count when it begins to listen: they
## cannot be used again (three of a camp's five cages open, the game saved and loaded). True: it was told.
func _count_used(name: String, l: Dictionary) -> bool:
	var c: Dictionary = conductors[name]
	var msg: Dictionary = l["msg"]
	var ev := int(msg["event"])
	if not ev in [EV_GIZMO, EV_ACTOR_KILLED] or l.has("counted_used"):
		return false
	l["counted_used"] = true
	var used := {}  # by place: a thing and its copies are one
	for o: Variant in _centres(float(c["proxy"]), msg, c["vm"]):
		var it: Node3D = _piece(o) if o is float else null
		if it != null and it.get_meta("opened_before" if ev == EV_GIZMO else "broken_before", false):
			used[it.position.round()] = o
	if used.is_empty():
		return false
	var key := _count_key(name, l)
	var need := int(msg["count"])
	heard_counts[key] = mini(maxi(int(heard_counts.get(key, 0)), used.size()), need - 1)
	if used.size() < need:
		return false
	_fire_conductor(name, ev, [used.values()[0], PLAYER], func(m: Dictionary) -> bool: return is_same(m, msg))
	return true


func _counted(name: String, l: Dictionary) -> bool:
	var need := int(l["msg"].get("count", 0))
	if need <= 1:
		return true
	var key := _count_key(name, l)
	var had := int(heard_counts.get(key, 0)) + 1
	_note("conductor %s: %s %d of %d" % [name, l["handler"], had, need])
	if had < need:
		heard_counts[key] = had
		return false
	heard_counts.erase(key)
	return true


func _fire_conductor(name: String, event: int, args: Array, check: Callable) -> void:
	var c: Dictionary = conductors.get(name, {})
	if c.is_empty() or c["stopped"]:
		return
	for list: Array in [c["global"], c["listen"]]:
		for l: Dictionary in list.duplicate():
			if c["stopped"]:
				return
			if not is_same(list, c["listen"]) and not is_same(list, c["global"]):
				break  # a handler moved the scene on: the phase left hears no more
			if not list.any(func(o: Dictionary) -> bool: return is_same(o, l)):
				continue  # begun by another of its messages, or within a handler just run
			var msg: Dictionary = l["msg"]
			if int(msg["event"]) != event or (check.is_valid() and not check.call(msg)):
				continue
			if not _counted(name, l):
				continue
			var in_phase: bool = is_same(list, c["listen"])
			var phase := int(c["phase"])
			l["heard"] = true
			if not l["repeat"]:
				list.erase(l)
				if in_phase:
					for other: Dictionary in list.duplicate():  # the sequence's other messages
						if other.get("seq", -1) == l.get("seq", -2):
							list.erase(other)
					(c["waiting"] as Dictionary).erase(l.get("seq", -1))
			_note("conductor %s: %s" % [name, l["handler"]])
			# a sequence's handler takes two of the conductor's own first (its proxy, the marker that started
			# it, whose links name the villagers; the 2nd is read by none), then the event's parameters
			_run(c["vm"], String(l["handler"]), [float(c["proxy"]), float(c["phase"])] + args, "conductor " + name,
					[name, phase if in_phase else 0, l.get("seq", 0)])
			if in_phase and not l["repeat"]:
				_phase_done(name, phase)  # (the phase's other sequences that wait for the same hear it too)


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
		vms[path] = {"vm": vm, "messages": info["messages"], "chunk": info["chunk"]}
	var v: Variant = vms[path]
	return v if v != null else {}


## Whether condition `n` of a conversation holds: the function ConvConditional<n> of its own script, told its NPC,
## the hero and its name (braki2 _opis_left_powers 9). No such function, an error or no yes or no: it holds.
var conversation_vms := {}  # conversation -> its machine, null without a script


func conversation_holds(conversation: String, n: int, npc: Node3D) -> bool:
	if not conversation_vms.has(conversation):
		var chunk: Variant = (g.call("conversation_script", conversation) as Dictionary).get("chunk")
		conversation_vms[conversation] = null
		if chunk is Dictionary:
			var made := Lua.new()
			made.globals.set_value("Hydra", hydra)
			_load_library(made)
			made.resume(made.start(made.load_chunk(chunk), [], conversation))
			conversation_vms[conversation] = made
	var vm: Lua = conversation_vms[conversation]
	var fn: Variant = vm.globals.get_value("ConvConditional%d" % n) if vm != null else null
	if fn == null:
		return true
	var who: Variant = float(npc.get_meta("script_id")) if npc != null and is_instance_valid(npc) and npc.has_meta("script_id") else null
	var th := vm.start(fn, [who, PLAYER, conversation.get_file().get_basename()], conversation)
	vm.resume(th)
	if th.failed != "":
		_note("%s: %s" % [conversation.get_file(), th.failed])
		return true
	return th.results[0] if not th.results.is_empty() and th.results[0] is bool else true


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
		# OURS: the library's own counts every actor on the monsters' team that is not deleted, and a barrel is on it
		# by its file: read so, Tyrael in the Gardens of Hope says nothing until every barrel about him is broken.
		# Whether the game's search finds such things is not known; here only living foes count.
		vm.globals.set_value("ActorIsNearHostiles", hydra.get_value("ActorIsNearHostiles"))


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
	return not a.is_empty() and not a["deleted"] and quests.range_active(a["range"])


## Whether an actor of the story is to be seen: a townsman whose marker is Hidden Until Unlocked once the
## hero has unlocked them, or while the marker's Unlock On Quest Range holds (the blacksmith's), and a
## follower not while the hero has hired them. The scripts of the hidden ones run: some unlock them
## (Jeweler_Upgrade_1 on the jeweler, Mystic_Upgrade_Automatic).
const TAG_HIDDEN_UNTIL_UNLOCKED := 0x80240  # marker
const TAG_UNLOCK_RANGE := 0x80248           # marker: a quest range
var _unlock_ranges := {}  # its handle -> the range's path
func _there(id: float) -> bool:
	if not _active(id):
		return false
	var actor := String(actors[id]["actor"])
	if bool(main.call("hired", actor)):
		return false
	var tags: Dictionary = (actors[id]["marker"] as Dictionary).get("tags", {})
	if int(tags.get(TAG_HIDDEN_UNTIL_UNLOCKED, 0)) == 0 or bool(main.call("townsman_unlocked", actor)):
		return true
	var handle := int(tags.get(TAG_UNLOCK_RANGE, -1))
	if handle <= 0 or g == null:
		return false
	if not _unlock_ranges.has(handle):
		var name := String(g.call("sno_name", 58, handle))
		_unlock_ranges[handle] = "" if name.is_empty() else "QuestRange\\%s.qsr" % name
	return not String(_unlock_ranges[handle]).is_empty() and quests.range_active(_unlock_ranges[handle])


## The actor of a conversation's first NPC ("" none), read once.
func _leads(conversation: String) -> String:
	if not _first_npc.has(conversation):
		var npcs: Array = (g.call("conversation_info", conversation) as Dictionary).get("npcs", []) if g != null else []
		_first_npc[conversation] = String(npcs[0]) if not npcs.is_empty() else ""
	return _first_npc[conversation]


## Whether every portal at a way's place is off: hidden by a script, not enabled by one yet (Start
## Disabled) or out of its quest range (the blacksmith's cellar while his wife turns). A place with no portal of the world's own markers is not.
var _way_ids := {}  # a way's place -> the ids of the portals there, found once per world


## `encounter`: the boss encounter of the way meant, "" none: two ways may stand at one place, each on by a
## quest range of its own (the inn's to Adria's tower and to her betrayal).
func way_off(at: Vector3, encounter := "") -> bool:
	if actors.is_empty():
		return false
	var key := [at, encounter]
	if not _way_ids.has(key):
		var found: Array = []
		for id: float in actors:
			var m: Dictionary = actors[id]["marker"]
			if not String(m.get("dest_world", "")).is_empty() and (m["position"] as Vector3).distance_to(at) < 1.0 \
					and String(m.get("encounter", "")) == encounter:
				found.append(id)
		_way_ids[key] = found
	var ids: Array = _way_ids[key]
	return not ids.is_empty() and ids.all(func(id: float) -> bool:
		return not _active(id) or bool(actors[id].get("hidden", false)) or bool(actors[id].get("gizmo_off", false)) \
				or _piece(id) != null and bool(main.call("_still_locked", String(_piece(id).get_meta("unlock_range", "")))))


## Whether a script (or the hero) has operated a portal that stands at `at` and leads to `encounter`.
func way_operated(at: Vector3, encounter: String) -> bool:
	way_off(at, encounter)  # (its portals looked up there)
	return (_way_ids.get([at, encounter], []) as Array).any(func(id: float) -> bool:
		return _piece(id) != null and bool(_piece(id).get_meta("opened", false)))


## A Start Disabled portal is off until its scene enables it by name (the way out behind the Skeleton
## King's throne: SkeletonKing_PostFight). One no script or scene of this world names stays open (ours:
## what enables it is not known, and it may be the only way on).
func _shut_portals() -> void:
	var off: Array = actors.keys().filter(func(id: float) -> bool:
		var tags: Dictionary = actors[id]["marker"].get("tags", {})
		return int(tags.get(TAG_START_DISABLED, 0)) != 0 and tags.has(TAG_PORTAL_DEST))
	if off.is_empty():
		return
	var said := {}  # the hashes of every text written there
	var read := {}
	for id: float in actors:
		for path: String in actors[id]["hosts"]:
			if not read.has(path):
				read[path] = _words_of(path, (vms[path] as Dictionary).get("chunk", {})) if vms.get(path) != null else {}
		var con: Variant = _marker_sno(id, TAG_GENERIC_CONDUCTOR, 54)
		if con is String and not (con as String).is_empty() and not read.has("con|" + con):
			var path := "Conductor\\%s.con" % con
			read["con|" + con] = _words_of("con|" + con, (g.call("conductor_info", path) as Dictionary).get("chunk", {})) \
					if g.call("has", path) else {}
	var groups := {}  # and of those in a script that asks for linked actors
	for words: Dictionary in read.values():
		var links := words.keys().any(func(word: String) -> bool: return word.contains("linkedbyactor"))
		for text: String in words.values():
			said[hash33(text)] = true
			said[hash33_ci(text)] = true
			if links:
				groups[hash33(text)] = true
				groups[hash33_ci(text)] = true
	# one switched on through another marker's link of a group a script names (the Enchantress's maze: the
	# "portal" of the last sister found)
	for id: float in actors:
		for link: Array in (actors[id]["marker"] as Dictionary).get("links", []):
			if int(link[1]) != 0 and groups.has(int(link[1])):
				said[int(link[0])] = true
	for id: float in off:
		if said.has(int(actors[id]["marker"].get("hash", 0))) and not _way_kept(id):
			actors[id]["hidden"] = true


## A portal a script opened (or shut) stays so, saved with the things used: its scene is not played again.
## By its place too: two of one adventure have the same hash.
func _way_key(id: float) -> String:
	var p: Vector3 = actors[id]["marker"].get("position", Vector3.ZERO)
	return "%s|%d,%d" % [_way_key_before(id), roundi(p.x), roundi(p.y)]


## The key in heroes saved before 2026-12-29.
func _way_key_before(id: float) -> String:
	return "%s|way|%d" % [String((main.get("current_hero") as Dictionary).get("world", "")), int(actors[id]["marker"].get("hash", 0))]


func _way_kept(id: float) -> bool:
	var used: Dictionary = main.get("used_things")
	return used.has(_way_key(id)) or used.has(_way_key_before(id))


func _way_opened(id: float, open: bool) -> void:
	if not (actors[id]["marker"].get("tags", {}) as Dictionary).has(TAG_PORTAL_DEST) or int(actors[id]["marker"].get("hash", 0)) == 0:
		return
	if open:
		(main.get("used_things") as Dictionary)[_way_key(id)] = "open"
	else:
		(main.get("used_things") as Dictionary).erase(_way_key(id))
		(main.get("used_things") as Dictionary).erase(_way_key_before(id))


## A spawner or a monster Start Disabled that a scene switched on stays so for the world built again once that scene is
## over (one that plays again switches its waves on itself), till its group is killed or a script kills it.
func _wave_key(id: float) -> String:
	var p: Vector3 = actors[id]["marker"].get("position", Vector3.ZERO)
	return "%s|wave|%s|%d,%d,%d" % [String((main.get("current_hero") as Dictionary).get("world", "")), actors[id].get("name", ""),
			roundi(p.x), roundi(p.y), roundi(p.z)]


## Trigger Type 2 (its marker's, else its actor's): a spawner starts at once, wherever the hero is.
func _starts_at_once(id: float) -> bool:
	var own: Dictionary = (g.call("actor_info", String(actors[id]["actor"])) as Dictionary).get("tags", {})
	return int((actors[id]["marker"].get("tags", {}) as Dictionary).get(TAG_TRIGGER_TYPE, own.get(ACTOR_TAG_TRIGGER_TYPE, 0))) == 2


func _wave_over(id: float) -> void:
	if main != null:
		(main.get("used_things") as Dictionary).erase(_wave_key(id))


## Put out, killed or taken away by a scene that is over: it holds no group up ("left_out"), unless a later
## scene enables it.
func _wave_gone(id: float) -> bool:
	var kept := String((main.get("used_things") as Dictionary).get(_wave_key(id), ""))
	return kept.begins_with("gone|") and _scene_went_on(kept.trim_prefix("gone|"))


func _wave_on(id: float) -> bool:
	return _scene_went_on(String((main.get("used_things") as Dictionary).get(_wave_key(id), "")))


## Whether what a scene did stands as the world is built again: it is over, or goes on where it was left.
func _scene_went_on(name: String) -> bool:
	return conductors_done.has(name) or not name.is_empty() and back_in(name) >= 0


## A script enables an actor or disables it: seen or not, a way open or shut, a spawner at work or not.
func _switch(id: float, on: bool) -> void:
	actors[id]["hidden"] = not on
	if on:
		actors[id].erase("left_out")
	_way_opened(id, on)
	if spawners.has(id):
		if on and actors[id].get("disabled", false) and _starts_at_once(id):
			actors[id]["called"] = true
		actors[id]["disabled"] = not on
	elif not _monster_here(id):
		return
	_mark_switched(id, on)


func _mark_switched(id: float, on: bool) -> void:
	var scene := _scene_running() if on or not actors[id].has("delete_by") else String(actors[id]["delete_by"])
	if scene.is_empty():
		if not on:
			_wave_over(id)
		return
	(main.get("used_things") as Dictionary)[_wave_key(id)] = scene if on else "gone|" + scene


## The scene whose sequence runs now, "" for none.
func _scene_running() -> String:
	var label := String(running.get_meta("label", "")) if running != null else ""
	return label.trim_prefix("conductor ").get_slice(" seq ", 0) if label.begins_with("conductor ") else ""


## A script takes an actor away: one that lived leaves its groups, and the last of a group is told as killed, by
## nobody (braki2 _opis_actor_delete).
func _delete(id: float) -> void:
	var a: Dictionary = actors[id]
	var foe: bool = a.get("spawned", false) or _placed_foe(id)
	var counted: bool = a["alive"] and not a["deleted"] and not a.get("left_out", false) and _active(id) and not _ran_out(id)
	_switch(id, false)
	a["deleted"] = true
	if counted:
		_leaves_groups(a, _position(id), -1.0, not foe, false, true)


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
		var piece: Node3D = a["piece"] if is_instance_valid(a["piece"]) else null
		if piece != null and is_instance_valid(piece) and not piece.get_meta("broken", false) \
				and not piece.get_meta("unseen", false):  # (an invisible wall a script put out stays so)
			# (a thing broken is left to its fall and sinking: a range still holding it does not show it whole)
			var on: bool = (_there(id) or a.get("enabled", false)) and not a.get("hidden", false) \
					and not piece.get_meta("sunk", false) and not piece.get_meta("power_hidden", false)  # (its power's: ActorSetInvisible)
			if fade and piece.is_inside_tree():
				main.fade_shown(piece, on)
			elif piece.visible != on:
				piece.visible = on


## Whether the quest step a message names is the current one.
func _step_named(msg: Dictionary) -> bool:
	var quest := ""
	var step := ""
	for f: Dictionary in msg["filters"]:
		if int(f["kind"]) == FILTER_QUEST:
			quest = "Quest\\" + String(f["text"]) + ".qst"
		elif int(f["kind"]) == FILTER_STRING_HASH:
			step = String(f["text"])
	return not quest.is_empty() and quests.step_is_current(quest, step)


var steps_new := {}  # the quests that came to another step since the scripts were last told


func _step_entered(quest: String, _step: int, _old: int) -> void:
	steps_new[quest.to_lower()] = true


var steps_over := {}  # "quest|step" completed since the scripts were last told
var telling_past := false  # the script that runs is told of a step completed before it could hear of it


func _step_completed(quest: String, step: int) -> void:
	steps_over["%s|%s" % [quest.to_lower(), String(quests.step_name_of(quest, step)).to_lower()]] = true


static func _quest_named(msg: Dictionary) -> String:
	for f: Dictionary in msg["filters"]:
		if int(f["kind"]) == FILTER_QUEST:
			return ("Quest\\" + String(f["text"]) + ".qst").to_lower()
	return ""


func _on_quests_changed() -> void:
	_changing += 1
	for id: float in actors:  # one that showed itself as its range began goes with it
		var a: Dictionary = actors[id]
		if a.get("by_itself", false) and not _active(id):
			a["by_itself"] = false
			a["enabled"] = false
	apply_ranges()
	_appear()
	_find_trigger_goals()
	# (a scene that began to listen later is told of the step it finds, once)
	var entered := steps_new
	steps_new = {}
	var over := steps_over
	steps_over = {}
	for name: String in conductors.keys():
		_fire_conductor(name, EV_STEP_BECAME_CURRENT, [0.0, 0.0, PLAYER], func(msg: Dictionary) -> bool:
			if not _step_named(msg):
				return false
			var told: Array = conductors[name].get_or_add("steps_told", [])
			var before: bool = told.any(func(m: Dictionary) -> bool: return is_same(m, msg))
			if not before:
				told.append(msg)
			return not before or entered.has(_quest_named(msg)))
	# a step completed: a scene's message naming the quest and step waits for that one, one naming none hears
	# each change; a script's is told once, as the step is completed (_tell_step_over)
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
			_fire(id, EV_RANGE_CHANGED, [0.0])
			if actors[id].has("conductor"):
				_fire(id, EV_STEP_COMPLETED, [0.0, 0.0, PLAYER], step_done)
			else:
				_tell_step_over(id, over, entered, step_done)
			if not entered.is_empty() and not actors[id].has("conductor"):
				_fire(id, EV_STEP_BECAME_CURRENT, [0.0, 0.0, PLAYER], func(msg: Dictionary) -> bool:
					return entered.has(_quest_named(msg)) and _step_named(msg))
	_changing -= 1
	if _changing == 0:
		_activate(false)


## Actor Activated: each time an actor comes into being, also one that starts disabled (braki2
## _opis_actor_activated): with its world (`all`), and as its quest range begins to hold in the midst of the
## game (Tyrael, who runs up to the hero by the battering ram), after the scripts were told of the step; a
## creature once the hero is as near as the game makes it (APPEAR_REACH).
var _changing := 0  # quest changes being told, one within another


func _activate(all: bool) -> void:
	_activate_of(actors.keys(), all)


func _activate_of(ids: Array, all: bool) -> void:
	var hero_at := _position(PLAYER)
	for id: float in ids:
		var a: Dictionary = actors.get(id, {})
		if a.is_empty() or not all and String(a["range"]).is_empty():
			continue
		var on := _active(id)
		if on == bool(a.get("active", false)):
			continue
		if on and not all and a["piece"] != null and is_instance_valid(a["piece"]) and a["piece"].get_meta("creature", false) \
				and _position(id).distance_to(hero_at) > APPEAR_REACH:
			continue  # (looked at again as the hero goes on)
		a["active"] = on
		if on:
			_fire(id, EV_ACTIVATED, [id], func(msg: Dictionary) -> bool: return _fits(msg, id, [id]))


## Quest Step Completed for an actor's scripts: once as the step is completed (`over`; one naming no step:
## at each step's change, also of one entered), not again at every later change of the quests (Azmodan's fire gates,
## opened by his death, were shut by the step after). Ours: a step over before the script could hear of it
## (the world built since, its range begun since) is told once too, and shuts no door that stands open.
func _tell_step_over(id: float, over: Dictionary, entered: Dictionary, step_done: Callable) -> void:
	var told: Array = actors[id].get_or_add("steps_told", [])
	var known := func(msg: Dictionary) -> bool: return told.any(func(m: Dictionary) -> bool: return is_same(m, msg))
	var now := func(msg: Dictionary) -> bool:
		var named := _quest_named(msg)
		var fits: bool = not over.is_empty() or not entered.is_empty()
		if not named.is_empty():
			var step := ""
			for f: Dictionary in msg["filters"]:
				if int(f["kind"]) == FILTER_STRING_HASH:
					step = String(f["text"]).to_lower()
			if not step.is_empty():  # (told already when a handler of this change moved the quest on)
				fits = over.has(named + "|" + step) and not known.call(msg)
			else:
				fits = entered.has(named) or over.keys().any(func(k: String) -> bool: return k.begins_with(named + "|"))
		if fits and not known.call(msg):
			told.append(msg)
		return fits
	var before := telling_past
	telling_past = false
	_fire(id, EV_STEP_COMPLETED, [0.0, 0.0, PLAYER], now)
	telling_past = true
	_fire(id, EV_STEP_COMPLETED, [0.0, 0.0, PLAYER], func(msg: Dictionary) -> bool:
		if known.call(msg) or not step_done.call(msg):
			return false
		told.append(msg)
		return true)
	telling_past = before


## Runs the handlers of an actor's scripts that answer an event (and whose filters fit `check`), `args`
## the event's parameters in its filters' order.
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
			if _heard_out(id, msg):
				continue
			_run(v["vm"], String(msg["handler"]), [id, 0.0] + args, "%s %s" % [a["name"], path.get_file().get_basename()])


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
		piece.remove_meta("go_anim")
		piece.set_meta("go_to", _position(node))
		p["sent"] = true


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.y - b.y).length()


## The actor whose script runs now (its own number, the handler's first argument), null outside one.
var script_self: Variant = null


func _run(vm: Lua, handler: String, args: Array, label: String, of: Array = []) -> void:
	var fn: Variant = vm.globals.get_value(handler)
	if fn == null:
		return
	handlers_running += 1
	var th: Lua.LuaThread = vm.start(fn, args, label)
	th.set_meta("label", label)
	if not of.is_empty():
		th.set_meta("of", of)  # a conductor's sequence: [conductor, phase, sequence] (_cut_sequences)
	var before: Variant = script_self
	script_self = args[0] if not args.is_empty() else null
	th.set_meta("self", script_self)
	entered_handler = handler.begins_with("On_Trigger_On_Actor_Entered")
	var past := telling_past
	_resume(vm, th)
	handlers_running -= 1
	th.set_meta("past", telling_past)
	telling_past = past
	script_self = before
	entered_handler = false
	if handler == "OnGizmoCanOperate" and th.suspended == null and not th.results.is_empty() and is_same(th.results[0], false):
		refused = true
	_after(vm, th)
	_handlers_done()


## A callout a trigger plays as the hero walks in (Player_EnteredGame_Callout's greeting in New
## Tristram) is said once a game: the game keeps its triggers for the game, we build the world
## again at each entry (ours). Cleared when a hero is loaded (main.gd).
var said_this_game := {}
var entered_handler := false


const QUEUE_WAIT_MS := 20000  # the longest a script waits for an actor's queued walk (ours)
var running: Lua.LuaThread = null  # the script part that runs now (_resume)


func _after(vm: Lua, th: Lua.LuaThread) -> void:
	if th.has_meta("moves"):
		var to: Array = th.get_meta("moves")
		th.remove_meta("moves")
		if th.failed != "":
			_note("%s: %s" % [th.name, th.failed])
		if conductors.has(to[0]) and not conductors[to[0]]["stopped"] and int(conductors[to[0]]["phase"]) == int(to[1]):
			handlers_running += 1  # what is told meanwhile is heard by the new phase
			_enter_phase(to[0], to[2])
			handlers_running -= 1
			_handlers_done()
		if not th.has_meta("of") or int(th.get_meta("of")[1]) != 0 or not conductors.has(to[0]) or conductors[to[0]]["stopped"] \
				or (conductors[to[0]]["info"]["phases"] as Array).size() == 1 or th.failed != "":
			return  # a new phase interrupts the sequence that moved to it: it ends at its wait; one of phase 0 goes on
	if th.failed != "":
		_note("%s: %s" % [th.name, th.failed])
		return
	if th.suspended != null:
		var s: Lua.Suspend = th.suspended
		if th.has_meta("of") and _phase_left(th.get_meta("of")):
			# another sequence moved the scene on while this one ran (the event it sent did: Nigel's death at
			# the Scoundrel's farm): interrupted too, as those that waited then (_cut_sequences)
			_interrupted(th.get_meta("of"))
			return
		if s.reason == "world" and not _outlives_warp(th):
			s.seconds = 0.0  # (it ends as the world is left: its next lines before that, _take_way waits two frames)
		threads.append({"thread": th, "vm": vm, "until": Time.get_ticks_msec() + int(s.seconds * 1000.0),
				"wait": s.reason})


var warp_to := ""  # the world a script sends the hero to (PlayerWarpToWorld)

## Whether a script that sends the hero to `warp_to` goes on there: a scene of another world (_scenes_kept).
func _outlives_warp(th: Lua.LuaThread) -> bool:
	if not th.has_meta("of") or not conductors.has(th.get_meta("of")[0]):
		return false
	return String(conductors[th.get_meta("of")[0]]["home"]).to_lower() != warp_to.to_lower()


## The hero is where a script sent him, with no world built (another place of the same one, or none).
func warp_done() -> void:
	_release("world")


## The spawners are looked at SPAWN_LOOK_MS apart, not every frame (ours).
const SPAWN_LOOK_MS := 100
## Everyone in the world is looked at (who appears or is activated as the hero comes near: _appear, _activate)
## once in LOOK_PASS seconds, some each frame (ours): the bog's 7300 at once held every sixth frame for 12 ms.
## All at once, in their order, as the hero is suddenly elsewhere (LOOK_JUMP since the last frame) or a boss's fight begins.
const LOOK_PASS := 0.2
const LOOK_JUMP := 20.0  # game units
var look_hero := Vector3.INF
var look_fight := false
var look_ids: Array = []
var look_next := 0
## Those there is something to look for at: with scripts of their own or a quest range (_appear_of and _activate_of pass
## over all others, most of a world), in the actors' order.
var lookers := {}
var lookers_known := false  # false: a world was just built, all its actors are to be gone through


func _note_looker(id: float) -> void:
	var a: Dictionary = actors[id]
	if not (a.get("hosts", []) as Array).is_empty() or not String(a.get("range", "")).is_empty():
		lookers[id] = true


func _all_lookers() -> Array:
	if not lookers_known:
		lookers_known = true
		lookers.clear()
		for id: float in actors:
			_note_looker(id)
	return lookers.keys()


func _look_at_some(delta: float) -> void:
	if look_next >= look_ids.size():
		look_ids = _all_lookers()
		look_next = 0
	var at := _position(PLAYER)
	var fight: bool = main.call("boss_encounter_running")
	if at.distance_to(look_hero) > LOOK_JUMP or fight and not look_fight:
		look_ids = _all_lookers()
		look_next = 0
		delta = LOOK_PASS
	look_hero = at
	look_fight = fight
	var some := look_ids.slice(look_next, look_next + maxi(ceili(look_ids.size() * delta / LOOK_PASS), 1))
	look_next += some.size()
	_appear_of(some)
	_activate_of(some, false)
	_tell_begun()


var spawn_look_at := 0


var slain_due := 0  # when the events' steps are next asked for a monster killed too early (Quests.pass_slain)


## Whether a monster of this kind lives in the world or waits in it, a spawner's to come as well.
func _lives(actor: String) -> bool:
	for id: float in actors:
		var a: Dictionary = actors[id]
		if not bool(a["alive"]) or a.get("deleted", false):
			continue
		if String(a["actor"]) == actor or spawners.has(id) and not _ran_out(id) and _may_put_out(a, actor):
			return true
	return (main.world_actors as Array).any(func(p: Variant) -> bool:
		return is_instance_valid(p) and String(p.get_meta("actor", "")) == actor and p.get_meta("creature", false) \
				and not p.get_meta("dead", false))


func _process(_delta: float) -> void:
	if main == null or g == null:
		return
	var now := Time.get_ticks_msec()
	if not timed.is_empty():
		_timed_tick(now)
	_conductor_beats(now)
	callouts.tick(now)
	if now >= slain_due and quests != null:
		slain_due = now + 1000
		if not (quests.slain as Dictionary).is_empty():
			quests.pass_slain(now, _lives)
		if not groups_dead.is_empty() and (main.talk == null or String(main.talk.get("current")) == ""):
			quests.pass_dead_groups(now, _group_over)
	_step_queues()
	gates.step(now)
	_step_node_paths()
	for t: Dictionary in threads.duplicate():
		if t.has("cut"):
			continue  # its phase was left by one resumed just before it
		var waiting_talk: bool = t["wait"] == "conversation" and main.talk != null and String(main.talk.get("current")) != ""
		if String(t["wait"]).begins_with("queue|"):  # an actor's queued walk (Leah to the gate first)
			var qid := String(t["wait"]).get_slice("|", 1).to_float()
			var walker := _piece(qid)
			if ((walker != null and walker.has_meta("go_to")) or queues.has(qid)) and now < int(t["until"]) + QUEUE_WAIT_MS:
				continue
		if now >= int(t["until"]) and not waiting_talk:
			threads.erase(t)
			var vm: Lua = t["vm"]
			var of_self: Lua.LuaThread = t["thread"]
			script_self = of_self.get_meta("self") if of_self.has_meta("self") else null
			telling_past = of_self.get_meta("past", false)
			_resume(vm, t["thread"], [])
			of_self.set_meta("past", telling_past)
			telling_past = false
			script_self = null
			_after(vm, t["thread"])
			_handlers_done()
			var th: Lua.LuaThread = t["thread"]
			if th.has_meta("of") and th.suspended == null and conductors.has(th.get_meta("of")[0]):
				_phase_done(String(th.get_meta("of")[0]), int(th.get_meta("of")[1]))
	var hero: Node3D = main.walker
	if hero == null or not is_instance_valid(hero):
		return
	# where the hero was when the triggers were last looked at: a thin one is not stepped over in a slow frame
	hero_from = hero_was if hero_was.distance_to(hero.position) < CROSS_MOST else hero.position
	hero_was = hero.position
	for w: Array in watched:
		if now < int(w[5]):
			continue  # far from the hero: not looked at again before the hero could be there
		var id: float = w[0]
		if not _active(id) or (not actors[id]["alive"] and _piece(id) != null and _piece(id).get_meta("creature", false)):
			continue  # (the dead say and do nothing more of their own; their death is told: tell)
		if w[4] == null:  # its place is not there yet
			var places := _centres(id, w[3])
			if places.is_empty():
				w[5] = now + 1000
				continue
			w[4] = places[0]
		var centre: float = w[4]
		if not actors.has(centre) or (centre != id and not _active(centre)):
			continue
		var a: Dictionary = actors[id]
		var path: String = w[1]
		var msg: Dictionary = w[3]
		if w.size() < 7:  # worked out once (a town watches hundreds): key, label, reach, event, beat, actor filter
			w.append("%d|%s|%d|%d" % [int(id), path, int(w[2]), int(centre)])
			w.append("%s %s" % [a["name"], path.get_file().get_basename()])
			w.append(_reach(actors[centre], msg))
			w.append(int(msg["event"]))
			var beat := 1000
			for f: Dictionary in msg["filters"]:
				if int(f["kind"]) == FILTER_INTERVAL and int(f["value"]) > 0:
					beat = int(f["value"]) * 1000 / 60
			w.append(beat)
			var want_of := _actor_filter(msg)
			if want_of < 0 and int(msg["event"]) in [EV_TRIGGER_ENTERED, EV_TRIGGER_EXITED, EV_TRIGGER_PULSE]:
				want_of = int((actors[centre]["marker"] as Dictionary).get("tags", {}).get(TAG_TRIGGERED_BY, -1))
				want_of = want_of if want_of > 0 else -1
			w.append(want_of)
		var ev: int = w[9]
		var key: String = w[6]
		var label: String = w[7]
		if ev == EV_HEART_BEAT:
			var v := _vm(path)
			var every: int = w[10]
			if now >= int(beats.get(key, 0)):
				beats[key] = now + every
				if not _heard_out(id, msg):
					_run(v["vm"], String(msg["handler"]), [id, 0.0, 0.0], label)
			continue
		var at := _position(centre)
		var reach: float = w[8]
		var want: int = w[11]
		if want < 0 and not inside.has(key):  # the hero far off: next look when it could have come (ours)
			var gap := Vector2(hero.position.x - at.x, hero.position.y - at.y).length() - reach
			if gap > WATCH_SLACK:
				w[5] = now + mini(int((gap - WATCH_SLACK) / WATCH_SPEED * 1000.0), WATCH_MOST_MS)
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
		# (a range counts as far up and down too: Alaric, heard 300 away, stands far below his key boxes)
		var high := maxf(TRIGGER_HIGH, reach) if ev == EV_IN_RANGE else TRIGGER_HIGH
		var now_in := d <= reach and absf(body.position.z - at.z) < high \
				and (ev == EV_IN_RANGE or _in_trigger(centre, body.position)) \
				or body == hero and ev != EV_IN_RANGE and _crossed(centre, hero_from, hero.position)
		var was_in := inside.has(key)
		if ev == EV_TRIGGER_PULSE:
			if now_in and now >= int(beats.get(key, 0)):
				beats[key] = now + PULSE_MS
				if not _heard_out(id, msg):
					_run(v["vm"], String(msg["handler"]), [id, 0.0, centre, _table([who])], label)
			continue
		if now_in and not was_in:
			inside[key] = true
			if ev != EV_TRIGGER_EXITED and not _heard_out(id, msg):
				_run(v["vm"], String(msg["handler"]), [id, 0.0, centre, who, reach], label)
		elif not now_in and was_in:
			inside.erase(key)
			if ev == EV_TRIGGER_EXITED and not _heard_out(id, msg):
				_run(v["vm"], String(msg["handler"]), [id, 0.0, centre, who], label)
	for id: float in fading.keys():  # queued fades: when the walk is done, or its time is up
		var a: Dictionary = actors.get(id, {})
		if not a.has("delete_at"):
			fading.erase(id)
		elif not a["deleted"]:
			var piece: Node3D = _piece(id)
			if now >= int(a["delete_at"]) or piece == null or not piece.has_meta("go_to"):
				a.erase("delete_at")
				_delete(id)
				apply_ranges()
	_conductor_triggers(hero)
	for tg: Array in trigger_goals.duplicate():
		if _crossed(tg[0], hero_from, hero.position):
			if not String(tg[2]).is_empty() and not _escort_near(String(tg[2]), hero.position):
				continue  # the one escorted is not with the hero: the trigger does not count yet
			_note("entered " + String(tg[1]))
			trigger_goals.erase(tg)
			quests.happened("trigger", String(tg[1]))
	_look_at_some(_delta)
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
	var box := _box_of(a)
	if box != Vector3.ZERO:
		return Vector2(box.x, box.y).length()  # as far as its corners
	var tags: Dictionary = a["marker"].get("tags", {})
	if tags.has(TAG_RADIUS) and float(tags[TAG_RADIUS]) > 0.0:
		return float(tags[TAG_RADIUS])
	if tags.has(TAG_BOX_X) or tags.has(TAG_BOX_Y):
		return maxf(float(tags.get(TAG_BOX_X, 0.0)), float(tags.get(TAG_BOX_Y, 0.0)))
	return TRIGGER_REACH


const WORLD_AWAY := Vector3(1e7, 1e7, 0.0)  # an actor in another world: farther than anything here


func _position(id: float) -> Vector3:
	if id == PLAYER:
		return main.walker.position if main.walker != null else Vector3.ZERO
	var a: Dictionary = actors.get(id, {})
	if a.is_empty():
		return Vector3.ZERO
	var piece: Node3D = a["piece"] if is_instance_valid(a["piece"]) else null
	if piece != null and is_instance_valid(piece):
		return piece.position
	if a.get("away", false):
		return WORLD_AWAY
	return a["marker"].get("position", Vector3.ZERO)


# --- what the world tells the scripts ---

## A conversation ended: the quests hear it; the scripts of its NPCs (and of filters naming it) too.
## A conversation began: the scripts of its NPCs (and of filters naming it) hear it.
func conversation_started(conversation: String) -> void:
	_conversation_event(conversation, EV_CONV_STARTED, _spoken_to())


func conversation_played(conversation: String) -> void:
	var with := _spoken_to()  # (a scene the quest starts now may begin the next talk)
	quests.happened("conversation", conversation)
	_conversation_event(conversation, EV_CONV_FINISHED, with)


## Whose the conversation told of is: the actor spoken to, or who was to say one too far off to be heard; -1
## none (the hero's own words).
var unheard_by: Variant = null
func _spoken_to() -> float:
	if unheard_by is float:
		return unheard_by
	var with: Variant = main.talk.get("listener")
	return float((with as Node3D).get_meta("script_id", -1.0)) if is_instance_valid(with) and with != main.walker else -1.0


## The live actor nearest the hero that says a conversation (its SNO handle) first, -1 none.
func _npc_of(handle: int) -> float:
	var info: Dictionary = g.call("conversation_info", "Conversation" + char(92) + String(g.call("sno_name", 12, handle)) + ".cnv")
	var npcs: Array = info.get("npcs", [])
	var best := -1.0
	if npcs.is_empty() or String(npcs[0]).is_empty():
		return best
	for id: float in _actors_of(_sno_of(String(npcs[0]))):
		if _there(id) and (best < 0.0 or _position(id).distance_to(_position(PLAYER)) < _position(best).distance_to(_position(PLAYER))):
			best = id
	return best


func _conversation_event(conversation: String, event: int, spoken_to: float) -> void:
	var handle := int(g.call("sno_handle", 12, conversation.get_file().get_basename()))
	if event == EV_CONV_FINISHED:
		talks_done[handle] = true
	var info: Dictionary = g.call("conversation_info", conversation)
	var npcs: Array = info.get("npcs", [])
	var said_by := _npc_of(handle)
	var nobodys: bool = npcs.is_empty() or String(npcs[0]).is_empty()
	if nobodys:  # its file names no one: who was spoken to (the stranger of the crater)
		said_by = spoken_to
	for id: float in actors.keys():
		var a: Dictionary = actors[id]
		if (a["hosts"].is_empty() and not a.has("conductor")) or not _active(id):
			continue
		var is_npc: bool = id == said_by if nobodys else String(npcs[0]) == a["actor"]
		var scene: Dictionary = conductors.get(String(a.get("conductor", "")), {})
		var vm: Lua = scene.get("vm")
		var host := float(scene.get("proxy", id))  # (whose links a scene's names go by)
		_fire(id, event, [id if is_npc else said_by, PLAYER, conversation.get_file().get_basename()], func(msg: Dictionary) -> bool:
			var filters: Array = msg["filters"]
			for f: Dictionary in filters:
				if int(f["kind"]) == FILTER_CONVERSATION:
					return int(f["value"]) == handle
			# none named: any the actor of the first filter says (the stranger of the crater, linked to by that
			# name), any at all when that names nobody
			var kind := int(filters[0]["kind"]) if not filters.is_empty() else 0
			if kind == FILTER_SELF and a.has("conductor"):  # a scene's own actor: its proxy
				return said_by >= 0.0 and said_by == host
			if is_npc or kind == FILTER_SELF:
				return is_npc and (kind in [0, FILTER_SELF] or _param_fits(filters[0], host, id, vm))
			if kind == 0:
				return a.has("conductor")
			return said_by >= 0.0 and _param_fits(filters[0], host, said_by, vm))


## A thing that is no monster died: broken by the hero (`by` PLAYER) or killed by a script (-1). It is a
## death like another to the scripts (the crypt's sealed door: its way on opens) and to a quest naming it.
func broke(piece: Node3D, by: float) -> void:
	if g == null or piece.has_meta("told_dead"):
		return
	piece.set_meta("told_dead", true)
	var id := float(piece.get_meta("script_id", -1.0))
	if actors.has(id):
		actors[id]["alive"] = false
		_release("killed|%s" % id)
	told_actor = String(piece.get_meta("actor", ""))
	quests.happened("monster", told_actor)
	tell(EV_ACTOR_KILLED, [id, by])
	if actors.has(id):
		_leaves_groups(actors[id], piece.position, by, true, spawners.has(id))


## A monster died: its kill, its group's when the group has none left, and the scripts. An illusion
## (a monster's copy, meta "illusion") counts for no quest, as the game leaves out victims with
## Illusion set. Not done: the game's player-team victims and summoned monsters (Summoned_By_ACDID)
## left out of Kill Monster From Group, untargetable ones out of Kill Any Monster In Level Area.
func killed(piece: Node3D) -> void:
	var actor := String(piece.get_meta("actor", ""))
	var by_none := bool(piece.get_meta("nobodys_kill", false))  # (main.gd kill_all_foes)
	var counts := not bool(piece.get_meta("illusion", false)) and not by_none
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
	var id := float(piece.get_meta("script_id", -1.0))
	var a: Dictionary = actors.get(id, {})
	if not a.is_empty():
		a["alive"] = false
	told_actor = actor
	tell(EV_ACTOR_KILLED, [id, -1.0 if by_none else PLAYER])
	if not a.is_empty():
		_leaves_groups(a, piece.position, PLAYER)


## A power's script took a monster away (ActorDelete, braki2 _opis_actor_delete): no death is told, but a
## quest counts its kind, and it leaves its groups, one with no other living member is killed (by none).
func removed(piece: Node3D) -> void:
	if not bool(piece.get_meta("illusion", false)):
		quests.happened("monster", String(piece.get_meta("actor", "")))
		var area := String(main.call("area_at", piece.position))
		for la: String in [area, _area_parent(area)] if not area.is_empty() else []:
			if not la.is_empty():
				quests.happened("monster_in_area", la)
	var a: Dictionary = actors.get(float(piece.get_meta("script_id", -1.0)), {})
	if a.is_empty():
		return
	a["alive"] = false
	a["deleted"] = true
	_leaves_groups(a, piece.position, -1.0)


## A power turned `old` into an `actor` (spell_effects.gd turn): the new one stands in its place and in its
## groups, the old one is off them without a death. Null when it cannot be put out.
func turned_into(old: Node3D, actor: String) -> Node3D:
	var id := adopt_piece(old, false)
	var a: Dictionary = actors[id]
	if not a["alive"] or a["deleted"]:
		return null
	var nid := _spawn_actor(actor, old.position, {"position": old.position, "tags": {}},
			[group_of(a), group_of(a, TAG_SECONDARY_GROUP)], old, id)
	if nid < 0.0:
		return null
	for sp: Variant in spawners:  # it takes the old one's place among its spawner's
		if actors.has(sp) and (actors[sp].get("put_out", []) as Array).has(id):
			actors[sp]["put_out"][(actors[sp]["put_out"] as Array).find(id)] = nid
	a["alive"] = false
	a["deleted"] = true
	_leaves_groups(a, old.position, -1.0, false, false)
	return actors[nid]["piece"]


## A group as Group Killed tells it to the handlers: by its name (braki2 _opis_act1_script_calls 3; a
## cursed chest's scene compares it with its waves' before it calls the next one), looked for among the
## quests' and the running conductors' texts; its hash when none names it.
func _group_said(gh: int) -> Variant:
	var name := _group_name(gh)
	if name.is_empty():
		for cn: String in conductors:
			for text: String in _words_of("con|" + cn, (conductors[cn]["info"] as Dictionary).get("chunk", {})).values():
				if hash33_ci(text) == gh:
					return text
	return float(gh) if name.is_empty() else name


## The members of a group there now: not the dead, nor a spawner that has put out all it may, which dies
## of it (braki2 _opis_act1_script_calls 5: the church's blood door waits for its room's to be gone).
func _in_group(gh: int) -> Array:
	return (by_group.get(gh, []) as Array).filter(func(id: float) -> bool:
		return actors[id]["alive"] and not actors[id]["deleted"] and not actors[id].get("left_out", false) and not _ran_out(id))


## Whether the group of this name was killed and nothing of it is left or still to come.
func _group_over(group: String) -> bool:
	var gh := hash33_ci(group)
	return groups_dead.has(gh) and not (by_group.get(gh, []) as Array).is_empty() and _in_group(gh).is_empty()


## Whether a spawner has put out all its limit lets it: it dies of that. One with no limit never does.
func _ran_out(id: float) -> bool:
	if not spawners.has(id):
		return false
	var a: Dictionary = actors[id]
	var limit := int((a["marker"] as Dictionary).get("tags", {}).get(TAG_MAX_GENERATED, 0))
	var put := int(spawned_count.get(id, 0))
	if limit <= 0 or put < limit:
		return false
	# what a script put out there is not of its count, but it puts out no other then (ours): with one of
	# those in the way of its own last it is gone once none of them lives
	return put - int(a.get("script_put", 0)) >= limit or not (a.get("put_out", []) as Array).any(
			func(o: float) -> bool: return actors.has(o) and actors[o]["alive"] and not actors[o]["deleted"])


## Whether an actor of a group that is no monster still counts in it: a thing that stands, a spawner not yet
## spent or killed (braki2 _opis_act1_script_calls 5: any actor type counts, a spawner until it dies).
func _thing_left(id: float) -> bool:
	var a: Dictionary = actors[id]
	if not a["alive"] or a["deleted"] or a.get("hidden", false) or not _active(id):
		return false
	if spawners.has(id):
		return not _ran_out(id)
	return is_instance_valid(a["piece"]) and not a["piece"].get_meta("broken", false)  # (broken on an earlier visit too)


## `a`, which stood `at` a place, is out of its groups: one with nobody left is killed, `by` whom.
## `thing`: it is no monster (a spawner, something broken), and the group's other things count too.
## Not `again`: a group told killed, that nobody has joined since, is not told once more (the barrel
## broken after its foes). A spawner's own kill tells it: a chest's last wave may die before its spawners.
func _leaves_groups(a: Dictionary, at: Vector3, by: float, thing := false, again := true, taken := false) -> void:
	for gh: int in a.get("groups", []):
		if gh == 0 or gh == -1:
			continue  # (a group tag naming none)
		var left := false
		for other: float in by_group.get(gh, []):
			if actors[other].get("deleted", false) or actors[other].get("left_out", false):
				continue
			if actors[other]["alive"] and (actors[other].get("spawned", false) or _placed_foe(other)):
				left = true
			elif thing and (_thing_left(other) or taken and actors[other]["alive"] and _active(other) and not _ran_out(other)):
				left = true  # (`taken` by a script: a disabled thing is there too, the next Cain of the bridge)
			elif spawners.has(other) and actors[other]["alive"] and not actors[other].get("limitless", false) and int(spawned_count.get(other, 0)) < _most(other) \
					and (_active(other) or _position(other).distance_to(at) <= WAVE_REACH):
				# (ours: one that never ends holds no group back, its living creatures do)
				left = true  # a spawner of the group still has monsters to put out (an idle one too, near
				# the kill: the gate's waves start a moment after its first crawlers, which may die before)
		if not left and (again or not groups_told.has(gh)):
			groups_told[gh] = true
			var name := _group_name(gh)
			if not name.is_empty():
				quests.happened("group", name)
			_note("group %d killed" % gh)
			for other: float in by_group.get(gh, []):
				if spawners.has(other) and main != null:
					var used: Dictionary = main.get("used_things")
					var kept := String(used.get(_wave_key(other), ""))
					if not kept.is_empty() and not kept.begins_with("gone|"):
						used[_wave_key(other)] = "gone|" + kept
			groups_dead[gh] = true
			if handlers_running > 0:
				told_after.append(_tell_group_killed.bind(gh, by))
			else:
				_tell_group_killed(gh, by)


## The scripts hear of a group killed. By a script itself: once that one has run (it kills the Jar of Souls'
## spawners, then locks the jar, and the scene's part that hears of the group unlocks it).
var handlers_running := 0  # script handlers now under way, one within another
var told_after: Array[Callable] = []


func _tell_group_killed(gh: int, by: float) -> void:
	var said: Variant = _group_said(gh)
	for other: float in actors.keys():
		_fire(other, EV_GROUP_KILLED, [said, by], func(msg: Dictionary) -> bool:
			for f: Dictionary in msg["filters"]:
				if int(f["kind"]) == FILTER_GROUP:
					return _signed(int(f["value"])) == gh
			return true)


## Runs a script's thread on; what was put off till no script runs is told by _handlers_done after it.
func _resume(vm: Lua, th: Lua.LuaThread, args: Array = []) -> void:
	handlers_running += 1
	var outer := running
	running = th
	vm.resume(th, args)
	running = outer
	handlers_running -= 1


func _handlers_done() -> void:
	while handlers_running == 0 and not told_after.is_empty():
		(told_after.pop_front() as Callable).call()


## Whether an actor is a monster the world was built with, there now (the Templar's captors). A disabled one is
## there too, and holds its group up (the crystals' waves come one by one).
func _placed_foe(id: float) -> bool:
	return _active(id) and _monster_here(id)


func _monster_here(id: float) -> bool:
	var a: Dictionary = actors[id]
	return not a.get("spawned", false) and is_instance_valid(a["piece"]) and bool(main._foe(a["piece"]))


## Objective 14 (Kill Monster From Group): each group of the dead (its marker's primary and secondary
## group, the groups it was spawned into) by name, once.
func _group_members_killed(piece: Node3D) -> void:
	var told := {}
	for gh: int in group_hashes(piece):
		var name := _group_name(gh)
		if not name.is_empty() and not told.has(name.to_lower()):
			told[name.to_lower()] = true
			quests.happened("group_member", name)


## The groups an actor belongs to (its marker's, those it was spawned into), by their names' hashes.
func group_hashes(piece: Node3D) -> Array:
	if not piece.has_meta("script_id") or not actors.has(float(piece.get_meta("script_id"))):
		return []
	var a: Dictionary = actors[float(piece.get_meta("script_id"))]
	var hashes: Array = (a.get("groups", []) as Array).duplicate()
	if not a.get("spawned", false):  # (one put out has its spawner's marker, and was given its groups)
		for gh: int in _groups_given(a):
			if not hashes.has(gh):
				hashes.append(gh)
	return hashes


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


## Whether a script or a scene listens now for the use of this very gizmo (event 21 naming it, not any).
func awaits_use(piece: Node3D) -> bool:
	if g == null:
		return false
	var params := [float(piece.get_meta("script_id", -1.0)), PLAYER]
	told_actor = String(piece.get_meta("actor", ""))
	var named := func(msg: Dictionary) -> bool:
		var filters: Array = msg["filters"]
		return int(msg["event"]) == EV_GIZMO and not filters.is_empty() and int(filters[0]["kind"]) in \
				[FILTER_SELF, FILTER_ACTOR, FILTER_STRING_HASH, FILTER_GROUP, FILTER_GROUP_2, FILTER_LINKED, FILTER_LINK_GROUP]
	for h: Array in hears.get(EV_GIZMO, []):
		if not actors.has(h[0]) or not _active(h[0]) or (actors[h[0]].get("heard_once", []) as Array).any(
				func(m: Dictionary) -> bool: return is_same(m, h[2])):
			continue  # out of its quests' range, or a message heard once already
		if named.call(h[2]) and _fits(h[2], h[0], params):
			return true
	for c: Dictionary in conductors.values():
		if c["stopped"]:
			continue
		for l: Dictionary in (c["global"] as Array) + (c["listen"] as Array):
			if named.call(l["msg"]) and _fits(l["msg"], float(c["proxy"]), params, c["vm"]):
				return true
	return false


## The hero used a gizmo (a door, a lever).
func operated(piece: Node3D) -> void:
	main.call("quest_actor", piece, false, "")
	var actor := String(piece.get_meta("actor", ""))
	quests.happened("actor", actor)
	told_actor = actor
	tell(EV_GIZMO, [float(piece.get_meta("script_id", -1.0)), PLAYER])


## A gizmo is about to be used, by the hero or (`by` none) a script: event 22 is sent first, and a
## script that answers false stops it (braki2 _opis_act1_script_calls 4). The Drowned Temple's sword
## piece is given on it. A scene's sequences have no answer.
func may_operate(piece: Node3D, by: Variant = PLAYER) -> bool:
	if g == null or not piece.has_meta("script_id"):
		return true
	var id := float(piece.get_meta("script_id"))
	told_actor = String(piece.get_meta("actor", ""))
	refused = false
	tell(EV_CAN_OPERATE, [id, by])
	return not refused


var refused := false  # a script answered Gizmo Can Operate with false


## A script used a gizmo: told as the hero's use is (event 21, braki2 _opis_act1_script_calls 4), by
## whoever it names, else by nobody; the quests hear of it only when it names someone.
func _operated_by(id: Variant, piece: Variant, by: Variant) -> void:
	if not is_instance_valid(piece) or not id is float or not actors.has(id):
		return
	main.call("quest_actor", piece, false, "")
	told_actor = String((piece as Node3D).get_meta("actor", ""))
	if by is float:
		quests.happened("actor", told_actor)
	tell(EV_GIZMO, [id, by])


## A door stands fully open (main: its opening animation done).
func door_opened(piece: Node3D) -> void:
	told_actor = String(piece.get_meta("actor", ""))
	tell(EV_DOOR_OPENED, [float(piece.get_meta("script_id", -1.0))])


## A gate stands fully open (gates.gd).
func gate_opened(id: float) -> void:
	_note("gate %s open" % _shown(id))
	told_actor = String(actors[id]["name"]) if actors.has(id) else ""
	tell(EV_GATE_OPENED, [id])


## Someone came onto a pressure plate or left it (gates.gd). A plate for one time is gone once a script of
## its own heard of it.
func plate_told(id: float, event: int, who: float) -> void:
	var a: Dictionary = actors[id]
	_note("plate %s: %s %s" % [_shown(id), "entered by" if event == EV_TRIGGER_ENTERED else "left by", _shown(who)])
	if who != PLAYER:  # (the hero, and a kind of actor a message names, are told of as at any trigger: `watched`)
		_fire(id, event, [id, who], func(msg: Dictionary) -> bool:
			return (msg["filters"] as Array).all(func(f: Dictionary) -> bool: return int(f["kind"]) in [0, FILTER_SELF]))
	var own: Dictionary = (g.call("actor_info", String(a["actor"])) as Dictionary).get("tags", {})
	var once := int((a["marker"].get("tags", {}) as Dictionary).get(Gates.TAG_PLATE_ONCE, own.get(Gates.ACTOR_TAG_PLATE_ONCE, 0)))
	if once != 0 and (a["hosts"] as Array).any(func(path: String) -> bool:
			return (_vm(path).get("messages", []) as Array).any(func(m: Dictionary) -> bool: return int(m["event"]) == event)):
		await get_tree().create_timer(0.25).timeout  # (once that script had its turn; ours)
		if actors.has(id) and is_same(actors[id], a):
			hydra.get_value("ActorDelete").call([id])


## Adventure Mode's bounties under way: the scenes their quests name (StartBountyConductors), those not
## running nor over. They belong to no world, and run while the hero is in the act (ours: begun again as he
## comes back to it).
func start_bounty_scenes() -> void:
	for info: Dictionary in main.call("_open_bounty_infos"):
		var name := String(info.get("bounty_conductor", "")).get_file().get_basename()
		var act := int(info.get("bounty_act", -1))
		if (act / 100 if act >= 100 else act) != int(main.call("_hero_act")):
			continue  # (another act's: as the hero comes there)
		if name.is_empty() or conductors.has(name) or conductors_done.has(name):
			continue
		start_conductor(name, _position(PLAYER))
		if conductors.has(name):
			conductors[name]["home"] = ""


## The doors a world is built with open: always (Gizmo Door Open), or at this point of the story (Gizmo
## Door Open On Quest Range: New Tristram's gates once its attack is over).
func _open_doors() -> void:
	for id: float in actors:
		var a: Dictionary = actors[id]
		var tags: Dictionary = a["marker"].get("tags", {})
		if a["piece"] == null or not (tags.has(TAG_DOOR_OPEN) or tags.has(TAG_DOOR_OPEN_RANGE)):
			continue
		var open := int(tags.get(TAG_DOOR_OPEN, 0)) != 0
		var sno := _signed(int(tags.get(TAG_DOOR_OPEN_RANGE, -1)))
		if not open and sno > 0:
			var range_name := String(g.call("sno_name", QUEST_RANGE_GROUP, sno))
			open = not range_name.is_empty() and quests.range_active("QuestRange" + char(92) + range_name + ".qsr")
		if open:
			_note("%s stands open" % a["name"])
			main.call("open_settled", _piece(id))


## An actor's own script (its actor's tag Script), "" none. The hired follower's and the hero's (Hireling,
## PlayerCallouts: talk only) are run by callouts.gd: they are put out by adopt_piece, or not at all.
var _own_scripts := {}  # actor path -> script path
func _own_script(actor: String) -> String:
	if actor.is_empty() or g == null:
		return ""
	if not _own_scripts.has(actor):
		var sno := int(((g.call("actor_info", actor) as Dictionary).get("sno_tags", {}) as Dictionary).get(TAG_ACTOR_SCRIPT, -1)) \
				if bool(g.call("has", actor)) else -1
		var name := String(g.call("sno_name", 35, sno)) if sno > 0 else ""
		var path := "Script\\" + name + ".scr"
		_own_scripts[actor] = path if not name.is_empty() and not _vm(path).is_empty() else ""
	return _own_scripts[actor]


## What an actor's scripts listen for: the told events are put among `hears`, the place and time ones given
## back, for _places_of.
func _listens(id: float) -> Array:
	var out := []
	for path: String in actors[id]["hosts"]:
		var messages: Array = _vm(path).get("messages", [])
		for mi in messages.size():
			var event := int(messages[mi]["event"])
			if event in PLACE_EVENTS:
				out.append([id, path, mi, messages[mi]])
			elif event in TOLD_EVENTS:
				(hears.get_or_add(event, []) as Array).append([id, path, messages[mi]])
	return out


## The places the watched messages are about, one entry for each: [id, script path, message index,
## message, place (null: not there yet), when it is looked at next, then what _process works out once].
func _place_watched() -> void:
	watched = _places_of(watched)


func _places_of(messages: Array) -> Array:
	var out := []
	for w: Array in messages:
		var own: bool = int(w[3]["event"]) == EV_HEART_BEAT
		var places := [w[0]] if own else _centres(w[0], w[3])
		if places.is_empty():
			places = [null]
		for place: Variant in places:
			out.append([w[0], w[1], w[2], w[3], place, 0])
	return out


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


## Whether a quest's float or event conversation (kinds 12, 13) is said by a script of this world or a
## scene that runs: not had by a click then, which would leave out what the script does with it (Leah at
## Old Tristram's gate says hers and opens it).
func _script_says(conversation: String) -> bool:
	if not int(conversation_head(conversation)["kind"]) in [12, 13]:
		return false
	var word := conversation.get_file().get_basename().to_lower()
	if not _said_here.has(word):
		_said_here[word] = actors.values().any(func(a: Dictionary) -> bool:
			return (a["hosts"] as Array).any(func(path: String) -> bool:
				return _words_of(path, _vm(path).get("chunk", {})).has(word)))
	return _said_here[word] or conductors.keys().any(func(cn: String) -> bool:
		return not conductors[cn]["stopped"] and _words_of("con|" + cn, conductors[cn]["info"].get("chunk", {})).has(word))


var _said_here := {}  # a conversation -> whether a script of this world's actors holds it
var _words := {}  # script -> the texts its code holds (lower case)


func _words_of(key: String, chunk: Dictionary) -> Dictionary:
	if not _words.has(key):
		var out := {}
		var left: Array = [chunk]
		while not left.is_empty():
			var fn: Dictionary = left.pop_back()
			for k: Variant in fn.get("constants", []):
				if k is String:
					out[(k as String).to_lower()] = k
			left.append_array(fn.get("protos", []))
		_words[key] = out
	return _words[key]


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
				var who := _leads(c)
				if who.is_empty() or _script_says(c):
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
			and not quests.awaits_talk(name):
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
const CALLOUT_KINDS := [3, 4, 5]  # follower banter, follower callout, player callout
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
	if main != null and main.talk != null and Time.get_ticks_msec() < int(main.talk.get("callouts_rest")) \
			and int(conversation_head(c)["kind"]) in CALLOUT_KINDS:
		return false  # none so soon after a conversation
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
	if int(e.get("special_event", -1)) != -1:  # an event flag saved with the hero (SetSpecialEventFlag)
		tests.append([19, func() -> bool: return main != null and bool(main.call("special_event", int(e["special_event"])))])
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
	return int(preload("res://viewer/talk.gd").HERO_CLASSES.get(preload("res://viewer/skills.gd").class_word(choice), -1))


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
		if f.begins_with("item:") and int(g.call("gbid", f.trim_prefix("item:"))) & 0xFFFFFFFF == gbid & 0xFFFFFFFF:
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
		if (goals as Array).has(group_of(a)) \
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
			_fire(id, EV_IN_RANGE, [id, PLAYER, 0.0])


## The primary or the secondary group of an actor: the one a script gave it, else its marker's (0: none).
static func group_of(a: Dictionary, tag := TAG_PRIMARY_GROUP) -> int:
	return int(a.get("primary_group" if tag == TAG_PRIMARY_GROUP else "secondary_group", (a["marker"] as Dictionary).get("tags", {}).get(tag, 0)))


## The groups an actor is of, and what a spawner puts out is: its own now (the worms of the fourth sigil's room, whose deaths are
## the wave's end, are of the group a script gives their spawners).
static func _groups_given(a: Dictionary) -> Array:
	var out := []
	for group: int in [group_of(a), group_of(a, TAG_SECONDARY_GROUP)]:
		if group != 0 and group != -1 and not out.has(group):
			out.append(group)
	return out


## A script gives an actor another primary or secondary group: it is of the one before no more.
func set_group(id: float, tag: int, gh: int) -> void:
	var a: Dictionary = actors[id]
	var before := group_of(a, tag)
	a["primary_group" if tag == TAG_PRIMARY_GROUP else "secondary_group"] = gh
	if before != gh and before != group_of(a, TAG_SECONDARY_GROUP if tag == TAG_PRIMARY_GROUP else TAG_PRIMARY_GROUP):
		(a.get("groups", []) as Array).erase(before)
		(by_group.get(before, []) as Array).erase(id)
		_join_group(id, gh)
		if a.get("alive", false) and not a.get("left_out", false) and (not a.get("hidden", false) or _placed_foe(id)) and _active(id):  # the last one taken out of a
			# group is told as killed, by nobody (the crypt's champion slain before the script takes its
			# spawners out of the wave); a thing taken out leaves the group's other things in it
			_leaves_groups({"groups": [before]}, _position(id), -1.0, not (a.get("spawned", false) or _placed_foe(id)), false)
		return
	_join_group(id, gh)


func _spawn_ready() -> void:
	var hero_at := _position(PLAYER)
	_wake_stalled_scene(hero_at)
	for id: float in spawners:
		var a: Dictionary = actors[id]
		if a.has("ends_at") and a["alive"] and not a["deleted"] and not a.get("disabled", false) \
				and Time.get_ticks_msec() >= int(a["ends_at"]) and _ran_out(id):
			_spawner_death(id)
			continue
		# (one a script switched on does not wait for the hero to come near: the second worms of the fourth sigil)
		# (a disabled one does nothing till a script's ActorEnable: the second ghosts of the coast's prison)
		if not a["alive"] or a.get("disabled", false) or a.get("dormant", false) or not a.get("called", false) and _position(id).distance_to(hero_at) > SPAWN_REACH \
				or not _active(id):
			continue
		var tags: Dictionary = a["marker"].get("tags", {})
		var most := _most(id)
		if int(spawned_count.get(id, 0)) >= most:
			continue
		if a.has("near") and float(a["near"]) > 0.0:  # one a script put out: started once, the hero may leave then
			if _position(id).distance_to(hero_at) > float(a["near"]):
				continue
			a["near"] = 0.0
		if not a.has("spawn_at"):
			a["spawn_at"] = Time.get_ticks_msec() + _ticks(tags, TAG_FIRST_SPAWN_MIN, TAG_FIRST_SPAWN_DELTA)
		if Time.get_ticks_msec() < int(a["spawn_at"]):
			continue
		if _earlier_wave_left(id):
			a["spawn_at"] = Time.get_ticks_msec() + _ticks(tags, TAG_FIRST_SPAWN_MIN, TAG_FIRST_SPAWN_DELTA)
			continue
		if int(a.get("batch", 0)) <= 0:  # so many at a time
			var living := _places_taken(a)
			var at_once := int(tags.get(TAG_MAX_CONCURRENT, 0))
			if at_once <= 0:  # (none named: no limit; ours: of one that never ends, CROWD)
				at_once = CROWD if most >= NO_LIMIT else NO_LIMIT
			var size := _batch_size(tags, most, int(spawned_count.get(id, 0)), at_once, living, randf())
			if size < 0:  # no room for one
				if int(tags.get(TAG_TIME_IS_DELAY, 0)) != 0:  # its time starts anew when a place is free
					a["was_full"] = true
				continue
			if a.get("was_full", false):
				a.erase("was_full")
				a["spawn_at"] = Time.get_ticks_msec() + maxi(_ticks(tags, TAG_NEXT_SPAWN_MIN, TAG_NEXT_SPAWN_DELTA), 250)
				continue
			if size == 0:  # none this time
				a["spawn_at"] = Time.get_ticks_msec() + maxi(_ticks(tags, TAG_NEXT_SPAWN_MIN, TAG_NEXT_SPAWN_DELTA), 250)
				continue
			a["batch"] = size
			if not a.has("pack") or int(tags.get(ACTOR_TAG_ONE_BY_ONE, 0)) == 0:  # (its elites come one at a time: one pack)
				a["pack"] = {}
			var wait := float(main.call("spawner_opens", _piece(id), _ticks(tags, TAG_STAY_OPEN, -1) / 1000.0)) if _piece(id) != null else 0.0
			if wait > 0.0:  # the batch comes at its Opening animation's contact
				a["spawn_at"] = Time.get_ticks_msec() + int(wait * 1000.0)
				continue
		a["batch"] = int(a["batch"]) - 1
		var monster := _spawner_creature(a, tags)
		if monster.is_empty():  # its encounter's conditions do not hold now: looked at again
			a["batch"] = int(a["batch"]) + 1
			a["spawn_at"] = Time.get_ticks_msec() + 1000
			continue
		if not g.call("has", monster):
			spawned_count[id] = most
			_note("%s: no %s to put out" % [a["name"], monster.get_file()])
			if a.has("near"):
				_spawner_gone(id)
			_last_put_out(id)
			continue
		var at := _put_out_place(id, tags)
		spawned_count[id] = int(spawned_count.get(id, 0)) + 1
		a["spawn_at"] = Time.get_ticks_msec() + (0 if int(a.get("batch", 0)) > 0 \
				else maxi(_ticks(tags, TAG_NEXT_SPAWN_MIN, TAG_NEXT_SPAWN_DELTA), 250))
		var nid := _spawn_actor(monster, at, a["marker"], [group_of(a), group_of(a, TAG_SECONDARY_GROUP)], null, id)
		if nid >= 0.0:
			if not a.has("put_out"):
				a["put_out"] = []
			a["put_out"].append(nid)
			var piece := _piece(nid)
			if piece != null:
				main.call("spawner_gives", piece, a["pack"], int(tags.get(TAG_SPAWN_RARITY, 0)),
						int(tags.get(TAG_GIVE_LOOT, 0)) != 0, int(tags.get(TAG_GIVE_XP, 0)) != 0,
						int(tags.get(ACTOR_TAG_SAFE_RISE, 0)) != 0, int(tags.get(TAG_SPAWN_EFFECT, -1)))
				if int(tags.get(TAG_SPAWN_STATE, -1)) >= 0:
					main.call("set_ai_state", piece, int(tags[TAG_SPAWN_STATE]))
				if int(tags.get(TAG_SPAWN_SPECIAL, 0)) != 0:
					piece.set_meta("special_state", true)
		if int(a["batch"]) <= 0 and not _room_for_more(tags, most, int(spawned_count[id])):
			spawned_count[id] = most
		_last_put_out(id)
		if a.has("near") and int(spawned_count[id]) >= most:
			_spawner_gone(id)


## A spawner's death is heard once, whether it is spent or killed by a script.
func _spawner_death(id: float) -> void:
	actors[id].erase("ends_at")
	if actors[id].get("told_dead", false):
		return
	actors[id]["told_dead"] = true
	_release("killed|%s" % id)
	tell(EV_ACTOR_KILLED, [id, id])
	if _piece(id) != null:
		main.call("spawner_dies", _piece(id))


## A placed spawner that has put out as many as it may dies too, and is heard to, whether its creatures live or
## not (the last stand's second wave: braki2 _opis_spawner_lifetime).
func _last_put_out(id: float) -> void:
	var tags: Dictionary = (actors[id]["marker"] as Dictionary).get("tags", {})
	var limit := int(tags.get(TAG_MAX_GENERATED, 0))
	if limit > 0 and int(spawned_count.get(id, 0)) >= limit and not actors[id].has("near"):
		actors[id]["ends_at"] = Time.get_ticks_msec() + int(tags.get(TAG_DEATH_DELAY, 0)) * 1000 / 60


## A spawner a script put out has put out its last: it dies, and is heard to (Actor Killed).
func _spawner_gone(id: float) -> void:
	var a: Dictionary = actors[id]
	spawned_count[id] = _most(id)
	a["alive"] = false
	a["deleted"] = true
	if _piece(id) != null:
		_piece(id).visible = false
	_release("killed|%s" % id)
	tell(EV_ACTOR_KILLED, [id, id])


## A spawner a script put out goes by its actor's own tags (braki2 _opis_spawner_lifetime): the times, the
## most, the quantity of a batch, what starts it: 2 at once, 1 and 0 the hero within its radius (0 with no
## Proximity Detector Type never). Once it has put out its most it is gone. Its creatures have no group.
const ACTOR_TAG_TIME_MIN := 0x10030
const ACTOR_TAG_TIME_DELTA := 0x10031
const ACTOR_TAG_MAX_CONCURRENT := 0x10035
const ACTOR_TAG_INITIAL_MIN := 0x10037
const ACTOR_TAG_INITIAL_DELTA := 0x10038
const ACTOR_TAG_QUANTITY_MIN := 0x10039
const ACTOR_TAG_QUANTITY_DELTA := 0x1003a
const ACTOR_TAG_TRIGGER_TYPE := 0x1003d
const TAG_TRIGGER_TYPE := 0x82028  # the marker's
const ACTOR_TAG_MAX_GENERATED := 0x1003e
const ACTOR_TAG_DETECTOR_RADIUS := 0x10119
## A spawner's other tags (d3sno's names): the marker's, then the actor's.
const TAG_QUANTITY_MIN := 0x82006
const TAG_QUANTITY_DELTA := 0x82007
const TAG_TIME_IS_DELAY := 0x82009
const TAG_EXACT_PLACE := 0x82011
const TAG_SPAWN_RARITY := 0x82018
const TAG_GIVE_LOOT := 0x82020
const TAG_GIVE_XP := 0x82021
const TAG_SPAWN_EFFECT := 0x82022
const TAG_LINKED_PLACES := 0x82036
const ACTOR_TAG_SAFE_RISE := 0x1ff36  # Invulnerable While Summoned
const ACTOR_TAG_OFFSET := 0x1ff50     # Spawn Desired Offset, game units
const ACTOR_TAG_ARC := 0x1ff60        # Spawn Arc, radians
const ACTOR_TAG_ONE_BY_ONE := 0x1ffe5  # Spawn Generate Elites Incrementally
const TAG_SPAWN_SPECIAL := 0x82032    # Spawned Monsters AI Starts in Special State
const TAG_STAY_OPEN := 0x82012        # Spawn Stay Open Time, ticks (an actor's 60 by default)
const SPAWNER_NUMBERS := [[TAG_MAX_GENERATED, ACTOR_TAG_MAX_GENERATED, 0], [TAG_MAX_CONCURRENT, ACTOR_TAG_MAX_CONCURRENT, 0],
		[TAG_FIRST_SPAWN_MIN, ACTOR_TAG_INITIAL_MIN, 0], [TAG_FIRST_SPAWN_DELTA, ACTOR_TAG_INITIAL_DELTA, 0],
		[TAG_NEXT_SPAWN_MIN, ACTOR_TAG_TIME_MIN, 1200], [TAG_NEXT_SPAWN_DELTA, ACTOR_TAG_TIME_DELTA, 300],
		[TAG_QUANTITY_MIN, ACTOR_TAG_QUANTITY_MIN, 1], [TAG_QUANTITY_DELTA, ACTOR_TAG_QUANTITY_DELTA, 0],
		[TAG_TIME_IS_DELAY, 0x1003f, 0], [TAG_DEATH_DELAY, 0x1ff80, 0], [TAG_TRIGGER_TYPE, ACTOR_TAG_TRIGGER_TYPE, 0],
		[TAG_DETECTOR, ACTOR_TAG_DETECTOR, -1], [TAG_EXACT_PLACE, 0x1ff31, 0], [TAG_SPAWN_RARITY, 0x1ff39, 0],
		[TAG_GIVE_LOOT, 0x1ff40, 0], [TAG_GIVE_XP, 0x1ff41, 0], [TAG_SPAWN_EFFECT, 0x1ff45, -1], [TAG_LINKED_PLACES, 0x1ff4d, 0],
		[TAG_SPAWN_SPECIAL, 0x1ff42, 0], [TAG_STAY_OPEN, 0x1ff32, 60], [TAG_SPAWN_STATE, 0x1ff43, -1]]
const TAG_SPAWN_STATE := 0x82033  # the AI state (0..7) what it puts out starts in
const NO_LIMIT := 1 << 30
const CROWD := 10  # ours: the most at once of a spawner that names neither a limit nor how many at once
const CORPSE_MS := 1500  # a creature frees its place when it is gone, not as it dies (ours: so long after)


## A marker's tags with the spawner's numbers it does not name taken from the actor's own `own`, else that
## tag's default (braki2 _opis_spawner_lifetime 3), and the ones only the actor has.
static func _with_own(tags: Dictionary, own: Dictionary) -> Dictionary:
	var out := tags.duplicate()
	for n: Array in SPAWNER_NUMBERS:
		if not out.has(n[0]):
			out[n[0]] = int(own.get(n[1], n[2]))
	for t: int in [ACTOR_TAG_SAFE_RISE, ACTOR_TAG_OFFSET, ACTOR_TAG_ARC, ACTOR_TAG_ONE_BY_ONE]:
		if own.has(t):
			out[t] = own[t]
	return out


## An actor's own tags, the ones that name a file with them.
func _own_tags(actor: String) -> Dictionary:
	var info: Dictionary = g.call("actor_info", actor)
	return (info.get("tags", {}) as Dictionary).merged(info.get("sno_tags", {}))


## Whether a spawner of these tags (_with_own) goes on for ever: no Max Generated, and something that starts it
## (one waiting for a hero within a shape it has not never does in the game; ours: it puts out one).
static func _limitless(tags: Dictionary) -> bool:
	return int(tags.get(TAG_MAX_GENERATED, 0)) <= 0 \
			and not (int(tags.get(TAG_TRIGGER_TYPE, 0)) == 0 and int(tags.get(TAG_DETECTOR, -1)) < 0)


## How many a spawner puts out together now (braki2 _opis_spawner_lifetime 3): Spawn Quantity Min and a random part of
## Delta (`roll` 0 to 1), that part cut to the room its `most` and `at_once` leave; -1 while there is no room for the
## least (ours: a least above what it may ever have at once is cut to that). A champion's or a rare's spawner puts out all
## its most together.
static func _batch_size(tags: Dictionary, most: int, put: int, at_once: int, living: int, roll: float) -> int:
	var room := mini(most - put, at_once - living)
	var least := mini(maxi(int(tags.get(TAG_QUANTITY_MIN, 1)), 0), mini(most, at_once))
	if room <= 0 or room < least:
		return -1
	if int(tags.get(TAG_SPAWN_RARITY, 0)) > 0 and most < NO_LIMIT and int(tags.get(ACTOR_TAG_ONE_BY_ONE, 0)) == 0:
		return most - put
	var delta := maxi(int(tags.get(TAG_QUANTITY_DELTA, 0)), 0)
	return mini(least + mini(int(roll * (delta + 1)), delta), room)


## Whether a spawner of these tags has a batch left after `put`: one its least would take over its most is done.
static func _room_for_more(tags: Dictionary, most: int, put: int) -> bool:
	return put < most and put + mini(maxi(int(tags.get(TAG_QUANTITY_MIN, 1)), 0), most) <= most


## How many of a spawner's creatures still hold a place: the living and those not long dead; the others leave its list.
func _places_taken(a: Dictionary) -> int:
	var now := Time.get_ticks_msec()
	var freed: Dictionary = a.get_or_add("freed", {})
	var kept := []
	for put: float in a.get("put_out", []):
		if not actors.has(put):
			continue
		if not actors[put]["alive"] and now >= int(freed.get_or_add(put, now + CORPSE_MS)):
			freed.erase(put)
			continue
		kept.append(put)
	a["put_out"] = kept
	return kept.size()


## Where a spawner's next creature comes: exactly there (Spawn At Exact Location), at one of the markers it links
## to (Use Linked Markers), its Desired Offset away within its Spawn Arc (ours: about its facing), else beside it (ours: 2).
func _put_out_place(id: float, tags: Dictionary) -> Vector3:
	var at: Vector3 = actors[id]["marker"]["position"]
	if int(tags.get(TAG_LINKED_PLACES, 0)) != 0:
		var places := _linked(id, "")
		if not places.is_empty():
			return _position(places.pick_random())
	if int(tags.get(TAG_EXACT_PLACE, 0)) != 0:
		return at
	var off := float(tags.get(ACTOR_TAG_OFFSET, 0.0))
	if off <= 0.0:
		return at + Vector3(randf_range(-2.0, 2.0), randf_range(-2.0, 2.0), 0.0)
	var marker: Dictionary = actors[id]["marker"]
	var way: float = main.call("_basis_of", marker["rotation"]).get_euler().z if marker.has("rotation") else 0.0
	way += (randf() - 0.5) * clampf(float(tags.get(ACTOR_TAG_ARC, 0.0)), 0.0, TAU)
	var step := Vector3(cos(way), sin(way), 0.0) * off
	return main.walk_map.beside(at, step) if main.walk_map != null and not main.walk_map.is_empty() else at + step


const SPAWNER_RADIUS := 15.0  # the default of its proximity and awareness radius
func _spawner_put_out(id: float) -> void:
	var a: Dictionary = actors[id]
	var own := _own_tags(String(a["actor"]))
	var trigger := int(own.get(ACTOR_TAG_TRIGGER_TYPE, 0))
	if trigger < 0 or trigger > 2 or trigger == 0 and int(own.get(ACTOR_TAG_DETECTOR, -1)) < 0:
		return
	a["marker"] = {"position": _position(id), "tags": _with_own({}, own)}
	a["limitless"] = int(own.get(ACTOR_TAG_MAX_GENERATED, 0)) <= 0
	a["near"] = 0.0 if trigger == 2 else float(own.get(ACTOR_TAG_DETECTOR_RADIUS, SPAWNER_RADIUS)) if trigger == 0 else SPAWNER_RADIUS
	spawners.append(id)


## Whether an actor is a spawner that puts out no more: gone from the world to the scripts' searches.
func _spent(id: float) -> bool:
	return spawners.has(id) and int(spawned_count.get(id, 0)) >= _most(id)


## Milliseconds from a spawner's Min and Delta tags (ticks): Min plus a random part of Delta.
## Puts out `monster` at `at` as a script actor in `groups` (hashes); its id, or -1.


## Whether a spawner may put this kind out (one of an encounter's: any with a weight).
func _may_put_out(a: Dictionary, actor: String) -> bool:
	var tags: Dictionary = a["marker"].get("tags", {})
	var own: Dictionary = (g.call("actor_info", String(a["actor"])) as Dictionary).get("sno_tags", {})
	for sno: int in [int(tags.get(TAG_SPAWN_ENCOUNTER, -1)), int(own.get(ACTOR_TAG_SPAWN_ENCOUNTER, -1))]:
		if sno > 0 and (main.call("_encounter_options", g, sno) as Array).any(func(o: Array) -> bool:
				return String(o[0]) == actor and int(o[1]) > 0):
			return true
	return _spawner_creature(a, tags) == actor


## What a spawner puts out: its marker's Spawn Actor SNO, Spawn Monster SNO (that record's actor) or Spawn
## Encounter (one of its actors, by their weights), else the same tags of the spawner actor itself (the
## grave robbers of the Scoundrel's farm are an encounter), else the actor its name tells of (ours). "" while
## no condition of its encounter's holds.
func _spawner_creature(a: Dictionary, tags: Dictionary) -> String:
	var own: Dictionary = (g.call("actor_info", "Actor\\" + String(a["name"]) + ".acr") as Dictionary).get("sno_tags", {})
	for from: Array in [[tags, TAG_SPAWN_ACTOR, TAG_SPAWN_MONSTER, TAG_SPAWN_ENCOUNTER],
			[own, ACTOR_TAG_SPAWN_ACTOR, ACTOR_TAG_SPAWN_MONSTER, ACTOR_TAG_SPAWN_ENCOUNTER]]:
		var t: Dictionary = from[0]
		var n := String(g.call("sno_name", 1, int(t.get(from[1], -1)))) if t.has(from[1]) else ""
		if not n.is_empty():
			return "Actor\\" + n + ".acr"
		var mon := "Monster\\%s.mon" % String(g.call("sno_name", 25, int(t[from[2]]))) if t.has(from[2]) else ""
		if not mon.is_empty() and g.call("has", mon):
			var act := String((g.call("monster_info", mon) as Dictionary).get("actor", ""))
			if not act.is_empty():
				return act
		if t.has(from[3]):
			var options: Array = (main.call("_encounter_options", g, int(t[from[3]])) as Array).filter(func(o: Array) -> bool:
				return not String(o[0]).is_empty() and int(o[1]) > 0)
			var roll := randi() % maxi(options.reduce(func(sum: int, o: Array) -> int: return sum + int(o[1]), 0), 1)
			for o: Array in options:
				roll -= int(o[1])
				if roll < 0:
					return String(o[0])
			if (main.call("_encounter_options", g, int(t[from[3]]), true) as Array).any(func(o: Array) -> bool:
					return not String(o[0]).is_empty() and int(o[1]) > 0):
				return ""
	return "Actor\\" + String(a["name"]).trim_prefix("Spawner_").replace("_Immediate", "") + ".acr"


## The creature a script puts another out at, as it stands now (null for a marker, the hero, a gizmo).
func _creature_at(id: Variant) -> Node3D:
	var piece := _piece(id) if id is float and actors.has(id) else null
	return piece if piece != null and piece.get_meta("creature", false) else null


## The marker an actor put out by a script at `at_id` comes with: that one's, without its name and links (the
## next search for the place by its name must find the place, not what came out there, which walks off),
## except at a spawner, whose own it is.
func _unnamed(marker: Dictionary, at_id: float) -> Dictionary:
	if spawners.has(at_id) or not (marker.has("hash") or marker.has("links")):
		return marker
	var m := marker.duplicate()
	m["place_hash"] = _own_hash(m)  # whose place it came at (companions)
	m.erase("hash")
	m.erase("links")
	return m


## Where a script's ActorSpawnActor / ActorSpawnMonster (what, where, animation, turned at random, least,
## most) puts it: with a distance told, a free spot that far off (whole units, least .. most); else exactly
## there (the game searches a spot too when no distance is told; ours: those scenes stand on their marks).
func _spawn_place(at_id: float, a: Array) -> Vector3:
	var at := _position(at_id)
	if a.size() < 6 or not (a[4] is float and a[5] is float) or main.walk_map == null or main.walk_map.is_empty():
		return at
	var least := maxi(int(a[4]), 0)
	var most := maxi(int(a[5]), least)
	if most <= 0:
		return at
	var way := randf() * TAU
	var spot := at + Vector3(cos(way), sin(way), 0.0) * float(randi_range(least, most))
	var key: Vector2i = main.walk_map.nearest_walkable(spot, 20,
			int(main.walk_map.component.get(main.walk_map.nearest_walkable(at, 3), -1)))  # never behind a wall
	return main.walk_map.centre_of(key) if main.walk_map.is_open(key) else at


func _spawn_actor(monster: String, at: Vector3, marker: Dictionary, groups: Array, like: Node3D = null, from := -1.0) -> float:
	var piece: Node3D = main.call("spawn_monster", monster, at)
	if piece == null:
		return -1.0
	if like != null:  # put out in a creature's place (the blacksmith's wife, a villager turned): it
		var size := piece.transform.basis.get_scale().x  # faces as that one faced then
		piece.transform = Transform3D(Basis(Vector3(0, 0, 1), atan2(like.basis.x.y, like.basis.x.x)).scaled(Vector3.ONE * size), piece.position)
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
			"alive": true, "deleted": false, "spawned": true, "groups": [],
			"name": monster.get_file().get_basename()}
	var own := _own_script(monster)
	if not own.is_empty():
		actors[nid]["hosts"] = [own]
		var kept := func(entry: Array) -> bool: return actors.has(entry[0]) and not actors[entry[0]]["deleted"]
		watched = watched.filter(kept)  # (those deleted leave the lists as others come)
		for ev: int in hears:
			hears[ev] = (hears[ev] as Array).filter(kept)
		watched.append_array(_places_of(_listens(nid)))
	_note_looker(nid)
	actors[nid]["marker"] = main.call("way_put_out", monster, piece.position, marker)
	_way_ids.clear()
	if _is_spawner(String(actors[nid]["name"])):
		_spawner_put_out(nid)
	# (its marker is the one it came at: the groups named there are not its own)
	actors[nid]["primary_group"] = groups[0] if groups.size() > 0 else 0
	actors[nid]["secondary_group"] = groups[1] if groups.size() > 1 else 0
	for gh: int in _groups_given(actors[nid]):
		_join_group(nid, gh)
	tell(EV_SPAWNED, [from, nid])  # (who put it out, itself)
	_activate_put_out.call_deferred(nid)
	return nid


## One put out is activated once the script that did it has had its turn.
func _activate_put_out(id: float) -> void:
	if actors.has(id) and not actors[id].get("active", false) and _active(id):
		actors[id]["active"] = true
		_fire(id, EV_ACTIVATED, [id], func(msg: Dictionary) -> bool: return _fits(msg, id, [id]))


## A piece the engine put out itself (a hero's pet, main.gd spawn_hero_pet) as a script actor: its id,
## kept on the piece (made once; again after a world's actors were cleared). On the players' team, not
## counted as spawned (the scripts' kill-all-monsters leaves it).
## `ally` false: a piece of any other side (a monster a power's script names), its team its own.
func adopt_piece(piece: Node3D, ally := true) -> float:
	if piece.has_meta("script_id") and actors.has(float(piece.get_meta("script_id"))):
		return float(piece.get_meta("script_id"))
	var actor := String(piece.get_meta("actor", ""))
	var nid := next_id
	next_id += 1.0
	piece.set_meta("script_id", nid)
	actors[nid] = {"marker": {"position": piece.position}, "piece": piece, "actor": actor, "hosts": [], "range": "",
			"alive": true, "deleted": false, "spawned": false, "groups": [],
			"name": actor.get_file().get_basename(), "enabled": true}
	if ally:
		actors[nid]["team"] = "TEAM_PLAYER_0"
	else:
		piece.set_meta("adopted", true)
	return nid


## An adopted piece goes from the world: off the scripts' lists.
func let_go(piece: Node3D) -> void:
	var id := float(piece.get_meta("script_id", -1.0))
	if id < 0.0 or not actors.has(id):
		return
	for gh: int in actors[id].get("groups", []):
		(by_group.get(gh, []) as Array).erase(id)
	var listed := false  # (and off the lists by hash, name and kind, that count on their number)
	for word: Variant in _index_words(id):
		if _by_word.has(word) and (_by_word[word] as Array).has(id):
			(_by_word[word] as Array).erase(id)
			listed = true
	if listed:
		_worded -= 1
	var at := actors.keys().find(id)
	if at < _handled:
		_handled -= 1
		for list: Array in _of_handle.values():
			list.erase(id)
	actors.erase(id)
	lookers.erase(id)


func _join_group(id: float, gh: int) -> void:
	var a: Dictionary = actors[id]
	if not a.has("groups"):
		a["groups"] = []
	if not (a["groups"] as Array).has(gh):
		a["groups"].append(gh)
	if not by_group.has(gh):
		by_group[gh] = []
	if not by_group[gh].has(id):
		by_group[gh].append(id)
	groups_told.erase(gh)


static func _ticks(tags: Dictionary, min_tag: int, delta_tag: int) -> int:
	var ticks := int(tags.get(min_tag, 0)) + randi_range(0, maxi(int(tags.get(delta_tag, 0)), 0))
	return ticks * 1000 / 60


func _most(id: float) -> int:
	if actors[id].get("limitless", false):
		return NO_LIMIT
	var tags: Dictionary = actors[id]["marker"].get("tags", {})
	var most := int(tags.get(TAG_MAX_GENERATED, 0))
	return maxi(most if most > 0 else int(tags.get(TAG_MAX_CONCURRENT, 1)), 1)  # (none named: as many as at once, ours)


## A group as a script is told it: by its name where a script running here writes that name (it compares
## the two: the Templar's captors), else by its hash. Both serve wherever a group is asked for.
var _texts := {}      # hash -> a text of the scripts here
var _texts_read := {} # script or scene -> read into it
func group_told(gh: int) -> Variant:
	if gh == 0:
		return null
	if not _texts.has(gh):
		_read_all_texts()
	return _texts.get(gh, float(gh))


func _read_all_texts() -> void:
	for path: String in vms:
		if vms[path] != null and not _texts_read.has(path):
			_read_texts(path, vms[path]["chunk"])
	for cn: String in conductors:
		if not _texts_read.has("con|" + cn):
			_read_texts("con|" + cn, conductors[cn]["info"].get("chunk", {}))


func _read_texts(key: String, chunk: Dictionary) -> void:
	_texts_read[key] = true
	for text: String in _words_of(key, chunk).values():
		var h := hash33_ci(text)
		if not _texts.has(h):
			_texts[h] = text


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
	# in seconds: the scripts add 0.5, 2, 9.5 or 600 to it (a lever's rest, a talk's repeat)
	h.set_value("TimeGetGameTime", func(_a: Array) -> Array: return [Time.get_ticks_msec() / 1000.0])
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
		# (name, actor): all who listen for it hear it, about that actor (Blacksmith_Wife: TRANSFORM about
		# each villager, who turns into a zombie; Tristram's west gate, opened by its marker's script)
		var target: Variant = Lua._arg(a, 1)
		user_event(Lua.to_text(Lua._arg(a, 0)), float(target) if target is float else -1.0, [], sent_value(a, 2))
		return [])
	h.set_value("GameFlagSet", func(a: Array) -> Array:
		var name := Lua.to_text(Lua._arg(a, 0))
		if a.size() > 1 and (Lua._arg(a, 1) == null or Lua._arg(a, 1) is bool and not Lua._arg(a, 1)):
			quests.flags.erase(name)  # taken back (a set dungeon begun again)
			return []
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
		return [id is float and (id == PLAYER or (actors.has(id) and actors[id]["alive"] and not actors[id]["deleted"] and not _ran_out(id)))])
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
		return [_table(_in_group(int(grp) if grp is float else hash33_ci(Lua.to_text(grp))))])
	h.set_value("ActorsLinkedByActor", func(a: Array) -> Array: return [_table(_linked(Lua._arg(a, 0), ""))])
	h.set_value("ActorsLinkedByActorInGroup", func(a: Array) -> Array:
		return [_table(_linked(Lua._arg(a, 0), Lua.to_text(Lua._arg(a, 1))))])
	h.set_value("ActorDistanceBetweenActors", func(a: Array) -> Array:
		return [_apart(Lua._arg(a, 0), Lua._arg(a, 1))])
	h.set_value("ActorDistanceSquaredBetweenActors", func(a: Array) -> Array:
		return [_apart(Lua._arg(a, 0), Lua._arg(a, 1)) ** 2.0])
	for name in ["ActorEnable", "ActorDisable", "ActorDelete", "ActorFadeAndDelete", "QActorFadeAndDelete", "ActorKill"]:
		var n: String = name
		h.set_value(n, func(a: Array) -> Array:
			var id: Variant = Lua._arg(a, 0)
			if id is float and actors.has(id):
				var act: Dictionary = actors[id]
				if n in ["ActorDelete", "ActorFadeAndDelete"] and _stays(id):
					return []
				if n == "QActorFadeAndDelete":
					# queued: after the actor's walk (or a few seconds), as its queue would run it
					act["delete_at"] = Time.get_ticks_msec() + QUEUE_FADE_MS
					act["delete_by"] = _scene_running()
					fading[id] = true
					_note("%s %s" % [n, act["name"]])
					return []
				if n == "ActorEnable":
					_switch(id, true)
					act["by_itself"] = is_same(script_self, id) and _active(id)
					act["enabled"] = true  # shown even out of its quest range: the script wants it (a scene played again)
				elif n == "ActorKill":  # it dies where it stands (a monster struck, a gizmo its Death)
					var was: bool = act["alive"]
					act["alive"] = false
					if spawners.has(id):  # a spawner killed puts out no more (until the world is built again)
						spawned_count[id] = _most(id)
						_mark_switched(id, false)
					var piece := _piece(id)
					if piece != null:
						main.kill_scripted(piece)
						_note("%s %s" % [n, act["name"]])
						if not main._has_monster_file(String(act["actor"])):  # (a monster's death tells of itself)
							broke(piece, -1.0)
						return []
					if was and spawners.has(id):
						_spawner_death(id)
						_leaves_groups(act, _position(id), -1.0, true)
				else:
					if n == "ActorDisable":
						_switch(id, false)
					else:
						_delete(id)
				_note("%s %s" % [n, act["name"]])
				apply_ranges()
			return [])
	# conversations
	h.set_value("ActorPlayConversation", func(a: Array) -> Array:
		_say(_conversation(a), Lua._arg(a, 0) if Lua._arg(a, 0) is float else null)
		return [true])
	h.set_value("ActorPlaySimpleConversation", func(a: Array) -> Array:
		var id: Variant = _now(Lua._arg(a, 1)) if Lua._arg(a, 1) is float else null
		if _out_of_earshot(_conversation(a), id):
			return [true]
		_say(_conversation(a), id)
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
	h.set_value("GetMarkerTagGenericScriptPower", func(a: Array) -> Array:
		return [_marker_sno(Lua._arg(a, 0), 0x80f06, 29)])
	h.set_value("GetMarkerTagGenericScriptActor", func(a: Array) -> Array:
		return [_marker_sno(Lua._arg(a, 0), 0x80f07, 1)])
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
		if not (caller is float and actors.has(caller)):
			caller = script_self  # none named: the scene is of the actor whose script starts it (Alaric's
			# NephalemGates asks for what his marker links to: the key boxes, the bridge, the portal)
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
		var nid := _spawn_actor(monster, _spawn_place(at_id, a), _unnamed(marker, at_id), [], _creature_at(at_id), at_id)
		_note("%s put out at %s" % [what, _shown(at_id)])
		if nid >= 0.0 and spawners.has(at_id):  # counted as the spawner's own: one with a limit puts out one fewer
			spawned_count[at_id] = int(spawned_count.get(at_id, 0)) + 1
			_last_put_out(at_id)
			actors[at_id]["script_put"] = int(actors[at_id].get("script_put", 0)) + 1
			if not actors[at_id].has("put_out"):
				actors[at_id]["put_out"] = []
			actors[at_id]["put_out"].append(nid)
		return [nid if nid >= 0.0 else null])
	h.set_value("ActorsInTriggerBounds", func(a: Array) -> Array:  # the hero and actors inside a trigger
		var id: Variant = Lua._arg(a, 0)
		var inside_ids := []
		if id is float and actors.has(id):
			for other: float in [PLAYER] + actors.keys():
				if other == id or (other != PLAYER and (actors[other]["deleted"] or not actors[other]["alive"])):
					continue
				if _in_trigger(id, _position(other)):
					inside_ids.append(other)
		return [_table(inside_ids)])
	for hint in ["ReferenceEffectGroup", "ReferenceQuest"]:  # the file they name
		h.set_value(hint, func(a: Array) -> Array: return [Lua._arg(a, 0)])
	h.set_value("PlayerGetCurrentHireling", func(_a: Array) -> Array:
		var one: Variant = main.get("follower_piece")
		return [adopt_piece(one) if is_instance_valid(one) else null])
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
			var told: Variant = Lua._arg(a, 1)  # a name, or a hash as the getters give an unknown one
			set_group(id, TAG_PRIMARY_GROUP, int(told) if told is float else hash33_ci(Lua.to_text(told)) if told != null else 0)
		return [])
	h.set_value("QActorEventSend", func(a: Array) -> Array:  # (actor, event): the event, about that actor
		var target: Variant = Lua._arg(a, 0)
		user_event(Lua.to_text(Lua._arg(a, 1)), float(target) if target is float else -1.0, [], sent_value(a, 2))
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
				piece.set_meta("go_anim", _walk_tag(wn, a))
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
			piece.set_meta("hit_wakes", false)
			piece.set_meta("script_ai", not (on == null or on == false))  # woken by its scene (main _off_ground_waits)
		var sid: Variant = Lua._arg(a, 0)
		if sid is float and spawners.has(sid):  # a spawner switched on puts out its monsters
			actors[sid]["dormant"] = on == null or on == false
			actors[sid]["called"] = not actors[sid]["dormant"]
		return [])
	h.set_value("ActorWarpToActor", func(a: Array) -> Array:  # (actor, to): put beside it (a follower left behind)
		_bring(Lua._arg(a, 0))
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
	h.set_value("ActorGizmoIsDisabled", func(a: Array) -> Array:
		var id: Variant = Lua._arg(a, 0)
		if id is float and actors.has(id) and actors[id].has("gizmo_off"):
			return [actors[id]["gizmo_off"]]
		var piece := _piece(id)
		return [piece != null and bool(main.call("gizmo_off", piece))])
	h.set_value("ActorGizmoSetDisabled", func(a: Array) -> Array:  # (gizmo, disabled): the hero cannot use it
		var id: Variant = Lua._arg(a, 0)
		var off: bool = Lua._arg(a, 1) is bool and Lua._arg(a, 1)
		_note("ActorGizmoSetDisabled %s %s" % [_shown(id), off])
		if id is float and actors.has(id):
			if not is_same(script_self, id):
				_made(id)
			actors[id]["gizmo_off"] = off
			var piece := _piece(id)
			if piece != null:
				piece.set_meta("gizmo_off", off)
		return [])
	h.set_value("ActorGizmoIsDoorOpen", func(a: Array) -> Array:
		var piece := _piece(Lua._arg(a, 0))
		if piece != null:
			piece.remove_meta("opened_before")  # the script knows how it stands (main.gd operate_scripted)
			telling_past = false
		return [piece != null and bool(piece.get_meta("opened", false))])
	h.set_value("ActorGizmoOperate", func(a: Array) -> Array:  # (gizmo[, actor]): used, as the hero would
		var piece := _piece(Lua._arg(a, 0))
		_note("ActorGizmoOperate %s%s" % [_shown(Lua._arg(a, 0)), "" if piece != null else " (no piece)"])
		if piece != null and not may_operate(piece, Lua._arg(a, 1)):
			return []
		if piece != null and telling_past and bool(piece.get_meta("opened", false)):
			for one: Node3D in main._twins(piece) + [piece]:
				one.remove_meta("opened_before")
			return []
		if piece != null and (not bool(piece.get_meta("opened", false)) or bool(main.call("_is_door", piece))
				or int(main.call("_gizmo_of", piece)) == main.GIZMO_ACT_TRANSITION):
			main.operate_scripted(piece)  # (a door that stands open is shut by it)
			# a door its own script opens as it appears stands so from the start: what opens it in the story
			# after that does not shut it (the blacksmith at his cellar, reached with the door just come near)
			if Lua._arg(a, 0) is float and appearing == Lua._arg(a, 0) and bool(piece.get_meta("opened", false)):
				piece.set_meta("opened_before", true)
		if piece != null:  # once this script has had its turn
			_operated_by.call_deferred(Lua._arg(a, 0), piece, Lua._arg(a, 1))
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
		var reach := float(Lua._arg(a, 1)) if Lua._arg(a, 1) is float else 50.0  # (the library's default)
		for id: float in actors:
			var o: Dictionary = actors[id]
			if o["deleted"] or not _active(id):
				continue
			var foe: bool = o["piece"] != null and is_instance_valid(o["piece"]) and main._foe(o["piece"])  # (not a mark a script put out)
			if foe and o["alive"] and _position(id).distance_to(at) <= reach:
				return [true]
		return [false])
	h.set_value("ActorAddAITarget", func(a: Array) -> Array:  # (actor, target): it wakes to fight
		var piece := _piece(Lua._arg(a, 0))
		_note("ActorAddAITarget %s %s" % [_shown(Lua._arg(a, 0)), _shown(Lua._arg(a, 1))])
		if piece != null:
			piece.set_meta("ai_off", false)
			var foe: Variant = Lua._arg(a, 1)
			var aim := _piece(foe) if foe is float and foe != PLAYER else null
			if bool(main.call("_foe", piece)) and not piece.get_meta("dead", false) \
					and (foe is float and foe == PLAYER or aim != null and (aim == main.walker or bool(main.call("is_hero_ally", aim)))):
				main.call("set_foe_hunting", piece)  # after the hero's side, however far (Belial's snakemen)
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
			"QActorFaceActor", "QActorFaceSameAsActor", "ActorSetConversationStatus",
			"ActorSetCannotBeTargetedByAI", "MinimapActivateMarker", "MinimapDeactivateMarker", "ActorPlayEffectGroup"]:
		var n: String = name
		h.set_value(n, func(a: Array) -> Array:
			_note("%s %s" % [n, " ".join(a.map(func(x: Variant) -> String: return _shown(x)))])
			return [])
	HydraMore.install(self, h)
	callouts.main = main
	callouts.install(h)  # the rest of the calls (and better answers for some of the above)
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
		if id is float and actors.has(id) and actors[id].get("away", false):
			return [""]  # left behind in another world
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
		var nid := _spawn_actor(monster, _spawn_place(at_id, a), _unnamed(marker, at_id), [], _creature_at(at_id), at_id)
		return [nid if nid >= 0.0 else null])
	# (actor[, group]): those its links lead to (of that group), enabled; a spawner whose AI is off waits on
	# for its own ActorEnableAI (a cursed chest's waves: all are enabled at first, then woken wave by wave)
	for name: String in ["ActorsEnableLinkedByActorInGroup", "ActorsEnableLinkedByActor"]:
		h.set_value(name, func(a: Array) -> Array:
			var list := _linked(Lua._arg(a, 0), Lua.to_text(Lua._arg(a, 1)) if name.ends_with("InGroup") else "")
			for id: Variant in list:
				if id is float and actors.has(id):
					_switch(id, true)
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
			actors[id]["delete_by"] = _scene_running()
			fading[id] = true
		return [])
	h.set_value("QuestIsActive", func(a: Array) -> Array:
		var q := _quest(a)
		return [quests.state.has(q) and int(quests.state[q]) != quests.DONE and int(quests.state[q]) != quests.START])
	h.set_value("QuestMeterSetAmount", func(a: Array) -> Array:  # (quest, 0 .. 1; below 0: none)
		var v: Variant = Lua._arg(a, 1)
		if v is float:
			quests.set_meter(_quest(a), v)
		return [])
	h.set_value("QuestMeterTrackActorHitpoints", func(a: Array) -> Array:  # (quest, actor): its life's share
		var who: Variant = Lua._arg(a, 1)
		quests.set_meter(_quest(a), func() -> float:
			var there: bool = who is float and actors.has(who) and not actors[who]["deleted"] and _piece(who) != null
			return float(h.get_value("ActorGetHitPointsPercent").call([who])[0]) if there else -1.0)
		return [])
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
		var now := Time.get_ticks_msec()
		timed[name] = [now + int(secs * 1000.0), handle, int(secs * 1000.0), now]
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


## The animation (its tag) a script's walk goes in: the one its call is named for, or for QActorMoveTo.. the
## first it gives that is a gait, not the start, end, warm-up or cool-down of one (those not shown yet).
const WALK_ENDS := [0x11061, 0x11062, 0x11071, 0x11072, 0x11081, 0x11082, 0x11085, 0x11086, 0x11430, 0x11440, 0x11441,
		0x11450, 0x11460, 0x11461, 0x17001, 0x17002, 0x17101, 0x17102]


func _walk_tag(call_name: String, a: Array) -> int:
	if call_name.contains("Move"):
		for i in range(2, a.size()):
			var tag := int(AnimTags.TAGS.get(a[i], -1)) if a[i] is String else int(a[i]) if a[i] is float and float(a[i]) >= 0x10000 else -1
			if tag > 0 and tag not in WALK_ENDS:
				return tag
	return 0x11084 if call_name.contains("Sprint") else main.TAG_RUN if call_name.contains("Run") \
			else main.TAG_TOWN_WALK if call_name.contains("TownWalk") else main.TAG_WALK


## The piece standing for a script actor (the hero's walker for the player), null when none.
func _piece(id: Variant) -> Node3D:
	if id is float and id == PLAYER:
		return main.walker
	if id is float and actors.has(id):
		var piece: Node3D = actors[id]["piece"] if is_instance_valid(actors[id]["piece"]) else null
		if piece != null and is_instance_valid(piece):
			if main.has_method("fill_piece"):  # its model, when it was to come as the camera came near
				main.call("fill_piece", piece)
			return piece
	return null


static func _signed(v: int) -> int:
	return v - 0x100000000 if v >= 0x80000000 else v


## Who a message about a place waits for (its second filter), when an actor of a kind (4: its SNO handle), else -1.
func _actor_filter(msg: Dictionary) -> int:
	var filters: Array = msg["filters"]
	if filters.size() > 1 and int(filters[1]["kind"]) == FILTER_ACTOR and int(filters[1]["value"]) > 0:
		return int(filters[1]["value"])
	return -1


## The live actors of an actor SNO (by its handle).
## A town has ~2000 actors: each is put once under its SNO as it comes (none leaves `actors` before the
## world does), so that only those of the SNO asked for are looked at.
var _of_handle := {}  # handle -> the ids of its actors, living or not
var _handled := 0     # how many of `actors`, in their order, are in it
func _index_actors() -> void:
	if _handled != actors.size():
		var ids := actors.keys()
		for i in range(_handled, ids.size()):
			var a: Dictionary = actors[ids[i]]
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
## Whether an actor's id is of a world the hero has left (ids are given in order and never again; 1 is the hero).
func _left_behind(id: float) -> bool:
	return id > PLAYER and id < next_id and not actors.has(id)


## Whether the hero is too far from `id` to hear a conversation it starts (D3_opis braki2
## _opis_heartbeat_talk_start): over 60 units, 90 for a quest's floats and events, a lore book's, an
## emote or a follower's (talk.FAR_REACH). It is not played then; one of a global kind counts as over at
## once. In a scripted sequence every distance does. One who stayed in a world the hero left is not heard
## at all, though his scene goes on there (the hermit of the coast, walking from torch to torch).
func _out_of_earshot(conversation: String, id: Variant) -> bool:
	if conversation.is_empty() or not id is float or main.walker == null:
		return false
	var gone := _left_behind(id)
	if not gone and (not actors.has(id) or actors[id].has("conductor") or bool(main.script_view.call("scripted"))):
		return false
	var kind := int((g.call("conversation_info", conversation) as Dictionary).get("kind", -1))
	var reach: float = main.talk.FAR_REACH if kind in main.talk.HEARD_FAR_KINDS else main.talk.LONG_REACH
	if not gone and _position(id).distance_to(main.walker.position) <= reach:
		return false
	_note("%s: too far to be heard" % conversation.get_file().get_basename())
	if kind in main.talk.GLOBAL_KINDS:
		unheard_by = id
		main.talk.played.emit(conversation)
		unheard_by = null
	return true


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
		var piece: Node3D = actors[id]["piece"] if is_instance_valid(actors[id]["piece"]) else null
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
## How far two actors are apart; one that is not there, as one of another world, is a world away.
func _apart(one: Variant, other: Variant) -> float:
	for id: Variant in [one, other]:
		if not (id is float and (id == PLAYER or actors.has(id))):
			return WORLD_AWAY.x
	return _position(one).distance_to(_position(other))


## A companion left in another world, warped into this one by a script: its body here.
func _bring(id: Variant) -> void:
	if not (id is float and actors.has(id) and actors[id].get("away", false)) or main.walker == null:
		return
	var piece: Node3D = main.call("spawn_monster", String(actors[id]["actor"]), main.walker.position, false)
	if piece == null:
		return
	piece.set_meta("script_id", id)
	actors[id]["piece"] = piece
	actors[id].erase("away")
	_appear()


## Whether an actor's quest range is over for good: the game deletes it then, so no script finds it any more
## (braki2 _opis_actors_across_worlds 5: the enchantress of the road, once the one at the wall is the
## scene's). Not one still doing what a script asked, following, or kept in sight by one.
func _gone_for_good(id: float) -> bool:
	var a: Dictionary = actors[id]
	if String(a["range"]).is_empty() or a.get("enabled", false) or a.get("spawned", false) or a.get("away", false) \
			or queues.has(id) or not quests.range_past(a["range"]):
		return false
	var piece: Node3D = a["piece"] if is_instance_valid(a["piece"]) else null
	return piece == null or not (piece.visible or piece.has_meta("go_to") or piece.get_meta("follow", false))


func _named(name: String) -> Variant:
	var best: Variant = null
	var gap := 1e18
	var lower := name.to_lower()
	var hashes := name_hashes(name)  # a named marker: its hash (Marker.dwHash) is its name's
	var words := _worded_all()
	var some := {}  # (from the lists, not from all of a world's thousands)
	for word: Variant in [lower] + Array(hashes):
		for id: float in words.get(word, []):
			some[id] = true
	var ids := some.keys()
	ids.sort()
	for id: float in ids:
		var a: Dictionary = actors[id]
		if a["deleted"]:
			continue
		if (String(a["name"]).to_lower() != lower or a.get("away", false)) and not hashes.has(int(a["marker"].get("hash", 0))):
			continue
		if _gone_for_good(id):
			continue
		var d := _position(id).distance_squared_to(_position(PLAYER)) + (0.0 if _active(id) else 1e15)
		if d < gap:
			gap = d
			best = id
	return best


## How near two markers were placed: 3 by one adventure (or both by one scene itself), 1 by the same scene,
## 0 elsewhere. A hash names a marker only where it was placed: two raven nests of one scene have the same.
static func _kinship(a: Dictionary, b: Dictionary) -> int:
	if int(a.get("scene", -2)) != int(b.get("scene", -3)):
		return 0
	return 3 if a.get("placed_at") == b.get("placed_at") else 1


## The actors an actor's marker links to (in a group when one is named): none for a marker with no links.
func _linked(id: Variant, group: String) -> Array:
	if not (id is float and actors.has(id)):
		return []
	var gh := hash33_ci(group) if not group.is_empty() else 0
	var out := []
	# the marker's own links (d3sno Marker.ptMarkerLinks: the linked marker's hash and the link's
	# group): the linked marker in the same scene, else anywhere in the world
	var mk: Dictionary = actors[id]["marker"]
	var links: Array = mk.get("links", [])
	for link: Array in links:
		if gh != 0 and int(link[1]) != gh:
			continue
		var best := -1.0
		var kin := -1
		for other: float in _worded_all().get(int(link[0]), []):  # (all of a marsh's thousands, asked each second)
			var om: Dictionary = actors[other]["marker"]
			if other == id or actors[other].get("spawned", false):  # what a spawner put out bears its marker
				continue
			var near := _kinship(mk, om)
			if near > kin or near == kin and (near > 0 and not actors[other]["deleted"] or actors[best]["deleted"]):
				best = other
				kin = near
		if best >= 0.0 and not actors[best]["deleted"] and not out.has(best):  # (its own one deleted: not another's)
			out.append(best)
	if out.is_empty() and not (String(actors[id].get("conductor", "")) != "" and _scene_elsewhere(String(actors[id]["conductor"]))):
		_note("%s: links to none%s" % [_shown(id), " of " + group if gh != 0 else ""])
	return out


## Where the world's warps take the hero: [from, to] of each placed actor whose marker links a place he
## is warped to (its group WarpLoc: the gates between the Pandemonium Fortress's islands), from the
## trigger it links (LocalTrigger), or from where it stands itself.
func warp_links() -> Array:
	var out := []
	var gh := hash33_ci("WarpLoc")
	for id: Variant in actors.keys():
		if not (id is float) or actors[id]["deleted"] or not (actors[id]["marker"] as Dictionary).get("links", []).any(
				func(link: Array) -> bool: return int(link[1]) == gh):
			continue
		var from := _linked(id, "LocalTrigger")
		for to: float in _linked(id, "WarpLoc"):
			out.append([_position(from[0] if not from.is_empty() else id), _position(to)])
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


## A queue that is empty still at the next look is told of (a script puts its orders in one by one).
var queues_over := {}


func _step_queues() -> void:
	var over := queues_over
	queues_over = {}
	for id: float in over:
		if not queues.has(id) and actors.has(id) and not actors[id]["deleted"] and actors[id]["alive"]:
			tell(EV_QUEUE_EMPTY, [id])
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
	if queues.has(id):
		queues.erase(id)
		if id is float and id != PLAYER:
			queues_over[id] = true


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
				and [ACTOR_TAG_SPAWN_ACTOR, ACTOR_TAG_SPAWN_MONSTER, ACTOR_TAG_SPAWN_ENCOUNTER].any(
						func(t: int) -> bool: return (info.get("sno_tags", {}) as Dictionary).has(t))
	return _spawner_names[name]
