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
##   a quest is the story's beginning, whatever its step (D3_opis braki2 _opis_quest_range: Asheara at
##   the gate until Caldeum's first step, the refugee camp's waypoint until Belial's end). Ours: one
##   whose step comes before the end in the end's quest starts there (the dead at New Tristram's gate
##   come once Rumford has been talked to, the user's choice); a step that is not one of the quest's steps or completion steps is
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
## - A new game (the game's rules, D3_opis braki 40): a story quest resumes at the last resumable
##   step it reached (step flags bit 0 resumable or bit 6 selectable; the waiting state always), with
##   that step's objective counters only when its flags have bit 1 (save partial completion). Events,
##   pages of fate, challenges and bounties (NEVER_RESUMED) under way start over. Every story quest
##   before the furthest one kept is complete, the game flags of the objectives (12) of every set
##   passed are set again (and those of the current step counted), and the conversations of passed
##   Had Conversation objectives are heard. Ours: the hero's file keeps the very step (the game keeps
##   the resumable one), so a save from before reads the same; a quest outside the story (Adventure
##   Mode's) keeps its step; a quest of those types complete stays complete.
## - Side quests: the quests of type 2 (EVENT_TYPE: the dungeons' and the roads' events, the NPCs met
##   on the way) wait, every one, for their unassigned set (a trigger entered, a script's event, a
##   conversation, a world entered); met, the quest starts and goes on as a story quest does, outside
##   the story's order. Only the ones started are kept in `state` (and the save). Bounties (5): main picks
##   them. A set dungeon's (8 its bonuses, 9 the rest) wait while the hero is in the world their unassigned
##   set names, and are gone with it. Ours: challenges (4) are left out.
extends RefCounted

signal counted(left: int)  # one more of what a step counts: how many are left
signal changed  # the step of some quest moved (ranges may have changed)
signal quest_over(quest: String)  # it is complete, told before `changed`
signal step_completed(quest: String, step: int)  # a step's objectives met: its reward is due
signal act_reached(act: int)  # (comment below)
signal act_end_due(event: String)  # a step waits for the game's own end of an act (Act4Done...): main sends it
signal quest_done(quest: String)  # a quest complete (the scripts' Quest Completed)  # the story has gone on into another act (0 Act I .. 4 Act V)
signal quest_failed(quest: String)  # a failure set of its step happened whole: it takes no more events
signal bonus_completed(quest: String, step: int, index: int)  # a bonus set of the step met
signal step_entered(quest: String, step: int, old: int)  # a quest moved on to a step (not on load)

const ACTS := ["Act\\A1.act", "Act\\A2.act", "Act\\A3.act", "Act\\A4.act", "Act\\A5.act"]

const STORY_STEP := 1000
const SIDE_TYPE := 2
var _start_signs := {}  # quest -> _start_sign
const BOUNTY_TYPE := 5  # Adventure Mode's bounties (main.gd picks them; they wait as side quests do)
## The objectives that decide a bounty's set: any one of them met completes it; entering an area (4)
## and killing any monster in one (17) only count towards it. Ours, kept against the game's rule (a set
## needs all of its objectives): the bounties' kill sets hold both the area's kill count (17, param_2
## 50 to 150) and the unique (2), and a bounty is done with its unique. A set with none of these needs all.
const BOUNTY_DECIDING := [0, 2, 3, 8, 11, 13, 14, 18]
const SET_TYPES := [8, 9]  # a set dungeon's: its bonus objectives, and its kills, mastery, clock
var set_quests := {}       # a set dungeon's world (small letters) -> its quests
const START := -1
const DONE := -3
const NO_STEP := -2
## The objective kinds counted (+1 an event, up to param_2); the others are set to 1 when they happen.
const COUNTED := [1, 2, 3, 13, 14, 15, 16, 17]
const TOLD_COUNTS := [2, 3, 13, 14, 16, 17]  # kills, things used, events: the scripts hear of them (event 30)
const WORLD_CLEARED := 18
const HERO_DIED := 1  # failure condition kind: a hero died (its count also at least param_1)
## Quest types whose steps are never resumable: events, pages of fate, challenges, bounties.
const NEVER_RESUMED := [2, 3, 4, 5, 6]
const STEP_RESUMABLE := 1      # step flags bit 0
const STEP_SAVE_PARTIAL := 2   # bit 1: the save keeps the step's objective counters
const STEP_SHOW_METER := 16    # bit 4: the quest's meter is shown on this step
const STEP_SELECTABLE := 64    # bit 6

