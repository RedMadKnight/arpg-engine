## Ropes (.rop, D3Game.rope_info): a textured strip between two actors (or places), turned to the
## camera, rebuilt each frame as they move. From the file: the colour and alpha over the rope's time
## and over its length, the width over time and over length (game units), the texture (the diffuse
## slot, else the alpha one; with slot 16's brightness as its alpha when there is one: ours) repeated Texture Repeat Count times a unit of length, blended as the
## shader map's name says (additive, alpha; a rope's own shader map, as additive: ours), and its time: System Duration (+ a random part of the
## Delta) then the Outro, fading out; none (0) lasts until removed. Its ends move by six curves (a bolt shoots
## out and draws back: the "along" ones are shares of its length), its knots stand off the straight line by the
## jitter (lightning) and the wave, or hang by themselves when it has a physics file; the line drawn goes
## smoothly through them. Its events set off the sparks, glows and hum at its head, tail or every knot. All by
## the clean-room description braki2 _opis_rope_draw. Ours: a straight one in KNOTS pieces, and the heights of
## the points on an actor (ROPE_HEIGHTS).
extends Node

const KNOTS := 16
const ROPE_HEIGHTS := {0: 3.0, 1: 3.0, 2: 4.5, 3: 3.5, 4: 3.5, 5: 6.0}  # default, pelvis, chest, left hand, right hand, head
const DEFAULT_HEIGHT := 3.0
const SLOT_MASK := 16

var main: Node = null
var infos := {}
var materials := {}  # rope file -> ShaderMaterial
var shaders := {}    # blend mode -> Shader
const SHADER := preload("res://viewer/rope.gdshader")
const MOVES := ["from_up", "from_along", "from_side", "to_up", "to_along", "to_side"]
const FLAG_KNOTS_BY_LENGTH := 1 << 5
const FLAG_ON_FLOOR := 1 << 6             # its far end lies on the ground
const FLAG_JITTER_BY_LENGTH := 1 << 7     # shorter than its expected length it shakes the less
const LEAST_KNOTS := 2
const MOST_KNOTS := 16
const BETWEEN := 4                        # points drawn to a knot
const TICK := 1.0 / 60.0                  # its jitter and its string go by the game's updates
const MOST_TICKS := 4                     # caught up in one frame at most (ours)
const SETTLE := 50                        # updates a hanging one is run before it is first seen
const GRAVITY := 43.2                     # units a second squared, when its physics file has gravity
const PHYSICS_GRAVITY := 1 << 2
const TIGHTEN := 4                        # passes over a hanging one's knots an update (ours)
const MESSAGE_CREATED := 4000
const MESSAGE_DELETED := 4001
const TRIGGER_ADD := 0
const FLAG_INFINITE := 1 << 3  # it lasts until removed, its curves over and over in its duration (the description's point 2)
const FLAG_REPEAT_BY_LENGTH := 1 << 4  # the texture repeats by the rope's length, else that often over the whole of it
# the width curves are a half-width on the screen (braki2 _opis_rope_draw): in the game's units times the tangent
# of half its camera's view angle (35 degrees), wider the more upright the rope stands on the screen (its 16:9)
const WIDTH_TAN := 0.3153
const FLIPBOOK := 3                    # a texture block's mode; its frames, at most (rope.gdshader)
const MAX_FRAMES := 16
const WIDTH_ASPECT := 16.0 / 9.0
var ropes := []   # [{"node", "info", "from", "to", "from_h", "to_h", "age", "life", "outro"}]


