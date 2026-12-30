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
var screens := {}  # Vector2i -> how many things on it stop missiles alone (a wall of blown sand)
var native := true  # built by the native module (D3WalkGrid) when it has it; the script's own otherwise
var spawn_slots := {}  # Vector2i -> level area slot (0..3) of a square the population may use (mark_spawnable)
var area_slots := {}   # Vector2i -> level area slot (1..3) of every walkable square not of its scene's first (mark_spawnable)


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
## earlier one's. The slots of all walkable squares, 0 left out, in area_slots. scenes as build's.
func mark_spawnable(scenes: Array) -> void:
	spawn_slots.clear()
	area_slots.clear()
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
				var slot := (f >> AREA_SLOT_SHIFT) & 3
				if slot != 0:
					area_slots[key] = slot
				else:
					area_slots.erase(key)
				if f & NO_SPAWN:
					spawn_slots.erase(key)
				else:
					spawn_slots[key] = slot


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


## The connected areas a hero gets to: the largest, and each that holds one of `points` (where heroes
## arrive and leave) within `reach` squares. Area number -> true.
func areas_reached(points: Array, reach := 20) -> Dictionary:
	var out := {largest: true}
	for p: Vector3 in points:
		var id := int(component.get(nearest_walkable(p, reach), -1))
		if id >= 0:
			out[id] = true
	return out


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


## The same for what stops missiles alone: walked through.
func set_screen(keys: Array[Vector2i], on: bool) -> void:
	for key in keys:
		var n: int = screens.get(key, 0) + (1 if on else -1)
		if n > 0:
			screens[key] = n
		else:
			screens.erase(key)


## Points over a collision mesh's triangles (three vertices each, in the object's own space), at most
## `step` apart, one for each cube of that side.
const MESH_STEP := 1.0
const MESH_LOW := 1.5   # game units over the ground: lower than this is stepped on
const MESH_HIGH := 6.0  # and what begins higher is walked under (a body's height; both ours)


static func mesh_points(triangles: PackedVector3Array, step := MESH_STEP) -> PackedVector3Array:
	var seen := {}
	var out := PackedVector3Array()
	for i in range(0, triangles.size() - 2, 3):
		var a := triangles[i]
		var u := triangles[i + 1] - a
		var v := triangles[i + 2] - a
		var n := clampi(ceili(maxf(maxf(u.length(), v.length()), (u - v).length()) / step), 1, 64)
		for j in n + 1:
			for k in n + 1 - j:
				var p := a + u * (float(j) / n) + v * (float(k) / n)
				var cube := Vector3i((p / step).round())
				if not seen.has(cube):
					seen[cube] = true
					out.append(p)
	return out


## The squares a collision mesh (its mesh_points) placed by `xf` stands on: those with a part of it at a
## walker's body's height over their ground.
func mesh_footprint(xf: Transform3D, points: PackedVector3Array, low := MESH_LOW) -> Array[Vector2i]:
	var seen := {}
	var out: Array[Vector2i] = []
	for local: Vector3 in points:
		var p := xf * local
		var key := cell_of(p)
		if seen.has(key) or not heights.has(key):
			continue
		var up := p.z - float(heights[key])
		if up >= low and up <= MESH_HIGH:
			seen[key] = true
			out.append(key)
	return out


## Of `keys`, the squares a shown mesh (its `triangles`, placed by `xf`) stands on as mesh_footprint has it.
## Triangles wholly under or over the body's height there are left out first (a room's own floor).
const SHOWN_STEP := 2.0  # game units between the points taken: less than a square


