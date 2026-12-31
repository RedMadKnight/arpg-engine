## A vendor's shop: opened by clicking a vendor (an NPC whose actor has a vendor treasure class), it
## stands at the left with the vendor's name, a tab for each kind of goods and the goods with their
## prices; the inventory opens at the right beside it. A left click on the goods buys (the gold paid,
## the item into the backpack), a right click on a carried item sells it. It closes with Esc, its
## Close button, or when the hero walks away.
##
## The goods are the vendor's Monster record's inventories rolled (main.gd _vendor_goods; each
## treasure entry a tab, named by the class's last word: Weapon, Armor, Trinket, Misc), kept until
## the vendor's reroll time. The primary inventory's goods never run out; the secondary's (a tab's
## "once") are sold once. Prices: main.gd gold_price (Cost, sockets and gems, affixes' Cost, times the
## vendor's Price Markup, actor tag 0x41000); a sold item gives the globals' SellPricePercent of that
## (or its SellOverrideCost) and goes to the hero's buyback row (main.gd buyback), the Buyback tab,
## where it is bought back for what it sold for. Unidentified, quest and CannotBeSold items are refused.
extends PanelContainer

const WindowArt := preload("res://viewer/window_art.gd")
const CELL := 46.0
const COLUMNS := 6
const TAB_WORDS := {"weapon": "Weapons", "weapons": "Weapons", "armor": "Armor", "trinket": "Jewelry",
		"misc": "Miscellaneous"}
const TOO_FAR := 30.0

var main: Node = null
var vendor: Node3D = null
var vendor_left: Node3D = null  # the vendor whose shop just closed (main.shop_closed: it steps back)
var stock: Array = []      # [{"name": tab word, "goods": [item, ...], "once": [special goods]}]
var last_bought: Dictionary = {}  # the item the last buy put in the backpack (inventory.gd places it)
const BUYBACK_TAB := "Buyback"
var tab := 0
var markup := 1.0
var title: Label
var tabs_row: BoxContainer
var art := {}  # the window's parts (window_art.gd build)
var dressed := false
var scale_now := 1.0
var grid: Control
var gold_label: Label
var note: Label
var close_button: Button
var dialog: Control = null  # the game's shop window (Shop.ui), once the game is open
var window: Control = self  # what counts as the window (an item let go over it is sold)
var goods_box: Control      # the goods on it, two to a row as the game lays them
var game_tabs: Array = []   # our tab buttons on its tabs' places
const UiDialogLib := preload("res://viewer/ui_dialog.gd")
const GOODS := Vector2(149, 71)  # one of the goods' place on the game's window (Shop.ui items)
const DIALOG_SKIP := ["template_tab", "repair_dialog", "pvp_vendor_dialog", "click_proxy_region", "tabs", "item 0 0", "item 1 0", "item 0 1", "item 1 1", "item 0 2", "item 1 2", "item 0 3", "item 1 3", "item 0 4", "item 1 4", "item 0 5", "item 1 5"]


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	offset_right = COLUMNS * CELL + 90
	offset_top = 40
	offset_bottom = -150
	art = WindowArt.build(self, WindowArt.VENDOR)
	var box: VBoxContainer = art["box"]
	title = art["title"]
	tabs_row = art["tabs"]
	(art["close"] as Button).pressed.connect(close_shop)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	grid = Control.new()
	grid.custom_minimum_size = Vector2(COLUMNS * CELL, CELL)
	scroll.add_child(grid)
	note = Label.new()
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_font_size_override("font_size", 13)
	box.add_child(note)
	gold_label = Label.new()
	gold_label.add_theme_color_override("font_color", Color(0.95, 0.85, 0.4))
	box.add_child(gold_label)
	close_button = Button.new()
	close_button.text = "Close"
	close_button.pressed.connect(close_shop)
	box.add_child(close_button)
	get_viewport().size_changed.connect(_fit)


