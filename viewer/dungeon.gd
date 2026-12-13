class_name Dungeon
extends RefCounted
## Our own layout of a generated world (a dungeon laid out when it is entered) from its generator as
## d3sno 0.32 reads it: tiles with their exits (1 N, 2 S, 4 E, 8 W), tile set, scene and weight, and a
## tree of commands (an entrance, a hub, spokes, rooms, a select, an exit) with their tags. The game's
## own algorithm is not in the data; this one is ours. It works on a grid of cells one tile wide: the
## commands run in order, each growing from the cells its parent made, a tile of a fixed set (an
## entrance, a room, an exit) keeps its exits, and every other cell becomes a tile of the main set whose
## exits are exactly the cell's links. Empty cells next to the layout get the border filler tile.

const N := 1
const S := 2
const E := 4
const W := 8
const DIRS := [N, S, E, W]
const STEP := {N: Vector2i(-1, 0), S: Vector2i(1, 0), E: Vector2i(0, 1), W: Vector2i(0, -1)}  # N is -x
const BACK := {N: S, S: N, E: W, W: E}

const KIND_ROOMS := 0
const KIND_ENTRANCE := 1
const KIND_EXIT := 2
const KIND_HUB := 3
const KIND_SPOKE := 4
const KIND_GROUP := 9
const KIND_SELECT := 10
const KIND_ENTRANCE_EXIT := 11  # an entrance now, its exit once the rest is laid (the rifts' levels)
const KIND_CUSTOM := 13         # a custom tile joined to the layout (Pandemonium Fortress 2's way on)
const TAG_ENTRANCE_SET := 0xf8012
const TAG_EXIT_SET := 0xf8014

const TAG_AREA := 0xd000f         # Level Area Primary
const TAG_ROOMS := 0xf8000        # Room Count
const TAG_WEIGHT := {N: 0xf8001, S: 0xf8002, E: 0xf8003, W: 0xf8004}
const TAG_SET := 0xf8005          # Tile Set
const TAG_TYPE := 0xf8006         # Tile Type (exits)
const TAG_HUB := 0xf8007          # Hub Size
const TAG_EXITS := 0xf801a        # Valid Exits
const TAG_ENABLED := 0xf8021
const TAG_SELECT := 0xf9150       # Select Weight
const TAG_TILE_X := 0xd0002
const TAG_TILE_Y := 0xd0003
const MAIN_SET := 100

var gen: Dictionary
var rng := RandomNumberGenerator.new()
var cells: Dictionary = {}    # Vector2i -> {"links": bits, "tile": Dictionary or {}, "set": int, "cmd": int}
var made: Dictionary = {}     # command index -> Array of Vector2i
var entrance := Vector2i.ZERO
var area := 0
var failed: Array = []        # names of commands that could not place their tiles
var late_exits: Array = []    # entrance-and-exit commands whose exit is placed at the end


## The placed scenes ([{"handle", "position", "area"}]) for world_info, and a report.
static func generate(generator: Dictionary, seed_value: int, tries := 24) -> Dictionary:
	var best: Dictionary = {}
	for attempt in tries:
		var d := Dungeon.new()
		d.gen = generator
		d.rng.seed = seed_value + attempt * 7919
		var placed := d._run()
		var result := {"placed": placed, "failed": d.failed, "seed": d.rng.seed, "cells": d.cells.size(),
				"attempt": attempt}
		if d.failed.is_empty():
			return result
		if best.is_empty() or d.failed.size() < best["failed"].size():
			best = result
	return best


## The commands in their tree's order, depth first (a command, then its children in their order):
## the commands under the entrance grow from it before a sibling of the entrance takes its one exit
## (the rift fortress, Westmarch's cesspools: run in file order they were left with nothing to join).
## Our reading of the parent field as a tree.
static func tree_order(commands: Array) -> Array:
	var children := {}
	var roots: Array = []
	for i in commands.size():
		var p := int(commands[i].get("parent", -1))
		if p < 0 or p >= commands.size() or p == i:
			roots.append(i)
		else:
			if not children.has(p):
				children[p] = []
			children[p].append(i)
	var out: Array = []
	var stack: Array = roots.duplicate()
	stack.reverse()
	while not stack.is_empty():
		var i: int = stack.pop_back()
		out.append(i)
		var kids: Array = (children.get(i, []) as Array).duplicate()
		kids.reverse()
		stack.append_array(kids)
	if out.size() < commands.size():  # a cycle in the parents: those left, in file order
		for i in commands.size():
			if not out.has(i):
				out.append(i)
	return out


