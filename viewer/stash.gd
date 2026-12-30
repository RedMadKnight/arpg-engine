## The town's stash (Player_Shared_Stash, gizmo Shared Stash): clicked, it opens at the left with
## the inventory at the right beside it. It is the account's, one per game mode (the account save's
## partitions: "normal" and "hardcore"), shared by the mode's heroes, and kept in user://stash.json
## beside the heroes folder (ours: the game keeps it in account.dat). Each partition holds its stash
## (Shared_Stash_Slots cells, its items) and the artisans' data (artisan.gd: levels, learned recipes,
## looks). The stash is one grid 7 wide of TABS tabs of COLUMNS x ROWS cells; only the first
## Shared_Stash_Slots cells counted row by row from tab 1's top left hold items, the rest are shown
## locked, and a tab is shown once it has an open cell. A new partition has START_SLOTS cells; each
## purchase with gold adds SLOTS_STEP (straight to the most when fewer than SLOTS_STEP would be left),
## its price by the cells owned (purchase_cost). Items are held and put as in the backpack
## (inventory.gd): a press picks one up, it goes where the button is let go (a stash cell, the
## backpack, a slot of the doll); a short click sends it to the backpack, a right click on a carried
## item sends that to the stash. It closes with Esc, its Close button, or when the hero walks away.
## The entries are saved as the hero's carried items are (gbid, affixes and seed, gems, count, place,
## the item's state). A file of the earlier form (one stash, {"tabs": [3 tabs]}, all 210 cells open)
## is read as the normal partition with OLD_SLOTS cells, and kept as stash.json.old when first
## written anew.
extends PanelContainer

const TABS := 5                # the console's most
const COLUMNS := 7
const ROWS := 10
const TAB_CELLS := COLUMNS * ROWS
const MAX_SLOTS := TABS * TAB_CELLS
const START_SLOTS := 20
const SLOTS_STEP := 20
const OLD_SLOTS := 3 * TAB_CELLS  # an earlier stash file's open cells (3 tabs, all open)
## The gold a purchase costs by the cells owned (the globals' nStashSlotsCost and nStashTabCost, these without): under
## 60 the stash slots cost, then a tab cost for each 40 cells (60-99, 100-139, ... 220 and more).
const SLOTS_COST := 10000
const TAB_COSTS := [50000, 100000, 200000, 300000, 400000]
const MODES := ["normal", "hardcore"]
const TOO_FAR := 30.0
const FILE := "stash.json"
const HeroesLib := preload("res://viewer/heroes.gd")

var main: Node = null
var chest: Node3D = null
var tabs: Array = []  # the shown partition's, per tab: [{"item", "x", "y", "tall", "count"}]
var parts := {}       # mode -> {"slots", "tabs", "crafters"} (and any other key kept as read)
var mode := "normal"
var migrated := false  # read from a file of the earlier form
var buy_button: Button = null
var tab := 0
var title: Label
var tabs_row: HBoxContainer
var grid: Control
var note: Label
var close_button: Button
var loaded := false
var file_override := ""  # another file (the probes' own)
var dialog: Control = null  # the game's stash window (Stash.ui), once the game is open
var window: Control = self  # what counts as the window
var cell_px := 40.0         # one cell: the backpack's, or the game grid's on its window
const UiDialogLib := preload("res://viewer/ui_dialog.gd")
const TAB_FRAMES := "UI:Tab_Stash0%d_%s"
const DIALOG_SKIP := ["tabs", "tab_highlight", "stash_pages", "button_purchase", "IconPicker",
		"NewStashSlot_Tab_1", "NewStashSlot_Tab_2", "NewStashSlot_Tab_3"]


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	offset_right = COLUMNS * _cell_px() + 60
	offset_top = 40
	offset_bottom = -150
	var box := VBoxContainer.new()
	add_child(box)
	title = Label.new()
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color(0.94, 0.78, 0.48))
	box.add_child(title)
	tabs_row = HBoxContainer.new()
	box.add_child(tabs_row)
	grid = Control.new()
	grid.custom_minimum_size = Vector2(COLUMNS, ROWS) * _cell_px()
	box.add_child(grid)
	note = Label.new()
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_font_size_override("font_size", 13)
	box.add_child(note)
	buy_button = Button.new()
	buy_button.pressed.connect(buy_slots)
	box.add_child(buy_button)
	close_button = Button.new()
	close_button.text = "Close"
	close_button.pressed.connect(close_stash)
	box.add_child(close_button)


