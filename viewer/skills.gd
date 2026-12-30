## A hero class's skills (milestone 5, begun): its skill kit (SkillKit\<class>.skl) and each skill's
## name and description from the game's power texts (StringList\Powers.stl, labels <power>_name and
## <power>_desc), the description's values filled in by the power's formulas (D3Game.power_evaluate,
## d3sno's evaluator).
##
## A description names values as {Script Formula N} (General tag 0x41100 + (N / 10) * 0x100 +
## (N % 10) * 0x10, d3sno formula_tag) or {<tag name>} (d3sno cov_tags.tsv, power_general: a few
## common ones are built in, all of them when d3sno is set), computes with them in [...] and picks a
## word's plural with |4second:seconds; (text_marks.gd). How the game rounds and formats the numbers is not described;
## ours: whole numbers as they are, others to two places. Colour marks ({c_gold}...{/c}) become BBCode.
## The context the formulas see is ours: skill level and item level 1, random values at their
## maximum, no attributes (a formula reading an attribute gives 0 and a warning, as in d3sno).

const POWER_TAGS := {  # d3sno cov_tags.tsv, table power_general
	"Cooldown Time": 0x50058,
	"Resource Cost": 0x50790,
	"Resource Cost Reduction": 0x50798,
	"Resource Gained On First Hit": 0x5079B,
	"Spirit Gained": 0xA7380,  # power_tuning: the Monk's generators
}
const TAG_ANIMATION := 0x40200  # Animation Tag (TAG_POWER_ANIMATION_TAG)
const CLASS_SKILL_LEVEL := 1
const CLASS_ITEM_LEVEL := 2
const COLOURS := {"c_gold": "#e6c35c", "c_green": "#4cd964", "c_yellow": "#f2e94e", "c_red": "#e5533d",
		"c_blue": "#6fa8ff", "c_grey": "#a0a0a0", "c_white": "#ffffff", "c_orange": "#f0a040"}

static var tag_names := {}  # name -> tag (POWER_TAGS, then d3sno's table when d3sno is set)


## The class of a hero actor, a word of RESOURCES, whatever stands before it in the name ("Barbarian_Male",
## "X1_Crusader_Female", "p6_Necro_Male" -> "necromancer"); the name's first word for no class.
static func class_word(hero: String) -> String:
	var base := hero.get_file().get_basename().to_lower()
	for word: String in RESOURCES:
		if base.contains(word):
			return word
	return "necromancer" if base.contains("necro") else base.get_slice("_", 0)


## The skill kit of a hero actor ("Barbarian_Male" -> SkillKit\Barbarian.skl, "Crusader_Female" ->
## SkillKit\X1_Crusader.skl): the kit whose name ends in the actor's class. "" when none.
static func kit_for(g: Object, hero: String) -> String:
	var word := class_word(hero)
	for n: String in g.call("list", "SkillKit" + char(92) + "*"):
		var base := n.get_file().get_basename().to_lower()
		if base == word or base.ends_with("_" + word):
			return n
	return ""


## Load the power tag names of d3sno's cov_tags.tsv (power_general), once.
static func load_tag_names(d3sno_dir: String) -> void:
	if tag_names.size() > POWER_TAGS.size():
		return
	tag_names.merge(POWER_TAGS)
	if d3sno_dir.is_empty():
		return
	var file := FileAccess.open(d3sno_dir.path_join("d3sno/data/cov_tags.tsv"), FileAccess.READ)
	if file == null:
		return
	while not file.eof_reached():
		var row := file.get_line().split("\t")
		if row.size() > 2 and row[0] in ["power_general", "power_tuning"] and row[1].begins_with("0x") \
				and not row[2].is_empty() and not tag_names.has(row[2]):
			tag_names[row[2]] = row[1].hex_to_int()


## The kit's active skills in kit order: [{"power", "name", "unlock_level", "runes", "category"}].
static func actives(g: Object, kit: String, texts: Dictionary) -> Array:
	var out := []
	var info: Dictionary = g.call("skill_kit_info", kit)
	for a: Dictionary in info.get("actives", []):
		var power := String(a["power"])
		if power.is_empty():
			continue
		var base := power.get_file().get_basename()
		var name := String(texts.get(label_hash(base + "_name"), base))
		out.append({"power": power, "name": name, "unlock_level": int(a["unlock_level"]),
				"runes": a["rune_unlock_levels"], "category": int(a.get("new_category", a.get("category", 0)))})
	out.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return x["unlock_level"] < y["unlock_level"])
	return out


## The kit's active skills that carry a Synergy Power (General 0x50054, braki2 206), in kit order:
## [{"power": the active skill, "synergy": the power it names (a path)}]. While the active skill is on the
## bar its synergy power is applied with the passives (its passive part: an aura, a bonus, an on-hit).
const TAG_SYNERGY_POWER := 0x50054


static func synergies(g: Object, kit: String) -> Array:
	var out := []
	var info: Dictionary = g.call("skill_kit_info", kit)
	var group := int(g.call("sno_group", "Power" + char(92) + "*.pow"))
	for a: Dictionary in info.get("actives", []):
		var power := String(a["power"])
		if power.is_empty() or group < 0:
			continue
		var handle := int_tag(g, power, TAG_SYNERGY_POWER, -1)
		var name := String(g.call("sno_name", group, handle)) if handle > 0 else ""
		if not name.is_empty():
			out.append({"power": power, "synergy": "Power" + char(92) + name + ".pow"})
	return out


