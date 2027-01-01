extends SceneTree
## Checks of the native module (D3Game) on the synthetic archive in tests/fixture/cpk/, written by
## tests/make_cpk_fixture.py. Needs the built library (see README, "Reading the game files directly").
##
##   godot --headless --path . --script res://tests/native_tests.gd

const SfxLib := preload("res://viewer/sfx.gd")
const HeroesLib := preload("res://viewer/heroes.gd")

const DIR := "res://tests/fixture/cpk"

var failures := 0
var checks := 0


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL: ", what)


## The synthetic appearance (make_cpk_fixture.switch_app) as info and as glTF through Godot's import.
func _check_appearance(game: RefCounted) -> void:
	var info: Dictionary = game.appearance_info("Appearance\\TA_Rig.app")
	check(game.get_error().is_empty(), "appearance_info: " + str(game.get_error()))
	check(info.get("bones", []).size() == 2 and info["bones"][1]["parent"] == 0, "two bones, the second under the first")
	var hps: Array = info.get("hardpoints", [])
	check(hps.size() == 1 and hps[0]["bone"] == 1 and hps[0]["position"].is_equal_approx(Vector3(0.5, 0, 0)),
			"one hardpoint on bone 1")
	var as_export: Array = Attachments.native_json(info)["hardpoints"]
	check(as_export.size() == 1 and as_export[0]["index"] == 0 and as_export[0]["hash"] == 0x2000 			and as_export[0]["flag"] == 0 and as_export[0]["name"] == null and as_export[0]["position"] == [0.5, 0.0, 0.0] 			and as_export[0]["rotation"] == [0.0, 0.0, 0.0, 1.0], "the hardpoint in the export's form")
	var glb: PackedByteArray = game.appearance_glb("Appearance\\TA_Rig.app")
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	check(not glb.is_empty() and doc.append_from_buffer(glb, "", state) == OK, "appearance_glb imports")
	var scene := doc.generate_scene(state)
	if scene == null:
		check(false, "appearance_glb gives a scene")
		return
	var skeleton: Skeleton3D = ModelLoader.find_first(scene, "Skeleton3D")
	check(skeleton != null and skeleton.get_bone_count() == 2 and skeleton.get_bone_name(1) == "bone_1_00001001",
			"skeleton of two bones")
	var meshes := ModelLoader.find_all(scene, "MeshInstance3D")
	check(meshes.size() == 1 and meshes[0].mesh.get_surface_count() == 2, "one mesh, a rigid and a skinned draw")
	if meshes.size() == 1 and meshes[0].mesh.get_surface_count() == 2:
		var rigid: Array = meshes[0].mesh.surface_get_arrays(0)
		var v: PackedVector3Array = rigid[Mesh.ARRAY_VERTEX]
		var found := false
		for p in v:
			found = found or p.is_equal_approx(Vector3(2, 2, 0))  # raw (100, 0, 0) x 0.01 + bias (1, 2, 0)
		check(v.size() == 3 and found, "rigid positions are raw x scale + bias")
		var skinned: Array = meshes[0].mesh.surface_get_arrays(1)
		var w: PackedFloat32Array = skinned[Mesh.ARRAY_WEIGHTS]
		check(skinned[Mesh.ARRAY_BONES] != null and w.size() >= 12, "the skinned draw has bones and weights")
	scene.free()
	game.appearance_glb("Appearance\\Missing.app")
	check(not game.get_error().is_empty(), "appearance_glb of a missing file sets an error")


