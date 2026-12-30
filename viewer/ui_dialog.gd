extends Control
## One of the game's own dialogs (UI\<name>.ui, D3Game.ui_info) built as controls: its windows with
## their images (texture frames named "UI:<frame>", found in the 2DUI atlases by the frame name's
## hash: h = h * 33 + byte), buttons with their four state images, texts in the game's fonts and
## colours (their string keys "List:Label" looked up in the hero's language), progress bars, stack
## panels and the named styles, templates and child specs that dress them. The dialog is laid out on
## its 960 x 720 canvas, scaled to the window's height and placed by its anchor (left, right, centred);
## images anchored "Stretch" span the window's width. What the game's code draws itself (3-D actors in
## the UI, item icons, tooltips) is left out; the screen that uses a dialog fills it through node(),
## set_text(), set_value() and on().

signal clicked(name: String)

const GameFonts := preload("res://viewer/game_fonts.gd")
const TextMarks := preload("res://viewer/text_marks.gd")
const MenusScript := preload("res://viewer/menus.gd")
const CANVAS := Vector2(960, 720)
const FRAME_CACHE := "user://ui_frames.json"  # the frame index, built once (ours)

# control types (UIT_*)
const T_WINDOW := 2
const T_BUTTON := 3
const T_TEXT := 4
const T_TEXT_AREA := 25  # a scrolled text: a wrapped label (ours: no scroll)
const T_PROGRESS := 12
const T_BLINKER := 28
const T_STACK := 38
const T_STORYBOARD := 45
const T_HOTBAR := 33
# attributes (ATT_*, Switch numbering)
const A_TEMPLATE := 1
const A_ACTIVE := 2
const A_L_ABS := 3
const A_T_ABS := 4
const A_L := 7
const A_T := 8
const A_W := 9
const A_H := 10
const A_ALPHA := 15
const A_MASK := 32
const A_SHADER := 139
const A_IMAGE := 16
const A_IMAGE_OVER := 17
const A_IMAGE_PRESSED := 18
const A_IMAGE_DISABLED := 19
const A_ONCLICK := 41
const A_INSET_LEFT := 47
const A_INSET_TOP := 48
const A_INSET_RIGHT := 49
const A_INSET_BOTTOM := 50
const A_FOREGROUND := 51
const A_SHADOW := 52
const A_FONT := 58
const A_FONT_SIZE := 59
const A_JUSTIFY := 61
const A_JUSTIFY_V := 62
const A_CAPS := 64
const A_TEXT := 65
const A_PROGRESS_VERTICAL := 85
const A_PROGRESS_FILL := 91
const A_PROGRESS_EMPTY := 92
const A_EATS_CLICKS := 102
const A_WORDWRAP := 114
const A_ANCHOR := 140
const A_STACK_HORIZONTAL := 153
const A_STACK_SPACING := 155
const A_STYLE := 157
const A_XML_TEMPLATE := 158
const A_CENTER := 209
const A_FIT_TEXT := 171  # ours, read from the files: a window with no width in a horizontal stack that
# holds a text and has this set (SkillPane's section headers between their two caps) is as wide as its
# text and insets; elsewhere (171 is common) it keeps the width it had
const A_MIRROR_X := 211
const A_LENGTH := 184         # a storyboard's length, seconds (its keys' times run 0..1)
# a blinker's: whether it pulses, the alpha it falls to, its turning (degrees a second), its pulses a second. Read
# from their values over all dialogs (names not known: the loading arrow has 1 and -360, the slow rings 0.3 pulses)
const A_BLINKS := 200
const A_BLINK_LOW := 201
const A_BLINK_TURN := 202
const A_BLINK_RATE := 203
const BLINK_RATE := 1.0       # ours: where the file gives none
# what a storyboard's track drives (the bindings' property)
const P_LEFT := 0
const P_TOP := 1
const P_WIDTH := 2
const P_HEIGHT := 3
const P_PLACE := 4            # left and top at once
const P_SIZE := 5             # width and height at once
const P_ALPHA := 6            # 0..255

static var game: Object = null
static var locale := "enUS"
static var fonts: RefCounted = null
static var _frames := {}    # frame name hash -> [atlas name, frame index]
static var _dialogs := {}   # dialog name -> {"children": {parent path: [controls]}, "by_path", "styles"}
static var _lists := {}

