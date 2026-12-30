## The hero's inventory (I): the equipped items on a paper doll, the backpack of 10 x 6 cells, the
## gold and the hero's details (attributes, damage, armour, life). A left click on a carried item
## equips it (the item that was there goes to its place), a left click on an equipped item takes it
## off, a right click on a carried item drops it on the ground. A press on an item holds it at once:
## it follows the pointer until the button is let go, and is put where it is let go: a backpack cell
## (onto another item they swap places), a slot of the doll (put on there), the shop (sold), the
## window elsewhere (nothing), the world (dropped on the ground). A short press without moving is a
## click. Items bought are dragged from the shop onto the backpack or the doll. The words are the game's own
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
var dialog: Control = null      # the game's inventory window (Inventory.ui), once the game is open
var window: Control = self      # what counts as the window (a let-go over it does nothing)
var cell_size := Vector2(CELL, CELL)  # a backpack cell: ours, else the game window's
const UiDialogLib := preload("res://viewer/ui_dialog.gd")
const SkillsLib := preload("res://viewer/skills.gd")  # its number format
# the doll's slots on the game's window (Inventory.ui buttons; the main hand at the left)
const DOLL_BUTTONS := {1: "inventory_button_head", 8: "inventory_button_shoulders", 13: "inventory_button_neck",
		2: "inventory_button_torso", 5: "inventory_button_hands", 10: "inventory_button_bracers",
		6: "inventory_button_waist", 9: "inventory_button_legs", 7: "inventory_button_feet",
		11: "inventory_button_fingerLeft", 12: "inventory_button_fingerRight", 3: "inventory_button_armLeft",
		4: "inventory_button_armRight"}
# what the game's window offers and the engine does not
const DIALOG_SKIP := ["inventory_paragon", "inventory_dynamictext_platinum", "inventory_dynamictext_bloodshard",
		"crafting_mats_button", "crafting_mats_new_overlay", "details", "inventory_bkgrnd"]
const ATTRIBUTE_ROWS := [["level", "Level"], ["strength", "Strength"], ["dexterity", "Dexterity"],
		["intelligence", "Intelligence"], ["vitality", "Vitality"], ["dps", "Damage"], ["survivability", "Life"]]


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


## The game's inventory window in place of ours: our doll's cells on its slots, our backpack on its
## grid, its gold and its attribute rows filled in. Without the game, our own window.
func _use_dialog() -> bool:
	if dialog != null:
		return true
	if UiDialogLib.game == null:
		return false
	dialog = UiDialogLib.build("Inventory", "", DIALOG_SKIP)
	if dialog == null:
		return false
	set_meta("game_dialog", true)
	add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	(get_child(0) as Control).visible = false  # our own column
	add_child(dialog)
	window = dialog.node("inventory_dialog_mainPage")
	window.mouse_filter = Control.MOUSE_FILTER_STOP
	dialog.on("inventory_button_exit", toggle)
	var grid: Rect2 = dialog.call("canvas_rect", "inventory_button_backpack")  # the backpack's grid
	dialog.node("inventory_button_backpack").mouse_filter = Control.MOUSE_FILTER_IGNORE
	for c: Control in [doll, bag]:
		c.get_parent().remove_child(c)
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dialog.place(doll, Rect2(Vector2.ZERO, UiDialogLib.CANVAS))
	dialog.place(bag, grid)
	cell_size = Vector2(grid.size.x / COLUMNS, grid.size.y / ROWS)
	return true



func _word(english: String) -> String:
	var words: RefCounted = main.get("words") if main != null else null
	return String(words.call("text", english)) if words != null else english


