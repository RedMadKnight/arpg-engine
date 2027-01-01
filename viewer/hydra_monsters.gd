extends RefCounted
## The Hydra calls the monsters' own powers make beside those of power_scripts.gd (braki2
## _opis_monster_power_functions): their summons, packs, AI targets, projectiles, and the world's
## actors by name and group, which the level scripts keep (scripting.gd). An actor's number is the
## power scripts' (power_scripts.gd _id); a placed actor with no body passes as SCRIPT_ACTORS + its
## level script number.

const Lua := preload("res://viewer/lua_vm.gd")
const BrainsLib := preload("res://viewer/brains.gd")
const SUMMON_REACH := 60.0  # PowerActorGetNearbySummons' radius when none is given
const HELD_AHEAD := 2.0     # an attached actor before its carrier (ours: no bone is read)

## The level scripts' calls lent to the powers: name -> [the arguments that are actors, what it
## returns: "" as it is, "actor", "actors"]
const LENT := {
	"ActorIDFromName": [[], "actor"], "ActorsInGroup": [[], "actors"], "ActorGroupGetCount": [[], ""],
	"ActorFindNearestActor": [[0], "actor"],
	"ActorGetPrimaryGroup": [[0], ""], "ActorGetSecondaryGroup": [[0], ""],
	"ActorSetPrimaryGroup": [[0], ""], "ActorSetSecondaryGroup": [[0], ""],
	"GetActorVariable": [[0], ""], "SetActorVariable": [[0], ""],
	"ActorSetAIBehavior": [[0], ""], "ActorSetAITether": [[0, 2], ""], "ActorSetEnemyTarget": [[0, 1], ""],
	"ActorSetInvulnerable": [[0], ""], "ActorSetDamageCap": [[0], ""], "ActorSetHitPoints": [[0], ""],
	"ActorSetHitPointsPercent": [[0], ""], "ActorGetLevel": [[0], ""], "ActorGetWorld": [[0], ""],
	"ActorPlaySimpleConversation": [[0, 1, 2], ""], "MinimapDeactivateMarker": [[0], ""], "MusicPlay": [[], ""],
	"GizmoPlayAnim": [[0], ""], "QActorFaceActor": [[0, 1], ""], "QActorWait": [[0], ""], "ReferenceWorld": [[], ""],
	"ActorDisable": [[0], ""], "ActorIsEnabled": [[0], ""], "ActorIsAIEnabled": [[0], ""],
	"ActorMakeHireling": [[0, 1], ""], "GetMarkerTagGenericScriptActor": [[0], ""],
	"QuestIsActive": [[], ""], "QuestMeterSetAmount": [[], ""], "ReferenceConversation": [[], ""], "GameGetDifficulty": [[], ""], "Trace": [[], ""],
}


## `s`: power_scripts.gd, whose table these join (none replaces one it has).
static func install(s: Object) -> void:
	var main: Node = s.get("main")
	var put := func(name: String, fn: Callable) -> void:
		if not (s.get("hydra") as Lua.LuaTable).hash.has(name):
			s.call("_h", name, fn)
	for name: String in LENT:
		var n := name
		put.call(n, func(a: Array) -> Array: return lend(s, n, a))
	_summons(s, main, put)
	_targets(s, main, put)
	_power(s, main, put)
	_projectiles(s, put)
	_attached(s, main, put)
	_player(s, main, put)


## A level script's call `name` made for a power: its actors told by the level scripts' numbers (one
## they do not know yet is taken in), its answer by the powers'.
static func lend(s: Object, name: String, a: Array) -> Array:
	return lend_named(s, name, a, LENT[name][0], String(LENT[name][1]))


