## The powers' own scripts (07_scripts.md, braki2 181): a scripted power (its `scripted` word and a Lua
## chunk at its script pair, D3Game.power_script_info) does what its chunk says. Each power file gets a
## machine of its own (lua_vm.gd) with the shared library (Script\HydraInit.scr) run first, and the
## power family of the Hydra calls below; each use of the power is an instance (its cursors, target
## areas, payloads, buffs, stored values, tracked actors) whose entry points the engine calls by name,
## each as its own coroutine: OnCreate (once, when the instance is made), OnStart, OnContact0..3 (one
## per enabled contact keyframe of the animation, by its index, braki2 202), OnEnd, OnInterrupt and
## Buff<n><Event> once the script enabled that event (PowerBuffEnable<Event>).
##
## Which powers run here: a power whose chunk calls only Hydra functions this file has (the chunk's
## constant tables read statically, `missing`), with a dispatcher the engine has (Template 0x50000,
## default 6: animation 3 and 6, non-animation 7, 8, 9, 11, 24, 25, 35). The others keep the engine's
## older path (main.gd _skill_lands: the description's numbers), so nothing stops working.
##
## Actors are numbers: the hero is 1 (as in scripting.gd), the foes and things the engine shows get a
## number on first sight, proxies (PowerCreateProxyActorOnCursor) are points of our own. Distances are
## on the ground (x, y), as main.gd measures them.
##
## A power's owner is the hero (cast, the passives) or a monster (cast_by: an elite affix's on-spawn or
## on-death power, braki2 189). A monster's power takes the hero as its enemy and the other monsters as
## its allies (_gather); its payloads hurt the hero with the owner's blow (main.gd monster_blow) times
## their scalar (main.gd hurt_hero); its buffs' attributes count on the monster holding them (stats_of:
## main.gd _advance, _monster_attack_speed); its buffs' OnHitEffect comes when the monster's blow lands
## on the hero (hero_hit). Ours: its formulas are evaluated as the hero's (skills.gd context).
##
## Our readings (ours), where the data and the description stop:
##   - the arguments of the calls are read from how the scripts use them (a survey of the hero powers'
##     chunks): PowerCreateBuff(n, flag, seconds) or (flag, seconds), 0 seconds a buff without end;
##     PowerPayloadAddStun(p, chance, seconds), AddFreeze(p, seconds), AddSlow(p, magnitude, seconds),
##     AddChill(p, magnitude, seconds), SetKnockback(p, magnitude, ...); PowerCreateTargetAreaPie(radius,
##     angle) from the owner toward the cast target, the angle the pie's whole width;
##   - the melee target area (PowerCreateTargetAreaMelee) is the hero's blow (main.gd _strike): every
##     foe within HIT_REACH (9) and HIT_ARC (60 degrees each side) of its facing, the user's rule, not the
##     game's single target;
##   - PowerCreateTargetAreaAOE(radius) is round the power's source (braki2 201): the owner's place, or
##     where the power started when the owner is gone; never the cast target point (a script wanting
##     the area there makes a cursor or a proxy and uses the AroundCursor / AroundActor form). The
##     plain pie and the melee area start from the same source;
##   - a payload's damage is the weapon's blow (main.gd _weapon_hit) times its scalar, the blow then
##     taken through main.gd _hit_foes (the main attribute's share, crits, resistances);
##   - PowerBuffAppliedDamageModifyByPercent(p) multiplies the blow by 1 + p;
##   - attributes a buff adds count on the hero through the engine's stat names (set_bonuses.gd
##     stat_name, EXTRA_STATS); an attribute the engine has no name for is kept and does nothing;
##   - ActorGetAttribute answers the attributes the engine keeps (ATTRIBUTES), 0 for the others;
##   - a channelled power (braki2 190) is cast when its button is first held (main.gd _start_channel);
##     PowerBuffSetPeriodicRefreshRate(n, seconds, actor), PowerBuffSetChanneled(n) and
##     PowerBuffSetUsesLockout(n) as the scripts call them; its end (released, short of resource,
##     PowerForceInterrupt) runs OnEnd then OnInterrupt and takes its channelled buffs away.
extends Node

const Lua := preload("res://viewer/lua_vm.gd")
const HydraMonsters := preload("res://viewer/hydra_monsters.gd")
const HydraItems := preload("res://viewer/hydra_items.gd")
const ParticleSystemLib := preload("res://viewer/particle_system.gd")
const SkillsLib := preload("res://viewer/skills.gd")
const PowerRules := preload("res://viewer/power_rules.gd")
const Alive := preload("res://viewer/alive.gd")
const SetBonusesLib := preload("res://viewer/set_bonuses.gd")

const HERO := 1.0
const NO_ACTOR := -1.0                 # ACDID_INVALID
const TAG_TEMPLATE := 0x50000          # TAG_POWER_TEMPLATE (d3sno power_events TEMPLATE_TAG)
const TEMPLATE_DEFAULT := 6
const ANIMATION_TEMPLATES := [3, 6]
const NON_ANIMATION_TEMPLATES := [7, 8, 9, 11, 24, 25, 35]
const PDM_THORNS := 5.0
const PDM_DOT := 4.0
const RopesLib := preload("res://viewer/ropes.gd")
const ROPE_HEIGHT := 4.0               # ours: a rope from the actor's chest
const ITEM_LEVEL_DEFAULT := 70         # ours: the item a passive comes from, when its level is not read
const ITEM_PET_KIND := 30.0            # PETTYPE_ITEM_PROC_PET_SLOT_PLAYER_HEAD (ours: one slot for all)
const INF_DISTANCE := 3.4e38          # part 2: "infinity" in the distance answers
const AISTATE_IDLE := 0.0
const AISTATE_AGGRESSIVE := 2.0
const ATTR_STRENGTH_BONUS := 18.0      # ATTRIBUTE_STRENGTH_BONUS (Dexterity 19, Intelligence 20)
const LARGE_MONSTER := 4.0             # ours: a foe this big or more counts as large
const WALK_TEMPLATES := [30, 41]       # special walk (a charge, a leap) and attack move: main.gd _special_walk
const TAG_PASSIVE_LATE := 0xAF300      # Apply Passive After Item Passives (General)
const CONTACT_BIT := 2                 # powerBits (power +0xD0) bits 2..5: contact keyframes 0..3 enabled
const LIBRARY := "Script\\HydraInit.scr"
const DAMAGE_KINDS := ["physical", "fire", "lightning", "cold", "poison", "arcane", "holy"]  # DAMAGE_TYPE_* 0..6
const TEAM_PLAYER := 2.0               # TEAM_PLAYER_0
const TEAM_MONSTER := 10.0             # TEAM_MONSTER_0
const PDM_MELEE := 1.0
const REASON_EXPIRED := 1              # BUFF_REMOVAL_REASON_*
const REASON_REPLACED := 2
const REASON_RESPECCED := 3
const REASON_DEATH := 5
const REASON_ITEM_REMOVED := 7
const TICK := 1.0 / 60.0
const ATTR_ITEM_POWER_PASSIVE := 1288
## The hero's blow (main.gd HIT_REACH, HIT_ARC): the melee target area by the user's rule.
const MELEE_REACH := 9.0
const MELEE_ARC := 60.0
const CONTACT_HEIGHT := 3.0
# script projectiles (the clean-room description of the missing Hydra functions, A0)
const TICKS := 60.0                    # speeds are units a tick
const PROJECTILE_LIFE_TICKS := 75.0    # a projectile with no distance lives 75 / speed ticks; a lob 75 ticks
const PROJECTILE_CAP := 30.0           # seconds: removed with no impact past it
const PROJECTILE_HITS := 64            # actors a projectile tells its script of
const PROJECTILE_A_TICK := 5           # collisions in one tick at most
const PROJECTILE_RADIUS := 1.0         # ours: the projectile's own width when meeting actors
const PROJECTILE_LIFT := 4.0           # ours: a straight one flies this high over the feet it left (main.gd PROJECTILE_HEIGHT)
const LOB_SPEED_CAP := 20.0            # units a tick
const LOB_REACH := 500.0
const HIT_NO_ACTORS := 0               # PROJECTILE_HIT_*
const HIT_NO_MONSTERS := 1            # ours: a contact point's height over the feet (no contact offsets read)
const BUFF_EFFECT_TAG := 0x42000       # Buff 0 Effect Group; + (n/10)*0x10 + n%10 for buff n
const BUFF_HARMFUL_OFFSET := 0x200     # the same buff's Is Harmful tag
## Buff attributes the engine counts beyond set_bonuses.gd stat_name (Switch ids; ours: the closest
## engine stat): Movement_Scalar_Uncapped_Bonus, Attacks_Per_Second_Percent_Uncapped,
## Hitpoints_Regen_Per_Second_Bonus, Hitpoints_Max_Percent_Bonus, Armor_Bonus_Percent.
const EXTRA_STATS := {184: "move_speed_uncapped", 204: "attack_speed", 127: "life_regen", 134: "life_percent",
		32: "armor_percent"}
## The 36 buff events in the engine's order (07_scripts.md "Buff events").
const BUFF_EVENTS := ["PeriodicEffect", "OnDoDamageEffect", "OnHitEffect", "OnFirstHitAttemptEffect",
		"OnGetHitEffect", "OnAttackEffect", "OnDodgeEffect", "OnCostEffect", "OnHealFromSkillEffect",
		"OnKillEffect", "OnAssistEffect", "OnItemPickupEffect", "DamageShieldEffect", "OnExpirationEffect",
		"OnRemovalEffect", "OnDeathEffect", "OnReflectEffect", "OnProjectileCreateEffect",
		"OnKnockbackLandEffect", "OnPetAddEffect", "OnMessageEffect", "OnResourceGainEffect",
		"OnGetHitWithCrowdControlEffect", "OnHitWithCrowdControlEffect", "OnEquipmentChangeEffect",
		"OnSkillChangeEffect", "OnCalloutEventEffect", "OnGizmoOperatedEffect", "OnWreckableDestroyedEffect",
		"OnTeleportedEffect", "OnPowerDamageInitEffect", "OnLootDropEffect", "OnItemSoldEffect", "OnLevelEffect",
		"OnCorpseConsumedEffect", "OnPetDismissEffect"]
## The events the engine sends (the others' Enable calls are missing on purpose: a power needing one
## keeps the older path).
const SENT_EVENTS := ["PeriodicEffect", "OnDoDamageEffect", "OnHitEffect", "OnGetHitEffect", "OnAttackEffect",
		"OnCostEffect", "OnKillEffect", "OnExpirationEffect", "OnRemovalEffect", "OnDeathEffect", "OnMessageEffect",
		"OnPetAddEffect", "OnEquipmentChangeEffect", "OnSkillChangeEffect", "OnItemPickupEffect", "OnDodgeEffect",
		"OnFirstHitAttemptEffect", "OnCorpseConsumedEffect", "OnHitWithCrowdControlEffect", "OnAssistEffect",
		"OnKnockbackLandEffect", "OnGetHitWithCrowdControlEffect", "OnPetDismissEffect", "OnHealFromSkillEffect",
		"OnReflectEffect", "OnCalloutEventEffect", "OnGizmoOperatedEffect", "OnWreckableDestroyedEffect",
		"OnPowerDamageInitEffect", "OnLootDropEffect", "OnLevelEffect", "OnItemSoldEffect"]  # (equipment, skill change, assist and knockback land enabled, not sent yet: ours)
## CROWD_CONTROL_* of the engine's control kinds (OnHitWithCrowdControlEffect).
const CC_NUMBERS := {"stun": 0, "immobilize": 1, "root": 1, "fear": 2, "freeze": 3, "blind": 4, "charm": 5,
		"slow": 6, "chill": 7, "knockback": 11}
const PDM_RANGED := 2.0
const NECRO_CORPSE_CAP := 15           # the globals' default (part 2, 6.1)
const CORPSE_SEARCH := 15.0            # ours: a corpse search radius when the power gives none
const SPIRAL_OUT := 40.0               # part 2, 4.1: the way out takes (distance / 40, at most 1) x 30 ticks
const PET_AOE_SCALAR := 0.1
const MOD_HITPOINTS := 4  # a monster's attribute modifier slot GBA_HITPOINTS (d3sno monster_attribute_indices)
## The monster modifier slots of the damage pairs (base, range): physical, fire, lightning, cold, poison,
## arcane, siege (dealt as holy) (d3sno monster_attribute_indices GBA_DAMAGE*)
const MOD_DAMAGE_PAIRS := [[22, 23, "physical"], [24, 25, "fire"], [26, 27, "lightning"], [28, 29, "cold"],
		[30, 31, "poison"], [32, 33, "arcane"], [34, 35, "holy"]]
const TAG_CAN_BE_REFLECTED := 0x42000  # actor tag Can Be Reflected (default 1)
const TAG_IS_OFFENSIVE := 0x500A0      # power IsOffensive (default 0)
const TAG_COST_MIN_TO_CAST := 0x50791  # power Resource Cost Min To Cast
const TAG_LOOKSWITCH_KEEPS := 0x50114  # power Lookswitch Doesnt Interrupt
const PETS_MOST := 64                  # a player's pets at most
const PET_COMPANION := 25              # PETTYPE_COMPANION, never made room for


var evade_holder := {}  # the instance whose PowerPreventEvade holds the hero's evade roll


## Whether a script holds the hero's evade roll: its holder's instance still going (ours: the game's
## attribute stays until cleared; here it goes with the instance, so it never sticks).
func evade_held() -> bool:
	if not evade_holder.is_empty() and bool(evade_holder.get("ended", false)):
		evade_holder = {}
	return not evade_holder.is_empty()
const CORPSE_ACTOR := "Actor\\P6_Necro_Corpse_Flesh.acr"
const MIRROR_KIND := 1                 # PETTYPE_WIZARDMIRRORIMAGE (the default of PowerSpawnMirrorImages)
## PlayerGetClass's answers (the strings the scripts compare it with) and PlayerGetClassEnum's
## (PLAYER_CLASS_*), by the hero's class (skills.gd RESOURCES keys); the class's primary resource
## (RESOURCE_TYPE_*) for OnCostEffect.
const CLASSES := {"barbarian": ["Barb", 1, 2], "crusader": ["Crusader", 5, 7], "demonhunter": ["DHunter", 0, 5],
		"monk": ["Monk", 4, 3], "necromancer": ["Necromancer", 6, 8], "witchdoctor": ["WitchDoc", 3, 0],
		"wizard": ["Wiz", 2, 1]}
const OP_GETGLOBAL := 5                # Lua 5.1 opcodes (lua_vm.gd)
const OP_GETTABLE := 6
const OP_SELF := 11
const OP_SETGLOBAL := 7
const OP_CLOSURE := 36
const NO_WRITE_OPS := [7, 8, 9, 22, 23, 24, 25, 26, 30, 31, 32, 33, 34, 35]

var main: Node = null
var hydra := Lua.LuaTable.new()
var files := {}          # power path -> {"ok", "template", "missing": [names], "vm", "handle", "late"}
var instances := {}      # instance id -> instance
var next_instance := 1
var instances_due := 0.0  # when the casts that are over are next forgotten
var paid := {}           # power -> [the id its cast to come will have, its Damage Percent Bonus], from its cost paid to that cast
var current: Dictionary = {}  # the instance whose handler runs
var threads: Array = []  # [{"thread", "vm", "inst", "until" (s)}]
var given := {}          # holder -> [its stats (stats_of), attribute -> sum], until a buff of its comes or goes
var live := {}           # "power|n|holder" -> [buff records] (skills.gd stack_buff lists)
var looks := {}          # the same -> [the handle of its Buff n Effect Group (effect_groups.gd), the node it is on]
var actor_ids := {}      # piece instance id -> actor number
var actor_pieces := {}   # actor number -> piece
var proxies := {}        # actor number -> {"at", "facing", "until"}
var next_actor := 1000000.0
var shield_hit: Array = []  # the 7 kinds' amounts of the blow the damage shields work on (empty outside)
var callback_rec: Dictionary = {}
var projectiles := {}
var leaving: Dictionary = {}
var summons := {}
var attached := {}       # an actor a power holds to another (hydra_monsters.gd) -> its carrier
var items := {}          # an item's actor number (a worn weapon: PowerGetMainHandWeapon) -> its row
var beams := {}
var necro_corpses: Array = []
var delivering_mode := PDM_MELEE  # the delivery mechanism of the payload landing now (applied["mode"])  # the hero's corpses (Node3D, meta necro_corpse), oldest first          # a beam's tip (actor number) -> {"inst", "node", "look"}        # a monster's timed summon (piece) -> when it goes (Summon_Expiration_Tick)  # the buff whose OnRemovalEffect runs (gone from live)    # actor number -> a script projectile (_launch)  # the buff whose event handler runs (PowerBuffCallbackGetStoredData)
var applied: Dictionary = {}  # the blow a damage event is about: {"amount", "factor", "target", "kind", ...}
var passives := {}       # power path -> its running passive instance
var passive_key := ""
var passives_due := INF  # when a listed power skipped for its cooldown is ready: the passives are applied again
var channel_lockouts := {}  # actor number -> its Power_Channel_Lockout_Time (s; the hero's: main.gd channel_lockout)
var buff_lockouts := {}     # "power|n|holder" -> Power_Buff_<n>_Lockout_Time (s) of a buff that uses the lockout (braki2 244)
var running_handles := {}  # power SNO handle -> true while it runs as a passive script (legendary_powers.gd skips it)
var library_chunk: Variant = null
var library_needs := {}  # a library function's name -> the Hydra names it (and the library functions it calls) read
var notes: Array[String] = []  # what failed, for the dev panel
var hero_changed := false


func setup(the_main: Node) -> void:
	main = the_main
	_build_hydra()


func _g() -> Object:
	return main.call("_native_game") if main != null else null


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


func _note(text: String) -> void:
	notes.append(text)
	if notes.size() > 200:
		notes.remove_at(0)


# --- which powers run here ---

## Whether `power` runs from its script ({"ok"} of its file); its file read and checked once.
func runs(power: String) -> bool:
	return bool(_file(power).get("ok", false))


## The Hydra names a power's chunk uses that this file does not have ([] when it runs here).
func missing(power: String) -> Array:
	return _file(power).get("missing", [])


func _file(power: String) -> Dictionary:
	if files.has(power):
		return files[power]
	var f := {"ok": false, "template": TEMPLATE_DEFAULT, "missing": [], "vm": null, "handle": -1, "late": false,
			"contacts": 0xF}
	files[power] = f
	var g := _g()
	if g == null or power.is_empty() or not bool(g.call("has", power)):
		f["missing"] = ["(no power file)"]
		return f
	var info: Dictionary = SkillsLib.info_of(g, power)
	f["handle"] = int(info.get("handle", -1))
	if info.has("power_bits"):
		f["contacts"] = (int(info["power_bits"]) >> CONTACT_BIT) & 0xF
	f["template"] = SkillsLib.int_tag(g, power, TAG_TEMPLATE, TEMPLATE_DEFAULT)
	f["late"] = SkillsLib.int_tag(g, power, TAG_PASSIVE_LATE, 0) != 0
	var chunk: Dictionary = (g.call("power_script_info", power) as Dictionary).get("chunk", {})
	if chunk.is_empty() or not bool(info.get("scripted", false)):
		f["missing"] = ["(no script)"]
		return f
	var need: Array = []
	var globals_read: Array = []
	_scan(chunk, need, globals_read)
	_load_library_needs()
	for fn_name: String in globals_read:
		for n: String in library_needs.get(fn_name, []):
			if not need.has(n):
				need.append(n)
	var lacking: Array = need.filter(func(n: String) -> bool:
		return not hydra.hash.has(n) and not CONSTANTS.has(n))
	var template := int(f["template"])
	if not (template in ANIMATION_TEMPLATES or template in NON_ANIMATION_TEMPLATES or template in WALK_TEMPLATES):
		lacking.append("(template %d)" % template)
	f["missing"] = lacking
	if not lacking.is_empty():
		return f
	var vm := Lua.new()
	vm.globals.set_value("Hydra", hydra)
	_load_library(vm)
	vm.globals.set_value("LockGlobals", func(_a: Array) -> Array: return [])  # its getfenv / setfenv: not ours
	var th := vm.start(vm.load_chunk(chunk), [], power)
	vm.resume(th)
	if th.failed != "" or th.suspended != null:
		f["missing"] = ["(chunk: %s)" % (th.failed if th.failed != "" else "waits")]
		return f
	f["vm"] = vm
	f["ok"] = true
	return f


## The Hydra names a chunk reads: GETTABLE / SELF on a register GETGLOBAL "Hydra" filled, with a
## constant key (07_scripts.md: the scripts' constant tables).
static func _scan(fn: Dictionary, out: Array, globals_read: Array) -> void:
	var code: PackedInt64Array = fn.get("code", PackedInt64Array())
	var k: Array = fn.get("constants", [])
	var marks := {}
	for w: int in code:
		var op := w & 0x3F
		var a := (w >> 6) & 0xFF
		var b := (w >> 23) & 0x1FF
		var c := (w >> 14) & 0x1FF
		if op == OP_GETGLOBAL:
			var bx := (w >> 14) & 0x3FFFF
			marks[a] = bx < k.size() and k[bx] is String and String(k[bx]) == "Hydra"
			if bx < k.size() and k[bx] is String and not globals_read.has(k[bx]):
				globals_read.append(k[bx])
			continue
		if (op == OP_GETTABLE or op == OP_SELF) and bool(marks.get(b, false)) and (c & 0x100) != 0:
			var key: Variant = k[c & 0xFF] if (c & 0xFF) < k.size() else null
			if key is String and not out.has(key):
				out.append(key)
		if not op in NO_WRITE_OPS:
			marks[a] = false
	for p: Dictionary in fn.get("protos", []):
		_scan(p, out, globals_read)


## The library's functions (Script\HydraInit.scr: each a CLOSURE its main function stores in a global)
## and the Hydra names each reads, with those of the library functions it reads; LockGlobals left out
## (replaced, its getfenv / setfenv not ours).
func _load_library_needs() -> void:
	if not library_needs.is_empty():
		return
	library_needs["(read)"] = []
	var chunk: Variant = _library()
	if not chunk is Dictionary:
		return
	var code: PackedInt64Array = chunk.get("code", PackedInt64Array())
	var k: Array = chunk.get("constants", [])
	var protos: Array = chunk.get("protos", [])
	var own := {}  # name -> [hydra names, globals read]
	for i in code.size():
		if (code[i] & 0x3F) != OP_CLOSURE:
			continue
		for j in range(i + 1, mini(i + 8, code.size())):
			if (code[j] & 0x3F) == OP_SETGLOBAL:
				var bx := (code[j] >> 14) & 0x3FFFF
				var proto := (code[i] >> 14) & 0x3FFFF
				if bx < k.size() and k[bx] is String and proto < protos.size():
					var names: Array = []
					var reads: Array = []
					_scan(protos[proto], names, reads)
					own[String(k[bx])] = [names, reads]
				break
	for fn_name: String in own:
		if fn_name == "LockGlobals":
			continue
		var out: Array = []
		var seen := {}
		var todo: Array = [fn_name]
		while not todo.is_empty():
			var at: String = todo.pop_back()
			if seen.has(at) or at == "LockGlobals" or not own.has(at):
				continue
			seen[at] = true
			for n: String in own[at][0]:
				if not out.has(n):
					out.append(n)
			todo.append_array(own[at][1])
		library_needs[fn_name] = out


func _library() -> Variant:
	var g := _g()
	if library_chunk == null and g != null:
		var info: Dictionary = g.call("script_info", LIBRARY) if bool(g.call("has", LIBRARY)) else {}
		library_chunk = info.get("chunk", false)
	return library_chunk


func _load_library(vm: Lua) -> void:
	if _library() is Dictionary:
		var th := vm.start(vm.load_chunk(library_chunk), [], LIBRARY)
		vm.resume(th)
		if th.failed != "":
			_note("%s: %s" % [LIBRARY.get_file(), th.failed])


# --- instances and their handlers ---

func _instance(power: String, owner: float, target: float, point: Vector3) -> Dictionary:
	var f := _file(power)
	var known: Array = paid.get(power, []) if owner == HERO else []
	paid.erase(power if owner == HERO else "")
	var id: int = next_instance if known.is_empty() else int(known[0])
	var inst := {"id": id, "power": power, "handle": int(f["handle"]), "owner": owner, "target": target,
			"point": point, "from": _pos(owner), "from_facing": _facing(owner), "passive": false, "item": false, "value": 0.0, "runes_of": power, "cursors": [], "areas": [], "payloads": [],
			"templates": {}, "made": 0, "stored": {}, "tracked": [], "enemies": true, "allies": false,
			"wreckables": false, "hits": 0, "formulas": {}, "ended": false, "interrupted": false}
	if not known.is_empty():
		inst["damage_bonus"] = float(known[1])
	inst["born"] = _now()
	instances[id] = inst
	next_instance = maxi(next_instance, id + 1)
	return inst


## Whether a cast is still in the game: under way (for INSTANCE_LONGEST at most, but the channel held: ours, some
## are never told their end), or kept by what it left: a buff, a waiting handler, a projectile, a beam.
const INSTANCE_LONGEST := 30.0
func _instance_lives(inst: Dictionary, kept := {}) -> bool:
	if not bool(inst["ended"]) and not bool(inst["passive"]) \
			and (_now() - float(inst["born"]) < INSTANCE_LONGEST or (float(inst["owner"]) == HERO
			and String((main.get("channel") as Dictionary).get("power", "")) == String(inst["power"]))):
		return true
	return (_kept_instances() if kept.is_empty() else kept).has(int(inst["id"]))


func _kept_instances() -> Dictionary:
	var kept := {0: true, int(current.get("id", 0)): true}
	for t: Dictionary in threads:
		kept[int(t["inst"]["id"])] = true
	for key: String in live:
		for r: Dictionary in live[key]:
			kept[int(r["inst"]["id"])] = true
	for id: Variant in projectiles:
		kept[int(projectiles[id]["inst"]["id"])] = true
	for id: Variant in beams:
		kept[int(beams[id]["inst"]["id"])] = true
	return kept


## The casts that are over forgotten.
func _drop_instances() -> void:
	var kept := _kept_instances()
	for id: int in instances.keys():
		if not _instance_lives(instances[id], kept):
			instances.erase(id)


## The instance of `power` the hero pays for: the one whose script pays, the channel under way, else (`to_come`) the
## cast to come in the same moment (its number kept for it, so that a buff's OnCostEffect may mark it); 0 for none.
func _paid_instance(power: String, to_come := true) -> int:
	if String(current.get("power", "")) == power and float(current.get("owner", NO_ACTOR)) == HERO:
		return int(current["id"])
	if String((main.get("channel") as Dictionary).get("power", "")) == power:
		var newest := 0
		for id: int in instances:
			var inst: Dictionary = instances[id]
			if float(inst["owner"]) == HERO and String(inst["power"]) == power and not bool(inst["ended"]):
				newest = maxi(newest, id)
		if newest > 0:
			return newest
	if not to_come or not bool(_file(power)["ok"]):
		return 0
	if not paid.has(power):
		paid[power] = [next_instance, 0.0]
		next_instance += 1
	return int(paid[power][0])


## A hero's cast of `power` at `target` (or the ground `point`): its instance after OnStart, {} when the
## power does not run here (the caller takes the older path). A non-animation power (Template 7, 8, 9,
## 11, 24, 25, 35) is all OnStart; its contact finds no OnContact handler and does nothing.
func cast(power: String, target: Node3D, point: Vector3, marker := NO_ACTOR) -> Dictionary:
	if not bool(_file(power)["ok"]):
		return {}
	var inst := _instance(power, HERO, _id(target) if target != null else marker, point)  # (`marker`: a target with no body)
	_begin_cast(inst)
	return inst


## A monster's or a placed actor's use of `power` (braki2 189, a chest's trap 132: an elite affix's on-spawn power, where it stands; its on-death
## power where it fell): the instance after OnStart, {} when the power does not run here (the caller
## keeps the engine's own way). `target` may be null, `point` the ground it aims at. `more`: what else the
## instance knows from its start ("side", "aimed": effect_groups.gd _script_cast).
func cast_by(power: String, owner: Node3D, target: Node3D, point: Vector3, more := {}) -> Dictionary:
	if owner == null or not is_instance_valid(owner) or not bool(_file(power)["ok"]):
		return {}
	var inst := _instance(power, _id(owner), _id(target) if target != null else NO_ACTOR, point)
	inst.merge(more, true)
	var world: Node = main.get("scripting")
	_begin_cast(inst)
	if world != null and is_instance_valid(owner) and owner.has_meta("script_id"):  # Actor Used Power (no target: null)
		var at: Variant = null
		if is_instance_valid(target):
			at = world.PLAYER if target == main.walker else float(target.get_meta("script_id", -1.0))
		world.tell(world.EV_USED_POWER, [float(owner.get_meta("script_id")), power.get_file().get_basename(), at])
	return inst


## Whether a power moves its owner (special walk, Template 30 or 41).
func is_walk(power: String) -> bool:
	return int(_file(power).get("template", TEMPLATE_DEFAULT)) in WALK_TEMPLATES


## A special walk arrived (with no cool-down animation of ours): OnInterrupt, then at once OnEnd.
func walk_arrived(inst: Dictionary, cooled := false) -> void:
	if inst.is_empty() or bool(inst["ended"]):
		return
	var was := bool(inst["interrupted"])
	if not was and not cooled:  # after a cool-down only OnEnd
		inst["interrupted"] = true
		_call(inst, "OnInterrupt", [])
	inst["ended"] = true
	_call(inst, "OnEnd", [])
	_end_beams_of(inst)


## A non-animation power (Template 7, 8, 9, 11, 24, 25, 35: not the owner's main action) has OnStart and,
## in the same tick, OnContact0 (a combo power's: its combo level's) whatever its contact bits, and never
## an OnEnd (the clean-room description of templates 30 and 35).
func _non_animation(power: String) -> bool:
	return int(_file(power).get("template", TEMPLATE_DEFAULT)) in NON_ANIMATION_TEMPLATES


func _begin_cast(inst: Dictionary) -> void:
	_begin(inst)
	if _non_animation(String(inst["power"])) and not bool(inst["interrupted"]):
		var n := 0
		var power := String(inst["power"])
		if SkillsLib.combo_stages(_g(), power) > 0:
			n = posmod(int((main.combo_stage.get(power, [1, 0.0]) as Array)[0]) - 1, SkillsLib.combo_stages(_g(), power))
		contact(inst, n)
		inst["ended"] = true  # no OnEnd


## Whether an instance is the hero's (its owner the hero): else a monster's.
func _hero_side(inst: Dictionary) -> bool:
	if inst.has("side"):  # a reflected projectile's instance: the reflector's side (hydra part 2, 4.3)
		return bool(inst["side"])
	return _hero_owned(inst)


## Whether the instance's owner is the hero, a pet or summon of its or its follower, whatever side the
## instance is on now: whose numbers its formulas read.
func _hero_owned(inst: Dictionary) -> bool:
	var owner := float(inst.get("owner", HERO))
	if owner == HERO:
		return true
	var p := _piece(owner)  # a hero's pet or summon, or its follower: the hero's side
	return p != null and (p.has_meta("hero_pet") or p == main.follower_piece)


## Whether the instance's owner is not the hero (a monster, a trapped chest): its enemy the hero.
func _hostile_owner(inst: Dictionary) -> bool:
	return not inst.is_empty() and not _hero_side(inst)


## A new instance's first handlers: OnCreate (its stored values, criteria, buffs), then OnStart.
func _begin(inst: Dictionary) -> void:
	_call(inst, "OnCreate", [])
	_call(inst, "OnStart", [])


## Whether the power enables its animation's contact keyframe `n` (powerBits bit 2 + n; every one when
## the power file gives no bits).
func contact_enabled(power: String, n: int) -> bool:
	if _non_animation(power):
		return false  # its one contact came with its start (_begin_cast)
	return n >= 0 and n < 4 and ((int(_file(power).get("contacts", 0xF)) >> n) & 1) == 1


## Whether the power's script has a handler for contact `n`.
func has_contact(power: String, n: int) -> bool:
	var vm: Lua = _file(power).get("vm")
	return vm != null and vm.globals.get_value("OnContact%d" % n) != null


## The cast's contact `n` (the index of its animation's contact keyframe): OnContact<n>, nothing when the
## script has no such handler (no fallback) or the cast was interrupted. The foes and things its payloads
## reached.
func contact(inst: Dictionary, n: int) -> int:
	if inst.is_empty() or bool(inst["interrupted"]):
		return 0
	var power := String(inst["power"])
	var owner := _piece(inst["owner"])
	if owner != null and not _non_animation(power):  # (a power with no animation has no contact frame)
		main.call("_contact_look", power, owner, n)
	var before := int(inst["hits"])
	_call(inst, "OnContact%d" % n, [])
	return int(inst["hits"]) - before


## The cast is over (its animation done): OnEnd (the End route; the instance lives on in its buffs
## and waiting handlers).
func finish(inst: Dictionary) -> void:
	if inst.is_empty() or bool(inst["ended"]):
		return
	inst["ended"] = true
	_call(inst, "OnEnd", [])
	_end_beams_of(inst)
	if inst.has("hid") and not threads.any(func(t: Dictionary) -> bool: return is_same(t["inst"], inst)):
		_hide_piece(inst["hid"], false)  # over with its owner out of sight, and nothing left to show it (ours)
		inst.erase("hid")


## A channel of the hero's ended (main.gd _end_channel: released, out of resource, interrupted): its
## abort is forced, so OnEnd and then OnInterrupt run (07_scripts.md), and the instance's channelled
## buffs go (braki2 190).
func end_channel(inst: Dictionary) -> void:
	if inst.is_empty():
		return
	finish(inst)
	interrupt(inst)
	for key: String in live.keys():
		for r: Dictionary in (live.get(key, []) as Array).duplicate():
			if is_same(r["inst"], inst) and bool(r.get("channel", false)):
				_remove_record(r, 0, true)


## The Interrupt route: OnInterrupt once, then every waiting handler of the instance stops.
func interrupt(inst: Dictionary) -> void:
	if inst.is_empty() or bool(inst["interrupted"]):
		return
	inst["interrupted"] = true
	inst["ended"] = true
	_call(inst, "OnInterrupt", [])
	var waiting := threads.size()
	threads = threads.filter(func(t: Dictionary) -> bool: return not is_same(t["inst"], inst))
	if threads.size() < waiting:  # what its script would have put back (ours)
		HydraMonsters.put_back(self, inst)
	_end_beams_of(inst)
	if inst.has("hid"):  # cut while its script had it out of sight: shown again (ours)
		_hide_piece(inst["hid"], false)
		inst.erase("hid")


## The beams an instance left when it is over (its tips: the game's die with the power).
func _end_beams_of(inst: Dictionary) -> void:
	for id: float in beams.keys():
		if is_same(beams[id]["inst"], inst):
			_end_beam(id)


## Runs handler `name` of the instance as a coroutine (a missing one is skipped).
func _call(inst: Dictionary, name: String, args: Array) -> void:
	var f := _file(String(inst["power"]))
	var vm: Lua = f.get("vm")
	if vm == null:
		return
	var fn: Variant = vm.globals.get_value(name)
	if fn == null:
		return
	var th: Lua.LuaThread = vm.start(fn, args, "%s %s" % [String(inst["power"]).get_file().get_basename(), name])
	var outer := current
	var outer_error := vm._error
	current = inst
	vm.resume(th)
	current = outer
	if not outer.is_empty():
		vm._error = outer_error  # a nested handler's failure is its own
	_after(vm, th, inst)


func _after(vm: Lua, th: Lua.LuaThread, inst: Dictionary) -> void:
	if th.failed != "":
		_note(th.failed)
		return
	if th.suspended != null:
		threads.append({"thread": th, "vm": vm, "inst": inst, "until": _now() + maxf(th.suspended.seconds, 0.0)})


func _process(_delta: float) -> void:
	if main == null:
		return
	var now := _now()
	for t: Dictionary in threads.duplicate():
		if now < float(t["until"]) or not threads.has(t):
			continue
		threads.erase(t)
		var outer := current
		current = t["inst"]
		(t["vm"] as Lua).resume(t["thread"], [])
		current = outer
		_after(t["vm"], t["thread"], t["inst"])
	for key: String in live.keys():
		if not live.has(key):
			continue
		for rec: Dictionary in (live[key] as Array).duplicate():
			_tick_buff(rec, now)
	_keep_hero_looks()
	_fly(now, _delta)
	HydraMonsters.step(self)
	for p: Variant in summons.keys():
		if not is_instance_valid(p):
			summons.erase(p)
		elif now >= float(summons[p]):
			summons.erase(p)
			main.call("_take_out_piece", p)  # its time up: gone, no loot (ours: no death fall)
	if not complex_looks.is_empty():
		_step_looks()
	for id: float in proxies.keys():
		if float(proxies[id]["until"]) < now:
			_proxy_gone(id)
	if now >= instances_due:
		instances_due = now + 5.0
		_drop_instances()
	if now >= passives_due:
		passives_due = INF
		main.call("_apply_passives", true)
	if hero_changed:
		hero_changed = false
		_sync_form()
		var g := _g()
		if g != null and main.walker != null:
			main.call("_hero_progress", g, false)


## The bar of the hero's newest live buff that gives a form's skills (PowerBuffSetSkillOverrides),
## told to main.gd when it changes ([] gives the hero's own back).
var form_now: Array = []
func _sync_form() -> void:
	var best: Array = []
	var start := -INF
	for key: String in live:
		for r: Dictionary in live[key]:
			if float(r["holder"]) != HERO:
				continue
			var t: Dictionary = ((r["inst"] as Dictionary).get("templates", {}) as Dictionary).get(int(r["n"]), {})
			if t.has("overrides") and float(r["start"]) >= start:
				start = float(r["start"])
				best = t["overrides"]
	if best != form_now:
		form_now = best
		main.call("set_skill_overrides", best)


# --- actors ---

func _id(piece: Node3D) -> float:
	if piece == null or not is_instance_valid(piece):
		return NO_ACTOR
	if piece == main.walker:
		return HERO
	var key := piece.get_instance_id()
	if not actor_ids.has(key):
		actor_ids[key] = next_actor
		actor_pieces[next_actor] = piece
		next_actor += 1.0
	return float(actor_ids[key])


func _piece(id: Variant) -> Node3D:
	if not (id is float or id is int):
		return null
	var n := float(id)
	if n == HERO:
		return main.walker if main.walker != null and is_instance_valid(main.walker) else null
	var p: Variant = actor_pieces.get(n)
	return p if p != null and is_instance_valid(p) else null


func _valid(id: Variant) -> bool:
	return _piece(id) != null or ((id is float or id is int) and (proxies.has(float(id)) or _placed(id)))


## Whether a number is a placed actor's with no body (ActorIDFromName: a marker a level script names).
func _placed(id: Variant) -> bool:
	return float(id) >= SCRIPT_ACTORS and _script_id(float(id)) != null


func _alive(id: Variant) -> bool:
	var p := _piece(id)
	if p == null:
		return (id is float or id is int) and proxies.has(float(id))
	if p == main.walker:
		return not bool(main.hero_dead)
	return not p.get_meta("dead", false)


func _pos(id: Variant) -> Vector3:
	var p := _piece(id)
	if p != null:
		return p.position
	if (id is float or id is int) and proxies.has(float(id)):
		return proxies[float(id)]["at"]
	if (id is float or id is int) and _placed(id):
		return main.scripting.call("_position", float(id) - SCRIPT_ACTORS)
	return Vector3(NAN, 0, 0)


func _facing(id: Variant) -> float:
	var p := _piece(id)
	if p != null:
		return p.rotation.z
	if (id is float or id is int) and proxies.has(float(id)):
		return float(proxies[float(id)]["facing"])
	return 0.0


func _is_foe(p: Node3D) -> bool:
	return p != null and p.visible and p != main.walker and not p.get_meta("dead", false) and bool(main.call("_foe", p))


func _is_thing(p: Node3D) -> bool:
	return p != null and p != main.walker and p.visible and bool(main.call("_breakable", p))


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.y - b.y).length()


const SCRIPT_ACTORS := 2.0e9  # a marker without a body, among the actor numbers (ActorsLinkedByActor)
const WORLD_CALLS := [["ActorWarpToActor", [0, 1]], ["QActorStopAllQueuedActions", [0]], ["QActorWait", [0]],
		["QActorRunToFrontOf", [0, 1]], ["QActorFaceActor", [0, 1]], ["QActorPower", [0, 2]]]  # [name, its actors' places]
const OPEN_REACH := 40        # squares searched for open ground near a cursor (ours)


## The scripting number of a placed actor (a body's, or a bare marker's of ActorsLinkedByActor), or null.
func _script_id(x: Variant) -> Variant:
	var id: Variant = null
	if x is float and x >= SCRIPT_ACTORS:
		id = x - SCRIPT_ACTORS
	else:
		var p := _piece(x)
		id = p.get_meta("script_id") if p != null and p != main.walker and p.has_meta("script_id") else null
	return id if id != null and main.scripting.actors.has(id) else null


func _hide_piece(piece: Variant, on: bool) -> void:
	if is_instance_valid(piece):
		(piece as Node3D).set_meta("power_hidden", on)
		(piece as Node3D).visible = not on


## The actors the instance may target passing `inside` (a Callable (piece, size) -> bool), as numbers:
## the hero's power the foes as enemies, things that break, the hero as its ally; a monster's power the
## hero as its enemy, the other monsters (not itself) as its allies.
## `about` and `reach`: a circle nothing outside of which (past its own size) can pass, looked at first.
func _gather(inst: Dictionary, inside: Callable, about := Vector3.ZERO, reach := INF) -> Array:
	var out: Array = []
	if bool(inst.get("corpses_only", false)):  # PowerSetTargetsNecroCorpses: only the hero's corpses
		for c: Variant in necro_corpses:
			if is_instance_valid(c) and inside.call(c, 1.0):
				out.append(_id(c))
		return out
	var hero_side := _hero_side(inst)
	var owner := _piece(inst.get("owner", HERO))
	# only what a blow may reach: a town's or a bog's thousands of plain things are never a target
	var no_side := bool(inst.get("only_aimed", false))  # (a creature on no side: only the one it is aimed at)
	var things := hero_side and bool(inst["wreckables"]) and not bool(main.call("_ignores_wreckables", String(inst["power"])))
	var some: Array = []
	if not bool(inst.get("players_only", false)) and not no_side:
		some = main.call("blow_targets", things) if reach == INF else main.call("blow_targets_near", things, about, reach)
	for one: Variant in some:
		if not is_instance_valid(one) or not (one as Node3D).visible:
			continue
		var p := one as Node3D
		if inst.get("ignores_pets", false) and bool(main.call("is_hero_ally", p)):
			continue
		if reach < INF:
			var most: float = reach + float(main.call("_size", p))
			if (p.position.x - about.x) * (p.position.x - about.x) + (p.position.y - about.y) * (p.position.y - about.y) > most * most:
				continue
		if hero_side and not bool(main.call("_targetable", p)):
			continue
		var foe := _is_foe(p)
		var ally := not hero_side and bool(inst["enemies"]) and bool(main.call("is_hero_ally", p))  # a pet, the follower (braki2 356)
		var take := (hero_side and bool(inst["enemies"]) and foe) or (things and _is_thing(p)) \
				or (not hero_side and bool(inst["allies"]) and foe and p != owner) or ally
		if take and bool(inside.call(p, float(main.call("_size", p)) if foe or ally else 1.0)):
			out.append(_id(p))
	var hero_wanted := bool(inst["allies"]) if hero_side else bool(inst["enemies"])
	if inst.get("ignores_players", false) or (inst.get("ignores_owner", false) and owner == main.walker):
		hero_wanted = false
	if hero_wanted and not no_side and main.walker != null and not bool(main.hero_dead) and bool(inside.call(main.walker, 1.0)):
		out.append(HERO)
	# the one a world's script aims it at, though neither the hero's foe nor its friend (Maghda's blow at Cain)
	var aimed := _piece(inst.get("aimed", NO_ACTOR))
	if aimed != null and aimed != owner and aimed != main.walker and aimed.visible and (bool(inst["enemies"]) or bool(inst["allies"])) \
			and not out.has(_id(aimed)) and bool(inside.call(aimed, float(main.call("_size", aimed)))):
		out.append(_id(aimed))
	return out


# --- buffs ---

func _template(inst: Dictionary, n: int) -> Dictionary:
	if inst.is_empty():
		return {"seconds": 0.0, "rule": 0, "max": 1, "attrs": [], "events": {}, "cc": [], "dot": [], "respec": false,
				"passive_app": true, "persist": false, "icd": 0.0, "ui": {}, "stored": {}, "channel": false, "lockout": false,
				"data": 0.0, "data_f": 0.0, "shield": 0.0, "ai": []}
	var t: Dictionary = inst["templates"]
	if not t.has(n):
		t[n] = {"seconds": 0.0, "rule": SkillsLib.BUFF_STACK_NEVER, "max": 1, "attrs": [], "events": {}, "cc": [],
				"dot": [], "respec": false, "passive_app": true, "persist": false, "icd": 0.0, "ui": {}, "stored": {},
				"channel": false, "lockout": false, "data": 0.0, "data_f": 0.0, "shield": 0.0, "ai": []}
	return t[n]


## Whether any buff of `power`'s scripts is on `piece` (brains.gd conditions 40 / 41), or its buff `n`.
func has_power_buff(power: String, piece: Node3D, n := -1) -> bool:
	if piece == null or not is_instance_valid(piece) or not bool(_file(power)["ok"]):
		return false
	if n >= 0:
		return not (live.get(_key(power, n, _id(piece)), []) as Array).is_empty()
	var head := power + "|"
	var tail := "|%s" % _id(piece)
	for key: String in live:
		if key.begins_with(head) and key.ends_with(tail) and not (live[key] as Array).is_empty():
			return true
	return false


func _key(power: String, n: int, holder: float) -> String:
	return "%s|%d|%s" % [power, n, holder]


## Buff `n` of the instance put on `holder` by its stack rule (skills.gd stack_buff); false when refused.
func _apply_buff(inst: Dictionary, n: int, holder: float) -> bool:
	if not _alive(holder):
		return false
	var t := _template(inst, n)
	t["applied"] = true
	var now := _now()
	var seconds := float(t["seconds"])
	var rec := {"inst": inst, "n": n, "holder": holder, "source": inst["owner"], "level": 1,
			"until": now + seconds if seconds > 0.0 else INF, "start": now, "attrs": (t["attrs"] as Array).duplicate(true),
			"events": (t["events"] as Dictionary).duplicate(), "respec": t["respec"], "passive_app": t["passive_app"],
			"persist": t["persist"], "next_tick": INF, "icd_until": 0.0,
			"channel": bool(t.get("channel", false)), "lockout": bool(t.get("lockout", false)),
			"data": float(t.get("data", 0.0)), "data_f": float(t.get("data_f", 0.0)), "shield": float(t.get("shield", 0.0))}  # its stored values (a new one's)
	if int(t.get("exclusive", 0)) > 0:  # another power's of the same exclusive type goes
		for other: String in live.keys():
			for r: Dictionary in (live.get(other, []) as Array).duplicate():
				if float(r["holder"]) == holder and String(r["inst"]["power"]) != String(inst["power"]) \
						and int((_template(r["inst"], int(r["n"])) as Dictionary).get("exclusive", 0)) == int(t["exclusive"]):
					_remove_record(r, 0, true)
	var periodic: Array = rec["events"].get("PeriodicEffect", [])
	if not periodic.is_empty() and float(periodic[1]) > 0.0:
		rec["next_tick"] = now + (TICK if bool(periodic[0]) else float(periodic[1]))
	var key := _key(String(inst["power"]), n, holder)
	var list: Array = live.get(key, [])
	if not SkillsLib.stack_buff(list, rec, int(t["rule"]), int(t["max"])):
		return false
	live[key] = list
	given.erase(holder)
	if not looks.has(key):
		# its look (Buff n Effect Group) is on the holder while the buff is: the game's Power Buff n
		# Visual Effect attribute, put by the buff itself (the clean-room description of buffs)
		var on := _piece(holder)
		var fx: Node = main.get("effect_groups")
		if on != null and fx != null:
			var h := int(fx.call("buff_look", String(inst["power"]), n, on))
			if h != 0:
				looks[key] = [h, on]
	_buff_effects(rec, t)
	var onto := _piece(holder)
	if onto != null and onto != main.walker:
		for at: Array in rec["attrs"]:
			if int(at[0]) == ATTR_DROPS_NO_LOOT and float(at[2]) != 0.0:
				onto.set_meta("drops_no_loot", true)  # (for good: ours)
	if onto != null and onto != main.walker:  # its AI states merged while it is on (owned by the buff)
		for state: String in t.get("ai", []):
			main.call("merge_ai_state", onto, state, 0.0, float(inst["owner"]), key)
	if holder == HERO:
		hero_changed = true
	return true


## An AI state named by a script (a name, a path or a handle) as a path ("" none).
func _ai_state_ref(x: Variant) -> String:
	if x is String:
		var s := String(x)
		return "" if s.is_empty() else (s if s.contains("\\") else "AIState\\%s.ais" % s)
	if x is float or x is int:
		var g := _g()
		var name := String(g.call("sno_name", 4, int(x))) if g != null and int(x) != -1 else ""
		return "" if name.is_empty() else "AIState\\%s.ais" % name
	return ""


## What a buff does to a foe holding it at once: its controls (main.gd control_foe) and its damage over
## time (main.gd add_dot: its damage a second for the buff's whole seconds, by the buff's stack rule and
## max, kept per power and buff index).
func _buff_effects(rec: Dictionary, t: Dictionary) -> void:
	var p := _piece(rec["holder"])
	if p == null or p == main.walker:
		return
	var seconds := float(rec["until"]) - float(rec["start"]) if float(rec["until"]) < INF else 0.0
	for c: Array in t["cc"]:
		main.call("control_foe", p, String(c[0]), seconds if seconds > 0.0 else 1.0, float(c[1]), _piece(rec["source"]))
	for d: Array in t["dot"]:
		if seconds > 0.0:
			var pet := float(t.get("pet_scale", 1.0)) if bool(main.call("is_hero_ally", p)) else 1.0
			main.call("add_dot", p, pet * float(d[1]) * float(main.call("_damage_scale")) * seconds, seconds, String(d[0]),
					"%s|%d" % [String((rec["inst"] as Dictionary).get("power", "")), int(rec["n"])], int(t["rule"]),
					int(t["max"]))


## The hero's buffs' looks put on again on a new hero node (another world, a model rebuilt), as the
## buffs live on.
func _keep_hero_looks() -> void:
	var hero := _piece(HERO)
	var fx: Node = main.get("effect_groups")
	if hero == null or fx == null:
		return
	for key: String in looks:
		var held: Array = looks[key]
		if (is_instance_valid(held[1]) and held[1] == hero) or not live.has(key):
			continue
		var rec: Dictionary = (live[key] as Array)[0]
		if float(rec["holder"]) != HERO:
			continue
		fx.call("remove", int(held[0]))
		looks[key] = [int(fx.call("buff_look", String(rec["inst"]["power"]), int(rec["n"]), hero)), hero]


func _tick_buff(rec: Dictionary, now: float) -> void:
	var holder := float(rec["holder"])
	var gone := not _alive(holder)
	if not gone and now < float(rec["until"]) and now < float(rec["next_tick"]):
		return  # nothing due (most of them, every frame)
	if not _is_live(rec):
		return  # removed by an earlier handler this frame
	if gone:
		_remove_record(rec, REASON_DEATH, false)
		return
	if now >= float(rec["until"]):
		_buff_event(rec, "OnExpirationEffect", [holder])
		_remove_record(rec, REASON_EXPIRED, true)
		return
	if now >= float(rec["next_tick"]):
		var periodic: Array = rec["events"].get("PeriodicEffect", [])
		var period := maxf(float(periodic[1]) if periodic.size() > 1 else 1.0, TICK)
		# a channelled buff's pulse (braki2 190, 244): postponed while its holder's channel lockout runs
		# (Power_Channel_Lockout_Time: the hero's main.gd channel_lockout, another actor's
		# channel_lockouts), which each pulse sets to now + period; a buff that uses the lockout and is
		# not channelled has its own (Power_Buff_<n>_Lockout_Time with the power as parameter:
		# buff_lockouts), the same rule, never touching the channel lockout; on any holder
		if bool(rec.get("channel", false)):
			var lock := float(main.channel_lockout) if holder == HERO else float(channel_lockouts.get(holder, 0.0))
			if now < lock:
				rec["next_tick"] = lock
				return
			if holder == HERO:
				main.channel_lockout = now + period
			else:
				channel_lockouts[holder] = now + period
		elif bool(rec.get("lockout", false)):
			var own_key := _key(String(rec["inst"]["power"]), int(rec["n"]), holder)
			var own_lock := float(buff_lockouts.get(own_key, 0.0))
			if now < own_lock:
				rec["next_tick"] = own_lock
				return
			buff_lockouts[own_key] = now + period
		rec["next_tick"] = now + period
		_buff_event(rec, "PeriodicEffect", [holder])


## Sends event `name` of a live buff to its Buff<n><name> handler, when the script enabled it.
func _buff_event(rec: Dictionary, name: String, args: Array) -> void:
	if not (rec["events"] as Dictionary).has(name):
		return
	var outer := callback_rec
	callback_rec = rec
	_call(rec["inst"], "Buff%d%s" % [int(rec["n"]), name], args)
	callback_rec = outer


func _is_live(rec: Dictionary) -> bool:
	var inst: Dictionary = rec["inst"]
	var list: Array = live.get(_key(String(inst["power"]), int(rec["n"]), float(rec["holder"])), [])
	return list.any(func(r: Dictionary) -> bool: return is_same(r, rec))


func _remove_record(rec: Dictionary, reason: int, tell: bool) -> void:
	var inst: Dictionary = rec["inst"]
	var key := _key(String(inst["power"]), int(rec["n"]), float(rec["holder"]))
	var list: Array = live.get(key, [])
	var at := -1
	for i in list.size():
		if is_same(list[i], rec):
			at = i
	if at < 0:
		return
	list.remove_at(at)
	given.erase(float(rec["holder"]))
	if list.is_empty():
		live.erase(key)
		var held := _piece(rec["holder"])
		if held != null and held != main.walker:
			main.call("unmerge_ai_buff", held, key)  # its merged AI states go with it
		if looks.has(key):
			var fx: Node = main.get("effect_groups")
			if fx != null:
				fx.call("remove", int(looks[key][0]))  # its look's outro
			looks.erase(key)
	if float(rec["holder"]) == HERO:
		hero_changed = true
	if tell:
		var outer_leaving := leaving
		leaving = rec  # still found by PowerBuffGetStoredData(..., removed too) in its handler
		_buff_event(rec, "OnRemovalEffect", [float(rec["holder"]), float(reason)])
		leaving = outer_leaving


## The live buff a PowerBuffGetStoredData call means: (actor, n[, from the owner only (1), removed too]) of
## the running power ({} for none).
func _stored_rec(a: Array) -> Dictionary:
	var owner_only := a.size() < 3 or _truth(a, 2)
	var list := _records(String(current.get("power", "")), _index(_arg(a, 1)), _num(a, 0, NO_ACTOR))
	if a.size() > 3 and _truth(a, 3) and not leaving.is_empty() and int(leaving["n"]) == _index(_arg(a, 1)) \
			and float(leaving["holder"]) == _num(a, 0, NO_ACTOR) and String(leaving["inst"]["power"]) == String(current.get("power", "")):
		list.append(leaving)
	for r: Dictionary in list:
		if not owner_only or float(r["source"]) == float(current.get("owner", HERO)):
			return r
	return {}


## Every live buff of `power` (index `n`, -1 all) on `holder`.
func _records(power: String, n: int, holder: float) -> Array:
	var out: Array = []
	for key: String in live:
		var list: Array = live[key]
		if list.is_empty():
			continue
		var r: Dictionary = list[0]
		if String(r["inst"]["power"]) == power and (n < 0 or int(r["n"]) == n) and float(r["holder"]) == holder:
			out.append_array(list)
	return out


## A power as the live buffs spell its file (a quest script may write its name in other letters).
func live_power(x: Variant) -> String:
	var path := _power_ref(x)
	for key: String in live:
		var list: Array = live[key]
		if not list.is_empty() and String(list[0]["inst"]["power"]).nocasecmp_to(path) == 0:
			return list[0]["inst"]["power"]
	return path


## The seconds left of the buffs a power has on the hero (the longest; 0 none), and that time set.
func foe_has(piece: Node3D, power: String) -> bool:
	return has_power_buff(power, piece)


func time_left(power: String) -> float:
	var most := 0.0
	for r: Dictionary in _records(power, -1, HERO):
		if float(r["until"]) < INF:
			most = maxf(most, float(r["until"]) - _now())
	return most


func set_time_left(power: String, seconds: float) -> void:
	for r: Dictionary in _records(power, -1, HERO):
		if float(r["until"]) < INF:
			r["until"] = _now() + seconds


## The hero smashed a thing: only the buffs of `power` are told (streaks.gd; ours: the others' OnHitEffect wait for monsters).
func thing_smashed(piece: Node3D, power: String) -> void:
	smashing = piece  # broken by now, yet what the script asks about is a breakable thing
	for r: Dictionary in _listening(HERO, "OnHitEffect"):
		if String(r["inst"]["power"]) == power:
			_buff_event(r, "OnHitEffect", [HERO, _id(piece), 0.0, delivering_mode, HERO])
	smashing = null


var smashing: Node3D = null


## Every live buff on `holder` with event `name` enabled.
func _listening(holder: float, name: String) -> Array:
	var out: Array = []
	for key: String in live:
		for r: Dictionary in live[key]:
			if float(r["holder"]) == holder and (r["events"] as Dictionary).has(name):
				out.append(r)
	return out


## The stats the script buffs on the hero give (stat -> amount), for main.gd gear_stats.
func hero_stats() -> Dictionary:
	return stats_of(HERO)


## The stats the script buffs on a monster give (stats_of), {} for one that holds none (braki2 189:
## an affix power's buff on its elite; main.gd _advance, _monster_attack_speed).
func foe_stats(piece: Node3D) -> Dictionary:
	if piece == null or not is_instance_valid(piece) or live.is_empty() or not actor_ids.has(piece.get_instance_id()):
		return {}
	return stats_of(float(actor_ids[piece.get_instance_id()]))


var _stat_names := {}  # Vector2i(attribute, parameter) -> its stat's name


## The stats the script buffs on `holder` give (stat -> amount): each attribute by its engine name
## (set_bonuses.gd stat_name, EXTRA_STATS).
func stats_of(holder: float) -> Dictionary:
	return _given(holder)[0]  # (read only: kept)


## What the buffs on `holder` give, summed once and kept until one comes or goes (_apply_buff,
## _remove_record: the only places that change them): asked for several times a frame, over some
## hundred live buffs of all the foes.
func _given(holder: float) -> Array:
	if given.has(holder):
		return given[holder]
	var out := {}
	var sums := {}
	for key: String in live:
		for r: Dictionary in live[key]:
			if float(r["holder"]) != holder:
				continue
			for a: Array in r["attrs"]:
				var id := Vector2i(int(a[0]), int(a[1]))
				sums[id] = float(sums.get(id, 0.0)) + float(a[2])
				if not _stat_names.has(id):
					var named := SetBonusesLib.stat_name({"attribute": id.x, "param": id.y})
					_stat_names[id] = named if not named.is_empty() else String(EXTRA_STATS.get(id.x, ""))
				var stat: String = _stat_names[id]
				if not stat.is_empty():
					out[stat] = float(out.get(stat, 0.0)) + float(a[2])
	given[holder] = [out, sums]
	return given[holder]


## An attribute the script buffs on the hero give (Switch id `id`, with parameter `param`: -1 for one
## without, a power's SNO handle for a per-power one, a damage or resource type), summed; `fallback`
## when no buff gives it (braki2 111: the cost overrides and reductions the scripts set).
func hero_attribute(id: int, param := -1, fallback := 0.0) -> float:
	return float((_given(HERO)[1] as Dictionary).get(Vector2i(id, param), fallback))


# --- the engine's events ---

## A blow of the hero's about to land on `piece` (main.gd hurt_foe): OnDoDamageEffect of the hero's
## buffs, which may change it (PowerBuffAppliedDamageModifyByPercent). The blow as it now is.
func dealing(piece: Node3D, amount: float, kind: String, crit: bool, power: String) -> float:
	var list := _listening(HERO, "OnDoDamageEffect")
	if String(current.get("power", "")) == power:
		amount *= 1.0 + float(current.get("damage_bonus", 0.0))  # PowerInstanceSetDamagePercentBonus
	if list.is_empty() or not applied.is_empty():
		return amount  # none, or a blow a buff event itself dealt (no chain of procs, ours)
	var outer := applied
	applied = {"amount": amount, "factor": 1.0, "target": _id(piece), "kind": kind, "crit": crit, "power": power,
			"mode": delivering_mode, "id": int(current.get("id", 0)) if String(current.get("power", "")) == power else 0}
	for r: Dictionary in list:
		_buff_event(r, "OnDoDamageEffect", [HERO, _id(piece)])
	var out := amount * float(applied["factor"])
	applied = outer
	return out


## The hero's blow at `piece` before its critical roll: OnPowerDamageInitEffect of the hero's buffs; whether one
## makes it critical (PowerBuffAppliedDamageForceCrit).
func forced_crit(piece: Node3D, power: String) -> bool:
	var list := _listening(HERO, "OnPowerDamageInitEffect")
	if list.is_empty() or not applied.is_empty():
		return false
	applied = {"amount": 0.0, "factor": 1.0, "target": _id(piece), "kind": "", "crit": false, "power": power, "mode": delivering_mode}
	for r: Dictionary in list:
		_buff_event(r, "OnPowerDamageInitEffect", [HERO, _id(piece)])
	var out := bool(applied.get("forced_crit", false))
	applied = {}
	return out


## Something the hero did or met, told to its buffs (`event` with `args` after the hero): a gizmo used (its
## actor, its ACTORGIZMO_*), a thing smashed, a callout (CET_*), a level gained.
func hero_event(event: String, args: Array = []) -> void:
	for r: Dictionary in _listening(HERO, event):
		_buff_event(r, event, ([HERO] + args).map(func(x: Variant) -> Variant: return _id(x) if x is Node3D else x))


## Every buff of `power` taken off the hero.
func take_off(power: String) -> void:
	for r: Dictionary in _records(power, -1, HERO):
		_remove_record(r, 0, true)


## An item fell to the ground at `at`: OnLootDropEffect (the hero, where it lies, its game balance id, 1).
func loot_fell(item: Dictionary, at: Vector3) -> void:
	var list := _listening(HERO, "OnLootDropEffect")
	if list.is_empty():
		return
	var id := next_actor
	next_actor += 1.0
	proxies[id] = {"at": at, "facing": 0.0, "until": _now() + 1.0}
	for r: Dictionary in list:
		_buff_event(r, "OnLootDropEffect", [HERO, id, float(int(item.get("gbid", -1))), 1.0])


## A blow of the hero's landed (`dealt` life): OnHitEffect of the hero's buffs, OnGetHitEffect of the
## foe's. (The attacker comes first, then the one hit: Punish strikes its first back, Storm Armor's
## and the Illusionist's second is their holder; as with OnDodgeEffect.)
func dealt(piece: Node3D, amount: float, kind: String, crit: bool, power: String) -> void:
	if not applied.is_empty():
		return  # a blow a buff event itself dealt (no chain of procs, ours)
	var target := _id(piece)
	var outer := applied
	applied = {"amount": amount, "factor": 1.0, "target": target, "kind": kind, "crit": crit, "power": power,
			"mode": delivering_mode}
	for r: Dictionary in _listening(HERO, "OnHitEffect"):
		_buff_event(r, "OnHitEffect", [HERO, target, amount, delivering_mode, HERO])
	# (a pet's own blow is the pet's: an elite that sparks or reflects answers it, not the hero)
	var from := HERO
	if not current.is_empty() and _piece(current.get("owner", NO_ACTOR)) != null:
		from = float(current["owner"])
	for r: Dictionary in _listening(target, "OnGetHitEffect"):
		_buff_event(r, "OnGetHitEffect", [from, target, amount, delivering_mode])
	applied = outer


## `piece` is taken away without a death (ActorDelete): the buffs on it are removed, and are told so.
func deleted(piece: Node3D) -> void:
	var holder := _id(piece)
	for key: String in live.keys():
		for r: Dictionary in (live.get(key, []) as Array).duplicate():
			if float(r["holder"]) == holder:
				_remove_record(r, 0, true)


## The hero killed `piece`: OnDeathEffect of its buffs (then the ones removed on death), OnKillEffect
## of the hero's.
func killed(piece: Node3D) -> void:
	var victim := _id(piece)
	for r: Dictionary in _listening(victim, "OnDeathEffect"):
		_buff_event(r, "OnDeathEffect", [victim, HERO])
	for key: String in live.keys():
		for r: Dictionary in (live.get(key, []) as Array).duplicate():
			if float(r["holder"]) == victim:
				_remove_record(r, REASON_DEATH, true)
	for r: Dictionary in _listening(HERO, "OnKillEffect"):
		_buff_event(r, "OnKillEffect", [HERO, victim])


## How far a power looks for corpses: around the cursor (x) and around the hero (y), its own numbers; CORPSE_SEARCH
## for both when it gives none.
func corpse_reach(power: String) -> Vector2:
	var g := _g()
	var out := Vector2(PowerRules.number(g, power, PowerRules.CORPSES_BY_CURSOR, 0.0),
			PowerRules.number(g, power, PowerRules.CORPSES_BY_SELF, 0.0)) if g != null and not power.is_empty() else Vector2.ZERO
	return out if out != Vector2.ZERO else Vector2(CORPSE_SEARCH, CORPSE_SEARCH)


## A foe fell to the hero or one of the hero's own (a pet, a follower): a necromancer's leaves a corpse.
func fell(piece: Node3D) -> void:
	if is_instance_valid(piece) and String(_class_row()[0] if not _class_row().is_empty() else "") == "Necromancer":
		if bool(main.call("_leaves_no_corpse", String(piece.get_meta("actor", "")))):
			return
		var k := _spawn_corpse(piece.position)  # ours: a necromancer's foes leave a corpse where they fell
		if _piece(k) != null:
			_piece(k).set_meta("source_actor", String(piece.get_meta("actor", "")))  # what Revive brings back


## The hero took an item (main.gd _take): OnItemPickupEffect of the hero's buffs (picker, item).
func picked_up(item: Variant) -> void:
	var list := _listening(HERO, "OnItemPickupEffect")
	if list.is_empty():
		return
	var id := next_actor
	next_actor += 1.0
	if item is Dictionary:
		items[id] = item
	for r: Dictionary in list:
		_buff_event(r, "OnItemPickupEffect", [HERO, id])


## A control put on the hero (main.gd control_hero): OnGetHitWithCrowdControlEffect of the hero's buffs
## (attacker, the hero, power, CROWD_CONTROL_*, seconds).
func hero_controlled(kind: String, seconds: float, by: Variant) -> void:
	var list := _listening(HERO, "OnGetHitWithCrowdControlEffect")
	if list.is_empty() or not CC_NUMBERS.has(kind):
		return
	var outer := applied
	applied = {"amount": 0.0, "factor": 1.0, "target": HERO, "kind": "", "crit": false, "power": "", "mode": PDM_MELEE}
	for r: Dictionary in list:
		_buff_event(r, "OnGetHitWithCrowdControlEffect", [_id(by) if by is Node3D else NO_ACTOR, HERO, -1.0,
				float(CC_NUMBERS[kind]), seconds])
	applied = outer


## The hero dismissed a pet: OnPetDismissEffect of the hero's buffs (the hero, the pet).
func pet_dismissed(piece: Node3D) -> void:
	for r: Dictionary in _listening(HERO, "OnPetDismissEffect"):
		_buff_event(r, "OnPetDismissEffect", [HERO, _id(piece)])


## The hero dodged a blow of `by`'s: OnDodgeEffect of the hero's buffs (attacker, the hero).
func dodged(by: Variant) -> void:
	var attacker := _id(by) if by is Node3D else NO_ACTOR
	var outer := applied
	applied = {"amount": 0.0, "factor": 1.0, "target": HERO, "kind": "", "crit": false, "power": "", "mode": PDM_MELEE}
	for r: Dictionary in _listening(HERO, "OnDodgeEffect"):
		_buff_event(r, "OnDodgeEffect", [attacker, HERO])
	applied = outer


## The hero lost `amount` life to `by` (a foe's piece or null): OnGetHitEffect of the hero's buffs, and
## OnHitEffect of the attacker's own buffs (an affix power's: Vampiric, braki2 189).
func hero_hit(amount: float, by: Variant, kind := "", over_time := false) -> void:
	var attacker := _id(by) if by is Node3D else NO_ACTOR
	var before := applied
	var mode := PDM_DOT if over_time else (PDM_THORNS if kind == "thorns" else maxf(float(main.get("blow_mode")), PDM_MELEE))
	# (and what they strike back sets off no more: two that reflect would not end)
	var power := "" if over_time else String(main.get("blow_power"))
	applied = {"amount": amount, "factor": 1.0, "target": HERO, "kind": kind, "crit": false, "power": power, "mode": mode}
	if not over_time and float(main.get("blow_blocked")) > 0.0:
		applied["blocked"] = float(main.get("blow_blocked"))
	for r: Dictionary in _listening(HERO, "OnGetHitEffect"):
		_buff_event(r, "OnGetHitEffect", [attacker, HERO, amount, mode])
	applied = before
	if attacker == NO_ACTOR or not applied.is_empty():
		return
	var list := _listening(attacker, "OnHitEffect")
	if list.is_empty():
		return
	var outer := applied
	applied = {"amount": amount, "factor": 1.0, "target": HERO, "kind": "", "crit": false, "power": ""}
	for r: Dictionary in list:
		_buff_event(r, "OnHitEffect", [attacker, HERO, amount, PDM_MELEE, attacker])
	applied = outer


## A blow of `amount` (`kind`) about to take the hero's life, from `by`: each of the hero's damage shields
## (buffs with DamageShieldEffect) in turn, the higher priority first, then the sooner to end, takes its
## share through its Buff<n>DamageShieldEffect handler; the rest comes back (the clean-room description
## of the missing Hydra functions, B0).
func shield(amount: float, kind: String, by: Variant) -> float:
	var list := _listening(HERO, "DamageShieldEffect")
	if list.is_empty() or amount <= 0.0 or not shield_hit.is_empty():
		return amount
	list.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
		var px := float(x["events"]["DamageShieldEffect"][1])
		var py := float(y["events"]["DamageShieldEffect"][1])
		return px > py if px != py else float(x["until"]) < float(y["until"]))
	var at := maxi(DAMAGE_KINDS.find(kind), 0)
	shield_hit = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	shield_hit[at] = amount
	var attacker := _id(by) if by is Node3D else NO_ACTOR
	for r: Dictionary in list:
		if _is_live(r):
			_buff_event(r, "DamageShieldEffect", [HERO, attacker])
	var left := 0.0
	for v: float in shield_hit:
		left += v
	shield_hit = []
	return maxf(left, 0.0)


## Takes up to `amount` off the shielded blow, kind by kind (0..6); what it took.
func _absorb(amount: float, show: bool) -> float:
	var took := 0.0
	for i in shield_hit.size():
		var t := minf(float(shield_hit[i]), amount - took)
		if t > 0.0:
			shield_hit[i] = float(shield_hit[i]) - t
			took += t
	if show and took > 0.0 and main.walker != null:
		main.call("float_number", main.walker, 11)  # the Absorb callout
	return took


## The hero starts an attack with `power` at `target`: OnAttackEffect of the hero's buffs.
func attacking(power: String, target: Node3D) -> void:
	var f := _file(power) if not power.is_empty() else {}
	for r: Dictionary in _listening(HERO, "OnAttackEffect"):
		_buff_event(r, "OnAttackEffect", [HERO, _id(target) if target != null else NO_ACTOR,
				float(f.get("handle", -1)), 0.0])


## The hero paid `cost` of its resource for `power`: OnCostEffect of the hero's buffs (the class's
## primary resource, or `resource_type` when the power paid another, braki2 110; ours: the numbers 4
## and 7 the cost again).
func spent(power: String, cost: float, resource_type := -1, to_come := true) -> void:
	var list := _listening(HERO, "OnCostEffect")
	if list.is_empty() or cost <= 0.0:
		return
	var row := _class_row()
	var kind := float(row[2]) if not row.is_empty() else -1.0
	if resource_type >= 0:
		kind = float(resource_type)
	var handle := float(_file(power)["handle"])
	var cast_id := float(_paid_instance(power, to_come))
	for r: Dictionary in list:
		_buff_event(r, "OnCostEffect", [HERO, handle, cost, kind, cost, cast_id, 0.0, cost])


## The hero died: OnDeathEffect of its buffs, then every buff not kept after death goes (DEATH).
func hero_died() -> void:
	for r: Dictionary in _listening(HERO, "OnDeathEffect"):
		_buff_event(r, "OnDeathEffect", [HERO, NO_ACTOR])
	for key: String in live.keys():
		for r: Dictionary in (live.get(key, []) as Array).duplicate():
			if float(r["holder"]) == HERO and not bool(r["persist"]):
				_remove_record(r, REASON_DEATH, true)
	passive_key = ""  # applied again at the revive


## A new world: every foe and proxy of the old one is gone (their buffs and numbers with them).
func world_changed() -> void:
	complex_looks.clear()
	resource_shown.clear()
	summons.clear()  # the old world's summons went with it
	for c: Variant in necro_corpses:
		if is_instance_valid(c):
			c.queue_free()
	necro_corpses.clear()
	for id: float in beams.keys():
		_end_beam(id)
	for id: float in projectiles.keys():
		_drop(id)  # what flew in the world left
	for key: String in live.keys():
		for r: Dictionary in (live.get(key, []) as Array).duplicate():
			if float(r["holder"]) != HERO:
				_remove_record(r, REASON_DEATH, false)
	given.clear()
	actor_ids.clear()
	actor_pieces.clear()
	for id: float in proxies.keys():
		_proxy_gone(id)
	channel_lockouts.clear()  # the old world's actors' lockouts (braki2 244); the hero's kept
	for lock_key: String in buff_lockouts.keys():
		if not lock_key.ends_with("|%s" % HERO):
			buff_lockouts.erase(lock_key)


# --- passives (182, 185): started once as buffs without end ---

## Applies the passives (braki2 182, 185, 206): `list` the powers in order, each [power path, is item
## power, its value (Item_Power_Passive)], an active skill's Synergy Power with [.., the skill, its rune]
## (its formulas read that skill's rune). Done again only when the list changed (or `force`): every buff of
## a running passive flagged "remove on passive application" goes (ITEM_REMOVED for an item power no
## longer in the list, else REPLACED), the powers no longer chosen lose the rest of their buffs
## (RESPECCED, ITEM_REMOVED for an item's), and each listed power that runs here starts again
## (OnStart), the ones with Apply Passive After Item Passives last, only when its own cooldown is done
## (main.skill_ready, braki2 204): one still on cooldown stays off, and the passives are applied again
## when that cooldown ends (ours: the game does so for a cooldown added with "reapply passives when
## finished"; which cooldowns have it is not listed, so every skipped power's counts). Answers the
## powers that run here.
## A follower's passive skill begun on it (its script's OnStart, its buffs without end); {} when it runs none.
## passive_end takes it off again, with every buff it gave (the hero's too).
func passive_by(power: String, owner: Node3D, side := true) -> Dictionary:  # (`side`: the hero's)
	if owner == null or not is_instance_valid(owner) or not runs(power):
		return {}
	var inst := _instance(power, _id(owner), _id(owner), owner.position)
	inst["passive"] = true
	if side:
		inst["side"] = true
	_begin(inst)
	return inst


func passive_end(inst: Dictionary) -> void:
	for k: String in live.keys():
		for r: Dictionary in (live.get(k, []) as Array).duplicate():
			if is_same(r["inst"], inst):
				_remove_record(r, REASON_RESPECCED, true)
	interrupt(inst)


func apply_passives(list: Array, force := false) -> Array:
	var key := str(list)
	if key == passive_key and not force:
		return passives.keys()
	passive_key = key
	var wanted := {}
	for e: Array in list:
		wanted[String(e[0])] = e
	for power: String in passives.keys():
		var inst: Dictionary = passives[power]
		var gone := not wanted.has(power)
		for k: String in live.keys():
			for r: Dictionary in (live.get(k, []) as Array).duplicate():
				if not is_same(r["inst"], inst):
					continue
				if bool(r["passive_app"]):
					_remove_record(r, REASON_ITEM_REMOVED if gone and bool(inst["item"]) else REASON_REPLACED, true)
				elif gone:
					_remove_record(r, REASON_ITEM_REMOVED if bool(inst["item"]) else REASON_RESPECCED, true)
		if gone:
			interrupt(inst)
		passives.erase(power)
	running_handles.clear()
	passives_due = INF
	var order: Array = list.filter(func(e: Array) -> bool: return not bool(_file(String(e[0]))["late"]))
	order.append_array(list.filter(func(e: Array) -> bool: return bool(_file(String(e[0]))["late"])))
	for e: Array in order:
		var power := String(e[0])
		if passives.has(power) or not runs(power):
			continue
		var ready_at := float(main.skill_ready.get(power, 0.0))
		if ready_at > _now():  # off for now, but still a power of its script (not the words' guess)
			running_handles[int(_file(power)["handle"])] = true
			passives_due = minf(passives_due, ready_at)
			continue
		var inst := _instance(power, HERO, NO_ACTOR, Vector3(NAN, 0, 0))
		inst["passive"] = true
		inst["item"] = bool(e[1])
		inst["value"] = float(e[2])
		if e.size() > 3:
			inst["runes_of"] = String(e[3])
		passives[power] = inst
		running_handles[int(inst["handle"])] = true
		_begin(inst)
	hero_changed = true
	return passives.keys()


func runs_handle(handle: int) -> bool:
	return running_handles.has(handle)


# --- the Hydra table ---

static func _arg(a: Array, i: int) -> Variant:
	return a[i] if i < a.size() else null


static func _num(a: Array, i: int, fallback := 0.0) -> float:
	var v: Variant = _arg(a, i)
	if v is float or v is int:
		return float(v)
	if v is bool:
		return 1.0 if v else 0.0
	return fallback


static func _truth(a: Array, i: int) -> bool:
	return Lua.truthy(_arg(a, i))


static func _list(ids: Array) -> Lua.LuaTable:
	var t := Lua.LuaTable.new()
	for i in ids.size():
		t.set_value(float(i + 1), ids[i])
	return t


## A power named by a script: a path from a name ("Barbarian_Bash"), a handle, or a path.
func _power_ref(x: Variant) -> String:
	if x is String:
		var s := String(x)
		return s if s.contains("\\") else "Power\\%s.pow" % s
	if x is float or x is int:
		var g := _g()
		var group := int(g.call("sno_group", "Power\\*.pow")) if g != null else -1
		var name := String(g.call("sno_name", group, int(x))) if group >= 0 else ""
		return "" if name.is_empty() else "Power\\%s.pow" % name
	return String(current.get("power", ""))


func _handle_of(name: String) -> float:
	var g := _g()
	if g == null:
		return -1.0
	var group := int(g.call("sno_group", "Power\\*.pow"))
	return float(int(g.call("sno_handle", group, name.get_file().get_basename()))) if group >= 0 else -1.0


## Script Formula `slot` of the running power (skills.gd's context: the runes (a synergy power's those of
## its active skill), the attacks a second; an item power's value as its own Item_Power_Passive), kept
## per instance.
func _formula(slot: int) -> float:
	if current.is_empty():
		return 0.0
	var cache: Dictionary = current["formulas"]
	if cache.has(slot):
		return float(cache[slot])
	var g := _g()
	var power := String(current["power"])
	var values: Dictionary = SkillsLib.context(String(current.get("runes_of", power)), 1) if _hero_owned(current) \
			else SkillsLib.damage_values(power, main.call("_damage_table"))  # a monster's, a trap's: the levels table's
	values["0,%d,-2,0" % ATTR_ITEM_POWER_PASSIVE] = float(current["value"])
	values["0,%d,%d,0" % [ATTR_ITEM_POWER_PASSIVE, int(current["handle"])]] = float(current["value"])
	var r: Dictionary = g.call("power_evaluate", power, SkillsLib.formula_tag(slot), values, "maximum", 0) if g != null else {}
	var v := float(r.get("value", 0.0))
	cache[slot] = v
	return v


func _cursor(x: Variant) -> Dictionary:
	if current.is_empty():
		return {}
	var list: Array = current["cursors"]
	var i := int(_num([x], 0, 0.0)) - 1
	return list[i] if i >= 0 and i < list.size() else {}


func _owner_pos() -> Vector3:
	return _pos(current.get("owner", HERO))


## The power's source (braki2 201): its owner's place, else (the owner gone) where the power started.
func _source_pos() -> Vector3:
	if current.is_empty():
		return Vector3(NAN, 0, 0)
	var at := _owner_pos()
	if is_nan(at.x):
		at = current.get("from", Vector3(NAN, 0, 0))
	return at


func _cast_point() -> Vector3:
	var pt: Vector3 = current.get("point", Vector3(NAN, 0, 0))
	if is_nan(pt.x) and _valid(current.get("target", NO_ACTOR)):
		pt = _pos(current["target"])
	return pt if not is_nan(pt.x) else _source_pos()


func _area(ids: Array) -> float:
	if current.is_empty():
		return 0.0
	(current["areas"] as Array).append(ids)
	return float((current["areas"] as Array).size())


## An area as a place: asked again later (a fire trench's, a totem's, each quarter of a second), it holds who is in it then.
func _area_of(inside: Callable, about: Vector3, reach := INF) -> float:
	var n := _area(_gather(current, inside, about, reach))
	if n > 0.0:
		if not current.has("places"):
			current["places"] = {}
		current["places"][int(n) - 1] = [inside, about, reach, Engine.get_process_frames()]
	return n


func _area_ids(x: Variant) -> Array:
	if current.is_empty():
		return []
	var list: Array = current["areas"]
	var i := int(_num([x], 0, 0.0)) - 1
	var place: Array = (current.get("places", {}) as Dictionary).get(i, [])
	if not place.is_empty() and int(place[3]) != Engine.get_process_frames():
		place[3] = Engine.get_process_frames()
		list[i] = _gather(current, place[0], place[1], place[2])
	return (list[i] as Array).filter(func(id: float) -> bool: return _alive(id)) if i >= 0 and i < list.size() else []


func _round_area(at: Vector3, radius: float) -> float:
	if is_nan(at.x):
		return _area([])
	return _area_of(func(p: Node3D, size: float) -> bool: return _flat(p.position, at) <= radius + size,
			at, radius)


func _pie_area(at: Vector3, facing: float, radius: float, degrees: float) -> float:
	var half := (degrees if degrees > 0.0 else 60.0) / 2.0
	var axis := Vector2(cos(facing), sin(facing))
	return _area_of(func(p: Node3D, size: float) -> bool:
		var d := Vector2(p.position.x - at.x, p.position.y - at.y)
		return d.length() <= radius + size and (d.length() < size or absf(rad_to_deg(axis.angle_to(d))) <= half), at, radius)


func _capsule_area(a: Vector3, b: Vector3, radius: float) -> float:
	var from := Vector2(a.x, a.y)
	var seg := Vector2(b.x, b.y) - from
	return _area_of(func(p: Node3D, size: float) -> bool:
		var d := Vector2(p.position.x, p.position.y) - from
		var along := clampf(d.dot(seg.normalized()) if seg.length() > 0.001 else 0.0, 0.0, seg.length())
		return d.distance_to(seg.normalized() * along if seg.length() > 0.001 else Vector2.ZERO) <= radius + size,
			a, seg.length() + radius)


## The user's melee rule: every foe (and thing) within HIT_REACH times its scale and HIT_ARC degrees of
## the owner's facing (main.gd _strike).
func _melee_area() -> float:
	var at := _source_pos()
	var facing := _facing(current.get("owner", HERO))
	var reach := MELEE_REACH
	var arc := MELEE_ARC
	return _area_of(func(p: Node3D, _size: float) -> bool:
		var d := p.position - at
		var far := Vector2(d.x, d.y).length()
		if far > float(main.call("_blow_reach", p, reach)):
			return false
		return far <= 2.0 or absf(rad_to_deg(angle_difference(facing, atan2(d.y, d.x)))) <= arc, at, reach)


func _payload(x: Variant) -> Dictionary:
	if current.is_empty():
		return {}
	var list: Array = current["payloads"]
	var i := int(_num([x], 0, 0.0)) - 1
	return list[i] if i >= 0 and i < list.size() else {}


## A payload reaches actor `id`: a thing breaks; a foe takes the weapon's blow times the scalar and
## the damage added to it, each of its kind, then the payload's controls. A monster's payload reaches
## only the hero: the owner's blow (main.gd monster_blow; monster_hit when the owner is gone) times the
## scalar and the damage added, kind by kind, through main.gd hurt_hero (its controls not read: ours).
func _deliver(p: Dictionary, id: Variant) -> void:
	var piece := _piece(id)
	if not p.is_empty() and _hero_side(current) and id != HERO and not bool(current.get("first_hit", false)) \
			and _alive(current.get("owner", HERO)):  # OnFirstHitAttemptEffect: once an instance, a target gone too
		current["first_hit"] = true
		for r: Dictionary in _listening(float(current.get("owner", HERO)), "OnFirstHitAttemptEffect"):
			_buff_event(r, "OnFirstHitAttemptEffect", [float(current.get("owner", HERO)), _num([id], 0, NO_ACTOR),
					float(current["id"]), float(current["handle"])])
	if p.is_empty() or piece == null:
		return
	if not _hero_side(current):
		if piece == main.walker:
			_deliver_to_hero(p)
		elif bool(main.call("is_hero_ally", piece)):
			_deliver_to_ally(p, piece)
		return
	if piece == main.walker:
		return
	if current.has("reflect_scalar") and bool(current.get("side", false)):
		_deliver_reflected(p, piece)  # a monster's projectile the hero reflected: its owner's blow on a foe
		return
	if not String(p.get("impact_fx", "")).is_empty():
		_play_on(piece, String(p["impact_fx"]))
	var g := _g()
	if _is_thing(piece):
		main.call("_break_thing", g, piece)
		current["hits"] = int(current["hits"]) + 1
		return
	if not _is_foe(piece):
		return
	if bool(current.get("helper", false)):  # someone a script has fight on the hero's side: a friend's blow
		var share := 1.0 if not (p["extra"] as Array).is_empty() else minf(float(p["scalar"]), 1.0)
		if share > 0.0:  # (not the hero's: no critical, no gain of his)
			main.call("_wound_foe", piece, float(main.call("_life_top", piece)) * float(main.GUARD_DAMAGE_SHARE) * share)
		current["hits"] = int(current["hits"]) + 1
		return
	var struck: Array = []
	var weapon := float(main.call("_weapon_hit"))
	var by := _piece(current.get("owner", HERO))
	if by != null and by != main.walker:  # a pet's or the follower's payload (braki2 250): as its plain blow
		var pet := _pet_entry(by)  # a pet: the summoning skill's share, the pet gem's factor
		if not pet.is_empty():
			weapon *= float(pet.get("scalar", 1.0)) * float(main.call("_gem", "pet_factor", [], 1.0))
		elif by == main.follower_piece or bool(current.get("side", false)):  # the follower: its own blow
			weapon = float(main.call("_follower_hit")) if bool(main.call("_follower_armed")) else weapon * float(main.COMPANION_SHARE)
		weapon *= float(p.get("pet_scalar", 1.0))
	# a payload turned into damage over time (PowerPayloadConvertToDOTDamageType): the hit as any other
	# (crit, bonuses, the scripts' dealing), then dealt evenly over the seconds (main.gd dot_hit)
	var outer_dot: Dictionary = main.dot_hit
	if float(p.get("dot_seconds", 0.0)) > 0.0:
		main.dot_hit = {"seconds": float(p["dot_seconds"]), "power": String(current["power"]),
				"rule": SkillsLib.BUFF_STACK_ALWAYS, "max": SkillsLib.DOT_MAX_STACK_DEFAULT}
	var outer_mode := delivering_mode
	delivering_mode = float(p.get("mode", PDM_MELEE)) if float(p.get("mode", 0.0)) > 0.0 else PDM_MELEE
	var outer_flags: Dictionary = main.payload_flags
	main.payload_flags = {"raw": _flag([p.get("PowerPayloadSetIgnoreDamageBonusAndReduction", 0.0)], 0),
			"always_get_hit": _flag([p.get("PowerPayloadSetAlwaysCauseGetHit", 0.0)], 0),
			"crit_bonus": _num([p.get("PowerPayloadSetCritDamageBonusPercent", 0.0)], 0, 0.0),
			"crit_chance": _num([p.get("PowerPayloadSetAdditionalCritChance", 0.0)], 0, 0.0),
			"no_get_hit": _flag([p.get("PowerPayloadSetNeverCauseGetHit", 0.0)], 0)}
	if p.has("PowerPayloadSetCritCap"):
		main.payload_flags["crit_cap"] = _num([p["PowerPayloadSetCritCap"]], 0, 1.0)
	var outer_skill: String = main.blow_skill  # (the hero may have cast another since)
	main.blow_skill = String(current["power"])
	if float(p["scalar"]) > 0.0:
		main.call("_hit_foes", [piece], weapon * float(p["scalar"]), String(p["kind"]), String(current["power"]), struck)
	var over: Dictionary = main.dot_hit
	for e: Array in p["extra"]:  # damage of its own, no share of the weapon's
		main.dot_hit = over if bool(e[3]) else outer_dot
		var added := _rolled(e) * (float(p.get("pet_scalar", 1.0)) if by != null and by != main.walker else 1.0)
		if added > 0.0 and is_instance_valid(piece) and not piece.get_meta("dead", false):
			main.call("_hit_foes", [piece], added, String(e[0]), String(current["power"]), struck)
	main.blow_skill = outer_skill
	main.dot_hit = outer_dot
	main.payload_flags = outer_flags
	delivering_mode = outer_mode
	current["hits"] = int(current["hits"]) + 1
	if not is_instance_valid(piece) or piece.get_meta("dead", false):
		return
	for d: Array in p.get("periodic", []):  # PowerPayloadAddPeriodicDamage: its whole over its seconds
		var kind := String(d[0]) if not String(d[0]).is_empty() else "physical"
		main.call("add_dot", piece, float(d[2]) * float(main.call("_damage_scale"))
				* (1.0 + float(current.get("damage_bonus", 0.0))), float(d[1]), kind,
				"%s|periodic" % String(current["power"]), SkillsLib.BUFF_STACK_ALWAYS, SkillsLib.DOT_MAX_STACK_DEFAULT)
	for c: Array in p["cc"]:
		if randf() < float(c[3]):
			main.call("control_foe", piece, String(c[0]), float(c[1]), float(c[2]))
			for r: Dictionary in _listening(_id(piece), "OnGetHitWithCrowdControlEffect"):
				_buff_event(r, "OnGetHitWithCrowdControlEffect", [float(current.get("owner", HERO)), _id(piece),
						float(current["handle"]), float(CC_NUMBERS.get(String(c[0]), 0)), float(c[1])])
			for r: Dictionary in _listening(float(current.get("owner", HERO)), "OnHitWithCrowdControlEffect"):
				_buff_event(r, "OnHitWithCrowdControlEffect", [float(current.get("owner", HERO)), _id(piece),
						float(current["handle"]), float(CC_NUMBERS.get(String(c[0]), 0)), float(c[1])])


## A monster's reflected projectile's payload on a foe: its owner's blow (as on the hero) times the
## reflection's damage scalar, a monster's blow (no crit, no hero bonuses; ours).
func _deliver_reflected(p: Dictionary, piece: Node3D) -> void:
	if not String(p.get("impact_fx", "")).is_empty():
		_play_on(piece, String(p["impact_fx"]))
	if not _is_foe(piece):
		return
	var owner := _piece(current.get("owner", NO_ACTOR))
	var base := 0.0
	if owner != null and owner != main.walker:
		var blow: Dictionary = main.call("monster_blow", owner, true)
		for k: String in blow:
			base += float(blow[k])
	if base <= 0.0:
		base = float(main.call("monster_hit", true))
	base *= float(current["reflect_scalar"])
	var deal := func(amount: float, kind: String) -> void:  # within its cap of the forced target's life
		if current.has("reflect_cap"):
			amount = minf(amount, float(current["reflect_cap"]))
			current["reflect_cap"] = float(current["reflect_cap"]) - amount
		if amount > 0.0 and is_instance_valid(piece) and not piece.get_meta("dead", false):
			main.call("hurt_foe", piece, amount, false, kind)
	if float(p["scalar"]) > 0.0:
		deal.call(base * float(p["scalar"]), String(p["kind"]))
	for e: Array in p["extra"]:
		deal.call(_rolled(e) * float(current["reflect_scalar"]), String(e[0]))
	current["hits"] = int(current["hits"]) + 1
	if not is_instance_valid(piece) or piece.get_meta("dead", false):
		return
	for d: Array in p.get("periodic", []):  # its damage over time and controls as on any foe
		main.call("add_dot", piece, float(d[2]) * float(current["reflect_scalar"]), float(d[1]),
				String(d[0]) if not String(d[0]).is_empty() else "physical", "%s|periodic" % String(current["power"]),
				SkillsLib.BUFF_STACK_ALWAYS, SkillsLib.DOT_MAX_STACK_DEFAULT)
	for c: Array in p["cc"]:
		if randf() < float(c[3]):
			main.call("control_foe", piece, String(c[0]), float(c[1]), float(c[2]))


## What an added damage of a payload comes to this time ([kind, minimum, spread, ...]): rolled per target.
static func _rolled(e: Array) -> float:
	return maxf(float(e[1]) + randf() * maxf(float(e[2]), 0.0), 0.0)


## Who strikes the hero: a foe, null for the hero's own reflected shot or nobody.
func _foe_or_none(owner: Node3D) -> Node3D:
	return owner if owner != main.walker else null


func _deliver_to_hero(p: Dictionary) -> void:
	var owner := _piece(current.get("owner", NO_ACTOR))
	var blow := {}
	if owner != null and owner != main.walker:
		blow = main.call("monster_blow", owner, true)
	elif owner == main.walker and current.has("reflect_scalar"):
		blow = {"physical": float(main.call("_weapon_hit"))}  # the hero's projectile a monster reflected: the hero's blow
	if blow.is_empty():
		blow = {"physical": float(main.call("monster_hit", true))}
	var outer_blow: String = main.blow_power
	var outer_mode: int = main.blow_mode
	main.blow_power = String(current.get("power", ""))
	main.blow_mode = int(p.get("mode", 0.0))
	var outer_block: float = main.blow_blocked
	main.blow_blocked = 0.0
	var by := float(current.get("reflect_scalar", 1.0))
	for d: Array in p.get("periodic", []):  # its whole evenly over its seconds (part 3, 3.4)
		_hero_dot(String(d[0]) if not String(d[0]).is_empty() else "physical", float(d[1]), float(main.call("unscaled", float(d[2]))))
	var over := float(p.get("dot_seconds", 0.0))
	var dealt := {}  # kind -> damage
	var direct := {}  # added after the payload was turned into a damage over time
	for k: String in blow:
		var kind := String(p["kind"]) if not String(p["kind"]).is_empty() else k
		dealt[kind] = float(dealt.get(kind, 0.0)) + float(blow[k]) * float(p["scalar"]) * by
	for e: Array in p["extra"]:
		var kind := String(e[0]) if not String(e[0]).is_empty() else "physical"
		var into: Dictionary = direct if over > 0.0 and not bool(e[3]) else dealt
		into[kind] = float(into.get(kind, 0.0)) + float(main.call("unscaled", _rolled(e))) * by
	if over > 0.0:
		for kind: String in dealt:
			if float(dealt[kind]) > 0.0:
				_hero_dot(kind, over, float(dealt[kind]))
		main.call("hurt_hero_by", direct, _foe_or_none(owner))
	else:
		main.call("hurt_hero_by", dealt, _foe_or_none(owner))
	main.blow_power = outer_blow
	main.blow_mode = outer_mode
	main.blow_blocked = outer_block
	current["hits"] = int(current["hits"]) + 1


## A monster's payload on a pet or the follower (braki2 356): the owner's blow as on the hero (monster_blow,
## its whole) times the scalar and each added damage, times the monsters' damage scalar (main.gd hurt_ally;
## its controls and damage over time not read: ours).
func _deliver_to_ally(p: Dictionary, piece: Node3D) -> void:
	var owner := _piece(current.get("owner", NO_ACTOR))
	var base := 0.0
	if owner != null and owner != main.walker:
		var blow: Dictionary = main.call("monster_blow", owner, true)
		for k: String in blow:
			base += float(blow[k])
	if base <= 0.0:
		base = float(main.call("monster_hit", true))
	var amount := base * float(p["scalar"])
	for e: Array in p["extra"]:
		amount += float(main.call("unscaled", _rolled(e)))
	if amount > 0.0:
		main.call("hurt_ally", piece, amount * float(main.call("_monster_damage_scalar")))
	current["hits"] = int(current["hits"]) + 1


## `total` damage of `kind` dealt to the hero evenly over `seconds`, in DOT_TICK steps.
const DOT_TICK := 0.25
func _hero_dot(kind: String, seconds: float, total: float) -> void:
	var steps := maxi(roundi(seconds / DOT_TICK), 1)
	for i in steps:
		main.get_tree().create_timer(DOT_TICK * float(i + 1)).timeout.connect(func() -> void:
			if not bool(main.hero_dead):
				main.call("hurt_hero_by", {kind: total / float(steps)}, null, main.FLOAT_DOT_TAKEN))


## A 0/1 flag argument: a number is true when not 0 (a Lua 0 is otherwise truthy).
static func _flag(a: Array, i: int) -> bool:
	var v: Variant = _arg(a, i)
	return float(v) != 0.0 if (v is float or v is int) else Lua.truthy(v)


func _kind(type: Variant) -> String:
	var i := int(_num([type], 0, -1.0))
	return DAMAGE_KINDS[i] if i >= 0 and i < DAMAGE_KINDS.size() else ""


func _h(name: String, fn: Callable) -> void:
	hydra.set_value(name, fn)


## An actor file from a script's name or SNO handle ("" for none).
func _actor_file(x: Variant) -> String:
	var g := _g()
	if g == null:
		return ""
	var name := ""
	if x is String:
		name = String(x).get_file().get_basename()
	elif x is float or x is int:
		var group := int(g.call("sno_group", "Actor\\*.acr"))
		name = String(g.call("sno_name", group, int(x))) if group >= 0 else ""
	var file := "Actor\\%s.acr" % name
	return file if not name.is_empty() and bool(g.call("has", file)) else ""


## A lob of `gravity` (units a tick squared, below 0) rising `high` over its start, coming down `dz` above it (A5):
## its speed up at the start (units a tick), the ticks it flies and how high it rises.
static func lob_of(gravity: float, high: float, dz := 0.0) -> Vector3:
	var g_tick := minf(gravity, -0.0001)
	var h := maxf(maxf(high + 1.0, dz), 1.0)
	var up := sqrt(-2.0 * g_tick * h)
	# ticks until it falls back to the target's height: up*t + g/2 t^2 = dz
	return Vector3(up, maxf((-up - sqrt(maxf(up * up + 2.0 * g_tick * dz, 0.0))) / g_tick, 1.0), h)


## A projectile of the running instance from cursor `from` toward cursor `to`: its actor number, -1 when
## it cannot be made (A0). `how`: "speed" (units a tick), "life" (s), "wall_bounce", "hug", "no_monsters",
## "hits" (PROJECTILE_HIT_*), "gravity" (a lob's, units a tick squared), "high" (over the start),
## "bounce", "keep" (not destroyed on impact), "wave" [oscillations a second, width, full width distance,
## start distance, side].
func _launch(a_from: Variant, a_to: Variant, actor: Variant, how: Dictionary) -> float:
	var c := _cursor(a_from)
	var o := _cursor(a_to)
	var file := _actor_file(actor)
	if current.is_empty() or c.is_empty() or o.is_empty() or file.is_empty():
		return NO_ACTOR
	var start: Vector3 = c["at"]
	var aim: Vector3 = o["at"]
	if is_nan(start.x) or is_nan(aim.x) or _flat(start, aim) < 0.0001 and not how.has("gravity") and not how.has("spiral"):
		return NO_ACTOR
	var id := next_actor
	next_actor += 1.0
	var way := Vector3(aim.x - start.x, aim.y - start.y, 0.0).normalized()
	if way.length() < 0.5:
		way = Vector3(cos(float(c["facing"])), sin(float(c["facing"])), 0.0)  # a spiral from its centre
	var vel := Vector3.ZERO
	var life := 0.0
	if how.has("gravity"):  # a lob: lands at the target point (A5)
		var flat := _flat(start, aim)
		if flat >= LOB_REACH:
			return NO_ACTOR
		var lob := lob_of(float(how["gravity"]), float(how.get("high", 0.0)), aim.z - start.z)
		var t := lob.y
		vel = way * (flat / t) + Vector3(0, 0, lob.x)
		if vel.length() > LOB_SPEED_CAP:
			vel = vel.normalized() * LOB_SPEED_CAP
		vel *= TICKS
		life = float(how.get("life", 0.0))
		life = life if life > 0.0 else (t + 1.0) / TICKS if float(how.get("bounce", 0.0)) <= 0.0 else PROJECTILE_LIFE_TICKS / TICKS
	else:
		var speed := float(how.get("speed", 0.0))
		if speed < 0.000001:
			return NO_ACTOR
		vel = way * speed * TICKS
		if how.has("life"):
			life = float(how["life"])
		else:
			var dist := float(how.get("distance", 0.0))
			life = floorf(dist / speed) / TICKS if dist > 0.0 else PROJECTILE_LIFE_TICKS / speed / TICKS
	var now := _now()
	var pr := {"inst": current, "start": start, "at": start, "vel": vel, "way": way, "born": now,
			"until": now + maxf(life, TICK), "hit": [], "told": 0, "pierce": 0.0, "how": how, "gone": false,
			"ground": aim.z if how.has("gravity") else start.z, "node": null, "file": file}
	var node: Node3D = main.call("effect_at", file, start + Vector3(0, 0, 0.0 if how.has("gravity") else PROJECTILE_LIFT),
			atan2(way.y, way.x))
	pr["node"] = node
	if float(current.get("owner", HERO)) == HERO:
		main.call("_element_look", node, file)
	projectiles[id] = pr
	proxies[id] = {"at": start, "facing": atan2(way.y, way.x), "until": INF}
	for r: Dictionary in _listening(float(current.get("owner", HERO)), "OnProjectileCreateEffect"):
		_buff_event(r, "OnProjectileCreateEffect", [float(r["holder"]), id])
	return id


## Every script projectile one frame on: its way, walls and ground, the actors it meets (A0).
func _fly(now: float, dt: float) -> void:
	for id: float in projectiles.keys():
		var pr: Dictionary = projectiles.get(id, {})
		if pr.is_empty() or bool(pr["gone"]):
			continue
		var how: Dictionary = pr["how"]
		if now - float(pr["born"]) > PROJECTILE_CAP:
			_drop(id)  # past the cap: gone with no impact
			continue
		var was: Vector3 = pr["at"]
		if bool(pr.get("stopped", false)):  # it stays where it is till its time is up
			if now >= float(pr["until"]):
				_land(id, false)
			continue
		var next: Vector3
		if pr.has("speed_back") and now >= float(pr["speed_back"]):
			pr["vel"] = (pr["vel"] as Vector3) / float(pr.get("speed_times", 1.0))
			pr["speed_times"] = 1.0
			pr.erase("speed_back")
		if how.has("spiral") or how.has("petal"):
			var tt := (now - float(pr["born"])) * TICKS
			next = _spiral_at(pr, tt) if how.has("spiral") else _petal_at(pr, tt)
		elif how.has("curve"):
			var bent := HydraMonsters.curve_at(float(how["speed"]), float(how["curve"]), (now - float(pr["born"])) * TICKS)
			var ahead: Vector3 = pr["way"]
			next = (pr["start"] as Vector3) + ahead * bent.x + Vector3(-ahead.y, ahead.x, 0.0) * bent.y
		elif how.has("wave"):  # A9: forward by speed, a sine to the side
			var w: Array = how["wave"]
			var t := (now - float(pr["born"])) * TICKS
			var d := float(how["speed"]) * t
			var phase := t * float(w[0]) * TAU / TICKS + (PI if bool(w[4]) else 0.0)
			var full := float(w[2]) if absf(float(w[2])) > 0.0001 else 1.0
			var side := sin(phase) * float(w[1]) * clampf((d - float(w[3])) / full, 0.0, 1.0)
			var way: Vector3 = pr["way"]
			next = (pr["start"] as Vector3) + way * d + Vector3(-way.y, way.x, 0.0) * side
		else:
			var vel: Vector3 = pr["vel"]
			if how.has("gravity"):
				vel.z += float(how["gravity"]) * TICKS * TICKS * dt
				pr["vel"] = vel
			next = was + vel * dt
		# walls (not for a lob: the ground ends it)
		if not how.has("gravity") and main.get("walk_map") != null:
			var whole := _flat(was, next)
			var far := float(main.walk_map.call("missile_reach", was, next)) if whole > 0.0 else 0.0
			if far < whole - 0.01:
				if bool(how.get("wall_bounce", false)):
					pr["vel"] = -(pr["vel"] as Vector3)  # ours: sent back the way it came (no wall normal read)
					if pr.has("way"):
						pr["way"] = -(pr["way"] as Vector3)
					_call(pr["inst"], "OnProjectileWallBounce", [id])
					continue
				next = was + (next - was) * (far / whole)
				_move(id, pr, next)
				if int(how.get("hits", 2)) != HIT_NO_ACTORS:
					_meet(id, pr, was, next)  # the actors before the wall first
				if projectiles.has(id) and not bool(pr["gone"]):
					if bool(pr.get("stops", false)):  # PowerProjectileSetStopOnImpact
						pr["stopped"] = true
					else:
						_land(id, true)
				continue
		if how.has("gravity") and next.z <= float(pr["ground"]) and (pr["vel"] as Vector3).z < 0.0:
			next.z = float(pr["ground"])
			if bool(pr.get("stops", false)):  # PowerProjectileSetStopOnImpact
				pr["stopped"] = true
				_move(id, pr, next)
				continue
			var bounce := float(how.get("bounce", 0.0))
			if bounce > 0.0 and (pr["vel"] as Vector3).length() > 1.0:
				var v: Vector3 = pr["vel"]
				pr["vel"] = Vector3(v.x, v.y, -v.z) * bounce
				_move(id, pr, next)
				continue
			_move(id, pr, next)
			if bool(pr.get("grounded", false)):
				pr["vel"] = Vector3.ZERO  # a kept lob resting where it fell: one ground impact
				continue
			pr["grounded"] = true
			if not _impact(id, NO_ACTOR):
				continue
			pr["vel"] = Vector3.ZERO
		_move(id, pr, next)
		if int(how.get("hits", 2)) != HIT_NO_ACTORS:
			_meet(id, pr, was, next)
		if projectiles.has(id) and not bool(pr["gone"]) and now >= float(pr["until"]):
			_land(id, false)


func _move(id: float, pr: Dictionary, at: Vector3) -> void:
	var was: Vector3 = pr["at"]
	pr["at"] = at
	if proxies.has(id):
		proxies[id]["at"] = at
		if _flat(was, at) > 0.0001:
			proxies[id]["facing"] = atan2(at.y - was.y, at.x - was.x)
	var node: Node3D = pr["node"]
	if node != null and is_instance_valid(node):
		node.position = at + Vector3(0, 0, 0.0 if (pr["how"] as Dictionary).has("gravity") else PROJECTILE_LIFT)
		node.rotation.z = float(proxies.get(id, {}).get("facing", node.rotation.z))


## The actors met between `a` and `b` (the power's targets, not met before), nearest first, at most
## PROJECTILE_A_TICK.
func _meet(id: float, pr: Dictionary, a: Vector3, b: Vector3) -> void:
	var inst: Dictionary = pr["inst"]
	var seg := Vector2(b.x - a.x, b.y - a.y)
	var len2 := seg.length_squared()
	var no_monsters := bool(pr["how"].get("no_monsters", false)) or int(pr["how"].get("hits", 2)) == HIT_NO_MONSTERS
	var met: Array = []
	for t: float in _gather(inst, func(p: Node3D, size: float) -> bool:
		if no_monsters and _is_foe(p):
			return false
		var d := Vector2(p.position.x - a.x, p.position.y - a.y)
		if d.dot(seg) < 0.0 and d.length() < size and _is_foe(p):
			return false  # shot away from a big one it stands at
		var u := clampf(d.dot(seg) / len2, 0.0, 1.0) if len2 > 0.0 else 0.0
		return (d - seg * u).length() <= size + PROJECTILE_RADIUS \
				and (p == main.walker or float(main.call("own_tag", p, main.TAG_MISSILES_IGNORED)) == 0.0), a, seg.length() + PROJECTILE_RADIUS):
		if not (pr["hit"] as Array).has(t) and t != float(inst.get("skip", inst.get("owner", HERO))) \
				and (not pr.has("only") or t == float(pr["only"])):
			met.append(t)
	var gap := func(t: float) -> float:  # to its edge
		var p := _piece(t)
		return _flat(_pos(t), a) - (float(main.call("_size", p)) if p != null and p != main.walker else 1.0)
	met.sort_custom(func(x: float, y: float) -> bool: return gap.call(x) < gap.call(y))
	for t: float in met.slice(0, PROJECTILE_A_TICK):
		if not projectiles.has(id) or bool(pr["gone"]):
			return
		(pr["hit"] as Array).append(t)
		if t == HERO and not _hero_side(inst):  # a buff may turn it back (OnReflectEffect, by its chance)
			for r: Dictionary in _listening(HERO, "OnReflectEffect"):
				if randf() < float((r["events"]["OnReflectEffect"] as Array)[1]):
					_buff_event(r, "OnReflectEffect", [HERO, id])
				if not projectiles.has(id) or _hero_side(pr["inst"]):
					break  # turned back: another would turn it round again
			if not projectiles.has(id) or bool(pr["gone"]) or _hero_side(pr["inst"]):
				return
		if not _impact(id, t):
			return


## Impact of projectile `id` on `hit` (-1: a wall, the ground, its end): its script told (OnProjectileImpact),
## then pierce or its end. False when it is gone.
func _impact(id: float, hit: float) -> bool:
	var pr: Dictionary = projectiles[id]
	var inst: Dictionary = pr["inst"]
	var hits_before := int(inst.get("hits", 0))
	if hit == NO_ACTOR or int(pr["told"]) < PROJECTILE_HITS:
		if hit != NO_ACTOR:
			pr["told"] = int(pr["told"]) + 1
		_call(inst, "OnProjectileImpact", [id, hit])
	_gain(inst, hits_before)
	if not projectiles.has(id) or bool(pr["gone"]):
		return false
	if hit != NO_ACTOR:
		var chance := _pierce_chance(inst, pr)
		if chance > 0.0 and randf() <= chance:
			return true
	if bool(pr["how"].get("keep", false)):
		return true
	_drop(id)
	return false


## The first of the power's own Pierce Chance (Script Formula 331040 tag) and the projectile's.
const TAG_PIERCE_CHANCE := 0x50D20       # Pierce Chance (331040)
func _pierce_chance(inst: Dictionary, pr: Dictionary) -> float:
	var g := _g()
	var own := 0.0
	if g != null:
		var values: Dictionary = SkillsLib.context(String(inst.get("runes_of", inst["power"])), 1)
		own = float((g.call("power_evaluate", String(inst["power"]), TAG_PIERCE_CHANCE, values, "maximum", 0)
				as Dictionary).get("value", 0.0))
	return own if own > 0.0 else float(pr["pierce"])


## A hero's projectile reaching something: the resource its blows gain, once a use (as main.gd
## _script_lands gives it at a contact).
func _gain(inst: Dictionary, hits_before: int) -> void:
	if int(inst.get("hits", 0)) <= hits_before or inst.has("gained") or float(inst.get("owner", HERO)) != HERO:
		return
	inst["gained"] = true
	var g := _g()
	if g != null:
		main.call("gain_resource", SkillsLib.gain(g, String(inst["power"])))


## Its end: an impact with nothing where it is when `wall` or its time is up, then gone.
func _land(id: float, _wall: bool) -> void:
	if projectiles.has(id) and not bool(projectiles[id]["gone"]):
		if _impact(id, NO_ACTOR):
			_drop(id)


func _drop(id: float) -> void:
	var pr: Dictionary = projectiles.get(id, {})
	if pr.is_empty():
		return
	pr["gone"] = true
	projectiles.erase(id)
	proxies.erase(id)
	var node: Node3D = pr["node"]
	if node != null and is_instance_valid(node):
		ParticleSystemLib.let_go(node)  # its trail stays and fades where it was


func _hydra_projectiles() -> void:
	_h("PowerCreateProjectile", func(a: Array) -> Array:  # (from, to, actor, speed, distance[, hug, -, wall bounce, -, no monsters])
		return [_launch(_arg(a, 0), _arg(a, 1), _arg(a, 2), {"speed": _num(a, 3), "distance": _num(a, 4),
				"hug": _truth(a, 5), "wall_bounce": _truth(a, 7), "no_monsters": _truth(a, 9)})])
	_h("PowerCreateLobbedProjectile", func(a: Array) -> Array:  # (from, to, actor, gravity, height, hits)
		return [_launch(_arg(a, 0), _arg(a, 1), _arg(a, 2), {"gravity": _num(a, 3, -0.1), "high": _num(a, 4),
				"hits": int(_num(a, 5, 2.0))})])
	_h("PowerCreateLobbedProjectileWithBounce", func(a: Array) -> Array:
		# (from, to, actor, gravity, height, bounciness, life s, hits, not destroyed on impact)
		return [_launch(_arg(a, 0), _arg(a, 1), _arg(a, 2), {"gravity": _num(a, 3, -0.1), "high": _num(a, 4),
				"bounce": _num(a, 5), "life": _num(a, 6), "hits": int(_num(a, 7, 2.0)), "keep": _truth(a, 8)})])
	_h("PowerCreateSinWaveProjectile", func(a: Array) -> Array:
		# (from, to, actor, speed, life s, oscillations a second, width, full width distance[, start distance, -, hug, -, no monsters])
		return [_launch(_arg(a, 0), _arg(a, 1), _arg(a, 2), {"speed": _num(a, 3), "life": _num(a, 4),
				"wave": [_num(a, 5), _num(a, 6), _num(a, 7), _num(a, 8), randf() < 0.5], "no_monsters": _truth(a, 12)})])
	_h("PowerCreateDeterministicProjectile", func(a: Array) -> Array:
		# (from, to, actor, speed, life s, path[, -, hug, wall bounce]); ours: every path flies straight
		var how := {"speed": _num(a, 3), "life": _num(a, 4), "wall_bounce": _truth(a, 8)}
		return [_launch(_arg(a, 0), _arg(a, 1), _arg(a, 2), how)])
	_h("PowerProjectileGetImpactTarget", func(a: Array) -> Array:  # (projectile, hit)
		return [_arg(a, 1) if _valid(_arg(a, 1)) and _num(a, 1, NO_ACTOR) != NO_ACTOR else _arg(a, 0)])
	_h("PowerProjectileSetPierceChance", func(a: Array) -> Array:
		var pr: Dictionary = projectiles.get(_num(a, 0, NO_ACTOR), {})
		if not pr.is_empty():
			pr["pierce"] = clampf(_num(a, 1), 0.0, 1.0)
		return [])
	_h("PowerProjectileAddActorToHitList", func(a: Array) -> Array:
		var pr: Dictionary = projectiles.get(_num(a, 0, NO_ACTOR), {})
		if not pr.is_empty() and not (pr["hit"] as Array).has(_num(a, 1, NO_ACTOR)):
			(pr["hit"] as Array).append(_num(a, 1, NO_ACTOR))
			pr["told"] = int(pr["told"]) + 1  # counted in its limit
		return [])
	_h("PowerProjectileSeekActor", func(a: Array) -> Array:  # (projectile, actor, most degrees[, yaw only])
		var pr: Dictionary = projectiles.get(_num(a, 0, NO_ACTOR), {})
		if pr.is_empty() or not _valid(_arg(a, 1)) or (pr["how"] as Dictionary).has("wave"):
			return []
		var vel: Vector3 = pr["vel"]
		var to := _pos(_arg(a, 1))
		var at: Vector3 = pr["at"]
		var want := atan2(to.y - at.y, to.x - at.x)
		var has := atan2(vel.y, vel.x)
		var turn := clampf(wrapf(want - has, -PI, PI), -deg_to_rad(_num(a, 2)), deg_to_rad(_num(a, 2)))
		var flat := Vector2(vel.x, vel.y).rotated(turn)
		pr["vel"] = Vector3(flat.x, flat.y, vel.z)
		pr["way"] = Vector3(flat.x, flat.y, 0.0).normalized()
		return [])
	_h("PowerPlayProjectileExplosion", func(a: Array) -> Array:  # (projectile, hit, explosion, on the ground)
		var at := _pos(_arg(a, 0))
		var file := _actor_file(_arg(a, 2))
		if is_nan(at.x) or file.is_empty():
			return []
		var hit := _num(a, 1, NO_ACTOR)
		if hit != NO_ACTOR and _alive(hit):
			var h := _pos(hit)
			at = Vector3((at.x + h.x) / 2.0, (at.y + h.y) / 2.0, at.z)
		else:
			var ground := _actor_file(_arg(a, 3))
			if not ground.is_empty():
				file = ground
		_explode(file, at, 0.0)
		return [])
	_h("PowerGetProjectileTargets", func(_a: Array) -> Array:  # (area): the foes' projectiles inside (none here)
		return [_list([])])
	_h("PowerCursorSetToLobbedProjectileCastTarget", func(a: Array) -> Array:
		var c := _cursor(_arg(a, 0))
		var to := _cast_point()
		if not c.is_empty() and not is_nan(to.x):
			c["at"] = to
		return [])


## The worn weapon in body slot `slot` (main.gd equipped: 3 the main hand, 4 the off hand) as an actor
## number, -1 when none.
func _worn(player: float, slot: int) -> float:
	if player != HERO:
		return NO_ACTOR
	var row: Variant = main.equipped.get(slot)
	if row == null:
		return NO_ACTOR
	for id: float in items:
		if is_same(items[id], row):
			return id
	var id := next_actor
	next_actor += 1.0
	items[id] = row
	return id


## Whether an item row carries item type label `label` (ITL_*: a bit of its type's labels or its
## types' above it, loot.gd type_masks, or its own).
func _item_label(row: Dictionary, label: int) -> bool:
	var loot: Variant = main.get("loot")
	if loot == null or label < 0 or label >= 160:
		return false
	var word := label / 32
	var mask: Variant = (loot.get("type_masks") as Dictionary).get(int(row.get("type", -1)))
	var own := int(row["labels"][word]) & 0xFFFFFFFF if row.has("labels") else 0
	var types := int((mask as PackedInt64Array)[word]) if mask != null else 0
	return (types | own) & (1 << (label % 32)) != 0


## Where a beam's tip goes: the cast's target point (the hero's: the pointer now), at most `most` from
## the owner (E14, E15).
func _beam_point(most: float) -> Vector3:
	if float(current.get("owner", NO_ACTOR)) == HERO:
		var under: Vector3 = main.call("_ground_under", main.get_viewport().get_mouse_position())
		if not is_nan(under.x):
			current["point"] = under
			current["target"] = NO_ACTOR
	var from := _owner_pos()
	var to := _cast_point()
	if is_nan(from.x) or is_nan(to.x):
		return Vector3(NAN, 0, 0)
	var d := Vector2(to.x - from.x, to.y - from.y)
	if most > 0.0 and d.length() > most:
		d = d.normalized() * most
	return Vector3(from.x + d.x, from.y + d.y, to.z)


func _end_beam(id: float) -> void:
	var b: Dictionary = beams.get(id, {})
	beams.erase(id)
	proxies.erase(id)
	if b.is_empty():
		return
	var fx: Node = main.get("effect_groups")
	if fx != null and int(b["look"]) != 0:
		fx.call("remove", int(b["look"]))
	if is_instance_valid(b["node"]):
		(b["node"] as Node).queue_free()


func _hydra_items_beams() -> void:
	_h("PowerGetMainHandWeapon", func(a: Array) -> Array: return [_worn(_num(a, 0, HERO), 3)])
	_h("PowerGetOffHandWeapon", func(a: Array) -> Array: return [_worn(_num(a, 0, HERO), 4)])
	_h("PowerItemHasLabel", func(a: Array) -> Array:  # (item, ITL label)
		var row: Variant = items.get(_num(a, 0, NO_ACTOR))
		return [row != null and _item_label(row, int(_num(a, 1, -1.0)))])
	# (effect group, tip actor, most length[, roll to the click, passability]): its tip's actor number
	_h("PowerCreateBeam", func(a: Array) -> Array:
		var owner := _piece(current.get("owner", NO_ACTOR)) if not current.is_empty() else null
		var at := _beam_point(_num(a, 2))
		if owner == null or is_nan(at.x):
			if not current.is_empty():
				interrupt(current)
			return [NO_ACTOR]
		var id := next_actor
		next_actor += 1.0
		var tip := Node3D.new()
		owner.get_parent().add_child(tip)
		tip.position = at
		proxies[id] = {"at": at, "facing": _facing(current["owner"]), "until": INF}
		var fx: Node = main.get("effect_groups")
		var look := int(fx.call("play_held", Lua.to_text(_arg(a, 0)), owner, owner.position, tip)) if fx != null else 0
		beams[id] = {"inst": current, "node": tip, "look": look, "contact": _now()}
		return [id])
	_h("PowerBeamUpdate", func(a: Array) -> Array:  # (tip, most length, ...): the tip to the cast's target
		var id := _num(a, 0, NO_ACTOR)
		var b: Dictionary = beams.get(id, {})
		var owner := _piece(current.get("owner", NO_ACTOR)) if not current.is_empty() else null
		var at := _beam_point(_num(a, 1))
		if b.is_empty() or owner == null or is_nan(at.x) or not is_instance_valid(b["node"]):
			_end_beam(id)
			if not current.is_empty():
				interrupt(current)
			return []
		(b["node"] as Node3D).position = at
		proxies[id]["at"] = at
		return [])


## A look (an effect group) played on `piece` for a while.
func _play_on(piece: Node3D, group: String, seconds := 2.0) -> void:
	var fx: Node = main.get("effect_groups")
	if fx == null or piece == null or group.is_empty():
		return
	var h := int(fx.call("play_held", group, piece, piece.position, null))
	if h != 0:
		main.get_tree().create_timer(seconds).timeout.connect(func() -> void: fx.call("remove", h))


## A necromancer's corpse at `at` (part 2, 6.1): an invisible marker the corpse powers target, one
## charge; past the cap the oldest go.
func _spawn_corpse(at: Vector3) -> float:
	if main.walker == null or is_nan(at.x):
		return NO_ACTOR
	if main.walk_map != null and not main.walk_map.is_empty():
		at = main.walk_map.centre_of(main.walk_map.nearest_walkable(at, 5))
	var c: Node3D = main.call("effect_at", CORPSE_ACTOR, at, randf() * TAU)  # its look (the game's corpse actor)
	if c == null:
		c = Node3D.new()
		main.walker.get_parent().add_child(c)
		c.position = at
	c.set_meta("necro_corpse", true)
	c.set_meta("charges", 1)
	necro_corpses.append(c)
	while necro_corpses.size() > NECRO_CORPSE_CAP:
		var old: Variant = necro_corpses.pop_front()
		if is_instance_valid(old):
			old.queue_free()
	return _id(c)


func _corpse_gone(c: Node3D) -> void:
	necro_corpses.erase(c)
	if is_instance_valid(c):
		c.queue_free()


## A point on a spiral projectile's path `t` ticks after its start (part 2, 4.1).
func _spiral_at(pr: Dictionary, t: float) -> Vector3:
	var sp: Array = pr["how"]["spiral"]  # [w, a, max radius, start radius, growth, around owner, dz]
	var start: Vector3 = pr["start"]
	var aim: Vector3 = sp[7]
	var orbit := bool(pr["how"].get("orbit_only", false))  # an immediate spiral: no way out, from where it starts
	var out_ticks := 0.0 if orbit else minf(_flat(start, aim) / SPIRAL_OUT, 1.0) * 30.0
	var base := atan2(start.y - aim.y, start.x - aim.x) if orbit else atan2(aim.y - start.y, aim.x - start.x)
	if t < out_ticks:
		return start.lerp(aim, sin(t / out_ticks * PI / 2.0))
	var centre := aim
	if bool(sp[5]):
		var o := _owner_pos_of(pr["inst"])
		if not is_nan(o.x):
			centre = o + Vector3(0, 0, float(sp[6]))
	var s := t - out_ticks
	var r := float(sp[3]) + float(sp[4]) * s
	r = minf(r, float(sp[2])) if float(sp[4]) >= 0.0 else maxf(r, float(sp[2]))
	var turn := base + (0.5 * float(sp[1]) * s * s + float(sp[0]) * s) * TAU
	return Vector3(centre.x + cos(turn) * r, centre.y + sin(turn) * r, centre.z if bool(sp[5]) else start.z)


## A point on a petal (cardioid) projectile's loop `t` ticks after its start (part 2, 4.2).
func _petal_at(pr: Dictionary, t: float) -> Vector3:
	var pe: Array = pr["how"]["petal"]  # [radians a tick, size, side scale]
	var phi := float(pe[0]) * t
	var c := -cos(phi)
	var x := float(pe[1]) * (2.0 + (1.0 - c) * c)
	var y := -float(pe[1]) * float(pe[2]) * (1.0 - c) * sin(phi)
	var way: Vector3 = pr["way"]
	var start: Vector3 = pr["start"]
	return start + way * x + Vector3(-way.y, way.x, 0.0) * y


func _owner_pos_of(inst: Dictionary) -> Vector3:
	return _pos(inst.get("owner", HERO))


## The monster file of an actor ("" none).
func _monster_of_actor(actor: String) -> String:
	var g := _g()
	if g == null or actor.is_empty() or not bool(g.call("has", actor)):
		return ""
	var mon := String((g.call("actor_info", actor) as Dictionary).get("monster", ""))
	return mon if not mon.is_empty() and bool(g.call("has", mon)) else ""


## What Revive raises from the corpse of a monster actor (part 3, 2.2): its monster's Revived Monster tag
## (0x20900) as a bare actor name, "" for none; the fallen's own actor when its map could not be read (ours).
var revived_cache := {}
func _revived_of(actor: String) -> String:
	if not revived_cache.has(actor):
		var mon := _monster_of_actor(actor)
		var m: Dictionary = _g().call("monster_info", mon) if not mon.is_empty() else {}
		revived_cache[actor] = "" if mon.is_empty() else (String(m["revived"]).get_file().get_basename()
				if m.has("revived") else actor.get_file().get_basename())
	return String(revived_cache[actor])


## A revived pet's damage from its monster's modifiers (part 3, 2.4, 3): the damage pair with the largest
## base (strictly above 0) gives its type (siege: holy; none: physical) and its multiplicative bonus, base
## plus a roll over the range, on the owner's weapon (ours: the pet's scalar; its life bonus is not kept, the
## pets take no damage here).
func _revived_strength(piece: Node3D, file: String) -> void:
	var mon := _monster_of_actor(file)
	var mods: PackedFloat32Array = (_g().call("monster_info", mon) as Dictionary).get("modifiers",
			PackedFloat32Array()) if not mon.is_empty() else PackedFloat32Array()
	var best: Array = []
	var top := 0.0
	for pair: Array in MOD_DAMAGE_PAIRS:
		if mods.size() > int(pair[1]) and mods[int(pair[0])] > top:
			top = mods[int(pair[0])]
			best = pair
	for e: Dictionary in main.hero_pets:
		if e["piece"] == piece:
			e["damage"] = String(best[2]) if not best.is_empty() else "physical"
			e["scalar"] = 1.0 + (top + randf() * maxf(mods[int(best[1])], 0.0) if not best.is_empty() else 0.0)


func _hydra_last() -> void:
	# --- necromancer revive (part 3, 2) ---
	_h("ActorFindMonsterSNOsInSameLevelArea", func(a: Array) -> Array:  # ours: the revived of the kinds of foes about
		var out: Array = []
		if _valid(_arg(a, 0)):
			var seen := {}
			for p: Node3D in main.world_actors:
				if is_instance_valid(p) and _is_foe(p) and String(main.call("_rank", p)).is_empty():
					var actor := String(p.get_meta("actor", ""))
					if seen.has(actor):
						continue
					seen[actor] = true
					var n := _revived_of(actor)
					if not n.is_empty():
						out.append(n)
		return [_list(out)])
	_h("PowerGetReviveMonsterFromNecroCorpse", func(a: Array) -> Array:  # the fallen monster's revived
		var k := _piece(_arg(a, 0))
		return [_revived_of(String(k.get_meta("source_actor", ""))) if k != null else ""])
	_h("PowerReviveGetBestMonster", func(a: Array) -> Array:  # the revived with the largest Hitpoints modifier
		var c := _cursor(_arg(a, 0))
		var g := _g()
		var best := ""
		var top := 0.0
		for k: Variant in necro_corpses:  # oldest first: a tie keeps the older
			if g == null or not is_instance_valid(k) or c.is_empty() \
					or (k.position - (c["at"] as Vector3)).length() >= CORPSE_SEARCH:
				continue
			var n := _revived_of(String(k.get_meta("source_actor", "")))
			var mon := _monster_of_actor("Actor\\%s.acr" % n) if not n.is_empty() else ""
			var mods: PackedFloat32Array = (g.call("monster_info", mon) as Dictionary).get("modifiers",
					PackedFloat32Array()) if not mon.is_empty() else PackedFloat32Array()
			var life := mods[MOD_HITPOINTS] if mods.size() > MOD_HITPOINTS else 0.0
			if life > top:
				top = life
				best = n
		return [best])
	# (actor, cursor, seconds, exact place, pet type, most): the revived as the hero's pet
	_h("PowerPlayerReviveActorOnCursor", func(a: Array) -> Array:
		var c := _cursor(_arg(a, 1))
		var file := _actor_file(_arg(a, 0))
		if c.is_empty() or file.is_empty() or current.is_empty() or _piece(current.get("owner", NO_ACTOR)) != main.walker:
			return [NO_ACTOR]
		var at: Vector3 = c["at"]
		if not _flag(a, 3) and main.walk_map != null and not main.walk_map.is_empty():
			at = main.walk_map.centre_of(main.walk_map.nearest_walkable(at, 10))
		var piece: Node3D = main.call("spawn_hero_pet", main.walker, file, String(current["power"]),
				int(_num(a, 4, float(SUMMON_KIND))), int(_num(a, 5, -1.0)), _num(a, 2))
		if piece == null:
			return [NO_ACTOR]
		piece.position = at
		_revived_strength(piece, file)
		return [_id(piece)])
	_h("PowerSetTargetsCorpses", func(_a: Array) -> Array: return [])  # ours: the dead leave the world at once
	for name: String in ["PowerGetNumberOfCursedEnemies", "PowerGetNumberOfCursedEnemiesLeech",
			"PowerGetNumberOfCursedEnemiesDecrepify"]:
		var word := name.trim_prefix("PowerGetNumberOfCursedEnemies")
		_h(name, func(a: Array) -> Array:  # ours: foes holding a buff of a Curse power (of that curse)
			if _num(a, 0, NO_ACTOR) != HERO and _num(a, 0, NO_ACTOR) != -1.0:
				return [0.0]
			var seen := {}
			for key: String in live:
				for r: Dictionary in live[key]:
					var power := String(r["inst"]["power"])
					var held := _piece(r["holder"])
					if held != null and _is_foe(held) and (power.contains("Curse") or power.contains("Decrepify")
							or power.contains("Leech") or power.contains("Frailty")) and (word.is_empty() or power.contains(word)):
						seen[float(r["holder"])] = true
			return [float(seen.size())])
	# --- payloads ---
	_h("PowerPayloadSetDeliveryMechanismMelee", func(a: Array) -> Array:
		var p := _payload(_arg(a, 0))
		if not p.is_empty():
			p["mode"] = PDM_MELEE
		return [])
	_h("PowerPayloadSetDeliveryMechanismThorns", func(a: Array) -> Array:
		var p := _payload(_arg(a, 0))
		if not p.is_empty():
			p["mode"] = PDM_THORNS
		return [])
	_h("PowerPayloadSetPetDamageScalar", func(a: Array) -> Array:
		var p := _payload(_arg(a, 0))
		if not p.is_empty():
			p["pet_scalar"] = maxf(_num(a, 1, 1.0), 0.0)
		return [])
	# (payload, damage type, seconds, damage, spread, ...): its whole over the seconds
	_h("PowerPayloadAddPeriodicDamage", func(a: Array) -> Array:
		var p := _payload(_arg(a, 0))
		if not p.is_empty() and _num(a, 2) > 0.0:
			if not p.has("periodic"):
				p["periodic"] = []
			(p["periodic"] as Array).append([_kind(_arg(a, 1)), _num(a, 2), _num(a, 3) + randf() * maxf(_num(a, 4), 0.0)])
		return [])
	# --- projectiles ---
	# (from, centre, actor, turns a second, turn growth, seconds, max radius, radius growth[, ..., around owner])
	_h("PowerCreateImmediateSpiralProjectile", func(a: Array) -> Array:
		var c := _cursor(_arg(a, 0))
		var o := _cursor(_arg(a, 1))
		if _num(a, 3) == 0.0 or c.is_empty() or o.is_empty():
			return [NO_ACTOR]
		var r0 := _flat(c["at"], o["at"])
		var grow := absf(_num(a, 7)) * (1.0 if r0 < _num(a, 6) else -1.0)
		var dz := 0.0
		var id := _launch(_arg(a, 0), _arg(a, 1), _arg(a, 2), {"speed": 1.0, "life": _num(a, 5), "keep": true,
				"spiral": [_num(a, 3) * TAU / TICKS, _num(a, 4) * TAU / TICKS, _num(a, 6), r0, grow, _flag(a, 10), dz, o["at"]],
				"orbit_only": true})
		return [id])
	_h("PowerProjectileActorIsOnHitList", func(a: Array) -> Array:
		var pr: Dictionary = projectiles.get(_num(a, 0, NO_ACTOR), {})
		return [not pr.is_empty() and (pr["hit"] as Array).has(_num(a, 1, NO_ACTOR))])
	_h("PowerProjectilePlayAnim", func(_a: Array) -> Array: return [])  # ours: a projectile's look plays its own
	_h("PowerProjectileKill", func(a: Array) -> Array:  # an impact with no target, as on a wall
		var id := _num(a, 0, NO_ACTOR)
		if projectiles.has(id) and not bool(projectiles[id]["gone"]):
			if _impact(id, NO_ACTOR) and projectiles.has(id):
				_drop(id)  # a kept one goes too
		return [])
	_h("PowerProjectileSeekCursor", func(a: Array) -> Array:  # (projectile, cursor[, most degrees, yaw only])
		var id := _num(a, 0, NO_ACTOR)
		var pr: Dictionary = projectiles.get(id, {})
		var c := _cursor(_arg(a, 1))
		if pr.is_empty() or c.is_empty() or bool(pr.get("reflected", false)):
			return []
		var to := Vector2((c["at"] as Vector3).x - (pr["at"] as Vector3).x, (c["at"] as Vector3).y - (pr["at"] as Vector3).y)
		if to.length() < 0.0001:
			return []
		var v: Vector3 = pr["vel"]
		var flat := Vector2(v.x, v.y)
		var turn := clampf(flat.angle_to(to), -deg_to_rad(_num(a, 2, 360.0)), deg_to_rad(_num(a, 2, 360.0)))
		flat = flat.rotated(turn)
		var vz := v.z
		if (_arg(a, 3) != null and not _flag(a, 3)) and not (pr["how"] as Dictionary).has("gravity"):
			var dz := (c["at"] as Vector3).z - (pr["at"] as Vector3).z  # 3D: its rise toward the point too
			vz = clampf(dz / maxf(to.length(), 0.01), -1.0, 1.0) * flat.length()
		pr["vel"] = Vector3(flat.x, flat.y, vz)
		if pr.has("way"):
			pr["way"] = Vector3(flat.normalized().x, flat.normalized().y, 0.0)
		return [])
	# --- cursors ---
	_h("PowerCursorReset", func(a: Array) -> Array:  # to where the owner stood and faced at the start
		var c := _cursor(_arg(a, 0))
		if not c.is_empty():
			c["at"] = current.get("from", _owner_pos())
			c["facing"] = float(current.get("from_facing", _facing(current.get("owner", HERO))))
		return [])
	_h("PowerActorDotProductBetweenCursors", func(a: Array) -> Array:
		var at := _pos(_arg(a, 0))
		var c1 := _cursor(_arg(a, 1))
		var c2 := _cursor(_arg(a, 2))
		if is_nan(at.x) or c1.is_empty() or c2.is_empty():
			return [INF_DISTANCE]
		return [((c1["at"] as Vector3) - at).normalized().dot(((c2["at"] as Vector3) - at).normalized())])
	_h("PowerActorCrossProductBetweenCursors", func(a: Array) -> Array:  # its up part (z up)
		var at := _pos(_arg(a, 0))
		var c1 := _cursor(_arg(a, 1))
		var c2 := _cursor(_arg(a, 2))
		if is_nan(at.x) or c1.is_empty() or c2.is_empty():
			return [INF_DISTANCE]
		return [((c1["at"] as Vector3) - at).normalized().cross(((c2["at"] as Vector3) - at).normalized()).z])
	_h("PowerCursorCheckForNavMeshIntersectionBetweenCursors", func(a: Array) -> Array:  # (cursor, target, hit)
		var c := _cursor(_arg(a, 0))
		var t := _cursor(_arg(a, 1))
		var h := _cursor(_arg(a, 2))
		if c.is_empty() or t.is_empty():
			return [false]
		c["facing"] = t["facing"]
		if main.walk_map == null or main.walk_map.is_empty():
			return [false]
		var from: Vector3 = c["at"]
		var to: Vector3 = t["at"]
		var whole := _flat(from, to)
		var far := float(main.walk_map.call("missile_reach", from, to)) if whole > 0.0 else 0.0
		if far >= whole - 0.01:
			return [false]
		if not h.is_empty():
			h["at"] = from + (to - from) * (far / whole)
		return [true])
	_h("PowerCursorGetAverageCursorPosition", func(a: Array) -> Array:  # (result, k1, k2[, k3, k4, k5])
		var out := _cursor(_arg(a, 0))
		if out.is_empty() or _cursor(_arg(a, 1)).is_empty():
			return []
		var sum := Vector3.ZERO
		var n := 0
		for i in range(1, 6):
			var k := _cursor(_arg(a, i)) if _arg(a, i) != null else {}
			if not k.is_empty():
				sum += k["at"]
				n += 1
		out["at"] = sum / float(n)
		return [])
	_h("PowerOffsetTranslatePowerTargetPosition", func(a: Array) -> Array:  # (offset): ends that short of the target
		var from := _owner_pos()
		var to := _cast_point()
		if is_nan(from.x) or is_nan(to.x):
			return []
		var d := from.distance_to(to)
		var least := SkillsLib.value(_g(), String(current["power"]), 0x510B8, 1, []) if _g() != null else 0.0
		var off := _num(a, 0)
		if d - off <= least:
			off = d - off  # as the game has it (part 3, 5.6)
		var mid := to - (to - from).normalized() * off
		if main.walk_map != null and not main.walk_map.is_empty():
			mid = main.walk_map.centre_of(main.walk_map.nearest_walkable(mid, 10))
		current["point"] = mid
		current["target"] = NO_ACTOR
		return [])
	_h("PowerActorAngleToActor", func(a: Array) -> Array:  # 0..360 counter-clockwise from its facing
		var p := _piece(_arg(a, 0))
		var to := _pos(_arg(a, 1))
		if p == null or is_nan(to.x):
			return [0.0]
		var d := Vector2(to.x - p.position.x, to.y - p.position.y)
		return [fposmod(rad_to_deg(d.angle() - p.rotation.z), 360.0)])
	# --- areas ---
	_h("PowerCreateTargetAreaCylinder", func(a: Array) -> Array: return [_round_area(_source_pos(), _num(a, 0))])
	_h("PowerCreateTargetAreaCylinderAroundCursor", func(a: Array) -> Array:
		var c := _cursor(_arg(a, 0))
		return [_round_area(c["at"] if not c.is_empty() else _source_pos(), _num(a, 1))])
	_h("PowerGetSeparatedTargets", func(a: Array) -> Array:  # only those with no other within the spacing
		var ids := _area_ids(_arg(a, 0))
		var gap := _num(a, 1)
		var out: Array = []
		for x: float in ids:
			var alone := true
			for y: float in ids:
				if y != x and _pos(x).distance_to(_pos(y)) <= gap:
					alone = false
					break
			if alone:
				out.append(x)
		return [_list(out.slice(0, 64))])
	_h("PowerFindNearestTrackedActorToActor", func(a: Array) -> Array:
		var at := _pos(_arg(a, 0))
		if is_nan(at.x) or current.is_empty():
			return [NO_ACTOR]
		var best := NO_ACTOR
		var near := INF
		for t: Variant in current["tracked"]:
			if _valid(t) and _pos(t).distance_to(at) < near:
				near = _pos(t).distance_to(at)
				best = float(t)
		return [best])
	_h("PowerBuffIsOnActorByBuffData", func(a: Array) -> Array:  # (n, data, actor[, removed too])
		var list := _records(String(current.get("power", "")), _index(_arg(a, 0)), _num(a, 2, NO_ACTOR))
		if _flag(a, 3) and not leaving.is_empty() and float(leaving["holder"]) == _num(a, 2, NO_ACTOR) \
				and String(leaving["inst"]["power"]) == String(current.get("power", "")):
			list.append(leaving)
		for r: Dictionary in list:
			if float(r.get("data", 0.0)) == _num(a, 1):
				return [true]
		return [false])
	# --- cooldowns, charges ---
	_h("PowerTriggerCooldown", func(a: Array) -> Array:  # (actor, power[, seconds])
		var power := _power_ref(_arg(a, 1))
		if _num(a, 0, NO_ACTOR) != HERO or power.is_empty():
			return []
		var secs := _num(a, 2)
		if secs <= 0.000001:
			secs = float(main.call("_skill_cooldown_time", _g(), power, main.call("power_totals"), []))
		if secs > 0.0:
			main.skill_cooldown[power] = secs
			main.skill_ready[power] = maxf(float(main.skill_ready.get(power, 0.0)), _now() + secs)
		return [])
	_h("PowerReduceCooldownByPercentage", func(a: Array) -> Array:  # (actor, power, share of its whole)
		var power := _power_ref(_arg(a, 1))
		var share := _num(a, 2)
		if _num(a, 0, NO_ACTOR) != HERO or share <= 0.000001 or share > 1.000001:
			return []
		if (main.skill_ready as Dictionary).has(power):  # by a share of its whole length; one ending before now goes
			main.skill_ready[power] = float(main.skill_ready[power]) - share * float(main.skill_cooldown.get(power, 0.0))
			if float(main.skill_ready[power]) <= _now():
				(main.skill_ready as Dictionary).erase(power)
		var g := _g()
		if (main.charge_due as Dictionary).has(power) and g != null:  # and the next charge by a share of one recharge
			var one := float(main.call("_reduced_time", g, power, SkillsLib.value(g, power, main.TAG_RECHARGE_TIME, 1, []),
					main.call("power_totals")))
			main.charge_due[power] = float(main.charge_due[power]) - share * one
		return [])
	_h("PowerGetRemainingRechargeTime", func(a: Array) -> Array:
		var power := _power_ref(_arg(a, 1))
		if _num(a, 0, NO_ACTOR) != HERO or not (main.charge_due as Dictionary).has(power):
			return [0.0]
		return [maxf(float(main.charge_due[power]) - _now(), 0.0)])
	_h("PowerGetIsUsingAlternateAnim", func(_a: Array) -> Array: return [false])  # ours: the first of a pair
	# --- actors and AI ---
	_h("ActorSetAIState", func(a: Array) -> Array:
		var p := _piece(_arg(a, 0))
		if p != null and p != main.walker:  # ours: idle stands still; another state lets a script-stilled foe go
			HydraMonsters.note_stilled(self, p, int(_num(a, 1)) == int(AISTATE_IDLE))
			if int(_num(a, 1)) == int(AISTATE_IDLE):
				p.set_meta("ai_off", true)
				p.set_meta("ai_off_script", true)
			elif p.get_meta("ai_off_script", false):
				p.remove_meta("ai_off")
				p.remove_meta("ai_off_script")
		return [])
	_h("ActorMergeAIState", func(a: Array) -> Array:  # (source, AI state, onto, seconds): merged for seconds + a tick
		var onto := _piece(_arg(a, 2))
		var state := _ai_state_ref(_arg(a, 1))
		if onto != null and onto != main.walker and not state.is_empty():
			main.call("merge_ai_state", onto, state, maxf(_num(a, 3), 0.0) + TICK, _num(a, 0, NO_ACTOR), "")
		return [])
	_h("ActorInterruptPrimaryPower", func(a: Array) -> Array:
		var p := _piece(_arg(a, 0))
		if p != null and p != main.walker:
			main.call("control_foe", p, "stun", TICK)  # a forced interruption (ours: a stun of a tick)
		return [])
	_h("QActorAnim", func(a: Array) -> Array:  # (actor, tag): ours: no AI queue; another's at once (Cain struck)
		var p := _piece(_arg(a, 0))
		if p != null and p != main.walker and p != _piece(current.get("owner", NO_ACTOR)) and _num(a, 1, -1.0) >= 0.0:
			main.call("play_scripted_once", p, int(_num(a, 1, -1.0)))
		return [-1.0])
	_h("ActorSetCollidable", func(a: Array) -> Array:
		var p := _piece(_arg(a, 0))
		if p != null:
			p.set_meta("no_collide", not _truth(a, 1))
		return [])
	_h("ActorIsInCombat", func(a: Array) -> Array:
		var id := _num(a, 0, NO_ACTOR)
		var p := _piece(id)
		if p == null:
			return [false]
		if p == main.walker or p.has_meta("hero_pet"):
			return [main.call("hero_fighting")]
		return [true])
	_h("ActorIsPlayerTeam", func(a: Array) -> Array:
		var p := _piece(_arg(a, 0))
		return [p != null and (p == main.walker or p.has_meta("hero_pet"))])
	_h("ActorDropsNothing", func(a: Array) -> Array:
		var p := _piece(_arg(a, 0))
		return [p == null or p.has_meta("hero_pet") or p == main.walker])
	_h("ActorPlaySound", func(a: Array) -> Array:  # (actor, sound)
		var piece := _look_piece(_arg(a, 0))
		var file := Lua.to_text(_arg(a, 1))
		if piece != null and main.get("sfx") != null and not file.is_empty():
			main.sfx.call("play_at", file if file.ends_with(".snd") else "Sound\\" + file + ".snd", piece.global_position, 0.0, 1.0, piece)
		return [])
	_h("PowerActorSetLookSwitch", func(_a: Array) -> Array: return [])
	_h("ActorGetAnimContactFrameTime", func(_a: Array) -> Array: return [0.0])
	_h("PowerActorIsBeingKnockedBack", func(a: Array) -> Array:
		var p := _piece(_arg(a, 0))
		return [p != null and _now() < float(p.get_meta("knocked_until", 0.0))])
	_h("PowerActorCopySkillsAndRunes", func(_a: Array) -> Array: return [])
	# --- items ---
	_h("ItemGetAttributeFromInventorySlot", func(_a: Array) -> Array: return [0.0])  # ours: item attributes not read
	_h("ActorGetLegendaryGemCount", func(a: Array) -> Array:
		if _num(a, 0, NO_ACTOR) != HERO:
			return [0.0]
		var gems: Variant = main.get("legendary_gems")
		return [float((gems.call("count_socketed") as int)) if gems != null and gems.has_method("count_socketed") else 0.0])
	_h("PowerGetPetTypeFromItemSlot", func(_a: Array) -> Array: return [ITEM_PET_KIND])
	# --- the rest ---
	_h("ReferenceParticle", func(a: Array) -> Array: return [_arg(a, 0)])
	_h("GameHasHighScriptInstanceCount", func(_a: Array) -> Array:  # (128: ours)
		if instances.size() <= 128:
			return [false]
		var kept := _kept_instances()
		return [instances.values().filter(func(i: Dictionary) -> bool: return _instance_lives(i, kept)).size() > 128])


func _hydra_rest() -> void:
	# --- buffs ---
	_h("PowerBuffCallbackGetStoredDataFloat", func(_a: Array) -> Array: return [float(callback_rec.get("data_f", 0.0))])
	_h("PowerBuffAppliedDamageGetPredominantDamageType", func(a: Array) -> Array:  # ([no physical])
		if applied.is_empty():
			return [-1.0]
		var kind := String(applied.get("kind", ""))
		var i := DAMAGE_KINDS.find(kind if not kind.is_empty() else "physical")
		return [0.0 if i < 0 or (i == 0 and _truth(a, 0)) else float(i)])
	_h("PowerBuffAppliedDamageIsRanged", func(_a: Array) -> Array: return [float(applied.get("mode", PDM_MELEE)) == PDM_RANGED])
	for flag: String in ["PowerBuffSetTriggersHitProcs", "PowerBuffSetRemoveOnEnteringGreaterRift",
			]:
		_h(flag, func(_a: Array) -> Array: return [])  # ours: no procs, no rift entry
	# (key 1..4, fifth, left, right): a second without cast errors for these and the running power (2.6)
	_h("PowerPreventSkillOverridePowerCastErrors", func(a: Array) -> Array:
		if _piece(current.get("owner", NO_ACTOR)) != main.walker:
			return []
		var until := _now() + 1.0
		var quiet: Dictionary = main.cast_quiet
		quiet[String(current.get("power", ""))] = until
		for i in 7:
			var x: Variant = _arg(a, i)
			if x is String and not String(x).is_empty():
				quiet[_power_ref(x)] = until
		return [])
	_h("PowerBuffSetPetAOEDamageScalar", func(a: Array) -> Array:  # (n): a pet holder's damage over time scaled
		_template(current, _index(_arg(a, 0)))["pet_scalar"] = maxf(float(main.call("global_value", "pet_aoe_scalar",
				PET_AOE_SCALAR)), 0.0) if main.has_method("global_value") else PET_AOE_SCALAR
		return [])
	# (n, key 1..4, the fifth (ignored: the form's cancel), left, right): the form's skills while the buff lasts
	_h("PowerBuffSetSkillOverrides", func(a: Array) -> Array:
		var g := _g()
		var name := func(i: int) -> String:
			var x: Variant = _arg(a, i)
			var ref := _power_ref(x) if x is String and not String(x).is_empty() else ""
			return ref if not ref.is_empty() and g != null and bool(g.call("has", ref)) else ""
		_template(current, _index(_arg(a, 0)))["overrides"] = [name.call(7), name.call(1), name.call(2), name.call(3),
				name.call(4), name.call(6)]  # main.gd's order: right, keys 1..4, left
		hero_changed = true
		return [])
	_h("PowerBuffAddForceGrip", func(a: Array) -> Array:  # held like a stun while the buff lasts (ours)
		var t := _template(current, _index(_arg(a, 0)))
		(t["cc"] as Array).append(["stun", 0.0])
		return [])
	_h("PowerBuffCheckForAuraApplication", func(a: Array) -> Array:  # (n, actor[, the caster's only])
		var owner := float(current.get("owner", HERO))
		for r: Dictionary in _records(String(current.get("power", "")), _index(_arg(a, 0)), _num(a, 1, NO_ACTOR)):
			if _truth(a, 2) and float(r["source"]) != owner:
				continue
			var other: Dictionary = r["inst"]
			if not instances.has(int(other["id"])):
				return [true]
			return [int(current["id"]) >= int(other["id"])]  # started in the same tick or later
		return [true])
	# --- payloads ---
	_h("PowerCreatePayload", func(a: Array) -> Array:  # ([scalar, physical, attributes actor])
		if current.is_empty():
			return [0.0]
		(current["payloads"] as Array).append({"mode": 0.0, "scalar": _num(a, 0), "kind": "physical" if _truth(a, 1) else "",
				"extra": [], "cc": []})
		return [float((current["payloads"] as Array).size())])
	_h("PowerPayloadSetDeliveryMechanismRanged", func(a: Array) -> Array:
		var p := _payload(_arg(a, 0))
		if not p.is_empty():
			p["mode"] = PDM_RANGED
		return [])
	_h("PowerPayloadSetImpactEffectGroup", func(a: Array) -> Array:
		var p := _payload(_arg(a, 0))
		if not p.is_empty():
			p["impact_fx"] = Lua.to_text(_arg(a, 1))
		return [])
	_h("PowerPayloadAddRoot", func(a: Array) -> Array:  # (payload, seconds, spread)
		var p := _payload(_arg(a, 0))
		if not p.is_empty():
			(p["cc"] as Array).append(["immobilize", _num(a, 1) + randf() * maxf(_num(a, 2), 0.0), 0.0, 1.0])
		return [])
	for flag: String in ["PowerPayloadSetIgnoreDamageBonusAndReduction", "PowerPayloadSetPetAOEDamageScalar",
			"PowerPayloadSetNeverCauseGetHit", "PowerPayloadSetCritDamageBonusPercent", "PowerPayloadSetDeathReplacementType",
			"PowerPayloadSetAdditionalCritChance", "PowerPayloadSetCritCap"]:
		var name := flag
		_h(name, func(a: Array) -> Array:  # kept on the payload: _deliver reads all but the pet scalar and the death's
			# (ours: the pets take no damage here, so the pet scalar finds nothing to scale)
			var p := _payload(_arg(a, 0))
			if not p.is_empty():
				p[name] = _arg(a, 1)
			return [])
	# --- projectiles ---
	_h("PowerCreateSpiralProjectile", func(a: Array) -> Array:
		# (from, to, actor, turns a second, turn growth, seconds, max radius, start radius, radius growth[, ..., around owner])
		var o := _cursor(_arg(a, 1))
		if _num(a, 3) == 0.0 or o.is_empty() or _cursor(_arg(a, 0)).is_empty():
			return [NO_ACTOR]
		var around := _flag(a, 11)
		var dz := (o["at"] as Vector3).z - _owner_pos().z if not is_nan(_owner_pos().x) else 0.0
		var aim: Vector3 = o["at"]
		var id := _launch(_arg(a, 0), _arg(a, 1), _arg(a, 2), {"speed": 1.0, "life": _num(a, 5), "keep": true,
				"spiral": [_num(a, 3) * TAU / TICKS, _num(a, 4) * TAU / TICKS, _num(a, 6), _num(a, 7), _num(a, 8), around, dz, aim]})
		return [id])
	_h("PowerCreatePedalCurveProjectile", func(a: Array) -> Array:  # (from, to, actor, loops a second, seconds, size, side scale, ...)
		if _num(a, 3) < 0.000001 or _cursor(_arg(a, 0)).is_empty() or _cursor(_arg(a, 1)).is_empty():
			return [NO_ACTOR]
		return [_launch(_arg(a, 0), _arg(a, 1), _arg(a, 2), {"speed": 1.0, "life": _num(a, 4), "keep": true,
				"petal": [_num(a, 3) * TAU / TICKS, _num(a, 5), _num(a, 6, 1.0)]})])
	_h("PowerProjectileReflect", func(a: Array) -> Array:  # (projectile[, yaw only, degrees, speed times, ...])
		var pr: Dictionary = projectiles.get(_num(a, 0, NO_ACTOR), {})
		if pr.is_empty() or bool(pr["gone"]) or _num(a, 3, 1.0) < 0.000001 or (pr["vel"] as Vector3).length() < 0.000001:
			return []  # nothing for a projectile at rest
		var g := _g()
		var tags: Dictionary = (g.call("actor_info", String(pr.get("file", ""))) as Dictionary).get("tags", {}) \
				if g != null and not String(pr.get("file", "")).is_empty() else {}
		if int(tags.get(TAG_CAN_BE_REFLECTED, 1)) == 0:
			return []  # its actor's Can Be Reflected (default 1) off
		pr["reflected"] = true
		var lob := (pr["how"] as Dictionary).has("gravity")
		var v: Vector3 = (pr["vel"] as Vector3) / float(pr.get("speed_times", 1.0))  # a slow ended (4.5)
		pr["speed_times"] = 1.0
		pr.erase("speed_back")
		var turn := deg_to_rad(float(int(_num(a, 2))) + 180.0)
		var flat := Vector2(v.x, v.y).rotated(turn) * (1.0 if lob else _num(a, 3, 1.0))
		pr["vel"] = Vector3(flat.x, flat.y, v.z if _truth(a, 1) or lob else -v.z)
		if pr.has("way"):
			var w: Vector3 = pr["way"]
			var fw := Vector2(w.x, w.y).rotated(turn)
			pr["way"] = Vector3(fw.x, fw.y, 0.0)
		pr["hit"] = []
		pr["reflected_by"] = float(current.get("owner", HERO))  # its script still answers its hits
		var side := _hero_side(current)
		if _hero_side(pr["inst"]) != side:  # it goes over to the reflector's side: its own instance copy
			var copy: Dictionary = (pr["inst"] as Dictionary).duplicate()
			copy["side"] = side
			copy["formulas"] = {}
			copy["first_hit"] = true  # no first-hit events of the shooter's buffs for it
			pr["inst"] = copy
		var inst_now: Dictionary = pr["inst"]
		inst_now["skip"] = float(current.get("owner", HERO))  # it never meets its reflector; its shooter it may
		if _num(a, 5, 1.0) < 1.0:
			inst_now["reflect_scalar"] = maxf(_num(a, 5, 1.0), 0.0)
		elif not inst_now.has("reflect_scalar") and inst_now.has("side"):
			inst_now["reflect_scalar"] = 1.0
		if _valid(_arg(a, 4)):
			pr["only"] = _num(a, 4, NO_ACTOR)  # it may meet only that one from now on
			var forced := _piece(pr["only"])
			if _num(a, 6, 1.0) > 0.000001 and not inst_now.has("reflect_cap") and forced != null and _is_foe(forced):
				inst_now["reflect_cap"] = float(main.call("_life_top", forced)) * _num(a, 6, 1.0)  # what it may deal in all
		else:
			pr.erase("only")
		return [])
	_h("PowerProjectileIsReflected", func(a: Array) -> Array:
		return [bool((projectiles.get(_num(a, 0, NO_ACTOR), {}) as Dictionary).get("reflected", false))])
	_h("PowerProjectileSetSpeedMultiplier", func(a: Array) -> Array:  # (projectile, times, seconds, ...)
		var pr: Dictionary = projectiles.get(_num(a, 0, NO_ACTOR), {})
		var m := _num(a, 1, 1.0)
		if pr.is_empty() or m < 0.000001:
			return []
		var was := float(pr.get("speed_times", 1.0))
		pr["vel"] = (pr["vel"] as Vector3) * (m / was)
		if _truth(a, 3) or a.size() < 4:  # its detonation moved with it (4.5)
			var left := float(pr["until"]) - _now()
			pr["until"] = _now() + left * (minf(10.0, was / m) if m < was else minf(1.0, was / m))
		pr["speed_times"] = m
		if _num(a, 2) > 0.0:
			pr["speed_back"] = _now() + _num(a, 2)
		return [])
	_h("PowerProjectileSetDetonateTime", func(a: Array) -> Array:  # (projectile, ticks)
		var pr: Dictionary = projectiles.get(_num(a, 0, NO_ACTOR), {})
		if not pr.is_empty():
			pr["until"] = _now() + maxf(_num(a, 1), 0.0) / TICKS
		return [])
	_h("PowerProjectileClearHitList", func(a: Array) -> Array:
		var pr: Dictionary = projectiles.get(_num(a, 0, NO_ACTOR), {})
		if not pr.is_empty():
			pr["hit"] = []
		return [])
	_h("PowerProjectileGetOwner", func(a: Array) -> Array:
		var pr: Dictionary = projectiles.get(_num(a, 0, NO_ACTOR), {})
		return [float(pr["inst"].get("owner", NO_ACTOR)) if not pr.is_empty() else NO_ACTOR])
	# --- cursors ---
	_h("PowerCursorIsInSameWorldAsActor", func(a: Array) -> Array: return [not _cursor(_arg(a, 0)).is_empty() and _valid(_arg(a, 1))])
	_h("PowerCursorOffsetFromContactOffset", func(a: Array) -> Array:  # (cursor, contact 0..3, distance)
		var c := _cursor(_arg(a, 0))
		var n := int(_num(a, 1))
		if c.is_empty() or n < 0 or n > 3 or current.is_empty() or not _valid(current["owner"]):
			return []
		var f := _facing(current["owner"])
		var contact := _owner_pos() + Vector3(cos(f), sin(f), 0.0) * MELEE_REACH * 0.5  # ours: the contact offset
		var d := (c["at"] as Vector3) - contact
		if d.length() > 0.0001:
			c["at"] = (c["at"] as Vector3) + d.normalized() * _num(a, 2)
		return [])
	_h("PowerCursorPinAtProjectileDistFromOwner", func(a: Array) -> Array:  # (cursor, min, max)
		var c := _cursor(_arg(a, 0))
		var o := _owner_pos()
		if c.is_empty() or is_nan(o.x):
			return []
		var least := _num(a, 1)
		var most := maxf(least, _num(a, 2))
		var d := Vector2((c["at"] as Vector3).x - o.x, (c["at"] as Vector3).y - o.y)
		if d.length() > most:
			d = d.normalized() * most
		elif d.length() < least:
			var f := _facing(current["owner"])
			d = Vector2(cos(f), sin(f)) * least
		else:
			return []
		c["at"] = Vector3(o.x + d.x, o.y + d.y, o.z)
		return [])
	_h("PowerCursorRotateAroundCursor", func(a: Array) -> Array:  # (cursor, centre, degrees)
		var c := _cursor(_arg(a, 0))
		var o := _cursor(_arg(a, 1))
		if c.is_empty() or o.is_empty():
			return []
		var at: Vector3 = c["at"]
		var mid: Vector3 = o["at"]
		var d := Vector2(at.x - mid.x, at.y - mid.y).rotated(deg_to_rad(_num(a, 2)))
		c["at"] = Vector3(mid.x + d.x, mid.y + d.y, at.z)
		return [])
	_h("PowerCursorDistanceAlongCursorFacing", func(a: Array) -> Array:
		var c := _cursor(_arg(a, 0))
		var o := _cursor(_arg(a, 1))
		if c.is_empty() or o.is_empty():
			return [INF_DISTANCE]
		var f := float(c["facing"])
		return [((o["at"] as Vector3) - (c["at"] as Vector3)).dot(Vector3(cos(f), sin(f), 0.0))])
	_h("PowerCursorDistanceToProjectedPointAlongLine", func(a: Array) -> Array:  # (start, end, target)
		var c0 := _cursor(_arg(a, 0))
		var c1 := _cursor(_arg(a, 1))
		var t := _cursor(_arg(a, 2))
		if c0.is_empty() or c1.is_empty() or t.is_empty():
			return [INF_DISTANCE]
		var a2 := Vector2((c0["at"] as Vector3).x, (c0["at"] as Vector3).y)
		var b2 := Vector2((c1["at"] as Vector3).x, (c1["at"] as Vector3).y)
		var p2 := Vector2((t["at"] as Vector3).x, (t["at"] as Vector3).y)
		if a2.distance_to(b2) < 0.0001:
			return [p2.distance_to(a2)]
		return [absf((b2 - a2).normalized().cross(p2 - a2))])
	_h("PowerCursorAngleToActor", func(a: Array) -> Array:
		var c := _cursor(_arg(a, 0))
		if c.is_empty() or not _valid(_arg(a, 1)):
			return [0.0]
		var at: Vector3 = c["at"]
		var to := _pos(_arg(a, 1))
		var d := Vector2(to.x - at.x, to.y - at.y)
		if d.length() < 0.0001:
			return [0.0]
		return [absf(rad_to_deg(angle_difference(float(c["facing"]), d.angle())))])
	_h("PowerCursorSetToCursorHeight", func(a: Array) -> Array:
		var c := _cursor(_arg(a, 0))
		var o := _cursor(_arg(a, 1))
		if not c.is_empty() and not o.is_empty():
			c["at"] = Vector3((c["at"] as Vector3).x, (c["at"] as Vector3).y, (o["at"] as Vector3).z)
		return [])
	# whom its targets leave out (by the names, ours): its owner, the players, their pets and followers
	for who: String in ["Owner", "Players", "Pets"]:
		_h("PowerSetIgnores" + who, func(a: Array) -> Array:
			if not current.is_empty():
				current["ignores_" + who.to_lower()] = _flag(a, 0)
			return [])
	_h("PowerSetTargetFromActor", func(a: Array) -> Array:  # (actor)
		if not current.is_empty() and _valid(_arg(a, 0)):
			current["target"] = _num(a, 0, NO_ACTOR)
			current["point"] = _pos(_arg(a, 0))
		return [])
	_h("ActorSetInvisible", func(a: Array) -> Array:  # (actor, on): out of sight while its power has it so
		var p := _piece(_arg(a, 0))
		if p != null and p != main.walker:
			_hide_piece(p, _truth(a, 1))
			if not current.is_empty():
				if _truth(a, 1):
					current["hid"] = p
				else:
					current.erase("hid")
		return [])
	_h("ActorIsStealthed", func(a: Array) -> Array:
		var p := _piece(_arg(a, 0))
		return [p != null and p.has_meta("spell") and (p.get_meta("spell") as Dictionary).has("stealth")])
	_h("ActorSetWeaponClass", func(_a: Array) -> Array: return [])  # ours: a monster's stance is its animation set's
	_h("ActorIsRareOrChampion", func(a: Array) -> Array:
		var p := _piece(_arg(a, 0))
		return [p != null and p != main.walker and String(main.call("_rank", p)) in ["champion", "rare"]])
	for name: String in ["PlayerActors", "BossEncounterGetPlayers"]:  # one hero
		_h(name, func(_a: Array) -> Array: return [_list([HERO])])
	_h("ActorGetClosestPlayer", func(_a: Array) -> Array: return [HERO])
	# the placed things' links and triggers (the Butcher's floor grates burn who stands in the trigger
	# each is linked to): a marker with no body has its scripting number past SCRIPT_ACTORS
	_h("ActorsLinkedByActor", func(a: Array) -> Array:
		var id: Variant = _script_id(_arg(a, 0))
		var out: Array = []
		if id != null:
			for other: float in main.scripting.call("_linked", id, ""):
				var p: Variant = main.scripting.actors[other].get("piece")
				out.append(_id(p) if is_instance_valid(p) else SCRIPT_ACTORS + other)
		return [_list(out)])
	_h("ActorsLinkedByActorInGroup", func(a: Array) -> Array:  # (actor, group): where a gate leads (WarpLoc)
		var id: Variant = _script_id(_arg(a, 0))
		var out: Array = []
		if id != null:
			for other: float in main.scripting.call("_linked", id, Lua.to_text(_arg(a, 1))):
				var p: Variant = main.scripting.actors[other].get("piece")
				out.append(_id(p) if is_instance_valid(p) else SCRIPT_ACTORS + other)
		return [_list(out)])
	_h("PlayerActorsLocalToPlayer", func(_a: Array) -> Array: return [_list([HERO])])  # one hero
	_h("ActorCanGoOnFlyerNavMesh", func(_a: Array) -> Array: return [false])  # ours: all go on the one walk map
	_h("PlayerGetFollowers", func(_a: Array) -> Array:
		return [_list([_id(main.follower_piece)] if is_instance_valid(main.follower_piece) else [])])
	# what the world's scripts do with a placed actor (its queue of acts, its warp): handed to them, the
	# actors by their numbers there; one the world's scripts do not know is left as it is
	for told: Array in WORLD_CALLS:
		var name: String = told[0]
		if hydra.hash.has(name):
			continue
		_h(name, func(a: Array) -> Array:
			var given := a.duplicate()
			for n: int in told[1]:
				if n >= given.size():
					return []
				if not (given[n] is float and given[n] == HERO):
					given[n] = _script_id(given[n])
				if given[n] == null:
					return []
			(main.scripting.hydra.get_value(name) as Callable).call(given)
			return [])
	_h("ActorsInTriggerBounds", func(a: Array) -> Array:  # (trigger, on): those of its enemies in it (ours)
		var id: Variant = _script_id(_arg(a, 0))
		if id == null or current.is_empty():
			return [_list([])]
		return [_list(_gather(current, func(p: Node3D, _size: float) -> bool:
			return bool(main.scripting.call("_in_trigger", id, p.position))))])
	_h("PowerSetTargetFromCursor", func(a: Array) -> Array:
		var c := _cursor(_arg(a, 0))
		if not c.is_empty():
			current["point"] = c["at"]
			current["target"] = NO_ACTOR
		return [])
	# --- necromancer corpses ---
	_h("PowerSpawnCorpse", func(a: Array) -> Array:  # (cursor[, owner, revive actor, quiet])
		var c := _cursor(_arg(a, 0))
		return [_spawn_corpse(c["at"]) if not c.is_empty() else NO_ACTOR])
	_h("PowerConsumeCorpse", func(a: Array) -> Array:  # (corpse, fake)
		var p := _piece(_arg(a, 0))
		var fake := _truth(a, 1)
		if p == null or (not fake and not p.has_meta("necro_corpse")):
			return []
		var gone := false
		if not fake and p.has_meta("necro_corpse"):
			p.set_meta("charges", int(p.get_meta("charges", 1)) - 1)
			gone = int(p.get_meta("charges")) <= 0
		for r: Dictionary in _listening(HERO, "OnCorpseConsumedEffect"):
			_buff_event(r, "OnCorpseConsumedEffect", [HERO, _id(p)])
		if gone:
			_corpse_gone(p)
		return [])
	_h("PowerGetNecroCorpsesAroundCursor", func(a: Array) -> Array:  # (cursor): around it and around the hero
		var c := _cursor(_arg(a, 0))
		var out: Array = []
		var me := _pos(HERO)
		var reach := corpse_reach(String(current.get("power", "")))
		for k: Variant in necro_corpses:
			if not is_instance_valid(k):
				continue
			if not c.is_empty() and (k.position - (c["at"] as Vector3)).length() < reach.x \
					or not is_nan(me.x) and (k.position - me).length() < reach.y:
				out.append(_id(k))
		return [_list(out)])
	_h("ActorCanFreelyCastCorpseSkills", func(_a: Array) -> Array: return [false])
	_h("PowerSetTargetsNecroCorpses", func(a: Array) -> Array:
		if not current.is_empty():
			current["corpses_only"] = _truth(a, 0)
		return [])
	# --- target areas ---
	for flag: String in ["PowerTargetAreaSetIgnoreStealthed", "PowerTargetAreaSetTargetsItemsOnly",
			"PowerTargetAreaSetTargetsItemsWithLabel", "PowerTargetAreaSetLOSTypeWalkableOnly"]:
		_h(flag, func(_a: Array) -> Array: return [])  # ours: no stealth, items not targets, the gather has no LOS
	_h("PowerActorIsFullyContainedInTargetAreaAOE", func(a: Array) -> Array:  # ours: in the area
		return [_area_ids(_arg(a, 1)).has(_num(a, 0, NO_ACTOR))])
	_h("PowerCanTarget", func(a: Array) -> Array:
		var p := _piece(_arg(a, 0))
		if p == null or current.is_empty() or not _valid(current.get("owner", NO_ACTOR)):
			return [false]
		return [not _gather(current, func(q: Node3D, _size: float) -> bool: return q == p, p.position, 1.0).is_empty()])
	_h("PowerCreateTargetAreaSingleTargetAroundCursor", func(a: Array) -> Array:  # (cursor, search radius)
		var c := _cursor(_arg(a, 0))
		if c.is_empty():
			return [_area([])]
		var from: Vector3 = c["at"]
		var near := _gather(current, func(q: Node3D, size: float) -> bool: return _flat(q.position, from) <= _num(a, 1) + size,
				from, _num(a, 1))
		near.sort_custom(func(x: float, y: float) -> bool: return _flat(_pos(x), from) < _flat(_pos(y), from))
		return [_area(near.slice(0, 1))])
	# --- actors ---
	_h("ActorGetAIState", func(a: Array) -> Array:
		var p := _piece(_arg(a, 0))
		return [AISTATE_AGGRESSIVE if p != null and _is_foe(p) and not p.get_meta("ai_off", false) else AISTATE_IDLE])
	_h("ActorGetPlayerIndex", func(a: Array) -> Array: return [0.0 if _num(a, 0, NO_ACTOR) == HERO else -1.0])
	_h("ActorIsBoss", func(a: Array) -> Array:
		var p := _piece(_arg(a, 0))
		return [p != null and p != main.walker and int(main.call("_monster_flags", p)) & 0x20 != 0])
	_h("ActorIsLargeMonster", func(a: Array) -> Array:  # ours: a foe of LARGE_MONSTER size or more
		var p := _piece(_arg(a, 0))
		return [p != null and _is_foe(p) and float(main.PAYLOAD_SIZE) * maxf(1.0, p.basis.x.length()) >= LARGE_MONSTER])
	_h("ActorGetPrimaryBonusAttribute", func(a: Array) -> Array:  # Strength/Dexterity/Intelligence_Bonus
		if _num(a, 0, NO_ACTOR) != HERO:
			return [ATTR_STRENGTH_BONUS]
		var cls := String(_class_row()[0]) if not _class_row().is_empty() else ""
		if cls in ["DHunter", "Monk"]:
			return [ATTR_STRENGTH_BONUS + 1.0]
		if cls in ["Wiz", "WitchDoc", "Necromancer"]:
			return [ATTR_STRENGTH_BONUS + 2.0]
		return [ATTR_STRENGTH_BONUS])
	_h("ActorsNearActor", func(a: Array) -> Array:  # (actor, radius[, names x4]): any side
		var at := _pos(_arg(a, 0))
		if is_nan(at.x):
			return [_list([])]
		var names: Array = []
		for i in range(2, 6):
			if _arg(a, i) == null:
				continue  # a name not given (nil): none
			var n := Lua.to_text(_arg(a, i)).to_lower()
			if not n.is_empty():
				names.append(n)
		var out: Array = []
		var pool: Array = [main.walker]
		# (the cells round it: a power that asked at every tick went through a town's 1600 things)
		pool.append_array(main.call("_actors_near", (main.walker.get_parent() as Node3D).to_global(at), _num(a, 1))
				if main.walker != null else main.world_actors.duplicate())
		for w: Dictionary in main.awake_wanderers:  # (they may have moved since the cells were sorted)
			pool.append(w["piece"])
		var seen := {}
		for p: Variant in pool:
			if not is_instance_valid(p) or seen.has(p) or (p as Node3D).has_meta("no_world_actor"):
				continue
			seen[p] = true
			if p == null or not is_instance_valid(p) or p == _piece(_arg(a, 0)) or _flat(p.position, at) > _num(a, 1):
				continue
			var name := String(main.player_choice if p == main.walker else p.get_meta("actor", "")).get_file().get_basename().to_lower()
			if names.is_empty() or names.has(name):
				out.append(_id(p))
		return [_list(out)])
	_h("ActorSnapFaceActor", func(a: Array) -> Array:
		var p := _piece(_arg(a, 0))
		var to := _pos(_arg(a, 1))
		if p != null and not is_nan(to.x) and _flat(p.position, to) > 0.01:
			p.basis = Basis(Vector3(0, 0, 1), atan2(to.y - p.position.y, to.x - p.position.x)).scaled(p.basis.get_scale())
		return [])
	_h("ActorSetCannotBeTargetedByAI", func(a: Array) -> Array:
		var p := _piece(_arg(a, 0))
		if p != null:
			p.set_meta("ai_ignored", _truth(a, 1))
		return [])
	for flag: String in ["ActorSetIdleAnim", "PowerProxyActorSetCanDeactivate", "TraceScreen"]:
		_h(flag, func(_a: Array) -> Array: return [])
	_h("PowerSendCancelTargetLock", func(a: Array) -> Array:
		var p := _piece(_arg(a, 0))
		if p != null and main.attack_target == p:
			main.attack_target = null
		return [])
	_h("ActorTriggerBrainStancePowerAtTarget", func(a: Array) -> Array:
		if not (_arg(a, 2) is String or _arg(a, 2) is float):
			return [false]
		var t := _piece(_arg(a, 1))
		return [_start_power(_num(a, 0, NO_ACTOR), t, _pos(_arg(a, 1)), _power_ref(_arg(a, 2)))])
	_h("ActorTriggerBrainStancePowerAtTargetsFeet", func(a: Array) -> Array:
		if not (_arg(a, 2) is String or _arg(a, 2) is float):
			return [false]
		return [_start_power(_num(a, 0, NO_ACTOR), null, _pos(_arg(a, 1)), _power_ref(_arg(a, 2)))])
	_h("PowerBrainStanceStartPowerAtCursor", func(a: Array) -> Array:  # (actor, cursor, power): not the hero's
		var c := _cursor(_arg(a, 1))
		if _num(a, 0, NO_ACTOR) == HERO or c.is_empty() or not (_arg(a, 2) is String or _arg(a, 2) is float):
			return [false]
		return [_start_power(_num(a, 0, NO_ACTOR), null, c["at"], _power_ref(_arg(a, 2)))])
	# --- player, items, power ---
	_h("PlayerGetSkillInSlot", func(a: Array) -> Array:  # (player, 0..5: the four keys, left, right)
		var slot := int(_num(a, 1, -1.0))
		if _num(a, 0, NO_ACTOR) != HERO or slot < 0 or slot > 5:
			return [""]
		var bar: Array = (main.call("own_skills") as Array) + [""]  # the hero's own skills (no left slot of ours)
		var at := slot + 1 if slot < 4 else (0 if slot == 5 else 5)
		return [String(bar[at]).get_file().get_basename() if at >= 0 and at < bar.size() else ""])
	_h("PlayerPickUpItem", func(_a: Array) -> Array: return [false])  # ours: items on the ground are not actors here
	_h("PowerUpdateRechargeTimer", func(a: Array) -> Array:  # (player, power, seconds)
		var power := _power_ref(_arg(a, 1))
		if _num(a, 0, NO_ACTOR) == HERO and (main.charge_due as Dictionary).has(power):
			main.charge_due[power] = float(main.charge_due[power]) - _num(a, 2)  # (its next comes at once: _step_charges)
		return [])
	_h("PowerActorAddCharges", func(a: Array) -> Array:  # (actor, power, count)
		var power := _power_ref(_arg(a, 1))
		var g := _g()
		if _num(a, 0, NO_ACTOR) != HERO or g == null:
			return []
		var left := int(main.call("charges_left", g, power))
		if left < 0:
			return []
		var most := int((main.call("_charge_spec", g, power) as Array)[1])
		main.skill_charges[power] = clampi(left + int(_num(a, 2)), 0, mini(most, 99))
		if int(main.skill_charges[power]) < most and not (main.charge_due as Dictionary).has(power):
			main.charge_due[power] = _now() + maxf(float(main.call("_reduced_time", g, power,  # its recharge goes on
					SkillsLib.value(g, power, main.TAG_RECHARGE_TIME, 1, []), main.call("power_totals"))), 1.0 / 60.0)
		return [])
	_h("PowerGetDamageType", func(a: Array) -> Array:  # ([instance = -1]) or (power, rune 0..5)
		var g := _g()
		if a.size() >= 2:  # the power's data for the rune: its <rune> Damage Type tag (0 none, 1..5 A..E)
			var power := _power_ref(_arg(a, 0))
			if g == null or power.is_empty() or not bool(g.call("has", power)):
				return [-1.0]
			var k := SkillsLib.int_tag(g, power, SkillsLib.TAG_DAMAGE_TYPE + clampi(int(_num(a, 1)), 0, 5), -1)
			if k < 0:
				k = SkillsLib.int_tag(g, power, SkillsLib.TAG_DAMAGE_TYPE, -1)
			return [float(maxi(k, 0))]
		var id := int(_num(a, 0, -1.0))
		var inst: Dictionary = current if id < 0 else instances.get(id, {})
		if inst.is_empty():
			return [-1.0]
		var own := SkillsLib.damage_kind(g, String(inst.get("power", ""))) if g != null else ""
		if not own.is_empty():  # the power's own type (its rune's for the hero)
			return [float(DAMAGE_KINDS.find(own))]
		for p: Dictionary in inst["payloads"]:
			var i := DAMAGE_KINDS.find(String(p.get("kind", "")))
			if i >= 0:
				return [float(i)]
		return [0.0])
	_h("ItemIsBroken", func(_a: Array) -> Array: return [false])
	_h("PowerHealthDropOnMonster", func(a: Array) -> Array:  # (actor[, item name]): a sure health globe
		var p := _piece(_arg(a, 0))
		if p != null and p != main.walker:
			main.call("_drop_globe", _g(), p.position)
		return [])
	_h("ReferenceTreasureClass", func(a: Array) -> Array: return [_arg(a, 0)])
	# (source, actor, radius, count, most, move the source[, animation, passability power, pet type]) (part 2, 8.4)
	_h("PowerSpawnMirrorImages", func(a: Array) -> Array:
		var src := _piece(_arg(a, 0))
		var file := _actor_file(_arg(a, 1))
		var count := int(_num(a, 3))
		if src == null or file.is_empty() or count <= 0 or current.is_empty():
			return [_list([])]
		var out: Array = []
		var turn := randf() * TAU
		var step := TAU / float(count + 1)
		var from := src.position
		for i in count + 1:
			turn += step
			var to := from + Vector3(cos(turn), sin(turn), 0.0) * _num(a, 2)
			if main.walk_map != null and not main.walk_map.is_empty():
				to = main.walk_map.centre_of(main.walk_map.nearest_walkable(to, 10))
			var piece: Node3D = src if i == count else null
			if i < count:
				if src == main.walker:
					piece = main.call("spawn_hero_pet", src, file, String(current["power"]),
							int(_num(a, 8, float(MIRROR_KIND))), int(_num(a, 4, -1.0)), 0.0)
				else:
					piece = main.call("spawn_monster", file, from)
					if piece != null:
						for m: String in ["team", "team_override", "rank", "elite_name"]:
							if src.has_meta(m):
								piece.set_meta(m, src.get_meta(m))
				if piece == null:
					continue
				piece.position = from
				piece.rotation.z = src.rotation.z
				out.append(_id(piece))
			elif not _truth(a, 5):
				continue
			var mover := piece
			var move := main.create_tween()
			move.tween_method(Alive.at(mover, func(mover: Node3D, q: Vector3) -> void:
				if is_instance_valid(mover):
					mover.position = q
					main.call("_move_body", mover)), from, to, maxf(_flat(from, to) / TICKS, 0.05))  # 1 a tick
		return [_list(out)])
	# the functions done from their names before (the clean-room description _opis_hydra_byname, part A)
	for flag: String in ["PowerBuffSetUndispellable", "PowerBuffSetKeepForProfileSnapshot"]:
		var key := "undispellable" if flag.ends_with("Undispellable") else "profile_kept"
		_h(flag, func(a: Array) -> Array:  # (n, on): kept on the template (ours: nothing dispels buffs yet)
			_template(current, _index(_arg(a, 0)))[key] = _flag(a, 1)
			return [])
	for flag: String in ["PowerPayloadSetAlwaysCauseGetHit", "PowerPayloadSetFloatingCombatTextSourceOverride"]:
		var name := flag
		_h(name, func(a: Array) -> Array:  # (payload, on / actor): _deliver reads the first (ours: not the second)
			var p := _payload(_arg(a, 0))
			if not p.is_empty():
				p[name] = _arg(a, 1)
			return [])
	_h("PowerSetTriggerAnim", func(a: Array) -> Array:  # (animation tag): the instance's later animations
		if not current.is_empty():
			current["anim_tag"] = int(_num(a, 0, -1.0))
		return [])
	_h("PowerAddAffectedActor", func(a: Array) -> Array:  # (target[, source]): kept, nothing reads it
		if current.is_empty():
			return []
		var pair := [_num(a, 0, NO_ACTOR), _num(a, 1, NO_ACTOR)]
		if not current.has("affected"):
			current["affected"] = []
		if not (current["affected"] as Array).has(pair):
			(current["affected"] as Array).append(pair)
		return [])
	_h("PowerSetTargetsPlayersOnly", func(a: Array) -> Array:  # (on): its targets only the hero (_gather)
		if not current.is_empty():
			current["players_only"] = _flag(a, 0)
		return [])
	_h("PowerPreventEvade", func(a: Array) -> Array:  # (actor, on): the hero's evade roll held (evade_held)
		if _piece(_arg(a, 0)) == main.walker:
			evade_holder = current if _flag(a, 1) else {}
		return [])
	_h("PowerForceStopPrimary", func(a: Array) -> Array:  # ([look switch]): the owner's other main action stops
		if _piece(current.get("owner", NO_ACTOR)) != main.walker:
			return []
		var g := _g()
		var walking: Dictionary = main.walk_run
		var chan: Dictionary = main.channel
		var other := ""
		if not walking.is_empty() and not is_same(walking, current):
			other = String(walking.get("power", ""))
		elif not chan.is_empty() and String(chan.get("power", "")) != String(current.get("power", "")):
			other = String(chan.get("power", ""))
		if other.is_empty() or (_flag(a, 0) and g != null and SkillsLib.value(g, other, TAG_LOOKSWITCH_KEEPS, 1, []) > 0.0):
			return []
		if not walking.is_empty() and not is_same(walking, current):
			interrupt(walking)
		else:
			main.call("_end_channel")
		return [])
	_h("ActorSetTeam", func(a: Array) -> Array:  # (actor, team 0..22): its team from now on
		var p := _piece(_arg(a, 0))
		var team := int(_num(a, 1, -1.0))
		if p != null and p != main.walker and team >= 0 and team <= 22:
			p.set_meta("team_override", team)
			main.call("brain_anew", p)
		return [])
	_h("ActorsAreFriendly", func(a: Array) -> Array:  # (a, b[, charmed as foes]): by their teams
		var x := _piece(_arg(a, 0))
		var y := _piece(_arg(a, 1))
		if x == null or y == null:
			return [false]
		var friendly := bool(main.call("_pieces_friendly", x, y))
		if friendly and _flag(a, 2) and (x.has_meta("charmed") or y.has_meta("charmed")):
			return [false]
		return [friendly])
	_h("PowerRemoveCooldown", func(a: Array) -> Array:  # (player, power)
		if _num(a, 0, NO_ACTOR) == HERO:
			(main.skill_ready as Dictionary).erase(_power_ref(_arg(a, 1)))
		return [])
	_h("PowerIsOffensive", func(a: Array) -> Array:  # its IsOffensive tag, false by default
		var g := _g()
		var power := _power_ref(_arg(a, 0))
		return [g != null and not power.is_empty() and SkillsLib.value(g, power, TAG_IS_OFFENSIVE, 1, []) > 0.0])
	_h("PowerBuffAppliedDamageGetPowerActorTarget", func(_a: Array) -> Array: return [float(applied.get("target", NO_ACTOR))])
	_h("PowerBuffAppliedDamageCursorSetToPowerTarget", func(a: Array) -> Array:
		var c := _cursor(_arg(a, 0))
		var t := float(applied.get("target", NO_ACTOR))
		if not c.is_empty() and _valid(t):
			c["at"] = _pos(t)
		return [])
	_h("PowerActorHasEnoughResourceForPower", func(a: Array) -> Array:  # (actor, power[, instance]): its minimum to cast
		if not _valid(_arg(a, 0)) or (a.size() > 2 and _num(a, 2, -1.0) >= 0.0 and not instances.has(int(_num(a, 2)))):
			return [false]
		var g := _g()
		var power := _power_ref(_arg(a, 1))
		if _piece(_arg(a, 0)) != main.walker or g == null or power.is_empty() or bool(main.call("_free_cast", g, power)):
			return [true]
		var least := SkillsLib.value(g, power, TAG_COST_MIN_TO_CAST, 1, [])
		var secondary := bool(main.call("_pays_secondary", g, power))
		var pool := float(main.resource2) if secondary else float(main.resource)
		return [not (least > 0.0 and least > pool)])
	_h("PowerActorCanSpendResource", func(a: Array) -> Array:  # (actor, amount[, primary = 1, reduced]): ours: no reductions
		if _piece(_arg(a, 0)) != main.walker:
			return [true]
		var pool := float(main.resource) if a.size() < 3 or _flag(a, 2) else float(main.resource2)
		return [pool >= _num(a, 1)])
	_h("PowerActorFaceCursor", func(a: Array) -> Array:  # (actor, cursor)
		var p := _piece(_arg(a, 0))
		var c := _cursor(_arg(a, 1))
		if p != null and not c.is_empty() and _flat(p.position, c["at"]) > 0.01:
			p.basis = Basis(Vector3(0, 0, 1), atan2((c["at"] as Vector3).y - p.position.y, (c["at"] as Vector3).x - p.position.x)) \
					.scaled(p.basis.get_scale())
		return [])
	_h("PowerActorIsFacingCursor", func(a: Array) -> Array:  # (cursor, actor, degrees: half the cone)
		var c := _cursor(_arg(a, 0))
		var p := _piece(_arg(a, 1))
		if p == null or c.is_empty():
			return [false]
		var d := Vector2((c["at"] as Vector3).x - p.position.x, (c["at"] as Vector3).y - p.position.y)
		return [d.length() < 0.01 or absf(rad_to_deg(angle_difference(p.rotation.z, d.angle()))) < _num(a, 2)])
	_h("PowerPayloadAddBlind", func(a: Array) -> Array:  # (payload, seconds, spread[, ends on damage]): set, not added
		var p := _payload(_arg(a, 0))
		if not p.is_empty():
			var list: Array = (p["cc"] as Array).filter(func(c: Array) -> bool: return String(c[0]) != "blind")
			list.append(["blind", _num(a, 1) + randf() * maxf(_num(a, 2), 0.0), 0.0, 1.0])
			p["cc"] = list
			p["blind_breaks"] = a.size() < 4 or _flag(a, 3)  # (ours: a blind does not break on damage yet)
		return [])
	_h("PowerItemLabelIsEquipped", func(a: Array) -> Array:  # (label): in the owner's two hands
		if _piece(current.get("owner", NO_ACTOR)) != main.walker:
			return [false]
		for slot: int in [main.SLOT_RIGHT_HAND, main.SLOT_LEFT_HAND]:
			var row: Variant = (main.equipped as Dictionary).get(slot)
			if row is Dictionary and _item_label(row, int(_num(a, 0, -1.0))):
				return [true]
		return [false])
	_h("PowerGetActorWeaponAverageDamage", func(a: Array) -> Array:  # (actor[, bonuses]): one blow's average
		var p := _piece(_arg(a, 0))
		if p == null:
			return [0.0]
		if p == main.walker:
			return [float(main.call("_weapon_hit"))]
		var blow: Dictionary = main.call("monster_blow", p, false)
		var sum := 0.0
		for k: String in blow:
			sum += float(blow[k])
		return [sum * float(main.call("_scalar", "damage"))])  # (the difficulty's: a monster's own damage has it)


## The hero's pet entry of `piece` (main.gd hero_pets; {} for none).
func _pet_entry(piece: Node3D) -> Dictionary:
	for e: Dictionary in main.hero_pets:
		if e["piece"] == piece:
			return e
	return piece.get_meta("let_go", {}) if piece != null else {}  # (PowerPlayerRemovePet)


const SUMMON_KIND := -1  # a script's summon before PowerPlayerAddPet makes it a pet of some type (ours)


## Summons, pets, powers started by a script (the clean-room description of the missing Hydra functions, D).
func _hydra_summons() -> void:
	# (actor, cursor, seconds, exact[, animation, level, copy, update, never sleep, -, by the player on failure, -, owner])
	_h("PowerSummonActorOnCursor", func(a: Array) -> Array:
		var c := _cursor(_arg(a, 1))
		var file := _actor_file(_arg(a, 0))
		if current.is_empty() or c.is_empty() or file.is_empty() or main.walk_map == null or main.walk_map.is_empty():
			return [NO_ACTOR]
		var owner_id := _num(a, 12, NO_ACTOR)
		if not _valid(owner_id):
			owner_id = float(current.get("owner", HERO))
		var owner := _piece(owner_id)
		var at: Vector3 = c["at"]
		if not _truth(a, 3):  # a free spot nearby
			at = main.walk_map.centre_of(main.walk_map.nearest_walkable(at, 20))
		var piece: Node3D = null
		if owner == main.walker:
			piece = main.call("spawn_hero_pet", owner, file, String(current["power"]), SUMMON_KIND, -1, _num(a, 2))
		elif owner != null:
			piece = main.call("spawn_monster", file, at)
			if piece != null:
				piece.set_meta("summoner", owner)
				if owner.has_meta("hero_pet"):  # a pet's summon: the hero's side
					piece.set_meta("hero_pet", SUMMON_KIND)
					piece.set_meta("pet_owner", main.walker)
				for m: String in ["team", "team_override"]:
					if owner.has_meta(m):
						piece.set_meta(m, owner.get_meta(m))
				if _num(a, 2) > 0.0:
					summons[piece] = _now() + _num(a, 2)
		if piece == null:
			return [NO_ACTOR]
		piece.position = at
		piece.rotation.z = float(c["facing"])
		return [_id(piece)])
	_h("PowerPlayerAddPet", func(a: Array) -> Array:  # (pet, pet type, most of it, player[, ignore fading, kept into rifts])
		var e := _pet_entry(_piece(_arg(a, 0)))
		if e.is_empty():
			return []
		if (e["piece"] as Node3D).has_meta("let_go"):  # let go before: a pet again
			(e["piece"] as Node3D).remove_meta("let_go")
			main.hero_pets.append(e)
		var kind := int(_num(a, 1, 10.0))
		var most := int(_num(a, 2))
		e["kind"] = kind
		e["max"] = most
		e["rift_kept"] = _truth(a, 5)
		(e["piece"] as Node3D).set_meta("hero_pet", kind)
		if most > 0:  # the type full: its oldest living one goes
			var same: Array = (main.hero_pets as Array).filter(func(o: Dictionary) -> bool:
				return int(o["kind"]) == kind and o != e)
			same.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return float(x["born"]) < float(y["born"]))
			while same.size() >= most:
				main.call("_dismiss_hero_pet", same.pop_front(), true)  # it dies
		var all: Array = (main.hero_pets as Array).filter(func(o: Dictionary) -> bool: return o != e)
		all.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return float(x["born"]) < float(y["born"]))
		all = all.filter(func(o: Dictionary) -> bool: return int(o["kind"]) != PET_COMPANION)
		while all.size() >= PETS_MOST:  # the players' cap: the oldest of the kind, else the oldest (no companion)
			var same_kind := all.filter(func(o: Dictionary) -> bool: return int(o["kind"]) == kind)
			var out: Dictionary = same_kind[0] if not same_kind.is_empty() else all[0]
			all.erase(out)
			main.call("_dismiss_hero_pet", out, true)
		var actor := String((e["piece"] as Node3D).get_meta("actor", ""))
		var g := _g()
		var group := int(g.call("sno_group", "Actor\\*.acr")) if g != null else -1
		var sno := float(int(g.call("sno_handle", group, actor.get_file().get_basename()))) if group >= 0 else -1.0
		for r: Dictionary in _listening(HERO, "OnPetAddEffect"):
			_buff_event(r, "OnPetAddEffect", [HERO, _arg(a, 0), float(kind), sno])
		return [])
	_h("PowerStartPower", func(a: Array) -> Array:  # (owner, target, power, ...): its new instance started
		if _cooling(_num(a, 0, NO_ACTOR), _power_ref(_arg(a, 2))):
			return [false]  # a power cooling down never starts
		return [_start_power(_num(a, 0, NO_ACTOR), _piece(_arg(a, 1)), Vector3(NAN, 0, 0), _power_ref(_arg(a, 2)))])
	_h("PowerStartPowerOnCursor", func(a: Array) -> Array:  # (owner, cursor, power, ...)
		var c := _cursor(_arg(a, 1))
		if c.is_empty() or _cooling(_num(a, 0, NO_ACTOR), _power_ref(_arg(a, 2))):
			return [false]
		return [_start_power(_num(a, 0, NO_ACTOR), null, c["at"] if not c.is_empty() else Vector3(NAN, 0, 0),
				_power_ref(_arg(a, 2)))])
	# (cursor, actor[, spacing 0..20]): a free spot for the power owner's size around the actor, the search
	# from `spacing` out; false (the cursor kept) off the walkable ground or with none found
	_h("PowerCursorSetToOpenLocationNearActor", func(a: Array) -> Array:
		var c := _cursor(_arg(a, 0))
		var at := _pos(_arg(a, 1))
		var owner := _piece(current.get("owner", NO_ACTOR))
		if current.is_empty() or owner == null or c.is_empty() or is_nan(at.x) or main.walk_map == null \
				or main.walk_map.is_empty() or not main.walk_map.is_open(main.walk_map.cell_of(at)):
			return [false]
		var size := float(main.call("_small_size", owner)) if owner != main.walker else 1.5
		var from := clampf(_num(a, 2), 0.0, 20.0)
		var turn := randf() * TAU
		for ring in 16:
			var r := from + float(ring) * 1.5
			for k in 8:
				var q := at + Vector3(cos(turn + k * TAU / 8.0), sin(turn + k * TAU / 8.0), 0.0) * r
				if r > 0.0 and not main.walk_map.is_open(main.walk_map.cell_of(q)):
					continue
				# taken by any body there: the hero, a pet, a foe, the actor itself (ours: the game's spawn search)
				var taken := _flat(main.walker.position, q) < size + 1.5 if main.walker != null else false
				for p: Node3D in main.world_actors:
					if taken:
						break
					if is_instance_valid(p) and p != owner and p.visible and not p.get_meta("dead", false) \
							and _flat(p.position, q) < size + float(main.call("_small_size", p)):
						taken = true
				if not taken:
					c["at"] = Vector3(q.x, q.y, main.walk_map.height_at(q))
					return [true]
		return [false])
	_h("ActorEnableAI", func(a: Array) -> Array:  # (actor, on): an actor with its AI off stands (main.gd)
		var p := _piece(_arg(a, 0))
		if p != null and p != main.walker:
			HydraMonsters.note_stilled(self, p, not _truth(a, 1))
			p.set_meta("ai_off", not _truth(a, 1))
		return [])
	_h("ActorFadeAndDelete", func(a: Array) -> Array:  # (actor, seconds): out of the game at once
		var id := _num(a, 0, NO_ACTOR)
		var p := _piece(id)
		if p != null and p != main.walker:
			var e := _pet_entry(p)
			if not e.is_empty():
				main.call("_dismiss_hero_pet", e, false)
			else:
				main.call("_take_out_piece", p)
		if projectiles.has(id):
			_drop(id)
		_proxy_gone(id, _num(a, 1))
		return [])
	_h("PowerActorSetHitPointsMax", func(a: Array) -> Array:  # (actor, most): its base, no healing
		var p := _piece(_arg(a, 0))
		if p != null and p != main.walker and _num(a, 1) > 0.0:
			var top := float(main.call("_life_top", p))
			var scale := float(p.get_meta("life_scale", 1.0))
			if top > 0.0:
				p.set_meta("life_scale", scale * _num(a, 1) / top)
				p.set_meta("life", minf(float(p.get_meta("life", top)), _num(a, 1)))
		return [])
	_h("PowerActorSetHitPoints", func(a: Array) -> Array:  # (actor, life) held at its most
		var p := _piece(_arg(a, 0))
		if p == main.walker:
			main.life = clampf(_num(a, 1), 0.0, float(main.life_max))
		elif p != null:
			p.set_meta("life", clampf(_num(a, 1), 0.0, float(main.call("_life_top", p))))
		return [])
	_h("PowerActorSetDamageAttributes", func(a: Array) -> Array:  # (actor, damage type, min, delta)
		# ours: a pet's blow stays the hero's weapon times its skill's share (main.gd _step_hero_pets); only
		# its damage kind is taken, when the script gives it some damage
		var e := _pet_entry(_piece(_arg(a, 0)))
		if not e.is_empty() and _num(a, 2) + _num(a, 3) > 0.0:
			e["damage"] = _kind(_arg(a, 1))
		return [])


## Whether `owner`'s `power` is cooling down (the hero's skill_ready; ours: the others keep none here).
func _cooling(owner: float, power: String) -> bool:
	return _piece(owner) == main.walker and float((main.skill_ready as Dictionary).get(power, 0.0)) > _now()


## Whether a power has a Death Portal Actor.
func opens(power: String) -> bool:
	if not opens_portal.has(power):
		opens_portal[power] = SkillsLib.sno_tag(_g(), power, 0xB0000) > 0
	return opens_portal[power]


## A power started by a script for `owner` (PowerStartPower): its script run at once (no animation, no
## cost: ours, as the game's free cast); false when it does not run here.
func _start_power(owner: float, target: Node3D, point: Vector3, power: String, marker := NO_ACTOR) -> bool:
	var who := _piece(owner)
	if power.is_empty() or who == null:
		return false
	if who != main.walker and opens(power):  # it opens a portal where it is cast
		main.call("_death_portal_opens", _g(), power, who)
		return true
	if not runs(power):  # one without a script: a foe's does what the game's built-in effects do
		return who != main.walker and bool(main.call("start_foe_power", who, power, target))
	var run: Dictionary = cast(power, target, point, marker) if who == main.walker else cast_by(power, who, target, point)
	if run.is_empty():
		return false
	if is_walk(power):  # a charge or leap: the hero walks it; another goes nowhere (ours) and arrives
		if who == main.walker:
			main.call("_special_walk", _g(), power, run, point if not is_nan(point.x) else (target.position if target != null else point))
		else:
			main.get_tree().create_timer(START_END).timeout.connect(func() -> void: walk_arrived(run))
		return true
	if not _non_animation(power):
		# ours: an animated power started by a script plays no animation here; its first enabled contact
		# comes at START_CONTACT, its end at START_END (the game: the owner's main action, its keyframes)
		_run_contacts(run, power)
	return true


## An item's power started on the hero, its contact and end told as _start_power tells them.
func start_whole(power: String, more := {}) -> void:
	var run := cast_by(power, main.walker, main.walker, main.walker.position, more)
	if not run.is_empty() and not _non_animation(power):
		_run_contacts(run, power)


func _run_contacts(run: Dictionary, power: String) -> void:
	var tree := main.get_tree()
	for n in 4:
		if contact_enabled(power, n):
			tree.create_timer(START_CONTACT).timeout.connect(func() -> void: contact(run, n))
			break
	tree.create_timer(START_END).timeout.connect(func() -> void: finish(run))


const ATTR_DROPS_NO_LOOT := 476
const START_CONTACT := 0.3
var heal_telling := false
var opens_portal := {}  # power -> whether it has a Death Portal Actor
const START_END := 0.6


## The generic monster powers' numbers (braki2 351): PowerGetMonsterFormulaValue(index) and
## PowerGetMonsterSNONameFormulaValue(index) read tag GENERIC_TAGS[index] of the caster's monster file
## ([tag, the tag table's default, the SNO group of a name: 4 AI state, 14 effect group, 1 actor,
## 32 rope, 0 a number]; d3sno cov_tags, monster section: the constant's name after GENERIC_ is the
## tag's after TAG_MONSTER_GENERIC_). The names the constant table lacked (GENERIC_MORE) follow each
## group's tag order (ours; 75 to 78 left empty).
const GENERIC_TAGS := [
	[0x20100, 1.0, 0], [0x20101, 1.0, 0], [0x20102, 0.0, 0], [0x20103, 1.0, 0], [0x20104, 1.0, 0],
	[0x20105, 0.0, 0], [0x20106, 1.0, 0], [0x20107, 100.0, 0], [0x20110, 1.0, 0], [0x20111, 1.0, 0],
	[0x20112, 0.0, 0], [0x20113, 1.0, 0], [0x20114, 1.0, 0], [0x20115, 0.0, 0], [0x20116, 1.0, 0],
	[0x20117, 100.0, 0], [0x20200, 0.0, 0], [0x20300, 0.0, 0], [0x20301, 1.0, 0], [0x20302, 0.0, 0],
	[0x20303, 1.0, 0], [0x20304, 1.0, 0], [0x20305, 0.0, 0], [0x20306, 0.0, 0], [0x20307, 0.0, 0],
	[0x20308, -1.0, 14], [0x20400, 0.0, 0], [0x20401, 1.0, 0], [0x20402, 0.0, 0], [0x20403, 1.0, 0],
	[0x20404, 1.0, 0], [0x20405, 0.0, 0], [0x20406, -1.0, 14], [0x20500, 0.0, 0], [0x20501, 0.0, 0],
	[0x20502, 1.0, 0], [0x20503, -1.0, 14], [0x20504, 0.0, 0], [0x20505, 0.0, 0], [0x20506, -1.0, 1],
	[0x20508, 12.0, 0], [0x20510, 0.0, 0], [0x20511, 0.0, 0], [0x20512, 1.0, 0], [0x20513, -1.0, 14],
	[0x20514, 0.0, 0], [0x20515, 0.0, 0], [0x20516, -1.0, 1], [0x20518, 12.0, 0], [0x20600, 0.0, 0],
	[0x20601, 0.0, 0], [0x20602, 1.0, 0], [0x20603, -1.0, 14], [0x20604, 0.0, 0], [0x20605, 0.0, 0],
	[0x20606, -1.0, 1], [0x20608, 12.0, 0], [0x20700, -1.0, 1], [0x20701, -1.0, 32], [0x20702, 1.0, 0],
	[0x20703, 1.0, 0], [0x20704, 0.0, 0], [0x20705, 0.0, 0], [0x20706, 0.0, 0], [0x20708, 0.0, 0],
	[0x20709, -1.0, 0], [0x20710, -1.0, 1], [0x20711, -1.0, 32], [0x20712, 1.0, 0], [0x20713, 1.0, 0],
	[0x20714, 0.0, 0], [0x20715, 0.0, 0], [0x20716, 0.0, 0], [0x20718, 0.0, 0], [0x20719, -1.0, 0],
	[-1, 0.0, 0], [-1, 0.0, 0], [-1, 0.0, 0], [-1, 0.0, 0], [0x20800, 0.0, 0], [0x20801, 0.0, 0],
	[0x20802, 1.0, 0], [0x20803, -1.0, 14], [0x20804, 0.0, 0], [0x20805, 0.0, 0], [0x20806, -1.0, 1],
	[0x20808, 1.0, 0], [0x20809, 0.0, 0], [0x2080a, 1.0, 0], [0x2080b, 0.0, 0], [0x2080c, 1.0, 0],
	[0x2080d, 0.0, 0], [0x2080e, 12.0, 0]
]
const GENERIC_MORE := {
	"GENERIC_PROJECTILE_COUNT_SECONDARY": 16, "GENERIC_PIE_BREATH_DAMAGE_TYPE": 26,
	"GENERIC_PIE_BREATH_DAMAGE_SCALAR": 27, "GENERIC_PIE_BREATH_ANGLE": 28, "GENERIC_PIE_BREATH_RADIUS": 29,
	"GENERIC_PIE_BREATH_PULSE_COUNT": 30, "GENERIC_PIE_BREATH_PULSE_INTERVAL": 31,
	"GENERIC_PIE_BREATH_EFFECT_GROUP": 32, "GENERIC_AOE_NOVA2_DAMAGE_TYPE": 41,
	"GENERIC_AOE_NOVA2_DAMAGE_SCALAR": 42, "GENERIC_AOE_NOVA2_RADIUS": 43, "GENERIC_AOE_NOVA2_EFFECT_GROUP": 44,
	"GENERIC_AOE_NOVA2_DOT_DAMAGE_SCALAR": 45, "GENERIC_AOE_NOVA2_DOT_DURATION": 46,
	"GENERIC_AOE_NOVA2_DOT_PROXY_ACTOR": 47, "GENERIC_AOE_NOVA2_MAX_CONCURRENT": 48,
	"GENERIC_SUMMON_MONSTER_TYPE": 57, "GENERIC_SUMMON_ROPE_EFFECT": 58, "GENERIC_SUMMON_MIN_COUNT": 59,
	"GENERIC_SUMMON_DELTA_COUNT": 60, "GENERIC_SUMMON_DURATION": 61, "GENERIC_SUMMON_MAX_TOTAL_SUMMONS": 62,
	"GENERIC_SUMMON_MAX_CONCURRENT_SUMMONS": 63, "GENERIC_SUMMON_KILL_SUMMONS_ON_DEATH": 64,
	"GENERIC_SUMMON_SPAWN_ANIM": 65, "GENERIC_SUMMON2_MONSTER_TYPE": 66, "GENERIC_SUMMON2_ROPE_EFFECT": 67,
	"GENERIC_SUMMON2_MIN_COUNT": 68, "GENERIC_SUMMON2_DELTA_COUNT": 69, "GENERIC_SUMMON2_DURATION": 70,
	"GENERIC_SUMMON2_MAX_TOTAL_SUMMONS": 71, "GENERIC_SUMMON2_MAX_CONCURRENT_SUMMONS": 72,
	"GENERIC_SUMMON2_KILL_SUMMONS_ON_DEATH": 73, "GENERIC_SUMMON2_SPAWN_ANIM": 74
}


## Monster file value GENERIC_TAGS[index] of the running power's caster: a number (a formula run at the
## monster level), or with `name` the SNO's name ("" none). A caster with no monster file (the hero)
## answers 0 / "".
func _monster_value(index: int, name: bool) -> Variant:
	var spec: Array = GENERIC_TAGS[index] if index >= 0 and index < GENERIC_TAGS.size() else [-1, 0.0, 0]
	var tags: Dictionary = main.call("monster_tags", _piece(current.get("owner", NO_ACTOR))) if not current.is_empty() else {}
	if int(spec[0]) < 0 or tags.is_empty():
		return "" if name else 0.0
	var v: Variant = tags.get(int(spec[0]), spec[1])
	if v is PackedByteArray:
		var g := _g()
		v = float((g.call("formula_run", v, {2: int(main.call("monster_level"))}, "", 0) as Dictionary).get("value", spec[1])) \
				if g != null and not (v as PackedByteArray).is_empty() else float(spec[1])
	if not name:
		return float(v)
	var handle := int(v)
	var g2 := _g()
	if handle == -1 or handle == 0 or int(spec[2]) == 0 or g2 == null:
		return ""
	return String(g2.call("sno_name", int(spec[2]), handle))


func _build_hydra() -> void:
	for k: String in CONSTANTS:
		hydra.set_value(k, float(CONSTANTS[k]))
	for k: String in GENERIC_MORE:
		hydra.set_value(k, float(GENERIC_MORE[k]))
	hydra.fallback = func(k: Variant) -> Variant:
		var name := str(k)
		return func(_a: Array) -> Array:
			_note("Hydra.%s: not done" % name)
			return [null]
	_hydra_game()
	_hydra_power()
	_hydra_actors()
	_hydra_cursors()
	_hydra_areas()
	_hydra_payloads()
	_hydra_projectiles()
	_hydra_summons()
	_hydra_items_beams()
	_hydra_rest()
	_hydra_last()
	_hydra_buffs()
	_hydra_buff_events()
	_hydra_looks()
	HydraItems.install(self)
	HydraMonsters.install(self)  # the rest of what the monsters' powers call


## The game, time and chance.
func _hydra_game() -> void:
	_h("Wait", func(a: Array) -> Variant: return Lua.Suspend.new("", _num(a, 0)))
	_h("GetRandomFloat", func(a: Array) -> Array:
		return [randf_range(_num(a, 0, 0.0), _num(a, 1, 1.0)) if a.size() >= 2 else randf()])
	_h("GetRandomInt", func(a: Array) -> Array:
		var lo := int(_num(a, 0))
		var hi := int(_num(a, 1, float(lo)))
		return [float(randi_range(mini(lo, hi), maxi(lo, hi)))])
	_h("GameIsConsole", func(_a: Array) -> Array: return [true])
	# the game's and the player's flags and the messages: as the world's scripts have them (scripting.gd)
	for name: String in ["GameFlagIsSet", "GameFlagSet", "PlayerFlagIsSet", "PlayerFlagSet", "PlayerSetDungeonLoreFlagGet",
			"PlayerSetDungeonLoreFlagSet", "DisplayGameMessage", "QuestStepIsCurrent"]:
		_h(name, func(a: Array) -> Array:
			var fn: Variant = main.scripting.get("hydra").get_value(name) if main.scripting != null else null
			var said: Variant = (fn as Callable).call(a) if fn is Callable else null
			return said if said is Array else [false] if name.ends_with("Set") and name.contains("Is") else [])
	_h("TimeGetGameTime", func(_a: Array) -> Array: return [floorf(_now() * 60.0)])
	_h("GetSetDungeonOwner", func(_a: Array) -> Array: return [HERO if bool(main.call("_in_set_dungeon")) else NO_ACTOR])
	_h("GameIsOpenWorld", func(_a: Array) -> Array: return [bool(main.get("adventure_mode"))])
	_h("ActorScaleHPAndDamageToTieredRiftLevel", func(a: Array) -> Array:  # (actor, level)
		var p := _piece(_arg(a, 0))
		if p != null and p != main.walker:
			main.call("scale_to_rift", p, int(_num(a, 1)))
		return [])
	_h("ActorGetMonsterFamily", func(a: Array) -> Array:  # its monster file's race (our reading)
		var p := _piece(_arg(a, 0))
		return [float((main.spell_effects.call("_monster_file", p) as Dictionary).get("race", -1)) if p != null and p != main.walker else -1.0])
	_h("TableContains", func(a: Array) -> Array:  # (table, value)
		var t: Variant = _arg(a, 0)
		return [t is Lua.LuaTable and (t as Lua.LuaTable).hash.values().has(_arg(a, 1))])
	_h("AchievementSendEvent", func(a: Array) -> Array:
		main.call("achieve_scripted", a)
		return [])
	for ref: String in ["ReferencePower", "ReferenceActor", "ReferenceEffectGroup", "ReferenceRope", "ReferenceMonster"]:
		_h(ref, func(a: Array) -> Array: return [_arg(a, 0)])


## The running power: its owner, numbers, runes, stored values, tracked actors, cooldown.
func _hydra_power() -> void:
	_h("PowerGetOwner", func(_a: Array) -> Array: return [float(current.get("owner", HERO))])
	_h("PowerGetTargetActor", func(_a: Array) -> Array:
		var t := float(current.get("target", NO_ACTOR))
		return [t if _valid(t) else NO_ACTOR])
	_h("PowerGetFormulaValue", func(a: Array) -> Array: return [_formula(int(_num(a, 0)))])
	_h("PowerGetMonsterFormulaValue", func(a: Array) -> Array: return [_monster_value(int(_num(a, 0, -1.0)), false)])
	_h("PowerGetMonsterSNONameFormulaValue", func(a: Array) -> Array: return [_monster_value(int(_num(a, 0, -1.0)), true)])
	_h("PowerGetRuneLevelForRuneType", func(a: Array) -> Array:
		var rune := int(SkillsLib.runes.get(String(current.get("power", "")), -1))
		return [1.0 if rune >= 0 and rune == int(_num(a, 0, -1.0)) else 0.0])
	_h("PowerGetLevel", func(_a: Array) -> Array: return [1.0])
	_h("PowerGetCasterLevel", func(_a: Array) -> Array: return [float(main.hero_level)])
	_h("PowerGetSNO", func(_a: Array) -> Array: return [float(current.get("handle", -1))])
	_h("PowerGetID", func(_a: Array) -> Array: return [float(current.get("id", 0))])
	_h("PowerInstanceIsValid", func(a: Array) -> Array:
		var id := int(_num(a, 0))
		return [instances.has(id) and _instance_lives(instances[id]) or paid.values().any(func(e: Array) -> bool: return int(e[0]) == id)])
	_h("PowerInstanceSetDamagePercentBonus", func(a: Array) -> Array:  # (instance id, share): all it deals raised by it
		var id := int(_num(a, 0))
		if instances.has(id):
			(instances[id] as Dictionary)["damage_bonus"] = _num(a, 1)
		for e: Array in paid.values():
			if int(e[0]) == id:
				e[1] = _num(a, 1)
		return [])
	_h("PowerGetNameFromID", func(a: Array) -> Array:
		var inst: Dictionary = instances.get(int(_num(a, 0)), {})
		return [String(inst.get("power", "")).get_file().get_basename() if not inst.is_empty() else ""])
	_h("PowerSNOFromName", func(a: Array) -> Array: return [_handle_of(String(_arg(a, 0)))] if _arg(a, 0) is String else [_arg(a, 0)])
	_h("PowerGetRuneTypeFromID", func(a: Array) -> Array:  # (instance id): its rune 0..4 (A..E), -1 none
		# (every script of the game asks for -1: Acid Cloud, Hex, Epiphany; RUNE_TYPE_NONE is never compared)
		var inst: Dictionary = instances.get(int(_num(a, 0, -1.0)), {})
		if inst.is_empty():
			return [-1.0]
		var rune := int(SkillsLib.runes.get(String(inst.get("runes_of", inst["power"])), -1))
		return [float(rune) if rune >= 0 and rune <= 4 else -1.0])
	_h("PowerIsComboPower", func(a: Array) -> Array:  # (power handle)
		var power := _power_ref(_arg(a, 0))
		return [not power.is_empty() and SkillsLib.combo_stages(_g(), power) > 0])
	_h("PowerGetComboLevel", func(a: Array) -> Array:  # (instance id; a bad one the running): its strike 0, 1, 2
		var inst: Dictionary = instances.get(int(_num(a, 0, -1.0)), current)
		var power := String(inst.get("power", ""))
		if power.is_empty() or not inst.has("combo"):
			var stages := SkillsLib.combo_stages(_g(), power) if not power.is_empty() else 0
			if stages <= 0:
				return [0.0]
			# the stage main.gd _cast played (combo_stage holds the next)
			inst["combo"] = posmod(int((main.combo_stage.get(power, [1, 0.0]) as Array)[0]) - 1, stages)
		return [float(inst["combo"])])
	_h("PowerIsAutoCastInstance", func(_a: Array) -> Array: return [false])
	_h("PowerDoFirstTimeCosts", func(_a: Array) -> Array: return [true])  # main.gd _cast paid them
	_h("PowerDoHealthCostsForTargets", func(a: Array) -> Array:  # (targets): the power's Health Cost Per Target
		# (main.gd pay_health_per_target, braki2 111); ours: true when life paid for every one
		var n := int(_num(a, 0, 1.0))
		return [int(main.call("pay_health_per_target", String(current.get("power", "")), n)) >= n])
	_h("PowerUpdateSnapshotAttributes", func(_a: Array) -> Array: return [])
	_h("PowerSetStoredInt", func(a: Array) -> Array:
		if not current.is_empty():
			var stored: Dictionary = current["stored"]
			stored[Lua.to_text(_arg(a, 0))] = _arg(a, 1)
		return [])
	_h("PowerGetStoredInt", func(a: Array) -> Array:
		return [current.get("stored", {}).get(Lua.to_text(_arg(a, 0)), 0.0)])
	hydra.set_value("PowerSetStoredFloat", hydra.get_value("PowerSetStoredInt"))
	hydra.set_value("PowerGetStoredFloat", hydra.get_value("PowerGetStoredInt"))
	_h("PowerSetTargetsEnemies", func(a: Array) -> Array:
		if not current.is_empty():
			current["enemies"] = _truth(a, 0)
		return [])
	_h("PowerSetTargetsAllies", func(a: Array) -> Array:
		if not current.is_empty():
			current["allies"] = _truth(a, 0)
		return [])
	_h("PowerSetTargetsWreckables", func(a: Array) -> Array:
		if not current.is_empty():
			current["wreckables"] = _truth(a, 0)
		return [])
	_h("PowerAddTrackedActor", func(a: Array) -> Array:
		if not current.is_empty() and not (current["tracked"] as Array).has(_arg(a, 0)):
			(current["tracked"] as Array).append(_arg(a, 0))
		return [])
	_h("PowerIsTrackedActor", func(a: Array) -> Array: return [(current.get("tracked", []) as Array).has(_arg(a, 0))])
	_h("PowerRemoveTrackedActor", func(a: Array) -> Array:
		(current.get("tracked", []) as Array).erase(_arg(a, 0))
		return [])
	_h("PowerClearTrackedActors", func(_a: Array) -> Array:
		(current.get("tracked", []) as Array).clear()
		return [])
	_h("PowerGetTrackedActors", func(_a: Array) -> Array: return [_list(current.get("tracked", []))])
	_h("PowerSetCooldown", func(a: Array) -> Array:  # (seconds, flag): the running power's
		var power := String(current.get("power", ""))
		if not power.is_empty():
			main.skill_ready[power] = _now() + _num(a, 0)
			main.skill_cooldown[power] = _num(a, 0)
		return [])
	_h("PowerReduceCooldown", func(a: Array) -> Array:  # (actor, power, seconds)
		var power := _power_ref(_arg(a, 1))
		if main.skill_ready.has(power):
			main.skill_ready[power] = float(main.skill_ready[power]) - _num(a, 2)
		return [])
	_h("PowerGetRemainingCooldown", func(a: Array) -> Array:  # (actor, power)
		return [maxf(0.0, float(main.skill_ready.get(_power_ref(_arg(a, 1)), 0.0)) - _now())])
	_h("PowerGetOwnerWeaponAverageDamage", func(_a: Array) -> Array: return [float(main.call("_weapon_hit"))])
	_h("PowerGetOwnerWeaponDPS", func(_a: Array) -> Array:
		return [float(main.call("_weapon_hit")) * float(main.call("attacks_per_second"))])
	_h("PowerGetOwnerAttacksPerSecondTotal", func(_a: Array) -> Array: return [float(main.call("attacks_per_second"))])
	_h("PowerGetOwnerWeaponRange", func(_a: Array) -> Array: return [MELEE_REACH])
	_h("PowerPlayerGetPets", func(a: Array) -> Array:  # (player[, pet type]): the hero's pets (main.gd hero_pets_of)
		var kind: Variant = _arg(a, 1)
		var ids := []
		for piece: Node3D in main.call("hero_pets_of", int(kind) if kind is float else -2):
			ids.append(_id(piece))
		return [_list(ids)])
	_h("PowerPlayerIsDualWielding", func(_a: Array) -> Array: return [bool(main.call("dual_wielding"))])  # braki2 113
	_h("PowerSwitchDualWieldHand", func(_a: Array) -> Array:  # ([actor]): the hero's current hand flipped
		main.call("switch_hand", String(current.get("power", "")))  # (main.gd switch_hand: only an affected power, braki2 113, 217)
		return [])


## The hero's class row of CLASSES ([] for none).
func _class_row() -> Array:
	return CLASSES.get(SkillsLib.class_word(String(main.player_choice)), [])


## Actors: life, resource, place, kind.
func _hydra_actors() -> void:
	_h("PlayerGetClass", func(a: Array) -> Array:
		var row := _class_row()
		return [String(row[0]) if _num(a, 0, NO_ACTOR) == HERO and not row.is_empty() else ""])
	_h("PlayerGetClassEnum", func(a: Array) -> Array:
		var row := _class_row()
		return [float(row[1]) if _num(a, 0, NO_ACTOR) == HERO and not row.is_empty() else -1.0])
	_h("ActorIsGhost", func(_a: Array) -> Array: return [false])
	_h("ActorHasItemByName", func(a: Array) -> Array:  # (actor, item name, flag, flag): worn, or in the cube (ours)
		if _num(a, 0, NO_ACTOR) != HERO or main.loot == null:
			return [false]
		var by: Dictionary = main.loot.get("by_gbid")
		var want := Lua.to_text(_arg(a, 1)).to_lower()
		var gbids: Array = []
		for it: Dictionary in (main.equipped as Dictionary).values():
			gbids.append(int(it.get("gbid", 0)))
		if _truth(a, 3):
			gbids.append_array(main.current_hero.get("cube_slots", []))
		return [gbids.any(func(gb: Variant) -> bool:
			return String((by.get(int(gb), {}) as Dictionary).get("name", "")).to_lower() == want)])
	_h("PowerIsAssigned", func(a: Array) -> Array:  # (power, actor): on the skill bar or a chosen passive
		var power := _power_ref(_arg(a, 0))
		return [_num(a, 1, NO_ACTOR) == HERO and ((main.call("own_skills") as Array).has(power) or passives.has(power))])
	_h("ActorIsValid", func(a: Array) -> Array: return [_valid(_arg(a, 0))])
	_h("ActorIsAlive", func(a: Array) -> Array: return [_alive(_arg(a, 0))])
	_h("ActorsInSameWorld", func(a: Array) -> Array: return [_valid(_arg(a, 0)) and _valid(_arg(a, 1))])
	_h("IsPlayer", func(a: Array) -> Array: return [_num(a, 0, NO_ACTOR) == HERO])
	_h("ActorIsPet", func(_a: Array) -> Array: return [false])
	_h("ActorIsHireling", func(_a: Array) -> Array: return [false])
	_h("ActorGetPetOwner", func(a: Array) -> Array:  # a hero's pet or summon: the hero
		var p := _piece(_arg(a, 0))
		return [HERO if p != null and p.has_meta("hero_pet") else NO_ACTOR])
	_h("ActorIsGizmo", func(a: Array) -> Array:
		var p := _piece(_arg(a, 0))
		return [p != null and p != main.walker and int((_g().call("actor_info", String(p.get_meta("actor", ""))) as Dictionary).get("type", 0)) == int(main.ACTOR_GIZMO)])
	_h("ActorIsElite", func(a: Array) -> Array:
		var p := _piece(_arg(a, 0))
		return [p != null and p != main.walker and not String(main.call("_rank", p)).is_empty()])
	_h("ActorGetTeam", func(a: Array) -> Array:
		var p := _piece(_arg(a, 0))
		return [TEAM_PLAYER if _num(a, 0, NO_ACTOR) == HERO or (p != null and p.has_meta("hero_pet")) else TEAM_MONSTER])
	_h("IsWreckableObject", func(a: Array) -> Array: 
		var p := _piece(_arg(a, 0))
		return [_is_thing(p) or (p != null and p == smashing)])
	_h("ActorIsKnockbackable", func(a: Array) -> Array: return [_is_foe(_piece(_arg(a, 0)))])
	_h("ActorGetGender", func(a: Array) -> Array:
		return ["F" if _num(a, 0, NO_ACTOR) == HERO and bool(main.call("_hero_female")) else "M"])
	_h("PlayerGetGender", func(_a: Array) -> Array: return ["F" if bool(main.call("_hero_female")) else "M"])
	_h("ActorGetRadius", func(a: Array) -> Array:
		var p := _piece(_arg(a, 0))
		return [float(main.call("_size", p)) if p != null and p != main.walker else 1.0])
	_h("ActorGetSNOName", func(a: Array) -> Array:
		var p := _piece(_arg(a, 0))
		if p == main.walker and p != null:
			return [String(main.player_choice).get_file().get_basename()]
		return [String(p.get_meta("actor", "")).get_file().get_basename() if p != null else ""])
	_h("ActorDistanceBetweenActors", func(a: Array) -> Array: return [_flat(_pos(_arg(a, 0)), _pos(_arg(a, 1)))])
	_h("ActorDistanceSquaredBetweenActors", func(a: Array) -> Array:
		var d := _flat(_pos(_arg(a, 0)), _pos(_arg(a, 1)))
		return [d * d])
	_h("ActorGetHitPoints", func(a: Array) -> Array: return [_life(_arg(a, 0))[0]])
	_h("ActorGetHitPointsMax", func(a: Array) -> Array: return [_life(_arg(a, 0))[1]])
	_h("ActorGetHitPointsPercent", func(a: Array) -> Array:
		var l := _life(_arg(a, 0))
		return [l[0] / l[1] if l[1] > 0.0 else 0.0])
	hydra.set_value("PowerActorGetHitPoints", hydra.get_value("ActorGetHitPoints"))
	hydra.set_value("PowerActorGetHitPointsMax", hydra.get_value("ActorGetHitPointsMax"))
	hydra.set_value("PowerActorGetHitPointsPercent", hydra.get_value("ActorGetHitPointsPercent"))
	_h("PowerActorSetHitPointsPercent", func(a: Array) -> Array:
		var p := _piece(_arg(a, 0))
		if p == main.walker and p != null:
			main.life = clampf(_num(a, 1), 0.0, 1.0) * float(main.life_max)
		elif p != null:
			p.set_meta("life", clampf(_num(a, 1), 0.0, 1.0) * float(main.call("_life_top", p)))
		return [])
	_h("ActorSetAttribute", func(a: Array) -> Array:  # (actor, value, attribute[, param])
		var id := _num(a, 0, NO_ACTOR)
		var value := _num(a, 1)
		match int(_num(a, 2, -1.0)):
			115:  # Hitpoints_Cur
				var p := _piece(id)
				if p == main.walker:
					main.life = clampf(value, 0.0, float(main.life_max))
				elif p != null:
					p.set_meta("life", value)
			150:  # Resource_Cur
				if id == HERO:
					main.resource = maxf(0.0, value)
			1381:  # Damage_Bonus_From_Nephalem_Glory
				if id == HERO:
					main.glory_damage = value
			ATTR_DROPS_NO_LOOT, 477:  # 477 Grants_No_XP
				var p := _piece(id)
				if p != null and p != main.walker:
					p.set_meta("drops_no_loot" if int(_num(a, 2)) == ATTR_DROPS_NO_LOOT else "grants_no_xp", value != 0.0)
		return [])  # ours: other attributes are not kept per actor
	_h("PowerRemoveNegativeBuffs", func(a: Array) -> Array:  # (actor): free of its controls, its harmful buffs gone
		var id := _num(a, 0, NO_ACTOR)
		var p := _piece(id)
		if p == null:
			return []
		if p == main.walker:
			main.hero_stunned_until = 0.0
			main.hero_frozen_until = 0.0
			main.hero_rooted_until = 0.0
			main.hero_chill_until = 0.0
			main.hero_chilled_until = 0.0
		else:
			for m: String in ["stunned_until", "frozen_until", "rooted_until", "feared_until", "chill_until", "chilled_until", "charmed_until", "taunt_until"]:
				if p.has_meta(m):
					p.set_meta(m, -INF)
		var g := _g()
		for key: String in live.keys():
			for r: Dictionary in (live.get(key, []) as Array).duplicate():
				var n := int(r["n"])
				if float(r["holder"]) == id and SkillsLib.int_tag(g, String(r["inst"]["power"]),
						BUFF_EFFECT_TAG + (n / 10) * 0x10 + n % 10 + BUFF_HARMFUL_OFFSET, 0) == 1:
					_remove_record(r, 0, true)
		return [])
	# simple actor questions and changes, read from their names (ours: not in the clean-room description)
	_h("ActorHeal", func(a: Array) -> Array:  # (actor, amount)
		var p := _piece(_arg(a, 0))
		if p == main.walker:
			main.call("heal_hero", _num(a, 1))
		elif p != null and not p.get_meta("dead", false):
			var top := float(main.call("_life_top", p))
			p.set_meta("life", minf(float(p.get_meta("life", top)) + _num(a, 1), top))
		return [])
	_h("ActorIsHidden", func(a: Array) -> Array:
		var p := _piece(_arg(a, 0))
		return [p != null and not p.visible])
	_h("ActorIsStunned", func(a: Array) -> Array:
		var p := _piece(_arg(a, 0))
		if p == main.walker:
			return [float(main.hero_stunned_until) > _now()]
		return [p != null and float(p.get_meta("stunned_until", -INF)) > _now()])
	_h("ActorGetSNO", func(a: Array) -> Array:  # (actor): its actor SNO handle (-1 none)
		var p := _piece(_arg(a, 0))
		var g := _g()
		if p == null or g == null or not p.has_meta("actor"):
			return [-1.0]
		var group := int(g.call("sno_group", "Actor\\*.acr"))
		return [float(int(g.call("sno_handle", group, String(p.get_meta("actor")).get_file().get_basename())))])
	_h("ActorGetNameFromSNO", func(a: Array) -> Array:  # (actor SNO handle): its name
		var g := _g()
		var group := int(g.call("sno_group", "Actor\\*.acr")) if g != null else -1
		return [String(g.call("sno_name", group, int(_num(a, 0, -1.0)))) if group >= 0 else ""])
	_h("PowerRemoveCCBuffs", func(a: Array) -> Array:  # (actor[, hard controls only]): free of its controls
		var p := _piece(_arg(a, 0))
		var hard := _truth(a, 1)
		if p == main.walker:
			main.hero_stunned_until = 0.0
			main.hero_frozen_until = 0.0
			main.hero_rooted_until = 0.0
			if not hard:
				main.hero_chill_until = 0.0
				main.hero_chilled_until = 0.0
		elif p != null:
			for m: String in (["stunned_until", "frozen_until", "rooted_until", "feared_until", "charmed_until", "taunt_until"] if hard
					else ["stunned_until", "frozen_until", "rooted_until", "feared_until", "chill_until", "chilled_until", "charmed_until", "taunt_until"]):
				if p.has_meta(m):
					p.set_meta(m, -INF)
		return [])
	_h("ActorSpecialDeathEnable", func(a: Array) -> Array:  # (actor, on): it dies its special death (main.gd _death_pair)
		var p := _piece(_arg(a, 0))
		if p != null:
			p.set_meta("special_death", _truth(a, 1))
		return [])
	_h("PowerGetProcScalarFromID", func(_a: Array) -> Array: return [1.0])  # ours: always whole (which power's, by a number, is not read)
	# accepted, nothing changes here (ours): pets' proc scalars and dismissal, AI states,
	# a forced target
	for flag: String in ["PowerPlayerSetPetProcScalar", "PowerPlayerSetPetCanBeDismissed",
			"PowerBuffAddForcedTarget"]:
		_h(flag, func(_a: Array) -> Array: return [])
	_h("PowerBuffAddAIStateMerge", func(a: Array) -> Array:  # (n, AI state): merged onto its holders while on (braki2 350)
		var state := _ai_state_ref(_arg(a, 1))
		var list: Array = _template(current, _index(_arg(a, 0)))["ai"]
		if not state.is_empty() and not list.has(state):
			list.append(state)
		return [])
	_h("ActorRemoveStaggeredDamage", func(_a: Array) -> Array: return [])  # the engine staggers no damage
	_h("PowerActorGetCritChance", func(a: Array) -> Array:  # (actor): 0..1
		if _num(a, 0, NO_ACTOR) != HERO:
			return [0.0]
		var gear: Dictionary = main.call("gear_stats") if main.has_method("gear_stats") else {}
		var st: Dictionary = main.hero_stats
		return [clampf(minf(float(st.get("crit_chance", 0.0)) + float(gear.get("crit_chance", 0.0)),
				float(st.get("crit_cap", 1.0))), 0.0, 1.0)])
	_h("PowerGetVerticalDistanceOfContactOffset", func(a: Array) -> Array:  # (contact 0..3)
		var n := int(_num(a, 0, -1.0))
		return [CONTACT_HEIGHT if n >= 0 and n <= 3 and _valid(current.get("owner", NO_ACTOR)) else 0.0])
	_h("EventSend", func(a: Array) -> Array:  # (name, actor, value): the world's scripts and quests hear it
		if main.scripting != null and _arg(a, 0) != null:  # (HulkOut_Cain_is_Hit: Maghda's blow at Cain)
			var about: Variant = _script_id(_arg(a, 1))
			main.scripting.call("user_event", Lua.to_text(_arg(a, 0)), float(about) if about != null else HERO if _num(a, 1, NO_ACTOR) == HERO else -1.0,
					[], float(int(_num(a, 2))))
		return [])
	_h("ActorGetAttribute", func(a: Array) -> Array: return [_attribute(_arg(a, 0), int(_num(a, 1, -1.0)), _arg(a, 2))])
	_h("PowerActorHeal", func(a: Array) -> Array:
		var who := _piece(_arg(a, 0))
		if _num(a, 0, NO_ACTOR) == HERO:
			main.call("heal_hero", _num(a, 1))
			if not heal_telling and float(current.get("owner", NO_ACTOR)) == HERO and not bool(current.get("item", false)):
				heal_telling = true  # (a listener that heals tells no one: no end to it else)
				for r: Dictionary in _listening(HERO, "OnHealFromSkillEffect"):  # (healed, by whom, how much, the power)
					_buff_event(r, "OnHealFromSkillEffect", [HERO, HERO, _num(a, 1), float(current.get("handle", -1))])
				heal_telling = false
		elif who != null and not who.get_meta("dead", false):  # a monster (an affix power's: Vampiric)
			var top := float(main.call("_life_top", who))
			who.set_meta("life", minf(top, float(who.get_meta("life", top)) + maxf(_num(a, 1), 0.0)))
		return [])
	_h("PowerActorAddResource", func(a: Array) -> Array:  # through main.gd gain_resource (its gain bonus, braki2 110)
		if _num(a, 0, NO_ACTOR) == HERO:
			main.call("gain_resource", _num(a, 1))
		return [])
	hydra.set_value("ActorAddResource", hydra.get_value("PowerActorAddResource"))
	_h("PowerActorSpendResource", func(a: Array) -> Array:
		if _num(a, 0, NO_ACTOR) == HERO:
			main.resource = maxf(0.0, float(main.resource) - _num(a, 1))
		return [])
	_h("PowerDamageActor", func(a: Array) -> Array:  # (actor, amount): life lost as it is
		var p := _piece(_arg(a, 0))
		if p == main.walker and p != null:
			main.call("drain_life", _num(a, 1))
		elif _is_foe(p):
			main.call("hurt_foe", p, _num(a, 1), true, "", true)
		return [])
	_h("ActorKill", func(a: Array) -> Array:
		if beams.has(_num(a, 0, NO_ACTOR)):
			_end_beam(_num(a, 0, NO_ACTOR))
		_proxy_gone(_num(a, 0, NO_ACTOR))
		var p := _piece(_arg(a, 0))
		var pet := _pet_entry(p)
		if not pet.is_empty():
			main.call("_dismiss_hero_pet", pet, true)
		elif _is_foe(p):
			main.call("kill_foe", p, true, true)
		return [])
	hydra.set_value("PowerActorKill", hydra.get_value("ActorKill"))
	_h("ActorDelete", func(a: Array) -> Array:
		if projectiles.has(_num(a, 0, NO_ACTOR)):
			_drop(_num(a, 0, NO_ACTOR))  # a projectile taken away: no impact (ours)
		if beams.has(_num(a, 0, NO_ACTOR)):
			_end_beam(_num(a, 0, NO_ACTOR))
		_proxy_gone(_num(a, 0, NO_ACTOR))
		var p := _piece(_arg(a, 0))
		if p != null and p.has_meta("let_go"):
			main.call("_dismiss_hero_pet", _pet_entry(p), false)
		elif p != null and p != main.walker and p != main.follower_piece and p.get_meta("creature", false) \
				and not p.has_meta("hero_pet"):  # seen or not (ours: a pet of the hero's still goes by its own time)
			main.call("delete_foe", p)
		return [])
	_h("PowerCreateProxyActorOnCursor", func(a: Array) -> Array:  # (actor name, cursor, seconds, flag)
		var c := _cursor(_arg(a, 1))
		if c.is_empty():
			return [NO_ACTOR]
		var id := next_actor
		next_actor += 1.0
		var life := _num(a, 2, 1.0)  # 0: until its script (or a new world) takes it away
		proxies[id] = {"at": c["at"], "facing": c["facing"], "until": _now() + life if life > 0.0 else INF,
				"node": _proxy_node(_actor_file(_arg(a, 0)), c["at"], float(c["facing"]))}
		return [id])
	_h("PowerTeleportActorToCursor", func(a: Array) -> Array:  # (actor, cursor, ...)
		var c := _cursor(_arg(a, 1))
		var p := _piece(_arg(a, 0))
		if p == null and not c.is_empty() and proxies.has(_num(a, 0, NO_ACTOR)):
			var proxy: Dictionary = proxies[_num(a, 0, NO_ACTOR)]
			proxy["at"] = c["at"]
			if is_instance_valid(proxy.get("node")):
				(proxy["node"] as Node3D).position = c["at"]
		if c.is_empty() or p == null:
			return []
		var to: Vector3 = c["at"]
		if main.walk_map != null:
			var spot: Vector3 = main.walk_map.centre_of(main.walk_map.nearest_walkable(to, 8))
			if not is_nan(spot.x):
				to = Vector3(spot.x, spot.y, to.z if is_nan(spot.z) else spot.z)
		if p == main.walker:
			main.call("_leap", to, 0.1)
		else:
			p.position = to
			main.set("actor_cells_at", -1000000)  # its cell is another now
		return [])


## [life, its maximum] of an actor.
func _life(id: Variant) -> Array:
	var p := _piece(id)
	if p == null:
		return [0.0, 0.0]
	if p == main.walker:
		return [float(main.life), float(main.life_max)]
	var top := float(main.call("_life_top", p))
	return [float(p.get_meta("life", top)), top]


func _attribute(id: Variant, attr: int, param: Variant) -> float:
	match attr:
		115:  # Hitpoints_Cur
			return _life(id)[0]
		150:  # Resource_Cur
			return float(main.resource) if float(_num([id], 0, NO_ACTOR)) == HERO else 0.0
		201:  # Attacks_Per_Second_Total
			return float(main.call("attacks_per_second")) if float(_num([id], 0, NO_ACTOR)) == HERO else 1.0
		185:  # Movement_Scalar_Total
			return float(main.call("movement_scalar")) if float(_num([id], 0, NO_ACTOR)) == HERO else 1.0
		ATTR_ITEM_POWER_PASSIVE:  # the item power's value: the worn power's (the running instance's)
			var handle := int(_num([param], 0, -1.0))
			for inst: Dictionary in passives.values():
				if int(inst["handle"]) == handle:
					return float(inst["value"])
			return 0.0
	return 0.0


## Cursors: points with a facing (radians, as the pieces' rotation.z), made and moved by the script.
func _hydra_cursors() -> void:
	_h("PowerCreateCursor", func(_a: Array) -> Array:
		if current.is_empty():
			return [0.0]
		var owner: float = current["owner"]
		(current["cursors"] as Array).append({"at": _pos(owner), "facing": _facing(owner)})
		return [float((current["cursors"] as Array).size())])
	_h("PowerCursorDeleteLastCreated", func(_a: Array) -> Array: return [])  # numbers stay valid: kept
	_h("PowerCursorSetToActor", func(a: Array) -> Array:
		var c := _cursor(_arg(a, 0))
		if not c.is_empty() and _valid(_arg(a, 1)):
			c["at"] = _pos(_arg(a, 1))
			c["facing"] = _facing(_arg(a, 1))
			var p := _piece(_arg(a, 1))
			if (p == null or (p != main.walker and not bool(p.get_meta("creature", false)))) and _script_id(_arg(a, 1)) != null:
				c["placed"] = c["at"]  # a place of the world's own (a gate's far side), whatever ground it lies on
		return [])
	_h("PowerCursorSetToCastTarget", func(a: Array) -> Array:
		var c := _cursor(_arg(a, 0))
		if not c.is_empty():
			var at := _cast_point()
			var from := _owner_pos()
			c["at"] = at
			if _flat(at, from) > 0.01:
				c["facing"] = atan2(at.y - from.y, at.x - from.x)
		return [])
	hydra.set_value("PowerCursorSetToProjectileCastTarget", hydra.get_value("PowerCursorSetToCastTarget"))
	_h("PowerCursorSetToPowerSource", func(a: Array) -> Array:
		var c := _cursor(_arg(a, 0))
		if not c.is_empty():
			c["at"] = _owner_pos()
			c["facing"] = _facing(current["owner"])
		return [])
	_h("PowerCursorSetToContactOffset", func(a: Array) -> Array:  # ours: half a blow ahead of the owner
		var c := _cursor(_arg(a, 0))
		if not c.is_empty():
			var f := _facing(current["owner"])
			c["at"] = _owner_pos() + Vector3(cos(f), sin(f), 0.0) * MELEE_REACH * 0.5
			c["facing"] = f
		return [])
	_h("PowerCursorSetToCursor", func(a: Array) -> Array:
		var c := _cursor(_arg(a, 0))
		var o := _cursor(_arg(a, 1))
		if not c.is_empty() and not o.is_empty():
			c["at"] = o["at"]
			c["facing"] = o["facing"]
		return [])
	_h("PowerCursorSetToOpenLocationNearCursor", func(a: Array) -> Array:
		var c := _cursor(_arg(a, 0))
		var o := _cursor(_arg(a, 1))
		if c.is_empty() or o.is_empty():
			return [false]
		# ground its owner can stand on and get to (a retreat past the wall behind it lands before the
		# wall); none near: the cursor stays and it fails, as PowerCursorSetToOpenLocationNearActor
		var at: Vector3 = o["at"]
		var ground: Object = main.walk_map
		if ground != null and not bool(ground.call("is_empty")):
			var from := _owner_pos()
			var home: Vector2i = ground.call("nearest_walkable", from, 8) if not is_nan(from.x) else Vector2i.ZERO
			var area := int(ground.component.get(home, -1)) if not is_nan(from.x) else -1
			if o.get("placed") == at:  # another island of the Pandemonium Fortress
				area = int(ground.component.get(ground.call("nearest_level", at, 8, main.WAY_HIGH), area))
			var key: Vector2i = ground.call("nearest_walkable", at, OPEN_REACH, area)
			if not bool(ground.call("is_open", key)):
				return [false]
			if key != ground.call("cell_of", at):
				at = ground.call("centre_of", key)
		c["at"] = at
		c["facing"] = o["facing"]
		return [true])
	_h("PowerCursorOffset", func(a: Array) -> Array:
		var c := _cursor(_arg(a, 0))
		if not c.is_empty():
			var f := float(c["facing"])
			c["at"] = (c["at"] as Vector3) + Vector3(cos(f), sin(f), 0.0) * _num(a, 1)
		return [])
	_h("PowerCursorOffsetFromOwner", func(a: Array) -> Array:  # ours: `d` from the owner toward the cursor
		var c := _cursor(_arg(a, 0))
		if not c.is_empty():
			var from := _owner_pos()
			var d := Vector2((c["at"] as Vector3).x - from.x, (c["at"] as Vector3).y - from.y)
			var f := _facing(current["owner"]) if d.length() < 0.01 else d.angle()
			c["at"] = from + Vector3(cos(f), sin(f), 0.0) * _num(a, 1)
		return [])
	_h("PowerCursorOffsetVertically", func(_a: Array) -> Array: return [])
	_h("PowerCursorOffsetLaterally", func(a: Array) -> Array:  # (cursor, distance): to its left (ours: + left)
		var c := _cursor(_arg(a, 0))
		if not c.is_empty():
			var f := float(c["facing"]) + PI / 2.0
			c["at"] = (c["at"] as Vector3) + Vector3(cos(f), sin(f), 0.0) * _num(a, 1)
		return [])
	_h("PowerCursorGetYaw", func(a: Array) -> Array:  # (cursor): its facing in degrees
		var c := _cursor(_arg(a, 0))
		return [rad_to_deg(float(c["facing"])) if not c.is_empty() else 0.0])
	_h("PowerCursorSnapToGround", func(_a: Array) -> Array: return [])
	_h("PowerCursorIsOnNavMesh", func(_a: Array) -> Array: return [true])
	_h("PowerCursorRotate", func(a: Array) -> Array:
		var c := _cursor(_arg(a, 0))
		if not c.is_empty():
			c["facing"] = float(c["facing"]) + deg_to_rad(_num(a, 1))
		return [])
	_h("PowerCursorRotateAbsolute", func(a: Array) -> Array:
		var c := _cursor(_arg(a, 0))
		if not c.is_empty():
			c["facing"] = deg_to_rad(_num(a, 1))
		return [])
	_h("PowerCursorRotateTowardsActor", func(a: Array) -> Array:
		var c := _cursor(_arg(a, 0))
		var to := _pos(_arg(a, 1))
		if not c.is_empty() and not is_nan(to.x) and _flat(to, c["at"]) > 0.01:
			c["facing"] = atan2(to.y - (c["at"] as Vector3).y, to.x - (c["at"] as Vector3).x)
		return [])
	_h("PowerCursorRotateTowardsCursor", func(a: Array) -> Array:
		var c := _cursor(_arg(a, 0))
		var o := _cursor(_arg(a, 1))
		if not c.is_empty() and not o.is_empty() and _flat(o["at"], c["at"]) > 0.01:
			c["facing"] = atan2((o["at"] as Vector3).y - (c["at"] as Vector3).y, (o["at"] as Vector3).x - (c["at"] as Vector3).x)
		return [])
	_h("PowerCursorRotateAroundOwner", func(a: Array) -> Array:
		_turn_round(_cursor(_arg(a, 0)), _owner_pos(), _num(a, 1))
		return [])
	_h("PowerCursorRotateAroundActor", func(a: Array) -> Array:
		_turn_round(_cursor(_arg(a, 0)), _pos(_arg(a, 1)), _num(a, 2))
		return [])
	_h("PowerCursorRollToCursor", func(a: Array) -> Array:  # ours: it goes there, facing the way it went
		var c := _cursor(_arg(a, 0))
		var o := _cursor(_arg(a, 1))
		if not c.is_empty() and not o.is_empty():
			if _flat(o["at"], c["at"]) > 0.01:
				c["facing"] = atan2((o["at"] as Vector3).y - (c["at"] as Vector3).y, (o["at"] as Vector3).x - (c["at"] as Vector3).x)
			c["at"] = o["at"]
		return [])
	hydra.set_value("PowerCursorPathToCursor", hydra.get_value("PowerCursorRollToCursor"))  # (a straight roll, the clean-room inference)
	_h("PowerCursorDistanceBetweenCursors", func(a: Array) -> Array:
		var c := _cursor(_arg(a, 0))
		var o := _cursor(_arg(a, 1))
		return [_flat(c["at"], o["at"]) if not c.is_empty() and not o.is_empty() else 0.0])
	_h("PowerCursorDistanceSquaredBetweenCursors", func(a: Array) -> Array:
		var c := _cursor(_arg(a, 0))
		var o := _cursor(_arg(a, 1))
		var d := _flat(c["at"], o["at"]) if not c.is_empty() and not o.is_empty() else 0.0
		return [d * d])
	_h("PowerCursorAngleToCursor", func(a: Array) -> Array:
		var c := _cursor(_arg(a, 0))
		var o := _cursor(_arg(a, 1))
		if c.is_empty() or o.is_empty():
			return [0.0]
		return [rad_to_deg(atan2((o["at"] as Vector3).y - (c["at"] as Vector3).y, (o["at"] as Vector3).x - (c["at"] as Vector3).x))])
	_h("PowerActorDistanceToCursor", func(a: Array) -> Array:
		var c := _cursor(_arg(a, 1))
		return [_flat(_pos(_arg(a, 0)), c["at"]) if not c.is_empty() else 0.0])
	_h("PowerActorDistanceSquaredToCursor", func(a: Array) -> Array:
		var c := _cursor(_arg(a, 1))
		var d := _flat(_pos(_arg(a, 0)), c["at"]) if not c.is_empty() else 0.0
		return [d * d])


func _turn_round(c: Dictionary, centre: Vector3, degrees: float) -> void:
	if c.is_empty() or is_nan(centre.x):
		return
	var d := Vector2((c["at"] as Vector3).x - centre.x, (c["at"] as Vector3).y - centre.y).rotated(deg_to_rad(degrees))
	c["at"] = Vector3(centre.x + d.x, centre.y + d.y, (c["at"] as Vector3).z)
	c["facing"] = float(c["facing"]) + deg_to_rad(degrees)


## Target areas: the actors inside, taken when the area is made.
func _hydra_areas() -> void:
	_h("PowerCreateTargetAreaMelee", func(_a: Array) -> Array: return [_melee_area()])
	_h("PowerCreateTargetAreaAOE", func(a: Array) -> Array: return [_round_area(_source_pos(), _num(a, 0))])
	_h("PowerCreateTargetAreaAOEAroundActor", func(a: Array) -> Array: return [_round_area(_pos(_arg(a, 0)), _num(a, 1))])
	_h("PowerCreateTargetAreaAOEAroundCursor", func(a: Array) -> Array:
		var c := _cursor(_arg(a, 0))
		return [_round_area(c["at"] if not c.is_empty() else Vector3(NAN, 0, 0), _num(a, 1))])
	_h("PowerCreateTargetAreaPie", func(a: Array) -> Array:  # (radius, angle) toward the cast target
		var from := _source_pos()
		var to := _cast_point()
		var f := atan2(to.y - from.y, to.x - from.x) if _flat(to, from) > 0.01 else _facing(current.get("owner", HERO))
		return [_pie_area(from, f, _num(a, 0), _num(a, 1))])
	_h("PowerCreateTargetAreaPieAroundCursor", func(a: Array) -> Array:
		var c := _cursor(_arg(a, 0))
		if c.is_empty():
			return [_area([])]
		return [_pie_area(c["at"], float(c["facing"]), _num(a, 1), _num(a, 2))])
	_h("PowerCreateTargetAreaCapsuleAroundCursors", func(a: Array) -> Array:
		var c := _cursor(_arg(a, 0))
		var o := _cursor(_arg(a, 1))
		if c.is_empty() or o.is_empty():
			return [_area([])]
		return [_capsule_area(c["at"], o["at"], _num(a, 2))])
	_h("PowerCreateTargetAreaCapsuleAroundActors", func(a: Array) -> Array:
		if not _valid(_arg(a, 0)) or not _valid(_arg(a, 1)):
			return [_area([])]
		return [_capsule_area(_pos(_arg(a, 0)), _pos(_arg(a, 1)), _num(a, 2))])
	_h("PowerCreateTargetAreaBoxAroundCursor", func(a: Array) -> Array:  # (cursor, length, width) along its facing
		var c := _cursor(_arg(a, 0))
		if c.is_empty():
			return [_area([])]
		var at: Vector3 = c["at"]
		var dir := Vector2(cos(float(c["facing"])), sin(float(c["facing"])))
		var length := _num(a, 1)
		var width := _num(a, 2, length)
		return [_area_of(func(p: Node3D, size: float) -> bool:
			var d := Vector2(p.position.x - at.x, p.position.y - at.y)
			var along := d.dot(dir)
			return along >= -size and along <= length + size and absf(d.cross(dir)) <= width / 2.0 + size, at, length + width)])
	_h("PowerCreateTargetAreaCapsuleAroundActorAndCursor", func(a: Array) -> Array:  # (actor, cursor, radius[, height])
		var c := _cursor(_arg(a, 1))
		if not _valid(_arg(a, 0)) or c.is_empty():
			return [_round_area(_source_pos(), _num(a, 2))]
		return [_capsule_area(_pos(_arg(a, 0)), c["at"], _num(a, 2))])
	_h("PowerCreateTargetAreaSingleTargetAroundActor", func(a: Array) -> Array:  # (actor, search radius)
		var id := _num(a, 0, NO_ACTOR)
		if _valid(id):
			var p := _piece(id)
			var fits := _gather(current, func(q: Node3D, _size: float) -> bool: return q == p,
					p.position if p != null else Vector3.ZERO, 1.0 if p != null else INF)
			return [_area(fits)]
		var from := _source_pos()
		var near := _gather(current, func(q: Node3D, size: float) -> bool:
			return _flat(q.position, from) <= _num(a, 1) + size, from, _num(a, 1))
		near.sort_custom(func(x: float, y: float) -> bool: return _flat(_pos(x), from) < _flat(_pos(y), from))
		return [_area(near.slice(0, 1))])
	_h("PowerCreateTargetAreaPieAroundActor", func(a: Array) -> Array:  # (actor, radius, degrees[, height]) toward the cast target
		var from := _pos(_arg(a, 0)) if _valid(_arg(a, 0)) else _source_pos()
		var to := _cast_point()
		var f := atan2(to.y - from.y, to.x - from.x) if _flat(to, from) > 0.01 else _facing(current.get("owner", HERO))
		return [_pie_area(from, f, _num(a, 1), _num(a, 2))])
	_h("PowerTargetAreaDeleteLastCreated", func(_a: Array) -> Array: return [])
	for flag: String in ["PowerTargetAreaSetIgnoreLOS", "PowerTargetAreaSetUseMeleeSnapshot", "PowerTargetAreaSetUseProjectileLOS"]:
		_h(flag, func(_a: Array) -> Array: return [])
	_h("PowerGetTargets", func(a: Array) -> Array: return [_list(_area_ids(_arg(a, 0)))])
	_h("PowerGetTargetsSortedByDistance", func(a: Array) -> Array:
		var ids := _area_ids(_arg(a, 0))
		var from := _owner_pos()
		ids.sort_custom(func(x: float, y: float) -> bool: return _flat(_pos(x), from) < _flat(_pos(y), from))
		return [_list(ids)])


## Payloads: a blow's damage and what it does besides.
func _hydra_payloads() -> void:
	_h("PowerCreatePayloadNew", func(a: Array) -> Array:  # (damage mode, scalar, flag)
		if current.is_empty():
			return [0.0]
		(current["payloads"] as Array).append({"mode": _num(a, 0, PDM_MELEE), "scalar": _num(a, 1), "kind": "",
				"extra": [], "cc": []})
		return [float((current["payloads"] as Array).size())])
	_h("PowerPayloadDeleteLastCreated", func(_a: Array) -> Array: return [])
	_h("PowerPayloadConvertToDamageType", func(a: Array) -> Array:
		var p := _payload(_arg(a, 0))
		if not p.is_empty():
			p["kind"] = _kind(_arg(a, 1))
			for e: Array in p["extra"]:  # (what is added later keeps its own)
				e[0] = p["kind"]
		return [])
	_h("PowerPayloadConvertToDOTDamageType", func(a: Array) -> Array:  # (payload, damage type, seconds[, procs])
		var p := _payload(_arg(a, 0))
		if not p.is_empty() and _num(a, 2) > 0.0:
			p["kind"] = _kind(_arg(a, 1))  # every kind's damage moved onto the one kind
			for e: Array in p["extra"]:
				e[0] = p["kind"]
				e[3] = true
			p["dot_seconds"] = _num(a, 2)
		return [])
	# (payload, damage type, minimum, spread, ...): damage of its own (braki2 _opis_payload_damage 8b), no
	# multiple of the owner's; kept as [kind, minimum, spread, dealt over the payload's seconds]
	_h("PowerPayloadAddDamage", func(a: Array) -> Array:
		var p := _payload(_arg(a, 0))
		if not p.is_empty():
			(p["extra"] as Array).append([_kind(_arg(a, 1)), _num(a, 2), _num(a, 3), false])
		return [])
	# controls: [kind, seconds, amount, chance]
	_h("PowerPayloadAddStun", func(a: Array) -> Array:  # (payload, chance, seconds)
		var p := _payload(_arg(a, 0))
		if not p.is_empty():
			(p["cc"] as Array).append(["stun", _num(a, 2), 0.0, _num(a, 1, 1.0)])
		return [])
	_h("PowerPayloadAddFreeze", func(a: Array) -> Array:  # (payload, seconds)
		var p := _payload(_arg(a, 0))
		if not p.is_empty():
			(p["cc"] as Array).append(["freeze", _num(a, 1), 0.0, 1.0])
		return [])
	_h("PowerPayloadAddSlow", func(a: Array) -> Array:  # (payload, magnitude, seconds)
		var p := _payload(_arg(a, 0))
		if not p.is_empty():
			(p["cc"] as Array).append(["slow", _num(a, 2, 1.0), _num(a, 1), 1.0])
		return [])
	_h("PowerPayloadAddChill", func(a: Array) -> Array:  # (payload, magnitude, seconds)
		var p := _payload(_arg(a, 0))
		if not p.is_empty():
			(p["cc"] as Array).append(["chill", _num(a, 2, 1.0), _num(a, 1), 1.0])
		return [])
	_h("PowerPayloadAddFear", func(a: Array) -> Array:  # (payload, seconds, ...)
		var p := _payload(_arg(a, 0))
		if not p.is_empty():
			(p["cc"] as Array).append(["fear", _num(a, 1), 0.0, 1.0])
		return [])
	_h("PowerPayloadSetKnockback", func(a: Array) -> Array:  # (payload, magnitude, ...)
		var p := _payload(_arg(a, 0))
		if not p.is_empty() and _num(a, 1) > 0.0:
			(p["cc"] as Array).append(["knockback", 0.0, _num(a, 1), 1.0])
		return [])
	for flag: String in ["PowerPayloadSetKnockbackStyle", "PowerPayloadSetKnockbackFromPlacePositionFromCursorPosition",
			"PowerPayloadSetKnockbackDirectionFromCursorFacing", "PowerPayloadSetProcScalar", "PowerPayloadSetAlwaysHits",
			"PowerPayloadSetIgnoreCharmDamageScalar",
			"PowerPayloadSetCanCrit", "PowerPayloadDisableHitEffects",
			"PowerPayloadSetTriggersHitProcs"]:
		_h(flag, func(_a: Array) -> Array: return [])
	_h("PowerPayloadApplyToTarget", func(a: Array) -> Array:
		_deliver(_payload(_arg(a, 0)), _arg(a, 1))
		return [])
	_h("PowerPayloadApplyToTargets", func(a: Array) -> Array:
		var p := _payload(_arg(a, 0))
		var targets: Variant = _arg(a, 1)
		var ids: Array = []
		if targets is Lua.LuaTable:
			for i in range(1, (targets as Lua.LuaTable).border() + 1):
				ids.append((targets as Lua.LuaTable).get_value(i))
		else:
			ids = _area_ids(targets)
		for id: Variant in ids:
			_deliver(p, id)
		return [])


## A buff index from a script argument (a number, else the instance's newest).
func _index(x: Variant) -> int:
	return int(_num([x], 0, float(int(current.get("made", 1)) - 1)))


## Buffs: made by the instance, filled, put on actors.
func _hydra_buffs() -> void:
	_h("PowerCreateBuff", func(a: Array) -> Array:  # (n, flag, seconds) or (flag, seconds)
		if current.is_empty():
			return [0.0]
		var n := int(current["made"])
		var seconds := 0.0
		if _arg(a, 0) is bool:
			seconds = _num(a, 1)
		else:
			n = int(_num(a, 0))
			seconds = _num(a, 2)
		current["made"] = maxi(int(current["made"]), n + 1)
		(current["templates"] as Dictionary).erase(n)
		_template(current, n)["seconds"] = seconds
		return [float(n)])
	_h("PowerBuffSetStackType", func(a: Array) -> Array:  # (n, rule, max)
		var t := _template(current, _index(_arg(a, 0)))
		t["rule"] = int(_num(a, 1))
		t["max"] = maxi(int(_num(a, 2, 1.0)), 1)
		return [])
	_h("PowerBuffSetDuration", func(a: Array) -> Array:  # (n, seconds) on the template, (n, actor, seconds) live
		if a.size() >= 3:
			for r: Dictionary in _records(String(current.get("power", "")), _index(_arg(a, 0)), _num(a, 1, NO_ACTOR)):
				r["until"] = _now() + _num(a, 2) if _num(a, 2) > 0.0 else INF
		else:
			_template(current, _index(_arg(a, 0)))["seconds"] = _num(a, 1)
		return [])
	_h("PowerBuffGetDuration", func(a: Array) -> Array:  # (n, actor): seconds left
		for r: Dictionary in _records(String(current.get("power", "")), _index(_arg(a, 0)), _num(a, 1, HERO)):
			return [maxf(0.0, float(r["until"]) - _now()) if float(r["until"]) < INF else 0.0]
		return [float(_template(current, _index(_arg(a, 0)))["seconds"])])
	_h("PowerBuffRefreshDuration", func(a: Array) -> Array:  # (n, actor)
		var t := _template(current, _index(_arg(a, 0)))
		for r: Dictionary in _records(String(current.get("power", "")), _index(_arg(a, 0)), _num(a, 1, HERO)):
			r["until"] = _now() + float(t["seconds"]) if float(t["seconds"]) > 0.0 else INF
		return [])
	_h("PowerBuffAddAttributeModifier", func(a: Array) -> Array:  # (n, attribute, value) or (n, attribute, param, value)
		var t := _template(current, _index(_arg(a, 0)))
		var param := -1
		var value := _num(a, 2)
		if a.size() >= 4:
			param = int(_num(a, 2, -1.0))
			value = _num(a, 3)
		if t.get("applied", false):  # changed after the buff was put on (a periodic script's new amount): in its place
			for had: Array in t["attrs"]:
				if int(had[0]) == int(_num(a, 1)) and int(had[1]) == param:
					had[2] = value
					return []
		(t["attrs"] as Array).append([int(_num(a, 1)), param, value])
		return [])
	# the controls go through main.gd control_foe (the Elite Modifiers rows, immunities, resistance)
	for cc: Array in [["PowerBuffAddStun", "stun"], ["PowerBuffAddFreeze", "freeze"], ["PowerBuffAddFear", "fear"],
			["PowerBuffAddImmobilize", "immobilize"], ["PowerBuffAddCharm", "charm"], ["PowerBuffAddTaunt", "taunt"],
			["PowerBuffAddBlind", "blind"]]:  # a charm turns the foe on its own; a taunt sends it at the taunter (braki2 251); blind holds it
		var kind := String(cc[1])
		_h(String(cc[0]), func(a: Array) -> Array:
			(_template(current, _index(_arg(a, 0)))["cc"] as Array).append([kind, 0.0])
			return [])
	_h("PowerBuffAddSlow", func(a: Array) -> Array:  # (n, magnitude, flag)
		(_template(current, _index(_arg(a, 0)))["cc"] as Array).append(["slow", _num(a, 1)])
		return [])
	_h("PowerBuffAddChill", func(a: Array) -> Array:  # (n, magnitude, flag)
		(_template(current, _index(_arg(a, 0)))["cc"] as Array).append(["chill", _num(a, 1)])
		return [])
	_h("PowerBuffAddCCImmunity", func(_a: Array) -> Array: return [])
	_h("PowerBuffSetDOTDPS", func(a: Array) -> Array:  # (n, damage type, per second, ...)
		(_template(current, _index(_arg(a, 0)))["dot"] as Array).append([_kind(_arg(a, 1)), _num(a, 2)])
		return [])
	_h("PowerBuffSetRemoveOnRespec", func(a: Array) -> Array:
		_template(current, _index(_arg(a, 0)))["respec"] = _truth(a, 1)
		return [])
	_h("PowerBuffSetRemoveOnPassiveApplication", func(a: Array) -> Array:
		_template(current, _index(_arg(a, 0)))["passive_app"] = _truth(a, 1)
		return [])
	_h("PowerBuffEnablePersistAfterDeath", func(a: Array) -> Array:
		_template(current, _index(_arg(a, 0)))["persist"] = _truth(a, 1) if a.size() > 1 else true
		return [])
	_h("PowerBuffSetSaveCooldown", func(_a: Array) -> Array: return [])
	# channels (braki2 190): the channelled buff (its pulses the channel's, under the hero's lockout), one
	# using the lockout, a live buff's pulse period, the continual cost of a pulse, the forced interrupt
	_h("PowerBuffSetChanneled", func(a: Array) -> Array:  # (n)
		_template(current, _index(_arg(a, 0)))["channel"] = true
		return [])
	_h("PowerBuffSetUsesLockout", func(a: Array) -> Array:  # (n)
		_template(current, _index(_arg(a, 0)))["lockout"] = true
		return [])
	# (n, seconds, actor): only the live buff of that index on that actor cast by the current power's
	# owner; the pulse already due keeps its time, the new rate counts from the next (braki2 244). Ours:
	# with no such live buff the instance's template takes it, for a buff made after the call
	_h("PowerBuffSetPeriodicRefreshRate", func(a: Array) -> Array:
		var n := _index(_arg(a, 0))
		var period := maxf(_num(a, 1, 1.0), TICK)
		var changed := false
		for r: Dictionary in _records(String(current.get("power", "")), n, _num(a, 2, HERO)):
			if float(r["source"]) != float(current.get("owner", HERO)):
				continue
			var own: Dictionary = r["events"]
			if own.has("PeriodicEffect"):
				own["PeriodicEffect"] = [bool(own["PeriodicEffect"][0]), period]
				changed = true
		if not changed:
			var events: Dictionary = _template(current, n)["events"]
			if events.has("PeriodicEffect"):
				events["PeriodicEffect"] = [bool(events["PeriodicEffect"][0]), period]
		return [])
	_h("PowerDoChanneledContinualCosts", func(_a: Array) -> Array:  # (): paid (main.gd channel_pay)
		if current.is_empty():
			return [false]
		var paid := bool(main.call("channel_pay", String(current["power"])))
		if not paid:  # the power fails and stops
			current["failed"] = true
			if is_same((main.channel as Dictionary).get("run", {}), current):
				main.call_deferred("_end_channel")
		return [paid])
	_h("PowerForceInterrupt", func(_a: Array) -> Array:  # ([flag]): the running instance's Interrupt route
		if current.is_empty():
			return []
		if is_same((main.channel as Dictionary).get("run", {}), current):
			main.call_deferred("_end_channel")  # the hero's channel: ended, its OnEnd and OnInterrupt
		else:
			interrupt(current)
		return [])
	_h("PowerBuffSetAsAura", func(_a: Array) -> Array: return [])
	# damage shields (shield): the event, the blow's amounts while it runs, the buff's own store
	_h("PowerBuffEnableDamageShieldEffect", func(a: Array) -> Array:  # (n[, priority, stagger too])
		(_template(current, _index(_arg(a, 0)))["events"] as Dictionary)["DamageShieldEffect"] = [_truth(a, 2), _num(a, 1)]
		return [])
	_h("PowerBuffDamageShieldGetIncomingDamageTotal", func(_a: Array) -> Array:
		var sum := 0.0
		for v: float in shield_hit:
			sum += v
		return [sum])
	_h("PowerBuffDamageShieldAbsorb", func(a: Array) -> Array:  # (amount[, show]): the amount not used
		if shield_hit.is_empty():
			return [0.0]
		var amount := maxf(_num(a, 0), 0.0)
		return [amount - _absorb(amount, a.size() < 2 or _truth(a, 1))])
	_h("PowerBuffDamageShieldReduceDamageByPercent", func(a: Array) -> Array:  # (share): the amount taken off
		var share := clampf(_num(a, 0), -10000.0, 10000.0)
		var before := 0.0
		for i in shield_hit.size():
			before += float(shield_hit[i])
			shield_hit[i] = float(shield_hit[i]) * (1.0 - share)
		return [share * before])
	_h("PowerBuffDamageShieldAbsorbFromBuff", func(a: Array) -> Array:  # (show): the store left on the buff
		if callback_rec.is_empty() or float(callback_rec.get("shield", 0.0)) <= 0.0:
			return [0.0]
		if shield_hit.is_empty():
			return [float(callback_rec["shield"])]
		callback_rec["shield"] = float(callback_rec["shield"]) - _absorb(float(callback_rec["shield"]), _truth(a, 0))
		return [float(callback_rec["shield"])])
	_h("PowerBuffDamageShieldSetAmountOnBuff", func(a: Array) -> Array:  # (n, store): the next buffs'
		_template(current, _index(_arg(a, 0)))["shield"] = _num(a, 1)
		return [true])
	_h("PowerBuffDamageShieldGetRemainingAmountOnBuff", func(a: Array) -> Array:  # (n, actor)
		if _num(a, 0, -1.0) < 0.0 or _num(a, 1, NO_ACTOR) == NO_ACTOR:
			return [float(callback_rec.get("shield", 0.0))]
		for r: Dictionary in _records(String(current.get("power", "")), _index(_arg(a, 0)), _num(a, 1, NO_ACTOR)):
			return [float(r.get("shield", 0.0))]
		return [0.0])
	# stored values (a template's, copied by each new buff of it; a refreshed one keeps its own)
	_h("PowerBuffSetStoredData", func(a: Array) -> Array:  # (n, integer)
		_template(current, _index(_arg(a, 0)))["data"] = float(int(_num(a, 1)))
		return [])
	_h("PowerBuffSetStoredDataFloat", func(a: Array) -> Array:  # (n, number)
		_template(current, _index(_arg(a, 0)))["data_f"] = _num(a, 1)
		return [])
	_h("PowerBuffGetStoredData", func(a: Array) -> Array:  # (actor, n[, owner's only, removed too])
		var r := _stored_rec(a)
		return [float(r.get("data", 0.0))])
	_h("PowerBuffGetStoredDataFloat", func(a: Array) -> Array:
		var r := _stored_rec(a)
		return [float(r.get("data_f", 0.0))])
	_h("PowerBuffCallbackGetStoredData", func(_a: Array) -> Array: return [float(callback_rec.get("data", 0.0))])
	_h("ActorCancelPowerBuff", func(a: Array) -> Array:  # (actor, power, n): its first live buff, from any source
		for r: Dictionary in _records(_power_ref(_arg(a, 1)), int(_num(a, 2, -1.0)), _num(a, 0, NO_ACTOR)):
			_remove_record(r, 0, true)
			break
		return [])
	_h("PowerBuffGetDurationByPowerName", func(a: Array) -> Array:  # (power, n, actor, source (-1 any)): seconds left
		var from := _num(a, 3, NO_ACTOR)
		for r: Dictionary in _records(_power_ref(_arg(a, 0)), int(_num(a, 1, -1.0)), _num(a, 2, NO_ACTOR)):
			if from == NO_ACTOR or float(r["source"]) == from:
				return [maxf(0.0, float(r["until"]) - _now()) if float(r["until"]) < INF else 0.0]
		return [0.0])
	_h("PowerBuffAddAttackSpeedReduction", func(a: Array) -> Array:  # (n, share, fail when immune)
		# ours: the holder's attacks slowed as a chill of that share (main.gd control_foe's slow and its
		# elite rules); the game's own attack speed attribute is not kept for monsters
		(_template(current, _index(_arg(a, 0)))["cc"] as Array).append(["slow", _num(a, 1)])
		return [])
	# the engine has no proc coefficients nor passability maps: accepted, nothing changes (ours)
	for flag: String in ["PowerBuffSetProcScalar", "PowerBuffAddWalkPassabilityOverride", "PowerBuffAddPassabilityOverride"]:
		_h(flag, func(_a: Array) -> Array: return [])
	_h("PowerBuffSetUINumber", func(a: Array) -> Array:  # (actor, power, n, number)
		var ui: Dictionary = _template(current, int(_num(a, 2)))["ui"]
		ui[_power_ref(_arg(a, 1))] = _num(a, 3)
		return [])
	_h("PowerBuffGetUINumber", func(a: Array) -> Array:  # (actor, power, n)
		var ui: Dictionary = _template(current, int(_num(a, 2)))["ui"]
		return [float(ui.get(_power_ref(_arg(a, 1)), 0.0))])
	_h("PowerBuffApplyToTarget", func(a: Array) -> Array:  # (n, actor)
		if not current.is_empty():
			_apply_buff(current, _index(_arg(a, 0)), _num(a, 1, NO_ACTOR))
		return [])
	_h("PowerBuffApplyToTargets", func(a: Array) -> Array:  # (n, target area)
		if not current.is_empty():
			for id: float in _area_ids(_arg(a, 1)):
				_apply_buff(current, _index(_arg(a, 0)), id)
		return [])
	_h("PowerBuffIsOnActor", func(a: Array) -> Array:  # (power, n, actor); (n, actor), (actor): of the running power
		if a.size() <= 2:
			var own := String(current.get("power", ""))
			var which := -1
			if a.size() == 2 and (_arg(a, 0) is String or _num(a, 0) > 1000.0):  # (a power's number, not a buff's)
				own = _power_ref(_arg(a, 0))
			elif a.size() == 2:
				which = _index(_arg(a, 0))
			return [not _records(own, which, _num(a, a.size() - 1, NO_ACTOR)).is_empty()]
		return [not _records(_power_ref(_arg(a, 0)), int(_num(a, 1, -1.0)), _num(a, 2, NO_ACTOR)).is_empty()])
	_h("PowerBuffIsOnActorFromActor", func(a: Array) -> Array:  # (power, n, actor, from)
		var from := _num(a, 3, NO_ACTOR)
		return [_records(_power_ref(_arg(a, 0)), int(_num(a, 1, -1.0)), _num(a, 2, NO_ACTOR)).any(
				func(r: Dictionary) -> bool: return float(r["source"]) == from)])
	_h("PowerBuffGetNumStacks", func(a: Array) -> Array:  # (n, actor)
		return [float(_records(String(current.get("power", "")), _index(_arg(a, 0)), _num(a, 1, HERO)).size())])
	_h("PowerBuffRemove", func(a: Array) -> Array:  # (n, actor)
		for r: Dictionary in _records(String(current.get("power", "")), _index(_arg(a, 0)), _num(a, 1, HERO)):
			_remove_record(r, 0, true)
		return [])
	hydra.set_value("PowerBuffRemoveDuringCallback", func(_a: Array) -> Array: return [])
	_h("PowerRemoveBuffs", func(a: Array) -> Array:  # (actor, power[, n])
		for r: Dictionary in _records(_power_ref(_arg(a, 1)), int(_num(a, 2, -1.0)) if a.size() > 2 else -1, _num(a, 0, HERO)):
			_remove_record(r, 0, true)
		return [])
	_h("PowerBuffInternalCooldownSet", func(a: Array) -> Array:  # (n, seconds)
		_template(current, _index(_arg(a, 0)))["icd"] = _num(a, 1)
		return [])
	_h("PowerBuffInternalCooldownIsReady", func(a: Array) -> Array:  # (n, actor)
		for r: Dictionary in _records(String(current.get("power", "")), _index(_arg(a, 0)), _num(a, 1, HERO)):
			return [_now() >= float(r["icd_until"])]
		return [true])
	_h("PowerBuffInternalCooldownTrigger", func(a: Array) -> Array:  # (n, actor)
		var t := _template(current, _index(_arg(a, 0)))
		for r: Dictionary in _records(String(current.get("power", "")), _index(_arg(a, 0)), _num(a, 1, HERO)):
			r["icd_until"] = _now() + float(t["icd"])
		return [])
	_h("PowerSendMessageToBuff", func(a: Array) -> Array:  # (power, n, value, ...): its OnMessageEffect
		var one := false
		var to := NO_ACTOR  # or (actor, power, n, value, ...), the one on that actor (DestructionStreak_Buff_Run_Speed)
		if _arg(a, 0) is float and _arg(a, 1) is String:
			one = true
			to = _num(a, 0, NO_ACTOR)
			a = a.slice(1)
		for key: String in live.keys():
			for r: Dictionary in (live.get(key, []) as Array).duplicate():
				if String(r["inst"]["power"]) == _power_ref(_arg(a, 0)) and int(r["n"]) == int(_num(a, 1)) \
						and (not one or float(r["holder"]) == to):
					_buff_event(r, "OnMessageEffect", [float(r["holder"]), _arg(a, 2), _arg(a, 3), _arg(a, 4)])
		return [])
	# the blow a damage event is about (dealing / dealt)
	_h("PowerBuffAppliedDamageModifyByPercent", func(a: Array) -> Array:
		if not applied.is_empty():
			applied["factor"] = float(applied["factor"]) * (1.0 + _num(a, 0))
		return [])
	_h("PowerBuffAppliedDamageGetTotal", func(_a: Array) -> Array: return [float(applied.get("amount", 0.0))])
	_h("PowerBuffAppliedDamageIsCrit", func(_a: Array) -> Array: return [bool(applied.get("crit", false))])
	_h("PowerBuffAppliedDamageIsThorns", func(_a: Array) -> Array: return [String(applied.get("kind", "")) == "thorns"])
	_h("PowerBuffAppliedDamageIsDOT", func(_a: Array) -> Array:
		return [String(applied.get("kind", "")) == "bleed" or bool(main.get("blow_over_time"))])
	_h("PowerBuffAppliedDamageIsMelee", func(_a: Array) -> Array: return [true])
	_h("PowerBuffAppliedDamageGetPower", func(_a: Array) -> Array:
		var power := String(applied.get("power", ""))
		return [float(_file(power)["handle"]) if not power.is_empty() else -1.0])
	_h("PowerBuffAppliedDamageGetPowerID", func(_a: Array) -> Array: return [float(applied.get("id", 0))])
	_h("PowerBuffAppliedDamageGetAttackSpeed", func(_a: Array) -> Array: return [float(main.call("attacks_per_second"))])
	_h("PowerBuffAppliedDamageGetDamageTypeAmount", func(a: Array) -> Array:
		var kind := String(applied.get("kind", ""))
		return [float(applied.get("amount", 0.0)) if _kind(_arg(a, 0)) == (kind if not kind.is_empty() else "physical") else 0.0])
	_h("PowerBuffAppliedDamageGetProcCoefficient", func(_a: Array) -> Array: return [1.0])
	_h("PowerBuffAppliedDamageDoRollAgainstProcCoefficient", func(a: Array) -> Array: return [randf() < _num(a, 0, 1.0)])


## PowerBuffEnable<Event>(n[, flag]) (PeriodicEffect: (n, seconds, flag)) for the events the engine sends.
func _hydra_buff_events() -> void:
	for ev: String in SENT_EVENTS:
		var event := ev
		_h("PowerBuffEnable" + event, func(a: Array) -> Array:
			var events: Dictionary = _template(current, _index(_arg(a, 0)))["events"]
			if event == "PeriodicEffect":
				events[event] = [_truth(a, 2), _num(a, 1, 1.0)]
			elif event == "OnReflectEffect":  # (n, its chance)
				events[event] = [true, _num(a, 1)]
			else:
				events[event] = [_truth(a, 1), 0.0]
			return [])


## --- The looks the scripts play (braki2 _opis_script_looks): effect groups on an actor or from one to another,
## ropes between actors, explosion actors and proxies, for the hero's powers as for the monsters'. The cast's and
## the contact frames' own groups come from the power's data beside them (effect_groups.gd hero_cast,
## contact_frame). ---

const EXPLOSION_SECONDS := 1.0  # an explosion actor's life, whatever its animation
const RESOURCE_GAINED := {0: "g_actor_gainedMana", 1: "g_actor_gainedArcanePower", 2: "Player_gainedFury",
		3: "g_actor_gainedSpirit", 5: "Player_gainedHatred", 6: "Player_gainedDiscipline", 7: "g_actor_gainedFaith"}
const RESOURCE_GAINED_EVERY := 1.0  # seconds between two of the same resource on the same actor
# the heights of the points a rope is tied to (ROPE_POSITION_*): ours, the hardpoints are not read for ropes
const ROPE_POINT_HEIGHTS := {0: 3.0, 1: 3.5, 2: 4.5, 3: 3.5, 4: 3.5, 6: 3.5, 7: 5.5, 8: 0.3, 9: 0.3, 10: 3.0,
		11: 3.5, 12: 3.5, 14: 0.1}
var complex_looks := {}     # a complex effect's handle -> [its actor, the other one] (numbers)
var resource_shown := {}    # "actor|resource" -> when its group was last played


## What a look is put on: an actor's node, a proxy's or a projectile's.
func _look_piece(id: Variant) -> Node3D:
	var p := _piece(id)
	if p != null or not (id is float or id is int):
		return p
	var held: Dictionary = projectiles.get(float(id), proxies.get(float(id), {}))
	var node: Variant = held.get("node")
	if node == null and beams.has(float(id)):
		node = (beams[float(id)] as Dictionary).get("node")
	return node if node != null and is_instance_valid(node) else null


## A proxy's node: a point where it stands, its actor drawn on it once its files are read.
func _proxy_node(file: String, at: Vector3, facing: float) -> Node3D:
	if main.walker == null or not is_instance_valid(main.walker):
		return null
	var node := Node3D.new()
	main.walker.get_parent().add_child(node)
	node.position = at
	node.rotation.z = facing
	if file.is_empty():
		return node
	var show := func() -> void:
		if not is_instance_valid(node) or not node.is_inside_tree():
			return
		var look: Node3D = main.call("effect_at", file, node.position, node.rotation.z)
		if look != null:
			look.reparent(node)
	if not bool(main.live_reader.call("postpone", "actor", file, show)):
		show.call()
	return node


## A proxy taken away: its model at once (or faded over `fade` seconds), its particles after their outro.
func _proxy_gone(id: float, fade := 0.0) -> void:
	var node: Variant = (proxies.get(id, {}) as Dictionary).get("node")
	proxies.erase(id)
	if node == null or not is_instance_valid(node):
		return
	if fade > 0.0:
		main.call("effect_release", node, fade)
	else:
		ParticleSystemLib.let_go(node)


## An explosion actor at `at`, facing `facing`, for its second.
func _explode(file: String, at: Vector3, facing: float) -> void:
	if file.is_empty() or is_nan(at.x):
		return
	var world: Node = main.walker.get_parent() if main.walker != null and is_instance_valid(main.walker) else null
	var show := func() -> void:
		if world != null and is_instance_valid(world):
			main.call("_power_effect", file, at, facing, EXPLOSION_SECONDS)
	if not bool(main.live_reader.call("postpone", "actor", file, show)):
		show.call()


## A look's handle as the scripts get it: its number when it is a complex one (kept until removed), else -1.
func _look_handle(h: int, complex: bool, from: float, to := NO_ACTOR) -> float:
	if h == 0 or not complex:
		return -1.0
	complex_looks[float(h)] = [from, to]
	return float(h)


func _hydra_looks() -> void:
	var on_actor := func(a: Array) -> Array:  # (actor, group, complex, the one player who sees it)
		var piece := _look_piece(_arg(a, 0))
		if piece == null or main.effect_groups == null:
			return [-1.0]
		var h := int(main.effect_groups.call("play_held" if _truth(a, 2) else "play", Lua.to_text(_arg(a, 1)), piece, piece.position))
		return [_look_handle(h, _truth(a, 2), _num(a, 0, NO_ACTOR))]
	var between := func(a: Array) -> Array:  # (from, to, group, complex): on the first, tied to the second
		var piece := _look_piece(_arg(a, 0))
		var other := _look_piece(_arg(a, 1))
		if piece == null or other == null or main.effect_groups == null:
			return [-1.0]
		var h := int(main.effect_groups.call("play_held" if _truth(a, 3) else "play", Lua.to_text(_arg(a, 2)), piece, piece.position, other))
		return [_look_handle(h, _truth(a, 3), _num(a, 0, NO_ACTOR), _num(a, 1, NO_ACTOR))]
	var rope := func(a: Array) -> Array:  # (from, its point, to, its point, rope, complex)
		var piece := _look_piece(_arg(a, 0))
		var other := _look_piece(_arg(a, 2))
		if piece == null or other == null or piece == other or main.effect_groups == null:
			return [-1.0]
		var h := int(main.effect_groups.call("play_rope", _rope_file(_arg(a, 4)), piece, _rope_height(_arg(a, 1)),
				other, _rope_height(_arg(a, 3))))
		return [_look_handle(h, _truth(a, 5), _num(a, 0, NO_ACTOR), _num(a, 2, NO_ACTOR))]
	var gained := func(a: Array) -> Array:  # (actor, resource type)
		var piece := _piece(_arg(a, 0))
		var kind := int(_num(a, 1, -1.0))
		var key := "%s|%d" % [_num(a, 0, NO_ACTOR), kind]
		if piece == null or not _alive(_arg(a, 0)) or not RESOURCE_GAINED.has(kind) or main.effect_groups == null \
				or _now() - float(resource_shown.get(key, -INF)) < RESOURCE_GAINED_EVERY:
			return [false]
		resource_shown[key] = _now()
		return [int(main.effect_groups.call("play", String(RESOURCE_GAINED[kind]), piece, piece.position)) != 0]
	for prefix: String in ["Actor", "PowerActor"]:
		_h(prefix + "PlayEffectGroup", on_actor)
		_h(prefix + "PlayEffectGroupActorToActor", between)
		_h(prefix + "PlayEffectGroupRopeActorToActor", rope)
		_h(prefix + "PlayResourceGainedEffectGroup", gained)
	_h("PowerPlayRopeActorToActor", rope)
	_h("PowerPlayRopeActorToCursor", func(a: Array) -> Array:  # (from, its point, cursor, rope)
		var piece := _look_piece(_arg(a, 0))
		var c := _cursor(_arg(a, 2))
		if piece != null and not c.is_empty() and main.effect_groups != null:
			main.effect_groups.call("play_rope", _rope_file(_arg(a, 3)), piece, _rope_height(_arg(a, 1)), c["at"], 0.0, 1.0)
		return [])
	_h("ActorRemoveComplexEffect", func(a: Array) -> Array:  # (actor, handle): with its outro
		if _complex_valid(a):
			complex_looks.erase(_num(a, 1))
			main.effect_groups.call("remove", int(_num(a, 1)))
		return [])
	_h("ActorComplexEffectIsValid", func(a: Array) -> Array: return [_complex_valid(a)])
	_h("PowerPlayExplosionOnActor", func(a: Array) -> Array:  # (actor, explosion actor)
		_explode(_actor_file(_arg(a, 1)), _pos(_arg(a, 0)), _facing(_arg(a, 0)))
		return [])
	_h("PowerPlayExplosionOnCursor", func(a: Array) -> Array:  # (cursor, explosion actor)
		var c := _cursor(_arg(a, 0))
		if not c.is_empty():
			_explode(_actor_file(_arg(a, 1)), c["at"], float(c["facing"]))
		return [])
	for name: String in ["PowerBuffAddLookSwitch", "PowerTriggerOnAttackCallbacks"]:  # (a look switch: not ours yet)
		_h(name, func(_a: Array) -> Array: return [])
	_h("PowerActorDoesNotHaveHeadHardpoint", func(_a: Array) -> Array: return [false])


## Whether (actor, handle) names a complex effect that still plays, on or from that actor.
func _complex_valid(a: Array) -> bool:
	var ends: Array = complex_looks.get(_num(a, 1, -1.0), [])
	return ends.has(_num(a, 0, NO_ACTOR)) and main.effect_groups != null \
			and (main.effect_groups.playing as Dictionary).has(int(_num(a, 1)))


## A complex effect whose actor (or the other one) is gone ends.
func _step_looks() -> void:
	for h: float in complex_looks.keys():
		var ends: Array = complex_looks[h]
		if not (main.effect_groups.playing as Dictionary).has(int(h)):  # (over by itself)
			complex_looks.erase(h)
			continue
		if _look_piece(ends[0]) == null or (ends[1] != NO_ACTOR and _look_piece(ends[1]) == null):
			complex_looks.erase(h)
			main.effect_groups.call("remove", int(h))


static func _rope_file(name: Variant) -> String:
	var s := Lua.to_text(name)
	return s if s.ends_with(".rop") else "Rope\\" + s + ".rop"


static func _rope_height(point: Variant) -> float:
	return float(ROPE_POINT_HEIGHTS.get(int(point), 3.0)) if point is float or point is int else 3.0


## The Hydra constants the power chunks and the shared library read (D3_opis data/script_constants.tsv:
## the engine's script constant table; attributes by their Switch ids).
const CONSTANTS := {
	"ACDID_INVALID": -1, "ACTORGIZMO_CHEST": 1, "ACTORGIZMO_HEALING_WELL": 9,
	"ACTORGIZMO_POOL_OF_REFLECTION": 79, "ACTORGIZMO_POWERUP": 10, "ACTORID_INVALID": -1, "ACT_INVALID": -1,
	"AIBEHAVIOR_TYPE_NORMAL": 0, "AIBEHAVIOR_TYPE_STATIONARY": 5, "AISTATE_TYPE_AGGRESSIVE": 2,
	"AISTATE_TYPE_CUSTOM_A": 4, "AISTATE_TYPE_CUSTOM_B": 5, "AISTATE_TYPE_IDLE": 0, "AISTATE_TYPE_SETUP": 7,
	"ATTRIBUTE_ACTOR_FORWARDS_BUFFS": 1305, "ATTRIBUTE_AI_COOLDOWN_REDUCTION_PERCENT": 207,
	"ATTRIBUTE_AI_IN_SPECIAL_STATE": 729, "ATTRIBUTE_AI_USED_SPAWN_ANIM": 730,
	"ATTRIBUTE_ALLOW_2H_AND_SHIELD": 1307, "ATTRIBUTE_ALPHA_ATTACHMENTS": 436,
	"ATTRIBUTE_AMPLIFYDAMAGE_PERCENT": 374, "ATTRIBUTE_AMPLIFYDAMAGE_SKILL_PERCENT": 373,
	"ATTRIBUTE_AMPLIFYDAMAGE_TYPE_PERCENT": 372, "ATTRIBUTE_ARMOR": 31, "ATTRIBUTE_ARMOR_BONUS_PERCENT": 32,
	"ATTRIBUTE_ARMOR_TOTAL": 38, "ATTRIBUTE_ATTACKSPEED_REDUCTION_IMMUNE": 328,
	"ATTRIBUTE_ATTACKS_PER_SECOND": 199, "ATTRIBUTE_ATTACKS_PER_SECOND_BONUS": 200,
	"ATTRIBUTE_ATTACKS_PER_SECOND_ITEM_MAINHAND": 533, "ATTRIBUTE_ATTACKS_PER_SECOND_ITEM_OFFHAND": 534,
	"ATTRIBUTE_ATTACKS_PER_SECOND_PERCENT": 203, "ATTRIBUTE_ATTACKS_PER_SECOND_PERCENT_REDUCTION": 205,
	"ATTRIBUTE_ATTACKS_PER_SECOND_PERCENT_UNCAPPED": 204, "ATTRIBUTE_ATTACKS_PER_SECOND_TOTAL": 201,
	"ATTRIBUTE_ATTACK_COOLDOWN_MIN": 439, "ATTRIBUTE_BLEEDING": 305, "ATTRIBUTE_BLIND": 324,
	"ATTRIBUTE_BLIND_IMMUNE": 707, "ATTRIBUTE_BLOCK_AMOUNT": 268, "ATTRIBUTE_BLOCK_AMOUNT_BONUS_PERCENT": 269,
	"ATTRIBUTE_BLOCK_AMOUNT_ITEM_DELTA": 273, "ATTRIBUTE_BLOCK_AMOUNT_ITEM_MIN": 272,
	"ATTRIBUTE_BLOCK_CHANCE": 261, "ATTRIBUTE_BLOCK_CHANCE_CAPPED_TOTAL": 267,
	"ATTRIBUTE_BLOCK_CHANCE_ITEM_TOTAL": 265, "ATTRIBUTE_BLOCK_CHANCE_UNCAPPPED_BONUS": 266,
	"ATTRIBUTE_BONUS_CHANCE_TO_BE_CRIT_HIT": 1332, "ATTRIBUTE_BONUS_CHANCE_TO_BE_CRIT_HIT_BY_ACTOR": 1333,
	"ATTRIBUTE_BONUS_HEALING_RECEIVED_PERCENT": 74, "ATTRIBUTE_BURROWED": 798,
	"ATTRIBUTE_CANNOT_BE_ADDED_TO_AI_TARGET_LIST": 704, "ATTRIBUTE_CANNOT_DIE_DURING": 1134,
	"ATTRIBUTE_CANNOT_DODGE": 280, "ATTRIBUTE_CANT_START_DISPLAYED_POWERS": 671,
	"ATTRIBUTE_CASTING_SPEED_BONUS": 189, "ATTRIBUTE_CASTING_SPEED_PERCENT": 806, "ATTRIBUTE_CHARMED": 1294,
	"ATTRIBUTE_CHARM_IMMUNE": 706, "ATTRIBUTE_CHILLED": 307, "ATTRIBUTE_COSMETIC_PET_ACTOR": 1427,
	"ATTRIBUTE_CRIT_DAMAGE_PERCENT": 253, "ATTRIBUTE_CRIT_PERCENT_BASE": 247,
	"ATTRIBUTE_CRIT_PERCENT_BONUS_CAPPED": 248, "ATTRIBUTE_CRIT_PERCENT_BONUS_UNCAPPED": 249,
	"ATTRIBUTE_CROWD_CONTROL_REDUCTION": 702, "ATTRIBUTE_CROWD_CONTROL_RESISTANCE": 1291,
	"ATTRIBUTE_CUSTOM_TARGET_WEIGHT": 458, "ATTRIBUTE_DAMAGE_ABSORB_PERCENT": 257,
	"ATTRIBUTE_DAMAGE_BONUS_FROM_NEPHALEM_GLORY": 1381, "ATTRIBUTE_DAMAGE_CAP_PERCENT": 681,
	"ATTRIBUTE_DAMAGE_DEALT_PERCENT_BONUS": 244, "ATTRIBUTE_DAMAGE_DELTA_TOTAL": 213,
	"ATTRIBUTE_DAMAGE_DONE_REDUCTION_PERCENT": 1060, "ATTRIBUTE_DAMAGE_MIN_TOTAL": 216,
	"ATTRIBUTE_DAMAGE_PERCENT_ALL_FROM_SKILLS": 221, "ATTRIBUTE_DAMAGE_PERCENT_BONUS_VS_ELITES": 1129,
	"ATTRIBUTE_DAMAGE_PERCENT_REDUCTION_FROM_ELITES": 1126,
	"ATTRIBUTE_DAMAGE_PERCENT_REDUCTION_FROM_MELEE": 1124,
	"ATTRIBUTE_DAMAGE_PERCENT_REDUCTION_FROM_RANGED": 1123,
	"ATTRIBUTE_DAMAGE_PERCENT_REDUCTION_FROM_TYPE": 1127, "ATTRIBUTE_DAMAGE_TYPE_COST_REDUCTION_PERCENT": 736,
	"ATTRIBUTE_DAMAGE_TYPE_OVERRIDE": 561, "ATTRIBUTE_DEXTERITY": 11, "ATTRIBUTE_DEXTERITY_BONUS": 19,
	"ATTRIBUTE_DEXTERITY_BONUS_PERCENT": 23, "ATTRIBUTE_DEXTERITY_TOTAL": 15, "ATTRIBUTE_DISABLED": 851,
	"ATTRIBUTE_DODGE_CHANCE_BONUS": 275, "ATTRIBUTE_DOES_NO_DAMAGE": 659,
	"ATTRIBUTE_DONT_UPDATE_CAMERA_WHILE_ATTACHED": 1361, "ATTRIBUTE_DROPS_NO_LOOT": 476,
	"ATTRIBUTE_DUELING": 1296, "ATTRIBUTE_ELEMENTAL_EFFECT_AMPLITUDE_BONUS": 1347,
	"ATTRIBUTE_ELEMENTAL_EFFECT_DURATION_BONUS": 1348, "ATTRIBUTE_ELEMENTAL_EFFECT_PROC_CHANCE_BONUS": 1349,
	"ATTRIBUTE_ELITE_ENGAGED": 1283, "ATTRIBUTE_ENRAGED": 325, "ATTRIBUTE_EXPERIENCE_BONUS_NO_PENALTY": 81,
	"ATTRIBUTE_EXPERIENCE_BONUS_PCT": 78, "ATTRIBUTE_EXPERIENCE_BONUS_PCT_HANDICAP": 79,
	"ATTRIBUTE_EXPERIENCE_BONUS_PCT_SUPER_SCALAR": 1326, "ATTRIBUTE_FEARED": 555, "ATTRIBUTE_FEAR_IMMUNE": 556,
	"ATTRIBUTE_FORCED_MOVE": 1396, "ATTRIBUTE_FORCE_NO_DEATH_ANIMATION": 857,
	"ATTRIBUTE_FRAILTY_HEALTH_THRESHOLD": 748, "ATTRIBUTE_FREEZE_IMMUNE": 309, "ATTRIBUTE_FREE_CAST": 744,
	"ATTRIBUTE_FREE_CAST_ALL": 745, "ATTRIBUTE_FROZEN": 663, "ATTRIBUTE_GETHIT_IMMUNE": 327,
	"ATTRIBUTE_GHOSTED": 1214, "ATTRIBUTE_GIZMOS_IGNORE_CANT_START_DISPLAYED_POWERS": 672, "ATTRIBUTE_GOLD": 49,
	"ATTRIBUTE_GOLD_FIND": 50, "ATTRIBUTE_GOLD_FIND_UNCAPPED": 51, "ATTRIBUTE_GOLD_PICKUP_RADIUS": 1071,
	"ATTRIBUTE_GRANTS_NO_XP": 477, "ATTRIBUTE_HAS_DROPPED_SPECIAL_LOOT": 1301,
	"ATTRIBUTE_HAS_INFINITE_SHRINE_BUFFS": 1358, "ATTRIBUTE_HEALING_SUPPRESSED": 139,
	"ATTRIBUTE_HEALING_WELL_RESTORES_RESOURCE": 76, "ATTRIBUTE_HEALTH_COST_DISCOUNT": 746,
	"ATTRIBUTE_HEALTH_GLOBE_BONUS_CHANCE": 82, "ATTRIBUTE_HEALTH_GLOBE_BONUS_HEALTH": 86,
	"ATTRIBUTE_HEALTH_POTION_AFFECTS_ALLIES_PERCENT": 743, "ATTRIBUTE_HIDDEN": 434,
	"ATTRIBUTE_HITPOINTS_CUR": 115, "ATTRIBUTE_HITPOINTS_FROZEN": 138,
	"ATTRIBUTE_HITPOINTS_MAX_PERCENT_BONUS": 134, "ATTRIBUTE_HITPOINTS_MAX_PERCENT_BONUS_ITEM": 135,
	"ATTRIBUTE_HITPOINTS_MAX_PERCENT_BONUS_MULTIPLICATIVE": 136, "ATTRIBUTE_HITPOINTS_MAX_TOTAL": 124,
	"ATTRIBUTE_HITPOINTS_ON_HIT": 347, "ATTRIBUTE_HITPOINTS_ON_KILL": 348,
	"ATTRIBUTE_HITPOINTS_ON_KILL_REDUCTION_PERCENT": 349, "ATTRIBUTE_HITPOINTS_ON_KILL_TOTAL": 350,
	"ATTRIBUTE_HITPOINTS_REGEN_BONUS_PERCENT": 129, "ATTRIBUTE_HITPOINTS_REGEN_PER_SECOND": 126,
	"ATTRIBUTE_HITPOINTS_REGEN_PER_SECOND_BONUS": 127,
	"ATTRIBUTE_HITPOINTS_REGEN_PER_SECOND_BONUS_FROM_SKILLS": 128,
	"ATTRIBUTE_HITPOINTS_REGEN_PER_SECOND_SUBTOTAL": 130, "ATTRIBUTE_HITPOINTS_REGEN_REDUCTION_PERCENT": 131,
	"ATTRIBUTE_HIT_PERCENT": 192, "ATTRIBUTE_HUNTER": 1407, "ATTRIBUTE_IGNORE_LURE": 1281,
	"ATTRIBUTE_ILLUSION": 1378, "ATTRIBUTE_IMMOBOLIZED": 295, "ATTRIBUTE_IMMUNE_TO_KNOCKBACK": 296,
	"ATTRIBUTE_IMMUNITY": 293, "ATTRIBUTE_INTELLIGENCE": 12, "ATTRIBUTE_INTELLIGENCE_BONUS": 20,
	"ATTRIBUTE_INTELLIGENCE_BONUS_PERCENT": 24, "ATTRIBUTE_INTELLIGENCE_TOTAL": 16,
	"ATTRIBUTE_INVULNERABLE": 105, "ATTRIBUTE_IN_COMBAT": 546, "ATTRIBUTE_IN_TIERED_LOOT_RUN_LEVEL": 1394,
	"ATTRIBUTE_IS_LURE_ENABLED": 1280, "ATTRIBUTE_IS_ROOTED": 684, "ATTRIBUTE_IS_VENDOR_BOUGHT": 402,
	"ATTRIBUTE_ITEM_POWER_PASSIVE": 1288, "ATTRIBUTE_LEVEL": 57, "ATTRIBUTE_LEVEL_CAP": 58,
	"ATTRIBUTE_MAGIC_FIND_UNCAPPED": 61, "ATTRIBUTE_MAIN_HAND_WEAPON_HIDDEN": 1105,
	"ATTRIBUTE_MANA_GAINED_FROM_GLOBES_PERCENT": 91, "ATTRIBUTE_MAX_TURN_ACCEL_SCALAR": 1090,
	"ATTRIBUTE_MAX_TURN_DECCEL_SCALAR": 1091, "ATTRIBUTE_MONSTER_PLAY_GETHIT_BONUS": 760,
	"ATTRIBUTE_MOVEMENT_BONUS_RUN_SPEED": 186, "ATTRIBUTE_MOVEMENT_SCALAR": 171,
	"ATTRIBUTE_MOVEMENT_SCALAR_CAP": 187, "ATTRIBUTE_MOVEMENT_SCALAR_REDUCTION_PERCENT": 750,
	"ATTRIBUTE_MOVEMENT_SCALAR_TOTAL": 185, "ATTRIBUTE_MOVEMENT_SCALAR_UNCAPPED_BONUS": 184,
	"ATTRIBUTE_MULTIPLICATIVE_DAMAGE_PERCENT_BONUS": 1442,
	"ATTRIBUTE_MULTIPLICATIVE_DAMAGE_PERCENT_BONUS_AGAINST_CC_TARGET": 1447,
	"ATTRIBUTE_MULTIPLICATIVE_DAMAGE_PERCENT_BONUS_AGAINST_SLOWED_TARGET": 1448,
	"ATTRIBUTE_MULTIPLICATIVE_DAMAGE_PERCENT_BONUS_FOR_SKILL": 1443,
	"ATTRIBUTE_MULTIPLICATIVE_DAMAGE_PERCENT_BONUS_NO_PETS": 1446,
	"ATTRIBUTE_NECROMANCER_CORPSE_FREE_CASTING": 1456, "ATTRIBUTE_NECROMANCER_CURSED": 1459,
	"ATTRIBUTE_NEGATIVE_HEALTH_GLOBE_SPAWN_CHANCE": 1356, "ATTRIBUTE_NEVER_DEACTIVATES": 1254,
	"ATTRIBUTE_NO_DAMAGE": 112, "ATTRIBUTE_NO_HEALTH_DROP": 1092, "ATTRIBUTE_OFF_HAND_WEAPON_HIDDEN": 1106,
	"ATTRIBUTE_ON_FIRST_HIT_THORNS_PERCENT": 339, "ATTRIBUTE_OVERRIDE_ATTACHED_ANIM": 1357,
	"ATTRIBUTE_PET_TYPE": 475, "ATTRIBUTE_PIERCE_CHARGE": 1386, "ATTRIBUTE_PLATINUM_CAP_REMAINING": 1428,
	"ATTRIBUTE_PLAYER_ALL_ITEMS_INDESTRUCTIBLE": 1211, "ATTRIBUTE_PLAYER_WEAPONCLASS_ANIM_OVERRIDE": 858,
	"ATTRIBUTE_POWERUP_GLOBE_BONUS_CHANCE": 84, "ATTRIBUTE_POWER_BONUS_ATTACK_RADIUS": 1336,
	"ATTRIBUTE_POWER_BUFF_0_VISUAL_EFFECT": 808, "ATTRIBUTE_POWER_CHANNEL_COST_OVERRIDE": 1341,
	"ATTRIBUTE_POWER_COOLDOWN": 357, "ATTRIBUTE_POWER_COOLDOWN_REDUCTION": 1195,
	"ATTRIBUTE_POWER_COOLDOWN_REDUCTION_ALL": 1196, "ATTRIBUTE_POWER_COOLDOWN_REDUCTION_PERCENT": 209,
	"ATTRIBUTE_POWER_COOLDOWN_REDUCTION_PERCENT_ALL": 210,
	"ATTRIBUTE_POWER_COOLDOWN_REDUCTION_PERCENT_ALL_CAPPED": 211, "ATTRIBUTE_POWER_DAMAGE_PERCENT_BONUS": 1191,
	"ATTRIBUTE_POWER_DISABLED": 1065, "ATTRIBUTE_POWER_DURATION_INCREASE": 1197,
	"ATTRIBUTE_POWER_IMMOBILIZED": 297, "ATTRIBUTE_POWER_PRIMARY_RESOURCE_COST_OVERRIDE": 1339,
	"ATTRIBUTE_POWER_RESOURCE_REDUCTION_PERCENT": 1194,
	"ATTRIBUTE_POWER_SECONDARY_RESOURCE_COST_OVERRIDE": 1340, "ATTRIBUTE_PROJECTILE_AMOUNT_BONUS_PERCENT": 579,
	"ATTRIBUTE_PROJECTILE_PASS_THROUGH": 1354, "ATTRIBUTE_PROJECTILE_UNCAPPED_LIFETIME": 1257,
	"ATTRIBUTE_QUEUE_DEATH": 670, "ATTRIBUTE_REDUCED_HEALING_RECEIVED_PERCENT": 75, "ATTRIBUTE_RESISTANCE": 93,
	"ATTRIBUTE_RESISTANCE_PERCENT": 94, "ATTRIBUTE_RESISTANCE_TOTAL": 95, "ATTRIBUTE_RESIST_ALL": 96,
	"ATTRIBUTE_RESIST_PERCENT_ALL": 97, "ATTRIBUTE_RESOURCE_COST_REDUCTION_AMOUNT": 69,
	"ATTRIBUTE_RESOURCE_COST_REDUCTION_PERCENT": 733, "ATTRIBUTE_RESOURCE_COST_REDUCTION_PERCENT_ALL": 735,
	"ATTRIBUTE_RESOURCE_COST_REDUCTION_PERCENT_TOTAL": 734, "ATTRIBUTE_RESOURCE_CUR": 150,
	"ATTRIBUTE_RESOURCE_DEGENERATION_STOPPED": 847, "ATTRIBUTE_RESOURCE_GAIN_BONUS_PERCENT": 1074,
	"ATTRIBUTE_RESOURCE_MAX": 151, "ATTRIBUTE_RESOURCE_MAX_BONUS": 152, "ATTRIBUTE_RESOURCE_MAX_TOTAL": 153,
	"ATTRIBUTE_RESOURCE_ON_HIT_BONUS_PCT": 343, "ATTRIBUTE_RESOURCE_PERCENT": 157,
	"ATTRIBUTE_RESOURCE_REGEN_BONUS_PERCENT": 159, "ATTRIBUTE_RESOURCE_REGEN_PERCENT_PER_SECOND": 165,
	"ATTRIBUTE_RESOURCE_REGEN_PER_SECOND": 158, "ATTRIBUTE_RESOURCE_REGEN_STOP_REGEN": 161,
	"ATTRIBUTE_RESOURCE_TYPE_SECONDARY": 149, "ATTRIBUTE_ROOT_IMMUNE": 759, "ATTRIBUTE_RUNE_A": 690,
	"ATTRIBUTE_RUNE_A_OVERRIDE": 1342, "ATTRIBUTE_RUNE_B": 691, "ATTRIBUTE_RUNE_B_OVERRIDE": 1343,
	"ATTRIBUTE_RUNE_C": 692, "ATTRIBUTE_RUNE_C_OVERRIDE": 1344, "ATTRIBUTE_RUNE_D": 693,
	"ATTRIBUTE_RUNE_D_OVERRIDE": 1345, "ATTRIBUTE_RUNE_E": 694, "ATTRIBUTE_RUNE_E_OVERRIDE": 1346,
	"ATTRIBUTE_RUNNING_RATE": 173, "ATTRIBUTE_SCALE_BONUS": 655, "ATTRIBUTE_SCALE_BONUS_IS_IMMEDIATE": 656,
	"ATTRIBUTE_SET_BONUS_COUNT": 1062, "ATTRIBUTE_SET_ITEM_DISCOUNT": 1355, "ATTRIBUTE_SKILL": 100,
	"ATTRIBUTE_SKILL_BUTTON_FLASH": 1435, "ATTRIBUTE_SKILL_CHARGES": 365, "ATTRIBUTE_SKILL_FROM_ITEM": 101,
	"ATTRIBUTE_SLOW": 319, "ATTRIBUTE_SLOWDOWN_IMMUNE": 326, "ATTRIBUTE_SLOWTIME_DEBUFF": 661,
	"ATTRIBUTE_SPENDING_RESOURCE_HEALS_PERCENT": 73, "ATTRIBUTE_SPRINTING_RATE": 174,
	"ATTRIBUTE_STAGGERED_DAMAGE_DURATION": 147, "ATTRIBUTE_STAGGERED_DAMAGE_FRACTION": 146,
	"ATTRIBUTE_STEALTHED": 720, "ATTRIBUTE_STEAL_HEALTH_PERCENT": 340, "ATTRIBUTE_STRENGTH": 10,
	"ATTRIBUTE_STRENGTH_BONUS": 18, "ATTRIBUTE_STRENGTH_BONUS_PERCENT": 22, "ATTRIBUTE_STRENGTH_TOTAL": 14,
	"ATTRIBUTE_STUNNED": 302, "ATTRIBUTE_STUN_DURATION_BONUS_PERCENT": 312, "ATTRIBUTE_STUN_IMMUNE": 303,
	"ATTRIBUTE_SUMMONED_BY_ACDID": 526, "ATTRIBUTE_SUMMON_COUNT": 668, "ATTRIBUTE_TEAM_OVERRIDE": 104,
	"ATTRIBUTE_THORNS_AOE_RADIUS": 337, "ATTRIBUTE_THORNS_FIXED": 334,
	"ATTRIBUTE_THORNS_FIXED_BONUS_PERCENT": 335, "ATTRIBUTE_THORNS_FIXED_TOTAL": 336,
	"ATTRIBUTE_THORNS_HAS_DAMAGE_TYPE": 338, "ATTRIBUTE_TORNADO_STRAIGHTEN": 1379,
	"ATTRIBUTE_UNINTERRUPTIBLE": 669, "ATTRIBUTE_UNTARGETABLE": 294, "ATTRIBUTE_UNTARGETABLE_BY_PETS": 454,
	"ATTRIBUTE_VITALITY": 13, "ATTRIBUTE_VITALITY_BONUS": 21, "ATTRIBUTE_VITALITY_BONUS_PERCENT": 25,
	"ATTRIBUTE_VITALITY_TOTAL": 17, "ATTRIBUTE_WALKING_RATE": 172, "ATTRIBUTE_WEAPONS_HIDDEN": 1104,
	"ATTRIBUTE_WEAPON_EFFECT_OVERRIDE": 1066, "BUFF_EXCLUSIVE_TYPE_ADVENTURE_MODE_SCROLL": 4,
	"BUFF_EXCLUSIVE_TYPE_COLLECTORS_EDITION_BANNER": 2, "BUFF_EXCLUSIVE_TYPE_COLLECTORS_EDITION_WINGS": 1,
	"BUFF_REMOVAL_REASON_DEATH": 5, "BUFF_REMOVAL_REASON_DEFAULT": 0, "BUFF_REMOVAL_REASON_EXPIRED": 1,
	"BUFF_REMOVAL_REASON_INVALID": -1, "BUFF_REMOVAL_REASON_ITEM_REMOVED": 7,
	"BUFF_REMOVAL_REASON_PLAYER_CANCELLED": 4, "BUFF_REMOVAL_REASON_REPLACED": 2,
	"BUFF_REMOVAL_REASON_RESPECCED": 3, "BUFF_STACKTYPE_ALWAYS": 1, "BUFF_STACKTYPE_EXISTING": 6,
	"BUFF_STACKTYPE_EXTEND": 5, "BUFF_STACKTYPE_LONGEST": 3, "BUFF_STACKTYPE_NEVER": 0,
	"BUFF_STACKTYPE_ONE_PER_SOURCE": 2, "BUFF_STACKTYPE_ONE_PER_SOURCE_REFRESH": 7, "BUFF_STACKTYPE_REFRESH": 4,
	"CET_KILL_MONSTER": 1, "CET_LOW_HEALTH_SURVIVAL": 6, "CROWD_CONTROL_BLIND": 4, "CROWD_CONTROL_CHARM": 5,
	"CROWD_CONTROL_CHILL": 7, "CROWD_CONTROL_FEAR": 2, "CROWD_CONTROL_FORCE_GRIP": 10,
	"CROWD_CONTROL_FREEZE": 3, "CROWD_CONTROL_IMMOBILIZE": 1, "CROWD_CONTROL_KNOCKBACK": 11,
	"CROWD_CONTROL_SLOW": 6, "CROWD_CONTROL_STUN": 0, "DAMAGE_TYPE_ARCANE": 5, "DAMAGE_TYPE_COLD": 3,
	"DAMAGE_TYPE_FIRE": 1, "DAMAGE_TYPE_HOLY": 6, "DAMAGE_TYPE_LIGHTNING": 2, "DAMAGE_TYPE_PHYSICAL": 0,
	"DAMAGE_TYPE_POISON": 4, "DEATH_01": 0, "DEATH_02": 1, "DEATH_FIRE": 4, "DEATH_LIGHTNING": 6,
	"DEATH_POISON": 9, "DEATH_REPLACEMENT_DECAPITATION": 9, "DEATH_REPLACEMENT_FATALITY": 2,
	"DEATH_REPLACEMENT_SPIRIT": 12, "DEATH_SPECIAL": 3, "EC_REASON_UNEQUIPPED": 1, "GEM_AMETHYST": 1,
	"GEM_DIAMOND": 5, "GEM_EMERALD": 2, "GEM_NONE": 0, "GEM_RUBY": 3, "GEM_TOPAZ": 4,
	"GENERIC_AOE_NOVA_DAMAGE_SCALAR": 34, "GENERIC_AOE_NOVA_DAMAGE_TYPE": 33,
	"GENERIC_AOE_NOVA_DOT_DAMAGE_SCALAR": 37, "GENERIC_AOE_NOVA_DOT_DURATION": 38,
	"GENERIC_AOE_NOVA_DOT_PROXY_ACTOR": 39, "GENERIC_AOE_NOVA_EFFECT_GROUP": 36,
	"GENERIC_AOE_NOVA_MAX_CONCURRENT": 40, "GENERIC_AOE_NOVA_RADIUS": 35,
	"GENERIC_AOE_RANDOM_DAMAGE_SCALAR": 80, "GENERIC_AOE_RANDOM_DAMAGE_TYPE": 79,
	"GENERIC_AOE_RANDOM_DOT_DAMAGE_SCALAR": 83, "GENERIC_AOE_RANDOM_DOT_DURATION": 84,
	"GENERIC_AOE_RANDOM_DOT_PROXY_ACTOR": 85, "GENERIC_AOE_RANDOM_EFFECT_GROUP": 82,
	"GENERIC_AOE_RANDOM_MAX_CONCURRENT": 92, "GENERIC_AOE_RANDOM_RADIUS": 81,
	"GENERIC_AOE_RANDOM_SPAWN_COUNT_DELTA": 89, "GENERIC_AOE_RANDOM_SPAWN_COUNT_MIN": 88,
	"GENERIC_AOE_RANDOM_SPAWN_INTERVAL_DELTA": 91, "GENERIC_AOE_RANDOM_SPAWN_INTERVAL_MIN": 90,
	"GENERIC_AOE_RANDOM_SPAWN_RANGE_DELTA": 87, "GENERIC_AOE_RANDOM_SPAWN_RANGE_MIN": 86,
	"GENERIC_AOE_TARGETED_DAMAGE_SCALAR": 50, "GENERIC_AOE_TARGETED_DAMAGE_TYPE": 49,
	"GENERIC_AOE_TARGETED_DOT_DAMAGE_SCALAR": 53, "GENERIC_AOE_TARGETED_DOT_DURATION": 54,
	"GENERIC_AOE_TARGETED_DOT_PROXY_ACTOR": 55, "GENERIC_AOE_TARGETED_EFFECT_GROUP": 52,
	"GENERIC_AOE_TARGETED_MAX_CONCURRENT": 56, "GENERIC_AOE_TARGETED_RADIUS": 51,
	"GENERIC_PIE_SHOCKWAVE_ANGLE": 19, "GENERIC_PIE_SHOCKWAVE_DAMAGE_SCALAR": 18,
	"GENERIC_PIE_SHOCKWAVE_DAMAGE_TYPE": 17, "GENERIC_PIE_SHOCKWAVE_EFFECT_GROUP": 25,
	"GENERIC_PIE_SHOCKWAVE_KNOCKBACK_HEIGHT": 24, "GENERIC_PIE_SHOCKWAVE_KNOCKBACK_MAGNITUDE": 23,
	"GENERIC_PIE_SHOCKWAVE_PULSE_COUNT": 21, "GENERIC_PIE_SHOCKWAVE_PULSE_INTERVAL": 22,
	"GENERIC_PIE_SHOCKWAVE_RADIUS": 20, "GENERIC_PROJECTILE2_COUNT": 8, "GENERIC_PROJECTILE2_DAMAGE_SCALAR": 14,
	"GENERIC_PROJECTILE2_DAMAGE_TYPE": 13, "GENERIC_PROJECTILE2_SPEED": 9,
	"GENERIC_PROJECTILE2_SPREAD_ANGLE": 10, "GENERIC_PROJECTILE2_TRAVEL_DISTANCE": 15,
	"GENERIC_PROJECTILE2_WAVE_COUNT": 11, "GENERIC_PROJECTILE2_WAVE_INTERVAL": 12,
	"GENERIC_PROJECTILE_COUNT": 0, "GENERIC_PROJECTILE_DAMAGE_SCALAR": 6, "GENERIC_PROJECTILE_DAMAGE_TYPE": 5,
	"GENERIC_PROJECTILE_SPEED": 1, "GENERIC_PROJECTILE_SPREAD_ANGLE": 2,
	"GENERIC_PROJECTILE_TRAVEL_DISTANCE": 7, "GENERIC_PROJECTILE_WAVE_COUNT": 3,
	"GENERIC_PROJECTILE_WAVE_INTERVAL": 4, "HC_ENCHANTRESS": 3, "HC_NONE": 0, "HC_SCOUNDREL": 2,
	"HC_TEMPLAR": 1, "HEAL_TYPE_DIRECT": 0, "HEAL_TYPE_DIRECT_OVER_TIME": 1, "HEAL_TYPE_ON_HIT": 10,
	"HEAL_TYPE_REGEN": 8, "ITEM_EFFECT_TYPE_ARCANE": 5, "ITEM_EFFECT_TYPE_CAST_SPEED_BONUS": 12,
	"ITEM_EFFECT_TYPE_FIRE": 3, "ITEM_EFFECT_TYPE_LIGHTNING": 1, "ITEM_EFFECT_TYPE_WIZARD_DAMAGE": 14,
	"ITL_1_HAND": 9, "ITL_2_HAND": 10, "ITL_AXE": 3, "ITL_BOW": 13, "ITL_COMBAT_STAFF": 78, "ITL_CROSSBOW": 14,
	"ITL_DAGGER": 7, "ITL_GEM": 37, "ITL_GOLD": 46, "ITL_HAND_CROSSBOW": 86, "ITL_HEALTH_GLYPH": 83,
	"ITL_MACE": 5, "ITL_MIGHTY_WEAPON": 93, "ITL_POLEARM": 8, "ITL_SCYTHE": 133, "ITL_SHIELD": 26,
	"ITL_SHIELD_CRUSADER": 119, "ITL_SHRINE_GLYPH": 117, "ITL_SPEAR": 24, "ITL_SWORD": 4,
	"KNOCKBACK_DIRECTION": 2, "KNOCKBACK_FROM_ATTACKER": 1, "KNOCKBACK_FROM_PLACE": 3, "KNOCKBACK_NONE": 0,
	"MF_FALLEN": 1, "MR_CHAMPION": 1, "MT_BEAST": 2, "MT_DEMON": 1, "MT_UNDEAD": 0, "NUM_DAMAGE_TYPES": 7,
	"NUM_HIRELING_CLASSES": 4, "PDM_DOT": 4, "PDM_MAGIC": 3, "PDM_MELEE": 1, "PDM_RANGED": 2, "PDM_THORNS": 5,
	"PDM_UNKNOWN": 0, "PETTYPE_COMPANION": 25, "PETTYPE_GENERIC_PET_0": 10, "PETTYPE_GENERIC_PET_1": 11,
	"PETTYPE_GENERIC_PET_2": 12, "PETTYPE_GENERIC_PET_3": 13, "PETTYPE_GENERIC_PET_4": 14,
	"PETTYPE_GENERIC_PET_5": 15, "PETTYPE_GENERIC_PET_6": 16, "PETTYPE_GENERIC_STATIC_PET_0": 17,
	"PETTYPE_GENERIC_STATIC_PET_1": 18, "PETTYPE_GENERIC_STATIC_PET_2": 19, "PETTYPE_GENERIC_STATIC_PET_3": 20,
	"PETTYPE_GENERIC_STATIC_PET_4": 21, "PETTYPE_GENERIC_STATIC_PET_5": 22, "PETTYPE_GENERIC_STATIC_PET_6": 23,
	"PETTYPE_HIRELING_PROXY": 26, "PETTYPE_ITEM_PROC_PET_0": 28, "PETTYPE_ITEM_PROC_PET_1": 29,
	"PETTYPE_ITEM_PROC_PET_SET_05": 54, "PETTYPE_ITEM_PROC_PET_SET_11": 60, "PETTYPE_ITEM_PROC_PET_SET_13": 62,
	"PETTYPE_ITEM_PROC_PET_SET_14": 63, "PETTYPE_ITEM_PROC_PET_SET_15": 64, "PETTYPE_ITEM_PROC_PET_SET_17": 66,
	"PETTYPE_ITEM_PROC_PET_SET_18": 67, "PETTYPE_ITEM_PROC_PET_SLOT_PLAYER_LEFT_HAND": 33,
	"PETTYPE_ITEM_PROC_PET_SLOT_PLAYER_RIGHT_FINGER": 40, "PETTYPE_NECROMANCER_SIMULACRUM": 6,
	"PETTYPE_NECROMANCER_SKELETON_MAGE_DECAY": 7, "PETTYPE_NONE": -1, "PETTYPE_WIZARDMIRRORIMAGE": 1,
	"PLAYER_CLASS_BARBARIAN": 1, "PLAYER_CLASS_CRUSADER": 5, "PLAYER_CLASS_DEMONHUNTER": 0,
	"PLAYER_CLASS_MONK": 4, "PLAYER_CLASS_NECROMANCER": 6, "PLAYER_CLASS_WITCHDOCTOR": 3,
	"PLAYER_CLASS_WIZARD": 2, "PROJECTILE_HIT_ALL_ACTORS": 2, "PROJECTILE_HIT_NO_ACTORS": 0,
	"PROJECTILE_HIT_NO_MONSTERS": 1, "RESOURCE_TYPE_ARCANUM": 1, "RESOURCE_TYPE_COUNT": 9,
	"RESOURCE_TYPE_DISCIPLINE": 6, "RESOURCE_TYPE_ESSENCE": 8, "RESOURCE_TYPE_FAITH": 7,
	"RESOURCE_TYPE_FURY": 2, "RESOURCE_TYPE_HATRED": 5, "RESOURCE_TYPE_INVALID": -1, "RESOURCE_TYPE_MANA": 0,
	"RESOURCE_TYPE_SPIRIT": 3, "ROPE_POSITION_CHEST": 1, "ROPE_POSITION_DEFAULT": 0,
	"ROPE_POSITION_EXPLOSION": 15, "ROPE_POSITION_HEAD": 7, "ROPE_POSITION_LEFT_HAND": 3,
	"ROPE_POSITION_MOUTH": 2, "ROPE_POSITION_PELVIS": 10, "ROPE_POSITION_RIGHT_HAND": 4, "RUNE_TYPE_A": 0,
	"RUNE_TYPE_B": 1, "RUNE_TYPE_C": 2, "RUNE_TYPE_D": 3, "RUNE_TYPE_E": 4, "RUNE_TYPE_INVALID": -1,
	"RUNE_TYPE_NONE": 6, "SLOT_HIRELING_LEFT_FINGER": 25, "SLOT_HIRELING_LEFT_HAND": 21,
	"SLOT_HIRELING_NECK": 23, "SLOT_HIRELING_RIGHT_FINGER": 24, "SLOT_HIRELING_SPECIAL": 22,
	"SLOT_PLAYER_BODYSLOT_END": 14, "SLOT_PLAYER_BODYSLOT_START": 1, "SLOT_PLAYER_HEAD": 1,
	"SLOT_PLAYER_LEFT_FINGER": 12, "SLOT_PLAYER_LEFT_HAND": 4, "SLOT_PLAYER_NECK": 13,
	"SLOT_PLAYER_RIGHT_FINGER": 11, "SLOT_PLAYER_RIGHT_HAND": 3, "SNO_NONE": -1,
	"TAG_ACTOR_ANIMATION_BURROW_OUT": 410624, "TAG_ACTOR_ANIMATION_CLOSING": 70448,
	"TAG_ACTOR_ANIMATION_EMOTE_01": 86016, "TAG_ACTOR_ANIMATION_EMOTE_IDLE": 410120,
	"TAG_ACTOR_ANIMATION_EMOTE_LOOK_1": 426720, "TAG_ACTOR_ANIMATION_GETTING_SUMMONED": 70097,
	"TAG_ACTOR_ANIMATION_GETTING_SUMMONED_03": 409664, "TAG_ACTOR_ANIMATION_GETTING_SUMMONED_04": 409680,
	"TAG_ACTOR_ANIMATION_GIZMO_STATE_1": 70160, "TAG_ACTOR_ANIMATION_GRAB_IDLE": 71200,
	"TAG_ACTOR_ANIMATION_INVALID": -1, "TAG_ACTOR_ANIMATION_KNOCK_BACK": 71168,
	"TAG_ACTOR_ANIMATION_NEUTRAL": 69632, "TAG_ACTOR_ANIMATION_NORMAL_ATTACK_01": 69776,
	"TAG_ACTOR_ANIMATION_NORMAL_ATTACK_02": 69792, "TAG_ACTOR_ANIMATION_NORMAL_ATTACK_02_END": 69794,
	"TAG_ACTOR_ANIMATION_NORMAL_ATTACK_03_END": 69810, "TAG_ACTOR_ANIMATION_NORMAL_ATTACK_03_START": 69809,
	"TAG_ACTOR_ANIMATION_SCRIPTED_EVENT_1": 70912, "TAG_ACTOR_ANIMATION_SCRIPTED_EVENT_3": 70944,
	"TAG_ACTOR_ANIMATION_SCRIPTED_EVENT_5": 70976, "TAG_ACTOR_ANIMATION_SPAWN_1": 411648,
	"TAG_ACTOR_ANIMATION_SPAWN_2": 411653, "TAG_ACTOR_ANIMATION_SPAWN_3": 411664,
	"TAG_ACTOR_ANIMATION_SPAWN_4": 411669, "TAG_ACTOR_ANIMATION_SPAWN_FROM_GROUND": 291072,
	"TAG_ACTOR_ANIMATION_SPECIAL_ATTACK_01": 69904, "TAG_ACTOR_ANIMATION_SPECIAL_ATTACK_03": 69936,
	"TAG_ACTOR_ANIMATION_SPECIAL_ATTACK_11": 90208, "TAG_ACTOR_ANIMATION_SPECIAL_ATTACK_12": 90224,
	"TAG_ACTOR_ANIMATION_SPECIAL_ATTACK_13": 90240, "TAG_ACTOR_ANIMATION_SPECIAL_ATTACK_14": 90256,
	"TAG_ACTOR_ANIMATION_SPECIAL_ATTACK_15": 90368, "TAG_ACTOR_ANIMATION_SPECIAL_ATTACK_22": 90480,
	"TAG_ACTOR_ANIMATION_SPECIAL_ATTACK_32": 90656, "TAG_ACTOR_ANIMATION_SPECIAL_ATTACK_34": 90688,
	"TAG_ACTOR_ANIMATION_SPECIAL_ATTACK_35": 90704, "TAG_ACTOR_ANIMATION_SPECIAL_ATTACK_36": 90720,
	"TAG_ACTOR_ANIMATION_TURN": 79168, "TEAM_MONSTER_0": 10, "TEAM_MONSTER_1": 11, "TEAM_MONSTER_FIRST": 10,
	"TEAM_NEUTRAL": 1, "TEAM_PLAYER_0": 2, "TEAM_PLAYER_FIRST": 2, "TEAM_PLAYER_LAST": 9, "TEAM_SCENERY": 0,
	"WEAPONCLASS_1HSWING": 1, "WEAPONCLASS_1HTHRUST": 2, "WEAPONCLASS_DUALWIELD": 9,
	"WEAPONCLASS_DUALWIELD_FIST_FIST": 14, "WEAPONCLASS_HTH": 0, "WEAPONCLASS_ON_HORSE": 27
}
