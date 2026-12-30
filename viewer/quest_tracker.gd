## The quest tracker: a small panel at the top right with the quest the hero is on (its name from
## StringList Quest_<name>.stl, label "Name") and its steps (label Step<uid>Splash; an objective's own
## Objective<uid>Desc when it has one: d3sno text.quest_labels) in the viewer's language: the steps
## done ticked, the current one with its counts. A step with no text is left out (the quest's first
## talk has none: its "!" shows whom to see). Ours: the layout.
extends PanelContainer

const UiDialogLib := preload("res://viewer/ui_dialog.gd")
const DONE_SHOWN := 2            # the last steps done still listed
const REFRESH := 0.5             # seconds
## The console tracker's meter (ConsoleEventText.ui quest_stack.meter_wrapper): its box, its bar in it
const METER_SIZE := Vector2(207, 28)
const METER_BAR := Rect2(16, 2, 180, 24)
const METER_FONT_SIZE := 13
const TICK := "✓ "
const OPEN := "• "

var g: Object = null
var quests: Object = null
var locale := ""
var female := false
var title: Label
var lines: VBoxContainer
var strings := {}                # list name -> its texts by label hash
var wait := 0.0
var shown := ""                  # what the panel shows now (rebuilt only when it changes)
var news: Label                  # a reward just given, shown NEWS_TIME seconds under the objectives
var news_left := 0.0
const NEWS_TIME := 8.0
var dialog: Control = null       # the game's tracker (EventText.ui) once use_game has run
var game_title: Label = null
var lines_box: Control = null    # our lines under the game's title, lower when it takes two lines
const TITLE_LINE := 22.0
var meter_box: Control = null    # the quest's meter under its lines, made when first shown
var meter_bar: Range
var meter_title: Label
## What it shows while no side quest is under way here (main.gd: Adventure Mode's bounties of the act):
## called without arguments, gives [title, [[line, done]]] or [].
var overview := Callable()
var rift_bar := Callable()       # main.gd rift_bar: [fill, time spent] or []
var rift_box: Control = null     # the rift's bar, made when first shown
var rift_fill: TextureProgressBar
var rift_time: TextureProgressBar
var rift_mark: Control
var rift_clock: Control
var rift_text: Label
var line_width := 290.0
var line_size := 14
var line_font: Font = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	offset_left = -330
	offset_right = -12
	offset_top = 48
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0.45)
	style.set_corner_radius_all(4)
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 6
	style.content_margin_bottom = 8
	add_theme_stylebox_override("panel", style)
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(box)
	title = Label.new()
	title.add_theme_color_override("font_color", Color(1.0, 0.82, 0.4))
	title.add_theme_font_size_override("font_size", 17)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(title)
	lines = VBoxContainer.new()
	lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(lines)
	news = Label.new()
	news.add_theme_color_override("font_color", Color(1.0, 0.82, 0.4))
	news.add_theme_font_size_override("font_size", 14)
	news.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	news.custom_minimum_size = Vector2(290, 0)
	news.visible = false
	box.add_child(news)
	visible = false


