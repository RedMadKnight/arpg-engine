## Ground clutter: the grass, weeds and pebbles strewn round the hero from the scenes' sampling grids (braki 415).
## A scene's appearance holds subgrids of samples 5 units apart, each with a clutter particle, a density (0 to 15),
## a height and a baked colour. A subgrid within REACH of the hero (and its own half size) is filled: 8 tries a
## cell whose four corners all have a density, one plant where a random number is below the corners' interpolated
## density / 16 x DENSITY. It is emptied when it is left. A plant is drawn as the particle file says (its frames,
## size, wind), with the particle systems' own shader, but lit and fogged as the ground under it. Ours: a subgrid's plants are the same each time (its own
## random seed), it stays until KEEP past the reach, the camera's view is left to the renderer's own culling, and
## the colour is the sample's grey, darker where its last three bits (the sun, our reading) are low.
extends Node

const ParticleSystem := preload("res://viewer/particle_system.gd")
const REACH := 85.0
const KEEP := 25.0
const DENSITY := 0.25
const TRIES := 8
const STEP := 5.0
const MOST_KINDS := 8       # particle kinds a subgrid may hold
const NONE := 0xFFFFFF
const SHADE := 0.5          # a plant's brightness where the sun's bits are 0 (ours)
const LOOK_EVERY := 0.1
const CELL := 120.0

var main: Node = null
var on := true
var grids := {}             # appearance -> sample_grids
var spots: Array = []       # {"scene": node, "info": sample_grids, "grid", "seed", "node"}
var made := {}              # index in spots -> its node
var cells := {}             # a CELL square of the ground (global x, z) -> the spots that may reach into it
var sorted_to := 0          # the spots sorted into them so far
var unsorted: Array = []    # those whose scene was not in the tree then
var lit_shaders := {}       # a particle shader -> the same one lit as the ground
var looks := {}             # particle SNO -> {"material", "scale", "alpha", "stretch", "colour", "frames"}; {} when not drawn
var todo: Array = []        # the spots to fill, one a frame
var next_look := 0.0


func clear() -> void:
	spots.clear()
	made.clear()
	cells.clear()
	sorted_to = 0
	unsorted.clear()
	looks.clear()
	grids.clear()
	todo.clear()


## A placed scene's subgrids (`ready`: its sample_grids when a helper read them).
func add(scene: Node3D, app: String, ready: Variant = null) -> void:
	if not grids.has(app):
		var g: Object = main.call("_native_game")
		grids[app] = ready if ready is Dictionary else (g.call("sample_grids", app) if g != null else {})
	var info: Dictionary = grids[app]
	for grid: Dictionary in info.get("grids", []):
		if grid.get("bare", false):
			continue
		if not grid.has("bare"):
			grid["bare"] = _bare(grid["samples"])
			if grid["bare"]:
				continue
		spots.append({"scene": scene, "info": info, "grid": grid, "seed": hash([app, grid["base"], scene.position])})


static func _bare(samples: PackedInt32Array) -> bool:
	for i in range(0, samples.size() - 2, 3):
		if samples[i + 2] & 15 != 0 and (samples[i + 1] >> 8) & NONE != NONE:
			return false
	return true


func _process(_delta: float) -> void:
	if spots.is_empty() or main.get("walker") == null or not is_instance_valid(main.walker) or not main.walker.is_inside_tree():
		return
	for look: Dictionary in looks.values():
		if not look.is_empty():
			(look["material"] as ShaderMaterial).set_shader_parameter("push_from", main.walker.global_position)
	var now := Time.get_ticks_msec() / 1000.0
	while on and not todo.is_empty():
		var i: int = todo.pop_back()
		var home: Variant = spots[i]["scene"]
		if made.has(i) or not is_instance_valid(home) or not (home as Node3D).is_inside_tree():
			continue
		made[i] = _fill(spots[i])
		(home as Node3D).add_child(made[i])
		return
	if now < next_look:
		return
	next_look = now + LOOK_EVERY
	var hero: Vector3 = main.walker.global_position
	todo.clear()
	_sort_spots()
	var near: Array = made.keys()  # those filled (to be emptied when left) and those round the hero
	for i: int in cells.get(Vector2i(floori(hero.x / CELL), floori(hero.z / CELL)), []):
		if not made.has(i):
			near.append(i)
	for i: int in near:
		var spot: Dictionary = spots[i]
		var scene: Node3D = spot["scene"] if is_instance_valid(spot["scene"]) else null
		if scene == null or not scene.is_inside_tree():
			continue
		var box: AABB = spot["grid"]["box"]
		if not spot.has("back"):  # (a scene stays where it is)
			spot["back"] = scene.global_transform.affine_inverse()
		var local: Vector3 = spot["back"] * hero
		var off := (local - box.get_center()).abs() - box.size / 2.0
		var far := maxf(off.x, off.y)
		if made.has(i):
			if far > REACH + KEEP or not on:
				if is_instance_valid(made[i]):
					(made[i] as Node).queue_free()
				made.erase(i)
		elif on and far <= REACH:
			todo.append(i)


