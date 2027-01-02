## The viewer's menus, laid out as the game's own on the computer:
##  - the game menu (Esc) over the darkened world: the logo and "Game Menu (Esc)" at the top left
##    with Options, Developer Tools (ours, where the game has its customer service), Leave Game and
##    Exit Game under it; the current settings at the right (the place, the difficulty's emblem and
##    name, Lower / Raise / Change Difficulty); Return to Game at the bottom;
##  - the Game Difficulty window: the chosen difficulty's emblem and numbers at the left, a stained
##    glass window for each difficulty in a row at the right, OK and Cancel;
##  - the Options window: its pages as a column of buttons at the left (Video, Sound, Gameplay, Key
##    Bindings), the page at the right, Defaults, Apply, Accept and Cancel at the bottom (Cancel puts
##    back what the window changed, Defaults the shown page's defaults); Key Bindings a table of
##    Command, Key 1 and Key 2;
##  - a start screen (Start Game, Options, Developer Tools, Exit Game) at the left of the game's
##    main screen art, before the world;
##  - a small Menu button at the top left that opens the menu or the developer tools.
## The words are the game's (string lists ConsolePause, GameOptions, General and others, see
## localize), the options only those the engine can honour.
##
## skin(g) dresses all of it, and the developer tools window, in the game's own interface art read
## from the game folder at run time (nothing of it is in this repository): the start screen's
## background and logo, the menu frames, framed buttons and the difficulty windows and emblems, each
## a frame of a texture atlas (SKIN, DIFFICULTY_ART) drawn as a nine-patch where its ornate ends
## must keep their size. Without a game folder everything keeps Godot's plain look.
##
## Settings are kept in the viewer's settings (main.gd _setting / _set_setting). Those that touch
## the scene are applied here (video: the environment, the sun, the viewport) or by main.gd on
## setting_changed (item labels, subtitles, low effects).
extends Control

signal dev_tools_requested
signal achievements_requested
signal films_requested                # Cinematics: main.gd opens the films' list (cutscene.gd)
signal quit_requested
signal setting_changed(key: String, value: Variant)
signal hero_chosen(hero: Dictionary)  # Start Game with a hero of the Select Hero screen
signal hero_removed(id: String)
signal leaving                        # Leave Game or Exit Game: main.gd saves the hero first
signal preview_wanted(actor: String, hero: Dictionary)  # the hero (or class) for main.gd's stage

const HeroesLib := preload("res://viewer/heroes.gd")
const UiDialogLib := preload("res://viewer/ui_dialog.gd")
# the game menu's buttons the engine has nothing behind (GameMenu.ui), left out of its stacks
const GAME_MENU_SKIP := ["CreditsButton", "AnniversaryInfoButton", "ExpansionInfoButton",
		"button_logout", "button_openGameToPublic", "koKR_Icons", "HeroRactor"]

## Sound page: the game's names for its volumes, and the audio bus each one sets.
const VOLUMES := [["Master Volume", "Master"], ["Effects Volume", "Effects"], ["Voice Volume", "Voice"],
		["Ambient Volume", "Ambience"], ["Music Volume", "Music"]]
## Each volume's switch, a box at its row's end: its setting and what it says (the last three are ours).
const SOUND_SWITCHES := {"Master": ["sound_on", "Enables or disables all sound."],
		"Music": ["music_on", "Enables or disables all music."], "Effects": ["effects_on", "Effects Volume"],
		"Voice": ["voice_on", "Voice Volume"], "Ambience": ["ambience_on", "Ambient Volume"]}
const FPS_LIMITS := [0, 30, 60, 120, 144]
const RESOLUTIONS := [[1.0, "100%"], [0.75, "75% (FSR)"], [0.5, "50% (FSR)"]]
## Key Bindings page: the game's command names and our keys: [command, key 1, key 2, action]. Those
## with an action are bound by the player (a click on the key, then the new key; Esc keeps the old):
## main.gd key_of / bind_key, kept in the settings.
const KEYS := [["Move / Primary Skill / Interact", "LMB", ""], ["Secondary Skill", "RMB", ""],
		["Action Bar Skill 1", "1", "", "skill1"], ["Action Bar Skill 2", "2", "", "skill2"],
		["Action Bar Skill 3", "3", "", "skill3"], ["Action Bar Skill 4", "4", "", "skill4"],
		["Health Potion", "R", "", "potion"], ["Town Portal Button", "T", "", "portal"], ["Toggle Sound", "M", "", "sound"],
		["Toggle Inventory Menu", "I", "", "inventory"], ["Toggle Skills Menu", "K", "", "skills"],
		["Toggle Hero Menu", "P", "", "attributes"], ["Emotes", "V", "", "emotes"],
		["Game Menu", "Esc", ""], ["Camera follows the hero", "C", ""], ["Frame the scene", "F", ""],
		["Turn the camera", "Q", "E"], ["Move the camera", "W A S D", "Drag"], ["Zoom", "Mouse wheel", ""],
		["Developer Tools", "F10", ""]]
## The Options pages in the game's order (those the engine has).
const PAGES := ["Video", "Sound", "Gameplay", "Key Bindings"]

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
	"emblem_back": ["2DUI_Bnet_GameDifficulty", 0, []],
}
## The difficulty windows' art: for each difficulty (Normal, Hard, Expert, Master, Torment I-XVI)
## [texture, first frame of its stained glass window (dim, lit, chosen), first frame of its emblem
## (dim, lit)], as the game's 2DUI_Bnet_GameDifficulty atlases hold them (our reading of the frames).
static func difficulty_art(i: int) -> Array:
	if i < 5:
		return ["2DUI_Bnet_GameDifficulty", 11 + 3 * i, 1 + 2 * i]
	var j := (i - 5) % 5
	var sheet: String = ["2DUI_Bnet_GameDifficulty2", "2DUI_Bnet_GameDifficulty3", "2DUI_Bnet_GameDifficulty4"][mini((i - 5) / 5, 2)]
	return [sheet, 3 * j, 15 + 2 * j]


const GOLD := Color(0.94, 0.78, 0.48)
const TEXT := Color(0.88, 0.82, 0.7)
const DIM := Color(0.6, 0.55, 0.47)

var main: Node = null             # main.gd: its _setting and _set_setting
var env: Environment = null       # main.gd's environment and sun, for the video options
var sun: DirectionalLight3D = null
var menu_button: MenuButton
var game_menu: Control            # the game menu over the darkened world
var game_menu_dialog: Control = null  # the game's own (GameMenu.ui), once the game is open
var confirm_dialog: Control = null    # the game's question window (Confirmation.ui)
var difficulty_menu: PanelContainer
var cards_box: HBoxContainer      # the difficulty window's stained glass windows
var difficulty_info: VBoxContainer
var options: PanelContainer
var pages := {}                   # Options page name -> its ScrollContainer
var page_buttons := {}            # Options page name -> its button
var page_keys := {}               # Options page name -> the setting keys it shows
var setting_controls := {}        # setting key -> [control, default]
var shown_page := ""
var kept := {}                    # the settings as the Options window found them (Cancel)
var gameplay_box: VBoxContainer   # the Gameplay page's rows (main.gd adds the language per world)
var sliders := {}                 # bus -> HSlider
var start: Control                # the start screen
var start_box: VBoxContainer      # its buttons
var buttons: Array[Button] = []   # the menus' big buttons, dressed by skin()
var small_buttons: Array[Button] = []
var options_from: Control         # the menu Options returns to (the start screen or the game menu)
var clock: Label
var framed_clock: Control = null  # the game's clock, in its minimap frame (main.gd): ours gives way to it
var place_label: Label            # the game menu's current settings: the place
var level_label: Label            #   the difficulty's name
var emblem: TextureRect           #   and its emblem
var theme_art: Theme = null       # the game-art theme skin() made (main.gd gives it to its window)
var difficulty_pick: Callable     # main.gd: called with the chosen difficulty's index
var difficulty_open: Callable     # main.gd: whether a difficulty's index may be chosen now (none: all)
var chosen_level := 0             # the difficulty window's choice before OK
var words: RefCounted = null      # game_text.gd: the game's words in the chosen language
var building_page := ""
var heroes_screen: Control        # Select Hero
var create_screen: PanelContainer # Create New Hero
var hero_list: VBoxContainer
var hero_title: Label
var hero_subtitle: Label
var loading: Label
var delete_dialog: ConfirmationDialog
var class_grid: GridContainer
var name_edit: LineEdit
var create_note: Label
var hero_classes: Array = []      # [[game word, male actor, female actor]] (main.gd)
var chosen_hero := {}
var pick_class := 0
var pick_female := false
var preview: Control = null       # main.gd's hero stage, in the middle of the hero screens
var loading_screen: Control       # the act's loading art while a world is built
var loading_place: Label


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
	game_mode = kept_mode()
	_build_start()
	_build_heroes()
	_build_game_menu()
	_build_difficulty()
	_build_options()
	_build_loading()


func _process(_delta: float) -> void:
	if loading_screen != null and loading_screen.visible:
		_light_diamonds()
	if clock.visible:
		clock.self_modulate.a = 0.0 if framed_clock != null and framed_clock.is_visible_in_tree() else 1.0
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
	var column := VBoxContainer.new()  # the game's main screen: its column at the left
	column.name = "Column"
	column.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	column.offset_left = 40
	column.offset_right = 460
	column.offset_top = 20
	column.offset_bottom = -40
	column.add_theme_constant_override("separation", 10)
	start.add_child(column)
	var logo := TextureRect.new()
	logo.name = "Logo"
	logo.custom_minimum_size = Vector2(0, 220)
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	column.add_child(logo)
	var start_title := _title("ARPG Engine")
	start_title.name = "Title"
	column.add_child(start_title)
	var gap := Control.new()
	gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gap.size_flags_stretch_ratio = 0.4
	column.add_child(gap)
	start_box = VBoxContainer.new()
	start_box.add_theme_constant_override("separation", 6)
	start_box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	column.add_child(start_box)
	start_box.add_child(_menu_button("Start Game", func() -> void: open_heroes()))
	for spec: Array in [["Cinematics", func() -> void: films_requested.emit()],
			["Options", func() -> void: open_options(start)],
			["Developer Tools", func() -> void: dev_tools_requested.emit()],
			["Exit Game", func() -> void: quit_requested.emit()]]:
		var b := _small_button(spec[0], spec[1])
		b.custom_minimum_size = Vector2(260, 44)
		b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		start_box.add_child(b)
	var rest := Control.new()
	rest.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(rest)


