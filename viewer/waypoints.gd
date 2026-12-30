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
const CAMPAIGN := 1  # the waypoint flag of the campaign (3: both)
const ADVENTURE := 2  # that of Adventure Mode: its own towns, dungeon levels and lands
const BOUNTY_GOLD := Color(1.0, 0.75, 0.3)
const BOUNTY_DONE := Color(0.55, 0.55, 0.5)

var main: Node = null
var places: Array = []      # every waypoint of the acts of the mode played, in act order
var area_names := {}        # level area hash33 -> its name in the locale
var words := {}             # English -> the locale's word (title, acts)
var locale := ""
var list: VBoxContainer
var title: Label
var dialog: Control = null   # the game's waypoint window (WaypointDialog.ui), once the game is open
var act_shown := -1          # the act whose tab is open on it
## Adventure Mode's bounties (bounties.gd): a level area's path in lower case -> {"name", "done",
## "boss"}. Every bounty's level area is a waypoint's own, so the place says its bounty. Ours: the
## places with an open one come first (the game marks them on its map).
var bounties := {}
var bounty_icons := {}       # "bounty", "boss", "complete" -> the game's pictures (WaypointMap_POI.ui)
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


## The waypoints of every act that a mode has: {"act" (0..4), "area", "world", "label"}.
static func read_places(g: Object, mode := CAMPAIGN) -> Array:
	var out: Array = []
	for i in ACTS.size():
		if not bool(g.call("has", ACTS[i])):
			continue
		for w: Dictionary in (g.call("act_info", ACTS[i]) as Dictionary).get("waypoints", []):
			if int(w["flags"]) & mode and not String(w["world"]).is_empty():
				out.append({"act": i, "area": String(w["area"]), "world": String(w["world"]),
						"label": int(w["label"]), "range": String(g.call("sno_name", 58, int(w.get("quest_range", -1))))})
	return out


## Whether the hero may travel to a place: reached, and in the campaign within its own quest range
## (Waypoint_A1_FieldsOfMisery and the like: the part of the story it is open in).
func open_now(p: Dictionary, reached: Array) -> bool:
	if not reached.has(p["area"]):
		return false
	var held := String(p.get("range", ""))
	return held.is_empty() or main == null or not main.has_method("_range_holds") or bool(main.get("adventure_mode")) \
			or bool(main.call("_range_holds", "QuestRange\\" + held + ".qsr"))


## A level area's name in the locale ("A1_trDun_Level01" -> "Cathedral Level 1"), else its file name.
func area_name(area: String) -> String:
	var stem := area.get_file().get_basename()
	if main != null and bool(main.get("adventure_mode")):
		stem = main.call("area_shown_as", stem)
	if area_names.is_empty() and main != null and main.call("_native_game") != null:
		_read_words(main.call("_native_game"), String(main.get("name_locale")))
	var in_rift := String(main.call("rift_place", area_names)) if main != null and main.has_method("rift_place") \
			and area == main.get("hero_area") else ""
	if not in_rift.is_empty():
		return in_rift
	var key: int = ClassDB.class_call_static("D3Game", "hash33", stem)
	return String(area_names.get(key, ""))  # (a place without a name has none: never its file's)


## A place's name in the list, "Waypoint" for one without.
func _place_word(area: String) -> String:
	var its := area_name(area)
	return its if not its.is_empty() else String(main.call("_word", "Waypoint"))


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


## The bounty of a place, {} when it has none.
func bounty_of(p: Dictionary) -> Dictionary:
	return bounties.get(String(p["area"]).to_lower(), {})


## The places, those with an open bounty first in each act.
func _in_order(list_of: Array) -> Array:
	if bounties.is_empty():
		return list_of
	var out: Array = []
	for act in ACTS.size():
		var mine := list_of.filter(func(p: Dictionary) -> bool: return int(p["act"]) == act)
		var open_one := func(p: Dictionary) -> bool: return not bool(bounty_of(p).get("done", true))
		out.append_array(mine.filter(open_one))
		out.append_array(mine.filter(func(p: Dictionary) -> bool: return not open_one.call(p)))
	return out


func _bounty_icon(name: String) -> Texture2D:
	if bounty_icons.is_empty():
		bounty_icons[""] = null
		var poi: Control = UiDialogLib.build("WaypointMap_POI")
		if poi != null:
			for n: String in ["bounty", "boss", "complete"]:
				var pic := poi.node(n) as TextureRect
				bounty_icons[n] = pic.texture if pic != null else null
			poi.free()
	return bounty_icons.get(name)


## One place as the game's waypoint entry: its button (three states) with the place's name, its
## bounty's under it.
func _entry(text: String, here: bool, known: bool, bounty := {}) -> Control:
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
	if not bounty.is_empty():
		var done := bool(bounty["done"])
		name.position.y = 7
		var says: Label = dialog.call("_label", {58: "Serif", 59: 9, 51: -1, 61: 1, 62: 6})
		says.text = String(bounty["name"])
		says.add_theme_color_override("font_color", BOUNTY_DONE if done else BOUNTY_GOLD)
		says.clip_text = true
		says.position = Vector2(27, 20)
		says.size = Vector2(185, 11)
		b.add_child(says)
		var pic := TextureRect.new()
		pic.texture = _bounty_icon("complete" if done else "boss" if bool(bounty["boss"]) else "bounty")
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pic.position = Vector2(214, 6)
		pic.size = Vector2(26, 26)
		b.add_child(pic)
	if not known:
		b.modulate = Color(0.75, 0.75, 0.9)  # not reached: open through the developer tools only
	box.add_child(row)
	box.set_meta("button", b)
	return box


## Opens the menu: the reached places (every one with `all`), `here` (an area) marked as the hero's.
func open(g: Object, wanted_locale: String, reached: Array, all: bool, here: String) -> void:
	last_open = [g, wanted_locale, reached, all, here]
	if places.is_empty():
		places = read_places(g, ADVENTURE if main != null and bool(main.get("adventure_mode")) else CAMPAIGN)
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
	for p: Dictionary in _in_order(places):
		var known: bool = open_now(p, reached) or p["area"] == here and reached.has(here)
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
		b.text = "   " + _place_word(p["area"])
		if p["area"] == here:
			b.text += "  ◆"
			b.disabled = true
		elif not known:
			b.modulate = Color(0.75, 0.75, 0.9)  # not reached: open through the developer tools only
		var bounty := bounty_of(p)
		if not bounty.is_empty():
			b.text += "  %s %s" % ["✔" if bool(bounty["done"]) else "•", bounty["name"]]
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
	for p: Dictionary in _in_order(places):
		var known: bool = open_now(p, reached) or p["area"] == here and reached.has(here)
		if int(p["act"]) != act_shown or (not known and not all):
			continue
		var entry := _entry(_place_word(p["area"]), p["area"] == here, known, bounty_of(p))
		var b: TextureButton = entry.get_meta("button")
		b.disabled = p["area"] == here
		var place: Dictionary = p
		b.pressed.connect(func() -> void:
			visible = false
			act_shown = -1
			chosen.emit(place))
		list.add_child(entry)
	visible = true
