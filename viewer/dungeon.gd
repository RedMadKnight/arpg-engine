class_name Dungeon
extends RefCounted
## Our own layout of a generated world (a dungeon laid out when it is entered) from its generator as
## d3sno 0.32 reads it: tiles with their exits (1 N, 2 S, 4 E, 8 W), tile set, scene and weight, and a
## tree of commands (an entrance, a hub, spokes, rooms, a select, an exit) with their tags. The game's
## own algorithm is not in the data; this one is ours. It works on a grid of cells one tile wide: the
## commands run in order, each growing from the cells its parent made, a tile of a fixed set (an
## entrance, a room, an exit) keeps its exits, and every other cell becomes a tile of the main set whose
## exits are exactly the cell's links. Empty cells next to the layout get a border tile where a placed
## scene's Border tags ask for one (braki2 191).
## The game's rules (D3_opis braki 36) followed so far: a command's Chance and a select's Select Num +
## Delta children by weight; Room Count + Delta rooms (spokes likewise), each room's tile type decided
## first (Tile Type or one of its alts), a direction by the command's weights, then a parent uniform
## among the eligible tiles; an entrance or an exit attached the same way (not the farthest), with
## Retry Anywhere; a hub laid as a ring round a length by width rectangle; Remove Dead Ends; a failed
## command throws the whole layout away (up to 100 attempts); scenes picked visiting the cells in a
## random order (fixed tiles too, among the tiles of their type), by weight (0 never), Min Frequency
## first and a scene beside itself weight 1 (both for weights above 1), Max Frequency kept, the attempt
## failed when no candidate weighs anything (braki2 135).
## Patch Exits' dead-end caps, Fix Repeats, the swastika check and Transition tags (braki2 191). Not
## yet: Max Exit Cnt, Start Group Num, Spoke No Repeat Types / Connect End, the free-chain check of a
## spoke, label rules, special-tile spacing, a command's search for a transition tile; plain cells still
## take their exits from their links at the end (the game decides a tile's type when it is placed).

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
const KIND_REMOVE_DEAD_ENDS := 5
const KIND_GROUP := 9
const KIND_SELECT := 10
const KIND_ENTRANCE_EXIT := 11  # an entrance now, its exit once the rest is laid (the rifts' levels)
const KIND_CUSTOM := 13         # a custom tile joined to the layout (Pandemonium Fortress 2's way on)
const KIND_PERIMETER := 15       # the open ground's commands (fields worlds: moors, bogs, rift exteriors)
const KIND_FIELDS := 16
const KIND_CHOKEPOINT := 18
const KIND_SUB_ENTRANCE_EXIT := 19
const KIND_SUB_RANDOM := 20
const KIND_NUBS := 22
const KIND_PERIMETER_NUBS := 23
# what a command's tile leads to: World To Choose (a marker's tag) -> the tags of the world, of the entrance's
# number there and of its level area; 2 the world before, 3 the one after
const TAG_LEADS := {2: [0xd0020, 0xd0052, 0xd0a55], 3: [0xd0010, 0xd0053, 0xd0a54]}

## The worlds a command names for its tile's portals: its own (TAG_LEADS), else the nearest group's it is in.
static func leads_of(commands: Array, cmd: int) -> Dictionary:
	var leads := {}
	var turns := 0
	while cmd >= 0 and cmd < commands.size() and turns < commands.size():
		var ctags: Dictionary = commands[cmd].get("tags", {})
		for choose: int in TAG_LEADS:
			if not leads.has(choose) and int(ctags.get(TAG_LEADS[choose][0], -1)) > 0:
				leads[choose] = (TAG_LEADS[choose] as Array).map(func(k: int) -> int: return int(ctags.get(k, -1)))
		cmd = int(commands[cmd].get("parent", -1))
		turns += 1
	return leads


## What the groups say, where those that name any agree, for the tiles no command placed (the ramparts' doors on to the
## Stonefort stand in plain rooms).
static func leads_of_groups(commands: Array) -> Dictionary:
	var leads := {}
	var differ := {}
	for i in commands.size():
		if int(commands[i].get("kind", -1)) == KIND_GROUP:
			var own := leads_of(commands, i)
			for choose: int in own:
				if not leads.has(choose):
					leads[choose] = own[choose]
				elif leads[choose][0] != own[choose][0]:
					differ[choose] = true
	for choose: int in differ:
		leads.erase(choose)
	return leads


## A part's own weather or music (tag 0xd0019, 0xd0012): that of the nearest group its command is in; for a tile
## no command placed (ours) what the groups in no other group say, where they agree; else the generator's. 0 none.
const TAG_WEATHER := 0xd0019
const TAG_MUSIC := 0xd0012
static func own_of(gen_data: Dictionary, cmd: int, tag: int) -> int:
	var commands: Array = gen_data.get("commands", [])
	var turns := 0
	var from := cmd
	while from >= 0 and from < commands.size() and turns < commands.size():
		var here := int((commands[from].get("tags", {}) as Dictionary).get(tag, -1))
		if here > 0:
			return here
		from = int(commands[from].get("parent", -1))
		turns += 1
	if cmd < 0:
		var said := {}
		for c: Dictionary in commands:
			if int(c.get("kind", -1)) == KIND_GROUP and int(c.get("parent", -1)) < 0:
				said[int((c.get("tags", {}) as Dictionary).get(tag, -1))] = true
		if said.size() == 1 and int(said.keys()[0]) > 0:
			return said.keys()[0]
	return maxi(int((gen_data.get("tags", {}) as Dictionary).get(tag, 0)), 0)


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
const TAG_CHANCE := 0xf9140       # Chance (float, default 1)
const TAG_SELECT_NUM := 0xf8010   # Select Num (default 1)
const TAG_SELECT_DELTA := 0xf8011 # Select Delta
const TAG_ROOMS_DELTA := 0xf800f  # Room Count Delta
const TAG_TYPE_ALTS := [0xfb000, 0xfb001, 0xfb002]  # Tile Type Alt 1 to 3
const TAG_RETRY_ANYWHERE := 0xf9200  # (default 1)
const TAG_HUB_DELTA := 0xf8008
const TAG_LENGTH_DELTA := 0xf8023
const TAG_WIDTH_DELTA := 0xf8025
const TAG_ALLOW_ROTATION := 0xf8026  # (default 1)
const TAG_FLEXIBLE := 0xf8027
const TAG_SPECIAL_TILES := [0xf9000, 0xf9001, 0xf9002]  # Add Special Tile 1 to 3 (a tile set; 100 none)
const TAG_DEAD_END_MAX_NUM := 0xf8009
const TAG_DEAD_END_MAX_LEN := 0xf800a
const TAG_JOIN_DEAD_ENDS := 0xf801f
const TAG_JOIN_FIRST_DEAD_END := 0xf8020
const TAG_MIN_FREQUENCY := 0xf0100  # a tile's (default -1: none)
const TAG_MAX_FREQUENCY := 0xf0101
const MUST_HAVE := 1000000  # added to a tile's weight while it is used fewer times than its Min Frequency
const ATTEMPTS := 100
const TAG_TILE_X := 0xd0002
const TAG_TILE_Y := 0xd0003
const TAG_STITCH_X := 0xd0029  # the side of a cell of a custom-1 tile's grid (its scenes' size)
const TAG_STITCH_Y := 0xd0030
const TILE_SIDE := 200  # a generator without them: its tiles' side (Zoltun Kulle's ruins and archives, the only ones)
# a tile's Special Tile Type (0 an encounter, 1 the critical path; -1 none) and its least spacing from each type
const TAG_SPECIAL := 0xf0200
const TAG_SPACING := [0xf0201, 0xf0202]
const TAG_MIN_DISTANCE := 0xf8016
const TAG_LENGTH := 0xf8022
const TAG_WIDTH := 0xf8024
const TAG_CHOKE_TYPE := 0xf0300  # a tile's Chokepoint Type: 0 the way through runs N-S, 1 E-W (-1 none)
const TAG_SCENE_X := 0xf0102     # a tile's Scene Size X, Y: the layout cells its scene covers (default 1)
const TAG_SCENE_Y := 0xf0103
const TAG_EDGE := 0xf9130         # Edge Type (a perimeter's: 2)
const TAG_LABEL := 0xf9500
const TAG_SHAPE_PARAM := 0xf9310
const TAG_ENTRANCE_LABEL := 0xf9600
const TAG_EXIT_LABEL := 0xf9601
const TILE_EDGE := {N: 0xf000e, S: 0xf000f, E: 0xf0010, W: 0xf0011}  # a tile's Edge Type N, S, E, W
## a tile's Border N, NE, E, SE, S, SW, W, NW tags (a tile set, 0 none) and the cell each asks for
## (braki2 191: N is -x, E +y)
const TAG_BORDERS := [[0xf0001, Vector2i(-1, 0)], [0xf0002, Vector2i(-1, 1)], [0xf0003, Vector2i(0, 1)],
		[0xf0004, Vector2i(1, 1)], [0xf0005, Vector2i(1, 0)], [0xf0006, Vector2i(1, -1)], [0xf0007, Vector2i(0, -1)],
		[0xf0008, Vector2i(-1, -1)]]
const TAG_TRANSITION := {N: 0xf0009, E: 0xf000a, S: 0xf000b, W: 0xf000c}  # a tile's Transition N, E, S, W (a tile set)
const TAG_DEAD_END_CAP := 0xf000d  # a tile that caps a patched exit
const TAG_PATCH_EXITS := 0xd0042   # the generator's: Patch Exits
const TAG_FIX_REPEATS := 0xd0050   # Fix Repeats
const TAG_REPEATS_SET := 0xd0051   # Repeats Tile Set
const TAG_SWASTIKAS := 0xd0056     # Check For Swastikas
const REPEATS := -2                # the made list of the tiles Fix Repeats adds (no command of its own)
const MAIN_SET := 100

var gen: Dictionary
var rng := RandomNumberGenerator.new()
var cells: Dictionary = {}    # Vector2i -> {"links": bits, "tile": Dictionary or {}, "set": int, "cmd": int}
var made: Dictionary = {}     # command index -> Array of Vector2i
var entrance := Vector2i.ZERO
var area := 0
var failed: Array = []        # names of commands that could not place their tiles
var short: Array = []         # names of spokes laid short or without their end: laid again too, but rather one of these than a failed one
var late_exits: Array = []    # entrance-and-exit commands whose exit is placed at the end
## An open bounty's required scene (braki2 136): its Scene handle (-1 none), the type (exits) and tile
## set of the tile that has it (the bounty tile; bounty_exits 0: none), whether a select was forced to
## it and whether it is placed.
var required_scene := -1
var bounty_exits := 0
var bounty_set := 0
var bounty_selected := false
var required_placed := false


