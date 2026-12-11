## The minimap: a square at the top right, turned as the camera looks, Tab shows and hides it.
## From the game's data: the ground is the scenes' navigation (the walk map, a pixel a square, its
## edges drawn brighter), revealed as the hero explores it (kept with the hero per world); the icons
## are the actors' own Minimap Icon (actor tag 0x70000: Marker_DungeonEntrance, Marker_Vendor,
## Marker_Healer, ...) once their place is explored, and the world's minimap markers (MARKERTYPE_MINIMAP,
## 28) while their Quest Range holds: their Minimap Icon (marker tag 0x86000, else the quest destination
## MapIconMarkerDestination), within Minimap Max Visible Range, shown at the edge when farther off
## unless Minimap Disable Arrow, at once unless Minimap Initially Visible is off and Minimap Hide Until
## Explored on. Ours: the size and reach, the reveal radius, the colours, the hero's arrow, the foes'
## red dots and the waypoints' rings. The arrow keys move the view (while the camera follows the
## hero: otherwise they move the camera); the button at its corner, or a new world, centres it again.
extends Control

const SIZE := 200.0          # pixels
const REACH := 70.0          # game units from the centre to an edge
const REVEAL := 40.0         # game units around the hero explored
const REFRESH := 0.1         # seconds between redraws
const TILE := 64             # squares a side of a tile of the ground image
const FILL := Color(0.36, 0.31, 0.22, 0.8)
const EDGE := Color(0.88, 0.8, 0.6, 0.95)
const BACK := Color(0.04, 0.03, 0.02, 0.8)
const HERO := Color(1, 1, 1)
const FOE := Color(0.95, 0.2, 0.15)
const WAYPOINT := Color(0.3, 0.95, 0.95)
const PAN_SPEED := 90.0      # game units a second (ours)
const PAN_MOST := 2000.0     # game units from the hero (ours)
const ICON := 18.0           # pixels
const DESTINATION := "Textures\\MapIconMarkerDestination.tex"
const TAG_ACTOR_ICON := 0x70000
const TAG_MARK_ICON := 0x86000
const TAG_MARK_VISIBLE := 0x86002
const TAG_MARK_NO_ARROW := 0x86003
const TAG_MARK_MAX := 0x86004
const TAG_MARK_HIDE := 0x86006

var main: Node = null
var walk_of: Object = null      # the walk map the tiles belong to
var world := ""
var tiles := {}                 # Vector2i tile -> {"seen": PackedByteArray, "img": Image, "tex": ImageTexture}
var revealed_at := Vector2(INF, INF)
var icons := {}                 # texture name -> ImageTexture or null
var actor_icons := {}           # actor -> texture name ("" when none)
var wait := 0.0
var pan := Vector2.ZERO         # the view's centre from the hero, game units
var right := Vector2.RIGHT      # the map's right and up in game space, as last drawn
var up := Vector2.UP
var centre_button: Button = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	offset_left = -SIZE - 12.0
	offset_right = -12.0
	offset_top = 48.0
	offset_bottom = 48.0 + SIZE
	centre_button = Button.new()
	centre_button.text = "⌖"
	centre_button.tooltip_text = "Centre the map on the hero"
	centre_button.focus_mode = Control.FOCUS_NONE
	centre_button.position = Vector2(4, 4)
	centre_button.custom_minimum_size = Vector2(26, 26)
	centre_button.add_theme_font_size_override("font_size", 18)
	centre_button.visible = false
	centre_button.pressed.connect(recentre)
	add_child(centre_button)


func recentre() -> void:
	pan = Vector2.ZERO
	centre_button.visible = false
	queue_redraw()


func _process(delta: float) -> void:
	if visible and main != null and _keys_free():
		var move := Vector2(
				float(Input.is_physical_key_pressed(KEY_RIGHT)) - float(Input.is_physical_key_pressed(KEY_LEFT)),
				float(Input.is_physical_key_pressed(KEY_UP)) - float(Input.is_physical_key_pressed(KEY_DOWN)))
		if move != Vector2.ZERO:
			pan = (pan + (right * move.x + up * move.y) * PAN_SPEED * delta).limit_length(PAN_MOST)
			centre_button.visible = true
			wait = 0.0
	wait -= delta
	if wait > 0.0:
		return
	wait = REFRESH
	if main != null:
		_explore()  # explored also while the map is hidden
	if visible:
		queue_redraw()


