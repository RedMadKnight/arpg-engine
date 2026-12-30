## Legendary gems (Unique_Gem_001_x1 ... 022, GameBalance\Items_Legendary.gam): set in a ring's or
## amulet's socket, each gives its power (Item_Power_Passive, attribute 1288, the power its param).
## Its value at rank r: its own attribute's formula plus r times its upgrade attribute's
## (ItemDefinition JewelUpgradeAttribute, +0x260); from its secondary rank (+0x290, 25) on, its
## secondary power with its own value too (JewelSecondaryEffectAttribute, +0x278). Its highest rank
## +0x294 (-1: none). What each power does is the game's description of it
## (StringList\ItemPassivePowerDescriptions.stl, by the power's name, {VALUE1} its value); main.gd and
## this file do it where the engine has the like (see README). Ours: a gem's rank kept per hero and
## kind (the game keeps Jewel_Rank on each gem item; the engine's socketed gems are gbids only), one
## of each kind worn.
extends Node

const TextMarks := preload("res://viewer/text_marks.gd")
const PREFIX := "Unique_Gem_"
const SECONDARY := "U"  # the secondary power: ItemPassive_Unique_Gem_001U_x1
const ITEM_POWER_PASSIVE := 1288
## The upgrade's chance (the game's two tables, by d = rank - displayed tier): a gem at or above the
## tier by d (0..5: ABOVE_TIER, 6..15: 0.01, 16 and more: 0); a gem below it by tier - rank (1..6:
## 0.60, 7: 0.70, 8: 0.80, 9: 0.90, 10 and more: 1.0). A gem of rank UPGRADE_RANK_CAP or more: 0.
const ABOVE_TIER := [0.60, 0.30, 0.15, 0.08, 0.04, 0.02]
const ABOVE_TIER_FAR := 0.01      # d 6..15
const ABOVE_TIER_NONE := 16       # d from here on: 0
const BELOW_TIER := [0.60, 0.70, 0.80, 0.90, 1.0]  # tier - rank 6 (and less), 7, 8, 9, 10+
const UPGRADE_RANK_CAP := 150
## Effects with numbers of the game's descriptions that are not in the gem's values.
const POWERFUL_BONUS := 0.2      # 001: 20% increased damage
const WREATH_CHANCE := 0.15      # 004: 15% chance on hit, 3 seconds
const WREATH_SECONDS := 3.0
const WREATH_REACH := 12.0       # "nearby" (ours, game units)
const TOXIN_SECONDS := 10.0      # 005: over 10 seconds
const PAIN_SECONDS := 3.0        # 006: over 3 seconds
const MIRINAE_CHANCE := 0.15     # 007: 15% chance on hit, heal 3% of maximum Life
const MIRINAE_HEAL := 0.03
const MIRINAE_REACH := 20.0      # "a nearby enemy" (ours)
const ZEI_STEP := 10.0           # 012: per 10 yards, at most at 50
const ZEI_MOST := 5
const THORNS_REACH := 4.0        # 020: a melee attacker (ours: the nearest foe this near)
const TICK := 1.0
const SWIFT_SECONDS := 4.0       # 008: every attack, 4 seconds, up to 15 stacks, 1% attack speed each
const SWIFT_MOST := 15
const SWIFT_SPEED := 0.01
const INVIGORATE_SECONDS := 5.0  # 009: every hit, 5 seconds, up to 10 stacks
const INVIGORATE_MOST := 10
const STAGGER_SHARE := 0.35      # 011: 35% of the damage taken comes over the gem's seconds
const STUN_SECONDS := 1.0        # 012 secondary: stunned 1 second
const CHANNEL_SECONDS := 1.5     # 015: a channelled skill's spending, 1.5 seconds, up to 10 stacks
const CHANNEL_MOST := 10
const SLOW_REACH := 15.0         # 002 secondary: an aura of 15 yards
const FRENZY_REACH := 20.0       # 006 secondary: bleeding enemies within 20 yards
const RUSH_SECONDS := 2.0        # 014 secondary: 2 seconds after picking up gold
const QUIET_SECONDS := 4.0       # 017 secondary: after 4 seconds without damage
const RING_EVERY := 6.0          # 022: "periodically" (ours: every 6 seconds)
const RING_REACH := 15.0         # 022: the ring's reach (ours)
const HURT_BELOW := 0.5          # 016 secondary: below 50% life

