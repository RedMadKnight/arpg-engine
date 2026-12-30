## The game's own art for the vendor's and the artisans' windows (the PC windows: a vendor's
## 2DUIVendor_Shop, the blacksmith's 2DUIVendor_Blacksmith_Default with its service icons down the
## left, the side tabs of 2DUITabs, the artisans' panels of 2DUIArtisan_<artisan>). The frames and the
## places in them (in the frame's own pixels) are our reading of the atlases. A window keeps its
## frame's proportions: as tall as the screen leaves it (40 above, 150 below), as wide as that makes it;
## its parts are anchored at their places in the frame, so they scale with it.
extends RefCounted

const MenusLib := preload("res://viewer/menus.gd")

const VENDOR := {"texture": "2DUIVendor_Shop", "frame": 0, "size": Vector2(589, 1200),
		"title": Rect2(46, 134, 496, 34), "content": Rect2(46, 174, 496, 788),
		"close": Rect2(553, 5, 31, 32), "tabs": Rect2(589, 180, 88, 760),
		"inside": ["2DUIVendor_Shop", 2]}
const ARTISAN := {"texture": "2DUIVendor_Blacksmith_Default", "frame": 0, "size": Vector2(589, 1200),
		"title": Rect2(184, 180, 358, 32), "content": Rect2(184, 214, 358, 748),
		"tabs": Rect2(49, 182, 128, 780)}
## Each artisan's panel inside the window (the blacksmith's is the window's own iron plate) and how
## much of its top is the picture (the text starts below it).
const ARTISAN_INSIDE := {1: ["2DUIArtisan_Jeweler", 0, 0.28], 2: ["2DUIArtisan_Mystic", 0, 0.27]}
## The tab icons: [texture, normal, chosen, dim].
const TAB_ICONS := {
	"Crafting": ["2DUIVendor_Blacksmith_Default", 8, 9, 7],
	"Salvage": ["2DUIVendor_Blacksmith_Default", 11, 12, 10],
	"Repair": ["2DUIVendor_Blacksmith_Default", 14, 15, 13],
	"Train": ["2DUIVendor_Blacksmith_Default", 17, 18, 16],
	"Gems": ["2DUITabs", 18, 19, 20],
	"Remove Gem": ["2DUITabs", 21, 22, 23],
	"Enchant": ["2DUITabs", 84, 85, 86],
	"Transmogrify": ["2DUITabs", 87, 88, 89],
	"Dye": ["2DUITabs", 98, 96, 97],
	"Pets": ["2DUITabs", 75, 76, 77],
	"Set 1": ["2DUITabs", 57, 58, 59],
	"Set 2": ["2DUITabs", 60, 61, 62],
	"Set 3": ["2DUITabs", 63, 64, 65],
	"Set 4": ["2DUITabs", 66, 67, 68],
	"Set 5": ["2DUITabs", 69, 70, 71],
	"Weapons": ["2DUITabs", 51, 52, 53],
	"Armor": ["2DUITabs", 39, 40, 41],
	"Jewelry": ["2DUITabs", 45, 46, 47],
	"Miscellaneous": ["2DUITabs", 42, 43, 44],
	"Items": ["2DUITabs", 57, 58, 59],
}


## Places a control at a rectangle of the frame (anchors as its share of the frame).
static func place(c: Control, r: Rect2, size: Vector2) -> void:
	c.anchor_left = r.position.x / size.x
	c.anchor_top = r.position.y / size.y
	c.anchor_right = r.end.x / size.x
	c.anchor_bottom = r.end.y / size.y
	c.offset_left = 0
	c.offset_top = 0
	c.offset_right = 0
	c.offset_bottom = 0


## Builds a window's parts inside the panel: {"root", "inside" (the picture under the text), "title",
## "box" (the text and lists), "tabs", "close" (over the frame's X, when it has one)}.
static func build(panel: PanelContainer, spec: Dictionary) -> Dictionary:
	var size: Vector2 = spec["size"]
	var root := Control.new()
	root.mouse_filter = Control.MOUSE_FILTER_PASS
	panel.add_child(root)
	var inside := TextureRect.new()
	inside.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	inside.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	inside.clip_contents = true
	inside.mouse_filter = Control.MOUSE_FILTER_IGNORE
	place(inside, spec["content"], size)
	root.add_child(inside)
	var title := Label.new()
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.clip_text = true
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", Color(0.94, 0.78, 0.48))
	place(title, spec["title"], size)
	root.add_child(title)
	var box := VBoxContainer.new()
	place(box, (spec["content"] as Rect2).grow(-10), size)
	root.add_child(box)
	var tabs := VBoxContainer.new()
	tabs.alignment = BoxContainer.ALIGNMENT_BEGIN
	place(tabs, spec["tabs"], size)
	root.add_child(tabs)
	var close: Button = null
	if spec.has("close"):
		close = Button.new()
		close.flat = true
		close.focus_mode = Control.FOCUS_NONE
		place(close, spec["close"], size)
		root.add_child(close)
	return {"root": root, "inside": inside, "title": title, "box": box, "tabs": tabs, "close": close}


## The window's frame as the panel's look (stretched over all of it), when the game has the art.
static func dress(panel: PanelContainer, g: Object, spec: Dictionary) -> bool:
	var tex := MenusLib.game_frame(g, spec["texture"], spec["frame"])
	if tex == null:
		return false
	var box := StyleBoxTexture.new()
	box.texture = tex
	panel.add_theme_stylebox_override("panel", box)
	return true


## The window sized to its frame's proportions; returns the scale (screen pixels per frame pixel).
static func fit(panel: PanelContainer, spec: Dictionary) -> float:
	var size: Vector2 = spec["size"]
	var high := maxf(300.0, panel.get_viewport_rect().size.y - 190.0)
	panel.offset_right = panel.offset_left + high * size.x / size.y
	return high / size.y


static func frame(g: Object, texture: String, i: int) -> Texture2D:
	return MenusLib.game_frame(g, texture, i) if g != null else null


## A tab: the game's icon for it (normal, chosen, dim), else a plain button with its word.
static func tab_button(g: Object, name: String, word: String, chosen: bool, high: float) -> BaseButton:
	var icons: Array = TAB_ICONS.get(name, [])
	var normal := frame(g, icons[0], icons[1]) if not icons.is_empty() else null
	if normal == null:
		var b := Button.new()
		b.text = word
		b.toggle_mode = true
		b.button_pressed = chosen
		return b
	var lit := frame(g, icons[0], icons[2])
	var t := TextureButton.new()
	t.texture_normal = lit if chosen else normal
	t.texture_hover = lit
	t.texture_pressed = lit
	t.texture_disabled = frame(g, icons[0], icons[3])
	t.ignore_texture_size = true
	t.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	t.custom_minimum_size = Vector2(0, high)
	t.tooltip_text = word
	t.focus_mode = Control.FOCUS_NONE
	return t
