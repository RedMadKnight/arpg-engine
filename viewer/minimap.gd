## The minimap: a square at the top right, turned as the camera looks, Tab shows and hides it.
## From the game's data: the ground is the scenes' navigation (the walk map, a pixel a square, its
## edges drawn brighter), revealed as the hero explores it (kept with the hero per world); the icons
## are the actors' own Minimap Icon (actor tag 0x70000: Marker_DungeonEntrance, Marker_Vendor,
## Marker_Healer, ...) once their place is explored, and the world's minimap markers (MARKERTYPE_MINIMAP,
## 28) while their Quest Range holds: their Minimap Icon (marker tag 0x86000, else the quest destination
## MapIconMarkerDestination), within Minimap Max Visible Range, shown at the edge when farther off
## unless Minimap Disable Arrow, at once unless Minimap Initially Visible is off and Minimap Hide Until
## Explored on. Ours: the size and reach, the reveal radius, the colours, the hero's arrow, the foes'
## red dots (only those near the hero) and the waypoints' rings. The arrow keys move the view (while the camera follows the
## hero: otherwise they move the camera); the button at its corner, or a new world, centres it again.
## The scripts' Minimap calls (by a marker's name or an actor): a marker shown or hidden whatever its
## quest range (MinimapActivateMarker, Deactivate), its arrow at the edge on or off, an actor's icon
## (MinimapSetIcon: Textures\<name>.tex; an actor activated without one gets the destination icon),
## and pings: a ring that swells and fades at an actor, PING_TIME seconds unless the script gives them
## (MinimapAddPing) or removes them (MinimapAddActorPing, RemoveActorPing). Ours: the ring's look and
## time. A new world clears them all.
extends Control

const SIZE := 200.0          # pixels
const REACH := 70.0          # game units from the centre to an edge
const REVEAL := 40.0         # game units around the hero explored, without the globals (theirs: 65)
const FOE_SEEN := 60.0       # foes this near the hero show as dots, not the whole level's (ours)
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
const WAY_ON := "Textures\\Marker_DungeonExit.tex"        # a way on (ours: the game's own icons)
const WAY_BACK := "Textures\\Marker_DungeonEntrance.tex"  # a way back
const QUEST_MONSTER := "Textures\\Marker_Hostile.tex"  # an actor the quest points to (main.gd quest_actor)
const QUEST_GIZMO := "Textures\\MarkerQuestDot.tex"
const QUEST_SEEN := 160.0  # game units from the hero (ours: the game's as far as the player's machine is told of it)
const WAYS_POINTED := 3  # a world with no more ways than this points to them from the map's edge
const TAG_ACTOR_ICON := 0x70000
const TAG_MARK_ICON := 0x86000
const TAG_MARK_VISIBLE := 0x86002
const TAG_MARK_NO_ARROW := 0x86003
const TAG_MARK_MAX := 0x86004
const TAG_MARK_HIDE := 0x86006
const TAG_MARK_NAME := 0x86001   # a label's hash in Minimap.stl (0, -1: none)
const TAG_MARK_MIN := 0x86005
const TAG_MARK_FOUND := 0x86008  # the hero this near has found it, explored or not
const PING := Color(1.0, 0.85, 0.3)
const PING_TIME := 6.0       # seconds (ours)
const PING_FOREVER := 3600.0
const BIG_REACH := 250.0     # the map window: game units from the centre to the nearer edge (ours)
const BIG_MOST := 2000.0     # its zoom's limits (ours)
const BIG_LEAST := 60.0

var main: Node = null
var quest_actors: Array = []    # the actors registered; dropped when no longer so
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
var reach_units := REACH       # game units from the centre to the nearer edge, as drawn now
var big_reach := BIG_REACH
var home: Node = null           # where the minimap stands while the map window has it
var small_home: Control = null  # the game's minimap frame's place for it (main.gd), else ours
var was_shown := true
var marks_on := {}              # a world marker's hash -> shown (true) or hidden (false) by a script
var arrows_on := {}             # a world marker's hash -> its arrow at the edge on or off
var sought: Array = []          # what the bounties ping (objectives.gd): actors and places
var pings := []                 # [{"what": Node3D or Vector3, "until": seconds}]
var icon_entries: Array = []    # the world's script entries that may show an icon (_icon_entries)
var icon_list: Variant = null   # the entries list they were taken from
var icons_stale := true
var mark_names := {}            # the language and a name's hash -> the text
var map_font: Font = null


