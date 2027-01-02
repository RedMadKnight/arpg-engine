extends RefCounted
## What the hero and the hired follower call out by themselves: their actors' own scripts
## (PlayerCallouts, Hireling: the actor tag Script) told of what befalls them, and the callouts every
## script asks for (ActorPlayCallout, ActorPlayRandomBanterFromList), with their waits:
## - a callout is (conversation, player, who says it, priority, delay, the longest it waits, its own
##   cool-down, one for all callouts of that speaker, whether it passes over the latter), in seconds. What
##   cannot be said at once waits for its delay or its longest wait, then is dropped; one that waits
##   already is not taken twice; the cool-downs begin as it is said;
## - a banter is (list, player, who says it, priority, the cool-down of the line, the one of all
##   banter), in seconds: read by analogy with the callout's from the eight scripts that give them.
## After a conversation neither for the globals' callout delay (talk.gd callouts_rest).
## Ours: when a rare or a champion counts as sighted (SIGHT, in the line of sight), when the follower's
## fight is over (FIGHT_OVER), and that the words
## about other players joining or leaving are left out: there are none.

const Lua := preload("res://viewer/lua_vm.gd")
const PLAYER := 1.0
const SIGHT := 45.0
const LOOK_EVERY := 500       # ms between two looks around
const FIGHT_OVER := 4.0       # s since the follower's last blow
const TIMER_FROM := 1800      # ticks left of a quest's timer as it begins to be told of (the script's filter 13)
const TIMER_EVERY := 300      # and how often (its filter 16)
const RANKS := ["champion", "rare"]
const TREASURE := 3.0         # Loot Dropped's last number from which the follower speaks of it
const DULL := 2               # an item's quality from which it is told of (rare): its quality level is then 5 or more

var s: Node = null            # scripting.gd
var main: Node = null
var waiting: Array = []       # [{"conversation", "speaker", "key", "priority", "due", "until", "own", "all", "over"}]
var own_rest := {}            # "who|conversation" -> until (ms)
var all_rest := {}            # who -> until (ms)
var banter_rest := {}         # the same of banter; "" the last banter of all
var line_rest := {}           # conversation of a banter -> until (ms)
var beats := {}               # "host|message" -> next (ms)
var look_at := 0
var hero_share := 1.0
var acted_at := 0             # when the player last did something
var hero_at := Vector3.INF
var fought_at := {}           # ally's script id -> its last blow (s)
var joined := ""              # the follower that has said it came along
var fallen := ""              # the one that fell, to stand again


func _init(scripting: Node) -> void:
	s = scripting


## A new hero or game: nothing waits and nothing rests.
func reset() -> void:
	for d: Dictionary in [own_rest, all_rest, banter_rest, line_rest, beats, fought_at]:
		d.clear()
	waiting.clear()
	hero_share = 1.0
	joined = ""
	fallen = ""
	acted_at = Time.get_ticks_msec()


# --- who hears ---

func follower_id() -> float:
	var f: Variant = main.get("follower_piece")
	return s.call("adopt_piece", f) if is_instance_valid(f) else -1.0


## The hero and the follower with their scripts: [[id, script path]].
func hosts() -> Array:
	var out := []
	var hero: Variant = main.get("walker")
	if is_instance_valid(hero):
		out.append([PLAYER, s.call("_own_script", String((hero as Node3D).get_meta("actor", "")))])
	var f := follower_id()
	if f > 0.0:
		out.append([f, s.call("_own_script", String(s.actors[f]["actor"]))])
	return out.filter(func(h: Array) -> bool: return not String(h[1]).is_empty())


## An event told to both (scripting.gd tell); `also`: a further test of the message, `only`: those alone, when any.
func tell(event: int, params: Array, also := Callable(), only: Array = []) -> void:
	if main == null or event in [s.EV_ENTERED_GAME, s.EV_LEFT_GAME]:
		return
	for h: Array in hosts():
		if not (only.is_empty() or only.has(h[0])):
			continue
		var v: Dictionary = s.call("_vm", h[1])
		for msg: Dictionary in v.get("messages", []):
			if int(msg["event"]) == event and bool(s.call("_fits", msg, h[0], params)) \
					and (not also.is_valid() or bool(also.call(msg))):
				s.call("_run", v["vm"], String(msg["handler"]), [h[0], 0.0] + params, "callouts " + String(h[1]).get_file())


