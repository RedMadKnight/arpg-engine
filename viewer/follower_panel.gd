## The hired follower's gear (ours: our own window, not the game's). Spoken to, the follower opens it
## at the left with the inventory beside it. Six places: a weapon, the off hand, two rings, an amulet
## and the follower's own special item (TemplarSpecial / ScoundrelSpecial / EnchantressSpecial, body
## slot 22). Items are held and put as in the backpack (inventory.gd): one let go over a place that
## takes it is worn there (what was there goes to the backpack), a click on a worn one takes it back
## to the backpack. What a follower may use is the game's rule (D3_opis braki 50): the item type (or
## its nearest parent type with any follower bit) has the follower's usable bit in its flags (bit 14
## Templar, 15 Scoundrel, 16 Enchantress); a weapon goes in the weapon place, a shield in the off hand
## (ours: which place takes which), and an item above the follower's level (the hero's) is refused. A
## button sends the follower away.
## With the game open it is the game's own window (Hireling.ui): the gear's places, the attributes, and the skills,
## two to choose from at each of four levels (main.gd follower_kit); its Details button sends the follower away (ours).
## Each follower's gear is kept with the hero (main.gd follower_gear, saved as the stash's entries).
extends PanelContainer

const TOO_FAR := 40.0
const PLACES := ["weapon", "off_hand", "ring_left", "ring_right", "amulet", "special"]
const PLACE_WORDS := {"weapon": "Main Hand", "off_hand": "Off-Hand", "ring_left": "Ring", "ring_right": "Ring",
		"amulet": "Amulet", "special": "Special"}
const SPECIAL := {"Templar": "TemplarSpecial", "Scoundrel": "ScoundrelSpecial", "Enchantress": "EnchantressSpecial"}
# the item type flags' usable bit of each follower
const FOLLOWER_BITS := {"Templar": 14, "Scoundrel": 15, "Enchantress": 16}

var main: Node = null
var who: Node3D = null
var kind := ""
var title: Label
var grid: GridContainer
var dismiss_button: Button
var close_button: Button
var cells := {}  # place -> its cell (Panel)
var dialog: Control = null  # Hireling.ui
var made: Array = []        # ours on its canvas for the state shown
const UiDialogLib := preload("res://viewer/ui_dialog.gd")
const SLOTS := {"weapon": "mainhand", "off_hand": "offhand", "ring_left": "left_finger", "ring_right": "right_finger",
		"amulet": "neck", "special": "special"}
const GOLD := Color(0.906, 0.906, 0.62)
const GREY := Color(0.588, 0.588, 0.588)


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	offset_right = 300
	offset_top = 40
	offset_bottom = -150
	var box := VBoxContainer.new()
	add_child(box)
	title = Label.new()
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color(0.94, 0.78, 0.48))
	box.add_child(title)
	grid = GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 8)
	box.add_child(grid)
	dismiss_button = Button.new()
	dismiss_button.pressed.connect(func() -> void:
		var piece := who
		close_follower()
		if main != null and is_instance_valid(piece):
			main.call("_hire_by", piece))
	box.add_child(dismiss_button)
	close_button = Button.new()
	close_button.pressed.connect(close_follower)
	box.add_child(close_button)


func _word(english: String) -> String:
	var words: RefCounted = main.get("words") if main != null else null
	return String(words.call("text", english)) if words != null else english


func open_follower(piece: Node3D, follower: String) -> void:
	who = piece
	kind = follower
	_use_dialog()
	title.text = _word(follower)
	dismiss_button.text = _word("Dismiss")
	close_button.text = _word("Close")
	visible = true
	refresh()


func close_follower() -> void:
	visible = false
	who = null


func _use_dialog() -> void:
	if dialog != null or UiDialogLib.game == null:
		return
	dialog = UiDialogLib.build("Hireling")
	if dialog == null:
		return
	add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	(title.get_parent() as Control).visible = false
	add_child(dialog)
	var base: Control = dialog.node("hireling_dialog_mainpage")
	if base != null:
		base.mouse_filter = Control.MOUSE_FILTER_STOP  # clicks on the window stay off the world
	for n: String in ["row", "skill", "hireling_dropregion", "followercomparetooltipanchor"]:
		dialog.show_node("hireling_dialog_mainpage." + n, false)
	for r in 4:  # its places without a picture: a third column the skill kits have no skills for
		for c in 3:
			dialog.show_node("hireling_skill_%d_%d" % [c, r], false)
	dialog.set_text("details", _word("Dismiss Follower"))
	dialog.on("details", func() -> void: dismiss_button.pressed.emit())
	dialog.on("hireling_button_exit", close_follower)


