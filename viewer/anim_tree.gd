## The game's animation trees (group 67, .ant; an actor's snoAnimTree): how one animation is laid over another.
## Read here, by the layers' names (FNV-1a hashes in the file):
## - Flinch (NPC.ant, of 2119 actors; NPC_AdditiveFlinch.ant, of Belial): the leaf's animation (Get Hit) at its Play
##   Speed over whatever the body does, as much as the layer's Blend Mid;
## - Outro (Player.ant, the heroes): the last step when a run ends, over the idle;
## - ShuffleLeft, ShuffleRight (Player.ant): the steps of a turn on the spot, a leaf for each speed of turning
##   (the blend cases, degrees a second: 112.5, 225 and 675 at 0.5, 1 and 4 times).
## A layer comes and goes over its ramp's times, bone by bone by the animation file's own weights (BoneBlendWeights,
## the leaf's Bone Weight Set; 1 for a file without them).
## Ours: what the node kinds mean is read from how the four trees use them (no names in the files), and the additive
## tree's third child (a pose) is left out.
extends RefCounted

const HEADER := 16                    # the file's own, before the record
const LEAVES := 24                    # the leaves' offset and size
const NODES := 44
const LEAF_SIZE := 36
const NODE_SIZE := 300
const FLINCH := 0x45C9B767
const OUTRO := 0x335A3648
const SHUFFLE_LEFT := 0x11E5199B
const SHUFFLE_RIGHT := 0x97D4CAE4
const LEAF_CHILD := 0x80000000        # a child's number with this bit is a leaf's
const TURNING := 14                   # the blend parameter of the node that lets the shuffle in (ours, by its place)

static var kept := {}                 # tree file -> read()
static var of_game := 0


## A tree's layers: {"flinch", "outro": {tag, speed, set, in, out, most} or {}, "turns": [[degrees a second (left
## over 0), {the same}], ...] by the speed}.
static func read(g: Object, tree: String) -> Dictionary:
	if g.get_instance_id() != of_game:  # another game folder
		of_game = g.get_instance_id()
		kept.clear()
	if not kept.has(tree):
		kept[tree] = _read(g.call("read", tree)) if not tree.is_empty() else {"flinch": {}, "outro": {}, "turns": []}
	return kept[tree]


static func _read(file: PackedByteArray) -> Dictionary:
	var out := {"flinch": {}, "outro": {}, "turns": []}
	var b := file.slice(HEADER)
	if b.size() < NODES + 8:
		return out
	var leaves: Array = []
	var from := b.decode_s32(LEAVES)
	for i in b.decode_s32(LEAVES + 4) / LEAF_SIZE:
		var at := from + i * LEAF_SIZE
		if at < 0 or at + LEAF_SIZE > b.size():
			return out
		leaves.append({"tag": b.decode_s32(at + 8), "speed": maxf(b.decode_float(at + 16), 0.01), "set": b.decode_s32(at + 28),
				"name": b.decode_u32(at + 32)})
	from = b.decode_s32(NODES)
	var turn_in := 0.2
	for i in b.decode_s32(NODES + 4) / NODE_SIZE:
		var at := from + i * NODE_SIZE
		if at < 0 or at + NODE_SIZE > b.size():
			return out
		var ramp := {"in": b.decode_float(at + 268), "out": b.decode_float(at + 272), "most": b.decode_float(at + 284)}
		if b.decode_s32(at + 72) == TURNING:
			turn_in = ramp["in"]
		for l: Dictionary in leaves:
			if l["name"] == b.decode_u32(at + 296) and l["name"] in [FLINCH, OUTRO]:
				out["flinch" if l["name"] == FLINCH else "outro"] = l.merged(ramp)
		for c in mini(b.decode_s32(at + 4), 16):
			var child := b.decode_u32(at + 8 + 4 * c)
			if child & LEAF_CHILD and (child & ~LEAF_CHILD) < leaves.size():
				var l: Dictionary = leaves[child & ~LEAF_CHILD]
				if l["name"] in [SHUFFLE_LEFT, SHUFFLE_RIGHT]:
					(out["turns"] as Array).append([b.decode_float(at + 84 + 12 * c), l.duplicate()])
	for t: Array in out["turns"]:
		(t[1] as Dictionary).merge({"in": turn_in, "out": turn_in, "most": 1.0})
	(out["turns"] as Array).sort_custom(func(x: Array, y: Array) -> bool: return x[0] < y[0])
	return out


## The layer of a turn at `rate` degrees a second (left over 0): the leaf of the nearest slower speed on that side,
## its Play Speed drawn between the two leaves'; {} below half the slowest one's speed (ours).
static func turn_at(turns: Array, rate: float) -> Dictionary:
	var side := turns.filter(func(t: Array) -> bool: return t[0] * rate > 0.0)
	side.sort_custom(func(x: Array, y: Array) -> bool: return absf(x[0]) < absf(y[0]))
	if side.is_empty() or absf(rate) < absf(side[0][0]) * 0.5:
		return {}
	var out: Dictionary = (side[0][1] as Dictionary).duplicate()
	for i in range(1, side.size()):
		var a := absf(side[i - 1][0])
		out["speed"] = lerpf(side[i - 1][1]["speed"], side[i][1]["speed"], clampf((absf(rate) - a) / maxf(absf(side[i][0]) - a, 0.01), 0.0, 1.0))
		if absf(rate) <= absf(side[i][0]):
			break
	return out
