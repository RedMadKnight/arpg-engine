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

const ISO_YAW := PI / 4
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
const SEEN_AT := [2.0, 4.0, 6.0]  # heights above the followed one's feet that must be seen (body to head)
const CLOSEST := 0.45      # of the chosen distance: nearer than this, the view rises instead
const STEEPEST := -1.4     # the steepest the view rises to (radians below the horizon)
const RISE_STEP := 0.1
const MARGIN := 2.0        # the camera stays this far in front of what was in the way
const IN_RATE := 10.0      # how fast the view comes in and rises (per second, of what is left)
const OUT_RATE := 2.5      # and goes back
const CHECK_EVERY := 0.1
const FADES_UPRIGHT := 0.5  # main.FADE_UPRIGHT: the parts that fade instead
const RESCAN_EVERY := 3.0  # the meshes in the way are listed again (the world is built in steps)
var shown_distance := -1.0  # the view's distance and pitch as drawn while it keeps the hero in sight
var shown_pitch := 0.0
var want := Vector2(-1.0, 0.0)  # the distance and pitch it moves to
var _check := 0.0
var _rescan := 0.0
var _meshes: Array[MeshInstance3D] = []
var _listed_parts := -1
var _boxes: Array[AABB] = []
var _near: Array[int] = []
var _made := 0
const MAKE_PER_CHECK := 4  # meshes' triangles read per check at most
var _triangles := {}  # Mesh -> its TriangleMesh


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
		if iso:
			_keep_in_sight(delta)
		_apply()
	elif shown_distance >= 0.0:
		shown_distance = -1.0
		_apply()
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
	var d := (shown_distance if shown_distance >= 0.0 else distance) * zoom_scale
	var p := shown_pitch if shown_distance >= 0.0 else pitch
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


func _keep_in_sight(delta: float) -> void:
	if shown_distance < 0.0:
		shown_distance = distance
		shown_pitch = pitch
		want = Vector2(distance, pitch)
	_rescan -= delta
	var root := follow.get_parent()
	var parts := root.get_child_count() if root != null else 0
	if _rescan <= 0.0 or parts != _listed_parts:  # a world built in steps: listed again as it grows
		_rescan = RESCAN_EVERY
		_listed_parts = parts
		_list_meshes()
	_check -= delta
	if _check <= 0.0:
		_check = CHECK_EVERY
		_made = 0
		want = _clear_view()
	var coming := want.x < shown_distance or want.y < shown_pitch
	var k := 1.0 - exp(-delta * (IN_RATE if coming else OUT_RATE))
	shown_distance = lerpf(shown_distance, want.x, k)
	shown_pitch = lerpf(shown_pitch, want.y, k)


## The distance and pitch that see the head: the chosen ones when clear; else nearer, down to CLOSEST
## of the chosen distance; else risen step by step (each tried at the chosen distance, then nearer).
func _clear_view() -> Vector2:
	var p := pitch
	var around := AABB(follow.global_position, Vector3.ZERO).grow(distance + 2.0)
	_near.clear()  # the world's meshes within the view's reach, for this check
	for i in _meshes.size():
		if _boxes[i].intersects(around) and is_instance_valid(_meshes[i]):
			_near.append(i)
	while true:
		var free := distance
		for h: float in SEEN_AT:
			free = minf(free, _free_length(follow.global_position + Vector3.UP * h, p, distance))
		if free >= distance:
			return Vector2(distance, p)
		if free - MARGIN >= distance * CLOSEST:
			return Vector2(free - MARGIN, p)
		if p <= STEEPEST:
			return Vector2(maxf(free - MARGIN, distance * 0.2), p)
		p = maxf(p - RISE_STEP, STEEPEST)
	return Vector2(distance, pitch)


## How far from the head towards the camera (at pitch `p`) the view is clear, up to `reach`.
func _free_length(head: Vector3, p: float, reach: float) -> float:
	var dir := Vector3(cos(p) * sin(yaw), -sin(p), cos(p) * cos(yaw))
	var end := head + dir * reach
	var span := AABB(head, Vector3.ZERO).expand(end).grow(0.5)
	var nearest := reach
	for i: int in _near:
		if not _boxes[i].intersects(span):
			continue
		var mi := _meshes[i]
		if not mi.is_visible_in_tree():
			continue
		var b := _boxes[i]
		if mi.has_meta("fades") and b.size.y >= FADES_UPRIGHT * minf(b.size.x, b.size.z) and b.end.y >= follow.global_position.y + 4.0:
			continue  # a wall or pillar that turns see-through (main _fade_between): no need to come in
		var tm: TriangleMesh = _triangles.get(mi.mesh)
		if tm == null:
			if _made >= MAKE_PER_CHECK:
				continue  # read on a later check: no stall when many come into view at once
			_made += 1
			tm = mi.mesh.generate_triangle_mesh()
			_triangles[mi.mesh] = tm
		if tm == null:
			continue
		var to_local := mi.global_transform.affine_inverse()
		var hit: Dictionary = tm.intersect_segment(to_local * head, to_local * end)
		if not hit.is_empty():
			nearest = minf(nearest, head.distance_to(mi.global_transform * (hit["position"] as Vector3)))
	return nearest


## The world's meshes that can stand in the view: all under the followed one's parent but its own,
## the creatures' (meta "creature"), skinned ones and the tiny.
func _list_meshes() -> void:
	_meshes.clear()
	_boxes.clear()
	var root := follow.get_parent() as Node
	if root == null:
		return
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n == follow or n.get_meta("creature", false):
			continue
		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			if mi.mesh != null and mi.skin == null and mi.get_aabb().size.length() > 3.0:
				_meshes.append(mi)
				_boxes.append(mi.global_transform * mi.get_aabb())  # the world stands still
		stack.append_array(n.get_children())