func tick(now: int) -> void:
	if main == null or not is_instance_valid(main.get("walker")):
		return
	var hero: Node3D = main.get("walker")
	if Input.is_anything_pressed() or not hero.position.is_equal_approx(hero_at):
		acted_at = now
		hero_at = hero.position
	_speak(now)
	if now < look_at:
		return
	look_at = now + LOOK_EVERY
	for h: Array in hosts():
		var v: Dictionary = s.call("_vm", h[1])
		for msg: Dictionary in v.get("messages", []):
			if int(msg["event"]) != s.EV_HEART_BEAT:
				continue
			var key := "%s|%s" % [h[1], msg["handler"]]
			var every := 1000
			for f: Dictionary in msg["filters"]:
				if int(f["kind"]) == s.FILTER_INTERVAL and int(f["value"]) > 0:
					every = int(f["value"]) * 1000 / 60
			if not beats.has(key):
				beats[key] = now + every
			elif now >= int(beats[key]):
				beats[key] = now + every
				s.call("_run", v["vm"], String(msg["handler"]), [h[0], 0.0, 0.0], "callouts " + String(msg["handler"]))
	_hero_life()
	_fights()
	_sights(hero)


# --- what is looked at ---

func _hero_life() -> void:
	var top := float(main.get("life_max"))
	if top <= 0.0:
		return
	var share := 0.0 if bool(main.get("hero_dead")) else clampf(float(main.get("life")) / top, 0.0, 1.0)
	if not is_equal_approx(share, hero_share):
		var was := hero_share
		hero_share = share
		s.call("tell_health", PLAYER, was, share)


func _fights() -> void:
	var now: float = main.call("_now")
	for id: float in fought_at.keys():
		if now - float(fought_at[id]) > FIGHT_OVER:
			fought_at.erase(id)
			if s.actors.has(id):
				s.call("user_event", "BattleFinished", id, [id])


## A rare or a champion seen for the first time.
func _sights(hero: Node3D) -> void:
	for w: Dictionary in main.get("awake_wanderers"):  # (one asleep is far beyond SIGHT: main.gd _sleep_or_wake)
		var p: Variant = w["piece"]
		if not is_instance_valid(p) or (p as Node3D).position.distance_to(hero.position) > SIGHT or (p as Node3D).has_meta("sighted") or not String(main.call("_rank", p)) in RANKS:
			continue
		if (p as Node3D).get_meta("dead", false) or not (p as Node3D).visible \
				or not bool(main.call("_foe", p)) or not bool(main.call("_in_sight", p)):
			continue
		(p as Node3D).set_meta("sighted", true)
		var id: float = s.call("adopt_piece", p, false)
		s.call("tell", s.EV_SIGHTED, [PLAYER, id])
		var f := follower_id()
		if f > 0.0:
			s.call("tell", s.EV_SIGHTED, [f, id])
		var others := {}  # others with a script of their own, each once
		for heard: Array in s.hears.get(s.EV_SIGHTED, []):
			others[heard[0]] = true
		for other: float in others:
			var there: Variant = s.call("_piece", other)
			if is_instance_valid(there) and (there as Node3D).position.distance_to((p as Node3D).position) <= SIGHT:
				s.call("tell", s.EV_SIGHTED, [other, id], Callable(), [other])


# --- what the game tells (main.gd and its parts) ---

## An ally's blow or power begins.
func fought(piece: Node3D) -> void:
	if not piece.has_meta("script_id"):
		return
	var id := float(piece.get_meta("script_id"))
	var anew := not fought_at.has(id)
	fought_at[id] = main.call("_now")
	if anew:
		s.call("user_event", "BattleCry", id, [id])


func follower_here(kind: String) -> void:
	var f := follower_id()
	if f <= 0.0:
		return
	if fallen == kind:
		s.call("tell", s.EV_RESURRECTED, [f])
	elif joined != kind:
		tell(s.EV_SPAWNED, [PLAYER, f], Callable(), [f])
	fallen = ""
	joined = kind


