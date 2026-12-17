class_name WalkMap
extends RefCounted
## The walkable ground of a laid-out world, from each scene's navigation grid (D3Game.scene_navigation):
## every square whose flags have the walk bit, moved by its scene's place and rotation onto one world
## grid of the same square size. A square that any scene marks walkable is walkable (sub-scenes lie
## over their scene); its height is that scene's. Paths are A* over the grid (AStarGrid2D, diagonal
## steps only past open corners). Everything is in the game's space (z up). This merging and the
## path finding are our own; d3sno describes the grids, not how the game moves on them.

const WALK := 1  # navigation flag bit 0 (d3sno navigation.FLAG_NAMES)
const PROJECTILE := 1 << 10  # bit 10, ALLOW_PROJECTILE (d3sno's collision flag names)
const NO_SPAWN := 1 << 6  # bit 6: NoSpawn (no monster population on the square; braki2 129)
const AREA_SLOT_SHIFT := 3  # bits 3 and 4: the square's level area, a slot of its scene's four

var square := 2.5
var heights := {}  # Vector2i world square -> height of its walkable ground
var walls := {}    # Vector2i world square -> true: no scene lets a missile over it or walks it
var astar := AStarGrid2D.new()
var region := Rect2i()
var component := {}  # Vector2i -> the number of its connected walkable area (side by side squares)
var sizes := PackedInt32Array()  # squares per area
var largest := -1  # the biggest area
var blocked := {}  # Vector2i -> how many objects stand on it (a chest, a log, a closed gate)
var native := true  # built by the native module (D3WalkGrid) when it has it; the script's own otherwise
var spawn_slots := {}  # Vector2i -> level area slot (0..3) of a square the population may use (mark_spawnable)


## scenes: [[Transform3D of the scene (game space), scene_navigation dictionary], ...]
func build(scenes: Array) -> void:
	if native and ClassDB.class_exists(&"D3WalkGrid"):  # the same squares and areas, in their order
		var r: Dictionary = ClassDB.instantiate(&"D3WalkGrid").call("build", scenes, square)
		square = float(r["square"])
		heights = r["heights"]
		walls = r["walls"]
		if heights.is_empty():
			return
		region = r["region"]
		component = r["component"]
		sizes = r["sizes"]
		largest = int(r["largest"])
		_fill_astar()
		return
	heights.clear()
	walls.clear()
	var flies := {}  # squares some scene lets a missile pass (ALLOW_PROJECTILE)
	for pair: Array in scenes:
		var xf: Transform3D = pair[0]
		var nav: Dictionary = pair[1]
		var w := int(nav.get("width", 0))
		var h := int(nav.get("height", 0))
		var flags: PackedInt32Array = nav.get("flags", PackedInt32Array())
		var zs: PackedFloat32Array = nav.get("heights", PackedFloat32Array())
		square = float(nav.get("square", square))
		if flags.size() != w * h:
			continue
		for y in h:
			for x in w:
				var i := y * w + x
				var p := xf * Vector3((x + 0.5) * square, (y + 0.5) * square, zs[i])
				var key := Vector2i(floori(p.x / square), floori(p.y / square))
				if flags[i] & (WALK | PROJECTILE) == 0:
					walls[key] = true
					continue
				if flags[i] & PROJECTILE:
					flies[key] = true
				if flags[i] & WALK == 0:
					continue
				heights[key] = p.z if not heights.has(key) else maxf(heights[key], p.z)
	for key: Vector2i in flies:  # a square one scene walls and another lets missiles over is open
		walls.erase(key)
	for key: Vector2i in heights:
		walls.erase(key)
	if heights.is_empty():
		return
	var lo := Vector2i(1 << 30, 1 << 30)
	var hi := -lo
	for key: Vector2i in heights:
		lo = Vector2i(mini(lo.x, key.x), mini(lo.y, key.y))
		hi = Vector2i(maxi(hi.x, key.x), maxi(hi.y, key.y))
	region = Rect2i(lo, hi - lo + Vector2i.ONE)
	_fill_astar()
	_label_areas()