## The new spots into the cells their reach touches (a scene stays where it is): a town has thousands, a look
## goes through the few of the hero's cell only.
func _sort_spots() -> void:
	var list := unsorted
	unsorted = []
	while sorted_to < spots.size():
		list.append(sorted_to)
		sorted_to += 1
	for i: int in list:
		var scene: Variant = spots[i]["scene"]
		if not is_instance_valid(scene):
			continue
		if not (scene as Node3D).is_inside_tree():
			unsorted.append(i)
			continue
		var box: AABB = spots[i]["grid"]["box"]
		var on_ground: AABB = (scene as Node3D).global_transform * box.grow(REACH)
		for z in range(floori(on_ground.position.z / CELL), floori(on_ground.end.z / CELL) + 1):
			for x in range(floori(on_ground.position.x / CELL), floori(on_ground.end.x / CELL) + 1):
				var at := Vector2i(x, z)
				if not cells.has(at):
					cells[at] = []
				cells[at].append(i)


func _fill(spot: Dictionary) -> Node3D:
	var out := Node3D.new()
	out.name = "Clutter"
	var random := RandomNumberGenerator.new()
	random.seed = spot["seed"]
	var by := plants(spot["grid"], float(spot["info"]["low"]), float(spot["info"]["high"]), random)
	for sno: int in by:
		var look := _look(sno)
		if look.is_empty():
			continue
		var list: Array = by[sno]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.use_custom_data = true
		mm.mesh = look["mesh"]
		mm.instance_count = list.size()
		var bounds := AABB(list[0][0], Vector3.ZERO)
		var most: float = (look["scale"] as Vector2).y * maxf((look["stretch"] as Vector2).y, 1.0) * float(look["tall"])
		for k in list.size():
			var at: Vector3 = list[k][0]
			var size := random.randf_range(look["scale"].x, look["scale"].y)
			mm.set_instance_transform(k, Transform3D(Basis.from_scale(Vector3.ONE * size), at))
			var c: Color = look["colour"]
			var light: float = list[k][1]
			mm.set_instance_color(k, Color(c.r * light, c.g * light, c.b * light, random.randf_range(look["alpha"].x, look["alpha"].y)))
			mm.set_instance_custom_data(k, Color(0.0, random.randf_range(look["stretch"].x, look["stretch"].y),
					float(int(look["first"]) + random.randi_range(0, int(look["more"]))), 0.0))
			bounds = bounds.expand(at)
		var draw := MultiMeshInstance3D.new()
		draw.layers = main.light_curves.LAYER_SCENE
		draw.multimesh = mm
		draw.material_override = look["material"]
		draw.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		draw.custom_aabb = bounds.grow(most)
		out.add_child(draw)
	return out