func follower_fell(kind: String) -> void:
	var f := follower_id()
	if f > 0.0:
		tell(s.EV_ACTOR_KILLED, [f, -1.0], Callable(), [f])
	fallen = kind


## The follower's window: a skill chosen (`again`: another one of its row before), a thing put on.
func follower_skill(again: bool, power: String) -> void:
	var f := follower_id()
	if f <= 0.0:
		return
	if again:
		s.call("user_event", "HirelingRetrain", f, [f])
	else:
		tell(s.EV_HIRELING_SKILL, [f, power.get_file().get_basename()])


func follower_given() -> void:
	var f := follower_id()
	if f > 0.0:
		tell(s.EV_HIRELING_ITEM, [f, -1.0])


func leveled() -> void:
	var f := follower_id()
	if f > 0.0:
		tell(s.EV_GAINED_LEVEL, [f])


## A health globe healed them (the whole heal, whatever was missing); nothing else tells of it.
func healed(who: Node3D, amount: float) -> void:
	var id: float = PLAYER if who == main.get("walker") else s.call("adopt_piece", who)
	if amount > 0.0 and id >= 0.0:
		s.call("tell", s.EV_HEALED, [id, PLAYER, amount])


func treasure(found: Array) -> void:
	if found.any(func(d: Dictionary) -> bool: return int((d.get("item", {}) as Dictionary).get("quality", 0)) >= DULL):
		tell(s.EV_LOOT, [PLAYER, PLAYER, null, maxf(TREASURE, found.size())])
	elif not found.is_empty():
		tell(s.EV_LOOT, [PLAYER, PLAYER, null, float(found.size())])


func counted(left: int) -> void:
	tell(s.EV_OBJECTIVE_PROGRESS, [null, null, PLAYER, float(left)])


## A quest's timer: `was` and `left`, its ticks left before and now.
func timer(was: float, left: float) -> void:
	if left <= TIMER_FROM and left > 0.0 and ceili(was / TIMER_EVERY) != ceili(left / TIMER_EVERY):
		tell(s.EV_TIMER_LOW, [PLAYER, null, left / s.TICKS, null])


# --- what is said ---

## Who a speaker is from one world to the next (its id is a new one each time).
func _who(id: float) -> String:
	if id == PLAYER:
		return "hero"
	var a: Dictionary = s.actors.get(id, {})
	return String(a.get("actor", "")) if is_same(a.get("piece"), main.get("follower_piece")) else "%d" % int(id)


static func _ms(a: Array, n: int) -> int:
	var x: Variant = a[n] if n < a.size() else null
	return int(float(x) * 1000.0) if x is float else 0


static func _truth(x: Variant) -> bool:
	return x != null and not is_same(x, false) and not is_same(x, 0.0)


## ActorPlayCallout's (see above).
func callout(a: Array) -> void:
	if main == null or a.size() < 3 or not a[2] is float:
		return
	var id: float = a[2]
	var c := "Conversation\\" + Lua.to_text(a[0]) + ".cnv"
	if id != PLAYER and not s.actors.has(id) or not bool(s.g.call("has", c)):
		return
	var now := Time.get_ticks_msec()
	var delay := _ms(a, 4)
	var longest := maxi(_ms(a, 5) if a.size() > 5 else 2000, delay)
	for e: Dictionary in waiting:
		if e["conversation"] == c and e["speaker"] == id:
			e["until"] = maxi(int(e["until"]), now + longest)
			return
	var e := {"conversation": c, "speaker": id, "key": _who(id), "priority": int(a[3]) if a.size() > 3 and a[3] is float else 0,
			"due": now + delay, "until": now + longest, "own": _ms(a, 6), "all": _ms(a, 7), "over": a.size() > 8 and _truth(a[8])}
	if _rests_until(e) > int(e["until"]):
		return
	if delay == 0 and _say(e, now):
		return
	if longest > 0:
		waiting.append(e)


## When what keeps a callout back is over (ms; 0 nothing does).
func _rests_until(e: Dictionary) -> int:
	var at := int(own_rest.get("%s|%s" % [e["key"], e["conversation"]], 0))
	if not e["over"]:
		at = maxi(at, int(all_rest.get(e["key"], 0)))
		at = maxi(at, int(main.talk.get("callouts_rest")) if main.talk != null else 0)
	return at


