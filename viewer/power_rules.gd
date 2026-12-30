## What a power's own tags say of its use: the weapon it needs, whether a stunned, feared or rooted hero may start
## it and what it breaks, what cannot touch its caster while it runs, how much of an on-hit effect it brings, its
## own hit sound and hit effects, its special deaths, its off-hand and rune animations. Names from the files' tag
## table (d3sno cov_tags). Static: `runes` of skills.gd are the hero's.
extends RefCounted

const SkillsLib := preload("res://viewer/skills.gd")

const FAILS_IF_ROOTED := 0x50280     # FailsIfImmobilized (default 0)
const FAILS_IF_STUNNED := 0x50282    # default 1
const FAILS_IF_FEARED := 0x50285     # default 1
const BREAKS_IMMOBILIZE := 0x50270
const BREAKS_ROOT := 0xA6800
const BREAKS_SNARE := 0xA6801
const BREAKS_STUN := 0xA6802
const BREAKS_FEAR := 0xA6803
const RECOIL_IMMUNE := 0x50290
const KNOCKBACK_IMMUNE := 0x502A0
const INVULNERABLE := 0x503A1        # Is Invulnerable During
const UNINTERRUPTABLE := 0x503A2     # Is Uninterruptable During
const CANCELLABLE := 0x50360         # Is Cancellable (default 1)
const CANCELS_OTHERS := 0x50370      # Cancels Other Powers: begun over another power's animation
const NO_RECAST := 0x50381           # No Recast Until Last Anim Frame
const TAKES_FOES := [0x501B0, 0x501B1]  # TargetEnemies, CastTargetEnemies
const NEEDS_TARGET := 0x502F0        # RequiresTarget: someone or a place; none: it is cast where the hero stands
const NEEDS_ACTOR := 0x50230         # RequiresActorTarget
const NEEDS_CORPSE := 0x503AF        # CastTargetNecroCorpsesOnly
const CORPSES_BY_CURSOR := 0xAF401   # how far around the cursor its corpses are looked for
const CORPSES_BY_SELF := 0xAF402     # and around the hero
const FAILS_WITHOUT_CORPSE := 0xAF403
const MELEE := 10.0                  # ours: an Attack Radius up to this is a blow struck at arm's length
const PATHS := 0x50250               # CanPathDuringWalk
const STAYS := 0x50240               # DontWalkCloserIfOutOfRange
const EXTENDS := 0xA7331             # Extends Target To Attack Radius
const PATH_CLIP := 0xA7332           # Check Path Then Clip To Pathable Attack Radius
const PAD_AUTO := 0x98000            # Controller Auto Targets
const PAD_AUTO_ON := 0xAE200         # Controller Auto Targeting Enabled (default 1)
const PAD_MIN_RANGE := 0x98001       # Controller Min Range
const PAD_OFFSET := 0x98005          # Controller Offset From Auto Target
const PAD_RADIAL := 0xAE203          # Controller Prefers Radial Targetting
const ITEM_TYPE := 0x50500           # Item Type Requirement (an item type's gbid, -1 none)
const COMBO_PROC := 0x50864          # Combo Level 1..3 On Hit Proc Coefficient
const RUNE_PROC := 0xB0100           # NoRune, RuneA .. RuneE Proc Scalar
const HIT_SOUND := 0x40121           # Hitsound Override (0 none)
const OWN_HIT_EFFECTS := 0xA7000     # Override Hit Effects: these two in place of the target's own
const CRIT_EFFECT := 0xA7001
const HIT_EFFECT := 0xA7002
const DEATH_CHANCE := 0x50354        # Special Death Chance, Type; Rune A's at 0x503C0, 0x503C1, ...
const DEATH_TYPE := 0x50356
const DEATH_RUNES := 0x503C0
const OFFHAND_ANIMATION := 0x40207
const RUNE_ANIMATION := 0x40211      # Animation Tag Rune A..E
const COMBO_RUNE_ANIMATION := 0x40411  # Combo Animation 1 Rune A..E; stage n at + 0x10 n
## A special death's kind (SPECIALDEATH_*, from 0) -> its death animation's tag; the dead pose is + 0x1000
## (braki 64 B3: lava, disintegrate, pulverize, plagued, dismember, decapitation, acid, sacrifice, spirit).
const DEATHS := [0x12130, 0x12050, 0x12060, 0x12080, 0x12090, 0x12070, 0x12100, 0x12110, 0x12150]
const PLAGUED := 3