## The game's vendor window (its frame, the leather under the goods); the plain panel without the art.
func dress(g: Object) -> void:
	dressed = WindowArt.dress(self, g, WindowArt.VENDOR)
	if dressed:
		(art["inside"] as TextureRect).texture = WindowArt.frame(g, WindowArt.VENDOR["inside"][0], WindowArt.VENDOR["inside"][1])
		close_button.visible = false  # the frame's X closes it
	_fit()


func _fit() -> void:
	if dialog != null:
		return  # the game window lays itself out
	if dressed:
		scale_now = WindowArt.fit(self, WindowArt.VENDOR)

func _word(english: String) -> String:
	var words: RefCounted = main.get("words") if main != null else null
	return String(words.call("text", english)) if words != null else english


## `paid_in`: "gold", or "shards" (Kadala: Blood Shards, a mystery item revealed when bought, nothing
## bought from the hero, her goods never run out).
var paid_in := "gold"


func _purse() -> int:
	return int(main.get("blood_shards" if paid_in == "shards" else "gold"))


func _money_word() -> String:
	return String(main.call("_item_name", {"name": "HoradricRelic"})) if paid_in == "shards" else _word("Gold")


func open_shop(who: Node3D, name: String, goods: Array, price_markup: float, currency := "gold") -> void:
	paid_in = currency
	vendor = who
	stock = goods.duplicate()  # the vendor's tabs (shared with main.gd's kept goods) and our Buyback tab
	markup = price_markup
	tab = 0
	title.text = name
	close_button.text = _word("Close")
	note.text = "%s / %s" % [_word("Buy"), _word("Sell")]
	visible = true
	refresh()


func close_shop() -> void:
	if not visible:
		return
	visible = false
	vendor_left = vendor
	vendor = null
	if main != null:
		main.call("shop_closed")
	vendor_left = null


func _process(_delta: float) -> void:
	if not visible or main == null:
		return
	var hero: Node3D = main.get("walker")
	if vendor == null or not is_instance_valid(vendor) or hero == null or not is_instance_valid(hero) \
			or hero.position.distance_to(vendor.position) > TOO_FAR:
		close_shop()


func price(item: Dictionary) -> int:
	if _on_buyback():
		return int(main.call("sell_price", item, 1.0, _buyback_count(item)))
	return int(main.call("item_price", item, markup))


func _on_buyback() -> bool:
	return tab < stock.size() and bool((stock[tab] as Dictionary).get("buyback", false))


func _buyback_count(item: Dictionary) -> int:
	for e: Dictionary in main.get("buyback"):
		if e["item"] == item:
			return int(e["count"])
	return 1


## The Buyback tab after the vendor's own (a gold vendor's, while the row holds anything).
func _sync_buyback() -> void:
	stock = stock.filter(func(t: Dictionary) -> bool: return not bool(t.get("buyback", false)))
	var row: Array = main.get("buyback") if main != null else []
	if paid_in == "gold" and not row.is_empty():
		stock.append({"name": BUYBACK_TAB, "goods": row.map(func(e: Dictionary) -> Dictionary: return e["item"]),
				"once": [], "buyback": true})
	tab = mini(tab, maxi(stock.size() - 1, 0))


## The game's shop window in place of ours: our tabs on its tabs' places, the goods two to a row in
## its goods' region (image, name in the quality's colour, price), the gold in its line.
func _use_dialog() -> bool:
	if dialog != null:
		return true
	if UiDialogLib.game == null:
		return false
	dialog = UiDialogLib.build("Shop", "", DIALOG_SKIP)
	if dialog == null:
		return false
	set_meta("game_dialog", true)
	for c in get_children():
		if c is CanvasItem:
			(c as CanvasItem).visible = false
	add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dialog)
	window = dialog.node("panel")
	window.mouse_filter = Control.MOUSE_FILTER_STOP
	dialog.on("button_exit", close_shop)
	for i in 5:
		dialog.show_node("tab_%d" % i, false)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	goods_box = Control.new()
	scroll.add_child(goods_box)
	dialog.place(scroll, dialog.call("canvas_rect", "shop_item_region"))
	return true