func _fill_astar() -> void:
	astar.region = region
	astar.cell_size = Vector2(1, 1)
	astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	astar.update()
	astar.fill_solid_region(region, true)
	for key: Vector2i in heights:
		astar.set_point_solid(key, false)


## The squares the monster population may use (braki2 129): those a scene's navigation marks with the
## walk bit and without the NoSpawn bit (NO_SPAWN), each with its level area slot (flag bits 3 and 4:
## (flags >> 3) & 3); a later scene's square (a sub-scene's, painted over its scene's) replaces an
## earlier one's. scenes as build's.
func mark_spawnable(scenes: Array) -> void:
	spawn_slots.clear()
	for pair: Array in scenes:
		var xf: Transform3D = pair[0]
		var nav: Dictionary = pair[1]
		var w := int(nav.get("width", 0))
		var h := int(nav.get("height", 0))
		var flags: PackedInt32Array = nav.get("flags", PackedInt32Array())
		var side := float(nav.get("square", square))
		if flags.size() != w * h:
			continue
		for y in h:
			for x in w:
				var f := flags[y * w + x]
				if f & WALK == 0:
					continue
				var p := xf * Vector3((x + 0.5) * side, (y + 0.5) * side, 0.0)
				var key := Vector2i(floori(p.x / square), floori(p.y / square))
				if f & NO_SPAWN:
					spawn_slots.erase(key)
				else:
					spawn_slots[key] = (f >> AREA_SLOT_SHIFT) & 3


## Numbers the connected walkable areas (steps to the four side neighbours, as A* can always take).
func _label_areas() -> void:
	component.clear()
	sizes = PackedInt32Array()
	largest = -1
	var steps := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	for key: Vector2i in heights:
		if component.has(key):
			continue
		var id := sizes.size()
		var count := 0
		var todo: Array[Vector2i] = [key]
		component[key] = id
		while not todo.is_empty():
			var c: Vector2i = todo.pop_back()
			count += 1
			for d: Vector2i in steps:
				var n := c + d
				if heights.has(n) and not component.has(n):
					component[n] = id
					todo.append(n)
		sizes.append(count)
		if largest < 0 or count > sizes[largest]:
			largest = id


## The squares whose centres lie in an object's footprint: a rectangle (centre, half size) in the
## object's own space, placed by `xf` (game space), grown by half a square so a thin gate still covers
## a row.
func footprint(xf: Transform3D, centre: Vector2, half: Vector2) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var grown := half + Vector2.ONE * square * 0.5
	var inv := xf.affine_inverse()
	var lo := Vector2(INF, INF)
	var hi := -lo
	for c: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		var p := xf * Vector3(centre.x + c.x * grown.x, centre.y + c.y * grown.y, 0)
		lo = Vector2(minf(lo.x, p.x), minf(lo.y, p.y))
		hi = Vector2(maxf(hi.x, p.x), maxf(hi.y, p.y))
	for y in range(floori(lo.y / square), floori(hi.y / square) + 1):
		for x in range(floori(lo.x / square), floori(hi.x / square) + 1):
			var key := Vector2i(x, y)
			if not heights.has(key):
				continue
			var local := inv * centre_of(key)
			if absf(local.x - centre.x) <= grown.x and absf(local.y - centre.y) <= grown.y:
				out.append(key)
	return out


## Marks squares as stood on by an object (on) or freed again (off); A* will not step on them.
func set_blocked(keys: Array[Vector2i], on: bool) -> void:
	for key in keys:
		var n: int = blocked.get(key, 0) + (1 if on else -1)
		if n > 0:
			blocked[key] = n
		else:
			blocked.erase(key)
		astar.set_point_solid(key, n > 0)


func is_open(key: Vector2i) -> bool:
	return heights.has(key) and not blocked.has(key)


func is_empty() -> bool:
	return heights.is_empty()