var dialog := ""
var root_box: Control       # the 960 x 720 canvas, scaled
var nodes := {}             # lower-case full path and short name -> Control
var skipped := {}           # lower-case names left out
var boards := {}            # storyboard's lower-case name -> {length, moves: [[node, property, scale, keys, offset]]}
var playing := {}           # storyboard's name -> {t, loop, done}
var blinking: Array = []    # [node, low, turn, rate]
var blinkers := false       # whether the pulsing pictures (type 28) are drawn: only where the code knows them
var _anchored: Array = []   # [node, anchor, canvas x, canvas width]


## Sets the game and language every dialog is built for, and the game's SansSerif as the font of
## every control that names none.
static func setup(g: Object, text_locale: String) -> void:
	game = g
	locale = text_locale
	TextMarks.game = g
	TextMarks.locale = text_locale
	if fonts == null:
		fonts = GameFonts.new()
	var f: FontFile = fonts.call("font", g, "SansSerif", 18.0)
	if f != null and ThemeDB.fallback_font != f:
		if f.fallbacks.is_empty() and ThemeDB.fallback_font != null:
			f.fallbacks = [ThemeDB.fallback_font]  # what the game's font has no glyph for
		ThemeDB.fallback_font = f


## The dialog `name` built (null when the game has none). `root`: the path of the control to build
## from (its own dialog's root when ""). `skip`: names of controls left out (what the game offers and
## the engine does not); a stack panel closes up over them.
## `with_blinkers`: its pulsing and turning pictures too (most are signs of something new, shown by code).
static func build(name: String, root := "", skip: Array = [], with_blinkers := false) -> Control:
	var d := _dialog(name)
	if d.is_empty():
		return null
	var top: Dictionary = {}
	if root.is_empty():
		var roots: Array = (d["children"] as Dictionary).get("", [])
		if roots.is_empty():
			return null
		top = roots[0]
	else:
		top = (d["by_path"] as Dictionary).get(root.to_lower(), {})
		if top.is_empty():
			return null
	var dlg: Control = load("res://viewer/ui_dialog.gd").new()
	dlg.dialog = name
	dlg.blinkers = with_blinkers
	for s: String in skip:
		dlg.skipped[s.to_lower()] = true
	dlg._make_tree(top)
	return dlg


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	get_viewport().size_changed.connect(_layout)
	_layout()


static func _dialog(name: String) -> Dictionary:
	if _dialogs.has(name):
		return _dialogs[name]
	var out := {}
	if game != null:
		var info: Dictionary = game.call("ui_info", "UI" + char(92) + name + ".ui")
		if not info.is_empty():
			var children := {}
			var by_path := {}
			for c: Dictionary in info["controls"]:
				var parent := String(c["parent"]).to_lower()
				if not children.has(parent):
					children[parent] = []
				(children[parent] as Array).append(c)
				by_path[String(c["path"]).to_lower()] = c
			var styles := {}
			for s: Dictionary in info["styles"]:
				styles[String(s["name"]).to_lower()] = s
			out = {"children": children, "by_path": by_path, "styles": styles}
	_dialogs[name] = out
	return out


static func _flat(attributes: Dictionary) -> Dictionary:
	var out := {}
	for kind: String in ["strings", "ints", "floats"]:
		var part: Dictionary = attributes.get(kind, {})
		for k: Variant in part:
			out[int(k)] = part[k]
	return out


## A reference to another dialog's thing ("Dialog:path") or this one's: [dialog, path].
func _split(ref: String) -> Array:
	var colon := ref.find(":")
	return [ref.substr(0, colon), ref.substr(colon + 1)] if colon > 0 else [dialog, ref]


func _style(ref: String) -> Dictionary:
	var p := _split(ref)
	return (_dialog(p[0]).get("styles", {}) as Dictionary).get(String(p[1]).to_lower(), {})