## The synthetic actor, anim set and animation (make_cpk_fixture.switch_acr, switch_ans, switch_ani):
## the links, the reverse lookup, the permutation, and the animation through Godot's import and the
## viewer's binding to the appearance's skeleton.
func _check_animation(game: RefCounted) -> void:
	var info: Dictionary = game.actor_info("Actor\\TA_Rig.acr")
	check(game.get_error().is_empty(), "actor_info: " + str(game.get_error()))
	check(info.get("appearance") == "Appearance\\TA_Rig.app" and info.get("anim_set") == "AnimSet\\TA_Rig.ans"
			and info.get("type") == 1, "actor links and type: " + str(info))
	check(info.get("collision") == "PhysMesh" + char(92) + "TA_Phys.phm" and info.get("gizmo_type") == 1
			and is_equal_approx(info.get("cylinder_radius", 0.0), 1.5) and is_equal_approx(info.get("cylinder_height", 0.0), 7.0)
			and info.get("box_min") == Vector3(0, 0, 3.5) and info.get("box_extent") == Vector3(2, 3, 3.5),
			"actor physics mesh, gizmo type and bounds: " + str(info))
	check(info.get("events") == [], "an actor without events lists none: " + str(info.get("events")))
	var standing: Array = load("res://viewer/main.gd")._standing_particles({"events": [
		{"message": 1000, "trigger": 0, "attach": 1, "file": "Particle" + char(92) + "x_fire1_flames.prt", "hardpoint": 7, "scale": 2.0},
		{"message": 1000, "trigger": 0, "attach": 1, "file": "Particle" + char(92) + "x_fire1_dist.prt", "hardpoint": 7, "scale": 1.0},
		{"message": 17, "trigger": 0, "attach": 1, "file": "Particle" + char(92) + "x_smoke.prt", "hardpoint": 0, "scale": 1.0}]})
	check(standing == [["Particle" + char(92) + "x_fire1_flames.prt", 7, 2.0, 1.0], ["Particle" + char(92) + "x_fire1_dist.prt", 7, 1.0, 1.0]],
			"an actor's particles from the start: message 1000, add object: " + str(standing))
	var names: Dictionary = game.call("string_list", "StringList" + char(92) + "TA_Names.stl|enUS")
	var h_rig: int = ClassDB.class_call_static("D3Game", "hash33", "TA_Rig")
	var h_turtle: int = ClassDB.class_call_static("D3Game", "hash33", "TA_Turtle")
	check(names.size() == 2 and names.get(h_rig) == "Rig of Tests" and names.get(h_turtle) == "Żółw",
			"a string list: texts by hash33 of the label, the first of a repeat kept: " + str(names))
	check(ClassDB.class_call_static("D3Game", "hash33", "ab") == 97 * 33 + 98, "hash33 of ab")
	var bolt: Dictionary = game.call("rope_info", "Rope" + char(92) + "TA_Bolt.rop")
	var told: Array = bolt.get("events", [])
	check(bolt.get("jitter") == [[Vector3.ZERO, Vector3(1, 2, 3), 0.0]] and bolt.get("jitter_rate") == [[0.25, 0.25, 0.0]]
			and bolt.get("wave_x") == [[1.5, 1.5, 0.0]] and bolt.get("wave_y") == [] and bolt.get("physics") == ""
			and is_equal_approx(bolt.get("jitter_approach", 0.0), 0.5) and is_equal_approx(bolt.get("expected_length", 0.0), 20.0)
			and bolt.get("width") == 7 and told.size() == 1 and told[0]["message"] == 4000 and told[0]["hardpoint"] == 0x1234
			and told[0]["file"] == "Sound" + char(92) + "TA_Bell.snd",
			"a rope: its jitter, wave and events: " + str(bolt).left(200))
	var efg: Dictionary = game.call("effect_group_info", "EffectGroup" + char(92) + "TA_Glow.efg")
	var fx: Array = efg.get("items", [])
	check(fx.size() == 2 and efg.get("max_pick") == 0 and efg.get("weight_method") == 2
			and fx[0]["file"] == "Sound" + char(92) + "TA_Bell.snd" and fx[0]["attach"] == 3 and fx[0]["weight"] == 100
			and fx[0]["message"] == 5000 and fx[0]["trigger"] == 25 and fx[0]["hardpoint"] == 0x1234
			and is_equal_approx(fx[0]["scale"], 1.5) and is_equal_approx(fx[0]["delay"], 0.5)
			and is_equal_approx(fx[0]["delay_delta"], 0.1) and fx[1]["attach"] == 11 and fx[1]["group"] == 38
			and fx[1]["file"] == "",
			"an effect group: its items' events, the file by attach kind, delays in seconds: " + str(efg))
	var prt: Dictionary = game.call("particle_info", "Particle" + char(92) + "TA_Sparks.prt")
	var curves: Dictionary = prt.get("curves", {})
	check(prt.get("kind") == 0 and prt.get("infinite") == true and is_equal_approx(prt.get("duration", 0.0), 2.0)
			and is_equal_approx(prt.get("outro", 0.0), 0.5) and curves.keys().size() == 2
			and is_equal_approx(curves["system_spawn_rate"]["nodes"][0][1], 30.0)
			and (curves["particle_color"]["nodes"][0][1] as Color).is_equal_approx(Color(1.0, 128.0 / 255.0, 0.0, 1.0)),
			"a particle file: kind, infinite, ticks as seconds, spawn rate per second, colour bytes: " + str(prt))
	var sim: Object = ClassDB.instantiate("D3Particles")
	sim.call("setup", prt, {}, 200)
	sim.call("step", 0.1)
	var tick: int = sim.call("count")  # no lifetime curve: one tick (d3sno PA10.4): only this step's 3 new ones
	var lived := prt.duplicate(true)
	lived["curves"]["particle_duration"] = {"loop": Vector2(0, 1), "distribution": 0, "nodes": [[0.0, 1.0, 1.0]]}
	lived["flags"] = 1 << 10  # dies at its life's end (else it lives on with its system)
	sim.call("setup", lived, {"frames": 4, "start": 1, "start_random": 0, "rate": 10.0, "loop": false}, 200)
	for i in 10:
		sim.call("step", 0.1)
	var alive: int = sim.call("count")
	var buf: PackedFloat32Array = sim.call("buffer")
	var frames_ok := true  # started on frame 1 at 10 a second, played once: the older stopped on the last (3)
	var last := 0.0
	for i in alive:  # the frame, its fraction the particle's own draw (under 0.45)
		var fr := float(roundi(buf[i * 20 + 18]))
		frames_ok = frames_ok and fr >= 1.0 and fr <= 3.0 and buf[i * 20 + 18] - fr < 0.45
		last = maxf(last, fr)
	check(tick == 3 and alive >= 25 and alive <= 30 and buf.size() == 200 * 20 and frames_ok and last == 3.0,
			"the simulation: one tick without a lifetime (only the new shown); 30 a second living 1 s, 1 s on; the flipbook: "
			+ str([tick, alive, last]))
	# a frame in one call: as step and buffer; its room grows with it; unseen it waits up to 0.1 s and is caught up
	var cards := MultiMesh.new()
	cards.transform_format = MultiMesh.TRANSFORM_3D
	cards.use_colors = true
	cards.use_custom_data = true
	sim.call("setup", lived, {}, 200)
	for i in 10:
		sim.call("run", 0.1, Transform3D(Basis.IDENTITY, Vector3(50, 0, 0)), cards, 1.0)
	var shown: int = sim.call("count")
	check(shown >= 25 and cards.visible_instance_count == shown and cards.instance_count == 32
			and cards.buffer == (sim.call("buffer") as PackedFloat32Array).slice(0, 32 * 20) and float(sim.call("extent")) >= 0.5,
			"a frame in one call: " + str([shown, cards.visible_instance_count, cards.instance_count, sim.call("extent")]))
	ClassDB.class_call_static(&"D3Particles", &"look", [Plane(Vector3(1, 0, 0), 60.0)])
	var in_view: bool = sim.call("skip", 0.04)
	ClassDB.class_call_static(&"D3Particles", &"look", [Plane(Vector3(1, 0, 0), 0.0)])
	var waited := [sim.call("skip", 0.04), sim.call("skip", 0.04), sim.call("skip", 0.04)]
	ClassDB.class_call_static(&"D3Particles", &"look", [])
	# a rain drop (kind 9) falls by its physics file, not its motion curves, and stays in its box
	var box := {"particle": false, "loop": Vector2(0, 1), "nodes": [[0.0, Vector3.ZERO, Vector3(50, 50, 50)]]}
	var fall := {"kind": 9, "flags": 1, "infinite": true, "duration": 9.0, "emitter_type": 8,
			"physics": {"flags": 4, "drag": 0.08, "air_buoyancy": -0.05}, "curves": {"emitter_box_extents": box,
			"particle_duration": {"particle": false, "loop": Vector2(0, 1), "nodes": [[0.0, 9.0, 9.0]]}}}
	var rain: Object = ClassDB.instantiate("D3Particles")
	rain.call("setup", fall, {}, 4)
	rain.call("track", true)
	rain.call("set_frame", Transform3D())
	rain.call("step", 1.0 / 60)
	var first_drop: PackedFloat32Array = rain.call("take_events")
	var lowest := INF
	var highest := -INF
	var last_z: float = (rain.call("place_of", int(first_drop[1])) as Transform3D).origin.z
	var fell := 0.0
	for i in 240:
		rain.call("step", 1.0 / 60)
		var z: float = (rain.call("place_of", int(first_drop[1])) as Transform3D).origin.z
		lowest = minf(lowest, z)
		highest = maxf(highest, z)
		if z < last_z:
			fell = maxf(fell, last_z - z)
		last_z = z
	check(lowest >= 0.0 and highest <= 50.0 and highest - lowest > 40.0, "a rain drop falls through its box again and again")
	check(absf(fell - 0.88) < 0.02, "at the speed its drag holds it to")
	check(not in_view and waited == [true, true, false] and not bool(sim.call("skip", 0.01)),
			"a system out of view runs every 0.1 s only: " + str([in_view, waited]))
	# a curve's scalar function: lerp(at zero, at one, input), the input as it is: the event's scalar (1 when it says
	# none), the actor's size (none: the curve as it is), the particle's distance as a share of the emitter's radius
	var strong := lived.duplicate(true)
	var scalar_curve := {"loop": Vector2(0, 1), "distribution": 0, "nodes": [[0.0, 2.0, 2.0]], "scalar_function": 1, "at_zero": 0.5, "at_one": 1.0}
	strong["curves"]["system_scale"] = scalar_curve
	strong["curves"].erase("particle_scale")
	strong["curves"].erase("initial_scale")
	var sizes := []
	for said: Variant in [null, 0.0, 5.0]:
		sim.call("setup", strong, {}, 200)
		if said != null:
			sim.call("set_message_scalar", said)
		sim.call("step", 0.1)
		var cards_now: PackedFloat32Array = sim.call("buffer")
		sizes.append(snappedf(Vector3(cards_now[0], cards_now[4], cards_now[8]).length(), 0.01))
	var by_actor := strong.duplicate(true)
	by_actor["curves"]["system_scale"]["scalar_function"] = 8
	sim.call("setup", by_actor, {}, 200)
	var wants: bool = sim.call("wants_inputs")
	for scale_now: float in [NAN, 3.0]:
		var values := PackedFloat32Array()
		values.resize(14)
		values.fill(NAN)
		values[8] = scale_now
		sim.call("set_inputs", values)
		sim.call("step", 0.1)
		var cards_now: PackedFloat32Array = sim.call("buffer")
		sizes.append(snappedf(Vector3(cards_now[0], cards_now[4], cards_now[8]).length(), 0.01))
	check(sizes == [2.0, 1.0, 6.0, 2.0, 4.0] and wants, "a system's size by its event's scalar and its actor's scale: " + str(sizes))
	# its particles' births and deaths told, each with its number; where one is while it lives
	sim.call("setup", lived, {}, 200)
	sim.call("track", true)
	sim.call("step", 0.1)
	var told_now: PackedFloat32Array = sim.call("take_events")
	var born_first := int(told_now[1]) if told_now.size() >= 9 else -1
	var alive_at: Variant = sim.call("place_of", born_first)
	sim.call("setup", lived, {}, 200)
	sim.call("track", true)
	sim.call("set_frame", Transform3D.IDENTITY)
	sim.call("prepump")
	var standing_now: int = sim.call("count")
	var told_first: PackedFloat32Array = sim.call("take_events")
	check(standing_now > 0 and told_first.size() == standing_now * 9 and told_first[0] == 0.0,
			"those there after the prepump are told as born: " + str([standing_now, told_first.size() / 9]))
	sim.call("setup", lived, {}, 200)
	sim.call("track", true)
	sim.call("step", 0.1)
	sim.call("take_events")
	born_first = 1
	var ends := 0
	for i in 12:
		sim.call("step", 0.1)
		var later: PackedFloat32Array = sim.call("take_events")
		for k in later.size() / 9:
			ends += 1 if later[k * 9] == 1.0 and int(later[k * 9 + 1]) == born_first else 0
	check(told_now.size() >= 9 and told_now[0] == 0.0 and alive_at is Transform3D and ends == 1 and sim.call("place_of", born_first) == null
			and (sim.call("take_events") as PackedFloat32Array).is_empty(),
			"a tracked system tells each birth and death once: " + str([told_now.size() / 9, alive_at, ends]))
	var on := lived.duplicate(true)  # without bit 10 a particle lives on with its system, its curves looping
	on["flags"] = 0
	sim.call("setup", on, {}, 200)
	for i in 20:
		sim.call("step", 0.1)
	var lives_on: int = sim.call("count")
	var travelling := lived.duplicate(true)  # its particles stay in the world as the system moves; bit 8 sticks them
	var shifts := []
	for flags: int in [1 << 10, (1 << 10) | (1 << 8)]:
		travelling["flags"] = flags
		sim.call("setup", travelling, {}, 200)
		sim.call("set_frame", Transform3D.IDENTITY)
		sim.call("step", 0.1)
		var before: PackedFloat32Array = sim.call("buffer")
		sim.call("set_frame", Transform3D(Basis.IDENTITY, Vector3(5, 0, 0)))
		sim.call("step", 0.1)
		var after: PackedFloat32Array = sim.call("buffer")
		shifts.append(snappedf(after[3] - before[3], 0.01))
	check(lives_on >= 55 and shifts == [-5.0, 0.0],
			"particles without bit 10 live on: %d; they stay in the world as the system moves 5 (bit 8: with it): %s" % [lives_on, shifts])
	# an upper half sphere stays the world's upper half however the system is turned; a launch is tilted by just its spread
	var half := lived.duplicate(true)
	half["emitter_type"] = 10
	half["curves"]["emitter_radius"] = {"loop": Vector2(0, 1), "distribution": 0, "nodes": [[0.0, 10.0, 10.0]]}
	half["curves"]["system_count"] = {"loop": Vector2(0, 1), "distribution": 0, "nodes": [[0.0, 100.0, 100.0]]}
	var tilted := Transform3D(Basis(Vector3(0, 1, 0), PI / 2.0), Vector3.ZERO)
	sim.call("setup", half, {}, 200)
	sim.call("set_frame", tilted)
	sim.call("step", 0.02)
	var up := 0
	var wide := 0.0
	var spots: PackedFloat32Array = sim.call("buffer")
	var there: int = sim.call("count")
	for i in there:
		var p := tilted * Vector3(spots[i * 20 + 3], spots[i * 20 + 7], spots[i * 20 + 11])
		up += int(p.z >= -0.001)
		wide = maxf(wide, absf(p.x))
	sim.call("setup", half, {}, 200)
	sim.call("prepump")  # as a live one starts: its frame known only with its first run
	sim.call("run", 0.02, tilted, null, 1.0)
	spots = sim.call("buffer")
	var early := int(sim.call("count"))
	for i in early:
		up -= int((tilted * Vector3(spots[i * 20 + 3], spots[i * 20 + 7], spots[i * 20 + 11])).z < -0.001)
	check(early >= 100, "a burst is born with its first run: %d" % early)
	half["emitter_type"] = 1
	half["kind"] = 2  # (plain cards are not launched)
	half["curves"]["ext_initial_source_relative_velocity"] = {"loop": Vector2(0, 1), "distribution": 0, "nodes": [[0.0, Vector3(0, 0, 100), Vector3(0, 0, 100)]]}
	half["curves"]["initial_source_relative_spread"] = {"loop": Vector2(0, 1), "distribution": 0, "nodes": [[0.0, 0.5, 0.5]]}
	sim.call("setup", half, {}, 200)
	sim.call("step", 0.02)
	sim.call("step", 0.1)
	spots = sim.call("buffer")
	var widest := 0.0
	for i in int(sim.call("count")):
		var p := Vector3(spots[i * 20 + 3], spots[i * 20 + 7], spots[i * 20 + 11])
		if p.length() > 1.0:
			widest = maxf(widest, p.angle_to(Vector3(0, 0, 1)))
	check(there >= 100 and up == there and wide > 8.0 and widest > 0.35 and widest <= 0.501,
			"an emitter's shape keeps the world's up on a turned system; a launch is tilted by its spread: " + str([there, up, wide, widest]))
	var flat := lived.duplicate(true)  # eType 6 and 8 never roll, a random launch spin and all (d3sno PA10.6)
	flat["flags"] = int(flat.get("flags", 0)) | (1 << 12)
	var rolls := []
	for kind in [0, 6]:
		flat["kind"] = kind
		sim.call("setup", flat, {}, 200)
		for i in 5:
			sim.call("step", 0.1)
		var b: PackedFloat32Array = sim.call("buffer")
		var most := 0.0
		for i in int(sim.call("count")):
			most = maxf(most, absf(b[i * 20 + 16]))
		rolls.append(most)
	var still := lived.duplicate(true)  # eType 4, 5, 7: static decoration, not stepped once spawned (PA10.6)
	still["kind"] = 4
	sim.call("setup", still, {}, 200)
	sim.call("step", 0.1)
	var first: PackedFloat32Array = sim.call("buffer")
	var n_first: int = sim.call("count")
	for i in 20:
		sim.call("step", 0.1)
	var later: PackedFloat32Array = sim.call("buffer")
	check(n_first > 0 and sim.call("count") == n_first and first == later,
			"eType 4 systems stay as first spawned: " + str([n_first, sim.call("count")]))
	sim.call("setup", lived, {}, 200)  # SPHERE facing: each card's face (z) along its place from the origin
	sim.call("set_arrow", 3)
	for i in 5:
		sim.call("step", 0.1)
	var sb: PackedFloat32Array = sim.call("buffer")
	var along := true
	for i in int(sim.call("count")):
		var z := Vector3(sb[i * 20 + 2], sb[i * 20 + 6], sb[i * 20 + 10]).normalized()
		var at := Vector3(sb[i * 20 + 3], sb[i * 20 + 7], sb[i * 20 + 11])
		if at.length() > 0.01:
			along = along and z.dot(at.normalized()) > 0.999
	check(along, "SPHERE facing cards face away from the system's origin")
	var ending := lived.duplicate(true)  # told to stop: the outro, then gone with its last particles (PA10.1)
	ending["outro"] = 0.5
	sim.call("setup", ending, {}, 200)
	for i in 10:
		sim.call("step", 0.1)
	sim.call("stop")
	var steps := 0
	while not bool(sim.call("finished")) and steps < 100:
		sim.call("step", 0.1)
		steps += 1
	var tumbling := lived.duplicate(true)  # a plain card with an orientation spin turns by itself from the camera's way
	tumbling["kind"] = 0
	tumbling["facing"] = 0
	var turning: Dictionary = (tumbling["curves"] as Dictionary).duplicate(true)
	turning["ext_orientation_velocity"] = {"width": 1, "loop": Vector2(0, 1), "nodes": [[0.0, 1.0, 1.0]]}
	turning["orientation_axis"] = {"width": 3, "loop": Vector2(0, 1), "nodes": [[0.0, Vector3(0, 0, 1), Vector3(0, 0, 1)]]}
	tumbling["curves"] = turning
	var tumble: Object = ClassDB.instantiate("D3Particles")
	ClassDB.class_call_static(&"D3Particles", &"look", [Plane(Vector3(1, 0, 0), 60.0)])
	tumble.call("setup", tumbling, {}, 200)
	tumble.call("step", 0.01)
	var face := PackedVector3Array()
	for i in 2:
		var tb: PackedFloat32Array = tumble.call("buffer")
		face.append(Vector3(tb[2], tb[6], tb[10]).normalized())
		for j in 10:
			tumble.call("step", 0.01)
	ClassDB.class_call_static(&"D3Particles", &"look", [])
	check(bool(tumble.call("spins")) and absf(face[0].angle_to(face[1]) - 0.1) < 0.02 and absf(face[1].z) < 0.01,
			"a spinning card turns 0.1 rad in 0.1 s about the world's axis: " + str(face))
	var ring := lived.duplicate(true)  # born on a ring, they go out from its middle, not any way; a radius' first value is a jump
	ring["emitter_type"] = 5
	var out: Dictionary = (ring["curves"] as Dictionary).duplicate(true)
	out["emitter_radius"] = {"width": 1, "loop": Vector2(0, 1), "nodes": [[0.0, 2.0, 2.0]]}
	out["ext_motion_cylinder_radial_pos"] = {"width": 1, "loop": Vector2(0, 1), "nodes": [[0.0, 3.0, 3.0]]}
	ring["curves"] = out
	tumble.call("setup", ring, {}, 200)
	var far_out := PackedFloat32Array()  # as it is first seen, and a step later
	for i in 2:
		tumble.call("step", 0.01)
		var rb: PackedFloat32Array = tumble.call("buffer")
		far_out.append(Vector2(rb[3], rb[7]).length() if rb.size() > 7 else -1.0)
	check(absf(far_out[0] - 5.0) < 0.05 and absf(far_out[1] - 5.0) < 0.05,
			"cylinder motion leads straight out from the axis: " + str(far_out))
	var clutter := lived.duplicate(true)  # eType 4 to 8 go at once
	clutter["kind"] = 8
	sim.call("setup", clutter, {}, 200)
	sim.call("step", 0.1)
	sim.call("stop")
	check(steps >= 4 and steps <= 6 and bool(sim.call("finished")) and sim.call("count") == 0,
			"a stopped system plays its 0.5 s outro and goes with its particles at its end; clutter at once: " + str(steps))
	check(rolls[0] > 0.0 and rolls[1] == 0.0, "eType 6 cards never roll; eType 0 ones spin at launch: " + str(rolls))
	check(load("res://viewer/particle_system.gd").blend_tokens("particle_additive_am4x") == {"blend": "additive",
			"soft": false, "alpha_multiplier": 4, "colour_multiplier": 1}, "blend tokens of a shader map's name")
	var pow_name := "Power" + char(92) + "TA_Bash.pow"
	var pow: Dictionary = game.call("power_info", pow_name)
	var general: Array = pow.get("maps", {}).get("General", [])
	check(pow.get("formula_count") == 2 and general.size() == 3 and general[0]["value"] == "2 * 3"
			and general[0]["code"] == true and is_equal_approx(general[2]["value"], 1.5),
			"a power: General's records, a formula's text, live slots: " + str(pow))
	var slot0: Dictionary = game.call("power_evaluate", pow_name, 0x41100, {}, "", 0)
	var slot1: Dictionary = game.call("power_evaluate", pow_name, 0x41110, {1: 4}, "", 0)
	var bare: Dictionary = game.call("power_evaluate", pow_name, 0x41110, {}, "", 0)
	var cooldown: Dictionary = game.call("power_evaluate", pow_name, 0x50058, {}, "", 0)
	check(is_equal_approx(slot0.get("value", 0.0), 6.0) and is_equal_approx(slot1.get("value", 0.0), 10.0)
			and slot1["warnings"].is_empty() and is_equal_approx(bare.get("value", -1.0), 0.0)
			and bare["warnings"].size() == 1 and is_equal_approx(cooldown.get("value", 0.0), 1.5),
			"formulas: 2 * 3, a slot read plus the skill level, a missing value (0 and a warning), a float: "
			+ str([slot0, slot1, bare, cooldown]))
	check((game.call("power_script_info", pow_name) as Dictionary).is_empty(),
			"a power without a script chunk at its pair (0x310): none handed out")
	check(String(game.call("power_disassemble", pow_name, 0x41100)).begins_with("0000  PUSHF 2"),
			"a formula disassembled")
	var kit: Dictionary = game.call("skill_kit_info", "SkillKit" + char(92) + "TA_Hero.skl")
	check(kit.get("actives", []).size() == 1 and kit["actives"][0]["unlock_level"] == 1
			and kit["actives"][0]["rune_unlock_levels"] == [2, 3, 4, 5, 6] and kit["traits"].size() == 1
			and kit["traits"][0]["unlock_level"] == 10, "a skill kit: actives and traits: " + str(kit))
	var skills: GDScript = load("res://viewer/skills.gd")
	check(skills.formula_tag(13) == 0x41230 and skills.number(3.0) == "3" and skills.number(2.5) == "2.5",
			"a script slot's tag, numbers as a description shows them")
	check(skills.resource_of("Barbarian_Male")[0] == "Fury" and skills.resource_of("Wizard_Female")[3] == false
			and skills.int_tag(game, pow_name, 0x40200, -1) == -1 and skills.icon(game, pow_name, func(_n): return null) == null,
			"a class's resource; a missing tag and icon")
	check(skills.class_word("Actor" + char(92) + "X1_Crusader_Female.acr") == "crusader" and skills.class_word("p6_Necro_Male") == "necromancer"
			and skills.resource_of("p6_Necro_Male")[0] == "Essence" and skills.class_word("Monk_Male") == "monk",
			"a class whatever stands before it in the actor's name")
	var desc_key: int = skills.label_hash("TA_Bash_desc")
	var shares := [
		skills.weapon_share(game, pow_name, {desc_key: "Smash for [{Script Formula 0}*100]% weapon damage over 2 seconds."}),
		skills.weapon_share(game, pow_name, {desc_key: "Deal {c_green}[{Script Formula 0}*50]%{/c} of your weapon damage."}),
		skills.weapon_share(game, pow_name, {desc_key: "Increase your Armor by 35%."}),
		skills.weapon_share(game, pow_name, {desc_key: "Deal {Script Formula 9}% weapon damage."})]
	check(shares == [3.0, 3.0, 0.0, -1.0], "a skill's share of a weapon's blow from its description: " + str(shares))
	var overs := [
		skills.damage_over(game, pow_name, {desc_key: "Smash for [{Script Formula 0}*100]% weapon damage over 2 seconds."}),
		skills.damage_over(game, pow_name, {desc_key: "Deal {c_green}[{Script Formula 0}*50]%{/c} of your weapon damage."})]
	skills.runes = {pow_name: 3}
	skills.attacks_per_second = 1.5
	var seen: Dictionary = skills.context(pow_name, 1)
	skills.runes = {}
	skills.attacks_per_second = 1.0
	check(overs == [2.0, 0.0] and seen["0,693,-2,0"] == 1.0 and seen["0,690,-2,0"] == 0.0 and seen["0,693,-1,0"] == 1.0
			and seen["0,201,-2,0"] == 1.5 and skills.damage_kind(game, pow_name) == "",
			"damage over time; the formulas see the chosen rune (Rune_D) and the attack speed; no damage type tag: "
			+ str([overs, seen]))
	var held: Array = skills.controls(game, pow_name, {desc_key:
			"A beam of frozen ice slows enemies by 60% for 3 seconds. Every third hit has a 50% chance to knock enemies back."})
	check(held.size() == 2 and held[0]["kind"] == "slow" and is_equal_approx(held[0]["amount"], 0.6)
			and held[0]["seconds"] == 3.0 and held[0]["stage"] == -1 and held[1]["kind"] == "knockback"
			and held[1]["stage"] == 2 and is_equal_approx(held[1]["chance"], 0.5)
			and skills.combo_stages(game, pow_name) == 0,
			"a skill's controls from its description (\"frozen ice\" no freeze); not a combo: " + str(held))
	var bar: Control = load("res://viewer/hud.gd").new()
	root.add_child(bar)
	if bar.slots.is_empty():
		bar._ready()  # the tree does not run _ready before the first frame here
	bar.set_cooldown(0, 1.5, 3.0)
	bar.set_resource("Fury", 25.0, 100.0, Color.ORANGE)
	check(bar.slots[0]["shade"].visible and is_equal_approx(bar.slots[0]["share"], 0.5)
			and bar.resource_label.text == "25" and bar.slots.size() == bar.SLOT_KEYS.size(),
			"the hero's bar: a cooldown half gone (cover and ring), the resource, a slot per key (skills and the potion)")
	bar.set_cooldown(0, 0.0, 3.0)
	check(not bar.slots[0]["shade"].visible and bar.slots[0]["flash_at"] >= 0.0 and is_equal_approx(bar.flash_alpha(0.15), 0.85)
			and is_equal_approx(bar.flash_alpha(0.325), 0.45) and bar.flash_alpha(0.7) == 0.0,
			"a cooldown ended: the cover off, the ready flash (its alpha keys)")
	check(is_equal_approx(bar.life_shown(0.5), 0.45) and is_equal_approx(bar.life_shown(0.9), 0.75)
			and is_equal_approx(bar.life_shown(1.0), 1.0) and is_equal_approx(bar.life_shown(0.2), 0.18),
			"the life curve: half life reads 0.45, 90 % reads 0.75")
	bar.set_life(30.0, 100.0)
	check(bar.life_low, "30 % life is low life (shown 0.27)")
	bar.set_life(40.0, 100.0)
	check(not bar.life_low, "40 % life is not (shown 0.36)")
	bar.queue_free()
	var locales: PackedStringArray = load("res://viewer/main.gd")._name_locales(game, "TA_Names")
	check(locales == PackedStringArray(["enUS"]), "the locales a string list comes in: " + str(locales))
	var main_script = load("res://viewer/main.gd")
	var heroes_script = load("res://viewer/heroes.gd")
	check(heroes_script.act_entered(1) == 1 << 25 and heroes_script.act_entered(4) == 1 << 28
			and heroes_script.act_entered(5) == 1 << 30 and heroes_script.acts_mask() == 0x5E000000,
			"the acts entered: player_flags bits 25 to 28 and 30")
	check(main_script._health_numbers(1234.6, 1234567.0) == "(1,234 / 1,234,567)" and main_script._health_numbers(0.4, 50.0) == "(1 / 50)",
			"a floating health bar's numbers: thousands grouped, the current at least 1")
	check(main_script._designer_only({"type": 2, "gizmo_type": 28}) and main_script._designer_only({"type": 2, "gizmo_type": 44})
			and main_script._designer_only({"type": 9}) and main_script._designer_only({"type": 4})
			and main_script._designer_only({"type": 4, "appearance": "Appearance\\MarkerLocation.app"})
			and main_script._designer_only({"type": 4, "appearance": "Appearance\\x.app"}, "Actor\\Cain_Intro_Bridge_invisi_wall.acr")
			and not main_script._designer_only({"type": 4, "appearance": "Appearance\\trOUT_ZombiePileAndWagon.app"})
			and main_script._designer_only({"type": 2, "gizmo_type": 20}) and main_script._designer_only({"type": 2, "gizmo_type": 68})
			and main_script._designer_only({"type": 2, "gizmo_type": 7})
			and not main_script._designer_only({"type": 2, "gizmo_type": 1}) and not main_script._designer_only({"type": 1}),
			"spawners, triggers, symbols and marker server props are not drawn; chests, monsters and the corpse wagon are")
	var lamps: Array = load("res://viewer/main.gd")._standing_lights({"events": [
		{"message": 1000, "trigger": 0, "attach": 2, "file": "Light" + char(92) + "x_lamp.lit", "hardpoint": 5, "scale": 1.0},
		{"message": 1000, "trigger": 0, "attach": 1, "file": "Particle" + char(92) + "x_fire.prt", "hardpoint": 5, "scale": 1.0},
		{"message": 1000, "trigger": 0, "attach": 2, "file": "", "hardpoint": 5, "scale": 1.0}]})
	check(lamps == [["Light" + char(92) + "x_lamp.lit", 5]], "an actor's lights from the start: " + str(lamps))
	var viewer_box: Array = load("res://viewer/main.gd")._blocking_box({"type": 2, "gizmo_type": 59,
			"box_min": Vector3(1, 0, 3), "box_extent": Vector3(8, 0.5, 3)})
	check(viewer_box == [Vector2(1, 0), Vector2(8, 0.5), 59] and load("res://viewer/main.gd")._blocking_box(
			{"type": 2, "gizmo_type": 44, "box_min": Vector3.ZERO, "box_extent": Vector3.ONE}).is_empty(),
			"a gate blocks with its box, a trigger does not")
	check(load("res://viewer/main.gd")._lets_by(viewer_box, 0x400) == {"free": true, "screen": true}
			and load("res://viewer/main.gd")._lets_by(viewer_box, 0) == {"free": true, "screen": false}
			and load("res://viewer/main.gd")._lets_by(viewer_box, 0xc31).is_empty(),
			"a wall that stops missiles alone is walked through, a door is not")
	var viewer: GDScript = load("res://viewer/main.gd")
	check(viewer._tagged_animation(info, [0x11080, 0x11000]) == "Anim\\TA_Rig_Idle.ani"
			and viewer._tagged_animation(info, [0x11070]) == "", "the animation a placed actor plays, by tag")
	var hero := {"animations": [
		{"tag": 0x11060, "map": "default", "name": "Run.ani"},
		{"tag": 0x11000, "map": "weapon9", "name": "DW_Idle.ani"},
		{"tag": 0x11000, "map": "weapon3", "name": "2HS_Idle.ani"},
		{"tag": 0x11000, "map": "weapon1", "name": ""}]}
	check(viewer._hero_animation(hero, 0x11060) == "Run.ani" and viewer._hero_animation(hero, 0x11000) == "2HS_Idle.ani"
			and viewer._hero_animation(hero, 0x11070) == "", "a hero's animation: default map, else the first weapon map")
	check(viewer._hero_animation(hero, 0x11000, 9) == "DW_Idle.ani" and viewer._hero_animation(hero, 0x11060, 9) == "Run.ani"
			and viewer._hero_animation(hero, 0x11000, 1) == "2HS_Idle.ani",
			"a hero's animation with a weapon: its weapon map first, else as without one")
	var looks: Array = info.get("looks", [])
	check(looks.size() == 1 and looks[0]["hash"] == 0x61 and looks[0]["weight"] == 5, "actor looks: " + str(looks))
	var parts: Array = game.appearance_info("Appearance\\TA_Rig.app").get("parts", [])
	var part: Dictionary = parts[0].get("part", {}) if parts.size() == 1 else {}
	check(part.get("is_slot") == true and part.get("slot") == 2 and part.get("component") == 5
			and part.get("hair") == false and part.get("material_hash") == 0xAAAA, "part name info: " + str(part))
	if parts.size() == 1:
		check(parts[0].get("slots", null) is Array and parts[0]["slots"].size() == parts[0]["diffuse"].size(),
				"texture slots per look: " + str(parts[0].get("slots")))
		check(parts[0].get("scrolling", null) is Array and parts[0]["scrolling"].size() == parts[0]["diffuse"].size()
				and parts[0].get("shader", null) is PackedStringArray and parts[0]["shader"].size() == parts[0]["diffuse"].size(),
				"texture animations and shader map per look: %s %s" % [parts[0].get("scrolling"), parts[0].get("shader")])
	var anims: Array = info.get("animations", [])
	check(anims.size() == 1 and anims[0]["name"] == "Anim\\TA_Rig_Idle.ani" and anims[0]["tag"] == 0x11000
			and anims[0]["map"] == "default", "one animation in the default map: " + str(anims))
	check(game.appearance_actors("Appearance\\TA_Rig.app") == PackedStringArray(["Actor\\TA_Rig.acr"]),
			"appearance_actors: " + str(game.appearance_actors("Appearance\\TA_Rig.app")))
	var perms: Array = game.animation_info("Anim\\TA_Rig_Idle.ani")
	check(perms.size() == 1 and perms[0]["name"] == "TA_Rig_Idle" and is_equal_approx(perms[0]["fps"], 30.0)
			and perms[0]["keyframes"] == 3 and perms[0]["has_data"]
			and perms[0].get("average_velocity") == Vector3(0.25, 0, 0), "animation_info: " + str(perms))
	var events: Array = perms[0].get("events", []) if perms.size() == 1 else []
	check(events.size() == 2 and events[0]["trigger"] == 8 and events[0]["footstep"] == 1
			and is_equal_approx(events[0]["time"], 1.0 / 30.0) and events[1]["attach"] == 3
			and events[1]["file"] == "Sound\\TA_Bell.snd" and is_equal_approx(events[1]["time"], 2.0 / 30.0)
			and events[1].get("chance_byte") == 255 and is_equal_approx(events[1]["chance"], 1.0)
			and is_equal_approx(events[1].get("delay_min", 0.0), 0.1) and is_equal_approx(events[1].get("delay_delta", 0.0), 0.2),
			"animation events: " + str(events))
	var heard: Array = SfxLib.sound_events(perms[0]) if perms.size() == 1 else []
	check(heard.size() == 2 and heard[0][2] == 8 and heard[1][1] == "Sound\\TA_Bell.snd" and heard[1][4] == 1.0,
			"sfx sound_events: " + str(heard))
	var glb: PackedByteArray = game.animation_glb("Anim\\TA_Rig_Idle.ani", "Appearance\\TA_Rig.app")
	var source := ModelLoader.load_glb_buffer(glb)
	check(source != null, "animation_glb imports: " + str(game.get_error()))
	if source == null:
		return
	var player: AnimationPlayer = ModelLoader.find_first(source, "AnimationPlayer")
	check(player != null and player.has_animation("TA_Rig_Idle"), "the animation is named after its permutation")
	if player != null and player.has_animation("TA_Rig_Idle"):
		var anim := player.get_animation("TA_Rig_Idle")
		check(is_equal_approx(anim.length, 2.0 / 30.0), "length is 2 frames at 30 fps, got %f" % anim.length)
		var turned := false
		for t in anim.get_track_count():
			if anim.track_get_type(t) == Animation.TYPE_ROTATION_3D and anim.track_get_key_count(t) == 3:
				var q: Quaternion = anim.track_get_key_value(t, 1)
				turned = q.is_equal_approx(Quaternion(Vector3(0, 0, 1), PI / 2))
		check(turned, "bone 1 turns 90 degrees about +z at frame 1")
	source.free()
	var mesh := ModelLoader.load_glb_buffer(game.appearance_glb("Appearance\\TA_Rig.app"))
	var skeleton: Skeleton3D = ModelLoader.find_first(mesh, "Skeleton3D") if mesh != null else null
	if skeleton != null:
		var bound := ModelLoader.bind_animations_from(ModelLoader.load_glb_buffer(glb), mesh, skeleton)
		# Godot's import keeps the tracks that move (bone 0 translation, bone 1 translation and
		# rotation) and drops the constant ones the file fills in (identity rotation, unit scale)
		var moving := 0
		for anim: Animation in bound["animations"].values():
			for t in anim.get_track_count():
				moving += 1 if String(anim.track_get_path(t)).ends_with(":bone_1_00001001") \
						and anim.track_get_type(t) == Animation.TYPE_ROTATION_3D else 0
		check(bound["animations"].size() == 1 and bound["unbound"].is_empty() and bound["bound"] >= 3 and moving == 1,
				"bound to the mesh skeleton (bone 1 rotation among them), got %d tracks" % bound["bound"])
	else:
		check(false, "appearance_glb gives a skeleton")
	if mesh != null:
		mesh.free()
	game.animation_glb("Anim\\Missing.ani", "Appearance\\TA_Rig.app")
	check(not game.get_error().is_empty(), "animation_glb of a missing file sets an error")


