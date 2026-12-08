extends SceneTree
## Read files of a game folder with the native module (D3Game) and print "<sha256> <name>" per
## file, for comparing with another reader. Game content stays on this computer: only hashes and
## names are printed.
##
##   godot --headless --path . --script res://tests/native_read.gd -- GAME_DIR NAMES_FILE OUT_FILE
##
## NAMES_FILE holds one archive file name per line; "*" as NAMES_FILE reads every file of the folder.


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	if a.size() < 3:
		printerr("usage: -- GAME_DIR NAMES_FILE OUT_FILE")
		quit(2)
		return
	var game := D3Game.new()
	var t0 := Time.get_ticks_msec()
	if not game.open(a[0]):
		printerr("open: ", game.get_error())
		quit(1)
		return
	print("opened %d archives, %d files, build %s in %d ms" % [game.archives().size(), game.file_count(),
			game.get_build(), Time.get_ticks_msec() - t0])
	for u: Dictionary in game.unread_archives():
		print("unread archive %s: %s" % [u["archive"], u["message"]])
	var names: PackedStringArray
	if a[1] == "*":
		names = game.list("*")
	else:
		names = FileAccess.get_file_as_string(a[1]).split("\n", false)
	var out := FileAccess.open(a[2], FileAccess.WRITE)
	var t1 := Time.get_ticks_msec()
	var bytes := 0
	var failed := 0
	for name in names:
		name = name.strip_edges()
		var data := game.read(name)
		if not game.get_error().is_empty():
			out.store_line("ERROR %s\t%s" % [name, game.get_error()])
			failed += 1
			continue
		bytes += data.size()
		var ctx := HashingContext.new()
		ctx.start(HashingContext.HASH_SHA256)
		if data.size() > 0:
			ctx.update(data)
		out.store_line("%s %s" % [ctx.finish().hex_encode(), name])
	out.close()
	print("read %d files (%d failed), %d MB in %d ms" % [names.size(), failed, bytes >> 20, Time.get_ticks_msec() - t1])
	quit(0)