## A rope from `from` to `to` (each a Node3D or a Vector3 in the game's space) at those heights; its
## node (freed when its time is up, or by the caller), or null.
## `longest`: seconds one whose file gives no duration lasts (0: until it is removed). `worn`: on its actor for
## good when its file says so (FLAG_INFINITE); ours: any other infinite one still ends with its duration, as
## not everyone who plays one takes it away.
func play(file: String, from: Variant, from_height: float, to: Variant, to_height: float, longest := 0.0,
		worn := false) -> Node3D:
	var g: Object = main.call("_native_game")
	if g == null or not bool(g.call("has", file)) or main.walker == null or not is_instance_valid(main.walker):
		return null
	if not infos.has(file):
		infos[file] = g.call("rope_info", file)
	var info: Dictionary = infos[file]
	if info.is_empty() or int(info.get("width", LEAST_KNOTS)) < LEAST_KNOTS:  # (fewer than two knots: not made at all)
		return null
	var mat := _material(g, file, info)
	var node := MeshInstance3D.new()
	node.name = "Rope_" + file.get_file().get_basename().validate_node_name()
	node.mesh = ImmediateMesh.new()
	node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	main.walker.get_parent().add_child(node)
	var life := float(info.get("duration", 0.0)) + randf() * float(info.get("duration_delta", 0.0))
	var period := life
	if worn and int(info.get("flags", 0)) & FLAG_INFINITE:
		life = 0.0
	elif life <= 0.0:
		life = longest
	var outro := float(info.get("outro", 0.0)) + randf() * float(info.get("outro_delta", 0.0))
	var r := {"node": node, "info": info, "from": from, "to": to, "from_h": from_height, "to_h": to_height,
			"age": 0.0, "made": Engine.get_process_frames(), "life": life, "outro": outro, "period": period if period > 0.0 else 1.0, "draws": {}}
	for name: String in MOVES + ["jitter_rate", "separation", "wave_x", "wave_y", "wave_frequency", "wave_speed",
			"width_time", "width_length", "alpha", "alpha_length"]:
		r["draws"][name] = randf()  # where between a curve's min and max this rope is
	r["bent"] = moves_off(info)
	ropes.append(r)
	_events(r, MESSAGE_CREATED)
	return node


## Whether the rope leaves the straight line between its ends: by a physics file, jitter or a wave.
static func moves_off(info: Dictionary) -> bool:
	if not String(info.get("physics", "")).is_empty():
		return true
	for name: String in ["wave_x", "wave_y"]:
		for n: Array in info.get(name, []):
			if float(n[0]) != 0.0 or float(n[1]) != 0.0:
				return true
	for n: Array in info.get("jitter", []):
		if not (n[0] as Vector3).is_zero_approx() or not (n[1] as Vector3).is_zero_approx():
			return true
	return false


## A rope of a buff's group: it is taken away with the buff, so it lasts until then when its file says so.
func keep(node: Node) -> void:
	for r: Dictionary in ropes:
		if is_instance_valid(r["node"]) and r["node"] == node and int((r["info"] as Dictionary).get("flags", 0)) & FLAG_INFINITE:
			r["life"] = 0.0


## The world shown is left, its ropes with it: nothing comes at their end.
func clear() -> void:
	ropes.clear()


## How many knots a rope of that length has: by its length, else the file's own number.
static func knots_of(info: Dictionary, length: float) -> int:
	var n := int(length * float(info.get("knots_per_foot", 1.0))) if int(info.get("flags", 0)) & FLAG_KNOTS_BY_LENGTH \
			else int(info.get("width", LEAST_KNOTS))
	return clampi(n, LEAST_KNOTS, MOST_KNOTS)


## Its events of `message` (4000 as it comes, 4001 as it goes): each put on its head, its tail or every knot
## (hash33 of those words; any other name: the head), going along with it. What comes at its end stands where it was.
func _events(r: Dictionary, message: int) -> void:
	var groups: Node = main.get("effect_groups")
	if groups == null:
		return
	for e: Dictionary in (r["info"] as Dictionary).get("events", []):
		if int(e["message"]) != message or int(e["trigger"]) != TRIGGER_ADD:
			continue
		if hashes.is_empty():
			for word: String in ["tail", "knots"]:
				hashes[word] = int(ClassDB.class_call_static("D3Game", "hash33", word))
		var on := "head"
		for word: String in hashes:
			if int(e["hardpoint"]) == hashes[word]:
				on = word
		if message == MESSAGE_DELETED:
			if r.has("last"):
				var ends: Array = r["last"]
				var handle: int = groups.call("play_item", e, null, ends[1] if on == "tail" else ends[0])
				if handle != 0:  # one without an end of its own goes too
					get_tree().create_timer(float(groups.get("ACTOR_LINGER"))).timeout.connect(func() -> void: groups.call("remove", handle))
			continue
		(r.get_or_add("waits", []) as Array).append([e, on])  # (put out once it is first drawn: its knots are known then)