## The label rules (D3Game.run_label_rules): cellars of which some are open and the others boarded up, a
## rule for all scenes, one that must be met, the adventure mode's, a bounty's.
func _check_label_rules() -> void:
	var run := func(rules: Array, potential: Array, game: Dictionary) -> Array:
		var places := PackedVector2Array()
		for i in potential.size():
			places.append(Vector2(i * 10, 0))
		return ClassDB.class_call_static("D3Game", "run_label_rules", rules, potential, places, game)
	var cellars: Array = [{"choose": 2, "entries": [{"label": 1}, {"label": 2}, {"label": 3}, {"label": 4}]}]
	for n in 4:  # "If Cellar N not rolled close the cellar"
		cellars.append({"condition": 2, "flags": 1, "params": [n + 1, 0, 0, 0], "entries": [{"label": 11 + n}]})
	var scenes := [[1, 11], [2, 12], [3, 13], [4, 14]]
	var picks := {}
	var good := true
	for s in 40:
		var on: Array = run.call(cellars, scenes, {"seed": s})
		var open := 0
		for n in 4:
			good = good and on[n].size() == 1
			open += int(on[n][0] == n + 1)
		good = good and open == 2 and on[4] == false
		picks[str(on)] = true
	check(good, "each cellar is open or boarded up, two of them open")
	check(picks.size() > 3, "other cellars in other games: %d draws" % picks.size())
	check(run.call(cellars, scenes, {"seed": 5}) == run.call(cellars, scenes, {"seed": 5}), "the same draw for a seed")
	var all: Array = run.call([{"entries": [{"label": 7, "flags": 1}, {"label": 8, "count_min": 2, "count_max": 2}]}],
			[[7, 8], [7, 8], [7, 8], [9]], {"seed": 3})
	check(all.slice(0, 4).all(func(l: PackedInt32Array) -> bool: return not l.has(9)) and all.slice(0, 3).all(
			func(l: PackedInt32Array) -> bool: return l.has(7)) and all.slice(0, 3).filter(
			func(l: PackedInt32Array) -> bool: return l.has(8)).size() == 2, "to all, to two, and none unnamed: " + str(all))
	check(run.call([{"entries": [{"label": 5, "flags": 4}]}], [[1]], {"seed": 1}) == [PackedInt32Array(), true]
			and run.call([{"entries": [{"label": 5}]}], [[1]], {"seed": 1}) == [PackedInt32Array(), false],
			"a label no scene has fails only where it must be placed")
	var modes := [{"condition": 3, "entries": [{"label": 1}]}, {"condition": 3, "flags": 1, "entries": [{"label": 2}]}]
	check(run.call(modes, [[1, 2]], {"seed": 1, "open_world": true})[0] == PackedInt32Array([1])
			and run.call(modes, [[1, 2]], {"seed": 1})[0] == PackedInt32Array([2]), "the adventure mode's sets and the story's")
	var bounty := true
	for s in 20:
		bounty = bounty and run.call([{"choose": 1, "entries": [{"label": 1}, {"label": 2}, {"label": 3}]}], [[1, 2, 3]],
				{"seed": s, "open_world": true, "required": [3]})[0] == PackedInt32Array([3])
	check(bounty, "an open bounty's label is taken first")


