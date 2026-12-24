## Ropes (.rop, D3Game.rope_info): a textured strip between two actors (or places), turned to the
## camera, rebuilt each frame as they move. From the file: the colour and alpha over the rope's time
## and over its length, the width over time and over length (game units), the texture (the diffuse
## slot, else the alpha one; with slot 16's brightness as its alpha when there is one: ours) repeated Texture Repeat Count times a unit of length, blended as the
## shader map's name says (additive, alpha; a rope's own shader map, as additive: ours), and its time: System Duration (+ a random part of the
## Delta) then the Outro, fading out; none (0) lasts until removed. Ours: a straight strip in KNOTS
## pieces (no sag, stiffness or jitter), and the heights of the points on an actor (ROPE_HEIGHTS).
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
	if info.is_empty():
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
	ropes.append({"node": node, "info": info, "from": from, "to": to, "from_h": from_height, "to_h": to_height,
			"age": 0.0, "life": life, "outro": outro, "period": period if period > 0.0 else 1.0})
	return node


## A rope an actor wears between two of its own hardpoints (an event of trigger 11, ADD_ROPE: the arcane
## sentry's beam, a thunderbolt from the sky to the ground): it moves with them and ends with the actor.
## Null when the appearance lacks one of them.
func play_on(file: String, piece: Node3D, app: String, hash: int, hash2: int) -> Node3D:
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
	var node := play(file, ends[0], 0.0, ends[1], 0.0, 0.0, true)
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


## A curve's value at t (0..1): nodes [min, max, time], the middle of min and max, lerped.
static func _at(nodes: Array, t: float, otherwise: Variant) -> Variant:
	if nodes.is_empty():
		return otherwise
	var mid := func(n: Array) -> Variant:
		return (n[0] as Color).lerp(n[1], 0.5) if n[0] is Color else (float(n[0]) + float(n[1])) * 0.5
	var before: Array = nodes[0]
	for n: Array in nodes:
		if float(n[2]) > t:
			var k := clampf((t - float(before[2])) / maxf(float(n[2]) - float(before[2]), 0.0001), 0.0, 1.0)
			var a: Variant = mid.call(before)
			var b: Variant = mid.call(n)
			return (a as Color).lerp(b, k) if a is Color else lerpf(a, b, k)
		before = n
	return mid.call(before)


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
			continue
		var node: MeshInstance3D = r["node"]
		r["age"] = float(r["age"]) + delta
		var life := float(r["life"])
		var outro := float(r["outro"])
		var a: Variant = _point(r["from"], float(r["from_h"]))
		var b: Variant = _point(r["to"], float(r["to_h"]))
		if a == null or b == null or (life > 0.0 and float(r["age"]) > life + outro):
			node.queue_free()
			continue
		kept.append(r)
		node.visible = typeof(r["from"]) != TYPE_OBJECT or not (r["from"] as Node).has_meta("rope_end") \
				or (r["from"] as Node3D).is_visible_in_tree()  # (hidden with the actor that wears it)
		if not node.visible:
			continue
		_draw(r, node, a, b, camera)
	ropes = kept


func _draw(r: Dictionary, node: MeshInstance3D, a: Vector3, b: Vector3, camera: Camera3D) -> void:
	var info: Dictionary = r["info"]
	var life := float(r["life"])
	var age := float(r["age"])
	var t := clampf(age / life, 0.0, 1.0) if life > 0.0 else fmod(age / float(r["period"]), 1.0)
	var fade := 1.0
	if life > 0.0 and age > life:
		fade = 1.0 - clampf((age - life) / maxf(float(r["outro"]), 0.001), 0.0, 1.0)
	var colour: Color = _at(info.get("colour_time", []), t, Color.WHITE)
	var alpha := float(_at(info.get("alpha", []), t, 1.0)) * fade
	var width := float(_at(info.get("width_time", []), t, 1.0))
	var length := a.distance_to(b)
	var repeat := float(info.get("texture_repeat", 1.0)) \
			* (length if int(info.get("flags", 0)) & FLAG_REPEAT_BY_LENGTH else 1.0)
	var see := Vector3(0, 0, 1)
	if camera != null:  # the camera's place in the rope's (the world's) space
		var parent := node.get_parent() as Node3D
		see = parent.to_local(camera.global_position) if parent != null else camera.global_position
	var mesh: ImmediateMesh = node.mesh
	mesh.clear_surfaces()
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var along := (b - a).normalized() if length > 0.001 else Vector3.RIGHT
	if camera != null and length > 0.001:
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
	for i in KNOTS + 1:
		var k := float(i) / KNOTS
		var p := a.lerp(b, k)
		var side := along.cross(see - p).normalized() if (see - p).length() > 0.001 else Vector3.UP
		var w := width * float(_at(info.get("width_length", []), k, 1.0))
		var c: Color = colour * (_at(info.get("colour_length", []), k, Color.WHITE) as Color)
		c.a = clampf(alpha * float(_at(info.get("alpha_length", []), k, 1.0)), 0.0, 1.0)
		mesh.surface_set_color(c)
		mesh.surface_set_uv(Vector2(0.0, k * repeat))  # the texture's height along the rope
		mesh.surface_add_vertex(p - side * w)
		mesh.surface_set_color(c)
		mesh.surface_set_uv(Vector2(1.0, k * repeat))
		mesh.surface_add_vertex(p + side * w)
	mesh.surface_end()
