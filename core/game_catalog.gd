class_name GameCatalog
extends RefCounted
## The actors of the user's own game folder, and exporting one of them on demand.
##
## The engine still never reads console formats: both steps run d3sno (a separate Python program
## on the user's computer) and read only what it prints or writes.
##   list:   `d3sno list <archive.cpk> *.acr`, once per archive; the names are kept in a cache file
##   export: `d3sno export <game> --build B --out <export> --select acr:<name> --json` (d3sno 0.27+)

var python := "python"
var d3sno_dir := ""   # the folder that holds the d3sno package
var game_dir := ""    # the folder of the .cpk archives
var build := "switch"
var actors: Array = []  # sorted names, without "Actor\" and ".acr"


func is_ready() -> bool:
	return not d3sno_dir.is_empty() and not game_dir.is_empty()


## The command line that runs d3sno with these arguments: Python in isolated mode, with d3sno's
## folder put first on its path (so no install is needed).
func command(d3sno_args: Array) -> Array:
	var code := "import sys,runpy; sys.path.insert(0, sys.argv[1]); sys.argv = ['d3sno'] + sys.argv[2:]; runpy.run_module('d3sno', run_name='__main__')"
	return [python, ["-I", "-B", "-c", code, d3sno_dir] + d3sno_args]


func archives() -> Array:
	var out: Array = []
	var dir := DirAccess.open(game_dir)
	if dir == null:
		return out
	for f in dir.get_files():
		if f.to_lower().ends_with(".cpk"):
			out.append(game_dir.path_join(f))
	out.sort()
	return out


func list_args(archive: String) -> Array:
	return ["list", archive, "*.acr"]


func export_args(name: String, out_dir: String) -> Array:
	return ["export", game_dir, "--build", build, "--out", out_dir, "--select", "acr:" + name, "--json"]


## Actor names from the output of `d3sno list`: one file per line, its name last
## ("<hash>  <size>  <n> Actor\Name.acr").
static func parse_list(text: String) -> Array:
	var names: Array = []
	var row := RegEx.create_from_string("^\\s*\\S+\\s+\\d+\\s+\\d+\\s+(.+)$")
	for line in text.split("\n", false):
		var m := row.search(line.strip_edges())
		if m == null:
			continue
		var file := m.get_string(1)  # the name may hold spaces
		if not file.to_lower().ends_with(".acr"):
			continue
		var base := file.replace("/", "\\").get_slice("\\", file.replace("/", "\\").get_slice_count("\\") - 1)
		names.append(base.substr(0, base.length() - 4))
	return names


## The JSON object `export --json` prints last (ES4), or {} when the output has none.
static func parse_export(text: String) -> Dictionary:
	var whole: Variant = JSON.parse_string(text.strip_edges()) if text.strip_edges().begins_with("{") else null
	if whole is Dictionary:
		return whole
	var at := text.rfind("\n{")
	var tail := text.substr(at + 1) if at >= 0 else text.strip_edges()
	if not tail.begins_with("{"):
		return {}
	var parsed: Variant = JSON.parse_string(tail)
	return parsed if parsed is Dictionary else {}


## The handle of the actor an export run wrote or kept, or -1.
static func exported_actor(result: Dictionary) -> int:
	for f: Variant in result.get("files", []):
		if f is Dictionary and f.get("group") == "acr":
			return int(f.get("handle", -1))
	return -1


func add_names(names: Array) -> void:
	var seen := {}
	for n: String in actors:
		seen[n] = true
	for n: String in names:
		if not seen.has(n):
			seen[n] = true
			actors.append(n)
	actors.sort_custom(func(a: String, b: String) -> bool: return a.naturalnocasecmp_to(b) < 0)


## The cache of actor names, one file per game folder and build.
func cache_path() -> String:
	return "user://game_actors_%s.json" % ("%s|%s" % [game_dir, build]).md5_text()


func load_cache() -> bool:
	var text := FileAccess.get_file_as_string(cache_path())
	var parsed: Variant = JSON.parse_string(text) if not text.is_empty() else null
	if not (parsed is Dictionary) or parsed.get("game_dir") != game_dir:
		actors = []
		return false
	actors = parsed.get("actors", [])
	return true


func save_cache() -> void:
	var f := FileAccess.open(cache_path(), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"game_dir": game_dir, "build": build, "actors": actors}))
