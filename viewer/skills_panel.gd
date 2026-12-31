## The hero's skills (K) as a tree: the kit's categories (the skill kit's category of each active
## skill, named with the game's words for that class: Primary, Secondary, Defensive and the class's
## own three, e.g. Might, Tactics, Rage), under each its skills (icon, name, the level that unlocks
## it; locked ones dimmed) and under each skill its five runes with the levels that unlock them (the
## kit's rune unlock levels; the runes' names are not read yet). A chosen skill shows its
## description, and the buttons below put it on a slot of the bar (the right mouse button or 1-4).
## A rune clicked, once the hero's level has unlocked it, becomes the skill's rune (main.set_skill_rune:
## the power's formulas see it, its damage type follows it); clicked again, the skill has none. The
## chosen rune is marked and named on the skill's plate.
## The kit's passive skills (braki2 182) are a category of their own; a chosen one goes in one of the
## four passive slots (the P1-P4 buttons; on the game's window the four passive buttons below its
## plates, ours: the file's SelectedPassive plates are not built), as main.assign_passive allows it.
extends PanelContainer

## The kit's category numbers (its newer category field) and their words on the game's skills screen
## (SkillsUI): six of each class's own, in the screen's order.
const CATEGORIES := {
	0: "Primary", 1: "Secondary", 2: "Defensive", 15: "Might", 16: "Tactics", 17: "Rage",  # Barbarian
	3: "Primary", 4: "Secondary", 5: "Defensive", 18: "Force", 19: "Conjuration", 20: "Mastery",  # Wizard
	6: "Primary", 7: "Secondary", 8: "Defensive", 21: "Terror", 22: "Decay", 23: "Voodoo",  # Witch Doctor
	9: "Primary", 10: "Secondary", 11: "Defensive", 24: "Hunting", 25: "Devices", 26: "Archery",  # Demon Hunter
	12: "Primary", 13: "Secondary", 14: "Defensive", 27: "Techniques", 28: "Focus", 29: "Mantras",  # Monk
	30: "Primary", 31: "Secondary", 32: "Defensive", 33: "Utility", 34: "Laws", 35: "Conviction",  # Crusader
	36: "Primary", 37: "Secondary", 38: "Corpses", 39: "Reanimation", 40: "Curses", 41: "Blood & Bone",  # Necromancer
}
const SLOT_NAMES := ["RMB", "1", "2", "3", "4"]
const PASSIVE_NAMES := ["P1", "P2", "P3", "P4"]
const PASSIVE_PICK := 5  # picking at or above it: passive slot picking - PASSIVE_PICK is being chosen

var main: Node = null
var tree: Tree
var text: RichTextLabel
var title: Label
var assign_row: HBoxContainer
var chosen := ""   # the chosen skill's power
var chosen_passive := false  # the chosen skill is a passive (it goes to a passive slot, not the bar)
var passive_buttons: Array = []  # on the game's window: the four passive slots' buttons
var dialog: Control = null  # the game's skills window (SkillPane.ui), once the game is open
var picking := -1           # on it: the slot whose skill is being chosen (-1: the plates shown)
var chooser: Control        # on it: our list and text, over the plates while a slot is chosen
var plate_icons: Array = []  # on it: our icon over each plate's
const UiDialogLib := preload("res://viewer/ui_dialog.gd")
# the plates of the bar's slots: the right mouse button, then keys 1 to 4 (the left button is the
# hero's move and attack, not a skill of ours)
const PLATES := ["skillrightmouse", "skillaction1", "skillaction2", "skillaction3", "skillaction4"]
const TITLE_AT := 21.0  # the title plaque's top below the window's, canvas units (measured: ours)
const DIALOG_SKIP := ["ActiveSkillSelect", "SkillTemplate", "PassiveTemplate", "CategoryPassiveSkillContainer",
		"SelectedPassive1", "SelectedPassive2", "SelectedPassive3", "SelectedPassive4", "SkillLeftMouse"]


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
			if not chosen.is_empty() and not chosen_passive:
				main.call("assign_skill", i, chosen)
				refresh())
		assign_row.add_child(b)
	var passive_row := HBoxContainer.new()
	right.add_child(passive_row)
	for i in PASSIVE_NAMES.size():
		var b := Button.new()
		b.text = PASSIVE_NAMES[i]
		b.custom_minimum_size = Vector2(96, 46)
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(func() -> void:
			if not chosen.is_empty() and chosen_passive:
				main.call("assign_passive", i, chosen)
				refresh())
		passive_row.add_child(b)


func toggle() -> void:
	visible = not visible
	picking = -1
	if visible:
		refresh()


func _close() -> void:
	visible = false
	picking = -1


## The control of plate `plate`'s child `part` on the game's window (its full path ends so).
func _part(plate: String, part: String) -> Control:
	var tail := "." + plate + "." + part
	for k: String in dialog.nodes.keys():
		if k.ends_with(tail):
			return dialog.nodes[k]
	return null


func _part_rect(plate: String, part: String) -> Rect2:
	var c := _part(plate, part)
	return c.get_meta("canvas") if c != null and c.has_meta("canvas") else Rect2()


