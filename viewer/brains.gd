extends RefCounted
## Monster brains: a monster's AI behaviour (.aib, from its .mon: `monster_info` "brains") holds eight
## AI state slots (.ais); a state lists decisions (entries), each with a priority, a weight, cool-up
## and cool-down times, up to five conditions, a power to use and a state slot to switch to
## (`ai_behavior_info`, `ai_state_info`, read after d3sno's layouts).
##
## d3sno names none of the AI enums, so what the numbers mean is our own reading of the data, from
## how the 1120 states use them:
## - a state switch names a slot of the brain (slot 0 holds idle and wander states, 2 the attack
##   ones, 3 fleeing, 7 a setup; an empty slot is no switch);
## - condition 0: the target is between param 0 and param 1 units away; condition 1: it is not;
##   condition 2: the monster's own life is between param 0 and param 1 of its full life;
##   condition 4: the monster has a target; condition 6: it has had none for param 0 seconds;
##   conditions 22 and 23 (only on summoning entries): it may summon more (the caps are checked
##   when it summons);
## - an entry whose condition 0 found the hero makes the hero its target, kept out to that
##   distance (`sight`);
## - target types 0, 3, 5, 17, 18 and 32 (the commonest with conditions 0 and 4) are the monster's
##   foe, here the hero; type 6 (corpses for the zombies) and the rest find nothing here;
## - a condition we do not know holds no more: the entries that need it are not taken.
## The entry taken: among those whose conditions hold and whose cool-down has passed, the highest
## priority, ties chosen at random by weight. What its power does goes by the power's Brain Action
## Type (`act_of`); how an ordinary power is cast (a blow, a shot, a summoning) by its name too
## (`kind_of`, our reading).

const FOE_TARGETS := [0, 3, 5, 17, 18, 32]
const SLOTS := 8
const SkillsLib := preload("res://viewer/skills.gd")

## Power tags a monster's use of a power goes by (d3sno's tag table, power general tags).
const TAG_ATTACK_RADIUS := 0x50850     # Attack Radius (formula)
const TAG_USES_WARMUP := 0x5039e       # Uses Attack Warmup Time (default 1)
const TAG_IS_OFFENSIVE := 0x500a0      # IsOffensive (default 0)
const TAG_CLOSING_COOLDOWN := 0x503b8  # Causes Closing Cooldown (default 0)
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
static func power_tag(g: Object, power: String, tag: int, fallback: float, level := 1) -> float:
	if power.is_empty() or not bool(g.call("has", power)):
		return fallback
	var maps: Dictionary = SkillsLib.info_of(g, power).get("maps", {})
	for map: String in ["General", "Contact0"]:
		for r: Dictionary in maps.get(map, []):
			if int(r["tag"]) == tag:
				if int(r["type"]) == TAG_FORMULA:
					return SkillsLib.value(g, power, tag, level, [])
				return float(r["value"])
	return fallback


## What a monster's use of a power goes by, read once per power (its formulas at `level`, the first
## level asked for: ours): "radius" its Attack Radius, "warmup" whether a warm-up comes before it,
## "offensive" whether it starts the attack cooldown, "closing" whether it causes the closing cooldown;
## "action" its Brain Action Type, "duration" and "duration_delta" how long such an action lasts at
## least and more at random (seconds), "nearby" and "nearby_delta", "follow_stop", "follow_start",
## "in_front" its distances (game units), "shot" whether it has a Projectile Actor.
static var power_specs := {}
static func power_spec(g: Object, power: String, level := 1) -> Dictionary:
	if not power_specs.has(power):
		power_specs[power] = {
			"radius": power_tag(g, power, TAG_ATTACK_RADIUS, 0.0, level),
			"warmup": power_tag(g, power, TAG_USES_WARMUP, 1.0) != 0.0,
			"offensive": power_tag(g, power, TAG_IS_OFFENSIVE, 0.0) != 0.0,
			"closing": power_tag(g, power, TAG_CLOSING_COOLDOWN, 0.0) != 0.0,
			"action": int(power_tag(g, power, TAG_BRAIN_ACTION, -1.0)),
			"duration": power_tag(g, power, TAG_ACTION_MIN, 1.0, level),
			"duration_delta": power_tag(g, power, TAG_ACTION_DELTA, 0.0, level),
			"nearby": power_tag(g, power, TAG_NEARBY_MIN, 10.0, level),
			"nearby_delta": power_tag(g, power, TAG_NEARBY_DELTA, 0.0, level),
			"follow_stop": power_tag(g, power, TAG_FOLLOW_STOP, 9.0, level),
			"follow_start": power_tag(g, power, TAG_FOLLOW_START, 15.0, level),
			"in_front": power_tag(g, power, TAG_IN_FRONT, 3.0, level),
			"shot": power_tag(g, power, TAG_PROJECTILE, -1.0) > 0.0,
		}
	return power_specs[power]


## What an entry's power makes the monster do: by its Brain Action Type (ACTIONS) when it has one;
## an ordinary power is cast: "ranged" when it has a Projectile Actor, else by its name (kind_of:
## a summoning, a treasure goblin's portal or cry, a buff on itself, a blow). "" for no power.
static func act_of(g: Object, power: String) -> String:
	if power.is_empty():
		return ""
	var spec := power_spec(g, power)
	var action := int(spec["action"])
	if action >= 0:
		return String(ACTIONS.get(action, "idle"))
	var kind := kind_of(power)
	if kind in ["wander", "close", "away", "circle"]:
		kind = "attack"  # an ordinary power is cast, whatever its name
	if kind == "attack" and spec["shot"]:
		kind = "ranged"
	return kind