func _run() -> Array:
	var commands: Array = gen.get("commands", [])
	var skipped := {}
	var laid_by_commands := commands.any(func(o: Dictionary) -> bool: return int(o.get("kind", -1)) in [
			KIND_ROOMS, KIND_ENTRANCE, KIND_EXIT, KIND_HUB, KIND_SPOKE, KIND_ENTRANCE_EXIT])
	for i: int in tree_order(commands):
		var c: Dictionary = commands[i]
		var tags: Dictionary = c.get("tags", {})
		var parent := int(c.get("parent", -1))
		if skipped.has(i) or skipped.has(parent) or int(tags.get(TAG_ENABLED, 1)) == 0:  # (a select's others)
			skipped[i] = true
			continue
		made[i] = []
		match int(c.get("kind", -1)):
			KIND_GROUP:
				area = int(tags.get(TAG_AREA, area))
			KIND_SELECT:
				_select(i, commands, skipped)
			KIND_ENTRANCE:
				_entrance(i, tags, _anchors(i, commands))
			KIND_HUB:
				_grow(i, _anchors(i, commands), 4 + 2 * int(tags.get(TAG_HUB, 1)), tags, true)
			KIND_SPOKE:
				_grow(i, _anchors(i, commands), rng.randi_range(3, 5), tags, false)
			KIND_ROOMS:
				for k in int(tags.get(TAG_ROOMS, 1)):
					_attach(i, _anchors(i, commands), tags, false)
			KIND_EXIT:
				_attach(i, _anchors(i, commands), tags, true)
			KIND_ENTRANCE_EXIT:
				_entrance(i, {TAG_SET: int(tags.get(TAG_ENTRANCE_SET, 200))}, _anchors(i, commands))
				late_exits.append(i)
			KIND_CUSTOM:  # (alone, it is the whole world, left as before)
				if laid_by_commands:
					_attach_custom(i, _anchors(i, commands), tags)
		if (c.get("kind", -1) in [KIND_ENTRANCE, KIND_ROOMS, KIND_EXIT, KIND_ENTRANCE_EXIT] \
				or c.get("kind", -1) == KIND_CUSTOM and laid_by_commands) \
				and made[i].is_empty() \
				and (int(c.get("kind")) != KIND_ROOMS or int(tags.get(TAG_ROOMS, 1)) > 0):
			failed.append(String(c.get("name", "")))
	for i: int in late_exits:  # the exit of an entrance-and-exit, as far as the layout goes
		var before := (made[i] as Array).size()
		var tags: Dictionary = commands[i].get("tags", {})
		_attach(i, cells.keys(), {TAG_SET: int(tags.get(TAG_EXIT_SET, 300))}, true)
		if (made[i] as Array).size() == before:
			failed.append(String(commands[i].get("name", "")) + " (exit)")
		else:
			cells[made[i][-1]]["exit"] = true
	_close_exits()
	return _place()


