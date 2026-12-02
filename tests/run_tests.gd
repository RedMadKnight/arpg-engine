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
	_game_catalog_checks()
	_attachment_checks()
	check(ExportIndex.link(null).is_empty(), "a null link is empty")
	check(ExportIndex.missing_data(index.read_json("acr", 9101), app_json) == "", "the fixture export has every field the viewer uses")
	check(ExportIndex.missing_data({"looks": []}, null).contains("0.29"), "no appearance JSON: older than 0.29")
	check(ExportIndex.missing_data({}, {"looks": [], "hardpoints": []}).contains("0.29"), "an actor without looks: older than 0.29")
	check(ExportIndex.missing_data({"looks": []}, {"looks": []}).contains("0.30"), "no hardpoints: older than 0.30")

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


## The game list and the export command, on made-up d3sno output.
func _game_catalog_checks() -> void:
	var listed := "0002399EE73D2F50        665   1 Actor\\TA_Monster_A.acr\n000CAA09F6BA9445  473   1 Actor\\TA_Hero.acr\nnot a file line\n00AA  12   1 Actor\\TA Gate (Prison).acr\n"
	check(GameCatalog.parse_list(listed) == ["TA_Monster_A", "TA_Hero", "TA Gate (Prison)"], "actor names from d3sno list, spaces kept (got %s)" % [GameCatalog.parse_list(listed)])
	var printed := '{"selected": ["acr:TA_Hero"], "files": [{"group": "app", "handle": 3, "path": "meshes/3.glb", "state": "kept"}, {"group": "acr", "handle": 7, "path": "data/acr/7.json", "state": "written"}], "unresolved": 0, "skipped": 0}'
	var result := GameCatalog.parse_export(printed)
	check(GameCatalog.exported_actor(result) == 7, "the exported actor's handle")
	check(GameCatalog.parse_export("summary line\n" + printed).size() == 4, "the JSON after other lines")
	check(GameCatalog.parse_export("no json here").is_empty(), "no JSON: empty result")
	var g := GameCatalog.new()
	g.d3sno_dir = "D"
	g.game_dir = "G"
	var cmd := g.command(g.export_args("TA_Hero", "OUT"))
	check(cmd[0] == "python" and cmd[1][0] == "-I" and cmd[1][4] == "D", "Python in isolated mode with d3sno's folder")
	check(cmd[1].slice(5) == ["export", "G", "--build", "switch", "--out", "OUT", "--select", "acr:TA_Hero", "--json"], "the export arguments (got %s)" % [cmd[1].slice(5)])
	g.add_names(["b", "A", "c"])
	g.add_names(["b", "d"])
	check(g.actors == ["A", "b", "c", "d"], "names sorted, without repeats (got %s)" % [g.actors])


## Hardpoint placement on a hand-made skeleton.
func _attachment_checks() -> void:
	var skel := Skeleton3D.new()
	skel.add_bone("bone_0_0000AAAA")
	skel.add_bone("bone_1_0000BBBB")
	skel.set_bone_parent(1, 0)
	skel.set_bone_rest(0, Transform3D(Basis(), Vector3(0, 0, 1)))
	skel.set_bone_rest(1, Transform3D(Basis(Vector3.UP, PI / 2), Vector3(0, 0, 4)))
	var a := Attachments.new()
	a.setup({"hardpoints": [
		{"name": "default", "bone": -1, "rotation": [0, 0, 0, 1], "position": [0, 0, 0]},
		{"name": "hp_helm", "bone": 1, "rotation": [0, 0, 0, 1], "position": [1, 0, 5]}]})
	check(a.offered() == [["hp_helm", "Helm"]], "offered slots: only the ones the appearance has")
	check(Attachments.bone_of(skel, 1) == 1 and Attachments.bone_of(skel, 7) == -1, "bones found by their stored index")
	var off := Attachments.offset(skel, a.find("hp_helm"))
	var back := skel.get_bone_global_rest(1) * off
	check(back.is_equal_approx(Attachments.transform_of(a.find("hp_helm"))), "bone rest x offset gives the hardpoint (bind pose)")
	check(Attachments.offset(skel, a.find("default")).is_equal_approx(Transform3D()), "a hardpoint without a bone is used as it is")
	skel.free()


func _finish() -> void:
	print("%d checks, %d failed" % [checks, failures])
	quit(1 if failures > 0 else 0)