## The placed scenes ([{"handle", "position", "area"}]) for world_info, and a report. `required`: the
## Scene handle an open bounty needs in this world (-1 none; braki2 136): the select child of its
## tile's type and set is forced first, and the first cell of that type and set that may take it does.
static func generate(generator: Dictionary, seed_value: int, tries := ATTEMPTS, required := -1) -> Dictionary:
	var best: Dictionary = {}
	var all_tiles: Array = generator.get("tiles", [])
	for i in all_tiles.size():  # (before anything is laid: _entry_key, _same_type)
		(all_tiles[i] as Dictionary)["entry"] = i
	for attempt in tries:
		var d := Dungeon.new()
		d.gen = generator
		d.rng.seed = seed_value + attempt * 7919
		d._bounty_tile(required)
		var placed := d._run()
		var result := {"placed": placed, "failed": d.failed, "seed": d.rng.seed, "cells": d.cells.size(),
				"attempt": attempt}
		result["short"] = d.short.size()
		if d.failed.is_empty() and d.short.is_empty():
			return result
		if best.is_empty() or d.failed.size() < best["failed"].size() \
				or d.failed.size() == best["failed"].size() and d.short.size() < int(best["short"]):
			best = result
	return best


## The bounty tile of `required` (a Scene handle): the type and set of the generator's tile with that
## scene, the whole list walked and the last such entry kept (braki2 234; custom tiles left out: ours);
## a type of 0 (none defined) leaves the rule out.
func _bounty_tile(required: int) -> void:
	required_scene = required
	if required <= 0:
		return
	for t: Dictionary in gen.get("tiles", []):
		if int(t.get("handle", 0)) == required and int(t.get("custom", 0)) == 0:
			bounty_exits = int(t.get("exits", 0))
			bounty_set = int(t.get("tile_set", 0))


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
	if commands.any(func(o: Dictionary) -> bool: return int(o.get("kind", -1)) == KIND_FIELDS):
		return _run_open(commands)
	var laid_by_commands := commands.any(func(o: Dictionary) -> bool: return int(o.get("kind", -1)) in [
			KIND_ROOMS, KIND_ENTRANCE, KIND_EXIT, KIND_HUB, KIND_SPOKE, KIND_ENTRANCE_EXIT])
	for i: int in tree_order(commands):
		var c: Dictionary = commands[i]
		var tags: Dictionary = c.get("tags", {})
		var parent := int(c.get("parent", -1))
		if skipped.has(i) or skipped.has(parent) or int(tags.get(TAG_ENABLED, 1)) == 0:  # (a select's others)
			skipped[i] = true
			continue
		if float(tags.get(TAG_CHANCE, 1.0)) < 1.0 and rng.randf() > float(tags.get(TAG_CHANCE, 1.0)):
			skipped[i] = true  # its Chance not met: it and its children are left out
			continue
		made[i] = []
		var rooms := int(tags.get(TAG_ROOMS, 1)) + rng.randi_range(0, maxi(int(tags.get(TAG_ROOMS_DELTA, 0)), 0))
		match int(c.get("kind", -1)):
			KIND_SELECT:
				_select(i, commands, skipped)
			KIND_ENTRANCE:
				_entrance(i, tags, _anchors(i, commands))
			KIND_HUB:
				_hub(i, _anchors(i, commands), tags)
				if made[i].is_empty():
					failed.append(String(c.get("name", "")))
			KIND_SPOKE:
				_grow(i, _anchors(i, commands), rooms, tags, false)
				if (made[i] as Array).size() < rooms:  # (no room for the whole of it, as with rooms)
					short.append(String(c.get("name", "")))
			KIND_ROOMS:
				for k in rooms:
					var before := (made[i] as Array).size()
					_attach(i, _anchors(i, commands), tags, false)
					if (made[i] as Array).size() == before:
						failed.append(String(c.get("name", "")))
						break
			KIND_EXIT:
				_attach(i, _anchors(i, commands), tags, false, true)
			KIND_REMOVE_DEAD_ENDS:
				_remove_dead_ends(tags)
			KIND_ENTRANCE_EXIT:
				_entrance(i, {TAG_SET: int(tags.get(TAG_ENTRANCE_SET, 200))}, _anchors(i, commands))
				late_exits.append(i)
			KIND_CUSTOM:
				if not laid_by_commands and cells.is_empty():
					_lay_alone(i, tags)
				else:
					_attach_custom(i, _anchors(i, commands), tags)
		if (c.get("kind", -1) in [KIND_ENTRANCE, KIND_EXIT, KIND_ENTRANCE_EXIT] \
				or c.get("kind", -1) == KIND_CUSTOM) \
				and made[i].is_empty():
			failed.append(String(c.get("name", "")))
	# (a failed command fails the attempt: generate lays the whole layout again, ATTEMPTS times, and
	# keeps the least failed one only when none succeeds)
	for i: int in late_exits:  # the exit of an entrance-and-exit, as far as the layout goes
		var before := (made[i] as Array).size()
		var tags: Dictionary = commands[i].get("tags", {})
		var tips := {}  # the ends of spokes that have tiles of their own to end in stay free, while they can
		for k: int in made:
			if k >= 0 and int(commands[k].get("kind", -1)) == KIND_SPOKE and not (made[k] as Array).is_empty() \
					and not _ends(commands[k].get("tags", {})).is_empty():
				tips[made[k][-1]] = true
		var exit_tags := {TAG_SET: int(tags.get(TAG_EXIT_SET, 300))}
		_attach(i, cells.keys().filter(func(at: Vector2i) -> bool: return not tips.has(at)), exit_tags, true)
		if (made[i] as Array).size() == before and not tips.is_empty():
			_attach(i, cells.keys(), exit_tags, true)
		if (made[i] as Array).size() == before:
			failed.append(String(commands[i].get("name", "")) + " (exit)")
		else:
			cells[made[i][-1]]["exit"] = true
	if laid_by_commands:  # (a lone custom tile's outer ways lead nowhere: nothing is grown beyond them)
		_close_exits()
		var gtags: Dictionary = gen.get("tags", {})
		if int(gtags.get(TAG_FIX_REPEATS, 0)) != 0 and int(gtags.get(TAG_REPEATS_SET, 0)) != 0:
			_fix_repeats(int(gtags[TAG_REPEATS_SET]))
			_close_exits()
		if int(gtags.get(TAG_SWASTIKAS, 0)) != 0 and _has_swastika():
			failed.append("swastika")
		for i: int in made:
			if i >= 0 and int(commands[i].get("kind", -1)) == KIND_SPOKE and _end_lost(i, commands):
				short.append(String(commands[i].get("name", "")) + " (end)")
	area = _base_area(commands)
	for i: int in made:
		if i >= 0:
			for at: Vector2i in made[i]:
				areas[at] = _area_of(i, commands)
	_spread_areas()
	return _place()


## The cells no command laid (Fix Repeats' and the dead ends behind them) take the Level Area of the
## tile they are joined to, on from those that have one.
func _spread_areas() -> void:
	var reached: Array = cells.keys().filter(func(at: Vector2i) -> bool: return areas.has(at))
	var k := 0
	while k < reached.size():
		var at: Vector2i = reached[k]
		k += 1
		for d: int in DIRS:
			var next: Vector2i = at + STEP[d]
			if int(cells[at]["links"]) & d and cells.has(next) and not areas.has(next):
				areas[next] = areas[at]
				reached.append(next)


## The Level Area a command lays its tiles in: its own, else that of the nearest command above it that
## names one (Westmarch's far half is its first group's area, the half with the way in the inner
## group's); the base area when none does.
func _area_of(i: int, commands: Array) -> int:
	var turns := 0
	while i >= 0 and i < commands.size() and turns < commands.size():
		var tags: Dictionary = commands[i].get("tags", {})
		if int(tags.get(TAG_AREA, 0)) > 0:
			return int(tags[TAG_AREA])
		i = int(commands[i].get("parent", -1))
		turns += 1
	return area


## The Level Area of what no command laid (dead ends, border tiles) with none beside it: that of the
## first group run (in the tree's order) that names one.
func _base_area(commands: Array) -> int:
	for i: int in tree_order(commands):
		if made.has(i) and int((commands[i].get("tags", {}) as Dictionary).get(TAG_AREA, 0)) > 0:
			return int(commands[i]["tags"][TAG_AREA])
	return 0


## An open world (commands Add Fields, Add Chokepoint, Add Perimeter, Substitute ...: the moors, the
## bogs, the rifts' exteriors). The game's way of laying one is not in the data; ours reads the tiles'
## own tags. Each Add Fields grows a compact patch (its Label kept): Room Count read as its size across in
## cells and Shape Param as the share of that square it fills (ours; the shape types are not told
## apart), a chokepoint is
## a neck Width cells wide and Length long that fields grow from, one at each end: one tile of its Tile Set
## of that size and that way through (Chokepoint Type; the marsh's Nephalem waystone stands on it), its
## sides the border's (their Edge Type) and with no border of its own beside it (Doesn't Generate
## Perimeter), and Add Perimeter rings the ground
## with border cells (the eight cells around it). A cell's tile is one of the main set whose exits are
## its sides with ground beyond and whose Edge Type tags (N, S, E, W) are the perimeter's edge type on
## the sides shared by two border cells, the set's border-to-ground type on a side shared by a border
## cell and ground (0 on the moors, 3 on the bogs: read off the open inner side of the set's straight
## border tiles) and 0 between ground cells: a straight border (NSW, edges N and S), an outer corner
## (SW, edges S and W) or an inner one (the elbows: all four exits, two edges). A border cell no tile
## fits becomes ground and the ring is drawn again, while that leaves fewer such cells. Substitute Random Tile puts a tile of its set
## (a custom one by the exits of its cells) on a ground cell of its label, Substitute Entrance Exit
## the entrance set's on its entrance label and the exit set's as far away as it can on its exit
## label. Nubs are not grown (ours).
var ground: Dictionary = {}   # Vector2i -> label (the fields' cells and the chokepoints')
var necks: Dictionary = {}    # Vector2i -> the chokepoint's command, of those laid as one tile
var neck_tiles: Array = []    # [its command, its first cell, its tile, the way it runs, its cells]
var no_field: Dictionary = {} # the cells beside those necks no field may take (their border's)
var areas: Dictionary = {}    # Vector2i -> the Level Area of the command that laid it
var ring_edge := 2
var inner_edge := 0  # the set's edge type between a border cell and ground


