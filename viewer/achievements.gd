## The game's achievements (d3.achievements_console.pb.bin.achu, read whole): what each asks for, counted from what
## happens in play (main.gd achieve()), kept for the account in the stash file. An achievement has criteria; a
## criterion counts an event (its number, what it happened to, its conditions) up to a quantity, may first wait for a
## start event (with a time to do it in) and may be lost by a fail event. Seasons, other players and licences are not
## here: what asks for them is never met. A script's own events go by the hash of their name
## (ScriptedAchievementEvents.gam lists the same names).
extends Node

const UiDialogLib := preload("res://viewer/ui_dialog.gd")
const LootLib := preload("res://viewer/loot.gd")
const FILE := "d3.achievements_console.pb.bin.achu"
const ANY := -1
const ANY_LEVEL := 0x7FFFFFFF
enum {START, ADVANCE, FAIL}
# the events (cov_achu event_id)
const EQUIP := 1
const ACQUIRE := 2
const CRAFT := 4
const SALVAGE := 5
const ENCHANT := 6
const DYE := 7
const SOCKET := 8
const MATERIAL := 9
const GOLD := 10
const GOLD_REWARD := 11
const FULLY_EQUIPPED := 13
const DIFFERENT_DYES := 14
const SAME_DYE := 15
const FOLLOWER_EQUIPPED := 16
const REPAIR := 17
const UNSOCKET := 18
const STASH_GREW := 19
const BUY := 21
const CHEST := 22
const ALL_ENCHANTED := 26
const TRANSMOG := 27
const ALL_TRANSMOG_LEGENDARY := 28
const ALL_TOP_LEGENDARY := 29
const SPEND_SHARDS := 32
const KILL := 101
const HURT := 103
const KILL_BY_MONSTER := 104
const KILL_ELITE := 105
const KILL_BY_TRAP := 106
const SMASH := 108
const FATAL_BLOW := 109
const COUNTER_RESET := 110
const KILL_BY_FOLLOWER := 111
const EARNED := 200
const POWER := 201
const SPEND_RESOURCE := 206
const SPEND_LIFE := 207
const CONTROLLED := 217
const FOLLOWER := 301
const CRAFTER := 302
const PET := 304
const LEVEL := 401
const CRAFTER_LEVEL := 403
const RECIPE := 404
const ACT := 405
const QUEST_EVENT := 406
const AREA := 407
const AREA_LEFT := 408
const QUEST_STEP := 410
const PARAGON := 411
const BOUNTY := 412
const RIFT := 413
const RIFT_BEGUN := 415
const HAS_LEVEL := 416
const DIED := 504
const BLOCKED := 505
const HURT_BY_POWER := 506
const HEALED := 508
const DODGED := 510
const LEFT_GAME := 513
const HIT_BY_POWER := 517
const BLOCKED_DAMAGE := 521
const GREATER_RIFT := 523
const EXTRACTED := 524
const RARE_UPGRADED := 525
const SET_CONVERTED := 526
const REFORGED := 530
const THREE_POWERS := 531
const JOINED := 550
const CONVERSATION := 601
const TALK := 602
const TALK_BEGUN := 603
const LORE := 604
const INTERACT := 3001
const SCRIPTED := 3002
const CURSED_CHEST := 3200
const GEM_UPGRADED := 3300
const COUNTER_THINGS := 1  # what COUNTER_RESET names: a smashing streak, a killing one
const COUNTER_KILLS := 2
# flags
const FEAT_CUMULATIVE := 1 << 1
const FEAT_HIDDEN := 1 << 0 | 1 << 8
const FEAT_HIDDEN_TILL := 1 << 9
const FEAT_NO_TOAST := 1 << 10
const CRIT_FAILS_ALL := 1 << 0
const CRIT_RESETS := 1 << 1
const CRIT_HIDDEN := 1 << 9
const CRIT_NAMED := 1 << 11    # its words are the name of what it is about
const COND_SEASON := 612
# hero classes and item kinds as the conditions number them (the file's own criteria name them)
const CLASSES := ["DemonHunter", "Barbarian", "Wizard", "WitchDoctor", "Monk", "Crusader", "Necromancer"]
const ITEM_KINDS := {0: ["Weapon"], 4: ["Sword", "Sword2H"], 5: ["Mace", "Mace2H"], 7: ["Dagger"], 8: ["Polearm"], 13: ["Bow"],
		14: ["Crossbow"], 16: ["Wand"], 17: ["Staff"], 24: ["Spear"], 25: ["Armor"], 26: ["Shield"], 27: ["Helm"],
		28: ["Gloves"], 29: ["Boots"], 30: ["ChestArmor"], 31: ["Belt"], 33: ["Ring"], 34: ["Amulet"], 37: ["Gem"],
		47: ["Quiver"], 48: ["Shoulders"], 50: ["Legs"], 52: ["Orb"], 77: ["FistWeapon"], 78: ["CombatStaff"], 79: ["Bracers"],
		86: ["HandXbow"], 92: ["CeremonialDagger"], 93: ["Belt_Barbarian"], 94: ["VoodooMask"], 95: ["WizardHat"], 96: ["Mojo"],
		97: ["Cloak"], 98: ["MightyWeapon1H", "MightyWeapon2H"], 99: ["SpiritStone_Monk"], 133: ["Scythe1H", "Scythe2H"]}
