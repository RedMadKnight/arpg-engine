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
var masked := {}  # "texture|mask" -> Texture2D
var ropes := []   # [{"node", "info", "from", "to", "from_h", "to_h", "age", "life", "outro"}]


## A rope from `from` to `to` (each a Node3D or a Vector3 in the game's space) at those heights; its
## node (freed when its time is up, or by the caller), or null.
func play(file: String, from: Variant, from_height: float, to: Variant, to_height: float) -> Node3D:
	var g: Object = main.call("_native_game")
	if g == null or not bool(g.call("has", file)) or main.walker == null or not is_instance_valid(main.walker):
		return null
	if not infos.has(file):
		infos[file] = g.call("rope_info", file)
	var info: Dictionary = infos[file]
	if info.is_empty():
		return null
	var tex := ""
	for slot: int in [main.ParticleSystem.SLOT_DIFFUSE, main.ParticleSystem.SLOT_ALPHA]:
		for t: Dictionary in info.get("textures", []):
			if int(t["slot"]) == slot and tex.is_empty() and not String(t["texture"]).is_empty():
				tex = t["texture"]
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.no_depth_test = false
	var blend := String(main.ParticleSystem.blend_tokens(String(info.get("shader_map", "")))["blend"])
	if blend == "additive" or blend == "unknown":  # a shader map of its own name: as additive (ours; ropes are beams)
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	if not tex.is_empty():
		var mask := ""
		for t: Dictionary in info.get("textures", []):
			if int(t["slot"]) == SLOT_MASK:
				mask = t["texture"]
		var texture := _masked(g, tex, mask)
		if texture != null:
			mat.albedo_texture = texture
			mat.texture_repeat = true
	var node := MeshInstance3D.new()
	node.name = "Rope_" + file.get_file().get_basename().validate_node_name()
	node.mesh = ImmediateMesh.new()
	node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	main.walker.get_parent().add_child(node)
	var life := float(info.get("duration", 0.0)) + randf() * float(info.get("duration_delta", 0.0))
	var outro := float(info.get("outro", 0.0)) + randf() * float(info.get("outro_delta", 0.0))
	ropes.append({"node": node, "info": info, "from": from, "to": to, "from_h": from_height, "to_h": to_height,
			"age": 0.0, "life": life, "outro": outro})
	return node


## The diffuse texture, with a mask texture's brightness as its alpha when the rope has one (slot 16;
## ours: what that slot does is not described), cached.
func _masked(g: Object, tex: String, mask: String) -> Texture2D:
	var key := tex + "|" + mask
	if masked.has(key):
		return masked[key]
	var out: Texture2D = null
	var frames: Array = main.call("_particle_texture", g, tex)
	if not frames.is_empty() and frames[0] != null:
		out = frames[0]
	if out != null and not mask.is_empty() and bool(g.call("has", mask)):
		var base: Image = g.call("texture", tex)
		var cover: Image = g.call("texture", mask)
		if base != null and cover != null:
			base.decompress()
			cover.decompress()
			base.convert(Image.FORMAT_RGBA8)
			cover.convert(Image.FORMAT_RGBA8)
			cover.resize(base.get_width(), base.get_height())
			for y in base.get_height():
				for x in base.get_width():
					var c := base.get_pixel(x, y)
					c.a *= cover.get_pixel(x, y).get_luminance()
					base.set_pixel(x, y, c)
			base.generate_mipmaps()
			out = ImageTexture.create_from_image(base)
	masked[key] = out
	return out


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
	if end is Node3D:
		if not is_instance_valid(end):
			return null
		var piece := end as Node3D
		return piece.position + Vector3(0, 0, height * piece.scale.z)
	return (end as Vector3) + Vector3(0, 0, height) if end is Vector3 else null


func _process(delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	var kept := []
	for r: Dictionary in ropes:
		var node: MeshInstance3D = r["node"]
		if not is_instance_valid(node):
			continue
		r["age"] = float(r["age"]) + delta
		var life := float(r["life"])
		var outro := float(r["outro"])
		var a: Variant = _point(r["from"], float(r["from_h"]))
		var b: Variant = _point(r["to"], float(r["to_h"]))
		if a == null or b == null or (life > 0.0 and float(r["age"]) > life + outro):
			node.queue_free()
			continue
		kept.append(r)
		_draw(r, node, a, b, camera)
	ropes = kept


func _draw(r: Dictionary, node: MeshInstance3D, a: Vector3, b: Vector3, camera: Camera3D) -> void:
	var info: Dictionary = r["info"]
	var life := float(r["life"])
	var age := float(r["age"])
	var t := clampf(age / life, 0.0, 1.0) if life > 0.0 else fmod(age, 1.0)
	var fade := 1.0
	if life > 0.0 and age > life:
		fade = 1.0 - clampf((age - life) / maxf(float(r["outro"]), 0.001), 0.0, 1.0)
	var colour: Color = _at(info.get("colour_time", []), t, Color.WHITE)
	var alpha := float(_at(info.get("alpha", []), t, 1.0)) * fade
	var width := float(_at(info.get("width_time", []), t, 1.0))
	var length := a.distance_to(b)
	var repeat := float(info.get("texture_repeat", 1.0)) * length
	var see := Vector3(0, 0, 1)
	if camera != null:  # the camera's place in the rope's (the world's) space
		var parent := node.get_parent() as Node3D
		see = parent.to_local(camera.global_position) if parent != null else camera.global_position
	var mesh: ImmediateMesh = node.mesh
	mesh.clear_surfaces()
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var along := (b - a).normalized() if length > 0.001 else Vector3.RIGHT
	for i in KNOTS + 1:
		var k := float(i) / KNOTS
		var p := a.lerp(b, k)
		var side := along.cross(see - p).normalized() if (see - p).length() > 0.001 else Vector3.UP
		var w := width * float(_at(info.get("width_length", []), k, 1.0)) * 0.5
		var c: Color = colour * (_at(info.get("colour_length", []), k, Color.WHITE) as Color)
		c.a = clampf(alpha * float(_at(info.get("alpha_length", []), k, 1.0)), 0.0, 1.0)
		mesh.surface_set_color(c)
		mesh.surface_set_uv(Vector2(0.0, k * repeat))  # the texture's height along the rope
		mesh.surface_add_vertex(p - side * w)
		mesh.surface_set_color(c)
		mesh.surface_set_uv(Vector2(1.0, k * repeat))
		mesh.surface_add_vertex(p + side * w)
	mesh.surface_end()