# --- the ground, explored ---

## A new world: the tiles it was explored by, from the hero's save.
## The arrow keys are the map's while the camera follows the hero and no text field is being typed in.
func _keys_free() -> bool:
	var camera: Variant = main.get("camera")
	if camera == null or not bool(camera.get("following")):
		return false
	return not (get_viewport().gui_get_focus_owner() is LineEdit or get_viewport().gui_get_focus_owner() is TextEdit)


func _new_world(walk: Object) -> void:
	walk_of = walk
	recentre()
	world = String(main.current_hero.get("world", ""))
	tiles = {}
	revealed_at = Vector2(INF, INF)
	var kept: Dictionary = (main.current_hero.get("explored", {}) as Dictionary).get(world, {})
	for key: String in kept:
		var xy := key.split(",")
		var raw := Marshalls.base64_to_raw(String(kept[key]))
		var seen := raw.decompress(TILE * TILE, FileAccess.COMPRESSION_DEFLATE)
		if xy.size() == 2 and seen.size() == TILE * TILE:
			var tk := Vector2i(int(xy[0]), int(xy[1]))
			var tile := _tile(tk)
			tile["seen"] = seen
			for i in seen.size():
				if seen[i] != 0:
					_paint(tile, tk, i % TILE, i / TILE)
			(tile["tex"] as ImageTexture).update(tile["img"])


## The squares explored, kept with the hero (main.gd _save_hero).
func store() -> void:
	if main == null or world.is_empty() or tiles.is_empty():
		return
	var out := {}
	for tk: Vector2i in tiles:
		var seen: PackedByteArray = tiles[tk]["seen"]
		out["%d,%d" % [tk.x, tk.y]] = Marshalls.raw_to_base64(seen.compress(FileAccess.COMPRESSION_DEFLATE))
	if not main.current_hero.has("explored"):
		main.current_hero["explored"] = {}
	main.current_hero["explored"][world] = out


func _tile(tk: Vector2i) -> Dictionary:
	if not tiles.has(tk):
		var seen := PackedByteArray()
		seen.resize(TILE * TILE)
		var img := Image.create(TILE, TILE, false, Image.FORMAT_RGBA8)
		tiles[tk] = {"seen": seen, "img": img, "tex": ImageTexture.create_from_image(img)}
	return tiles[tk]


## A walkable square's pixel: brighter where the walkable ground ends.
func _paint(tile: Dictionary, tk: Vector2i, x: int, y: int) -> void:
	var sq := tk * TILE + Vector2i(x, y)
	var edge := false
	for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		if not walk_of.call("is_open", sq + d):
			edge = true
			break
	(tile["img"] as Image).set_pixel(x, y, EDGE if edge else FILL)


func _explore() -> void:
	var walker: Node3D = main.get("walker")
	var walk: Object = main.get("walk_map")
	if walker == null or not is_instance_valid(walker) or walk == null:
		return
	if walk != walk_of:
		_new_world(walk)
	var at := Vector2(walker.position.x, walker.position.y)
	if at.distance_to(revealed_at) < 2.0:
		return
	revealed_at = at
	var square := float(walk.get("square"))
	var c: Vector2i = walk.call("cell_of", walker.position)
	var r := int(ceil(REVEAL / square))
	var dirty := {}
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			if dx * dx + dy * dy > r * r:
				continue
			var sq := c + Vector2i(dx, dy)
			if not walk.call("is_open", sq):
				continue
			var tk := Vector2i(floori(float(sq.x) / TILE), floori(float(sq.y) / TILE))
			var tile := _tile(tk)
			var i := (sq.x - tk.x * TILE) + (sq.y - tk.y * TILE) * TILE
			if tile["seen"][i] != 0:
				continue
			tile["seen"][i] = 1
			_paint(tile, tk, sq.x - tk.x * TILE, sq.y - tk.y * TILE)
			dirty[tk] = true
	for tk: Vector2i in dirty:
		(tiles[tk]["tex"] as ImageTexture).update(tiles[tk]["img"])


