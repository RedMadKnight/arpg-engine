extends Node
## The scripts' camera calls (Hydra Camera*, SetCameraDefaults, BossZoom), as the game's scripts call
## them (read from their bytecode): CameraScriptedSequenceStart(camera actor, ...) and Stop; the
## camera's focus on an actor, its zoom and its turn, each (value, at once, seconds); fades to and
## from black. Our reading: the zoom is a share of the distance taken off (0.5 halves it, -0.2 moves
## out by a fifth), the turn is degrees from the usual angle, the bool means at once, the number the
## seconds the move takes; during a scripted sequence the hero does not take orders. Ours (no data
## says how long): fades last FADE seconds, a black screen lifts by itself after BLACK_AT_MOST, a
## sequence ends by itself after SEQUENCE_AT_MOST (a script that stopped half way leaves the game
## playable), a shake is SHAKE_TIME seconds of SHAKE_SIZE.

const FADE := 1.0
const BLACK_AT_MOST := 10.0
const SEQUENCE_AT_MOST := 60.0
const SHAKE_TIME := 0.4
const SHAKE_SIZE := 0.6
const ZOOM_RANGE := Vector2(0.25, 2.5)

var main: Node
var camera: OrbitCamera
var curtain: ColorRect          # the black over the screen
var _curtain_tween: Tween
var _black_since := -1.0
var _sequence_since := -1.0
var focus_point: Node3D         # where the camera looks when the focus is a place, not an actor


func setup(owner: Node) -> void:
	main = owner
	camera = owner.get("camera")
	var layer := CanvasLayer.new()
	layer.layer = 90
	add_child(layer)
	curtain = ColorRect.new()
	curtain.color = Color(0, 0, 0, 0)
	curtain.mouse_filter = Control.MOUSE_FILTER_IGNORE
	curtain.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(curtain)


func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if _black_since >= 0.0 and now - _black_since > BLACK_AT_MOST:
		fade(false, FADE)
	if _sequence_since >= 0.0 and now - _sequence_since > SEQUENCE_AT_MOST:
		sequence(false)


## True while a scripted sequence holds the view (the hero takes no orders).
func scripted() -> bool:
	return _sequence_since >= 0.0


func sequence(on: bool, look_at: Variant = null) -> void:
	_sequence_since = Time.get_ticks_msec() / 1000.0 if on else -1.0
	if on and look_at != null:
		focus(look_at, 1.0)
	if not on:
		clear(1.0)
		if _black_since >= 0.0:
			fade(false, FADE)


## The camera turns to `what` (an actor's node, or a place in the game's space) over `seconds`.
func focus(what: Variant, seconds: float) -> void:
	if camera == null:
		return
	var node: Node3D = what if what is Node3D else null
	if what is Vector3:
		var ground: Node3D = main.walker.get_parent() if main.walker != null else null
		if ground == null:
			return
		if focus_point == null or not is_instance_valid(focus_point) or focus_point.get_parent() != ground:
			focus_point = Node3D.new()
			focus_point.name = "ScriptFocus"
			ground.add_child(focus_point)
		focus_point.position = what
		node = focus_point
	if node == null:
		return
	camera.focus = node
	camera.focus_rate = 0.0 if seconds <= 0.0 else 3.0 / seconds


func zoom(amount: float, seconds: float) -> void:
	_tween_camera("zoom_scale", clampf(1.0 - amount, ZOOM_RANGE.x, ZOOM_RANGE.y), seconds)


func turn(degrees: float, seconds: float) -> void:
	_tween_camera("yaw_offset", deg_to_rad(degrees), seconds)


## Back to the hero, the usual zoom and angle.
func clear(seconds: float) -> void:
	if camera == null:
		return
	camera.focus = null
	_tween_camera("zoom_scale", 1.0, seconds)
	_tween_camera("yaw_offset", 0.0, seconds)


func shake(size := SHAKE_SIZE) -> void:
	if camera == null:
		return
	camera.shake = size
	var t := create_tween()
	t.tween_property(camera, "shake", 0.0, SHAKE_TIME)


## To black (`to_black`) or back from it, over `seconds`.
func fade(to_black: bool, seconds: float) -> void:
	if _curtain_tween != null and _curtain_tween.is_valid():
		_curtain_tween.kill()
	_black_since = Time.get_ticks_msec() / 1000.0 if to_black else -1.0
	var alpha := 1.0 if to_black else 0.0
	if seconds <= 0.0:
		curtain.color.a = alpha
		return
	_curtain_tween = create_tween()
	_curtain_tween.tween_property(curtain, "color:a", alpha, seconds)


func _tween_camera(property: String, value: float, seconds: float) -> void:
	if camera == null:
		return
	if seconds <= 0.0:
		camera.set(property, value)
		camera._apply()
		return
	var t := create_tween()
	t.tween_property(camera, property, value, seconds)
	t.parallel().tween_method(func(_v: float) -> void: camera._apply(), 0.0, 1.0, seconds)
