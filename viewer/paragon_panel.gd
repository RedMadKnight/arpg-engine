## The paragon window (opened from the hero window): the paragon level, the experience to the next
## one, and per category the points free and each bonus with a plus (one point), a double plus (ten)
## and the category's reset. Its words are the game's (X1_ConsoleParagon.stl) where it has them; the
## category names are ours. With the game open it is the game's own window (Paragon.ui): a tab per category with
## its points free on a banner, a row per bonus with its picture (the bonus row's Icon), what it gives, its points
## and a button to add one (with Shift ten, with Ctrl a hundred: ours); the points are only marked until Accept.
extends PanelContainer

const CATEGORY_NAMES := ["Podstawowe", "Atak", "Obrona", "Użytkowe"]  # ours

var main: Node = null
var box: VBoxContainer
var dialog: Control = null       # Paragon.ui
var category := 0                # the tab shown
var pending := {}                # bonus name -> the points marked and not yet accepted
var rows: Array = []             # the controls of the shown rows (ours, on the dialog's canvas)
var tab_labels: Array = []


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


const UiDialogLib := preload("res://viewer/ui_dialog.gd")
const TABS := ["ParagonCategory_Primary_Attributes", "ParagonCategory_Attack", "ParagonCategory_Defense", "ParagonCategory_Utility"]
## The template row's parts and the list's place and spacing, canvas units (Paragon.ui: Bonuses, ParagonPointTemplate).
const ROW_AT := Vector2(245, 193)
const ROW_SIZE := Vector2(470, 60)
const ROW_STEP := 63.0
const GOLD := Color(0.906, 0.906, 0.62)
const GREY := Color(0.588, 0.588, 0.588)


func _use_dialog() -> bool:
	if dialog != null:
		return true
	if UiDialogLib.game == null:
		return false
	dialog = UiDialogLib.build("Paragon")
	if dialog == null:
		return false
	add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	custom_minimum_size = Vector2.ZERO
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	(box.get_parent() as Control).visible = false
	add_child(dialog)
	dialog.show_node("Paragon_main.LayoutRoot", true)
	var base: Control = dialog.node("ParagonPointSelect")
	if base != null:
		base.mouse_filter = Control.MOUSE_FILTER_STOP  # clicks on the window stay off the world
	dialog.on("CloseButton", toggle)
	dialog.on("CancelParagonPointsButton", func() -> void:
		pending.clear()
		toggle())
	dialog.on("AcceptParagonPointsButton", _accept)
	dialog.on("ResetParagonPointsButton", func() -> void:
		pending.clear()
		main.call("paragon_reset", bool(main.call("hero_hardcore")), category)
		refresh())
	for i in 4:
		var at: Rect2 = dialog.canvas_rect("tab_%d" % (i + 1))
		var press := Button.new()
		press.flat = true
		press.text = _named(TABS[i], CATEGORY_NAMES[i])
		press.add_theme_font_size_override("font_size", 13)
		press.add_theme_color_override("font_color", GOLD)
		press.clip_text = true
		press.pressed.connect(func() -> void:
			category = i
			refresh())
		dialog.place(press, at)
		tab_labels.append(press)
	return true


## A text of SkillsUI.stl by its label, `fallback` without it.
func _named(label: String, fallback: String) -> String:
	var journal: Object = main.get("journal")
	var h := 0
	for b in label.to_lower().to_utf8_buffer():
		h = (h * 33 + b) & 0xFFFFFFFF
	var t := String(journal.call("text_by", "SkillsUI", h)) if journal != null else ""
	return t if not t.is_empty() else fallback


func _pending_in(p: Object, cat: int, cls: int) -> int:
	var n := 0
	for b: Dictionary in p.call("choices", cls):
		if int(b["category"]) == cat:
			n += int(pending.get(String(b["name"]), 0))
	return n


func _accept() -> void:
	var p: Object = main.get("paragon")
	var hc: bool = main.call("hero_hardcore")
	var spent := 0
	for name: String in pending:
		spent += int(p.call("spend", hc, name, main.call("paragon_class"), int(pending[name])))
	pending.clear()
	if spent > 0:
		main.call("paragon_changed")
	toggle()


func _mark(b: Dictionary) -> void:
	var p: Object = main.get("paragon")
	var hc: bool = main.call("hero_hardcore")
	var cls: int = main.call("paragon_class")
	var name := String(b["name"])
	var most := 100 if Input.is_key_pressed(KEY_CTRL) else 10 if Input.is_key_pressed(KEY_SHIFT) else 1
	var now := int(pending.get(name, 0))
	var n := mini(most, mini(int(b["max"]) - int(p.call("spent", hc, name)) - now,
			int(p.call("free_points", hc, category, cls)) - _pending_in(p, category, cls)))
	if n > 0:
		pending[name] = now + n
	refresh()


