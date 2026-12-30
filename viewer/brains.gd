extends RefCounted
## Monster brains: a monster's AI behaviour (.aib, from its .mon: `monster_info` "brains", the first:
## the normal one) holds eight AI state slots (.ais): 0 idle, 1 suspicious, 2 aggressive, 3 fleeing,
## 4 to 6 custom, 7 setup; a brain whose idle slot is empty is not used. A state has two decision
## lists; only the first is chosen from. A decision (entry) has a priority, a weight, cool-up and
## cool-down times (ticks, 60 a second), a cool-down key (A to H, 0 to 7, shared by the monster's
## entries of that letter in any state; -1 its own), up to five conditions, a power to use and a state
## slot to switch to (`ai_behavior_info`, `ai_state_info`, read after d3sno's layouts).
##
## A new monster starts in its setup slot (7) when it has one, else idle (0). At each think the
## entries of its state and (out of its setup slot) of its merged AI states (merge, braki2 350) go by
## priority, highest first; within a priority every entry is tried, and when one or
## more pass one of them is taken by weight, else the next priority is tried. An entry is passed over
## when its weight is 0, it has no power and switches to an empty slot, its cool-up (rolled when its
## state was entered) or its cool-down has not passed, its power is on cool-down (a pack's: AI Pack
## Cooldown Time), its power wants a target there is not, or a condition fails. The cool-down of the
## one taken starts when its power starts (`started`; at once for an AI action or a switch).
## Conditions (`_holds`, params p0 to p3, times in seconds; on the condition's target, CONDITIONS):
## 0 in range [p0, p1 + its radius) (p1 0: the monster's awareness radius), 1 not; 2 life fraction
## in [p0, p1]; 3 random chance p0; 4 has a target, 58 has none; 5 the monster has the power as a
## skill; 6 time with no enemy in [p0, p1] (p1 <= 0: no end); 7 to 10 an ally died, it was warned, it
## was hit, it hit, within p0; 11 time in its state > p0; 19 / 20 the target rooted / not; 21
## summons < p0; 22, 23 its summons' total, and those alive within its awareness, under the caps;
## 37 resource fraction in [p0, p1]; 40 / 41 its power's buff not on / on the target (a script's buff;
## `buff_on`, set by main.gd); 64 / 65 its pack
## alive more / fewer than p0; 68 / 69 story / adventure mode; 74 / 75 the target's level >= / < p0;
## 76 time since it first turned aggressive at least p0 (no upper bound); 43 never. On the target's
## facts (main.gd _target_facts; braki2 123): 14 a normal monster (the hero: no), 15 not a large
## monster, 16 / 17 on walkable ground / not, 35 within p0 degrees of its facing turned by p1 degrees,
## 47 not a wreckable object (any target), 62 / 63 active / not (the hero: active), 73 on walkable
## ground, not burrowed or stealthed, 78 not in a rift (none inside a rift), 79 not in a boss
## encounter; 77 "in China" never; 61 no attacker slot reserved (main.gd attacker slots). Ours: 30 / 31 burrowed / not, 32 / 33 stealthed / not, 44 / 45 enraged / not read as "is" / "is
## not" (none is here); 34 / 36 in its special state / not; 28, 52 / 29 a walk in range / not (ours:
## straight); 24, 26 / 25, 27 on a "special" navigation cell / not; 67 it can be held; a condition not
## read fails.
## What its power does goes by the power's Brain Action Type (`act_of`); how an ordinary power is
## cast (a blow, a shot, a summoning) by its name too (`kind_of`, our reading).

