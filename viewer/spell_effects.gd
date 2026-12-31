extends RefCounted
## The game's built-in spell effects a monster's power names in its SpellFunc tags (braki2 245 and its
## companion description 245_spell_effects.md): what a power without a script of its own does, run at
## its slots' moments. Create (0x50011) and Begin (0x50010) when the power starts, SpellFunc 0 (0x50020)
## at its contact, End (0x50040) when its animation is over, Interrupted (0x50041) when it is cut short
## (braki2 248). A power whose contact effect is a plain blow or a shot (0x1000, 0x7000 and their kin)
## keeps the engine's own (main.gd _monster_lands / _monster_shot); every other known effect is done
## here and replaces the blow, and the values the game has no effect for do nothing.
##
## The monster's states these effects set live in its meta "spell" (a Dictionary): "burrow" (under
## ground: invulnerable, untargetable, its model hidden when the power hides it), "stealth"
## (untargetable), "guard" (invulnerable and untargetable a while: a leap out, an invulnerable
## animation), "enraged_until", "shield" ([hit points, how much each absorbed point costs]),
## "pulse" (a running breath, whirlwind or burst: its token). main.gd reads them (spell_invulnerable,
## spell_untargetable, spell_absorb) and the brains' conditions 30 to 33, 44 and 45 (_target_facts).
## Targets are the hero only (who else a monster may hit is braki2 246).

const SkillsLib := preload("res://viewer/skills.gd")
const Alive := preload("res://viewer/alive.gd")
const BrainsLib := preload("res://viewer/brains.gd")
const PowerRulesLib := preload("res://viewer/power_rules.gd")
const CHARGE_MOST := 60.0  # units of way a charge that paths may go (a steered charge's limit)

const SLOT_BEGIN := 0x50010
const SLOT_CREATE := 0x50011
const SLOT_CONTACT0 := 0x50020
const SLOT_CONTACT1 := 0x50030
const SLOT_END := 0x50040
const SLOT_INTERRUPTED := 0x50041
const SLOTS := [SLOT_BEGIN, SLOT_CREATE, SLOT_CONTACT0, SLOT_CONTACT1, SLOT_END, SLOT_INTERRUPTED]

## Contact effects the engine's own blow or shot already does (left to main.gd).
const ENGINE_CONTACTS := [0x1000, 0x7000, 0xE3010, 0x52880, 0xF2800, 0x9000]
## Values the game has no effect for (the description's section 9): the power is a plain animation.
const NONE := [0x3E000, 0xF2301, 0xF2302, 0x5A000, 0xC4000, 0x1B000]
## The effects done here (_run); any other value keeps the engine's blow or shot at its contact and is
## not a reason to cast in place.
const DONE := [0x6000, 0x4C000, 0xF3000, 0xF2001, 0x40000, 0xF3101, 0x8800, 0x42000, 0x54101, 0x2000, 0x22000,
		0x3D000, 0x3C200, 0x3C000, 0x50000, 0x19800, 0x2E100, 0x54A00, 0x54A80, 0x4D000, 0xF2700, 0xE4941, 0x4E000,
		0x54AE3, 0xF3001, 0x2E110, 0x54A40, 0x4F000, 0x54AE2, 0xF3002, 0xE4940, 0xF3300, 0xF3684, 0xF2701, 0x2E200,
		0x2E210, 0xE4311, 0x51000, 0xE6300, 0xF0D00, 0x52000, 0xE6100, 0x2400, 0x52900, 0xE4971, 0x2C000, 0x2B000,
		0xF2803, 0xE8000, 0xF3102, 0xC3000, 0x54100, 0xF2280, 0x2F000, 0x2F010, 0xE7000, 0xE4700, 0xE7001, 0xE4701,
		0xE4300, 0xE4301, 0xE4320,
		0x31000, 0x31008, 0x31010, 0x41000, 0x36500, 0xF0E00, 0x4B000, 0x2E000, 0x2E001, 0xE4650,
		0x4F100, 0xF2290, 0xF1001, 0xF1002,
		0x55000, 0x55010, 0xE4500, 0x528B0, 0xE4970, 0x52800, 0x4A800, 0xF3100, 0xE4960, 0xE4962, 0xE8010,
		0xF3302, 0xF3303, 0xE4972]
## Postures (a zombie kneeling to eat and standing up): run when its brain chooses the power, not as a cast.
const POSTURES := {0x55000: 2, 0x55010: 0}
## Impacts of a monster's shot where it lands (main.gd _monster_shot).
const IMPACTS := [0x22001]
## The summonings among them (a summon power that names one is cast in place: main.gd _casts_in_place).
const SUMMONS := [0x31000, 0x31008, 0x31010, 0x41000, 0x36500, 0xF0E00, 0x4B000, 0x2E000, 0x2E001, 0xE4650, 0x50000]
const TURNS_IN_GROUP := 0x2E001
## The values that rewrite a leap's or a charge's landing (Create, Begin) or start a charge: such a power
## moves its monster (leap), as does a power of a special walk's template.
const LANDINGS := [0x4F100, 0xF2290, 0xF1001, 0xF1002, 0xF0D00, 0x54100]

# power tags (the description's names)
const TAG_BUFF_MIN := 0x513C0          # Buff Duration Min (seconds, default 15)
const TAG_BUFF_DELTA := 0x513D0
const TAG_DURATION_MIN := 0xA7381      # Duration Min (seconds)
const TAG_DURATION_DELTA := 0xA7382
const TAG_SHIELD_HP := 0x51360         # Hitpoints That Shield Can Absorb
const TAG_REFRESH := 0xA0141           # Debuff Refresh Interval In Seconds (a breath's pulse)
const TAG_WHIRL_MIN := 0x58420         # Whirlwind Duration Min (default 1 s)
const TAG_WHIRL_DELTA := 0x58430
const TAG_WHIRL_PULSE := 0x58410       # Whirlwind Attack Pulse Rate (default 1 s)
const TAG_BURST_EVERY := 0x514E0       # Blizzard Time Between Updates (default 1 s)
const TAG_HIDES := 0xAE000             # Burrow Hides Actor
const TAG_SF0 := 0x41100               # Script Formula 0 (and on by 0x10)
const BUFF_DEFAULT := 15.0
const KNOCK_CHARGE := 8.0              # a charge's hit knocks back this far (the description)
const KNOCK_POUND := 16.0
const WHIRL_PULSE_OURS := 0.5          # the Skeleton King's pulse: its "continue" animation's length (not read: ours)
const SHIFT_NEAR := 6.0                # a teleport lands this far from the hero (ours: the AI's point is not read)
const KNOCK_DEFAULT := 15.0          # the knockback magnitude tag's default (main.gd KNOCKBACK)
const REACH_DEFAULT := 6.5           # main.gd MONSTER_REACH
const BREATH_MOST := 10.0            # a breath not stopped by its power's End ends after this (ours)
const TAG_SUMMON_COUNT := 0x512A0    # Skeleton Summon Count Per Summon (default 2; -1: the monster file's)
const TAG_SUMMON_ALIVE := 0x512A1    # Skeleton Summon Max Count (-1: the monster file's)
const TAG_SUMMON_TOTAL := 0x512A2    # Skeleton Summon Max Total Count
const TAG_SUMMON_LIFE := 0x50D70     # Summoned Actor Life Duration (seconds; < 0: the monster file's)
const TAG_CRYPT_KIDS := 0x512C0      # Num Crypt Kids To Spawn (default 2)
const TAG_LACUNI_OFFSET := 0xA7340   # Lacuni Leap Target Offset
const TAG_LEAP_MIN := 0xAD008        # Leap Distance Min / Max
const TAG_LEAP_MAX := 0xAD009
const TAG_LEAP_HEIGHT := 0x51220     # Special Walk Trajectory Height
const SUMMON_NEAR := Vector2(3.0, 7.0)  # a summon comes out this far from its summoner (ours: the summon spot search)
const SUMMON_MOST := 20             # one summoner brings at most this many over its life (ours, as main.gd's)
const VOMIT_AHEAD := 7.0
const WALL_EVERY := 0.15            # a wall spits one every 9 ticks
const POD_EVERY := 0.5              # a spore pod every 30 ticks
const KID_EVERY := 0.067            # a crypt kid every 4 ticks
const UNIQUE_SUMMON_DELAY := 0.4    # a unique's summons appear 24 ticks after
const RESURRECT_REACH := 40.0
const LEAP_STOP := 3.0              # a leap or charge with no landing of its own ends this short of the hero (ours)
const LEAP_HEIGHT := 4.0            # a leap's arc with no height of its own (ours); a charge runs on the ground
const LEAP_SPEED := 30.0            # a leap with no animation flies this fast (ours)
const LACUNI_OFFSET := 5.0          # (ours, when the power has none)
const TAG_DAMAGE_PERCENT := 0x50C00 # Damage Percent All
const TAG_SPEED_PERCENT := 0x510E0  # Movement Speed Percent Increase Min
const TAG_SHIELD_PERCENT := 0x51361 # Percent of Damage That Shield Can Absorb
const TAG_SHOUT_RADIUS := 0xA7200   # Fallen Champion Leader Shout Effect Radius
const TAG_SHOUT_SECONDS := 0xA7201  # Leader Shout Duration (default 1 s)
const TAG_ROOT_SECONDS := 0x51410   # Root Duration (default 1 s)
const TAG_ARM_RANGE_MIN := 0xA7401  # Portal Spawn Range Min / Delta (a creep mob's arm)
const TAG_ARM_RANGE_DELTA := 0xA7402
const TAG_ARM_EVERY := 0x50CE0      # Poison Cloud Interval Duration (default 0.25 s)
const SHOUT_RADIUS := 30.0          # (ours, when the power has none)
const EMPOWER_REACH := 30.0         # a shaman empowers the nearest ally this near (ours: the AI's target)
const WEB_RADIUS := 6.0             # a web's slow reaches this far (ours: its actor's own power not read)
const WEB_SLOW := 0.5
const WEB_SECONDS := 5.0
const ARM_MOST := 3.0               # an arm not ended by its power ends after this (ours)
const ARM_STRIKES := "Power\\CreepMob_Creeper_Attack.pow"  # the power a creep mob's arm strikes with (a fixed link of the game's)
const ARM_FLIGHT := 0.5             # the arm's projectile flies this long (ours)
const WRECK_REACH := 7.0            # a brickhouse smashes what is this near before it (85 degrees aside)
const WRECK_EVERY := 0.1            # checked every 6 ticks

