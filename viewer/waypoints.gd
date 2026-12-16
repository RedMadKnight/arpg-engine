## The waypoint menu: the places the hero can travel to, act by act, in the game's own words (the
## level areas' names in LevelAreaNames, "Choose Destination" in ConsoleWaypoint, the acts' names in
## WaypointMap). The places are the acts' waypoint lists (D3Game.act_info "waypoints", the campaign's:
## flag 1); main.gd says which ones the hero has reached and travels on a choice.
##
## A place the hero has not reached is left out, unless main.gd's `waypoints_all` (the developer
## tools' switch) lets every one be chosen. The place the hero stands at is shown, not clickable. In
## the campaign only the hero's act's places are shown (`only_act`; the game builds the list from the
## current act only).
extends PanelContainer

signal chosen(place: Dictionary)  # {"act", "area", "world", "label"}

const ACTS := ["Act\\A1.act", "Act\\A2.act", "Act\\A3.act", "Act\\A4.act", "Act\\A5.act"]
const ACT_WORDS := ["Act I", "Act II", "Act III", "Act IV", "Act V"]
const CAMPAIGN := 1  # the waypoint flag of the campaign (2: adventure mode; 3: both)

var main: Node = null
var places: Array = []      # every campaign waypoint of the acts, in act order, read once
var area_names := {}        # level area hash33 -> its name in the locale
var words := {}             # English -> the locale's word (title, acts)
var locale := ""
var list: VBoxContainer
var title: Label
var dialog: Control = null   # the game's waypoint window (WaypointDialog.ui), once the game is open
var act_shown := -1          # the act whose tab is open on it
var notes := {}              # act -> [[a line under its places, lit]] (main.gd: Adventure Mode's bounties)
var last_open: Array = []    # open()'s arguments, to show another act's tab
var only_act := -1           # the campaign: the only act whose waypoints can be chosen (-1: any; main.gd)
const UiDialogLib := preload("res://viewer/ui_dialog.gd")
const TAB_FRAMES := "UI:Tab_Waypoint_Act%d_%s"
# the file's entry button is a magenta stand-in ("Waypoint_Btn_TEMP"): drawn by its lightness in the
# window's brown and gold (ours)
const TEMP_TINT := """
shader_type canvas_item;
void fragment() {
	vec4 c = texture(TEXTURE, UV);
	float l = dot(c.rgb, vec3(0.3, 0.4, 0.3));
	COLOR = vec4(vec3(0.55, 0.42, 0.26) * l * 1.6, c.a) * COLOR;
}
"""
static var temp_tint: ShaderMaterial = null


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(380, 0)
	set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	grow_horizontal = Control.GROW_DIRECTION_BOTH  # kept in the middle of the screen as it grows
	grow_vertical = Control.GROW_DIRECTION_BOTH
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.06, 0.045, 0.035, 0.95)
	s.border_color = Color(0.45, 0.33, 0.18)
	s.set_border_width_all(2)
	s.set_content_margin_all(14)
	add_theme_stylebox_override("panel", s)
	var box := VBoxContainer.new()
	add_child(box)
	title = Label.new()
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color(0.94, 0.78, 0.48))
	box.add_child(title)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(360, 460)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	list = VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	var close := Button.new()
	close.text = "✕"
	close.pressed.connect(func() -> void: visible = false)
	box.add_child(close)


## The campaign's waypoints of every act: {"act" (0..4), "area", "world", "label"}; read once.
static func read_places(g: Object) -> Array:
	var out: Array = []
	for i in ACTS.size():
		if not bool(g.call("has", ACTS[i])):
			continue
		for w: Dictionary in (g.call("act_info", ACTS[i]) as Dictionary).get("waypoints", []):
			if int(w["flags"]) & CAMPAIGN and not String(w["world"]).is_empty():
				out.append({"act": i, "area": String(w["area"]), "world": String(w["world"]),
						"label": int(w["label"])})
	return out


## A level area's name in the locale ("A1_trDun_Level01" -> "Cathedral Level 1"), else its file name.
func area_name(area: String) -> String:
	var stem := area.get_file().get_basename()
	if area_names.is_empty() and main != null and main.call("_native_game") != null:
		_read_words(main.call("_native_game"), String(main.get("name_locale")))
	var key: int = ClassDB.class_call_static("D3Game", "hash33", stem)
	return String(area_names.get(key, stem))


func _read_words(g: Object, wanted: String) -> void:
	locale = wanted
	area_names = _list(g, "LevelAreaNames", wanted)
	words = {}
	var en := _list(g, "ConsoleWaypoint", "enUS")
	var here := _list(g, "ConsoleWaypoint", wanted)
	for k in en:
		words[String(en[k])] = String(here.get(k, en[k]))
	en = _list(g, "WaypointMap", "enUS")
	here = _list(g, "WaypointMap", wanted)
	for k in en:
		if not words.has(String(en[k])):
			words[String(en[k])] = String(here.get(k, en[k]))


static func _list(g: Object, name: String, wanted: String) -> Dictionary:
	for code: String in [wanted, "enUS"]:
		var path := "StringList" + char(92) + name + ".stl|" + code
		if bool(g.call("has", path)):
			return g.call("string_list", path)
	return {}


func word(english: String) -> String:
	return String(words.get(english, english))