## Whether the hero has seen the place `p` (or a square or two beside it: an icon's spot is often
## not walkable itself).
func _explored(p: Vector3) -> bool:
	if walk_of == null:
		return false
	var sq: Vector2i = walk_of.call("cell_of", p)
	for d: Vector2i in [Vector2i.ZERO, Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
			Vector2i(2, 0), Vector2i(-2, 0), Vector2i(0, 2), Vector2i(0, -2)]:
		var s := sq + d
		var tk := Vector2i(floori(float(s.x) / TILE), floori(float(s.y) / TILE))
		if tiles.has(tk) and tiles[tk]["seen"][(s.x - tk.x * TILE) + (s.y - tk.y * TILE) * TILE] != 0:
			return true
	return false


# --- icons ---

func _icon(name: String) -> Texture2D:
	if name.is_empty():
		return null
	if not icons.has(name):
		var g: Object = main.call("_native_game")
		var image: Image = g.call("texture", name) if g != null and g.call("has", name) else null
		icons[name] = ImageTexture.create_from_image(image) if image != null else null
	return icons[name]


func _actor_icon(actor: String) -> String:
	if not actor_icons.has(actor):
		var name := ""
		var g: Object = main.call("_native_game")
		if g != null and not actor.is_empty() and g.call("has", actor):
			var tags: Dictionary = (g.call("actor_info", actor) as Dictionary).get("sno_tags", {})
			if tags.has(TAG_ACTOR_ICON):
				var n := String(g.call("sno_name", 44, int(tags[TAG_ACTOR_ICON])))
				if not n.is_empty():
					name = "Textures\\" + n + ".tex"
		actor_icons[actor] = name
	return actor_icons[actor]