## A script's MinimapActivateMarker / Deactivate on a world minimap marker named `name`.
func set_mark(name: String, on: bool) -> void:
	for h in _hashes(name):
		marks_on[h] = on


func set_arrow(name: String, on: bool) -> void:
	for h in _hashes(name):
		arrows_on[h] = on


## A marker's hash (Marker.dwHash, signed) is its name's hash33, as scripting.gd matches names.
static func _hashes(name: String) -> Array:
	var out := []
	for text: String in [name.to_lower(), name]:
		var v := 0
		for b in text.to_ascii_buffer():
			v = (v * 33 + (b - 256 if b >= 0x80 else b)) & 0xFFFFFFFF
		out.append(v - 0x100000000 if v >= 0x80000000 else v)
	return out


## A ring at `what` (an actor's node or a place in the game's space) for `seconds`; its index.
func ping(what: Variant, seconds: float) -> void:
	pings.append({"what": what, "until": Time.get_ticks_msec() / 1000.0 + seconds})


func unping(what: Variant) -> void:
	pings = pings.filter(func(p: Dictionary) -> bool:
		return typeof(p["what"]) != TYPE_OBJECT or is_instance_valid(p["what"]) and p["what"] != what)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	_place_small()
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


func _place_small() -> void:
	if small_home != null:
		if get_parent() != small_home:
			reparent(small_home, false)
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		return
	set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	offset_left = -SIZE - 12.0
	offset_right = -12.0
	offset_top = 48.0
	offset_bottom = 48.0 + SIZE


## In the game's frame (main.gd): drawn in `region`, under the frame.
func set_small_home(region: Control) -> void:
	small_home = region
	if home == null:
		_place_small()
		queue_redraw()


## The map window (main.gd): the same map, in `region`, farther; and back.
func show_big(region: Control, on: bool) -> void:
	if on and home == null:
		home = get_parent()
		was_shown = visible
		reparent(region, false)
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		reach_units = big_reach
		visible = true
	elif not on and home != null:
		if small_home == null:
			reparent(home, false)
		home = null
		_place_small()
		reach_units = REACH
		visible = was_shown
	recentre()


## The map window's zoom: `by` times as far.
func zoom(by: float) -> void:
	if home == null:
		return
	big_reach = clampf(big_reach * by, BIG_LEAST, BIG_MOST)
	reach_units = big_reach
	queue_redraw()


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
	marks_on.clear()
	arrows_on.clear()
	pings.clear()
	sought = []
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
	var r := int(ceil((main.call("global_value", "minimap_reveal_radius", REVEAL) if main != null else REVEAL) / square))
	var dirty := {}
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			if dx * dx + dy * dy > r * r:
				continue
			var sq := c + Vector2i(dx, dy)
			var tk := Vector2i(floori(float(sq.x) / TILE), floori(float(sq.y) / TILE))
			var i := (sq.x - tk.x * TILE) + (sq.y - tk.y * TILE) * TILE
			if tiles.has(tk) and tiles[tk]["seen"][i] != 0 or not walk.call("is_open", sq):
				continue  # (seen first: most are, a few steps on)
			var tile := _tile(tk)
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


## Whether a way leads back: to the world the hero came from, else to a level numbered lower than
## this one's (a1trDun_Level04 back to Level03).
func _way_back(w: Dictionary) -> bool:
	var hero: Dictionary = main.get("current_hero")
	var worlds: Array = w["worlds"]
	if worlds.has(String(hero.get("came_from", ""))):
		return true
	var here := _level_number(String(hero.get("world", "")))
	for x: String in worlds:
		var n := _level_number(x)
		if here >= 0 and n >= 0 and n < here:
			return true
	return false


static func _level_number(world: String) -> int:
	var re := RegEx.create_from_string("(?i)level_?(\\d+)")
	var m := re.search(world.get_file())
	return int(m.get_string(1)) if m != null else -1