var g: Object = null
var story: Array = []          # quest paths in the acts' order
var act_of := {}               # quest path -> its act (0..4)
var act_starts: Array = []     # per act: {"world", "entrance"} (act_info start_world, start_entrance)
var side: Array = []           # the side quests' paths (type 2), waiting while not in `state`
var world := ""                # the world the hero is in (main sets it as one is built)
var laid := {}                 # the quests (lower case) whose own marker (type 29) stands in that world (main)
var story_side: Array = []     # the campaign's (side holds Adventure Mode's instead while it is played)
var side_world := {}           # a side quest under way -> the world it began in (ours; not saved)
var infos := {}                # path -> quest_info
var state := {}                # path -> step uid (-1 waiting for its unassigned set, -3 complete)
var progress := {}             # "quest|step|set|objective" -> count (bonus sets "b<i>", failure sets "f<i>")
var meters := {}               # quest under way -> its meter: 0..1, or a Callable that gives it (below 0: none)
var failed := {}               # quests failed (path -> true): they take no more events (ours: not saved)
var resume := {}               # quest -> the last resumable step it reached (what the save keeps)
## The level area the hero stands in (scripting entered_area): told again with `world` after a step change.
var area := ""
var flags := {}                # game flags set (name -> true)
var heard := {}                # conversations played (path -> true)
var ranges := {}               # quest range path -> its parts (quest_range_info), cached
## Adventure Mode: the game stands in an act of its own (3000) after the campaign's (range_active).
var open_world := false:
	set(on):
		open_world = on
		_forget()
var log: Array[String] = []
var _orders := {}              # quest -> step_order, cached
var _place_now := -1           # current_place, cached until the state changes
var _active := {}              # range path -> range_active, cached until the state changes
var _talk_waits := {}          # range path -> waits_for_talk, cached until the state changes
var slain := {}                # event or bounty under way -> {monster's actor: the world}, killed since it began for no step
var entered := {}              # event quest under way -> when its step began (ms)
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
			elif int(info(path).get("type", -1)) in SET_TYPES:
				for s: Dictionary in info(path).get("unassigned", []):
					for o: Dictionary in s["objectives"]:
						if int(o["kind"]) == 6:
							(set_quests.get_or_add(String((o["targets"] as Array)[0]).to_lower(), []) as Array).append(path)
	story_side = side.duplicate()


## The campaign: its own side quests wait again, after a game in Adventure Mode.
func use_story_sides() -> void:
	side = story_side.duplicate()
	_forget()


## A set dungeon's quests wait while its world is on; another world's are gone, however far they were.
func _set_quests_wait(in_world: String) -> void:
	var here: Array = set_quests.get(in_world.to_lower(), [])
	for w: String in set_quests:
		for q: String in set_quests[w]:
			if here.has(q):
				if not side.has(q):
					side.append(q)
			elif side.has(q) or state.has(q):
				side.erase(q)
				reset_quest(q)


## A quest back at its beginning, waiting (the scripts' Quest Reset).
func reset_quest(quest: String) -> void:
	for q: String in state.keys():
		# (ours: a set dungeon's only; the open world's scripts name the rifts' quests, which the engine runs itself)
		if q.to_lower() == quest.to_lower() and int(info(q).get("type", -1)) in SET_TYPES:
			state.erase(q)
			resume.erase(q)
			side_world.erase(q)
			failed.erase(q)
			meters.erase(q)
			for key: String in progress.keys():
				if key.begins_with(q + "|"):
					progress.erase(key)
			changed.emit()


