## The banner's window (ConsoleBannerCustomization.ui): the ring of its eight choices round the banner itself, the
## list of the parts of the kind chosen, and what the part under the hand is and which achievement gives it.
## Ours: the rows in view move by the wheel, the up and down keys or the pad's shoulder buttons.
extends "res://viewer/game_window.gd"

const NoticesLib := preload("res://viewer/notices.gd")
# the ring's button -> the choice, its word
const KINDS := {"BannerShape": "shape", "BannerPattern": "pattern", "BannerSigilPosition": "place", "PatternDye": "pattern_dye",
		"ShapeDye": "shape_dye", "SigilDye": "sigil_dye", "BannerAccent": "accent", "BannerSigil": "sigil"}
const ROWS := 7
const ROW_STEP := 62.0
const LIST_AT := Vector2(382, 134)
# the choices' words (Bnet_BannerCustomization, by their labels' numbers)
const WORDS := {"BannerShape": 229348905, "BannerPattern": 469353366, "BannerSigilPosition": 4230719567, "PatternDye": 742872802,
		"ShapeDye": 1024913370, "SigilDye": 1514890780, "BannerAccent": 3490036200, "BannerSigil": 83450239}
const NAMES := {"BannerShape": 281344658, "BannerPattern": 2099249050, "BannerSigilPosition": 1484595369, "PatternDye": 2349769116,
		"ShapeDye": 273127294, "SigilDye": 2056558614, "BannerAccent": 2811848034, "BannerSigil": 3330472020}
const GOLD := Color(0.906, 0.906, 0.62)
const GREY := Color(0.55, 0.55, 0.55)

var main: Node = null
var dialog: Control = null
var rows: Array = []
var ring := "BannerShape"
var first := 0
var at := 0
var view: SubViewport = null
var stage: Node3D = null


func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _built() -> bool:
	if dialog != null:
		return true
	if UiDialogLib.game == null or not bool(main.banner.read(main.call("_native_game"))):
		return false
	dialog = UiDialogLib.build("ConsoleBannerCustomization")
	if dialog == null:
		return false
	dialog.set_meta("no_tr", true)
	add_child(dialog)
	var ground: Control = dialog.node("LayoutRoot")
	if ground != null:
		ground.mouse_filter = Control.MOUSE_FILTER_STOP
	for k: String in KINDS:
		dialog.on(k + "_Select", func() -> void:
			ring = k
			at = int(main.banner.chosen()[KINDS[k]])
			first = clampi(at - 2, 0, maxi(0, _rows_now().size() - ROWS))
			refresh())
	for i in ROWS:
		var row: Control = UiDialogLib.build("ConsoleBannerCustomization", "ConsoleBannerCustomization_main.CustomizationListItemTemplate")
		if row == null:
			break
		row.set_meta("no_tr", true)
		add_child(row)
		NoticesLib._no_mouse(row)
		var top: Control = row.root_box.get_child(0)
		top.visible = true
		top.position = LIST_AT + Vector2(0, ROW_STEP * i)
		rows.append(row)
	_make_view(dialog.node("Banner3DModel"))
	return true


func _make_view(on: Control) -> void:
	if on == null:
		return
	var box := SubViewportContainer.new()
	box.stretch = true
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	on.add_child(box)
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	view = SubViewport.new()
	view.own_world_3d = true
	view.transparent_bg = true
	view.msaa_3d = Viewport.MSAA_4X
	box.add_child(view)
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_CLEAR_COLOR
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color.WHITE
	world.environment.ambient_light_energy = 0.8
	view.add_child(world)
	var sun := DirectionalLight3D.new()
	view.add_child(sun)
	sun.look_at_from_position(Vector3(14, -5, 14), Vector3(0, 0, 6), Vector3(0, 0, 1))
	stage = Node3D.new()
	view.add_child(stage)
	var eye := Camera3D.new()
	eye.fov = 30
	view.add_child(eye)
	eye.look_at_from_position(Vector3(26, 0, 7.5), Vector3(0, 0, 6.2), Vector3(0, 0, 1))


func open() -> bool:
	if not _built():
		return false
	visible = true
	if stage != null and stage.get_child_count() == 0:
		var g: Object = main.call("_native_game")
		var actor := "Actor" + char(92) + "Banner_Player_1.acr"
		var of: Dictionary = g.call("actor_info", actor) if bool(g.call("has", actor)) else {}
		var piece: Node3D = main.call("_world_piece", g, String(of.get("appearance", "")), of.get("looks", []), actor) if not of.is_empty() else null
		if piece != null:
			stage.add_child(piece)
	at = int(main.banner.chosen()[KINDS[ring]])
	refresh()
	return true


func close() -> void:
	visible = false
	_clear()


func _rows_now() -> Array:
	return main.banner.parts.get(main.banner.rows_of(KINDS[ring]), [])