func _cell_px() -> float:
	return cell_px  # the backpack's cell (inventory.gd CELL), or the game grid's


## The game's stash window in place of ours: its title, its tabs (those with an open cell), our cells
## on its grid of 7 by 10 (button_stash) and our purchase button under it.
func _use_dialog() -> bool:
	if dialog != null:
		return true
	if UiDialogLib.game == null:
		return false
	dialog = UiDialogLib.build("Stash", "", DIALOG_SKIP)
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
	dialog.on("button_exit", close_stash)
	var r: Rect2 = dialog.call("canvas_rect", "button_stash")
	(grid.get_parent() as Node).remove_child(grid)
	dialog.place(grid, r)
	cell_px = r.size.x / COLUMNS
	var stash_button: Control = dialog.node("button_stash")
	if stash_button != null:
		stash_button.mouse_filter = Control.MOUSE_FILTER_IGNORE
	(buy_button.get_parent() as Node).remove_child(buy_button)  # under the grid (ours: the game's purchase button is left out)
	dialog.place(buy_button, Rect2(r.position.x, r.end.y + 4, r.size.x, 24))
	for i in TABS:
		var t: Control = dialog.node("tab_%d" % (i + 1))
		if t == null:
			continue
		t.mouse_filter = Control.MOUSE_FILTER_STOP
		var n := i
		t.gui_input.connect(func(e: InputEvent) -> void:
			var mb := e as InputEventMouseButton
			if mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
				tab = n
				refresh())
	return true


func _word(english: String) -> String:
	var words: RefCounted = main.get("words") if main != null else null
	return String(words.call("text", english)) if words != null else english


func open_stash(who: Node3D) -> void:
	load_stash()
	use_mode(bool((main.get("current_hero") as Dictionary).get("hardcore", false)))
	chest = who
	title.text = _word("Stash")
	close_button.text = _word("Close")
	note.text = ""
	visible = true
	refresh()


func close_stash() -> void:
	if not visible:
		return
	visible = false
	chest = null
	save_stash()


func _process(_delta: float) -> void:
	if not visible or main == null:
		return
	var hero: Node3D = main.get("walker")
	if chest == null or not is_instance_valid(chest) or hero == null or not is_instance_valid(hero) \
			or Vector2(hero.position.x - chest.position.x, hero.position.y - chest.position.y).length() > TOO_FAR:
		close_stash()


func refresh() -> void:
	if not visible:
		return
	var game := _use_dialog()
	tab = mini(tab, tabs_open() - 1)
	if game:
		dialog.set_text("title", _word("Stash"))
		for i in TABS:
			var t := dialog.node("tab_%d" % (i + 1)) as TextureRect
			if t != null:
				t.visible = i < tabs_open()
				t.texture = UiDialogLib.frame(TAB_FRAMES % [mini(i + 1, 3), "Selected" if i == tab else "Unselected"])
	var next := next_slots()
	buy_button.visible = next > slots()
	buy_button.text = "+%d  (%d %s)" % [next - slots(), _cost(), _word("Gold")]
	buy_button.disabled = int(main.get("gold")) < _cost()
	for c in tabs_row.get_children():
		c.queue_free()
	for i in (0 if game else tabs_open()):
		var b := Button.new()
		b.text = "%s %d" % [_word("Stash"), i + 1]
		b.toggle_mode = true
		b.button_pressed = i == tab
		b.pressed.connect(func() -> void:
			tab = i
			refresh())
		tabs_row.add_child(b)
	for c in grid.get_children():
		c.queue_free()
	var inv: Object = main.get("inventory_panel")
	var px := _cell_px()
	for x in COLUMNS:
		for y in ROWS:
			var empty: Panel = inv.call("_cell", Vector2(x, y) * px, Vector2(px, px), game)
			if game:  # on the game's grid: only a faint line round each cell (ours)
				var st := empty.get_theme_stylebox("panel") as StyleBoxFlat
				if st != null:
					st.border_color = Color(0.32, 0.24, 0.15, 0.45)
			if not cell_open(tab, Vector2i(x, y)):  # a locked cell (not yet bought)
				empty.modulate = Color(0.25, 0.25, 0.25, 0.9)
			grid.add_child(empty)
	for e: Dictionary in tabs[tab]:
		var cell: Panel = inv.call("_cell", Vector2(int(e["x"]), int(e["y"])) * px, Vector2(px, px * (2 if bool(e["tall"]) else 1)))
		inv.call("_fill", cell, e["item"])
		if int(e.get("count", 1)) > 1:
			var n := Label.new()
			n.text = str(int(e["count"]))
			n.add_theme_font_size_override("font_size", 12)
			n.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
			n.grow_horizontal = Control.GROW_DIRECTION_BEGIN
			n.grow_vertical = Control.GROW_DIRECTION_BEGIN
			n.mouse_filter = Control.MOUSE_FILTER_IGNORE
			cell.add_child(n)
		var entry := e
		cell.gui_input.connect(func(ev: InputEvent) -> void:
			var mb := ev as InputEventMouseButton
			if mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
				inv.call("_grab", {"from": "stash", "entry": entry, "item": entry["item"]}, cell)
				accept_event())
		grid.add_child(cell)


