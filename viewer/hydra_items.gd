extends RefCounted
## The Hydra calls the items' own powers make (legendary items, gems, sets) beside those of power_scripts.gd:
## pets let go, gizmos and drops told to buffs, gems and items worn, the hireling, cooldowns, experience. An
## actor's number is the power scripts' (power_scripts.gd _id).

const Lua := preload("res://viewer/lua_vm.gd")
const Alive := preload("res://viewer/alive.gd")
const Brains := preload("res://viewer/brains.gd")
const KanaiCube := preload("res://viewer/kanai_cube.gd")

## The rows of the power formula tables by name (GameBalance\PowerFormulaTables.gam).
const TABLE_ROWS := {"dmgtier1": 0, "dmgtier2": 1, "dmgtier3": 2, "dmgtier4": 3, "dmgtier5": 4, "dmgtier6": 5,
		"dmgtier7": 6, "healing": 7, "wdcost": 8, "runedamagebonus": 9, "legendaryprocdmg": 14}
const GEM_WORDS := ["", "Amethyst", "Emerald", "Ruby", "Topaz", "Diamond"]  # GEM_* (none, 1 .. 5)
const HIRELINGS := ["", "Hireling_Templar", "Hireling_Scoundrel", "Hireling_Enchantress"]  # HC_* 1 .. 3
const PETTYPE_HIRELING_PROXY := 26
const EXPENSIVE_PROCS := 10       # ours: how many costly procs one monster may set off (the game's number not known)
const RUN_SPEED := 10.0           # ours: units a second, for how long a queued run takes
const LET_GO_SECONDS := 2.0       # ours: a pet let go and neither killed nor taken away by its script goes then


## `s`: power_scripts.gd, whose table these join.
static func install(s: Node) -> void:
	var main: Node = s.main
	_actors(s, main)
	_worn(s, main)
	_hero(s, main)
	_blows(s, main)
	_others(s, main)


static func _monster_type(s: Node, p: Node3D) -> int:
	var g: Object = s._g()
	if g == null or p == null:
		return -1
	var mon := String((g.call("actor_info", String(p.get_meta("actor", ""))) as Dictionary).get("monster", ""))
	return int((g.call("monster_info", mon) as Dictionary).get("type", -1)) if not mon.is_empty() else -1