var g: Object
var states := {}   # AIState path -> its first decision list
var brains := {}   # AIBehavior path -> its slots (AIState paths, "" empty)
var unknown := {}  # condition kinds met that we do not read (for the log)


func _init(game: Object) -> void:
	g = game


## The slots of a monster's first brain, or [] when it has none that can be read.
func slots_of(monster_info: Dictionary) -> Array:
	var list: Array = monster_info.get("brains", [])
	if list.is_empty():
		return []
	var path := String(list[0])
	if not brains.has(path):
		var info: Dictionary = g.call("ai_behavior_info", path) if g.call("has", path) else {}
		var slots: Array = Array(info.get("states", PackedStringArray()))
		brains[path] = slots if slots.any(func(s: String) -> bool: return not s.is_empty()) else []
	return brains[path]


func entries_of(state: String) -> Array:
	if state.is_empty():
		return []
	if not states.has(state):
		var info: Dictionary = g.call("ai_state_info", state) if g.call("has", state) else {}
		var decisions: Array = info.get("decisions", [])
		states[state] = decisions[0] if not decisions.is_empty() else []
	return states[state]


## The first slot that holds a state (where a monster starts), or -1.
static func first_slot(slots: Array) -> int:
	for k in slots.size():
		if not String(slots[k]).is_empty():
			return k
	return -1


## Enters slot `slot`: its entries wait out their cool-up from `now`.
func enter(w: Dictionary, slot: int, now: float) -> void:
	w["brain_slot"] = slot
	var ready := {}
	var list := entries_of(String(w["brain_slots"][slot]))
	for i in list.size():
		var e: Dictionary = list[i]
		ready[i] = now + (float(e["cool_up_min"]) + randf() * float(e["cool_up_delta"])) / 60.0
	w["brain_ready"] = ready


## The entry taken now (`seen`: what the monster knows: has_target, distance, life (0 to 1),
## alone_for seconds), or {} when none holds. Its cool-down starts.
func decide(w: Dictionary, seen: Dictionary, now: float) -> Dictionary:
	var list := entries_of(String(w["brain_slots"][int(w["brain_slot"])]))
	var ready: Dictionary = w["brain_ready"]
	var best := -2147483648
	var picks: Array = []
	for i in list.size():
		var e: Dictionary = list[i]
		if now < float(ready.get(i, 0.0)) or not _holds(e, seen) or _goes_nowhere(e, w["brain_slots"]):
			continue
		var p := int(e["priority"])
		if p > best:
			best = p
			picks = [i]
		elif p == best:
			picks.append(i)
	if picks.is_empty():
		return {}
	var total := 0
	for i: int in picks:
		total += maxi(int(list[i]["weight"]), 1)
	var roll := randi() % total
	var chosen: int = picks[0]
	for i: int in picks:
		roll -= maxi(int(list[i]["weight"]), 1)
		if roll < 0:
			chosen = i
			break
	var e: Dictionary = list[chosen]
	ready[chosen] = now + (float(e["cool_down_min"]) + randf() * float(e["cool_down_delta"])) / 60.0
	return e


## An entry with no power whose state switch names an empty slot does nothing; taken, it would
## shadow the lower entries (the Wretched Mother's wander state switches to slot 1, empty, before
## slot 2, her attack): left out.
static func _goes_nowhere(e: Dictionary, slots: Array) -> bool:
	if not String(e["power"]).is_empty():
		return false
	var to := int(e["state_switch"])
	return to >= 0 and (to >= slots.size() or String(slots[to]).is_empty())


func _holds(e: Dictionary, seen: Dictionary) -> bool:
	for c: Dictionary in e["conditions"]:
		var kind := int(c["kind"])
		if kind == -1:
			continue
		var params: PackedFloat32Array = c["params"]
		var foe := int(c["target"]) in FOE_TARGETS
		# the distance conditions see the hero wherever it is (alive, on the same level): the zombies'
		# idle state turns to attack on a foe within 100 units, far beyond their idle radius
		var near: bool = foe and seen["hero_there"] and float(seen["distance"]) >= params[0] \
				and float(seen["distance"]) <= params[1]
		match kind:
			0:
				if not near:
					return false
			1:
				if near:
					return false
			2:
				if float(seen["life"]) < params[0] or float(seen["life"]) > params[1]:
					return false
			4:
				if not (foe and seen["has_target"]):
					return false
			6:
				if seen["has_target"] or float(seen["alone_for"]) < params[0]:
					return false
			22, 23:  # on the summoning entries only (Summon_Zombie_Vomit): our reading, "may summon
				pass  # more"; the summoning itself keeps to the monster's caps (main.gd _brain_summon)
			_:
				unknown[kind] = int(unknown.get(kind, 0)) + 1
				return false
	return true


## What an entry's power makes the monster do (our reading of the power names): "attack" (a melee
## weapon or skill), "ranged", "close" (go to the target), "wander", "away", "circle", "idle", or ""
## (no power: the entry only switches state), "portal" (a treasure goblin's portal out), "alert" (its cry).
## How far an entry saw the hero (the far end of its condition 0 on a foe), or 0.
static func sight(e: Dictionary) -> float:
	var far := 0.0
	for c: Dictionary in e["conditions"]:
		if int(c["kind"]) == 0 and int(c["target"]) in FOE_TARGETS:
			far = maxf(far, minf((c["params"] as PackedFloat32Array)[1], 200.0))
	return far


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
	if n.begins_with("ai_") or n.contains("eat"):
		return "idle"
	if n.contains("laugh") or n.contains("taunt") or n.contains("emote") or n.contains("idle") or n.contains("cower"):
		return "idle"  # a laugh, a taunt: no blow (ours)
	if n.contains("projectile") or n.contains("ranged") or n.contains("missile") or n.contains("spit"):
		return "ranged"
	return "attack"