## Condition and power target types: those that are the monster's enemy (here the hero, when it is
## on its target list): 0 primary enemy, 3 closest player (braki2 123: the hero within the monster's
## awareness radius in its state, on its list or not), 5 player to follow, 14 closest enemy in combat,
## 16 a spot behind the enemy, 17 closest enemy, 21 highest threat, 32 primary active enemy, 40 in
## front of the primary enemy; 18 the entry's power's own choice (custom_target, main.gd _custom_target;
## an ally's brain: its enemy); 2 itself; 1, 23, 33, 34 a friend (closest friend, same team,
## pack member, the pack's centre); 4, 15, 41 a spot of ground; 6, 30, 31 a corpse.
const FOE_TARGETS := [0, 3, 5, 14, 16, 17, 18, 21, 32, 40]
const POWER_GROUP := 29  # the powers' group of the game's ids
const CUSTOM_TARGET := 18
const SELF_TARGET := 2
const CLOSEST_PLAYER := 3  # not from the target list: the nearest player within its awareness radius (main.gd)
const FRIEND_TARGETS := [1, 23, 33, 34]
const PACK_TARGETS := [33, 34]  # of these, from the monster's elite pack only (braki2 119)
const GROUND_TARGETS := [4, 15, 41]
const CORPSE_TARGETS := [6, 30, 31]
const SLOTS := 8
const SETUP_SLOT := 7
const IDLE_SLOT := 0
const AGGRESSIVE_SLOT := 2
const RECENT := ["ally_died", "warned", "hit", "hit_someone"]  # conditions 7 to 10 (seen "ago")
const RECHOICES := 3  # a switch with no power is followed by up to 3 choices more in the same think
## Merged AI states (braki2 350): the monster file's generic attack groups' AI State tags merged for
## ever at set-up (0x20108 projectile, 0x20118 projectile 2, 0x20309 pie shockwave, 0x20407 pie breath,
## 0x20507 AoE nova, 0x20607 AoE targeted, 0x20707 summon, 0x20717 summon 2; AoE nova 2 0x20517 and
## AoE random 0x20807 are not in the set-up list described, so not merged here), a buff's states
## (PowerBuffAddAIStateMerge, while the buff is on) and a script's (ActorMergeAIState, for its seconds).
const GENERIC_AI_STATE_TAGS := [0x20108, 0x20118, 0x20309, 0x20407, 0x20507, 0x20607, 0x20707, 0x20717]
const MOST_MERGES := 64  # merged AI states read at one decision
const SETUP_SOURCE := -2.0  # the source of the set-up merges (no actor: kept apart from a script's -1)
const SkillsLib := preload("res://viewer/skills.gd")

## Power tags a monster's use of a power goes by (d3sno's tag table, power general tags).
const TAG_ATTACK_RADIUS := 0x50850     # Attack Radius (formula)
const TAG_USES_WARMUP := 0x5039e       # Uses Attack Warmup Time (default 1)
const TAG_IS_OFFENSIVE := 0x500a0      # IsOffensive (default 0)
const TAG_CLOSING_COOLDOWN := 0x503b8  # Causes Closing Cooldown (default 0)
const TAG_USES_WEAPON_RANGE := 0x5039f  # Uses Weapon Range (default 0)
const TAG_FORMULA := 4                 # a tag record's type when it holds a formula
const TAG_BRAIN_ACTION := 0x50400      # Brain Action Type (default -1: an ordinary power)
const TAG_ACTION_MIN := 0x51440        # AI Action Duration Min (seconds, default 1)
const TAG_ACTION_DELTA := 0x51450      # AI Action Duration Delta (default 0)
const TAG_NEARBY_MIN := 0x51280        # Run Nearby Distance Min (default 10)
const TAG_NEARBY_DELTA := 0x51290      # Run Nearby Distance Delta (default 0)
const TAG_FOLLOW_STOP := 0x88000       # Follow Stop Distance (default 9)
const TAG_FOLLOW_START := 0x89000      # Follow Start Distance (default 15)
const TAG_IN_FRONT := 0x8a000          # Run In Front Distance (default 3)
const TAG_PROJECTILE := 0x40100        # Projectile Actor
const TAG_PACK_COOLDOWN := 0x50059     # AI Pack Cooldown Time (seconds, default 0)
const TAG_SUMMON_ALIVE := 0x512a1      # Skeleton Summon Max Count (default -1: the .mon's)
const TAG_SUMMON_TOTAL := 0x512a2      # Skeleton Summon Max Total Count