## The set dungeon's quests under way here.
func set_quests_here() -> Array:
	return (set_quests.get(world.to_lower(), []) as Array).filter(func(q: String) -> bool: return int(state.get(q, START)) >= 0)


## Adventure Mode: the bounties picked for the game wait as the side quests do (their unassigned set,
## Enter Level Area, starts them); the campaign's side quests do not.
func use_bounties(list: Array) -> void:
	side = list.duplicate()  # (those under way too: the tracker shows them, current_side)
	changed.emit()


## A waiting quest whose start counts an event (a turn-in, objective 13): `n` of them already sent this
## game (the counters of a waiting quest are not kept from world to world).
func count_waiting(quest: String, n: int) -> void:
	if state.has(quest):
		return
	var sets: Array = info(quest).get("unassigned", [])
	for si in sets.size():
		for o: Dictionary in sets[si]["objectives"]:
			if int(o["kind"]) == 13:
				progress[_key(quest, START, str(si), o)] = mini(n, _needed(o))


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
				and String(side_world.get(q, "")) == world and not int(info(q).get("type", -1)) in SET_TYPES:
			return q
	return ""


## The meter of a quest under way (braki2 _opis_meter_plates_leftovers 1): `value` 0 .. 1, or a Callable
## asked for it each time (the life of an actor). The quest's own, kept from step to step, gone with it.
func set_meter(quest: String, value: Variant) -> void:
	for q: String in state:
		if int(state[q]) >= 0 and q.nocasecmp_to(quest) == 0:
			meters[q] = value
			return


## What a quest's meter shows now, 0 .. 1; -1 when its step shows none or no script has set it.
func meter(quest: String) -> float:
	if not meters.has(quest) or int(state.get(quest, START)) < 0 \
			or int(step_info(quest, int(state[quest])).get("flags", 0)) & STEP_SHOW_METER == 0:
		return -1.0
	var v: Variant = meters[quest]
	if v is Callable:
		v = (v as Callable).call() if (v as Callable).is_valid() else -1.0
	return -1.0 if float(v) < 0.0 else minf(float(v), 1.0)


## The side quest under way in this world whose meter is shown, "" when none.
func metered_side() -> String:
	for q: String in meters:
		if not act_of.has(q) and side.has(q) and not world.is_empty() \
				and String(side_world.get(q, "")) == world and meter(q) >= 0.0:
			return q
	return ""


## A new hero's state: the act's first quest waits for its first conversation.
func begin() -> void:
	meters.clear()
	state.clear()
	progress.clear()
	failed.clear()
	resume.clear()
	flags.clear()
	heard.clear()
	if not story.is_empty():
		state[story[0]] = START
	changed.emit()


## The state as the hero keeps it: [{quest, step, counters (the step's objective counters, set
## after set, when one is above 0)}], every quest at its very step (a world left for another keeps
## it so); restore(.., new_game) makes of it what the game resumes.
func saved() -> Array:
	var out := []
	for q: String in state:
		if int(info(q).get("type", -1)) in SET_TYPES:
			continue  # (a set dungeon is begun anew)
		var step := int(state[q])
		var e := {"quest": q, "step": step}
		if step >= 0:
			var kept := counters(q, step)
			if kept.any(func(c: int) -> bool: return c > 0):
				e["counters"] = kept
		out.append(e)
	return out