## A custom tile of the command's set (any size) joined to the layout: one of its enabled cells with
## an exit facing a free frontier cell, all of its cells on free cells; each cell is then a fixed
## tile of its own (an empty cell without exits kept empty), linked to its neighbours inside the tile
## where both have exits. A tile with cells left to the generator is not used here (ours).
func _attach_custom(i: int, anchors: Array, tags: Dictionary) -> void:
	var tile_set := int(tags.get(TAG_SET, 700))
	var customs: Array = (gen.get("tiles", []) as Array).filter(func(t: Dictionary) -> bool:
		return int(t.get("custom", 0)) != 0 and int(t.get("tile_set", 0)) == tile_set \
				and (t.get("cells", []) as Array).all(func(c: Dictionary) -> bool:  # every cell ready made
					return int(c.get("enabled", 0)) == 0 or not String(c.get("scene", "")).is_empty() \
							or int(c.get("exits", 0)) == 0))
	var options: Array = []  # [frontier, origin, tile]
	var whole: Array = customs.filter(func(t: Dictionary) -> bool: return int(t.get("custom", 0)) == 1)
	if not whole.is_empty():  # custom 1: one cell of the layout made of its own scenes
		var t: Dictionary = (_pick(whole) as Dictionary).duplicate()
		t["exits"] = _outer_exits(t)
		t["tile_set"] = tile_set
		if cells.is_empty():
			_put(Vector2i.ZERO, t, i)
			entrance = Vector2i.ZERO
			return
		var spots: Array = _frontier(anchors, 15)
		if spots.is_empty():
			spots = _frontier(cells.keys(), 15)
		spots = spots.filter(func(o: Array) -> bool:
			return int(t["exits"]) & int(BACK[o[1]]) and _fits(o[0] + STEP[o[1]], int(t["exits"])))
		if spots.is_empty():
			return
		var o: Array = spots[rng.randi_range(0, spots.size() - 1)]
		_put(o[0] + STEP[o[1]], t, i)
		_link(o[0], o[1])
		return
	customs = customs.filter(func(t: Dictionary) -> bool: return int(t.get("custom", 0)) != 1)
	if cells.is_empty() and not customs.is_empty():  # the first tiles of the layout: it starts there
		options.append([[], Vector2i.ZERO, _pick(customs)])
	var around: Array = _frontier(anchors if not cells.is_empty() else [], 15)
	if around.is_empty() or anchors.is_empty():  # no room by its anchors: anywhere along the layout
		around = _frontier(cells.keys(), 15)
	for o: Array in around:
		var at: Vector2i = o[0] + STEP[o[1]]
		for t: Dictionary in customs:
			var width := maxi((t.get("size", Vector2i.ONE) as Vector2i).x, 1)
			var subs: Array = t.get("cells", [])
			for k in subs.size():
				if int(subs[k].get("enabled", 0)) == 0 or not (int(subs[k].get("exits", 0)) & int(BACK[o[1]])):
					continue
				var origin: Vector2i = at - Vector2i(k % width, k / width)
				var free := true
				var own := {}
				for j in subs.size():
					if int(subs[j].get("enabled", 0)) != 0:
						own[origin + Vector2i(j % width, j / width)] = int(subs[j].get("exits", 0))
				for pos: Vector2i in own:  # free, and no tile around opens onto a wall of it
					if cells.has(pos):
						free = false
						break
					for d: int in DIRS:
						var m: Vector2i = pos + STEP[d]
						if own.has(m) or not _fixed(m) or m == o[0]:
							continue
						if _exits_of(m) & int(BACK[d]) and not own[pos] & d:  # a way in left against a wall
							free = false
					if not free:
						break
				if free:
					options.append([o, origin, t])
	if options.is_empty():
		return
	var chosen: Array = options[rng.randi_range(0, options.size() - 1)]
	var t: Dictionary = chosen[2]
	var width := maxi((t.get("size", Vector2i.ONE) as Vector2i).x, 1)
	var subs: Array = t["cells"]
	for j in subs.size():
		if int(subs[j].get("enabled", 0)) == 0:
			continue
		var pos: Vector2i = chosen[1] + Vector2i(j % width, j / width)
		if String(subs[j].get("scene", "")).is_empty() and int(subs[j].get("exits", 0)) == 0:
			_put(pos, {"void": true, "exits": 0}, i)  # kept empty: nothing is put there
			continue
		var cell: Dictionary = (subs[j] as Dictionary).duplicate()
		cell["tile_set"] = tile_set
		_put(pos, cell, i)
	for j in subs.size():  # its own cells joined where their exits meet
		var a: Vector2i = chosen[1] + Vector2i(j % width, j / width)
		if not cells.has(a) or int(cells[a]["cmd"]) != i:
			continue
		for d: int in [S, E]:
			var b: Vector2i = a + STEP[d]
			var k := j + (width if d == S else 1)
			if d == E and (j % width) + 1 >= width or k >= subs.size():
				continue
			if _fixed(b) and int(cells[b]["cmd"]) == i and int(subs[j].get("exits", 0)) & d \
					and int(subs[k].get("exits", 0)) & int(BACK[d]):
				_link(a, d)
	if (chosen[0] as Array).is_empty():
		entrance = made[i][0]
	else:
		_link(chosen[0][0], chosen[0][1])