## What a power with a Brain Action Type makes the monster do (it is never cast): 0 wander, 1 idle
## (turned to its target if it has one), 2 strafe (idles in this build), 3 circle the target, 4 run
## away from it, 5 close on it, 6 run to a spot near it, 7 wander (run), 8 circle it facing it,
## 9 and 19 follow it, 10 run in front of it, 11 and 12 a scripted path (not read here: it idles),
## 13 orbit (as 3), 14 stand looking at it, 15 return to its guard object (its home here), 16 wander
## (town walk), 17 back away facing it, 18 a minion's wander (about its home here).
const ACTIONS := {0: "wander", 1: "idle", 2: "idle", 3: "circle", 4: "away", 5: "close", 6: "nearby",
		7: "wander", 8: "strafe", 9: "follow", 10: "in_front", 11: "idle", 12: "idle", 13: "circle",
		14: "idle", 15: "home", 16: "wander", 17: "backpedal", 18: "wander", 19: "follow"}


## A power's tag: its General (else Contact0) record, a formula evaluated at `level`; `fallback`
## (the tag table's default) when the power has none.
static func power_tag(game: Object, power: String, tag: int, fallback: float, level := 1) -> float:
	if power.is_empty() or not bool(game.call("has", power)):
		return fallback
	var maps: Dictionary = SkillsLib.info_of(game, power).get("maps", {})
	for map: String in ["General", "Contact0"]:
		for r: Dictionary in maps.get(map, []):
			if int(r["tag"]) == tag:
				if int(r["type"]) == TAG_FORMULA:
					return SkillsLib.value(game, power, tag, level, [])
				return float(r["value"])
	return fallback


## What a monster's use of a power goes by, read once per power (its formulas at `level`, the first
## level asked for: ours): "radius" its Attack Radius, "warmup" whether a warm-up comes before it,
## "offensive" whether it starts the attack cooldown, "closing" whether it causes the closing cooldown;
## "action" its Brain Action Type, "duration" and "duration_delta" how long such an action lasts at
## least and more at random (seconds), "nearby" and "nearby_delta", "follow_stop", "follow_start",
## "in_front" its distances (game units), "shot" whether it has a Projectile Actor, "pack_cooldown"
## the seconds the rest of its user's pack may not use it.
static var power_specs := {}
static func power_spec(game: Object, power: String, level := 1) -> Dictionary:
	if not power_specs.has(power):
		power_specs[power] = {
			"radius": power_tag(game, power, TAG_ATTACK_RADIUS, 0.0, level),
			"warmup": power_tag(game, power, TAG_USES_WARMUP, 1.0) != 0.0,
			"offensive": power_tag(game, power, TAG_IS_OFFENSIVE, 0.0) != 0.0,
			"closing": power_tag(game, power, TAG_CLOSING_COOLDOWN, 0.0) != 0.0,
			"weapon_range": power_tag(game, power, TAG_USES_WEAPON_RANGE, 0.0) != 0.0,
			"action": int(power_tag(game, power, TAG_BRAIN_ACTION, -1.0)),
			"duration": power_tag(game, power, TAG_ACTION_MIN, 1.0, level),
			"duration_delta": power_tag(game, power, TAG_ACTION_DELTA, 0.0, level),
			"nearby": power_tag(game, power, TAG_NEARBY_MIN, 10.0, level),
			"nearby_delta": power_tag(game, power, TAG_NEARBY_DELTA, 0.0, level),
			"follow_stop": power_tag(game, power, TAG_FOLLOW_STOP, 9.0, level),
			"follow_start": power_tag(game, power, TAG_FOLLOW_START, 15.0, level),
			"in_front": power_tag(game, power, TAG_IN_FRONT, 3.0, level),
			"shot": power_tag(game, power, TAG_PROJECTILE, -1.0) > 0.0,
			"pack_cooldown": power_tag(game, power, TAG_PACK_COOLDOWN, 0.0, level),
		}
	return power_specs[power]


