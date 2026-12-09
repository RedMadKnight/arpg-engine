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
	var as_export: Array = Attachments.native_json(info)["hardpoints"]
	check(as_export.size() == 1 and as_export[0]["index"] == 0 and as_export[0]["hash"] == 0x2000 			and as_export[0]["flag"] == 0 and as_export[0]["name"] == null and as_export[0]["position"] == [0.5, 0.0, 0.0] 			and as_export[0]["rotation"] == [0.0, 0.0, 0.0, 1.0], "the hardpoint in the export's form")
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


## The synthetic actor, anim set and animation (make_cpk_fixture.switch_acr, switch_ans, switch_ani):
## the links, the reverse lookup, the permutation, and the animation through Godot's import and the
## viewer's binding to the appearance's skeleton.
func _check_animation(game: RefCounted) -> void:
	var info: Dictionary = game.actor_info("Actor\\TA_Rig.acr")
	check(game.get_error().is_empty(), "actor_info: " + str(game.get_error()))
	check(info.get("appearance") == "Appearance\\TA_Rig.app" and info.get("anim_set") == "AnimSet\\TA_Rig.ans",
			"actor links: " + str(info))
	var looks: Array = info.get("looks", [])
	check(looks.size() == 1 and looks[0]["hash"] == 0x61 and looks[0]["weight"] == 5, "actor looks: " + str(looks))
	var parts: Array = game.appearance_info("Appearance\\TA_Rig.app").get("parts", [])
	var part: Dictionary = parts[0].get("part", {}) if parts.size() == 1 else {}
	check(part.get("is_slot") == true and part.get("slot") == 2 and part.get("component") == 5
			and part.get("hair") == false and part.get("material_hash") == 0xAAAA, "part name info: " + str(part))
	var anims: Array = info.get("animations", [])
	check(anims.size() == 1 and anims[0]["name"] == "Anim\\TA_Rig_Idle.ani" and anims[0]["tag"] == 0x10000
			and anims[0]["map"] == "default", "one animation in the default map: " + str(anims))
	check(game.appearance_actors("Appearance\\TA_Rig.app") == PackedStringArray(["Actor\\TA_Rig.acr"]),
			"appearance_actors: " + str(game.appearance_actors("Appearance\\TA_Rig.app")))
	var perms: Array = game.animation_info("Anim\\TA_Rig_Idle.ani")
	check(perms.size() == 1 and perms[0]["name"] == "TA_Rig_Idle" and is_equal_approx(perms[0]["fps"], 30.0)
			and perms[0]["keyframes"] == 3 and perms[0]["has_data"], "animation_info: " + str(perms))
	var glb: PackedByteArray = game.animation_glb("Anim\\TA_Rig_Idle.ani", "Appearance\\TA_Rig.app")
	var source := ModelLoader.load_glb_buffer(glb)
	check(source != null, "animation_glb imports: " + str(game.get_error()))
	if source == null:
		return
	var player: AnimationPlayer = ModelLoader.find_first(source, "AnimationPlayer")
	check(player != null and player.has_animation("TA_Rig_Idle"), "the animation is named after its permutation")
	if player != null and player.has_animation("TA_Rig_Idle"):
		var anim := player.get_animation("TA_Rig_Idle")
		check(is_equal_approx(anim.length, 2.0 / 30.0), "length is 2 frames at 30 fps, got %f" % anim.length)
		var turned := false
		for t in anim.get_track_count():
			if anim.track_get_type(t) == Animation.TYPE_ROTATION_3D and anim.track_get_key_count(t) == 3:
				var q: Quaternion = anim.track_get_key_value(t, 1)
				turned = q.is_equal_approx(Quaternion(Vector3(0, 0, 1), PI / 2))
		check(turned, "bone 1 turns 90 degrees about +z at frame 1")
	source.free()
	var mesh := ModelLoader.load_glb_buffer(game.appearance_glb("Appearance\\TA_Rig.app"))
	var skeleton: Skeleton3D = ModelLoader.find_first(mesh, "Skeleton3D") if mesh != null else null
	if skeleton != null:
		var bound := ModelLoader.bind_animations_from(ModelLoader.load_glb_buffer(glb), mesh, skeleton)
		# Godot's import keeps the tracks that move (bone 0 translation, bone 1 translation and
		# rotation) and drops the constant ones the file fills in (identity rotation, unit scale)
		var moving := 0
		for anim: Animation in bound["animations"].values():
			for t in anim.get_track_count():
				moving += 1 if String(anim.track_get_path(t)).ends_with(":bone_1_00001001") \
						and anim.track_get_type(t) == Animation.TYPE_ROTATION_3D else 0
		check(bound["animations"].size() == 1 and bound["unbound"].is_empty() and bound["bound"] >= 3 and moving == 1,
				"bound to the mesh skeleton (bone 1 rotation among them), got %d tracks" % bound["bound"])
	else:
		check(false, "appearance_glb gives a skeleton")
	if mesh != null:
		mesh.free()
	game.animation_glb("Anim\\Missing.ani", "Appearance\\TA_Rig.app")
	check(not game.get_error().is_empty(), "animation_glb of a missing file sets an error")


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
	check(game.list("Actor\\*").size() == 3, "list Actor\\* gives 3, got " + str(game.list("Actor\\*")))
	check(game.list("actor/*.ACR").size() == 3, "list folds case and slashes")
	# the CoreTOC index inside the archive (make_cpk_fixture.TOC)
	check(game.index_size() == 6, "index has 6 names, got " + str(game.index_size()))
	check(game.index_unread().is_empty(), "index read: " + str(game.index_unread()))
	check(game.sno_name(1, 10) == "TA_Box", "sno_name(1, 10)")
	check(game.sno_name(1, -7) == "TA Gate (Prison)", "sno_name of a negative handle")
	check(game.sno_name(3, 5) == "TA_Long", "sno_name(3, 5)")
	check(game.sno_name(2, 10) == "", "sno_name of another group is empty")
	check(game.sno_handle(1, "ta gate (prison)") == -7, "sno_handle folds case")
	check(game.sno_handle(3, "TA_Box") == -1, "sno_handle in the wrong group")
	_check_appearance(game)
	_check_animation(game)
	check(not game.has("Actor\\Missing.acr"), "has() of a missing file")
	game.read("Actor\\Missing.acr")
	check(not game.get_error().is_empty(), "reading a missing file sets an error")
	check(not game.open(ProjectSettings.globalize_path("res://tests/fixture/no_such_dir")), "open of a missing folder fails")
	print("%d checks, %d failed" % [checks, failures])
	quit(1 if failures > 0 else 0)