## A select keeps one of its children, by their select weights.
func _select(i: int, commands: Array, skipped: Dictionary) -> void:
	var children: Array = []
	var total := 0
	for k in commands.size():
		if int(commands[k].get("parent", -1)) == i:
			children.append(k)
			total += maxi(int(commands[k].get("tags", {}).get(TAG_SELECT, 1)), 0)
	var roll := rng.randi_range(0, maxi(total - 1, 0))
	var keep := -1
	for k in children:
		roll -= maxi(int(commands[k].get("tags", {}).get(TAG_SELECT, 1)), 0)
		if roll < 0:
			keep = k
			break
	for k in children:
		if k != keep:
			skipped[k] = true


## The cells a command grows from: those its parent made, or its parent's (a select or a group makes
## none), or every cell.
func _anchors(i: int, commands: Array) -> Array:
	var p := int(commands[i].get("parent", -1))
	while p >= 0:
		if made.has(p) and not (made[p] as Array).is_empty():
			return made[p]
		if int(commands[p].get("kind", -1)) == KIND_GROUP:
			break
		p = int(commands[p].get("parent", -1))
	return cells.keys()


## The ways out of a custom-1 tile: the sides of its grid that a cell on its edge opens onto (a filler's
## sides do not count), as the exits of the one layout cell it is (ours).
static func _outer_exits(t: Dictionary) -> int:
	var grid: Vector2i = t.get("size", Vector2i.ONE)
	var width := maxi(grid.x, 1)
	var subs: Array = t.get("cells", [])
	var out := 0
	for k in subs.size():
		var c: Dictionary = subs[k]
		if int(c.get("enabled", 0)) == 0 or String(c.get("scene", "")).containsn("filler"):
			continue
		var at := Vector2i(k % width, k / width)
		for d: int in DIRS:
			var m: Vector2i = at + STEP[d]
			if int(c.get("exits", 0)) & d and (m.x < 0 or m.y < 0 or m.x >= width or m.y >= maxi(grid.y, 1)):
				out |= d
	return out


## The scenes a placed tile puts down. A custom tile (custom != 0) is a grid of size.x by size.y cells,
## each enabled one its own scene, cell i at (i % size.x, i / size.x) (our reading: the one that joins
## every cell's exits to its neighbours'). Custom 1 is a whole tile of the layout (the crater's, Tower of
## Power's: the tile size tags measure all of it, 1440 for 6 cells of 240); custom 2 a room of the
## layout's own cells (the sewers' and the oasis' 1 by 1, Zoltun Kulle's 2 by 1).
func _entries(tile: Dictionary, at: Vector2i, size_x: float, size_y: float, area: int, kind: int) -> Array:
	var origin := Vector3(at.x * size_x, at.y * size_y, 0)
	if int(tile.get("custom", 0)) == 0 or (tile.get("cells", []) as Array).is_empty():
		return [{"handle": int(tile.get("handle", 0)), "position": origin, "area": area, "cell": at,
				"scene": String(tile.get("scene", "")), "kind": kind}]
	var grid := tile.get("size", Vector2i.ONE) as Vector2i
	var width := maxi(grid.x, 1)
	var cell := Vector2(size_x, size_y)
	if int(tile.get("custom", 0)) == 1:
		cell = Vector2(size_x / width, size_y / maxi(grid.y, 1))
	var out: Array = []
	var cells_of: Array = tile["cells"]
	for i in cells_of.size():
		var c: Dictionary = cells_of[i]
		if int(c.get("enabled", 0)) == 0 or String(c.get("scene", "")).is_empty():
			continue
		out.append({"handle": int(c.get("handle", 0)),
				"position": origin + Vector3((i % width) * cell.x, (i / width) * cell.y, 0),
				"area": area, "cell": at, "scene": String(c["scene"]), "kind": kind})
	return out


## Whether a tile may be picked for a plain cell: a custom room larger than one cell would run into
## its neighbours (ours: the generator does not keep room for it).
static func _fits_one(t: Dictionary) -> bool:
	return int(t.get("custom", 0)) != 2 or (t.get("size", Vector2i.ONE) as Vector2i) == Vector2i.ONE


func _tiles(tile_set: int, exits: int, need: int) -> Array:
	var out: Array = []
	for t: Dictionary in gen.get("tiles", []):
		if not _fits_one(t):
			continue
		var x := int(t.get("exits", 0))
		if int(t.get("tile_set", 0)) == tile_set and x != 0 and (exits == 0 or x == exits) and (x & need) == need:
			out.append(t)
	return out


