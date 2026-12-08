extends SceneTree
## Checks of the native module (D3Game) on the synthetic archive in tests/fixture/cpk/, written by
## tests/make_cpk_fixture.py. Needs the built library (see README, "Reading the game files directly").
##
##   godot --headless --path . --script res://tests/native_tests.gd

const DIR := "res://tests/fixture/cpk"

var failures := 0
var checks := 0


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL: ", what)


## The synthetic appearance (make_cpk_fixture.switch_app) as info and as glTF through Godot's import.
func _check_appearance(game: RefCounted) -> void:
	var info: Dictionary = game.appearance_info("Appearance\\TA_Rig.app")
	check(game.get_error().is_empty(), "appearance_info: " + str(game.get_error()))
	check(info.get("bones", []).size() == 2 and info["bones"][1]["parent"] == 0, "two bones, the second under the first")
	var hps: Array = info.get("hardpoints", [])
	check(hps.size() == 1 and hps[0]["bone"] == 1 and hps[0]["position"].is_equal_approx(Vector3(0.5, 0, 0)),
			"one hardpoint on bone 1")
	var glb: PackedByteArray = game.appearance_glb("Appearance\\TA_Rig.app")
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	check(not glb.is_empty() and doc.append_from_buffer(glb, "", state) == OK, "appearance_glb imports")
	var scene := doc.generate_scene(state)
	if scene == null:
		check(false, "appearance_glb gives a scene")
		return
	var skeleton: Skeleton3D = ModelLoader.find_first(scene, "Skeleton3D")
	check(skeleton != null and skeleton.get_bone_count() == 2 and skeleton.get_bone_name(1) == "bone_1_00001001",
			"skeleton of two bones")
	var meshes := ModelLoader.find_all(scene, "MeshInstance3D")
	check(meshes.size() == 1 and meshes[0].mesh.get_surface_count() == 2, "one mesh, a rigid and a skinned draw")
	if meshes.size() == 1 and meshes[0].mesh.get_surface_count() == 2:
		var rigid: Array = meshes[0].mesh.surface_get_arrays(0)
		var v: PackedVector3Array = rigid[Mesh.ARRAY_VERTEX]
		var found := false
		for p in v:
			found = found or p.is_equal_approx(Vector3(2, 2, 0))  # raw (100, 0, 0) x 0.01 + bias (1, 2, 0)
		check(v.size() == 3 and found, "rigid positions are raw x scale + bias")
		var skinned: Array = meshes[0].mesh.surface_get_arrays(1)
		var w: PackedFloat32Array = skinned[Mesh.ARRAY_WEIGHTS]
		check(skinned[Mesh.ARRAY_BONES] != null and w.size() >= 12, "the skinned draw has bones and weights")
	scene.free()
	game.appearance_glb("Appearance\\Missing.app")
	check(not game.get_error().is_empty(), "appearance_glb of a missing file sets an error")


func _initialize() -> void:
	if not ClassDB.class_exists("D3Game"):
		printerr("FAIL: the native module is not loaded (build it and run --import once)")
		quit(1)
		return
	if not FileAccess.file_exists(DIR + "/TA_Test.cpk"):
		# *.cpk stays out of git (a guard against game archives): write it with the generator
		printerr("FAIL: no test archive; run python -I -B tests/make_cpk_fixture.py first")
		quit(1)
		return
	var expected: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DIR + "/expected.json"))
	var game: RefCounted = ClassDB.instantiate("D3Game")
	check(game.open(ProjectSettings.globalize_path(DIR)), "open: " + str(game.get_error()))
	check(game.get_build() == "switch", "build is switch, got " + str(game.get_build()))
	check(game.archives().size() == 1, "one archive")
	check(game.unread_archives().is_empty(), "no unread archives")
	for name: String in expected:
		var data: PackedByteArray = game.read(name)
		check(game.get_error().is_empty(), "read %s: %s" % [name, game.get_error()])
		var ctx := HashingContext.new()
		ctx.start(HashingContext.HASH_SHA256)
		if data.size() > 0:
			ctx.update(data)
		check(ctx.finish().hex_encode() == expected[name], "bytes of " + name)
		check(game.sha256(name) == expected[name], "sha256() of " + name)
	# names match without regard to case, and without a locale the first copy wins (enUS)
	check(game.has("actor\\ta_box.ACR"), "has() ignores case")
	check(game.read("Strings\\TA_Text.stl") == game.read("Strings\\TA_Text.stl|enUS"), "enUS copy first")
	check(game.list("Actor\\*").size() == 2, "list Actor\\* gives 2, got " + str(game.list("Actor\\*")))
	check(game.list("actor/*.ACR").size() == 2, "list folds case and slashes")
	# the CoreTOC index inside the archive (make_cpk_fixture.TOC)
	check(game.index_size() == 3, "index has 3 names, got " + str(game.index_size()))
	check(game.index_unread().is_empty(), "index read: " + str(game.index_unread()))
	check(game.sno_name(1, 10) == "TA_Box", "sno_name(1, 10)")
	check(game.sno_name(1, -7) == "TA Gate (Prison)", "sno_name of a negative handle")
	check(game.sno_name(3, 5) == "TA_Long", "sno_name(3, 5)")
	check(game.sno_name(2, 10) == "", "sno_name of another group is empty")
	check(game.sno_handle(1, "ta gate (prison)") == -7, "sno_handle folds case")
	check(game.sno_handle(3, "TA_Box") == -1, "sno_handle in the wrong group")
	_check_appearance(game)
	check(not game.has("Actor\\Missing.acr"), "has() of a missing file")
	game.read("Actor\\Missing.acr")
	check(not game.get_error().is_empty(), "reading a missing file sets an error")
	check(not game.open(ProjectSettings.globalize_path("res://tests/fixture/no_such_dir")), "open of a missing folder fails")
	print("%d checks, %d failed" % [checks, failures])
	quit(1 if failures > 0 else 0)