func _speak(now: int) -> void:
	if waiting.is_empty():
		return
	waiting.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return int(x["priority"]) > int(y["priority"]))
	for e: Dictionary in waiting.duplicate():
		if (now >= int(e["due"]) and _say(e, now)) or now >= int(e["until"]):
			waiting.erase(e)


func _say(e: Dictionary, now: int) -> bool:
	var talk: Node = main.talk
	var hero: Node3D = main.get("walker")
	if talk == null or not is_instance_valid(hero) or now < _rests_until(e):
		return false
	var by: Variant = hero
	if e["speaker"] != PLAYER:
		by = s.call("_piece", e["speaker"])
		if not is_instance_valid(by):
			return false
	var before := int(talk.get("plays"))
	talk.call("say", e["conversation"], hero, main.get("player_choice"), main.get("world_actors"), by, int(e["priority"]))
	if int(talk.get("plays")) == before:
		return false
	s.call("_note", "calls out " + String(e["conversation"]).get_file().get_basename())
	own_rest["%s|%s" % [e["key"], e["conversation"]]] = now + int(e["own"])
	all_rest[e["key"]] = maxi(int(all_rest.get(e["key"], 0)), now + int(e["all"]))
	return true


## ActorSilenceCallouts, ActorSilenceBanter, ActorSetCalloutCooldown, ActorClearCalloutCooldown.
func silence(a: Array, banter := false) -> void:
	if a.is_empty() or not a[0] is float:
		return
	var rest := banter_rest if banter else all_rest
	rest[_who(a[0])] = maxi(int(rest.get(_who(a[0]), 0)), Time.get_ticks_msec() + _ms(a, 1))


func set_rest(a: Array, seconds: float) -> void:
	if a.size() < 2 or not a[0] is float:
		return
	own_rest["%s|Conversation\\%s.cnv" % [_who(a[0]), Lua.to_text(a[1])]] = Time.get_ticks_msec() + int(seconds * 1000.0)


## ActorPlayRandomBanterFromList's: whether a line was said. Not over another talk (ours).
func banter(a: Array) -> bool:
	if main == null or main.talk == null or a.is_empty():
		return false
	var now := Time.get_ticks_msec()
	var by: Variant = a[2] if a.size() > 2 else null
	var speaker: Node3D = s.call("_piece", by) if by is float and by != PLAYER else null
	var hero: Node3D = main.get("walker")
	var who := _who(by) if by is float else ""
	if not is_instance_valid(hero) or now < int(main.talk.get("callouts_rest")) or String(main.talk.get("current")) != "" \
			or now < maxi(maxi(int(banter_rest.get("hero", 0)), int(banter_rest.get(who, 0))), int(banter_rest.get("", 0))):
		return false
	var open: Array = (s.call("list_conversations", "ConversationList\\" + Lua.to_text(a[0]) + ".cnl", speaker) as Array).filter(
			func(c: String) -> bool: return now >= int(line_rest.get(c, 0)))
	if open.is_empty():
		return false
	var c: String = open.pick_random()
	var before := int(main.talk.get("plays"))
	main.talk.call("say", c, hero, main.get("player_choice"), main.get("world_actors"), speaker,
			int(a[3]) if a.size() > 3 and a[3] is float else 0)
	if int(main.talk.get("plays")) == before:
		return false
	s.call("_note", "banters " + c.get_file().get_basename())
	line_rest[c] = now + _ms(a, 4)
	banter_rest[""] = now + _ms(a, 5)
	return true


# --- what their scripts ask ---

const HELD := {"stunned": "stunned_until", "frozen": "frozen_until", "immobolized": "rooted_until"}