## How a power chooses its own target (type 18): "func" -1 none named (its user's enemy, or a friend for
## a power on allies only), 0 at random, 1 the closest, 2 the farthest, 3 at random among those with its
## buff, 4 among monsters not large, 5 the closest hurt, 6 the closest in a cone ahead; "enemies" and
## "allies" whom it may go to, "players" players only, "min" and "max" its range (0: no limit),
## "preferred" the range only preferred, "hurt" (a fraction of life), "pie" (degrees), "buffs": [the
## power (its own when none is named), the buff's index, whether only those without it] twice at most.
static var custom_specs := {}
static func custom_target(game: Object, power: String) -> Dictionary:
	if not custom_specs.has(power):
		var buffs: Array = []
		for t: Array in [[0x50462, 0x50461, 0x50460], [0x50466, 0x50467, 0x50468]]:
			var named := int(power_tag(game, power, t[0], -1.0))
			if named <= 0 and not buffs.is_empty():
				continue
			var path := "Power\\%s.pow" % String(game.call("sno_name", POWER_GROUP, named)) if named > 0 else power
			buffs.append([path, int(power_tag(game, power, t[1], 0.0)), power_tag(game, power, t[2], 0.0) != 0.0])
		custom_specs[power] = {"func": int(power_tag(game, power, 0x50420, -1.0)),
				"enemies": power_tag(game, power, 0x501b1, 0.0) != 0.0, "allies": power_tag(game, power, 0x501a1, 0.0) != 0.0,
				"players": power_tag(game, power, 0x50430, 0.0) != 0.0, "min": power_tag(game, power, 0x50440, 0.0),
				"max": power_tag(game, power, 0x50450, 0.0), "preferred": power_tag(game, power, 0x50463, 0.0) != 0.0,
				"hurt": power_tag(game, power, 0x50464, 0.0), "pie": power_tag(game, power, 0x50465, 0.0), "buffs": buffs}
	return custom_specs[power]


## What an entry's power makes the monster do: by its Brain Action Type (ACTIONS) when it has one;
## an ordinary power is cast: "ranged" when it has a Projectile Actor, else by its name (kind_of:
## a summoning, a treasure goblin's portal or cry, a buff on itself, a blow). "" for no power.
static func act_of(game: Object, power: String) -> String:
	if power.is_empty():
		return ""
	var spec := power_spec(game, power)
	var action := int(spec["action"])
	if action >= 0:
		return String(ACTIONS.get(action, "idle"))
	var kind := kind_of(power)  # (an AI_ power with no Brain Action Type still goes by its name)
	if kind == "attack" and spec["shot"]:
		kind = "ranged"
	return kind

var g: Object
var buff_on := Callable()  # (power, piece) -> whether a buff of the power's script is on it (conditions 40 / 41)
var states := {}   # AIState path -> its first decision list
var brains := {}   # AIBehavior path -> its slots (AIState paths, "" empty)
var unknown := {}  # condition kinds met that we do not read (for the log)


func _init(game: Object) -> void:
	g = game


## The slots of a monster's first brain, or [] when it has none that can be read or its idle slot is
## empty.
func slots_of(monster_info: Dictionary) -> Array:
	var list: Array = monster_info.get("brains", [])
	if list.is_empty():
		return []
	var path := String(list[0])
	if not brains.has(path):
		var info: Dictionary = g.call("ai_behavior_info", path) if g.call("has", path) else {}
		var slots: Array = Array(info.get("states", PackedStringArray()))
		brains[path] = slots if slots.size() > IDLE_SLOT and not String(slots[IDLE_SLOT]).is_empty() else []
	return brains[path]


## The AI state slots of the monster's AI behaviour of `kind` (0 normal, 1 escort follow, 2 escort
## lead, 3 guard object, 4 stalled, 5 stationary: `monster_info` "behaviors"); [] when it has none or
## its idle slot is empty.
func slots_of_behavior(monster_info: Dictionary, kind: int) -> Array:
	var list: Array = monster_info.get("behaviors", [])
	if kind < 0 or kind >= list.size() or String(list[kind]).is_empty():
		return []
	return slots_of({"brains": [list[kind]]})


func entries_of(state: String) -> Array:
	if state.is_empty():
		return []
	if not states.has(state):
		var info: Dictionary = g.call("ai_state_info", state) if g.call("has", state) else {}
		var decisions: Array = info.get("decisions", [])
		states[state] = decisions[0] if not decisions.is_empty() else []
	return states[state]


## The slot a monster starts in: its setup slot when filled, else idle (-1 when neither is).
static func first_slot(slots: Array) -> int:
	if slots.size() > SETUP_SLOT and not String(slots[SETUP_SLOT]).is_empty():
		return SETUP_SLOT
	return IDLE_SLOT if slots.size() > IDLE_SLOT and not String(slots[IDLE_SLOT]).is_empty() else -1