## The TA_World layout (make_cpk_fixture switch_wrl, switch_scn, switch_mrk): one scene at (10,0,0)
## turned 90 degrees about +z, its set's actor marker at (1,2,3) in it, so placed at (8,1,3) and turned
## 180 degrees, scale 2; the light marker at the scene's corner.
func _check_world(game: RefCounted) -> void:
	var w: Dictionary = game.world_info("Worlds\\TA_World.wrl")
	check(game.get_error().is_empty(), "world_info: " + str(game.get_error()))
	var scenes: Array = w.get("scenes", [])
	check(scenes.size() == 1 and scenes[0]["scene"] == "Scene\\TA_Scene.scn"
			and scenes[0]["appearance"] == "Appearance\\TA_Rig.app", "world scene and its mesh: " + str(scenes))
	if scenes.size() == 1:
		check(scenes[0]["position"].is_equal_approx(Vector3(10, 0, 0))
				and scenes[0]["half_extent"].is_equal_approx(Vector3(4, 4, 2)), "scene place and bounds")
		check(scenes[0].get("collision") == "PhysMesh" + char(92) + "TA_Phys.phm", "scene collision mesh: " + str(scenes[0]))
	var markers: Array = w.get("markers", [])
	check(markers.size() == 2, "two markers placed, got %d" % markers.size())
	if markers.size() == 2:
		var a: Dictionary = markers[0]
		check(a["type"] == 0 and a["actor"] == "Actor\\TA_Rig.acr" and a["scene"] == 0 and not a["conditional"],
				"actor marker: " + str(a))
		check(a["position"].is_equal_approx(Vector3(8, 1, 3)), "actor marker position, got " + str(a["position"]))
		check(a["rotation"].is_equal_approx(Quaternion(0, 0, 1, 0)), "actor marker rotation, got " + str(a["rotation"]))
		check(is_equal_approx(a["scale"], 2.0), "actor marker scale from its tag")
		check(a.get("dest_world") == "Worlds" + char(92) + "TA_World.wrl" and a.get("entrance") == 172 and not a.has("dest_area"),
				"a portal to the next world: its scene's: " + str(a))
		check(markers[1]["type"] == 1 and markers[1]["actor"] == "" and is_equal_approx(markers[1]["scale"], 1.0)
				and markers[1]["position"].is_equal_approx(Vector3(10, 0, 0))
				and markers[1].get("light") == "Light\\TA_Light.lit", "light marker: " + str(markers[1]))
		check(not a.has("light"), "an actor marker names no light")
	check(w.get("missing_scenes") == 0 and w.get("missing_sets") == 0 and w.get("unread") == 0, "nothing missing")
	check(w.get("sub_scene_slots") == 0 and w.get("sub_scenes") == 0, "no sub-scene slot to fill: " + str(w.get("sub_scenes")))
	check(game.world_info("Scene\\TA_Scene.scn").is_empty() and not game.get_error().is_empty(),
			"a scene is not a world")


## The TA_Light light (make_cpk_fixture.switch_lit): type, flags and the three paths of state A that
## have a node; every other path is empty.
func _check_light(game: RefCounted) -> void:
	var l: Dictionary = game.light_info("Light\\TA_Light.lit")
	check(game.get_error().is_empty(), "light_info: " + str(game.get_error()))
	check(l.get("type") == 4 and l.get("flags") == 1 and l.get("duration") == 180 and l.get("priority") == 3
			and l.get("projected_texture") == "", "light fields: " + str(l))
	var states: Array = l.get("states", [])
	check(states.size() == 2 and states[0].size() == 13 and states[1].size() == 13, "two states of 13 paths")
	if states.size() != 2:
		return
	var a: Dictionary = states[0]
	var radius: Array = a["radius"]["nodes"]
	check(radius.size() == 1 and is_equal_approx(radius[0]["min"], 12.0) and is_equal_approx(radius[0]["max"], 14.0)
			and a["radius"]["count"] == 1 and a["radius"]["loop"] == Vector2(0, 1), "radius path: " + str(a["radius"]))
	var colour: Array = a["color"]["nodes"]
	check(colour.size() == 1 and colour[0]["min"] == Color8(255, 128, 0, 255) and colour[0]["max"] == Color.WHITE,
			"colour path as RGBA: " + str(colour))
	check(a["intensity"]["nodes"].size() == 1 and is_equal_approx(a["intensity"]["nodes"][0]["min"], 0.75),
			"intensity path")
	var empty := 0
	for s: Dictionary in states:
		for path: String in s:
			empty += int(s[path]["nodes"].is_empty())
	check(empty == 23, "23 empty paths, got %d" % empty)
	check(game.light_info("Worlds\\TA_World.wrl").is_empty() and not game.get_error().is_empty(),
			"a world is not a light")


## The PC game's archives (tests/make_mpq_fixture.py): a base, a locale's and an update with new, patched and
## removed files; sectors packed each way, encrypted ones, a list that leaves a file out, one that is not read.
func _check_mpq() -> void:
	var dir := "res://tests/fixture/mpq"
	if not FileAccess.file_exists(dir + "/CoreData.mpq"):
		check(false, "no MPQ test archives; run python -I -B tests/make_mpq_fixture.py first")
		return
	var expected: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir + "/expected.json"))
	var game: RefCounted = ClassDB.instantiate("D3Game")
	check(game.open(ProjectSettings.globalize_path(dir)), "open the MPQ folder: " + str(game.get_error()))
	check(game.archives().size() == 4, "four MPQ archives, got " + str(game.archives()))
	var unread: Array = game.unread_archives()
	check(unread.size() == 2, "a broken archive and a nameless file told of, got " + str(unread))
	for name: String in expected["files"]:
		var data: PackedByteArray = game.read(name)
		check(game.get_error().is_empty(), "read %s: %s" % [name, game.get_error()])
		check(game.sha256(name) == expected["files"][name], "bytes of " + name)
		check(data.size() == int(expected["sizes"][name]), "size of " + name)
	for name: String in expected["errors"]:
		check(game.read(name).is_empty() and str(game.get_error()).contains(expected["errors"][name]),
				"%s is refused: %s" % [name, game.get_error()])
	check(not game.has("Actor\\TA_Gone.acr") and game.list("Actor\\TA_Gone*").is_empty(), "a file its update took away")
	check(game.sno_name(1, 10) == "TA_Box" and game.sno_name(1, 11) == "TA_New", "the index, as the update has it")
	check(game.has("Actor\\TA_New.acr"), "a file only the index names")


