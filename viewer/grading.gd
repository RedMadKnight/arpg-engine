## The colour correction a weather names (.wth tColorCorrection): two colour tables (64-cube textures; a
## table's texel (red, green, blue) is the colour that one becomes) and the Saturation Vignette that mixes
## them, white (the picture's middle) the first, black (its edges) the second: read off the files, whose
## second tables are the darker and paler. Drawn over the 3D picture, under the interface. Ours: a change of
## weather fades the old look out and the new one in, and a retro weather (fRetro: the 9 of the anniversary's dungeon) shows the picture in the coarse dots
## of an old screen, RETRO_LINES of them in its height (what the flag does is not in the files: its name and the
## first game's screen).
extends CanvasLayer

const FADE := 1.0  # seconds each way
const SIDE := 64

var rect: ColorRect
var tables := {}   # texture file -> ImageTexture3D (null: none)
var masks := {}
var shown: Array = []  # the three files on the picture ([] none)
var wanted: Array = []
var strength := 0.0
const RETRO_LINES := 480.0
var retro := false         # the wanted look's
var shown_retro := false
var game: Object = null


func _init() -> void:
	layer = -50
	rect = ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := ShaderMaterial.new()
	m.shader = preload("res://viewer/grading.gdshader")
	rect.material = m
	rect.visible = false
	add_child(rect)


## The look of a weather (weather_info "grading": [mask, first table, second table]; [] or a missing one:
## none), at once with `now`.
func show_look(g: Object, files: Array, now := false, dots := false) -> void:
	retro = dots
	game = g
	wanted = files if files.size() == 3 and files.all(func(f: String) -> bool: return not f.is_empty()) else []
	if now or shown.is_empty():
		_put_on()
		strength = 1.0 if now and not shown.is_empty() else 0.0
		_apply()


func _process(delta: float) -> void:
	if shown != wanted or shown_retro != retro:
		strength = maxf(strength - delta / FADE, 0.0)
		if strength <= 0.0:
			_put_on()
	elif strength < 1.0 and not shown.is_empty():
		strength = minf(strength + delta / FADE, 1.0)
	else:
		return
	_apply()


func _apply() -> void:
	rect.visible = not shown.is_empty() and strength > 0.0
	(rect.material as ShaderMaterial).set_shader_parameter("strength", strength)


func _put_on() -> void:
	shown = wanted
	shown_retro = retro
	if shown.is_empty() or game == null:
		return
	var mask := _mask(shown[0])
	var first := _table(shown[1])
	var second := _table(shown[2])
	if mask == null or first == null or second == null:
		shown = []
		wanted = []
		return
	var m := rect.material as ShaderMaterial
	m.set_shader_parameter("lines", RETRO_LINES if retro else 0.0)
	m.set_shader_parameter("mask", mask)
	m.set_shader_parameter("middle", first)
	m.set_shader_parameter("edge", second)


func _table(file: String) -> ImageTexture3D:
	if not tables.has(file):
		tables[file] = null
		var slices: Array[Image] = []
		slices.assign(game.call("texture_slices", file))
		if slices.size() != SIDE or slices[0].get_width() != SIDE or slices[0].get_height() != SIDE:
			return null
		var t := ImageTexture3D.new()
		if t.create(Image.FORMAT_RGBA8, SIDE, SIDE, SIDE, false, slices) == OK:
			tables[file] = t
	return tables[file]


func _mask(file: String) -> Texture2D:
	if not masks.has(file):
		var im: Image = game.call("texture", file)
		masks[file] = ImageTexture.create_from_image(im) if im != null else null
	return masks[file]