static func lend_named(s: Object, name: String, a: Array, who: Array, gives := "") -> Array:
	var world: Object = s.get("main").get("scripting")
	if world == null:
		return [null]
	var fn: Variant = (world.get("hydra") as Lua.LuaTable).get_value(name)
	if not fn is Callable:
		return [null]
	var args := a.duplicate()
	for i: int in who:
		if i < args.size():
			args[i] = _world_number(s, world, args[i])
			if args[i] == null and i == int(who[0]):  # about no actor the world knows (a projectile)
				return [] if gives.is_empty() else [s.NO_ACTOR]
	var got: Variant = (fn as Callable).call(args)
	if not got is Array or (got as Array).is_empty():
		return []
	match gives:
		"actor":
			return [_power_number(s, world, got[0])]
		"actors":
			var out: Array = []
			var t: Variant = got[0]
			var i := 1
			while t is Lua.LuaTable and (t as Lua.LuaTable).get_value(float(i)) != null:
				out.append(_power_number(s, world, (t as Lua.LuaTable).get_value(float(i))))
				i += 1
			return [s.call("_list", out)]
	return got


static func _world_number(s: Object, world: Object, x: Variant) -> Variant:
	if not (x is float or x is int):
		return x
	if float(x) == s.HERO:
		return world.PLAYER
	var known: Variant = s.call("_script_id", x)
	if known != null:
		return known
	var p: Node3D = s.call("_piece", x)
	return world.call("adopt_piece", p, false) if p != null else null


static func _power_number(s: Object, world: Object, x: Variant) -> float:
	if not (x is float or x is int):
		return s.NO_ACTOR
	if float(x) == world.PLAYER:
		return s.HERO
	var held: Variant = (world.get("actors") as Dictionary).get(float(x), {}).get("piece")
	if held != null and is_instance_valid(held):
		return s.call("_id", held)
	return float(x) + s.SCRIPT_ACTORS


# --- summons and packs ---

const SPAWN_FAR := {"ActorSpawnActor": 4, "ActorSpawnMonster": 25}  # the most it is put aside when not told


## A new actor of the world at another's place, on no one's side or group but its own: (its name, where,
## [animation, faces at random, least and most distance]). With random facing or a distance a free spot is
## looked for; else exactly there.
static func _spawn(s: Object, main: Node, name: String, a: Array) -> float:
	var world: Object = main.get("scripting")
	var file := String(s.call("_actor_file", s.call("_arg", a, 0)))
	var at: Vector3 = s.call("_pos", s.call("_arg", a, 1))
	if world == null or file.is_empty() or is_nan(at.x):
		return s.NO_ACTOR
	var random := bool(s.call("_truth", a, 3)) if a.size() > 3 else true
	var least := maxi(int(s.call("_num", a, 4)), 0)
	var most := maxi(int(s.call("_num", a, 5, float(SPAWN_FAR[name]))), least)
	var walk: Object = main.get("walk_map")
	if (random or most > 0) and walk != null and not walk.call("is_empty"):
		var way := randf() * TAU
		at = walk.call("centre_of", walk.call("nearest_walkable",
				at + Vector3(cos(way), sin(way), 0.0) * float(randi_range(least, most)), 20))
	var id: float = world.call("_spawn_actor", file, at, {"position": at, "tags": {}}, [])
	if id < 0.0:
		return s.NO_ACTOR
	var made: Node3D = (world.get("actors") as Dictionary)[id]["piece"]
	if not random:
		made.rotation.z = s.call("_facing", s.call("_arg", a, 1))
	return s.call("_id", made)


## The living actors `who` summoned (meta "summoner", as every summoning puts it) within `reach`, their
## bodies counted (ours: the edge, not the centre).
static func summons_of(main: Node, who: Node3D, reach: float) -> Array:
	var out: Array = []
	if who == null:
		return out
	for w: Dictionary in main.get("wanderers"):
		var p: Variant = w.get("piece")
		if not is_instance_valid(p) or not (p as Node3D).has_meta("summoner") or p.get_meta("dead", false):
			continue
		var by: Variant = p.get_meta("summoner")
		if is_instance_valid(by) and by == who \
				and (p as Node3D).position.distance_to(who.position) <= reach + float(main.call("_size", p)):
			out.append(p)
	return out