func _build_game_menu() -> void:
	game_menu = Control.new()
	game_menu.visible = false
	game_menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(game_menu)
	var shade := ColorRect.new()  # the world stays behind, darkened
	shade.color = Color(0, 0, 0, 0.6)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	game_menu.add_child(shade)
	var left := VBoxContainer.new()
	left.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	left.position = Vector2(50, 30)
	left.custom_minimum_size = Vector2(300, 0)
	left.add_theme_constant_override("separation", 8)
	game_menu.add_child(left)
	var logo := TextureRect.new()
	logo.name = "Logo"
	logo.custom_minimum_size = Vector2(300, 190)
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	left.add_child(logo)
	var caption := HBoxContainer.new()
	caption.alignment = BoxContainer.ALIGNMENT_CENTER
	left.add_child(caption)
	var title := _caption("Game Menu", 18, GOLD)
	caption.add_child(title)
	var esc := _caption(" (Esc)", 18, GOLD)
	esc.set_meta("no_tr", true)
	caption.add_child(esc)
	var gap := Control.new()
	gap.custom_minimum_size.y = 24
	left.add_child(gap)
	for spec: Array in [["Options", func() -> void: open_options(game_menu)],
			["Developer Tools", func() -> void:
				close_all()
				dev_tools_requested.emit()],
			["Leave Game", func() -> void:
				leaving.emit()
				open_heroes()],
			["Exit Game", func() -> void:
				leaving.emit()
				quit_requested.emit()]]:
		var b := _small_button(spec[0], spec[1])
		b.custom_minimum_size = Vector2(260, 44)
		b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		left.add_child(b)

	var right := VBoxContainer.new()  # the current settings
	right.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	right.offset_left = -360
	right.offset_right = -50
	right.offset_top = 90
	right.add_theme_constant_override("separation", 8)
	game_menu.add_child(right)
	right.add_child(_caption("Current Settings", 15, DIM))
	place_label = _caption("", 20, GOLD)
	place_label.set_meta("no_tr", true)
	right.add_child(place_label)
	var gap2 := Control.new()
	gap2.custom_minimum_size.y = 12
	right.add_child(gap2)
	for spec: Array in [["Lower Difficulty", func() -> void: _step_difficulty(-1)],
			["Raise Difficulty", func() -> void: _step_difficulty(1)],
			["Change Difficulty", func() -> void: open_difficulty()]]:
		var b := _small_button(spec[0], spec[1])
		b.name = String(spec[0]).replace(" ", "")
		b.custom_minimum_size = Vector2(260, 40)
		b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		right.add_child(b)
	var back := Control.new()  # the emblem on its backdrop
	back.custom_minimum_size = Vector2(150, 150)
	back.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	right.add_child(back)
	var backdrop := TextureRect.new()
	backdrop.name = "Backdrop"
	backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	backdrop.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	back.add_child(backdrop)
	emblem = TextureRect.new()
	emblem.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	emblem.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	emblem.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	emblem.offset_left = 30
	emblem.offset_right = -30
	emblem.offset_top = 10
	emblem.offset_bottom = -50
	back.add_child(emblem)
	level_label = _caption("", 18, GOLD)
	level_label.set_meta("no_tr", true)
	right.add_child(level_label)

	var bottom := _menu_button("Return to Game", close_all)
	bottom.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	bottom.grow_horizontal = Control.GROW_DIRECTION_BOTH
	bottom.offset_top = -170
	bottom.offset_bottom = -110
	game_menu.add_child(bottom)


func _build_difficulty() -> void:
	difficulty_menu = _centred_panel(Vector2(1120, 600))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	difficulty_menu.add_child(box)
	box.add_child(_title("Game Difficulty"))
	var split := HBoxContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", 12)
	box.add_child(split)
	difficulty_info = VBoxContainer.new()  # the chosen difficulty: emblem, name, numbers
	difficulty_info.custom_minimum_size = Vector2(260, 0)
	difficulty_info.add_theme_constant_override("separation", 6)
	split.add_child(difficulty_info)
	var scroll := ScrollContainer.new()  # twenty windows: a row that scrolls
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	split.add_child(scroll)
	cards_box = HBoxContainer.new()
	cards_box.add_theme_constant_override("separation", 4)
	scroll.add_child(cards_box)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 30)
	box.add_child(row)
	row.add_child(_small_button("OK", func() -> void:
		if before_game.is_valid():  # for a game not begun yet (pick_difficulty)
			var picked := before_game
			var fits := _level_open(chosen_level)
			close_pick_difficulty()
			if fits:
				picked.call(chosen_level)
			return
		if difficulty_pick.is_valid() and has_meta("levels") and _level_open(chosen_level):
			difficulty_pick.call(chosen_level)
			set_difficulties(get_meta("levels"), chosen_level, difficulty_pick)
		difficulty_menu.visible = false
		game_menu.visible = true))
	row.add_child(_small_button("Cancel", func() -> void:
		if before_game.is_valid():
			close_pick_difficulty()
			return
		difficulty_menu.visible = false
		game_menu.visible = true))


func _build_options() -> void:
	options = _centred_panel(Vector2(980, 640))
	var obox := VBoxContainer.new()
	obox.add_theme_constant_override("separation", 8)
	options.add_child(obox)
	obox.add_child(_title("Options"))
	var split := HBoxContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", 14)
	obox.add_child(split)
	var side := VBoxContainer.new()  # the pages, as the game's column of buttons
	side.custom_minimum_size.x = 230
	side.add_theme_constant_override("separation", 4)
	split.add_child(side)
	var body := Control.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(body)
	for page: String in PAGES:
		var b := Button.new()
		b.text = page
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(230, 40)
		b.pressed.connect(func() -> void: show_page(page))
		side.add_child(b)
		page_buttons[page] = b
		var scroll := ScrollContainer.new()
		scroll.name = page
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		body.add_child(scroll)
		var box := VBoxContainer.new()
		box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.add_theme_constant_override("separation", 6)
		scroll.add_child(box)
		pages[page] = scroll
		page_keys[page] = []
		building_page = page
		match page:
			"Video":
				_video_tab(box)
			"Sound":
				_sound_tab(box)
			"Gameplay":
				gameplay_box = VBoxContainer.new()  # the language row first (main.gd), then ours
				box.add_child(gameplay_box)
				box.add_child(_heading("Game Settings"))
				box.add_child(_row("Mode", _pick(["Campaign", "Adventure Mode"], "game_mode", 0, func(i: int) -> void:
					game_mode = "adventure" if i == 1 else ""), "The mode of the next game, or of this one once accepted."))
				box.add_child(_heading("Interface"))
				box.add_child(_check("Item Labels", "item_labels", true, "Show the names of items on the ground."))
				box.add_child(_check("Quest Dialog Subtitles", "subtitles", true, "Show what is said above the speaker."))
				# the floating combat text (main.gd float_number): the game's options and defaults
				box.add_child(_check("Display Damage Numbers", "damage_numbers", false,
						"Display floating numbers above monsters, showing normal damage dealt by the player."))
				box.add_child(_check("Display Critical Damage Numbers", "crit_numbers", true,
						"Display floating numbers above monsters, showing critical damage dealt by the player."))
				box.add_child(_check("Display Defensive Messages", "defensive_numbers", true,
						"Display floating numbers above monsters, showing blocks, parries, and dodges."))
				box.add_child(_check("Display Healing Numbers", "heal_numbers", false,
						"Display floating health numbers above heroes, showing healing effects on player."))
				box.add_child(_check("Display Long Floating Combat Numbers", "long_numbers", false,
						"Toggles Abbreviated Floating Combat Numbers"))
				# the floating health bars (main.gd _health_bars, braki 83): the console's options, off
				box.add_child(_check("Player Health Bars", "player_health_bars", false,
						"Show a health bar over your hero."))
				box.add_child(_check("Monster Health Bars", "monster_health_bars", false,
						"Show a health bar over every hostile monster in view."))
				box.add_child(_check("Player Names", "player_names", false, "Show your hero's name over it."))
				box.add_child(_check("Disable Cutscenes", "cutscenes_off", false,
						"Do not play the films at act changes or the acts' interstitials."))
				box.add_child(_check("Show Clock", "show_clock", false, "Show the time at the top right.", func(on: bool) -> void:
					clock.visible = on))
				# the pad's rumble (main.gd vibrate, braki2 197; ours: the console game has no such option)
				box.add_child(_check("Vibration", "vibration", true, "Let the gamepad vibrate."))
			"Key Bindings":
				_keys_tab(box)
	building_page = ""
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	obox.add_child(row)
	row.add_child(_small_button("Defaults", func() -> void: _restore(shown_page, true)))
	var push := Control.new()
	push.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(push)
	row.add_child(_small_button("Apply", func() -> void:
		kept = _current_settings()
		if game_mode != mode_before:
			mode_applied = true
		mode_before = game_mode))
	row.add_child(_small_button("Accept", func() -> void:
		_leave_options()
		_offer_mode()))
	row.add_child(_small_button("Cancel", _cancel_options))
	show_page(PAGES[0])


func show_page(page: String) -> void:
	shown_page = page
	for p: String in PAGES:
		pages[p].visible = p == page
		(page_buttons[p] as Button).set_pressed_no_signal(p == page)


func _cancel_options() -> void:
	for page: String in PAGES:
		_restore(page, false)
	game_mode = mode_before
	_leave_options()


func _leave_options() -> void:
	options.visible = false
	if options_from != null:
		options_from.visible = true
	if options_from == start:
		start.get_node("Column").visible = true


func _current_settings() -> Dictionary:
	var out := {}
	for key: String in setting_controls:
		out[key] = _load_setting(key, setting_controls[key][1])
	return out


## Puts a page's settings back: to the defaults, or to what the window found.
func _restore(page: String, to_default: bool) -> void:
	for key: String in page_keys.get(page, []):
		var pair: Array = setting_controls[key]
		var value: Variant = pair[1] if to_default else kept.get(key, pair[1])
		var c: Control = pair[0]
		if c is CheckBox:
			(c as CheckBox).button_pressed = bool(value)
		elif c is OptionButton:
			var pick := c as OptionButton
			pick.select(int(value))
			pick.item_selected.emit(int(value))
		elif c is Range:
			(c as Range).value = float(value)


func _register(key: String, control: Control, default: Variant) -> void:
	setting_controls[key] = [control, default]
	if not building_page.is_empty():
		(page_keys[building_page] as Array).append(key)