## How an actor's icon is shown (its actor tags, group Actor Minimap): the icon (another in Adventure Mode, and
## one once it is used up), whether it is on without a script, the quest range it is shown in, whether only an
## explored place shows it, how near the hero must come to find it, from how near and how far it is shown, and
## whether an arrow at the edge leads to it.
const TAG_ACTOR_ACTIVE := 0x70001
const TAG_ACTOR_NO_ARROW := 0x70002
const TAG_ACTOR_FOW := 0x70003
const TAG_ACTOR_MAX := 0x70004
const TAG_ACTOR_MIN := 0x70005
const TAG_ACTOR_RANGE := 0x70006
const TAG_ACTOR_FOUND := 0x70008
const TAG_ACTOR_OPEN_WORLD := 0x7000B
const TAG_ACTOR_USED := 0x7000C
const NO_ICON := "Textures\\Marker_Invisible.tex"
var actor_rules := {}  # actor -> its rules


func _rules(actor: String) -> Dictionary:
	if actor_rules.has(actor):
		return actor_rules[actor]
	var g: Object = main.call("_native_game")
	if g == null or actor.is_empty() or not g.call("has", actor):
		return {}
	var info: Dictionary = g.call("actor_info", actor)
	var tags: Dictionary = info.get("tags", {})
	var snos: Dictionary = info.get("sno_tags", {})
	var texture := func(tag: int) -> String:
		var n := String(g.call("sno_name", 44, int(snos[tag]))) if int(snos.get(tag, -1)) > 0 else ""
		return "Textures\\" + n + ".tex" if not n.is_empty() else ""
	var held := String(g.call("sno_name", 58, int(snos[TAG_ACTOR_RANGE]))) if int(snos.get(TAG_ACTOR_RANGE, -1)) > 0 else ""
	actor_rules[actor] = {"open": texture.call(TAG_ACTOR_OPEN_WORLD), "used": texture.call(TAG_ACTOR_USED),
			"active": int(tags.get(TAG_ACTOR_ACTIVE, 0)) != 0, "arrow": int(tags.get(TAG_ACTOR_NO_ARROW, 1)) == 0,
			"fow": int(tags.get(TAG_ACTOR_FOW, 1)) != 0, "max": float(tags.get(TAG_ACTOR_MAX, 0.0)),
			"min": float(tags.get(TAG_ACTOR_MIN, 0.0)), "found": float(tags.get(TAG_ACTOR_FOUND, 0.0)),
			"range": "QuestRange\\" + held + ".qsr" if not held.is_empty() else ""}
	return actor_rules[actor]


## An actor's rules where a marker puts it: what the marker's own tags say (group Marker Info) goes before them.
func _rules_at(m: Dictionary) -> Dictionary:
	var rules := _rules(String(m.get("actor", "")))
	var tags: Dictionary = m.get("tags", {})
	if rules.is_empty() or not (tags.has(TAG_MARK_ICON) or tags.has(TAG_MARK_VISIBLE) or tags.has(TAG_MARK_MAX) \
			or tags.has(TAG_MARK_HIDE) or tags.has(TAG_MARK_FOUND) or tags.has(TAG_MARK_MIN) or tags.has(TAG_MARK_NO_ARROW)):
		return rules
	if not m.has("map_rules"):
		var own := rules.duplicate()
		var g: Object = main.call("_native_game")
		var icon := String(g.call("sno_name", 44, int(tags[TAG_MARK_ICON]))) if tags.has(TAG_MARK_ICON) and int(tags[TAG_MARK_ICON]) > 0 else ""
		if not icon.is_empty():
			own["icon"] = "Textures\\" + icon + ".tex"
		for pair: Array in [["max", TAG_MARK_MAX], ["min", TAG_MARK_MIN], ["found", TAG_MARK_FOUND]]:
			if tags.has(pair[1]):
				own[pair[0]] = float(tags[pair[1]])
		if tags.has(TAG_MARK_VISIBLE):
			own["active"] = int(tags[TAG_MARK_VISIBLE]) != 0
		if tags.has(TAG_MARK_HIDE):
			own["fow"] = int(tags[TAG_MARK_HIDE]) != 0
		if tags.has(TAG_MARK_NO_ARROW):
			own["arrow"] = int(tags[TAG_MARK_NO_ARROW]) == 0
		m["map_rules"] = own
	return m["map_rules"]