static func _summons(s: Object, main: Node, put: Callable) -> void:
	put.call("PowerActorGetNearbySummonCount", func(a: Array) -> Array:  # (actor[, radius])
		return [float(summons_of(main, s.call("_piece", s.call("_arg", a, 0)), s.call("_num", a, 1, SUMMON_REACH)).size())])
	put.call("PowerActorGetNearbySummons", func(a: Array) -> Array:
		return [s.call("_list", summons_of(main, s.call("_piece", s.call("_arg", a, 0)), s.call("_num", a, 1, SUMMON_REACH)).map(
				func(p: Node3D) -> float: return s.call("_id", p)))])
	put.call("ActorGetRandomSummonActor", func(a: Array) -> Array:  # (summoner): one of its monster file's, by name
		var p: Node3D = s.call("_piece", s.call("_arg", a, 0))
		var g: Object = s.call("_g")
		var mon := "" if p == null or p == main.get("walker") or g == null \
				else String((g.call("actor_info", String(p.get_meta("actor", ""))) as Dictionary).get("monster", ""))
		if g == null or mon.is_empty() or not bool(g.call("has", mon)):
			return [""]
		var kinds: Array = ((g.call("monster_info", mon) as Dictionary).get("summons", []) as Array).filter(
				func(k: Variant) -> bool: return not String(k).is_empty())
		return [String(kinds.pick_random()).get_file().get_basename() if not kinds.is_empty() else ""])
	for spawn: String in SPAWN_FAR:
		var n := spawn
		put.call(n, func(a: Array) -> Array: return [_spawn(s, main, n, a)])
	put.call("ActorGetPackMembers", func(a: Array) -> Array:  # (actor): itself too; none without a pack
		var p: Node3D = s.call("_piece", s.call("_arg", a, 0))
		if p == null or not p.has_meta("pack"):
			return [s.call("_list", [])]
		return [s.call("_list", ([p] + (main.call("_pack_of", p) as Array)).map(
				func(o: Node3D) -> float: return s.call("_id", o)))])
	put.call("ActorAddToPack", func(a: Array) -> Array:  # (one of the pack, who joins it)
		var p: Node3D = s.call("_piece", s.call("_arg", a, 0))
		var more: Node3D = s.call("_piece", s.call("_arg", a, 1))
		if p == null or more == null or p == main.get("walker") or more == main.get("walker"):
			return []
		if not p.has_meta("pack"):
			main.set("pack_count", int(main.get("pack_count")) + 1)
			p.set_meta("pack", main.get("pack_count"))
		more.set_meta("pack", p.get_meta("pack"))
		return [])
	put.call("ActorResurrect", func(a: Array) -> Array:  # (corpse, source)
		var p: Node3D = s.call("_piece", s.call("_arg", a, 0))
		var fx: Object = main.get("spell_effects")
		if p == null or fx == null or p == main.get("walker") or not p.get_meta("dead", false):
			return [false]
		return [fx.call("raise_corpse", s.call("_piece", s.call("_arg", a, 1)), String((s.get("current") as Dictionary).get("power", "")), p) != null])


# --- whom it is after ---

static func _hunts(main: Node, p: Node3D) -> bool:
	for w: Dictionary in main.get("wanderers"):
		if is_instance_valid(w.get("piece")) and w["piece"] == p:
			return bool(w.get("hunting", false))
	return false


