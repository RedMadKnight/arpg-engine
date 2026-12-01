extends Node3D
## Model viewer (milestone M1): pick an actor or a mesh from a d3sno export folder, see it with
## its textures, and play each animation of its animation set.
##
## Command line (after "--"):
##   --export=DIR      the export folder to open (else the last one used)
##   --actor=HANDLE    show this actor          --mesh=HANDLE   show this mesh
##   --anim=N          play the N-th animation of the list (0 = first)
##   --time=SECONDS    stop the animation at this time
##   --parts=0,3,7     show only these parts (mesh nodes, in file order)
##   --screenshot=PNG  save one frame to this file and quit

const SETTINGS := "user://viewer.cfg"

var index: ExportIndex
var catalog: AnimCatalog
var camera: OrbitCamera
var holder: Node3D
var model: Node3D            # the loaded mesh scene
var skeleton: Skeleton3D
var player: AnimationPlayer
var anim_items: Array = []
var shown: Array = []        # the list's [group, handle] rows

var export_label: Label
var mode_button: OptionButton
var filter_edit: LineEdit
var item_list: ItemList
var info_label: Label
var anim_list: ItemList
var parts_tree: Tree
var play_button: Button
var speed_slider: HSlider
var time_label: Label
var status_label: Label
var dir_dialog: FileDialog
var args := {}


func _ready() -> void:
	args = _parse_args(OS.get_cmdline_user_args())
	_build_scene()
	_build_ui()
	var dir: String = args.get("export", _setting("export_dir", ""))
	if not dir.is_empty():
		_open_export(dir)
	if args.has("actor"):
		_show_actor(int(args["actor"]))
	elif args.has("mesh"):
		_show_mesh(int(args["mesh"]))
	if args.has("parts"):
		var wanted := String(args["parts"]).split(",")
		_set_parts(func(i: int) -> bool: return str(i) in wanted)
	if args.has("anim") and anim_list.item_count > int(args["anim"]):
		anim_list.select(int(args["anim"]))
		_play_anim(int(args["anim"]))
		if args.has("time") and player != null:
			player.seek(float(args["time"]), true)
			player.pause()
			play_button.text = "Play"
	if args.has("screenshot"):
		_screenshot.call_deferred(String(args["screenshot"]))


func _process(_delta: float) -> void:
	if player != null and player.current_animation != "":
		time_label.text = "%.2f / %.2f s" % [player.current_animation_position, player.current_animation_length]


# --- opening -------------------------------------------------------------------------------------

func _open_export(dir: String) -> void:
	var opened := ExportIndex.new()
	if not opened.open(dir):
		_status(opened.error)
		return
	index = opened
	catalog = AnimCatalog.new(index)
	_set_setting("export_dir", dir)
	var m := index.manifest
	export_label.text = "%s\n%s, d3sno %s, %d files%s" % [index.root, m.get("build", "?"), m.get("library_version", "?"),
			m.get("entries", []).size(), "" if catalog.has_anim_sets() else "\n(no anim sets: animations by skeleton)"]
	_fill_list()


func _fill_list() -> void:
	item_list.clear()
	shown.clear()
	if index == null:
		return
	var group := "acr" if mode_button.selected == 0 else "app"
	var needle := filter_edit.text.strip_edges().to_lower()
	for entry: Dictionary in index.entries(group):
		var label := "%s  (%d)" % [entry.get("name", ""), int(entry["handle"])]
		if needle.is_empty() or label.to_lower().contains(needle):
			item_list.add_item(label)
			shown.append([group, int(entry["handle"])])
	_status("%d %s" % [shown.size(), "actors" if group == "acr" else "meshes"])


func _on_item_selected(row: int) -> void:
	var pick: Array = shown[row]
	if pick[0] == "acr":
		_show_actor(pick[1])
	else:
		_show_mesh(pick[1])


func _show_actor(handle: int) -> void:
	if index == null:
		return
	var actor: Variant = index.read_json("acr", handle)
	if not (actor is Dictionary):
		_status("actor %d is not in the export" % handle)
		return
	var links: Dictionary = actor.get("links", {})
	var app := ExportIndex.link(links.get("appearance"))
	var anim_set := ExportIndex.link(links.get("anim_set"))
	var lines := ["Actor %s (%d)" % [index.name_of("acr", handle), handle]]
	var kind: Variant = actor.get("actor_type")
	if kind is Dictionary:
		lines.append("Type: %s" % kind.get("name", kind.get("value")))
	lines.append("Appearance: %s" % ("none" if app.is_empty() else "%s (%d)" % [index.name_of("app", app[1]), app[1]]))
	lines.append("Anim set: %s" % ("none" if anim_set.is_empty() else "%s (%d)" % [index.name_of("ans", anim_set[1]), anim_set[1]]))
	if app.is_empty() or not index.has("app", app[1]):
		_clear_model()
		lines.append("The appearance is not in the export.")
		info_label.text = "\n".join(lines)
		return
	_load_model(app[1], lines)
	_fill_anims(catalog.for_actor(actor))


