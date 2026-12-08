extends SceneTree
## Compare an appearance read directly (D3Game.appearance_glb) with the same appearance from a
## d3sno export, after Godot's glTF import: skeleton bone names, rest poses, and per mesh the
## vertex and index counts and the vertex positions; then the outfit data (each part's slot, component
## and hair fields; the looks; per material and look the visible flag and the diffuse texture) against
## the export's extras and data/app JSON. APP_NAME may be a handle. Prints only names and counts.
##
##   godot --headless --path . --script res://tests/native_app_check.gd -- GAME_DIR APP_NAME EXPORTED_GLB


func _scene_of(doc: GLTFDocument, state: GLTFState) -> Node:
	return doc.generate_scene(state)


func _meshes(node: Node, out: Dictionary) -> void:
	if node is MeshInstance3D and node.mesh != null:
		out[String(node.name)] = node.mesh
	for c in node.get_children():
		_meshes(c, out)


## The outfit data against the export: each mesh node's extras.d3sno_part against appearance_info's
## part fields, and the export's data/app/<handle>.json (looks; per material and look the visible
## flag and the diffuse texture) against appearance_info's looks, drawn flags and diffuse names.
func _check_outfit(game: RefCounted, app: String, glb_json: Dictionary, glb_path: String) -> int:
	var failures := 0
	var info: Dictionary = game.appearance_info(app)
	var parts := {}
	for p: Dictionary in info.get("parts", []):
		parts[p["node"]] = p
	var compared := 0
	for node: Dictionary in glb_json.get("nodes", []):
		if not node.has("mesh"):
			continue
		var want: Dictionary = node.get("extras", {}).get("d3sno_part", {})
		var got: Dictionary = parts.get(node.get("name", ""), {}).get("part", {})
		for key in want:
			if not got.has(key) or not _same_value(got[key], want[key]):
				printerr("FAIL part %s %s: %s vs %s" % [node.get("name"), key, got.get(key), want[key]])
				failures += 1
		compared += 1
	var handle := glb_path.get_file().get_basename()
	var app_json: Variant = JSON.parse_string(FileAccess.get_file_as_string(
			glb_path.get_base_dir().path_join("../data/app/%s.json" % handle).simplify_path()))
	if app_json is Dictionary:
		var hashes: Array = info.get("looks", [])
		var want_looks: Array = app_json.get("looks", [])
		if hashes.size() != want_looks.size():
			printerr("FAIL looks: %d vs %d" % [hashes.size(), want_looks.size()])
			failures += 1
		for i in mini(hashes.size(), want_looks.size()):
			if int(hashes[i]) != int(want_looks[i]["hash"]):
				printerr("FAIL look %d" % i)
				failures += 1
		var by_material := {}
		for p: Dictionary in info.get("parts", []):
			by_material[int(p["material"])] = p
		for m: Dictionary in app_json.get("materials", []):
			var p: Dictionary = by_material.get(int(m["hash"]), {})
			if p.is_empty():
				continue  # a material no sub-object uses
			var looks: Array = m.get("looks", [])
			var drawn: PackedInt32Array = p["drawn"]
			var diffuse: PackedStringArray = p["diffuse"]
			if drawn.size() != looks.size():
				printerr("FAIL material %08X: %d vs %d looks" % [int(m["hash"]), drawn.size(), looks.size()])
				failures += 1
				continue
			for k in looks.size():
				var want_tex := ""
				for t: Dictionary in looks[k].get("textures", []):
					if int(t.get("type", -1)) == 1 and want_tex.is_empty():
						var link: Array = ExportIndex.link(t.get("texture"))
						want_tex = "" if link.is_empty() else "Textures" + char(92) + game.sno_name(44, link[1]) + ".tex"
				if bool(drawn[k]) != bool(looks[k].get("visible", false)) or diffuse[k] != want_tex:
					printerr("FAIL material %08X look %d: %s %s vs %s %s" % [int(m["hash"]), k, drawn[k], diffuse[k],
							looks[k].get("visible"), want_tex])
					failures += 1
					break
		print("outfit: %d parts, %d looks, %d materials compared" % [compared, hashes.size(), app_json.get("materials", []).size()])
	else:
		print("outfit: %d parts compared (no data/app JSON)" % compared)
	return failures


func _same_value(a: Variant, b: Variant) -> bool:
	if typeof(b) == TYPE_FLOAT or typeof(a) == TYPE_FLOAT:
		return int(a) == int(b)
	return a == b


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	var game: RefCounted = ClassDB.instantiate("D3Game")
	if not game.open(a[0]):
		printerr("open: ", game.get_error())
		quit(1)
		return
	if a[1].is_valid_int():  # a handle: its name from the index
		a[1] = "Appearance" + char(92) + game.sno_name(9, int(a[1])) + ".app"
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
	failures += _check_outfit(game, a[1], state2.json, a[2])
	native.free()
	exported.free()
	quit(1 if failures else 0)
