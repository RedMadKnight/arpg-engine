## Kanai's cube as the game shows it: the cube with its grid, its three power slots and Transmute (Kanais_Cube.ui);
## beside it the recipe's page (Kanais_Recipes.ui) or, after a click on a slot, the collection of that slot's
## powers (Kanais_Collection.ui): the account's own in colour, the rest grey. What a recipe does and takes is
## kanai_cube.gd's. Ours: what goes into the grid is chosen from a list of the carried items that fit.
extends "res://viewer/game_window.gd"

const SLOT_NODES := ["Weapon", "Armor", "Jewelry"]
## The recipes' second titles (KanaisRecipes.stl, in English), by action; the pairs are the commonly known ones.
const FLAVOURS := {0: "Archive of Tal Rasha", 1: "Law of Kulle", 2: "Hope of Cain", 3: "Skill of Nilfur",
		4: "Work of Cathan", 8: "Darkness of Radament", 13: "Caldesann's Despair"}
const INK := Color(0.17, 0.07, 0.03)
const PALE := Color(0.95, 0.85, 0.65)
const CELL := Vector2(131, 67)      # a power of the collection (CollectionListTemplate)
const CELL_GAP := 6.0
const COLUMNS := 3
const ROWS := 5

var cube: Control                   # kanai_cube.gd
var main: Node
var frame: Control
var pages: Control
var powers: Control
var shown_slot := -1                # the slot whose collection is open, -1: the recipes
var page := 0                       # the recipe shown (an index into _shown())
var power_page := 0
var said := ""


static func make(of: Control) -> Control:
	if UiDialogLib.game == null:
		return null
	var w: Control = new()
	w.cube = of
	w.main = of.main
	for name: String in ["Kanais_Cube", "Kanais_Recipes", "Kanais_Collection"]:
		var d: Control = UiDialogLib.build(name)
		if d == null:
			w.free()
			return null
		w.add_child(d)
	w.frame = w.get_child(0)
	w.pages = w.get_child(1)
	w.powers = w.get_child(2)
	w.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	w.mouse_filter = Control.MOUSE_FILTER_IGNORE
	w._wire()
	return w


func _wire() -> void:
	frame.show_node("Kanais_Cube_main.LayoutRoot", true)
	pages.show_node("Kanais_Recipes_main.LayoutRoot", true)
	powers.show_node("Kanais_Collection.LayoutRoot", true)
	for n: String in ["MatsInsertedFX", "LayoutRoot.TransmuteGridHide", "FXMaskLayer", "AcceptBlinker", "New_WeaponPower",
			"New_ArmorPower", "New_JewelryPower"]:
		frame.show_node(n, false)
	for n: String in ["button_fill_currencies", "Container.ScrollBox"]:
		pages.show_node(n, false)
	for pair: Array in [[frame, "horadricframe"], [pages, "Kanais_Recipes_main.LayoutRoot"], [powers, "background"]]:
		var ground: Control = pair[0].node(pair[1])
		if ground != null:
			ground.mouse_filter = Control.MOUSE_FILTER_STOP
	frame.on("transmute_button", _go)
	frame.on("recipe_button", func() -> void:
		shown_slot = -1
		refresh())
	pages.on("button_exit", cube.close)
	powers.on("CloseButton", cube.close)
	pages.on("page_previous", _turn.bind(-1))
	pages.on("page_next", _turn.bind(1))
	powers.on("page_previous", _turn.bind(-1))
	powers.on("page_next", _turn.bind(1))


## The recipes a hero sees: the hidden ones only when the engine runs them (the cow level's).
func _shown() -> Array:
	var out := []
	for i in (cube.recipes as Array).size():
		var r: Dictionary = cube.recipes[i]
		if not bool(r["hidden"]) or int(r["action"]) == 11:
			out.append(i)
	return out


func _turn(by: int) -> void:
	if shown_slot < 0:
		page = wrapi(page + by, 0, maxi(_shown().size(), 1))
	else:
		power_page = wrapi(power_page + by, 0, maxi(ceili(float(_powers_of(shown_slot).size()) / (COLUMNS * ROWS)), 1))
	said = ""
	refresh()


func _go() -> void:
	var list := _shown()
	if list.is_empty():
		return
	var i: int = list[page]
	said = String(cube.transmute(cube.recipes[i], cube.picked.get(i, {}), cube.picked_more.get(i, {})))
	frame.play("MatsInsertedAnim")
	cube.picked.erase(i)
	cube.picked_more.erase(i)
	refresh()


func _icon(item: Dictionary) -> Texture2D:
	return main.get("inventory_panel").call("icon", item) if not item.is_empty() else null


func _by() -> Dictionary:
	return main.get("loot").get("by_gbid")


