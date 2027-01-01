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
var far_cap := 0.0  # the world's Environment far plane cap, 0 for none (weather.gd)
var yaw_offset := 0.0
var shake := 0.0
## The game's camera shakes (viewer/shakes.gd): a move (x to the view's right, y ahead over the
## ground, z up; world units) and a turn (roll, pitch, yaw; radians).
var shake_offset := Vector3.ZERO
var shake_turn := Vector3.ZERO
## The game's play camera (braki 52), while following in the isometric view with an Observer set
## (main.gd _use_observer): the view direction is the Observer's camera offset vector itself (game
## space; its yaw, pitch and distance fields are not used): eye = L + offset + the offset normalized
## (one unit more), looking at L + the look-at offset vector. Our Q/E turns and wheel zoom stay on top
## (the offsets turned by the yaw away from ISO_YAW, scaled by distance / follow_distance). The lens
## (field of view, near and far planes) and both offsets blend toward the wide Observer by zoom_z
## (0..1), which moves toward zoom_goal at the Observer's zoom speed a second, never overshooting.
## L, the anchor, chases the followed node by the game's spring (_spring).
var observer := {}   # observer_info of the play Observer, {} none (then our own follow)
var wide := {}       # observer_info of the wide Observer, {} none
var zoom_z := 0.0
var zoom_goal := 0.0
var anchor := Vector3.ZERO
var anchor_speed := 0.0      # the last 1 ms step's speed (units a step)
var anchor_set := false
const WARP := 65.0           # game units: farther, the anchor jumps to the hero
const SPRING_STEP_LIMIT := 0.3  # a step's speed is set to this when it would rise by more (as read)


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
		anchor_set = false  # a new follow: the anchor jumps there (a warp)
		zoom_z = 0.0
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
	if not turned_from.is_empty() and _game_camera():  # (under a script's focus too)
		turned_for += delta
		if turned_for >= float(observer.get("orbit_duration", 2.0)):
			turned_from = {}
	if focus != null and is_instance_valid(focus) and focus.is_inside_tree():
		var to := focus.global_position
		target = to if focus_rate <= 0.0 else target.lerp(to, 1.0 - exp(-delta * focus_rate))
		_apply()
		return
	if following and is_instance_valid(follow) and follow.is_inside_tree():
		if _game_camera():
			zoom_z = move_toward(zoom_z, clampf(zoom_goal, 0.0, 1.0), delta * maxf(0.0, float(observer.get("zoom_speed", 1.0))))
			_spring(follow.global_position, delta)
			target = anchor
		else:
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


## Whether the game's play camera runs (following, isometric, an Observer with an offset vector).
func _game_camera() -> bool:
	return iso and following and not observer.is_empty() \
			and not (observer.get("camera_offset", Vector3.ZERO) as Vector3).is_zero_approx()


## The game's spring follow of the anchor L toward `to` (braki 52): farther than WARP, or nearer than
## (frame time x min speed), L jumps there. Else it is simulated in 1 ms steps (the frame time capped at
## 0.1 s): each step's speed is ((distance left) / spring factor) ^ spring exponent (units a step); one
## more than SPRING_STEP_LIMIT above the step before is set to that limit; then (frame time x min
## speed) is added and the total capped at the distance and at (frame time x max speed). Min speed,
## max speed, spring factor and exponent: the Observer's four console spring fields (fallbacks 3, 100,
## 200, 1.5).
func _spring(to: Vector3, delta: float) -> void:
	var dt := minf(delta, 0.1)
	var low := float(observer.get("min_speed", 0.0))
	var high := float(observer.get("max_speed", 0.0))
	var factor := float(observer.get("spring_magnitude", 0.0))
	var power := float(observer.get("spring_stiffness", 0.0))
	low = low if low > 0.0 else 3.0
	high = high if high > 0.0 else 100.0
	factor = factor if factor > 0.0 else 200.0
	power = power if power > 0.0 else 1.5
	var gap := anchor.distance_to(to)
	if not anchor_set or gap > WARP or gap < dt * low:
		anchor = to
		anchor_speed = 0.0
		anchor_set = true
		return
	var moved := 0.0
	var speed := anchor_speed
	for i in int(dt * 1000.0):
		var left := gap - moved
		if left <= 0.0:
			break
		var want := pow(left / factor, power)
		if want > speed + SPRING_STEP_LIMIT:
			want = SPRING_STEP_LIMIT
		speed = want
		moved += want
	anchor_speed = speed
	moved = minf(moved + dt * low, minf(gap, dt * high))
	anchor += (to - anchor) / gap * moved


