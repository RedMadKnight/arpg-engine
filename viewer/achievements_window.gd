## The achievements on the screen: the game's own window (ConsoleAchievements.ui: the ring of kinds at the left, the
## list or one achievement at the right, how much is done below the ring) and the news of one just earned
## (ConsoleAchievementFanfare.ui with its storyboards). The seasons' ring and the consoles' trophies are not shown.
## Ours: the list's rows move by the wheel or the up and down keys, a row at a time; an achievement's boxes, parts and
## rewards are written in the details' places.
extends "res://viewer/game_window.gd"

const NoticesLib := preload("res://viewer/notices.gd")
const AchievementsLib := preload("res://viewer/achievements.gd")
const KINDS := {"General": 5505026, "Campaign": 5505025, "Adventure": 5508064, "SetDungeons": 5505453, "Cooperative": 5505027,
		"Challenges": 5505049, "Classes": 5505029, "Hardcore": 5505028, "Crafting": 5505056}
const FEATS := 5505067  # the feats of strength earned: shown with the general ones (ours)
const CUSTOMIZE_BANNER := 3964940027  # its label's number in the banner's words
const ROWS := 4
const ROW_STEP := 114.0
const LIST_AT := Vector2(376, 134)
const HIDE := ["SeasonBackground", "SeasonMenuGlow", "Hero3DModel", "Dimmer", "Navigation", "SeriesPanel",
		"ChecklistSpacer", "RewardsSpacer"]
const ROW_HIDE := ["PsnTrophies", "GamerScore", "CheckBoxStack"]
const GOLD := Color(0.906, 0.906, 0.62)
const GREY := Color(0.55, 0.55, 0.55)
const PARTS_LINES := 14
const STEPS := ["fadeincontainer", "fadeicontextin", "fadewait", "fadeicontextout", "fadeoutcontainer"]

var main: Node = null
var dialog: Control = null
var rows: Array = []       # the list's row windows
var pictures := {}         # a node -> the picture put in it
var kind := "General"
var list: Array = []
var first := 0
var at := -1               # the one looked at, -1 the list
var parts_from := 0
var toast: Control = null
var toasts: Array = []     # those to announce
var toasting := false


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _feats() -> AchievementsLib:
	return main.get("achievements")


func _built() -> bool:
	if dialog != null:
		return true
	if UiDialogLib.game == null:
		return false
	dialog = UiDialogLib.build("ConsoleAchievements", "", ROW_HIDE + ["SeasonAchievementRing"])
	if dialog == null:
		return false
	dialog.set_meta("no_tr", true)
	add_child(dialog)
	var ground: Control = dialog.node("LayoutRoot")
	if ground != null:
		ground.mouse_filter = Control.MOUSE_FILTER_STOP  # clicks on the window stay off the world
	for n: String in HIDE:
		dialog.show_node(n, false)
	for k: String in KINDS:
		dialog.on(k, func() -> void:
			kind = k
			first = 0
			at = -1
			refresh())
	for i in ROWS:
		var row: Control = UiDialogLib.build("ConsoleAchievements", "ConsoleAchievements_main.ListItem", ROW_HIDE)
		if row == null:
			break
		row.set_meta("no_tr", true)
		add_child(row)
		NoticesLib._no_mouse(row)
		var top: Control = row.root_box.get_child(0)
		top.visible = true
		top.position = LIST_AT + Vector2(0, ROW_STEP * i)
		rows.append(row)
	return true


func open() -> bool:
	var f := _feats()
	if f == null or not f.is_read or not _built():
		return false
	if main.get("banner_window") != null:
		main.banner_window.call("close")
	at = -1
	visible = true
	refresh()
	return true


## Back from one achievement to the list, or the window closed.
func close() -> void:
	if at >= 0 and visible:
		at = -1
		refresh()
		return
	visible = false
	_clear()


func _input(event: InputEvent) -> void:
	if not visible or main.get("menus") != null and bool(main.menus.call("is_open")):
		return
	var by := 0
	if event is InputEventMouseButton and event.pressed:
		by = 1 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 0
	elif event.is_action_pressed("ui_page_down", true):
		by = ROWS
	elif event.is_action_pressed("ui_page_up", true):
		by = -ROWS
	elif event is InputEventKey and event.is_action_pressed("ui_down", true):
		by = 1
	elif event is InputEventKey and event.is_action_pressed("ui_up", true):
		by = -1
	if by == 0:
		return
	get_viewport().set_input_as_handled()
	scroll(by)


