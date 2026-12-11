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

const EV_ACTOR_KILLED := 0
const EV_SPAWNED := 4
const EV_ACTIVATED := 7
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
const FILTER_FLOAT_RANGE := [3, 22]
const FILTER_INTERVAL := 16
const FILTER_STRING_HASH := 7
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
const TAG_SPAWN_ACTOR := 0x82010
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
var inside := {}              # "id|script|message" -> true while the hero is inside
var beats := {}               # "id|script|message" -> next beat (ms)
var missing := {}             # Hydra names not done yet, logged once
var spawned_count := {}       # spawner id -> how many it put out
var messages: Array[String] = []  # what the scripts did, for the dev panel
var hydra := Lua.LuaTable.new()
var conversation_lists := {}  # actor id -> conversation list path a script set
var watched: Array = []       # [id, script path, message index, message] for place and time events
var spawners: Array = []      # ids of spawner markers


func setup(the_main: Node, game: Object, the_quests: RefCounted) -> void:
	main = the_main
	g = game
	quests = the_quests
	_build_hydra()
	quests.changed.connect(_on_quests_changed)


func _note(text: String) -> void:
	messages.append(text)
	if messages.size() > 200:
		messages.remove_at(0)


## A new world: its markers with actors ([{"m": marker, "piece": Node3D or null}]).
func world_ready(entries: Array) -> void:
	actors.clear()
	by_group.clear()
	threads.clear()
	inside.clear()
	beats.clear()
	spawned_count.clear()
	conversation_lists.clear()
	next_id = 100.0
	watched.clear()
	spawners.clear()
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
		if String(actors[id]["name"]).begins_with("Spawner_"):
			spawners.append(id)
	apply_ranges()
	for id: float in actors:
		if _active(id):
			_fire(id, EV_ACTIVATED, [id])
	for id: float in actors:
		if _active(id):
			_fire(id, EV_ENTERED_WORLD, [id, PLAYER])


func _vm(path: String) -> Dictionary:
	if not vms.has(path):
		var info: Dictionary = g.call("script_info", path) if g.call("has", path) else {}
		if info.is_empty() or not info.has("chunk"):
			vms[path] = null
			return {}
		var vm := Lua.new()
		vm.globals.set_value("Hydra", hydra)
		var th := vm.start(vm.load_chunk(info["chunk"]), [], path)
		vm.resume(th)
		if th.failed != "":
			_note("%s: %s" % [path.get_file(), th.failed])
		vms[path] = {"vm": vm, "messages": info["messages"]}
	var v: Variant = vms[path]
	return v if v != null else {}


func _active(id: float) -> bool:
	var a: Dictionary = actors.get(id, {})
	return not a.is_empty() and not a["deleted"] and quests.range_active(a["range"])


## Shows the actors whose quest range holds and hides the others.
func apply_ranges() -> void:
	for id: float in actors:
		var a: Dictionary = actors[id]
		var piece: Node3D = a["piece"]
		if piece != null and is_instance_valid(piece):
			var on: bool = _active(id) and not a.get("hidden", false)
			if piece.visible != on:
				piece.visible = on


func _on_quests_changed() -> void:
	apply_ranges()
	for id: float in actors.keys():
		if _active(id):
			_fire(id, EV_RANGE_CHANGED, [id])
			_fire(id, EV_STEP_COMPLETED, [id])


## Runs the handlers of an actor's scripts that answer an event (and whose filters fit `check`).
func _fire(id: float, event: int, args: Array, check := Callable()) -> void:
	var a: Dictionary = actors.get(id, {})
	if a.is_empty():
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


func _run(vm: Lua, handler: String, args: Array, label: String) -> void:
	var fn: Variant = vm.globals.get_value(handler)
	if fn == null:
		return
	var th: Lua.LuaThread = vm.start(fn, args, label)
	vm.resume(th)
	_after(vm, th)


func _after(vm: Lua, th: Lua.LuaThread) -> void:
	if th.failed != "":
		_note("%s: %s" % [th.name, th.failed])
		return
	if th.suspended != null:
		var s: Lua.Suspend = th.suspended
		threads.append({"thread": th, "vm": vm, "until": Time.get_ticks_msec() + int(s.seconds * 1000.0),
				"wait": s.reason})


