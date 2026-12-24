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
	return scene_of_parsed(parse_glb_buffer(bytes))


## A glTF binary parsed but not built: [GLTFDocument, GLTFState], [] when it does not parse. Touches no
## server (the native reader's files hold no materials or images), so it may run on another thread;
## scene_of_parsed builds its scene (meshes: on the main thread).
static func parse_glb_buffer(bytes: PackedByteArray) -> Array:
	if bytes.is_empty():
		return []
	if bytes.size() >= 20 and bytes.size() == 20 + bytes.decode_u32(12):
		# no BIN chunk (optional in glTF: nothing to hold, a skeleton with no tracks); Godot's reader
		# looks for one anyway and warns, so an empty one is put on
		bytes = bytes.duplicate()
		bytes.append_array(PackedByteArray([0, 0, 0, 0, 0x42, 0x49, 0x4E, 0x00]))
		bytes.encode_u32(8, bytes.size())
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_buffer(bytes, "", state) != OK:
		return []
	return [doc, state]


## The scene of a parse_glb_buffer result, or null.
static func scene_of_parsed(parsed: Array) -> Node3D:
	return null if parsed.is_empty() else _scene_of(parsed[0], parsed[1])


static func _scene_of(doc: GLTFDocument, state: GLTFState) -> Node3D:
	var scene := doc.generate_scene(state)
	if scene is Node3D:
		_still_skeletons(scene)
		return scene
	if scene != null:
		scene.free()
	return null


## Skeletons that do no work of their own each frame: Godot's Skeleton3D runs its modifiers every frame,
## moved or not, and we use none (a pose set by an animation or a ragdoll is drawn all the same). A town
## holds ~1700 skeletons and animates tens: their empty rounds took 6 ms of every frame. Copies of the
## model keep it. Whoever adds a SkeletonModifier3D sets its skeleton back to idle processing.
static func _still_skeletons(scene: Node) -> void:
	for sk: Skeleton3D in find_all(scene, "Skeleton3D"):
		sk.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL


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
	out.append_array(node.find_children("*", type, true, false))  # the same order, walked natively
	return out


## A joint name in a form both glTF imports agree on (Godot cleans node and bone names
## differently: ".", ":", "/" and "@" are not allowed in node names).
static func joint_key(joint_name: String) -> String:
	var kept := OS.get_thread_caller_id() == OS.get_main_thread_id()  # (a town asks 29 000 times)
	if kept and _joint_keys.has(joint_name):
		return _joint_keys[joint_name]
	var out := ""
	for c in joint_name.to_lower():
		out += c if (c >= "a" and c <= "z") or (c >= "0" and c <= "9") else "_"
	if kept:
		_joint_keys[joint_name] = out
	return out


static var _joint_keys := {}  # the main thread's


## Every animation of an exported animation file, bound to `skeleton` for an AnimationPlayer
## whose root node is `player_root`. Returns {"animations": {name: Animation}, "bound": n,
## "unbound": [joint names without a bone], "reparented": [bone names, see reparent_tracks]}.
static func bind_animations(anim_path: String, player_root: Node, skeleton: Skeleton3D) -> Dictionary:
	return bind_animations_from(load_glb(anim_path), player_root, skeleton)


