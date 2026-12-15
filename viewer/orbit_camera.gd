class_name OrbitCamera
extends Camera3D
## Left drag: orbit. Right or middle drag: pan. Wheel: zoom. F: frame the model.
## Isometric (`iso`, for a location): fixed angles; any drag or W/A/S/D (arrows) pans over the ground,
## wheel zooms, Q/E turn by 90 degrees. A left click that does not drag is reported by `clicked`.
## Following (`follow`): the view keeps `follow` in the middle. Only C (or `toggle_follow`, for a
## button) pins and unpins it (reported by `follow_changed`); while pinned, a drag, W/A/S/D and F do
## not move the view, and zoom and Q/E still work.
## While pinned, the view keeps the hero in sight (ours): when the world's meshes come between the
## hero's body and the camera, the camera comes in to just before them; when that would bring it
## nearer than CLOSEST of the chosen distance it rises instead (a steeper angle, up to STEEPEST),
## and once nothing is in the way it goes back to the chosen distance and angle, smoothly both ways.

signal clicked(at: Vector2)
signal right_clicked(at: Vector2)  # a right click that does not drag
signal follow_changed(on: bool)

## The isometric view looks along (-1, -1) over the ground (game x and y), the way the
## game's own cards face:
## the bushes and tree crowns built of upright cards (Highlands_RedBushA, BushA_trOut_OldTristram,
## Bush_A_Wilderness and others) all turn them toward (1, 1), leaning back 13 degrees, and the
## banners round New Tristram's waypoint face the same way; from our earlier 45 degrees they were
## seen edge on, as flat strips (our reading of the meshes).
const ISO_YAW := 3.0 * PI / 4.0
const ISO_PITCH := -0.9
var iso_pitch := ISO_PITCH   # the isometric view's angle (main.gd: the game's camera, its .obs)
var follow_distance := 45.0  # and its distance while following

var target := Vector3.ZERO
var distance := 5.0
var yaw := 0.8
var pitch := -0.35
var framed := AABB(Vector3(-1, 0, -1), Vector3(2, 2, 2))
var iso := false
var _drag := 0
var _dragged := 0.0  # how far the mouse moved since the button went down
var follow: Node3D = null  # what the view follows, or null
var following := false
## A script's hold on the view (viewer/script_view.gd): what it looks at instead of `follow` (null:
## none), how fast it gets there (per second, of what is left; 0 at once), the distance's scale, a turn
## added to the yaw and a shake's size.
var focus: Node3D = null
var focus_rate := 0.0
var zoom_scale := 1.0
var yaw_offset := 0.0
var shake := 0.0
## The game's camera shakes (viewer/shakes.gd): a move (x to the view's right, y ahead over the
## ground, z up; world units) and a turn (roll, pitch, yaw; radians).
var shake_offset := Vector3.ZERO
var shake_turn := Vector3.ZERO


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
	pitch = iso_pitch
	frame(box)


func _ready() -> void:
	_apply()


## Follows `node` from now on (the zoom kept, or a close one when the view was far out).
func follow_node(node: Node3D, close := -1.0) -> void:
	if close < 0.0:
		close = follow_distance
	follow = node
	following = node != null
	if following:
		if distance > close * 3.0:
			distance = close
		target = node.global_position
		_apply()


func stop_following() -> void:
	if following:
		following = false
		follow_changed.emit(false)


## Pins the view to `follow`, or unpins it.
func toggle_follow() -> void:
	if following:
		stop_following()
	elif follow != null:
		follow_node(follow)
		follow_changed.emit(true)


func _process(delta: float) -> void:
	if focus != null and is_instance_valid(focus) and focus.is_inside_tree():
		var to := focus.global_position
		target = to if focus_rate <= 0.0 else target.lerp(to, 1.0 - exp(-delta * focus_rate))
		_apply()
		return
	if following and is_instance_valid(follow) and follow.is_inside_tree():
		target = target.lerp(follow.global_position, 1.0 - exp(-delta * 8.0))
		_apply()  # at the chosen distance and angle always: walls in the way turn see-through instead (main)
	if not iso or get_viewport().gui_get_focus_owner() is LineEdit:  # not while typing a filter
		return
	var move := Vector2(
			float(Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT))
			- float(Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT)),
			float(Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN))
			- float(Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP)))
	if move != Vector2.ZERO and not following:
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
			elif b.button_index == MOUSE_BUTTON_RIGHT and _drag == MOUSE_BUTTON_RIGHT and _dragged < 5.0:
				right_clicked.emit(b.position)
			_drag = b.button_index if b.pressed else 0
		_apply()
	elif event is InputEventMouseMotion and _drag != 0:
		var m := event as InputEventMouseMotion
		_dragged += m.relative.length()
		if iso:
			if not following:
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
		if key == KEY_C and iso and get_viewport().gui_get_focus_owner() is not LineEdit and follow != null:
			toggle_follow()
		elif key == KEY_F and not following:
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
	var d := distance * zoom_scale
	var p := pitch
	var y := yaw + yaw_offset
	var offset := Vector3(cos(p) * sin(y), -sin(p), cos(p) * cos(y)) * d
	var jolt := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * shake if shake > 0.0 else Vector3.ZERO
	var right := Vector3(cos(y), 0, -sin(y))
	var ahead := Vector3(-sin(y), 0, -cos(y))
	jolt += right * shake_offset.x + ahead * shake_offset.y + Vector3.UP * shake_offset.z
	global_position = target + offset + jolt
	look_at(target + jolt, Vector3.UP)
	if shake_turn != Vector3.ZERO:
		rotate_object_local(Vector3.BACK, shake_turn.x)
		rotate_object_local(Vector3.RIGHT, shake_turn.y)
		rotate_object_local(Vector3.UP, shake_turn.z)