const GEM_KINDS := {1: "Amethyst", 2: "Emerald", 3: "Ruby", 4: "Topaz", 5: "Diamond"}
const RANKS := {"champion": 1, "rare": 2, "minion": 3, "unique": 4, "boss": 7}
const SAVE_EVERY := 30.0

var main: Node = null
var feats := {}       # id -> {"id", "cat", "points", "flags", "least", "order", "after", "title", "says", "icon", "parts", "rewards"}
var criteria := {}    # id -> {"id", "feat", "need", "flags", "order", "title", "label", "events": [[], [], []]}
var cats := {}        # id -> {"id", "in", "order", "title"}
var by_event := {}    # event -> {what (or ANY): [[criterion, phase, conditions, seconds], ...]}
var is_read := false
var reading := false
var read_task := -1
var waiting: Array = []  # events told before the file was read
var running := {}     # criterion -> when its time is over (INF: none)
var streaks := {}     # criterion -> count of one that has a start or a fail: of this game only
var unsaved := false
var save_wait := SAVE_EVERY
var telling := 0
var quiet := false    # what the hero brings into the game is counted without its news, one by one (ours)


func _ready() -> void:
	set_process(true)


# --- the file ---

func read_file(g: Object) -> void:
	if is_read or reading or g == null or not bool(g.call("has", FILE)):
		return
	reading = true
	var bytes: PackedByteArray = g.call("read", FILE)
	read_task = WorkerThreadPool.add_task(func() -> void:
		var out := parse(bytes)
		_take.call_deferred(out))


## Each task of the pool has to be waited for: one left there is freed after the scripts are gone, and the
## program crashes at its very end.
func _join_read() -> void:
	if read_task >= 0:
		WorkerThreadPool.wait_for_task_completion(read_task)
	read_task = -1


func _exit_tree() -> void:
	_join_read()


func _take(out: Array) -> void:
	_join_read()
	cats = out[0]
	feats = out[1]
	criteria = out[2]
	by_event = out[3]
	is_read = true
	reading = false
	new_game()  # (the game going on began before this was read)
	var told := waiting
	waiting = []
	quiet = true
	for e: Array in told:
		send(e[0], e[1], e[2], e[3])
	quiet = false


static func _varint(b: PackedByteArray, p: PackedInt64Array) -> int:
	var v := 0
	var shift := 0
	var at := p[0]
	while at < b.size():
		var c := b[at]
		at += 1
		v |= (c & 127) << shift
		if c < 128:
			break
		shift += 7
	p[0] = at
	return v


## A protobuf message: field -> [values] (numbers; bytes for what has a length).
static func _message(b: PackedByteArray) -> Dictionary:
	var out := {}
	var p := PackedInt64Array([0])
	while p[0] < b.size():
		var key := _varint(b, p)
		var v: Variant = 0
		match key & 7:
			0:
				v = _varint(b, p)
			2:
				var n := _varint(b, p)
				v = b.slice(p[0], p[0] + n)
				p[0] += n
			5:
				if p[0] + 4 > b.size():
					break
				v = b.decode_u32(p[0])
				p[0] += 4
			1:
				if p[0] + 8 > b.size():
					break
				v = b.decode_s64(p[0])
				p[0] += 8
			_:
				return out
		var field := key >> 3
		if not out.has(field):
			out[field] = []
		(out[field] as Array).append(v)
	return out