var swift := 0                   # 008's stacks of Swiftness, until swift_until
var swift_until := -INF
var invigorated := 0             # 009's stacks, until invigorated_until
var invigorated_until := -INF
var channelled := 0              # 015's stacks, until channelled_until
var channelled_until := -INF
var staggered := 0.0             # 011: the damage still to come, at staggered_rate a second
var staggered_rate := 0.0
var dodged := false  # the last blow (incoming) was dodged: not one a shield took whole
var shield := 0.0                # 017 secondary's absorb shield
var rush_until := -INF           # 014 secondary
var level_until := -INF          # 022 secondary: after a level gained
var smite_at := 0.0              # 007 secondary: the next smite
var ring_at := 0.0               # 022: the next ring of fire
var _worn_frame := -1
var _worn := {}

var main: Node  # viewer/main.gd


static func is_legendary_gem(row: Dictionary) -> bool:
	return String(row.get("name", "")).begins_with(PREFIX) and \
			int((row.get("jewel_upgrade", {}) as Dictionary).get("attribute", -1)) == ITEM_POWER_PASSIVE


## The gem's number ("001") from its item name.
static func number(row: Dictionary) -> String:
	return String(row.get("name", "")).trim_prefix(PREFIX).get_slice("_", 0)


## The value at `rank`: base + rank * upgrade (the formulas' values, run by the caller).
static func value_at(base: float, upgrade: float, rank: int) -> float:
	return base + float(maxi(rank, 0)) * upgrade


## The upgrade's chance at greater rift `tier` (the displayed tier) for a gem of `rank`; a try
## succeeds when a random number in [0, 1) is at most this.
static func upgrade_chance(tier: int, rank: int) -> float:
	if rank >= UPGRADE_RANK_CAP:
		return 0.0
	var d := rank - tier
	if d >= 0:
		if d < ABOVE_TIER.size():
			return float(ABOVE_TIER[d])
		return ABOVE_TIER_FAR if d < ABOVE_TIER_NONE else 0.0
	return float(BELOW_TIER[clampi(-d - 6, 0, BELOW_TIER.size() - 1)])


## The tries after a greater rift that succeeded: the tier's JewelUpgradeCharges, and the bonus ones
## (+1 an empowered rift, +1 no death in it), spent first. [normal, bonus].
static func upgrade_tries(charges: int, empowered: bool, deaths: int) -> Vector2i:
	return Vector2i(maxi(charges, 0), (1 if empowered else 0) + (1 if deaths <= 0 else 0))


## Whether `rank` can go one higher (a highest rank of -1 or 0: none).
static func can_rise(rank: int, max_rank: int) -> bool:
	return max_rank <= 0 or rank < max_rank


## A stacking effect gaining a stack at `now`: one more, up to `most`, or one when the last ran out.
static func stacked(count: int, until: float, now: float, most: int) -> int:
	return mini(most, (count if now < until else 0) + 1)


func _run(code: Variant) -> float:
	var g: Object = main.call("_native_game")
	if g == null or not (code is PackedByteArray) or (code as PackedByteArray).is_empty():
		return 0.0
	return float((g.call("formula_run", code, {3: int(main.get("hero_level"))}) as Dictionary).get("value", 0.0))


func rank_of(row: Dictionary) -> int:
	return int((main.current_hero.get("gem_ranks", {}) as Dictionary).get(String(row["name"]), 0))


## {number: {value, secondary (null or its value), rank, row}} of the gems in the worn items (one
## of each kind counts).
func worn() -> Dictionary:
	if _worn_frame == Engine.get_process_frames():
		return _worn  # once a frame: it is asked for each blow, each foe's step
	_worn_frame = Engine.get_process_frames()
	_worn = _read_worn()
	return _worn


