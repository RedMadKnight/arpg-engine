## The hero's story: where it is in the act's quests, which quest ranges hold, and what moves a quest on
## (the quests' objectives, from D3Game.quest_info; the act's quest order from D3Game.act_info).
##
## Our reading of the data (no rule of the game's own is known to us):
## - A quest's steps follow each other from its unassigned set ("next_step") on; a set whose next step
##   is none of its steps (one of its completion steps) ends the quest, and the act's next quest
##   becomes the current one, waiting for its unassigned set. A set whose next step is negative (-1,
##   -2, -3) is skipped whole, as the game does: its objectives never count and it moves nothing.
## - A quest range part (start quest and step, end quest and step) holds from its start to its end,
##   both included (a range from step 27 to 27 is that step; the Wretched Queen, from 66 to 27, is
##   there to be killed in 27; with the end left out Rumford would be nowhere in 27). A start without
##   a quest is the end's quest; a step that is not one of the quest's steps or completion steps is
##   its beginning (as -1); a completion step and -3 its end.
## - Objectives (the game's rules, D3_opis braki 39): when a step is entered every counter of its
##   objectives, bonus sets and failure sets is 0; only what happens while it is current counts (a
##   conversation heard before, a flag set before, a quest complete before do not). After a step change
##   the hero's world and level area are told again (objectives 6 and 4 of the new step hold where it
##   stands). An objective passes when its counter is at least param_2 and not 0; the counted kinds
##   (1 an item of its GBID picked up or given, 2 a monster of that actor killed, 3 an actor used, 13
##   an event of that exact name, 14 a monster of the group killed, 15 one of the family, 16 an elite
##   pack in the level area, 17 any monster in the level area or one below it) add one an event, up to
##   param_2; the others are 1 once it happens (0 a conversation ended, 4 a level area entered (none:
##   the quest's own), 5 a scene, 6 a world, 7 a trigger (by its marker's name), 8 a quest completed, 9
##   a player flag, 10 a timed event over, 11 a group killed, 12 a game flag, 18 a world cleared).
## - Each event goes to the current step's bonus sets, then its sets in data order; the first set whose
##   objectives all pass moves the quest on. Then its failure sets: one whose conditions all happened
##   (count at least param_2, a hero's death at least param_1) fails the quest, which takes no more
##   events (ours: until the game is left).
## - The story is the five acts' quests one after the other (each act's act_info list, in act order):
##   the last quest of an act done, the next act's first quest waits, and act_reached tells main to
##   take the hero to that act's start.
## - Side quests: the quests of type 2 (EVENT_TYPE: the dungeons' and the roads' events, the NPCs met
##   on the way) wait, every one, for their unassigned set (a trigger entered, a script's event, a
##   conversation, a world entered); met, the quest starts and goes on as a story quest does, outside
##   the story's order. Only the ones started are kept in `state` (and the save). Ours: the other
##   types (bounties 5, set dungeons 8 and 9, challenges 4) are left out.
extends RefCounted

signal changed  # the step of some quest moved (ranges may have changed)
signal step_completed(quest: String, step: int)  # a step's objectives met: its reward is due
signal act_reached(act: int)  # (comment below)
signal act_end_due(event: String)  # a step waits for the game's own end of an act (Act4Done...): main sends it
signal quest_done(quest: String)  # a quest complete (the scripts' Quest Completed)  # the story has gone on into another act (0 Act I .. 4 Act V)
signal quest_failed(quest: String)  # a failure set of its step happened whole: it takes no more events
signal bonus_completed(quest: String, step: int, index: int)  # a bonus set of the step met

const ACTS := ["Act\\A1.act", "Act\\A2.act", "Act\\A3.act", "Act\\A4.act", "Act\\A5.act"]

const STORY_STEP := 1000
const SIDE_TYPE := 2
const BOUNTY_TYPE := 5  # Adventure Mode's bounties (main.gd picks them; they wait as side quests do)
## The objectives that decide a bounty's set: any one of them met completes it; entering an area (4)
## and killing any monster in one (17) only count towards it. Ours, kept against the game's rule (a set
## needs all of its objectives): the bounties' kill sets hold both the area's kill count (17, param_2
## 50 to 150) and the unique (2), and a bounty is done with its unique. A set with none of these needs all.
const BOUNTY_DECIDING := [0, 2, 3, 8, 11, 13, 14, 18]
const START := -1
const DONE := -3
const NO_STEP := -2
## The objective kinds counted (+1 an event, up to param_2); the others are set to 1 when they happen.
const COUNTED := [1, 2, 3, 13, 14, 15, 16, 17]
const WORLD_CLEARED := 18
const HERO_DIED := 1  # failure condition kind: a hero died (its count also at least param_1)