var main  # main.gd (untyped: its own members are read)
var funcs_of := {}  # power -> {slot tag: value}


func _init(owner: Node) -> void:
	main = owner


func _g() -> Object:
	return main.call("_native_game")


## The SpellFunc values of a power ({slot tag: value}, the zero ones left out), read once.
func funcs(power: String) -> Dictionary:
	if power.is_empty():
		return {}
	if not funcs_of.has(power):
		var out := {}
		var g := _g()
		if g != null and bool(g.call("has", power)):
			for t: int in SLOTS:
				var v := SkillsLib._number_tag(g, power, t)
				if v > 0:
					out[t] = v
		funcs_of[power] = out
	return funcs_of[power]


## Its brain chose the power (main.gd _step_brain): a posture is taken at once, wherever it stands.
## A fight's act (`kind` attack, ranged, cast, summon) stands a kneeling one up first.
func chosen(piece: Node3D, power: String, kind: String) -> void:
	if int(piece.get_meta("posture", 0)) != 0 and kind != "idle" and not _is_posture(power):
		_posture(piece, 0)
	for t: int in funcs(power):
		var v := int(funcs(power)[t])
		if POSTURES.has(v) and t != SLOT_INTERRUPTED:
			_posture(piece, int(POSTURES[v]))


func _is_posture(power: String) -> bool:
	for t: int in funcs(power):
		if POSTURES.has(int(funcs(power)[t])):
			return true
	return false


## Its weapon class (0 hand to hand, 2 the eating set: main.gd _act_animation picks that set's animations)
## and its idle in it, looped.
func _posture(piece: Node3D, weapon_class: int) -> void:
	if int(piece.get_meta("posture", 0)) == weapon_class and weapon_class == 0:
		return
	piece.set_meta("posture", weapon_class)
	main.call("_posture_idle", piece)


## Whether a shot of the power has an impact of ours where it lands.
func impacts(power: String) -> bool:
	return int(funcs(power).get(SLOT_CONTACT1, 0)) in IMPACTS


## The shot landed at `at` (hit or not).
func impact(piece: Node3D, power: String, at: Vector3) -> void:
	match int(funcs(power).get(SLOT_CONTACT1, 0)):
		0x22001:  # a web where it lands: whoever stands in it is slowed while it lasts
			var seconds := _seconds(power, TAG_DURATION_MIN, TAG_DURATION_DELTA, WEB_SECONDS)
			var web := {"until": _now() + seconds}
			_web_tick(web, at)


func _web_tick(web: Dictionary, at: Vector3) -> void:
	if _now() > float(web["until"]):
		return
	if _hero_near(at, WEB_RADIUS):
		main.call("control_hero", "slow", 0.6, WEB_SLOW)
	main.get_tree().create_timer(0.5).timeout.connect(_web_tick.bind(web, at))


## Whether the power summons by one of its effects (main.gd _casts_in_place: cast in place, not our
## name-guessed summoning).
func summons(power: String) -> bool:
	for t: int in funcs(power):
		if int(funcs(power)[t]) in SUMMONS:
			return true
	return false


## Whether the power has an End effect (run when its animation is over: main.gd _spell_end).
func has_end(power: String) -> bool:
	return funcs(power).has(SLOT_END)


## The monster died: its powers' states end with it (seen again, not hidden; no shield, no pulse).
static func died(piece: Node3D) -> void:
	var s: Dictionary = piece.get_meta("spell")
	if bool(s.get("hidden", false)):
		for c: Node in piece.get_children():
			if c is Node3D and c.has_meta("spell_was_visible"):
				(c as Node3D).visible = bool(c.get_meta("spell_was_visible"))
				c.remove_meta("spell_was_visible")
	piece.set_meta("spell", {"token": int(s.get("token", 0))})


## Whether a power our name reading leaves standing (an eating, a burrowing, a shield, a rage) does
## something of its own at its slots: it is cast where the monster stands.
func casts_in_place(power: String) -> bool:
	for t: int in funcs(power):
		var v: int = funcs(power)[t]
		if v in DONE and not (v in [0xC3000, 0xF2280, 0xE8010]) and not (v in LANDINGS) and not POSTURES.has(v):  # (a look, an aim, a posture: no cast)
			return true
	return false


## The power starts (its Create, then its Begin). A posture held stands up for any other power.
func begin(piece: Node3D, power: String) -> void:
	var f := funcs(power)
	if int(piece.get_meta("posture", 0)) != 0 and not _is_posture(power):
		_posture(piece, 0)
	if state(piece).has("arm"):  # an arm out of the ground goes back as its next power starts
		_stop(piece, "arm")
	for t: int in [SLOT_CREATE, SLOT_BEGIN]:
		if f.has(t):
			_run(int(f[t]), piece, power, t)


## Its contact frame: true when an effect of ours took it (no engine blow or shot then).
func contact(piece: Node3D, power: String) -> bool:
	var f := funcs(power)
	if not f.has(SLOT_CONTACT0):
		return false
	var v := int(f[SLOT_CONTACT0])
	if v in NONE or v == 0xE7003:
		return true  # nothing (a whirlwind's steering: its pulses hit)
	if not (v in DONE):
		return false  # the engine's blow or shot (ENGINE_CONTACTS), or one not done here yet
	_run(v, piece, power, SLOT_CONTACT0)
	return true


func end(piece: Node3D, power: String) -> void:
	var f := funcs(power)
	if f.has(SLOT_END):
		_run(int(f[SLOT_END]), piece, power, SLOT_END)


