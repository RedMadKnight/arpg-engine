## The viewer's menus, laid out as the game's own: the pause menu of the game's string list
## ConsolePause (Resume, Options, Change Difficulty, Quit; Achievements left out, there are none)
## plus our Developer Tools, and an Options window with the tabs and option names of the string
## list GameOptions (Gameplay, Video, Sound, Key Binding), only those the engine can honour. A
## start screen (Start Game, Options, Developer Tools, Quit Game) shows before the world; a small
## Menu button at the top left opens the menu or the developer tools.
##
## skin(g) dresses all of it, and the developer tools window, in the game's own interface art read
## from the game folder at run time (nothing of it is in this repository): the start screen's
## background and logo, the escape menu's frame, menu panels and framed buttons, each a frame of a
## texture atlas (SKIN) drawn as a nine-patch so its ornate ends keep their size. Without a game
## folder everything keeps Godot's plain look.
##
## Settings are kept in the viewer's settings (main.gd _setting / _set_setting). Those that touch
## the scene are applied here (video: the environment, the sun, the viewport) or by main.gd on
## setting_changed (item labels, subtitles, low effects).
extends Control

signal dev_tools_requested
signal quit_requested
signal setting_changed(key: String, value: Variant)

## Sound tab: the game's names for its volumes, and the audio bus each one sets.
const VOLUMES := [["Master Volume", "Master"], ["Effects Volume", "Effects"], ["Voice Volume", "Voice"],
		["Ambient Volume", "Ambience"], ["Music Volume", "Music"]]
const FPS_LIMITS := [0, 30, 60, 120, 144]
const RESOLUTIONS := [[1.0, "100%"], [0.75, "75% (FSR)"], [0.5, "50% (FSR)"]]
## Key Binding tab: the game's action names and our keys (fixed for now).
const KEYS := [["Move / Primary Skill / Interact", "Left mouse button"], ["Secondary Skill", "Right mouse button"],
		["Action Bar Skill 1", "1"], ["Action Bar Skill 2", "2"], ["Action Bar Skill 3", "3"],
		["Action Bar Skill 4", "4"], ["Town Portal Button", "T"], ["Toggle Sound", "M"],
		["Toggle Inventory Menu", "I"], ["Toggle Skills Menu", "K"],
		["Game Menu", "Esc"], ["Camera follows the hero", "C"], ["Frame the scene", "F"],
		["Turn the camera", "Q / E"], ["Move the camera", "W A S D, drag"], ["Zoom", "Mouse wheel"],
		["Developer Tools", "F10"]]

## The game's interface art: [texture, frame index, nine-patch margins (left, top, right, bottom)
## in the frame's pixels].
const SKIN := {
	"button": ["2DUI_Bnet_Buttons", 79, [56, 22, 56, 22]],
	"button_hover": ["2DUI_Bnet_Buttons", 78, [56, 22, 56, 22]],
	"button_pressed": ["2DUI_Bnet_Buttons", 77, [56, 22, 56, 22]],
	"button_disabled": ["2DUI_Bnet_Buttons", 76, [56, 22, 56, 22]],
	"small": ["2DUI_Bnet_Buttons", 37, [40, 18, 40, 18]],
	"small_hover": ["2DUI_Bnet_Buttons", 36, [40, 18, 40, 18]],
	"small_pressed": ["2DUI_Bnet_Buttons", 35, [40, 18, 40, 18]],
	"small_disabled": ["2DUI_Bnet_Buttons", 34, [40, 18, 40, 18]],
	"field": ["2DUI_Bnet_Buttons", 42, [12, 12, 12, 12]],
	"field_hover": ["2DUI_Bnet_Buttons", 44, [12, 12, 12, 12]],
	"field_pressed": ["2DUI_Bnet_Buttons", 45, [12, 12, 12, 12]],
	"tab_selected": ["2DUI_Bnet_Buttons", 45, [12, 12, 12, 12]],
	"game_menu": ["2DUI_Bnet_EscapeMenu", 0, [40, 110, 40, 40]],
	"options": ["2DUIConsoleMenu", 5, [40, 70, 40, 60]],
	"panel": ["2DUIConsoleMenu", 1, [30, 30, 30, 30]],
	"background": ["Battlenet_MainScreenBackground", 0, []],
	"logo": ["2DUIConsoleLogo_x1_1", 0, []],
}
const GOLD := Color(0.94, 0.78, 0.48)
const TEXT := Color(0.88, 0.82, 0.7)