## A tile's loose sides: its floor (navigation's walkable squares, 1 to 3 squares in) reaches a side
## that is not one of its exits, so a filler beside it cuts a room off into the void (the cathedral's
## round rooms: trDun_Cath_SE_02, trDun_Cath_E_Exit_CainIntro, the entrance's west side). Squares x
## run N (-x) to S, y W (-y) to E. Ours.
static func loose_sides(nav: Dictionary, exits: int) -> int:
	var w := int(nav.get("width", 0))
	var h := int(nav.get("height", 0))
	var f: PackedInt32Array = nav.get("flags", PackedInt32Array())
	if w < 8 or h < 8 or f.size() != w * h:
		return 0
	var out := 0
	for k in range(1, 4):
		for i in h:
			if f[i * w + k] & 1: out |= N
			if f[i * w + w - 1 - k] & 1: out |= S
		for i in w:
			if f[k * w + i] & 1: out |= W
			if f[(h - 1 - k) * w + i] & 1: out |= E
	return out & ~exits


## One of `tiles` by weight, those without loose sides first (a tile with them only when no other
## will do: ours, as layouts that avoid such tiles).
func _pick(tiles: Array) -> Dictionary:
	var tight := tiles.filter(func(t: Dictionary) -> bool: return int(t.get("loose", 0)) == 0)
	if not tight.is_empty():
		tiles = tight
	var total := 0
	for t: Dictionary in tiles:
		total += maxi(int(t.get("weight", 1)), 1)
	var roll := rng.randi_range(0, maxi(total - 1, 0))
	for t: Dictionary in tiles:
		roll -= maxi(int(t.get("weight", 1)), 1)
		if roll < 0:
			return t
	return tiles[0] if not tiles.is_empty() else {}


## The entrance: the first tile, or (a layout grown from its exit, a1trDun_Level04) joined to what
## its parent made as far from the first tile as it can, like an exit.
func _entrance(i: int, tags: Dictionary, anchors: Array) -> void:
	var tiles := _tiles(int(tags.get(TAG_SET, MAIN_SET)), int(tags.get(TAG_TYPE, 0)), 0)
	if tiles.is_empty():
		return
	if cells.is_empty():
		_put(Vector2i.ZERO, _pick(tiles), i)
		entrance = Vector2i.ZERO
		return
	_attach(i, anchors, tags, true)


func _fixed(at: Vector2i) -> bool:
	return cells.has(at) and not (cells[at]["tile"] as Dictionary).is_empty()


func _exits_of(at: Vector2i) -> int:
	return int(cells[at]["tile"].get("exits", 0)) if _fixed(at) else 15


func _put(at: Vector2i, tile: Dictionary, cmd: int) -> void:
	cells[at] = {"links": 0, "tile": tile, "set": int(tile.get("tile_set", MAIN_SET)) if not tile.is_empty()
			else MAIN_SET, "cmd": cmd}
	(made[cmd] as Array).append(at)


func _link(a: Vector2i, d: int) -> void:
	var b: Vector2i = a + STEP[d]
	cells[a]["links"] = int(cells[a]["links"]) | d
	cells[b]["links"] = int(cells[b]["links"]) | int(BACK[d])


## Where a new cell can join the layout: (cell, direction) with a free neighbour, through an exit of a
## fixed tile or any side of a plain cell that the valid exits allow.
func _frontier(anchors: Array, valid: int) -> Array:
	var out: Array = []
	for at: Vector2i in anchors:
		for d: int in DIRS:
			if cells.has(at + STEP[d]):
				continue
			if _fixed(at):
				if _exits_of(at) & d and not (int(cells[at]["links"]) & d):
					out.append([at, d])
			elif valid & d:
				out.append([at, d])
	return out


## A free cell fits a tile with these exits if no fixed neighbour disagrees about the side they share.
func _fits(at: Vector2i, exits: int) -> bool:
	for d: int in DIRS:
		var m: Vector2i = at + STEP[d]
		if _fixed(m) and bool(exits & d) != bool(_exits_of(m) & int(BACK[d])):
			return false
	return true