func interrupted(piece: Node3D, power: String) -> void:
	var f := funcs(power)
	if f.has(SLOT_INTERRUPTED):
		_run(int(f[SLOT_INTERRUPTED]), piece, power, SLOT_INTERRUPTED)


# --- the states ---

static func state(piece: Node3D) -> Dictionary:
	if not piece.has_meta("spell"):
		piece.set_meta("spell", {})
	return piece.get_meta("spell")


static func invulnerable(piece: Node3D) -> bool:
	if not piece.has_meta("spell"):
		return false
	var s: Dictionary = piece.get_meta("spell")
	return s.has("burrow") or s.has("guard")


## Its powers' buffs: x its blows' damage (main.gd _monster_lands).
static func damage_factor(piece: Node3D, now: float) -> float:
	if not piece.has_meta("spell"):
		return 1.0
	var s: Dictionary = piece.get_meta("spell")
	return 1.0 + _live_most(s, "damage", now)


## x its speed (main.gd _foe_speed).
static func speed_factor(piece: Node3D, now: float) -> float:
	if not piece.has_meta("spell"):
		return 1.0
	var s: Dictionary = piece.get_meta("spell")
	return 1.0 + _live_most(s, "haste", now)


## The most of `key` among its buffs still on (each power's own, with its own end).
static func _live_most(s: Dictionary, key: String, now: float) -> float:
	var most := 0.0
	for b: Dictionary in (s.get("buffs", {}) as Dictionary).values():
		if float(b["until"]) > now:
			most = maxf(most, float(b[key]))
	return most


## The power of a shield that zaps the first one to strike it (Goatman lightning shield), "" none; used up.
static func zap(piece: Node3D, now: float) -> String:
	if not piece.has_meta("spell"):
		return ""
	var s: Dictionary = piece.get_meta("spell")
	if not s.has("zap") or float(s.get("zap_until", -INF)) < now:
		return ""
	var power := String(s["zap"])
	s.erase("zap")
	return power


## What of `amount` gets through its shield (s["shield"]: [points left, points spent per point taken,
## broken by a critical]): a damage over time's ticks pass it; a breakable one broken by a critical
## blow or used up is gone for good ("shield_broken"); a timed one gone at "shield_until".
static func absorb(piece: Node3D, amount: float, crit: bool, over_time: bool, now: float) -> float:
	var s: Dictionary = piece.get_meta("spell")
	var reduce := _live_most(s, "reduce", now)  # a share of all it takes held off (an empowering, arm shields)
	if float(s.get("reduce_until", -INF)) > now:
		reduce = maxf(reduce, float(s.get("reduce", 0.0)))
	amount *= 1.0 - clampf(reduce, 0.0, 1.0)
	if not s.has("shield") or over_time or amount <= 0.0:
		return amount
	if now > float(s.get("shield_until", INF)):
		s.erase("shield")
		return amount
	var shield: Array = s["shield"]
	if bool(shield[2]) and crit:
		s.erase("shield")
		s["shield_broken"] = true
		return amount
	var left := float(shield[0])
	var cost := maxf(float(shield[1]), 1.0)
	var taken := minf(amount, left / cost)
	left -= taken * cost
	if left <= 0.0:
		s.erase("shield")
		if bool(shield[2]):
			s["shield_broken"] = true
	else:
		shield[0] = left
	return amount - taken


static func untargetable(piece: Node3D) -> bool:
	if int(piece.get_meta("untargetable", 0)) > 0:  # a script's ActorSetTargetable
		return true
	if not piece.has_meta("spell"):
		return false
	var s: Dictionary = piece.get_meta("spell")
	return invulnerable(piece) or s.has("stealth")


func _now() -> float:
	return float(main.call("_now"))


func _alive(piece: Variant) -> bool:
	return is_instance_valid(piece) and not (piece as Node3D).get_meta("dead", false)


func _tag(power: String, tag: int, fallback: float) -> float:
	return float(main.call("_power_value", power, tag, fallback))


func _seconds(power: String, lo: int, hi: int, fallback: float) -> float:
	return maxf(_tag(power, lo, fallback) + _tag(power, hi, 0.0), 0.0)


## Burrowed: invulnerable, untargetable; its model hidden when the power hides it (Burrow Hides Actor,
## or `hide`). Its brain keeps thinking (only the model's nodes are hidden).
func _burrow_in(piece: Node3D, power: String, hide := false) -> void:
	var s := state(piece)
	if s.has("burrow"):
		return
	hide = hide or _tag(power, TAG_HIDES, 0.0) != 0.0
	s["burrow"] = true
	if hide:
		_hide(piece, true)
	# its Burrowed Effect Group (a sand shark's, a scavenger's trail in the ground) till it comes out
	var trail := _burrow_trail(piece)
	if not trail.is_empty() and main.effect_groups != null:
		main.effect_groups.keep_next = true
		piece.set_meta("burrow_trail", int(main.effect_groups.call("play", trail, piece, piece.position)))
		main.effect_groups.keep_next = false


const TAG_BURROWED_EFFECT := 0x121D6
func _burrow_trail(piece: Node3D) -> String:
	var g: Object = main.call("_native_game")
	if g == null:
		return ""
	var sno := int(((g.call("actor_info", String(piece.get_meta("actor", ""))) as Dictionary).get("sno_tags", {}) as Dictionary).get(TAG_BURROWED_EFFECT, -1))
	return "EffectGroup\\%s.efg" % g.call("sno_name", 14, sno) if sno > 0 else ""


func _burrow_out(piece: Node3D) -> void:
	var s := state(piece)
	piece.remove_meta("special_state")
	if not s.has("burrow"):
		return
	s.erase("burrow")
	if main.effect_groups != null:
		main.effect_groups.call("end_burrow_trail", piece)
	_hide(piece, false)


func _hide(piece: Node3D, on: bool) -> void:
	var s := state(piece)
	if on == bool(s.get("hidden", false)):
		return
	s["hidden"] = on
	for c: Node in piece.get_children():
		if c is Node3D:
			if on:
				c.set_meta("spell_was_visible", (c as Node3D).visible)
				(c as Node3D).visible = false
			else:
				(c as Node3D).visible = bool(c.get_meta("spell_was_visible", true))
				c.remove_meta("spell_was_visible")


## The hero, as the payload of `power` takes it in around `centre` (the caster's own reach when its
## payload names no area): main.gd's blow, from there.
func _payload(piece: Node3D, power: String, centre: Vector3, knock := 0.0, delivery := -1, own := {}) -> void:
	var g := _g()
	var shape: Dictionary = SkillsLib.payload(g, power) if g != null else {}
	var reach := float(main.call("_monster_reach", piece, power, false))
	if not shape.is_empty() and int(shape["type"]) != SkillsLib.PAYLOAD_MELEE and float(shape["p0"]) > 0.0:
		reach = float(shape["p0"]) + float(main.call("_size", main.walker)) * 0.5
	if is_inf(reach):
		reach = REACH_DEFAULT
	main.call("_monster_lands", piece, reach, power, false, centre, knock, delivery, null, 0, own)


## The contact point: a little in front of the caster (ours: the animation's contact marker is not read).
func _contact_point(piece: Node3D, power: String) -> Vector3:
	var reach := float(main.call("_monster_reach", piece, power, false))
	var ahead := clampf(reach * 0.5, 1.0, 6.0) if not is_inf(reach) else 3.0
	return piece.position + Vector3(cos(piece.rotation.z), sin(piece.rotation.z), 0.0) * ahead


func _explode(power: String, at: Vector3) -> void:
	var looks: Dictionary = main.call("_power_looks", power)
	if looks.has("explosion"):
		main.call("_power_effect", String(looks["explosion"]), at)


## A pulse every `every` seconds for `seconds` (INF: until stopped), while the caster lives and the
## pulse is still the current one of `key`.
func _pulse(piece: Node3D, key: String, every: float, seconds: float, step: Callable) -> void:
	var s := state(piece)
	var token := int(s.get("token", 0)) + 1
	s["token"] = token
	s[key] = token
	if every <= 0.0:
		every = 1.0  # (an interval of none: the tags' default second)
	every = maxf(every, 0.1)
	main.get_tree().create_timer(every).timeout.connect(_tick.bind(piece, key, token, every, _now() + seconds, step))