func _refresh_dialog() -> void:
	dialog.set_text("shop_title", title.text)
	for b: Node in game_tabs:
		b.queue_free()
	game_tabs.clear()
	var g: Object = main.call("_native_game")
	for i in mini(stock.size(), 5):
		var r: Rect2 = dialog.call("canvas_rect", "tab_%d" % i)
		var b := WindowArt.tab_button(g, String(stock[i]["name"]), _word(String(stock[i]["name"])), i == tab, r.size.y)
		b.pressed.connect(func() -> void:
			tab = i
			main.call("_ui_sound", "Sound" + char(92) + "UI_Panel_Vendor_Tab_Generic.snd")
			refresh())
		dialog.place(b, r)
		game_tabs.append(b)
	for c in goods_box.get_children():
		c.queue_free()
	var goods: Array = stock[tab]["goods"] if tab < stock.size() else []
	var inv: Object = main.get("inventory_panel")
	var gold := _purse()
	for i in goods.size():
		var item: Dictionary = goods[i]
		var cost := price(item)
		var cell := Control.new()
		cell.position = Vector2(i % 2, i / 2) * GOODS
		cell.size = GOODS
		cell.tooltip_text = String(main.call("item_text", item)) + "\n%s: %d" % [_money_word(), cost]
		var image := TextureRect.new()
		image.texture = inv.call("icon", item)
		image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		image.position = Vector2.ZERO
		image.size = Vector2(29, 58)
		image.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cell.add_child(image)
		var name: Label = dialog.call("_label", {58: "SansSerif", 59: 10, 61: 1, 62: 1, 114: 1})
		name.text = String(main.call("_item_name", item))
		name.add_theme_color_override("font_color", main.call("quality_colour", item))
		name.position = Vector2(37, 4)
		name.size = Vector2(95, 35)
		cell.add_child(name)
		var tag: Label = dialog.call("_label", {58: "SansSerif", 59: 10, 51: -1, 61: 3, 62: 2})
		tag.text = str(cost)
		if gold < cost:
			tag.add_theme_color_override("font_color", Color(0.9, 0.3, 0.25))
		tag.position = Vector2(37, 45)
		tag.size = Vector2(95, 10)
		cell.add_child(tag)
		cell.gui_input.connect(func(e: InputEvent) -> void:
			var mb := e as InputEventMouseButton
			if mb == null:
				return
			if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:  # held: a click buys, a drag places it
				inv.call("_grab", {"from": "shop", "item": item}, cell)
				cell.accept_event()
			elif not mb.pressed and mb.button_index == MOUSE_BUTTON_RIGHT:
				buy(item))
		goods_box.add_child(cell)
	goods_box.custom_minimum_size = Vector2(GOODS.x * 2, ceili(goods.size() / 2.0) * GOODS.y)
	dialog.set_text("gold_text", "%d" % gold)


func refresh() -> void:
	if not visible:
		return
	_sync_buyback()
	if _use_dialog():
		_refresh_dialog()
		return
	for c in tabs_row.get_children():
		c.queue_free()
	var g: Object = main.call("_native_game") if dressed else null
	for i in stock.size():
		var b := WindowArt.tab_button(g, String(stock[i]["name"]), _word(String(stock[i]["name"])), i == tab,
				143.0 * 0.85 * scale_now)
		b.pressed.connect(func() -> void:
			tab = i
			main.call("_ui_sound", "Sound" + char(92) + "UI_Panel_Vendor_Tab_Generic.snd")
			refresh())
		tabs_row.add_child(b)
	for c in grid.get_children():
		c.queue_free()
	var goods: Array = stock[tab]["goods"] if tab < stock.size() else []
	var inv: Object = main.get("inventory_panel")
	var gold := _purse()
	for i in goods.size():
		var item: Dictionary = goods[i]
		var cell: Panel = inv.call("_cell", Vector2(i % COLUMNS, i / COLUMNS) * CELL, Vector2(CELL, CELL))
		inv.call("_fill", cell, item)
		var cost := price(item)
		cell.tooltip_text += "\n%s: %d" % [_money_word(), cost]
		var tag := Label.new()
		tag.text = str(cost)
		tag.add_theme_font_size_override("font_size", 11)
		tag.add_theme_color_override("font_color", Color(0.95, 0.85, 0.4) if gold >= cost else Color(0.9, 0.3, 0.25))
		tag.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
		tag.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		tag.grow_vertical = Control.GROW_DIRECTION_BEGIN
		tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cell.add_child(tag)
		cell.gui_input.connect(func(e: InputEvent) -> void:
			var mb := e as InputEventMouseButton
			if mb == null:
				return
			if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:  # held: a click buys, a drag places it
				inv.call("_grab", {"from": "shop", "item": item}, cell)
				cell.accept_event()
			elif not mb.pressed and mb.button_index == MOUSE_BUTTON_RIGHT:
				buy(item))
		grid.add_child(cell)
	grid.custom_minimum_size.y = ceili(goods.size() / float(COLUMNS)) * CELL
	gold_label.text = "%s: %d" % [_money_word(), gold]


