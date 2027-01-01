extends Node
## The two pictures the game draws each frame from straight above the hero, 154 units wide (our clean-room descriptions
## _opis_water_programs 7 and _opis_shader_passes 1, 4): the rings on the water (fountains, steps, rain), read by the
## water's and the puddles' shaders, and the trail that parts the mist, read by the sheets of mist and the scum. The
## particles that make them are never on the screen: particle_system.gd marks their systems (`into`), a copy of each
## one's cards is drawn here in a world of its own. The water map's still background is worked out in the water's shader.

const WIDTH := 154.0
const SIZE := 768
enum {SCREEN, WATER, MIST}
const GROUPS := {WATER: &"into_water", MIST: &"into_mist"}
const SHADER := preload("res://viewer/ripple.gdshader")
const RAIN := "Particle\\g_rainRipple.prt"   # (which system the globals name is not found: by its name, ours)
const RAIN_RINGS := 150.0                    # alive at full rain, by the square of its strength
const RAIN_EVERY := 0.1
const RAIN_POINTS := 150
const AWAY := 100000.0
const LOOK_EVERY := 0.5

static var one: Node = null

var main: Node = null
var views := {}      # kind -> SubViewport
var copies := {}     # kind -> {a system's id: [the system, its copy]}
var readers := {WATER: [], MIST: []}  # weak references to the materials that read a map
var wanted := {WATER: false, MIST: false}
var look_left := 0.0
var rain: Node3D = null
var rain_at := 0.0
var clock := 0.0


func _init() -> void:
	one = self
	process_priority = 100  # after the systems have run


## The map a material reads (its shader's `ring_map`), told to the material; drawn only while such a one is about.
static func read_by(m: ShaderMaterial, kind: int) -> void:
	if one == null or not is_instance_valid(one):
		return
	m.set_shader_parameter("ring_map", one._view(kind).get_texture())
	one.readers[kind].append(weakref(m))
	one.look_left = 0.0


func _view(kind: int) -> SubViewport:
	if views.has(kind):
		return views[kind]
	var view := SubViewport.new()
	view.size = Vector2i(SIZE, SIZE)
	view.own_world_3d = true
	view.use_hdr_2d = true  # the values as they are, not as colours
	view.positional_shadow_atlas_size = 0
	view.gui_disable_input = true
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	var eye := Camera3D.new()
	eye.projection = Camera3D.PROJECTION_ORTHOGONAL
	eye.size = WIDTH
	eye.near = 1.0
	eye.far = 4000.0
	eye.rotation = Vector3(-PI / 2.0, 0.0, 0.0)  # its top toward -z (the game's +y)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.BLACK
	env.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	eye.environment = env
	view.add_child(eye)
	add_child(view)
	eye.make_current()
	views[kind] = view
	copies[kind] = {}
	return view


func _process(delta: float) -> void:
	clock += delta
	look_left -= delta
	if look_left <= 0.0:
		look_left = LOOK_EVERY
		for kind: int in readers:
			readers[kind] = readers[kind].filter(func(w: WeakRef) -> bool: return w.get_ref() != null)
			wanted[kind] = not readers[kind].is_empty()
	var at := ParticleSystemLib.centre
	var step := WIDTH / SIZE
	at = Vector3(snappedf(at.x, step), at.y, snappedf(at.z, step))  # (by whole dots: no shimmer. Ours)
	_keep_rain()
	var told := Vector4(at.x, at.z, 0.0, 0.0)
	for kind: int in views:
		if _draw(kind, at):
			told[2 if kind == WATER else 3] = 1.0
	RenderingServer.global_shader_parameter_set(&"rings_at", told)


const ParticleSystemLib := preload("res://viewer/particle_system.gd")


## One map's frame: whether anything is drawn into it.
func _draw(kind: int, at: Vector3) -> bool:
	var view: SubViewport = views[kind]
	var mine: Dictionary = copies[kind]
	var any := false
	var now := {}
	if wanted[kind]:
		for system: Node in get_tree().get_nodes_in_group(GROUPS[kind]):
			var sheet: MultiMesh = system.get("multimesh")
			if sheet == null or sheet.visible_instance_count == 0 or not (system as Node3D).is_visible_in_tree() \
					or (system as Node3D).global_position.distance_to(at) > WIDTH:
				continue
			var id := system.get_instance_id()
			now[id] = true
			if not mine.has(id):
				var copy := MultiMeshInstance3D.new()
				copy.multimesh = sheet
				copy.material_override = system.get("map_material")
				copy.custom_aabb = AABB(Vector3.ONE * -WIDTH, Vector3.ONE * 2.0 * WIDTH)
				copy.ignore_occlusion_culling = true
				view.add_child(copy)
				mine[id] = copy
			(mine[id] as Node3D).global_transform = (system.get_child(0) as Node3D).global_transform
			any = true
	for id: int in mine.keys():
		if not now.has(id):
			(mine[id] as Node).queue_free()
			mine.erase(id)
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS if any else SubViewport.UPDATE_DISABLED
	if any:
		(view.get_camera_3d() as Camera3D).position = at + Vector3(0.0, 2000.0, 0.0)
	return any


func _build(file: String, change := Callable()) -> Node3D:
	var g: Object = main.call("_native_game")
	if g == null or not bool(g.call("has", file)):
		return null
	var data: Dictionary = (g.call("particle_info", file) as Dictionary).duplicate(true)
	if change.is_valid():
		change.call(data)
	return ParticleSystemLib.build(g, file, func(tex: String) -> Array: return main.call("_particle_texture", g, tex), data)


func _hero() -> Node3D:
	var hero: Variant = main.get("walker") if main != null else null
	return hero if is_instance_valid(hero) and (hero as Node3D).is_inside_tree() else null


## The rain's rings: as many as its strength squared asks for, round the hero as far as the file's box reaches.
func _keep_rain() -> void:
	var hero := _hero()
	var weather: Node = main.get("weather") if main != null else null
	var strength := float(weather.call("ripples")) if weather != null else 0.0
	var on: bool = hero != null and wanted[WATER] and strength > 0.01
	if rain != null and (not is_instance_valid(rain) or not on or rain.get_parent() != hero.get_parent()):
		if is_instance_valid(rain):
			rain.queue_free()
		rain = null
	if not on:
		return
	if rain == null:
		rain = _build(RAIN, func(data: Dictionary) -> void:
			data["emitter_type"] = 6  # born on points given
			data["curves"]["system_count"]["nodes"] = [[0.0, RAIN_RINGS, RAIN_RINGS]])
		if rain == null:
			return
		hero.get_parent().add_child(rain)
		rain_at = 0.0
		_rain_points(hero, strength)
		rain.call("start")
	elif clock >= rain_at:
		_rain_points(hero, strength)


func _rain_points(hero: Node3D, strength: float) -> void:
	rain_at = clock + RAIN_EVERY
	rain.position = hero.position
	var box: Variant = ((rain.info["curves"] as Dictionary).get("emitter_box_extents", {}) as Dictionary).get("nodes", [])
	var far: Vector3 = box[0][2] if not (box as Array).is_empty() else Vector3(40, 40, 0)
	var points := PackedVector3Array()
	for i in RAIN_POINTS:
		var p := Vector3(randf_range(-far.x, far.x), randf_range(-far.y, far.y), 0.0)
		if (i + 0.5) / RAIN_POINTS >= strength * strength:
			p.x += AWAY  # (not falling)
		points.append_array([p, p + Vector3(0.02, 0, 0), p + Vector3(0, 0.02, 0)])
	rain.sim.call("set_emitter_triangles", points)