## The game's waypoint window in place of ours: its act tabs, and our places as its entries (its
## button and text) in its list's place. Without the game, our own window.
func _use_dialog() -> bool:
	if dialog != null:
		return true
	if UiDialogLib.game == null:
		return false
	dialog = UiDialogLib.build("WaypointDialog", "", ["tab_objectives", "ResetWorld", "scrollbar", "tabs"])
	if dialog == null:
		return false
	add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	custom_minimum_size = Vector2.ZERO
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	(get_child(0) as Control).visible = false
	add_child(dialog)
	dialog.node("waypoints_dialog_mainPage").mouse_filter = Control.MOUSE_FILTER_STOP
	dialog.on("button_exit", func() -> void: visible = false)
	for i in ACTS.size():
		var tab: Control = dialog.node("tab_act%d" % (i + 1))
		if tab == null:
			continue
		tab.mouse_filter = Control.MOUSE_FILTER_STOP
		var n := i
		tab.gui_input.connect(func(e: InputEvent) -> void:
			if e is InputEventMouseButton and (e as InputEventMouseButton).pressed:
				if only_act >= 0 and n != only_act:
					return  # another act's tab: not choosable in the campaign
				act_shown = n
				callv("open", last_open))
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	list.get_parent().remove_child(list)
	scroll.add_child(list)
	list.add_theme_constant_override("separation", 0)
	dialog.place(scroll, dialog.call("canvas_rect", "tree"))
	return true


## One place as the game's waypoint entry: its button (three states) with the place's name.
func _entry(text: String, here: bool, known: bool) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 0)
	if here:  # "Current location" over the hero's own
		var where: Label = dialog.call("_label", {58: "ExocetLight", 59: 11, 51: -16711936, 61: 1, 62: 2, 64: 1,
				65: "H2OLayout:CurrentLocation"})
		where.custom_minimum_size = Vector2(264, 14)
		box.add_child(where)
	var b := TextureButton.new()
	b.ignore_texture_size = true
	b.stretch_mode = TextureButton.STRETCH_SCALE
	b.custom_minimum_size = Vector2(249, 38)
	b.texture_normal = UiDialogLib.frame("UI:Waypoint_Btn_TEMP_Normal")
	b.texture_hover = UiDialogLib.frame("UI:Waypoint_Btn_TEMP_Mouseover")
	b.texture_pressed = UiDialogLib.frame("UI:Waypoint_Btn_TEMP_Pushed")
	b.texture_disabled = b.texture_pressed
	if temp_tint == null:
		temp_tint = ShaderMaterial.new()
		temp_tint.shader = Shader.new()
		temp_tint.shader.code = TEMP_TINT
	b.material = temp_tint
	var row := MarginContainer.new()
	row.add_theme_constant_override("margin_left", 15)
	row.add_child(b)
	var name: Label = dialog.call("_label", {58: "Serif", 59: 10, 51: -1, 61: 1, 62: 6})
	name.text = text
	name.position = Vector2(27, 13)
	name.size = Vector2(195, 11)
	b.add_child(name)
	if not known:
		b.modulate = Color(0.75, 0.75, 0.9)  # not reached: open through the developer tools only
	box.add_child(row)
	box.set_meta("button", b)
	return box


## Opens the menu: the reached places (every one with `all`), `here` (an area) marked as the hero's.
func open(g: Object, wanted_locale: String, reached: Array, all: bool, here: String) -> void:
	last_open = [g, wanted_locale, reached, all, here]
	if places.is_empty():
		places = read_places(g)
	if locale != wanted_locale or area_names.is_empty():
		_read_words(g, wanted_locale)
	if _use_dialog():
		_open_dialog(reached, all, here)
		return
	title.text = word("Choose Destination")
	for c in list.get_children():
		c.queue_free()
	var act := -1
	var shown := 0
	for p: Dictionary in places:
		var known := reached.has(p["area"])
		if (not known and not all) or (only_act >= 0 and int(p["act"]) != only_act):
			continue
		if int(p["act"]) != act:
			act = int(p["act"])
			var head := Label.new()
			head.text = word(ACT_WORDS[act])
			head.add_theme_color_override("font_color", Color(0.8, 0.62, 0.35))
			head.add_theme_font_size_override("font_size", 18)
			list.add_child(head)
		var b := Button.new()
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.text = "   " + area_name(p["area"])
		if p["area"] == here:
			b.text += "  ◆"
			b.disabled = true
		elif not known:
			b.modulate = Color(0.75, 0.75, 0.9)  # not reached: open through the developer tools only
		var place: Dictionary = p
		b.pressed.connect(func() -> void:
			visible = false
			chosen.emit(place))
		list.add_child(b)
		shown += 1
	if shown == 0:
		var none := Label.new()
		none.text = "—"
		list.add_child(none)
	visible = true


## The game's window: the act tab chosen (else the hero's act), its places as entries.
func _open_dialog(reached: Array, all: bool, here: String) -> void:
	for c in list.get_children():
		c.queue_free()
	if act_shown < 0:
		act_shown = 0
		for p: Dictionary in places:
			if p["area"] == here:
				act_shown = int(p["act"])
	if only_act >= 0:
		act_shown = only_act
	for i in ACTS.size():
		var tab := dialog.node("tab_act%d" % (i + 1)) as TextureRect
		if tab != null:
			tab.texture = UiDialogLib.frame(TAB_FRAMES % [i + 1, "Selected" if i == act_shown else "Unselected"])
	for p: Dictionary in places:
		var known := reached.has(p["area"])
		if int(p["act"]) != act_shown or (not known and not all):
			continue
		var entry := _entry(area_name(p["area"]), p["area"] == here, known)
		var b: TextureButton = entry.get_meta("button")
		b.disabled = p["area"] == here
		var place: Dictionary = p
		b.pressed.connect(func() -> void:
			visible = false
			act_shown = -1
			chosen.emit(place))
		list.add_child(entry)
	for line: Array in notes.get(act_shown, []):  # Adventure Mode: the act's bounties, done or not
		var note := _entry(String(line[0]), bool(line[1]), true)
		(note.get_meta("button") as TextureButton).disabled = true
		list.add_child(note)
	visible = true