var hashes := {}


## The nodes its events hang on, made as they are first needed: "head", "tail", or one of its knots.
func _hold(r: Dictionary, key: Variant) -> Node3D:
	var holds: Dictionary = r.get_or_add("holds", {})
	if not holds.has(key):
		var node := Node3D.new()
		(r["node"] as Node).add_child(node)
		holds[key] = node
	return holds[key]


func _put_events(r: Dictionary, knots: PackedVector3Array) -> void:
	var groups: Node = main.get("effect_groups")
	for w: Array in r.get("waits", []):
		var keys: Array = range(knots.size()) if w[1] == "knots" else [w[1]]
		for key: Variant in keys:
			_hold(r, key)
	_place_holds(r, knots)
	for w: Array in r.get("waits", []):
		var keys: Array = range(knots.size()) if w[1] == "knots" else [w[1]]
		for key: Variant in keys:
			groups.call("play_item", w[0], _hold(r, key), Vector3.ZERO)
	r.erase("waits")


## The nodes moved with the rope, each looking along it.
func _place_holds(r: Dictionary, knots: PackedVector3Array) -> void:
	var last := knots.size() - 1
	for key: Variant in r.get("holds", {}):
		var i: int = last if key is String and key == "tail" else 0 if key is String else mini(int(key), last)
		var way := knots[mini(i + 1, last)] - knots[maxi(i - 1, 0)]
		var node: Node3D = r["holds"][key]
		if is_instance_valid(node):
			node.transform = Transform3D(Basis(Quaternion(Vector3.RIGHT, way.normalized())) if way.length() > 0.001 else Basis.IDENTITY, knots[i])


## A rope an actor wears between two of its own hardpoints (an event of trigger 11, ADD_ROPE: the arcane
## sentry's beam, a thunderbolt from the sky to the ground): it moves with them and ends with the actor.
## Null when the appearance lacks one of them. `worn`: for good, when its file says so (play).
func play_on(file: String, piece: Node3D, app: String, hash: int, hash2: int, worn := true) -> Node3D:
	var g: Object = main.call("_native_game")
	var ends: Array = []
	for h: int in [hash, hash2]:
		var end := Node3D.new()
		end.set_meta("rope_end", true)
		if g == null or not bool(main.call("_mount_on_hardpoint", g, piece, app, h, end)):
			end.free()
			for made: Node3D in ends:
				made.queue_free()
			return null
		ends.append(end)
	var node := play(file, ends[0], 0.0, ends[1], 0.0, 0.0, worn)
	for end: Node3D in ends:
		if node == null:
			end.queue_free()
		else:
			node.tree_exited.connect(func() -> void:
				if is_instance_valid(end):
					end.queue_free(), CONNECT_ONE_SHOT)
	return node


func _drawn_so(mode: String) -> Shader:
	if not shaders.has(mode):
		var shader := Shader.new()
		shader.code = SHADER.code.replace("blend_mix;", mode + ";")
		shaders[mode] = shader
	return shaders[mode]


## Every way the ropes and trails are drawn (made ready while a world loads: main.gd _warm_flash).
func all_shaders() -> Array[Shader]:
	var out: Array[Shader] = []
	for mode: Variant in (main.ParticleSystem as GDScript).BLENDS.values():
		out.append(_drawn_so(String(mode)))
	return out


