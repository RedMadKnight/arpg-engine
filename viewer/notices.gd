## A quest or an event begun or done has its own window (QuestUpdate.ui: what it is, then its name and first step), in
## the same queue. At the right a new page of lore (LoreNotify.ui, a click opens the journal) and a new look
## (TransmogUnlockNotify.ui); how long those two stay is ours.
## The game's notices in the middle of the screen (GameNotify.ui): the level reached, each skill, rune, passive and
## passive slot it opened, the checkpoint, a new artisan or follower, a new look. One at a time, none lost: each
## shows for its storyboard's length, whose keys fade it in and out. What each says is the game's (H2OLayout.stl).
extends Node

const UiDialogLib := preload("res://viewer/ui_dialog.gd")
const BOARDS := {"savepoint_splash": "savepoint_storyboard", "difficultynotify_splash": "difficultynotify_storyboard"}
const QUEST := "new_event_dlg"
const BADGE_FOR := 8.0
const BOARD := "levelup_storyboard"

var main: Node
var dialog: Control = null
var tried := false
var queue: Array = []        # [part, text, title, icon]
var showing := ""
var quest_dialog: Control = null
var badges := {}             # dialog name -> its window
var badge_left := {}         # dialog name -> seconds left


func ready_to_show() -> bool:
	if tried:
		return dialog != null
	if UiDialogLib.game == null or main.hud == null:
		return false
	tried = true
	dialog = UiDialogLib.build("GameNotify")
	if dialog == null:
		return false
	dialog.set_meta("no_tr", true)
	main.hud.add_child(dialog)
	_no_mouse(dialog)
	quest_dialog = UiDialogLib.build("QuestUpdate")
	if quest_dialog != null:
		quest_dialog.set_meta("no_tr", true)
		main.hud.add_child(quest_dialog)
		_no_mouse(quest_dialog)
	return true


## It only shows: the world under it takes the mouse (but for `buttons`).
static func _no_mouse(window: Control, buttons := false) -> void:
	var all: Array = [window]
	var i := 0
	while i < all.size():
		if all[i] is Control and not (buttons and all[i] is BaseButton):
			(all[i] as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
		all.append_array(all[i].get_children())
		i += 1


## Queues the notice `part` (a window of GameNotify.ui) with its second line, its title when the file's own is a
## pattern, and its picture. False when the game has no such notice: the caller then says it its own way.
func add(part: String, text := "", title := "", icon: Texture2D = null) -> bool:
	if not ready_to_show() or dialog.node(part) == null:
		return false
	queue.append([part, text, title, icon])
	return true


## Queues a quest's notice: `what` (New Quest, New Event, Event Complete ...), its name and the step to do.
func add_quest(what: String, name: String, step := "") -> void:
	if not name.is_empty() and ready_to_show() and quest_dialog != null:
		queue.append([QUEST, name, what, step])


## The mark at the right (`window` LoreNotify or TransmogUnlockNotify) for a while; `pressed` for a click on it.
func badge(window: String, icon: Texture2D = null, pressed := Callable()) -> void:
	if UiDialogLib.game == null or main.hud == null:
		return
	if not badges.has(window):
		var d: Control = UiDialogLib.build(window, "", [], true)
		badges[window] = d
		if d == null:
			return
		d.set_meta("no_tr", true)
		main.hud.add_child(d)
		_no_mouse(d, true)
		for b: Node in d.find_children("*", "BaseButton", true, false):
			var closes := String(b.name).to_lower().contains("close")
			if closes or pressed.is_valid():
				(b as BaseButton).pressed.connect(func() -> void:
					badge_left[window] = 0.0
					if not closes:
						pressed.call())
			else:
				(b as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	var shown: Control = badges[window]
	if shown == null:
		return
	if icon != null:
		_picture(shown.node("icon"), icon)
	for l: Node in shown.find_children("*", "Label", true, false):
		_fit(l as Label)
	_badge_shown(shown, true)
	badge_left[window] = BADGE_FOR


## Smaller letters until the longest word fits the text's box (ours: the languages' words differ in length).
static func _fit(l: Label) -> void:
	var font := l.get_theme_font("font")
	var size := l.get_theme_font_size("font_size")
	var box := l.size.x
	var text := l.text.to_upper() if l.uppercase else l.text
	for word: String in (text.split(" ") if l.autowrap_mode != TextServer.AUTOWRAP_OFF else PackedStringArray([text])):
		while size > 6 and font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > box:
			size -= 1
	l.add_theme_font_size_override("font_size", size)


static func _badge_shown(window: Control, yes: bool) -> void:
	window.visible = yes
	for c: Node in window.root_box.get_children():
		if c is Control:
			(c as Control).visible = yes


## The next one, once the world is on the screen (a quest may begin while it loads).
func _process(delta: float) -> void:
	for w: String in badge_left.keys():
		badge_left[w] = float(badge_left[w]) - delta
		if float(badge_left[w]) <= 0.0:
			badge_left.erase(w)
			_badge_shown(badges[w], false)
	if showing.is_empty() and not queue.is_empty() and main.walker != null and not bool(main.menus.call("is_loading")):
		_next()


func clear() -> void:
	queue.clear()
	if showing == QUEST:
		quest_dialog.stop("new_event")
		quest_dialog.show_node(QUEST, false)
	elif not showing.is_empty():
		dialog.stop(String(BOARDS.get(showing, BOARD)))
		dialog.show_node(showing, false)
	showing = ""


## The one shown is over; _process shows the next.
func _over() -> void:
	if not showing.is_empty():
		(quest_dialog if showing == QUEST else dialog).show_node(showing, false)
	showing = ""


func _next() -> void:
	if queue.is_empty():
		return
	var n: Array = queue.pop_front()
	showing = n[0]
	if showing == QUEST:
		quest_dialog.set_text("new_event_title", n[2])
		quest_dialog.set_text("new_event_name", n[1])
		quest_dialog.set_text("new_event_step", n[3])
		quest_dialog.show_node(QUEST, true)
		if not quest_dialog.play("new_event", false, _over):
			_over()
		return
	if not String(n[1]).is_empty() or showing.begins_with("levelup_new") and not showing.ends_with("slot"):
		dialog.set_text(showing + ".text", n[1])
	if not String(n[2]).is_empty():
		dialog.set_text(showing + ".title", n[2])
	if n[3] != null or showing in ["levelup_newskill", "levelup_newrune", "levelup_newtrait"]:  # (not the last one's)
		_picture(dialog.node(showing + ".icon"), n[3])
	dialog.show_node(showing, true)
	if not dialog.play(String(BOARDS.get(showing, BOARD)), false, _over):
		get_tree().create_timer(5.0).timeout.connect(_over)


static func _picture(at: Control, icon: Texture2D) -> void:
	if at is TextureButton:
		(at as TextureButton).texture_normal = icon
	elif at is TextureRect:
		(at as TextureRect).texture = icon
	elif at != null:
		var picture := at.get_node_or_null("Picture") as TextureRect
		if picture == null:
			picture = TextureRect.new()
			picture.name = "Picture"
			picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
			at.add_child(picture)
			picture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		picture.texture = icon