var main: Node = null             # main.gd: its _setting and _set_setting
var env: Environment = null       # main.gd's environment and sun, for the video options
var sun: DirectionalLight3D = null
var menu_button: MenuButton
var game_menu: PanelContainer
var difficulty_menu: PanelContainer
var difficulty_box: VBoxContainer
var options: PanelContainer
var gameplay_box: VBoxContainer   # the Gameplay tab's rows (main.gd adds the language per world)
var sliders := {}                 # bus -> HSlider
var start: Control                # the start screen
var start_box: VBoxContainer      # its buttons
var buttons: Array[Button] = []   # the menus' big buttons, dressed by skin()
var options_from: Control         # the menu Options returns to (the start screen or the game menu)
var clock: Label
var theme_art: Theme = null       # the game-art theme skin() made (main.gd gives it to its window)
var difficulty_pick: Callable     # main.gd: called with the chosen difficulty's index
var words: RefCounted = null      # game_text.gd: the game's words in the chosen language


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	menu_button = MenuButton.new()
	menu_button.text = "Menu"
	menu_button.flat = false
	menu_button.position = Vector2(8, 8)
	menu_button.focus_mode = Control.FOCUS_NONE
	var popup := menu_button.get_popup()
	popup.add_item("Game Menu (Esc)", 0)
	popup.add_item("Developer Tools (F10)", 1)
	popup.id_pressed.connect(func(id: int) -> void:
		if id == 0:
			toggle_game_menu()
		else:
			dev_tools_requested.emit())
	add_child(menu_button)
	clock = Label.new()
	clock.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	clock.offset_left = -90
	clock.offset_top = 8
	clock.offset_right = -10
	clock.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	clock.add_theme_color_override("font_color", TEXT)
	clock.add_theme_constant_override("outline_size", 4)
	clock.add_theme_color_override("font_outline_color", Color.BLACK)
	clock.visible = bool(_load_setting("show_clock", false))
	add_child(clock)

	_build_start()

	game_menu = _centred_panel(Vector2(380, 0))
	var box := _column(game_menu, "Game Menu")
	for spec: Array in [["Resume", close_all], ["Options", func() -> void: open_options(game_menu)],
			["Change Difficulty", func() -> void:
				game_menu.visible = false
				difficulty_menu.visible = true],
			["Developer Tools", func() -> void:
				close_all()
				dev_tools_requested.emit()],
			["Quit", func() -> void: quit_requested.emit()]]:
		box.add_child(_menu_button(spec[0], spec[1]))

	difficulty_menu = _centred_panel(Vector2(500, 0))
	var levels := _column(difficulty_menu, "Change Difficulty")
	var scroll := ScrollContainer.new()  # sixteen and more levels: a list that scrolls
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(440, 420)
	levels.add_child(scroll)
	difficulty_box = VBoxContainer.new()
	difficulty_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	difficulty_box.add_theme_constant_override("separation", 2)
	scroll.add_child(difficulty_box)
	var back := _menu_button("Back", func() -> void:
		difficulty_menu.visible = false
		game_menu.visible = true)
	difficulty_menu.get_child(0).add_child(back)

	options = _centred_panel(Vector2(640, 560))
	var obox := VBoxContainer.new()
	options.add_child(obox)
	obox.add_child(_title("Options"))
	var tabs := TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	obox.add_child(tabs)
	var gameplay := _tab(tabs, "Gameplay")
	gameplay_box = VBoxContainer.new()  # the language row first (main.gd), then ours
	gameplay.add_child(gameplay_box)
	gameplay.add_child(_heading("Interface"))
	gameplay.add_child(_check("Item Labels", "item_labels", true, "Show the names of items on the ground."))
	gameplay.add_child(_check("Quest Dialog Subtitles", "subtitles", true, "Show what is said above the speaker."))
	gameplay.add_child(_check("Show Clock", "show_clock", false, "Show the time at the top right.", func(on: bool) -> void:
		clock.visible = on))
	_video_tab(_tab(tabs, "Video"))
	_sound_tab(_tab(tabs, "Sound"))
	_keys_tab(_tab(tabs, "Key Binding"))
	var oback := _menu_button("Back", func() -> void:
		options.visible = false
		if options_from != null:
			options_from.visible = true)
	oback.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	obox.add_child(oback)


func _process(_delta: float) -> void:
	if clock.visible:
		var t := Time.get_time_dict_from_system()
		clock.text = "%02d:%02d" % [t["hour"], t["minute"]]