func refresh() -> void:
	_clear()
	var book: Rect2 = frame.canvas_rect("recipe_button")
	_picture(frame, UiDialogLib.frame("UI:KanaisCube_RecipeIcon_P2"), Rect2(book.get_center() - Vector2(14, 12), Vector2(28, 24)))
	pages.visible = shown_slot < 0
	powers.visible = shown_slot >= 0
	_slots()
	if shown_slot < 0:
		_recipe()
	else:
		_collection()
	if not said.is_empty():
		_line(frame, said, Rect2(38, 586, 280, 60), 13, Color(0.6, 1.0, 0.6))


func _slots() -> void:
	var worn: Array = (main.get("current_hero") as Dictionary).get("cube_slots", [-1, -1, -1])
	for k in 3:
		var name: String = SLOT_NODES[k]
		var gbid := int(worn[k]) if worn.size() > k else -1
		var item: Dictionary = _by().get(gbid, {})
		frame.show_node("Empty%sPower_Control" % name, item.is_empty())
		frame.show_node("Equipped%sPower_Control" % name, not item.is_empty())
		frame.show_node("%sPower_Selected" % name, shown_slot == k)
		var at: Rect2 = frame.canvas_rect("%sPower_Selected" % name)
		if not item.is_empty():
			var tall := k == 0 or k == 1 and bool(main.get("inventory_panel").call("is_tall", item))
			_picture(frame, _icon(item), Rect2(at.position + Vector2(19, 20 if tall else 39), Vector2(38, 77 if tall else 38)))
		_press(frame, Rect2(at.position + Vector2(8, 9), Vector2(58, 101)), func() -> void:
			shown_slot = k
			power_page = 0
			said = ""
			refresh(), String(main.call("power_text", item, true)) if not item.is_empty() else "")


## The recipe's page: its titles, what it takes and has of it; the grid takes its chosen items.
func _recipe() -> void:
	var list := _shown()
	if list.is_empty():
		return
	page = clampi(page, 0, list.size() - 1)
	var i: int = list[page]
	var r: Dictionary = cube.recipes[i]
	var action := int(r["action"])
	var sheet: Rect2 = pages.canvas_rect("Kanais_Recipes_main.LayoutRoot.Container")
	pages.set_text("page_number", "%d/%d" % [page + 1, list.size()])
	var y := sheet.position.y + 18
	if FLAVOURS.has(action):
		_line(pages, String(cube.title_in_language(FLAVOURS[action])), Rect2(sheet.position.x + 20, y, sheet.size.x - 40, 44), 18, INK)
		y += 48
	_line(pages, String(cube.call("_recipe_title", action)), Rect2(sheet.position.x + 20, y, sheet.size.x - 40, 40), 14, INK)
	y += 42
	_picture(pages, UiDialogLib.frame("UI:KanaisRecipes_divider_P2"), Rect2(sheet.position.x + (sheet.size.x - 128) / 2, y, 128, 8))
	y += 20
	var needs: Array = []   # the kinds chosen from what is carried: the main one, a legendary gem
	for ing: PackedInt32Array in r["ingredients"]:
		if ing[0] == 1:
			var item: Dictionary = _by().get(ing[1], {})
			var have := int(cube.count(ing[1]))
			_picture(pages, _icon(item), Rect2(sheet.position.x + 20, y, 24, 24), have < ing[2])
			_line(pages, "%s  %d/%d" % [String(main.call("_item_name", item)), have, ing[2]],
					Rect2(sheet.position.x + 52, y - 4, sheet.size.x - 70, 32), 12, INK if have >= ing[2] else Color(0.6, 0.08, 0.05),
					HORIZONTAL_ALIGNMENT_LEFT)
			y += 36
		elif needs.is_empty() or ing[0] == 13:
			needs.append(ing[0])
	var grid: Rect2 = frame.canvas_rect("Kanais_Cube_main.LayoutRoot.grid")
	for n in needs.size():
		var part := Rect2(grid.position + Vector2(grid.size.x / needs.size() * n, 0), Vector2(grid.size.x / needs.size(), grid.size.y))
		var kind: int = needs[n]
		var chosen: Dictionary = cube.picked.get(i, {}) if n == 0 else (cube.picked_more.get(i, {}) as Dictionary).get(kind, {})
		if chosen.is_empty():
			_line(frame, "+", part, 30, Color(0.75, 0.65, 0.45))
		else:
			_picture(frame, _icon(chosen), part.grow(-4))
		_press(frame, part, _choose.bind(i, kind, n == 0), String(main.call("item_text", chosen)) if not chosen.is_empty() else "")