## Copies of the storage with a data file spoilt or cut short: a file reads right or is refused with a reason.
func _check_casc_damage(from: String, files: Dictionary) -> void:
	var to := OS.get_cache_dir().path_join("arpg_casc_test_%d" % OS.get_process_id())
	for cut: bool in [false, true]:
		_copy_folder(from, to, cut)
		var game: RefCounted = ClassDB.instantiate("D3Game")
		var bad := 0
		var wrong := PackedStringArray()
		if not game.open(to):
			bad += 1
			check(not str(game.get_error()).is_empty(), "a damaged storage is refused with a reason")
		else:
			for name: String in files:
				if game.read(name).is_empty() and not str(game.get_error()).is_empty():
					bad += 1
				elif game.sha256(name) != files[name]:
					wrong.append(name)
		check(bad > 0 and wrong.is_empty(), "a storage %s: %d refused, wrong %s" % ["cut short" if cut else "spoilt", bad, str(wrong)])
		game = null
		_remove_folder(to)


func _copy_folder(from: String, to: String, cut: bool) -> void:
	DirAccess.make_dir_recursive_absolute(to)
	var dir := DirAccess.open(from)
	dir.include_hidden = true
	for name in dir.get_files():
		var bytes := FileAccess.get_file_as_bytes(from.path_join(name))
		if name.begins_with("data."):  # its last file: the others stay whole
			if cut:
				bytes.resize(bytes.size() - 8)
			else:
				bytes[bytes.size() - 4] ^= 0x55
		FileAccess.open(to.path_join(name), FileAccess.WRITE).store_buffer(bytes)
	for name in dir.get_directories():
		_copy_folder(from.path_join(name), to.path_join(name), cut)


func _remove_folder(path: String) -> void:
	var dir := DirAccess.open(path)
	dir.include_hidden = true
	for name in dir.get_files():
		DirAccess.remove_absolute(path.path_join(name))
	for name in dir.get_directories():
		_remove_folder(path.path_join(name))
	DirAccess.remove_absolute(path)


func _check_casc() -> void:
	var dir := ProjectSettings.globalize_path("res://tests/fixture/casc")
	if not FileAccess.file_exists(dir + "/game/.build.info"):
		check(false, "no CASC test storage; run python -I -B tests/make_casc_fixture.py first")
		return
	var expected: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir + "/expected.json"))
	var game: RefCounted = ClassDB.instantiate("D3Game")
	check(game.open(dir), "open a folder with two CASC storages, one Diablo III's: " + str(game.get_error()))
	check(game.archives() == PackedStringArray(["CASC"]), "one CASC storage, got " + str(game.archives()))
	check(str(game.unread_archives()).contains("1 files are not installed"), "a missing file told of: " + str(game.unread_archives()))
	for name: String in expected["files"]:
		check(game.sha256(name) == expected["files"][name], "bytes of %s: %s" % [name, game.get_error()])
	for name: String in expected["errors"]:
		check(game.read(name).is_empty() and str(game.get_error()).contains(expected["errors"][name]),
				"%s is refused: %s" % [name, game.get_error()])
	check(game.read("StringList\\TA_Text.stl") == game.read("StringList\\TA_Text.stl|enUS"), "a text without a language is enUS")
	check(game.read("StringList\\TA_Text.stl|deDE").is_empty(), "a language that is not installed")
	check(game.list("Actor\\*").size() == 5, "the files installed are listed: " + str(game.list("Actor\\*")))
	check(game.sno_name(41, 20) == "TA_Bank" and game.sno_handle(1, "ta_box") == 10, "the storage's index")
	check(game.open(dir + "/game/Data"), "open by its Data folder: " + str(game.get_error()))
	check(game.open(dir + "/game/Data/"), "open by its Data folder with a slash: " + str(game.get_error()))
	_check_casc_damage(dir + "/game", expected["files"])
	check(not game.open(dir + "/other") and str(game.get_error()).contains("another game"), "another game's storage: " + str(game.get_error()))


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
	game.warm(game.archives())  # read through on a thread, a second call in place of the first
	game.warm(PackedStringArray(["none"]) + game.archives())
	for i in 200:
		if game.is_warming():
			OS.delay_msec(5)
	check(not game.is_warming(), "the archives read into the file cache")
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
	check(game.list("Actor\\*").size() == 3, "list Actor\\* gives 3, got " + str(game.list("Actor\\*")))
	check(game.list("actor/*.ACR").size() == 3, "list folds case and slashes")
	# the CoreTOC index inside the archive (make_cpk_fixture.TOC)
	check(game.index_size() == 18, "index has 18 names, got " + str(game.index_size()))
	check(game.formula_table(14, 70) == 0.0 and game.formula_table(-1, -1) == 0.0 and game.formula_table(1 << 40, 3) == 0.0,
			"formula tables: 0 outside them")
	check(game.index_unread().is_empty(), "index read: " + str(game.index_unread()))
	check(game.sno_name(1, 10) == "TA_Box", "sno_name(1, 10)")
	check(game.sno_name(1, -7) == "TA Gate (Prison)", "sno_name of a negative handle")
	check(game.sno_name(3, 5) == "TA_Long", "sno_name(3, 5)")
	check(game.sno_name(2, 10) == "", "sno_name of another group is empty")
	check(game.sno_handle(1, "ta gate (prison)") == -7, "sno_handle folds case")
	check(game.sno_handle(3, "TA_Box") == -1, "sno_handle in the wrong group")
	check(game.sno_group("Actor\\*.acr") == 1 and game.sno_group("Scene\\*.scn") == 33,
			"sno_group by the folder's names: %d %d" % [game.sno_group("Actor\\*.acr"), game.sno_group("Scene\\*.scn")])
	check(game.sno_group("Appearance\\*.app") == -1, "sno_group of a name in three groups (TA_Rig) is not decided")
	check(game.sno_group("Quest\\*.qst") == -1, "sno_group without indexed names is -1")
	_check_mpq()
	_check_casc()
	_check_appearance(game)
	_check_animation(game)
	_check_world(game)
	_check_label_rules()
	_check_light(game)
	_check_navigation(game)
	_check_balance(game)
	_check_sound(game)
	_check_loot(game)
	_check_saves(game)
	_check_heroes(game)
	check(not game.has("Actor\\Missing.acr"), "has() of a missing file")
	game.read("Actor\\Missing.acr")
	check(not game.get_error().is_empty(), "reading a missing file sets an error")
	check(not game.open(ProjectSettings.globalize_path("res://tests/fixture/no_such_dir")), "open of a missing folder fails")
	print("%d checks, %d failed" % [checks, failures])
	quit(1 if failures > 0 else 0)


## The item tables (make_cpk_fixture.switch_item_types, switch_items) and d3sno's gbid hash.
func _check_balance(game: RefCounted) -> void:
	check(D3Game.gbid("") == -1, "gbid of an empty name is -1")
	check(D3Game.gbid("TA_Sword") == D3Game.gbid("ta_sword"), "gbid folds case")
	check(D3Game.gbid("a") == 97 and D3Game.gbid("ab") == 97 * 33 + 98, "gbid is hash33")
	var types: Dictionary = game.balance_info("GameBalance\\TA_ItemTypes.gam")
	check(types.get("type") == 1 and types.get("item_types", []).size() == 2, "item types: " + str(types))
	if types.get("item_types", []).size() == 2:
		var sword: Dictionary = types.item_types[1]
		check(sword.name == "TA_Sword" and sword.gbid == D3Game.gbid("TA_Sword"), "item type name and gbid")
		check(sword.parent == types.item_types[0].gbid and types.item_types[0].parent == -1, "item type parent")
		check(sword.flags == 0x101 and sword.body_slots == [4, 5, 0, 0], "item type flags and body slots")
	var levels: Dictionary = game.balance_info("GameBalance\\TA_MonsterLevels.gam")
	check(levels.get("type") == 5 and levels.get("monster_health", PackedFloat32Array()) == PackedFloat32Array([3.5, 8.0]),
			"monster levels: the health minimum per level: " + str(levels))
	check(levels.get("monster_damage") == PackedFloat32Array([2.0, 5.0]) and levels.get("monster_damage_delta") == PackedFloat32Array([1.0, 2.0]),
			"monster levels: the damage and its spread per level")
	var tiers: Array = game.balance_info("GameBalance\\TA_RiftTiers.gam").get("rift_tiers", [])
	check(tiers.size() == 2 and tiers[0].health == 2.0 and tiers[0].damage == 3.0 and tiers[0].gem_upgrades == 1
			and tiers[1].health == 4.0 and tiers[1].legendary_bonus == 0.25 and tiers[1].gem_upgrades == 2
			and tiers[1].empower_cost == 4294967301 and tiers[1].xp_reduction == 0.5, "greater rift tiers: health and damage scalars, gem upgrades: " + str(tiers))
	var handicaps: Array = game.balance_info("GameBalance\\TA_Handicaps.gam").get("handicaps", [])
	check(handicaps.size() == 2 and handicaps[0].health == 1.0 and handicaps[1].health == 2.5
			and handicaps[1].damage == 1.75 and handicaps[1].gold_find == 1.5 and handicaps[1].xp_bonus == 1.5,
			"difficulties: health and damage scalars: " + str(handicaps))
	var foe: Dictionary = game.monster_info("Monster\\TA_Foe.mon")
	var mods: PackedFloat32Array = foe.get("modifiers", PackedFloat32Array())
	check(foe.get("flags") == 0x10 and foe.get("actor") == "Actor\\TA_Box.acr" and foe.get("type") == 1
			and foe.get("race") == 4 and mods.size() == 146 and mods[4] == 1.25 and foe.get("idle_radius") == 30.0
			and foe.get("combat_radius") == 45.0, "a monster: " + str(foe).left(200))
	var items: Dictionary = game.balance_info("GameBalance\\TA_Items.gam")
	check(items.get("type") == 2 and items.get("items", []).size() == 2, "items: " + str(items))
	if items.get("items", []).size() == 2:
		check(items.items[0].actor == "Actor\\TA_Box.acr" and items.items[0].type == D3Game.gbid("TA_Sword"), "item actor and type")
		check(items.items[1].actor == "" and items.items[1].type == -1, "item without an actor")
		check(items.items[0].cost == 56 and items.items[0].sell_override == 7 and items.items[1].cost == 0,
				"an item's price (Cost) and sell price (SellOverrideCost)")
		var gem: Dictionary = items.items[1]
		check(gem.jewel_upgrade.attribute == 1288 and gem.jewel_upgrade.param == 77 and gem.jewel_secondary.param == 78
				and gem.jewel_secondary_rank == 25 and gem.jewel_max_rank == 50 and (gem.jewel_upgrade.code as PackedByteArray).is_empty()
				and items.items[0].jewel_max_rank == 0, "a legendary gem's upgrade and secondary attributes, ranks")
	if items.get("items", []).size() == 2:
		check(items.items[0].set == D3Game.gbid("TA_Set") and items.items[1].set == 0, "an item's set (+0x80)")
	var sets: Array = game.balance_info("GameBalance\\TA_SetBonuses.gam").get("set_bonuses", [])
	check(sets.size() == 2 and sets[0].set == -1 and sets[1].name == "TA_Set (1)" and sets[1].set == D3Game.gbid("TA_Set")
			and sets[1].required == 2 and sets[1].attributes.size() == 2 and sets[1].attributes[0].attribute == 1206
			and sets[1].attributes[1].attribute == 1288 and sets[1].attributes[1].param == 77,
			"set bonuses: the set, the pieces needed, the attributes used: " + str(sets).left(300))
	var para: Array = game.balance_info("GameBalance\\TA_Paragon.gam").get("paragon", [])
	check(para.size() == 2 and para[0].name == "TA_Str" and para[0].points_max == 100000 and para[0].attributes.size() == 1
			and para[0].attributes[0].attribute == 10 and para[0].category == 0 and para[0].index == 1 and para[0].player_class == 1
			and para[0].icon == "TA_Icon" and para[1].category == 1 and para[1].player_class == -1 and para[1].points_max == 50,
			"paragon bonuses: most points, attributes, category, place, class, icon: " + str(para).left(300))
	var pxp: PackedInt64Array = game.balance_info("GameBalance\\TA_ParagonXP.gam").get("experience_alt", PackedInt64Array())
	check(pxp == PackedInt64Array([7200000, 8589934597]), "paragon experience: each level's DeltaXP (64 bits): " + str(pxp))
	var cube: Array = game.balance_info("GameBalance\\TA_Transmute.gam").get("transmute", [])
	check(cube.size() == 2 and cube[0].action == 0 and cube[0].ingredients == [PackedInt32Array([3, -1, 1]),
			PackedInt32Array([1, 2087837753, 5])] and cube[0].page == 1 and not cube[0].hidden and cube[1].action == 11
			and cube[1].hidden and cube[1].ingredients.size() == 1, "Kanai's Cube recipes: action, ingredients, page, hidden: " + str(cube).left(300))
	check(game.balance_info("Actor\\TA_Box.acr").is_empty() and not game.get_error().is_empty(), "a non-.gam file is refused")