## A control's attributes: its named style's, its template's, then its own, then what child specs of
## the ones above it set for it (`specs`: relative path -> flat attributes).
func _attributes(c: Dictionary, specs: Dictionary) -> Dictionary:
	var own := _flat(c["attributes"])
	var out := {}
	if own.has(A_XML_TEMPLATE):
		var t := _template(String(own[A_XML_TEMPLATE]))
		if not t.is_empty():
			out.merge(_attributes(t[1], {}), true)
			out.erase(A_TEMPLATE)
	if own.has(A_STYLE):
		out.merge(_flat(_style(String(own[A_STYLE])).get("attributes", {})), true)
	out.merge(own, true)
	var mine: Variant = specs.get(String(c["name"]).to_lower())
	if mine != null:
		out.merge(mine, true)
	return out


## A template's control: [its dialog, the control], or [] when missing.
func _template(ref: String) -> Array:
	var p := _split(ref)
	var c: Dictionary = (_dialog(p[0]).get("by_path", {}) as Dictionary).get(String(p[1]).to_lower(), {})
	return [] if c.is_empty() else [p[0], c]


## A control's children: its template's (from the template's dialog) and its own, with the child
## specs that reach them: [[dialog, control, specs], ...].
func _children(source: String, c: Dictionary, attrs: Dictionary, specs: Dictionary) -> Array:
	var out: Array = []
	var below := {}  # what the specs on this control and above say for the paths under it
	var name := String(c["name"]).to_lower() + "."
	for path: String in specs:
		if path.begins_with(name):
			below[path.substr(name.length())] = specs[path]
	var spec_lists: Array = [c.get("child_specs", [])]
	if attrs.has(A_STYLE):
		spec_lists.append(_style(String(attrs[A_STYLE])).get("child_specs", []))
	for list: Array in spec_lists:
		for s: Dictionary in list:
			var key := String(s["path"]).to_lower()
			below[key] = _flat(s["attributes"]).merged(below.get(key, {}), true)
	var own := _flat(c["attributes"])
	if own.has(A_XML_TEMPLATE):
		var t := _template(String(own[A_XML_TEMPLATE]))
		if not t.is_empty():
			var tc: Dictionary = t[1]
			for child: Dictionary in (_dialog(t[0])["children"] as Dictionary).get(String(tc["path"]).to_lower(), []):
				out.append([t[0], child, below])
	for child: Dictionary in (_dialog(source)["children"] as Dictionary).get(String(c["path"]).to_lower(), []):
		out.append([source, child, below])
	return out


func _make_tree(top: Dictionary) -> void:
	root_box = Control.new()
	root_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_box.size = CANVAS
	add_child(root_box)
	var attrs := _attributes(top, {})
	root_box.set_meta("anchor", String(attrs.get(A_ANCHOR, "Center")).to_lower())
	var side := _side(String(attrs.get(A_ANCHOR, "Center")).to_lower())
	_make(dialog, top, {}, root_box, Rect2(Vector2.ZERO, CANVAS), "", side, true)


## The storyboards that move a control: each binding names a track, "^dialog.Board.Track".
func _bind(source: String, node: Control, animation: Dictionary, offset: Vector2) -> void:
	for b: Dictionary in animation.get("bindings", []):
		var path := String(b["animation"]).trim_prefix("^")
		var cut := path.rfind(".")
		var board: Dictionary = (_dialog(source)["by_path"] as Dictionary).get(path.left(cut).to_lower(), {})
		if cut < 0 or not board.has("animation"):
			continue
		var all: Dictionary = board["animation"]
		for t: Dictionary in all["tracks"]:
			if String(t["name"]) != path.substr(cut + 1):
				continue
			var kind: Array = all[["ints", "floats", "points"][clampi(int(t["type"]), 0, 2)]]
			var keys := kind.slice(maxi(int(t["first"]), 0), mini(int(t["last"]), kind.size())).filter(func(k: Array) -> bool:
				return is_finite(float(k[0])))
			if keys.is_empty():
				break
			var name := String(board["name"]).to_lower()
			if not boards.has(name):
				boards[name] = {"length": float((board["attributes"]["floats"] as Dictionary).get(A_LENGTH, 0.0)), "moves": []}
			(boards[name]["moves"] as Array).append([node, int(b["property"]), float(b["scale"]), keys, offset])
			break


## Plays a storyboard of the dialog's from its start (`loop`: over and over, until stop()); `done` is called at its
## end. False when the dialog has none of that name.
func play(board: String, loop := false, done := Callable()) -> bool:
	var name := board.to_lower()
	if not boards.has(name):
		return false
	playing[name] = {"t": 0.0, "loop": loop, "done": done}
	_pose(name, 0.0)
	set_process(true)
	return true