func _input(event: InputEvent) -> void:
	if not visible or main.get("menus") != null and bool(main.menus.call("is_open")):
		return
	var by := 0
	if event is InputEventMouseButton and event.pressed:
		by = 1 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 0
	elif event is InputEventKey and event.is_action_pressed("ui_page_down", true):
		by = ROWS
	elif event is InputEventKey and event.is_action_pressed("ui_page_up", true):
		by = -ROWS
	elif event is InputEventKey and event.is_action_pressed("ui_down", true):
		by = 1
	elif event is InputEventKey and event.is_action_pressed("ui_up", true):
		by = -1
	if by != 0:
		get_viewport().set_input_as_handled()
		scroll(by)


func scroll(by: int) -> void:
	first = clampi(first + by, 0, maxi(0, _rows_now().size() - ROWS))
	refresh()


func refresh() -> void:
	if not visible or dialog == null:
		return
	_clear()
	var b: Object = main.banner
	var own: Dictionary = b.chosen()
	for k: String in KINDS:
		var kind: String = KINDS[k]
		var on: Control = dialog.node(k + "_Portrait")
		if on != null:
			_icon(b.parts[b.rows_of(kind)][int(own[kind])], dialog.canvas_rect(k + "_Portrait"))
		for part: String in ["_New", "_NewElite"]:
			dialog.show_node(k + part, false)
		var button: Control = dialog.node(k + "_Select")
		if button != null:
			button.modulate = Color.WHITE if k == ring else Color(0.55, 0.55, 0.55)
	var kind: String = KINDS[ring]
	var list := _rows_now()
	dialog.set_text("SigilHeader", b.word(WORDS[ring]))
	dialog.set_text("OptionInfo", b.word(NAMES[ring]))
	for i in rows.size():
		var n := first + i
		rows[i].visible = n < list.size()
		if n < list.size():
			_row(rows[i], kind, n, i, int(own[kind]) == n)
	if list.size() > rows.size():
		_line(dialog, "%d - %d / %d" % [first + 1, mini(first + rows.size(), list.size()), list.size()],
				Rect2(LIST_AT + Vector2(0, ROW_STEP * rows.size()), Vector2(229, 18)), 12, GREY)
	_details(kind, clampi(at, 0, list.size() - 1))


## A part's picture; a dye's is a plain one to be tinted, with its light tint.
func _icon(one: Dictionary, rect: Rect2, dim := false) -> void:
	if one.has("light"):
		var c := ColorRect.new()
		c.color = one["light"]
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_put(dialog, c, rect.grow(-rect.size.x * 0.12))
	else:
		_picture(dialog, UiDialogLib.frame_of(int(one["icon"])), rect, dim)


func _row(row: Control, kind: String, n: int, i: int, on: bool) -> void:
	var b: Object = main.banner
	var one: Dictionary = b.parts[b.rows_of(kind)][n]
	var may: bool = b.is_open(kind, n)
	var spot := LIST_AT + Vector2(0, ROW_STEP * i)
	_icon(one, Rect2(spot + Vector2(6, 4), Vector2(48, 48)), not may)
	row.set_text("SigilName", String(one["name"]))
	row.show_node("Selected", n == at)
	row.show_node("Checkmark", on)
	row.show_node("Lock", not may)
	_press(dialog, Rect2(spot, Vector2(229, 58)), func() -> void:
		at = n
		b.choose(kind, n)
		refresh())


func _details(kind: String, n: int) -> void:
	var b: Object = main.banner
	var one: Dictionary = b.parts[b.rows_of(kind)][n]
	_icon(one, dialog.canvas_rect("SelectionIcon"))
	dialog.set_text("DetailsName", String(one["name"]))
	var by: Array = b.givers(kind, n)
	var got: Array = by.filter(main.achievements.earned)
	var id: int = got[0] if not got.is_empty() else by[0] if not by.is_empty() else -1
	dialog.show_node("Achievement", id >= 0)
	if id < 0:
		if not b.is_open(kind, n):
			_line(dialog, UiDialogLib.text_of_key("ConsoleBannerCustomization:PieceLocked"), Rect2(655, 300, 212, 60), 13, GREY)
		return
	var f: Object = main.achievements
	dialog.show_node("AchievementEarned", not got.is_empty())
	dialog.show_node("AchievementUnearned", got.is_empty())
	dialog.set_text("DetailsStatus", "")
	_picture(dialog, UiDialogLib.frame("UI:" + String(f.feats[id]["icon"])), dialog.canvas_rect("AchievementPortrait"), got.is_empty())
	dialog.set_text("DetailsInfo", "")  # (its own place runs out of the window: written below the picture)
	_line(dialog, "%s\n%s" % [f.title(id), f.says(id)], Rect2(655, 463, 212, 110), 13, GREY if got.is_empty() else GOLD)
