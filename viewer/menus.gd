## The viewer's menus. A small Menu button at the top left opens the game menu or the developer tools
## (the export, game folder, lists, world check boxes, parts and animations: main.gd's former side
## panels, now in a window). The game menu (Esc) is laid out as a game's: Resume Game, Options, Quit
## Game; Options holds Gameplay (the hero, weapon, armour, difficulty, camera and the names'
## language, filled by main.gd), Sound (a volume per bus and mute) and Video (full screen, vertical
## sync), kept in the viewer's settings. The layout and words are ours.
##
## The start screen (start_screen(): Start Game, Options, Developer tools, Quit Game) shows before
## the world. skin(g) dresses the menus in the game's own interface art, read from the game folder
## at run time (nothing of it is in this repository): the start screen's background and logo, the
## escape menu's frame, a menu panel for Options and the framed buttons, each frame of a texture
## atlas (SKIN) drawn as a nine-patch so its ornate ends keep their size.
extends Control

signal dev_tools_requested
signal quit_requested

const BUSES := ["Master", "Music", "Ambience", "Voice", "Effects"]

var main: Node = null             # main.gd: its _setting and _set_setting
var menu_button: MenuButton
var game_menu: PanelContainer
var options: PanelContainer
var gameplay_box: VBoxContainer   # the Gameplay tab's rows (main.gd adds them per world)
var sliders := {}                 # bus -> HSlider
var start: Control                # the start screen
var start_box: VBoxContainer      # its buttons
var buttons: Array[Button] = []   # the menus' big buttons, dressed by skin()
var titles: Array[Label] = []
var options_from: Control         # the menu Options returns to (the start screen or the game menu)

## The game's interface art: [texture, frame index] and the nine-patch margins (left, top, right,
## bottom) in the frame's pixels.
const SKIN := {
	"button": ["2DUI_Bnet_Buttons", 79, [56, 22, 56, 22]],
	"button_hover": ["2DUI_Bnet_Buttons", 78, [56, 22, 56, 22]],
	"button_pressed": ["2DUI_Bnet_Buttons", 77, [56, 22, 56, 22]],
	"button_disabled": ["2DUI_Bnet_Buttons", 76, [56, 22, 56, 22]],
	"game_menu": ["2DUI_Bnet_EscapeMenu", 0, [40, 110, 40, 40]],
	"options": ["2DUIConsoleMenu", 5, [40, 70, 40, 60]],
	"background": ["Battlenet_MainScreenBackground", 0, []],
	"logo": ["2DUIConsoleLogo_x1_1", 0, []],
}
const GOLD := Color(0.94, 0.78, 0.48)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	menu_button = MenuButton.new()
	menu_button.text = "Menu"
	menu_button.flat = false
	menu_button.position = Vector2(8, 8)
	menu_button.focus_mode = Control.FOCUS_NONE
	var popup := menu_button.get_popup()
	popup.add_item("Game menu (Esc)", 0)
	popup.add_item("Developer tools (F10)", 1)
	popup.id_pressed.connect(func(id: int) -> void:
		if id == 0:
			toggle_game_menu()
		else:
			dev_tools_requested.emit())
	add_child(menu_button)

	start = Control.new()
	start.visible = false
	start.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(start)
	var shade := ColorRect.new()  # under the background art, or alone without it
	shade.color = Color(0.02, 0.015, 0.01)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.name = "Shade"
	start.add_child(shade)
	var back_art := TextureRect.new()
	back_art.name = "Background"
	back_art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	back_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	back_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	start.add_child(back_art)
	var column := VBoxContainer.new()
	column.name = "Column"
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	start.add_child(column)
	var logo := TextureRect.new()
	logo.name = "Logo"
	logo.custom_minimum_size = Vector2(0, 300)
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	column.add_child(logo)
	var start_title := _title("ARPG Engine")
	start_title.name = "Title"
	column.add_child(start_title)
	start_box = VBoxContainer.new()
	start_box.add_theme_constant_override("separation", 6)
	start_box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	column.add_child(start_box)
	for spec: Array in [["Start Game", close_all], ["Options", func() -> void: open_options(start)],
			["Developer Tools", func() -> void: dev_tools_requested.emit()],
			["Quit Game", func() -> void: quit_requested.emit()]]:
		start_box.add_child(_menu_button(spec[0], spec[1]))

	game_menu = _centred_panel(Vector2(360, 0))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	game_menu.add_child(box)
	box.add_child(_title("Game Menu"))
	for spec: Array in [["Resume Game", close_all], ["Options", func() -> void: open_options(game_menu)],
			["Developer Tools", func() -> void:
				close_all()
				dev_tools_requested.emit()],
			["Quit Game", func() -> void: quit_requested.emit()]]:
		box.add_child(_menu_button(spec[0], spec[1]))

	options = _centred_panel(Vector2(560, 520))
	var obox := VBoxContainer.new()
	options.add_child(obox)
	obox.add_child(_title("Options"))
	var tabs := TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	obox.add_child(tabs)
	var gameplay := ScrollContainer.new()
	gameplay.name = "Gameplay"
	gameplay.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	gameplay_box = VBoxContainer.new()
	gameplay_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gameplay.add_child(gameplay_box)
	tabs.add_child(gameplay)
	tabs.add_child(_sound_tab())
	tabs.add_child(_video_tab())
	var back := _menu_button("Back", func() -> void:
		options.visible = false
		if options_from != null:
			options_from.visible = true)
	back.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	obox.add_child(back)