## The kit's passive skills (its trait list, braki2 182) in kit order: [{"power", "name", "unlock_level"}];
## the hidden ones (the entry's hidden flag) left out (ours: what grants them is not read).
static func passives(g: Object, kit: String, texts: Dictionary) -> Array:
	var out := []
	var info: Dictionary = g.call("skill_kit_info", kit)
	for t: Dictionary in info.get("traits", []):
		var power := String(t["power"])
		if power.is_empty() or bool(t.get("hidden", false)):
			continue
		var base := power.get_file().get_basename()
		out.append({"power": power, "name": String(texts.get(label_hash(base + "_name"), base)),
				"unlock_level": int(t["unlock_level"])})
	return out


const TextMarks := preload("res://viewer/text_marks.gd")


static func label_hash(label: String) -> int:
	return ClassDB.class_call_static("D3Game", "hash33", label)


static func formula_tag(slot: int) -> int:
	return 0x41100 + (slot / 10) * 0x100 + (slot % 10) * 0x10


## A tag's value with our context (skill and item level `level`); warnings appended to `warnings`.
## The hero's attributes the power formulas read besides the levels (the attributes' Switch ids,
## d3sno's x360_attributes.tsv): the chosen rune of the power (Rune_A .. Rune_E, 1 for the chosen
## one, 0 for the others) and the hero's attacks a second (Attacks_Per_Second_Total). A formula reads
## them as this power's (-2) or any power's (-1) attribute. Set by the game (main.gd).
const ATTR_RUNE_A := 690
const ATTR_ATTACKS_PER_SECOND := 201
static var runes := {}                 # power -> the chosen rune (0 .. 4 for A .. E); none: no rune
static var attacks_per_second := 1.0
const CLASS_HERO_LEVEL := 3             # the level of the one the power is on
static var hero_level := 1


static func context(power: String, level: int) -> Dictionary:
	var out := {CLASS_SKILL_LEVEL: level, CLASS_ITEM_LEVEL: level, CLASS_HERO_LEVEL: hero_level}
	for b: int in [-2, -1]:
		for r in 5:
			out["0,%d,%d,0" % [ATTR_RUNE_A + r, b]] = 1.0 if int(runes.get(power, -1)) == r else 0.0
		out["0,%d,%d,0" % [ATTR_ATTACKS_PER_SECOND, b]] = attacks_per_second
	return out


static func value(g: Object, power: String, tag: int, level: int, warnings: Array) -> float:
	var r: Dictionary = g.call("power_evaluate", power, tag, context(power, level), "maximum", 0)
	warnings.append_array(r.get("warnings", PackedStringArray()))
	return float(r.get("value", 0.0))


## The resource a blow of the skill gains: Resource Gained On First Hit (Fury), else Spirit Gained
## (the Monk's generators: Fists of Thunder 14).
static func gain(g: Object, power: String, level := 1) -> float:
	var v := value(g, power, TAG_GAIN, level, [])
	return v if v > 0.0 else value(g, power, TAG_SPIRIT_GAIN, level, [])


## A skill's description as BBCode, its values filled in (`label`: another text of its, a buff's).
static func describe(g: Object, power: String, texts: Dictionary, level := 1, label := "") -> String:
	var base := power.get_file().get_basename()
	var text := String(texts.get(label_hash(label if not label.is_empty() else base + "_desc"), ""))
	if text.is_empty():
		return ""
	var warnings := []
	var names := RegEx.create_from_string("[{]([^{}/]+?)[}]")
	# a value's name -> its number (null: not a value)
	var lookup := func(key: String) -> Variant:
		var tag := -1
		if key.begins_with("Script Formula "):
			tag = formula_tag(int(key.get_slice(" ", 2)))
		elif tag_names.has(key):
			tag = tag_names[key]
		return value(g, power, tag, level, warnings) if tag >= 0 else null
	# [...]: the names inside become numbers, then the expression its value
	var out := ""
	var at := 0
	for m: RegExMatch in RegEx.create_from_string("[[]([^][]*)[]]").search_all(text):
		out += text.substr(at, m.get_start() - at)
		at = m.get_end()
		var inner := m.get_string(1)
		# PowerTag.<power>."<tag name>": that power's value (Fists of Thunder's "Spirit Gained")
		var refs := RegEx.create_from_string('PowerTag\\.([A-Za-z0-9_]+)\\."([^"]+)"')
		for r: RegExMatch in refs.search_all(inner):
			var tag_of := int(tag_names.get(r.get_string(2), -1))
			var other := "Power" + char(92) + r.get_string(1) + ".pow"
			var got := value(g, other, tag_of, level, warnings) if tag_of >= 0 and bool(g.call("has", other)) else 0.0
			inner = inner.replace(r.get_string(0), "(%s)" % str(got))
		var expr := ""
		var i := 0
		for n: RegExMatch in names.search_all(inner):
			expr += inner.substr(i, n.get_start() - i)
			i = n.get_end()
			var v = lookup.call(n.get_string(1))
			expr += "(%s)" % (str(v) if v != null else "0")
		expr += inner.substr(i)
		var e := Expression.new()
		var result = e.execute([], null, false) if e.parse(expr) == OK else null
		out += number(float(result)) if result is float or result is int else "?"
	out += text.substr(at)
	# the other names: numbers, colours, or ?
	var done := ""
	at = 0
	for m: RegExMatch in names.search_all(out):
		done += out.substr(at, m.get_start() - at)
		at = m.get_end()
		var key := m.get_string(1)
		if key.begins_with("c_"):
			done += "[color=%s]" % COLOURS.get(key, "#ffffff")
			continue
		var v = lookup.call(key)
		done += number(v) if v != null else "?"
	done += out.substr(at)
	done = RegEx.create_from_string("[{]/c[^}]*[}]").sub(done, "[/color]", true)
	return TextMarks.resolve(done).strip_edges()  # |4second:seconds; |5he:she;