static func _actors(s: Node, main: Node) -> void:
	s._h("ActorGetMonsterType", func(a: Array) -> Array:  # MT_*; -1 for one that is no monster
		var p: Node3D = s._piece(s._arg(a, 0))
		return [float(_monster_type(s, p)) if p != main.walker else -1.0])
	s._h("ActorGrantsExperience", func(a: Array) -> Array:
		var p: Node3D = s._piece(s._arg(a, 0))
		return [p != null and p != main.walker and bool(p.get_meta("creature", false))
				and not bool(p.get_meta("grants_no_xp", false)) and not bool(p.get_meta("no_reward", false))
				and int(main.call("_kill_xp", p, String(main.call("_rank", p)))) > 0])
	s._h("ActorIsInTown", func(a: Array) -> Array:
		return [bool(s._valid(s._arg(a, 0))) and bool(main.call("_hero_in_town"))])
	# (pet[, player]): it is no more counted as a pet; its script then kills it or takes it away
	s._h("PowerPlayerRemovePet", func(a: Array) -> Array:
		var p: Node3D = s._piece(s._arg(a, 0))
		var e: Dictionary = s._pet_entry(p)
		if e.is_empty():
			return []
		main.hero_pets.erase(e)
		p.set_meta("let_go", e)
		main.get_tree().create_timer(LET_GO_SECONDS).timeout.connect(Alive.then(p, func(gone: Node3D) -> void:
			if gone.has_meta("let_go") and not bool(gone.get_meta("dead", false)):
				main.call("_dismiss_hero_pet", e, false)))
		return [])
	s._h("PlayerGetCurrentHireling", func(_a: Array) -> Array:
		return [s._id(main.follower_piece) if is_instance_valid(main.follower_piece) else s.NO_ACTOR])
	# (owner, HC_*): a hireling's likeness beside the hero, as a pet (ours: not the one the hero already has)
	s._h("PowerActorSummonHireling", func(a: Array) -> Array:
		var n := int(s._num(a, 1))
		var owner: Node3D = s._piece(s._arg(a, 0))
		if owner == null or owner != main.walker or n < 1 or n >= HIRELINGS.size() \
				or HIRELINGS[n] == String(main.FOLLOWERS.get(main.follower_kind, "")):
			return [s.NO_ACTOR]
		var file: String = s._actor_file(HIRELINGS[n])
		if file.is_empty():
			return [s.NO_ACTOR]
		var made: Variant = main.call("spawn_hero_pet", owner, file, String(s.current.get("power", "")), PETTYPE_HIRELING_PROXY)
		return [s._id(made) if made != null else s.NO_ACTOR])
	s._h("ActorDismissHireling", func(a: Array) -> Array:
		var e: Dictionary = s._pet_entry(s._piece(s._arg(a, 0)))
		if not e.is_empty():
			main.call("_dismiss_hero_pet", e, false)
		return [])
	s._h("PlayerActorsOnTeam", func(a: Array) -> Array:
		return [s._list([s.HERO] if s._num(a, 0) == float(s.TEAM_PLAYER) else [])])
	s._h("PlayersInTieredRift", func(_a: Array) -> Array:
		return [s._list([s.HERO] if int(main.rift.get("tier", 0)) > 0 else [])])
	s._h("ActorIsInLootRunWorld", func(_a: Array) -> Array: return [not (main.rift as Dictionary).is_empty()])
	s._h("ActorDamageByPercent", func(a: Array) -> Array:  # (actor, share of its whole life)
		var p: Node3D = s._piece(s._arg(a, 0))
		if p != null and p == main.walker:
			main.call("drain_life", float(main.life_max) * s._num(a, 1))
		elif s._is_foe(p):
			main.call("hurt_foe", p, float(main.call("_life_top", p)) * s._num(a, 1), false, "", true)
		return [])
	s._h("AllPlayersLearnMonsterLore", func(a: Array) -> Array:
		var p: Node3D = s._piece(s._arg(a, 0))
		var g: Object = s._g()
		if p != null and g != null:
			var mon := String((g.call("actor_info", String(p.get_meta("actor", ""))) as Dictionary).get("monster", ""))
			if not mon.is_empty():
				main.call("learn_lore", String((g.call("monster_info", mon) as Dictionary).get("lore", "")).get_file().get_basename(), true)
		return [])
	s._h("PowerAddTrackedActors", func(a: Array) -> Array:  # (target area)
		var had: Array = s.current.get("tracked", [])
		for id: Variant in s._area_ids(s._arg(a, 0)):
			if not had.has(id):
				had.append(id)
		return [])
	s._h("ShouldThrottleScriptActors", func(_a: Array) -> Array: return [false])  # ours: never too many
	s._h("PowerCanDoExpensiveProc", func(a: Array) -> Array:
		var p: Node3D = s._piece(s._arg(a, 0))
		return [p != null and int(p.get_meta("costly_procs", 0)) < EXPENSIVE_PROCS])
	s._h("PowerIncExpensiveProcCounter", func(a: Array) -> Array:
		var p: Node3D = s._piece(s._arg(a, 0))
		if p != null:
			p.set_meta("costly_procs", int(p.get_meta("costly_procs", 0)) + 1)
		return [])