func _refresh_dialog(p: Object) -> void:
	var hc: bool = main.call("hero_hardcore")
	var cls: int = main.call("paragon_class")
	for c: Control in rows:
		c.queue_free()
	rows.clear()
	for i in 4:
		var free := int(p.call("free_points", hc, i, cls)) - _pending_in(p, i, cls)
		dialog.set_text("Points_Available_%d" % (i + 1), "%d" % free)
		var flag := dialog.node("Banner_%d" % (i + 1)) as TextureRect
		if flag != null:
			flag.texture = UiDialogLib.frame("UI:SkillsPane_Paragon_BannerActive" if free > 0 else "UI:SkillsPane_Paragon_BannerInactive")
		(tab_labels[i] as Button).modulate = Color.WHITE if i == category else Color(0.62, 0.62, 0.62)
	dialog.set_text("TotalPoints", "%s: %d   (%d / %d)" % [_text(10, "Paragon Level"), int(p.call("level", hc)),
			int((p.get("data") as Dictionary).get("hardcore" if hc else "normal", {}).get("xp", 0)), int(p.call("xp_to_next", hc))])
	var cost := int(p.get("reset_gold"))
	var reset := dialog.node("ResetParagonPointsButton") as TextureButton
	if reset != null:
		reset.disabled = int(p.call("spent_in", hc, category, cls)) <= 0 or int(main.get("gold")) < cost
		reset.tooltip_text = "%d" % cost
	var left := int(p.call("free_points", hc, category, cls)) - _pending_in(p, category, cls)
	var y := ROW_AT.y
	for b: Dictionary in p.call("choices", cls):
		if int(b["category"]) == category:
			_dialog_row(p, b, hc, Vector2(ROW_AT.x, y), left)
			y += ROW_STEP


func _put(c: Control, at: Vector2, size_px: Vector2) -> void:
	dialog.place(c, Rect2(at, size_px))
	rows.append(c)


func _picture(image: String, at: Vector2, size_px: Vector2) -> void:
	var r := TextureRect.new()
	r.texture = UiDialogLib.frame("UI:" + image)
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_put(r, at, size_px)


func _line(text: String, at: Vector2, size_px: Vector2, colour: Color, how: int) -> void:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = how as HorizontalAlignment
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", colour)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_put(l, at, size_px)


## One bonus, its parts where the template has them.
func _dialog_row(p: Object, b: Dictionary, hc: bool, at: Vector2, left: int) -> void:
	var name := String(b["name"])
	var marked := int(pending.get(name, 0))
	var spent := int(p.call("spent", hc, name)) + marked
	var most := int(b["max"])
	var per := float(b["per_point"])
	var given := per * spent
	_picture("SkillsPane_Paragon_StatBase", at, ROW_SIZE)
	_picture(String(b.get("icon", "")), at + Vector2(22, 10), Vector2(41, 41))
	_line(_stat_word(p, String(b["stat"])), at + Vector2(75, 13), Vector2(156, 34), GOLD, HORIZONTAL_ALIGNMENT_LEFT)
	_line(("+%.1f%%" % (given * 100.0)) if per < 1.0 else "+%d" % int(given), at + Vector2(235, 13), Vector2(150, 34),
			Color(0.5, 1.0, 0.5) if marked > 0 else GREY, HORIZONTAL_ALIGNMENT_LEFT)
	_line("%d" % spent if most >= 100000 else "%d/%d" % [spent, most], at + Vector2(380, 19), Vector2(50, 22), GREY,
			HORIZONTAL_ALIGNMENT_RIGHT)
	var plus := TextureButton.new()
	plus.ignore_texture_size = true
	plus.stretch_mode = TextureButton.STRETCH_SCALE
	plus.texture_normal = UiDialogLib.frame("UI:BattleNetButton_RedUp_46x46")
	plus.texture_hover = UiDialogLib.frame("UI:BattleNetButton_RedOver_46x46")
	plus.texture_pressed = UiDialogLib.frame("UI:BattleNetButton_RedDown_46x46")
	plus.texture_disabled = UiDialogLib.frame("UI:BattleNetButton_RedDisabled_46x46")
	plus.disabled = left <= 0 or spent >= most
	plus.tooltip_text = ("+%.1f%%" % (per * 100.0)) if per < 1.0 else "+%d" % int(per)
	var sign := Label.new()
	sign.text = "+"
	sign.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	sign.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sign.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	sign.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plus.add_child(sign)
	plus.pressed.connect(_mark.bind(b))
	_put(plus, at + Vector2(431, 16), Vector2(28, 28))


func _stat_word(p: Object, stat: String) -> String:
	if stat == "resource_max":  # the class's resource by its name: Maks. (ours) + the game's word
		return "Maks. " + String(main.call("_word", String((main.get("resource_spec") as Array)[0]))).to_lower()
	return String(main.call("_word", String(p.WORDS.get(stat, stat))))


func toggle() -> void:
	visible = not visible
	pending.clear()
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
	if _use_dialog():
		_refresh_dialog(p)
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
	name.text = "%s (%s)" % [_stat_word(p, stat), shown]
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