## An actor's icon now ("" none): the used one once it is used up, its marker's `own`, Adventure Mode's own there.
func _icon_now(actor: String, piece: Variant, own := "") -> String:
	var rules := _rules(actor)
	if rules.is_empty():
		return ""
	if not String(rules["used"]).is_empty() and piece != null and (bool(main.call("_spent", piece)) \
			or main.get("shrines") != null and bool(main.shrines.call("used_up", piece))):
		return rules["used"]
	if not own.is_empty():
		return own
	return String(rules["open"]) if bool(main.adventure_mode) and not String(rules["open"]).is_empty() else _actor_icon(actor)


## The icon shown for an actor `off` game units from the hero ("" none): a script's word first (meta map_on, its
## icon map_icon), else the actor's rules; `ranged`: its marker's quest range holds.
func _icon_shown(actor: String, piece: Variant, off: float, ranged := true, own := {}) -> String:
	var rules := own if not own.is_empty() else _rules(actor)
	var on: Variant = piece.get_meta("map_on") if piece != null and piece.has_meta("map_on") else null
	if on == false or on == null and (rules.is_empty() or not ranged or not bool(rules["active"]) \
			or not _range_holds({"quest_range": rules["range"]})):
		return ""
	if off < float(rules.get("min", 0.0)) or float(rules.get("max", 0.0)) > 0.0 and off > float(rules["max"]):
		return ""
	var name := String(piece.get_meta("map_icon")) if on == true and piece.has_meta("map_icon") else \
			_icon_now(actor, piece, String(rules.get("icon", "")))
	if on == true and (name.is_empty() or name == NO_ICON) and not piece.has_meta("map_icon"):
		name = DESTINATION
	return "" if name == NO_ICON else name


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


## A script gave an actor an icon or took it away: the entries with icons are found again.
func icons_changed() -> void:
	icons_stale = true