## The game's tracker (EventText.ui: at the right under the minimap, the quest's name in its font,
## its divider) in place of our panel: our lines under its name, in its font. Ours: the lines' marks.
func use_game() -> void:
	if dialog != null or UiDialogLib.game == null or get_parent() == null:
		return
	var d: Control = UiDialogLib.build("EventText", "", ["rift_wrapper", "checkbox"])
	if d == null:
		return
	d.set_meta("no_tr", true)
	dialog = d
	var all: Array = [d]
	var i := 0
	while i < all.size():  # it only shows: the world under it takes the mouse
		if all[i] is Control:
			(all[i] as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
		all.append_array(all[i].get_children())
		i += 1
	get_parent().add_child(d)
	d.show_node("eventtext_region", true)
	game_title = d.node("title") as Label
	var region: Control = d.node("eventtext_region")
	if game_title == null or region == null:
		d.queue_free()
		dialog = null
		return
	game_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var words := d.node("openworld_instructions") as Label  # its plain text: the lines' font
	line_font = (words if words != null else game_title).get_theme_font("font")
	if words != null:
		words.visible = false
	line_size = 13
	line_width = 225.0
	add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	var box := get_child(0) as Control
	remove_child(box)
	region.add_child(box)
	box.position = Vector2(0, TITLE_LINE)
	lines_box = box
	box.size = Vector2(line_width, 0)
	title.visible = false
	news.custom_minimum_size = Vector2(line_width, 0)
	if line_font != null:
		news.add_theme_font_override("font", line_font)
	news.add_theme_font_size_override("font_size", line_size)
	d.visible = visible
	visibility_changed.connect(func() -> void: d.visible = visible)
	shown = ""


## A line under the objectives for a while (the reward of a step done).
func announce(text: String) -> void:
	news.text = text
	news.visible = true
	news_left = NEWS_TIME


func _process(delta: float) -> void:
	if news_left > 0.0:
		news_left -= delta
		if news_left <= 0.0:
			news.visible = false
	_show_rift()
	wait -= delta
	if wait > 0.0:
		return
	wait = REFRESH
	refresh()


## Rebuilds the panel from the quests' state.
func refresh() -> void:
	if g == null or quests == null:
		visible = false
		return
	var in_set: Array = quests.call("set_quests_here")
	if not in_set.is_empty():
		_show_meter("", -1.0)
		if not visible:
			shown = ""
		_show_set(in_set)
		return
	var quest := String(quests.call("current_side"))  # a side quest under way comes first
	var rest: Array = overview.call() if quest.is_empty() and overview.is_valid() else []
	if quest.is_empty():
		quest = String(quests.call("current_quest"))
	var filled := float(quests.call("meter", quest)) if not quest.is_empty() else -1.0
	if filled < 0.0:
		var metered := String(quests.call("metered_side"))  # of several under way, the one with a meter
		if not metered.is_empty():
			quest = metered
			filled = float(quests.call("meter", quest))
			rest = []
	_show_meter(quest, filled)
	if not visible:
		shown = ""  # hidden since: shown again even with the same lines
	if not rest.is_empty():
		_show_lines(String(rest[0]), rest[1])
		return
	if quest.is_empty():
		visible = false
		return
	var rows: Array = []  # [text, done]
	var step := int(quests.get("state").get(quest, -1))
	var info: Dictionary = quests.call("info", quest)
	var order: Array = quests.call("step_order", quest)
	if step == -1:
		for s: Dictionary in info.get("unassigned", []):
			_objective_rows(quest, -1, 0, s, rows, false)
	else:
		var at := order.find(step)
		var done_rows: Array = []
		for i in range(0, maxi(at, 0)):
			var said := _text(quest, "Step%dSplash" % int(order[i]))
			if not said.is_empty():
				done_rows.append([said, true])
		rows.append_array(done_rows.slice(maxi(0, done_rows.size() - DONE_SHOWN)))
		var sets := _sets(info, step)
		var before := rows.size()
		for si in sets.size():
			_objective_rows(quest, step, si, sets[si], rows, false)
		if rows.size() == before:
			var said := _text(quest, "Step%dSplash" % step)
			if not said.is_empty():
				rows.append([said + _counts(quest, step, sets), false])
	var name := _text(quest, "Name")
	if name.is_empty():
		name = quest.get_file().get_basename()
	_show_lines(name, rows)


## What a set dungeon's quest asks for, as its text now says it.
func set_text_of(quest: String) -> String:
	var step := int(quests.get("state").get(quest, -1))
	var rows: Array = []
	var sets := _sets(quests.call("info", quest), step)
	for si in sets.size():
		_objective_rows(quest, step, si, sets[si], rows, false)
	return String(rows[0][0]) if not rows.is_empty() else _text(quest, "Step%dSplash" % step)


## A set dungeon: its quests' objectives one after another, the clock's with the time left.
var clock_of := Callable()  # (timed event's file) -> seconds left, below 0: not running (main.gd)
func _show_set(list: Array) -> void:
	var rows: Array = []
	var name := ""
	for quest: String in list:
		var info: Dictionary = quests.call("info", quest)
		var step := int(quests.get("state").get(quest, -1))
		if name.is_empty() or quest.to_lower().ends_with("_kill.qst"):
			name = _text(quest, "Name") if not _text(quest, "Name").is_empty() else name
		var sets := _sets(info, step)
		var before := rows.size()
		for si in sets.size():
			_objective_rows(quest, step, si, sets[si], rows, false)
			for o: Dictionary in sets[si]["objectives"]:
				if int(o["kind"]) == 10 and clock_of.is_valid() and rows.size() > before:
					var left := float(clock_of.call(String((o["targets"] as Array)[0])))
					if left >= 0.0:  # its row, with the time left
						rows[-1] = ["%s %d:%02d" % [rows[-1][0], int(left) / 60, int(left) % 60], false]
		var said := _text(quest, "Step%dSplash" % step) if rows.size() == before else ""
		if not said.is_empty():
			rows.append([said, false])
	_show_lines(name, rows.filter(func(r: Array) -> bool: return not String(r[0]).strip_edges().is_empty()))


## The title and its lines [text, done] on the panel.
func _show_lines(name: String, rows: Array) -> void:
	var key := name + str(rows)
	if dialog != null:  # under our minimap, which is larger than the game's
		var region: Control = dialog.node("eventtext_region")
		if region != null and region.global_position.y < global_position.y:
			region.global_position.y = global_position.y
	if key == shown:
		return
	shown = key
	title.text = name
	if game_title != null:
		game_title.text = name
		if lines_box != null:
			lines_box.position.y = TITLE_LINE * maxi(game_title.get_line_count(), 1)
	for c in lines.get_children():
		lines.remove_child(c)
		c.queue_free()
	for r: Array in rows:
		var l := Label.new()
		l.text = (TICK if bool(r[1]) else OPEN) + String(r[0])
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size = Vector2(line_width, 0)
		l.add_theme_font_size_override("font_size", line_size)
		if line_font != null:
			l.add_theme_font_override("font", line_font)
		l.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6) if bool(r[1]) else Color(0.95, 0.95, 0.9))
		lines.add_child(l)
	visible = true


