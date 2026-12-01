class_name AnimCatalog
extends RefCounted
## Which animations belong to an actor or a mesh.
##
## With animation sets in the export (`data/ans/<handle>.json`, d3sno 0.26 and later) an actor's
## animations come from its set and the set's parents, with their tag names. Without them, the
## catalog falls back to the skeleton each animation was exported against
## (`extras.d3sno_export.appearance` of every `anims/<handle>.glb`), with no tag names.

var index: ExportIndex
var _by_appearance: Dictionary = {}  # appearance handle -> Array[int] of animation handles
var _built := false


func _init(export_index: ExportIndex) -> void:
	index = export_index


func has_anim_sets() -> bool:
	return not index.entries("ans").is_empty()


## Animations of an actor JSON (`data/acr/<handle>.json`):
## Array of {"handle", "name", "tag", "map", "exported"}.
func for_actor(actor: Dictionary) -> Array:
	var links: Dictionary = actor.get("links", {})
	var anim_set := ExportIndex.link(links.get("anim_set"))
	if not anim_set.is_empty() and index.has("ans", anim_set[1]):
		return for_anim_set(anim_set[1])
	var app := ExportIndex.link(links.get("appearance"))
	return [] if app.is_empty() else for_appearance(app[1])


## Every animation record of an anim set and its parents, child first, in stored order.
func for_anim_set(handle: int) -> Array:
	var out := []
	var seen := {}
	var listed := {}
	var current := handle
	while current >= 0 and not seen.has(current) and index.has("ans", current):
		seen[current] = true
		var doc: Variant = index.read_json("ans", current)
		if not (doc is Dictionary):
			break
		var maps := [["default", doc.get("default", {})]]
		for weapon: Dictionary in doc.get("weapons", []):
			maps.append(["weapon %d" % int(weapon.get("index", -1)), weapon])
		for pair: Array in maps:
			for record: Dictionary in pair[1].get("records", []):
				var target := ExportIndex.link(record.get("animation"))
				if target.is_empty():
					continue
				var tag: String = record["name"] if record.get("name") is String else "tag %d" % int(record.get("tag", 0))
				var key := "%d|%s|%s" % [target[1], pair[0], tag]
				if listed.has(key):
					continue
				listed[key] = true
				out.append(_item(target[1], tag, pair[0]))
		var parent := ExportIndex.link(doc.get("parent"))
		current = -1 if parent.is_empty() else int(parent[1])
	return out


## Animations exported against this appearance's skeleton (no tag names).
func for_appearance(handle: int) -> Array:
	_build()
	var out := []
	for ani: int in _by_appearance.get(handle, []):
		out.append(_item(ani, "", ""))
	return out


func _item(handle: int, tag: String, map: String) -> Dictionary:
	return {"handle": handle, "name": index.name_of("ani", handle), "tag": tag, "map": map,
			"exported": index.has("ani", handle)}


func _build() -> void:
	if _built:
		return
	_built = true
	var cache_path := "user://anim_catalog_%d.json" % hash([index.root, index.manifest.get("created", "")])
	var cached: Variant = JSON.parse_string(FileAccess.get_file_as_string(cache_path)) \
			if FileAccess.file_exists(cache_path) else null
	if cached is Dictionary:
		for key: String in cached:
			var handles: Array[int] = []
			for h: Variant in cached[key]:
				handles.append(int(h))
			_by_appearance[int(key)] = handles
		return
	for entry: Dictionary in index.entries("ani"):
		var doc := ExportIndex.read_glb_json(index.root + "/" + String(entry["path"]))
		var info: Variant = doc.get("extras", {}).get("d3sno_export", {})
		if info is Dictionary and info.get("appearance") != null:
			var app := int(info["appearance"])
			if not _by_appearance.has(app):
				_by_appearance[app] = []
			_by_appearance[app].append(int(entry["handle"]))
	var out := {}
	for app: int in _by_appearance:
		out[str(app)] = _by_appearance[app]
	var f := FileAccess.open(cache_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(out))