static func _one(m: Dictionary, field: int, other := 0) -> int:
	return int(m[field][0]) if m.has(field) else other


static func _named(list: Array) -> Dictionary:
	var out := {}
	for a: PackedByteArray in list:
		var m := _message(a)
		if m.has(1):
			out[(m[1][0] as PackedByteArray).get_string_from_utf8()] = (m[2][0] as PackedByteArray).get_string_from_utf8() if m.has(2) else ""
	return out


static func parse(bytes: PackedByteArray) -> Array:
	var file := _message(bytes)
	var kinds := {}
	for r: PackedByteArray in file.get(1, []):
		var m := _message(r)
		kinds[_one(m, 1)] = {"id": _one(m, 1), "in": _one(m, 2), "order": _one(m, 4), "title": String(_named(m.get(5, [])).get(":title:", ""))}
	var all := {}
	var shares := {}
	for r: PackedByteArray in file.get(2, []):
		var m := _message(r)
		var a := _named(m.get(9, []))
		var id := _one(m, 1)
		var rewards := {}
		for k: String in a:
			if k.begins_with("Reward"):
				rewards[k] = a[k]
		all[id] = {"id": id, "after": _one(m, 2), "cat": _one(m, 3), "least": _one(m, 4), "points": _one(m, 5), "flags": _one(m, 6),
				"order": _one(m, 7), "title": String(a.get(":title:", "")), "says": String(a.get(":description_unearned:", "")),
				"icon": String(a.get(":achievement_icon:", "")), "rewards": rewards, "parts": []}
		if m.has(8):
			shares[id] = _one(m, 8)
	var crits := {}
	var events := {}
	for r: PackedByteArray in file.get(3, []):
		var m := _message(r)
		var id := _one(m, 1)
		var feat: Dictionary = all.get(_one(m, 2), {})
		if feat.is_empty():
			continue
		var a := _named(m.get(10, []))
		var lines: Array = []  # [event, what, [phase, conditions, seconds]]
		var season := false
		for phase in 3:
			for e: PackedByteArray in m.get(3 + phase, []):
				var em := _message(e)
				var conditions: Array = []
				for q: PackedByteArray in em.get(3, []):
					var qm := _message(q)
					conditions.append([_one(qm, 1), _one(qm, 3), _one(qm, 4)])
					season = season or _one(qm, 1) == COND_SEASON
				lines.append([_one(em, 1), (_one(em, 2) & 0xFFFFFFFF) if em.has(2) and _one(em, 2) != ANY_LEVEL else ANY, phase, conditions, _one(em, 4)])
		# one a server gives by hand to those who did it before its event was counted: it has no condition of its own
		var by_hand := lines.any(func(l: Array) -> bool: return l[0] == JOINED and (l[3] as Array).is_empty())
		if season or by_hand:
			if season:
				feat["lost"] = int(feat.get("lost", 0)) + 1  # one that cannot be met: it is still asked for
			continue
		(feat["parts"] as Array).append(id)
		crits[id] = {"id": id, "feat": feat["id"], "need": maxi(1, _one(m, 6, 1)), "order": _one(m, 7), "flags": _one(m, 9),
				"title": String(a.get(":title:", "")), "label": String(a.get(":stringlabel:", "")), "starts": false, "brief": false,
				"what": ANY, "event": 0, "feats": [feat["id"]]}
		for l: Array in lines:
			if not events.has(l[0]):
				events[l[0]] = {}
			var of: Dictionary = events[l[0]]
			if not of.has(l[1]):
				of[l[1]] = []
			(of[l[1]] as Array).append([id, l[2], l[3], l[4]])
			if l[2] == START:
				crits[id]["starts"] = true
			elif l[2] == ADVANCE:
				crits[id]["what"] = l[1]
				crits[id]["event"] = l[0]
			if l[2] != ADVANCE:
				crits[id]["brief"] = true
	for id: int in shares:  # one that counts what another does
		if all.has(shares[id]):
			all[id]["parts"] = (all[shares[id]]["parts"] as Array).duplicate()
			all[id]["lost"] = int(all[shares[id]].get("lost", 0))
			for c: int in all[id]["parts"]:
				(crits[c]["feats"] as Array).append(id)
	for id: int in all:
		(all[id]["parts"] as Array).sort_custom(func(x: int, y: int) -> bool: return int(crits[x]["order"]) < int(crits[y]["order"]))
	return [kinds, all, crits, events]