## What is worn: the item in a slot (SLOT_* are the body slots' own numbers), its gems.
static func _worn(s: Node, main: Node) -> void:
	s._h("ActorGetItemInInventorySlot", func(a: Array) -> Array:  # (actor, slot): the item's number
		var it: Variant = main.equipped.get(int(s._num(a, 1, -1.0)))
		if s._num(a, 0, s.NO_ACTOR) != s.HERO or not it is Dictionary:
			return [s.NO_ACTOR]
		for id: Variant in s.items:
			if is_same(s.items[id], it):
				return [id]
		var id: float = s.next_actor
		s.next_actor += 1.0
		s.items[id] = it
		return [id])
	s._h("ItemIsAncient", func(a: Array) -> Array:  # (ancient or primal)
		return [int((s.items.get(s._num(a, 0, s.NO_ACTOR), {}) as Dictionary).get("ancient", 0)) > 0])
	var gems := func(a: Array, fits: Callable) -> float:  # (actor, -, slot)
		var it: Variant = main.equipped.get(int(s._num(a, 2, -1.0)))
		if s._num(a, 0, s.NO_ACTOR) != s.HERO or not it is Dictionary or main.loot == null:
			return 0.0
		var by: Dictionary = main.loot.get("by_gbid")
		return float(((it as Dictionary).get("gems", []) as Array).filter(func(gb: Variant) -> bool:
			return bool(fits.call(String((by.get(int(gb), {}) as Dictionary).get("name", ""))))).size())
	s._h("ActorGetGemCount", func(a: Array) -> Array:  # (actor, GEM_*, slot)
		var word: String = GEM_WORDS[clampi(int(s._num(a, 1)), 0, GEM_WORDS.size() - 1)]
		return [gems.call(a, func(name: String) -> bool: return not word.is_empty() and name.containsn(word))])
	s._h("ActorGetSpecificGemCount", func(a: Array) -> Array:  # (actor, the gem's name, slot)
		var want := Lua.to_text(s._arg(a, 1))
		return [gems.call(a, func(name: String) -> bool: return name.nocasecmp_to(want) == 0)])
	s._h("ActorRemoveItemByName", func(a: Array) -> Array:  # (actor, item name, worn too): used up
		var want := Lua.to_text(s._arg(a, 1))
		if s._num(a, 0, s.NO_ACTOR) != s.HERO:
			return []
		var named := func(it: Dictionary) -> bool: return String(it.get("name", "")).nocasecmp_to(want) == 0
		if s._truth(a, 2):
			for slot: Variant in main.equipped.keys():
				if named.call(main.equipped[slot]):
					var life := float(main.life)  # (a change of gear puts the hero back whole)
					main.equipped.erase(slot)
					main.call("_equipment_changed")
					main.life = minf(life, float(main.life_max))
					return []
		for e: Dictionary in main.carried:
			if e.get("item") is Dictionary and named.call(e["item"]):
				main.call("_take_from_bag", e["item"], false)
				break
		return [])
	s._h("PowerGetItemLevel", func(_a: Array) -> Array:  # of the worn item that gives the running power
		var handle := int(s.current.get("handle", -1))
		for slot: int in [1, 2, 4, 3, 5, 6, 7, 8, 9, 10, 13, 12, 11]:
			var it: Variant = main.equipped.get(slot)
			if it is Dictionary and main.legendary_powers != null and int((main.legendary_powers.item_power(it) as Array)[0]) == handle:
				return [float(KanaiCube.item_level_of(it))]
		return [float(s.ITEM_LEVEL_DEFAULT)])  # ours: one from the cube, or a set's, as a level 70 item
	s._h("PowerGetLookupTableValue", func(a: Array) -> Array:  # (table row's name, column: the item level)
		var g: Object = s._g()
		var row := int(TABLE_ROWS.get(Lua.to_text(s._arg(a, 0)).to_lower(), -1))
		return [float(g.call("formula_table", row, int(s._num(a, 1)))) if g != null and row >= 0 else 0.0])
	s._h("GetGBIDFromString", func(a: Array) -> Array:
		var row: Dictionary = (main.loot.get("by_name") as Dictionary).get(Lua.to_text(s._arg(a, 0)), {}) if main.loot != null else {}
		return [float(int(row.get("gbid", -1)))])
	s._h("ItemGBIDToString", func(a: Array) -> Array:
		var row: Dictionary = (main.loot.get("by_gbid") as Dictionary).get(int(s._num(a, 0)), {}) if main.loot != null else {}
		return [String(row.get("name", ""))])
	s._h("ItemDropAtActor", func(a: Array) -> Array:  # (actor, item name, for its player)
		var at: Vector3 = s._pos(s._arg(a, 0))
		var name := Lua.to_text(s._arg(a, 1))
		var row: Dictionary = (main.loot.get("by_name") as Dictionary).get(name, {}) if main.loot != null else {}
		var g: Object = s._g()
		if not row.is_empty() and g != null and not is_nan(at.x):
			if name.begins_with("HealthGlobe"):
				main.call("_drop_globe", g, at, row)
			else:
				main.call("_drop", g, {"item": row, "by_script": true}, at)
		return [])
	for name: String in ["PowerHostItemApplyTemporaryTransmog", "PowerHostItemRemoveTemporaryTransmog"]:
		s._h(name, func(_a: Array) -> Array: return [])  # ours: the item keeps its look meanwhile