## The carried items that fit, as a list to pick from.
func _choose(i: int, kind: int, first: bool) -> void:
	var fits: Array = cube.candidates(kind)
	var take := func(item: Dictionary) -> void:
		if first:
			cube.picked[i] = item
		else:
			var more: Dictionary = cube.picked_more.get(i, {})
			more[kind] = item
			cube.picked_more[i] = more
		said = ""
		refresh()
	if bool(main.get("pad_used")):  # (a pad's buttons do not reach a popup): each press takes the next one
		if not fits.is_empty():
			var had: Dictionary = cube.picked.get(i, {}) if first else (cube.picked_more.get(i, {}) as Dictionary).get(kind, {})
			var at := -1
			for n in fits.size():
				if is_same(fits[n], had):
					at = n
			take.call(fits[(at + 1) % fits.size()])
		return
	var list := PopupMenu.new()
	list.theme = theme
	list.add_item("-", 0)
	for n in fits.size():
		list.add_icon_item(_icon(fits[n]), String(main.call("_item_name", fits[n])), n + 1)
		list.set_item_icon_max_width(n + 1, 28)
	list.id_pressed.connect(func(id: int) -> void:
		take.call(fits[id - 1] if id > 0 else {}))
	list.popup_hide.connect(list.queue_free)
	add_child(list)
	list.position = Vector2i(get_viewport().get_mouse_position())
	list.popup()


## The legendaries whose power goes in the slot, one of each name, the account's own first: [item, own].
func _powers_of(slot: int) -> Array:
	var mine: Array = cube.account(cube.call("_hardcore"))["powers"]
	var loot: Object = main.get("loot")
	var by_name := {}
	for gbid: int in _by():
		var it: Dictionary = _by()[gbid]
		if not bool(loot.call("is_legendary", it)) or not bool(loot.call("wearable", it)) or int(cube.power_of(it)) == -1 \
				or String(cube.slot_of(cube.call("_type_names", it))) != String(cube.SLOTS[slot]):
			continue
		var name := String(main.call("_item_name", it))
		if name == String(it.get("name", "")):
			continue  # no name of its own in the game's lists: not for the player
		var own := mine.has(gbid)
		if own or not by_name.has(name):
			by_name[name] = [it, own]
	var names: Array = by_name.keys()
	names.sort_custom(func(a: String, b: String) -> bool:
		return a.naturalnocasecmp_to(b) < 0 if by_name[a][1] == by_name[b][1] else bool(by_name[a][1]))
	return names.map(func(n: String) -> Array: return by_name[n])


func _collection() -> void:
	var all := _powers_of(shown_slot)
	var count := maxi(ceili(float(all.size()) / (COLUMNS * ROWS)), 1)
	power_page = clampi(power_page, 0, count - 1)
	powers.set_text("page_number", "%d/%d" % [power_page + 1, count])
	var at: Rect2 = powers.canvas_rect("Kanais_Collection_Powers")
	var hero: Dictionary = main.get("current_hero")
	var worn: Array = hero.get("cube_slots", [-1, -1, -1])
	for n in COLUMNS * ROWS:
		var k := power_page * COLUMNS * ROWS + n
		if k >= all.size():
			break
		var item: Dictionary = all[k][0]
		var own: bool = all[k][1]
		var gbid := int(item.get("gbid", -1))
		var cell := Rect2(at.position + Vector2(n % COLUMNS * (CELL.x + 3.0), n / COLUMNS * (CELL.y + CELL_GAP)), CELL)
		var ground := TextureRect.new()
		ground.texture = UiDialogLib.frame("UI:KanaisCollection_SlotPower_Up_P2" if own else "UI:KanaisCollection_EmptyPower_Up_P2")
		ground.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ground.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_put(powers, ground, cell)
		if shown_slot < worn.size() and int(worn[shown_slot]) == gbid:
			_picture(powers, UiDialogLib.frame("UI:KanaisCollection_SlotPower_FrameSelected_P2"), Rect2(cell.position - Vector2(7, 7), Vector2(148, 84)))
		_picture(powers, _icon(item), Rect2(cell.position + Vector2(9, 9), Vector2(24, 48)), not own)
		_line(powers, String(main.call("_item_name", item)), Rect2(cell.position + Vector2(35, 9), Vector2(89, 48)), 11,
				PALE if own else Color(0.5, 0.47, 0.42))
		_press(powers, cell, _wear.bind(gbid) if own else func() -> void: pass, String(main.call("power_text", item, true)))


## The power goes in its slot; a second click on the one worn takes it out.
func _wear(gbid: int) -> void:
	var hero: Dictionary = main.get("current_hero")
	var now: Array = (hero.get("cube_slots", [-1, -1, -1]) as Array).duplicate()
	now[shown_slot] = -1 if int(now[shown_slot]) == gbid else gbid
	hero["cube_slots"] = now
	if now.all(func(x: Variant) -> bool: return int(x) != -1):
		main.call("achieve", 531)
	main.call("_save_hero")
	main.call("_hero_progress", main.call("_native_game"), false)  # the powers applied again (185)
	refresh()