func _run_open(commands: Array) -> Array:
	var skipped := {}
	var later: Array = []
	for i: int in tree_order(commands):
		var c: Dictionary = commands[i]
		var tags: Dictionary = c.get("tags", {})
		var parent := int(c.get("parent", -1))
		if skipped.has(i) or skipped.has(parent) or int(tags.get(TAG_ENABLED, 1)) == 0:
			skipped[i] = true
			continue
		made[i] = []
		match int(c.get("kind", -1)):
			KIND_SELECT:
				_select(i, commands, skipped)
			KIND_ROOMS:
				for k in maxi(int(tags.get(TAG_ROOMS, 1)) + rng.randi_range(0, maxi(int(tags.get(TAG_ROOMS_DELTA, 0)), 0)), 1):
					if not _open_room(i, int(tags.get(TAG_LABEL, -1)), _parent_cells(i, commands)):
						failed.append(String(c.get("name", "")))
						break
			KIND_FIELDS:
				var across := maxi(int(tags.get(TAG_ROOMS, 1)), 1)
				var fill := clampf(float(tags.get(TAG_SHAPE_PARAM, 1.0)), 0.2, 1.0)
				_field(i, maxi(roundi(across * across * fill), 1), across, int(tags.get(TAG_LABEL, -1)),
						_parent_cells(i, commands))
			KIND_CHOKEPOINT:
				if not _neck(i, maxi(int(tags.get(TAG_LENGTH, 2)), 1), maxi(int(tags.get(TAG_WIDTH, 2)), 1),
						_parent_cells(i, commands), int(tags.get(TAG_SET, MAIN_SET))):
					failed.append(String(c.get("name", "")))
			KIND_PERIMETER:
				ring_edge = int(tags.get(TAG_EDGE, 2))
			KIND_SUB_RANDOM, KIND_SUB_ENTRANCE_EXIT:
				later.append(i)
	area = _base_area(commands)
	for i: int in made:
		for at: Vector2i in (made[i] if i >= 0 else []):
			areas[at] = _area_of(i, commands)
	if ground.is_empty():
		failed.append("no fields")
		return []
	for n: Array in neck_tiles:  # a neck no field grew from at one of its ends leads out into nothing
		for at: Vector2i in _mouths(n):
			if not ground.has(at):
				failed.append("a chokepoint's end")
				break
	_ring()
	var placed_at: Array = necks.keys()  # cells taken by a substitute (not taken again)
	for i: int in made:
		if i < 0 or int(commands[i].get("kind", -1)) != KIND_ROOMS:
			continue
		var room_set := int((commands[i].get("tags", {}) as Dictionary).get(TAG_SET, MAIN_SET))
		for at: Vector2i in made[i]:
			var tile := _pick(_tiles(room_set, 15, 0)) if cells.has(at) else {}
			if tile.is_empty():
				failed.append(String(commands[i].get("name", "")))
				break
			cells[at].merge({"tile": tile, "set": room_set, "cmd": i}, true)
			placed_at.append(at)
	var entrance_at := Vector2i(999999, 0)
	for i: int in later:
		var tags: Dictionary = commands[i].get("tags", {})
		if int(commands[i].get("kind")) == KIND_SUB_ENTRANCE_EXIT:
			var a: Array = _substitute(i, int(tags.get(TAG_ENTRANCE_SET, 200)), int(tags.get(TAG_ENTRANCE_LABEL, -1)),
					placed_at, Vector2i(999999, 0), 0)
			if not a.is_empty() and cells.has(a[0]):
				entrance_at = a[0]
				entrance = a[0]
			if _substitute(i, int(tags.get(TAG_EXIT_SET, 300)), int(tags.get(TAG_EXIT_LABEL, -1)), placed_at,
					entrance_at, maxi(int(tags.get(TAG_MIN_DISTANCE, 1)), 1), true).is_empty():
				failed.append(String(commands[i].get("name", "")) + " (exit)")
			if a.is_empty():
				failed.append(String(commands[i].get("name", "")) + " (entrance)")
		else:  # as many as its Room Count (the marsh's four tombs, one of them the right one)
			for n in maxi(int(tags.get(TAG_ROOMS, 1)) + rng.randi_range(0, maxi(int(tags.get(TAG_ROOMS_DELTA, 0)), 0)), 1):
				if _substitute(i, int(tags.get(TAG_SET, MAIN_SET)), int(tags.get(TAG_LABEL, -1)), placed_at,
						entrance_at, 0).is_empty():
					if n == 0:  # (fewer than asked for do: no room or no unused tile for more)
						failed.append(String(commands[i].get("name", "")))
					break
	return _place()


## The cells a command grows from: its parent's (a chokepoint's neck, a field), or none.
func _parent_cells(i: int, commands: Array) -> Array:
	var p := int(commands[i].get("parent", -1))
	while p >= 0:
		if made.has(p) and not (made[p] as Array).is_empty():
			return made[p]
		if int(commands[p].get("kind", -1)) == KIND_GROUP:
			break
		p = int(commands[p].get("parent", -1))
	return []


func _own_count(at: Vector2i, own: Dictionary) -> int:
	var n := 0
	for d: int in DIRS:
		if own.has(at + STEP[d]):
			n += 1
	return n


## An Add Rooms' room on open ground (the Eternal Woods' cave, the snowy forest rifts' piece): one cell
## the fields then grow about, the first at the origin, else beside its parent's cells (any ground's
## without any); its tile, of the command's set and open to all four sides, is laid once the ground is
## (_run_open). False when it finds no place.
func _open_room(i: int, label: int, from: Array) -> bool:
	var options: Array = []
	if ground.is_empty():
		options.append(Vector2i.ZERO)
	for at: Vector2i in (from if not from.is_empty() else ground.keys()):
		for d: int in DIRS:
			var m: Vector2i = at + STEP[d]
			if not ground.has(m) and not no_field.has(m) and not options.has(m):
				options.append(m)
	if options.is_empty():
		return false
	var pick: Vector2i = options[rng.randi_range(0, options.size() - 1)]
	ground[pick] = label
	(made[i] as Array).append(pick)
	return true


## A field: from the free cell beside its parent's cells farthest from the other ground (the sides of a
## neck go two ways), or beside any ground, or the origin; then cell by cell, a free cell beside it
## picked the more often the more of its sides touch the field (a compact patch, ours), never within
## two cells of another field but at its start (two rows of border between them: they meet through
## their necks only).
func _field(i: int, count: int, across: int, label: int, from: Array) -> void:
	var start := Vector2i.ZERO
	var mouth: Array = []  # out of a neck of one tile: its whole end, the free one farthest from the other ground
	for n: Array in neck_tiles:
		if from.is_empty() or (n[4] as Array).has(from[0]):
			var ends := _mouths(n)
			var half := ends.size() / 2
			for end: Array in [ends.slice(0, half), ends.slice(half)] if rng.randi() % 2 == 0 else [ends.slice(half), ends.slice(0, half)]:
				if mouth.is_empty() and not end.any(func(at: Vector2i) -> bool: return ground.has(at) or no_field.has(at)):
					mouth = end
	if not mouth.is_empty():
		start = mouth[0]
	elif not ground.is_empty():
		var base: Array = from if not from.is_empty() else ground.keys()
		var best := -1.0
		for at: Vector2i in base:
			for d: int in DIRS:
				var m: Vector2i = at + STEP[d]
				if ground.has(m) or no_field.has(m):
					continue
				var far := 1e9
				for g: Vector2i in ground:
					if not base.has(g):
						far = minf(far, Vector2(g - m).length())
				var score := far + rng.randf() * 0.5
				if score > best:
					best = score
					start = m
		if best < 0.0:
			return
	var others := {}  # the other fields' cells (not the necks)
	for k: int in made:
		if k != i and int(gen["commands"][k].get("kind", -1)) == KIND_FIELDS:
			for at: Vector2i in made[k]:
				others[at] = true
	var own := {}
	for at: Vector2i in (mouth if not mouth.is_empty() else [start]):
		own[at] = true
		ground[at] = label
		(made[i] as Array).append(at)
	for k in count - own.size():
		var options: Array = []
		var total := 0
		for at: Vector2i in own:
			for d: int in DIRS:
				var m: Vector2i = at + STEP[d]
				if ground.has(m) or no_field.has(m) or options.has(m) or absi(m.x - start.x) >= across or absi(m.y - start.y) >= across:
					continue
				var near := false  # (at the neck's mouth, within two cells of the start, it may)
				for dx in (range(-2, 3) if not mouth.is_empty() or maxi(absi(m.x - start.x), absi(m.y - start.y)) > 2 else []):
					for dy in range(-2, 3):
						if others.has(m + Vector2i(dx, dy)):
							near = true
				if not near:
					options.append(m)
		if options.is_empty():
			return
		var weights: Array = []
		for m: Vector2i in options:
			var w: int = [0, 1, 8, 30, 60][_own_count(m, own)]
			weights.append(w)
			total += w
		var roll := rng.randi_range(0, maxi(total - 1, 0))
		var pick: Vector2i = options[0]
		for j in options.size():
			roll -= int(weights[j])
			if roll < 0:
				pick = options[j]
				break
		own[pick] = true
		ground[pick] = label
		(made[i] as Array).append(pick)


## A chokepoint: a neck `width` cells across and `length` long, out from its parent's cells (or at the
## origin) where it meets no other ground.
## `tile_set`: its one tile's; a set without one of its size leaves it plain ground. False when it finds no
## place.
func _neck(i: int, length: int, width: int, from: Array, tile_set: int) -> bool:
	var options: Array = []
	if from.is_empty():
		from = ground.keys()
	var tiles := {}  # the way it runs -> its tiles
	for d: int in DIRS:
		var size := Vector2i(length, width) if d in [N, S] else Vector2i(width, length)
		tiles[d] = (gen.get("tiles", []) as Array).filter(func(t: Dictionary) -> bool:
			return int(t.get("tile_set", 0)) == tile_set and _scene_size(t) == size and size != Vector2i.ONE \
					and int((t.get("tags", {}) as Dictionary).get(TAG_CHOKE_TYPE, -1)) == (0 if d in [N, S] else 1))
	if ground.is_empty():
		options.append([Vector2i.ZERO, [N, S, E, W][rng.randi_range(0, 3)]])
	else:
		for at: Vector2i in from:
			for d: int in DIRS:
				if not ground.has(at + STEP[d]):
					options.append([at + STEP[d], d])
	_shuffle(options)
	for o: Array in options:
		var d: int = o[1]
		var side: Vector2i = STEP[E] if d in [N, S] else STEP[S]
		var neck: Array = []
		for t in length:
			for w in width:
				neck.append((o[0] as Vector2i) + STEP[d] * t + side * w)
		var beside: Array = []  # two cells either side of it: its border's, and the next field's beyond
		if not (tiles[d] as Array).is_empty():
			for t in length:
				for w: int in [-2, -1, width, width + 1]:
					beside.append((o[0] as Vector2i) + STEP[d] * t + side * w)
			if beside.any(func(at: Vector2i) -> bool: return ground.has(at)) or neck.any(func(at: Vector2i) -> bool: return no_field.has(at)) \
					or not ground.is_empty() and range(width).any(func(w: int) -> bool:
						return not ground.has((o[0] as Vector2i) - STEP[d] + side * w)):  # its whole end on the ground
				continue
		var clear := neck.all(func(at: Vector2i) -> bool:
			if ground.has(at):
				return false
			for dd: int in DIRS:  # no other ground beside it but where it starts
				var m: Vector2i = at + STEP[dd]
				if ground.has(m) and not neck.has(m) and not (from.has(m) and at - m == STEP[d]):
					return false
			return true)
		if clear or ground.is_empty():
			for at: Vector2i in neck:
				ground[at] = -1
				(made[i] as Array).append(at)
			if not beside.is_empty():
				var first: Vector2i = neck[0]
				for at: Vector2i in neck:
					necks[at] = i
					first = Vector2i(mini(first.x, at.x), mini(first.y, at.y))
				for at: Vector2i in beside:
					no_field[at] = true
				neck_tiles.append([i, first, _pick(tiles[d]), d, neck])
			return true
	return false


## The cells before both ends of a neck of one tile: the one end's, then the other's.
func _mouths(n: Array) -> Array:
	var out: Array = []
	var d: int = n[3]
	for way: int in [d, BACK[d]]:
		for at: Vector2i in n[4]:
			if not (n[4] as Array).has(at + STEP[way]):
				out.append(at + STEP[way])
	return out