func stop(board: String) -> void:
	playing.erase(board.to_lower())


## A storyboard's controls as they are at `at` of its length (0..1).
func _pose(board: String, at: float) -> void:
	for m: Array in boards[board]["moves"]:
		var node: Control = m[0]
		if not is_instance_valid(node):
			continue
		var v: Variant = keyed(m[3], at)
		var s: float = m[2]
		var offset: Vector2 = m[4]
		match int(m[1]):
			P_LEFT: node.position.x = offset.x + float(v) * s
			P_TOP: node.position.y = offset.y + float(v) * s
			P_WIDTH: node.size.x = float(v) * s
			P_HEIGHT: node.size.y = float(v) * s
			P_PLACE: node.position = offset + (v as Vector2) * s
			P_SIZE: node.size = (v as Vector2) * s
			P_ALPHA: node.modulate.a = clampf(float(v) / 255.0, 0.0, 1.0)


## The value of a track's keys [[time, value], ...] at `at`: straight from key to key, the ends held.
static func keyed(keys: Array, at: float) -> Variant:
	for i in keys.size():
		if at < float(keys[i][0]):
			if i == 0:
				break
			var a: Array = keys[i - 1]
			var b: Array = keys[i]
			var f := (at - float(a[0])) / maxf(float(b[0]) - float(a[0]), 0.000001)
			if a[1] is Vector2:
				return (a[1] as Vector2).lerp(b[1], f)
			return lerpf(float(a[1]), float(b[1]), f)
	return keys[0][1] if at < float(keys[0][0]) else keys[-1][1]


func _process(delta: float) -> void:
	for name: String in playing.keys():
		var p: Dictionary = playing[name]
		var length: float = maxf(float(boards[name]["length"]), 0.001)
		p["t"] = float(p["t"]) + delta
		var over: bool = float(p["t"]) >= length
		if over and bool(p["loop"]):
			p["t"] = fmod(float(p["t"]), length)
			over = false
		_pose(name, 1.0 if over else float(p["t"]) / length)
		if over:
			playing.erase(name)
			if (p["done"] as Callable).is_valid():
				(p["done"] as Callable).call()
	var now := Time.get_ticks_msec() / 1000.0
	for b: Array in blinking:
		var node: Control = b[0]
		if not is_instance_valid(node) or not node.is_visible_in_tree():
			continue
		node.modulate.a = lerpf(float(b[1]), 1.0, 0.5 + 0.5 * cos(now * TAU * float(b[3])))
		node.rotation = deg_to_rad(fmod(now * float(b[2]), 360.0))
	if playing.is_empty() and blinking.is_empty():
		set_process(false)


## Which side an anchor keeps a control on: left, right, or the middle (centred and stretched ones).
static func _side(anchor: String) -> String:
	return anchor if anchor in ["left", "right"] else "center"


