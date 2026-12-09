class_name OrbitCamera
extends Camera3D
## Left drag: orbit. Right or middle drag: pan. Wheel: zoom. F: frame the model.
## Isometric (`iso`, for a location): fixed angles; any drag or W/A/S/D (arrows) pans over the ground,
## wheel zooms, Q/E turn by 90 degrees. A left click that does not drag is reported by `clicked`.

signal clicked(at: Vector2)

const ISO_YAW := PI / 4
const ISO_PITCH := -0.9

var target := Vector3.ZERO
var distance := 5.0
var yaw := 0.8
var pitch := -0.35
var framed := AABB(Vector3(-1, 0, -1), Vector3(2, 2, 2))
var iso := false
var _drag := 0
var _dragged := 0.0  # how far the mouse moved since the button went down


func frame(box: AABB) -> void:
	framed = box
	target = box.get_center()
	distance = maxf(box.size.length() * 1.1, 0.05)
	near = maxf(distance / 1000.0, 0.001)
	far = maxf(distance * 100.0, 100.0)
	_apply()


## Isometric view over `box` (a location): the fixed angles, looking at its centre.
func set_iso(box: AABB) -> void:
	iso = true
	yaw = ISO_YAW
	pitch = ISO_PITCH
	frame(box)


func _ready() -> void:
	_apply()


func _process(delta: float) -> void:
	if not iso or get_viewport().gui_get_focus_owner() is LineEdit:  # not while typing a filter
		return
	var move := Vector2(
			float(Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT))
			- float(Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT)),
			float(Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN))
			- float(Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP)))
	if move != Vector2.ZERO:
		_pan_ground(move * distance * delta * 0.6)
		_apply()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var b := event as InputEventMouseButton
		if b.button_index == MOUSE_BUTTON_WHEEL_UP and b.pressed:
			distance *= 0.9
		elif b.button_index == MOUSE_BUTTON_WHEEL_DOWN and b.pressed:
			distance /= 0.9
		elif b.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
			if b.pressed:
				_dragged = 0.0
			elif b.button_index == MOUSE_BUTTON_LEFT and _drag == MOUSE_BUTTON_LEFT and _dragged < 5.0:
				clicked.emit(b.position)
			_drag = b.button_index if b.pressed else 0
		_apply()
	elif event is InputEventMouseMotion and _drag != 0:
		var m := event as InputEventMouseMotion
		_dragged += m.relative.length()
		if iso:
			_pan_ground(-m.relative * distance * 0.0015)
		elif _drag == MOUSE_BUTTON_LEFT:
			yaw -= m.relative.x * 0.008
			pitch = clampf(pitch - m.relative.y * 0.008, -1.55, 1.55)
		else:
			var scale := distance * 0.0015
			target += (-global_basis.x * m.relative.x + global_basis.y * m.relative.y) * scale
		_apply()
	elif event is InputEventKey and event.pressed:
		var key := (event as InputEventKey).keycode
		if key == KEY_F:
			if iso:
				set_iso(framed)
			else:
				frame(framed)
		elif iso and (key == KEY_Q or key == KEY_E):
			yaw += PI / 2 if key == KEY_Q else -PI / 2
			_apply()


## Moves the target over the ground: x to the screen's right, y towards the screen's bottom.
func _pan_ground(by: Vector2) -> void:
	var right := Vector3(cos(yaw), 0, -sin(yaw))
	var back := Vector3(sin(yaw), 0, cos(yaw))
	target += right * by.x + back * by.y


func _apply() -> void:
	var offset := Vector3(cos(pitch) * sin(yaw), -sin(pitch), cos(pitch) * cos(yaw)) * distance
	global_position = target + offset
	look_at(target, Vector3.UP)