static func _targets(s: Object, main: Node, put: Callable) -> void:
	put.call("ActorAddAITarget", func(a: Array) -> Array:  # (actor, target[, forced])
		var p: Node3D = s.call("_piece", s.call("_arg", a, 0))
		var t: Node3D = s.call("_piece", s.call("_arg", a, 1))
		if p != null and t != null and p != t and p != main.get("walker") and not p.get_meta("ai_off", false) \
				and not p.get_meta("dead", false) and bool(main.call("_foe", p)) \
				and (t == main.get("walker") or bool(main.call("is_hero_ally", t))):
			main.call("set_foe_hunting", p)  # (ours: which of the hero's side it takes stays its own choice)
		return [])
	put.call("ActorHasAITarget", func(a: Array) -> Array:  # (actor, target): on its list
		var p: Node3D = s.call("_piece", s.call("_arg", a, 0))
		var t: Node3D = s.call("_piece", s.call("_arg", a, 1))
		return [p != null and t != null and p != main.get("walker") and _hunts(main, p) \
				and (t == main.get("walker") or main.call("_enemy", p) == t)])
	put.call("ActorGetAIPrimaryTarget", func(a: Array) -> Array:  # (actor[, active ones only])
		var p: Node3D = s.call("_piece", s.call("_arg", a, 0))
		if p == null or p == main.get("walker") or not (_hunts(main, p) or p.has_meta("enemy")):
			return [s.NO_ACTOR]
		var foe: Node3D = main.call("_enemy", p)
		if foe == main.get("walker") and not _hunts(main, p):  # its last one gone, the hero none of its
			return [s.NO_ACTOR]
		return [s.call("_id", foe)])
	put.call("ActorSetTargetable", func(a: Array) -> Array:  # (actor, on)
		var p: Node3D = s.call("_piece", s.call("_arg", a, 0))
		if p != null and p != main.get("walker"):
			var on := bool(s.call("_truth", a, 1))
			var inst: Dictionary = s.get("current")
			if not inst.is_empty():
				var off: Dictionary = inst.get_or_add("untargeted", {})
				if not on and int(p.get_meta("untargetable", 0)) == 0:
					off[p] = true  # (one a scene has off already stays so)
				elif on:
					off.erase(p)
			untarget(p, not on)
		return [])
	put.call("ActorSnapFaceAbsolute", func(a: Array) -> Array:  # (actor, degrees)
		var p: Node3D = s.call("_piece", s.call("_arg", a, 0))
		if p != null:
			p.rotation.z = deg_to_rad(s.call("_num", a, 1))
		return [])


## Out of every aim, or back in it: a state, not a count (Adria's scene switches it off twice and on once,
## and she is fought then).
static func untarget(p: Node3D, off: bool) -> void:
	p.set_meta("untargetable", 1 if off else 0)


## A running power's script is about to switch a foe's thinking `off` or on: whom it stills, for put_back.
static func note_stilled(s: Object, p: Node3D, off: bool) -> void:
	var inst: Dictionary = s.get("current")
	if inst.is_empty():
		return
	var stilled: Dictionary = inst.get_or_add("stilled", {})
	if not off:
		stilled.erase(p)
	elif not p.get_meta("ai_off", false):
		stilled[p] = true


## A power cut with its script still waiting: whom it made untargetable or held is let go (ours).
static func put_back(s: Object, inst: Dictionary) -> void:
	for p: Variant in inst.get("untargeted", {}):
		if is_instance_valid(p):
			untarget(p, false)
	inst.erase("untargeted")
	for p: Variant in inst.get("stilled", {}):
		if is_instance_valid(p):
			p.set_meta("ai_off", false)
	inst.erase("stilled")
	for p: Variant in inst.get("holds", []):
		detach(s, p)
	inst.erase("holds")


# --- the running power, and powers it starts ---

