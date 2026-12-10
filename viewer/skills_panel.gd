## The hero's skills (K) as a tree: the kit's categories (the skill kit's category of each active
## skill, named with the game's words for that class: Primary, Secondary, Defensive and the class's
## own three, e.g. Might, Tactics, Rage), under each its skills (icon, name, the level that unlocks
## it; locked ones dimmed) and under each skill its five runes with the levels that unlock them (the
## kit's rune unlock levels; the runes' names are not read yet). A chosen skill shows its
## description, and the buttons below put it on a slot of the bar (the right mouse button or 1-4).
extends PanelContainer

## Each class's three own categories, in the order of the kit's category numbers above 2 (the
## game's skills screen words, SkillsUI; which number is which word is our reading of the kits).
const CLASS_CATEGORIES := {
	"barbarian": ["Might", "Tactics", "Rage"],
	"demonhunter": ["Hunting", "Devices", "Archery"],
	"monk": ["Techniques", "Focus", "Mantras"],
	"witchdoctor": ["Terror", "Decay", "Voodoo"],
	"wizard": ["Force", "Conjuration", "Mastery"],
	"crusader": ["Utility", "Laws", "Conviction"],
}
const BASE_CATEGORIES := ["Primary", "Secondary", "Defensive"]
const SLOT_NAMES := ["RMB", "1", "2", "3", "4"]

var main: Node = null
var tree: Tree
var text: RichTextLabel
var title: Label
var assign_row: HBoxContainer
var chosen := ""   # the chosen skill's power


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	offset_left = 10
	offset_right = 760
	offset_top = 40
	offset_bottom = -150
	var box := VBoxContainer.new()
	add_child(box)
	title = Label.new()
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color(0.94, 0.78, 0.48))
	box.add_child(title)
	var split := HBoxContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(split)
	tree = Tree.new()
	tree.hide_root = true
	tree.custom_minimum_size.x = 400
	tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tree.item_selected.connect(_on_selected)
	split.add_child(tree)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(right)
	text = RichTextLabel.new()
	text.bbcode_enabled = true
	text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(text)
	assign_row = HBoxContainer.new()
	right.add_child(assign_row)
	for i in SLOT_NAMES.size():
		var b := Button.new()
		b.text = SLOT_NAMES[i]
		b.custom_minimum_size = Vector2(96, 46)
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(func() -> void:
			if not chosen.is_empty():
				main.call("assign_skill", i, chosen)
				refresh())
		assign_row.add_child(b)


func toggle() -> void:
	visible = not visible
	if visible:
		refresh()


func _word(english: String) -> String:
	var words: RefCounted = main.get("words") if main != null else null
	return String(words.call("text", english)) if words != null else english


## Category names of the hero's kit: number -> word.
func _category_names(powers: Array) -> Dictionary:
	var hero := String(main.get("player_choice")).get_file().get_basename().get_slice("_", 0).to_lower()
	var own: Array = CLASS_CATEGORIES.get(hero, [])
	var extra := []
	for s: Dictionary in powers:
		var c := int(s.get("category", 0))
		if c > 2 and not extra.has(c):
			extra.append(c)
	extra.sort()
	var out := {}
	for i in BASE_CATEGORIES.size():
		out[i] = _word(BASE_CATEGORIES[i])
	for i in extra.size():
		out[extra[i]] = _word(own[i]) if i < own.size() else "%s %d" % [_word("Skills"), i + 1]
	return out


func refresh() -> void:
	if main == null or not visible:
		return
	title.text = _word("Skills")
	tree.clear()
	var root := tree.create_item()
	var powers: Array = main.get("hero_powers")
	var level := int(main.get("hero_level"))
	var names := _category_names(powers)
	var heads := {}
	var order := names.keys()
	order.sort()
	for c in order:
		var head := tree.create_item(root)
		head.set_text(0, names[c])
		head.set_custom_color(0, Color(0.94, 0.78, 0.48))
		head.set_selectable(0, false)
		heads[c] = head
	var slots: Array = main.get("skill_slots")
	for s: Dictionary in powers:
		var c := int(s.get("category", 0))
		var head: TreeItem = heads.get(c, heads.get(0))
		var item := tree.create_item(head)
		var on_bar := slots.find(s["power"])
		item.set_text(0, "%s  (%s %d)%s" % [s["name"], _word("Level"), int(s["unlock_level"]),
				"  [%s]" % SLOT_NAMES[on_bar] if on_bar >= 0 else ""])
		item.set_icon(0, main.call("skill_icon", s["power"]))
		item.set_icon_max_width(0, 32)
		item.set_metadata(0, s["power"])
		if int(s["unlock_level"]) > level:
			item.set_custom_color(0, Color(0.45, 0.42, 0.38))
		item.collapsed = true
		var runes: Array = s.get("runes", [])
		for r in runes.size():
			var rune := tree.create_item(item)
			rune.set_text(0, "%s %s  (%s %d)" % [_word("Skill Rune"), "ABCDE"[r] if r < 5 else str(r), _word("Level"), int(runes[r])])
			rune.set_selectable(0, false)
			rune.set_custom_color(0, Color(0.45, 0.42, 0.38) if int(runes[r]) > level else Color(0.75, 0.7, 0.6))


func _on_selected() -> void:
	var item := tree.get_selected()
	if item == null or item.get_metadata(0) == null:
		return
	chosen = String(item.get_metadata(0))
	text.text = String(main.call("skill_text", chosen))