var g: Object = null
var story: Array = []          # quest paths in the acts' order
var act_of := {}               # quest path -> its act (0..4)
var act_starts: Array = []     # per act: {"world", "entrance"} (act_info start_world, start_entrance)
var side: Array = []           # the side quests' paths (type 2), waiting while not in `state`
var world := ""                # the world the hero is in (main sets it as one is built)
var side_world := {}           # a side quest under way -> the world it began in (ours; not saved)
var infos := {}                # path -> quest_info
var state := {}                # path -> step uid (-1 waiting for its unassigned set, -3 complete)
var progress := {}             # "quest|step|set|objective" -> count (bonus sets "b<i>", failure sets "f<i>")
var failed := {}               # quests failed (path -> true): they take no more events (ours: not saved)
## The level area the hero stands in (scripting entered_area): told again with `world` after a step change.
var area := ""
var flags := {}                # game flags set (name -> true)
var heard := {}                # conversations played (path -> true)
var ranges := {}               # quest range path -> its parts (quest_range_info), cached
var log: Array[String] = []
var _orders := {}              # quest -> step_order, cached
var _place_now := -1           # current_place, cached until the state changes
var _active := {}              # range path -> range_active, cached until the state changes
var _talk_waits := {}          # range path -> waits_for_talk, cached until the state changes
var _moved := false            # a step changed in this event: the world and the area are told again
var _depth := 0                # happened() nesting (a quest complete is an event of its own)


func _init() -> void:
	changed.connect(_forget)


func _forget() -> void:
	_place_now = -1
	_active.clear()
	_talk_waits.clear()


func setup(game: Object, acts: Array = ACTS) -> void:
	g = game
	story = []
	act_of = {}
	act_starts = []
	for i in acts.size():
		var act_info: Dictionary = g.call("act_info", acts[i])
		act_starts.append({"world": String(act_info.get("start_world", "")), "entrance": int(act_info.get("start_entrance", -1))})
		for q: Variant in act_info.get("quests", []):
			if not String(q).is_empty() and not act_of.has(String(q)):
				story.append(String(q))
				act_of[String(q)] = i
	side = []
	if acts == ACTS:  # the whole game (a test's own acts: no side quests)
		for q: Variant in g.call("list", "Quest" + char(92) + "*"):
			var path := String(q)
			if not act_of.has(path) and int(info(path).get("type", -1)) == SIDE_TYPE:
				side.append(path)


## Adventure Mode: the bounties picked for the game wait as the side quests do (their unassigned set,
## Enter Level Area, starts them); the campaign's side quests do not.
func use_bounties(list: Array) -> void:
	side = list.filter(func(q: String) -> bool: return not state.has(q))
	changed.emit()


## The quests that can move now: those with a state not complete, and the side quests still waiting.
func open() -> Array:
	var out: Array = state.keys().filter(func(q: String) -> bool: return int(state[q]) != DONE and not failed.has(q))
	for q: String in side:
		if not state.has(q):
			out.append(q)
	return out


## The sets a quest waits on now: its unassigned set before it starts, else its step's.
func open_sets(quest: String) -> Array:
	var step := int(state.get(quest, START))
	return info(quest).get("unassigned", []) if step == START else _sets_of(quest, step)


## A side quest under way (started, not complete) in the world it began in, "" when none: the tracker
## shows it first. Elsewhere the act's quest shows (an event of the cathedral does not hide it in town).
func current_side() -> String:
	for q: String in state:
		if int(state[q]) >= 0 and not act_of.has(q) and side.has(q) and not world.is_empty() \
				and String(side_world.get(q, "")) == world:
			return q
	return ""


## A new hero's state: the act's first quest waits for its first conversation.
func begin() -> void:
	state.clear()
	progress.clear()
	failed.clear()
	flags.clear()
	heard.clear()
	if not story.is_empty():
		state[story[0]] = START
	changed.emit()


## The state as the hero's save keeps it: [{quest, step}], and back.
func saved() -> Array:
	var out := []
	for q: String in state:
		out.append({"quest": q, "step": int(state[q])})
	return out


