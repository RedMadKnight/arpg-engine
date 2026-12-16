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
	title.text = _word(follower)
	dismiss_button.text = _word("Dismiss")
	close_button.text = _word("Close")
	visible = true
	refresh()


func close_follower() -> void:
	visible = false
	who = null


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
