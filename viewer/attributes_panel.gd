## The hero's attributes (P): strength, dexterity, intelligence and vitality as main.gd counts them
## (the class's growth, the items worn, the points spent), and a plus beside each while the hero has
## points to spend. The points are ours (main.gd STAT_POINTS_PER_LEVEL a level gained): the game
## raises the attributes by itself at each level, and that growth stays as it is.
extends PanelContainer

const ROWS := [["Strength", "strength"], ["Dexterity", "dexterity"], ["Intelligence", "intelligence"],
		["Vitality", "vitality"]]

var main: Node = null
var box: VBoxContainer


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	offset_left = 40
	offset_top = -170
	custom_minimum_size = Vector2(300, 0)
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.06, 0.045, 0.035, 0.95)
	s.border_color = Color(0.45, 0.33, 0.18)
	s.set_border_width_all(2)
	s.set_content_margin_all(14)
	add_theme_stylebox_override("panel", s)
	box = VBoxContainer.new()
	add_child(box)


func toggle() -> void:
	visible = not visible
	if visible:
		refresh()


func _word(english: String) -> String:
	return String(main.call("_word", english)) if main != null else english


func refresh() -> void:
	if main == null or not visible:
		return
	for c in box.get_children():
		c.queue_free()
	var title := Label.new()
	title.text = _word("Primary Attributes")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", Color(0.94, 0.78, 0.48))
	box.add_child(title)
	var stats: Dictionary = main.get("hero_stats")
	var bonus: Dictionary = main.call("attribute_bonus")
	var left := int(main.call("unspent_points"))
	for row: Array in ROWS:
		var line := HBoxContainer.new()
		var name := Label.new()
		name.text = _word(row[0])
		name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(name)
		var value := Label.new()
		var extra := int(bonus.get(row[1], 0))
		value.text = "%d" % int(stats.get(row[1], 0)) + ("  (+%d)" % extra if extra > 0 else "")
		value.add_theme_color_override("font_color", Color(0.94, 0.78, 0.48))
		line.add_child(value)
		var plus := Button.new()
		plus.text = "+"
		plus.custom_minimum_size = Vector2(32, 0)
		plus.disabled = left <= 0
		var key: String = row[1]
		plus.pressed.connect(func() -> void:
			main.call("spend_point", key)
			refresh())
		line.add_child(plus)
		box.add_child(line)
	var points := Label.new()
	points.text = "%s: %d" % [_word("Unspent Points"), left] if left > 0 else ""
	points.add_theme_color_override("font_color", Color(0.5, 0.9, 0.5))
	box.add_child(points)
	var life := Label.new()
	life.text = "%s: %d" % [_word("Life"), int(main.get("life_max"))]
	box.add_child(life)
