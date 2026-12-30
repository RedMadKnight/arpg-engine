## Cloth: the parts of models that carry a cloth record (capes, robes' skirts, banners, chains of cloth on a cart)
## moved by it (native D3Cloth) while they are near the hero; farther ones follow their bones as before. A part's
## look names its settings (.clt). Ours: which run (the nearest MOST within REACH), and the wind, since the
## weather's own is not read: a slow breeze along WIND with gusts.
extends Node

const GROUP := &"cloth"
const REACH := 60.0
const KEEP := 10.0       # an active one is let go this much farther
const MOST := 24
const START_MOST := 2    # begun a frame
const LOOK_EVERY := 0.3  # seconds between looks for the near ones
const WIND := Vector3(0.8, 0.0, 0.6)
const BREEZE := 40.0     # units a second squared at a wind factor of 1
const GUST := 0.6        # how far it swells and falls, and how often
const GUST_RATE := 0.23

var main: Node = null
var running := {}        # mesh instance -> {"sim", "skeleton", "skin", "rid", and what it was before}
var settings := {}       # .clt -> cloth_info
var next_look := 0.0
var clock := 0.0


func _ready() -> void:
	process_priority = 100  # after the animations


## Marks a part's mesh as cloth (its template's: copies keep the group and the data).
static func mark(mi: MeshInstance3D, part: Dictionary, look: int) -> void:
	var files: PackedStringArray = part.get("cloths", PackedStringArray())
	var file := files[look] if look < files.size() else ""
	if part.has("cloth") and not file.is_empty():
		mi.set_meta("cloth", part["cloth"])
		mi.set_meta("cloth_file", file)
		mi.add_to_group(GROUP, true)


func _process(delta: float) -> void:
	clock += delta
	if clock >= next_look:
		next_look = clock + LOOK_EVERY
		_choose()
	if running.is_empty():
		return
	var wind := WIND * BREEZE * (1.0 + GUST * sin(TAU * GUST_RATE * clock) * sin(TAU * GUST_RATE * 0.37 * clock))
	for mi: Variant in running.keys():
		if not is_instance_valid(mi) or not (mi as Node).is_inside_tree():
			_stop(mi)
			continue
		var one: Dictionary = running[mi]
		var skeleton: Skeleton3D = one["skeleton"] if is_instance_valid(one["skeleton"]) else null
		if (mi as MeshInstance3D).is_visible_in_tree():
			one["sim"].call("step", delta, skeleton, one["skin"], (mi as MeshInstance3D).global_transform, wind, one["rid"])


func _choose() -> void:
	var hero: Variant = main.get("walker") if main != null else null
	var near: Array = []
	if hero is Node3D and is_instance_valid(hero) and (hero as Node3D).is_inside_tree():
		var at := (hero as Node3D).global_position
		for mi: Node in get_tree().get_nodes_in_group(GROUP):
			if not mi is MeshInstance3D or not (mi as MeshInstance3D).is_visible_in_tree() or mi.has_meta("cloth_still"):
				continue
			var far := _place(mi).distance_to(at)
			if far < (REACH + KEEP if running.has(mi) else REACH):
				near.append([far, mi])
	near.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var keep := {}
	for e: Array in near.slice(0, MOST):
		keep[e[1]] = true
	for mi: Variant in running.keys():
		if not keep.has(mi):
			_stop(mi)
	var started := 0
	for mi: MeshInstance3D in keep:
		if not running.has(mi):
			if started >= START_MOST:
				next_look = clock  # the others in the next frames
				break
			_start(mi)
			started += 1


## What the moved mesh is made of: the part's own arrays without its skinning.
static func _arrays(of: ArrayMesh) -> Array:
	var arrays := of.surface_get_arrays(0)
	for k in [Mesh.ARRAY_TANGENT, Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS, Mesh.ARRAY_CUSTOM0, Mesh.ARRAY_CUSTOM1,
			Mesh.ARRAY_CUSTOM2, Mesh.ARRAY_CUSTOM3]:
		arrays[k] = null
	return arrays


static func _place(mi: MeshInstance3D) -> Vector3:
	return mi.global_transform * mi.get_aabb().get_center()


func _start(mi: MeshInstance3D) -> void:
	var file := String(mi.get_meta("cloth_file"))
	if not settings.has(file):
		var g: Object = main.call("_native_game")
		settings[file] = g.call("cloth_info", file) if g != null else {}
	var was := mi.mesh as ArrayMesh
	var data: Dictionary = mi.get_meta("cloth")
	var sim: Object = ClassDB.instantiate("D3Cloth") if ClassDB.class_exists(&"D3Cloth") else null
	if sim == null or was == null or was.get_surface_count() != 1 \
			or was.surface_get_array_len(0) != (data["map"] as PackedInt32Array).size() \
			or (settings[file] as Dictionary).is_empty() or not bool(sim.call("setup", data, settings[file])):
		mi.set_meta("cloth_still", true)  # another mesh than its record's: it follows its bones
		return
	var skeleton := mi.get_node_or_null(mi.skeleton) as Skeleton3D if not mi.skeleton.is_empty() else null
	if not was.has_meta("cloth_arrays"):  # (read back from the GPU once a mesh)
		was.set_meta("cloth_arrays", _arrays(was))
	var arrays: Array = was.get_meta("cloth_arrays")
	if arrays[Mesh.ARRAY_NORMAL] == null:
		mi.set_meta("cloth_still", true)
		return
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_FLAG_USE_DYNAMIC_UPDATE)
	mesh.surface_set_material(0, was.surface_get_material(0))
	running[mi] = {"sim": sim, "skeleton": skeleton, "skin": mi.skin, "rid": mesh.get_rid(), "mesh": was,
			"path": mi.skeleton, "box": mi.custom_aabb, "worn": mi.get_surface_override_material(0)}
	var box := was.get_aabb()
	mi.skin = null
	mi.skeleton = NodePath()
	mi.mesh = mesh
	mi.set_surface_override_material(0, running[mi]["worn"])
	mi.custom_aabb = box.grow(box.size.length() * 0.5 + 2.0)


func _stop(mi: Variant) -> void:
	var one: Dictionary = running[mi]
	running.erase(mi)
	if not is_instance_valid(mi):
		return
	var part := mi as MeshInstance3D
	var worn := part.get_surface_override_material(0)
	part.mesh = one["mesh"]
	part.set_surface_override_material(0, worn)
	part.skin = one["skin"]
	part.skeleton = one["path"]
	part.custom_aabb = one["box"]