## The meter of the quest shown at `filled` (0 .. 1; below 0: none), with its step's own words on it.
func _show_meter(quest: String, filled: float) -> void:
	if filled < 0.0:
		if meter_box != null:
			meter_box.visible = false
		return
	if meter_box == null:
		_make_meter()
	meter_box.visible = true
	meter_bar.value = filled
	meter_title.text = _text(quest, "Step%dMeter" % int((quests.get("state") as Dictionary).get(quest, -1)))


## The rift's bar (EventText.ui rift_container and greater_rift_container: its pictures and places): how full the
## rift is, and in a greater one the time spent beside it, each with its mark.
const RIFT_BAR := Rect2(21, 22, 193, 19)

func _show_rift() -> void:
	var now: Array = rift_bar.call() if rift_bar.is_valid() and dialog != null and visible else []
	if now.is_empty():
		if rift_box != null:
			rift_box.visible = false
		return
	var timed := float(now[1]) >= 0.0
	if rift_box == null or bool(rift_box.get_meta("timed")) != timed:
		_make_rift(timed)
	rift_box.visible = true
	rift_fill.value = float(now[0])
	rift_text.text = "%d%%" % int(100.0 * float(now[0]))
	if timed:
		rift_time.value = float(now[1])
		rift_mark.position.x = RIFT_BAR.position.x + RIFT_BAR.size.x * float(now[0]) - 8.5
		rift_clock.position.x = RIFT_BAR.position.x + RIFT_BAR.size.x * float(now[1]) - 8.5


func _make_rift(timed: bool) -> void:
	if rift_box != null:
		rift_box.queue_free()
	rift_box = Control.new()
	rift_box.set_meta("timed", timed)
	rift_box.custom_minimum_size = Vector2(225, 64)
	rift_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var inside := Control.new()
	inside.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rift_box.add_child(inside)
	inside.position.x = -9.0  # (the file's own place)
	var picture := func(name: String, at: Rect2) -> Control:
		var r := TextureRect.new()
		r.texture = UiDialogLib.frame("UI:" + name)
		r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		inside.add_child(r)
		r.position = at.position
		r.size = at.size
		return r
	var bar := func(name: String) -> TextureProgressBar:
		var b := TextureProgressBar.new()
		b.texture_progress = UiDialogLib.frame("UI:" + name)
		b.nine_patch_stretch = true
		b.max_value = 1.0
		b.step = 0.0
		b.mouse_filter = Control.MOUSE_FILTER_IGNORE
		inside.add_child(b)
		b.position = RIFT_BAR.position
		b.size = RIFT_BAR.size
		return b
	picture.call("TieredRifts_TimerBack", Rect2(21, 22, 194, 20))
	if timed:
		rift_time = bar.call("TieredRifts_TimeSpent")
	rift_fill = bar.call("TieredRifts_KillMeter" if timed else "TieredRifts_RiftKillMeter")
	picture.call("TieredRifts_TimerBase", Rect2(0, 0, 235, 64))
	if timed:
		rift_mark = picture.call("TieredRifts_KillMarker", Rect2(0, 4, 17, 37))
		rift_clock = picture.call("TieredRifts_TimeMarker", Rect2(0, 22, 17, 37))
		picture.call("TieredRifts_TimerTop", Rect2(13, 21, 209, 22))
	rift_text = Label.new()
	rift_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rift_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	rift_text.add_theme_font_size_override("font_size", METER_FONT_SIZE)
	if line_font != null:
		rift_text.add_theme_font_override("font", line_font)
	inside.add_child(rift_text)
	rift_text.position = RIFT_BAR.position
	rift_text.size = RIFT_BAR.size
	lines.get_parent().add_child(rift_box)
	lines.get_parent().move_child(rift_box, lines.get_index())