## Draws the doll, the backpack, the gold and the details again from main.gd's items.
func refresh() -> void:
	if main == null or not visible:
		return
	title.text = _word("Inventory")
	var game := _use_dialog()
	for c in doll.get_children():
		c.queue_free()
	for c in bag.get_children():
		c.queue_free()
	var equipped: Dictionary = main.get("equipped")
	for slot: int in DOLL:
		var spec: Array = DOLL[slot]
		var cell := _cell(spec[1] * CELL, spec[2] * CELL)
		if game:  # on the game's slot (the window draws the slot itself)
			var r: Rect2 = dialog.call("canvas_rect", DOLL_BUTTONS[slot])
			cell = _cell(r.position, r.size + Vector2(2, 2), true)
		cell.set_meta("slot", slot)
		cell.set_meta("pad_pick", true)  # the pad's cursor goes over it (main.gd, braki2 194)
		doll.add_child(cell)
		var it: Dictionary = equipped.get(slot, {})
		if it.is_empty():
			cell.tooltip_text = _word(spec[0])
			continue
		_fill(cell, it)
		cell.set_meta("doll_item", it)
		cell.gui_input.connect(func(e: InputEvent) -> void:
			var mb := e as InputEventMouseButton
			if mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
				_grab({"from": "doll", "slot": slot, "item": it}, cell)
				accept_event())
	for x in COLUMNS:
		for y in ROWS:
			var empty := _cell(Vector2(x, y) * cell_size, cell_size + (Vector2(2, 2) if game else Vector2.ZERO), game)
			if game:  # on the game's grid: only a faint line round each cell (ours)
				var s := empty.get_theme_stylebox("panel") as StyleBoxFlat
				s.border_color = Color(0.32, 0.24, 0.15, 0.45)
			bag.add_child(empty)
	var carried: Array = main.get("carried")
	for i in carried.size():
		var entry: Dictionary = carried[i]
		var tall := bool(entry.get("tall", false))
		var cell := _cell(Vector2(entry["x"], entry["y"]) * cell_size,
				Vector2(cell_size.x, cell_size.y * (2 if tall else 1)) + (Vector2(2, 2) if game else Vector2.ZERO), game)
		bag.add_child(cell)
		_fill(cell, entry["item"])
		cell.set_meta("pad_pick", true)
		cell.set_meta("bag_item", entry["item"])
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
			if mb == null:
				return
			if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT and mb.shift_pressed and int(entry.get("count", 1)) > 1:
				_ask_split(entry)
				accept_event()
			elif mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
				_grab({"from": "bag", "item": item}, cell)
				accept_event()
			elif not mb.pressed and mb.button_index == MOUSE_BUTTON_RIGHT and held.is_empty():
				main.call("use_carried", item)  # by its use type: a potion drunk, gear worn (braki2 380)
				changed.emit()
				refresh())
	gold_label.text = "%s: %d" % [_word("Gold"), int(main.get("gold"))] + (
			"    %s: %d" % [String(main.call("_item_name", {"name": "HoradricRelic"})), int(main.get("blood_shards"))]
			if int(main.get("blood_shards")) > 0 else "")
	details.text = String(main.call("details_text"))
	_pad_card()
	if game:
		dialog.set_text("inventory_dynamictext_gold", "%d" % int(main.get("gold")))
		var stats: Dictionary = main.get("hero_stats")
		var values := {"level": "%d" % int(main.get("hero_level")), "dps": String(SkillsLib.number(snappedf(float(main.call("hero_dps")), 0.1))),
				"survivability": "%d" % roundi(float(main.call("hero_toughness")))}  # Toughness (braki 54)
		for row: Array in ATTRIBUTE_ROWS:
			var path := "inventory_dialog_mainpage.%s." % row[0]
			dialog.set_text(path + "name", _word(row[1]))
			dialog.set_text(path + "val", String(values.get(row[0], "%d" % int(stats.get(row[0], 0)))))
		# the window's own Healing row (its name as the window has it): Recovery (main.gd hero_recovery)
		dialog.set_text("inventory_dialog_mainpage.healing.val", "%d" % roundi(float(main.call("hero_recovery"))))


