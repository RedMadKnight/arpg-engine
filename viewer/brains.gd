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
## - an entry whose condition 0 found the hero makes the hero its target, kept out to that
##   distance (`sight`);
## - target types 0, 3, 5, 17, 18 and 32 (the commonest with conditions 0 and 4) are the monster's
##   foe, here the hero; type 6 (corpses for the zombies) and the rest find nothing here;
## - a condition we do not know holds no more: the entries that need it are not taken.
## The entry taken: among those whose conditions hold and whose cool-down has passed, the highest
## priority, ties chosen at random by weight. What its power does (`kind_of`) goes by the power's
## name: our own reading too.

const FOE_TARGETS := [0, 3, 5, 17, 18, 32]
const SLOTS := 8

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
		if now < float(ready.get(i, 0.0)) or not _holds(e, seen):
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
			_:
				unknown[kind] = int(unknown.get(kind, 0)) + 1
				return false
	return true


## What an entry's power makes the monster do (our reading of the power names): "attack" (a melee
## weapon or skill), "ranged", "close" (go to the target), "wander", "away", "circle", "idle", or ""
## (no power: the entry only switches state).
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
	if n.begins_with("ai_runaway") or n.contains("flee"):
		return "away"
	if n.begins_with("ai_circle") or n.begins_with("ai_runnearby"):
		return "circle"
	if n.begins_with("ai_") or n.contains("eat") or n.contains("summon"):
		return "idle"
	if n.contains("projectile") or n.contains("ranged") or n.contains("missile") or n.contains("spit"):
		return "ranged"
	return "attack"