## The sound files of make_cpk_fixture (switch_snd, switch_sbk, switch_fsb, switch_mus, switch_ams,
## switch_cnv): a sound's permutation, its bank row's decoded frame, the music playlist, the ambience,
## a conversation and the index of the actors' conversations.
func _check_sound(game: RefCounted) -> void:
	var bell: Dictionary = game.sound_info("Sound\\TA_Bell.snd")
	var perms: Array = bell.get("permutations", [])
	check(perms.size() == 1 and perms[0].bank == "SoundBank\\TA_Bank.sbk" and perms[0].sample_hash == 0xBE11
			and perms[0].weight == 100, "a sound's permutation: " + str(bell))
	check(perms.size() == 1 and perms[0].get("volume_min") == -6.0 and perms[0].get("pitch_delta") == 2.0
			and is_equal_approx(perms[0].get("delay", 0.0), 0.1) and bell.get("flags") == 0x200
			and bell.get("falloff_max") == 110.0 and bell.get("falloff_type") == 3 and bell.get("volume") == -5.0
			and is_equal_approx(bell.get("cooldown", 0.0), 0.2), "a sound's play rules: " + str(bell))
	var dsp: Array = bell.get("dsp", [])
	check(is_equal_approx(bell.get("cross_fade", 0.0), 2.0) and dsp.size() == 1 and dsp[0][0] == 5 and dsp[0][1][0] == 90.0
			and dsp[0][2][0] == 30.0 and dsp[0][1][1] == 1.0, "a sound's effects: " + str(dsp))
	var s: Dictionary = game.sound_sample("SoundBank\\TA_Bank.sbk", 0xBE11)
	var pcm: PackedByteArray = s.get("data", PackedByteArray())
	check(s.get("format") == "pcm" and s.get("rate") == 44100 and s.get("channels") == 1 and pcm.size() == 512,
			"a frame-codec sample: " + str(s).left(160))
	if pcm.size() == 512:
		check(pcm.decode_s16(0) == 97 and pcm.decode_s16(2) == 90 and pcm.decode_s16(64) == 0,
				"ADPCM decoding: predictor 1, shift 2: %d %d %d" % [pcm.decode_s16(0), pcm.decode_s16(2), pcm.decode_s16(64)])
	check(game.sound_sample("SoundBank\\TA_Bank.sbk", 0x0A55).is_empty() and not game.get_error().is_empty(),
			"a bank row without a file")
	check(game.sound_sample("SoundBank\\TA_Bank.sbk", 0x1234).is_empty(), "a hash the bank lacks")
	var tune: Dictionary = game.music_info("Music\\TA_Tune.mus")
	var entries: Array = tune.get("entries", [])
	check(tune.get("flags") == 1 and tune.get("volume_db") == -6.0 and is_equal_approx(tune.get("delay_min", 0.0), 2.0)
			and is_equal_approx(tune.get("delay_delta", 0.0), 1.0) and entries.size() == 1, "music: " + str(tune).left(200))
	if entries.size() == 1:
		var e: Dictionary = entries[0]
		check(e.bank == "SoundBank\\TA_Bank.sbk" and e.sample_hash == 0xBE11 and e.volume_db == -1.5
				and e.start_min == 44100 and e.start_delta == 22050 and e.end == 88200 and e.fade_in_time == 30,
				"a playlist entry: " + str(e))
		check(tune.random[0].sound == "Sound\\TA_Bell.snd" and is_equal_approx(tune.random[0].period_min, 10.0)
				and tune.random[1].sound == "", "music random sounds")
	var air: Dictionary = game.ambient_info("AmbientSound\\TA_Air.ams")
	check(air.get("background") == "Sound\\TA_Bell.snd" and air.get("random", [{}])[0].get("sound") == ""
			and is_equal_approx(air.random[0].period_min, 3.0) and air.get("fixed") == "", "ambience: " + str(air).left(200))
	var chat: Dictionary = game.conversation_info("Conversation\\TA_Chat.cnv")
	var nodes: Array = chat.get("nodes", [])
	check(chat.get("kind") == 2 and chat.get("npcs", [""])[0] == "Actor\\TA_Rig.acr" and nodes.size() == 1,
			"a conversation: " + str(chat).left(200))
	if nodes.size() == 1:
		var line: Dictionary = nodes[0]
		check(line.kind == 3 and line.uid == 7 and line.speaker == 1 and line.children.size() == 1
				and line.children[0].kind == 5 and line.children[0].times[0] >> 10 == 120, "a line group and its line")
	var with: Array = game.conversations_with("Actor\\TA_Rig.acr")
	check(with.size() == 1 and with[0].name == "Conversation\\TA_Chat.cnv" and with[0].kind == 2 and with[0].role == 0,
			"the actor's conversations: " + str(with))
	check(game.conversations_with("Actor\\TA_Box.acr").is_empty(), "an actor without conversations")
	# the index built by another D3Game on the folder and taken over (main.gd's indexer): the same
	var builder: RefCounted = ClassDB.instantiate("D3Game")
	var taker: RefCounted = ClassDB.instantiate("D3Game")
	builder.open(ProjectSettings.globalize_path(DIR))
	taker.open(ProjectSettings.globalize_path(DIR))
	check(not taker.adopt_conversation_index(builder), "no index taken before it is built")
	builder.build_conversation_index()
	check(taker.adopt_conversation_index(builder), "the built index taken")
	check(str(taker.conversations_with("Actor\\TA_Rig.acr")) == str(with), "the taken index gives the same conversations")
	# the D3Games on one folder share its archives' tables: the one left still reads when the other goes
	var files: int = builder.file_count()
	builder = null
	check(taker.file_count() == files and files > 0, "a shared folder kept by the D3Game left")
	check(not (taker.file_bytes("Actor\\TA_Rig.acr") as PackedByteArray).is_empty(), "a shared folder still read")


## TA_Scene's navigation and TA_Phys (make_cpk_fixture.switch_scn, switch_phm), and the walk map of
## TA_World: the three walkable squares turned with the scene, and a path round the closed corner.
func _check_navigation(game: RefCounted) -> void:
	var n: Dictionary = game.scene_navigation("Scene" + char(92) + "TA_Scene.scn")
	check(game.get_error().is_empty(), "scene_navigation: " + str(game.get_error()))
	check(n.get("width") == 4 and n.get("height") == 4 and is_equal_approx(n.get("square", 0.0), 2.5)
			and n.get("has_sections") == true and n.get("warnings", ["?"]).is_empty(), "navigation header: " + str(n))
	var hs: PackedFloat32Array = n.get("heights", PackedFloat32Array())
	var fl: PackedInt32Array = n.get("flags", PackedInt32Array())
	if hs.size() == 16 and fl.size() == 16:
		check(fl[5] == 1 and is_equal_approx(hs[5], 0.0) and fl[6] == 1 and is_equal_approx(hs[6], 10.0)
				and fl[9] == 0 and fl[10] == 1 and absf(hs[10] - 5.0) < 0.001, "inner squares: %s %s" % [hs, fl])
		check(fl[0] == 0 and is_equal_approx(hs[0], 0.0) and fl[15] == 0, "edge squares take the edge values")
	else:
		check(false, "a height and flags per square, got %d and %d" % [hs.size(), fl.size()])
	check(n.get("cells") == PackedFloat32Array([0, 0, 0, 5, 5, 0]) and n.get("cell_flags") == PackedInt32Array([1]),
			"navigation cell: " + str(n.get("cells")))
	var t: PackedVector3Array = game.collision_triangles("PhysMesh" + char(92) + "TA_Phys.phm")
	check(t == PackedVector3Array([Vector3(0, 0, 0), Vector3(2, 0, 0), Vector3(0, 2, 0)]),
			"collision triangle (rows plus centre): " + str(t))
	check(game.collision_triangles("Worlds" + char(92) + "TA_World.wrl").is_empty() and not game.get_error().is_empty(),
			"a world is not a collision mesh")
	var w: Dictionary = game.world_info("Worlds" + char(92) + "TA_World.wrl")
	var s: Dictionary = w["scenes"][0]
	var map := WalkMap.new()
	map.build([[Transform3D(Basis(s["rotation"]), s["position"]), n]])
	check(map.heights.size() == 3 and map.heights.has(Vector2i(2, 1)) and map.heights.has(Vector2i(2, 2))
			and map.heights.has(Vector2i(1, 2)) and is_equal_approx(map.heights[Vector2i(2, 2)], 10.0),
			"walkable squares turned with the scene: " + str(map.heights))
	var path := map.find_path(map.centre_of(Vector2i(2, 1)), map.centre_of(Vector2i(1, 2)))
	check(path.size() == 3 and path[1] == map.centre_of(Vector2i(2, 2)), "path round the closed corner: " + str(path))
	check(map.nearest_walkable(Vector3(-20, -20, 0), 2) == Vector2i(-8, -8), "nothing walkable within reach")
	_check_walk_grid()
	_check_cloth()
	_check_ragdoll()


## Falling bodies' joints solved natively (D3Ragdoll) as by the script: a chain with every type of joint, held
## at one end by a bone with no body, one body down for good, one joint pulled apart; and with its creature freed.
func _check_ragdoll() -> void:
	const PhysicsLib := preload("res://viewer/physics.gd")
	var sk := Skeleton3D.new()
	root.add_child(sk)
	for i in 6:
		sk.add_bone("b%d" % i)
		sk.set_bone_parent(i, i - 1)
		sk.set_bone_pose_position(i, Vector3(0, 1, 0))
	var to_game := Transform3D(Basis(Vector3(1, 0, 0), 0.4), Vector3(3, 2, 1))
	var made := func() -> Dictionary:
		var g := {"sk": sk, "to_game": to_game, "iterations": 6, "bodies": [], "by_bone": {}, "joints": []}
		for i in range(1, 6):
			var b := {"bone": i, "at": to_game * Vector3(0.3 * i, i + 1.0, 0.2 * i * i), "v": Vector3(0.1 * i, 0, -1),
					"spin": Vector3(0.2, 0.1 * i, 0), "centre": Vector3(0, 0.5, 0), "dx": Vector3.ZERO, "dturn": Vector3.ZERO,
					"turn": Basis(Vector3(0, 0, 1), 0.5 * i), "basis0": Basis(Vector3(0, 1, 0), 0.2), "to_game": to_game,
					"from_game": to_game.affine_inverse(), "mass": 1.0 + i, "reach": 0.6, "low": 0.3, "resting": i == 4,
					"done": i == 5, "floor_z": 1.5}
			(g["bodies"] as Array).append(b)
			(g["by_bone"] as Dictionary)[i] = b
			(g["joints"] as Array).append({"a": i - 1, "b": i, "type": [1, 0, 3, 4, 1][i - 1], "anchor_a": Vector3(0, 1, 0),
					"anchor_b": Vector3.ZERO, "frame_a": Basis.IDENTITY, "frame_b": Basis(Vector3(1, 0, 0), 0.1),
					"axis": Vector3(1, 0, 0), "perp": Vector3(0, 1, 0), "rel0": Basis.IDENTITY, "cone": 0.3, "twist_low": -0.2,
					"twist_high": 0.2, "hinge_low": -0.1, "hinge_high": 0.6, "friction": 2.0, "strength": 1.0})
		return g
	var by_script: Dictionary = made.call()
	var by_native: Dictionary = made.call()
	var physics: Node = PhysicsLib.new()
	for n in 5:
		physics.set("native", false)
		physics.call("_solve", by_script, 1.0 / 60.0)
		physics.set("native", true)
		physics.call("_solve", by_native, 1.0 / 60.0)
	var apart := 0.0
	var moved := 0.0
	for i in 5:
		var a: Dictionary = by_script["bodies"][i]
		var b: Dictionary = by_native["bodies"][i]
		moved += (a["at"] as Vector3).distance_to((made.call() as Dictionary)["bodies"][i]["at"])
		for k: String in ["at", "v", "spin", "dx", "dturn"]:
			apart = maxf(apart, (a[k] as Vector3).distance_to(b[k]))
		for k in 3:
			apart = maxf(apart, (a["turn"] as Basis)[k].distance_to((b["turn"] as Basis)[k]))
		if a["resting"] != b["resting"]:
			apart = INF
	var broken: Array = [by_script, by_native].map(func(g: Dictionary) -> Array:
		return (g["joints"] as Array).map(func(j: Dictionary) -> bool: return j.get("broken", false)))
	check(by_native.get("solver") != null and moved > 0.5 and apart < 0.01, "native joints as the script's: %.5f apart, %.2f moved"
			% [apart, moved])
	check(broken[0] == broken[1] and broken[0] == [false, false, false, true, false], "the joint pulled apart breaks in both: " + str(broken))
	var poses := []
	for how: bool in [false, true]:
		sk.reset_bone_poses()
		physics.set("native", how)
		physics.call("_write_bones", by_native)
		poses.append(range(6).map(func(i: int) -> Transform3D: return sk.get_bone_pose(i)))
	check(range(6).all(func(i: int) -> bool: return (poses[0][i] as Transform3D).is_equal_approx(poses[1][i]))
			and not (poses[1][3] as Transform3D).is_equal_approx(sk.get_bone_rest(3)), "native bones as the script writes them")
	var kept: WeakRef = weakref(by_native["solver"])
	physics.call("_solve", by_native, 1.0 / 60.0)
	for b: Dictionary in by_native["bodies"]:
		b["group"] = by_native
	physics.call("_let_go", by_native)
	check(kept.get_ref() == null and not (by_native["bodies"][0] as Dictionary).has("group"), "a body let go of keeps nothing")
	sk.free()
	physics.call("_solve", by_native, 1.0 / 60.0)  # (crashed when the creature had been taken out of the world)
	check(true, "joints of a freed creature")
	var cut := [0.0, 1.0 / 60.0, 1.0 / 30.0, 1.0 / 60.0 + 0.000000001, 0.05, 0.02, 0.1].map(func(d: float) -> int:
		return (preload("res://viewer/physics.gd")).steps_of(d))
	check(cut == [0, 1, 2, 1, 3, 2, 6], "a frame's steps, none of no length: " + str(cut))
	var lost := {"at": Vector3(NAN, 0, 0), "v": Vector3.ZERO, "resting": false}
	physics.call("_step", lost, 1.0 / 60.0)
	check(lost.get("done", false) and lost["resting"], "a body with no place is let be")
	physics.free()