## --- The pad (braki2 194): main.gd's cursor goes over the doll's slots and the backpack's items (the
## "pad_pick" cells). button1 is a click (a backpack item put on, a worn one taken off), button3 shows
## the worn items of the chosen one's slots under its card (the game's Compare; again: the card alone),
## button4 drops the chosen item after the confirmation (a worn one taken off first), button2 leaves
## the comparison first. The card shows the chosen item's text, left of the window. Ours: the card's
## box and place; the game's console ring round the hero (the stick picking a slot by its angle, the
## right stick turning the model, L3 unequip, R3 junk, L2 / R2 scrolling, the affix ranges) is not ours.
var pad_card: PanelContainer = null
var pad_card_text: Label = null
var pad_comparing := false
var pad_chosen: Control = null


func _pad_item(c: Control) -> Dictionary:
	if c == null or not is_instance_valid(c):
		return {}
	if c.has_meta("bag_item"):
		return c.get_meta("bag_item")
	if c.has_meta("doll_item"):
		return c.get_meta("doll_item")
	return {}


func pad_focus(c: Control) -> void:
	pad_chosen = c
	_pad_card()


func _pad_card() -> void:
	var item := _pad_item(pad_chosen)
	if pad_card == null:
		if item.is_empty():
			return
		pad_card = PanelContainer.new()
		pad_card.top_level = true  # not laid out by the window
		pad_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pad_card.custom_minimum_size = Vector2(300, 0)
		pad_card_text = Label.new()
		pad_card_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		pad_card_text.custom_minimum_size = Vector2(290, 0)
		pad_card.add_child(pad_card_text)
		add_child(pad_card)
	pad_card.visible = visible and not item.is_empty() and bool(main.get("pad_used"))
	if not pad_card.visible:
		return
	var text := String(main.call("item_text", item))
	if pad_comparing and pad_chosen.has_meta("bag_item"):
		var equipped: Dictionary = main.get("equipped")
		for slot: int in (main.call("_slots_for", item) as Array):
			var worn: Dictionary = equipped.get(slot, {})
			if not worn.is_empty():
				text += "\n\n-- %s --\n%s" % [_word("Equipped"), String(main.call("item_text", worn))]
	pad_card_text.text = text
	pad_card.reset_size()
	pad_card.global_position = get_global_rect().position - Vector2(pad_card.size.x + 10.0, 0.0)


func pad_accept(c: Control) -> void:
	if c.has_meta("bag_item"):
		var item: Dictionary = c.get_meta("bag_item")
		if not main.call("socket_into", item):
			main.call("equip", item)
	elif c.has_meta("doll_item"):
		main.call("unequip", int(c.get_meta("slot")))
	else:
		return
	changed.emit()
	refresh()


func pad_compare(_c: Control) -> void:
	pad_comparing = not pad_comparing
	_pad_card()


func pad_drop(c: Control) -> void:
	var item := _pad_item(c)
	if item.is_empty():
		return
	var slot := int(c.get_meta("slot")) if c.has_meta("doll_item") else -1
	var drop := func() -> void:
		if slot >= 0:
			main.call("unequip", slot)
			if not (((main.get("equipped") as Dictionary).get(slot, {})) as Dictionary).is_empty():
				return  # no room in the backpack: it stays worn
		main.call("drop_carried", item)
		changed.emit()
		refresh()
	var menus: Object = main.get("menus")
	var question := "%s: %s?" % [_word("Drop"), String(main.call("_item_name", item))]
	if menus != null:
		menus.call("confirm", question, drop)
	else:
		drop.call()


func pad_back() -> bool:
	if not pad_comparing:
		return false
	pad_comparing = false
	_pad_card()
	return true


## The item held: its image follows the pointer every frame (over everything, its own layer).
var held: Dictionary = {}
var held_layer: CanvasLayer
var held_view: TextureRect
var held_from: Control      # its cell, dimmed while it is held
var held_at := Vector2.ZERO  # where the press was
var held_since := 0
var held_moved := false
const CLICK_MS := 300        # a press let go sooner, without moving, is a click
const CLICK_MOVE := 6.0      # pixels


