extends RefCounted
## Level areas (LevelArea .lvl, SNO group 22) and timed events (TimedEvent .tme): the records the game
## spawns by, as d3sno describes them (stage 42; Switch and X360 layout, the PS3's older one is not read).
##
## A level area's server data holds its gizmo spawns by gizmo location (what a gizmo location marker
## 0 to 51 may become: a choice of actors and encounters, weighted, with spawn counts, a chance of
## nothing and a quest it needs) and its spawn populations (weighted; each with how many spawn groups of
## each type it picks, and its groups: a distribution by density or an exact count, a chance, a team, a
## type and the monsters each spawns, with rarity, count and spread; the population's and each monster's
## farming multipliers, for the higher monster levels).

const GROUP_ACTOR := 1
const GROUP_ADVENTURE := 2
const GROUP_ENCOUNTER := 15
const GROUP_AREA := 22

const LOCATIONS := 52            # gizmo locations (marker types 50 to 101)
const MARKER_FIRST_LOCATION := 50

## Record sizes (Switch, X360).
const SERVER_SIZE := 864
const ENTRY_SIZE := 40
const CHOICE_SIZE := 20
const POPULATION_SIZE := 152
const GROUP_SIZE := 56
const ITEM_SIZE := 32

## Spawn group distribution, type and monster rarity (the game's enum values).
const DISTRIBUTION_DENSITY := 0
const DISTRIBUTION_EXACT := 1
const DISTRIBUTION_XP_DENSITY := 2
const RARITY_NORMAL := 0
const RARITY_CHAMPION := 1
const RARITY_RARE := 2
const RARITY_MINION := 3
const RARITY_UNIQUE := 4
const RARITY_BOSS := 7
const TEAM_MONSTERS := [10, 11, 12, 13]  # Monster 0 to 3

const TICKS_PER_SECOND := 60.0
const HEADER := 16  # the SNO file header; pairs count from its end

var _b: PackedByteArray
var _big := false


## A level area file's view: {flags, parent, gizmo_override, spawn_override (handles, 0 when none),
## gizmos {location: [entries]}, populations [...]}; {} when it is not one this reader knows.
static func parse(bytes: PackedByteArray) -> Dictionary:
	var r := new()
	return r._parse(bytes)


## A timed event's length in seconds (its ticks at 60 a second); -1 when unreadable.
static func timed_seconds(bytes: PackedByteArray) -> float:
	if bytes.size() < HEADER + 16:
		return -1.0
	var r := new()
	r._b = bytes
	r._big = _is_big(bytes)
	return r._i(HEADER + 0x0C) / TICKS_PER_SECOND


static func _is_big(bytes: PackedByteArray) -> bool:
	return bytes.size() >= 4 and bytes.decode_u32(0) == 0xEFBEADDE  # 0xDEADBEEF stored high byte first


func _i(at: int) -> int:
	if at < 0 or at + 4 > _b.size():
		return 0
	if not _big:
		return _b.decode_s32(at)
	var v := (_b[at] << 24) | (_b[at + 1] << 16) | (_b[at + 2] << 8) | _b[at + 3]
	return v - 0x100000000 if v >= 0x80000000 else v


func _f(at: int) -> float:
	if at < 0 or at + 4 > _b.size():
		return 0.0
	if not _big:
		return _b.decode_float(at)
	var w := PackedByteArray([_b[at + 3], _b[at + 2], _b[at + 1], _b[at]])
	return w.decode_float(0)


## The elements of a pair (offset, size) at `at`: their starts.
func _list(at: int, size: int) -> Array:
	var out: Array = []
	var o := _i(at)
	var n := _i(at + 4)
	if o <= 0 or n <= 0 or n % size != 0 or HEADER + o + n > _b.size():
		return out
	for k in n / size:
		out.append(HEADER + o + k * size)
	return out