## Buys an item of the shown tab: false (and a word why) when the gold or the backpack's room is short.
## A vendor's item is marked vendor_bought (Is_Vendor_Bought); a special good leaves the vendor, a
## primary one stays; an item bought back leaves the buyback row (its whole stack).
func buy(item: Dictionary) -> bool:
	var cost := price(item)
	if _purse() < cost:
		note.text = _word("Not enough gold.") if paid_in == "gold" else "%s: %d / %d" % [_money_word(), _purse(), cost]
		main.call("warn", main.get("WARN_GOLD") if paid_in == "gold" else main.get("WARN_SHARDS"))
		return false
	var got := item
	var count := 1
	var back := _on_buyback()
	if paid_in == "shards":  # Kadala's mystery: what it is shows once bought
		got = main.call("reveal_mystery", item)
		if got.is_empty():
			return false
	elif back:
		count = _buyback_count(item)
	else:
		got = item.duplicate()
		got["vendor_bought"] = 1
	if not main.call("add_carried", got, count):
		note.text = _word("Not enough Inventory space to complete this operation.")
		return false
	last_bought = got
	if paid_in == "shards":
		main.call("achieve", 32, -1, {}, cost)
	else:
		main.call("achieve", 21, int(got.get("gbid", -1)), {"item": got}, count)
	if paid_in == "shards":
		main.set("blood_shards", _purse() - cost)
	else:
		main.set("gold", _purse() - cost)
		if back:
			var row: Array = main.get("buyback")
			for e: Dictionary in row:
				if e["item"] == item:
					row.erase(e)
					break
		elif (stock[tab].get("once", []) as Array).has(item):  # a special good: sold once until the reroll
			(stock[tab]["once"] as Array).erase(item)
			(stock[tab]["goods"] as Array).erase(item)
	main.call("shop_traded", got, -cost)
	note.text = "%s: -%d" % [String(main.call("_item_name", got)), cost]
	refresh()
	return true


## Sells a carried item (its whole place) to the vendor: its price to the gold, the item to the
## hero's buyback row.
func sell(item: Dictionary) -> int:
	var why := String(main.call("can_sell", item))
	if paid_in == "shards" or not why.is_empty():  # Kadala buys nothing
		note.text = "%s: %s" % [String(main.call("_item_name", item)), _word(why if not why.is_empty() else "Cannot sell this item")]
		return 0
	var count := 1
	count = int((main.call("carried_entry", item) as Dictionary).get("count", 1))
	var gain := int(main.call("sell_price", item, 1.0, count))
	main.call("_take_from_bag", item, true)
	main.set("gold", int(main.get("gold")) + gain)
	main.call("to_buyback", item, count)
	main.call("shop_traded", item, gain)
	if main.get("power_scripts") != null:
		main.power_scripts.call("hero_event", "OnItemSoldEffect", [-1.0])
	note.text = "%s: +%d" % [String(main.call("_item_name", item)), gain]
	refresh()
	return gain
