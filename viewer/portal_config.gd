## The developer tools' portals (ours): which of a world's portals stand and where they lead, and
## portals added by hand. Kept in user://portals.json (not in viewer.cfg):
##   {"show_left_out": bool,
##    "worlds": {world: {"changed": {key: {"on": bool, "dest": world path}},
##                       "added": [{"actor", "position": [x, y, z], "facing", "dest"}]}}}
## A portal's key is its actor and its place, rounded (several markers at one place, one per quest
## state, share it). main.gd asks `wanted` and `dest_of` while it builds a world and places the added
## ones; the "Portals" tab lists the world's portals with a switch and a destination each, and adds
## one before the hero. Changes show when the world is built again (its button).
extends RefCounted

const FILE := "portals.json"
const ADDED_ACTOR := "Actor\\g_Portal_Circle_Blue.acr"

var main: Node = null
var data := {"show_left_out": false, "worlds": {}}
var loaded := false
var file_override := ""  # another file (the probes' own)
var box: VBoxContainer = null  # the tab's rows
var listed: Array = []  # this world's portals as built: {"key", "actor", "dest", "out" (why left out, or "")}


func _path() -> String:
	if not file_override.is_empty():
		return file_override
	return "user://" + FILE


func load_config() -> void:
	if loaded:
		return
	loaded = true
	var f := FileAccess.open(_path(), FileAccess.READ)
	if f == null:
		return
	var d: Variant = JSON.parse_string(f.get_as_text())
	if d is Dictionary:
		data = d
		if not data.has("worlds"):
			data["worlds"] = {}


func save_config() -> void:
	var f := FileAccess.open(_path(), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(data, "\t"))


static func key_of(actor: String, at: Vector3) -> String:
	return "%s|%d,%d,%d" % [actor, roundi(at.x), roundi(at.y), roundi(at.z)]


func _world(world: String) -> Dictionary:
	load_config()
	var worlds: Dictionary = data["worlds"]
	if not worlds.has(world):
		worlds[world] = {"changed": {}, "added": []}
	return worlds[world]


func _changed(world: String, key: String) -> Dictionary:
	load_config()
	var w: Dictionary = (data["worlds"] as Dictionary).get(world, {})
	return (w.get("changed", {}) as Dictionary).get(key, {})


## Whether a portal stands: switched on or off in the tools, else as the rules have it (`out` why the
## rules leave it out, "" when they do not), or every one when the tools show the left-out ones.
func wanted(world: String, key: String, out: String) -> bool:
	var c := _changed(world, key)
	if c.has("on"):
		return bool(c["on"])
	return out.is_empty() or bool(data.get("show_left_out", false))


## Where a portal leads: the tools' destination, else its own ("" none).
func dest_of(world: String, key: String, own: String) -> String:
	var d := String(_changed(world, key).get("dest", ""))
	return d if not d.is_empty() else own


func added(world: String) -> Array:
	load_config()
	return ((data["worlds"] as Dictionary).get(world, {}) as Dictionary).get("added", [])


func set_on(world: String, key: String, on: bool) -> void:
	var w := _world(world)
	var c: Dictionary = (w["changed"] as Dictionary).get(key, {})
	c["on"] = on
	w["changed"][key] = c
	save_config()


func set_dest(world: String, key: String, dest: String) -> void:
	var w := _world(world)
	var c: Dictionary = (w["changed"] as Dictionary).get(key, {})
	if dest.is_empty():
		c.erase("dest")
	else:
		c["dest"] = dest
	w["changed"][key] = c
	save_config()


func add(world: String, actor: String, at: Vector3, facing: float, dest: String) -> Dictionary:
	var rec := {"actor": actor, "position": [at.x, at.y, at.z], "facing": facing, "dest": dest}
	(_world(world)["added"] as Array).append(rec)
	save_config()
	return rec


func remove_added(world: String, i: int) -> void:
	var a: Array = _world(world)["added"]
	if i >= 0 and i < a.size():
		a.remove_at(i)
		save_config()


# --- the "Portals" tab ---