func _build_start() -> void:
	start = Control.new()
	start.visible = false
	start.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(start)
	var shade := ColorRect.new()  # under the background art, or alone without it
	shade.color = Color(0.02, 0.015, 0.01)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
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
			["Quit", func() -> void: quit_requested.emit()]]:
		start_box.add_child(_menu_button(spec[0], spec[1]))


func _column(panel: PanelContainer, title: String) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	panel.add_child(box)
	box.add_child(_title(title))
	var items := VBoxContainer.new()
	items.add_theme_constant_override("separation", 6)
	box.add_child(items)
	return items


func _menu_button(text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(300, 52)
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(action)
	buttons.append(b)
	return b


func _tab(tabs: TabContainer, title: String) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.name = title
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tabs.add_child(scroll)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 6)
	scroll.add_child(box)
	return box


func _heading(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", GOLD)
	l.add_theme_font_size_override("font_size", 18)
	return l


func _row(text: String, control: Control, tip := "") -> HBoxContainer:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = text
	label.custom_minimum_size.x = 220
	label.tooltip_text = tip
	label.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_child(label)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(control)
	return row


func _check(text: String, key: String, default: bool, tip := "", also := Callable()) -> CheckBox:
	var box := CheckBox.new()
	box.text = text
	box.tooltip_text = tip
	box.focus_mode = Control.FOCUS_NONE
	box.button_pressed = bool(_load_setting(key, default))
	box.toggled.connect(func(on: bool) -> void:
		_save_setting(key, on)
		if also.is_valid():
			also.call(on)
		setting_changed.emit(key, on))
	return box


func _pick(items: Array, key: String, default: int, apply: Callable) -> OptionButton:
	var pick := OptionButton.new()
	pick.focus_mode = Control.FOCUS_NONE
	for text: String in items:
		pick.add_item(text)
	pick.selected = clampi(int(_load_setting(key, default)), 0, items.size() - 1)
	pick.item_selected.connect(func(i: int) -> void:
		_save_setting(key, i)
		apply.call(i))
	return pick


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
	return l


func _video_tab(box: VBoxContainer) -> void:
	box.add_child(_heading("Display"))
	box.add_child(_row("Display Mode", _pick(["Windowed", "Windowed (Fullscreen)", "Fullscreen"], "display_mode", 0,
			func(_i: int) -> void: apply_video()), "Windowed, borderless full screen or exclusive full screen."))
	var res: Array = RESOLUTIONS.map(func(r: Array) -> String: return r[1])
	box.add_child(_row("Resolution", _pick(res, "resolution", 1, func(_i: int) -> void: apply_video()),
			"The 3D scene's resolution, sharpened back up by FSR below 100%; the interface stays sharp."))
	box.add_child(_check("Vertical Sync", "vsync", true, "Synchronizes the framerate to the monitor.",
			func(_on: bool) -> void: apply_video()))
	var fps: Array = FPS_LIMITS.map(func(f: int) -> String: return "Off" if f == 0 else str(f))
	box.add_child(_row("Max Foreground FPS", _pick(fps, "max_fps", 0, func(_i: int) -> void: apply_video())))
	var gamma := HSlider.new()
	gamma.min_value = 50
	gamma.max_value = 150
	gamma.step = 1
	gamma.value = float(_load_setting("gamma", 100))
	gamma.value_changed.connect(func(v: float) -> void:
		_save_setting("gamma", v)
		apply_video())
	box.add_child(_row("Calibrate Gamma", gamma, "Adjust brightness for optimal viewing."))
	box.add_child(_heading("Quality"))
	box.add_child(_row("Shadow Quality", _pick(["Off", "Low", "High"], "shadows", 1, func(_i: int) -> void: apply_video())))
	box.add_child(_row("Anti-Aliasing", _pick(["Off", "FXAA", "MSAA 2x", "MSAA 4x"], "anti_aliasing", 0,
			func(_i: int) -> void: apply_video())))
	box.add_child(_check("SSAO", "ssao", false, "Screen space ambient occlusion: contact shadows.",
			func(_on: bool) -> void: apply_video()))
	box.add_child(_check("Reflections", "reflections", false, "Screen space reflections.",
			func(_on: bool) -> void: apply_video()))
	box.add_child(_check("Low FX", "low_fx", false, "Hides the particle effects."))


func _sound_tab(box: VBoxContainer) -> void:
	for pair: Array in VOLUMES:
		var bus: String = pair[1]
		var s := HSlider.new()
		s.min_value = 0
		s.max_value = 100
		s.step = 1
		s.value = float(_load_setting("volume_" + bus.to_lower(), 100))
		s.value_changed.connect(func(v: float) -> void:
			_save_setting("volume_" + bus.to_lower(), v)
			apply_sound())
		sliders[bus] = s
		box.add_child(_row(pair[0], s))
	box.add_child(_check("Enable Sound", "sound_on", true, "Enables or disables all sound (M).",
			func(_on: bool) -> void: apply_sound()))
	box.add_child(_check("Enable Music", "music_on", true, "Enables or disables all music.",
			func(_on: bool) -> void: apply_sound()))


func _keys_tab(box: VBoxContainer) -> void:
	for pair: Array in KEYS:
		var key := Label.new()
		key.text = pair[1]
		key.add_theme_color_override("font_color", TEXT)
		box.add_child(_row(pair[0], key))


## The difficulties main.gd read ([name, life, damage] each), the current one marked.
func set_difficulties(levels: Array, current: int, pick: Callable) -> void:
	difficulty_pick = pick
	set_meta("levels", levels)
	set_meta("level", current)
	for child in difficulty_box.get_children():
		buttons.erase(child)
		child.queue_free()
	var labels := []
	for level: Array in levels:
		var name := String(level[0])
		var parts := name.split(" ", false, 1)  # Torment IV: the game's word and the number
		name = tr_word(parts[0]) + (" " + parts[1] if parts.size() > 1 else "")
		labels.append("%s (%s x%s, %s x%s)" % [name, tr_word("Life"), level[1], tr_word("Damage"), level[2]])
	for i in labels.size():
		var b := _menu_button(String(labels[i]), func() -> void:
			difficulty_pick.call(i)
			set_difficulties(levels, i, pick)
			close_all())
		b.disabled = i == current  # as the game shows the one in play
		b.set_meta("en", b.text)    # already in the language
		b.set_meta("done", true)
		difficulty_box.add_child(b)
	if main_game != null:
		_dress_buttons(difficulty_box)
	for b: Button in difficulty_box.get_children():
		b.custom_minimum_size = Vector2(400, 46)
		b.add_theme_font_size_override("font_size", 16)


## The saved volumes, sound and music switches on the audio buses (a bus not made yet is skipped).
func apply_sound() -> void:
	for pair: Array in VOLUMES:
		var bus: String = pair[1]
		var at := AudioServer.get_bus_index(bus)
		if at == -1:
			continue
		var v := float(_load_setting("volume_" + bus.to_lower(), 100)) / 100.0
		if bus == "Master":
			AudioServer.set_bus_mute(at, not bool(_load_setting("sound_on", true)))
		if bus == "Music":
			AudioServer.set_bus_mute(at, not bool(_load_setting("music_on", true)))
		# the bus's own level (audio.gd BUS_VOLUME) stays; the slider scales it
		AudioServer.set_bus_volume_db(at, linear_to_db(maxf(v, 0.0001)) + float(get_meta("base_" + bus, 0.0)))


## Remembers each bus's level as audio.gd set it, before the sliders scale it.
func remember_bus_levels() -> void:
	for pair: Array in VOLUMES:
		var at := AudioServer.get_bus_index(pair[1])
		if at != -1 and not has_meta("base_" + pair[1]):
			set_meta("base_" + pair[1], AudioServer.get_bus_volume_db(at))


## The saved video settings on the window, viewport, environment and sun.
func apply_video() -> void:
	var mode := int(_load_setting("display_mode", 0))
	var want: int = [DisplayServer.WINDOW_MODE_WINDOWED, DisplayServer.WINDOW_MODE_FULLSCREEN,
			DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN][clampi(mode, 0, 2)]
	if DisplayServer.window_get_mode() != want and DisplayServer.get_name() != "headless":
		DisplayServer.window_set_mode(want)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if bool(_load_setting("vsync", true))
			else DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = FPS_LIMITS[clampi(int(_load_setting("max_fps", 0)), 0, FPS_LIMITS.size() - 1)]
	var vp := get_viewport()
	var scale: float = RESOLUTIONS[clampi(int(_load_setting("resolution", 1)), 0, RESOLUTIONS.size() - 1)][0]
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if scale < 1.0 else Viewport.SCALING_3D_MODE_BILINEAR
	vp.scaling_3d_scale = scale
	var aa := int(_load_setting("anti_aliasing", 0))
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if aa == 1 else Viewport.SCREEN_SPACE_AA_DISABLED
	vp.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][clampi(aa, 0, 3)]
	if env != null:
		env.adjustment_enabled = true
		env.adjustment_brightness = float(_load_setting("gamma", 100)) / 100.0
		env.ssao_enabled = bool(_load_setting("ssao", false))
		env.ssr_enabled = bool(_load_setting("reflections", false))
	if sun != null:
		var shadows := int(_load_setting("shadows", 1))
		sun.shadow_enabled = shadows > 0
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if shadows == 2 \
				else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		RenderingServer.directional_shadow_atlas_set_size(4096 if shadows == 2 else 2048, true)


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
	difficulty_menu.visible = false
	options.visible = false
	start.visible = false


