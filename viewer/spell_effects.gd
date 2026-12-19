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
const BrainsLib := preload("res://viewer/brains.gd")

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
		0xE4300, 0xE4301, 0xE4320]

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
		if v in DONE and not (v in [0xC3000, 0xF2280, 0x54100]):  # (a look or an aim alone is no cast)
			return true
	return false


## The power starts (its Create, then its Begin).
func begin(piece: Node3D, power: String) -> void:
	var f := funcs(power)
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


## What of `amount` gets through its shield (s["shield"]: [points left, points spent per point taken,
## broken by a critical]): a damage over time's ticks pass it; a breakable one broken by a critical
## blow or used up is gone for good ("shield_broken"); a timed one gone at "shield_until".
static func absorb(piece: Node3D, amount: float, crit: bool, over_time: bool, now: float) -> float:
	var s: Dictionary = piece.get_meta("spell")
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


func _burrow_out(piece: Node3D) -> void:
	var s := state(piece)
	if not s.has("burrow"):
		return
	s.erase("burrow")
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
func _payload(piece: Node3D, power: String, centre: Vector3, knock := 0.0, delivery := -1) -> void:
	var g := _g()
	var shape: Dictionary = SkillsLib.payload(g, power) if g != null else {}
	var reach := float(main.call("_monster_reach", piece, power, false))
	if not shape.is_empty() and int(shape["type"]) != SkillsLib.PAYLOAD_MELEE and float(shape["p0"]) > 0.0:
		reach = float(shape["p0"]) + float(main.call("_size", main.walker)) * 0.5
	if is_inf(reach):
		reach = REACH_DEFAULT
	main.call("_monster_lands", piece, reach, power, false, centre, knock, delivery)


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
		0x50000:  # a Corpulent bursts: its payload, its explosion, then it is gone (its crypt kids: its death's)
			_explode(power, piece.position)
			_payload(piece, power, piece.position)
			main.call("hurt_foe", piece, float(main.call("_life_top", piece)) * 10.0 + 1.0)
		0x19800:  # suicide
			main.call("hurt_foe", piece, float(main.call("_life_top", piece)) * 10.0 + 1.0)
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
				_snap(piece, hero.position + Vector3(way.x, way.y, 0.0) * 28.0)
		0xF2701:  # a drop pod: to the hero's place, up after Script Formula 0 seconds
			if hero != null:
				_snap(piece, hero.position)
			var wait := maxf(_tag(power, TAG_SF0, 1.0), 0.0)
			main.get_tree().create_timer(maxf(wait, 0.05)).timeout.connect(func() -> void:
				if _alive(piece):
					_burrow_out(piece))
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
		0x52900, 0xE4971:
			s["enraged_until"] = _now() + _seconds(power, TAG_BUFF_MIN, TAG_BUFF_DELTA, BUFF_DEFAULT)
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
				_snap(piece, hero.position + Vector3(off.x, off.y, 0.0) * SHIFT_NEAR)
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
			main.get_tree().create_timer(1.0).timeout.connect(func() -> void:
				if _alive(piece):
					_payload(piece, power, piece.position))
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


## The caster put at the nearest walkable spot to `at`.
func _snap(piece: Node3D, at: Vector3) -> void:
	var wm: Variant = main.get("walk_map")
	if wm != null and not (wm as Object).call("is_empty"):
		var key: Vector2i = (wm as Object).call("nearest_walkable", at, 8)
		at = (wm as Object).call("centre_of", key)
	piece.position = at
	main.call("_move_body", piece)
