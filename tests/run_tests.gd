extends SceneTree
## Headless tests on the synthetic export in tests/fixture/export.
##
##   godot --headless --path . --script res://tests/run_tests.gd
##
## Exit code 0 when every check passes.

var failures := 0
var checks := 0


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL: ", what)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var dir := ProjectSettings.globalize_path("res://tests/fixture/export")
	var index := ExportIndex.new()
	check(index.open(dir), "the fixture manifest opens")
	check(index.up_axis() == "+z", "the stored up axis is +z")
	check(index.entries("acr").size() == 1, "one actor")
	check(index.name_of("app", 9001) == "TA_Box", "names come from the manifest")
	check(not ExportIndex.new().open(dir + "/missing"), "a folder without a manifest is refused")
	check(ExportIndex.link({"group": "ani", "handle": 7}) == ["ani", 7], "a link reads as [group, handle]")
	check(ExportIndex.link(null).is_empty(), "a null link is empty")

	var glb := ExportIndex.read_glb_json(index.path_of("ani", 9003))
	check(int(glb.get("extras", {}).get("d3sno_export", {}).get("appearance", -1)) == 9001,
			"the JSON chunk of an animation file names its appearance")

	# the anim set of the actor, with tag names and the animation that is not exported
	var catalog := AnimCatalog.new(index)
	check(catalog.has_anim_sets(), "the fixture has anim sets")
	var actor: Dictionary = index.read_json("acr", 9101)
	var items := catalog.for_actor(actor)
	check(items.size() == 3, "three animation records with a link (got %d)" % items.size())
	if items.size() == 3:
		check(items[0]["tag"] == "Idle" and items[0]["exported"], "the first record is Idle and exported")
		check(items[1]["tag"] == "tag 2" and not items[1]["exported"], "an unnamed tag and a missing file")
		check(items[2]["map"] == "weapon 1", "a weapon map record keeps its index")
	var by_skeleton := catalog.for_appearance(9001)
	check(by_skeleton.size() == 1 and by_skeleton[0]["handle"] == 9003, "animations by skeleton")

	# the mesh, its skeleton and its texture
	var root := Node3D.new()
	get_root().add_child(root)
	var axes := ModelLoader.up_axis_root("+z")
	root.add_child(axes)
	check((axes.basis * Vector3(0, 0, 1)).is_equal_approx(Vector3(0, 1, 0)), "stored +z becomes +y")
	var model := ModelLoader.load_glb(index.path_of("app", 9001))
	check(model != null, "the mesh loads")
	if model == null:
		_finish()
		return
	axes.add_child(model)
	var skeleton := ModelLoader.find_first(model, "Skeleton3D") as Skeleton3D
	check(skeleton != null and skeleton.get_bone_count() == 2, "a skeleton of two bones")
	var mesh_instance := ModelLoader.find_first(model, "MeshInstance3D") as MeshInstance3D
	check(mesh_instance != null, "a mesh instance")
	if mesh_instance != null:
		var material := mesh_instance.mesh.surface_get_material(0) as BaseMaterial3D
		check(material != null and material.albedo_texture != null, "the material has its texture")
		var box := mesh_instance.global_transform * mesh_instance.get_aabb()
		check(is_equal_approx(box.size.y, 2.0), "the box stands 2 units tall on +y (got %s)" % box.size)
	if skeleton == null:
		_finish()
		return

	# the animation bound to the mesh skeleton by joint name
	var bound := ModelLoader.bind_animations(index.path_of("ani", 9003), model, skeleton)
	check(bound["animations"].size() == 1, "one animation")
	check(bound["bound"] == 1, "one track bound (got %d)" % bound["bound"])
	check(bound["unbound"] == ["TA_Extra"], "the extra joint is reported (got %s)" % [bound["unbound"]])
	var anim: Animation = bound["animations"].values()[0] if bound["animations"].size() > 0 else null
	if anim != null:
		check(is_equal_approx(anim.length, 1.0), "the animation lasts one second")
		var library := AnimationLibrary.new()
		library.add_animation("bend", anim)
		var player := AnimationPlayer.new()
		model.add_child(player)
		player.root_node = player.get_path_to(model)
		player.add_animation_library("", library)
		player.play("bend")
		player.seek(0.5, true)  # the end of a looping animation wraps to 0
		var top := skeleton.find_bone("Bip01 Top")
		var q := skeleton.get_bone_pose_rotation(top)
		var want := Quaternion(Vector3.RIGHT, PI / 4.0)
		check(q.is_equal_approx(want) or q.is_equal_approx(-want), "the top bone turns 45 degrees at half time (got %s)" % q)
	_finish()


func _finish() -> void:
	print("%d checks, %d failed" % [checks, failures])
	quit(1 if failures > 0 else 0)