## Builds one control (and what is below it) under `parent`, whose canvas rectangle is `box`.
## `side`: the side the control above it is kept on; one that names another side is moved to it.
## `top`: the dialog's own control (drawn whatever its ACTIVE says: the game shows it by code).
func _make(source: String, c: Dictionary, specs: Dictionary, parent: Control, box: Rect2, path: String,
		side: String, top := false, in_row := false) -> Rect2:
	var a := _attributes(c, specs)
	var full := (path + "." if not path.is_empty() else "") + String(c["name"]).to_lower()
	var type := int(c["type"])
	if not top and (String(a.get(A_TEMPLATE, "")) == "1" or type == T_STORYBOARD or type == T_BLINKER and not blinkers \
			or skipped.has(String(c["name"]).to_lower())):
		return Rect2()
	var size := Vector2(float(a.get(A_W, box.size.x)), float(a.get(A_H, box.size.y)))
	var at := box.position + Vector2(float(a.get(A_L, 0)), float(a.get(A_T, 0)))
	if a.has(A_L_ABS):
		at.x = float(a[A_L_ABS])
	if a.has(A_T_ABS):
		at.y = float(a[A_T_ABS])
	var kids := _children(source, c, a, specs)
	if type == T_STACK:
		size = _stack_size(kids, a, size, a.has(A_W), a.has(A_H))
	elif in_row and not a.has(A_W) and int(a.get(A_FIT_TEXT, 0)) == 1:
		var fit := _fit_width(source, c, a, specs)
		if fit > 0.0:
			size.x = fit
	var centre := int(a.get(A_CENTER, 0))
	if centre & 1:
		at.x = box.position.x + (box.size.x - size.x) / 2.0
	if centre & 2:
		at.y = box.position.y + (box.size.y - size.y) / 2.0
	var node := _node_for(type, a)
	node.name = String(c["name"]).validate_node_name() if not String(c["name"]).is_empty() else "unnamed"
	node.position = at - _origin(parent)
	node.size = size
	node.set_meta("canvas", Rect2(at, size))
	if int(a.get(A_ACTIVE, 1)) == 0 and not top:
		node.visible = false
	if top and not a.has(A_W):  # a dialog's own control as big as the canvas: clicks pass by it
		node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if a.has(A_ALPHA):
		node.modulate.a = float(a[A_ALPHA]) / 255.0
	parent.add_child(node)
	if c.has("animation"):
		_bind(source, node, c["animation"], box.position - _origin(parent))
	if type == T_BLINKER:
		node.pivot_offset = size / 2.0
		blinking.append([node, float(a.get(A_BLINK_LOW, 0.0)) if int(a.get(A_BLINKS, 1)) != 0 else 1.0,
				float(a.get(A_BLINK_TURN, 0.0)), float(a.get(A_BLINK_RATE, BLINK_RATE))])
		set_process(true)
	var anchor := String(a.get(A_ANCHOR, "")).to_lower()
	var mine := side if anchor.is_empty() else _side(anchor)
	if mine != side or (anchor == "stretch" and a.has(A_IMAGE)):
		_anchored.append([node, anchor, at.x, size.x, a.has(A_IMAGE), side])
	nodes[full] = node
	var short := String(c["name"]).to_lower()
	if not short.is_empty() and not nodes.has(short):
		nodes[short] = node
	if type == T_STACK:
		var cursor := at
		var horizontal := int(a.get(A_STACK_HORIZONTAL, 0)) == 1
		var gap := float(a.get(A_STACK_SPACING, 0))
		for entry: Array in kids:
			var child_box := Rect2(cursor, size - (cursor - at))
			var r := _make(entry[0], entry[1], entry[2], node, child_box, full, mine, false, horizontal)
			if r.size == Vector2.ZERO:
				continue
			if horizontal:
				cursor.x = r.end.x + gap
			else:
				cursor.y = r.end.y + gap
	else:
		for entry: Array in kids:
			_make(entry[0], entry[1], entry[2], node, Rect2(at, size), full, mine)
	return Rect2(at, size)


## A stack panel's size from its children when it does not give it.
func _stack_size(kids: Array, a: Dictionary, size: Vector2, has_w: bool, has_h: bool) -> Vector2:
	var horizontal := int(a.get(A_STACK_HORIZONTAL, 0)) == 1
	var gap := float(a.get(A_STACK_SPACING, 0))
	var along := 0.0
	var across := 0.0
	var n := 0
	for entry: Array in kids:
		var ka := _attributes(entry[1], entry[2])
		if String(ka.get(A_TEMPLATE, "")) == "1" or int(ka.get(A_ACTIVE, 1)) == 0 \
				or skipped.has(String(entry[1]["name"]).to_lower()):
			continue
		var w := float(ka.get(A_W, 0))
		var h := float(ka.get(A_H, 0))
		if horizontal and w == 0 and int(ka.get(A_FIT_TEXT, 0)) == 1:
			w = _fit_width(entry[0], entry[1], ka, entry[2])  # the stack centres on the text's width
		if int(entry[1]["type"]) == T_STACK and (w == 0 or h == 0):
			var inner := _stack_size(_children(entry[0], entry[1], ka, entry[2]), ka, Vector2(w, h), w > 0, h > 0)
			w = inner.x
			h = inner.y
		along += (w if horizontal else h) + (gap if n > 0 else 0.0)
		across = maxf(across, h if horizontal else w)
		n += 1
	var out := size
	if horizontal:
		out = Vector2(size.x if has_w else along, size.y if has_h else across)
	else:
		out = Vector2(size.x if has_w else across, size.y if has_h else along)
	return out