func scroll(by: int) -> void:
	if at >= 0:
		parts_from = clampi(parts_from + by, 0, maxi(0, (_feats().feats[at]["parts"] as Array).size() - PARTS_LINES))
	else:
		first = clampi(first + by, 0, maxi(0, list.size() - rows.size()))
	refresh()


func _icon_in(node: Control, texture: Texture2D, dim: bool) -> void:
	if node == null:
		return
	var r: TextureRect = pictures.get(node)
	if r == null:
		r = TextureRect.new()
		r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		r.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		node.add_child(r)
		pictures[node] = r
	r.texture = texture
	r.modulate = Color(0.35, 0.35, 0.35) if dim else Color.WHITE


static func _day(when: int) -> String:
	if when <= 0:
		return ""
	var d := Time.get_datetime_dict_from_unix_time(when)
	return "%02d.%02d.%d" % [d["day"], d["month"], d["year"]]


func refresh() -> void:
	if not visible:
		return
	_clear()
	var f := _feats()
	list = f.of_category(KINDS[kind])
	if kind == "General":
		list += f.of_category(FEATS)
	first = clampi(first, 0, maxi(0, list.size() - rows.size()))
	var one: String = f.text(f.cats[KINDS[kind]]["title"])
	dialog.set_text("SelectedType", one)
	dialog.set_text("ListTitle", one)
	dialog.show_node("ListTitle", true)
	_light_kind()
	_share("SelectedTypeProgress", "SelectedTypePercentage", list)
	var all: Array = []
	for k: String in KINDS:
		all += f.of_category(KINDS[k])
	_share("OverallProgress", "OverallProgressPercentage", all)
	dialog.set_text("ChallengeScore", str(f.points()))
	dialog.show_node("AchievementList", at < 0)
	dialog.show_node("AchievementDetails", at >= 0)
	for i in rows.size():
		var there := at < 0 and first + i < list.size()
		(rows[i] as Control).visible = there
		if there:
			_row(rows[i], list[first + i], i)
	if main.get("banner") != null and bool(main.banner.read(main.call("_native_game"))):  # (ours: where the button is)
		var to_banner := _press(dialog, Rect2(100, 600, 190, 20), func() -> void: main.call("open_banner"))
		to_banner.add_theme_font_size_override("font_size", 13)
		to_banner.add_theme_color_override("font_color", GOLD)
		to_banner.text = main.banner.word(CUSTOMIZE_BANNER)
	if at >= 0:
		_details(at)
	elif list.size() > rows.size():
		_line(dialog, "%d - %d / %d" % [first + 1, mini(first + rows.size(), list.size()), list.size()],
				Rect2(640, 590, 240, 20), 13, GREY, HORIZONTAL_ALIGNMENT_RIGHT)


## The kind chosen lit among the others (ours: the ring's own glow is a light the engine does not draw).
func _light_kind() -> void:
	for k: String in KINDS:
		var b: Control = dialog.node("AchievementRing." + k)
		if b != null:
			b.modulate = Color.WHITE if k == kind else Color(0.5, 0.5, 0.5)


func _share(bar: String, words: String, of: Array) -> void:
	var done := of.filter(_feats().earned).size()
	dialog.set_value(bar, float(done) / maxi(of.size(), 1))
	dialog.set_text(words, "%d%%" % int(100.0 * done / maxi(of.size(), 1)))


func _row(row: Control, id: int, i: int) -> void:
	var f := _feats()
	var one: Dictionary = f.feats[id]
	var done := f.earned(id)
	_icon_in(row.node("Portrait"), UiDialogLib.frame("UI:" + String(one["icon"])), not done)
	var info: Label = row.node("Info")
	if info != null:
		info.text = f.title(id)
		info.modulate = GOLD if done else Color(0.75, 0.75, 0.75)
	row.show_node("Date", false)  # (written below: its place hangs on what the stack above it holds)
	row.set_text("Value", str(one["points"]))
	row.show_node("TextImage", int(one["points"]) > 0)
	var far := f.progress(id)
	var at_row := LIST_AT + Vector2(0, ROW_STEP * i)
	if done:
		_line(row, _day(f.earned_at(id)), Rect2(at_row + Vector2(384, 78), Vector2(95, 16)), 11, GOLD)
	elif int(far[1]) > 1:
		_line(row, "%d / %d" % far, Rect2(at_row + Vector2(384, 74), Vector2(95, 20)), 12, GREY)
	_press(dialog, Rect2(at_row, Vector2(492, 104)), func() -> void:
		at = id
		parts_from = 0
		refresh())