## The layout cells a tile covers: its Scene Size tags, or a custom room's own grid.
static func _scene_size(t: Dictionary) -> Vector2i:
	if int(t.get("custom", 0)) == 2:
		return t.get("size", Vector2i.ONE)
	var tags: Dictionary = t.get("tags", {})
	return Vector2i(maxi(int(tags.get(TAG_SCENE_X, 1)), 1), maxi(int(tags.get(TAG_SCENE_Y, 1)), 1))


## The border: every free cell among the eight around the ground. Notches (a free cell with ground on
## three sides) are filled first; a border cell no tile fits becomes ground, and the ring is drawn
## again (at most 12 times).
func _ring() -> void:
	inner_edge = _inner_edge()
	var last_bad := 1 << 30
	for pass_ in 12:
		var grew := true
		while grew:
			grew = false
			for at: Vector2i in _around(_open_ground()):
				var n := 0
				var lab := -1
				if necks.has(at) or no_field.has(at):
					continue
				for d: int in DIRS:
					if ground.has(at + STEP[d]):
						n += 1
						lab = int(ground[at + STEP[d]])
						areas[at] = int(areas.get(at + STEP[d], area))
				if n >= 3 or n == 2 and (ground.has(at + STEP[N]) and ground.has(at + STEP[S]) \
						or ground.has(at + STEP[E]) and ground.has(at + STEP[W])):
					ground[at] = lab
					grew = true
		var open := _open_ground()
		var ring := _around(open)
		for at: Vector2i in necks:
			ring.erase(at)
		var bad: Array = []
		cells.clear()
		for n: Array in neck_tiles:
			for at: Vector2i in n[4]:
				cells[at] = {"links": 15, "tile": n[2] if at == n[1] else {"void": true}, "set": MAIN_SET, "cmd": n[0]}
		for at: Vector2i in open:
			var want := {}
			for d: int in DIRS:
				want[d] = inner_edge if ring.has(at + STEP[d]) else 0
			cells[at] = {"links": 15, "tile": {}, "set": MAIN_SET, "cmd": -1, "want": want}
		for at: Vector2i in ring:
			var exits := 0
			var want := {}
			for d: int in DIRS:
				var m: Vector2i = at + STEP[d]
				want[d] = 0
				if open.has(m):
					exits |= d
					want[d] = inner_edge
				elif necks.has(m) or ring.has(m) and _one_border(at, m, open):
					exits |= d
					want[d] = ring_edge
			cells[at] = {"links": exits, "tile": {}, "set": MAIN_SET, "cmd": -1, "want": want, "ring": true}
		for at: Vector2i in cells:
			var c: Dictionary = cells[at]
			if c.has("want") and _open_tiles(int(c["links"]), c["want"]).is_empty():
				bad.append(at)
		if bad.is_empty() or pass_ == 11 or bad.size() >= last_bad:
			break
		last_bad = bad.size()
		for at: Vector2i in bad:
			if cells[at].has("ring") and not no_field.has(at):
				ground[at] = -1
	for at: Vector2i in cells:
		var c: Dictionary = cells[at]
		if not c.has("want"):  # a neck's own tile
			continue
		var options := _open_tiles(int(c["links"]), c["want"])
		if options.is_empty():  # the exits alone, or the fewest extra ones
			options = _tiles(MAIN_SET, int(c["links"]), 0)
		if options.is_empty():
			options = _superset(MAIN_SET, int(c["links"]))
		c["tile"] = _pick(options)
		if (c["tile"] as Dictionary).is_empty():
			failed.append("no tile with exits %d" % int(c["links"]))
			c["tile"] = {"void": true}


## The ground but for the necks of one tile.
func _open_ground() -> Dictionary:
	if necks.is_empty():
		return ground
	var out := {}
	for at: Vector2i in ground:
		if not necks.has(at):
			out[at] = ground[at]
	return out


## Whether two border cells side by side are of one border: some ground touches both. The borders of two
## fields back to back (either side of a neck) do not run into each other.
static func _one_border(a: Vector2i, b: Vector2i, open: Dictionary) -> bool:
	for dx in [-1, 0, 1]:
		for dy in [-1, 0, 1]:
			var m := a + Vector2i(dx, dy)
			if open.has(m) and maxi(absi(m.x - b.x), absi(m.y - b.y)) <= 1:
				return true
	return false


## A laid cell's label: its own (ground), or a ground neighbour's of the eight (border; a corner
## touches ground across its diagonal), one with a label first.
func _label_near(at: Vector2i) -> int:
	if ground.has(at):
		return int(ground[at])
	var out := -1
	for dx in [-1, 0, 1]:
		for dy in [-1, 0, 1]:
			var m: Vector2i = at + Vector2i(dx, dy)
			if ground.has(m) and out < 0:  # (a -1 is replaced by a later label)
				out = int(ground[m])
	return out


static func _around(of: Dictionary) -> Dictionary:
	var out := {}
	for at: Vector2i in of:
		for dx in [-1, 0, 1]:
			for dy in [-1, 0, 1]:
				var m: Vector2i = at + Vector2i(dx, dy)
				if not of.has(m):
					out[m] = true
	return out


## The main set's plain tiles with these exits whose edge type on each open side is `want`'s.
func _open_tiles(exits: int, want: Dictionary) -> Array:
	return (gen.get("tiles", []) as Array).filter(func(t: Dictionary) -> bool:
		if int(t.get("tile_set", 0)) != MAIN_SET or int(t.get("custom", 0)) != 0 or int(t.get("exits", 0)) != exits:
			return false
		var tt: Dictionary = t.get("tags", {})
		for d: int in DIRS:
			if exits & d and int(tt.get(TILE_EDGE[d], 0)) != int(want[d]):
				return false
		return true)


## The set's border-to-ground edge type: on a straight border tile (three exits, the two along the
## border of the perimeter's type), the type of its third, inner side; 0 if it has none.
func _inner_edge() -> int:
	var seen := {}
	for t: Dictionary in gen.get("tiles", []):
		var x := int(t.get("exits", 0))
		if int(t.get("tile_set", 0)) != MAIN_SET or _bits(x) != 3:
			continue
		var tt: Dictionary = t.get("tags", {})
		for d: int in DIRS:
			var along: int = 15 & ~d & ~int(BACK[d])
			if x & d and x & along == along and int(tt.get(TILE_EDGE[d], 0)) != ring_edge:
				var v := int(tt.get(TILE_EDGE[d], 0))
				seen[v] = int(seen.get(v, 0)) + 1
	var best := 0
	var most := 0
	for v: int in seen:
		if int(seen[v]) > most:
			most = int(seen[v])
			best = v
	return best


## A tile of `tile_set` put in place of laid cells: a plain one on a laid cell of the label (any label
## for -1) whose exits it matches; a custom one (an entrance's, an exit's: one scene of several cells, its
## cells of set 600 being those the scene covers) as a room the border widens into (_room_at); one that fits
## nowhere so by its cells that have a scene, each on a laid cell with its exits,
## border cells first, beside ground of the label (its cells without a scene keep theirs; ours). A border cell first for a plain one too. `far`: the farthest
## from `from` at least `least` cells away, else any. Returns the cells it took.
func _substitute(i: int, tile_set: int, label: int, taken: Array, from: Vector2i, least: int, far := false) -> Array:
	if not (gen.get("tiles", []) as Array).any(func(t: Dictionary) -> bool: return int(t.get("tile_set", 0)) == tile_set):
		return [Vector2i(999999, 0)]  # no such tiles here (a rift's piece: its ways are the rift level's)
	var options: Array = []  # [score, {cell: tile}]
	var rooms: Array = []    # the same, of rooms (_room_at)
	var light: Array = []    # the same, of tiles that can never be picked as a scene (_weightless): the last resort
	var some_weigh := not _set_weightless(tile_set)
	for t: Dictionary in gen.get("tiles", []):
		if int(t.get("tile_set", 0)) != tile_set or _used_up(t):
			continue
		var into := light if some_weigh and _weightless(t) else options
		if int(t.get("custom", 0)) == 0 and _scene_size(t) != Vector2i.ONE:  # a scene of several cells: on open
			for at: Vector2i in cells:  # ground, clear of the border
				var over := {}
				for x in _scene_size(t).x:
					for y in _scene_size(t).y:
						var m := at + Vector2i(x, y)
						if ground.has(m) and cells.has(m) and not necks.has(m) and not taken.has(m) \
								and (label < 0 or _label_near(m) == label) \
								and (cells[m]["want"] as Dictionary).values().all(func(e: int) -> bool: return e == 0):
							over[m] = t if m == at else {"void": true}
				if over.size() == _scene_size(t).x * _scene_size(t).y:
					into.append([at, over])
			continue
		if int(t.get("custom", 0)) == 0:
			for at: Vector2i in cells:
				var c: Dictionary = cells[at]
				if taken.has(at) or label >= 0 and _label_near(at) != label:
					continue
				if int(t.get("exits", 0)) == int(c["links"]):
					into.append([at, {at: t}])
			continue
		var width := maxi((t.get("size", Vector2i.ONE) as Vector2i).x, 1)
		var subs: Array = t.get("cells", [])
		if _scene_size(t) != Vector2i.ONE:
			for near: Vector2i in cells:
				if not cells[near].has("ring") or label >= 0 and _label_near(near) != label:
					continue
				for j in subs.size():
					var room := _room_at(t, near - Vector2i(j % width, j / width), taken)
					if not room.is_empty() and not rooms.any(func(o: Array) -> bool: return o[1] == room):
						rooms.append([near, room])
			if subs.filter(func(sc: Dictionary) -> bool: return not String(sc.get("scene", "")).is_empty()).size() == 1:
				continue  # (its one scene covers all its cells: nowhere else)
		for at: Vector2i in cells:
			var put := {}
			var ok := true
			var near_label := label < 0
			for j in subs.size():
				var sc: Dictionary = subs[j]
				if int(sc.get("enabled", 0)) == 0 or String(sc.get("scene", "")).is_empty():
					continue
				var pos: Vector2i = at + Vector2i(j % width, j / width)
				var c: Dictionary = cells.get(pos, {})
				if c.is_empty() or taken.has(pos) or int(sc.get("exits", 0)) != int(c["links"]):
					ok = false
					break
				if label >= 0 and _label_near(pos) == label:
					near_label = true
				if not String(sc.get("scene", "")).is_empty():
					put[pos] = sc
			if ok and near_label and not put.is_empty():
				options.append([put.keys()[0], put])
	if options.is_empty() and rooms.is_empty():
		options = light  # (laid, it fails the attempt: another is made)
	if required_scene > 0 and not cells.values().any(func(c: Dictionary) -> bool:
			return int((c["tile"] as Dictionary).get("handle", -1)) == required_scene):
		# an open bounty's scene before the set's others (the coast's tower among its plain clearings)
		var wanted := (options + rooms).filter(func(o: Array) -> bool:
			return (o[1] as Dictionary).values().any(func(t: Dictionary) -> bool:
				return int(t.get("handle", -1)) == required_scene))
		if not wanted.is_empty():
			options = wanted
			rooms = []
	var on_border := options.filter(func(o: Array) -> bool:
		return (o[1] as Dictionary).keys().all(func(at: Vector2i) -> bool: return cells.get(at, {}).has("ring")))
	if not rooms.is_empty():
		options = rooms
	elif not on_border.is_empty() and int((options[0][1] as Dictionary).values()[0].get("exits", 15)) != 15:
		options = on_border
	if options.is_empty():  # no border of that label (a field shut in by another): any label (ours)
		return _substitute(i, tile_set, -1, taken, from, least, far) if label >= 0 else []
	if not far and not (made[i] as Array).is_empty():  # the command's next one: the farthest of a few from its others (ours)
		var best := -1
		var apart: Array = []
		for k in 8:
			var o: Array = options[rng.randi_range(0, options.size() - 1)]
			var near := 1 << 30
			for m: Vector2i in made[i]:
				near = mini(near, m.distance_squared_to(o[0]))
			if near > best:
				best = near
				apart = o
		options = [apart]
	var chosen: Array = options[rng.randi_range(0, options.size() - 1)]
	if far:
		var away := options.filter(func(o: Array) -> bool:
			return absi((o[0] as Vector2i).x - from.x) + absi((o[0] as Vector2i).y - from.y) >= least)
		if not away.is_empty():
			away.sort_custom(func(a: Array, b: Array) -> bool:
				return (a[0] as Vector2i).distance_squared_to(from) > (b[0] as Vector2i).distance_squared_to(from))
			chosen = away[0]
	var exit_side := far or tile_set == 300
	var joined := _area_at(chosen[0])  # a room beyond the border lies in the area of the border it joins
	for pos: Vector2i in chosen[1]:
		var t: Dictionary = (chosen[1][pos] as Dictionary).duplicate()
		t["tile_set"] = tile_set
		t["custom"] = 0
		if not cells.has(pos):  # a room's cell beyond the border
			cells[pos] = {"links": 0, "set": tile_set}
			areas[pos] = joined
		cells[pos]["tile"] = t
		cells[pos]["cmd"] = i
		if exit_side:
			cells[pos]["exit"] = true
		elif tile_set == 200 or int(gen["commands"][i].get("kind", -1)) == KIND_SUB_ENTRANCE_EXIT:
			cells[pos]["entrance"] = true
		taken.append(pos)
		(made[i] as Array).append(pos)
	return (chosen[1] as Dictionary).keys()