## The stash cell under the viewport point `at`, or (-1, -1) when it is not over the stash's cells.
func cell_at(at: Vector2) -> Vector2i:
	if not visible:
		return Vector2i(-1, -1)
	var p := grid.get_global_transform_with_canvas().affine_inverse() * at
	var c := Vector2i(floori(p.x / _cell_px()), floori(p.y / _cell_px()))
	if c.x < 0 or c.y < 0 or c.x >= COLUMNS or c.y >= ROWS:
		return Vector2i(-1, -1)
	return c


func _cells(e: Dictionary) -> Array:
	return [Vector2i(int(e["x"]), int(e["y"]))] + ([Vector2i(int(e["x"]), int(e["y"]) + 1)] if bool(e["tall"]) else [])


## The entries of the shown tab lying on the cells an item (`tall` or not) would take at `c`,
## leaving out `self_entry`.
func _in_way(c: Vector2i, tall: bool, self_entry: Dictionary) -> Array:
	var want: Array = [c] + ([c + Vector2i(0, 1)] if tall else [])
	return (tabs[tab] as Array).filter(func(e: Dictionary) -> bool:
		return e != self_entry and _cells(e).any(func(x: Vector2i) -> bool: return x in want))


func _fits(c: Vector2i, tall: bool) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < COLUMNS and c.y + (1 if tall else 0) < ROWS and cell_open(tab, c) \
			and (not tall or cell_open(tab, c + Vector2i(0, 1)))


## Whether cell `c` of tab `t` is one of the Shared_Stash_Slots cells (index row x 7 + column over
## the whole grid, tab after tab).
func cell_open(t: int, c: Vector2i) -> bool:
	return (t * ROWS + c.y) * COLUMNS + c.x < slots()


func slots() -> int:
	return int((parts.get(mode, {}) as Dictionary).get("slots", START_SLOTS))


## The tabs shown: each with at least one open cell.
func tabs_open() -> int:
	return clampi(ceili(float(slots()) / TAB_CELLS), 1, TABS)


## The cells after the next purchase: SLOTS_STEP more, the most when fewer than SLOTS_STEP would be left.
static func slots_after(owned: int) -> int:
	var next := owned + SLOTS_STEP
	return MAX_SLOTS if MAX_SLOTS - next < SLOTS_STEP else mini(next, MAX_SLOTS)


func next_slots() -> int:
	return slots_after(slots()) if slots() < MAX_SLOTS else slots()


## The gold the next purchase costs with `owned` cells: under 60 SLOTS_COST, then TAB_COSTS by 40.
static func purchase_cost(owned: int, globals := {}) -> int:
	if owned < 60:
		return int(globals.get("stash_slots_cost", SLOTS_COST))
	var i := clampi((owned - 60) / 40, 0, TAB_COSTS.size() - 1)
	return int(globals.get("stash_tab_cost_%d" % i, TAB_COSTS[i]))


func _cost() -> int:
	return purchase_cost(slots(), main.call("game_globals"))


