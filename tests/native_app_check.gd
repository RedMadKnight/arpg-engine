extends SceneTree
## Compare an appearance read directly (D3Game.appearance_glb) with the same appearance from a
## d3sno export, after Godot's glTF import: skeleton bone names, rest poses, and per mesh the
## vertex and index counts and the vertex positions. Prints only names and counts.
##
##   godot --headless --path . --script res://tests/native_app_check.gd -- GAME_DIR APP_NAME EXPORTED_GLB


func _scene_of(doc: GLTFDocument, state: GLTFState) -> Node:
	return doc.generate_scene(state)


func _meshes(node: Node, out: Dictionary) -> void:
	if node is MeshInstance3D and node.mesh != null:
		out[String(node.name)] = node.mesh
	for c in node.get_children():
		_meshes(c, out)


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	var game: RefCounted = ClassDB.instantiate("D3Game")
	if not game.open(a[0]):
		printerr("open: ", game.get_error())
		quit(1)
		return
	var t0 := Time.get_ticks_msec()
	var glb: PackedByteArray = game.appearance_glb(a[1])
	if glb.is_empty():
		printerr("appearance: ", game.get_error())
		quit(1)
		return
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_buffer(glb, "", state)
	var native := _scene_of(doc, state)
	print("native: %d bytes, import %s, %d ms" % [glb.size(), error_string(err), Time.get_ticks_msec() - t0])
	var doc2 := GLTFDocument.new()
	var state2 := GLTFState.new()
	doc2.append_from_file(a[2], state2)
	var exported := _scene_of(doc2, state2)
	var failures := 0
	var s1: Skeleton3D = ModelLoader.find_first(native, "Skeleton3D")
	var s2: Skeleton3D = ModelLoader.find_first(exported, "Skeleton3D")
	if s1 == null and s2 == null:
		print("skeleton: none on either side")
	elif s1 == null or s2 == null or s1.get_bone_count() != s2.get_bone_count():
		printerr("FAIL skeleton: ", s1, " ", s2)
		failures += 1
	else:
		for i in s1.get_bone_count():
			if s1.get_bone_name(i) != s2.get_bone_name(i) or not s1.get_bone_rest(i).is_equal_approx(s2.get_bone_rest(i)):
				printerr("FAIL bone ", i, " ", s1.get_bone_name(i), " ", s2.get_bone_name(i))
				failures += 1
		print("skeleton: %d bones" % s1.get_bone_count())
	var m1 := {}
	var m2 := {}
	_meshes(native, m1)
	_meshes(exported, m2)
	var k1 := m1.keys()
	var k2 := m2.keys()
	k1.sort()
	k2.sort()
	if k1 != k2:
		printerr("FAIL mesh names: ", m1.keys().size(), " vs ", m2.keys().size())
		failures += 1
	for key in m1:
		if not m2.has(key):
			continue
		var x: Mesh = m1[key]
		var y: Mesh = m2[key]
		if x.get_surface_count() != y.get_surface_count():
			printerr("FAIL surfaces of ", key)
			failures += 1
			continue
		for s in x.get_surface_count():
			var ax := x.surface_get_arrays(s)
			var ay := y.surface_get_arrays(s)
			var pv: PackedVector3Array = ax[Mesh.ARRAY_VERTEX]
			var qv: PackedVector3Array = ay[Mesh.ARRAY_VERTEX]
			var pi: PackedInt32Array = ax[Mesh.ARRAY_INDEX]
			var qi: PackedInt32Array = ay[Mesh.ARRAY_INDEX]
			if pv != qv or pi != qi:
				printerr("FAIL %s surface %d: vertices %d/%d indices %d/%d" % [key, s, pv.size(), qv.size(), pi.size(), qi.size()])
				failures += 1
			var pw = ax[Mesh.ARRAY_WEIGHTS]
			var qw = ay[Mesh.ARRAY_WEIGHTS]
			var pb = ax[Mesh.ARRAY_BONES]
			var qb = ay[Mesh.ARRAY_BONES]
			if pw != qw or pb != qb:
				printerr("FAIL %s surface %d: bones or weights differ" % [key, s])
				failures += 1
	print("meshes: %d native, %d exported; %d failures" % [m1.size(), m2.size(), failures])
	native.free()
	exported.free()
	quit(1 if failures else 0)