func _process(_delta: float) -> void:
	if main == null or g == null:
		return
	var now := Time.get_ticks_msec()
	for t: Dictionary in threads.duplicate():
		var waiting_talk: bool = t["wait"] == "conversation" and main.talk != null and String(main.talk.get("current")) != ""
		if now >= int(t["until"]) and not waiting_talk:
			threads.erase(t)
			var vm: Lua = t["vm"]
			vm.resume(t["thread"], [])
			_after(vm, t["thread"])
	var hero: Node3D = main.walker
	if hero == null or not is_instance_valid(hero):
		return
	for w: Array in watched:
		var id: float = w[0]
		if not _active(id):
			continue
		var a: Dictionary = actors[id]
		var path: String = w[1]
		var msg: Dictionary = w[3]
		var v := _vm(path)
		var ev := int(msg["event"])
		var key := "%d|%s|%d" % [int(id), path, int(w[2])]
		var label := "%s %s" % [a["name"], path.get_file().get_basename()]
		if ev == EV_HEART_BEAT:
			var every := 1000
			for f: Dictionary in msg["filters"]:
				if int(f["kind"]) == FILTER_INTERVAL and int(f["value"]) > 0:
					every = int(f["value"]) * 1000 / 60
			if now >= int(beats.get(key, 0)):
				beats[key] = now + every
				_run(v["vm"], String(msg["handler"]), [id, 0.0, 0.0], label)
			continue
		var at := _position(id)
		var reach := _reach(a, msg)
		var d := Vector2(hero.position.x - at.x, hero.position.y - at.y).length()
		var now_in := d <= reach and absf(hero.position.z - at.z) < 25.0
		var was_in := inside.has(key)
		if now_in and not was_in:
			inside[key] = true
			if ev != EV_TRIGGER_EXITED:
				_run(v["vm"], String(msg["handler"]), [id, PLAYER, 0.0, 0.0, 0.0], label)
		elif not now_in and was_in:
			inside.erase(key)
			if ev == EV_TRIGGER_EXITED:
				_run(v["vm"], String(msg["handler"]), [id, PLAYER], label)
	_spawn_ready()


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
func conversation_played(conversation: String) -> void:
	quests.happened("conversation", conversation)
	var handle := int(g.call("sno_handle", 12, conversation.get_file().get_basename()))
	var info: Dictionary = g.call("conversation_info", conversation)
	var npcs: Array = info.get("npcs", [])
	for id: float in actors.keys():
		var a: Dictionary = actors[id]
		if a["hosts"].is_empty() or not _active(id):
			continue
		var is_npc: bool = not npcs.is_empty() and String(npcs[0]) == a["actor"]
		_fire(id, EV_CONV_FINISHED, [id, PLAYER], func(msg: Dictionary) -> bool:
			for f: Dictionary in msg["filters"]:
				if int(f["kind"]) == FILTER_CONVERSATION:
					return int(f["value"]) == handle
			return is_npc)


## A monster died: its kill, its group's when the group has none left, and the scripts.
func killed(piece: Node3D) -> void:
	var actor := String(piece.get_meta("actor", ""))
	quests.happened("monster", actor)
	if not piece.has_meta("script_id"):
		return
	var id := float(piece.get_meta("script_id"))
	var a: Dictionary = actors.get(id, {})
	if a.is_empty():
		return
	a["alive"] = false
	_fire(id, EV_ACTOR_KILLED, [id, PLAYER])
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
			for other: float in actors.keys():
				_fire(other, EV_GROUP_KILLED, [other, PLAYER])


## The hero used a gizmo (a door, a lever).
func operated(piece: Node3D) -> void:
	quests.happened("actor", String(piece.get_meta("actor", "")))
	if piece.has_meta("script_id"):
		_fire(float(piece.get_meta("script_id")), EV_GIZMO, [float(piece.get_meta("script_id")), PLAYER])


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
	var out := []
	for q: String in quests.state:
		var step := int(quests.state[q])
		if step == quests.DONE:
			continue
		var sets: Array = quests.info(q).get("unassigned", []) if step == quests.START else quests._sets_of(q, step)
		for s: Dictionary in sets:
			for o: Dictionary in s["objectives"]:
				var c := String(o["targets"][0])
				if int(o["kind"]) != 0 or c.is_empty() or quests.heard.has(c) or out.has(c):
					continue
				var npcs: Array = (g.call("conversation_info", c) as Dictionary).get("npcs", [])
				if not npcs.is_empty() and String(npcs[0]) == actor:
					out.append(c)
	return out


