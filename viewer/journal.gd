extends Control
## The game's lore journal and tutorial tips, from its own files (main.gd builds it over the game).
##
## Lore (Lore\*.lor): an entry is learnt once (kept as the quest flag "lore:<name>"): from a lore page
## or book (its actor's lore tag), a script (PlayerLearnLore), or the first kill of a monster type
## whose .mon names it (its bestiary entry). Its title is Lore.stl at hash33 of its name; its text and
## voice are its conversation's (main.gd has it read aloud).
##
## Tips (Tutorial\*.tut): a script (ShowTutorial) or the game (ours: the first wound to half life)
## shows one. Its text is Tutorials.stl at hash33 of its name, its title at hash33 of name + "_title";
## the tip says how long it stays (else TIP_STAYS, ours), how many showings make it learnt (then never
## again; 0 never learnt), and when it may come again (never when 0). Showings are kept as the quest
## flags "tutorial:<name>" (count) and "tutorial_at:<name>" (when, seconds since 1970). Where on the
## screen a tip stands and which side its arrow takes are ours: the files point it at a control the
## game's code picks.

const TIP_STAYS := 20.0   # seconds a tip that does not fade by itself stays (ours)
const TIP_FADE := 0.5
const TIP_WIDTH := 380.0

var g: Object = null
var locale := "enUS"
var quests: RefCounted = null  # the hero's story (quests.gd): its flags are kept with the hero
var lists := {}             # string list -> {hash: text}
var tip: PanelContainer
var tip_title: Label
var tip_text: Label
var tip_left := 0.0
var tip_name := ""
const GameFonts := preload("res://viewer/game_fonts.gd")
const TIP_DIALOG := "Tutorial"  # the game's tip dialog: its title and body set the tip's fonts and colours
const TIP_TITLE := "tutorial_dialog_background.tutorial_template.stack.wrapper.title"
const TIP_BODY := "tutorial_dialog_background.tutorial_template.stack.wrapper.body"
const TIP_MIN_SIZE := 14  # the console sizes are for a television: never smaller than this
## The tip's frame, the game's (2DUITutorial_Console: its top with the shield and the line under the
## title, its bottom; TutorialTooltip_Middle between them), as wide as Tutorial.ui's tip (TIP_ART_W).
const TIP_ATLAS := "2DUITutorial_Console"
const TIP_TOP := 4
const TIP_BOTTOM := 0
const TIP_MIDDLE := "TutorialTooltip_Middle"
const TIP_ART_W := 317.0
const TIP_PIECE_H := 53.0
const BOTTOM_EDGE := 0.55  # where the bottom piece's border lies, from its top, of its height
const MenusLib := preload("res://viewer/menus.gd")
var tip_art: Array = []       # [top, middle, bottom] once read
var icon_keys := {}           # main.gd: a button icon of the game's text -> our key's name ("r1": "R")
var fonts := GameFonts.new()


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	tip = PanelContainer.new()
	tip.visible = false
	tip.custom_minimum_size = Vector2(TIP_WIDTH, 0)
	var style := StyleBoxFlat.new()  # ours until the game's frame is read
	style.bg_color = Color(0.05, 0.04, 0.03, 0.88)
	style.border_color = Color(0.55, 0.42, 0.22)
	style.set_border_width_all(2)
	style.set_corner_radius_all(4)
	style.set_content_margin_all(10)
	tip.add_theme_stylebox_override("panel", style)
	tip.draw.connect(_draw_tip)
	tip.resized.connect(tip.queue_redraw)
	add_child(tip)
	var box := VBoxContainer.new()
	tip.add_child(box)
	var top := HBoxContainer.new()
	box.add_child(top)
	tip_title = Label.new()
	tip_title.add_theme_color_override("font_color", Color(0.93, 0.78, 0.45))
	tip_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(tip_title)
	var close := Button.new()
	close.text = "x"
	close.flat = true
	close.pressed.connect(func() -> void: tip_left = minf(tip_left, TIP_FADE))
	top.add_child(close)
	tip_text = Label.new()
	tip_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tip_text.custom_minimum_size = Vector2(TIP_WIDTH - 20.0, 0)
	box.add_child(tip_text)


