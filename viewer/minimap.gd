## The minimap: a square at the top right with the walkable ground around the hero (the world's walk
## map, one pixel a square, drawn once per world), turned as the camera looks, and on it the hero (an
## arrow the way it faces), the living foes, the ways out and the waypoints. Tab shows and hides it.
## All of it ours: the game's own map (its scenes' map images and the explored areas) is not read.
extends Control

const SIZE := 200.0          # pixels
const REACH := 70.0          # game units from the centre to an edge
const REFRESH := 0.1         # seconds between redraws
const GROUND := Color(0.62, 0.58, 0.48, 0.9)
const BACK := Color(0.04, 0.03, 0.02, 0.8)
const HERO := Color(1, 1, 1)
const FOE := Color(0.95, 0.2, 0.15)
const WAY := Color(0.35, 0.6, 1.0)
const WAYPOINT := Color(0.3, 0.95, 0.95)

var main: Node = null
var ground: ImageTexture = null
var ground_of: Object = null   # the walk map the image was made from
var low := Vector2i.ZERO       # the square at the image's first pixel
var wait := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	offset_left = -SIZE - 12.0
	offset_right = -12.0
	offset_top = 48.0
	offset_bottom = 48.0 + SIZE


func _process(delta: float) -> void:
	wait -= delta
	if wait > 0.0:
		return
	wait = REFRESH
	queue_redraw()


## The walk map as an image: a pixel for each walkable square.
func _make_ground(walk: Object) -> void:
	ground_of = walk
	ground = null
	var heights: Dictionary = walk.get("heights")
	if heights.is_empty():
		return
	var lo := Vector2i(1 << 30, 1 << 30)
	var hi := -lo
	for key: Vector2i in heights:
		lo = Vector2i(mini(lo.x, key.x), mini(lo.y, key.y))
		hi = Vector2i(maxi(hi.x, key.x), maxi(hi.y, key.y))
	var size := hi - lo + Vector2i.ONE
	if size.x > 8192 or size.y > 8192:
		return
	var image := Image.create(size.x, size.y, false, Image.FORMAT_RGBA8)
	for key: Vector2i in heights:
		image.set_pixelv(key - lo, GROUND)
	low = lo
	ground = ImageTexture.create_from_image(image)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BACK)
	if main == null:
		return
	var walker: Node3D = main.get("walker")
	var walk: Object = main.get("walk_map")
	var camera := get_viewport().get_camera_3d()
	if walker == null or not is_instance_valid(walker) or walk == null or camera == null:
		return
	if walk != ground_of:
		_make_ground(walk)
	# the camera's right and its forward along the ground, in game space (the world root is turned
	# from the view's axes): the map's right and up
	var b := camera.global_transform.basis
	var space := Basis.IDENTITY
	var parent := walker.get_parent() as Node3D
	if parent != null:
		space = parent.global_transform.basis.inverse()
	var r3 := space * b.x
	var f3 := space * -b.z
	if Vector2(f3.x, f3.y).length() < 0.01:
		f3 = space * b.y
	var right := Vector2(r3.x, r3.y).normalized()
	var up := Vector2(f3.x, f3.y).normalized()
	var k := (SIZE * 0.5) / REACH  # pixels a game unit
	var centre := size * 0.5
	var hero := Vector2(walker.position.x, walker.position.y)
	var to_map := func(p: Vector2) -> Vector2:
		var d := p - hero
		return centre + Vector2(d.dot(right), -d.dot(up)) * k
	if ground != null:
		var square := float(walk.get("square"))
		# image pixel q -> world (q + low + 0.5) * square -> the map
		var x_axis := Vector2(right.x, -up.x) * k * square
		var y_axis := Vector2(right.y, -up.y) * k * square
		var origin: Vector2 = to_map.call((Vector2(low) + Vector2(0.5, 0.5)) * square) - (x_axis + y_axis) * 0.5
		draw_set_transform_matrix(Transform2D(x_axis, y_axis, origin))
		draw_texture(ground, Vector2.ZERO)
		draw_set_transform_matrix(Transform2D.IDENTITY)
	var reach := SIZE * 0.75
	for w: Dictionary in main.get("ways"):
		var at: Vector3 = w["position"]
		var p: Vector2 = to_map.call(Vector2(at.x, at.y))
		if p.distance_to(centre) < reach:
			draw_rect(Rect2(p - Vector2(3, 3), Vector2(6, 6)), WAY)
	var here: Dictionary = main.get("here_waypoints")
	for area: Variant in here:
		var at: Vector3 = here[area]
		var p: Vector2 = to_map.call(Vector2(at.x, at.y))
		if p.distance_to(centre) < reach:
			draw_circle(p, 4.0, WAYPOINT)
	var specs: Dictionary = main.get("monster_specs")
	for w: Dictionary in main.get("wanderers"):
		var piece: Node3D = w["piece"]
		if not is_instance_valid(piece) or not piece.visible or piece.get_meta("dead", false):
			continue
		var spec: Variant = specs.get(piece.get_meta("actor", ""))
		if not (spec is Array and bool(spec[0])):
			continue
		var p: Vector2 = to_map.call(Vector2(piece.position.x, piece.position.y))
		if p.distance_to(centre) < reach:
			draw_circle(p, 2.5, FOE)
	# the hero: an arrow the way it faces (the model's +x forward)
	var face := Vector2(walker.basis.x.x, walker.basis.x.y).normalized()
	var f := Vector2(face.dot(right), -face.dot(up))
	var side := Vector2(-f.y, f.x)
	draw_colored_polygon(PackedVector2Array([centre + f * 7.0, centre - f * 4.0 + side * 4.5,
			centre - f * 2.0, centre - f * 4.0 - side * 4.5]), HERO)
	draw_rect(Rect2(Vector2.ZERO, size), Color(1, 1, 1, 0.25), false, 1.0)