static func _power(s: Object, main: Node, put: Callable) -> void:
	# the owner's animation played to its end, then the power's end and its interrupt
	put.call("PowerFinishAnimation", func(_a: Array) -> Array:
		var inst: Dictionary = s.get("current")
		var p: Node3D = s.call("_piece", inst.get("owner", s.NO_ACTOR))
		if inst.is_empty() or p == null or p == main.get("walker") or inst.has("finishing"):
			return []
		inst["finishing"] = true
		var left := maxf(float(p.get_meta("swing_end_at", 0.0)) - float(main.call("_now")), 0.0)
		main.get_tree().create_timer(left).timeout.connect(func() -> void:
			s.call("finish", inst)
			s.call("interrupt", inst))
		return [])
	put.call("PowerClearTargetCriteria", func(_a: Array) -> Array:  # no team chosen, no breakables
		var inst: Dictionary = s.get("current")
		if not inst.is_empty():
			for k: String in ["enemies", "allies", "wreckables", "players_only", "ignores_players", "corpses_only"]:
				inst[k] = false
		return [])
	put.call("PowerActorIsSpecialWalking", func(a: Array) -> Array:
		var p: Node3D = s.call("_piece", s.call("_arg", a, 0))
		if p == null:
			return [false]
		if p == main.get("walker"):
			return [not (main.get("walk_run") as Dictionary).is_empty()]
		var power := String(p.get_meta("swing_power", ""))
		return [not power.is_empty() and bool(s.call("is_walk", power))])
	put.call("PowerResetAllCooldowns", func(a: Array) -> Array:  # (ours: a monster's are its brain's, kept)
		if s.call("_piece", s.call("_arg", a, 0)) == main.get("walker"):
			(main.get("skill_ready") as Dictionary).clear()
		return [])
	var start := func(who: Variant, target: Variant, power: String) -> void:
		var t: Node3D = s.call("_piece", target)
		if not power.is_empty() and s.call("_piece", who) != main.get("walker") and bool(s.call("opens", power)):
			main.call("death_portal_at", main.call("_native_game"), power, s.call("_pos", who), s.call("_facing", who))  # (also one at a mere point)
		elif bool(s.call("runs", power)):
			s.call("_start_power", float(who) if who is float else s.NO_ACTOR, t if target != who else null,
					s.call("_pos", target), power)
		elif not power.is_empty() and s.call("_piece", who) != null:
			_plain(main, s.call("_piece", who), t, power, s.call("_pos", target))
	put.call("ActorTriggerPowerAtTarget", func(a: Array) -> Array:  # (actor, target, power[, forced])
		if s.call("_valid", s.call("_arg", a, 0)) and s.call("_valid", s.call("_arg", a, 1)):
			start.call(a[0], a[1], s.call("_power_ref", s.call("_arg", a, 2)))
		return [])
	put.call("ActorTriggerPowerAtFeet", func(a: Array) -> Array:  # (actor, power)
		if s.call("_valid", s.call("_arg", a, 0)):
			start.call(a[0], a[0], s.call("_power_ref", s.call("_arg", a, 1)))
		return [])
	put.call("PowerBuffSetPetDamageScalar", func(a: Array) -> Array:  # (n, scale): its damage over time on a pet
		(s.call("_template", s.get("current"), s.call("_index", s.call("_arg", a, 0))) as Dictionary)["pet_scale"] = \
				maxf(s.call("_num", a, 1, 1.0), 0.0)
		return [])
	put.call("PowerBuffAppliedDamageSetDamageTypeAmount", func(a: Array) -> Array:  # (type, amount)
		# (ours: a blow is of one kind; its amount set through its factor)
		var blow: Dictionary = s.get("applied")
		var kind := String(blow.get("kind", ""))
		if s.call("_kind", s.call("_arg", a, 0)) == (kind if not kind.is_empty() else "physical") and float(blow.get("amount", 0.0)) > 0.0:
			blow["factor"] = maxf(s.call("_num", a, 1), 0.0) / float(blow["amount"])
		return [])