static var kept := {}                # power, tag and rune -> its number


static func rune_of(power: String) -> int:
	return int(SkillsLib.runes.get(power, -1))


static func number(g: Object, power: String, tag: int, fallback: float) -> float:
	if g == null or power.is_empty():
		return fallback
	var key := [power, tag, rune_of(power)]
	if not kept.has(key):
		kept[key] = SkillsLib.value_or(g, power, tag, fallback)
	return kept[key]


static func has(g: Object, power: String, tag: int, fallback := 0.0) -> bool:
	return number(g, power, tag, fallback) != 0.0


## Whether a power may be aimed at a foe at all; one that may not goes to the place it stands on.
static func takes_foes(g: Object, power: String) -> bool:
	return power.is_empty() or TAKES_FOES.any(func(tag: int) -> bool: return has(g, power, tag))


## Whether the hero walks nearer to a foe out of the power's range before it is used: a power that needs a target,
## and one struck at arm's length (ours: Grim Scythe needs none, and would cut the air).
static func walks_up(g: Object, power: String) -> bool:
	if power.is_empty():
		return true
	if not takes_foes(g, power) or has(g, power, STAYS):
		return false
	var reach := number(g, power, SkillsLib.TAG_ATTACK_RADIUS, 0.0)
	return has(g, power, NEEDS_TARGET) or reach > 0.0 and reach <= MELEE


## The share of on-hit effects a blow of the power brings: its On Hit Proc Coefficient, times its rune's Proc
## Scalar, times a combo stage's own (that the three multiply is our reading).
static func proc(g: Object, power: String, stage := -1) -> float:
	var share := number(g, power, SkillsLib.TAG_PROC_COEFFICIENT, 1.0) * rune_proc(g, power)
	return share * number(g, power, COMBO_PROC + stage, 1.0) if stage >= 0 and stage < 3 else share


static func rune_proc(g: Object, power: String) -> float:
	return number(g, power, RUNE_PROC + clampi(rune_of(power), -1, 4) + 1, 1.0)


## The item type (gbid) a power needs in one of the hands; -1 none.
static func item_type(g: Object, power: String) -> int:
	return int(number(g, power, ITEM_TYPE, -1.0))


## Every special death the power can cause (their animations are read ahead of a fight).
static func deaths_of(g: Object, power: String) -> Array:
	var out := []
	for tag: int in [DEATH_TYPE] + ([DEATH_RUNES + 2 * rune_of(power) + 1] if rune_of(power) >= 0 else []):
		var kind := int(number(g, power, tag, -1.0))
		if kind >= 0 and kind < DEATHS.size() and not out.has(DEATHS[kind]):
			out.append(DEATHS[kind])
	return out


## A blow's special death: its death animation tag, or -1; `roll` in 0..1. The rune's own chance and kind when
## it has a kind, else the power's.
static func special_death(g: Object, power: String, roll: float) -> int:
	if g == null or power.is_empty():
		return -1
	var chance := number(g, power, DEATH_CHANCE, 0.0)
	var kind := int(number(g, power, DEATH_TYPE, -1.0))
	var rune := rune_of(power)
	if rune >= 0:
		var own := int(number(g, power, DEATH_RUNES + 2 * rune + 1, -1.0))
		if own >= 0:
			kind = own
			chance = number(g, power, DEATH_RUNES + 2 * rune, 0.0)
	return DEATHS[kind] if kind >= 0 and kind < DEATHS.size() and roll < chance else -1


## The animation tags a use tries, in order: the off hand's when it strikes, the rune's own, the power's; a
## combo stage's likewise (without an off hand's).
static func animations(g: Object, power: String, stage: int, off_hand: bool) -> Array:
	var out := []
	var rune := rune_of(power)
	if stage >= 0:
		if rune >= 0:
			out.append(SkillsLib.int_tag(g, power, COMBO_RUNE_ANIMATION + 0x10 * stage + rune, -1))
		out.append(SkillsLib.int_tag(g, power, SkillsLib.TAG_COMBO_ANIMATION + stage, -1))
	else:
		if off_hand:
			out.append(SkillsLib.int_tag(g, power, OFFHAND_ANIMATION, -1))
		if rune >= 0:
			out.append(SkillsLib.int_tag(g, power, RUNE_ANIMATION + rune, -1))
	out.append(SkillsLib.int_tag(g, power, SkillsLib.TAG_ANIMATION, -1))
	return out
