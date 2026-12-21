## The hero's attributes (P): strength, dexterity, intelligence and vitality as main.gd counts them
## (the class's growth, the items worn). The game gives no points on hero levels: it raises the
## attributes by itself at each level (main.gd's level-up line says by how much); the plus buttons
## stay for points an older engine gave (main.gd unspent_points: none now). Paragon points: the
## paragon window.
## With the game open it is the game's own hero window (Character.ui) with the numbers filled in;
## the pluses and the unspent points are ours, on it. Without the game, a plain panel of ours.
extends PanelContainer

const UiDialogLib := preload("res://viewer/ui_dialog.gd")
const SkillsLib := preload("res://viewer/skills.gd")  # its number format
const ROWS := [["Strength", "strength"], ["Dexterity", "dexterity"], ["Intelligence", "intelligence"],
		["Vitality", "vitality"]]

var main: Node = null
var box: VBoxContainer
var dialog: Control = null   # Character.ui
var pluses := {}             # attribute -> its plus button (ours)
var paragon_button: Button = null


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


## The game's hero window in place of the plain panel, once the game is open.
func _use_dialog() -> bool:
	if dialog != null:
		return true
	if UiDialogLib.game == null:
		return false
	dialog = UiDialogLib.build("Character")
	if dialog == null:
		return false
	add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	custom_minimum_size = Vector2.ZERO
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.visible = false
	add_child(dialog)
	for n: String in ["basepanel", "panel"]:
		var c: Control = dialog.node(n)
		if c != null:
			c.mouse_filter = Control.MOUSE_FILTER_STOP  # clicks on the window stay off the world
	dialog.on("button_exit", toggle)
	dialog.show_node("title_combo", false)
	dialog.show_node("details", false)
	var right: float = (dialog.canvas_rect("panel") as Rect2).end.x
	for row: Array in ROWS:
		var key: String = row[1]
		var at: Rect2 = dialog.canvas_rect("dynamictext_" + key)
		if at.size == Vector2.ZERO:
			continue
		var plus := Button.new()
		plus.text = "+"
		plus.theme = (main.get("menus") as Control).theme if main != null and main.get("menus") != null else null
		plus.pressed.connect(func() -> void:
			main.call("spend_point", key)
			refresh())
		# at the row's right end (ours: the game has no points to spend)
		dialog.place(plus, Rect2(Vector2(right - 46, at.position.y + at.size.y / 2.0 - 12), Vector2(24, 24)))
		pluses[key] = plus
	var whole: Rect2 = dialog.canvas_rect("panel")
	dialog.place(_paragon_button(), Rect2(Vector2(whole.position.x + 24, whole.end.y - 44), Vector2(220, 28)))
	return true


## The paragon window's button (ours: the game's is on its own key).
func _paragon_button() -> Button:
	var b := Button.new()
	b.text = "%s %d" % [String(main.get("paragon_panel").call("_text", 10, "Paragon Level")),
			int(main.get("paragon").call("level", main.call("hero_hardcore")))] if main != null else "Paragon"
	b.theme = (main.get("menus") as Control).theme if main != null and main.get("menus") != null else null
	b.pressed.connect(func() -> void: main.get("paragon_panel").call("toggle"))
	paragon_button = b
	return b


func refresh() -> void:
	if main == null or not visible:
		return
	var stats: Dictionary = main.get("hero_stats")
	var bonus: Dictionary = main.call("attribute_bonus")
	var left := int(main.call("unspent_points"))
	if _use_dialog():
		var hero: Dictionary = main.get("current_hero")
		dialog.set_text("name", String(hero.get("name", "")))
		dialog.set_text("class", _word(String(stats.get("class", ""))))
		dialog.set_text("dynamictext_level", "%d" % int(main.get("hero_level")))
		dialog.set_text("experience", "%s: %d" % [_word("Experience"), int(main.get("hero_xp"))])
		dialog.set_text("experience_next", "%s: %d" % [_word("Unspent Points"), left] if left > 0 else "")
		for row: Array in ROWS:
			var key: String = row[1]
			var extra := int(bonus.get(key, 0))
			dialog.set_text("dynamictext_" + key, "%d" % int(stats.get(key, 0)))
			dialog.set_text(key + "_info_text", "+%d" % extra if extra > 0 else "")
			if pluses.has(key):
				(pluses[key] as Button).visible = left > 0
		dialog.set_text("dynamictext_armor", "%d" % roundi(float(main.call("_armour"))))  # worn armour and affixes
		for kind: String in ["cold", "fire", "lightning", "poison", "arcane"]:  # worn items' and gems' (main.resistance)
			dialog.set_text("dynamictext_" + kind, "%d" % roundi(float(main.call("resistance", kind))))
		dialog.set_text("dynamictext_dps", String(SkillsLib.number(snappedf(float(main.call("hero_dps")), 0.1))))
		if paragon_button != null:
			paragon_button.text = "%s %d" % [String(main.get("paragon_panel").call("_text", 10, "Paragon Level")),
					int(main.get("paragon").call("level", main.call("hero_hardcore")))]
		return
	for c in box.get_children():
		c.queue_free()
	var title := Label.new()
	title.text = _word("Primary Attributes")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", Color(0.94, 0.78, 0.48))
	box.add_child(title)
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
	box.add_child(_paragon_button())