func _read_worn() -> Dictionary:
	var out := {}
	if main.loot == null:
		return out
	var rows: Dictionary = main.loot.get("by_gbid")
	for it: Dictionary in main.equipped.values():
		if main.call("broken", it):
			continue
		for gb: Variant in it.get("gems", []):
			var row: Dictionary = rows.get(int(gb), {})
			if not is_legendary_gem(row) or out.has(number(row)):
				continue
			var rank := rank_of(row)
			var own := 0.0
			for a: Dictionary in row.get("attributes", []):
				if int(a["attribute"]) == ITEM_POWER_PASSIVE:
					own = _run(a["code"])
			var up: Dictionary = row["jewel_upgrade"]
			var sec: Variant = null
			if rank >= int(row.get("jewel_secondary_rank", 0)) and int((row["jewel_secondary"] as Dictionary).get("attribute", -1)) >= 0:
				sec = _run((row["jewel_secondary"] as Dictionary)["code"])
			out[number(row)] = {"value": value_at(own, _run(up["code"]), rank), "secondary": sec, "rank": rank, "row": row}
	return out


func _v(gems: Dictionary, n: String) -> float:
	return float((gems[n] as Dictionary)["value"]) if gems.has(n) else 0.0


func _s(gems: Dictionary, n: String) -> float:
	return float((gems[n] as Dictionary)["secondary"]) if gems.has(n) and (gems[n] as Dictionary)["secondary"] != null else 0.0


## The game's elite test (main.gd _is_elite: champion, rare, minion, or the monster file's Is Elite).
func _elite(piece: Node3D) -> bool:
	return bool(main.call("_is_elite", piece))


## The factor on a blow of the hero's against `piece` (before it lands).
func damage_factor(piece: Node3D) -> float:
	var gems := worn()
	if gems.is_empty():
		return 1.0
	var now: float = main.call("_now")
	var f := 1.0
	if now < float(main.get_meta("powerful_until", -INF)):  # 001: after killing an elite pack
		f *= 1.0 + POWERFUL_BONUS
	if _elite(piece):  # 001 secondary: versus elites
		f *= 1.0 + _s(gems, "001")
	if now < float(piece.get_meta("chill_until", -INF)) or now < float(piece.get_meta("stunned_until", -INF)):
		f *= 1.0 + _v(gems, "002") * 10.0 / 100.0  # 002: control-impaired enemies ([VALUE1*10]%)
	if gems.has("012") and main.walker != null:  # 012: per 10 yards between, up to 50
		var steps := mini(int(Vector2(piece.position.x - main.walker.position.x, piece.position.y - main.walker.position.y).length()
				/ ZEI_STEP), ZEI_MOST)
		f *= 1.0 + _v(gems, "012") * steps / 100.0
	if gems.has("018"):  # 018: each attack on it makes it take more; the secondary: bosses and guardians
		f *= 1.0 + float(piece.get_meta("stricken", 0)) * _v(gems, "018") / 100.0
		if String(main.call("_rank", piece)) in ["unique", "boss"] or piece.get_meta("rift_guardian", false):
			f *= 1.0 + _s(gems, "018")
	if gems.has("005") and now < float(piece.get_meta("toxin_until", -INF)):  # 005 secondary: poisoned
		f *= 1.0 + _s(gems, "005")
	if gems.has("013") and bool(main.get("blow_primary")):  # 013: primary skills
		f *= 1.0 + _v(gems, "013") * 10.0 / 100.0
	if gems.has("015") and now < channelled_until:  # 015: per stack, after a channelled skill's spending
		f *= 1.0 + _v(gems, "015") * channelled / 100.0
	return f