func is_open() -> bool:
	return game_menu.visible or difficulty_menu.visible or options.visible or start.visible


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


static func _style(g: Object, key: String, content := 0.6) -> StyleBoxTexture:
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
		box.content_margin_left = m[0] * content
		box.content_margin_right = m[2] * content
		box.content_margin_top = m[1] * content
		box.content_margin_bottom = m[3] * content
	return box


## A theme of the game's art for every control the menus and the developer tools use.
static func make_theme(g: Object) -> Theme:
	var small := _style(g, "small", 0.5)
	if small == null:
		return null
	var t := Theme.new()
	var small_hover := _style(g, "small_hover", 0.5)
	var small_pressed := _style(g, "small_pressed", 0.5)
	var small_disabled := _style(g, "small_disabled", 0.5)
	var field := _style(g, "field", 0.7)
	var field_hover := _style(g, "field_hover", 0.7)
	var field_pressed := _style(g, "field_pressed", 0.7)
	for kind: String in ["Button", "MenuButton"]:
		t.set_stylebox("normal", kind, small)
		t.set_stylebox("hover", kind, small_hover)
		t.set_stylebox("pressed", kind, small_pressed)
		t.set_stylebox("disabled", kind, small_disabled)
		t.set_stylebox("focus", kind, StyleBoxEmpty.new())
	for kind: String in ["CheckBox", "CheckButton"]:  # no frame: the box and the words, as the game's
		for state: String in ["normal", "hover", "pressed", "disabled", "hover_pressed", "focus"]:
			t.set_stylebox(state, kind, StyleBoxEmpty.new())
	for kind: String in ["OptionButton", "LineEdit"]:
		t.set_stylebox("normal", kind, field)
		t.set_stylebox("focus", kind, StyleBoxEmpty.new())
	t.set_stylebox("hover", "OptionButton", field_hover)
	t.set_stylebox("pressed", "OptionButton", field_pressed)
	t.set_stylebox("disabled", "OptionButton", field)
	t.set_stylebox("read_only", "LineEdit", field)
	for kind: String in ["Button", "MenuButton", "OptionButton", "CheckBox", "CheckButton"]:
		t.set_color("font_color", kind, GOLD)
		t.set_color("font_hover_color", kind, Color(1, 0.92, 0.7))
		t.set_color("font_pressed_color", kind, Color(1, 0.92, 0.7))
	for kind: String in ["Label", "LineEdit", "ItemList", "Tree", "RichTextLabel"]:
		t.set_color("font_color", kind, TEXT)
	t.set_color("default_color", "RichTextLabel", TEXT)
	t.set_stylebox("tab_selected", "TabContainer", _style(g, "tab_selected", 0.8))
	t.set_stylebox("tab_unselected", "TabContainer", field)
	t.set_stylebox("tab_hovered", "TabContainer", field_hover)
	t.set_color("font_selected_color", "TabContainer", Color(1, 0.92, 0.7))
	t.set_color("font_unselected_color", "TabContainer", GOLD)
	var dark := StyleBoxFlat.new()
	dark.bg_color = Color(0.05, 0.035, 0.025, 0.85)
	dark.border_color = Color(0.35, 0.26, 0.16)
	dark.set_border_width_all(1)
	dark.set_content_margin_all(6)
	t.set_stylebox("panel", "TabContainer", dark)
	t.set_stylebox("panel", "ItemList", dark)
	t.set_stylebox("panel", "Tree", dark)
	t.set_stylebox("panel", "PopupMenu", dark)
	var picked := StyleBoxFlat.new()
	picked.bg_color = Color(0.45, 0.12, 0.05, 0.9)
	t.set_stylebox("selected", "ItemList", picked)
	t.set_stylebox("selected_focus", "ItemList", picked)
	t.set_stylebox("selected", "Tree", picked)
	t.set_stylebox("selected_focus", "Tree", picked)
	t.set_stylebox("hover", "PopupMenu", picked)
	var panel := _style(g, "panel", 0.8)
	if panel != null:
		t.set_stylebox("panel", "PanelContainer", panel)
	var window := _style(g, "options", 0.5)
	if window != null:
		window.expand_margin_top = 34  # the frame's header behind the title bar
		window.expand_margin_left = 14
		window.expand_margin_right = 14
		window.expand_margin_bottom = 14
		t.set_stylebox("embedded_border", "Window", window)
		t.set_stylebox("embedded_unfocused_border", "Window", window)
	t.set_color("title_color", "Window", GOLD)
	t.set_constant("title_height", "Window", 34)
	return t


