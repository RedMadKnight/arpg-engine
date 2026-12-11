## The hero's inventory (I): the equipped items on a paper doll, the backpack of 10 x 6 cells, the
## gold and the hero's details (attributes, damage, armour, life). A left click on a carried item
## equips it (the item that was there goes to its place), a left click on an equipped item takes it
## off, a right click on a carried item drops it on the ground. The words are the game's own
## (game_text.gd), the icons the item actors' inventory images (d3sno layouts inv_image: a frame
## hash of the game's Textures\2DInventory* atlases, per hero class), an item two cells tall when its
## image is (as the game draws weapons and most armour).
##
## The body slots are the item types' (gBodySlots, as the game's item types use them): 1 head,
## 2 chest, 3 right hand, 4 left hand, 5 hands, 6 waist, 7 feet, 8 shoulders, 9 legs, 10 bracers,
## 11 left finger, 12 right finger, 13 neck. main.gd keeps the items (`carried`, `equipped`) and
## applies them; this panel shows them and asks main.gd to move them.
extends PanelContainer

signal changed  # an item was equipped, taken off or dropped

const COLUMNS := 10
const ROWS := 6
const CELL := 40.0
## The paper doll: slot -> [game word, position in cells (x, y), size in cells].
const DOLL := {
	1: ["Head", Vector2(2, 0), Vector2(1, 1)],
	8: ["Shoulders", Vector2(0.8, 0.6), Vector2(1, 1)],
	13: ["Neck", Vector2(3.2, 0.6), Vector2(1, 1)],
	2: ["Torso", Vector2(2, 1.1), Vector2(1, 1.5)],
	5: ["Hands", Vector2(0.4, 1.8), Vector2(1, 1)],
	10: ["Bracers", Vector2(3.6, 1.8), Vector2(1, 1)],
	6: ["Waist", Vector2(2, 2.7), Vector2(1, 0.6)],
	9: ["Legs", Vector2(2, 3.4), Vector2(1, 1.2)],
	7: ["Feet", Vector2(2, 4.7), Vector2(1, 1)],
	11: ["Left Finger", Vector2(0.9, 3.4), Vector2(0.8, 0.8)],
	12: ["Right Finger", Vector2(3.3, 3.4), Vector2(0.8, 0.8)],
	3: ["Main Hand", Vector2(0.4, 4.4), Vector2(1, 1.6)],
	4: ["Off Hand", Vector2(3.6, 4.4), Vector2(1, 1.6)],
}
const QUALITY := {0: Color(0.85, 0.85, 0.85), 1: Color(0.4, 0.55, 1.0), 2: Color(1.0, 0.9, 0.3), 3: Color(1.0, 0.5, 0.1)}

var main: Node = null
var doll: Control
var bag: Control
var gold_label: Label
var details: RichTextLabel
var title: Label
var icon_frames := {}   # frame hash -> [texture name, Rect2 uv]


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	offset_left = -(COLUMNS * CELL + 90)
	offset_top = 40
	offset_bottom = -150
	var box := VBoxContainer.new()
	add_child(box)
	title = Label.new()
	title.text = "Inventory"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color(0.94, 0.78, 0.48))
	box.add_child(title)
	var top := HBoxContainer.new()
	box.add_child(top)
	doll = Control.new()
	doll.custom_minimum_size = Vector2(5 * CELL, 6.2 * CELL)
	top.add_child(doll)
	details = RichTextLabel.new()
	details.bbcode_enabled = true
	details.fit_content = true
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details.custom_minimum_size.x = 160
	top.add_child(details)
	bag = Control.new()
	bag.custom_minimum_size = Vector2(COLUMNS * CELL, ROWS * CELL)
	box.add_child(bag)
	gold_label = Label.new()
	gold_label.add_theme_color_override("font_color", Color(0.95, 0.85, 0.4))
	box.add_child(gold_label)


func toggle() -> void:
	visible = not visible
	if visible:
		refresh()


func _word(english: String) -> String:
	var words: RefCounted = main.get("words") if main != null else null
	return String(words.call("text", english)) if words != null else english