func _tick(piece: Variant, key: String, token: int, every: float, stop_at: float, step: Callable) -> void:
	if not _alive(piece):
		return
	var st := state(piece)
	if int(st.get(key, -1)) != token:
		return  # stopped, or another of its kind started since
	if _now() > stop_at or not bool(step.call()):
		st.erase(key)
		return
	main.get_tree().create_timer(every).timeout.connect(_tick.bind(piece, key, token, every, stop_at, step))


func _stop(piece: Node3D, key: String) -> void:
	if is_instance_valid(piece):
		state(piece).erase(key)


## The hero within `reach` of `at` (flat).
func _hero_near(at: Vector3, reach: float) -> bool:
	var h: Node3D = main.walker
	return h != null and Vector2(h.position.x - at.x, h.position.y - at.y).length() <= reach


func _run(v: int, piece: Node3D, power: String, _slot: int) -> void:
	if not _alive(piece) or v in NONE:
		return
	var s := state(piece)
	var hero: Node3D = main.walker
	match v:
		# --- plain hits, by where the area is centred (the description's section 6)
		0x6000:
			_payload(piece, power, piece.position, 0.0, 2)  # ranged
		0x4C000, 0xF3000, 0xF2001:
			_payload(piece, power, piece.position, 0.0, 1)  # melee
		0x40000:
			_explode(power, piece.position)
			_payload(piece, power, piece.position)
		0xF3101:
			_payload(piece, power, piece.position, KNOCK_DEFAULT)
		0x8800, 0x42000:
			_payload(piece, power, _contact_point(piece, power))
		0x54101:  # a charge's hit at its contact point, knocked back 8; its visual buff ends
			_payload(piece, power, _contact_point(piece, power), KNOCK_CHARGE, 1)
		0x2000:  # knocked back, the power's target only, within Payload Param 0
			_payload(piece, power, piece.position, KNOCK_DEFAULT)
		0x22000:  # around the power's target (the hero's place): players only
			if hero != null:
				_payload(piece, power, hero.position)
		0x3D000:  # a pound: what it holds (nothing is held here: ours) takes it knocked back 16
			_payload(piece, power, piece.position, KNOCK_POUND)
		0x3C200, 0x3C000:
			pass  # a bite or roar only pays its cost; a grab needs holding (not ours yet)
		0x50000:  # a Corpulent bursts: its payload, its explosion; hidden, its crypt kids come out, then it dies
			_explode(power, piece.position)
			_payload(piece, power, piece.position)
			_burrow_in(piece, power, true)
			var kids := maxi(int(_tag(power, TAG_CRYPT_KIDS, 2.0)), 0)
			var list := _summon_list(piece)
			for i in kids:
				if not list.is_empty():
					_later(KID_EVERY * i, func() -> void:
						if _alive(piece):
							_summon(piece, power, String(list[0]), piece.position, false, true))
			_later(KID_EVERY * kids + 0.05, func() -> void:
				if not _alive(piece):
					return
				_burrow_out(piece)
				piece.set_meta("instead_rolled", false)  # its burst was its death's power: not again
				main.call("kill_foe", piece)
				piece.visible = false)  # nothing of it is left
		0x19800:  # suicide
			main.call("kill_foe", piece)
		# --- under ground and back
		0x2E100, 0x54A00, 0x54A80, 0x4D000, 0xF2700, 0xE4941:
			_burrow_in(piece, power)
		0x4E000, 0x54AE3:
			_burrow_in(piece, power, true)  # hidden as well
		0xF3001:  # a shadow phase: free of its controls, burrowed, hidden
			for k: String in ["stunned_until", "frozen_until", "feared_until", "rooted_until"]:
				piece.remove_meta(k)
			_burrow_in(piece, power, true)
		0x2E110, 0x54A40, 0x4F000, 0x54AE2, 0xF3002, 0xE4940, 0xF3300:
			_burrow_out(piece)
		0xF3684:  # a rockworm goes under and comes up ahead of the hero
			_burrow_in(piece, power)
			if hero != null:
				var way := Vector2(hero.position.x - piece.position.x, hero.position.y - piece.position.y).normalized()
				_snap(piece, hero.position + Vector3(way.x, way.y, 0.0) * 28.0, power)
		0xF2701:  # a drop pod: to the hero's place, up after Script Formula 0 seconds
			if hero != null:
				_snap(piece, hero.position, power)
			var wait := maxf(_tag(power, TAG_SF0, 1.0), 0.0)
			main.get_tree().create_timer(maxf(wait, 0.05)).timeout.connect(Alive.then(piece, func(piece: Node3D) -> void:
				if _alive(piece):
					_burrow_out(piece)))
		# --- stealth
		0x2E200:
			s["stealth"] = true
		0x2E210, 0xE4311:
			s.erase("stealth")
		# --- a while invulnerable and untargetable (a leap out of a corpse, an invulnerable animation)
		0x51000, 0xE6300, 0xF0D00:
			s["guard"] = true
		0x52000, 0xE6100, 0x2400:
			s.erase("guard")
		# --- rage, shields
		0x52900, 0xE4971:  # enraged (and a brickhouse's rage: damage and speed)
			var rage := _seconds(power, TAG_BUFF_MIN, TAG_BUFF_DELTA, BUFF_DEFAULT)
			s["enraged_until"] = _now() + rage
			if v == 0x52900:
				_ending_after(piece, power, rage)
			else:
				_buff(piece, power, rage, _tag(power, TAG_DAMAGE_PERCENT, 0.0),
						_tag(power, TAG_SPEED_PERCENT, 0.0), 0.0)
		0x2C000:  # a breakable shield: once broken never again
			if not s.has("shield_broken"):
				s["shield"] = [_tag(power, TAG_SHIELD_HP, 0.0), 1.0, true]
		0x2B000:  # the game spends the absorbed amount twice (the description: as it plays)
			s["shield"] = [_tag(power, TAG_SHIELD_HP, 0.0), 2.0, false]
			s["shield_until"] = _now() + _seconds(power, TAG_BUFF_MIN, TAG_BUFF_DELTA, BUFF_DEFAULT)
		0xF2803:  # bone armour: Script Formula 1 absorbed for Script Formula 0 seconds
			s["shield"] = [_tag(power, TAG_SF0 + 0x10, 0.0), 1.0, false]
			s["shield_until"] = _now() + maxf(_tag(power, TAG_SF0, BUFF_DEFAULT), 0.0)
		# --- moves
		0xE8000, 0xF3102:  # a warp, a shift: next to the hero
			if hero != null:
				var off := Vector2(piece.position.x - hero.position.x, piece.position.y - hero.position.y)
				off = off.normalized() if off.length() > 0.01 else Vector2.RIGHT
				_snap(piece, hero.position + Vector3(off.x, off.y, 0.0) * SHIFT_NEAR, power)
		0xC3000:  # a look: turned to the hero when more than 30 degrees off
			if hero != null:
				var yaw := atan2(hero.position.y - piece.position.y, hero.position.x - piece.position.x)
				if absf(angle_difference(piece.rotation.z, yaw)) > deg_to_rad(30.0):
					main.call("_turn_to", piece, yaw)
		0x54100:  # a charge begins: its visual buff (not shown) and its move (the power's walk: not ours yet)
			pass
		# --- pulses
		0xF2280:
			pass  # the breath's target stamped to where the hero stands (the pulses go round the caster)
		0x2F000:  # a breath: the standard damage around the caster every refresh interval
			var every := _tag(power, TAG_REFRESH, BUFF_DEFAULT)
			_payload(piece, power, piece.position, 0.0, 2)  # its first pulse at once
			_pulse(piece, "breath", every, BREATH_MOST, func() -> bool:
				_payload(piece, power, piece.position, 0.0, 2)
				return true)
		0x2F010:
			_stop(piece, "breath")
		0xE7000, 0xE4700:  # a whirlwind: blows around it each pulse for its duration
			var seconds := _seconds(power, TAG_WHIRL_MIN, TAG_WHIRL_DELTA, 1.0)
			var every := WHIRL_PULSE_OURS if v == 0xE7000 else _tag(power, TAG_WHIRL_PULSE, 1.0)
			s["cc_immune_until"] = _now() + seconds
			_pulse(piece, "whirl", every, seconds, func() -> bool:
				_payload(piece, power, piece.position, 0.0, 1)
				return true)
		0xE7001, 0xE4701:
			_stop(piece, "whirl")
			s.erase("cc_immune_until")
		0xE4300:  # an electric burst: a tick every interval while it hits the hero, at most Duration Min
			var every := _tag(power, TAG_BURST_EVERY, 1.0)
			var seconds := maxf(_tag(power, TAG_DURATION_MIN, 5.0), every)
			var reach := _area(piece, power)
			_pulse(piece, "burst", every, seconds, func() -> bool:
				if not _hero_near(piece.position, reach):
					return false  # no player hit: the channel stops
				_payload(piece, power, piece.position)
				return true)
		0xE4301:
			_stop(piece, "burst")
		0xE4320:  # an eel's burst: one tick a second after
			main.get_tree().create_timer(1.0).timeout.connect(Alive.then(piece, func(piece: Node3D) -> void:
				if _alive(piece):
					_payload(piece, power, piece.position)))
		# --- summonings
		0x31000, 0x31008:  # skeletons: count per cast, each a random entry of its summon list
			var list := _summon_list(piece)
			for _i in _summon_count(piece, power):
				if not list.is_empty():
					_summon(piece, power, String(list[randi() % list.size()]), _near(piece), true, false)
		0x31010:  # vomit: 7 ahead of it
			var list := _summon_list(piece)
			var ahead := piece.position + _facing(piece) * VOMIT_AHEAD
			for _i in _summon_count(piece, power):
				if not list.is_empty():
					_summon(piece, power, String(list[randi() % list.size()]), ahead, true, false)
		0x41000:  # one demon, its summon slot 0, no loot, no experience
			var list := _summon_list(piece)
			if not list.is_empty() and _summon_count(piece, power, 1) > 0:
				_summon(piece, power, String(list[0]), _near(piece), true, true)
		0x36500:  # a unique's summons (its monster file's): out 0.4 s after the cast
			var list := _summon_list(piece)
			var n := _summon_count(piece, power)
			if not list.is_empty() and n > 0:
				_later(UNIQUE_SUMMON_DELAY, func() -> void:
					if not _alive(piece):
						return
					for _i in n:
						_summon(piece, power, String(list[0]), _near(piece), true, true))
		0xF0E00:  # a wall spits its monsters one every 9 ticks
			var list := _summon_list(piece)
			var n := _summon_count(piece, power)
			for i in n:
				if not list.is_empty():
					_later(WALL_EVERY * i, func() -> void:
						if _alive(piece):
							_summon(piece, power, String(list[0]), piece.position + _facing(piece) * 2.0, false, false))
		0x4B000:  # spore pods in a line before it, one every 30 ticks
			var list := _summon_list(piece)
			var n := _summon_count(piece, power)
			var far := Vector2(hero.position.x - piece.position.x, hero.position.y - piece.position.y).length() if hero != null else 20.0
			var gap := clampf(far / float(n + 1), 4.0, 10.0)
			for i in n:
				if not list.is_empty():
					var step := float(i + 1)
					_later(POD_EVERY * i, func() -> void:
						if _alive(piece):
							_summon(piece, power, String(list[0]), piece.position + _facing(piece) * (2.0 + gap * step), false, false))
		0x2E000:  # it turns into its summon slot 0 where it stands
			var list := _summon_list(piece)
			if not list.is_empty():
				_explode(power, piece.position)
				var into: Node3D = _summon(piece, power, String(list[0]), piece.position, false, false, false)
				if into != null:
					into.rotation.z = piece.rotation.z
					into.remove_meta("summoner")
					main.call("_take_out_piece", piece)
		TURNS_IN_GROUP:
			turn(piece, power)
		0xE4650:  # a dead one of its own race near it rises again (one a cast; no loot, no experience)
			_resurrect(piece, power)
		0x4F100, 0xF2290, 0xF1001, 0xF1002:
			pass  # a landing rewritten: its leap (leap)
		0x55000, 0x55010:
			pass  # a posture: taken when chosen (chosen)
		# --- buffs on others and on itself
		0xE4500:  # a leader's shout: the normal ones of its race near it rally (damage, speed, no fear)
			var reach := _tag(power, TAG_SHOUT_RADIUS, SHOUT_RADIUS)
			var seconds := maxf(_tag(power, TAG_SHOUT_SECONDS, 1.0), 0.0)
			var race := int(_monster_file(piece).get("race", -1))
			for q: Node3D in _allies(piece, reach):
				if int(_monster_file(q).get("race", -2)) == race and bool(main.call("_normal_target", q, 0)):
					_buff(q, power, seconds, _tag(power, TAG_DAMAGE_PERCENT, 0.0), _tag(power, TAG_SPEED_PERCENT, 0.0), 0.0)
					q.remove_meta("feared_until")
		0x528B0:  # a shaman empowers an ally near it: damage, a share of its damage taken off, enraged
			var best: Node3D = null
			var best_d := EMPOWER_REACH
			for q: Node3D in _allies(piece, EMPOWER_REACH):
				var d := q.position.distance_to(piece.position)
				if d < best_d:
					best = q
					best_d = d
			if best != null:
				var seconds := maxf(_tag(power, TAG_BUFF_MIN, BUFF_DEFAULT), 0.0)
				_buff(best, power, seconds, _tag(power, TAG_DAMAGE_PERCENT, 0.0), 0.0, _tag(power, TAG_SHIELD_PERCENT, 0.0))
				state(best)["enraged_until"] = _now() + seconds
				main.call("power_rope", power, piece, best)
		0xE4970:  # arm shields: a share of its damage taken off; when they lapse it enrages
			var seconds := _seconds(power, TAG_BUFF_MIN, TAG_BUFF_DELTA, BUFF_DEFAULT)
			s["reduce"] = _tag(power, TAG_SHIELD_PERCENT, 0.0)
			s["reduce_until"] = _now() + seconds
			_later(seconds, func() -> void:
				if _alive(piece):
					_buff(piece, power, _seconds(power, TAG_BUFF_MIN, TAG_BUFF_DELTA, BUFF_DEFAULT), _tag(power, TAG_DAMAGE_PERCENT, 0.0),
							_tag(power, TAG_SPEED_PERCENT, 0.0), 0.0)
					state(piece)["enraged_until"] = _now() + _seconds(power, TAG_BUFF_MIN, TAG_BUFF_DELTA, BUFF_DEFAULT))
		0x52800:  # a lightning shield: the first to strike it is zapped back, once
			s["zap"] = power
			s["zap_until"] = _now() + maxf(_tag(power, TAG_BUFF_MIN, BUFF_DEFAULT), 0.0)
		0x4A800:  # a root grabs the hero near it: held for its duration, then the root withers
			if hero != null and _hero_near(piece.position, _area(piece, power)):
				var seconds := _tag(power, TAG_ROOT_SECONDS, 1.0)
				seconds = seconds if seconds > 0.0 else 1.0
				var held := float(main.call("control_hero", "immobilize", seconds))
				if held > 0.0:
					_later(held, func() -> void:
						if _alive(piece):  # the root withers: no reward, nothing held off
							piece.set_meta("no_reward", true)
							state(piece).erase("buffs")
							state(piece).erase("reduce_until")
							state(piece).erase("shield")
							main.call("kill_foe", piece))
		0xE8010:  # it warns its allies of the hero
			main.call("_warn_others", piece)
		# --- strikes from afar
		0xF3100:  # a meteor: where the hero stood, after Script Formula 0 seconds; then its burn ticks
			if hero != null:
				var at := hero.position
				var ticks := maxi(int(_tag(power, TAG_SF0 + 0x10, 0.0)), 0)
				var every := maxf(_tag(power, TAG_SF0 + 0x20, 1.0), 0.1)
				# each burn tick: fire of its own, its file's Script Formula 3 (0x41130) and up to 4 (0x41140) more
				var values := SkillsLib.damage_values(power, main.call("_damage_table"))
				var burn := {"scalar": 0.0, "parts": {"fire": [
						main.call("unscaled", SkillsLib.formula_with(_g(), power, TAG_SF0 + 0x30, values)),
						main.call("unscaled", SkillsLib.formula_with(_g(), power, TAG_SF0 + 0x40, values))]}}
				_later(maxf(_tag(power, TAG_SF0, 1.0), 0.0), func() -> void:
					if not _alive(piece):
						return
					_explode(power, at)
					_payload(piece, power, at)
					for k in ticks:
						_later(every * (k + 1), func() -> void:
							if _alive(piece):
								_payload(piece, power, at, 0.0, 5, burn)))  # (its burn always hits: as a thorns blow)
		0xE4960:  # a creep mob's arm: out of the ground near the hero, striking there until the power ends
			if hero != null:
				var turn := randf() * TAU
				var r := _tag(power, TAG_ARM_RANGE_MIN, 2.0) + randf() * _tag(power, TAG_ARM_RANGE_DELTA, 2.0)
				var at := _walkable(hero.position + Vector3(cos(turn), sin(turn), 0.0) * r, piece)
				var every := _tag(power, TAG_ARM_EVERY, 0.25)
				_later(ARM_FLIGHT, func() -> void:
					if _alive(piece):
						_explode(power, at)
						_pulse(piece, "arm", every, ARM_MOST, func() -> bool:
							_payload(piece, ARM_STRIKES if bool(_g().call("has", ARM_STRIKES)) else power, at)
							return true))
		0xE4962:
			_stop(piece, "arm")
		# --- digging in, smashing through
		0xF3302:  # an armor scavenger digs: under ground after Script Formula 1 + random Script Formula 2 seconds
			var token := int(s.get("token", 0)) + 1
			s["token"] = token
			s["dig"] = token
			_later(maxf(_tag(power, TAG_SF0 + 0x10, 1.0) + randf() * _tag(power, TAG_SF0 + 0x20, 0.0), 0.05), func() -> void:
				if _alive(piece) and int(state(piece).get("dig", -1)) == token:
					state(piece).erase("dig")
					_burrow_in(piece, power))
		0xF3303:
			s.erase("dig")  # hit before it was under: no burrow
		0xE4972:  # a brickhouse smashes the breakable things it walks into
			if not s.has("wreck"):
				var last := {"at": piece.position}
				_pulse(piece, "wreck", WRECK_EVERY, INF, func() -> bool:
					if piece.position.distance_to(last["at"]) >= 2.0:
						last["at"] = piece.position
						main.call("_wreck_before", piece, WRECK_REACH)
					return true)
		_:
			pass  # known by number, not done here yet (a summoning, a posture, a pet's buff): a plain animation


