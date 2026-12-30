extends Node
## The game's camera shakes (Shakes\*.shk, D3Game.shake_info) played where something happens: each
## curve runs once over the shake's duration (its times 0..1), linear between its nodes, a node's value
## drawn once a shake between its min and max. The camera is moved by the position amplitude (x to its
## right, y ahead, z up, game units) and turned by the roll, pitch and yaw amplitudes (radians), each
## swinging as a sine at its curve's rate (per second) from a random start. Full strength within
## min_range of the hero, fading to nothing at max_range. A looping one (flag bit 0) wraps its time
## between its loop points until its source goes (at most LOOP_MOST, ours) and then fades over its
## outro. The camera's observer may scale the shake (its shake scale; zero counts as one).

const LOOP_MOST := 10.0
const CURVES := ["position", "position_rate", "roll", "roll_rate", "pitch", "pitch_rate", "yaw", "yaw_rate"]

var main: Node
var infos := {}       # file -> shake_info
var playing: Array = []
var scale := Vector3.ONE  # the observer's shake scale


func setup(owner: Node) -> void:
	main = owner


## Plays a shake at `at` (game space); `source`: what it comes from (a looping one ends with it).
func play(file: String, at: Vector3, source: Node3D = null) -> void:
	var g: Object = main.call("_native_game")
	if g == null or file.is_empty():
		return
	if not infos.has(file):
		infos[file] = g.call("shake_info", file)
	var info: Dictionary = infos[file]
	if info.is_empty() or float(info["duration"]) <= 0.0:
		return
	var s := {"info": info, "at": at, "source": source, "t": 0.0, "fade": -1.0, "values": {},
			"phase": [randf() * TAU, randf() * TAU, randf() * TAU, randf() * TAU, randf() * TAU, randf() * TAU]}
	for c: String in CURVES:
		var drawn := []
		for n: Dictionary in info[c]["nodes"]:
			var lo: Variant = n["min"]
			var hi: Variant = n["max"]
			drawn.append([float(n["time"]), lo + (hi - lo) * randf() if lo is float else (lo as Vector3).lerp(hi, randf())])
		s["values"][c] = drawn
	playing.append(s)


static func _at(nodes: Array, t: float, zero: Variant) -> Variant:
	if nodes.is_empty():
		return zero
	if t <= float(nodes[0][0]) or nodes.size() == 1:
		return nodes[0][1]
	for i in range(1, nodes.size()):
		var t1 := float(nodes[i][0])
		if t <= t1:
			var t0 := float(nodes[i - 1][0])
			var f := (t - t0) / maxf(t1 - t0, 0.0001)
			var a: Variant = nodes[i - 1][1]
			var b: Variant = nodes[i][1]
			return a + (b - a) * f if a is float else (a as Vector3).lerp(b, f)
	return nodes[-1][1]


func _process(delta: float) -> void:
	var camera: Node = main.get("camera")
	if camera == null:
		return
	var offset := Vector3.ZERO
	var turn := Vector3.ZERO  # roll, pitch, yaw
	var hero: Node3D = main.get("walker")
	var keep: Array = []
	for s: Dictionary in playing:
		var info: Dictionary = s["info"]
		var duration := float(info["duration"])
		s["t"] = float(s["t"]) + delta
		var held: bool = info["loops"] and is_instance_valid(s["source"]) and float(s["t"]) < LOOP_MOST
		var u := float(s["t"]) / duration
		var at := {}  # curve -> its time: each has its own loop points
		var weight := 1.0
		if info["loops"]:
			if held:
				for c: String in CURVES:
					var loop: Vector2 = info[c]["loop"]
					at[c] = loop.x + fmod(u - loop.x, loop.y - loop.x) if u > loop.y and loop.y > loop.x else u
			else:
				if float(s["fade"]) < 0.0:
					s["fade"] = float(s["t"])
				var outro := maxf(float(info["outro"]), 0.01)
				weight = 1.0 - (float(s["t"]) - float(s["fade"])) / outro
				u = fmod(u, 1.0)
		if (not info["loops"] and u >= 1.0) or weight <= 0.0:
			continue
		keep.append(s)
		if hero != null and is_instance_valid(hero):
			var d := hero.position.distance_to(s["at"])
			var near := float(info["min_range"])
			var far := float(info["max_range"])
			if d > far:
				continue
			if d > near and far > near:
				weight *= 1.0 - (d - near) / (far - near)
		var v: Dictionary = s["values"]
		var rate: Vector3 = _at(v["position_rate"], at.get("position_rate", u), Vector3.ZERO)
		var ph: Array = s["phase"]
		for k in 3:
			ph[k] = float(ph[k]) + TAU * rate[k] * delta
		var amp: Vector3 = _at(v["position"], at.get("position", u), Vector3.ZERO)
		offset += Vector3(amp.x * sin(ph[0]), amp.y * sin(ph[1]), amp.z * sin(ph[2])) * weight
		var k2 := 3
		for pair in [["roll", "roll_rate"], ["pitch", "pitch_rate"], ["yaw", "yaw_rate"]]:
			ph[k2] = float(ph[k2]) + TAU * float(_at(v[pair[1]], at.get(pair[1], u), 0.0)) * delta
			turn[k2 - 3] += float(_at(v[pair[0]], at.get(pair[0], u), 0.0)) * sin(ph[k2]) * weight
			k2 += 1
	playing = keep
	var unit := 1.0  # world units a game unit
	if hero != null and is_instance_valid(hero) and hero.get_parent() is Node3D:
		unit = (hero.get_parent() as Node3D).global_basis.get_scale().x
	camera.set("shake_offset", offset * scale * unit)
	camera.set("shake_turn", turn)
