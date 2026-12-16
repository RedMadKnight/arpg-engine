## The game's films: its cutscenes (Data_D3\Locale\enUS\Cutscenes\*.ogv, Ogg Theora with Vorbis
## sound) played over everything with their subtitles (the .sbt beside each: "HH:MM:SS:CC - HH:MM:SS:CC"
## then the lines, a blank line between). The game waits while one plays (the tree is paused). Esc,
## Space, Enter or a click skips the film. A film is written to user:// to be played and removed after.
## Also: a film looped behind a screen (the class's Hero_Create_* film behind Create New Hero) and the
## list of the story's films to watch again (Cinematics on the main screen).
## Ours: the player itself, the skip keys, the subtitle look, the list.
extends CanvasLayer

signal finished

const FOLDER := "Data_D3\\Locale\\enUS\\Cutscenes\\"
const FILE := "user://cutscene.ogv"
const BACKDROP_FILE := "user://backdrop.ogv"
## The films the Cinematics list offers (ours: the game's story films by their names, the classes'
## endings and the anniversary's two).
const LISTED := ["Cinematic_1_Intro", "Cinematic_2_DOC", "Cinematic_3_BlackSoulstone", "Cinematic_4_HeavensGate",
		"Cinematic_5_Outro", "Cinematic_6_Intro", "Cinematic_6_Intro_nl"]

## An interstitial fades in over this many seconds (ours).
const FADE_IN := 1.0

var main: Node = null          # main.gd: the game folder it reads
var queue: Array = []          # [film name, audio track, subtitles' name] still to play
var playing := ""
var lines: Array = []          # [[from, to, text]] of the film playing
var player: VideoStreamPlayer
var words: Label
var backdrop: VideoStreamPlayer = null   # the film looped behind a screen
var backdrop_film := ""
var backdrop_watch: Control = null      # the screen it belongs to: stopped once that is hidden
var list_panel: PanelContainer = null
var list_open := false


func _ready() -> void:
	layer = 120
	process_mode = Node.PROCESS_MODE_ALWAYS
	var back := ColorRect.new()
	back.color = Color.BLACK
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	back.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(back)
	player = VideoStreamPlayer.new()
	player.set_anchors_preset(Control.PRESET_FULL_RECT)
	player.expand = true
	player.mouse_filter = Control.MOUSE_FILTER_IGNORE
	player.process_mode = Node.PROCESS_MODE_ALWAYS
	player.finished.connect(_next)
	add_child(player)
	words = Label.new()
	words.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	words.offset_top = -110.0
	words.offset_bottom = -30.0
	words.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	words.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	words.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	words.add_theme_font_size_override("font_size", 22)
	words.add_theme_color_override("font_outline_color", Color.BLACK)
	words.add_theme_constant_override("outline_size", 6)
	add_child(words)
	visible = false


func _game() -> Object:
	return main.call("_native_game") if main != null else null


## Whether the game has the film `name` (without folder or extension).
func has(name: String) -> bool:
	var g := _game()
	return g != null and g.call("has", FOLDER + name + ".ogv")


## Plays the films in turn (the ones the game lacks are left out): each a film's name (its first audio
## track, its own subtitles), or [name, audio track, subtitles' name] (an interstitial's voice and its
## subtitles, main.gd _interstitial).
func play(names: Array) -> void:
	for n: Variant in names:
		var entry: Array = n if n is Array else [String(n), 0, String(n)]
		if has(String(entry[0])):
			queue.append(entry)
	if playing.is_empty():
		_next()


func is_playing() -> bool:
	return not playing.is_empty()


func _next() -> void:
	player.stop()
	player.stream = null
	if queue.is_empty():
		_end()
		return
	var entry: Array = queue.pop_front()
	playing = String(entry[0])
	var bytes: PackedByteArray = _game().call("read", FOLDER + playing + ".ogv")
	var f := FileAccess.open(FILE, FileAccess.WRITE)
	if f == null or bytes.is_empty():
		_next()
		return
	f.store_buffer(bytes)
	f.close()
	lines = _subtitles(FOLDER + String(entry[2]) + ".sbt")
	if lines.is_empty() and String(entry[2]) != playing:  # without the voice's own: the film's (ours)
		lines = _subtitles(FOLDER + playing + ".sbt")
	var stream := VideoStreamTheora.new()
	stream.file = FILE
	player.stream = stream
	player.audio_track = int(entry[1])  # the Vorbis stream of the voice (an interstitial's class and sex)
	player.modulate = Color.WHITE
	if playing.begins_with("Interstitial_"):  # interstitials fade in
		player.modulate = Color(1, 1, 1, 0)
		create_tween().tween_property(player, "modulate:a", 1.0, FADE_IN)
	visible = true
	player.visible = true
	if list_panel != null:
		list_panel.visible = false
	words.text = ""
	get_tree().paused = true
	player.play()


