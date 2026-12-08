extends SceneTree
## Compares the native animation GLB (D3Game.animation_glb) with d3sno's exported animations: for
## each anims/<handle>.glb of an export folder, the same .ani bound to the appearance the export
## used (its extras), both through Godot's import: animation names, and per animation the tracks
## (path, type), key times and key values.
##
##   godot --headless --path . --script res://tests/native_anim_check.gd -- GAME_DIR EXPORT_DIR [LIMIT]

const GROUP_ANIM := 6
const GROUP_APPEARANCE := 9

var keys_compared := 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2:
		printerr("usage: -- GAME_DIR EXPORT_DIR [LIMIT]")
		quit(2)
		return
	var game: RefCounted = ClassDB.instantiate("D3Game")
	if not game.open(args[0]):
		printerr("open: ", game.get_error())
		quit(1)
		return
	var limit := int(args[2]) if args.size() > 2 else 1 << 30
	var dir := args[1].path_join("anims")
	var files := DirAccess.get_files_at(dir)
	var compared := 0
	var failed := 0
	var bs := char(92)
	for file in files:
		if not file.ends_with(".glb") or compared >= limit:
			continue
		var state := GLTFState.new()
		var doc := GLTFDocument.new()
		if doc.append_from_file(dir.path_join(file), state) != OK:
			continue
		var extras: Dictionary = state.json.get("extras", {}).get("d3sno_export", {})
		var handle := int(file.get_basename())
		var app_handle := int(extras.get("appearance", -1))
		var ani: String = "Anim" + bs + game.sno_name(GROUP_ANIM, handle) + ".ani"
		var app: String = "Appearance" + bs + game.sno_name(GROUP_APPEARANCE, app_handle) + ".app"
		var exported := doc.generate_scene(state)
		var native := ModelLoader.load_glb_buffer(game.animation_glb(ani, app))
		var problems := _compare(exported, native)
		if native == null:
			problems = ["native: " + str(game.get_error())]
		compared += 1
		if not problems.is_empty():
			failed += 1
			printerr("DIFF %s (%s on %s): %s" % [file, ani, app, "; ".join(problems.slice(0, 3))])
		if exported != null:
			exported.free()
		if native != null:
			native.free()
	print("%d animation files compared (%d keys), %d differ" % [compared, keys_compared, failed])
	quit(1 if failed else 0)


func _compare(a: Node, b: Node) -> Array:
	var out: Array = []
	if a == null or b == null:
		return ["no scene"]
	var pa: AnimationPlayer = ModelLoader.find_first(a, "AnimationPlayer")
	var pb: AnimationPlayer = ModelLoader.find_first(b, "AnimationPlayer")
	if pa == null or pb == null:
		return [] if pa == pb else ["animation player on one side only"]
	var names_a := Array(pa.get_animation_list())
	var names_b := Array(pb.get_animation_list())
	names_a.sort()
	names_b.sort()
	if names_a != names_b:
		return ["animations %s vs %s" % [names_a, names_b]]
	for n in names_a:
		var x := pa.get_animation(n)
		var y := pb.get_animation(n)
		if not is_equal_approx(x.length, y.length):
			out.append("%s length %f vs %f" % [n, x.length, y.length])
		var tracks := {}
		for t in y.get_track_count():
			tracks["%s|%d" % [y.track_get_path(t), y.track_get_type(t)]] = t
		if x.get_track_count() != y.get_track_count():
			out.append("%s: %d vs %d tracks" % [n, x.get_track_count(), y.get_track_count()])
		for t in x.get_track_count():
			var key := "%s|%d" % [x.track_get_path(t), x.track_get_type(t)]
			if not tracks.has(key):
				out.append("%s: no native track %s" % [n, key])
				continue
			var u: int = tracks[key]
			if x.track_get_key_count(t) != y.track_get_key_count(u):
				out.append("%s %s: %d vs %d keys" % [n, key, x.track_get_key_count(t), y.track_get_key_count(u)])
				continue
			keys_compared += x.track_get_key_count(t)
			for k in x.track_get_key_count(t):
				var vx: Variant = x.track_get_key_value(t, k)
				var vy: Variant = y.track_get_key_value(u, k)
				if not is_equal_approx(x.track_get_key_time(t, k), y.track_get_key_time(u, k)) or not _same(vx, vy):
					out.append("%s %s key %d: %s vs %s" % [n, key, k, vx, vy])
					break
	return out


func _same(x: Variant, y: Variant) -> bool:
	if x is Quaternion:
		return (x as Quaternion).is_equal_approx(y) or (x as Quaternion).is_equal_approx(-(y as Quaternion))
	if x is Vector3:
		return (x as Vector3).is_equal_approx(y)
	return x == y