# --- the account's ---

func _account() -> Dictionary:
	if main.get("stash_panel") == null:
		return {}
	var c: Dictionary = main.stash_panel.call("partition", false)["crafters"]
	if not c.get("achievements") is Dictionary:
		c["achievements"] = {}
	var a: Dictionary = c["achievements"]
	for k: String in ["done", "counts"]:
		if not a.get(k) is Dictionary:
			a[k] = {}
	return a


func earned(id: int) -> bool:
	return (_account().get("done", {}) as Dictionary).has(str(id))


## When it was earned (seconds since 1970), 0 for never.
func earned_at(id: int) -> int:
	return int((_account().get("done", {}) as Dictionary).get(str(id), 0))


func count_of(c: int) -> int:
	if criteria[c]["brief"]:
		return int(streaks.get(c, 0))
	return int((_account().get("counts", {}) as Dictionary).get(str(c), 0))


func _set_count(c: int, n: int) -> void:
	if criteria[c]["brief"]:
		streaks[c] = n
		if n > 0 and n < int(criteria[c]["need"]):
			return
	var counts: Dictionary = _account()["counts"]
	if n > 0:
		counts[str(c)] = n
	else:
		counts.erase(str(c))
	unsaved = true


func met(c: int) -> bool:
	var one: Dictionary = criteria[c]
	return int((_account().get("counts", {}) as Dictionary).get(str(c), 0)) >= int(one["need"])


## How far an achievement is: [how much, of how much].
func progress(id: int) -> Array:
	var f: Dictionary = feats[id]
	var parts: Array = f["parts"]
	if parts.is_empty():
		return [0, 1]
	if int(f["flags"]) & FEAT_CUMULATIVE:
		var sum := 0
		for c: int in parts:
			sum += count_of(c)
		var need := int(criteria[parts[0]]["need"])
		return [mini(sum, need), need]
	if parts.size() == 1 and int(f.get("lost", 0)) == 0:
		return [mini(count_of(parts[0]), int(criteria[parts[0]]["need"])), int(criteria[parts[0]]["need"])]
	var least := int(f["least"]) if int(f["least"]) > 0 else parts.size() + int(f.get("lost", 0))
	return [mini(parts.filter(met).size(), least), least]


func save() -> void:
	if unsaved and main.get("stash_panel") != null:
		unsaved = false
		save_wait = SAVE_EVERY
		main.stash_panel.call("save_stash")


var _hero := ""  # whose game it is


func _process(delta: float) -> void:
	var here: Dictionary = main.get("current_hero")
	if not here.is_empty() and main.get("loot") != null and is_instance_valid(main.get("walker")) \
			and (bool(main.get("_achievements_new")) or _hero != String(here.get("id", ""))):
		_hero = String(here.get("id", ""))
		main.set("_achievements_new", false)
		main.call("_achievements_begin")
	if not is_read:
		return
	if not running.is_empty():
		var now: float = main.call("_now")
		for c: int in running.keys():
			if now > float(running[c]):
				running.erase(c)
				streaks.erase(c)
	save_wait -= delta
	if save_wait <= 0.0:
		save_wait = SAVE_EVERY
		save()


func bounty() -> void:
	var a := _account()
	if not a.is_empty():
		a["bounties"] = int(a.get("bounties", 0)) + 1
		unsaved = true


## Another game begins or this one is left: what had to be done in one go starts again.
func new_game() -> void:
	running.clear()
	streaks.clear()
	for l: Array in (by_event.get(LEFT_GAME, {}) as Dictionary).get(ANY, []):  # and the parts met of what leaving undoes
		var c: int = l[0]
		if l[1] == FAIL and int(criteria[c]["flags"]) & CRIT_FAILS_ALL and not earned(criteria[c]["feat"]):
			for other: int in feats[criteria[c]["feat"]]["parts"]:
				if (_account()["counts"] as Dictionary).erase(str(other)):
					unsaved = true