## Merges AI state `state` (a path) onto the monster for good (`until` 0) or until `until` (s), from
## `source` (an actor number, -1 none), owned by buff `buff` ("" none). The same source and state again
## only refreshes its end; a new one's entries get fresh cool-ups (rolled from `now`).
func merge(w: Dictionary, state: String, until: float, source: float, buff: String, now: float) -> void:
	if state.is_empty() or entries_of(state).is_empty():
		return
	var list: Array = w.get("merges", [])
	for m: Dictionary in list:
		if String(m["state"]) == state and float(m["source"]) == source and String(m["buff"]) == buff:
			# refreshed: one for good stays so, else the later end
			m["until"] = 0.0 if until == 0.0 or float(m["until"]) == 0.0 else maxf(until, float(m["until"]))
			return
	list.append({"state": state, "until": until, "source": source, "buff": buff})
	w["merges"] = list
	_roll_merged(w, state, now)


## Drops the merges buff `buff` owns (the buff is gone).
func unmerge_buff(w: Dictionary, buff: String) -> void:
	var list: Array = w.get("merges", [])
	for i in range(list.size() - 1, -1, -1):
		if String(list[i]["buff"]) == buff:
			list.remove_at(i)


## The merged states' entries' cool-ups rolled from `now` (one state's, or all of them).
func _roll_merged(w: Dictionary, state: String, now: float) -> void:
	var ready: Dictionary = w.get("merge_ready", {})
	for m: Dictionary in w.get("merges", []):
		if not state.is_empty() and String(m["state"]) != state:
			continue
		var list := entries_of(String(m["state"]))
		for i in list.size():
			var e: Dictionary = list[i]
			ready["%s|%d" % [String(m["state"]), i]] = now + (float(e["cool_up_min"]) + randf() * float(e["cool_up_delta"])) / 60.0
	w["merge_ready"] = ready


## Enters slot `slot`: its entries' cool-ups are rolled from `now` (the cool-downs, w "brain_cd",
## outlast the change); so are the merged states' entries'.
func enter(w: Dictionary, slot: int, now: float) -> void:
	w["brain_slot"] = slot
	w["state_since"] = now
	if slot >= AGGRESSIVE_SLOT and slot < SETUP_SLOT and not w.has("aggressive_at"):
		w["aggressive_at"] = now  # (condition 76: the first entry to any slot from aggressive up, braki2 357)
	var ready := {}
	var list := entries_of(String(w["brain_slots"][slot]))
	for i in list.size():
		var e: Dictionary = list[i]
		ready[i] = now + (float(e["cool_up_min"]) + randf() * float(e["cool_up_delta"])) / 60.0
	w["brain_ready"] = ready
	if not w.has("brain_cd"):
		w["brain_cd"] = {}
	_roll_merged(w, "", now)


## The cool-down key of entry `i` of AI state `state`: its letter's, shared, or its own.
static func _key(state: String, e: Dictionary, i: int) -> String:
	var letter := int(e["cool_down_kind"])
	if letter >= 0 and letter < 8:
		return "letter %d" % letter
	return "%s|%d" % [state, i]


## The entries chosen from now: the current state's, then (unless in the setup slot) every live merged
## state's ([entry, its state, its index, when its cool-up ends]); expired merges are dropped first.
func _candidates(w: Dictionary, now: float) -> Array:
	var state := String(w["brain_slots"][int(w["brain_slot"])])
	var ready: Dictionary = w["brain_ready"]
	var out: Array = []
	var list := entries_of(state)
	for i in list.size():
		out.append([list[i], state, i, float(ready.get(i, 0.0))])
	var merges: Array = w.get("merges", [])
	for i in range(merges.size() - 1, -1, -1):
		var until := float(merges[i]["until"])
		if until != 0.0 and now >= until:
			merges.remove_at(i)
	if int(w["brain_slot"]) == SETUP_SLOT or merges.is_empty():
		return out
	var merge_ready: Dictionary = w.get("merge_ready", {})
	var taken := {state: true}  # a state merged twice (two sources) is read once
	for k in mini(merges.size(), MOST_MERGES):
		var merged := String(merges[k]["state"])
		if taken.has(merged):
			continue
		taken[merged] = true
		var more := entries_of(merged)
		for i in more.size():
			out.append([more[i], merged, i, float(merge_ready.get("%s|%d" % [merged, i], 0.0))])
	return out