## The area's reach around the caster (Payload Param 0, else its reach).
func _area(piece: Node3D, power: String) -> float:
	var g := _g()
	var shape: Dictionary = SkillsLib.payload(g, power) if g != null else {}
	if not shape.is_empty() and float(shape["p0"]) > 0.0:
		return float(shape["p0"])
	var reach := float(main.call("_monster_reach", piece, power, false))
	return reach if not is_inf(reach) else REACH_DEFAULT


## A power's Ending Effect Group on `piece`: where a charge, a leap or a teleport ends, or when its rage is over.
const TAG_ENDING_GROUP := 0x40206


func _ending(piece: Node3D, power: String) -> void:
	var fx: Node = main.get("effect_groups")
	if fx == null or not _alive(piece):
		return
	var group := String(fx.call("power_group", power, TAG_ENDING_GROUP))
	if not group.is_empty():
		fx.call("play", group, piece, piece.position)


## The same once a rage of `seconds` is over (a new one of the same power meanwhile: at that one's end).
func _ending_after(piece: Node3D, power: String, seconds: float) -> void:
	var over := _now() + seconds
	var ends: Dictionary = state(piece).get("ending", {})
	ends[power] = over
	state(piece)["ending"] = ends
	_later(seconds, Alive.then(piece, func(piece: Node3D) -> void:
		if _alive(piece) and float((state(piece).get("ending", {}) as Dictionary).get(power, 0.0)) == over:
			_ending(piece, power)))