## The game's skills window in place of ours: a plate for each slot of the bar (the skill's icon,
## name, category and key); a click on a plate shows our list of the kit's skills over the plates,
## where a chosen skill goes on that slot.
func _use_dialog() -> bool:
	if dialog != null:
		return true
	if UiDialogLib.game == null:
		return false
	dialog = UiDialogLib.build("SkillPane", "", DIALOG_SKIP)
	if dialog == null:
		return false
	set_meta("game_dialog", true)
	for c in get_children():
		if c is CanvasItem:
			(c as CanvasItem).visible = false
	add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	offset_left = 0
	offset_right = 0
	offset_top = 0
	offset_bottom = 0
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dialog)
	for n: String in ["skillpane_main", "layoutroot", "skillslist"] + PLATES:  # off in the file: the game's script shows them
		dialog.show_node(n, true)
	for p: String in PLATES:
		for part: String in ["categorytextwindow", "skillbutton", "skillname", "skillhotkey"]:
			var c := _part(p, part)
			if c != null:
				c.visible = true
	for k: String in dialog.nodes.keys():  # its Close button and the frame's X (a template's)
		var b := dialog.nodes[k] as BaseButton
		if b != null and (k.ends_with("skillslist.unnamed62") or k.get_slice(".", k.get_slice_count(".") - 1).contains("close")):
			if not b.pressed.is_connected(_close):
				b.pressed.connect(_close)
	var back: Control = dialog.node("skillslist")
	if back != null:
		back.mouse_filter = Control.MOUSE_FILTER_STOP
	for i in PLATES.size():
		var b := _part(PLATES[i], "skillbutton") as BaseButton
		var slot := i
		if b != null:
			b.pressed.connect(func() -> void:
				picking = slot
				refresh())
		var icon := TextureRect.new()
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_SCALE
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		dialog.place(icon, _part_rect(PLATES[i], "skillicon"))
		plate_icons.append(icon)
	chooser = PanelContainer.new()  # our list over the plates while a slot's skill is chosen
	var shade := StyleBoxFlat.new()
	shade.bg_color = Color(0.04, 0.03, 0.02, 0.92)
	chooser.add_theme_stylebox_override("panel", shade)
	var r: Rect2 = dialog.call("canvas_rect", "skillslist")
	# the title on the frame's plaque: the file has none (the game's code writes it); ours in the
	# inventory title's look (Inventory.ui inventory_title: ExocetLight 12, its colour, capitals)
	var head: Label = dialog.call("_label", {UiDialogLib.A_FONT: "ExocetLight", UiDialogLib.A_FONT_SIZE: 12,
			UiDialogLib.A_FOREGROUND: -23808, UiDialogLib.A_CAPS: 1, UiDialogLib.A_JUSTIFY: 2})
	head.text = _word("Skills")
	dialog.place(head, Rect2(r.position + Vector2(0, TITLE_AT), Vector2(r.size.x, 17)))
	dialog.place(chooser, Rect2(r.position + Vector2(66, 80), Vector2(r.size.x - 132, 330)))
	var split := HBoxContainer.new()
	chooser.add_child(split)
	tree.get_parent().remove_child(tree)
	tree.custom_minimum_size.x = 300
	split.add_child(tree)
	text.get_parent().remove_child(text)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(text)
	tree.item_activated.connect(func() -> void:
		if chosen.is_empty():
			return
		if picking >= PASSIVE_PICK and chosen_passive:
			main.call("assign_passive", picking - PASSIVE_PICK, chosen)
		elif picking >= 0 and picking < PASSIVE_PICK and not chosen_passive:
			main.call("assign_skill", picking, chosen)
		else:
			return
		picking = -1
		refresh())
	# the passive slots: a row of buttons below the list's place (ours: where on the window)
	var width := (r.size.x - 132.0) / PASSIVE_NAMES.size()
	for i in PASSIVE_NAMES.size():
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.clip_text = true
		var slot := PASSIVE_PICK + i
		b.pressed.connect(func() -> void:
			picking = slot
			refresh())
		dialog.place(b, Rect2(r.position + Vector2(66.0 + i * width, 416.0), Vector2(width - 4.0, 24.0)))
		passive_buttons.append(b)
	return true