func _grab(data: Dictionary, cell: Control) -> void:
	if not held.is_empty():
		return
	held = data
	held_from = cell
	held_at = pointer
	held_since = Time.get_ticks_msec()
	held_moved = false
	if held_layer == null:
		held_layer = CanvasLayer.new()
		held_layer.layer = 100
		add_child(held_layer)
		held_view = TextureRect.new()
		held_view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		held_view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		held_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
		held_layer.add_child(held_view)
	held_view.texture = icon(data["item"])
	var on_screen := cell.get_global_transform_with_canvas().get_scale().x * cell_size.x if dialog != null else CELL
	held_view.size = Vector2(on_screen, on_screen * (2 if is_tall(data["item"]) else 1)) * 1.1
	held_view.modulate.a = 0.9
	held_view.visible = false  # shown once it moves: a click does not flicker
	_follow()


func _follow() -> void:
	if held_view != null:
		held_view.position = pointer - held_view.size / 2


func _process(_delta: float) -> void:
	if split != null and is_instance_valid(split) and not is_visible_in_tree():
		split.queue_free()
		split = null
	if held.is_empty():
		return
	if not visible:  # the window closed under it: put back
		_let_go(false)
		return
	pointer = get_viewport().get_mouse_position()
	if not held_moved and pointer.distance_to(held_at) > CLICK_MOVE:
		held_moved = true
		held_view.visible = true
		if is_instance_valid(held_from):
			held_from.modulate.a = 0.35
	_follow()


## How many of a stack to take apart (StackSplit.ui, Shift and a click on a stack): the arrows, the wheel or a number typed.
var split: Control = null
func _ask_split(entry: Dictionary) -> void:
	if split != null and is_instance_valid(split):
		split.queue_free()
	split = UiDialogLib.build("StackSplit") if UiDialogLib.game != null else null
	if split == null:
		main.call("split_carried", entry, int(entry["count"]) / 2)
		return
	add_child(split)
	split.top_level = true
	var base: Control = split.node("stacksplit")
	base.mouse_filter = Control.MOUSE_FILTER_STOP
	var most := int(entry["count"]) - 1
	var edit := LineEdit.new()
	edit.text = str(maxi(1, int(entry["count"]) / 2))
	edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	edit.flat = true
	edit.add_theme_font_size_override("font_size", 13)
	edit.add_theme_constant_override("minimum_character_width", 0)
	split.place(edit, split.canvas_rect("edit"))
	var step := func(by: int) -> void: edit.text = str(clampi(int(edit.text) + by, 1, most))
	var done := func() -> void:
		main.call("split_carried", entry, clampi(int(edit.text), 1, most))
		split.queue_free()
		split = null
		refresh()
	split.on("arrow_left", step.bind(-1))
	split.on("arrow_right", step.bind(1))
	split.on("button_ok", done)
	split.on("button_cancel", func() -> void:
		split.queue_free()
		split = null)
	edit.text_submitted.connect(func(_t: String) -> void: done.call())
	edit.grab_focus()
	edit.select_all()


## Whether the pointer is over `c` (the viewport's coordinates).
func _over(c: Control) -> bool:
	return c != null and c.is_visible_in_tree() and Rect2(c.get_global_transform_with_canvas().origin, c.size).has_point(pointer)


