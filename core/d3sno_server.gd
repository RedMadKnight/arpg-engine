class_name D3snoServer
extends RefCounted
## One long-running `d3sno serve` process (d3sno 0.31 and later): it opens the game folder once and
## then answers JSON requests, one per line, so each export after the first skips opening the
## archives. Requests are sent and answered one at a time; call `request` from a worker thread,
## since it blocks until the answer comes.

var catalog: GameCatalog
var cache_dir := ""
var _pipe: Dictionary = {}
var _stderr_thread: Thread
var _stderr_tail: PackedStringArray = []
var _next_id := 1
var ready := false
var failed := ""  # why the server could not start (then callers fall back to one run per request)


func _init(game: GameCatalog, cache: String) -> void:
	catalog = game
	cache_dir = cache


## Start the process and wait for its ready line. Returns false (and sets `failed`) when this d3sno
## has no `serve`, or the folder cannot be opened.
func start() -> bool:
	if ready:
		return true
	var cmd := catalog.command(["serve", catalog.game_dir, "--build", catalog.build, "--cache", cache_dir])
	_pipe = OS.execute_with_pipe(cmd[0], cmd[1], true)
	if _pipe.is_empty():
		failed = "could not start Python"
		return false
	_stderr_thread = Thread.new()
	_stderr_thread.start(_drain_stderr.bind(_pipe["stderr"]))
	var line := _read_line()
	var first: Variant = JSON.parse_string(line) if line.begins_with("{") else null
	if first is Dictionary and first.get("ready", false):
		ready = true
		return true
	failed = "d3sno serve did not start: " + ("\n".join(_stderr_tail.slice(-5)) if not _stderr_tail.is_empty() else line)
	stop()
	return false


## Send one request and return its answer ({"ok": ..., "result" or "error"}).
func request(body: Dictionary) -> Dictionary:
	if not ready and not start():
		return {"ok": false, "error": failed}
	body["id"] = _next_id
	_next_id += 1
	var stdio: FileAccess = _pipe["stdio"]
	stdio.store_line(JSON.stringify(body))
	stdio.flush()
	while true:
		var line := _read_line()
		if line.is_empty() and not OS.is_process_running(int(_pipe["pid"])):
			ready = false
			return {"ok": false, "error": "d3sno serve stopped: " + "\n".join(_stderr_tail.slice(-5))}
		var answer: Variant = JSON.parse_string(line) if line.begins_with("{") else null
		if answer is Dictionary and int(answer.get("id", -1)) == int(body["id"]):
			return answer
	return {}


func stop() -> void:
	if not _pipe.is_empty():
		var stdio: FileAccess = _pipe["stdio"]
		if OS.is_process_running(int(_pipe["pid"])):
			stdio.store_line('{"cmd": "quit"}')
			stdio.flush()
			for i in 20:
				if not OS.is_process_running(int(_pipe["pid"])):
					break
				OS.delay_msec(50)
			if OS.is_process_running(int(_pipe["pid"])):
				OS.kill(int(_pipe["pid"]))
		stdio.close()
	if _stderr_thread != null:
		_stderr_thread.wait_to_finish()
		_stderr_thread = null
	_pipe = {}
	ready = false


func _read_line() -> String:
	var stdio: FileAccess = _pipe["stdio"]
	return stdio.get_line().strip_edges()


## Keep reading stderr so the process never blocks on a full pipe; keep the last lines for errors.
func _drain_stderr(err: FileAccess) -> void:
	while true:
		var line := err.get_line()
		if err.get_error() != OK and line.is_empty():
			break
		_stderr_tail.append(line)
		if _stderr_tail.size() > 50:
			_stderr_tail = _stderr_tail.slice(-50)
