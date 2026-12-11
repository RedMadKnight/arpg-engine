## The waypoint menu: the places the hero can travel to, act by act, in the game's own words (the
## level areas' names in LevelAreaNames, "Choose Destination" in ConsoleWaypoint, the acts' names in
## WaypointMap). The places are the acts' waypoint lists (D3Game.act_info "waypoints", the campaign's:
## flag 1); main.gd says which ones the hero has reached and travels on a choice.
##
## A place the hero has not reached is left out, unless main.gd's `waypoints_all` (the developer
## tools' switch) lets every one be chosen. The place the hero stands at is shown, not clickable.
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


## Opens the menu: the reached places (every one with `all`), `here` (an area) marked as the hero's.
func open(g: Object, wanted_locale: String, reached: Array, all: bool, here: String) -> void:
	if places.is_empty():
		places = read_places(g)
	if locale != wanted_locale or area_names.is_empty():
		_read_words(g, wanted_locale)
	title.text = word("Choose Destination")
	for c in list.get_children():
		c.queue_free()
	var act := -1
	var shown := 0
	for p: Dictionary in places:
		var known := reached.has(p["area"])
		if not known and not all:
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