func _let_go(put := true) -> void:
	var data := held
	held = {}
	if held_view != null:
		held_view.visible = false
	if is_instance_valid(held_from):
		held_from.modulate.a = 1.0
	if not put or data.is_empty() or main == null:
		return
	var from := String(data["from"])
	var stash: Control = main.get("stash_panel")
	if from == "stash":  # from the stash: to the backpack, the doll, or elsewhere in the stash
		var short := not held_moved and Time.get_ticks_msec() - held_since < CLICK_MS
		if short:
			stash.call("take", data["entry"])
		elif stash.call("cell_at", pointer) != Vector2i(-1, -1):
			stash.call("move", data["entry"], stash.call("cell_at", pointer))
		elif _over(bag):
			stash.call("take", data["entry"], _bag_cell_at(bag, Vector2.ZERO))
		elif _doll_slot() >= 0 and stash.call("take", data["entry"]):
			if _doll_slot() in (main.call("_slots_for", data["item"]) as Array):
				main.call("equip", data["item"], _doll_slot())
		changed.emit()
		refresh()
		return
	if from == "shop":  # from the shop: bought by a click, or bought where it is let go
		var shop: Object = main.get("shop_panel")
		var short := not held_moved and Time.get_ticks_msec() - held_since < CLICK_MS
		var slot := _doll_slot()
		if short:
			shop.call("buy", data["item"])
		elif _over(bag):
			var c := _bag_cell_at(bag, Vector2.ZERO)
			if shop.call("buy", data["item"]):  # the item bought (a copy: marked vendor_bought)
				main.call("move_carried", shop.get("last_bought"), c.x, c.y)
		elif slot >= 0 and slot in (main.call("_slots_for", data["item"]) as Array):
			if shop.call("buy", data["item"]):
				main.call("equip", shop.get("last_bought"), slot)
		changed.emit()
		refresh()
		return
	if not held_moved and Time.get_ticks_msec() - held_since < CLICK_MS:  # a click
		if not main.call("socket_into", data["item"]):  # a gem being set goes into this item, else
			if from == "bag":
				main.call("equip", data["item"])
			else:
				main.call("unequip", int(data["slot"]))
	elif _over(bag):
		var c := _bag_cell_at(bag, Vector2.ZERO)
		if from == "bag":
			main.call("move_carried", data["item"], c.x, c.y)
		else:
			main.call("unequip", int(data["slot"]), c.x, c.y)
	elif _doll_slot() >= 0:
		var slot := _doll_slot()
		if from == "bag" and slot in (main.call("_slots_for", data["item"]) as Array):
			main.call("equip", data["item"], slot)
		elif from == "doll" and slot != int(data["slot"]) and slot in (main.call("_slots_for", data["item"]) as Array):
			main.call("unequip", int(data["slot"]))
			main.call("equip", data["item"], slot)  # a ring to the other hand
	elif main.get("follower_panel") != null and bool(main.get("follower_panel").call("covers", pointer)) and from == "bag":
		var fp: Control = main.get("follower_panel")  # onto the follower's place under it (or its first)
		var place := String(fp.call("place_at", pointer))
		fp.call("wear", data["item"], place if not place.is_empty() else String(fp.call("place_for", data["item"])))
	elif stash != null and _over(stash):  # into the stash (from the doll: taken off first)
		if from == "doll":
			main.call("unequip", int(data["slot"]))
		stash.call("put", data["item"], stash.call("cell_at", pointer))
	elif main.get("shop_panel") != null and (main.get("shop_panel") as Control).visible \
			and _over((main.get("shop_panel") as Control).get("window")):
		if from == "doll":
			main.call("unequip", int(data["slot"]))
		main.call("use_carried", data["item"])  # with the shop open: sold (quest items refused)
	elif _over(window):
		pass  # let go over the window elsewhere: it stays where it was
	else:  # over the world: dropped on the ground (from the doll: taken off first)
		if from == "doll":
			main.call("unequip", int(data["slot"]))
		main.call("drop_carried", data["item"])
	changed.emit()
	refresh()


## The doll's slot under the pointer, or -1.
func _doll_slot() -> int:
	for c: Node in doll.get_children():
		if c is Control and c.has_meta("slot") and not c.is_queued_for_deletion() and _over(c as Control):
			return int(c.get_meta("slot"))
	return -1


## The pointer as the last mouse motion gave it (the viewport's own coordinates).
var pointer := Vector2.ZERO


func _input(event: InputEvent) -> void:
	if event is InputEventMouse:
		pointer = (event as InputEventMouse).position
	var mb := event as InputEventMouseButton
	if mb != null and not mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT and not held.is_empty():
		_let_go()  # let go anywhere: in the window, over the shop or over the world
		get_viewport().set_input_as_handled()