## The quests as kept (saved()). A new game resumes them as the game does: a story quest at its last
## resumable step (its counters kept only when that is its step and the step's flags have bit 1),
## events and bounties under way dropped, every story quest before the furthest one complete, the
## game flags and the conversations of the sets passed set again (_rebuild_flags; the saved game
## flags are left, ours: the hero's own, with a ":" (player flags, lore, quest items), are kept). A
## world changed in the same game keeps everything as it was.
func restore(quests: Array, game_flags: Array = [], new_game := false) -> void:
	state.clear()
	progress.clear()
	failed.clear()
	resume.clear()
	flags.clear()
	if new_game:
		meters.clear()  # (no save keeps them)
		slain.clear()
		heard.clear()  # (main adds the hero's own)
	var kept := {}  # quest -> its saved counters, when its step is the one kept
	for e: Dictionary in quests:
		var q: Variant = e.get("quest", "")
		if not (q is String) or String(q).is_empty():
			continue
		var step := int(e.get("step", START))
		if new_game and int(info(q).get("type", 0)) in NEVER_RESUMED and step != DONE:
			continue  # an event, a bounty under way: started over
		state[q] = step
		if new_game and step >= 0 and act_of.has(q):
			state[q] = resume_step(q)
		if int(state[q]) >= 0:
			resume[q] = resume_step(q)
		if e.has("counters") and int(state[q]) == step and (not new_game or not act_of.has(q) \
				or (int(step_info(q, step).get("flags", 0)) & STEP_SAVE_PARTIAL) != 0):
			kept[q] = e["counters"]
	if state.is_empty():
		begin()
		return
	for q: String in kept:
		_set_counters(q, int(state[q]), kept[q])
	if new_game:
		var furthest := -1  # the game's start: every story quest before the one kept is complete
		for q: String in state:
			furthest = maxi(furthest, story.find(q))
		for i in maxi(furthest, 0):
			state[story[i]] = DONE
		for f: Variant in game_flags:
			if String(f).contains(":"):
				flags[String(f)] = true
		_rebuild_flags()
	else:
		for f: Variant in game_flags:
			flags[String(f)] = true
	changed.emit()


## Where a new game with these saved quests begins while the furthest story quest waits to start, as restore()
## leaves it: the act's start override whose quest range holds then, else its default start: {"world",
## "entrance"}. {} when that quest is under way or done, or is its act's first.
func start_while_waiting(quests: Array, game_flags: Array) -> Dictionary:
	var t: RefCounted = (get_script() as GDScript).new()  # tried on a state of its own
	t.set("infos", infos)
	t.set("ranges", ranges)
	if story.is_empty():
		t.call("setup", g)
	else:
		t.set("g", g)
		t.set("story", story)
		t.set("act_of", act_of)
	t.call("restore", quests, game_flags, true)
	var order: Array = t.get("story")
	var at := -1
	for q: String in (t.get("state") as Dictionary):
		at = maxi(at, order.find(q))
	if at < 1 or int((t.get("state") as Dictionary)[order[at]]) != START:
		return {}
	var act := int((t.get("act_of") as Dictionary)[order[at]])
	if int((t.get("act_of") as Dictionary)[order[at - 1]]) != act:
		return {}
	var act_info: Dictionary = g.call("act_info", ACTS[act])
	for o: Dictionary in act_info.get("start_overrides", []):
		if not String(o["world"]).is_empty() and bool(t.call("range_active", String(o["quest_range"]))):
			return {"world": String(o["world"]), "entrance": int(o["entrance"])}
	var world_path := String(act_info.get("start_world", ""))
	return {} if world_path.is_empty() else {"world": world_path, "entrance": int(act_info.get("start_entrance", -1))}


## The step the save keeps for a quest: its step when resumable, else the last resumable one it
## reached (a state from before: the nearest resumable step before it in the step order), else waiting.
func resume_step(quest: String) -> int:
	var step := int(state.get(quest, START))
	if step < 0 or resumable(quest, step):
		return step
	if resume.has(quest):
		return int(resume[quest])
	var order := step_order(quest)
	for i in range(order.find(step) - 1, -1, -1):
		if resumable(quest, int(order[i])):
			return int(order[i])
	return START


## Whether the game can resume a quest at a step (step flags bit 0 or 6; waiting, always).
func resumable(quest: String, step: int) -> bool:
	if step == START:
		return true
	if int(info(quest).get("type", 0)) in NEVER_RESUMED:
		return false
	var st := step_info(quest, step)
	if not st.has("flags"):
		return true  # (a reader without the step flags: every step, as before)
	return (int(st["flags"]) & (STEP_RESUMABLE | STEP_SELECTABLE)) != 0