## The caster put at the nearest walkable spot to `at`.
func _snap(piece: Node3D, at: Vector3, power := "") -> void:
	var wm: Variant = main.get("walk_map")
	if wm != null and not (wm as Object).call("is_empty"):
		var key: Vector2i = (wm as Object).call("nearest_walkable", at, 8)
		at = (wm as Object).call("centre_of", key)
	piece.position = at
	main.call("_move_body", piece)
	if not power.is_empty():
		_ending(piece, power)

# --- summonings ---

## Its monster file's summon list (actors).
func _summon_list(piece: Node3D) -> Array:
	var g := _g()
	var actor := String(piece.get_meta("actor", ""))
	if g == null or actor.is_empty() or not bool(g.call("has", actor)):
		return []
	var mon := String((g.call("actor_info", actor) as Dictionary).get("monster", ""))
	if mon.is_empty() or not bool(g.call("has", mon)):
		return []
	return (g.call("monster_info", mon) as Dictionary).get("summons", [])


func _monster_file(piece: Node3D) -> Dictionary:
	var g := _g()
	var actor := String(piece.get_meta("actor", ""))
	if g == null or actor.is_empty() or not bool(g.call("has", actor)):
		return {}
	var mon := String((g.call("actor_info", actor) as Dictionary).get("monster", ""))
	return g.call("monster_info", mon) if not mon.is_empty() and bool(g.call("has", mon)) else {}


## How many a cast brings: its count per cast (the power's, else the monster file's, else `fallback`),
## cut by its caps (alive at once and in all: the power's, else the monster file's; and SUMMON_MOST).
func _summon_count(piece: Node3D, power: String, fallback := 2) -> int:
	var m := _monster_file(piece)
	var n := int(_tag(power, TAG_SUMMON_COUNT, -1.0))
	if n < 0:
		n = int(m.get("summon_per_cast", 0)) if int(m.get("summon_per_cast", 0)) > 0 else fallback
	var s := state(piece)
	var kids: Array = (s.get("kids", []) as Array).filter(func(k: Variant) -> bool:
		return is_instance_valid(k) and not (k as Node3D).get_meta("dead", false))
	s["kids"] = kids
	var alive := int(_tag(power, TAG_SUMMON_ALIVE, -1.0))
	if alive < 0:
		alive = int(m.get("summon_max_alive", 0))
	if alive > 0:
		n = mini(n, alive - kids.size())
	var total := int(_tag(power, TAG_SUMMON_TOTAL, -1.0))
	if total <= 0:
		total = int(m.get("summon_max_total", 0))
	var made := int(s.get("made", 0))
	if total > 0:
		n = mini(n, total - made)
	return maxi(mini(n, SUMMON_MOST - made), 0)


## One summon of `actor` at (the walkable ground nearest) `at`, on its summoner's side and hunting;
## climbing out (`rise`) or not; without loot or experience (`no_reward`); gone after its lifetime
## (the power's, else the monster file's, when above 0). Counted as the summoner's (made, kids)
## unless `counted` is false (a transformation).
func _summon(piece: Node3D, power: String, actor: String, at: Vector3, rise: bool, no_reward: bool, counted := true) -> Node3D:
	if not _alive(piece) or actor.is_empty():
		return null
	var kid: Node3D = main.call("summon_by", piece, actor, at, rise, counted)
	if kid == null:
		return null
	if no_reward:
		kid.set_meta("no_reward", true)
	_explode(power, kid.position)
	main.call("power_rope", power, piece, kid)
	main.call("summoned_enters", power, kid)
	if counted:
		var s := state(piece)
		s["made"] = int(s.get("made", 0)) + 1
		var kids: Array = s.get("kids", [])
		kids.append(kid)
		s["kids"] = kids
	var life := _tag(power, TAG_SUMMON_LIFE, -1.0) if counted else 0.0  # (a new form or a risen one lives on)
	if life < 0.0:
		life = float(_monster_file(piece).get("summon_life", 0.0))
	if life > 0.0:
		_later(life, func() -> void:
			if _alive(kid):
				main.call("kill_foe", kid))
	return kid