# --- what happens ---

## Something happened: `event`, what to (an SNO, an item's gbid, a level), about it (`of`: "piece", "item", "power",
## "crafter", ...), how many of it.
func send(event: int, what := ANY, of := {}, many := 1) -> void:
	if not is_read:
		if reading and waiting.size() < 500:
			waiting.append([event, what, of, many])
		return
	if many <= 0 or telling > 4 or (main.get("current_hero") as Dictionary).is_empty():
		return
	var here: Dictionary = by_event.get(event, {})
	if here.is_empty():
		return
	telling += 1
	var lines: Array = here.get(ANY, [])
	if what != ANY and here.has(what & 0xFFFFFFFF):
		lines = lines + (here[what & 0xFFFFFFFF] as Array)
	var now: float = main.call("_now")
	for phase: int in [START, FAIL, ADVANCE]:  # (what starts one may count for it too)
		for l: Array in lines:
			if l[1] == phase:
				_tell(l, phase, of, many, now)
	telling -= 1


func _tell(l: Array, phase: int, of: Dictionary, many: int, now: float) -> void:
	var c: int = l[0]
	var one: Dictionary = criteria[c]
	if (one["feats"] as Array).all(earned) or phase == ADVANCE and met(c) and not _sums(c):
		return
	if phase == ADVANCE and one["starts"] and not running.has(c):
		return
	if phase == FAIL and not running.has(c) and int(streaks.get(c, 0)) == 0 and not int(one["flags"]) & CRIT_FAILS_ALL:
		return
	if not holds_all(l[2], of):
		return
	match phase:
		START:
			if running.has(c) and not int(one["flags"]) & CRIT_RESETS:
				return
			running[c] = now + float(l[3]) if int(l[3]) > 0 else INF
			streaks.erase(c)
		FAIL:
			running.erase(c)
			streaks.erase(c)
			if int(one["flags"]) & CRIT_FAILS_ALL:
				for other: int in feats[one["feat"]]["parts"]:
					running.erase(other)
					_set_count(other, 0)
		ADVANCE:
			_set_count(c, count_of(c) + many)
			for id: int in one["feats"]:
				_look(id)


func _sums(c: int) -> bool:
	return (criteria[c]["feats"] as Array).any(func(id: int) -> bool: return int(feats[id]["flags"]) & FEAT_CUMULATIVE != 0)


func _look(id: int) -> void:
	if earned(id):
		return
	var far := progress(id)
	if int(far[0]) < int(far[1]):
		return
	(_account()["done"] as Dictionary)[str(id)] = int(Time.get_unix_time_from_system())
	unsaved = true
	save_wait = 0.0  # written at once, but once for all earned together
	var f: Dictionary = feats[id]
	main.call("achievement_rewards", f["rewards"])
	if not quiet and not int(f["flags"]) & (FEAT_NO_TOAST | FEAT_HIDDEN):
		main.call("achievement_earned", id)
	send(EARNED, id)


## Conditions one after another: each must hold too, or (its operand 1) may hold instead.
func holds_all(conditions: Array, of: Dictionary) -> bool:
	var so_far := true
	for q: Array in conditions:
		if int(q[1]) == 1:
			so_far = so_far or holds(q[0], q[2], of)
		else:
			so_far = so_far and holds(q[0], q[2], of)
	return so_far


func _class() -> int:
	var word: String = preload("res://viewer/skills.gd").class_word(String(main.get("player_choice")))
	for i in CLASSES.size():
		if word == String(CLASSES[i]).to_lower():
			return i
	return -1


func _kind_is(item: Dictionary, kind: int) -> bool:
	return not item.is_empty() and (ITEM_KINDS.get(kind, []) as Array).any(func(n: String) -> bool: return bool(main.call("_item_type_named", item, n)))


## An item's quality as the game counts it: 1 normal, 3 magic, 6 rare, 9 legendary (the first of each kind; the engine
## keeps the kinds only).
static func quality_of(item: Dictionary) -> int:
	return 9 if LootLib.is_legendary(item) else [1, 3, 6, 9][clampi(int(item.get("quality", 0)), 0, 3)]


