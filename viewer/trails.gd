extends Node3D
## Trails (Trail\*.trl, D3Game.trail_info; our clean-room description): a ribbon left behind between
## two points that move, such as a weapon's HP_Trail1 and HP_Trail2 in a swing, or a monster's two
## hardpoints in a whirlwind. The file gives how long the ribbon is (`length`: how many of the last
## ticks' positions it spans; our reading), how long it is laid (`duration`) and fades (`outro`), its
## colour and opacity along its length and over its life, and its textures, drawn by its shader map's
## formula as a rope's are. The width is the distance between the two points.

const TICK := 1.0 / 60.0

var g: Object = null
var infos := {}       # file -> trail_info
var material_of := Callable()  # (g, file, info) -> the ribbon's material, as a rope's (ropes.gd _material)
var live: Array = []  # [{info, a, b, owned, samples: [[pa, pb]], age, tick, mesh, im, material}]


## Lays the trail `file` between the points `a` and `b` follow. `owned`: nodes freed when it ends
## (markers made for it). `lasts`: how long it is laid, in place of the file's duration (the stroke of
## a swing, from its animation), when above 0.
func start(file: String, a: Node3D, b: Node3D, owned: Array = [], lasts := -1.0) -> void:
	if g == null or file.is_empty() or a == null or b == null or not material_of.is_valid():
		return
	if not infos.has(file):
		infos[file] = g.call("trail_info", file)
	var info: Dictionary = infos[file]
	if lasts > 0.0 and not info.is_empty():
		info = info.duplicate()
		info["duration"] = lasts
	if info.is_empty():
		for n: Node in owned:
			n.queue_free()
		return
	var im := ImmediateMesh.new()
	var mesh := MeshInstance3D.new()
	mesh.mesh = im
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh.material_override = material_of.call(g, file, info)
	add_child(mesh)
	live.append({"keep": clampi(int(info.get("length", 10)) + randi_range(0, maxi(int(info.get("length_delta", 0)), 0)), 3, 128),
			"info": info, "a": a, "b": b, "owned": owned, "samples": [], "age": 0.0, "tick": 0.0,
			"mesh": mesh, "im": im})


## A curve's value at `t` (0..1) from its nodes ({time, min, max}; the middle of min and max).
static func curve(c: Dictionary, t: float, zero: Variant) -> Variant:
	var nodes: Array = c.get("nodes", [])
	if nodes.is_empty():
		return zero
	var prev: Dictionary = nodes[0]
	if t <= float(prev["time"]):
		return (prev["min"] + prev["max"]) * 0.5
	for n: Dictionary in nodes:
		if float(n["time"]) >= t:
			var span := float(n["time"]) - float(prev["time"])
			var k := 0.0 if span <= 0.0 else (t - float(prev["time"])) / span
			return lerp((prev["min"] + prev["max"]) * 0.5, (n["min"] + n["max"]) * 0.5, k)
		prev = n
	return (prev["min"] + prev["max"]) * 0.5


func _process(delta: float) -> void:
	for i in range(live.size() - 1, -1, -1):
		var t: Dictionary = live[i]
		var info: Dictionary = t["info"]
		var duration := float(info.get("duration", 0.5))
		var life := duration + float(info.get("outro", 0.0))
		t["age"] = float(t["age"]) + delta
		# (asked before they are given a type: a freed one is an error, and its trail would never end)
		var alive := is_instance_valid(t["a"]) and is_instance_valid(t["b"])
		var a: Node3D = t["a"] if alive else null
		var b: Node3D = t["b"] if alive else null
		alive = alive and a.is_inside_tree() and b.is_inside_tree()
		if float(t["age"]) >= life or not alive:
			_end(t)
			live.remove_at(i)
			continue
		var samples: Array = t["samples"]
		t["tick"] = float(t["tick"]) + delta
		if float(t["age"]) <= duration:  # laid while it lasts; the outro only fades it
			while float(t["tick"]) >= TICK or samples.is_empty():
				samples.push_front([a.global_position, b.global_position])
				t["tick"] = maxf(float(t["tick"]) - TICK, 0.0)
		var keep := int(t["keep"])
		while samples.size() > keep:
			samples.pop_back()
		_draw(t, float(t["age"]) / maxf(life, 0.001))


func _draw(t: Dictionary, life_t: float) -> void:
	var im: ImmediateMesh = t["im"]
	im.clear_surfaces()
	var samples: Array = t["samples"]
	if samples.size() < 2:
		return
	var info: Dictionary = t["info"]
	var over_time: Color = curve(info.get("color_over_time", {}), life_t, Color.WHITE)
	var alpha: float = curve(info.get("alpha", {}), life_t, 1.0)
	var keep := float(t["keep"]) - 1.0
	var last := samples.size() - 1
	# drawn as a curve through the pairs, not from corner to corner (a long ribbon with fewer points between; ours)
	var between := 4 if last < 16 else 2 if last < 40 else 1
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in last * between + 1:
		var at := float(i) / between
		var along := at / keep
		var c: Color = curve(info.get("color_over_length", {}), along, Color.WHITE)
		var la: float = curve(info.get("alpha_over_length", {}), along, 1.0)
		var col := Color(c.r * over_time.r, c.g * over_time.g, c.b * over_time.b, clampf(alpha * la * c.a, 0.0, 1.0))
		im.surface_set_color(col)
		im.surface_set_uv(Vector2(along, 0.0))
		im.surface_add_vertex(_on_curve(samples, 0, at))
		im.surface_set_color(col)
		im.surface_set_uv(Vector2(along, 1.0))
		im.surface_add_vertex(_on_curve(samples, 1, at))
	im.surface_end()


## The place `at` pairs from the newest on the curve through one edge's points.
static func _on_curve(samples: Array, edge: int, at: float) -> Vector3:
	var last := samples.size() - 1
	var i := mini(int(at), last)
	var p: Vector3 = samples[i][edge]
	if i == last or at == float(i):
		return p
	return p.cubic_interpolate(samples[i + 1][edge], samples[maxi(i - 1, 0)][edge], samples[mini(i + 2, last)][edge], at - i)


func _end(t: Dictionary) -> void:
	if is_instance_valid(t["mesh"]):
		(t["mesh"] as Node).queue_free()
	for n: Variant in t["owned"]:
		if is_instance_valid(n):
			n.queue_free()


## Markers at two hardpoints of an actor (by their name hashes) that follow its bones: [a, b, owned],
## or [] when its appearance lacks either.
static func markers(skeleton: Skeleton3D, owner_node: Node3D, hardpoints: Array, h1: int, h2: int) -> Array:
	var out: Array = []
	var owned: Array = []
	for h: int in [h1, h2]:
		var hp: Dictionary = {}
		for p: Dictionary in hardpoints:
			if int(p.get("hash", 0)) == h:
				hp = p
		if hp.is_empty():
			for n: Node in owned:
				n.queue_free()
			return []
		var marker := Node3D.new()
		var b := Attachments.bone_of(skeleton, int(hp.get("bone", -1))) if skeleton != null else -1
		if b >= 0:
			var follow := BoneAttachment3D.new()
			follow.bone_idx = b
			skeleton.add_child(follow)
			follow.add_child(marker)
			marker.transform = Attachments.offset(skeleton, hp)
			owned.append(follow)
		else:
			owner_node.add_child(marker)
			marker.transform = Attachments.transform_of(hp)
			owned.append(marker)
		out.append(marker)
	out.append(owned)
	return out