## The share of a weapon's blow the skill deals, read from its English description (`texts` the enUS
## Powers list): the first "N% weapon damage" (or "N% of your weapon damage") as N / 100; damage
## "over M seconds" counts one second's share (N / 100 / M). 0 when the description names none (a
## buff, a shout, an armour), -1 when the number could not be worked out ("?" or 0%). Our reading of
## the descriptions, not the game's damage code.
static func weapon_share(g: Object, power: String, texts: Dictionary) -> float:
	var read := _damage_words(g, power, texts)
	if read.is_empty():
		return 0.0
	var share: float = read[0]
	if share <= 0.0:
		return -1.0
	return share / read[1] if read[1] > 0.0 else share


## How many seconds the skill's damage is dealt over (its description's "over M seconds" after the
## weapon damage, as weapon_share reads it): 0 for a blow dealt at once.
static func damage_over(g: Object, power: String, texts: Dictionary) -> float:
	var read := _damage_words(g, power, texts)
	return float(read[1]) if not read.is_empty() else 0.0


## [the share, the seconds it is dealt over (0: at once)] from the description, or [] when it names
## no weapon damage.
static func _damage_words(g: Object, power: String, texts: Dictionary) -> Array:
	var shown_in := TextMarks.locale
	TextMarks.locale = "enUS"  # (an English text, read for its numbers)
	var plain := RegEx.create_from_string("\\[/?[a-z]+[^\\]]*\\]").sub(describe(g, power, texts), "", true)
	TextMarks.locale = shown_in
	var m := RegEx.create_from_string("([0-9?][0-9.,]*)%\\s+(?:of your\\s+)?weapon damage").search(plain)
	if m == null:
		return []
	var over := RegEx.create_from_string("^[^.]{0,40}?over ([0-9.]+) seconds?").search(plain.substr(m.get_end()))
	return [m.get_string(1).replace(",", "").to_float() / 100.0,
			over.get_string(1).to_float() if over != null else 0.0]


## A summoning skill's numbers from its English description (worked out from the power's formulas,
## as `describe` gives them): {"count": how many one cast summons ("Summon 3 Zombie Dogs", "an army of
## 5"; 0 when it names no number), "seconds": how long they last ("last(s) for 7 seconds", else the
## summoning sentence's "for 20 seconds"; 0 until destroyed), "max": how many may be out at once ("You
## may have 2 turrets"; "Only one" 1; 0 when it names none)}.
static func summon_words(g: Object, power: String, texts: Dictionary) -> Dictionary:
	var plain := RegEx.create_from_string("\\[/?[a-z]+[^\\]]*\\]").sub(describe(g, power, texts), "", true)
	plain = plain.replace("\n", " ")
	var out := {"count": 0, "seconds": 0.0, "max": 0}
	var count := RegEx.create_from_string("(?i)\\bsummons?\\s+(?:an army of\\s+)?([0-9]+)\\b").search(plain)
	if count != null:
		out["count"] = count.get_string(1).to_int()
	var lasts := RegEx.create_from_string("(?i)\\blasts?\\s+(?:for\\s+)?([0-9.]+)\\s+seconds?").search(plain)
	if lasts == null:
		lasts = RegEx.create_from_string("(?i)\\bsummons?\\b[^.]*?\\bfor\\s+([0-9.]+)\\s+seconds?").search(plain)
	if lasts != null:
		out["seconds"] = lasts.get_string(1).to_float()
	var most := RegEx.create_from_string("(?i)\\byou may have\\s+([0-9]+)").search(plain)
	if most != null:
		out["max"] = most.get_string(1).to_int()
	elif RegEx.create_from_string("(?i)\\bonly one\\b").search(plain) != null:
		out["max"] = 1
	return out


## What a skill does to the creatures it strikes besides damage, from its English description (the
## hero's powers carry no Stun, Slow or Knockback tags: their scripts do it; the numbers are the
## description's, worked out from the power's formulas): each sentence naming a control gives
## {"kind": stun | freeze | blind | slow | immobilize | fear | knockback, "amount": the slow's share
## (0..1), "seconds", "chance" (0..1), "stage": a combo's stage it comes with (2: "every third hit"; -1
## any)}. Frozen and blinded creatures stand as stunned ones do (main.gd control_foe). Seconds the text does not
## give are CONTROL_SECONDS (ours).
const CONTROL_SECONDS := 2.0
const CONTROL_WORDS := {"stun": "stun", "freez": "freeze", "frozen": "freeze", "blind": "blind",
		"immobiliz": "immobilize", "fear": "fear", "horrif": "fear", "knock": "knockback",
		"slow": "slow", "dazes": "slow"}