func _dress_buttons(where: Node) -> void:
	var normal := _style(main_game, "button")
	if normal == null:
		return
	var hover := _style(main_game, "button_hover")
	var pressed := _style(main_game, "button_pressed")
	var disabled := _style(main_game, "button_disabled")
	for b in buttons:
		if not where.is_ancestor_of(b) and where != self:
			continue
		b.add_theme_stylebox_override("normal", normal)
		b.add_theme_stylebox_override("hover", hover if hover != null else normal)
		b.add_theme_stylebox_override("pressed", pressed if pressed != null else normal)
		b.add_theme_stylebox_override("disabled", disabled if disabled != null else normal)
		b.add_theme_color_override("font_color", GOLD)
		b.add_theme_color_override("font_hover_color", Color(1, 0.92, 0.7))
		b.add_theme_color_override("font_disabled_color", Color(1, 0.92, 0.7))
		b.add_theme_font_size_override("font_size", 20)
		b.custom_minimum_size.y = 62
		b.custom_minimum_size.x = maxf(b.custom_minimum_size.x, 340)


var main_game: Object = null


## Dresses the menus in the game's interface art (see SKIN). Returns how many pieces it found.
func skin(g: Object) -> int:
	if g == null:
		return 0
	main_game = g
	var found := 0
	theme_art = make_theme(g)
	if theme_art != null:
		found += 1
		theme = theme_art
	_dress_buttons(self)
	for pair: Array in [[game_menu, "game_menu"], [difficulty_menu, "game_menu"], [options, "options"]]:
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