## As bind_animations, from an animation scene already loaded (freed here).
static func bind_animations_from(source: Node, player_root: Node, skeleton: Skeleton3D) -> Dictionary:
	var result := {"animations": {}, "bound": 0, "unbound": [], "reparented": {}}
	if source == null:
		return result
	var bones := {}
	for i in skeleton.get_bone_count():
		bones[joint_key(skeleton.get_bone_name(i))] = skeleton.get_bone_name(i)
	var skeleton_path := String(player_root.get_path_to(skeleton))
	var unbound := {}
	# read only when a track asks (reparent_tracks): reading the meshes' bone weights is the slow part
	var skinned := func() -> Dictionary: return skinned_bones(player_root, skeleton)
	for player: AnimationPlayer in find_all(source, "AnimationPlayer"):
		for anim_name in player.get_animation_list():
			var out := player.get_animation(anim_name)  # its own, just read: its tracks led to the bones
			out.loop_mode = Animation.LOOP_LINEAR
			var left_out := []
			for t in out.get_track_count():
				if out.track_get_type(t) not in [Animation.TYPE_POSITION_3D, Animation.TYPE_ROTATION_3D, Animation.TYPE_SCALE_3D]:
					left_out.push_front(t)
					continue
				var path := out.track_get_path(t)
				var joint := String(path.get_subname(0)) if path.get_subname_count() > 0 \
						else String(path.get_name(path.get_name_count() - 1))
				var bone: Variant = bones.get(joint_key(joint))
				if bone == null:
					unbound[joint] = true
					left_out.push_front(t)
					continue
				out.track_set_path(t, NodePath("%s:%s" % [skeleton_path, bone]))
				result["bound"] += 1
			for t: int in left_out:  # the last first
				out.remove_track(t)
			for bone_name in reparent_tracks(out, skeleton, skinned):
				result["reparented"][bone_name] = true
			result["animations"][String(anim_name)] = out
	result["unbound"] = unbound.keys()
	result["reparented"] = result["reparented"].keys()
	source.free()
	return result


## A translation track whose mean key is at least REST_FAR from the bone's rest offset
## from its parent, and both within REST_NEAR of and REST_NEARER times nearer its rest
## offset from a farther ancestor, is taken as relative to that ancestor.
const REST_FAR := 0.5
const REST_NEAR := 0.15
const REST_NEARER := 0.25


## The bones of `skeleton` that move at least one vertex of a skinned mesh under `root`
## (bone index -> true), kept on the skeleton once found.
static func skinned_bones(root: Node, skeleton: Skeleton3D) -> Dictionary:
	if skeleton.has_meta("skinned_bones"):
		return skeleton.get_meta("skinned_bones")
	var out := {}
	for mi: MeshInstance3D in find_all(root, "MeshInstance3D"):
		if mi.mesh == null or mi.skin == null:
			continue
		var binds := []
		for i in mi.skin.get_bind_count():
			var bone := mi.skin.get_bind_bone(i)
			binds.append(bone if bone >= 0 else skeleton.find_bone(mi.skin.get_bind_name(i)))
		for s in mi.mesh.get_surface_count():
			var arrays := mi.mesh.surface_get_arrays(s)
			if arrays[Mesh.ARRAY_BONES] == null or arrays[Mesh.ARRAY_WEIGHTS] == null:
				continue
			var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
			for i in bones.size():
				if weights[i] > 0.0 and bones[i] < binds.size():
					out[binds[bones[i]]] = true
	skeleton.set_meta("skinned_bones", out)
	return out