## The conversations of a list whose conditions hold now.
func list_conversations(list: String) -> Array:
	var out := []
	for e: Dictionary in g.call("conversation_list_info", list):
		if _entry_holds(e):
			out.append(String(e["conversation"]))
	return out


func _entry_holds(e: Dictionary) -> bool:
	var checks: Array[bool] = []
	var cur := String(e["quest_current"])
	if not cur.is_empty():
		var step := int(e["quest_current_step"])
		checks.append(quests.state.has(cur) and int(quests.state[cur]) != quests.DONE
				and (step == -1 or int(quests.state[cur]) == step))
	for k in ["quest_assigned", "quest_active"]:
		var q := String(e[k])
		if not q.is_empty():
			checks.append(quests.state.has(q) and int(quests.state[q]) != quests.DONE)
	var done := String(e["quest_complete"])
	if not done.is_empty():
		checks.append(quests.is_complete(done))
	var qr := String(e["quest_range"])
	if not qr.is_empty():
		checks.append(quests.range_active(qr))
	if checks.is_empty() or int(e["requirement"]) == 0:
		return true
	if int(e["requirement"]) == 2:
		return checks.has(true)
	return not checks.has(false)


# --- spawners ---

func _spawn_ready() -> void:
	var hero_at := _position(PLAYER)
	for id: float in spawners:
		var a: Dictionary = actors[id]
		if not _active(id) or _position(id).distance_to(hero_at) > SPAWN_REACH:
			continue
		var tags: Dictionary = a["marker"].get("tags", {})
		var most := _most(id)
		if int(spawned_count.get(id, 0)) >= most:
			continue
		if not a.has("spawn_at"):
			a["spawn_at"] = Time.get_ticks_msec() + _ticks(tags, TAG_FIRST_SPAWN_MIN, TAG_FIRST_SPAWN_DELTA)
		if Time.get_ticks_msec() < int(a["spawn_at"]):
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
		if not g.call("has", monster):
			spawned_count[id] = most
			_note("%s: no %s to put out" % [a["name"], monster.get_file()])
			continue
		var at: Vector3 = a["marker"]["position"] + Vector3(randf_range(-2.0, 2.0), randf_range(-2.0, 2.0), 0.0)
		var piece: Node3D = main.call("spawn_monster", monster, at)
		spawned_count[id] = int(spawned_count.get(id, 0)) + 1
		a["spawn_at"] = Time.get_ticks_msec() + maxi(_ticks(tags, TAG_NEXT_SPAWN_MIN, TAG_NEXT_SPAWN_DELTA), 250)
		if piece == null:
			continue
		var nid := next_id
		next_id += 1.0
		if not a.has("put_out"):
			a["put_out"] = []
		a["put_out"].append(nid)
		piece.set_meta("script_id", nid)
		var groups := []
		var names := {}
		for t in [TAG_PRIMARY_GROUP, TAG_SECONDARY_GROUP]:
			if tags.has(t):
				var gh := int(tags[t])
				groups.append(gh)
				if not by_group.has(gh):
					by_group[gh] = []
				by_group[gh].append(nid)
				names[gh] = _group_name(gh)
		actors[nid] = {"marker": a["marker"], "piece": piece, "actor": monster, "hosts": [], "range": "",
				"alive": true, "deleted": false, "spawned": true, "groups": groups, "group_names": names,
				"name": monster.get_file().get_basename()}
		_fire(id, EV_SPAWNED, [nid, id])