## Buys cells with gold (taken first; nothing when the hero cannot pay).
func buy_slots() -> bool:
	var cost := _cost()
	if slots() >= MAX_SLOTS or int(main.get("gold")) < cost:
		note.text = _word("Not enough gold.")
		main.call("warn", main.get("WARN_GOLD"))
		return false
	main.set("gold", int(main.get("gold")) - cost)
	parts[mode]["slots"] = next_slots()
	save_stash()
	main.call("achieve", 19)
	main.call("_save_hero")
	main.call("artisan_done")  # the gold shown again
	refresh()
	return true


## The first free place in the shown tab, else (when `any_tab`) the first tab with one (made the shown
## tab): row by row, as the game places items.
func _first_free(tall: bool, any_tab := false) -> Vector2i:
	var shown := tab
	for t in ([tab] + range(tabs_open()) if any_tab else [tab]):
		tab = t
		for y in ROWS:
			for x in COLUMNS:
				var c := Vector2i(x, y)
				if _fits(c, tall) and _in_way(c, tall, {}).is_empty():
					return c
	tab = shown
	return Vector2i(-1, -1)


## Puts a carried item (the whole place: a stack with its count) into the shown tab at `c`, or the
## first free cell when `c` is taken or (-1, -1). False when the tab is full.
func put(item: Dictionary, c := Vector2i(-1, -1)) -> bool:
	if main.get("loot") != null and main.get("loot").call("is_quest", item):
		note.text = "%s: %s" % [String(main.call("_item_name", item)), _word("Quest Items")]
		return false
	var count := 1
	var tall: bool = main.get("inventory_panel").call("is_tall", item)
	var held: Dictionary = main.call("carried_entry", item)
	if not held.is_empty():
		count = int(held.get("count", 1))
		tall = bool(held["tall"])
	if not _fits(c, tall) or not _in_way(c, tall, {}).is_empty():
		c = _first_free(tall, true)
	if c.x < 0:
		note.text = _word("Not enough Inventory space to complete this operation.")
		return false
	main.call("_take_from_bag", item, true)
	(tabs[tab] as Array).append({"item": item, "x": c.x, "y": c.y, "tall": tall, "count": count})
	save_stash()
	refresh()
	return true


## An item a script gives (main.gd give_to_stash): into the first free cell of any tab; false when full.
func give(item: Dictionary) -> bool:
	var tall: bool = main.get("inventory_panel").call("is_tall", item)
	var c := _first_free(tall, true)
	if c.x < 0:
		return false
	(tabs[tab] as Array).append({"item": item, "x": c.x, "y": c.y, "tall": tall, "count": 1})
	save_stash()
	refresh()
	return true


## Moves a stash entry within the shown tab to `c`: onto one other entry they swap places when it
## fits where the moved one was.
func move(entry: Dictionary, c: Vector2i) -> bool:
	var tall := bool(entry["tall"])
	if not _fits(c, tall):
		return false
	var way := _in_way(c, tall, entry)
	if way.size() > 1:
		return false
	var old := Vector2i(int(entry["x"]), int(entry["y"]))
	entry["x"] = c.x
	entry["y"] = c.y
	if way.size() == 1:
		var other: Dictionary = way[0]
		if not _fits(old, bool(other["tall"])):
			entry["x"] = old.x
			entry["y"] = old.y
			return false
		other["x"] = old.x
		other["y"] = old.y
		for e: Dictionary in tabs[tab]:  # undo when the swap overlaps a third entry
			if e != entry and e != other and (_cells(e).any(func(x: Vector2i) -> bool: return x in _cells(other))):
				other["x"] = c.x
				other["y"] = c.y
				entry["x"] = old.x
				entry["y"] = old.y
				return false
	save_stash()
	refresh()
	return true


## Takes a stash entry into the backpack (at a backpack cell when `at` is one): false when the
## backpack has no room.
func take(entry: Dictionary, at := Vector2i(-1, -1)) -> bool:
	if not (tabs[tab] as Array).any(func(e: Dictionary) -> bool: return is_same(e, entry)):
		return false  # taken already (the armoury's set)
	if not main.call("add_carried", entry["item"], int(entry.get("count", 1))):
		note.text = _word("Not enough Inventory space to complete this operation.")
		return false
	tabs[tab] = (tabs[tab] as Array).filter(func(e: Dictionary) -> bool: return not is_same(e, entry))
	if at.x >= 0:
		main.call("move_carried", entry["item"], at.x, at.y)
	save_stash()
	refresh()
	return true