## The lore journal (J, and the bar's journal button) in the game's window (Lore.ui): the entries
## learnt, by title; a click shows the entry's text (its conversation's lines) with Back and Listen
## (its voice). Ours: the order (as learnt) and that the window has no sorting.
const UiDialogLib := preload("res://viewer/ui_dialog.gd")
var lore_dialog: Control = null
var lore_list: VBoxContainer
var lore_text: Label
var lore_signed: Label
var lore_show: OptionButton
## What the list shows: the latest entries, or those of one category (a .lor's 0 to 3, in this order); each its
## name and what it says of itself (labels of LoreUI.stl).
const LORE_KINDS := [[3093606797, 300908399], [100378130, 3256933876], [107291944, 711051530],
		[3254724101, 2685658087], [1549956227, 1250979429]]
var lore_shown := ""          # the entry whose details are shown ("" the list)
var talk_node: Node = null    # main.gd: talk.gd, for the lines' texts
var listen: Callable          # main.gd: reads an entry aloud (its conversation)


func open_lore() -> void:
	if lore_dialog == null or not lore_dialog.visible:
		toggle_lore()


func toggle_lore() -> void:
	if lore_dialog == null and not _make_lore():
		return
	lore_dialog.visible = not lore_dialog.visible
	lore_shown = ""
	if lore_dialog.visible:
		_refresh_lore()


func _make_lore() -> bool:
	if UiDialogLib.game == null or g == null:
		return false
	lore_dialog = UiDialogLib.build("Lore", "", ["scrollbar"])
	if lore_dialog == null:
		return false
	lore_dialog.visible = false
	add_child(lore_dialog)
	for k: String in lore_dialog.nodes.keys():  # the frame's X
		var b := lore_dialog.nodes[k] as BaseButton
		if b != null and (k.contains("close") or k.contains("exit")):
			b.pressed.connect(func() -> void: lore_dialog.visible = false)
	var panel: Control = lore_dialog.nodes.get("lore_dialog") if lore_dialog.nodes.has("lore_dialog") else null
	if panel != null:
		panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	lore_list = VBoxContainer.new()
	lore_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(lore_list)
	lore_dialog.place(scroll, lore_dialog.canvas_rect("lore_dialog.lorelist_subdialog.region"))
	scroll.name = "lore_scroll"
	lore_show = OptionButton.new()  # its list of kinds: the latest first, then one category each
	lore_show.focus_mode = Control.FOCUS_NONE
	for i in LORE_KINDS.size():
		lore_show.add_item(text_by("LoreUI", LORE_KINDS[i][0]))
		lore_show.set_item_tooltip(i, plain(text_by("LoreUI", LORE_KINDS[i][1])))
	lore_show.item_selected.connect(func(_i: int) -> void: _refresh_lore())
	lore_dialog.place(lore_show, lore_dialog.canvas_rect("lore_dialog.lorelist_subdialog.combo_sort"))
	lore_show.name = "lore_show"
	lore_show.add_theme_font_size_override("font_size", 9)  # (the canvas is a small one)
	lore_dialog.show_node("lore_dialog.lorelist_subdialog.combo_sort", false)
	var text_scroll := ScrollContainer.new()
	text_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	lore_text = lore_dialog._label({58: "Serif", 59: 11, 114: 1})
	lore_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lore_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var page := VBoxContainer.new()
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_child(lore_text)
	lore_signed = lore_dialog._label({58: "Serif", 59: 11, 114: 1})  # who wrote it, at the right under the text
	lore_signed.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	lore_signed.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_child(lore_signed)
	text_scroll.add_child(page)
	var r: Rect2 = lore_dialog.canvas_rect("lore_dialog.loredetails_subdialog.region")
	lore_dialog.place(text_scroll, Rect2(r.position, Vector2(r.size.x + 30, r.size.y)))
	text_scroll.name = "lore_text_scroll"
	lore_dialog.on("back_button", func() -> void:
		lore_shown = ""
		_refresh_lore())
	lore_dialog.on("listen_button", func() -> void:
		if not lore_shown.is_empty() and listen.is_valid():
			listen.call(lore_shown))
	return true


