## The game's own fonts and text styles: a font file (.fnt) holds pre-rendered glyph atlases for a
## fixed set of point sizes; each becomes a bitmap FontFile (one per font and size, built once). A
## dialog (.ui) names the font, size, colour and case of its text controls; text_style() reads one.
## One instance keeps what it built (journal.gd holds it).
extends RefCounted

const CANVAS_HEIGHT := 720.0  # the dialogs' reference canvas (960 x 720), scaled to the screen
const HD := 2                 # a size's resolution flags: bit 1 = the 720-line entries
const ATT_FONT := 58
const ATT_FONT_SIZE := 59
const ATT_FOREGROUND := 51
const ATT_ALL_CAPS := 64
const ATT_TEXT := 65

static var locale := ""  # main.gd: the player's language; a font has a copy of its own for some (their letters)
var _fonts := {}    # "name|point size" -> FontFile (null when the font is missing)
var _infos := {}    # name -> font_info
var _dialogs := {}  # dialog name -> {path: control}


## The game font `name` (Serif, SansSerif, ExocetLight, Script) for text `px` pixels high: its 720-line
## size nearest above (else the largest), as a bitmap font scaled to any size. Null when absent.
func font(g: Object, name: String, px: float) -> FontFile:
	if g == null or name.is_empty():
		return null
	var key := name.to_lower() + "|" + locale
	if not _infos.has(key):
		var file := "Font\\%s.fnt" % name
		_infos[key] = g.call("font_info", file + "|" + locale if bool(g.call("has", file + "|" + locale)) else file)
	var info: Dictionary = _infos[key]
	var sizes: Array = info.get("sizes", [])
	var best: Dictionary = {}
	for s: Dictionary in sizes:
		if int(s["resolution"]) & HD == 0:
			continue
		var p := float(s["point_size"])
		if best.is_empty() or (p >= px and (float(best["point_size"]) < px or p < float(best["point_size"]))) \
				or (p < px and float(best["point_size"]) < p):
			best = s
	if best.is_empty():
		return null
	var cache := "%s|%s" % [key, best["point_size"]]
	if not _fonts.has(cache):
		_fonts[cache] = _build(info, best)
	return _fonts[cache]


func _build(info: Dictionary, s: Dictionary) -> FontFile:
	var atlases: Array = info.get("atlases", [])
	var px := int(round(float(s["height"])))
	var size := Vector2i(px, 0)
	var f := FontFile.new()
	f.fixed_size = px
	f.fixed_size_scale_mode = TextServer.FIXED_SIZE_SCALE_ENABLED
	f.set_cache_ascent(0, px, float(s["ascender"]))
	f.set_cache_descent(0, px, -float(s["descender"]))
	var local := {}  # atlas index -> its texture index in this font
	for gl: Dictionary in s["glyphs"]:
		var code := int(gl["code"])
		f.set_glyph_advance(0, px, code, Vector2(float(gl["advance"]), 0))
		var a := int(gl["atlas"])
		var fr := int(gl["frame"])
		if a < 0 or a >= atlases.size() or fr < 0 or fr >= (atlases[a]["frames"] as Array).size():
			continue
		var image: Image = atlases[a].get("image")
		if image == null:
			continue
		if not local.has(a):
			local[a] = local.size()
			f.set_texture_image(0, size, local[a], _coverage(image))
		var r: Rect2 = atlases[a]["frames"][fr]
		f.set_glyph_texture_idx(0, size, code, local[a])
		f.set_glyph_uv_rect(0, size, code, r)
		f.set_glyph_size(0, size, code, r.size)
		f.set_glyph_offset(0, size, code, Vector2(float(gl["bearing"].x), -float(gl["bearing"].y)))
	for k: Dictionary in s.get("kernings", []):
		f.set_kerning(0, px, Vector2i(int(k["first"]), int(k["second"])), Vector2(float(k["x"]), 0))
	return f


## An atlas's coverage as white with that alpha.
static func _coverage(image: Image) -> Image:
	if ClassDB.class_has_method("D3Game", "white_alpha"):  # (5 to 10 ms an atlas below)
		return ClassDB.class_call_static("D3Game", "white_alpha", image)
	var src := image.get_data()
	var out := PackedByteArray()
	out.resize(src.size() * 2)
	for i in src.size():
		out[2 * i] = 255
		out[2 * i + 1] = src[i]
	return Image.create_from_data(image.get_width(), image.get_height(), false, Image.FORMAT_LA8, out)


## A text control's look in dialog `dialog` (UI\<dialog>.ui), by its full dot path: {font (FontFile or
## null), size (pixels on a screen `height` high), color, caps, text (its string key "List:Label")}.
## Empty when the dialog or control is missing.
func text_style(g: Object, dialog: String, path: String, height: float) -> Dictionary:
	if g == null:
		return {}
	if not _dialogs.has(dialog):
		var by_path := {}
		var d: Dictionary = g.call("ui_info", "UI\\%s.ui" % dialog)
		for c: Dictionary in d.get("controls", []):
			by_path[String(c["path"]).to_lower()] = c
		_dialogs[dialog] = by_path
	var c: Dictionary = _dialogs[dialog].get(path.to_lower(), {})
	if c.is_empty():
		return {}
	var strings: Dictionary = c["attributes"]["strings"]
	var ints: Dictionary = c["attributes"]["ints"]
	var px := float(ints.get(ATT_FONT_SIZE, 12)) * height / CANVAS_HEIGHT
	var out := {
		"font": font(g, String(strings.get(ATT_FONT, "")), px),
		"size": maxi(int(round(px)), 8),
		"caps": int(ints.get(ATT_ALL_CAPS, 0)) == 1,
		"text": String(strings.get(ATT_TEXT, "")),
	}
	if ints.has(ATT_FOREGROUND):
		var argb := int(ints[ATT_FOREGROUND]) & 0xFFFFFFFF
		out["color"] = Color8((argb >> 16) & 255, (argb >> 8) & 255, argb & 255, (argb >> 24) & 255)
	return out


## Applies text_style() to a label.
static func style_label(label: Label, style: Dictionary) -> void:
	if style.is_empty():
		return
	if style["font"] != null:
		label.add_theme_font_override("font", style["font"])
	label.add_theme_font_size_override("font_size", style["size"])
	label.uppercase = style["caps"]
	if style.has("color"):
		label.add_theme_color_override("font_color", style["color"])
	label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.75))