func _path() -> String:
	return file_override if not file_override.is_empty() else HeroesLib.dir.get_base_dir().path_join(FILE)


## The shown partition: the normal or the hardcore one (made when missing).
func use_mode(hardcore: bool) -> void:
	load_stash()
	mode = "hardcore" if hardcore else "normal"
	tabs = partition(hardcore)["tabs"]


## A game mode's partition of the account: {"slots", "tabs", "crafters", ...}.
func partition(hardcore: bool) -> Dictionary:
	load_stash()
	var key := "hardcore" if hardcore else "normal"
	if not parts.has(key):
		parts[key] = _new_partition(START_SLOTS)
	return parts[key]


static func _new_partition(open_cells: int) -> Dictionary:
	var empty: Array = []
	for i in TABS:
		empty.append([])
	return {"slots": open_cells, "tabs": empty, "crafters": {}}


## Saved entries (gbid, place, count, affixes, seed, gems, state) as stash entries.
func _read_tabs(saved: Array) -> Array:
	var out: Array = []
	for i in TABS:
		out.append([])
	for i in mini(saved.size(), TABS):
		if not saved[i] is Array:
			continue
		for s: Variant in saved[i]:
			if not s is Dictionary:
				continue
			var item: Dictionary = main.call("_saved_item", s)
			if item.is_empty():
				continue
			(out[i] as Array).append({"item": item, "x": int(s.get("x", 0)), "y": int(s.get("y", 0)),
					"tall": bool(s.get("tall", false)) and main.get("inventory_panel").call("is_tall", item),
					"count": maxi(1, int(s.get("count", 1)))})
	return out


func load_stash() -> void:
	if loaded or main == null:
		return
	loaded = true
	parts = {}
	var f := FileAccess.open(_path(), FileAccess.READ)
	var data: Variant = JSON.parse_string(f.get_as_text()) if f != null else null
	if data is Dictionary and (data as Dictionary).has("tabs") and not (data as Dictionary).has("normal"):
		migrated = true  # the earlier form: one stash, 3 tabs all open
		parts["normal"] = _new_partition(OLD_SLOTS)
		parts["normal"]["tabs"] = _read_tabs((data as Dictionary).get("tabs", []))
	elif data is Dictionary:
		for key: String in MODES:
			var p: Variant = (data as Dictionary).get(key)
			if not p is Dictionary:
				continue
			var part: Dictionary = (p as Dictionary).duplicate()
			part["slots"] = clampi(int(part.get("slots", START_SLOTS)), START_SLOTS, MAX_SLOTS)
			part["tabs"] = _read_tabs(part.get("tabs", []) if part.get("tabs") is Array else [])
			if not part.get("crafters") is Dictionary:
				part["crafters"] = {}
			parts[key] = part
	tabs = partition(mode == "hardcore")["tabs"]


static func _saved_entry(e: Dictionary, state_keys: Array) -> Dictionary:
	var item: Dictionary = e["item"]
	var s := {"gbid": int(item.get("gbid", 0)), "x": e["x"], "y": e["y"], "tall": e["tall"]}
	if int(e.get("count", 1)) > 1:
		s["count"] = int(e["count"])
	if item.has("affixes"):
		s["affixes"] = item["affixes"]
		s["seed"] = int(item.get("seed", 0))
	if item.has("gems"):
		s["gems"] = item["gems"]
	for k: String in state_keys:  # the artisans' work on it, its wear (main.gd ITEM_STATE_KEYS)
		if item.has(k):
			s[k] = int(item[k])
	return s


func save_stash() -> void:
	if not loaded or main == null:
		return
	var keys: Array = main.get("ITEM_STATE_KEYS")
	var out := {"version": 2}
	for key: String in parts:
		var part: Dictionary = (parts[key] as Dictionary).duplicate()
		part["tabs"] = (parts[key]["tabs"] as Array).map(func(t: Array) -> Array:
			return t.map(func(e: Dictionary) -> Dictionary: return _saved_entry(e, keys)))
		out[key] = part
	if migrated and FileAccess.file_exists(_path()) and not FileAccess.file_exists(_path() + ".old"):
		DirAccess.copy_absolute(ProjectSettings.globalize_path(_path()), ProjectSettings.globalize_path(_path() + ".old"))  # the earlier form kept once
	migrated = false
	var f := FileAccess.open(_path(), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(out, "\t"))