## A step's objective counters, set after set (the save's objective_state).
func counters(quest: String, step: int) -> Array:
	var out := []
	var sets := _sets_of(quest, step)
	for si in sets.size():
		for o: Dictionary in sets[si]["objectives"]:
			out.append(int(progress.get(_key(quest, step, str(si), o), 0)))
	return out


func _set_counters(quest: String, step: int, values: Array) -> void:
	var at := 0
	var sets := _sets_of(quest, step)
	for si in sets.size():
		for o: Dictionary in sets[si]["objectives"]:
			if at < values.size() and int(values[at]) > 0:
				progress[_key(quest, step, str(si), o)] = mini(int(values[at]), _needed(o))
			at += 1


## The game flags and conversations the quests' state says were had (on load): for each main quest,
## the Game Flag Set objectives (12) of every set passed (its next step reached; for a set leading to
## no step, its own step passed) and those of the current step counted; the Had Conversation
## objectives (0) of the sets passed, heard.
func _rebuild_flags() -> void:
	for q: String in state:
		if int(info(q).get("type", -1)) != 0:
			continue
		var cur := int(state[q])
		var here := _step_place(q, cur)
		var owned: Array = [[START, info(q).get("unassigned", [])]]
		for st: Dictionary in info(q).get("steps", []):
			owned.append([int(st["uid"]), st["sets"]])
		for pair: Array in owned:
			var own: int = pair[0]
			var sets: Array = pair[1]
			for si in sets.size():
				var next := int(sets[si]["next_step"])
				var passed := false
				if cur == DONE:
					passed = true
				elif cur != START:
					passed = own != cur and (here > _step_place(q, own) if next < 0 else here >= _step_place(q, next))
				for o: Dictionary in sets[si]["objectives"]:
					var counted := own == cur and cur >= 0 and int(progress.get(_key(q, cur, str(si), o), 0)) > 0
					if int(o["kind"]) == 12 and (passed or counted):
						flags[String(o["text_1"])] = true
					elif int(o["kind"]) == 0 and passed:
						heard[String(o["targets"][0])] = true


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
		if open_world and (story.has(end_q) or (end_q.is_empty() and story.has(start_q))):
			if end_q.is_empty() or _ends_act(end_q, int(part["end_step"])):
				return true
			continue
		if start_q.is_empty():
			start_q = end_q
		var start_step := int(part["start_step"])
		var end_step := int(part["end_step"])
		if start_q.is_empty():
			return true  # no quest on either side
		if story.has(start_q) and (end_q.is_empty() or story.has(end_q)):
			var from := place(start_q, start_step)
			var to := place(end_q, end_step) if not end_q.is_empty() else 1 << 30
			if String(part["start_quest"]).is_empty() and (start_step < 0 or from > to):
				from = 0  # no start: from the story's beginning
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


## In Adventure Mode a range of the campaign is judged by its end alone, as every act of it lies behind: it
## holds with no end, or when it ends with the last quest of its act completed, and is over otherwise
## (braki2 _opis_quest_range 4).
func _ends_act(quest: String, step: int) -> bool:
	var at := story.find(quest)
	return _step_place(quest, step) == STORY_STEP - 1 and step != NO_STEP \
			and (at == story.size() - 1 or act_of.get(story[at + 1]) != act_of.get(quest))


## Whether a range of the act's story lies behind the present step.
func range_past(path: String) -> bool:
	if path.is_empty():
		return false
	var parts := range_parts(path)
	if open_world:
		return not parts.is_empty() and not range_active(path) and parts.all(func(part: Dictionary) -> bool:
			return story.has(String(part["end_quest"])))
	var now := current_place()
	return not parts.is_empty() and parts.all(func(part: Dictionary) -> bool:
		var end_q := String(part["end_quest"])
		return story.has(end_q) and place(end_q, int(part["end_step"])) < now)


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


func step_name_of(quest: String, step: int) -> String:
	return String(step_info(quest, step).get("name", ""))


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