## Whether the viewport point is on the window.
func covers(at: Vector2) -> bool:
	if not is_visible_in_tree():
		return false
	var c: Control = dialog.node("hireling_dialog_mainpage") if dialog != null else self
	return c != null and c.get_global_transform_with_canvas().affine_inverse() * at == (c.get_global_transform_with_canvas().affine_inverse() * at).clamp(Vector2.ZERO, c.size)


func _put(c: Control, rect: Rect2) -> void:
	dialog.place(c, rect)
	made.append(c)


func _refresh_dialog() -> void:
	for c: Control in made:
		if is_instance_valid(c):
			c.queue_free()
	made.clear()
	var inv: Object = main.get("inventory_panel")
	var level := int(main.get("hero_level"))
	var worn := gear()
	dialog.set_text("hireling_name", _word(kind))
	dialog.set_text("hireling_level_value", UiDialogLib.text_of_key("H2OLayout:LevelUp").replace("{s1}", str(level)))
	for p: String in PLACES:
		var name := "hireling_slot_" + String(SLOTS[p])
		var used := p != "off_hand" or kind == "Templar"
		dialog.show_node(name, used)
		if p == "special":
			dialog.show_node(name + "_padlock", false)
		if not used:
			continue
		var at: Rect2 = dialog.canvas_rect(name)
		var cell: Panel = inv.call("_cell", Vector2.ZERO, at.size + Vector2(2, 2), true)
		_put(cell, at)
		cells[p] = cell
		cell.tooltip_text = _word(PLACE_WORDS[p])
		if worn.has(p):
			inv.call("_fill", cell, worn[p])
			cell.gui_input.connect(func(ev: InputEvent) -> void:
				var mb := ev as InputEventMouseButton
				if mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
					take_off(p)
					accept_event())
	var stats: Dictionary = main.call("follower_stats")
	for k: String in ["strength", "dexterity", "intelligence", "vitality"]:
		dialog.set_text(k + ".val", str(roundi(float(stats.get(k, 0.0)))))
	dialog.set_text("damage.val", str(roundi(float(stats.get("damage", 0.0)))))
	dialog.set_text("survivability.val", str(roundi(float(stats.get("life", 0.0)))))
	var rows := {}
	for s: Dictionary in main.call("follower_kit", kind):
		if not rows.has(int(s["unlock_level"])):
			rows[int(s["unlock_level"])] = []
		(rows[int(s["unlock_level"])] as Array).append(s)
	var levels: Array = rows.keys()
	levels.sort()
	var known: Array = main.call("follower_skills", kind)
	for r in 4:
		var open := r < levels.size() and int(levels[r]) <= level
		dialog.show_node("hireling_skill_padlock_%d" % r, r < levels.size() and not open)
		dialog.show_node("hireling_skill_level_%d" % r, r < levels.size() and not open)
		if r >= levels.size():
			continue
		dialog.set_text("hireling_skill_level_%d" % r, str(levels[r]))
		dialog.set_text("hireling_skill_text_%d" % r, "" if not open else UiDialogLib.text_of_key("H2OLayout:LevelUp").replace("{s1}", str(levels[r])))
		var picked := ""
		for c in mini((rows[levels[r]] as Array).size(), 2):
			var s: Dictionary = rows[levels[r]][c]
			var power := String(s["power"])
			var b := TextureButton.new()
			b.texture_normal = main.call("skill_icon", power)
			b.ignore_texture_size = true
			b.stretch_mode = TextureButton.STRETCH_SCALE
			b.disabled = not open
			b.modulate = Color.WHITE if known.has(power) else Color(0.45, 0.45, 0.45) if open else Color(0.2, 0.2, 0.2)
			b.tooltip_text = "%s\n%s" % [s["name"], _plain(String(main.call("skill_text", power)))]
			b.pressed.connect(func() -> void:
				main.call("choose_follower_skill", kind, power)
				refresh())
			_put(b, Rect2(dialog.canvas_rect("hireling_skill_%d_%d" % [c, r]).position, Vector2(36, 36)))
			if known.has(power):
				picked = String(s["name"])
		dialog.set_text("hireling_skill_name_%d" % r, picked)


static func _plain(text: String) -> String:
	var tags := RegEx.create_from_string("\\[/?[a-z]+[^\\]]*\\]")
	return tags.sub(text, "", true)


