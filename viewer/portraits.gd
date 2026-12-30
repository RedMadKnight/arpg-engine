## The party's portraits at the left edge (Portraits.ui): the hero's own (party_portrait: its picture, the frame it
## wears, its life, its name and level) and the hired follower's under it (pet_portrait). The frame is an item's
## (ItemDefinition's portrait pictures: background, health bar, banner, frame): the one the hero chose
## (main.gd wear_cosmetic), else the highest of the paragon levels' own (Cosmetic_Portrait_Paragon_N).
## Ours: it stands lower than the file has it, under our menu button.
extends Node

const UiDialogLib := preload("res://viewer/ui_dialog.gd")
const NoticesLib := preload("res://viewer/notices.gd")
const PARTS := ["Background", "HealthBar", "Banner", "Frame"]  # as the row's four pictures
const PARAGON_FRAME := "Cosmetic_Portrait_Paragon_"
const TOP := 26.0  # ours, canvas units
const NEXT := 106.0  # ours: the follower's under it
const EVERY := 0.1

var main: Node
var tried := false
var hero_box: Control = null
var pet_box: Control = null
var shown_frame := -2
var shown_face := ""
var shown_pet: Node3D = null
var pictures := {}  # part -> TextureRect
var by_paragon: Array = []  # [level, row], ascending
var wait := 0.0


func _made() -> bool:
	if tried:
		return hero_box != null
	if UiDialogLib.game == null or main.hud == null or main.loot == null:
		return false
	tried = true
	hero_box = UiDialogLib.build("Portraits", "portraits.party_portrait", ["follower_stack", "text"])
	pet_box = UiDialogLib.build("Portraits", "portraits.pet_portrait", ["count_text"])
	if hero_box == null or pet_box == null:
		hero_box = null
		return false
	for box: Control in [hero_box, pet_box]:
		box.set_meta("no_tr", true)
		main.hud.add_child(box)
		main.hud.move_child(box, 0)
		NoticesLib._no_mouse(box)
		box.root_box.set_meta("anchor", "left")
		var top: Control = box.root_box.get_child(0)
		top.visible = true
		top.position = Vector2(8, TOP + (0.0 if box == hero_box else NEXT))
		box.call("_layout")
	for part: String in PARTS:
		pictures[part] = _picture(hero_box.node(part))
	pictures["face"] = _picture(hero_box.node("icon"))
	pictures["pet"] = _picture(pet_box.node("icon"))
	for row: Dictionary in (main.loot.get("by_name") as Dictionary).values():
		var name := String(row.get("name", ""))
		if name.begins_with(PARAGON_FRAME) and name.trim_prefix(PARAGON_FRAME).is_valid_int() and row.has("portrait"):
			by_paragon.append([int(name.trim_prefix(PARAGON_FRAME)), row])
	by_paragon.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	return true


static func _picture(at: Control) -> TextureRect:
	var t := TextureRect.new()
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_SCALE
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if at != null:
		at.add_child(t)
		t.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return t


## The row whose pictures the hero's portrait wears.
func frame_row(paragon: int) -> Dictionary:
	var own: Dictionary = (main.loot.get("by_gbid") as Dictionary).get(int((main.current_hero as Dictionary).get("frame", -1)), {})
	if own.has("portrait"):
		return own
	var best := {}
	for e: Array in by_paragon:
		if int(e[0]) <= paragon:
			best = e[1]
	return best


func _process(delta: float) -> void:
	wait -= delta
	if wait > 0.0:
		return
	wait = EVERY
	var hero: Node3D = main.walker if is_instance_valid(main.walker) else null
	var on: bool = hero != null and not (main.current_hero as Dictionary).is_empty() and _made() and not main.call("_screen_open")
	if hero_box == null:
		return
	hero_box.visible = on
	pet_box.visible = false
	if not on:
		return
	var paragon := int(main.paragon.level(main.call("hero_hardcore")))
	var row := frame_row(paragon)
	if int(row.get("gbid", -1)) != shown_frame:
		shown_frame = int(row.get("gbid", -1))
		var four: Array = row.get("portrait", [0, 0, 0, 0])
		for i in PARTS.size():
			pictures[PARTS[i]].texture = UiDialogLib.frame_of(int(four[i]))
	var face := String(hero.get_meta("actor", ""))
	if face != shown_face:
		shown_face = face
		pictures["face"].texture = main.talk.portrait_of.call(hero)
	hero_box.set_value("hpbar", float(main.life) / maxf(1.0, float(main.life_max)))
	hero_box.set_text("level", str(main.hero_level))
	hero_box.set_text("alt_level", str(paragon) if paragon > 0 else "")
	hero_box.show_node("ShadowDotAltLevel", paragon > 0)
	hero_box.show_node("HardcoreGlow", bool(main.call("hero_hardcore")))
	var who: Node3D = main.follower_piece if is_instance_valid(main.follower_piece) else null
	if who == null or not who.is_inside_tree():
		return
	pet_box.visible = true
	if who != shown_pet:
		shown_pet = who
		pictures["pet"].texture = main.talk.portrait_of.call(who)
		pet_box.set_text("text", String(main.call("_follower_name", main.follower_kind)))
	var top := float(main.call("_ally_life_top", who))
	pet_box.set_value("hpbar", 0.0 if who.get_meta("dead", false) else float(who.get_meta("ally_life", top)) / maxf(1.0, top))