## Plain cells grown one by one from the anchors (a hub branches anywhere, a spoke goes on from its end).
func _grow(i: int, anchors: Array, count: int, tags: Dictionary, branch: bool) -> void:
	var valid := int(tags.get(TAG_EXITS, 15))
	if valid == 0:
		valid = 15
	var plain_set := int(tags.get(TAG_SET, MAIN_SET))
	if cells.is_empty():
		_put(Vector2i.ZERO, {}, i)
		cells[Vector2i.ZERO]["set"] = plain_set
		entrance = Vector2i.ZERO
		count -= 1
		anchors = made[i]
	var from: Array = anchors
	for k in count:
		var options := _frontier(from, valid).filter(func(o: Array) -> bool:
			return _fits(o[0] + STEP[o[1]], 15))
		if options.is_empty():
			if from != anchors:
				from = anchors
				options = _frontier(from, valid).filter(func(o: Array) -> bool:
					return _fits(o[0] + STEP[o[1]], 15))
			if options.is_empty():
				return
		var o: Array = _weighted(options, tags)
		var at: Vector2i = o[0] + STEP[o[1]]
		_put(at, {}, i)
		cells[at]["set"] = plain_set
		_link(o[0], o[1])
		from = made[i] if branch else [at]


func _weighted(options: Array, tags: Dictionary) -> Array:
	var total := 0
	for o: Array in options:
		total += maxi(int(tags.get(TAG_WEIGHT[o[1]], 100)), 1)
	var roll := rng.randi_range(0, maxi(total - 1, 0))
	for o: Array in options:
		roll -= maxi(int(tags.get(TAG_WEIGHT[o[1]], 100)), 1)
		if roll < 0:
			return o
	return options[0]


## One tile of the command's set joined to the anchors; an exit (or an entrance after the first tile)
## goes as far from the first tile as it can.
func _attach(i: int, anchors: Array, tags: Dictionary, far: bool) -> void:
	var tile_set := int(tags.get(TAG_SET, MAIN_SET))
	var exits := int(tags.get(TAG_TYPE, 0))
	if cells.is_empty():  # the first tile of the layout, wherever its command stands in the tree
		var first := _tiles(tile_set, exits, 0)
		if not first.is_empty():
			_put(Vector2i.ZERO, _pick(first), i)
			entrance = Vector2i.ZERO
		return
	var options: Array = []
	for o: Array in _frontier(anchors, 15):
		var at: Vector2i = o[0] + STEP[o[1]]
		var fit := _tiles(tile_set, exits, int(BACK[o[1]])).filter(func(t: Dictionary) -> bool:
			return _fits(at, int(t["exits"])) and _room_for(at, int(t["exits"]) & ~int(BACK[o[1]])))
		if not fit.is_empty():
			options.append([o, fit])
	if options.is_empty():
		return
	var chosen: Array
	if far:
		var depth := _depths()
		options.sort_custom(func(a: Array, b: Array) -> bool:
			return int(depth.get(a[0][0], 0)) > int(depth.get(b[0][0], 0)))
		chosen = options[0]
	else:
		chosen = options[rng.randi_range(0, options.size() - 1)]
	var o: Array = chosen[0]
	var at: Vector2i = o[0] + STEP[o[1]]
	_put(at, _pick(chosen[1]), i)
	_link(o[0], o[1])


## A fixed tile's other exits need a free or plain cell beyond them.
func _room_for(at: Vector2i, others: int) -> bool:
	for d: int in DIRS:
		if others & d and _fixed(at + STEP[d]) and not (_exits_of(at + STEP[d]) & int(BACK[d])):
			return false
	return true


func _depths() -> Dictionary:
	var depth := {entrance: 0}
	var queue: Array = [entrance]
	while not queue.is_empty():
		var at: Vector2i = queue.pop_front()
		for d: int in DIRS:
			var m: Vector2i = at + STEP[d]
			if int(cells[at]["links"]) & d and cells.has(m) and not depth.has(m):
				depth[m] = int(depth[at]) + 1
				queue.append(m)
	return depth


## Every exit of a fixed tile leads somewhere: into the cell beyond it, or a new plain cell (a dead end).
func _close_exits() -> void:
	var fixed: Array = cells.keys().filter(func(at: Vector2i) -> bool: return _fixed(at))
	for at: Vector2i in fixed:
		for d: int in DIRS:
			if not (_exits_of(at) & d) or int(cells[at]["links"]) & d:
				continue
			var m: Vector2i = at + STEP[d]
			if not cells.has(m):
				_put(m, {}, int(cells[at]["cmd"]))
			if not _fixed(m) or _exits_of(m) & int(BACK[d]):
				_link(at, d)
	# a plain cell next to a fixed tile's exit is linked to it above; plain neighbours stay walled