## The rope file's material, made once: its shader map's formula (particle_programs.gd), as a particle's; an
## unknown one its diffuse and opacity textures with the strengths the map's name gives.
func _material(g: Object, file: String, info: Dictionary) -> ShaderMaterial:
	if materials.has(file):
		return materials[file]
	var lib: GDScript = main.ParticleSystem
	var tokens: Dictionary = lib.blend_tokens(String(info.get("shader_map", "")))
	var blend: String = lib.pass_blend(info.get("shader_pass", {}), String(tokens["blend"]))
	var mode := String(lib.BLENDS.get(blend, "blend_add"))  # a map of its own name: added (ours)
	var mat := ShaderMaterial.new()
	mat.shader = _drawn_so(mode)
	mat.set_shader_parameter("premultiply", blend == "premultiplied")
	var texture_of := func(tex: String) -> Array: return main.call("_particle_texture", g, tex)
	var by := {}
	for t: Dictionary in info.get("textures", []):
		if not by.has(int(t["slot"])) and not String(t["texture"]).is_empty():
			by[int(t["slot"])] = t
	var first: Dictionary = by.get(lib.SLOT_DIFFUSE, by.get(lib.SLOT_ALPHA, {}))
	var got: Array = texture_of.call(String(first["texture"])) if not first.is_empty() else []
	if not got.is_empty() and got[0] != null and not lib.by_program(mat, info, texture_of, got[0]):
		mat.set_shader_parameter("tex_a", got[0])
		lib._move(mat, "", first)
		if by.has(lib.SLOT_DIFFUSE) and by.has(lib.SLOT_ALPHA):
			var mask: Array = texture_of.call(String(by[lib.SLOT_ALPHA]["texture"]))
			if not mask.is_empty():
				mat.set_shader_parameter("tex_b", mask[0])
				lib._move(mat, "mask_", by[lib.SLOT_ALPHA])
		mat.set_shader_parameter("colour_gain", float(tokens["colour_multiplier"]))
		mat.set_shader_parameter("alpha_multiplier", float(tokens["alpha_multiplier"]))
	if not first.is_empty() and int(first.get("mode", 0)) == FLIPBOOK and got.size() > 1:
		var rects: Array = got[1]
		var packed: Array[Vector4] = []
		for i in MAX_FRAMES:
			var r: Rect2 = rects[i] if i < rects.size() else Rect2(0, 0, 1, 1)
			packed.append(Vector4(r.position.x, r.position.y, r.size.x, r.size.y))
		mat.set_shader_parameter("frames", packed)
		mat.set_shader_parameter("frame_count", clampi(rects.size(), 1, MAX_FRAMES))
		mat.set_shader_parameter("frame_rate", float(first["frame_rate"]))
		mat.set_shader_parameter("frame_first", float(first["start_frame"]))
	materials[file] = mat
	return mat


static func height_of(position: Variant) -> float:
	return float(ROPE_HEIGHTS.get(int(position), DEFAULT_HEIGHT)) if position is float or position is int else DEFAULT_HEIGHT


## A curve's value at t (0..1): nodes [min, max, time], `draw` of the way from min to max, lerped.
static func _at(nodes: Array, t: float, otherwise: Variant, draw := 0.5) -> Variant:
	if nodes.is_empty():
		return otherwise
	var before: Array = nodes[0]
	for n: Array in nodes:
		if float(n[2]) > t:
			var k := clampf((t - float(before[2])) / maxf(float(n[2]) - float(before[2]), 0.0001), 0.0, 1.0)
			var a: Variant = _mid(before, draw)
			var b: Variant = _mid(n, draw)
			return a.lerp(b, k) if not a is float else lerpf(a, b, k)
		before = n
	return _mid(before, draw)


static func _mid(n: Array, draw: float) -> Variant:
	return n[0].lerp(n[1], draw) if not n[0] is float else lerpf(float(n[0]), float(n[1]), draw)


## What a rope's curves along its length give at each of its points: worked out once, its draws being its own.
func _lengthwise(r: Dictionary, last: int) -> Array:
	var made: Array = r.get("lengthwise", [])
	if made.is_empty() or (made[0] as PackedFloat32Array).size() != last + 1:
		var widths := PackedFloat32Array()
		var colours := PackedColorArray()
		for i in last + 1:
			var k := float(i) / last
			widths.append(_curve(r, "width_length", k, 1.0))
			var c: Color = _at((r["info"] as Dictionary).get("colour_length", []), k, Color.WHITE)
			c.a = _curve(r, "alpha_length", k, 1.0)
			colours.append(c)
		made = [widths, colours]
		r["lengthwise"] = made
	return made


## The wave's two amplitudes at each knot, as much its own.
func _waves(r: Dictionary, n: int) -> PackedVector2Array:
	if not r.has("waves"):
		var made := PackedVector2Array()
		for i in n:
			made.append(Vector2(_curve(r, "wave_x", float(i) / (n - 1)), _curve(r, "wave_y", float(i) / (n - 1))))
		r["waves"] = made
	return r["waves"]