## The script entries whose actor has an icon or whose piece a script gave one: the rest (a bog's
## thousands of critters) never show, and going through them all at each redraw cost about 30 ms.
func _icon_entries() -> Array:
	var all: Array = main.get("script_entries")
	if icons_stale or not is_same(all, icon_list):
		icons_stale = false
		icon_list = all
		icon_entries = all.filter(func(e: Dictionary) -> bool:
			var piece: Variant = e.get("piece")
			return (piece != null and is_instance_valid(piece) and (piece as Node3D).has_meta("map_on")) \
					or not _actor_icon(String((e["m"] as Dictionary).get("actor", ""))).is_empty() \
					or ((e["m"] as Dictionary).get("tags", {}) as Dictionary).has(TAG_MARK_ICON) \
					or not String(_rules(String((e["m"] as Dictionary).get("actor", ""))).get("open", "")).is_empty())
	return icon_entries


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
	var k := (minf(size.x, size.y) * 0.5) / reach_units  # pixels a game unit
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
		if mid.distance_to(here) > reach_units * 1.5 * maxf(size.x, size.y) / minf(size.x, size.y) / square + TILE:
			continue
		var origin: Vector2 = to_map.call(Vector2(tk * TILE) * square)
		draw_set_transform_matrix(Transform2D(x_axis, y_axis, origin))
		draw_texture(tiles[tk]["tex"], Vector2.ZERO)
	draw_set_transform_matrix(Transform2D.IDENTITY)
	var edge := size * 0.5 - Vector2(ICON, ICON) * 0.5
	var inside := func(p: Vector2) -> bool:
		return absf(p.x - centre.x) <= edge.x and absf(p.y - centre.y) <= edge.y
	# the actors' own icons, once their place is explored
	var seen := edge.length() / k  # nothing farther from the map's middle is inside it
	for e: Dictionary in _icon_entries():
		var m: Dictionary = e["m"]
		var piece: Variant = e.get("piece")
		if piece != null and (not is_instance_valid(piece) or not (piece as Node3D).visible):
			continue
		if piece != null and (piece as Node3D).get_meta("dead", false) and not (piece as Node3D).has_meta("map_on"):
			continue
		var rules := _rules_at(m)
		var at: Vector3 = (piece as Node3D).position if piece != null else m["position"]
		var off := Vector2(at.x, at.y).distance_to(hero)
		if not bool(rules.get("arrow", false)) and off > float(rules.get("found", 0.0)) \
				and Vector2(at.x, at.y).distance_to(view) > seen:
			continue  # off the map, with no arrow and nothing to find: before the costly rules
		var name := _icon_shown(String(m.get("actor", "")), piece, off, _range_holds(m), rules)
		if name.is_empty():
			continue
		if float(rules.get("found", 0.0)) > 0.0 and off <= float(rules["found"]):
			e["map_found"] = true
		if bool(rules.get("fow", true)) and not e.get("map_found", false) and not _explored(at):
			continue
		var p: Vector2 = to_map.call(Vector2(at.x, at.y))
		if not inside.call(p):
			if not bool(rules.get("arrow", false)):
				continue
			var d := p - centre
			p = centre + d * minf(edge.x / maxf(absf(d.x), 0.001), edge.y / maxf(absf(d.y), 0.001))
		_draw_icon(_icon(name), p)
		_draw_name(m, p)
	quest_actors = quest_actors.filter(func(q: Variant) -> bool: return is_instance_valid(q) and q.has_meta("quest_actor"))
	for q: Node3D in quest_actors:
		if not q.is_visible_in_tree() or Vector2(q.position.x, q.position.y).distance_to(hero) > QUEST_SEEN:
			continue
		var p: Vector2 = to_map.call(Vector2(q.position.x, q.position.y))
		if inside.call(p):
			_draw_icon(_icon(QUEST_MONSTER if q.get_meta("creature", false) else QUEST_GIZMO), p)
		else:  # the ordinary arrow at the edge, toward it
			var d := p - centre
			_draw_icon(_icon(DESTINATION), centre + d * minf(edge.x / maxf(absf(d.x), 0.001), edge.y / maxf(absf(d.y), 0.001)))
	# the world's minimap markers while their quest range holds
	var g: Object = main.call("_native_game")
	for m: Dictionary in main.get("map_marks"):
		var tags: Dictionary = m.get("tags", {})
		var hash := int(m.get("hash", 0))
		var scripted: Variant = marks_on.get(hash)
		if scripted == false or (scripted == null and not _range_holds(m)):
			continue
		var at: Vector3 = m["position"]
		var most := float(tags.get(TAG_MARK_MAX, 0.0))
		var far := Vector2(at.x, at.y).distance_to(hero)
		if far <= float(tags.get(TAG_MARK_FOUND, 0.0)):
			m["map_found"] = true
		if most > 0.0 and most < 100000.0 and far > most or far < float(tags.get(TAG_MARK_MIN, 0.0)):
			continue
		if scripted == null and int(tags.get(TAG_MARK_VISIBLE, 0)) == 0 and int(tags.get(TAG_MARK_HIDE, 0)) != 0 \
				and not m.get("map_found", false) and not _explored(at):
			continue
		var name := String(g.call("sno_name", 44, int(tags[TAG_MARK_ICON]))) if g != null and tags.has(TAG_MARK_ICON) else ""
		var p: Vector2 = to_map.call(Vector2(at.x, at.y))
		if not inside.call(p):
			if not bool(arrows_on.get(hash, int(tags.get(TAG_MARK_NO_ARROW, 0)) == 0)):
				continue
			var d := p - centre
			p = centre + d * minf(edge.x / maxf(absf(d.x), 0.001), edge.y / maxf(absf(d.y), 0.001))  # at the edge, toward it
		_draw_icon(_icon("Textures\\" + name + ".tex" if not name.is_empty() else DESTINATION), p)
		_draw_name(m, p)
	# the ways out of this world: on, back the way the hero came (the world it came from, else a
	# shallower level), always shown; in a dungeon level (WAYS_POINTED or fewer ways: on and back) at
	# the edge toward them when off the map (ours: the game shows a dungeon's stairs once explored)
	var ways: Array = main.get("ways")
	for w: Dictionary in ways:
		var at: Vector3 = w["position"]
		var p: Vector2 = to_map.call(Vector2(at.x, at.y))
		if not inside.call(p):
			if ways.size() > WAYS_POINTED:
				continue
			var d := p - centre
			p = centre + d * minf(edge.x / maxf(absf(d.x), 0.001), edge.y / maxf(absf(d.y), 0.001))
		_draw_icon(_icon(WAY_BACK if _way_back(w) else WAY_ON), p)
	var now := Time.get_ticks_msec() / 1000.0
	pings = pings.filter(func(p: Dictionary) -> bool:
		return now < float(p["until"]) and (typeof(p["what"]) != TYPE_OBJECT or is_instance_valid(p["what"])))
	for pg: Dictionary in pings + sought.map(func(what: Variant) -> Dictionary: return {"what": what}):
		if typeof(pg["what"]) == TYPE_OBJECT and not is_instance_valid(pg["what"]):  # (`is` fails on a freed one)
			continue
		var at: Vector3 = (pg["what"] as Node3D).position if pg["what"] is Node3D else pg["what"]
		var p: Vector2 = to_map.call(Vector2(at.x, at.y))
		if not inside.call(p):
			var d := p - centre
			p = centre + d * minf(edge.x / maxf(absf(d.x), 0.001), edge.y / maxf(absf(d.y), 0.001))
		var phase := fmod(now, 1.0)  # a ring a second, swelling and fading
		draw_arc(p, 6.0 + 10.0 * phase, 0.0, TAU, 24, Color(PING, 1.0 - phase), 2.0)  # around its icon
		draw_arc(p, 6.0, 0.0, TAU, 24, PING, 1.5)
	var waypoints: Dictionary = main.get("here_waypoints")
	for area: Variant in waypoints:
		var at: Vector3 = waypoints[area]
		var p: Vector2 = to_map.call(Vector2(at.x, at.y))
		if inside.call(p) and _explored(at):
			draw_arc(p, 5.0, 0.0, TAU, 16, WAYPOINT, 2.0)
	var specs: Dictionary = main.get("monster_specs")
	for w: Dictionary in main.get("wanderers"):
		var piece: Node3D = w["piece"]
		if not is_instance_valid(piece):
			continue
		var at := piece.position
		if Vector2(at.x, at.y).distance_squared_to(hero) > FOE_SEEN * FOE_SEEN:  # the cheapest test first
			continue
		if not piece.visible or piece.get_meta("dead", false):
			continue
		var spec: Variant = specs.get(piece.get_meta("actor", ""))
		if not (spec is Array and bool(spec[0])):
			continue
		var p: Vector2 = to_map.call(Vector2(piece.position.x, piece.position.y))
		if inside.call(p):
			var actor := String(piece.get_meta("actor", ""))
			var own := _icon_shown(actor, piece, Vector2(at.x, at.y).distance_to(hero))
			if not own.is_empty():  # a treasure goblin, a boss: its own icon
				_draw_icon(_icon(own), p)
				continue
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
		h = centre + d * minf(edge.x / maxf(absf(d.x), 0.001), edge.y / maxf(absf(d.y), 0.001))
	draw_colored_polygon(PackedVector2Array([h + f * 7.0, h - f * 4.0 + side * 4.5,
			h - f * 2.0, h - f * 4.0 - side * 4.5]), HERO)
	draw_rect(Rect2(Vector2.ZERO, size), Color(1, 1, 1, 0.25), false, 1.0)