## Whether every tile of a set has the weight 0.
func _set_weightless(tile_set: int) -> bool:
	return not (gen.get("tiles", []) as Array).any(func(t: Dictionary) -> bool:
		return int(t.get("tile_set", 0)) == tile_set and int(t.get("weight", 1)) > 0)


## Whether a plain tile's whole type has the weight 0: none of it is ever picked as its scene (_pick_scene), so a cell
## given one fails the layout (the oasis rift's ways in and out on two of its four corners). An open bounty's stays.
func _weightless(t: Dictionary) -> bool:
	if int(t.get("custom", 0)) != 0 or required_scene > 0 and int(t.get("handle", -1)) == required_scene:
		return false
	return int(t.get("weight", 1)) <= 0 and _same_type(t).all(func(one: Dictionary) -> bool: return int(one.get("weight", 1)) <= 0)


## Whether every tile of a plain tile's type is laid as often as its Max Frequency lets it.
func _used_up(t: Dictionary) -> bool:
	var most := 0
	var entries := {}
	for one: Dictionary in _same_type(t):
		entries[_entry_key(one)] = true
		var n := int((one.get("tags", {}) as Dictionary).get(TAG_MAX_FREQUENCY, -1))
		if n < 0:
			return false
		most += n
	if most == 0:  # (a custom tile)
		return false
	var used := 0
	for at: Vector2i in cells:
		var c: Dictionary = cells[at]["tile"]
		if c.has("entry") and entries.has(_entry_key(c)):
			used += 1
	return used >= most


## A custom tile laid at `at` as a room of the border: each of its cells that opens out of it lies on a border
## cell open to the same sides, each other one on free ground beyond the border. {} when it does not fit,
## else its cells' tiles: those without a scene are the scene's (nothing else is laid there).
func _room_at(t: Dictionary, at: Vector2i, taken: Array) -> Dictionary:
	var out := {}
	var size := _scene_size(t)
	var subs: Array = t.get("cells", [])
	var scenes := subs.filter(func(sc: Dictionary) -> bool: return not String(sc.get("scene", "")).is_empty()).size()
	if subs.size() != size.x * size.y or scenes == 0:
		return {}
	var opens := false
	for j in subs.size():
		var sc: Dictionary = subs[j]
		var spot := Vector2i(j % size.x, j / size.x)
		var pos := at + spot
		if int(sc.get("enabled", 0)) == 0 or taken.has(pos):
			return {}
		var outer := 0  # its sides that are the room's
		for d: int in DIRS:
			if not Rect2i(Vector2i.ZERO, size).has_point(spot + STEP[d]):
				outer |= d
		if int(sc.get("exits", 0)) & outer == 0:
			if cells.has(pos):
				return {}
		elif not cells.has(pos) or not cells[pos].has("ring") or int(cells[pos]["links"]) & outer != int(sc["exits"]) & outer:
			return {}
		else:
			opens = true
		if String(sc.get("scene", "")).is_empty():
			out[pos] = {"void": true}
		else:
			out[pos] = sc
			if scenes == 1:  # its border is the whole room's
				out[pos] = sc.duplicate()
				var tags: Dictionary = (t.get("tags", {}) as Dictionary).duplicate()
				tags[TAG_SCENE_X] = size.x
				tags[TAG_SCENE_Y] = size.y
				out[pos]["tags"] = tags
	return out if opens else {}


## A layout that is one custom tile and nothing else (24 of the rifts' worlds: the highlands, the ramparts, the
## gardens of hope): every cell where the tile says, a cell without a scene of its own one of its set and exits,
## and where the set has none (600) nothing. Its outer ways lead nowhere.
func _lay_alone(i: int, tags: Dictionary) -> void:
	var tile_set := int(tags.get(TAG_SET, 700))
	var customs: Array = (gen.get("tiles", []) as Array).filter(func(t: Dictionary) -> bool:
		return int(t.get("custom", 0)) == 2 and int(t.get("tile_set", 0)) == tile_set)
	if customs.is_empty():
		_attach_custom(i, _anchors(i, gen.get("commands", [])), tags)
		return
	var t: Dictionary = _pick(customs)
	var width := maxi((t.get("size", Vector2i.ONE) as Vector2i).x, 1)
	var subs: Array = t.get("cells", [])
	var first := true
	for j in subs.size():
		var sub: Dictionary = subs[j]
		if int(sub.get("enabled", 0)) == 0:
			continue
		var pos := Vector2i(j % width, j / width)
		var cell: Dictionary = sub.duplicate()
		if String(sub.get("scene", "")).is_empty():
			cell = _pick((gen.get("tiles", []) as Array).filter(func(o: Dictionary) -> bool:
				return int(o.get("custom", 0)) == 0 and int(o.get("tile_set", 0)) == int(sub.get("tile_set", 0)) \
						and int(o.get("exits", 0)) == int(sub.get("exits", 0))))
		if cell.is_empty():
			_put(pos, {"void": true, "exits": 0}, i)
			continue
		if cell.has("loose"):  # (nothing beyond it)
			cell = cell.duplicate()
			cell.erase("loose")
		_put(pos, cell, i)
		if first:
			entrance = pos
			first = false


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