func _point(end: Variant, height: float) -> Variant:
	if typeof(end) == TYPE_OBJECT:
		if not is_instance_valid(end):  # (asked first: `is` on a freed one is an error)
			return null
		var piece := end as Node3D
		if piece.has_meta("rope_end"):  # a hardpoint of an actor: where it is now, in the world's space
			if not piece.is_inside_tree() or main.walker == null or not is_instance_valid(main.walker):
				return null
			return (main.walker.get_parent() as Node3D).to_local(piece.global_position)
		return piece.position + Vector3(0, 0, height * piece.scale.z)
	return (end as Vector3) + Vector3(0, 0, height) if end is Vector3 else null


func _process(delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	var kept := []
	for r: Dictionary in ropes:
		if not is_instance_valid(r["node"]):  # (asked before it is given a type: a freed one is an error)
			_events(r, MESSAGE_DELETED)
			continue
		var node: MeshInstance3D = r["node"]
		r["age"] = float(r["age"]) + delta
		var life := float(r["life"])
		var outro := float(r["outro"])
		var a: Variant = _point(r["from"], float(r["from_h"]))
		var b: Variant = _point(r["to"], float(r["to_h"]))
		if a == null or b == null or (life > 0.0 and float(r["age"]) > life + outro):
			_events(r, MESSAGE_DELETED)
			main.ParticleSystem.let_go(node)
			continue
		kept.append(r)
		node.visible = typeof(r["from"]) != TYPE_OBJECT or not (r["from"] as Node).has_meta("rope_end") \
				or (r["from"] as Node3D).is_visible_in_tree()  # (hidden with the actor that wears it)
		if not node.visible:
			continue
		if int(r["made"]) == Engine.get_process_frames() and typeof(r["from"]) == TYPE_OBJECT and (r["from"] as Node).has_meta("rope_end"):
			continue  # (its ends take their bones' places only by the next frame)
		_draw(r, node, a, b, camera, delta)
	ropes = kept


func _curve(r: Dictionary, name: String, t: float, otherwise := 0.0) -> float:
	return float(_at((r["info"] as Dictionary).get(name, []), t, otherwise, float(r["draws"][name])))


## The rope's knots now, in its own space: its two ends (moved by their curves) and what stands between them.
func _knots(r: Dictionary, a: Vector3, b: Vector3, t: float, delta: float) -> PackedVector3Array:
	var info: Dictionary = r["info"]
	var length := a.distance_to(b)
	var along := (b - a) / length if length > 0.001 else Vector3.RIGHT
	var side := Vector3(0, 0, 1).cross(along)  # level, square to it
	side = side.normalized() if side.length() > 0.001 else Vector3(0, 1, 0)
	a += Vector3(0, 0, 1) * _curve(r, "from_up", t) + along * length * _curve(r, "from_along", t) + side * _curve(r, "from_side", t)
	b += Vector3(0, 0, 1) * _curve(r, "to_up", t) - along * length * _curve(r, "to_along", t) + side * _curve(r, "to_side", t)
	if int(info.get("flags", 0)) & FLAG_ON_FLOOR and main.get("walk_map") != null:
		var floor_at := float(main.walk_map.height_at(b))
		if not is_nan(floor_at):
			b.z = floor_at
	if not bool(r["bent"]):
		return PackedVector3Array([a, b])
	if not r.has("count"):
		r["count"] = knots_of(info, length)
	var n: int = r["count"]
	var ticks := 0
	r["behind"] = float(r.get("behind", 0.0)) + delta
	while float(r["behind"]) >= TICK and ticks < MOST_TICKS:
		r["behind"] = float(r["behind"]) - TICK
		ticks += 1
	if ticks == MOST_TICKS:
		r["behind"] = 0.0
	if not String(info.get("physics", "")).is_empty():
		return _hang(r, a, b, n, t, ticks)
	var up := along.cross(side)
	var off := _shake(r, n, t, ticks, length)
	var turn := TAU * float(r["age"]) * _curve(r, "wave_speed", t)
	var often := _curve(r, "wave_frequency", t)
	var waves := _waves(r, n)
	var out := PackedVector3Array()
	for i in n:
		var k := float(i) / (n - 1)
		var angle := TAU * often * k + turn
		var o := off[i]
		out.append(a.lerp(b, k) + up * (o.x + cos(angle) * waves[i].x) \
				+ side * (o.y + sin(angle) * waves[i].y) + along * o.z)
	return out


## The jitter: every knot goes to a place drawn within the amplitude at its share of the length (x up, y aside,
## z along) by the approach speed's share an update; new places as often as the rate says (1 is every update).
func _shake(r: Dictionary, n: int, t: float, ticks: int, length: float) -> PackedVector3Array:
	var info: Dictionary = r["info"]
	var nodes: Array = info.get("jitter", [])
	var now: PackedVector3Array = r.get("off", PackedVector3Array())
	var goal: PackedVector3Array = r.get("goal", PackedVector3Array())
	if now.is_empty():
		now.resize(n)
		goal.resize(n)
		r["turn"] = 1.0
		ticks = maxi(ticks, 1)
	var speed := clampf(float(info.get("jitter_approach", 0.01)), 0.0, 1.0)
	for tick in ticks:
		r["turn"] = float(r["turn"]) + _curve(r, "jitter_rate", t)
		if float(r["turn"]) > 1.0:
			r["turn"] = float(r["turn"]) - 1.0
			for i in n:
				var most: Vector3 = _at(nodes, float(i) / (n - 1), Vector3.ZERO, randf())
				goal[i] = Vector3(randf_range(-most.x, most.x), randf_range(-most.y, most.y), randf_range(-most.z, most.z))
		for i in n:
			now[i] = now[i].lerp(goal[i], speed)
	r["off"] = now
	r["goal"] = goal
	var share := 1.0
	var expected := float(info.get("expected_length", 0.0))
	if int(info.get("flags", 0)) & FLAG_JITTER_BY_LENGTH and expected > 0.0:
		share = minf(length / expected, 1.0)
	if share == 1.0:
		return now
	var out := now.duplicate()
	for i in n:
		out[i] *= share
	return out


## A rope with a physics file: a string of knots held at the separation, its ends pinned, falling by the file's
## gravity; run a while before it is first seen. (Its stiffness, taper, drag and wind are left out: ours.)
func _hang(r: Dictionary, a: Vector3, b: Vector3, n: int, t: float, ticks: int) -> PackedVector3Array:
	var now: PackedVector3Array = r.get("off", PackedVector3Array())
	var was: PackedVector3Array = r.get("goal", PackedVector3Array())
	if now.is_empty():
		for i in n:
			now.append(a.lerp(b, float(i) / (n - 1)))
		was = now.duplicate()
		var g: Object = main.call("_native_game")
		var file: Dictionary = g.call("physics_info", String(r["info"]["physics"])) if g != null else {}
		r["fall"] = -GRAVITY + float(file.get("air_buoyancy", 0.0)) * 3600.0 if int(file.get("flags", 0)) & PHYSICS_GRAVITY else 0.0
		r["slow"] = clampf(1.0 - float(file.get("linear_damping", 0.0)) * TICK, 0.0, 1.0)
		ticks = SETTLE
	var apart := maxf(_curve(r, "separation", t, 1.0), 0.001)
	for tick in ticks:
		for i in range(1, n - 1):
			var here := now[i]
			now[i] += (here - was[i]) * float(r["slow"]) + Vector3(0, 0, float(r["fall"])) * TICK * TICK
			was[i] = here
		for pass_no in TIGHTEN:
			now[0] = a
			now[n - 1] = b
			for i in n - 1:
				var way := now[i + 1] - now[i]
				var length := way.length()
				if length < 0.0001:
					continue
				var pull := way * ((length - apart) / length)
				var first := i == 0
				var end := i == n - 2
				if first and end:
					continue
				now[i] += Vector3.ZERO if first else pull if end else pull * 0.5
				now[i + 1] -= Vector3.ZERO if end else pull if first else pull * 0.5
	now[0] = a
	now[n - 1] = b
	r["off"] = now
	r["goal"] = was
	return now


## The points drawn: evenly over a straight one, on a smooth curve through the knots of another.
static func drawn_points(knots: PackedVector3Array) -> PackedVector3Array:
	var out := PackedVector3Array()
	var n := knots.size()
	if n == 2:
		for i in KNOTS + 1:
			out.append(knots[0].lerp(knots[1], float(i) / KNOTS))
		return out
	var count := n * BETWEEN
	for i in count:
		var at := float(i) / (count - 1) * (n - 1)
		var k := mini(int(at), n - 2)
		out.append(knots[k].cubic_interpolate(knots[k + 1], knots[maxi(k - 1, 0)], knots[mini(k + 2, n - 1)], at - k))
	return out


func _draw(r: Dictionary, node: MeshInstance3D, a: Vector3, b: Vector3, camera: Camera3D, delta := 0.0) -> void:
	var info: Dictionary = r["info"]
	var life := float(r["life"])
	var age := float(r["age"])
	var t := clampf(age / life, 0.0, 1.0) if life > 0.0 else fmod(age / float(r["period"]), 1.0)
	var fade := 1.0
	if life > 0.0 and age > life:
		fade = 1.0 - clampf((age - life) / maxf(float(r["outro"]), 0.001), 0.0, 1.0)
	var colour: Color = _at(info.get("colour_time", []), t, Color.WHITE)
	var alpha := _curve(r, "alpha", t, 1.0) * fade
	var width := _curve(r, "width_time", t, 1.0)
	var knots := _knots(r, a, b, t, delta)
	r["last"] = [knots[0], knots[knots.size() - 1]]
	if r.has("waits"):
		_put_events(r, knots)
	else:
		_place_holds(r, knots)
	var points := drawn_points(knots)
	var last := points.size() - 1
	var length := 0.0
	for i in last:
		length += points[i].distance_to(points[i + 1])
	var repeat := float(info.get("texture_repeat", 1.0)) \
			* (length if int(info.get("flags", 0)) & FLAG_REPEAT_BY_LENGTH else 1.0)
	var see := Vector3(0, 0, 1)
	if camera != null:  # the camera's place in the rope's (the world's) space
		var parent := node.get_parent() as Node3D
		see = parent.to_local(camera.global_position) if parent != null else camera.global_position
	var mesh: ImmediateMesh = node.mesh
	mesh.clear_surfaces()
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var straight := knots.size() == 2
	var along := (knots[knots.size() - 1] - knots[0]).normalized() if length > 0.001 else Vector3.RIGHT
	if camera != null and along.length() > 0.001:
		var parent := node.get_parent() as Node3D
		var seen := camera.global_transform.basis.inverse() * (parent.global_transform.basis * along if parent != null else along)
		var flat := Vector2(seen.x, seen.y)
		if flat.length() > 0.001:
			flat = flat.normalized()
			width *= WIDTH_TAN * sqrt(flat.x * flat.x + WIDTH_ASPECT * WIDTH_ASPECT * flat.y * flat.y)
		else:
			width *= WIDTH_TAN
	else:
		width *= WIDTH_TAN
	var by_length := _lengthwise(r, last)
	var widths: PackedFloat32Array = by_length[0]
	var colours: PackedColorArray = by_length[1]
	for i in last + 1:
		var k := float(i) / last
		var p := points[i]
		if not straight:  # square to the line where it is
			var here := points[mini(i + 1, last)] - points[maxi(i - 1, 0)]
			along = here.normalized() if here.length() > 0.001 else along
		var side := along.cross(see - p).normalized() if (see - p).length() > 0.001 else Vector3.UP
		var w := width * widths[i]
		var c := colour * colours[i]
		c.a = clampf(alpha * colours[i].a, 0.0, 1.0)
		mesh.surface_set_color(c)
		mesh.surface_set_uv(Vector2(0.0, k * repeat))  # the texture's height along the rope
		mesh.surface_add_vertex(p - side * w)
		mesh.surface_set_color(c)
		mesh.surface_set_uv(Vector2(1.0, k * repeat))
		mesh.surface_add_vertex(p + side * w)
	mesh.surface_end()