func _superset(tile_set: int, links: int) -> Array:
	var best: Array = []
	var extra := 99
	for t: Dictionary in gen.get("tiles", []):
		var x := int(t.get("exits", 0))
		if not _fits_one(t) or x & links != links or x == 0 or (int(t.get("tile_set", 0)) != tile_set and int(t.get("tile_set", 0)) != MAIN_SET):
			continue
		var n := _bits(x & ~links)
		if n < extra:
			extra = n
			best = []
		if n == extra:
			best.append(t)
	return best


static func _bits(x: int) -> int:
	var n := 0
	while x:
		n += x & 1
		x >>= 1
	return n


func _place() -> Array:
	var size_x := float(gen.get("tags", {}).get(TAG_TILE_X, 240))
	var size_y := float(gen.get("tags", {}).get(TAG_TILE_Y, 240))
	var placed: Array = []
	for at: Vector2i in cells:
		var c: Dictionary = cells[at]
		var tile: Dictionary = c["tile"]
		if bool(tile.get("void", false)):
			continue
		var kind := -1  # the kind of command that placed a fixed tile (an entrance, a room, an exit)
		if not tile.is_empty() and int(c["cmd"]) >= 0:
			kind = int(gen.get("commands", [])[int(c["cmd"])].get("kind", -1))
			if kind == KIND_ENTRANCE_EXIT:  # its two tiles: the entrance, and the exit placed last
				kind = KIND_EXIT if c.has("exit") else KIND_ENTRANCE
		if tile.is_empty():
			var links := int(c["links"])
			var options := _tiles(int(c["set"]), links, 0)
			if options.is_empty():
				options = _tiles(MAIN_SET, links, 0)
			if options.is_empty():
				options = (gen.get("tiles", []) as Array).filter(func(t: Dictionary) -> bool:
					return int(t.get("exits", 0)) == links and _fits_one(t))
			if options.is_empty():  # no tile with exactly these exits: the fewest extra ones (walled by filler)
				options = _superset(int(c["set"]), links)
			tile = _pick(options)
			if tile.is_empty():
				failed.append("no tile with exits %d" % links)
				continue
			c["tile"] = tile
		placed.append_array(_entries(tile, at, size_x, size_y, area, kind))
	# a loose side (loose_sides: a floor reaching a side with no exit, the entrance's west) with no
	# cell beyond gets a tile whose one exit faces it, a dead end (ours), not the filler: the room's
	# floor runs on into it instead of ending in the void
	for e: Dictionary in placed.duplicate():
		var loose := int((cells[e["cell"]]["tile"] as Dictionary).get("loose", 0))
		for d: int in DIRS:
			var beyond: Vector2i = (e["cell"] as Vector2i) + STEP[d]
			if loose & d == 0 or cells.has(beyond):
				continue
			var back: int = BACK[d]
			var options := _tiles(MAIN_SET, back, 0)
			if options.is_empty():
				options = (gen.get("tiles", []) as Array).filter(func(t: Dictionary) -> bool:
					return int(t.get("exits", 0)) == back)
			var cap := _pick(options)
			if cap.is_empty():
				continue
			cells[beyond] = {"links": back, "tile": cap, "set": int(cap.get("tile_set", MAIN_SET)), "cmd": -1}
			for ce: Dictionary in _entries(cap, beyond, size_x, size_y, area, -1):
				ce["cap"] = true
				placed.append(ce)
	var filler: Array = (gen.get("tiles", []) as Array).filter(func(t: Dictionary) -> bool:
		return int(t.get("exits", 0)) == 0)
	if not filler.is_empty():
		var border := {}
		for at: Vector2i in cells:
			for dx in [-1, 0, 1]:
				for dy in [-1, 0, 1]:
					var m: Vector2i = at + Vector2i(dx, dy)
					if not cells.has(m):
						border[m] = true
		for m: Vector2i in border:
			var t := _pick(filler)
			for e: Dictionary in _entries(t, m, size_x, size_y, area, -1):  # a custom filler: its cells
				e["filler"] = true
				placed.append(e)
	return placed