func _process(_delta: float) -> void:
	if not visible or main == null:
		return
	var walker: Node3D = main.get("walker")
	if who == null or not is_instance_valid(who) or walker == null \
			or Vector2(who.position.x - walker.position.x, who.position.y - walker.position.y).length() > TOO_FAR:
		close_follower()


func gear() -> Dictionary:
	var all: Dictionary = main.get("follower_gear")
	if not all.has(kind):
		all[kind] = {}
	return all[kind]


## Whether this follower may use an item: the nearest type in its chain with any follower bit decides;
## none (a ring, an amulet): any follower.
func usable(item: Dictionary) -> bool:
	var loot: Object = main.get("loot")
	if loot == null or not FOLLOWER_BITS.has(kind):
		return true
	var types: Dictionary = loot.get("item_types")
	var mask := 0
	for b: int in FOLLOWER_BITS.values():
		mask |= 1 << b
	for t: int in loot.call("type_chain", int(item.get("type", -1))):
		var flags := int((types[t] as Dictionary).get("flags", 0))
		if flags & mask:
			return (flags >> int(FOLLOWER_BITS[kind])) & 1 == 1
	return true


## Whether `item` can be worn by this follower in `place`.
func fits(item: Dictionary, place: String) -> bool:
	if item.is_empty() or main == null or not usable(item):
		return false
	var cls := int(main.call("_weapon_class", item))
	match place:
		"weapon":
			return cls > 0
		"off_hand":
			return bool(main.call("_item_type_named", item, "Shield"))
		"ring_left", "ring_right":
			return bool(main.call("_item_type_named", item, "Ring"))
		"amulet":
			return bool(main.call("_item_type_named", item, "Amulet"))
		"special":
			return bool(main.call("_item_type_named", item, String(SPECIAL.get(kind, "-"))))
	return false


## Puts a carried item on the follower; what was in that place goes back to the backpack.
func wear(item: Dictionary, place: String) -> bool:
	if not fits(item, place):
		return false
	if int(item.get("required_level", 0)) > int(main.get("hero_level")) and int(item.get("no_level", 0)) == 0:
		main.call("_status", _word("Follower does not meet the required level to equip that item."))
		return false
	var g := gear()
	if not (main.get("carried") as Array).any(func(e: Dictionary) -> bool: return e["item"] == item):
		return false
	main.call("_take_from_bag", item, false)
	if g.has(place):
		main.call("add_carried", g[place])
	g[place] = item
	refresh()
	if main.get("scripting") != null:
		main.scripting.callouts.follower_given()
	return true


func take_off(place: String) -> void:
	var g := gear()
	if g.has(place) and bool(main.call("add_carried", g[place])):
		g.erase(place)
	refresh()


## The place under the viewport point, or "".
func place_at(at: Vector2) -> String:
	for p: String in cells:
		var c: Control = cells[p]
		if c.is_visible_in_tree() and Rect2(c.get_global_transform_with_canvas().origin, c.size).has_point(at):
			return p
	return ""


## The first place an item fits (a free one first), or "".
func place_for(item: Dictionary) -> String:
	var g := gear()
	var any := ""
	for p: String in PLACES:
		if fits(item, p):
			if not g.has(p):
				return p
			if any.is_empty():
				any = p
	return any


func refresh() -> void:
	if not visible:
		return
	if dialog != null:
		cells.clear()
		_refresh_dialog()
		return
	for c in grid.get_children():
		c.queue_free()
	cells.clear()
	var inv: Object = main.get("inventory_panel")
	var g := gear()
	for p: String in PLACES:
		if p == "off_hand" and kind != "Templar":
			continue
		var box := VBoxContainer.new()
		var name_label := Label.new()
		name_label.text = _word(PLACE_WORDS[p])
		name_label.add_theme_font_size_override("font_size", 13)
		box.add_child(name_label)
		var holder := Control.new()
		holder.custom_minimum_size = Vector2(80, 80)
		box.add_child(holder)
		var cell: Panel = inv.call("_cell", Vector2.ZERO, Vector2(80, 80))
		holder.add_child(cell)
		cells[p] = cell
		if g.has(p):
			inv.call("_fill", cell, g[p])
			var place := p
			cell.gui_input.connect(func(ev: InputEvent) -> void:
				var mb := ev as InputEventMouseButton
				if mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
					take_off(place)
					accept_event())
		grid.add_child(box)