## The native walk grid (D3WalkGrid) gives what the script's own build gives, keys in the same order:
## two made-up scenes, one turned and overlapping the other, with walls, a pit missiles cross, steps
## and two separate areas.
## A strip of cloth held by its upper corners (D3Cloth): it hangs, keeps its length, follows and comes to rest.
func _check_cloth() -> void:
	var points := PackedVector3Array()
	var links := PackedInt32Array()
	var rest := PackedFloat32Array()
	var faces := PackedInt32Array()
	for row in 6:
		for side in 2:
			points.append(Vector3(side, -row, 0.0))
		links.append_array([row * 2, row * 2 + 1])
		rest.append(1.0)
		if row < 5:
			links.append_array([row * 2, row * 2 + 2, row * 2 + 1, row * 2 + 3])
			rest.append_array([1.0, 1.0])
			faces.append_array([row * 2, row * 2 + 2, row * 2 + 1, row * 2 + 1, row * 2 + 2, row * 2 + 3])
	var none := PackedInt32Array()
	none.resize(36)
	var weights := PackedFloat32Array()
	weights.resize(36)
	var map := PackedInt32Array(range(12))
	var data := {"vertices": points, "normals": PackedVector3Array(), "bones": none, "weights": weights,
			"pinned": PackedInt32Array([0, 1]), "faces": faces, "map": map, "links": links, "rest": rest,
			"bends": PackedInt32Array(), "bend_rest": PackedFloat32Array(), "horizontal": PackedFloat32Array()}
	var cloth: Object = ClassDB.instantiate("D3Cloth")
	check(cloth.setup(data, {"stretching": 1.0, "damping": 0.1, "wind": 1.0}), "a cloth is taken in")
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = points
	arrays[Mesh.ARRAY_INDEX] = faces
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_FLAG_USE_DYNAMIC_UPDATE)
	var at := Transform3D.IDENTITY
	cloth.step(0.016, null, null, at, Vector3.ZERO, mesh.get_rid())
	for i in 90:
		at.origin.x += 0.1
		cloth.step(1.0 / 60.0, null, null, at, Vector3.ZERO, mesh.get_rid())
	var now: PackedVector3Array = cloth.points()
	check(now[0].is_equal_approx(at.origin) and now[10].x < at.origin.x - 0.2, "its staples go along, its end trails")
	for i in 240:
		cloth.step(1.0 / 60.0, null, null, at, Vector3.ZERO, mesh.get_rid())
	now = cloth.points()
	check(now[10].distance_to(at * points[10]) < 0.3, "it comes to rest hanging")
	for i in 120:
		cloth.step(1.0 / 60.0, null, null, at, Vector3(0, 0, 60), mesh.get_rid())
	now = cloth.points()
	check(absf(now[10].z) > 0.3 and now[10].distance_to(now[8]) < 1.15, "the wind lifts it, no longer than it is")
	at.origin.x += 500.0
	cloth.step(1.0 / 60.0, null, null, at, Vector3.ZERO, mesh.get_rid())
	check((cloth.points() as PackedVector3Array)[10].is_equal_approx(at * points[10]), "an owner gone elsewhere takes it whole")
	data["map"] = PackedInt32Array([99])
	check(not cloth.setup(data, {}), "a broken record is refused")


func _check_walk_grid() -> void:
	var w := 9
	var flags := PackedInt32Array()
	var zs := PackedFloat32Array()
	for y in w:
		for x in w:
			flags.append(0 if x == 4 else (1 << 10 if y == 2 else 1 | 1 << 10))
			zs.append(float((x * 7 + y * 3) % 5) * 0.75)
	var nav := {"width": w, "height": w, "square": 2.5, "flags": flags, "heights": zs}
	var scenes := [[Transform3D.IDENTITY, nav],
			[Transform3D(Basis(Vector3(0, 0, 1), PI / 2), Vector3(30.0, 4.0, 1.5)), nav],
			[Transform3D(Basis(Vector3(0, 0, 1), 0.3), Vector3(60.0, -7.0, 0.0)), {"width": 2, "height": 3,
					"flags": PackedInt32Array([1]), "heights": PackedFloat32Array([0])}]]  # sizes wrong: left out
	var a := WalkMap.new()
	a.build(scenes)
	var b := WalkMap.new()
	b.native = false
	b.build(scenes)
	check(ClassDB.class_exists(&"D3WalkGrid") and a.heights.size() > 50 and a.sizes.size() >= 2,
			"native walk grid: %d squares, %d areas" % [a.heights.size(), a.sizes.size()])
	check(a.heights == b.heights and a.heights.keys() == b.heights.keys() and a.walls.keys() == b.walls.keys()
			and a.component.keys() == b.component.keys() and a.component.values() == b.component.values()
			and a.sizes == b.sizes and a.largest == b.largest and a.region == b.region and a.square == b.square,
			"native walk grid as the script's: squares, walls, areas and their order")
	check(a.find_path(a.centre_of(Vector2i(0, 0)), a.centre_of(Vector2i(3, 8))) ==
			b.find_path(b.centre_of(Vector2i(0, 0)), b.centre_of(Vector2i(3, 8))), "the same path on both")


func _check_loot(game: Object) -> void:
	var tc: Dictionary = game.treasure_class_info("TreasureClass\\TA_Loot.trs")
	var mods: Array = tc.get("modifiers", [])
	check(is_equal_approx(float(tc.get("no_drop_chance", 0)), 0.25) and tc.get("choose") == 0 and mods.size() == 2,
			"treasure_class_info: " + str(tc) + " " + game.get_error())
	if mods.size() == 2:
		check(mods[0]["kind"] == 0 and mods[0]["treasure"] == "TreasureClass\\TA_Loot.trs"
				and is_equal_approx(mods[0]["chance"], 0.5) and mods[0]["weight"] == 3 and mods[0]["condition"] == "",
				"nested treasure modifier: " + str(mods[0]))
		check(mods[1]["kind"] == 1 and mods[1]["label"] == 46 and mods[1]["quantity"] == 1
				and mods[1]["quantity_range"] == 2 and mods[1]["label_masks"][1] == 1 << 14
				and is_equal_approx(mods[1]["gold_scale"], 2.0), "label modifier: " + str(mods[1]))
	var levels: Dictionary = game.balance_info("GameBalance\\TA_MonsterLevels.gam")
	check((levels.get("monster_xp", PackedFloat32Array()) as PackedFloat32Array).size()
			== (levels.get("monster_health", PackedFloat32Array()) as PackedFloat32Array).size(),
			"monster levels give an Exp per level: " + str(levels.get("monster_xp")))
	var mon: Dictionary = game.monster_info("Monster\\TA_Foe.mon")
	check(mon.get("treasure", []).size() == 5 and mon.get("gold", -1) is int, "monster_info treasure: " + str(mon.get("treasure")))
	check((mon.get("target_styles", PackedInt32Array()) as PackedInt32Array).size() == 3,
			"monster_info target styles (normal, champion, rare): " + str(mon.get("target_styles")))


## The save files (spec save_cleanroom_spec.md 13: synthetic vectors with made-up ids).
const HERO_PLAIN := "08 89 07 12 37 08 89 07 12 0c 08 00 10 88 ef 99 ab c5 e8 8c 91 11 1a 05 54 65 73 74 61 25 0d f0 ad 0b 28 02 30 02 3a 00 48 00 50 00 6d ff ff ff ff 70 01 78 00 88 01 80 e2 cf aa 06 1a 10 0a 07 08 0e 15 ff ff ff ff 12 05 08 df 3e 10 02"
const HERO_STORED := "13 29 ce 3c ef 9a d6 37 01 25 c6 3c ff 12 39 ae aa e0 2e b0 6e 03 23 ab fe 85 5d c4 0f 26 2e 5b 53 8e 75 c6 3f 24 14 5b 1b 8e 25 c6 52 db eb a4 e4 fe 24 be 52 53 ea 24 06 31 8e b8 48 43 e0 23 0e 3f 9b 47 b7 bc 1f 31 0b 37 44 79 a7 be"
const ACCOUNT_PLAIN := "08 74 12 26 08 74 12 0c 08 00 10 88 ef 99 ab c5 e8 8c 91 11 1a 12 08 00 10 00 18 00 20 00 28 00 30 00 38 00 40 00 48 00 20 00 a2 01 04 08 00 12 00 aa 01 03 08 89 02"
const ACCOUNT_STORED := "13 d4 db 08 d0 e6 4d 3c 1b d4 cb 80 3f 7f e6 f9 f3 58 5a 91 25 6d ee f9 e3 58 42 91 05 6d c6 f9 d3 58 7a 91 45 6d 8e f9 f3 58 d8 90 41 65 8e eb f3 f2 d9 93 49 ec 8c"


static func _hex(text: String) -> PackedByteArray:
	return text.replace(" ", "").hex_decode()