## After a blow of the hero's landed on `piece` (alive): the gems' on-hit effects.
func hit(piece: Node3D, crit: bool) -> void:
	var gems := worn()
	var now: float = main.call("_now")
	if gems.is_empty():
		return
	if gems.has("018"):
		piece.set_meta("stricken", int(piece.get_meta("stricken", 0)) + 1)
	var weapon := float(main.call("_weapon_hit")) * float(main.call("_damage_scale"))
	if gems.has("005"):  # 005: poison all enemies hit, [VALUE1*100]% weapon damage over 10 s
		_over_time(piece, weapon * _v(gems, "005"), TOXIN_SECONDS, "poison", "toxin_id")
		piece.set_meta("toxin_until", now + TOXIN_SECONDS)
	if gems.has("009"):  # 009: each hit, more healing received, 5 s, up to 10 stacks
		invigorated = stacked(invigorated, invigorated_until, now, INVIGORATE_MOST)
		invigorated_until = now + INVIGORATE_SECONDS
	if gems.has("012") and _s(gems, "012") > 0.0 and randf() < _s(gems, "012"):  # 012 secondary: stun
		main.call("control_foe", piece, "stun", STUN_SECONDS)  # (the engine's one crowd control)
	if gems.has("013") and _s(gems, "013") > 0.0 and bool(main.get("blow_primary")):  # 013 secondary
		main.call("heal_hero", _s(gems, "013") * float(main.life_max))
	if crit and gems.has("006"):  # 006: critical hits make it bleed, over 3 s
		_over_time(piece, weapon * _v(gems, "006"), PAIN_SECONDS, "bleed", "pain_id")
	if gems.has("004") and randf() < WREATH_CHANCE:  # 004: a wreath of lightning about the hero, 3 s
		main.set_meta("wreath_until", float(main.call("_now")) + WREATH_SECONDS)
		_wreath(weapon * _v(gems, "004"), int(WREATH_SECONDS / TICK))
	if gems.has("007") and randf() < MIRINAE_CHANCE:  # 007: smite a nearby enemy, heal 3%
		var near := _foes_near(main.walker.position, MIRINAE_REACH)
		if not near.is_empty():
			main.call("hurt_foe", near.pick_random(), weapon * _v(gems, "007"), true, "holy", true)
		main.call("heal_hero", MIRINAE_HEAL * float(main.life_max))


## The chill of the hero's cold blows: 021 slows more.
func chill_bonus() -> float:
	return _v(worn(), "021")


## The crit chance against `piece`: 021 secondary on chilled ones.
func crit_bonus(piece: Node3D) -> float:
	var gems := worn()
	return _s(gems, "021") if gems.has("021") and float(main.call("_now")) < float(piece.get_meta("chill_until", -INF)) else 0.0


## A foe the hero killed: 001's elite buff, 003's experience, 014's gold.
func killed(piece: Node3D) -> int:
	var gems := worn()
	if gems.is_empty():
		return 0
	var rank := String(main.call("_rank", piece))
	if gems.has("001") and rank in ["champion", "rare"]:
		main.set_meta("powerful_until", float(main.call("_now")) + _v(gems, "001"))
	if gems.has("011") and _s(gems, "011") > 0.0 and randf() < _s(gems, "011"):  # 011 secondary
		staggered = 0.0
	if gems.has("014") and randf() < _v(gems, "014"):
		var g: Object = main.call("_native_game")
		for i in 5:  # an explosion of gold (ours: five piles)
			main.call("_drop", g, {"gold": randi_range(5, 20)}, piece.position)
	return int(round(_v(gems, "003")))


## The factor on damage the hero takes of `kind`: 016 non-physical, 019 melee (physical, ours).
func taken_factor(kind: String) -> float:
	var gems := worn()
	if kind == "physical" or kind == "":
		return 1.0 - clampf(_v(gems, "019"), 0.0, 0.95)
	return 1.0 - clampf(_v(gems, "016"), 0.0, 0.95)


## A blow the hero took (physical): 020's thorns on the nearest foe in melee reach.
func struck(kind: String) -> void:
	var gems := worn()
	if not gems.has("020") or (kind != "physical" and kind != ""):
		return
	var near := _foes_near(main.walker.position, THORNS_REACH)
	if not near.is_empty():
		main.call("hurt_foe", near[0], _v(gems, "020"), true, "thorns", true)