static func controls(g: Object, power: String, texts: Dictionary) -> Array:
	var plain := RegEx.create_from_string("\\[/?[a-z_]+[^\\]]*\\]").sub(describe(g, power, texts), "", true)
	var out := []
	var seen := {}
	# "frozen" only as a state that lasts ("Frozen for 3 seconds"), not a thing's look ("frozen ice")
	var word := RegEx.create_from_string("(?i)\\b(stun|freez|frozen(?= for)|blind|immobiliz|fear|horrif|knock|slow|dazes)")
	for sentence: String in plain.replace("\n", " ").split("."):
		if sentence.to_lower().contains("projectile"):
			continue  # Slow Time's bubble slows missiles, not creatures
		var m := word.search(sentence)
		if m == null:
			continue
		var kind: String = CONTROL_WORDS[m.get_string(1).to_lower()]
		if seen.has(kind):
			continue
		seen[kind] = true
		var rest := sentence.substr(m.get_start())
		var seconds := RegEx.create_from_string("for ([0-9.]+) seconds?").search(rest)
		var share := RegEx.create_from_string("by ([0-9.]+)%").search(rest)
		var chance := RegEx.create_from_string("([0-9.]+)% chance").search(sentence)
		out.append({"kind": kind, "stage": 2 if sentence.to_lower().contains("third hit") else -1,
				"amount": share.get_string(1).to_float() / 100.0 if share != null else 0.0,
				"seconds": seconds.get_string(1).to_float() if seconds != null else CONTROL_SECONDS,
				"chance": chance.get_string(1).to_float() / 100.0 if chance != null else 1.0})
	return out


## A power's kind of damage: its <rune> Damage Type tag for the chosen rune (NoRune Damage Type,
## 0xB0170, then RuneA .. RuneE 0xB0171 .. 0xB0175), named by the game's damage types (gDamageTypes,
## d3sno cov_enums_core: 0 Physical .. 6 Holy); "" when the power has none.
const TAG_DAMAGE_TYPE := 0xB0170
const DAMAGE_KINDS := ["physical", "fire", "lightning", "cold", "poison", "arcane", "holy"]


static func damage_kind(g: Object, power: String) -> String:
	var kind := int_tag(g, power, TAG_DAMAGE_TYPE + int(runes.get(power, -1)) + 1, -1)
	if kind < 0:
		kind = int_tag(g, power, TAG_DAMAGE_TYPE, -1)
	return DAMAGE_KINDS[kind] if kind >= 0 and kind < DAMAGE_KINDS.size() else ""


## The power tags of how a skill is used (d3sno cov_tags, power_general).
const TAG_ATTACK_RADIUS := 0x50850      # Attack Radius
const TAG_IS_CHANNELLED := 0x502D0      # IsChannelled: on while its button is held
const TAG_IS_TRANSLATE := 0x500B0       # IsTranslate: the hero moves with it
const TAG_WALK_MULTIPLIER := 0x510B0    # Walking Speed Multiplier
const TAG_CONTINUAL_COST := 0x507C0     # Continual Resource Cost: a channelled skill's cost as it goes on
const TAG_COST_MIN := 0x50791           # Resource Cost Min To Cast
# a combo power (IsComboPower): uses go round its stages, each with its own animation (Combo Animation
# N), reach (Combo Attack Radius N), attacks a second (Combo Attack Speed N) and contact effect group
# (Combo N-1 Contact Frame Effect Group - Male / Female)
const TAG_IS_COMBO := 0x40900
const TAG_COMBO_ANIMATION := 0x40300
const TAG_COMBO_RADIUS := 0x50851
const TAG_COMBO_SPEED := 0x50861
const TAG_ATTACK_SPEED := 0x50860    # Attack Speed: the animation's speed (default Attacks_Per_Second_Total)
const TAG_COMBO_CONTACT := 0x40870
const TAG_COMBO_CONTACT_FEMALE := 0x40890


## How many stages a combo power has (its Combo Animation tags), 0 when it is not one.
static func combo_stages(g: Object, power: String) -> int:
	if int_tag(g, power, TAG_IS_COMBO, 0) <= 0:
		return 0
	var n := 0
	while n < 3 and int_tag(g, power, TAG_COMBO_ANIMATION + n, -1) > 0:
		n += 1
	return n


static func number(v: float) -> String:
	if absf(v - roundf(v)) < 0.005:
		return str(int(roundf(v)))
	return String.num(v, 2)


# --- for the hero's bar (hud.gd) -------------------------------------------------------------------

const TAG_ICON := 0x50700           # Icon Normal (TAG_POWER_ICON_NORMAL): a frame hash in a skills atlas
const TAG_COOLDOWN := 0x50058       # Cooldown Time
const TAG_COST := 0x50790           # Resource Cost
const TAG_GAIN := 0x5079B           # Resource Gained On First Hit
const TAG_PROC_COEFFICIENT := 0x508FF  # On Hit Proc Coefficient (default 1)
const TAG_SPIRIT_GAIN := 0xA7380    # Spirit Gained (d3sno cov_tags power_tuning): the Monk's generators
const RECALL := "UseStoneOfRecall"  # the town portal's power (its icon and animation)
## Each class's resource: name, maximum, colour, whether it fills by use (Fury, Wrath: from 0, they
## ebb when unused) or by itself (the others: full at first, refilling), and its globe's frames
## (Textures\2DUI_<name>ResourceGlobe.tex). Not read from the game data (its hero tables are not
## read yet): the values as the game shows them, our own colours (when the globe is missing) and rates.
const RESOURCES := {
	"barbarian": ["Fury", 100.0, Color(0.85, 0.3, 0.05), true, "Barbarian"],
	"crusader": ["Wrath", 100.0, Color(0.95, 0.8, 0.4), true, "Crusader"],
	"demonhunter": ["Hatred", 125.0, Color(0.8, 0.1, 0.15), false, "DemonHunter"],
	"monk": ["Spirit", 150.0, Color(0.95, 0.9, 0.5), true, "Monk"],
	"necromancer": ["Essence", 200.0, Color(0.3, 0.75, 0.7), false, "Necromancer"],
	"witchdoctor": ["Mana", 750.0, Color(0.2, 0.35, 0.9), false, "WitchDoctor"],
	"wizard": ["Arcane Power", 100.0, Color(0.6, 0.3, 0.9), false, "Wizard"],
}
const LIFE_GLOBE := "2DUI_HealthGlobe_Classic"
const CLASSIC_GLOBE := "2DUI_ResourceGlobe_Classic"  # for a class without its own globe