func restore(quests: Array, game_flags: Array = []) -> void:
	state.clear()
	progress.clear()
	failed.clear()
	flags.clear()
	for e: Dictionary in quests:
		var q: Variant = e.get("quest", "")
		if q is String and not String(q).is_empty():
			state[q] = int(e.get("step", START))
	for f: Variant in game_flags:
		flags[String(f)] = true
	if state.is_empty():
		begin()
		return
	changed.emit()


func info(quest: String) -> Dictionary:
	if not infos.has(quest):
		infos[quest] = g.call("quest_info", quest) if g != null else {}
	return infos[quest]


## The quest's steps in the order they follow each other.
func step_order(quest: String) -> Array:
	if _orders.has(quest):
		return _orders[quest]
	var q := info(quest)
	var by_uid := {}
	for st: Dictionary in q.get("steps", []):
		by_uid[int(st["uid"])] = st
	var order := []
	var todo := []
	for s: Dictionary in q.get("unassigned", []):
		todo.append(int(s["next_step"]))
	while not todo.is_empty():
		var uid: int = todo.pop_front()
		if order.has(uid) or not by_uid.has(uid):
			continue
		order.append(uid)
		for s: Dictionary in by_uid[uid]["sets"]:
			todo.append(int(s["next_step"]))
	for uid: int in by_uid:  # steps no set leads to, last
		if not order.has(uid):
			order.append(uid)
	_orders[quest] = order
	return order


func _step_place(quest: String, step: int) -> int:
	if step == START:
		return 0
	var order := step_order(quest)
	var at := order.find(step)
	if at >= 0:
		return at + 1
	if step == DONE or step == NO_STEP or (info(quest).get("completion_steps", PackedInt32Array()) as PackedInt32Array).has(step):
		return STORY_STEP - 1
	return 0


## A place in the story: the act's quests one after the other, each quest's steps in order. A quest
## outside the act: -1.
func place(quest: String, step: int) -> int:
	var qi := story.find(quest)
	if qi < 0:
		return -1
	return qi * STORY_STEP + _step_place(quest, step)


## Where the hero is: the furthest act quest it has a state in.
func current_place() -> int:
	if _place_now >= 0:
		return _place_now
	var best := 0
	for q: String in state:
		var p := place(q, int(state[q]))
		best = maxi(best, p)
	_place_now = best
	return best


## The act quest the hero is on (the furthest one not complete), "" when none.
func current_quest() -> String:
	var best := ""
	var best_at := -1
	for q: String in state:
		var at := story.find(q)
		if at > best_at and int(state[q]) != DONE:
			best_at = at
			best = q
	return best


func range_parts(path: String) -> Array:
	if not ranges.has(path):
		ranges[path] = g.call("quest_range_info", path) if g != null else []
	return ranges[path]


## Whether a quest range has just begun at a step that waits for a conversation: its quest stands at
## the range's start step (a step of its own: not -1, the quest's very beginning) and that step's
## objectives ask for a conversation not yet had in it. Its monsters then hold back until the talk is
## had (main _held_for_talk): the game puts them out when the talk is offered (the Wretched Mother
## outside New Tristram's gate with the captain's talk, both from GotToBarricade), the player meets
## them after it. Ours: no rule of the game's is known to us.
func waits_for_talk(path: String) -> bool:
	if path.is_empty():
		return false
	if not _talk_waits.has(path):
		_talk_waits[path] = _waits_for_talk(path)
	return _talk_waits[path]


func _waits_for_talk(path: String) -> bool:
	for part: Dictionary in range_parts(path):
		var q := String(part["start_quest"])
		if q.is_empty():
			q = String(part["end_quest"])
		var step := int(part["start_step"])
		if q.is_empty() or step < 0 or int(state.get(q, START)) != step:
			continue
		var sets := _sets_of(q, step)
		for si in sets.size():
			if int(sets[si]["next_step"]) < 0:
				continue
			for o: Dictionary in sets[si]["objectives"]:
				if int(o["kind"]) == 0 and not objective_met(q, si, o):
					return true
	return false


## Whether a quest range holds now. A quest outside the act counts by its own state.
func range_active(path: String) -> bool:
	if path.is_empty():
		return true
	if not _active.has(path):
		_active[path] = _range_active(path)
	return _active[path]