## The talks a quest's step waits for, not had yet (their paths).
func talks_awaited(quest: String) -> Array:
	var out := []
	var sets: Array = open_sets(quest)
	for si in sets.size():
		if int(sets[si]["next_step"]) >= 0:
			for o: Dictionary in sets[si]["objectives"]:
				if int(o["kind"]) == 0 and not objective_met(quest, si, o):
					out.append(String((o["targets"] as Array)[0]))
	return out


## The event quests under way that began in this world: quest -> its step.
func events_in(in_world: String) -> Dictionary:
	var out := {}
	for q: String in side_world:
		if String(side_world[q]) == in_world and int(state.get(q, START)) >= 0 and not failed.has(q) and int(info(q).get("type", -1)) == SIDE_TYPE:
			out[q] = int(state[q])
	return out


## Whether a quest (its path in small letters) is an event or a bounty under way, in whatever world it began.
func event_on(path: String) -> bool:
	return state.keys().any(func(q: String) -> bool:
		return q.to_lower() == path and int(state[q]) >= 0 and not failed.has(q) \
				and int(info(q).get("type", -1)) in [SIDE_TYPE, BOUNTY_TYPE])


func is_complete(quest: String) -> bool:
	return int(state.get(quest, START)) == DONE


## Whether a condition's test of a quest is met (braki2 382): `test` {"step": the step it must stand at
## (below 0: any), "completed" and "assigned": 1 it must be, 0 it must not, -1 either}. A quest not in the
## game is only "not assigned"; a bounty of the game counts as assigned from its beginning.
func condition_met(quest: String, test: Dictionary) -> bool:
	var assigned := int(test["assigned"])
	if not state.has(quest) and not (open_world and side.has(quest)):
		return assigned == 0
	var completed := int(test["completed"])
	return assigned != 0 and (completed < 0 or is_complete(quest) == (completed == 1)) \
			and (int(test["step"]) < 0 or int(state.get(quest, START)) == int(test["step"]))


## Whether an open step still waits for a conversation (objective 0).
func awaits_talk(conversation: String) -> bool:
	for q: String in open():
		var sets: Array = open_sets(q)
		for si in sets.size():
			if int(sets[si]["next_step"]) < 0:
				continue
			for o: Dictionary in sets[si]["objectives"]:
				if int(o["kind"]) == 0 and String((o["targets"] as Array)[0]) == conversation and not objective_met(q, si, o):
					return true
	return false


## Something happened: kind "conversation" (path, ended), "monster" (actor path, killed), "actor"
## (actor path, used), "area" (level area path), "world" (world path), "group" (group name, killed),
## "group_member" (group name, a member killed), "monster_family" (family number), "elite_in_area" and
## "monster_in_area" (level area path), "flag" (game flag name), "player_flag", "event" (event name),
## "quest" (quest path, completed), "item" (item name, picked up or given), "hero_died", "item_used".
func happened(kind: String, what: String) -> void:
	if kind == "monster":
		for q: String in state:
			if int(state[q]) >= 0 and int(info(q).get("type", -1)) in [SIDE_TYPE, BOUNTY_TYPE] and not _wants(q, kind, what):
				(slain.get_or_add(q, {}) as Dictionary)[what] = world
	if kind == "world":
		_set_quests_wait(what)
	if kind == "conversation":
		heard[what] = true
	if kind == "flag":
		flags[what] = true
	_depth += 1
	for q: String in open():
		var step := int(state.get(q, START))
		if not state.has(q) and (not _side_touched(q, kind, what) or _twin_laid(q)):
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
		if kind in TOLD_COUNTS:
			counted.emit(_needed(o) - int(progress[key]))
	else:
		progress[key] = _needed(o)  # 1 (Kill All Monsters In World: none left, its counter at its most)


## Whether an objective of a quest's open set (its index in open_sets) has passed in the current step.
func objective_met(quest: String, set_index: int, o: Dictionary) -> bool:
	var step := int(state.get(quest, START))
	return int(progress.get(_key(quest, step, str(set_index), o), 0)) >= _needed(o)