## A globe texture's name (Textures\<base>.tex) and its frames, or [] when absent.
static func globe(g: Object, base: String) -> Array:
	var name := "Textures" + char(92) + base + ".tex"
	if not g.call("has", name):
		return []
	return [name, g.call("texture_info", name).get("frames", [])]

static var infos := {}        # power path -> power_info, read once
## The icon atlases' texture infos (the skills' and the inventory's, ICON_ATLASES), read ahead on a
## thread by the viewer while the menus show; read here when not.
static var atlas_infos := {}
const ICON_ATLASES := ["2DUI_Skills*", "2DUIBottomBar.tex", "2DInventory*.tex"]


## An icon atlas's texture info, as read ahead when it was.
static func atlas_info(g: Object, name: String) -> Dictionary:
	return atlas_infos[name] if atlas_infos.has(name) else g.call("texture_info", name)


## The icon atlases named by `pattern` (one of ICON_ATLASES), from those read ahead when they were.
static func atlas_names(g: Object, pattern: String) -> Array:
	var path := "Textures" + char(92) + pattern
	if atlas_infos.is_empty():
		return Array(g.call("list", path))
	var names := atlas_infos.keys().filter(func(n: String) -> bool: return n.match(path))
	names.sort()
	return names
static var icon_frames := {}  # frame hash -> [texture name, Rect2 in 0..1], from the skills atlases


static func resource_of(hero: String) -> Array:
	return RESOURCES.get(class_word(hero),
			["Resource", 100.0, Color(0.5, 0.5, 0.5), false, ""])


static func info_of(g: Object, power: String) -> Dictionary:
	if not infos.has(power):
		infos[power] = g.call("power_info", power)
	return infos[power]


## Whether a power takes life by itself: one of its tag maps has a Base Damage Scalar (0x50870), a Damage
## Percent All (0x50C00) or an element's Damage Min, Delta or Percent (0x50900 up, four tags an element,
## the fourth its resistance) that is not 0. A burrowing, a dodge, a war cry, a web that only holds has
## none. (In the game a contact strikes when its SpellFunc 0 is a striking one, the scalar 1 when none is
## given: braki2 _opis_monster_power_functions A1. The powers' files agree: every unscripted monster power
## whose SpellFunc strikes has such a tag, and those without one have another effect there or none.)
## A scripted power's own script says (true here), and one that is not in the files is taken to.
const TAG_BASE_DAMAGE := 0x50870
const TAG_DAMAGE_ALL := 0x50c00
const TAG_ELEMENTS := [0x50900, 0x50b80]  # from, up to
static var damaging := {}  # power -> deals_damage


static func deals_damage(g: Object, power: String) -> bool:
	if damaging.has(power):
		return damaging[power]
	var info := info_of(g, power)
	var maps: Dictionary = info.get("maps", {})
	var deals := maps.is_empty() or bool(info.get("scripted", false))
	for m: String in maps:
		if deals:
			break
		for r: Dictionary in maps[m]:
			var tag := int(r["tag"])
			if (tag == TAG_BASE_DAMAGE or tag == TAG_DAMAGE_ALL \
					or tag >= int(TAG_ELEMENTS[0]) and tag < int(TAG_ELEMENTS[1]) and (tag >> 4) % 4 != 3) \
					and not (String(str(r["value"])).is_valid_float() and float(str(r["value"])) == 0.0):
				deals = true
				break
	damaging[power] = deals
	return deals


## What a payload makes of its owner's damage (braki2 _opis_payload_damage): its contact map's Base Damage
## Scalar (1 when unset) times the owner's own damage of every element, and on top each element's own
## Damage Min and Delta, whose mDamageMin#T and mDamageDelta#T are the monster levels table's at the
## monsters' level (`table`: kind -> [min, delta]), the scalar and the monster's own modifiers not on them. No
## fallback to another map. Ours: a contact that says it deals nothing (scalar 0, no element) in a power
## a later contact of which does takes the later one, as the engine strikes once for all of them.
## {"scalar", "parts": kind -> [min, delta]}.
const PAYLOAD_ELEMENTS := {"physical": 0x50900, "fire": 0x50940, "lightning": 0x50980, "cold": 0x509C0,
		"poison": 0x50A00, "arcane": 0x50A40, "holy": 0x50B00}
const CLASS_DAMAGE_MIN := 6  # mDamageMin#T: identifier class 6 + 2T, its delta the next (T as in PAYLOAD_ELEMENTS)


