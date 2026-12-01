class_name OrbitCamera
extends Camera3D
## Left drag: orbit. Right or middle drag: pan. Wheel: zoom. F: frame the model.

var target := Vector3.ZERO
var distance := 5.0
var yaw := 0.8
var pitch := -0.35
var framed := AABB(Vector3(-1, 0, -1), Vector3(2, 2, 2))
var _drag := 0


func frame(box: AABB) -> void:
	framed = box
	target = box.get_center()
	distance = maxf(box.size.length() * 1.1, 0.05)
	near = maxf(distance / 1000.0, 0.001)
	far = maxf(distance * 100.0, 100.0)
	_apply()


func _ready() -> void:
	_apply()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var b := event as InputEventMouseButton
		if b.button_index == MOUSE_BUTTON_WHEEL_UP and b.pressed:
			distance *= 0.9
		elif b.button_index == MOUSE_BUTTON_WHEEL_DOWN and b.pressed:
			distance /= 0.9
		elif b.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
			_drag = b.button_index if b.pressed else 0
		_apply()
	elif event is InputEventMouseMotion and _drag != 0:
		var m := event as InputEventMouseMotion
		if _drag == MOUSE_BUTTON_LEFT:
			yaw -= m.relative.x * 0.008
			pitch = clampf(pitch - m.relative.y * 0.008, -1.55, 1.55)
		else:
			var scale := distance * 0.0015
			target += (-global_basis.x * m.relative.x + global_basis.y * m.relative.y) * scale
		_apply()
	elif event is InputEventKey and event.pressed and (event as InputEventKey).keycode == KEY_F:
		frame(framed)


func _apply() -> void:
	var offset := Vector3(cos(pitch) * sin(yaw), -sin(pitch), cos(pitch) * cos(yaw)) * distance
	global_position = target + offset
	look_at(target, Vector3.UP)