func _make_meter() -> void:
	meter_box = Control.new()
	meter_box.custom_minimum_size = METER_SIZE
	meter_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var frame: Texture2D = UiDialogLib.frame("Console_ObjectiveMeter_Frame")
	var fill: Texture2D = UiDialogLib.frame("Console_ObjectiveMeter_Fill_Full_Red")
	if fill != null:
		var bar := TextureProgressBar.new()
		bar.texture_progress = fill
		bar.texture_under = UiDialogLib.frame("Console_ObjectiveMeter_Fill_Empty")
		bar.nine_patch_stretch = true
		meter_bar = bar
	else:  # a game without the console's pictures: a plain bar (ours)
		var bar := ProgressBar.new()
		bar.show_percentage = false
		meter_bar = bar
	meter_bar.max_value = 1.0
	meter_bar.step = 0.0
	meter_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	meter_box.add_child(meter_bar)
	meter_bar.position = METER_BAR.position
	meter_bar.size = METER_BAR.size
	if frame != null:
		var rim := TextureRect.new()
		rim.texture = frame
		rim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		rim.mouse_filter = Control.MOUSE_FILTER_IGNORE
		meter_box.add_child(rim)
		rim.size = METER_SIZE
	meter_title = Label.new()
	meter_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	meter_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	meter_title.add_theme_font_size_override("font_size", METER_FONT_SIZE)
	if line_font != null:
		meter_title.add_theme_font_override("font", line_font)
	meter_title.clip_text = true
	meter_box.add_child(meter_title)
	meter_title.size = METER_SIZE
	lines.add_sibling(meter_box)


## " (n/m)" for the first counted objective of the step's sets, "" when none counts.
func _counts(quest: String, step: int, sets: Array) -> String:
	for si in sets.size():
		for o: Dictionary in sets[si]["objectives"]:
			var need := int(quests.call("_needed", o))
			if need > 1:
				var have := int(quests.get("progress").get("%s|%d|%d|%d" % [quest, step, si, int(o["uid"])], 0))
				return " (%d/%d)" % [mini(have, need), need]
	return ""


func _sets(info: Dictionary, step: int) -> Array:
	for st: Dictionary in info.get("steps", []):
		if int(st["uid"]) == step:
			return st["sets"]
	return []


func _objective_rows(quest: String, step: int, set_index: int, s: Dictionary, rows: Array, all_done: bool) -> void:
	for o: Dictionary in s["objectives"]:
		var raw := _raw(quest, "Objective%dDesc" % int(o["uid"]))
		if raw.is_empty():
			continue
		var need := int(quests.call("_needed", o))
		var have := int(quests.get("progress").get("%s|%d|%d|%d" % [quest, step, set_index, int(o["uid"])], 0))
		var met := all_done or have >= need
		var said := counted(raw, need if met else mini(have, need), need)  # the text's own counters
		var text := marks(said, female)
		if need > 1 and not met and said == raw:
			text += " (%d/%d)" % [mini(have, need), need]
		rows.append([text, met])


## A quest text in the viewer's language (else English), its marks resolved for the hero.
func _text(quest: String, label: String) -> String:
	return marks(_raw(quest, label), female)


## A quest text's counters filled in: {Done}, {Needed} and {Left}, in any case.
static func counted(text: String, done: int, needed: int) -> String:
	if not text.contains("{"):
		return text
	return text.replacen("{done}", str(done)).replacen("{needed}", str(needed)).replacen("{left}", str(maxi(needed - done, 0)))


## A quest's text with its marks, "" when it has none.
func _raw(quest: String, label: String) -> String:
	var list := "StringList" + char(92) + "Quest_" + quest.get_file().get_basename() + ".stl"
	var h := int(g.call("hash33", label))
	for loc: String in [locale, "enUS"]:
		if loc.is_empty():
			continue
		var name := list + "|" + loc
		if not strings.has(name):
			strings[name] = g.call("string_list", name) if g.call("has", name) else {}
		var t := String((strings[name] as Dictionary).get(h, ""))
		if not t.is_empty():
			return t
	return ""


## The game's text marks: |5male:female; picks the hero's form, {c_...}..{/c} colours are dropped.
const TextMarks := preload("res://viewer/text_marks.gd")


static func marks(text: String, is_female: bool) -> String:
	text = TextMarks.resolve(text, is_female)
	var out := ""
	var i := 0
	while i < text.length():
		if text[i] == "{":
			var close := text.find("}", i)
			if close > 0:
				i = close + 1
				continue
		out += text[i]
		i += 1
	return out.strip_edges()