## Some animations were made for a skeleton where a bone hangs under a farther ancestor
## than in the mesh (Barbarian_Female's ponytail root: under the spine, not the head).
## Their translation keys then stay around the bone's rest offset from that ancestor
## (some exactly at it), not from its parent, and played as is they move the bone by the
## offset of the bones between. Such a bone's translation and rotation keys are taken as
## relative to that ancestor and turned into keys relative to its parent, frame by frame,
## through the animated bones between. Only bones in `skinned` (see skinned_bones) are
## changed: helper bones without vertices, such as weapon mounts, carry large
## translations of their own, some by chance near an ancestor's offset (`skinned`: those bones,
## or a Callable that reads them, called only when a bone is far from its rest). Returns the
## names of the bones changed.
static func reparent_tracks(anim: Animation, skeleton: Skeleton3D, skinned: Variant) -> Array:
	var tracks := {}  # bone index -> {track type: track}
	for t in anim.get_track_count():
		var bone := skeleton.find_bone(String(anim.track_get_path(t).get_subname(0)))
		if bone >= 0:
			if not tracks.has(bone):
				tracks[bone] = {}
			tracks[bone][anim.track_get_type(t)] = t
	var changes := []
	for bone: int in tracks:
		var pos_track: int = tracks[bone].get(Animation.TYPE_POSITION_3D, -1)
		var parent := skeleton.get_bone_parent(bone)
		if pos_track < 0 or parent < 0 or anim.track_get_key_count(pos_track) == 0:
			continue
		var mean := Vector3.ZERO
		for k in anim.track_get_key_count(pos_track):
			mean += anim.track_get_key_value(pos_track, k)
		mean /= anim.track_get_key_count(pos_track)
		var from_parent := mean.distance_to(skeleton.get_bone_rest(bone).origin)
		if from_parent < REST_FAR:
			continue
		if skinned is Callable:
			skinned = (skinned as Callable).call()  # (a Callable: read when first needed)
		if not (skinned as Dictionary).has(bone):
			continue
		var chain := [parent]  # the bones between the ancestor and the bone, top first
		var ancestor := skeleton.get_bone_parent(parent)
		var global := skeleton.get_bone_global_rest(bone)
		while ancestor >= 0:
			var offset := (skeleton.get_bone_global_rest(ancestor).affine_inverse() * global).origin
			if mean.distance_to(offset) < minf(REST_NEAR, from_parent * REST_NEARER):
				break
			chain.push_front(ancestor)
			ancestor = skeleton.get_bone_parent(ancestor)
		if ancestor < 0:
			continue
		var rot_track: int = tracks[bone].get(Animation.TYPE_ROTATION_3D, -1)
		var times := {}
		for t in [pos_track, rot_track]:
			if t >= 0:
				for k in anim.track_get_key_count(t):
					times[anim.track_get_key_time(t, k)] = true
		var keys := times.keys()
		keys.sort()
		var positions := []
		var rotations := []
		for time: float in keys:
			var between := Transform3D.IDENTITY
			for c: int in chain:
				between = between * _local_at(anim, tracks.get(c, {}), skeleton.get_bone_rest(c), time)
			var own := Transform3D(Basis(_rotation_at(anim, rot_track, skeleton.get_bone_rest(bone), time)),
					anim.position_track_interpolate(pos_track, time))
			var local := between.affine_inverse() * own
			positions.append(local.origin)
			rotations.append(local.basis.get_rotation_quaternion())
		changes.append([bone, pos_track, rot_track, keys, positions, rotations])
	var names := []
	for change: Array in changes:
		var pos_track: int = change[1]
		var rot_track: int = change[2]
		if rot_track < 0:
			rot_track = anim.add_track(Animation.TYPE_ROTATION_3D)
			anim.track_set_path(rot_track, anim.track_get_path(pos_track))
		for t in [pos_track, rot_track]:
			while anim.track_get_key_count(t) > 0:
				anim.track_remove_key(t, 0)
		for i in change[3].size():
			anim.position_track_insert_key(pos_track, change[3][i], change[4][i])
			anim.rotation_track_insert_key(rot_track, change[3][i], change[5][i])
		names.append(skeleton.get_bone_name(change[0]))
	return names


static func _rotation_at(anim: Animation, track: int, rest: Transform3D, time: float) -> Quaternion:
	return anim.rotation_track_interpolate(track, time) if track >= 0 else rest.basis.get_rotation_quaternion()


## A bone's animated local transform at `time` (its rest where it has no track).
static func _local_at(anim: Animation, tracks: Dictionary, rest: Transform3D, time: float) -> Transform3D:
	var pos: int = tracks.get(Animation.TYPE_POSITION_3D, -1)
	var scl: int = tracks.get(Animation.TYPE_SCALE_3D, -1)
	var rotation := _rotation_at(anim, tracks.get(Animation.TYPE_ROTATION_3D, -1), rest, time)
	var scale := anim.scale_track_interpolate(scl, time) if scl >= 0 else rest.basis.get_scale()
	var origin := anim.position_track_interpolate(pos, time) if pos >= 0 else rest.origin
	return Transform3D(Basis(rotation) * Basis.from_scale(scale), origin)