func _range_active(path: String) -> bool:
	var parts := range_parts(path)
	if parts.is_empty():
		return false
	var now := current_place()
	for part: Dictionary in parts:
		var end_q := String(part["end_quest"])
		var start_q := String(part["start_quest"])
		if start_q.is_empty():
			start_q = end_q
		var start_step := int(part["start_step"])
		var end_step := int(part["end_step"])
		if start_q.is_empty():
			return true  # no quest on either side
		if story.has(start_q) and (end_q.is_empty() or story.has(end_q)):
			var from := place(start_q, start_step)
			var to := place(end_q, end_step) if not end_q.is_empty() else 1 << 30
			if now >= from and now <= to:  # both ends inclusive
				return true
			continue
		# a quest outside the act: its own state
		var q := start_q
		if not state.has(q):
			continue
		var at := _step_place(q, int(state[q]))
		var lo := _step_place(q, start_step)
		var hi := _step_place(end_q, end_step) if end_q == q else STORY_STEP
		if at >= lo and at <= hi:
			return true
	return false


func step_is_current(quest: String, step_name_or_uid: Variant) -> bool:
	if not state.has(quest):
		return false
	var cur := int(state[quest])
	if step_name_or_uid is String:
		for st: Dictionary in info(quest).get("steps", []):
			if int(st["uid"]) == cur:
				return String(st["name"]).to_lower() == String(step_name_or_uid).to_lower()
		return false
	return cur == int(step_name_or_uid)


## Whether the quest has gone past a step (by name or uid): it is further on in the step order.
func step_is_done(quest: String, step_name_or_uid: Variant) -> bool:
	if not state.has(quest):
		return false
	var uid := -1
	if step_name_or_uid is String:
		for st: Dictionary in info(quest).get("steps", []):
			if String(st["name"]).to_lower() == String(step_name_or_uid).to_lower():
				uid = int(st["uid"])
	else:
		uid = int(step_name_or_uid)
	if uid < 0:
		return false
	return _step_place(quest, int(state[quest])) > _step_place(quest, uid)


func step_name(quest: String) -> String:
	var cur := int(state.get(quest, START))
	if cur == START:
		return "(not started)"
	if cur == DONE:
		return "(complete)"
	for st: Dictionary in info(quest).get("steps", []):
		if int(st["uid"]) == cur:
			return String(st["name"])
	return str(cur)


func is_complete(quest: String) -> bool:
	return int(state.get(quest, START)) == DONE


## Something happened: kind "conversation" (path, ended), "monster" (actor path, killed), "actor"
## (actor path, used), "area" (level area path), "world" (world path), "group" (group name, killed),
## "group_member" (group name, a member killed), "monster_family" (family number), "elite_in_area" and
## "monster_in_area" (level area path), "flag" (game flag name), "player_flag", "event" (event name),
## "quest" (quest path, completed), "item" (item name, picked up or given), "hero_died", "item_used".
func happened(kind: String, what: String) -> void:
	if kind == "conversation":
		heard[what] = true
	if kind == "flag":
		flags[what] = true
	_depth += 1
	for q: String in open():
		var step := int(state.get(q, START))
		if not state.has(q) and not _side_touched(q, kind, what):
			continue  # a side quest still waiting: only what its start names can start it
		if step >= 0:
			_count_bonus(q, step, kind, what)
		var sets: Array = open_sets(q)
		for si in sets.size():
			var s: Dictionary = sets[si]
			if int(s["next_step"]) < 0 or (s["objectives"] as Array).is_empty():
				continue  # leads to no step: never counts, never moves the quest (the game skips it)
			if _count_set(q, step, si, s, kind, what):
				_enter(q, int(s["next_step"]))
				break
		if state.has(q) and int(state[q]) == step and not failed.has(q):
			_count_failures(q, step, kind, what)
	_depth -= 1
	if _depth == 0 and _moved:  # the game tells the quests again where each hero stands (not on load)
		_depth += 1
		var rounds := 0
		while _moved and rounds < 8:
			_moved = false
			rounds += 1
			if not world.is_empty():
				happened("world", world)
			if not area.is_empty():
				happened("area", area)
		_depth -= 1
		_moved = false


func _key(quest: String, step: int, set_name: String, o: Dictionary) -> String:
	return "%s|%d|%s|%d" % [quest, step, set_name, int(o["uid"])]


## The event counted on a set's objectives; whether they all pass now.
func _count_set(q: String, step: int, si: int, s: Dictionary, kind: String, what: String) -> bool:
	var done_all := true
	var bounty := int(info(q).get("type", -1)) == BOUNTY_TYPE and step != START
	var deciding := 0
	var decided := false
	for o: Dictionary in s["objectives"]:
		var key := _key(q, step, str(si), o)
		if _matches(q, o, kind, what):
			_count(key, o)
		var met := int(progress.get(key, 0)) >= _needed(o)
		if not met:
			done_all = false
		if bounty and int(o["kind"]) in BOUNTY_DECIDING:
			deciding += 1
			decided = decided or met
	if deciding > 0:
		done_all = decided
	return done_all