## A fitted window's width (A_FIT_TEXT): its widest text as it reads plus the text's side insets; 0
## when it holds no text.
func _fit_width(source: String, c: Dictionary, a: Dictionary, specs: Dictionary) -> float:
	var w := 0.0
	for entry: Array in _children(source, c, a, specs):
		var ka := _attributes(entry[1], entry[2])
		if int(entry[1]["type"]) == T_TEXT and ka.has(A_TEXT):
			w = maxf(w, _text_width(ka) + float(ka.get(A_INSET_LEFT, 0)) + float(ka.get(A_INSET_RIGHT, 0)))
	return w


## How wide a text reads in its font and size (canvas units), as the label made for it would draw it.
func _text_width(a: Dictionary) -> float:
	var l := _label(a)
	var w := l.get_minimum_size().x
	l.free()
	return ceilf(w)


func _origin(n: Control) -> Vector2:
	return (n.get_meta("canvas") as Rect2).position if n.has_meta("canvas") else Vector2.ZERO


func _node_for(type: int, a: Dictionary) -> Control:
	var node: Control
	match type:
		T_BUTTON, T_HOTBAR:
			var b := TextureButton.new()
			b.ignore_texture_size = true
			b.stretch_mode = TextureButton.STRETCH_SCALE
			b.texture_normal = frame(String(a.get(A_IMAGE, "")))
			b.texture_hover = frame(String(a.get(A_IMAGE_OVER, "")))
			b.texture_pressed = frame(String(a.get(A_IMAGE_PRESSED, "")))
			b.texture_disabled = frame(String(a.get(A_IMAGE_DISABLED, "")))
			b.flip_h = int(a.get(A_MIRROR_X, 0)) == 1
			if a.has(A_TEXT):
				var l := _label(a, true)
				l.set_anchors_preset(Control.PRESET_FULL_RECT)
				l.offset_left = float(a.get(A_INSET_LEFT, 0))
				l.offset_top = float(a.get(A_INSET_TOP, 0))
				l.offset_right = -float(a.get(A_INSET_RIGHT, 0))
				l.offset_bottom = -float(a.get(A_INSET_BOTTOM, 0))
				b.add_child(l)
			node = b
		T_TEXT:
			node = _label(a)
		T_TEXT_AREA:
			var area := _label(a)
			area.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			area.vertical_alignment = VERTICAL_ALIGNMENT_TOP
			node = area
		T_PROGRESS:
			var p := TextureProgressBar.new()
			p.texture_progress = frame(String(a.get(A_PROGRESS_FILL, "")))
			p.texture_under = frame(String(a.get(A_PROGRESS_EMPTY, "")))
			p.nine_patch_stretch = true
			p.fill_mode = TextureProgressBar.FILL_BOTTOM_TO_TOP if int(a.get(A_PROGRESS_VERTICAL, 0)) == 1 \
					else TextureProgressBar.FILL_LEFT_TO_RIGHT
			p.max_value = 1.0
			p.step = 0.0
			p.value = 1.0
			p.mouse_filter = Control.MOUSE_FILTER_IGNORE
			node = p
		_:
			if a.has(A_IMAGE):
				var r := TextureRect.new()
				r.texture = frame(String(a[A_IMAGE]))
				r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				r.stretch_mode = TextureRect.STRETCH_SCALE
				r.flip_h = int(a.get(A_MIRROR_X, 0)) == 1
				if String(a.get(A_SHADER, "")) == "sprite_masked":
					r.material = _masked(r.texture as AtlasTexture, frame(String(a.get(A_MASK, ""))))
				node = r
			else:
				node = Control.new()
			node.mouse_filter = Control.MOUSE_FILTER_STOP if int(a.get(A_EATS_CLICKS, 0)) == 1 \
					else Control.MOUSE_FILTER_IGNORE
	if node is TextureButton:
		var n := node
		(node as TextureButton).pressed.connect(func() -> void: clicked.emit(String(n.name)))
	return node