static func gem_quality(item: Dictionary) -> int:
	return String(item.get("name", "")).get_slice("_", String(item.get("name", "")).get_slice_count("_") - 1).to_int()


## Which of the gems' kinds (GEM_KINDS) an item is, 0 for none.
static func gem_kind_of(item: Dictionary) -> int:
	for k: int in GEM_KINDS:
		if String(item.get("name", "")).containsn(GEM_KINDS[k]):
			return k
	return 0


func _gem_ranks(least: int) -> int:
	var n := 0
	for item: Dictionary in main.call("legendary_gems_owned"):
		if int(main.legendary_gems.call("rank_of", item)) > least:
			n += 1
	return n


func holds(what: int, c: int, of: Dictionary) -> bool:
	var item: Dictionary = of.get("item", {})
	var piece: Variant = of.get("piece")
	var alive := is_instance_valid(piece)
	var worn: Dictionary = main.get("equipped")
	match what:
		1:
			return int(item.get("gbid", 0)) & 0xFFFFFFFF == c & 0xFFFFFFFF
		4:
			return not item.is_empty() and quality_of(item) == c
		5:
			return not item.is_empty() and quality_of(item) > c
		7:
			return int(of.get("crafter", -1)) == c
		8:
			return bool(of.get("by_hero", false))
		9:
			return _kind_is(item, 37) and gem_quality(item) == c
		10:
			return _kind_is(item, 37) and gem_quality(item) > c
		11:
			return int(item.get("level", -1)) == c
		12:
			return int(item.get("level", -1)) > c
		14:
			var by_affix: Dictionary = main.loot.get("affix_by_gbid")
			return Array(item.get("affixes", [])).any(func(x: Variant) -> bool:
				var a: Dictionary = by_affix.get(int(x), {})
				return int(a.get("family", 0)) & 0xFFFFFFFF == c or int(a.get("family2", 0)) & 0xFFFFFFFF == c)
		15:
			return _kind_is(item, c)
		16:
			return int(of.get("least_level", 0)) >= c
		17:
			return worn.values().any(func(o: Dictionary) -> bool: return _kind_is(o, c))
		18:
			return GEM_KINDS.has(c) and _kind_is(item, 37) and String(item.get("name", "")).containsn(GEM_KINDS[c])
		40:
			return not worn.values().any(func(o: Dictionary) -> bool: return int(o.get("set", -1)) not in [-1, 0])
		103:
			return alive and int(RANKS.get(String(main.call("_rank", piece)), 0)) == c
		104:
			return alive and int(RANKS.get(String(main.call("_rank", piece)), 0)) > c
		108:  # the state its brain is in: 6 it runs away, 13 it is frozen
			if not alive:
				return false
			var now: float = main.call("_now")
			return float(piece.get_meta("feared_until", -INF)) > now if c == 6 else \
					c == 13 and (float(piece.get_meta("frozen_until", -INF)) > now or piece.has_meta("frozen_speed"))
		109:
			return alive and int(main.call("monster_kind", piece)) == c
		110:
			return alive and main.power_scripts != null and bool(main.power_scripts.call("foe_has", piece, _power_of(c)))
		111:
			return alive and float(piece.get_meta("charmed_until", -INF)) > float(main.call("_now"))
		112:
			return int(main.call("monster_level")) >= int(main.call("top_level"))
		113, 114:
			var on: bool = main.power_scripts != null and float(main.power_scripts.call("time_left", _power_of(c))) > 0.0
			return on == (what == 113)
		201:
			return int(of.get("power", 0)) == c or int(main.call("sno_of_power", String(of.get("blow", "")))) == c
		205:
			return alive and main.walker != null and float(main.call("_flat_distance", main.walker.position, piece.position)) >= c
		210:
			return int(of.get("ticks", 0)) >= c
		211:
			return int(of.get("ticks", 0)) <= c and of.has("ticks")
		213:
			return alive and float(piece.get_meta("knocked_until", 0.0)) > float(main.call("_now"))
		301:
			return int(main.get("hero_level")) == c
		302:
			return int(main.get("hero_level")) > c
		303:
			return int(main.get("hero_level")) < c
		304:
			return _dyes() == [c]
		306, 327:
			return bool(main.call("hero_hardcore")) == (what == 306)
		307:
			return _class() == c
		309:
			return worn.is_empty()
		311:
			return int((main.call("_hand_weapon") as Dictionary).get("gbid", 0)) & 0xFFFFFFFF == c & 0xFFFFFFFF
		313:
			return float(main.get("life")) * 100.0 < c * float(main.get("life_max"))
		314:
			return not worn.is_empty()
		315:
			return int(main.stash_panel.call("partition", bool(main.call("hero_hardcore")))["slots"]) >= c
		316, 317, 326:
			return int(main.call("crafter_level", {316: 0, 317: 1, 326: 2}[what])) >= c
		318, 319:
			return int(main.call("recipes_learned", what - 318)) >= c
		320:
			return bool(main.get("hero_dead"))
		322:
			return int(of.get("paragon", main.paragon.level(bool(main.call("hero_hardcore"))))) == c
		323:
			return int(main.paragon.level(bool(main.call("hero_hardcore")))) > c
		324:
			return int(main.paragon.level(bool(main.call("hero_hardcore")))) < c
		325:
			return not (main.get("rift") as Dictionary).is_empty() and not bool(main.call("in_greater_rift"))
		329:
			return bool(main.call("in_greater_rift")) and int((main.get("rift") as Dictionary).get("tier", 0)) >= c
		330:
			return int(main.call("hero_area_sno")) != c
		331:
			return int(main.call("extracted_powers")) >= c
		332:
			return int(main.call("extracted_powers")) > 0  # (the cube has been given)
		333:
			return int((_account().get("bounties", 0))) >= c
		501:
			return int(of.get("killer", 0)) == c
		502:
			return int(of.get("trap", 0)) == c
		602:
			return c == 1
		607, 617:
			return true  # one player, a game of its own
		609:
			return int(main.get("difficulty")) == c
		610:
			return int(main.get("difficulty")) >= c
		611:
			return bool(main.get("adventure_mode"))
		613:
			return int(main.call("monster_level")) >= c
		615:
			return float(main.call("_now")) - float(main.get("game_began")) < c * 60.0
		616:
			return not bool(main.call("in_greater_rift"))
		701:
			return int(of.get("follower", 0)) == c
		702:
			return (main.call("account_crafters").get("pets", []) as Array).size() > c
		801:
			return int(of.get("killed", 0)) > c
	if what >= 20 and what <= 39:
		return _gem_ranks(c) >= what - 19
	return false  # other players, seasons, licences, what the engine does not keep