func _count(key: String, o: Dictionary) -> void:
	var kind := int(o["kind"])
	if kind in COUNTED:
		progress[key] = mini(int(progress.get(key, 0)) + 1, _needed(o))
	else:
		progress[key] = _needed(o)  # 1 (Kill All Monsters In World: none left, its counter at its most)


## Whether an objective of a quest's open set (its index in open_sets) has passed in the current step.
func objective_met(quest: String, set_index: int, o: Dictionary) -> bool:
	var step := int(state.get(quest, START))
	return int(progress.get(_key(quest, step, str(set_index), o), 0)) >= _needed(o)


## Bonus objective sets (step bonus_sets): counted as the sets are; met, they are done for the step.
func _count_bonus(q: String, step: int, kind: String, what: String) -> void:
	var bonus: Array = step_info(q, step).get("bonus_sets", [])
	for bi in bonus.size():
		var name := "b%d" % bi
		var done_key := "%s|%d|%s|done" % [q, step, name]
		var objectives: Array = bonus[bi]["objectives"]
		if progress.has(done_key) or objectives.is_empty():
			continue
		var all := true
		for o: Dictionary in objectives:
			var key := _key(q, step, name, o)
			if _matches(q, o, kind, what):
				_count(key, o)
			if int(progress.get(key, 0)) < _needed(o):
				all = false
		if all:
			progress[done_key] = 1
			log.append("%s: bonus %d" % [quest_name(q), bi])
			bonus_completed.emit(q, step, bi)


## Failure condition sets (step failures, the unassigned step's unassigned_failures): when every
## condition of one has happened, the quest fails.
func _count_failures(q: String, step: int, kind: String, what: String) -> void:
	var sets: Array = info(q).get("unassigned_failures", []) if step == START else step_info(q, step).get("failures", [])
	for fi in sets.size():
		var conditions: Array = sets[fi]
		if conditions.is_empty():
			continue
		var all := true
		for ci in conditions.size():
			var c: Dictionary = conditions[ci]
			var key := "%s|%d|f%d|%d" % [q, step, fi, ci]
			if _fails_on(c, kind, what):
				progress[key] = int(progress.get(key, 0)) + 1
			var need := maxi(int(c["param_2"]), 1)
			if int(c["kind"]) == HERO_DIED:
				need = maxi(need, int(c["param_1"]))
			if int(progress.get(key, 0)) < need:
				all = false
		if all:
			failed[q] = true
			log.append("%s failed" % quest_name(q))
			changed.emit()
			quest_failed.emit(q)
			return


## Failure condition kinds: 0 monster died, 1 hero died, 2 actor died, 3 timed event expired, 4 item
## used, 5 game flag set, 6 player flag set, 7 event received.
func _fails_on(c: Dictionary, kind: String, what: String) -> bool:
	var target := String(c.get("target", ""))
	var text := String(c.get("text_1", ""))
	match int(c["kind"]):
		0, 2:
			return kind == "monster" and target == what
		1:
			return kind == "hero_died"
		3:
			return kind == "timed" and (target.to_lower() == what.to_lower() \
					or target.get_file().get_basename().to_lower() == what.to_lower())
		4:
			return kind == "item_used" and (text == what or target == what)
		5:
			return kind == "flag" and text.to_lower() == what.to_lower()
		6:
			return kind == "player_flag" and text.to_lower() == what.to_lower()
		7:
			return kind == "event" and text == what
	return false


func quest_name(quest: String) -> String:
	return quest.get_file().get_basename()


## Whether something that happened bears on a waiting side quest's start: one of its unassigned
## objectives names it.
func _side_touched(quest: String, kind: String, what: String) -> bool:
	if kind.is_empty():
		return false
	for s: Dictionary in info(quest).get("unassigned", []):
		if int(s["next_step"]) < 0:
			continue
		for o: Dictionary in s["objectives"]:
			if _matches(quest, o, kind, what):
				return true
	return false


## A step's record (quest_info steps: name, uid, rewards, sets), {} when the quest has no such step.
func step_info(quest: String, step: int) -> Dictionary:
	for st: Dictionary in info(quest).get("steps", []):
		if int(st["uid"]) == step:
			return st
	return {}