static func payload_damage(g: Object, power: String, table := {}, contact := 0) -> Dictionary:
	var info := info_of(g, power)
	var whole := {"scalar": 1.0, "parts": {}}
	if bool(info.get("scripted", false)):  # its script says what it deals
		return whole
	var values := damage_values(power, table)
	var maps: Dictionary = info.get("maps", {})
	for map: String in (["Contact0", "Contact1", "Contact2", "Contact3"] if contact == 0 else ["Contact%d" % contact]):
		var out := {"scalar": 1.0, "parts": {}}
		var said := false
		for r: Dictionary in maps.get(map, []):
			var tag := int(r["tag"])
			var text := str(r["value"])
			var got := func() -> float:  # (a formula: the first map's that has the tag; the files give them alike)
				return text.to_float() if text.is_valid_float() else formula_with(g, power, tag, values)
			if tag == TAG_BASE_DAMAGE:
				out["scalar"] = got.call()
				said = true
			for kind: String in PAYLOAD_ELEMENTS:
				var low: int = PAYLOAD_ELEMENTS[kind]
				if tag == low or tag == low + 0x10:
					var d: float = got.call()
					if d > 0.0:
						var part: Array = (out["parts"] as Dictionary).get_or_add(kind, [0.0, 0.0])
						part[0 if tag == low else 1] = d
		if contact > 0 or float(out["scalar"]) != 0.0 and (said or map == "Contact0") or not (out["parts"] as Dictionary).is_empty():
			return out
	return {"scalar": 0.0, "parts": {}}


## The values a monster power's formula reads: the monster levels table's damage (`table`, as above), its
## "level" and "life" (mLevel, mHealthMin), and mAreaDamageMin and Delta, the physical ones again.
const CLASS_MONSTER_LEVEL := 3
const CLASS_HEALTH_MIN := 101
const CLASS_AREA_DAMAGE_MIN := 111


static func damage_values(power: String, table: Dictionary) -> Dictionary:
	var values := context(power, 1)
	var t := 0
	for kind: String in PAYLOAD_ELEMENTS:
		var of: Array = table.get(kind, [0.0, 0.0])
		values[CLASS_DAMAGE_MIN + 2 * t] = float(of[0])
		values[CLASS_DAMAGE_MIN + 2 * t + 1] = float(of[1])
		t += 1
	values[CLASS_MONSTER_LEVEL] = float(table.get("level", 0.0))
	values[CLASS_HEALTH_MIN] = float(table.get("life", 0.0))
	values[CLASS_AREA_DAMAGE_MIN] = float((table.get("physical", [0.0, 0.0]) as Array)[0])
	values[CLASS_AREA_DAMAGE_MIN + 1] = float((table.get("physical", [0.0, 0.0]) as Array)[1])
	return values


static func formula_with(g: Object, power: String, tag: int, values: Dictionary) -> float:
	return float((g.call("power_evaluate", power, tag, values, "maximum", 0) as Dictionary).get("value", 0.0))


## Whether contact `n` of a power is a plain melee strike (its SpellFunc 0).
const TAG_SPELL_FUNC := 0x50020
const FUNC_STRIKE := 0x1000


static func strikes_at(g: Object, power: String, n: int) -> bool:
	return (info_of(g, power).get("maps", {}) as Dictionary).get("Contact%d" % n, []).any(func(r: Dictionary) -> bool:
		return int(r["tag"]) == TAG_SPELL_FUNC and str(r["value"]) == str(FUNC_STRIKE))


## What a power's contact hits (its contact map's Payload Type 0x50820, Payload Param 0 0x50830 and 1
## 0x50840, Payload Pie Use Actor Facing 0xB01B0): {type, p0, p1, pie_facing}; a combo stage's own
## contact map (ContactN) when it has one, else Contact0. {} when the map names no payload type (a
## scripted power builds its own shape). A type of -1 (none) counts as 1 (a ray).
const TAG_PAYLOAD_TYPE := 0x50820
const TAG_PAYLOAD_PARAM0 := 0x50830
const TAG_PAYLOAD_PARAM1 := 0x50840
const TAG_PIE_FACING := 0xB01B0
const PAYLOAD_SINGLE := 0
const PAYLOAD_RAY := 1
const PAYLOAD_AOE := 2
const PAYLOAD_AOE_ALL := 3
const PAYLOAD_LINE := 4
const PAYLOAD_MELEE := 5
const PAYLOAD_FRONT := 6
const PAYLOAD_BACK := 7
const PAYLOAD_PIE := 8
const PAYLOAD_CAPSULE := 9
const PAYLOAD_BOX := 10


static func payload(g: Object, power: String, stage := -1) -> Dictionary:
	var maps: Dictionary = info_of(g, power).get("maps", {})
	var map := "Contact%d" % stage if stage >= 0 and maps.has("Contact%d" % stage) else "Contact0"
	if not _has_tag(maps.get(map, []), TAG_PAYLOAD_TYPE):
		return {}
	var kind := int(contact_value(g, power, map, TAG_PAYLOAD_TYPE, -1.0))
	return {"type": PAYLOAD_RAY if kind < 0 else kind,
			"p0": contact_value(g, power, map, TAG_PAYLOAD_PARAM0, 0.0),
			"p1": contact_value(g, power, map, TAG_PAYLOAD_PARAM1, 0.0),
			"pie_facing": contact_value(g, power, map, TAG_PIE_FACING, 0.0) > 0.0}


static func _has_tag(records: Array, tag: int) -> bool:
	for r: Dictionary in records:
		if int(r["tag"]) == tag:
			return true
	return false


## A tag of one of a power's contact maps: its number, a formula worked out (as `value` does), else
## `fallback`.
static func contact_value(g: Object, power: String, map: String, tag: int, fallback: float) -> float:
	for r: Dictionary in info_of(g, power).get("maps", {}).get(map, []):
		if int(r["tag"]) == tag:
			return value(g, power, tag, 1, []) if int(r["type"]) == 4 else float(r["value"])
	return fallback


## A power's General tag stored as a number (not a formula), or `fallback`.
static func int_tag(g: Object, power: String, tag: int, fallback := -1) -> int:
	for r: Dictionary in info_of(g, power).get("maps", {}).get("General", []):
		if int(r["tag"]) == tag and int(r["type"]) != 4:
			return int(r["value"])
	return fallback


