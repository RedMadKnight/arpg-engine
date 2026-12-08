class_name ModelLoader
extends RefCounted
## Loads exported meshes and animations (glTF 2.0 binary) at run time, and binds an
## animation file to a mesh's skeleton.
##
## An exported animation file holds the joint nodes of the mesh it was exported against, but
## no mesh and no skin. Its tracks are bound to the loaded mesh's Skeleton3D by joint name, so
## the same animation plays on every mesh whose skeleton has those joint names.


## The scene of a .glb file, or null. Images referenced by URI are resolved from the file's folder.
static func load_glb(path: String) -> Node3D:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(path, state) != OK:
		return null
	return _scene_of(doc, state)


## A glTF binary held in memory (the native reader's output) as a scene; null when it does not load.
static func load_glb_buffer(bytes: PackedByteArray) -> Node3D:
	if bytes.is_empty():
		return null
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_buffer(bytes, "", state) != OK:
		return null
	return _scene_of(doc, state)


static func _scene_of(doc: GLTFDocument, state: GLTFState) -> Node3D:
	var scene := doc.generate_scene(state)
	if scene is Node3D:
		return scene
	if scene != null:
		scene.free()
	return null


## A node that turns the stored coordinates into Godot's (+y up). The export keeps the stored
## system and states it in the manifest ("+z" up, right-handed, actors facing +x).
static func up_axis_root(up: String) -> Node3D:
	var root := Node3D.new()
	root.name = "StoredAxes"
	match up:
		"+z":
			root.basis = Basis(Vector3.RIGHT, -PI / 2.0)  # (x, y, z) -> (x, z, -y)
		"-z":
			root.basis = Basis(Vector3.RIGHT, PI / 2.0)
		_:
			pass
	return root


static func find_first(node: Node, type: String) -> Node:
	if node.is_class(type):
		return node
	for child in node.get_children():
		var found := find_first(child, type)
		if found != null:
			return found
	return null


static func find_all(node: Node, type: String, out: Array = []) -> Array:
	if node.is_class(type):
		out.append(node)
	for child in node.get_children():
		find_all(child, type, out)
	return out


## A joint name in a form both glTF imports agree on (Godot cleans node and bone names
## differently: ".", ":", "/" and "@" are not allowed in node names).
static func joint_key(joint_name: String) -> String:
	var out := ""
	for c in joint_name.to_lower():
		out += c if (c >= "a" and c <= "z") or (c >= "0" and c <= "9") else "_"
	return out


## Every animation of an exported animation file, bound to `skeleton` for an AnimationPlayer
## whose root node is `player_root`. Returns {"animations": {name: Animation}, "bound": n,
## "unbound": [joint names without a bone]}.
static func bind_animations(anim_path: String, player_root: Node, skeleton: Skeleton3D) -> Dictionary:
	return bind_animations_from(load_glb(anim_path), player_root, skeleton)


## As bind_animations, from an animation scene already loaded (freed here).
static func bind_animations_from(source: Node, player_root: Node, skeleton: Skeleton3D) -> Dictionary:
	var result := {"animations": {}, "bound": 0, "unbound": []}
	if source == null:
		return result
	var bones := {}
	for i in skeleton.get_bone_count():
		bones[joint_key(skeleton.get_bone_name(i))] = skeleton.get_bone_name(i)
	var skeleton_path := String(player_root.get_path_to(skeleton))
	var unbound := {}
	for player: AnimationPlayer in find_all(source, "AnimationPlayer"):
		for anim_name in player.get_animation_list():
			var anim := player.get_animation(anim_name)
			var out := Animation.new()
			out.length = anim.length
			out.loop_mode = Animation.LOOP_LINEAR
			for t in anim.get_track_count():
				var kind := anim.track_get_type(t)
				if kind not in [Animation.TYPE_POSITION_3D, Animation.TYPE_ROTATION_3D, Animation.TYPE_SCALE_3D]:
					continue
				var path := anim.track_get_path(t)
				var joint := String(path.get_subname(0)) if path.get_subname_count() > 0 \
						else String(path.get_name(path.get_name_count() - 1))
				var bone: Variant = bones.get(joint_key(joint))
				if bone == null:
					unbound[joint] = true
					continue
				var track := out.add_track(kind)
				out.track_set_path(track, NodePath("%s:%s" % [skeleton_path, bone]))
				out.track_set_interpolation_type(track, anim.track_get_interpolation_type(t))
				for k in anim.track_get_key_count(t):
					out.track_insert_key(track, anim.track_get_key_time(t, k), anim.track_get_key_value(t, k))
				result["bound"] += 1
			result["animations"][String(anim_name)] = out
	result["unbound"] = unbound.keys()
	source.free()
	return result