## The picture `own` cut by the shape of `mask` (ui_masked.gdshader); null without both.
static func _masked(own: AtlasTexture, mask: AtlasTexture) -> ShaderMaterial:
	if own == null or mask == null or own.atlas == null or mask.atlas == null:
		return null
	var m := ShaderMaterial.new()
	m.shader = preload("res://viewer/ui_masked.gdshader")
	var place := func(t: AtlasTexture) -> Vector4:
		var s := Vector2(t.atlas.get_width(), t.atlas.get_height())
		return Vector4(t.region.position.x / s.x, t.region.position.y / s.y, t.region.size.x / s.x, t.region.size.y / s.y)
	m.set_shader_parameter("mask", mask.atlas)
	m.set_shader_parameter("own_place", place.call(own))
	m.set_shader_parameter("mask_place", place.call(mask))
	return m


## A text, or a button's (`centred`: placed in the middle when the dialog does not say: ours).
func _label(a: Dictionary, centred := false) -> Label:
	var l := Label.new()
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var px := float(a.get(A_FONT_SIZE, 11))
	var scale := maxf(get_viewport_rect().size.y if is_inside_tree() else 720.0, 720.0) / CANVAS.y
	var font: FontFile = fonts.call("font", game, String(a.get(A_FONT, "SansSerif")), px * scale) if fonts != null else null
	if font != null:
		l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", maxi(int(round(px)), 6))
	if a.has(A_FOREGROUND):
		l.add_theme_color_override("font_color", argb(int(a[A_FOREGROUND])))
	if a.has(A_SHADOW):
		l.add_theme_color_override("font_shadow_color", argb(int(a[A_SHADOW])))
		l.add_theme_constant_override("shadow_offset_x", 1)
		l.add_theme_constant_override("shadow_offset_y", 1)
	l.horizontal_alignment = [HORIZONTAL_ALIGNMENT_LEFT, HORIZONTAL_ALIGNMENT_LEFT, HORIZONTAL_ALIGNMENT_CENTER,
			HORIZONTAL_ALIGNMENT_RIGHT][clampi(int(a.get(A_JUSTIFY, 2 if centred else 1)), 0, 3)]
	var v := int(a.get(A_JUSTIFY_V, 2))
	l.vertical_alignment = VERTICAL_ALIGNMENT_TOP if v in [1, 5] else VERTICAL_ALIGNMENT_BOTTOM if v == 3 \
			else VERTICAL_ALIGNMENT_CENTER
	l.uppercase = int(a.get(A_CAPS, 0)) == 1
	if int(a.get(A_WORDWRAP, 0)) == 1:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.clip_text = false
	l.text = text_of_key(String(a.get(A_TEXT, "")))
	return l


static func argb(v: int) -> Color:
	var u := v & 0xFFFFFFFF
	return Color8((u >> 16) & 255, (u >> 8) & 255, u & 255, (u >> 24) & 255)


## A string key "List:Label" in the hero's language (else English); "" for the ones code fills. Its |5he:she; is the
## hero's, unless `raw`.
static func text_of_key(key: String, raw := false) -> String:
	var colon := key.find(":")
	if colon <= 0 or game == null or key.ends_with(":_ReplacedByData"):
		return ""
	var list := key.substr(0, colon)
	var h := int(game.call("hash33", key.substr(colon + 1)))
	for loc: String in [locale, "enUS"]:
		var path := "StringList" + char(92) + list + ".stl|" + loc
		if not _lists.has(path):
			_lists[path] = game.call("string_list", path) if bool(game.call("has", path)) else {}
		var t := String((_lists[path] as Dictionary).get(h, ""))
		if not t.is_empty():
			return t if raw else TextMarks.gendered(t)
	return ""


## A texture frame named "UI:<name>" (or "<name>"), from the 2DUI atlases; null when none has it.
static func frame(name: String) -> AtlasTexture:
	if name.is_empty() or game == null:
		return null
	if name.begins_with("UI:"):
		name = name.substr(3)
	var h := 0
	for b in name.to_utf8_buffer():
		h = (h * 33 + b) & 0xFFFFFFFF
	return frame_of(h)


## The texture frame of a UI image handle (its name's hash: an actor's Portrait Image); null for 0 or none.
static func frame_of(handle: int) -> AtlasTexture:
	var h := handle & 0xFFFFFFFF
	if h == 0 or game == null:
		return null
	_index()
	var hit: Variant = _frames.get(h)
	if hit == null:
		return null
	return MenusScript.game_frame(game, String(hit[0]), int(hit[1]))


