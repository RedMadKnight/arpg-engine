## The viewer's menus. A small Menu button at the top left opens the game menu or the developer tools
## (the export, game folder, lists, world check boxes, parts and animations: main.gd's former side
## panels, now in a window). The game menu (Esc) is laid out as a game's: Resume Game, Options, Quit
## Game; Options holds Gameplay (the hero, weapon, armour, difficulty, camera and the names'
## language, filled by main.gd), Sound (a volume per bus and mute) and Video (full screen, vertical
## sync), kept in the viewer's settings. The layout and words are ours.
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

	game_menu = _centred_panel(Vector2(320, 0))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	game_menu.add_child(box)
	box.add_child(_title("Game Menu"))
	for spec: Array in [["Resume Game", close_all], ["Options", open_options],
			["Quit Game", func() -> void: quit_requested.emit()]]:
		var b := Button.new()
		b.text = spec[0]
		b.custom_minimum_size = Vector2(260, 40)
		b.pressed.connect(spec[1])
		box.add_child(b)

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
	var back := Button.new()
	back.text = "Back"
	back.pressed.connect(func() -> void:
		options.visible = false
		game_menu.visible = true)
	obox.add_child(back)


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
	if is_open():
		close_all()
	else:
		game_menu.visible = true


func open_options() -> void:
	game_menu.visible = false
	options.visible = true


func close_all() -> void:
	game_menu.visible = false
	options.visible = false


func is_open() -> bool:
	return game_menu.visible or options.visible


func _load_setting(key: StringName, default: Variant = null) -> Variant:
	return main.call("_setting", String(key), default) if main != null else default


func _save_setting(key: String, value: Variant) -> void:
	if main != null:
		main.call("_set_setting", key, value)
