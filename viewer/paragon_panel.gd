## The paragon window (opened from the hero window): the paragon level, the experience to the next
## one, and per category the points free and each bonus with a plus (one point), a double plus (ten)
## and the category's reset. Its words are the game's (X1_ConsoleParagon.stl) where it has them; the
## category names are ours.
extends PanelContainer

const CATEGORY_NAMES := ["Podstawowe", "Atak", "Obrona", "Użytkowe"]  # ours

var main: Node = null
var box: VBoxContainer


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	offset_left = -280
	offset_right = 280
	offset_top = -280
	custom_minimum_size = Vector2(560, 0)
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.06, 0.045, 0.035, 0.96)
	s.border_color = Color(0.55, 0.42, 0.85)
	s.set_border_width_all(2)
	s.set_content_margin_all(14)
	add_theme_stylebox_override("panel", s)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(540, 540)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	box = VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(box)


func toggle() -> void:
	visible = not visible
	refresh()


var _texts: Array = []
var _texts_of := []  # [the game, the language] _texts were read for (once: each paragon level asks, in a fight)


func _text(i: int, fallback: String) -> String:
	var g: Object = main.call("_native_game")
	if g == null:
		return fallback
	var of := [g.get_instance_id(), String(main.get("name_locale"))]
	if _texts_of != of:
		_texts_of = of
		var list := "StringList" + char(92) + "X1_ConsoleParagon.stl|" + String(of[1])
		_texts = (g.call("string_list", list) as Dictionary).values() if g.call("has", list) else []
	var texts := _texts
	return String(texts[i]) if i < texts.size() else fallback


func refresh() -> void:
	if not visible or main == null:
		return
	var p: Object = main.get("paragon")
	if p == null:
		return
	for c in box.get_children():
		c.queue_free()
	var hc: bool = main.call("hero_hardcore")
	var cls: int = main.call("paragon_class")
	var head := HBoxContainer.new()
	var title := Label.new()
	title.text = "%s %d" % [_text(10, "Paragon Level"), int(p.call("level", hc))]
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color(0.75, 0.6, 1.0))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var shut := Button.new()
	shut.text = "X"
	shut.pressed.connect(toggle)
	head.add_child(shut)
	box.add_child(head)
	var xp := Label.new()
	xp.text = "%s: %d / %d" % [_text(2, "To next level"), int((p.get("data") as Dictionary).get(
			"hardcore" if hc else "normal", {}).get("xp", 0)), int(p.call("xp_to_next", hc))]
	box.add_child(xp)
	for cat in 4:
		box.add_child(HSeparator.new())
		var line := HBoxContainer.new()
		var name := Label.new()
		name.text = "%s  (%s: %d)" % [CATEGORY_NAMES[cat], _text(0, "Points to spend"), int(p.call("free_points", hc, cat, cls))]
		name.add_theme_color_override("font_color", Color(0.94, 0.78, 0.48))
		name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(name)
		var reset := Button.new()
		var cost := int(p.get("reset_gold"))  # the globals' nParagonCategoryResetCost
		reset.text = "Reset (%d)" % cost if cost > 0 else "Reset"
		reset.disabled = int(p.call("spent_in", hc, cat, cls)) <= 0 or int(main.get("gold")) < cost
		var category := cat
		reset.pressed.connect(func() -> void:
			main.call("paragon_reset", hc, category)
			refresh())
		line.add_child(reset)
		box.add_child(line)
		for b: Dictionary in p.call("choices", cls):
			if int(b["category"]) == cat:
				_bonus_row(p, b, hc, cls)


func _bonus_row(p: Object, b: Dictionary, hc: bool, cls: int) -> void:
	var line := HBoxContainer.new()
	var name := Label.new()
	var stat := String(b["stat"])
	var per := float(b["per_point"])
	var shown := ("+%.1f%%" % (per * 100.0)) if per < 1.0 else ("+%d" % int(per))
	var word := String(main.call("_word", String(p.WORDS.get(stat, stat))))
	if stat == "resource_max":  # the class's resource by its name: Maks. (ours) + the game's word
		word = "Maks. " + String(main.call("_word", String((main.get("resource_spec") as Array)[0]))).to_lower()
	name.text = "%s (%s)" % [word, shown]
	name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(name)
	var count := Label.new()
	var most := int(b["max"])
	count.text = "%d" % int(p.call("spent", hc, String(b["name"]))) + ("" if most >= 100000 else " / %d" % most)
	count.custom_minimum_size.x = 80
	line.add_child(count)
	for n: int in [1, 10]:
		var plus := Button.new()
		plus.text = "+" if n == 1 else "++"
		plus.disabled = int(p.call("free_points", hc, int(b["category"]), cls)) <= 0
		var bonus_name := String(b["name"])
		plus.pressed.connect(func() -> void:
			if int(p.call("spend", hc, bonus_name, cls, n)) > 0:
				main.call("paragon_changed")
			refresh())
		line.add_child(plus)
	box.add_child(line)