func _show_mesh(handle: int) -> void:
	if index == null or not index.has("app", handle):
		_status("mesh %d is not in the export" % handle)
		return
	_load_model(handle, ["Mesh %s (%d)" % [index.name_of("app", handle), handle]])
	_fill_anims(catalog.for_appearance(handle))


func _clear_model() -> void:
	if model != null:
		model.get_parent().queue_free()
	model = null
	skeleton = null
	player = null
	anim_list.clear()
	anim_items.clear()
	parts_tree.clear()


func _load_model(app_handle: int, lines: Array) -> void:
	_clear_model()
	var scene := ModelLoader.load_glb(index.path_of("app", app_handle))
	if scene == null:
		lines.append("The mesh file could not be read.")
		info_label.text = "\n".join(lines)
		return
	var axes := ModelLoader.up_axis_root(index.up_axis())
	holder.add_child(axes)
	axes.add_child(scene)
	model = scene
	skeleton = ModelLoader.find_first(scene, "Skeleton3D") as Skeleton3D
	var meshes := ModelLoader.find_all(scene, "MeshInstance3D")
	var box := AABB()
	var first := true
	var surfaces := 0
	for mi: MeshInstance3D in meshes:
		if mi.mesh == null:
			continue
		surfaces += mi.mesh.get_surface_count()
		var b := mi.global_transform * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	camera.frame(box if not first else AABB(Vector3(-1, -1, -1), Vector3(2, 2, 2)))
	lines.append("Mesh nodes: %d, surfaces: %d, bones: %d" % [meshes.size(), surfaces,
			0 if skeleton == null else skeleton.get_bone_count()])
	lines.append("Size: %.2f x %.2f x %.2f" % [box.size.x, box.size.y, box.size.z])
	info_label.text = "\n".join(lines)
	_fill_parts(meshes)
	_status("loaded mesh %d" % app_handle)


# --- parts ---------------------------------------------------------------------------------------

## One row per mesh node, with its material. Which parts the game shows by default (for example
## the gear variants of a player model) is not in the export, so every part starts visible and
## can be switched off here.
func _fill_parts(meshes: Array) -> void:
	parts_tree.clear()
	var top := parts_tree.create_item()
	for mi: MeshInstance3D in meshes:
		var row := parts_tree.create_item(top)
		row.set_cell_mode(0, TreeItem.CELL_MODE_CHECK)
		row.set_checked(0, true)
		row.set_editable(0, true)
		var label := String(mi.name)
		if mi.mesh != null and mi.mesh.get_surface_count() > 0 and mi.mesh.surface_get_material(0) != null:
			label += "  " + mi.mesh.surface_get_material(0).resource_name
		row.set_text(0, label)
		row.set_metadata(0, mi)


func _on_part_edited() -> void:
	var row := parts_tree.get_edited()
	if row != null:
		(row.get_metadata(0) as MeshInstance3D).visible = row.is_checked(0)


func _set_parts(wanted: Callable) -> void:
	var top := parts_tree.get_root()
	if top == null:
		return
	var i := 0
	for row in top.get_children():
		var on: bool = wanted.call(i)
		row.set_checked(0, on)
		(row.get_metadata(0) as MeshInstance3D).visible = on
		i += 1


# --- animation -----------------------------------------------------------------------------------

func _fill_anims(items: Array) -> void:
	anim_list.clear()
	anim_items = items
	for item: Dictionary in items:
		var label: String = item["name"]
		if not String(item["tag"]).is_empty():
			label = "%s: %s" % [item["tag"], label]
		if not String(item["map"]).is_empty() and item["map"] != "default":
			label += "  [%s]" % item["map"]
		var row := anim_list.add_item(label)
		if not item["exported"] or skeleton == null:
			anim_list.set_item_disabled(row, true)
	if skeleton == null and not items.is_empty():
		_status("this mesh has no skeleton: animations cannot play")


func _play_anim(row: int) -> void:
	if row < 0 or row >= anim_items.size() or skeleton == null:
		return
	var item: Dictionary = anim_items[row]
	if not item["exported"]:
		return
	if player != null:
		player.queue_free()
		player = null
	skeleton.reset_bone_poses()
	var bound := ModelLoader.bind_animations(index.path_of("ani", item["handle"]), model, skeleton)
	var animations: Dictionary = bound["animations"]
	if animations.is_empty():
		_status("animation %d has no track" % item["handle"])
		return
	var library := AnimationLibrary.new()
	for anim_name: String in animations:
		library.add_animation(StringName(anim_name.validate_node_name().replace(",", "_").replace("[", "_")), animations[anim_name])
	player = AnimationPlayer.new()
	model.add_child(player)
	player.root_node = player.get_path_to(model)
	player.add_animation_library("", library)
	player.speed_scale = speed_slider.value
	player.play(library.get_animation_list()[0])
	play_button.text = "Pause"
	var note := "playing %s: %d tracks bound" % [item["name"], bound["bound"]]
	if not bound["unbound"].is_empty():
		note += ", %d joints without a bone" % bound["unbound"].size()
	_status(note)


