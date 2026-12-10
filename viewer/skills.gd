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
		if row.size() > 2 and row[0] == "power_general" and row[1].begins_with("0x") and not row[2].is_empty():
			tag_names[row[2]] = row[1].hex_to_int()


## The kit's active skills in kit order: [{"power", "name", "unlock_level", "runes"}].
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
				"runes": a["rune_unlock_levels"]})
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


static func number(v: float) -> String:
	if absf(v - roundf(v)) < 0.005:
		return str(int(roundf(v)))
	return String.num(v, 2)