## A game-space vector (z up) in our space (main.gd's stored axes: (x, y, z) -> (x, z, -y)).
static func _from_game(v: Vector3) -> Vector3:
	return Vector3(v.x, v.z, -v.y)


## The next Observer is turned to from the present view, over its flOrbitTransitionDuration, fast at first and slowly
## home (its exponent, -7 in nearly all; that it is one of e is ours).
var turned_from := {}
var turned_for := 0.0
const TURN_EXPONENT := -7.0


func turn_on() -> void:
	var now := {}  # (a turn still under way: from where it has come to)
	for key: String in ["camera_offset", "look_at_offset", "fov"]:
		if observer.has(key):
			now[key] = _lens(key, observer[key])
	turned_from = now
	turned_for = 0.0


## The blend of a play Observer field and the wide one's by zoom_z.
func _lens(key: String, fallback: Variant) -> Variant:
	var a: Variant = observer.get(key, fallback)
	if not wide.is_empty() and zoom_z > 0.0:
		a = lerp(a, wide.get(key, a), zoom_z)
	return lerp(turned_from[key], a, 1.0 - exp(TURN_EXPONENT * turned_for / maxf(float(observer.get("orbit_duration", 2.0)), 0.01))) \
			if turned_from.has(key) else a


## Moves the target over the ground: x to the screen's right, y towards the screen's bottom.
func _pan_ground(by: Vector2) -> void:
	var right := Vector3(cos(yaw), 0, -sin(yaw))
	var back := Vector3(sin(yaw), 0, cos(yaw))
	target += right * by.x + back * by.y


## How far from what it looks at the default view shows the ground: its farthest corner, by the play Observer's
## own offsets and lens (1.2 times the default distance without one), whatever the zoom or a turn now.
## INF when a corner sees the sky.
func default_reach(aspect: float) -> float:
	if observer.is_empty():
		return follow_distance * 1.2
	var eye: Vector3 = observer.get("camera_offset", Vector3.ZERO)
	eye += eye.normalized()
	var ahead := (Vector3(observer.get("look_at_offset", Vector3.ZERO)) - eye).normalized()
	var right := ahead.cross(Vector3(0, 0, 1)).normalized()
	var up := right.cross(ahead)
	var half := tan(float(observer.get("fov", 0.6)) / 2.0)
	var reach := 0.0
	for x: float in [-1.0, 1.0]:
		for y: float in [-1.0, 1.0]:
			var ray := ahead + right * x * half * aspect + up * y * half
			if ray.z > -0.01:
				return INF
			var at := eye - ray * (eye.z / ray.z)
			reach = maxf(reach, Vector2(at.x, at.y).length())
	return reach


func _apply() -> void:
	var d := distance * zoom_scale
	var p := pitch
	var y := yaw + yaw_offset
	var offset := Vector3(cos(p) * sin(y), -sin(p), cos(p) * cos(y)) * d
	var look := target
	if _game_camera():
		var turn := Basis(Vector3.UP, y - ISO_YAW)
		var scale := d / follow_distance if follow_distance > 0.0 else 1.0
		var off := turn * _from_game(_lens("camera_offset", Vector3.ZERO)) * scale
		offset = off + off.normalized()
		look = target + turn * _from_game(_lens("look_at_offset", Vector3.ZERO)) * scale
		fov = rad_to_deg(float(_lens("fov", deg_to_rad(fov))))
		var z_near := float(_lens("z_near", 0.0))
		var z_far := float(_lens("z_far", 0.0))
		if z_near > 0.0 and z_far > z_near:
			near = z_near
			far = z_far
		if far_cap > near and far > far_cap:  # the world's far plane cap (braki2 326), the game's camera only
			far = far_cap
	var jolt := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * shake if shake > 0.0 else Vector3.ZERO
	var right := Vector3(cos(y), 0, -sin(y))
	var ahead := Vector3(-sin(y), 0, -cos(y))
	jolt += right * shake_offset.x + ahead * shake_offset.y + Vector3.UP * shake_offset.z
	global_position = target + offset + jolt
	look_at(look + jolt, Vector3.UP)
	if shake_turn != Vector3.ZERO:
		rotate_object_local(Vector3.BACK, shake_turn.x)
		rotate_object_local(Vector3.RIGHT, shake_turn.y)
		rotate_object_local(Vector3.UP, shake_turn.z)
