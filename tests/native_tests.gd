extends SceneTree
## Checks of the native module (D3Game) on the synthetic archive in tests/fixture/cpk/, written by
## tests/make_cpk_fixture.py. Needs the built library (see README, "Reading the game files directly").
##
##   godot --headless --path . --script res://tests/native_tests.gd

const DIR := "res://tests/fixture/cpk"

var failures := 0
var checks := 0


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL: ", what)


func _initialize() -> void:
	if not ClassDB.class_exists("D3Game"):
		printerr("FAIL: the native module is not loaded (build it and run --import once)")
		quit(1)
		return
	if not FileAccess.file_exists(DIR + "/TA_Test.cpk"):
		# *.cpk stays out of git (a guard against game archives): write it with the generator
		printerr("FAIL: no test archive; run python -I -B tests/make_cpk_fixture.py first")
		quit(1)
		return
	var expected: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DIR + "/expected.json"))
	var game: RefCounted = ClassDB.instantiate("D3Game")
	check(game.open(ProjectSettings.globalize_path(DIR)), "open: " + str(game.get_error()))
	check(game.get_build() == "switch", "build is switch, got " + str(game.get_build()))
	check(game.archives().size() == 1, "one archive")
	check(game.unread_archives().is_empty(), "no unread archives")
	for name: String in expected:
		var data: PackedByteArray = game.read(name)
		check(game.get_error().is_empty(), "read %s: %s" % [name, game.get_error()])
		var ctx := HashingContext.new()
		ctx.start(HashingContext.HASH_SHA256)
		if data.size() > 0:
			ctx.update(data)
		check(ctx.finish().hex_encode() == expected[name], "bytes of " + name)
		check(game.sha256(name) == expected[name], "sha256() of " + name)
	# names match without regard to case, and without a locale the first copy wins (enUS)
	check(game.has("actor\\ta_box.ACR"), "has() ignores case")
	check(game.read("Strings\\TA_Text.stl") == game.read("Strings\\TA_Text.stl|enUS"), "enUS copy first")
	check(game.list("Actor\\*").size() == 2, "list Actor\\* gives 2, got " + str(game.list("Actor\\*")))
	check(game.list("actor/*.ACR").size() == 2, "list folds case and slashes")
	# the CoreTOC index inside the archive (make_cpk_fixture.TOC)
	check(game.index_size() == 3, "index has 3 names, got " + str(game.index_size()))
	check(game.index_unread().is_empty(), "index read: " + str(game.index_unread()))
	check(game.sno_name(1, 10) == "TA_Box", "sno_name(1, 10)")
	check(game.sno_name(1, -7) == "TA Gate (Prison)", "sno_name of a negative handle")
	check(game.sno_name(3, 5) == "TA_Long", "sno_name(3, 5)")
	check(game.sno_name(2, 10) == "", "sno_name of another group is empty")
	check(game.sno_handle(1, "ta gate (prison)") == -7, "sno_handle folds case")
	check(game.sno_handle(3, "TA_Box") == -1, "sno_handle in the wrong group")
	check(not game.has("Actor\\Missing.acr"), "has() of a missing file")
	game.read("Actor\\Missing.acr")
	check(not game.get_error().is_empty(), "reading a missing file sets an error")
	check(not game.open(ProjectSettings.globalize_path("res://tests/fixture/no_such_dir")), "open of a missing folder fails")
	print("%d checks, %d failed" % [checks, failures])
	quit(1 if failures > 0 else 0)