func _caption(text: String, font_size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_constant_override("outline_size", 4)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	return l


func _menu_button(text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(300, 52)
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(action)
	buttons.append(b)
	return b


## A button of the game's smaller frame (the theme's Button).
func _small_button(text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(170, 40)
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(action)
	small_buttons.append(b)
	return b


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
	_register(key, box, default)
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
	_register(key, pick, default)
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


## The Key Bindings page: the game's table of Command, Key 1 and Key 2.
var binding: Array = []  # [action, its button] waiting for a key


func _input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if binding.is_empty() or k == null or not k.pressed or k.echo:
		return
	get_viewport().set_input_as_handled()
	var action: String = binding[0]
	var b: Button = binding[1]
	binding = []
	if k.keycode != KEY_ESCAPE:
		main.call("bind_key", action, int(k.keycode))
	# every bound key shown again (a swap changes another)
	for other: Button in (b.get_parent().get_children() if is_instance_valid(b) else []).filter(func(c: Node) -> bool: return c is Button and c.has_meta("action")):
		other.text = OS.get_keycode_string(int(main.call("key_of", String(other.get_meta("action")))))
	if is_instance_valid(b):
		b.text = OS.get_keycode_string(int(main.call("key_of", action)))
	if main.get("hud") != null:
		main.call("_show_slots", main.call("_native_game"))


func _keys_tab(box: VBoxContainer) -> void:
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 4)
	box.add_child(grid)
	for head: String in ["Command", "Key 1", "Key 2"]:
		var b := Button.new()  # the column heads: framed, as the game's
		b.text = head
		b.disabled = true
		b.focus_mode = Control.FOCUS_NONE
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(150, 34)
		grid.add_child(b)
	var general := _heading("General")
	grid.add_child(general)
	grid.add_child(Control.new())
	grid.add_child(Control.new())
	for spec: Array in KEYS:
		var command := Label.new()
		command.text = spec[0]
		command.custom_minimum_size.x = 260
		grid.add_child(command)
		if spec.size() > 3 and main != null:  # bound by the player: a click, then the key
			var action: String = spec[3]
			var b := Button.new()
			b.text = OS.get_keycode_string(int(main.call("key_of", action)))
			b.set_meta("no_tr", true)
			b.set_meta("action", action)
			b.custom_minimum_size = Vector2(150, 30)
			b.focus_mode = Control.FOCUS_NONE
			b.add_theme_color_override("font_color", GOLD)
			b.pressed.connect(func() -> void:
				binding = [action, b]
				b.text = "..."
			)
			grid.add_child(b)
			grid.add_child(Control.new())
			continue
		for k in [spec[1], spec[2]]:
			var cell := Label.new()
			cell.text = String(k)
			if not String(k) in ["LMB", "RMB"]:  # the mouse buttons in the game's words, the keys as they are
				cell.set_meta("no_tr", true)
			cell.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			cell.custom_minimum_size = Vector2(150, 30)
			cell.add_theme_color_override("font_color", GOLD)
			var frame := StyleBoxFlat.new()
			frame.bg_color = Color(0.12, 0.03, 0.02, 0.9)
			frame.border_color = Color(0.4, 0.12, 0.06)
			frame.set_border_width_all(1)
			cell.add_theme_stylebox_override("normal", frame)
			grid.add_child(cell)


## The difficulties main.gd read ([name, life, damage] each) and the current one.
func set_difficulties(levels: Array, current: int, pick: Callable) -> void:
	difficulty_pick = pick
	set_meta("levels", levels)
	set_meta("level", current)
	chosen_level = current
	level_label.text = _level_name(levels, current)
	emblem.texture = _emblem(current, true)
	(game_menu.find_child("LowerDifficulty", true, false) as Button).disabled = current <= 0 or not _level_open(current - 1)
	(game_menu.find_child("RaiseDifficulty", true, false) as Button).disabled = current >= levels.size() - 1 \
			or not _level_open(current + 1)
	if difficulty_menu.visible:  # (else open_difficulty builds them: a quarter of a second of each loading)
		_build_cards()
	_game_menu_settings()


## Whether difficulty `i` may be chosen (main.gd's rules: difficulty_open); the one played now always.
func _level_open(i: int) -> bool:
	if before_game.is_valid():
		return bool(before_game_open.call(i))
	return not difficulty_open.is_valid() or i == int(get_meta("level", -1)) or bool(difficulty_open.call(i))


func _level_name(levels: Array, i: int) -> String:
	var name := String(levels[i][0])
	var parts := name.split(" ", false, 1)  # Torment IV: the game's word and the number
	return tr_word(parts[0]) + (" " + parts[1] if parts.size() > 1 else "")


func _emblem(i: int, lit: bool) -> Texture2D:
	if main_game == null:
		return null
	var art := difficulty_art(i)
	return game_frame(main_game, art[0], int(art[2]) + (1 if lit else 0))


## The difficulty window's row of stained glass windows, one per difficulty.
func _build_cards() -> void:
	if not has_meta("levels"):
		return
	var levels: Array = get_meta("levels")
	for c in cards_box.get_children():
		c.queue_free()
	for i in levels.size():
		var column := VBoxContainer.new()
		column.add_theme_constant_override("separation", 2)
		cards_box.add_child(column)
		var name := _caption(_level_name(levels, i), 14, GOLD if i == chosen_level else DIM)
		name.set_meta("no_tr", true)
		column.add_child(name)
		var art := difficulty_art(i)
		var card := TextureButton.new()
		card.focus_mode = Control.FOCUS_NONE
		card.custom_minimum_size = Vector2(116, 400)
		card.ignore_texture_size = true
		card.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
		if main_game != null:
			var first := int(art[1])
			card.texture_normal = game_frame(main_game, art[0], first + (2 if i == chosen_level else 0))
			card.texture_hover = game_frame(main_game, art[0], first + (2 if i == chosen_level else 1))
		if card.texture_normal == null:  # no game folder: a plain button
			var plain := Button.new()
			plain.text = String(levels[i][0])
			plain.custom_minimum_size = Vector2(116, 400)
			plain.disabled = i == chosen_level or not _level_open(i)
			plain.pressed.connect(_choose_level.bind(i))
			column.add_child(plain)
			card.queue_free()
			continue
		card.pressed.connect(_choose_level.bind(i))
		if not _level_open(i):  # locked: greyed and not chosen (ours: the game's lock art is not used)
			card.disabled = true
			card.modulate = Color(0.4, 0.4, 0.4)
		column.add_child(card)
	_show_level_info()


func _choose_level(i: int) -> void:
	chosen_level = i
	_build_cards()


func _show_level_info() -> void:
	for c in difficulty_info.get_children():
		c.queue_free()
	var levels: Array = get_meta("levels")
	var i := clampi(chosen_level, 0, levels.size() - 1)
	var big := TextureRect.new()
	big.custom_minimum_size = Vector2(160, 160)
	big.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	big.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	big.texture = _emblem(i, true)
	difficulty_info.add_child(big)
	var name := _caption(_level_name(levels, i), 22, GOLD)
	name.set_meta("no_tr", true)
	difficulty_info.add_child(name)
	for pair: Array in [["Life", levels[i][1]], ["Damage", levels[i][2]]]:
		var l := _caption("%s x%s" % [tr_word(pair[0]), pair[1]], 17, TEXT)
		l.set_meta("no_tr", true)
		difficulty_info.add_child(l)


func _step_difficulty(by: int) -> void:
	if not difficulty_pick.is_valid() or not has_meta("levels"):
		return
	var levels: Array = get_meta("levels")
	var i := clampi(int(get_meta("level")) + by, 0, levels.size() - 1)
	if not _level_open(i):
		return
	difficulty_pick.call(i)
	set_difficulties(levels, i, difficulty_pick)


## The difficulty of a game not begun yet (game_settings.gd): the same window, `open_to` telling which
## levels may be chosen, `picked` given the one accepted.
var before_game := Callable()
var before_game_open := Callable()


func pick_difficulty(level: int, open_to: Callable, picked: Callable) -> void:
	if not has_meta("levels"):
		return
	before_game = picked
	before_game_open = open_to
	chosen_level = level
	_build_cards()
	difficulty_menu.visible = true


func close_pick_difficulty() -> void:
	difficulty_menu.visible = false
	before_game = Callable()
	before_game_open = Callable()


## The window over the hero screen: the difficulties for a game not begun yet, else Game Settings; null
## when neither is open.
func window_before_game() -> Control:
	if difficulty_menu.visible and before_game.is_valid():
		return difficulty_menu
	if game_settings != null and game_settings.window != null and game_settings.window.is_visible_in_tree():
		return game_settings.window
	return null


func difficulty_name(i: int) -> String:
	return _level_name(difficulty_names.map(func(n: String) -> Array: return [n]), i) \
			if i >= 0 and i < difficulty_names.size() else ""


## The difficulty a hero's next game starts with: the one set for it (next_difficulty), else its own.
var next_difficulty := {}  # {"hero": id, "level"}


func start_difficulty(hero: Dictionary) -> int:
	if String(next_difficulty.get("hero", "")) == String(hero.get("id", "")) and next_difficulty.has("level"):
		return int(next_difficulty["level"])
	return int(hero.get("difficulty", 0))


func open_difficulty() -> void:
	if not has_meta("levels"):
		return
	close_pick_difficulty()
	chosen_level = int(get_meta("level"))
	_build_cards()
	game_menu.visible = false
	difficulty_menu.visible = true


## The place the game menu's current settings name.
func set_place(text: String) -> void:
	place_label.text = text
	_game_menu_settings()


func _video_tab(box: VBoxContainer) -> void:
	box.add_child(_heading("Display"))
	box.add_child(_row("Window Mode", _pick(["Windowed", "Windowed (Fullscreen)", "Fullscreen"], "display_mode", 0,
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
	_register("gamma", gamma, 100)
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
	box.add_child(_check("Separate Drawing Thread (experimental)", "render_thread", false,
			"Smoother on computers with many cores. Godot still has faults with it: a letter may be missing, a crash is possible. Takes effect at the next start.",
			func(_on: bool) -> void: apply_video()))


func _sound_tab(box: VBoxContainer) -> void:
	box.add_child(_heading("Volume"))  # sections and row heights as the video page's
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
		_register("volume_" + bus.to_lower(), s, 100)
		s.custom_minimum_size.y = 30
		var row := _row(pair[0], s)
		var share := Label.new()  # what the slider stands at
		share.custom_minimum_size.x = 56
		share.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		share.set_meta("no_tr", true)
		share.text = "%d%%" % int(s.value)
		s.value_changed.connect(func(v: float) -> void: share.text = "%d%%" % int(v))
		row.add_child(share)
		var on := _check("", SOUND_SWITCHES[bus][0], true, SOUND_SWITCHES[bus][1], func(_on: bool) -> void: apply_sound())
		row.add_child(on)
		box.add_child(row)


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
		else:
			AudioServer.set_bus_mute(at, not bool(_load_setting(bus.to_lower() + "_on", true)))
		# the bus's own level (audio.gd BUS_VOLUME) stays; the slider scales it
		AudioServer.set_bus_volume_db(at, linear_to_db(maxf(v, 0.0001)) + float(get_meta("base_" + bus, 0.0)))


## Remembers each bus's level as audio.gd set it, before the sliders scale it.
func remember_bus_levels() -> void:
	for pair: Array in VOLUMES:
		var at := AudioServer.get_bus_index(pair[1])
		if at != -1 and not has_meta("base_" + pair[1]):
			set_meta("base_" + pair[1], AudioServer.get_bus_volume_db(at))


## Whether the engine draws on a thread of its own is settled before any script runs: it is kept in override.cfg
## beside the project (read by Godot over project.godot at its start; the file's other lines stay, one left empty goes).
const OVERRIDE := "res://override.cfg"
const THREAD_KEY := "driver/threads/thread_model"
const THREAD_OWN := 2  # RenderingServer's own thread ("Separate")


## At the start, before the options are applied: an override.cfg the player deleted (the game did not start with
## the thread of its own) turns the option off too.
func heed_override(path := OVERRIDE) -> void:
	if bool(_load_setting("render_thread", false)) and not FileAccess.file_exists(path):
		_save_setting("render_thread", false)
		if setting_controls.has("render_thread"):
			(setting_controls["render_thread"][0] as CheckBox).set_pressed_no_signal(false)


static func keep_render_thread(own: bool, path := OVERRIDE) -> void:
	var file := ConfigFile.new()
	var there := FileAccess.file_exists(path)
	if there and file.load(path) != OK or own == (int(file.get_value("rendering", THREAD_KEY, 0)) == THREAD_OWN):
		return
	file.set_value("rendering", THREAD_KEY, THREAD_OWN if own else null)  # (null: the line goes)
	if file.get_sections().is_empty():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	else:
		file.save(path)


## The saved video settings on the window, viewport, environment and sun.
func apply_video() -> void:
	var mode := int(_load_setting("display_mode", 0))
	var want: int = [DisplayServer.WINDOW_MODE_WINDOWED, DisplayServer.WINDOW_MODE_FULLSCREEN,
			DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN][clampi(mode, 0, 2)]
	if DisplayServer.window_get_mode() != want and DisplayServer.get_name() != "headless":
		DisplayServer.window_set_mode(want)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if bool(_load_setting("vsync", true))
			else DisplayServer.VSYNC_DISABLED)
	keep_render_thread(bool(_load_setting("render_thread", false)))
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


## --- The hero screens: Select Hero and Create New Hero (heroes.gd keeps the heroes) ---

func _build_heroes() -> void:
	heroes_screen = Control.new()
	heroes_screen.visible = false
	heroes_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	start.add_child(heroes_screen)
	var left := VBoxContainer.new()
	left.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	left.offset_left = 40
	left.offset_right = 460
	left.offset_top = 20
	left.offset_bottom = -40
	left.add_theme_constant_override("separation", 10)
	heroes_screen.add_child(left)
	var logo := TextureRect.new()
	logo.name = "Logo"
	logo.custom_minimum_size = Vector2(0, 220)
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	left.add_child(logo)
	hero_title = _caption("", 26, GOLD)
	hero_title.set_meta("no_tr", true)
	left.add_child(hero_title)
	hero_subtitle = _caption("", 17, TEXT)
	hero_subtitle.set_meta("no_tr", true)
	left.add_child(hero_subtitle)
	var gap := Control.new()
	gap.custom_minimum_size.y = 30
	left.add_child(gap)
	var play := _menu_button("Start Game", play_chosen)
	play.name = "Play"
	play.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	left.add_child(play)
	var settings := _small_button("Game Settings", open_game_settings)
	settings.custom_minimum_size = Vector2(260, 44)
	settings.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	left.add_child(settings)
	var back := _small_button("Back", func() -> void:
		heroes_screen.visible = false
		start.get_node("Column").visible = true)
	back.custom_minimum_size = Vector2(260, 44)
	back.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	left.add_child(back)
	loading = _caption("Loading...", 20, GOLD)
	loading.visible = false
	left.add_child(loading)

	var right := PanelContainer.new()  # the heroes, as the game's list at the right
	right.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	right.offset_left = -440
	right.offset_right = -40
	right.offset_top = 60
	right.offset_bottom = -60
	heroes_screen.add_child(right)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	right.add_child(box)
	box.add_child(_title("Select Hero"))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	hero_list = VBoxContainer.new()
	hero_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hero_list.add_theme_constant_override("separation", 4)
	scroll.add_child(hero_list)
	var create := _small_button("Create New Hero", func() -> void: open_create())
	create.custom_minimum_size = Vector2(300, 44)
	create.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	box.add_child(create)
	var delete := _small_button("Delete Hero", func() -> void:
		if chosen_hero.is_empty():
			return
		confirm("%s: %s?" % [tr_word("Delete Hero"), String(chosen_hero.get("name", ""))], func() -> void:
			HeroesLib.remove(String(chosen_hero.get("id", "")))
			hero_removed.emit(String(chosen_hero.get("id", "")))
			chosen_hero = {}
			open_heroes()))
	delete.custom_minimum_size = Vector2(300, 44)
	delete.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	box.add_child(delete)
	delete_dialog = ConfirmationDialog.new()
	delete_dialog.title = "Delete Hero"
	add_child(delete_dialog)

	create_screen = PanelContainer.new()  # at the left, the hero on the stage beside it
	create_screen.visible = false
	create_screen.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	create_screen.offset_left = 40
	create_screen.offset_right = 480
	create_screen.offset_top = 40
	create_screen.offset_bottom = -40
	add_child(create_screen)
	var cbox := VBoxContainer.new()
	cbox.add_theme_constant_override("separation", 10)
	create_screen.add_child(cbox)
	cbox.add_child(_title("Create New Hero"))
	class_grid = GridContainer.new()
	class_grid.columns = 1
	class_grid.add_theme_constant_override("h_separation", 6)
	class_grid.add_theme_constant_override("v_separation", 6)
	class_grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	cbox.add_child(class_grid)
	var genders := HBoxContainer.new()
	genders.alignment = BoxContainer.ALIGNMENT_CENTER
	genders.add_theme_constant_override("separation", 10)
	cbox.add_child(genders)
	for g: Array in [["Male", false], ["Female", true]]:
		var b := _small_button(g[0], func() -> void:
			pick_female = g[1]
			_show_create())
		b.name = g[0]
		b.toggle_mode = true
		genders.add_child(b)
	var name_row := HBoxContainer.new()
	name_row.alignment = BoxContainer.ALIGNMENT_CENTER
	cbox.add_child(name_row)
	var name_label := Label.new()
	name_label.text = "Hero Name"
	name_label.custom_minimum_size.x = 120
	name_row.add_child(name_label)
	name_edit = LineEdit.new()
	name_edit.max_length = HeroesLib.NAME_LENGTH
	name_edit.custom_minimum_size = Vector2(250, 40)
	name_row.add_child(name_edit)
	create_note = _caption("", 15, Color(1, 0.45, 0.35))
	create_note.set_meta("no_tr", true)
	cbox.add_child(create_note)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 30)
	cbox.add_child(row)
	row.add_child(_small_button("Create Hero", func() -> void: _create_hero()))
	row.add_child(_small_button("Back", func() -> void:
		create_screen.visible = false
		open_heroes()))


## The hero classes main.gd found: [[game word, male actor, female actor]].
func set_hero_classes(classes: Array) -> void:
	hero_classes = classes
	for c in class_grid.get_children():
		c.queue_free()
	for i in classes.size():
		var b := _small_button(String(classes[i][0]), func() -> void:
			pick_class = i
			_show_create())
		b.toggle_mode = true
		b.custom_minimum_size = Vector2(238, 36) if create_dialog != null else Vector2(320, 46)
		class_grid.add_child(b)
		b.set_meta("en", String(classes[i][0]))
		b.text = tr_word(String(classes[i][0]))
		if theme_art != null:
			b.theme = theme_art


func _show_create() -> void:
	for i in class_grid.get_child_count():
		(class_grid.get_child(i) as Button).set_pressed_no_signal(i == pick_class)
	for g: Array in [["Male", false], ["Female", true]]:  # ours; with the game's window, its own
		var b := create_screen.find_child(g[0], true, false) as Button
		if b != null:
			b.set_pressed_no_signal(pick_female == g[1])
	if not hero_classes.is_empty():
		var spec: Array = hero_classes[clampi(pick_class, 0, hero_classes.size() - 1)]
		_show_preview(String(spec[2] if pick_female and not String(spec[2]).is_empty() else spec[1]), {})
		_create_dialog_state(String(spec[1]))


func open_create() -> void:
	dress_now()
	start.visible = true
	heroes_screen.visible = false
	start.get_node("Column").visible = false
	name_edit.text = ""
	create_note.text = ""
	pick_hardcore = false
	_hardcore_box_state()
	_show_create()
	create_screen.visible = true


func _create_hero() -> void:
	var name := name_edit.text.strip_edges()
	if hero_classes.is_empty():
		create_note.text = "No hero classes in the game folder"
		return
	if not HeroesLib.valid_name(name):
		create_note.text = "%s: 2-%d" % [tr_word("Hero Name"), HeroesLib.NAME_LENGTH]
		return
	var spec: Array = hero_classes[clampi(pick_class, 0, hero_classes.size() - 1)]
	var actor := String(spec[2] if pick_female and not String(spec[2]).is_empty() else spec[1])
	chosen_hero = HeroesLib.create(name.capitalize(), actor, pick_hardcore)
	pick_hardcore = false
	create_screen.visible = false
	open_heroes()


## Select Hero: the saved heroes at the right, the chosen one's name at the left. No hero yet: the
## Create New Hero screen.
func open_heroes() -> void:
	dress_now()
	close_all()
	start.visible = true
	start.get_node("Column").visible = false
	loading.visible = false
	var heroes := HeroesLib.list()
	if heroes.is_empty():
		open_create()
		return
	heroes_screen.visible = true
	if chosen_hero.is_empty() or not heroes.any(func(h: Dictionary) -> bool: return h["id"] == chosen_hero.get("id")):
		chosen_hero = heroes[0]
	else:  # as saved: a game just left may have been Adventure Mode's
		chosen_hero = HeroesLib.read(String(chosen_hero["id"]))
	for c in hero_list.get_children():
		c.queue_free()
	for h: Dictionary in heroes:
		var b := Button.new()
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(0, 58)
		b.text = "%s\n%s %d  %s" % [h.get("name", ""), tr_word("Level"), int(h.get("level", 1)), _class_word(String(h.get("actor", "")))]
		if bool(h.get("hardcore", false)):  # the game's words: Hardcore, and Dead for a fallen one
			b.text += "  " + UiDialogLib.TextMarks.resolve(UiDialogLib.text_of_key("Bnet_HeroSelect:HardcoreDead"
					if bool(h.get("dead", false)) else "Bnet_HeroSelect:HardcoreHero", true), String(h.get("actor", "")).containsn("female"))
			b.add_theme_color_override("font_color", Color(0.85, 0.2, 0.15))
		b.set_meta("done", true)
		b.button_pressed = h["id"] == chosen_hero.get("id")
		b.pressed.connect(func() -> void:
			chosen_hero = HeroesLib.read(String(h["id"]))
			open_heroes())
		hero_list.add_child(b)
	_show_preview(String(chosen_hero.get("actor", "")), chosen_hero)
	if game_settings != null and game_settings.window != null:
		game_settings.window.visible = false
	hero_title.text = String(chosen_hero.get("name", ""))
	hero_subtitle.text = "%s %d  %s" % [tr_word("Level"), int(chosen_hero.get("level", 1)), _class_word(String(chosen_hero.get("actor", "")))]
	if select_dialog != null:
		select_dialog.set_text("statHeroNameValue", hero_title.text)
		var quest := _last_quest_title(chosen_hero)  # the dialog's big line is the quest's (its name)
		select_dialog.set_text("statQuestNameValue", quest if not quest.is_empty() else hero_subtitle.text)
		select_dialog.set_text("statDifficultyTextValue", difficulty_name(start_difficulty(chosen_hero)))
		select_dialog.set_text("statPlayTimeValue", "")
		select_dialog.set_text("statGameMode", UiDialogLib.text_of_key("Bnet_GameSettings:AdventureModeFull")
				if game_mode == "adventure" else UiDialogLib.text_of_key("Bnet_GameSettings:StoryMode"))


## The title of the story quest a hero is on (the last of its saved quests that is a story quest and not
## done, else the last done one; Quest_<name>.stl "Name" in the menus' language), "" when it has none.
func _last_quest_title(hero: Dictionary) -> String:
	var g: Object = UiDialogLib.game
	var best := ""
	for e: Variant in hero.get("quests", []):
		var quest := String((e as Dictionary).get("quest", "")) if e is Dictionary else ""
		if g == null or quest.is_empty() or int((g.call("quest_info", quest) as Dictionary).get("type", -1)) != 0:
			continue
		best = quest
		if int(e.get("step", -1)) != QUEST_DONE:
			break
	return _quest_title(best)


const QUEST_DONE := -3  # quests.gd DONE


## A quest's title (Quest\X.qst -> Quest_X.stl "Name" in the menus' language), "" when unknown.
func _quest_title(quest: String) -> String:
	var g: Object = UiDialogLib.game
	if g == null or not quest.contains(char(92)):
		return ""
	var list := "StringList" + char(92) + "Quest_" + quest.get_file().get_basename() + ".stl|"
	var locale := String(words.get("locale")) if words != null else "enUS"
	for loc: String in [locale, "enUS"]:
		if bool(g.call("has", list + loc)):
			var t := String((g.call("string_list", list + loc) as Dictionary).get(int(g.call("hash33", "Name")), ""))
			if not t.is_empty():
				return t
	return ""


func _class_word(actor: String) -> String:
	var base := actor.get_file().get_basename().to_lower()
	for spec: Array in hero_classes:
		if String(spec[1]).get_file().get_basename().to_lower() == base or String(spec[2]).get_file().get_basename().to_lower() == base:
			return tr_word(String(spec[0]))
	return actor.get_file().get_basename()


## main.gd's hero stage, placed in the middle of the hero screens.
func set_preview(box: Control) -> void:
	preview = box
	box.visible = false
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.anchor_left = 0.3
	box.anchor_right = 0.72
	box.offset_left = 0
	box.offset_right = 0
	start.add_child(box)
	start.move_child(box, 2)  # over the background art, under the columns


func _show_preview(actor: String, hero: Dictionary) -> void:
	if preview != null:
		preview.visible = true
	preview_wanted.emit(actor, hero)


func _build_loading() -> void:
	loading_screen = Control.new()
	loading_screen.visible = false
	loading_screen.mouse_filter = Control.MOUSE_FILTER_STOP
	loading_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(loading_screen)
	var black := ColorRect.new()  # the whole window, sized once and scaled (_place_loading)
	black.name = "Black"
	black.color = Color.BLACK
	black.size = Vector2(LOADING_BASE_H, LOADING_BASE_H)
	loading_screen.add_child(black)
	for side: String in ["Left", "Right"]:  # the art's sides, for a screen wider than 4:3
		var r := TextureRect.new()
		r.name = side
		r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		r.stretch_mode = TextureRect.STRETCH_SCALE
		r.flip_h = side == "Right"
		loading_screen.add_child(r)
	var art := TextureRect.new()
	art.name = "Art"
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_SCALE
	loading_screen.add_child(art)
	loading_place = _caption("", 24, GOLD)
	loading_place.set_meta("no_tr", true)
	loading_screen.add_child(loading_place)
	var word := _caption("Loading...", 18, TEXT)
	word.name = "Word"
	loading_screen.add_child(word)
	var glow := CanvasItemMaterial.new()  # the diamonds' light, added over the art
	glow.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	loading_tip = _caption("", 17, TEXT)
	loading_tip.name = "Tip"
	loading_tip.set_meta("no_tr", true)
	loading_tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	loading_tip.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	loading_screen.add_child(loading_tip)
	for i in LOADING_DIAMONDS:
		var d := ColorRect.new()
		d.name = "Diamond%d" % i
		d.material = glow
		d.mouse_filter = Control.MOUSE_FILTER_IGNORE
		d.rotation = PI / 4.0
		loading_screen.add_child(d)
	loading_screen.resized.connect(_place_loading)


## The 4:3 art as tall as the screen in the middle, its sides beside it, the place's name on the
## art's plate (four fifths down) and the word under its diamonds.
func _place_loading() -> void:
	var h := maxf(loading_screen.size.y, 1.0)
	var w := h * 4.0 / 3.0
	var x0 := (loading_screen.size.x - w) / 2.0
	# sized for LOADING_BASE_H and scaled: a new size waits for the main loop to redraw the control, a
	# new scale reaches the renderer at once, so a window maximized while a world is built (the main
	# loop standing, main.gd _loading_tick) stretches the art and keeps the diamonds on it
	var k := h / LOADING_BASE_H
	var black := loading_screen.get_node("Black") as Control
	black.position = Vector2.ZERO
	black.scale = loading_screen.size / LOADING_BASE_H
	RenderingServer.canvas_item_set_transform(black.get_canvas_item(), black.get_transform())
	_put(loading_screen.get_node("Art"), Vector2(x0, 0), Vector2(w, h), k)
	var side_w := h * 268.0 / 1200.0
	_put(loading_screen.get_node("Left"), Vector2(x0 - side_w, 0), Vector2(side_w, h), k)
	_put(loading_screen.get_node("Right"), Vector2(x0 + w, 0), Vector2(side_w, h), k)
	_put(loading_place, Vector2(x0, h * 0.785), Vector2(w, h * 0.04), k)
	_put(loading_tip, Vector2(x0 + w * 0.2, h * 0.852), Vector2(w * 0.6, h * 0.065), k)
	_put(loading_screen.get_node("Word"), Vector2(x0, h * 0.95), Vector2(w, h * 0.03), k)
	var side := h * DIAMOND_SIZE
	for i in LOADING_DIAMONDS:  # centred on the art's five diamonds (our measure of the art)
		var d := loading_screen.get_node("Diamond%d" % i) as ColorRect
		var c := Vector2(x0 + w * (DIAMOND_FIRST_X + DIAMOND_STEP_X * i), h * DIAMOND_Y)
		_put(d, Vector2.ZERO, Vector2(side, side), k)
		d.pivot_offset = d.size / 2.0  # turned and scaled about its centre, which sits on the art's
		d.position = c - d.pivot_offset
		RenderingServer.canvas_item_set_transform(d.get_canvas_item(), d.get_transform())


const LOADING_BASE_H := 900.0


## A control at `at`, drawn `size` large: laid out for LOADING_BASE_H and scaled by `k`.
static func _put(c: Control, at: Vector2, size: Vector2, k: float) -> void:
	c.size = size / k
	c.scale = Vector2(k, k)
	c.position = at
	# a new scale alone would wait for the control's next drawing: the transform goes now
	RenderingServer.canvas_item_set_transform(c.get_canvas_item(), c.get_transform())


const LOADING_DIAMONDS := 5
const DIAMOND_FIRST_X := 0.4333    # the art's diamonds: the first one's centre, their spacing and
const DIAMOND_STEP_X := 0.0325     # height, as fractions of the 4:3 art
const DIAMOND_Y := 0.931
const DIAMOND_SIZE := 0.019
const DIAMOND_LIT := Color(1.0, 0.5, 0.12, 1.0)
const DIAMOND_DIM := Color(0.25, 0.08, 0.02, 0.0)
var loading_done := 0.0


func is_loading() -> bool:
	return loading_screen.visible



## How far the build got (0 to 1): the diamonds light one by one, the next one pulsing.
func set_loading_progress(done: float) -> void:
	loading_done = clampf(done, 0.0, 1.0)
	_light_diamonds()


func _light_diamonds() -> void:
	var lit := loading_done * LOADING_DIAMONDS
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 160.0)
	for i in LOADING_DIAMONDS:
		var d := loading_screen.get_node("Diamond%d" % i) as ColorRect
		var share := clampf(lit - i, 0.0, 1.0)
		var c := DIAMOND_DIM.lerp(DIAMOND_LIT, share)
		if share < 1.0 and lit >= i:  # the one being filled breathes
			c = c.lerp(DIAMOND_LIT, 0.35 * pulse)
		# as the modulate, which reaches the renderer at once: a new colour would wait for a frame of
		# the main loop, and the frames drawn while a world is built (main.gd _loading_tick) are not that
		d.color = Color.WHITE
		d.self_modulate = c



## The loading screen of an act (0 Act I .. 4 Act V): the game's art for that act
## (2DUI_Bnet_LoadingScreen_Act<I..V>, frame 0; Act I's when an act's is missing) and its name.
const ACT_NUMERALS := ["I", "II", "III", "IV", "V"]
var skin_game: Object = null  # the game the screens were skinned from (skin)


var loading_tip: Label
var tip_of := Callable()  # a tip for the loading screen (main.gd _loading_tip)


func show_loading(place := "", act := 0, level := -1) -> void:
	dress_now()
	loading_tip.text = String(tip_of.call(level)) if tip_of.is_valid() else ""
	loading_done = 0.0
	act = clampi(act, 0, ACT_NUMERALS.size() - 1)
	loading_place.text = place if not place.is_empty() else tr_word("Act " + ACT_NUMERALS[act])
	if skin_game != null:
		var art: AtlasTexture = game_frame(skin_game, "2DUI_Bnet_LoadingScreen_Act" + ACT_NUMERALS[act], 0)
		if art == null:
			art = game_frame(skin_game, "2DUI_Bnet_LoadingScreen_ActI", 0)
		(loading_screen.get_node("Art") as TextureRect).texture = art
	loading_screen.visible = true
	_place_loading()


## Esc: a window goes back to the menu it came from (Options as Cancel), the game menu closes, the
## world opens the game menu. The start screen leaves only by its buttons.
func toggle_game_menu() -> void:
	if confirm_dialog != null and confirm_dialog.visible:
		confirm_dialog.visible = false
		return
	if start.visible and not options.visible:
		var over := window_before_game()
		if over == difficulty_menu:
			close_pick_difficulty()
		elif over != null:
			over.visible = false
		return
	dress_now()
	if options.visible:
		_cancel_options()
	elif difficulty_menu.visible:
		difficulty_menu.visible = false
		game_menu.visible = true
	elif game_menu.visible:
		close_all()
	else:
		_game_menu_settings()  # the quest the hero is on now
		game_menu.visible = true


func open_options(from: Control = null) -> void:
	dress_now()
	options_from = from if from != null else game_menu
	if options_from == start:  # its background and the menu scene stay behind the options: only its buttons go
		start.get_node("Column").visible = false
	else:
		options_from.visible = false
	kept = _current_settings()
	mode_before = game_mode
	mode_applied = false
	(setting_controls["game_mode"][0] as OptionButton).select(1 if game_mode == "adventure" else 0)  # the one in force
	show_page(PAGES[0])
	options.visible = true


## The options' page before or after the shown one (the pad's L1 / R1, braki2 194).
func step_page(by: int) -> void:
	if options == null or not options.visible:
		return
	show_page(PAGES[posmod(PAGES.find(shown_page) + by, PAGES.size())])


func start_screen() -> void:
	close_all()
	start.visible = true


func close_all() -> void:
	loading_screen.visible = false
	if preview != null:
		preview.visible = false
	heroes_screen.visible = false
	create_screen.visible = false
	start.get_node("Column").visible = true
	game_menu.visible = false
	close_pick_difficulty()
	options.visible = false
	start.visible = false


func is_open() -> bool:
	return game_menu.visible or difficulty_menu.visible or options.visible or start.visible or create_screen.visible


## One frame of a game texture atlas, or null when the game folder does not have it.
## The start screen's background: the game's menu scene (main.gd _menu_backdrop) over its picture.
func set_backdrop(scene: Control) -> void:
	var back_art := start.get_node("Background") as Control
	start.add_child(scene)
	start.move_child(scene, back_art.get_index() + 1)
	back_art.visible = false


static func game_frame(g: Object, texture: String, frame: int) -> AtlasTexture:
	var name := "Textures" + char(92) + texture + ".tex"
	if not _atlases.has(name):  # each atlas read and uploaded once
		var read: Dictionary = g.call("texture_ready", name, false)
		if read.is_empty():
			_atlases[name] = []
		else:
			_atlases[name] = [ImageTexture.create_from_image(read["image"]),
					(g.call("texture_info", name) as Dictionary).get("frames", [])]
	var entry: Array = _atlases[name]
	if entry.is_empty() or frame >= (entry[1] as Array).size():
		return null
	var tex: ImageTexture = entry[0]
	var r: Rect2 = entry[1][frame]
	var size := Vector2(tex.get_width(), tex.get_height())
	var atlas := AtlasTexture.new()
	atlas.atlas = tex
	atlas.region = Rect2((r.position * size).round(), (r.size * size).round())
	return atlas


static var _atlases := {}  # texture name -> [ImageTexture, frames] or [] when missing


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
	var box := Image.create(16, 16, false, Image.FORMAT_RGBA8)  # an empty box one sees on the dark ground (Godot's is black)
	box.fill_rect(Rect2i(1, 1, 14, 14), GOLD.darkened(0.25))
	box.fill_rect(Rect2i(2, 2, 12, 12), Color(0.08, 0.06, 0.05))
	t.set_icon("unchecked", "CheckBox", ImageTexture.create_from_image(box))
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
	skin_game = g
	if g == null:
		return 0
	main_game = g
	var found := 0
	theme_art = make_theme(g)
	if theme_art != null:
		found += 1
		theme = theme_art
	_dress_buttons(self)
	for pair: Array in [[difficulty_menu, "options"], [options, "options"], [create_screen, "options"]]:
		var style := _style(g, pair[1])
		if (pair[0] == options and options_dialog != null) or (pair[0] == create_screen and create_dialog != null):
			continue  # in the game's window: no frame of ours (skin runs again on a language change)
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
	(game_menu.find_child("Logo", true, false) as TextureRect).texture = logo.texture
	(heroes_screen.find_child("Logo", true, false) as TextureRect).texture = logo.texture
	_use_game_options()
	_use_game_start()
	# the windows not on the start screen: dressed in the next frames (dress_rest), or at once when
	# one is opened first
	var later_logo := logo.texture
	dress_later = [
		func() -> void:
			(loading_screen.get_node("Left") as TextureRect).texture = game_frame(g, "2DUI_Bnet_LoadingScreen_Sides1", 1)
			(loading_screen.get_node("Right") as TextureRect).texture = \
					(loading_screen.get_node("Left") as TextureRect).texture,
		func() -> void:
			(game_menu.find_child("Backdrop", true, false) as TextureRect).texture = \
					game_frame(g, SKIN["emblem_back"][0], SKIN["emblem_back"][1])
			_use_game_menu(later_logo),
		func() -> void:
			_use_game_heroes()
			if not hero_classes.is_empty():
				set_hero_classes(hero_classes),  # its buttons sized for the game's window
	]
	_dress_rest.call_deferred()
	if difficulty_pick.is_valid() and has_meta("levels"):
		set_difficulties(get_meta("levels"), int(get_meta("level")), difficulty_pick)
	return found


## The menus' dressing left for later (skin): one piece a frame while the start screen shows.
var dress_later: Array[Callable] = []


func _dress_rest() -> void:
	while not dress_later.is_empty():
		await get_tree().process_frame
		if not dress_later.is_empty():
			(dress_later.pop_front() as Callable).call()


## What skin left for later, done now (a window not on the start screen is opened).
func dress_now() -> void:
	while not dress_later.is_empty():
		(dress_later.pop_front() as Callable).call()


## The game menu as the game lays it out (GameMenu.ui) in place of ours: its buttons do what ours
## did; Customer Service, which the engine has none of, opens the developer tools instead (ours).
func _use_game_menu(logo: Texture2D) -> void:
	if game_menu_dialog != null or UiDialogLib.game == null:
		return
	var d: Control = UiDialogLib.build("GameMenu", "", GAME_MENU_SKIP)
	if d == null:
		return
	d.set_meta("no_tr", true)
	for child in game_menu.get_children():  # ours hidden but the shade: the world stays darkened
		(child as CanvasItem).visible = child is ColorRect
	game_menu.add_child(d)
	game_menu_dialog = d
	d.on("button_resumeGame", close_all)
	d.on("CloseButton", close_all)
	d.on("button_options", func() -> void: open_options(game_menu))
	d.on("CinematicsButton", func() -> void:
		close_all()
		films_requested.emit())
	d.on("button_achievements", func() -> void:
		close_all()
		achievements_requested.emit())
	d.on("button_customerService", func() -> void:
		close_all()
		dev_tools_requested.emit())
	d.set_text("button_customerService", tr_word("Developer Tools"))
	d.show_node("button_leaveGame", true)  # off in the file: the game turns it on in a game
	d.on("button_leaveGame", func() -> void:
		leaving.emit()
		open_heroes())
	d.on("button_exitGame", func() -> void:
		leaving.emit()
		quit_requested.emit())
	d.on("button_lowerDifficulty", func() -> void: _step_difficulty(-1))
	d.on("button_raiseDifficulty", func() -> void: _step_difficulty(1))
	var icon: Control = d.node("Difficulty.Icon")
	if icon == null:
		icon = d.node("Icon")
	if icon != null:  # the emblem opens the difficulty window (ours: the game uses a button)
		icon.mouse_filter = Control.MOUSE_FILTER_STOP
		icon.gui_input.connect(func(e: InputEvent) -> void:
			if e is InputEventMouseButton and (e as InputEventMouseButton).pressed:
				open_difficulty())
	var logo_box: Control = d.node("Logo")
	if logo_box != null and logo != null:
		var art := TextureRect.new()
		art.texture = logo
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		art.set_anchors_preset(Control.PRESET_FULL_RECT)
		art.offset_top = 40  # ours: the logo above the title, not over it
		art.offset_bottom = -150
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		logo_box.add_child(art)
	_game_menu_settings()


## Select Hero and Create New Hero as the game lays them out (BattleNetHeroSelect.ui,
## BattleNetHeroCreate.ui): our hero list, class list and name box on their places, their buttons
## doing what ours did. The hero stage (main.gd) stays between the art and the windows.
var select_dialog: Control = null
var create_dialog: Control = null
const SETTINGS_AT := Rect2(380, 560, 200, 34)  # the Game Settings button (ours: the game opens it from its lobby)
const SELECT_SKIP := ["blizzconwindow", "acticons", "hardcoresummary", "hardcorehero", "seasonhero", "hardcoreseasonhero",
		"animationlightbox", "newpurchasedslot", "buyheroslot_button", "rebirthherobutton", "undeleteherobutton",
		"heroselect_listframe_f2p", "regionvalue", "heroslotsavailable"]
const CREATE_SKIP := ["createseasonherocheckbox", "upgradecontainer", "animationlightbox",
		"hardcorehero", "seasonhero", "hardcoreseasonhero", "battletag", "heronamehotspot",
		"heronameerrorcontainer", "skillradiobuttons", "classradiobuttons", "genderradiobuttons"]
const CLASS_KEYS := ["barbarian", "crusader", "demonhunter", "monk", "necromancer", "witchdoctor", "wizard"]
const CLASS_TEXT := ["Barbarian", "Crusader", "DemonHunter", "Monk", "Necromancer", "WitchDoctor", "Wizard"]


## `c` inside the game's node `name` of `d`, filling it (the game lays its nodes out to the screen's
## sides: a node of ours follows its place); its own children hidden.
func _inside(d: Control, name: String, c: Control) -> bool:
	var n: Control = d.node(name)
	if n == null:
		return false
	for k in n.get_children():
		(k as CanvasItem).visible = false
	if c.get_parent() != null:
		c.get_parent().remove_child(c)
	c.custom_minimum_size = Vector2.ZERO
	n.add_child(c)
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	n.mouse_filter = Control.MOUSE_FILTER_PASS
	return true


func _into(d: Control, c: Control, rect: Rect2) -> void:
	if c.get_parent() != null:
		c.get_parent().remove_child(c)
	c.set_anchors_preset(Control.PRESET_TOP_LEFT)
	c.custom_minimum_size = Vector2.ZERO
	d.place(c, rect)


func _use_game_heroes() -> void:
	if select_dialog != null or UiDialogLib.game == null:
		return
	var d: Control = UiDialogLib.build("BattleNetHeroSelect", "", SELECT_SKIP)
	var c: Control = UiDialogLib.build("BattleNetHeroCreate", "", CREATE_SKIP)
	if d == null or c == null:
		return
	d.set_meta("no_tr", true)
	c.set_meta("no_tr", true)
	select_dialog = d
	create_dialog = c
	for dialog: Control in [d, c]:  # the hero stage under them: its turning buttons and dragging
		_let_through(dialog)
	heroes_screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	create_screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Select Hero
	for child in heroes_screen.get_children():
		(child as CanvasItem).visible = false
	heroes_screen.add_child(d)
	var scroll := hero_list.get_parent() as Control
	if _inside(d, "heroselectlist", scroll):
		scroll.offset_left = 26  # inside the list's frame (heroselect_listframe)
		scroll.offset_top = 6
		scroll.offset_bottom = -6
	var create_button: Control = d.node("createherobutton")
	var list_box: Control = d.node("heroselectlist")
	if create_button != null and list_box != null:  # under the list (the game stacks it there)
		create_button.reparent(list_box, false)
		create_button.anchor_left = 0.0
		create_button.anchor_right = 1.0
		create_button.anchor_top = 1.0
		create_button.anchor_bottom = 1.0
		create_button.offset_left = 30
		create_button.offset_right = -8
		create_button.offset_top = 8
		create_button.offset_bottom = 48
		create_button.visible = true
	var select_button: Control = d.node("selectherobutton")
	if select_button != null:
		loading.reparent(select_button, false)
		loading.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
		loading.offset_top = 4
		loading.offset_bottom = 34
	var play := heroes_screen.find_child("Play", true, false) as Button
	d.on("selectherobutton", func() -> void: play.pressed.emit())
	d.on("createherobutton", open_create)
	var settings := _small_button("Game Settings", open_game_settings)
	settings.set_meta("en", settings.text)
	settings.text = tr_word(settings.text)
	start_words.append(settings)
	d.place(settings, SETTINGS_AT)
	d.on("cancelbutton", func() -> void:
		heroes_screen.visible = false
		start.get_node("Column").visible = true)
	d.on("deleteherobutton", func() -> void:
		if chosen_hero.is_empty():
			return
		confirm("%s: %s?" % [tr_word("Delete Hero"), String(chosen_hero.get("name", ""))], func() -> void:
			HeroesLib.remove(String(chosen_hero.get("id", "")))
			hero_removed.emit(String(chosen_hero.get("id", "")))
			chosen_hero = {}
			open_heroes()))
	# Create New Hero
	var cbox := create_screen.get_child(0) as Control
	cbox.visible = false  # (kept in the tree: a control left outside it is never freed)
	create_screen.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	create_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	create_screen.add_child(c)
	create_screen.move_child(cbox, -1)
	class_grid.add_theme_constant_override("v_separation", 2)
	_inside(c, "classoptions", class_grid)
	_inside(c, "heronameinput", name_edit)
	name_edit.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	name_edit.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	create_note.autowrap_mode = TextServer.AUTOWRAP_WORD
	var name_box: Control = c.node("heronameinput")
	if name_box != null:  # left of the name box, where the game shows its error
		create_note.reparent(name_box, false)
		create_note.set_anchors_preset(Control.PRESET_TOP_LEFT)
		create_note.custom_minimum_size = Vector2.ZERO
		create_note.position = Vector2(-215, -6)
		create_note.size = Vector2(205, 34)
	for g: Array in [["malebutton", false], ["femalebutton", true]]:
		c.on(g[0], func() -> void:
			pick_female = g[1]
			_show_create())
	c.show_node("classskillvideo", true)  # main.gd plays the class's film in it
	c.on("createherobutton", _create_hero)
	var hc := c.node("createhardcoreherocheckbox") as BaseButton
	if hc != null:  # Hardcore Hero: ticking it shows the game's warning (Permanent Death), Accept or Decline
		hc.visible = true
		hc.toggle_mode = true
		hc.toggled.connect(func(on: bool) -> void:
			if not on:
				pick_hardcore = false
				return
			hc.set_pressed_no_signal(false)
			_hardcore_warning(func() -> void:
				pick_hardcore = true
				_hardcore_box_state()))
	c.on("backbutton", func() -> void:
		create_screen.visible = false
		open_heroes())
	for b in class_grid.get_children():
		(b as Control).custom_minimum_size = Vector2(238, 36)


## The mode of the next game: "" the campaign, "adventure" Adventure Mode. Remembered in the setting
## "game_mode" (0, 1), which the options' Gameplay page and the Game Settings window (game_settings.gd)
## change; the start screen's Adventure Mode button chooses it for that visit alone.
var game_mode := ""
const GameSettingsLib := preload("res://viewer/game_settings.gd")
var game_settings: RefCounted = null
var mode_applied := false  # changed and applied in the options open now
var mode_before := ""  # game_mode when the options opened, put back on Cancel


func open_game_settings() -> void:
	if not has_meta("levels") and main != null:
		main.call("show_difficulties")
	if game_settings == null:
		game_settings = GameSettingsLib.new()
		game_settings.menus = self
	game_settings.open()


func kept_mode() -> String:
	return "adventure" if int(_load_setting("game_mode", 0)) == 1 else ""


func set_game_mode(mode: String) -> void:
	game_mode = mode
	_save_setting("game_mode", 1 if mode == "adventure" else 0)
	if setting_controls.has("game_mode"):
		(setting_controls["game_mode"][0] as OptionButton).select(1 if mode == "adventure" else 0)


## The options accepted during a game with the other mode chosen: asks, then the same hero goes on in it.
func _offer_mode() -> void:
	if main == null or options_from != game_menu or (game_mode == mode_before and not mode_applied) or not bool(main.call("mode_can_change", game_mode)):
		return
	var word := UiDialogLib.text_of_key("Bnet_GameSettings:" + ("AdventureModeFull" if game_mode == "adventure" else "StoryMode"))
	confirm("%s: %s?" % [tr_word("Mode"), word if not word.is_empty() else "Adventure Mode" if game_mode == "adventure" else "Campaign"],
			func() -> void:
		leaving.emit()
		chosen_hero = {"id": String((main.get("current_hero") as Dictionary).get("id", ""))}
		play_chosen())


## The chosen hero's game, in the mode and at the difficulty set.
func play_chosen() -> void:
	if bool(chosen_hero.get("dead", false)):  # a fallen Hardcore hero plays no more
		notice("%s: %s" % [String(chosen_hero.get("name", "")), UiDialogLib.TextMarks.resolve(
				UiDialogLib.text_of_key("Bnet_HeroSelect:HardcoreDead", true), String(chosen_hero.get("actor", "")).containsn("female"))])
		return
	if chosen_hero.is_empty():
		return
	var level := start_difficulty(chosen_hero)
	var level_set := next_difficulty.has("level") and String(next_difficulty["hero"]) == String(chosen_hero.get("id", ""))
	chosen_hero = HeroesLib.read(String(chosen_hero.get("id", "")))  # as saved, not as last played
	if chosen_hero.is_empty() or bool(chosen_hero.get("dead", false)):  # (fallen while it was asked)
		return
	if level_set:
		chosen_hero["difficulty"] = level
	next_difficulty = {}
	if game_mode == "adventure":
		chosen_hero["mode"] = "adventure"
	UiDialogLib.TextMarks.female = String(chosen_hero.get("actor", "")).containsn("female")  # (the tip's words)
	show_loading("", int(chosen_hero.get("act", 0)), int(chosen_hero.get("level", 1)))  # drawn before the world is built
	await get_tree().process_frame
	await get_tree().process_frame
	hero_chosen.emit(chosen_hero)


## Whether the hero being made is Hardcore (one life: a death ends it), ticked in Create New Hero.
var pick_hardcore := false
var hardcore_dialog: Control = null


func _hardcore_box_state() -> void:
	var hc := create_dialog.node("createhardcoreherocheckbox") as BaseButton if create_dialog != null else null
	if hc != null:
		hc.set_pressed_no_signal(pick_hardcore)


## The game's Hardcore warning (BattleNetHardCoreHeroWarning.ui: Permanent Death and its words): Accept
## calls `accepted`, Decline leaves the box unticked. Without the game's window, our confirmation.
func _hardcore_warning(accepted: Callable) -> void:
	if hardcore_dialog == null and UiDialogLib.game != null:
		hardcore_dialog = UiDialogLib.build("BattleNetHardCoreHeroWarning")
		if hardcore_dialog != null:
			hardcore_dialog.set_meta("no_tr", true)
			add_child(hardcore_dialog)
			hardcore_dialog.on("declinebutton", func() -> void: hardcore_dialog.visible = false)
	if hardcore_dialog == null:
		confirm(tr_word("Hardcore: one life. A hero that dies is dead for good."), accepted)
		return
	var b := hardcore_dialog.node("acceptbutton") as BaseButton
	if b != null:
		for k: Dictionary in b.pressed.get_connections():
			b.pressed.disconnect(k["callable"])
		b.pressed.connect(func() -> void:
			hardcore_dialog.visible = false
			accepted.call())
	move_child(hardcore_dialog, -1)
	hardcore_dialog.visible = true


## The game's text with its gendered parts ("|5his words:her words;") for the chosen gender.
func _gendered(text: String) -> String:
	return UiDialogLib.TextMarks.resolve(text, pick_female)


## The game window's art and frames let the mouse through to what is under it (the hero stage);
## its buttons, and ours put in it, still take it.
func _let_through(n: Node) -> void:
	if n is Control and not (n is BaseButton or n is LineEdit or n is ScrollContainer or n is Range):
		(n as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	for k in n.get_children():
		_let_through(k)


## The chosen class's title and words at the right, the chosen gender's button lit.
func _create_dialog_state(actor: String) -> void:
	if create_dialog == null:
		return
	var base := actor.get_file().get_basename().to_lower().replace("_", "")
	for i in CLASS_KEYS.size():
		var key: String = CLASS_KEYS[i]
		var this: bool = base.contains(key) or (key == "necromancer" and base.contains("necro"))
		create_dialog.show_node("classcontainer." + key, this)
		if this:  # the game's words for the class: a summary and three lines by the skill icons
			var word: String = CLASS_TEXT[i]
			create_dialog.set_text("classsummary", _gendered(UiDialogLib.text_of_key("Bnet_Classes:%sSummary" % word, true)))
			for n in 3:
				create_dialog.set_text("classdescription%d" % (n + 1),
						_gendered(UiDialogLib.text_of_key("Bnet_Classes:%sDescription%d" % [word, n + 1], true)))
	for g: Array in [["malebutton", false], ["femalebutton", true]]:
		var b := create_dialog.node(g[0]) as BaseButton
		if b != null:
			b.toggle_mode = true
			b.set_pressed_no_signal(pick_female == g[1])


## The start screen as the game's login screen (BattleNetLogin.ui): its logo, its column of Options
## and Cinematics, Exit; in place of the Battle.net login (account, password) two buttons, Single
## Player (the heroes) and Multi Player (not supported yet: a notice). Manage Account, which the
## engine has none of, opens the developer tools (ours).
var start_dialog: Control = null
const START_SKIP := ["logincontainer", "authenticatorcontainer", "captchacontainer", "statusdialog", "legalcontainer",
		"breakingnewscontainer", "healthygamingnotice_zhCN", "icon_koKR", "test_simple_checkout", "dllLibVersionValue",
		"lightbox", "regionValue", "creditsButton", "versionValue"]


func _use_game_start() -> void:
	if start_dialog != null or UiDialogLib.game == null:
		return
	var d: Control = UiDialogLib.build("BattleNetLogin", "", START_SKIP)
	if d == null:
		return
	d.set_meta("no_tr", true)
	start_dialog = d
	var column := start.get_node("Column") as Control  # ours emptied; it still says when the screen is up
	for child in column.get_children():
		(child as CanvasItem).visible = false
	start.add_child(d)
	d.visible = column.visible
	column.visibility_changed.connect(func() -> void: d.visible = column.visible)
	d.on("optionsButton", func() -> void: open_options(start))
	d.on("cinematicsButton", func() -> void: films_requested.emit())
	d.on("manageAccountButton", func() -> void: dev_tools_requested.emit())
	d.set_text("manageAccountButton", tr_word("Developer Tools"))
	d.on("exitButton", func() -> void: quit_requested.emit())
	var single := _menu_button("Single Player", func() -> void:
		game_mode = kept_mode()
		open_heroes())
	var adventure_word := UiDialogLib.text_of_key("Bnet_GameSettings:AdventureModeFull")
	var multi := _menu_button(adventure_word if not adventure_word.is_empty() else "Adventure Mode", func() -> void:
		game_mode = "adventure"  # Adventure Mode: the hero chosen next plays it (main.gd)
		open_heroes())
	multi.set_meta("no_tr", true)
	start_words.append(single)  # in the game's dialog, which _localize leaves alone: done here
	single.set_meta("en", single.text)
	single.text = tr_word(single.text)
	for pair: Array in [[single, 470], [multi, 520]]:  # centred in their place: a button grows to its art
		var holder := CenterContainer.new()
		holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.add_child(pair[0])
		d.place(holder, Rect2(280, pair[1], 400, 40))
	var legal := d.node("copyrightLabel") as Control  # the game's place for it is off the middle
	if legal != null:
		if legal is Label:
			(legal as Label).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var middle := func() -> void:
			legal.global_position.x = (get_viewport_rect().size.x - legal.size.x * legal.get_global_transform().get_scale().x) / 2.0
		get_viewport().size_changed.connect(func() -> void: middle.call_deferred())
		d.visibility_changed.connect(func() -> void: middle.call_deferred())
		middle.call_deferred()


## A message with only OK: the game's confirmation window, its Cancel hidden.
func notice(text: String) -> void:
	confirm(text, func() -> void: pass)
	if confirm_dialog != null:
		confirm_dialog.show_node("button_cancel", false)
		var ok := confirm_dialog.node("button_ok") as TextureButton
		ok.pressed.connect(func() -> void: confirm_dialog.show_node("button_cancel", true), CONNECT_ONE_SHOT)


## The options in the game's options frame (Options.ui, its controls window: 720 x 525 with the tab
## strip at the top): our pages, settings and buttons inside it. The game's own rows (each option a
## control of its own script) are not used: ours keep their settings.
var options_dialog: Control = null
var options_holder: Control = null  # our pages inside it: translated, unlike the window's own texts
const OPTIONS_SKIP := ["options_dialog_soundoptions", "options_dialog_gameplaymenu", "options_dialog_controlstab1",
		"options_dialog_controlstab2", "options_dialog_controlstab3", "options_button_controlstab1",
		"options_button_controlstab2", "options_button_controlstab3"]


func _use_game_options() -> void:
	if options_dialog != null or UiDialogLib.game == null:
		return
	var d: Control = UiDialogLib.build("Options", "", OPTIONS_SKIP)
	if d == null:
		return
	d.set_meta("no_tr", true)
	options_dialog = d
	for n: String in ["options_dialog_controlsmenu", "options_dialog_controlsmenusub"]:
		d.show_node(n, true)
	for k: String in d.nodes.keys():  # its own Reset, OK and Cancel: ours are below
		if k.contains("controlsmenusub.") and k.get_slice_count(".") == 4 and k.contains("button"):
			(d.nodes[k] as Control).visible = false
	var content: Control = options.get_child(0)
	options.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	options.custom_minimum_size = Vector2.ZERO
	options.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	options.remove_child(content)
	options.add_child(d)
	var r: Rect2 = d.canvas_rect("options_dialog_controlsmenusub")
	var holder := MarginContainer.new()
	for side: String in ["left", "bottom"]:
		holder.add_theme_constant_override("margin_" + side, 26)
	holder.add_theme_constant_override("margin_right", 44)  # clear of the frame's right edge
	holder.add_theme_constant_override("margin_top", 30)
	holder.add_child(content)
	options_holder = holder
	# the window itself has no art (Options.ui is the console layout): our options frame behind the pages
	var style: StyleBox = _style(skin_game, "options") if skin_game != null else null
	if style != null:
		var back := Panel.new()
		back.add_theme_stylebox_override("panel", style)
		back.mouse_filter = Control.MOUSE_FILTER_IGNORE
		d.place(back, r.grow_individual(0.0, 0.0, 0.0, 22.0))  # under the buttons' row too
	d.place(holder, r)
	holder.scale = Vector2.ONE * 0.75  # our controls are sized for the window; the frame's canvas is 960 x 720
	holder.size = r.size / 0.75


## The game menu's current settings: the place, the difficulty's name and emblem.
func _game_menu_settings() -> void:
	if game_menu_dialog == null:
		return
	var d := game_menu_dialog
	var quest := ""  # the quest the hero is on (its title), else the place
	var story: RefCounted = main.get("quests") if main != null else null
	if story != null:
		quest = _quest_title(String(story.call("current_quest")))
	var playing_adventure := main != null and bool(main.get("adventure_mode"))
	if playing_adventure and not String(main.call("place_name")).is_empty():
		quest = String(main.call("place_name"))
	d.set_text("QuestValue", quest if not quest.is_empty() else place_label.text)
	d.set_text("ModeTextValue", UiDialogLib.text_of_key("Bnet_GameSettings:"
			+ ("AdventureModeFull" if playing_adventure else "StoryMode")))
	d.set_text("PrivacyValue", "")
	d.set_text("GameTagValue", "")
	if has_meta("levels"):
		var levels: Array = get_meta("levels")
		var i := int(get_meta("level"))
		d.set_text("Difficulty.Label", _level_name(levels, i))
		var icon := d.node("Difficulty.Icon") as TextureRect
		if icon != null and emblem.texture != null:
			icon.texture = emblem.texture
			icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		for pair: Array in [["button_lowerDifficulty", i <= 0], ["button_raiseDifficulty", i >= levels.size() - 1]]:
			var b := d.node(pair[0]) as TextureButton
			if b != null:
				b.disabled = pair[1]
				b.modulate.a = 0.5 if pair[1] else 1.0


## Asks `question` in the game's question window (Confirmation.ui): `ok` runs on its OK. Without the
## game, Godot's own window asks it.
func confirm(question: String, ok: Callable) -> void:
	if confirm_dialog == null and UiDialogLib.game != null:
		confirm_dialog = UiDialogLib.build("Confirmation")
		if confirm_dialog != null:
			confirm_dialog.set_meta("no_tr", true)
			add_child(confirm_dialog)
			confirm_dialog.node("subdlg").mouse_filter = Control.MOUSE_FILTER_STOP
			confirm_dialog.on("button_cancel", func() -> void: confirm_dialog.visible = false)
	if confirm_dialog == null:
		delete_dialog.dialog_text = question
		delete_dialog.theme = theme_art
		for c: Dictionary in delete_dialog.confirmed.get_connections():
			delete_dialog.confirmed.disconnect(c["callable"])
		delete_dialog.confirmed.connect(ok, CONNECT_ONE_SHOT)
		delete_dialog.popup_centered()
		return
	var b := confirm_dialog.node("button_ok") as TextureButton
	for c: Dictionary in b.pressed.get_connections():
		b.pressed.disconnect(c["callable"])
	b.pressed.connect(func() -> void:
		confirm_dialog.visible = false
		ok.call())
	confirm_dialog.set_text("message", question)
	move_child(confirm_dialog, -1)
	confirm_dialog.visible = true


var start_words: Array[Button] = []  # the start screen's Single Player and Multiplayer
var difficulty_names: Array = []     # main.gd DIFFICULTY_NAMES, set by main


func tr_word(english: String) -> String:
	return String(words.call("text", english)) if words != null else english


## Every label, button, list item and tab of the menus in the language of `words` (game_text.gd);
## the English stays in each control's "en" meta so a later language starts from it again.
func localize(game_words: RefCounted) -> void:
	words = game_words
	_localize(self)
	for b: Button in page_buttons.values():  # a long page name in a smaller font, clear of the button's ends
		b.remove_theme_font_size_override("font_size")
		var font := b.get_theme_font("font")
		var size := b.get_theme_font_size("font_size")
		while size > 11 and font.get_string_size(b.text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x \
				> b.custom_minimum_size.x - 100.0:
			size -= 1
		b.add_theme_font_size_override("font_size", size)
	for b: Button in start_words:
		if is_instance_valid(b):
			b.text = tr_word(String(b.get_meta("en", b.text)))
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
		if node == options_dialog and options_holder != null:
			_localize(options_holder)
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