func _end() -> void:
	var was := not playing.is_empty()
	playing = ""
	lines = []
	visible = list_open
	player.visible = not list_open
	if list_open:
		list_panel.visible = true  # back to the list the film was chosen from
	if FileAccess.file_exists(FILE):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(FILE))
	if was:
		get_tree().paused = false
		finished.emit()


func skip() -> void:
	if not playing.is_empty():
		_next()


func _process(_delta: float) -> void:
	if backdrop != null and backdrop_watch != null and not backdrop_watch.is_visible_in_tree():
		stop_backdrop()
	if playing.is_empty():
		return
	var t := player.stream_position
	var text := ""
	for l: Array in lines:
		if t >= float(l[0]) and t <= float(l[1]):
			text = String(l[2])
			break
	if words.text != text:
		words.text = text


func _input(event: InputEvent) -> void:
	if playing.is_empty():
		var esc := event as InputEventKey
		if list_panel != null and list_panel.visible and esc != null and esc.pressed and esc.keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			close_list()
		return
	var key := event as InputEventKey
	var click := event as InputEventMouseButton
	if (key != null and key.pressed and not key.echo and key.keycode in [KEY_ESCAPE, KEY_SPACE, KEY_ENTER]) \
			or (click != null and click.pressed):
		get_viewport().set_input_as_handled()
		skip()


## The .sbt beside a film: [[from, to, text]] in seconds.
func _subtitles(name: String) -> Array:
	var out := []
	var g := _game()
	if g == null or not g.call("has", name):
		return out
	var text := (g.call("read", name) as PackedByteArray).get_string_from_utf8().replace("\r", "")
	for block: String in text.split("\n\n", false):
		var rows := block.strip_edges().split("\n")
		if rows.size() < 2 or not rows[0].contains(" - "):
			continue
		var span := rows[0].split(" - ")
		var said := "\n".join(rows.slice(1))
		out.append([_seconds(span[0]), _seconds(span[1]), said])
	return out


func _seconds(stamp: String) -> float:
	var p := stamp.strip_edges().split(":")
	if p.size() < 4:
		return 0.0
	return int(p[0]) * 3600.0 + int(p[1]) * 60.0 + int(p[2]) + int(p[3]) / 100.0


# --- a film behind a screen ---

## Loops the film `name` behind `parent`'s children from `index` on, while `watch` is shown.
func loop_behind(parent: Control, index: int, name: String, watch: Control) -> void:
	if name == backdrop_film and backdrop != null:
		return
	stop_backdrop()
	if not has(name):
		return
	var f := FileAccess.open(BACKDROP_FILE, FileAccess.WRITE)
	if f == null:
		return
	f.store_buffer(_game().call("read", FOLDER + name + ".ogv"))
	f.close()
	backdrop = VideoStreamPlayer.new()
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.expand = true
	backdrop.loop = true
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var stream := VideoStreamTheora.new()
	stream.file = BACKDROP_FILE
	backdrop.stream = stream
	parent.add_child(backdrop)
	parent.move_child(backdrop, mini(index, parent.get_child_count() - 1))
	backdrop_film = name
	backdrop_watch = watch
	backdrop.play()


func stop_backdrop() -> void:
	if backdrop != null:
		backdrop.stop()
		backdrop.queue_free()
	backdrop = null
	backdrop_film = ""
	backdrop_watch = null
	if FileAccess.file_exists(BACKDROP_FILE) and is_inside_tree():
		# once the player is gone (it keeps the file open until freed)
		get_tree().create_timer(0.5, true).timeout.connect(func() -> void:
			if backdrop == null and FileAccess.file_exists(BACKDROP_FILE):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(BACKDROP_FILE)))


# --- the Cinematics list ---

## The films to watch again, `hero_films` (the hero's own endings) after the story's.
func open_list(hero_films: Array) -> void:
	if list_panel == null:
		list_panel = PanelContainer.new()
		list_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
		list_panel.custom_minimum_size = Vector2(460, 520)
		list_panel.position -= list_panel.custom_minimum_size * 0.5
		add_child(list_panel)
		var box := VBoxContainer.new()
		list_panel.add_child(box)
		var title := Label.new()
		title.text = "Cinematics"
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		title.add_theme_font_size_override("font_size", 26)
		box.add_child(title)
		var items := ItemList.new()
		items.name = "Films"
		items.size_flags_vertical = Control.SIZE_EXPAND_FILL
		items.item_activated.connect(func(i: int) -> void: play([String(items.get_item_metadata(i))]))
		box.add_child(items)
		var close := Button.new()
		close.text = "Close"
		close.pressed.connect(close_list)
		box.add_child(close)
	var list := list_panel.find_child("Films", true, false) as ItemList
	list.clear()
	for name: String in LISTED + hero_films:
		if has(name):
			var i := list.add_item(name.trim_prefix("Cinematic_").replace("_", " "))
			list.set_item_metadata(i, name)
	list_open = true
	list_panel.visible = true
	player.visible = false
	visible = true


func close_list() -> void:
	list_open = false
	if list_panel != null:
		list_panel.visible = false
	if playing.is_empty():
		visible = false