## A power without a script started by one: its looks, and for a monster its built-in effect, else its
## shot or blow, all at once (ours: no animation).
static func _plain(main: Node, who: Node3D, target: Node3D, power: String, at: Vector3) -> void:
	if main.get("effect_groups") != null:
		main.get("effect_groups").call("cast", power.get_file().get_basename(), who, who.position, target, at)
	var fx: Object = main.get("spell_effects")
	if who != main.get("walker") and fx != null and not bool(main.call("_foe", who)) and bool(fx.call("turns", power)):
		fx.call("turn", who, power)  # a townsman made to turn into something
		return
	if who == main.get("walker") or not bool(main.call("_foe", who)):
		return
	if fx != null:
		fx.call("begin", who, power)
		if bool(fx.call("contact", who, power)):
			return
	if BrainsLib.act_of(main.call("_native_game"), power) == "ranged":
		main.call("_monster_shot", who, power)
	else:
		main.call("_monster_lands", who, main.call("_monster_reach", who, power, false), power)


# --- projectiles ---

static func _projectiles(s: Object, put: Callable) -> void:
	put.call("PowerBuffEnableOnProjectileCreateEffect", func(a: Array) -> Array:  # (n): _launch tells it
		(s.call("_template", s.get("current"), s.call("_index", s.call("_arg", a, 0))) as Dictionary)["events"]["OnProjectileCreateEffect"] = [true, 0.0]
		return [])
	put.call("PowerProjectileSetStopOnImpact", func(a: Array) -> Array:  # (projectile, on): stays at a wall it meets
		var pr: Dictionary = (s.get("projectiles") as Dictionary).get(s.call("_num", a, 0, s.NO_ACTOR), {})
		if not pr.is_empty():
			pr["stops"] = s.call("_truth", a, 1)
		return [])
	put.call("PowerProjectileStopNow", func(a: Array) -> Array:
		var pr: Dictionary = (s.get("projectiles") as Dictionary).get(s.call("_num", a, 0, s.NO_ACTOR), {})
		if not pr.is_empty():
			pr["stopped"] = true
		return [])
	put.call("PowerCreateCurvedOffsetProjectile", func(a: Array) -> Array:  # (from, to, actor, speed, life s, offset, ...)
		var speed: float = s.call("_num", a, 3)
		var side: float = s.call("_num", a, 5)
		if speed < 0.0001 or absf(side) < 0.0001:
			return [s.NO_ACTOR]
		return [s.call("_launch", s.call("_arg", a, 0), s.call("_arg", a, 1), s.call("_arg", a, 2),
				{"speed": speed, "life": s.call("_num", a, 4), "curve": side, "hug": s.call("_truth", a, 7)})])


## How far a curved projectile is forward and to the side after `ticks`: a quarter circle of radius
## |side|, then straight on.
static func curve_at(speed: float, side: float, ticks: float) -> Vector2:
	var r := absf(side)
	var bend := PI * 0.5 * r / speed
	if ticks >= bend:
		return Vector2(r + speed * (ticks - bend), side)
	var u := ticks / bend * PI * 0.5
	return Vector2(r * (1.0 - cos(u)), side * sin(u))


# --- one actor held by another ---

static func _attached(s: Object, main: Node, put: Callable) -> void:
	put.call("PowerActorAttachActorToActor", func(a: Array) -> Array:  # (attached, carrier)
		var p: Node3D = s.call("_piece", s.call("_arg", a, 0))
		var by: Node3D = s.call("_piece", s.call("_arg", a, 1))
		var held: Dictionary = s.get("attached")
		# (ours: the hero is never carried)
		if p == null or by == null or p == by or p == main.get("walker") or p.get_meta("dead", false):
			return []
		for q: Variant in [p, by]:
			if held.has(q) or held.values().has(q):
				return []
		held[p] = by
		var inst: Dictionary = s.get("current")
		if not inst.is_empty():
			(inst.get_or_add("holds", []) as Array).append(p)
		p.set_meta("ai_off_before", bool(p.get_meta("ai_off", false)))
		p.set_meta("ai_off", true)
		return [])
	put.call("PowerActorDetachActorFromActor", func(a: Array) -> Array:
		detach(s, s.call("_piece", s.call("_arg", a, 0)))
		return [])