func _refresh_lore() -> void:
	var details := not lore_shown.is_empty()
	lore_dialog.show_node("lore_dialog.lorelist_subdialog", not details)
	lore_dialog.show_node("lore_dialog.loredetails_subdialog", details)
	(lore_list.get_parent() as Control).visible = not details
	(lore_text.get_parent().get_parent() as Control).visible = details
	lore_show.visible = not details
	for c in lore_list.get_children():
		c.queue_free()
	if details:
		lore_dialog.set_text("loredetails_title", plain(text_of("Lore", lore_shown)))
		var cnv := lore_conversation(lore_shown)
		var words: Array = []
		if not cnv.is_empty() and talk_node != null:
			var info: Dictionary = g.call("conversation_info", cnv)
			for line: Dictionary in talk_node.call("_lines", info.get("nodes", [])):
				var t := String(talk_node.call("_text", cnv, line))
				if not t.is_empty():
					words.append(plain(t))
		lore_text.text = "\n\n".join(words)
		lore_signed.text = plain(text_by("LoreSignatures", int(_lore_info(lore_shown).get("signature", -1))))
		return
	var known: Array = _flags().keys()  # in the order they were learnt
	var kind := lore_show.selected - 1
	if kind < 0:
		known.reverse()
	for k: String in known:
		if not k.begins_with("lore:"):
			continue
		var name := k.substr(5)
		if kind >= 0 and int(_lore_info(name).get("category", -1)) != kind:
			continue
		var b := Button.new()
		b.flat = true
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.text = plain(text_of("Lore", name))
		if b.text.is_empty():
			b.text = name
		b.add_theme_color_override("font_color", Color(0.85, 0.75, 0.55))
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(func() -> void:
			lore_shown = name
			_refresh_lore())
		lore_list.add_child(b)


func setup(game: Object, text_locale: String, story: RefCounted) -> void:
	g = game
	locale = text_locale
	quests = story
	lists.clear()
	var height := maxf(get_viewport_rect().size.y if is_inside_tree() else 720.0, 720.0)
	_dress_tip()
	for pair in [[tip_title, TIP_TITLE], [tip_text, TIP_BODY]]:
		var style: Dictionary = fonts.text_style(g, TIP_DIALOG, pair[1], height)
		if not style.is_empty():
			style["size"] = maxi(int(style["size"]), TIP_MIN_SIZE)
			GameFonts.style_label(pair[0], style)


func _flags() -> Dictionary:
	return quests.get("flags") if quests != null else {}


func _process(delta: float) -> void:
	if not tip.visible:
		return
	tip_left -= delta
	var room := get_viewport_rect().size
	tip.position = Vector2((room.x - tip.size.x) / 2.0, room.y * 0.14)  # high in the middle (ours)
	tip.modulate.a = clampf(tip_left / TIP_FADE, 0.0, 1.0)
	if tip_left <= 0.0:
		tip.visible = false
		tip_name = ""


## A text of a string list by label (its name hashed), in the locale, else in English ("" none).
func text_of(list: String, label: String) -> String:
	return text_by(list, int(g.call("hash33", label))) if g != null else ""


## The same by the label's hash, "" for -1.
func text_by(list: String, h: int) -> String:
	if g == null or h == -1:
		return ""
	for loc: String in [locale, "enUS"]:
		var path := "StringList" + char(92) + list + ".stl|" + loc
		if not lists.has(path):
			lists[path] = g.call("string_list", path) if bool(g.call("has", path)) else {}
		var t := String((lists[path] as Dictionary).get(h, ""))
		if not t.is_empty():
			return t
	return ""


## The tip in the game's frame: its pieces read, the text inside its borders (the title right of the
## shield, as Tutorial.ui places it).
func _dress_tip() -> void:
	var top := MenusLib.game_frame(g, TIP_ATLAS, TIP_TOP)
	var bottom := MenusLib.game_frame(g, TIP_ATLAS, TIP_BOTTOM)
	var middle := MenusLib.game_frame(g, TIP_MIDDLE, 0)
	if top == null or bottom == null or middle == null:
		return
	tip_art = [top, middle, bottom]
	var k := TIP_WIDTH / TIP_ART_W
	var style := StyleBoxEmpty.new()
	style.content_margin_left = 32.0 * k
	style.content_margin_right = 30.0 * k
	style.content_margin_top = 20.0 * k
	style.content_margin_bottom = 18.0 * k
	tip.add_theme_stylebox_override("panel", style)
	tip_text.custom_minimum_size.x = TIP_WIDTH - (32.0 + 30.0) * k  # wrapped within the borders
	var top_row := tip_title.get_parent() as HBoxContainer
	if top_row != null and top_row.get_child(0) == tip_title:  # the title clear of the shield
		var gap := Control.new()
		gap.custom_minimum_size = Vector2(24.0 * k, 0)
		top_row.add_child(gap)
		top_row.move_child(gap, 0)
	tip.queue_redraw()