## A spot near the summoner on its hero's side (ours: the game rolls toward its target, then the
## nearest open ground).
func _near(piece: Node3D) -> Vector3:
	var hero: Node3D = main.walker
	var base := randf() * TAU
	if hero != null:
		base = atan2(hero.position.y - piece.position.y, hero.position.x - piece.position.x) + randf_range(-1.2, 1.2)
	var r := randf_range(SUMMON_NEAR.x, SUMMON_NEAR.y)
	return piece.position + Vector3(cos(base), sin(base), 0.0) * r


## Whether a power turns its caster into another that takes over its groups (SpellFunc 0x2E001).
func turns(power: String) -> bool:
	return int(funcs(power).get(SLOT_CONTACT0, 0)) == TURNS_IN_GROUP


## It turns into its summon slot 0 where it stands: the new one is of its groups and on its own kind's team
## (a guard or a townswoman of Westmarch into a skeleton); the old one goes, its death told to no one.
func turn(piece: Node3D, power: String) -> void:
	var list := _summon_list(piece)
	if list.is_empty() or main.scripting == null:
		return
	var into: Node3D = main.scripting.call("turned_into", piece, String(list[0]))
	if into == null:
		return
	_explode(power, piece.position)
	main.call("summoned_enters", power, into)
	var hunts := false
	for w: Dictionary in main.wanderers:
		hunts = hunts or w["piece"] == piece and bool(w.get("hunting", false))
	for w: Dictionary in main.wanderers:
		if hunts and w["piece"] == into:  # it goes on with the fight it was in
			w["hunting"] = true
			w["hero_on"] = true
	main.call("_take_out_piece", piece)


func _facing(piece: Node3D) -> Vector3:
	return Vector3(cos(piece.rotation.z), sin(piece.rotation.z), 0.0)


## `call` after `seconds` (at once for none), while the caster lives.
func _later(seconds: float, fn: Callable) -> void:
	if seconds <= 0.0:
		fn.call()
		return
	main.get_tree().create_timer(seconds).timeout.connect(fn)


## A corpse of its race within RESURRECT_REACH (the nearest; the game takes its power's target corpse)
## rises as a new one of its kind, where it lay, on the shaman's side, without loot or experience.
func _resurrect(piece: Node3D, power: String) -> void:
	var race := int(_monster_file(piece).get("race", -1))
	var best: Node3D = null
	var best_d := RESURRECT_REACH
	for c: Variant in main.get("corpses") as Array:
		if not is_instance_valid(c):
			continue
		var body := c as Node3D
		if not body.get_meta("dead", false) or body.get_meta("fading", false) or body.get_meta("sunk", false) \
				or (body.has_meta("script_id") and not body.has_meta("adopted")):
			continue
		var d := Vector2(body.position.x - piece.position.x, body.position.y - piece.position.y).length()
		if d >= best_d or int(_monster_file(body).get("race", -2)) != race:
			continue
		best = body
		best_d = d
	if best != null:
		raise_corpse(piece, power, best)


## The corpse `best` up again as a new one of its kind, where it lay, on `piece`'s side; the
## new one, or null.
func raise_corpse(piece: Node3D, power: String, best: Node3D) -> Node3D:
	if piece == null or not _alive(piece):
		return null
	var actor := String(best.get_meta("actor", ""))
	var at := best.position
	(main.get("corpses") as Array).erase(best)
	main.call("_take_out_piece", best)
	var kid := _summon(piece, power, actor, at, true, true, false)
	if kid != null:
		kid.remove_meta("summoner")  # (a risen one is not the shaman's summon)
		kid.set_meta("resurrected", true)
	return kid


# --- leaps and charges ---

## Whether the power moves its monster to a landing (a leap, a charge): a special walk's template, or a
## landing rewrite or charge among its effects.
func leaps(power: String) -> bool:
	for t: int in funcs(power):
		if int(funcs(power)[t]) in LANDINGS:
			return true
	if _tag(power, TAG_DODGE_ANGLE, 0.0) != 0.0:
		return true
	return main.get("power_scripts") != null and bool((main.get("power_scripts") as Object).call("is_walk", power)) \
			and not bool((main.get("power_scripts") as Object).call("runs", power))


## Its landing: just before the hero, unless its Create or Begin effect rewrites it (in front of the hero
## by the Lacuni offset, beyond the hero by Script Formula 0, the hero's own place, straight ahead).
func _landing(piece: Node3D, power: String) -> Vector3:
	var hero: Node3D = main.walker
	var from := piece.position
	var to := hero.position if hero != null else from + _facing(piece) * 10.0
	var back := Vector2(from.x - to.x, from.y - to.y)
	var dir := back.normalized() if back.length() > 0.01 else Vector2(-cos(piece.rotation.z), -sin(piece.rotation.z))
	var land := to + Vector3(dir.x, dir.y, 0.0) * minf(LEAP_STOP, back.length())
	var f := funcs(power)
	for t: int in [SLOT_CREATE, SLOT_BEGIN]:
		match int(f.get(t, 0)):
			0x4F100:
				land = to + Vector3(dir.x, dir.y, 0.0) * minf(back.length(), _tag(power, TAG_LACUNI_OFFSET, LACUNI_OFFSET))
			0xF1001:
				land = to + Vector3(dir.x, dir.y, 0.0) * maxf(_tag(power, TAG_SF0, LEAP_STOP), 0.0)
			0xF1002, 0xF2290:
				land = to
			0xF0D00:
				var lo := _tag(power, TAG_LEAP_MIN, 10.0)
				land = from + _facing(piece) * randf_range(lo, maxf(lo, _tag(power, TAG_LEAP_MAX, lo)))
	return land


## A dodge aside (the grave robbers'; braki2 _opis_left_powers 3): straight, its angle off the way it faces, its least
## way and the whole of its delta, at its speed; every blow on it misses for its Dodge Duration.
const TAG_DODGE_SPEED := 0x510A0     # units a tick
const TAG_DODGE_DISTANCE := 0x51260
const TAG_DODGE_DISTANCE_DELTA := 0x51270
const TAG_DODGE_ANGLE := 0x51300
const TAG_DODGE_DURATION := 0x51430


func _dodge(piece: Node3D, power: String) -> void:
	begin(piece, power)
	piece.set_meta("dodges_until", _now() + _tag(power, TAG_DODGE_DURATION, 0.0))
	var way := _facing(piece).rotated(Vector3(0, 0, 1), deg_to_rad(_tag(power, TAG_DODGE_ANGLE, 0.0)))
	var from := piece.position
	var land := from + way * (_tag(power, TAG_DODGE_DISTANCE, 0.0) + _tag(power, TAG_DODGE_DISTANCE_DELTA, 0.0))
	var wm: Variant = main.get("walk_map")
	if wm != null and not (wm as Object).call("is_empty"):
		land = main.call("_walk_stop", from, land)
	var seconds := maxf(from.distance_to(land) / maxf(_tag(power, TAG_DODGE_SPEED, 0.3) * 60.0, 1.0), 0.05)
	piece.set_meta("acting", true)
	var tween := piece.create_tween()
	tween.tween_method(func(t: float) -> void:
		if _alive(piece):
			piece.position = from.lerp(land, t), 0.0, 1.0, seconds)
	piece.set_meta("leap_under_way", [tween, power])
	tween.finished.connect(func() -> void:
		_down(piece)
		if _alive(piece):
			main.call("_move_body", piece)
			end(piece, power))


