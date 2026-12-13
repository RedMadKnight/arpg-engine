## Legendary gems (Unique_Gem_001_x1 ... 022, GameBalance\Items_Legendary.gam): set in a ring's or
## amulet's socket, each gives its power (Item_Power_Passive, attribute 1288, the power its param).
## Its value at rank r: its own attribute's formula plus r times its upgrade attribute's
## (ItemDefinition JewelUpgradeAttribute, +0x260); from its secondary rank (+0x290, 25) on, its
## secondary power with its own value too (JewelSecondaryEffectAttribute, +0x278). Its highest rank
## +0x294 (-1: none). What each power does is the game's description of it
## (StringList\ItemPassivePowerDescriptions.stl, by the power's name, {VALUE1} its value); main.gd and
## this file do it where the engine has the like (see README). Ours: a gem's rank kept per hero and
## kind (the engine's items carry none), one of each kind worn, the upgrade chance.
extends Node

const PREFIX := "Unique_Gem_"
const SECONDARY := "U"  # the secondary power: ItemPassive_Unique_Gem_001U_x1
const ITEM_POWER_PASSIVE := 1288
## The upgrade's chance (ours): sure at ten tiers above the rank, less by 4 points a tier below that.
const UPGRADE_SURE_ABOVE := 10
const UPGRADE_STEP := 0.04
const UPGRADE_LEAST := 0.01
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


## The upgrade's chance at greater rift `tier` for a gem of `rank` (ours).
static func upgrade_chance(tier: int, rank: int) -> float:
	return clampf(1.0 - UPGRADE_STEP * float(rank + UPGRADE_SURE_ABOVE - tier), UPGRADE_LEAST, 1.0)


## Whether `rank` can go one higher (a highest rank of -1 or 0: none).
static func can_rise(rank: int, max_rank: int) -> bool:
	return max_rank <= 0 or rank < max_rank


func _run(code: Variant) -> float:
	var g: Object = main.call("_native_game")
	if g == null or not (code is PackedByteArray) or (code as PackedByteArray).is_empty():
		return 0.0
	return float((g.call("formula_run", code) as Dictionary).get("value", 0.0))


func rank_of(row: Dictionary) -> int:
	return int((main.current_hero.get("gem_ranks", {}) as Dictionary).get(String(row["name"]), 0))


## {number: {value, secondary (null or its value), rank, row}} of the gems in the worn items (one
## of each kind counts).
func worn() -> Dictionary:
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


func _elite(piece: Node3D) -> bool:
	return String(main.call("_rank", piece)) in ["champion", "rare", "minion", "unique", "boss"]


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
	return f


## After a blow of the hero's landed on `piece` (alive): the gems' on-hit effects.
func hit(piece: Node3D, crit: bool) -> void:
	var gems := worn()
	if gems.is_empty():
		return
	if gems.has("018"):
		piece.set_meta("stricken", int(piece.get_meta("stricken", 0)) + 1)
	var weapon := float(main.call("_weapon_hit")) * float(main.call("_damage_scale"))
	if gems.has("005"):  # 005: poison all enemies hit, [VALUE1*100]% weapon damage over 10 s
		_over_time(piece, weapon * _v(gems, "005"), TOXIN_SECONDS, "poison", "toxin_id")
	if crit and gems.has("006"):  # 006: critical hits make it bleed, over 3 s
		_over_time(piece, weapon * _v(gems, "006"), PAIN_SECONDS, "bleed", "pain_id")
	if gems.has("004") and randf() < WREATH_CHANCE:  # 004: a wreath of lightning about the hero, 3 s
		main.set_meta("wreath_until", float(main.call("_now")) + WREATH_SECONDS)
		_wreath(weapon * _v(gems, "004"), int(WREATH_SECONDS / TICK))
	if gems.has("007") and randf() < MIRINAE_CHANCE:  # 007: smite a nearby enemy, heal 3%
		var near := _foes_near(main.walker.position, MIRINAE_REACH)
		if not near.is_empty():
			main.call("hurt_foe", near.pick_random(), weapon * _v(gems, "007"), true, "holy", true)
		main.life = minf(main.life_max, main.life + MIRINAE_HEAL * main.life_max)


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


func _foes_near(at: Vector3, reach: float) -> Array:
	var out: Array = []
	for p: Node3D in main.world_actors:
		if is_instance_valid(p) and p.visible and not p.get_meta("dead", false) and main.call("_foe", p) \
				and Vector2(p.position.x - at.x, p.position.y - at.y).length() <= reach:
			out.append(p)
	out.sort_custom(func(a: Node3D, b: Node3D) -> bool: return a.position.distance_to(at) < b.position.distance_to(at))
	return out


func _over_time(piece: Node3D, total: float, seconds: float, kind: String, id_key: String) -> void:
	if total <= 0.0:
		return
	var ticks := maxi(1, int(round(seconds / TICK)))
	var id := int(piece.get_meta(id_key, 0)) + 1
	piece.set_meta(id_key, id)
	for i in ticks:
		get_tree().create_timer(TICK * (i + 1)).timeout.connect(func() -> void:
			if is_instance_valid(piece) and not piece.get_meta("dead", false) and int(piece.get_meta(id_key, 0)) == id:
				main.call("hurt_foe", piece, total / ticks, true, kind, true))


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
	return RegEx.create_from_string("\\{/?c[^}]*\\}").sub(out, "", true)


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