func shown_footprint(xf: Transform3D, triangles: PackedVector3Array, keys: Array) -> Array[Vector2i]:
	var low := INF
	var high := -INF
	var within := {}
	for k: Vector2i in keys:
		if heights.has(k):
			within[k] = true
			low = minf(low, float(heights[k]))
			high = maxf(high, float(heights[k]))
	var near := PackedVector3Array()
	for i in range(0, triangles.size() - 2, 3):
		var a := xf * triangles[i]
		var b := xf * triangles[i + 1]
		var c := xf * triangles[i + 2]
		if maxf(a.z, maxf(b.z, c.z)) >= low + MESH_LOW and minf(a.z, minf(b.z, c.z)) <= high + MESH_HIGH:
			near.append(a)
			near.append(b)
			near.append(c)
	return mesh_footprint(Transform3D.IDENTITY, mesh_points(near, SHOWN_STEP)).filter(
			func(k: Vector2i) -> bool: return within.has(k))


## Whether `keys` taken off the map would part the open ground beside them: some of it no longer reached
## from the rest within CUT_LOOK squares round them (pockets of fewer than CUT_POCKET squares left out).
## `taken`: squares others stand on already.
const CUT_LOOK := 8
const CUT_POCKET := 6


func cuts(keys: Array, taken := {}) -> bool:
	if keys.is_empty():
		return false
	var off := {}
	var box := Rect2i(keys[0], Vector2i.ONE)
	for k: Vector2i in keys:
		off[k] = true
		box = box.expand(k).expand(k + Vector2i.ONE)
	box = box.grow(CUT_LOOK)
	var seen := {}
	var parts := 0
	for k: Vector2i in keys:
		if not is_open(k) or taken.has(k):
			continue
		for d: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var from := k + d
			if off.has(from) or seen.has(from) or taken.has(from) or not is_open(from):
				continue
			var todo: Array[Vector2i] = [from]
			seen[from] = true
			var many := 0
			while not todo.is_empty():
				var at: Vector2i = todo.pop_back()
				many += 1
				for e: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
					var next := at + e
					if box.has_point(next) and not off.has(next) and not seen.has(next) and not taken.has(next) and is_open(next):
						seen[next] = true
						todo.append(next)
			if many >= CUT_POCKET:
				parts += 1
	return parts > 1


func is_open(key: Vector2i) -> bool:
	return heights.has(key) and not blocked.has(key)


func is_empty() -> bool:
	return heights.is_empty()


func cell_of(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / square), floori(p.y / square))


## The way round to `to` for a charge that may path (CanPathDuringWalk): from `from`, cut at `most` units; empty when
## there is none, the straight line is open, or it would not come to `to` nor nearer it than `stop`, the straight charge's end.
func way_round(from: Vector3, to: Vector3, most: float, stop := Vector3.INF) -> PackedVector3Array:
	var way := find_path(from, to)
	if way.size() < 3 or Vector2(way[-1].x - to.x, way[-1].y - to.y).length() > 3.0 * square:
		return PackedVector3Array()
	way[0] = from
	var gone := 0.0
	for i in range(1, way.size()):
		var step := Vector2(way[i].x - way[i - 1].x, way[i].y - way[i - 1].y).length()
		if gone + step >= most:
			way[i] = way[i - 1].lerp(way[i], (most - gone) / maxf(step, 0.001))
			if stop.is_finite() and Vector2(way[i].x - to.x, way[i].y - to.y).length() >= Vector2(stop.x - to.x, stop.y - to.y).length():
				return PackedVector3Array()
			return way.slice(0, i + 1)
		gone += step
	return way


static func length_of(way: PackedVector3Array) -> float:
	var sum := 0.0
	for i in range(1, way.size()):
		sum += Vector2(way[i].x - way[i - 1].x, way[i].y - way[i - 1].y).length()
	return sum


## The point at the share `f` of a way, and its heading there: [point, radians].
static func along(way: PackedVector3Array, f: float) -> Array:
	var left := length_of(way) * clampf(f, 0.0, 1.0)
	for i in range(1, way.size()):
		var d := Vector2(way[i].x - way[i - 1].x, way[i].y - way[i - 1].y)
		if left <= d.length() or i == way.size() - 1:
			return [way[i - 1].lerp(way[i], clampf(left / maxf(d.length(), 0.001), 0.0, 1.0)), d.angle()]
		left -= d.length()
	return [way[0] if not way.is_empty() else Vector3.ZERO, 0.0]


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