func _draw_tip() -> void:
	if tip_art.is_empty():
		return
	var k := tip.size.x / TIP_ART_W
	var h := TIP_PIECE_H * k
	var w := tip.size.x
	# the bottom piece's border is half way down it (its lower half the shadow): on the tip's bottom
	var bottom := tip.size.y - h * BOTTOM_EDGE
	var mid_from := h * 0.9
	var mid_to := bottom + h * 0.3
	if mid_to > mid_from:
		tip.draw_texture_rect(tip_art[1], Rect2(0, mid_from, w, mid_to - mid_from), false)
	tip.draw_texture_rect(tip_art[2], Rect2(0, bottom, w, h), false)
	tip.draw_texture_rect(tip_art[0], Rect2(0, 0, w, h), false)


## The game's text markup made plain: colours dropped, button icons as words (ours; `keys`: an icon
## that stands for one of our keys, by its name; with the pad in use main.gd gives every logical name
## the pad's own, hud.gd pad_glyph_set, braki2 195). An icon's "_label" style is the icon itself.
static func plain(text: String, keys := {}) -> String:
	var re := RegEx.create_from_string("\\{/?c_[a-z]+\\}|\\{/?c:[0-9a-fA-F]+\\}|\\{/c\\}")
	text = re.sub(text, "", true)
	var icon := RegEx.create_from_string("\\{icon:([A-Za-z0-9_]+)[^}]*\\}")
	var names := {"lmb": "LMB", "rmb": "RMB", "button1": "LMB", "button2": "RMB", "plus": "Esc"}
	for m: RegExMatch in icon.search_all(text):
		var key := m.get_string(1).to_lower().trim_suffix("_label")
		text = text.replace(m.get_string(), "[" + String(keys.get(key, names.get(key, key.to_upper()))) + "]")
	return text.replace("\\n", "\n").strip_edges()


## Shows a tip by name when it is not learnt and may come now. True when shown.
func show_tutorial(name: String) -> bool:
	var path := "Tutorial" + char(92) + name + ".tut"
	if g == null or not bool(g.call("has", path)):
		return false
	var t: Dictionary = g.call("tutorial_info", path)
	var flags := _flags()
	var shown := int(flags.get("tutorial:" + name, 0))
	var need := int(t.get("occurrences", 1))
	if need > 0 and shown >= need:
		return false  # learnt
	var now := Time.get_unix_time_from_system()
	if shown > 0 and need != 0:
		var recur := float(t.get("recur", 0.0))
		if recur <= 0.0 or now - float(flags.get("tutorial_at:" + name, 0.0)) < recur:
			return false
	var body := plain(text_of("Tutorials", name), icon_keys)
	if body.is_empty():
		return false  # no text: cut or code-only
	flags["tutorial:" + name] = shown + 1
	flags["tutorial_at:" + name] = now
	tip_name = name
	tip_title.text = plain(text_of("Tutorials", name + "_title"))
	tip_title.visible = not tip_title.text.is_empty()
	tip_text.text = body
	var fade := float(t.get("fade", 0.0))
	tip_left = fade if fade > 0.0 else TIP_STAYS
	tip.modulate.a = 1.0
	tip.visible = true
	tip.reset_size()  # as tall as its text, once it is wrapped
	tip.reset_size.call_deferred()
	return true


## A lore entry learnt (once): its title ("" when it was known already or is no lore).
func learn_lore(name: String) -> String:
	var flags := _flags()
	if name.is_empty() or flags.has("lore:" + name):
		return ""
	flags["lore:" + name] = true
	var title := plain(text_of("Lore", name))
	return title if not title.is_empty() else name


## The experience learning a lore entry gives: its tier's column of the hero level's experience `row`, 0 for one
## that names no level.
func lore_xp(name: String, row: Dictionary) -> int:
	var path := "Lore" + char(92) + name + ".lor"
	if g == null or not bool(g.call("has", path)):
		return 0
	var info: Dictionary = g.call("lore_info", path)
	var tiers: PackedInt32Array = row.get("lore_xp", PackedInt32Array())
	var tier := int(info.get("xp_tier", 0))
	return tiers[tier] if int(info.get("xp_level", 0)) > 0 and tier >= 0 and tier < tiers.size() else 0


func _lore_info(name: String) -> Dictionary:
	var path := "Lore" + char(92) + name + ".lor"
	return g.call("lore_info", path) if g != null and bool(g.call("has", path)) else {}


## A lore entry's conversation (its text and voice), "" when none.
func lore_conversation(name: String) -> String:
	var path := "Lore" + char(92) + name + ".lor"
	if g == null or not bool(g.call("has", path)):
		return ""
	return String((g.call("lore_info", path) as Dictionary).get("conversation", ""))