func _power_of(sno: int) -> String:
	return "Power" + char(92) + String(main.call("_native_game").call("sno_name", 29, sno)).get_file().get_basename() + ".pow"


## The dye numbers on the worn armour that takes dye, each once; [] when a piece has none.
func _dyes() -> Array:
	var out: Array = []
	for o: Dictionary in (main.get("equipped") as Dictionary).values():
		if not bool(main.call("_item_type_named", o, "Armor")):
			continue
		var d := int(o.get("dye", 0))
		if d not in out:
			out.append(d)
	return [] if out.has(0) else out


## The hero wears something new: what that may meet.
func worn_changed(item: Dictionary) -> void:
	var worn: Dictionary = main.get("equipped")
	if not item.is_empty():
		send(EQUIP, int(item.get("gbid", ANY)), {"item": item})
	var places: Array = main.call("worn_places")
	if places.all(func(p: int) -> bool: return worn.has(p)):
		var least := 1000
		for o: Dictionary in worn.values():
			least = mini(least, int(o.get("level", 0)))
		send(FULLY_EQUIPPED, ANY, {"least_level": least})
		if worn.values().all(func(o: Dictionary) -> bool: return LootLib.is_legendary(o) and int(o.get("required_level", 0)) >= int(main.call("top_level"))):
			send(ALL_TOP_LEGENDARY)
		if worn.values().all(func(o: Dictionary) -> bool: return o.has("enchanted_slot")):
			send(ALL_ENCHANTED)
	dyed()