## The plants of a subgrid: particle SNO -> [[place in the scene, brightness]].
static func plants(grid: Dictionary, low: float, high: float, random: RandomNumberGenerator) -> Dictionary:
	var nx: int = grid["nx"]
	var ny: int = grid["ny"]
	var samples: PackedInt32Array = grid["samples"]
	var base: Vector2 = grid["base"]
	var out := {}
	for y in ny:
		for x in nx:
			var corners := [y * nx + x, y * nx + mini(x + 1, nx - 1), mini(y + 1, ny - 1) * nx + x,
					mini(y + 1, ny - 1) * nx + mini(x + 1, nx - 1)]
			var sno := (samples[corners[0] * 3 + 1] >> 8) & NONE
			if sno == NONE:
				continue
			var d := PackedFloat32Array()
			for c: int in corners:
				d.append(float(samples[c * 3 + 2] & 15) / 16.0 * DENSITY)
			if d[0] <= 0.0 or d[1] <= 0.0 or d[2] <= 0.0 or d[3] <= 0.0:
				continue
			if not out.has(sno) and out.size() >= MOST_KINDS:
				continue
			for k in TRIES:
				var u := random.randf()
				var v := random.randf()
				if random.randf() >= lerpf(lerpf(d[0], d[1], u), lerpf(d[2], d[3], u), v):
					continue
				var h := PackedFloat32Array()
				var l := PackedFloat32Array()
				for c: int in corners:
					h.append(float(samples[c * 3 + 1] & 255) / 255.0)
					l.append(brightness(samples[c * 3 + 2]))
				var z := lerpf(low, high, lerpf(lerpf(h[0], h[1], u), lerpf(h[2], h[3], u), v))
				if not out.has(sno):
					out[sno] = []
				(out[sno] as Array).append([Vector3(base.x + (x + u) * STEP, base.y + (y + v) * STEP, z),
						lerpf(lerpf(l[0], l[1], u), lerpf(l[2], l[3], u), v)])
	return out


## A sample's brightness: its first 7 bit channel times its last three bits' share between SHADE and 1.
static func brightness(word: int) -> float:
	var colour := (word >> 8) & 0xFFFFFF
	return float(colour & 127) / 127.0 * lerpf(SHADE, 1.0, float((colour >> 21) & 7) / 7.0)


## How a clutter particle is drawn, from its own file: the material and mesh of a system made for it.
func _look(sno: int) -> Dictionary:
	if looks.has(sno):
		return looks[sno]
	looks[sno] = {}
	var g: Object = main.call("_native_game")
	var name := String(g.call("sno_name", 27, sno)) if g != null else ""
	if name.is_empty():
		return {}
	var file := "Particle" + char(92) + name + ".prt"
	var node: Node3D = main.call("_particle_node", g, file, 1.0, false, false)
	if node == null:
		return {}
	var draws := node.find_children("*", "MultiMeshInstance3D", true, false)
	if draws.is_empty():
		node.free()
		return {}
	var info: Dictionary = main.particle_infos[file]
	var curves: Dictionary = info.get("curves", {})
	var draw: MultiMeshInstance3D = draws[0]
	var material := draw.material_override as ShaderMaterial
	if material == null:
		node.free()
		return {}
	material = material.duplicate()
	material.shader = _lit(material.shader)
	var first := 0
	var more := 0
	for t: Dictionary in info.get("textures", []):
		if int(t.get("mode", 0)) == 3:
			first = int(t["start_frame"])
			more = int(t["start_frame_random"])
	var tall: Variant = material.get_shader_parameter("aspect")
	looks[sno] = {"material": material, "mesh": draw.multimesh.mesh, "first": first, "more": more,
			"tall": maxf(float(tall) if tall != null else 1.0, 1.0),
			"scale": _span(curves, "particle_scale", 1.0), "alpha": _span(curves, "particle_alpha", 1.0),
			"stretch": _span(curves, "particle_stretch", 1.0), "colour": _colour(curves)}
	node.free()
	return looks[sno]


## A particle shader made to take the scene's lights and fog, facing up as the ground does.
func _lit(shader: Shader) -> Shader:
	if not lit_shaders.has(shader):
		var own := Shader.new()
		own.code = lit_code(shader.code)
		lit_shaders[shader] = own
	return lit_shaders[shader]


static func lit_code(code: String) -> String:
	return code.replace("render_mode unshaded,", "render_mode specular_disabled, shadows_disabled,").replace(" fog_disabled,", "") \
			.replace("void fragment() {", "void fragment() {\n	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);")


## A curve's least and most at its start.
static func _span(curves: Dictionary, key: String, otherwise: float) -> Vector2:
	var nodes: Array = (curves.get(key, {}) as Dictionary).get("nodes", [])
	if nodes.is_empty():
		return Vector2(otherwise, otherwise)
	return Vector2(float(nodes[0][1]), float(nodes[0][2]))


static func _colour(curves: Dictionary) -> Color:
	var nodes: Array = (curves.get("particle_color", {}) as Dictionary).get("nodes", [])
	if nodes.is_empty():
		return Color.WHITE
	var c: Variant = nodes[0][1]
	return Color(c[0], c[1], c[2]) if c is Vector4 or c is Color or c is Vector3 or c is Array else Color.WHITE