## The same of a bonus set of the current step (its index in bonus_sets).
func bonus_met(quest: String, bonus_index: int, o: Dictionary) -> bool:
	var step := int(state.get(quest, START))
	return progress.has("%s|%d|b%d|done" % [quest, step, bonus_index]) \
			or int(progress.get(_key(quest, step, "b%d" % bonus_index, o), 0)) >= _needed(o)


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
	if kind.is_empty() or not _start_kinds(quest).has(kind):
		return false
	for s: Dictionary in info(quest).get("unassigned", []):
		if int(s["next_step"]) < 0:
			continue
		for o: Dictionary in s["objectives"]:
			if _matches(quest, o, kind, what):
				return true
	return false


## Whether this world was laid with another event quest that starts just as this one does, and not with this
## one: Pandemonium's events have a twin for Adventure Mode, waiting for the same trigger, whose marker
## stands in the other mode's marker set.
func _twin_laid(quest: String) -> bool:
	if laid.is_empty() or laid.has(quest.to_lower()) or int(info(quest).get("type", -1)) != SIDE_TYPE:
		return false
	return side.any(func(q: String) -> bool:
		return q != quest and laid.has(q.to_lower()) and int(info(q).get("type", -1)) == SIDE_TYPE \
				and _start_sign(q) == _start_sign(quest))


## What a quest waits for to start, as one text.
func _start_sign(quest: String) -> String:
	if not _start_signs.has(quest):
		_start_signs[quest] = str((info(quest).get("unassigned", []) as Array).map(func(s: Dictionary) -> Array:
			return (s["objectives"] as Array).map(func(o: Dictionary) -> Array:
				return [o["kind"], o["text_1"], o["targets"], o["param_1"], o["param_2"]])))
	return _start_signs[quest]


## The kinds of happening (happened) that could start a side quest, by its unassigned objectives' kinds as
## _matches takes them: each kill asked hundreds of waiting quests about their every objective.
const KIND_NAMES := {0: "conversation", 1: "item", 2: "monster", 3: "actor", 4: "area", 5: "scene", 6: "world",
		7: "trigger", 8: "quest", 9: "player_flag", 10: "timed", 11: "group", 12: "flag", 13: "event",
		14: "group_member", 15: "monster_family", 16: "elite_in_area", 17: "monster_in_area",
		WORLD_CLEARED: "world_cleared"}
var _starts := {}  # quest -> {kind: true}


func _start_kinds(quest: String) -> Dictionary:
	if not _starts.has(quest):
		var kinds := {}
		var read := info(quest)
		for s: Dictionary in read.get("unassigned", []):
			for o: Dictionary in s["objectives"]:
				kinds[KIND_NAMES.get(int(o["kind"]), "")] = true
		if read.is_empty():
			return kinds  # not read yet
		_starts[quest] = kinds
	return _starts[quest]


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


## Whether the quest's current step has an objective this counts for.
func _wants(quest: String, kind: String, what: String) -> bool:
	return _sets_of(quest, int(state.get(quest, START))).any(func(s: Dictionary) -> bool:
		return int(s["next_step"]) >= 0 and (s["objectives"] as Array).any(func(o: Dictionary) -> bool:
			return _matches(quest, o, kind, what)))


## An event's or a bounty's step waiting for the death of one monster that died earlier in the same (the
## husband's ghost, slain before the last bowl is opened; the queen of the cove, whom the first idol calls and
## the bounty wants killed after the second) passes, SLAIN_WAIT after it began and with none of its kind
## alive (`lives`, actor -> bool), while the hero is in the world it died in. Ours: the game counts only what happens in the step, and is stuck there.
const SLAIN_WAIT := 20000  # (a scene may still put another out)


