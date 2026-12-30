## The armoury in town (EquipmentManager.ui, opened at its stand, Actor\EquipmentManagerTest): five sets of what the
## hero wears, its skills with their runes, its passive skills and Kanai's Cube's powers, each saved by one button and
## put on again by the other (main.gd loadout_saved, loadout_worn); the eye shows the set's details page. Ours: the
## set's items listed by name where the game stands the hero's model, the tabs' pictures (the file names some it has not), and the legendary potion's place left empty.
extends "res://viewer/game_window.gd"

const WindowArt := preload("res://viewer/window_art.gd")
const SETS := 5
const REACH := 14.0  # game units from its stand at which it closes (ours)
## The details page's places by body slot.
const PLACES := {1: "button_head", 2: "button_torso", 3: "button_armright", 4: "button_armleft", 5: "button_hands",
		6: "button_waist", 7: "button_feet", 8: "button_shoulders", 9: "button_legs", 10: "button_bracers",
		11: "button_fingerright", 12: "button_fingerleft", 13: "button_neck"}
const CUBE := ["weapon", "armor", "jewelry"]
const SAVE_AT := Rect2(29, 550, 147, 28)
const USE_AT := Rect2(177, 550, 147, 28)
const GOLD := Color(0.906, 0.906, 0.62)

var main: Node
var dialog: Control
var stand: Node3D
var chosen := 0
var details := false


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func open_armory(piece: Node3D) -> bool:
	if dialog == null:
		if UiDialogLib.game == null:
			return false
		dialog = UiDialogLib.build("EquipmentManager")
		if dialog == null:
			return false
		add_child(dialog)
		for n: String in ["equipmentmanager_mainpage", "details"]:
			var ground: Control = dialog.node(n)
			if ground != null:
				ground.mouse_filter = Control.MOUSE_FILTER_STOP  # clicks on the window stay off the world
		for n: String in ["tab_picker", "tab_highlight", "click_eater", "hotbar", "traits"]:
			dialog.show_node(n, false)
		for i in SETS:
			dialog.show_node("tab_%d" % i, false)
		dialog.on("button_exit", close)
		dialog.on("toggle_details", _turn_details)
		dialog.on("closebutton", _turn_details)
		dialog.on("largeclose", _turn_details)
	stand = piece
	details = false
	visible = true
	refresh()
	return true


func close() -> void:
	visible = false
	stand = null
	_clear()


func _turn_details() -> void:
	details = not details
	refresh()


func _process(_delta: float) -> void:
	if not visible:
		return
	var hero: Node3D = main.get("walker")
	if stand == null or not is_instance_valid(stand) or hero == null or not is_instance_valid(hero) \
			or Vector2(hero.position.x - stand.position.x, hero.position.y - stand.position.y).length() > REACH:
		close()


func refresh() -> void:
	if dialog == null or not visible:
		return
	_clear()
	var set_now: Dictionary = main.call("loadout", chosen)
	var name := UiDialogLib.text_of_key("Hero:EquipmentManager_DefaultGearSetName").replace("{s1}", str(chosen + 1))
	dialog.set_text("loadout_name", name)
	dialog.show_node("loadout_notdefined", set_now.is_empty())
	dialog.show_node("toggle_details", not set_now.is_empty())
	dialog.show_node("details", details and not set_now.is_empty())
	for i in SETS:
		var tab := WindowArt.tab_button(main.call("_native_game"), "Set %d" % (i + 1), "", i == chosen, 86.0)
		tab.tooltip_text = UiDialogLib.text_of_key("Hero:EquipmentManager_DefaultGearSetName").replace("{s1}", str(i + 1))
		tab.pressed.connect(func() -> void:
			chosen = i
			refresh())
		_put(dialog, tab, dialog.canvas_rect("tab_%d" % i))
	_press(dialog, SAVE_AT, func() -> void:
		main.call("loadout_saved", chosen)
		refresh())
	if set_now.is_empty():
		return
	_press(dialog, USE_AT, func() -> void:
		main.call("loadout_worn", chosen)
		refresh())
	var items: Dictionary = main.call("loadout_items", chosen)
	var y := 212.0
	for slot: int in PLACES:
		if not (set_now["equipped"] as Dictionary).has(str(slot)):
			continue
		var it: Dictionary = items.get(slot, {})
		var row: Dictionary = it if not it.is_empty() else main.call("loadout_row", chosen, slot)
		_line(dialog, String(main.call("_item_name", row)), Rect2(52, y, 246, 18), 11,
				main.call("quality_colour", row) if not it.is_empty() else Color(0.55, 0.3, 0.25), HORIZONTAL_ALIGNMENT_LEFT)
		y += 20.0
	_skills(set_now, Vector2(52, 482), 34.0)
	if details:
		var before := made.size()
		_details(set_now, items, name)
		var page: Control = dialog.node("details")  # (it stands on another side of the screen than the window)
		for c: Control in made.slice(before):
			c.reparent(page, false)
			c.position -= dialog.canvas_rect("details").position


func _skills(set_now: Dictionary, at: Vector2, side: float) -> void:
	for i in (set_now["skills"] as Array).size():
		_skill(String(set_now["skills"][i]), Rect2(at + Vector2(i * (side + 4.0), 0), Vector2(side, side)))


func _skill(power: String, rect: Rect2) -> void:
	if power.is_empty():
		return
	_picture(dialog, main.call("skill_icon", power), rect)
	_press(dialog, rect, func() -> void: pass, String(main.call("_skill_name", power)))


func _details(set_now: Dictionary, items: Dictionary, name: String) -> void:
	var inv: Object = main.get("inventory_panel")
	dialog.set_text("details_loadout_name", name)
	for slot: int in PLACES:
		if not (set_now["equipped"] as Dictionary).has(str(slot)):
			continue
		var it: Dictionary = items.get(slot, {})
		var row: Dictionary = it if not it.is_empty() else main.call("loadout_row", chosen, slot)
		var at: Rect2 = dialog.canvas_rect(PLACES[slot])
		_picture(dialog, inv.call("icon", row), at, it.is_empty())
		_press(dialog, at, func() -> void: pass, String(main.call("item_text", row)))
	_skills(set_now, dialog.canvas_rect("hotbar").position, 38.0)
	for i in (set_now["passives"] as Array).size():
		_skill(String(set_now["passives"][i]), Rect2(dialog.canvas_rect("traits").position + Vector2(i * 42.0, 0), Vector2(38, 38)))
	var by: Dictionary = main.get("loot").get("by_gbid")
	for i in CUBE.size():
		var gbid := int((set_now["cube"] as Array)[i]) if i < (set_now["cube"] as Array).size() else -1
		dialog.show_node(CUBE[i], by.has(gbid))
		dialog.show_node(CUBE[i] + "_empty", not by.has(gbid))
		if by.has(gbid):
			var at: Rect2 = dialog.canvas_rect(CUBE[i])
			_picture(dialog, inv.call("icon", by[gbid]), at.grow_individual(-7, -10, -7, -8))
			_press(dialog, at, func() -> void: pass, String(main.call("_item_name", by[gbid])))