## Life per second: 017.
func life_regen() -> float:
	return _v(worn(), "017")


## An attack of the hero's (a swing or a skill): 008's Swiftness.
func attacked() -> void:
	if worn().has("008"):
		var now: float = main.call("_now")
		swift = stacked(swift, swift_until, now, SWIFT_MOST)
		swift_until = now + SWIFT_SECONDS


func _swift() -> int:
	return swift if worn().has("008") and float(main.call("_now")) < swift_until else 0


## A skill used: 015 stacks when it is channelled and spends.
func cast(is_channelled: bool, cost: float) -> void:
	if is_channelled and cost > 0.0 and worn().has("015"):
		var now: float = main.call("_now")
		channelled = stacked(channelled, channelled_until, now, CHANNEL_MOST)
		channelled_until = now + CHANNEL_SECONDS


## The factor on the hero's attack speed: 008's 1% a stack, 006 secondary's per bleeding foe near.
func attack_speed() -> float:
	var gems := worn()
	var f := 1.0 + SWIFT_SPEED * _swift()
	if gems.has("006") and _s(gems, "006") > 0.0 and main.walker != null:
		var now: float = main.call("_now")
		var bleeding := _foes_near(main.walker.position, FRENZY_REACH).filter(func(p: Node3D) -> bool:
			return now < float(p.get_meta("bleeding_until", -INF)))
		f *= 1.0 + _s(gems, "006") * bleeding.size()
	return f


## The factor on the skills' cooldowns: 008 secondary's per stack, 022 secondary's 75% after a level.
func cooldown_factor() -> float:
	var gems := worn()
	var f := 1.0 - clampf(_s(gems, "008") * _swift(), 0.0, 0.95)
	if float(main.call("_now")) < level_until:
		f *= 0.25
	return f


## 022 secondary: no resource costs for a while after a level gained.
func free_costs() -> bool:
	return float(main.call("_now")) < level_until


func leveled() -> void:
	var gems := worn()
	if gems.has("022") and _s(gems, "022") > 0.0:
		level_until = float(main.call("_now")) + _s(gems, "022")


## The factor on the healing the hero receives: 009's per stack.
func heal_factor() -> float:
	var gems := worn()
	return 1.0 + _v(gems, "009") * invigorated if gems.has("009") and float(main.call("_now")) < invigorated_until else 1.0


## 009 secondary: the hero is not chilled (immune to control impairing effects).
func control_immune() -> bool:
	return _s(worn(), "009") > 0.0


## The factor on the damage of the hero's companions (ours: its pets): 010.
func pet_factor() -> float:
	return 1.0 + _v(worn(), "010") * 10.0 / 100.0


## The factor on the hero's walking speed: 004 secondary in the wreath, 014 secondary after gold.
func move_factor() -> float:
	var gems := worn()
	var now: float = main.call("_now")
	var f := 1.0
	if gems.has("004") and now < float(main.get_meta("wreath_until", -INF)):
		f *= 1.0 + _s(gems, "004")
	if gems.has("014") and now < rush_until:
		f *= 1.0 + _s(gems, "014")
	return f


func picked_gold() -> void:
	rush_until = float(main.call("_now")) + RUSH_SECONDS


## The factor on a foe's walking: 002 secondary's aura slows those within 15 yards.
func foe_slow(piece: Node3D) -> float:
	var gems := worn()
	if not gems.has("002") or _s(gems, "002") <= 0.0 or main.walker == null or not main.call("_foe", piece):
		return 1.0
	var d: Vector3 = piece.position - main.walker.position
	return 1.0 - clampf(_s(gems, "002"), 0.0, 0.95) if Vector2(d.x, d.y).length() <= SLOW_REACH else 1.0


## The factor on the hero's armour: 015 secondary's per stack.
func armour_factor() -> float:
	var gems := worn()
	return 1.0 + _s(gems, "015") * channelled if gems.has("015") and float(main.call("_now")) < channelled_until else 1.0