func _parse(bytes: PackedByteArray) -> Dictionary:
	_b = bytes
	_big = _is_big(bytes)
	var top := HEADER
	if bytes.size() < top + 40:
		return {}
	var out := {"flags": _i(top + 0x0C), "parent": _i(top + 0x10),
			"shown_as": _i(top + 0x14),  # snoOpenWorldDisplayLevelArea: the area Adventure Mode names it after
			"gizmo_override": 0, "spawn_override": 0,
			"gizmos": {}, "populations": []}
	if _i(top + 0x24) != SERVER_SIZE:  # no server data, or the PS3's layout
		return out
	var servers := _list(top + 0x20, SERVER_SIZE)
	if servers.is_empty():
		return out
	var sv: int = servers[0]
	out["gizmo_override"] = maxi(_i(sv), 0)
	out["spawn_override"] = maxi(_i(sv + 0x348), 0)
	for k in LOCATIONS:
		var entries: Array = []
		for e: int in _list(sv + 8 + 16 * k + 8, ENTRY_SIZE):
			var choices: Array = []
			for c: int in _list(e + 0x20, CHOICE_SIZE):
				choices.append({"group": _i(c), "handle": _i(c + 4), "any_facing": _i(c + 8) != 0, "weight": _f(c + 0x0C),
						"max_picks": _i(c + 0x10)})
			entries.append({"min": _i(e), "max": _i(e + 4), "flags": _i(e + 0x0C), "quest": _i(e + 8), "no_spawn": _f(e + 0x10),
					"condition": _i(e + 0x14), "choices": choices})
		if not entries.is_empty():
			out["gizmos"][k] = entries
	for p: int in _list(sv + 0x358, POPULATION_SIZE):
		var name := _b.slice(p, p + 64).get_string_from_utf8()
		var picks: Array = []
		var most: Array = []
		for t in 4:
			picks.append(_i(p + 0x4C + 4 * t))
			most.append(_i(p + 0x5C + 4 * t))
		var groups: Array = []
		for gp: int in _list(p + 0x78, GROUP_SIZE):
			var items: Array = []
			for it: int in _list(gp + 0x20, ITEM_SIZE):
				items.append({"group": _i(it), "handle": _i(it + 4), "rarity": _i(it + 8), "min": _i(it + 0x0C),
						"max": _i(it + 0x10), "spread_min": _i(it + 0x14), "spread_max": _i(it + 0x18),
						"farming_units": _f(it + 0x1C)})  # flFarmingUnitMult
			groups.append({"distribution": _i(gp), "density": _f(gp + 4), "chance": _f(gp + 8),
					"exact": _i(gp + 0x0C), "team": _i(gp + 0x28), "type": _i(gp + 0x2C),
					"condition": _i(gp + 0x30), "items": items})
		out["populations"].append({"name": name, "weight": _i(p + 0x40), "picks": picks, "most": most,
				"farming_density": _f(p + 0x44), "farming_units": _f(p + 0x48),  # flFarmingDensityMult, flFarmingUnitMult
				"weathers": _list(p + 0x88, 4).map(func(w: int) -> int: return _i(w)),  # arDungeonFinderWeatherSNOs
				"boss": _i(p + 0x90),  # snoDungeonFinderOverrideBossEncounter: this rift's guardians instead
				"groups": groups})
	return out


## One of `options` by their "weight" (a float or int key), or {} when none weighs anything.
static func weighted(rng: RandomNumberGenerator, options: Array, key := "weight") -> Dictionary:
	var total := 0.0
	for o: Dictionary in options:
		total += maxf(float(o.get(key, 0)), 0.0)
	if total <= 0.0:
		return {} if options.is_empty() else options[rng.randi_range(0, options.size() - 1)]
	var roll := rng.randf() * total
	for o: Dictionary in options:
		roll -= maxf(float(o.get(key, 0)), 0.0)
		if roll < 0.0:
			return o
	return options[-1]


## The worlds and level areas a bounty's steps and its own data name, as lower-case stems.
## First of all the adventure and the encounter its bounty data require (goal_key), the adventure in `world` and
## its level area when they are named.
static func goals_of(quest: Dictionary, world := "") -> Array:
	var out: Array = []
	var there := String(quest.get("bounty_adventure_world", "")).get_file().get_basename()
	if int(quest.get("bounty_adventure", -1)) > 0 and (there.is_empty() or there.nocasecmp_to(world.get_file().get_basename()) == 0):
		out.append(goal_key(GROUP_ADVENTURE, int(quest["bounty_adventure"]), String(quest.get("bounty_adventure_area", ""))))
	if int(quest.get("bounty_encounter", -1)) > 0:
		out.append(goal_key(GROUP_ENCOUNTER, int(quest["bounty_encounter"])))
	for key: String in ["bounty_world", "bounty_actor_world", "bounty_actor_area"]:
		var named := String(quest.get(key, "")).get_file().get_basename().to_lower()
		if not named.is_empty() and not out.has(named):
			out.append(named)
	for st: Dictionary in quest.get("steps", []):
		for s: Dictionary in st.get("sets", []):
			for o: Dictionary in s.get("objectives", []):
				for t: Variant in o.get("targets", []):
					var path := String(t).to_lower()
					var stem := path.get_file().get_basename()
					if (path.begins_with("worlds\\") or path.begins_with("levelarea\\")) and not out.has(stem):
						out.append(stem)
	return out


