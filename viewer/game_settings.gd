## The Game Settings window (BattleNetGameSettings.ui) of the hero screen: the mode of the game to be
## played, Campaign or Adventure Mode, and its difficulty. Save & Close keeps them, Play starts the
## chosen hero with them. The mode is remembered (setting "game_mode": 0 campaign, 1 Adventure Mode;
## the same row stands on the options' Gameplay page), the difficulty is for the hero's next game.
##
## Ours: no Challenge Rifts (shown locked), no public games, tags or party; Adventure Mode is open from
## the start (the game asks for a finished campaign); a click on a mode chooses it.
extends RefCounted

const UiDialogLib := preload("res://viewer/ui_dialog.gd")
const HIDDEN := ["publicgamebutton", "privategamebutton", "taglist", "storytagslabel", "adventuretagslabel",
		"unnamed52", "unnamed65", "totalplayers", "changequest", "changequestbutton"]
const GROUPS := {"": "storymodecontent", "adventure": "adventuremodecontent"}
const DIM := Color(0.5, 0.5, 0.5)

var menus: Control = null            # menus.gd
var window: Control = null
var mode := ""                       # as picked in the window, kept on Save & Close or Play
var level := 0


## The nodes of the window's group `group` named `leaf` (both modes have a difficulty of their own).
func _of(group: String, leaf: String) -> Control:
	for k: String in window.nodes:
		if k.contains(group) and k.get_slice(".", k.get_slice_count(".") - 1) == leaf:
			return window.nodes[k]
	return null


func _text(node: Control, text: String) -> void:
	if node is Label:
		(node as Label).text = text
	elif node != null:
		for c in node.get_children():
			if c is Label:
				(c as Label).text = text


func _build() -> bool:
	if window != null:
		return true
	if UiDialogLib.game == null:
		return false
	window = UiDialogLib.build("BattleNetGameSettings")
	if window == null:
		return false
	window.set_meta("no_tr", true)
	(menus.get("heroes_screen") as Control).add_child(window)
	window.set_text("playgame", String(menus.call("tr_word", "Play")))
	window.on("closebutton", func() -> void: window.visible = false)
	window.on("saveandclose", func() -> void:
		_keep()
		window.visible = false
		menus.call("open_heroes"))
	window.on("playgame", func() -> void:
		_keep()
		window.visible = false
		menus.call("play_chosen"))
	for pair: Array in [["storymodebutton", ""], ["adventuremodebutton", "adventure"]]:
		var b := Button.new()  # over the mode's picture, so that a pad's cursor finds it too
		b.flat = true
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(func() -> void:
			mode = pair[1]
			show_state())
		window.place(b, window.canvas_rect(pair[0]))
	for m: String in GROUPS:
		var change := _of(GROUPS[m], "changedifficultybutton") as BaseButton
		if change != null:
			change.pressed.connect(_change_difficulty)
	return true


func _change_difficulty() -> void:
	menus.call("pick_difficulty", level, _open_to, func(i: int) -> void:
		level = i
		show_state())


## Whether the hero may start a game at difficulty `i` (main.gd's level rule; any step from the last one).
func _open_to(i: int) -> bool:
	var main: Node = menus.get("main")
	return main == null or bool(main.call("difficulty_for_level", i, int((menus.get("chosen_hero") as Dictionary).get("level", 1))))


func _keep() -> void:
	menus.call("set_game_mode", mode)
	var hero: Dictionary = menus.get("chosen_hero")
	menus.set("next_difficulty", {"hero": String(hero.get("id", "")), "level": level})


## The window for the chosen hero.
func open() -> void:
	if (menus.get("chosen_hero") as Dictionary).is_empty() or not _build():
		return
	mode = String(menus.get("game_mode"))
	level = int(menus.call("start_difficulty", menus.get("chosen_hero")))
	window.get_parent().move_child(window, -1)
	window.visible = true
	show_state()


func show_state() -> void:
	for n: String in HIDDEN:
		for k: String in window.nodes:
			if k.get_slice(".", k.get_slice_count(".") - 1) == n:
				(window.nodes[k] as Control).visible = false
	window.show_node("adventurelocked", false)
	window.show_node("challengeriftslocked", true)
	window.show_node("challengemodecontent", false)
	var hero: Dictionary = menus.get("chosen_hero")
	for m: String in GROUPS:
		window.show_node(GROUPS[m], m == mode)
		var icon := _of(GROUPS[m], "difficultyicon") as TextureRect
		if icon != null:
			icon.texture = menus.call("_emblem", level, true)
			icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		_text(_of(GROUPS[m], "difficultyvalue"), String(menus.call("difficulty_name", level)))
	for pair: Array in [["storymodebutton", ""], ["adventuremodebutton", "adventure"]]:
		var pic: Control = window.node(pair[0])
		if pic != null:
			pic.modulate = Color.WHITE if pair[1] == mode else DIM
	window.set_text("currentactvalue", String(menus.call("tr_word",
			["Act I", "Act II", "Act III", "Act IV", "Act V"][clampi(int(hero.get("act", 0)), 0, 4)])))
	window.set_text("currentquestvalue", String(menus.call("_last_quest_title", hero)))
	for n: String in ["currentquestdesc", "currentqueststeptitle", "currentqueststepdesc"]:
		window.set_text(n, "")