static func detach(s: Object, p: Variant) -> void:
	var held: Dictionary = s.get("attached")
	if not held.has(p):
		return
	held.erase(p)
	if is_instance_valid(p):
		p.set_meta("ai_off", p.get_meta("ai_off_before", false))
		p.remove_meta("ai_off_before")


## Every frame: the held ones where their carriers are; one whose carrier is gone or dead let go.
static func step(s: Object) -> void:
	var held: Dictionary = s.get("attached")
	for p: Variant in held.keys():
		var by: Variant = held[p]
		if not is_instance_valid(p):
			held.erase(p)
		elif not is_instance_valid(by) or (by as Node3D).get_meta("dead", false) or (p as Node3D).get_meta("dead", false):
			detach(s, p)
		else:
			p.position = by.position + Vector3(cos(by.rotation.z), sin(by.rotation.z), 0.0) * HELD_AHEAD


# --- the one player, the rest ---

static func _player(s: Object, main: Node, put: Callable) -> void:
	put.call("PlayerCount", func(_a: Array) -> Array: return [1.0])
	put.call("PlayerGetIndex", func(a: Array) -> Array: return [1.0 if s.call("_num", a, 0, s.NO_ACTOR) == s.HERO else -1.0])
	put.call("GetPrimaryPlayer", func(_a: Array) -> Array: return [s.HERO])
	put.call("GameGetMonsterLevel", func(_a: Array) -> Array: return [float(main.call("monster_level"))])
	put.call("GameIsLastGenConsole", func(_a: Array) -> Array: return [false])
	put.call("PowerDebugDrawSphere", func(_a: Array) -> Array: return [])
	put.call("ActorIsGold", func(_a: Array) -> Array: return [false])  # ours: gold on the ground is no actor
	put.call("ActorIsInLootRun", func(_a: Array) -> Array:
		var rift: Dictionary = main.get("rift")
		return [not rift.is_empty() and String(main.get("current_hero").get("world", "")) == String(rift.get("world", ""))])
	put.call("ActorsInSameLevelArea", func(a: Array) -> Array:
		var x: Vector3 = s.call("_pos", s.call("_arg", a, 0))
		var y: Vector3 = s.call("_pos", s.call("_arg", a, 1))
		if is_nan(x.x) or is_nan(y.x):
			return [false]
		var area := String(main.call("area_at", x))
		return [not area.is_empty() and area == String(main.call("area_at", y))])
	put.call("EventSendToActor", func(a: Array) -> Array:  # (event, sender, receiver[, number])
		var world: Object = main.get("scripting")
		if world != null:
			var by: Variant = _world_number(s, world, s.call("_arg", a, 1))
			var to: Variant = _world_number(s, world, s.call("_arg", a, 2))
			world.call("user_event", Lua.to_text(s.call("_arg", a, 0)), float(by) if by != null else -1.0,
					[to] if to != null else [])
		return [])
	put.call("PowerGoldDropOnMonster", func(a: Array) -> Array:  # (attacker, target, gold)
		var at: Vector3 = s.call("_pos", s.call("_arg", a, 1))
		if s.call("_num", a, 2) > 0.0 and not is_nan(at.x):
			main.call("_drop", s.call("_g"), {"gold": int(s.call("_num", a, 2))}, at)
		return [])
	for name: String in ["TreasureClassDropAtActor", "TreasureClassDropAtActorForPlayer"]:
		put.call(name, func(a: Array) -> Array:  # (actor, treasure class, ...)
			var at: Vector3 = s.call("_pos", s.call("_arg", a, 0))
			var path := "TreasureClass\\%s.trs" % Lua.to_text(s.call("_arg", a, 1))
			var g: Object = s.call("_g")
			if g != null and not is_nan(at.x) and bool(g.call("has", path)):
				main.call("_drop_treasure", g, path, at)
			return [s.call("_list", [])])