## A place `off` from `at`, on the same connected ground: the nearest walkable square's centre there, `at`
## itself when none lies within `reach` squares.
func beside(at: Vector3, off: Vector3, reach := 8) -> Vector3:
	var area := int(component.get(nearest_walkable(at, 3), -1))
	var key := nearest_walkable(at + off, reach, area)
	return centre_of(key) if area < 0 or int(component.get(key, -1)) == area else at


## nearest_walkable among the squares whose ground lies less than `high` from the height of `p` (a
## portal under a gallery: the square before it, not the one over it); the nearest of all when none does.
func nearest_level(p: Vector3, reach: int, high: float) -> Vector2i:
	var c := cell_of(p)
	var best := c
	var best_d := INF
	for r in reach + 1:
		if best_d <= float(r):
			break  # no square of a farther ring is nearer
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var k := c + Vector2i(dx, dy)
				if maxi(absi(dx), absi(dy)) == r and is_open(k) and absf(float(heights.get(k, INF)) - p.z) < high:
					var d := Vector2(dx, dy).length()
					if d < best_d:
						best_d = d
						best = k
	return best if best_d < INF else nearest_walkable(p, reach)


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


## find_path to a thing at `to`, ending where `stands` (a point -> bool: the thing can be used from it) holds,
## for one whose nearest open square lies across a wall in a place shut off (a cupboard filling a passage):
## when find_path ends elsewhere, the open squares within ROUND of the thing where it holds are tried,
## nearest first, one of each patch of them. find_path's own way when none can be got to (ours).
const ROUND := 10  # squares each way round the thing
const PATCHES := 4  # patches tried
const ROUND_HIGH := 12.0  # game units a square may lie above or below the thing


func find_path_to(from: Vector3, to: Vector3, stands: Callable) -> PackedVector3Array:
	var out := find_path(from, to)
	if out.is_empty() or stands.call(out[out.size() - 1]):
		return out
	var area := int(component.get(nearest_walkable(from), -1))
	var c := cell_of(to)
	var spots := {}
	for dy in range(-ROUND, ROUND + 1):
		for dx in range(-ROUND, ROUND + 1):
			var k := c + Vector2i(dx, dy)
			if is_open(k) and int(component.get(k, -1)) == area and absf(float(heights[k]) - to.z) < ROUND_HIGH \
					and stands.call(centre_of(k)):
				spots[k] = Vector2(dx, dy).length_squared()
	for i in PATCHES:
		if spots.is_empty():
			break
		var best: Vector2i = spots.keys()[0]
		for k: Vector2i in spots:
			if spots[k] < spots[best]:
				best = k
		if not astar.get_id_path(best, nearest_walkable(from)).is_empty():  # (from there: a place shut off is soon gone over)
			return find_path(from, centre_of(best))
		var todo: Array[Vector2i] = [best]  # nor to the squares joined to it
		spots.erase(best)
		while not todo.is_empty():
			var k: Vector2i = todo.pop_back()
			for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				if spots.erase(k + d):
					todo.append(k + d)
	return out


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
## `screens_too`: also the squares of what stops missiles alone (a sight goes through it).
func missile_reach(a: Vector3, b: Vector3, screens_too := true) -> float:
	var whole := Vector2(b.x - a.x, b.y - a.y).length()
	var screened := screens_too and not screens.is_empty()
	if (walls.is_empty() and not screened) or whole <= 0.0:
		return whole
	var steps := ceili(whole / (square * 0.5))
	for i in range(1, steps + 1):
		var cell := cell_of(a.lerp(b, float(i) / steps))
		if walls.has(cell) or (screened and screens.has(cell)):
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