## The backpack cell under the pointer (a forwarded drop's position is not the target cell's own).
func _bag_cell_at(_target: Control, _at: Vector2) -> Vector2i:
	var p := bag.get_global_transform_with_canvas().affine_inverse() * pointer
	return Vector2i(clampi(floori(p.x / cell_size.x), 0, COLUMNS - 1), clampi(floori(p.y / cell_size.y), 0, ROWS - 1))


## A cell; `clear`: on the game's window, which draws the cell itself (only a quality's border shows).
func _cell(at: Vector2, size_px: Vector2, clear := false) -> Panel:
	var p := Panel.new()
	p.position = at
	p.size = size_px - Vector2(2, 2)
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.07, 0.05, 0.04, 0.0 if clear else 0.9)
	s.border_color = Color(0.32, 0.24, 0.15, 0.0 if clear else 1.0)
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
		_sockets_on(cell, item)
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


## The item's sockets over its picture, one under the other: the set gems' Socketed Image, the rest the empty
## socket's (Console_SocketIcon). Their size and step are ConsoleInventoryItem.ui's: 32 on a picture 52 wide;
## fewer than three stand in the middle (ours).
const TAG_SOCKETED_IMAGE := 0x10503
const SOCKET_SHARE := 32.0 / 52.0
func _sockets_on(cell: Panel, item: Dictionary) -> void:
	var total := int((item.get("stats", {}) as Dictionary).get("sockets", 0))
	if total <= 0:
		return
	var loot: Object = main.get("loot")
	var g: Object = main.call("_native_game")
	var gems: Array = item.get("gems", [])
	var side := minf(cell.size.x * SOCKET_SHARE, cell.size.y / total)
	var top := (cell.size.y - side * total) / 2.0
	for i in total:
		var tex: Texture2D = null
		if i < gems.size() and loot != null and g != null:
			var gem: Dictionary = (loot.get("by_gbid") as Dictionary).get(int(gems[i]), {})
			var actor := String(gem.get("actor", ""))
			if not actor.is_empty():
				tex = _inventory_frame(g, int(((g.call("actor_info", actor) as Dictionary).get("tags", {}) as Dictionary).get(TAG_SOCKETED_IMAGE, 0)))
				if tex == null:
					tex = icon(gem)
		else:
			tex = UiDialogLib.frame("UI:Console_SocketIcon")
		if tex == null:
			continue
		var r := TextureRect.new()
		r.texture = tex
		r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		r.position = Vector2((cell.size.x - side) / 2.0, top + side * i)
		r.size = Vector2(side, side)
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cell.add_child(r)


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
	return _inventory_frame(g, hash)


## A frame of the 2DInventory atlases by its name's hash, null none.
func _inventory_frame(g: Object, hash: int) -> Texture2D:
	if icon_frames.is_empty():
		for n: String in SkillsLib.atlas_names(g, "2DInventory*.tex"):
			var info := SkillsLib.atlas_info(g, n)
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


## Whether the item takes two cells, one above the other: as in the game, what is worn takes two
## but rings, amulets and belts (waist, fingers, neck) one; what is not worn (gems, potions,
## materials) one. Without its type known: its image's shape (half again as tall as wide).
const ONE_CELL_SLOTS := [6, 11, 12, 13]


func is_tall(item: Dictionary) -> bool:
	if main != null and main.has_method("_item_type"):
		var t: Dictionary = main.call("_item_type", item)
		if not t.is_empty():
			var slots := (t.get("body_slots", []) as Array).filter(func(v: int) -> bool: return v > 0)
			return not slots.is_empty() and not slots.any(func(v: int) -> bool: return v in ONE_CELL_SLOTS)
	return _tall_image(item)


func _tall_image(item: Dictionary) -> bool:
	var t := icon(item)
	if t == null:
		return false
	var r := (t as AtlasTexture).region
	return r.size.y >= r.size.x * 1.5