## The leap or charge: its Begin, a flight (an arc of Special Walk Trajectory Height; a charge on the
## ground) to its landing over `seconds` (its animation; none: at LEAP_SPEED), and there its hit (its
## SpellFunc 1, else its SpellFunc 0 when that is one of ours, else the engine's blow within `reach`) and
## its End. Ours: its SpellFunc 0 lands at the landing too (the game's at the take-off), the flight is a
## straight line over whatever lies between (a charge that may path goes round it), and it cannot be cut short.
## A scene's leap goes to the `place` its script names (the King of the Hill up to his next floor), over any
## wall (ours), and that is its home from then on. A new leap ends one still in the air.
func leap(piece: Node3D, power: String, seconds: float, reach: float, place := Vector3.INF) -> void:
	if _tag(power, TAG_DODGE_ANGLE, 0.0) != 0.0:
		_dodge(piece, power)
		return
	var told := place.is_finite()
	var round_way := PackedVector3Array()  # round what is in a charge's way
	var land := place if told else _landing(piece, power)
	var wm: Variant = main.get("walk_map")
	var charge := 0x54100 in funcs(power).values()
	var high := 0.0 if charge else _tag(power, TAG_LEAP_HEIGHT, LEAP_HEIGHT)
	var least := _tag(power, main.TAG_WALK_DISTANCE_MIN, 0.0)
	var ahead := Vector2(land.x - piece.position.x, land.y - piece.position.y)
	if not told and least > ahead.length():  # one nearer than its least way: on past it
		ahead = (ahead.normalized() if ahead.length() > 0.01 else Vector2(_facing(piece).x, _facing(piece).y)) * least
		land = piece.position + Vector3(ahead.x, ahead.y, 0.0)
	if not told and wm != null and not (wm as Object).call("is_empty"):  # cut at the first wall on the way
		var whole := Vector2(land.x - piece.position.x, land.y - piece.position.y).length()
		var gets := float((wm as Object).call("missile_reach", piece.position, land))
		if whole > 0.01 and gets < whole:
			var paths := high <= 0.0 and PowerRulesLib.has(main.call("_native_game"), power, PowerRulesLib.PATHS)
			round_way = (wm as Object).call("way_round", piece.position, _walkable(land, piece, told), CHARGE_MOST, piece.position.lerp(land, gets / whole)) if paths else round_way
			land = piece.position.lerp(land, gets / whole) if round_way.is_empty() else round_way[-1]
	land = _walkable(land, piece, told)
	var flight: Array = main.flight_of(high, _tag(power, main.TAG_TRAJECTORY_GRAVITY, 0.0), land.z - piece.position.z,
			_tag(power, main.TAG_TRAJECTORY_RELATIVE, 0.0) != 0.0)
	if not flight.is_empty():
		seconds = float(flight[0])
	if piece.has_meta("leap_under_way"):
		var before: Array = piece.get_meta("leap_under_way")
		if (before[0] as Tween).is_valid():
			(before[0] as Tween).kill()
			end(piece, String(before[1]))
	begin(piece, power)
	var from := piece.position
	var far := Vector2(land.x - from.x, land.y - from.y).length() if round_way.is_empty() else float((wm as Object).call("length_of", round_way))
	if seconds <= 0.0:
		seconds = maxf(far / LEAP_SPEED, 0.2)
	if far > 0.01:
		main.call("_turn_to", piece, atan2(land.y - from.y, land.x - from.x))
	piece.set_meta("acting", true)
	var fly := func(t: float) -> void:
		if _alive(piece):
			if not round_way.is_empty():
				var at: Array = (wm as Object).call("along", round_way, t)
				piece.position = at[0]
				main.call("_turn_to", piece, at[1])
				return
			piece.position = from.lerp(land, t) + Vector3(0.0, 0.0, high * 4.0 * t * (1.0 - t))
			if not flight.is_empty():
				piece.position.z = from.z + main.flight_height(flight, t)
	var tween := piece.create_tween()
	piece.set_meta("leap_under_way", [tween, power])
	tween.tween_method(fly, 0.0, 1.0, seconds)
	tween.finished.connect(func() -> void:
		if not is_instance_valid(piece):
			return
		if not _alive(piece):  # died in the air: it falls where it was, on the ground
			piece.position = _walkable(piece.position, piece)
			return
		_down(piece)
		piece.position = land
		main.call("_move_body", piece)
		if told:
			_settle(piece)
		_landed(piece, power, reach))


## A flight over: it is itself again, standing where its animation ended before the flight did.
func _down(piece: Node3D) -> void:
	piece.remove_meta("acting")
	piece.remove_meta("leap_under_way")
	if piece.has_meta("rest_due"):
		piece.remove_meta("rest_due")
		if _alive(piece):
			main.call("_rest", piece)


## Where it stands is its home now, and the ground about it its own.
func _settle(piece: Node3D) -> void:
	piece.remove_meta("go_to")
	var w: Dictionary = main.call("_wanderer_of", piece)
	var wm: Variant = main.get("walk_map")
	if w.is_empty() or wm == null or (wm as Object).call("is_empty"):
		return
	w["home"] = piece.position
	w.erase("wander_at")
	var key: Vector2i = (wm as Object).call("cell_of", piece.position)
	if ((wm as Object).get("component") as Dictionary).has(key):
		w["area"] = (wm as Object).get("component")[key]


func _landed(piece: Node3D, power: String, reach: float) -> void:
	main.call("_contact_look", power, piece, 1 if int(funcs(power).get(SLOT_CONTACT1, 0)) in DONE else 0)
	var f := funcs(power)
	var hit := int(f.get(SLOT_CONTACT1, 0))
	if hit == 0 or not (hit in DONE):
		hit = int(f.get(SLOT_CONTACT0, 0))
	if hit != 0 and hit in DONE:
		_run(hit, piece, power, SLOT_CONTACT1)
	elif not (hit in NONE):
		main.call("_monster_lands", piece, reach, power)
	_ending(piece, power)
	end(piece, power)


## The walkable ground nearest `at` in `piece`'s own area (never behind a wall), or in `any`.
func _walkable(at: Vector3, piece: Node3D, any := false) -> Vector3:
	var wm: Variant = main.get("walk_map")
	if wm != null and not (wm as Object).call("is_empty"):
		var map := wm as Object
		var area := -1 if any else int((map.get("component") as Dictionary).get(map.call("cell_of", piece.position), -1))
		var key: Vector2i = map.call("nearest_walkable", at, 8, area)
		if any and not bool(map.call("is_open", key)):
			return at  # no ground about it: the place itself
		return map.call("centre_of", key)
	return at

# --- buffs ---

## Its living allies (friendly foes of the hero) within `reach`, itself left out.
func _allies(piece: Node3D, reach: float) -> Array:
	var out := []
	for w: Dictionary in main.get("wanderers") as Array:
		var q: Node3D = w["piece"]
		if q == piece or not _alive(q) or q.position.distance_to(piece.position) > reach:
			continue
		if bool(main.call("_foe", q)) and bool(main.call("_pieces_friendly", piece, q)):
			out.append(q)
	return out


## A buff of `seconds` on `q` from `power`: x(1 + damage) its blows, x(1 + haste) its speed, `reduce` of what
## it takes held off; each power's buff ends by itself, the strongest of those on counts.
func _buff(q: Node3D, power: String, seconds: float, damage: float, haste: float, reduce: float) -> void:
	var s := state(q)
	var buffs: Dictionary = s.get("buffs", {})
	for k: String in buffs.keys():  # (ended ones dropped)
		if float((buffs[k] as Dictionary)["until"]) <= _now():
			buffs.erase(k)
	buffs[power] = {"damage": damage, "haste": haste, "reduce": reduce, "until": _now() + seconds}
	s["buffs"] = buffs
	_ending_after(q, power, seconds)
	var looks: Dictionary = main.call("_power_looks", power)
	if looks.has("impact"):
		main.call("_power_effect", String(looks["impact"]), q.position)
