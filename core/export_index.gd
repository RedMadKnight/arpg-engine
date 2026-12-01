class_name ExportIndex
extends RefCounted
## The manifest of a d3sno export folder: every file by (group, handle).
##
## The engine never reads console formats. It reads only an export folder, written by
## `d3sno export` on the user's own computer. The folder is game content and is never
## put into this repository.

const FORMAT := "d3sno-export"

var root := ""
var manifest: Dictionary = {}
var error := ""
var _by_key: Dictionary = {}    # "group:handle" -> entry (the first one; text has one per locale)
var _by_group: Dictionary = {}  # group -> Array[Dictionary], in manifest order


func open(dir: String) -> bool:
	root = dir.replace("\\", "/").trim_suffix("/")
	var text := FileAccess.get_file_as_string(root + "/manifest.json")
	if text.is_empty():
		error = "no manifest.json in %s" % root
		return false
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary) or parsed.get("format") != FORMAT:
		error = "manifest.json is not a %s manifest" % FORMAT
		return false
	manifest = parsed
	_by_key.clear()
	_by_group.clear()
	for entry: Dictionary in manifest.get("entries", []):
		var group: String = entry.get("group", "")
		if not _by_group.has(group):
			_by_group[group] = []
		_by_group[group].append(entry)
		if entry.get("handle") != null:
			var key := _key(group, int(entry["handle"]))
			if not _by_key.has(key):
				_by_key[key] = entry
	return true


static func _key(group: String, handle: int) -> String:
	return "%s:%d" % [group, handle]


func entries(group: String) -> Array:
	return _by_group.get(group, [])


func entry(group: String, handle: int) -> Dictionary:
	return _by_key.get(_key(group, handle), {})


func has(group: String, handle: int) -> bool:
	return _by_key.has(_key(group, handle))


func path_of(group: String, handle: int) -> String:
	var e := entry(group, handle)
	return "" if e.is_empty() else root + "/" + String(e["path"])


func name_of(group: String, handle: int) -> String:
	var e := entry(group, handle)
	return "%s %d" % [group, handle] if e.is_empty() or e.get("name") == null else String(e["name"])


func read_json(group: String, handle: int) -> Variant:
	var path := path_of(group, handle)
	if path.is_empty():
		return null
	return JSON.parse_string(FileAccess.get_file_as_string(path))


## The stored up axis, as the manifest states it ("+z" for every d3sno export so far).
func up_axis() -> String:
	return String(manifest.get("coordinates", {}).get("up", "+y"))


## A link of the export's JSON forms, {"group": "...", "handle": n}, as [group, handle];
## [] for null or a malformed value.
static func link(value: Variant) -> Array:
	if value is Dictionary and value.get("group") is String and value.get("handle") != null:
		return [value["group"], int(value["handle"])]
	return []


## The JSON chunk of a .glb file, without reading its binary chunk.
static func read_glb_json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_length() < 20:
		return {}
	if f.get_32() != 0x46546C67:  # "glTF"
		return {}
	f.get_32()  # version
	f.get_32()  # total length
	var chunk_length := f.get_32()
	if f.get_32() != 0x4E4F534A:  # "JSON"
		return {}
	var parsed: Variant = JSON.parse_string(f.get_buffer(chunk_length).get_string_from_utf8())
	return parsed if parsed is Dictionary else {}