func pass_slain(now: int, lives: Callable) -> void:
	for q: String in slain.keys():
		var step := int(state.get(q, START))
		if step < 0 or failed.has(q):
			slain.erase(q)
			entered.erase(q)
			continue
		if not entered.has(q):  # (a step out of a save)
			entered[q] = now
		if now - int(entered[q]) < SLAIN_WAIT:
			continue
		var sets := _sets_of(q, step)
		for si in sets.size():
			if int(sets[si]["next_step"]) < 0:
				continue
			var counted := false
			for o: Dictionary in sets[si]["objectives"]:
				var who := String(o["targets"][0])
				if int(o["kind"]) == 2 and _needed(o) == 1 and String((slain[q] as Dictionary).get(who, "")) == world \
						and not objective_met(q, si, o) and not lives.call(who):
					_count(_key(q, step, str(si), o), o)
					(slain[q] as Dictionary).erase(who)  # for one step
					counted = true
			if counted:
				if _count_set(q, step, si, sets[si], "", ""):
					_enter(q, int(sets[si]["next_step"]))
					happened("", "")  # the next step is told where the hero stands
				else:
					changed.emit()
				break


## A step that waits for the death of a group killed before it began (the Leaper Ambush's two steps name one
## group) passes, SLAIN_WAIT after it began and with nothing of the group left or still to come (`dead`, group
## name -> bool). Only a group another step of the quest waits for too: any other may have a wave to come,
## put out by a scene. Ours, as pass_slain.
func pass_dead_groups(now: int, dead: Callable) -> void:
	for q: String in open():
		var step := int(state.get(q, START))
		if step < 0 or failed.has(q) or not entered.has(q) or now - int(entered[q]) < SLAIN_WAIT:
			continue
		var sets := _sets_of(q, step)
		for si in sets.size():
			if int(sets[si]["next_step"]) < 0:
				continue
			var counted := false
			for o: Dictionary in sets[si]["objectives"]:
				if int(o["kind"]) == 11 and _needed(o) == 1 and not objective_met(q, si, o) \
						and _waited_elsewhere(q, step, String(o["text_1"])) and dead.call(String(o["text_1"])):
					_count(_key(q, step, str(si), o), o)
					counted = true
			if counted:
				if _count_set(q, step, si, sets[si], "", ""):
					_enter(q, int(sets[si]["next_step"]))
					happened("", "")
				else:
					changed.emit()
				break


## Whether a step of the quest other than `step` waits for the death of this group.
func _waited_elsewhere(quest: String, step: int, group: String) -> bool:
	for s: int in step_order(quest):
		if s != step:
			for one: Dictionary in _sets_of(quest, s):
				for o: Dictionary in one["objectives"]:
					if int(o["kind"]) == 11 and String(o["text_1"]).to_lower() == group.to_lower():
						return true
	return false


func _enter(quest: String, step: int) -> void:
	var old := int(state.get(quest, START))
	entered[quest] = Time.get_ticks_msec()
	if old < 0:
		slain.erase(quest)
	if old >= 0:
		step_completed.emit(quest, old)
	var steps := step_order(quest)
	for key: String in progress.keys():  # the step entered: every counter of the quest back to 0
		if key.begins_with(quest + "|"):
			progress.erase(key)
	_moved = true
	if old < 0 or step < 0 or not steps.has(step):
		meters.erase(quest)
	if step < 0 or not steps.has(step):
		state[quest] = DONE
		resume.erase(quest)
		log.append("%s complete" % quest.get_file().get_basename())
		var at := story.find(quest)
		var next_act := -1
		if at >= 0 and at + 1 < story.size() and not state.has(story[at + 1]):
			state[story[at + 1]] = START
			if int(act_of.get(story[at + 1], 0)) != int(act_of.get(quest, 0)):
				next_act = int(act_of[story[at + 1]])
		quest_over.emit(quest)
		changed.emit()
		quest_done.emit(quest)
		happened("quest", quest)
		if next_act >= 0:
			act_reached.emit(next_act)
		return
	if old < 0 and not act_of.has(quest):
		side_world[quest] = world  # a side quest (an event) is shown where it began
	state[quest] = step
	step_entered.emit(quest, step, old)
	if resumable(quest, step):
		resume[quest] = step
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