func install(h: Lua.LuaTable) -> void:
	h.set_value("ActorPlayCallout", func(a: Array) -> Array:
		callout(a)
		return [])
	h.set_value("ActorPlayRandomBanterFromList", func(a: Array) -> Array: return [banter(a)])
	h.set_value("ActorSilenceCallouts", func(a: Array) -> Array:
		silence(a)
		return [])
	h.set_value("ActorSilenceBanter", func(a: Array) -> Array:
		silence(a, true)
		return [])
	h.set_value("ActorSetCalloutCooldown", func(a: Array) -> Array:
		set_rest(a, _ms(a, 2) / 1000.0)
		return [])
	h.set_value("ActorClearCalloutCooldown", func(a: Array) -> Array:
		set_rest(a, 0.0)
		return [])
	for n: String in ["PlayerGetAFKTime", "PlayerGetInactionTime"]:
		h.set_value(n, func(_a: Array) -> Array: return [(Time.get_ticks_msec() - acted_at) / 1000.0])
	h.set_value("PlayerCount", func(_a: Array) -> Array: return [1.0])
	h.set_value("PlayerIsPrimary", func(_a: Array) -> Array: return [true])
	h.set_value("GameIsPvP", func(_a: Array) -> Array: return [false])
	h.set_value("PlayerHirelingHasUnspentSkillPoints", func(_a: Array) -> Array: return [unspent()])
	h.set_value("ActorIsRareOrChampion", func(a: Array) -> Array:
		var p: Variant = s.call("_piece", a[0]) if not a.is_empty() and a[0] is float and a[0] != PLAYER else null
		return [is_instance_valid(p) and String(main.call("_rank", p)) in RANKS])
	h.set_value("ActorGetPackMembers", func(a: Array) -> Array:  # those of its elite pack that live
		var p: Variant = s.call("_piece", a[0]) if not a.is_empty() and a[0] is float and a[0] != PLAYER else null
		var out := []
		if is_instance_valid(p) and (p as Node3D).has_meta("pack"):
			for w: Dictionary in main.get("wanderers"):
				var other: Variant = w["piece"]
				if is_instance_valid(other) and not (other as Node3D).get_meta("dead", false) \
						and (other as Node3D).has_meta("pack") and is_same((other as Node3D).get_meta("pack"), (p as Node3D).get_meta("pack")):
					out.append(s.call("adopt_piece", other, false))
		return [s.call("_table", out)])
	h.set_value("ActorIsInCombat", func(a: Array) -> Array:
		return [_fighting(a[0]) if not a.is_empty() and a[0] is float else false])
	var state: Callable = h.get_value("ActorGetAIState")
	h.set_value("ActorGetAIState", func(a: Array) -> Array:
		return ["AISTATE_TYPE_COMBAT"] if not a.is_empty() and a[0] is float and fought_at.has(a[0]) else state.call(a))
	var attribute: Callable = h.get_value("ActorGetAttribute")
	h.set_value("ActorGetAttribute", func(a: Array) -> Array:
		var own: Variant = _attribute(a[0], Lua.to_text(a[1]).to_lower()) if a.size() > 1 and a[0] is float else null
		return [own] if own != null else attribute.call(a))


## The life and the holds of the hero, the follower or any other; null: another attribute.
func _attribute(id: float, what: String) -> Variant:
	if what.begins_with("hitpoints_cur") or what.begins_with("hitpoints_max_total"):
		var cur := what.begins_with("hitpoints_cur")
		if id == PLAYER:
			return float(main.get("life")) if cur else float(main.get("life_max"))
		var p: Variant = s.call("_piece", id)
		if is_instance_valid(p) and is_same(p, main.get("follower_piece")):
			var top: float = main.call("_ally_life_top", p)
			return float((p as Node3D).get_meta("ally_life", top)) if cur else top
		return null
	var k: Variant = HELD.get(what.trim_prefix("attribute_"))
	if k == null or id == PLAYER:
		return null
	var p: Variant = s.call("_piece", id)
	if not is_instance_valid(p) or main.get("spell_effects") == null:
		return 0.0
	var held: Dictionary = main.spell_effects.call("state", p)
	return 1.0 if float(held.get(k, 0.0)) > float(main.call("_now")) else 0.0


func _fighting(id: float) -> bool:
	return bool(main.call("hero_fighting")) if id == PLAYER else fought_at.has(id)


## Whether the follower has a row of skills open with none of it chosen.
func unspent() -> bool:
	var kind := String(main.get("follower_kind"))
	var known: Array = main.call("follower_skills", kind)
	var rows := {}
	for k: Dictionary in main.call("follower_kit", kind):
		var level := int(k["unlock_level"])
		if level <= int(main.get("hero_level")):
			rows[level] = bool(rows.get(level, false)) or known.has(String(k["power"]))
	return rows.values().has(false)