## The goal that is one adventure or encounter itself, in one level area ("" any).
static func goal_key(group: int, handle: int, area := "") -> String:
	return "%d:%d:%s" % [group, handle, area.get_file().get_basename().to_lower()]


## Of a gizmo location's `choices` an adventure or encounter by weight for each of `goals` (goals_of) one holds
## a way into (`leads`: a choice's group and handle -> the stems its ways lead to; an encounter's monster opens
## one as it dies, main.gd _encounter_leads): they are picked first (ours, as pick_groups'
## `needed`: Westmarch's one side dungeon is one of two, and a bounty could not be finished in the other).
static func to_goals(rng: RandomNumberGenerator, choices: Array, goals: Array, leads: Callable) -> Array:
	var out: Array = []
	var met := {}
	for goal: Variant in goals:
		if met.has(goal):
			continue
		var c := weighted(rng, choices.filter(func(o: Dictionary) -> bool:
				return int(o["group"]) in [GROUP_ADVENTURE, GROUP_ENCOUNTER] \
						and (leads.call(int(o["group"]), int(o["handle"])) as Array).has(goal)))
		if not c.is_empty():
			out.append(c)
			for stem: Variant in leads.call(int(c["group"]), int(c["handle"])):
				met[stem] = true
	return out


## The spawn groups a population picks: of each type 0 to 3, its pick count of them (-1: all; a count
## between the pick count and the most when the most is larger), at random. Those `needed` tells (an open
## bounty's unique, main.gd _bounty_needs_group) are always among them and count as picks (ours: most areas
## pick one unique of a dozen or more, and the bounty could not be finished without its own).
static func pick_groups(rng: RandomNumberGenerator, population: Dictionary, needed := Callable()) -> Array:
	var out: Array = []
	var picks: Array = population.get("picks", [])
	var most: Array = population.get("most", [])
	for t in 4:
		var of_type: Array = (population.get("groups", []) as Array).filter(
				func(gr: Dictionary) -> bool: return int(gr["type"]) == t)
		if of_type.is_empty():
			continue
		var n := int(picks[t]) if t < picks.size() else -1
		if n < 0:
			out.append_array(of_type)
			continue
		var top := int(most[t]) if t < most.size() else n
		n = rng.randi_range(n, maxi(n, top))
		if needed.is_valid():
			for gr: Dictionary in of_type.filter(needed):
				out.append(gr)
				of_type.erase(gr)
				n -= 1
		for k in clampi(n, 0, of_type.size()):
			out.append(of_type.pop_at(rng.randi_range(0, of_type.size() - 1)))
	return out


## An adventure (.adv, d3sno's AdventureDefinition, the record at 0x10): its symbol actor (+0x0C), no-spawn
## radius (+0x10), turn: least, most and step in radians (+0x14, +0x18, +0x1C), and marker set (+0x20,
## a handle of group 24). {} for a short file.
const ADVENTURE_RECORD := 36
const GROUP_MARKER_SET := 24


static func adventure(bytes: PackedByteArray) -> Dictionary:
	if bytes.size() < HEADER + ADVENTURE_RECORD or _is_big(bytes):  # the Switch layout (little-endian)
		return {}
	var b := bytes
	var r := HEADER
	return {"symbol": b.decode_s32(r + 0x0C), "no_spawn_radius": b.decode_float(r + 0x10),
			"turn_min": b.decode_float(r + 0x14), "turn_max": b.decode_float(r + 0x18),
			"turn_step": b.decode_float(r + 0x1C), "marker_set": b.decode_s32(r + 0x20)}


## An adventure's turn about the vertical axis (d3sno stage 45's rule): one of the steps from the least
## to the most when it has a step, else any angle between them, else the least (fixed).
static func adventure_turn(rng: RandomNumberGenerator, adv: Dictionary) -> float:
	var lo := float(adv.get("turn_min", 0.0))
	var hi := float(adv.get("turn_max", lo))
	var step := float(adv.get("turn_step", 0.0))
	if hi <= lo:
		return lo
	if step > 0.0:
		return lo + step * rng.randi_range(0, floori((hi - lo) / step + 0.001))
	return rng.randf_range(lo, hi)


## A marker of an adventure's set put where the adventure stands: at `origin`, turned by `base` (the
## location marker's rotation) and then by `turn` about the vertical axis.
static func adventure_place(m: Dictionary, origin: Vector3, base: Quaternion, turn: float) -> Dictionary:
	var spin := base * Quaternion(Vector3(0, 0, 1), turn)
	var out := m.duplicate()
	out["position"] = origin + spin * (m.get("position", Vector3.ZERO) as Vector3)
	out["rotation"] = (spin * (m.get("rotation", Quaternion.IDENTITY) as Quaternion)).normalized()
	return out