func _menu_button(text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(300, 52)
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(action)
	buttons.append(b)
	return b


func _centred_panel(size_wanted: Vector2) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.visible = false
	panel.custom_minimum_size = size_wanted
	add_child(panel)
	var place := func() -> void:
		panel.position = (size - panel.size) / 2.0
	panel.resized.connect(place)
	resized.connect(place)
	panel.visibility_changed.connect(place)
	return panel


func _title(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 24)
	l.add_theme_color_override("font_color", GOLD)
	titles.append(l)
	return l


func _sound_tab() -> Control:
	var box := VBoxContainer.new()
	box.name = "Sound"
	for bus: String in BUSES:
		var row := HBoxContainer.new()
		var label := Label.new()
		label.text = bus
		label.custom_minimum_size.x = 120
		row.add_child(label)
		var s := HSlider.new()
		s.min_value = 0
		s.max_value = 100
		s.step = 1
		s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		s.value = float(_load_setting("volume_" + bus.to_lower(), 100))
		s.value_changed.connect(func(v: float) -> void:
			_save_setting("volume_" + bus.to_lower(), v)
			apply_sound())
		row.add_child(s)
		sliders[bus] = s
		box.add_child(row)
	var mute := CheckBox.new()
	mute.text = "Mute all (M)"
	mute.button_pressed = bool(_load_setting("muted", false))
	mute.toggled.connect(func(on: bool) -> void:
		_save_setting("muted", on)
		apply_sound())
	box.add_child(mute)
	return box


func _video_tab() -> Control:
	var box := VBoxContainer.new()
	box.name = "Video"
	var full := CheckBox.new()
	full.text = "Full screen"
	full.button_pressed = DisplayServer.window_get_mode() in [DisplayServer.WINDOW_MODE_FULLSCREEN,
			DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN]
	full.toggled.connect(func(on: bool) -> void:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if on else DisplayServer.WINDOW_MODE_WINDOWED)
		_save_setting("fullscreen", on))
	box.add_child(full)
	var vsync := CheckBox.new()
	vsync.text = "Vertical sync"
	vsync.button_pressed = DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED
	vsync.toggled.connect(func(on: bool) -> void:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if on else DisplayServer.VSYNC_DISABLED)
		_save_setting("vsync", on))
	box.add_child(vsync)
	return box


## The saved volumes and mute on the audio buses (a bus that does not exist yet is skipped).
func apply_sound() -> void:
	var muted := bool(_load_setting("muted", false))
	for bus: String in BUSES:
		var at := AudioServer.get_bus_index(bus)
		if at == -1:
			continue
		var v := float(_load_setting("volume_" + bus.to_lower(), 100)) / 100.0
		if bus == "Master":
			AudioServer.set_bus_mute(at, muted)
		# the bus's own level (audio.gd BUS_VOLUME) stays; the slider scales it
		AudioServer.set_bus_volume_db(at, linear_to_db(maxf(v, 0.0001)) + float(get_meta("base_" + bus, 0.0)))


