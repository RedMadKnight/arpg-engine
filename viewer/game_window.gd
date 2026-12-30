## What the windows drawn on the game's own dialogs share (cube_window.gd, rift_window.gd): pictures, lines and
## buttons of ours put on a dialog's canvas for the state shown, all taken away again before the next is drawn.
extends Control

const UiDialogLib := preload("res://viewer/ui_dialog.gd")

var made: Array = []


func _clear() -> void:
	for c: Control in made:
		if is_instance_valid(c):
			c.queue_free()
	made.clear()


func _put(on: Control, c: Control, rect: Rect2) -> void:
	on.place(c, rect)
	made.append(c)


func _picture(on: Control, texture: Texture2D, rect: Rect2, dim := false) -> void:
	if texture == null:
		return
	var r := TextureRect.new()
	r.texture = texture
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if dim:
		r.modulate = Color(0.35, 0.35, 0.35)
	_put(on, r, rect)


func _line(on: Control, text: String, rect: Rect2, size_px: int, colour: Color, how := HORIZONTAL_ALIGNMENT_CENTER) -> void:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = how
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", size_px)
	l.add_theme_color_override("font_color", colour)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_put(on, l, rect)


func _press(on: Control, rect: Rect2, action: Callable, tip := "") -> Button:
	var b := Button.new()
	for s: String in ["normal", "pressed", "disabled"]:
		b.add_theme_stylebox_override(s, StyleBoxEmpty.new())
	var over := StyleBoxFlat.new()
	over.bg_color = Color(1.0, 0.85, 0.5, 0.12)
	b.add_theme_stylebox_override("hover", over)
	b.add_theme_stylebox_override("focus", over)
	b.tooltip_text = tip
	b.pressed.connect(action)
	_put(on, b, rect)
	return b