## The entry taken now, or {} when none passes. `seen`: what the monster knows (main.gd
## _brain_seen): "target" (a Callable: a target type -> {there, distance, radius, life, rooted,
## level}), "has_target", "alone_for", "aware" (its awareness radius now), "ago" (seconds since an
## ally died, it was warned, hit, hit someone), "summons", "summons_near", "summon_cap",
## "summon_alive_cap" (its .mon's), "skills" (its .mon skills' powers), "pack_alive", "adventure",
## "in_rift", "aggressive_for" (-1: never), "custom" (a Callable: a power -> the target it chooses itself). The one taken waits for `started` to begin its cool-down (an AI
## action or a switch begins it at once).
func decide(w: Dictionary, seen: Dictionary, now: float, only := Callable()) -> Dictionary:
	var list := _candidates(w, now)
	var cool: Dictionary = w["brain_cd"]
	var power_cd: Dictionary = w.get("power_cd", {})
	var best := -2147483648
	var picks: Array = []
	for i in list.size():
		var e: Dictionary = list[i][0]
		if int(e["weight"]) <= 0 or int(e["priority"]) < best or _goes_nowhere(e, w["brain_slots"]):
			continue
		if only.is_valid() and not bool(only.call(e)):
			continue  # (an ally's brain: only the entries it uses, main.gd _ally_swing)
		if now < float(list[i][3]) or now < float(cool.get(_key(String(list[i][1]), e, int(list[i][2])), -INF)):
			continue
		var power := String(e["power"])
		if not power.is_empty():
			if now < float(power_cd.get(power, -INF)):
				continue
			# an entry naming no target type (-1: the town zombies' ZombieMaleAttack melee) goes at its
			# primary enemy (ours; read as none, they stood by the hero and never struck)
			var aim := int(e["power_target"]) if int(e["power_target"]) >= 0 else 0
			if _wants_target(power) and not bool(_aim(seen, aim, power).get("there", false)):
				continue
		if not _holds(e, seen, w, now):
			continue
		var p := int(e["priority"])
		if p > best:
			best = p
			picks = [i]
		else:
			picks.append(i)
	if picks.is_empty():
		return {}
	var total := 0
	for i: int in picks:
		total += int(list[i][0]["weight"])
	var roll := randi() % total
	var chosen: int = picks[0]
	for i: int in picks:
		roll -= int(list[i][0]["weight"])
		if roll < 0:
			chosen = i
			break
	var e: Dictionary = list[chosen][0]
	# its cool-down (times 1 - AI_Cooldown_Reduction_Percent, clamped to [0.1, 2]: no reduction is
	# kept here, so 1)
	w["brain_pending"] = [_key(String(list[chosen][1]), e, int(list[chosen][2])), (float(e["cool_down_min"]) + randf() * float(e["cool_down_delta"])) / 60.0]
	var power := String(e["power"])
	if power.is_empty() or int(power_spec(g, power)["action"]) >= 0:
		started(w, now)
	return e


## The entry taken last has started (its power used, at once for an AI action): its cool-down begins.
## `at_least`: seconds the entry waits however short its own cool-down (a buff or summoning cast in
## place waits out its buff: main.gd _cast_done).
func started(w: Dictionary, now: float, at_least := 0.0) -> void:
	var pending: Array = w.get("brain_pending", [])
	if pending.size() == 2:
		(w["brain_cd"] as Dictionary)[pending[0]] = now + maxf(float(pending[1]), at_least)
	w.erase("brain_pending")


## Whether a power wants a target: an ordinary power and the AI actions that go by one (circle, away,
## close, run nearby, strafe, follow, in front, orbit, backpedal).
func _wants_target(power: String) -> bool:
	return int(power_spec(g, power)["action"]) in [-1, 3, 4, 5, 6, 8, 9, 10, 13, 17, 19]


## An entry with no power whose state switch names an empty slot does nothing (left out).
static func _goes_nowhere(e: Dictionary, slots: Array) -> bool:
	if not String(e["power"]).is_empty():
		return false
	var to := int(e["state_switch"])
	return to >= 0 and (to >= slots.size() or String(slots[to]).is_empty())