static func _hero(s: Node, main: Node) -> void:
	s._h("PowerReduceAllCooldowns", func(a: Array) -> Array:  # (actor, seconds)
		if s._num(a, 0, s.NO_ACTOR) == s.HERO:
			for power: Variant in (main.skill_ready as Dictionary).keys():
				main.skill_ready[power] = float(main.skill_ready[power]) - s._num(a, 1)
			for power: Variant in (main.charge_due as Dictionary).keys():
				main.charge_due[power] = float(main.charge_due[power]) - s._num(a, 1)
			if s.passives_due < INF:
				s.passives_due = s._now()  # an item power off for its cooldown may be ready
		return [])
	s._h("PlayerGrantExperience", func(a: Array) -> Array:
		if s._num(a, 0, s.NO_ACTOR) == s.HERO and s._num(a, 1) >= 1.0 and s._g() != null:
			main.call("_gain_xp", s._g(), int(s._num(a, 1)))
		return [])
	s._h("PowerStartPassive", func(a: Array) -> Array:  # (actor, power): on until its buffs are taken off
		var power: String = s._power_ref(s._arg(a, 1))
		if s._num(a, 0, s.NO_ACTOR) != s.HERO or power.is_empty() or s.passives.has(power) or not s.runs(power):
			return []
		for r: Dictionary in s._records(power, -1, s.HERO):
			s._remove_record(r, 0, true)
		var inst: Dictionary = s._instance(power, s.HERO, s.NO_ACTOR, Vector3(NAN, 0, 0))
		inst["passive"] = true
		var outer: Dictionary = s.current
		s._begin(inst)
		s.current = outer
		return [])
	s._h("PowerBuffSetExclusiveType", func(a: Array) -> Array:  # (n, BUFF_EXCLUSIVE_TYPE_*): the last put on stays
		s._template(s.current, s._index(s._arg(a, 0)))["exclusive"] = int(s._num(a, 1))
		return [])


## The blow a buff's event is about.
static func _blows(s: Node, main: Node) -> void:
	s._h("PowerBuffAppliedDamageIsMagic", func(_a: Array) -> Array: return [int(s.applied.get("mode", 0)) == int(main.DELIVERY_MAGIC)])
	s._h("PowerBuffAppliedDamageWasBlocked", func(_a: Array) -> Array: return [bool(s.applied.has("blocked"))])
	s._h("PowerBuffAppliedDamageGetBlockedAmount", func(_a: Array) -> Array: return [float(s.applied.get("blocked", 0.0))])
	s._h("PowerBuffAppliedDamageForceCrit", func(a: Array) -> Array:
		s.applied["forced_crit"] = s._truth(a, 0)
		return [])
	s._h("PowerBuffAppliedDamageGetAttribute", func(a: Array) -> Array:  # (attribute, parameter): of the one that strikes
		return [s._attribute(s.HERO, int(s._num(a, 0, -1.0)), s._arg(a, 1))])