## Remembers each bus's level as audio.gd set it, before the sliders scale it.
func remember_bus_levels() -> void:
	for bus: String in BUSES:
		var at := AudioServer.get_bus_index(bus)
		if at != -1 and not has_meta("base_" + bus):
			set_meta("base_" + bus, AudioServer.get_bus_volume_db(at))


## The saved video settings.
func apply_video() -> void:
	if bool(_load_setting("fullscreen", false)):
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)


func toggle_game_menu() -> void:
	if start.visible:
		return  # the start screen leaves only by its buttons
	if is_open():
		close_all()
	else:
		game_menu.visible = true


func open_options(from: Control = null) -> void:
	options_from = from if from != null else game_menu
	options_from.visible = false
	options.visible = true


func start_screen() -> void:
	close_all()
	start.visible = true


func close_all() -> void:
	game_menu.visible = false
	options.visible = false
	start.visible = false


func is_open() -> bool:
	return game_menu.visible or options.visible or start.visible


## One frame of a game texture atlas, or null when the game folder does not have it.
static func game_frame(g: Object, texture: String, frame: int) -> AtlasTexture:
	var name := "Textures" + char(92) + texture + ".tex"
	var image: Image = g.call("texture", name)
	if image == null:
		return null
	var frames: Array = (g.call("texture_info", name) as Dictionary).get("frames", [])
	if frame >= frames.size():
		return null
	var r: Rect2 = frames[frame]
	var size := Vector2(image.get_width(), image.get_height())
	if image.is_compressed():
		image.decompress()
	var atlas := AtlasTexture.new()
	atlas.atlas = ImageTexture.create_from_image(image)
	atlas.region = Rect2((r.position * size).round(), (r.size * size).round())
	return atlas


static func _style(g: Object, key: String) -> StyleBoxTexture:
	var spec: Array = SKIN[key]
	var tex := game_frame(g, spec[0], spec[1])
	if tex == null:
		return null
	var box := StyleBoxTexture.new()
	box.texture = tex
	var m: Array = spec[2]
	if m.size() == 4:
		box.texture_margin_left = m[0]
		box.texture_margin_top = m[1]
		box.texture_margin_right = m[2]
		box.texture_margin_bottom = m[3]
		box.content_margin_left = m[0] * 0.6
		box.content_margin_right = m[2] * 0.6
		box.content_margin_top = m[1] * 0.6
		box.content_margin_bottom = m[3] * 0.6
	return box


## Dresses the menus in the game's interface art (see SKIN). Returns how many pieces it found.
func skin(g: Object) -> int:
	if g == null:
		return 0
	var found := 0
	var normal := _style(g, "button")
	if normal != null:
		found += 1
		var hover := _style(g, "button_hover")
		var pressed := _style(g, "button_pressed")
		var disabled := _style(g, "button_disabled")
		for b in buttons:
			b.add_theme_stylebox_override("normal", normal)
			b.add_theme_stylebox_override("hover", hover if hover != null else normal)
			b.add_theme_stylebox_override("pressed", pressed if pressed != null else normal)
			b.add_theme_stylebox_override("disabled", disabled if disabled != null else normal)
			b.add_theme_color_override("font_color", GOLD)
			b.add_theme_color_override("font_hover_color", Color(1, 0.92, 0.7))
			b.add_theme_font_size_override("font_size", 20)
			b.custom_minimum_size = Vector2(340, 62)
	for pair: Array in [[game_menu, "game_menu"], [options, "options"]]:
		var style := _style(g, pair[1])
		if style != null:
			found += 1
			(pair[0] as PanelContainer).add_theme_stylebox_override("panel", style)
	var back_art := start.get_node("Background") as TextureRect
	back_art.texture = game_frame(g, SKIN["background"][0], SKIN["background"][1])
	var logo := start.get_node("Column/Logo") as TextureRect
	logo.texture = game_frame(g, SKIN["logo"][0], SKIN["logo"][1])
	if logo.texture != null:
		found += 1
		start.get_node("Column/Title").visible = false
	if back_art.texture != null:
		found += 1
	return found


func _load_setting(key: StringName, default: Variant = null) -> Variant:
	return main.call("_setting", String(key), default) if main != null else default


func _save_setting(key: String, value: Variant) -> void:
	if main != null:
		main.call("_set_setting", key, value)
