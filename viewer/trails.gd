extends Node3D
## Trails (Trail\*.trl, D3Game.trail_info; our clean-room description): a ribbon left behind between
## two points that move, such as a weapon's HP_Trail1 and HP_Trail2 in a swing, or a monster's two
## hardpoints in a whirlwind. The file gives how long the ribbon is (`length`: how many of the last
## ticks' positions it spans; our reading), how long it is laid (`duration`) and fades (`outro`), its
## colour and opacity along its length and over its life, and its texture (scrolled and tiled) drawn
## additively when its shader map says "additive". The width is the distance between the two points.

const TICK := 1.0 / 60.0
## How much a "bloom" shader map's trail is strengthened, its colour and its opacity each (ours, for the
## game's glow: the textures keep their shape in the alpha, Trail_phys_sharp at most 0.45)
const BLOOM := 2.0

var g: Object = null
var infos := {}       # file -> trail_info
var textures := {}    # texture file -> Texture2D (null when unreadable)
var live: Array = []  # [{info, a, b, owned, samples: [[pa, pb]], age, tick, mesh, im, material}]


## Lays the trail `file` between the points `a` and `b` follow. `owned`: nodes freed when it ends
## (markers made for it). `lasts`: how long it is laid, in place of the file's duration (the stroke of
## a swing, from its animation), when above 0.
func start(file: String, a: Node3D, b: Node3D, owned: Array = [], lasts := -1.0) -> void:
	if g == null or file.is_empty() or a == null or b == null:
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
	mesh.material_override = _material(info)
	add_child(mesh)
	live.append({"info": info, "a": a, "b": b, "owned": owned, "samples": [], "age": 0.0, "tick": 0.0,
			"mesh": mesh, "im": im})


func _material(info: Dictionary) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.vertex_color_use_as_albedo = true
	m.no_depth_test = false
	if String(info.get("shader_map", "")).to_lower().contains("additive"):
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	if String(info.get("shader_map", "")).to_lower().contains("bloom"):
		m.albedo_color = Color(BLOOM, BLOOM, BLOOM, BLOOM)  # the game's bloom brightens it; ours: a stronger
		# colour and opacity (a material colour, not the vertices': those are kept to 0..1)
	var texs: Array = info.get("textures", [])
	if not texs.is_empty():
		var t: Dictionary = texs[0]
		m.albedo_texture = _texture(String(t.get("file", "")))
		var tiling: Vector2 = t.get("tiling", Vector2.ONE)
		m.uv1_scale = Vector3(tiling.x, tiling.y, 1.0)
		m.set_meta("scroll", t.get("scroll", Vector2.ZERO))
		m.texture_repeat = true
	return m


func _texture(file: String) -> Texture2D:
	if file.is_empty():
		return null
	if not textures.has(file):
		var image: Image = g.call("texture", file) if bool(g.call("has", file)) else null
		if image != null and image.is_compressed():
			image.decompress()
		textures[file] = ImageTexture.create_from_image(image) if image != null else null
	return textures[file]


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
		var keep := maxi(int(info.get("length", 10)), 2)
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
	var m: StandardMaterial3D = (t["mesh"] as MeshInstance3D).material_override
	var scroll: Vector2 = m.get_meta("scroll", Vector2.ZERO)
	m.uv1_offset = Vector3(scroll.x * float(t["age"]), scroll.y * float(t["age"]), 0.0)
	var keep := maxf(float(info.get("length", 10)) - 1.0, 1.0)
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in samples.size():
		var along := float(i) / keep
		var c: Color = curve(info.get("color_over_length", {}), along, Color.WHITE)
		var la: float = curve(info.get("alpha_over_length", {}), along, 1.0)
		var col := Color(c.r * over_time.r, c.g * over_time.g, c.b * over_time.b, clampf(alpha * la * c.a, 0.0, 1.0))
		im.surface_set_color(col)
		im.surface_set_uv(Vector2(along, 0.0))
		im.surface_add_vertex(samples[i][0])
		im.surface_set_color(col)
		im.surface_set_uv(Vector2(along, 1.0))
		im.surface_add_vertex(samples[i][1])
	im.surface_end()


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