func _sets_of(quest: String, step: int) -> Array:
	for st: Dictionary in info(quest).get("steps", []):
		if int(st["uid"]) == step:
			return st["sets"]
	return []


func _needed(o: Dictionary) -> int:
	if int(o["kind"]) in COUNTED:
		return maxi(int(o["param_2"]), 1)
	return 1


func _matches(quest: String, o: Dictionary, kind: String, what: String) -> bool:
	if kind.is_empty():
		return false
	var target := String(o["targets"][0])
	var text := String(o["text_1"])
	match int(o["kind"]):
		0:
			return kind == "conversation" and target == what
		2:
			return kind == "monster" and target == what
		3:
			return kind == "actor" and target == what
		4, 16, 17:
			var want := {4: "area", 16: "elite_in_area", 17: "monster_in_area"}[int(o["kind"])] as String
			if target.is_empty():  # none: the quest's own level area (a bounty's)
				target = String(info(quest).get("level_area", ""))
			return kind == want and not target.is_empty() and target.to_lower() == what.to_lower()
		5:
			return kind == "scene" and target.to_lower() == what.to_lower()
		10:
			return kind == "timed" and (target.to_lower() == what.to_lower() \
					or target.get_file().get_basename().to_lower() == what.to_lower())
		6:
			return kind == "world" and target == what
		7:
			return kind == "trigger" and text.to_lower() == what.to_lower()
		1:  # Possess Item: the item row (+0x20) is the item's GBID
			if kind != "item":
				return false
			var row := int(o.get("item", -1))
			return row == -1 or row == 0 or g == null or row == int(g.call("gbid", what))
		8:
			return kind == "quest" and target == what
		9:
			return kind == "player_flag" and text.to_lower() == what.to_lower()
		11:
			return kind == "group" and text.to_lower() == what.to_lower()
		14:
			return kind == "group_member" and text.to_lower() == what.to_lower()
		15:
			return kind == "monster_family" and int(o["param_1"]) != -1 and str(int(o["param_1"])) == what
		12:
			return kind == "flag" and text.to_lower() == what.to_lower()
		13:  # case-sensitive, as the game compares the event's name
			return kind == "event" and text == what
		WORLD_CLEARED:  # Kill All Monsters In World: main.gd says when a world's last foe dies
			return kind == "world_cleared" and target.to_lower() == what.to_lower()
	return false


func _enter(quest: String, step: int) -> void:
	var old := int(state.get(quest, START))
	if old >= 0:
		step_completed.emit(quest, old)
	var steps := step_order(quest)
	for key: String in progress.keys():  # the step entered: every counter of the quest back to 0
		if key.begins_with(quest + "|"):
			progress.erase(key)
	_moved = true
	if step < 0 or not steps.has(step):
		state[quest] = DONE
		log.append("%s complete" % quest.get_file().get_basename())
		var at := story.find(quest)
		var next_act := -1
		if at >= 0 and at + 1 < story.size() and not state.has(story[at + 1]):
			state[story[at + 1]] = START
			if int(act_of.get(story[at + 1], 0)) != int(act_of.get(quest, 0)):
				next_act = int(act_of[story[at + 1]])
		changed.emit()
		quest_done.emit(quest)
		happened("quest", quest)
		if next_act >= 0:
			act_reached.emit(next_act)
		return
	if old < 0 and not act_of.has(quest):
		side_world[quest] = world  # a side quest (an event) is shown where it began
	state[quest] = step
	log.append("%s: %s" % [quest.get_file().get_basename(), step_name(quest)])
	changed.emit()
	for e: String in act_ends_waiting():
		act_end_due.emit(e)


## The events "Act<N>Done" a current step waits for: the game sends them itself once an act's last
## boss is dead (Diablo's, Malthael's); no script of the data does (ours: main sends them).
func act_ends_waiting() -> Array:
	var out: Array = []
	for q: String in state:
		var step := int(state[q])
		if step < 0:
			continue
		for s: Dictionary in _sets_of(q, step):
			for o: Dictionary in s["objectives"]:
				var text := String(o["text_1"])
				if int(o["kind"]) == 13 and text.begins_with("Act") and text.ends_with("Done") \
						and text.trim_prefix("Act").trim_suffix("Done").is_valid_int() and not out.has(text):
					out.append(text)
	return out


## Dev: the quest moves to a step by hand.
func set_step(quest: String, step: int) -> void:
	state[quest] = step
	changed.emit()
