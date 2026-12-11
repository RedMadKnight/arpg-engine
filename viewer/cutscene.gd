## The game's films: its cutscenes (Data_D3\Locale\enUS\Cutscenes\*.ogv, Ogg Theora with Vorbis
## sound) played over everything with their subtitles (the .sbt beside each: "HH:MM:SS:CC - HH:MM:SS:CC"
## then the lines, a blank line between). The game waits while one plays (the tree is paused). Esc,
## Space, Enter or a click skips the film. A film is written to user:// to be played and removed after.
## Ours: the player itself, the skip keys, the subtitle look.
extends CanvasLayer

signal finished

const FOLDER := "Data_D3\\Locale\\enUS\\Cutscenes\\"
const FILE := "user://cutscene.ogv"

var main: Node = null          # main.gd: the game folder it reads
var queue: Array = []          # film names still to play
var playing := ""
var lines: Array = []          # [[from, to, text]] of the film playing
var player: VideoStreamPlayer
var words: Label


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


## Plays the films in turn (the ones the game lacks are left out).
func play(names: Array) -> void:
	for n: Variant in names:
		if has(String(n)):
			queue.append(String(n))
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
	playing = String(queue.pop_front())
	var bytes: PackedByteArray = _game().call("read", FOLDER + playing + ".ogv")
	var f := FileAccess.open(FILE, FileAccess.WRITE)
	if f == null or bytes.is_empty():
		_next()
		return
	f.store_buffer(bytes)
	f.close()
	lines = _subtitles(FOLDER + playing + ".sbt")
	var stream := VideoStreamTheora.new()
	stream.file = FILE
	player.stream = stream
	visible = true
	words.text = ""
	get_tree().paused = true
	player.play()


func _end() -> void:
	var was := not playing.is_empty()
	playing = ""
	lines = []
	visible = false
	if FileAccess.file_exists(FILE):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(FILE))
	if was:
		get_tree().paused = false
		finished.emit()


func skip() -> void:
	if not playing.is_empty():
		_next()


func _process(_delta: float) -> void:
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