func build_tab(tab: VBoxContainer) -> void:
	load_config()
	var all := CheckBox.new()
	all.text = "Show the portals the game leaves out (adventure mode, rifts, Uber, events, test worlds)"
	all.button_pressed = bool(data.get("show_left_out", false))
	all.toggled.connect(func(on: bool) -> void:
		data["show_left_out"] = on
		save_config())
	tab.add_child(all)
	var rebuild := Button.new()
	rebuild.text = "Build the world again (the changes show)"
	rebuild.pressed.connect(func() -> void: main.call("rebuild_world"))
	tab.add_child(rebuild)
	var add_row := HBoxContainer.new()
	var actor_edit := LineEdit.new()
	actor_edit.text = ADDED_ACTOR
	actor_edit.custom_minimum_size.x = 300
	actor_edit.tooltip_text = "The portal's actor"
	add_row.add_child(actor_edit)
	var dest_edit := LineEdit.new()
	dest_edit.placeholder_text = "Worlds\\trOUT_Town.wrl"
	dest_edit.custom_minimum_size.x = 260
	dest_edit.tooltip_text = "Where it leads (a world)"
	add_row.add_child(dest_edit)
	var add_button := Button.new()
	add_button.text = "Add a portal before the hero"
	add_button.pressed.connect(func() -> void:
		main.call("add_dev_portal", actor_edit.text.strip_edges(), dest_edit.text.strip_edges())
		fill())
	add_row.add_child(add_button)
	tab.add_child(add_row)
	box = VBoxContainer.new()
	tab.add_child(box)


## The tab's rows for the world shown: its portals (on/off, destination) and the added ones (removed).
func fill() -> void:
	if box == null or main == null:
		return
	for c in box.get_children():
		c.queue_free()
	var world := String(main.call("shown_world_path"))
	var g: Object = main.call("_native_game")
	var title := Label.new()
	title.text = "Portals of %s: %d" % [world.get_file().get_basename(), listed.size()]
	box.add_child(title)
	var seen := {}
	for p: Dictionary in listed:
		var key := String(p["key"])
		if seen.has(key):
			continue
		seen[key] = true
		var row := HBoxContainer.new()
		var on := CheckBox.new()
		on.text = "%s%s" % [String(p["actor"]).get_file().get_basename(), "" if String(p["out"]).is_empty() else " (left out: %s)" % p["out"]]
		on.button_pressed = wanted(world, key, String(p["out"]))
		on.custom_minimum_size.x = 380
		on.toggled.connect(func(v: bool) -> void: set_on(world, key, v))
		row.add_child(on)
		var dest := LineEdit.new()
		dest.placeholder_text = String(p["dest"]) if not String(p["dest"]).is_empty() else "(leads nowhere)"
		dest.text = String(_changed(world, key).get("dest", ""))
		dest.custom_minimum_size.x = 300
		dest.text_submitted.connect(func(t: String) -> void:
			_check_dest(g, dest, t)
			set_dest(world, key, t.strip_edges()))
		dest.focus_exited.connect(func() -> void:
			_check_dest(g, dest, dest.text)
			set_dest(world, key, dest.text.strip_edges()))
		row.add_child(dest)
		box.add_child(row)
	var extra := added(world)
	for i in extra.size():
		var rec: Dictionary = extra[i]
		var row := HBoxContainer.new()
		var l := Label.new()
		l.text = "added: %s -> %s" % [String(rec["actor"]).get_file().get_basename(), String(rec["dest"])]
		l.custom_minimum_size.x = 680
		row.add_child(l)
		var rm := Button.new()
		rm.text = "Remove"
		rm.pressed.connect(func() -> void:
			remove_added(world, i)
			fill())
		row.add_child(rm)
		box.add_child(row)


func _check_dest(g: Object, edit: LineEdit, t: String) -> void:
	var ok := t.strip_edges().is_empty() or (g != null and bool(g.call("has", t.strip_edges())))
	edit.add_theme_color_override("font_color", Color.WHITE if ok else Color(1.0, 0.4, 0.35))