## The factor on the hero's resistances to the elements: 016 secondary below half life.
func resist_factor(kind: String) -> float:
	var gems := worn()
	if kind == "physical" or _s(gems, "016") <= 0.0 or float(main.life) >= float(main.life_max) * HURT_BELOW:
		return 1.0
	return 1.0 + _s(gems, "016")


## 003 secondary: the item it is set in needs no level (rank 25 reached).
func no_level_requirement(item: Dictionary) -> bool:
	if main.loot == null:
		return false
	var rows: Dictionary = main.loot.get("by_gbid")
	for gb: Variant in item.get("gems", []):
		var row: Dictionary = rows.get(int(gb), {})
		if is_legendary_gem(row) and number(row) == "003" and rank_of(row) >= int(row.get("jewel_secondary_rank", 0)):
			return true
	return false


## A blow coming at the hero, `amount` after its armour and resistances, of `kind`, from `by` (a foe,
## or null): what of it the hero takes now. 008's dodge, 016's and 019's reductions, 005 secondary's
## weakened poisoned foe, 017 secondary's shield, 011's stagger; then 020's thorns.
func incoming(amount: float, kind: String, by: Variant) -> float:
	dodged = false
	var gems := worn()
	if gems.is_empty():
		return amount
	var now: float = main.call("_now")
	if gems.has("008") and randf() < _v(gems, "008") * _swift() / 100.0:
		dodged = true
		return 0.0
	amount *= taken_factor(kind)
	if is_instance_valid(by) and by is Node3D and gems.has("005") and now < float((by as Node3D).get_meta("toxin_until", -INF)):
		amount *= 1.0 - clampf(_s(gems, "005"), 0.0, 0.95)
	if shield > 0.0:
		var soaked := minf(shield, amount)
		shield -= soaked
		amount -= soaked
	if gems.has("011") and _v(gems, "011") > 0.0 and amount > 0.0:
		var later := amount * STAGGER_SHARE
		staggered += later
		staggered_rate = staggered / _v(gems, "011")
		amount -= later
	struck(kind)
	return amount


## Every frame: 011's staggered damage, 017 secondary's shield, 007 secondary's smite, 022's ring.
func tick(delta: float) -> void:
	if main.walker == null or bool(main.get("hero_dead")):
		staggered = 0.0
		return
	var gems := worn()
	var now: float = main.call("_now")
	if staggered > 0.0:
		var bit := minf(staggered, maxf(staggered_rate, 1.0) * delta)
		staggered -= bit
		main.call("drain_life", bit)
	if not gems.has("011"):
		staggered = 0.0
	if gems.has("017") and _s(gems, "017") > 0.0 and now - float(main.get("last_hurt")) > QUIET_SECONDS:
		shield = _s(gems, "017") * _v(gems, "017")  # 200% of the gem's Life per Second
	elif not gems.has("017"):
		shield = 0.0
	if not gems.has("007") and not gems.has("022"):
		return
	var weapon := float(main.call("_weapon_hit")) * float(main.call("_damage_scale"))
	if gems.has("007") and _s(gems, "007") > 0.0 and now >= smite_at:
		smite_at = now + _s(gems, "007")
		var near := _foes_near(main.walker.position, MIRINAE_REACH)
		if not near.is_empty():
			main.call("hurt_foe", near.pick_random(), weapon * _v(gems, "007"), true, "holy", true)
	if gems.has("022") and now >= ring_at:
		ring_at = now + RING_EVERY
		for p: Node3D in _foes_near(main.walker.position, RING_REACH):
			main.call("hurt_foe", p, weapon * _v(gems, "022") / 100.0, true, "fire", true)