## What the remaining monsters', events' and buffs' scripts call.
static func _others(s: Node, main: Node) -> void:
	s._h("PlayerSetNephalemGloryActive", func(a: Array) -> Array:  # (player, on): its damage is an attribute the script sets
		main.glory_until = INF if s._truth(a, 1) else 0.0
		return [])
	s._h("PowerBuffSetMaxInstances", func(a: Array) -> Array:  # (n, the most of them)
		s._template(s.current, s._index(s._arg(a, 0)))["max"] = maxi(int(s._num(a, 1, 1.0)), 1)
		return [])
	s._h("PlayerGetPlayerIndex", func(_a: Array) -> Array: return [0.0])
	s._h("ActorPlayCallout", func(a: Array) -> Array:  # (conversation, player, who says it, ...)
		var name := Lua.to_text(s._arg(a, 0))
		var world: Object = main.get("scripting")
		if world != null:
			var fn: Variant = (world.get("hydra") as Lua.LuaTable).get_value("ActorPlayCallout")
			var by: Variant = s.HydraMonsters._world_number(s, world, s._arg(a, 2))
			if fn is Callable and by != null:
				(fn as Callable).call([by, name])  # (the level scripts give the speaker first)
		return [])
	var hidden := func(a: Array) -> bool:
		var p: Node3D = s._piece(s._arg(a, 0))
		return p != null and p != main.walker and main.spell_effects != null \
				and (main.spell_effects.call("state", p) as Dictionary).has("burrow")
	s._h("IsBurrowed", func(a: Array) -> Array: return [hidden.call(a)])
	s._h("PowerActorBurrowIn", func(a: Array) -> Array:  # (actor, hidden under the ground, ...)
		var p: Node3D = s._piece(s._arg(a, 0))
		if p != null and p != main.walker and main.spell_effects != null:
			main.spell_effects.call("_burrow_in", p, String(s.current.get("power", "")), s._truth(a, 1))
		return [])
	s._h("ActorIsAvenger", func(_a: Array) -> Array: return [false])  # ours: no avengers sent by other players
	s._h("AvengerGetPlayerKills", func(_a: Array) -> Array: return [0.0])
	s._h("ActorCrossGamePowerOn", func(_a: Array) -> Array: return [])  # ours: not begun again in the next game
	s._h("ActorCrossGamePowerOff", func(_a: Array) -> Array: return [])
	s._h("TreasureGoblinEscaped", func(_a: Array) -> Array: return [])  # tells the players; the strings hold no words for it
	s._h("ActorSetDeletesInsteadOfInactive", func(_a: Array) -> Array: return [])  # nothing goes to sleep here
	s._h("ActorItemGetOwner", func(a: Array) -> Array: return [s.HERO if bool(s._valid(s._arg(a, 0))) else s.NO_ACTOR])
	s._h("ActorIsInPostBossTieredLootRun", func(_a: Array) -> Array:
		return [int(main.rift.get("tier", 0)) > 0 and bool(main.rift.get("done", false))])
	s._h("ActorGetRareScaleFactor", func(_a: Array) -> Array: return [0.0])  # ours: a rare's size is its affixes' own
	s._h("PowerGetActorWeaponDPS", func(a: Array) -> Array:
		if s._piece(s._arg(a, 0)) != main.walker:
			return [0.0]
		return [float(main.call("_weapon_hit")) * float(main.call("attacks_per_second"))])
	# the power's own caps (its tags; none told: no cap)
	for cap: Array in [["PowerGetSummonMaxConcurrent", Brains.TAG_SUMMON_ALIVE], ["PowerGetSummonMaxTotal", Brains.TAG_SUMMON_TOTAL]]:
		var tag := int(cap[1])
		s._h(String(cap[0]), func(_a: Array) -> Array:
			var g: Object = s._g()
			return [Brains.power_tag(g, String(s.current.get("power", "")), tag, -1.0) if g != null else -1.0])
	# the item a power was started by (a scroll used): its number
	s._h("PowerGetAlternateSourceActor", func(_a: Array) -> Array:
		var it: Variant = s.current.get("item_used")
		if not it is Dictionary:
			return [s.NO_ACTOR]
		var id: float = s.next_actor
		s.next_actor += 1.0
		s.items[id] = it
		return [id])
	s._h("ActorDeleteInventoryItem", func(a: Array) -> Array:  # (actor, item): one of it is used up
		var it: Variant = s.items.get(s._num(a, 1, s.NO_ACTOR))
		if it is Dictionary and not (main.call("carried_entry", it) as Dictionary).is_empty():
			main.call("_take_from_bag", it, false)
		return [])
	# (actor, whom to): it runs there, the wait after it as long as the way takes (ours: no end of a walk is told)
	s._h("QActorRunToLocation", func(a: Array) -> Array:
		var p: Node3D = s._piece(s._arg(a, 0))
		var to: Vector3 = s._pos(s._arg(a, 1))
		if p != null and not is_nan(to.x):
			p.set_meta("runs_until", float(s._now()) + Vector2(to.x - p.position.x, to.y - p.position.y).length() / RUN_SPEED)
		return s.HydraMonsters.lend_named(s, "QActorRunToLocation", a, [0, 1]))
	s._h("WaitForQEmpty", func(a: Array) -> Variant:
		var p: Node3D = s._piece(s._arg(a, 0))
		return Lua.Suspend.new("", maxf(float(p.get_meta("runs_until", 0.0)) - float(s._now()), 0.0) if p != null else 0.0))