## The target of type `type` for an entry with `power`.
static func _aim(seen: Dictionary, type: int, power: String) -> Dictionary:
	if type == CUSTOM_TARGET and not power.is_empty() and seen.has("custom"):
		return (seen["custom"] as Callable).call(power)
	return (seen["target"] as Callable).call(type)


## Whether all of an entry's conditions pass (CONDITIONS in the header).
func _holds(e: Dictionary, seen: Dictionary, w: Dictionary, now: float) -> bool:
	var ago: Dictionary = seen.get("ago", {})
	for c: Dictionary in e["conditions"]:
		var kind := int(c["kind"])
		if kind == -1:
			continue
		var p: PackedFloat32Array = c["params"]
		var t := _aim(seen, int(c["target"]), String(e["power"]))
		var there := bool(t.get("there", false))
		var lo := minf(p[0], p[1])
		var hi := maxf(p[0], p[1])
		var power := String(c["power"]) if not String(c["power"]).is_empty() else String(e["power"])
		var ok := true
		match kind:
			0, 1:
				var far := p[1] if p[1] != 0.0 else float(seen.get("aware", 0.0))
				var d := float(t.get("distance", INF))
				ok = (there and d >= p[0] and d < far + float(t.get("radius", 0.0))) == (kind == 0)
			2:
				ok = there and float(t.get("life", 1.0)) >= lo and float(t.get("life", 1.0)) <= hi
			3:
				ok = randf() < p[0]
			4:
				ok = there
			58:
				ok = not there
			5:
				ok = String(e["power"]) in (seen.get("skills", []) as Array)
			6:
				var alone := float(seen.get("alone_for", 0.0))
				ok = not bool(seen.get("has_target", false)) and alone >= p[0] and (p[1] <= 0.0 or alone <= p[1])
			7, 8, 9, 10:
				ok = float(ago.get(RECENT[kind - 7], INF)) <= p[0]
			11:
				ok = now - float(w.get("state_since", now)) > p[0]
			19, 20:
				ok = (there and bool(t.get("rooted", false))) == (kind == 19)
			21:
				ok = int(seen.get("summons", 0)) < p[0]
			22:
				var total_cap := power_tag(g, power, TAG_SUMMON_TOTAL, -1.0)
				if total_cap == -1.0:  # (no tag: the .mon's; ours, as the tag table's default of 1 is not settled)
					total_cap = float(seen.get("summon_cap", 0))
				ok = total_cap > 0.0 and int(seen.get("summons", 0)) < total_cap
			23:
				var alive_cap := power_tag(g, power, TAG_SUMMON_ALIVE, -1.0)
				if alive_cap == -1.0:
					alive_cap = float(seen.get("summon_alive_cap", 0))
				ok = int(seen.get("summons_near", 0)) < alive_cap
			37:
				ok = there and float(t.get("resource", 1.0)) >= lo and float(t.get("resource", 1.0)) <= hi
			40, 41:  # its power's script buffs on the target (power_scripts has_power_buff; none there: not on)
				var on := there and t.get("piece") is Node3D and buff_on.is_valid() and bool(buff_on.call(power, t["piece"]))
				ok = on == (kind == 41)
			30, 31:  # burrowed or not, stealthed or not, enraged or not (spell_effects.gd)
				ok = bool(t.get("burrowed", false)) == (kind == 30)
			32, 33:
				ok = bool(t.get("stealthed", false)) == (kind == 32)
			44, 45:
				ok = bool(t.get("enraged", false)) == (kind == 44)
			64:
				ok = int(seen.get("pack_alive", 0)) > p[0]
			65:
				ok = int(seen.get("pack_alive", 0)) < p[0]
			68, 69:
				ok = bool(seen.get("adventure", false)) == (kind == 69)
			74, 75:
				ok = there and (float(t.get("level", 0)) >= p[0]) == (kind == 74)
			76:  # no upper bound; p1 is not used (braki2 123)
				var since := float(seen.get("aggressive_for", -1.0))
				ok = since >= 0.0 and since >= p[0]
			14:
				ok = there and bool(t.get("normal", false))
			15:
				ok = there and not bool(t.get("large", false))
			16, 17:
				ok = there and bool(t.get("walkable", true)) == (kind == 16)
			35:
				ok = there and absf(angle_difference(deg_to_rad(p[1]), float(t.get("bearing", 0.0)))) <= deg_to_rad(p[0])
			47:
				ok = there
			61:  # no attacker slot reserved on the target (main.gd _target_facts; none read: passes)
				ok = there and bool(t.get("no_slot", true))
			62, 63:
				ok = there and bool(t.get("active", true)) == (kind == 62)
			73:
				ok = there and bool(t.get("walkable", true))
			77:
				ok = false
			78:
				ok = there and not bool(seen.get("in_rift", false))
			79:
				ok = there and not bool(t.get("boss_fight", false))
			34, 36:  # its special state, or not in it (one that is not there: not in it): Maghda under her shield,
				# a burrowed one (braki2 _opis_ai_conditions_missing)
				var state: bool = there and (bool(t.get("burrowed", false)) or t.get("piece") is Node3D \
						and ((t["piece"] as Node3D).get_meta("spell", {}).has("shield") or (t["piece"] as Node3D).has_meta("special_state")))
				ok = state == (kind == 34)
			28, 52:  # its walk to the target in range (ours: straight), 29 not
				ok = there and _in_range(t, p, seen)
			29:
				ok = not there or not _in_range(t, p, seen)
			24, 26:  # the target on a navigation cell marked "special" (not read by the walk map: none is)
				ok = false
			25, 27:
				ok = true
			67:  # it can be held (ours: whether or not it is immune)
				ok = there
			43:
				ok = false
			_:
				unknown[kind] = int(unknown.get(kind, 0)) + 1
				ok = false
		if not ok:
			return false
	return true