func _check_saves(game: RefCounted) -> void:
	# the XOR stream (spec 2 worked example)
	check(D3Game.save_encode(_hex("08 89 07")) == _hex("13 29 ce"), "XOR stream worked example")
	check(D3Game.save_decode(_hex(HERO_STORED)) == _hex(HERO_PLAIN), "hero: stored decodes to plain")
	check(D3Game.save_encode(_hex(HERO_PLAIN)) == _hex(HERO_STORED), "hero: plain encodes to stored")
	check(D3Game.save_decode(_hex(ACCOUNT_STORED)) == _hex(ACCOUNT_PLAIN), "account: stored decodes to plain")
	check(D3Game.save_decode(_hex("11 a0")) == _hex("0a 00"), "profile: stored decodes to plain")
	check(D3Game.save_attribute_key(80) == -4016, "Level key is -4016")

	# hero: parse, fields, round-trip
	var info: Dictionary = game.hero_save_info(_hex(HERO_STORED))
	check(not info.is_empty() and game.get_error().is_empty(), "hero_save_info: " + str(game.get_error()))
	var rec: Dictionary = info.get("record", {})
	var digest: Dictionary = rec.get("digest", {})
	check(rec.get("version") == 905 and digest.get("hero_name") == "Testa" and digest.get("gbid_class") == 0x0BADF00D
			and digest.get("level") == 1 and digest.get("player_flags") == 2 and digest.get("last_played_quest") == -1
			and digest.get("last_played_quest_step") == -1 and digest.get("create_time") == 1700000000
			and digest.get("hero_id", {}).get("id_low") == 0x1122334455667788, "hero digest: " + str(digest))
	var attrs: Dictionary = rec.get("saved_attributes", {})
	check(attrs.get("gb_handle") == {"game_balance_type": 7, "gbid": -1}
			and attrs.get("attributes") == [{"key": -4016, "value": 1}], "hero attributes: " + str(attrs))
	check((info.get("missing_required", ["?"]) as PackedStringArray).is_empty(), "hero has every required field")
	var s: Dictionary = info.get("summary", {})
	check(s.get("file_name") == "1122334455667788.dat" and s.get("female") == true and s.get("hardcore") == false
			and s.get("attribute_level") == 1 and s.get("is_new") == true and s.get("seasonal") == false,
			"hero summary: " + str(s))
	check(game.hero_save_bytes(rec, false) == _hex(HERO_PLAIN), "hero: re-encoded plain, byte for byte")
	check(game.hero_save_bytes(rec) == _hex(HERO_STORED), "hero: re-encoded stored, byte for byte")
	var plain_info: Dictionary = game.hero_save_info(_hex(HERO_PLAIN), false)
	check(plain_info.get("record") == rec, "hero: plain and stored parse the same")

	# a new minimal hero equals the vector
	var made: PackedByteArray = game.hero_save_new({"name": "Testa", "class_gbid": 0x0BADF00D, "flags": 2,
			"create_time": 1700000000, "hero_id": 0x1122334455667788})
	check(made == _hex(HERO_STORED), "hero_save_new equals the vector: " + made.hex_encode() + " " + game.get_error())
	check(D3Game.hero_save_file_name(0x1122334455667788) == "1122334455667788.dat", "hero file name")
	var named: Dictionary = game.hero_save_info(game.hero_save_new({"name": "Testa", "class_gbid": 1}))
	check(named.get("summary", {}).get("id", 0) != 0 and named.get("summary", {}).get("id_high") == 0, "a hero id from the name")

	# unknown fields survive (digest 11, a deprecated field; top-level 9 as bytes)
	var extra := _hex(HERO_PLAIN)
	extra.append_array(_hex("4a 02 aa bb"))
	var extra_info: Dictionary = game.hero_save_info(extra, false)
	check(extra_info.get("record", {}).get("_unknown") == [{"field": 9, "wire": 2, "value": _hex("aa bb")}],
			"unknown field kept: " + str(extra_info.get("record", {}).get("_unknown")))
	check(game.hero_save_bytes(extra_info.get("record", {}), false) == extra, "unknown field written back")

	# a missing required field is reported (digest.level removed: 28 02) and filled on write
	var no_level := HERO_PLAIN.replace("12 37 ", "12 35 ").replace("28 02 ", "")
	var gap: Dictionary = game.hero_save_info(_hex(no_level), false)
	check(gap.get("missing_required") == PackedStringArray(["digest.level"]), "missing level: " + str(gap.get("missing_required")))
	check(game.hero_save_bytes(gap.get("record", {}), false).size() == _hex(HERO_PLAIN).size(), "the writer adds required fields")
	check(game.hero_save_info(_hex("08")).is_empty() and not game.get_error().is_empty(), "truncated record is an error")
	check(game.hero_save_bytes({"versoin": 1}).is_empty() and not game.get_error().is_empty(), "unknown key is an error")

	# account
	var acc: Dictionary = game.account_save_info(_hex(ACCOUNT_STORED))
	var arec: Dictionary = acc.get("record", {})
	var asum: Dictionary = acc.get("summary", {})
	check(asum.get("version") == 116 and asum.get("last_played_hero_id") == 0x1122334455667788
			and asum.get("partitions") == [0] and asum.get("version_required") == 265 and asum.get("needs_upgrade") == false,
			"account summary: " + str(asum) + " " + game.get_error())
	check(arec.get("digest", {}).get("banner_configuration", {}).get("use_sigil_variant") == false, "banner read")
	check(game.account_save_bytes(arec) == _hex(ACCOUNT_STORED), "account: re-encoded byte for byte")
	check(game.account_save_new(0x1122334455667788) == _hex(ACCOUNT_STORED), "account_save_new equals the vector")

	# profile
	var prof: Dictionary = game.profile_save_info(_hex("11 a0"))
	check(prof.get("record") == {"account_profile": {}}, "profile record: " + str(prof))
	check(game.profile_save_bytes({"account_profile": {}}) == _hex("11 a0"), "profile written")

	# packed repeated: objective_state is written packed; unpacked input is read too
	var quest := {"version": 905, "saved_attributes": {}, "saved_quest": [{"sno_quest": 5, "current_step_uid": 2,
			"objective_state": [1, -1, 3]}]}
	var qbytes: PackedByteArray = game.hero_save_bytes(quest, false)
	check(qbytes == _hex("08 89 07 1a 00 2a 0c 0d 05 00 00 00 18 04 22 03 02 01 06"), "packed objective_state: " + qbytes.hex_encode())
	var unpacked: Dictionary = game.hero_save_info(_hex("08 89 07 1a 00 2a 0d 0d 05 00 00 00 18 04 20 02 20 01 20 06"), false)
	check(unpacked.get("record", {}).get("saved_quest", [{}])[0].get("objective_state") == [1, -1, 3], "unpacked objective_state read")

	# a wall wider than the view crosses it with every corner outside
	var seen := func(b: AABB) -> bool:
		return D3Game.box_in_view(PackedVector3Array(range(8).map(func(i: int) -> Vector3: return b.get_endpoint(i))), Transform3D.IDENTITY, 0.36, 0.27, 1.0, 100.0)
	check(seen.call(AABB(Vector3(-20, -20, -12), Vector3(40, 40, 1))) and not seen.call(AABB(Vector3(-20, -20, 5), Vector3(40, 40, 1)))
			and not seen.call(AABB(Vector3(8, -1, -12), Vector3(2, 2, 2))), "a box in the view")

	# bit-packed id lists (spec 7.3)
	var packed: Dictionary = D3Game.save_bits_pack(PackedInt32Array([40, 41, 50]))
	check(packed["bitfield_leading_null_bytes"] == 5 and packed["bitfield"] == _hex("03 04") and packed["use_bitfield"],
			"bits packed: " + str(packed))
	check(D3Game.save_bits_unpack(packed["bitfield"], 5) == PackedInt32Array([40, 41, 50]), "bits unpacked")
	check(D3Game.save_bits_pack(PackedInt32Array([3]))["bitfield_leading_null_bytes"] == 0, "no trimming below 32")
	check(not D3Game.save_bits_pack(PackedInt32Array([0, 1000]))["use_bitfield"], "a sparse spread stays a plain list")



## viewer/heroes.gd on the game's hero records, in a test folder of its own (user://_heroes_test).
const HERO_TEST_DIR := "user://_heroes_test/heroes"


func _clear_hero_test_dir() -> void:
	for d in [HERO_TEST_DIR, HERO_TEST_DIR.get_base_dir()]:
		var da := DirAccess.open(d)
		if da != null:
			for f in da.get_files():
				DirAccess.remove_absolute(d.path_join(f))


func _check_heroes(game: RefCounted) -> void:
	var saved_dir: String = HeroesLib.dir
	HeroesLib.dir = HERO_TEST_DIR
	_clear_hero_test_dir()
	var bs := char(92)
	var rows := [{"name": "Barbarian", "male": "Actor" + bs + "Barbarian_Male.acr", "female": "Actor" + bs + "Barbarian_Female.acr"}]
	HeroesLib.use_game(game, rows, func(level: int) -> int: return 1000 * level)

	var hero: Dictionary = HeroesLib.create("Testa", "Actor" + bs + "Barbarian_Female.acr")
	var id := String(hero.get("id", ""))
	check(id.length() == 16 and FileAccess.file_exists(HERO_TEST_DIR + "/" + id + ".dat"), "create writes <16 hex>.dat: " + id)
	hero["level"] = 3
	hero["xp"] = 250
	hero["gold"] = 77
	hero["difficulty"] = 2
	hero["world"] = "Worlds" + bs + "trOUT_Town.wrl"
	hero["started"] = true
	hero["carried"] = [{"gbid": 111, "x": 0, "y": 0, "tall": true}, {"gbid": 222, "x": 3, "y": 2, "tall": false,
			"affixes": [-5, 77], "seed": 123456}]  # an item with affixes: their gbids and seed kept
	hero["equipped"] = {"1": 333, "3": {"gbid": 444, "affixes": [9], "seed": 42}, "12": 555}
	hero["attributes"] = {"strength": 2, "vitality": 1}
	hero["skills"] = ["Actor" + bs + "TA_Box.acr", "", "Power" + bs + "Unknown.pow", "", ""]
	hero["passives"] = ["Actor" + bs + "TA_Box.acr", "", "", ""]
	hero["save_point"] = {"world": "Scene" + bs + "TA_Scene.scn", "number": 2}
	hero["quests"] = [{"quest": "Actor" + bs + "TA_Box.acr", "step": 7}, {"quest": 4242, "step": 1}]
	hero["played"] = 1700000500
	hero["followers"] = ["Templar"]
	hero["act"] = 1
	check(HeroesLib.write(hero) == id, "write keeps the id")

	var back: Dictionary = HeroesLib.read(id)
	for key in ["name", "actor", "level", "xp", "gold", "difficulty", "world", "started", "created", "played",
			"carried", "equipped", "skills", "passives", "save_point", "quests", "attributes", "act", "followers"]:
		check(back.get(key) == hero.get(key), "hero %s read back: %s, wrote %s" % [key, str(back.get(key)), str(hero.get(key))])

	# the record itself
	var info: Dictionary = game.hero_save_info(FileAccess.get_file_as_bytes(HERO_TEST_DIR + "/" + id + ".dat"))
	check((info.get("missing_required", ["?"]) as PackedStringArray).is_empty(), "record has every required field: "
			+ str(info.get("missing_required")))
	var rec: Dictionary = info.get("record", {})
	var digest: Dictionary = rec.get("digest", {})
	check(digest.get("gbid_class") == D3Game.gbid("Barbarian") and int(digest.get("player_flags", 0)) & 2 == 2
			and digest.get("level") == 3 and digest.get("last_played_time") == 1700000500, "digest: " + str(digest))
	check(info.get("summary", {}).get("attribute_level") == 3, "Level attribute")
	var data: Dictionary = rec.get("saved_data", {})
	check(data.get("save_point", {}).get("sno_world") == 60 and data.get("save_point", {}).get("savepoint_number") == 2,
			"save point as the world's SNO handle: " + str(data.get("save_point")))
	var active: Array = data.get("active_skills", [])
	check(active.size() == 5 and active[0]["sno_skill"] == 10 and active[2]["sno_skill"] == -1, "active skills: " + str(active))
	var traits: Array = Array(data.get("sno_traits", []))
	check(traits.map(func(v: Variant) -> int: return int(v)) == [10, -1, -1, -1], "passives as sno_traits: " + str(traits))
	var sq: Array = rec.get("saved_quest", [])
	check(sq.size() == 2 and sq[0]["sno_quest"] == 10 and sq[0]["current_step_uid"] == 7 and sq[1]["sno_quest"] == 4242,
			"saved_quest: " + str(sq))
	check((digest.get("quest_history", []) as Array).size() == 2 and digest.get("last_played_quest") == 4242, "quest history")
	var items: Array = rec.get("items", {}).get("items", [])
	var slots := items.map(func(it: Dictionary) -> int: return int(it["item_slot"]))
	slots.sort()
	check(slots == [272, 272, 288, 320, 448], "item slots: " + str(slots))
	var in_bag := false
	for it: Dictionary in items:
		in_bag = in_bag or (it["item_slot"] == 272 and it["square_index"] == 23
				and it["generator"]["gb_handle"] == {"game_balance_type": 2, "gbid": 222})
	check(in_bag, "backpack item at y * 10 + x")
	var acc: Dictionary = game.account_save_info(FileAccess.get_file_as_bytes(HERO_TEST_DIR.get_base_dir() + "/account.dat"))
	check(D3Game.hero_save_file_name(int(acc.get("summary", {}).get("last_played_hero_id", 0))) == id + ".dat",
			"account names the hero: " + str(acc.get("summary")))
	check(acc.get("missing_required", ["?"]).is_empty() and FileAccess.file_exists(HERO_TEST_DIR.get_base_dir() + "/profile.dat"),
			"account and profile written")

	# without the side file, the names come back from the game folder's index
	DirAccess.rename_absolute(HERO_TEST_DIR + "/" + id + ".json", HERO_TEST_DIR + "/" + id + ".side")
	var bare: Dictionary = HeroesLib.read(id)
	check(bare.get("actor") == hero["actor"] and bare.get("xp") == 250 and bare.get("level") == 3
			and bare.get("save_point", {}).get("number") == 2 and bare.get("quests", [])[1]["quest"] == 4242,
			"read without the side file: class from the rows, xp from the record: " + str(bare))
	check(HeroesLib._path_of(60, "", "Scene", "scn") == "Scene" + bs + "TA_Scene.scn"
			and HeroesLib._handle_of("Scene" + bs + "TA_Scene.scn") == 60, "SNO path and handle through the index")
	DirAccess.rename_absolute(HERO_TEST_DIR + "/" + id + ".side", HERO_TEST_DIR + "/" + id + ".json")

	# a second write keeps the items' records (same gbid and place) and the file's other fields
	hero["carried"] = [{"gbid": 111, "x": 0, "y": 0, "tall": true}]
	HeroesLib.write(hero)
	check(HeroesLib.read(id).get("carried") == hero["carried"], "an item taken out is gone")

	# an old JSON hero is converted once on list(), its file kept as .json.old
	var old := FileAccess.open(HERO_TEST_DIR + "/1700000000_0042.json", FileAccess.WRITE)
	old.store_string(JSON.stringify({"name": "Teo", "actor": "Actor" + bs + "Barbarian_Male.acr", "level": 5, "xp": 10,
			"gold": 3, "carried": [], "equipped": {"2": 9}, "skills": ["", "", "", "", ""], "difficulty": 0,
			"world": "Worlds" + bs + "trOUT_Town.wrl", "created": 1690000000, "played": 1690000100}))
	old = null
	var listed: Array = HeroesLib.list()
	var teo: Array = listed.filter(func(h: Dictionary) -> bool: return h["name"] == "Teo")
	check(listed.size() == 2 and teo.size() == 1 and teo[0]["level"] == 5 and teo[0]["equipped"] == {"2": 9}
			and teo[0]["started"] == true, "old hero converted: " + str(teo))
	check((teo[0].get("passives", []) as Array).is_empty(), "a hero saved before the passives has none")
	check(FileAccess.file_exists(HERO_TEST_DIR + "/1700000000_0042.json.old")
			and not FileAccess.file_exists(HERO_TEST_DIR + "/1700000000_0042.json"), "old file kept as .json.old")
	check(HeroesLib.list().size() == 2, "converted once")
	check(listed[0]["name"] == "Testa", "last played first")
	HeroesLib.remove(id)
	check(not FileAccess.file_exists(HERO_TEST_DIR + "/" + id + ".dat") and HeroesLib.list().size() == 1, "remove")

	_clear_hero_test_dir()
	HeroesLib.dir = saved_dir
	HeroesLib.use_game(null)