func _range_holds(m: Dictionary) -> bool:
	var q: Variant = main.get("quests")
	return q == null or q.call("range_active", String(m.get("quest_range", "")))


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BACK)
	if main == null:
		return
	var walker: Node3D = main.get("walker")
	var walk: Object = main.get("walk_map")
	var camera := get_viewport().get_camera_3d()
	if walker == null or not is_instance_valid(walker) or walk == null or camera == null or walk != walk_of:
		return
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
	right = Vector2(r3.x, r3.y).normalized()
	up = Vector2(f3.x, f3.y).normalized()
	var k := (SIZE * 0.5) / REACH  # pixels a game unit
	var centre := size * 0.5
	var hero := Vector2(walker.position.x, walker.position.y)
	var view := hero + pan
	var to_map := func(p: Vector2) -> Vector2:
		var d := p - view
		return centre + Vector2(d.dot(right), -d.dot(up)) * k
	var square := float(walk.get("square"))
	var x_axis := Vector2(right.x, -up.x) * k * square
	var y_axis := Vector2(right.y, -up.y) * k * square
	var here := view / square
	for tk: Vector2i in tiles:
		var mid := (Vector2(tk) + Vector2(0.5, 0.5)) * TILE
		if mid.distance_to(here) > REACH * 1.5 / square + TILE:
			continue
		var origin: Vector2 = to_map.call(Vector2(tk * TILE) * square)
		draw_set_transform_matrix(Transform2D(x_axis, y_axis, origin))
		draw_texture(tiles[tk]["tex"], Vector2.ZERO)
	draw_set_transform_matrix(Transform2D.IDENTITY)
	var reach := SIZE * 0.5 - ICON * 0.5
	var inside := func(p: Vector2) -> bool:
		return absf(p.x - centre.x) <= reach and absf(p.y - centre.y) <= reach
	# the actors' own icons, once their place is explored
	for e: Dictionary in main.get("script_entries"):
		var m: Dictionary = e["m"]
		var piece: Variant = e.get("piece")
		if piece != null and (not is_instance_valid(piece) or not (piece as Node3D).visible):
			continue
		var name := _actor_icon(String(m.get("actor", "")))
		if name.is_empty() or not _range_holds(m):
			continue
		var at: Vector3 = (piece as Node3D).position if piece != null else m["position"]
		var p: Vector2 = to_map.call(Vector2(at.x, at.y))
		if inside.call(p) and _explored(at):
			_draw_icon(_icon(name), p)
	# the world's minimap markers while their quest range holds
	var g: Object = main.call("_native_game")
	for m: Dictionary in main.get("map_marks"):
		var tags: Dictionary = m.get("tags", {})
		if not _range_holds(m):
			continue
		var at: Vector3 = m["position"]
		var most := float(tags.get(TAG_MARK_MAX, 0.0))
		if most > 0.0 and most < 100000.0 and Vector2(at.x, at.y).distance_to(hero) > most:
			continue
		if int(tags.get(TAG_MARK_VISIBLE, 1)) == 0 and int(tags.get(TAG_MARK_HIDE, 0)) != 0 and not _explored(at):
			continue
		var name := String(g.call("sno_name", 44, int(tags[TAG_MARK_ICON]))) if g != null and tags.has(TAG_MARK_ICON) else ""
		var p: Vector2 = to_map.call(Vector2(at.x, at.y))
		if not inside.call(p):
			if int(tags.get(TAG_MARK_NO_ARROW, 0)) != 0:
				continue
			var d := p - centre
			p = centre + d * (reach / maxf(absf(d.x), absf(d.y)))  # at the edge, toward it
		_draw_icon(_icon("Textures\\" + name + ".tex" if not name.is_empty() else DESTINATION), p)
	var waypoints: Dictionary = main.get("here_waypoints")
	for area: Variant in waypoints:
		var at: Vector3 = waypoints[area]
		var p: Vector2 = to_map.call(Vector2(at.x, at.y))
		if inside.call(p) and _explored(at):
			draw_arc(p, 5.0, 0.0, TAU, 16, WAYPOINT, 2.0)
	var specs: Dictionary = main.get("monster_specs")
	for w: Dictionary in main.get("wanderers"):
		var piece: Node3D = w["piece"]
		if not is_instance_valid(piece) or not piece.visible or piece.get_meta("dead", false):
			continue
		var spec: Variant = specs.get(piece.get_meta("actor", ""))
		if not (spec is Array and bool(spec[0])):
			continue
		var p: Vector2 = to_map.call(Vector2(piece.position.x, piece.position.y))
		if inside.call(p):
			var rank := String(main.call("_rank", piece))
			if rank.is_empty():
				draw_circle(p, 2.5, FOE)
			else:  # an elite, a unique or a boss: bigger, in its rank's colour
				draw_circle(p, 4.0, Color.BLACK)
				draw_circle(p, 3.2, main.ElitesLib.COLOURS[rank])
	# the hero: an arrow the way it faces (the model's +x forward); at the edge when the view is moved off
	var face := Vector2(walker.basis.x.x, walker.basis.x.y).normalized()
	var f := Vector2(face.dot(right), -face.dot(up))
	var side := Vector2(-f.y, f.x)
	var h: Vector2 = to_map.call(hero)
	if not inside.call(h):
		var d := h - centre
		h = centre + d * (reach / maxf(absf(d.x), absf(d.y)))
	draw_colored_polygon(PackedVector2Array([h + f * 7.0, h - f * 4.0 + side * 4.5,
			h - f * 2.0, h - f * 4.0 - side * 4.5]), HERO)
	draw_rect(Rect2(Vector2.ZERO, size), Color(1, 1, 1, 0.25), false, 1.0)


func _draw_icon(icon: Texture2D, p: Vector2) -> void:
	if icon == null:
		draw_circle(p, 3.0, Color(1, 0.85, 0.3))
		return
	draw_texture_rect(icon, Rect2(p - Vector2(ICON, ICON) * 0.5, Vector2(ICON, ICON)), false)