## The plates: each slot's skill (icon, name, its category's word, the slot's key).
func _refresh_dialog(names: Dictionary) -> void:
	var slots: Array = main.call("own_skills")  # the hero's own bar, a form's skills aside
	var powers: Array = main.get("hero_powers")
	for i in PLATES.size():
		var power: String = slots[i] if i < slots.size() else ""
		var info := {}
		for s: Dictionary in powers:
			if String(s["power"]) == power:
				info = s
		var icon: TextureRect = plate_icons[i]
		icon.texture = main.call("skill_icon", power) if not power.is_empty() else null
		for part: String in ["skillname", "categoryname", "skillhotkey", "skillrunename", "skilllevel"]:
			var c := _part(PLATES[i], part)
			if c is Label:
				(c as Label).text = ""
		var label := _part(PLATES[i], "skillname") as Label
		if label != null:
			label.text = String(info.get("name", ""))
		var head := _part(PLATES[i], "categoryname") as Label
		if head != null and not info.is_empty():
			head.text = String(names.get(int(info.get("category", 0)), ""))
		var key := _part(PLATES[i], "skillhotkey") as Label
		if key != null:
			key.text = SLOT_NAMES[i]
		var rune_label := _part(PLATES[i], "skillrunename") as Label
		var rune := int((main.get("skill_runes") as Dictionary).get(power, -1))
		if rune_label != null and rune >= 0:
			rune_label.text = _rune_word(power, rune)
			rune_label.visible = true
	var chosen_slots: Array = main.get("passive_slots")
	for i in passive_buttons.size():
		var b: Button = passive_buttons[i]
		var power: String = chosen_slots[i] if i < chosen_slots.size() else ""
		var open := bool(main.call("passive_slot_open", i))
		b.disabled = not open
		if open:
			b.text = "%s: %s" % [PASSIVE_NAMES[i], _passive_name(power)]
		else:
			b.text = "%s: %s %d" % [PASSIVE_NAMES[i], _word("Level"), int(main.call("passive_slot_level", i))]
	chooser.visible = picking >= 0


func _word(english: String) -> String:
	var words: RefCounted = main.get("words") if main != null else null
	return String(words.call("text", english)) if words != null else english


## Category names of the hero's kit: number -> word, in the skills screen's order.
func _category_names(powers: Array) -> Dictionary:
	var there := {}
	for s: Dictionary in powers:
		there[int(s.get("category", 0))] = true
	var numbers := there.keys()
	numbers.sort()
	var out := {}
	for c: int in numbers:
		out[c] = _word(CATEGORIES[c]) if CATEGORIES.has(c) else _word("Skills")
	return out


func refresh() -> void:
	if main == null or not visible:
		return
	title.text = _word("Skills")
	var game := _use_dialog()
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
	var slots: Array = main.call("own_skills")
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
		var picked := int((main.get("skill_runes") as Dictionary).get(s["power"], -1))
		for r in mini(runes.size(), 5):
			var rune := tree.create_item(item)
			rune.set_text(0, "%s%s  (%s %d)" % ["• " if r == picked else "", _rune_word(s["power"], r), _word("Level"), int(runes[r])])
			rune.set_metadata(0, {"power": s["power"], "rune": r})
			rune.set_selectable(0, int(runes[r]) <= level)
			rune.set_custom_color(0, Color(0.45, 0.42, 0.38) if int(runes[r]) > level
					else (Color(0.95, 0.85, 0.5) if r == picked else Color(0.75, 0.7, 0.6)))
			if r == picked:
				item.collapsed = false
	var passive_head := tree.create_item(root)
	passive_head.set_text(0, _word("Passive Skills"))
	passive_head.set_custom_color(0, Color(0.94, 0.78, 0.48))
	passive_head.set_selectable(0, false)
	var chosen_slots: Array = main.get("passive_slots")
	for t: Dictionary in main.call("passive_kit"):
		var item := tree.create_item(passive_head)
		var at := chosen_slots.find(t["power"])
		item.set_text(0, "%s  (%s %d)%s" % [t["name"], _word("Level"), int(t["unlock_level"]),
				"  [%s]" % PASSIVE_NAMES[at] if at >= 0 else ""])
		item.set_icon(0, main.call("skill_icon", t["power"]))
		item.set_icon_max_width(0, 32)
		item.set_metadata(0, {"passive": String(t["power"])})
		if int(t["unlock_level"]) > level:
			item.set_custom_color(0, Color(0.45, 0.42, 0.38))
	if game:
		_refresh_dialog(names)


## A passive's name as the list shows it ("-" an empty slot).
func _passive_name(power: String) -> String:
	if power.is_empty():
		return "-"
	for t: Dictionary in main.call("passive_kit"):
		if String(t["power"]) == power:
			return String(t["name"])
	return power.get_file().get_basename()


func _on_selected() -> void:
	var item := tree.get_selected()
	if item == null or item.get_metadata(0) == null:
		return
	var meta: Variant = item.get_metadata(0)
	if meta is Dictionary and (meta as Dictionary).has("passive"):  # a passive skill
		chosen = String(meta["passive"])
		chosen_passive = true
		text.text = String(main.call("skill_text", chosen))
		return
	chosen_passive = false
	if meta is Dictionary:  # a rune: chosen for its skill, or put away when it was the chosen one
		var power := String(meta["power"])
		var r := int(meta["rune"])
		main.call("set_skill_rune", power, -1 if int((main.get("skill_runes") as Dictionary).get(power, -1)) == r else r)
		chosen = power
		text.text = String(main.call("skill_text", chosen))
		refresh.call_deferred()
		return
	chosen = String(meta)
	text.text = String(main.call("skill_text", chosen))


## A rune's name: the game's own (AttributeDescriptions.stl), else its word for a skill rune and the letter.
func _rune_word(power: String, r: int) -> String:
	var named := String(main.call("skill_rune_name", power, r)) if main != null else ""
	return named if not named.is_empty() else "%s %s" % [_word("Skill Rune"), "ABCDE"[r]]