## The frame index: every 2DUI atlas's frames by their names' hashes. Read once from the game and
## kept in FRAME_CACHE (it takes seconds), read again when the game's atlases differ in number.
static func _index() -> void:
	if not _frames.is_empty():
		return
	var atlases: PackedStringArray = game.call("list", "Textures" + char(92) + "2DUI*")
	if FileAccess.file_exists(FRAME_CACHE):
		var saved: Variant = JSON.parse_string(FileAccess.get_file_as_string(FRAME_CACHE))
		if saved is Dictionary and int(saved.get("atlases", -1)) == atlases.size():
			for k: String in saved["frames"]:
				_frames[int(k)] = saved["frames"][k]
			return
	for t: String in atlases:
		var hashes: PackedInt64Array = (game.call("texture_info", t) as Dictionary).get("frame_hashes", PackedInt64Array())
		var short := t.get_file().get_basename()
		for i in hashes.size():
			var h := int(hashes[i]) & 0xFFFFFFFF
			if not _frames.has(h):
				_frames[h] = [short, i]
	var f := FileAccess.open(FRAME_CACHE, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"atlases": atlases.size(), "frames": _frames}))


## The canvas scaled to the window's height and placed by the dialog's anchor; anchored controls
## moved to their side, and images that stretch made as wide as the window.
func _layout() -> void:
	if root_box == null or not is_inside_tree():
		return
	var room := get_viewport_rect().size
	var s := room.y / CANVAS.y
	var spare := room.x - CANVAS.x * s
	var anchor := String(root_box.get_meta("anchor", "center"))
	var shift := func(side: String) -> float:  # where a side puts the canvas, screen pixels
		return 0.0 if side == "left" else spare if side == "right" else spare / 2.0
	var offset: float = shift.call(_side(anchor))
	root_box.scale = Vector2(s, s)
	root_box.position = Vector2(offset, 0)
	for e: Array in _anchored:
		var n: Control = e[0]
		if not is_instance_valid(n):
			continue
		var parent_x := _origin(n.get_parent() as Control).x
		if String(e[1]) == "stretch" and e[4]:  # an image across the whole window
			n.position.x = -offset / s - parent_x
			n.size.x = room.x / s
		else:  # moved from the side above it to its own
			n.position.x = float(e[2]) - parent_x + (float(shift.call(_side(String(e[1])))) - float(shift.call(String(e[5])))) / s


## The control by its name (or full dot path, lower case), or null.
## A control by its full path, its own name, or the end of its path ("difficulty.label").
func node(name: String) -> Control:
	var key := name.to_lower()
	if nodes.has(key):
		return nodes[key]
	if key.contains("."):
		for k: String in nodes:
			if k.ends_with("." + key):
				nodes[key] = nodes[k]  # found once
				return nodes[k]
	return null


func set_text(name: String, text: String) -> void:
	text = TextMarks.resolve(text)  # (a number may have been filled in: its |4one:many;)
	var n := node(name)
	if n is Label:
		(n as Label).text = text
	elif n != null:
		var found := false
		for c in n.get_children():
			if c is Label:
				(c as Label).text = text
				found = true
		if not found:  # a text control of a kind we draw as a plain box: a wrapped label in it (ours)
			var l := _label({})
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			l.vertical_alignment = VERTICAL_ALIGNMENT_TOP
			l.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			l.text = text
			n.add_child(l)


## A progress bar's fill, 0..1.
func set_value(name: String, value: float) -> void:
	var n := node(name)
	if n is TextureProgressBar:
		(n as TextureProgressBar).value = clampf(value, 0.0, 1.0)


## Where a control sits on the 960 x 720 canvas.
func canvas_rect(name: String) -> Rect2:
	var n := node(name)
	return n.get_meta("canvas") if n != null and n.has_meta("canvas") else Rect2()


## Puts `control` (ours) on the canvas at `rect`, above the dialog's own.
func place(control: Control, rect: Rect2) -> void:
	control.position = rect.position
	control.size = rect.size
	root_box.add_child(control)


func show_node(name: String, shown: bool) -> void:
	var n := node(name)
	if n != null:
		n.visible = shown


## Calls `action` when the button named `name` is pressed.
func on(name: String, action: Callable) -> void:
	var n := node(name)
	if n is TextureButton:
		(n as TextureButton).pressed.connect(action)