## A power's tag from any of its maps, worked out as `value` does; `fallback` (the tag's own default:
## Projectile Speed and Count 1, On Hit Proc Coefficient 1, ...) when no map has it.
static func value_or(g: Object, power: String, tag: int, fallback: float) -> float:
	for records: Variant in (info_of(g, power).get("maps", {}) as Dictionary).values():
		if _has_tag(records, tag):
			return value(g, power, tag, 1, [])
	return fallback


## A power's SNO tag (an actor: Projectile Actor) from any of its maps, the General one last; -1 when none.
static func sno_tag(g: Object, power: String, tag: int) -> int:
	var maps: Dictionary = info_of(g, power).get("maps", {})
	var names: Array = maps.keys()
	names.sort_custom(func(a: Variant, b: Variant) -> bool: return String(b) == "General" and String(a) != "General")
	for m: Variant in names:
		for r: Dictionary in maps[m]:
			if int(r["tag"]) == tag and int(r["type"]) != 4 and int(r["value"]) > 0:
				return int(r["value"])
	return -1


## A power's icon: the frame its Icon Normal hash names in the game's skills atlases
## (Textures\2DUI_Skills*), cut out of the atlas loaded by `load_texture` (name -> Texture2D).
const ICON_LOOKS: Array[int] = [0x50710, 0x50720, 0x50728]  # Icon Mouseover, Icon Pushed, Icon Inactive
static func icon(g: Object, power: String, load_texture: Callable, tag := TAG_ICON) -> Texture2D:
	if icon_frames.is_empty():
		for n: String in atlas_names(g, "2DUI_Skills*") + ["Textures" + char(92) + "2DUIBottomBar.tex"]:
			var info := atlas_info(g, n)
			var hashes: PackedInt64Array = info.get("frame_hashes", PackedInt64Array())
			var frames: Array = info.get("frames", [])
			for i in mini(hashes.size(), frames.size()):
				if not icon_frames.has(hashes[i]):
					icon_frames[hashes[i]] = [n, frames[i]]
	var hash := int_tag(g, power, tag, 0)
	if hash == 0 or not icon_frames.has(hash):
		return null
	var atlas: Texture2D = load_texture.call(icon_frames[hash][0])
	if atlas == null:
		return null
	var uv: Rect2 = icon_frames[hash][1]
	var t := AtlasTexture.new()
	t.atlas = atlas
	var s := Vector2(atlas.get_width(), atlas.get_height())
	t.region = Rect2(uv.position * s, uv.size * s)
	return t


## The power named `base` ("UseStoneOfRecall" -> Power\UseStoneOfRecall.pow), "" when absent.
static func power_named(g: Object, base: String) -> String:
	var name := "Power" + char(92) + base + ".pow"
	return name if g.call("has", name) else ""


## --- Buffs of a power and how a new one stacks (d3sno cov_tags power_tuning; script_constants
## BUFF_STACKTYPE_*). A buff instance: {"source" (the caster), "level" (its buff level), "until" (its
## end, INF when infinite)}; a buff of the same power and buff index met on the same actor is decided by
## the stack rule (stack_buff). Which rule, max stack and duration a power's own buffs use is set in its
## script, which is not run: only the tags below are read. ---
const BUFF_STACK_NEVER := 0                    # the new one replaces the old, a lower buff level refused
const BUFF_STACK_ALWAYS := 1                   # another instance below the max; at the max the first replaced
const BUFF_STACK_ONE_PER_SOURCE := 2           # as Always, counted per caster
const BUFF_STACK_LONGEST := 3                  # refused when it ends sooner, else it replaces
const BUFF_STACK_REFRESH := 4                  # every instance refreshed; another one below the max
const BUFF_STACK_EXTEND := 5                   # same caster: the duration set anew; another: as Longest
const BUFF_STACK_EXISTING := 6                 # refused when one is there
const BUFF_STACK_ONE_PER_SOURCE_REFRESH := 7   # as Refresh, the caster's own instances only
const TAG_DOT_STACKING := 0x508FB              # Dot Stacking Method (default 1, Always)
const TAG_DOT_MAX_STACK := 0x508FD             # Dot Max Stack Count (default 0x10000)
const DOT_MAX_STACK_DEFAULT := 0x10000         # DEFAULT_DOT_MAX_STACK_COUNT
const TAG_BUFF_MAX_STACK := 0x513E8            # Generic Buff Max Stack 0 (formula; default 1)
const TAG_BUFF_SECONDS_MIN := 0x513C0          # Buff Duration Min (formula, seconds; default 15)
const TAG_BUFF_SECONDS_DELTA := 0x513D0        # Buff Duration Delta (formula, seconds)
const BUFF_SECONDS_DEFAULT := 15.0
## Generic Buff Attribute N (an actor attribute, Switch id; none 0xFFFFFFFF) at 0xA0100 + 0x10 * N for N
## 0..3, its Formula (the amount; default 0) at +1, its And Parameter (formula: the attribute's
## parameter, none when absent) at +2.
const TAG_GENERIC_ATTRIBUTE := 0xA0100
const GENERIC_ATTRIBUTES := 4
const NO_ATTRIBUTE := 0xFFFFFFFF