func _details(id: int) -> void:
	var f := _feats()
	var one: Dictionary = f.feats[id]
	var done := f.earned(id)
	var head := "AchievementDetails.Title."
	_icon_in(dialog.node(head + "Portrait"), UiDialogLib.frame("UI:" + String(one["icon"])), not done)
	dialog.set_text(head + "Info", f.title(id))
	dialog.show_node(head + "Stats.Date", false)
	_line(dialog, _day(f.earned_at(id)), Rect2(762, 212, 110, 18), 12, GOLD)
	dialog.set_text(head + "Stats.TextImage.Value", str(one["points"]))
	var x := 486.0
	_line(dialog, f.says(id), Rect2(x, 240, 380, 90), 14, Color(0.8, 0.78, 0.7))
	var far := f.progress(id)
	dialog.show_node("ProgressBar", int(far[1]) > 1)
	dialog.show_node("ProgressText", int(far[1]) > 1)
	dialog.set_value("ProgressBar", 1.0 if done else float(far[0]) / float(far[1]))
	dialog.set_text("ProgressText", "%d / %d" % ([far[1], far[1]] if done else far))
	var parts := (one["parts"] as Array).filter(func(c: int) -> bool: return not int(f.criteria[c]["flags"]) & AchievementsLib.CRIT_HIDDEN)
	var y := 382.0
	if parts.size() > 1 and not int(one["flags"]) & AchievementsLib.FEAT_CUMULATIVE:
		for i in range(parts_from, mini(parts_from + PARTS_LINES, parts.size())):
			var c: int = parts[i]
			var met := done and int(one["least"]) <= 0 or f.met(c)
			var said := f.criterion_text(c)
			if said.is_empty():
				continue
			var n := i - parts_from
			_line(dialog, ("+ " if met else "- ") + said, Rect2(x + 194 * (n % 2), y + 19 * (n / 2), 190, 19), 11, GOLD if met else GREY,
					HORIZONTAL_ALIGNMENT_LEFT)
		y += 19.0 * ceili(mini(parts.size(), PARTS_LINES) / 2.0) + 8.0
	var gifts: Array = []
	for k: String in one["rewards"]:
		if k.begins_with("Reward Banner"):
			gifts.append(k)
	if not gifts.is_empty():
		_line(dialog, UiDialogLib.text_of_key("ConsoleAchievements:Rewards"), Rect2(x, y, 380, 18), 13, GOLD, HORIZONTAL_ALIGNMENT_LEFT)
		y += 20.0
	for i in gifts.size():
		var tile: Texture2D = main.call("banner_part_picture", gifts[i], String(one["rewards"][gifts[i]])) if main.has_method("banner_part_picture") else null
		_picture(dialog, tile, Rect2(x + 60 * i, y, 44, 44), not done)


# --- one just earned ---

func fanfare(id: int) -> void:
	toasts.append(id)
	if not toasting:
		_next_toast()


func _next_toast() -> void:
	toasting = false
	if toasts.is_empty() or UiDialogLib.game == null or main.get("hud") == null:
		toasts.clear()
		return
	if toast == null:
		toast = UiDialogLib.build("ConsoleAchievementFanfare")
		if toast == null:
			toasts.clear()
			return
		toast.set_meta("no_tr", true)
		(main.get("hud") as Node).add_child(toast)
		NoticesLib._no_mouse(toast)
	var id: int = toasts.pop_front()
	var f := _feats()
	var one: Dictionary = f.feats[id]
	var feat := int(one["cat"]) in f.kin(FEATS)
	_icon_in(toast.node("Icon"), UiDialogLib.frame("UI:" + String(one["icon"])), false)
	toast.set_text("Title", f.title(id))
	toast.set_text("Points", str(one["points"]) if int(one["points"]) > 0 else "")
	toast.show_node("Shield", int(one["points"]) > 0)
	toast.show_node("FeatOfStrength", feat)
	toast.show_node("Container", true)
	toasting = true
	_toast_step(0)


func _toast_step(i: int) -> void:
	if i >= STEPS.size():
		toast.show_node("Container", false)
		_next_toast()
	elif not toast.play(STEPS[i], false, _toast_step.bind(i + 1)):
		_toast_step(i + 1)