func cell_of(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / square), floori(p.y / square))


## The ground height at a point, or NAN where nothing is walkable.
func height_at(p: Vector3) -> float:
	var key := cell_of(p)
	return heights[key] if heights.has(key) else NAN


## The centre of a walkable square, on its ground.
func centre_of(key: Vector2i) -> Vector3:
	return Vector3((key.x + 0.5) * square, (key.y + 0.5) * square, heights.get(key, 0.0))


## The walkable square nearest to `p` (within `reach` squares; in area `area` when it is not -1), or
## `p`'s own square when none is.
func nearest_walkable(p: Vector3, reach := 40, area := -1) -> Vector2i:
	var c := cell_of(p)
	if is_open(c) and (area < 0 or component[c] == area):
		return c
	for r in range(1, reach + 1):
		var best := c
		var best_d := INF
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var k := c + Vector2i(dx, dy)
				if is_open(k) and (area < 0 or component[k] == area):
					var d := Vector2(dx, dy).length()
					if d < best_d:
						best_d = d
						best = k
		if best_d < INF:
			return best
	return c


## The way from `from` to the square nearest `to` that can be reached from it, as points on the
## ground (the first is `from`'s square); empty when there is none. When objects close the way (a
## shut gate), it goes as near as it can.
func find_path(from: Vector3, to: Vector3) -> PackedVector3Array:
	var out := PackedVector3Array()
	var a := nearest_walkable(from)
	if not is_open(a):
		return out
	var b := nearest_walkable(to, 40, component[a])
	if not is_open(b):
		return out
	for key: Vector2i in astar.get_id_path(a, b, true):
		out.append(centre_of(key))
	if not out.is_empty() and a == cell_of(from) and not is_nan(from.x):
		out[0] = from  # from where it stands, not its square's middle (a step back first; ours)
	return smooth(out)


## Straight lines in place of the squares' zigzag (ours): from each kept point, the farthest of the
## next LOOK_AHEAD points (found by halving) that a body of CLEARANCE either side reaches over open
## squares only (no wall, no object, no step higher than STEP_UP between neighbouring samples) is the
## next; the lines are then given a
## point each square, on its ground, so whoever walks them follows the floor's height.
const CLEARANCE := 0.9  # game units either side of the line (a body's half width; ours)
const LOOK_AHEAD := 24  # path points tried ahead of each kept one (bounds the work on long ways; ours)
const STEP_UP := 2.0    # game units of height between samples 0.4 square apart (ours)


func smooth(path: PackedVector3Array) -> PackedVector3Array:
	if path.size() < 3:
		return path
	var kept := PackedVector3Array([path[0]])
	var i := 0
	while i < path.size() - 1:
		var lo := i + 1  # clear (a step to a side square)
		var hi := mini(path.size() - 1, i + LOOK_AHEAD)
		if line_clear(path[i], path[hi]):
			lo = hi
		else:  # halving between the last clear point and the first one found blocked
			while hi - lo > 1:
				var mid := (lo + hi) / 2
				if line_clear(path[i], path[mid]):
					lo = mid
				else:
					hi = mid
		var j := lo
		kept.append(path[j])
		i = j
	var out := PackedVector3Array([kept[0]])
	for k in range(1, kept.size()):
		var a := kept[k - 1]
		var b := kept[k]
		var n := maxi(1, ceili(Vector2(b.x - a.x, b.y - a.y).length() / square))
		for s in range(1, n):
			var p := a.lerp(b, float(s) / n)
			var z := height_at(p)
			out.append(Vector3(p.x, p.y, z if not is_nan(z) else p.z))
		out.append(b)
	return out


func _passable(key: Vector2i) -> bool:
	return astar.is_in_boundsv(key) and not astar.is_point_solid(key)