## Milliseconds from a spawner's Min and Delta tags (ticks): Min plus a random part of Delta.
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
		return func(_a: Array) -> Array:
			if not missing.has(name):
				missing[name] = true
				_note("Hydra.%s: not done yet" % name)
			return [null]
	# the game
	h.set_value("GameIsConsole", func(_a: Array) -> Array: return [true])
	h.set_value("GameIsOpenWorld", func(_a: Array) -> Array: return [false])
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
	h.set_value("WaitForQEmpty", func(_a: Array) -> Variant: return Lua.Suspend.new("", 0.5))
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
		var name := Lua.to_text(Lua._arg(a, 0))
		_note("event " + name)
		quests.happened("event", name)
		var hsh := hash33_ci(name)
		for id: float in actors.keys():
			if _active(id):
				_fire(id, EV_USER, [id, PLAYER], func(msg: Dictionary) -> bool:
					for f: Dictionary in msg["filters"]:
						if int(f["kind"]) == FILTER_STRING_HASH:
							return String(f["text"]).to_lower() == name.to_lower() or _signed(int(f["value"])) == hsh
					return false)
		return [])
	h.set_value("GameFlagSet", func(a: Array) -> Array:
		var name := Lua.to_text(Lua._arg(a, 0))
		_note("flag " + name)
		quests.happened("flag", name)
		return [])
	h.set_value("GameFlagIsSet", func(a: Array) -> Array: return [quests.flags.has(Lua.to_text(Lua._arg(a, 0)))])
	h.set_value("PlayerFlagSet", func(a: Array) -> Array:
		quests.flags["player:" + Lua.to_text(Lua._arg(a, 1 if a.size() > 1 else 0))] = true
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
	h.set_value("ActorIDFromName", func(a: Array) -> Array: return [_named(Lua.to_text(Lua._arg(a, 0)))])
	h.set_value("ActorsInGroup", func(a: Array) -> Array:
		return [_table(by_group.get(hash33_ci(Lua.to_text(Lua._arg(a, 0))), []))])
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
				if n == "ActorEnable":
					act["hidden"] = false
				elif n == "ActorKill":
					act["alive"] = false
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
			conversation_lists[id] = "ConversationList\\%s.cnl" % list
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
			_say(String(convs.pick_random()), id if id is float else null)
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
	# shown as words for now
	h.set_value("ShowTutorial", func(a: Array) -> Array:
		main.call("_status", "Tutorial: " + Lua.to_text(Lua._arg(a, 0)))
		return [])
	h.set_value("MusicPlay", func(a: Array) -> Array:
		_note("music " + Lua.to_text(Lua._arg(a, 0)))
		return [])
	h.set_value("ConductorStart", func(a: Array) -> Array:
		_note("conductor " + Lua.to_text(Lua._arg(a, 0)))
		return [])
	for name in ["ActorEnableAI", "ActorSetAIBehavior", "ActorAddAITarget", "ActorSetTeam", "ActorSetInvulnerable",
			"ActorSetNoDamage", "ActorSetCollidable", "ActorSheathWeapons", "ActorSetIdleAnim", "ActorSetGuardObject",
			"QActorFaceActor", "QActorFaceSameAsActor", "QActorAnim", "QActorWalkToLocation", "QActorRunToLocation",
			"ActorSilenceBanter", "ActorSetConversationStatus", "ActorGizmoSetDisabled", "ActorSetTargetable",
			"ActorSetCannotBeTargetedByAI", "MinimapActivateMarker", "MinimapDeactivateMarker", "ActorPlayEffectGroup"]:
		var n: String = name
		h.set_value(n, func(a: Array) -> Array:
			_note("%s %s" % [n, " ".join(a.map(func(x: Variant) -> String: return _shown(x)))])
			return [])


static func _signed(v: int) -> int:
	return v - 0x100000000 if v >= 0x80000000 else v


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


func _say(conversation: String, id: Variant) -> void:
	if conversation.is_empty() or not g.call("has", conversation):
		return
	var speaker: Node3D = null
	if id is float and actors.has(id):
		var piece: Node3D = actors[id]["piece"]
		if piece != null and is_instance_valid(piece):
			speaker = piece
	_note("says " + conversation.get_file().get_basename())
	main.talk.call("say", conversation, main.walker, main.player_choice, main.world_actors, speaker)


func _marker_sno(id: Variant, tag: int, group: int) -> Variant:
	if not (id is float and actors.has(id)):
		return null
	var tags: Dictionary = actors[id]["marker"].get("tags", {})
	if not tags.has(tag):
		return null
	return String(g.call("sno_name", group, int(tags[tag])))


## The nearest live actor to the hero whose actor (or marker) name is `name`; nil when none.
func _named(name: String) -> Variant:
	var best: Variant = null
	var gap := 1e18
	var lower := name.to_lower()
	for id: float in actors:
		var a: Dictionary = actors[id]
		if a["deleted"] or String(a["name"]).to_lower() != lower:
			continue
		var d := _position(id).distance_squared_to(_position(PLAYER))
		if d < gap:
			gap = d
			best = id
	return best


## The actors near an actor (in place of the markers' links, which we do not read): those within 40
## of it, in a group when one is named.
func _linked(id: Variant, group: String) -> Array:
	if not (id is float and actors.has(id)):
		return []
	var at := _position(id)
	var gh := hash33_ci(group) if not group.is_empty() else 0
	var out := []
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