## The marker's own name beside its icon, in the map window (ours: the game shows it with the pointer on it).
func _draw_name(m: Dictionary, p: Vector2) -> void:
	var its := int((m.get("tags", {}) as Dictionary).get(TAG_MARK_NAME, 0))
	if home == null or its in [0, -1]:
		return
	var key := "%s %d" % [main.get("name_locale"), its]
	if not mark_names.has(key):
		var text := ""
		var g: Object = main.call("_native_game")
		for loc: String in [String(main.get("name_locale")), "enUS"]:
			if g != null and text.is_empty():
				text = String((g.call("string_list", "StringList\\Minimap.stl|" + loc) as Dictionary).get(its & 0xFFFFFFFF, ""))
		mark_names[key] = text
	if String(mark_names[key]).is_empty():
		return
	var font := map_font if map_font != null else get_theme_default_font()
	var at := p + Vector2(ICON * 0.5 + 3.0, 5.0)
	draw_string_outline(font, at, mark_names[key], HORIZONTAL_ALIGNMENT_LEFT, -1, 15, 4, Color(0, 0, 0, 0.85))
	draw_string(font, at, mark_names[key], HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1.0, 0.95, 0.8))


func _draw_icon(icon: Texture2D, p: Vector2) -> void:
	if icon == null:
		draw_circle(p, 3.0, Color(1, 0.85, 0.3))
		return
	draw_texture_rect(icon, Rect2(p - Vector2(ICON, ICON) * 0.5, Vector2(ICON, ICON)), false)