## The worn pieces that can take another look all have a legendary one: head, shoulders, feet, legs, hands, chest, both
## hands' (what the criterion's own words list).
func looked() -> void:
	var worn: Dictionary = main.get("equipped")
	var rows: Dictionary = main.loot.get("by_gbid")
	if [1, 2, 3, 4, 5, 7, 8, 9].all(func(p: int) -> bool:
			return p not in (main.call("worn_places") as Array) or worn.has(p) and worn[p].has("look") \
					and LootLib.is_legendary(rows.get(int(worn[p]["look"]), {}))):
		send(ALL_TRANSMOG_LEGENDARY)


func dyed() -> void:
	var dyes := _dyes()
	var armour := (main.get("equipped") as Dictionary).values().filter(func(o: Dictionary) -> bool: return main.call("_item_type_named", o, "Armor")).size()
	if armour < 2 or dyes.is_empty():
		return
	if dyes.size() == 1:
		send(SAME_DYE, int(dyes[0]))
	elif dyes.size() == armour:
		send(DIFFERENT_DYES)


# --- its words ---

static func text(key: String) -> String:
	return UiDialogLib.text_of_key(key)


func title(id: int) -> String:
	return text(feats[id]["title"])


func says(id: int) -> String:
	return text(feats[id]["says"])


func criterion_text(c: int) -> String:
	var one: Dictionary = criteria[c]
	if not int(one["flags"]) & CRIT_NAMED:
		return text(one["title"])
	var what := int(one["what"])
	var label := String(one["label"])
	var g: Object = main.call("_native_game")
	match int(one["event"]):
		EARNED:
			return title(what) if feats.has(what) else ""
		AREA, AREA_LEFT:
			return text("LevelAreaNames:" + String(g.call("sno_name", 22, what)))
		QUEST_EVENT:
			return String(main.call("_quest_named", "Quest" + char(92) + String(g.call("sno_name", 31, what)) + ".qst"))
		QUEST_STEP:
			return String(main.call("_quest_named", "Quest" + char(92) + String(g.call("sno_name", 31, what >> 8)) + ".qst"))
		ACQUIRE, CRAFT, SALVAGE, DYE, MATERIAL:
			var row: Dictionary = (main.loot.get("by_gbid") as Dictionary).get(_signed(what), {}) if main.loot != null else {}
			return String(main.call("_item_name", row)) if not row.is_empty() else ""
		SOCKET:
			return String(main.call("_item_name", {"name": String(GEM_KINDS.get(what, "")) + "_01"}))
		FOLLOWER:
			return String(main.call("_follower_name", ["", "Templar", "Scoundrel", "Enchantress"][clampi(what, 0, 3)]))
		LORE, CONVERSATION:  # both by the conversation (a page of lore's own words are one)
			return text("Conv_" + String(g.call("sno_name", 12, what)) + ":" + label)
	return text("Monsters:" + label)


static func _signed(x: int) -> int:
	return x - 0x100000000 if x > 0x7FFFFFFF else x


## Whether it is shown in the list: it can be met here, and is not kept secret.
func listed(id: int) -> bool:
	var f: Dictionary = feats[id]
	if (f["parts"] as Array).is_empty() or String(f["title"]).is_empty():
		return false
	var most := (f["parts"] as Array).size()
	var asked := int(f["least"]) if int(f["least"]) > 0 else most + int(f.get("lost", 0))
	if asked > most and not int(f["flags"]) & FEAT_CUMULATIVE and not earned(id):
		return false  # it asks for more than can be met here
	return earned(id) or not int(f["flags"]) & (FEAT_HIDDEN | FEAT_HIDDEN_TILL)


## Every category under one, itself too.
func kin(cat: int) -> Array:
	var out: Array = [cat]
	for k: int in cats:
		if int(cats[k]["in"]) == cat:
			out.append_array(kin(k))
	return out


func of_category(cat: int) -> Array:
	var all := kin(cat)
	var out: Array = feats.keys().filter(func(id: int) -> bool: return int(feats[id]["cat"]) in all and listed(id))
	out.sort_custom(func(x: int, y: int) -> bool:
		var a: Dictionary = feats[x]
		var b: Dictionary = feats[y]
		if a["cat"] != b["cat"]:
			return all.find(int(a["cat"])) < all.find(int(b["cat"]))
		return int(a["order"]) < int(b["order"]) if a["order"] != b["order"] else x < y)
	return out


func points() -> int:
	var sum := 0
	for id: int in feats:
		if earned(id):
			sum += int(feats[id]["points"])
	return sum