func _toggle_play() -> void:
	if player == null:
		return
	if player.is_playing():
		player.pause()
		play_button.text = "Play"
	else:
		player.play()
		play_button.text = "Pause"


# --- scene and UI --------------------------------------------------------------------------------

func _build_scene() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.16, 0.17, 0.19)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(1, 1, 1)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 35, 0)
	sun.light_energy = 1.2
	sun.shadow_enabled = true
	add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-20, -145, 0)
	fill.light_energy = 0.35
	add_child(fill)
	holder = Node3D.new()
	holder.name = "Models"
	add_child(holder)
	camera = OrbitCamera.new()
	add_child(camera)
	camera.current = true


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)

	var left := _panel(root, true)
	var open_button := Button.new()
	open_button.text = "Open export folder…"
	open_button.pressed.connect(func() -> void: dir_dialog.popup_centered_ratio(0.6))
	left.add_child(open_button)
	export_label = Label.new()
	export_label.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	export_label.text = "No export folder open."
	left.add_child(export_label)
	mode_button = OptionButton.new()
	mode_button.add_item("Actors")
	mode_button.add_item("Meshes")
	mode_button.item_selected.connect(func(_i: int) -> void: _fill_list())
	left.add_child(mode_button)
	filter_edit = LineEdit.new()
	filter_edit.placeholder_text = "Filter by name or handle"
	filter_edit.text_changed.connect(func(_t: String) -> void: _fill_list())
	left.add_child(filter_edit)
	item_list = ItemList.new()
	item_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	item_list.item_selected.connect(_on_item_selected)
	left.add_child(item_list)

	var right := _panel(root, false)
	info_label = Label.new()
	info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right.add_child(info_label)
	var parts_row := HBoxContainer.new()
	right.add_child(parts_row)
	var parts_title := Label.new()
	parts_title.text = "Parts"
	parts_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parts_row.add_child(parts_title)
	for pair: Array in [["All", true], ["None", false]]:
		var b := Button.new()
		b.text = pair[0]
		var on: bool = pair[1]
		b.pressed.connect(func() -> void: _set_parts(func(_i: int) -> bool: return on))
		parts_row.add_child(b)
	parts_tree = Tree.new()
	parts_tree.hide_root = true
	parts_tree.custom_minimum_size.y = 160
	parts_tree.item_edited.connect(_on_part_edited)
	right.add_child(parts_tree)
	var anim_title := Label.new()
	anim_title.text = "Animations"
	right.add_child(anim_title)
	anim_list = ItemList.new()
	anim_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	anim_list.item_selected.connect(_play_anim)
	right.add_child(anim_list)
	var row := HBoxContainer.new()
	right.add_child(row)
	play_button = Button.new()
	play_button.text = "Play"
	play_button.pressed.connect(_toggle_play)
	row.add_child(play_button)
	speed_slider = HSlider.new()
	speed_slider.min_value = 0.05
	speed_slider.max_value = 2.0
	speed_slider.step = 0.05
	speed_slider.value = 1.0
	speed_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	speed_slider.value_changed.connect(func(v: float) -> void: if player != null: player.speed_scale = v)
	row.add_child(speed_slider)
	time_label = Label.new()
	right.add_child(time_label)

	status_label = Label.new()
	status_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	status_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	status_label.position.y -= 28
	root.add_child(status_label)

	dir_dialog = FileDialog.new()
	dir_dialog.access = FileDialog.ACCESS_FILESYSTEM
	dir_dialog.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	dir_dialog.title = "Choose a d3sno export folder"
	dir_dialog.dir_selected.connect(_open_export)
	layer.add_child(dir_dialog)


func _panel(root: Control, left: bool) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_LEFT_WIDE if left else Control.PRESET_RIGHT_WIDE)
	panel.custom_minimum_size.x = 360
	if not left:
		panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	root.add_child(panel)
	var box := VBoxContainer.new()
	panel.add_child(box)
	return box


# --- helpers -------------------------------------------------------------------------------------

func _status(text: String) -> void:
	status_label.text = text
	print(text)


func _setting(key: String, default: Variant) -> Variant:
	var cfg := ConfigFile.new()
	return cfg.get_value("viewer", key, default) if cfg.load(SETTINGS) == OK else default


func _set_setting(key: String, value: Variant) -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS)
	cfg.set_value("viewer", key, value)
	cfg.save(SETTINGS)


static func _parse_args(list: PackedStringArray) -> Dictionary:
	var out := {}
	for arg in list:
		if arg.begins_with("--") and arg.contains("="):
			out[arg.substr(2, arg.find("=") - 2)] = arg.substr(arg.find("=") + 1)
	return out


func _screenshot(path: String) -> void:
	for i in 8:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	print("screenshot: ", path)
	get_tree().quit()