static func _in_range(t: Dictionary, p: PackedFloat32Array, seen: Dictionary) -> bool:
	var far := p[1] if p[1] != 0.0 else float(seen.get("aware", 0.0))
	var d := float(t.get("distance", INF))
	return d >= p[0] and d < far + float(t.get("radius", 0.0))


## Whether a power's name (lower case) is an eating one (EatCorpse, ZombieEatStart, CryptChildEat): "eat"
## as a word of its own, not inside one (a MeleeAttack, a FireBreath took no blow before).
static var _eat_word: RegEx
static func _eating(n: String) -> bool:
	if _eat_word == null:
		_eat_word = RegEx.create_from_string("(^|[^a-z])eat|eat(corpse|start|stop)|zombieeat|childeat")
	return _eat_word.search(n) != null


## What an entry's power makes the monster do (our reading of the power names): "attack" (a melee
## weapon or skill), "ranged", "close" (go to the target), "wander", "away", "circle", "idle", or ""
## (no power: the entry only switches state), "portal" (a treasure goblin's portal out), "alert" (its cry).
static func kind_of(power: String) -> String:
	var n := power.get_file().get_basename().to_lower()
	if n.is_empty():
		return ""
	if n.begins_with("ai_wander"):
		return "wander"
	if n.begins_with("ai_close") or n.begins_with("ai_follow") or n.begins_with("ai_runto") or n.begins_with("ai_approach"):
		return "close"
	if n.contains("throwportal") or n.contains("useportal"):
		return "portal"  # a treasure goblin's way out (main.gd _escape)
	if n.contains("playalertsound"):
		return "alert"
	if n.begins_with("treasuregoblin"):
		return "idle"  # its setup and pause: no blow
	if n.begins_with("ai_runaway") or n.contains("flee"):
		return "away"
	if n.begins_with("ai_circle") or n.begins_with("ai_runnearby"):
		return "circle"
	if n.contains("shield") or n.contains("buff") or n.contains("aura") or n.contains("passive"):
		return "idle"  # a shield or aura on itself (Maghda's TriuneSummoner_Shield): no blow (ours)
	if n.contains("summon"):
		return "summon"
	if n.begins_with("ai_") or _eating(n):
		return "idle"
	if n.contains("laugh") or n.contains("taunt") or n.contains("emote") or n.contains("idle") or n.contains("cower"):
		return "idle"  # a laugh, a taunt: no blow (ours)
	if n.contains("projectile") or n.contains("ranged") or n.contains("missile") or n.contains("spit"):
		return "ranged"
	return "attack"