## Puts `buff` in `list` (the instances of one power's buff index on one actor) by `rule`, at most
## `max_stack` instances (the per-caster count for the one-per-source rules). False when it is refused
## (nothing changed). Ours: when a buff level is equal the new one wins; "the first found" is the
## oldest (the list's order).
static func stack_buff(list: Array, buff: Dictionary, rule: int, max_stack: int) -> bool:
	var most := maxi(max_stack, 1)
	var source: Variant = buff.get("source", 0)
	var mine: Array = list.filter(func(b: Dictionary) -> bool: return b.get("source", 0) == source)
	match rule:
		BUFF_STACK_ALWAYS, BUFF_STACK_ONE_PER_SOURCE:
			var counted: Array = list if rule == BUFF_STACK_ALWAYS else mine
			if counted.size() < most:
				list.append(buff)
				return true
			var old: Dictionary = counted[0]
			if int(buff.get("level", 0)) < int(old.get("level", 0)):
				return false
			list[list.find(old)] = buff
			return true
		BUFF_STACK_REFRESH, BUFF_STACK_ONE_PER_SOURCE_REFRESH:
			var refreshed: Array = list if rule == BUFF_STACK_REFRESH else mine
			for b: Dictionary in refreshed:
				b["until"] = buff["until"]
			if refreshed.size() < most:
				list.append(buff)
			return true
		BUFF_STACK_EXISTING:
			if not list.is_empty():
				return false
			list.append(buff)
			return true
		BUFF_STACK_EXTEND:
			if not mine.is_empty():
				var first: Dictionary = mine[0]
				first["until"] = buff["until"]
				return true
			return _longest(list, buff)
		BUFF_STACK_LONGEST:
			return _longest(list, buff)
	# Never stack (and an unknown rule)
	if not list.is_empty() and int(buff.get("level", 0)) < int((list[0] as Dictionary).get("level", 0)):
		return false
	list.clear()
	list.append(buff)
	return true


static func _longest(list: Array, buff: Dictionary) -> bool:
	if not list.is_empty() and float(buff["until"]) < float((list[0] as Dictionary)["until"]):
		return false
	list.clear()
	list.append(buff)
	return true


## A power's Generic Buff: [{attribute, param, amount}] for each Generic Buff Attribute it sets (braki2
## 114: a missing And Parameter is 0, not none), its max stack (Generic Buff Max Stack 0), its seconds
## (a buff started from a power: Buff Duration Min + Buff Duration Delta in whole ticks, not below 0;
## Min's default 15 when the power has no Min; ours: 15 too when the sum is 0, a timed buff of no
## length giving nothing), whether one of its SpellFunc tags names the generic attribute buff spell
## effect ("spell": GENERIC_BUFF_SPELL, a buff without end) and its weapon checks ("weapon",
## "offhand": the item labels of Generic Buff Weapon Class Requirement and ... Offhand, -1 none).
## {} when the power sets no Generic Buff Attribute.
const GENERIC_BUFF_SPELL := 925952      # the generic attribute buff spell function (0xE2100)
const SPELL_FUNC_TAGS := [0x50010, 0x50011, 0x50020, 0x50030, 0x50040, 0x50041]  # SpellFunc Begin, Create, 0, 1, End, Interrupted
const TAG_WEAPON_REQUIREMENT := 0xA0090         # Generic Buff Weapon Class Requirement (an item label)
const TAG_WEAPON_REQUIREMENT_OFFHAND := 0xA0091 # ... Offhand


static func generic_buff(g: Object, power: String) -> Dictionary:
	var attributes: Array = []
	for n: int in GENERIC_ATTRIBUTES:
		var tag := TAG_GENERIC_ATTRIBUTE + 0x10 * n
		var id := _number_tag(g, power, tag)
		if id < 0 or id == NO_ATTRIBUTE:
			continue
		var param := 0
		for records: Variant in (info_of(g, power).get("maps", {}) as Dictionary).values():
			if _has_tag(records, tag + 2):
				param = int(value(g, power, tag + 2, 1, []))
				break
		attributes.append({"attribute": id, "param": param, "amount": value_or(g, power, tag + 1, 0.0)})
	if attributes.is_empty():
		return {}
	var seconds: float = floorf(maxf(value_or(g, power, TAG_BUFF_SECONDS_MIN, BUFF_SECONDS_DEFAULT)
			+ value_or(g, power, TAG_BUFF_SECONDS_DELTA, 0.0), 0.0) * 60.0) / 60.0
	var spell := false
	for t: int in SPELL_FUNC_TAGS:
		if _number_tag(g, power, t) == GENERIC_BUFF_SPELL:
			spell = true
	return {"attributes": attributes, "max_stack": maxi(int(value_or(g, power, TAG_BUFF_MAX_STACK, 1.0)), 1),
			"seconds": seconds if seconds > 0.0 else BUFF_SECONDS_DEFAULT, "spell": spell,
			"weapon": _label_tag(g, power, TAG_WEAPON_REQUIREMENT),
			"offhand": _label_tag(g, power, TAG_WEAPON_REQUIREMENT_OFFHAND)}


## An item label tag of a power (any map), -1 when absent or none (a negative stored value).
static func _label_tag(g: Object, power: String, tag: int) -> int:
	var v := _number_tag(g, power, tag)
	return v if v >= 0 and v < 0x80000000 else -1


## A tag stored as a number (not a formula) in any of a power's maps, -1 when none.
static func _number_tag(g: Object, power: String, tag: int) -> int:
	for records: Variant in (info_of(g, power).get("maps", {}) as Dictionary).values():
		for r: Dictionary in records:
			if int(r["tag"]) == tag and int(r["type"]) != 4:
				return int(r["value"]) & 0xFFFFFFFF
	return -1