## Whether a body walks straight from `a` to `b`: the line and its two sides CLEARANCE away all over
## passable squares, the ground never rising or falling more than STEP_UP between samples.
## How far a missile from `a` towards `b` gets: the distance to the first wall square on the way
## (sampled every half square: one no scene lets missiles over, ALLOW_PROJECTILE, nor walks), else
## the whole way.
func missile_reach(a: Vector3, b: Vector3) -> float:
	var whole := Vector2(b.x - a.x, b.y - a.y).length()
	if walls.is_empty() or whole <= 0.0:
		return whole
	var steps := ceili(whole / (square * 0.5))
	for i in range(1, steps + 1):
		if walls.has(cell_of(a.lerp(b, float(i) / steps))):
			return whole * float(i - 1) / steps
	return whole


func line_clear(a: Vector3, b: Vector3) -> bool:
	var d := Vector2(b.x - a.x, b.y - a.y)
	var length := d.length()
	if length < 0.01:
		return true
	var side := Vector2(-d.y, d.x) / length * CLEARANCE
	var n := ceili(length / (square * 0.4))
	var last := NAN
	for s in n + 1:
		var c := Vector2(a.x, a.y) + d * (float(s) / n)
		for off: Vector2 in [Vector2.ZERO, side, -side]:
			var q := c + off
			if not _passable(Vector2i(floori(q.x / square), floori(q.y / square))):
				return false
		var z: float = heights.get(Vector2i(floori(c.x / square), floori(c.y / square)), NAN)
		if is_nan(z):
			return false
		if not is_nan(last) and absf(z - last) > STEP_UP:
			return false
		last = z
	return true


## A flat quad per walkable square, slightly above its ground, as one mesh (game space).
func overlay_mesh() -> ArrayMesh:
	var verts := PackedVector3Array()
	var lift := 0.15
	var s := square * 0.96
	var m := (square - s) * 0.5
	for key: Vector2i in heights:
		var o := Vector3(key.x * square + m, key.y * square + m, heights[key] + lift)
		var a := o
		var b := o + Vector3(s, 0, 0)
		var c := o + Vector3(s, s, 0)
		var d := o + Vector3(0, s, 0)
		verts.append_array([a, b, c, a, c, d])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	var mesh := ArrayMesh.new()
	if not verts.is_empty():
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## A path as find_path, around the bodies standing at `around`: the squares whose centres lie within
## `reach` (and half a square) of one held as walls for this search only, but for the squares of its
## ends. Empty when there is no way round (ours: someone in the way is walked round, not waited for).
func find_path_around(from: Vector3, to: Vector3, around: Array, reach: float) -> PackedVector3Array:
	var a := nearest_walkable(from)
	if not is_open(a):
		return PackedVector3Array()
	var b := nearest_walkable(to, 40, component.get(a, -1))
	var held: Array[Vector2i] = []
	var n := ceili(reach / square) + 1
	for p: Vector3 in around:
		var c := cell_of(p)
		for dy in range(-n, n + 1):
			for dx in range(-n, n + 1):
				var k := c + Vector2i(dx, dy)
				if k == a or k == b or not is_open(k) or not astar.is_in_boundsv(k) or astar.is_point_solid(k):
					continue
				var centre := Vector2((k.x + 0.5) * square, (k.y + 0.5) * square)
				if centre.distance_to(Vector2(p.x, p.y)) <= reach + square * 0.5:
					astar.set_point_solid(k, true)
					held.append(k)
	var out := find_path(from, to)
	for k in held:
		astar.set_point_solid(k, false)
	return out


## A path as find_path over the ground alone: the objects standing on it (invisible walls, rubble, a
## closed gate) do not stop it. A script's walk goes so (Cain running over the ledge to the bridge,
## its invisible walls about him): the game leads its actors where the script sends them.
func find_path_over_objects(from: Vector3, to: Vector3) -> PackedVector3Array:
	if blocked.is_empty():
		return find_path(from, to)
	var held := blocked
	blocked = {}
	for k: Vector2i in held:
		astar.set_point_solid(k, false)
	var out := find_path(from, to)
	blocked = held
	for k: Vector2i in held:
		astar.set_point_solid(k, true)
	return out