func tr_word(english: String) -> String:
	return String(words.call("text", english)) if words != null else english


## Every label, button, list item and tab of the menus in the language of `words` (game_text.gd);
## the English stays in each control's "en" meta so a later language starts from it again.
func localize(game_words: RefCounted) -> void:
	words = game_words
	_localize(self)
	var popup := menu_button.get_popup()
	for i in popup.item_count:
		if not popup.has_meta("en%d" % i):
			popup.set_meta("en%d" % i, popup.get_item_text(i))
		var en := String(popup.get_meta("en%d" % i))
		var key := en.get_slice(" (", 0)
		popup.set_item_text(i, en.replace(key, tr_word(key)))
	if difficulty_pick.is_valid() and has_meta("levels"):
		set_difficulties(get_meta("levels"), int(get_meta("level")), difficulty_pick)


func _localize(node: Node) -> void:
	if node.has_meta("no_tr") or node.has_meta("done"):
		return
	if node is OptionButton:
		var pick := node as OptionButton
		for i in pick.item_count:
			if not pick.has_meta("en%d" % i):
				pick.set_meta("en%d" % i, pick.get_item_text(i))
			pick.set_item_text(i, tr_word(String(pick.get_meta("en%d" % i))))
	elif node is Button or node is Label:
		if not node.has_meta("en"):
			node.set_meta("en", node.get("text"))
		node.set("text", tr_word(String(node.get_meta("en"))))
	if node is TabContainer:
		var tabs := node as TabContainer
		for i in tabs.get_tab_count():
			tabs.set_tab_title(i, tr_word(String(tabs.get_tab_control(i).name)))
	if node == clock:
		return
	for child in node.get_children():
		_localize(child)


func _load_setting(key: String, default: Variant = null) -> Variant:
	return main.call("_setting", key, default) if main != null else default


func _save_setting(key: String, value: Variant) -> void:
	if main != null:
		main.call("_set_setting", key, value)