func _foes_near(at: Vector3, reach: float) -> Array:
	var out: Array = []
	for p: Node3D in main.world_actors:
		if is_instance_valid(p) and p.visible and not p.get_meta("dead", false) and main.call("_target_foe", p) \
				and Vector2(p.position.x - at.x, p.position.y - at.y).length() <= reach:
			out.append(p)
	out.sort_custom(func(a: Node3D, b: Node3D) -> bool: return a.position.distance_to(at) < b.position.distance_to(at))
	return out


func _over_time(piece: Node3D, total: float, seconds: float, kind: String, id_key: String) -> void:
	if total <= 0.0:
		return
	# the engine's one damage over time (main.gd add_dot), its own per gem: a new one replaces it (max 1)
	main.call("add_dot", piece, total, seconds, kind, id_key, 0, 1)


func _wreath(per_tick: float, left: int) -> void:
	if left <= 0 or main.walker == null or per_tick <= 0.0:
		return
	get_tree().create_timer(TICK).timeout.connect(func() -> void:
		if main.walker == null or not is_instance_valid(main.walker):
			return
		for p: Node3D in _foes_near(main.walker.position, WREATH_REACH):
			main.call("hurt_foe", p, per_tick, true, "lightning", true)
		_wreath(per_tick, left - 1))


## The game's description `text` (ItemPassivePowerDescriptions.stl) with `value` for {VALUE1}: its
## [expression|decimals|] parts worked out, its colour tags left out.
static func fill(text: String, value: float) -> String:
	var out := text
	var brackets := RegEx.create_from_string("\\[([^\\[\\]]+)\\]")
	for m: RegExMatch in brackets.search_all(text):
		var parts := m.get_string(1).split("|")
		var e := Expression.new()
		if e.parse(parts[0].replace("{VALUE1}", str(value))) != OK:
			continue
		var x: Variant = e.execute()
		if e.has_execute_failed() or not (x is float or x is int):
			continue
		var digits := int(parts[1]) if parts.size() > 1 and parts[1].is_valid_int() else -1
		out = out.replace(m.get_string(0), ("%." + str(digits) + "f") % float(x) if digits >= 0 else _compact(float(x)))
	out = out.replace("{VALUE1}", _compact(value))
	return TextMarks.resolve(RegEx.create_from_string("\\{/?c[^}]*\\}").sub(out, "", true))


## A number as short as it reads: whole, else up to two decimals.
static func _compact(x: float) -> String:
	if is_equal_approx(x, round(x)):
		return str(int(round(x)))
	return ("%.2f" % x).trim_suffix("0")


var _texts := {}


## The lines a gem's tooltip adds: its power's description at its rank, its secondary's (and from which
## rank it holds).
func describe(row: Dictionary) -> Array:
	var g: Object = main.call("_native_game")
	if g == null or not is_legendary_gem(row):
		return []
	if _texts.is_empty():
		for loc: String in [String(main.get("name_locale")), "enUS"]:
			var list := "StringList" + char(92) + "ItemPassivePowerDescriptions.stl|" + loc
			if bool(g.call("has", list)):
				_texts = g.call("string_list", list)
				break
	var rank := rank_of(row)
	var own := 0.0
	var power := -1
	for a: Dictionary in row.get("attributes", []):
		if int(a["attribute"]) == ITEM_POWER_PASSIVE:
			own = _run(a["code"])
			power = int(a["param"])
	var lines: Array = []
	var text := String(_texts.get(int(g.call("hash33", String(g.call("sno_name", 29, power)))), ""))
	if not text.is_empty():
		lines.append(fill(text, value_at(own, _run((row["jewel_upgrade"] as Dictionary)["code"]), rank)))
	var sec: Dictionary = row["jewel_secondary"]
	var sec_text := String(_texts.get(int(g.call("hash33", String(g.call("sno_name", 29, int(sec.get("param", -1)))))), ""))
	if not sec_text.is_empty():
		var at := int(row.get("jewel_secondary_rank", 0))
		lines.append(("" if rank >= at else "(%d) " % at) + fill(sec_text, _run(sec["code"])))
	var top := int(row.get("jewel_max_rank", 0))
	if top > 0:
		lines.append("%d / %d" % [rank, top])
	return lines
