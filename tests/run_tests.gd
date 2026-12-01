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
	check(index.path_of("app", 9001).ends_with("meshes/9001.glb"), "a handle with a mesh and a JSON: path_of gives the mesh")
	var app_json: Variant = index.read_json("app", 9001)
	check(app_json is Dictionary and app_json["looks"].size() == 2, "read_json gives the appearance JSON")
	_outfit_checks()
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


## Outfit rules on hand-made nodes (the fixture mesh has one part, so the rules are tested here).
func _outfit_checks() -> void:
	var part := func(slot: int, component: int, hair := -1, material := 1) -> Dictionary:
		var p := {"slot": slot, "component": component, "is_slot": slot > 0, "hair": hair >= 0,
				"hair_style": maxi(hair, 0), "material_hash": material}
		return {"name": "p", "extras": {"d3sno_part": p}}
	var nodes := [part.call(0, 0, -1, 9), part.call(2, 0), part.call(2, 5), part.call(9, 3), part.call(9, 1),
			part.call(0, 0, 0), part.call(0, 0, 1)]
	var looks := {"looks": [{"index": 0, "hash": 97}, {"index": 1, "hash": 98}],
			"materials": [{"hash": 9, "looks": [{"visible": false, "textures": []},
					{"visible": true, "textures": [{"type": 1, "texture": {"group": "tex", "handle": 5}}]}]}]}
	var o := Outfit.new()
	o.setup(nodes, looks)
	check(o.slots == {2: [0, 5], 9: [1, 3]}, "slots and their components (got %s)" % o.slots)
	check(o.hair_styles == [0, 1], "hair styles")
	var drawn := func() -> Array:
		var out: Array = []
		for i in o.parts.size():
			if o.is_drawn(i):
				out.append(i)
		return out
	check(drawn.call() == [1, 4, 5], "default: naked where there is one, else the lowest component; hair 0; look 0 hides part 0 (got %s)" % [drawn.call()])
	o.slot_choice[2] = 5
	o.hair_choice = 1
	o.look_choice = 1
	check(drawn.call() == [0, 2, 4, 6], "chosen components, hair and look (got %s)" % [drawn.call()])
	check(o.diffuse(0) == ["tex", 5], "the look's diffuse texture")
	check(o.look_index(98) == 1 and o.look_index(1) == -1, "look by hash")
	check(Outfit.name_hash("A") == 97 and Outfit.look_name(98) == "B", "look names by hash")
	var old := Outfit.new()
	old.setup([{"name": "x"}], null)
	check(not old.has_choices() and old.is_drawn(0), "an older export: no choices, every part drawn")


func _finish() -> void:
	print("%d checks, %d failed" % [checks, failures])
	quit(1 if failures > 0 else 0)