## Draws the doll, the backpack, the gold and the details again from main.gd's items.
func refresh() -> void:
	if main == null or not visible:
		return
	title.text = _word("Inventory")
	for c in doll.get_children():
		c.queue_free()
	for c in bag.get_children():
		c.queue_free()
	var equipped: Dictionary = main.get("equipped")
	for slot: int in DOLL:
		var spec: Array = DOLL[slot]
		var cell := _cell(spec[1] * CELL, spec[2] * CELL)
		doll.add_child(cell)
		var it: Dictionary = equipped.get(slot, {})
		if it.is_empty():
			cell.tooltip_text = _word(spec[0])
			continue
		_fill(cell, it)
		cell.gui_input.connect(func(e: InputEvent) -> void:
			var mb := e as InputEventMouseButton
			if mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
				if main.call("socket_into", it):  # a gem being set goes into this item
					refresh()
					return
				main.call("unequip", slot)
				changed.emit()
				refresh())
	for x in COLUMNS:
		for y in ROWS:
			bag.add_child(_cell(Vector2(x, y) * CELL, Vector2(CELL, CELL)))
	var carried: Array = main.get("carried")
	for i in carried.size():
		var entry: Dictionary = carried[i]
		var tall := bool(entry.get("tall", false))
		var cell := _cell(Vector2(entry["x"], entry["y"]) * CELL, Vector2(CELL, CELL * (2 if tall else 1)))
		bag.add_child(cell)
		_fill(cell, entry["item"])
		if int(entry.get("count", 1)) > 1:  # a stack: how many, at the corner
			var n := Label.new()
			n.text = str(int(entry["count"]))
			n.add_theme_font_size_override("font_size", 12)
			n.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
			n.grow_horizontal = Control.GROW_DIRECTION_BEGIN
			n.grow_vertical = Control.GROW_DIRECTION_BEGIN
			n.mouse_filter = Control.MOUSE_FILTER_IGNORE
			cell.add_child(n)
		var item: Dictionary = entry["item"]
		cell.gui_input.connect(func(e: InputEvent) -> void:
			var mb := e as InputEventMouseButton
			if mb == null or not mb.pressed:
				return
			if mb.button_index == MOUSE_BUTTON_LEFT:
				if not main.call("socket_into", item):  # a gem being set goes into this item, else equip
					main.call("equip", item)
			elif mb.button_index == MOUSE_BUTTON_RIGHT:
				main.call("use_carried", item)  # a potion drunk, anything else dropped
			changed.emit()
			refresh())
	gold_label.text = "%s: %d" % [_word("Gold"), int(main.get("gold"))]
	details.text = String(main.call("details_text"))


func _cell(at: Vector2, size_px: Vector2) -> Panel:
	var p := Panel.new()
	p.position = at
	p.size = size_px - Vector2(2, 2)
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.07, 0.05, 0.04, 0.9)
	s.border_color = Color(0.32, 0.24, 0.15)
	s.set_border_width_all(1)
	p.add_theme_stylebox_override("panel", s)
	return p


func _fill(cell: Panel, item: Dictionary) -> void:
	var tex := icon(item)
	if tex != null:
		var r := TextureRect.new()
		r.texture = tex
		r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		r.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cell.add_child(r)
	else:
		var l := Label.new()
		l.text = String(main.call("_item_name", item)).left(6)
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cell.add_child(l)
	cell.tooltip_text = String(main.call("item_text", item))
	var s := cell.get_theme_stylebox("panel").duplicate() as StyleBoxFlat  # its quality's colour
	if s != null and (int(item.get("quality", 0)) > 0 or main.call("quality_colour", item) != Color(0.92, 0.92, 0.92)):
		s.border_color = main.call("quality_colour", item)
		s.set_border_width_all(2)
		cell.add_theme_stylebox_override("panel", s)


## The item's inventory image for the hero's class and gender, or null.
func icon(item: Dictionary) -> Texture2D:
	var g: Object = main.call("_native_game")
	var actor := String(item.get("actor", ""))
	if g == null or actor.is_empty() or not bool(g.call("has", actor)):
		return null
	var images: Array = (g.call("actor_info", actor) as Dictionary).get("inv_images", [])
	var loot: Object = main.get("loot")
	var cls := int((loot.get("player") as Dictionary).get("class", 1)) if loot != null else 1
	if images.is_empty():
		return null
	var pair: Array = images[clampi(cls, 0, images.size() - 1)]
	var female := bool((loot.get("player") as Dictionary).get("female", false)) if loot != null else false
	var hash := int(pair[1]) if female and int(pair[1]) != 0 else int(pair[0])
	if icon_frames.is_empty():
		for n: String in g.call("list", "Textures" + char(92) + "2DInventory*.tex"):
			var info: Dictionary = g.call("texture_info", n)
			var hashes: PackedInt64Array = info.get("frame_hashes", PackedInt64Array())
			var frames: Array = info.get("frames", [])
			for i in mini(hashes.size(), frames.size()):
				if not icon_frames.has(hashes[i]):
					icon_frames[hashes[i]] = [n, frames[i]]
	if not icon_frames.has(hash):
		return null
	var atlas: Texture2D = main.call("_cached_texture", g, icon_frames[hash][0])
	if atlas == null:
		return null
	var uv: Rect2 = icon_frames[hash][1]
	var t := AtlasTexture.new()
	t.atlas = atlas
	var s := Vector2(atlas.get_width(), atlas.get_height())
	t.region = Rect2(uv.position * s, uv.size * s)
	return t


## Whether the item's image is two cells tall (its frame at least half again as tall as wide).
func is_tall(item: Dictionary) -> bool:
	var t := icon(item)
	if t == null:
		return false
	var r := (t as AtlasTexture).region
	return r.size.y >= r.size.x * 1.5
