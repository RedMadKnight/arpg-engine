## A hero class's skills (milestone 5, begun): its skill kit (SkillKit\<class>.skl) and each skill's
## name and description from the game's power texts (StringList\Powers.stl, labels <power>_name and
## <power>_desc), the description's values filled in by the power's formulas (D3Game.power_evaluate,
## d3sno's evaluator).
##
## A description names values as {Script Formula N} (General tag 0x41100 + (N / 10) * 0x100 +
## (N % 10) * 0x10, d3sno formula_tag) or {<tag name>} (d3sno cov_tags.tsv, power_general: a few
## common ones are built in, all of them when d3sno is set), computes with them in [...] and picks a
## word's plural with |4second:seconds;. How the game rounds and formats the numbers is not described;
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


## The skill kit of a hero actor ("Barbarian_Male" -> SkillKit\Barbarian.skl, "Crusader_Female" ->
## SkillKit\X1_Crusader.skl): the kit whose name ends in the actor's first word. "" when none.
static func kit_for(g: Object, hero: String) -> String:
	var word := hero.get_file().get_basename().get_slice("_", 0).to_lower()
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


static func label_hash(label: String) -> int:
	return ClassDB.class_call_static("D3Game", "hash33", label)


static func formula_tag(slot: int) -> int:
	return 0x41100 + (slot / 10) * 0x100 + (slot % 10) * 0x10


## A tag's value with our context (skill and item level `level`); warnings appended to `warnings`.
static func value(g: Object, power: String, tag: int, level: int, warnings: Array) -> float:
	var r: Dictionary = g.call("power_evaluate", power, tag, {CLASS_SKILL_LEVEL: level, CLASS_ITEM_LEVEL: level},
			"maximum", 0)
	warnings.append_array(r.get("warnings", PackedStringArray()))
	return float(r.get("value", 0.0))


## The resource a blow of the skill gains: Resource Gained On First Hit (Fury), else Spirit Gained
## (the Monk's generators: Fists of Thunder 14).
static func gain(g: Object, power: String, level := 1) -> float:
	var v := value(g, power, TAG_GAIN, level, [])
	return v if v > 0.0 else value(g, power, TAG_SPIRIT_GAIN, level, [])


## A skill's description as BBCode, its values filled in.
static func describe(g: Object, power: String, texts: Dictionary, level := 1) -> String:
	var base := power.get_file().get_basename()
	var text := String(texts.get(label_hash(base + "_desc"), ""))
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
		var result = e.execute() if e.parse(expr) == OK else null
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
	# |4second:seconds; -> the plural (our choice: the number before it is not tracked)
	done = RegEx.create_from_string("[|][0-9]*([^:;|]*):([^;]*);").sub(done, "$2", true)
	return done.strip_edges()


## The share of a weapon's blow the skill deals, read from its English description (`texts` the enUS
## Powers list): the first "N% weapon damage" (or "N% of your weapon damage") as N / 100; damage
## "over M seconds" counts one second's share (N / 100 / M). 0 when the description names none (a
## buff, a shout, an armour), -1 when the number could not be worked out ("?" or 0%). Our reading of
## the descriptions, not the game's damage code.
static func weapon_share(g: Object, power: String, texts: Dictionary) -> float:
	var plain := RegEx.create_from_string("\\[/?[a-z]+[^\\]]*\\]").sub(describe(g, power, texts), "", true)
	var m := RegEx.create_from_string("([0-9?][0-9.,]*)%\\s+(?:of your\\s+)?weapon damage").search(plain)
	if m == null:
		return 0.0
	var share := m.get_string(1).replace(",", "").to_float() / 100.0
	if share <= 0.0:
		return -1.0
	var over := RegEx.create_from_string("^[^.]{0,40}?over ([0-9.]+) seconds").search(plain.substr(m.get_end()))
	if over != null and over.get_string(1).to_float() > 0.0:
		share /= over.get_string(1).to_float()
	return share


static func number(v: float) -> String:
	if absf(v - roundf(v)) < 0.005:
		return str(int(roundf(v)))
	return String.num(v, 2)


# --- for the hero's bar (hud.gd) -------------------------------------------------------------------

const TAG_ICON := 0x50700           # Icon Normal (TAG_POWER_ICON_NORMAL): a frame hash in a skills atlas
const TAG_COOLDOWN := 0x50058       # Cooldown Time
const TAG_COST := 0x50790           # Resource Cost
const TAG_GAIN := 0x5079B           # Resource Gained On First Hit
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
static var icon_frames := {}  # frame hash -> [texture name, Rect2 in 0..1], from the skills atlases


static func resource_of(hero: String) -> Array:
	return RESOURCES.get(hero.get_file().get_basename().get_slice("_", 0).to_lower(),
			["Resource", 100.0, Color(0.5, 0.5, 0.5), false, ""])


static func info_of(g: Object, power: String) -> Dictionary:
	if not infos.has(power):
		infos[power] = g.call("power_info", power)
	return infos[power]


## A power's General tag stored as a number (not a formula), or `fallback`.
static func int_tag(g: Object, power: String, tag: int, fallback := -1) -> int:
	for r: Dictionary in info_of(g, power).get("maps", {}).get("General", []):
		if int(r["tag"]) == tag and int(r["type"]) != 4:
			return int(r["value"])
	return fallback


## A power's icon: the frame its Icon Normal hash names in the game's skills atlases
## (Textures\2DUI_Skills*), cut out of the atlas loaded by `load_texture` (name -> Texture2D).
static func icon(g: Object, power: String, load_texture: Callable) -> Texture2D:
	if icon_frames.is_empty():
		for n: String in Array(g.call("list", "Textures" + char(92) + "2DUI_Skills*")) + ["Textures" + char(92) + "2DUIBottomBar.tex"]:
			var info: Dictionary = g.call("texture_info", n)
			var hashes: PackedInt64Array = info.get("frame_hashes", PackedInt64Array())
			var frames: Array = info.get("frames", [])
			for i in mini(hashes.size(), frames.size()):
				if not icon_frames.has(hashes[i]):
					icon_frames[hashes[i]] = [n, frames[i]]
	var hash := int_tag(g, power, TAG_ICON, 0)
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