## A select keeps Select Num + random(0..Select Delta) of its enabled children (at most all of them),
## each picked by its Select Weight without repeats; they run in file order. While an open bounty's
## tile is not yet selected, a child with Select Weight > 0 of its type and set (Tile Type 0xF8006, Tile
## Set 0xF8005) is the first pick, in place of a weighted one (braki2 136).
func _select(i: int, commands: Array, skipped: Dictionary) -> void:
	var children: Array = []
	for k in commands.size():
		if int(commands[k].get("parent", -1)) == i and int(commands[k].get("tags", {}).get(TAG_ENABLED, 1)) != 0:
			children.append(k)
	var tags: Dictionary = commands[i].get("tags", {})
	var want := mini(int(tags.get(TAG_SELECT_NUM, 1)) + rng.randi_range(0, maxi(int(tags.get(TAG_SELECT_DELTA, 0)), 0)),
			children.size())
	var left: Array = children.duplicate()
	var keep := {}
	if bounty_exits != 0 and not bounty_selected and want > 0:
		for k: int in children:
			var ct: Dictionary = commands[k].get("tags", {})
			if int(ct.get(TAG_SELECT, 1)) > 0 and int(ct.get(TAG_TYPE, 0)) == bounty_exits \
					and int(ct.get(TAG_SET, MAIN_SET)) == bounty_set:
				keep[k] = true
				left.erase(k)
				want -= 1
				bounty_selected = true
				break
	for _n in want:
		var total := 0
		for k: int in left:
			total += maxi(int(commands[k].get("tags", {}).get(TAG_SELECT, 1)), 0)
		if total <= 0:
			break
		var roll := rng.randi_range(0, total - 1)
		for k: int in left:
			roll -= maxi(int(commands[k].get("tags", {}).get(TAG_SELECT, 1)), 0)
			if roll < 0:
				keep[k] = true
				left.erase(k)
				break
	for k in commands.size():
		if int(commands[k].get("parent", -1)) == i and not keep.has(k):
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
## layout's own cells (the sewers' and the oasis' 1 by 1, Zoltun Kulle's 2 by 1). A custom-1 tile's cells
## are as large as the generator's stitch size (the Stonefort's 9 by 11 of 240 in a tile of 2640 by 2160);
## one whose layout cell is no larger than that puts down its anchor's scene alone, the rest being
## fillers around it (the cathedral's 2 by 3).
func _entries(tile: Dictionary, at: Vector2i, size_x: float, size_y: float, area: int, kind: int) -> Array:
	var origin := Vector3(at.x * size_x, at.y * size_y, 0)
	if int(tile.get("custom", 0)) == 0 or (tile.get("cells", []) as Array).is_empty():
		return [{"handle": int(tile.get("handle", 0)), "position": origin, "area": area, "cell": at,
				"scene": String(tile.get("scene", "")), "kind": kind}]
	var grid := tile.get("size", Vector2i.ONE) as Vector2i
	var width := maxi(grid.x, 1)
	var cell := Vector2(size_x, size_y)
	var alone := -1  # the one of its cells that is laid (-1: all)
	if int(tile.get("custom", 0)) == 1:
		var tags: Dictionary = gen.get("tags", {})
		var stitch := Vector2(float(tags.get(TAG_STITCH_X, 0)), float(tags.get(TAG_STITCH_Y, 0)))
		cell = stitch if stitch.x > 0.0 and stitch.y > 0.0 else Vector2(size_x / width, size_y / maxi(grid.y, 1))
		if stitch.x >= size_x and stitch.y >= size_y:
			var anchor := tile.get("anchor", Vector2i.ZERO) as Vector2i
			alone = anchor.y * width + anchor.x
	var out: Array = []
	var cells_of: Array = tile["cells"]
	if alone >= cells_of.size() or alone >= 0 and (String(cells_of[alone].get("scene", "")).is_empty() \
			or int(cells_of[alone].get("enabled", 0)) == 0):
		alone = -1
	for i in cells_of.size():
		var c: Dictionary = cells_of[i]
		if int(c.get("enabled", 0)) == 0 or String(c.get("scene", "")).is_empty() or alone >= 0 and i != alone:
			continue
		out.append({"handle": int(c.get("handle", 0)),
				"position": origin + (Vector3((i % width) * cell.x, (i / width) * cell.y, 0) if alone < 0 else Vector3.ZERO),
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


## One of `tiles` by weight, a tile of weight 0 never (braki2 135); when every one weighs 0, any of
## them (ours: this picks a laid tile's type, its scene is picked again by _pick_scene when placed).
func _pick(tiles: Array) -> Dictionary:
	var total := 0
	for t: Dictionary in tiles:
		total += maxi(int(t.get("weight", 1)), 0)
	if total <= 0:
		return tiles[rng.randi_range(0, tiles.size() - 1)] if not tiles.is_empty() else {}
	var roll := rng.randi_range(0, total - 1)
	for t: Dictionary in tiles:
		roll -= maxi(int(t.get("weight", 1)), 0)
		if roll < 0:
			return t
	return tiles[0]


## A cell's scene among `tiles`, as the game picks it (braki2 135; an open bounty's required scene
## first while it is not placed, _bounty_tile): a tile used its Max Frequency
## times (0xF0101, -1 none; uses counted per tile list entry, _entry_key) is out; weight = its weight, and only for a weight above 1 and a tile with
## a scene: + MUST_HAVE while it is used fewer times than its Min Frequency (0xF0100, -1 none), else 1
## when a neighbouring cell already has the same scene. A tile of weight 0 is never picked; {} when the
## weights total 0 (the attempt fails). Its use is counted by the caller.
## A tile that would stand too near a special one is out (_spaced), unless that leaves none (ours: the layout
## would fail).
func _pick_scene(tiles: Array, at: Vector2i, uses: Dictionary) -> Dictionary:
	var spaced := tiles.filter(func(t: Dictionary) -> bool:  # (a bounty's scene is laid all the same)
		return _spaced(t, at) or required_scene > 0 and not required_placed and int(t.get("handle", 0)) == required_scene)
	var t := _pick_of(spaced, at, uses)
	return t if not t.is_empty() or spaced.size() == tiles.size() else _pick_of(tiles, at, uses)


## Whether a tile at `at` keeps its Special Tile Min Spacing: at least that many cells between it and every
## tile of that special type placed so far (steps along the grid; how the game measures it is not known: ours).
func _spaced(tile: Dictionary, at: Vector2i) -> bool:
	var tags: Dictionary = tile.get("tags", {})
	for kind in TAG_SPACING.size():
		var least := int(tags.get(TAG_SPACING[kind], 0))
		for m: Vector2i in specials if least > 0 else {}:
			if m != at and int(specials[m]) == kind and absi(m.x - at.x) + absi(m.y - at.y) <= least:
				return false
	return true


func _pick_of(tiles: Array, at: Vector2i, uses: Dictionary) -> Dictionary:
	var options: Array = []
	var weights: Array = []
	var total := 0
	# the bounty's scene is forced when the cell's wanted tile type (a fixed tile's exits, else its
	# links) and set are the bounty tile's (braki2 234)
	var forced := false
	if required_scene > 0 and not required_placed and bounty_exits != 0 and cells.has(at):
		var c: Dictionary = cells[at]
		var fixed: Dictionary = c["tile"]
		var want_exits: int = int(fixed.get("exits", 0)) if not fixed.is_empty() else int(c["links"])
		# (one put in another's place has its own set: the coast's clearing is the prison of ghosts or the ritual's tree)
		var want_set := int(fixed.get("tile_set", c.get("set", -1))) if not fixed.is_empty() else int(c.get("set", -1))
		forced = want_exits == bounty_exits and want_set == bounty_set
	for t: Dictionary in tiles:
		var tt: Dictionary = t.get("tags", {})
		var h := int(t.get("handle", 0))
		var most := int(tt.get(TAG_MAX_FREQUENCY, -1))
		if most != -1 and int(uses.get(_entry_key(t), 0)) >= most:
			continue
		if not _transition_fits(tt, at):
			continue
		if forced and h == required_scene:
			required_placed = true  # an open bounty's scene, whatever the weights (braki2 136)
			return t
		var w := maxi(int(t.get("weight", 1)), 0)
		if w > 1 and h > 0:
			if int(uses.get(_entry_key(t), 0)) < int(tt.get(TAG_MIN_FREQUENCY, -1)):
				w += MUST_HAVE
			else:
				for d: int in DIRS:
					var m: Vector2i = at + STEP[d]
					if cells.has(m) and int((cells[m]["tile"] as Dictionary).get("handle", -1)) == h:
						w = 1
		options.append(t)
		weights.append(w)
		total += w
	if total <= 0:
		return {}
	var roll := rng.randi_range(0, total - 1)
	for k in options.size():
		roll -= int(weights[k])
		if roll < 0:
			return options[k]
	return {}


## Whether a tile with Transition tags `tags` may stand at `at` (braki2 191): on each linked side its
## Transition tag names (a tile set, 0 none), the neighbour there is of exactly that set.
func _transition_fits(tags: Dictionary, at: Vector2i) -> bool:
	var links := int(cells[at]["links"]) if cells.has(at) else 0
	for d: int in DIRS:
		var want := int(tags.get(TAG_TRANSITION[d], 0))
		if want == 0 or not (links & d):
			continue
		var m: Vector2i = at + STEP[d]
		if not cells.has(m) or int(cells[m]["set"]) != want:
			return false
	return true


## The tiles a laid fixed tile's scene is picked among when it is placed (braki2 135): the plain tiles
## of its type (its exits, tile set and Edge Type tags). [] for a custom tile or one not of the
## generator's list (a custom tile's cell): it keeps its own.
func _same_type(tile: Dictionary) -> Array:
	var all: Array = gen.get("tiles", [])
	if int(tile.get("custom", 0)) != 0 or not all.has(tile):
		return []
	var tags: Dictionary = tile.get("tags", {})
	return all.filter(func(t: Dictionary) -> bool:
		if int(t.get("custom", 0)) != 0 or int(t.get("exits", 0)) != int(tile.get("exits", 0)) \
				or int(t.get("tile_set", 0)) != int(tile.get("tile_set", 0)) or _scene_size(t) != _scene_size(tile) \
				or int((t.get("tags", {}) as Dictionary).get(TAG_CHOKE_TYPE, -1)) != int(tags.get(TAG_CHOKE_TYPE, -1)):
			return false
		var own: Dictionary = t.get("tags", {})
		for d: int in DIRS:
			if int(own.get(TILE_EDGE[d], 0)) != int(tags.get(TILE_EDGE[d], 0)):
				return false
		return true)


## The entrance: the first tile, or (a layout grown from its exit, a1trDun_Level04) joined to what
## its parent made, as an exit is (_attach: a parent uniform among the eligible tiles).
func _entrance(i: int, tags: Dictionary, anchors: Array) -> void:
	var tiles := _tiles(int(tags.get(TAG_SET, MAIN_SET)), int(tags.get(TAG_TYPE, 0)), 0)
	if tiles.is_empty():
		return
	if cells.is_empty():
		_put(Vector2i.ZERO, _pick(tiles), i)
		entrance = Vector2i.ZERO
		return
	_attach(i, anchors, tags, false, true)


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
			if from != anchors and branch:  # (a spoke goes on from its end alone, or stops)
				from = anchors
				options = _frontier(from, valid).filter(func(o: Array) -> bool:
					return _fits(o[0] + STEP[o[1]], 15))
			if options.is_empty():
				return
		if not branch and DIRS.any(func(d: int) -> bool: return int(tags.get(TAG_WEIGHT[d], 100)) > 0):  # a spoke goes no way of weight 0
			options = options.filter(func(one: Array) -> bool: return int(tags.get(TAG_WEIGHT[one[1]], 100)) > 0)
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


## One tile of the command's set joined to the anchors. Its type (exits) is decided first: Tile Type,
## or with equal chance one of Tile Type Alt 1 to 3 that are set (0: any of the set). A direction is
## picked by the command's Weight N/S/E/W (`even`, an entrance's or an exit's: 100 each), a direction
## whose cell the type cannot link back from weighing 0; the parent is uniform among the anchors that
## take a tile of that type that way; a direction with none is dropped and another picked. An entrance
## or an exit that finds no place, with Retry Anywhere (default 1), tries every tile of the layout.
## `far` (the exit of an entrance-and-exit, laid last): as far from the first tile as it can (ours).
func _attach(i: int, anchors: Array, tags: Dictionary, far: bool, even := false) -> void:
	var tile_set := int(tags.get(TAG_SET, MAIN_SET))
	var exits := _room_type(tags)
	if cells.is_empty():  # the first tile of the layout, wherever its command stands in the tree
		var first := _tiles(tile_set, exits, 0)
		if not first.is_empty():
			_put(Vector2i.ZERO, _pick(first), i)
			entrance = Vector2i.ZERO
		return
	var by_way := _attach_options(anchors, tile_set, exits)
	if by_way.is_empty() and even and int(tags.get(TAG_RETRY_ANYWHERE, 1)) != 0:
		by_way = _attach_options(cells.keys(), tile_set, exits)
	if by_way.is_empty():
		return
	var chosen: Array
	if far:
		var options: Array = []
		for d: int in by_way:
			options.append_array(by_way[d])
		var depth := _depths()
		options.sort_custom(func(a: Array, b: Array) -> bool:
			return int(depth.get(a[0][0], 0)) > int(depth.get(b[0][0], 0)))
		chosen = options[0]
	else:
		var weights := {}
		for d: int in DIRS:
			var w: int = 100 if even else maxi(int(tags.get(TAG_WEIGHT[d], 1)), 0)
			weights[d] = w if by_way.has(d) and (exits == 0 or exits & int(BACK[d])) else 0
		var total := 0
		for d: int in DIRS:
			total += int(weights[d])
		var way := -1
		if total > 0:
			var roll := rng.randi_range(0, total - 1)
			for d: int in DIRS:
				roll -= int(weights[d])
				if roll < 0:
					way = d
					break
		else:  # every way the data allows is blocked: any that fits (ours, rather than no layout)
			way = int(by_way.keys()[rng.randi_range(0, by_way.size() - 1)])
		var list: Array = by_way[way]
		chosen = list[rng.randi_range(0, list.size() - 1)]
	var o: Array = chosen[0]
	var at: Vector2i = o[0] + STEP[o[1]]
	_put(at, _pick(chosen[1]), i)
	_link(o[0], o[1])


## Where a tile of `tile_set` and type `exits` (0: any) can join `anchors`, by direction: d ->
## [[[anchor, d], the tiles that fit]].
func _attach_options(anchors: Array, tile_set: int, exits: int) -> Dictionary:
	var by_way := {}
	for o: Array in _frontier(anchors, 15):
		var at: Vector2i = o[0] + STEP[o[1]]
		var fit := _tiles(tile_set, exits, int(BACK[o[1]])).filter(func(t: Dictionary) -> bool:
			return _fits(at, int(t["exits"])) and _room_for(at, int(t["exits"]) & ~int(BACK[o[1]])))
		if not fit.is_empty():
			if not by_way.has(o[1]):
				by_way[o[1]] = []
			(by_way[o[1]] as Array).append([o, fit])
	return by_way


## A room's type: Tile Type, or with equal chance one of the Tile Type Alts set (non-zero).
func _room_type(tags: Dictionary) -> int:
	var types: Array = [int(tags.get(TAG_TYPE, 0))]
	for tag: int in TAG_TYPE_ALTS:
		if int(tags.get(tag, 0)) != 0:
			types.append(int(tags[tag]))
	return int(types[rng.randi_range(0, types.size() - 1)]) if types.size() > 1 else int(types[0])


## Add Hub: size = Hub Size + random(0..Hub Size Delta); length = Hub Length + random(0..its delta) when
## set, else the size, the width likewise. With Flexible Dimensions and length + width >= 5 every split
## from length 2 to (sum - 2) is a candidate, else (length, width) and, with Allow Rotation (default 1),
## (width, length). The candidates are tried shuffled: the hub's first tile attaches to the anchors (any
## direction, a parent uniform among them), the length x width rectangle runs on beyond it (slid
## sideways to fit), and the hub is the ring round it, each cell linked to the next. Then each Add
## Special Tile 1 to 3 whose set is not 100 turns one random ring cell into a cell of that set (one
## whose links a tile of that set has). A side below 2 makes a line, a 1 x 1 hub one cell (ours).
func _hub(i: int, anchors: Array, tags: Dictionary) -> void:
	var size := maxi(int(tags.get(TAG_HUB, 0)), 0) + rng.randi_range(0, maxi(int(tags.get(TAG_HUB_DELTA, 0)), 0))
	var length := size
	var width := size
	if int(tags.get(TAG_LENGTH, 0)) > 0:
		length = int(tags[TAG_LENGTH]) + rng.randi_range(0, maxi(int(tags.get(TAG_LENGTH_DELTA, 0)), 0))
	if int(tags.get(TAG_WIDTH, 0)) > 0:
		width = int(tags[TAG_WIDTH]) + rng.randi_range(0, maxi(int(tags.get(TAG_WIDTH_DELTA, 0)), 0))
	length = maxi(length, 1)
	width = maxi(width, 1)
	var shapes: Array = []
	if int(tags.get(TAG_FLEXIBLE, 0)) != 0 and length + width >= 5:
		for l in range(2, length + width - 1):
			shapes.append(Vector2i(l, length + width - l))
	else:
		shapes.append(Vector2i(length, width))
		if int(tags.get(TAG_ALLOW_ROTATION, 1)) != 0 and length != width:
			shapes.append(Vector2i(width, length))
	_shuffle(shapes)
	var plain_set := int(tags.get(TAG_SET, MAIN_SET))
	for shape: Vector2i in shapes:
		var ring := _ring_at(anchors, shape)
		if ring.is_empty():
			continue
		var first: Array = ring[0]  # [anchor, direction, whether there is an anchor]
		var cells_of: Array = ring[1]
		for k in cells_of.size():
			_put(cells_of[k], {}, i)
			cells[cells_of[k]]["set"] = plain_set
		if cells.size() == cells_of.size():
			entrance = cells_of[0]
		for k in range(1, cells_of.size()):
			_link_cells(cells_of[k - 1], cells_of[k])
		if cells_of.size() > 2:
			_link_cells(cells_of[-1], cells_of[0])
		if bool(first[2]):
			_link(first[0], int(first[1]))
		for tag: int in TAG_SPECIAL_TILES:
			var special := int(tags.get(tag, MAIN_SET))
			if special == MAIN_SET:
				continue
			var can: Array = cells_of.filter(func(at: Vector2i) -> bool:
				return not _tiles(special, int(cells[at]["links"]), 0).is_empty())
			if not can.is_empty():
				cells[can[rng.randi_range(0, can.size() - 1)]]["set"] = special
		return


## A ring of shape (length along the way it is entered, width across) joined to the anchors, its
## length x width rectangle free: [[anchor, direction, false for the first cells of a layout], its
## cells in ring order from the first], or [] when none fits.
func _ring_at(anchors: Array, shape: Vector2i) -> Array:
	var options: Array = []  # [anchor, direction, whether there is an anchor]
	if cells.is_empty():
		options.append([Vector2i.ZERO, S, false])
	else:
		for o: Array in _frontier(anchors, 15):
			options.append([o[0], o[1], true])
	_shuffle(options)
	for o: Array in options:
		var way := int(o[1])
		var side: int = {N: W, W: S, S: E, E: N}[way]  # across the way in (ours: to its left)
		var start: Vector2i = (o[0] as Vector2i) + STEP[way] if bool(o[2]) else Vector2i.ZERO
		var slides: Array = range(shape.y)
		_shuffle(slides)
		for s: int in slides:
			var corner: Vector2i = start - STEP[side] * s
			var free := true
			for f in shape.x:
				for l in shape.y:
					if cells.has(corner + STEP[way] * f + STEP[side] * l):
						free = false
			if not free:
				continue
			var ring := _ring_order(corner, way, side, shape)
			var k := ring.find(start)
			ring = ring.slice(k) + ring.slice(0, k)
			return [[o[0], way, o[2]], ring]
	return []


## The cells round a rectangle from its corner: along `way` length - 1 steps, across `side` width - 1,
## back, and back again (a line or one cell when a side is 1).
static func _ring_order(corner: Vector2i, way: int, side: int, shape: Vector2i) -> Array:
	var out: Array = []
	var at := corner
	var legs := [[way, shape.x - 1], [side, shape.y - 1], [BACK[way], shape.x - 1], [BACK[side], shape.y - 1]]
	out.append(at)
	for leg: Array in legs:
		for n in int(leg[1]):
			at += STEP[leg[0]]
			if out.has(at):
				return out  # (a line: back over its own cells)
			out.append(at)
	if out.size() > 1 and out[-1] == corner:
		out.pop_back()
	return out


func _link_cells(a: Vector2i, b: Vector2i) -> void:
	for d: int in DIRS:
		if a + STEP[d] == b:
			_link(a, d)
			return


func _shuffle(list: Array) -> void:
	for k in range(list.size() - 1, 0, -1):
		var j := rng.randi_range(0, k)
		var t: Variant = list[k]
		list[k] = list[j]
		list[j] = t


## Remove Dead Ends: with Join Dead Ends (0xF801F) every plain dead end, with Join First Dead End
## (0xF8020) only the first, is linked to a plain neighbour it is not linked to; then, while there are
## more dead-end branches than Dead End Max Num or one is longer than Dead End Max Len, cells are taken
## off a dead end inward (ours: the shortest branch while too many, the longest while too long). A
## branch runs from a cell with one link to the first with three or more. Fixed tiles (an entrance,
## a room, an exit) and the first cell are never taken (ours).
func _remove_dead_ends(tags: Dictionary) -> void:
	var join_all := int(tags.get(TAG_JOIN_DEAD_ENDS, 0)) != 0
	if join_all or int(tags.get(TAG_JOIN_FIRST_DEAD_END, 0)) != 0:
		for at: Vector2i in cells.keys():
			if _fixed(at) or _bits(int(cells[at]["links"])) != 1:
				continue
			var joined := false
			for d: int in DIRS:
				var m: Vector2i = at + STEP[d]
				if cells.has(m) and not _fixed(m) and not (int(cells[at]["links"]) & d):
					_link(at, d)
					joined = true
					break
			if joined and not join_all:
				break
	var most := maxi(int(tags.get(TAG_DEAD_END_MAX_NUM, 0)), 0)
	var longest := maxi(int(tags.get(TAG_DEAD_END_MAX_LEN, 0)), 0)
	for _guard in cells.size():
		var branches := _dead_branches()
		if branches.is_empty():
			return
		var pick: Array = []
		if branches.size() > most:
			branches.sort_custom(func(a: Array, b: Array) -> bool: return a.size() < b.size())
			pick = branches[0]
		else:
			branches.sort_custom(func(a: Array, b: Array) -> bool: return a.size() > b.size())
			if (branches[0] as Array).size() <= longest:
				return
			pick = branches[0]
		_take_cell(pick[0])


## The dead-end branches that may be cut: each the plain cells from a dead end inward, tip first.
func _dead_branches() -> Array:
	var out: Array = []
	for at: Vector2i in cells:
		if _fixed(at) or at == entrance or _bits(int(cells[at]["links"])) != 1:
			continue
		var branch: Array = [at]
		var prev := at
		var here := at
		while true:
			var next := Vector2i.ZERO
			var found := false
			for d: int in DIRS:
				var m: Vector2i = here + STEP[d]
				if int(cells[here]["links"]) & d and m != prev and cells.has(m):
					next = m
					found = true
			if not found or _fixed(next) or next == entrance or _bits(int(cells[next]["links"])) != 2:
				break
			branch.append(next)
			prev = here
			here = next
		out.append(branch)
	return out


## A cell taken out of the layout, its neighbours' links to it cut.
func _take_cell(at: Vector2i) -> void:
	for d: int in DIRS:
		var m: Vector2i = at + STEP[d]
		if int(cells[at]["links"]) & d and cells.has(m):
			cells[m]["links"] = int(cells[m]["links"]) & ~int(BACK[d])
	for k: Variant in made:
		(made[k] as Array).erase(at)
	cells.erase(at)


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
## With the generator's Patch Exits (0xD0042) the new cell is the game's patched dead end: of the main
## set, flagged "dead_end", its scene only from the Dead End Cap tiles (braki2 191). Without it, and
## with no tile of that one exit to close it, a side whose Border tag names what stands there keeps that
## (Westmarch's lone houses, all their sides open and walled by filler: a new cell was the same house again).
func _close_exits() -> void:
	var patch := int((gen.get("tags", {}) as Dictionary).get(TAG_PATCH_EXITS, 0)) != 0
	var fixed: Array = cells.keys().filter(func(at: Vector2i) -> bool: return _fixed(at))
	var left := []  # [cell, side]: sides kept for their borders
	for at: Vector2i in fixed:
		for d: int in DIRS:
			if not (_exits_of(at) & d) or int(cells[at]["links"]) & d:
				continue
			var m: Vector2i = at + STEP[d]
			if not cells.has(m):
				if not patch and _bordered(cells[at]["tile"], STEP[d]) and not (gen.get("tiles", []) as Array).any(
						func(t: Dictionary) -> bool: return int(t.get("exits", 0)) == int(BACK[d])):
					left.append([at, d])
					continue
				_put(m, {}, int(cells[at]["cmd"]))
				if patch:
					cells[m]["dead_end"] = true
			if not _fixed(m) or _exits_of(m) & int(BACK[d]):
				_link(at, d)
	for side: Array in left:  # another tile's exit put a cell there since: this side leads into it too
		var m: Vector2i = (side[0] as Vector2i) + (STEP[side[1]] as Vector2i)
		if cells.has(m) and (not _fixed(m) or _exits_of(m) & int(BACK[side[1]])):
			_link(side[0], side[1])


## Whether a spoke of a set of its own that has tiles to end it does not end in one: its last cell was
## joined to a neighbour, or no such tile opens that way. The fortress of Pandemonium has its way on to
## Malthael only on those tiles. Ours: the layout is laid again; the game has no such check (braki2
## _opis_spoke_ends).
func _end_lost(i: int, commands: Array) -> bool:
	var ends := _ends(commands[i].get("tags", {}))
	if ends.is_empty() or (made[i] as Array).is_empty():
		return false
	var last: Vector2i = made[i][-1]
	if not cells.has(last) or _fixed(last):
		return false
	for d: int in DIRS:  # what a command under the spoke hung on its end belongs there
		if int(cells[last]["links"]) & d and cells.has(last + STEP[d]):
			var by := int(cells[last + STEP[d]]["cmd"])
			while by >= 0 and by != i:
				by = int(commands[by].get("parent", -1))
				if by == i:
					return false
	return not ends.any(func(t: Dictionary) -> bool: return int(t["exits"]) == int(cells[last]["links"]))


## The tiles of one exit in a spoke's tile set, when that is a set of its own.
func _ends(tags: Dictionary) -> Array:
	var own := int(tags.get(TAG_SET, MAIN_SET))
	return [] if own == MAIN_SET else (gen.get("tiles", []) as Array).filter(func(t: Dictionary) -> bool:
		return int(t.get("tile_set", 0)) == own and _fits_one(t) and _bits(int(t.get("exits", 0))) == 1)


## Whether a fixed tile is sure of a border tile in the cell `step` away: whichever of its type is laid in
## the end (_place picks again) asks for one there, of a set that has a tile with no exits.
func _bordered(tile: Dictionary, step: Vector2i) -> bool:
	var tiles: Array = gen.get("tiles", [])
	return ([tile] + _same_type(tile)).all(func(one: Dictionary) -> bool:
		var tags: Dictionary = one.get("tags", {})
		return TAG_BORDERS.any(func(b: Array) -> bool:
			var want := int(tags.get(int(b[0]), 0))
			return b[1] == step and want != 0 and tiles.any(func(t: Dictionary) -> bool:
				return int(t.get("exits", 0)) == 0 and int(t.get("tile_set", 0)) == want)))


## A cell's exits as they stand: a fixed tile's, a plain cell's links.
func _exits_now(at: Vector2i) -> int:
	return _exits_of(at) if _fixed(at) else int(cells[at]["links"])


## Fix Repeats (0xD0050, braki2 191): the main set's plain tiles counted by exits ("variations"); a
## laid cell of two or three exits whose pattern has at most 2 variations, linked to a neighbour of the
## same pattern, gets a tile of the Repeats Tile Set (`repeat_set`) attached (any way, 100 each),
## else the neighbour does, so two identical scenes do not stand side by side. Ours: the new tile is not
## kept within the cell's room.
func _fix_repeats(repeat_set: int) -> void:
	var variations := {}
	for t: Dictionary in gen.get("tiles", []):
		if int(t.get("tile_set", 0)) == MAIN_SET and int(t.get("custom", 0)) == 0:
			variations[int(t.get("exits", 0))] = int(variations.get(int(t.get("exits", 0)), 0)) + 1
	made[REPEATS] = []
	var join := {TAG_SET: repeat_set, TAG_RETRY_ANYWHERE: 0}
	for at: Vector2i in cells.keys():
		if not cells.has(at):
			continue
		for d: int in DIRS:
			var x := _exits_now(at)
			var m: Vector2i = at + STEP[d]
			if _bits(x) < 2 or _bits(x) > 3 or int(variations.get(x, 0)) > 2:
				break
			if not (int(cells[at]["links"]) & d) or not cells.has(m) or _exits_now(m) != x:
				continue
			var before := cells.size()
			_attach(REPEATS, [at], join, false, true)
			if cells.size() == before:
				_attach(REPEATS, [m], join, false, true)


## Check For Swastikas (0xD0056, braki2 191): a four-way cell whose N neighbour has exits S and E,
## E neighbour S and W, S neighbour N and W, W neighbour N and E (a pinwheel of four elbows).
func _has_swastika() -> bool:
	for at: Vector2i in cells:
		if _exits_now(at) != 15:
			continue
		var want := {N: S | E, E: S | W, S: N | W, W: N | E}
		var all := true
		for d: int in DIRS:
			var m: Vector2i = at + STEP[d]
			if not cells.has(m) or _exits_now(m) != int(want[d]):
				all = false
				break
		if all:
			return true
	return false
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


## The key a tile's Min / Max Frequency uses are counted under (braki2 233): its entry of the World's tile
## list (its index, "entry", set in _place), so two entries naming one scene count apart; a tile from
## no entry: its scene handle.
static func _entry_key(t: Dictionary) -> Variant:
	if t.has("entry"):
		return int(t["entry"])
	return "scene %d" % int(t.get("handle", 0))


static func _bits(x: int) -> int:
	var n := 0
	while x:
		n += x & 1
		x >>= 1
	return n


func _area_at(at: Vector2i) -> int:
	if areas.has(at):
		return areas[at]
	for d: int in DIRS:  # one beside it before one across a corner
		if areas.has(at + STEP[d]):
			return areas[at + STEP[d]]
	for dx in [-1, 0, 1]:
		for dy in [-1, 0, 1]:
			if areas.has(at + Vector2i(dx, dy)):
				return areas[at + Vector2i(dx, dy)]
	return area


var specials := {}  # Vector2i -> Special Tile Type of the tiles placed so far


func _place() -> Array:
	var size_x := float(gen.get("tags", {}).get(TAG_TILE_X, TILE_SIDE))
	var size_y := float(gen.get("tags", {}).get(TAG_TILE_Y, TILE_SIDE))
	var placed: Array = []
	specials.clear()
	var uses := {}  # tile entry (_entry_key) -> times used (Min / Max Frequency), counted as the cells are visited
	var all_tiles: Array = gen.get("tiles", [])
	for i in all_tiles.size():  # each entry of the tile list its own count (braki2 233)
		(all_tiles[i] as Dictionary)["entry"] = i
	var border := {}  # Vector2i -> tile set: the border cells the placed scenes ask for, the lowest set kept
	var order: Array = cells.keys()
	_shuffle(order)  # every cell picks its scene in a random order, a fixed tile's among its type's
	for at: Vector2i in order:
		var c: Dictionary = cells[at]
		var tile: Dictionary = c["tile"]
		if bool(tile.get("void", false)):
			continue
		var kind := -1  # the kind of command that placed a fixed tile (an entrance, a room, an exit)
		var leads := {}  # the worlds that command names for its tile's portals (TAG_LEADS)
		if not tile.is_empty() and int(c["cmd"]) >= 0:
			leads = leads_of(gen.get("commands", []), int(c["cmd"]))
			kind = int(gen.get("commands", [])[int(c["cmd"])].get("kind", -1))
			if kind == KIND_ENTRANCE_EXIT:  # its two tiles: the entrance, and the exit placed last
				kind = KIND_EXIT if c.has("exit") else KIND_ENTRANCE
			elif kind in [KIND_SUB_ENTRANCE_EXIT, KIND_SUB_RANDOM]:  # an open world's way in or out (sets 200, 300)
				kind = KIND_EXIT if c.has("exit") else (KIND_ENTRANCE if c.has("entrance") else -1)
		if tile.is_empty():
			var links := int(c["links"])
			var options := _tiles(int(c["set"]), links, 0)
			if c.has("dead_end"):  # a patched exit: only the Dead End Cap tiles with its exit (ours: else as any cell)
				var caps := (gen.get("tiles", []) as Array).filter(func(t: Dictionary) -> bool:
					return int(t.get("exits", 0)) == links and int((t.get("tags", {}) as Dictionary).get(TAG_DEAD_END_CAP, 0)) != 0)
				if not caps.is_empty():
					options = caps
			if options.is_empty():
				options = _tiles(MAIN_SET, links, 0)
			if options.is_empty():
				options = (gen.get("tiles", []) as Array).filter(func(t: Dictionary) -> bool:
					return int(t.get("exits", 0)) == links and _fits_one(t))
			if options.is_empty():  # no tile with exactly these exits: the fewest extra ones (walled by filler)
				options = _superset(int(c["set"]), links)
			tile = _pick_scene(options, at, uses)
			if tile.is_empty() and c.has("dead_end") and links in [1, 2, 4, 8]:
				continue  # a dead end without one is a gap, no failure (braki2 _opis_spoke_ends 5)
			if tile.is_empty():  # every candidate of weight 0 or used up: the attempt fails (ours: the
				failed.append("no scene for exits %d" % links)  # best attempt still gets one by weight)
				tile = _pick(options)
			if tile.is_empty():
				continue
			c["tile"] = tile
		else:
			var same := _same_type(tile)
			if required_scene > 0 and int(tile.get("handle", -1)) == required_scene and not required_placed:
				required_placed = true  # laid for the open bounty (_substitute): it stays
			elif not same.is_empty():
				var again := _pick_scene(same, at, uses)
				if again.is_empty() and _set_weightless(int(tile.get("tile_set", 0))):
					pass  # (a set of weight 0 alone that a command asks for: no layout could ever do; ours: it is laid)
				elif again.is_empty():
					failed.append("no scene for a fixed tile of exits %d" % int(tile.get("exits", 0)))
				else:
					tile = again
					c["tile"] = tile
		uses[_entry_key(tile)] = int(uses.get(_entry_key(tile), 0)) + 1
		if (tile.get("tags", {}) as Dictionary).has(TAG_SPECIAL):
			specials[at] = int(tile["tags"][TAG_SPECIAL])
		if kind == KIND_CHOKEPOINT:
			kind = -1
		var laid := _entries(tile, at, size_x, size_y, _area_at(at), kind)
		if not leads.is_empty():
			for e: Dictionary in laid:
				e["leads"] = leads
		for own: Array in [["weather", TAG_WEATHER], ["music", TAG_MUSIC]]:
			var its := own_of(gen, int(c.get("cmd", -1)), own[1])
			if its > 0:
				for e: Dictionary in laid:
					e[own[0]] = its
		placed.append_array(laid)
		var tt: Dictionary = tile.get("tags", {})  # its border tiles (braki2 191): each Border tag's cell
		for b: Array in TAG_BORDERS:
			var want := int(tt.get(int(b[0]), 0))
			if want == 0:
				continue
			var size := _scene_size(tile) if int(tile.get("custom", 0)) != 1 else Vector2i.ONE
			var step: Vector2i = b[1]
			for x: int in ([-1] if step.x < 0 else [size.x] if step.x > 0 else range(size.x)):
				for y: int in ([-1] if step.y < 0 else [size.y] if step.y > 0 else range(size.y)):
					var m := at + Vector2i(x, y)
					if not cells.has(m):
						border[m] = mini(int(border[m]), want) if border.has(m) else want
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
			for ce: Dictionary in _entries(cap, beyond, size_x, size_y, _area_at(beyond), -1):
				ce["cap"] = true
				placed.append(ce)
	# the border tiles, after every layout tile (braki2 191): each a tile of its set with no exits,
	# picked as a cell's scene; they make no borders of their own. Cells next to the layout no placed
	# scene asks for stay empty.
	for m: Vector2i in border:
		if cells.has(m):  # (a loose side's cap took it)
			continue
		var of_set := (gen.get("tiles", []) as Array).filter(func(t: Dictionary) -> bool:
			return int(t.get("exits", 0)) == 0 and int(t.get("tile_set", 0)) == int(border[m]))
		var t := _pick_scene(of_set, m, uses)
		if t.is_empty():
			continue
		uses[_entry_key(t)] = int(uses.get(_entry_key(t), 0)) + 1
		for e: Dictionary in _entries(t, m, size_x, size_y, _area_at(m), -1):  # a custom filler: its cells
			e["filler"] = true
			placed.append(e)
	return placed
